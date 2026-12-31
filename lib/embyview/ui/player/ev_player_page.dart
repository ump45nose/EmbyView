import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/logic/player/player_flow_state.dart';
import 'package:moonfin/embyview/logic/player/player_titles_logic.dart';
import 'package:moonfin/embyview/logic/player/player_tracks_logic.dart';
import 'package:moonfin/embyview/logic/shared/deletion_marks.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/ev_video_aspect_frame.dart';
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
import 'package:moonfin/embyview/ui/wall/ev_pick_list.dart';

final _kPlayerCinemaThemeData = EvTheme.cinema.toThemeData();

/// Read-only chrome layout metrics reported by [EvPlayerPage] so hosts with
/// layered native subtitle surfaces can inset subtitles away from open chrome.
@immutable
class EvPlayerChromeLayout {
  const EvPlayerChromeLayout({
    this.controlsVisible = false,
    this.controlsHeight = 0,
    this.sidePanelOpen = false,
    this.sidePanelWidth = 0,
    this.creditsVisible = false,
    this.creditsRightWidth = 0,
    this.drawerBottomHeight = 0,
    this.overlayInsets = EdgeInsets.zero,
    this.viewHeight = 0,
  });

  final bool controlsVisible;
  final double controlsHeight;
  final bool sidePanelOpen;
  final double sidePanelWidth;
  final bool creditsVisible;
  final double creditsRightWidth;
  final double drawerBottomHeight;
  final EdgeInsets overlayInsets;

  /// Hosts that inset by a share of the window need a report when it resizes.
  final double viewHeight;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EvPlayerChromeLayout &&
          controlsVisible == other.controlsVisible &&
          controlsHeight == other.controlsHeight &&
          sidePanelOpen == other.sidePanelOpen &&
          sidePanelWidth == other.sidePanelWidth &&
          creditsVisible == other.creditsVisible &&
          creditsRightWidth == other.creditsRightWidth &&
          drawerBottomHeight == other.drawerBottomHeight &&
          overlayInsets == other.overlayInsets &&
          viewHeight == other.viewHeight;

  @override
  int get hashCode => Object.hash(
    controlsVisible,
    controlsHeight,
    sidePanelOpen,
    sidePanelWidth,
    creditsVisible,
    creditsRightWidth,
    drawerBottomHeight,
    overlayInsets,
    viewHeight,
  );
}

enum _TvInsetOwner { other, pauseCard, subtitlePopup }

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
    this.clipCapturer,
    this.preferences,
    this.initialLearningEnabled = false,
    this.initialPanelOpen = false,
    this.initialPanelTab = 'subs',
    this.initialSheetOpen = false,
    this.initialSheetTab = 'chapters',
    this.initialLowerTab,
    this.initialScrubHoverFraction,
    this.initialCompareSplit,
    this.initialBarFocus,
    this.initialButtonIndex = 0,
    this.initialPopover,
    this.initialInfoOpen = false,
    this.initialPreviewPosition,
    this.initialMoreExpanded = false,
    this.initialSpecBadges,
    this.holdOpening = false,
    this.autoTickCredits = true,
    this.autoTickRetry = true,
    this.retryCountdownSeconds = 30,
    this.pauseDelay = const Duration(milliseconds: 1500),
    this.idleHideDelay = const Duration(milliseconds: 3200),
    this.clock = DateTime.now,
    this.transparentVideoSurface = false,
    this.onChromeLayoutChanged,
    this.onClose,
  });

  final PlaybackSession session;
  final Rect? origin;
  final CardArtwork? art;
  final EmbyViewServices? services;
  final EmbyViewSubtitles? subtitles;
  final EmbyViewLearning? learning;
  final ClipCapturer? clipCapturer;
  final LocalPreferences Function()? preferences;
  final bool initialLearningEnabled;
  final bool initialPanelOpen, initialSheetOpen, holdOpening, autoTickCredits, autoTickRetry;
  final bool transparentVideoSurface;
  final FutureOr<void> Function(EvPlayerChromeLayout)? onChromeLayoutChanged;
  final int retryCountdownSeconds;
  final String initialPanelTab, initialSheetTab;
  final String? initialLowerTab;
  final double? initialScrubHoverFraction, initialCompareSplit;
  final PlayerBarFocus? initialBarFocus;
  final int initialButtonIndex;
  final EvPlayerPopoverKind? initialPopover;
  final bool initialInfoOpen;
  final Duration? initialPreviewPosition;
  final bool initialMoreExpanded;
  final List<MediaSpecBadge>? initialSpecBadges;
  final Duration pauseDelay, idleHideDelay;
  final DateTime Function() clock;
  final VoidCallback? onClose;

  @override State<EvPlayerPage> createState() => _EvPlayerPageState();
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
  final _playerStackKey = GlobalKey(debugLabel: 'ev_player_stack');
  final _focusNode = FocusNode(debugLabel: 'ev_player_page_focus');
  final _scrubFocusNode = FocusNode(debugLabel: 'ev_player_scrub_focus');
  final Map<PlayerBarButtonId, FocusNode> _buttonFocusNodes = {
    for (final id in PlayerBarButtonId.values)
      id: FocusNode(debugLabel: 'ev_player_btn_${id.name}'),
  };
  final Map<PlayerBarButtonId, GlobalKey> _buttonKeys = {
    for (final id in const [
      PlayerBarButtonId.subtitles,
      PlayerBarButtonId.audio,
      PlayerBarButtonId.speed,
      PlayerBarButtonId.learning,
    ])
      id: GlobalKey(debugLabel: 'ev_player_btn_key_${id.name}'),
  };

  late PlaybackSnapshot _snap;
  late final ValueNotifier<PlaybackSnapshot> _snapNotifier;
  StreamSubscription<PlaybackSnapshot>? _sessionSub;
  PlayerBarLogic? _barLogic;
  StreamSubscription<PlayerBarState>? _barSub;
  PlayerBarState _barState = PlayerBarState();
  PlayerBarButtons? _barButtons;
  EvSizeClass? _boundSizeClass;
  bool _initialBarApplied = false;
  bool _suppressBarOverlayClose = false;
  EmbyViewServices? _boundServices;
  EmbyViewSubtitles? _boundSubtitles;
  EmbyViewLearning? _boundLearning;
  ClipCapturer? _boundClipCapturer;
  LocalPreferences Function() _resolvedPreferences = () => const LocalPreferences();
  PlayerFlowLogic? _flowLogic;
  PlayerTracksLogic? _tracksLogic;
  LearningLogic? _learningLogic;
  int _lastLearningNoticeRev = 0;
  bool _logicBound = false;
  AiRunState? _lastAiState;

  late bool _panelOpen = widget.initialPanelOpen, _compareActive = widget.initialCompareSplit != null, _comparePersistent = widget.initialCompareSplit != null;
  late bool _sheetOpen = widget.initialSheetOpen && !widget.initialPanelOpen;
  late String _panelTab = widget.initialPanelTab;
  late String _sheetTab = _normalizeSheetTab(widget.initialSheetTab);
  late EvPlayerPopoverKind? _activePopover = widget.initialPopover;
  String? _panelLowerTabOverride;
  late double _compareSplit = (widget.initialCompareSplit ?? 0.5).clamp(0.04, 0.96);
  bool _openingDone = false, _pauseCardVisible = false;
  late bool _infoOverlayOpen = widget.initialInfoOpen;
  bool _appliedTargetSubtitleHints = false;
  bool _screenLocked = false, _lockPromptShown = false, _lockPromptHovered = false, _statsOpen = false;
  bool _scrubHovering = false, _scrubbing = false, _flashAuroraTip = false, _toastVisible = false;
  bool _autoCompareSwept = false;
  int _seekLeftNonce = 0, _seekRightNonce = 0, _compareSweepNonce = 0;
  int _retryAttempt = 1, _retryNonce = 0;
  String _toastMessage = '';
  KeyEvent? _lastHandledKeyEvent;
  EvIconData? _toastIcon;
  Timer? _pauseTimer, _toastTimer, _auroraFlashTimer, _lockPromptTimer;
  DeletionMarks? _deletionMarks;
  PlayerTitlesLogic? _titles;
  late PlayTarget _openedTarget;
  final _preloaded = <String>{};

  /// The list was asked for while it was still loading.
  bool _pickListWanted = false;
  final GlobalKey<EvPickListState> _pickListKey = GlobalKey();
  late final EvPlayerMenuDelegate _menuDelegate;
  bool? _menuHasNextItem;
  _PersonVisit? _personVisit;
  bool _leavingPlayer = false;
  EvPlayerChromeLayout? _lastNotifiedChromeLayout;
  _TvInsetOwner _insetOwner = _TvInsetOwner.other;
  bool _handoffPending = false;

  void _notifyChromeLayoutIfChanged(
    EvPlayerChromeLayout next,
    _TvInsetOwner owner,
  ) {
    final notify = widget.onChromeLayoutChanged;
    if (notify == null || (next == _lastNotifiedChromeLayout && owner == _insetOwner)) return;
    final handoff = owner != _TvInsetOwner.other &&
        (_handoffPending || (_insetOwner != _TvInsetOwner.other && owner != _insetOwner));
    _insetOwner = owner;
    _handoffPending = handoff;
    // Each accepted layout is a distinct request, even after A -> B -> A.
    _lastNotifiedChromeLayout = next;
    bool current() => mounted && identical(_lastNotifiedChromeLayout, next);
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) async {
      if (!current()) return;
      try {
        await notify(next);
      } catch (_) {
        // Keep the menu usable, but never reveal the title on a failed move.
        if (handoff && owner == _TvInsetOwner.subtitlePopup && current()) {
          setState(() => _handoffPending = false);
        }
        return;
      }
      if (handoff && current()) {
        // Android lays out both subtitle views after acknowledging the margins.
        await binding.endOfFrame;
        if (current()) setState(() => _handoffPending = false);
      }
    });
  }

  static String _normalizeSheetTab(String tab) {
    if (tab == 'episodes') return 'episodes';
    if (tab == 'cast') return 'cast';
    return 'chapters';
  }

  PlayerFlowLogic get _flow => _flowLogic!;
  PlayerFlowState? get _flowState => _flowLogic?.state;
  LearningState? get _learnState => _learningLogic?.state;
  bool get _learningEnabled => _learnState?.enabled ?? false;
  bool get _notebookOpen => !_leavingPlayer && (_learnState?.notebookOpen ?? false);

  bool get _creditsActive => _snap.creditsCountingDown;
  bool get _failed => _snap.phase == PlaybackPhase.failed;
  bool get _isOpeningDone => _openingDone && !widget.holdOpening && !_failed;
  bool get _sheetActive => _sheetOpen && !_creditsActive && !_failed && !_screenLocked;
  bool get _popoverActive => _activePopover != null && !_creditsActive && !_failed && !_screenLocked;
  bool get _showPauseInfo =>
      ((_pauseCardVisible && !_learningEnabled) || _infoOverlayOpen) &&
      !_creditsActive && !_failed && !_sheetActive && !_popoverActive && !_screenLocked && _personVisit == null;
  bool get _scrubActive => _scrubHovering || _scrubbing || widget.initialScrubHoverFraction != null;
  bool get _skipIntroVisible =>
      _flowState?.showSkipIntro(
        openingDone: _isOpeningDone,
        blocked: _screenLocked || _showPauseInfo || _sheetActive || _popoverActive || _scrubActive ||
            _personVisit != null || _notebookOpen,
      ) ??
      (_snap.canSkipIntro && _isOpeningDone && !_creditsActive && !_screenLocked &&
          !_showPauseInfo && !_sheetActive && !_popoverActive && !_scrubActive &&
          _personVisit == null && !_notebookOpen);
  SubtitleSnapshot? get _activeSubSnap => _tracksLogic?.state.subtitleSnapshot;
  ShortcutBindings get _shortcuts => _resolvedPreferences().shortcuts;

  @override
  void initState() {
    super.initState();
    final skip = widget.holdOpening || widget.initialPanelOpen || widget.initialSheetOpen || widget.initialCompareSplit != null || widget.initialScrubHoverFraction != null;
    _openCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: skip ? 1.0 : 0.0);
    if (!skip) _openCtrl.forward();
    _snap = widget.session.snapshot;
    _openedTarget = _snap.target;
    _snapNotifier = ValueNotifier<PlaybackSnapshot>(_snap);
    final openedAt = identical(widget.clock, DateTime.now) ? EvPlayer.lastOpenedAt : null;
    _firstFrame = EvFirstFrameTracker(clock: widget.clock, startedAt: openedAt);
    _observeFirstFrame(_snap);
    _sessionSub = widget.session.changes.listen(_onSessionSnapshot, onDone: _discardVisitsOnDone);
    _syncPauseState(_snap);
    _menuDelegate = EvPlayerMenuDelegate(
      togglePlayPause: _togglePlayPause,
      seekBack10: () => _seekBy(const Duration(seconds: -10)),
      seekForward10: () => _seekBy(const Duration(seconds: 10)),
      previousCue: () {
        final logic = _learningLogic;
        if (logic != null) unawaited(logic.jumpPreviousCue());
        _pokeControls();
      },
      nextCue: () {
        final logic = _learningLogic;
        if (logic != null) unawaited(logic.jumpNextCue());
        _pokeControls();
      },
      nextEpisode: () => _step(1),
      toggleSubtitlePanel: () => _togglePanelTab('subs'),
      triggerAiSubtitle: _triggerAiSubtitleFromMenu,
      toggleAnime4k: () {
        unawaited(widget.session.setAnime4k(!_snap.anime4k.requested));
        _pokeControls();
      },
      toggleFullscreen: () {
        if (_notebookOpen || _personVisit != null) return;
        unawaited(widget.session.setFullscreen(!_snap.fullscreen));
        _pokeControls();
      },
      handleBack: _handleEscapeOrBack,
      closePlayer: _handleClose,
      isFailed: () => _snap.phase == PlaybackPhase.failed || _notebookOpen || _personVisit != null,
      markForDeletion: _toggleDelete,
      togglePickList: _togglePickList,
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
    required EmbyViewLearning? learning,
    required LocalPreferences Function() preferences,
    required bool sessionChanged,
  }) {
    _resolvedPreferences = preferences;
    final flowNeedsRebind = !_logicBound || sessionChanged || !identical(services, _boundServices);
    final tracksNeedsRebind = !_logicBound || sessionChanged || !identical(subtitles, _boundSubtitles);
    final learningNeedsRebind =
        !_logicBound ||
        sessionChanged ||
        flowNeedsRebind ||
        tracksNeedsRebind ||
        !identical(learning, _boundLearning) ||
        !identical(widget.clipCapturer, _boundClipCapturer);
    if (learningNeedsRebind) {
      _learningLogic?.removeListener(_onLearningChanged);
      _learningLogic?.dispose();
      _learningLogic = null;
    }
    if (flowNeedsRebind) {
      _flowLogic?.removeListener(_onFlowChanged);
      _flowLogic?.dispose();
      _boundServices = services;
      _flowLogic = PlayerFlowLogic(services: services, session: widget.session);
      _flowLogic!.addListener(_onFlowChanged);
      _syncNextEpisode();
    }
    if (tracksNeedsRebind) {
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
    }
    if (learningNeedsRebind) {
      _boundLearning = learning;
      _boundClipCapturer = widget.clipCapturer;
      final sc = _resolvedPreferences().shortcuts;
      _learningLogic = LearningLogic(
        services: services,
        session: widget.session,
        learning: learning,
        preferences: () => _resolvedPreferences(),
        subtitlePanel: _tracksLogic?.panel,
        clipCapturer: widget.clipCapturer,
        shortcutLabels: {
          if (!isEmbyViewAndroidTv)
            for (final a in ShortcutAction.values) a: ?sc.shortLabelFor(a),
        },
        initialEnabled: !_logicBound && widget.initialLearningEnabled,
      );
      if (_screenLocked) _learningLogic!.setScreenLocked(true);
      _lastLearningNoticeRev = 0;
      _learningLogic!.addListener(_onLearningChanged);
      if (_learningLogic!.state.notice != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _consumeLearningNotice();
        });
      }
    }
    _logicBound = true;
  }

  void _onTracksChanged() {
    if (!mounted) return;
    final sub = _activeSubSnap;
    final nextAi = sub?.ai?.state;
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

  bool get _isAnime => _flowState?.isAnime ?? false;

  MediaVersion? _selectedVersion() {
    final versions = _flowState?.detail?.versions;
    if (versions == null || versions.isEmpty) return null;
    final srcId = _flowLogic?.activeVersionId() ?? _snap.mediaSourceId ?? _snap.target.mediaSourceId;
    if (srcId != null && srcId.isNotEmpty) {
      for (final v in versions) {
        if (v.id == srcId) return v;
      }
    }
    return versions.first;
  }

  List<MediaVersion> get _switchableVersions {
    if (_flowState?.isOffline == true) {
      return const <MediaVersion>[];
    }
    return _flowState?.detail?.versions ?? const <MediaVersion>[];
  }

  Future<void> _selectVersion(MediaVersion version) async {
    final flow = _flowLogic;
    if (flow == null) return;
    final target = await flow.switchVersion(version);
    if (!mounted || !identical(_flowLogic, flow) || target == null) return;
    final replacement = flow.takeReplacementTarget() ?? target;
    EvPlayer.replaceActiveTarget(context, widget.session, replacement);
  }

  bool get _hasPeople => _flowState?.hasPeople ?? false;

  PlayerBarButtons _computeBarButtons(EvSizeClass sizeClass) {
    final flow = _flow.state;
    return playerBarButtons(
      canSelectEpisodes: flow.canSelectEpisodes,
      hasPreviousItem: _canStep(-1),
      hasNextItem: _canStep(1),
      hasTitles: _titles?.wall != null,
      hasChapters: _snap.chapters.isNotEmpty,
      hasPeople: _hasPeople,
      isAnime: _isAnime,
      anime4kAvailable:
          _snap.anime4k.supported ||
          _snap.anime4k.state != Anime4kState.unsupported,
      size: sizeClass == EvSizeClass.big
          ? PlayerBarSize.large
          : PlayerBarSize.desktop,
      learningMode: _learningEnabled,
      pictureInPictureSupported: _snap.pictureInPictureSupported,
      canDelete: evCanDelete(context, _deleteCard),
    );
  }

  void _bindTitles() {
    final next = EvPlayerTitles.maybeOf(context);
    if (!identical(next, _titles)) {
      _titles?.removeListener(_onTitlesChanged);
      _titles = next?..addListener(_onTitlesChanged);
    }
    next?.attach(widget.session);
  }

  /// The artwork the player was opened with belongs to that film, or to every
  /// episode of that series; a title played after it brings its own.
  CardArtwork? get _art {
    final now = _snap.target, opened = _openedTarget;
    final series = _snap.item?.seriesId ?? now.seriesId;
    return now.itemId == opened.itemId ||
            (series != null && (series == opened.seriesId || series == opened.itemId))
        ? widget.art
        : null;
  }

  /// Loads what the opening screen of the titles on either side shows, so a
  /// step does not go through black.
  void _preloadNeighbours() {
    if (widget.transparentVideoSurface) return;
    for (final card in [_titles?.next, _titles?.previous]) {
      if (card == null || !_preloaded.add(card.id)) continue;
      for (final ref in [card.art.stage.layers.firstOrNull?.source, card.art.logo]) {
        if (ref != null) unawaited(precacheImage(ref.image, context, onError: (_, _) {}));
      }
    }
  }

  // The list may report while it is being attached, which happens in build.
  void _onTitlesChanged() => scheduleMicrotask(() {
    if (!mounted) return;
    _preloadNeighbours();
    _syncNextEpisode();
    _syncBarButtons();
    setState(() {});
    if (_pickListWanted && !(_titles?.opening ?? false)) {
      _pickListWanted = false;
      if (_titles?.wall == null) {
        _showToast('没有找到片单');
      } else if (!_pickListOpen) {
        _togglePickList();
      }
    }
  });

  /// Whether the film's list, rather than the session's own queue, holds the
  /// item before or after.
  bool _stepsThroughTitles(int delta) {
    final titles = _titles;
    if (titles == null || titles.wall == null || titles.followsSessionQueue) return false;
    return titles.ownsOrder ||
        (delta < 0 ? _snap.previousEpisode : _snap.nextEpisode) == null;
  }

  bool _canStep(int delta) {
    if (_stepsThroughTitles(delta)) {
      return (delta < 0 ? _titles!.previous : _titles!.next) != null;
    }
    return delta < 0 ? _snap.previousEpisode != null : _flow.state.hasNextItem;
  }

  void _step(int delta) {
    if (!_canStep(delta)) {
      if (_titles?.opening ?? false) {
        _showToast('正在载入片单');
      } else if (_snap.item?.kind == MediaKind.movie && _titles?.wall != null) {
        _showToast(delta < 0 ? '已经是第一部' : '已经是最后一部');
      }
      return;
    }
    if (_stepsThroughTitles(delta)) {
      _showToast(
        (delta < 0 ? _titles!.previous : _titles!.next)!.title,
        icon: delta < 0 ? EvIcons.prev : EvIcons.next,
      );
      _reportTitleError(_titles!.step(delta));
    } else {
      unawaited(delta < 0 ? _flow.playPrevious() : _flow.playNext());
    }
    _pokeControls();
  }

  Future<void> _stepFromBar(int delta) async {
    if (!_canStep(delta)) return;
    // The bar's own next button leaves an episode's watched state alone.
    if (delta > 0 && !_stepsThroughTitles(delta)) return widget.session.playNext();
    _step(delta);
  }

  void _reportTitleError(Future<String?> change) => unawaited(change.then((error) {
    if (mounted && error != null) _showToast(error, icon: EvIcons.info);
  }));

  bool get _pickListOpen =>
      _panelOpen && _panelTab == 'titles' && !_creditsActive && !_failed && !_screenLocked;

  /// The pick list for a film, the episode drawer for a series.
  bool _togglePickList() {
    if (_creditsActive || _failed || _screenLocked) return false;
    if (_titles?.opening ?? false) {
      _pickListWanted = true;
      _showToast('正在载入片单');
      return true;
    }
    if (_titles?.wall != null) {
      _togglePanelTab('titles');
      return true;
    }
    if (!_flow.state.canSelectEpisodes) return false;
    _toggleSheetTab('episodes');
    return true;
  }

  void _playFromList(MediaCard card, PlayTarget target, int index) {
    _closePanel();
    _reclaimPlayerFocus();
    if (card.kind != MediaKind.movie) {
      EvPlayer.replaceActiveTarget(context, widget.session, target);
    } else if (card.id != _snap.item?.id || _titles!.switching || _titles!.followsSessionQueue) {
      _reportTitleError(_titles!.play(target, index));
    }
  }

  void _bindDeletionMarks() {
    final next = evDeletionMarksOf(context);
    if (identical(next, _deletionMarks)) return;
    _deletionMarks?.removeListener(_onDeletionMarks);
    _deletionMarks = next?..addListener(_onDeletionMarks);
    if (next != null) scheduleMicrotask(next.ensureLoaded);
  }

  void _onDeletionMarks() {
    if (!mounted) return;
    _syncBarButtons();
    setState(() {});
  }

  bool get _deleteMarked {
    final card = _deleteCard;
    return card != null && (_deletionMarks?.isMarked(card) ?? false);
  }

  /// What is playing, never the detail left over from the previous title.
  MediaCard? get _deleteCard {
    final item = _snap.item, detail = _flow.state.detail?.card;
    return detail != null && detail.id == (item?.id ?? _snap.target.itemId) ? detail : item;
  }

  bool _toggleDelete() {
    // While the list is open the key acts on the title chosen there.
    final list = _pickListOpen ? _pickListKey.currentState : null;
    if (list != null) {
      list.markSelected();
      return true;
    }
    final card = _deleteCard;
    if (!evCanDelete(context, card)) return false;
    final marked = !_deleteMarked;
    unawaited(_deletionMarks!.toggle(card!).then((error) {
      if (mounted && error != null) _showToast('删除标记没有保存：$error');
    }));
    _showToast(marked ? '今晚删除' : '已撤销删除', icon: marked ? EvIcons.trash : EvIcons.undo);
    _pokeControls();
    return true;
  }

  void _syncBarButtons() {
    final sizeClass = _boundSizeClass ?? EvSizeClass.desk;
    final next = _computeBarButtons(sizeClass);
    _barButtons = next;
    _barLogic?.updateButtons(next);
  }

  void _rebindBarLogic(EvSizeClass sizeClass, {required bool sessionChanged}) {
    final needsRebind =
        _barLogic == null || sessionChanged || _boundSizeClass != sizeClass;
    _boundSizeClass = sizeClass;
    final buttons = _computeBarButtons(sizeClass);
    _barButtons = buttons;
    if (!needsRebind) {
      _barLogic!.updateButtons(buttons);
      return;
    }
    unawaited(_barSub?.cancel());
    unawaited(_barLogic?.dispose());
    final logic = PlayerBarLogic(
      session: widget.session,
      buttons: buttons,
      size: sizeClass == EvSizeClass.big
          ? PlayerBarSize.large
          : PlayerBarSize.desktop,
      onButton: _handleBarButton,
      onExit: _handleBarExit,
      onStep: _stepFromBar,
      onCloseOverlay: _handleBarCloseOverlay,
      autoHideDelay: widget.idleHideDelay,
    );
    _barLogic = logic;
    _barState = logic.state;
    _barSub = logic.changes.listen(_onBarStateChanged);
    if (!_initialBarApplied) {
      _initialBarApplied = true;
      if (widget.initialBarFocus == PlayerBarFocus.progress ||
          widget.initialPanelOpen ||
          widget.initialSheetOpen ||
          widget.initialPopover != null ||
          widget.initialInfoOpen ||
          widget.initialScrubHoverFraction != null) {
        logic.show();
      }
      if (widget.initialBarFocus == PlayerBarFocus.buttons) {
        logic.show();
        unawaited(logic.keyDown(PlayerBarKey.down));
        for (var i = 0; i < widget.initialButtonIndex; i++) {
          unawaited(logic.keyDown(PlayerBarKey.right));
        }
      }
      if (_creditsActive) {
        logic.openOverlay(PlayerBarOverlay.nextEpisode);
      } else if (widget.initialPopover != null) {
        logic.openOverlay(PlayerBarOverlay.popup);
      } else if (widget.initialInfoOpen) {
        logic.openOverlay(PlayerBarOverlay.information);
      } else if (widget.initialSheetOpen) {
        logic.openOverlay(PlayerBarOverlay.drawer);
      } else if (widget.initialPanelOpen) {
        logic.openOverlay(PlayerBarOverlay.sidePanel);
      }
      _barState = logic.state;
    }
  }

  void _onBarStateChanged(PlayerBarState next) {
    if (!mounted) return;
    final prev = _barState;
    setState(() => _barState = next);
    if (next.hasOpenThing) return;
    if (next.focus == PlayerBarFocus.buttons) {
      final btn = _barLogic?.buttons.elementAtOrNull(next.buttonIndex);
      final node = btn != null ? _buttonFocusNodes[btn.id] : null;
      if (node != null && node.canRequestFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !_barState.hasOpenThing &&
              _barState.focus == PlayerBarFocus.buttons &&
              node.canRequestFocus) {
            node.requestFocus();
          }
        });
      }
    } else if (next.focus == PlayerBarFocus.progress &&
        prev.focus != PlayerBarFocus.progress) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_barState.hasOpenThing &&
            _barState.focus == PlayerBarFocus.progress &&
            _scrubFocusNode.canRequestFocus) {
          _scrubFocusNode.requestFocus();
        }
      });
    } else if (next.focus == PlayerBarFocus.hidden &&
        prev.focus != PlayerBarFocus.hidden) {
      _reclaimPlayerFocus();
    }
  }

  Future<void> _handleBarButton(PlayerBarButton button) async {
    switch (button.id) {
      case PlayerBarButtonId.information:
        _pauseTimer?.cancel();
        _pauseTimer = null;
        setState(() {
          _infoOverlayOpen = true;
          _panelOpen = false;
          _sheetOpen = false;
          _activePopover = null;
          _statsOpen = false;
        });
        _ensureSheetDataLoaded();
      case PlayerBarButtonId.episodes:
        _openSheet(tab: 'episodes', syncBar: false);
      case PlayerBarButtonId.chapters:
        _openSheet(tab: 'chapters', syncBar: false);
      case PlayerBarButtonId.people:
        _openSheet(tab: 'cast', syncBar: false);
      case PlayerBarButtonId.learning:
        if (_learningEnabled) {
          _openPopover(EvPlayerPopoverKind.learn, syncBar: false);
        } else {
          // Turning learning mode on does not open the popup; pop the overlay
          // pushed by PlayerBarLogic.activateButton.
          _suppressBarOverlayClose = true;
          await _barLogic?.closeOverlay();
          _suppressBarOverlayClose = false;
          _toggleLearningMode();
        }
      case PlayerBarButtonId.learningAutoPause:
        _learningLogic?.toggleAutoPause();
        _pokeControls();
      case PlayerBarButtonId.learningMask:
        _learningLogic?.cycleMaskMode();
        _pokeControls();
      case PlayerBarButtonId.learningPeek:
        final ctrl = _learningLogic;
        if (ctrl != null) {
          if (ctrl.state.maskMode == LearningMaskMode.bilingual) {
            ctrl.beginPeek();
          } else {
            ctrl.togglePeeking();
          }
        }
        _pokeControls();
      case PlayerBarButtonId.learningVocab:
        _openNotebook();
      case PlayerBarButtonId.anime4k:
        unawaited(widget.session.setAnime4k(!_snap.anime4k.requested));
      case PlayerBarButtonId.speed:
        _openPopover(EvPlayerPopoverKind.speed, syncBar: false);
      case PlayerBarButtonId.subtitles:
        _openPopover(EvPlayerPopoverKind.subs, syncBar: false);
      case PlayerBarButtonId.audio:
        _openPopover(EvPlayerPopoverKind.audio, syncBar: false);
      case PlayerBarButtonId.volume:
        unawaited(widget.session.setMuted(!_snap.muted));
      case PlayerBarButtonId.pictureInPicture:
        unawaited(_togglePictureInPicture());
      case PlayerBarButtonId.fullscreen:
        unawaited(widget.session.setFullscreen(!_snap.fullscreen));
      case PlayerBarButtonId.delete:
        _toggleDelete();
      case PlayerBarButtonId.titles:
        _openPanelTab('titles');
      case PlayerBarButtonId.playPause:
      case PlayerBarButtonId.previousEpisode:
      case PlayerBarButtonId.nextEpisode:
      case PlayerBarButtonId.more:
        break;
    }
  }

  void _handleBarExit() {
    if (_screenLocked) {
      _pokeLockPrompt();
      return;
    }
    if (_snap.fullscreen) {
      unawaited(widget.session.setFullscreen(false));
      _pokeControls();
      return;
    }
    _handleClose();
  }

  void _handleBarCloseOverlay(PlayerBarOverlay overlay) {
    if (_suppressBarOverlayClose || !mounted) return;
    switch (overlay) {
      case PlayerBarOverlay.popup:
        if (_activePopover != null) {
          setState(() => _activePopover = null);
        }
      case PlayerBarOverlay.drawer:
        if (_sheetOpen) {
          setState(() => _sheetOpen = false);
          _syncPauseState(_snap);
        }
      case PlayerBarOverlay.sidePanel:
        if (_panelOpen) {
          setState(() => _panelOpen = false);
          if (_panelTab == 'titles') _reclaimPlayerFocus();
        }
      case PlayerBarOverlay.information:
        if (_infoOverlayOpen || _pauseCardVisible) {
          setState(() {
            _infoOverlayOpen = false;
            _pauseCardVisible = false;
          });
        }
      case PlayerBarOverlay.nextEpisode:
        unawaited(_flow.dismissCreditsPrompt(creditsRun: _flow.state.creditsRun));
    }
  }

  void _popBarOverlayIfMatches(PlayerBarOverlay overlay) {
    final logic = _barLogic;
    if (logic == null || logic.state.overlay != overlay) return;
    _suppressBarOverlayClose = true;
    unawaited(logic.closeOverlay().whenComplete(() {
      _suppressBarOverlayClose = false;
    }));
  }

  Rect? _anchorRectForPopover(EvPlayerPopoverKind? kind) {
    if (kind == null) return null;
    final id = switch (kind) {
      EvPlayerPopoverKind.subs => PlayerBarButtonId.subtitles,
      EvPlayerPopoverKind.audio => PlayerBarButtonId.audio,
      EvPlayerPopoverKind.speed => PlayerBarButtonId.speed,
      EvPlayerPopoverKind.learn => PlayerBarButtonId.learning,
    };
    final btnCtx = _buttonKeys[id]?.currentContext;
    final stackCtx = _playerStackKey.currentContext;
    if (btnCtx == null || stackCtx == null) return null;
    final btnBox = btnCtx.findRenderObject() as RenderBox?;
    final stackBox = stackCtx.findRenderObject() as RenderBox?;
    if (btnBox == null || stackBox == null || !btnBox.hasSize) return null;
    final topLeft = btnBox.localToGlobal(Offset.zero, ancestor: stackBox);
    return topLeft & btnBox.size;
  }

  FocusNode? _returnFocusForPopover(EvPlayerPopoverKind? kind) {
    if (kind == null) return null;
    final id = switch (kind) {
      EvPlayerPopoverKind.subs => PlayerBarButtonId.subtitles,
      EvPlayerPopoverKind.audio => PlayerBarButtonId.audio,
      EvPlayerPopoverKind.speed => PlayerBarButtonId.speed,
      EvPlayerPopoverKind.learn => PlayerBarButtonId.learning,
    };
    return _buttonFocusNodes[id];
  }

  FocusNode? _returnFocusForSheet(String tab) {
    final id = switch (tab) {
      'episodes' => PlayerBarButtonId.episodes,
      'cast' => PlayerBarButtonId.people,
      _ => PlayerBarButtonId.chapters,
    };
    return _buttonFocusNodes[id];
  }

  FocusNode? _returnFocusForPanel(String tab) {
    final id = switch (tab) {
      'audio' => PlayerBarButtonId.audio,
      'video' || 'pic' => PlayerBarButtonId.speed,
      'learn' => PlayerBarButtonId.learning,
      _ => PlayerBarButtonId.subtitles,
    };
    return _buttonFocusNodes[id];
  }

  void _onFlowChanged() {
    if (!mounted) return;
    _syncNextEpisode();
    _syncBarButtons();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindDeletionMarks();
    _bindTitles();
    final scopeServices = EvScope.maybeOf(context)?.services;
    final resolvedServices = _resolveServices(scopeServices);
    final nextSubs = widget.subtitles ?? resolvedServices?.subtitles;
    final nextLearning = widget.learning ?? resolvedServices?.learning;
    final sizeClass = EvScaleScope.of(context);
    _rebindLogic(
      services: resolvedServices,
      subtitles: nextSubs,
      learning: nextLearning,
      preferences: _resolvePreferences(scopeServices),
      sessionChanged: false,
    );
    _rebindBarLogic(sizeClass, sessionChanged: false);
    if (_sheetOpen) {
      scheduleMicrotask(() {
        if (!mounted || !_sheetOpen) return;
        _ensureSheetDataLoaded();
        if (_sheetTab == 'episodes') _ensureEpisodesLoaded();
      });
    }
    if (_activePopover == EvPlayerPopoverKind.speed) {
      scheduleMicrotask(() {
        if (!mounted || _activePopover != EvPlayerPopoverKind.speed) return;
        unawaited(_flowLogic?.loadDetail());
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
    final nextLearning = widget.learning ?? resolvedServices?.learning;
    if (sessionChanged) {
      _discardNotebook();
      _discardPersonVisit();
      _leavingPlayer = false;
      unawaited(_sessionSub?.cancel());
      _snap = widget.session.snapshot;
      _openedTarget = _snap.target;
      _snapNotifier.value = _snap;
      _retryAttempt = 1;
      _retryNonce = 0;
      _sheetOpen = false;
      _resetForGeneration(_snap);
      _sessionSub = widget.session.changes.listen(_onSessionSnapshot, onDone: _discardVisitsOnDone);
      _titles?.attach(widget.session);
    }
    _rebindLogic(
      services: resolvedServices,
      subtitles: nextSubs,
      learning: nextLearning,
      preferences: _resolvePreferences(scopeServices),
      sessionChanged: sessionChanged,
    );
    _rebindBarLogic(EvScaleScope.of(context), sessionChanged: sessionChanged);
    if (_sheetOpen) {
      scheduleMicrotask(() {
        if (!mounted || !_sheetOpen) return;
        _ensureSheetDataLoaded();
        if (_sheetTab == 'episodes') _ensureEpisodesLoaded();
      });
    }
    if (_activePopover == EvPlayerPopoverKind.speed) {
      scheduleMicrotask(() {
        if (!mounted || _activePopover != EvPlayerPopoverKind.speed) return;
        unawaited(_flowLogic?.loadDetail());
      });
    }
  }

  void _consumeLearningNotice() {
    final logic = _learningLogic;
    if (logic == null) return;
    final st = logic.state;
    final msg = st.notice;
    if (msg == null || st.noticeRevision == _lastLearningNoticeRev) return;
    _lastLearningNoticeRev = st.noticeRevision;
    final onExpired = logic.clearNotice();
    if (_creditsActive || _barState.hasOpenThing) return;
    final icon = (msg.startsWith('上一句') || msg.startsWith('已经是第一句') || msg.startsWith('重播本句'))
        ? EvIcons.prevCue
        : (msg.startsWith('下一句') || msg.startsWith('已经是最后一句'))
            ? EvIcons.nextCue
            : EvIcons.book;
    _showToast(msg, icon: icon, onExpired: onExpired);
  }

  void _setScreenLocked(bool value) {
    if (_boundSizeClass == EvSizeClass.big) return;
    if (_screenLocked == value) return;
    _screenLocked = value;
    _learningLogic?.setScreenLocked(value);
    if (value) {
      _panelOpen = false;
      _sheetOpen = false;
      _activePopover = null;
      _statsOpen = false;
      _pauseCardVisible = false;
      _infoOverlayOpen = false;
      _compareActive = false;
      _lockPromptShown = true;
      _lockPromptHovered = false;
      _scheduleLockPromptHide();
      _discardPersonVisit(notify: false);
    } else {
      _lockPromptTimer?.cancel();
      _lockPromptTimer = null;
      _lockPromptShown = false;
      _lockPromptHovered = false;
      _barLogic?.show();
    }
    _reclaimPlayerFocus();
    if (value) {
      // The prompt at the bottom says it all; an older toast would compete.
      _toastTimer?.cancel();
      setState(() => _toastVisible = false);
    } else {
      _showToast('已解除锁定', icon: EvIcons.screenUnlock);
    }
  }

  void _onLearningChanged() {
    if (!mounted) return;
    if (_learningEnabled && _pauseCardVisible) {
      _pauseCardVisible = false;
    }
    _syncBarButtons();
    _consumeLearningNotice();
    setState(() {});
  }

  void _toggleLearningMode() {
    final logic = _learningLogic;
    if (logic == null) return;
    final willEnable = !logic.state.enabled;
    logic.toggleEnabled();
    if (willEnable && logic.state.enabled) {
      final closePanel = _panelOpen && _panelTab == 'subs';
      final closePopover = _activePopover == EvPlayerPopoverKind.subs;
      if (closePanel || closePopover) {
        setState(() {
          if (closePanel) {
            _panelOpen = false;
            _popBarOverlayIfMatches(PlayerBarOverlay.sidePanel);
          }
          if (closePopover) {
            _activePopover = null;
            _popBarOverlayIfMatches(PlayerBarOverlay.popup);
          }
        });
      }
    }
    _syncBarButtons();
    _reclaimPlayerFocus();
    _pokeControls();
  }

  void _observeFirstFrame(PlaybackSnapshot snap) => _firstFrame.observe(snap, onRecorded: () {
    if (!mounted) return;
    setState(() => _openingDone = true);
    _applyTargetSubtitleHintsIfNeeded(snap);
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
    _lastNotifiedChromeLayout = null;
    _insetOwner = _TvInsetOwner.other;
    _handoffPending = false;
    _pauseTimer?.cancel(); _pauseTimer = null;
    _auroraFlashTimer?.cancel(); _auroraFlashTimer = null;
    _toastTimer?.cancel(); _toastTimer = null;
    _firstFrame.reset(generation: next.generation);
    _openingDone = _pauseCardVisible = _infoOverlayOpen = _flashAuroraTip = _compareActive = _comparePersistent = _statsOpen = _sheetOpen = false;
    _appliedTargetSubtitleHints = false;
    _activePopover = null;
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
      prev.pictureInPictureSupported == next.pictureInPictureSupported &&
      prev.pictureInPicture == next.pictureInPicture &&
      prev.anime4k == next.anime4k &&
      prev.failure == next.failure &&
      identical(prev.chapters, next.chapters) &&
      _sameTracks(prev.audioTracks, next.audioTracks) &&
      _sameTracks(prev.subtitleTracks, next.subtitleTracks);

  void _syncNextEpisode() {
    final enabled = _canStep(1);
    if (enabled != _menuHasNextItem && EvPlayer.activePlayerActions == _menuDelegate) {
      _menuHasNextItem = enabled;
      unawaited(EvMenuChannel.instance.syncNextEpisode(enabled));
    }
  }

  void _onSessionSnapshot(PlaybackSnapshot next) {
    if (!mounted) return;
    final prev = _snap, genChanged = next.generation != prev.generation;
    if (_openingDone && _isPureProgressTick(prev, next)) {
      _snap = next;
      _snapNotifier.value = next;
      return;
    }
    if (genChanged || next.target.itemId != prev.target.itemId ||
        next.phase == PlaybackPhase.failed || next.phase == PlaybackPhase.ended) {
      _discardNotebook();
      _discardPersonVisit();
    }
    final itemChanged = next.target.itemId != prev.target.itemId;
    final wasCredits = prev.creditsCountingDown;
    final nowCredits = next.creditsCountingDown;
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
        _infoOverlayOpen = false;
        if (_panelTab == 'titles') _panelOpen = false;
      }
      genChanged ? _resetForGeneration(next) : _observeFirstFrame(next);
      if (_openingDone && !_appliedTargetSubtitleHints) {
        _applyTargetSubtitleHintsIfNeeded(next);
      }
      if (nowCredits || next.phase == PlaybackPhase.failed) {
        closedPanel = _panelOpen || _sheetOpen || _infoOverlayOpen || _activePopover != null;
        _panelOpen = _sheetOpen = _statsOpen = _pauseCardVisible = _infoOverlayOpen = _compareActive = false;
        _activePopover = null;
        _pauseTimer?.cancel(); _pauseTimer = null;
        _discardPersonVisit(notify: false);
      }
      if (next.anime4k.state != Anime4kState.active && _compareActive && widget.initialCompareSplit == null) _compareActive = false;
    });
    _syncBarButtons();
    if (prev.phase == PlaybackPhase.failed && next.phase != PlaybackPhase.failed) {
      _reclaimPlayerFocus();
    }
    if (!wasCredits && nowCredits) {
      if (_barLogic?.state.overlay != PlayerBarOverlay.nextEpisode) {
        _barLogic?.openOverlay(PlayerBarOverlay.nextEpisode);
      }
    } else if (wasCredits && !nowCredits) {
      _popBarOverlayIfMatches(PlayerBarOverlay.nextEpisode);
    }
    if (closedPanel && !nowCredits) _reclaimPlayerFocus();
    if (!genChanged) {
      _handleAnime4kTransition(prev.anime4k, next.anime4k);
      final notice = next.subtitleSelectionNotice;
      if (notice != null && notice != prev.subtitleSelectionNotice &&
          widget.session.snapshot.subtitleSelectionNotice == notice) {
        _showToast(notice.message, icon: EvIcons.info);
      }
    }
    _syncPauseState(next);
    if (!genChanged && wasCredits && !nowCredits) {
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
    if (snap.phase == PlaybackPhase.paused && !_creditsActive && !_sheetOpen && !_infoOverlayOpen && _personVisit == null) {
      if (!_pauseCardVisible && _pauseTimer == null) {
        _pauseTimer = Timer(widget.pauseDelay, () {
          _pauseTimer = null;
          if (mounted && _snap.phase == PlaybackPhase.paused && !_creditsActive && !_sheetOpen && !_infoOverlayOpen && _personVisit == null) {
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
      _pokeLockPrompt();
      return;
    }
    _barLogic?.mouseMoved();
  }

  void _pokeLockPrompt() {
    if (!_screenLocked) return;
    if (!_lockPromptShown) setState(() => _lockPromptShown = true);
    _scheduleLockPromptHide();
  }

  void _scheduleLockPromptHide([Duration delay = const Duration(milliseconds: 2400)]) {
    _lockPromptTimer?.cancel();
    _lockPromptTimer = Timer(delay, () {
      _lockPromptTimer = null;
      if (mounted && _screenLocked && !_lockPromptHovered && _lockPromptShown) {
        setState(() => _lockPromptShown = false);
      }
    });
  }

  void _setLockPromptHovered(bool hovered) {
    if (_lockPromptHovered == hovered) return;
    _lockPromptHovered = hovered;
    if (hovered) {
      _lockPromptTimer?.cancel();
      _lockPromptTimer = null;
      if (!_lockPromptShown) {
        setState(() => _lockPromptShown = true);
      }
    } else {
      _scheduleLockPromptHide(const Duration(milliseconds: 1200));
    }
  }

  void _pokeControls() {
    if (_screenLocked) return;
    if (_boundSizeClass == EvSizeClass.desk) {
      _barLogic?.mouseMoved();
    } else if (_barLogic != null && !_barLogic!.state.visible) {
      _barLogic!.show();
    }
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

  void _showToast(String message, {EvIconData? icon, VoidCallback? onExpired}) {
    _toastTimer?.cancel();
    setState(() { _toastMessage = message; _toastIcon = icon; _toastVisible = true; });
    _toastTimer = Timer(const Duration(milliseconds: 3200), () {
      if (!mounted) return;
      setState(() => _toastVisible = false);
      if (!_creditsActive && !_barState.hasOpenThing) onExpired?.call();
    });
  }

  void _togglePlayPause() { unawaited(_snap.phase == PlaybackPhase.playing ? widget.session.pause() : widget.session.resume()); _pokeControls(); }
  void _seekBy(Duration d) { unawaited(widget.session.seekBy(d)); setState(() => d.isNegative ? _seekLeftNonce++ : _seekRightNonce++); _pokeControls(); }

  void _setPlaybackSpeed(double speed) {
    unawaited(widget.session.setPlaybackSpeed(speed));
    _showToast('播放倍速 ${evFormatPlaybackSpeed(speed)}', icon: EvIcons.slowSpeed);
    _pokeControls();
  }

  void _setZoomMode(VideoZoomMode mode) {
    unawaited(_flow.setZoomMode(mode));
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

  void _openPopover(EvPlayerPopoverKind kind, {bool syncBar = true}) {
    if (syncBar && _barLogic?.state.overlay != PlayerBarOverlay.popup) {
      _barLogic?.show();
      _barLogic?.openOverlay(PlayerBarOverlay.popup);
    }
    if (kind == EvPlayerPopoverKind.speed) {
      unawaited(_flowLogic?.loadDetail());
    }
    setState(() {
      _activePopover = kind;
      _sheetOpen = false;
      _panelOpen = false;
      _statsOpen = false;
      _infoOverlayOpen = false;
    });
  }

  void _togglePopover(EvPlayerPopoverKind kind) {
    if (_activePopover == kind) {
      _closePopover();
      return;
    }
    _openPopover(kind);
  }

  void _closePopover() {
    if (_activePopover == null) return;
    setState(() => _activePopover = null);
    _popBarOverlayIfMatches(PlayerBarOverlay.popup);
  }

  void _openPanelTab(String tab, {String? lowerTab}) {
    if (_barLogic?.state.overlay != PlayerBarOverlay.sidePanel) {
      _barLogic?.openOverlay(PlayerBarOverlay.sidePanel);
    }
    setState(() {
      _panelOpen = true;
      _panelTab = tab;
      _panelLowerTabOverride = lowerTab;
      _sheetOpen = false;
      _activePopover = null;
      _statsOpen = false;
      _infoOverlayOpen = false;
    });
  }

  void _toggleInfoOverlay() {
    if (_infoOverlayOpen) {
      _closeInfoOverlay();
    } else {
      unawaited(widget.session.pause());
      _barLogic?.show();
      _barLogic?.openOverlay(PlayerBarOverlay.information);
      setState(() {
        _infoOverlayOpen = true;
        _panelOpen = false;
        _sheetOpen = false;
        _activePopover = null;
        _statsOpen = false;
      });
      _ensureSheetDataLoaded();
    }
  }

  void _closeInfoOverlay() {
    if (!_infoOverlayOpen) return;
    setState(() => _infoOverlayOpen = false);
    _popBarOverlayIfMatches(PlayerBarOverlay.information);
    _reclaimPlayerFocus();
  }

  void _reclaimPlayerFocus() {
    if (_focusNode.canRequestFocus) _focusNode.requestFocus();
  }

  void _closePanel() {
    if (_panelOpen) setState(() => _panelOpen = false);
    _popBarOverlayIfMatches(PlayerBarOverlay.sidePanel);
    if (_barLogic == null || _barLogic!.state.focus == PlayerBarFocus.hidden) {
      _reclaimPlayerFocus();
    }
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

  void _openSheet({String? tab, bool syncBar = true}) {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    if (syncBar && _barLogic?.state.overlay != PlayerBarOverlay.drawer) {
      _barLogic?.show();
      _barLogic?.openOverlay(PlayerBarOverlay.drawer);
    }
    setState(() {
      _sheetOpen = true;
      if (tab != null) _sheetTab = _normalizeSheetTab(tab);
      _panelOpen = false;
      _activePopover = null;
      _statsOpen = false;
      _pauseCardVisible = false;
      _infoOverlayOpen = false;
    });
    _ensureSheetDataLoaded();
    if (_sheetTab == 'episodes') {
      _ensureEpisodesLoaded();
    }
  }

  void _closeSheet() {
    if (_sheetOpen) setState(() => _sheetOpen = false);
    _popBarOverlayIfMatches(PlayerBarOverlay.drawer);
    if (_barLogic == null || _barLogic!.state.focus == PlayerBarFocus.hidden) {
      _reclaimPlayerFocus();
    }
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
    if (_personVisit != null || _notebookOpen || _leavingPlayer) return;
    final session = widget.session;
    final snapshot = session.snapshot;
    if (EvPlayer.isClosingSession(session) ||
        snapshot.phase == PlaybackPhase.failed ||
        snapshot.phase == PlaybackPhase.ended) {
      return;
    }
    _pauseTimer?.cancel();
    _pauseTimer = null;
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

  void _openNotebook() {
    if (_notebookOpen || _leavingPlayer) return;
    final logic = _learningLogic;
    if (logic == null || EvPlayer.isClosingSession(widget.session)) return;
    unawaited(logic.openNotebook());
  }

  void _discardNotebook() {
    final logic = _learningLogic;
    if (logic != null && logic.state.notebookOpen) {
      unawaited(logic.closeNotebook(resume: false));
    }
  }

  Future<void> _finishNotebook({VocabEntry? clip}) async {
    final logic = _learningLogic;
    if (logic == null || !logic.state.notebookOpen || _leavingPlayer) return;
    if (clip != null && clip.itemId != widget.session.snapshot.target.itemId) {
      // The owning player route performs the replacement only after the old
      // session has fully closed. Never open a second player concurrently.
      if (EvPlayer.replaceActiveTarget(context, widget.session, logic.targetForEntry(clip))) {
        _leavingPlayer = true;
        unawaited(logic.closeNotebook(resume: false));
        if (mounted) setState(() {});
        return;
      }
      return;
    }
    await logic.closeNotebook(resume: true, clip: clip);
    if (!mounted || _leavingPlayer || !identical(_learningLogic, logic)) return;
    if (!logic.state.notebookOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_leavingPlayer && !_notebookOpen) _reclaimPlayerFocus();
      });
      _pokeControls();
    }
  }

  // The error page covers every layer, so none of them may swallow a Back press.
  bool get _hasBackLayer =>
      !_failed &&
      (_barState.visible ||
      _barState.hasOpenThing ||
      _panelOpen ||
      _sheetOpen ||
      _activePopover != null ||
      _infoOverlayOpen ||
      _statsOpen ||
      _compareActive ||
      (_screenLocked && _boundSizeClass != EvSizeClass.big));

  void _handleClose() {
    final bypassPopScope = _notebookOpen || _personVisit != null || _hasBackLayer;
    _leavingPlayer = true;
    _discardNotebook();
    _discardPersonVisit();
    if (widget.onClose != null) {
      widget.onClose!();
    } else if (bypassPopScope) {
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

  PlayerBarKey? _mapBarKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowLeft) return PlayerBarKey.left;
    if (key == LogicalKeyboardKey.arrowRight) return PlayerBarKey.right;
    if (key == LogicalKeyboardKey.arrowUp) return PlayerBarKey.up;
    if (key == LogicalKeyboardKey.arrowDown) return PlayerBarKey.down;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.gameButtonA) {
      return PlayerBarKey.ok;
    }
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      return PlayerBarKey.space;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack ||
        key == LogicalKeyboardKey.gameButtonB) {
      return PlayerBarKey.back;
    }
    return null;
  }

  void _handleEscapeOrBack() {
    if (_personVisit != null) {
      unawaited(_closePersonOverlay());
      return;
    }
    if (_notebookOpen) {
      unawaited(_finishNotebook());
      return;
    }
    if (_failed) {
      _handleClose();
      return;
    }
    if (_isTextInputFocused()) {
      FocusManager.instance.primaryFocus?.unfocus();
      _reclaimPlayerFocus();
      return;
    }
    final learn = _learningLogic;
    if (learn != null && learn.state.hasLookupOpen) {
      learn.closeLookup(exitWordFocusToo: true);
      _reclaimPlayerFocus();
      return;
    }
    if (learn != null && learn.state.wordFocusActive) {
      learn.exitWordFocus();
      _reclaimPlayerFocus();
      return;
    }
    if (_statsOpen) {
      _closeStats();
      return;
    }
    if (_compareActive) {
      _endCompare();
      return;
    }
    final logic = _barLogic;
    if (logic != null) {
      unawaited(logic.keyDown(PlayerBarKey.back));
      return;
    }
    _handleBarExit();
  }

  /// Browse shortcuts that also work here: the shell leaves the keyboard alone
  /// while the player covers it. The player's own keys win over them.
  bool _onShellShortcut(KeyEvent event) {
    if (event is! KeyDownEvent ||
        EvMenuChannel.instance.isRecordingShortcut ||
        _isTextInputFocused() ||
        _shortcuts.matchPlayerAction(event, learningEnabled: true) != null) {
      return false;
    }
    return switch (_shortcuts.matchBrowseAction(event)) {
      ShortcutAction.togglePickList => _togglePickList(),
      ShortcutAction.markForDeletion => _toggleDelete(),
      _ => false,
    };
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    if (_personVisit != null) {
      if (event.logicalKey != LogicalKeyboardKey.escape) return false;
      if (event is KeyDownEvent) unawaited(_closePersonOverlay());
      return true;
    }
    if (_notebookOpen) {
      if (event.logicalKey != LogicalKeyboardKey.escape) return false;
      if (event is KeyDownEvent) unawaited(_finishNotebook());
      return true;
    }
    if (identical(event, _lastHandledKeyEvent)) return true;
    if (_onShellShortcut(event)) {
      _lastHandledKeyEvent = event;
      return true;
    }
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
    final shortcuts = _shortcuts;
    final peekBinding = shortcuts.bindingFor(ShortcutAction.learningPeek);
    final allowWhenPanelOpen =
        EvKeyMapper.isBackKey(key) ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        (event is KeyUpEvent &&
            (_learnState?.peeking ?? false) &&
            (peekBinding == null ||
                key.keyId == peekBinding.keyId ||
                evIsModifierKey(key))) ||
        shortcuts.matches(ShortcutAction.learningPeek, event) ||
        shortcuts.matches(ShortcutAction.toggleLearningMode, event);
    if ((_panelOpen || _sheetOpen || _activePopover != null || _creditsActive) &&
        !allowWhenPanelOpen) {
      return false;
    }
    final result = _handleKeyEvent(_focusNode, event);
    if (result == KeyEventResult.handled) {
      _lastHandledKeyEvent = event;
      return true;
    }
    return false;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (_personVisit != null) {
      if (EvKeyMapper.isBackKey(event.logicalKey)) {
        if (event is KeyDownEvent) unawaited(_closePersonOverlay());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_notebookOpen) return KeyEventResult.ignored;
    if (identical(event, _lastHandledKeyEvent)) return KeyEventResult.handled;
    final key = event.logicalKey;
    final shortcuts = _shortcuts;
    final learn = _learningLogic;
    final learnState = learn?.state;
    final barKey = _mapBarKey(key);

    if (event is KeyUpEvent) {
      if (barKey == PlayerBarKey.left || barKey == PlayerBarKey.right) {
        final logic = _barLogic;
        if (logic != null && logic.state.previewPosition != null) {
          unawaited(logic.keyUp(barKey!));
          return KeyEventResult.handled;
        }
      }
      final peekBinding = shortcuts.bindingFor(ShortcutAction.learningPeek);
      if (peekBinding != null &&
          (key.keyId == peekBinding.keyId ||
              ((learnState?.peeking ?? false) && evIsModifierKey(key)))) {
        if (learnState?.peeking == true) learn?.setPeeking(false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final isDown = event is KeyDownEvent;
    if (_isTextInputFocused()) {
      if (EvKeyMapper.isBackKey(key, isEditingText: true)) {
        if (isDown) {
          _lastHandledKeyEvent = event;
          _handleEscapeOrBack();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (barKey == PlayerBarKey.back) {
      if (isDown) {
        _lastHandledKeyEvent = event;
        _handleEscapeOrBack();
      }
      return KeyEventResult.handled;
    }
    if (_snap.phase == PlaybackPhase.failed) {
      // A film that will not open must not end the run through the list.
      final delta = shortcuts.matches(ShortcutAction.nextEpisode, event)
          ? 1
          : shortcuts.matches(ShortcutAction.previousEpisode, event)
          ? -1
          : 0;
      if (delta == 0 || !_stepsThroughTitles(delta)) return KeyEventResult.ignored;
      if (isDown) _step(delta);
      return KeyEventResult.handled;
    }

    if (learn != null && learnState != null && learnState.enabled) {
      final isConfirmKey =
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.select;
      final isWordNavActive =
          learnState.wordFocusActive || learnState.hasLookupOpen;

      if (isWordNavActive) {
        if (key == LogicalKeyboardKey.arrowLeft) {
          learn.stepWordFocus(-1);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight) {
          learn.stepWordFocus(1);
          return KeyEventResult.handled;
        }
        if (learnState.hasLookupOpen &&
            (key == LogicalKeyboardKey.arrowUp ||
                key == LogicalKeyboardKey.arrowDown)) {
          if (isDown) {
            learn.switchLookupTab(
              sentence: !learnState.showingSentenceAnalysis,
            );
          }
          return KeyEventResult.handled;
        }
        if (isConfirmKey) {
          if (isDown) learn.confirmWordFocus();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.contextMenu) {
          if (isDown) {
            if (learnState.hasLookupOpen) {
              unawaited(learn.saveCurrentWord());
            } else {
              learn.confirmWordFocus();
            }
          }
          return KeyEventResult.handled;
        }
      } else if (!_panelOpen && !_barState.visible && !_barState.hasOpenThing) {
        if (key == LogicalKeyboardKey.contextMenu) {
          if (isDown) {
            if (learnState.maskMode != LearningMaskMode.bilingual) {
              learn.togglePeeking();
            } else if (learnState.displayCue != null) {
              learn.enterWordFocus();
            }
          }
          return KeyEventResult.handled;
        }
      }
    }

    final hw = HardwareKeyboard.instance;
    final hasModifiers =
        hw.isMetaPressed || hw.isControlPressed || hw.isAltPressed || hw.isShiftPressed;

    if (barKey == PlayerBarKey.ok &&
        !hasModifiers &&
        _skipIntroVisible &&
        !_barState.hasOpenThing &&
        _barState.focus != PlayerBarFocus.buttons) {
      if (isDown) _skipIntro();
      return KeyEventResult.handled;
    }

    if (barKey != null && !hasModifiers && !_screenLocked) {
      final logic = _barLogic;
      if (logic != null) {
        if (barKey == PlayerBarKey.space) {
          if (isDown) {
            _lastHandledKeyEvent = event;
            if (learn != null &&
                learn.state.wordFocusActive &&
                !learn.state.hasLookupOpen) {
              learn.exitWordFocus(resumeIfPaused: false);
            }
            unawaited(logic.keyDown(PlayerBarKey.space));
          }
          return KeyEventResult.handled;
        }
        // When an overlay (popover / drawer / side panel / info card / credits)
        // is open, do NOT consume directional or OK keys — let EvFocusFence own them.
        if (logic.state.hasOpenThing) {
          return KeyEventResult.ignored;
        }
        final isRepeatAllowed =
            barKey == PlayerBarKey.left || barKey == PlayerBarKey.right;
        if (!isDown && !isRepeatAllowed) return KeyEventResult.handled;
        EvFocusModality.maybeControllerOf(context)?.enterKeyboardMode();
        if (isDown &&
            !logic.state.visible &&
            (barKey == PlayerBarKey.left || barKey == PlayerBarKey.right)) {
          setState(() => barKey == PlayerBarKey.left ? _seekLeftNonce++ : _seekRightNonce++);
        }
        unawaited(logic.keyDown(barKey));
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.keyI && !hasModifiers && !_screenLocked) {
      if (isDown) _toggleInfoOverlay();
      return KeyEventResult.handled;
    }

    final action = shortcuts.matchPlayerAction(
      event,
      learningEnabled: _learningEnabled,
    );
    if (action == null) return KeyEventResult.ignored;

    switch (action) {
      case ShortcutAction.toggleScreenLock:
        if (isDown && _boundSizeClass != EvSizeClass.big) {
          _setScreenLocked(!_screenLocked);
        }
        return KeyEventResult.handled;
      case ShortcutAction.toggleLearningMode:
        if (isDown) _toggleLearningMode();
        return KeyEventResult.handled;
      case ShortcutAction.learningPeek:
        if (isDown) learn?.beginPeek();
        return KeyEventResult.handled;
      case ShortcutAction.previousCue:
        if (isDown) {
          if (learn != null) unawaited(learn.jumpPreviousCue());
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.nextCue:
        if (isDown) {
          if (learn != null) unawaited(learn.jumpNextCue());
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningLoopCue:
        if (isDown) {
          learn?.toggleLoopCurrent();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningCycleMask:
        if (isDown) {
          learn?.cycleMaskMode();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningAutoPause:
        if (isDown) {
          learn?.toggleAutoPause();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.learningWordFocus:
        if (isDown) {
          learn?.toggleWordFocus();
          _pokeControls();
        }
        return KeyEventResult.handled;
      case ShortcutAction.playPause:
        if (isDown) {
          if (learn != null &&
              learn.state.wordFocusActive &&
              !learn.state.hasLookupOpen) {
            learn.exitWordFocus(resumeIfPaused: false);
          }
          _togglePlayPause();
        }
        return KeyEventResult.handled;
      case ShortcutAction.seekBackward:
      case ShortcutAction.seekForward:
      case ShortcutAction.volumeUp:
      case ShortcutAction.volumeDown:
        return KeyEventResult.ignored;
      case ShortcutAction.previousEpisode:
        if (isDown) _step(-1);
        return KeyEventResult.handled;
      case ShortcutAction.nextEpisode:
        if (isDown) _step(1);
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
      case ShortcutAction.togglePickList:
      case ShortcutAction.markForDeletion:
        return KeyEventResult.ignored;
    }
  }

  @override
  void dispose() {
    _leavingPlayer = true;
    _personVisit = null;
    if (widget.onChromeLayoutChanged != null &&
        _lastNotifiedChromeLayout != null &&
        _lastNotifiedChromeLayout != const EvPlayerChromeLayout()) {
      Future<void>.sync(() => widget.onChromeLayoutChanged!(const EvPlayerChromeLayout())).ignore();
    }
    _titles?.removeListener(_onTitlesChanged);
    _deletionMarks?.removeListener(_onDeletionMarks);
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    EvPlayer.unregisterActivePlayer(_menuDelegate);
    _learningLogic?.removeListener(_onLearningChanged);
    _learningLogic?.dispose();
    _pauseTimer?.cancel(); _toastTimer?.cancel(); _auroraFlashTimer?.cancel(); _lockPromptTimer?.cancel();
    unawaited(_barSub?.cancel());
    unawaited(_barLogic?.dispose());
    unawaited(_sessionSub?.cancel());
    _tracksLogic?.removeListener(_onTracksChanged);
    _tracksLogic?.dispose();
    _flowLogic?.removeListener(_onFlowChanged);
    _flowLogic?.dispose();
    _firstFrame.dispose(); _openCtrl.dispose(); _focusNode.dispose(); _scrubFocusNode.dispose();
    for (final n in _buttonFocusNodes.values) {
      n.dispose();
    }
    _snapNotifier.dispose();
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
    _popBarOverlayIfMatches(PlayerBarOverlay.nextEpisode);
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
    final openingDone = _isOpeningDone, isLocked = _screenLocked && !scale.isBig;
    final showControls =
        _barState.visible &&
        openingDone &&
        !creditsActive &&
        !isLocked &&
        !(scale.isBig && _panelOpen);
    final effectivePreview = _barState.previewPosition ?? widget.initialPreviewPosition;
    final downloadSpeedDisplay =
        _resolvePreferences(EvScope.maybeOf(context)?.services)().downloadSpeedDisplay;
    final hasSpeedPill =
        openingDone && !creditsActive && !isLocked &&
        downloadSpeedDisplay == DownloadSpeedDisplayMode.withControls;
    final showBufferingZone = openingDone && !creditsActive;
    final statsPopoverOpen = _statsOpen && openingDone && !creditsActive && !isLocked;
    final origSize = _snap.anime4k.originalSize;
    final videoAspectRatio = (origSize != null && origSize.width > 0 && origSize.height > 0)
        ? origSize.width / origSize.height
        : 16 / 9;

    final sheetActive = _sheetActive, popoverActive = _popoverActive;
    final reservePauseInfo = _showPauseInfo && !(scale.isBig && (statsPopoverOpen || _panelOpen));
    final popover = popoverActive && showControls ? _activePopover : null;
    final anchor = _anchorRectForPopover(popover);
    final tvSurface = scale.isBig && widget.transparentVideoSurface;
    // Flutter's surface and Android's subtitle views are composed independently.
    // Put both paused overlays in the same column so even a stale frame is safe.
    final pausedSubtitleMenu = tvSurface && !_learningEnabled &&
        _snap.phase == PlaybackPhase.paused && popover == EvPlayerPopoverKind.subs;
    final pauseRight = EvPauseOverlay.cardLeft(scale) + EvPauseOverlay.cardWidth(scale);
    final reservesSubtitleSpace = tvSurface &&
        (popover == EvPlayerPopoverKind.subs || popover == EvPlayerPopoverKind.speed);
    final lockLayerActive = isLocked && openingDone && !creditsActive && !failed;
    final lockPromptVisible = lockLayerActive && (_lockPromptShown || _lockPromptHovered);
    final drawerSubtitleBottom = sheetActive
        ? EvPlayerBottomSheet.subtitleBottomOffset(
            scale,
            _sheetTab,
            scale.size.height,
            hasMultiSeason: (_flowState?.seasons.length ?? 0) > 1,
          )
        : (lockPromptVisible ? _EvLockPrompt.subtitleBottomOffset(scale) : null);
    var overlayInsets = EdgeInsets.zero;
    if (widget.onChromeLayoutChanged != null || tvSurface) {
      final panelVisible = _panelOpen && !creditsActive && !isLocked;
      final creditsCardVisible = creditsActive && !failed;
      var owner = _TvInsetOwner.other;
      if (scale.isBig) {
        final gap = scale.rem(0.5);
        if (reservePauseInfo || pausedSubtitleMenu) {
          if (pausedSubtitleMenu) {
            owner = _TvInsetOwner.subtitlePopup;
          } else if (tvSurface && !_learningEnabled && _pauseCardVisible) {
            owner = _TvInsetOwner.pauseCard;
          }
          overlayInsets = EdgeInsets.only(left: pauseRight + gap);
        } else if (statsPopoverOpen) {
          overlayInsets = EdgeInsets.only(
            right: EvPlaybackStatsPopover.cardWidth(scale) + scale.gutter + gap,
          );
        } else if (reservesSubtitleSpace) {
          if (!_learningEnabled && popover == EvPlayerPopoverKind.subs) owner = _TvInsetOwner.subtitlePopup;
          final (left, width) = EvPlayerQuickPopover.horizontalBounds(scale, popover!, anchor);
          final right = scale.size.width - left - width;
          overlayInsets = left >= right
              ? EdgeInsets.only(right: scale.size.width - left + gap)
              : EdgeInsets.only(left: left + width + gap);
        }
      }
      _notifyChromeLayoutIfChanged(
        EvPlayerChromeLayout(
          overlayInsets: overlayInsets,
          controlsVisible: showControls,
          controlsHeight: showControls ? scale.rem(10.5) : 0,
          sidePanelOpen: panelVisible,
          sidePanelWidth: panelVisible ? scale.rem(scale.isBig ? 23.0 : 29.0) : 0,
          creditsVisible: creditsCardVisible,
          creditsRightWidth: creditsCardVisible
              ? EvCreditsOverlay.subtitleRightOffset(scale)
              : 0,
          drawerBottomHeight: drawerSubtitleBottom ?? 0,
          viewHeight: scale.size.height,
        ),
        owner,
      );
    }
    final showPauseInfo = reservePauseInfo && !_handoffPending;
    final pauseInfoManual = _infoOverlayOpen && !(_pauseCardVisible && !_learningEnabled);

    final videoFrame = EvCreditsVideoFrame(
      key: _videoFrameKey,
      creditsActive: creditsActive && !failed,
      panelOpen: _panelOpen,
      sheetOpen: sheetActive,
      transparent: widget.transparentVideoSurface,
      videoAspectRatio: videoAspectRatio,
      onTapMiniVideo: _dismissCredits,
      child: Stack(fit: StackFit.expand, children: [
        Positioned.fill(child: EvVideoAspectFrame(
          ratio: _snap.zoomMode.frameRatio,
          child: widget.session.videoSurface(key: ValueKey('ev_video_${_snap.generation}')),
        )),
        Positioned.fill(child: EvPlayerOpeningOverlay(
          snapshot: _snap, art: _art, version: _selectedVersion(), specBadges: widget.initialSpecBadges,
          uiFirstFrameLatency: _firstFrame.uiFirstFrameLatency,
          done: openingDone, holdVisible: widget.holdOpening || failed,
          retryAttempt: _retryAttempt, retryNonce: _retryNonce,
          retryCountdownSeconds: widget.retryCountdownSeconds, autoTickRetry: widget.autoTickRetry,
          onBack: _handleClose, onRetry: _retryPlayback,
        )),
      ]),
    );

    // Nothing on screen is waiting for a click, so the pointer goes with the
    // controls. Any movement brings both back.
    final hideCursor =
        openingDone &&
        !showControls &&
        !creditsActive &&
        !_panelOpen &&
        !_statsOpen &&
        !_compareActive &&
        !sheetActive &&
        !popoverActive &&
        !_barState.hasOpenThing &&
        !lockPromptVisible &&
        _personVisit == null &&
        !_notebookOpen;

    final player = Focus(
      focusNode: _focusNode, autofocus: true, onKeyEvent: _handleKeyEvent,
      child: Listener(
        behavior: HitTestBehavior.translucent, onPointerHover: (_) => _handlePointerActivity(), onPointerMove: (_) => _handlePointerActivity(), onPointerDown: (_) => _handlePointerActivity(),
        child: ColoredBox(
          key: const Key('ev_player_page'),
          color: widget.transparentVideoSurface ? const Color(0x00000000) : const Color(0xFF000000),
          child: Stack(key: _playerStackKey, fit: StackFit.expand, children: [
            Positioned.fill(
              child: widget.transparentVideoSurface
                  ? videoFrame
                  : AnimatedBuilder(
                      animation: _openCtrl,
                      builder: (_, child) => EvPlayerOpeningClip(origin: widget.origin, expandProgress: EvCurves.out.transform(_openCtrl.value), cornerRadius: scale.rem(1.25), child: child!),
                      child: videoFrame,
                    ),
            ),
            // Under the subtitles, which move up over the shaded part.
            if (lockLayerActive) _EvLockScrim(visible: lockPromptVisible),
            if (!failed && !(_learningEnabled && (_learnState?.hasCues ?? false)))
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
              child: ValueListenableBuilder<PlaybackSnapshot>(
                valueListenable: _snapNotifier,
                builder: (_, liveSnap, _) => _buildPlayerControls(
                  (showControls || effectivePreview != null) ? liveSnap : _snap,
                  showControls: showControls,
                  isLocked: isLocked,
                  sheetOpen: sheetActive,
                  infoOpen: showPauseInfo,
                  previewPosition: effectivePreview,
                ),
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
                          art: _art,
                          detail: st.detail,
                          isManualInfo: pauseInfoManual,
                          includeScrim: false,
                          clock: widget.clock,
                          onResume: _togglePlayPause,
                          onDismiss: _closeInfoOverlay,
                        );
                      },
                    )
                  : EvPauseOverlay(
                      visible: false,
                      snapshot: _snap,
                      art: _art,
                      detail: _flowState?.detail,
                      isManualInfo: pauseInfoManual,
                      includeScrim: false,
                      clock: widget.clock,
                      onResume: _togglePlayPause,
                      onDismiss: _closeInfoOverlay,
                    ),
            ),
            if (!failed && _learningLogic != null)
              EvLearningSubtitleOverlay(
                controller: _learningLogic!,
                controlsVisible: showControls,
                panelOpen: _panelOpen,
                overlayInsets: tvSurface ? overlayInsets : EdgeInsets.zero,
                bottomOffset: drawerSubtitleBottom,
                scrubHovering: _scrubActive,
                creditsActive: creditsActive,
                hidden: (showPauseInfo && !tvSurface) || _personVisit != null || _notebookOpen,
                onOpenSubtitlesTab: isLocked ? null : () => _togglePanelTab('subs'),
                onStartAiSubtitles: !isLocked && (_tracksLogic?.state.hasSubtitlePanel ?? false) ? _triggerAiSubtitleFromMenu : null,
                onOpenLearningPanel: isLocked
                    ? null
                    : () => _openPanelTab('learn'),
              ),
            if (lockLayerActive)
              _EvLockPrompt(
                visible: lockPromptVisible,
                shortcuts: _shortcuts,
                onHoverZoneChanged: _setLockPromptHovered,
                onUnlock: () => _setScreenLocked(false),
              ),
            if (hasSpeedPill)
              Positioned.fill(
                child: ValueListenableBuilder<PlaybackSnapshot>(
                  valueListenable: _snapNotifier,
                  builder: (_, liveSnap, _) => EvSustainedBuffering(
                    buffering: liveSnap.phase == PlaybackPhase.buffering,
                    builder: (_, stalled) => EvDownloadSpeedPill(
                    visible: showControls && !stalled,
                    bytesPerSec: liveSnap.downloadSpeedBytesPerSec,
                    phase: liveSnap.phase,
                    panelOpen: _panelOpen,
                    onTap: _toggleStats,
                  )),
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
            if (_compareActive && !creditsActive || !scale.isBig)
              Positioned.fill(child: EvAnime4kCompareOverlay(
                active: _compareActive && !creditsActive, anime4k: _snap.anime4k, split: _compareSplit,
                sweepNonce: _compareSweepNonce, persistent: _comparePersistent,
                onManualDrag: () => setState(() => _comparePersistent = true),
                onSplitChanged: (s) { if (!_compareActive) return; _compareSplit = s; unawaited(widget.session.setAnime4kComparison(s)); },
                onEnd: _endCompare,
              )),
            Positioned.fill(child: EvSeekFeedbackOverlay(leftNonce: _seekLeftNonce, rightNonce: _seekRightNonce)),
            if (statsPopoverOpen)
              ValueListenableBuilder<PlaybackSnapshot>(
                valueListenable: _snapNotifier,
                builder: (_, liveSnap, _) => EvPlaybackStatsPopover(
                  open: true,
                  snapshot: liveSnap,
                  panelOpen: _panelOpen,
                  onClose: _closeStats,
                ),
              )
            else if (!scale.isBig)
              EvPlaybackStatsPopover(
                open: false,
                snapshot: _snap,
                panelOpen: _panelOpen,
                onClose: _closeStats,
              ),
            ListenableBuilder(
              listenable: _flow,
              builder: (_, _) => _buildBottomSheet(
                sheetActive ? _flow.state.playback : _snap,
                open: sheetActive,
              ),
            ),
            EvPlayerQuickPopover(
              kind: _handoffPending ? null : popover,
              snapshot: _snap,
              subtitleSnapshot: _activeSubSnap,
              hasSubtitlePanel: _tracksLogic?.state.hasSubtitlePanel ?? false,
              vocabCount: _learnState?.vocab.length ?? 0,
              statsOpen: _statsOpen,
              reservesSubtitleSpace: reservesSubtitleSpace,
              anchorRect: anchor,
              rightLimit: pausedSubtitleMenu ? pauseRight : null,
              returnFocusNode: _returnFocusForPopover(_activePopover),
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
              onSetZoomMode: (mode) {
                _setZoomMode(mode);
                _closePopover();
              },
              onOpenVideoPanel: () => _openPanelTab('video'),
              onToggleStats: _toggleStats,
              versions: _switchableVersions,
              activeVersionId:
                  _flowLogic?.activeVersionId() ??
                  _snap.mediaSourceId ??
                  _snap.target.mediaSourceId,
              onSelectVersion: (v) => unawaited(_selectVersion(v)),
              onOpenVocab: () {
                _closePopover();
                _openNotebook();
              },
              onOpenLearningSettings: () => _openPanelTab('learn'),
              onExitLearning: () {
                _closePopover();
                _learningLogic?.setEnabled(false);
                _reclaimPlayerFocus();
                _pokeControls();
              },
              onClose: _closePopover,
            ),
            ValueListenableBuilder<PlaybackSnapshot>(
              valueListenable: _snapNotifier,
              builder: (_, liveSnap, _) => _buildPlayerPanel(
                (_panelOpen && !creditsActive && !isLocked && _panelTab == 'subs')
                    ? liveSnap
                    : _snap,
                creditsActive: creditsActive,
                isLocked: isLocked,
              ),
            ),
            Positioned(
              top: scale.rem(1.0),
              right: scale.rem(1.0),
              bottom: scale.rem(1.0),
              width: scale.rem(scale.isBig ? 23.0 : 29.0),
              child: EvPickListPresence(
                child: _pickListOpen && _titles?.wall != null
                    ? EvPickList(
                        key: _pickListKey,
                        source: _titles!.wall!,
                        initialIndex: _titles!.place,
                        playingId: _snap.item?.id,
                        onPlay: _playFromList,
                        onOpen: (_) => _showToast('合集不能直接播放', icon: EvIcons.info),
                        onClose: _closePanel,
                      )
                    : null,
              ),
            ),
            if (creditsActive && !failed || !scale.isBig)
              Positioned.fill(child: EvCreditsOverlay(
                visible: creditsActive && !failed,
                snapshot: _snap,
                autoTick: widget.autoTickCredits,
                returnFocusNode: _focusNode,
                onPlayNext: () => unawaited(_flow.playNext(creditsRun: _flow.state.creditsRun)),
                onStay: _dismissCredits,
              )),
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
                        builder: (_, liveSnap, _) => EvSustainedBuffering(
                          buffering: liveSnap.phase == PlaybackPhase.buffering,
                          builder: (_, stalled) => EvBufferingPill(
                            visible: stalled,
                            displayMode: downloadSpeedDisplay,
                            bytesPerSec: liveSnap.downloadSpeedBytesPerSec,
                            panelOpen: _panelOpen,
                          ),
                        ),
                      )
                    : EvBufferingPill(
                        visible: false,
                        displayMode: downloadSpeedDisplay,
                        bytesPerSec: _snap.downloadSpeedBytesPerSec,
                        panelOpen: _panelOpen,
                      ),
              ),
            Positioned.fill(
              child: ValueListenableBuilder<EvPlayerNotice?>(
                valueListenable: EvPlayer.persistentNoticeListenable,
                builder: (_, persistent, _) {
                  final showPersistent = persistent != null;
                  return EvPlayerToast(
                    visible:
                        (showPersistent || _toastVisible) &&
                        !_barState.hasOpenThing &&
                        !creditsActive,
                    message: showPersistent ? persistent.message : _toastMessage,
                    icon: showPersistent ? persistent.icon : _toastIcon,
                    iconColor: showPersistent ? persistent.iconColor : null,
                  );
                },
              ),
            ),
            // On top so it wins over the click cursors below, and lets every
            // pointer event through.
            Positioned.fill(
              child: MouseRegion(
                key: const Key('ev_player_cursor'),
                opaque: false,
                hitTestBehavior: HitTestBehavior.translucent,
                cursor: hideCursor ? SystemMouseCursors.none : MouseCursor.defer,
              ),
            ),
          ]),
        ),
      ),
    );
    final notebookOpen = _notebookOpen;
    final personOpen = _personVisit != null;
    final hasBackLayer = _hasBackLayer;
    return PopScope<PlayTarget>(
      canPop: _leavingPlayer || (!notebookOpen && !personOpen && !hasBackLayer),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _leavingPlayer = true;
          _discardNotebook();
          _personVisit = null;
        } else if (personOpen) {
          unawaited(_closePersonOverlay());
        } else if (notebookOpen) {
          unawaited(_finishNotebook());
        } else if (hasBackLayer) {
          _handleEscapeOrBack();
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
            learning: _boundLearning,
            preferences: () => _resolvedPreferences(),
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
      art: _art,
      seasons: st?.seasons ?? const [],
      selectedSeasonIndex: st?.seasonIndex ?? 0,
      episodes: st?.episodes ?? const [],
      loadingEpisodes: st?.loadingEpisodes ?? false,
      people: st?.people ?? const [],
      loadingPeople: st?.loadingPeople ?? false,
      returnFocusNode: _returnFocusForSheet(_sheetTab),
      onSelectTab: _selectSheetTab,
      onClose: _closeSheet,
      onDismiss: _handleEscapeOrBack,
      onSelectSeason: _selectSheetSeason,
      onSelectEpisode: (ep) => unawaited(_selectSheetEpisode(ep)),
      onSeekChapter: _seekToChapter,
      onSelectPerson: _openPersonOverlay,
    );
  }

  Future<void> _activateBarButtonFromUi(int index) async {
    final logic = _barLogic;
    if (logic == null) return;
    final button = logic.buttons.elementAtOrNull(index);
    if (button == null) return;

    // Clicking the currently-open button toggles it closed.
    final isSamePopup =
        (button.id == PlayerBarButtonId.subtitles &&
            _activePopover == EvPlayerPopoverKind.subs) ||
        (button.id == PlayerBarButtonId.audio &&
            _activePopover == EvPlayerPopoverKind.audio) ||
        (button.id == PlayerBarButtonId.speed &&
            _activePopover == EvPlayerPopoverKind.speed) ||
        (button.id == PlayerBarButtonId.learning &&
            _activePopover == EvPlayerPopoverKind.learn);
    final isSameDrawer =
        _sheetOpen &&
        ((button.id == PlayerBarButtonId.episodes && _sheetTab == 'episodes') ||
            (button.id == PlayerBarButtonId.chapters &&
                _sheetTab == 'chapters') ||
            (button.id == PlayerBarButtonId.people && _sheetTab == 'cast'));
    final isSamePanel = button.id == PlayerBarButtonId.titles && _pickListOpen;
    final isSameInfo =
        button.id == PlayerBarButtonId.information && _infoOverlayOpen;

    if (isSamePopup || isSameDrawer || isSamePanel || isSameInfo) {
      if (logic.state.hasOpenThing) {
        await logic.closeOverlay();
      } else if (isSamePopup) {
        _closePopover();
      } else if (isSameDrawer) {
        _closeSheet();
      } else if (isSameInfo) {
        _closeInfoOverlay();
      }
      return;
    }

    if (_statsOpen) _closeStats();
    // Close any other open overlay so PlayerBarLogic.activateButton can proceed.
    while (logic.state.hasOpenThing) {
      await logic.closeOverlay();
    }
    await logic.activateButton(index);
  }

  Widget _buildPlayerControls(
    PlaybackSnapshot snap, {
    required bool showControls,
    required bool isLocked,
    required bool sheetOpen,
    required bool infoOpen,
    required Duration? previewPosition,
  }) =>
      EvPlayerControls(
        snapshot: snap,
        art: _art,
        aiRun: _activeSubSnap?.ai,
        flashAuroraTip: _flashAuroraTip,
        visible: showControls,
        panelOpen: _panelOpen,
        sheetOpen: sheetOpen,
        activePanelTab: _panelTab,
        activeSheetTab: _sheetTab,
        activePopover: _activePopover,
        hasPeople: _hasPeople,
        isAnime: _isAnime,
        pauseCardVisible: _pauseCardVisible && !_learningEnabled,
        infoOpen: infoOpen,
        screenLocked: isLocked,
        barButtons: _barButtons,
        barFocus: _barState.focus,
        focusedButtonIndex: _barState.buttonIndex,
        moreExpanded: _barState.moreExpanded || widget.initialMoreExpanded,
        previewPosition: previewPosition,
        scrubFocusNode: _scrubFocusNode,
        buttonFocusNodes: _buttonFocusNodes,
        buttonKeys: _buttonKeys,
        onActivateButton: (index) => unawaited(_activateBarButtonFromUi(index)),
        onToggleLock: () => _setScreenLocked(!_screenLocked),
        onToggleInfo: _toggleInfoOverlay,
        onToggleSheetTab: _toggleSheetTab,
        onTogglePopover: _togglePopover,
        learningController: _learningLogic,
        shortcuts: _shortcuts,
        onToggleLearning: _toggleLearningMode,
        vocabCount: _learnState?.vocab.length ?? 0,
        onOpenVocab: _openNotebook,
        forcedScrubHoverFraction: widget.initialScrubHoverFraction,
        clock: widget.clock,
        onBack: _handleClose,
        onTogglePlay: _togglePlayPause,
        onSeek: (p) {
          unawaited(widget.session.seek(p));
          _pokeControls();
        },
        onSetVolume: (v) {
          unawaited(widget.session.setVolume(v));
          _pokeControls();
        },
        onToggleMute: () {
          unawaited(widget.session.setMuted(!snap.muted));
          _pokeControls();
        },
        onSetPlaybackSpeed: _setPlaybackSpeed,
        onPlayNext: () => _step(1),
        onOpenPanelTab: _togglePanelTab,
        deleteMarked: _deleteMarked,
        onToggleDelete: _toggleDelete,
        onToggleAnime4k: () {
          unawaited(widget.session.setAnime4k(!snap.anime4k.requested));
          _pokeControls();
        },
        onTogglePip: () {
          unawaited(_togglePictureInPicture());
          _pokeControls();
        },
        onToggleFullscreen: () {
          unawaited(widget.session.setFullscreen(!snap.fullscreen));
          _pokeControls();
        },
        onThumbnailAt: widget.session.thumbnailAt,
        onScrubHoverChanged: (h) => setState(() => _scrubHovering = h),
        onScrubbingChanged: (s) {
          setState(() => _scrubbing = s);
          if (!s) _pokeControls();
        },
        onBottomBarHoverChanged: (h) {
          if (h) _pokeControls();
        },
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

  Future<void> _togglePictureInPicture() async {
    try {
      await widget.session.setPictureInPicture(!_snap.pictureInPicture);
    } catch (_) {
      if (mounted) _showToast('当前环境不支持画中画', icon: EvIcons.info);
    }
  }

  Widget _buildPlayerPanel(PlaybackSnapshot snap, {required bool creditsActive, required bool isLocked}) =>
      EvPlayerPanel(
        open: _panelOpen && _panelTab != 'titles' && !creditsActive && !isLocked,
        activeTab: _panelTab == 'titles' ? 'subs' : _panelTab, snapshot: snap, subtitleSnapshot: _activeSubSnap,
        subtitlePanel: _tracksLogic?.panel, subtitles: _boundSubtitles, initialLowerTab: _panelLowerTabOverride ?? widget.initialLowerTab,
        learningController: _learningLogic,
        shortcuts: _shortcuts,
        returnFocusNode: _returnFocusForPanel(_panelTab),
        onOpenVocab: _openNotebook,
        onStartAiSubtitles: (_tracksLogic?.state.hasSubtitlePanel ?? false) ? _triggerAiSubtitleFromMenu : null,
        onOpenSubtitlesPanel: () => _openPanelTab('subs'), onClose: _closePanel,
        onDismiss: _handleEscapeOrBack,
        onSelectSubtitle: (id) => unawaited(_selectTrack(id)),
        onSelectSecondarySubtitle: (id) => unawaited(_selectTrack(id, secondary: true)), onSelectAudio: (id) => unawaited(_selectTrack(id, audio: true)),
        onSeek: (p) => unawaited(widget.session.seek(p)), onToggleAnime4k: () => unawaited(widget.session.setAnime4k(!snap.anime4k.requested)),
        onStartCompare: () => _startCompare(persistent: true),
        onSetPlaybackSpeed: _setPlaybackSpeed,
        onSetZoomMode: _setZoomMode,
        onToast: _showToast,
      );
}

/// Shades the bottom of the picture behind [_EvLockPrompt]. A layer of its own,
/// so the subtitles stay above it.
class _EvLockScrim extends StatelessWidget {
  const _EvLockScrim({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: EvScale.of(context).rem(28.75),
    child: IgnorePointer(
      child: AnimatedOpacity(
        key: const Key('ev_lock_scrim_opacity'),
        opacity: visible ? 1.0 : 0.0,
        duration: Duration(milliseconds: visible ? 240 : 400),
        curve: Curves.ease,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x0006070A),
                Color(0x2E06070A),
                Color(0x9E06070A),
                Color(0xD606070A),
                Color(0xEB06070A),
              ],
              stops: [0, 0.16, 0.42, 0.7, 1],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The one prompt of a locked picture: a big lock, what happened, and the button
/// that undoes it, across the bottom. Appears on lock, on pointer movement, or
/// while the button is hovered, and hides completely (opacity 0.0) while idle.
class _EvLockPrompt extends StatefulWidget {
  const _EvLockPrompt({
    required this.visible,
    required this.shortcuts,
    required this.onHoverZoneChanged,
    required this.onUnlock,
  });

  final bool visible;
  final ShortcutBindings shortcuts;
  final ValueChanged<bool> onHoverZoneChanged;
  final VoidCallback onUnlock;

  /// Where the subtitles sit while the prompt shows: just above the lock.
  static double subtitleBottomOffset(EvScale s) => s.rem(17.5);

  @override
  State<_EvLockPrompt> createState() => _EvLockPromptState();
}

class _EvLockPromptState extends State<_EvLockPrompt> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final key = widget.shortcuts.shortLabelFor(ShortcutAction.toggleScreenLock);

    final button = MouseRegion(
      key: const Key('ev_lock_unlock_zone'),
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHoverZoneChanged(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onHoverZoneChanged(false);
      },
      child: Semantics(
        button: true,
        label: '解锁画面',
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('ev_lock_unlock'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onUnlock,
          child: AnimatedScale(
            scale: _hovered ? 1.04 : 1.0,
            duration: const Duration(milliseconds: 300),
            curve: EvCurves.spring,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: s.rem(3.75),
              padding: EdgeInsets.symmetric(horizontal: s.rem(2.125)),
              decoration: BoxDecoration(
                color: _hovered ? pal.playBtnHoverBg : pal.playBtnBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: s.rem(0.75),
                children: [
                  Text(
                    '解锁',
                    style: t.bodyStyle(s.font(1.3125), fontWeight: FontWeight.w600, color: pal.playBtnFg),
                  ),
                  if (key != null)
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: s.rem(0.5), vertical: s.rem(0.0625)),
                      decoration: BoxDecoration(
                        border: Border.all(color: pal.playBtnFg.withValues(alpha: 0.3), width: 1.5),
                        borderRadius: BorderRadius.circular(s.rem(0.4375)),
                      ),
                      child: Text(
                        key,
                        style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: pal.playBtnFg),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned(
      key: const Key('ev_lock_layer'),
      left: 0,
      right: 0,
      bottom: s.rem(3.5),
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: AnimatedOpacity(
          key: const Key('ev_lock_unlock_opacity'),
          opacity: widget.visible ? 1.0 : 0.0,
          duration: Duration(milliseconds: widget.visible ? 240 : 400),
          curve: Curves.ease,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Opens under the pointer to show what the button does.
              EvIcon(
                _hovered ? EvIcons.screenUnlock : EvIcons.screenLock,
                size: s.rem(4.25),
                color: pal.ink,
                forcePaper: false,
              ),
              SizedBox(height: s.rem(0.5)),
              Text(
                '画面已锁定',
                style: t.bodyStyle(s.font(2.125), fontWeight: FontWeight.w600, color: pal.ink, height: 1.3),
              ),
              SizedBox(height: s.rem(1.5)),
              button,
            ],
          ),
        ),
      ),
    );
  }
}
