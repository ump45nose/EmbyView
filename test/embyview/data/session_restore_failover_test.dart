import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/auth/store/credential_store.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/socket_handler.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUsersApi extends Fake implements UsersApi {
  int calls = 0;

  @override
  Future<ServerUser> getCurrentUser() async {
    calls++;
    return const ServerUser(id: 'u1', name: 'Alice');
  }
}

class _FakeSessionApi extends Fake implements SessionApi {
  @override
  Future<void> reportCapabilities(Map<String, dynamic> capabilities) async {}
}

class _FakeClient extends Fake implements MediaServerClient {
  _FakeClient({required this.baseUrl, required this.usersApiFake});

  final _FakeUsersApi usersApiFake;
  final _sessionApiFake = _FakeSessionApi();

  @override
  String baseUrl;

  @override
  ServerType get serverType => ServerType.emby;

  @override
  String? accessToken;

  @override
  String? userId;

  @override
  UsersApi get usersApi => usersApiFake;

  @override
  SessionApi get sessionApi => _sessionApiFake;
}

class _FakeClientFactory extends Fake implements MediaServerClientFactory {
  _FakeClientFactory(this.usersApi);

  final _FakeUsersApi usersApi;
  _FakeClient? client;
  final List<String> requestedBaseUrls = [];

  @override
  MediaServerClient getClient({
    required String serverId,
    required ServerType serverType,
    required String baseUrl,
  }) {
    requestedBaseUrls.add(baseUrl);
    return client ??= _FakeClient(baseUrl: baseUrl, usersApiFake: usersApi);
  }

  @override
  MediaServerClient? getClientIfExists(String serverId) => client;
}

class _FakeAuthStore extends Fake implements AuthenticationStore {
  _FakeAuthStore(this.server, this.user);

  Server server;
  PrivateUser user;

  @override
  Server? getServer(String serverId) => serverId == server.id ? server : null;

  @override
  Future<void> putServer(Server next) async {
    server = next;
  }

  @override
  List<PrivateUser> getUsers(String serverId) =>
      serverId == server.id ? [user] : const [];

  @override
  Future<void> putUser(PrivateUser next) async {
    user = next;
  }
}

class _FakeServerRepo extends Fake implements ServerRepository {
  _FakeServerRepo(this.server);

  Server server;
  final List<Server> updatedServers = [];

  @override
  Server? getServer(String serverId) => serverId == server.id ? server : null;

  @override
  Future<Server> withCheckedType(Server s) async => s;

  @override
  Future<void> updateServer(Server next) async {
    server = next;
    updatedServers.add(next);
  }
}

class _FakeAuthPrefs extends Fake implements AuthenticationPreferences {
  @override
  UserSelectBehavior get loginBehavior => UserSelectBehavior.lastUser;

  @override
  String get savedLastServerId => 'srv-emby';

  @override
  String get savedLastUserId => 'u1';

  @override
  Future<void> setLastServerId(String id) async {}

  @override
  Future<void> setLastUserId(String id) async {}
}

class _FakeCredentialStore extends Fake implements CredentialStore {
  @override
  Future<String?> getToken(String serverId) async => 'tok-1';
}

class _FakeSocketHandler extends Fake implements SocketHandler {
  @override
  Stream<ServerWebSocketMessage> get events => const Stream.empty();

  @override
  void connectTo(MediaServerClient client) {}
}

class _FakeUserRepository extends Fake implements UserRepository {
  @override
  void setCurrentUser(User? user) {}
}

class _FakePluginSync extends Fake implements PluginSyncService {
  @override
  void resetState({
    bool keepIncompleteRecordings = false,
    bool notify = true,
    bool stopStream = true,
  }) {}

  @override
  bool isSyncInitializedForServer(
    MediaServerClient client, {
    String? serverId,
  }) => true;

  @override
  Future<void> syncOnLogin(
    MediaServerClient client, {
    String? serverId,
  }) async {}

  @override
  Future<void> syncNotificationPrefs(MediaServerClient client) async {}

  @override
  Future<bool> configureSeerr(
    MediaServerClient client, {
    String? username,
    String? password,
  }) async => false;
}

class _HangingUsersApi extends _FakeUsersApi {
  @override
  Future<ServerUser> getCurrentUser() {
    calls++;
    return Completer<ServerUser>().future;
  }
}

void main() {
  setUp(() async {
    await GetIt.instance.reset();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await GetIt.instance.reset();
  });

  test('restoreSession fails over from unreachable LAN address to reachable backup Emby address', () async {
    SharedPreferences.setMockInitialValues({
      'embyview.machine.v1': jsonEncode({
        'autoSwitchServerAddress': true,
        'serverAddresses': {
          'srv-emby': [
            {'id': 'lan', 'url': 'http://192.168.1.50:8096', 'label': '内网'},
            {'id': 'wan', 'url': 'https://emby.example.ts.net', 'label': 'Tailscale'},
          ],
        },
      }),
    });

    final server = Server(
      id: 'srv-emby',
      name: 'NAS',
      address: 'http://192.168.1.50:8096',
      version: '4.10.2',
      serverType: ServerType.emby,
      dateAdded: DateTime(2026),
    );
    final user = PrivateUser(
      id: 'u1',
      serverId: 'srv-emby',
      name: 'Alice',
      accessToken: 'tok-1',
      lastUsed: DateTime(2026),
    );
    final authStore = _FakeAuthStore(server, user);
    final serverRepo = _FakeServerRepo(server);
    final usersApi = _FakeUsersApi();
    final clientFactory = _FakeClientFactory(usersApi);
    final probed = <String>[];

    final repo = SessionRepository(
      authStore,
      _FakeAuthPrefs(),
      _FakeCredentialStore(),
      clientFactory,
      _FakeSocketHandler(),
      serverRepo,
      _FakeUserRepository(),
      _FakePluginSync(),
      embyAddressProbe: (url, timeout) async {
        probed.add(url);
        expect(timeout, const Duration(seconds: 3));
        return url == 'https://emby.example.ts.net';
      },
    );

    // Full DI graph (DownloadService/StoragePathService) is not registered in
    // this unit test, so switchCurrentSession stops after token validation;
    // verify the full failover + persistence + token validation sequence ran.
    await repo.restoreSession();
    expect(probed, ['http://192.168.1.50:8096', 'https://emby.example.ts.net']);
    expect(clientFactory.requestedBaseUrls, ['https://emby.example.ts.net']);
    expect(clientFactory.client?.baseUrl, 'https://emby.example.ts.net');
    expect(serverRepo.server.address, 'https://emby.example.ts.net');
    expect(authStore.server.address, 'https://emby.example.ts.net');
    expect(usersApi.calls, 1);
  });

  test('restoreSession respects autoSwitchServerAddress=false without probing backup addresses', () async {
    SharedPreferences.setMockInitialValues({
      'embyview.machine.v1': jsonEncode({
        'autoSwitchServerAddress': false,
        'serverAddresses': {
          'srv-emby': [
            {'id': 'lan', 'url': 'http://192.168.1.50:8096', 'label': '内网'},
            {'id': 'wan', 'url': 'https://emby.example.ts.net', 'label': 'Tailscale'},
          ],
        },
      }),
    });

    final server = Server(
      id: 'srv-emby',
      name: 'NAS',
      address: 'http://192.168.1.50:8096',
      version: '4.10.2',
      serverType: ServerType.emby,
      dateAdded: DateTime(2026),
    );
    final user = PrivateUser(
      id: 'u1',
      serverId: 'srv-emby',
      name: 'Alice',
      accessToken: 'tok-1',
      lastUsed: DateTime(2026),
    );
    final authStore = _FakeAuthStore(server, user);
    final serverRepo = _FakeServerRepo(server);
    final usersApi = _FakeUsersApi();
    final clientFactory = _FakeClientFactory(usersApi);
    final probed = <String>[];

    final repo = SessionRepository(
      authStore,
      _FakeAuthPrefs(),
      _FakeCredentialStore(),
      clientFactory,
      _FakeSocketHandler(),
      serverRepo,
      _FakeUserRepository(),
      _FakePluginSync(),
      embyAddressProbe: (url, _) async {
        probed.add(url);
        return true;
      },
    );

    await repo.restoreSession();
    expect(probed, isEmpty);
    expect(clientFactory.requestedBaseUrls, ['http://192.168.1.50:8096']);
    expect(usersApi.calls, 1);
  });

  test('restoreSession bounds stalled token validation instead of waiting 3 minutes', () async {
    final server = Server(
      id: 'srv-emby',
      name: 'NAS',
      address: 'http://192.168.1.50:8096',
      version: '4.10.2',
      serverType: ServerType.emby,
      dateAdded: DateTime(2026),
    );
    final user = PrivateUser(
      id: 'u1',
      serverId: 'srv-emby',
      name: 'Alice',
      accessToken: 'tok-1',
      lastUsed: DateTime(2026),
    );
    final usersApi = _HangingUsersApi();
    final clientFactory = _FakeClientFactory(usersApi);

    final repo = SessionRepository(
      _FakeAuthStore(server, user),
      _FakeAuthPrefs(),
      _FakeCredentialStore(),
      clientFactory,
      _FakeSocketHandler(),
      _FakeServerRepo(server),
      _FakeUserRepository(),
      _FakePluginSync(),
      embyAddressProbe: (_, _) async => true,
      tokenValidationTimeout: const Duration(milliseconds: 50),
    );

    final sw = Stopwatch()..start();
    await repo.restoreSession();
    sw.stop();
    expect(usersApi.calls, 1);
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
