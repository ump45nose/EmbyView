package org.moonfin.nativevideo

import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.media3.common.Player
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

object Media3SessionController {
    private const val SESSION_ID = "moonfin_media3_session"
    private const val ACTION_SEEK_BACK_10 = "org.moonfin.nativevideo.SEEK_BACK_10"
    private const val ACTION_SEEK_FORWARD_10 = "org.moonfin.nativevideo.SEEK_FORWARD_10"
    private const val ACTION_NEXT_EPISODE = "org.moonfin.nativevideo.NEXT_EPISODE"
    private const val SEEK_STEP_MS = 10_000L

    private val cmdSeekBack10 = SessionCommand(ACTION_SEEK_BACK_10, Bundle.EMPTY)
    private val cmdSeekForward10 = SessionCommand(ACTION_SEEK_FORWARD_10, Bundle.EMPTY)
    private val cmdNextEpisode = SessionCommand(ACTION_NEXT_EPISODE, Bundle.EMPTY)

    @Volatile
    private var isPhoneDevice: Boolean = false

    private val sessionCallback = object : MediaSession.Callback {
        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
        ): MediaSession.ConnectionResult {
            val playerCommands = MediaSession.ConnectionResult.DEFAULT_PLAYER_COMMANDS
                .buildUpon()
                .add(Player.COMMAND_SEEK_TO_NEXT)
                .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                .add(Player.COMMAND_SEEK_TO_PREVIOUS)
                .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                .build()
            val sessionCommands = if (isPhoneDevice) {
                MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS
                    .buildUpon()
                    .add(cmdSeekBack10)
                    .add(cmdSeekForward10)
                    .add(cmdNextEpisode)
                    .build()
            } else {
                MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS
            }
            return MediaSession.ConnectionResult.accept(
                sessionCommands,
                playerCommands,
            )
        }

        override fun onCustomCommand(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
            customCommand: SessionCommand,
            args: Bundle,
        ): ListenableFuture<SessionResult> {
            val player = activeSessionPlayer ?: activePlayer
            return when (customCommand.customAction) {
                ACTION_SEEK_BACK_10 -> {
                    if (player != null) {
                        val target = (player.currentPosition - SEEK_STEP_MS).coerceAtLeast(0L)
                        player.seekTo(target)
                    }
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
                }

                ACTION_SEEK_FORWARD_10 -> {
                    if (player != null) {
                        val dur = player.duration
                        val raw = player.currentPosition + SEEK_STEP_MS
                        val target = if (dur > 0L) raw.coerceAtMost(dur) else raw
                        player.seekTo(target)
                    }
                    Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
                }

                ACTION_NEXT_EPISODE -> {
                    if (!uiMetadataBoolean("hasNext")) {
                        Futures.immediateFuture(
                            SessionResult(SessionResult.RESULT_ERROR_NOT_SUPPORTED),
                        )
                    } else {
                        if (isPhoneDevice) player?.seekToNextMediaItem()
                        else emitActivityAction("next")
                        Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
                    }
                }

                else -> super.onCustomCommand(session, controller, customCommand, args)
            }
        }

        override fun onPlayerCommandRequest(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
            playerCommand: Int,
        ): Int {
            return when (playerCommand) {
                Player.COMMAND_SEEK_TO_NEXT,
                Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_NEXT_WINDOW,
                -> {
                    if (!uiMetadataBoolean("hasNext")) {
                        SessionResult.RESULT_ERROR_NOT_SUPPORTED
                    } else {
                        // SUCCESS lets Media3 invoke the session player. Phone
                        // navigation is dispatched there exactly once, without
                        // also seeking ExoPlayer's single-item playlist.
                        if (!isPhoneDevice) emitActivityAction("next")
                        SessionResult.RESULT_SUCCESS
                    }
                }

                Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_PREVIOUS_WINDOW,
                -> {
                    if (!uiMetadataBoolean("hasPrevious")) {
                        SessionResult.RESULT_ERROR_NOT_SUPPORTED
                    } else {
                        emitActivityAction("previous")
                        SessionResult.RESULT_SUCCESS
                    }
                }

                Player.COMMAND_STOP -> {
                    if (isPhoneDevice) {
                        emitActivityAction("stop")
                    }
                    SessionResult.RESULT_SUCCESS
                }

                else -> SessionResult.RESULT_SUCCESS
            }
        }
    }

    @Volatile
    private var mediaSession: MediaSession? = null

    @Volatile
    private var activePlayer: Player? = null

    @Volatile
    private var activeSessionPlayer: Player? = null

    private var playbackIntentPlayer: SessionPlaybackIntentPlayer? = null

    @Volatile
    private var activeService: MoonfinMediaSessionService? = null

    @Synchronized
    fun attachPlayer(
        context: Context,
        player: Player,
        isPlaybackRequestCurrent: (() -> Boolean)? = null,
        onPlaybackRequest: ((Boolean) -> Unit)? = null,
        isWaitingForNetwork: () -> Boolean = { false },
    ) {
        isPhoneDevice = TvDeviceDetector.isConfirmedPhoneOrTablet(context.applicationContext)
        val sessionPlayer = if (isPlaybackRequestCurrent != null && onPlaybackRequest != null) {
            val wrapper = playbackIntentPlayer?.takeIf { it.rawPlayer === player }
                ?: SessionPlaybackIntentPlayer(player).also { playbackIntentPlayer = it }
            wrapper.updateRequestHandler(isPlaybackRequestCurrent, onPlaybackRequest, isWaitingForNetwork)
            if (isPhoneDevice) {
                wrapper.updatePhoneNavigation(
                    hasNext = { uiMetadataBoolean("hasNext") },
                    onNext = { emitActivityAction("next") },
                )
            }
            wrapper
        } else {
            playbackIntentPlayer = null
            player
        }
        val existingSession = mediaSession
        if (existingSession == null) {
            val appContext = context.applicationContext
            val sessionActivityIntent = appContext.packageManager.getLaunchIntentForPackage(
                appContext.packageName,
            )?.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val sessionBuilder = MediaSession.Builder(appContext, sessionPlayer)
                .setId(SESSION_ID)
                .setCallback(sessionCallback)
            if (sessionActivityIntent != null) {
                val sessionActivity = android.app.PendingIntent.getActivity(
                    appContext,
                    0,
                    sessionActivityIntent,
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                        android.app.PendingIntent.FLAG_IMMUTABLE,
                )
                sessionBuilder.setSessionActivity(sessionActivity)
            }
            mediaSession = sessionBuilder.build()
            refreshCustomLayoutLocked()
            runCatching {
                appContext.startService(Intent(appContext, MoonfinMediaSessionService::class.java))
            }
            activeService?.registerSession(mediaSession)
            activePlayer = player
            activeSessionPlayer = sessionPlayer
            return
        }

        if (activePlayer !== player || activeSessionPlayer !== sessionPlayer) {
            runCatching {
                existingSession.setPlayer(sessionPlayer)
            }
            activePlayer = player
            activeSessionPlayer = sessionPlayer
            refreshCustomLayoutLocked()
        }
    }

    @Synchronized
    fun bindService(service: MoonfinMediaSessionService) {
        activeService = service
        service.registerSession(mediaSession)
    }

    @Synchronized
    fun unbindService(service: MoonfinMediaSessionService) {
        if (activeService === service) {
            activeService = null
        }
    }

    @Synchronized
    fun currentSession(): MediaSession? = mediaSession

    @Synchronized
    fun releaseForPlayer(player: Player) {
        if (activePlayer !== player) {
            return
        }
        activeService?.unregisterSession(mediaSession)
        runCatching {
            mediaSession?.release()
        }
        mediaSession = null
        activePlayer = null
        activeSessionPlayer = null
        playbackIntentPlayer = null
    }

    @Synchronized
    fun notifyNetworkWaitingChanged(player: Player) {
        playbackIntentPlayer?.takeIf { it.rawPlayer === player }?.notifyNetworkWaitingChanged()
    }

    @Synchronized
    fun refreshCustomLayout() {
        refreshCustomLayoutLocked()
    }

    private fun refreshCustomLayoutLocked() {
        if (!isPhoneDevice) return
        val session = mediaSession ?: return
        playbackIntentPlayer?.notifyPhoneNavigationChanged()
        val buttons = buildList {
            add(
                CommandButton.Builder(CommandButton.ICON_SKIP_BACK_10)
                    .setDisplayName("后退 10 秒")
                    .setSessionCommand(cmdSeekBack10)
                    .setSlots(CommandButton.SLOT_BACK)
                    .build(),
            )
            add(
                CommandButton.Builder(CommandButton.ICON_SKIP_FORWARD_10)
                    .setDisplayName("前进 10 秒")
                    .setSessionCommand(cmdSeekForward10)
                    .setSlots(CommandButton.SLOT_FORWARD)
                    .build(),
            )
            if (uiMetadataBoolean("hasNext")) {
                add(
                    CommandButton.Builder(CommandButton.ICON_NEXT)
                        .setDisplayName("下一集")
                        .setPlayerCommand(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                        .setSlots(CommandButton.SLOT_OVERFLOW)
                        .build(),
                )
            }
        }
        runCatching {
            session.setMediaButtonPreferences(buttons)
        }
    }

    private fun uiMetadataBoolean(key: String): Boolean {
        return Media3Bridge.activeUiMetadata()[key] as? Boolean ?: false
    }

    private fun emitActivityAction(action: String) {
        Media3Bridge.emitEvent(
            mapOf(
                "event" to "activityAction",
                "action" to action,
            ),
        )
    }
}
