package com.beru.assistant

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class BeruForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "beru_listening_channel"
        const val NOTIFICATION_ID = 1001
        const val ACTION_START = "com.beru.action.START"
        const val ACTION_STOP = "com.beru.action.STOP"
        const val ACTION_RESTART_LISTENING = "com.beru.action.RESTART_LISTENING"
        const val ACTION_TAP_TO_TALK = "com.beru.action.TAP_TO_TALK"
    }

    private var isListening: Boolean = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START

        when (action) {
            ACTION_STOP -> {
                isListening = false
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            ACTION_TAP_TO_TALK -> {
                BeruNativeBridge.emitEvent("tap_to_talk", mapOf("source" to "notification"))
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
            android.util.Log.w("BeruForegroundService", "FGS permission missing: ${e.message}")
            stopSelf()
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "OneBridge Assistant Background Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps OneBridge connected to the hub with Tap to Talk access"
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

        val talkIntent = Intent(this, BeruForegroundService::class.java).apply {
            action = ACTION_TAP_TO_TALK
        }
        val talkPendingIntent = PendingIntent.getService(
            this,
            1,
            talkIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = if (listening) "OneBridge is listening" else "OneBridge is connected"
        val content = if (listening) "Speak your command now" else "Connected to Hub • Tap to Talk anytime"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(content)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentIntent(pendingIntent)
            .addAction(android.R.drawable.ic_btn_speak_now, "Tap to Talk", talkPendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
