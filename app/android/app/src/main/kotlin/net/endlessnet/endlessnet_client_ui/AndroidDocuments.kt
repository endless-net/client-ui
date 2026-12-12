package net.endlessnet.endlessnet_client_ui

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

internal class AndroidDocuments(private val activity: Activity) {
    val base = File(activity.noBackupFilesDir, "exchange")
    private val resolver = activity.contentResolver
    private var pending: MethodChannel.Result? = null
    private var export: File? = null

    private fun start(intent: Intent, file: File?, result: MethodChannel.Result) {
        if (pending != null) return result.error("busy", null, null)
        pending = result
        export = file
        runCatching { activity.startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), 8202) }
            .onFailure { pending = null; export = null; result.error("documents", null, null) }
    }

    fun pick(result: MethodChannel.Result) =
        start(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*"), null, result)

    private external fun moveDocument(source: ByteArray, destination: ByteArray): Boolean

    fun add(path: String?, destination: String?, result: MethodChannel.Result) {
        runCatching {
            val src = File(checkNotNull(path))
            val dst = File(checkNotNull(destination))
            check(src.canonicalFile == src && dst.canonicalFile == dst && src.isFile && src.name == dst.name &&
                !dst.name.startsWith(".") && src.parentFile?.parentFile == File(base, "outbox") &&
                dst.parentFile?.parentFile == File(base, "folders"))
            System.loadLibrary("endlessnet_rdp")
            check(moveDocument(src.path.toByteArray(), dst.path.toByteArray()))
            src.parentFile?.delete()
        }.fold({ result.success(null) }, { result.error("selection", null, null) })
    }

    fun save(path: String?, result: MethodChannel.Result) {
        val file = path?.let { File(it) }
        if (file == null || !file.isFile || file.canonicalFile != file ||
            file.parentFile?.parentFile !in setOf(File(base, "inbox"), File(base, "folders"))) {
            return result.error("selection", null, null)
        }
        start(Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/octet-stream")
            .putExtra(Intent.EXTRA_TITLE, file.name), file, result)
    }

    fun finish(code: Int, status: Int, intent: Intent?): Boolean {
        if (code != 8202) return false
        val result = pending ?: return true
        pending = null
        val source = export
        export = null
        val uri = intent?.data
        if (status != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
            result.success(null)
            return true
        }
        Thread {
            val operation = runCatching {
                if (source != null) {
                    source.inputStream().use { input ->
                        checkNotNull(resolver.openOutputStream(uri, "wt")).use { output -> input.copyTo(output) }
                    }
                    source.path
                } else {
                    val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: "document"
                    require(name.isNotBlank() && name != "." && name != ".." && name.none { it.isISOControl() || it == '/' || it == '\\' })
                    val dir = File(base, "outbox/" + UUID.randomUUID())
                    check(dir.mkdirs())
                    val copy = File(dir, name)
                    try {
                        checkNotNull(resolver.openInputStream(uri)).use { input ->
                            copy.outputStream().use { output -> input.copyTo(output) }
                        }
                        copy.path
                    } catch (e: Exception) {
                        copy.delete()
                        dir.delete()
                        throw e
                    }
                }
            }
            activity.runOnUiThread {
                if (!activity.isDestroyed) operation.fold({ result.success(it) }, { result.error("document_io", null, null) })
            }
        }.start()
        return true
    }
}
