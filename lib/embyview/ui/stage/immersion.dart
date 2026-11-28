import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/playback/browse_bgm.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';

typedef PresetBgmResolver = Future<PreviewRef?> Function(LocalPreferences prefs);

/// Coordinates card-hover dwell timers, stage backdrop/veil updates, muted
/// background video previews, detail theme music, and home/zone browse BGM
/// across the whole app.
///
/// Guarantees at most one background video and one audio track at any moment,
/// and stops all previews immediately on window blur, player entry, or rebind.
class Immersion extends ChangeNotifier {
  Immersion({
    EvStageController? stage,
    EmbyViewServices? services,
    PresetBgmResolver? presetBgmResolver,
  }) : _ownsStage = stage == null,
       stage = stage ?? EvStageController(),
       _presetBgmResolver = presetBgmResolver ?? EvBrowseBgmStore.instance.resolvePreset {
    this.stage.addListener(_onStageChanged);
    if (services != null) _attachServices(services);
  }

  /// Card hover delay before switching stage backdrop (`.spec/mockups/proto.js`).
  static const Duration backdropDwellDelay = Duration(milliseconds: 400);

  /// Default delay before requesting background video when preferences are unbound.
  static const Duration defaultVideoDwellDelay = Duration(milliseconds: 1700);

  /// Short dwell delay before switching Home/Zone BGM when Hero rotates.
  static const Duration browseBgmDwellDelay = Duration(milliseconds: 450);
  static const String _defaultClipLabel = '片段 · 静音';

  final bool _ownsStage;
  final EvStageController stage;
  final PresetBgmResolver _presetBgmResolver;

  EmbyViewServices? _services;
  StreamSubscription<ImmersionSnapshot>? _immersionSub;
  StreamSubscription<LocalPreferences>? _prefsSub;
  WidgetBuilder? _videoSurfaceBuilder;

  ImmersionSnapshot _snapshot = const ImmersionSnapshot();
  bool _playerActive = false;
  bool _windowActive = true;
  bool _disposed = false;

  String? _hoveredCardId;
  String? _activePreviewItemId;
  bool _videoFromHover = false;
  PreviewRef? _activeVideo;
  PreviewRef? _activeTheme;
  String? _activeThemeLabel;
  bool _activeThemeIsPreset = false;
  bool _detailOwnsTheme = false;

  Object? _browseBgmOwner;
  MediaCard? _browseHeroCard;
  Timer? _browseBgmTimer;

  Timer? _backdropTimer;
  Timer? _videoTimer;
  int _hoverToken = 0;
  int _videoToken = 0;
  int _themeToken = 0;
  int _browseBgmToken = 0;

  ImmersionSnapshot get snapshot => _snapshot;
  bool get isVideoVisible => stage.videoVisible;
  bool get isPlayerActive => _playerActive;
  bool get isWindowActive => _windowActive;
  String? get activePreviewItemId => _activePreviewItemId;
  WidgetBuilder? get videoSurfaceBuilder => _videoSurfaceBuilder;
  String? get activeThemeLabel => _activeThemeLabel;
  bool get activeThemeIsPreset => _activeThemeIsPreset;
  bool get isBrowseBgmPlaying =>
      _browseBgmOwner != null &&
      !_detailOwnsTheme &&
      _activeTheme != null &&
      _snapshot.theme != PreviewState.failed &&
      _snapshot.theme != PreviewState.idle;

  bool get _canRun => !_disposed && !_playerActive && _windowActive;

  void _onStageChanged() {
    if (!_disposed) notifyListeners();
  }

  void _attachServices(EmbyViewServices? services) {
    _services = services;
    final playback = services?.immersion;
    _snapshot = playback?.snapshot ?? const ImmersionSnapshot();
    _videoSurfaceBuilder = playback == null
        ? null
        : (_) => playback.videoSurface(key: ValueKey<Object>(playback));
    _immersionSub = playback?.changes.listen(_onImmersionSnapshot);
    _prefsSub = services?.preferences.changes.listen(_onPreferencesChanged);
  }

  void _onImmersionSnapshot(ImmersionSnapshot next) {
    if (_disposed) return;
    _snapshot = next;
    if (next.video == PreviewState.idle || next.video == PreviewState.failed) {
      _activeVideo = null;
      _videoFromHover = false;
      if (stage.videoVisible) stage.setVideoState(visible: false);
    }
    if (next.theme == PreviewState.idle || next.theme == PreviewState.failed) {
      _activeTheme = null;
      _activeThemeLabel = null;
      _activeThemeIsPreset = false;
    }
    notifyListeners();
  }

  void _onPreferencesChanged(LocalPreferences prefs) {
    if (_disposed) return;
    if (!prefs.backgroundVideo &&
        (_videoTimer != null || _activeVideo != null || stage.videoVisible)) {
      _videoTimer?.cancel();
      _videoTimer = null;
      unawaited(stopVideo());
    }
    if (_detailOwnsTheme && !prefs.themeMusic && _activeTheme != null) {
      unawaited(stopTheme());
    }
    if (!_detailOwnsTheme && _browseBgmOwner != null) {
      _scheduleBrowseBgm(immediate: true);
    }
  }

  /// Switches to a new account binding, stopping previews on the old service
  /// and cancelling all pending timers and in-flight requests.
  Future<void> rebind(EmbyViewServices? services) async {
    if (_disposed || identical(_services, services)) return;
    _cancelHoverTimers();
    _cancelBrowseBgmTimer();
    ++_hoverToken;
    ++_videoToken;
    ++_themeToken;
    ++_browseBgmToken;

    final previous = _services;
    final oldImmersionSub = _immersionSub;
    final oldPrefsSub = _prefsSub;
    _immersionSub = null;
    _prefsSub = null;

    _hoveredCardId = _activePreviewItemId = null;
    _videoFromHover = false;
    _activeVideo = _activeTheme = null;
    _activeThemeLabel = null;
    _activeThemeIsPreset = false;
    _detailOwnsTheme = false;
    _browseBgmOwner = null;
    _browseHeroCard = null;

    stage.setVideoState(visible: false);
    stage.setVeilLifted(false);
    stage.clearPreviewBackdrop();

    _attachServices(services);
    notifyListeners();

    await oldImmersionSub?.cancel();
    await oldPrefsSub?.cancel();
    await _quiet(() => previous?.immersion?.stop());
  }

  /// Starts dwell timers for [card]: 0.4s backdrop swap (notifying hero via
  /// [onBackdropReady] or lifting scroll veil when [scrolledDown]) and
  /// `backgroundVideoDelay` (default 1.7s) muted video fade-in.
  void onCardHoverStart(
    MediaCard card, {
    bool scrolledDown = false,
    bool allowVideo = true,
    VoidCallback? onBackdropReady,
  }) {
    if (_disposed) return;
    _cancelHoverTimers();
    final token = ++_hoverToken;
    if (_videoFromHover && _activePreviewItemId != card.id) {
      unawaited(stopVideo());
    }
    _hoveredCardId = card.id;
    if (!_canRun) return;

    _backdropTimer = Timer(backdropDwellDelay, () {
      _backdropTimer = null;
      if (!_canRun || token != _hoverToken) return;
      _activePreviewItemId = card.id;
      stage.setPreviewBackdrop(card.art.stage);
      if (scrolledDown) {
        stage.setVeilLifted(true);
      } else {
        stage.setVeilLifted(false);
        onBackdropReady?.call();
      }
      notifyListeners();
    });

    final prefs = _services?.preferences.current;
    if (!allowVideo ||
        prefs?.backgroundVideo == false ||
        _services?.data == null ||
        _services?.immersion == null) {
      return;
    }

    _videoTimer = Timer(prefs?.backgroundVideoDelay ?? defaultVideoDwellDelay, () {
      _videoTimer = null;
      if (!_canRun || token != _hoverToken) return;
      if (_services?.preferences.current.backgroundVideo == false) return;
      unawaited(_loadHoverVideo(card, token));
    });
  }

  Future<void> _loadHoverVideo(MediaCard card, int token) async {
    final data = _services?.data;
    if (data == null) return;
    ThemeMedia media;
    try {
      media = await data.themeMedia(card.id);
    } catch (_) {
      return;
    }
    if (!_canRun ||
        token != _hoverToken ||
        _services?.preferences.current.backgroundVideo == false) {
      return;
    }
    final video = media.backgroundVideo;
    if (video == null) return;
    await _showMutedVideoInternal(
      video,
      label: _defaultClipLabel,
      fromHover: true,
      hoverTokenCheck: token,
    );
  }

  /// Ends hover, cancels timers/in-flight fetches, stops hover video, lowers
  /// scroll veil, and restores base backdrop.
  void onCardHoverEnd({String? cardId}) {
    if (_disposed) return;
    if (cardId != null && _hoveredCardId != null && _hoveredCardId != cardId) return;
    _cancelHoverTimers();
    ++_hoverToken;
    _hoveredCardId = null;

    final hadPreview =
        _activePreviewItemId != null || stage.previewBackdrop != null || stage.veilLifted;
    _activePreviewItemId = null;
    if (_videoFromHover) unawaited(stopVideo());
    stage.setVeilLifted(false);
    stage.clearPreviewBackdrop();
    if (hadPreview) notifyListeners();
  }

  /// Plays a single muted video preview on the stage. Passing `null` stops it.
  Future<void> showMutedVideo(PreviewRef? video, {String? label}) =>
      video == null ? stopVideo() : _showMutedVideoInternal(video, label: label, fromHover: false);

  Future<void> _showMutedVideoInternal(
    PreviewRef video, {
    String? label,
    required bool fromHover,
    int? hoverTokenCheck,
  }) async {
    if (!_canRun || _services?.preferences.current.backgroundVideo == false) return;
    final playback = _services?.immersion;
    if (playback == null) return;

    final token = ++_videoToken;
    _activeVideo = video;
    _videoFromHover = fromHover;

    try {
      await playback.showMutedVideo(video);
    } catch (_) {
      if (token == _videoToken && !_disposed) {
        _activeVideo = null;
        _videoFromHover = false;
        stage.setVideoState(visible: false);
        notifyListeners();
      }
      return;
    }

    final staleHover = hoverTokenCheck != null && hoverTokenCheck != _hoverToken;
    if (!_canRun || token != _videoToken || staleHover) {
      if (_activeVideo == null && (staleHover || !_canRun)) {
        await _quiet(() => playback.showMutedVideo(null));
      }
      return;
    }

    if (playback.snapshot.video == PreviewState.failed) {
      _activeVideo = null;
      _videoFromHover = false;
      stage.setVideoState(visible: false);
      notifyListeners();
      return;
    }

    final resolvedLabel = label == null
        ? (video.name.trim().isNotEmpty ? '${video.name.trim()} · 静音' : _defaultClipLabel)
        : (label.isEmpty ? null : label);
    stage.setVideoState(visible: true, label: resolvedLabel);
    notifyListeners();
  }

  Future<void> stopVideo() async {
    ++_videoToken;
    final hadVideo =
        _activeVideo != null || stage.videoVisible || _snapshot.video != PreviewState.idle;
    _activeVideo = null;
    _videoFromHover = false;
    stage.setVideoState(visible: false);
    if (!hadVideo) return;
    await _quiet(() => _services?.immersion?.showMutedVideo(null));
    if (!_disposed) notifyListeners();
  }

  /// Updates Home / Zone page browse BGM ownership and focused Hero item.
  ///
  /// Passing `active: false` releases ownership only when [owner] is still the
  /// active browse page so an outgoing page's `dispose` cannot stop the newly
  /// mounted page's BGM.
  void syncBrowseBgm({
    required Object owner,
    required bool active,
    MediaCard? heroCard,
    bool immediate = false,
  }) {
    if (_disposed) return;
    if (!active) {
      if (!identical(_browseBgmOwner, owner)) return;
      _browseBgmOwner = null;
      _browseHeroCard = null;
      _cancelBrowseBgmTimer();
      ++_browseBgmToken;
      if (!_detailOwnsTheme && _activeTheme != null) {
        unawaited(_stopThemeInternal());
      }
      return;
    }

    final ownerChanged = !identical(_browseBgmOwner, owner);
    final heroChanged = _browseHeroCard?.id != heroCard?.id;
    _browseBgmOwner = owner;
    _browseHeroCard = heroCard;
    if (!ownerChanged && !heroChanged && _activeTheme != null) return;
    _scheduleBrowseBgm(immediate: immediate || ownerChanged || _activeTheme == null);
  }

  void _scheduleBrowseBgm({required bool immediate}) {
    _cancelBrowseBgmTimer();
    final token = ++_browseBgmToken;
    if (!_canRun || _browseBgmOwner == null || _detailOwnsTheme) return;
    final playback = _services?.immersion;
    final prefs = _services?.preferences.current;
    if (playback == null || prefs == null) return;
    if (prefs.browseBgmMode == BrowseBgmMode.off) {
      if (_activeTheme != null) unawaited(_stopThemeInternal());
      return;
    }
    if (immediate || prefs.browseBgmMode == BrowseBgmMode.preset) {
      unawaited(_runBrowseBgm(token));
      return;
    }
    _browseBgmTimer = Timer(browseBgmDwellDelay, () {
      _browseBgmTimer = null;
      if (!_canRun || token != _browseBgmToken || _browseBgmOwner == null || _detailOwnsTheme) {
        return;
      }
      unawaited(_runBrowseBgm(token));
    });
  }

  Future<void> _runBrowseBgm(int token) async {
    final services = _services;
    final playback = services?.immersion;
    final prefs = services?.preferences.current;
    if (!_canRun ||
        token != _browseBgmToken ||
        _browseBgmOwner == null ||
        _detailOwnsTheme ||
        playback == null ||
        prefs == null) {
      return;
    }
    if (prefs.browseBgmMode == BrowseBgmMode.off) {
      if (_activeTheme != null) await _stopThemeInternal();
      return;
    }

    if (prefs.browseBgmMode == BrowseBgmMode.movieTheme) {
      final card = _browseHeroCard;
      final data = services?.data;
      if (card != null && data != null) {
        try {
          final media = await data.themeMedia(card.id);
          if (!_canRun ||
              token != _browseBgmToken ||
              _browseBgmOwner == null ||
              _detailOwnsTheme) {
            return;
          }
          if (media.songs.isNotEmpty) {
            final song = media.songs.first;
            if (_activeTheme?.id == song.id && _snapshot.theme != PreviewState.failed) {
              return;
            }
            await _playManagedTheme(
              song,
              label: card.title,
              isPreset: false,
              isDetail: false,
            );
            return;
          }
        } catch (_) {
          // Fall back to preset BGM below when theme lookup fails.
        }
      }
    }

    if (!_canRun ||
        token != _browseBgmToken ||
        _browseBgmOwner == null ||
        _detailOwnsTheme) {
      return;
    }
    PreviewRef? preset;
    try {
      preset = await _presetBgmResolver(prefs);
    } catch (_) {
      preset = null;
    }
    if (!_canRun ||
        token != _browseBgmToken ||
        _browseBgmOwner == null ||
        _detailOwnsTheme) {
      return;
    }
    if (preset == null) {
      if (_activeTheme != null) await _stopThemeInternal();
      return;
    }
    if (_activeTheme?.id == preset.id && _snapshot.theme != PreviewState.failed) {
      return;
    }
    await _playManagedTheme(
      preset,
      label: preset.name,
      isPreset: true,
      isDetail: false,
    );
  }

  /// Plays a single detail-page theme song. Passing `null` stops the theme.
  Future<void> playTheme(PreviewRef? song) async {
    if (song == null) return stopTheme();
    if (!_canRun || _services?.preferences.current.themeMusic == false) return;
    _cancelBrowseBgmTimer();
    ++_browseBgmToken;
    await _playManagedTheme(
      song,
      label: song.name,
      isPreset: false,
      isDetail: true,
    );
  }

  Future<void> _playManagedTheme(
    PreviewRef song, {
    required String label,
    required bool isPreset,
    required bool isDetail,
  }) async {
    final playback = _services?.immersion;
    if (playback == null || !_canRun) return;
    if (isDetail && _services?.preferences.current.themeMusic == false) return;
    if (!isDetail && _services?.preferences.current.browseBgmMode == BrowseBgmMode.off) {
      return;
    }

    final token = ++_themeToken;
    _detailOwnsTheme = isDetail;
    _activeTheme = song;
    _activeThemeLabel = label.trim().isNotEmpty ? label.trim() : song.name;
    _activeThemeIsPreset = isPreset;
    try {
      await playback.playTheme(song);
    } catch (_) {
      if (token == _themeToken && !_disposed) {
        _activeTheme = null;
        _activeThemeLabel = null;
        _activeThemeIsPreset = false;
        if (isDetail) _detailOwnsTheme = false;
        notifyListeners();
      }
      return;
    }

    if (!_canRun || token != _themeToken) {
      if (_activeTheme == null && !_canRun) {
        await _quiet(() => playback.playTheme(null));
      }
      return;
    }
    notifyListeners();
  }

  Future<void> setThemeMuted(bool muted) async {
    if (_disposed) return;
    await _quiet(() => _services?.immersion?.setThemeMuted(muted));
    if (!_disposed) notifyListeners();
  }

  Future<void> stopTheme() async {
    _detailOwnsTheme = false;
    await _stopThemeInternal();
    if (!_disposed && _browseBgmOwner != null && _canRun) {
      _scheduleBrowseBgm(immediate: true);
    }
  }

  Future<void> _stopThemeInternal() async {
    ++_themeToken;
    final hadTheme = _activeTheme != null || _snapshot.theme != PreviewState.idle;
    _activeTheme = null;
    _activeThemeLabel = null;
    _activeThemeIsPreset = false;
    if (!hadTheme) return;
    await _quiet(() => _services?.immersion?.playTheme(null));
    if (!_disposed) notifyListeners();
  }

  /// Immediately stops all timers, hover previews, muted video, and theme music.
  Future<void> stopAll() async {
    _cancelHoverTimers();
    _cancelBrowseBgmTimer();
    ++_hoverToken;
    ++_videoToken;
    ++_themeToken;
    ++_browseBgmToken;
    _hoveredCardId = _activePreviewItemId = null;
    _videoFromHover = false;
    _activeVideo = _activeTheme = null;
    _activeThemeLabel = null;
    _activeThemeIsPreset = false;
    _detailOwnsTheme = false;

    if (!_disposed) {
      stage.setVideoState(visible: false);
      stage.setVeilLifted(false);
      stage.clearPreviewBackdrop();
    }
    await _quiet(() => _services?.immersion?.stop());
    if (!_disposed) notifyListeners();
  }

  void enterPlayer() {
    if (_disposed) return;
    _playerActive = true;
    unawaited(stopAll());
    notifyListeners();
  }

  void exitPlayer() {
    if (_disposed || !_playerActive) return;
    _playerActive = false;
    if (_browseBgmOwner != null && _canRun) {
      _scheduleBrowseBgm(immediate: true);
    }
    notifyListeners();
  }

  void setWindowActive(bool active) {
    if (_disposed || _windowActive == active) return;
    _windowActive = active;
    if (!active) {
      unawaited(stopAll());
    } else if (_browseBgmOwner != null && _canRun) {
      _scheduleBrowseBgm(immediate: true);
    }
    notifyListeners();
  }

  void _cancelHoverTimers() {
    _backdropTimer?.cancel();
    _backdropTimer = null;
    _videoTimer?.cancel();
    _videoTimer = null;
  }

  void _cancelBrowseBgmTimer() {
    _browseBgmTimer?.cancel();
    _browseBgmTimer = null;
  }

  static Future<void> _quiet(Future<void>? Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelHoverTimers();
    _cancelBrowseBgmTimer();
    ++_hoverToken;
    ++_videoToken;
    ++_themeToken;
    ++_browseBgmToken;
    _browseBgmOwner = null;
    _browseHeroCard = null;
    unawaited(_immersionSub?.cancel());
    unawaited(_prefsSub?.cancel());
    unawaited(_quiet(() => _services?.immersion?.stop()));
    stage.removeListener(_onStageChanged);
    if (_ownsStage) stage.dispose();
    super.dispose();
  }
}
