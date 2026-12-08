import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_artwork.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_avatar_menu.dart';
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
    this.shellLogic, this.saverLogic,
    this.initialRoute = const EvTvHomeRoute(), this.themeClock = DateTime.now, this.onSignOut,
  });

  final EmbyViewServices services;
  final EvTvShellSlots slots;
  final EvTvNavController? navController;
  final EvTvHoldScrollController? holdScrollController;
  final ShellLogic? shellLogic;
  final ShellSaverLogic? saverLogic;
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

  late final EvTvNavController _nav = widget.navController ?? EvTvNavController(initialRoute: widget.initialRoute, idle: widget.services.idle);
  late final EvTvHoldScrollController _hold = widget.holdScrollController ?? EvTvHoldScrollController();
  late ShellLogic _shellLogic;
  late bool _ownsShellLogic;
  late ShellSaverLogic _saverLogic;
  late bool _ownsSaverLogic;
  List<ZoneTile> _lastZones = const [];
  AccountPhase? _lastAccountPhase;
  Object? _avatarToken;
  bool _qaSaverActive = false;
  bool _wasLogicSaverActive = false;
  FocusNode? _preSaverFocus;
  late int _lastTopId = _nav.currentEntry.id;

  bool get _avatarOpen => _avatarToken != null;
  bool get _saverActive => _qaSaverActive || _saverLogic.state.active;

  @override
  void initState() {
    super.initState();
    EvTvScale.configureImageCache();
    _nav..attachIdle(widget.services.idle)..addListener(_onNavChanged);
    _attachLogics(initial: true);
    FocusManager.instance
      ..addListener(_onFocusChanged)
      ..addLateKeyEventHandler(_onLateKey);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didUpdateWidget(EvTvShellHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sessionChanged = oldWidget.services.sessionId != widget.services.sessionId;
    final servicesChanged = !identical(oldWidget.services, widget.services);
    final logicChanged = !identical(oldWidget.shellLogic, widget.shellLogic) ||
        !identical(oldWidget.saverLogic, widget.saverLogic);
    if (sessionChanged) {
      unawaited(oldWidget.services.immersion?.stop());
      _avatarToken = null; _qaSaverActive = false; _wasLogicSaverActive = false; _preSaverFocus = null;
      _nav..attachIdle(widget.services.idle)..resetForAccountSwitch(initial: widget.initialRoute);
      _attachLogics(initial: false);
    } else if (servicesChanged || logicChanged) {
      _nav.attachIdle(widget.services.idle);
      _attachLogics(initial: false);
    }
  }

  void _attachLogics({required bool initial}) {
    if (!initial) {
      _shellLogic.removeListener(_onShellLogicChanged);
      if (_ownsShellLogic) _shellLogic.dispose();
      _saverLogic.removeListener(_onSaverLogicChanged);
      if (_ownsSaverLogic) _saverLogic.dispose();
    }
    _ownsShellLogic = widget.shellLogic == null;
    _shellLogic = widget.shellLogic ?? ShellLogic(services: widget.services);
    _ownsSaverLogic = widget.saverLogic == null;
    _saverLogic = widget.saverLogic ?? ShellSaverLogic(services: widget.services);
    _lastAccountPhase = _shellLogic.state.account.phase;
    _lastZones = _shellLogic.state.zones;
    _wasLogicSaverActive = _saverLogic.state.active;
    if (_lastZones.isNotEmpty) {
      _nav.setZones(_lastZones);
    }
    _shellLogic.addListener(_onShellLogicChanged);
    _saverLogic.addListener(_onSaverLogicChanged);
    unawaited(_shellLogic.loadZones());
  }

  void _onShellLogicChanged() {
    if (!mounted) return;
    final state = _shellLogic.state;
    final phase = state.account.phase;
    if (phase != _lastAccountPhase) {
      _lastAccountPhase = phase;
      if (phase == AccountPhase.switching ||
          phase == AccountPhase.signedOut ||
          phase == AccountPhase.choosing) {
        unawaited(widget.services.immersion?.stop());
      }
    }
    if (!listEquals(_lastZones, state.zones)) {
      _lastZones = state.zones;
      _nav.setZones(state.zones);
    }
    setState(() {});
  }

  void _onSaverLogicChanged() {
    if (!mounted) return;
    final active = _saverLogic.state.active;
    if (active && !_wasLogicSaverActive) {
      _wasLogicSaverActive = true;
      if (!_qaSaverActive) {
        _preSaverFocus = FocusManager.instance.primaryFocus;
      }
      setState(() {});
    } else if (!active && _wasLogicSaverActive) {
      _wasLogicSaverActive = false;
      if (!_qaSaverActive) {
        final restore = _preSaverFocus;
        _preSaverFocus = null;
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) evTvFocusUsable(restore) ? restore!.requestFocus() : _focusContent();
        });
      } else {
        setState(() {});
      }
    }
  }

  void _onNavChanged() {
    if (_lastTopId != _nav.currentEntry.id) { _lastTopId = _nav.currentEntry.id; _hold.resetHold(); unawaited(widget.services.immersion?.stop()); }
    final stack = _nav.stack;
    for (var i = 0; i < stack.length - _maxKeptAliveLayers; i++) {
      stack[i]..savedFocus = null..lastContentFocus = null;
    }
    if (mounted) setState(() {});
  }

  void _onFocusChanged() {
    if (!mounted || _saverActive || _avatarOpen) return;
    final p = FocusManager.instance.primaryFocus, entry = _nav.currentEntry;
    if (p != null && p != entry.scopeNode && entry.scopeNode.hasFocus) _nav.recordContentFocus(entry.id, p);
  }

  /// Activates or clears the screensaver overlay for visual-only QA presets (`b15-saver`).
  void setQaScreensaverActive(bool active) {
    if (!mounted || _qaSaverActive == active) return;
    if (active) {
      if (!_saverActive) {
        _preSaverFocus = FocusManager.instance.primaryFocus;
        unawaited(widget.services.immersion?.stop());
      }
      _qaSaverActive = true;
      unawaited(_saverLogic.load());
      setState(() {});
    } else {
      _wakeSaver(notifyIdle: false);
    }
  }

  void _wakeSaver({bool notifyIdle = true}) {
    if (!_saverActive) return;
    final restore = _preSaverFocus; _preSaverFocus = null;
    _qaSaverActive = false;
    _wasLogicSaverActive = false;
    if (_saverLogic.state.active) {
      _saverLogic.wake(notifyIdle: notifyIdle);
    } else if (notifyIdle) {
      _saverLogic.activity();
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) evTvFocusUsable(restore) ? restore!.requestFocus() : _focusContent(); });
  }

  bool _onHardwareKey(KeyEvent e) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (_saverActive) { if (e is KeyDownEvent || e is KeyRepeatEvent) _wakeSaver(); return true; }
    if (e is KeyDownEvent || e is KeyRepeatEvent) _saverLogic.activity();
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
    _saverLogic.activity();
    if (_avatarOpen) {
      _closeAvatar(restoreFocus: true);
      return true;
    }
    return _nav.handleBack();
  }

  void _focusContent() {
    final e = _nav.currentEntry;
    if (evTvFocusUsable(e.lastContentFocus)) { e.lastContentFocus!.requestFocus(); }
    else if (e.scopeNode.canRequestFocus) { e.scopeNode.requestFocus(); }
  }

  void _closeAvatar({bool restoreFocus = true}) {
    final token = _avatarToken;
    if (token == null) return;
    _shellLogic.cancelPassword();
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
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    FocusManager.instance
      ..removeListener(_onFocusChanged)
      ..removeLateKeyEventHandler(_onLateKey);
    unawaited(widget.services.immersion?.stop());
    _shellLogic.removeListener(_onShellLogicChanged);
    if (_ownsShellLogic) _shellLogic.dispose();
    _saverLogic.removeListener(_onSaverLogicChanged);
    if (_ownsSaverLogic) _saverLogic.dispose();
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
      reportActivity: () => _saverLogic.activity(),
      child: PopScope(
        canPop: false, onPopInvokedWithResult: (didPop, _) { if (!didPop) handleBack(); },
        child: Listener(
          behavior: HitTestBehavior.translucent, onPointerDown: (_) => _saverActive ? _wakeSaver() : _saverLogic.activity(),
          child: EvTvReturnArtworkGate(
            deferred: _nav.returnArtworkDeferred,
            child: EvThemeScope(
              preferences: widget.services.preferences,
              clock: widget.themeClock,
              child: EvIconStrokeScope(
                strokeScale: EvTvScale.iconStrokeScale,
                child: Builder(builder: _buildBody),
              ),
            ),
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
    final navStyle = _shellLogic.state.preferences.navigation;
    final notice = _shellLogic.state.notice;
    return ColoredBox(color: theme.bg, child: Stack(fit: StackFit.expand, children: [
      for (var i = startIdx; i < stack.length; i++) () {
        final isTop = i == stack.length - 1, active = isTop && !_avatarOpen && !_saverActive;
        return Offstage(key: ValueKey('ev_tv_layer_${stack[i].id}_${stack[i].route.routeKey}'), offstage: !isTop,
          child: RepaintBoundary(child: TickerMode(enabled: isTop && !_saverActive, child: FocusScope(
            node: stack[i].scopeNode, canRequestFocus: active, descendantsAreFocusable: active, child: _buildPage(context, stack[i].route),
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
                  descendantsAreFocusable: !_avatarOpen && !_saverActive && !hidden,
                  child: EvTvTopBar(
                    key: _topBarKey,
                    zones: _nav.zones,
                    activeTabId: top.route.topTabId,
                    profile: _shellLogic.state.account.current,
                    forceLit: _avatarOpen,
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
                    onActivity: () => _saverLogic.activity(),
                    onAvatarPressed: () {
                      if (!_avatarOpen) {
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
      if (notice != null && !_saverActive) Positioned(
        left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.dp(120),
        child: Center(child: EvTvConnectionBanner(event: notice, onDismiss: _shellLogic.dismissNotice)),
      ),
      if (_avatarOpen && !_saverActive) ...[
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _closeAvatar(restoreFocus: true), child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.28)))),
        Positioned(right: scale.safeHorizontal, top: scale.dp(118), child: EvTvAvatarMenu(
          logic: _shellLogic,
          preferences: widget.services.preferences,
          voice: widget.services.voice,
          onActivity: () => _saverLogic.activity(),
          onDismiss: () => _closeAvatar(restoreFocus: true),
          onProfileSwitched: (_) => _closeAvatar(restoreFocus: false),
          onSwitchUser: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvUsersRoute(), preferContentFocus: true); },
          onOpenVocab: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvVocabRoute(), preferContentFocus: true); },
          onOpenZones: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvSettingsRoute(initialSection: 'zones'), preferContentFocus: true); },
          onOpenSettings: () { _closeAvatar(restoreFocus: false); _nav.push(const EvTvSettingsRoute(), preferContentFocus: true); },
          onSignOut: () { _closeAvatar(restoreFocus: false); widget.onSignOut != null ? widget.onSignOut!() : unawaited(_shellLogic.signOut()); },
        )),
      ],
      if (_saverActive) Positioned.fill(
        key: const Key('ev_tv_screensaver_overlay'),
        child: widget.slots.screensaver?.call(context, _wakeSaver) ??
            ColoredBox(color: const Color(0xFF000000), child: Center(child: Text('EmbyView', style: theme.displayStyle(scale.display(64), color: const Color(0xFFFFFFFF))))),
      ),
    ]));
  }
}
