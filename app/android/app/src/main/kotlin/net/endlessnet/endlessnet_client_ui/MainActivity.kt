package net.endlessnet.endlessnet_client_ui

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.os.Build
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.net.InetAddresses
import android.net.Uri
import android.net.VpnService
import android.os.IBinder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.SecureRandom
import java.util.concurrent.TimeUnit
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    // WinPR uses JNI for Unicode conversion. Dart FFI alone does not run JNI_OnLoad.
    private val rdpReady by lazy { runCatching { System.loadLibrary("endlessnet_rdp") }.isSuccess }
    private val documents by lazy { AndroidDocuments(this) }
    private val updates by lazy { ApkUpdates(this) }
    private val lock = Any()
    private val settings by lazy { ManagedSettingsBridge(applicationContext) }
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_APPLICATION_RESTRICTIONS_CHANGED) settings.notifyChanged()
        }
    }
    private var watchingSettings = false
    private var process: java.lang.Process? = null
    private var disconnectRequested = false
    private var starting = false
    private var closed = false
    private var mode: String? = null
    private var connection: ServiceConnection? = null
    @Volatile private var status = "IDLE"
    @Volatile private var login: String? = null
    @Volatile private var registered = false

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "net.endlessnet/client")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "addDocument" -> documents.add(call.argument<String>("path"), call.argument<String>("destination"), result)
                "pickDocument" -> documents.pick(result)
                "saveDocument" -> documents.save(call.argument<String>("path"), result)
                "remoteSocket" -> result.success(if (rdpReady) File(noBackupFilesDir, "enrollment/rdp.sock").path else null)
                "readSessionRequest" -> {
                    val file = android.util.AtomicFile(File(noBackupFilesDir, "session-request"))
                    try {
                        result.success(file.readFully())
                    } catch (_: java.io.FileNotFoundException) {
                        result.success(null)
                    } catch (_: java.io.IOException) {
                        result.error("request_unavailable", null, null)
                    }
                }
                "saveSessionRequest" -> {
                    val bytes = call.arguments as ByteArray
                    val file = android.util.AtomicFile(File(noBackupFilesDir, "session-request"))
                    try {
                        val stream = file.startWrite()
                        try {
                            stream.write(bytes)
                            file.finishWrite(stream)
                        } catch (e: java.io.IOException) {
                            file.failWrite(stream)
                            throw e
                        }
                        check(file.readFully().contentEquals(bytes))
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("request_unavailable", null, null)
                    }
                }
                "openSessionLogin" -> {
                    val url = Uri.parse(call.arguments as String)
                    if (url.scheme == "https" && url.encodedAuthority == "admin.endlessnet.ru" &&
                        url.query == null && url.fragment == null && url.pathSegments.size == 2 &&
                        url.pathSegments.first() == "native-login" &&
                        runCatching { startActivity(Intent(Intent.ACTION_VIEW, url)) }.isSuccess) {
                        result.success(null)
                    } else {
                        result.error("browser_unavailable", null, null)
                    }
                }
                "readPin", "replacePin" -> {
                    val scope = call.argument<String>("scope")
                    val value = call.argument<String>("value")
                    val expected = call.argument<String>("expected")
                    val hex = Regex("[0-9a-f]{64}")
                    val pins = getSharedPreferences("remote_pins", MODE_PRIVATE)
                    when {
                        scope == null || !scope.matches(hex) -> result.error("scope", null, null)
                        call.method == "readPin" -> result.success(pins.getString(scope, null))
                        value == null || !value.matches(hex) || pins.getString(scope, null) != expected -> result.success(false)
                        else -> result.success(pins.edit().putString(scope, value).commit())
                    }
                }
                "exchangeRoot" -> result.success(documents.base.path)
                "checkUpdate" -> updates.checkRelease(result)
                "installUpdate" -> updates.install(call.argument<String>("tag"), result) { percent ->
                    channel.invokeMethod("apkProgress", percent)
                }
                "settingsRpc" -> settings.call(call.argument<String>("method"), call.argument<ByteArray>("data"), result) { launch("settings") }
                "settingsClose" -> {
                    synchronized(lock) { if (mode == "settings") process?.destroy() }
                    result.success(null)
                }
                "status" -> result.success(mapOf("state" to status, "registered" to registered, "loginReady" to (login != null)))
                "deviceName" -> result.success(Build.MODEL.trim().ifBlank { "Android" })
                "enroll" -> {
                    val name = call.argument<String>("name")?.trim().orEmpty()
                    if (name.isBlank() || name.toByteArray().size > 128 || name.any { it.isISOControl() }) {
                        result.error("name", "Недопустимое имя", null)
                    } else {
                        launch("enroll", name)
                        result.success(null)
                    }
                }
                "connect" -> {
                    val consent = VpnService.prepare(this)
                    if (consent == null) launch("connect") else startActivityForResult(consent, 8201)
                    result.success(null)
                }
                "disconnect" -> {
                    val target = synchronized(lock) {
                        if (mode == "connect" && status != "ERROR") {
                            disconnectRequested = true
                            process
                        } else null
                    }
                    target?.destroy()
                    result.success(null)
                }
                "login" -> {
                    val url = login?.let(Uri::parse)
                    if (url != null && url.scheme == "https" && url.host == "admin.endlessnet.ru" &&
                        url.port == -1 && url.userInfo == null && url.path?.startsWith("/native-login/") == true) {
                        runCatching { startActivity(Intent(Intent.ACTION_VIEW, url)) }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Existing installations can connect immediately. Enrollment is explicit.
        registered = File(noBackupFilesDir, "enrollment/registered").isFile
        if (Build.VERSION.SDK_INT == 34 && !watchingSettings) {
            registerReceiver(receiver, IntentFilter(Intent.ACTION_APPLICATION_RESTRICTIONS_CHANGED), Context.RECEIVER_NOT_EXPORTED)
            watchingSettings = true
        }
    }

    override fun onResume() {
        super.onResume()
        settings.notifyChanged()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (documents.finish(requestCode, resultCode, data)) return
        if (requestCode == 8201 && resultCode == Activity.RESULT_OK) launch("connect")
    }

    private fun processOrNull(): java.lang.Process? = synchronized(lock) { process }

    private fun launch(operation: String, hostname: String? = null) {
        synchronized(lock) {
            if (closed || starting || process != null) return
            starting = true
            mode = operation
            if (operation != "settings") status = if (operation == "connect") "VPN_CONNECTING" else "ENROLLING"
        }
        Thread {
            var child: java.lang.Process? = null
            var enrollmentResult: String? = null
            try {
                val vault = EnrollmentStorage(applicationContext)
                val directory = File(noBackupFilesDir, "enrollment")
                val id = vault.installationId()
                val key = vault.load() ?: run {
                    check(!File(directory, "profile").exists())
                    ByteArray(32).also { SecureRandom().nextBytes(it); vault.save(it) }
                }
                try {
                    check(key.size == 32)
                    settings.snapshot()
                    val binary = File(applicationInfo.nativeLibraryDir, "libendlessnet.so")
                    synchronized(lock) {
                        check(!closed)
                        if (disconnectRequested) return@Thread
                        child = ProcessBuilder(binary.path, directory.path, id, operation)
                            .apply {
                                if (hostname != null) environment()["ENDLESSNET_ANDROID_HOSTNAME"] = hostname
                            }
                            .redirectError(File("/dev/null")).start()
                        process = child
                    }
                    val owned = checkNotNull(child)
                    owned.outputStream.write(key)
                    owned.outputStream.flush()
                    runOnUiThread { if (!closed && processOrNull() === owned) settings.attached(owned) }
                } finally {
                    key.fill(0)
                }
                val owned = checkNotNull(child)
                owned.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        when {
                            line.startsWith("SETTINGS_RESULT ") || line.startsWith("SETTINGS_ERROR ") ->
                                runOnUiThread { settings.reply(owned, line) }
                            line.startsWith("VPN_OPEN ") -> runOnUiThread {
                                if (owned == processOrNull()) {
                                    runCatching { bindTunnel(line.removePrefix("VPN_OPEN ")) }.onFailure { owned.destroy() }
                                }
                            }
                            line.startsWith("ENROLLMENT_PHASE_REGISTERED ") -> {
                                File(directory, "registered").writeText("registered")
                                login = null
                                registered = true
                                status = "REGISTERED"
                            }
                            line == "ENROLLMENT_PHASE_DENIED client.registration.quota_exhausted" -> {
                                login = null
                                enrollmentResult = "QUOTA_EXHAUSTED"
                            }
                            line.startsWith("ENROLLMENT_PHASE_AWAITING_LOGIN https://") -> {
                                login = line.substringAfter(' ').substringBefore(' ')
                                status = "AWAITING_LOGIN"
                            }
                            line.startsWith("ENROLLMENT_PHASE_") -> {
                                login = null
                                status = "ENROLLING"
                            }
                            line.startsWith("VPN_REGISTRATION_REQUIRED") -> {
                                File(directory, "registered").delete()
                                registered = false
                                status = "IDLE"
                            }
                            line == "VPN_INTERFACE_READY" -> status = "VPN_INTERFACE_READY"
                            line.startsWith("ERROR") -> reportFailure()
                        }
                    }
                }
                val code = owned.waitFor()
                if (code != 0 && code != 143) reportFailure()
            } catch (_: Exception) {
                reportFailure()
            } finally {
                child?.let { owned ->
                    if (owned.isAlive) {
                        owned.destroy()
                        if (!owned.waitFor(3, TimeUnit.SECONDS)) owned.destroyForcibly()
                    }
                }
                runOnUiThread {
                    settings.detached(child)
                    connection?.let { unbindService(it) }
                    connection = null
                    synchronized(lock) {
                        if (mode == "enroll" && !registered && status != "ERROR") {
                            login = null
                            status = enrollmentResult ?: "ERROR"
                        }
                        if (mode == "connect" && status != "ERROR") status = if (registered) "REGISTERED" else "IDLE"
                        process = null
                        disconnectRequested = false
                        starting = false
                        mode = null
                    }
                }
            }
        }.start()
    }

    // Process.destroy() can close the reader while the VPN worker is exiting.
    // Only an explicit disconnect for this worker makes that exit expected.
    private fun reportFailure() = synchronized(lock) {
        if (!disconnectRequested) {
            login = null
            status = "ERROR"
        }
    }

    private fun bindTunnel(payload: String) {
        val previous = connection
        val record = JSONObject(payload)
        val socket = File(record.getString("Path")).canonicalFile
        check(socket.parentFile == File(noBackupFilesDir, "enrollment").canonicalFile)
        val routes = record.getJSONObject("Routes")
        fun prefix(value: String): TunnelPrefix {
            val parts = value.split('/')
            require(parts.size == 2 && parts[1] == "32")
            return TunnelPrefix(InetAddresses.parseNumericAddress(parts[0]), 32)
        }
        val peers = routes.getJSONArray("Peers")
        val config = VerifiedTunnelConfiguration(
            listOf(prefix(routes.getString("Local"))),
            List(peers.length()) { index -> prefix(peers.getString(index)) },
            routes.getInt("MTU"),
        )
        val intent = Intent(this, EndlessNetVpnService::class.java).setAction("net.endlessnet.VPN_OWNER")
        val owner = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                Thread {
                    val result = runCatching { (binder as EndlessNetVpnService.TunnelBinder).start(config, socket) }
                    runOnUiThread {
                        if (connection === this) {
                            if (result.isFailure) processOrNull()?.destroy()
                            unbindService(this)
                            connection = null
                        }
                    }
                }.start()
            }
            override fun onServiceDisconnected(name: ComponentName) { if (connection === this) processOrNull()?.destroy() }
        }
        check(bindService(intent, owner, Context.BIND_AUTO_CREATE))
        connection = owner
        previous?.let { unbindService(it) }
    }

    override fun onDestroy() {
        synchronized(lock) {
            closed = true
            process?.destroy()
        }
        connection?.let { unbindService(it) }
        connection = null
        if (watchingSettings) unregisterReceiver(receiver)
        settings.close()
        super.onDestroy()
    }
}
