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
     * Network is absent or capabilities are unknown under wifiOnly without permit:
     * do not stop or close the active session; wait for the next network change.
     * New play requests may decline to start without destructively closing.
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
        if (!wifiOnlyPolicy || allowedOnceForSession) return PhonePlaybackPermitDecision.ALLOW
        return when (networkTier) {
            PhoneNetworkTier.WIFI_OR_ETHERNET -> PhonePlaybackPermitDecision.ALLOW
            PhoneNetworkTier.CELLULAR_OR_METERED -> PhonePlaybackPermitDecision.BLOCK_AND_STOP
            PhoneNetworkTier.NONE_OR_UNKNOWN -> PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK
        }
    }
}
