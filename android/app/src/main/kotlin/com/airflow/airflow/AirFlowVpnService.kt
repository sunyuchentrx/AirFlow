package com.airflow.airflow

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor

class AirFlowVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.airflow.airflow.VPN_START"
        const val ACTION_STOP = "com.airflow.airflow.VPN_STOP"
        private const val CHANNEL_ID = "airflow_vpn"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        var activeInstance: AirFlowVpnService? = null
            private set

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var activeTunFd: Int = -1
            private set

        @Volatile
        var onEstablishedListener: ((Int) -> Unit)? = null
    }

    private var vpnInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return when (intent?.action) {
            ACTION_STOP -> {
                stopVpn()
                START_NOT_STICKY
            }
            ACTION_START -> {
                startVpn()
                START_STICKY
            }
            else -> START_NOT_STICKY
        }
    }

    private fun startVpn() {
        createNotificationChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        if (vpnInterface != null || activeTunFd >= 0) {
            onEstablishedListener?.invoke(activeTunFd)
            return
        }

        val builder = Builder()
            .setSession("AirFlow")
            .setMtu(9000)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("172.19.0.2")

        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Exception) {
            // Best-effort loop prevention.
        }

        val pfd = builder.establish()
        if (pfd != null) {
            vpnInterface = pfd
            activeInstance = this
            isRunning = true
            val detachedFd = pfd.detachFd()
            vpnInterface = null
            activeTunFd = detachedFd
            onEstablishedListener?.invoke(detachedFd)
        } else {
            onEstablishedListener?.invoke(-1)
            stopSelf()
        }
    }

    fun protectSocket(fd: Int): Boolean {
        return try {
            protect(fd)
        } catch (_: Exception) {
            false
        }
    }

    private fun stopVpn() {
        try {
            vpnInterface?.close()
        } catch (_: Exception) {
        }
        vpnInterface = null
        activeTunFd = -1
        isRunning = false
        activeInstance = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onRevoke() {
        stopVpn()
        super.onRevoke()
    }

    override fun onDestroy() {
        if (isRunning) {
            stopVpn()
        }
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "AirFlow VPN",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "AirFlow 后台连接状态通知"
                setShowBadge(false)
            }
            manager?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("AirFlow")
            .setContentText("已安全连接")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()
    }
}
