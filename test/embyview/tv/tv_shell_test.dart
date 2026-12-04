import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

void main() {
  testWidgets(
    'C2.1 D-pad only: Home card -> TopBar -> Avatar Menu -> Settings -> Back restores original card; Back at Home does not exit',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = FakeTvData();
      final idle = FakeTvIdle(), immersion = FakeTvImmersion(), nav = EvTvNavController(idle: idle);
      final railCtrl = EvTvHorizontalRailController();
      addTearDown(() async { nav.dispose(); railCtrl.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

      final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, immersion: immersion, idle: idle);
      final nodes = <int, FocusNode>{};

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services, navController: nav,
        slots: EvTvShellSlots(
          home: (context, _) => Align(alignment: Alignment.bottomLeft, child: EvTvHorizontalRail(
            controller: railCtrl, itemCount: 4, itemExtent: 320, height: 300,
            onExitUp: EvTvScope.of(context).requestTopBarFocus,
            itemBuilder: (_, i, node, _) {
              nodes[i] = node;
              return EvTvCard.thumb(
                key: Key('home_card_$i'), focusNode: node, autofocus: i == 0,
                artwork: const ArtworkPlan(), title: '片子 $i',
                onSelect: () => nav.push(EvTvDetailRoute('item_$i')),
              );
            },
          )),
          settings: (_, _) => Center(child: EvTvButton.primary(key: const Key('settings_save_btn'), label: '保存设置', autofocus: true, onPressed: () {})),
        ),
      )));
      await tester.pumpAndSettle();

      expect(nodes[0]!.hasFocus, isTrue);
      expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(railCtrl.focusedIndex, 1);
      expect(nodes[1]!.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);

      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, isNotNull);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_avatar_menu')), findsOneWidget);
      expect(idle.snapshot.blockers, contains(IdleBlock.modal));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_avatar_menu')), findsNothing);
      expect(find.byKey(const Key('settings_save_btn')), findsOneWidget);
      expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));
      expect(nav.current, isA<EvTvSettingsRoute>());
      expect(immersion.stopCalls, greaterThan(0));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(nav.current, isA<EvTvHomeRoute>());
      expect(nodes[1]!.hasFocus, isTrue);
      expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(nav.current, isA<EvTvHomeRoute>());
      expect(nodes[1]!.hasFocus, isTrue);
      expect(idle.activityCount, greaterThan(0));
    },
  );

  testWidgets('Avatar menu Back restores focus to avatar button and switches cinema/paper/automatic immediately', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts(), data = FakeTvData(zones: const []), idle = FakeTvIdle();
    addTearDown(() async { await prefs.close(); await accounts.close(); await idle.close(); });

    bool? isPaper;
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle),
      themeClock: () => DateTime(2026, 11, 30, 12, 0),
      slots: EvTvShellSlots(home: (context, _) {
        isPaper = EvTheme.of(context).isPaper;
        return Center(child: EvTvButton.primary(label: '进入', autofocus: true, onPressed: EvTvScope.of(context).requestTopBarFocus));
      }),
    )));
    await tester.pumpAndSettle();
    expect(isPaper, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_avatar_menu')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);
    expect(isPaper, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.automatic);
    expect(isPaper, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.cinema);
    expect(isPaper, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_avatar_menu')), findsNothing);
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_shell_avatar');
  });

  testWidgets('Screensaver consumes first wake key, restores focus; connection banner does not block focus', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = FakeTvData(zones: const []), idle = FakeTvIdle();
    final btnNode = FocusNode(debugLabel: 'home_primary');
    addTearDown(() async { btnNode.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    var activated = 0;
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle),
      slots: EvTvShellSlots(
        home: (_, _) => Center(child: EvTvButton.primary(focusNode: btnNode, autofocus: true, label: '播放', onPressed: () => activated++)),
        screensaver: (_, _) => const Center(child: Text('屏保中', key: Key('custom_saver'))),
      ),
    )));
    await tester.pumpAndSettle();
    expect(btnNode.hasFocus, isTrue);

    accounts.emitNotice(const ConnectionNoticeEvent.switched(fromLabel: '内网', toLabel: 'Tailscale', activeAddress: 'http://198.51.100.1:8096'));
    await tester.pump();
    expect(find.text('内网连不上，已换到 Tailscale 地址'), findsOneWidget);
    expect(btnNode.hasFocus, isTrue);
    await tester.pump(const Duration(seconds: 9));
    expect(find.byKey(const Key('ev_tv_connection_banner_switched')), findsNothing);

    idle.triggerIdle();
    await tester.pump();
    expect(find.byKey(const Key('custom_saver')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('custom_saver')), findsNothing);
    expect(activated, 0);
    expect(btnNode.hasFocus, isTrue);
  });

  testWidgets('Account switch resets TV navigation stack, stops immersion, and clears modals', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts();
    final data1 = FakeTvData(), data2 = FakeTvData(zones: const []);
    final idle1 = FakeTvIdle(), idle2 = FakeTvIdle(), immersion1 = FakeTvImmersion();
    final nav = EvTvNavController();
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle1.close(); await idle2.close(); });

    Widget host(EmbyViewServices svc) => _tvApp(EvTvShellHost(services: svc, navController: nav));
    await tester.pumpWidget(host(EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data1, immersion: immersion1, idle: idle1)));
    await tester.pumpAndSettle();

    nav.push(const EvTvDetailRoute('movie_1'));
    await tester.pumpAndSettle();
    final stopsBeforeSwitch = immersion1.stopCalls;

    await tester.pumpWidget(host(EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_2', data: data2, idle: idle2)));
    await tester.pumpAndSettle();
    expect(immersion1.stopCalls, greaterThan(stopsBeforeSwitch));
    expect(nav.current, isA<EvTvHomeRoute>());
    expect(nav.canPop, isFalse);
  });

  testWidgets('EvTvErrorCard and EvTvEmptyState move focus to TopBar on arrowUp', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    addTearDown(() async { await prefs.close(); await accounts.close(); await idle.close(); });
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_err', data: data, idle: idle);

    // 1. EvTvErrorCard -> ▲ enters TopBar.
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      slots: EvTvShellSlots(
        home: (_, _) => EvTvErrorCard(title: '加载失败', description: '请重试', onPrimaryAction: () {}),
      ),
    )));
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_home');

    // 2. EvTvEmptyState -> ▲ enters TopBar.
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      slots: EvTvShellSlots(
        home: (_, _) => EvTvEmptyState(title: '暂无影片', description: '空状态', actionLabel: '重新加载', onAction: () {}),
      ),
    )));
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).isLit, isTrue);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_home');
  });
}
