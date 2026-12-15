package com.onebridge.assistant

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val PERM_CHANNEL = "com.onebridge.assistant/permissions"
    private val NATIVE_CHANNEL = "com.onebridge.assistant/native"
    private val EVENT_CHANNEL = "com.onebridge.assistant/events"
    private val AUDIO_CHANNEL = "com.onebridge.assistant/audio"

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingMirrorResult: MethodChannel.Result? = null
    private var pendingMirrorSessionId: String? = null
    private var pendingMirrorPeerName: String = "Windows PC"
    private var callMonitor: OneBridgeCallMonitor? = null
    private var audioEngine: OneBridgeAudioEngine? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        callMonitor = OneBridgeCallMonitor(this).also { it.start() }
        audioEngine = OneBridgeAudioEngine(this)
        handleLaunchIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleLaunchIntent(intent)
    }

    override fun onDestroy() {
        OneBridgeScreenMirrorController.stopActiveMirror("app_closed")
        callMonitor?.stop()
        audioEngine?.dispose()
        super.onDestroy()
    }

    private fun handleLaunchIntent(intent: Intent?) {
        if (intent?.getBooleanExtra("tap_to_talk", false) == true) {
            OneBridgeNativeBridge.emitEvent("tap_to_talk", mapOf("source" to "intent"))
        }
        val openTab = intent?.getStringExtra("open_tab")
        if (!openTab.isNullOrBlank()) {
            OneBridgeNativeBridge.emitEvent("open_tab", mapOf("tab" to openTab))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    OneBridgeNativeBridge.attachSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    OneBridgeNativeBridge.attachSink(null)
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    audioEngine?.attachAudioSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    audioEngine?.attachAudioSink(null)
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PERM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermissions" -> requestCorePermissions(result)
                    "requestMicrophonePermission" -> requestMicrophonePermission(result)
                    "requestCameraPermission" -> requestCameraPermission(result)
                    "checkPermissionStatus" -> result.success(getPermissionStatusMap())
                    "openNotificationListenerSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(true)
                    }
                    "openAppSettings" -> {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        startActivity(intent)
                        result.success(true)
                    }
                    "openBatteryOptimizationSettings" -> {
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        try {
                            startActivity(intent)
                        } catch (_: Throwable) {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NATIVE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startForegroundService" -> {
                        val peerName = call.argument<String>("peer_name")
                        val connected = call.argument<Boolean>("connected") ?: true
                        val svc = Intent(this, OneBridgeForegroundService::class.java).apply {
                            action = OneBridgeForegroundService.ACTION_START
                            putExtra(OneBridgeForegroundService.EXTRA_CONNECTED, connected)
                            if (peerName != null) {
                                putExtra(OneBridgeForegroundService.EXTRA_PEER_NAME, peerName)
                            }
                        }
                        ContextCompat.startForegroundService(this, svc)
                        result.success(true)
                    }
                    "stopForegroundService" -> {
                        val svc = Intent(this, OneBridgeForegroundService::class.java).apply {
                            action = OneBridgeForegroundService.ACTION_STOP
                        }
                        startService(svc)
                        result.success(true)
                    }
                    "replyToNotification" -> {
                        val id = call.argument<String>("notification_id") ?: ""
                        val text = call.argument<String>("reply_text") ?: ""
                        result.success(OneBridgeNotificationListener.replyToNotification(id, text))
                    }
                    "dismissNotification" -> {
                        val id = call.argument<String>("notification_id") ?: ""
                        result.success(OneBridgeNotificationListener.dismissNotificationById(id))
                    }
                    "clearNotifications" -> {
                        result.success(OneBridgeNotificationListener.clearAllMirrored())
                    }
                    "answerCall" -> {
                        val (ok, err) = OneBridgeTelephonyActions.answerCall(this)
                        result.success(mapOf("ok" to ok, "error" to err))
                    }
                    "rejectCall" -> {
                        val (ok, err) = OneBridgeTelephonyActions.endCall(this)
                        result.success(mapOf("ok" to ok, "error" to err))
                    }
                    "makeCall" -> {
                        val recipient = call.argument<String>("recipient") ?: ""
                        val number = call.argument<String>("number")
                        val dialOnly = call.argument<Boolean>("dial_only") ?: false
                        result.success(OneBridgeTelephonyActions.makeCall(this, recipient, number, dialOnly))
                    }
                    "sendSms" -> {
                        val recipient = call.argument<String>("recipient") ?: ""
                        val number = call.argument<String>("number")
                        val text = call.argument<String>("text") ?: ""
                        val (ok, err) = OneBridgeTelephonyActions.sendSms(this, recipient, number, text)
                        result.success(mapOf("ok" to ok, "error" to err))
                    }
                    "setVolume" -> {
                        val level = call.argument<Int>("level") ?: 50
                        result.success(OneBridgeTelephonyActions.setVolume(this, level))
                    }
                    "toggleFlashlight" -> {
                        val state = call.argument<String>("state") ?: "toggle"
                        result.success(OneBridgeTelephonyActions.toggleFlashlight(this, state))
                    }
                    "toggleDnd" -> {
                        val state = call.argument<String>("state") ?: "toggle"
                        result.success(OneBridgeTelephonyActions.toggleDnd(this, state))
                    }
                    "mediaControl" -> {
                        val cmd = call.argument<String>("command") ?: "toggle"
                        result.success(OneBridgeTelephonyActions.mediaControl(this, cmd))
                    }
                    "setTimer" -> {
                        val seconds = call.argument<Int>("seconds") ?: 60
                        val label = call.argument<String>("label")
                        result.success(OneBridgeTelephonyActions.setTimer(this, seconds, label))
                    }
                    "setAlarm" -> {
                        val hour = call.argument<Int>("hour") ?: 7
                        val minute = call.argument<Int>("minute") ?: 0
                        val label = call.argument<String>("label")
                        result.success(OneBridgeTelephonyActions.setAlarm(this, hour, minute, label))
                    }
                    "sendWhatsApp" -> {
                        val recipient = call.argument<String>("recipient") ?: ""
                        val message = call.argument<String>("message") ?: ""
                        result.success(OneBridgeTelephonyActions.openWhatsApp(this, recipient, message))
                    }
                    "navigateTo" -> {
                        val dest = call.argument<String>("destination") ?: ""
                        val mode = call.argument<String>("mode") ?: "driving"
                        result.success(OneBridgeTelephonyActions.navigateTo(this, dest, mode))
                    }
                    "addCalendarEvent" -> {
                        val title = call.argument<String>("title") ?: "OneBridge Event"
                        val location = call.argument<String>("location")
                        result.success(OneBridgeTelephonyActions.addCalendarEvent(this, title, location))
                    }
                    "openQuickSettings" -> {
                        val setting = call.argument<String>("setting") ?: ""
                        val value = call.argument<Int>("value")
                        result.success(OneBridgeTelephonyActions.handleQuickSettings(this, setting, value))
                    }
                    "openApp" -> {
                        val appName = call.argument<String>("app_name") ?: ""
                        result.success(OneBridgeTelephonyActions.openApp(this, appName))
                    }
                    "getDeviceTelemetry" -> {
                        result.success(OneBridgeTelephonyActions.getDeviceTelemetry(this))
                    }
                    "pickFile" -> {
                        if (pendingFileResult != null) {
                            result.success(null)
                        } else {
                            pendingFileResult = result
                            val pickIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(pickIntent, 103)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        val opened = try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            })
                            true
                        } catch (_: Throwable) {
                            false
                        }
                        result.success(opened)
                    }
                    "startAudioCapture" -> {
                        result.success(audioEngine?.startCapture() ?: false)
                    }
                    "stopAudioCapture" -> {
                        audioEngine?.stopCapture()
                        result.success(true)
                    }
                    "speakTts" -> {
                        val text = call.argument<String>("text") ?: ""
                        result.success(audioEngine?.speak(text) ?: false)
                    }
                    "stopTts" -> {
                        audioEngine?.stopTts()
                        result.success(true)
                    }
                    "playPcmChunk" -> {
                        val bytes = call.argument<ByteArray>("chunk") ?: ByteArray(0)
                        result.success(audioEngine?.playPcmChunk(bytes) ?: false)
                    }
                    "saveDownloadedFile" -> {
                        val fileName = call.argument<String>("file_name") ?: "onebridge_file"
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                        try {
                            result.success(saveDownloadedFileToDownloads(fileName, mime, bytes))
                        } catch (t: Throwable) {
                            result.error("SAVE_FAILED", t.message ?: "Could not save file", null)
                        }
                    }
                    "showFileNotification" -> {
                        val title = call.argument<String>("title") ?: "File transfer"
                        val body = call.argument<String>("body") ?: ""
                        result.success(showFileTransferNotification(title, body))
                    }
                    "openDownloadedFile" -> {
                        val fileName = call.argument<String>("file_name") ?: ""
                        val filePath = call.argument<String>("file_path")
                        result.success(openDownloadedFile(fileName, filePath))
                    }
                    "openDownloadLocation" -> {
                        val filePath = call.argument<String>("file_path")
                        result.success(openDownloadLocation(filePath))
                    }
                    "startScreenMirror" -> {
                        val sessionId = call.argument<String>("session_id") ?: ""
                        val peerName = call.argument<String>("peer_name") ?: "Windows PC"
                        if (sessionId.isBlank() || pendingMirrorResult != null) {
                            result.success(false)
                        } else {
                            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
                            if (mpm == null) {
                                result.success(false)
                            } else {
                                pendingMirrorResult = result
                                pendingMirrorSessionId = sessionId
                                pendingMirrorPeerName = peerName
                                @Suppress("DEPRECATION")
                                startActivityForResult(mpm.createScreenCaptureIntent(), 105)
                            }
                        }
                    }
                    "handleScreenMirrorAnswer" -> {
                        val sessionId = call.argument<String>("session_id") ?: ""
                        val sdp = call.argument<String>("sdp") ?: ""
                        result.success(OneBridgeScreenMirrorController.applyRemoteAnswer(sessionId, sdp))
                    }
                    "addScreenMirrorIceCandidate" -> {
                        val sessionId = call.argument<String>("session_id") ?: ""
                        val candidate = call.argument<String>("candidate") ?: ""
                        val sdpMid = call.argument<String>("sdpMid")
                        val sdpMLineIndex = call.argument<Int>("sdpMLineIndex") ?: 0
                        result.success(
                            OneBridgeScreenMirrorController.addRemoteIceCandidate(
                                sessionId,
                                candidate,
                                sdpMid,
                                sdpMLineIndex,
                            )
                        )
                    }
                    "stopScreenMirror" -> {
                        val reason = call.argument<String>("reason") ?: "user_stopped"
                        OneBridgeScreenMirrorController.stopActiveMirror(reason)
                        result.success(true)
                    }
                    "isScreenMirrorActive" -> {
                        result.success(OneBridgeScreenMirrorController.isActive())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun mediaStoreDownloadExists(
        resolver: android.content.ContentResolver,
        displayName: String,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        return try {
            resolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.MediaColumns._ID),
                "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?",
                arrayOf(displayName, "${Environment.DIRECTORY_DOWNLOADS}/OneBridge%"),
                null,
            )?.use { cursor -> cursor.moveToFirst() } ?: false
        } catch (_: Throwable) {
            false
        }
    }

    private fun saveDownloadedFileToDownloads(
        rawName: String,
        mimeType: String,
        bytes: ByteArray,
    ): String {
        val sanitized = OneBridgeFileUtils.sanitizeFileName(
            rawName,
            fallback = "onebridge_file_${System.currentTimeMillis()}",
        )
        val resolvedMime = OneBridgeFileUtils.resolveMimeType(sanitized, mimeType)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val resolver = contentResolver
                val uniqueName = OneBridgeFileUtils.nextUniqueFileName(sanitized) { candidate ->
                    mediaStoreDownloadExists(resolver, candidate)
                }
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, uniqueName)
                    put(MediaStore.MediaColumns.MIME_TYPE, resolvedMime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/OneBridge")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    try {
                        resolver.openOutputStream(uri)?.use { out ->
                            out.write(bytes)
                            out.flush()
                        } ?: throw IllegalStateException("Could not open MediaStore output stream")
                        values.clear()
                        values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                        resolver.update(uri, values, null, null)
                        var actualName = uniqueName
                        resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                            if (c.moveToFirst()) {
                                val stored = c.getString(0)
                                if (!stored.isNullOrBlank()) actualName = stored
                            }
                        }
                        return "${Environment.DIRECTORY_DOWNLOADS}/OneBridge/$actualName"
                    } catch (e: Throwable) {
                        resolver.delete(uri, null, null)
                        throw e
                    }
                }
            } catch (_: Throwable) {
                // Fall back to app-owned Downloads directory if MediaStore rejects entry
            }
        }

        val rootDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        val targetDir = File(rootDir, "OneBridge").apply { mkdirs() }
        val uniqueLocalName = OneBridgeFileUtils.nextUniqueFileName(sanitized) { candidate ->
            File(targetDir, candidate).exists()
        }
        val destFile = File(targetDir, uniqueLocalName)
        FileOutputStream(destFile).use { out ->
            out.write(bytes)
            out.flush()
        }
        return destFile.absolutePath
    }

    private fun tryStartViewIntent(uri: Uri, mimeType: String): Boolean {
        val candidates = listOf(mimeType.ifBlank { "*/*" }, "*/*").distinct()
        for (mime in candidates) {
            try {
                val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mime)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(viewIntent)
                return true
            } catch (_: Throwable) {
                // Try fallback MIME type or caller fallback.
            }
        }
        return false
    }

    private fun openLocalFileWithProvider(file: File): Boolean {
        if (!file.exists() || !file.isFile) return false
        return try {
            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val mime = OneBridgeFileUtils.resolveMimeType(file.name, null)
            tryStartViewIntent(contentUri, mime)
        } catch (_: Throwable) {
            false
        }
    }

    private fun openDownloadedFile(rawName: String, filePath: String?): Boolean {
        if (!filePath.isNullOrBlank()) {
            val directFile = File(filePath)
            if (directFile.exists() && openLocalFileWithProvider(directFile)) {
                return true
            }
        }

        val candidateSource = if (!filePath.isNullOrBlank()) File(filePath).name else rawName
        val lookupName = OneBridgeFileUtils.sanitizeFileName(candidateSource, fallback = "")
        if (lookupName.isBlank()) return false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val projection = arrayOf(
                    MediaStore.MediaColumns._ID,
                    MediaStore.MediaColumns.MIME_TYPE,
                )
                contentResolver.query(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    projection,
                    "${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
                    arrayOf(lookupName),
                    "${MediaStore.MediaColumns.DATE_ADDED} DESC",
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val id = cursor.getLong(0)
                        val cursorMime = cursor.getString(1)
                        val resolvedMime = OneBridgeFileUtils.resolveMimeType(lookupName, cursorMime)
                        val contentUri = ContentUris.withAppendedId(
                            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                            id,
                        )
                        if (tryStartViewIntent(contentUri, resolvedMime)) {
                            return true
                        }
                        return try {
                            val downloadsIntent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(downloadsIntent)
                            true
                        } catch (_: Throwable) {
                            false
                        }
                    }
                }
            } catch (_: Throwable) {
                // Fall through to app-local directory lookup.
            }
        }

        val fallbackDirs = listOfNotNull(
            getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.let { File(it, "OneBridge") },
            cacheDir,
            filesDir,
        )
        for (dir in fallbackDirs) {
            val candidate = File(dir, lookupName)
            if (candidate.exists() && openLocalFileWithProvider(candidate)) {
                return true
            }
        }
        return false
    }

    private fun openDownloadLocation(filePath: String?): Boolean {
        if (!filePath.isNullOrBlank() && filePath.startsWith("/")) {
            val parent = File(filePath).parentFile
            if (parent != null && parent.exists()) {
                try {
                    val folderIntent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(folderIntent)
                    return true
                } catch (_: Throwable) {
                    // Fall through to general Downloads attempt below.
                }
            }
        }
        return try {
            val downloadsIntent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(downloadsIntent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun showFileTransferNotification(title: String, body: String): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = "onebridge_transfers_channel"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    channelId,
                    "OneBridge File Transfers",
                    NotificationManager.IMPORTANCE_DEFAULT,
                )
                nm.createNotificationChannel(channel)
            }
            val openIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("open_tab", "files")
            }
            val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val contentIntent = PendingIntent.getActivity(this, 2048, openIntent, pendingFlags)

            val notification = NotificationCompat.Builder(this, channelId)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(contentIntent)
                .build()

            val notifId = 2000 + (System.currentTimeMillis() % 10000).toInt()
            nm.notify(notifId, notification)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun getPermissionStatusMap(): Map<String, Boolean> {
        val enabledListeners = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
        val nlComponent = ComponentName(this, OneBridgeNotificationListener::class.java).flattenToString()
        val notifListenerEnabled = enabledListeners.contains(nlComponent)

        return mapOf(
            "microphone" to (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED),
            "camera" to (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED),
            "phone" to (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED),
            "sms" to (ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED),
            "contacts" to (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED),
            "notifications" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            } else true),
            "notification_listener" to notifListenerEnabled,
        )
    }

    private fun requestCorePermissions(result: MethodChannel.Result) {
        val needed = mutableListOf<String>()
        val candidates = mutableListOf(
            Manifest.permission.RECORD_AUDIO,
            Manifest.permission.CAMERA,
            Manifest.permission.READ_PHONE_STATE,
            Manifest.permission.ANSWER_PHONE_CALLS,
            Manifest.permission.CALL_PHONE,
            Manifest.permission.SEND_SMS,
            Manifest.permission.READ_CONTACTS,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            candidates.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        for (perm in candidates) {
            if (ContextCompat.checkSelfPermission(this, perm) != PackageManager.PERMISSION_GRANTED) {
                needed.add(perm)
            }
        }
        if (needed.isEmpty()) {
            callMonitor?.start()
            result.success(true)
        } else {
            pendingPermResult = result
            ActivityCompat.requestPermissions(this, needed.toTypedArray(), 101)
        }
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingPermResult = result
        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), 102)
    }

    private fun requestCameraPermission(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingPermResult = result
        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CAMERA), 104)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 101 || requestCode == 102 || requestCode == 104) {
            if (requestCode == 101) {
                callMonitor?.start()
            }
            val allGranted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            pendingPermResult?.success(allGranted)
            pendingPermResult = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 103) {
            val cb = pendingFileResult
            pendingFileResult = null
            if (cb == null) return
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (uri == null) {
                cb.success(null)
                return
            }
            try {
                var displayName = "shared_file_${System.currentTimeMillis()}"
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val rawName = cursor.getString(0)
                        if (!rawName.isNullOrBlank()) {
                            displayName = rawName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                        }
                    }
                }
                val outFile = File(cacheDir, displayName)
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
                cb.success(outFile.absolutePath)
            } catch (_: Throwable) {
                cb.success(null)
            }
        } else if (requestCode == 105) {
            val cb = pendingMirrorResult
            val sid = pendingMirrorSessionId ?: ""
            val peerName = pendingMirrorPeerName
            pendingMirrorResult = null
            pendingMirrorSessionId = null
            if (cb == null) return
            if (resultCode != Activity.RESULT_OK || data == null || sid.isBlank()) {
                cb.success(false)
                return
            }
            val svc = Intent(this, OneBridgeScreenMirrorService::class.java).apply {
                action = OneBridgeScreenMirrorService.ACTION_START_MIRROR
                putExtra(OneBridgeScreenMirrorService.EXTRA_SESSION_ID, sid)
                putExtra(OneBridgeScreenMirrorService.EXTRA_PEER_NAME, peerName)
                putExtra(OneBridgeScreenMirrorService.EXTRA_RESULT_CODE, resultCode)
                putExtra(OneBridgeScreenMirrorService.EXTRA_DATA_INTENT, data)
            }
            ContextCompat.startForegroundService(this, svc)
            cb.success(true)
        }
    }
}
