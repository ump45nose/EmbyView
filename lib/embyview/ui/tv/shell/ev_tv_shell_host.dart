import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_avatar_menu.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_gamepad_overlays.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_states.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_top_bar.dart';

typedef EvTvPageBuilder<R extends EvTvRoute> = Widget Function(BuildContext context, R route);

/// Page & overlay builder slots for W2.2–W2.4 pages (pages read [EvTvScope.of]).
class EvTvShellSlots {
  const EvTvShellSlots({
    this.home, this.zone, this.wall, this.detail, this.collection, this.person,
    this.search, this.settings, this.users, this.login, this.vocab, this.screensaver, this.themeCapsule,
  });

  final EvTvPageBuilder<EvTvHomeRoute>? home;
  final EvTvPageBuilder<EvTvZoneRoute>? zone;
  final EvTvPageBuilder<EvTvWallRoute>? wall;
  final EvTvPageBuilder<EvTvDetailRoute>? detail;
  final EvTvPageBuilder<EvTvCollectionRoute>? collection;
  final EvTvPageBuilder<EvTvPersonRoute>? person;
  final EvTvPageBuilder<EvTvSearchRoute>? search;
  final EvTvPageBuilder<EvTvSettingsRoute>? settings;
  final EvTvPageBuilder<EvTvUsersRoute>? users;
  final EvTvPageBuilder<EvTvLoginRoute>? login;
  final EvTvPageBuilder<EvTvVocabRoute>? vocab;
  final Widget Function(BuildContext context, VoidCallback onWake)? screensaver;
  final Widget Function(BuildContext context, FocusNode focusNode)? themeCapsule;
}

/// Top-level TV browsing shell: scaling, unified D-pad/gamepad, hold-scroll,
/// top bar, avatar menu, connection banner, screensaver slot, and page stack.
class EvTvShellHost extends StatefulWidget {
  const EvTvShellHost({
    super.key, required this.services, this.slots = const EvTvShellSlots(),
    this.navController, this.holdScrollController,
    this.initialRoute = const EvTvHomeRoute(), this.themeClock = DateTime.now, this.onSignOut,
  });

  final EmbyViewServices services;
  final EvTvShellSlots slots;
  final EvTvNavController? navController;
  final EvTvHoldScrollController? holdScrollController;
  final EvTvRoute initialRoute;
  final DateTime Function() themeClock;
  final VoidCallback? onSignOut;

  @override
  State<EvTvShellHost> createState() => EvTvShellHostState();
}

class EvTvShellHostState extends State<EvTvShellHost> {
  static const int _maxKeptAliveLayers = 3;

  final GlobalKey<EvTvTopBarState> _topBarKey = GlobalKey<EvTvTopBarState>();
  final FocusNode _capsuleNode = FocusNode(debugLabel: 'ev_tv_theme_capsule');
  final FocusNode _avatarNode = FocusNode(debugLabel: 'ev_tv_shell_avatar');
  final List<StreamSubscription<Object?>> _subs = [];

  late final EvTvNavController _nav = widget.navController ?? EvTvNavController(initialRoute: widget.initialRoute, idle: widget.services.idle);
  late final EvTvHoldScrollController _hold = widget.holdScrollController ?? EvTvHoldScrollController();
  late AccountSnapshot _account = widget.services.accounts.snapshot;
  late EmbyViewHostSnapshot _hostSnapshot = widget.services.host?.snapshot ?? const EmbyViewHostSnapshot();
  late bool _lastGamepadConnected = _hostSnapshot.gamepadConnected;
  ConnectionNoticeEvent? _notice;
  Object? _avatarToken;
  Object? _gamepadGuideToken;
  bool _saverActive = false;
  bool _backConfirmVisible = false;
  bool _qaBackConfirmPinned = false;
  String? _qaBackConfirmLauncher;
  EvGamepadProfile? _qaBackConfirmProfile;
  bool _qaGamepadGuidePinned = false;
  EvGamepadProfile? _qaGamepadGuideProfile;
  bool _autoGuideAttempted = false;
  bool _disconnectToastVisible = false;
  Timer? _backConfirmTimer;
  Timer? _disconnectToastTimer;
  FocusNode? _preSaverFocus;
  int _zonesToken = 0;
  late int _lastTopId = _nav.currentEntry.id;

  bool get _avatarOpen => _avatarToken != null;
  bool get _gamepadGuideOpen => _gamepadGuideToken != null || _qaGamepadGuidePinned;

  @override
  void initState() {
    super.initState();
    EvTvScale.configureImageCache();
    _nav..attachIdle(widget.services.idle)..addListener(_onNavChanged);
    _attachServices(widget.services);
    FocusManager.instance
      ..addListener(_onFocusChanged)
      ..addLateKeyEventHandler(_onLateKey);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGamepadGuide());
  }

  @override
  void didUpdateWidget(EvTvShellHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      unawaited(oldWidget.services.immersion?.stop());
      _dismissBackConfirm();
      _dismissDisconnectToast();
      _avatarToken = null; _gamepadGuideToken = null; _saverActive = false; _preSaverFocus = null; _notice = null;
      _autoGuideAttempted = false;
      _nav..attachIdle(widget.services.idle)..resetForAccountSwitch(initial: widget.initialRoute);
      _attachServices(widget.services);
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGamepadGuide());
    } else if (!identical(oldWidget.services, widget.services)) {
      _nav.attachIdle(widget.services.idle); _attachServices(widget.services);
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGamepadGuide());
    }
  }

  void _attachServices(EmbyViewServices svc) {
    for (final s in _subs) { unawaited(s.cancel()); }
    _subs.clear();
    _account = svc.accounts.snapshot;
    _hostSnapshot = svc.host?.snapshot ?? const EmbyViewHostSnapshot();
    _lastGamepadConnected = _hostSnapshot.gamepadConnected;
    _saverActive = svc.idle?.snapshot.isIdle ?? false;
    _subs.addAll([
      svc.accounts.changes.listen((s) {
        if (s.phase == AccountPhase.switching || s.phase == AccountPhase.signedOut || s.phase == AccountPhase.choosing) {
          unawaited(svc.immersion?.stop());
        }
        if (mounted) setState(() => _account = s);
      }),
      svc.accounts.connectionNotices.listen((e) { if (mounted && (e.kind != ConnectionNoticeKind.recovered || _notice != null)) setState(() => _notice = e); }),
      if (svc.idle != null) svc.idle!.changes.listen((s) {
        if (!mounted) return;
        if (s.isIdle && !_saverActive) { _preSaverFocus = FocusManager.instance.primaryFocus; unawaited(widget.services.immersion?.stop()); setState(() => _saverActive = true); }
        else if (!s.isIdle && _saverActive) { _wakeSaver(notifyIdle: false); }
      }),
      if (svc.host != null) svc.host!.changes.listen(_onHostChanged),
      svc.preferences.changes.listen((_) {
        if (mounted) setState(() {});
        unawaited(_loadZones(svc));
      }),
    ]);
    unawaited(_loadZones(svc));
  }

  void _onHostChanged(EmbyViewHostSnapshot next) {
    final wasConnected = _lastGamepadConnected;
    final becamePrimary = !_hostSnapshot.gamepadPrimary && next.gamepadPrimary;
    _lastGamepadConnected = next.gamepadConnected;
    _hostSnapshot = next;
    if (!mounted) return;
    if (next.gamepadPrimary && wasConnected && !next.gamepadConnected) {
      if (!EvPlayer.isOpening && ModalRoute.of(context)?.isCurrent != false) {
        _showDisconnectToast();
      }
    } else if (next.gamepadConnected && _disconnectToastVisible) {
      _dismissDisconnectToast();
    }
    if (becamePrimary) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGamepadGuide());
    }
    setState(() {});
  }

  void _showDisconnectToast() {
    _disconnectToastTimer?.cancel();
    if (mounted) setState(() => _disconnectToastVisible = true);
    _disconnectToastTimer = Timer(const Duration(seconds: 5), _dismissDisconnectToast);
  }

  void _dismissDisconnectToast() {
    _disconnectToastTimer?.cancel();
    _disconnectToastTimer = null;
    if (mounted && _disconnectToastVisible) {
      setState(() => _disconnectToastVisible = false);
    }
  }

  void _showBackConfirm() {
    _backConfirmTimer?.cancel();
    _nav.setTopBarHidden(false);
    if (mounted) setState(() => _backConfirmVisible = true);
    if (_nav.current.showsTopBar) {
      if (_topBarKey.currentState != null) {
        _topBarKey.currentState!.focusActiveTab();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _nav.current.showsTopBar && _backConfirmVisible) {
            _topBarKey.currentState?.focusActiveTab();
          }
        });
      }
    }
    _backConfirmTimer = Timer(const Duration(seconds: 3), _dismissBackConfirm);
  }

  void _dismissBackConfirm() {
    _backConfirmTimer?.cancel();
    _backConfirmTimer = null;
    if (_qaBackConfirmPinned) return;
    if (mounted && _backConfirmVisible) {
      setState(() => _backConfirmVisible = false);
    }
  }

  /// Opens the E2 gamepad guide modal (used on first launch and from Settings → About).
  void openGamepadGuide({bool markSeenOnClose = true}) {
    if (!mounted || _gamepadGuideOpen) return;
    _dismissBackConfirm();
    final opener = FocusManager.instance.primaryFocus;
    setState(() {
      _gamepadGuideToken = _nav.openModal(
        openerFocus: opener,
        onClose: () {
          if (mounted && _gamepadGuideToken != null) {
            setState(() => _gamepadGuideToken = null);
            if (markSeenOnClose) _markGamepadGuideSeen();
          }
        },
      );
    });
  }

  void _closeGamepadGuide({bool markSeen = true}) {
    if (_qaGamepadGuidePinned) {
      setState(() {
        _qaGamepadGuidePinned = false;
        _qaGamepadGuideProfile = null;
      });
    }
    final token = _gamepadGuideToken;
    if (token != null) {
      setState(() => _gamepadGuideToken = null);
      _nav.closeModal(token: token, restoreFocus: true);
      if (markSeen) _markGamepadGuideSeen();
    }
  }

  void _markGamepadGuideSeen() {
    final current = widget.services.preferences.current;
    if (!current.gamepadGuideSeen) {
      unawaited(widget.services.preferences.update(current.copyWith(gamepadGuideSeen: true)));
    }
  }

  void _maybeShowGamepadGuide() {
    if (!mounted || _gamepadGuideOpen || _autoGuideAttempted || _saverActive || _avatarOpen) return;
    if (_nav.current is! EvTvHomeRoute) return;
    if (widget.services.host?.gamepadPrimary != true) return;
    if (widget.services.preferences.current.gamepadGuideSeen) return;
    final qaRun = EvTvQa.current.value;
    if (qaRun != null && !qaRun.ended && qaRun.launch.caseId != 'e2-pad-guide') return;
    _autoGuideAttempted = true;
    openGamepadGuide(markSeenOnClose: true);
  }

  /// Activates or clears the E1 back-confirm capsule for visual-only QA presets (`e1-back-confirm`).
  void setQaBackConfirmActive(bool active, {String? launcherName, EvGamepadProfile profile = EvGamepadProfile.ds5}) {
    if (!mounted) return;
    _backConfirmTimer?.cancel();
    _backConfirmTimer = null;
    if (active) {
      _nav.setTopBarHidden(false);
      setState(() {
        _qaBackConfirmPinned = true;
        _backConfirmVisible = true;
        _qaBackConfirmLauncher = launcherName;
        _qaBackConfirmProfile = profile;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _nav.current.showsTopBar && _qaBackConfirmPinned) {
          _topBarKey.currentState?.focusActiveTab();
        }
      });
    } else if (_qaBackConfirmPinned) {
      setState(() {
        _qaBackConfirmPinned = false;
        _backConfirmVisible = false;
        _qaBackConfirmLauncher = null;
        _qaBackConfirmProfile = null;
      });
    }
  }

  /// Activates or clears the E2 gamepad guide modal for visual-only QA presets (`e2-pad-guide`).
  void setQaGamepadGuideActive(bool active, {EvGamepadProfile profile = EvGamepadProfile.ds5}) {
    if (!mounted) return;
    if (active) {
      _dismissBackConfirm();
      setState(() {
        _qaGamepadGuidePinned = true;
        _qaGamepadGuideProfile = profile;
      });
      if (_gamepadGuideToken == null) {
        final opener = FocusManager.instance.primaryFocus;
        setState(() {
          _gamepadGuideToken = _nav.openModal(
            openerFocus: opener,
            onClose: () {
              if (mounted) {
                setState(() {
                  _gamepadGuideToken = null;
                  _qaGamepadGuidePinned = false;
                  _qaGamepadGuideProfile = null;
                });
              }
            },
          );
        });
      }
    } else if (_qaGamepadGuidePinned) {
      _closeGamepadGuide(markSeen: false);
    }
  }

  Future<void> _loadZones(EmbyViewServices svc) async {
    final data = svc.data;
    if (data == null) return;
    final token = ++_zonesToken;
    try { final loaded = await data.zones(); if (mounted && token == _zonesToken) _nav.setZones(loaded); } catch (_) {}
  }

  void _onNavChanged() {
    final routeChanged = _lastTopId != _nav.currentEntry.id;
    if (routeChanged) {
      _lastTopId = _nav.currentEntry.id;
      _hold.resetHold();
      unawaited(widget.services.immersion?.stop());
    }
    if (_backConfirmVisible && !_qaBackConfirmPinned && (routeChanged || _nav.hasOpenModal)) {
      _dismissBackConfirm();
    }
    final stack = _nav.stack;
    for (var i = 0; i < stack.length - _maxKeptAliveLayers; i++) {
      stack[i]..savedFocus = null..lastContentFocus = null;
    }
    if (mounted) {
      setState(() {});
      if (routeChanged && _nav.current is EvTvHomeRoute) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowGamepadGuide());
      }
    }
  }

  void _onFocusChanged() {
    if (!mounted || _saverActive || _avatarOpen || _gamepadGuideOpen) return;
    final p = FocusManager.instance.primaryFocus, entry = _nav.currentEntry;
    if (p != null && p != entry.scopeNode && entry.scopeNode.hasFocus) _nav.recordContentFocus(entry.id, p);
  }

  /// Activates or clears the screensaver overlay for visual-only QA presets (`b15-saver`).
  void setQaScreensaverActive(bool active) {
    if (!mounted || _saverActive == active) return;
    if (active) {
      _preSaverFocus = FocusManager.instance.primaryFocus;
      unawaited(widget.services.immersion?.stop());
      setState(() => _saverActive = true);
    } else {
      _wakeSaver(notifyIdle: false);
    }
  }

  void _wakeSaver({bool notifyIdle = true}) {
    if (!_saverActive) return;
    final restore = _preSaverFocus; _preSaverFocus = null;
    if (notifyIdle) widget.services.idle?.activity();
    setState(() => _saverActive = false);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) evTvFocusUsable(restore) ? restore!.requestFocus() : _focusContent(); });
  }

  bool _onHardwareKey(KeyEvent e) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (_saverActive) { if (e is KeyDownEvent || e is KeyRepeatEvent) _wakeSaver(); return true; }
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.services.idle?.activity();
    if (e is KeyDownEvent && _disconnectToastVisible) {
      _dismissDisconnectToast();
    }
    if (e is KeyDownEvent && _backConfirmVisible && !_qaBackConfirmPinned &&
        !EvTvGamepadMapper.isBackEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused())) {
      _dismissBackConfirm();
    }
    _hold.handleKeyEvent(e);
    if (FocusManager.instance.primaryFocus == null && EvTvGamepadMapper.isBackEvent(e, isEditingText: false)) {
      handleBack(); return true;
    }
    return false;
  }

  KeyEventResult _onLateKey(KeyEvent e) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return KeyEventResult.ignored;
    if (EvTvGamepadMapper.isBackEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused())) {
      handleBack(); return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Unwinds screensaver, avatar menu, modal overlays, page-local back, or the TV route stack.
  bool handleBack() {
    if (_saverActive) {
      _wakeSaver();
      return true;
    }
    widget.services.idle?.activity();
    if (_avatarOpen) {
      _closeAvatar(restoreFocus: true);
      return true;
    }
    if (_nav.handleBack()) return true;
    final host = widget.services.host;
    if (host != null && host.exitsToLauncher) {
      if (_backConfirmVisible && !_qaBackConfirmPinned) {
        _dismissBackConfirm();
        unawaited(host.exit());
        return true;
      }
      _showBackConfirm();
      return true;
    }
    return false;
  }

  void _focusContent() {
    final e = _nav.currentEntry;
    if (evTvFocusUsable(e.lastContentFocus)) { e.lastContentFocus!.requestFocus(); }
    else if (e.scopeNode.canRequestFocus) { e.scopeNode.requestFocus(); }
  }

  void _closeAvatar({bool restoreFocus = true}) {
    final token = _avatarToken;
    if (token == null) return;
    setState(() => _avatarToken = null);
    _nav.closeModal(token: token, restoreFocus: restoreFocus);
  }

  void _onTopTab(String id) {
    if (id == 'home') { _nav.selectTopTab(const EvTvHomeRoute()); return; }
    if (id == 'search') { _nav.selectTopTab(const EvTvSearchRoute()); return; }
    final z = _nav.zones.where((z) => z.id == id).firstOrNull;
    _nav.selectTopTab(EvTvZoneRoute(id, title: z?.name));
  }

  Widget _buildPage(BuildContext ctx, EvTvRoute r) {
    final s = widget.slots;
    Widget empty(String t, [String d = '']) => EvTvEmptyState(title: t, description: d);
    return switch (r) {
      EvTvHomeRoute() => s.home?.call(ctx, r) ?? empty('首页'),
      EvTvZoneRoute() => s.zone?.call(ctx, r) ?? empty(r.title ?? r.zoneId),
      EvTvWallRoute() => s.wall?.call(ctx, r) ?? empty(r.title ?? '分区'),
      EvTvDetailRoute() => s.detail?.call(ctx, r) ?? empty('详情', r.itemId),
      EvTvCollectionRoute() => s.collection?.call(ctx, r) ?? empty('合集', r.collectionId),
      EvTvPersonRoute() => s.person?.call(ctx, r) ?? empty(r.name ?? '人物', r.personId),
      EvTvSearchRoute() => s.search?.call(ctx, r) ?? empty('语音搜索'),
      EvTvSettingsRoute() => s.settings?.call(ctx, r) ?? empty('设置'),
      EvTvUsersRoute() => s.users?.call(ctx, r) ?? empty('切换用户'),
      EvTvLoginRoute() => s.login?.call(ctx, r) ?? empty('登录'),
      EvTvVocabRoute() => s.vocab?.call(ctx, r) ?? empty('生词本'),
    };
  }

  @override
  void dispose() {
    _backConfirmTimer?.cancel();
    _disconnectToastTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    FocusManager.instance
      ..removeListener(_onFocusChanged)
      ..removeLateKeyEventHandler(_onLateKey);
    unawaited(widget.services.immersion?.stop());
    for (final s in _subs) { unawaited(s.cancel()); }
    _nav.removeListener(_onNavChanged);
    if (widget.navController == null) _nav.dispose();
    if (widget.holdScrollController == null) _hold.dispose();
    _capsuleNode.dispose(); _avatarNode.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) => EvTvHoldScrollScope(
    controller: _hold,
    child: EvTvScope(
      services: widget.services, nav: _nav, holdScroll: _hold,
      requestTopBarFocus: () {
        if (!_nav.current.showsTopBar) return;
        if (_nav.topBarHidden) {
          _nav.setTopBarHidden(false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _nav.current.showsTopBar) _topBarKey.currentState?.focusActiveTab();
          });
        } else {
          _topBarKey.currentState?.focusActiveTab();
        }
      },
      reportActivity: () => widget.services.idle?.activity(),
      child: PopScope(
        canPop: false, onPopInvokedWithResult: (didPop, _) { if (!didPop) handleBack(); },
        child: Listener(
          behavior: HitTestBehavior.translucent, onPointerDown: (_) => _saverActive ? _wakeSaver() : widget.services.idle?.activity(),
          child: EvTvReturnArtworkGate(
            deferred: _nav.returnArtworkDeferred,
            child: EvThemeScope(preferences: widget.services.preferences, clock: widget.themeClock, child: Builder(builder: _buildBody)),
          ),
        ),
      ),
    ),
  );

  Widget _buildBody(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), stack = _nav.stack, top = stack.last;
    final startIdx = stack.length > _maxKeptAliveLayers ? stack.length - _maxKeptAliveLayers : 0;
    final capsule = widget.slots.themeCapsule?.call(context, _capsuleNode);
    final topBarActions = _nav.currentTopBarActions;
    final showBackButton = _nav.canPop && top.route.showsTopBar && top.route is! EvTvHomeRoute;
    final topBarOnImage = top.route is EvTvHomeRoute || top.route is EvTvZoneRoute;
    final navStyle = widget.services.preferences.current.navigation;
    return ColoredBox(color: theme.bg, child: Stack(fit: StackFit.expand, children: [
      for (var i = startIdx; i < stack.length; i++) () {
        final isTop = i == stack.length - 1, active = isTop && !_avatarOpen && !_saverActive && !_gamepadGuideOpen;
        return Offstage(key: ValueKey('ev_tv_layer_${stack[i].id}_${stack[i].route.routeKey}'), offstage: !isTop,
          child: RepaintBoundary(child: TickerMode(enabled: isTop && !_saverActive, child: AnimatedOpacity(
            key: ValueKey('ev_tv_shell_content_opacity_${stack[i].id}'),
            opacity: (isTop && _backConfirmVisible) ? 0.55 : 1.0,
            duration: EvDurations.fast,
            curve: EvCurves.out,
            child: FocusScope(
              node: stack[i].scopeNode, canRequestFocus: active, descendantsAreFocusable: active, child: _buildPage(context, stack[i].route),
            ),
          ))));
      }(),
      if (top.route.showsTopBar) Positioned(
        left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.dp(44),
        child: RepaintBoundary(
          child: ValueListenableBuilder<bool>(
            valueListenable: _nav.topBarHiddenListenable,
            builder: (_, hidden, _) => IgnorePointer(
              ignoring: hidden,
              child: EvTvVisibilityFade(
                key: const Key('ev_tv_topbar_visibility'),
                visible: !hidden,
                duration: EvDurations.fast,
                curve: EvCurves.out,
                child: Focus(
                  skipTraversal: true,
                  canRequestFocus: false,
                  descendantsAreFocusable: !_avatarOpen && !_saverActive && !_gamepadGuideOpen && !hidden,
                  child: EvTvTopBar(
                    key: _topBarKey,
                    zones: _nav.zones,
                    activeTabId: top.route.topTabId,
                    profile: _account.current,
                    forceLit: _avatarOpen || _backConfirmVisible,
                    navigationStyle: navStyle,
                    showBackButton: showBackButton,
                    onBackPressed: handleBack,
                    topBarActions: topBarActions.actions,
                    topBarActionFocusNodes: topBarActions.focusNodes,
                    onImage: topBarOnImage,
                    themeCapsule: capsule,
                    themeCapsuleFocusNode: capsule != null ? _capsuleNode : null,
                    avatarFocusNode: _avatarNode,
                    onTabSelected: _onTopTab,
                    onExitBottom: _focusContent,
                    onActivity: () => widget.services.idle?.activity(),
                    onAvatarPressed: () {
                      if (!_avatarOpen) {
                        _dismissBackConfirm();
                        setState(() => _avatarToken = _nav.openModal(
                          openerFocus: _avatarNode,
                          onClose: () { if (mounted && _avatarOpen) setState(() => _avatarToken = null); },
                        ));
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (_backConfirmVisible && !_saverActive) Positioned(
        left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.px4k(270),
        child: IgnorePointer(
          child: Center(
            child: EvTvBackConfirmCapsule(
              profile: _qaBackConfirmProfile ?? _hostSnapshot.gamepadProfile,
              launcherName: _qaBackConfirmPinned ? _qaBackConfirmLauncher : _hostSnapshot.launcherName,
            ),
          ),
        ),
      ),
      if (_notice != null && !_saverActive) Positioned(
        left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.dp(120),
        child: Center(child: EvTvConnectionBanner(event: _notice!, onDismiss: () { if (mounted) setState(() => _notice = null); })),
      ),
      Positioned(
        left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.px4k(270),
        child: IgnorePointer(
          child: Center(
            child: EvTvGamepadDisconnectToast(
              key: const Key('ev_tv_shell_gamepad_disconnect_toast'),
              visible: _disconnectToastVisible && !_saverActive,
              subtitle: '键盘也能操作',
            ),
          ),
        ),
      ),
      if (_avatarOpen && !_saverActive) ...[
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _closeAvatar(restoreFocus: true), child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.28)))),
        Positioned(right: scale.safeHorizontal, top: scale.dp(118), child: EvTvAvatarMenu(
          accounts: widget.services.accounts,
          preferences: widget.services.preferences,
          learning: widget.services.learning,
          voice: widget.services.voice,
          onActivity: () => widget.services.idle?.activity(),
          onDismiss: () => _closeAvatar(restoreFocus: true),
          onProfileSwitched: (_) => _closeAvatar(restoreFocus: false),
          onSwitchUser: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvUsersRoute(), preferContentFocus: true); },
          onOpenVocab: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvVocabRoute(), preferContentFocus: true); },
          onOpenZones: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvSettingsRoute(initialSection: 'zones'), preferContentFocus: true); },
          onOpenSettings: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvSettingsRoute(), preferContentFocus: true); },
          onSignOut: () { _closeAvatar(restoreFocus: false); widget.onSignOut != null ? widget.onSignOut!() : unawaited(widget.services.accounts.signOut()); },
        )),
      ],
      if (_gamepadGuideOpen && !_saverActive) Positioned.fill(
        child: EvTvGamepadGuideModal(
          profile: _qaGamepadGuideProfile ?? _hostSnapshot.gamepadProfile,
          onActivity: () => widget.services.idle?.activity(),
          onDismiss: () => _closeGamepadGuide(markSeen: !_qaGamepadGuidePinned),
        ),
      ),
      if (_saverActive) Positioned.fill(
        key: const Key('ev_tv_screensaver_overlay'),
        child: widget.slots.screensaver?.call(context, _wakeSaver) ??
            ColoredBox(color: const Color(0xFF000000), child: Center(child: Text('EmbyView', style: theme.displayStyle(scale.display(64), color: const Color(0xFFFFFFFF))))),
      ),
    ]));
  }
}
