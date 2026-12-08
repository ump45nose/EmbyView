import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/kit.dart';
import 'package:moonfin/embyview/ui/tv/login/login.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_shell_host.dart';
import 'package:moonfin/embyview/ui/tv/users/users.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child, {ThemeMode? themeMode}) {
  Widget body = child;
  if (themeMode != null) {
    body = EvThemeScope(themeMode: themeMode, child: child);
  }
  return MediaQuery(
    data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay(initialEntries: [OverlayEntry(builder: (_) => body)]),
    ),
  );
}

class _SwitchableTvAccounts extends FakeTvAccounts {
  _SwitchableTvAccounts({AccountSnapshot? initial})
    : _snap = initial ?? _defaultSnap(),
      super(initial: initial ?? _defaultSnap());

  static AccountSnapshot _defaultSnap({ArtworkRef? sfwAvatar}) => AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(
      id: 'sfw',
      displayName: 'SFW',
      avatar: sfwAvatar,
      lastUsedLabel: '今天用过',
    ),
    profiles: [
      AccountProfile(id: 'sfw', displayName: 'SFW', avatar: sfwAvatar, lastUsedLabel: '今天用过'),
      const AccountProfile(id: 'family', displayName: '家人', lastUsedLabel: '昨天用过', hasPassword: true),
      const AccountProfile(id: 'guest', displayName: '访客', hasPassword: false),
    ],
    serverName: '家里 Emby',
    serverAddress: 'http://192.0.2.10:8096',
    activeAddress: const ServerAddressEntry(
      id: 'lan',
      url: 'http://192.0.2.10:8096',
      label: '内网',
      subtitle: '在家时用',
    ),
    addresses: const [
      ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
      ServerAddressEntry(id: 'ts', url: 'http://198.51.100.2:8096', label: 'Tailscale', subtitle: '出门时用'),
    ],
    serverVersion: '4.10.2',
    connection: ConnectionState.connected,
    sessionId: 'sess_1',
  );

  AccountSnapshot _snap;
  final _snapChanges = StreamController<AccountSnapshot>.broadcast(sync: true);
  final List<(String, String?)> switchCalls = [];
  final List<String> removedIds = [];
  bool requirePasswordForFamily = false;
  bool failNextSwitchWithNetwork = false;

  @override
  AccountSnapshot get snapshot => _snap;

  @override
  Stream<AccountSnapshot> get changes => _snapChanges.stream;

  void setSnap(AccountSnapshot next) {
    _snap = next;
    _snapChanges.add(next);
  }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    switchCalls.add((profileId, password));
    if (failNextSwitchWithNetwork) {
      failNextSwitchWithNetwork = false;
      throw const EmbyViewFailure('连接超时，请检查网络', code: 'timeout');
    }
    if (profileId == 'family' && requirePasswordForFamily && password != 'secret') {
      throw const EmbyViewFailure('需要输入密码才能切换', code: 'password_required');
    }
    final next = _snap.profiles.where((p) => p.id == profileId).first;
    setSnap(
      AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: next,
        profiles: _snap.profiles,
        serverName: _snap.serverName,
        serverAddress: _snap.serverAddress,
        activeAddress: _snap.activeAddress,
        addresses: _snap.addresses,
        serverVersion: _snap.serverVersion,
        connection: _snap.connection,
        sessionId: 'sess_$profileId',
      ),
    );
  }

  @override
  Future<void> removeLocalAccount(String profileId) async {
    removedIds.add(profileId);
    final remaining = _snap.profiles.where((p) => p.id != profileId).toList();
    final removedCurrent = _snap.current?.id == profileId;
    setSnap(
      AccountSnapshot(
        phase: removedCurrent
            ? (remaining.isEmpty ? AccountPhase.signedOut : AccountPhase.choosing)
            : _snap.phase,
        current: removedCurrent ? null : _snap.current,
        profiles: remaining,
        serverName: _snap.serverName,
        serverAddress: _snap.serverAddress,
        activeAddress: _snap.activeAddress,
        addresses: _snap.addresses,
        serverVersion: _snap.serverVersion,
        connection: _snap.connection,
        sessionId: removedCurrent ? null : _snap.sessionId,
      ),
    );
  }

  @override
  Future<void> close() async {
    await _snapChanges.close();
    await super.close();
  }
}

class _ControllableLoginBackend extends EvDemoLoginBackend {
  _ControllableLoginBackend();

  StreamController<List<EvDiscoveredServer>>? discoveryCtrl;
  List<EvDiscoveredServer>? overrideDiscovered;
  int discoverCalls = 0;
  bool returnEmptyFingerprint = false;

  @override
  Stream<List<EvDiscoveredServer>> discoverServers() {
    discoverCalls++;
    if (discoveryCtrl != null) return discoveryCtrl!.stream;
    if (overrideDiscovered != null) return Stream<List<EvDiscoveredServer>>.value(overrideDiscovered!);
    return super.discoverServers();
  }

  @override
  Future<EvServerConnectResult> connectServer(String rawAddress) async {
    if (returnEmptyFingerprint && rawAddress.startsWith('https://')) {
      return EvServerConnectUntrustedCert(
        EvCertChallenge(address: rawAddress, host: '192.0.2.20', fingerprint: ''),
      );
    }
    return super.connectServer(rawAddress);
  }
}

void _expectPaperFocusInk(WidgetTester tester, Finder containerFinder) {
  final containers = tester.widgetList<AnimatedContainer>(
    find.descendant(of: containerFinder, matching: find.byType(AnimatedContainer)),
  );
  final hasDeepInkBg = containers.any((c) {
    final dec = c.decoration;
    return dec is BoxDecoration && dec.color == EvTvTokens.paper.focusBg;
  });
  expect(hasDeepInkBg, isTrue, reason: 'Paper focused control must use deep ink #141413 bg');
  final texts = tester.widgetList<Text>(
    find.descendant(of: containerFinder, matching: find.byType(Text)),
  );
  final hasLightFg = texts.any((t) => t.style?.color == EvTvTokens.paper.focusFg);
  expect(hasLightFg, isTrue, reason: 'Paper focused control must use light #FAF9F5 text');
}

void main() {
  Future<void> triggerVoiceOnField(WidgetTester tester, Key fieldKey) async {
    final field = tester.widget<EvTvVoiceTextField>(find.byKey(fieldKey));
    if (field.focusNode != null) {
      field.focusNode!.requestFocus();
    } else {
      final f = find.descendant(of: find.byKey(fieldKey), matching: find.byType(Focus)).first;
      tester.widget<Focus>(f).focusNode!.requestFocus();
    }
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
  }

  testWidgets('C2.3.1/C2.3.2 Users page: states, password modal, error retry, manage mode & remove', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = _SwitchableTvAccounts(
      initial: const AccountSnapshot(phase: AccountPhase.restoring, profiles: []),
    );
    final voice = FakeTvVoice();
    final idle = FakeTvIdle();
    final data = FakeTvData();
    final nav = EvTvNavController(initialRoute: const EvTvUsersRoute(), idle: idle);
    var addCount = 0;
    var switchServerCount = 0;
    var signOutCount = 0;
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
      await voice.close();
      await idle.close();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 'sess_1',
      data: data,
      voice: voice,
      idle: idle,
    );

    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(
            users: (_, r) => EvTvUsersPage(
              route: r,
              onAddAccount: () => addCount++,
              onSwitchServer: () => switchServerCount++,
              onSignOut: () => signOutCount++,
            ),
            login: (_, r) => EvTvLoginPage.fromRoute(r, services: services, backend: EvDemoLoginBackend()),
          ),
        ),
      ),
    );
    await tester.pump();

    // 1. Restoring loading state
    expect(find.byKey(const Key('ev_tv_state_loading')), findsOneWidget);
    expectTvMinFont(tester);

    // 2. Empty state
    accounts.setSnap(const AccountSnapshot(phase: AccountPhase.choosing, profiles: []));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_state_empty')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_add_or_switch_btn')), findsOneWidget);
    expectTvMinFont(tester);
    await tester.tap(find.byKey(const Key('ev_tv_users_add_or_switch_btn')));
    await tester.pump();
    expect(switchServerCount, 1);

    // 3. Normal profile list state
    accounts.setSnap(_SwitchableTvAccounts._defaultSnap(sfwAvatar: SpyArtworkRef('sfw')));
    accounts.requirePasswordForFamily = true;
    await tester.pumpAndSettle();
    expect(find.text('谁在看？'), findsOneWidget);
    expect(find.text('SFW'), findsOneWidget);
    expect(find.text('当前 · 今天用过'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_add_btn')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_manage_btn')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_add_or_switch_btn')), findsOneWidget);
    expectTvMinFont(tester);

    // Add user circular tile
    await tester.tap(find.byKey(const Key('ev_tv_users_add_btn')));
    await tester.pump();
    expect(addCount, 1);

    // 4. Switch error banner with Retry & Enter Password
    accounts.failNextSwitchWithNetwork = true;
    await tester.tap(find.byKey(const Key('ev_tv_users_profile_guest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_users_error')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_retry_btn')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_enter_pw_btn')), findsOneWidget);
    expectTvMinFont(tester);
    await tester.tap(find.byKey(const Key('ev_tv_users_retry_btn')));
    await tester.pumpAndSettle();
    expect(accounts.snapshot.current?.id, 'guest');

    // 5. Password modal on family account blocks IdleBlock.modal
    await tester.tap(find.byKey(const Key('ev_tv_users_profile_family')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_users_password_modal')), findsOneWidget);
    expect(idle.snapshot.blockers, contains(IdleBlock.modal));
    expectTvMinFont(tester);
    await triggerVoiceOnField(tester, const Key('ev_tv_users_password_field'));
    voice.emitFinal('secret');
    await tester.pumpAndSettle();
    expect(accounts.switchCalls.last, ('family', 'secret'));
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

    // 6. Manage mode: cancel & confirm remove non-current, then remove current -> onSignOut
    await tester.tap(find.byKey(const Key('ev_tv_users_manage_btn')));
    await tester.pumpAndSettle();
    expect(find.text('管理这台电视上的账号'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_users_remove_btn_guest')), findsOneWidget);
    expect(find.text('退出并移出'), findsOneWidget);
    expectTvMinFont(tester);

    // Cancel remove
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_btn_guest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_users_remove_confirm_modal')), findsOneWidget);
    expectTvMinFont(tester);
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_confirm_cancel_btn')));
    await tester.pumpAndSettle();
    expect(accounts.removedIds, isEmpty);

    // Confirm remove non-current (guest)
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_btn_guest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_confirm_ok_btn')));
    await tester.pumpAndSettle();
    expect(accounts.removedIds, ['guest']);
    expect(find.byKey(const Key('ev_tv_users_profile_guest')), findsNothing);
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Exit manage mode via 完成
    await tester.tap(find.byKey(const Key('ev_tv_users_manage_btn')));
    await tester.pumpAndSettle();
    expect(find.text('谁在看？'), findsOneWidget);

    // Re-enter manage mode and remove current logged-in account (family) -> triggers onSignOut
    await tester.tap(find.byKey(const Key('ev_tv_users_manage_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_btn_family')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_users_remove_confirm_ok_btn')));
    await tester.pumpAndSettle();
    expect(accounts.removedIds, ['guest', 'family']);
    expect(signOutCount, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C2.3.3/C2.3.4 Login five-step flow, back navigation, empty cert fingerprint & manual user', (tester) async {
    configureTvTestViewport(tester);
    final voice = FakeTvVoice();
    final discoveryCtrl = StreamController<List<EvDiscoveredServer>>.broadcast(sync: true);
    final backend = _ControllableLoginBackend()..discoveryCtrl = discoveryCtrl;
    final loginKey = GlobalKey<EvTvLoginPageState>();
    var signedInCount = 0;
    addTearDown(() async {
      await voice.close();
      if (!discoveryCtrl.isClosed) await discoveryCtrl.close();
    });

    await tester.pumpWidget(
      _tvApp(
        EvTvLoginPage(
          key: loginKey,
          backend: backend,
          voice: voice,
          onSignedIn: () => signedInCount++,
        ),
        themeMode: ThemeMode.cinema,
      ),
    );
    await tester.pump();

    // Brand backdrop is IgnorePointer
    expect(find.byKey(const Key('ev_tv_login_brand_bg')), findsOneWidget);
    expect(
      find.ancestor(of: find.byKey(const Key('ev_tv_login_brand_bg')), matching: find.byType(IgnorePointer)),
      findsAtLeastNWidgets(1),
    );

    // Step 1a: scanning state
    expect(find.text('正在扫描局域网里的 Emby…'), findsOneWidget);
    expectTvMinFont(tester);

    // Step 1b: discovered servers + rescan
    discoveryCtrl.add(EvLoginDemoData.discoveredServers);
    await discoveryCtrl.close();
    await tester.pumpAndSettle();
    expect(find.text('在局域网里找到 2 台'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_rescan_btn')), findsOneWidget);
    expect(find.text('家里的 Emby'), findsOneWidget);
    expectTvMinFont(tester);

    // Rescan -> empty result
    backend.discoveryCtrl = null;
    backend.overrideDiscovered = const [];
    await tester.tap(find.byKey(const Key('ev_tv_login_rescan_btn')));
    await tester.pumpAndSettle();
    expect(backend.discoverCalls, 2);
    expect(find.text('局域网里未找到 Emby 服务器'), findsOneWidget);

    // Step 2a: HTTPS with empty fingerprint shows placeholder
    backend.returnEmptyFingerprint = true;
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsOneWidget);
    expect(find.text('SHA-256　（服务器未返回证书指纹）'), findsOneWidget);
    expectTvMinFont(tester);

    // Back from cert -> server via handleBack()
    expect(loginKey.currentState!.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsNothing);

    // Step 2b: HTTPS with real fingerprint
    backend.returnEmptyFingerprint = false;
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_fingerprint')), findsOneWidget);
    expect(find.textContaining('4F:2A:9C:07'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_cancel_btn')));
    await tester.pumpAndSettle();

    // Step 3: fail step -> handleBack() returns to server
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('fail.example.com:8096');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_retry_btn')), findsOneWidget);
    expectTvMinFont(tester);
    expect(loginKey.currentState!.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsNothing);

    // Trust cert -> Step 4: users
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_trust_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_users_grid')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_server_capsule')), findsOneWidget);
    expectTvMinFont(tester);

    // Passwordless user (guest) signs in directly
    await tester.tap(find.byKey(const Key('ev_tv_login_user_guest')));
    await tester.pumpAndSettle();
    expect(signedInCount, 1);
    expect(backend.lastSignedInUser, '访客');

    // Step 5a: + 其他用户 manual username + password + toggle remember
    await tester.tap(find.byKey(const Key('ev_tv_login_other_user_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_username_field')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_password_field')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_remember_toggle')), findsOneWidget);
    expectTvMinFont(tester);

    // handleBack(): pass -> users -> server
    expect(loginKey.currentState!.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_users_grid')), findsOneWidget);

    // Step 5b: passworded user + voice unavailable keyboard fallback + remember toggle
    voice.failOnStart = VoiceFailureKind.unavailable;
    await tester.tap(find.byKey(const Key('ev_tv_login_user_sfw')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_tv_login_remember_toggle')));
    await tester.pump();
    await triggerVoiceOnField(tester, const Key('ev_tv_login_password_field'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_voice_failure')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ev_tv_voice_keyboard_input')), 'my-pass');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_tv_login_submit_btn')));
    await tester.pumpAndSettle();
    expect(signedInCount, 2);
    expect(backend.lastSignedInUser, 'sfw');
    expect(backend.lastSignedInPassword, 'my-pass');
    expect(backend.lastRememberPassword, isFalse);

    // Back from users -> server
    expect(loginKey.currentState!.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(loginKey.currentState!.handleBack(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);
    expect(loginKey.currentState!.handleBack(), isFalse);
  });

  testWidgets('C2.3.4 Paper theme: min font >= 28du, paper avatar faces, terracotta CTA & deep ink #141413 focus', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
    final accounts = _SwitchableTvAccounts();
    final nav = EvTvNavController(initialRoute: const EvTvUsersRoute());
    addTearDown(() async {
      await prefs.close();
      await accounts.close();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      sessionId: 'sess_1',
      data: FakeTvData(),
    );

    // 1. Users page in Paper theme
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(users: (_, r) => EvTvUsersPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_profile_avatar_paper_face')), findsNWidgets(3));
    expectTvMinFont(tester);

    // Focus 管理 button and verify Paper deep ink #141413 focus
    final manageFocus = find.descendant(
      of: find.byKey(const Key('ev_tv_users_manage_btn')),
      matching: find.byType(Focus),
    ).first;
    tester.widget<Focus>(manageFocus).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    _expectPaperFocusInk(tester, find.byKey(const Key('ev_tv_users_manage_btn')));

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();

    // 2. Login page (all 5 steps) in Paper theme
    final backend = EvDemoLoginBackend();
    await tester.pumpWidget(
      _tvApp(
        EvTvLoginPage(
          backend: backend,
          initialDiscoveredServers: EvLoginDemoData.discoveredServers,
        ),
        themeMode: ThemeMode.paper,
      ),
    );
    await tester.pumpAndSettle();
    expectTvMinFont(tester);

    // Unfocused Connect CTA uses terracotta #B5532F in Paper
    final connectContainer = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const Key('ev_tv_login_connect_btn')),
        matching: find.byType(AnimatedContainer),
      ).first,
    );
    expect((connectContainer.decoration as BoxDecoration).color, const Color(0xFFB5532F));

    // Focus Connect CTA -> deep ink #141413 bg + #FAF9F5 fg
    final connectFocus = find.descendant(
      of: find.byKey(const Key('ev_tv_login_connect_btn')),
      matching: find.byType(Focus),
    ).first;
    tester.widget<Focus>(connectFocus).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    _expectPaperFocusInk(tester, find.byKey(const Key('ev_tv_login_connect_btn')));

    // Focus discovered server tile -> deep ink #141413 bg + #FAF9F5 fg
    final srvFocus = find.descendant(
      of: find.byKey(const Key('ev_tv_login_discovered_home')),
      matching: find.byType(Focus),
    ).first;
    tester.widget<Focus>(srvFocus).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    _expectPaperFocusInk(tester, find.byKey(const Key('ev_tv_login_discovered_home')));

    // Paper cert, fail, users, pass steps all pass expectTvMinFont
    for (final w in [
      EvTvLoginPage(
        initialStep: EvLoginStep.cert,
        initialCertChallenge: EvLoginDemoData.certChallenge,
        initialDiscoveredServers: const [],
      ),
      EvTvLoginPage(
        initialStep: EvLoginStep.fail,
        initialFailure: EvLoginDemoData.connectFailure,
        initialDiscoveredServers: const [],
      ),
      EvTvLoginPage(
        initialStep: EvLoginStep.users,
        initialServer: EvLoginDemoData.server,
        initialUsers: EvLoginDemoData.users,
      ),
      EvTvLoginPage(
        initialStep: EvLoginStep.pass,
        initialServer: EvLoginDemoData.server,
        initialUsers: EvLoginDemoData.users,
        initialSelectedUser: EvLoginDemoData.users.first,
      ),
    ]) {
      await tester.pumpWidget(_tvApp(w, themeMode: ThemeMode.paper));
      await tester.pumpAndSettle();
      expectTvMinFont(tester);
    }
  });

  testWidgets('regression: parent rebuild with fresh backend preserves pass step and input', (tester) async {
    configureTvTestViewport(tester);
    final voice = FakeTvVoice();
    addTearDown(voice.close);

    late StateSetter rebuildParent;
    var buildCount = 0;

    await tester.pumpWidget(
      _tvApp(
        StatefulBuilder(
          builder: (_, setState) {
            rebuildParent = setState;
            buildCount++;
            return EvTvLoginPage(
              backend: EvDemoLoginBackend(),
              voice: voice,
              initialStep: EvLoginStep.users,
              initialServer: EvLoginDemoData.server,
              initialUsers: EvLoginDemoData.users,
              initialDiscoveredServers: EvLoginDemoData.discoveredServers,
            );
          },
        ),
        themeMode: ThemeMode.cinema,
      ),
    );
    await tester.pumpAndSettle();

    // Enter pass step and type into the password field.
    await tester.tap(find.byKey(const Key('ev_tv_login_user_sfw')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);

    final fieldBefore = tester.widget<EvTvVoiceTextField>(
      find.byKey(const Key('ev_tv_login_password_field')),
    );
    fieldBefore.controller!.text = 'keep-me';
    await tester.pump();

    // Trigger an unrelated parent rebuild that constructs a fresh backend instance.
    rebuildParent(() {});
    await tester.pumpAndSettle();
    expect(buildCount, greaterThanOrEqualTo(2));
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);
    final fieldAfter = tester.widget<EvTvVoiceTextField>(
      find.byKey(const Key('ev_tv_login_password_field')),
    );
    expect(fieldAfter.controller!.text, 'keep-me');
  });
}
