import 'dart:async';

import 'package:flutter/foundation.dart';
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

  testWidgets('EvTvVoiceTextField: OK voice, partial/final, Right->keyboard, failure fallback, cancel on back/blur/dispose', (tester) async {
    final voice = FakeTvVoice(), ctrl = TextEditingController(text: '初始');
    final fieldNode = FocusNode(debugLabel: 'voice_field'), otherNode = FocusNode(debugLabel: 'other_btn');
    addTearDown(() async { await voice.close(); ctrl.dispose(); fieldNode.dispose(); otherNode.dispose(); });

    var mode = EvTvVoiceFieldMode.voiceReady;
    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: Column(children: [
        EvTvVoiceTextField(voice: voice, controller: ctrl, label: 'NAS 地址', focusNode: fieldNode, autofocus: true, onModeChanged: (m) => mode = m),
        EvTvButton.secondary(focusNode: otherNode, label: '其他按钮', onPressed: () {}),
      ]),
    )));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(voice.startCalls, 1);
    expect(mode, EvTvVoiceFieldMode.listening);

    voice.emitPartial('黑暗骑', soundLevel: 0.7);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_caret')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(voice.cancelCalls, 1);
    expect(ctrl.text, '初始');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    voice.emitFinal('192.0.2.20');
    await tester.pump();
    expect(ctrl.text, '192.0.2.20');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(mode, EvTvVoiceFieldMode.keyboard);
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(mode, EvTvVoiceFieldMode.voiceReady);

    voice.failOnStart = VoiceFailureKind.unavailable;
    voice.failReasonOnStart = '电视未安装语音服务';
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(mode, EvTvVoiceFieldMode.keyboard);
    expect(find.text('电视未安装语音服务'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    voice.failOnStart = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    voice.emitPartial('未提交内容');
    await tester.pump();
    final cancelsBeforeBlur = voice.cancelCalls;
    otherNode.requestFocus();
    await tester.pump();
    expect(voice.cancelCalls, cancelsBeforeBlur + 1);
    expect(ctrl.text, '192.0.2.20');

    fieldNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    final cancelsBeforeDispose = voice.cancelCalls;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(voice.cancelCalls, cancelsBeforeDispose + 1);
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

  testWidgets('Kit cards, primary progress button, null-voice fallback, error card, and empty state work cleanly', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var retried = 0;
    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: SingleChildScrollView(child: Column(children: [
        const EvTvCard.poster(artwork: ArtworkPlan(fallbackTitle: '奥德赛'), title: '奥德赛', subtitle: '2026'),
        const EvTvCard.episode(still: ArtworkPlan(fallbackTitle: '破损'), episodeNumberLabel: '5', title: '破损', subtitle: '剩 31 分钟', tag: '下一集', watched: true, progress: 0.35),
        const EvTvPersonCard(name: 'Christian Bale', role: '布鲁斯·韦恩'),
        EvTvButton.primary(label: '第 2 季第 5 集', secondaryLabel: '剩 31 分钟', progress: 0.35, onPressed: () {}),
        const EvTvVoiceTextField(key: Key('null_voice_field'), voice: null, label: '无语音服务'),
        EvTvErrorCard(title: '连不上服务器', description: '请检查网络后重试', autofocusPrimary: true, onPrimaryAction: () => retried++),
        const EvTvEmptyState(title: '暂无内容', description: '这个分区还没有影片'),
      ])),
    )));
    await tester.pumpAndSettle();

    expect(find.text('奥德赛'), findsOneWidget);
    expect(find.text('下一集'), findsOneWidget);
    expect(find.text('Christian Bale'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_error_card')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(retried, 1);

    await tester.tap(find.byKey(const Key('null_voice_field')));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_voice_failure')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);
  });

  testWidgets('EvTvChip shrinks tightly inside Wrap, EvTvKeyCap uses monochrome glyphs, and EvTvPersonCard uses opaque cardBg', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: Center(
        child: SizedBox(
          width: 1050,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Wrap(
                spacing: 18,
                runSpacing: 8,
                children: [
                  EvTvChip(key: Key('chip_1080p'), label: '1080p'),
                  EvTvChip(key: Key('chip_51'), label: '5.1'),
                  EvTvChip(key: Key('chip_4k'), label: '4K', highlighted: true),
                  EvTvChip(key: Key('chip_dv'), label: '杜比视界', highlighted: true),
                  EvTvKeyCap(key: Key('cap_pp'), label: '▶❚❚'),
                  EvTvKeyCap(key: Key('cap_right'), label: '▶'),
                  EvTvKeyCap(key: Key('cap_left'), label: '◀'),
                  EvTvKeyCap(key: Key('cap_up'), label: '▲'),
                  EvTvKeyCap(key: Key('cap_down'), label: '▼'),
                  EvTvKeyCap(key: Key('cap_lr'), label: '◀ ▶'),
                  EvTvKeyCap(key: Key('cap_ud'), label: '▲ ▼'),
                  EvTvKeyCap(key: Key('cap_down_back'), label: '▼ / 返回'),
                  EvTvKeyCap(key: Key('cap_ok'), label: 'OK'),
                ],
              ),
              SizedBox(height: 24),
              EvTvPersonCard(key: Key('person_bale'), name: 'Christian Bale', role: '布鲁斯·韦恩', autofocus: true),
            ],
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();

    // Chips must shrink to content width instead of expanding to Wrap's 1050 maxWidth.
    final chip1080 = tester.getRect(find.byKey(const Key('chip_1080p')));
    final chip51 = tester.getRect(find.byKey(const Key('chip_51')));
    final chip4k = tester.getRect(find.byKey(const Key('chip_4k')));
    final chipDv = tester.getRect(find.byKey(const Key('chip_dv')));
    expect(chip1080.width, lessThan(220));
    expect(chip51.width, lessThan(160));
    expect(chip4k.width, lessThan(160));
    expect(chipDv.width, lessThan(220));
    expect(chip1080.top, closeTo(chip51.top, 4.0));
    expect(chip51.top, closeTo(chip4k.top, 4.0));
    expect(chip4k.top, closeTo(chipDv.top, 4.0));

    // EvTvKeyCap renders monochrome vector glyphs for ▶❚❚, ▶, ◀, ▲, ▼, ◀ ▶, ▲ ▼, ▼ / 返回 instead of Unicode emoji text.
    expect(find.byKey(const Key('ev_tv_keycap_play_pause_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_right_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_left_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_up_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_down_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_lr_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_ud_glyph')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_keycap_down_back_glyph')), findsOneWidget);
    expect(find.text('▶❚❚'), findsNothing);
    expect(find.text('▶'), findsNothing);
    expect(find.text('◀'), findsNothing);
    expect(find.text('▲'), findsNothing);
    expect(find.text('▼'), findsNothing);
    expect(find.text('◀ ▶'), findsNothing);
    expect(find.text('▲ ▼'), findsNothing);
    expect(find.text('▼ / 返回'), findsNothing);
    expect(find.text('OK'), findsOneWidget);
    expect(tester.getRect(find.byKey(const Key('cap_pp'))).width, lessThan(120));
    expect(tester.getRect(find.byKey(const Key('cap_right'))).width, lessThan(80));
    expect(tester.getRect(find.byKey(const Key('cap_lr'))).width, lessThan(100));
    expect(tester.getRect(find.byKey(const Key('cap_ud'))).width, lessThan(100));

    // EvTvPersonCard circle uses opaque theme.cardBg so white ringShadows don't bleed through.
    final circleContainer = tester.widget<Container>(
      find.descendant(of: find.byKey(const Key('person_bale')), matching: find.byType(Container)),
    );
    final dec = circleContainer.decoration! as BoxDecoration;
    expect(dec.color, EvTheme.cinema.cardBg);
    expect((dec.color!.a * 255).round(), 255);
    expect(dec.boxShadow, isNotNull);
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

  testWidgets('Visual polish: field stays 1.0x & hides unfocused keyboard icon, Paper ClearLogo gets dark shadow, primary progress contrast, offline avatar fallback', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final field1Node = FocusNode(debugLabel: 'vf_1'), field2Node = FocusNode(debugLabel: 'vf_2');
    addTearDown(() { field1Node.dispose(); field2Node.dispose(); });
    final logoRef = SpyArtworkRef('white_clearlogo');
    final brokenAvatar = FailingArtworkRef('offline_avatar');

    // 1. Cinema theme: primary progress bar contrast + ClearLogo without paper shadow + voice field focus scale 1.0 & keyboard icon visibility
    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvTvLogoOrTitle(logo: logoRef, title: '鬼武者', maxWidthDu: 500, maxHeightDu: 140, titleStyle: EvTheme.cinema.displayStyle(44)),
        EvTvButton.primary(key: const Key('cinema_pri_btn'), label: '继续播放', progress: 0.45, onPressed: () {}),
        EvTvVoiceTextField(key: const Key('vf_focused'), label: '服务器地址', focusNode: field1Node, autofocus: true),
        EvTvVoiceTextField(key: const Key('vf_unfocused'), label: '共享名', focusNode: field2Node),
        EvTvUserAvatar(key: const Key('offline_ava'), designDiameter: 50, avatar: brokenAvatar, profileId: 'sfw'),
      ]),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_logo_paper_shadow')), findsNothing);
    expect(tester.widget<Positioned>(find.byKey(const Key('ev_tv_button_progress'))).height, closeTo(4.0, 1e-6));
    expect(tester.widget<ColoredBox>(find.byKey(const Key('ev_tv_button_progress_track'))).color, const Color(0x28000000));
    expect(tester.widget<ColoredBox>(find.byKey(const Key('ev_tv_button_progress_fill'))).color, EvTheme.cinema.priFg.withValues(alpha: 0.78));

    final focusedFieldScale = tester.widget<AnimatedScale>(
      find.descendant(of: find.byKey(const Key('vf_focused')), matching: find.byType(AnimatedScale)),
    );
    expect(focusedFieldScale.scale, closeTo(1.0, 1e-6));
    expect(find.descendant(of: find.byKey(const Key('vf_focused')), matching: find.byKey(const Key('ev_tv_voice_keyboard_btn'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('vf_unfocused')), matching: find.byKey(const Key('ev_tv_voice_keyboard_btn'))), findsNothing);

    // Offline avatar fails cleanly to default face icon without broken image residue.
    expect(find.descendant(of: find.byKey(const Key('offline_ava')), matching: find.byKey(const Key('ev_tv_avatar_fallback_icon'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('offline_ava')), matching: find.byType(Image)), findsNothing);

    // 2. Paper theme: ClearLogo wrapped with dark drop-shadow for contrast on light paper, and primary button fill uses priFg @ 0.78.
    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.paper,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvTvLogoOrTitle(logo: logoRef, title: '拯救地球', maxWidthDu: 500, maxHeightDu: 140, titleStyle: EvTheme.paper.displayStyle(44)),
        EvTvButton.primary(key: const Key('paper_pri_btn'), label: '继续播放', progress: 0.45, onPressed: () {}),
      ]),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_logo_paper_shadow')), findsOneWidget);
    expect(tester.widget<ColoredBox>(find.byKey(const Key('ev_tv_button_progress_fill'))).color, EvTheme.paper.priFg.withValues(alpha: 0.78));
  });

  testWidgets('EvTvArtwork shows themed title placeholder when missing layers, loading, or deferred', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final pendingRef = _PendingArtworkRef('slow_poster');
    final scrollCtrl = EvTvHoldScrollController();
    addTearDown(scrollCtrl.dispose);

    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: EvTvHoldScrollScope(
        controller: scrollCtrl,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          EvTvCard.poster(
            key: const Key('missing_art_card'),
            artwork: const ArtworkPlan(layers: [], fallbackTitle: '无图电影'),
            designWidth: 170,
            designHeight: 255,
          ),
          EvTvCard.poster(
            key: const Key('loading_art_card'),
            artwork: ArtworkPlan(
              layers: [ArtworkLayer(source: pendingRef)],
              fallbackTitle: '加载中电影',
            ),
            designWidth: 170,
            designHeight: 255,
          ),
        ]),
      ),
    )));
    await tester.pump();

    // Missing Primary image shows fallback title on themed color background.
    expect(find.descendant(of: find.byKey(const Key('missing_art_card')), matching: find.byKey(const ValueKey('ev_tv_artwork_fallback'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('missing_art_card')), matching: find.text('无图电影')), findsOneWidget);

    // In-flight image (frame == null) shows the exact same title placeholder while loading.
    expect(find.descendant(of: find.byKey(const Key('loading_art_card')), matching: find.byKey(const ValueKey('ev_tv_artwork_loading'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('loading_art_card')), matching: find.text('加载中电影')), findsOneWidget);
  });
}

class _PendingArtworkRef implements ArtworkRef {
  _PendingArtworkRef(this.id) : cacheKey = 'tv_pending_$id';
  @override final String id, cacheKey;
  @override ImageProvider<Object> get image => _PendingImageProvider(cacheKey);
  @override ImageProvider<Object> imageForWidth(int maxWidth) => _PendingImageProvider('$cacheKey@$maxWidth');
  @override double? get aspectRatio => 2 / 3;
  @override int? get width => 400;
  @override int? get height => 600;
}

class _PendingImageProvider extends ImageProvider<_PendingImageProvider> {
  const _PendingImageProvider(this.id);
  final String id;
  @override
  Future<_PendingImageProvider> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_PendingImageProvider key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
  @override
  bool operator ==(Object other) => other is _PendingImageProvider && other.id == id;
  @override
  int get hashCode => id.hashCode;
}
