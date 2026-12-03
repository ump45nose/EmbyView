package org.moonfin.nativevideo

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.util.Util
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioOutput
import androidx.media3.exoplayer.audio.AudioOutputProvider
import androidx.media3.exoplayer.audio.AudioTrackAudioOutput
import androidx.media3.exoplayer.audio.ForwardingAudioOutput
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import org.moonfin.nativevideo.iec.Iec61937AudioOutput
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.atomic.AtomicReference

internal fun evAudioKind(type: Int): String? = when (type) {
    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET,
    AudioDeviceInfo.TYPE_BLE_SPEAKER, AudioDeviceInfo.TYPE_BLE_BROADCAST,
    AudioDeviceInfo.TYPE_HEARING_AID -> "bluetooth"
    AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC,
    AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE -> "speaker"
    // SCO/telephony, remote submix and virtual output ports are not media sinks.
    AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET,
    AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL,
    AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET,
    AudioDeviceInfo.TYPE_USB_ACCESSORY, AudioDeviceInfo.TYPE_DOCK,
    AudioDeviceInfo.TYPE_DOCK_ANALOG, AudioDeviceInfo.TYPE_AUX_LINE -> "other"
    else -> null
}

private val transientRouteNamespace = UUID.randomUUID().toString()

private fun describe(device: AudioDeviceInfo): EvAudioDevice? {
    val kind = evAudioKind(device.type) ?: return null
    val address = if (Build.VERSION.SDK_INT >= 28) runCatching { device.address }.getOrDefault("") else ""
    // Never persist a transient port ID or try to identify two headphones by name.
    // If the platform withholds the address, enumerate the connected sink but
    // use only a session-local identity and never persist it as BT history.
    val rememberable = kind != "bluetooth" || address.isNotBlank()
    val identity = if (kind == "bluetooth" && rememberable) "bluetooth:${address.uppercase()}"
        else if (!rememberable) "$transientRouteNamespace:${device.type}:${device.id}"
        else "${device.type}:${address.ifBlank { device.id.toString() }}"
    val id = MessageDigest.getInstance("SHA-256").digest(identity.toByteArray())
        .joinToString("") { "%02x".format(it) }
    return EvAudioDevice(id, device.productName.toString(), kind, rememberable)
}

@UnstableApi
internal class EmbyViewAudioRoute(context: Context, private val onRouteChanged: () -> Unit) {
    private val manager = context.getSystemService(AudioManager::class.java)
    private val storage = context.getSharedPreferences("embyview.audioOutput.v1", Context.MODE_PRIVATE)
    private val state = EvAudioRouteState(readHistory())
    private var savedHistory = state.history
    @Volatile private var sourceToken: Int? = null
    private var previousRequest: String? = null
    private var result: MethodChannel.Result? = null
    private var lastWire: Map<String, Any?>? = null
    @Volatile private var bluetoothRoute = false
    @Volatile private var preferred: AudioDeviceInfo? = null
    @Volatile private var provider: EvAudioOutputProvider? = null
    private data class Opened(val track: AudioTrack, val encoding: Int)
    private val opened = AtomicReference<Opened?>()

    private fun readHistory(): List<EvAudioDevice> = runCatching {
        val list = JSONArray(storage.getString("history", "[]"))
        (0 until list.length()).map { index ->
            val item = list.getJSONObject(index)
            EvAudioDevice(item.getString("id"), item.getString("name"), "bluetooth")
        }
    }.getOrDefault(emptyList())

    private fun saveHistory() {
        if (savedHistory == state.history) return
        savedHistory = state.history
        val list = JSONArray()
        state.history.forEach { list.put(JSONObject().put("id", it.id).put("name", it.name)) }
        storage.edit().putString("history", list.toString()).apply()
    }

    private fun devices(): Map<EvAudioDevice, AudioDeviceInfo> = if (Build.VERSION.SDK_INT < 23) emptyMap() else
        manager?.getDevices(AudioManager.GET_DEVICES_OUTPUTS).orEmpty()
            .mapNotNull { device -> describe(device)?.let { it to device } }
            .distinctBy { it.first.id }.toMap()

    fun wrap(delegate: AudioOutputProvider): AudioOutputProvider =
        EvAudioOutputProvider(delegate, this).also { provider = it }

    fun begin(token: Int?, player: ExoPlayer) {
        if (Build.VERSION.SDK_INT < 23 || sourceToken == token) return
        result?.error("AUDIO_OUTPUT", "播放源已变更", null)
        result = null
        val wasPending = state.pending != null
        sourceToken = token
        state.reset()
        opened.set(null)
        lastWire = null
        // Keep a confirmed explicit choice across episodes, not across a
        // legacy Moonfin source or a closed playback session.
        if (token == null || wasPending) setPreferred(null, player)
        if (token != null) {
            val device = preferred?.let { old -> devices().entries.firstOrNull { it.key.id == describe(old)?.id }?.value }
            bluetoothRoute = if (Build.VERSION.SDK_INT >= 33) runCatching {
                manager?.getAudioDevicesForAttributes(android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MOVIE).build())
                    ?.any { evAudioKind(it.type) == "bluetooth" } == true
            }.getOrDefault(false) else runCatching { manager?.isBluetoothA2dpOn == true }.getOrDefault(false)
            setPreferred(device, player)
        }
    }

    fun onPlayerCreated(player: ExoPlayer) {
        preferred?.let(player::setPreferredAudioDevice)
    }

    fun end(player: ExoPlayer? = null) {
        result?.error("AUDIO_OUTPUT", "播放已结束", null)
        result = null
        sourceToken = null
        state.reset()
        lastWire = null
        if (player != null) setPreferred(null, player) else preferred = null
        bluetoothRoute = false
        opened.set(null)
    }

    fun select(token: Int?, id: String?, player: ExoPlayer, result: MethodChannel.Result) {
        if (token == null || token != sourceToken) {
            result.error("AUDIO_OUTPUT", "播放源已变更", null)
            return
        }
        if (state.pending != null) {
            result.error("AUDIO_OUTPUT", "正在切换音频输出", null)
            return
        }
        val connected = devices()
        if (id == null || !state.request(id, connected.keys.toList(), SystemClock.elapsedRealtime())) {
            publish(connected.keys.toList())
            result.error("AUDIO_OUTPUT", state.failure ?: "输出设备不可用", null)
            return
        }
        val current = state.current
        // An already confirmed output needs no renderer reconfiguration.
        // It also provides a safe single-output operation on emulators.
        if (current?.device?.id == id &&
            state.observe(connected.keys.toList(), current, SystemClock.elapsedRealtime()) == EvRouteOutcome.SUCCESS) {
            publish(connected.keys.toList())
            result.success(null)
            return
        }
        previousRequest = state.current?.device?.id ?: preferred?.let(::describe)?.id
        this.result = result
        setPreferred(connected.entries.first { it.key.id == id }.value, player)
        publish(connected.keys.toList())
    }

    private fun setPreferred(device: AudioDeviceInfo?, player: ExoPlayer) {
        preferred = device
        if (Build.VERSION.SDK_INT < 23) return
        onRouteChanged()
        player.setPreferredAudioDevice(device)
        // The preferred-device message and this invalidation are queued on the
        // same playback looper. Media3 re-queries AudioCapabilities on that
        // device and reselects the decoder/bypass path, not the media source.
        provider?.invalidate(player)
    }

    fun poll(player: ExoPlayer, encodingName: (Int) -> String) {
        if (sourceToken == null) return
        val devices = devices()
        val track = opened.get()?.takeIf { player.currentMediaItem?.mediaId == "embyview:$sourceToken" }
        val routed = track?.let { runCatching { it.track.routedDevice }.getOrNull() }
        val fact = routed?.let(::describe)?.let {
            // For IEC packing, the platform track carries IEC61937 while
            // the initialized output config identifies the packed codec.
            // Every other path reports the actual opened AudioTrack encoding.
            val encoding = if (track.track.audioFormat == 13) track.encoding else track.track.audioFormat
            EvAudioFact(it, if (Util.isEncodingLinearPcm(encoding)) "decoded" else "passthrough",
                encodingName(encoding))
        }
        val bluetooth = routed?.let { evAudioKind(it.type) == "bluetooth" }
        if (bluetooth != null && bluetoothRoute != bluetooth) {
            bluetoothRoute = bluetooth
            onRouteChanged()
            provider?.invalidate(player)
        }
        val outcome = state.observe(devices.keys.toList(), fact, SystemClock.elapsedRealtime())
        when (outcome) {
            EvRouteOutcome.SUCCESS -> Unit
            EvRouteOutcome.FAILURE -> {
                val prior = devices.entries.firstOrNull { it.key.id == previousRequest }?.value
                setPreferred(prior, player)
            }
            EvRouteOutcome.NONE -> {
                if (state.pending == null && preferred != null && devices.values.none { it.id == preferred?.id }) {
                    setPreferred(null, player)
                }
            }
        }
        saveHistory()
        publish(devices.keys.toList())
        if (outcome != EvRouteOutcome.NONE) {
            val receipt = result
            result = null
            val failure = state.failure
            // Publish the confirmed snapshot before completing the operation.
            // Media3Bridge posts events on the main looper too.
            Handler(Looper.getMainLooper()).post {
                if (outcome == EvRouteOutcome.SUCCESS) receipt?.success(null)
                else receipt?.error("AUDIO_OUTPUT", failure, null)
            }
        }
    }

    private fun publish(devices: List<EvAudioDevice>) {
        val wire = mapOf(
            "event" to "embyViewAudioOutput", "evSourceToken" to sourceToken,
            "switchingSupported" to true, "devices" to state.ordered(devices).map { it.wire() },
            "current" to state.current?.device?.wire(), "delivery" to (state.current?.delivery ?: "unknown"),
            "encoding" to state.current?.encoding, "pendingDeviceId" to state.pending,
            "lastBluetoothDeviceId" to state.history.firstOrNull()?.id,
            "lastBluetoothDeviceName" to state.history.firstOrNull()?.name,
            "failure" to state.failure,
        )
        if (wire != lastWire) { lastWire = wire; Media3Bridge.emitEvent(wire) }
    }

    val outputKind: String?
        get() = evAudioOutputKind(
            preferred?.let { evAudioKind(it.type) },
            opened.get()?.track?.let { runCatching { it.routedDevice }.getOrNull() }
                ?.let { evAudioKind(it.type) },
            bluetoothRoute,
        )

    private fun preferredKind(config: AudioOutputProvider.FormatConfig): String? =
        config.preferredDevice?.let { evAudioKind(it.type) } ?: outputKind

    /** Media3's stock provider still probes actual route capabilities. The only
     * extra veto is encoded/offloaded audio on Bluetooth. */
    fun allows(config: AudioOutputProvider.FormatConfig): Boolean =
        sourceToken == null || config.format.sampleMimeType == MimeTypes.AUDIO_RAW ||
            evAllowsEncodedOutput(preferredKind(config), true)

    private class EvAudioOutputProvider(
        private val delegate: AudioOutputProvider,
        private val route: EmbyViewAudioRoute,
    ) : AudioOutputProvider by delegate {
        private val listeners = mutableSetOf<AudioOutputProvider.Listener>()
        override fun addListener(listener: AudioOutputProvider.Listener) {
            listeners.add(listener)
            delegate.addListener(listener)
        }
        override fun removeListener(listener: AudioOutputProvider.Listener) {
            listeners.remove(listener)
            delegate.removeListener(listener)
        }
        fun invalidate(player: ExoPlayer) {
            Handler(player.playbackLooper).post {
                (delegate as? org.moonfin.nativevideo.iec.Iec61937AudioOutputProvider)?.invalidateRouteProbe()
                listeners.toList().forEach { it.onFormatSupportChanged() }
            }
        }
        override fun getFormatSupport(config: AudioOutputProvider.FormatConfig): AudioOutputProvider.FormatSupport {
            return if (route.allows(config)) delegate.getFormatSupport(config) else AudioOutputProvider.FormatSupport.UNSUPPORTED
        }
        override fun getAudioOutput(config: AudioOutputProvider.OutputConfig): AudioOutput {
            val output = delegate.getAudioOutput(config)
            val track = when (output) {
                is AudioTrackAudioOutput -> output.audioTrack
                is Iec61937AudioOutput -> output.audioTrack
                else -> null
            } ?: return output
            val observation = Opened(track, config.encoding)
            route.opened.set(observation)
            return object : ForwardingAudioOutput(output) {
                override fun release() {
                    route.opened.compareAndSet(observation, null)
                    super.release()
                }
            }
        }
    }
}
