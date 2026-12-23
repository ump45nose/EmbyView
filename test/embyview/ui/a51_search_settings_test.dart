import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/search/ev_search_page.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_page.dart';

class _MemPrefs implements EmbyViewPreferences {
  _MemPrefs({
    LocalPreferences? initial,
    Set<SecretKind> secrets = const {SecretKind.openAi},
  }) : _current = initial ?? const LocalPreferences(),
       _secrets = {...secrets};

  LocalPreferences _current;
  final Set<SecretKind> _secrets;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => Set.unmodifiable(_secrets);

  @override
  Future<void> setSecret(SecretKind kind, String? value) async {
    if (value == null || value.trim().isEmpty) {
      _secrets.remove(kind);
    } else {
      _secrets.add(kind);
    }
  }

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => _current.mediaFolder;

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemAccounts implements EmbyViewAccounts {
  _MemAccounts()
      : _snap = const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: AccountProfile(id: 'u1', displayName: '测试用户'),
          profiles: [AccountProfile(id: 'u1', displayName: '测试用户')],
          sessionId: 'a51-test',
          serverName: '测试 NAS',
          serverAddress: 'http://nas.local:8096',
        );
  final AccountSnapshot _snap;
  final _changes = StreamController<AccountSnapshot>.broadcast();

  @override
  AccountSnapshot get snapshot => _snap;
  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSearchData implements EmbyViewData {
  _FakeSearchData(this._catalog);
  final List<({MediaCard card, String initials, String libName})> _catalog;
  final List<String> queries = [];

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async => SearchLanding(
    recentTerms: const ['绝命毒师', '盗梦空间'],
    shelves: [
      HomeShelf(
        id: 'hot',
        title: '大家都在看',
        items: [for (final c in _catalog) c.card],
        total: _catalog.length,
      ),
    ],
  );

  @override
  Future<SearchResults> search(
    String text, {
    String? zoneId,
    int offset = 0,
    int limit = 20,
  }) async {
    final term = text.trim();
    queries.add(term);
    final upper = term.toUpperCase();
    final hits = _catalog
        .where(
          (e) =>
              e.card.title.contains(term) || e.initials.startsWith(upper),
        )
        .toList();
    if (hits.isEmpty) return const SearchResults();
    final best = hits.first.card;
    final groups = <String, List<MediaCard>>{};
    final names = <String, String>{};
    for (final h in hits) {
      final libId = h.card.libraryId ?? 'tv';
      groups.putIfAbsent(libId, () => []).add(h.card);
      names[libId] = h.libName;
    }
    return SearchResults(
      bestMatch: best,
      groups: [
        for (final entry in groups.entries)
          SearchGroup(
            libraryId: entry.key,
            name: names[entry.key]!,
            items: entry.value,
            total: entry.value.length,
          ),
      ],
      total: hits.length,
    );
  }

  @override
  Future<void> recordSearchTerm(String term) async {}

  @override
  Future<List<ZoneTile>> zones() async => const [];

  Future<ZoneFacets> zoneFacets() async => const ZoneFacets();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaCard _card(String id, String title, {String lib = 'tv'}) => MediaCard(
  id: id,
  kind: MediaKind.series,
  libraryId: lib,
  title: title,
  year: 2008,
  score: 9.5,
  genres: const ['犯罪', '剧情'],
  overview: '$title 简介',
  art: CardArtwork(
    poster: ArtworkPlan(fallbackTitle: title),
    stage: ArtworkPlan(fallbackTitle: title),
  ),
);

double _minVisibleFontSize(WidgetTester tester) {
  var minSize = double.infinity;
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.style?.fontSize ?? w.textSpan?.style?.fontSize;
    final text = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (text.trim().isEmpty || s == null) continue;
    if (s < minSize) minSize = s;
  }
  return minSize;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('A5-1 搜索（大屏软键盘、语音落焦、精简语义）', () {
    testWidgets('大屏进页焦点在语音钮、隐藏键盘提示、26字母+⌫软键盘首字母找片且不显示数量', (
      tester,
    ) async {
      final prefs = _MemPrefs(
        initial: const LocalPreferences(uiSize: UiSizePreference.big),
      );
      final accounts = _MemAccounts();
      final data = _FakeSearchData([
        (card: _card('s1', '绝命毒师', lib: 'tv'), initials: 'JMDS', libName: '剧集'),
        (card: _card('m1', '盗梦空间', lib: 'movie'), initials: 'DMKJ', libName: '电影'),
      ]);
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'a51-test',
        data: data,
      );
      final shell = EvShellController();
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);

      addTearDown(() async {
        immersion.dispose();
        shell.dispose();
        stage.dispose();
        await prefs.close();
        await accounts.close();
      });

      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: EvScaleScope(
                sizeClass: EvSizeClass.big,
                child: EvFocusRoot(
                  child: EvScope(
                    services: services,
                    shell: shell,
                    stage: stage,
                    immersion: immersion,
                    child: const EvSearchPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. 进页焦点在语音按钮，不在输入框，不显示 ⌘K 命令提示
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_search_mic');
      expect(find.byKey(const Key('ev_search_mic')), findsOneWidget);
      expect(find.byKey(const Key('ev_search_palette_kbd')), findsNothing);
      expect(find.byKey(const Key('ev_search_soft_keyboard')), findsOneWidget);

      // 2. 完整 26 个字母 + ⌫
      for (final ch in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) {
        expect(find.byKey(Key('ev_search_key_$ch')), findsOneWidget);
      }
      expect(find.byKey(const Key('ev_search_key_bksp')), findsOneWidget);

      // 大屏 1920 画布最小字号 >= 28
      expect(_minVisibleFontSize(tester), greaterThanOrEqualTo(28.0));

      // 3. 首字母组合 J M D -> 命中《绝命毒师》，且结果分组不显示数量
      await tester.tap(find.byKey(const Key('ev_search_key_J')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_search_key_M')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_search_key_D')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const Key('ev_search_initials_display')))
            .data,
        'JMD',
      );
      expect(find.byKey(const Key('ev_search_top_match')), findsOneWidget);
      expect(find.byKey(const Key('ev_search_group_tv')), findsOneWidget);
      // 分组标题「剧集」旁不显示数量 "1"
      expect(find.text('1'), findsNothing);

      // 4. 点 ⌫ 逐字删除回首页
      await tester.tap(find.byKey(const Key('ev_search_key_bksp')));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('ev_search_initials_display')))
            .data,
        'JM',
      );
      await tester.tap(find.byKey(const Key('ev_search_key_bksp')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_search_key_bksp')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_search_landing')), findsOneWidget);
    });
  });

  group('A5-1 设置（界面尺寸、连接测试五态、焦点不跨行、下载与关于）', () {
    testWidgets('U6 外观页界面尺寸切换立即生效，phone 档隐藏', (tester) async {
      final prefs = _MemPrefs(
        initial: const LocalPreferences(uiSize: UiSizePreference.desk),
      );
      final accounts = _MemAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'a51-u6',
      );
      final shell = EvShellController();
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);
      addTearDown(() async {
        immersion.dispose();
        shell.dispose();
        stage.dispose();
        await prefs.close();
        await accounts.close();
      });

      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late BuildContext capturedCtx;
      await tester.pumpWidget(
        StreamBuilder<LocalPreferences>(
          stream: prefs.changes,
          initialData: prefs.current,
          builder: (_, snap) {
            final sizeClass = EvSizeClass.resolve(
              snap.data?.uiSize,
              platform: TargetPlatform.macOS,
            );
            return Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(1920, 1080)),
                child: EvThemeScope(
                  themeMode: ThemeMode.cinema,
                  child: EvScaleScope(
                    sizeClass: sizeClass,
                    child: EvFocusRoot(
                      child: EvScope(
                        services: services,
                        shell: shell,
                        stage: stage,
                        immersion: immersion,
                        child: Builder(
                          builder: (ctx) {
                            capturedCtx = ctx;
                            return const EvSettingsPage(
                              initialSection: EvSettingsSection.look,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(EvScale.of(capturedCtx).isBig, isFalse);
      await tester.tap(find.byKey(const Key('ev_ui_size_big')));
      await tester.pumpAndSettle();
      expect(prefs.current.uiSize, UiSizePreference.big);
      expect(EvScale.of(capturedCtx).isBig, isTrue);
      expect(_minVisibleFontSize(tester), greaterThanOrEqualTo(28.0));

      await tester.ensureVisible(find.byKey(const Key('ev_ui_size_desk')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_ui_size_desk')));
      await tester.pumpAndSettle();
      expect(prefs.current.uiSize, UiSizePreference.desk);
      expect(EvScale.of(capturedCtx).isBig, isFalse);
    });

    testWidgets('AI 字幕翻译服务连接测试覆盖五种结果、无密钥禁用与改地址清旧结果', (
      tester,
    ) async {
      final prefs = _MemPrefs(
        initial: const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4.1-mini',
        ),
        secrets: const {},
      );
      final accounts = _MemAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'a51-ai',
      );
      final shell = EvShellController();
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);

      late Future<http.Response> Function(http.Request req) handler;
      final mockClient = MockClient((req) => handler(req));
      final logic = SettingsLogic(
        services: services,
        readTranslationKey: (_) async => 'sk-test-dummy',
        httpClient: mockClient,
        translationTestTimeout: const Duration(milliseconds: 80),
      );

      addTearDown(() async {
        logic.dispose();
        mockClient.close();
        immersion.dispose();
        shell.dispose();
        stage.dispose();
        await prefs.close();
        await accounts.close();
      });

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: EvScaleScope(
                sizeClass: EvSizeClass.desk,
                child: EvFocusRoot(
                  child: EvScope(
                    services: services,
                    shell: shell,
                    stage: stage,
                    immersion: immersion,
                    child: EvSettingsPage(
                      initialSection: EvSettingsSection.ai,
                      logic: logic,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 0. 没填密钥时按钮不可点
      final disabledBtn = tester.widget<EvButton>(
        find.byKey(const Key('ev_ai_translation_test_btn')),
      );
      expect(disabledBtn.onPressed, isNull);
      expect(find.text('先填写翻译密钥'), findsOneWidget);

      // 配置密钥并刷新
      await prefs.setSecret(SecretKind.openAi, 'sk-test-dummy');
      await logic.refreshSecrets();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EvButton>(find.byKey(const Key('ev_ai_translation_test_btn')))
            .onPressed,
        isNotNull,
      );

      // 1. 测试中 + 2. 可用（模型名、用时、原文和译文）
      final gate = Completer<http.Response>();
      handler = (req) => gate.future;
      await tester.tap(find.byKey(const Key('ev_ai_translation_test_btn')));
      await tester.pump();
      expect(find.text('测试中'), findsOneWidget);
      expect(find.text('测试中…'), findsOneWidget);

      gate.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '你什么都不懂，琼恩·雪诺。'},
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('可用'), findsOneWidget);
      expect(find.textContaining('gpt-4.1-mini 可用'), findsOneWidget);
      expect(find.text('You know nothing, Jon Snow.'), findsOneWidget);
      expect(find.text('你什么都不懂，琼恩·雪诺。'), findsOneWidget);

      // 改了模型输入框 -> 清掉旧结果
      await tester.enterText(
        find.byKey(const Key('ev_ai_translation_model')),
        'unknown-model',
      );
      await tester.pump();
      expect(logic.state.translationTest, isNull);
      expect(find.byKey(const Key('ev_ai_test_status')), findsNothing);

      // 3. 没有这个模型（列出可用模型，点一个填进模型框）
      handler = (req) async {
        if (req.url.path.endsWith('/models')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'gpt-5.4-mini'},
                {'id': 'deepseek-chat'},
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'error': {'code': 'model_not_found', 'message': 'Model not found'},
          }),
          404,
        );
      };
      await tester.tap(find.byKey(const Key('ev_ai_translation_test_btn')));
      await tester.pumpAndSettle();
      expect(find.text('没有这个模型'), findsOneWidget);
      expect(find.byKey(const Key('ev_ai_test_model_gpt-5.4-mini')), findsOneWidget);

      // 4. 密钥无效（401）
      handler = (_) async => http.Response('{"error":"unauthorized"}', 401);
      await tester.tap(find.byKey(const Key('ev_ai_translation_test_btn')));
      await tester.pumpAndSettle();
      expect(find.text('密钥无效'), findsOneWidget);
      expect(find.textContaining('不对，请重新填写'), findsOneWidget);

      // 5. 连不上（SocketException / 超时）
      handler = (_) async => throw const SocketException('unreachable');
      await tester.tap(find.byKey(const Key('ev_ai_translation_test_btn')));
      await tester.pumpAndSettle();
      expect(find.text('连不上'), findsOneWidget);
      expect(find.textContaining('10 秒没有回应'), findsOneWidget);
    });

    testWidgets('设置焦点 ↓ 不跨行乱跳，且下载与关于页符合规范', (tester) async {
      final prefs = _MemPrefs();
      final accounts = _MemAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'a51-focus',
      );
      final shell = EvShellController();
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);
      addTearDown(() async {
        immersion.dispose();
        shell.dispose();
        stage.dispose();
        await prefs.close();
        await accounts.close();
      });

      // 屏保两行只在大屏出现。
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              child: EvScaleScope(
                sizeClass: EvSizeClass.big,
                child: EvFocusRoot(
                  child: EvScope(
                    services: services,
                    shell: shell,
                    stage: stage,
                    immersion: immersion,
                    child: const EvSettingsPage(
                      initialSection: EvSettingsSection.look,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 聚焦最左「影院」主题卡，连续按 ↓ 必须依次经过：界面尺寸 -> 首页顺序 -> 启用片库屏保开关 -> 屏保等待时间
      final cinemaFinder = find.descendant(
        of: find.byKey(const Key('ev_theme_card_cinema')),
        matching: find.byType(MouseRegion),
      );
      Focus.of(tester.element(cinemaFinder)).requestFocus();
      await tester.pump();

      bool isFocusedInside(Key key) {
        final primary = FocusManager.instance.primaryFocus;
        final ctx = primary?.context;
        if (ctx == null) return false;
        return find
            .descendant(of: find.byKey(key), matching: find.byWidget(ctx.widget))
            .evaluate()
            .isNotEmpty;
      }

      // 第 1 次 ↓ -> 毛玻璃开关行（位于「主题」组之后）
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        isFocusedInside(const Key('ev_toggle_glass_blur')),
        isTrue,
        reason: '第 1 次 ↓ 应落到毛玻璃开关行',
      );

      // 第 2 次 ↓ -> 界面尺寸行（桌面或大屏按钮）
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        isFocusedInside(const Key('ev_ui_size_desk')) ||
            isFocusedInside(const Key('ev_ui_size_big')),
        isTrue,
        reason: '第 2 次 ↓ 应落到界面尺寸行',
      );

      // 第 2 次 ↓ -> 首页顺序行
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        isFocusedInside(const Key('ev_shelf_sort_added')) ||
            isFocusedInside(const Key('ev_shelf_sort_score')) ||
            isFocusedInside(const Key('ev_shelf_sort_title')),
        isTrue,
        reason: '第 2 次 ↓ 应落到首页顺序行',
      );

      // 第 3 次 ↓ -> 启用片库屏保开关（即使之前在最左「最近添加」选项上，也绝不跳过开关行！）
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        isFocusedInside(const Key('ev_toggle_screensaver')),
        isTrue,
        reason: '第 3 次 ↓ 不得跳过启用片库屏保开关行',
      );

      // 第 4 次 ↓ -> 屏保等待时间行
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        isFocusedInside(const Key('ev_screensaver_delay_1m')) ||
            isFocusedInside(const Key('ev_screensaver_delay_3m')) ||
            isFocusedInside(const Key('ev_screensaver_delay_5m')) ||
            isFocusedInside(const Key('ev_screensaver_delay_10m')) ||
            isFocusedInside(const Key('ev_screensaver_delay_15m')),
        isTrue,
        reason: '第 4 次 ↓ 应落到屏保等待时间行',
      );

      // 切到下载页：有空间上限和看完自动删除，没有手机专有两项
      await tester.tap(find.byKey(const Key('ev_settings_nav_downloads')));
      await tester.pumpAndSettle();
      expect(find.text('空间上限'), findsOneWidget);
      expect(find.text('看完自动删除'), findsOneWidget);
      expect(find.text('只用 Wi-Fi 下载'), findsNothing);
      expect(find.text('移动网络播放'), findsNothing);

      // 切到关于页：有版本号、基于 Moonfin 3.1.1 与规格标志署名
      await tester.ensureVisible(find.byKey(const Key('ev_settings_nav_about')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_settings_nav_about')));
      await tester.pumpAndSettle();
      expect(find.textContaining('基于 Moonfin 3.1.1'), findsOneWidget);
      expect(find.textContaining('HDR10+'), findsOneWidget);
      expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
      expect(find.textContaining('Samsung'), findsOneWidget);
      expect(find.textContaining('Dolby'), findsOneWidget);
      expect(find.textContaining('公有领域'), findsOneWidget);
    });
  });
}
