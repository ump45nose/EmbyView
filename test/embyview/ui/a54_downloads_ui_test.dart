import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_page.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/home/ev_hero.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/quicklook/ev_quicklook.dart';
import 'package:moonfin/embyview/ui/shell/ev_side_rail.dart';
import 'package:moonfin/embyview/ui/shell/ev_top_bar.dart';

const _gb = 1024 * 1024 * 1024;

class _FakeDownloadsPort extends ChangeNotifier implements EvDownloadsPort {
  _FakeDownloadsPort({
    this.usedBytes = 0,
    this.limitMb = 40 * 1024,
    this.categoryBytes = const {},
    this.active = const [],
    this.completed = const [],
    this.offline = false,
    this.pendingSyncCount = 0,
    this.removeWatchedHours = 24,
    this.supportsWifiOnly = false,
  });

  @override
  int usedBytes;
  @override
  int limitMb;
  @override
  int get limitBytes => limitMb * 1024 * 1024;
  @override
  Map<DownloadCategory, int> categoryBytes;
  @override
  List<PhoneDownloadedEntry> active;
  @override
  List<PhoneDownloadGroup> completed;
  @override
  bool offline;
  @override
  int pendingSyncCount;
  @override
  int removeWatchedHours;
  @override
  bool supportsWifiOnly;

  final List<String> pausedIds = [];
  final List<String> resumedIds = [];
  final List<String> retriedIds = [];
  final List<String> deletedIds = [];
  final List<String> downloadedIds = [];
  final List<String> openedIds = [];
  int clearWatchedCalls = 0;

  @override
  bool get hasActiveTransfer => active.any(
        (e) =>
            e.status == PhoneDownloadStatus.downloading ||
            e.status == PhoneDownloadStatus.queued ||
            e.status == PhoneDownloadStatus.waitingWifi,
      );

  @override
  double get activeProgress {
    final running = active
        .where((e) => e.status == PhoneDownloadStatus.downloading)
        .toList();
    if (running.isEmpty) return 0.0;
    return running.fold<double>(0.0, (s, e) => s + e.progress) / running.length;
  }

  @override
  int get watchedBytes => completed
      .expand((g) => g.entries)
      .where((e) => e.watched && !e.pendingSync)
      .fold<int>(0, (s, e) => s + e.bytes);

  @override
  PhoneDownloadedEntry? statusFor(String itemId) => [
        ...active,
        ...completed.expand((g) => g.entries),
      ].where((e) => e.itemId == itemId).firstOrNull;

  @override
  Future<DownloadResult> download(PlayTarget target) async {
    downloadedIds.add(target.itemId);
    active = [
      ...active,
      PhoneDownloadedEntry(
        itemId: target.itemId,
        title: '测试影片',
        category: DownloadCategory.movie,
        status: PhoneDownloadStatus.downloading,
        bytes: (_gb * 0.4).round(),
        totalBytes: (_gb * 2.0).round(),
        progress: 0.2,
        bytesPerSecond: 38 * 1024 * 1024,
      ),
    ];
    notifyListeners();
    return DownloadResult.queued;
  }

  void completeItem(String itemId, {int bytes = 2 * _gb}) {
    final entry = active.where((e) => e.itemId == itemId).firstOrNull;
    active = active.where((e) => e.itemId != itemId).toList();
    completed = [
      ...completed,
      PhoneDownloadGroup(itemId, entry?.title ?? '测试影片', [
        PhoneDownloadedEntry(
          itemId: itemId,
          title: entry?.title ?? '测试影片',
          category: DownloadCategory.movie,
          status: PhoneDownloadStatus.complete,
          bytes: bytes,
          totalBytes: bytes,
          progress: 1.0,
        ),
      ]),
    ];
    notifyListeners();
  }

  @override
  Future<void> pause(String itemId) async {
    pausedIds.add(itemId);
    notifyListeners();
  }

  @override
  Future<void> resume(String itemId) async {
    resumedIds.add(itemId);
    notifyListeners();
  }

  @override
  Future<void> retry(String itemId) async {
    retriedIds.add(itemId);
    notifyListeners();
  }

  @override
  Future<void> delete(String itemId) async {
    deletedIds.add(itemId);
    active = active.where((e) => e.itemId != itemId).toList();
    completed = [
      for (final g in completed)
        if (g.entries.where((e) => e.itemId != itemId).isNotEmpty)
          PhoneDownloadGroup(
            g.id,
            g.title,
            g.entries.where((e) => e.itemId != itemId).toList(),
            seriesPosterPath: g.seriesPosterPath,
          ),
    ];
    notifyListeners();
  }

  @override
  Future<int> clearWatched() async {
    clearWatchedCalls++;
    var count = 0;
    final nextGroups = <PhoneDownloadGroup>[];
    for (final g in completed) {
      final keep = g.entries.where((e) => !(e.watched && !e.pendingSync)).toList();
      count += g.entries.length - keep.length;
      if (keep.isNotEmpty) {
        nextGroups.add(PhoneDownloadGroup(g.id, g.title, keep));
      }
    }
    completed = nextGroups;
    notifyListeners();
    return count;
  }

  @override
  Future<PlayTarget?> openDownloaded(String itemId) async {
    openedIds.add(itemId);
    return PlayTarget(itemId: itemId);
  }
}

class _FakeHost implements EmbyViewHost {
  _FakeHost({required bool supportsDownloads})
      : _snap = EmbyViewHostSnapshot(supportsDownloads: supportsDownloads);

  final EmbyViewHostSnapshot _snap;
  @override
  EmbyViewHostSnapshot get snapshot => _snap;
  @override
  Stream<EmbyViewHostSnapshot> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: AccountProfile(id: 'u1', displayName: '测试'),
        profiles: [AccountProfile(id: 'u1', displayName: '测试')],
        sessionId: 'a54',
      );
  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeData implements EmbyViewData {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayback implements EmbyViewPlayback {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

EmbyViewServices _makeServices({bool supportsDownloads = true}) => EmbyViewServices(
      accounts: _FakeAccounts(),
      data: _FakeData(),
      playback: _FakePlayback(),
      preferences: _FakePrefs(),
      host: _FakeHost(supportsDownloads: supportsDownloads),
    );

_FakeDownloadsPort _sampleDefaultPort({
  bool offline = false,
  bool storageFull = false,
}) {
  final now = DateTime(2026, 12, 15, 12);
  return _FakeDownloadsPort(
    usedBytes: (11.8 * _gb).round(),
    limitMb: 40 * 1024,
    offline: offline,
    pendingSyncCount: offline ? 2 : 0,
    categoryBytes: {
      DownloadCategory.series: (2.1 * _gb).round(),
      DownloadCategory.movie: (9.1 * _gb).round(),
      DownloadCategory.anime: (0.6 * _gb).round(),
    },
    active: [
      PhoneDownloadedEntry(
        itemId: 'act-1',
        title: '王者天下 第 9 集',
        seriesId: 's-king',
        seriesTitle: '王者天下',
        seasonNumber: 1,
        episodeNumber: 9,
        category: DownloadCategory.anime,
        status: PhoneDownloadStatus.downloading,
        bytes: (0.68 * _gb).round(),
        totalBytes: (1.3 * _gb).round(),
        bytesPerSecond: 38 * 1024 * 1024,
        progress: 0.52,
      ),
      PhoneDownloadedEntry(
        itemId: 'act-2',
        title: '绝命毒师 第 5 集',
        seriesId: 's-bb',
        seriesTitle: '绝命毒师',
        seasonNumber: 3,
        episodeNumber: 5,
        category: DownloadCategory.series,
        status: storageFull
            ? PhoneDownloadStatus.failed
            : PhoneDownloadStatus.queued,
        bytes: 0,
        totalBytes: (2.1 * _gb).round(),
        shortfallBytes: storageFull ? (1.1 * _gb).round() : null,
        error: storageFull ? '空间不足' : null,
      ),
    ],
    completed: [
      PhoneDownloadGroup('s-pe', '地球脉动 3', [
        PhoneDownloadedEntry(
          itemId: 'pe-5',
          title: '海岸',
          seriesId: 's-pe',
          seriesTitle: '地球脉动 3',
          seasonNumber: 3,
          episodeNumber: 5,
          category: DownloadCategory.series,
          status: PhoneDownloadStatus.complete,
          bytes: (0.7 * _gb).round(),
          totalBytes: (0.7 * _gb).round(),
          progress: 1.0,
        ),
        PhoneDownloadedEntry(
          itemId: 'pe-6',
          title: '海洋',
          seriesId: 's-pe',
          seriesTitle: '地球脉动 3',
          seasonNumber: 3,
          episodeNumber: 6,
          category: DownloadCategory.series,
          status: PhoneDownloadStatus.complete,
          bytes: (0.7 * _gb).round(),
          totalBytes: (0.7 * _gb).round(),
          progress: 1.0,
        ),
        PhoneDownloadedEntry(
          itemId: 'pe-7',
          title: '沙漠与草原',
          seriesId: 's-pe',
          seriesTitle: '地球脉动 3',
          seasonNumber: 3,
          episodeNumber: 7,
          category: DownloadCategory.series,
          status: PhoneDownloadStatus.complete,
          bytes: (0.7 * _gb).round(),
          totalBytes: (0.7 * _gb).round(),
          progress: 1.0,
        ),
      ]),
      PhoneDownloadGroup('m-tdk', '蝙蝠侠：黑暗骑士', [
        PhoneDownloadedEntry(
          itemId: 'm-tdk',
          title: '蝙蝠侠：黑暗骑士',
          category: DownloadCategory.movie,
          status: PhoneDownloadStatus.complete,
          bytes: (3.4 * _gb).round(),
          totalBytes: (3.4 * _gb).round(),
          progress: 1.0,
          watched: true,
          deleteAt: now.add(const Duration(days: 1)),
        ),
      ]),
    ],
  );
}

Widget _wrap({
  required Widget child,
  ThemeMode themeMode = ThemeMode.cinema,
  EvSizeClass sizeClass = EvSizeClass.desk,
  Size viewport = const Size(1440, 900),
  EmbyViewServices? services,
  EvStageController? stage,
  EvShellController? shell,
}) {
  final svc = services ?? _makeServices();
  final st = stage ?? EvStageController();
  final sh = shell ?? EvShellController();
  final im = Immersion(services: svc);
  final bg = themeMode == ThemeMode.paper ? EvTheme.paper.bg : EvTheme.cinema.bg;
  return MediaQuery(
    data: MediaQueryData(size: viewport),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvThemeScope(
        themeMode: themeMode,
        child: EvScaleScope(
          sizeClass: sizeClass,
          child: EvFocusRoot(
            child: EvScope(
              services: svc,
              stage: st,
              immersion: im,
              shell: sh,
              child: ColoredBox(color: bg, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() {
    evDownloadsPortOverride = null;
  });

  group('A5-4 下载页三态、清理已看完与多集展开', () {
    testWidgets('默认态显示容量条、正在下载、已下载、清理已看完，且无 Wi-Fi 选项并清空背景剧照', (tester) async {
      final port = _sampleDefaultPort();
      final stage = EvStageController()
        ..setMode(EvStageMode.hero)
        ..setBaseBackdrop(const ArtworkPlan(fallbackTitle: 'prev'));
      var settingsOpened = false;

      await tester.pumpWidget(
        _wrap(
          stage: stage,
          child: EvDownloadsPage(
            port: port,
            now: DateTime(2026, 12, 15, 12),
            onOpenSettings: () => settingsOpened = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 进页清空上一页背景剧照
      expect(stage.mode, EvStageMode.ambient);

      // 容量与分色图例
      expect(find.text('11.8'), findsOneWidget);
      expect(find.text('/ 40 GB'), findsOneWidget);
      expect(find.textContaining('剧集'), findsOneWidget);
      expect(find.textContaining('电影'), findsOneWidget);
      expect(find.textContaining('番剧'), findsOneWidget);

      // 正在下载与排队中
      expect(find.text('王者天下'), findsOneWidget);
      expect(find.text('52%　38 MB/s'), findsOneWidget);
      expect(find.text('排队中'), findsOneWidget);

      // 已下载与看完标签、清理按钮
      expect(find.text('地球脉动 3'), findsOneWidget);
      expect(find.text('3 集 · S3E5–E7 · 2.1 GB'), findsOneWidget);
      expect(find.text('看完 · 明天删'), findsOneWidget);
      expect(find.text('清理已看完 · 3.4 GB'), findsOneWidget);

      // 桌面无 Wi-Fi 选项
      expect(find.textContaining('Wi-Fi'), findsNothing);

      // 点击设置齿轮
      await tester.tap(find.byKey(const Key('ev_downloads_settings_btn')));
      await tester.pump();
      expect(settingsOpened, isTrue);

      // 点击清理已看完
      await tester.tap(find.byKey(const Key('ev_downloads_clear_watched_btn')));
      await tester.pumpAndSettle();
      expect(port.clearWatchedCalls, 1);
      expect(find.text('蝙蝠侠：黑暗骑士'), findsNothing);
    });

    testWidgets('离线态显示离线与待回写提示，任务显示已暂停 · 等网络', (tester) async {
      final port = _sampleDefaultPort(offline: true);
      await tester.pumpWidget(
        _wrap(
          child: EvDownloadsPage(
            port: port,
            now: DateTime(2026, 12, 15, 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_downloads_status_note')), findsOneWidget);
      expect(find.text('离线中'), findsOneWidget);
      expect(find.textContaining('2 条观看进度待同步'), findsOneWidget);
      expect(find.text('已暂停 · 等网络'), findsNWidgets(2));
    });

    testWidgets('空间不足态显示差额与重试钮，点击触发 retry', (tester) async {
      final port = _sampleDefaultPort(storageFull: true);
      await tester.pumpWidget(
        _wrap(
          child: EvDownloadsPage(
            port: port,
            now: DateTime(2026, 12, 15, 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('空间不足 · 差 1.1 GB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_dl_retry_act-2')));
      await tester.pump();
      expect(port.retriedIds, ['act-2']);
    });

    testWidgets('多集展开到单集，每集可播放和删除', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final port = _sampleDefaultPort();
      PlayTarget? played;
      await tester.pumpWidget(
        _wrap(
          child: EvDownloadsPage(
            port: port,
            now: DateTime(2026, 12, 15, 12),
            onPlayTarget: (t, _) => played = t,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_dl_episodes_s-pe')), findsNothing);
      await tester.tap(find.byKey(const Key('ev_dl_expand_s-pe')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_dl_episodes_s-pe')), findsOneWidget);
      expect(find.text('S3E5'), findsOneWidget);
      expect(find.text('海岸'), findsOneWidget);
      expect(find.text('S3E7'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_dl_ep_play_pe-6')));
      await tester.pumpAndSettle();
      expect(played?.itemId, 'pe-6');

      await tester.tap(find.byKey(const Key('ev_dl_ep_delete_pe-7')));
      await tester.pumpAndSettle();
      expect(port.deletedIds, ['pe-7']);
      expect(find.text('S3E7'), findsNothing);
    });

    testWidgets('大屏档 1920x1080 最小字号 >= 28', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final port = _sampleDefaultPort(offline: true);
      await tester.pumpWidget(
        _wrap(
          sizeClass: EvSizeClass.big,
          viewport: const Size(1920, 1080),
          child: EvDownloadsPage(
            port: port,
            initialExpandedGroupId: 's-pe',
            now: DateTime(2026, 12, 15, 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      double minFont = double.infinity;
      String minText = '';
      void visit(RenderObject obj) {
        if (obj is RenderParagraph) {
          final text = obj.text.toPlainText().trim();
          final size = obj.text.style?.fontSize;
          if (text.isNotEmpty && size != null && size < minFont) {
            minFont = size;
            minText = text;
          }
        }
        obj.visitChildren(visit);
      }

      visit(tester.renderObject(find.byType(EvDownloadsPage)));
      expect(
        minFont,
        greaterThanOrEqualTo(28.0),
        reason: '大屏最小字号 $minFont ($minText) 小于 28',
      );
    });
  });

  group('A5-4 入口进度环与电视隐藏全部下载入口', () {
    testWidgets('正在下载时左栏与右上角下载钮显示外圈进度环', (tester) async {
      final nav = NavLogic(zones: const [
        ZoneTile(id: 'z-movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 10, unit: '部'),
      ])
        ..setDownloadActivity(active: true);

      await tester.pumpWidget(
        _wrap(
          child: Stack(
            children: [
              EvSideRail(
                navLogic: nav,
                showDownloads: true,
                downloadProgress: 0.52,
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: EvTopBar(
                  showDownloads: true,
                  downloading: true,
                  downloadProgress: 0.52,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('ev_rail_row_downloads')), findsOneWidget);
      expect(find.byKey(const Key('ev_rail_downloads_ring')), findsOneWidget);
      expect(find.byKey(const Key('ev_topbar_downloads')), findsOneWidget);
      expect(find.byKey(const Key('ev_topbar_downloads_ring')), findsOneWidget);
    });

    testWidgets('supportsDownloads == false 时左栏、右上角、大图、一瞥全部隐藏下载入口且左栏焦点跳过不落空',
        (tester) async {
      final tvServices = _makeServices(supportsDownloads: false);
      final nav = NavLogic(zones: const [
        ZoneTile(id: 'z-movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 10, unit: '部'),
      ]);
      final zoneRowIdx = nav.state.rows.indexWhere((r) => r.kind == NavRowKind.zone);

      final ql = EvQuickLookController();

      await tester.pumpWidget(
        _wrap(
          services: tvServices,
          child: EvQuickLookHost(
            controller: ql,
            child: Stack(
              children: [
                EvHero(
                  active: const HomeRecommendation(
                    reason: RecommendationReason.daily,
                    card: MediaCard(
                      id: 'm1',
                      kind: MediaKind.movie,
                      title: '星际穿越',
                    ),
                  ),
                ),
                EvSideRail(
                  navLogic: nav,
                  showDownloads: false,
                ),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: EvTopBar(showDownloads: false),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      nav.expandRail();
      nav.focusRailRow(zoneRowIdx);
      await tester.pumpAndSettle();

      // 左栏、右上角、大图均无下载入口
      expect(find.byKey(const Key('ev_rail_row_downloads')), findsNothing);
      expect(find.byKey(const Key('ev_topbar_downloads')), findsNothing);
      expect(find.byType(EvDownloadButton), findsNothing);

      // 左栏在最后一个分区行按 ↓ 直接跳到头像行，不落到隐藏的 downloads 行
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(nav.state.rows[nav.state.focusedRow].kind, NavRowKind.avatar);

      // 再按 ↑ 直接回到分区行
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(nav.state.rows[nav.state.focusedRow].kind, NavRowKind.zone);

      // 打开一瞥也不显示 ⬇
      ql.open(
        const EvQuickLookTarget(
          card: MediaCard(id: 'm1', kind: MediaKind.movie, title: '星际穿越'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_quicklook_actions')), findsOneWidget);
      expect(find.byType(EvDownloadButton), findsNothing);
    });
  });

  group('A5-4 ⬇ 状态机接真实下载状态且焦点不丢', () {
    testWidgets('EvHero ⬇ 接真实下载端口：启动下载 -> 下载中 -> 已下载 -> 二次确认删除且保持焦点',
        (tester) async {
      final port = _FakeDownloadsPort();
      evDownloadsPortOverride = port;
      var openedDownloads = false;
      final shell = EvShellController()
        ..onOpenDownloads = () => openedDownloads = true;

      await tester.pumpWidget(
        _wrap(
          shell: shell,
          child: const EvHero(
            active: HomeRecommendation(
              reason: RecommendationReason.daily,
              card: MediaCard(
                id: 'm-real',
                kind: MediaKind.movie,
                title: '盗梦空间',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dlFinder = find.byType(EvDownloadButton);
      expect(dlFinder, findsOneWidget);
      expect(tester.widget<EvDownloadButton>(dlFinder).phase, EvDownloadPhase.idle);

      // 点击开始下载
      await tester.tap(dlFinder);
      await tester.pump();
      expect(port.downloadedIds, ['m-real']);
      expect(
        tester.widget<EvDownloadButton>(dlFinder).phase,
        EvDownloadPhase.downloading,
      );

      // 下载中点击打开下载页
      await tester.tap(dlFinder);
      await tester.pump();
      expect(openedDownloads, isTrue);

      // 下载完成变已下载绿态
      port.completeItem('m-real');
      await tester.pump();
      expect(
        tester.widget<EvDownloadButton>(dlFinder).phase,
        EvDownloadPhase.downloaded,
      );

      // 聚焦到 ⬇，按第一次 Enter 进入 armedDelete，焦点不丢
      final dlFocus = tester.widget<EvDownloadButton>(dlFinder).focusNode!;
      dlFocus.requestFocus();
      await tester.pump();
      expect(dlFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(dlFocus.hasFocus, isTrue);
      expect(find.byType(EvTrashGlyph), findsOneWidget);

      // 3 秒内再按一次 Enter 确认删除
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(port.deletedIds, ['m-real']);
      expect(tester.widget<EvDownloadButton>(dlFinder).phase, EvDownloadPhase.idle);
    });
  });

  group('R4 Mac 下载页修复（4a / 4b / 4e）', () {
    testWidgets('4a: 进度推进时显示的百分比与顶部占用同步更新', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final port = _FakeDownloadsPort(
        usedBytes: 0,
        limitMb: 40 * 1024,
        categoryBytes: const {},
        active: [
          PhoneDownloadedEntry(
            itemId: 'mv-1',
            title: '星际穿越',
            category: DownloadCategory.movie,
            status: PhoneDownloadStatus.downloading,
            bytes: 0,
            totalBytes: 4 * _gb,
            bytesPerSecond: 74 * 1024 * 1024,
            progress: 0.0,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(child: EvDownloadsPage(port: port)),
      );
      await tester.pumpAndSettle();
      expect(find.text('0%　74 MB/s'), findsOneWidget);
      expect(find.text('0.0'), findsOneWidget);

      port.usedBytes = (1.68 * _gb).round();
      port.categoryBytes = {DownloadCategory.movie: (1.68 * _gb).round()};
      port.active = [
        PhoneDownloadedEntry(
          itemId: 'mv-1',
          title: '星际穿越',
          category: DownloadCategory.movie,
          status: PhoneDownloadStatus.downloading,
          bytes: (1.68 * _gb).round(),
          totalBytes: 4 * _gb,
          bytesPerSecond: 74 * 1024 * 1024,
          progress: 0.42,
        ),
      ];
      port.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('42%　74 MB/s'), findsOneWidget);
      expect(find.text('1.7'), findsOneWidget);

      port.usedBytes = (3.4 * _gb).round();
      port.categoryBytes = {DownloadCategory.movie: (3.4 * _gb).round()};
      port.active = [
        PhoneDownloadedEntry(
          itemId: 'mv-1',
          title: '星际穿越',
          category: DownloadCategory.movie,
          status: PhoneDownloadStatus.downloading,
          bytes: (3.4 * _gb).round(),
          totalBytes: 4 * _gb,
          bytesPerSecond: 74 * 1024 * 1024,
          progress: 0.85,
        ),
      ];
      port.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('85%　74 MB/s'), findsOneWidget);
      expect(find.text('3.4'), findsOneWidget);
    });

    testWidgets('4b: 空间不足和超长报错限一行省略号，不溢出且重试/取消按钮始终可见', (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final longErr = '下载失败 · ${'这是一段非常长的错误说明文字用于验证单行省略号截断不会把右侧按钮顶出屏幕' * 3}';
      final port = _FakeDownloadsPort(
        active: [
          PhoneDownloadedEntry(
            itemId: 'shortfall-1',
            title: '沙丘 2',
            category: DownloadCategory.movie,
            status: PhoneDownloadStatus.failed,
            bytes: 0,
            totalBytes: 8 * _gb,
            shortfallBytes: (2.4 * _gb).round(),
          ),
          PhoneDownloadedEntry(
            itemId: 'long-err-1',
            title: '奥本海默',
            category: DownloadCategory.movie,
            status: PhoneDownloadStatus.failed,
            bytes: 0,
            totalBytes: 6 * _gb,
            error: longErr,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(
          viewport: const Size(960, 720),
          child: EvDownloadsPage(port: port),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('空间不足 · 差 2.4 GB'), findsOneWidget);
      final longErrText = tester.widget<Text>(find.text(longErr));
      expect(longErrText.maxLines, 1);
      expect(longErrText.overflow, TextOverflow.ellipsis);

      // 右侧重试和取消按钮都在视口内且可点击
      final retryFinder = find.byKey(const Key('ev_dl_retry_long-err-1'));
      final cancelFinder = find.byKey(const Key('ev_dl_cancel_long-err-1'));
      expect(retryFinder, findsOneWidget);
      expect(cancelFinder, findsOneWidget);
      expect(tester.getRect(retryFinder).right, lessThanOrEqualTo(960));
      expect(tester.getRect(cancelFinder).right, lessThanOrEqualTo(960));

      await tester.tap(retryFinder);
      await tester.pump();
      expect(port.retriedIds, ['long-err-1']);
    });

    testWidgets('4e: 迁移失败和普通失败均显示中文原因（一行省略号）与重试按钮并调用 retry', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const migrationMsg = '旧版下载仍在进行，请等它停止后再重试';
      const normalFailMsg = '下载失败 · 服务器出错，请稍后重试';
      final port = _FakeDownloadsPort(
        active: [
          const PhoneDownloadedEntry(
            itemId: 'mig-1',
            title: '千与千寻',
            category: DownloadCategory.anime,
            status: PhoneDownloadStatus.failed,
            migrationFailed: true,
            bytes: 0,
            totalBytes: 3 * _gb,
            error: migrationMsg,
          ),
          const PhoneDownloadedEntry(
            itemId: 'fail-1',
            title: '盗梦空间',
            category: DownloadCategory.movie,
            status: PhoneDownloadStatus.failed,
            bytes: 0,
            totalBytes: 4 * _gb,
            error: normalFailMsg,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrap(
          viewport: const Size(1280, 800),
          child: EvDownloadsPage(port: port),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final migText = tester.widget<Text>(find.text(migrationMsg));
      expect(migText.maxLines, 1);
      expect(migText.overflow, TextOverflow.ellipsis);
      final failText = tester.widget<Text>(find.text(normalFailMsg));
      expect(failText.maxLines, 1);
      expect(failText.overflow, TextOverflow.ellipsis);
      expect(migText.style?.fontSize, failText.style?.fontSize);

      await tester.tap(find.byKey(const Key('ev_dl_retry_mig-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_dl_retry_fail-1')));
      await tester.pump();
      expect(port.retriedIds, ['mig-1', 'fail-1']);
    });
  });
}
