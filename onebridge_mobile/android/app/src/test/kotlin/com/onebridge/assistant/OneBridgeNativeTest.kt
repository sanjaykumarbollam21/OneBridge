package com.onebridge.assistant

import android.content.Intent
import android.provider.Settings
import android.telephony.TelephonyManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OneBridgeNativeTest {
    @Test
    fun foregroundServiceActionsAreUnique() {
        val actions = setOf(
            OneBridgeForegroundService.ACTION_START,
            OneBridgeForegroundService.ACTION_STOP,
            OneBridgeForegroundService.ACTION_RESTART_LISTENING,
            OneBridgeForegroundService.ACTION_TAP_TO_TALK,
            OneBridgeForegroundService.ACTION_MANAGE,
            OneBridgeForegroundService.ACTION_DISCONNECT,
        )
        assertEquals(6, actions.size)
        assertTrue(OneBridgeForegroundService.NOTIFICATION_ID > 0)
        assertEquals(
            "Your devices are connected." to "Connected to SanjayKumar.",
            OneBridgeForegroundService.formatStatusNotification(
                listening = false,
                connected = true,
                peerName = "SanjayKumar"
            )
        )
        assertEquals(
            "Connected to OneBridge Hub." to "Tap Manage to view devices.",
            OneBridgeForegroundService.formatStatusNotification(
                listening = false,
                connected = true,
                peerName = null
            )
        )
    }

    @Test
    fun emergencyNumbersAreBlocked() {
        for (num in listOf("112", "911", "100", "101", "102", "108", "999")) {
            assertTrue(OneBridgeTelephonyActions.isEmergencyNumber(num))
            assertTrue(OneBridgeTelephonyActions.isEmergencyNumber("+91 $num"))
            assertTrue(OneBridgeTelephonyActions.isEmergencyNumber("+91-$num"))
            assertEquals(num, OneBridgeTelephonyActions.normalizeNumber("+91$num"))
        }
        assertFalse(OneBridgeTelephonyActions.isEmergencyNumber("+919876543210"))
        assertFalse(OneBridgeTelephonyActions.isEmergencyNumber("Mom"))
    }

    @Test
    fun callIntentActionUsesDialerForEmergencyAndDialOnly() {
        assertEquals(Intent.ACTION_DIAL, OneBridgeTelephonyActions.selectCallIntentAction("112", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, OneBridgeTelephonyActions.selectCallIntentAction("+91 100", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, OneBridgeTelephonyActions.selectCallIntentAction("911", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, OneBridgeTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = true, dialOnly = true))
        assertEquals(Intent.ACTION_DIAL, OneBridgeTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = false))
        assertEquals(Intent.ACTION_CALL, OneBridgeTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = true, dialOnly = false))
    }

    @Test
    fun quickSettingsPanelActionsResolveForWifiBluetoothData() {
        assertEquals(Settings.Panel.ACTION_WIFI, OneBridgeTelephonyActions.quickSettingsIntentAction("wifi", 33))
        assertEquals(Settings.ACTION_BLUETOOTH_SETTINGS, OneBridgeTelephonyActions.quickSettingsIntentAction("bluetooth", 33))
        assertEquals(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, OneBridgeTelephonyActions.quickSettingsIntentAction("data", 33))
        assertEquals(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, OneBridgeTelephonyActions.quickSettingsIntentAction("mobile_data", 33))
        assertEquals("done", OneBridgeTelephonyActions.brightnessQuickSettingsOutcome(true))
        assertEquals("permission_missing", OneBridgeTelephonyActions.brightnessQuickSettingsOutcome(false))
        assertNotNull(OneBridgeTelephonyActions.quickSettingsIntentAction("wifi", 26))
        assertNull(OneBridgeTelephonyActions.quickSettingsIntentAction("unknown_setting", 33))
    }

    @Test
    fun openAppResolvesKnownAliases() {
        assertEquals("com.whatsapp", OneBridgeTelephonyActions.resolveKnownPackage("WhatsApp"))
        assertEquals("com.google.android.youtube", OneBridgeTelephonyActions.resolveKnownPackage("youtube"))
        assertNull(OneBridgeTelephonyActions.resolveKnownPackage("some_custom_app"))
    }

    @Test
    fun callStateTrackerDistinguishesOutgoingAndIncomingCalls() {
        val tracker = CallStateTracker()

        // Spurious IDLE while idle should emit nothing
        assertNull(tracker.onTelephonyState(TelephonyManager.CALL_STATE_IDLE))

        // Outgoing call: IDLE -> OFFHOOK -> IDLE
        val outStart = tracker.onTelephonyState(TelephonyManager.CALL_STATE_OFFHOOK) { "call-out-1" }
        assertNotNull(outStart)
        assertEquals("call-out-1", outStart?.callId)
        assertEquals("active", outStart?.state)
        assertEquals("outgoing", outStart?.direction)

        val outEnd = tracker.onTelephonyState(TelephonyManager.CALL_STATE_IDLE)
        assertNotNull(outEnd)
        assertEquals("call-out-1", outEnd?.callId)
        assertEquals("ended", outEnd?.state)
        assertEquals("outgoing", outEnd?.direction)
        assertNull(tracker.onTelephonyState(TelephonyManager.CALL_STATE_IDLE))

        // Incoming call: IDLE -> RINGING -> OFFHOOK -> IDLE
        val inRing = tracker.onTelephonyState(TelephonyManager.CALL_STATE_RINGING) { "call-in-1" }
        assertEquals("ringing", inRing?.state)
        assertEquals("incoming", inRing?.direction)

        val inAnswer = tracker.onTelephonyState(TelephonyManager.CALL_STATE_OFFHOOK)
        assertEquals("call-in-1", inAnswer?.callId)
        assertEquals("active", inAnswer?.state)
        assertEquals("incoming", inAnswer?.direction)

        val inEnd = tracker.onTelephonyState(TelephonyManager.CALL_STATE_IDLE)
        assertEquals("call-in-1", inEnd?.callId)
        assertEquals("ended", inEnd?.state)
        assertEquals("incoming", inEnd?.direction)
    }

    @Test
    fun fileUtilsPreserveExtensionsOnDuplicatesAndResolveMime() {
        val existing = setOf("app-debug.apk", "app-debug (1).apk", "README")
        assertEquals(
            "app-debug (2).apk",
            OneBridgeFileUtils.nextUniqueFileName("app-debug.apk") { it in existing },
        )
        assertEquals(
            "photo.png",
            OneBridgeFileUtils.nextUniqueFileName("photo.png") { it in existing },
        )
        assertEquals(
            "README (1)",
            OneBridgeFileUtils.nextUniqueFileName("README") { it in existing },
        )
        assertEquals(
            "application/vnd.android.package-archive",
            OneBridgeFileUtils.resolveMimeType("app-debug.apk", "application/octet-stream"),
        )
        assertEquals(
            "application/pdf",
            OneBridgeFileUtils.resolveMimeType("notes.pdf", null),
        )
        assertEquals(
            "image/png",
            OneBridgeFileUtils.resolveMimeType("clip.bin", "image/png"),
        )
    }

    @Test
    fun dynamicAppPackageMatchingAndBatteryCalculation() {
        val candidates = listOf(
            "WhatsApp" to "com.whatsapp",
            "YT Music" to "com.google.android.apps.youtube.music",
            "YouTubeMusic" to "com.custom.ytm",
            "PhonePe" to "com.phonepe.app",
            "Google Calendar" to "com.google.android.calendar",
            "Calculator" to "com.android.calculator2",
        )
        assertEquals(
            "com.whatsapp",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("whatsapp", candidates),
        )
        assertEquals(
            "com.phonepe.app",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("Phone Pe", candidates),
        )
        assertEquals(
            "com.google.android.calendar",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("Calendar", candidates),
        )
        assertEquals(
            "com.google.android.apps.youtube.music",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("youtube music", candidates),
        )
        assertEquals(
            "com.google.android.apps.youtube.music",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("YT Music app", candidates),
        )
        assertEquals(
            "com.custom.ytm",
            OneBridgeTelephonyActions.selectBestLaunchablePackage("YouTubeMusic", candidates),
        )
        assertNull(
            OneBridgeTelephonyActions.selectBestLaunchablePackage("nonexistent-app-xyz", candidates),
        )

        assertEquals(84, OneBridgeTelephonyActions.computeBatteryPct(84, 100))
        assertEquals(50, OneBridgeTelephonyActions.computeBatteryPct(1, 2))
        assertEquals(-1, OneBridgeTelephonyActions.computeBatteryPct(50, 0))
        assertEquals(100, OneBridgeTelephonyActions.computeBatteryPct(120, 100))
    }

    @Test
    fun screenMirrorLanIceFilterAndPrivacyNotification() {
        assertFalse(OneBridgeScreenMirrorController.isActive())
        assertTrue(
            OneBridgeScreenMirrorController.isLocalLanIceCandidate(
                "candidate:1 1 udp 2122260223 192.168.1.24 54321 typ host generation 0",
            ),
        )
        assertFalse(
            OneBridgeScreenMirrorController.isLocalLanIceCandidate(
                "candidate:2 1 udp 1686052607 203.0.113.5 54321 typ srflx raddr 192.168.1.24 typ srflx",
            ),
        )
        assertFalse(
            OneBridgeScreenMirrorController.isLocalLanIceCandidate(
                "candidate:3 1 udp 41885439 198.51.100.2 3478 typ relay raddr 0.0.0.0",
            ),
        )

        val (w, h) = OneBridgeScreenMirrorController.computeScaledCaptureSize(1080, 2400, 720)
        assertEquals(720, w)
        assertEquals(1600, h)

        val (title, body) = OneBridgeScreenMirrorService.formatPrivacyNotification("SanjayPC")
        assertEquals("Sharing screen (View-only)", title)
        assertTrue(body.contains("SanjayPC"))
        assertTrue(body.contains("Stop"))
    }
}
