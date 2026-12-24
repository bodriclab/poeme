package fr.poeme.voix

import org.vosk.Model
import java.io.File

/** Chaîne complète : analyse Vosk puis comparaison au poème. Renvoie une structure simple pour Flutter. */
fun check(engine: VoskEngine, m: Model, pcm: List<ShortArray>, lines: List<String>): Map<String, Any?> {
    val a = engine.analyze(m, pcm, lines)
    val guided = a.guided.trim()
    val out = HashMap<String, Any?>()
    out["guided"] = guided.replace("motinconnu", "[mot hors poème]")
    out["free"] = a.free
    if (guided.isEmpty()) {
        out["empty"] = true
        return out
    }
    out["empty"] = false
    val res = VocabCheck.apply(Aligner.align(lines, guided))
    out["correct"] = res.correct
    out["wrong"] = res.wrong
    out["missing"] = res.missing
    out["extra"] = res.extra
    out["notRecited"] = res.notRecited
    out["evaluated"] = res.evaluated
    out["total"] = res.total
    out["unchecked"] = res.words.count { it.state == WordState.UNCHECKED }
    out["extraEnd"] = res.extraEnd.filter { it != "motinconnu" } + res.extraEnd.filter { it == "motinconnu" }.map { "[mot hors poème]" }
    out["words"] = res.words.map { w ->
        mapOf(
            "line" to w.line,
            "before" to w.before,
            "core" to w.core,
            "after" to w.after,
            "state" to w.state.name,
            "heard" to w.heard.toList(),
            "extraBefore" to w.extraBefore.map { if (it == "motinconnu") "[mot hors poème]" else it },
        )
    }
    return out
}

/** Lecture d'un WAV PCM 16 bits mono 16 kHz (utilisé pour les essais). */
fun readWavPcm(f: File): List<ShortArray> {
    val bytes = f.readBytes()
    var pos = 12
    var dataOff = -1
    var dataLen = 0
    while (pos + 8 <= bytes.size) {
        val id = String(bytes, pos, 4)
        val len = (bytes[pos + 4].toInt() and 0xff) or ((bytes[pos + 5].toInt() and 0xff) shl 8) or
            ((bytes[pos + 6].toInt() and 0xff) shl 16) or ((bytes[pos + 7].toInt() and 0xff) shl 24)
        if (id == "data") { dataOff = pos + 8; dataLen = len; break }
        pos += 8 + len + (len and 1)
    }
    require(dataOff >= 0) { "pas de bloc data" }
    val end = minOf(bytes.size, dataOff + dataLen)
    val n = (end - dataOff) / 2
    val all = ShortArray(n) { i -> ((bytes[dataOff + 2 * i].toInt() and 0xff) or (bytes[dataOff + 2 * i + 1].toInt() shl 8)).toShort() }
    val out = ArrayList<ShortArray>()
    var i = 0
    while (i < n) {
        val k = minOf(3200, n - i)
        out.add(all.copyOfRange(i, i + k))
        i += k
    }
    return out
}
