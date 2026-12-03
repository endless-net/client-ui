package net.endlessnet.endlessnet_client_ui

import android.os.Handler
import android.os.Looper
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import org.json.JSONObject

internal class ManagedSettingsBridge {
    private val main = Handler(Looper.getMainLooper())
    private val writer = Executors.newSingleThreadExecutor()
    private var child: Process? = null
    private var sequence = 0L
    private data class Pending(val line: String, val result: MethodChannel.Result, var sent: Boolean = false)
    private val pending = mutableMapOf<Long, Pending>()

    // Pending calls and child identity are owned by the Android main thread.
    fun call(method: String?, bytes: ByteArray?, result: MethodChannel.Result, open: () -> Unit) {
        if (method !in setOf("list", "set", "reset") || bytes == null || bytes.size > 8192 || pending.size >= 8) {
            result.error("invalid", null, null); return
        }
        val id = ++sequence
        val line = JSONObject().put("ID", id).put("Method", method).put("Data", Base64.encodeToString(bytes, Base64.NO_WRAP)).toString()
        pending[id] = Pending(line, result)
        main.postDelayed({ pending.remove(id)?.result?.error("unconfirmed", null, null) }, 12000)
        if (child == null) open() else flush()
    }

    fun attached(process: Process) { child = process; flush() }
    fun detached(process: Process?) {
        if (child != null && child !== process) return
        child = null
        pending.values.forEach { it.result.error("unconfirmed", null, null) }
        pending.clear()
    }
    private fun flush() {
        val process = child ?: return
        for ((id, req) in pending) if (!req.sent) {
            req.sent = true
            send(process, req.line, id)
        }
    }
    private fun send(process: Process, line: String, id: Long) {
        writer.execute {
            try {
                process.outputStream.write((line + "\n").toByteArray())
                process.outputStream.flush()
            } catch (_: Exception) {
                main.post { pending.remove(id)?.result?.error("unconfirmed", null, null) }
            }
        }
    }
    fun reply(process: Process, line: String) {
        if (child !== process || line.length > 65536) return
        val parts = line.split(' ', limit = 3)
        if (parts.size != 3) return
        val id = parts[1].toLongOrNull() ?: return
        val result = pending.remove(id)?.result ?: return
        if (parts[0] == "SETTINGS_ERROR") result.error(if (parts[2] == "locked") "locked" else "unconfirmed", null, null)
        else try { result.success(Base64.decode(parts[2], Base64.NO_WRAP)) }
        catch (_: IllegalArgumentException) { result.error("unconfirmed", null, null) }
    }
    fun close() { detached(child); writer.shutdownNow() }
}
