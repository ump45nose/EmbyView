import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_controls.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_top_bar.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_credits_overlay.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_lock_capsule.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_pause_overlay.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_feedback.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_opening.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_subtitle_layer.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_skip_intro_overlay.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_gamepad_overlays.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// Full-screen TV player host with fixed 16-layer stack, slot registry,
/// surface-based key dispatch, theme following, and QA countdown gating.
class EvTvPlayerPage extends StatefulWidget {
  const EvTvPlayerPage({
    super.key,
    required this.session,
    this.services,
    this.art,
    this.controller,
    this.nav,
    this.menuBuilder,
    this.drawerBuilder,
    this.learningControlsBuilder,
    this.learningSubtitleBuilder,
    this.learningOverlayBuilder,
    this.learningMenuContentBuilder,
    this.initialControlsVisible = true,
    this.initialLearningMode = false,
    this.skipOpeningOverlay = false,
    this.controlsAutoHideDelay = const Duration(seconds: 5),
    this.pauseCardDelay = const Duration(milliseconds: 1500),
    this.creditsCountdownDuration = const Duration(seconds: 5),
    this.autoTickCredits = true,
    this.autoTickRetry = true,
    this.retryCountdownSeconds = 30,
    this.clock = DateTime.now,
    this.onClose,
  });

  final PlaybackSession session;
  final EmbyViewServices? services;
  final CardArtwork? art;
  final EvTvPlayerController? controller;
  final EvTvNavController? nav;
  final EvTvPlayerMenuBuilder? menuBuilder;
  final EvTvPlayerDrawerBuilder? drawerBuilder;
  final EvTvPlayerLearningControlsBuilder? learningControlsBuilder;
  final EvTvPlayerLearningSubtitleBuilder? learningSubtitleBuilder;
  final EvTvPlayerLearningOverlayBuilder? learningOverlayBuilder;
  final EvTvPlayerLearningMenuContentBuilder? learningMenuContentBuilder;
  final bool initialControlsVisible, initialLearningMode, skipOpeningOverlay, autoTickCredits, autoTickRetry;
  final Duration controlsAutoHideDelay, pauseCardDelay, creditsCountdownDuration;
  final int retryCountdownSeconds;
  final DateTime Function() clock;
  final VoidCallback? onClose;

  @override
  State<EvTvPlayerPage> createState() => EvTvPlayerPageState();
}

class EvTvPlayerPageState extends State<EvTvPlayerPage> {
  static const Duration _kDefaultScreensaverDelay = Duration(minutes: 5);

  final GlobalKey<EvTvPlayerControlsState> _controlsKey = GlobalKey();
  final GlobalKey<EvTvPlayerOpeningOverlayState> _openingKey = GlobalKey();
  final FocusScopeNode _pageScope = FocusScopeNode(debugLabel: 'ev_tv_player_scope');
  final FocusNode _rootFocus = FocusNode(debugLabel: 'ev_tv_player_root');
  final EvTvSaverFeed _saverFeed = EvTvSaverFeed();

  late EvTvPlayerController _ctrl;
  late EvPlayerMenuDelegate _menuDelegate;
  bool _ownsController = false, _initialized = false, _wasOpeningVisible = false, _exiting = false;
  bool _screensaverActive = false, _screensaverEnabled = false, _saverFeedLoaded = false;
  bool _lastGamepadConnected = false, _gamepadDisconnectToastVisible = false;
  Duration _screensaverDelay = _kDefaultScreensaverDelay;
  EmbyViewPreferences? _preferences;
  EmbyViewData? _data;
  EmbyViewHost? _host;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<EmbyViewHostSnapshot>? _hostSub;
  Timer? _screensaverTimer;
  FocusNode? _preScreensaverFocus;
  LogicalKeyboardKey? _swallowWakeKeyUp;
  KeyEvent? _lastHandledKey;
  DateTime? _lastBackKeyDownAt;
  Object? _fallbackMenuToken;

  EvTvPlayerController get controller => _ctrl;
  bool get isScreensaverActive => _screensaverActive;

  static Duration _effectiveScreensaverDelay(Duration raw) =>
      raw > Duration.zero ? raw : _kDefaultScreensaverDelay;

  bool get _canRunPauseScreensaver {
    if (!mounted || _exiting || !_initialized || !_screensaverEnabled) return false;
    return _ctrl.snapshot.value.phase == PlaybackPhase.paused &&
        !_ctrl.isOpeningOverlayActive &&
        !_ctrl.isFailedPhase;
  }

  bool get _qaGamepadDisconnectPinned {
    final run = EvTvQa.current.value;
    return run != null &&
        !run.ended &&
        run.spec.visualOnly &&
        run.launch.caseId == 'e3-pad-disconnected';
  }

  void _onQaRunChanged() {
    if (mounted) setState(() {});
  }

  void _bindServices(EmbyViewServices? next) {
    final nextPrefs = next?.preferences;
    final nextData = next?.data;
    final nextHost = next?.host;
    if (!identical(_data, nextData)) {
      _data = nextData;
      _saverFeedLoaded = false;
      _saverFeed.clear();
    }
    if (!identical(_host, nextHost)) {
      unawaited(_hostSub?.cancel());
      _hostSub = null;
      _host = nextHost;
      _lastGamepadConnected = nextHost?.gamepadConnected ?? false;
      if (nextHost == null) {
        _gamepadDisconnectToastVisible = false;
      } else {
        _hostSub = nextHost.changes.listen(_onHostChanged);
      }
    }
    if (identical(_preferences, nextPrefs)) return;
    unawaited(_prefsSub?.cancel());
    _prefsSub = null;
    _preferences = nextPrefs;
    if (nextPrefs != null) {
      final current = nextPrefs.current;
      _screensaverEnabled = current.screensaverEnabled;
      _screensaverDelay = _effectiveScreensaverDelay(current.screensaverDelay);
      _prefsSub = nextPrefs.changes.listen(_onPreferencesChanged);
    } else {
      _screensaverEnabled = false;
      _screensaverDelay = _kDefaultScreensaverDelay;
    }
    if (_initialized) _syncScreensaverState(forceReschedule: true);
  }

  void _onHostChanged(EmbyViewHostSnapshot next) {
    final wasConnected = _lastGamepadConnected;
    _lastGamepadConnected = next.gamepadConnected;
    if (!mounted || _exiting) return;
    if (next.gamepadPrimary && wasConnected && !next.gamepadConnected) {
      final phase = _ctrl.snapshot.value.phase;
      if (phase == PlaybackPhase.playing || phase == PlaybackPhase.buffering) {
        unawaited(widget.session.pause());
      }
      if (!_gamepadDisconnectToastVisible) {
        setState(() => _gamepadDisconnectToastVisible = true);
      }
    } else if (next.gamepadConnected && _gamepadDisconnectToastVisible) {
      setState(() => _gamepadDisconnectToastVisible = false);
    }
  }

  void _onPreferencesChanged(LocalPreferences next) {
    if (!mounted || _exiting) return;
    final nextEnabled = next.screensaverEnabled;
    final nextDelay = _effectiveScreensaverDelay(next.screensaverDelay);
    if (nextEnabled == _screensaverEnabled && nextDelay == _screensaverDelay) return;
    _screensaverEnabled = nextEnabled;
    _screensaverDelay = nextDelay;
    _syncScreensaverState(forceReschedule: true);
  }

  void _onPlaybackStateChanged() {
    if (!mounted || _exiting) return;
    _syncScreensaverState();
  }

  void _syncScreensaverState({bool forceReschedule = false}) {
    if (_screensaverActive) {
      if (!_canRunPauseScreensaver) {
        _dismissScreensaver(restartTimer: false);
      }
      return;
    }
    if (!_canRunPauseScreensaver) {
      _cancelScreensaverTimer();
      return;
    }
    if (forceReschedule || _screensaverTimer == null) {
      _startScreensaverTimer();
    }
  }

  void _startScreensaverTimer() {
    _cancelScreensaverTimer();
    if (!_canRunPauseScreensaver) return;
    _screensaverTimer = Timer(_screensaverDelay, _activateScreensaver);
  }

  void _cancelScreensaverTimer() {
    _screensaverTimer?.cancel();
    _screensaverTimer = null;
  }

  void _resetScreensaverTimer() {
    if (_screensaverActive) return;
    if (_canRunPauseScreensaver) {
      _startScreensaverTimer();
    } else {
      _cancelScreensaverTimer();
    }
  }

  void _activateScreensaver() {
    _screensaverTimer = null;
    if (!_canRunPauseScreensaver || _screensaverActive) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _preScreensaverFocus = FocusManager.instance.primaryFocus;
    _ensureSaverFeedLoaded(_data);
    setState(() => _screensaverActive = true);
  }

  void _dismissScreensaver({required bool restartTimer}) {
    if (!_screensaverActive) return;
    final restore = _preScreensaverFocus;
    _preScreensaverFocus = null;
    _ctrl.reportActivity();
    setState(() => _screensaverActive = false);
    if (restartTimer && _canRunPauseScreensaver) {
      _startScreensaverTimer();
    } else {
      _cancelScreensaverTimer();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _screensaverActive || _exiting) return;
      if (evTvFocusUsable(restore) && restore!.context!.mounted && restore.parent != null) {
        restore.requestFocus();
      } else {
        _focusDefaultForSurface(_ctrl.surface.value);
      }
    });
  }

  void _ensureSaverFeedLoaded(EmbyViewData? data) {
    if (_saverFeedLoaded || data == null) return;
    _saverFeedLoaded = true;
    unawaited(_loadSaverFeed(data));
  }

  Future<void> _loadSaverFeed(EmbyViewData data) async {
    try {
      final home = await data.home(seriesSort: ShelfSort.added);
      if (!mounted) return;
      _saverFeed.updateFromHome(home);
    } catch (_) {}
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    final isBack = EvTvGamepadMapper.resolveEvent(
          event,
          isEditingText: EvTvGamepadMapper.isTextInputFocused(),
        ) ==
        EvTvAction.back;
    if (_screensaverActive) {
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (isBack && event is KeyDownEvent) {
          _lastBackKeyDownAt = DateTime.now();
        }
        if (event is KeyDownEvent) {
          _swallowWakeKeyUp = event.logicalKey;
        }
        _dismissScreensaver(restartTimer: true);
      }
      return true;
    }
    if (event is KeyUpEvent && _swallowWakeKeyUp != null && event.logicalKey == _swallowWakeKeyUp) {
      _swallowWakeKeyUp = null;
      return true;
    }
    if (event is KeyDownEvent) {
      _swallowWakeKeyUp = null;
    }
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _resetScreensaverTimer();
    }
    if (event is KeyDownEvent && isBack) {
      _lastBackKeyDownAt = DateTime.now();
    }
    return false;
  }

  @override
  void didUpdateWidget(EvTvPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services, widget.services)) {
      _bindServices(widget.services ?? EvTvScope.maybeOf(context)?.services);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolvedServices = widget.services ?? EvTvScope.maybeOf(context)?.services;
    _bindServices(resolvedServices);
    if (_initialized) return;
    _initialized = true;
    _ownsController = widget.controller == null;
    _ctrl = widget.controller ??
        EvTvPlayerController(
          session: widget.session,
          services: resolvedServices,
          controlsAutoHideDelay: widget.controlsAutoHideDelay,
          pauseCardDelay: widget.pauseCardDelay,
          clock: widget.clock,
          initialControlsVisible: widget.initialControlsVisible,
          initialLearningMode: widget.initialLearningMode,
          skipOpeningOverlay: widget.skipOpeningOverlay,
        );
    if (widget.controller != null && widget.skipOpeningOverlay) {
      _ctrl.setSkipOpeningOverlay(true);
    }
    _ctrl.onRequestFocusRoot = _focusRoot;
    _ctrl.onRequestDefaultFocus = _focusDefaultForSurface;
    _ctrl.onRequestClosePlayer = _exitPlayer;
    _ctrl.onReplaceTarget = _replaceTarget;
    _ctrl.nav = widget.nav ?? EvTvScope.maybeOf(context)?.nav;
    _wasOpeningVisible = _ctrl.isOpeningOverlayActive;
    _ctrl.openingState.addListener(_onOpeningChanged);
    _ctrl.snapshot.addListener(_onPlaybackStateChanged);
    _syncScreensaverState(forceReschedule: true);

    _menuDelegate = EvPlayerMenuDelegate(
      togglePlayPause: () => unawaited(_ctrl.togglePlayPause()),
      seekBack10: () => unawaited(_ctrl.seekBy(const Duration(seconds: -10))),
      seekForward10: () => unawaited(_ctrl.seekBy(const Duration(seconds: 10))),
      nextEpisode: () {
        if (_ctrl.snapshot.value.nextEpisode != null) {
          unawaited(_ctrl.playNext(finishCurrent: true));
        }
      },
      toggleSubtitlePanel: () => _ctrl.toggleMenu(EvTvPlayerMenuKind.subtitles),
      triggerAiSubtitle: () => _ctrl.openMenu(EvTvPlayerMenuKind.subtitles),
      toggleAnime4k: () {},
      toggleFullscreen: () {},
      handleBack: () => handleBack(fromSystem: true),
      closePlayer: _exitPlayer,
      isFailed: () => _ctrl.isFailedPhase,
    );
    EvPlayer.registerActivePlayer(_menuDelegate);
    if (!EvMenuChannel.instance.hasHandler) {
      _fallbackMenuToken = EvMenuChannel.instance.registerHandler((a, _) {
        if (a != EvMenuAction.back) return false;
        handleBack(fromSystem: true);
        return true;
      });
    }
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    FocusManager.instance.addLateKeyEventHandler(_handleKeyEvent);
    EvTvQa.current.addListener(_onQaRunChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _ctrl.isOpeningOverlayActive || _ctrl.isCreditsActive) return;
      if (_ctrl.surface.value.kind == EvTvSurfaceKind.scrub) {
        _controlsKey.currentState?.focusScrubBar();
        return;
      }
      if (_ctrl.controlsVisible.value) {
        _controlsKey.currentState?.focusButton(_ctrl.lastControlButtonId);
        return;
      }
      if (!_ctrl.introPromptActive && evTvFocusUsable(_rootFocus)) {
        _rootFocus.requestFocus();
      }
    });
  }

  bool _replaceTarget(PlayTarget target) => mounted && EvPlayer.replaceActiveTarget(context, widget.session, target);

  void _onOpeningChanged() {
    if (!mounted) return;
    final visible = _ctrl.isOpeningOverlayActive;
    if (_wasOpeningVisible && !visible && !_ctrl.isCreditsActive) {
      if (_ctrl.controlsVisible.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_ctrl.isOpeningOverlayActive && _ctrl.controlsVisible.value && !_ctrl.isCreditsActive) {
            _controlsKey.currentState?.focusButton(_ctrl.lastControlButtonId);
          }
        });
      } else if (!_ctrl.introPromptActive) {
        _focusRoot();
      }
    }
    _wasOpeningVisible = visible;
    _syncScreensaverState();
  }

  void _focusRoot() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && evTvFocusUsable(_rootFocus)) _rootFocus.requestFocus();
      });

  void _focusDefaultForSurface(EvTvPlayerSurface s) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _ctrl.surface.value != s) return;
        switch (s.kind) {
          case EvTvSurfaceKind.none:
            if (evTvFocusUsable(_rootFocus)) _rootFocus.requestFocus();
          case EvTvSurfaceKind.scrub:
            _controlsKey.currentState?.focusScrubBar();
          case EvTvSurfaceKind.bottomBar:
            _controlsKey.currentState?.focusButton(_ctrl.lastControlButtonId);
          default:
            break;
        }
      });

  void handleBack({bool fromSystem = false}) {
    if (!mounted || _exiting) return;
    if (_screensaverActive) {
      _dismissScreensaver(restartTimer: true);
      return;
    }
    if (fromSystem &&
        _lastBackKeyDownAt != null &&
        DateTime.now().difference(_lastBackKeyDownAt!) < const Duration(milliseconds: 250)) {
      return;
    }
    if (_ctrl.surface.value.isLocked) {
      _ctrl.back();
      return;
    }
    if (EvPlayer.isClosingSession(widget.session) || _ctrl.isOpeningOverlayActive) {
      _exitPlayer();
      return;
    }
    if (_ctrl.back()) return;
    _exitPlayer();
  }

  void _exitPlayer() {
    if (!mounted || _exiting) return;
    _exiting = true;
    if (widget.onClose != null) {
      widget.onClose!();
      return;
    }
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) nav.pop();
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (!mounted || identical(event, _lastHandledKey) || ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    if (_screensaverActive) {
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        _lastHandledKey = event;
        _dismissScreensaver(restartTimer: true);
      }
      return KeyEventResult.handled;
    }
    final editing = EvTvGamepadMapper.isTextInputFocused();
    if (event is KeyUpEvent && EvTvGamepadMapper.resolve(event.logicalKey, isEditingText: editing) == EvTvAction.back) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    _ctrl.reportActivity();
    _resetScreensaverTimer();
    final action = EvTvGamepadMapper.resolveEvent(event, isEditingText: editing, allowRepeat: true);
    if (action == null) return KeyEventResult.ignored;

    // 1. Locked surface swallows all keys; two backs within 1.5s unlock.
    if (_ctrl.surface.value.isLocked) {
      _lastHandledKey = event;
      if (action == EvTvAction.back && event is KeyDownEvent) {
        _lastBackKeyDownAt = DateTime.now();
      }
      _ctrl.handleLockedKey(action, event);
      return KeyEventResult.handled;
    }

    // Back key on any non-locked surface.
    if (action == EvTvAction.back && event is KeyDownEvent) {
      _lastHandledKey = event;
      _lastBackKeyDownAt = DateTime.now();
      handleBack();
      return KeyEventResult.handled;
    }

    // 2. Opening / error card: let opening overlay recover lost focus first.
    if (_ctrl.isOpeningOverlayActive) {
      if (_openingKey.currentState?.handlePageKeyEvent(action, event) == KeyEventResult.handled) {
        _lastHandledKey = event;
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // 3. Credits card lets focus tree handle navigation.
    if (_ctrl.isCreditsActive) {
      return KeyEventResult.ignored;
    }

    // Global media transport keys (non-locked, any surface).
    if (action == EvTvAction.playPause && event is KeyDownEvent) {
      _lastHandledKey = event;
      unawaited(_ctrl.togglePlayPause());
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.pagePrev) {
      _lastHandledKey = event;
      unawaited(_ctrl.seekBy(const Duration(seconds: -10)));
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.pageNext) {
      _lastHandledKey = event;
      unawaited(_ctrl.seekBy(const Duration(seconds: 10)));
      return KeyEventResult.handled;
    }

    // 4. Surface-based dispatch.
    final surf = _ctrl.surface.value;
    switch (surf.kind) {
      case EvTvSurfaceKind.none:
        if (_ctrl.learningMode.value && _ctrl.learningKeyHook?.call(action, event) == true) {
          _lastHandledKey = event;
          return KeyEventResult.handled;
        }
        if (_ctrl.learningModalActive.value) return KeyEventResult.ignored;
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        switch (action) {
          case EvTvAction.select:
            _lastHandledKey = event;
            _ctrl.handleOk();
            return KeyEventResult.handled;
          case EvTvAction.down:
            _lastHandledKey = event;
            if (_ctrl.open(const EvTvPlayerSurface.scrub())) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _ctrl.surface.value.kind == EvTvSurfaceKind.scrub) {
                  _controlsKey.currentState?.focusScrubBar();
                }
              });
            }
            return KeyEventResult.handled;
          case EvTvAction.up:
            _lastHandledKey = event;
            final tab = _ctrl.hasEpisodes ? EvTvDrawerTab.episodes : EvTvDrawerTab.chapters;
            _ctrl.open(EvTvPlayerSurface.topDrawer(tab));
            return KeyEventResult.handled;
          case EvTvAction.right:
            _lastHandledKey = event;
            _ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
            return KeyEventResult.handled;
          case EvTvAction.left:
            _lastHandledKey = event;
            _ctrl.open(const EvTvPlayerSurface.leftPanel());
            return KeyEventResult.handled;
          case EvTvAction.menu:
            _lastHandledKey = event;
            _ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
            return KeyEventResult.handled;
          default:
            return KeyEventResult.ignored;
        }

      case EvTvSurfaceKind.topDrawer || EvTvSurfaceKind.rightPanel || EvTvSurfaceKind.leftPanel:
        if (action == EvTvAction.menu && event is KeyDownEvent) {
          _lastHandledKey = event;
          _ctrl.close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;

      case EvTvSurfaceKind.scrub ||
          EvTvSurfaceKind.bottomBar ||
          EvTvSurfaceKind.bottomPopup ||
          EvTvSurfaceKind.modal ||
          EvTvSurfaceKind.locked:
        return KeyEventResult.ignored;
    }
  }

  @override
  void dispose() {
    _cancelScreensaverTimer();
    unawaited(_prefsSub?.cancel());
    _prefsSub = null;
    unawaited(_hostSub?.cancel());
    _hostSub = null;
    EvTvQa.current.removeListener(_onQaRunChanged);
    _saverFeed.dispose();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    FocusManager.instance.removeLateKeyEventHandler(_handleKeyEvent);
    if (_fallbackMenuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_fallbackMenuToken!);
      _fallbackMenuToken = null;
    }
    if (_initialized) {
      EvPlayer.unregisterActivePlayer(_menuDelegate);
      if (!_ctrl.isDisposed) {
        _ctrl.openingState.removeListener(_onOpeningChanged);
        _ctrl.snapshot.removeListener(_onPlaybackStateChanged);
      }
      if (_ctrl.onRequestFocusRoot == _focusRoot) _ctrl.onRequestFocusRoot = null;
      if (_ctrl.onRequestDefaultFocus == _focusDefaultForSurface) _ctrl.onRequestDefaultFocus = null;
      if (_ctrl.onRequestClosePlayer == _exitPlayer) _ctrl.onRequestClosePlayer = null;
      if (_ctrl.onReplaceTarget == _replaceTarget) _ctrl.onReplaceTarget = null;
      if (_ownsController) _ctrl.dispose();
    }
    _rootFocus.dispose();
    _pageScope.dispose();
    super.dispose();
  }

  Widget _buildSlotLayer(
    Key layerKey,
    EvTvPlayerSlot slot,
    Widget Function(BuildContext ctx, EvTvPlayerSurface s) fallback,
  ) {
    return KeyedSubtree(
      key: layerKey,
      child: ValueListenableBuilder<EvTvPlayerSurface>(
        valueListenable: _ctrl.surface,
        builder: (ctx, surface, _) {
          final custom = EvTvPlayerRegistry.builderFor(slot);
          if (custom != null) return custom(ctx, _ctrl, surface);
          return fallback(ctx, surface);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedServices = widget.services ?? EvTvScope.maybeOf(context)?.services;
    final prefs = resolvedServices?.preferences;
    final menuBuilder = widget.menuBuilder ??
        EvTvPlayerRegistry.menuBuilder ??
        (c, ctrl, m) => evTvDefaultPlayerMenuBuilder(
              c,
              ctrl,
              m,
              learningMenuContentBuilder: widget.learningMenuContentBuilder,
            );
    final drawerBuilder = widget.drawerBuilder ?? EvTvPlayerRegistry.drawerBuilder ?? evTvDefaultPlayerDrawerBuilder;
    final learnSub = widget.learningSubtitleBuilder ?? EvTvPlayerRegistry.learningSubtitleBuilder;
    final learnOverlay = widget.learningOverlayBuilder ?? EvTvPlayerRegistry.learningOverlayBuilder;

    return EvThemeScope(
      preferences: prefs,
      themeMode: prefs == null ? ThemeMode.cinema : null,
      clock: widget.clock,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) handleBack(fromSystem: true);
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            _ctrl.reportActivity();
            _resetScreensaverTimer();
          },
          child: FocusScope(
            node: _pageScope,
            autofocus: true,
            onKeyEvent: (_, e) => _handleKeyEvent(e),
            child: Focus(
              focusNode: _rootFocus,
              skipTraversal: true,
              onKeyEvent: (_, e) => _handleKeyEvent(e),
              child: ColoredBox(
                key: const Key('ev_tv_player_page'),
                color: const Color(0x00000000),
                child: Stack(
                  key: const Key('ev_tv_player_stack'),
                  fit: StackFit.expand,
                  children: [
                    // 1. Video (fullscreen, never clipped or scaled)
                    Positioned.fill(
                      key: const Key('ev_tv_player_layer_video'),
                      child: widget.session.videoSurface(key: const Key('ev_tv_player_video_surface')),
                    ),

                    // 2. Scrim & bottom gradient shadow (below subtitle layer)
                    Positioned.fill(
                      key: const Key('ev_tv_player_layer_scrim'),
                      child: ListenableBuilder(
                        listenable: Listenable.merge([
                          _ctrl.surface,
                          _ctrl.pauseCardVisible,
                          _ctrl.learningModalActive,
                        ]),
                        builder: (ctx, _) {
                          final s = _ctrl.surface.value;
                          final tokens = EvTvTokens.of(ctx);
                          final showBottomGradient = s.kind == EvTvSurfaceKind.scrub ||
                              s.kind == EvTvSurfaceKind.bottomBar ||
                              s.kind == EvTvSurfaceKind.bottomPopup;
                          final showScrim = _ctrl.pauseCardVisible.value ||
                              _ctrl.learningModalActive.value ||
                              s.kind == EvTvSurfaceKind.bottomPopup ||
                              s.kind == EvTvSurfaceKind.topDrawer ||
                              s.kind == EvTvSurfaceKind.rightPanel ||
                              s.kind == EvTvSurfaceKind.leftPanel ||
                              s.kind == EvTvSurfaceKind.modal;
                          if (!showBottomGradient && !showScrim) {
                            return const SizedBox.shrink();
                          }
                          final scale = EvTvScale.of(ctx);
                          return IgnorePointer(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (showScrim)
                                  ColoredBox(
                                    key: _ctrl.learningModalActive.value
                                        ? const Key('ev_tv_learn_modal_scrim')
                                        : const Key('ev_tv_player_scrim'),
                                    color: tokens.scrim,
                                  ),
                                if (showBottomGradient)
                                  Positioned(
                                    key: const Key('ev_tv_player_bottom_gradient'),
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: scale.dp(360),
                                    child: const DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.bottomCenter,
                                          end: Alignment.topCenter,
                                          stops: [0.0, 0.5, 1.0],
                                          colors: [
                                            Color.fromRGBO(0, 0, 0, 0.72),
                                            Color.fromRGBO(0, 0, 0, 0.30),
                                            Color(0x00000000),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),

                    // 3. Pause card & four-edge hints
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_pause'),
                      EvTvPlayerSlot.pauseLayer,
                      (_, _) => EvTvPauseOverlay(controller: _ctrl, art: widget.art),
                    ),

                    // 4. Subtitles
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_subtitle'),
                      EvTvPlayerSlot.subtitleLayer,
                      (_, _) => ValueListenableBuilder<bool>(
                        valueListenable: _ctrl.learningMode,
                        builder: (c, learning, _) =>
                            learning && learnSub != null ? learnSub(c, _ctrl) : EvTvPlayerSubtitleLayer(controller: _ctrl),
                      ),
                    ),

                    // 5. Bottom bar (with scrub bar)
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_bottom_bar'),
                      EvTvPlayerSlot.bottomBar,
                      (_, _) => ValueListenableBuilder<bool>(
                        valueListenable: _ctrl.controlsVisible,
                        builder: (_, _, _) => EvTvPlayerControls(
                          key: _controlsKey,
                          controller: _ctrl,
                          art: widget.art,
                          learningControlsBuilder: widget.learningControlsBuilder,
                        ),
                      ),
                    ),

                    // 6. Bottom popup menu
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_bottom_popup'),
                      EvTvPlayerSlot.bottomPopup,
                      (_, _) => EvTvPlayerMenuHost(controller: _ctrl, builder: menuBuilder),
                    ),

                    // 7. Top drawer
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_top_drawer'),
                      EvTvPlayerSlot.topDrawer,
                      (_, _) => EvTvPlayerDrawerHost(controller: _ctrl, builder: drawerBuilder),
                    ),

                    // 8. Right panel (unregistered in Stage 1)
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_right_panel'),
                      EvTvPlayerSlot.rightPanel,
                      (_, _) => const SizedBox.shrink(),
                    ),

                    // 9. Left panel (unregistered in Stage 1)
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_left_panel'),
                      EvTvPlayerSlot.leftPanel,
                      (_, _) => const SizedBox.shrink(),
                    ),

                    // 10. Floating modal (person / dict; falls back to legacy learning overlay)
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_modal'),
                      EvTvPlayerSlot.modal,
                      (_, _) => ValueListenableBuilder<bool>(
                        valueListenable: _ctrl.learningMode,
                        builder: (c, learning, _) =>
                            (learning ? learnOverlay?.call(c, _ctrl) : null) ?? const SizedBox.shrink(),
                      ),
                    ),

                    // 11. Read-only top bar + speed / buffering capsules
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_top_bar'),
                      EvTvPlayerSlot.topBar,
                      (ctx, surface) => ValueListenableBuilder<PlaybackSnapshot>(
                        valueListenable: _ctrl.snapshot,
                        builder: (c, snap, _) {
                          if (surface.isLocked) return const SizedBox.shrink();
                          final showTopBar = _ctrl.controlsVisible.value ||
                              snap.phase == PlaybackPhase.buffering ||
                              (snap.downloadSpeedBytesPerSec != null && snap.downloadSpeedBytesPerSec! > 0);
                          if (!showTopBar) return const SizedBox.shrink();
                          final scale = EvTvScale.of(c);
                          return Positioned(
                            left: scale.safeHorizontal,
                            right: scale.safeHorizontal,
                            top: scale.safeVertical,
                            child: EvTvPlayerTopBar(controller: _ctrl),
                          );
                        },
                      ),
                    ),

                    // 12. Lock capsule
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_lock_capsule'),
                      EvTvPlayerSlot.lockCapsule,
                      (_, _) => EvTvLockCapsule(controller: _ctrl),
                    ),

                    // 13. Skip intro
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_skip_intro'),
                      EvTvPlayerSlot.skipIntro,
                      (_, _) => EvTvSkipIntroOverlay(
                        controller: _ctrl,
                        onWakeControls: () => _ctrl.showControls(),
                      ),
                    ),

                    // 14. Toast & seek feedback
                    Positioned.fill(
                      key: const Key('ev_tv_player_layer_toast'),
                      child: ValueListenableBuilder<EvTvPlayerSurface>(
                        valueListenable: _ctrl.surface,
                        builder: (ctx, surface, _) {
                          final custom = EvTvPlayerRegistry.builderFor(EvTvPlayerSlot.toast);
                          final scale = EvTvScale.of(ctx);
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              if (custom != null)
                                custom(ctx, _ctrl, surface)
                              else ...[
                                EvTvSeekFeedbackOverlay(controller: _ctrl),
                                EvTvPlayerToast(controller: _ctrl),
                              ],
                              Positioned(
                                left: scale.safeHorizontal,
                                right: scale.safeHorizontal,
                                top: scale.dp(88),
                                child: IgnorePointer(
                                  child: Center(
                                    child: EvTvGamepadDisconnectToast(
                                      key: const Key('ev_tv_player_gamepad_disconnect_toast'),
                                      visible: (_gamepadDisconnectToastVisible || _qaGamepadDisconnectPinned) &&
                                          !_screensaverActive,
                                      subtitle: '已暂停 · 连上后继续',
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),

                    // 15. Credits next-episode card (fullscreen video underneath)
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_credits'),
                      EvTvPlayerSlot.credits,
                      (_, _) => ListenableBuilder(
                        listenable: Listenable.merge([_ctrl.creditsState, _ctrl.qaFlags]),
                        builder: (_, _) {
                          final cs = _ctrl.creditsState.value;
                          final flags = _ctrl.qaFlags.value;
                          final autoTick = widget.autoTickCredits &&
                              !flags.pinTransient &&
                              !flags.isFrozen(EvTvQaField.credits);
                          return EvTvCreditsOverlay(
                            visible: cs.active,
                            snapshot: _ctrl.snapshot.value,
                            countdownDuration: widget.creditsCountdownDuration,
                            autoTick: autoTick,
                            onActivity: _ctrl.reportActivity,
                            onPlayNext: () => unawaited(_ctrl.playNext(finishCurrent: true)),
                            onStay: () => unawaited(_ctrl.dismissCreditsPrompt()),
                          );
                        },
                      ),
                    ),

                    // 16. Opening & error retry card
                    _buildSlotLayer(
                      const Key('ev_tv_player_layer_opening'),
                      EvTvPlayerSlot.opening,
                      (_, _) => ListenableBuilder(
                        listenable: Listenable.merge([
                          _ctrl.openingState,
                          _ctrl.retryAttempt,
                          _ctrl.retryNonce,
                          _ctrl.qaFlags,
                        ]),
                        builder: (_, _) {
                          final flags = _ctrl.qaFlags.value;
                          final autoTickRetry = widget.autoTickRetry &&
                              !flags.pinTransient &&
                              !flags.isFrozen(EvTvQaField.failure);
                          return EvTvPlayerOpeningOverlay(
                            key: _openingKey,
                            snapshot: _ctrl.snapshot.value,
                            art: widget.art,
                            visible: _ctrl.openingState.value.visible,
                            retryAttempt: _ctrl.retryAttempt.value,
                            retryNonce: _ctrl.retryNonce.value,
                            retryCountdownSeconds: widget.retryCountdownSeconds,
                            autoTickRetry: autoTickRetry,
                            onActivity: _ctrl.reportActivity,
                            onRetry: () => unawaited(_ctrl.retryOpen()),
                            onBack: _exitPlayer,
                          );
                        },
                      ),
                    ),
                    if (_screensaverActive)
                      Positioned.fill(
                        key: const Key('ev_tv_player_layer_screensaver'),
                        child: EvTvScreensaver(
                          onWake: () => _dismissScreensaver(restartTimer: true),
                          feed: _saverFeed,
                          clock: widget.clock,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
