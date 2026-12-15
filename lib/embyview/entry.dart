/// Composition and staged registration. UI imports only embyview.dart.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:window_manager/window_manager.dart';

import '../auth/repositories/auth_repository.dart';
import '../auth/repositories/server_repository.dart';
import '../auth/repositories/session_repository.dart';
import '../auth/store/authentication_store.dart';
import '../auth/store/credential_store.dart';
import '../data/offline/connectivity_aware_media_server_client.dart';
import '../data/services/media_server_client_factory.dart';
import '../data/services/theme_music_service.dart';
import '../data/database/offline_database.dart';
import '../data/services/download_service.dart';
import '../data/services/sync_service.dart';
import '../data/services/remove_watched_service.dart';
import 'downloads/download_source.dart';
import 'downloads/download_platform.dart';
import 'downloads/phone_transfer_hook.dart';
import 'logic/downloads/downloads_logic.dart';
import 'playback/phone_local_playback.dart';
import '../playback/aether_backend.dart';
import '../playback/media3_player_backend.dart';
import '../playback/media_kit_player_backend.dart';
import '../util/app_exit.dart';
import '../util/platform_detection.dart';
import '../util/download_utils.dart' show userCanDownload;
import '../preference/user_preferences.dart';
import 'data/accounts.dart';
import 'data/build_info.dart';
import 'data/diagnostics_exporter.dart';
import 'data/emby_media_data.dart';
import 'embyview.dart';
import 'anki/anki_push_service.dart';
import 'learning/ecdict_dictionary.dart';
import 'learning/learning_service.dart';
import 'logic/living_room/living_room_logic.dart';
import 'logic/shell/nav_logic.dart';
import 'logic/shell/shell_logic.dart';
import 'playback/immersion.dart';
import 'playback/media_kit_native_playback.dart';
import 'playback/playback_events.dart';
import 'playback/moonfin_playback.dart';
import 'playback/native_playback.dart';
import 'playback/mac_clip_capturer.dart';
import 'playback/media3_native_playback.dart';
import 'playback/android_clip_capturer.dart';
import 'playback/android_immersion.dart';
import 'playback/playback_wakelock.dart';
import 'tv/android_tv_back_guard.dart';
import 'tv/android_tv_subtitle_insets.dart';
import 'ui/tv/focus/ev_tv_hold_scroll.dart';
import 'ui/tv/focus/ev_tv_keys.dart';
import 'ui/tv/kit/ev_tv_scale.dart';
import 'ui/tv/kit/ev_tv_shader_warmup.dart';
import 'ui/tv/learning/learning.dart';
import 'ui/tv/login/login.dart';
import 'ui/tv/player/drawer/ev_tv_player_drawer_shell.dart';
import 'ui/tv/player/panel/panel.dart';
import 'ui/tv/qa/qa.dart';
import 'ui/tv/shell/shell.dart';
import 'prefs/account_idle.dart';
import 'prefs/desktop_gamepad_bridge.dart';
import 'prefs/machine_preferences.dart';
import 'prefs/speech_voice_input.dart';
import 'subtitles/store/subtitle_selection_store.dart';
import 'subtitles/subtitle_service.dart';
import 'ui/collection/ev_collection_page.dart';
import 'ui/detail/ev_detail_page.dart';
import 'ui/downloads/ev_downloads_page.dart';
import 'ui/downloads/ev_downloads_port.dart';
import 'ui/gallery/ev_gallery_host.dart';
import 'ui/home/ev_home_page.dart';
import 'ui/kit.dart';
import 'ui/learning/ev_vocab_page.dart';
import 'ui/login/ev_moonfin_login_backend.dart';
import 'ui/palette/ev_command_palette.dart';
import 'ui/person/ev_person_page.dart';
import 'ui/phone/login/phone_login_view.dart';
import 'ui/phone/phone_host.dart';
import 'ui/phone/phone_portrait_orientation.dart';
import 'ui/phone/network/phone_mobile_network.dart';
import 'ui/phone/player/phone_player_page.dart';
import 'ui/phone/preview/phone_preview.dart';
import 'ui/player/ev_player_page.dart';
import 'ui/quicklook/ev_quicklook.dart';
import 'ui/search/ev_search_page.dart';
import 'ui/settings/ev_settings_page.dart';
import 'ui/shell/ev_screensaver.dart';
import 'ui/splash/ev_splash_page.dart';
import 'ui/users/ev_users_page.dart';
import 'ui/wall/ev_wall_page.dart';
import 'ui/zone/ev_zone_page.dart';

export 'data/diagnostics_exporter.dart' show evExportDiagnosticsViaDialog;
export 'ui/login/ev_login_models.dart' show EvLoginStep;
export 'ui/phone/preview/phone_preview.dart'
    show
        embyViewPhonePreviewPath,
        kEmbyViewPhonePreview,
        resolveInitialPhonePreviewRoute;
export 'ui/settings/ev_settings_page.dart' show EvSettingsSection;

typedef EmbyViewSessionFactory = FutureOr<EmbyViewSessionServices> Function(
  AccountSnapshot account,
);
typedef EmbyViewSubtitlesFactory = EmbyViewSubtitles? Function(
  EmbyViewServices services,
);
typedef EmbyViewHomeBuilder = Widget Function(
  BuildContext context,
  EmbyViewServices services,
);
typedef EmbyViewTvLoginBuilder = Widget Function(
  BuildContext context, EmbyViewServices services, {
  required EvLoginStep initialStep, String? serverId,
});
typedef EmbyViewPlayerBuilder = Widget Function(
  BuildContext context,
  PlaybackSession session, {
  Rect? origin,
  CardArtwork? art,
});

/// Internal factories retain credentials; this object contains public services only.
class EmbyViewSessionServices {
  const EmbyViewSessionServices({
    required this.data,
    required this.playback,
    required this.immersion,
    required this.dispose,
    this.invalidate,
    this.subtitles,
    this.learning,
    this.idle,
  });

  final EmbyViewData data;
  final EmbyViewPlayback playback;
  final ImmersionPlayback immersion;
  final EmbyViewSubtitles? subtitles;
  final EmbyViewLearning? learning;
  final AccountIdleService? idle;

  /// Revoke browsing and start stopping previews in the account event itself.
  final void Function()? invalidate;

  /// Cancel requests and await playback Stop reporting before completing.
  final Future<void> Function() dispose;
}

/// Each later stage owns one registration section, without modifying app_router.
class EmbyViewRegistration {
  // Phone registration is independent of Mac and TV UI.
  EmbyViewHomeBuilder? phoneHome;
  EmbyViewTvLoginBuilder? phoneLogin;
  EmbyViewPlayerBuilder? phonePlayer;
  final List<RouteBase> phoneRoutes = [];
  bool get isPhoneRegistered => phoneHome != null;

  // TV registration is independent of the Mac stage-three/five UI.
  EmbyViewHomeBuilder? tvHome;
  EmbyViewTvLoginBuilder? tvLogin;
  EmbyViewHomeBuilder? tvLearning;
  EmbyViewPlayerBuilder? tvPlayer;
  final List<RouteBase> tvRoutes = [];
  bool get isTvRegistered => tvHome != null;
  // Stage two: subtitle capability.
  EmbyViewSubtitlesFactory? stageTwoSubtitles;

  // Stage three: shell, home, zones and walls.
  EmbyViewHomeBuilder? stageThreeHome;
  final List<RouteBase> stageThreeRoutes = [];

  // Stage four: detail, search, users, settings and command surfaces.
  final List<RouteBase> stageFourRoutes = [];

  // Stage five: controls around a session created by EvPlayer.open.
  EmbyViewPlayerBuilder? stageFivePlayer;
  final List<RouteBase> stageFiveRoutes = [];

  List<RouteBase> get routes => [
    ...stageThreeRoutes,
    ...stageFourRoutes,
    ...stageFiveRoutes,
  ];
}

final embyViewRegistration = _registerStageFive(
  _registerStageFour(
    _registerStageThree(
      EmbyViewRegistration()..stageTwoSubtitles = (services) => services.subtitles,
    ),
  ),
);
EmbyViewServices _qaServicesFor(EmbyViewServices base) {
  final qa = EvTvQa.servicesFor(base) ?? base;
  if (identical(qa, base) || qa.host != null || base.host == null) return qa;
  return EmbyViewServices(
    preferences: qa.preferences,
    accounts: qa.accounts,
    sessionId: qa.sessionId,
    data: qa.data,
    playback: qa.playback,
    immersion: qa.immersion,
    subtitles: qa.subtitles,
    learning: qa.learning,
    openPlayer: qa.openPlayer,
    voice: qa.voice,
    idle: qa.idle,
    host: base.host,
  );
}

final embyViewTvRegistration = _registerTv(
  EmbyViewRegistration()
    ..tvPlayer = ((context, session, {origin, art}) {
      final base = EvTvScope.maybeOf(context)?.services ?? installedEmbyViewEntry?.services;
      final qa = base == null ? null : _qaServicesFor(base);
      final subs = qa?.subtitles;
      final wrapped = qa == null || subs == null
          ? qa
          : EmbyViewServices(
              preferences: qa.preferences,
              accounts: qa.accounts,
              sessionId: qa.sessionId,
              data: qa.data,
              playback: qa.playback,
              immersion: qa.immersion,
              subtitles: _TvQaUnwrapSubtitles(subs),
              learning: qa.learning,
              openPlayer: qa.openPlayer,
              voice: qa.voice,
              idle: qa.idle,
              host: qa.host,
            );
      return EvTvQaPlayerHost(
        session: session,
        services: wrapped,
        art: art,
      );
    })
    ..stageTwoSubtitles = (services) => services.subtitles,
);
final embyViewPhoneRegistration = _registerPhone(
  EmbyViewRegistration()
    ..stageTwoSubtitles = (services) => services.subtitles,
);

EmbyViewRegistration _registerPhone(EmbyViewRegistration registration) {
  registration.phoneHome = (context, services) => EvPhoneHost(
    services: services,
    downloadQueue: DownloadsLogic.current,
    loginBackendBuilder: _createTvLoginBackend,
    onLoginSignedIn: _handleTvLoginSignedIn,
    onCloseActivePlayer: () => _closeTvActivePlayer(context),
  );
  registration.phoneLogin = (context, services, {required initialStep, serverId}) =>
      EmbyViewPhoneLoginHost(
        services: services,
        backend: _createTvLoginBackend(),
        initialStep: initialStep,
        initialServerId: serverId,
        onSignedIn: () => unawaited(_handleTvLoginSignedIn(context)),
      );
  registration.phonePlayer = (context, session, {origin, art}) {
    final services = installedEmbyViewEntry?.services;
    if (services == null) {
      return const SizedBox.shrink();
    }
    final clipCapturer = AndroidClipCapturer.forSession(
      session: session,
      playback: services.playback,
    );
    return PhonePlayerPage(
      session: session,
      services: services,
      art: art,
      downloadQueue: DownloadsLogic.current,
      clipCapturer: clipCapturer,
      onClipCaptureEnabledChanged: clipCapturer.setEnabled,
      onDisposeClipCapturer: clipCapturer.dispose,
    );
  };
  Widget phoneHost(String route) => _EmbyViewHome(
    registration: registration,
    initialPhoneRoute: route,
  );
  registration.phoneRoutes.addAll([
    GoRoute(
      path: 'wall',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'detail/:itemId',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'collection/:collectionId',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'person/:personId',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'search',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'settings',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'users',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
    GoRoute(
      path: 'downloads',
      builder: (_, state) => phoneHost(state.uri.toString()),
    ),
  ]);
  return registration;
}

class _TvQaUnwrapSubtitles implements EmbyViewSubtitles {
  const _TvQaUnwrapSubtitles(this._inner);
  final EmbyViewSubtitles _inner;

  @override bool get supportsLocalAsr => _inner.supportsLocalAsr;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) =>
      _inner.verifyMediaDirectory(itemId, mediaSourceId: mediaSourceId);
  @override Future<SubtitleAvailability> availability(String itemId) => _inner.availability(itemId);
  @override SubtitlePanel bind(PlaybackSession session) =>
      _inner.bind(session is EvTvQaSession ? session.real : session);
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => _inner.quoteSeason(seriesId, seasonId);
  @override Future<String> queueSeason(SeasonQuote quote) => _inner.queueSeason(quote);
  @override Future<AiUsage> usage() => _inner.usage();
  @override Stream<List<SeasonJob>> get jobs => _inner.jobs;
  @override Future<void> cancelJob(String jobId, {String? episodeId}) => _inner.cancelJob(jobId, episodeId: episodeId);
}

EvLoginBackend? _createTvLoginBackend() {
  final di = GetIt.instance;
  if (!di.isRegistered<ServerRepository>() ||
      !di.isRegistered<AuthRepository>() ||
      !di.isRegistered<SessionRepository>() ||
      !di.isRegistered<MediaServerClientFactory>()) {
    return null;
  }
  try {
    final accounts = installedEmbyViewEntry?.services.accounts;
    return MoonfinEvLoginBackend(
      transitionSession: accounts is MoonfinEmbyViewAccounts
          ? accounts.completeLogin : null,
    );
  } on StateError {
    return null;
  }
}

Future<void> _handleTvLoginSignedIn(BuildContext context) async {
  try {
    final entry = await ensureMoonfinEmbyViewEntry();
    await entry.services.accounts.restore();
  } catch (_) {}
  if (!context.mounted) return;
  GoRouter.maybeOf(context)?.go(embyViewHomePath);
}

bool _poppingTvPlayer = false;

void _closeTvActivePlayer(BuildContext context) {
  if (!EvPlayer.isOpening) return;
  unawaited(EvPlayer.closeActiveSession());
  final closePlayer = EvPlayer.activePlayerActions?.closePlayer;
  if (closePlayer != null) {
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (EvPlayer.isOpening) EvPlayer.activePlayerActions?.closePlayer?.call();
      });
    } else {
      closePlayer();
    }
    return;
  }
  final nav = context.mounted ? Navigator.maybeOf(context, rootNavigator: true) : null;
  void popRoute() {
    if (_poppingTvPlayer || !EvPlayer.isOpening || nav == null || !nav.mounted || !nav.canPop()) return;
    _poppingTvPlayer = true;
    unawaited(nav.maybePop().whenComplete(() => _poppingTvPlayer = false));
  }
  if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback((_) => popRoute());
  } else {
    popRoute();
  }
}

class _EmbyViewTvAppHost extends StatefulWidget {
  const _EmbyViewTvAppHost({
    required this.services,
    required this.initialRoute,
  });

  final EmbyViewServices services;
  final EvTvRoute initialRoute;

  @override
  State<_EmbyViewTvAppHost> createState() => _EmbyViewTvAppHostState();
}

class _EmbyViewTvAppHostState extends State<_EmbyViewTvAppHost> {
  final _hostKey = GlobalKey<EvTvAppHostState>();
  late final EvTvNavController _nav = _createNavController();

  EvTvNavController _createNavController() {
    if (widget.initialRoute is EvTvVocabRoute) {
      final nav = EvTvNavController(
        initialRoute: const EvTvHomeRoute(),
        idle: widget.services.idle,
      );
      nav.push(const EvTvVocabRoute());
      return nav;
    }
    return EvTvNavController(
      initialRoute: widget.initialRoute,
      idle: widget.services.idle,
    );
  }
  late AccountSnapshot _lastAccount;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  Object? _menuToken;
  int? _lastQaRunId;

  @override
  void initState() {
    super.initState();
    _lastAccount = widget.services.accounts.snapshot;
    EvTvShaderWarmup.schedule();
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleTvBack() : false,
    );
    _attachAccounts(widget.services);
    EvTvQa.current.addListener(_onQaChanged);
    _scheduleQaRunIfNeeded();
  }

  void _attachAccounts(EmbyViewServices services) {
    unawaited(_accountsSub?.cancel());
    _accountsSub = services.accounts.changes.listen((next) {
      if (EvTvQa.accountIdentityChanged(_lastAccount, next)) {
        _lastAccount = next;
        EvTvQa.handleAccountChanged();
      } else {
        _lastAccount = next;
      }
    });
  }

  void _onQaChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {});
        _scheduleQaRunIfNeeded();
      });
      return;
    }
    setState(() {});
    _scheduleQaRunIfNeeded();
  }

  void _scheduleQaRunIfNeeded() {
    final run = EvTvQa.current.value;
    if (run == null || run.ended || run.runId == _lastQaRunId) return;
    if (widget.initialRoute is EvTvVocabRoute && run.spec.start.routeSpec == 'vocab') {
      _lastQaRunId = run.runId;
      return;
    }
    if (run.spec.start.isPlayback && widget.services.openPlayer == null && widget.services.playback == null) {
      return;
    }
    _lastQaRunId = run.runId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || run.ended) return;
      unawaited(EvTvQa.dispatchRun(
        run: run,
        context: context,
        nav: _nav,
        services: widget.services,
        closeActivePlayer: () => _closeTvActivePlayer(context),
      ));
    });
  }

  @override
  void didUpdateWidget(_EmbyViewTvAppHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services, widget.services)) {
      _nav.attachIdle(widget.services.idle);
      final next = widget.services.accounts.snapshot;
      if (EvTvQa.accountIdentityChanged(_lastAccount, next)) {
        _lastAccount = next;
        EvTvQa.handleAccountChanged();
      } else {
        _lastAccount = next;
      }
      _attachAccounts(widget.services);
      _scheduleQaRunIfNeeded();
    }
  }

  bool _handleTvBack() {
    final player = EvPlayer.activePlayerActions;
    if (player != null) {
      final backHandler = player.handleBack ?? player.closePlayer;
      if (backHandler != null) {
        backHandler();
        return true;
      }
    }
    if (_hostKey.currentState?.handleBack() ?? false) return true;
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.pop();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    EvTvQa.current.removeListener(_onQaChanged);
    unawaited(_accountsSub?.cancel());
    _nav.dispose();
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.services.host;
    final child = EvTvAppHost(
      key: _hostKey,
      services: _qaServicesFor(widget.services),
      initialRoute: widget.initialRoute,
      navController: _nav,
      loginBackendBuilder: _createTvLoginBackend,
      onLoginSignedIn: _handleTvLoginSignedIn,
      onCloseActivePlayer: () => _closeTvActivePlayer(context),
      onColdStartUserSelected: (ctx) {
        final router = GoRouter.maybeOf(ctx);
        if (router == null) return false;
        router.go(embyViewHomePath);
        return true;
      },
    );
    return EmbyViewAutoHideCursor(
      enabled: PlatformDetection.isWindows || host?.gamepadPrimary == true,
      gamepadInputEvents: host is WindowsEmbyViewHost
          ? host.gamepadInputEvents
          : null,
      child: child,
    );
  }
}

/// Hosts standalone [PhoneLoginView] and wires Android phone system back via [EvMenuChannel].
class EmbyViewPhoneLoginHost extends StatefulWidget {
  const EmbyViewPhoneLoginHost({
    super.key,
    required this.services,
    required this.initialStep,
    this.backend,
    this.initialServerId,
    this.onSignedIn,
  });

  final EmbyViewServices services;
  final EvLoginBackend? backend;
  final EvLoginStep initialStep;
  final String? initialServerId;
  final VoidCallback? onSignedIn;

  @override
  State<EmbyViewPhoneLoginHost> createState() => _EmbyViewPhoneLoginHostState();
}

class _EmbyViewPhoneLoginHostState extends State<EmbyViewPhoneLoginHost> {
  final _loginKey = GlobalKey<PhoneLoginViewState>();
  Object? _menuToken;

  @override
  void initState() {
    super.initState();
    PhonePortraitOrientation.acquire(this);
    _menuToken = EvMenuChannel.instance.registerHandler(_handleMenuAction);
  }

  bool _handleMenuAction(String action, EvMenuActionSource _) {
    if (action != EvMenuAction.back) return false;
    return _loginKey.currentState?.handleBack() ?? false;
  }

  @override
  void dispose() {
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    PhonePortraitOrientation.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EvThemeScope(
    preferences: widget.services.preferences,
    child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _loginKey.currentState?.handleBack();
      },
      child: PhoneLoginView(
        key: _loginKey,
        services: widget.services,
        backend: widget.backend,
        initialStep: widget.initialStep,
        initialServerId: widget.initialServerId,
        onSignedIn: widget.onSignedIn,
      ),
    ),
  );
}

/// Hosts standalone [EvTvLoginPage] and wires Android TV system back via [EvMenuChannel].
class EmbyViewTvLoginHost extends StatefulWidget {
  const EmbyViewTvLoginHost({
    super.key,
    required this.services,
    required this.initialStep,
    this.backend,
    this.initialServerId,
    this.onSignedIn,
  });

  final EmbyViewServices services;
  final EvLoginBackend? backend;
  final EvLoginStep initialStep;
  final String? initialServerId;
  final VoidCallback? onSignedIn;

  @override
  State<EmbyViewTvLoginHost> createState() => _EmbyViewTvLoginHostState();
}

class _EmbyViewTvLoginHostState extends State<EmbyViewTvLoginHost> {
  final _loginKey = GlobalKey<EvTvLoginPageState>();
  Object? _menuToken;
  StreamSubscription<EmbyViewHostSnapshot>? _hostSub;
  late EmbyViewHostSnapshot _hostSnapshot =
      widget.services.host?.snapshot ?? const EmbyViewHostSnapshot();
  bool _backConfirmVisible = false;
  Timer? _backConfirmTimer;

  @override
  void initState() {
    super.initState();
    EvTvShaderWarmup.schedule();
    _menuToken = EvMenuChannel.instance.registerHandler(_handleMenuAction);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    _attachHost(widget.services.host);
  }

  @override
  void didUpdateWidget(EmbyViewTvLoginHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services.host, widget.services.host)) {
      _attachHost(widget.services.host);
    }
  }

  void _attachHost(EmbyViewHost? host) {
    unawaited(_hostSub?.cancel());
    _hostSub = null;
    _hostSnapshot = host?.snapshot ?? const EmbyViewHostSnapshot();
    if (!_hostSnapshot.exitsToLauncher && _backConfirmVisible) {
      _dismissBackConfirm();
    }
    if (host != null) {
      _hostSub = host.changes.listen((next) {
        if (!mounted) return;
        setState(() => _hostSnapshot = next);
        if (!next.exitsToLauncher && _backConfirmVisible) {
          _dismissBackConfirm();
        }
      });
    }
  }

  void _showBackConfirm() {
    _backConfirmTimer?.cancel();
    if (mounted) setState(() => _backConfirmVisible = true);
    _backConfirmTimer = Timer(const Duration(seconds: 3), _dismissBackConfirm);
  }

  void _dismissBackConfirm() {
    _backConfirmTimer?.cancel();
    _backConfirmTimer = null;
    if (mounted && _backConfirmVisible) {
      setState(() => _backConfirmVisible = false);
    }
  }

  bool _handleBack() {
    if (_loginKey.currentState?.handleBack() ?? false) {
      _dismissBackConfirm();
      return true;
    }
    final host = widget.services.host;
    if (host != null && host.exitsToLauncher) {
      if (_backConfirmVisible) {
        _dismissBackConfirm();
        unawaited(host.exit());
        return true;
      }
      _showBackConfirm();
      return true;
    }
    return false;
  }

  bool _handleMenuAction(String action, EvMenuActionSource _) {
    if (action != EvMenuAction.back) return false;
    _handleBack();
    return true;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    final editing = EvTvGamepadMapper.isTextInputFocused();
    if (event is KeyDownEvent &&
        _backConfirmVisible &&
        !EvTvGamepadMapper.isBackEvent(event, isEditingText: editing)) {
      _dismissBackConfirm();
    }
    if (FocusManager.instance.primaryFocus == null &&
        EvTvGamepadMapper.isBackEvent(event, isEditingText: false)) {
      return _handleBack();
    }
    return false;
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    final editing = EvTvGamepadMapper.isTextInputFocused();
    if (EvTvGamepadMapper.isBackEvent(event, isEditingText: editing)) {
      return _handleBack() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && _backConfirmVisible) {
      _dismissBackConfirm();
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _backConfirmTimer?.cancel();
    _backConfirmTimer = null;
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    unawaited(_hostSub?.cancel());
    _hostSub = null;
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.services.host;
    final child = Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: _handleKeyEvent,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _handleBack();
        },
        child: EvThemeScope(
          preferences: widget.services.preferences,
          host: widget.services.host,
          child: Builder(
            builder: (ctx) {
              final scale = EvTvScale.of(ctx);
              return Stack(
                fit: StackFit.expand,
                children: [
                  EvTvLoginPage(
                    key: _loginKey,
                    services: widget.services,
                    backend: widget.backend,
                    initialStep: widget.initialStep,
                    initialServerId: widget.initialServerId,
                    onSignedIn: widget.onSignedIn,
                  ),
                  if (_backConfirmVisible)
                    Positioned(
                      left: scale.safeHorizontal,
                      right: scale.safeHorizontal,
                      top: scale.px4k(270),
                      child: IgnorePointer(
                        child: Center(
                          child: EvTvBackConfirmCapsule(
                            profile: _hostSnapshot.gamepadProfile,
                            launcherName: _hostSnapshot.launcherName,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    return EmbyViewAutoHideCursor(
      enabled: PlatformDetection.isWindows || host?.gamepadPrimary == true,
      gamepadInputEvents: host is WindowsEmbyViewHost
          ? host.gamepadInputEvents
          : null,
      child: child,
    );
  }
}

Widget _buildTvAppHost(
  BuildContext context,
  EmbyViewServices services, {
  EvTvRoute initialRoute = const EvTvHomeRoute(),
}) => _EmbyViewTvAppHost(
  services: services,
  initialRoute: initialRoute,
);

EmbyViewRegistration _registerTv(EmbyViewRegistration registration) {
  evTvRegisterPlayerDrawerSlots();
  evTvRegisterPlayerPanelSlots();
  evTvRegisterLearningSlots();
  registration.tvHome = (context, services) => _buildTvAppHost(context, services);
  registration.tvLearning = (context, services) => _buildTvAppHost(
    context,
    services,
    initialRoute: const EvTvVocabRoute(),
  );
  registration.tvLogin = (context, services, {required initialStep, serverId}) =>
      EmbyViewTvLoginHost(
        services: services,
        backend: _createTvLoginBackend(),
        initialStep: initialStep,
        initialServerId: serverId,
        onSignedIn: () => unawaited(_handleTvLoginSignedIn(context)),
      );
  Widget tvHost(EvTvRoute route) =>
      _EmbyViewHome(registration: registration, initialTvRoute: route);
  registration.tvRoutes.addAll([
    GoRoute(
      path: 'wall',
      builder: (_, state) {
        final dest = _wallDestinationFromRoute(state);
        final zoneId = switch (dest.query.scope) {
          ZoneWallScope(:final zoneId) when zoneId.isNotEmpty => zoneId,
          _ => null,
        };
        return tvHost(EvTvWallRoute(dest.query, zoneId: zoneId, title: dest.title));
      },
    ),
    GoRoute(
      path: 'detail/:itemId',
      builder: (_, state) {
        final id = state.pathParameters['itemId'] ?? '';
        return tvHost(id.isNotEmpty ? EvTvDetailRoute(id) : const EvTvHomeRoute());
      },
    ),
    GoRoute(
      path: 'collection/:collectionId',
      builder: (_, state) {
        final id = state.pathParameters['collectionId'] ?? '';
        return tvHost(id.isNotEmpty ? EvTvCollectionRoute(id) : const EvTvHomeRoute());
      },
    ),
    GoRoute(
      path: 'person/:personId',
      builder: (_, state) {
        final id = state.pathParameters['personId'] ?? '';
        final qp = state.uri.queryParameters;
        return tvHost(id.isNotEmpty
            ? EvTvPersonRoute(id, name: qp['name'], roleHint: qp['role'])
            : const EvTvHomeRoute());
      },
    ),
    GoRoute(
      path: 'search',
      builder: (_, state) {
        final qp = state.uri.queryParameters;
        return tvHost(EvTvSearchRoute(
          zoneId: qp['zone']?.isNotEmpty == true ? qp['zone'] : null,
          initialQuery: qp['q'],
        ));
      },
    ),
    GoRoute(
      path: 'settings',
      builder: (_, state) => tvHost(
        EvTvSettingsRoute(initialSection: state.uri.queryParameters['section']),
      ),
    ),
    GoRoute(
      path: 'users',
      builder: (_, _) => tvHost(const EvTvUsersRoute()),
    ),
    GoRoute(
      path: 'learning',
      builder: (context, _) => ValueListenableBuilder<EmbyViewEntry?>(
        valueListenable: _installedEntry,
        builder: (ctx, entry, _) {
          final services = entry?.services;
          if (services == null || registration.tvLearning == null) {
            return const SizedBox.shrink();
          }
          return registration.tvLearning!(ctx, services);
        },
      ),
    ),
  ]);
  return registration;
}

final _installedEntry = ValueNotifier<EmbyViewEntry?>(null);

EmbyViewRegistration _registerStageThree(EmbyViewRegistration registration) {
  EvPlayer.pageBuilder = (context, session, {origin, art}) =>
      buildEmbyViewPlayer(
        context,
        session,
        origin: origin,
        art: art,
        registration: registration,
      );
  registration.stageThreeHome = (context, services) =>
      _buildStageThreeShell(services);
  registration.stageThreeRoutes.addAll([
    GoRoute(
      path: 'zone/:zoneId',
      builder: (context, state) {
        final zoneId = state.pathParameters['zoneId'] ?? '';
        return _EmbyViewRouteHost(
          destination: zoneId.isNotEmpty
              ? EvZoneDestination(zoneId)
              : const EvHomeDestination(),
        );
      },
    ),
    GoRoute(
      path: 'wall',
      builder: (context, state) => _EmbyViewRouteHost(
        destination: _wallDestinationFromRoute(state),
      ),
    ),
  ]);
  return registration;
}

EmbyViewRegistration _registerStageFour(EmbyViewRegistration registration) {
  registration.stageFourRoutes.addAll([
    GoRoute(path: 'detail/:itemId', builder: (_, s) {
      final id = s.pathParameters['itemId'] ?? '';
      return _EmbyViewRouteHost(initialEntry: id.isNotEmpty ? _S4Detail(0, id) : null);
    }),
    GoRoute(path: 'collection/:collectionId', builder: (_, s) {
      final id = s.pathParameters['collectionId'] ?? '';
      return _EmbyViewRouteHost(initialEntry: id.isNotEmpty ? _S4Collection(0, id) : null);
    }),
    GoRoute(path: 'person/:personId', builder: (_, s) {
      final id = s.pathParameters['personId'] ?? '';
      final qp = s.uri.queryParameters;
      return _EmbyViewRouteHost(
        initialEntry: id.isNotEmpty ? _S4Person(0, id, name: qp['name'], roleHint: qp['role']) : null,
      );
    }),
    GoRoute(path: 'search', builder: (_, s) {
      final qp = s.uri.queryParameters;
      return _EmbyViewRouteHost(initialEntry: _S4Search(0, zoneId: qp['zone']?.isNotEmpty == true ? qp['zone'] : null, initialQuery: qp['q']));
    }),
    GoRoute(path: 'settings', builder: (_, s) {
      final qp = s.uri.queryParameters;
      final sec = EvSettingsSection.values.where((v) => v.name == qp['section']).firstOrNull ?? EvSettingsSection.account;
      return _EmbyViewRouteHost(initialEntry: _S4Settings(0, section: sec, openZoneEditor: qp['zedit'] == '1' || qp['zedit'] == 'true'));
    }),
    GoRoute(path: 'users', builder: (_, _) => const _EmbyViewRouteHost(initialEntry: _S4Users(0))),
    GoRoute(path: 'vocab', builder: (_, _) => const _EmbyViewRouteHost(initialEntry: _S4Vocab(0))),
  ]);
  return registration;
}

EmbyViewRegistration _registerStageFive(EmbyViewRegistration registration) {
  registration.stageFivePlayer = (context, session, {origin, art}) =>
      buildStageFivePlayerPage(
        context,
        session,
        origin: origin,
        art: art,
      );
  return registration;
}

/// Builds the shared [EvPlayerPage] for Stage 5 registrations.
///
/// On Android TV, enables transparent video surface pass-through for the
/// layered native video view and wraps the page with the post-exit back guard.
Widget buildStageFivePlayerPage(
  BuildContext context,
  PlaybackSession session, {
  Rect? origin,
  CardArtwork? art,
  bool? isAndroidTvOverride,
  AndroidTvPlayerBackGuard? backGuard,
}) {
  final playback =
      EvScope.maybeOf(context)?.services.playback ??
      installedEmbyViewEntry?.services.playback;
  final native = session is MoonfinPlaybackSession
      ? session.native
      : (playback is MoonfinPlaybackAdapter ? playback.native : null);
  final androidTv = isAndroidTvOverride ?? isEmbyViewAndroidTv;
  final page = EvPlayerPage(
    session: session,
    origin: origin,
    art: art,
    clipCapturer: native is MacClipNativePlayback ? native : null,
    transparentVideoSurface: androidTv,
    onChromeLayoutChanged: androidTv
        ? (layout) => unawaited(
            session.setSubtitleSafeInsets(
              resolveAndroidTvSubtitleSafeInsets(layout),
            ),
          )
        : null,
  );
  if (!androidTv) return page;
  return _AndroidTvPlayerBackGuardScope(
    guard: backGuard,
    onDispose: () => unawaited(session.setSubtitleSafeInsets(EdgeInsets.zero)),
    child: page,
  );
}

Widget _buildStageThreeShell(
  EmbyViewServices services, {
  EvShellDestination? initialDestination,
  _S4Entry? initialEntry,
  bool showOnboardingOverlay = true,
}) => _StageFourShellHost(
  services: services,
  initialDestination: initialDestination,
  initialEntry: initialEntry,
  showOnboardingOverlay: showOnboardingOverlay,
);

/// Test and smoke-verification helper mounting the full Stage 4 EmbyView host.
Widget buildStageFourTestShell({
  required EmbyViewServices services, EvShellDestination? initialDestination,
  String? initialDetailId, bool openVersionPopoverOnMount = false,
  String? initialCollectionId, String? initialPersonId, String? initialPersonName,
  bool initialSearch = false, EvSettingsSection? initialSettings,
  bool initialUsers = false, bool initialVocab = false, bool openZoneEditorOnMount = false,
  bool showOnboardingOverlay = false,
  EvShellController? shellController,
  EvNoticeState? initialNotice,
  bool initialShortcutsOpen = false,
  Future<void> Function()? onExportDiagnostics,
  VoidCallback? onSignedOutToUserPicker,
  VoidCallback? onSwitchServer,
  VoidCallback? onAddAccount,
}) => KeyedSubtree(
  key: ValueKey(services.sessionId),
  child: _StageFourShellHost(
    services: services, initialDestination: initialDestination,
    initialEntry: initialDetailId != null
        ? _S4Detail(0, initialDetailId, openVersionPopover: openVersionPopoverOnMount)
        : initialCollectionId != null
        ? _S4Collection(0, initialCollectionId)
        : initialPersonId != null
        ? _S4Person(0, initialPersonId, name: initialPersonName)
        : initialSearch ? const _S4Search(0)
        : initialSettings != null ? _S4Settings(0, section: initialSettings, openZoneEditor: openZoneEditorOnMount)
        : initialUsers ? const _S4Users(0)
        : initialVocab ? const _S4Vocab(0) : null,
    showOnboardingOverlay: showOnboardingOverlay,
    shellController: shellController,
    initialNotice: initialNotice,
    initialShortcutsOpen: initialShortcutsOpen,
    onExportDiagnostics: onExportDiagnostics,
    onSignedOutToUserPicker: onSignedOutToUserPicker,
    onSwitchServer: onSwitchServer,
    onAddAccount: onAddAccount,
  ),
);

Future<void> _macWin(Future<void> Function() action) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
  try { await action(); } catch (_) {}
}

Widget _buildMacWindowDragArea(BuildContext _) => GestureDetector(
  key: const Key('ev_topbar_drag_area'),
  behavior: HitTestBehavior.translucent,
  onPanStart: (_) => unawaited(_macWin(windowManager.startDragging)),
  onDoubleTap: () => unawaited(_macWin(() async => (await windowManager.isMaximized()) ? windowManager.unmaximize() : windowManager.maximize())),
);

class _StageThreeRuntime {
  _StageThreeRuntime(this.sessionId, EmbyViewServices services) : stage = EvStageController() {
    immersion = Immersion(stage: stage, services: services);
  }
  static _StageThreeRuntime? _active;
  final String? sessionId;
  final EvStageController stage;
  late final Immersion immersion;
  int refs = 0;
  bool _disposed = false;

  static _StageThreeRuntime acquire(EmbyViewServices services) {
    final cur = _active;
    if (cur != null && !cur._disposed && cur.sessionId == services.sessionId) {
      cur.refs++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!cur._disposed) unawaited(cur.immersion.rebind(services));
      });
      if (cur.refs > 1) unawaited(cur.immersion.stopAll());
      return cur;
    }
    if (cur != null && !cur._disposed) unawaited(cur.immersion.stopAll());
    return _active = _StageThreeRuntime(services.sessionId, services)..refs = 1;
  }

  void release() {
    if (--refs <= 0) {
      if (identical(_active, this)) _active = null;
      if (!_disposed) { _disposed = true; immersion.dispose(); stage.dispose(); }
    } else if (!_disposed) {
      unawaited(immersion.stopAll());
    }
  }
}

sealed class _S4Entry { const _S4Entry(this.id); final int id; }
final class _S4Detail extends _S4Entry { const _S4Detail(super.id, this.itemId, {this.openVersionPopover = false}); final String itemId; final bool openVersionPopover; }
final class _S4Collection extends _S4Entry { const _S4Collection(super.id, this.collectionId); final String collectionId; }
final class _S4Person extends _S4Entry { const _S4Person(super.id, this.personId, {this.name, this.roleHint, this.sourceItem}); final String personId; final String? name, roleHint; final MediaCard? sourceItem; }
final class _S4Search extends _S4Entry { const _S4Search(super.id, {this.zoneId, this.initialQuery}); final String? zoneId, initialQuery; }
final class _S4Settings extends _S4Entry { const _S4Settings(super.id, {this.section = EvSettingsSection.account, this.openZoneEditor = false}); final EvSettingsSection section; final bool openZoneEditor; }
final class _S4Users extends _S4Entry { const _S4Users(super.id); }
final class _S4Vocab extends _S4Entry { const _S4Vocab(super.id); }
final class _S4Downloads extends _S4Entry { const _S4Downloads(super.id); }
final class _S4Wall extends _S4Entry { const _S4Wall(super.id, this.query, {this.title}); final WallQuery query; final String? title; }

typedef _StageSnap = ({
  EvStageMode mode, ArtworkPlan? baseBackdrop, double scrollProgress, bool detailNoBlur, Color? ambientColor,
  bool scrolled, double topFade, EvChromeTitlePlate? titlePlate, List<Widget> rightActions,
  bool hideTabs, bool hideAvatar, bool showBack,
});

class _StageFourShellHost extends StatefulWidget {
  const _StageFourShellHost({
    required this.services,
    this.initialDestination,
    this.initialEntry,
    this.showOnboardingOverlay = true,
    this.shellController,
    this.initialNotice,
    this.initialShortcutsOpen = false,
    this.onExportDiagnostics,
    this.onSignedOutToUserPicker,
    this.onSwitchServer,
    this.onAddAccount,
  });
  final EmbyViewServices services;
  final EvShellDestination? initialDestination;
  final _S4Entry? initialEntry;
  final bool showOnboardingOverlay;
  final EvShellController? shellController;
  final EvNoticeState? initialNotice;
  final bool initialShortcutsOpen;
  final Future<void> Function()? onExportDiagnostics;
  final VoidCallback? onSignedOutToUserPicker;
  final VoidCallback? onSwitchServer;
  final VoidCallback? onAddAccount;
  @override State<_StageFourShellHost> createState() => _StageFourShellHostState();
}

class _StageFourShellHostState extends State<_StageFourShellHost> {
  late _StageThreeRuntime _runtime;
  late EvShellController _shell;
  late bool _ownsShell;
  NavLogic? _nav;
  bool _syncingNav = false;
  List<NavDestination> _lastNavStack = const [];
  final ValueNotifier<int> _railWake = ValueNotifier<int>(0);
  late EvShellDestination _lastShellDest;
  late List<ZoneTile> _lastShellZones;
  late bool _lastShortcutsOpen;
  EvNoticeState? _lastNotice;
  String? _lastSignedInSessionId;
  String? _lastSignedInUserId;
  late LocalPreferences _prefs;
  late AccountSnapshot _account;
  ShellLogic? _shellLogic;
  EvDownloadsPort? _downloadsPort;
  LivingRoomLogic? _livingRoom;
  StreamSubscription<void>? _guideSub;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  StreamSubscription<ConnectionNoticeEvent>? _noticeSub;
  Object? _menuToken;
  final _quickLook = EvQuickLookController(), _palette = EvCommandPaletteController();
  final _shellScope = FocusScopeNode(debugLabel: 'ev_shell_scope');
  final _s4Scope = FocusScopeNode(debugLabel: 'ev_stage4_scope'), _s4MenuScope = FocusScopeNode(debugLabel: 'ev_stage4_menu_scope');
  final _s4TopBarSearchFocus = FocusNode(debugLabel: 'ev_stage4_topbar_search');
  final _fences = EvFocusFenceRegistry();
  final List<({_S4Entry entry, _StageSnap? saved, FocusNode? savedFocus})> _s4Stack = [];
  bool _shellMounted = true, _avatarMenuOpen = false, _onboardingDismissedLocally = false;
  int _nextEntryId = 1, _zonesToken = 0;

  @override
  void initState() {
    super.initState();
    _runtime = _StageThreeRuntime.acquire(widget.services);
    _lastSignedInSessionId = widget.services.sessionId;
    _lastSignedInUserId = widget.services.accounts.snapshot.current?.id;
    _ownsShell = widget.shellController == null;
    _shell = widget.shellController ??
        EvShellController(initial: widget.initialDestination ?? const EvHomeDestination());
    _bindShellCallbacks(_shell);
    if (widget.initialNotice != null) {
      _shell.showNotice(widget.initialNotice!);
    }
    if (widget.initialShortcutsOpen) {
      _shell.showShortcuts();
    }
    _lastShellDest = _shell.current;
    _lastShellZones = _shell.zones;
    _lastShortcutsOpen = _shell.shortcutsOpen;
    _lastNotice = _shell.notice;
    _shell.addListener(_onShellChanged);
    _quickLook.addListener(_onHostOverlayChanged);
    _palette.addListener(_onHostOverlayChanged);
    if (widget.initialEntry != null) { _s4Stack.add((entry: widget.initialEntry!, saved: null, savedFocus: null)); _shellMounted = false; }
    _attachServices(widget.services);
    _recreateNav(widget.services);
    HardwareKeyboard.instance.addHandler(_onGlobalHardwareKey);
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => _shell.handleMenuAction(action),
    );
    EvDiagnosticsLog.instance.record(
      'app',
      'shell_init',
      details: {
        'version': EvBuildInfo.current.version,
        'destination': _shell.current.viewKey,
        'signedIn': widget.services.signedIn,
        'theme': _prefs.theme.name,
      },
    );
    if (_s4Stack.isNotEmpty) _focusStageFourLater();
  }

  void _bindShellCallbacks(EvShellController shell) {
    shell.onOpenDetail = _openDetail;
    shell.onOpenCollection = _openCollection;
    shell.onOpenPerson = _openPerson;
    shell.onOpenWall = _openWall;
    shell.onOpenSearch = _openSearch;
    shell.onOpenDownloads = _openDownloads;
    shell.onOpenSettings = _openSettings;
    shell.onOpenPlaySettings = () => _openSettings(section: EvSettingsSection.play);
    shell.onOpenAbout = () => _openSettings(section: EvSettingsSection.about);
    shell.onOpenServerSettings = () => _openSettings(section: EvSettingsSection.account);
    shell.onOpenUsers = _openUsers;
    shell.onOpenVocab = _openVocab;
    shell.onOpenLook = () => _openSettings(section: EvSettingsSection.look);
    shell.onManageZones = () => _openSettings(section: EvSettingsSection.zones);
    shell.onSignedOutToUserPicker = _handleSignedOutToUserPicker;
    shell.onSignOut = _handleMenuSignOut;
    shell.onSwitchServer = _handleSwitchServer;
    shell.onAddAccount = _handleAddAccount;
    shell.onToggleCommandPalette = _toggleCommandPalette;
    shell.onBack = _handleUnifiedBack;
    shell.registerTopRightSearchFocus(this, _focusS4TopRightSearch);
    shell.onGoHome = () => _returnToShell(const EvHomeDestination(), _shell.goHome, resetHero: true);
    shell.onOpenZoneById = (z) => _returnToShell(EvZoneDestination(z), () => _shell.openZone(z));
    shell.onExportDiagnostics = _handleExportDiagnostics;
    shell.onRetryConnection = _handleRetryConnection;
  }

  void _attachServices(EmbyViewServices services) {
    _shellLogic?.dispose();
    _shellLogic = ShellLogic(
      services: services,
      onNavigate: (dest, _) {
        if (dest == ShellDestination.loginUsers) {
          _handleSignedOutToUserPicker();
        }
      },
    );
    unawaited(_prefsSub?.cancel());
    unawaited(_accountsSub?.cancel());
    unawaited(_noticeSub?.cancel());
    _noticeSub = null;
    _prefs = services.preferences.current; _account = services.accounts.snapshot;
    unawaited(EvMenuChannel.instance.syncShortcuts(_prefs.shortcuts));
    _prefsSub = services.preferences.changes.listen((next) {
      String sig(List<ZonePreference> zs) => zs.map((z) => '${z.id}:${z.name}:${z.iconKey}:${z.colorSlot}').join('|');
      final zc = sig(_prefs.zones) != sig(next.zones);
      final sc = _prefs.shortcuts != next.shortcuts;
      if (!mounted) return;
      setState(() => _prefs = next);
      if (zc && !_shellMounted) unawaited(_loadZones(services, force: true));
      if (sc) unawaited(EvMenuChannel.instance.syncShortcuts(next.shortcuts));
    });
    _accountsSub = services.accounts.changes.listen((next) { if (mounted) setState(() => _account = next); });
    _noticeSub = services.accounts.connectionNotices.listen(
      _shell.handleConnectionNotice,
    );
    _bindDownloadsPort();
    _attachLivingRoom(services);
    if (!_shellMounted && _shell.zones.isEmpty) unawaited(_loadZones(services, force: false));
  }

  void _bindDownloadsPort({bool deferSync = false}) {
    final next = widget.services.supportsDownloads ? evCurrentDownloadsPort() : null;
    if (!identical(_downloadsPort, next)) {
      _downloadsPort?.removeListener(_onDownloadsChanged);
      _downloadsPort = next;
      _downloadsPort?.addListener(_onDownloadsChanged);
      if (deferSync) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncNavDownloads();
        });
      } else {
        _syncNavDownloads();
      }
    } else if (!deferSync) {
      _syncNavDownloads();
    }
  }

  void _onDownloadsChanged() {
    _syncNavDownloads();
    _safeSetState();
  }

  void _syncNavDownloads() {
    final active = _downloadsPort?.hasActiveTransfer ?? false;
    _nav?.setDownloadActivity(active: active);
  }

  void _attachLivingRoom(EmbyViewServices services) {
    _detachLivingRoom();
    final winHost = services.host;
    if (winHost is! WindowsEmbyViewHost) return;
    final lr = LivingRoomLogic(
      host: winHost,
      preferences: services.preferences,
      gamepadInputEvents: winHost.gamepadInputEvents,
      playbackSession: EvPlayer.activeSessionListenable.value,
    );
    _livingRoom = lr;
    lr.state.addListener(_onLivingRoomChanged);
    _guideSub = lr.openGamepadGuide.listen((_) {
      if (mounted) _shell.showShortcuts(gamepad: true);
    });
    EvPlayer.activeSessionListenable.addListener(_onActivePlaybackChanged);
  }

  void _detachLivingRoom() {
    if (_livingRoom == null) return;
    EvPlayer.activeSessionListenable.removeListener(_onActivePlaybackChanged);
    unawaited(_guideSub?.cancel());
    _guideSub = null;
    _livingRoom!.state.removeListener(_onLivingRoomChanged);
    _livingRoom!.dispose();
    _livingRoom = null;
    EvPlayer.setPersistentNotice(null);
  }

  void _onActivePlaybackChanged() =>
      _livingRoom?.bindPlayback(EvPlayer.activeSessionListenable.value);

  void _onLivingRoomChanged() {
    final notice = _livingRoom?.state.value.disconnectNotice;
    EvPlayer.setPersistentNotice(
      notice == LivingRoomDisconnectNotice.playerPaused
          ? const EvPlayerNotice(
              message: '手柄已断开 · 已暂停，连上后按播放继续',
              icon: EvIcons.warn,
              iconColor: Color(0xFFFFB547),
            )
          : null,
    );
    if (mounted) setState(() {});
  }

  void _recreateNav(EmbyViewServices services) {
    _downloadsPort?.removeListener(_onDownloadsChanged);
    _downloadsPort = null;
    _nav?.removeListener(_onNavChanged);
    _nav?.dispose();
    final nav = NavLogic.forServices(
      services,
      zones: _shell.zones,
      rootBackPolicy: services.host is WindowsEmbyViewHost
          ? RootBackPolicy.confirmExit
          : isEmbyViewAndroidTv
          ? RootBackPolicy.system
          : RootBackPolicy.collapseRail,
    );
    _seedNavFromCurrent(nav);
    _nav = nav;
    _shell.navLogic = nav;
    _lastNavStack = nav.state.stack;
    nav.addListener(_onNavChanged);
    _syncNavDownloads();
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

  void _safeSetState() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void _seedNavFromCurrent(NavLogic nav) {
    switch (_shell.current) {
      case EvHomeDestination():
        break;
      case EvZoneDestination(:final zoneId):
        nav.selectChannel(NavZone(zoneId));
      case EvWallDestination(:final query, :final title):
        if (query.scope is FavoritesWallScope) {
          nav.selectChannel(NavFavorites(query: query));
        } else if (query.scope is ZoneWallScope) {
          nav.openPanelWall(query, title: title);
        } else {
          nav.push(NavWall(query, title: title));
        }
    }
    for (final item in _s4Stack) {
      nav.push(_navDestForS4(item.entry));
    }
  }

  NavDestination _navDestForS4(_S4Entry entry) => switch (entry) {
    _S4Detail(:final itemId) => NavDetail(itemId),
    _S4Collection(:final collectionId) => NavCollection(collectionId),
    _S4Person(:final personId, :final name, :final roleHint, :final sourceItem) =>
      NavPerson(personId, name: name, roleHint: roleHint, sourceItem: sourceItem),
    _S4Search() => const NavSearch(),
    _S4Wall(:final query, :final title) =>
      query.scope is FavoritesWallScope ? NavFavorites(query: query) : NavWall(query, title: title),
    _S4Settings() => const NavPage('settings'),
    _S4Users() => const NavPage('users'),
    _S4Vocab() => const NavPage('vocab'),
    _S4Downloads() => const NavPage('downloads'),
  };

  void _onNavChanged() {
    if (!mounted) return;
    final nav = _nav;
    if (nav == null) return;
    final stack = nav.state.stack;
    if (_syncingNav) {
      _lastNavStack = stack;
      _safeSetState();
      return;
    }
    final stackChanged = !_sameNavRouteStack(_lastNavStack, stack);
    _lastNavStack = stack;
    if (!stackChanged) {
      _safeSetState();
      return;
    }
    final cur = stack.last;

    if (cur is NavSearch && stack.length == 1) {
      _closeOverlays(rebuild: false);
      if (_s4Stack.length != 1 || _s4Stack.last.entry is! _S4Search) {
        _s4Stack
          ..clear()
          ..add((entry: _S4Search(_nextEntryId++), saved: null, savedFocus: null));
        _shellMounted = false;
      }
      _safeSetState();
      _focusStageFourLater();
      return;
    }

    final allShell = stack.every(
      (d) => d is NavHome || d is NavZone || d is NavFavorites || d is NavWall,
    );
    if (allShell) {
      final mapped = <EvShellDestination>[
        for (final d in stack)
          switch (d) {
            NavHome() => const EvHomeDestination(),
            NavZone(:final zoneId) => EvZoneDestination(zoneId),
            NavFavorites(:final query) => EvWallDestination(query, title: '收藏'),
            NavWall(:final query, :final title) => EvWallDestination(query, title: title),
            _ => const EvHomeDestination(),
          },
      ];
      _closeOverlays(rebuild: false);
      final wasS4 = _s4Stack.isNotEmpty;
      if (wasS4) {
        _s4Stack.clear();
        _shellMounted = true;
      }
      _syncingNav = true;
      try {
        _shell.replaceStack(mapped);
      } finally {
        _syncingNav = false;
      }
      if (cur is NavHome) _resetHeroStage();
      _safeSetState();
      _restoreActiveContentFocus();
      return;
    }

    // Wall pushed on top of a stage-4 page switched via LB/RB
    if (cur is NavWall && _s4Stack.isNotEmpty && _s4Stack.last.entry is _S4Wall) {
      final top = _s4Stack.last;
      _s4Stack[_s4Stack.length - 1] = (
        entry: _S4Wall(_nextEntryId++, cur.query, title: cur.title),
        saved: top.saved,
        savedFocus: top.savedFocus,
      );
      _safeSetState();
      return;
    }

    _safeSetState();
  }

  void _wakeRail() {
    if (mounted) _railWake.value++;
  }

  Future<void> _loadZones(EmbyViewServices services, {required bool force}) async {
    final data = services.data;
    if (data == null) return;
    final token = ++_zonesToken;
    try { final loaded = await data.zones(); if (mounted && token == _zonesToken && (loaded.isNotEmpty || force)) _shell.setZones(loaded); }
    catch (_) { if (mounted && token == _zonesToken && force) _shell.setZones(const []); }
  }

  void _scheduleImmersionRebind(EmbyViewServices services) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(widget.services, services)) {
        unawaited(_runtime.immersion.rebind(services));
      }
    });
  }

  @override
  void didUpdateWidget(_StageFourShellHost old) {
    super.didUpdateWidget(old);
    final nextSessionId = widget.services.sessionId;
    final snap = widget.services.accounts.snapshot;
    if (nextSessionId == null &&
        (snap.phase == AccountPhase.switching || snap.phase == AccountPhase.signingIn)) {
      if (!identical(old.services, widget.services)) {
        _scheduleImmersionRebind(widget.services);
        _attachServices(widget.services);
      }
      return;
    }
    if (nextSessionId != null && nextSessionId != _lastSignedInSessionId) {
      final nextUserId = snap.current?.id;
      final isFailedRecoveryOnUsers =
          _s4Stack.lastOrNull?.entry is _S4Users &&
          snap.failure != null &&
          nextUserId == _lastSignedInUserId;
      final stayOnUsersForCallback =
          widget.initialEntry is _S4Users && _s4Stack.lastOrNull?.entry is _S4Users;
      _lastSignedInSessionId = nextSessionId;
      _lastSignedInUserId = nextUserId;
      final prev = _runtime;
      _runtime = _StageThreeRuntime.acquire(widget.services);
      prev.release();
      ++_zonesToken;
      _shell
        ..clearHomeCache()
        ..hasVisibleLibraries = true
        ..setZones(const []);
      if (!isFailedRecoveryOnUsers && !stayOnUsersForCallback) {
        _closeOverlays(rebuild: false);
        _s4Stack.clear();
        _shellMounted = true;
        _shell.goHome();
      }
      _attachServices(widget.services);
      _recreateNav(widget.services);
    } else if (old.services.sessionId != nextSessionId) {
      final prev = _runtime;
      _runtime = _StageThreeRuntime.acquire(widget.services);
      prev.release();
      ++_zonesToken;
      _closeOverlays(rebuild: false);
      _s4Stack.clear();
      _shellMounted = true;
      _shell
        ..clearHomeCache()
        ..hasVisibleLibraries = true
        ..setZones(const [])
        ..goHome();
      _attachServices(widget.services);
      _recreateNav(widget.services);
    } else if (!identical(old.services, widget.services)) {
      _scheduleImmersionRebind(widget.services);
      _attachServices(widget.services);
    }
  }

  bool _focusS4TopRightSearch() {
    if (!mounted || _s4Stack.isEmpty || !_s4TopBarSearchFocus.canRequestFocus) {
      return false;
    }
    _s4TopBarSearchFocus.requestFocus();
    return true;
  }

  @override
  void dispose() {
    _shell.unregisterTopRightSearchFocus(this);
    HardwareKeyboard.instance.removeHandler(_onGlobalHardwareKey);
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    _downloadsPort?.removeListener(_onDownloadsChanged);
    _downloadsPort = null;
    _nav?.removeListener(_onNavChanged);
    if (identical(_shell.navLogic, _nav)) _shell.navLogic = null;
    _nav?.dispose();
    _nav = null;
    _railWake.dispose();
    _shellLogic?.dispose();
    _shellLogic = null;
    _detachLivingRoom();
    unawaited(_prefsSub?.cancel());
    unawaited(_accountsSub?.cancel());
    unawaited(_noticeSub?.cancel());
    _shell.removeListener(_onShellChanged);
    _quickLook.removeListener(_onHostOverlayChanged);
    _palette.removeListener(_onHostOverlayChanged);
    if (_ownsShell) _shell.dispose();
    _quickLook.dispose(); _palette.dispose(); _shellScope.dispose(); _s4Scope.dispose(); _s4MenuScope.dispose(); _s4TopBarSearchFocus.dispose();
    _runtime.release(); super.dispose();
  }

  void _onHostOverlayChanged() {
    if (mounted) setState(() {});
  }

  void _onShellChanged() {
    if (!mounted) return;
    final destChanged = _shell.current != _lastShellDest;
    final zonesChanged = !identical(_shell.zones, _lastShellZones);
    final shortcutsChanged = _shell.shortcutsOpen != _lastShortcutsOpen;
    final noticeChanged = _shell.notice != _lastNotice;
    if (zonesChanged) {
      _lastShellZones = _shell.zones;
      _syncingNav = true;
      try {
        _nav?.setZones(_shell.zones);
        if (_nav != null) _lastNavStack = _nav!.state.stack;
      } finally {
        _syncingNav = false;
      }
    }
    if (destChanged) {
      _lastShellDest = _shell.current;
      if (!_syncingNav && _nav != null && _s4Stack.isEmpty) {
        _syncingNav = true;
        try {
          _seedNavFromCurrent(_nav!);
          _lastNavStack = _nav!.state.stack;
        } finally {
          _syncingNav = false;
        }
      }
      _closeOverlays();
    }
    if (shortcutsChanged || noticeChanged) {
      _lastShortcutsOpen = _shell.shortcutsOpen;
      _lastNotice = _shell.notice;
      setState(() {});
    }
  }

  void _closeOverlays({bool rebuild = true}) {
    _quickLook.close();
    _palette.close();
    _shell.closeShortcuts();
    _shell.onCloseAvatarMenu?.call();
    if (_avatarMenuOpen) { _avatarMenuOpen = false; if (rebuild && mounted) setState(() {}); }
  }

  void _toggleCommandPalette() {
    _shell.closeShortcuts();
    _palette.toggle();
  }

  void _handleMenuSignOut() {
    _closeOverlays(rebuild: true);
    unawaited(() async {
      final rootNav = Navigator.maybeOf(context, rootNavigator: true);
      if (EvPlayer.isOpening && rootNav != null && rootNav.canPop()) {
        await rootNav.maybePop();
      }
      try {
        await widget.services.accounts.signOut();
      } catch (_) {
      } finally {
        _handleSignedOutToUserPicker();
      }
    }());
  }

  Future<void> _handleExportDiagnostics() async {
    if (widget.onExportDiagnostics != null) {
      await widget.onExportDiagnostics!();
      return;
    }
    await evExportDiagnosticsViaDialog();
  }

  Future<void> _handleRetryConnection() async {
    await widget.services.accounts.retryConnection();
  }

  bool get _isShowingOnboarding =>
      widget.showOnboardingOverlay &&
      !isEmbyViewAndroidTv &&
      _s4Stack.isEmpty &&
      !_onboardingDismissedLocally &&
      !_prefs.onboardingDismissed &&
      _shell.current is EvHomeDestination;

  bool _dismissTopOverlay() {
    if (_fences.dismissTop()) {
      _restoreActiveContentFocus();
      return true;
    }
    return false;
  }

  void _restoreActiveContentFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_nav?.state.railMode == NavRailMode.expanded) return;
      if (_fences.hasActiveFence) return;
      final targetScope = _s4Stack.isNotEmpty ? _s4Scope : _shellScope;
      if (!targetScope.hasFocus && targetScope.canRequestFocus) {
        targetScope.requestFocus();
      }
    });
  }

  bool _handleUnifiedBack() {
    if (_dismissTopOverlay()) {
      return true;
    }
    final nav = _nav;
    if (nav != null) {
      final isWall = _s4Stack.isNotEmpty
          ? _s4Stack.last.entry is _S4Wall
          : _shell.current is EvWallDestination;
      final atTop = !isWall || (_shell.onCheckWallAtTop?.call() ?? true);
      if (widget.initialDestination is EvWallDestination &&
          !_shell.canPop &&
          _s4Stack.isEmpty &&
          nav.state.railMode != NavRailMode.expanded &&
          atTop &&
          Navigator.canPop(context)) {
        unawaited(
          androidTvPlayerBackGuard.clearAndMaybePop(Navigator.of(context)),
        );
        return true;
      }
      final hadS4 = _s4Stack.isNotEmpty;
      if (hadS4 && nav.state.railMode != NavRailMode.expanded && (!isWall || atTop) && nav.state.canPop) {
        _syncingNav = true;
        try {
          nav.back(wallAtTop: atTop);
        } finally {
          _syncingNav = false;
        }
        _popStageFour();
        return true;
      }
      final res = nav.back(wallAtTop: atTop);
      switch (res) {
        case NavBackResult.scrollWallToTop:
          _shell.onScrollWallToTop?.call();
          return true;
        case NavBackResult.railCollapsed:
        case NavBackResult.railExpanded:
        case NavBackResult.popped:
          return true;
        case NavBackResult.confirmExit:
          _livingRoom?.onConfirmExit();
          return true;
        case NavBackResult.none:
          if (nav.rootBackPolicy == RootBackPolicy.system) {
            unawaited(SystemNavigator.pop());
            return true;
          }
          break;
      }
    }
    if (_s4Stack.isNotEmpty) {
      _popStageFour();
      return true;
    }
    if (_shell.pop()) {
      return true;
    }
    if (Navigator.canPop(context)) {
      unawaited(
        androidTvPlayerBackGuard.clearAndMaybePop(Navigator.of(context)),
      );
      return true;
    }
    return false;
  }

  void _handleUnifiedBackHold() {
    if (_dismissTopOverlay()) return;
    _nav?.holdBack();
  }

  void _handlePrevZone() {
    if (_fences.hasActiveFence) return;
    _nav?.previousZone();
  }

  void _handleNextZone() {
    if (_fences.hasActiveFence) return;
    _nav?.nextZone();
  }

  void _handleLeftEdge() {
    if (_fences.hasActiveFence) return;
    if (_s4Stack.lastOrNull?.entry is _S4Users) return;
    _wakeRail();
    _nav?.expandRail();
  }

  void _handleRailSelectRow(NavRailRow row) {
    _closeOverlays(rebuild: false);
    final nav = _nav;
    switch (row.kind) {
      case NavRowKind.home:
        nav?.selectChannel(const NavHome());
      case NavRowKind.zone:
        if (row.zoneId != null) nav?.selectChannel(NavZone(row.zoneId!));
      case NavRowKind.favorites:
        nav?.selectChannel(const NavFavorites());
      case NavRowKind.search:
        nav?.selectChannel(const NavSearch());
      case NavRowKind.downloads:
        nav?.collapseRail();
        _shell.onOpenDownloads?.call();
      case NavRowKind.avatar:
        nav?.collapseRail();
        _toggleAvatarMenu();
    }
  }

  void _handleRailOpenAllZone(ZoneTile zone) {
    _closeOverlays(rebuild: false);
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
    _closeOverlays(rebuild: false);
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
    _closeOverlays(rebuild: false);
    _nav?.collapseRail();
    final card = await _nav?.randomInZone(zone.id);
    if (!mounted || card == null) return;
    _shell.openCard(card);
  }

  bool _onGlobalHardwareKey(KeyEvent event) {
    if (!mounted) return false;
    if (_shell.screensaverActive) return false;
    if (EvMenuChannel.instance.isRecordingShortcut) return false;
    final lr = _livingRoom;
    final routeCurrent = ModalRoute.of(context)?.isCurrent != false;
    if (lr != null && event is KeyDownEvent && !evIsModifierKey(event.logicalKey)) {
      if (!routeCurrent) {
        if (lr.state.value.disconnectNotice == LivingRoomDisconnectNotice.playerPaused) {
          lr.onOtherKey();
        }
        return false;
      }
      final editingKey = evIsTextInputFocused();
      if (!EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editingKey) &&
          (lr.state.value.exitCapsule != null || lr.state.value.disconnectNotice != null)) {
        lr.onOtherKey();
      }
    }
    if (!routeCurrent) return false;
    final editing = evIsTextInputFocused();
    if (event is KeyDownEvent && EvKeyMapper.isDirectionalKey(event.logicalKey)) {
      _wakeRail();
    }
    // Back keys (Esc / Back / B) are handled by EvFocusRoot for short-press vs
    // long-press timing; never short-circuit them through menu-bar shortcuts.
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      return false;
    }
    if (event is! KeyDownEvent) return false;
    final action = evResolveShellMenuAction(
      event,
      isEditingText: editing,
      shortcuts: _prefs.shortcuts,
    );
    if (action == null) return false;
    return EvMenuChannel.instance.dispatchAction(
      action,
      source: EvMenuActionSource.keyboard,
      keyEvent: event,
    );
  }

  _StageSnap _captureSnap() => (
    mode: _runtime.stage.mode, baseBackdrop: _runtime.stage.baseBackdrop, scrollProgress: _runtime.stage.scrollProgress,
    detailNoBlur: _runtime.stage.detailNoBlur, ambientColor: _runtime.stage.ambientColor, scrolled: _shell.scrolled,
    topFade: _shell.topFade, titlePlate: _shell.titlePlate, rightActions: _shell.rightActions,
    hideTabs: _shell.hideTabs, hideAvatar: _shell.hideAvatar, showBack: _shell.showBack,
  );

  void _restoreSnap(_StageSnap snap, {required bool restoreShellChrome}) {
    _runtime.stage..setMode(snap.mode, detailNoBlur: snap.detailNoBlur)..setBaseBackdrop(snap.baseBackdrop)
      ..setScrollProgress(snap.scrollProgress)..setAmbientColor(snap.ambientColor)..setVeilLifted(false)..clearPreviewBackdrop();
    if (!restoreShellChrome) return;
    void apply() => _shell.updateChrome(
      scrolled: snap.scrolled, topFade: snap.topFade, titlePlate: snap.titlePlate, clearTitlePlate: snap.titlePlate == null,
      rightActions: snap.rightActions, hideTabs: snap.hideTabs, hideAvatar: snap.hideAvatar, showBack: snap.showBack,
    );
    apply();
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _s4Stack.isEmpty) apply(); });
  }

  void _resetHeroStage() => _runtime.stage..setMode(EvStageMode.hero)..setScrollProgress(0.0)..setVeilLifted(false)..clearPreviewBackdrop()..setAmbientColor(null);
  void _focusStageFourLater() => WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _s4Stack.isNotEmpty && !_s4Scope.hasFocus) _s4Scope.requestFocus(); });

  static bool _isAliveFocusable(FocusNode? target) {
    if (target == null || !target.canRequestFocus) return false;
    final ctx = target.context;
    if (ctx == null || !ctx.mounted) return false;
    if (target is FocusScopeNode && target.traversalDescendants.isEmpty) {
      return false;
    }
    return true;
  }

  void _restoreFocusLater(FocusNode? target, {required bool backToShell}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final alive = _isAliveFocusable(target);
      if (backToShell) {
        if (_s4Stack.isNotEmpty) return;
        if (alive) {
          target!.requestFocus();
        } else if (_shellScope.canRequestFocus && !_shellScope.hasFocus) {
          _shellScope.requestFocus();
        }
        return;
      }
      if (_s4Stack.isEmpty) return;
      if (alive) {
        target!.requestFocus();
      } else if (!_s4Scope.hasFocus) {
        _s4Scope.requestFocus();
      }
    });
  }

  void _pushStageFour(_S4Entry next) {
    if (!mounted) return;
    final savedFocus = FocusManager.instance.primaryFocus;
    _closeOverlays(rebuild: false); _runtime.immersion.onCardHoverEnd();
    final saved = _captureSnap();
    _shell.updateChrome(scrolled: false, topFade: 0.0, rightActions: const []);
    _syncingNav = true;
    try {
      _nav?.push(_navDestForS4(next));
    } finally {
      _syncingNav = false;
    }
    setState(() => _s4Stack.add((entry: next, saved: saved, savedFocus: savedFocus)));
    _focusStageFourLater();
  }

  void _openDetail(String id) { final top = _s4Stack.lastOrNull?.entry; if (id.isNotEmpty && (top is! _S4Detail || top.itemId != id)) _pushStageFour(_S4Detail(_nextEntryId++, id)); }
  void _openCollection(String id) { final top = _s4Stack.lastOrNull?.entry; if (id.isNotEmpty && (top is! _S4Collection || top.collectionId != id)) _pushStageFour(_S4Collection(_nextEntryId++, id)); }
  void _openPerson(String id, {String? name, String? roleHint, MediaCard? sourceItem}) {
    final top = _s4Stack.lastOrNull?.entry;
    if (id.isNotEmpty && (top is! _S4Person || top.personId != id)) {
      _pushStageFour(_S4Person(_nextEntryId++, id, name: name, roleHint: roleHint, sourceItem: sourceItem));
    }
  }
  void _openWall(WallQuery query, {String? title}) {
    final top = _s4Stack.lastOrNull?.entry;
    if (top is _S4Wall && EvWallDestination(top.query, title: top.title) == EvWallDestination(query, title: title)) {
      return;
    }
    _pushStageFour(_S4Wall(_nextEntryId++, query, title: title));
  }
  void _openSearch({String? zoneId, String? query}) {
    final top = _s4Stack.lastOrNull?.entry;
    if (top is _S4Search && top.zoneId == zoneId && query == null) { _closeOverlays(); return; }
    _pushStageFour(_S4Search(_nextEntryId++, zoneId: zoneId, initialQuery: query));
  }
  void _openSettings({EvSettingsSection section = EvSettingsSection.account, bool openZoneEditor = false}) {
    final top = _s4Stack.lastOrNull?.entry;
    if (top is _S4Settings && top.section == section && !openZoneEditor) { _closeOverlays(); return; }
    _pushStageFour(_S4Settings(_nextEntryId++, section: section, openZoneEditor: openZoneEditor));
  }
  void _openUsers() { _s4Stack.lastOrNull?.entry is _S4Users ? _closeOverlays() : _pushStageFour(_S4Users(_nextEntryId++)); }
  void _openVocab() { _s4Stack.lastOrNull?.entry is _S4Vocab ? _closeOverlays() : _pushStageFour(_S4Vocab(_nextEntryId++)); }
  void _openDownloads() {
    if (!widget.services.supportsDownloads) return;
    _s4Stack.lastOrNull?.entry is _S4Downloads ? _closeOverlays() : _pushStageFour(_S4Downloads(_nextEntryId++));
  }

  void _returnToShell(EvShellDestination target, VoidCallback navigate, {bool resetHero = false}) {
    _closeOverlays(rebuild: false);
    final firstSaved = _s4Stack.firstOrNull?.saved, sameDest = _shellMounted && _shell.current == target;
    setState(() { _s4Stack.clear(); _shellMounted = true; });
    if (sameDest && firstSaved != null) { _restoreSnap(firstSaved, restoreShellChrome: true); }
    else { navigate(); if (resetHero) _resetHeroStage(); }
    _restoreFocusLater(null, backToShell: true);
  }

  void _popStageFour() {
    _closeOverlays(rebuild: false);
    if (_s4Stack.isEmpty) {
      if (!_shell.pop() && Navigator.canPop(context)) unawaited(Navigator.maybePop(context));
      return;
    }
    if (_s4Stack.length == 1 && _s4Stack.first.saved == null && Navigator.canPop(context)) { unawaited(Navigator.maybePop(context)); return; }
    final popped = _s4Stack.removeLast(), backToShell = _s4Stack.isEmpty;
    if (backToShell) _shellMounted = true;
    setState(() {});
    if (popped.saved != null) { _restoreSnap(popped.saved!, restoreShellChrome: backToShell); }
    else if (backToShell) { _resetHeroStage(); }
    _restoreFocusLater(popped.savedFocus, backToShell: backToShell);
  }

  String? get _currentServerId =>
      _account.current?.serverId ?? _account.profiles.firstOrNull?.serverId;

  void _handleSignedOutToUserPicker() {
    if (!mounted) return;
    if (widget.onSignedOutToUserPicker != null) {
      widget.onSignedOutToUserPicker!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(
        embyViewLoginRoute(
          step: EvLoginStep.users,
          serverId: _currentServerId,
        ),
      );
      return;
    }
    _openUsers();
  }

  void _handleSwitchServer() {
    if (!mounted) return;
    if (widget.onSwitchServer != null) {
      widget.onSwitchServer!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(embyViewLoginRoute(step: EvLoginStep.server));
    }
  }

  void _handleAddAccount() {
    if (!mounted) return;
    if (widget.onAddAccount != null) {
      widget.onAddAccount!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(
        embyViewLoginRoute(
          step: EvLoginStep.users,
          serverId: _currentServerId,
        ),
      );
      return;
    }
    _openUsers();
  }

  void _onUserSelected(AccountProfile _) {
    if (!mounted) return;
    if (widget.initialEntry is _S4Users) {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(embyViewHomePath);
        return;
      }
      _closeOverlays(rebuild: false);
      setState(() { _s4Stack.clear(); _shellMounted = true; });
      return;
    }
    if (widget.services.accounts.snapshot.sessionId != widget.services.sessionId) {
      _closeOverlays(rebuild: false); setState(() { _s4Stack.clear(); _shellMounted = true; }); return;
    }
    _popStageFour();
  }

  void _toggleAvatarMenu() {
    setState(() => _avatarMenuOpen = !_avatarMenuOpen);
    if (_avatarMenuOpen) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _avatarMenuOpen) _s4MenuScope.requestFocus(); });
  }

  EvQuickLookTarget? _resolveEpisodeQuickLook(BuildContext focusCtx) {
    EvEpisodeCard? epW; BuildContext? cardCtx;
    if (focusCtx.widget is EvEpisodeCard) { epW = focusCtx.widget as EvEpisodeCard; cardCtx = focusCtx; }
    else { focusCtx.visitAncestorElements((el) { if (el.widget is EvEpisodeCard) { epW = el.widget as EvEpisodeCard; cardCtx = el; return false; } return true; }); }
    if (epW == null) return null;
    final ep = epW!.episode, ro = (cardCtx ?? focusCtx).findRenderObject(), pos = ep.resumePosition;
    final origin = ro is RenderBox && ro.hasSize ? (ro.localToGlobal(Offset.zero) & ro.size) : null;
    final resume = (pos != null && pos > Duration.zero)
        ? ResumeCard(card: epW!.card, target: PlayTarget(itemId: epW!.card.id, startAt: pos, episodeNumber: ep.episodeNumber), position: pos, duration: epW!.card.duration)
        : null;
    return EvQuickLookTarget(card: epW!.card, resume: resume, origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    _bindDownloadsPort(deferSync: true);
    final showingStageFour = _s4Stack.isNotEmpty;
    final showOnboarding = _isShowingOnboarding;
    final lrState = _livingRoom?.state.value;
    final livingRoomNotice = lrState?.exitCapsule != null
        ? EvNoticeState.exitConfirm(message: lrState!.exitCapsule!.message)
        : lrState?.disconnectNotice == LivingRoomDisconnectNotice.browsing
        ? const EvNoticeState.gamepadDisconnected()
        : null;
    final activeNotice = livingRoomNotice == null ? _shell.notice : null;
    final shortcutsOpen = _shell.shortcutsOpen;
    final railExpanded = _nav?.state.railMode == NavRailMode.expanded;
    final hideRail = showOnboarding || _s4Stack.lastOrNull?.entry is _S4Users;
    return EmbyViewAutoHideCursor(
      enabled: PlatformDetection.isWindows || widget.services.host is WindowsEmbyViewHost,
      gamepadInputEvents: widget.services.host is WindowsEmbyViewHost
          ? (widget.services.host! as WindowsEmbyViewHost).gamepadInputEvents
          : null,
      child: AndroidTvPlayerBackGuardScope(
      enabled: isEmbyViewAndroidTv,
      guard: androidTvPlayerBackGuard,
      child: EvFocusRoot(
      initialKeyboardMode: isEmbyViewAndroidTv,
      isHeroContext: (ctx) => EvScope.maybeOf(ctx)?.stage.mode == EvStageMode.hero,
      fenceRegistry: _fences,
      fallbackScope: showingStageFour ? _s4Scope : _shellScope,
      initialFocusResolver: showingStageFour ? null : evShellInitialFocusTarget,
      onBack: _handleUnifiedBack,
      onBackHold: _handleUnifiedBackHold,
      onBackKeyDownDismiss: _dismissTopOverlay,
      shouldIgnoreBackKey: () =>
          _shell.screensaverActive || EvMenuChannel.instance.isRecordingShortcut,
      onPrevZone: _handlePrevZone,
      onNextZone: _handleNextZone,
      onLeftEdge: _handleLeftEdge,
      child: EvThemeScope(
        preferences: widget.services.preferences,
        host: widget.services.host,
        isAndroidTv: isEmbyViewAndroidTv,
        child: EvScope(
        services: widget.services, stage: _runtime.stage, immersion: _runtime.immersion, shell: _shell,
        child: EvScreensaverHost(
          services: widget.services, shell: _shell, immersion: _runtime.immersion,
          modalBlocked: _avatarMenuOpen || _palette.isOpen || _quickLook.isOpen || showOnboarding || railExpanded,
          child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerHover: (e) {
                if (e.localPosition.dx < 160.0) _wakeRail();
              },
              child: Stack(fit: StackFit.expand, children: [
            EvQuickLookHost(
              controller: _quickLook,
              isSuppressed: () => showOnboarding || _palette.isOpen || shortcutsOpen || railExpanded || ModalRoute.of(context)?.isCurrent == false,
              resolveFocusTarget: _resolveEpisodeQuickLook, onOpenDetail: _openDetail,
              child: EvCommandPaletteHost(
                controller: _palette, onBeforeOpen: () { _quickLook.close(); _shell.closeShortcuts(); _nav?.collapseRail(); },
                onOpenDetail: _openDetail, onOpenSearch: _openSearch, onOpenSettings: _openSettings, onOpenUsers: _openUsers,
                onAddZone: () => _openSettings(section: EvSettingsSection.zones, openZoneEditor: true),
                onOpenZone: (z) => _nav?.selectChannel(NavZone(z)),
                child: Stack(fit: StackFit.expand, children: [
                  if (_shellMounted)
                    ExcludeFocus(
                      excluding: showingStageFour || showOnboarding || shortcutsOpen || railExpanded,
                      child: Offstage(
                        offstage: showingStageFour,
                        child: TickerMode(
                          enabled: !showingStageFour,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (n) {
                              if (n.depth == 0 && n.metrics.axis == Axis.vertical) _wakeRail();
                              return false;
                            },
                            child: EvShell(
                              services: widget.services, initialDestination: widget.initialDestination,
                              controller: _shell, navLogic: _nav, renderRail: false,
                              isAndroidTv: isEmbyViewAndroidTv,
                              stage: _runtime.stage, immersion: _runtime.immersion,
                              focusScopeNode: _shellScope,
                              renderGlobalOverlays: false,
                              onConfigureWindow: () => _macWin(() => windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: true)),
                              windowDragBuilder: _buildMacWindowDragArea,
                              homeBuilder: (_) => const EvHomePage(), zoneBuilder: (_, z) => EvZonePage(zoneId: z),
                              wallBuilder: (_, q, t) => EvWallPage(initialQuery: q, title: t),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showOnboarding)
                    Positioned.fill(
                      child: EvFocusFence(
                        debugLabel: 'ev_onboarding_fence',
                        onDismiss: () {
                          if (mounted) {
                            setState(() => _onboardingDismissedLocally = true);
                            _restoreActiveContentFocus();
                          }
                        },
                        child: EvOnboardingCard(
                          preferences: widget.services.preferences,
                          profile: _account.current,
                          onDismissed: () {
                            if (mounted) {
                              setState(() => _onboardingDismissedLocally = true);
                              _restoreActiveContentFocus();
                            }
                          },
                          onOpenAiSettings: () => _openSettings(section: EvSettingsSection.ai),
                        ),
                      ),
                    ),
                  if (showingStageFour)
                    Positioned.fill(
                      child: ExcludeFocus(
                        excluding: railExpanded,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            if (n.depth == 0 && n.metrics.axis == Axis.vertical) _wakeRail();
                            return false;
                          },
                          child: _buildStageFourFrame(context, _s4Stack.last.entry),
                        ),
                      ),
                    ),
                  if (!hideRail && _nav != null) ...[
                    Positioned.fill(
                      child: EvSideRail(
                        navLogic: _nav!,
                        currentProfile: _account.current,
                        showDownloads: widget.services.supportsDownloads,
                        downloadProgress: _downloadsPort?.activeProgress ?? 0.0,
                        awakeSignal: _railWake,
                        onSelectRow: _handleRailSelectRow,
                        onOpenAllZone: _handleRailOpenAllZone,
                        onOpenGenre: _handleRailOpenGenre,
                        onShuffleZone: (z) => unawaited(_handleRailShuffleZone(z)),
                        onOpenAvatarMenu: _toggleAvatarMenu,
                        onRailCollapsed: _restoreActiveContentFocus,
                      ),
                    ),
                    Positioned.fill(
                      child: EvZoneHintToast(navLogic: _nav!),
                    ),
                  ],
                  if (activeNotice != null)
                    Positioned.fill(
                      child: EvNoticeCapsule(
                        notice: activeNotice,
                        onRetry: _shell.triggerConnectionRetry,
                        onOpenServerSettings: () {
                          _shell.dismissNotice();
                          _openSettings(section: EvSettingsSection.account);
                        },
                        onDismiss: _shell.dismissNotice,
                      ),
                    ),
                  if (_livingRoom != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: livingRoomNotice == null,
                        child: AnimatedSwitcher(
                          duration: EvDurations.normal,
                          switchInCurve: EvCurves.soft,
                          switchOutCurve: EvCurves.soft,
                          child: livingRoomNotice == null
                              ? const SizedBox.shrink()
                              : EvNoticeCapsule(
                                  key: ValueKey(livingRoomNotice),
                                  notice: livingRoomNotice,
                                ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            if (shortcutsOpen)
              Positioned.fill(
                child: EvFocusFence(
                  debugLabel: 'ev_shortcuts_fence',
                  onDismiss: () {
                    _livingRoom?.markGuideSeen();
                    _shell.closeShortcuts();
                    _restoreActiveContentFocus();
                  },
                  child: EvShortcutsOverlay(
                    onClose: () {
                      _livingRoom?.markGuideSeen();
                      _shell.closeShortcuts();
                      _restoreActiveContentFocus();
                    },
                    shortcuts: _prefs.shortcuts,
                    initialTab: _shell.shortcutsStartOnGamepad
                        ? EvShortcutsTab.gamepad
                        : EvShortcutsTab.keyboard,
                    showGamepadTab: _livingRoom != null,
                    gamepadProfile:
                        lrState?.gamepadProfile ?? EvGamepadProfile.ds5,
                  ),
                ),
              ),
          ]),
            ),
        ),
      ),
      ),
      ),
      ),
    );
  }

  Widget _buildStageFourFrame(BuildContext context, _S4Entry entry) {
    final page = switch (entry) {
      _S4Detail(:final id, :final itemId, :final openVersionPopover) => EvDetailPage(
        key: ValueKey('s4_detail_${id}_$itemId'), itemId: itemId,
        openVersionPopoverOnMount: openVersionPopover,
        onOpenItem: _openDetail, onOpenCollection: _openCollection,
        onOpenPerson: _openPerson, onOpenWall: _openWall,
        onOpenPlaySettings: () => _openSettings(section: EvSettingsSection.play)),
      _S4Collection(:final id, :final collectionId) => EvCollectionPage(
        key: ValueKey('s4_collection_${id}_$collectionId'), collectionId: collectionId,
        onOpenItem: _openDetail),
      _S4Person(:final id, :final personId, :final name, :final roleHint, :final sourceItem) => EvPersonPage(
        key: ValueKey('s4_person_${id}_$personId'), personId: personId,
        personName: name, roleHint: roleHint, sourceItem: sourceItem,
        onOpenItem: _openDetail),
      _S4Wall(:final id, :final query, :final title) => EvWallPage(
        key: ValueKey('s4_wall_$id'), initialQuery: query, title: title,
        onOpenItem: _shell.openCard),
      _S4Search(:final id, :final zoneId, :final initialQuery) => EvSearchPage(
        key: ValueKey('s4_search_$id'), zoneId: zoneId, initialQuery: initialQuery, onOpenItem: _openDetail, onOpenPalette: _palette.open),
      _S4Settings(:final id, :final section, :final openZoneEditor) => EvSettingsPage(
        key: ValueKey('s4_settings_$id'), initialSection: section, openZoneEditorOnMount: openZoneEditor, onOpenUsers: _openUsers,
        onSignedOutToUserPicker: _handleSignedOutToUserPicker, onSwitchServer: _handleSwitchServer, onAddAccount: _handleAddAccount),
      _S4Users(:final id) => EvUsersPage(
        key: ValueKey('s4_users_$id'), onSelected: _onUserSelected,
        onSignedOutToUserPicker: _handleSignedOutToUserPicker, onSwitchServer: _handleSwitchServer),
      _S4Vocab(:final id) => EvVocabPage(key: ValueKey('s4_vocab_$id')),
      _S4Downloads(:final id) => EvDownloadsPage(
        key: ValueKey('s4_downloads_$id'),
        onOpenSettings: () => _openSettings(section: EvSettingsSection.downloads),
      ),
    };
    return Builder(builder: (context) {
      final theme = EvTheme.of(context), scale = EvScale.of(context);
      return FocusScope(
        node: _s4Scope, autofocus: true,
        child: ColoredBox(
          color: theme.bg,
          child: Stack(fit: StackFit.expand, children: [
                Positioned.fill(child: EvStage(controller: _runtime.stage, immersion: _runtime.immersion)),
                Positioned.fill(
                  child: ExcludeFocus(
                    excluding: _avatarMenuOpen && entry is! _S4Users,
                    child: page,
                  ),
                ),
                if (entry is! _S4Users)
                  Positioned(left: 0, right: 0, top: 0, child: ListenableBuilder(
                    listenable: Listenable.merge([_shell, _runtime.stage]),
                    builder: (_, _) => EvTopBar(
                      scrolled: _shell.scrolled, topFade: _shell.topFade,
                      onImageBackdrop: _runtime.stage.mode != EvStageMode.ambient && _runtime.stage.mode != EvStageMode.person,
                      showBack: true,
                      rightActions: entry is _S4Wall || entry is _S4Detail ? _shell.rightActions : const [],
                      hideAvatar: false,
                      activeTopRight: entry is _S4Search
                          ? 'search'
                          : entry is _S4Downloads
                              ? 'downloads'
                              : null,
                      showDownloads: widget.services.supportsDownloads,
                      downloading: _downloadsPort?.hasActiveTransfer ?? (_nav?.state.downloading ?? false),
                      downloadProgress: _downloadsPort?.activeProgress ?? 0.0,
                      currentProfile: _account.current, avatarMenuOpen: _avatarMenuOpen,
                      windowDragBuilder: _buildMacWindowDragArea,
                      onBack: _handleUnifiedBack,
                      onSearchTap: _openSearch,
                      onDownloadsTap: _shell.onOpenDownloads,
                      onAvatarTap: _toggleAvatarMenu,
                      onDownToPrimary: _shell.onFocusPrimaryAction,
                      searchFocusNode: _s4TopBarSearchFocus,
                    ),
                  )),
                if (_avatarMenuOpen && entry is! _S4Users) ...[
                  Positioned.fill(
                    child: EvModalScrim(
                      key: const Key('ev_avatar_menu_scrim'),
                      onDismiss: () {
                        setState(() => _avatarMenuOpen = false);
                        _restoreActiveContentFocus();
                      },
                    ),
                  ),
                  Positioned(right: scale.rem(1.5), top: scale.rem(4.0), child: EvFocusFence(
                    scopeNode: _s4MenuScope,
                    onDismiss: () {
                      setState(() => _avatarMenuOpen = false);
                      _restoreActiveContentFocus();
                    },
                    child: EvAvatarMenu(
                      logic: _shellLogic,
                      themeMode: _prefs.theme,
                      onSwitchUsers: _openUsers,
                      onOpenVocab: _openVocab,
                      onOpenLook: () => _openSettings(section: EvSettingsSection.look),
                      onManageZones: () => _openSettings(section: EvSettingsSection.zones),
                      onOpenShortcuts: () => _shell.showShortcuts(
                        gamepad: _livingRoom?.state.value.gamepadConnected ?? false,
                      ),
                      onOpenSettings: _openSettings,
                      onSignOut: _shell.onSignedOutToUserPicker,
                      onDismiss: () {
                        if (_avatarMenuOpen) {
                          setState(() => _avatarMenuOpen = false);
                          _restoreActiveContentFocus();
                        }
                      },
                    ),
                  )),
                ],
              ]),
            ),
      );
    });
  }
}

/// Serializes a [WallQuery] into a `/embyview/wall` URL with query parameters,
/// supporting zone, feature, genre, and studio scopes cleanly.
String embyViewWallRoute(WallQuery query, {String? title}) {
  final params = <String, String>{};
  switch (query.scope) {
    case ZoneWallScope(:final zoneId):
      if (zoneId.isNotEmpty) params['zone'] = zoneId;
    case FeatureWallScope(:final feature):
      params['feature'] = feature.name;
    case GenreWallScope(:final genreId, :final name):
      params['scope'] = 'genre';
      params['scopeId'] = genreId;
      if (name != null && name.trim().isNotEmpty) params['scopeName'] = name.trim();
    case StudioWallScope(:final studioId, :final name):
      params['scope'] = 'studio';
      params['scopeId'] = studioId;
      if (name != null && name.trim().isNotEmpty) params['scopeName'] = name.trim();
    case FavoritesWallScope():
      params['scope'] = 'favorites';
  }
  if (query.sort != WallSort.title) params['sort'] = query.sort.name;
  if (query.sort.supportsOrder && query.effectiveSortOrder != query.sort.defaultOrder) {
    params['order'] = query.effectiveSortOrder == WallSortOrder.ascending ? 'asc' : 'desc';
  }
  if (query.watched != WatchFilter.all) params['watched'] = query.watched.name;
  if (query.genreId != null && query.genreId!.isNotEmpty) params['genre'] = query.genreId!;
  if (query.years?.from != null) params['from'] = '${query.years!.from}';
  if (query.years?.to != null) params['to'] = '${query.years!.to}';
  if (query.technology != null) params['tech'] = query.technology!.name;
  final resolvedTitle = title?.trim();
  if (resolvedTitle != null && resolvedTitle.isNotEmpty) params['title'] = resolvedTitle;
  return Uri(
    path: '$embyViewHomePath/wall',
    queryParameters: params.isEmpty ? null : params,
  ).toString();
}

/// Parses a `/embyview/wall` URI (and optional [extra]) into an [EvWallDestination].
EvWallDestination evWallDestinationFromUri(Uri uri, {Object? extra}) {
  if (extra is EvWallDestination) return extra;
  final qp = uri.queryParameters;
  final rawTitle = qp['title']?.trim();
  final title = (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : null;
  if (extra is WallQuery) return EvWallDestination(extra, title: title);

  final scopeType = qp['scope']?.trim().toLowerCase();
  final scopeId = qp['scopeId']?.trim();
  final rawScopeName = (qp['scopeName'] ?? qp['name'] ?? title)?.trim();
  final scopeName = (rawScopeName != null && rawScopeName.isNotEmpty) ? rawScopeName : null;

  final featureName = qp['feature'];
  final feature = featureName == null
      ? null
      : HomeFeature.values.where((f) => f.name == featureName).firstOrNull;
  final explicitGenreScopeId = qp['genreId']?.trim();
  final explicitStudioScopeId = (qp['studio'] ?? qp['studioId'])?.trim();

  final WallScope scope;
  if (scopeType == 'favorites') {
    scope = const WallScope.favorites();
  } else if (scopeType == 'genre' && scopeId != null && scopeId.isNotEmpty) {
    scope = WallScope.genre(scopeId, name: scopeName);
  } else if (scopeType == 'studio' && scopeId != null && scopeId.isNotEmpty) {
    scope = WallScope.studio(scopeId, name: scopeName);
  } else if (explicitGenreScopeId != null && explicitGenreScopeId.isNotEmpty) {
    scope = WallScope.genre(explicitGenreScopeId, name: scopeName);
  } else if (explicitStudioScopeId != null && explicitStudioScopeId.isNotEmpty) {
    scope = WallScope.studio(explicitStudioScopeId, name: scopeName);
  } else if (feature != null) {
    scope = WallScope.feature(feature);
  } else {
    scope = WallScope.zone(qp['zone'] ?? '');
  }

  final sort =
      WallSort.values.where((s) => s.name == qp['sort']).firstOrNull ??
      WallSort.title;
  final sortOrder = switch (qp['order']) {
    'asc' || 'ascending' => WallSortOrder.ascending,
    'desc' || 'descending' => WallSortOrder.descending,
    _ => null,
  };
  final watched =
      WatchFilter.values.where((w) => w.name == qp['watched']).firstOrNull ??
      WatchFilter.all;
  final from = qp['from'] != null ? int.tryParse(qp['from']!) : null;
  final to = qp['to'] != null ? int.tryParse(qp['to']!) : null;
  final years = (from != null || to != null) && (from == null || to == null || from <= to)
      ? YearRange(from: from, to: to)
      : null;
  final technology = qp['tech'] == null
      ? null
      : TechFilter.values.where((t) => t.name == qp['tech']).firstOrNull;

  final effectiveTitle = title ??
      switch (scope) {
        FavoritesWallScope() => '收藏',
        GenreWallScope(:final name) => name,
        StudioWallScope(:final name) => name,
        ZoneWallScope() || FeatureWallScope() => null,
      };

  return EvWallDestination(
    (
      scope: scope,
      sort: sort,
      sortOrder: sortOrder,
      watched: watched,
      genreId: qp['genre'],
      years: years,
      technology: technology,
    ),
    title: effectiveTitle,
  );
}

EvWallDestination _wallDestinationFromRoute(GoRouterState state) =>
    evWallDestinationFromUri(state.uri, extra: state.extra);

class _EmbyViewRouteHost extends StatelessWidget {
  const _EmbyViewRouteHost({this.destination, this.initialEntry});

  final EvShellDestination? destination;
  final _S4Entry? initialEntry;

  @override
  Widget build(BuildContext context) {
    if (EvGalleryLaunchConfig.isEnabled) {
      return EvGalleryHost(config: EvGalleryLaunchConfig.fromEnvironment());
    }
    return ValueListenableBuilder<EmbyViewEntry?>(
      valueListenable: _installedEntry,
      builder: (context, entry, _) {
        if (entry == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: entry,
          builder: (context, _) {
            final services = entry.services;
            final phase = services.accounts.snapshot.phase;
            final keepMountedDuringSwitch =
                phase == AccountPhase.switching || phase == AccountPhase.signingIn;
            if (!services.signedIn && !keepMountedDuringSwitch) {
              return const SizedBox.shrink();
            }
            return _buildStageThreeShell(
              services,
              initialDestination: destination,
              initialEntry: initialEntry,
            );
          },
        );
      },
    );
  }
}
Future<EmbyViewEntry>? _productionInitialization;

EmbyViewEntry? get installedEmbyViewEntry => _installedEntry.value;

/// The application composition root installs this before first signed-in routing.
void installEmbyViewEntry(EmbyViewEntry? entry) {
  _installedEntry.value = entry;
  if (entry == null) _productionInitialization = null;
}

/// Account factories use the playback module's existing platform backend.
/// This never creates a second Aether or Media3 engine.
Future<EmbyViewEntry> ensureMoonfinEmbyViewEntry() async {
  final installed = installedEmbyViewEntry;
  if (installed != null) {
    await installed.ready;
    return installed;
  }
  return _productionInitialization ??= _createMoonfinEntry().catchError((
    Object error,
  ) {
    _productionInitialization = null;
    throw error;
  });
}

Future<EmbyViewEntry> _createMoonfinEntry() async {
  EvDiagnosticsLog.instance.record(
    'app',
    'entry_init',
    details: {
      'version': EvBuildInfo.current.version,
      if (EvBuildInfo.current.commit.isNotEmpty) 'commit': EvBuildInfo.current.commit,
    },
  );
  registerEcdictLicense();
  final dependencies = GetIt.instance;
  final sessions = dependencies<SessionRepository>();
  late final EmbyViewEntry entry;
  final preferences = await MachinePreferences.open(
    loadDefaultZones: () async {
      final data = entry.services.data;
      if (data is! EmbyMediaData) {
        throw const EmbyViewFailure('当前用户的片库尚未就绪，请稍后重试。', retryable: true);
      }
      return data.defaultZonePreferences();
    },
  );
  final accounts = MoonfinEmbyViewAccounts(
    store: dependencies<AuthenticationStore>(),
    sessions: sessions,
    auth: dependencies<AuthRepository>(),
    servers: dependencies<ServerRepository>(),
    clients: dependencies<MediaServerClientFactory>(),
    preferences: preferences,
    credentials: dependencies.isRegistered<CredentialStore>()
        ? dependencies<CredentialStore>()
        : null,
    beforeSessionChange: () => entry.releaseCurrentSession(),
    chooseUserOnStartup: () => preferences.current.chooseUserOnStartup,
  );
  final androidTv = isEmbyViewAndroidTv;
  final phone = isEmbyViewPhone;
  final isWindows = PlatformDetection.isWindows;
  final useAndroidRuntime = PlatformDetection.isAndroid && (androidTv || phone);
  late final EmbyViewHost? host;
  if (isWindows) {
    host = WindowsEmbyViewHost(
      closeEntry: () => entry.close(),
    )..start();
  } else if (androidTv) {
    host = const _StaticEmbyViewHost(
      EmbyViewHostSnapshot(
        supportsDownloads: false,
        exitsToLauncher: false,
        gamepadPrimary: false,
      ),
    );
  } else {
    host = null;
  }
  final voice = (isWindows || androidTv)
      ? SpeechVoiceInput(
          beforeStart: () async {
            await entry.services.immersion?.stop();
          },
        )
      : null;
  final subtitleRuntime = SubtitleRuntime(
    preferences,
    dependencies<AuthenticationStore>(),
    dependencies<ServerRepository>(),
    dependencies<MediaServerClientFactory>().deviceInfo,
    dependencies<PlaybackManager>(),
    mediaDirectory: preferences.mediaDirectory,
    supportsLocalAsr: !isWindows && !androidTv && !useAndroidRuntime,
  );
  entry = EmbyViewEntry(
    preferences: preferences,
    accounts: accounts,
    registration: resolveEmbyViewRegistration(
      isAndroid: PlatformDetection.isAndroid,
      isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
      flavor: appFlavor,
      isMacOS: PlatformDetection.isMacOS,
      isWindows: isWindows,
      forcePhone: kEmbyViewForcePhone,
    ),
    voice: voice,
    host: host,
    createSession: (account) {
      final active = dependencies<MediaServerClient>();
      final client = active is ConnectivityAwareMediaServerClient
          ? active.onlineClient
          : active;
      final profileId =
          '${Uri.encodeComponent(sessions.activeServerId ?? '')}/${Uri.encodeComponent(sessions.activeUserId ?? '')}';
      if (client is! EmbyMediaServerClient ||
          client.userId != sessions.activeUserId ||
          client.accessToken?.isNotEmpty != true ||
          account.current?.id != profileId) {
        throw const EmbyViewFailure('Emby 用户已变更，请重新打开。', retryable: true);
      }
      final manager = dependencies<PlaybackManager>();
      final EmbyViewNativePlayback native = isWindows
          ? MediaKitNativePlayback(dependencies<MediaKitPlayerBackend>())
          : useAndroidRuntime
          ? Media3NativePlayback(dependencies<Media3PlayerBackend>())
          : MacClipNativePlayback(dependencies<AetherBackend>());
      final data = EmbyMediaData(
        client: client,
        serverId: sessions.activeServerId,
        activeServerId: () => sessions.activeServerId,
        zonePreferences: () => preferences.current.zones,
      );
      final ImmersionPlayback immersion = (isWindows || useAndroidRuntime) ? MediaKitImmersionPlayback(
        preferences: preferences,
        legacyThemeMusic: dependencies.isRegistered<ThemeMusicService>() ? dependencies<ThemeMusicService>() : null,
        mainPlaybackChanges: manager.state.playingStream,
      ) : MacImmersionPlayback(
        preferences: preferences,
        legacyThemeMusic: dependencies.isRegistered<ThemeMusicService>()
            ? dependencies<ThemeMusicService>()
            : null,
        mainPlaybackChanges: manager.state.playingStream,
      );
      final idle = AccountIdleService(
        preferences: preferences,
        voice: voice,
        onIdle: immersion.stop,
      );
      final wakelock = PlaybackWakelockBinding();
      final settings = preferences.current;
      final subtitleMemory = SubtitleSelectionMemory(profileScopeId: profileId);
      final downloadPlatform = DownloadPlatform.resolve(
        isAndroid: PlatformDetection.isAndroid,
        isPhone: phone,
        isTv: androidTv,
        isMacOS: PlatformDetection.isMacOS,
        isWindows: isWindows,
      );
      final phoneRepo = downloadPlatform.supportsDownloads &&
              dependencies.isRegistered<DownloadService>()
          ? downloadPlatform.repository(
              dependencies<OfflineDatabase>(),
              sessions.activeServerId!,
              sessions.activeUserId!,
              phoneRepository: SyncService.phoneRepositoryFor(client),
            )
          : null;
      DownloadsLogic? downloads;
      final playback = MoonfinPlaybackAdapter(
        manager: manager,
        client: client,
        native: native,
        serverId: sessions.activeServerId,
        activeServerId: () => sessions.activeServerId,
        data: data,
        beforeOpen: immersion.stop,
        onSessionOpened: (session) {
          idle.watchPlayback(session);
          wakelock.watch(session);
        },
        supportsLocalAsr: !isWindows && !androidTv && !useAndroidRuntime,
        preferences: () => preferences.current,
        preferenceChanges: preferences.changes,
        userPreferences: dependencies.isRegistered<UserPreferences>()
            ? dependencies<UserPreferences>()
            : null,
        subtitleMemory: subtitleMemory,
        prefetch115: settings.preResolve115,
        autoNext: settings.autoPlayNext,
        sessionCacheByteBudgetProvider: () => preferences.current.readAheadBytes,
        anime4kForAnime: settings.anime4kForAnime,
        anime4kForOther: settings.anime4kForOther,
        anime4kDefaults: () => (
          anime: preferences.current.anime4kForAnime,
          other: preferences.current.anime4kForOther,
        ),
        isAnimeItem: data.isAnimePlaybackItem,
        phoneLocalPlayback: phoneRepo == null ? null : PhoneLocalPlayback(phoneRepo, onStopped: () async { await downloads?.localPlaybackStopped(); }),
      );
      final subtitles = subtitleRuntime.bind(
        profileId,
        data,
        client,
        subtitleMemory: subtitleMemory,
      );
      if (phoneRepo != null && dependencies.isRegistered<DownloadService>()) {
        final service = dependencies<DownloadService>();
        final transfer = PhoneTransferHook(
          resolver: PhoneDownloadSourceResolver(client),
          subtitles: subtitles,
          isAnime: data.isAnimePlaybackItem,
        );
        service.installPhoneTransfer(
          phoneRepo, transfer,
          supportsWifiOnly: downloadPlatform.supportsWifiOnly,
          storage: downloadPlatform == DownloadPlatform.desktop
              ? DesktopDownloadStorage()
              : null,
        );
        downloads = DownloadsLogic(
          client: client, repository: phoneRepo, service: service, transfer: transfer,
          prefs: dependencies<UserPreferences>(), sync: dependencies<SyncService>(),
          isAnime: data.isAnimePlaybackItem, canDownload: userCanDownload,
          supportsWifiOnly: downloadPlatform.supportsWifiOnly,
          removeWatched: dependencies<RemoveWatchedService>(),
        );
        SyncService.openPhoneWrites(client, repository: phoneRepo);
        SyncService.bindPhoneDelete(client, (item, generation) => service.deletePhoneJob(item.id, expectedGeneration: generation, requireSession: true));
        DownloadsLogic.current = downloads;
        unawaited(data.defaultZonePreferences().catchError((_) => <ZonePreference>[]));
        unawaited(downloads.start());
      }
      final learning = EmbyViewLearningService(
        profileScopeId: profileId,
        mediaDirectory: preferences.mediaDirectory,
        preferences: () => preferences.current,
        readTranslationKey: preferences.readTranslationKey,
      );
      final anki = phone && PlatformDetection.isAndroid
          ? AnkiPushService(learning: learning, profileScopeId: profileId)
          : null;
      anki?.start();
      Future<void>? stoppingImmersion, closingSubtitles, closingLearning;
      Future<void> closeLearning() async {
        if (anki != null) await anki.close();
        await learning.close();
      }
      return EmbyViewSessionServices(
        data: data,
        playback: playback,
        immersion: immersion,
        subtitles: subtitles,
        learning: learning,
        idle: idle,
        invalidate: () {
          downloads?.beginClose();
          unawaited(wakelock.dispose().catchError((_) {}));
          unawaited(idle.close().catchError((_) {}));
          closingSubtitles ??= subtitles.close();
          closingLearning ??= closeLearning();
          data.dispose();
          stoppingImmersion ??= immersion is MediaKitImmersionPlayback ? immersion.close() : immersion.stop();
          // Observe errors immediately; dispose still awaits the original result.
          unawaited(stoppingImmersion!.catchError((_) {}));
          unawaited(closingSubtitles?.catchError((_) {}));
          unawaited(closingLearning!.catchError((_) {}));
        },
        dispose: () async {
          try {
            await wakelock.dispose();
            await idle.close();
            await playback.dispose();
            // The stage-one fallback page still opens the shared legacy player.
            await manager.stopAndDrainReports();
            await downloads?.close();
          } finally {
            try {
              await (closingSubtitles ??= subtitles.close());
            } finally {
              try {
                await (closingLearning ??= closeLearning());
              } finally {
                try {
                  await stoppingImmersion;
                  if (immersion is MacImmersionPlayback) {
                    await immersion.close();
                  } else if (immersion is MediaKitImmersionPlayback) {
                    await immersion.close();
                  }
                } finally {
                  data.dispose();
                  await native.dispose();
                }
              }
            }
          }
        },
      );
    },
  );
  // Legacy pages still change Moonfin sessions directly during stage one.
  // Their async state stream cannot make that producer await our drain. Revoke
  // data and start stopping previews as soon as its state event is delivered.
  final sessionChanges = sessions.stateStream.listen((state) {
    final phase = accounts.snapshot.phase;
    if (phase == AccountPhase.switching ||
        phase == AccountPhase.signingIn ||
        phase == AccountPhase.restoring) {
      return;
    }
    final current = accounts.snapshot.current;
    final expected =
        '${Uri.encodeComponent(sessions.activeServerId ?? '')}/${Uri.encodeComponent(sessions.activeUserId ?? '')}';
    if (state != SessionState.ready ||
        current?.id != expected ||
        entry.services.sessionId == null) {
      unawaited(
        entry
            .releaseCurrentSession()
            .then((_) async {
              if (sessions.state == SessionState.ready) {
                await accounts.restore();
              }
            })
            .catchError((_) {}),
      );
    }
  });
  dependencies.registerSingleton<EmbyViewEntry>(
    entry,
    dispose: (value) async {
      await sessionChanges.cancel();
      if (host is WindowsEmbyViewHost) {
        await host.dispose();
      }
      await value.close();
      await subtitleRuntime.close();
      await accounts.close();
      await preferences.close();
      if (identical(installedEmbyViewEntry, value)) installEmbyViewEntry(null);
      value.dispose();
    },
  );
  installEmbyViewEntry(entry);
  await entry.ready;
  return entry;
}

/// Replaces all user services at the account boundary; device services survive.
class EmbyViewEntry extends ChangeNotifier {
  EmbyViewEntry({
    required EmbyViewPreferences preferences,
    required EmbyViewAccounts accounts,
    required this.createSession,
    SpeechVoiceInput? voice,
    EmbyViewHost? host,
    EmbyViewRegistration? registration,
  }) : _preferences = preferences,
       _accounts = accounts,
       _voice = voice,
       _host = host,
       registration = registration ?? embyViewRegistration {
    _services = EmbyViewServices(
      preferences: preferences,
      accounts: accounts,
      voice: voice,
      host: host,
    );
    _subscription = accounts.changes.listen((account) {
      unawaited(_bind(account));
    });
    ready = _bind(accounts.snapshot);
  }

  final EmbyViewPreferences _preferences;
  final EmbyViewAccounts _accounts;
  final SpeechVoiceInput? _voice;
  final EmbyViewHost? _host;
  final EmbyViewSessionFactory createSession;
  final EmbyViewRegistration registration;
  late final StreamSubscription<AccountSnapshot> _subscription;
  late final Future<void> ready;
  late EmbyViewServices _services;
  EmbyViewSessionServices? _session;
  PlaybackEventBus? _playbackEvents;

  void _closePlaybackEvents() {
    final events = _playbackEvents;
    _playbackEvents = null;
    if (events != null) unawaited(events.close());
  }
  EmbyViewFailure? _failure;
  Future<void> _release = Future.value();
  String? _bindingKey;
  int _revision = 0;
  bool _closed = false;
  Future<void>? _closeFuture;

  EmbyViewServices get services => _services;
  EmbyViewFailure? get failure => _failure;

  /// Accounts await this before the underlying authenticated client can change.
  /// Device preferences and accounts remain available while user services vanish.
  Future<void> releaseCurrentSession() {
    if (_closed) return _closeFuture ?? Future.value();
    _session?.invalidate?.call();
    _closePlaybackEvents();
    final cancellingVoice = _cancelVoice();
    ++_revision;
    _bindingKey = null;
    _services = EmbyViewServices(
      preferences: _preferences,
      accounts: _accounts,
      voice: _voice,
      host: _host,
    );
    notifyListeners();
    final released = _release.then((_) async {
      await cancellingVoice;
      final old = _session;
      if (old != null) await old.dispose();
      _session = null;
    });
    _release = released.catchError((Object error) {
      _failure = error is EmbyViewFailure
          ? error
          : const EmbyViewFailure('无法结束旧用户的播放，请重试。', retryable: true);
      if (!_closed) notifyListeners();
    });
    return released;
  }

  Future<void> _bind(AccountSnapshot account) {
    if (_closed) return Future.value();
    final signedIn =
        account.phase == AccountPhase.signedIn &&
        account.current != null &&
        account.sessionId != null;
    final key = signedIn ? account.sessionId : null;
    if (key != null && key == _bindingKey) return _release;
    final changingAccount = key != null || _bindingKey != null || _session != null;
    final revision = ++_revision;
    _bindingKey = key;
    _session?.invalidate?.call();
    _closePlaybackEvents();
    // Signed-out discovery and chooser updates must not cancel input in the
    // device's login screen. Revoke only at an authenticated binding boundary.
    final cancellingVoice = changingAccount ? _cancelVoice() : Future<void>.value();
    _failure = null;
    _services = EmbyViewServices(
      preferences: _preferences,
      accounts: _accounts,
      voice: _voice,
      host: _host,
    );
    notifyListeners();
    // Serialize creation as well as teardown. A late factory must finish and
    // release its resources before a new account can own the playback manager.
    _release = _release.then((_) async {
      try {
        await cancellingVoice;
        final old = _session;
        if (old != null) await old.dispose();
        _session = null;
        if (!signedIn || _closed || revision != _revision) return;
        final created = await createSession(account);
        if (_closed || revision != _revision) {
          await created.dispose();
          return;
        }
        final events = PlaybackEventBus(
          created.data is BrowseCacheInvalidator
              ? created.data as BrowseCacheInvalidator
              : null,
        );
        _playbackEvents = events;
        final base = EmbyViewServices(
          preferences: _preferences,
          accounts: _accounts,
          sessionId: key,
          data: created.data,
          playback: created.playback,
          playbackEvents: events,
          immersion: created.immersion,
          subtitles: created.subtitles,
          learning: created.learning,
          voice: _voice,
          idle: created.idle,
          host: _host,
        );
        try {
          final subtitles = registration.stageTwoSubtitles?.call(base);
          _session = created;
          _services = EmbyViewServices(
            preferences: _preferences,
            accounts: _accounts,
            sessionId: key,
            data: created.data,
            playback: created.playback,
            playbackEvents: events,
            immersion: created.immersion,
            subtitles: subtitles,
            learning: created.learning,
            voice: _voice,
            idle: created.idle,
            host: _host,
            openPlayer: registration.tvPlayer != null
                ? (context, target, {origin, art}) async {
                    if (_closed || revision != _revision || !identical(_session, created)) return;
                    final tvScope = EvTvScope.maybeOf(context);
                    final baseBuilder = registration.tvPlayer!;
                    await EvPlayer.open(
                      context,
                      target,
                      origin: origin,
                      art: art,
                      playback: created.playback,
                      events: events,
                      builder: (innerCtx, session, {origin, art}) {
                        if (tvScope != null && EvTvScope.maybeOf(innerCtx) == null) {
                          return EvTvHoldScrollScope(
                            controller: tvScope.holdScroll,
                            child: EvTvScope(
                              services: tvScope.services,
                              nav: tvScope.nav,
                              holdScroll: tvScope.holdScroll,
                              requestTopBarFocus: tvScope.requestTopBarFocus,
                              reportActivity: tvScope.reportActivity,
                              child: Builder(
                                builder: (scopedCtx) => baseBuilder(
                                  scopedCtx,
                                  session,
                                  origin: origin,
                                  art: art,
                                ),
                              ),
                            ),
                          );
                        }
                        return baseBuilder(innerCtx, session, origin: origin, art: art);
                      },
                    );
                  }
                : registration.isPhoneRegistered
                ? (context, target, {origin, art}) async {
                    if (_closed || revision != _revision || !identical(_session, created)) return;
                    final phoneBuilder = registration.phonePlayer;
                    try {
                      await EvPlayer.open(
                        context,
                        target,
                        origin: origin,
                        art: art,
                        playback: created.playback,
                        events: events,
                        builder: phoneBuilder,
                      );
                    } finally {
                      PhoneMobilePlaybackPermit.clearPendingLaunchGrant();
                    }
                  }
                : null,
          );
          EvDiagnosticsLog.instance.record(
            'app',
            'session_bound',
            details: {
              'phase': account.phase.name,
              'subtitles': subtitles != null,
            },
          );
        } catch (_) {
          _closePlaybackEvents();
          await created.dispose();
          rethrow;
        }
      } catch (error) {
        if (_closed || revision != _revision) return;
        _bindingKey = null;
        _failure = error is EmbyViewFailure
            ? error
            : const EmbyViewFailure(
                'Unable to open this account.',
                retryable: true,
              );
        EvDiagnosticsLog.instance.record(
          'app',
          'session_bind_failed',
          level: 'WARN',
          details: {'code': _failure?.code ?? 'unknown'},
        );
      }
      if (!_closed && revision == _revision) notifyListeners();
    });
    return _release;
  }

  Future<void> _cancelVoice() async {
    try {
      await _voice?.cancel();
    } catch (_) {
      // The revision has already been revoked.
    }
  }

  /// Await this at application shutdown, before disposing account adapters.
  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    _closed = true;
    ++_revision;
    _session?.invalidate?.call();
    _closePlaybackEvents();
    final closingVoice = _voice?.close().catchError((_) {});
    await _subscription.cancel();
    _bindingKey = null;
    _services = EmbyViewServices(
      preferences: _preferences,
      accounts: _accounts,
      voice: _voice,
      host: _host,
    );
    await _release;
    final old = _session;
    _session = null;
    try {
      if (old != null) await old.dispose();
    } finally {
      await closingVoice;
    }
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

const embyViewHomePath = '/embyview';
const embyViewLoginPath = '/embyview-login';

String embyViewLoginRoute({
  EvLoginStep step = EvLoginStep.server,
  String? serverId,
}) {
  final params = <String, String>{
    if (step != EvLoginStep.server) 'step': step.name,
    if (serverId != null && serverId.isNotEmpty) 'serverId': serverId,
  };
  return params.isEmpty
      ? embyViewLoginPath
      : Uri(path: embyViewLoginPath, queryParameters: params).toString();
}

const bool kEmbyViewForcePhone = bool.fromEnvironment('EMBYVIEW_FORCE_PHONE');

bool isEmbyViewAndroidTvDevice({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
}) => isAndroid && isTV && flavor == 'embyview';

bool isEmbyViewTvDevice({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
}) => isEmbyViewAndroidTvDevice(isAndroid: isAndroid, isTV: isTV, flavor: flavor);

bool get isEmbyViewAndroidTv => isEmbyViewAndroidTvDevice(
  isAndroid: PlatformDetection.isAndroid,
  isTV: PlatformDetection.isTV && !PlatformDetection.canUsePhoneLayout,
  flavor: appFlavor,
);

bool get isEmbyViewTv => isEmbyViewTvDevice(
  isAndroid: PlatformDetection.isAndroid,
  isTV: PlatformDetection.isTV && !PlatformDetection.canUsePhoneLayout,
  flavor: appFlavor,
);

enum EmbyViewRegistrationKind { shared, phone }

EmbyViewRegistrationKind resolveEmbyViewRegistrationKind({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
  bool isMacOS = false,
  bool isWindows = false,
  bool forcePhone = false,
}) {
  if (isEmbyViewPhoneDevice(
    isAndroid: isAndroid,
    isTV: isTV,
    flavor: flavor,
    isMacOS: isMacOS,
    forcePhone: forcePhone,
  )) {
    return EmbyViewRegistrationKind.phone;
  }
  return EmbyViewRegistrationKind.shared;
}
EmbyViewRegistration resolveEmbyViewRegistration({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
  bool isMacOS = false,
  bool isWindows = false,
  bool forcePhone = false,
}) => switch (resolveEmbyViewRegistrationKind(
  isAndroid: isAndroid,
  isTV: isTV,
  flavor: flavor,
  isMacOS: isMacOS,
  isWindows: isWindows,
  forcePhone: forcePhone,
)) {
  EmbyViewRegistrationKind.phone => embyViewPhoneRegistration,
  EmbyViewRegistrationKind.shared => embyViewRegistration,
};

bool isEmbyViewPhoneDevice({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
  bool isMacOS = false,
  bool forcePhone = false,
}) => (isAndroid && !isTV && flavor == 'embyview') || (isMacOS && forcePhone);
bool get isEmbyViewPhone => isEmbyViewPhoneDevice(
  isAndroid: PlatformDetection.isAndroid,
  isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
  flavor: appFlavor,
  isMacOS: PlatformDetection.isMacOS,
  forcePhone: kEmbyViewForcePhone,
);
bool get isEmbyViewPlatform => PlatformDetection.isMacOS || PlatformDetection.isWindows || isEmbyViewAndroidTv || isEmbyViewPhone;

/// Whether the legacy 5-step Moonfin setup wizard must be bypassed for EmbyView.
bool shouldSkipSetupWizardForEmbyView({
  required bool isMacOS,
  bool isWindows = false,
  required bool isEmby,
  bool isEmbyTV = false,
  bool isEmbyPhone = false,
}) => (isMacOS || isWindows || isEmbyTV || isEmbyPhone) && isEmby;

/// Cold-start destination after restoring an EmbyView session.
String resolveEmbyViewColdStartRoute({required bool chooseUserOnStartup}) =>
    chooseUserOnStartup ? '$embyViewHomePath/users' : embyViewHomePath;

bool isEmbyViewPath(String path) =>
    path == embyViewHomePath || path.startsWith('$embyViewHomePath/');

bool isEmbyViewRoutePath(String path) =>
    isEmbyViewPath(path) ||
    path == embyViewLoginPath ||
    path.startsWith('$embyViewLoginPath/');

/// Whether the running app is currently in EmbyView mode (suppressing legacy
/// banners, in-app update checks, exit confirmation dialog, F1, and legacy
/// shortcut reference).
bool isEmbyViewAppMode({
  required String path,
  required bool isMacOS,
  bool isWindows = false,
  bool isEmbyTV = false,
  bool isEmbyPhone = false,
  bool? embyServersOnly,
  ServerType? activeServerType,
}) {
  if (isEmbyViewRoutePath(path)) return true;
  if (isEmbyPhone) return false; // Phone keeps legacy auth screens outside EmbyView routes.
  if (!isMacOS && !isWindows && !isEmbyTV) return false;
  if (activeServerType != null) return activeServerType == ServerType.emby;
  if (embyServersOnly != null) return embyServersOnly;
  try {
    if (GetIt.instance.isRegistered<SessionRepository>() &&
        GetIt.instance.isRegistered<ServerRepository>()) {
      final activeServerId = GetIt.instance<SessionRepository>().activeServerId;
      if (activeServerId != null && activeServerId.isNotEmpty) {
        final active = GetIt.instance<ServerRepository>().getServer(activeServerId);
        if (active != null) {
          return active.serverType == ServerType.emby;
        }
      }
    }
    if (GetIt.instance.isRegistered<ServerRepository>()) {
      final servers = GetIt.instance<ServerRepository>().servers;
      if (servers.isNotEmpty) {
        return servers.every((s) => s.serverType == ServerType.emby);
      }
    }
  } catch (_) {}
  return true;
}

/// The caller supplies verified platform, server and authentication state.
String? embyViewRouteRedirect({
  required String path,
  required bool isMacOS,
  bool isWindows = false,
  required bool isEmby,
  required bool authenticated,
  bool isEmbyTV = false,
  bool isEmbyPhone = false,
  required String legacyHome,
  required String signedOut,
  String? setupPath,
  bool homeRegistered = true,
}) {
  if (kEmbyViewPhonePreview && path == embyViewPhonePreviewPath) {
    return null;
  }
  final allowed = (isMacOS || isWindows || isEmbyTV || isEmbyPhone) && isEmby && authenticated;
  if (isEmbyViewPath(path) && !allowed) {
    return authenticated ? legacyHome : signedOut;
  }
  if (setupPath != null && path == setupPath && allowed) {
    return homeRegistered ? embyViewHomePath : legacyHome;
  }
  if (path == embyViewHomePath && allowed && !homeRegistered) return legacyHome;
  if (path == legacyHome && allowed && homeRegistered) return embyViewHomePath;
  return null;
}

/// Themed host for [EvSplashPage] used by [StartupScreen] on macOS EmbyView launches.
class EmbyViewSplashHost extends StatefulWidget {
  const EmbyViewSplashHost({
    super.key,
    this.serverName,
    this.statusText,
    this.preferences,
  });

  final String? serverName;
  final String? statusText;
  final EmbyViewPreferences? preferences;

  @override
  State<EmbyViewSplashHost> createState() => _EmbyViewSplashHostState();
}

class _EmbyViewSplashHostState extends State<EmbyViewSplashHost> {
  MachinePreferences? _ownedPrefs;

  EmbyViewPreferences? get _effectivePrefs =>
      widget.preferences ?? installedEmbyViewEntry?.services.preferences ?? _ownedPrefs;

  @override
  void initState() {
    super.initState();
    EvDiagnosticsLog.instance.record('app', 'splash_init');
    if (_effectivePrefs == null) {
      unawaited(_openPrefs());
    }
  }

  Future<void> _openPrefs() async {
    try {
      final prefs = await MachinePreferences.open();
      if (!mounted) {
        await prefs.close();
        return;
      }
      setState(() => _ownedPrefs = prefs);
    } catch (_) {}
  }

  @override
  void dispose() {
    final owned = _ownedPrefs;
    if (owned != null) unawaited(owned.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (EvGalleryLaunchConfig.isEnabled) {
      return EvGalleryHost(config: EvGalleryLaunchConfig.fromEnvironment());
    }
    final prefs = _effectivePrefs;
    return EvThemeScope(
      preferences: prefs,
      host: installedEmbyViewEntry?.services.host,
      isAndroidTv: isEmbyViewAndroidTv,
      themeMode: prefs == null ? ThemeMode.cinema : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          EvSplashPage(
            serverName: widget.serverName,
            statusText: widget.statusText,
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 52,
            child: _buildMacWindowDragArea(context),
          ),
        ],
      ),
    );
  }
}

/// Themed host for [EvLoginPage] wired to Moonfin repositories and frameless drag.
class EmbyViewLoginHost extends StatefulWidget {
  const EmbyViewLoginHost({
    super.key,
    this.initialStep = EvLoginStep.server,
    this.initialServerId,
    this.backend,
    this.preferences,
    this.onSignedIn,
    this.onExportDiagnostics,
  });

  final EvLoginStep initialStep;
  final String? initialServerId;
  final EvLoginBackend? backend;
  final EmbyViewPreferences? preferences;
  final VoidCallback? onSignedIn;
  final Future<void> Function()? onExportDiagnostics;

  @override
  State<EmbyViewLoginHost> createState() => _EmbyViewLoginHostState();
}

class _EmbyViewLoginHostState extends State<EmbyViewLoginHost> {
  final _loginKey = GlobalKey<EvLoginPageState>();
  late final EvLoginBackend _backend =
      widget.backend ?? MoonfinEvLoginBackend();
  MachinePreferences? _ownedPrefs;
  Object? _menuToken;

  EmbyViewPreferences? get _effectivePrefs =>
      widget.preferences ?? installedEmbyViewEntry?.services.preferences ?? _ownedPrefs;

  @override
  void initState() {
    super.initState();
    unawaited(
      _macWin(
        () => windowManager.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: true,
        ),
      ),
    );
    if (_effectivePrefs == null) {
      unawaited(_openPrefs());
    }
    _menuToken = EvMenuChannel.instance.registerHandler(_handleMenuAction);
    EvDiagnosticsLog.instance.record(
      'app',
      'login_init',
      details: {'step': widget.initialStep.name},
    );
  }

  bool _handleMenuAction(String action, EvMenuActionSource _) {
    switch (action) {
      case EvMenuAction.exportDiagnostics:
        unawaited(
          widget.onExportDiagnostics != null
              ? widget.onExportDiagnostics!()
              : evExportDiagnosticsViaDialog(),
        );
        return true;
      case EvMenuAction.back:
        return _loginKey.currentState?.handleBack() ?? false;
      default:
        return false;
    }
  }

  Future<void> _openPrefs() async {
    try {
      final prefs = await MachinePreferences.open();
      if (!mounted) {
        await prefs.close();
        return;
      }
      setState(() => _ownedPrefs = prefs);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    final owned = _ownedPrefs;
    if (owned != null) unawaited(owned.close());
    super.dispose();
  }

  Future<void> _handleSignedIn() async {
    if (widget.onSignedIn != null) {
      widget.onSignedIn!();
      return;
    }
    try {
      final entry = await ensureMoonfinEmbyViewEntry();
      await entry.services.accounts.restore();
    } catch (_) {}
    if (!mounted) return;
    GoRouter.maybeOf(context)?.go(embyViewHomePath);
  }

  void _handleLoginBack() {
    if (_loginKey.currentState?.handleBack() ?? false) return;
    if (isEmbyViewAndroidTv) {
      unawaited(SystemNavigator.pop());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (EvGalleryLaunchConfig.isEnabled) {
      return EvGalleryHost(config: EvGalleryLaunchConfig.fromEnvironment());
    }
    final prefs = _effectivePrefs;
    final host = installedEmbyViewEntry?.services.host;
    return EmbyViewAutoHideCursor(
      enabled: PlatformDetection.isWindows || host is WindowsEmbyViewHost,
      gamepadInputEvents: host is WindowsEmbyViewHost ? host.gamepadInputEvents : null,
      child: EvFocusRoot(
      initialKeyboardMode: isEmbyViewAndroidTv,
      onBack: _handleLoginBack,
      child: EvThemeScope(
        preferences: prefs,
        host: host,
        isAndroidTv: isEmbyViewAndroidTv,
        themeMode: prefs == null ? ThemeMode.cinema : null,
        child: EvLoginPage(
          key: _loginKey,
          backend: _backend,
          initialStep: widget.initialStep,
          initialServerId: widget.initialServerId,
          windowDragBuilder: _buildMacWindowDragArea,
          onSignedIn: () => unawaited(_handleSignedIn()),
        ),
      ),
      ),
    );
  }
}

List<RouteBase> buildEmbyViewRoutes({
  required WidgetBuilder legacyHome,
  EmbyViewRegistration? registration,
}) {
  final routes = registration ??
      resolveEmbyViewRegistration(
        isAndroid: PlatformDetection.isAndroid,
        isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
        flavor: appFlavor,
        isMacOS: PlatformDetection.isMacOS,
        isWindows: PlatformDetection.isWindows,
        forcePhone: kEmbyViewForcePhone,
      );
  final childRoutes = routes.isPhoneRegistered
      ? routes.phoneRoutes
      : routes.isTvRegistered
          ? routes.tvRoutes
          : routes.routes;
  return [
    GoRoute(
      path: embyViewHomePath,
      builder: (context, state) =>
          _EmbyViewHome(legacyHome: legacyHome, registration: routes),
      routes: [
        ...childRoutes,
        if (kEmbyViewPhonePreview) buildPhonePreviewGoRoute(),
      ],
    ),
  ];
}

class _EmbyViewHome extends StatelessWidget {
  const _EmbyViewHome({
    required this.registration,
    this.legacyHome,
    this.initialTvRoute,
    this.initialPhoneRoute,
  });

  final WidgetBuilder? legacyHome;
  final EmbyViewRegistration registration;
  final EvTvRoute? initialTvRoute;
  final String? initialPhoneRoute;

  @override
  Widget build(BuildContext context) {
    if (EvGalleryLaunchConfig.isEnabled) {
      return EvGalleryHost(config: EvGalleryLaunchConfig.fromEnvironment());
    }
    return ValueListenableBuilder<EmbyViewEntry?>(
      valueListenable: _installedEntry,
      builder: (context, entry, _) {
        if (entry == null) return legacyHome?.call(context) ?? const SizedBox.shrink();
        return ListenableBuilder(
          listenable: entry,
          builder: (context, _) {
            final services = entry.services;
            final home = registration.phoneHome ?? registration.tvHome ?? registration.stageThreeHome;
            if (home == null && initialTvRoute == null) {
              return legacyHome?.call(context) ?? const SizedBox.shrink();
            }
            final snap = services.accounts.snapshot;
            if (registration.isPhoneRegistered && !services.signedIn) {
              final login = registration.phoneLogin;
              if (login != null && (snap.phase == AccountPhase.signedOut || snap.phase == AccountPhase.choosing)) {
                return login(
                  context,
                  services,
                  initialStep: snap.phase == AccountPhase.choosing ? EvLoginStep.users : EvLoginStep.server,
                  serverId: snap.profiles.firstOrNull?.serverId,
                );
              }
              if (snap.phase == AccountPhase.signedOut || snap.phase == AccountPhase.choosing) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) GoRouter.maybeOf(context)?.go('/');
                });
              }
              return const Center(child: Text('正在连接…', textDirection: TextDirection.ltr));
            }
            if (registration.isPhoneRegistered && initialPhoneRoute != null) {
              return EvPhoneHost(
                services: services,
                initialRoute: initialPhoneRoute,
                downloadQueue: DownloadsLogic.current,
                loginBackendBuilder: _createTvLoginBackend,
                onLoginSignedIn: _handleTvLoginSignedIn,
                onCloseActivePlayer: () => _closeTvActivePlayer(context),
              );
            }
            if (registration.isTvRegistered && !services.signedIn) {
              final login = registration.tvLogin;
              if (login != null && (snap.phase == AccountPhase.signedOut || snap.phase == AccountPhase.choosing)) {
                return login(context, services,
                  initialStep: snap.phase == AccountPhase.choosing ? EvLoginStep.users : EvLoginStep.server,
                  serverId: snap.profiles.firstOrNull?.serverId);
              }
              // Stage one uses the existing Android authentication routes.
              if (initialTvRoute == null && (snap.phase == AccountPhase.signedOut || snap.phase == AccountPhase.choosing)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) GoRouter.maybeOf(context)?.go('/');
                });
              }
              return const Center(child: Text('正在连接…', textDirection: TextDirection.ltr));
            }
            if (initialTvRoute != null) {
              return _buildTvAppHost(context, services, initialRoute: initialTvRoute!);
            }
            if (!services.signedIn &&
                snap.phase != AccountPhase.switching &&
                snap.phase != AccountPhase.signingIn) {
              return switch (snap.phase) {
                AccountPhase.choosing => EmbyViewLoginHost(
                  initialStep: EvLoginStep.users,
                  initialServerId: snap.profiles.firstOrNull?.serverId,
                  preferences: services.preferences,
                ),
                AccountPhase.signedOut => EmbyViewLoginHost(
                  initialStep: EvLoginStep.server,
                  preferences: services.preferences,
                ),
                _ => EmbyViewSplashHost(
                  serverName: snap.serverName,
                  preferences: services.preferences,
                ),
              };
            }
            return home!(context, services);
          },
        );
      },
    );
  }
}

class _AndroidTvPlayerBackGuardScope extends StatefulWidget {
  const _AndroidTvPlayerBackGuardScope({
    required this.child,
    this.guard,
    this.onDispose,
  });
  final Widget child;
  final AndroidTvPlayerBackGuard? guard;
  final VoidCallback? onDispose;

  @override
  State<_AndroidTvPlayerBackGuardScope> createState() =>
      _AndroidTvPlayerBackGuardScopeState();
}

class _AndroidTvPlayerBackGuardScopeState
    extends State<_AndroidTvPlayerBackGuardScope> {
  AndroidTvPlayerBackGuard get _guard =>
      widget.guard ?? androidTvPlayerBackGuard;

  @override
  void initState() {
    super.initState();
    _guard.onPlayerOpened();
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    _guard.onPlayerClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Stage three calls this while stage five has not registered a player yet.
/// Returning `null` lets [EvPlayer.open] fall back to its built-in minimal page.
Widget? buildEmbyViewPlayer(
  BuildContext context,
  PlaybackSession session, {
  Rect? origin,
  CardArtwork? art,
  EmbyViewRegistration? registration,
}) {
  final effective = registration ?? embyViewRegistration;
  return effective.stageFivePlayer?.call(
    context,
    session,
    origin: origin,
    art: art,
  );
}

/// Parsed launcher identity from Windows launch arguments.
@immutable
class EmbyViewLaunchArgs {
  const EmbyViewLaunchArgs({this.launcherName});

  final String? launcherName;
}

/// Parses `--launcher=<Name>` or `--launcher <Name>`; old TV QA inputs are ignored.
EmbyViewLaunchArgs parseEmbyViewLaunchArgs(List<String> args) {
  String? launcherName;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i].trim();
    if (arg.startsWith('--launcher=')) {
      final value = arg.substring('--launcher='.length).trim();
      launcherName = value.isEmpty ? null : value;
    } else if (arg == '--launcher') {
      if (i + 1 < args.length && !args[i + 1].trim().startsWith('--')) {
        final value = args[++i].trim();
        launcherName = value.isEmpty ? null : value;
      } else {
        launcherName = null;
      }
    }
  }
  return EmbyViewLaunchArgs(launcherName: launcherName);
}

class _StaticEmbyViewHost implements EmbyViewHost {
  const _StaticEmbyViewHost(this.snapshot);

  @override
  final EmbyViewHostSnapshot snapshot;

  @override
  Stream<EmbyViewHostSnapshot> get changes => const Stream.empty();

  @override
  String? get launcherName => snapshot.launcherName;

  @override
  bool get exitsToLauncher => snapshot.exitsToLauncher;

  @override
  bool get gamepadPrimary => snapshot.gamepadPrimary;

  @override
  EvGamepadProfile get gamepadProfile => snapshot.gamepadProfile;

  @override
  bool get gamepadConnected => snapshot.gamepadConnected;

  @override
  Future<void> exit() => AppExit.closeApp();
}

/// Windows host coordinating `embyview/windows_host`, [DesktopGamepadBridge],
/// launcher identity and graceful process exit.
class WindowsEmbyViewHost implements EmbyViewHost {
  WindowsEmbyViewHost({
    MethodChannel? channel,
    DesktopGamepadBridge Function(VoidCallback onGamepadInput)? bridgeFactory,
    Future<void> Function()? closeActivePlayer,
    Future<void> Function()? closeEntry,
    Future<void> Function()? prepareForExit,
    Duration exitStepTimeout = const Duration(seconds: 3),
  }) : _channel = channel ?? const MethodChannel(channelName),
       _closeActivePlayer = closeActivePlayer ?? EvPlayer.closeActiveSession,
       _closeEntry = closeEntry,
       _prepareForExit = prepareForExit ?? AppExit.prepareForExit,
       _exitStepTimeout = exitStepTimeout {
    _bridge =
        bridgeFactory?.call(notifyGamepadInput) ??
        DesktopGamepadBridge(onGamepadInput: notifyGamepadInput);
    _snapshot = EmbyViewHostSnapshot(
      gamepadPrimary: true,
      gamepadProfile: _bridge.state.profile,
      gamepadConnected: _bridge.state.connected,
    );
  }

  static const String channelName = 'embyview/windows_host';

  final MethodChannel _channel;
  late final DesktopGamepadBridge _bridge;
  final Future<void> Function() _closeActivePlayer;
  final Future<void> Function()? _closeEntry;
  final Future<void> Function() _prepareForExit;
  final Duration _exitStepTimeout;

  final StreamController<EmbyViewHostSnapshot> _changes =
      StreamController<EmbyViewHostSnapshot>.broadcast();
  final StreamController<void> _gamepadInputs =
      StreamController<void>.broadcast(sync: true);

  late EmbyViewHostSnapshot _snapshot;
  StreamSubscription<DesktopGamepadState>? _bridgeSub;
  Future<void>? _initialArgsFuture;
  Future<void>? _exitFuture;
  bool _started = false;
  bool _disposed = false;

  @override
  EmbyViewHostSnapshot get snapshot => _snapshot;

  @override
  Stream<EmbyViewHostSnapshot> get changes => _changes.stream;

  @override
  String? get launcherName => _snapshot.launcherName;

  @override
  bool get exitsToLauncher => _snapshot.exitsToLauncher;

  @override
  bool get gamepadPrimary => _snapshot.gamepadPrimary;

  @override
  EvGamepadProfile get gamepadProfile => _snapshot.gamepadProfile;

  @override
  bool get gamepadConnected => _snapshot.gamepadConnected;

  Stream<void> get gamepadInputEvents => _gamepadInputs.stream;

  Future<void> get initialLaunchArgsReady =>
      _initialArgsFuture ?? Future<void>.value();

  void notifyGamepadInput() {
    if (!_disposed && !_gamepadInputs.isClosed) {
      _gamepadInputs.add(null);
    }
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    _bridgeSub = _bridge.changes.listen(_onGamepadStateChanged);
    _bridge.start();
    _onGamepadStateChanged(_bridge.state);
    _initialArgsFuture = _loadInitialLaunchArgs();
    unawaited(_initialArgsFuture);
  }

  Future<void> _loadInitialLaunchArgs() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('getLaunchArgs');
      if (_disposed) return;
      if (raw is List) {
        final args = raw.whereType<String>().toList(growable: false);
        applyLaunchArgs(args, isRelaunch: false);
      }
    } on MissingPluginException {
      // Running in unit tests or non-Windows host without channel registration.
    } on PlatformException {
      // Ignore startup channel errors.
    }
  }

  Future<Object?> _handleMethodCall(MethodCall call) async {
    if (_disposed) return null;
    if (call.method == 'onLaunchArgs' && call.arguments is List) {
      final args = (call.arguments as List)
          .whereType<String>()
          .toList(growable: false);
      applyLaunchArgs(args, isRelaunch: true);
    }
    return null;
  }

  void applyLaunchArgs(List<String> args, {required bool isRelaunch}) {
    if (_disposed) return;
    final parsed = parseEmbyViewLaunchArgs(args);
    _bridge.updateLauncherName(parsed.launcherName);
    _publish(
      _snapshot.copyWith(
        launcherName: parsed.launcherName,
        clearLauncherName: parsed.launcherName == null,
        exitsToLauncher: parsed.launcherName != null,
        gamepadProfile: _bridge.state.profile,
        gamepadConnected: _bridge.state.connected,
      ),
    );
    // The native host already restores and foregrounds the existing window
    // on a secondary launch. No route change or QA dispatch is needed here.
  }

  void _onGamepadStateChanged(DesktopGamepadState _) {
    if (_disposed) return;
    final current = _bridge.state;
    _publish(
      _snapshot.copyWith(
        gamepadProfile: current.profile,
        gamepadConnected: current.connected,
      ),
    );
  }

  void _publish(EmbyViewHostSnapshot next) {
    if (next == _snapshot) return;
    _snapshot = next;
    if (!_disposed && !_changes.isClosed) {
      _changes.add(next);
    }
  }

  @override
  Future<void> exit() => _exitFuture ??= _performExit();

  Future<void> _performExit() async {
    await _runExitStep(_closeActivePlayer);
    final closeEntry = _closeEntry;
    if (closeEntry != null) {
      await _runExitStep(closeEntry);
    }
    await _runExitStep(_prepareForExit);
    try {
      await dispose();
    } catch (_) {}
    try {
      await _channel.invokeMethod<void>('exitProcess', const <String, Object>{
        'code': 0,
      });
    } on MissingPluginException {
      // Unit tests without a native handler.
    } on PlatformException {
      // Best-effort exit invocation.
    }
  }

  Future<void> _runExitStep(Future<void> Function() step) async {
    try {
      await step().timeout(_exitStepTimeout, onTimeout: () {});
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_started) {
      _channel.setMethodCallHandler(null);
    }
    await _bridgeSub?.cancel();
    _bridgeSub = null;
    await _bridge.dispose();
    await _changes.close();
    await _gamepadInputs.close();
  }
}

/// Auto-hides the mouse cursor in Windows TV mode: starts hidden, shows on
/// mouse movement, hides again after [idleTimeout] (default 3s) or immediately
/// upon receiving any gamepad input.
class EmbyViewAutoHideCursor extends StatefulWidget {
  const EmbyViewAutoHideCursor({
    super.key,
    required this.child,
    this.enabled = true,
    this.idleTimeout = const Duration(seconds: 3),
    this.gamepadInputEvents,
  });

  final Widget child;
  final bool enabled;
  final Duration idleTimeout;
  final Stream<void>? gamepadInputEvents;

  @override
  State<EmbyViewAutoHideCursor> createState() => _EmbyViewAutoHideCursorState();
}

class _EmbyViewAutoHideCursorState extends State<EmbyViewAutoHideCursor> {
  bool _hidden = true;
  Timer? _hideTimer;
  StreamSubscription<void>? _gamepadSub;

  @override
  void initState() {
    super.initState();
    _subscribeGamepad();
  }

  @override
  void didUpdateWidget(covariant EmbyViewAutoHideCursor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.gamepadInputEvents, widget.gamepadInputEvents) ||
        oldWidget.enabled != widget.enabled) {
      unawaited(_gamepadSub?.cancel());
      _gamepadSub = null;
      if (!widget.enabled) {
        _hideTimer?.cancel();
        _hideTimer = null;
      } else {
        _subscribeGamepad();
      }
    }
  }

  void _subscribeGamepad() {
    if (!widget.enabled) return;
    _gamepadSub = widget.gamepadInputEvents?.listen((_) => _hideNow());
  }

  void _onPointerEvent(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    _hideTimer?.cancel();
    if (_hidden) {
      setState(() => _hidden = false);
    }
    _hideTimer = Timer(widget.idleTimeout, _hideNow);
  }

  void _hideNow() {
    _hideTimer?.cancel();
    _hideTimer = null;
    if (!mounted || _hidden) return;
    setState(() => _hidden = true);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    unawaited(_gamepadSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: _onPointerEvent,
      onPointerMove: _onPointerEvent,
      onPointerDown: _onPointerEvent,
      child: MouseRegion(
        cursor: _hidden ? SystemMouseCursors.none : SystemMouseCursors.basic,
        child: widget.child,
      ),
    );
  }
}
