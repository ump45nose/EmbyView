import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/auth/store/credential_store.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/offline/offline_catalog.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/services/download_notification_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/pending_rating_store.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/socket_handler.dart';
import 'package:moonfin/data/services/storage_path_service.dart';
import 'package:moonfin/di/modules/server_module.dart';
import 'package:moonfin/playback/offline_stream_resolver.dart';
import 'package:moonfin/playback/server_transcode_capabilities.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:playback_core/playback_core.dart';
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

  @override
  AuthApi get authApi => _FakeAuthApi();

  @override
  ImageApi get imageApi => _FakeImageApi();
}

class _FakeAuthApi extends Fake implements AuthApi {
  @override
  Future<void> logout() async {}
}

class _FakeImageApi extends Fake implements ImageApi {}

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

  @override
  String serverIdOf(MediaServerClient client) => 'srv-emby';

  int removedClients = 0;

  @override
  void removeClient(String serverId) {
    removedClients++;
  }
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

  int removedUsers = 0;

  @override
  Future<void> removeUser(String serverId, String userId) async {
    removedUsers++;
  }
}

class _FakeServerRepo extends Fake implements ServerRepository {
  _FakeServerRepo(this.server);

  Server server;
  final List<Server> updatedServers = [];

  @override
  Server? getServer(String serverId) => serverId == server.id ? server : null;

  int withCheckedTypeCalls = 0;

  @override
  Future<Server> withCheckedType(Server s) async {
    withCheckedTypeCalls++;
    return s;
  }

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

  @override
  Future<void> clearAutoLogin() async {}
}

class _FakeCredentialStore extends Fake implements CredentialStore {
  int deletedTokens = 0;

  @override
  Future<String?> getToken(String serverId) async => 'tok-1';

  @override
  Future<void> deleteToken(String serverId) async {
    deletedTokens++;
  }
}

class _FakeSocketHandler extends Fake implements SocketHandler {
  @override
  Stream<ServerWebSocketMessage> get events => const Stream.empty();

  @override
  Stream<void> get connections => const Stream.empty();

  @override
  void connectTo(MediaServerClient client) {}

  @override
  void disconnect() {}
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

class _DeferredUsersApi extends _FakeUsersApi {
  final Completer<ServerUser> completer = Completer<ServerUser>();

  @override
  Future<ServerUser> getCurrentUser() {
    calls++;
    return completer.future;
  }
}

class _FakeOfflineCatalog extends Fake implements OfflineCatalog {}

class _FakeStoragePathService extends Fake implements StoragePathService {}

class _FakePendingRatingStore extends Fake implements PendingRatingStore {}

class _FakeOfflineRepository extends Fake implements OfflineRepository {
  @override
  Future<List<DownloadedItem>> getItems({
    String? type,
    bool onlyCompleted = false,
  }) async => const [];

  @override
  Stream<List<DownloadedItem>> watchItems({
    String? type,
    bool onlyCompleted = false,
  }) => const Stream.empty();

  @override
  Stream<List<AutoDownloadSubscription>> watchSubscriptions({
    required String serverId,
    required String userId,
  }) => const Stream.empty();
}

class _FakeServerTranscodeCapabilities extends Fake
    implements ServerTranscodeCapabilities {
  @override
  Future<void> refresh(MediaServerClient client) async {}
}

class _FakePlaybackManager extends Fake implements PlaybackManager {
  @override
  void setResolver(MediaStreamResolver resolver) {}

  @override
  void setPlayerService(PlayerService service) {}

  @override
  Future<void> stop({bool userInitiated = true}) async {}
}

class _FakeDownloadNotificationService extends Fake
    implements DownloadNotificationService {}

class _FakeOfflineStreamResolver extends Fake
    implements OfflineStreamResolver {}

class _FakeGoRouter extends Fake implements GoRouter {
  final List<String> navigated = [];

  @override
  void go(String location, {Object? extra}) {
    navigated.add(location);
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

  test('restoreSession(backgroundValidateToken: true) restores immediately and tears down on background 401', () async {
    final prefStore = PreferenceStore();
    await prefStore.init();
    final userPrefs = UserPreferences(prefStore);
    addTearDown(userPrefs.dispose);
    GetIt.instance.registerSingleton<UserPreferences>(userPrefs);
    GetIt.instance.registerSingleton<OfflineCatalog>(_FakeOfflineCatalog());
    GetIt.instance.registerSingleton<StoragePathService>(_FakeStoragePathService());
    GetIt.instance.registerSingleton<PendingRatingStore>(_FakePendingRatingStore());
    GetIt.instance.registerSingleton<OfflineRepository>(_FakeOfflineRepository());
    GetIt.instance.registerSingleton<DownloadNotificationService>(
      _FakeDownloadNotificationService(),
    );
    GetIt.instance.registerSingleton<OfflineStreamResolver>(
      _FakeOfflineStreamResolver(),
    );
    GetIt.instance.registerSingleton<ServerTranscodeCapabilities>(
      _FakeServerTranscodeCapabilities(),
    );
    GetIt.instance.registerSingleton<PlaybackManager>(_FakePlaybackManager());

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
    final credentialStore = _FakeCredentialStore();
    final usersApi = _DeferredUsersApi();
    final clientFactory = _FakeClientFactory(usersApi);
    GetIt.instance.registerSingleton<MediaServerClientFactory>(clientFactory);
    addTearDown(clearAutoDownloadForSignOut);
    final router = _FakeGoRouter();

    final repo = SessionRepository(
      authStore,
      _FakeAuthPrefs(),
      credentialStore,
      clientFactory,
      _FakeSocketHandler(),
      serverRepo,
      _FakeUserRepository(),
      _FakePluginSync(),
      router: router,
      embyAddressProbe: (_, _) async => true,
    );

    // Completes immediately without waiting for getCurrentUser() or withCheckedType().
    final restored = await repo.restoreSession(backgroundValidateToken: true);
    expect(restored, isTrue);
    expect(repo.state, SessionState.ready);
    expect(repo.activeServerId, 'srv-emby');
    expect(repo.activeUserId, 'u1');
    expect(serverRepo.withCheckedTypeCalls, 0);

    // Background token validation has been fired asynchronously.
    await Future<void>.delayed(Duration.zero);
    expect(usersApi.calls, 1);

    // When background validation rejects with 401, the invalid session is torn down.
    usersApi.completer.completeError(
      DioException(
        requestOptions: RequestOptions(path: '/Users/Me'),
        response: Response(
          requestOptions: RequestOptions(path: '/Users/Me'),
          statusCode: 401,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(repo.activeUserId, isNull);
    expect(repo.activeServerId, isNull);
    expect(credentialStore.deletedTokens, 1);
    expect(authStore.removedUsers, 1);
    expect(clientFactory.removedClients, 1);
    expect(router.navigated, isNotEmpty);
    expect(router.navigated.last, contains('serverId=srv-emby'));
  });
}
