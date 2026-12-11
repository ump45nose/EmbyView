package org.moonfin.nativevideo

import org.junit.Assert.assertEquals
import org.junit.Test

class PhoneMobileNetworkPolicyTest {
    @Test
    fun `TV always allows regardless of policy or network tier`() {
        for (tier in PhoneNetworkTier.values()) {
            assertEquals(
                PhonePlaybackPermitDecision.ALLOW,
                PhoneMobileNetworkPolicy.evaluate(
                    isPhoneOrTablet = false,
                    wifiOnlyPolicy = true,
                    allowedOnceForSession = false,
                    sessionClosedForAsk = true,
                    networkTier = tier,
                ),
            )
        }
    }

    @Test
    fun `phone allows wifi or ethernet under wifiOnly without permit`() {
        assertEquals(
            PhonePlaybackPermitDecision.ALLOW,
            PhoneMobileNetworkPolicy.evaluate(
                isPhoneOrTablet = true,
                wifiOnlyPolicy = true,
                allowedOnceForSession = false,
                sessionClosedForAsk = false,
                networkTier = PhoneNetworkTier.WIFI_OR_ETHERNET,
            ),
        )
    }

    @Test
    fun `phone blocks and stops on confirmed cellular or metered under wifiOnly without permit`() {
        assertEquals(
            PhonePlaybackPermitDecision.BLOCK_AND_STOP,
            PhoneMobileNetworkPolicy.evaluate(
                isPhoneOrTablet = true,
                wifiOnlyPolicy = true,
                allowedOnceForSession = false,
                sessionClosedForAsk = false,
                networkTier = PhoneNetworkTier.CELLULAR_OR_METERED,
            ),
        )
    }

    @Test
    fun `phone waits without destructive stop when network is none or unknown under wifiOnly`() {
        assertEquals(
            PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK,
            PhoneMobileNetworkPolicy.evaluate(
                isPhoneOrTablet = true,
                wifiOnlyPolicy = true,
                allowedOnceForSession = false,
                sessionClosedForAsk = false,
                networkTier = PhoneNetworkTier.NONE_OR_UNKNOWN,
            ),
        )
    }

    @Test
    fun `phone allows cellular when allowedOnceForSession or policy is not wifiOnly`() {
        assertEquals(
            PhonePlaybackPermitDecision.ALLOW,
            PhoneMobileNetworkPolicy.evaluate(
                isPhoneOrTablet = true,
                wifiOnlyPolicy = true,
                allowedOnceForSession = true,
                sessionClosedForAsk = false,
                networkTier = PhoneNetworkTier.CELLULAR_OR_METERED,
            ),
        )
        assertEquals(
            PhonePlaybackPermitDecision.ALLOW,
            PhoneMobileNetworkPolicy.evaluate(
                isPhoneOrTablet = true,
                wifiOnlyPolicy = false,
                allowedOnceForSession = false,
                sessionClosedForAsk = false,
                networkTier = PhoneNetworkTier.CELLULAR_OR_METERED,
            ),
        )
    }

    @Test
    fun `no network waits even for original or granted cellular playback`() {
        for (wifiOnly in listOf(false, true)) {
            for (grant in listOf(false, true)) {
                assertEquals(
                    PhonePlaybackPermitDecision.WAIT_UNKNOWN_NETWORK,
                    PhoneMobileNetworkPolicy.evaluate(
                        isPhoneOrTablet = true,
                        wifiOnlyPolicy = wifiOnly,
                        allowedOnceForSession = grant,
                        sessionClosedForAsk = false,
                        networkTier = PhoneNetworkTier.NONE_OR_UNKNOWN,
                    ),
                )
            }
        }
    }

    @Test
    fun `phone keeps blocking once sessionClosedForAsk is set`() {
        for (tier in PhoneNetworkTier.values()) {
            assertEquals(
                PhonePlaybackPermitDecision.BLOCK_AND_STOP,
                PhoneMobileNetworkPolicy.evaluate(
                    isPhoneOrTablet = true,
                    wifiOnlyPolicy = true,
                    allowedOnceForSession = false,
                    sessionClosedForAsk = true,
                    networkTier = tier,
                ),
            )
        }
    }
}
