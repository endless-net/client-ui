package net.endlessnet.endlessnet_client_ui

import android.content.Context
import android.content.RestrictionsManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.UserManager
import android.util.AtomicFile
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import org.json.JSONObject

internal class ManagedSettingsBridge(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val writer = Executors.newSingleThreadExecutor()
    private var child: Process? = null
    private var sequence = 0L
    private data class Pending(val line: String, val result: MethodChannel.Result, var sent: Boolean = false)
    private val pending = mutableMapOf<Long, Pending>()

    // Only the app host reads the DPC. A local settings RPC can never submit
    // an OS assignment. An inaccessible channel preserves the last runtime lock.
    @Synchronized fun snapshot() {
        val users = context.getSystemService(UserManager::class.java)
        val payload = JSONObject()
        try {
            if (Build.VERSION.SDK_INT != 34 || Build.SUPPORTED_ABIS.firstOrNull() != "arm64-v8a" || !users.isManagedProfile) {
                payload.put("state", "unsupported")
            } else {
                val bundle = context.getSystemService(RestrictionsManager::class.java).applicationRestrictions
                when {
                    bundle.getBoolean(UserManager.KEY_RESTRICTIONS_PENDING, false) -> payload.put("state", "pending")
                    bundle.keySet().any { it != "Settings" && it != UserManager.KEY_RESTRICTIONS_PENDING } -> payload.put("state", "invalid")
                    !bundle.containsKey("Settings") -> payload.put("state", "managed")
                    else -> {
                        val value = bundle.getString("Settings")
                        if (value == null || value.toByteArray().size > 16384) payload.put("state", "invalid")
                        else payload.put("state", "managed").put("settings", value)
                    }
                }
            }
        } catch (_: Exception) { payload.put("state", "pending") }
        val dir = File(context.noBackupFilesDir, "enrollment")
        check(dir.isDirectory || dir.mkdirs())
        val file = AtomicFile(File(dir, "managed-settings.json"))
        val bytes = payload.toString().toByteArray()
        // The dashboard polls telemetry every second. Avoid a durable write
        // unless the OS snapshot actually changed.
        if (file.baseFile.isFile && file.baseFile.length() == bytes.size.toLong() &&
            file.readFully().contentEquals(bytes)) return
        val stream = file.startWrite()
        try { stream.write(bytes); file.finishWrite(stream) }
        catch (e: Exception) { file.failWrite(stream); throw e }
    }

    // Pending calls and child identity are owned by the Android main thread.
    fun call(method: String?, bytes: ByteArray?, result: MethodChannel.Result, open: () -> Unit) {
        if (method !in setOf("list", "set", "reset", "status", "peers", "getFile", "listFileTransfers", "sendFile", "acceptFile", "cancelFile", "operateOnFile", "sharedFileResult", "browseFolder", "listFolders", "setFolder", "revokeFolder") || bytes == null || bytes.size > 8192 || pending.size >= 8) {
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
    fun notifyChanged() {
        val process = child ?: return
        send(process, """{"ID":0,"Method":"notify"}""", 0)
    }
    private fun send(process: Process, line: String, id: Long) {
        writer.execute {
            try {
                snapshot()
                process.outputStream.write((line + "\n").toByteArray())
                process.outputStream.flush()
            } catch (_: Exception) {
                // Continuing to serve packets after losing the trusted channel
                // could leave a newly delivered restriction unapplied.
                process.destroy()
                main.post { pending.remove(id)?.result?.error("unconfirmed", null, null) }
            }
        }
    }
    fun reply(process: Process, line: String) {
        if (child !== process || line.length > 6 * 1024 * 1024) return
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
