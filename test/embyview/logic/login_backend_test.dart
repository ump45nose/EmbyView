import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/auth/models/login_state.dart' as auth;
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/server_addition_state.dart';
import 'package:moonfin/auth/models/silo_native_offer.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/auth_repository.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/server_user_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/embyview/logic/login/login_logic.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/data/accounts.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/logic/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/login/ev_moonfin_login_backend.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _primary = 'http://primary.invalid:8096';
const _backup = 'http://backup.invalid:8096';
const _third = 'https://third.invalid';

class _Servers extends Fake implements ServerRepository, AuthenticationStore {
  Server stored = Server(
    id: 'server',
    name: 'Emby',
    address: _backup,
    version: '4.10',
    serverType: ServerType.emby,
    dateAdded: DateTime(2026),
  );

  late final other = Server(
    id: 'other',
    name: 'Other',
    address: _third,
    version: '4.10',
    serverType: ServerType.emby,
    dateAdded: DateTime(2026),
  );
  final calls = <String>[];
  final users = <PrivateUser>[
    PrivateUser(
      id: 'old',
      name: 'Old',
      serverId: 'server',
      accessToken: 'old-token',
      lastUsed: DateTime(2026),
    ),
    PrivateUser(
      id: 'new',
      name: 'New',
      serverId: 'server',
      accessToken: 'new-token',
      lastUsed: DateTime(2026),
    ),
    PrivateUser(
      id: 'new',
      name: 'New',
      serverId: 'other',
      accessToken: 'new-token',
      lastUsed: DateTime(2026),
    ),
  ];
  @override
  List<Server> getServers() => [stored, other];
  @override
  List<Server> get servers => getServers();
  @override
  List<PrivateUser> getUsers(String id) =>
      users.where((u) => u.serverId == id).toList();
  @override
  PrivateUser? getUser(String serverId, String userId) =>
      getUsers(serverId).where((u) => u.id == userId).firstOrNull;
  ServerUnableToConnect failure = const ServerUnableToConnect(
    candidatesTried: [_primary],
    lastErrorType: 'connectionError',
    lastErrorMessage: 'Connection refused (errno = 61)',
  );

  @override
  Future<Server?> addServer(
    String address, {
    SiloNativeOfferHandler? offerSiloNative,
  }) async {
    calls.add(address);
    return address == _backup ? stored : null;
  }

  @override
  ServerUnableToConnect get lastFailure => failure;

  @override
  Future<void> loadStoredServers() async {}

  @override
  Server? getServer(String id) =>
      getServers().where((s) => s.id == id).firstOrNull;

  @override
  Future<void> updateServer(Server server) async => stored = server;
}

class _Users extends Fake implements ServerUserRepository {
  @override
  List<PrivateUser> getStoredServerUsers(String serverId) => [];
  @override
  Future<List<PublicUser>> getPublicServerUsers(Server server) async => [];
}

class _Auth extends Fake implements AuthRepository {
  auth.LoginState result = const auth.ApiClientError(
    error: 'opaque response',
    errorType: 'badResponse',
    statusCode: 401,
  );
  @override
  Future<auth.LoginState> authenticate({
    required MediaServerClient client,
    required String serverId,
    required String username,
    required String password,
  }) async {
    if (result is auth.Authenticated) {
      client.accessToken = 'new-token';
      client.userId = 'new';
    }
    return result;
  }
}

class _Client extends Fake implements MediaServerClient {
  @override
  String? accessToken = 'old-token';
  @override
  String? userId = 'old';
  bool disposed = false;
  @override
  void dispose() => disposed = true;
}

class _Clients extends Fake implements MediaServerClientFactory {
  final active = _Client();
  final other = _Client();
  _Client? temporary;
  @override
  MediaServerClient getClient({
    required String serverId,
    required ServerType serverType,
    required String baseUrl,
  }) => serverId == 'server' ? active : other;

  @override
  MediaServerClient createAuthenticationClient({
    required ServerType serverType,
    required String baseUrl,
  }) => temporary = _Client();

  @override
  MediaServerClient? getClientIfExists(String serverId) => null;
}

class _Sessions extends Fake implements SessionRepository {
  @override
  String? activeServerId;
  @override
  String? activeUserId;
  final calls = <String>[];
  @override
  Future<bool> switchCurrentSession({
    required String serverId,
    required String userId,
    String? username,
    String? password,
    bool validateToken = false,
  }) async {
    calls.add('$serverId/$userId');
    activeServerId = serverId;
    activeUserId = userId;
    return true;
  }
}

class _AuthPrefs extends Fake implements AuthenticationPreferences {
  @override
  String get savedLastServerId => 'other';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Servers servers;
  late _Auth authRepo;
  late MoonfinEvLoginBackend backend;
  late _Sessions sessions;
  late _Clients clients;
  setUp(() {
    servers = _Servers();
    authRepo = _Auth();
    sessions = _Sessions();
    clients = _Clients();
    backend = MoonfinEvLoginBackend(
      servers: servers,
      serverUsers: _Users(),
      auth: authRepo,
      sessions: sessions,
      clients: clients,
      authPrefs: _AuthPrefs(),
    );
  });

  test('real login adapter persists the entire ordered list to machine prefs and repository', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await MachinePreferences.open(useSmb: false);
    final logic = LoginLogic(backend: backend, preferences: prefs);
    addTearDown(logic.dispose);
    addTearDown(prefs.close);
    await logic.connectAddresses([_primary, _backup, _third]);
    sessions.activeServerId = 'server';
    // 这里只验证已保存的地址，不依赖测试机能否发送局域网广播。
    final reopened = LoginLogic(
      backend: backend,
      preferences: prefs,
      useOrderedAddresses: true,
      initialDiscoveredServers: const [],
    );
    addTearDown(reopened.dispose);
    await reopened.initialize();
    expect(reopened.state.addresses, [_primary, _backup, _third]);
    final target = LoginLogic(
      backend: backend,
      preferences: prefs,
      useOrderedAddresses: true,
      initialDiscoveredServers: const [],
      initialServerId: 'other',
    );
    addTearDown(target.dispose);
    await target.initialize();
    expect(target.state.addresses, [_third]);
    expect(servers.calls, [_primary, _backup]);
    expect(logic.state.step, EvLoginStep.pass);
    expect(servers.stored.address, _backup);
    expect(servers.stored.candidateAddresses, [_primary, _backup, _third]);
    final reloaded = await MachinePreferences.open(useSmb: false);
    addTearDown(reloaded.close);
    expect(reloaded.current.serverAddresses['server']!.map((e) => e.url), [
      _primary,
      _backup,
      _third,
    ]);
    expect(
      (logic.state.addressAttempts.first.result as EvServerConnectFailure)
          .failure
          .kind,
      EvConnectFailureKind.refused,
    );
  });

  test(
    'connection adapter exposes transport classifications and HTTP status',
    () async {
      for (final (failure, kind, status) in [
        (
          const ServerUnableToConnect(
            candidatesTried: [],
            lastErrorType: 'connectionTimeout',
          ),
          EvConnectFailureKind.timeout,
          null,
        ),
        (
          const ServerUnableToConnect(
            candidatesTried: [],
            lastErrorMessage: 'Failed host lookup',
          ),
          EvConnectFailureKind.hostNotFound,
          null,
        ),
        (
          const ServerUnableToConnect(
            candidatesTried: [],
            lastErrorType: 'badResponse',
            lastStatusCode: 503,
          ),
          EvConnectFailureKind.http,
          503,
        ),
        (
          const ServerUnableToConnect(
            candidatesTried: [],
            lastErrorType: 'badCertificate',
          ),
          EvConnectFailureKind.certificate,
          null,
        ),
      ]) {
        servers.failure = failure;
        final result =
            await backend.connectServer(_primary) as EvServerConnectFailure;
        expect(result.failure.kind, kind);
        expect(result.failure.statusCode, status);
        if (kind == EvConnectFailureKind.timeout) {
          expect(result.failure.timeoutSeconds, isNotNull);
        }
      }
    },
  );

  test('real login adapter maps auth HTTP and network failures without changing legacy message', () async {
    final logic = LoginLogic(backend: backend);
    addTearDown(logic.dispose);
    await logic.connect(_backup);
    for (final (result, kind, status) in [
      (
        const auth.ApiClientError(error: 'opaque', statusCode: 401),
        EvAuthFailureKind.invalidCredentials,
        401,
      ),
      (const auth.ServerUnavailable(), EvAuthFailureKind.network, null),
      (const auth.SignInForbidden(), EvAuthFailureKind.other, 403),
      (
        const auth.ApiClientError(error: 'opaque', statusCode: 500),
        EvAuthFailureKind.other,
        500,
      ),
    ]) {
      authRepo.result = result;
      await logic.submitPassword(username: 'test', password: 'wrong');
      expect(logic.state.authFailure?.kind, kind);
      expect(logic.state.authFailure?.httpStatus, status);
      if (status == 401) expect(logic.state.authError, '登录失败：opaque');
    }
  });
  for (final serverId in ['server', 'other']) {
    test(
      'login $serverId waits for real accounts transition before changing session',
      () async {
        sessions.activeServerId = 'server';
        sessions.activeUserId = 'old';
        final drained = Completer<void>();
        final enteredDrain = Completer<void>();
        final accounts = MoonfinEmbyViewAccounts(
          store: servers,
          sessions: sessions,
          auth: authRepo,
          servers: servers,
          clients: clients,
          chooseUserOnStartup: () => false,
          beforeSessionChange: () {
            enteredDrain.complete();
            return drained.future;
          },
        );
        addTearDown(accounts.close);
        final loginBackend = MoonfinEvLoginBackend(
          servers: servers,
          serverUsers: _Users(),
          auth: authRepo,
          sessions: sessions,
          clients: clients,
          authPrefs: _AuthPrefs(),
          transitionSession: accounts.completeLogin,
        );
        final target = EvConnectedServer(
          id: serverId,
          name: 'Target',
          address: serverId == 'server' ? _backup : _third,
        );
        // Bad credentials must neither drain playback nor switch sessions.
        await expectLater(
          loginBackend.signInManually(
            server: target,
            username: 'New',
            password: 'wrong',
          ),
          throwsA(isA<EvAuthFailure>()),
        );
        expect(enteredDrain.isCompleted, isFalse);
        expect(sessions.calls, isEmpty);
        authRepo.result = auth.Authenticated(userId: 'new', serverId: serverId);
        final login = serverId == 'server'
            ? loginBackend.signInWithUser(
                server: target,
                user: const EvLoginUser(id: 'new', name: 'New'),
                password: 'success',
              )
            : loginBackend.signInManually(
                server: target,
                username: 'New',
                password: 'success',
              );
        await enteredDrain.future;
        expect(sessions.calls, isEmpty);
        expect(sessions.activeUserId, 'old');
        expect(clients.active.accessToken, 'old-token');
        expect(clients.active.userId, 'old');
        if (serverId == 'server') expect(clients.temporary?.disposed, isTrue);
        expect(accounts.snapshot.phase, AccountPhase.signingIn);
        drained.complete();
        await login;
        expect(sessions.calls, ['$serverId/new']);
        expect(accounts.snapshot.phase, AccountPhase.signedIn);
        expect(accounts.snapshot.current?.serverId, serverId);
      },
    );
  }
}
