package net.endlessnet.endlessnet_client_ui

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.net.LocalSocket
import android.net.LocalSocketAddress
import android.net.VpnService
import android.os.Binder
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.Process
import java.io.File
import java.net.InetAddress

internal data class TunnelPrefix(val address: InetAddress, val length: Int)
internal data class VerifiedTunnelConfiguration(
    val addresses: List<TunnelPrefix>,
    val routes: List<TunnelPrefix>,
    val mtu: Int,
)

class EndlessNetVpnService : VpnService() {
    internal inner class TunnelBinder : Binder() {
        fun start(config: VerifiedTunnelConfiguration, socketFile: File) {
            runTunnel(config, socketFile)
        }

    }

    override fun onBind(intent: Intent?): IBinder? =
        if (intent?.action == "net.endlessnet.VPN_OWNER") TunnelBinder() else super.onBind(intent)

    private var activeBridge: LocalSocket? = null

    /** Run on the VPN owner thread after consent and network-map verification. */
    internal fun runTunnel(config: VerifiedTunnelConfiguration, socketFile: File) {
        require(config.addresses.isNotEmpty() && config.routes.isNotEmpty())
        check(prepare(this) == null)
        val bridge = LocalSocket()
        synchronized(this) {
            activeBridge?.close()
            activeBridge = bridge
        }
        try {
            bridge.connect(LocalSocketAddress(socketFile.path, LocalSocketAddress.Namespace.FILESYSTEM))
            check(bridge.peerCredentials.uid == Process.myUid())
            val builder = Builder().setSession("EndlessNet").setMtu(config.mtu)
            config.addresses.forEach { builder.addAddress(it.address, it.length) }
            config.routes.forEach { builder.addRoute(it.address, it.length) }

            val tunnel = checkNotNull(builder.establish())
            tunnel.use {
                showForegroundNotification()
                bridge.setFileDescriptorsForSend(arrayOf(it.fileDescriptor))
                bridge.outputStream.write(1)
                while (bridge.inputStream.read() == 2) {
                    val descriptors = bridge.ancillaryFileDescriptors.orEmpty()
                    val sockets = descriptors.map { ParcelFileDescriptor.dup(it) }
                    descriptors.forEach { android.system.Os.close(it) }
                    val protected = try {
                        sockets.size == 1 && protect(sockets.single().fd)
                    } finally {
                        sockets.forEach { it.close() }
                    }
                    bridge.outputStream.write(if (protected) 1 else 0)
                }
            }
        } finally {
            synchronized(this) {
                if (activeBridge === bridge) {
                    activeBridge = null
                    stopForeground(STOP_FOREGROUND_REMOVE)
                }
            }
            bridge.close()
        }
    }

    private fun showForegroundNotification() {
        val channel = "endlessnet-vpn"
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(channel, "Подключение к сети", NotificationManager.IMPORTANCE_LOW)
        )
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        startForeground(105, Notification.Builder(this, channel)
            .setSmallIcon(android.R.drawable.stat_sys_warning)
            .setContentTitle("Частная сеть EndlessNet")
            .setContentIntent(open)
            .setOngoing(true)
            .build())
    }

    override fun onRevoke() {
        synchronized(this) { activeBridge?.close() }
        super.onRevoke()
    }

    override fun onDestroy() {
        synchronized(this) { activeBridge?.close() }
        super.onDestroy()
    }
}
