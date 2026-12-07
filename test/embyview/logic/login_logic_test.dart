import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/logic/login/login_logic.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';

const server = EvConnectedServer(
  id: 's',
  name: 'Test',
  address: 'http://test.invalid',
);
const user = EvLoginUser(id: 'u', name: 'User');
const guest = EvLoginUser(id: 'g', name: 'Guest', hasPassword: false);
const challenge = EvCertChallenge(
  address: 'https://test.invalid',
  host: 'test.invalid',
  fingerprint: 'FAKE',
);

class Backend extends EvDemoLoginBackend {
  Backend() : super(defaultServer: server, users: [user, guest]);
  EvConnectedServer? saved = server;
  List<EvLoginUser> available = [user, guest];
  Object? error;
  EvServerConnectResult? result;
  final scans = <StreamController<List<EvDiscoveredServer>>>[];
  Completer<EvServerConnectResult>? pending;
  String? address;
  @override
  Stream<List<EvDiscoveredServer>> discoverServers() {
    final scan = StreamController<List<EvDiscoveredServer>>();
    scans.add(scan);
    return scan.stream;
  }

  @override
  Future<EvConnectedServer?> loadSavedServer({String? serverId}) async {
    if (error != null) throw error!;
    return saved;
  }

  @override
  Future<List<EvLoginUser>> loadUsers(EvConnectedServer server) async =>
      available;
  @override
  Future<EvServerConnectResult> connectServer(String rawAddress) async {
    address = rawAddress;
    if (error != null) throw error!;
    return pending != null
        ? await pending!.future
        : result ?? EvServerConnectSuccess(server: server, users: available);
  }

  @override
  Future<EvServerConnectResult> trustCertificateAndConnect(
    EvCertChallenge value,
  ) async {
    expect(value, challenge);
    if (error != null) throw error!;
    return EvServerConnectSuccess(server: server, users: available);
  }

  @override
  Future<void> signInWithUser({
    required EvConnectedServer server,
    required EvLoginUser user,
    String? password,
    bool rememberPassword = true,
  }) async {
    if (error != null) throw error!;
    await super.signInWithUser(
      server: server,
      user: user,
      password: password,
      rememberPassword: rememberPassword,
    );
  }

  @override
  Future<void> signInManually({
    required EvConnectedServer server,
    required String username,
    required String password,
    bool rememberPassword = true,
  }) async {
    if (error != null) throw error!;
    await super.signInManually(
      server: server,
      username: username,
      password: password,
      rememberPassword: rememberPassword,
    );
  }
}

void main() {
  late Backend backend;
  late LoginLogic logic;
  var signedIn = 0;
  setUp(() {
    backend = Backend();
    signedIn = 0;
    logic = LoginLogic(backend: backend, onSignedIn: () => signedIn++);
  });
  tearDown(() async {
    logic.dispose();
    for (final scan in backend.scans) {
      await scan.close();
    }
  });

  test(
    'C4.3.1 discovery refresh ignores previous stream; immutable snapshots',
    () async {
      await logic.initialize();
      final first = backend.scans.single;
      const discovered = EvDiscoveredServer(
        id: 's',
        name: 'Test',
        address: 'http://test.invalid',
      );
      final old = logic.state;
      await logic.discover();
      first.add([discovered]);
      await Future<void>.delayed(Duration.zero);
      expect(logic.state.discovered, isEmpty);
      final items = [discovered];
      backend.scans.last.add(items);
      await Future<void>.delayed(Duration.zero);
      items.clear();
      expect(logic.state.discovered, [discovered]);
      expect(old.discovered, isEmpty);
      expect(() => logic.state.discovered.clear(), throwsUnsupportedError);
      await backend.scans.last.close();
      expect(logic.state.discovering, false);
    },
  );

  test(
    'C4.3.1 connect, cancel/trust certificate, password and switch server',
    () async {
      backend.result = const EvServerConnectUntrustedCert(challenge);
      await logic.connect(' https://test.invalid ');
      expect(backend.address, challenge.address);
      expect(logic.state.step, EvLoginStep.cert);
      logic.cancelCertificate();
      expect(logic.state.step, EvLoginStep.server);
      await logic.connect(challenge.address);
      await logic.trustCertificate();
      expect(logic.state.step, EvLoginStep.users);
      expect(
        logic.state.displayServerName(
          preferences: const LocalPreferences(serverAliases: {'s': 'Alias'}),
        ),
        'Alias',
      );
      await logic.activateUser(user);
      expect(logic.state.step, EvLoginStep.pass);
      expect(logic.state.selectedUser, user);
      expect(logic.handleBack(), true);
      expect(logic.state.step, EvLoginStep.users);
      await logic.activateUser(user);
      logic.setRememberPassword(false);
      await logic.submitPassword(password: 'fake');
      expect(backend.lastSignedInPassword, 'fake');
      expect(backend.lastRememberPassword, false);
      expect(signedIn, 1);
      logic.switchServer();
      expect(logic.state.step, EvLoginStep.server);
      expect(logic.state.selectedUser, isNull);
      expect(logic.handleBack(), false);
    },
  );

  test(
    'C4.3.1/3 empty list enters manual mode; validation and retry',
    () async {
      backend.available = [];
      await logic.connect(server.address);
      expect(logic.state.manualUserMode, true);
      await logic.submitPassword(password: '');
      expect(logic.state.authError, '请先输入用户名。');
      backend.error = StateError('fake');
      await logic.submitPassword(username: ' manual ', password: '');
      expect(logic.state.authError, '登录失败，请检查用户名和密码。');
      backend.error = null;
      await logic.submitPassword(username: ' manual ', password: '');
      expect(backend.lastSignedInUser, 'manual');
      expect(signedIn, 1);
    },
  );

  test(
    'C4.3.3 connection failure retry and passwordless failure returns to pass',
    () async {
      backend.error = const EmbyViewFailure('离线');
      await logic.connect(server.address);
      expect(logic.state.step, EvLoginStep.fail);
      expect(logic.state.failure?.reason, '离线');
      backend.error = null;
      await logic.retryConnection();
      expect(logic.state.step, EvLoginStep.users);
      backend.error = StateError('fake');
      await logic.activateUser(guest);
      expect(logic.state.selectedUser, guest);
      expect(logic.state.step, EvLoginStep.pass);
      expect(logic.state.authError, '登录失败，请检查密码后重试。');
      backend.error = null;
      await logic.submitPassword(password: '');
      expect(signedIn, 1);
    },
  );

  test(
    'C4.3.4 saved server bootstrap, missing server recovery and address edit',
    () async {
      final saved = LoginLogic(
        backend: backend,
        initialStep: EvLoginStep.users,
      );
      await saved.initialize();
      expect(saved.state.users, [user, guest]);
      saved.dispose();
      backend.saved = null;
      final missing = LoginLogic(
        backend: backend,
        initialStep: EvLoginStep.users,
      );
      await missing.initialize();
      expect(missing.state.step, EvLoginStep.server);
      missing.dispose();
      backend.result = const EvServerConnectFailure(
        EvConnectFailure(address: 'test.invalid', reason: '离线'),
      );
      await logic.connect('test.invalid');
      logic.editAddress();
      expect(logic.state.step, EvLoginStep.server);
      expect(logic.state.address, 'test.invalid');
    },
  );

  test(
    'C4.3.1 other user and passwordless login from populated picker',
    () async {
      await logic.connect(server.address);
      logic.activateOtherUser();
      expect(logic.state.manualUserMode, true);
      expect(logic.state.step, EvLoginStep.pass);
      expect(logic.state.selectedUser, isNull);
      logic.handleBack();
      await logic.activateUser(guest);
      expect(backend.lastSignedInUser, 'Guest');
      expect(backend.lastSignedInPassword, isNull);
      expect(signedIn, 1);
    },
  );

  test(
    'C4.3.3 trust failure uses Mac copy and returns to failure step',
    () async {
      backend.result = const EvServerConnectUntrustedCert(challenge);
      await logic.connect(challenge.address);
      backend.error = StateError('fake');
      await logic.trustCertificate();
      expect(logic.state.step, EvLoginStep.fail);
      expect(logic.state.cert, isNull);
      expect(
        logic.state.failure?.reason,
        '信任证书后仍无法连接服务器。请检查地址和端口（Emby 默认 8096，HTTPS 是 8920）。',
      );
      logic.handleBack();
      expect(logic.state.step, EvLoginStep.server);
    },
  );

  test('late operation does not publish after dispose', () async {
    final other = LoginLogic(backend: backend);
    backend.pending = Completer();
    final operation = other.connect(server.address);
    var notified = 0;
    other.addListener(() => notified++);
    other.dispose();
    backend.pending!.complete(
      const EvServerConnectSuccess(server: server, users: [user]),
    );
    await operation;
    expect(notified, 0);
    expect(other.state.step, EvLoginStep.server);
  });

  test('retryConnection uses edited address when provided', () async {
    backend.result = const EvServerConnectFailure(
      EvConnectFailure(address: 'old.invalid:8096', reason: 'timeout'),
    );
    await logic.connect('http://old.invalid:8096');
    expect(logic.state.step, EvLoginStep.fail);

    backend.result = const EvServerConnectSuccess(server: server, users: [user]);
    await logic.retryConnection(address: '  http://new.invalid:8096  ');
    expect(backend.address, 'http://new.invalid:8096');
    expect(logic.state.step, EvLoginStep.users);
  });
}
