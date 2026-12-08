import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/tv/collection/collection.dart';
import 'package:moonfin/embyview/ui/tv/detail/detail.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/learning/learning.dart';
import 'package:moonfin/embyview/ui/tv/login/login.dart';
import 'package:moonfin/embyview/ui/tv/person/person.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';
import 'package:moonfin/embyview/ui/tv/search/search.dart';
import 'package:moonfin/embyview/ui/tv/settings/settings.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_shell_host.dart';
import 'package:moonfin/embyview/ui/tv/users/users.dart';
import 'package:moonfin/embyview/ui/tv/wall/wall.dart';

/// Full TV application host assembling [EvTvShellHost], [EvTvHomeThemeController],
/// [EvTvSaverFeed], all W2.2–W2.4 page slots, and playback-safe account teardown.
class EvTvAppHost extends StatefulWidget {
  const EvTvAppHost({
    super.key,
    required this.services,
    this.initialRoute = const EvTvHomeRoute(),
    this.navController,
    this.holdScrollController,
    this.themeClock = DateTime.now,
    this.homeThemeDelay = const Duration(milliseconds: 1500),
    this.detailThemeDelay = const Duration(milliseconds: 1500),
    this.saverCycleDuration = EvDurations.heroCycle,
    this.loginBackendBuilder,
    this.onLoginSignedIn,
    this.onColdStartUserSelected,
    this.onCloseActivePlayer,
    this.zoneBuilder,
  });

  final EmbyViewServices services;
  final EvTvRoute initialRoute;
  final EvTvNavController? navController;
  final EvTvHoldScrollController? holdScrollController;
  final DateTime Function() themeClock;
  final Duration homeThemeDelay;
  final Duration detailThemeDelay;
  final Duration saverCycleDuration;

  /// Lazily supplies the login backend only when a login surface is opened.
  final EvLoginBackend? Function()? loginBackendBuilder;

  /// Invoked after [EvTvLoginPage] completes authentication.
  final FutureOr<void> Function(BuildContext context)? onLoginSignedIn;

  /// Optional hook when a profile is chosen from a cold-start [EvTvUsersRoute].
  /// Returns `true` if outer routing handled navigation; otherwise resets to Home.
  final bool Function(BuildContext context)? onColdStartUserSelected;

  /// Optional callback invoked when leaving a session to drain/close any active player.
  final VoidCallback? onCloseActivePlayer;

  /// Optional builder for [EvTvZoneRoute] (falls back to shell empty state until wired).
  final EvTvPageBuilder<EvTvZoneRoute>? zoneBuilder;

  @override
  State<EvTvAppHost> createState() => EvTvAppHostState();
}

class EvTvAppHostState extends State<EvTvAppHost> {
  final GlobalKey<EvTvShellHostState> _shellKey = GlobalKey<EvTvShellHostState>();
  final EvTvHomeThemeController _themeController = EvTvHomeThemeController();
  final EvTvSaverFeed _saverFeed = EvTvSaverFeed();
  late final EvTvNavController _nav =
      widget.navController ??
      EvTvNavController(initialRoute: widget.initialRoute, idle: widget.services.idle);
  late final EvTvHoldScrollController _hold =
      widget.holdScrollController ?? EvTvHoldScrollController();

  EvLoginBackend? _cachedLoginBackend;
  bool _resolvedLoginBackend = false;
  late ShellLogic _shellLogic;
  late ShellSaverLogic _saverLogic;
  String? _boundSessionId;
  AccountPhase? _lastAccountPhase;
  String? _lastAccountSessionId;

  EvLoginBackend? _resolveLoginBackend() {
    if (!_resolvedLoginBackend) {
      _resolvedLoginBackend = true;
      _cachedLoginBackend = widget.loginBackendBuilder?.call();
    }
    return _cachedLoginBackend;
  }

  @override
  void initState() {
    super.initState();
    _boundSessionId = widget.services.sessionId;
    _saverFeed.addListener(_syncSaverFeed);
    _attachLogics(widget.services, initial: true);
    EvTvQa.registerPagePreset('b03-zone-anime', _applyZoneAnimePreset);
    EvTvQa.registerPagePreset('b15-saver', _applySaverPreset);
    EvTvQa.registerPagePreset('e1-back-confirm', _applyBackConfirmPreset);
    EvTvQa.registerPagePreset('e2-pad-guide', _applyGamepadGuidePreset);
    EvTvQa.current.addListener(_onQaRunChanged);
  }

  void _syncSaverFeed() {
    final home = _saverFeed.lastHome;
    if (home != null) {
      _saverLogic.updateFromHome(home);
    }
  }

  void _applySaverPreset(EvTvQaRun run) {
    if (!mounted || run.ended || !run.spec.visualOnly) return;
    _shellKey.currentState?.setQaScreensaverActive(true);
  }

  void _applyBackConfirmPreset(EvTvQaRun run) {
    if (!mounted || run.ended || !run.spec.visualOnly) return;
    _nav.goHome();
    final launcher = widget.services.host?.launcherName;
    _shellKey.currentState?.setQaBackConfirmActive(
      true,
      launcherName: (launcher != null && launcher.trim().isNotEmpty) ? launcher : 'SOFALUD',
      profile: EvGamepadProfile.ds5,
    );
  }

  void _applyGamepadGuidePreset(EvTvQaRun run) {
    if (!mounted || run.ended || !run.spec.visualOnly) return;
    _nav.goHome();
    _shellKey.currentState?.setQaGamepadGuideActive(true, profile: EvGamepadProfile.ds5);
  }

  void _onQaRunChanged() {
    if (!mounted) return;
    final run = EvTvQa.current.value;
    final activeVisual = run != null && !run.ended && run.spec.visualOnly;
    if (!(activeVisual && run.launch.caseId == 'b15-saver')) {
      _shellKey.currentState?.setQaScreensaverActive(false);
    }
    if (!(activeVisual && run.launch.caseId == 'e1-back-confirm')) {
      _shellKey.currentState?.setQaBackConfirmActive(false);
    }
    if (!(activeVisual && run.launch.caseId == 'e2-pad-guide')) {
      _shellKey.currentState?.setQaGamepadGuideActive(false);
    }
  }

  void _applyZoneAnimePreset(EvTvQaRun run) {
    if (!mounted || run.ended) return;
    final requestedId = run.launch.itemId?.trim();
    if (requestedId != null && requestedId.isNotEmpty) {
      final matched = _nav.zones.where((z) => z.id == requestedId).firstOrNull;
      _nav.selectTopTab(EvTvZoneRoute(requestedId, title: matched?.name));
      return;
    }
    final existing = _matchAnimeZone(_nav.zones);
    if (existing != null) {
      _nav.selectTopTab(EvTvZoneRoute(existing.id, title: existing.name));
      return;
    }
    unawaited(
      _shellLogic.loadZones().then((_) {
        if (!mounted || run.ended) return;
        final zones = _shellLogic.state.zones;
        if (zones.isNotEmpty) _nav.setZones(zones);
        final target = _matchAnimeZone(zones);
        if (target != null) {
          _nav.selectTopTab(EvTvZoneRoute(target.id, title: target.name));
        }
      }),
    );
  }

  static ZoneTile? _matchAnimeZone(List<ZoneTile> zones) {
    if (zones.isEmpty) return null;
    for (final z in zones) {
      if (z.id.toLowerCase() == 'anime' ||
          z.name.contains('番剧') ||
          z.name.contains('动漫') ||
          z.name.contains('动画')) {
        return z;
      }
    }
    return zones.first;
  }

  @override
  void didUpdateWidget(EvTvAppHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.loginBackendBuilder, widget.loginBackendBuilder)) {
      _resolvedLoginBackend = false;
      _cachedLoginBackend = null;
    }
    if (oldWidget.services.sessionId != widget.services.sessionId) {
      _boundSessionId = widget.services.sessionId;
      _clearSessionUi();
      _attachLogics(widget.services, initial: false);
    } else if (!identical(oldWidget.services, widget.services)) {
      _attachLogics(widget.services, initial: false);
    }
  }

  void _attachLogics(EmbyViewServices services, {required bool initial}) {
    if (!initial) {
      _shellLogic.removeListener(_onShellLogicChanged);
      _shellLogic.dispose();
      _saverLogic.dispose();
    }
    _shellLogic = ShellLogic(services: services, onNavigate: _handleShellNavigate);
    _saverLogic = ShellSaverLogic(services: services);
    _lastAccountPhase = _shellLogic.state.account.phase;
    _lastAccountSessionId = _shellLogic.state.account.sessionId;
    _shellLogic.addListener(_onShellLogicChanged);
    _syncSaverFeed();
  }

  void _clearSessionUi() {
    _themeController.clear();
    _saverFeed.clear();
    widget.onCloseActivePlayer?.call();
  }

  void _onShellLogicChanged() {
    final next = _shellLogic.state.account;
    if (next.phase == _lastAccountPhase && next.sessionId == _lastAccountSessionId) return;
    _lastAccountPhase = next.phase;
    _lastAccountSessionId = next.sessionId;
    final leavingSession =
        next.phase == AccountPhase.switching ||
        next.phase == AccountPhase.signedOut ||
        next.phase == AccountPhase.choosing ||
        (next.sessionId != null && _boundSessionId != null && next.sessionId != _boundSessionId);
    if (leavingSession) _clearSessionUi();
  }

  void _handleShellNavigate(ShellDestination dest, String? serverId) {
    if (!mounted) return;
    switch (dest) {
      case ShellDestination.users:
        _nav.push(const EvTvUsersRoute(), preferContentFocus: true);
      case ShellDestination.loginUsers:
        if (_nav.current is EvTvLoginRoute) return;
        _nav.push(
          EvTvLoginRoute(initialStep: 'users', serverId: serverId),
          preferContentFocus: true,
        );
      case ShellDestination.loginServer:
        _nav.push(
          const EvTvLoginRoute(initialStep: 'server'),
          preferContentFocus: true,
        );
      case ShellDestination.accountSettings:
        _nav.push(
          const EvTvSettingsRoute(initialSection: 'account'),
          preferContentFocus: true,
        );
      case ShellDestination.home:
        _nav.goHome();
    }
  }

  Future<void> _handleSignOut() async {
    _clearSessionUi();
    await _shellLogic.signOut();
  }

  void _handleUsersSignedOut() {
    _clearSessionUi();
    _shellLogic.signedOut();
  }

  void _handleUserSelected(BuildContext ctx, AccountProfile _) {
    if (widget.initialRoute is EvTvUsersRoute) {
      if (widget.onColdStartUserSelected?.call(ctx) == true) return;
      _nav.resetForAccountSwitch(initial: const EvTvHomeRoute());
      return;
    }
    _shellLogic.userSelected();
  }

  void _handleAddAccount() => _shellLogic.addAccount();

  void _handleSwitchServer() => _shellLogic.switchServer();

  Future<void> _handleLoginSignedIn(BuildContext ctx) async {
    await widget.onLoginSignedIn?.call(ctx);
    if (mounted && _nav.current is EvTvLoginRoute) {
      _nav.resetForAccountSwitch(initial: const EvTvHomeRoute());
    }
  }

  @override
  void dispose() {
    EvTvQa.current.removeListener(_onQaRunChanged);
    _saverFeed.removeListener(_syncSaverFeed);
    _shellLogic.removeListener(_onShellLogicChanged);
    _shellLogic.dispose();
    _saverLogic.dispose();
    _themeController.dispose();
    _saverFeed.dispose();
    if (widget.navController == null) _nav.dispose();
    if (widget.holdScrollController == null) _hold.dispose();
    super.dispose();
  }

  bool handleBack() => _shellKey.currentState?.handleBack() ?? false;

  @override
  Widget build(BuildContext context) {
    return EvTvShellHost(
      key: _shellKey,
      services: widget.services,
      initialRoute: widget.initialRoute,
      navController: _nav,
      holdScrollController: _hold,
      shellLogic: _shellLogic,
      saverLogic: _saverLogic,
      themeClock: widget.themeClock,
      onSignOut: () => unawaited(_handleSignOut()),
      slots: EvTvShellSlots(
        home: (_, route) => EvTvHomePage(
          route: route,
          themeController: _themeController,
          saverFeed: _saverFeed,
          themeDelay: widget.homeThemeDelay,
        ),
        zone: widget.zoneBuilder ??
            (_, route) => EvTvZonePage(
              route: route,
              themeController: _themeController,
              themeDelay: widget.homeThemeDelay,
            ),
        wall: (_, route) => EvTvWallPage(route: route),
        detail: (_, route) => EvTvDetailPage(
          itemId: route.itemId,
          themeDelay: widget.detailThemeDelay,
        ),
        collection: (_, route) => EvTvCollectionPage(collectionId: route.collectionId),
        person: (_, route) => EvTvPersonPage(
          personId: route.personId,
          personName: route.name,
          roleHint: route.roleHint,
          sourceItem: route.sourceItem,
        ),
        search: (_, route) => EvTvSearchPage(route: route),
        settings: (_, route) => EvTvSettingsPage(
          route: route,
          onOpenUsers: _shellLogic.openUsers,
          onSignOut: () => unawaited(_handleSignOut()),
          onOpenGamepadGuide: () => _shellKey.currentState?.openGamepadGuide(),
        ),
        users: (ctx, route) => EvTvUsersPage(
          route: route,
          onSelected: (profile) => _handleUserSelected(ctx, profile),
          onAddAccount: _handleAddAccount,
          onSwitchServer: _handleSwitchServer,
          onSignOut: _handleUsersSignedOut,
        ),
        login: (ctx, route) => EvTvLoginPage.fromRoute(
          route,
          services: widget.services,
          backend: _resolveLoginBackend(),
          onSignedIn: () => unawaited(_handleLoginSignedIn(ctx)),
        ),
        vocab: (_, _) => EvTvVocabPage(
          services: widget.services,
          onBack: () => _nav.pop(),
        ),
        screensaver: (_, onWake) => EvTvScreensaver(
          onWake: onWake,
          logic: _saverLogic,
          cycleDuration: widget.saverCycleDuration,
        ),
        themeCapsule: _themeController.buildCapsule,
      ),
    );
  }
}
