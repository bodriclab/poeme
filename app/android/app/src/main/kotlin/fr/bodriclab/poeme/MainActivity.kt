package fr.bodriclab.poeme

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Canal "poeme/installer" : installation d'un APK téléchargé (mise à jour en un clic). */
class MainActivity : FlutterActivity() {
    private lateinit var voiceCheck: fr.poeme.voix.VoiceCheck

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voiceCheck = fr.poeme.voix.VoiceCheck(applicationContext) { this }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, fr.poeme.voix.VoiceCheck.CHANNEL).setMethodCallHandler(voiceCheck)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poeme/installer").setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstall" -> result.success(canInstall())
                "openInstallSettings" -> {
                    val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(i)
                    result.success(true)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path manquant", null)
                    } else if (!canInstall()) {
                        result.success("permission")
                    } else {
                        try {
                            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
                            val i = Intent(Intent.ACTION_VIEW)
                            i.setDataAndType(uri, "application/vnd.android.package-archive")
                            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success("started")
                        } catch (e: Exception) {
                            result.error("INSTALL", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (::voiceCheck.isInitialized) voiceCheck.onRequestPermissionsResult(requestCode, grantResults)
    }

    private fun canInstall(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) packageManager.canRequestPackageInstalls() else true
}
