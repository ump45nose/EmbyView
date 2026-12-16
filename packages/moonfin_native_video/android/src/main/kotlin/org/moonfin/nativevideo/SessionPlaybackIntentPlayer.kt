package org.moonfin.nativevideo

import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.FlagSet

/** Routes even redundant MediaSession play/pause requests through viewer intent ownership. */
internal class SessionPlaybackIntentPlayer(val rawPlayer: Player) : ForwardingPlayer(rawPlayer) {
    private var isRequestCurrent: () -> Boolean = { false }
    private var onPlaybackRequest: (Boolean) -> Unit = {}
    private var isWaitingForNetwork: () -> Boolean = { false }
    private var phoneHasNext: (() -> Boolean)? = null
    private var onPhoneNext: () -> Unit = {}
    private val listeners = mutableSetOf<Player.Listener>()
    private val waiting get() = isRequestCurrent() && isWaitingForNetwork()

    fun updateRequestHandler(
        isCurrent: () -> Boolean,
        onRequest: (Boolean) -> Unit,
        isWaitingForNetwork: () -> Boolean = { false },
    ) {
        isRequestCurrent = isCurrent
        onPlaybackRequest = onRequest
        this.isWaitingForNetwork = isWaitingForNetwork
        // A source rebind can revive next after metadata arrived while the
        // previous source guard was stale, even when the raw player is reused.
        notifyPhoneNavigationChanged()
    }

    /** The episode list belongs to Flutter's current playback session, not ExoPlayer. */
    fun updatePhoneNavigation(hasNext: () -> Boolean, onNext: () -> Unit) {
        phoneHasNext = hasNext
        onPhoneNext = onNext
    }

    override fun getAvailableCommands(): Player.Commands {
        val hasNext = phoneHasNext ?: return super.getAvailableCommands()
        return super.getAvailableCommands().buildUpon()
            .remove(Player.COMMAND_SEEK_TO_PREVIOUS)
            .remove(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            .remove(Player.COMMAND_SEEK_TO_NEXT)
            .remove(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
            .apply {
                if (isRequestCurrent() && hasNext()) {
                    add(Player.COMMAND_SEEK_TO_NEXT)
                    add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                }
            }
            .build()
    }

    override fun isCommandAvailable(command: Int): Boolean = availableCommands.contains(command)

    override fun seekToNext() {
        if (phoneHasNext == null) super.seekToNext() else dispatchPhoneNext()
    }

    override fun seekToNextMediaItem() {
        if (phoneHasNext == null) super.seekToNextMediaItem() else dispatchPhoneNext()
    }

    private fun dispatchPhoneNext() {
        if (isRequestCurrent() && phoneHasNext?.invoke() == true) onPhoneNext()
    }

    fun notifyPhoneNavigationChanged() {
        if (phoneHasNext == null) return
        val commands = availableCommands
        val events = Player.Events(FlagSet.Builder()
            .add(Player.EVENT_AVAILABLE_COMMANDS_CHANGED)
            .build())
        for (listener in listeners.toList()) {
            listener.onAvailableCommandsChanged(commands)
            listener.onEvents(this, events)
        }
    }

    override fun play() = dispatch(true)

    override fun pause() = dispatch(false)

    override fun setPlayWhenReady(playWhenReady: Boolean) = dispatch(playWhenReady)

    // Present the outstanding transport intent to MediaSession as a cancellable
    // play request. Android's BUFFERING control is a non-clickable spinner;
    // READY + playWhenReady exposes Pause while the raw player (and its
    // isPlaying/clock) remains paused. This does not start media loading.
    override fun getPlayWhenReady(): Boolean = waiting || super.getPlayWhenReady()
    override fun getPlaybackState(): Int =
        if (waiting) Player.STATE_READY else super.getPlaybackState()

    override fun addListener(listener: Player.Listener) {
        listeners.add(listener)
        super.addListener(listener)
    }

    override fun removeListener(listener: Player.Listener) {
        listeners.remove(listener)
        super.removeListener(listener)
    }

    fun notifyNetworkWaitingChanged() {
        if (!isRequestCurrent()) return
        if (listeners.isEmpty()) return
        val events = Player.Events(FlagSet.Builder()
            .add(Player.EVENT_PLAY_WHEN_READY_CHANGED)
            .add(Player.EVENT_PLAYBACK_STATE_CHANGED)
            .build())
        for (listener in listeners.toList()) {
            listener.onPlayWhenReadyChanged(playWhenReady, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            listener.onPlaybackStateChanged(playbackState)
            listener.onEvents(this, events)
        }
    }

    override fun stop() {
        // Only intercept a stop when there is a pending phone intent.
        // The existing TV/Moonfin non-waiting stop remains a raw stop.
        if (waiting) dispatch(false)
        super.stop()
    }

    private fun dispatch(playWhenReady: Boolean) {
        if (isRequestCurrent()) onPlaybackRequest(playWhenReady)
    }
}
