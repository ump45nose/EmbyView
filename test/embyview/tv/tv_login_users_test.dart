import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/login/login.dart';
import 'package:moonfin/embyview/ui/tv/users/users.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
  ),
);

class _SwitchableTvAccounts extends FakeTvAccounts {
  _SwitchableTvAccounts() : _snap = _defaultSnap(), super(initial: _defaultSnap());
  static AccountSnapshot _defaultSnap() => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过'),
    profiles: [
      AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过'),
      AccountProfile(id: 'family', displayName: '家人', lastUsedLabel: '昨天用过', hasPassword: true),
      AccountProfile(id: 'guest', displayName: '访客', hasPassword: false),
    ],
    serverName: '家里 Emby',
    serverAddress: 'http://192.0.2.10:8096',
    activeAddress: ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
    addresses: [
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
  bool requirePasswordForFamily = false;

  @override AccountSnapshot get snapshot => _snap;
  @override Stream<AccountSnapshot> get changes => _snapChanges.stream;

  void _setSnap(AccountSnapshot next) { _snap = next; _snapChanges.add(next); }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    switchCalls.add((profileId, password));
    if (profileId == 'family' && requirePasswordForFamily && password != 'secret') {
      throw const EmbyViewFailure('需要输入密码才能切换', code: 'password_required');
    }
    final next = _snap.profiles.where((p) => p.id == profileId).first;
    _setSnap(AccountSnapshot(
      phase: AccountPhase.signedIn, current: next, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: _snap.serverAddress, activeAddress: _snap.activeAddress, addresses: _snap.addresses,
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: 'sess_$profileId',
    ));
  }

  @override Future<void> close() async { await _snapChanges.close(); await super.close(); }
}

void main() {
  void setTvView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Focuses an [EvTvVoiceTextField] and presses OK to start voice recognition.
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

  testWidgets('C2.8 Login five-step flow with voice input and voice-unavailable keyboard fallback', (tester) async {
    setTvView(tester);
    final voice = FakeTvVoice();
    final backend = EvDemoLoginBackend();
    var signedInCount = 0;
    addTearDown(voice.close);

    // Standalone mount (no EvTvShellHost) using EvThemeScope + EvTvScale
    await tester.pumpWidget(_tvApp(EvTvLoginPage(
      backend: backend, voice: voice, onSignedIn: () => signedInCount++,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);
    expect(find.text('家里的 Emby'), findsOneWidget);

    // Voice input of HTTPS server -> self-signed cert step
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    expect(voice.startCalls, 1);
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_cert_fingerprint')), findsOneWidget);

    // Cancel cert -> server, try failing address -> fail step
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_cancel_btn')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('fail.example.com:8096');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_retry_btn')), findsOneWidget);

    // Back to server, connect HTTPS again and trust cert -> users step
    await tester.tap(find.byKey(const Key('ev_tv_login_edit_addr_btn')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_trust_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_users_grid')), findsOneWidget);

    // Select passworded user -> pass step, voice unavailable falls back to keyboard with reason
    voice.failOnStart = VoiceFailureKind.unavailable;
    await tester.tap(find.byKey(const Key('ev_tv_login_user_sfw')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);

    await triggerVoiceOnField(tester, const Key('ev_tv_login_password_field'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_voice_failure')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ev_tv_voice_keyboard_input')), 'my-pass');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_tv_login_submit_btn')));
    await tester.pumpAndSettle();
    expect(signedInCount, 1);
    expect(backend.lastSignedInUser, 'sfw');
    expect(backend.lastSignedInPassword, 'my-pass');
  });

  testWidgets('C2.9 Avatar users switcher: switchTo, password modal blocks idle, signOut triggers login', (tester) async {
    setTvView(tester);
    final prefs = FakeTvPreferences(), accounts = _SwitchableTvAccounts()..requirePasswordForFamily = true;
    final voice = FakeTvVoice(), idle = FakeTvIdle(), data = FakeTvData();
    final nav = EvTvNavController(initialRoute: const EvTvUsersRoute(), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        users: (_, r) => EvTvUsersPage(route: r),
        login: (_, r) => EvTvLoginPage.fromRoute(r, services: services, backend: EvDemoLoginBackend()),
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.text('SFW'), findsOneWidget);
    expect(find.text('当前 · 今天用过'), findsOneWidget);

    // Switching to family requires password -> opens modal and blocks IdleBlock.modal
    await tester.tap(find.byKey(const Key('ev_tv_users_profile_family')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_users_password_modal')), findsOneWidget);
    expect(idle.snapshot.blockers, contains(IdleBlock.modal));

    // Submit password via voice -> switchTo called with password and modal unblocked
    await triggerVoiceOnField(tester, const Key('ev_tv_users_password_field'));
    voice.emitFinal('secret');
    await tester.pumpAndSettle();
    expect(accounts.switchCalls.last, ('family', 'secret'));
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

    // Sign out triggers accounts.signOut() and pushes login route
    await tester.tap(find.byKey(const Key('ev_tv_users_sign_out_btn')));
    await tester.pumpAndSettle();
    expect(accounts.signOutCalls, 1);
    expect(nav.current, isA<EvTvLoginRoute>());
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });
}
