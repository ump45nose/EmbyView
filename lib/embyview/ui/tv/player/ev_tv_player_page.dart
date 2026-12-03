import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_controls.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_credits_overlay.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_pause_overlay.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_feedback.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_opening.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_player_subtitle_layer.dart';
import 'package:moonfin/embyview/ui/tv/player/overlays/ev_tv_skip_intro_overlay.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// Full-screen TV player host: forced [EvTheme.cinema], 1920x1080 [EvTvScale],
/// TV render rules, and clean W3.2 / W3.3 extension slots.
class EvTvPlayerPage extends StatefulWidget {
  const EvTvPlayerPage({
    super.key, required this.session, this.services, this.art, this.controller, this.nav,
    this.menuBuilder, this.drawerBuilder, this.learningControlsBuilder,
    this.learningSubtitleBuilder, this.learningOverlayBuilder, this.learningMenuContentBuilder,
    this.initialControlsVisible = true, this.initialLearningMode = false,
    this.skipOpeningOverlay = false,
    this.controlsAutoHideDelay = const Duration(seconds: 5),
    this.pauseCardDelay = const Duration(milliseconds: 1500),
    this.creditsCountdownDuration = const Duration(seconds: 5),
    this.autoTickCredits = true, this.autoTickRetry = true,
    this.retryCountdownSeconds = 30, this.clock = DateTime.now, this.onClose,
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
  final GlobalKey<EvTvPlayerControlsState> _controlsKey = GlobalKey();
  final FocusScopeNode _pageScope = FocusScopeNode(debugLabel: 'ev_tv_player_scope');
  final FocusNode _rootFocus = FocusNode(debugLabel: 'ev_tv_player_root');

  late EvTvPlayerController _ctrl;
  late EvPlayerMenuDelegate _menuDelegate;
  bool _ownsController = false, _initialized = false, _wasOpeningVisible = false, _exiting = false;
  KeyEvent? _lastHandledKey;
  DateTime? _lastBackKeyDownAt;
  Object? _fallbackMenuToken;

  EvTvPlayerController get controller => _ctrl;

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (event is KeyDownEvent &&
        EvTvGamepadMapper.resolveEvent(event, isEditingText: EvTvGamepadMapper.isTextInputFocused()) == EvTvAction.back) {
      _lastBackKeyDownAt = DateTime.now();
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final resolvedServices = widget.services ?? EvTvScope.maybeOf(context)?.services;
    _ownsController = widget.controller == null;
    _ctrl = widget.controller ?? EvTvPlayerController(
      session: widget.session, services: resolvedServices,
      controlsAutoHideDelay: widget.controlsAutoHideDelay, pauseCardDelay: widget.pauseCardDelay,
      clock: widget.clock, initialControlsVisible: widget.initialControlsVisible,
      initialLearningMode: widget.initialLearningMode, skipOpeningOverlay: widget.skipOpeningOverlay,
    );
    if (widget.controller != null && widget.skipOpeningOverlay) _ctrl.setSkipOpeningOverlay(true);
    _ctrl.onRequestFocusRoot = _focusRoot;
    _ctrl.onRequestClosePlayer = _exitPlayer;
    _ctrl.onReplaceTarget = _replaceTarget;
    _ctrl.nav = widget.nav ?? EvTvScope.maybeOf(context)?.nav;
    _wasOpeningVisible = _ctrl.isOpeningOverlayActive;
    _ctrl.openingState.addListener(_onOpeningChanged);

    _menuDelegate = EvPlayerMenuDelegate(
      togglePlayPause: () => unawaited(_ctrl.togglePlayPause()),
      seekBack10: () => unawaited(_ctrl.seekBy(const Duration(seconds: -10))),
      seekForward10: () => unawaited(_ctrl.seekBy(const Duration(seconds: 10))),
      nextEpisode: () { if (_ctrl.snapshot.value.nextEpisode != null) unawaited(_ctrl.playNext(finishCurrent: true)); },
      toggleSubtitlePanel: () => _ctrl.toggleMenu(EvTvPlayerMenuKind.subtitles),
      triggerAiSubtitle: () => _ctrl.openMenu(EvTvPlayerMenuKind.subtitles),
      toggleAnime4k: () {}, toggleFullscreen: () {},
      handleBack: () => handleBack(fromSystem: true), closePlayer: _exitPlayer, isFailed: () => _ctrl.isFailedPhase,
    );
    EvPlayer.registerActivePlayer(_menuDelegate);
    if (!EvMenuChannel.instance.hasHandler) {
      _fallbackMenuToken = EvMenuChannel.instance.registerHandler((a, _) { if (a != EvMenuAction.back) return false; handleBack(fromSystem: true); return true; });
    }
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    FocusManager.instance.addLateKeyEventHandler(_handleKeyEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_ctrl.isOpeningOverlayActive && !_ctrl.isCreditsActive && _ctrl.controlsVisible.value) {
        _controlsKey.currentState?.focusButton(_ctrl.lastControlButtonId);
      } else if (evTvFocusUsable(_rootFocus)) {
        _rootFocus.requestFocus();
      }
    });
  }

  bool _replaceTarget(PlayTarget target) => mounted && EvPlayer.replaceActiveTarget(context, widget.session, target);

  void _onOpeningChanged() {
    if (!mounted) return;
    final visible = _ctrl.isOpeningOverlayActive;
    if (_wasOpeningVisible && !visible && _ctrl.controlsVisible.value && !_ctrl.isCreditsActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_ctrl.isOpeningOverlayActive && _ctrl.controlsVisible.value && !_ctrl.isCreditsActive) {
          _controlsKey.currentState?.focusButton(_ctrl.lastControlButtonId);
        }
      });
    }
    _wasOpeningVisible = visible;
  }

  void _focusRoot() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && evTvFocusUsable(_rootFocus)) _rootFocus.requestFocus();
  });

  void handleBack({bool fromSystem = false}) {
    if (!mounted || _exiting) return;
    if (fromSystem && _lastBackKeyDownAt != null && DateTime.now().difference(_lastBackKeyDownAt!) < const Duration(milliseconds: 250)) {
      return;
    }
    if (EvPlayer.isClosingSession(widget.session) || _ctrl.isOpeningOverlayActive) { _exitPlayer(); return; }
    if (_ctrl.handleBack()) return;
    _exitPlayer();
  }

  void _exitPlayer() {
    if (!mounted || _exiting) return;
    _exiting = true;
    if (widget.onClose != null) { widget.onClose!(); return; }
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) nav.pop();
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    if (!mounted || identical(event, _lastHandledKey) || ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    final editing = EvTvGamepadMapper.isTextInputFocused();
    if (event is KeyUpEvent && EvTvGamepadMapper.resolve(event.logicalKey, isEditingText: editing) == EvTvAction.back) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    _ctrl.reportActivity();
    final action = EvTvGamepadMapper.resolveEvent(event, isEditingText: editing, allowRepeat: true);
    if (action == null) return KeyEventResult.ignored;
    if (action == EvTvAction.back && event is KeyDownEvent) { _lastHandledKey = event; _lastBackKeyDownAt = DateTime.now(); handleBack(); return KeyEventResult.handled; }
    if (_ctrl.isOpeningOverlayActive || _ctrl.isCreditsActive) return KeyEventResult.ignored;

    if (!_ctrl.controlsVisible.value) {
      if (_ctrl.learningMode.value && _ctrl.learningKeyHook?.call(action, event) == true) {
        _lastHandledKey = event; return KeyEventResult.handled;
      }
      if (_ctrl.learningModalActive.value) return KeyEventResult.ignored;
      switch (action) {
        case EvTvAction.left: _lastHandledKey = event; unawaited(_ctrl.seekBy(const Duration(seconds: -10))); return KeyEventResult.handled;
        case EvTvAction.right: _lastHandledKey = event; unawaited(_ctrl.seekBy(const Duration(seconds: 10))); return KeyEventResult.handled;
        case EvTvAction.playPause when event is KeyDownEvent:
          _lastHandledKey = event; unawaited(_ctrl.togglePlayPause()); _ctrl.showControls(); return KeyEventResult.handled;
        case EvTvAction.up || EvTvAction.down || EvTvAction.select || EvTvAction.menu when event is KeyDownEvent:
          _lastHandledKey = event; _ctrl.showControls(); return KeyEventResult.handled;
        default: return KeyEventResult.ignored;
      }
    }
    if (action == EvTvAction.playPause && event is KeyDownEvent) {
      _lastHandledKey = event; unawaited(_ctrl.togglePlayPause()); return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    FocusManager.instance.removeLateKeyEventHandler(_handleKeyEvent);
    if (_fallbackMenuToken != null) { EvMenuChannel.instance.unregisterHandler(_fallbackMenuToken!); _fallbackMenuToken = null; }
    if (_initialized) {
      EvPlayer.unregisterActivePlayer(_menuDelegate);
      if (!_ctrl.isDisposed) _ctrl.openingState.removeListener(_onOpeningChanged);
      if (_ctrl.onRequestFocusRoot == _focusRoot) _ctrl.onRequestFocusRoot = null;
      if (_ctrl.onRequestClosePlayer == _exitPlayer) _ctrl.onRequestClosePlayer = null;
      if (_ctrl.onReplaceTarget == _replaceTarget) _ctrl.onReplaceTarget = null;
      if (_ownsController) _ctrl.dispose();
    }
    _rootFocus.dispose(); _pageScope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final menuBuilder = widget.menuBuilder ??
        EvTvPlayerRegistry.menuBuilder ??
        (c, ctrl, m) => evTvDefaultPlayerMenuBuilder(c, ctrl, m, learningMenuContentBuilder: widget.learningMenuContentBuilder);
    final drawerBuilder = widget.drawerBuilder ?? EvTvPlayerRegistry.drawerBuilder ?? evTvDefaultPlayerDrawerBuilder;
    final learnSub = widget.learningSubtitleBuilder ?? EvTvPlayerRegistry.learningSubtitleBuilder;
    final learnOverlay = widget.learningOverlayBuilder ?? EvTvPlayerRegistry.learningOverlayBuilder;

    return EvThemeScope(
      themeMode: ThemeMode.cinema, clock: widget.clock,
      child: PopScope(
        canPop: false, onPopInvokedWithResult: (didPop, _) { if (!didPop) handleBack(fromSystem: true); },
        child: Listener(
          behavior: HitTestBehavior.translucent, onPointerDown: (_) => _ctrl.reportActivity(),
          child: FocusScope(
            node: _pageScope, autofocus: true,
            child: Focus(
              focusNode: _rootFocus, onKeyEvent: (_, e) => _handleKeyEvent(e),
              child: ColoredBox(
                key: const Key('ev_tv_player_page'), color: const Color(0x00000000),
                child: Stack(fit: StackFit.expand, children: [
                    ValueListenableBuilder<EvTvCreditsState>(
                      valueListenable: _ctrl.creditsState,
                      builder: (_, cs, child) => EvTvCreditsVideoFrame(
                        creditsActive: cs.active,
                        nextEpisode: _ctrl.snapshot.value.nextEpisode,
                        child: child!,
                      ),
                      child: widget.session.videoSurface(key: const Key('ev_tv_player_video_surface')),
                    ),
                    ValueListenableBuilder<EvTvCreditsState>(
                      valueListenable: _ctrl.creditsState,
                      builder: (_, cs, _) => EvTvCreditsOverlay(
                        visible: cs.active, snapshot: _ctrl.snapshot.value,
                        countdownDuration: widget.creditsCountdownDuration, autoTick: widget.autoTickCredits,
                        onActivity: _ctrl.reportActivity,
                        onPlayNext: () => unawaited(_ctrl.playNext(finishCurrent: true)),
                        onStay: () => unawaited(_ctrl.dismissCreditsPrompt()),
                      ),
                    ),
                    EvTvPauseOverlay(controller: _ctrl, art: widget.art),
                    ValueListenableBuilder<bool>(
                      valueListenable: _ctrl.learningModalActive,
                      builder: (_, active, _) => active
                          ? const Positioned.fill(
                              key: Key('ev_tv_learn_modal_scrim'),
                              child: IgnorePointer(child: ColoredBox(color: Color(0x80000000))),
                            )
                          : const SizedBox.shrink(),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _ctrl.learningMode,
                      builder: (c, learning, _) => learning && learnSub != null ? learnSub(c, _ctrl) : EvTvPlayerSubtitleLayer(controller: _ctrl),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _ctrl.controlsVisible,
                      builder: (_, _, _) => EvTvPlayerControls(
                        key: _controlsKey, controller: _ctrl, art: widget.art, learningControlsBuilder: widget.learningControlsBuilder,
                      ),
                    ),
                    EvTvPlayerDrawerHost(controller: _ctrl, builder: drawerBuilder),
                    EvTvPlayerMenuHost(controller: _ctrl, builder: menuBuilder),
                    EvTvSkipIntroOverlay(controller: _ctrl, onWakeControls: () => _ctrl.showControls()),
                    ValueListenableBuilder<bool>(
                      valueListenable: _ctrl.learningMode,
                      builder: (c, learning, _) => (learning ? learnOverlay?.call(c, _ctrl) : null) ?? const SizedBox.shrink(),
                    ),
                    EvTvSeekFeedbackOverlay(controller: _ctrl),
                    EvTvPlayerToast(controller: _ctrl),
                    ListenableBuilder(
                      listenable: Listenable.merge([_ctrl.openingState, _ctrl.retryAttempt, _ctrl.retryNonce]),
                      builder: (_, _) => EvTvPlayerOpeningOverlay(
                        snapshot: _ctrl.snapshot.value, art: widget.art, visible: _ctrl.openingState.value.visible,
                        retryAttempt: _ctrl.retryAttempt.value, retryNonce: _ctrl.retryNonce.value,
                        retryCountdownSeconds: widget.retryCountdownSeconds, autoTickRetry: widget.autoTickRetry,
                        onActivity: _ctrl.reportActivity, onRetry: () => unawaited(_ctrl.retryOpen()), onBack: _exitPlayer,
                      ),
                    ),
                  ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
