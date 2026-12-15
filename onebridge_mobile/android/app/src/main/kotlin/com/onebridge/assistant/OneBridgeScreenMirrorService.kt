package com.onebridge.assistant

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Dedicated Android Foreground Service (foregroundServiceType="mediaProjection")
 * active ONLY while the user explicitly shares their screen in view-only mode.
 * Displays an unmistakable privacy indicator with an immediate Stop button.
 */
class OneBridgeScreenMirrorService : Service() {

    companion object {
        const val CHANNEL_ID = "onebridge_screen_mirror_channel"
        const val NOTIFICATION_ID = 1042
        const val ACTION_START_MIRROR = "com.onebridge.action.START_SCREEN_MIRROR"
        const val ACTION_STOP_MIRROR = "com.onebridge.action.STOP_SCREEN_MIRROR"

        const val EXTRA_SESSION_ID = "session_id"
        const val EXTRA_PEER_NAME = "peer_name"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_DATA_INTENT = "data_intent"

        fun formatPrivacyNotification(peerName: String?): Pair<String, String> {
            val cleanPeer = peerName?.trim().orEmpty().ifEmpty { "Windows PC" }
            return "Sharing screen (View-only)" to "Sharing with $cleanPeer · Tap Stop to end immediately"
        }
    }

    private var activePeerName: String = "Windows PC"

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START_MIRROR
        if (action == ACTION_STOP_MIRROR) {
            OneBridgeScreenMirrorController.stopActiveMirror("notification_stop", stopServiceToo = false)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val sessionId = intent?.getStringExtra(EXTRA_SESSION_ID) ?: ""
        activePeerName = intent?.getStringExtra(EXTRA_PEER_NAME)?.takeIf { it.isNotBlank() } ?: "Windows PC"
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val projectionData: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra(EXTRA_DATA_INTENT, Intent::class.java)
        } else {
            intent?.getParcelableExtra(EXTRA_DATA_INTENT)
        }

        if (sessionId.isBlank() || resultCode != Activity.RESULT_OK || projectionData == null) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }

        val notif = buildPrivacyNotification(activePeerName)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
            } else {
                startForeground(NOTIFICATION_ID, notif)
            }
        } catch (t: Throwable) {
            OneBridgeNativeBridge.emitEvent(
                "screen_mirror_error",
                mapOf("session_id" to sessionId, "error" to (t.message ?: "Foreground permission error")),
            )
            stopSelf()
            return START_NOT_STICKY
        }

        OneBridgeScreenMirrorController.beginMediaProjectionSession(
            appContext = applicationContext,
            sessionId = sessionId,
            peerName = activePeerName,
            projectionData = projectionData,
        )
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        OneBridgeScreenMirrorController.stopActiveMirror("service_destroyed", stopServiceToo = false)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Screen Mirroring (Privacy)",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Persistent privacy indicator while sharing screen in view-only mode"
                setShowBadge(true)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    private fun buildPrivacyNotification(peerName: String): Notification {
        val (title, body) = formatPrivacyNotification(peerName)

        val openAppIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra("open_tab", "devices")
        }
        val openPending = PendingIntent.getActivity(
            this,
            21,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, OneBridgeScreenMirrorService::class.java).apply {
            action = ACTION_STOP_MIRROR
        }
        val stopPending = PendingIntent.getService(
            this,
            22,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_onebridge_notif)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setContentIntent(openPending)
            .addAction(0, "Stop sharing", stopPending)
            .build()
    }
}
