package com.beru.assistant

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
        )
        assertEquals(4, actions.size)
        assertTrue(BeruForegroundService.NOTIFICATION_ID > 0)
    }

    @Test
    fun emergencyNumbersAreBlocked() {
        assertTrue(BeruTelephonyActions.isEmergencyNumber("112"))
        assertTrue(BeruTelephonyActions.isEmergencyNumber("911"))
        assertTrue(BeruTelephonyActions.isEmergencyNumber("100"))
        assertTrue(BeruTelephonyActions.isEmergencyNumber("999"))
        assertFalse(BeruTelephonyActions.isEmergencyNumber("+919876543210"))
        assertFalse(BeruTelephonyActions.isEmergencyNumber("Mom"))
    }

    @Test
    fun quickSettingsPanelActionsResolveForWifiBluetoothData() {
        assertEquals(Settings.Panel.ACTION_WIFI, BeruTelephonyActions.quickSettingsIntentAction("wifi", 33))
        assertEquals(Settings.ACTION_BLUETOOTH_SETTINGS, BeruTelephonyActions.quickSettingsIntentAction("bluetooth", 33))
        assertEquals(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, BeruTelephonyActions.quickSettingsIntentAction("data", 33))
        assertNotNull(BeruTelephonyActions.quickSettingsIntentAction("wifi", 26))
        assertNull(BeruTelephonyActions.quickSettingsIntentAction("unknown_setting", 33))
    }
}
