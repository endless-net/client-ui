package net.endlessnet.endlessnet_client_ui

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.HttpsURLConnection
import org.json.JSONObject

internal class ApkUpdates(private val activity: Activity) {
    private val pm = activity.packageManager
    private val busy = AtomicBoolean()
    private val packageName = activity.packageName
    private val release = "https://api.github.com/repos/endless-net/client-ui/releases/latest"
    private val artifact = "endlessnet-android.apk"
    private val installed get() = pm.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
    private data class Offer(val tag: String, val code: Long, val size: Long, val digest: String)
    private class RateLimited : Exception()
    private class TemporaryFailure : java.io.IOException()

    private fun errorCode(error: Throwable): String = when (error) {
        is RateLimited -> "update_rate_limited"
        is javax.net.ssl.SSLException -> "update_tls"
        is java.io.IOException -> "update_unavailable"
        else -> "update_failed"
    }

    private fun <T> read(url: String, action: (InputStream) -> T): T {
        var next = URL(url)
        repeat(5) {
            require(next.protocol == "https" && next.port == -1 && next.userInfo == null &&
                next.host in setOf("api.github.com", "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"))
            val connection = next.openConnection() as HttpsURLConnection
            try {
                connection.sslSocketFactory = ReleaseSockets()
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 15000
                connection.readTimeout = 30000
                connection.useCaches = false
                connection.setRequestProperty("User-Agent", "EndlessNet-Android")
                when (connection.responseCode) {
                    200 -> return connection.inputStream.use(action)
                    301, 302, 303, 307, 308 -> next = URL(next, checkNotNull(connection.getHeaderField("Location")))
                    429 -> throw RateLimited()
                    403 -> {
                        if (connection.getHeaderField("X-RateLimit-Remaining") == "0" ||
                            connection.getHeaderField("Retry-After") != null) throw RateLimited()
                        error("release forbidden")
                    }
                    408, 500, 502, 503, 504 -> throw TemporaryFailure()
                    else -> error("release unavailable")
                }
            } finally { connection.disconnect() }
        }
        error("redirect limit")
    }

    private fun latest(): Offer {
        val json = read(release) { input ->
            val bytes = java.io.ByteArrayOutputStream()
            copy(input, bytes, 1024L * 1024)
            JSONObject(bytes.toString("UTF-8"))
        }
        check(!json.getBoolean("draft") && !json.getBoolean("prerelease"))
        val tag = json.getString("tag_name")
        val version = checkNotNull(Regex("""v0\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,5})""").matchEntire(tag))
        val code = version.groupValues[1].toLong() * 1000000 + version.groupValues[2].toLong() + 1
        check(code <= 2100000000)
        val assets = json.getJSONArray("assets")
        val file = (0 until assets.length()).map { assets.getJSONObject(it) }.single { it.getString("name") == artifact }
        val digest = file.getString("digest")
        check(digest.matches(Regex("sha256:[a-f0-9]{64}")))
        val size = file.getLong("size")
        check(size in 1L..(512L * 1024 * 1024))
        return Offer(tag, code, size, digest)
    }

    private fun copy(input: InputStream, output: OutputStream, limit: Long, onProgress: ((Int) -> Unit)? = null): Long {
        var lastPercent = 0
        val buffer = ByteArray(65536)
        var count = 0L
        while (true) {
            val n = input.read(buffer)
            if (n < 0) return count
            count += n
            check(count <= limit && !activity.isDestroyed)
            output.write(buffer, 0, n)
            if (onProgress != null) {
                val percent = (count * 100 / limit).toInt()
                if (percent > lastPercent) {
                    lastPercent = percent
                    onProgress(percent)
                }
            }
        }
    }

    private fun run(result: MethodChannel.Result, work: () -> (() -> Any?)) {
        if (!busy.compareAndSet(false, true)) return result.error("busy", null, null)
        Thread {
            val completion = runCatching { work() }
            activity.runOnUiThread {
                busy.set(false)
                if (!activity.isDestroyed) {
                    runCatching { completion.getOrThrow().invoke() }
                        .fold({ result.success(it) }, { result.error(errorCode(it), null, null) })
                }
            }
        }.start()
    }

    fun checkRelease(result: MethodChannel.Result) = run(result) {
        val current = installed
        val offer = latest()
        val data = mapOf("current" to current.versionName, "tag" to offer.tag.takeIf { offer.code > current.longVersionCode })
        return@run { data }
    }

    private fun signer(info: PackageInfo) = checkNotNull(info.signingInfo).apkContentsSigners.single()

    fun install(tag: String?, result: MethodChannel.Result, onProgress: (Int?) -> Unit) {
        // A null percentage marks verification after the download.
        fun report(percent: Int?) = activity.runOnUiThread {
            if (!activity.isDestroyed) onProgress(percent)
        }

        if (!pm.canRequestPackageInstalls()) {
            runCatching { activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))) }
                .fold({ result.success("permission") }, { result.error("permission", null, null) })
            return
        }
        run(result) {
            val offer = latest()
            check(tag == offer.tag && offer.code > installed.longVersionCode)
            val dir = File(activity.cacheDir, "updates")
            check(dir.mkdirs() || dir.isDirectory)
            val file = File.createTempFile("update-", ".apk", dir)
            try {
                dir.listFiles()?.filter { it != file && it.name.endsWith(".apk") }?.forEach { it.delete() }
                val sha = MessageDigest.getInstance("SHA-256")
                report(0)
                read("https://github.com/endless-net/client-ui/releases/download/$tag/$artifact") { input ->
                    java.security.DigestOutputStream(file.outputStream(), sha).use {
                        check(copy(input, it, offer.size, ::report) == offer.size)
                    }
                }
                report(null)
                check("sha256:" + sha.digest().joinToString("") { "%02x".format(it) } == offer.digest)
                val info = checkNotNull(pm.getPackageArchiveInfo(file.path, PackageManager.GET_SIGNING_CERTIFICATES))
                check(info.packageName == packageName && info.longVersionCode == offer.code &&
                    "v" + info.versionName == tag && signer(info) == signer(installed))
                check(latest() == offer)
                val uri = FileProvider.getUriForFile(activity, "$packageName.updates", file)
                return@run {
                    check(offer.code > installed.longVersionCode && pm.canRequestPackageInstalls())
                    activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                    "installer"
                }
            } catch (e: Exception) {
                file.delete()
                throw e
            }
        }
    }
}

private class ReleaseSockets : javax.net.ssl.SSLSocketFactory() {
    private val factory = HttpsURLConnection.getDefaultSSLSocketFactory()
    private fun secure(socket: java.net.Socket) = (socket as javax.net.ssl.SSLSocket).apply {
        enabledProtocols = arrayOf("TLSv1.3")
    }
    override fun getDefaultCipherSuites() = factory.defaultCipherSuites
    override fun getSupportedCipherSuites() = factory.supportedCipherSuites
    override fun createSocket() = secure(factory.createSocket())
    override fun createSocket(s: java.net.Socket, h: String, p: Int, close: Boolean) = secure(factory.createSocket(s,h,p,close))
    override fun createSocket(h: String, p: Int) = secure(factory.createSocket(h,p))
    override fun createSocket(h: String, p: Int, a: java.net.InetAddress, b: Int) = secure(factory.createSocket(h,p,a,b))
    override fun createSocket(h: java.net.InetAddress, p: Int) = secure(factory.createSocket(h,p))
    override fun createSocket(h: java.net.InetAddress, p: Int, a: java.net.InetAddress, b: Int) = secure(factory.createSocket(h,p,a,b))
}
