import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';

enum ShellRoute { connecting, loginUsers, loginServer, signedIn }

enum ShellDestination { users, loginUsers, loginServer, home, accountSettings }

const _keep = Object();

final class ShellState {
  ShellState({
    required AccountSnapshot account,
    required LocalPreferences preferences,
    required this.route,
    this.notice,
    this.busy = false,
    this.retrying = false,
    this.passwordProfile,
    this.errorMessage,
    List<ZoneTile> zones = const [],
    this.vocabCount = 0,
  }) : account = AccountSnapshot(
         phase: account.phase,
         current: account.current,
         profiles: List.unmodifiable(account.profiles),
         serverName: account.serverName,
         serverAddress: account.serverAddress,
         activeAddress: account.activeAddress,
         addresses: List.unmodifiable(account.addresses),
         serverVersion: account.serverVersion,
         latencyMs: account.latencyMs,
         triedAddressCount: account.triedAddressCount,
         connection: account.connection,
         sessionId: account.sessionId,
         failure: account.failure,
       ),
       preferences = preferences.copyWith(
         serverAddresses: Map.unmodifiable({
           for (final entry in preferences.serverAddresses.entries)
             entry.key: List<ServerAddressEntry>.unmodifiable(entry.value),
         }),
         serverAliases: Map.unmodifiable(preferences.serverAliases),
         zones: List.unmodifiable(preferences.zones),
         audioLanguages: List.unmodifiable(preferences.audioLanguages),
         subtitleLanguages: List.unmodifiable(preferences.subtitleLanguages),
         subtitleSources: Set.unmodifiable(preferences.subtitleSources),
         learningFocusTags: Set.unmodifiable(preferences.learningFocusTags),
       ),
       zones = List.unmodifiable(zones);

  final AccountSnapshot account;
  final LocalPreferences preferences;
  final ShellRoute route;
  final ConnectionNoticeEvent? notice;
  final bool busy, retrying;
  final AccountProfile? passwordProfile;
  final String? errorMessage;
  final List<ZoneTile> zones;
  final int vocabCount;

  List<AccountProfile> get profiles => List.unmodifiable([
    ...account.profiles,
    if (account.current case final current?)
      if (account.profiles.every((p) => p.id != current.id)) current,
  ]);

  String? get serverId =>
      account.current?.serverId ?? profiles.firstOrNull?.serverId;
  String get _rawAddress =>
      account.activeAddress?.url ?? account.serverAddress ?? '';
  String get serverAddress => formatServerAddressForDisplay(_rawAddress);
  String get serverName => resolveServerDisplayName(
    alias: preferences.serverAliasFor(
      serverId: serverId,
      serverName: account.serverName,
      serverAddress: _rawAddress,
    ),
    reportedName: account.serverName,
  );

  String get connectionLabel {
    final label = account.activeAddress?.label.trim();
    final raw = label?.isNotEmpty == true
        ? label!
        : (_rawAddress.trim().isEmpty
              ? ''
              : inferServerAddressLabel(_rawAddress));
    final network = raw == '内网' ? '局域网' : raw;
    final connected = network.isEmpty ? '已连接' : '已连接 · $network';
    return switch (account.connection) {
      ConnectionState.connected => connected,
      ConnectionState.disconnected => '已断开',
      ConnectionState.unknown => _rawAddress.trim().isEmpty ? '未连接' : connected,
    };
  }

  String? get offlineMessage => notice?.kind == ConnectionNoticeKind.offline
      ? '连不上${resolveServerDisplayName(reportedName: notice?.serverName)}'
      : null;

  String? get switchedMessage {
    final event = notice;
    if (event?.kind != ConnectionNoticeKind.switched) return null;
    final from = event!.fromLabel?.trim() ?? '',
        to = event.toLabel?.trim() ?? '';
    return to.isEmpty
        ? '内网连不上，已换到 Tailscale 地址'
        : from.isEmpty
        ? '已换到 $to 地址'
        : '$from连不上，已换到 $to 地址';
  }

  ShellState copyWith({
    AccountSnapshot? account,
    LocalPreferences? preferences,
    ShellRoute? route,
    Object? notice = _keep,
    bool? busy,
    bool? retrying,
    Object? passwordProfile = _keep,
    Object? errorMessage = _keep,
    List<ZoneTile>? zones,
    int? vocabCount,
  }) => ShellState(
    account: account ?? this.account,
    preferences: preferences ?? this.preferences,
    route: route ?? this.route,
    notice: identical(notice, _keep)
        ? this.notice
        : notice as ConnectionNoticeEvent?,
    busy: busy ?? this.busy,
    retrying: retrying ?? this.retrying,
    passwordProfile: identical(passwordProfile, _keep)
        ? this.passwordProfile
        : passwordProfile as AccountProfile?,
    errorMessage: identical(errorMessage, _keep)
        ? this.errorMessage
        : errorMessage as String?,
    zones: zones ?? this.zones,
    vocabCount: vocabCount ?? this.vocabCount,
  );
}

/// Account-bound shell. [state] exposes root route, account/profile list,
/// server header, preferences, zone catalog, vocabulary count, connection
/// notice (including attempted-address count), busy/retrying, password target
/// and operation error. Replace this object when the service binding changes.
/// [openUsers], [addAccount], [switchServer], [userSelected], [signedOut],
/// [loginCompleted] issue navigation requests; login forms themselves belong
/// to LoginLogic/UsersLogic. [selectProfile], [submitPassword],
/// [cancelPassword], [signOut] operate the avatar menu. Account service owns
/// the serialized teardown of playback and rollback of a failed switch.
/// Call [loadZones] at mount to load the top tabs; preference zone changes
/// reload them. Navigation callbacks must be handled by the owning host.
/// [retryConnection], [dismissNotice], [openAccountSettings] drive the Mac
/// connection capsule. While Home is mounted, the capsule retry calls
/// `HomeLogic.retry()` instead of [retryConnection]: it reconnects once and
/// then reloads home, matching Mac (ev_scope.dart:309–317).
/// [onProfileSelected] signals menu dismissal on success;
/// host resets the navigation stack when a new authenticated binding arrives.
/// UI owns countdowns (offline 8s then 10s, switched dismiss after 8s),
/// focus, stack, overlays and player closing presentation; playback refresh
/// remains with the existing page logic and its playbackEvents subscriptions.
final class ShellLogic extends ChangeNotifier {
  ShellLogic({
    required EmbyViewServices services,
    this.onNavigate,
    this.onProfileSelected,
  }) : _services = services {
    final bound =
        services.signedIn &&
        services.accounts.snapshot.sessionId == services.sessionId;
    final initialZones = bound
        ? (services.data?.cachedZones() ?? const <ZoneTile>[])
        : const <ZoneTile>[];
    _state = ShellState(
      account: services.accounts.snapshot,
      preferences: services.preferences.current,
      route: routeFor(services),
      zones: initialZones,
      vocabCount: services.learning?.vocab.length ?? 0,
    );
    _subs.addAll([
      services.accounts.changes.listen(_onAccount),
      services.accounts.connectionNotices.listen((event) {
        // N3: notices that arrive while a user switch (or sign-out) is in
        // progress are dropped on purpose, by the leaving binding and by the
        // host's interim no-session binding alike. They come from probes of
        // the session being torn down and can name the previous user's
        // server. The next session does not need them: the header reads the
        // active address and connection from the account snapshot, and if
        // the server is still unreachable its home load fails, shows its own
        // connection error and, with auto-switch on, probes again and emits
        // a fresh notice for the new binding.
        if (!_bindingValid ||
            _services.accounts.snapshot.phase == AccountPhase.switching) {
          return;
        }
        _emit(
          state.copyWith(
            // "Recovered" replaces a visible offline/switched notice (TV shows
            // a short banner, Mac just dismisses); with nothing shown it clears.
            notice:
                event.kind == ConnectionNoticeKind.recovered &&
                    state.notice == null
                ? null
                : event,
          ),
        );
      }),
      services.preferences.changes.listen((prefs) {
        final prev = state.preferences.zones;
        final next = prefs.zones;
        final changed =
            prev.length != next.length ||
            List.generate(prev.length, (i) => i).any(
              (i) =>
                  prev[i].id != next[i].id ||
                  prev[i].name != next[i].name ||
                  prev[i].iconKey != next[i].iconKey ||
                  prev[i].colorSlot != next[i].colorSlot,
            );
        _emit(state.copyWith(preferences: prefs));
        if (changed) unawaited(loadZones(force: true));
      }),
      if (services.learning != null)
        services.learning!.vocabChanges.listen((entries) {
          if (_bindingValid) _emit(state.copyWith(vocabCount: entries.length));
        }),
    ]);
  }

  final EmbyViewServices _services;
  final void Function(ShellDestination destination, String? serverId)?
  onNavigate;
  final ValueChanged<AccountProfile>? onProfileSelected;
  final _subs = <StreamSubscription<dynamic>>[];
  late ShellState _state;
  ShellState get state => _state;
  bool _disposed = false;
  int _zoneToken = 0, _retryToken = 0;
  bool get _bindingValid =>
      !_disposed &&
      (_services.sessionId == null
          ? _services.accounts.snapshot.sessionId == null
          : _services.accounts.snapshot.phase == AccountPhase.signedIn &&
                _services.accounts.snapshot.sessionId == _services.sessionId);

  static ShellRoute routeFor(EmbyViewServices services) => _route(
    services.accounts.snapshot,
    services.signedIn &&
        services.accounts.snapshot.sessionId == services.sessionId,
  );

  static ShellRoute _route(AccountSnapshot account, bool bound) =>
      switch (account.phase) {
        AccountPhase.choosing => ShellRoute.loginUsers,
        AccountPhase.signedOut => ShellRoute.loginServer,
        AccountPhase.switching || AccountPhase.signingIn => ShellRoute.signedIn,
        _ => bound ? ShellRoute.signedIn : ShellRoute.connecting,
      };

  void _emit(ShellState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _onAccount(AccountSnapshot account) {
    if (_disposed) return;
    final bound =
        _services.signedIn && account.sessionId == _services.sessionId;
    var next = state.copyWith(account: account, route: _route(account, bound));
    if (!_bindingValid) {
      ++_zoneToken;
      ++_retryToken;
      next = next.copyWith(
        zones: const [],
        notice: null,
        retrying: false,
        vocabCount: 0,
      );
    }
    _emit(next);
  }

  Future<void> loadZones({bool force = false}) async {
    final data = _services.data;
    if (!_bindingValid || data == null) return;
    final token = ++_zoneToken;
    final cached = data.cachedZones();
    final hasCached = cached != null && cached.isNotEmpty;
    if (hasCached && !zoneTileListNavEquals(state.zones, cached)) {
      _emit(state.copyWith(zones: cached));
    }
    try {
      final zones = await data.zones();
      if (_bindingValid && token == _zoneToken && (zones.isNotEmpty || force)) {
        if (!zoneTileListNavEquals(state.zones, zones)) {
          _emit(state.copyWith(zones: zones));
        }
      }
    } catch (_) {
      if (_bindingValid && token == _zoneToken && force && !hasCached) {
        _emit(state.copyWith(zones: const []));
      }
    }
  }

  void _navigate(ShellDestination dest, {String? serverId}) {
    if (!_disposed) onNavigate?.call(dest, serverId);
  }

  void openUsers() => _navigate(ShellDestination.users);
  void addAccount() =>
      _navigate(ShellDestination.loginUsers, serverId: state.serverId);
  void switchServer() => _navigate(ShellDestination.loginServer);
  void userSelected() => _navigate(ShellDestination.home);
  void loginCompleted() => _navigate(ShellDestination.home);
  void signedOut() =>
      _navigate(ShellDestination.loginUsers, serverId: state.serverId);

  bool get _blocked =>
      _disposed ||
      state.busy ||
      state.account.phase == AccountPhase.switching ||
      state.account.phase == AccountPhase.signingIn;

  Future<void> selectProfile(AccountProfile profile, {String? password}) async {
    if (_blocked) return;
    if (state.account.current?.id == profile.id &&
        state.account.phase == AccountPhase.signedIn &&
        password == null) {
      cancelPassword();
      if (!_disposed) onProfileSelected?.call(profile);
      return;
    }
    _emit(state.copyWith(busy: true, errorMessage: null));
    try {
      await _services.accounts.switchTo(profile.id, password: password);
      if (_disposed) return;
      _onAccount(_services.accounts.snapshot);
      _emit(
        state.copyWith(busy: false, passwordProfile: null, errorMessage: null),
      );
      if (!_disposed) onProfileSelected?.call(profile);
    } catch (error) {
      if (_disposed) return;
      final failure = error is EmbyViewFailure ? error : null;
      final needsPassword =
          password != null ||
          (failure != null &&
              (const {
                    'password_required',
                    'auth_required',
                    'unauthorized',
                    'invalid_credentials',
                    'sign_in_failed',
                  }.contains(failure.code?.toLowerCase()) ||
                  failure.reason.contains('密码') ||
                  failure.reason.contains('重新登录')));
      _onAccount(_services.accounts.snapshot);
      _emit(
        state.copyWith(
          busy: false,
          passwordProfile: needsPassword ? profile : null,
          errorMessage: failure?.reason ?? '切换用户失败，请重试。',
        ),
      );
    }
  }

  Future<void> submitPassword(String password) async {
    final profile = state.passwordProfile;
    if (profile != null) await selectProfile(profile, password: password);
  }

  void cancelPassword() {
    if (!_blocked) {
      _emit(state.copyWith(passwordProfile: null, errorMessage: null));
    }
  }

  Future<void> signOut() async {
    if (_blocked) return;
    // The account change rebuilds the shell's logic before this completes;
    // the user still asked to leave, so deliver the navigation regardless.
    final navigate = onNavigate;
    final serverId = state.serverId;
    _emit(
      state.copyWith(busy: true, errorMessage: null, passwordProfile: null),
    );
    try {
      await _services.accounts.signOut();
      if (_disposed) return;
      _onAccount(_services.accounts.snapshot);
      _emit(state.copyWith(busy: false));
    } catch (error) {
      if (_disposed) return;
      _onAccount(_services.accounts.snapshot);
      _emit(
        state.copyWith(
          busy: false,
          errorMessage: error is EmbyViewFailure ? error.reason : '退出登录失败，请重试。',
        ),
      );
    } finally {
      // Mac routes to the user picker even if signOut throws.
      navigate?.call(ShellDestination.loginUsers, serverId);
    }
  }

  void dismissNotice() => _emit(state.copyWith(notice: null));

  void openAccountSettings() {
    dismissNotice();
    _navigate(ShellDestination.accountSettings);
  }

  Future<void> retryConnection() async {
    if (!_bindingValid || state.retrying) return;
    final token = ++_retryToken;
    _emit(state.copyWith(retrying: true));
    try {
      await _services.accounts.retryConnection();
    } catch (_) {
      // Mac's triggerConnectionRetry swallows probe failures.
    } finally {
      if (_bindingValid && token == _retryToken) {
        _emit(state.copyWith(retrying: false));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }
}
