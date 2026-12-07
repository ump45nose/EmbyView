import 'dart:async';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Theme, Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/logic/player/player_flow_state.dart';
import 'package:moonfin/embyview/logic/player/player_tracks_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_subtitle_overlay.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_anime4k_compare.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_credits_overlay.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_download_speed_overlays.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_live_subtitle_layer.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_pause_overlay.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_playback_stats_popover.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_player_toast.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_seek_feedback.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_skip_intro_overlay.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_audio_video_tabs.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_bottom_sheet.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_person_overlay.dart';

final _kPlayerCinemaThemeData = EvTheme.cinema.toThemeData();

/// Main Stage 5 player control page composing opening transition, video frame,
/// OSD controls, overlays, bottom info/chapter/cast drawer, and the four-tab
/// side panel around [PlaybackSession].
class EvPlayerPage extends StatefulWidget {
  const EvPlayerPage({
    super.key,
    required this.session,
    this.origin,
    this.art,
    this.services,
    this.subtitles,
    this.learning,
    this.preferences,
    this.initialLearningEnabled = false,
    this.initialPanelOpen = false,
    this.initialPanelTab = 'subs',
    this.initialSheetOpen = false,
    this.initialSheetTab = 'chapters',
    this.initialLowerTab,
    this.initialScrubHoverFraction,
    this.initialCompareSplit,
    this.holdOpening = false,
    this.autoTickCredits = true,
    this.autoTickRetry = true,
    this.retryCountdownSeconds = 30,
    this.pauseDelay = const Duration(milliseconds: 1500),
    this.idleHideDelay = const Duration(milliseconds: 3200),
    this.clock = DateTime.now,
    this.onClose,
  });

  final PlaybackSession session;
  final Rect? origin;
  final CardArtwork? art;
  final EmbyViewServices? services;
  final EmbyViewSubtitles? subtitles;
  final EmbyViewLearning? learning;
  final LocalPreferences Function()? preferences;
  final bool initialLearningEnabled;
  final bool initialPanelOpen, initialSheetOpen, holdOpening, autoTickCredits, autoTickRetry;
  final int retryCountdownSeconds;
  final String initialPanelTab, initialSheetTab;
  final String? initialLowerTab;
  final double? initialScrubHoverFraction, initialCompareSplit;
  final Duration pauseDelay, idleHideDelay;
  final DateTime Function() clock;
  final VoidCallback? onClose;

  @override State<EvPlayerPage> createState() => _EvPlayerPageState();
}

class _NotebookVisit {
  _NotebookVisit(this.session, this.generation, this.itemId, this.wasPlaying, this.learning);
  final PlaybackSession session;
  final int generation;
  final bool wasPlaying;
  final String itemId;
  final EmbyViewLearning? learning;
  late final Future<void> pause;
  bool finishing = false;
}

class _PersonVisit {
  _PersonVisit({
    required this.session,
    required this.generation,
    required this.itemId,
    required this.wasPlaying,
    required this.pausedAt,
    required this.credit,
  });
  final PlaybackSession session;
  final int generation;
  final String itemId;
  final bool wasPlaying;
  final Duration pausedAt;
  final PersonCredit credit;
  late final Future<void> pause;
  bool finishing = false;
}

class _EvPlayerPageState extends State<EvPlayerPage> with SingleTickerProviderStateMixin {
  late final AnimationController _openCtrl;
  late final EvFirstFrameTracker _firstFrame;
  final _videoFrameKey = GlobalKey(debugLabel: 'ev_player_video_frame');
  final _focusNode = FocusNode(debugLabel: 'ev_player_page_focus');

  late PlaybackSnapshot _snap;
  late final ValueNotifier<PlaybackSnapshot> _snapNotifier;
  StreamSubscription<PlaybackSnapshot>? _sessionSub;
  EmbyViewServices? _boundServices;
  EmbyViewSubtitles? _boundSubtitles;
  PlayerFlowLogic? _flowLogic;
  PlayerTracksLogic? _tracksLogic;
  bool _logicBound = false;
  AiRunState? _lastAiState;
  late final EvLearningController _learningCtrl;

  late bool _panelOpen = widget.initialPanelOpen, _compareActive = widget.initialCompareSplit != null, _comparePersistent = widget.initialCompareSplit != null;
  late bool _sheetOpen = widget.initialSheetOpen && !widget.initialPanelOpen;
  late String _panelTab = widget.initialPanelTab;
  late String _sheetTab = _normalizeSheetTab(widget.initialSheetTab);
  EvPlayerPopoverKind? _activePopover;
  int _popoverHighlightIndex = -1;
  int _vocabCount = 0;
  String? _panelLowerTabOverride;
  late double _compareSplit = (widget.initialCompareSplit ?? 0.5).clamp(0.04, 0.96);
  bool _openingDone = false, _controlsVisible = true, _pauseCardVisible = false, _infoOverlayOpen = false;
  bool _appliedTargetSubtitleHints = false;
  bool _screenLocked = false, _lockPillVisible = false, _lockPillHovered = false, _statsOpen = false;
  bool _scrubHovering = false, _scrubbing = false, _bottomBarHover = false, _flashAuroraTip = false, _toastVisible = false;
  bool _autoCompareSwept = false;
  int _seekLeftNonce = 0, _seekRightNonce = 0, _compareSweepNonce = 0;
  int _retryAttempt = 1, _retryNonce = 0;
  String _toastMessage = '';
  KeyEvent? _lastHandledKeyEvent;
  EvIconData? _toastIcon;
  Timer? _idleTimer, _pauseTimer, _toastTimer, _auroraFlashTimer, _lockPillTimer;
  late final EvPlayerMenuDelegate _menuDelegate;
  _NotebookVisit? _notebookVisit;
  _PersonVisit? _personVisit;
  bool _leavingPlayer = false;

  static String _normalizeSheetTab(String tab) {
    if (tab == 'episodes') return 'episodes';
    if (tab == 'cast') return 'cast';
    return 'chapters';
  }

  PlayerFlowLogic get _flow => _flowLogic!;
  PlayerFlowState? get _flowState => _flowLogic?.state;

  bool get _hasEpisodes =>
      _flowState?.hasEpisodes ??
      ((_snap.item?.seriesId ?? _snap.target.seriesId)?.isNotEmpty == true ||
          _snap.item?.kind == MediaKind.episode ||
          _snap.nextEpisode != null ||
          _snap.previousEpisode != null);

  bool get _creditsActive => _snap.creditsPrompt == CreditsPromptState.countingDown && _snap.nextEpisode != null;
  bool get _failed => _snap.phase == PlaybackPhase.failed;
  bool get _isOpeningDone => _openingDone && !widget.holdOpening && !_failed;
  bool get _sheetActive => _sheetOpen && !_creditsActive && !_failed && !_screenLocked;
  bool get _popoverActive => _activePopover != null && !_creditsActive && !_failed && !_screenLocked;
  bool get _showPauseInfo =>
      ((_pauseCardVisible && !_learningCtrl.enabled) || _infoOverlayOpen) &&
      !_creditsActive && !_failed && !_sheetActive && !_popoverActive && !_screenLocked && _personVisit == null;
  bool get _scrubActive => _scrubHovering || _scrubbing || widget.initialScrubHoverFraction != null;
  bool get _skipIntroVisible =>
      _flowState?.showSkipIntro(
        openingDone: _isOpeningDone,
        blocked: _screenLocked || _showPauseInfo || _sheetActive || _popoverActive || _scrubActive ||
            _personVisit != null || _notebookVisit != null,
      ) ??
      (_snap.canSkipIntro && _isOpeningDone && !_creditsActive && !_screenLocked &&
          !_showPauseInfo && !_sheetActive && !_popoverActive && !_scrubActive &&
          _personVisit == null && _notebookVisit == null);
  SubtitleSnapshot? get _activeSubSnap => _tracksLogic?.state.subtitleSnapshot;
  ShortcutBindings get _shortcuts => _learningCtrl.shortcuts;

  @override
  void initState() {
    super.initState();
    final skip = widget.holdOpening || widget.initialPanelOpen || widget.initialSheetOpen || widget.initialCompareSplit != null || widget.initialScrubHoverFraction != null;
    _openCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: skip ? 1.0 : 0.0);
    if (!skip) _openCtrl.forward();
    _snap = widget.session.snapshot;
    _snapNotifier = ValueNotifier<PlaybackSnapshot>(_snap);
    _learningCtrl = EvLearningController(
      session: widget.session,
      learning: widget.learning,
      preferences: widget.preferences,
      onToast: (msg) => _showToast(msg, icon: EvIcons.book),
      onCueJump: _onCueJump,
    );
    if (widget.initialLearningEnabled) {
      _learningCtrl.setEnabled(true);
    }
    _learningCtrl.addListener(_onLearningChanged);
    _learningCtrl.syncPlayback(_snap, _activeSubSnap);
    final openedAt = identical(widget.clock, DateTime.now) ? EvPlayer.lastOpenedAt : null;
    _firstFrame = EvFirstFrameTracker(clock: widget.clock, startedAt: openedAt);
    _observeFirstFrame(_snap);
    _sessionSub = widget.session.changes.listen(_onSessionSnapshot, onDone: _discardVisitsOnDone);
    _syncPauseState(_snap);
    if (_snap.phase == PlaybackPhase.playing) _scheduleIdleHide();
    _menuDelegate = EvPlayerMenuDelegate(
      togglePlayPause: _togglePlayPause,
      seekBack10: () => _seekBy(const Duration(seconds: -10)),
      seekForward10: () => _seekBy(const Duration(seconds: 10)),
      previousCue: () {
        _learningCtrl.jumpPreviousCue();
        _pokeControls();
      },
      nextCue: () {
        _learningCtrl.jumpNextCue();
        _pokeControls();
      },
      nextEpisode: () {
        if (_snap.nextEpisode != null) {
          unawaited(_flow.playNext());
          _pokeControls();
        }
      },
      toggleSubtitlePanel: () => _togglePanelTab('subs'),
      triggerAiSubtitle: _triggerAiSubtitleFromMenu,
      toggleAnime4k: () {
        unawaited(widget.session.setAnime4k(!_snap.anime4k.requested));
        _pokeControls();
      },
      toggleFullscreen: () {
        if (_notebookVisit != null || _personVisit != null) return;
        unawaited(widget.session.setFullscreen(!_snap.fullscreen));
        _pokeControls();
      },
      handleBack: _handleEscapeOrBack,
      closePlayer: _handleClose,
      isFailed: () => _snap.phase == PlaybackPhase.failed || _notebookVisit != null || _personVisit != null,
    );
    EvPlayer.registerActivePlayer(_menuDelegate);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  void _discardVisitsOnDone() {
    _discardNotebook();
    _discardPersonVisit();
  }

  void _triggerAiSubtitleFromMenu() {
    if (!_panelOpen || _panelTab != 'subs') {
      setState(() {
        _panelOpen = true;
        _panelTab = 'subs';
        _sheetOpen = false;
        _statsOpen = false;
      });
    }
    _pokeControls();
    final tracks = _tracksLogic;
    if (tracks != null && tracks.state.hasSubtitlePanel && !tracks.state.aiActive) {
      unawaited(_startAiSubtitle(tracks));
    }
  }

  Future<void> _startAiSubtitle(PlayerTracksLogic tracks) async {
    await tracks.startAi();
    if (!mounted || !identical(_tracksLogic, tracks)) return;
    final err = tracks.state.operation(TrackAction.startAi).error;
    if (err != null) _showToast(err);
  }

  EmbyViewServices? _resolveServices(EmbyViewServices? scopeServices) =>
      widget.services ?? scopeServices;

  LocalPreferences Function() _resolvePreferences(EmbyViewServices? scopeServices) {
    if (widget.preferences != null) return widget.preferences!;
    final services = _resolveServices(scopeServices);
    if (services != null) return () => services.preferences.current;
    return () => const LocalPreferences();
  }

  void _rebindLogic({
    required EmbyViewServices? services,
    required EmbyViewSubtitles? subtitles,
    required bool sessionChanged,
  }) {
    if (!_logicBound || sessionChanged || !identical(services, _boundServices)) {
      _flowLogic?.dispose();
      _boundServices = services;
      _flowLogic = PlayerFlowLogic(services: services, session: widget.session);
    }
    if (!_logicBound || sessionChanged || !identical(subtitles, _boundSubtitles)) {
      _tracksLogic?.removeListener(_onTracksChanged);
      _tracksLogic?.dispose();
      _boundSubtitles = subtitles;
      _tracksLogic = PlayerTracksLogic(
        services: services,
        session: widget.session,
        subtitles: subtitles,
      );
      _lastAiState = _tracksLogic!.state.ai?.state;
      _tracksLogic!.addListener(_onTracksChanged);
      _learningCtrl.syncPlayback(_snap, _activeSubSnap);
    }
    _logicBound = true;
  }

  void _onTracksChanged() {
    if (!mounted) return;
    final sub = _activeSubSnap;
    final nextAi = sub?.ai?.state;
    _learningCtrl.syncPlayback(_snap, sub);
    if (nextAi == AiRunState.generating && _lastAiState != AiRunState.generating) {
      _auroraFlashTimer?.cancel();
      _flashAuroraTip = true;
      _showToast('AI 字幕正在生成', icon: EvIcons.ok);
      _auroraFlashTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _flashAuroraTip = false);
      });
    }
    _lastAiState = nextAi;
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scopeServices = EvScope.maybeOf(context)?.services;
    final resolvedServices = _resolveServices(scopeServices);
    if (_notebookVisit case final visit?) {
      if (!identical(visit.learning, widget.learning ?? resolvedServices?.learning)) _discardNotebook();
    }
    final nextSubs = widget.subtitles ?? resolvedServices?.subtitles;
    _rebindLogic(services: resolvedServices, subtitles: nextSubs, sessionChanged: false);
    _learningCtrl.rebind(
      session: widget.session,
      learning: widget.learning ?? resolvedServices?.learning,
      preferences: _resolvePreferences(scopeServices),
    );
    if (_sheetOpen) {
      scheduleMicrotask(() {
        if (!mounted || !_sheetOpen) return;
        _ensureSheetDataLoaded();
        if (_sheetTab == 'episodes') _ensureEpisodesLoaded();
      });
    }
  }

  @override
  void didUpdateWidget(EvPlayerPage old) {
    super.didUpdateWidget(old);
    final scopeServices = EvScope.maybeOf(context)?.services;
    final resolvedServices = _resolveServices(scopeServices);
    final sessionChanged = !identical(old.session, widget.session);
    final nextSubs = widget.subtitles ?? resolvedServices?.subtitles;
    if (sessionChanged) {
      _discardNotebook();
      _discardPersonVisit();
      _leavingPlayer = false;
      unawaited(_sessionSub?.cancel());
      _snap = widget.session.snapshot;
      _snapNotifier.value = _snap;
      _retryAttempt = 1;
      _retryNonce = 0;
      _sheetOpen = false;
      _resetForGeneration(_snap);
      _learningCtrl.rebind(
        session: widget.session,
        learning: widget.learning ?? resolvedServices?.learning,
        preferences: _resolvePreferences(scopeServices),
      );
      _learningCtrl.resetForGeneration();
      _sessionSub = widget.session.changes.listen(_onSessionSnapshot, onDone: _discardVisitsOnDone);
    }
    _rebindLogic(services: resolvedServices, subtitles: nextSubs, sessionChanged: sessionChanged);
    if (sessionChanged) {
      _learningCtrl.syncPlayback(_snap, _activeSubSnap);
    }
    if (!identical(old.learning, widget.learning)) _discardNotebook();
    if (!identical(old.learning, widget.learning) ||
        !identical(old.preferences, widget.preferences) ||
        !identical(old.services, widget.services)) {
      _learningCtrl.rebind(
        learning: widget.learning ?? resolvedServices?.learning,
        preferences: _resolvePreferences(scopeServices),
      );
    }
    if (_sheetOpen) {
      scheduleMicrotask(() {
        if (!mounted || !_sheetOpen) return;
        _ensureSheetDataLoaded();
        if (_sheetTab == 'episodes') _ensureEpisodesLoaded();
      });
    }
  }

  void _onCueJump(
    CueJumpDirection direction,
    BilingualCue cue, {
    required bool isBoundary,
    required bool replaying,
  }) {
    final ts = evFormatPlayerTime(cue.start);
    final icon = direction == CueJumpDirection.previous
        ? EvIcons.prevCue
        : EvIcons.nextCue;
    final msg = switch ((direction, isBoundary, replaying)) {
      (CueJumpDirection.previous, true, _) => '已经是第一句 · $ts',
      (CueJumpDirection.previous, false, true) => '重播本句 · $ts',
      (CueJumpDirection.previous, false, false) => '上一句 · $ts',
      (CueJumpDirection.next, true, _) => '已经是最后一句',
      (CueJumpDirection.next, false, _) => '下一句 · $ts',
    };
    _showToast(msg, icon: icon);
  }

  void _setScreenLocked(bool value) {
    if (_screenLocked == value) return;
    _screenLocked = value;
    _learningCtrl.setScreenLocked(value);
    if (value) {
      _idleTimer?.cancel();
      _controlsVisible = false;
      _panelOpen = false;
      _sheetOpen = false;
      _activePopover = null;
      _popoverHighlightIndex = -1;
      _statsOpen = false;
      _pauseCardVisible = false;
      _infoOverlayOpen = false;
      _compareActive = false;
      _lockPillVisible = true;
      _lockPillHovered = false;
      _scheduleLockPillHide();
      _discardPersonVisit(notify: false);
    } else {
      _lockPillTimer?.cancel();
      _lockPillTimer = null;
      _lockPillVisible = false;
      _lockPillHovered = false;
      _controlsVisible = true;
      _scheduleIdleHide();
    }
    _reclaimPlayerFocus();
    final lockKey = _shortcuts.shortLabelFor(ShortcutAction.toggleScreenLock);
    final unlockHint = lockKey == null
        ? '已锁定画面 · 点右上角胶囊解锁'
        : '已锁定画面 · 按 $lockKey 或点右上角胶囊解锁';
    _showToast(
      value ? unlockHint : '已解除锁定',
      icon: value ? EvIcons.lock : EvIcons.unlock,
    );
  }

  void _onLearningChanged() {
    if (!mounted) return;
    if (_learningCtrl.enabled && _pauseCardVisible) {
      _pauseCardVisible = false;
    }
    setState(() {});
  }

  void _toggleLearningMode() {
    final willEnable = !_learningCtrl.enabled;
    _learningCtrl.toggleEnabled();
    if (willEnable && _learningCtrl.enabled) {
      final closePanel = _panelOpen && _panelTab == 'subs';
      final closePopover = _activePopover == EvPlayerPopoverKind.subs;
      if (closePanel || closePopover) {
        setState(() {
          if (closePanel) _panelOpen = false;
          if (closePopover) {
            _activePopover = null;
            _popoverHighlightIndex = -1;
          }
        });
      }
    }
    _reclaimPlayerFocus();
    _pokeControls();
  }

  void _observeFirstFrame(PlaybackSnapshot snap) => _firstFrame.observe(snap, onRecorded: () {
    if (!mounted) return;
    setState(() => _openingDone = true);
    _applyTargetSubtitleHintsIfNeeded(snap);
    _pokeControls();
  });

  void _applyTargetSubtitleHintsIfNeeded(PlaybackSnapshot snap) {
    if (_appliedTargetSubtitleHints) return;
    final target = snap.target;
    final wantsTrack = target.preferredSubtitleStreamIndex != null;
    if (wantsTrack && snap.subtitleTracks.isEmpty) return;
    _appliedTargetSubtitleHints = true;
    if (target.openSubtitleSearch) {
      _openPanelTab('subs', lowerTab: 'search');
      return;
    }
    if (target.startAiSubtitle) {
      _triggerAiSubtitleFromMenu();
      return;
    }
    if (target.preferredSubtitleOff) {
      unawaited(_selectTrack(null));
      return;
    }
    final idx = target.preferredSubtitleStreamIndex;
    if (idx != null) {
      final match = snap.subtitleTracks.where((t) => t.id == '$idx' || t.id.endsWith(':$idx') || t.id.endsWith('_$idx')).firstOrNull ??
          (idx >= 0 && idx < snap.subtitleTracks.length ? snap.subtitleTracks[idx] : null);
      if (match != null) {
        unawaited(_selectTrack(match.id));
      }
    }
  }

  void _resetForGeneration(PlaybackSnapshot next) {
    _pauseTimer?.cancel(); _pauseTimer = null;
    _auroraFlashTimer?.cancel(); _auroraFlashTimer = null;
    _toastTimer?.cancel(); _toastTimer = null;
    _firstFrame.reset(generation: next.generation);
    _openingDone = _pauseCardVisible = _infoOverlayOpen = _flashAuroraTip = _compareActive = _comparePersistent = _statsOpen = _sheetOpen = false;
    _appliedTargetSubtitleHints = false;
    _activePopover = null;
    _popoverHighlightIndex = -1;
    _toastVisible = _scrubHovering = _scrubbing = _autoCompareSwept = false;
    _compareSplit = 0.5;
    _observeFirstFrame(next);
  }

  static bool _sameTracks(List<PlaybackTrack> a, List<PlaybackTrack> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _isPureProgressTick(PlaybackSnapshot prev, PlaybackSnapshot next) =>
      prev.generation == next.generation &&
      prev.phase == next.phase &&
      prev.target == next.target &&
      prev.item == next.item &&
      prev.duration == next.duration &&
      prev.firstFrameLatency == next.firstFrameLatency &&
      prev.quality == next.quality &&
      prev.selectedAudioId == next.selectedAudioId &&
      prev.selectedSubtitleId == next.selectedSubtitleId &&
      prev.secondarySubtitleId == next.secondarySubtitleId &&
      prev.subtitleOverlayId == next.subtitleOverlayId &&
      prev.subtitleSelectionNotice == next.subtitleSelectionNotice &&
      prev.volume == next.volume &&
      prev.muted == next.muted &&
      prev.playbackSpeed == next.playbackSpeed &&
      prev.zoomMode == next.zoomMode &&
      prev.stats == next.stats &&
      prev.nativeSubtitlesSuppressed == next.nativeSubtitlesSuppressed &&
      prev.liveNativeSubtitle == next.liveNativeSubtitle &&
      prev.previousEpisode == next.previousEpisode &&
      prev.nextEpisode == next.nextEpisode &&
      prev.creditsPrompt == next.creditsPrompt &&
      prev.canSkipIntro == next.canSkipIntro &&
      prev.introRange?.start == next.introRange?.start &&
      prev.introRange?.end == next.introRange?.end &&
      prev.fullscreen == next.fullscreen &&
      prev.pictureInPicture == next.pictureInPicture &&
      prev.anime4k == next.anime4k &&
      prev.failure == next.failure &&
      identical(prev.chapters, next.chapters) &&
      _sameTracks(prev.audioTracks, next.audioTracks) &&
      _sameTracks(prev.subtitleTracks, next.subtitleTracks);

  void _onSessionSnapshot(PlaybackSnapshot next) {
    if (!mounted) return;
    final prev = _snap, genChanged = next.generation != prev.generation;
    if (_openingDone && _isPureProgressTick(prev, next)) {
      _snap = next;
      _snapNotifier.value = next;
      _learningCtrl.syncPlayback(next, _activeSubSnap);
      return;
    }
    if (genChanged || next.target.itemId != prev.target.itemId ||
        next.phase == PlaybackPhase.failed || next.phase == PlaybackPhase.ended) {
      _discardNotebook();
      _discardPersonVisit();
    }
    final itemChanged = next.target.itemId != prev.target.itemId;
    final wasCredits = prev.creditsPrompt == CreditsPromptState.countingDown && prev.nextEpisode != null;
    final nowCredits = next.creditsPrompt == CreditsPromptState.countingDown && next.nextEpisode != null;
    var closedPanel = false;
    setState(() {
      _snap = next;
      _snapNotifier.value = next;
      if (itemChanged || next.phase == PlaybackPhase.playing) {
        _retryAttempt = 1;
      }
      if (itemChanged) {
        _sheetOpen = false;
        _activePopover = null;
        _popoverHighlightIndex = -1;
        _infoOverlayOpen = false;
      }
      genChanged ? _resetForGeneration(next) : _observeFirstFrame(next);
      if (_openingDone && !_appliedTargetSubtitleHints) {
        _applyTargetSubtitleHintsIfNeeded(next);
      }
      if (nowCredits || next.phase == PlaybackPhase.failed) {
        closedPanel = _panelOpen || _sheetOpen || _infoOverlayOpen || _activePopover != null;
        _panelOpen = _sheetOpen = _statsOpen = _pauseCardVisible = _infoOverlayOpen = _compareActive = false;
        _activePopover = null;
        _popoverHighlightIndex = -1;
        _pauseTimer?.cancel(); _pauseTimer = null;
        _discardPersonVisit(notify: false);
      }
      if (next.anime4k.state != Anime4kState.active && _compareActive && widget.initialCompareSplit == null) _compareActive = false;
    });
    if (closedPanel) _reclaimPlayerFocus();
    if (!genChanged) {
      _handleAnime4kTransition(prev.anime4k, next.anime4k);
      final notice = next.subtitleSelectionNotice;
      if (notice != null && notice != prev.subtitleSelectionNotice &&
          widget.session.snapshot.subtitleSelectionNotice == notice) {
        _showToast(notice.message, icon: EvIcons.info);
      }
    }
    _syncPauseState(next);
    _learningCtrl.syncPlayback(next, _activeSubSnap);
    if ((next.phase == PlaybackPhase.playing && prev.phase != PlaybackPhase.playing) ||
        (!genChanged && wasCredits && !nowCredits)) {
      _pokeControls();
    }
  }

  void _handleAnime4kTransition(Anime4kSnapshot prev, Anime4kSnapshot next) {
    if (next.state == Anime4kState.active && prev.state != Anime4kState.active) {
      _showToast('Anime4K 已开启', icon: EvIcons.ok);
      if (next.comparison == ComparisonState.available && !_autoCompareSwept) {
        _autoCompareSwept = true;
        _startCompare(persistent: false);
      }
    } else if (next.state == Anime4kState.active &&
        next.comparison == ComparisonState.available &&
        prev.comparison != ComparisonState.available &&
        !_autoCompareSwept) {
      _autoCompareSwept = true;
      _startCompare(persistent: false);
    } else if (next.requested && next.state != Anime4kState.active && next.state != Anime4kState.pending &&
        (!prev.requested || prev.state != next.state || prev.reason != next.reason)) {
      _showToast(next.reason?.trim().isNotEmpty == true ? next.reason!.trim() : EvVideoTab.stateLabel(next.state), icon: EvIcons.info);
    } else if (!next.requested && prev.requested) {
      _showToast('Anime4K 已关闭');
    }
  }

  void _syncPauseState(PlaybackSnapshot snap) {
    if (snap.phase == PlaybackPhase.paused && !_creditsActive && !_sheetOpen && _personVisit == null) {
      if (!_pauseCardVisible && _pauseTimer == null) {
        _pauseTimer = Timer(widget.pauseDelay, () {
          _pauseTimer = null;
          if (mounted && _snap.phase == PlaybackPhase.paused && !_creditsActive && !_sheetOpen && _personVisit == null) {
            setState(() => _pauseCardVisible = true);
            _ensureSheetDataLoaded();
          }
        });
      }
    } else {
      _pauseTimer?.cancel(); _pauseTimer = null;
      if (_pauseCardVisible) setState(() => _pauseCardVisible = false);
    }
  }

  void _handlePointerActivity() {
    if (_screenLocked) {
      _pokeLockPill();
      return;
    }
    _pokeControls();
  }

  void _pokeLockPill() {
    if (!_screenLocked) return;
    if (!_lockPillVisible) setState(() => _lockPillVisible = true);
    _scheduleLockPillHide();
  }

  void _scheduleLockPillHide([Duration delay = const Duration(milliseconds: 2400)]) {
    _lockPillTimer?.cancel();
    _lockPillTimer = Timer(delay, () {
      _lockPillTimer = null;
      if (mounted && _screenLocked && !_lockPillHovered && _lockPillVisible) {
        setState(() => _lockPillVisible = false);
      }
    });
  }

  void _setLockPillHovered(bool hovered) {
    if (_lockPillHovered == hovered) return;
    _lockPillHovered = hovered;
    if (hovered) {
      _lockPillTimer?.cancel();
      _lockPillTimer = null;
      if (!_lockPillVisible) {
        setState(() => _lockPillVisible = true);
      }
    } else {
      _scheduleLockPillHide(const Duration(milliseconds: 1200));
    }
  }

  void _pokeControls() {
    if (_screenLocked) return;
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleIdleHide();
  }

  void _scheduleIdleHide() {
    _idleTimer?.cancel();
    _idleTimer = Timer(widget.idleHideDelay, () {
      if (mounted && !_panelOpen && !_sheetOpen && _activePopover == null && !_statsOpen && !_infoOverlayOpen && _personVisit == null && _snap.phase == PlaybackPhase.playing && !_bottomBarHover && !_scrubbing && !_creditsActive && widget.initialScrubHoverFraction == null) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  Future<void> _selectTrack(String? id, {bool audio = false, bool secondary = false}) async {
    final tracks = _tracksLogic;
    if (tracks == null) return;
    final action = audio
        ? TrackAction.selectAudio
        : secondary
        ? TrackAction.selectSecondarySubtitle
        : TrackAction.selectSubtitle;
    await (audio
        ? tracks.selectAudio(id!)
        : secondary
        ? tracks.selectSecondarySubtitle(id)
        : tracks.selectSubtitle(id));
    if (!mounted || !identical(_tracksLogic, tracks)) return;
    final err = tracks.state.operation(action).error;
    if (err != null) _showToast(err);
  }

  void _showToast(String message, {EvIconData? icon}) {
    _toastTimer?.cancel();
    setState(() { _toastMessage = message; _toastIcon = icon; _toastVisible = true; });
    _toastTimer = Timer(const Duration(milliseconds: 3200), () { if (mounted) setState(() => _toastVisible = false); });
  }

  void _togglePlayPause() { unawaited(_snap.phase == PlaybackPhase.playing ? widget.session.pause() : widget.session.resume()); _pokeControls(); }
  void _seekBy(Duration d) { unawaited(widget.session.seekBy(d)); setState(() => d.isNegative ? _seekLeftNonce++ : _seekRightNonce++); _pokeControls(); }

  void _adjustVolume(double delta) {
    final next = (_snap.volume + delta).clamp(0.0, 1.0);
    if (_snap.muted && delta > 0) unawaited(widget.session.setMuted(false));
    unawaited(widget.session.setVolume(next));
    _showToast('音量 ${(next * 100).round()}%', icon: next <= 0 ? EvIcons.mute : EvIcons.vol);
    _pokeControls();
  }

  void _setPlaybackSpeed(double speed) {
    unawaited(widget.session.setPlaybackSpeed(speed));
    _showToast('播放倍速 ${evFormatPlaybackSpeed(speed)}', icon: EvIcons.slowSpeed);
    _pokeControls();
  }

  void _setZoomMode(VideoZoomMode mode) {
    unawaited(widget.session.setZoomMode(mode));
    _showToast('画面比例 · ${evZoomModeLabel(mode)}', icon: EvIcons.image);
    _pokeControls();
  }

  void _toggleStats() {
    setState(() {
      _statsOpen = !_statsOpen;
      if (_statsOpen) {
        _panelOpen = false;
        _sheetOpen = false;
        _activePopover = null;
        _popoverHighlightIndex = -1;
        _infoOverlayOpen = false;
      }
    });
    _pokeControls();
  }

  void _closeStats() {
    if (!_statsOpen) return;
    setState(() => _statsOpen = false);
    _reclaimPlayerFocus();
    _pokeControls();
  }

  void _togglePopover(EvPlayerPopoverKind kind) {
    if (_activePopover == kind) {
      _closePopover();
      return;
    }
    setState(() {
      _activePopover = kind;
      _popoverHighlightIndex = _initialPopoverIndex(kind);
      _sheetOpen = false;
      _panelOpen = false;
      _statsOpen = false;
      _infoOverlayOpen = false;
      _controlsVisible = true;
    });
    _idleTimer?.cancel();
    if (kind == EvPlayerPopoverKind.learn) {
      _refreshVocabCount();
    }
  }

  void _closePopover() {
    if (_activePopover == null) return;
    setState(() {
      _activePopover = null;
      _popoverHighlightIndex = -1;
    });
    _reclaimPlayerFocus();
    _pokeControls();
  }

  int _initialPopoverIndex(EvPlayerPopoverKind kind) {
    if (kind == EvPlayerPopoverKind.subs) {
      if (_snap.selectedSubtitleId == null) return 0;
      final idx = _snap.subtitleTracks.indexWhere((t) => t.id == _snap.selectedSubtitleId);
      return idx >= 0 ? idx + 1 : 0;
    }
    if (kind == EvPlayerPopoverKind.audio) {
      final idx = _snap.audioTracks.indexWhere((t) => t.id == _snap.selectedAudioId);
      return idx >= 0 ? idx : 0;
    }
    return -1;
  }

  void _stepPopoverHighlight(int delta) {
    final kind = _activePopover;
    final count = EvPlayerQuickPopover.selectableCount(kind, _snap);
    if (count <= 0) return;
    final cur = _popoverHighlightIndex < 0 ? 0 : _popoverHighlightIndex;
    final next = (cur + delta) % count;
    setState(() => _popoverHighlightIndex = next < 0 ? next + count : next);
  }

  void _confirmPopoverHighlight() {
    final kind = _activePopover;
    final idx = _popoverHighlightIndex;
    if (kind == EvPlayerPopoverKind.subs) {
      if (idx == 0) {
        unawaited(_selectTrack(null));
        _closePopover();
      } else if (idx > 0 && idx - 1 < _snap.subtitleTracks.length) {
        unawaited(_selectTrack(_snap.subtitleTracks[idx - 1].id));
        _closePopover();
      }
    } else if (kind == EvPlayerPopoverKind.audio) {
      if (idx >= 0 && idx < _snap.audioTracks.length) {
        unawaited(_selectTrack(_snap.audioTracks[idx].id, audio: true));
        _closePopover();
      }
    }
  }

  void _refreshVocabCount() {
    final learning = widget.learning ?? EvScope.maybeOf(context)?.services.learning;
    if (learning == null) return;
    setState(() => _vocabCount = learning.vocab.length);
  }

  void _openPanelTab(String tab, {String? lowerTab}) {
    setState(() {
      _panelOpen = true;
      _panelTab = tab;
      _panelLowerTabOverride = lowerTab;
      _sheetOpen = false;
      _activePopover = null;
      _popoverHighlightIndex = -1;
      _statsOpen = false;
      _infoOverlayOpen = false;
    });
    _pokeControls();
  }

  void _playPreviousEpisode() {
    unawaited(_flow.playPrevious());
    _pokeControls();
  }

  void _toggleInfoOverlay() {
    if (_infoOverlayOpen) {
      _closeInfoOverlay();
    } else {
      setState(() {
        _infoOverlayOpen = true;
        _panelOpen = false;
        _sheetOpen = false;
        _activePopover = null;
        _popoverHighlightIndex = -1;
        _statsOpen = false;
        _controlsVisible = true;
      });
      _idleTimer?.cancel();
      _ensureSheetDataLoaded();
    }
  }

  void _closeInfoOverlay() {
    if (!_infoOverlayOpen) return;
    setState(() => _infoOverlayOpen = false);
    _reclaimPlayerFocus();
    _pokeControls();
  }

  void _reclaimPlayerFocus() {
    if (_focusNode.canRequestFocus) _focusNode.requestFocus();
  }

  void _closePanel() {
    if (_panelOpen) setState(() => _panelOpen = false);
    _reclaimPlayerFocus();
    _pokeControls();
  }

  void _togglePanelTab(String tab) {
    final closing = _panelOpen && _panelTab == tab;
    if (closing) {
      _closePanel();
    } else {
      _openPanelTab(tab);
    }
  }

  void _toggleSheetTab(String tab) {
    final normalized = _normalizeSheetTab(tab);
    if (_sheetOpen && _sheetTab == normalized) {
      _closeSheet();
    } else {
      _openSheet(tab: normalized);
    }
  }

  void _openSheet({String? tab}) {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    setState(() {
      _sheetOpen = true;
      if (tab != null) _sheetTab = _normalizeSheetTab(tab);
      _panelOpen = false;
      _activePopover = null;
      _popoverHighlightIndex = -1;
      _statsOpen = false;
      _pauseCardVisible = false;
      _infoOverlayOpen = false;
      _controlsVisible = true;
    });
    _idleTimer?.cancel();
    _ensureSheetDataLoaded();
    if (_sheetTab == 'episodes') {
      _ensureEpisodesLoaded();
    }
  }

  void _closeSheet() {
    if (_sheetOpen) setState(() => _sheetOpen = false);
    _reclaimPlayerFocus();
    _pokeControls();
    _syncPauseState(_snap);
  }

  void _selectSheetTab(String tab) {
    final normalized = _normalizeSheetTab(tab);
    if (_sheetTab == normalized) return;
    setState(() => _sheetTab = normalized);
    _ensureSheetDataLoaded();
    if (normalized == 'episodes') {
      _ensureEpisodesLoaded();
    }
  }

  void _ensureEpisodesLoaded() {
    unawaited(_flowLogic?.loadEpisodes());
  }

  void _selectSheetSeason(int index) {
    unawaited(_flowLogic?.selectSeason(index));
  }

  Future<void> _selectSheetEpisode(EpisodeCard ep) async {
    _closeSheet();
    final flow = _flowLogic;
    if (flow == null) return;
    await flow.playEpisode(ep);
    if (!mounted || !identical(_flowLogic, flow)) return;
    final target = flow.takeReplacementTarget();
    if (target != null) {
      EvPlayer.replaceActiveTarget(context, widget.session, target);
    }
  }

  void _ensureSheetDataLoaded() {
    unawaited(_flowLogic?.loadCast());
  }

  Future<void> _toggleSheetFavorite() async {
    final flow = _flowLogic;
    if (flow == null) return;
    final res = await flow.toggleFavorite();
    if (!mounted || !identical(_flowLogic, flow)) return;
    if (res.ok) {
      _showToast(res.value ? '已加入收藏' : '已取消收藏', icon: EvIcons.heart);
    } else if (res.error != null) {
      _showToast(res.error!, icon: EvIcons.info);
    }
  }

  Future<void> _toggleSheetPlayed() async {
    final flow = _flowLogic;
    if (flow == null) return;
    final res = await flow.togglePlayed();
    if (!mounted || !identical(_flowLogic, flow)) return;
    if (res.ok) {
      _showToast(res.value ? '已标为已看' : '已取消已看', icon: EvIcons.check);
    } else if (res.error != null) {
      _showToast(res.error!, icon: EvIcons.info);
    }
  }

  Future<void> _seekToChapter(ChapterMark chapter) async {
    final flow = _flowLogic;
    if (flow == null) return;
    final seeked = await flow.seekChapter(chapter);
    if (!mounted || !identical(_flowLogic, flow) || !seeked) return;
    _showToast('已跳转至 ${evFormatPlayerTime(chapter.start)}', icon: EvIcons.chapters);
    _pokeControls();
  }

  bool _ownsPersonVisit(_PersonVisit visit) =>
      mounted &&
      !_leavingPlayer &&
      identical(_personVisit, visit) &&
      identical(widget.session, visit.session) &&
      visit.session.snapshot.generation == visit.generation &&
      visit.session.snapshot.target.itemId == visit.itemId &&
      !EvPlayer.isClosingSession(visit.session);

  void _openPersonOverlay(PersonCredit credit) {
    if (_personVisit != null || _notebookVisit != null || _leavingPlayer) return;
    final session = widget.session;
    final snapshot = session.snapshot;
    if (EvPlayer.isClosingSession(session) ||
        snapshot.phase == PlaybackPhase.failed ||
        snapshot.phase == PlaybackPhase.ended) {
      return;
    }
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _idleTimer?.cancel();
    final visit = _PersonVisit(
      session: session,
      generation: snapshot.generation,
      itemId: snapshot.target.itemId,
      wasPlaying: snapshot.phase == PlaybackPhase.playing,
      pausedAt: snapshot.position,
      credit: credit,
    );
    // Per v2 spec, opening the cast person overlay keeps playback running.
    visit.pause = Future<void>.value();
    unawaited(_flow.loadPerson(credit));
    setState(() {
      _personVisit = visit;
      _pauseCardVisible = false;
    });
  }

  void _discardPersonVisit({bool notify = true}) {
    if (_personVisit == null) return;
    _personVisit = null;
    _flowLogic?.closePerson();
    if (notify && mounted) {
      setState(() {});
      if (!_leavingPlayer) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_leavingPlayer && _personVisit == null) _reclaimPlayerFocus();
        });
      }
    }
  }

  Future<void> _closePersonOverlay({MediaCard? switchToWork}) async {
    final visit = _personVisit;
    if (visit == null || visit.finishing || !_ownsPersonVisit(visit)) return;
    final flow = _flowLogic;
    if (switchToWork != null && flow != null) {
      visit.finishing = true;
      try {
        await visit.pause;
        if (!mounted || !_ownsPersonVisit(visit) || !identical(_flowLogic, flow)) return;
        await flow.playPersonWork(switchToWork);
        if (!mounted || !_ownsPersonVisit(visit) || !identical(_flowLogic, flow)) return;
        final target = flow.takeReplacementTarget();
        if (target == null) {
          visit.finishing = false;
          final err = flow.state.actionError;
          if (err != null) _showToast(err, icon: EvIcons.info);
          return;
        }
        if (EvPlayer.replaceActiveTarget(context, visit.session, target)) {
          _leavingPlayer = true;
          _discardPersonVisit();
          return;
        }
        visit.finishing = false;
        _showToast('当前无法切换播放《${switchToWork.title}》', icon: EvIcons.info);
        return;
      } catch (_) {
        if (_ownsPersonVisit(visit)) {
          _discardPersonVisit();
          _reclaimPlayerFocus();
        }
        return;
      }
    }
    visit.finishing = true;
    try {
      await visit.pause;
      if (!mounted || !_ownsPersonVisit(visit)) return;
      _discardPersonVisit();
      _reclaimPlayerFocus();
      _pokeControls();
    } catch (_) {
      if (_ownsPersonVisit(visit)) {
        _discardPersonVisit();
        _reclaimPlayerFocus();
      }
    }
  }

  void _startCompare({required bool persistent}) {
    setState(() { _compareActive = true; _comparePersistent = persistent; _compareSplit = 0.5; _compareSweepNonce++; });
    unawaited(widget.session.setAnime4kComparison(0.5));
  }

  void _endCompare() {
    if (!_compareActive) return;
    setState(() { _compareActive = _comparePersistent = false; });
    unawaited(widget.session.setAnime4kComparison(null));
  }

  bool _ownsNotebook(_NotebookVisit visit) =>
      mounted && !_leavingPlayer && identical(_notebookVisit, visit) &&
      identical(widget.session, visit.session) &&
      visit.session.snapshot.generation == visit.generation &&
      visit.session.snapshot.target.itemId == visit.itemId &&
      !EvPlayer.isClosingSession(visit.session);

  void _openNotebook() {
    if (_notebookVisit != null || _leavingPlayer) return;
    final session = widget.session;
    final snapshot = session.snapshot;
    if (EvPlayer.isClosingSession(session) ||
        (snapshot.phase != PlaybackPhase.playing &&
            snapshot.phase != PlaybackPhase.paused &&
            snapshot.phase != PlaybackPhase.buffering)) {
      return;
    }
    final visit = _NotebookVisit(
      session,
      snapshot.generation,
      snapshot.target.itemId,
      snapshot.phase == PlaybackPhase.playing,
      widget.learning ?? EvScope.maybeOf(context)?.services.learning,
    );
    _learningCtrl.setNotebookOpen(true);
    setState(() => _notebookVisit = visit);
    visit.pause = snapshot.phase != PlaybackPhase.paused ? Future<void>.sync(session.pause) : Future<void>.value();
    unawaited(visit.pause.catchError((Object error) {
      if (_ownsNotebook(visit)) {
        _discardNotebook();
        _showToast('暂时无法暂停播放，请重试。');
      }
    }));
  }

  void _discardNotebook() {
    if (_notebookVisit == null) return;
    _notebookVisit = null;
    _learningCtrl.setNotebookOpen(false);
    if (mounted) {
      setState(() {});
      if (!_leavingPlayer) {
        // ExcludeFocus stops the hidden player from stealing browser input.
        // It is removed on the next frame before returning keyboard control.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_leavingPlayer && _notebookVisit == null) _reclaimPlayerFocus();
        });
      }
    }
  }

  Future<void> _finishNotebook({VocabEntry? clip}) async {
    final visit = _notebookVisit;
    if (visit == null || visit.finishing || !_ownsNotebook(visit)) return;
    visit.finishing = true;
    try {
      await visit.pause;
      if (!mounted || !_ownsNotebook(visit)) return;
      final session = visit.session;
      if (clip != null && clip.itemId != session.snapshot.target.itemId) {
        // The owning player route performs the replacement only after the old
        // session has fully closed. Never open a second player concurrently.
        if (EvPlayer.replaceActiveTarget(context, session, PlayTarget(
          itemId: clip.itemId, startAt: clip.timestamp, episodeNumber: clip.episodeNumber,
        ))) {
          _leavingPlayer = true;
          _discardNotebook();
          return;
        }
        visit.finishing = false;
        return;
      }
      if (clip != null) {
        _learningCtrl.setNotebookOpen(false, jumpingToClip: true);
        await session.seek(clip.timestamp);
        if (!_ownsNotebook(visit)) return;
      }
      if (clip != null || visit.wasPlaying) {
        await session.resume();
        if (!_ownsNotebook(visit)) return;
      }
      _discardNotebook();
      _reclaimPlayerFocus();
      _pokeControls();
    } catch (_) {
      if (_ownsNotebook(visit)) {
        _discardNotebook();
        _showToast(clip == null ? '无法恢复播放，请重试。' : '无法跳转到片段，请重试。');
        _reclaimPlayerFocus();
      }
    }
  }

  void _handleClose() {
    final hadOverlay = _notebookVisit != null || _personVisit != null;
    _leavingPlayer = true;
    _discardNotebook();
    _discardPersonVisit();
    if (widget.onClose != null) {
      widget.onClose!();
    } else if (hadOverlay) {
      Navigator.of(context).pop();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  void _retryPlayback() {
    setState(() {
      _retryAttempt++;
      _retryNonce++;
      _openingDone = false;
    });
    unawaited(widget.session.retryOpen());
  }

  bool _isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    var found = false;
    ctx.visitAncestorElements((el) { if (el.widget is EditableText) { found = true; return false; } return true; });
    return found;
  }

  void _handleEscapeOrBack() {
    if (_personVisit != null) {
      unawaited(_closePersonOverlay());
      return;
    }
    if (_notebookVisit != null) {
      unawaited(_finishNotebook());
      return;
    }
    if (_isTextInputFocused()) {
      FocusManager.instance.primaryFocus?.unfocus();
      _reclaimPlayerFocus();
      return;
    }
    if (_learningCtrl.hasLookupOpen) {
      _learningCtrl.closeLookup(exitWordFocusToo: true);
      _reclaimPlayerFocus();
      return;
    }
    if (_learningCtrl.wordFocusActive) {
      _learningCtrl.exitWordFocus();
      _reclaimPlayerFocus();
      return;
    }
    if (_statsOpen) {
      _closeStats();
      return;
    }
    if (_infoOverlayOpen) {
      _closeInfoOverlay();
      return;
    }
    if (_activePopover != null) {
      _closePopover();
      return;
    }
    if (_sheetOpen) {
      _closeSheet();
      return;
    }
    if (_panelOpen) {
      _closePanel();
      return;
    }
    if (_compareActive) {
      _endCompare();
      return;
    }
    if (_screenLocked) {
      _pokeLockPill();
      final lockKey = _shortcuts.shortLabelFor(ShortcutAction.toggleScreenLock);
      _showToast(
        lockKey == null
            ? '已锁定画面 · 点右上角胶囊解锁'
            : '已锁定画面 · 按 $lockKey 或点右上角胶囊解锁',
        icon: EvIcons.lock,
      );
      return;
    }
    if (_snap.fullscreen) {
      unawaited(widget.session.setFullscreen(false));
      _pokeControls();
      return;
    }
    _handleClose();
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    if (_personVisit != null) {
      if (event.logicalKey != LogicalKeyboardKey.escape) return false;
      if (event is KeyDownEvent) unawaited(_closePersonOverlay());
      return true;
    }
    if (_notebookVisit != null) {
      if (event.logicalKey != LogicalKeyboardKey.escape) return false;
      if (event is KeyDownEvent) unawaited(_finishNotebook());
      return true;
    }
    if (identical(event, _lastHandledKeyEvent)) return true;
    final key = event.logicalKey;
    if (_focusNode.hasFocus) return false;
    if (_isTextInputFocused()) {
      if (key != LogicalKeyboardKey.escape) return false;
      if (event is KeyRepeatEvent) return true;
      if (event is! KeyDownEvent) return false;
      _lastHandledKeyEvent = event;
      _handleEscapeOrBack();
      return true;
    }
    // When focus left the player node (e.g. hovering/clicking controls or side
    // panel), still catch Escape and Learning peek/hotkeys so macOS AppKit does
    // not emit NSBeep() error sounds.
    final shortcuts = _shortcuts;
    final peekBinding = shortcuts.bindingFor(ShortcutAction.learningPeek);
    final allowWhenPanelOpen =
        key == LogicalKeyboardKey.escape ||
        (_activePopover != null &&
            (key == LogicalKeyboardKey.arrowUp ||
                key == LogicalKeyboardKey.arrowDown ||
                key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter)) ||
        (event is KeyUpEvent &&
            _learningCtrl.peeking &&
            (peekBinding == null ||
                key.keyId == peekBinding.keyId ||
                evIsModifierKey(key))) ||
        shortcuts.matches(ShortcutAction.learningPeek, event) ||
        shortcuts.matches(ShortcutAction.toggleLearningMode, event);
    if ((_panelOpen || _sheetOpen) && !allowWhenPanelOpen) return false;
    final result = _handleKeyEvent(_focusNode, event);
    if (result == KeyEventResult.handled) {
      _lastHandledKeyEvent = event;
      return true;
    }
    return false;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (_personVisit != null) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) unawaited(_closePersonOverlay());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_notebookVisit != null) return KeyEventResult.ignored;
    if (identical(event, _lastHandledKeyEvent)) return KeyEventResult.handled;
    final key = event.logicalKey;
    final shortcuts = _shortcuts;
    if (event is KeyUpEvent) {
      final peekBinding = shortcuts.bindingFor(ShortcutAction.learningPeek);
      if (peekBinding != null &&
          (key.keyId == peekBinding.keyId ||
              (_learningCtrl.peeking && evIsModifierKey(key)))) {
        if (_learningCtrl.peeking) _learningCtrl.setPeeking(false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final isDown = event is KeyDownEvent;
    if (_isTextInputFocused()) {
      if (key == LogicalKeyboardKey.escape) {
        if (isDown) {
          _lastHandledKeyEvent = event;
          _handleEscapeOrBack();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (isDown) {
        _lastHandledKeyEvent = event;
        _handleEscapeOrBack();
      }
      return KeyEventResult.handled;
    }
    if (_snap.phase == PlaybackPhase.failed) return KeyEventResult.ignored;

    if (_activePopover == EvPlayerPopoverKind.subs ||
        _activePopover == EvPlayerPopoverKind.audio) {
      if (key == LogicalKeyboardKey.arrowUp) {
        _stepPopoverHighlight(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _stepPopoverHighlight(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        if (isDown) _confirmPopoverHighlight();
        return KeyEventResult.handled;
      }
    }

    if (_learningCtrl.enabled) {
      final isConfirmKey =
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.select;
      final isWordNavActive =
          _learningCtrl.wordFocusActive || _learningCtrl.hasLookupOpen;

      if (isWordNavActive) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          _learningCtrl.stepWordFocus(-1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          _learningCtrl.stepWordFocus(1);
          return KeyEventResult.handled;
        }
        if (_learningCtrl.hasLookupOpen &&
            (key == LogicalKeyboardKey.arrowUp ||
                key == LogicalKeyboardKey.arrowDown)) {
          if (isDown) {
            _learningCtrl.switchLookupTab(
              sentence: !_learningCtrl.showingSentenceAnalysis,
            );
          }
          return KeyEventResult.handled;
        }
        if (isConfirmKey) {
          if (isDown) _learningCtrl.confirmWordFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.contextMenu) {
          if (isDown) {
            if (_learningCtrl.hasLookupOpen) {
              unawaited(_learningCtrl.saveCurrentWord());
            } else {
              _learningCtrl.confirmWordFocus();
            }
          }
          return KeyEventResult.handled;
        }
      } else if (!_panelOpen) {
        // Keyboard Enter / Gamepad A enters sofa word-selection directly without
        // requiring mouse movement over the subtitle.
        if (isConfirmKey && _learningCtrl.displayCue != null) {
          if (isDown) _learningCtrl.enterWordFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.contextMenu) {
          if (isDown) {
            if (_learningCtrl.maskMode != LearningMaskMode.bilingual) {
              _learningCtrl.togglePeeking();
            } else if (_learningCtrl.displayCue != null) {
              _learningCtrl.enterWordFocus();
            }
          }
          return KeyEventResult.handled;
        }
      }
    }

    final hw = HardwareKeyboard.instance;
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !hw.isMetaPressed &&
        !hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        _skipIntroVisible &&
        !_panelOpen) {
      if (isDown) _skipIntro();
      return KeyEventResult.handled;
    }

    final action = shortcuts.matchPlayerAction(
      event,
      learningEnabled: _learningCtrl.enabled,
    );
    if (action == null) return KeyEventResult.ignored;

    switch (action) {
      case ShortcutAction.toggleScreenLock:
        // Independent player screen-lock toggle works in any mode.
        // All keyboard shortcuts keep working cleanly while locked without waking
        // up the progress bar or OSD controls (`_pokeControls()` is a no-op).
        if (isDown) _setScreenLocked(!_screenLocked);
        return KeyEventResult.handled;
      case ShortcutAction.toggleLearningMode:
        if (isDown) _toggleLearningMode();
        return KeyEventResult.handled;
      case ShortcutAction.learningPeek:
        if (isDown) _learningCtrl.handlePeekKeyDown();
        return KeyEventResult.handled;
      case ShortcutAction.previousCue:
        if (isDown) {
          _learningCtrl.jumpPreviousCue();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.nextCue:
        if (isDown) {
          _learningCtrl.jumpNextCue();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningLoopCue:
        if (isDown) {
          _learningCtrl.toggleLoopCurrent();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningCycleMask:
        if (isDown) {
          _learningCtrl.cycleMaskMode();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningAutoPause:
        if (isDown) {
          _learningCtrl.toggleAutoPause();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningWordFocus:
        if (isDown) {
          _learningCtrl.toggleWordFocus();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.playPause:
        if (isDown) {
          // An open lookup stays put; Space only toggles playback.
          if (_learningCtrl.wordFocusActive && !_learningCtrl.hasLookupOpen) {
            _learningCtrl.exitWordFocus(resumeIfPaused: false);
          }
          _togglePlayPause();
        }
        return KeyEventResult.handled;
      case ShortcutAction.seekBackward:
        _seekBy(const Duration(seconds: -10));
        return KeyEventResult.handled;
      case ShortcutAction.seekForward:
        _seekBy(const Duration(seconds: 10));
        return KeyEventResult.handled;
      case ShortcutAction.previousEpisode:
        if (isDown) _playPreviousEpisode();
        return KeyEventResult.handled;
      case ShortcutAction.nextEpisode:
        if (isDown && _snap.nextEpisode != null) {
          unawaited(_flow.playNext());
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.toggleSubtitleMenu:
        if (isDown) _togglePopover(EvPlayerPopoverKind.subs);
        return KeyEventResult.handled;
      case ShortcutAction.toggleAudioMenu:
        if (isDown) _togglePopover(EvPlayerPopoverKind.audio);
        return KeyEventResult.handled;
      case ShortcutAction.speedDown:
        if (isDown) _setPlaybackSpeed(evStepPlaybackSpeed(_snap.playbackSpeed, -1));
        return KeyEventResult.handled;
      case ShortcutAction.speedUp:
        if (isDown) _setPlaybackSpeed(evStepPlaybackSpeed(_snap.playbackSpeed, 1));
        return KeyEventResult.handled;
      case ShortcutAction.speedReset:
        if (isDown) _setPlaybackSpeed(1.0);
        return KeyEventResult.handled;
      case ShortcutAction.volumeUp:
        _adjustVolume(0.1);
        return KeyEventResult.handled;
      case ShortcutAction.volumeDown:
        _adjustVolume(-0.1);
        return KeyEventResult.handled;
      case ShortcutAction.toggleMute:
        if (isDown) {
          unawaited(widget.session.setMuted(!_snap.muted));
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.toggleFullscreen:
        if (isDown) {
          unawaited(widget.session.setFullscreen(!_snap.fullscreen));
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.openSearch:
      case ShortcutAction.commandPalette:
      case ShortcutAction.navigateBack:
      case ShortcutAction.openSettings:
      case ShortcutAction.toggleShortcuts:
        return KeyEventResult.ignored;
    }
  }

  @override
  void dispose() {
    _leavingPlayer = true;
    _notebookVisit = null;
    _personVisit = null;
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    EvPlayer.unregisterActivePlayer(_menuDelegate);
    _learningCtrl.removeListener(_onLearningChanged);
    _learningCtrl.dispose();
    _idleTimer?.cancel(); _pauseTimer?.cancel(); _toastTimer?.cancel(); _auroraFlashTimer?.cancel(); _lockPillTimer?.cancel();
    unawaited(_sessionSub?.cancel());
    _tracksLogic?.removeListener(_onTracksChanged);
    _tracksLogic?.dispose();
    _flowLogic?.dispose();
    _firstFrame.dispose(); _openCtrl.dispose(); _focusNode.dispose(); _snapNotifier.dispose();
    super.dispose();
  }

  String _playingContextLabel(PlaybackSnapshot snap) {
    final item = snap.item;
    final parts = <String>['正在播放'];
    final series = item?.seriesName?.trim();
    final title = item?.title.trim();
    if (series != null && series.isNotEmpty) {
      parts.add(series);
      final epParts = <String>[
        if (item?.seasonNumber != null) '第 ${item!.seasonNumber} 季',
        if (item?.episodeNumber != null) '第 ${item!.episodeNumber} 集',
      ];
      if (epParts.isNotEmpty) parts.add(epParts.join(' '));
    } else if (title != null && title.isNotEmpty) {
      parts.add(title);
    }
    parts.add(evFormatPlayerTime(snap.position));
    return parts.join(' · ');
  }

  void _dismissCredits() {
    unawaited(_flow.dismissCreditsPrompt(creditsRun: _flow.state.creditsRun));
    _pokeControls();
  }

  void _skipIntro() {
    if (!_skipIntroVisible) return;
    unawaited(_flow.skipIntro());
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvScale.of(context), creditsActive = _creditsActive, failed = _failed;
    final openingDone = _isOpeningDone, isLocked = _screenLocked;
    final showControls = _controlsVisible && openingDone && !creditsActive && !isLocked;
    final downloadSpeedDisplay =
        _resolvePreferences(EvScope.maybeOf(context)?.services)().downloadSpeedDisplay;
    final showCollapsedSpeedZone =
        !showControls && openingDone && !creditsActive && !isLocked &&
        downloadSpeedDisplay == DownloadSpeedDisplayMode.always;
    final showBufferingZone = openingDone && !creditsActive;
    final statsPopoverOpen = _statsOpen && openingDone && !creditsActive && !isLocked;
    final origSize = _snap.anime4k.originalSize;
    final videoAspectRatio = (origSize != null && origSize.width > 0 && origSize.height > 0)
        ? origSize.width / origSize.height
        : 16 / 9;

    final sheetActive = _sheetActive, popoverActive = _popoverActive, showPauseInfo = _showPauseInfo;
    final drawerSubtitleBottom = sheetActive
        ? EvPlayerBottomSheet.subtitleBottomOffset(
            scale,
            _sheetTab,
            scale.size.height,
            hasMultiSeason: (_flowState?.seasons.length ?? 0) > 1,
          )
        : null;
    final pauseInfoManual = _infoOverlayOpen && !(_pauseCardVisible && !_learningCtrl.enabled);

    final videoFrame = EvCreditsVideoFrame(
      key: _videoFrameKey,
      creditsActive: creditsActive && !failed,
      panelOpen: _panelOpen,
      sheetOpen: sheetActive,
      videoAspectRatio: videoAspectRatio,
      onTapMiniVideo: _dismissCredits,
      child: Stack(fit: StackFit.expand, children: [
        Positioned.fill(child: widget.session.videoSurface(key: ValueKey('ev_video_${_snap.generation}'))),
        Positioned.fill(child: EvPlayerOpeningOverlay(
          snapshot: _snap, art: widget.art, uiFirstFrameLatency: _firstFrame.uiFirstFrameLatency,
          done: openingDone, holdVisible: widget.holdOpening || failed,
          retryAttempt: _retryAttempt, retryNonce: _retryNonce,
          retryCountdownSeconds: widget.retryCountdownSeconds, autoTickRetry: widget.autoTickRetry,
          onBack: _handleClose, onRetry: _retryPlayback,
        )),
      ]),
    );

    final player = Focus(
      focusNode: _focusNode, autofocus: true, onKeyEvent: _handleKeyEvent,
      child: Listener(
        behavior: HitTestBehavior.translucent, onPointerHover: (_) => _handlePointerActivity(), onPointerMove: (_) => _handlePointerActivity(), onPointerDown: (_) => _handlePointerActivity(),
        child: ColoredBox(
          key: const Key('ev_player_page'), color: const Color(0xFF000000),
          child: Stack(fit: StackFit.expand, children: [
            Positioned.fill(child: EvCreditsOverlay(
              visible: creditsActive && !failed, snapshot: _snap, autoTick: widget.autoTickCredits,
              onPlayNext: () => unawaited(_flow.playNext(creditsRun: _flow.state.creditsRun)),
              onStay: _dismissCredits,
            )),
            Positioned.fill(child: AnimatedBuilder(
              animation: _openCtrl,
              builder: (_, child) => EvPlayerOpeningClip(origin: widget.origin, expandProgress: EvCurves.out.transform(_openCtrl.value), cornerRadius: scale.rem(1.25), child: child!),
              child: videoFrame,
            )),
            if (!failed && !(_learningCtrl.enabled && _learningCtrl.hasCues))
              ValueListenableBuilder<PlaybackSnapshot>(
                valueListenable: _snapNotifier,
                builder: (_, liveSnap, _) => EvLiveSubtitleLayer(
                  snapshot: liveSnap, subtitleSnapshot: _activeSubSnap, controlsVisible: showControls, panelOpen: _panelOpen,
                  bottomOffset: drawerSubtitleBottom,
                  scrubHovering: _scrubActive, paused: showPauseInfo || _personVisit != null, creditsActive: creditsActive,
                ),
              ),
            Positioned.fill(child: EvPauseOverlayScrim(visible: showPauseInfo)),
            Positioned.fill(
              child: showControls
                  ? ValueListenableBuilder<PlaybackSnapshot>(
                      valueListenable: _snapNotifier,
                      builder: (_, liveSnap, _) => _buildPlayerControls(
                        liveSnap,
                        showControls: true,
                        isLocked: isLocked,
                        sheetOpen: sheetActive,
                        infoOpen: showPauseInfo,
                        downloadSpeedDisplay: downloadSpeedDisplay,
                      ),
                    )
                  : _buildPlayerControls(
                      _snap,
                      showControls: false,
                      isLocked: isLocked,
                      sheetOpen: sheetActive,
                      infoOpen: showPauseInfo,
                      downloadSpeedDisplay: downloadSpeedDisplay,
                    ),
            ),
            Positioned.fill(
              child: showPauseInfo
                  ? ListenableBuilder(
                      listenable: _flow,
                      builder: (_, _) {
                        final st = _flow.state;
                        return EvPauseOverlay(
                          visible: true,
                          snapshot: _snap,
                          art: widget.art,
                          detail: st.detail,
                          isManualInfo: pauseInfoManual,
                          includeScrim: false,
                          isFavorite: st.isFavorite,
                          isPlayed: st.isPlayed,
                          favoriteBusy: st.favoriteBusy,
                          playedBusy: st.playedBusy,
                          clock: widget.clock,
                          onResume: _togglePlayPause,
                          onDismiss: _closeInfoOverlay,
                          onToggleFavorite: _flow.hasData ? () => unawaited(_toggleSheetFavorite()) : null,
                          onTogglePlayed: _flow.hasData ? () => unawaited(_toggleSheetPlayed()) : null,
                        );
                      },
                    )
                  : EvPauseOverlay(
                      visible: false,
                      snapshot: _snap,
                      art: widget.art,
                      detail: _flowState?.detail,
                      isManualInfo: pauseInfoManual,
                      includeScrim: false,
                      isFavorite: _flowState?.isFavorite ?? (_snap.item?.favorite ?? false),
                      isPlayed: _flowState?.isPlayed ?? (_snap.item?.played ?? false),
                      favoriteBusy: _flowState?.favoriteBusy ?? false,
                      playedBusy: _flowState?.playedBusy ?? false,
                      clock: widget.clock,
                      onResume: _togglePlayPause,
                      onDismiss: _closeInfoOverlay,
                      onToggleFavorite: _flow.hasData ? () => unawaited(_toggleSheetFavorite()) : null,
                      onTogglePlayed: _flow.hasData ? () => unawaited(_toggleSheetPlayed()) : null,
                    ),
            ),
            if (!failed)
              EvLearningSubtitleOverlay(
                controller: _learningCtrl,
                controlsVisible: showControls,
                panelOpen: _panelOpen,
                bottomOffset: drawerSubtitleBottom,
                scrubHovering: _scrubActive,
                creditsActive: creditsActive,
                hidden: showPauseInfo || _personVisit != null || _notebookVisit != null,
                onOpenSubtitlesTab: isLocked ? null : () => _togglePanelTab('subs'),
                onStartAiSubtitles: !isLocked && (_tracksLogic?.state.hasSubtitlePanel ?? false) ? _triggerAiSubtitleFromMenu : null,
                onOpenLearningPanel: isLocked
                    ? null
                    : () => _openPanelTab('learn'),
              ),
            if (isLocked && openingDone && !creditsActive && !failed)
              _EvLockPill(
                visible: _lockPillVisible || _lockPillHovered,
                shortcuts: _shortcuts,
                onHoverZoneChanged: _setLockPillHovered,
                onUnlock: () => _setScreenLocked(false),
              ),
            if (showCollapsedSpeedZone)
              Positioned.fill(
                child: ValueListenableBuilder<PlaybackSnapshot>(
                  valueListenable: _snapNotifier,
                  builder: (_, liveSnap, _) => EvCollapsedDownloadSpeedPill(
                    visible: liveSnap.phase != PlaybackPhase.buffering,
                    bytesPerSec: liveSnap.downloadSpeedBytesPerSec,
                    phase: liveSnap.phase,
                    panelOpen: _panelOpen,
                    onTap: _toggleStats,
                  ),
                ),
              ),
            Positioned.fill(
              child: EvSkipIntroOverlay(
                visible: _skipIntroVisible,
                controlsVisible: showControls,
                panelOpen: _panelOpen,
                onSkip: _skipIntro,
              ),
            ),
            Positioned.fill(child: AnimatedPadding(
              duration: const Duration(milliseconds: 600), curve: EvCurves.out,
              padding: _panelOpen && !creditsActive ? EdgeInsets.fromLTRB(scale.rem(1), scale.rem(1), scale.rem(30), scale.rem(1)) : EdgeInsets.zero,
              child: EvAnime4kCompareOverlay(
                active: _compareActive && !creditsActive, anime4k: _snap.anime4k, split: _compareSplit,
                sweepNonce: _compareSweepNonce, persistent: _comparePersistent,
                onManualDrag: () => setState(() => _comparePersistent = true),
                onSplitChanged: (s) { if (!_compareActive) return; _compareSplit = s; unawaited(widget.session.setAnime4kComparison(s)); },
                onEnd: _endCompare,
              ),
            )),
            Positioned.fill(child: EvSeekFeedbackOverlay(leftNonce: _seekLeftNonce, rightNonce: _seekRightNonce)),
            statsPopoverOpen
                ? ValueListenableBuilder<PlaybackSnapshot>(
                    valueListenable: _snapNotifier,
                    builder: (_, liveSnap, _) => EvPlaybackStatsPopover(
                      open: true,
                      snapshot: liveSnap,
                      panelOpen: _panelOpen,
                      onClose: _closeStats,
                    ),
                  )
                : EvPlaybackStatsPopover(
                    open: false,
                    snapshot: _snap,
                    panelOpen: _panelOpen,
                    onClose: _closeStats,
                  ),
            sheetActive
                ? ListenableBuilder(
                    listenable: _flow,
                    builder: (_, _) => _buildBottomSheet(_flow.state.playback, open: true),
                  )
                : _buildBottomSheet(_snap, open: false),
            EvPlayerQuickPopover(
              kind: popoverActive && showControls ? _activePopover : null,
              snapshot: _snap,
              subtitleSnapshot: _activeSubSnap,
              hasSubtitlePanel: _tracksLogic?.state.hasSubtitlePanel ?? false,
              vocabCount: _vocabCount,
              highlightedIndex: _popoverHighlightIndex,
              onSelectSubtitle: (id) {
                unawaited(_selectTrack(id));
                _closePopover();
              },
              onSelectSecondarySubtitle: (id) {
                unawaited(_selectTrack(id, secondary: true));
              },
              onSelectAudio: (id) {
                unawaited(_selectTrack(id, audio: true));
                _closePopover();
              },
              onSetSpeed: (speed) {
                _setPlaybackSpeed(speed);
                _closePopover();
              },
              onStartAiSubtitle: (_tracksLogic?.state.hasSubtitlePanel ?? false)
                  ? () {
                      _closePopover();
                      _triggerAiSubtitleFromMenu();
                    }
                  : null,
              onOpenSubtitleSearch: () => _openPanelTab('subs', lowerTab: 'search'),
              onOpenSubtitleStyle: () => _openPanelTab('subs'),
              onOpenAudioSync: () => _openPanelTab('audio'),
              onOpenVocab: () {
                _closePopover();
                _openNotebook();
              },
              onOpenLearningSettings: () => _openPanelTab('learn'),
              onExitLearning: () {
                _closePopover();
                _learningCtrl.setEnabled(false);
                _reclaimPlayerFocus();
                _pokeControls();
              },
              onClose: _closePopover,
            ),
            (_panelOpen && !creditsActive && !isLocked && _panelTab == 'subs')
                ? ValueListenableBuilder<PlaybackSnapshot>(
                    valueListenable: _snapNotifier,
                    builder: (_, liveSnap, _) => _buildPlayerPanel(liveSnap, creditsActive: creditsActive, isLocked: isLocked),
                  )
                : _buildPlayerPanel(_snap, creditsActive: creditsActive, isLocked: isLocked),
            if (_personVisit case final visit?)
              EvPlayerPersonOverlay(
                key: ValueKey('ev_person_overlay_${visit.credit.id}'),
                credit: visit.credit,
                pausedAt: visit.pausedAt,
                flowLogic: _flow,
                onClose: () => unawaited(_closePersonOverlay()),
                onSelectWork: (workCard) => unawaited(_closePersonOverlay(switchToWork: workCard)),
              ),
            if (showBufferingZone)
              Positioned.fill(
                child: _snap.phase == PlaybackPhase.buffering
                    ? ValueListenableBuilder<PlaybackSnapshot>(
                        valueListenable: _snapNotifier,
                        builder: (_, liveSnap, _) => EvBufferingPill(
                          visible: liveSnap.phase == PlaybackPhase.buffering,
                          displayMode: downloadSpeedDisplay,
                          bytesPerSec: liveSnap.downloadSpeedBytesPerSec,
                          toastVisible: _toastVisible,
                        ),
                      )
                    : EvBufferingPill(
                        visible: false,
                        displayMode: downloadSpeedDisplay,
                        bytesPerSec: _snap.downloadSpeedBytesPerSec,
                        toastVisible: _toastVisible,
                      ),
              ),
            Positioned.fill(child: EvPlayerToast(
              visible: _toastVisible, message: _toastMessage, icon: _toastIcon,
            )),
          ]),
        ),
      ),
    );
    final notebookOpen = _notebookVisit != null;
    final personOpen = _personVisit != null;
    return PopScope<PlayTarget>(
      canPop: !notebookOpen && !personOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _leavingPlayer = true;
          _notebookVisit = null;
          _personVisit = null;
        } else if (personOpen) {
          unawaited(_closePersonOverlay());
        } else if (notebookOpen) {
          unawaited(_finishNotebook());
        }
      },
      child: Stack(fit: StackFit.expand, children: [
        ExcludeFocus(
          excluding: notebookOpen,
          child: Offstage(
            offstage: notebookOpen,
            child: Theme(
              data: _kPlayerCinemaThemeData,
              child: DefaultTextStyle(
                style: EvTheme.cinema.bodyStyle(15),
                child: player,
              ),
            ),
          ),
        ),
        if (notebookOpen)
          EvVocabPage(
            inPlayer: true,
            learning: _notebookVisit!.learning,
            preferences: widget.preferences,
            playingContextLabel: _playingContextLabel(_snap),
            onBackToPlayer: () => unawaited(_finishNotebook()),
            onJumpToClip: (entry) => unawaited(_finishNotebook(clip: entry)),
          ),
      ]),
    );
  }

  Widget _buildBottomSheet(PlaybackSnapshot snap, {required bool open}) {
    final st = _flowState;
    return EvPlayerBottomSheet(
      open: open,
      activeTab: _sheetTab,
      snapshot: snap,
      art: widget.art,
      seasons: st?.seasons ?? const [],
      selectedSeasonIndex: st?.seasonIndex ?? 0,
      episodes: st?.episodes ?? const [],
      loadingEpisodes: st?.loadingEpisodes ?? false,
      people: st?.people ?? const [],
      loadingPeople: st?.loadingPeople ?? false,
      onSelectTab: _selectSheetTab,
      onClose: _closeSheet,
      onSelectSeason: _selectSheetSeason,
      onSelectEpisode: (ep) => unawaited(_selectSheetEpisode(ep)),
      onSeekChapter: _seekToChapter,
      onSelectPerson: _openPersonOverlay,
    );
  }

  Widget _buildPlayerControls(
    PlaybackSnapshot snap, {
    required bool showControls,
    required bool isLocked,
    required bool sheetOpen,
    required bool infoOpen,
    required DownloadSpeedDisplayMode downloadSpeedDisplay,
  }) =>
      EvPlayerControls(
        snapshot: snap, art: widget.art, aiRun: _activeSubSnap?.ai, flashAuroraTip: _flashAuroraTip, visible: showControls,
        panelOpen: _panelOpen, sheetOpen: sheetOpen, activePanelTab: _panelTab, activeSheetTab: _sheetTab,
        activePopover: _activePopover, hasEpisodes: _hasEpisodes,
        pauseCardVisible: _pauseCardVisible && !_learningCtrl.enabled, infoOpen: infoOpen,
        screenLocked: isLocked,
        onToggleLock: () => _setScreenLocked(!_screenLocked),
        statsOpen: _statsOpen,
        onToggleStats: _toggleStats,
        downloadSpeedDisplay: downloadSpeedDisplay,
        onToggleInfo: _toggleInfoOverlay,
        onToggleSheetTab: _toggleSheetTab,
        onTogglePopover: _togglePopover,
        learningController: _learningCtrl,
        onToggleLearning: _toggleLearningMode,
        vocabCount: _vocabCount,
        onOpenVocab: _openNotebook,
        seekLeftNonce: _seekLeftNonce, seekRightNonce: _seekRightNonce, forcedScrubHoverFraction: widget.initialScrubHoverFraction, clock: widget.clock,
        onBack: _handleClose, onTogglePlay: _togglePlayPause, onSeek: (p) { unawaited(widget.session.seek(p)); _pokeControls(); }, onSeekBy: _seekBy,
        onSetVolume: (v) { unawaited(widget.session.setVolume(v)); _pokeControls(); }, onToggleMute: () { unawaited(widget.session.setMuted(!snap.muted)); _pokeControls(); },
        onSetPlaybackSpeed: _setPlaybackSpeed,
        onPlayPrevious: _playPreviousEpisode,
        onPlayNext: () => unawaited(_flow.playNext()), onOpenPanelTab: _togglePanelTab,
        onToggleAnime4k: () { unawaited(widget.session.setAnime4k(!snap.anime4k.requested)); _pokeControls(); },
        onTogglePip: () { unawaited(widget.session.setPictureInPicture(!snap.pictureInPicture)); _pokeControls(); },
        onToggleFullscreen: () { unawaited(widget.session.setFullscreen(!snap.fullscreen)); _pokeControls(); },
        onThumbnailAt: widget.session.thumbnailAt, onScrubHoverChanged: (h) => setState(() => _scrubHovering = h),
        onScrubbingChanged: (s) { setState(() => _scrubbing = s); if (!s) _scheduleIdleHide(); },
        onBottomBarHoverChanged: (h) { _bottomBarHover = h; if (!h) _scheduleIdleHide(); },
        onBackdropTap: () {
          if (_activePopover != null) {
            _closePopover();
            return;
          }
          if (_sheetOpen) {
            _closeSheet();
            return;
          }
          if (_statsOpen) {
            _closeStats();
            return;
          }
          if (_infoOverlayOpen) {
            _closeInfoOverlay();
            return;
          }
          _togglePlayPause();
        },
      );

  Widget _buildPlayerPanel(PlaybackSnapshot snap, {required bool creditsActive, required bool isLocked}) =>
      EvPlayerPanel(
        open: _panelOpen && !creditsActive && !isLocked, activeTab: _panelTab, snapshot: snap, subtitleSnapshot: _activeSubSnap,
        subtitlePanel: _tracksLogic?.panel, subtitles: _boundSubtitles, initialLowerTab: _panelLowerTabOverride ?? widget.initialLowerTab,
        learningController: _learningCtrl,
        onOpenVocab: _openNotebook,
        onStartAiSubtitles: (_tracksLogic?.state.hasSubtitlePanel ?? false) ? _triggerAiSubtitleFromMenu : null,
        onSelectTab: (tab) => setState(() => _panelTab = tab), onClose: _closePanel,
        onSelectSubtitle: (id) => unawaited(_selectTrack(id)),
        onSelectSecondarySubtitle: (id) => unawaited(_selectTrack(id, secondary: true)), onSelectAudio: (id) => unawaited(_selectTrack(id, audio: true)),
        onSeek: (p) => unawaited(widget.session.seek(p)), onToggleAnime4k: () => unawaited(widget.session.setAnime4k(!snap.anime4k.requested)),
        onStartCompare: () => _startCompare(persistent: true),
        onSetPlaybackSpeed: _setPlaybackSpeed,
        onSetZoomMode: _setZoomMode,
        onToast: _showToast,
      );
}

/// Top-right translucent glass `已锁定` pill shown when screen lock is active.
/// Appears briefly on lock, on pointer movement, or when hovering near the
/// top-right corner, and hides completely (opacity 0.0) while idle.
class _EvLockPill extends StatefulWidget {
  const _EvLockPill({
    required this.visible,
    required this.shortcuts,
    required this.onHoverZoneChanged,
    required this.onUnlock,
  });

  final bool visible;
  final ShortcutBindings shortcuts;
  final ValueChanged<bool> onHoverZoneChanged;
  final VoidCallback onUnlock;

  @override
  State<_EvLockPill> createState() => _EvLockPillState();
}

class _EvLockPillState extends State<_EvLockPill> {
  bool _pillHovered = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final showPill = widget.visible || _pillHovered;
    final tip = widget.shortcuts.tooltipDotKey('解锁画面', ShortcutAction.toggleScreenLock);
    final pillRadius = BorderRadius.circular(999);

    return Positioned(
      key: const Key('ev_lock_top_bar'),
      right: 0,
      top: 0,
      child: MouseRegion(
        key: const Key('ev_lock_unlock_zone'),
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (_) => widget.onHoverZoneChanged(true),
        onExit: (_) {
          if (_pillHovered) setState(() => _pillHovered = false);
          widget.onHoverZoneChanged(false);
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(s.rem(3.0), s.rem(1.25), s.rem(1.5), s.rem(2.5)),
          child: IgnorePointer(
            ignoring: !showPill,
            child: AnimatedOpacity(
              key: const Key('ev_lock_unlock_opacity'),
              opacity: showPill ? 1.0 : 0.0,
              duration: Duration(milliseconds: showPill ? 200 : 400),
              curve: Curves.ease,
              child: Tooltip(
                message: tip,
                waitDuration: const Duration(milliseconds: 350),
                preferBelow: true,
                verticalOffset: s.rem(1.6),
                padding: EdgeInsets.symmetric(horizontal: s.rem(0.65), vertical: s.rem(0.4)),
                decoration: BoxDecoration(
                  color: const Color.fromRGBO(20, 20, 24, 0.94),
                  borderRadius: BorderRadius.circular(s.rem(0.5)),
                ),
                textStyle: t.bodyStyle(s.rem(0.8125), fontWeight: FontWeight.w500, color: const Color(0xFFF5F5F7)),
                child: Semantics(
                  button: true,
                  label: tip,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) {
                      setState(() => _pillHovered = true);
                      widget.onHoverZoneChanged(true);
                    },
                    onExit: (_) => setState(() => _pillHovered = false),
                    child: GestureDetector(
                      key: const Key('ev_lock_unlock'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onUnlock,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: pillRadius,
                        ),
                        child: ClipRRect(
                          borderRadius: pillRadius,
                          child: BackdropFilter(
                            filter: ui.ImageFilter.blur(sigmaX: pal.blurSigma, sigmaY: pal.blurSigma),
                            child: Container(
                              height: s.rem(2.5),
                              padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
                              decoration: BoxDecoration(
                                color: _pillHovered ? pal.glassHoverBg : pal.glassBg,
                                borderRadius: pillRadius,
                                border: Border.all(
                                  color: const Color.fromRGBO(255, 255, 255, 0.14),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: s.rem(0.55),
                                children: [
                                  EvIcon(
                                    _pillHovered ? EvIcons.unlock : EvIcons.lock,
                                    size: s.rem(1.1),
                                    color: pal.ink,
                                    forcePaper: false,
                                  ),
                                  Text(
                                    '已锁定',
                                    style: t.bodyStyle(
                                      s.rem(0.875),
                                      fontWeight: FontWeight.w500,
                                      color: pal.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
