package org.moonfin.nativevideo

internal data class EvAudioDevice(val id: String, val name: String, val kind: String, val rememberable: Boolean = true) {
    fun wire() = mapOf("id" to id, "name" to name, "kind" to kind)
}
internal data class EvAudioFact(val device: EvAudioDevice, val delivery: String, val encoding: String?)
internal enum class EvRouteOutcome { NONE, SUCCESS, FAILURE }

/** Only observations from an opened AudioTrack can confirm a request. */
internal class EvAudioRouteState(initialHistory: List<EvAudioDevice> = emptyList()) {
    var current: EvAudioFact? = null
        private set
    var pending: String? = null
        private set
    var failure: String? = null
        private set
    var history = initialHistory.toList()
        private set
    private var deadline = 0L
    private var restoring: String? = null
    private var restoreDeadline = 0L

    fun ordered(devices: List<EvAudioDevice>): List<EvAudioDevice> = devices.sortedBy {
        if (it.kind != "bluetooth") -1 else history.indexOfFirst { used -> used.id == it.id }
            .let { index -> if (index < 0) Int.MAX_VALUE else index }
    }

    fun request(id: String, devices: List<EvAudioDevice>, now: Long): Boolean {
        if (pending != null) return false
        failure = null
        restoring = null
        if (devices.none { it.id == id }) {
            failure = "输出设备已断开"
            return false
        }
        pending = id
        deadline = now + 10_000
        return true
    }

    private fun fail(reason: String, now: Long): EvRouteOutcome {
        pending = null
        failure = reason
        // Do not adopt a transient fallback from the failed request while
        // the caller is re-applying the last confirmed output.
        restoring = current?.device?.id
        restoreDeadline = now + 10_000L
        return EvRouteOutcome.FAILURE
    }

    fun observe(devices: List<EvAudioDevice>, fact: EvAudioFact?, now: Long): EvRouteOutcome {
        val connectedFact = fact?.takeIf { f -> devices.any { it.id == f.device.id } }
        val target = pending
        if (target != null) {
            if (devices.none { it.id == target }) return fail("切换中的输出设备已断开", now)
            if (connectedFact?.device?.id == target &&
                (connectedFact.device.kind != "bluetooth" || connectedFact.delivery == "decoded")) {
                pending = null
                confirm(connectedFact)
                return EvRouteOutcome.SUCCESS
            }
            if (now >= deadline) return fail("系统未确认音频输出切换", now)
            return EvRouteOutcome.NONE
        }
        restoring?.let { prior ->
            if (connectedFact?.device?.id == prior) restoring = null
            else if (devices.any { it.id == prior } && now < restoreDeadline) return EvRouteOutcome.NONE
            else {
                restoring = null
                failure = "$failure；原设备未恢复"
                current = null
            }
        }
        if (connectedFact != null) confirm(connectedFact)
        else if (devices.none { it.id == current?.device?.id }) current = null
        return EvRouteOutcome.NONE
    }

    fun reset() {
        pending = null
        current = null
        failure = null
        restoring = null
    }

    private fun confirm(fact: EvAudioFact) {
        current = fact
        val device = fact.device
        if (device.kind == "bluetooth" && device.rememberable && history.firstOrNull() != device) {
            history = listOf(device) + history.filterNot { it.id == device.id }
        }
    }
}

internal fun evAllowsEncodedOutput(kind: String?, probed: Boolean) = kind != "bluetooth" && probed

// A requested route wins while the previous AudioTrack is still draining.
// The system route is needed before the first track opens (including API <33).
internal fun evAudioOutputKind(preferred: String?, routed: String?, bluetoothActive: Boolean): String? =
    preferred ?: routed ?: if (bluetoothActive) "bluetooth" else null
