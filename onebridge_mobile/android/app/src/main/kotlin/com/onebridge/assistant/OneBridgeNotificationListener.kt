package com.onebridge.assistant

import android.app.Notification
import android.app.RemoteInput
import android.content.Intent
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.ConcurrentHashMap

class OneBridgeNotificationListener : NotificationListenerService() {

    companion object {
        @Volatile
        private var instance: OneBridgeNotificationListener? = null
        private val replyActions = ConcurrentHashMap<String, Notification.Action>()
        private val notificationKeys = ConcurrentHashMap<String, String>()

        fun replyToNotification(notifId: String, replyText: String): Boolean {
            val service = instance ?: return false
            val action = replyActions[notifId] ?: return false
            val remoteInputs = action.remoteInputs ?: return false
            if (remoteInputs.isEmpty()) return false

            return try {
                val intent = Intent()
                val bundle = Bundle()
                for (ri in remoteInputs) {
                    bundle.putCharSequence(ri.resultKey, replyText)
                }
                RemoteInput.addResultsToIntent(remoteInputs, intent, bundle)
                action.actionIntent.send(service, 0, intent)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun dismissNotificationById(notifId: String): Boolean {
            val service = instance ?: return false
            val key = notificationKeys[notifId] ?: return false
            return try {
                service.cancelNotification(key)
                replyActions.remove(notifId)
                notificationKeys.remove(notifId)
                true
            } catch (_: Throwable) {
                false
            }
        }

        fun clearAllMirrored(): Boolean {
            val service = instance ?: return false
            return try {
                service.cancelAllNotifications()
                replyActions.clear()
                notificationKeys.clear()
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        instance = this
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        if (instance === this) {
            instance = null
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        if (sbn.packageName == packageName) return

        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
            ?: ""

        val notifId = "${sbn.packageName}:${sbn.id}:${sbn.tag ?: ""}"
        notificationKeys[notifId] = sbn.key

        val replyAction = findReplyAction(sbn.notification)
        val canReply = replyAction != null
        if (replyAction != null) {
            replyActions[notifId] = replyAction
        }

        val appName = try {
            val pm = applicationContext.packageManager
            val appInfo = pm.getApplicationInfo(sbn.packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (_: Throwable) {
            sbn.packageName
        }

        OneBridgeNativeBridge.emitEvent(
            "notification_posted",
            mapOf(
                "id" to notifId,
                "package_name" to sbn.packageName,
                "app_name" to appName,
                "title" to title,
                "body" to body,
                "timestamp" to (sbn.postTime / 1000.0),
                "can_reply" to canReply,
            )
        )
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn ?: return
        val notifId = "${sbn.packageName}:${sbn.id}:${sbn.tag ?: ""}"
        replyActions.remove(notifId)
        notificationKeys.remove(notifId)
        OneBridgeNativeBridge.emitEvent(
            "notification_removed",
            mapOf("id" to notifId)
        )
    }

    private fun findReplyAction(notification: Notification): Notification.Action? {
        val actions = notification.actions ?: return null
        for (action in actions) {
            val remoteInputs = action.remoteInputs
            if (remoteInputs != null && remoteInputs.isNotEmpty()) {
                return action
            }
        }
        return null
    }
}
