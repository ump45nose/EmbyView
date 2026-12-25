import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/users/users_logic.dart';

const alice = AccountProfile(id: 'a', displayName: 'A');
const bob = AccountProfile(id: 'b', displayName: 'B');

class Prefs implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Accounts implements EmbyViewAccounts {
  final controller = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override
  AccountSnapshot snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: alice,
    profiles: [bob],
    sessionId: 'a',
    serverAddress: 'http://test.invalid',
  );
  @override
  Stream<AccountSnapshot> get changes => controller.stream;
  Object? error;
  Completer<void>? pending;
  final calls = <(String, String?)>[];
  void publish(AccountSnapshot value) {
    snapshot = value;
    controller.add(value);
  }

  @override
  Future<void> switchTo(String id, {String? password}) async {
    calls.add((id, password));
    if (pending != null) await pending!.future;
    if (error != null) throw error!;
    publish(
      AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: id == 'a' ? alice : bob,
        profiles: const [alice, bob],
        sessionId: id,
      ),
    );
  }

  @override
  Future<void> removeLocalAccount(String id) async {
    calls.add(('remove', id));
    if (error != null) throw error!;
    final current = snapshot.current?.id == id ? null : snapshot.current;
    publish(
      AccountSnapshot(
        phase: current == null ? AccountPhase.choosing : AccountPhase.signedIn,
        current: current,
        profiles: snapshot.profiles.where((p) => p.id != id).toList(),
        sessionId: current?.id,
      ),
    );
  }

  @override
  Future<void> signOut() async {
    calls.add(('out', null));
    if (error != null) throw error!;
    publish(
      AccountSnapshot(
        phase: AccountPhase.choosing,
        profiles: snapshot.profiles,
      ),
    );
  }

  @override
  Future<void> signIn(Uri server, String username, String password) async {
    calls.add((username, password));
    if (error != null) throw error!;
    publish(
      const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: bob,
        profiles: [bob],
        sessionId: 'b',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('最近使用优先显示已有文案，否则按时间差显示', () {
    String? label(DateTime? time, [String? text]) => formatLastUsed(
      AccountProfile(id: 'a', displayName: 'A', lastUsedAt: time, lastUsedLabel: text),
    );
    final now = DateTime.now();
    expect(label(now, '  已使用  '), '已使用');
    expect(label(null, ' '), isNull);
    expect(label(now), '今天用过');
    expect(label(now.subtract(const Duration(hours: 25))), '昨天用过');
    expect(label(now.subtract(const Duration(days: 29))), '29 天前用过');
    expect(label(DateTime(2001, 2, 3)), '2001-02-03 用过');
  });

  late Accounts accounts;
  late UsersLogic logic;
  final selected = <AccountProfile>[];
  var signedOut = 0;
  var switches = 0;
  setUp(() {
    accounts = Accounts();
    selected.clear();
    signedOut = switches = 0;
    logic = UsersLogic(
      services: EmbyViewServices(preferences: Prefs(), accounts: accounts),
      onSelected: selected.add,
      onSignedOut: () => signedOut++,
      onSwitchServer: () => switches++,
    );
  });
  tearDown(() async {
    logic.dispose();
    await accounts.controller.close();
  });

  test(
    'C4.3.2 current profile included and current selection skips switching',
    () async {
      expect(logic.state.profiles, [bob, alice]);
      await logic.activateProfile(alice);
      expect(selected, [alice]);
      expect(accounts.calls, isEmpty);
      logic.switchServer();
      expect(switches, 1);
    },
  );

  test(
    'C4.3.2/3 switch prompts password on auth failure; retry success',
    () async {
      accounts.error = const EmbyViewFailure('重新登录', code: 'auth_required');
      await logic.activateProfile(bob);
      expect(logic.state.snapshot.current, alice);
      expect(logic.state.passwordProfile, bob);
      expect(logic.state.errorMessage, '重新登录');
      accounts.error = StateError('fake');
      await logic.submitPassword('wrong');
      expect(logic.state.passwordProfile, bob);
      expect(logic.state.errorMessage, '切换用户失败，请重试。');
      accounts.error = null;
      await logic.submitPassword('fake');
      expect(accounts.calls.last, ('b', 'fake'));
      expect(selected, [bob]);
      expect(logic.state.formMode, UsersFormMode.none);
      expect(logic.state.errorMessage, isNull);
    },
  );

  test(
    'C4.3.2/3 management confirmation, failed removal and current removal',
    () async {
      logic.toggleManageMode();
      await logic.activateProfile(bob);
      expect(accounts.calls, isEmpty);
      logic.requestRemove(bob);
      expect(logic.state.confirmRemoveProfileId, 'b');
      logic.cancelRemove();
      await logic.confirmRemove();
      expect(accounts.calls, isEmpty);
      accounts.error = StateError('fake');
      logic.requestRemove(bob);
      await logic.confirmRemove();
      expect(logic.state.profiles, [bob, alice]);
      expect(logic.state.errorMessage, '无法移出本机账号，请重试。');
      accounts.error = null;
      logic.requestRemove(bob);
      await logic.confirmRemove();
      expect(logic.state.profiles, [alice]);
      logic.requestRemove(alice);
      await logic.confirmRemove();
      expect(signedOut, 1);
      expect(logic.state.snapshot.phase, AccountPhase.choosing);
    },
  );

  test('C4.3.2 add inline and sign out', () async {
    logic.addUser();
    expect(logic.state.formMode, UsersFormMode.signIn);
    expect(logic.state.snapshot.serverAddress, 'http://test.invalid');
    await logic.submitSignIn(address: 'bad', username: '', password: '');
    expect(logic.state.errorMessage, startsWith('请填写有效'));
    await logic.submitSignIn(
      address: 'http://test.invalid',
      username: ' ',
      password: '',
    );
    expect(logic.state.errorMessage, '请填写用户名。');
    await logic.submitSignIn(
      address: 'http://test.invalid',
      username: ' B ',
      password: '',
    );
    expect(selected, [bob]);
    await logic.signOut();
    expect(signedOut, 1);
    expect(logic.state.snapshot.phase, AccountPhase.choosing);
  });

  test(
    'C4.3.4 TV add callback and last noncurrent removal exits management',
    () async {
      accounts.publish(
        const AccountSnapshot(phase: AccountPhase.choosing, profiles: [bob]),
      );
      var adds = 0;
      final tv = UsersLogic(
        services: EmbyViewServices(preferences: Prefs(), accounts: accounts),
        onAddUser: () => adds++,
      );
      tv.addUser();
      expect(adds, 1);
      expect(tv.state.formMode, UsersFormMode.none);
      tv.toggleManageMode();
      tv.requestRemove(bob);
      await tv.confirmRemove();
      expect(tv.state.manageMode, false);
      expect(tv.state.profiles, isEmpty);
      tv.dispose();
    },
  );

  test('C4.3.3 generic switch failure allows explicit retry/password; sign-out failure stays put', () async {
    accounts.error = StateError('fake');
    await logic.activateProfile(bob);
    expect(logic.state.failedProfile, bob);
    expect(logic.state.formMode, UsersFormMode.none);
    logic.openPasswordForm(bob);
    expect(logic.handleBack(), true);
    expect(logic.state.formMode, UsersFormMode.none);
    await logic.retrySwitch();
    expect(accounts.calls, [('b', null), ('b', null)]);
    await logic.signOut();
    expect(signedOut, 0);
    expect(logic.state.snapshot.current, alice);
    expect(logic.state.errorMessage, '退出登录失败，请重试。');
  });

  test(
    'C4.3.4 TV last-used text retains explicit label and relative dates',
    () {
      final now = DateTime(2026, 1, 5);
      expect(
        UsersLogic.lastUsedLabel(
          const AccountProfile(
            id: 'x',
            displayName: 'X',
            lastUsedLabel: ' label ',
          ),
          now: now,
        ),
        'label',
      );
      expect(
        UsersLogic.lastUsedLabel(
          AccountProfile(
            id: 'x',
            displayName: 'X',
            lastUsedAt: now.subtract(const Duration(days: 1)),
          ),
          now: now,
        ),
        '昨天用过',
      );
      expect(
        UsersLogic.lastUsedLabel(
          AccountProfile(
            id: 'x',
            displayName: 'X',
            lastUsedAt: DateTime(2025, 10, 1),
          ),
          now: now,
        ),
        '2025-10-01 用过',
      );
    },
  );

  test(
    'account changes freeze old snapshots; dispose discards pending switch',
    () async {
      final previous = logic.state;
      final list = [bob];
      accounts.publish(
        AccountSnapshot(phase: AccountPhase.choosing, profiles: list),
      );
      list.clear();
      expect(logic.state.profiles, [bob]);
      expect(previous.profiles, [bob, alice]);
      final other = UsersLogic(
        services: EmbyViewServices(preferences: Prefs(), accounts: accounts),
        onSelected: selected.add,
      );
      accounts.pending = Completer<void>();
      final operation = other.activateProfile(bob);
      var notified = 0;
      other.addListener(() => notified++);
      other.dispose();
      accounts.pending!.complete();
      await operation;
      expect(notified, 0);
      expect(selected, isEmpty);
    },
  );
}
