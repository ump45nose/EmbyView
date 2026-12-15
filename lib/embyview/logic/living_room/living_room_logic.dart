import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/host.dart';
import '../../contracts/playback.dart';
import '../../contracts/preferences.dart';

@immutable
final class LivingRoomExitCapsule {
  const LivingRoomExitCapsule.toLauncher(String name) : launcherName = name;
  const LivingRoomExitCapsule.exitApp() : launcherName = null;

  final String? launcherName;

  String get message =>
      launcherName == null ? '再按返回 退出 EmbyView' : '再按返回 回到 $launcherName';

  @override
  bool operator ==(Object other) =>
      other is LivingRoomExitCapsule && other.launcherName == launcherName;

  @override
  int get hashCode => launcherName.hashCode;
}

enum LivingRoomDisconnectNotice { browsing, playerPaused }

@immutable
final class LivingRoomState {
  const LivingRoomState({
    this.exitCapsule,
    this.disconnectNotice,
    this.gamepadProfile = EvGamepadProfile.ds5,
    this.gamepadConnected = false,
  });

  final LivingRoomExitCapsule? exitCapsule;
  final LivingRoomDisconnectNotice? disconnectNotice;
  final EvGamepadProfile gamepadProfile;
  final bool gamepadConnected;

  @override
  bool operator ==(Object other) =>
      other is LivingRoomState &&
      other.exitCapsule == exitCapsule &&
      other.disconnectNotice == disconnectNotice &&
      other.gamepadProfile == gamepadProfile &&
      other.gamepadConnected == gamepadConnected;

  @override
  int get hashCode => Object.hash(
    exitCapsule,
    disconnectNotice,
    gamepadProfile,
    gamepadConnected,
  );
}

/// Windows-only rules. The composition host creates this controller only for
/// WindowsEmbyViewHost, supplies its input stream and binds the active player.
/// Widgets render [state] and listen to the non-replaying [openGamepadGuide]
/// event. Navigation decides when to call [onConfirmExit]; this class never
/// inspects the page, rail or navigation stack.
final class LivingRoomLogic {
  LivingRoomLogic({
    required EmbyViewHost host,
    required EmbyViewPreferences preferences,
    required Stream<void> gamepadInputEvents,
    PlaybackSession? playbackSession,
  }) : _host = host,
       _preferences = preferences,
       _playback = playbackSession {
    _hostSnapshot = host.snapshot;
    _state = ValueNotifier(
      LivingRoomState(
        gamepadProfile: _hostSnapshot.gamepadProfile,
        gamepadConnected: _hostSnapshot.gamepadConnected,
      ),
    );
    _hostSub = host.changes.listen(_onHostChanged);
    _inputSub = gamepadInputEvents.listen((_) => _onGamepadInput());
  }

  static const exitConfirmationDuration = Duration(seconds: 3);
  static const browsingNoticeDuration = Duration(seconds: 3);

  final EmbyViewHost _host;
  final EmbyViewPreferences _preferences;
  late final ValueNotifier<LivingRoomState> _state;
  final _guideEvents = StreamController<void>.broadcast(sync: true);
  late final StreamSubscription<EmbyViewHostSnapshot> _hostSub;
  late final StreamSubscription<void> _inputSub;
  late EmbyViewHostSnapshot _hostSnapshot;
  PlaybackSession? _playback;
  Timer? _exitTimer, _noticeTimer;
  bool _guideRequested = false, _guideSeenLocally = false;
  bool _disposed = false, _exiting = false;
  int _disconnectRevision = 0;

  ValueListenable<LivingRoomState> get state => _state;
  Stream<void> get openGamepadGuide => _guideEvents.stream;

  LivingRoomExitCapsule get _exitCapsule {
    final name = _hostSnapshot.launcherName;
    return name == null
        ? const LivingRoomExitCapsule.exitApp()
        : LivingRoomExitCapsule.toLauncher(name);
  }

  void _publish({
    LivingRoomExitCapsule? exitCapsule,
    LivingRoomDisconnectNotice? disconnectNotice,
  }) {
    if (_disposed) return;
    _state.value = LivingRoomState(
      exitCapsule: exitCapsule,
      disconnectNotice: disconnectNotice,
      gamepadProfile: _hostSnapshot.gamepadProfile,
      gamepadConnected: _hostSnapshot.gamepadConnected,
    );
  }

  /// Called only after NavBackResult.confirmExit. A second confirmation must
  /// arrive before the timer expires; further presses cannot duplicate exit.
  void onConfirmExit() {
    if (_disposed || _exiting) return;
    _exitTimer?.cancel();
    if (_state.value.exitCapsule != null) {
      _exiting = true;
      _publish(disconnectNotice: _state.value.disconnectNotice);
      unawaited(_host.exit());
      return;
    }
    _publish(
      exitCapsule: _exitCapsule,
      disconnectNotice: _state.value.disconnectNotice,
    );
    _exitTimer = Timer(exitConfirmationDuration, () {
      _publish(disconnectNotice: _state.value.disconnectNotice);
    });
  }

  /// The host calls this for another key, before dispatching its normal action.
  /// In particular it must not call this for the confirming Back press.
  void onOtherKey() {
    if (_disposed) return;
    _exitTimer?.cancel();
    _noticeTimer?.cancel();
    _disconnectRevision++;
    _publish();
  }

  void _onGamepadInput() {
    if (_disposed ||
        _guideRequested ||
        _guideSeenLocally ||
        _preferences.current.gamepadGuideSeen)
      return;
    _guideRequested = true;
    _guideEvents.add(null);
  }

  /// Called when the user closes the guide, never merely when it is shown.
  void markGuideSeen() {
    if (_disposed || _guideSeenLocally) return;
    _guideSeenLocally = true;
    unawaited(_saveGuideSeen());
  }

  Future<void> _saveGuideSeen() async {
    try {
      await _preferences.update(
        _preferences.current.copyWith(gamepadGuideSeen: true),
      );
    } catch (error) {
      debugPrint(
        '[LivingRoomLogic] Saving gamepad guide preference failed: $error',
      );
    }
  }

  /// Supply null on leaving playback and a fresh session on replacement.
  /// The current snapshot is read at disconnect, including paused/ended state.
  void bindPlayback(PlaybackSession? session) {
    if (_disposed || identical(_playback, session)) return;
    _playback = session;
    _disconnectRevision++;
    if (_state.value.disconnectNotice ==
        LivingRoomDisconnectNotice.playerPaused) {
      _publish(exitCapsule: _state.value.exitCapsule);
    }
  }

  void _onHostChanged(EmbyViewHostSnapshot next) {
    if (_disposed) return;
    final disconnected =
        _hostSnapshot.gamepadConnected && !next.gamepadConnected;
    final reconnected =
        !_hostSnapshot.gamepadConnected && next.gamepadConnected;
    _hostSnapshot = next;
    _publish(
      exitCapsule: _state.value.exitCapsule == null ? null : _exitCapsule,
      disconnectNotice: _state.value.disconnectNotice,
    );
    if (!disconnected && !reconnected) return;
    _noticeTimer?.cancel();
    final revision = ++_disconnectRevision;
    if (reconnected) {
      _publish(exitCapsule: _state.value.exitCapsule);
      return; // Reconnection never resumes playback.
    }
    final session = _playback;
    if (session != null && session.snapshot.phase == PlaybackPhase.playing) {
      unawaited(_pauseForDisconnect(session, revision));
    } else {
      _showBrowsingNotice();
    }
  }

  Future<void> _pauseForDisconnect(
    PlaybackSession session,
    int revision,
  ) async {
    try {
      await session.pause();
      if (_disposed ||
          revision != _disconnectRevision ||
          !identical(session, _playback))
        return;
      _publish(
        exitCapsule: _state.value.exitCapsule,
        disconnectNotice: LivingRoomDisconnectNotice.playerPaused,
      );
    } catch (error) {
      // Do not claim "paused" if the player rejected the pause.
      debugPrint(
        '[LivingRoomLogic] Pausing on gamepad disconnect failed: $error',
      );
      if (!_disposed && revision == _disconnectRevision) _showBrowsingNotice();
    }
  }

  void _showBrowsingNotice() {
    _publish(
      exitCapsule: _state.value.exitCapsule,
      disconnectNotice: LivingRoomDisconnectNotice.browsing,
    );
    _noticeTimer = Timer(browsingNoticeDuration, () {
      _publish(exitCapsule: _state.value.exitCapsule);
    });
  }

  /// The controller owns subscriptions and timers, never the host or player.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _exitTimer?.cancel();
    _noticeTimer?.cancel();
    unawaited(_hostSub.cancel());
    unawaited(_inputSub.cancel());
    unawaited(_guideEvents.close());
    _state.dispose();
  }
}
