package com.onebridge.assistant

import android.content.Intent
import android.provider.Settings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BeruNativeTest {
    @Test
    fun foregroundServiceActionsAreUnique() {
        val actions = setOf(
            BeruForegroundService.ACTION_START,
            BeruForegroundService.ACTION_STOP,
            BeruForegroundService.ACTION_RESTART_LISTENING,
            BeruForegroundService.ACTION_TAP_TO_TALK,
            BeruForegroundService.ACTION_MANAGE,
            BeruForegroundService.ACTION_DISCONNECT,
        )
        assertEquals(6, actions.size)
        assertTrue(BeruForegroundService.NOTIFICATION_ID > 0)
        assertEquals(
            "Your devices are connected." to "Connected to SanjayKumar.",
            BeruForegroundService.formatStatusNotification(
                listening = false,
                connected = true,
                peerName = "SanjayKumar"
            )
        )
        assertEquals(
            "Connected to OneBridge Hub." to "Tap Manage to view devices.",
            BeruForegroundService.formatStatusNotification(
                listening = false,
                connected = true,
                peerName = null
            )
        )
    }

    @Test
    fun emergencyNumbersAreBlocked() {
        for (num in listOf("112", "911", "100", "101", "102", "108", "999")) {
            assertTrue(BeruTelephonyActions.isEmergencyNumber(num))
            assertTrue(BeruTelephonyActions.isEmergencyNumber("+91 $num"))
            assertTrue(BeruTelephonyActions.isEmergencyNumber("+91-$num"))
            assertEquals(num, BeruTelephonyActions.normalizeNumber("+91$num"))
        }
        assertFalse(BeruTelephonyActions.isEmergencyNumber("+919876543210"))
        assertFalse(BeruTelephonyActions.isEmergencyNumber("Mom"))
    }

    @Test
    fun callIntentActionUsesDialerForEmergencyAndDialOnly() {
        assertEquals(Intent.ACTION_DIAL, BeruTelephonyActions.selectCallIntentAction("112", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, BeruTelephonyActions.selectCallIntentAction("+91 100", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, BeruTelephonyActions.selectCallIntentAction("911", hasCallPermission = true))
        assertEquals(Intent.ACTION_DIAL, BeruTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = true, dialOnly = true))
        assertEquals(Intent.ACTION_DIAL, BeruTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = false))
        assertEquals(Intent.ACTION_CALL, BeruTelephonyActions.selectCallIntentAction("+919876543210", hasCallPermission = true, dialOnly = false))
    }

    @Test
    fun quickSettingsPanelActionsResolveForWifiBluetoothData() {
        assertEquals(Settings.Panel.ACTION_WIFI, BeruTelephonyActions.quickSettingsIntentAction("wifi", 33))
        assertEquals(Settings.ACTION_BLUETOOTH_SETTINGS, BeruTelephonyActions.quickSettingsIntentAction("bluetooth", 33))
        assertEquals(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, BeruTelephonyActions.quickSettingsIntentAction("data", 33))
        assertEquals(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, BeruTelephonyActions.quickSettingsIntentAction("mobile_data", 33))
        assertEquals("done", BeruTelephonyActions.brightnessQuickSettingsOutcome(true))
        assertEquals("permission_missing", BeruTelephonyActions.brightnessQuickSettingsOutcome(false))
        assertNotNull(BeruTelephonyActions.quickSettingsIntentAction("wifi", 26))
        assertNull(BeruTelephonyActions.quickSettingsIntentAction("unknown_setting", 33))
    }

    @Test
    fun openAppResolvesKnownAliases() {
        assertEquals("com.whatsapp", BeruTelephonyActions.resolveKnownPackage("WhatsApp"))
        assertEquals("com.google.android.youtube", BeruTelephonyActions.resolveKnownPackage("youtube"))
        assertNull(BeruTelephonyActions.resolveKnownPackage("some_custom_app"))
    }
}
