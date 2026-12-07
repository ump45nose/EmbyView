import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_page.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';

import 'tv_test_helpers.dart';

class _FakeHost implements EmbyViewHost {
  _FakeHost([EmbyViewHostSnapshot initial = const EmbyViewHostSnapshot()])
    : _snapshot = initial;

  EmbyViewHostSnapshot _snapshot;
  final _changes = StreamController<EmbyViewHostSnapshot>.broadcast(sync: true);
  int exitCalls = 0;

  @override
  EmbyViewHostSnapshot get snapshot => _snapshot;
  @override
  Stream<EmbyViewHostSnapshot> get changes => _changes.stream;
  @override
  String? get launcherName => _snapshot.launcherName;
  @override
  bool get exitsToLauncher => _snapshot.exitsToLauncher;
  @override
  bool get gamepadPrimary => _snapshot.gamepadPrimary;
  @override
  EvGamepadProfile get gamepadProfile => _snapshot.gamepadProfile;
  @override
  bool get gamepadConnected => _snapshot.gamepadConnected;

  void emit(EmbyViewHostSnapshot next) {
    _snapshot = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  @override
  Future<void> exit() async {
    exitCalls++;
  }

  Future<void> close() => _changes.close();
}

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('C4.3 E1 root back confirmation capsule', () {
    testWidgets('first back focuses top bar, dims content, shows launcher label; second back within 3s exits', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        launcherName: 'SOFALUD',
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: EvGamepadProfile.ds5,
        gamepadConnected: true,
      ));
      final nav = EvTvNavController(idle: idle);
      addTearDown(() async {
        nav.dispose();
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e1',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        navController: nav,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(
              key: const Key('e1_home_btn'),
              label: '首页内容',
              autofocus: true,
              onPressed: () {},
            ),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      // Hide top bar first to verify first back unhides & focuses active tab.
      nav.setTopBarHidden(true);
      await tester.pumpAndSettle();
      expect(nav.topBarHidden, isTrue);

      // 1st Back on root Home -> unhides top bar, focuses active tab, dims content to 0.55, shows capsule.
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pumpAndSettle();

      expect(nav.topBarHidden, isFalse);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_home');
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsOneWidget);
      final capsuleRect = tester.getRect(find.byKey(const Key('ev_tv_back_confirm_capsule')));
      expect(capsuleRect.top, closeTo(135.0, 0.5));
      expect(capsuleRect.height, closeTo(64.0, 0.5));
      expect(find.text('再按'), findsOneWidget);
      expect(find.text('返回 SOFALUD'), findsOneWidget);
      final dim = tester.widget<AnimatedOpacity>(
        find.byKey(ValueKey('ev_tv_shell_content_opacity_${nav.currentEntry.id}')),
      );
      expect(dim.opacity, closeTo(0.55, 0.001));
      expect(host.exitCalls, 0);

      // 2nd Back within 3s -> dismisses capsule and calls host.exit().
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pumpAndSettle();

      expect(host.exitCalls, 1);
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsNothing);
      final restored = tester.widget<AnimatedOpacity>(
        find.byKey(ValueKey('ev_tv_shell_content_opacity_${nav.currentEntry.id}')),
      );
      expect(restored.opacity, closeTo(1.0, 0.001));
    });

    testWidgets('shows 退出 EmbyView when launcherName is null, Xbox B badge, dismisses on 3s timeout or non-back key', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        launcherName: null,
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: EvGamepadProfile.xbox,
        gamepadConnected: true,
      ));
      final nav = EvTvNavController(idle: idle);
      addTearDown(() async {
        nav.dispose();
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e1_xbox',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        navController: nav,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(label: '首页内容', autofocus: true, onPressed: () {}),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      // 1st Back -> shows Xbox 'B' and '退出 EmbyView'.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('退出 EmbyView'), findsOneWidget);

      // Wait 3s -> auto-dismisses without calling exit().
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsNothing);
      expect(host.exitCalls, 0);

      // Show again, then press a non-back key -> dismisses immediately.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsNothing);
      expect(host.exitCalls, 0);
    });

    testWidgets('does not show capsule or exit when exitsToLauncher is false (Android TV)', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        exitsToLauncher: false,
        gamepadPrimary: false,
      ));
      final shellKey = GlobalKey<EvTvShellHostState>();
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e1_atv',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        key: shellKey,
        services: services,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(label: '首页内容', autofocus: true, onPressed: () {}),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      expect(shellKey.currentState!.handleBack(), isFalse);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsNothing);
      expect(host.exitCalls, 0);
    });
  });

  group('C4.4 E2 gamepad guide modal & About entry', () {
    testWidgets('auto-opens once on Home when gamepadPrimary && !gamepadGuideSeen, switches DS5/Xbox, persists on dismiss', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: false));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        launcherName: 'SOFALUD',
        exitsToLauncher: true,
        gamepadPrimary: true,
        gamepadProfile: EvGamepadProfile.ds5,
        gamepadConnected: true,
      ));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e2',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(label: '首页', autofocus: true, onPressed: () {}),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      // Auto-opened on Home with DS5 labels and blocking idle via modal.
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsOneWidget);
      expect(find.text('用手柄操作 EmbyView'), findsOneWidget);
      expect(find.text('L1'), findsOneWidget);
      expect(find.text('R1'), findsOneWidget);
      expect(find.text('左摇杆'), findsOneWidget);
      expect(find.text('知道了'), findsOneWidget);
      expect(idle.snapshot.blockers, contains(IdleBlock.modal));

      // Verify E2 pill keycap height (40du = 80px@4K), equal shoulder widths, row 5/6 label alignment (0px delta), and dismiss button height (60du = 120px@4K).
      final l1Finder = find.ancestor(of: find.text('L1'), matching: find.byType(EvTvGamepadPillKeycap));
      final r1Finder = find.ancestor(of: find.text('R1'), matching: find.byType(EvTvGamepadPillKeycap));
      final stickFinder = find.ancestor(of: find.text('左摇杆'), matching: find.byType(EvTvGamepadPillKeycap));
      final l1Rect = tester.getRect(l1Finder);
      final r1Rect = tester.getRect(r1Finder);
      final stickRect = tester.getRect(stickFinder);
      expect(l1Rect.height, closeTo(40.0, 0.5));
      expect(stickRect.height, closeTo(40.0, 0.5));
      expect(l1Rect.width, r1Rect.width);
      expect(tester.getRect(find.text('翻页')).left, tester.getRect(find.text('移动焦点')).left);
      final dismissBtnContainer = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(const Key('ev_tv_gamepad_guide_dismiss_btn')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(dismissBtnContainer.constraints?.maxHeight, closeTo(60.0, 0.5));

      // Switch host profile to Xbox -> dynamically updates to A/B/X/Y and LB/RB with equal shoulder widths and 0px label alignment.
      host.emit(host.snapshot.copyWith(gamepadProfile: EvGamepadProfile.xbox));
      await tester.pumpAndSettle();
      expect(find.text('LB'), findsOneWidget);
      expect(find.text('RB'), findsOneWidget);
      expect(find.text('A'), findsWidgets);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('X'), findsOneWidget);
      expect(find.text('Y'), findsOneWidget);
      final lbFinder = find.ancestor(of: find.text('LB'), matching: find.byType(EvTvGamepadPillKeycap));
      final rbFinder = find.ancestor(of: find.text('RB'), matching: find.byType(EvTvGamepadPillKeycap));
      expect(tester.getRect(lbFinder).width, tester.getRect(rbFinder).width);
      expect(tester.getRect(find.text('翻页')).left, tester.getRect(find.text('移动焦点')).left);

      // Press Confirm -> closes modal, unblocks idle, persists gamepadGuideSeen = true.
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsNothing);
      expect(prefs.current.gamepadGuideSeen, isTrue);
      expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      // Rebuild shell -> does not auto-open again because gamepadGuideSeen is true.
      await tester.pumpWidget(_tvApp(EvTvShellHost(
        key: const ValueKey('rebuilt_shell'),
        services: services,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(label: '首页', autofocus: true, onPressed: () {}),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsNothing);
    });

    testWidgets('Settings -> About shows 手柄操作 row only when gamepadPrimary == true and reopens modal', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        gamepadPrimary: true,
        gamepadProfile: EvGamepadProfile.ds5,
        gamepadConnected: true,
      ));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e2_about',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvAppHost(
        services: services,
        initialRoute: const EvTvSettingsRoute(initialSection: 'about'),
      )));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_about_gamepad_guide_row')), findsOneWidget);
      expect(find.text('手柄操作'), findsOneWidget);
      expect(find.text('查看手柄按键说明'), findsOneWidget);

      // Tap / select row -> opens E2 modal; press Back -> closes modal.
      await tester.tap(find.byKey(const Key('ev_tv_about_gamepad_guide_row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsNothing);

      // When gamepadPrimary == false, row is hidden.
      final nonGamepadHost = _FakeHost(const EmbyViewHostSnapshot(gamepadPrimary: false));
      addTearDown(nonGamepadHost.close);
      await tester.pumpWidget(_tvApp(EvTvAppHost(
        key: const ValueKey('non_gamepad_about'),
        services: EmbyViewServices(
          preferences: prefs,
          accounts: accounts,
          sessionId: 'sess_e2_about_atv',
          data: data,
          idle: idle,
          host: nonGamepadHost,
        ),
        initialRoute: const EvTvSettingsRoute(initialSection: 'about'),
      )));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_about_gamepad_guide_row')), findsNothing);
    });
  });

  group('C4.5 E3 gamepad disconnect toast & player auto-pause', () {
    testWidgets('player auto-pauses on playing -> disconnect, shows persistent toast, hides on reconnect without auto-resuming', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        gamepadPrimary: true,
        gamepadConnected: true,
      ));
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.playing));
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e3_player',
        host: host,
      );

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          skipOpeningOverlay: true,
          initialControlsVisible: false,
        ),
        themeMode: ThemeMode.cinema,
      ));
      await tester.pumpAndSettle();

      expect(session.pauseCalls, 0);
      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);

      // Disconnect gamepad while playing -> auto-pauses and shows persistent toast.
      host.emit(host.snapshot.copyWith(gamepadConnected: false));
      await tester.pumpAndSettle();

      expect(session.pauseCalls, 1);
      expect(session.resumeCalls, 0);
      expect(find.text('手柄已断开'), findsOneWidget);
      expect(find.text('已暂停 · 连上后继续'), findsOneWidget);
      final playerToastRect = tester.getRect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')));
      expect(playerToastRect.top, closeTo(165.0, 0.5));
      expect(playerToastRect.height, closeTo(62.0, 0.5));

      // Stays visible even after 10 seconds.
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('手柄已断开'), findsOneWidget);

      // Reconnect gamepad -> fades out toast, does NOT auto-resume!
      host.emit(host.snapshot.copyWith(gamepadConnected: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);
      expect(session.resumeCalls, 0);
      expect(session.snapshot.phase, PlaybackPhase.paused);
    });

    testWidgets('browse shell shows 键盘也能操作 on disconnect and dismisses on reconnect, key press, or 5s timeout', (tester) async {
      configureTvTestViewport(tester);
      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      final host = _FakeHost(const EmbyViewHostSnapshot(
        gamepadPrimary: true,
        gamepadConnected: true,
      ));
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        await host.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_e3_shell',
        data: data,
        idle: idle,
        host: host,
      );

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        slots: EvTvShellSlots(
          home: (_, _) => Center(
            child: EvTvButton.primary(label: '首页', autofocus: true, onPressed: () {}),
          ),
        ),
      )));
      await tester.pumpAndSettle();

      // 1. Disconnect -> shows toast, dismisses on 5s timeout.
      host.emit(host.snapshot.copyWith(gamepadConnected: false));
      await tester.pumpAndSettle();
      expect(find.text('手柄已断开'), findsOneWidget);
      expect(find.text('键盘也能操作'), findsOneWidget);
      final shellToastRect = tester.getRect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')));
      expect(shellToastRect.top, closeTo(135.0, 0.5));
      expect(shellToastRect.height, closeTo(62.0, 0.5));

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);

      // 2. Reconnect then disconnect again -> keyboard press dismisses immediately.
      host.emit(host.snapshot.copyWith(gamepadConnected: true));
      await tester.pump();
      host.emit(host.snapshot.copyWith(gamepadConnected: false));
      await tester.pumpAndSettle();
      expect(find.text('手柄已断开'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);

      // 3. Reconnect then disconnect again -> reconnect dismisses immediately.
      host.emit(host.snapshot.copyWith(gamepadConnected: true));
      await tester.pump();
      host.emit(host.snapshot.copyWith(gamepadConnected: false));
      await tester.pumpAndSettle();
      expect(find.text('手柄已断开'), findsOneWidget);

      host.emit(host.snapshot.copyWith(gamepadConnected: true));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);
    });
  });

  group('QA visual presets E1–E3', () {
    testWidgets('e1-back-confirm and e2-pad-guide presets pin and clean up on QA end', (tester) async {
      configureTvTestViewport(tester);
      addTearDown(EvTvQa.resetForTest);

      final prefs = FakeTvPreferences(const LocalPreferences(gamepadGuideSeen: true));
      final accounts = FakeTvAccounts();
      final data = FakeTvData();
      final idle = FakeTvIdle();
      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
      });

      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_qa_e12',
        data: data,
        idle: idle,
      );

      await tester.pumpWidget(_tvApp(EvTvAppHost(services: services)));
      await tester.pumpAndSettle();

      // Trigger e1-back-confirm
      final run1 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'e1-back-confirm', theme: ThemeMode.cinema, fake: true))!;
      EvTvQa.pagePresetFor('e1-back-confirm')!(run1);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsOneWidget);
      expect(find.text('返回 SOFALUD'), findsOneWidget);

      // Ending run cleans up E1
      run1.end(EvTvQaEndReason.normalLaunch);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_back_confirm_capsule')), findsNothing);

      // Trigger e2-pad-guide
      final run2 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'e2-pad-guide', theme: ThemeMode.cinema, fake: true))!;
      EvTvQa.pagePresetFor('e2-pad-guide')!(run2);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsOneWidget);

      run2.end(EvTvQaEndReason.normalLaunch);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_guide_modal')), findsNothing);
    });

    testWidgets('e3-pad-disconnected QA case pins E3 toast in EvTvPlayerPage and clears on end', (tester) async {
      configureTvTestViewport(tester);
      addTearDown(EvTvQa.resetForTest);

      final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = FakeTvAccounts();
      final session = FakeTvPlaybackSession(sampleTvEpisodeSnapshot(phase: PlaybackPhase.paused));
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      final run = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'e3-pad-disconnected', theme: ThemeMode.cinema, fake: true))!;

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_qa_e3'),
          skipOpeningOverlay: true,
          initialControlsVisible: false,
        ),
        themeMode: ThemeMode.cinema,
      ));
      await tester.pumpAndSettle();

      expect(find.text('手柄已断开'), findsOneWidget);
      expect(find.text('已暂停 · 连上后继续'), findsOneWidget);
      final playerToastRect = tester.getRect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')));
      expect(playerToastRect.top, closeTo(165.0, 0.5));
      expect(playerToastRect.height, closeTo(62.0, 0.5));

      run.end(EvTvQaEndReason.playerExit);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_gamepad_disconnect_toast_pill')), findsNothing);
    });
  });

  test('C4.6 static gate: zero isWindows or Platform. references in lib/embyview/ui/tv', () {
    final tvDir = Directory('lib/embyview/ui/tv');
    expect(tvDir.existsSync(), isTrue);

    final dartFiles = tvDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(dartFiles, isNotEmpty);

    final forbiddenRe = RegExp(r'\bisWindows\b|\bPlatform\.');
    final hits = <String>[];

    for (final file in dartFiles) {
      final path = file.path.replaceAll('\\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final m = forbiddenRe.firstMatch(lines[i]);
        if (m != null) {
          hits.add('$path:${i + 1}: ${m.group(0)}');
        }
      }
    }

    expect(
      hits,
      isEmpty,
      reason: 'Platform branching found in lib/embyview/ui/tv/:\n${hits.join('\n')}',
    );
  });
}
