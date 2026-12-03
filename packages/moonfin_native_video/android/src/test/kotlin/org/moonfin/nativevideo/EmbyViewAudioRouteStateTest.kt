package org.moonfin.nativevideo

import org.junit.Assert.*
import org.junit.Test

class EmbyViewAudioRouteStateTest {
    private val hdmi = EvAudioDevice("hdmi", "Receiver", "hdmi")
    private val a = EvAudioDevice("bt-a", "Headphones", "bluetooth")
    private val b = EvAudioDevice("bt-b", "Headphones", "bluetooth")
    private val hd = EvAudioFact(hdmi, "passthrough", "TrueHD")
    private val pcmA = EvAudioFact(a, "decoded", "PCM16")
    private val pcmB = EvAudioFact(b, "decoded", "PCM16")

    @Test fun requestDoesNotBecomeActualUntilRouteAndPcmAreConfirmed() {
        val state = EvAudioRouteState()
        state.observe(listOf(hdmi, a), hd, 0)
        state.request(a.id, listOf(hdmi, a), 1)
        assertEquals(hd, state.current)
        assertEquals(a.id, state.pending)
        assertEquals(EvRouteOutcome.NONE, state.observe(listOf(hdmi, a), EvAudioFact(a, "passthrough", "TrueHD"), 2))
        assertEquals(EvRouteOutcome.SUCCESS, state.observe(listOf(hdmi, a), pcmA, 3))
        assertEquals(pcmA, state.current)
        assertNull(state.pending)
        state.request(hdmi.id, listOf(hdmi, a), 4)
        assertEquals(EvRouteOutcome.SUCCESS, state.observe(listOf(hdmi, a), hd, 5))
        assertEquals(hd, state.current)
    }

    @Test fun targetDisconnectionOrTimeoutKeepsPreviousConfirmedOutput() {
        val state = EvAudioRouteState()
        state.observe(listOf(hdmi, a, b), hd, 0)
        state.request(a.id, listOf(hdmi, a, b), 1)
        assertEquals(EvRouteOutcome.FAILURE, state.observe(listOf(hdmi, b), pcmB, 2))
        assertEquals(hd, state.current)
        assertNull(state.pending)
        assertNotNull(state.failure)
        state.observe(listOf(hdmi, b), pcmB, 3)
        assertEquals(hd, state.current)
        state.observe(listOf(hdmi, b), hd, 4)
        assertEquals(hd, state.current)
        state.request(b.id, listOf(hdmi, b), 3)
        assertEquals(EvRouteOutcome.FAILURE, state.observe(listOf(hdmi, b), null, 10_003))
        assertEquals(hd, state.current)
        assertNull(state.pending)
    }

    @Test fun failedRestorationDoesNotInventAnActualOutput() {
        val state = EvAudioRouteState()
        state.observe(listOf(hdmi, a), hd, 0)
        state.request(a.id, listOf(hdmi, a), 1)
        state.observe(listOf(hdmi, a), null, 10_001)
        state.observe(listOf(a), pcmA, 10_002)
        assertEquals(pcmA, state.current)
        assertNotNull(state.failure)
        assertNull(state.pending)
    }

    @Test fun historySurvivesDisconnectRestartAndSameNameDevicesRemainDistinct() {
        val state = EvAudioRouteState()
        state.observe(listOf(hdmi, a, b), pcmA, 0)
        state.observe(listOf(hdmi, a, b), pcmB, 1)
        val restarted = EvAudioRouteState(state.history)
        assertEquals(b, restarted.history.first())
        assertEquals(listOf(hdmi, a), restarted.ordered(listOf(hdmi, a)))
        assertEquals(listOf(hdmi, b, a), restarted.ordered(listOf(hdmi, a, b)))
        assertEquals(b, restarted.history.first())
    }

    @Test fun bluetoothPolicyNeverAllowsEncodedBypassAndHdmiUsesProbedSupport() {
        assertFalse(evAllowsEncodedOutput("bluetooth", true))
        assertTrue(evAllowsEncodedOutput("hdmi", true))
        assertFalse(evAllowsEncodedOutput("hdmi", false))
        assertTrue(evAllowsEncodedOutput(null, true))
    }

    @Test fun stereoDownmixFollowsTheRequestedRouteBeforeTheOldTrackMoves() {
        assertEquals("bluetooth", evAudioOutputKind("bluetooth", "hdmi", false))
        assertEquals("hdmi", evAudioOutputKind("hdmi", "bluetooth", true))
        assertEquals("speaker", evAudioOutputKind("speaker", "bluetooth", true))
        assertEquals("bluetooth", evAudioOutputKind(null, null, true))
        assertEquals("hdmi", evAudioOutputKind(null, "hdmi", false))
        assertNull(evAudioOutputKind(null, null, false))
    }

    @Test fun bluetoothWithoutStableAddressCanBeSelectedButNeverRemembered() {
        val state = EvAudioRouteState(listOf(a))
        val anonymous = EvAudioDevice("transient", "Headphones", "bluetooth", rememberable = false)
        state.request(anonymous.id, listOf(anonymous), 0)
        assertEquals(EvRouteOutcome.SUCCESS, state.observe(listOf(anonymous), EvAudioFact(anonymous, "decoded", "pcm16"), 1))
        assertEquals(anonymous, state.current?.device)
        assertEquals(listOf(a), state.history)
    }
}
