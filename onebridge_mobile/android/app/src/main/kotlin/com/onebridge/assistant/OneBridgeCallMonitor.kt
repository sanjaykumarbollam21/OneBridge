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

class OneBridgeCallMonitor(private val context: Context) {
    private val telephonyManager = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
    private var telephonyCallback: TelephonyCallback? = null
    @Suppress("DEPRECATION")
    private var legacyListener: PhoneStateListener? = null
    private var currentCallId: String? = null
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
        val mapped = when (state) {
            TelephonyManager.CALL_STATE_RINGING -> "ringing"
            TelephonyManager.CALL_STATE_OFFHOOK -> "active"
            else -> "ended"
        }

        if (mapped == "ringing" && currentCallId == null) {
            currentCallId = "call-${UUID.randomUUID().toString().take(8)}"
        } else if (mapped == "ended" && currentCallId == null) {
            return
        }

        val callId = currentCallId ?: "call-${UUID.randomUUID().toString().take(8)}"
        val contactName = if (!incomingNumber.isNullOrBlank()) lookupContactName(incomingNumber) else null

        OneBridgeNativeBridge.emitEvent(
            "call_state",
            mapOf(
                "call_id" to callId,
                "state" to mapped,
                "contact_name" to contactName,
                "phone_number" to incomingNumber,
            )
        )

        if (mapped == "ended") {
            currentCallId = null
        }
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
