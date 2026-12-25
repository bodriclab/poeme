package fr.poeme.voix

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.vosk.Model
import org.vosk.android.StorageService
import java.io.File
import kotlin.concurrent.thread

/**
 * Vérification vocale d'une récitation, reprise de Poème Voix 0.1.3 (Vosk hors ligne, modèle français
 * vosk-model-small-fr-0.22 embarqué). Canal Flutter « poeme/voix ».
 *
 * Déroulement : l'enregistrement est fait par l'appli ; à l'arrêt, il est décodé par [VoskEngine.analyze]
 * (décodage guidé par le poème, réparation, transcription libre, variantes de mots grammaticaux), puis
 * comparé au poème par [Aligner], les mots hors vocabulaire étant marqués « non vérifiable » ([VocabCheck]).
 */
class VoiceCheck(private val context: Context, private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "poeme/voix"
        private const val REQ_MIC = 4711
    }

    private val main = Handler(Looper.getMainLooper())
    @Volatile private var model: Model? = null
    @Volatile private var loading = false
    private val readyWaiters = ArrayList<(Model?) -> Unit>()
    /** Cause du dernier échec de chargement du modèle, pour l'afficher au lieu d'un message vague. */
    @Volatile private var loadError: String? = null
    private val engine = VoskEngine(context)

    private val sampleRate = 16000
    @Volatile private var recording = false
    private var recordThread: Thread? = null
    private val pcm = ArrayList<ShortArray>()
    @Volatile private var recordError: String? = null
    private var pendingPermission: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(true)
            "prepare" -> withModel({ result.success(true) }, { e -> result.error("MODEL", e, null) })
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> requestPermission(result)
            "start" -> start(result)
            "stop" -> stop(call.argument<List<String>>("lines") ?: emptyList(), result)
            "cancel" -> { recording = false; result.success(true) }
            else -> result.notImplemented()
        }
    }

    private fun hasPermission() =
        context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission()) { result.success(true); return }
        val a = activity() ?: run { result.success(false); return }
        pendingPermission?.success(false)
        pendingPermission = result
        a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_MIC)
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQ_MIC) return
        val ok = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermission?.success(ok)
        pendingPermission = null
    }

    private fun withModel(onReady: (Model) -> Unit, onError: (String) -> Unit) {
        model?.let { onReady(it); return }
        readyWaiters.add { m ->
            if (m != null) onReady(m)
            else onError(loadError?.let { "modèle non chargé : $it" } ?: "modèle non chargé")
        }
        if (loading) return
        loading = true
        thread(name = "vosk-load") {
            var err: String? = null
            try {
                val path = StorageService.sync(context, "model-fr", "model")
                model = Model(path)
            } catch (e: Throwable) {
                err = e.javaClass.simpleName + (e.message?.let { " : $it" } ?: "")
                android.util.Log.e("PoemeVoix", "Chargement du modèle vocal impossible", e)
            }
            main.post {
                loading = false
                loadError = err
                val ws = ArrayList(readyWaiters)
                readyWaiters.clear()
                val m = model
                for (w in ws) w(m)
                if (m == null && ws.isEmpty() && err != null) { /* rien */ }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun start(result: MethodChannel.Result) {
        if (!hasPermission()) { result.error("PERMISSION", "Micro non autorisé", null); return }
        if (recording) { result.success(true); return }
        synchronized(pcm) { pcm.clear() }
        recordError = null
        recording = true
        recordThread = thread(name = "vosk-rec") {
            var audio: AudioRecord? = null
            try {
                val minBuf = AudioRecord.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                val bufSize = maxOf(minBuf, sampleRate)
                audio = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize * 2)
                if (audio.state != AudioRecord.STATE_INITIALIZED) {
                    audio.release()
                    audio = AudioRecord(MediaRecorder.AudioSource.MIC, sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize * 2)
                }
                if (audio.state != AudioRecord.STATE_INITIALIZED) throw IllegalStateException("micro indisponible")
                audio.startRecording()
                while (recording) {
                    val buf = ShortArray(sampleRate / 5)
                    val n = audio.read(buf, 0, buf.size)
                    if (n > 0) synchronized(pcm) { pcm.add(if (n == buf.size) buf else buf.copyOf(n)) }
                }
                try { audio.stop() } catch (_: Exception) {}
            } catch (e: Throwable) {
                recordError = e.message ?: e.toString()
                recording = false
            } finally {
                try { audio?.release() } catch (_: Exception) {}
            }
        }
        // charge le modèle pendant l'enregistrement
        withModel({}, {})
        result.success(true)
    }

    private fun stop(lines: List<String>, result: MethodChannel.Result) {
        recording = false
        thread(name = "vosk-join") {
            try { recordThread?.join(3000) } catch (_: Exception) {}
            val data = synchronized(pcm) { ArrayList(pcm) }
            main.post {
                val err = recordError
                if (data.isEmpty()) { result.error("MIC", err ?: "Aucun son enregistré", null); return@post }
                withModel({ m -> analyzeAsync(m, data, lines, result) }, { e -> result.error("MODEL", e, null) })
            }
        }
    }

    private fun analyzeAsync(m: Model, data: List<ShortArray>, lines: List<String>, result: MethodChannel.Result) {
        thread(name = "vosk-analyze") {
            try {
                val out = check(engine, m, data, lines)
                main.post { result.success(out) }
            } catch (e: Throwable) {
                main.post { result.error("VOSK", e.message ?: e.toString(), null) }
            }
        }
    }
}
