import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_root.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';
import 'package:moonfin/embyview/ui/shelf/ev_card.dart';
import 'package:moonfin/embyview/ui/shell/ev_avatar_menu.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/ui/shell/ev_notice_capsule.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/shell/ev_screensaver.dart';
import 'package:moonfin/embyview/ui/shell/ev_shortcuts_overlay.dart';
import 'package:moonfin/embyview/ui/shell/ev_side_rail.dart';
import 'package:moonfin/embyview/ui/shell/ev_top_bar.dart';
import 'package:moonfin/embyview/ui/shell/ev_zone_hint_toast.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Frameless macOS window shell hosting the single app-wide [EvStage] and
/// [Immersion], [EvThemeScope], [EvScope], animated view transitions,
/// [EvTopBar], avatar menu popover, and spatial directional focus navigation.
class EvShell extends StatefulWidget {
  const EvShell({
    super.key, required this.services, this.initialDestination, this.controller,
    this.navLogic,
    this.stage, this.immersion, this.focusScopeNode,
    this.homeBuilder, this.zoneBuilder, this.wallBuilder,
    this.configureWindow = true, this.onConfigureWindow, this.windowDragBuilder,
    this.enableStageMotion = true, this.renderGlobalOverlays = true,
    this.renderRail = true,
    this.isAndroidTv = false,
    this.previewZoneHint,
    this.screensaverClock = DateTime.now,
    this.screensaverCycleDuration = EvDurations.heroCycle,
  });

  final EmbyViewServices services;
  final EvShellDestination? initialDestination;
  final EvShellController? controller;
  final NavLogic? navLogic;
  final EvStageController? stage;
  final Immersion? immersion;
  final FocusScopeNode? focusScopeNode;
  final WidgetBuilder? homeBuilder;
  final Widget Function(BuildContext context, String zoneId)? zoneBuilder;
  final Widget Function(BuildContext context, WallQuery query, String? title)? wallBuilder;
  final bool configureWindow, enableStageMotion, renderGlobalOverlays, renderRail, isAndroidTv;
  final NavZoneHint? previewZoneHint;
  final FutureOr<void> Function()? onConfigureWindow;
  final WidgetBuilder? windowDragBuilder;
  final DateTime Function() screensaverClock;
  final Duration screensaverCycleDuration;

  @override
  State<EvShell> createState() => _EvShellState();
}

class _EvShellState extends State<EvShell> {
  late EvStageController _stage;
  late Immersion _immersion;
  late bool _ownsStage, _ownsImmersion;
  late EvShellController _shell;
  late bool _ownsShell;
  NavLogic? _nav;
  bool _ownsNav = false;
  bool _syncingNav = false;
  List<NavDestination> _lastNavStack = const [];
  final ValueNotifier<int> _railWake = ValueNotifier<int>(0);
  final ValueNotifier<int> _menuSignal = ValueNotifier<int>(0);
  late EvShellDestination _lastDestination;
  late List<ZoneTile> _lastZones;
  late bool _lastHasVisibleLibraries;
  late bool _lastShortcutsOpen;
  EvNoticeState? _lastNotice;

  ShellLogic? _logic;
  Object? _menuToken;
  late LocalPreferences _lastPrefs;
  List<ZoneTile> _lastLogicZones = const [];
  ConnectionNoticeEvent? _lastLogicNotice;
  bool _pendingForcedZonesSync = false;
  bool _avatarMenuOpen = false;
  bool _avatarMenuClosing = false;
  Rect? _avatarMenuAnchor;
  Object? _avatarModalToken;

  late FocusScopeNode _shellScope;
  late bool _ownsShellScope;
  final _menuScope = FocusScopeNode(debugLabel: 'ev_avatar_menu_scope');

  void _bindStage() {
    _ownsImmersion = widget.immersion == null;
    _ownsStage = widget.stage == null && widget.immersion == null;
    _stage = widget.stage ?? widget.immersion?.stage ?? EvStageController();
    _immersion = widget.immersion ?? Immersion(stage: _stage, services: widget.services);
  }

  void _ensureInitialFocus() {
    if (!mounted || _avatarMenuOpen) return;
    if (_nav?.state.railMode == NavRailMode.expanded) return;
    if (_shellScope.hasFocus || !_shellScope.canRequestFocus) return;
    if (_shellScope.ancestors.any((a) => !a.descendantsAreFocusable)) return;
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || _shellScope.ancestors.contains(primary)) {
      _shellScope.requestFocus();
    }
  }

  void _restoreShellFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _avatarMenuOpen || _shell.shortcutsOpen) return;
      if (_nav?.state.railMode == NavRailMode.expanded) return;
      if (!_shellScope.hasFocus && _shellScope.canRequestFocus) {
        _shellScope.requestFocus();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _ownsShellScope = widget.focusScopeNode == null;
    _shellScope = widget.focusScopeNode ?? FocusScopeNode(debugLabel: 'ev_shell_scope');
    _bindStage();
    _ownsShell = widget.controller == null;
    _shell = widget.controller ?? EvShellController(initial: widget.initialDestination ?? const EvHomeDestination());
    _lastDestination = _shell.current;
    _lastZones = _shell.zones;
    _lastHasVisibleLibraries = _shell.hasVisibleLibraries;
    _lastShortcutsOpen = _shell.shortcutsOpen;
    _lastNotice = _shell.notice;
    _shell.onOpenAvatarMenu = _openMenuFromAnchor;
    _shell.onCloseAvatarMenu = _closeMenuIfOpen;
    _attachServices(widget.services, initial: true);
    _attachNav(widget.services);
    _scheduleStageSyncForDestination(_lastDestination, allowSync: _ownsStage);
    _shell.addListener(_onShellChanged);
    if (widget.renderGlobalOverlays) {
      HardwareKeyboard.instance.addHandler(_onHardwareKey);
      _menuToken = EvMenuChannel.instance.registerHandler(
        (action, _) => _handleLocalMenuAction(action),
      );
    }
    if (widget.configureWindow && widget.onConfigureWindow != null) {
      unawaited(() async { try { await widget.onConfigureWindow!(); } catch (_) {} }());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureInitialFocus());
  }

  @override
  void didUpdateWidget(EvShell old) {
    super.didUpdateWidget(old);
    if (old.focusScopeNode != widget.focusScopeNode) {
      if (_ownsShellScope) _shellScope.dispose();
      _ownsShellScope = widget.focusScopeNode == null;
      _shellScope = widget.focusScopeNode ?? FocusScopeNode(debugLabel: 'ev_shell_scope');
    }
    if (old.stage != widget.stage || old.immersion != widget.immersion) {
      if (_ownsImmersion) _immersion.dispose();
      if (_ownsStage) _stage.dispose();
      _bindStage();
    }
    if (old.controller != widget.controller) {
      _shell.removeListener(_onShellChanged);
      _shell.releaseModalBlock(_avatarModalToken);
      _avatarModalToken = null;
      if (identical(_shell.onOpenAvatarMenu, _openMenuFromAnchor)) {
        _shell.onOpenAvatarMenu = null;
      }
      if (identical(_shell.onCloseAvatarMenu, _closeMenuIfOpen)) {
        _shell.onCloseAvatarMenu = null;
      }
      if (_ownsShell) _shell.dispose();
      _ownsShell = widget.controller == null;
      _shell = widget.controller ?? EvShellController(initial: widget.initialDestination ?? const EvHomeDestination());
      _shell.onOpenAvatarMenu = _openMenuFromAnchor;
      _shell.onCloseAvatarMenu = _closeMenuIfOpen;
      if (_avatarMenuOpen) _avatarModalToken = _shell.acquireModalBlock();
      _lastDestination = _shell.current;
      _lastZones = _shell.zones;
      _lastHasVisibleLibraries = _shell.hasVisibleLibraries;
      _lastShortcutsOpen = _shell.shortcutsOpen;
      _lastNotice = _shell.notice;
      _scheduleStageSyncForDestination(_lastDestination, allowSync: false);
      _shell.addListener(_onShellChanged);
    }
    if (old.renderGlobalOverlays != widget.renderGlobalOverlays) {
      if (widget.renderGlobalOverlays) {
        HardwareKeyboard.instance.addHandler(_onHardwareKey);
        _menuToken ??= EvMenuChannel.instance.registerHandler(
          (action, _) => _handleLocalMenuAction(action),
        );
      } else {
        HardwareKeyboard.instance.removeHandler(_onHardwareKey);
        if (_menuToken != null) {
          EvMenuChannel.instance.unregisterHandler(_menuToken!);
          _menuToken = null;
        }
      }
      if (widget.renderGlobalOverlays) {
        _lastLogicNotice = _logic?.state.notice;
        if (_lastLogicNotice != null) {
          _shell.handleConnectionNotice(_lastLogicNotice!);
        }
      }
    }
    if (old.navLogic != widget.navLogic) {
      _attachNav(widget.services);
    }
    if (!identical(old.services, widget.services) || old.services.sessionId != widget.services.sessionId) {
      final next = widget.services;
      if (old.services.sessionId != next.sessionId) {
        _shell.clearHomeCache();
        _shell.hasVisibleLibraries = true;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) unawaited(_immersion.rebind(next)); });
      _attachServices(next, initial: false);
      if (old.services.sessionId != next.sessionId || _ownsNav) {
        _attachNav(next);
      }
    }
  }

  void _onLogicNavigate(ShellDestination dest, String? serverId) {
    if (!mounted) return;
    switch (dest) {
      case ShellDestination.users:
        _shell.onOpenUsers?.call();
      case ShellDestination.loginUsers:
        _shell.onSignedOutToUserPicker?.call();
      case ShellDestination.loginServer:
        _shell.onSwitchServer?.call();
      case ShellDestination.accountSettings:
        (_shell.onOpenServerSettings ?? _shell.onOpenSettings)?.call();
      case ShellDestination.home:
        _shell.goHome();
    }
  }

  static bool _zonesPrefsChanged(List<ZonePreference> prev, List<ZonePreference> next) =>
      prev.length != next.length ||
      Iterable.generate(prev.length).any((i) =>
          prev[i].id != next[i].id || prev[i].name != next[i].name ||
          prev[i].iconKey != next[i].iconKey || prev[i].colorSlot != next[i].colorSlot);

  void _attachServices(EmbyViewServices services, {required bool initial}) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    final logic = ShellLogic(services: services, onNavigate: _onLogicNavigate);
    _logic = logic;
    _lastPrefs = logic.state.preferences;
    _lastLogicZones = logic.state.zones;
    _lastLogicNotice = logic.state.notice;
    _pendingForcedZonesSync = !initial;
    logic.addListener(_onLogicChanged);
    if (widget.renderGlobalOverlays) {
      unawaited(EvMenuChannel.instance.syncShortcuts(_lastPrefs.shortcuts));
    }
    if (_shell.zones.isEmpty || !initial) {
      unawaited(logic.loadZones(force: !initial));
    }
  }

  void _attachNav(EmbyViewServices services) {
    _nav?.removeListener(_onNavChanged);
    if (_ownsNav) {
      if (identical(_shell.navLogic, _nav)) _shell.navLogic = null;
      _nav?.dispose();
    }
    _nav = null;
    _ownsNav = false;
    final supplied = widget.navLogic ?? _shell.navLogic;
    if (supplied != null) {
      _nav = supplied;
      _ownsNav = false;
    } else {
      final created = NavLogic.forServices(services, zones: _shell.zones);
      _seedNavFromShell(created);
      _nav = created;
      _ownsNav = true;
    }
    _shell.navLogic = _nav;
    _lastNavStack = _nav!.state.stack;
    _nav!.addListener(_onNavChanged);
  }

  static bool _isSameWallScope(WallScope a, WallScope b) => switch ((a, b)) {
    (ZoneWallScope(zoneId: final za), ZoneWallScope(zoneId: final zb)) => za == zb,
    (FavoritesWallScope(), FavoritesWallScope()) => true,
    (FeatureWallScope(feature: final fa), FeatureWallScope(feature: final fb)) => fa == fb,
    (GenreWallScope(genreId: final ga), GenreWallScope(genreId: final gb)) => ga == gb,
    (StudioWallScope(studioId: final sa), StudioWallScope(studioId: final sb)) => sa == sb,
    _ => false,
  };

  static bool _sameNavRouteStack(List<NavDestination> a, List<NavDestination> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.runtimeType != y.runtimeType) return false;
      final same = switch ((x, y)) {
        (NavHome(), NavHome()) => true,
        (NavZone(zoneId: final za), NavZone(zoneId: final zb)) => za == zb,
        (NavSearch(), NavSearch()) => true,
        (NavFavorites(), NavFavorites()) => true,
        (NavWall(query: final qa, title: final ta), NavWall(query: final qb, title: final tb)) =>
          _isSameWallScope(qa.scope, qb.scope) && ta == tb,
        (NavDetail(itemId: final da), NavDetail(itemId: final db)) => da == db,
        (NavCollection(collectionId: final ca), NavCollection(collectionId: final cb)) => ca == cb,
        (NavPerson(personId: final pa), NavPerson(personId: final pb)) => pa == pb,
        (NavPage(key: final ka), NavPage(key: final kb)) => ka == kb,
        _ => false,
      };
      if (!same) return false;
    }
    return true;
  }

  void _seedNavFromShell(NavLogic nav) {
    final stack = _shell.stack;
    if (stack.isEmpty) return;
    final first = stack.first;
    switch (first) {
      case EvHomeDestination():
        nav.selectChannel(const NavHome());
      case EvZoneDestination(:final zoneId):
        nav.selectChannel(NavZone(zoneId));
      case EvWallDestination(:final query, :final title):
        if (query.scope is FavoritesWallScope) {
          nav.selectChannel(NavFavorites(query: query));
        } else {
          nav.selectChannel(const NavHome());
          nav.push(NavWall(query, title: title));
        }
    }
    for (final dest in stack.skip(1)) {
      switch (dest) {
        case EvHomeDestination():
          nav.selectChannel(const NavHome());
        case EvZoneDestination(:final zoneId):
          nav.push(NavZone(zoneId));
        case EvWallDestination(:final query, :final title):
          if (query.scope is FavoritesWallScope) {
            nav.push(NavFavorites(query: query));
          } else {
            nav.push(NavWall(query, title: title));
          }
      }
    }
  }

  void _onNavChanged() {
    if (!mounted || _syncingNav || !widget.renderRail) return;
    final nav = _nav;
    if (nav == null) return;
    final stack = nav.state.stack;
    final stackChanged = !_sameNavRouteStack(_lastNavStack, stack);
    _lastNavStack = stack;
    if (stackChanged) {
      final mapped = <EvShellDestination>[];
      for (final d in stack) {
        switch (d) {
          case NavHome():
            mapped.add(const EvHomeDestination());
          case NavZone(:final zoneId):
            mapped.add(EvZoneDestination(zoneId));
          case NavFavorites(:final query):
            mapped.add(EvWallDestination(query, title: '收藏'));
          case NavWall(:final query, :final title):
            mapped.add(EvWallDestination(query, title: title));
          default:
            break;
        }
      }
      if (mapped.isNotEmpty) {
        _syncingNav = true;
        try {
          _shell.replaceStack(mapped);
        } finally {
          _syncingNav = false;
        }
      }
    }
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _wakeRail() {
    if (mounted) _railWake.value++;
  }

  void _onLogicChanged() {
    if (!mounted) return;
    final logic = _logic;
    if (logic == null) return;
    final state = logic.state;
    final nextPrefs = state.preferences;
    final prefsZonesChanged = _zonesPrefsChanged(_lastPrefs.zones, nextPrefs.zones);
    final shortcutsChanged = _lastPrefs.shortcuts != nextPrefs.shortcuts;
    if (prefsZonesChanged) {
      _pendingForcedZonesSync = true;
    }
    if (!listEquals(_lastLogicZones, state.zones) ||
        (_pendingForcedZonesSync && !prefsZonesChanged)) {
      _lastLogicZones = state.zones;
      _pendingForcedZonesSync = false;
      _shell.setZones(state.zones);
      _syncNavZones(_shell.zones);
    }
    if (widget.renderGlobalOverlays && state.notice != _lastLogicNotice) {
      _lastLogicNotice = state.notice;
      if (_lastLogicNotice == null) {
        _shell.dismissNotice();
      } else {
        _shell.handleConnectionNotice(_lastLogicNotice!);
      }
    }
    _lastPrefs = nextPrefs;
    if (shortcutsChanged && widget.renderGlobalOverlays) {
      unawaited(EvMenuChannel.instance.syncShortcuts(nextPrefs.shortcuts));
    }
    setState(() {});
  }

  void _scheduleStageSyncForDestination(EvShellDestination dest, {required bool allowSync}) {
    if (allowSync) {
      _syncStageForDestination(dest);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _shell.current == dest) _syncStageForDestination(dest);
    });
  }

  Color? _zoneAmbientColor(String zoneId) {
    final prefs = _logic!.state.preferences;
    int? slot;
    for (final z in _shell.zones) {
      if (z.id == zoneId) {
        slot = z.colorSlot;
        break;
      }
    }
    if (slot == null) {
      for (final z in prefs.zones) {
        if (z.id == zoneId) {
          slot = z.colorSlot;
          break;
        }
      }
    }
    if (slot == null) return null;
    final theme = prefs.theme == ThemeMode.paper ? EvTheme.paper : EvTheme.cinema;
    return theme.zoneColor(slot);
  }

  void _syncStageForDestination(EvShellDestination dest) {
    if (dest is EvWallDestination) {
      _immersion.onCardHoverEnd();
      _stage
        ..clearPreviewBackdrop()
        ..setMode(EvStageMode.ambient)
        ..setScrollProgress(0.0)
        ..setVeilLifted(false)
        ..setAmbientColor(null);
      return;
    }
    if (dest is EvZoneDestination) {
      _immersion.onCardHoverEnd();
      _stage
        ..clearPreviewBackdrop()
        ..setBaseBackdrop(null)
        ..setMode(EvStageMode.ambient)
        ..setScrollProgress(0.0)
        ..setVeilLifted(false)
        ..setAmbientColor(_zoneAmbientColor(dest.zoneId));
      return;
    }
    if (dest is EvHomeDestination) {
      _immersion.onCardHoverEnd();
      final cachedHome = _shell.homeCache.cachedHomeFor(widget.services);
      final cachedBackdrop = cachedHome?.recommendations.firstOrNull?.card.art.stage;
      _stage
        ..clearPreviewBackdrop()
        ..setAmbientColor(null)
        ..setVeilLifted(false)
        ..setScrollProgress(0.0)
        ..setMode(EvStageMode.hero)
        ..setBaseBackdrop(cachedBackdrop);
    }
  }

  void _onShellChanged() {
    if (!mounted) return;
    final destChanged = _shell.current != _lastDestination;
    final zonesChanged = !identical(_shell.zones, _lastZones);
    final libsChanged = _shell.hasVisibleLibraries != _lastHasVisibleLibraries;
    final shortcutsChanged = _shell.shortcutsOpen != _lastShortcutsOpen;
    final noticeChanged = _shell.notice != _lastNotice;
    if (!destChanged && !zonesChanged && !libsChanged && !shortcutsChanged && !noticeChanged) return;
    _lastDestination = _shell.current;
    _lastZones = _shell.zones;
    _lastHasVisibleLibraries = _shell.hasVisibleLibraries;
    _lastShortcutsOpen = _shell.shortcutsOpen;
    _lastNotice = _shell.notice;
    if (destChanged) {
      if (_avatarMenuOpen || _avatarMenuClosing) {
        _avatarMenuOpen = false;
        _avatarMenuClosing = false;
        _avatarMenuAnchor = null;
        _syncAvatarModalBlock();
      }
      _syncStageForDestination(_lastDestination);
      if (!_syncingNav && _ownsNav && _nav != null) {
        _syncingNav = true;
        try {
          _seedNavFromShell(_nav!);
          _lastNavStack = _nav!.state.stack;
        } finally {
          _syncingNav = false;
        }
      }
    }
    if (zonesChanged) {
      _syncNavZones(_shell.zones);
    }
    setState(() {});
  }

  void _syncNavZones(List<ZoneTile> nextZones) {
    final nav = _nav;
    if (nav == null || !_ownsNav) return;
    final hadZones = nav.state.zones.isNotEmpty;
    if (!hadZones && nextZones.isEmpty) return;
    if (!hadZones) {
      _syncingNav = true;
      try {
        nav.setZones(nextZones);
        _lastNavStack = nav.state.stack;
      } finally {
        _syncingNav = false;
      }
      return;
    }
    nav.setZones(nextZones);
  }

  bool _dismissImmediateOverlay() {
    if (_shell.shortcutsOpen) {
      _shell.closeShortcuts();
      return true;
    }
    if (_avatarMenuOpen) {
      _closeMenu();
      return true;
    }
    if (_shell.onClosePagePopover?.call() == true) {
      return true;
    }
    return false;
  }

  bool _handleBack(BuildContext context) {
    if (_shell.onBack != null) {
      return _shell.onBack!();
    }
    if (_dismissImmediateOverlay()) {
      return true;
    }
    if (_nav != null) {
      final isWall = _shell.current is EvWallDestination;
      final atTop = !isWall || (_shell.onCheckWallAtTop?.call() ?? true);
      final res = _nav!.back(wallAtTop: atTop);
      switch (res) {
        case NavBackResult.scrollWallToTop:
          _shell.onScrollWallToTop?.call();
          return true;
        case NavBackResult.popped:
        case NavBackResult.railExpanded:
        case NavBackResult.railCollapsed:
          return true;
        case NavBackResult.confirmExit:
          return true; // Exit confirmation is dispatched by the composition host.
        case NavBackResult.none:
          break;
      }
    }
    if (_shell.pop()) return true;
    if (Navigator.canPop(context)) {
      unawaited(Navigator.maybePop(context));
      return true;
    }
    return false;
  }

  void _handleBackHold() {
    if (_shell.shortcutsOpen) {
      _shell.closeShortcuts();
      return;
    }
    if (_avatarMenuOpen) {
      _closeMenu();
      return;
    }
    if (_shell.onClosePagePopover?.call() == true) return;
    _nav?.holdBack();
  }

  void _handlePrevZone() {
    if (_avatarMenuOpen || _shell.shortcutsOpen || _shell.hasModalBlock) return;
    _nav?.previousZone();
  }

  void _handleNextZone() {
    if (_avatarMenuOpen || _shell.shortcutsOpen || _shell.hasModalBlock) return;
    _nav?.nextZone();
  }

  void _handleLeftEdge() {
    if (!widget.renderRail) return;
    if (_avatarMenuOpen || _shell.shortcutsOpen || _shell.hasModalBlock) return;
    _wakeRail();
    _nav?.expandRail();
  }

  void _handleMenu() {
    if (_avatarMenuOpen || _shell.shortcutsOpen || _shell.hasModalBlock) return;
    _menuSignal.value++;
  }

  void _handleRailSelectRow(NavRailRow row) {
    _closeMenu();
    final nav = _nav;
    switch (row.kind) {
      case NavRowKind.home:
        nav?.selectChannel(const NavHome());
      case NavRowKind.zone:
        if (row.zoneId != null) nav?.selectChannel(NavZone(row.zoneId!));
      case NavRowKind.favorites:
        nav?.selectChannel(const NavFavorites());
      case NavRowKind.search:
        nav?.collapseRail();
        _shell.onOpenSearch?.call();
      case NavRowKind.downloads:
        nav?.collapseRail();
        _shell.onOpenDownloads?.call();
      case NavRowKind.avatar:
        nav?.collapseRail();
        _openMenuFromAnchor(null);
    }
  }

  void _handleRailOpenAllZone(ZoneTile zone) {
    _closeMenu();
    final query = (
      scope: WallScope.zone(zone.id),
      sort: WallSort.title,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: null,
      years: null,
      technology: null,
    );
    _nav?.openPanelWall(query, title: zone.name);
  }

  void _handleRailOpenGenre(ZoneTile zone, NamedRef genre) {
    _closeMenu();
    final query = (
      scope: WallScope.zone(zone.id),
      sort: WallSort.title,
      sortOrder: null,
      watched: WatchFilter.all,
      genreId: genre.id,
      years: null,
      technology: null,
    );
    _nav?.openPanelWall(query, title: '${zone.name} · ${genre.name}');
  }

  Future<void> _handleRailShuffleZone(ZoneTile zone) async {
    _closeMenu();
    _nav?.collapseRail();
    final card = await _nav?.randomInZone(zone.id);
    if (!mounted || card == null) return;
    _shell.openCard(card);
  }

  bool _handleLocalMenuAction(String action) {
    if (action == EvMenuAction.back) {
      return _handleBack(context);
    }
    return _shell.handleMenuAction(action);
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || !widget.renderGlobalOverlays) {
      return false;
    }
    if (_shell.screensaverActive) return false;
    if (EvMenuChannel.instance.isRecordingShortcut) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false;

    final editing = evIsTextInputFocused();
    if (event is KeyDownEvent && EvKeyMapper.isDirectionalKey(event.logicalKey)) {
      _wakeRail();
    }
    // Back keys are handled by EvFocusRoot for short-press vs long-press timing.
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      return false;
    }
    if (event is! KeyDownEvent) return false;
    final action = evResolveShellMenuAction(
      event,
      isEditingText: editing,
      shortcuts: _logic!.state.preferences.shortcuts,
    );
    if (action == null) return false;
    return EvMenuChannel.instance.dispatchAction(
      action,
      source: EvMenuActionSource.keyboard,
      keyEvent: event,
    );
  }

  void _syncAvatarModalBlock() {
    if (_avatarMenuOpen || _avatarMenuClosing) { _avatarModalToken ??= _shell.acquireModalBlock(); }
    else if (_avatarModalToken != null) { _shell.releaseModalBlock(_avatarModalToken); _avatarModalToken = null; }
  }

  bool _closeMenuIfOpen() {
    if (!_avatarMenuOpen && !_avatarMenuClosing) return false;
    _closeMenu(immediate: true);
    return true;
  }

  void _openMenuFromAnchor(Rect? anchorRect) => _toggleMenu(anchorRect: anchorRect);

  void _toggleMenu({Rect? anchorRect}) {
    if (_avatarMenuOpen) {
      _closeMenu();
      return;
    }
    setState(() {
      _avatarMenuOpen = true;
      _avatarMenuClosing = false;
      _avatarMenuAnchor = anchorRect;
    });
    _syncAvatarModalBlock();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _avatarMenuOpen) _menuScope.requestFocus(); });
  }

  void _closeMenu({bool immediate = false}) {
    if (!_avatarMenuOpen && !_avatarMenuClosing) return;
    _avatarMenuOpen = false;
    _avatarMenuClosing = !immediate;
    if (immediate) _avatarMenuAnchor = null;
    _syncAvatarModalBlock();
    if (!mounted) return;
    WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() {}); }) : setState(() {});
  }

  void _onAvatarMenuClosed() {
    if (!_avatarMenuClosing) return;
    _avatarMenuClosing = false;
    _avatarMenuAnchor = null;
    _syncAvatarModalBlock();
    if (mounted) setState(() {});
    _restoreShellFocus();
  }

  @override
  void dispose() {
    if (widget.renderGlobalOverlays) {
      HardwareKeyboard.instance.removeHandler(_onHardwareKey);
      if (_menuToken != null) {
        EvMenuChannel.instance.unregisterHandler(_menuToken!);
        _menuToken = null;
      }
    }
    _nav?.removeListener(_onNavChanged);
    if (_ownsNav) {
      if (identical(_shell.navLogic, _nav)) _shell.navLogic = null;
      _nav?.dispose();
    }
    _nav = null;
    _railWake.dispose();
    _menuSignal.dispose();
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _logic = null;
    if (identical(_shell.onOpenAvatarMenu, _openMenuFromAnchor)) {
      _shell.onOpenAvatarMenu = null;
    }
    if (identical(_shell.onCloseAvatarMenu, _closeMenuIfOpen)) {
      _shell.onCloseAvatarMenu = null;
    }
    _shell.releaseModalBlock(_avatarModalToken);
    _avatarModalToken = null;
    _shell.removeListener(_onShellChanged);
    if (_ownsShell) _shell.dispose();
    if (_ownsShellScope) _shellScope.dispose();
    _menuScope.dispose();
    if (_ownsImmersion) _immersion.dispose();
    if (_ownsStage) _stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasFocusModality = EvFocusModality.maybeControllerOf(context) != null;
    final Widget body = Builder(
      builder: (context) {
        final theme = EvTheme.of(context), scale = EvScale.of(context), dest = _shell.current;
        final railExpanded = widget.renderRail && _nav?.state.railMode == NavRailMode.expanded;
        final inner = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerHover: (e) {
            if (widget.renderRail && e.localPosition.dx < scale.rem(8.0)) _wakeRail();
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              EvMenuIntent: CallbackAction<EvMenuIntent>(
                onInvoke: (_) {
                  if (EvKeyMapper.isTextInputFocused()) return null;
                  _handleMenu();
                  return null;
                },
              ),
            },
            child: FocusScope(
              node: _shellScope,
              autofocus: true,
            child: FocusTraversalGroup(
              policy: EvSpatialTraversalPolicy(
                isHeroContext: _evShellIsHeroContext,
              ),
              child: ColoredBox(
                        color: theme.bg,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned.fill(child: EvStage(controller: _stage, immersion: _immersion, enableMotion: widget.enableStageMotion)),
                            Positioned.fill(
                              child: ExcludeFocus(
                                excluding: _avatarMenuOpen || _avatarMenuClosing || railExpanded,
                                child: NotificationListener<ScrollNotification>(
                                  onNotification: (n) {
                                    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                                      if (_shell.current is! EvWallDestination) {
                                        _shell.setScrollOffset(n.metrics.pixels);
                                      }
                                      if (widget.renderRail) _wakeRail();
                                    }
                                    return false;
                                  },
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 550), reverseDuration: EvDurations.normal,
                                    switchInCurve: EvCurves.out, switchOutCurve: EvCurves.soft,
                                    layoutBuilder: (cur, prevs) => Stack(fit: StackFit.expand, children: [
                                      for (final p in prevs) IgnorePointer(child: p),
                                      ?cur,
                                    ]),
                                    transitionBuilder: (child, anim) {
                                      final enter = child.key == ValueKey<String>(dest.viewKey);
                                      return FadeTransition(
                                        opacity: anim,
                                        child: SlideTransition(
                                          position: enter ? Tween<Offset>(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim) : const AlwaysStoppedAnimation(Offset.zero),
                                          child: ScaleTransition(scale: Tween<double>(begin: enter ? 0.992 : 1.01, end: 1.0).animate(anim), child: child),
                                        ),
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey<String>(dest.viewKey),
                                      child: switch (dest) {
                                        EvHomeDestination() => widget.homeBuilder?.call(context) ?? const SizedBox.expand(),
                                        EvZoneDestination(:final zoneId) => widget.zoneBuilder?.call(context, zoneId) ?? const SizedBox.expand(),
                                        EvWallDestination(:final query, :final title) => widget.wallBuilder?.call(context, query, title) ?? const SizedBox.expand(),
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0, right: 0, top: 0,
                              child: ExcludeFocus(
                                excluding: _avatarMenuOpen || _avatarMenuClosing || railExpanded,
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([
                                    _shell,
                                    _stage,
                                    _logic!,
                                    if (evCurrentDownloadsPort() != null)
                                      evCurrentDownloadsPort()!,
                                  ]),
                                  builder: (context, _) {
                                    final state = _logic!.state;
                                    final dlPort = evCurrentDownloadsPort();
                                    return EvTopBar(
                                      scrolled: _shell.scrolled, topFade: _shell.topFade,
                                      onImageBackdrop: _stage.mode != EvStageMode.ambient,
                                      showBack: _shell.current is EvWallDestination && _shell.showBack,
                                      titlePlate: _shell.titlePlate,
                                      rightActions: _shell.rightActions,
                                      hideAvatar: _shell.hideAvatar,
                                      showDownloads: widget.services.supportsDownloads,
                                      downloading: dlPort?.hasActiveTransfer ?? (_nav?.state.downloading ?? false),
                                      downloadProgress: dlPort?.activeProgress ?? 0.0,
                                      currentProfile: state.account.current, avatarMenuOpen: _avatarMenuOpen,
                                      enableWindowDrag: widget.configureWindow && _shell.current is! EvWallDestination,
                                      windowDragBuilder: widget.configureWindow && _shell.current is! EvWallDestination
                                          ? widget.windowDragBuilder
                                          : null,
                                      onBack: () => _handleBack(context),
                                      onSearchTap: _shell.onOpenSearch,
                                      onDownloadsTap: _shell.onOpenDownloads,
                                      onAvatarTap: _toggleMenu,
                                      onDownToPrimary: _shell.onFocusPrimaryAction,
                                    );
                                  },
                                ),
                              ),
                            ),
                            if (widget.renderRail && _nav != null) ...[
                              Positioned.fill(
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([
                                    if (evCurrentDownloadsPort() != null)
                                      evCurrentDownloadsPort()!,
                                  ]),
                                  builder: (_, _) {
                                    final dlPort = evCurrentDownloadsPort();
                                    return EvSideRail(
                                      navLogic: _nav!,
                                      currentProfile: _logic!.state.account.current,
                                      showDownloads: widget.services.supportsDownloads,
                                      downloadProgress: dlPort?.activeProgress ?? 0.0,
                                      awakeSignal: _railWake,
                                      onSelectRow: _handleRailSelectRow,
                                      onOpenAllZone: _handleRailOpenAllZone,
                                      onOpenGenre: _handleRailOpenGenre,
                                      onShuffleZone: (z) => unawaited(_handleRailShuffleZone(z)),
                                      onOpenAvatarMenu: _openMenuFromAnchor,
                                      onRailCollapsed: _restoreShellFocus,
                                    );
                                  },
                                ),
                              ),
                              Positioned.fill(
                                child: EvZoneHintToast(
                                  navLogic: _nav!,
                                  previewHint: widget.previewZoneHint,
                                ),
                              ),
                            ],
                            Positioned.fill(
                              child: EvAvatarMenuOverlay(
                                open: _avatarMenuOpen,
                                scopeNode: _menuScope,
                                anchorRect: _avatarMenuAnchor,
                                onDismiss: _closeMenu,
                                onClosed: _onAvatarMenuClosed,
                                child: EvAvatarMenu(
                                  logic: _logic,
                                  themeMode: _logic!.state.preferences.theme,
                                  onSwitchUsers: _shell.onOpenUsers,
                                  onOpenVocab: _shell.onOpenVocab,
                                  onOpenLook: _shell.onOpenLook,
                                  onManageZones: _shell.onManageZones,
                                  onOpenShortcuts: () => _shell.showShortcuts(
                                    gamepad: widget.services.host?.gamepadConnected ?? false,
                                  ),
                                  onOpenSettings: _shell.onOpenSettings,
                                  onSignOut: _shell.onSignedOutToUserPicker,
                                  onDismiss: _closeMenu,
                                ),
                              ),
                            ),
                            if (widget.renderGlobalOverlays)
                              Positioned.fill(
                                child: EvNoticeCapsuleHost(
                                  notice: _shell.notice,
                                  onRetry: () {
                                    if (_shell.onRetryConnection != null || _shell.onRetryHome != null) {
                                      unawaited(_shell.triggerConnectionRetry());
                                    } else {
                                      unawaited(_logic!.retryConnection());
                                    }
                                  },
                                  onOpenServerSettings: () {
                                    _logic!.dismissNotice();
                                    _shell.dismissNotice();
                                    (_shell.onOpenServerSettings ?? _shell.onOpenSettings)?.call();
                                  },
                                  onDismiss: () {
                                    _logic!.dismissNotice();
                                    _shell.dismissNotice();
                                  },
                                ),
                              ),
                            if (widget.renderGlobalOverlays)
                              Positioned.fill(
                                child: EvShortcutsOverlayHost(
                                  open: _shell.shortcutsOpen,
                                  onClose: _shell.closeShortcuts,
                                  shortcuts: _logic!.state.preferences.shortcuts,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                );
        return hasFocusModality
            ? inner
            : EvFocusRoot(
                isHeroContext: _evShellIsHeroContext,
                fallbackScope: _shellScope,
                initialFocusResolver: evShellInitialFocusTarget,
                onBack: () => _handleBack(context),
                onBackHold: _handleBackHold,
                onBackKeyDownDismiss: _dismissImmediateOverlay,
                shouldIgnoreBackKey: () =>
                    _shell.screensaverActive || EvMenuChannel.instance.isRecordingShortcut,
                onPrevZone: _handlePrevZone,
                onNextZone: _handleNextZone,
                onLeftEdge: widget.renderRail ? _handleLeftEdge : null,
                child: inner,
              );
      },
    );
    final outerSizeClass = EvScaleScope.maybeOf(context);
    final inheritAndroidTv =
        widget.isAndroidTv ||
        (outerSizeClass == EvSizeClass.big &&
            widget.services.preferences.current.uiSize == null);
    return EvThemeScope(
      preferences: widget.services.preferences,
      host: widget.services.host,
      isAndroidTv: inheritAndroidTv,
      child: Material(
        type: MaterialType.transparency,
        child: EvShellMenuSignal(
          notifier: _menuSignal,
          child: EvScope(
            services: widget.services, stage: _stage, immersion: _immersion, shell: _shell,
            child: widget.renderGlobalOverlays
                ? EvScreensaverHost(services: widget.services, shell: _shell, immersion: _immersion, clock: widget.screensaverClock, cycleDuration: widget.screensaverCycleDuration, child: body)
                : body,
          ),
        ),
      ),
    );
  }
}

/// Broadcasts unhandled [EvMenuIntent] presses from [EvShell]'s [EvFocusRoot]
/// down to active pages (e.g. [EvWallPage]) even when focus is on [EvTopBar].
class EvShellMenuSignal extends InheritedWidget {
  const EvShellMenuSignal({
    super.key,
    required this.notifier,
    required super.child,
  });

  final ValueNotifier<int> notifier;

  static ValueNotifier<int>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvShellMenuSignal>()?.notifier;

  @override
  bool updateShouldNotify(EvShellMenuSignal oldWidget) =>
      !identical(notifier, oldWidget.notifier);
}

bool _evShellIsHeroContext(BuildContext context) =>
    EvScope.maybeOf(context)?.stage.mode == EvStageMode.hero;

FocusNode? evShellInitialFocusTarget(FocusScopeNode scope) {
  FocusNode? firstAny;
  FocusNode? firstCard;
  final scopeTop = scope.rect.top;
  final vh = scope.rect.height > 0 ? scope.rect.height : 900.0;
  for (final n in scope.traversalDescendants) {
    if (!n.canRequestFocus || n.skipTraversal) continue;
    final r = n.rect;
    if (r.isEmpty || r.width <= 0 || r.height <= 0) continue;
    if (n.debugLabel == 'ev_home_hero_play') {
      final top = r.top - scopeTop;
      if (top >= 0 && top < vh + 400) return n;
    }
    firstAny ??= n;
    final ctx = n.context;
    if (ctx != null && ctx.findAncestorWidgetOfExactType<EvCard>() != null) {
      final top = r.top - scopeTop;
      if (top >= 0 && top < vh + 400) return n;
      firstCard ??= n;
    }
  }
  return firstCard ?? firstAny;
}
