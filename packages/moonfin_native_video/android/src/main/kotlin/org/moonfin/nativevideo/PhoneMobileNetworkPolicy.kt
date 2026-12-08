package org.moonfin.nativevideo

/**
 * Three-tier Android network classification for phone mobile-network enforcement.
 */
enum class PhoneNetworkTier {
    /** Wi-Fi or Ethernet (unmetered LAN). */
    WIFI_OR_ETHERNET,

    /** Confirmed cellular transport or metered non-Wi-Fi/Ethernet network. */
    CELLULAR_OR_METERED,

    /** No active network or capabilities unavailable/unknown. */
    NONE_OR_UNKNOWN,
}

/**
 * Decision produced by [PhoneMobileNetworkPolicy.evaluate].
 */
enum class PhonePlaybackPermitDecision {
    /** Playback and media loading are permitted. */
    ALLOW,

    /**
     * Confirmed cellular/metered network under wifiOnly without a viewing permit
     * (or session already closed for ask): stop streaming and notify Flutter
     * with `networkBlocked`.
     */
    BLOCK_AND_STOP,

    /**
     * Network is absent or capabilities are unknown, regardless of mobile policy:
     * do not stop or close the active session; wait for the next network change.
     * New play requests wait for a permitted network without closing the source.
     */
    WAIT_UNKNOWN_NETWORK,
}

/**
 * Pure three-tier policy for Android phone mobile-network playback enforcement.
 * TV devices always evaluate to [PhonePlaybackPermitDecision.ALLOW].
 */
object PhoneMobileNetworkPolicy {
    fun evaluate(
        isPhoneOrTablet: Boolean,
        wifiOnlyPolicy: Boolean,
        allowedOnceForSession: Boolean,
        sessionClosedForAsk: Boolean,
        networkTier: PhoneNetworkTier,
    ): PhonePlaybackPermitDecision {
        if (!isPhoneOrTablet) return PhonePlaybackPermitDecision.ALLOW
        if (sessionClosedForAsk) return PhonePlaybackPermitDecision.BLOCK_AND_STOP
        return when (networkTier) {
            PhoneNetworkTier.WIFI_OR_ETHERNET -> PhonePlaybackPermitDecision.ALLOW
            PhoneNetworkTier.CELLULAR_OR_METERED ->
                if (!wifiOnlyPolicy || allowedOnceForSession) PhonePlaybackPermitDecision.ALLOW
                else PhonePlaybackPermitDecision.BLOCK_AND_STOP
            PhoneNetworkTier.NONE_OR_UNKNOWN -> PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK
        }
    }
}


/** Single source-owned pending play request. Uses the same policy for explicit
 * transport requests and network callbacks; merely losing a network does not
 * create a new play request. All calls run on the player's main thread.
 */
internal class PhoneNetworkPlayIntent(private val onWaitingChanged: (Boolean) -> Unit) {
    companion object {
        // Also orders observations across a replaced native view.
        private val observationSequence = java.util.concurrent.atomic.AtomicLong()
    }

    fun snapshot(sourceToken: Int): Map<String, Any> = mapOf(
        "evSourceToken" to sourceToken,
        "waiting" to isWaiting,
        "waitingRevision" to observationSequence.incrementAndGet(),
    )

    var isWaiting: Boolean = false
        private set

    fun requestPlay(decision: PhonePlaybackPermitDecision): PhonePlaybackPermitDecision {
        setWaiting(decision == PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK)
        return decision
    }

    /** Returns true once, only for an outstanding play request on ALLOW. */
    fun takeOnNetworkChange(decision: PhonePlaybackPermitDecision): Boolean {
        if (decision == PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK) return false
        val resume = isWaiting && decision == PhonePlaybackPermitDecision.ALLOW
        clear()
        return resume
    }

    fun clear() = setWaiting(false)

    private fun setWaiting(value: Boolean) {
        if (isWaiting == value) return
        isWaiting = value
        onWaitingChanged(value)
    }
}
