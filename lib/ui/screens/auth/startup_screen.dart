import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:server_core/server_core.dart';

import '../../../auth/repositories/server_repository.dart';
import '../../../auth/repositories/session_repository.dart';
import '../../../auth/store/authentication_preferences.dart';
import '../../../auth/store/credential_store.dart';
import '../../../data/services/connectivity_service.dart';
import '../../../embyview/entry.dart';
import '../../../l10n/app_localizations.dart';
import '../../../util/pin_code_util.dart';
import '../../../util/platform_detection.dart';
import '../../../preference/preference_constants.dart';
import '../../navigation/destinations.dart';
import '../../widgets/adaptive/adaptive_dialog.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/pin_entry_dialog.dart';
import '../../widgets/focus/request_initial_focus.dart';

class StartupScreen extends StatefulWidget {
  final bool bootstrapActiveSession;

  const StartupScreen({
    super.key,
    this.bootstrapActiveSession = false,
  });

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  String? _embyServerName;

  bool get _useEmbyViewSplash {
    if (!isEmbyViewPlatform || isEmbyViewPhone) return false;
    try {
      final servers = GetIt.instance<ServerRepository>().servers;
      return servers.every((s) => s.serverType == ServerType.emby);
    } catch (_) {
      return true;
    }
  }

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeIn,
    );
    _fadeController.forward();
    _initialize();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  /// On a cold boot the app can win the race against Wi-Fi association and
  /// see the device as offline for a few seconds. Waiting here keeps the
  /// splash up briefly instead of bouncing the user to the offline fallback.
  /// Once online, also settle server reachability (the boot-time check runs
  /// before a client exists) so home loads in the right online/offline mode.
  Future<void> _waitForNetworkSettle() async {
    final connectivity = GetIt.instance<ConnectivityService>();
    if (!connectivity.isOnline) {
      await connectivity.waitForOnline(const Duration(seconds: 5));
    }
    if (connectivity.isOnline &&
        GetIt.instance.isRegistered<MediaServerClient>()) {
      try {
        await connectivity.recheckNow().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      } catch (_) {}
    }
  }

  Future<void> _initialize() async {
    final session = GetIt.instance<SessionRepository>();
    final serverRepo = GetIt.instance<ServerRepository>();
    final credentialStore = GetIt.instance<CredentialStore>();
    final authPrefs = GetIt.instance<AuthenticationPreferences>();

    if (session.state != SessionState.ready) {
      // Never wait here forever. A session that cannot finish restoring would
      // otherwise hold the splash with nothing on screen to say why.
      await session.stateStream
          .firstWhere((s) => s == SessionState.ready)
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () => SessionState.ready,
          );
    }

    await serverRepo.loadStoredServers();

    if (isEmbyViewPlatform && mounted) {
      final lastId = authPrefs.savedLastServerId;
      final candidate = (lastId.isNotEmpty ? serverRepo.getServer(lastId) : null) ??
          serverRepo.servers
              .where((s) => s.serverType == ServerType.emby)
              .firstOrNull;
      if (candidate != null &&
          candidate.serverType == ServerType.emby &&
          candidate.name.isNotEmpty) {
        setState(() => _embyServerName = candidate.name);
      }
    }

    if (widget.bootstrapActiveSession && session.activeUserId != null) {
      await _waitForNetworkSettle();
      if (!mounted) return;
      final activeServer = session.activeServerId == null
          ? null
          : serverRepo.getServer(session.activeServerId!);
      if (isEmbyViewPlatform &&
          activeServer?.serverType == ServerType.emby) {
        await ensureMoonfinEmbyViewEntry();
        if (mounted) context.go(embyViewHomePath);
      } else if (mounted) {
        context.go(Destinations.home);
      }
      return;
    }

    final behavior = authPrefs.loginBehavior;
    String? targetUserId;

    // Always start with the last-used server as a universal fallback so that
    // any edge case where a behavior-specific ID is not set still lands on
    // the correct server's user-select page rather than the Add Server screen.
    String? targetServerId = authPrefs.savedLastServerId.isNotEmpty
        ? authPrefs.savedLastServerId
        : null;

    if (behavior == UserSelectBehavior.lastUser) {
      targetUserId = authPrefs.savedLastUserId;
    } else if (behavior == UserSelectBehavior.currentUser) {
      final autoServerId = authPrefs.savedAutoLoginServerId;
      if (autoServerId.isNotEmpty) targetServerId = autoServerId;
      targetUserId = authPrefs.savedAutoLoginUserId;
    }

    bool pinEnabledForAutoLoginUser = false;
    if (targetUserId != null && targetUserId.isNotEmpty) {
      final store = GetIt.instance<PreferenceStore>();
      final pinUtil = PinCodeUtil(store, targetUserId);
      pinEnabledForAutoLoginUser = pinUtil.isPinEnabled;
    }

    final restored = (authPrefs.shouldAlwaysAuthenticate || pinEnabledForAutoLoginUser)
        ? false
        : (isEmbyViewPlatform
              ? await session.restoreSessionFast()
              : await session.restoreSession());

    if (!mounted) return;

    // Read the flag either way so a one-off failure doesn't carry over to the
    // next launch, but only warn when it cost the user something. A session
    // that came back has the token it needs and the warning is just noise.
    final storageFailed = credentialStore.consumeSecureStorageUnavailable();
    if (storageFailed && !(restored && session.activeUserId != null)) {
      await _showSecureStorageWarning();
      if (!mounted) return;
    }

    if (restored && session.activeUserId != null) {
      final store = GetIt.instance<PreferenceStore>();
      final pinUtil = PinCodeUtil(store, session.activeUserId!);

      if (pinUtil.isPinEnabled) {
        final verified = await PinEntryDialog.show(
          context,
          mode: PinEntryMode.verify,
          onVerify: pinUtil.verifyPin,
          onForgotPin: () {
            if (mounted) context.go(Destinations.serverSelect);
          },
        );

        if (!verified) {
          if (mounted) context.go(Destinations.serverSelect);
          return;
        }
      }

      final activeServer = session.activeServerId == null
          ? null
          : serverRepo.getServer(session.activeServerId!);
      final connectivity = GetIt.instance<ConnectivityService>();
      final skipNetworkSettle = isEmbyViewPlatform &&
          activeServer?.serverType == ServerType.emby &&
          connectivity.isOnline;
      if (!skipNetworkSettle && !connectivity.canReachServer) {
        await _waitForNetworkSettle();
      }
      if (!mounted) return;
      if (isEmbyViewPlatform &&
          activeServer?.serverType == ServerType.emby) {
        final entry = await ensureMoonfinEmbyViewEntry();
        if (!mounted) return;
        final chooseUser =
            entry.services.preferences.current.chooseUserOnStartup;
        if (!(chooseUser && !isEmbyViewAndroidTv && !PlatformDetection.isWindows && !isEmbyViewPhone)) {
          final data = entry.services.data;
          if (data != null) {
            unawaited(
              data
                  .home(
                    seriesSort: entry.services.preferences.current.seriesSort,
                  )
                  .then<void>((_) {}, onError: (_, _) {}),
            );
          }
        }
        context.go(
          resolveEmbyViewColdStartRoute(
            chooseUserOnStartup: chooseUser && !isEmbyViewAndroidTv && !PlatformDetection.isWindows && !isEmbyViewPhone,
          ),
        );
      } else {
        context.go(Destinations.home);
      }
    } else {
      if (mounted) {
        final targetServer = targetServerId != null && targetServerId.isNotEmpty
            ? serverRepo.getServer(targetServerId)
            : null;
        if ((PlatformDetection.isMacOS && !isEmbyViewPhone) ||
            PlatformDetection.isWindows ||
            isEmbyViewAndroidTv ||
            (isEmbyViewPhone && embyViewPhoneRegistration.phoneLogin != null)) {
          if (targetServer != null &&
              targetServer.serverType != ServerType.emby) {
            context.go('${Destinations.server}?serverId=$targetServerId');
          } else if (targetServer != null &&
              targetServer.serverType == ServerType.emby) {
            context.go(
              embyViewLoginRoute(
                step: EvLoginStep.users,
                serverId: targetServer.id,
              ),
            );
          } else if (serverRepo.servers
              .every((s) => s.serverType == ServerType.emby)) {
            context.go(embyViewLoginRoute(step: EvLoginStep.server));
          } else {
            context.go(Destinations.serverSelect);
          }
        } else if (targetServerId != null && targetServerId.isNotEmpty) {
          // A previously-used server is known — go straight to user selection
          // for that server rather than the Add Server page.
          context.go('${Destinations.server}?serverId=$targetServerId');
        } else {
          context.go(Destinations.serverSelect);
        }
      }
    }
  }

  Future<void> _showSecureStorageWarning() async {
    final l10n = AppLocalizations.of(context);
    await showFocusRestoringDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => AlertDialog.adaptive(
        title: Text(l10n.secureStorageUnavailable),
        content: Text(
          l10n.secureStorageUnavailableMessage,
        ),
        actions: [
          adaptiveDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  bool get _isLargeScreen {
    final platform = defaultTargetPlatform;
    return platform == TargetPlatform.linux ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows;
  }

  @override
  Widget build(BuildContext context) =>
      RequestInitialFocus(child: _buildContent(context));

  Widget _buildContent(BuildContext context) {
    if (_useEmbyViewSplash) {
      return EmbyViewSplashHost(serverName: _embyServerName);
    }
    final gradientColors = [
      AppColorScheme.background,
      AppColorScheme.surfaceVariant,
      AppColorScheme.surface,
    ];
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
        ),
        child: Center(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/logo_and_text.png',
                  height: _isLargeScreen ? 80 : 56,
                ),
                const SizedBox(height: 32),
                SizedBox(
                  height: 24,
                  width: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColorScheme.accent.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
