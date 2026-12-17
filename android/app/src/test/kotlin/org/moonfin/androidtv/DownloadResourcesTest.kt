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

    @Test fun missingOrLateStartCannotClaimResourcesOrStealRetry() {
        val request = ForegroundStart()
        val results = mutableListOf<Boolean>()
        val old = request.begin { results.add(it) }
        request.finish(old)
        assertFalse(request.pending)
        val retry = request.begin { results.add(it) }
        assertFalse(request.accepts(old))
        request.finish(old, true)
        assertTrue(request.accepts(retry))
        request.finish(retry, true)
        request.finish(retry)
        assertEquals(listOf(false, true), results)
    }

    @Test fun timeoutSurvivesEngineDestructionBeforeCallback() {
        val events = mutableListOf<String>()
        val resources = DownloadResources(
            stop = { events.add("stop") },
            persist = { events.add("commit") },
            pause = { events.add("detached"); error("engine lost") },
            release = { events.add("release") },
        )
        resources.acquire {}
        resources.finish(true)
        assertEquals(listOf("stop", "commit", "detached", "release"), events)
    }
}
