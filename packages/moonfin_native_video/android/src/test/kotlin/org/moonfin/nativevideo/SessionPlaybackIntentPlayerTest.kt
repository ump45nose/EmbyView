package org.moonfin.nativevideo

import androidx.media3.common.Player
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class SessionPlaybackIntentPlayerTest {
    private class PlayerProbe {
        var playWhenReady = false
        var forwardedCalls = 0
        var rawNextCalls = 0

        val player: Player = Proxy.newProxyInstance(
            Player::class.java.classLoader,
            arrayOf(Player::class.java),
        ) { proxy, method, args ->
            when (method.name) {
                "getPlayWhenReady" -> playWhenReady
                "getAvailableCommands" -> Player.Commands.EMPTY
                "seekToNext", "seekToNextMediaItem" -> { rawNextCalls++; null }
                "play", "pause", "setPlayWhenReady" -> {
                    forwardedCalls++
                    if (method.name == "play") playWhenReady = true
                    if (method.name == "pause") playWhenReady = false
                    if (method.name == "setPlayWhenReady") playWhenReady = args!![0] as Boolean
                    null
                }
                "equals" -> proxy === args?.get(0)
                "hashCode" -> System.identityHashCode(proxy)
                "toString" -> "PlayerProbe"
                else -> when (method.returnType) {
                    java.lang.Boolean.TYPE -> false
                    java.lang.Integer.TYPE -> 0
                    java.lang.Long.TYPE -> 0L
                    java.lang.Float.TYPE -> 0f
                    java.lang.Double.TYPE -> 0.0
                    else -> null
                }
            }
        } as Player
    }

    @Test
    fun `phone system next advertises Flutter episode and dispatches once without raw seek`() {
        val probe = PlayerProbe()
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        var current = true
        var hasNext = true
        var nextRequests = 0
        wrapper.updateRequestHandler({ current }, {})
        wrapper.updatePhoneNavigation({ hasNext }, { nextRequests++ })

        // ExoPlayer has a single media item and no native next command.
        assertTrue(wrapper.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
        assertTrue(wrapper.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM))
        assertFalse(wrapper.isCommandAvailable(Player.COMMAND_SEEK_TO_PREVIOUS))
        wrapper.seekToNext() // headphone / controller transport
        assertEquals(1, nextRequests)
        wrapper.seekToNextMediaItem() // notification next button
        assertEquals(2, nextRequests)
        assertEquals(0, probe.rawNextCalls)

        val changes = mutableListOf<Boolean>()
        wrapper.addListener(object : Player.Listener {
            override fun onAvailableCommandsChanged(commands: Player.Commands) {
                changes.add(commands.contains(Player.COMMAND_SEEK_TO_NEXT))
            }
        })
        hasNext = false
        wrapper.notifyPhoneNavigationChanged()
        assertEquals(listOf(false), changes)
        assertFalse(wrapper.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM))
        wrapper.seekToNext()
        wrapper.seekToNextMediaItem()
        assertEquals(2, nextRequests)
        assertEquals(0, probe.rawNextCalls)

        hasNext = true
        wrapper.notifyPhoneNavigationChanged()
        assertEquals(listOf(false, true), changes)
        current = false
        wrapper.seekToNext()
        assertFalse(wrapper.isCommandAvailable(Player.COMMAND_SEEK_TO_NEXT))
        assertEquals(2, nextRequests)

        // New episode metadata can arrive before the same raw player's source
        // guard is rebound. Rebinding must publish availability again.
        wrapper.notifyPhoneNavigationChanged()
        assertEquals(listOf(false, true, false), changes)
        wrapper.updateRequestHandler({ true }, {})
        assertEquals(listOf(false, true, false, true), changes)
        wrapper.seekToNext()
        assertEquals(3, nextRequests)
        assertEquals(0, probe.rawNextCalls)
    }

    @Test
    fun `TV next keeps its existing raw transport path`() {
        val probe = PlayerProbe()
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        wrapper.updateRequestHandler({ true }, {})
        wrapper.seekToNext()
        wrapper.seekToNextMediaItem()
        assertEquals(2, probe.rawNextCalls)
    }

    @Test
    fun `notification play waits without playing raw media then network allow resumes once`() {
        val probe = PlayerProbe()
        val events = mutableListOf<Boolean>()
        val intent = PhoneNetworkPlayIntent(events::add)
        var decision = PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        fun request(play: Boolean) {
            if (!play) {
                intent.clear()
                probe.player.pause()
            } else if (intent.requestPlay(decision) == PhonePlaybackPermitDecision.ALLOW) {
                probe.player.play()
            }
        }
        wrapper.updateRequestHandler({ true }, ::request, { intent.isWaiting })
        wrapper.play()
        assertTrue(intent.isWaiting)
        assertTrue(wrapper.playWhenReady) // system shows Pause
        assertEquals(Player.STATE_READY, wrapper.playbackState)
        assertFalse(wrapper.isPlaying)
        assertFalse(probe.playWhenReady)
        assertEquals(listOf(true), events)

        decision = PhonePlaybackPermitDecision.ALLOW
        if (intent.takeOnNetworkChange(decision)) request(true)
        assertTrue(probe.playWhenReady)
        assertFalse(intent.takeOnNetworkChange(decision))
        assertEquals(1, probe.forwardedCalls)
        assertEquals(listOf(true, false), events)
    }

    @Test
    fun `waiting snapshot includes current source and orders observations before and after pause`() {
        val events = mutableListOf<Map<String, Any>>()
        lateinit var intent: PhoneNetworkPlayIntent
        intent = PhoneNetworkPlayIntent { events.add(intent.snapshot(12)) }
        intent.requestPlay(PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK)
        val waiting = intent.snapshot(12)
        assertEquals(12, waiting["evSourceToken"])
        assertEquals(true, waiting["waiting"])
        intent.clear()
        val cleared = intent.snapshot(12)
        assertEquals(false, cleared["waiting"])
        assertTrue((waiting["waitingRevision"] as Long) > (events[0]["waitingRevision"] as Long))
        assertTrue((events[1]["waitingRevision"] as Long) > (waiting["waitingRevision"] as Long))
        assertTrue((cleared["waitingRevision"] as Long) > (events[1]["waitingRevision"] as Long))
        val next = PhoneNetworkPlayIntent {}.snapshot(13)
        assertEquals(13, next["evSourceToken"])
        assertEquals(false, next["waiting"])
        assertTrue((next["waitingRevision"] as Long) > (cleared["waitingRevision"] as Long))
    }

    @Test
    fun `notification pause cancels a player-originated wait and block consumes pending intent`() {
        val probe = PlayerProbe()
        val events = mutableListOf<Boolean>()
        val intent = PhoneNetworkPlayIntent(events::add)
        fun request(play: Boolean) {
            if (play) intent.requestPlay(PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK)
            else intent.clear()
        }
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        wrapper.updateRequestHandler({ true }, ::request, { intent.isWaiting })
        request(true) // same callback used by the Flutter player
        wrapper.pause()
        assertFalse(wrapper.playWhenReady)
        assertFalse(intent.takeOnNetworkChange(PhonePlaybackPermitDecision.ALLOW))
        assertFalse(probe.playWhenReady)
        assertEquals(listOf(true, false), events)

        wrapper.play()
        assertFalse(intent.takeOnNetworkChange(PhonePlaybackPermitDecision.BLOCK_AND_STOP))
        assertFalse(intent.isWaiting)
        assertEquals(listOf(true, false, true, false), events)

        wrapper.play()
        wrapper.stop()
        assertFalse(intent.takeOnNetworkChange(PhonePlaybackPermitDecision.ALLOW))
        assertFalse(intent.isWaiting)
        wrapper.play()
        intent.clear() // source replacement or release
        assertFalse(intent.takeOnNetworkChange(PhonePlaybackPermitDecision.ALLOW))
    }

    @Test
    fun `redundant media session pauses still reach the viewer intent callback`() {
        val probe = PlayerProbe()
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        val requests = mutableListOf<Boolean>()
        wrapper.updateRequestHandler(isCurrent = { true }, onRequest = requests::add)

        wrapper.pause()
        wrapper.setPlayWhenReady(false)

        assertEquals(listOf(false, false), requests)
        assertFalse(probe.playWhenReady)
        assertEquals(0, probe.forwardedCalls)
    }

    @Test
    fun `media session play during correction updates intent without touching raw player`() {
        val probe = PlayerProbe()
        val session = DisplayRateSession()
        session.beginSource(3, playWhenReady = false)
        session.beginCorrection(3)
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        wrapper.updateRequestHandler(
            isCurrent = { session.isCurrent(3) && probe.player === wrapper.rawPlayer },
            onRequest = { playWhenReady -> session.requestPlayback(playWhenReady) },
        )

        wrapper.play()

        assertTrue(session.desiredPlayWhenReady)
        assertTrue(session.correctionHolding)
        assertFalse(probe.playWhenReady)
        assertEquals(0, probe.forwardedCalls)
    }

    @Test
    fun `same raw player can receive refreshed source guard and stale callback is rejected`() {
        val probe = PlayerProbe()
        val session = DisplayRateSession()
        session.beginSource(4, playWhenReady = true)
        val wrapper = SessionPlaybackIntentPlayer(probe.player)
        var oldRequests = 0
        var currentRequests = 0
        wrapper.updateRequestHandler(
            isCurrent = { session.isCurrent(4) },
            onRequest = { oldRequests++ },
        )
        session.beginSource(5, playWhenReady = true)
        wrapper.pause()
        assertEquals(0, oldRequests)

        wrapper.updateRequestHandler(
            isCurrent = { session.isCurrent(5) && probe.player === wrapper.rawPlayer },
            onRequest = { currentRequests++; session.requestPlayback(it) },
        )
        wrapper.pause()

        assertEquals(0, oldRequests)
        assertEquals(1, currentRequests)
        assertFalse(session.desiredPlayWhenReady)
        assertEquals(0, probe.forwardedCalls)
    }
}
