import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, Uint8List, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../util/system_ui.dart';
import '../../../anki/anki_push_service.dart';
import '../../../contracts/learning.dart';
import '../../../contracts/media.dart';
import '../../../contracts/playback.dart';
import '../../../contracts/preferences.dart'
    show LocalPreferences, MobileNetworkPlaybackPolicy, ThemeMode;
import '../../../contracts/services.dart';
import '../../../contracts/subtitles.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/learning/learning_logic.dart';
import '../../../logic/player/mobile_network_playback.dart';
import '../../../logic/player/player_bar_logic.dart';
import '../../../logic/player/player_flow_logic.dart';
import '../../../logic/player/player_flow_state.dart';
import '../../../logic/player/player_tracks_logic.dart';
import '../../icons/ev_icons.dart';
import '../../shell/ev_menu_channel.dart';
import '../../shell/ev_player.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_scale.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_motion.dart';
import '../network/phone_cell_pill.dart';
import '../network/phone_mobile_network.dart';
import '../network/phone_wifi_ask_sheet.dart';
import '../settings/phone_settings_view.dart';
import '../shell/phone_shell.dart';
import 'phone_clip_audio_player.dart';
import 'phone_player_controls.dart';
import 'phone_player_gestures.dart';
import 'phone_player_lookup.dart';
import 'phone_player_panels.dart';
import 'phone_player_subtitles.dart';
import 'phone_player_system_bridge.dart';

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

/// Platform side-effects bridge for [PhonePlayerPage] (orientation, system bars,
/// wakelock, volume, screen brightness). Injectable for widget tests.
abstract class PhonePlayerPlatformBridge {
  const PhonePlayerPlatformBridge();

  Future<void> enterLandscape();
  Future<void> exitLandscape();
  Future<double> getVolume();
  Future<void> setVolume(double level);

  /// Reads the discrete media volume state (current step, min, max).
  Future<PhoneVolumeState> getVolumeState() async {
    final frac = (await getVolume()).clamp(0.0, 1.0);
    return PhoneVolumeState(current: (frac * 15).round(), max: 15);
  }

  /// Sets the discrete media volume index without showing the system volume UI.
  Future<void> setVolumeIndex(
    int index, {
    required int min,
    required int max,
  }) async {
    final span = (max - min) > 0 ? (max - min) : 1;
    await setVolume(((index - min) / span).clamp(0.0, 1.0));
  }

  /// Enables or disables foreground hardware volume key interception.
  Future<void> setInterceptVolumeKeys(bool enabled) async {}

  /// Emits discrete volume updates triggered by intercepted physical volume keys.
  Stream<PhoneVolumeState> get onHardwareVolumeChanged =>
      const Stream<PhoneVolumeState>.empty();

  Future<double> getBrightness();
  Future<void> setBrightness(double level);
  Future<void> resetBrightness();

  /// Brings the system bars back for a portrait sub-page opened on top of the
  /// player, without leaving the player; [enterLandscape] hides them again.
  Future<void> showBarsForSubpage() async {}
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

  /// Re-asserts landscape / immersive mode after returning from PiP or a
  /// portrait subpage without releasing the active holder.
  Future<void> reapplyIfHeld(Object owner, PhonePlayerPlatformBridge bridge) {
    final next = _queue.then((_) async {
      if (!_holders.contains(owner) || !_applied) return;
      await bridge.enterLandscape();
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

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const MethodChannel _hardwareChannel = MethodChannel(
    'embyview/phone_player_hardware',
  );
  static final StreamController<PhoneVolumeState> _hardwareVolumeCtrl =
      StreamController<PhoneVolumeState>.broadcast();
  static bool _hardwareHandlerInstalled = false;

  static void _ensureHardwareHandler() {
    if (_hardwareHandlerInstalled) return;
    _hardwareHandlerInstalled = true;
    _hardwareChannel.setMethodCallHandler((call) async {
      if (call.method == 'onHardwareVolumeChanged' && call.arguments is Map) {
        final map = call.arguments as Map;
        final current = (map['current'] as num?)?.toInt();
        final max = (map['max'] as num?)?.toInt();
        final min = (map['min'] as num?)?.toInt() ?? 0;
        if (current != null && max != null && max > min) {
          _hardwareVolumeCtrl.add(
            PhoneVolumeState(current: current, min: min, max: max),
          );
        }
      }
    });
  }

  static Object? _activeImmersiveClaim;
  static bool? _savedVolumeShowSystemUI;

  @override
  Stream<PhoneVolumeState> get onHardwareVolumeChanged {
    if (_isAndroid) {
      _ensureHardwareHandler();
      return _hardwareVolumeCtrl.stream;
    }
    return const Stream<PhoneVolumeState>.empty();
  }

  @override
  Future<void> enterLandscape() async {
    final claim = _activeImmersiveClaim ??= Object();
    if (_isAndroid) {
      _ensureHardwareHandler();
      unawaited(setInterceptVolumeKeys(true));
    }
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
      // Re-assert after Android finishes the portrait -> landscape window transition.
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 350), () {
          if (_activeImmersiveClaim == claim) SystemUi.hold(claim);
        }),
      );
    } catch (_) {}
    try {
      unawaited(WakelockPlus.enable().catchError((_) {}));
    } catch (_) {}
  }

  @override
  Future<void> showBarsForSubpage() async {
    if (_isAndroid) {
      unawaited(setInterceptVolumeKeys(false));
    }
    final claim = _activeImmersiveClaim;
    if (claim != null) SystemUi.release(claim);
  }

  @override
  Future<void> exitLandscape() async {
    final claim = _activeImmersiveClaim;
    _activeImmersiveClaim = null;
    if (_isAndroid) {
      unawaited(setInterceptVolumeKeys(false));
    }
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      if (claim != null) {
        SystemUi.release(claim);
      }
    } catch (_) {}
    try {
      unawaited(WakelockPlus.disable().catchError((_) {}));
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
  Future<void> setInterceptVolumeKeys(bool enabled) async {
    if (!_isAndroid) return;
    _ensureHardwareHandler();
    try {
      await _hardwareChannel.invokeMethod<void>(
        'setInterceptVolumeKeys',
        {'enabled': enabled},
      );
    } catch (_) {}
  }

  Future<double> _getVolumeViaPlugin() async {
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

  Future<void> _setVolumeViaPlugin(double level) async {
    if (!_isMobile) return;
    try {
      if (_activeImmersiveClaim != null) {
        VolumeController.instance.showSystemUI = false;
      }
      await VolumeController.instance.setVolume(level.clamp(0.0, 1.0));
    } catch (_) {}
  }

  @override
  Future<PhoneVolumeState> getVolumeState() async {
    if (_isAndroid) {
      _ensureHardwareHandler();
      try {
        final raw = await _hardwareChannel.invokeMapMethod<String, dynamic>(
          'getVolumeState',
        );
        if (raw != null) {
          final current = (raw['current'] as num?)?.toInt();
          final max = (raw['max'] as num?)?.toInt();
          final min = (raw['min'] as num?)?.toInt() ?? 0;
          if (current != null && max != null && max > min) {
            return PhoneVolumeState(current: current, min: min, max: max);
          }
        }
      } catch (_) {}
      // Channel missing or returned invalid payload: fall back once without recursing.
      return const PhoneVolumeState(current: 7, max: 15);
    }
    final frac = await _getVolumeViaPlugin();
    return PhoneVolumeState(current: (frac * 15).round(), max: 15);
  }

  @override
  Future<void> setVolumeIndex(
    int index, {
    required int min,
    required int max,
  }) async {
    if (_isAndroid) {
      _ensureHardwareHandler();
      try {
        await _hardwareChannel.invokeMethod<dynamic>(
          'setVolumeIndex',
          {'index': index},
        );
      } catch (_) {}
      return;
    }
    final span = (max - min) > 0 ? (max - min) : 1;
    await _setVolumeViaPlugin(((index - min) / span).clamp(0.0, 1.0));
  }

  @override
  Future<double> getVolume() async {
    if (_isAndroid) {
      return (await getVolumeState()).fraction;
    }
    return _getVolumeViaPlugin();
  }

  @override
  Future<void> setVolume(double level) async {
    if (_isAndroid) {
      final state = await getVolumeState();
      await setVolumeIndex(
        state.snapIndex(level),
        min: state.min,
        max: state.max,
      );
      return;
    }
    await _setVolumeViaPlugin(level);
  }

  @override
  Future<double> getBrightness() async {
    if (_isAndroid) {
      try {
        final v = await _hardwareChannel.invokeMethod<num>('getBrightness');
        if (v != null && !v.isNaN) {
          return v.toDouble().clamp(0.0, 1.0);
        }
      } catch (_) {}
    }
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
    if (_isAndroid) {
      try {
        await _hardwareChannel.invokeMethod<void>(
          'setBrightness',
          {'level': level.clamp(0.0, 1.0)},
        );
        return;
      } catch (_) {}
    }
    if (!_isMobile) return;
    try {
      await ScreenBrightnessPlatform.instance
          .setApplicationScreenBrightness(level.clamp(0.0, 1.0));
    } catch (_) {}
  }

  @override
  Future<void> resetBrightness() async {
    if (_isAndroid) {
      try {
        await _hardwareChannel.invokeMethod<void>('resetBrightness');
        return;
      } catch (_) {}
    }
    if (!_isMobile) return;
    try {
      await ScreenBrightnessPlatform.instance
          .resetApplicationScreenBrightness();
    } catch (_) {}
  }
}

enum _PhonePanelKind {
  none,
  episodes,
  chapters,
  people,
  subtitles,
  audio,
  speed,
  learningMenu,
  learningPanel,
}

/// Phone landscape video player page.
/// Owns [PlayerTracksLogic] and [PlayerFlowLogic] for the given [PlaybackSession].
class PhonePlayerPage extends StatefulWidget {
  static String? pendingDemoState;

  static String? takePendingDemoState() {
    final s = pendingDemoState;
    pendingDemoState = null;
    return s;
  }

  const PhonePlayerPage({
    super.key,
    required this.session,
    required this.services,
    this.art,
    this.platformBridge = const DefaultPhonePlayerPlatformBridge(),
    this.platformCoordinator,
    this.systemBridge = DefaultPhonePlayerSystemBridge.shared,
    this.networkMonitor,
    this.downloadQueue,
    this.controlsAutoHideDelay = const Duration(seconds: 3),
    this.cellPillDuration = const Duration(seconds: 5),
    this.backgroundPausedIdleTimeout = const Duration(minutes: 10),
    this.clock,
    this.initialMobileNetworkAllowedOnce = false,
    this.initialControlsVisible = true,
    this.tracksLogic,
    this.flowLogic,
    this.learningLogic,
    this.clipCapturer,
    this.onClipCaptureEnabledChanged,
    this.onDisposeClipCapturer,
    this.clipAudioPlayer,
    this.ankiPushState,
    this.onRequestAnkiPermission,
    this.collectFadeDelay = const Duration(milliseconds: 700),
    this.collectCapsuleDuration = const Duration(seconds: 3),
    this.ankiPushOutcomeTimeout = const Duration(seconds: 5),
    this.initialDemoState,
  });

  final PlaybackSession session;
  final EmbyViewServices services;
  final CardArtwork? art;
  final PhonePlayerPlatformBridge platformBridge;
  final PhonePlayerPlatformCoordinator? platformCoordinator;
  final PhonePlayerSystemBridge systemBridge;
  final PhoneNetworkMonitor? networkMonitor;
  final PhoneDownloadQueue? downloadQueue;
  final Duration controlsAutoHideDelay;
  final Duration cellPillDuration;
  final Duration backgroundPausedIdleTimeout;
  final DateTime Function()? clock;
  final bool initialMobileNetworkAllowedOnce;
  final bool initialControlsVisible;
  final PlayerTracksLogic? tracksLogic;
  final PlayerFlowLogic? flowLogic;
  final LearningLogic? learningLogic;
  final ClipCapturer? clipCapturer;
  final Future<void> Function(bool enabled)? onClipCaptureEnabledChanged;
  final Future<void> Function()? onDisposeClipCapturer;
  final PhoneClipAudioPlayer? clipAudioPlayer;
  final ValueListenable<AnkiPushState>? ankiPushState;
  final Future<AnkiAvailability> Function()? onRequestAnkiPermission;
  final Duration collectFadeDelay;
  final Duration collectCapsuleDuration;
  final Duration ankiPushOutcomeTimeout;
  final String? initialDemoState;

  @override
  State<PhonePlayerPage> createState() => _PhonePlayerPageState();
}

class _PhonePlayerPageState extends State<PhonePlayerPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final PlayerTracksLogic _tracks;
  late final PlayerFlowLogic _flow;
  late final LearningLogic _learning;
  late final PhoneClipAudioPlayer _clipAudioPlayer;
  late final bool _ownsTracks;
  late final bool _ownsFlow;
  late final bool _ownsLearning;
  late final bool _ownsClipAudioPlayer;
  bool _lastClipCaptureEnabled = false;
  int _lastLearningNoticeRev = 0;

  // Lookup & collect UI state
  int _lookupGeneration = 0;
  bool _wasLookupOpen = false;
  bool _pausedForLookupFromPlaying = false;
  Uint8List? _capturedClipBytes;
  String? _capturedClipCueId;
  Duration? _capturedClipEnd;
  int _clipCaptureSerial = 0;
  bool _playingOriginalClip = false;
  bool _lookupFadingOut = false;
  String? _collectCapsuleWord;
  PhonePlayerCollectCapsuleKind? _collectCapsuleKind;
  Timer? _collectFadeTimer;
  Timer? _collectCloseTimer;
  Timer? _collectCapsuleTimer;
  late final PhonePlayerPlatformCoordinator _platformCoordinator;
  final Object _platformToken = Object();
  StreamSubscription<PlaybackSnapshot>? _snapSub;
  StreamSubscription<bool>? _pipChangedSub;
  StreamSubscription<String>? _pipActionSub;
  StreamSubscription<String>? _mediaSessionActionSub;
  StreamSubscription<PhoneNetworkWaitingSnapshot>? _networkWaitingSub;
  StreamSubscription<PhoneNetworkKind>? _networkSub;
  StreamSubscription<LocalPreferences>? _prefsSub;
  Object? _menuToken;
  ModalRoute<dynamic>? _playerRoute;
  NavigatorState? _playerNavigator;

  late PlaybackSnapshot _snap;
  bool _controlsVisible = true;
  bool _controlsBeforeLastTap = true;
  bool _canRevertLastTap = false;
  final _gestureLayer = GlobalKey<PhonePlayerGestureLayerState>();
  bool _lockHintBeforeLastTap = false;
  final GlobalKey _progressBarKey = GlobalKey();
  late final AnimationController _osdCtrl;
  bool _osdTarget = false;
  bool _wasLoading = false;
  bool _locked = false;
  bool _lockHintVisible = false;
  bool _inPip = false;
  bool _wifiAskOpen = false;
  bool _mobileBlockedOpen = false;
  bool get _mobileGateOpen => _wifiAskOpen || _mobileBlockedOpen;
  bool _sessionClosedForWifiAsk = false;
  bool _exiting = false;
  bool _appInBackground = false;
  bool _settingsSubpageOpen = false;
  bool _hasFirstFrame = false;
  bool _captureActive = false;
  bool _customTextSubtitleActive = false;
  String? _lastCapturedSubtitleId;
  EdgeInsets? _lastNativeSubtitleSafeInsets;
  int _lastGeneration = -1;
  String? _lastItemId;
  late final String _launchItemId;
  PhoneNetworkKind? _lastNetwork;
  PhoneNetworkWaitingSnapshot? _networkWaiting;
  bool get _nativeNetworkWaiting => _networkWaiting?.waiting ?? false;
  int _networkWaitingRead = 0;
  bool _networkWaitingReadPending = false;
  late MobileNetworkPlaybackPolicy _mobilePolicy;
  late final PhoneMobilePlaybackPermit _permit;
  PlayTarget? _resumeTargetAfterAsk;
  Duration? _resumePositionAfterAsk;
  int? _resumeBitrateAfterAsk;
  String _lastNowPlayingKey = '';

  _PhonePanelKind _panel = _PhonePanelKind.none;
  bool _moreExpanded = false;
  bool _learningUiMode = false;
  bool _demoStateApplied = false;
  bool _demoCreditsForced = false;
  Timer? _demoTimer;
  PhonePlayerGestureHudState _gestureHud = const PhonePlayerGestureHudState();
  int _seekFxLeftNonce = 0;
  int _seekFxRightNonce = 0;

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
  PhoneVolumeState _volumeState = const PhoneVolumeState(current: 7, max: 15);
  double _brightness = 0.5;
  StreamSubscription<PhoneVolumeState>? _hardwareVolumeSub;
  Timer? _hardwareVolumeHudTimer;

  // Timers
  Timer? _autoHideTimer;
  Timer? _lockHintTimer;
  Timer? _toastTimer;
  Timer? _cellPillTimer;
  Timer? _bgPausedIdleTimer;
  DateTime? _bgPausedIdleDeadline;
  String? _toastMessage;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();
  String? _cellPillText;
  bool _cellPillBitrateUnknown = false;

  PhoneNetworkMonitor get _networkMonitor =>
      widget.networkMonitor ?? ConnectivityPhoneNetworkMonitor.shared;
  PhoneDownloadQueue? get _downloadQueue =>
      widget.downloadQueue ?? DownloadsLogic.current;

  bool get _isOffline =>
      _lastNetwork == PhoneNetworkKind.offline ||
      (DownloadsLogic.current?.offline ?? false);

  bool get _isLocalDownload =>
      DownloadsLogic.current?.statusFor(_snapshotItemId(_snap))?.status ==
          PhoneDownloadStatus.complete;

  // Credits countdown state
  Timer? _creditsTimer;

  static const _loadingCardDelay = Duration(milliseconds: 500);
  Timer? _loadingCardTimer;
  bool _loadingCardShown = false;
  int? _activeCreditsRun;
  Duration _creditsElapsed = Duration.zero;

  static const Set<String> _kTextSubtitleFormats = {
    'srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt', 'mov_text', 'tx3g',
    'ttml', 'smi', 'sami',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _snap = widget.session.snapshot;
    _lastGeneration = _snap.generation;
    _launchItemId = _snapshotItemId(_snap);
    _lastItemId = _launchItemId;
    _hasFirstFrame = _isFrameReady(_snap);
    _syncLoadingCard();
    _controlsVisible = widget.initialControlsVisible;
    _osdTarget = _controlsVisible && _hasFirstFrame;
    _osdCtrl = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      reverseDuration: const Duration(milliseconds: 180),
      value: _osdTarget ? 1.0 : 0.0,
    );
    if (_hasFirstFrame && widget.initialDemoState != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyDemoStateIfReady();
      });
    }
    _inPip = widget.systemBridge.isInPiP;
    _mobilePolicy = widget.services.preferences.current.mobileNetworkPlaybackPolicy;
    _permit = PhoneMobilePlaybackPermit(
      initiallyAllowedOnce: widget.initialMobileNetworkAllowedOnce ||
          PhoneMobilePlaybackPermit.takePendingLaunchGrant(
            _snap.target.itemId,
            now: _now(),
          ),
    );
    widget.systemBridge.claimPermitOwnership(_platformToken);
    widget.systemBridge.setAutoNextPermitGuard(
      _checkAutoNextPermit,
      owner: _platformToken,
    );
    _syncNativePlaybackPermit();

    _ownsTracks = widget.tracksLogic == null;
    _ownsFlow = widget.flowLogic == null;
    _ownsLearning = widget.learningLogic == null;
    _ownsClipAudioPlayer = widget.clipAudioPlayer == null;
    _tracks = widget.tracksLogic ??
        PlayerTracksLogic(services: widget.services, session: widget.session);
    _flow = widget.flowLogic ??
        PlayerFlowLogic(services: widget.services, session: widget.session);
    _learning = widget.learningLogic ??
        LearningLogic(
          services: widget.services,
          session: widget.session,
          preferences: () => widget.services.preferences.current.copyWith(
            learningAutoSaveWord: false,
          ),
          subtitlePanel: _tracks.panel,
          clipCapturer: widget.clipCapturer,
          manageNativeCapture: false,
          autoEnableOnForeign: widget.services.learning != null,
          autoPairBilingualTrack: false,
        );
    _clipAudioPlayer =
        widget.clipAudioPlayer ?? MediaKitPhoneClipAudioPlayer();
    unawaited(_clipAudioPlayer.prepare());

    _tracks.addListener(_onTracksChanged);
    _flow.addListener(_onFlowChanged);
    _learning.addListener(_onLearningChanged);
    _syncClipCaptureEnabled(force: true);
    _snapSub = widget.session.changes.listen(_onSnapshot);
    _pipChangedSub = widget.systemBridge.onPiPChanged.listen(_onPipChanged);
    _pipActionSub = widget.systemBridge.onPiPAction.listen(_onPipAction);
    _mediaSessionActionSub =
        widget.systemBridge.onMediaSessionAction.listen(_onMediaSessionAction);
    _networkWaitingSub =
        widget.systemBridge.onNetworkWaitingChanged.listen(_onNetworkWaiting);
    unawaited(_readNetworkWaiting());
    _prefsSub = widget.services.preferences.changes.listen(_onPrefsChanged);
    _networkSub = _networkMonitor.onNetworkChanged.listen(_onNetworkChanged);
    unawaited(_initNetworkState());
    _hardwareVolumeSub = widget.platformBridge.onHardwareVolumeChanged.listen(
      _onHardwareVolumeChanged,
    );

    _platformCoordinator =
        widget.platformCoordinator ?? PhonePlayerPlatformCoordinator.shared;
    unawaited(
      _platformCoordinator.acquire(_platformToken, widget.platformBridge),
    );
    unawaited(_loadInitialLevels());

    _menuToken = EvMenuChannel.instance.registerHandler((action, _) {
      if (action != EvMenuAction.back) return false;
      return _handleBack();
    }, restorePrevious: true);

    _syncSubtitleCapture();
    _syncCreditsTimer();
    _syncSystemPlaybackState(forceMetadata: true);
    _scheduleAutoHideIfNeeded();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playerRoute ??= ModalRoute.of(context);
    _playerNavigator ??= Navigator.maybeOf(context);
  }

  @override
  void didUpdateWidget(PhonePlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _clearNativeSubtitleSafeInsets(session: oldWidget.session);
      _lastNativeSubtitleSafeInsets = null;
      unawaited(_snapSub?.cancel());
      _snap = widget.session.snapshot;
      _lastGeneration = _snap.generation;
      _lastItemId = _snapshotItemId(_snap);
      _hasFirstFrame = _isFrameReady(_snap);
      _syncLoadingCard();
      _snapSub = widget.session.changes.listen(_onSnapshot);
    }
  }

  void _syncNativeSubtitleSafeInsets(EdgeInsets next) {
    if (_exiting || _sessionClosedForWifiAsk) return;
    if (_lastNativeSubtitleSafeInsets == next) return;
    _lastNativeSubtitleSafeInsets = next;
    unawaited(widget.session.setSubtitleSafeInsets(next));
  }

  void _clearNativeSubtitleSafeInsets({PlaybackSession? session}) {
    final target = session ?? widget.session;
    if (session == null && _lastNativeSubtitleSafeInsets == EdgeInsets.zero) {
      return;
    }
    if (session == null) {
      _lastNativeSubtitleSafeInsets = EdgeInsets.zero;
    }
    unawaited(target.setSubtitleSafeInsets(EdgeInsets.zero));
  }

  Future<void> _loadInitialLevels() async {
    final bridge = widget.platformBridge;
    await Future.wait([
      bridge.getVolumeState().then((state) {
        if (!mounted) return;
        _volumeState = state;
        _volume = state.fraction;
      }),
      bridge.getBrightness().then((level) {
        if (mounted) _brightness = level;
      }),
    ]);
  }

  void _onHardwareVolumeChanged(PhoneVolumeState state) {
    if (!mounted || _inPip) return;
    _volumeState = state;
    _volume = state.fraction;
    _hardwareVolumeHudTimer?.cancel();
    setState(() {
      _gestureHud = PhonePlayerGestureHudState(volumeLevel: state.fraction);
    });
    _hardwareVolumeHudTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      if (_gestureHud.volumeLevel != null &&
          _gestureHud.seekDeltaSeconds == null &&
          _gestureHud.brightnessLevel == null) {
        setState(() => _gestureHud = const PhonePlayerGestureHudState());
      }
    });
  }

  @override
  void dispose() {
    _exiting = true;
    _clearNativeSubtitleSafeInsets();
    _osdCtrl.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _autoHideTimer?.cancel();
    _demoTimer?.cancel();
    _lockHintTimer?.cancel();
    _toastTimer?.cancel();
    _cellPillTimer?.cancel();
    _bgPausedIdleTimer?.cancel();
    _bgPausedIdleDeadline = null;
    _creditsTimer?.cancel();
    _loadingCardTimer?.cancel();
    _collectFadeTimer?.cancel();
    _collectCloseTimer?.cancel();
    _collectCapsuleTimer?.cancel();
    _hardwareVolumeHudTimer?.cancel();
    _hardwareVolumeSub?.cancel();
    _clipCaptureSerial++;
    unawaited(_clipAudioPlayer.stop());
    if (_ownsClipAudioPlayer) {
      unawaited(_clipAudioPlayer.dispose());
    }
    _permit.revoke();
    widget.systemBridge.clearAutoNextPermitGuard(_platformToken);
    unawaited(widget.systemBridge.clearPhonePlaybackPermitState(_platformToken));
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    unawaited(_snapSub?.cancel());
    unawaited(_pipChangedSub?.cancel());
    unawaited(_pipActionSub?.cancel());
    unawaited(_mediaSessionActionSub?.cancel());
    unawaited(_networkWaitingSub?.cancel());
    unawaited(_networkSub?.cancel());
    unawaited(_prefsSub?.cancel());
    unawaited(
      widget.systemBridge.configureAutoPiP(
        enabled: false,
        isPlaying: false,
        hasNext: false,
        owner: _platformToken,
      ),
    );
    _tracks.removeListener(_onTracksChanged);
    _flow.removeListener(_onFlowChanged);
    _learning.removeListener(_onLearningChanged);
    if (_lastClipCaptureEnabled) {
      _lastClipCaptureEnabled = false;
      final cb = widget.onClipCaptureEnabledChanged;
      if (cb != null) unawaited(cb(false));
    }
    final disposeCapturer = widget.onDisposeClipCapturer;
    if (disposeCapturer != null) unawaited(disposeCapturer());
    if (_ownsLearning) _learning.dispose();
    if (_ownsTracks) _tracks.dispose();
    if (_ownsFlow) _flow.dispose();
    unawaited(
      _platformCoordinator.release(_platformToken, widget.platformBridge),
    );
    super.dispose();
  }

  bool get _isPlayerForegroundRoute =>
      !_settingsSubpageOpen &&
      !_inPip &&
      !_exiting &&
      (_playerRoute?.isCurrent ?? true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _appInBackground = true;
      unawaited(widget.platformBridge.setInterceptVolumeKeys(false));
      _syncBackgroundIdleTimer();
    } else if (state == AppLifecycleState.resumed) {
      final deadline = _bgPausedIdleDeadline;
      if (deadline != null &&
          !_now().isBefore(deadline) &&
          !_inPip &&
          !_sessionClosedForWifiAsk &&
          !_exiting &&
          _snap.phase == PlaybackPhase.paused) {
        _appInBackground = false;
        _closeSessionAndExit();
        return;
      }
      _appInBackground = false;
      _cancelBackgroundIdleTimer();
      if (_isPlayerForegroundRoute) {
        unawaited(widget.platformBridge.setInterceptVolumeKeys(true));
      }
      unawaited(_loadInitialLevels());
      unawaited(_refreshNetworkOnResume());
    }
  }

  void _cancelBackgroundIdleTimer() {
    _bgPausedIdleTimer?.cancel();
    _bgPausedIdleTimer = null;
    _bgPausedIdleDeadline = null;
  }

  void _syncBackgroundIdleTimer() {
    final shouldArm = _appInBackground &&
        !_inPip &&
        !_sessionClosedForWifiAsk &&
        !_exiting &&
        _snap.phase == PlaybackPhase.paused;
    if (!shouldArm) {
      _cancelBackgroundIdleTimer();
      return;
    }
    final now = _now();
    final deadline =
        _bgPausedIdleDeadline ??= now.add(widget.backgroundPausedIdleTimeout);
    final remaining = deadline.difference(now);
    if (remaining <= Duration.zero) {
      _closeSessionAndExit();
      return;
    }
    if (_bgPausedIdleTimer != null) return;
    _bgPausedIdleTimer = Timer(remaining, () {
      _bgPausedIdleTimer = null;
      if (!mounted) return;
      if (_appInBackground &&
          !_inPip &&
          !_sessionClosedForWifiAsk &&
          _snap.phase == PlaybackPhase.paused) {
        _closeSessionAndExit();
      }
    });
  }

  Future<void> _refreshNetworkOnResume() async {
    if (!mounted || _exiting) return;
    final live = await _networkMonitor.currentNetwork();
    if (!mounted || _exiting) return;
    _onNetworkChanged(live);
  }

  Future<bool> _checkAutoNextPermit() async {
    if (!mounted || _exiting) return false;
    final live = await _networkMonitor.currentNetwork();
    if (!mounted || _exiting) return false;
    _lastNetwork = live;
    _syncNativePlaybackPermit();
    return _ensureMobilePlaybackPermitted();
  }

  MobileNetworkPlaybackDecision _mobileDecisionFor(PhoneNetworkKind network) =>
      mobileNetworkPlaybackDecision(
        isCellular: network == PhoneNetworkKind.cellular,
        policy: _mobilePolicy,
        allowedOnceForSession: _permit.allowedOnceForSession,
        isLocalPlayback: _isLocalDownload,
      );

  void _syncNativePlaybackPermit() {
    final blocksCellular =
        _mobilePolicy == MobileNetworkPlaybackPolicy.wifiOnly ||
        _mobilePolicy == MobileNetworkPlaybackPolicy.never;
    final allowedOnce = _mobilePolicy == MobileNetworkPlaybackPolicy.never
        ? false
        : _permit.allowedOnceForSession;
    unawaited(
      widget.systemBridge.setPhonePlaybackPermitState(
        wifiOnly: blocksCellular,
        allowedOnce: allowedOnce,
        sessionClosed: _sessionClosedForWifiAsk,
        owner: _platformToken,
      ),
    );
  }

  void _closeSessionAndExit() {
    if (_exiting || !mounted) return;
    _exiting = true;
    _cancelBackgroundIdleTimer();
    unawaited(
      widget.systemBridge.configureAutoPiP(
        enabled: false,
        isPlaying: false,
        hasNext: false,
        owner: _platformToken,
      ),
    );
    if (!EvPlayer.isClosingSession(widget.session)) {
      unawaited(EvPlayer.closeActiveSession());
      if (!EvPlayer.isClosingSession(widget.session)) {
        unawaited(widget.session.close());
      }
    }
    _exitPlayer();
  }

  /// Single source of truth for play/pause display and toggle action across
  /// the center button, bottom bar, and Picture-in-Picture controls.
  bool get _effectiveIsPlaying =>
      _nativeNetworkWaiting ||
      _snap.phase == PlaybackPhase.playing ||
      _snap.phase == PlaybackPhase.buffering ||
      _pictureUpWhileOpening;

  /// The first picture shows a moment before the player reports that it plays.
  bool get _pictureUpWhileOpening =>
      _snap.phase == PlaybackPhase.opening && _snap.firstFrameLatency != null;

  /// Loading over a visible picture is announced only once it has lasted a
  /// moment; a card that flashes up and vanishes reads as a stutter.
  void _syncLoadingCard() {
    final loading = _hasFirstFrame &&
        (_snap.phase == PlaybackPhase.preparing ||
            _snap.phase == PlaybackPhase.opening ||
            _snap.phase == PlaybackPhase.buffering);
    if (!loading) return _resetLoadingCard();
    _loadingCardTimer ??= Timer(_loadingCardDelay, () {
      if (mounted) setState(() => _loadingCardShown = true);
    });
  }

  void _resetLoadingCard() {
    _loadingCardTimer?.cancel();
    _loadingCardTimer = null;
    _loadingCardShown = false;
  }

  void _togglePlaybackIntent() {
    if (_sessionClosedForWifiAsk || _networkWaitingReadPending) return;
    if (_effectiveIsPlaying) {
      unawaited(widget.session.pause());
    } else {
      unawaited(widget.session.resume());
    }
  }

  bool _ensureMobilePlaybackPermitted() {
    if (_isLocalDownload) return true;
    final network = _lastNetwork;
    if (_sessionClosedForWifiAsk) {
      final blocked = _mobilePolicy == MobileNetworkPlaybackPolicy.never;
      if (mounted &&
          ((blocked && !_mobileBlockedOpen) || (!blocked && !_wifiAskOpen))) {
        setState(() {
          _mobileBlockedOpen = blocked;
          _wifiAskOpen = !blocked;
        });
      }
      return false;
    }
    if (network == null) return true;
    switch (_mobileDecisionFor(network)) {
      case MobileNetworkPlaybackDecision.play:
        return true;
      case MobileNetworkPlaybackDecision.ask:
        _showCellPill();
        _closeSessionForMobileGate(blocked: false);
        return false;
      case MobileNetworkPlaybackDecision.block:
        _closeSessionForMobileGate(blocked: true);
        return false;
    }
  }

  void _closeSessionForMobileGate({required bool blocked}) {
    if (_sessionClosedForWifiAsk) {
      if (mounted &&
          (_mobileBlockedOpen != blocked || _wifiAskOpen != !blocked)) {
        setState(() {
          _mobileBlockedOpen = blocked;
          _wifiAskOpen = !blocked;
        });
      }
      return;
    }
    _sessionClosedForWifiAsk = true;
    _resumeTargetAfterAsk = _snap.target;
    _resumePositionAfterAsk = _snap.position;
    _resumeBitrateAfterAsk = _resolveCurrentBitrateBps();
    _autoHideTimer?.cancel();
    _cellPillTimer?.cancel();
    _cancelBackgroundIdleTimer();
    unawaited(
      widget.systemBridge.configureAutoPiP(
        enabled: false,
        isPlaying: false,
        hasNext: false,
        owner: _platformToken,
      ),
    );
    // Close the active session directly so network reads, MediaSession, and the
    // foreground service stop immediately. Do NOT call EvPlayer.closeActiveSession(),
    // which marks an external close and would cancel reopening via pop<PlayTarget>.
    _syncNativePlaybackPermit();
    unawaited(widget.session.close());
    if (mounted) {
      _cancelScrub(notify: false);
      if (_learning.state.hasLookupOpen) {
        _closeLookup(resumeIfPausedByLookup: false);
      }
      _clearCollectCapsule(notify: false);
      setState(() {
        _mobileBlockedOpen = blocked;
        _wifiAskOpen = !blocked;
        _controlsVisible = false;
        _panel = _PhonePanelKind.none;
        _cellPillText = null;
        _cellPillBitrateUnknown = false;
      });
    }
  }

  void _handleWifiAskPlayAnyway() {
    final decision = mobileNetworkPlaybackDecision(
      isCellular: true,
      policy: _mobilePolicy,
      allowedOnceForSession: true,
      isLocalPlayback: _isLocalDownload,
    );
    if (decision == MobileNetworkPlaybackDecision.block) {
      setState(() {
        _wifiAskOpen = false;
        _mobileBlockedOpen = true;
      });
      return;
    }
    _permit.grantForCurrentViewing();
    final baseTarget = _resumeTargetAfterAsk ?? _snap.target;
    PhoneMobilePlaybackPermit.armPendingLaunchGrant(
      baseTarget.itemId,
      now: _now(),
    );
    _syncNativePlaybackPermit();
    final pos = _resumePositionAfterAsk;
    final resumeTarget = PlayTarget(
      itemId: baseTarget.itemId,
      mediaSourceId: baseTarget.mediaSourceId ?? _snap.mediaSourceId,
      startAt: (pos != null && pos > Duration.zero) ? pos : baseTarget.startAt,
      seriesId: baseTarget.seriesId ?? _snap.item?.seriesId,
      seasonId: baseTarget.seasonId,
      episodeNumber: baseTarget.episodeNumber,
      queueItemIds: baseTarget.queueItemIds,
      preferredSubtitleStreamIndex: baseTarget.preferredSubtitleStreamIndex,
      preferredSubtitleOff: baseTarget.preferredSubtitleOff,
    );
    setState(() => _wifiAskOpen = false);
    Navigator.maybeOf(context)?.pop<PlayTarget>(resumeTarget);
  }

  Future<void> _handleWifiAskQueueDownload() async {
    final target = _resumeTargetAfterAsk ?? _snap.target;
    setState(() => _wifiAskOpen = false);
    await _downloadQueue?.enqueueWhenWifi(target);
    if (mounted) {
      _exitPlayer();
    }
  }

  void _handleWifiAskCancel() {
    PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
    setState(() => _wifiAskOpen = false);
    _exitPlayer();
  }

  Future<void> _initNetworkState() async {
    final kind = await _networkMonitor.currentNetwork();
    if (!mounted) return;
    _onNetworkChanged(kind);
  }

  void _onPrefsChanged(LocalPreferences next) {
    if (!mounted) return;
    final prev = _mobilePolicy;
    _mobilePolicy = next.mobileNetworkPlaybackPolicy;
    if (prev != _mobilePolicy) {
      if (_mobilePolicy == MobileNetworkPlaybackPolicy.wifiOnly ||
          _mobilePolicy == MobileNetworkPlaybackPolicy.never) {
        _permit.revoke();
      }
      _syncNativePlaybackPermit();
      final network = _lastNetwork;
      if (network != null && !_isLocalDownload) {
        switch (_mobileDecisionFor(network)) {
          case MobileNetworkPlaybackDecision.block:
            _closeSessionForMobileGate(blocked: true);
          case MobileNetworkPlaybackDecision.ask:
            if (!_sessionClosedForWifiAsk) {
              _closeSessionForMobileGate(blocked: false);
            } else if (_mobileBlockedOpen) {
              setState(() {
                _mobileBlockedOpen = false;
                _wifiAskOpen = true;
              });
            }
          case MobileNetworkPlaybackDecision.play:
            break;
        }
      }
      if (_cellPillText != null) {
        setState(() {
          _cellPillText = formatMobileNetworkPillText(
            policy: _mobilePolicy,
            bitrateBps: _resolveCurrentBitrateBps(),
          );
        });
      }
    }
  }

  void _onNetworkChanged(PhoneNetworkKind next) {
    if (!mounted || _exiting) return;
    final prev = _lastNetwork ?? PhoneNetworkKind.wifi;
    final offlineChanged =
        (prev == PhoneNetworkKind.offline) != (next == PhoneNetworkKind.offline);
    _lastNetwork = next;
    if (offlineChanged) setState(() {});
    _syncNativePlaybackPermit();
    if (_isLocalDownload) return;
    if (next == PhoneNetworkKind.offline) return;
    switch (_mobileDecisionFor(next)) {
      case MobileNetworkPlaybackDecision.block:
        _closeSessionForMobileGate(blocked: true);
      case MobileNetworkPlaybackDecision.ask:
        _showCellPill();
        _closeSessionForMobileGate(blocked: false);
      case MobileNetworkPlaybackDecision.play:
        if (next == PhoneNetworkKind.cellular &&
            prev != PhoneNetworkKind.cellular) {
          _showCellPill();
        }
    }
  }

  int? _resolveCurrentBitrateBps() {
    if (_resumeBitrateAfterAsk != null && _sessionClosedForWifiAsk) {
      return _resumeBitrateAfterAsk;
    }
    final stats = _snap.stats;
    if (stats != null) {
      final fromStats = resolveTotalBitrateBps(
        videoBitrateBps: stats.videoBitrateBps,
        audioBitrateBps: stats.audioBitrateBps,
        fileSizeBytes: stats.fileSizeBytes,
        duration: _snap.duration,
      );
      if (fromStats != null) return fromStats;
    }
    final detail = _flow.state.detail;
    if (detail != null) {
      final versions = detail.versions;
      if (versions.isNotEmpty) {
        final byId = _snap.mediaSourceId == null
            ? null
            : versions.where((v) => v.id == _snap.mediaSourceId).firstOrNull;
        if (byId?.bitrateBps != null && byId!.bitrateBps! > 0) {
          return byId.bitrateBps;
        }
        final resolved = _flow.resolveVersion(detail);
        if (resolved?.bitrateBps != null && resolved!.bitrateBps! > 0) {
          return resolved.bitrateBps;
        }
        final first = versions.where((v) => (v.bitrateBps ?? 0) > 0).firstOrNull;
        if (first != null) return first.bitrateBps;
      }
      final streamVideo = detail.streams
          .where((s) => s.type == MediaStreamType.video && (s.bitrateBps ?? 0) > 0)
          .firstOrNull
          ?.bitrateBps;
      final streamAudio = detail.streams
          .where((s) => s.type == MediaStreamType.audio && (s.bitrateBps ?? 0) > 0)
          .firstOrNull
          ?.bitrateBps;
      return resolveTotalBitrateBps(
        videoBitrateBps: streamVideo,
        audioBitrateBps: streamAudio,
      );
    }
    return null;
  }

  void _showCellPill() {
    if (!mounted) return;
    final bitrate = _resolveCurrentBitrateBps();
    _cellPillTimer?.cancel();
    setState(() {
      _cellPillBitrateUnknown = bitrate == null || bitrate <= 0;
      _cellPillText = formatMobileNetworkPillText(
        policy: _mobilePolicy,
        bitrateBps: bitrate,
      );
    });
    _cellPillTimer = Timer(widget.cellPillDuration, () {
      if (mounted) {
        setState(() {
          _cellPillText = null;
          _cellPillBitrateUnknown = false;
        });
      }
    });
  }

  Future<void> _openMobileNetSettingsFromPlayer() async {
    if (_settingsSubpageOpen || !mounted) return;
    final nav = Navigator.maybeOf(context);
    if (nav == null) return;
    final wasPlaying = _snap.phase == PlaybackPhase.playing;
    if (wasPlaying) {
      unawaited(widget.session.pause());
    }
    _settingsSubpageOpen = true;
    _syncSystemPlaybackState();
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    } catch (_) {}
    try {
      await widget.platformBridge.showBarsForSubpage();
    } catch (_) {}
    if (!mounted) return;
    await nav.push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (ctx, _, _) => EvThemeScope(
          preferences: widget.services.preferences,
          child: PhoneMobileNetSettingsView(
            services: widget.services,
            onBack: () => Navigator.of(ctx).maybePop(),
          ),
        ),
      ),
    );
    if (!mounted || _exiting) return;
    _settingsSubpageOpen = false;
    unawaited(
      _platformCoordinator.reapplyIfHeld(_platformToken, widget.platformBridge),
    );
    _syncSystemPlaybackState();
  }

  void _onPipChanged(bool inPip) {
    if (!mounted) return;
    final wasInPip = _inPip;
    if (inPip == wasInPip) return;
    _gestureLayer.currentState?.pipChanged(inPip);
    if (inPip) {
      _autoHideTimer?.cancel();
      _cancelScrub(notify: false);
      if (_learning.state.hasLookupOpen) {
        _closeLookup(resumeIfPausedByLookup: true);
      }
      _clearCollectCapsule(notify: false);
      setState(() {
        _inPip = true;
        _controlsVisible = false;
        _panel = _PhonePanelKind.none;
        _gestureHud = const PhonePlayerGestureHudState();
      });
      _syncBackgroundIdleTimer();
      _syncSystemPlaybackState();
    } else {
      setState(() => _inPip = false);
      _syncBackgroundIdleTimer();
      unawaited(
        _platformCoordinator.reapplyIfHeld(_platformToken, widget.platformBridge),
      );
      _scheduleAutoHideIfNeeded();
    }
  }

  void _onPipAction(String action) {
    if (!mounted) return;
    switch (action) {
      case 'playPause':
        _togglePlaybackIntent();
      case 'seekBack10':
        if (_sessionClosedForWifiAsk) return;
        unawaited(widget.session.seekBy(const Duration(seconds: -10)));
      case 'next':
        if (_flow.state.playback.nextEpisode != null &&
            _ensureMobilePlaybackPermitted()) {
          unawaited(_flow.playNext());
        }
      case 'dismissed':
        _closeSessionAndExit();
    }
  }

  Future<void> _readNetworkWaiting() async {
    final read = ++_networkWaitingRead;
    final generation = _snap.generation;
    _networkWaitingReadPending = true;
    try {
      final state = await widget.systemBridge.readNetworkWaiting();
      if (!mounted || read != _networkWaitingRead ||
          generation != _snap.generation) return;
      if (state != null) _onNetworkWaiting(state);
    } finally {
      if (mounted && read == _networkWaitingRead) {
        _networkWaitingReadPending = false;
      }
    }
  }

  void _onNetworkWaiting(PhoneNetworkWaitingSnapshot state) {
    if (!mounted || state.sourceGeneration != _snap.generation) return;
    final previous = _networkWaiting;
    if (previous != null &&
        (state.sourceToken < previous.sourceToken ||
         (state.sourceToken == previous.sourceToken &&
          state.revision <= previous.revision))) return;
    _networkWaitingReadPending = false;
    setState(() => _networkWaiting = state);
    _syncSystemPlaybackState();
  }

  void _onMediaSessionAction(String action) {
    if (!mounted) return;
    switch (action) {
      case 'stop':
        _closeSessionAndExit();
      case 'networkBlocked':
        _lastNetwork = PhoneNetworkKind.cellular;
        _closeSessionForMobileGate(
          blocked: _mobilePolicy == MobileNetworkPlaybackPolicy.never,
        );
      case 'next':
        if (_flow.state.playback.nextEpisode != null &&
            _ensureMobilePlaybackPermitted()) {
          unawaited(_flow.playNext());
        }
    }
  }

  Future<void> _enterPipManually() async {
    final isPlaying = _effectiveIsPlaying;
    final hasNext = _flow.state.playback.nextEpisode != null;
    final entered = await widget.systemBridge.enterPiP(
      isPlaying: isPlaying,
      hasNext: hasNext,
    );
    if (!mounted) return;
    if (!entered) {
      _showToast('画中画未开启，请在系统设置中允许');
    }
  }

  void _syncSystemPlaybackState({bool forceMetadata = false}) {
    if (_sessionClosedForWifiAsk) {
      unawaited(
        widget.systemBridge.configureAutoPiP(
          enabled: false,
          isPlaying: false,
          hasNext: false,
          owner: _platformToken,
        ),
      );
      return;
    }
    final isPlaying = _snap.phase == PlaybackPhase.playing;
    final pipIsPlaying = _effectiveIsPlaying;
    final hasNext = _flow.state.playback.nextEpisode != null;
    final autoEnter =
        (isPlaying ||
            (_learning.state.hasLookupOpen && _pausedForLookupFromPlaying)) &&
        !_wifiAskOpen &&
        !_settingsSubpageOpen &&
        !_inPip;
    unawaited(
      widget.systemBridge.configureAutoPiP(
        enabled: autoEnter,
        isPlaying: pipIsPlaying,
        hasNext: hasNext,
        owner: _platformToken,
      ),
    );
    if (_inPip) {
      unawaited(
        widget.systemBridge.updatePiPActions(
          isPlaying: pipIsPlaying,
          hasNext: hasNext,
        ),
      );
    }

    final (npTitle, npSubtitle) = _nowPlayingLabels();
    final itemId = _snapshotItemId(_snap);
    final artworkUrl = DefaultPhonePlayerSystemBridge.resolveArtworkUrl(
      _snap.item?.art ?? (itemId == _launchItemId ? widget.art : null),
    );
    final metaKey = '$itemId|$npTitle|$npSubtitle|$artworkUrl|$hasNext';
    if (forceMetadata || metaKey != _lastNowPlayingKey) {
      _lastNowPlayingKey = metaKey;
      unawaited(
        widget.systemBridge.updateNowPlayingMetadata(
          title: npTitle,
          subtitle: npSubtitle,
          artworkUrl: artworkUrl,
          hasNext: hasNext,
          hasPrevious: false,
        ),
      );
    }
  }

  (String, String) _nowPlayingLabels() {
    final item = _snap.item;
    if (item == null) return ('正在播放', '');
    if (item.kind == MediaKind.episode) {
      final epTitle = item.title.isNotEmpty ? item.title : _titleText();
      final parts = <String>[];
      if (item.seriesName != null && item.seriesName!.isNotEmpty) {
        parts.add(item.seriesName!);
      }
      if (item.seasonNumber != null && item.episodeNumber != null) {
        parts.add('第 ${item.seasonNumber} 季第 ${item.episodeNumber} 集');
      } else if (item.episodeNumber != null) {
        parts.add('第 ${item.episodeNumber} 集');
      }
      return (epTitle, parts.join(' · '));
    }
    return (_titleText(), _subtitleText() ?? '');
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
    final lostDuration = _scrubbing &&
        (next.duration ?? Duration.zero).inMilliseconds <= 0;
    setState(() {
      _snap = next;
      _lastItemId = nextItemId;
      if (genChanged) {
        _networkWaiting = null;
        _lastGeneration = next.generation;
        _hasFirstFrame = _isFrameReady(next);
      } else if (becameReady) {
        _hasFirstFrame = true;
      }
      if (genChanged || itemChanged) _resetLoadingCard();
      _syncLoadingCard();
      if (genChanged || itemChanged || lostDuration ||
          next.phase == PlaybackPhase.failed) {
        _cancelScrub(notify: false);
      }
      if (next.phase == PlaybackPhase.failed) {
        PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
      }
      if (_cellPillText != null && _cellPillBitrateUnknown) {
        final bitrate = _resolveCurrentBitrateBps();
        if (bitrate != null && bitrate > 0) {
          _cellPillBitrateUnknown = false;
          _cellPillText = formatMobileNetworkPillText(
            policy: _mobilePolicy,
            bitrateBps: bitrate,
          );
        }
      }
    });
    if (next.phase == PlaybackPhase.ended && _learning.state.hasLookupOpen) {
      _closeLookup(resumeIfPausedByLookup: false);
    }
    if (genChanged || itemChanged) {
      _clearNativeSubtitleSafeInsets();
    }
    if (genChanged) unawaited(_readNetworkWaiting());
    if (becameReady && widget.initialDemoState != null && !_demoStateApplied) {
      _demoTimer?.cancel();
      _demoTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) _applyDemoStateIfReady();
      });
    }
    _syncSubtitleCapture(forceReassert: becameReady || genChanged);
    _syncBackgroundIdleTimer();
    _syncSystemPlaybackState(forceMetadata: genChanged);
    if (genChanged && _lastNetwork == PhoneNetworkKind.cellular) {
      _showCellPill();
    }
    if (prevPhase != next.phase || becameReady || genChanged || lostDuration) {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _onTracksChanged() {
    if (!mounted) return;
    setState(() {});
    _syncSubtitleCapture();
  }

  void _onLearningChanged() {
    if (!mounted) return;
    _syncClipCaptureEnabled();
    final st = _learning.state;
    if (st.notice != null && st.noticeRevision != _lastLearningNoticeRev) {
      _lastLearningNoticeRev = st.noticeRevision;
      final msg = st.notice!;
      _learning.clearNotice();
      // Suppress Mac-specific auto-enter banner; surface real operation errors.
      if (msg.contains('失败') || msg.contains('无法') || msg.contains('不支持')) {
        _showToast(msg);
      }
    }
    if (_wasLookupOpen && !st.hasLookupOpen) {
      _lookupGeneration++;
      _pausedForLookupFromPlaying = false;
      _cancelCollectFade();
      if (_collectCapsuleKind == PhonePlayerCollectCapsuleKind.notAuthorized) {
        _clearCollectCapsule(notify: false);
      }
      _syncSystemPlaybackState();
    }
    _wasLookupOpen = st.hasLookupOpen;
    if (!st.hasLookupOpen && _lookupFadingOut) {
      _lookupFadingOut = false;
    }
    _syncSubtitleCapture();
    setState(() {});
  }

  void _syncClipCaptureEnabled({bool force = false}) {
    final want = _learning.state.enabled;
    if (!force && want == _lastClipCaptureEnabled) return;
    _lastClipCaptureEnabled = want;
    final cb = widget.onClipCaptureEnabledChanged;
    if (cb != null) unawaited(cb(want));
  }

  void _cancelCollectFade() {
    _collectFadeTimer?.cancel();
    _collectFadeTimer = null;
    _collectCloseTimer?.cancel();
    _collectCloseTimer = null;
    _lookupFadingOut = false;
  }

  void _clearCollectCapsule({bool notify = true}) {
    _collectCapsuleTimer?.cancel();
    _collectCapsuleTimer = null;
    void clear() {
      _collectCapsuleWord = null;
      _collectCapsuleKind = null;
    }
    if (notify && mounted) {
      setState(clear);
    } else {
      clear();
    }
  }

  void _handleTapSubtitleWord(String word, BilingualCue cue) {
    if (_inPip ||
        _locked ||
        _scrubbing ||
        _panel != _PhonePanelKind.none ||
        _snap.phase == PlaybackPhase.ended) {
      return;
    }
    if (!_learning.state.hasLookupOpen) {
      _pausedForLookupFromPlaying = _snap.phase == PlaybackPhase.playing;
    }
    _lookupGeneration++;
    _wasLookupOpen = true;
    _autoHideTimer?.cancel();
    _cancelCollectFade();
    _clearCollectCapsule(notify: false);
    setState(() {
      _controlsVisible = false;
      _panel = _PhonePanelKind.none;
      _gestureHud = const PhonePlayerGestureHudState();
      _lookupFadingOut = false;
    });
    _syncSystemPlaybackState();
    unawaited(_learning.lookupWordInCue(word, cue));
    unawaited(_prepareOriginalClipForCue(cue, word: word));
  }

  Future<void> _prepareOriginalClipForCue(
    BilingualCue cue, {
    required String word,
  }) async {
    final offset = _learning.state.subtitleOffset;
    final rawStart = cue.start + offset - const Duration(seconds: 1);
    final rawFullEnd = cue.end + offset + const Duration(seconds: 1);
    final duration = _snap.duration;
    final start = rawStart.isNegative ? Duration.zero : rawStart;
    final fullEnd =
        (duration != null && rawFullEnd > duration) ? duration : rawFullEnd;
    final clampToPause =
        _snap.phase == PlaybackPhase.paused || _learning.state.pauseOnLookup;
    final end = (clampToPause && _snap.position < fullEnd)
        ? _snap.position
        : fullEnd;

    if (_capturedClipCueId == cue.id &&
        _capturedClipBytes != null &&
        _capturedClipBytes!.isNotEmpty &&
        _capturedClipEnd != null &&
        end <= _capturedClipEnd!) {
      return;
    }
    final serial = ++_clipCaptureSerial;
    if (mounted) {
      setState(() {
        _capturedClipBytes = null;
        _capturedClipCueId = cue.id;
        _capturedClipEnd = null;
      });
    }
    if (end - start < const Duration(milliseconds: 500)) {
      return;
    }
    Uint8List? bytes;
    final capturer = widget.clipCapturer;
    if (capturer != null) {
      try {
        bytes = await capturer.capture(start: start, end: end);
      } catch (_) {
        bytes = null;
      }
    }
    if (!mounted || serial != _clipCaptureSerial) return;
    if (bytes == null || bytes.isEmpty) {
      // Fallback: only reuse a saved clip if it belongs to this exact item
      // and this exact subtitle sentence; otherwise keep the button disabled.
      final svc = widget.services.learning;
      if (svc != null && svc is VocabSyncCapability) {
        final existing = svc.findWord(word, itemId: _snap.target.itemId);
        final sameSentence = existing != null &&
            existing.itemId == _snap.target.itemId &&
            existing.sentenceForeign.trim() == cue.foreignText.trim();
        final clipName = sameSentence ? existing.clip : null;
        if (clipName != null && clipName.isNotEmpty) {
          try {
            bytes = await (svc as VocabSyncCapability).readClip(clipName);
          } catch (_) {
            bytes = null;
          }
        }
      }
    }
    if (!mounted || serial != _clipCaptureSerial) return;
    if (bytes != null && bytes.isNotEmpty) {
      setState(() {
        _capturedClipBytes = bytes;
        _capturedClipCueId = cue.id;
        _capturedClipEnd = end;
      });
    }
  }

  Future<void> _handlePlayOriginalClip() async {
    final bytes = _capturedClipBytes;
    if (bytes == null || bytes.isEmpty) return;
    setState(() => _playingOriginalClip = true);
    try {
      await _clipAudioPlayer.play(bytes);
    } finally {
      if (mounted) setState(() => _playingOriginalClip = false);
    }
  }

  ValueListenable<AnkiPushState>? _activeAnkiStateListenable() =>
      widget.ankiPushState ?? AnkiPushService.active.value?.state;

  PhonePlayerCollectCapsuleKind _capsuleKindFromState(AnkiPushState st) {
    return switch (st.availability) {
      AnkiAvailability.available =>
        (st.lastError != null && st.lastError!.isNotEmpty)
            ? PhonePlayerCollectCapsuleKind.pushFailed
            : PhonePlayerCollectCapsuleKind.pushed,
      AnkiAvailability.notAuthorized =>
        PhonePlayerCollectCapsuleKind.notAuthorized,
      AnkiAvailability.notInstalled =>
        PhonePlayerCollectCapsuleKind.notInstalled,
      AnkiAvailability.needsSetup => PhonePlayerCollectCapsuleKind.needsSetup,
      null => PhonePlayerCollectCapsuleKind.pushDeferred,
    };
  }

  Future<PhonePlayerCollectCapsuleKind> _awaitPushOutcome(
    _AnkiPushRoundObserver? observer,
  ) async {
    final listenable = _activeAnkiStateListenable();
    if (listenable == null || observer == null) {
      return PhonePlayerCollectCapsuleKind.savedLocal;
    }
    final initial = listenable.value;
    if (initial.availability != null &&
        initial.availability != AnkiAvailability.available) {
      return _capsuleKindFromState(initial);
    }
    final completed = await observer.wait(widget.ankiPushOutcomeTimeout);
    if (!completed) {
      final latest = listenable.value;
      if (latest.availability != null &&
          latest.availability != AnkiAvailability.available) {
        return _capsuleKindFromState(latest);
      }
      return PhonePlayerCollectCapsuleKind.pushDeferred;
    }
    return _capsuleKindFromState(listenable.value);
  }

  void _showCollectCapsule(String word, PhonePlayerCollectCapsuleKind kind) {
    _collectCapsuleTimer?.cancel();
    _collectCapsuleTimer = null;
    setState(() {
      _collectCapsuleWord = word;
      _collectCapsuleKind = kind;
    });
    // Keep the "not authorized" capsule visible while the lookup card stays
    // open so the user does not lose the "授权" action before tapping it.
    if (kind == PhonePlayerCollectCapsuleKind.notAuthorized) return;
    final duration = kind == PhonePlayerCollectCapsuleKind.needsSetup
        ? const Duration(seconds: 4)
        : widget.collectCapsuleDuration;
    _collectCapsuleTimer = Timer(duration, () {
      if (mounted) _clearCollectCapsule();
    });
  }

  void _scheduleLookupFadeAndClose(int gen) {
    _cancelCollectFade();
    _collectFadeTimer = Timer(widget.collectFadeDelay, () {
      if (!mounted || gen != _lookupGeneration || !_learning.state.hasLookupOpen) {
        return;
      }
      setState(() => _lookupFadingOut = true);
      _collectCloseTimer = Timer(const Duration(milliseconds: 320), () {
        if (!mounted ||
            gen != _lookupGeneration ||
            !_learning.state.hasLookupOpen) {
          return;
        }
        _closeLookup(resumeIfPausedByLookup: true);
      });
    });
  }

  Future<void> _handleCollectWord() async {
    final st = _learning.state;
    final word = st.selectedWord;
    if (word == null || word.isEmpty || st.savingWord) return;
    final gen = _lookupGeneration;
    final wasSaved = _learning.isWordSaved(word, currentItemOnly: true);
    await _learning.saveCurrentWord();
    if (!mounted || gen != _lookupGeneration || !_learning.state.hasLookupOpen) {
      return;
    }
    final nowSaved = _learning.isWordSaved(word, currentItemOnly: true);
    if (wasSaved && !nowSaved) {
      _cancelCollectFade();
      _clearCollectCapsule();
      return;
    }
    if (!nowSaved) return;
    final listenable = _activeAnkiStateListenable();
    final observer =
        listenable != null ? _AnkiPushRoundObserver(listenable) : null;
    try {
      final kind = await _awaitPushOutcome(observer);
      if (!mounted || gen != _lookupGeneration || !_learning.state.hasLookupOpen) {
        return;
      }
      _showCollectCapsule(word, kind);
      if (kind != PhonePlayerCollectCapsuleKind.notAuthorized) {
        _scheduleLookupFadeAndClose(gen);
      }
    } finally {
      observer?.dispose();
    }
  }

  Future<void> _handleAuthorizeAnki() async {
    final request =
        widget.onRequestAnkiPermission ??
        AnkiPushService.active.value?.requestPermission;
    if (request == null) return;
    final gen = _lookupGeneration;
    final word = _collectCapsuleWord ?? _learning.state.selectedWord ?? '';
    final listenable = _activeAnkiStateListenable();
    final observer =
        listenable != null ? _AnkiPushRoundObserver(listenable) : null;
    try {
      AnkiAvailability availability;
      try {
        availability = await request();
      } catch (_) {
        return;
      }
      if (!mounted || gen != _lookupGeneration || !_learning.state.hasLookupOpen) {
        return;
      }
      if (availability == AnkiAvailability.available) {
        final kind = await _awaitPushOutcome(observer);
        if (!mounted ||
            gen != _lookupGeneration ||
            !_learning.state.hasLookupOpen) {
          return;
        }
        if (word.isNotEmpty) {
          _showCollectCapsule(word, kind);
        } else {
          _clearCollectCapsule();
        }
        if (kind != PhonePlayerCollectCapsuleKind.notAuthorized) {
          _scheduleLookupFadeAndClose(gen);
        }
      } else if (availability == AnkiAvailability.needsSetup &&
          word.isNotEmpty) {
        _showCollectCapsule(word, PhonePlayerCollectCapsuleKind.needsSetup);
      }
    } finally {
      observer?.dispose();
    }
  }

  void _closeLookup({bool resumeIfPausedByLookup = true}) {
    _lookupGeneration++;
    _wasLookupOpen = false;
    _pausedForLookupFromPlaying = false;
    _cancelCollectFade();
    if (_collectCapsuleKind == PhonePlayerCollectCapsuleKind.notAuthorized) {
      _clearCollectCapsule(notify: false);
    }
    _clipCaptureSerial++;
    _capturedClipBytes = null;
    _capturedClipCueId = null;
    _capturedClipEnd = null;
    _playingOriginalClip = false;
    unawaited(_clipAudioPlayer.stop());
    _learning.closeLookup(resumeIfPausedByLookup: resumeIfPausedByLookup);
    if (mounted) setState(() {});
  }

  PhonePlayerLookupCardData _buildLookupCardData(LearningState st) {
    final word = st.selectedWord ?? '';
    final res = st.wordResult;
    final meaning = res == null
        ? ''
        : res.isFastLocal
            ? [
                res.contextMeaning,
                res.commonMeaning,
              ].where((m) => m.trim().isNotEmpty).toSet().join('\n')
            : (res.contextMeaning.isNotEmpty
                  ? res.contextMeaning
                  : res.commonMeaning);
    final examTags = res == null
        ? const <String>[]
        : [
            for (final tag in ExamTag.values)
              if (res.examTags.contains(tag)) tag.label,
          ];
    final aiContext = st.aiSupplement?.contextMeaning.trim() ?? '';
    final cueTranslation = st.selectedCue?.translation?.trim() ?? '';
    final nonLocalContext =
        (res != null && !res.isFastLocal && res.commonMeaning.isNotEmpty)
            ? res.contextMeaning.trim()
            : '';
    final sentenceMeaning = aiContext.isNotEmpty
        ? aiContext
        : (cueTranslation.isNotEmpty ? cueTranslation : nonLocalContext);
    final aiNote = sentenceMeaning.isNotEmpty
        ? ''
        : (st.aiSupplementLoading
              ? 'AI 补充中…'
              : (st.aiSupplementNote?.trim() ?? ''));
    final collected =
        word.isNotEmpty && _learning.isWordSaved(word, currentItemOnly: true);

    return PhonePlayerLookupCardData(
      word: word,
      phonetic: res?.phonetic ?? '',
      partOfSpeech: res?.partOfSpeech ?? '',
      meaning: meaning,
      examTags: examTags,
      sentenceMeaning: sentenceMeaning,
      aiNote: aiNote,
      loading: st.lookupLoading,
      error: st.lookupError,
      collected: collected,
      saving: st.savingWord,
      hasOriginalClip:
          _capturedClipBytes != null && _capturedClipBytes!.isNotEmpty,
      playingOriginalClip: _playingOriginalClip,
      cardOpacity: _lookupFadingOut ? 0.45 : 1.0,
    );
  }

  void _onFlowChanged() {
    if (!mounted) return;
    final replacement = _flow.takeReplacementTarget();
    if (replacement != null) {
      if (!_ensureMobilePlaybackPermitted()) return;
      if (_permit.allowedOnceForSession) {
        PhoneMobilePlaybackPermit.armPendingLaunchGrant(
          replacement.itemId,
          now: _now(),
        );
      }
      final replaced =
          EvPlayer.replaceActiveTarget(context, widget.session, replacement);
      if (!replaced) {
        Navigator.maybeOf(context)?.pop<PlayTarget>(replacement);
      }
      return;
    }
    _syncCreditsTimer();
    _syncSystemPlaybackState();
    if (_cellPillText != null && _cellPillBitrateUnknown) {
      final bitrate = _resolveCurrentBitrateBps();
      if (bitrate != null && bitrate > 0) {
        _cellPillBitrateUnknown = false;
        _cellPillText = formatMobileNetworkPillText(
          policy: _mobilePolicy,
          bitrateBps: bitrate,
        );
      }
    }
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

  /// ASS keeps its authored styling, so the native layer draws it. Embedded ASS
  /// also reports no cue text, which would leave a Flutter line empty.
  ///
  /// Flutter only takes over when it has the text and a reason to: word lookup
  /// or masking in learning mode, or two tracks stacked as one group.
  bool _nativeDrawsSelectedAss(SubtitleSnapshot? sub) {
    final selId = _snap.selectedSubtitleId;
    final fmt = _snap.subtitleTracks
            .where((t) => t.id == selId)
            .firstOrNull
            ?.format
            ?.trim()
            .toLowerCase() ??
        '';
    if (fmt != 'ass' && fmt != 'ssa' && !fmt.endsWith('/x-ssa')) return false;
    final hasText = sub != null &&
        sub.generation == _snap.generation &&
        sub.selectedTrackId == selId &&
        (sub.cues?.isNotEmpty ?? false);
    // Without text the translation cannot be told apart, so the native layer
    // keeps drawing the whole line rather than leaving the screen empty.
    if (!hasText) return _subtitleMask != LearningMaskMode.blind;
    if (_learning.enabled && _learning.hasCues) return false;
    return _subtitleMask == LearningMaskMode.bilingual &&
        !(_snap.secondarySubtitleId?.isNotEmpty ?? false);
  }

  /// The mask in force right now: none while learning is off or peeking.
  LearningMaskMode get _subtitleMask =>
      widget.services.learning == null ||
              !_learning.enabled ||
              _learning.peeking
          ? LearningMaskMode.bilingual
          : _learning.maskMode;

  void _syncSubtitleCapture({bool forceReassert = false}) {
    final sub = _tracks.state.subtitleSnapshot;
    _customTextSubtitleActive =
        _isSelectedTextSubtitle(_snap, sub) && !_nativeDrawsSelectedAss(sub);
    // Blind listening hides picture subtitles too, which Flutter never draws.
    final wantCapture = _customTextSubtitleActive ||
        (_subtitleMask == LearningMaskMode.blind &&
            (_snap.selectedSubtitleId?.isNotEmpty ?? false));
    final trackChanged = _snap.selectedSubtitleId != _lastCapturedSubtitleId;
    if (wantCapture == _captureActive &&
        !forceReassert &&
        !trackChanged) {
      return;
    }
    final shouldReassert =
        wantCapture && _captureActive && (forceReassert || trackChanged);
    _captureActive = wantCapture;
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
        if (_ensureMobilePlaybackPermitted()) {
          unawaited(_flow.creditsElapsed(run, _creditsElapsed));
        }
      }
      setState(() {});
    });
  }

  void _scheduleAutoHideIfNeeded() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (widget.initialDemoState != null ||
        !_controlsVisible ||
        _locked ||
        _scrubbing ||
        _panel != _PhonePanelKind.none ||
        _snap.phase != PlaybackPhase.playing) {
      return;
    }
    _autoHideTimer = Timer(widget.controlsAutoHideDelay, () {
      _autoHideTimer = null;
      if (!mounted) return;
      if (_panel == _PhonePanelKind.none &&
          !_scrubbing &&
          _snap.phase == PlaybackPhase.playing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _startLockHintTimer() {
    _lockHintTimer?.cancel();
    _lockHintTimer = Timer(const Duration(milliseconds: 2500), () {
      _lockHintTimer = null;
      if (mounted) setState(() => _lockHintVisible = false);
    });
  }

  Rect? _currentProgressBarRect() {
    if (!_controlsVisible || _locked || _scrubbing || _panel != _PhonePanelKind.none) {
      return null;
    }
    final ctx = _progressBarKey.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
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
      _canRevertLastTap = false;
      setState(() => _panel = _PhonePanelKind.none);
      _scheduleAutoHideIfNeeded();
      return;
    }
    if (_locked) {
      final wasVisible = _lockHintVisible;
      _lockHintBeforeLastTap = wasVisible;
      _canRevertLastTap = true;
      if (!wasVisible) {
        _startLockHintTimer();
      }
      setState(() => _lockHintVisible = !wasVisible);
      return;
    }
    final wasVisible = _controlsVisible;
    _controlsBeforeLastTap = wasVisible;
    _canRevertLastTap = true;
    if (!wasVisible) {
      setState(() => _controlsVisible = true);
      _scheduleAutoHideIfNeeded();
    } else {
      // Keep existing _autoHideTimer running so a double-tap revert within
      // the remaining deadline does not reset the countdown.
      setState(() => _controlsVisible = false);
    }
  }

  void _revertScreenTap() {
    if (!_canRevertLastTap || _scrubbing) return;
    _canRevertLastTap = false;
    if (_locked) {
      if (_lockHintVisible != _lockHintBeforeLastTap) {
        if (!_lockHintBeforeLastTap) {
          _lockHintTimer?.cancel();
          _lockHintTimer = null;
        } else if (_lockHintTimer == null || !_lockHintTimer!.isActive) {
          // Original timer expired during the double-tap: ensure a timer
          // exists whenever the final state is visible.
          _startLockHintTimer();
        }
        setState(() => _lockHintVisible = _lockHintBeforeLastTap);
      }
      return;
    }
    if (_controlsVisible != _controlsBeforeLastTap) {
      if (!_controlsBeforeLastTap) {
        _autoHideTimer?.cancel();
        _autoHideTimer = null;
      }
      setState(() {
        _controlsVisible = _controlsBeforeLastTap;
        _osdTarget = _controlsVisible;
        _osdCtrl.value = _controlsVisible ? 1.0 : 0.0;
      });
      // Auto-hide looks at the final visible state: if controls end up visible
      // and the prior timer already expired across the double-tap, re-arm it.
      if (_controlsVisible &&
          (_autoHideTimer == null || !_autoHideTimer!.isActive)) {
        _scheduleAutoHideIfNeeded();
      }
    }
  }

  void _toggleLock(bool lock) {
    _canRevertLastTap = false;
    _lockHintTimer?.cancel();
    _lockHintTimer = null;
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
      _autoHideTimer = null;
      _startLockHintTimer();
    } else {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _openPanel(_PhonePanelKind kind) {
    _canRevertLastTap = false;
    _autoHideTimer?.cancel();
    final nextPanel = _panel == kind ? _PhonePanelKind.none : kind;
    if (nextPanel != _PhonePanelKind.none) {
      _cancelScrub(notify: false);
    }
    if (nextPanel == _PhonePanelKind.episodes) {
      unawaited(_flow.loadEpisodes());
    } else if (nextPanel == _PhonePanelKind.people) {
      unawaited(_flow.loadCast());
    } else if (nextPanel == _PhonePanelKind.speed) {
      if (!_isOffline) unawaited(_flow.loadDetail());
    } else if (nextPanel == _PhonePanelKind.learningPanel) {
      unawaited(_learning.loadVocab());
    }
    setState(() {
      _panel = nextPanel;
      if (_panel == _PhonePanelKind.learningPanel) {
        // G6: side panel hides the control bar and shifts subtitles left.
        _controlsVisible = false;
      } else if (_panel != _PhonePanelKind.none) {
        // Drawers & popups keep the bottom control bar visible underneath.
        _controlsVisible = true;
      }
    });
    if (_panel == _PhonePanelKind.none) {
      _scheduleAutoHideIfNeeded();
    }
  }

  void _applyDemoStateIfReady() {
    if (_demoStateApplied) return;
    final state = widget.initialDemoState?.trim().toLowerCase();
    if (state == null || state.isEmpty) return;
    _demoStateApplied = true;
    switch (state) {
      case 'controls':
        setState(() {
          _controlsVisible = true;
          _panel = _PhonePanelKind.none;
        });
      case 'pause':
        unawaited(widget.session.pause());
        setState(() {
          _controlsVisible = true;
          _panel = _PhonePanelKind.none;
        });
      case 'episodes':
        _openPanel(_PhonePanelKind.episodes);
      case 'chapters':
        _openPanel(_PhonePanelKind.chapters);
      case 'people':
        _openPanel(_PhonePanelKind.people);
      case 'subtitles':
        _openPanel(_PhonePanelKind.subtitles);
      case 'audio':
        _openPanel(_PhonePanelKind.audio);
      case 'speed':
        _openPanel(_PhonePanelKind.speed);
      case 'learning':
        _openPanel(_PhonePanelKind.learningPanel);
      case 'seek':
        final dur = _snap.duration ?? const Duration(minutes: 45);
        final target = dur.inSeconds > 300
            ? Duration(seconds: (dur.inSeconds * 0.45).round())
            : _snap.position + const Duration(seconds: 60);
        _beginScrub(target);
      case 'lock':
        _toggleLock(true);
        _lockHintTimer?.cancel();
      case 'credits':
        setState(() {
          _controlsVisible = false;
          _panel = _PhonePanelKind.none;
          _demoCreditsForced = true;
        });
    }
  }

  void _handleBarButtonTap(PlayerBarButton button) {
    _touchControls();
    switch (button.id) {
      case PlayerBarButtonId.playPause:
        _togglePlaybackIntent();
      case PlayerBarButtonId.nextEpisode:
        if (!_ensureMobilePlaybackPermitted()) return;
        unawaited(_flow.playNext());
      case PlayerBarButtonId.episodes:
        _openPanel(_PhonePanelKind.episodes);
      case PlayerBarButtonId.chapters:
        _openPanel(_PhonePanelKind.chapters);
      case PlayerBarButtonId.people:
        _openPanel(_PhonePanelKind.people);
      case PlayerBarButtonId.more:
        setState(() => _moreExpanded = !_moreExpanded);
      case PlayerBarButtonId.learning:
        if (_learningUiMode) {
          _openPanel(_PhonePanelKind.learningMenu);
        } else {
          _openPanel(_PhonePanelKind.learningPanel);
        }
      case PlayerBarButtonId.learningAutoPause:
        _learning.toggleAutoPause();
      case PlayerBarButtonId.learningMask:
        _learning.cycleMaskMode();
      case PlayerBarButtonId.learningPeek:
        _learning.togglePeeking();
      case PlayerBarButtonId.learningVocab:
        _openPanel(_PhonePanelKind.learningPanel);
      case PlayerBarButtonId.speed:
        _openPanel(_PhonePanelKind.speed);
      case PlayerBarButtonId.subtitles:
        _openPanel(_PhonePanelKind.subtitles);
      case PlayerBarButtonId.audio:
        _openPanel(_PhonePanelKind.audio);
      case PlayerBarButtonId.pictureInPicture:
        unawaited(_enterPipManually());
      default:
        break;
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
    _clearNativeSubtitleSafeInsets();
    final nav = _playerNavigator ?? (mounted ? Navigator.maybeOf(context) : null);
    final route = _playerRoute;
    if (nav == null || !nav.mounted || route == null || !route.isActive) {
      return;
    }
    var passedPlayer = false;
    nav.popUntil((r) {
      if (passedPlayer) return true;
      if (identical(r, route)) {
        passedPlayer = true;
        return false;
      }
      return false;
    });
  }

  bool _handleBack() {
    if (_mobileGateOpen) {
      setState(() {
        _wifiAskOpen = false;
        _mobileBlockedOpen = false;
      });
      _exitPlayer();
      return true;
    }
    if (_learning.state.hasLookupOpen) {
      _closeLookup(resumeIfPausedByLookup: true);
      return true;
    }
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
      _scheduleAutoHideIfNeeded();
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

  /// How much the player must hold before it starts, and before it resumes
  /// after a stall (Media3's defaults, which the native side keeps).
  static const int _startBufferMs = 1000;
  static const int _resumeBufferMs = 2000;

  /// Share of the needed buffer that has arrived; 100 means the data is there
  /// and only the decoder is still starting.
  int? _bufferPercent() {
    final dur = _snap.duration;
    // While the next title is looked up, the numbers are still the last one's.
    if (dur == null ||
        dur.inMilliseconds <= 0 ||
        _snap.phase == PlaybackPhase.preparing) {
      return null;
    }
    // Opening mid-film, the position stays at zero until the first seek lands.
    final from = _hasFirstFrame || _snap.position > Duration.zero
        ? _snap.position
        : (_snap.target.startAt ?? Duration.zero);
    final ahead = (_snap.bufferedUntil - from).inMilliseconds;
    final needed = math.min(
      _hasFirstFrame ? _resumeBufferMs : _startBufferMs,
      math.max(1, (dur - from).inMilliseconds),
    );
    return (ahead / needed * 100).clamp(0, 100).round();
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

  String? _episodeMetaText() {
    final item = _snap.item;
    if (item == null || item.kind != MediaKind.episode) return null;
    final code = item.seasonNumber != null && item.episodeNumber != null
        ? 'S${item.seasonNumber}E${item.episodeNumber}'
        : (item.episodeNumber != null ? 'E${item.episodeNumber}' : null);
    final parts = <String>[
      ?code,
      if (item.title.isNotEmpty) item.title,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  String _episodesButtonLabel() {
    final item = _snap.item;
    if (item != null &&
        item.seasonNumber != null &&
        item.episodeNumber != null) {
      return 'S${item.seasonNumber}E${item.episodeNumber}';
    }
    if (item?.episodeNumber != null) return 'E${item!.episodeNumber}';
    return '选集';
  }

  String? _chaptersButtonLabel(PlayerFlowState flowState) {
    if (flowState.chapters.isEmpty) return null;
    final idx =
        flowState.activeChapterIndex >= 0 ? flowState.activeChapterIndex + 1 : 1;
    return '$idx/${flowState.chapters.length}';
  }

  String _subtitleButtonLabel(PlayerTracksState st) {
    if (st.subtitlesOff) return '关闭';
    final sel = st.subtitleRows.where((r) => r.selected).firstOrNull;
    if (sel == null) return '字幕';
    return formatChineseSubtitleLanguage(sel.title.baseTitle);
  }

  String _audioButtonLabel(PlayerTracksState st) {
    final sel = st.audioRows.where((r) => r.selected).firstOrNull;
    if (sel == null) return '音轨';
    final lang = formatChineseSubtitleLanguage(sel.title.baseTitle);
    final layout = sel.track.layout?.trim();
    if (layout != null && layout.isNotEmpty) return '$lang $layout';
    return lang;
  }

  List<PhonePlayerBarButtonData> _mapBarButtons(
    List<PlayerBarButton> source, {
    required List<PlayerBarButton> folded,
    required bool isPlaying,
    required bool learningMode,
    required PlayerBarButtonId? highlighted,
    required Set<PlayerBarButtonId> activeIds,
    required PlayerFlowState flowState,
    required PlayerTracksState tracksState,
    required int vocabCount,
  }) {
    final flat = <PlayerBarButton>[];
    for (final b in source) {
      if (b.id == PlayerBarButtonId.more && _moreExpanded) {
        flat.addAll(folded);
      } else {
        flat.add(b);
      }
    }
    return [
      for (final btn in flat)
        PhonePlayerBarButtonData(
          key: switch (btn.id) {
            PlayerBarButtonId.playPause =>
              const Key('phone_player_bar_play_pause'),
            PlayerBarButtonId.nextEpisode =>
              const Key('phone_player_next_episode_bar'),
            PlayerBarButtonId.episodes => const Key('phone_player_episodes'),
            PlayerBarButtonId.chapters => const Key('phone_player_chapters'),
            PlayerBarButtonId.people => const Key('phone_player_people'),
            PlayerBarButtonId.more => const Key('phone_player_bar_more'),
            PlayerBarButtonId.learning => const Key('phone_player_learning'),
            PlayerBarButtonId.learningAutoPause =>
              const Key('phone_player_learning_autopause'),
            PlayerBarButtonId.learningMask =>
              const Key('phone_player_learning_mask'),
            PlayerBarButtonId.learningPeek =>
              const Key('phone_player_learning_peek'),
            PlayerBarButtonId.learningVocab =>
              const Key('phone_player_learning_vocab'),
            PlayerBarButtonId.speed => const Key('phone_player_speed'),
            PlayerBarButtonId.subtitles => const Key('phone_player_cc'),
            PlayerBarButtonId.audio => const Key('phone_player_audio'),
            PlayerBarButtonId.pictureInPicture => const Key('phone_player_pip'),
            _ => Key('phone_player_btn_${btn.id.name}'),
          },
          icon: switch (btn.id) {
            PlayerBarButtonId.playPause =>
              isPlaying ? EvIcons.pause : EvIcons.play,
            PlayerBarButtonId.nextEpisode => EvIcons.next,
            PlayerBarButtonId.episodes => EvIcons.eps,
            PlayerBarButtonId.chapters => EvIcons.chapters,
            PlayerBarButtonId.people => EvIcons.users,
            PlayerBarButtonId.more => EvIcons.more,
            PlayerBarButtonId.learning => EvIcons.learn,
            PlayerBarButtonId.learningAutoPause => EvIcons.pauseCue,
            PlayerBarButtonId.learningMask => EvIcons.cc,
            PlayerBarButtonId.learningPeek => EvIcons.eye,
            PlayerBarButtonId.learningVocab => EvIcons.book,
            PlayerBarButtonId.speed => EvIcons.speed,
            PlayerBarButtonId.subtitles => EvIcons.cc,
            PlayerBarButtonId.audio => EvIcons.audio,
            PlayerBarButtonId.pictureInPicture => EvIcons.pipPhone,
            _ => EvIcons.more,
          },
          label: btn.showLabel
              ? switch (btn.id) {
                  PlayerBarButtonId.episodes => _episodesButtonLabel(),
                  PlayerBarButtonId.chapters =>
                    _chaptersButtonLabel(flowState),
                  PlayerBarButtonId.speed =>
                    formatSpeedLabel(_snap.playbackSpeed),
                  PlayerBarButtonId.subtitles =>
                    _subtitleButtonLabel(tracksState),
                  PlayerBarButtonId.audio => _audioButtonLabel(tracksState),
                  PlayerBarButtonId.learningVocab =>
                    vocabCount > 0 ? '$vocabCount' : null,
                  _ => null,
                }
              : null,
          semanticLabel: switch (btn.id) {
            PlayerBarButtonId.playPause => isPlaying ? '暂停' : '播放',
            PlayerBarButtonId.nextEpisode => '下一集',
            PlayerBarButtonId.episodes => '选集',
            PlayerBarButtonId.chapters => '章节',
            PlayerBarButtonId.people => '人物',
            PlayerBarButtonId.more => '更多',
            PlayerBarButtonId.learning => '外语学习',
            PlayerBarButtonId.learningAutoPause => '句末暂停',
            PlayerBarButtonId.learningMask => '字幕遮罩',
            PlayerBarButtonId.learningPeek => '偷看译文',
            PlayerBarButtonId.learningVocab => '本片生词',
            PlayerBarButtonId.speed =>
              '倍速 ${formatSpeedLabel(_snap.playbackSpeed)}',
            PlayerBarButtonId.subtitles => '字幕',
            PlayerBarButtonId.audio => '音轨',
            PlayerBarButtonId.pictureInPicture => '画中画',
            _ => btn.id.name,
          },
          primary: btn.id == PlayerBarButtonId.playPause,
          highlighted: highlighted == btn.id,
          active: activeIds.contains(btn.id),
          onTap: () => _handleBarButtonTap(btn),
        ),
    ];
  }

  PlayerBarButtonId? _highlightedBarButton() => switch (_panel) {
        _PhonePanelKind.episodes => PlayerBarButtonId.episodes,
        _PhonePanelKind.chapters => PlayerBarButtonId.chapters,
        _PhonePanelKind.people => PlayerBarButtonId.people,
        _PhonePanelKind.subtitles => PlayerBarButtonId.subtitles,
        _PhonePanelKind.audio => PlayerBarButtonId.audio,
        _PhonePanelKind.speed => PlayerBarButtonId.speed,
        _PhonePanelKind.learningMenu ||
        _PhonePanelKind.learningPanel =>
          PlayerBarButtonId.learning,
        _PhonePanelKind.none => null,
      };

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
    final learningState = _learning.state;
    final duration = _snap.duration ?? Duration.zero;
    final title = _titleText();
    final episodeMeta = _episodeMetaText();
    final logo = resolveLogoProvider(widget.art) ??
        resolveLogoProvider(_snap.item?.art) ??
        resolveLogoProvider(flowState.detail?.card.art);
    final backdrop = resolveBackdropProvider(widget.art) ??
        resolveBackdropProvider(_snap.item?.art) ??
        resolveBackdropProvider(flowState.detail?.card.art);
    final isFailed = !_sessionClosedForWifiAsk && _snap.phase == PlaybackPhase.failed;
    final isBuffering = !_sessionClosedForWifiAsk &&
        (_snap.phase == PlaybackPhase.preparing ||
            _snap.phase == PlaybackPhase.opening ||
            _snap.phase == PlaybackPhase.buffering);
    final panelOpen = _panel != _PhonePanelKind.none;
    final sidePanelOpen = _panel == _PhonePanelKind.learningPanel;
    final lookupOpen = learningState.hasLookupOpen &&
        !_inPip &&
        !isFailed &&
        _snap.phase != PlaybackPhase.ended &&
        !_sessionClosedForWifiAsk &&
        !_mobileGateOpen;

    final showSkipIntro = flowState.showSkipIntro(
      openingDone: _hasFirstFrame,
      blocked: _locked || panelOpen || lookupOpen || _scrubbing || isFailed,
    );
    final showCreditsNext = (_demoCreditsForced ||
            (flowState.creditsActive && !flowState.creditsHandled)) &&
        !_locked &&
        !panelOpen &&
        !lookupOpen &&
        !_scrubbing &&
        !isFailed;
    final creditsSecondsLeft = _demoCreditsForced
        ? 3
        : (PlayerFlowLogic.creditsCountdown.inSeconds -
                _creditsElapsed.inSeconds)
            .clamp(0, PlayerFlowLogic.creditsCountdown.inSeconds);
    final creditsProgress = _demoCreditsForced
        ? 0.4
        : (_creditsElapsed.inMilliseconds /
                PlayerFlowLogic.creditsCountdown.inMilliseconds)
            .clamp(0.0, 1.0);

    final mediaKind = _snap.item?.kind ??
        (flowState.hasEpisodes ? MediaKind.episode : MediaKind.movie);
    final hasNextEpisode = flowState.playback.nextEpisode != null;
    final barButtons = playerBarButtons(
      kind: mediaKind,
      hasNextEpisode: hasNextEpisode,
      hasChapters: flowState.chapters.isNotEmpty,
      hasPeople: !_isOffline && (flowState.hasPeople || flowState.detail == null),
      isAnime: false,
      anime4kAvailable: false,
      size: PlayerBarSize.phone,
      learningMode: _learningUiMode,
      pictureInPictureSupported: true,
    );
    final activeBarIds = <PlayerBarButtonId>{
      if ((_snap.playbackSpeed - 1.0).abs() >= 0.01) PlayerBarButtonId.speed,
      if (_learningUiMode) PlayerBarButtonId.learning,
      if (learningState.autoPause) PlayerBarButtonId.learningAutoPause,
      if (learningState.peeking) PlayerBarButtonId.learningPeek,
    };

    final subTexts = PhonePlayerSubtitleLayer.resolveTexts(
      playback: _snap,
      subtitleSnapshot: tracksState.subtitleSnapshot,
      customTextActive: _customTextSubtitleActive,
    );
    final activeLearningCue =
        (widget.services.learning != null && learningState.enabled)
            ? (lookupOpen
                  ? (learningState.selectedCue ?? learningState.displayCue)
                  : learningState.displayCue)
            : null;
    // A second track alone also yields learning cues; they must not be drawn on
    // top of an ASS line that the native layer is showing.
    final useLearningCue = activeLearningCue != null &&
        !_nativeDrawsSelectedAss(tracksState.subtitleSnapshot) &&
        activeLearningCue.foreignText.trim().isNotEmpty;
    // An open lookup reveals its own sentence, or its words could not be tapped.
    final mask = _subtitleMask;
    final masked = mask != LearningMaskMode.bilingual;
    final showForeignLine = switch (mask) {
      LearningMaskMode.bilingual => true,
      // A track that yields no learning cues at all (Chinese only, or mislabeled
      // as Chinese) has no foreign line to single out, so it stays visible.
      LearningMaskMode.foreignOnly => useLearningCue || !learningState.hasCues,
      LearningMaskMode.blind => useLearningCue && lookupOpen,
    };
    final subtitlePrimary = !showForeignLine
        ? null
        : (useLearningCue
              ? activeLearningCue.foreignText.trim()
              : subTexts.primary);
    final learningTranslation = activeLearningCue?.translation?.trim();
    final subtitleSecondary = masked
        ? null
        : useLearningCue
        ? ((learningTranslation != null && learningTranslation.isNotEmpty)
              ? learningTranslation
              : (subTexts.secondary != null &&
                        subTexts.secondary != subtitlePrimary
                    ? subTexts.secondary
                    : null))
        : subTexts.secondary;
    final canTapSubtitleWords = useLearningCue &&
        showForeignLine &&
        !_inPip &&
        !_locked &&
        !panelOpen &&
        !_scrubbing &&
        !isFailed &&
        !_mobileGateOpen;

    final detail = flowState.detail;
    final versions = _isOffline
        ? const <MediaVersion>[]
        : (detail?.versions ?? const <MediaVersion>[]);
    final resolvedVersionId = _flow.activeVersionId(detail: detail);

    final controlsWanted = _controlsVisible &&
        !_locked &&
        !sidePanelOpen &&
        !lookupOpen &&
        !_mobileGateOpen &&
        !isFailed &&
        _hasFirstFrame;
    final media = MediaQuery.of(context);
    final nativeSubtitleSafeInsets = (_inPip ||
            _exiting ||
            isFailed ||
            _sessionClosedForWifiAsk ||
            !_hasFirstFrame)
        ? EdgeInsets.zero
        : resolvePhonePlayerSubtitleSafeInsets(
            mediaPadding: media.padding,
            viewportWidth: media.size.width,
            controlsVisible: controlsWanted,
            panelOpen: sidePanelOpen,
            creditsOpen: showCreditsNext,
            lookupOpen: lookupOpen,
            compactPip: _inPip,
            forNative: true,
          );
    _syncNativeSubtitleSafeInsets(nativeSubtitleSafeInsets);
    if (controlsWanted != _osdTarget) {
      _osdTarget = controlsWanted;
      // The loading screen and the picture replace each other at a cut, and the
      // controls go with them: a fade here would hold back the first picture's
      // frames.
      if (PhoneMotion.isDisabled(context) || !_hasFirstFrame || _wasLoading) {
        _osdCtrl.value = controlsWanted ? 1.0 : 0.0;
      } else if (controlsWanted) {
        _osdCtrl.forward();
      } else {
        _osdCtrl.reverse();
      }
    }
    _wasLoading = !_hasFirstFrame;

    return PopScope(
      canPop: _panel == _PhonePanelKind.none &&
          !lookupOpen &&
          !_locked &&
          !_wifiAskOpen &&
          !_mobileBlockedOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: EvThemeScope(
        preferences: widget.services.preferences,
        themeMode: ThemeMode.cinema,
        sizeClass: EvSizeClass.phone,
        child: PhoneSystemUiRegion(
          hasDarkTopBackdrop: true,
          child: ColoredBox(
            key: const Key('phone_player_page'),
            color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Video surface (unmounted when session closed for Wi-Fi ask so
              // native Media3VideoView & MediaSession tear down immediately,
              // replaced by the U3-loading blurred episode backdrop + dark scrim)
              Positioned.fill(
                child: _sessionClosedForWifiAsk
                    ? PhonePlayerBlurredBackdrop(
                        key: const Key('phone_wifi_ask_backdrop'),
                        backdrop: backdrop,
                        dimAlpha: 0.55,
                      )
                    : widget.session.videoSurface(
                        key: const Key('phone_player_video_surface'),
                      ),
              ),

              // 2. Lookup backdrop dim & tap-outside-to-close scrim (below subtitles & lookup card)
              if (lookupOpen)
                Positioned.fill(
                  child: GestureDetector(
                    key: const Key('phone_lookup_dismiss_scrim'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _closeLookup(resumeIfPausedByLookup: true),
                    child: const Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.30)),
                        PhonePlayerScrim(opacity: 0.5),
                      ],
                    ),
                  ),
                ),

              // 3. Touch gesture layer (disabled while lookup card is open)
              if (!_inPip && !isFailed && !lookupOpen)
                Positioned.fill(
                  key: const Key('phone_player_gesture_slot'),
                  child: PhonePlayerGestureLayer(
                    key: _gestureLayer,
                    buffering: isBuffering,
                    locked: _locked,
                    scrubbing: _scrubbing,
                    panelOpen: _panel != _PhonePanelKind.none,
                    currentPosition: _snap.position,
                    duration: duration,
                    currentVolume: _volume,
                    volumeState: _volumeState,
                    readVolumeState: () => _volumeState,
                    currentBrightness: _brightness,
                    readBrightness: () => _brightness,
                    onTap: _handleScreenTap,
                    onRevertTap: _revertScreenTap,
                    onPointerDown: () => unawaited(_loadInitialLevels()),
                    progressBarRect: _currentProgressBarRect,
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
                    },
                    onVolumeStepChanged: (volState) {
                      _volumeState = volState;
                      _volume = volState.fraction;
                      unawaited(
                        widget.platformBridge.setVolumeIndex(
                          volState.current,
                          min: volState.min,
                          max: volState.max,
                        ),
                      );
                    },
                    onBrightnessChanged: (b) {
                      _brightness = b;
                      unawaited(widget.platformBridge.setBrightness(b));
                    },
                    onHudChanged: (hud) {
                      _hardwareVolumeHudTimer?.cancel();
                      setState(() => _gestureHud = hud);
                    },
                  ),
                ),

              // 4. Subtitle text layer (above gesture layer & lookup scrim so
              // foreign words can be tapped directly; still shown compact in PiP)
              if (!isFailed && !_sessionClosedForWifiAsk && !_scrubbing && _hasFirstFrame)
                PhonePlayerSubtitleLayer(
                  primaryText: subtitlePrimary,
                  secondaryText: subtitleSecondary,
                  panelOpen: !_inPip && sidePanelOpen,
                  creditsOpen: !_inPip && showCreditsNext,
                  lookupOpen: lookupOpen,
                  controlsVisible: !_inPip && controlsWanted,
                  compactPip: _inPip,
                  interactiveWords: canTapSubtitleWords,
                  highlightedWord: lookupOpen ? learningState.selectedWord : null,
                  onWordTap: canTapSubtitleWords
                      ? (w) => _handleTapSubtitleWord(w, activeLearningCue)
                      : null,
                ),

              // Everything below is hidden while in PiP window.
              if (!_inPip) ...[
                // 5. Gesture HUD (double-tap arc, volume/brightness bar) + seekfx
                if (!isFailed && !_scrubbing && !lookupOpen)
                  Positioned.fill(
                    child: PhonePlayerGestureHud(state: _gestureHud),
                  ),
                if (!isFailed && !_scrubbing)
                  Positioned.fill(
                    child: PhonePlayerSeekFxOverlay(
                      leftNonce: _seekFxLeftNonce,
                      rightNonce: _seekFxRightNonce,
                    ),
                  ),

                // 6. Buffering / loading overlay
                if (isBuffering &&
                    (!_hasFirstFrame || _loadingCardShown) &&
                    !isFailed &&
                    !_scrubbing)
                  Positioned.fill(
                    child: PhonePlayerLoadingOverlay(
                      title: title,
                      logo: logo,
                      bufferPercent: _bufferPercent(),
                      backdrop: backdrop,
                      showBackdrop: !_hasFirstFrame,
                      covered: panelOpen || lookupOpen || _mobileGateOpen,
                      onBack: _exitPlayer,
                    ),
                  ),

                // Keep the controls mounted when the buffering sibling changes.
                Positioned.fill(
                  key: const Key('phone_player_floating_overlay'),
                  child: PhonePlayerControlHitTest(
                    layer: _gestureLayer,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // 7. Controls overlay (single-instance AnimationController)
                        Positioned.fill(
                          key: const ValueKey('phone_player_controls_layer'),
                          child: IgnorePointer(
                            ignoring: !controlsWanted || _scrubbing,
                            child: AnimatedBuilder(
                              animation: _osdCtrl,
                              builder: (context, child) {
                                if (!controlsWanted && _osdCtrl.isDismissed) {
                                  return const SizedBox.shrink(
                                    key: ValueKey('phone_player_controls_hidden'),
                                  );
                                }
                                final curved = controlsWanted
                                    ? EvCurves.osd.transform(_osdCtrl.value)
                                    : EvCurves.soft.transform(_osdCtrl.value);
                                return Opacity(
                                  opacity: _scrubbing ? 0.0 : curved.clamp(0.0, 1.0),
                                  child: child,
                                );
                              },
                              child: KeyedSubtree(
                                key: const Key('phone_player_controls_slot'),
                                child: PhonePlayerControlsOverlay(
                                  title: title,
                                  logo: logo,
                                  episodeMeta: episodeMeta,
                                  isPlaying: _effectiveIsPlaying,
                                  position: _snap.position,
                                  duration: duration,
                                  bufferedUntil: _snap.bufferedUntil,
                                  leftButtons: _mapBarButtons(
                                    barButtons.left,
                                    folded: barButtons.folded,
                                    isPlaying: _effectiveIsPlaying,
                                    learningMode: _learningUiMode,
                                    highlighted: _highlightedBarButton(),
                                    activeIds: activeBarIds,
                                    flowState: flowState,
                                    tracksState: tracksState,
                                    vocabCount: learningState.vocab.length,
                                  ),
                                  rightButtons: _mapBarButtons(
                                    barButtons.right,
                                    folded: const [],
                                    isPlaying: _effectiveIsPlaying,
                                    learningMode: _learningUiMode,
                                    highlighted: _highlightedBarButton(),
                                    activeIds: activeBarIds,
                                    flowState: flowState,
                                    tracksState: tracksState,
                                    vocabCount: learningState.vocab.length,
                                  ),
                                  showCenterControls: !_learningUiMode &&
                                      !_scrubbing &&
                                      !panelOpen &&
                                      !showCreditsNext &&
                                      !_locked,
                                  loading: _loadingCardShown,
                                  chapters: flowState.chapters,
                                  introRange: _snap.introRange,
                                  showSkipIntro: showSkipIntro,
                                  progressBarKey: _progressBarKey,
                                  now: _now(),
                                  onBack: _exitPlayer,
                                  onLock: () => _toggleLock(true),
                                  onTogglePlayPause: () {
                                    _touchControls();
                                    _togglePlaybackIntent();
                                  },
                                  onSeekBack10: () {
                                    _touchControls();
                                    setState(() => _seekFxLeftNonce++);
                                    unawaited(
                                      widget.session.seekBy(const Duration(seconds: -10)),
                                    );
                                  },
                                  onSeekForward10: () {
                                    _touchControls();
                                    setState(() => _seekFxRightNonce++);
                                    unawaited(
                                      widget.session.seekBy(const Duration(seconds: 10)),
                                    );
                                  },
                                  onSkipIntro: () => unawaited(_flow.skipIntro()),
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
                        ),

                        // 7b. Floating skip-intro pill (when controls hidden) or credits next-episode card
                        if (!_mobileGateOpen && !isFailed && !isBuffering && _hasFirstFrame)
                          PhonePlayerFloatingPrompt(
                            showSkipIntro: !_controlsVisible && showSkipIntro,
                            showCreditsNext: showCreditsNext,
                            creditsSecondsLeft: creditsSecondsLeft,
                            creditsProgress: creditsProgress,
                            nextEpisode: flowState.playback.nextEpisode ??
                                (_demoCreditsForced ? _snap.item : null),
                            onSkipIntro: () => unawaited(_flow.skipIntro()),
                            onPlayNext: () {
                              if (_demoCreditsForced) {
                                setState(() => _demoCreditsForced = false);
                                return;
                              }
                              if (!_ensureMobilePlaybackPermitted()) return;
                              unawaited(
                                _flow.playNext(creditsRun: flowState.creditsRun),
                              );
                            },
                            onDismissCredits: () {
                              if (_demoCreditsForced) {
                                setState(() => _demoCreditsForced = false);
                                return;
                              }
                              unawaited(
                                _flow.dismissCreditsPrompt(
                                  creditsRun: flowState.creditsRun,
                                ),
                              );
                            },
                          ),

                        // 9. Lock-screen unlock button
                        if (_locked && !isFailed)
                          PhonePlayerLockOverlay(
                            visible: _lockHintVisible,
                            onUnlock: () => _toggleLock(false),
                          ),
                      ],
                    ),
                  ),
                ),

                // 8. Scrubbing preview overlay
                if (_scrubbing && !isFailed)
                  Positioned.fill(
                    child: PhonePlayerSeekOverlay(
                      title: title,
                      logo: logo,
                      episodeMeta: episodeMeta,
                      targetPosition: _scrubTarget,
                      delta: _scrubTarget - _scrubOrigin,
                      duration: duration,
                      bufferedUntil: _snap.bufferedUntil,
                      chapters: flowState.chapters,
                      introRange: _snap.introRange,
                      thumbnail: _scrubThumb,
                      now: _now(),
                      onBack: _exitPlayer,
                    ),
                  ),

                // 10. Popups, drawers & 20rem learning side panel
                if (panelOpen && !isFailed) ...[
                  // Tap-to-dismiss scrim (leaves bottom button bar clickable for popups/drawers)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    bottom: sidePanelOpen ? 0 : 64,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () {
                        setState(() => _panel = _PhonePanelKind.none);
                        _scheduleAutoHideIfNeeded();
                      },
                      child: ColoredBox(
                        color: Color.fromRGBO(
                          0,
                          0,
                          0,
                          sidePanelOpen ? 0.25 : 0.20,
                        ),
                      ),
                    ),
                  ),
                  if (_panel == _PhonePanelKind.subtitles)
                    PhonePlayerSubtitlePopup(
                      subtitlesOff: tracksState.subtitlesOff,
                      subtitleRows: [
                        for (final row in tracksState.subtitleRows)
                          PhoneTrackRowData(
                            id: row.track.id,
                            title: row.title.semanticLabel,
                            meta: _subtitleSourceMeta(row),
                            selected: row.selected,
                            badge: row.role == '默认' ? '默认' : null,
                            isAi: row.track.source == PlaybackTrackSource.ai,
                            saveFailed:
                                row.subtitleState?.save == SubtitleSaveState.failed,
                          ),
                      ],
                      showOverlayToggle: tracksState.canOverlay ||
                          !tracksState.secondaryOff,
                      overlayEnabled: !tracksState.secondaryOff,
                      overlayLabel: _overlayLabel(tracksState),
                      showSearchEntry: !_isOffline && tracksState.hasSubtitlePanel,
                      offline: _isOffline,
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
                      onToggleOverlay: _handleToggleOverlay,
                      onRetrySave: (id) => unawaited(_tracks.retrySave(id)),
                      onSearch: (q) => unawaited(_tracks.search(q)),
                      onUseCandidate: (c) => unawaited(_tracks.useCandidate(c)),
                    )
                  else if (_panel == _PhonePanelKind.audio)
                    PhonePlayerAudioPopup(
                      audioRows: [
                        for (final row in tracksState.audioRows)
                          PhoneTrackRowData(
                            id: row.track.id,
                            title: row.title.semanticLabel,
                            meta: _audioMeta(row),
                            selected: row.selected,
                            badge: row.role == '默认' ? '默认' : null,
                          ),
                      ],
                      onSelectAudio: (id) => unawaited(_tracks.selectAudio(id)),
                    )
                  else if (_panel == _PhonePanelKind.speed)
                    PhonePlayerSpeedPopup(
                      playbackSpeed: _snap.playbackSpeed,
                      versions: versions,
                      selectedVersionId: resolvedVersionId,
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
                        if (_isOffline) return;
                        if (v.id == resolvedVersionId) {
                          _scheduleAutoHideIfNeeded();
                          return;
                        }
                        if (!_ensureMobilePlaybackPermitted()) return;
                        unawaited(_flow.switchVersion(v));
                      },
                    )
                  else if (_panel == _PhonePanelKind.episodes)
                    PhonePlayerEpisodesDrawer(
                      currentItemId: flowState.itemId,
                      seasons: flowState.seasons,
                      seasonIndex: flowState.seasonIndex,
                      episodes: flowState.episodes,
                      loading: flowState.loadingEpisodes,
                      error: flowState.episodesError,
                      onSelectSeason: (i) => unawaited(_flow.selectSeason(i)),
                      onPlayEpisode: (ep) {
                        setState(() => _panel = _PhonePanelKind.none);
                        if (!_ensureMobilePlaybackPermitted()) return;
                        unawaited(_flow.playEpisode(ep));
                      },
                    )
                  else if (_panel == _PhonePanelKind.chapters)
                    PhonePlayerChaptersDrawer(
                      chapters: flowState.chapters,
                      activeChapterIndex: flowState.activeChapterIndex,
                      fallbackBackdrop: backdrop,
                      onSeekChapter: (ch) {
                        setState(() => _panel = _PhonePanelKind.none);
                        unawaited(_flow.seekChapter(ch));
                      },
                    )
                  else if (_panel == _PhonePanelKind.people)
                    PhonePlayerPeopleDrawer(
                      people: flowState.people,
                      loading: flowState.loadingPeople,
                      error: flowState.peopleError,
                      selectedPerson: flowState.person,
                      personDetail: flowState.personDetail,
                      loadingPerson: flowState.loadingPerson,
                      personError: flowState.personError,
                      currentItemId: flowState.itemId,
                      onLoadPerson: (p) => unawaited(_flow.loadPerson(p)),
                      onClosePerson: _flow.closePerson,
                      onPlayPersonWork: (w) {
                        if (!_ensureMobilePlaybackPermitted()) return;
                        unawaited(_flow.playPersonWork(w));
                      },
                    )
                  else if (_panel == _PhonePanelKind.learningMenu)
                    PhonePlayerLearningMenuPopup(
                      vocabCount: learningState.vocab.length,
                      onOpenPanel: () =>
                          _openPanel(_PhonePanelKind.learningPanel),
                      onExitLearning: () {
                        setState(() {
                          _learningUiMode = false;
                          _panel = _PhonePanelKind.none;
                        });
                        _learning.setEnabled(false);
                        _scheduleAutoHideIfNeeded();
                      },
                    )
                  else if (_panel == _PhonePanelKind.learningPanel)
                    PhonePlayerLearningPanel(
                      enabled: _learningUiMode,
                      maskMode: learningState.maskMode,
                      singleRepeat: learningState.singleRepeatEnabled,
                      autoPause: learningState.autoPause,
                      cues: learningState.cues,
                      activeCueIndex: learningState.activeCueIndex,
                      vocab: learningState.vocab,
                      onClose: () {
                        setState(() => _panel = _PhonePanelKind.none);
                        _scheduleAutoHideIfNeeded();
                      },
                      onToggleEnabled: () {
                        final next = !_learningUiMode;
                        setState(() => _learningUiMode = next);
                        _learning.setEnabled(next);
                      },
                      onSelectMaskMode: (m) => _learning.setMaskMode(m),
                      onToggleSingleRepeat: () => _learning.toggleSingleRepeat(),
                      onToggleAutoPause: () => _learning.toggleAutoPause(),
                      onJumpCue: (c) => unawaited(_learning.jumpToCue(c)),
                    ),
                ],

                // 11. Error overlay (U3-error)
                if (isFailed)
                  Positioned.fill(
                    child: PhonePlayerErrorOverlay(
                      title: title,
                      logo: logo,
                      reason: _snap.failure?.reason ?? '无法播放此视频，请稍后重试',
                      backdrop: backdrop,
                      onRetry: () => unawaited(widget.session.retryOpen()),
                      onBack: _exitPlayer,
                    ),
                  ),

                // 12. Mobile-network reminder pill (U6-cell-pill)
                // Hidden while the Wi-Fi-only ask sheet is open (the sheet itself
                // shows the same network + traffic info and avoids overlapping).
                if (_cellPillText != null && !isFailed && !_mobileGateOpen)
                  Positioned(
                    top: 20,
                    left: 20,
                    right: 20,
                    child: Center(
                      child: PhoneCellPill(
                        text: _cellPillText!,
                        onChangePolicy: () =>
                            unawaited(_openMobileNetSettingsFromPlayer()),
                      ),
                    ),
                  ),

                // 13. Mid-playback Wi-Fi-only switch prompt (U6-wifi-only)
                if (_wifiAskOpen && !isFailed)
                  Positioned.fill(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 390),
                        child: PhonePlayerGlass(
                          borderRadius: 24,
                          color: const Color.fromRGBO(30, 30, 35, 0.90),
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                          child: PhoneWifiAskSheetContent(
                            data: PhoneWifiAskSheetData(
                              playAnywayLabel: formatWifiOnlyPlayAnywayLabel(
                                _resolveCurrentBitrateBps(),
                              ),
                            ),
                            onPlayAnyway: _handleWifiAskPlayAnyway,
                            onQueueDownload: () =>
                                unawaited(_handleWifiAskQueueDownload()),
                            onCancel: _handleWifiAskCancel,
                          ),
                        ),
                      ),
                    ),
                  ),

                // 13b. Mobile-network blocked notice (policy == never)
                if (_mobileBlockedOpen && !isFailed) ...[
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: PhonePlayerTopBar(
                      title: title,
                      logo: logo,
                      onBack: _exitPlayer,
                    ),
                  ),
                  Positioned.fill(
                    child: Center(
                      child: PhoneCellPill(
                        key: const Key('phone_player_mobile_blocked_pill'),
                        text: '当前为移动网络，已设为不播',
                        actionLabel: '去设置',
                        onChangePolicy: () =>
                            unawaited(_openMobileNetSettingsFromPlayer()),
                      ),
                    ),
                  ),
                ],

                // 12. Word lookup overlay (U7-lookup / U7-collected / U7-denied)
                if (lookupOpen) ...[
                  if (_collectCapsuleWord == null)
                    const PhonePlayerPausedHud(),
                  PhonePlayerLookupCard(
                    data: _buildLookupCardData(learningState),
                    onSpeak: () {
                      final word = learningState.selectedWord;
                      if (word != null && word.isNotEmpty) {
                        unawaited(_learning.speak(word));
                      }
                    },
                    onCollect: () => unawaited(_handleCollectWord()),
                    onPlayOriginalClip: (_capturedClipBytes != null &&
                            _capturedClipBytes!.isNotEmpty)
                        ? () => unawaited(_handlePlayOriginalClip())
                        : null,
                  ),
                ],

                // 13. Collect result capsule (persists briefly after lookup closes)
                if (_collectCapsuleWord != null &&
                    _collectCapsuleKind != null &&
                    !isFailed &&
                    !_mobileGateOpen)
                  PhonePlayerCollectCapsule(
                    word: _collectCapsuleWord!,
                    kind: _collectCapsuleKind!,
                    rightInset: lookupOpen ? 372 : 0,
                    onAuthorize: () => unawaited(_handleAuthorizeAnki()),
                  ),

                // 14. Transient toast (action feedback)
                if ((_nativeNetworkWaiting && !_mobileGateOpen) || _toastMessage != null)
                  Positioned(
                    top: _cellPillText != null ? 76 : 20,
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
                              _nativeNetworkWaiting ? '等待网络' : _toastMessage!,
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
            ],
          ),
        ),
        ),
      ),
    );
  }
}

/// Observes one AnkiDroid push round from [AnkiPushService.state] so the
/// collect capsule reflects the real push result (success / failure / timeout).
class _AnkiPushRoundObserver {
  _AnkiPushRoundObserver(this._listenable)
    : _lastPushing = _listenable.value.pushing {
    _listenable.addListener(_onChanged);
  }

  final ValueListenable<AnkiPushState> _listenable;
  final Completer<bool> _completer = Completer<bool>();
  bool _lastPushing;
  bool _startedNewRound = false;
  bool _disposed = false;
  Timer? _timer;

  void _onChanged() {
    if (_disposed || _completer.isCompleted) return;
    final st = _listenable.value;
    if (st.pushing) {
      if (!_lastPushing) {
        _startedNewRound = true;
      }
      _lastPushing = true;
      return;
    }
    _lastPushing = false;
    if (st.availability != null && st.availability != AnkiAvailability.available) {
      _finish(true);
      return;
    }
    if (_startedNewRound) {
      _finish(true);
    }
  }

  Future<bool> wait(Duration timeout) {
    if (_completer.isCompleted) return _completer.future;
    final st = _listenable.value;
    if (!st.pushing &&
        st.availability != null &&
        st.availability != AnkiAvailability.available) {
      _finish(true);
      return _completer.future;
    }
    _timer = Timer(timeout, () => _finish(false));
    return _completer.future;
  }

  void _finish(bool completed) {
    _timer?.cancel();
    _timer = null;
    if (!_completer.isCompleted) {
      _completer.complete(completed);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _listenable.removeListener(_onChanged);
    _finish(false);
  }
}

