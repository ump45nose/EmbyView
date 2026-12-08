import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/models/login_state.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/repositories/auth_repository.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/server_user_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/services/server_discovery_service.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/login/ev_moonfin_login_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';

class _Servers extends Mock implements ServerRepository {}

class _ServerUsers extends Mock implements ServerUserRepository {}

class _Auth extends Mock implements AuthRepository {}

class _Sessions extends Mock implements SessionRepository {}

class _Clients extends Mock implements MediaServerClientFactory {}

class _AuthPrefs extends Mock implements AuthenticationPreferences {}

class _UserPrefs extends Mock implements UserPreferences {}

class _Discovery extends Mock implements ServerDiscoveryService {}

class _Client extends Fake implements MediaServerClient {}

/// The login page has no remember-password switch on any client: a
/// successful login always keeps the user's token, so the user grid can
/// switch back without a password. Forgetting is 退出登录 / 移出本机.
void main() {
  final server = Server(
    id: 'srv',
    name: 'Home',
    address: 'http://emby.invalid:8096',
    version: '4.10.2',
    serverType: ServerType.emby,
    dateAdded: DateTime(2026),
  );
  const connected = EvConnectedServer(
    id: 'srv',
    name: 'Home',
    address: 'http://emby.invalid:8096',
  );

  late _Servers servers;
  late _ServerUsers serverUsers;
  late _Auth auth;
  late _Sessions sessions;
  late _Clients clients;
  late MoonfinEvLoginBackend backend;

  setUpAll(() {
    registerFallbackValue(ServerType.emby);
    registerFallbackValue(_Client());
  });

  setUp(() {
    servers = _Servers();
    serverUsers = _ServerUsers();
    auth = _Auth();
    sessions = _Sessions();
    clients = _Clients();
    when(() => servers.getServer('srv')).thenReturn(server);
    when(
      () => clients.getClient(
        serverId: any(named: 'serverId'),
        serverType: any(named: 'serverType'),
        baseUrl: any(named: 'baseUrl'),
      ),
    ).thenReturn(_Client());
    when(
      () => auth.authenticate(
        client: any(named: 'client'),
        serverId: any(named: 'serverId'),
        username: any(named: 'username'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => const Authenticated(userId: 'u1', serverId: 'srv'));
    when(
      () => sessions.switchCurrentSession(
        serverId: any(named: 'serverId'),
        userId: any(named: 'userId'),
        username: any(named: 'username'),
        password: any(named: 'password'),
        validateToken: any(named: 'validateToken'),
      ),
    ).thenAnswer((_) async => true);
    backend = MoonfinEvLoginBackend(
      servers: servers,
      serverUsers: serverUsers,
      auth: auth,
      sessions: sessions,
      clients: clients,
      authPrefs: _AuthPrefs(),
      userPrefs: _UserPrefs(),
      discovery: _Discovery(),
    );
  });

  test('manual sign-in activates the session and keeps its token', () async {
    await backend.signInManually(
      server: connected,
      username: 'alice',
      password: 'pw',
    );

    verify(
      () => sessions.switchCurrentSession(
        serverId: 'srv',
        userId: 'u1',
        username: 'alice',
        password: 'pw',
        validateToken: false,
      ),
    ).called(1);
    // Nothing after the switch: no per-server token is deleted, and no
    // stored-user lookup decides whether to forget the login.
    verifyNoMoreInteractions(sessions);
    verifyZeroInteractions(serverUsers);
  });

  test('a passwordless listed user signs in with an empty password', () async {
    await backend.signInWithUser(
      server: connected,
      user: const EvLoginUser(id: 'u1', name: '访客', hasPassword: false),
    );

    verify(
      () => auth.authenticate(
        client: any(named: 'client'),
        serverId: 'srv',
        username: '访客',
        password: '',
      ),
    ).called(1);
    verify(
      () => sessions.switchCurrentSession(
        serverId: 'srv',
        userId: 'u1',
        username: '访客',
        password: '',
        validateToken: false,
      ),
    ).called(1);
    verifyZeroInteractions(serverUsers);
  });
}
