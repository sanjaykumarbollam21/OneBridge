package com.beru.assistant

import org.junit.Assert.assertEquals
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
}
