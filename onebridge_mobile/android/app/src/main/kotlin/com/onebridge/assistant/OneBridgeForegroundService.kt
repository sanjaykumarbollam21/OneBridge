package com.onebridge.assistant

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class OneBridgeForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "onebridge_listening_channel"
        const val NOTIFICATION_ID = 1001
        const val ACTION_START = "com.onebridge.action.START"
        const val ACTION_STOP = "com.onebridge.action.STOP"
        const val ACTION_RESTART_LISTENING = "com.onebridge.action.RESTART_LISTENING"
        const val ACTION_TAP_TO_TALK = "com.onebridge.action.TAP_TO_TALK"
        const val ACTION_MANAGE = "com.onebridge.action.MANAGE"
        const val ACTION_DISCONNECT = "com.onebridge.action.DISCONNECT"
        const val EXTRA_PEER_NAME = "peer_name"
        const val EXTRA_CONNECTED = "connected"

        fun formatStatusNotification(
            listening: Boolean,
            connected: Boolean,
            peerName: String?
        ): Pair<String, String> {
            if (listening) {
                return "OneBridge is listening." to "Speak your command now."
            }
            if (!connected) {
                return "Connecting to OneBridge..." to "Waiting for Hub connection."
            }
            val cleanPeer = peerName?.trim().orEmpty()
            return if (cleanPeer.isNotEmpty()) {
                "Your devices are connected." to "Connected to $cleanPeer."
            } else {
                "Connected to OneBridge Hub." to "Tap Manage to view devices."
            }
        }
    }

    private var isListening: Boolean = false
    private var isHubConnected: Boolean = true
    private var connectedPeerName: String? = null
    private var connectedSinceMs: Long = System.currentTimeMillis()

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START

        when (action) {
            ACTION_STOP, ACTION_DISCONNECT -> {
                isListening = false
                isHubConnected = false
                if (action == ACTION_DISCONNECT) {
                    OneBridgeNativeBridge.emitEvent("service_disconnect", emptyMap())
                }
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_MANAGE -> {
                OneBridgeNativeBridge.emitEvent("open_tab", mapOf("tab" to "devices"))
                val manageIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra("open_tab", "devices")
                }
                if (manageIntent != null) {
                    startActivity(manageIntent)
                }
            }
            ACTION_TAP_TO_TALK -> {
                OneBridgeNativeBridge.emitEvent("tap_to_talk", mapOf("source" to "notification"))
                val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra("tap_to_talk", true)
                }
                if (launchIntent != null) {
                    startActivity(launchIntent)
                }
            }
            ACTION_RESTART_LISTENING -> {
                isListening = true
                startStickyForeground(true)
            }
            else -> {
                isListening = false
                if (intent?.hasExtra(EXTRA_CONNECTED) == true) {
                    val nowConnected = intent.getBooleanExtra(EXTRA_CONNECTED, true)
                    if (nowConnected && !isHubConnected) {
                        connectedSinceMs = System.currentTimeMillis()
                    }
                    isHubConnected = nowConnected
                }
                if (intent?.hasExtra(EXTRA_PEER_NAME) == true) {
                    connectedPeerName = intent.getStringExtra(EXTRA_PEER_NAME)
                }
                startStickyForeground(false)
            }
        }

        // START_STICKY ensures Android restarts the service if killed by memory pressure
        return START_STICKY
    }

    private fun startStickyForeground(listening: Boolean) {
        try {
            val notif = buildNotification(listening)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NOTIFICATION_ID, notif)
            }
        } catch (e: SecurityException) {
            android.util.Log.w("OneBridgeForegroundService", "FGS permission missing: ${e.message}")
            stopSelf()
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Link to OneBridge",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows device connection status with quick Manage and Disconnect actions"
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(listening: Boolean): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val manageIntent = Intent(this, OneBridgeForegroundService::class.java).apply {
            action = ACTION_MANAGE
        }
        val managePendingIntent = PendingIntent.getService(
            this,
            1,
            manageIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val disconnectIntent = Intent(this, OneBridgeForegroundService::class.java).apply {
            action = ACTION_DISCONNECT
        }
        val disconnectPendingIntent = PendingIntent.getService(
            this,
            2,
            disconnectIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val talkIntent = Intent(this, OneBridgeForegroundService::class.java).apply {
            action = ACTION_TAP_TO_TALK
        }
        val talkPendingIntent = PendingIntent.getService(
            this,
            3,
            talkIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val (title, content) = formatStatusNotification(listening, isHubConnected, connectedPeerName)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(content)
            .setSmallIcon(R.drawable.ic_onebridge_notif)
            .setColor(0xFFB8733E.toInt())
            .setWhen(connectedSinceMs)
            .setShowWhen(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .addAction(0, "Manage", managePendingIntent)
            .addAction(0, "Disconnect", disconnectPendingIntent)
            .addAction(0, "Tap to Talk", talkPendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
