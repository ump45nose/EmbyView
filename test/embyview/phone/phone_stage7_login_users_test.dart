import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/logic/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/phone/login/phone_login_mapping.dart';
import 'package:moonfin/embyview/ui/phone/login/phone_login_page.dart';
import 'package:moonfin/embyview/ui/phone/login/phone_login_view.dart';
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_more_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_preview.dart';
import 'package:moonfin/embyview/ui/phone/users/phone_users_mapping.dart';
import 'package:moonfin/embyview/ui/phone/users/phone_users_page.dart';
import 'package:moonfin/embyview/ui/phone/users/phone_users_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

class _FakePreferences extends Fake implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences? initial])
    : _current = initial ?? LocalPreferences();

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences next) async {
    _current = next;
    _changes.add(next);
  }

  void dispose() => unawaited(_changes.close());
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  _FakeAccounts(this._snapshot);

  AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast();
  final List<String> events = [];
  String? failSwitchForId;
  bool requirePasswordForSwitch = false;

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;

  void _emit(AccountSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  Future<void> restore() async {}

  @override
  Future<void> signIn(Uri server, String username, String password) async {
    events.add('signIn:$username');
  }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    events.add('switchTo:$profileId:${password != null}');
    if (failSwitchForId == profileId && password == null) {
      if (requirePasswordForSwitch) {
        throw const EmbyViewFailure('需要输入密码', code: 'password_required');
      }
      throw const EmbyViewFailure('网络错误');
    }
    if (password == 'wrong') {
      throw const EmbyViewFailure('密码不对', code: 'unauthorized');
    }
    final target = _snapshot.profiles.firstWhere((p) => p.id == profileId);
    _emit(
      AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: target,
        profiles: _snapshot.profiles,
        serverName: _snapshot.serverName,
        serverAddress: _snapshot.serverAddress,
        sessionId: 'sess_${target.id}',
      ),
    );
  }

  @override
  Future<void> signOut() async {
    events.add('signOut');
    _emit(
      AccountSnapshot(
        phase: AccountPhase.signedOut,
        current: null,
        profiles: _snapshot.profiles,
        serverName: _snapshot.serverName,
        serverAddress: _snapshot.serverAddress,
      ),
    );
  }

  @override
  Future<void> removeLocalAccount(String profileId) async {
    events.add('remove:$profileId');
    final nextProfiles = _snapshot.profiles
        .where((p) => p.id != profileId)
        .toList();
    final removedCurrent = _snapshot.current?.id == profileId;
    _emit(
      AccountSnapshot(
        phase: removedCurrent ? AccountPhase.signedOut : _snapshot.phase,
        current: removedCurrent ? null : _snapshot.current,
        profiles: nextProfiles,
        serverName: _snapshot.serverName,
        serverAddress: _snapshot.serverAddress,
        sessionId: removedCurrent ? null : _snapshot.sessionId,
      ),
    );
  }

  void dispose() {
    unawaited(_changes.close());
    unawaited(_notices.close());
  }
}

class _ScriptedLoginBackend implements EvLoginBackend {
  _ScriptedLoginBackend({
    this.connectHandler,
    this.trustHandler,
    this.signInUserHandler,
    this.signInManualHandler,
    this.savedServer = EvLoginDemoData.server,
    this.discoveredServers = const [],
  });

  final EvConnectedServer? savedServer;
  final List<EvDiscoveredServer> discoveredServers;

  final Future<EvServerConnectResult> Function(String address)? connectHandler;
  final Future<EvServerConnectResult> Function(EvCertChallenge cert)?
  trustHandler;
  final Future<void> Function(
    EvConnectedServer server,
    EvLoginUser user,
    String? password,
  )?
  signInUserHandler;
  final Future<void> Function(
    EvConnectedServer server,
    String username,
    String password,
  )?
  signInManualHandler;

  final List<String> connectedAddresses = [];
  String? lastSignedInUsername;

  @override
  Future<void> saveServerAddresses(
    EvConnectedServer server,
    List<String> addresses, {
    EmbyViewPreferences? preferences,
  }) async {}

  @override
  Stream<List<EvDiscoveredServer>> discoverServers() =>
      Stream<List<EvDiscoveredServer>>.value(discoveredServers);

  @override
  Future<EvConnectedServer?> loadSavedServer({
    String? serverId,
    bool preferActive = false,
  }) async => savedServer;

  @override
  Future<List<EvLoginUser>> loadUsers(EvConnectedServer server) async =>
      EvLoginDemoData.users;

  @override
  Future<EvServerConnectResult> connectServer(String rawAddress) async {
    connectedAddresses.add(rawAddress);
    if (connectHandler != null) return connectHandler!(rawAddress);
    return const EvServerConnectSuccess(
      server: EvLoginDemoData.server,
      users: EvLoginDemoData.users,
    );
  }

  @override
  Future<EvServerConnectResult> trustCertificateAndConnect(
    EvCertChallenge challenge,
  ) async {
    if (trustHandler != null) return trustHandler!(challenge);
    return const EvServerConnectSuccess(
      server: EvLoginDemoData.server,
      users: EvLoginDemoData.users,
    );
  }

  @override
  Future<void> signInWithUser({
    required EvConnectedServer server,
    required EvLoginUser user,
    String? password,
  }) async {
    lastSignedInUsername = user.name;
    if (signInUserHandler != null) {
      await signInUserHandler!(server, user, password);
    }
  }

  @override
  Future<void> signInManually({
    required EvConnectedServer server,
    required String username,
    required String password,
  }) async {
    lastSignedInUsername = username;
    if (signInManualHandler != null) {
      await signInManualHandler!(server, username, password);
    }
  }
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _wrapPhone(Widget child) => WidgetsApp(
  color: const Color(0xFF000000),
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (ctx, _, _) => builder(ctx),
  ),
  builder: (_, _) => EvThemeScope(themeMode: ThemeMode.cinema, child: child),
);

void main() {
  testWidgets('standalone login locks portrait and transfers the lock to PhoneHost', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final orientations = <List<dynamic>>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        orientations.add(List<dynamic>.from(call.arguments as List));
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final prefs = _FakePreferences();
    final accounts = _FakeAccounts(const AccountSnapshot(phase: AccountPhase.signedOut));
    final services = EmbyViewServices(preferences: prefs, accounts: accounts);
    addTearDown(() {
      prefs.dispose();
      accounts.dispose();
    });

    await tester.pumpWidget(_wrapPhone(EmbyViewPhoneLoginHost(
      services: services,
      initialStep: EvLoginStep.server,
      backend: _ScriptedLoginBackend(),
    )));
    await tester.pumpAndSettle();
    expect(orientations.last, ['DeviceOrientation.portraitUp']);

    await tester.pumpWidget(_wrapPhone(EvPhoneHost(services: services)));
    await tester.pumpAndSettle();
    expect(orientations.last, ['DeviceOrientation.portraitUp']);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(orientations.last, isEmpty);
  });

  group('W7.2 映射函数', () {
    test('phoneConnectError uses typed data, not wording', () {
      expect(
        phoneConnectError(
          const EvConnectFailure(
            address: 'a',
            reason: 'arbitrary',
            kind: EvConnectFailureKind.timeout,
            timeoutSeconds: 8,
          ),
        ),
        '超时 · 8 秒',
      );
      expect(
        phoneConnectError(
          const EvConnectFailure(
            address: 'a',
            reason: 'arbitrary',
            kind: EvConnectFailureKind.refused,
          ),
        ),
        '拒绝连接',
      );
      expect(
        phoneConnectError(
          const EvConnectFailure(
            address: 'a',
            reason: 'arbitrary',
            kind: EvConnectFailureKind.hostNotFound,
          ),
        ),
        '找不到主机',
      );
      expect(
        phoneConnectError(
          const EvConnectFailure(
            address: 'a',
            reason: 'arbitrary',
            kind: EvConnectFailureKind.http,
            statusCode: 503,
          ),
        ),
        'HTTP 503',
      );
    });

    test('mapPhoneLoginState 映射多地址失败与证书挑战', () {
      final failState = mapPhoneLoginState(
        step: EvLoginStep.fail,
        addressDrafts: const [
          PhoneLoginAddressDraft(id: '1', url: 'https://a.example.com'),
          PhoneLoginAddressDraft(id: '2', url: 'http://nas.local:8096'),
        ],
        discovered: const [],
        discovering: false,
        server: null,
        users: const [],
        selectedUser: null,
        highlightedUserId: null,
        manualUserMode: false,
        cert: null,
        failure: const EvConnectFailure(
          address: 'nas.local:8096',
          reason: '服务器拒绝连接',
        ),
        addressAttempts: const [
          EvLoginAddressAttempt(
            'https://a.example.com',
            EvServerConnectFailure(
              EvConnectFailure(
                address: 'a',
                reason: 'raw',
                kind: EvConnectFailureKind.timeout,
                timeoutSeconds: 8,
              ),
            ),
          ),
          EvLoginAddressAttempt(
            'http://nas.local:8096',
            EvServerConnectFailure(
              EvConnectFailure(
                address: 'b',
                reason: 'raw',
                kind: EvConnectFailureKind.refused,
              ),
            ),
          ),
        ],
        busy: false,
        authError: null,
      );
      expect(failState.stage, PhoneLoginStage.server);
      expect(failState.hasServerError, isTrue);
      expect(failState.serverErrorTitle, '连不上');
      expect(failState.serverErrorDetail, '两个地址都试过了');

      final certState = mapPhoneLoginState(
        step: EvLoginStep.cert,
        addressDrafts: const [
          PhoneLoginAddressDraft(id: '1', url: 'https://192.168.1.20:8920'),
        ],
        discovered: const [],
        discovering: false,
        server: null,
        users: const [],
        selectedUser: null,
        highlightedUserId: null,
        manualUserMode: false,
        cert: EvLoginDemoData.certChallenge,
        failure: null,
        busy: false,
        authError: null,
      );
      expect(certState.certChallenge, isNotNull);
      expect(certState.certChallenge!.host, '192.168.1.20');
    });

    test('mapPhoneUsersState 映射加载态与管理态', () {
      final loading = mapPhoneUsersState(
        snapshot: const AccountSnapshot(phase: AccountPhase.restoring),
        profiles: const [],
        manageMode: false,
        confirmRemoveProfileId: null,
        busyPhase: false,
        switchingProfileId: null,
        statusLabel: null,
        errorMessage: null,
        failedProfile: null,
        passwordProfile: null,
      );
      expect(loading.loading, isTrue);

      const p1 = AccountProfile(
        id: 'u1',
        displayName: 'sfw',
        hasPassword: false,
      );
      const p2 = AccountProfile(
        id: 'u2',
        displayName: 'family',
        hasPassword: true,
      );
      final ready = mapPhoneUsersState(
        snapshot: const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: p1,
          profiles: [p1, p2],
          serverName: '家里的 Emby',
        ),
        profiles: const [p1, p2],
        manageMode: true,
        confirmRemoveProfileId: 'u2',
        busyPhase: false,
        switchingProfileId: null,
        statusLabel: null,
        errorMessage: null,
        failedProfile: null,
        passwordProfile: null,
      );
      expect(ready.loading, isFalse);
      expect(ready.profiles.length, 2);
      expect(ready.profiles[0].isCurrent, isTrue);
      expect(ready.profiles[1].locked, isTrue);
      expect(ready.manageMode, isTrue);
      expect(ready.confirmRemoveProfileName, 'family');
      expect(ready.confirmRemoveIsCurrent, isFalse);
    });
  });

  group('W7.2 PhoneLoginView 交互', () {
    testWidgets('有序地址列表：增删备用地址、按顺序尝试、全失败显示汇总错误', (tester) async {
      _setPhoneViewport(tester);
      final backend = _ScriptedLoginBackend(
        connectHandler: (addr) async {
          if (addr.contains('first')) {
            return const EvServerConnectFailure(
              EvConnectFailure(
                address: 'first.local',
                reason: 'raw',
                kind: EvConnectFailureKind.timeout,
                timeoutSeconds: 8,
              ),
            );
          }
          return const EvServerConnectFailure(
            EvConnectFailure(
              address: 'second.local',
              reason: 'raw',
              kind: EvConnectFailureKind.refused,
            ),
          );
        },
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneLoginView(
            backend: backend,
            initialAddresses: const ['https://first.local'],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add backup address
      await tester.tap(find.byKey(const Key('ev_phone_login_add_addr_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ev_phone_login_addr_input_1')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('ev_phone_login_addr_input_1')),
        'http://second.local:8096',
      );
      await tester.pump();

      // Connect -> tries both in order -> both fail
      await tester.tap(find.byKey(const Key('ev_phone_login_connect_btn')));
      await tester.pumpAndSettle();

      expect(backend.connectedAddresses, [
        'https://first.local',
        'http://second.local:8096',
      ]);
      expect(
        find.byKey(const Key('ev_phone_login_server_err_alert')),
        findsOneWidget,
      );
      expect(find.text('连不上'), findsOneWidget);
      expect(find.text('两个地址都试过了'), findsOneWidget);
      expect(find.text('拒绝连接'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      // Remove second address
      await tester.tap(find.byKey(const Key('ev_phone_login_addr_remove_1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ev_phone_login_addr_input_1')),
        findsNothing,
      );
    });

    for (final blank in ['', '   ']) {
      testWidgets('地址留空（"${blank.isEmpty ? '空' : '纯空格'}"）只提示请填写服务器地址，不请求服务器', (tester) async {
        _setPhoneViewport(tester);
        final backend = _ScriptedLoginBackend(
          connectHandler: (addr) async => throw StateError('不应请求服务器: $addr'),
        );
        await tester.pumpWidget(
          _wrapPhone(PhoneLoginView(backend: backend, initialAddresses: const [''])),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('ev_phone_login_addr_input_0')),
          blank,
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('ev_phone_login_connect_btn')));
        await tester.pumpAndSettle();

        expect(backend.connectedAddresses, isEmpty);
        expect(find.text('请填写服务器地址'), findsOneWidget);
        expect(find.byKey(const Key('ev_phone_login_server_err_alert')), findsNothing);
        expect(find.text('连不上'), findsNothing);
        expect(find.text('请确认服务器地址和网络状态'), findsNothing);

        // 再输入内容后错误消失。
        await tester.enterText(
          find.byKey(const Key('ev_phone_login_addr_input_0')),
          'http://nas.local:8096',
        );
        await tester.pump();
        expect(find.text('请填写服务器地址'), findsNothing);
      });
    }

    testWidgets('重新进入登录页读回目标地址，选发现服务器整组替换', (tester) async {
      _setPhoneViewport(tester);
      const primary = 'http://primary.local:8096';
      const backup = 'https://backup.example.com';
      const discovered = EvDiscoveredServer(
        id: 'other',
        name: 'Other',
        address: 'http://other.local:8096',
      );
      final prefs = _FakePreferences(
        const LocalPreferences(
          serverAddresses: {
            'home': [
              ServerAddressEntry(id: 'primary', url: primary),
              ServerAddressEntry(id: 'backup', url: backup),
            ],
          },
        ),
      );
      addTearDown(prefs.dispose);
      final backend = _ScriptedLoginBackend(
        discoveredServers: [discovered],
        connectHandler: (address) async => EvServerConnectFailure(
          EvConnectFailure(
            address: address,
            reason: 'offline',
            kind: EvConnectFailureKind.refused,
          ),
        ),
      );
      for (var i = 0; i < 2; i++) {
        await tester.pumpWidget(
          _wrapPhone(
            PhoneLoginView(
              key: ValueKey(i),
              backend: backend,
              preferences: prefs,
              initialServerId: 'home',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(primary), findsOneWidget);
        expect(find.text(backup), findsOneWidget);
      }
      await tester.tap(
        find.byKey(const Key('ev_phone_login_discovered_other')),
      );
      await tester.pumpAndSettle();
      expect(backend.connectedAddresses, [discovered.address]);
      expect(find.text(primary), findsNothing);
      expect(find.text(backup), findsNothing);
      expect(
        find.byKey(const Key('ev_phone_login_addr_input_1')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('ev_phone_login_addr_input_0')),
        findsOneWidget,
      );
    });

    testWidgets('谁在看换服务器入口自动回填当前服务器完整列表', (tester) async {
      _setPhoneViewport(tester);
      const primary = 'http://primary.local:8096';
      const backup = 'https://backup.example.com';
      const profile = AccountProfile(
        id: 'u1',
        displayName: 'sfw',
        serverId: 'home',
      );
      final prefs = _FakePreferences(
        const LocalPreferences(
          serverAddresses: {
            'home': [
              ServerAddressEntry(id: 'primary', url: primary),
              ServerAddressEntry(id: 'backup', url: backup),
            ],
          },
        ),
      );
      final accounts = _FakeAccounts(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: profile,
          profiles: [profile],
          sessionId: 'sess_u1',
          serverName: 'Home',
        ),
      );
      addTearDown(prefs.dispose);
      addTearDown(accounts.dispose);
      final backend = _ScriptedLoginBackend();
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(
            services: EmbyViewServices(
              preferences: prefs,
              accounts: accounts,
              sessionId: 'sess_u1',
            ),
            initialRoute: '/embyview/users',
            loginBackendBuilder: () => backend,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('ev_phone_users_switch_server_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text(primary), findsOneWidget);
      expect(find.text(backup), findsOneWidget);
    });

    testWidgets('证书挑战：信任后进入用户页，取消返回地址页', (tester) async {
      _setPhoneViewport(tester);
      final backend = _ScriptedLoginBackend(
        connectHandler: (_) async =>
            const EvServerConnectUntrustedCert(EvLoginDemoData.certChallenge),
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneLoginView(
            backend: backend,
            initialAddresses: const ['https://192.168.1.20:8920'],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_login_connect_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_login_cert_box')), findsOneWidget);
      expect(find.text('信任'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);

      // Cancel
      await tester.tap(find.byKey(const Key('ev_phone_login_cert_cancel_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_login_cert_box')), findsNothing);

      // Connect again & trust
      await tester.tap(find.byKey(const Key('ev_phone_login_connect_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_login_cert_trust_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('ev_phone_login_user_stage')),
        findsOneWidget,
      );
      expect(find.text('家里的 Emby'), findsOneWidget);
    });

    testWidgets('用户页：密码错误提示、不显示记住密码、手动登录', (tester) async {
      _setPhoneViewport(tester);
      var signedIn = false;
      final backend = _ScriptedLoginBackend(
        signInUserHandler: (_, _, pw) async {
          if (pw != 'ok') {
            throw const EvAuthFailure(
              'raw auth failure',
              kind: EvAuthFailureKind.invalidCredentials,
              statusCode: 401,
            );
          }
        },
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneLoginView(
            backend: backend,
            initialStep: EvLoginStep.users,
            initialServer: EvLoginDemoData.server,
            initialUsers: EvLoginDemoData.users,
            onSignedIn: () => signedIn = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Wrong password
      await tester.enterText(
        find.byKey(const Key('ev_phone_login_password_input')),
        'bad',
      );
      await tester.tap(find.byKey(const Key('ev_phone_login_signin_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('ev_phone_login_auth_error')),
        findsOneWidget,
      );
      expect(find.text('密码不对'), findsOneWidget);
      expect(signedIn, isFalse);

      // Phone always retains the token; no misleading password switch.
      expect(
        find.byKey(const Key('ev_phone_login_remember_switch')),
        findsNothing,
      );
      expect(find.text('记住密码'), findsNothing);
      await tester.tap(find.byKey(const Key('ev_phone_login_other_user_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('ev_phone_login_username_input')),
        'alice',
      );
      await tester.enterText(
        find.byKey(const Key('ev_phone_login_password_input')),
        'secret',
      );
      await tester.tap(find.byKey(const Key('ev_phone_login_signin_btn')));
      await tester.pumpAndSettle();

      expect(signedIn, isTrue);
      expect(backend.lastSignedInUsername, 'alice');
    });
  });

  group('W7.2 PhoneUsersView 交互', () {
    testWidgets('切用户先结束播放、管理移出、退出登录、添加用户与换服务器', (tester) async {
      _setPhoneViewport(tester);
      const p1 = AccountProfile(
        id: 'u1',
        displayName: 'sfw',
        hasPassword: false,
      );
      const p2 = AccountProfile(
        id: 'u2',
        displayName: 'family',
        hasPassword: true,
      );
      final prefs = _FakePreferences();
      final accounts = _FakeAccounts(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: p1,
          profiles: [p1, p2],
          serverName: '家里的 Emby',
          sessionId: 'sess_u1',
        ),
      );
      addTearDown(() {
        prefs.dispose();
        accounts.dispose();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_u1',
      );

      final log = <String>[];
      await tester.pumpWidget(
        _wrapPhone(
          PhoneUsersView(
            services: services,
            onCloseActivePlayer: () => log.add('closePlayer'),
            onSelected: (p) => log.add('selected:${p.id}'),
            onSignedOut: () => log.add('signedOut'),
            onAddUser: () => log.add('addUser'),
            onSwitchServer: () => log.add('switchServer'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to p2 -> closes active player before switchTo
      await tester.tap(find.byKey(const Key('ev_phone_users_profile_u2')));
      await tester.pumpAndSettle();
      expect(log, ['closePlayer', 'selected:u2']);
      expect(accounts.events.first, 'switchTo:u2:false');

      // Add user & switch server callbacks
      await tester.tap(find.byKey(const Key('ev_phone_users_add_btn')));
      await tester.tap(
        find.byKey(const Key('ev_phone_users_switch_server_btn')),
      );
      await tester.pump();
      expect(log, containsAll(['addUser', 'switchServer']));

      // Manage mode -> request remove p1 -> confirm remove
      await tester.tap(find.byKey(const Key('ev_phone_users_manage_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_users_profile_u1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ev_phone_users_remove_sheet')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('ev_phone_users_remove_confirm_btn')),
      );
      await tester.pumpAndSettle();
      expect(accounts.events, contains('remove:u1'));

      // Exit manage mode & sign out
      await tester.tap(find.byKey(const Key('ev_phone_users_manage_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_users_sign_out_btn')));
      await tester.pumpAndSettle();
      expect(accounts.events, contains('signOut'));
      expect(log, contains('signedOut'));
    });

    testWidgets('需要密码切换时弹出密码输入抽屉', (tester) async {
      _setPhoneViewport(tester);
      const p1 = AccountProfile(
        id: 'u1',
        displayName: 'sfw',
        hasPassword: false,
      );
      const p2 = AccountProfile(
        id: 'u2',
        displayName: 'family',
        hasPassword: true,
      );
      final prefs = _FakePreferences();
      final accounts =
          _FakeAccounts(
              const AccountSnapshot(
                phase: AccountPhase.signedIn,
                current: p1,
                profiles: [p1, p2],
                serverName: '家里的 Emby',
                sessionId: 'sess_u1',
              ),
            )
            ..failSwitchForId = 'u2'
            ..requirePasswordForSwitch = true;
      addTearDown(() {
        prefs.dispose();
        accounts.dispose();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_u1',
      );

      AccountProfile? selected;
      await tester.pumpWidget(
        _wrapPhone(
          PhoneUsersView(services: services, onSelected: (p) => selected = p),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_users_profile_u2')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ev_phone_users_password_sheet')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('ev_phone_users_password_input')),
        'pass123',
      );
      await tester.tap(find.byKey(const Key('ev_phone_users_pw_submit_btn')));
      await tester.pumpAndSettle();

      expect(selected?.id, 'u2');
    });
  });

  group('W7.2 路由、预览与入口接线', () {
    test('embyViewPhoneRegistration 已挂载 phoneLogin', () {
      expect(embyViewPhoneRegistration.phoneLogin, isNotNull);
    });

    testWidgets('C7.4 六个预览路由全部登记且可无溢出渲染', (tester) async {
      _setPhoneViewport(tester);
      clearPhonePreviewRegistryForTesting();
      registerW13MorePreviews();
      const routes = [
        ('login', 'server'),
        ('login', 'server-err'),
        ('login', 'user'),
        ('login', 'user-err'),
        ('profiles', 'default'),
        ('profiles', 'loading'),
      ];
      for (final (page, state) in routes) {
        final entry = lookupPhonePreview(page, state);
        expect(entry, isNotNull, reason: 'missing $page/$state');
        await tester.pumpWidget(
          _wrapPhone(
            SizedBox(
              width: 390,
              height: 844,
              child: Builder(builder: entry!.builder),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'exception in $page/$state',
        );
      }
      clearPhonePreviewRegistryForTesting();
    });

    testWidgets('EvPhoneHost /embyview/users 路由与设置页账号卡跳转谁在看', (tester) async {
      _setPhoneViewport(tester);
      const p1 = AccountProfile(id: 'u1', displayName: 'sfw');
      final prefs = _FakePreferences();
      final accounts = _FakeAccounts(
        const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: p1,
          profiles: [p1],
          serverName: '家里的 Emby',
          sessionId: 'sess_u1',
        ),
      );
      addTearDown(() {
        prefs.dispose();
        accounts.dispose();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_u1',
      );

      // Direct /embyview/users route
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(services: services, initialRoute: '/embyview/users'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_users_page')), findsOneWidget);

      // Settings account card -> Users
      await tester.pumpWidget(
        _wrapPhone(
          EvPhoneHost(
            key: const ValueKey('settings_host'),
            services: services,
            initialRoute: '/embyview/settings',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_settings_switch_user')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_users_page')), findsOneWidget);
    });
  });
}
