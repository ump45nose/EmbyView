import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import '../../data/services/theme_music_service.dart';
import '../../playback/mpv_client_certificate.dart';
import '../../playback/mpv_player_registry.dart';
import '../contracts/common.dart';
import '../contracts/internal/authorized_resources.dart';
import '../contracts/media.dart';
import '../contracts/playback.dart';
import '../contracts/preferences.dart';

/// A separate ambient audio player: never enters PlaybackManager or reports
/// watch progress. Revisions revoke any asynchronous open before it can play.
final class MediaKitImmersionPlayback implements ImmersionPlayback {
  MediaKitImmersionPlayback({
    required this.preferences,
    this.legacyThemeMusic,
    Stream<bool>? mainPlaybackChanges,
    Player Function()? createPlayer,
    Future<void> Function(Player)? disposePlayer,
  }) : _create = createPlayer ?? MpvPlayerRegistry.instance.create,
       _dispose = disposePlayer ?? MpvPlayerRegistry.instance.dispose {
    _preferences = preferences.changes.listen(
      (_) => unawaited(_applyPreferences().catchError((_) {})),
    );
    _mainPlayback = mainPlaybackChanges?.listen((playing) {
      _mainPlaying = playing;
      if (playing) unawaited(stop().catchError((_) {}));
    });
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached ||
            state == AppLifecycleState.hidden) {
          unawaited(stop().catchError((_) {}));
        }
      },
    );
  }

  final EmbyViewPreferences preferences;
  final ThemeMusicService? legacyThemeMusic;
  final Player Function() _create;
  final Future<void> Function(Player) _dispose;
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  late final StreamSubscription<LocalPreferences> _preferences;
  StreamSubscription<bool>? _mainPlayback;
  late final AppLifecycleListener _lifecycle;
  List<StreamSubscription<dynamic>> _events = [];
  Player? _player;
  int _revision = 0;
  bool _closed = false, _muted = false, _mainPlaying = false;
  Future<void>? _closeFuture;
  Future<void> _stopping = Future.value();
  Timer? _openingTimeout;
  ImmersionSnapshot _snapshot = const ImmersionSnapshot();

  @override
  ImmersionSnapshot get snapshot => _snapshot;
  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;

  bool get _enabled =>
      preferences.current.themeMusic ||
      preferences.current.browseBgmMode != BrowseBgmMode.off;
  double get _volume => _muted ? 0 : preferences.current.themeVolume * 100;

  void _publish(
    PreviewState state, {
    Duration? position,
    Duration? duration,
    EmbyViewFailure? failure,
  }) {
    _snapshot = ImmersionSnapshot(
      theme: state,
      themePosition: position ?? _snapshot.themePosition,
      themeDuration: state == PreviewState.idle
          ? null
          : duration ?? _snapshot.themeDuration,
      themeMuted: _volume == 0,
      failure: failure,
    );
    if (!_closed) _changes.add(_snapshot);
  }

  @override
  Future<void> playTheme(PreviewRef? song) async {
    if (_closed) return;
    final revision = ++_revision;
    await _release();
    if (revision != _revision ||
        _closed ||
        !_enabled ||
        _mainPlaying ||
        song == null)
      return;
    if (song is! AuthorizedPreviewRef) {
      throw const EmbyViewFailure('预览资源不属于当前授权会话。');
    }
    legacyThemeMusic?.forceStop();
    _publish(
      PreviewState.loading,
      position: Duration.zero,
      duration: song.duration,
    );
    try {
      final player = _create();
      _player = player;
      bool current() =>
          identical(player, _player) && revision == _revision && !_closed;
      _events = [
        player.stream.position.listen((position) {
          if (current() && position > Duration.zero) {
            _openingTimeout?.cancel();
            _publish(PreviewState.ready, position: position);
          }
        }),
        player.stream.duration.listen((duration) {
          if (current() && duration > Duration.zero)
            _publish(_snapshot.theme, duration: duration);
        }),
        player.stream.completed.listen((completed) {
          if (current() && completed) unawaited(stop().catchError((_) {}));
        }),
        player.stream.error.listen((_) {
          if (current()) unawaited(_fail(revision).catchError((_) {}));
        }),
      ];
      _openingTimeout = Timer(const Duration(seconds: 15), () {
        if (current() && _snapshot.theme == PreviewState.loading)
          unawaited(_fail(revision).catchError((_) {}));
      });
      await applyMpvClientCertificate(player, song.uri.toString());
      if (!current()) return;
      await player.setVolume(_volume);
      if (!current()) return;
      await player.open(
        Media(song.uri.toString(), httpHeaders: song.headers),
        play: false,
      );
      if (!current()) return;
      await player.play();
    } catch (_) {
      if (_revision != revision || _closed) return;
      await _fail(revision);
      if (_snapshot.theme == PreviewState.failed) throw _snapshot.failure!;
    }
  }

  Future<void> _fail(int revision) async {
    ++_revision;
    await _release();
    if (_revision != revision + 1 || _closed) return;
    _publish(
      PreviewState.failed,
      failure: const EmbyViewFailure('主题曲暂时无法播放。', retryable: true),
    );
  }

  Future<void> _release() {
    _openingTimeout?.cancel();
    _openingTimeout = null;
    final player = _player;
    final events = _events;
    _player = null;
    _events = [];
    _publish(PreviewState.idle, position: Duration.zero);
    if (player == null) return _stopping;
    return _stopping = _stopping.catchError((_) {}).then((_) async {
      await Future.wait(events.map((event) => event.cancel()));
      try {
        await player.setVolume(0);
      } catch (_) {}
      try {
        await player.stop();
      } finally {
        await _dispose(player);
      }
    });
  }

  @override
  Future<void> setThemeMuted(bool muted) async {
    _muted = muted;
    await _player?.setVolume(_volume);
    _publish(_snapshot.theme, failure: _snapshot.failure);
  }

  Future<void> _applyPreferences() async {
    if (!_enabled)
      await stop();
    else
      await setThemeMuted(_muted);
  }

  @override
  Future<void> showMutedVideo(PreviewRef? video) async {
    if (video != null) throw const EmbyViewFailure('当前平台不支持背景视频预览。');
  }

  @override
  Widget videoSurface({Key? key}) => SizedBox.shrink(key: key);

  @override
  Future<void> stop() async {
    ++_revision;
    await _release();
  }

  Future<void> close() => _closeFuture ??= _close();
  Future<void> _close() async {
    _closed = true;
    _lifecycle.dispose();
    try {
      await stop();
    } finally {
      await _preferences.cancel();
      await _mainPlayback?.cancel();
      await _changes.close();
    }
  }
}

/// Backwards-compatible alias kept for existing imports and tests.
typedef AndroidImmersionPlayback = MediaKitImmersionPlayback;
