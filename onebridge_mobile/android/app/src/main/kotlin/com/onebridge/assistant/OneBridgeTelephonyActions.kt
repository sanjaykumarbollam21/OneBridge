package com.onebridge.assistant

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.view.KeyEvent
import androidx.core.content.ContextCompat
import java.util.UUID

object OneBridgeTelephonyActions {
    private const val ACTION_SMS_SENT = "com.onebridge.assistant.SMS_SENT"
    private var flashlightOn = false
    private val EMERGENCY_NUMBERS = setOf("112", "911", "999", "100", "101", "102", "108", "181", "1091", "1098")
    private val KNOWN_APP_PACKAGES = mapOf(
        "whatsapp" to "com.whatsapp",
        "whatsapp business" to "com.whatsapp.w4b",
        "chrome" to "com.android.chrome",
        "google chrome" to "com.android.chrome",
        "edge" to "com.microsoft.emmx",
        "microsoft edge" to "com.microsoft.emmx",
        "firefox" to "org.mozilla.firefox",
        "brave" to "com.brave.browser",
        "youtube" to "com.google.android.youtube",
        "youtube music" to "com.google.android.apps.youtube.music",
        "yt music" to "com.google.android.apps.youtube.music",
        "gmail" to "com.google.android.gm",
        "maps" to "com.google.android.apps.maps",
        "google maps" to "com.google.android.apps.maps",
        "calendar" to "com.google.android.calendar",
        "google calendar" to "com.google.android.calendar",
        "play store" to "com.android.vending",
        "spotify" to "com.spotify.music",
        "instagram" to "com.instagram.android",
        "telegram" to "org.telegram.messenger",
        "discord" to "com.discord",
        "slack" to "com.Slack",
        "zoom" to "us.zoom.videomeetings",
        "teams" to "com.microsoft.teams",
        "outlook" to "com.microsoft.office.outlook",
        "phonepe" to "com.phonepe.app",
        "gpay" to "com.google.android.apps.nbu.paisa.user",
        "google pay" to "com.google.android.apps.nbu.paisa.user",
        "paytm" to "net.one97.paytm",
    )

    fun cleanAppQuery(raw: String): String =
        raw.trim().replace(Regex("\\s+app$", RegexOption.IGNORE_CASE), "").trim()

    fun resolveKnownPackage(appName: String): String? {
        val key = cleanAppQuery(appName).lowercase()
        return KNOWN_APP_PACKAGES[key]
    }

    private val appNormRegex = Regex("[^a-z0-9]+")

    fun normalizeAppToken(raw: String): String =
        raw.trim().lowercase().replace(appNormRegex, "")

    fun selectBestLaunchablePackage(
        rawQuery: String,
        candidates: List<Pair<String, String>>,
    ): String? {
        val raw = cleanAppQuery(rawQuery)
        if (raw.isEmpty() || candidates.isEmpty()) return null
        val lower = raw.lowercase()
        val normQuery = normalizeAppToken(raw)

        val knownPkg = resolveKnownPackage(raw)
        if (knownPkg != null) {
            val knownCandidate = candidates.firstOrNull { it.second.equals(knownPkg, ignoreCase = true) }
            if (knownCandidate != null) return knownCandidate.second
        }

        // 1. Exact case-insensitive label or package name
        candidates.firstOrNull { (label, pkg) ->
            label.trim().lowercase() == lower || pkg.lowercase() == lower
        }?.let { return it.second }

        if (normQuery.isEmpty()) return null

        // 2. Normalized exact match on label (handles spaces, hyphens, CamelCase spacing)
        candidates.firstOrNull { (label, _) ->
            normalizeAppToken(label) == normQuery
        }?.let { return it.second }

        // 3. Normalized label prefix match
        candidates.firstOrNull { (label, _) ->
            val nl = normalizeAppToken(label)
            nl.isNotEmpty() && nl.startsWith(normQuery)
        }?.let { return it.second }

        // 4. Normalized substring containment (either direction for >=2 char tokens)
        if (normQuery.length >= 2) {
            candidates.firstOrNull { (label, pkg) ->
                val nl = normalizeAppToken(label)
                val np = normalizeAppToken(pkg)
                nl.contains(normQuery) || (nl.length >= 2 && normQuery.contains(nl)) || np.contains(normQuery)
            }?.let { return it.second }
        }

        return null
    }

    fun computeBatteryPct(level: Int, scale: Int): Int {
        if (scale <= 0 || level < 0) return -1
        return ((level * 100f) / scale).toInt().coerceIn(0, 100)
    }

    fun getDeviceTelemetry(context: Context): Map<String, Any?> {
        var batteryPct: Int? = null
        var charging = false
        try {
            val batteryIntent = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            if (batteryIntent != null) {
                val level = batteryIntent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                val scale = batteryIntent.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
                val pct = computeBatteryPct(level, scale)
                if (pct >= 0) {
                    batteryPct = pct
                }
                val status = batteryIntent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                val plugged = batteryIntent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
                charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                    (status == BatteryManager.BATTERY_STATUS_FULL && plugged > 0) ||
                    plugged > 0
            }
        } catch (_: Throwable) {
        }

        var wifiConnected = false
        try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                    wifiConnected = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                } else {
                    @Suppress("DEPRECATION")
                    val info = cm.activeNetworkInfo
                    @Suppress("DEPRECATION")
                    wifiConnected = info?.isConnected == true && info.type == ConnectivityManager.TYPE_WIFI
                }
            }
        } catch (_: Throwable) {
        }

        return mapOf(
            "battery_pct" to batteryPct,
            "charging" to charging,
            "wifi_connected" to wifiConnected,
        )
    }

    fun normalizeNumber(raw: String): String {
        val digits = raw.trim().filter { it.isDigit() }
        if (digits.isEmpty()) return ""
        if (digits in EMERGENCY_NUMBERS) return digits
        val noZeros = digits.trimStart('0')
        if (noZeros in EMERGENCY_NUMBERS) return noZeros
        for (candidate in listOf(digits, noZeros)) {
            if (candidate.startsWith("91") && candidate.length >= 5) {
                val afterCc = candidate.substring(2).trimStart('0')
                if (afterCc in EMERGENCY_NUMBERS) return afterCc
            }
        }
        return digits
    }

    fun isEmergencyNumber(raw: String): Boolean {
        return normalizeNumber(raw) in EMERGENCY_NUMBERS
    }

    fun selectCallIntentAction(numberOrRecipient: String, hasCallPermission: Boolean, dialOnly: Boolean = false): String {
        if (dialOnly || isEmergencyNumber(numberOrRecipient)) {
            return Intent.ACTION_DIAL
        }
        return if (hasCallPermission) Intent.ACTION_CALL else Intent.ACTION_DIAL
    }

    fun quickSettingsIntentAction(setting: String, sdkInt: Int = Build.VERSION.SDK_INT): String? {
        return when (setting.lowercase()) {
            "wifi" -> if (sdkInt >= 29) Settings.Panel.ACTION_WIFI else Settings.ACTION_WIFI_SETTINGS
            "bluetooth" -> Settings.ACTION_BLUETOOTH_SETTINGS
            "data", "mobile_data" -> if (sdkInt >= 29) Settings.Panel.ACTION_INTERNET_CONNECTIVITY else Settings.ACTION_DATA_ROAMING_SETTINGS
            "brightness", "auto_rotate" -> Settings.ACTION_DISPLAY_SETTINGS
            "hotspot" -> Settings.ACTION_WIRELESS_SETTINGS
            "airplane_mode" -> Settings.ACTION_AIRPLANE_MODE_SETTINGS
            "battery_saver" -> Settings.ACTION_BATTERY_SAVER_SETTINGS
            else -> null
        }
    }

    fun brightnessQuickSettingsOutcome(canWriteSettings: Boolean): String {
        return if (canWriteSettings) "done" else "permission_missing"
    }

    fun handleQuickSettings(context: Context, setting: String, value: Int? = null): Map<String, Any?> {
        val target = setting.lowercase()
        if (target == "brightness") {
            val canWrite = Settings.System.canWrite(context)
            if (!canWrite) {
                return mapOf(
                    "ok" to false,
                    "result_status" to brightnessQuickSettingsOutcome(false),
                    "missing" to "WRITE_SETTINGS",
                    "error" to "WRITE_SETTINGS permission missing",
                    "setting" to setting
                )
            }
            return try {
                val pct = (value ?: 60).coerceIn(0, 100)
                val level255 = (pct * 255) / 100
                Settings.System.putInt(
                    context.contentResolver,
                    Settings.System.SCREEN_BRIGHTNESS_MODE,
                    Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
                )
                Settings.System.putInt(
                    context.contentResolver,
                    Settings.System.SCREEN_BRIGHTNESS,
                    level255
                )
                mapOf(
                    "ok" to true,
                    "result_status" to brightnessQuickSettingsOutcome(true),
                    "setting" to "brightness",
                    "value" to pct
                )
            } catch (e: Throwable) {
                mapOf(
                    "ok" to false,
                    "result_status" to "failed",
                    "error" to (e.message ?: "Failed to update brightness"),
                    "setting" to "brightness"
                )
            }
        }

        val action = quickSettingsIntentAction(target)
            ?: return mapOf(
                "ok" to false,
                "result_status" to "unsupported",
                "missing" to setting,
                "error" to "Unsupported quick_settings target: $setting",
                "setting" to setting
            )
        return try {
            val intent = Intent(action).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            mapOf(
                "ok" to true,
                "result_status" to "opened_ui",
                "status_text" to "opened panel",
                "setting" to target,
                "error" to null
            )
        } catch (e: Throwable) {
            mapOf(
                "ok" to false,
                "result_status" to "failed",
                "error" to (e.message ?: "Failed to open settings panel"),
                "setting" to target
            )
        }
    }

    fun answerCall(context: Context): Pair<Boolean, String?> {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.ANSWER_PHONE_CALLS) != PackageManager.PERMISSION_GRANTED) {
            return false to "ANSWER_PHONE_CALLS permission missing"
        }
        val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
            ?: return false to "TelecomManager unavailable"
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                @Suppress("DEPRECATION")
                telecom.acceptRingingCall()
                true to null
            } else {
                false to "Requires Android 8.0+"
            }
        } catch (e: Throwable) {
            false to (e.message ?: "CALL_ENDED")
        }
    }

    fun endCall(context: Context): Pair<Boolean, String?> {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.ANSWER_PHONE_CALLS) != PackageManager.PERMISSION_GRANTED) {
            return false to "ANSWER_PHONE_CALLS permission missing"
        }
        val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
            ?: return false to "TelecomManager unavailable"
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                @Suppress("DEPRECATION")
                val ended = telecom.endCall()
                if (ended) true to null else false to "CALL_ENDED"
            } else {
                false to "Requires Android 9.0+"
            }
        } catch (e: Throwable) {
            false to (e.message ?: "CALL_ENDED")
        }
    }

    fun makeCall(context: Context, recipient: String, number: String?, dialOnly: Boolean = false): Map<String, Any?> {
        val resolved = number?.takeIf { it.isNotBlank() } ?: resolveContactNumber(context, recipient) ?: recipient
        val hasCallPerm = ContextCompat.checkSelfPermission(context, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED
        val emergency = isEmergencyNumber(resolved)
        val useDialOnly = dialOnly || emergency
        val intentAction = selectCallIntentAction(resolved, hasCallPerm, useDialOnly)
        val dialTarget = if (emergency) normalizeNumber(resolved) else resolved
        val uri = Uri.parse("tel:${Uri.encode(dialTarget)}")
        val intent = Intent(intentAction, uri).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            val openedDialer = intentAction == Intent.ACTION_DIAL
            mapOf(
                "ok" to true,
                "error" to null,
                "dialer_only" to openedDialer,
                "intent_action" to intentAction,
                "result_status" to if (openedDialer) "opened_ui" else "done"
            )
        } catch (e: Throwable) {
            mapOf(
                "ok" to false,
                "error" to (e.message ?: "Failed to initiate call"),
                "dialer_only" to false,
                "intent_action" to intentAction,
                "result_status" to "failed"
            )
        }
    }

    fun sendSms(context: Context, recipient: String, number: String?, text: String): Pair<Boolean, String?> {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.SEND_SMS) != PackageManager.PERMISSION_GRANTED) {
            return false to "SEND_SMS permission missing"
        }
        val destNumber = number?.takeIf { it.isNotBlank() } ?: resolveContactNumber(context, recipient)
            ?: return false to "Could not resolve phone number for contact"

        return try {
            val smsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            } ?: return false to "SmsManager unavailable"

            val requestId = UUID.randomUUID().toString()
            val sentIntent = PendingIntent.getBroadcast(
                context,
                requestId.hashCode(),
                Intent(ACTION_SMS_SENT).putExtra("request_id", requestId),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    val ok = resultCode == Activity.RESULT_OK
                    OneBridgeNativeBridge.emitEvent(
                        "sms_sent_result",
                        mapOf("request_id" to requestId, "ok" to ok, "result_code" to resultCode)
                    )
                    try {
                        context.unregisterReceiver(this)
                    } catch (_: Throwable) {}
                }
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(receiver, IntentFilter(ACTION_SMS_SENT), Context.RECEIVER_NOT_EXPORTED)
            } else {
                context.registerReceiver(receiver, IntentFilter(ACTION_SMS_SENT))
            }

            val parts = smsManager.divideMessage(text)
            if (parts.size > 1) {
                val sentIntents = ArrayList<PendingIntent>(parts.size).apply {
                    repeat(parts.size) { add(sentIntent) }
                }
                smsManager.sendMultipartTextMessage(destNumber, null, parts, sentIntents, null)
            } else {
                smsManager.sendTextMessage(destNumber, null, text, sentIntent, null)
            }
            true to null
        } catch (e: Throwable) {
            false to (e.message ?: "SMS send failed")
        }
    }

    fun resolveContactNumber(context: Context, query: String): String? {
        if (query.any { it.isDigit() } && query.count { it.isDigit() } >= 7) {
            return query
        }
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return null
        }
        return try {
            val projection = arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER
            )
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                projection,
                "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} LIKE ?",
                arrayOf("%$query%"),
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(1) else null
            }
        } catch (_: Throwable) {
            null
        }
    }

    fun setVolume(context: Context, level: Int): Boolean {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val target = ((level.coerceIn(0, 100) / 100.0) * max).toInt()
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
        return true
    }

    fun toggleFlashlight(context: Context, state: String): Boolean {
        val cam = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return false
        return try {
            val cameraId = cam.cameraIdList.firstOrNull() ?: return false
            val target = when (state.lowercase()) {
                "on" -> true
                "off" -> false
                else -> !flashlightOn
            }
            cam.setTorchMode(cameraId, target)
            flashlightOn = target
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun toggleDnd(context: Context, state: String): Boolean {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        if (!nm.isNotificationPolicyAccessGranted) {
            val intent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            return false
        }
        val current = nm.currentInterruptionFilter
        val target = when (state.lowercase()) {
            "on" -> NotificationManager.INTERRUPTION_FILTER_PRIORITY
            "off" -> NotificationManager.INTERRUPTION_FILTER_ALL
            else -> if (current == NotificationManager.INTERRUPTION_FILTER_ALL)
                NotificationManager.INTERRUPTION_FILTER_PRIORITY
            else
                NotificationManager.INTERRUPTION_FILTER_ALL
        }
        nm.setInterruptionFilter(target)
        return true
    }

    fun mediaControl(context: Context, command: String): Boolean {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        val keyCode = when (command.lowercase()) {
            "play" -> KeyEvent.KEYCODE_MEDIA_PLAY
            "pause" -> KeyEvent.KEYCODE_MEDIA_PAUSE
            "toggle" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "previous" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            "stop" -> KeyEvent.KEYCODE_MEDIA_STOP
            "mute" -> {
                audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_MUTE, 0)
                return true
            }
            "unmute" -> {
                audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_UNMUTE, 0)
                return true
            }
            else -> return false
        }
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, keyCode))
        return true
    }

    fun setTimer(context: Context, seconds: Int, label: String?): Boolean {
        val intent = Intent(AlarmClock.ACTION_SET_TIMER).apply {
            putExtra(AlarmClock.EXTRA_LENGTH, seconds.coerceAtLeast(1))
            putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            if (!label.isNullOrBlank()) putExtra(AlarmClock.EXTRA_MESSAGE, label)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun setAlarm(context: Context, hour: Int, minute: Int, label: String?): Boolean {
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour.coerceIn(0, 23))
            putExtra(AlarmClock.EXTRA_MINUTES, minute.coerceIn(0, 59))
            putExtra(AlarmClock.EXTRA_SKIP_UI, true)
            if (!label.isNullOrBlank()) putExtra(AlarmClock.EXTRA_MESSAGE, label)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun openWhatsApp(context: Context, recipient: String, message: String): Map<String, Any?> {
        val installed = try {
            context.packageManager.getPackageInfo("com.whatsapp", 0)
            true
        } catch (_: Throwable) {
            false
        }
        if (!installed) {
            return mapOf(
                "ok" to false,
                "opened_whatsapp" to false,
                "whatsapp_installed" to false,
                "result_status" to "unsupported",
                "missing" to "WhatsApp",
                "error" to "WhatsApp is not installed"
            )
        }
        val number = resolveContactNumber(context, recipient)?.replace(Regex("[^+0-9]"), "")
        val url = if (!number.isNullOrBlank()) {
            "https://wa.me/$number?text=${Uri.encode(message)}"
        } else {
            "https://wa.me/?text=${Uri.encode(message)}"
        }
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            setPackage("com.whatsapp")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            mapOf(
                "ok" to true,
                "opened_whatsapp" to true,
                "whatsapp_installed" to true,
                "result_status" to "opened_ui"
            )
        } catch (e: Throwable) {
            mapOf(
                "ok" to false,
                "opened_whatsapp" to false,
                "result_status" to "failed",
                "error" to (e.message ?: "Failed to open WhatsApp")
            )
        }
    }

    fun navigateTo(context: Context, destination: String, mode: String): Boolean {
        val modeCode = when (mode.lowercase()) {
            "walking" -> "w"
            "bicycling" -> "b"
            "transit" -> "r"
            else -> "d"
        }
        val uri = Uri.parse("google.navigation:q=${Uri.encode(destination)}&mode=$modeCode")
        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun addCalendarEvent(context: Context, title: String, location: String?): Boolean {
        val intent = Intent(Intent.ACTION_INSERT).apply {
            data = CalendarContract.Events.CONTENT_URI
            putExtra(CalendarContract.Events.TITLE, title)
            if (!location.isNullOrBlank()) putExtra(CalendarContract.Events.EVENT_LOCATION, location)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun openApp(context: Context, appName: String): Map<String, Any?> {
        val raw = cleanAppQuery(appName)
        if (raw.isEmpty()) {
            return mapOf(
                "ok" to false,
                "result_status" to "unsupported",
                "missing" to "app_name",
                "error" to "App name is empty"
            )
        }
        val lower = raw.lowercase()
        if (lower == "settings" || lower == "device settings") {
            return try {
                context.startActivity(Intent(Settings.ACTION_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
                mapOf("ok" to true, "opened_app" to true, "app_name" to raw, "result_status" to "done")
            } catch (e: Throwable) {
                mapOf("ok" to false, "result_status" to "failed", "error" to (e.message ?: "Failed to open Settings"))
            }
        }

        val pm = context.packageManager
        val knownPkg = resolveKnownPackage(raw)
        if (knownPkg != null) {
            val knownIntent = pm.getLaunchIntentForPackage(knownPkg)
            if (knownIntent != null) {
                knownIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                return try {
                    context.startActivity(knownIntent)
                    mapOf("ok" to true, "opened_app" to true, "app_name" to raw, "package_name" to knownPkg, "result_status" to "done")
                } catch (e: Throwable) {
                    mapOf("ok" to false, "result_status" to "failed", "error" to (e.message ?: "Failed to launch $raw"))
                }
            }
        }

        val launcherQuery = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val candidates = pm.queryIntentActivities(launcherQuery, 0)
        val candidatePairs = candidates.mapNotNull { info ->
            val pkg = info.activityInfo?.packageName ?: return@mapNotNull null
            val label = info.loadLabel(pm)?.toString() ?: ""
            label to pkg
        }
        val matchedPkg = selectBestLaunchablePackage(raw, candidatePairs)
        if (matchedPkg != null) {
            val launchIntent = pm.getLaunchIntentForPackage(matchedPkg)
            if (launchIntent != null) {
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                return try {
                    context.startActivity(launchIntent)
                    mapOf("ok" to true, "opened_app" to true, "app_name" to raw, "package_name" to matchedPkg, "result_status" to "done")
                } catch (e: Throwable) {
                    mapOf("ok" to false, "result_status" to "failed", "error" to (e.message ?: "Failed to launch $raw"))
                }
            }
        }

        return mapOf(
            "ok" to false,
            "result_status" to "unsupported",
            "missing" to raw,
            "error" to "$raw is not installed on your phone"
        )
    }
}
