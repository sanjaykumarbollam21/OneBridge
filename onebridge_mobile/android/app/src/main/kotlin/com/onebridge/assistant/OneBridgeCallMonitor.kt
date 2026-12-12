package com.onebridge.assistant

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import android.telephony.PhoneStateListener
import android.telephony.TelephonyCallback
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat
import java.util.UUID

data class CallTransition(
    val callId: String,
    val state: String,
    val direction: String,
)

class CallStateTracker {
    private var currentCallId: String? = null
    private var currentDirection: String? = null

    fun onTelephonyState(
        state: Int,
        newId: () -> String = { "call-${UUID.randomUUID().toString().take(8)}" },
    ): CallTransition? {
        val mapped = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "active"
            else -> "ended"
        }

        if (mapped == "ended") {
            val activeId = currentCallId ?: return null
            val activeDirection = currentDirection ?: "incoming"
            currentCallId = null
            currentDirection = null
            return CallTransition(
                callId = activeId,
                state = "ended",
                direction = activeDirection,
            )
        }

        if (currentCallId == null) {
            currentCallId = newId()
            currentDirection = if (mapped == "ringing") "incoming" else "outgoing"
        }

        val callId = currentCallId!!
        val direction = currentDirection ?: if (mapped == "ringing") "incoming" else "outgoing"
        return CallTransition(
            callId = callId,
            state = mapped,
            direction = direction,
        )
    }
}

class OneBridgeCallMonitor(private val context: Context) {
    private val telephonyManager = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
    private var telephonyCallback: TelephonyCallback? = null
    @Suppress("DEPRECATION")
    private var legacyListener: PhoneStateListener? = null
    private val tracker = CallStateTracker()
    private var registered = false

    fun start() {
        if (registered || telephonyManager == null) return
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_PHONE_STATE) != PackageManager.PERMISSION_GRANTED) {
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val cb = object : TelephonyCallback(), TelephonyCallback.CallStateListener {
                override fun onCallStateChanged(state: Int) {
                    dispatchState(state, null)
                }
            }
            telephonyCallback = cb
            telephonyManager.registerTelephonyCallback(context.mainExecutor, cb)
            registered = true
        } else {
            @Suppress("DEPRECATION")
            val listener = object : PhoneStateListener() {
                @Deprecated("Deprecated in Java")
                override fun onCallStateChanged(state: Int, phoneNumber: String?) {
                    dispatchState(state, phoneNumber)
                }
            }
            legacyListener = listener
            @Suppress("DEPRECATION")
            telephonyManager.listen(listener, PhoneStateListener.LISTEN_CALL_STATE)
            registered = true
        }
    }

    fun stop() {
        if (!registered || telephonyManager == null) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            telephonyCallback?.let { telephonyManager.unregisterTelephonyCallback(it) }
            telephonyCallback = null
        } else {
            @Suppress("DEPRECATION")
            legacyListener?.let { telephonyManager.listen(it, PhoneStateListener.LISTEN_NONE) }
            legacyListener = null
        }
        registered = false
    }

    private fun dispatchState(state: Int, incomingNumber: String?) {
        val transition = tracker.onTelephonyState(state) ?: return
        val contactName = if (!incomingNumber.isNullOrBlank()) lookupContactName(incomingNumber) else null

        OneBridgeNativeBridge.emitEvent(
            "call_state",
            mapOf(
                "call_id" to transition.callId,
                "state" to transition.state,
                "direction" to transition.direction,
                "contact_name" to contactName,
                "phone_number" to incomingNumber,
            )
        )
    }

    private fun lookupContactName(number: String): String? {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return null
        }
        return try {
            val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(number))
            context.contentResolver.query(uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Throwable) {
            null
        }
    }
}
