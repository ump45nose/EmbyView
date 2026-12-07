import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../util/system_ui.dart';
import '../../../contracts/media.dart';
import '../../../contracts/playback.dart';
import '../../../contracts/preferences.dart' show ThemeMode;
import '../../../contracts/services.dart';
import '../../../contracts/subtitles.dart';
import '../../../logic/player/player_flow_logic.dart';
import '../../../logic/player/player_tracks_logic.dart';
import '../../shell/ev_menu_channel.dart';
import '../../shell/ev_player.dart';
import '../../theme/ev_theme.dart';
import 'phone_player_controls.dart';
import 'phone_player_gestures.dart';
import 'phone_player_panels.dart';
import 'phone_player_subtitles.dart';

/// Formats a language code or title into unified Chinese `…语` form for the
/// phone player (e.g. `English` / `en` -> `英语`, `日文` -> `日语`, `Hungarian` -> `匈牙利语`).
String formatChineseSubtitleLanguage(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return '外语';
  final lower = t.toLowerCase();
  const map = <String, String>{
    'en': '英语',
    'eng': '英语',
    'english': '英语',
    '英语': '英语',
    '英文': '英语',
    'ja': '日语',
    'jpn': '日语',
    'japanese': '日语',
    '日语': '日语',
    '日文': '日语',
    'ko': '韩语',
    'kor': '韩语',
    'korean': '韩语',
    '韩语': '韩语',
    '韩文': '韩语',
    'fr': '法语',
    'fra': '法语',
    'french': '法语',
    '法语': '法语',
    '法文': '法语',
    'de': '德语',
    'deu': '德语',
    'german': '德语',
    '德语': '德语',
    '德文': '德语',
    'es': '西班牙语',
    'spa': '西班牙语',
    'spanish': '西班牙语',
    '西班牙语': '西班牙语',
    '西班牙文': '西班牙语',
    'ru': '俄语',
    'rus': '俄语',
    'russian': '俄语',
    '俄语': '俄语',
    '俄文': '俄语',
    'it': '意大利语',
    'ita': '意大利语',
    'italian': '意大利语',
    '意大利语': '意大利语',
    '意大利文': '意大利语',
    'pt': '葡萄牙语',
    'por': '葡萄牙语',
    'portuguese': '葡萄牙语',
    '葡萄牙语': '葡萄牙语',
    '葡萄牙文': '葡萄牙语',
    'hu': '匈牙利语',
    'hun': '匈牙利语',
    'hungarian': '匈牙利语',
    '匈牙利语': '匈牙利语',
    '匈牙利文': '匈牙利语',
    'th': '泰语',
    'tha': '泰语',
    'thai': '泰语',
    '泰语': '泰语',
    '泰文': '泰语',
    'vi': '越南语',
    'vie': '越南语',
    'vietnamese': '越南语',
    '越南语': '越南语',
    '越南文': '越南语',
  };
  final hit = map[lower];
  if (hit != null) return hit;
  if (t.endsWith('文') &&
      t.length >= 2 &&
      t != '中文' &&
      t != '简体中文' &&
      t != '繁体中文') {
    return '${t.substring(0, t.length - 1)}语';
  }
  return t;
}

/// Shortens verbose AI subtitle errors so they stay readable inside a 2-line row.
String formatShortAiError(String raw) {
  final t = raw.trim();
  if (t.contains('密钥') || t.toLowerCase().contains('api key')) {
    return '缺翻译密钥 · 去设置里填';
  }
  if (t.contains('翻译地址') || t.contains('接口地址')) {
    return '缺翻译地址 · 去设置里填';
  }
  return t;
}

/// Platform side-effects bridge for [PhonePlayerPage] (orientation, system bars,
/// wakelock, volume, screen brightness). Injectable for widget tests.
abstract class PhonePlayerPlatformBridge {
  const PhonePlayerPlatformBridge();

  Future<void> enterLandscape();
  Future<void> exitLandscape();
  Future<double> getVolume();
  Future<void> setVolume(double level);
  Future<double> getBrightness();
  Future<void> setBrightness(double level);
  Future<void> resetBrightness();
}

/// Serializes platform enter/exit transitions across overlapping [PhonePlayerPage]
/// instances (e.g. fast back before enter completes, or episode switch where a new
/// page enters before or after the old page disposes).
///
/// Only the first active holder triggers [PhonePlayerPlatformBridge.enterLandscape],
/// and only when the last active holder releases does
/// [PhonePlayerPlatformBridge.exitLandscape] run.
class PhonePlayerPlatformCoordinator {
  static final PhonePlayerPlatformCoordinator shared =
      PhonePlayerPlatformCoordinator();

  final Set<Object> _holders = <Object>{};
  bool _applied = false;
  Future<void> _queue = Future<void>.value();

  /// Completes once all currently queued enter/exit transitions have settled.
  Future<void> get idle => _queue;

  bool get hasHolders => _holders.isNotEmpty;
  bool get isApplied => _applied;

  Future<void> acquire(Object owner, PhonePlayerPlatformBridge bridge) {
    _holders.add(owner);
    final next = _queue.then((_) async {
      if (_holders.isEmpty) return;
      if (!_applied) {
        _applied = true;
        await bridge.enterLandscape();
      }
    });
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> release(Object owner, PhonePlayerPlatformBridge bridge) {
    _holders.remove(owner);
    final next = _queue.then((_) async {
      if (_holders.isNotEmpty) return;
      if (_applied) {
        _applied = false;
        await bridge.exitLandscape();
      }
    });
    _queue = next.catchError((_) {});
    return next;
  }

  @visibleForTesting
  void resetForTest() {
    _holders.clear();
    _applied = false;
    _queue = Future<void>.value();
  }
}

/// Default mobile/desktop implementation using Flutter SystemChrome,
/// `wakelock_plus`, `volume_controller`, and `screen_brightness`.
class DefaultPhonePlayerPlatformBridge extends PhonePlayerPlatformBridge {
  const DefaultPhonePlayerPlatformBridge();

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Object? _activeImmersiveClaim;
  static bool? _savedVolumeShowSystemUI;

  @override
  Future<void> enterLandscape() async {
    final claim = Object();
    _activeImmersiveClaim = claim;
    if (_isMobile) {
      try {
        _savedVolumeShowSystemUI ??= VolumeController.instance.showSystemUI;
        VolumeController.instance.showSystemUI = false;
      } catch (_) {}
    }
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemUi.hold(claim);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      // Re-assert after Android finishes the portrait -> landscape window transition.
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 350), () async {
          if (_activeImmersiveClaim == claim && SystemUi.immersive) {
            try {
              await SystemChrome.setEnabledSystemUIMode(
                SystemUiMode.immersiveSticky,
              );
            } catch (_) {}
          }
        }),
      );
    } catch (_) {}
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  @override
  Future<void> exitLandscape() async {
    final claim = _activeImmersiveClaim;
    _activeImmersiveClaim = null;
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      if (claim != null) {
        SystemUi.release(claim);
      }
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    await resetBrightness();
    if (_isMobile && _savedVolumeShowSystemUI != null) {
      final restored = _savedVolumeShowSystemUI!;
      _savedVolumeShowSystemUI = null;
      try {
        VolumeController.instance.showSystemUI = restored;
      } catch (_) {}
    }
  }

  @override
  Future<double> getVolume() async {
    if (!_isMobile) return 0.5;
    try {
      if (_activeImmersiveClaim != null) {
        VolumeController.instance.showSystemUI = false;
      }
      return (await VolumeController.instance.getVolume()).clamp(0.0, 1.0);
    } catch (_) {
      return 0.5;
    }
  }

  @override
  Future<void> setVolume(double level) async {
    if (!_isMobile) return;
    try {
      if (_activeImmersiveClaim != null) {
        VolumeController.instance.showSystemUI = false;
      }
      await VolumeController.instance.setVolume(level.clamp(0.0, 1.0));
    } catch (_) {}
  }

  @override
  Future<double> getBrightness() async {
    if (!_isMobile) return 0.5;
    try {
      return (await ScreenBrightnessPlatform.instance.application)
          .clamp(0.0, 1.0);
    } catch (_) {
      return 0.5;
    }
  }

  @override
  Future<void> setBrightness(double level) async {
    if (!_isMobile) return;
    try {
      await ScreenBrightnessPlatform.instance
          .setApplicationScreenBrightness(level.clamp(0.0, 1.0));
    } catch (_) {}
  }

  @override
  Future<void> resetBrightness() async {
    if (!_isMobile) return;
    try {
      await ScreenBrightnessPlatform.instance
          .resetApplicationScreenBrightness();
    } catch (_) {}
  }
}

enum _PhonePanelKind { none, subtitles, audio, more, speed }

/// Phone landscape video player page.
/// Owns [PlayerTracksLogic] and [PlayerFlowLogic] for the given [PlaybackSession].
class PhonePlayerPage extends StatefulWidget {
  const PhonePlayerPage({
    super.key,
    required this.session,
    required this.services,
    this.art,
    this.platformBridge = const DefaultPhonePlayerPlatformBridge(),
    this.platformCoordinator,
    this.controlsAutoHideDelay = const Duration(seconds: 3),
    this.initialControlsVisible = true,
    this.tracksLogic,
    this.flowLogic,
  });

  final PlaybackSession session;
  final EmbyViewServices services;
  final CardArtwork? art;
  final PhonePlayerPlatformBridge platformBridge;
  final PhonePlayerPlatformCoordinator? platformCoordinator;
  final Duration controlsAutoHideDelay;
  final bool initialControlsVisible;
  final PlayerTracksLogic? tracksLogic;
  final PlayerFlowLogic? flowLogic;

  @override
  State<PhonePlayerPage> createState() => _PhonePlayerPageState();
}

class _PhonePlayerPageState extends State<PhonePlayerPage> {
  late final PlayerTracksLogic _tracks;
  late final PlayerFlowLogic _flow;
  late final bool _ownsTracks;
  late final bool _ownsFlow;
  late final PhonePlayerPlatformCoordinator _platformCoordinator;
  final Object _platformToken = Object();
  StreamSubscription<PlaybackSnapshot>? _snapSub;
  Object? _menuToken;

  late PlaybackSnapshot _snap;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _lockHintVisible = false;
  bool _hasFirstFrame = false;
  bool _captureActive = false;
  bool _customTextSubtitleActive = false;
  String? _lastCapturedSubtitleId;
  int _lastGeneration = -1;
  String? _lastItemId;

  _PhonePanelKind _panel = _PhonePanelKind.none;
  PhonePlayerGestureHudState _gestureHud = const PhonePlayerGestureHudState();

  // Scrubbing state
  bool _scrubbing = false;
  int _scrubSerial = 0;
  int? _activeScrubSerial;
  int? _gestureScrubSerial;
  int? _barScrubSerial;
  Duration _scrubOrigin = Duration.zero;
  Duration _scrubTarget = Duration.zero;
  ImageProvider<Object>? _scrubThumb;
  int _thumbRequestSerial = 0;
  DateTime _lastThumbFetch = DateTime.fromMillisecondsSinceEpoch(0);

  static String _snapshotItemId(PlaybackSnapshot s) =>
      s.item?.id ?? s.target.itemId;

  // Volume & brightness cached levels
  double _volume = 0.5;
  double _brightness = 0.5;

  // Timers
  Timer? _autoHideTimer;
  Timer? _lockHintTimer;
  Timer? _toastTimer;
  String? _toastMessage;

  // Credits countdown state
  Timer? _creditsTimer;
  int? _activeCreditsRun;
  Duration _creditsElapsed = Duration.zero;

  static const Set<String> _kTextSubtitleFormats = {
    'srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt', 'mov_text', 'tx3g',
    'ttml', 'smi', 'sami',
  };

  @override
  void initState() {
    super.initState();
    _snap = widget.session.snapshot;
    _lastGeneration = _snap.generation;
    _lastItemId = _snapshotItemId(_snap);
    _hasFirstFrame = _isFrameReady(_snap);
    _controlsVisible = widget.initialControlsVisible;

    _ownsTracks = widget.tracksLogic == null;
    _ownsFlow = widget.flowLogic == null;
    _tracks = widget.tracksLogic ??
        PlayerTracksLogic(services: widget.services, session: widget.session);
    _flow = widget.flowLogic ??
        PlayerFlowLogic(services: widget.services, session: widget.session);

    _tracks.addListener(_onTracksChanged);
    _flow.addListener(_onFlowChanged);
    _snapSub = widget.session.changes.listen(_onSnapshot);

    _platformCoordinator =
        widget.platformCoordinator ?? PhonePlayerPlatformCoordinator.shared;
    unawaited(
      _platformCoordinator.acquire(_platformToken, widget.platformBridge),
    );
    unawaited(_loadInitialLevels());

    _menuToken = EvMenuChannel.instance.registerHandler((action, _) {
      if (action != EvMenuAction.back) return false;
      return _handleBack();
    });

    _syncSubtitleCapture();
    _syncCreditsTimer();
    _scheduleAutoHideIfNeeded();
  }

  Future<void> _loadInitialLevels() async {
    final vol = await widget.platformBridge.getVolume();
    final bri = await widget.platformBridge.getBrightness();
    if (!mounted) return;
    _volume = vol;
    _brightness = bri;
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _lockHintTimer?.cancel();
    _toastTimer?.cancel();
    _creditsTimer?.cancel();
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    unawaited(_snapSub?.cancel());
    _tracks.removeListener(_onTracksChanged);
    _flow.removeListener(_onFlowChanged);
    if (_ownsTracks) _tracks.dispose();
    if (_ownsFlow) _flow.dispose();
    unawaited(
      _platformCoordinator.release(_platformToken, widget.platformBridge),
    );
    super.dispose();
  }

  static bool _isFrameReady(PlaybackSnapshot s) =>
      s.firstFrameLatency != null ||
      s.phase == PlaybackPhase.playing ||
      s.phase == PlaybackPhase.paused ||
      s.phase == PlaybackPhase.ended;

  void _onSnapshot(PlaybackSnapshot next) {
    if (!mounted) return;
    final prevPhase = _snap.phase;
    final genChanged = next.generation != _lastGeneration;
    final nextItemId = _snapshotItemId(next);
    final itemChanged = _lastItemId != null && nextItemId != _lastItemId;
    final becameReady = !_hasFirstFrame && _isFrameReady(next);
    setState(() {
      _snap = next;
      _lastItemId = nextItemId;
      if (genChanged) {
        _lastGeneration = next.generation;
        _hasFirstFrame = _isFrameReady(next);
      } else if (becameReady) {
        _hasFirstFrame = true;
      }
      if (genChanged || itemChanged || next.phase == PlaybackPhase.failed) {
        _cancelScrub(notify: false);
      }
    });
    _syncSubtitleCapture(forceReassert: becameReady || genChanged);
    if (prevPhase != next.phase || becameReady || genChanged) {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _onTracksChanged() {
    if (!mounted) return;
    setState(() {});
    _syncSubtitleCapture();
  }

  void _onFlowChanged() {
    if (!mounted) return;
    final replacement = _flow.takeReplacementTarget();
    if (replacement != null) {
      final replaced =
          EvPlayer.replaceActiveTarget(context, widget.session, replacement);
      if (!replaced) {
        Navigator.maybeOf(context)?.pop<PlayTarget>(replacement);
      }
      return;
    }
    _syncCreditsTimer();
    setState(() {});
  }

  static bool _isBitmapSubtitleFormat(String? format) {
    final f = format?.trim().toLowerCase() ?? '';
    if (f.isEmpty) return false;
    return f == 'pgs' ||
        f == 'hdmv_pgs' ||
        f == 'hdmv_pgs_subtitle' ||
        f == 'pgssub' ||
        f == 'dvdsub' ||
        f == 'dvd_subtitle' ||
        f == 'vobsub' ||
        f == 'dvbsub' ||
        f == 'dvb_subtitle' ||
        f.contains('pgs') ||
        f.contains('dvdsub') ||
        f.contains('vobsub') ||
        f.contains('dvbsub');
  }

  static bool _isSelectedTextSubtitle(
    PlaybackSnapshot snap,
    SubtitleSnapshot? sub,
  ) {
    final hasSec = (snap.secondarySubtitleId?.isNotEmpty ?? false) ||
        (sub != null &&
            sub.generation == snap.generation &&
            sub.secondaryCues != null);
    if (hasSec) return true;
    final selId = snap.selectedSubtitleId;
    if (selId == null || selId.isEmpty) return false;
    final tr = snap.subtitleTracks.where((t) => t.id == selId).firstOrNull;
    final fmt = tr?.format?.trim().toLowerCase() ?? '';
    if (_isBitmapSubtitleFormat(fmt)) return false;
    if (sub != null &&
        sub.generation == snap.generation &&
        sub.cues != null &&
        (sub.selectedTrackId == null || sub.selectedTrackId == selId)) {
      return true;
    }
    if (snap.liveNativeSubtitle?.isBitmap == false) return true;
    return _kTextSubtitleFormats.contains(fmt) ||
        fmt.contains('subrip') ||
        fmt.contains('srt') ||
        fmt.contains('vtt') ||
        fmt.contains('ssa') ||
        fmt.contains('ass') ||
        fmt.contains('ttml') ||
        fmt.startsWith('text/');
  }

  void _syncSubtitleCapture({bool forceReassert = false}) {
    final sub = _tracks.state.subtitleSnapshot;
    _customTextSubtitleActive = _isSelectedTextSubtitle(_snap, sub);
    final trackChanged = _snap.selectedSubtitleId != _lastCapturedSubtitleId;
    if (_customTextSubtitleActive == _captureActive &&
        !forceReassert &&
        !trackChanged) {
      return;
    }
    final shouldReassert =
        _customTextSubtitleActive && _captureActive && (forceReassert || trackChanged);
    _captureActive = _customTextSubtitleActive;
    _lastCapturedSubtitleId = _snap.selectedSubtitleId;
    if (shouldReassert) {
      unawaited(() async {
        try {
          await widget.session
              .setLearningCapture(enabled: false, hideNative: false);
        } catch (_) {}
        if (!mounted || !_captureActive) return;
        try {
          await widget.session
              .setLearningCapture(enabled: true, hideNative: true);
        } catch (_) {}
      }());
    } else {
      unawaited(
        widget.session
            .setLearningCapture(enabled: _captureActive, hideNative: _captureActive)
            .catchError((_) {}),
      );
    }
  }

  void _syncCreditsTimer() {
    final st = _flow.state;
    if (!st.creditsActive || st.creditsHandled) {
      _creditsTimer?.cancel();
      _creditsTimer = null;
      _activeCreditsRun = null;
      _creditsElapsed = Duration.zero;
      return;
    }
    if (_activeCreditsRun == st.creditsRun && _creditsTimer != null) return;
    _creditsTimer?.cancel();
    final run = st.creditsRun;
    _activeCreditsRun = run;
    _creditsElapsed = Duration.zero;
    const step = Duration(milliseconds: 100);
    final triggerAt =
        PlayerFlowLogic.creditsCountdown + PlayerFlowLogic.creditsZeroGrace;
    _creditsTimer = Timer.periodic(step, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_flow.state.creditsRun != run ||
          !_flow.state.creditsActive ||
          _flow.state.creditsHandled) {
        timer.cancel();
        return;
      }
      _creditsElapsed += step;
      if (_creditsElapsed >= triggerAt) {
        timer.cancel();
        _creditsTimer = null;
        unawaited(_flow.creditsElapsed(run, _creditsElapsed));
      }
      setState(() {});
    });
  }

  void _scheduleAutoHideIfNeeded() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (!_controlsVisible ||
        _locked ||
        _scrubbing ||
        _panel != _PhonePanelKind.none ||
        _snap.phase != PlaybackPhase.playing) {
      return;
    }
    _autoHideTimer = Timer(widget.controlsAutoHideDelay, () {
      if (!mounted) return;
      if (_panel == _PhonePanelKind.none &&
          !_scrubbing &&
          _snap.phase == PlaybackPhase.playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _touchControls() {
    if (_locked) return;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleAutoHideIfNeeded();
  }

  void _handleScreenTap() {
    if (_scrubbing) return;
    if (_panel != _PhonePanelKind.none) {
      setState(() => _panel = _PhonePanelKind.none);
      _scheduleAutoHideIfNeeded();
      return;
    }
    if (_locked) {
      setState(() => _lockHintVisible = !_lockHintVisible);
      _lockHintTimer?.cancel();
      if (_lockHintVisible) {
        _lockHintTimer = Timer(const Duration(milliseconds: 2500), () {
          if (mounted) setState(() => _lockHintVisible = false);
        });
      }
      return;
    }
    setState(() => _controlsVisible = !_controlsVisible);
    _scheduleAutoHideIfNeeded();
  }

  void _toggleLock(bool lock) {
    _lockHintTimer?.cancel();
    if (lock) {
      _cancelScrub(notify: false);
    }
    setState(() {
      _locked = lock;
      _panel = _PhonePanelKind.none;
      _controlsVisible = !lock;
      _lockHintVisible = lock;
    });
    if (lock) {
      _autoHideTimer?.cancel();
      _lockHintTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _lockHintVisible = false);
      });
    } else {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _openPanel(_PhonePanelKind kind) {
    _autoHideTimer?.cancel();
    final nextPanel = _panel == kind ? _PhonePanelKind.none : kind;
    if (nextPanel != _PhonePanelKind.none) {
      _cancelScrub(notify: false);
    }
    setState(() {
      _panel = nextPanel;
      if (_panel != _PhonePanelKind.none) _controlsVisible = false;
    });
    if (_panel == _PhonePanelKind.none) {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toastMessage = null);
    });
  }

  void _exitPlayer() {
    Navigator.maybeOf(context)?.pop();
  }

  bool _handleBack() {
    if (_panel != _PhonePanelKind.none) {
      setState(() => _panel = _PhonePanelKind.none);
      _scheduleAutoHideIfNeeded();
      return true;
    }
    if (_locked) {
      setState(() => _lockHintVisible = true);
      _lockHintTimer?.cancel();
      _lockHintTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _lockHintVisible = false);
      });
      return true;
    }
    _exitPlayer();
    return true;
  }

  void _handleTapSeek(Duration pos) {
    _touchControls();
    unawaited(widget.session.seek(pos));
  }

  int _beginScrub(Duration pos) {
    final serial = ++_scrubSerial;
    _activeScrubSerial = serial;
    _autoHideTimer?.cancel();
    setState(() {
      _scrubbing = true;
      _scrubOrigin = _snap.position;
      _scrubTarget = pos;
      _gestureHud = const PhonePlayerGestureHudState();
    });
    _requestThumbnail(pos, force: true);
    return serial;
  }

  void _updateScrub(Duration pos, int? serial) {
    if (!_scrubbing || serial == null || serial != _activeScrubSerial) return;
    setState(() => _scrubTarget = pos);
    _requestThumbnail(pos);
  }

  void _endScrub(Duration pos, int? serial) {
    if (!_scrubbing || serial == null || serial != _activeScrubSerial) return;
    _activeScrubSerial = null;
    setState(() {
      _scrubbing = false;
      _scrubOrigin = Duration.zero;
      _scrubTarget = Duration.zero;
      _scrubThumb = null;
    });
    unawaited(widget.session.seek(pos));
    _scheduleAutoHideIfNeeded();
  }

  /// Cancels any active scrub without seeking and invalidates stale gesture
  /// callbacks via the scrub serial token.
  void _cancelScrub({bool notify = true}) {
    if (!_scrubbing && _activeScrubSerial == null) return;
    _scrubSerial++;
    _activeScrubSerial = null;
    _barScrubSerial = null;
    _gestureScrubSerial = null;
    _thumbRequestSerial++;
    void clear() {
      _scrubbing = false;
      _scrubOrigin = Duration.zero;
      _scrubTarget = Duration.zero;
      _scrubThumb = null;
    }
    if (notify && mounted) {
      setState(clear);
    } else {
      clear();
    }
  }

  void _requestThumbnail(Duration pos, {bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastThumbFetch).inMilliseconds < 120) return;
    _lastThumbFetch = now;
    final serial = ++_thumbRequestSerial;
    unawaited(
      widget.session.thumbnailAt(pos).then((frame) {
        if (!mounted || !_scrubbing || serial != _thumbRequestSerial) return;
        if (frame != null) {
          setState(() => _scrubThumb = frame.image.image);
        }
      }).catchError((_) {}),
    );
  }

  String _titleText() {
    final item = _snap.item;
    if (item == null) return '正在播放';
    if (item.kind == MediaKind.episode &&
        item.seriesName != null &&
        item.seriesName!.isNotEmpty) {
      return item.seriesName!;
    }
    return item.title.isNotEmpty ? item.title : '正在播放';
  }

  String? _subtitleText() {
    final item = _snap.item;
    if (item == null) return null;
    if (item.kind == MediaKind.episode) {
      final parts = <String>[];
      if (item.seasonNumber != null && item.episodeNumber != null) {
        parts.add('第 ${item.seasonNumber} 季第 ${item.episodeNumber} 集');
      } else if (item.episodeNumber != null) {
        parts.add('第 ${item.episodeNumber} 集');
      }
      if (item.title.isNotEmpty) parts.add(item.title);
      return parts.isEmpty ? null : parts.join(' · ');
    }
    return item.year != null ? '${item.year}' : null;
  }

  int? _bufferPercent() {
    final dur = _snap.duration;
    if (dur == null || dur.inMilliseconds <= 0) return null;
    if (!_hasFirstFrame) {
      final frac = (_snap.bufferedUntil.inMilliseconds /
              math.min(dur.inMilliseconds, 15000))
          .clamp(0.0, 0.99);
      return (frac * 100).round();
    }
    final ahead = _snap.bufferedUntil - _snap.position;
    if (ahead <= Duration.zero) return 0;
    return ((ahead.inMilliseconds / 5000).clamp(0.0, 0.99) * 100).round();
  }

  String _subtitleSourceMeta(PlayerTrackRow row) {
    final track = row.track;
    final fmt = (track.format ?? '').trim().toUpperCase();
    final sourceText = switch (track.source) {
      PlaybackTrackSource.nas =>
        fmt.isNotEmpty ? 'NAS · 同目录 ${fmt.toLowerCase()}' : 'NAS · 同目录',
      PlaybackTrackSource.embedded => fmt.isNotEmpty ? '内嵌 · $fmt' : '内嵌',
      PlaybackTrackSource.embyExternal =>
        fmt.isNotEmpty ? 'Emby · 外挂 $fmt' : 'Emby · 外挂',
      PlaybackTrackSource.online => fmt.isNotEmpty ? '在线 · $fmt' : '在线字幕',
      PlaybackTrackSource.ai => 'AI 生成',
    };
    final save = row.subtitleState?.save;
    if (save == SubtitleSaveState.saving) return '$sourceText · 正在保存到 NAS';
    if (save == SubtitleSaveState.failed) {
      return row.subtitleState?.failure?.reason ?? '$sourceText · 保存失败';
    }
    return sourceText;
  }

  String _audioMeta(PlayerTrackRow row) {
    final t = row.track;
    final parts = <String>[
      if (t.format != null && t.format!.isNotEmpty) t.format!.toUpperCase(),
      if (t.layout != null && t.layout!.isNotEmpty) t.layout!,
      if (row.role != null && row.role!.isNotEmpty) row.role!,
    ];
    return parts.join(' · ');
  }

  PhoneAiSubtitleRowData? _buildAiRowData(PlayerTracksState st) {
    if (!st.hasSubtitlePanel) return null;
    final ai = st.ai;
    final hasTranslation = st.translationTracks.isNotEmpty;
    if (!hasTranslation && !st.supportsLocalAsr && ai == null) return null;

    final startOp = st.operation(TrackAction.startAi);
    final transOp = st.operation(TrackAction.translate);
    final cancelOp = st.operation(TrackAction.cancelAi);

    if (st.aiActive) {
      final cov = ai?.coverageEnd;
      final progress = switch (ai?.state) {
        AiRunState.preparing => '正在准备 AI 字幕…',
        AiRunState.catchingUp => '正在追赶当前播放位置…',
        AiRunState.generating =>
          cov != null ? '正在生成 · 已覆盖 ${formatPlayerTime(cov)}' : '正在生成 AI 字幕…',
        _ => '正在处理…',
      };
      return PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: progress,
        actionLabel: cancelOp.pending ? '取消中' : '取消',
        active: true,
      );
    }
    if (transOp.pending) {
      return const PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: '正在翻译外语字幕…',
        active: true,
      );
    }
    if (startOp.pending) {
      return const PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: '正在启动 AI 字幕…',
        active: true,
      );
    }
    if (transOp.error != null) {
      return PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: formatShortAiError(transOp.error!),
        actionLabel: '重试',
        failed: true,
      );
    }
    if (startOp.error != null) {
      return PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: formatShortAiError(startOp.error!),
        actionLabel: '重试',
        failed: true,
      );
    }
    if (ai?.state == AiRunState.failed) {
      return PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: formatShortAiError(ai?.failure?.reason ?? 'AI 字幕生成失败'),
        actionLabel: '重试',
        failed: true,
      );
    }
    if (hasTranslation) {
      final targetTrack = st.translationTracks
              .where((t) => t.id == st.translateTargetId)
              .firstOrNull ??
          st.translationTracks.first;
      final srcLang = formatChineseSubtitleLanguage(
        trackLanguage(targetTrack.language, targetTrack.name).title,
      );
      return PhoneAiSubtitleRowData(
        title: 'AI 中文',
        subtitle: '由$srcLang翻译',
        actionLabel: '翻译',
      );
    }
    return PhoneAiSubtitleRowData(
      title: 'AI 中文',
      subtitle: '由${st.sourceAudioLanguage}听写生成',
      actionLabel: '生成',
    );
  }

  void _handleAiRowTap() {
    final st = _tracks.state;
    if (st.aiActive) {
      unawaited(_tracks.cancelAi());
      return;
    }
    if (st.translationTracks.isNotEmpty) {
      unawaited(_tracks.translate());
    } else if (st.supportsLocalAsr) {
      unawaited(_tracks.startAi());
    } else {
      unawaited(_tracks.translate());
    }
  }

  String _overlayLabel(PlayerTracksState st) {
    final secId = st.secondarySubtitleId;
    if (secId != null) {
      final hit =
          st.subtitleRows.where((r) => r.track.id == secId).firstOrNull;
      if (hit != null) {
        return '叠加 ${formatChineseSubtitleLanguage(hit.title.baseTitle)}';
      }
    }
    final cand = _pickSecondaryCandidate(st);
    if (cand != null) {
      return '叠加 ${formatChineseSubtitleLanguage(cand.title.baseTitle)}';
    }
    return '叠加 ${formatChineseSubtitleLanguage(st.sourceAudioLanguage)}';
  }

  PlayerTrackRow? _pickSecondaryCandidate(PlayerTracksState st) {
    final candidates = [
      for (final r in st.subtitleRows)
        if (r.canSelectSecondary && r.track.id != st.selectedSubtitleId) r,
      for (final r in st.secondaryMenuRows)
        if (r.track.id != st.selectedSubtitleId) r,
    ];
    if (candidates.isEmpty) return null;
    // Prefer non-forced English, then any non-forced track, then fallback.
    final nonForced = candidates.where((r) => !r.track.isForced).toList();
    final pool = nonForced.isNotEmpty ? nonForced : candidates;
    final en = pool.where((r) {
      final code = trackLanguage(r.track.language, r.track.name).code;
      return code == 'en';
    }).firstOrNull;
    return en ?? pool.first;
  }

  void _handleToggleOverlay(bool enable) {
    if (!enable) {
      unawaited(_tracks.selectSecondarySubtitle(null));
      return;
    }
    final cand = _pickSecondaryCandidate(_tracks.state);
    if (cand != null) {
      unawaited(_tracks.selectSecondarySubtitle(cand.track.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracksState = _tracks.state;
    final flowState = _flow.state;
    final duration = _snap.duration ?? Duration.zero;
    final title = _titleText();
    final subtitle = _subtitleText();
    final backdrop = resolveBackdropProvider(widget.art ?? _snap.item?.art);
    final isFailed = _snap.phase == PlaybackPhase.failed;
    final isBuffering = _snap.phase == PlaybackPhase.preparing ||
        _snap.phase == PlaybackPhase.opening ||
        _snap.phase == PlaybackPhase.buffering;
    final panelOpen = _panel != _PhonePanelKind.none;

    final showSkipIntro = flowState.showSkipIntro(
      openingDone: _hasFirstFrame,
      blocked: _locked || panelOpen || _scrubbing || isFailed,
    );
    final showCreditsNext = flowState.creditsActive &&
        !flowState.creditsHandled &&
        !_locked &&
        !panelOpen &&
        !_scrubbing &&
        !isFailed;
    final creditsSecondsLeft =
        (PlayerFlowLogic.creditsCountdown.inSeconds - _creditsElapsed.inSeconds)
            .clamp(0, PlayerFlowLogic.creditsCountdown.inSeconds);
    final creditsProgress = (_creditsElapsed.inMilliseconds /
            PlayerFlowLogic.creditsCountdown.inMilliseconds)
        .clamp(0.0, 1.0);

    final subTexts = PhonePlayerSubtitleLayer.resolveTexts(
      playback: _snap,
      subtitleSnapshot: tracksState.subtitleSnapshot,
      customTextActive: _customTextSubtitleActive,
    );

    final detail = flowState.detail;
    final versions = detail?.versions ?? const <MediaVersion>[];
    final resolvedVersionId = detail != null
        ? (_flow.resolveVersion(detail)?.id ??
            flowState.rememberedVersionId ??
            _snap.mediaSourceId)
        : (flowState.rememberedVersionId ?? _snap.mediaSourceId);

    return PopScope(
      canPop: _panel == _PhonePanelKind.none && !_locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: EvThemeScope(
        themeMode: ThemeMode.cinema,
        child: ColoredBox(
          key: const Key('phone_player_page'),
          color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Video surface
              Positioned.fill(
                child: widget.session.videoSurface(
                  key: const Key('phone_player_video_surface'),
                ),
              ),

              // 2. Subtitle text layer (when not failed/scrubbing)
              if (!isFailed && !_scrubbing && _hasFirstFrame)
                PhonePlayerSubtitleLayer(
                  primaryText: subTexts.primary,
                  secondaryText: subTexts.secondary,
                  panelOpen: panelOpen,
                  controlsVisible: _controlsVisible,
                ),

              // 3. Touch gesture layer (always beneath controls & panels)
              if (!isFailed)
                Positioned.fill(
                  key: const Key('phone_player_gesture_slot'),
                  child: PhonePlayerGestureLayer(
                    locked: _locked,
                    scrubbing: _scrubbing,
                    currentPosition: _snap.position,
                    duration: duration,
                    currentVolume: _volume,
                    currentBrightness: _brightness,
                    onTap: _handleScreenTap,
                    onSeekBy: (delta) => unawaited(widget.session.seekBy(delta)),
                    onScrubStart: (pos) => _gestureScrubSerial = _beginScrub(pos),
                    onScrubUpdate: (pos) =>
                        _updateScrub(pos, _gestureScrubSerial),
                    onScrubEnd: (pos) {
                      final id = _gestureScrubSerial;
                      _gestureScrubSerial = null;
                      _endScrub(pos, id);
                    },
                    onScrubCancel: _cancelScrub,
                    onVolumeChanged: (v) {
                      _volume = v;
                      unawaited(widget.platformBridge.setVolume(v));
                    },
                    onBrightnessChanged: (b) {
                      _brightness = b;
                      unawaited(widget.platformBridge.setBrightness(b));
                    },
                    onHudChanged: (hud) => setState(() => _gestureHud = hud),
                  ),
                ),

              // 4. Gesture HUD (double-tap arc, volume/brightness bar)
              if (!isFailed && !_scrubbing)
                Positioned.fill(
                  child: PhonePlayerGestureHud(state: _gestureHud),
                ),

              // 5. Buffering / loading overlay
              if (isBuffering && !isFailed && !_scrubbing)
                Positioned.fill(
                  child: PhonePlayerLoadingOverlay(
                    title: title,
                    subtitle: subtitle,
                    bufferPercent: _bufferPercent(),
                    backdrop: backdrop,
                    showBackdrop: !_hasFirstFrame,
                    onBack: _exitPlayer,
                  ),
                ),

              // 6. Controls overlay (kept mounted during scrubbing—even if buffering starts—
              // so progress-bar drag never cancels and always settles cleanly on pointer up)
              if (_controlsVisible &&
                  !_locked &&
                  !panelOpen &&
                  !isFailed &&
                  (!isBuffering || _scrubbing) &&
                  _hasFirstFrame)
                Positioned.fill(
                  key: const Key('phone_player_controls_slot'),
                  child: IgnorePointer(
                    ignoring: _scrubbing,
                    child: Opacity(
                      opacity: _scrubbing ? 0.0 : 1.0,
                      child: PhonePlayerControlsOverlay(
                        title: title,
                        subtitle: subtitle,
                        isPlaying: _snap.phase == PlaybackPhase.playing,
                        position: _snap.position,
                        duration: duration,
                        bufferedUntil: _snap.bufferedUntil,
                        playbackSpeed: _snap.playbackSpeed,
                        introRange: _snap.introRange,
                        showSkipIntro: showSkipIntro,
                        showCreditsNext: showCreditsNext,
                        creditsSecondsLeft: creditsSecondsLeft,
                        creditsProgress: creditsProgress,
                        onBack: _exitPlayer,
                        onSubtitles: () => _openPanel(_PhonePanelKind.subtitles),
                        onAudio: () => _openPanel(_PhonePanelKind.audio),
                        onPip: () {
                          _touchControls();
                          _showToast('画中画将在下一步接入');
                        },
                        onLock: () => _toggleLock(true),
                        onMore: () => _openPanel(_PhonePanelKind.more),
                        onTogglePlayPause: () {
                          _touchControls();
                          if (_snap.phase == PlaybackPhase.playing) {
                            unawaited(widget.session.pause());
                          } else {
                            unawaited(widget.session.resume());
                          }
                        },
                        onSeekBack10: () {
                          _touchControls();
                          unawaited(
                            widget.session.seekBy(const Duration(seconds: -10)),
                          );
                        },
                        onSeekForward10: () {
                          _touchControls();
                          unawaited(
                            widget.session.seekBy(const Duration(seconds: 10)),
                          );
                        },
                        onSpeedTap: () => _openPanel(_PhonePanelKind.speed),
                        onSkipIntro: () => unawaited(_flow.skipIntro()),
                        onPlayNext: () => unawaited(
                          _flow.playNext(creditsRun: flowState.creditsRun),
                        ),
                        onDismissCredits: () => unawaited(
                          _flow.dismissCreditsPrompt(
                            creditsRun: flowState.creditsRun,
                          ),
                        ),
                        onTapSeek: _handleTapSeek,
                        onScrubStart: (pos) => _barScrubSerial = _beginScrub(pos),
                        onScrubUpdate: (pos) =>
                            _updateScrub(pos, _barScrubSerial),
                        onScrubEnd: (pos) {
                          final id = _barScrubSerial;
                          _barScrubSerial = null;
                          _endScrub(pos, id);
                        },
                      ),
                    ),
                  ),
                ),

              // 7. Floating skip-intro / next-episode pill when controls are hidden
              if (!_controlsVisible && !isFailed && !isBuffering)
                PhonePlayerFloatingPrompt(
                  showSkipIntro: showSkipIntro,
                  showCreditsNext: showCreditsNext,
                  creditsSecondsLeft: creditsSecondsLeft,
                  creditsProgress: creditsProgress,
                  onSkipIntro: () => unawaited(_flow.skipIntro()),
                  onPlayNext: () => unawaited(
                    _flow.playNext(creditsRun: flowState.creditsRun),
                  ),
                  onDismissCredits: () => unawaited(
                    _flow.dismissCreditsPrompt(
                      creditsRun: flowState.creditsRun,
                    ),
                  ),
                ),

              // 8. Scrubbing overlay (U3-seek)
              if (_scrubbing && !isFailed)
                Positioned.fill(
                  child: PhonePlayerSeekOverlay(
                    title: title,
                    subtitle: subtitle,
                    targetPosition: _scrubTarget,
                    delta: _scrubTarget - _scrubOrigin,
                    duration: duration,
                    bufferedUntil: _snap.bufferedUntil,
                    introRange: _snap.introRange,
                    thumbnail: _scrubThumb,
                    onBack: _exitPlayer,
                  ),
                ),

              // 9. Lock-screen unlock button
              if (_locked && !isFailed)
                PhonePlayerLockOverlay(
                  visible: _lockHintVisible,
                  onUnlock: () => _toggleLock(false),
                ),

              // 10. Right-side panels (Tracks / More / Speed)
              if (panelOpen && !isFailed) ...[
                // Dim & tap-to-dismiss scrim
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {
                      setState(() => _panel = _PhonePanelKind.none);
                      _scheduleAutoHideIfNeeded();
                    },
                    child: const ColoredBox(
                      color: Color.fromRGBO(0, 0, 0, 0.35),
                    ),
                  ),
                ),
                if (_panel == _PhonePanelKind.subtitles ||
                    _panel == _PhonePanelKind.audio)
                  PhonePlayerTracksPanel(
                    initialTab: _panel == _PhonePanelKind.audio
                        ? PhoneTracksTab.audio
                        : PhoneTracksTab.subtitles,
                    subtitlesOff: tracksState.subtitlesOff,
                    subtitleRows: [
                      for (final row in tracksState.subtitleRows)
                        PhoneTrackRowData(
                          id: row.track.id,
                          title: row.title.semanticLabel,
                          meta: _subtitleSourceMeta(row),
                          selected: row.selected,
                          isAi: row.track.source == PlaybackTrackSource.ai,
                          saveFailed:
                              row.subtitleState?.save == SubtitleSaveState.failed,
                        ),
                    ],
                    audioRows: [
                      for (final row in tracksState.audioRows)
                        PhoneTrackRowData(
                          id: row.track.id,
                          title: row.title.semanticLabel,
                          meta: _audioMeta(row),
                          selected: row.selected,
                        ),
                    ],
                    aiRow: _buildAiRowData(tracksState),
                    showOverlayToggle: tracksState.canOverlay ||
                        !tracksState.secondaryOff,
                    overlayEnabled: !tracksState.secondaryOff,
                    overlayLabel: _overlayLabel(tracksState),
                    showSearchEntry: tracksState.hasSubtitlePanel,
                    defaultSearchQuery: tracksState.defaultQuery,
                    searchPending:
                        tracksState.operation(TrackAction.search).pending,
                    searchError:
                        tracksState.operation(TrackAction.search).error,
                    searchGroups: tracksState.searchGroups,
                    useCandidatePending:
                        tracksState.operation(TrackAction.useCandidate).pending,
                    useCandidateError:
                        tracksState.operation(TrackAction.useCandidate).error,
                    noticeMessage: tracksState.subtitleSelectionNotice?.message,
                    onSelectSubtitle: (id) =>
                        unawaited(_tracks.selectSubtitle(id)),
                    onSelectAudio: (id) => unawaited(_tracks.selectAudio(id)),
                    onToggleOverlay: _handleToggleOverlay,
                    onAiTap: _handleAiRowTap,
                    onRetrySave: (id) => unawaited(_tracks.retrySave(id)),
                    onSearch: (q) => unawaited(_tracks.search(q)),
                    onUseCandidate: (c) => unawaited(_tracks.useCandidate(c)),
                  )
                else
                  PhonePlayerMorePanel(
                    initialSection: _panel == _PhonePanelKind.speed
                        ? PhoneMoreSection.speed
                        : PhoneMoreSection.menu,
                    currentItemId: flowState.itemId,
                    playbackSpeed: _snap.playbackSpeed,
                    hasEpisodes: flowState.hasEpisodes,
                    seasons: flowState.seasons,
                    seasonIndex: flowState.seasonIndex,
                    episodes: flowState.episodes,
                    loadingEpisodes: flowState.loadingEpisodes,
                    episodesError: flowState.episodesError,
                    chapters: flowState.chapters,
                    activeChapterIndex: flowState.activeChapterIndex,
                    people: flowState.people,
                    loadingPeople: flowState.loadingPeople,
                    peopleError: flowState.peopleError,
                    selectedPerson: flowState.person,
                    personDetail: flowState.personDetail,
                    loadingPerson: flowState.loadingPerson,
                    personError: flowState.personError,
                    versions: versions,
                    selectedVersionId: resolvedVersionId,
                    onLoadEpisodes: () => unawaited(_flow.loadEpisodes()),
                    onSelectSeason: (i) => unawaited(_flow.selectSeason(i)),
                    onPlayEpisode: (ep) {
                      setState(() => _panel = _PhonePanelKind.none);
                      unawaited(_flow.playEpisode(ep));
                    },
                    onSeekChapter: (ch) {
                      setState(() => _panel = _PhonePanelKind.none);
                      unawaited(_flow.seekChapter(ch));
                    },
                    onLoadCast: () => unawaited(_flow.loadCast()),
                    onLoadPerson: (p) => unawaited(_flow.loadPerson(p)),
                    onClosePerson: _flow.closePerson,
                    onPlayPersonWork: (w) => unawaited(_flow.playPersonWork(w)),
                    onSelectSpeed: (s) {
                      setState(() => _panel = _PhonePanelKind.none);
                      unawaited(widget.session.setPlaybackSpeed(s));
                      _scheduleAutoHideIfNeeded();
                    },
                    onFromBeginning: () {
                      setState(() => _panel = _PhonePanelKind.none);
                      unawaited(widget.session.seek(Duration.zero));
                      _scheduleAutoHideIfNeeded();
                    },
                    onSelectVersion: (v) {
                      setState(() => _panel = _PhonePanelKind.none);
                      unawaited(_flow.rememberVersion(v));
                      final next = PlayerFlowLogic.resumeTarget(
                        _snap.target,
                        mediaSourceId: v.id,
                      );
                      final replaced = EvPlayer.replaceActiveTarget(
                        context,
                        widget.session,
                        next,
                      );
                      if (!replaced) {
                        Navigator.maybeOf(context)?.pop<PlayTarget>(next);
                      }
                    },
                  ),
              ],

              // 11. Error overlay (U3-error)
              if (isFailed)
                Positioned.fill(
                  child: PhonePlayerErrorOverlay(
                    title: title,
                    subtitle: subtitle,
                    reason: _snap.failure?.reason ?? '无法播放此视频，请稍后重试',
                    backdrop: backdrop,
                    onRetry: () => unawaited(widget.session.retryOpen()),
                    onBack: _exitPlayer,
                  ),
                ),

              // 12. Transient toast (PiP placeholder / action feedback)
              if (_toastMessage != null)
                Positioned(
                  top: 20,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: IgnorePointer(
                      child: PhonePlayerGlass(
                        height: 44,
                        borderRadius: 22,
                        color: const Color.fromRGBO(28, 28, 33, 0.76),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Center(
                          child: Text(
                            _toastMessage!,
                            style: const TextStyle(
                              fontSize: 15,
                              color: Color(0xFFF5F5F7),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
