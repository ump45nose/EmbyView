import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

class _SwitchableAccounts extends FakeTvAccounts {
  _SwitchableAccounts({
    required AccountSnapshot initial,
    this.passwordRequiredFor = const {},
    this.validPasswords = const {},
  }) : _snap = initial,
       super(initial: initial);

  AccountSnapshot _snap;
  final Set<String> passwordRequiredFor;
  final Map<String, String> validPasswords;
  final List<({String id, String? password})> switchCalls = [];
  final _snapCtrl = StreamController<AccountSnapshot>.broadcast(sync: true);

  @override
  AccountSnapshot get snapshot => _snap;

  @override
  Stream<AccountSnapshot> get changes => _snapCtrl.stream;

  void emitSnapshot(AccountSnapshot next) {
    _snap = next;
    _snapCtrl.add(next);
  }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    switchCalls.add((id: profileId, password: password));
    if (passwordRequiredFor.contains(profileId)) {
      if (password == null || password.isEmpty) {
        throw const EmbyViewFailure('需要密码', code: 'password_required');
      }
      if (validPasswords[profileId] != password) {
        throw const EmbyViewFailure('密码不正确，请重试', code: 'invalid_credentials');
      }
    }
    final nextProfile = _snap.profiles.where((p) => p.id == profileId).firstOrNull;
    if (nextProfile != null) {
      emitSnapshot(AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: nextProfile,
        profiles: _snap.profiles,
        serverName: _snap.serverName,
        serverAddress: _snap.serverAddress,
        connection: _snap.connection,
        sessionId: 'sess_${nextProfile.id}',
      ));
    }
  }

  @override
  Future<void> close() async {
    await _snapCtrl.close();
    await super.close();
  }
}

class _FakeLearning extends Fake implements EmbyViewLearning {
  _FakeLearning(this._vocab);

  List<VocabEntry> _vocab;
  final _ctrl = StreamController<List<VocabEntry>>.broadcast(sync: true);

  @override
  List<VocabEntry> get vocab => _vocab;

  @override
  Stream<List<VocabEntry>> get vocabChanges => _ctrl.stream;

  @override
  Future<void> load() async {}

  void emit(List<VocabEntry> next) {
    _vocab = next;
    _ctrl.add(next);
  }

  @override
  Future<void> close() => _ctrl.close();
}

VocabEntry _sampleVocab(String id, String word) => VocabEntry(
  id: id,
  word: word,
  kind: VocabKind.word,
  meaning: '释义',
  sentenceForeign: 'Example $word.',
  itemId: 'm1',
  itemTitle: 'Sample',
  timestamp: const Duration(minutes: 1),
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

void main() {
  testWidgets(
    'C2.1 D-pad only: Home card -> TopBar -> Avatar Menu -> Settings -> Back restores original card; Back at Home does not exit',
    (tester) async {
      configureTvTestViewport(tester);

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

      // Move from home -> movie -> tv -> search -> avatar
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, isNotNull);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_avatar_menu')), findsOneWidget);
      expect(idle.snapshot.blockers, contains(IdleBlock.modal));

      // Menu order (no saved profiles): 切换用户(0) -> 生词本(1) -> 外观(2) -> 分区(3) -> 设置(4)
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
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
    configureTvTestViewport(tester);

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
    expect(find.text('影院'), findsOneWidget);

    // 当前账号(0) -> 切换用户(1) -> 生词本(2) -> 外观(3)
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);
    expect(isPaper, isTrue);
    expect(find.text('纸面'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.automatic);
    expect(isPaper, isTrue);
    expect(find.text('昼夜自动'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.cinema);
    expect(isPaper, isFalse);
    expect(find.text('影院'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_avatar_menu')), findsNothing);
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_shell_avatar');
  });

  testWidgets('C2.1.1 Centered TopBar: 3 NavigationStyles, no EmbyView brand, active vs Paper deep-ink focus', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper, navigation: NavigationStyle.icon));
    final accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: accounts.snapshot.sessionId, data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (ctx, _) => Center(child: EvTvButton.primary(label: '去顶栏', autofocus: true, onPressed: EvTvScope.of(ctx).requestTopBarFocus)),
      ),
    )));
    await tester.pumpAndSettle();

    // No legacy EmbyView brand text in top bar.
    expect(find.text('EmbyView'), findsNothing);

    // NavigationStyle.icon: active tab ('home') label visible, inactive ('movie') label collapsed (opacity 0), icons visible.
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_home'))).opacity, 1.0);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_movie'))).opacity, 0.0);
    expect(find.byKey(const Key('ev_tv_tab_icon_home')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_tab_icon_movie')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_tab_icon_search')), findsOneWidget);

    // Focus TopBar -> move to inactive 'movie' tab -> Paper focus bg #141413 + fg #FAF9F5 + tooltip shown.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_movie');
    expect(find.byKey(const Key('ev_tv_tab_tip_movie')), findsOneWidget);

    final moviePill = tester.widget<AnimatedContainer>(find.byKey(const Key('ev_tv_tab_pill_movie')));
    final movieDec = moviePill.decoration! as BoxDecoration;
    expect(movieDec.color, const Color(0xFF141413));
    expect(movieDec.boxShadow, isNotEmpty);
    final homePill = tester.widget<AnimatedContainer>(find.byKey(const Key('ev_tv_tab_pill_home')));
    final homeDec = homePill.decoration! as BoxDecoration;
    expect(homeDec.color, isNot(const Color(0xFF141413)));
    expect(homeDec.boxShadow, isNull);
    expectTvMinFont(tester);

    // Switch to NavigationStyle.iconAndText -> all labels & icons visible, no tooltip.
    await prefs.update(prefs.current.copyWith(navigation: NavigationStyle.iconAndText));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_home'))).opacity, 1.0);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_movie'))).opacity, 1.0);
    expect(find.byKey(const Key('ev_tv_tab_icon_movie')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_tab_tip_movie')), findsNothing);
    expectTvMinFont(tester);

    // Switch to NavigationStyle.text -> all labels visible, icons hidden.
    await prefs.update(prefs.current.copyWith(navigation: NavigationStyle.text));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_home'))).opacity, 1.0);
    expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_tv_tab_label_opacity_movie'))).opacity, 1.0);
    expect(find.byKey(const Key('ev_tv_tab_icon_home')), findsNothing);
    expect(find.byKey(const Key('ev_tv_tab_icon_movie')), findsNothing);
    expectTvMinFont(tester);
  });

  testWidgets('C2.1.2 Zone tab opens EvTvZoneRoute, right page actions & left back button join TopBar focus chain', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    final browseNode = FocusNode(debugLabel: 'zone_action_browse');
    final randomNode = FocusNode(debugLabel: 'zone_action_random');
    final searchNode = FocusNode(debugLabel: 'zone_action_search');
    final zoneContentNode = FocusNode(debugLabel: 'zone_content_btn');
    addTearDown(() async {
      browseNode.dispose(); randomNode.dispose(); searchNode.dispose(); zoneContentNode.dispose();
      nav.dispose(); await prefs.close(); await accounts.close(); await idle.close();
    });

    var randomPressed = 0;
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: accounts.snapshot.sessionId, data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (ctx, _) => Center(child: EvTvButton.primary(label: '去顶栏', autofocus: true, onPressed: EvTvScope.of(ctx).requestTopBarFocus)),
        zone: (ctx, r) {
          final scope = EvTvScope.of(ctx);
          final layerId = scope.nav.currentEntry.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (scope.nav.currentEntry.id == layerId && scope.nav.currentTopBarActions.isEmpty) {
              scope.nav.setTopBarActions(
                layerId,
                [
                  EvTvButton.secondary(
                    key: const Key('zone_btn_all'),
                    focusNode: browseNode,
                    icon: EvIcons.grid,
                    label: '浏览全部',
                    onPressed: () => scope.nav.push(EvTvWallRoute(
                      (scope: WallScope.zone(r.zoneId), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
                      zoneId: r.zoneId,
                      title: r.title,
                    )),
                  ),
                  EvTvButton.secondary(
                    key: const Key('zone_btn_random'),
                    focusNode: randomNode,
                    icon: EvIcons.shuffle,
                    label: '随便看看',
                    onPressed: () => randomPressed++,
                  ),
                  EvTvButton.secondary(
                    key: const Key('zone_btn_search'),
                    focusNode: searchNode,
                    icon: EvIcons.search,
                    label: '搜索',
                    onPressed: () => scope.nav.push(EvTvSearchRoute(zoneId: r.zoneId)),
                  ),
                ],
                focusNodes: [browseNode, randomNode, searchNode],
              );
            }
          });
          return Center(child: EvTvButton.primary(
            key: const Key('zone_content_primary'),
            focusNode: zoneContentNode,
            autofocus: true,
            label: '分区内容 ${r.title ?? r.zoneId}',
            onPressed: scope.requestTopBarFocus,
          ));
        },
        wall: (_, r) => Center(child: Text('海报墙:${r.title}', key: const Key('wall_marker'))),
        search: (_, r) => Center(child: Text('搜索:${r.zoneId}', key: const Key('search_marker'))),
      ),
    )));
    await tester.pumpAndSettle();

    // At root Home, left back button is hidden.
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsNothing);

    // Focus TopBar -> move right to 'movie' -> select -> opens EvTvZoneRoute('movie').
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(nav.current, isA<EvTvZoneRoute>());
    expect((nav.current as EvTvZoneRoute).zoneId, 'movie');
    expect(nav.current.routeKey, 'tv_zone:movie');
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsOneWidget);
    expect(find.byKey(const Key('zone_btn_all')), findsOneWidget);
    expect(find.byKey(const Key('zone_btn_random')), findsOneWidget);
    expect(find.byKey(const Key('zone_btn_search')), findsOneWidget);

    // Focus TopBar -> starts on active tab 'movie'. Move left to home -> left to back button.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_movie');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_home');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_topbar_back');

    // Move right across home -> movie -> tv -> search -> browseAll -> random -> searchAction -> avatar.
    final expectedLabels = [
      'ev_tv_tab_home',
      'ev_tv_tab_movie',
      'ev_tv_tab_tv',
      'ev_tv_tab_search',
      'zone_action_browse',
      'zone_action_random',
      'zone_action_search',
      'ev_tv_shell_avatar',
    ];
    for (final expected in expectedLabels) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, expected);
    }

    // Move left back to '随便看看' and press OK.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'zone_action_random');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(randomPressed, 1);

    // Press Down from TopBar -> falls into zone content.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(zoneContentNode.hasFocus, isTrue);

    // Press OK on '浏览全部' -> opens EvTvWallRoute; pressing left back button pops back to Zone.
    browseNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvWallRoute>());
    expect(find.byKey(const Key('wall_marker')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsOneWidget);

    tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).focusBackButton();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvZoneRoute>());
  });

  testWidgets('C2.1.3 TopBar hides when scrolling down and re-expands on requestTopBarFocus', (tester) async {
    configureTvTestViewport(tester);

    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.paper));
    final accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_hide', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (ctx, _) => Center(child: EvTvButton.primary(
          label: '内容项',
          autofocus: true,
          onPressed: () {},
          onKeyEvent: (_, e) {
            if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.up) {
              EvTvScope.of(ctx).requestTopBarFocus();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
        )),
      ),
    )));
    await tester.pumpAndSettle();

    expect(nav.topBarHidden, isFalse);
    expect(find.byType(EvTvTopBar), findsOneWidget);

    nav.setTopBarHidden(true);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isTrue);
    expect(find.byType(EvTvTopBar), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(nav.topBarHidden, isFalse);
    expect(find.byType(EvTvTopBar), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_tab_home');
  });

  testWidgets('C2.1.4 AvatarMenu: server status, saved profiles quick-switch with password prompt, vocab count, zones, settings, signOut', (tester) async {
    configureTvTestViewport(tester);

    const p1 = AccountProfile(id: 'alice', displayName: 'Alice');
    const p2 = AccountProfile(id: 'bob', displayName: 'Bob');
    const p3 = AccountProfile(id: 'carol', displayName: 'Carol');
    final accounts = _SwitchableAccounts(
      initial: const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: p1,
        profiles: [p1, p2, p3],
        serverName: '家里的 Emby',
        serverAddress: 'http://nas.local:8096',
        connection: ConnectionState.connected,
        sessionId: 'sess_alice',
      ),
      passwordRequiredFor: const {'carol'},
      validPasswords: const {'carol': 'secret'},
    );
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final learning = _FakeLearning([_sampleVocab('v1', 'ephemeral'), _sampleVocab('v2', 'ubiquitous')]);
    final data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async {
      nav.dispose();
      await prefs.close();
      await accounts.close();
      await learning.close();
      await idle.close();
    });

    final services = EmbyViewServices(
      preferences: prefs,
      accounts: accounts,
      learning: learning,
      sessionId: 'sess_alice',
      data: data,
      idle: idle,
    );

    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (ctx, _) => Center(child: EvTvButton.primary(label: '首页', autofocus: true, onPressed: EvTvScope.of(ctx).requestTopBarFocus)),
        vocab: (_, _) => const Center(child: Text('生词本页面', key: Key('vocab_page_marker'))),
        settings: (_, r) => Center(child: Text('设置:${r.initialSection ?? "default"}', key: const Key('settings_section_marker'))),
      ),
    )));
    await tester.pumpAndSettle();

    // Open avatar menu directly via TopBar state.
    tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).focusAvatar();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // Verify server header & connection status.
    expect(find.text('家里的 Emby'), findsOneWidget);
    expect(find.text('nas.local:8096 · 已连接'), findsOneWidget);

    // Emit disconnected & unknown states to verify formatting.
    accounts.emitSnapshot(const AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: p1,
      profiles: [p1, p2, p3],
      serverName: '家里的 Emby',
      serverAddress: 'http://nas.local:8096',
      connection: ConnectionState.disconnected,
      sessionId: 'sess_alice',
    ));
    await tester.pump();
    expect(find.text('nas.local:8096 · 已断开'), findsOneWidget);

    accounts.emitSnapshot(const AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: p1,
      profiles: [p1, p2, p3],
      serverName: '',
      serverAddress: '',
      connection: ConnectionState.unknown,
      sessionId: 'sess_alice',
    ));
    await tester.pump();
    expect(find.text('Emby 服务器'), findsOneWidget);
    expect(find.text('未连接'), findsOneWidget);

    // Verify saved profiles & current checkmark & vocab count.
    expect(find.byKey(const Key('ev_tv_menu_profile_alice')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_menu_profile_check_alice')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_menu_profile_bob')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_menu_profile_check_bob')), findsNothing);
    expect(find.byKey(const Key('ev_tv_menu_vocab')), findsOneWidget);
    expect(find.text('2 词'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_menu_zones')), findsOneWidget);
    expectTvMinFont(tester);

    // Tap Bob (no password) -> calls switchTo('bob') and closes menu.
    await tester.tap(find.byKey(const Key('ev_tv_menu_profile_bob')));
    await tester.pumpAndSettle();
    expect(accounts.switchCalls.last.id, 'bob');
    expect(find.byKey(const Key('ev_tv_avatar_menu')), findsNothing);

    // Re-open menu -> tap Carol (requires password) -> opens password modal.
    tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).focusAvatar();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ev_tv_menu_profile_carol')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_menu_password_modal')), findsOneWidget);
    expectTvMinFont(tester);

    // Cancel password modal -> returns to menu.
    await tester.tap(find.byKey(const Key('ev_tv_menu_password_cancel_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_menu_password_modal')), findsNothing);
    expect(find.byKey(const Key('ev_tv_avatar_menu')), findsOneWidget);

    // Tap '生词本' -> pushes EvTvVocabRoute.
    await tester.tap(find.byKey(const Key('ev_tv_menu_vocab')));
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvVocabRoute>());
    expect(nav.current.routeKey, 'tv_vocab');
    expect(find.byKey(const Key('vocab_page_marker')), findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();

    // Re-open menu -> tap '分区' -> pushes EvTvSettingsRoute(initialSection: 'zones').
    tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).focusAvatar();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_menu_zones')));
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvSettingsRoute>());
    expect((nav.current as EvTvSettingsRoute).initialSection, 'zones');
    expect(find.text('设置:zones'), findsOneWidget);
  });

  testWidgets('C2.1.5 Dual-theme expectTvMinFont on shell states, connection banner, top bar, and avatar menu', (tester) async {
    configureTvTestViewport(tester);

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = FakeTvPreferences(LocalPreferences(theme: mode));
      final accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_${mode.name}', data: data, idle: idle);

      await tester.pumpWidget(_tvApp(EvTvShellHost(
        services: services,
        slots: EvTvShellSlots(
          home: (_, _) => EvTvErrorCard(
            title: '加载失败',
            description: '无法连接 Emby 服务器，请检查网络。',
            meta: '状态码 503',
            onPrimaryAction: () {},
            secondaryActionLabel: '切换服务器',
            onSecondaryAction: () {},
          ),
          themeCapsule: (_, node) => EvTvThemeCapsule(focusNode: node, label: '主题曲 · 盗梦空间'),
        ),
      )));
      await tester.pumpAndSettle();

      accounts.emitNotice(const ConnectionNoticeEvent.offline(serverName: '家里 Emby', triedAddressCount: 2));
      await tester.pump();
      expectTvMinFont(tester);

      // Open avatar menu and verify min font in both themes.
      tester.state<EvTvTopBarState>(find.byType(EvTvTopBar)).focusAvatar();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expectTvMinFont(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await prefs.close();
      await accounts.close();
      await idle.close();
    }
  });

  testWidgets('EvTvAppHost registers b03-zone-anime QA preset and routes to matching anime zone', (tester) async {
    configureTvTestViewport(tester);
    addTearDown(EvTvQa.resetForTest);

    final prefs = FakeTvPreferences();
    final accounts = FakeTvAccounts();
    final data = FakeTvData(zones: const [
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 10, unit: '部'),
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 20, unit: '部'),
    ]);
    final idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: accounts.snapshot.sessionId, data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvAppHost(
      services: services,
      navController: nav,
      zoneBuilder: (_, r) => Center(child: Text('Zone:${r.zoneId}:${r.title}', key: const Key('qa_zone_marker'))),
    )));
    await tester.pumpAndSettle();

    final preset = EvTvQa.pagePresetFor('b03-zone-anime');
    expect(preset, isNotNull);

    final run = EvTvQaRun(
      runId: 1,
      launch: const EvTvQaLaunch(caseId: 'b03-zone-anime', theme: ThemeMode.cinema),
      spec: EvTvQa.caseFor('b03-zone-anime')!,
    );
    preset!(run);
    await tester.pumpAndSettle();

    expect(nav.current, isA<EvTvZoneRoute>());
    expect((nav.current as EvTvZoneRoute).zoneId, 'anime');
    expect(find.text('Zone:anime:番剧'), findsOneWidget);
  });

  testWidgets('Screensaver consumes first wake key, restores focus; connection banner does not block focus', (tester) async {
    configureTvTestViewport(tester);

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
    configureTvTestViewport(tester);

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
    configureTvTestViewport(tester);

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

  testWidgets('EvTvSettingsRoute and EvTvVocabRoute show TopBar without active tab highlight', (tester) async {
    configureTvTestViewport(tester);

    expect(const EvTvSettingsRoute().showsTopBar, isTrue);
    expect(const EvTvSettingsRoute().topTabId, isNull);
    expect(const EvTvVocabRoute().showsTopBar, isTrue);
    expect(const EvTvVocabRoute().topTabId, isNull);
    expect(const EvTvUsersRoute().showsTopBar, isFalse);
    expect(const EvTvLoginRoute().showsTopBar, isFalse);
    expect(const EvTvDetailRoute('m1').showsTopBar, isFalse);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_tb', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services,
      navController: nav,
      slots: EvTvShellSlots(
        home: (_, _) => const Center(child: Text('HOME')),
        settings: (_, _) => const Center(child: Text('SETTINGS')),
        vocab: (_, _) => const Center(child: Text('VOCAB')),
      ),
    )));
    await tester.pumpAndSettle();

    nav.push(const EvTvSettingsRoute());
    await tester.pumpAndSettle();
    expect(find.byType(EvTvTopBar), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsOneWidget);

    nav.push(const EvTvVocabRoute());
    await tester.pumpAndSettle();
    expect(find.byType(EvTvTopBar), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsOneWidget);
  });

  testWidgets('EvTvAppHost registers b15-saver visual QA preset and clears saver on next case or normal launch', (tester) async {
    configureTvTestViewport(tester);
    addTearDown(EvTvQa.resetForTest);

    final prefs = FakeTvPreferences(), accounts = FakeTvAccounts(), data = FakeTvData(), idle = FakeTvIdle();
    final nav = EvTvNavController(idle: idle);
    addTearDown(() async { nav.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_saver_qa', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvAppHost(services: services, navController: nav)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_screensaver_overlay')), findsNothing);
    final preset = EvTvQa.pagePresetFor('b15-saver');
    expect(preset, isNotNull);

    final saverRun = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b15-saver', theme: ThemeMode.cinema));
    expect(saverRun, isNotNull);
    preset!(saverRun!);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('ev_tv_screensaver_overlay')), findsOneWidget);

    // Switching to another QA case clears screensaver automatically.
    EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b01-home-cinema', theme: ThemeMode.cinema));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('ev_tv_screensaver_overlay')), findsNothing);

    // Re-activating b15-saver then calling handleNormalLaunch also clears it.
    final saverRun2 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b15-saver', theme: ThemeMode.cinema))!;
    preset(saverRun2);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_screensaver_overlay')), findsOneWidget);

    EvTvQa.handleNormalLaunch();
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_screensaver_overlay')), findsNothing);
  });
}
