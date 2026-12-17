package org.moonfin.androidtv

import org.junit.Assert.*
import org.junit.Test

class DownloadResourcesTest {
    @Test fun systemTimeoutStopsBeforeFlutterEvenIfFlutterIsGone() {
        val events = mutableListOf<String>()
        val resources = DownloadResources(
            release = { events.add("release") },
            stop = { events.add("stop") },
            pause = { events.add("pause"); error("detached") },
        )
        resources.acquire { events.add("lock") }
        resources.finish(interrupted = true)
        assertEquals(listOf("lock", "stop", "pause", "release"), events)
    }

    @Test fun lockIsOwnedOnceUntilAnyExitIncludingFailedStartup() {
        var balance = 0
        val resources = DownloadResources({ balance-- }, {}, {})
        resources.acquire { balance++ }
        resources.acquire { balance++ }
        assertEquals(1, balance)
        resources.finish(false)
        resources.finish(true)
        assertEquals(0, balance)
        runCatching { resources.acquire { balance++; error("failed") } }
        resources.finish(false)
        assertEquals(0, balance)
    }

    @Test fun tvAndUnknownDeviceNeverStartThePhoneHost() {
        assertFalse(phoneDownloadAllowed(true))
        assertFalse(phoneDownloadAllowed(null))
        assertTrue(phoneDownloadAllowed(false))
    }
}
