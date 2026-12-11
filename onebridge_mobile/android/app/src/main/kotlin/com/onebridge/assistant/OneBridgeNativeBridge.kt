package com.onebridge.assistant

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Central in-process event dispatcher bridging Android native services
 * (NotificationListener, CallMonitor, TelephonyActions, ForegroundService)
 * to the Flutter UI & WebSocket engine.
 */
object OneBridgeNativeBridge {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun attachSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun emitEvent(type: String, payload: Map<String, Any?>) {
        val data = HashMap<String, Any?>(payload)
        data["event_type"] = type
        mainHandler.post {
            eventSink?.success(data)
        }
    }
}
