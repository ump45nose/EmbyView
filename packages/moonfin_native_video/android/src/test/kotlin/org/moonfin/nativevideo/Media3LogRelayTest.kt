package org.moonfin.nativevideo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class Media3LogRelayTest {
    @Test
    fun removesWholeAuthHeadersButPreservesAdjacentJsonFieldsAndLines() {
        val input = """
            Authorization: Digest username="opaque-user", response="opaque-digest", nonce="opaque-nonce"
            X-Emby-Authorization: MediaBrowser Client="opaque-client", DeviceId="opaque-device", Token="opaque-token"
            {"Authorization":"Digest username=\"opaque-json-user\", uri=\"https://emby.test/stream?api_key=opaque-key\", response=\"opaque-json-digest\"","X-Emby-Token":"opaque-json-token","status":502}
            HTTP 502
        """.trimIndent()
        val safe = Media3LogRelay.redact(input)
        assertEquals(
            """
                Authorization: [REDACTED]
                X-Emby-Authorization: [REDACTED]
                {"Authorization":"[REDACTED]","X-Emby-Token":"[REDACTED]","status":502}
                HTTP 502
            """.trimIndent(),
            safe,
        )
    }

    @Test
    fun nativeAndBridgeLogPayloadsContainOnlySanitizedThrowableChain() {
        val cdn = "https://cdn.115.test/movie?sign=secret-sign&t=secret-time&expires=secret-expiry#secret-fragment"
        val emby = "https://emby.test/stream?api_key=secret-key"
        val deepest = IllegalArgumentException("bad source $emby\nAuthorization: Digest username=user, response=secret-response")
        val outer = IllegalStateException("cannot open $cdn", deepest)
        outer.addSuppressed(IllegalArgumentException("X-Emby-Token: secret-suppressed"))
        val safe = Media3LogRelay.safeLog("HTTP 502 at $cdn", outer)

        assertEquals("HTTP 502 at https://[REDACTED]/movie", safe.message)
        for (output in listOf(safe.androidMessage, safe.message + "\n" + safe.error)) {
            for (secret in listOf(
                "secret-sign", "secret-time", "secret-expiry", "secret-fragment",
                "secret-key", "secret-response", "secret-suppressed",
            )) {
                assertFalse("credential reached sink", output.contains(secret))
            }
            assertTrue(output.contains("Caused by: java.lang.IllegalArgumentException"))
            assertTrue(output.contains("Suppressed: java.lang.IllegalArgumentException"))
            assertTrue(output.contains("https://[REDACTED]/stream"))
            assertTrue(output.contains("Authorization: [REDACTED]"))
        }
    }
}
