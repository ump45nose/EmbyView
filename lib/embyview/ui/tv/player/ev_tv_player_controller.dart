import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_qa_flags.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_slots.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_surface.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

export 'ev_tv_player_qa_flags.dart';
export 'ev_tv_player_slots.dart';
export 'ev_tv_player_surface.dart';

enum EvTvPlayerMenuKind { none, subtitles, audio, speed, learning }
enum EvTvPlayerDrawerKind { none, episodes, chapters, cast }
enum EvTvPlayerButtonId {
  prevEpisode, back10, playPause, fwd10, nextEpisode,
  subtitles, audio, speed, episodes, chapters, cast, audioOutput, learning,
}

@immutable
class EvTvPlayerToastData {
  const EvTvPlayerToastData({required this.message, this.subtitle, this.icon, this.bottomDu, this.nonce = 0});
  final String message;
  final String? subtitle;
  final EvIconData? icon;
  final double? bottomDu;
  final int nonce;
}

typedef EvTvPlayerKeyHook = bool Function(EvTvAction action, KeyEvent event);
typedef EvTvCreditsState = ({bool active, String? nextEpisodeId, int generation});
typedef EvTvOpeningState = ({bool visible, PlaybackPhase phase, int generation, String? failureCode, String? failureReason, String? itemId});

/// Granular [ValueNotifier] state & command controller for [EvTvPlayerPage].
class EvTvPlayerController {
  EvTvPlayerController({
    required this.session, this.services,
    this.controlsAutoHideDelay = const Duration(seconds: 5),
    this.pauseCardDelay = const Duration(milliseconds: 1500),
    this.clock = DateTime.now,
    bool initialControlsVisible = true, bool initialLearningMode = false, bool skipOpeningOverlay = false,
  }) : _skipOpeningOverlay = skipOpeningOverlay,
       snapshot = ValueNotifier<PlaybackSnapshot>(session.snapshot),
       metaSnapshot = ValueNotifier<PlaybackSnapshot>(session.snapshot),
       creditsState = ValueNotifier<EvTvCreditsState>(_creditsOf(session.snapshot)),
       learningMode = ValueNotifier<bool>(initialLearningMode),
       _surface = ValueNotifier<EvTvPlayerSurface>(
         initialControlsVisible ? const EvTvPlayerSurface.bottomBar() : const EvTvPlayerSurface.none(),
       ),
       _controlsVisible = ValueNotifier<bool>(initialControlsVisible) {
    _hasFirstFrame = skipOpeningOverlay || _isReady(session.snapshot);
    openingState = ValueNotifier<EvTvOpeningState>(_openingOf(session.snapshot));
    _introPrompt = ValueNotifier<bool>(_computeIntroPrompt(session.snapshot));
    _subtitleSafeInsetsDu = ValueNotifier<EdgeInsets>(_computeSubtitleSafeInsets(_surface.value));
    _subtitleRightOffsetDu = ValueNotifier<double>(_subtitleSafeInsetsDu.value.right);
    if (session is EvTvQaAware) {
      _qaAware = session as EvTvQaAware;
      _qaFlags = ValueNotifier<EvTvPlayerQaFlags>(_qaAware!.qaFlags.value);
      _qaAware!.qaFlags.addListener(_onQaFlagsChanged);
    } else {
      _qaFlags = ValueNotifier<EvTvPlayerQaFlags>(EvTvPlayerQaFlags.none);
    }
    _lastAudioOutputId = session.snapshot.audioOutput.current?.id;
    _lastAudioFailureReason = session.snapshot.audioOutput.failure?.reason;
    flowLogic = PlayerFlowLogic(services: services, session: session);
    learningMode.addListener(_syncSubtitleCapture);
    learningModalActive.addListener(_onLearningModalChanged);
    _sessionSub = session.changes.listen(_onSnapshot);
    final subs = services?.subtitles;
    if (subs != null) {
      try {
        final panel = _subtitlePanel = subs.bind(session);
        subtitleSnapshot.value = panel.snapshot;
        _subSub = panel.changes.listen((n) {
          if (!_disposed) {
            _syncSubtitleCapture(null, n);
            subtitleSnapshot.value = n;
          }
        });
      } catch (_) {}
    }
    _syncSubtitleCapture();
    _syncTimers(session.snapshot);
  }

  static const double kRightPanelWidthDu = 672.0;
  static const double kLeftPanelWidthDu = 672.0;
  static const Duration kLockedDoubleBackWindow = Duration(milliseconds: 1500);

  final PlaybackSession session;
  final EmbyViewServices? services;
  late final PlayerFlowLogic flowLogic;
  final Duration controlsAutoHideDelay, pauseCardDelay;
  final DateTime Function() clock;

  final ValueNotifier<PlaybackSnapshot> snapshot, metaSnapshot;
  final ValueNotifier<EvTvCreditsState> creditsState;
  late final ValueNotifier<EvTvOpeningState> openingState;
  final ValueNotifier<SubtitleSnapshot?> subtitleSnapshot = ValueNotifier(null);
  final ValueNotifier<bool> learningMode;
  final ValueNotifier<bool> learningModalActive = ValueNotifier(false);
  final ValueNotifier<bool> scrubFast = ValueNotifier(false);
  final ValueNotifier<Duration?> scrubTarget = ValueNotifier(null), scrubOrigin = ValueNotifier(null);
  final ValueNotifier<EvTvPlayerToastData?> toast = ValueNotifier(null);
  final ValueNotifier<int> seekLeftNonce = ValueNotifier(0), seekRightNonce = ValueNotifier(0), retryAttempt = ValueNotifier(1), retryNonce = ValueNotifier(0);
  final ValueNotifier<double> subtitleFontScale = ValueNotifier(1.0);
  final ValueNotifier<double?> subtitleBottomOverrideDu = ValueNotifier(null);
  final ValueNotifier<Duration> subtitleTimeOffset = ValueNotifier(Duration.zero);

  final ValueNotifier<EvTvPlayerSurface> _surface;
  final ValueNotifier<bool> _controlsVisible;
  final ValueNotifier<bool> _scrubFocused = ValueNotifier(false);
  final ValueNotifier<bool> _pauseCardVisible = ValueNotifier(false);
  final ValueNotifier<EvTvPlayerMenuKind> _activeMenu = ValueNotifier(EvTvPlayerMenuKind.none);
  final ValueNotifier<EvTvPlayerDrawerKind> _activeDrawer = ValueNotifier(EvTvPlayerDrawerKind.none);
  final ValueNotifier<int> _pauseHintsNonce = ValueNotifier(0);
  final ValueNotifier<int> _lockPokeNonce = ValueNotifier(0);
  late final ValueNotifier<bool> _introPrompt;
  late final ValueNotifier<EdgeInsets> _subtitleSafeInsetsDu;
  late final ValueNotifier<double> _subtitleRightOffsetDu;
  late final ValueNotifier<EvTvPlayerQaFlags> _qaFlags;
  EvTvQaAware? _qaAware;

  final List<({EvTvPlayerSurface surface, FocusNode? focus})> _stack = [];
  DateTime? _lastLockedBackAt;
  Duration? _dismissedIntroStart;

  ValueListenable<EvTvPlayerSurface> get surface => _surface;
  ValueListenable<EvTvPlayerQaFlags> get qaFlags => _qaFlags;
  ValueListenable<bool> get pauseCardVisible => _pauseCardVisible;
  ValueListenable<int> get pauseHintsNonce => _pauseHintsNonce;
  ValueListenable<int> get lockPokeNonce => _lockPokeNonce;
  ValueListenable<bool> get introPrompt => _introPrompt;
  bool get introPromptActive => _introPrompt.value;
  ValueListenable<EdgeInsets> get subtitleSafeInsetsDu => _subtitleSafeInsetsDu;

  // Compat layer: derived from [surface]
  ValueListenable<bool> get controlsVisible => _controlsVisible;
  ValueNotifier<EvTvPlayerMenuKind> get activeMenu => _activeMenu;
  ValueNotifier<EvTvPlayerDrawerKind> get activeDrawer => _activeDrawer;
  ValueListenable<bool> get scrubFocused => _scrubFocused;
  ValueListenable<double> get subtitleRightOffsetDu => _subtitleRightOffsetDu;

  EvTvPlayerButtonId lastControlButtonId = EvTvPlayerButtonId.playPause;
  EvTvPlayerButtonId? _menuOpener, _drawerOpener;
  void Function(EvTvPlayerButtonId id)? onRequestFocusButton;
  void Function(EvTvPlayerSurface s)? onRequestDefaultFocus;
  VoidCallback? onRequestFocusScrub, onRequestFocusRoot, onRequestClosePlayer, onRequestFocusLearningTail;
  VoidCallback? onPrepareDictModal, onQaLeftLearnOpened;
  bool Function(PlayTarget target)? onReplaceTarget;
  EvTvNavController? nav;
  EvTvPlayerKeyHook? learningKeyHook;
  bool Function()? learningBackHook, menuBackHook;
  FocusNode? skipIntroFocusNode;

  SubtitlePanel? _subtitlePanel;
  StreamSubscription<PlaybackSnapshot>? _sessionSub;
  StreamSubscription<SubtitleSnapshot>? _subSub;
  Timer? _autoHideTimer, _pauseCardTimer, _toastTimer, _scrubSettleTimer;
  final List<VoidCallback> _disposeHooks = [];
  int _toastNonce = 0, _scrubStepStreak = 0, _lastScrubDir = 0, _lastSubNoticeRev = -1;
  DateTime? _lastScrubStepAt;
  String? _lastAudioOutputId, _lastAudioFailureReason;
  bool _skipOpeningOverlay, _hasFirstFrame = false, _customTextSubtitleActive = false, _captureActive = false, _reassertingSubtitleCapture = false, _disposed = false;

  SubtitlePanel? get subtitlePanel => _subtitlePanel;
  bool get isDisposed => _disposed;
  bool get hasFirstFrame => _hasFirstFrame;
  bool get customTextSubtitleActive => _customTextSubtitleActive;
  bool get isOpeningOverlayActive => openingState.value.visible;
  bool get isOpeningPhase => snapshot.value.phase == PlaybackPhase.preparing || snapshot.value.phase == PlaybackPhase.opening;
  bool get isFailedPhase => snapshot.value.phase == PlaybackPhase.failed;
  bool get isCreditsActive => creditsState.value.active;
  Duration get effectiveSubtitlePosition => snapshot.value.position - subtitleTimeOffset.value;
  bool get hasOpenMenu => _activeMenu.value != EvTvPlayerMenuKind.none;
  bool get hasOpenDrawer => _activeDrawer.value != EvTvPlayerDrawerKind.none;
  bool get hasActiveScrub => scrubTarget.value != null;
  bool get hasChapters => flowLogic.state.chapters.isNotEmpty;
  bool get hasEpisodes => flowLogic.state.hasEpisodes;
  bool get showAudioOutputButton =>
      metaSnapshot.value.audioOutput.switchingSupported || metaSnapshot.value.audioOutput.current != null || metaSnapshot.value.audioOutput.devices.isNotEmpty;

  bool get _isSkipIntroFocused {
    if (!introPromptActive) return false;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return false;
    if (skipIntroFocusNode != null && identical(primary, skipIntroFocusNode)) return true;
    return primary.debugLabel == 'ev_tv_skip_intro_btn';
  }

  static const Set<String> _kTextSubtitleFormats = {
    'srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt', 'mov_text', 'tx3g', 'ttml', 'smi', 'sami',
  };

  static bool _isBitmapSubtitleFormat(String? format) {
    final f = format?.trim().toLowerCase() ?? '';
    if (f.isEmpty) return false;
    return f == 'pgs' || f == 'hdmv_pgs' || f == 'hdmv_pgs_subtitle' || f == 'pgssub' ||
        f == 'dvdsub' || f == 'dvd_subtitle' || f == 'vobsub' || f == 'dvbsub' || f == 'dvb_subtitle' ||
        f.contains('pgs') || f.contains('dvdsub') || f.contains('vobsub') || f.contains('dvbsub');
  }

  static bool _isSelectedTextSubtitle(PlaybackSnapshot snap, SubtitleSnapshot? sub) {
    final hasSec = (snap.secondarySubtitleId?.isNotEmpty ?? false) ||
        (sub != null && sub.generation == snap.generation && sub.secondaryCues != null);
    if (hasSec) return true;
    final selId = snap.selectedSubtitleId;
    if (selId == null || selId.isEmpty) return false;
    final tr = snap.subtitleTracks.where((t) => t.id == selId).firstOrNull;
    final fmt = tr?.format?.trim().toLowerCase() ?? '';
    if (_isBitmapSubtitleFormat(fmt)) return false;
    if (sub != null && sub.generation == snap.generation && sub.cues != null &&
        (sub.selectedTrackId == null || sub.selectedTrackId == selId)) {
      return true;
    }
    if (snap.liveNativeSubtitle?.isBitmap == false) return true;
    return _kTextSubtitleFormats.contains(fmt) ||
        fmt.contains('subrip') || fmt.contains('srt') || fmt.contains('vtt') ||
        fmt.contains('ssa') || fmt.contains('ass') || fmt.contains('ttml') || fmt.startsWith('text/');
  }

  void _syncSubtitleCapture([PlaybackSnapshot? snap, SubtitleSnapshot? sub]) {
    if (_disposed) return;
    _customTextSubtitleActive = _isSelectedTextSubtitle(snap ?? snapshot.value, sub ?? subtitleSnapshot.value);
    final wantCapture = learningMode.value || _customTextSubtitleActive;
    if (wantCapture == _captureActive) return;
    _captureActive = wantCapture;
    unawaited(session.setLearningCapture(enabled: wantCapture, hideNative: wantCapture).catchError((_) {}));
  }

  Future<void> _reassertSubtitleCapture() async {
    if (_disposed || !_captureActive || _reassertingSubtitleCapture) return;
    _reassertingSubtitleCapture = true;
    try {
      try {
        await session.setLearningCapture(enabled: false, hideNative: false);
      } catch (_) {}
      if (_disposed || !_captureActive) return;
      try {
        await session.setLearningCapture(enabled: true, hideNative: true);
      } catch (_) {}
    } finally {
      _reassertingSubtitleCapture = false;
    }
  }

  void _onQaFlagsChanged() {
    if (_disposed) return;
    final next = _qaAware?.qaFlags.value ?? EvTvPlayerQaFlags.none;
    if (_qaFlags.value == next) return;
    _qaFlags.value = next;
    if (next == EvTvPlayerQaFlags.none) {
      _syncTimers(snapshot.value);
    } else if (next.pinTransient) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
    }
  }

  void _onLearningModalChanged() {
    if (_disposed) return;
    if (learningModalActive.value) {
      _cancelTimers();
      _clearScrubState();
      if (_pauseCardVisible.value) _pauseCardVisible.value = false;
    } else {
      _syncTimers(snapshot.value);
    }
  }

  void addDisposeHook(VoidCallback hook) { if (!_disposed && !_disposeHooks.contains(hook)) _disposeHooks.add(hook); }
  void removeDisposeHook(VoidCallback hook) => _disposeHooks.remove(hook);

  void setSkipOpeningOverlay(bool skip) {
    if (_disposed || _skipOpeningOverlay == skip) return;
    _skipOpeningOverlay = skip;
    if (skip) _hasFirstFrame = true;
    openingState.value = _openingOf(snapshot.value);
    _syncTimers(snapshot.value);
  }

  static bool _isReady(PlaybackSnapshot s) =>
      EvFirstFrameTracker.isVideoReady(s) || s.phase == PlaybackPhase.ended;

  static EvTvCreditsState _creditsOf(PlaybackSnapshot s) => (
    active: s.creditsPrompt == CreditsPromptState.countingDown && s.nextEpisode != null,
    nextEpisodeId: s.nextEpisode?.id, generation: s.generation,
  );

  EvTvOpeningState _openingOf(PlaybackSnapshot s) => (
    visible: s.phase == PlaybackPhase.failed ||
        (!_skipOpeningOverlay && !_hasFirstFrame && s.phase != PlaybackPhase.ended),
    phase: s.phase, generation: s.generation,
    failureCode: s.failure?.code, failureReason: s.failure?.reason, itemId: s.item?.id ?? s.target.itemId,
  );

  bool _computeIntroPrompt(PlaybackSnapshot s) {
    if (!s.canSkipIntro) return false;
    final start = s.introRange?.start;
    if (_dismissedIntroStart != null && start == _dismissedIntroStart) return false;
    return true;
  }

  static EdgeInsets _computeSubtitleSafeInsets(EvTvPlayerSurface s) => switch (s.kind) {
    EvTvSurfaceKind.none ||
    EvTvSurfaceKind.scrub ||
    EvTvSurfaceKind.bottomBar ||
    EvTvSurfaceKind.topDrawer ||
    EvTvSurfaceKind.modal ||
    EvTvSurfaceKind.locked =>
      EdgeInsets.zero,
    EvTvSurfaceKind.bottomPopup => EdgeInsets.only(
      right: switch (s.bottomPopup) {
        EvTvBottomPopup.subs || EvTvBottomPopup.audio => 686.0,
        EvTvBottomPopup.speed || EvTvBottomPopup.learn => 480.0,
        null => 0.0,
      },
    ),
    EvTvSurfaceKind.rightPanel => const EdgeInsets.only(right: kRightPanelWidthDu),
    EvTvSurfaceKind.leftPanel => const EdgeInsets.only(left: kLeftPanelWidthDu),
  };

  Object _metaKey(PlaybackSnapshot s) => (
    s.generation, s.phase, s.duration, s.playbackSpeed, s.selectedAudioId, s.selectedSubtitleId,
    s.secondarySubtitleId, s.subtitleOverlayId, _computeIntroPrompt(s), s.previousEpisode?.id, s.nextEpisode?.id,
    s.target.itemId, s.target.seriesId, s.target.seasonId, s.target.episodeNumber,
    s.item?.id, s.item?.title, s.item?.seriesName, s.item?.seasonNumber, s.item?.episodeNumber,
    evActiveChapterInfo(s.chapters, s.position)?.index, s.chapters.length,
    Object.hashAll(s.audioTracks.map((t) => Object.hash(t.id, t.name, t.language))),
    Object.hashAll(s.subtitleTracks.map((t) => Object.hash(t.id, t.name, t.language))),
    s.audioOutput.current?.id, s.audioOutput.delivery, s.audioOutput.pendingDeviceId,
    s.audioOutput.failure?.reason, s.audioOutput.switchingSupported, s.audioOutput.devices.length,
    s.quality?.resolution, s.quality?.videoRange, s.quality?.audioLabel, s.quality?.origin,
    s.stats?.origin, s.stats?.videoWidth, s.stats?.videoHeight, s.stats?.videoRange,
    s.stats?.audioCodec, s.stats?.audioChannelLayout,
  );

  void reportActivity() { if (!_disposed) services?.idle?.activity(); }
  void rememberFocus(EvTvPlayerButtonId id) => lastControlButtonId = id;
  void _cancelTimers() { _autoHideTimer?.cancel(); _autoHideTimer = null; _pauseCardTimer?.cancel(); _pauseCardTimer = null; }

  void _setSurface(EvTvPlayerSurface next) {
    _surface.value = next;
    _controlsVisible.value =
        next.kind == EvTvSurfaceKind.scrub ||
        next.kind == EvTvSurfaceKind.bottomBar ||
        next.kind == EvTvSurfaceKind.bottomPopup;
    _activeMenu.value = next.kind == EvTvSurfaceKind.bottomPopup
        ? _menuKindFromPopup(next.bottomPopup!)
        : EvTvPlayerMenuKind.none;
    _activeDrawer.value = next.kind == EvTvSurfaceKind.topDrawer
        ? _drawerKindFromTab(next.drawerTab!)
        : EvTvPlayerDrawerKind.none;
    _scrubFocused.value = next.kind == EvTvSurfaceKind.scrub;
    final insets = _computeSubtitleSafeInsets(next);
    _subtitleSafeInsetsDu.value = insets;
    _subtitleRightOffsetDu.value = insets.right;
  }

  static bool _isFocusNodeMounted(FocusNode? node) =>
      evTvFocusUsable(node) && node!.context!.mounted && node.parent != null;

  void _restoreFocus(FocusNode? saved, EvTvPlayerSurface target) {
    if (_disposed) return;
    if (_isFocusNodeMounted(saved)) {
      saved!.requestFocus();
      return;
    }
    if (onRequestDefaultFocus != null) {
      onRequestDefaultFocus!(target);
    }
    if (target.isNone) {
      onRequestFocusRoot?.call();
    }
  }

  /// Opens [next] on top of the current surface, recording the current surface and primary focus.
  bool open(EvTvPlayerSurface next) {
    if (_disposed || next.isNone) return false;
    if (_surface.value.isLocked) return false;
    if (isOpeningOverlayActive || isCreditsActive) return false;
    if (!EvTvPlayerRegistry.hasSurfaceSlot(next.kind)) return false;

    reportActivity();
    final qaCase = EvTvQa.current.value?.launch.caseId;
    final isQaLeftLearn = next.kind == EvTvSurfaceKind.leftPanel &&
        (qaCase == 'p13-left-learn-cinema' || qaCase == 'p14-left-learn-paper');
    final isLearnPopup = next.kind == EvTvSurfaceKind.bottomPopup && next.bottomPopup == EvTvBottomPopup.learn;
    final isDictModal = next.kind == EvTvSurfaceKind.modal && next.modalKind == EvTvModalKind.dict;
    final isStandaloneDict = isDictModal && !learningModalActive.value;
    if ((isLearnPopup || isStandaloneDict || isQaLeftLearn) && !learningMode.value) {
      learningMode.value = true;
    }
    if (next.isLocked) {
      _stack.clear();
      _lastLockedBackAt = null;
      _cancelTimers();
      _clearScrubState();
      if (_pauseCardVisible.value) _pauseCardVisible.value = false;
      _setSurface(next);
      _lockPokeNonce.value++;
      return true;
    }

    if (_surface.value == next) {
      _setSurface(next);
      _syncTimers(snapshot.value);
      if (isStandaloneDict) onPrepareDictModal?.call();
      if (isQaLeftLearn) onQaLeftLearnOpened?.call();
      return true;
    }

    _stack.add((surface: _surface.value, focus: FocusManager.instance.primaryFocus));
    if (_surface.value.kind == EvTvSurfaceKind.scrub && next.kind != EvTvSurfaceKind.scrub) {
      _clearScrubState();
    }
    if (next.kind == EvTvSurfaceKind.scrub) {
      scrubOrigin.value ??= snapshot.value.position;
    }
    _pauseCardTimer?.cancel();
    _pauseCardTimer = null;
    if (_pauseCardVisible.value) _pauseCardVisible.value = false;
    _setSurface(next);
    _syncTimers(snapshot.value);
    if (isStandaloneDict) onPrepareDictModal?.call();
    if (isQaLeftLearn) onQaLeftLearnOpened?.call();
    return true;
  }

  /// Replaces the top surface in place without pushing onto the return stack.
  void replaceTop(EvTvPlayerSurface next) {
    if (_disposed || _surface.value.isLocked || next.isLocked) return;
    if (next.isNone) {
      close();
      return;
    }
    if (!EvTvPlayerRegistry.hasSurfaceSlot(next.kind)) return;
    reportActivity();
    if (_surface.value.kind == EvTvSurfaceKind.scrub && next.kind != EvTvSurfaceKind.scrub) {
      _clearScrubState();
    }
    if (next.kind == EvTvSurfaceKind.scrub) {
      scrubOrigin.value ??= snapshot.value.position;
    }
    _pauseCardTimer?.cancel();
    _pauseCardTimer = null;
    if (_pauseCardVisible.value) _pauseCardVisible.value = false;
    _setSurface(next);
    _syncTimers(snapshot.value);
  }

  /// Clears the return stack, returns to [EvTvPlayerSurface.none], and focuses the root node.
  void close() {
    if (_disposed) return;
    _stack.clear();
    _lastLockedBackAt = null;
    _cancelTimers();
    _clearScrubState();
    _menuOpener = null;
    _drawerOpener = null;
    if (!_surface.value.isNone) {
      _setSurface(const EvTvPlayerSurface.none());
    }
    _syncTimers(snapshot.value);
    _restoreFocus(null, const EvTvPlayerSurface.none());
  }

  bool _handleLockedBack() {
    final now = clock();
    _lockPokeNonce.value++;
    if (_lastLockedBackAt != null && now.difference(_lastLockedBackAt!) <= kLockedDoubleBackWindow) {
      _lastLockedBackAt = null;
      close();
      return true;
    }
    _lastLockedBackAt = now;
    return true;
  }

  /// Handles keys while locked: swallows all keys; two backs within 1.5s unlock to [EvTvPlayerSurface.none].
  bool handleLockedKey(EvTvAction a, KeyEvent e) {
    if (_disposed || !_surface.value.isLocked) return false;
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return true;
    reportActivity();
    if (a == EvTvAction.back && e is KeyDownEvent) {
      return _handleLockedBack();
    }
    if (e is KeyDownEvent) {
      _lockPokeNonce.value++;
    }
    return true;
  }

  /// Handles OK key in [EvTvPlayerSurface.none]: skips intro if [introPromptActive], else toggles play/pause.
  bool handleOk() {
    if (_disposed || !_surface.value.isNone || isOpeningOverlayActive || isCreditsActive || learningModalActive.value) {
      return false;
    }
    if (introPromptActive) {
      unawaited(skipIntro());
      return true;
    }
    final willPause = snapshot.value.phase != PlaybackPhase.paused;
    unawaited(togglePlayPause());
    if (willPause) {
      _pauseHintsNonce.value++;
    }
    return true;
  }

  void dismissIntroPrompt() {
    if (_disposed) return;
    flowLogic.dismissIntroPrompt();
    final start = snapshot.value.introRange?.start;
    if (start != null) _dismissedIntroStart = start;
    _introPrompt.value = false;
  }

  /// Pops one layer according to the D3 back table; returns false when already at [none] and should exit player.
  bool back() {
    if (_disposed) return false;
    reportActivity();
    if (_surface.value.isLocked) return _handleLockedBack();
    if (isOpeningOverlayActive) return false;
    if (learningBackHook?.call() == true) return true;

    final cur = _surface.value;
    switch (cur.kind) {
      case EvTvSurfaceKind.modal:
        final entry = _stack.isNotEmpty ? _stack.removeLast() : null;
        if (cur.modalKind == EvTvModalKind.person) {
          const target = EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast);
          _setSurface(target);
          if (cur.pausedByOpen) unawaited(session.resume());
          _syncTimers(snapshot.value);
          _restoreFocus(entry?.focus, target);
          return true;
        }
        final target = entry?.surface ?? const EvTvPlayerSurface.none();
        _setSurface(target);
        _syncTimers(snapshot.value);
        _restoreFocus(entry?.focus, target);
        return true;

      case EvTvSurfaceKind.bottomPopup:
        if (menuBackHook?.call() == true) return true;
        final entry = _stack.isNotEmpty ? _stack.removeLast() : null;
        const target = EvTvPlayerSurface.bottomBar();
        final opener = _menuOpener;
        _menuOpener = null;
        _setSurface(target);
        _syncTimers(snapshot.value);
        if (_isFocusNodeMounted(entry?.focus)) {
          entry!.focus!.requestFocus();
        } else {
          onRequestDefaultFocus?.call(target);
          if (opener != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!_disposed && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
                onRequestFocusButton?.call(opener);
              }
            });
          }
        }
        return true;

      case EvTvSurfaceKind.scrub:
        if (hasActiveScrub) {
          _clearScrubState();
          _syncTimers(snapshot.value);
          return true;
        }
        final savedFocus = _stack.isNotEmpty ? _stack.first.focus : null;
        _stack.clear();
        _setSurface(const EvTvPlayerSurface.none());
        _syncTimers(snapshot.value);
        _restoreFocus(savedFocus, const EvTvPlayerSurface.none());
        return true;

      case EvTvSurfaceKind.bottomBar:
        final savedFocus = _stack.isNotEmpty ? _stack.first.focus : null;
        _stack.clear();
        _setSurface(const EvTvPlayerSurface.none());
        _syncTimers(snapshot.value);
        _restoreFocus(savedFocus, const EvTvPlayerSurface.none());
        return true;

      case EvTvSurfaceKind.topDrawer || EvTvSurfaceKind.rightPanel || EvTvSurfaceKind.leftPanel:
        final entry = _stack.isNotEmpty ? _stack.removeLast() : null;
        final target = entry?.surface ?? const EvTvPlayerSurface.none();
        final opener = _drawerOpener;
        _drawerOpener = null;
        _setSurface(target);
        _syncTimers(snapshot.value);
        if (_isFocusNodeMounted(entry?.focus)) {
          entry!.focus!.requestFocus();
        } else {
          onRequestDefaultFocus?.call(target);
          if (target.isNone) {
            onRequestFocusRoot?.call();
          } else if (target.kind == EvTvSurfaceKind.bottomBar && opener != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!_disposed && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
                onRequestFocusButton?.call(opener);
              }
            });
          }
        }
        return true;

      case EvTvSurfaceKind.none:
        if (isCreditsActive) {
          unawaited(dismissCreditsPrompt());
          _restoreFocus(null, const EvTvPlayerSurface.none());
          return true;
        }
        if (_isSkipIntroFocused) {
          dismissIntroPrompt();
          _restoreFocus(null, const EvTvPlayerSurface.none());
          return true;
        }
        return false;

      case EvTvSurfaceKind.locked:
        return _handleLockedBack();
    }
  }

  void _onSnapshot(PlaybackSnapshot next) {
    if (_disposed) return;
    final prev = snapshot.value;
    final wasOpening = isOpeningOverlayActive;
    final wasCredits = isCreditsActive;
    final hadFirstFrame = _hasFirstFrame;
    final genChanged = prev.generation != next.generation;
    final itemChanged = prev.target.itemId != next.target.itemId;
    if (itemChanged) {
      _hasFirstFrame = _skipOpeningOverlay || _isReady(next);
      _captureActive = false;
      _dismissedIntroStart = null;
      _stack.clear();
      _lastLockedBackAt = null;
      _cancelTimers();
      _clearScrubState();
      _pauseCardVisible.value = false;
      _menuOpener = null;
      _drawerOpener = null;
      if (!_surface.value.isNone) _setSurface(const EvTvPlayerSurface.none());
      retryAttempt.value = 1;
    } else if (genChanged) {
      _captureActive = false;
      _hasFirstFrame = hadFirstFrame || _skipOpeningOverlay || _isReady(next);
    } else if (!_hasFirstFrame && _isReady(next)) {
      _hasFirstFrame = true;
    }
    _syncSubtitleCapture(next);
    snapshot.value = next;
    final shouldReassertCapture = _captureActive &&
        ((!hadFirstFrame && _hasFirstFrame) ||
            (prev.phase != PlaybackPhase.playing && next.phase == PlaybackPhase.playing) ||
            prev.selectedSubtitleId != next.selectedSubtitleId ||
            prev.secondarySubtitleId != next.secondarySubtitleId);
    if (shouldReassertCapture) {
      unawaited(_reassertSubtitleCapture());
    }
    creditsState.value = _creditsOf(next);
    openingState.value = _openingOf(next);
    _introPrompt.value = _computeIntroPrompt(next);
    if (_metaKey(metaSnapshot.value) != _metaKey(next)) metaSnapshot.value = next;
    final dev = next.audioOutput.current, devId = dev?.id;
    if (devId != _lastAudioOutputId) {
      final hadPrev = _lastAudioOutputId != null;
      _lastAudioOutputId = devId;
      if (hadPrev && dev != null) _showAudioToast(dev, next.audioOutput.delivery);
    }
    final fail = next.audioOutput.failure?.reason;
    if (fail != null && fail.isNotEmpty && fail != _lastAudioFailureReason) { _lastAudioFailureReason = fail; showToast(fail, icon: EvIcons.warn); }
    else if (fail == null) { _lastAudioFailureReason = null; }
    final subNotice = next.subtitleSelectionNotice;
    if (subNotice != null && subNotice.revision != _lastSubNoticeRev) { _lastSubNoticeRev = subNotice.revision; showToast(subNotice.message, icon: EvIcons.warn); }
    if (isCreditsActive) {
      _cancelTimers();
      _pauseCardVisible.value = false;
      _stack.clear();
      _clearScrubState();
      if (!_surface.value.isNone) _setSurface(const EvTvPlayerSurface.none());
      return;
    }
    if (genChanged || prev.phase != next.phase || wasOpening != isOpeningOverlayActive || wasCredits != isCreditsActive) {
      _syncTimers(next);
    }
  }

  void _showAudioToast(AudioOutputDevice dev, AudioDelivery delivery) {
    if (dev.kind == AudioOutputKind.bluetooth) {
      showToast('已切到 ${dev.name}', subtitle: '本机解码为立体声 · 再按一下切回功放', icon: EvTvPlayerIcons.headphones);
    } else if (dev.kind == AudioOutputKind.hdmi) {
      final name = dev.name.trim().isNotEmpty ? dev.name.trim() : '功放';
      showToast('已切到 $name', subtitle: delivery == AudioDelivery.passthrough ? 'HDMI 原码直通 · 再按一下切回耳机' : '本机解码 · 再按一下切回耳机', icon: EvTvPlayerIcons.amp);
    } else {
      final raw = dev.name.trim();
      final speakerName = (dev.kind == AudioOutputKind.speaker || raw.isEmpty || raw.toLowerCase().contains('sdk_google')) ? '扬声器' : raw;
      showToast('已切到 $speakerName', subtitle: '本机解码', icon: EvIcons.vol);
    }
  }

  bool _canShowPauseCard(PlaybackSnapshot s) =>
      _hasFirstFrame &&
      s.phase == PlaybackPhase.paused &&
      _surface.value.isNone &&
      !isOpeningOverlayActive &&
      !isCreditsActive &&
      !learningModalActive.value;

  bool _canAutoHide(PlaybackSnapshot s) =>
      s.phase == PlaybackPhase.playing &&
      (_surface.value.kind == EvTvSurfaceKind.bottomBar ||
          _surface.value.kind == EvTvSurfaceKind.scrub) &&
      !hasActiveScrub &&
      !isOpeningOverlayActive &&
      !isCreditsActive &&
      !learningModalActive.value &&
      !_qaFlags.value.pinTransient;

  void _syncTimers(PlaybackSnapshot s) {
    if (_disposed) return;
    if (learningModalActive.value || isCreditsActive || isOpeningOverlayActive) {
      _cancelTimers();
      if (_pauseCardVisible.value) _pauseCardVisible.value = false;
      return;
    }
    if (_canShowPauseCard(s)) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
      if (!_pauseCardVisible.value) {
        _schedulePauseCard();
      }
    } else {
      _pauseCardTimer?.cancel();
      _pauseCardTimer = null;
      if (_pauseCardVisible.value) _pauseCardVisible.value = false;
      if (_canAutoHide(s)) {
        _scheduleAutoHide();
      } else {
        _autoHideTimer?.cancel();
        _autoHideTimer = null;
      }
    }
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    if (_disposed || !_canAutoHide(snapshot.value)) return;
    _autoHideTimer = Timer(controlsAutoHideDelay, () {
      if (!_disposed && _canAutoHide(snapshot.value)) {
        back();
      }
    });
  }

  void _schedulePauseCard() {
    _pauseCardTimer?.cancel();
    _pauseCardTimer = null;
    if (_disposed || !_canShowPauseCard(snapshot.value)) return;
    _pauseCardTimer = Timer(pauseCardDelay, () {
      if (!_disposed && _canShowPauseCard(snapshot.value)) {
        _pauseCardVisible.value = true;
      }
    });
  }

  void pokeInteraction({bool suppressPauseCard = false}) {
    if (_disposed || learningModalActive.value) return;
    reportActivity();
    if (suppressPauseCard && _pauseCardVisible.value) _pauseCardVisible.value = false;
    if (_canShowPauseCard(snapshot.value)) {
      _schedulePauseCard();
    } else if (_canAutoHide(snapshot.value)) {
      _scheduleAutoHide();
    }
  }

  void showControls({bool restoreFocus = true, EvTvPlayerButtonId? focusButton}) {
    if (_disposed || isCreditsActive || isOpeningOverlayActive || learningModalActive.value || _surface.value.isLocked) {
      return;
    }
    reportActivity();
    final target = focusButton ?? lastControlButtonId;
    if (focusButton != null) lastControlButtonId = focusButton;
    final wasHidden = !controlsVisible.value;
    if (_surface.value.kind == EvTvSurfaceKind.bottomBar) {
      _syncTimers(snapshot.value);
    } else if (_surface.value.kind == EvTvSurfaceKind.scrub) {
      replaceTop(const EvTvPlayerSurface.bottomBar());
    } else {
      if (!open(const EvTvPlayerSurface.bottomBar())) return;
    }
    if (restoreFocus || wasHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
          onRequestFocusButton?.call(target);
        }
      });
    }
  }

  void hideControls() => close();

  Future<void> togglePlayPause() async {
    reportActivity();
    if (snapshot.value.phase == PlaybackPhase.paused) {
      _pauseCardVisible.value = false;
      _pauseCardTimer?.cancel();
      _pauseCardTimer = null;
      await session.resume();
    } else {
      await session.pause();
    }
  }

  Future<void> seekBy(Duration delta, {bool showFeedback = true}) async {
    reportActivity();
    if (showFeedback) { delta.isNegative ? seekLeftNonce.value++ : seekRightNonce.value++; }
    if (controlsVisible.value) pokeInteraction(suppressPauseCard: true);
    await session.seekBy(delta);
  }

  Future<void> seekTo(Duration position) async { reportActivity(); await session.seek(position); }
  Future<void> skipIntro() async { reportActivity(); await flowLogic.skipIntro(); }
  Future<void> playPrevious() async { reportActivity(); await flowLogic.playPrevious(); }
  Future<void> playNext({bool finishCurrent = true}) async {
    reportActivity();
    if (finishCurrent) {
      await flowLogic.playNext();
    } else {
      await session.playNext(finishCurrent: false);
    }
  }
  Future<void> dismissCreditsPrompt() async {
    reportActivity();
    await flowLogic.dismissCreditsPrompt(creditsRun: flowLogic.state.creditsRun);
  }
  Future<void> retryOpen() async { reportActivity(); retryAttempt.value++; retryNonce.value++; await session.retryOpen(); }

  Future<void> toggleAudioOutput() async {
    reportActivity(); pokeInteraction(suppressPauseCard: true);
    final before = snapshot.value.audioOutput;
    final hadBt = before.devices.any((d) => d.kind == AudioOutputKind.bluetooth);
    final wasBt = before.current?.kind == AudioOutputKind.bluetooth;
    try {
      await session.toggleAudioOutput();
      final after = snapshot.value.audioOutput;
      if (!wasBt && !hadBt && after.current?.id == before.current?.id && after.failure == null) {
        showToast('未发现已连接的蓝牙耳机', subtitle: '正在打开系统蓝牙设置', icon: EvTvPlayerIcons.bt);
      }
    } on EmbyViewFailure catch (f) { showToast(f.reason, icon: EvIcons.warn); }
    catch (_) { showToast('切换声音输出失败', icon: EvIcons.warn); }
  }

  void setScrubFocused(bool focused) {
    if (_disposed || _scrubFocused.value == focused) return;
    if (focused) {
      if (_surface.value.kind == EvTvSurfaceKind.bottomBar) {
        replaceTop(const EvTvPlayerSurface.scrub());
      } else if (_surface.value.isNone) {
        open(const EvTvPlayerSurface.scrub());
      }
    } else {
      if (_surface.value.kind == EvTvSurfaceKind.scrub) {
        replaceTop(const EvTvPlayerSurface.bottomBar());
      }
    }
  }

  void stepScrub(int direction, {bool isRepeat = false}) {
    if (_disposed || direction == 0) return;
    reportActivity(); _cancelTimers(); _pauseCardVisible.value = false;
    final now = clock();
    final rapid = isRepeat || (_lastScrubDir == direction && _lastScrubStepAt != null && now.difference(_lastScrubStepAt!) <= const Duration(milliseconds: 320));
    _scrubStepStreak = rapid ? _scrubStepStreak + 1 : 1;
    scrubFast.value = rapid; _lastScrubDir = direction; _lastScrubStepAt = now;
    final stepSec = switch (_scrubStepStreak) { <= 3 => 10, <= 7 => 30, <= 12 => 60, _ => 120 };
    final total = snapshot.value.duration ?? Duration.zero, origin = scrubOrigin.value ??= snapshot.value.position;
    final rawMs = (scrubTarget.value ?? origin).inMilliseconds + direction * stepSec * 1000;
    scrubTarget.value = Duration(milliseconds: total > Duration.zero ? rawMs.clamp(0, total.inMilliseconds) : math.max(0, rawMs));
    _scrubSettleTimer?.cancel();
    _scrubSettleTimer = Timer(const Duration(milliseconds: 220), () { if (!_disposed) scrubFast.value = false; });
  }

  Future<void> commitScrub() async {
    if (_disposed) return;
    final target = scrubTarget.value;
    _clearScrubState();
    if (target != null) await session.seek(target);
    _syncTimers(snapshot.value);
  }

  void cancelScrub({bool restoreControlFocus = true}) {
    if (_disposed) return;
    final hadPreview = hasActiveScrub;
    _clearScrubState();
    if (_surface.value.kind != EvTvSurfaceKind.scrub) {
      _syncTimers(snapshot.value);
      return;
    }
    if (!restoreControlFocus) {
      // Exiting scrub bar downward into bottom bar buttons.
      replaceTop(const EvTvPlayerSurface.bottomBar());
      return;
    }
    if (hadPreview) {
      // D3: scrub with preview -> cancel preview, stay on scrub bar without seeking.
      _syncTimers(snapshot.value);
      return;
    }
    // D3: scrub without preview -> Back returns to none and focuses root.
    back();
  }

  void _clearScrubState() {
    _scrubSettleTimer?.cancel(); _scrubSettleTimer = null;
    _scrubStepStreak = 0; _lastScrubDir = 0; _lastScrubStepAt = null;
    scrubFast.value = false; scrubTarget.value = null; scrubOrigin.value = null;
  }

  void openMenu(EvTvPlayerMenuKind kind, {EvTvPlayerButtonId? opener}) {
    if (_disposed || kind == EvTvPlayerMenuKind.none) return;
    final popup = _popupFromMenuKind(kind);
    if (popup == null) return;
    final nextOpener = opener ?? _btnForMenu(kind);
    if (_surface.value.kind == EvTvSurfaceKind.bottomPopup || _surface.value.kind == EvTvSurfaceKind.topDrawer) {
      _menuOpener = nextOpener;
      replaceTop(EvTvPlayerSurface.bottomPopup(popup));
    } else if (open(EvTvPlayerSurface.bottomPopup(popup))) {
      _menuOpener = nextOpener;
    }
  }

  void toggleMenu(EvTvPlayerMenuKind k, {EvTvPlayerButtonId? opener}) =>
      activeMenu.value == k ? closeMenu() : openMenu(k, opener: opener);

  void switchMenu(EvTvPlayerMenuKind k) {
    if (_disposed || k == EvTvPlayerMenuKind.none) return;
    final popup = _popupFromMenuKind(k);
    if (popup == null) return;
    _menuOpener = _btnForMenu(k);
    replaceTop(EvTvPlayerSurface.bottomPopup(popup));
  }

  void closeMenu({bool restoreFocus = true}) {
    if (_disposed || !hasOpenMenu) return;
    final opener = _menuOpener ?? lastControlButtonId;
    _menuOpener = null;
    final entry = _stack.isNotEmpty ? _stack.removeLast() : null;
    const target = EvTvPlayerSurface.bottomBar();
    _setSurface(target);
    _syncTimers(snapshot.value);
    if (restoreFocus && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
      if (_isFocusNodeMounted(entry?.focus)) {
        entry!.focus!.requestFocus();
      } else {
        onRequestDefaultFocus?.call(target);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_disposed && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
            onRequestFocusButton?.call(opener);
          }
        });
      }
    }
  }

  void openDrawer(EvTvPlayerDrawerKind kind, {EvTvPlayerButtonId? opener}) {
    if (_disposed || kind == EvTvPlayerDrawerKind.none) return;
    final tab = _drawerTabFromKind(kind);
    if (tab == null) return;
    final nextOpener = opener ?? _btnForDrawer(kind);
    if (_surface.value.kind == EvTvSurfaceKind.topDrawer || _surface.value.kind == EvTvSurfaceKind.bottomPopup) {
      _drawerOpener = nextOpener;
      replaceTop(EvTvPlayerSurface.topDrawer(tab));
    } else if (open(EvTvPlayerSurface.topDrawer(tab))) {
      _drawerOpener = nextOpener;
    }
  }

  void toggleDrawer(EvTvPlayerDrawerKind k, {EvTvPlayerButtonId? opener}) =>
      activeDrawer.value == k ? closeDrawer() : openDrawer(k, opener: opener);

  void closeDrawer({bool restoreFocus = true}) {
    if (_disposed || !hasOpenDrawer) return;
    final opener = _drawerOpener ?? lastControlButtonId;
    _drawerOpener = null;
    back();
    if (restoreFocus && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && _surface.value.kind == EvTvSurfaceKind.bottomBar) {
          onRequestFocusButton?.call(opener);
        }
      });
    }
  }

  void setLearningMode(bool enabled) {
    if (_disposed || learningMode.value == enabled) return;
    learningMode.value = enabled;
    if (enabled) {
      if (_activeMenu.value == EvTvPlayerMenuKind.speed) back();
      if (_surface.value.kind != EvTvSurfaceKind.leftPanel && _surface.value.kind != EvTvSurfaceKind.modal) {
        showControls(restoreFocus: true, focusButton: EvTvPlayerButtonId.playPause);
      }
    }
  }

  void showToast(String message, {String? subtitle, EvIconData? icon, Duration duration = const Duration(seconds: 3), double? bottomDu}) {
    if (_disposed || message.trim().isEmpty) return;
    _toastTimer?.cancel();
    toast.value = EvTvPlayerToastData(message: message, subtitle: subtitle, icon: icon, bottomDu: bottomDu, nonce: ++_toastNonce);
    _toastTimer = Timer(duration, clearToast);
  }

  void clearToast() { _toastTimer?.cancel(); _toastTimer = null; if (!_disposed && toast.value != null) toast.value = null; }

  bool handleBack() => back();

  static EvTvBottomPopup? _popupFromMenuKind(EvTvPlayerMenuKind k) => switch (k) {
    EvTvPlayerMenuKind.subtitles => EvTvBottomPopup.subs,
    EvTvPlayerMenuKind.audio => EvTvBottomPopup.audio,
    EvTvPlayerMenuKind.speed => EvTvBottomPopup.speed,
    EvTvPlayerMenuKind.learning => EvTvBottomPopup.learn,
    EvTvPlayerMenuKind.none => null,
  };

  static EvTvPlayerMenuKind _menuKindFromPopup(EvTvBottomPopup p) => switch (p) {
    EvTvBottomPopup.subs => EvTvPlayerMenuKind.subtitles,
    EvTvBottomPopup.audio => EvTvPlayerMenuKind.audio,
    EvTvBottomPopup.speed => EvTvPlayerMenuKind.speed,
    EvTvBottomPopup.learn => EvTvPlayerMenuKind.learning,
  };

  static EvTvDrawerTab? _drawerTabFromKind(EvTvPlayerDrawerKind k) => switch (k) {
    EvTvPlayerDrawerKind.episodes => EvTvDrawerTab.episodes,
    EvTvPlayerDrawerKind.chapters => EvTvDrawerTab.chapters,
    EvTvPlayerDrawerKind.cast => EvTvDrawerTab.cast,
    EvTvPlayerDrawerKind.none => null,
  };

  static EvTvPlayerDrawerKind _drawerKindFromTab(EvTvDrawerTab t) => switch (t) {
    EvTvDrawerTab.episodes => EvTvPlayerDrawerKind.episodes,
    EvTvDrawerTab.chapters => EvTvPlayerDrawerKind.chapters,
    EvTvDrawerTab.cast => EvTvPlayerDrawerKind.cast,
  };

  static EvTvPlayerButtonId _btnForMenu(EvTvPlayerMenuKind k) => switch (k) {
    EvTvPlayerMenuKind.subtitles => EvTvPlayerButtonId.subtitles, EvTvPlayerMenuKind.audio => EvTvPlayerButtonId.audio,
    EvTvPlayerMenuKind.speed => EvTvPlayerButtonId.speed, EvTvPlayerMenuKind.learning => EvTvPlayerButtonId.learning,
    EvTvPlayerMenuKind.none => EvTvPlayerButtonId.playPause,
  };

  static EvTvPlayerButtonId _btnForDrawer(EvTvPlayerDrawerKind k) => switch (k) {
    EvTvPlayerDrawerKind.episodes => EvTvPlayerButtonId.episodes, EvTvPlayerDrawerKind.chapters => EvTvPlayerButtonId.chapters,
    EvTvPlayerDrawerKind.cast => EvTvPlayerButtonId.cast, EvTvPlayerDrawerKind.none => EvTvPlayerButtonId.playPause,
  };

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final hooks = List<VoidCallback>.of(_disposeHooks);
    _disposeHooks.clear();
    for (final hook in hooks) { hook(); }
    _qaAware?.qaFlags.removeListener(_onQaFlagsChanged);
    learningMode.removeListener(_syncSubtitleCapture);
    learningModalActive.removeListener(_onLearningModalChanged);
    _cancelTimers(); _toastTimer?.cancel(); _scrubSettleTimer?.cancel();
    unawaited(_sessionSub?.cancel()); unawaited(_subSub?.cancel());
    flowLogic.dispose();
    if (_subtitlePanel != null) { unawaited(_subtitlePanel!.close().catchError((_) {})); _subtitlePanel = null; }
    for (final n in <ChangeNotifier>[
      snapshot, metaSnapshot, creditsState, openingState, subtitleSnapshot,
      _surface, _controlsVisible, _scrubFocused, _pauseCardVisible, _activeMenu, _activeDrawer,
      _pauseHintsNonce, _lockPokeNonce, _introPrompt, _subtitleSafeInsetsDu, _subtitleRightOffsetDu, _qaFlags,
      scrubTarget, scrubOrigin, scrubFast, learningMode, learningModalActive, toast,
      seekLeftNonce, seekRightNonce, retryAttempt, retryNonce, subtitleBottomOverrideDu,
      subtitleFontScale, subtitleTimeOffset,
    ]) { n.dispose(); }
  }
}

final RegExp _kBtBrandPrefix = RegExp(
  r'^(?:Sony|Apple|Bose|Samsung|JBL|Sennheiser|Xiaomi|Huawei|Edifier|Anker|Marshall|Beats)\s+',
  caseSensitive: false,
);

String evTvAudioOutputButtonLabel(AudioOutputSnapshot out) {
  final dev = out.current;
  if (dev == null) return '功放';
  return switch (dev.kind) {
    AudioOutputKind.speaker => '扬声器',
    AudioOutputKind.hdmi => '功放',
    AudioOutputKind.bluetooth => () {
      final short = dev.name.trim().replaceFirst(_kBtBrandPrefix, '').trim();
      return short.isNotEmpty ? short : '蓝牙耳机';
    }(),
    AudioOutputKind.other || AudioOutputKind.unknown => () {
      final raw = dev.name.trim();
      return raw.isEmpty || raw.toLowerCase().contains('sdk_google') ? '输出' : raw;
    }(),
  };
}

({EvIconData icon, String label, bool highlighted}) evTvAudioOutputButtonInfo(AudioOutputSnapshot out) {
  final dev = out.current;
  final label = evTvAudioOutputButtonLabel(out);
  if (dev == null) return (icon: EvTvPlayerIcons.amp, label: label, highlighted: false);
  return switch (dev.kind) {
    AudioOutputKind.bluetooth => (icon: EvTvPlayerIcons.headphones, label: label, highlighted: true),
    AudioOutputKind.hdmi => (icon: EvTvPlayerIcons.amp, label: label, highlighted: false),
    AudioOutputKind.speaker => (icon: EvIcons.vol, label: label, highlighted: false),
    AudioOutputKind.other || AudioOutputKind.unknown => (icon: EvTvPlayerIcons.amp, label: label, highlighted: false),
  };
}
