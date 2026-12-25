import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_mapping.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_page.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_mapping.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_view.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_wifi_ask_sheet.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_panels.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

int _gb(double v) => (v * 1024 * 1024 * 1024).round();
int _mb(double v) => (v * 1024 * 1024).round();

class _FakeDownloadsPort extends ChangeNotifier implements PhoneDownloadsPort {
  _FakeDownloadsPort({
    this.offline = false,
    this.usedBytes = 0,
    this.limitMb = 40 * 1024,
    this.deviceFreeBytes,
    this.zoneBytes = const {},
    this.active = const [],
    this.completed = const [],
    this.removeWatchedHours = -1,
    this.wifiOnly = true,
  });

  @override
  bool offline;
  @override
  int usedBytes;
  @override
  int limitMb;
  @override
  int? deviceFreeBytes;
  @override
  int get limitBytes => limitMb * 1024 * 1024;
  @override
  Map<PhoneStorageZone, int> zoneBytes;
  @override
  List<PhoneDownloadEntryRecord> active;
  @override
  List<PhoneDownloadGroupRecord> completed;
  @override
  int removeWatchedHours;
  @override
  bool wifiOnly;

  @override
  int get pendingSyncCount => completed
      .expand((g) => g.entries)
      .where((e) => e.pendingSync)
      .length;

  final List<String> pausedIds = [];
  final List<String> resumedIds = [];
  final List<String> retriedIds = [];
  final List<String> deletedIds = [];
  final List<String> openedIds = [];
  final List<String> downloadedIds = [];
  final List<String> wifiQueuedIds = [];
  final List<String> callLog = [];
  final Set<String> missingIds = {};

  void emit() => notifyListeners();

  @override
  Future<DownloadResult> download(PlayTarget target) async {
    downloadedIds.add(target.itemId);
    callLog.add('download:${target.itemId}');
    return DownloadResult.queued;
  }

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async {
    wifiQueuedIds.add(target.itemId);
    callLog.add('enqueueWhenWifi:${target.itemId}');
    return DownloadResult.waitingWifi;
  }

  @override
  Future<void> pause(String itemId) async {
    pausedIds.add(itemId);
  }

  @override
  Future<void> resume(String itemId) async {
    resumedIds.add(itemId);
  }

  @override
  Future<void> retry(String itemId) async {
    retriedIds.add(itemId);
  }

  @override
  Future<void> delete(String itemId) async {
    deletedIds.add(itemId);
    callLog.add('delete:${itemId}');
    active = active.where((e) => e.itemId != itemId).toList();
    completed = completed
        .map(
          (g) => PhoneDownloadGroupRecord(
            id: g.id,
            title: g.title,
            entries: g.entries.where((e) => e.itemId != itemId).toList(),
          ),
        )
        .where((g) => g.entries.isNotEmpty)
        .toList();
    notifyListeners();
  }

  int clearWatchedCalls = 0;

  @override
  Future<int> clearWatched() async {
    clearWatchedCalls++;
    final ids = [
      for (final g in completed)
        for (final e in g.entries)
          if (e.deleteAt != null) e.itemId,
    ];
    for (final id in ids) {
      await delete(id);
    }
    return ids.length;
  }

  @override
  Future<PlayTarget?> openDownloaded(String itemId) async {
    openedIds.add(itemId);
    if (missingIds.contains(itemId)) return null;
    for (final g in completed) {
      for (final e in g.entries) {
        if (e.itemId == itemId) {
          return PlayTarget(
            itemId: itemId,
            startAt: e.position,
            seriesId: e.seriesId,
            episodeNumber: e.episodeNumber,
          );
        }
      }
    }
    return null;
  }

  @override
  Future<void> setRemoveWatchedHours(int hours) async {
    removeWatchedHours = hours;
    notifyListeners();
  }

  @override
  Future<void> setLimitMb(int mb) async {
    limitMb = mb;
    notifyListeners();
  }

  @override
  Future<void> setWifiOnly(bool enabled) async {
    wifiOnly = enabled;
    notifyListeners();
  }
}

class _RecordingDownloadQueue implements PhoneDownloadQueue {
  final List<PlayTarget> enqueued = [];

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async {
    enqueued.add(target);
    return DownloadResult.waitingWifi;
  }
}

Widget _wrapPhone(Widget child, {Size size = const Size(390, 844)}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(size: size, devicePixelRatio: 2.0),
      child: EvThemeScope(
        themeMode: ThemeMode.cinema,
        child: SizedBox(width: size.width, height: size.height, child: child),
      ),
    ),
  );
}

void main() {
  testWidgets('downloads without an overlay passes back to the shell', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final menu = EvMenuChannel.instance;
    var backs = 0;
    final root = menu.registerHandler((action, _) {
      if (action != EvMenuAction.back) return false;
      backs++;
      return true;
    });
    addTearDown(() => menu.unregisterHandler(root));
    final port = _FakeDownloadsPort();
    await tester.pumpWidget(_wrapPhone(PhoneDownloadsView(port: port)));
    await tester.pumpAndSettle();
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    expect(backs, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    expect(backs, 2);
    port.dispose();
  });

  group('C5.5 下载页状态、操作与离线面板', () {
    testWidgets('空状态、默认状态、离线状态随逻辑状态切换', (tester) async {
      final port = _FakeDownloadsPort();
      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadsView(
            port: port,
            now: () => DateTime(2026, 12, 7, 12),
          ),
        ),
      );

      // 1. Empty state
      expect(find.text('还没有下载'), findsOneWidget);
      expect(find.text('0 / 40 GB'), findsOneWidget);
      expect(find.text('去片库'), findsOneWidget);
      // 设置按钮和页标题在同一行，不悬在标题上方
      expect(
        tester.getCenter(find.byKey(const Key('ev_phone_downloads_settings'))).dy,
        closeTo(tester.getCenter(find.text('下载').first).dy, 1),
      );

      // 2. Populate active + completed -> default online state
      port.usedBytes = _gb(18.4);
      port.zoneBytes = {
        PhoneStorageZone.tv: _gb(9.6),
        PhoneStorageZone.movie: _gb(6.2),
        PhoneStorageZone.anime: _gb(2.6),
      };
      port.active = [
        PhoneDownloadEntryRecord(
          itemId: 'ep_dl',
          title: '日落',
          seriesId: 's1',
          seriesTitle: '绝命毒师',
          seasonNumber: 3,
          episodeNumber: 6,
          zone: PhoneStorageZone.tv,
          status: PhoneDownloadEntryStatus.downloading,
          bytes: _gb(1.3),
          totalBytes: _gb(2.1),
          bytesPerSecond: _mb(6.4),
          progress: 0.62,
        ),
        const PhoneDownloadEntryRecord(
          itemId: 'ep_wifi',
          title: '一分钟',
          seriesId: 's1',
          seriesTitle: '绝命毒师',
          seasonNumber: 3,
          episodeNumber: 7,
          zone: PhoneStorageZone.tv,
          status: PhoneDownloadEntryStatus.waitingWifi,
          bytes: 0,
        ),
        PhoneDownloadEntryRecord(
          itemId: 'ep_fail',
          title: '第 10 集',
          seriesId: 's2',
          seriesTitle: '王者天下',
          seasonNumber: 1,
          episodeNumber: 10,
          zone: PhoneStorageZone.anime,
          status: PhoneDownloadEntryStatus.failed,
          bytes: 0,
          shortfallBytes: _gb(1.1),
        ),
      ];
      port.completed = [
        PhoneDownloadGroupRecord(
          id: 'm1',
          title: '盗梦空间',
          entries: [
            PhoneDownloadEntryRecord(
              itemId: 'm1',
              title: '盗梦空间',
              zone: PhoneStorageZone.movie,
              status: PhoneDownloadEntryStatus.complete,
              bytes: _gb(14.2),
              subtitleLanguages: const ['chi', 'eng'],
              deleteAt: DateTime(2026, 12, 8, 12),
              pendingSync: true,
              position: const Duration(hours: 1, minutes: 12, seconds: 40),
            ),
          ],
        ),
      ];
      port.emit();
      await tester.pump();

      expect(find.text('还没有下载'), findsNothing);
      // Shared DownloadsLogic.usedBytes already includes retained active bytes.
      expect(find.text('18.4'), findsOneWidget);
      expect(find.text('/ 40 GB'), findsOneWidget);
      expect(find.text('绝命毒师 · S3E6'), findsOneWidget);
      expect(find.text('1.3 / 2.1 GB'), findsOneWidget);
      expect(find.text('62%  6.4 MB/s'), findsOneWidget);
      expect(find.text('等 Wi-Fi'), findsOneWidget);
      expect(find.text('空间不足 · 差 1.1 GB'), findsOneWidget);
      expect(find.text('14.2 GB · 中 / 英字幕'), findsOneWidget);
      expect(find.text('看完 · 明天删'), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_dl_clear_watched')), findsOneWidget);

      // 3. Offline keeps transfers visible as paused while showing pending sync.
      port.offline = true;
      port.emit();
      await tester.pump();

      expect(find.byKey(const Key('ev_phone_downloads_offline_banner')), findsOneWidget);
      expect(find.text('离线中'), findsOneWidget);
      expect(find.text('1 条观看进度待同步，联网后自动同步到 Emby'), findsOneWidget);
      expect(find.text('已暂停 · 等网络'), findsWidgets);
      expect(find.text('看到 1:12:40 · 待同步'), findsOneWidget);
    });

    testWidgets('暂停 / 继续 / 重试 / 删除确认调对应操作', (tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final port = _FakeDownloadsPort(
        usedBytes: _gb(2.0),
        zoneBytes: {PhoneStorageZone.movie: _gb(2.0)},
        active: [
          PhoneDownloadEntryRecord(
            itemId: 't_run',
            title: '运行中',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.downloading,
            bytes: _mb(500),
            totalBytes: _gb(1.0),
            progress: 0.5,
          ),
          PhoneDownloadEntryRecord(
            itemId: 't_pause',
            title: '已暂停任务',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.paused,
            bytes: _mb(300),
            totalBytes: _gb(1.0),
            progress: 0.3,
          ),
          PhoneDownloadEntryRecord(
            itemId: 't_fail',
            title: '失败任务',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.failed,
            bytes: 0,
            error: '网络中断',
          ),
        ],
        completed: [
          PhoneDownloadGroupRecord(
            id: 'm_done',
            title: '已完成电影',
            entries: [
              PhoneDownloadEntryRecord(
                itemId: 'm_done',
                title: '已完成电影',
                zone: PhoneStorageZone.movie,
                status: PhoneDownloadEntryStatus.complete,
                bytes: _gb(2.0),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsView(port: port)));

      await tester.tap(find.byKey(const Key('ev_phone_dl_pause_t_run')));
      await tester.tap(find.byKey(const Key('ev_phone_dl_resume_t_pause')));
      await tester.tap(find.byKey(const Key('ev_phone_dl_retry_t_fail')));
      await tester.pump();

      expect(port.pausedIds, ['t_run']);
      expect(port.resumedIds, ['t_pause']);
      expect(port.retriedIds, ['t_fail']);

      // Long-press completed item -> cancel does not delete
      await tester.longPress(find.byKey(const Key('ev_phone_dl_item_m_done')));
      await tester.pump();
      expect(find.byKey(const Key('ev_phone_download_delete_sheet')), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_download_delete_cancel')));
      await tester.pumpAndSettle();
      expect(port.deletedIds, isEmpty);

      // Long-press again -> confirm deletes
      await tester.longPress(find.byKey(const Key('ev_phone_dl_item_m_done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_download_delete_confirm')));
      await tester.pump();
      expect(port.deletedIds, ['m_done']);
    });

    testWidgets('剧集展开页点播调用 openDownloaded，返回回到下载页', (tester) async {
      PlayTarget? launched;
      final port = _FakeDownloadsPort(
        usedBytes: _gb(3.0),
        zoneBytes: {PhoneStorageZone.tv: _gb(3.0)},
        completed: [
          PhoneDownloadGroupRecord(
            id: 's_bb',
            title: '绝命毒师',
            entries: [
              PhoneDownloadEntryRecord(
                itemId: 'ep_5',
                title: '重操旧业',
                seriesId: 's_bb',
                seriesTitle: '绝命毒师',
                seasonNumber: 3,
                episodeNumber: 5,
                zone: PhoneStorageZone.tv,
                status: PhoneDownloadEntryStatus.complete,
                bytes: _gb(1.5),
                position: const Duration(minutes: 12, seconds: 30),
              ),
              PhoneDownloadEntryRecord(
                itemId: 'ep_6',
                title: '日落',
                seriesId: 's_bb',
                seriesTitle: '绝命毒师',
                seasonNumber: 3,
                episodeNumber: 6,
                zone: PhoneStorageZone.tv,
                status: PhoneDownloadEntryStatus.complete,
                bytes: _gb(1.5),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadsView(
            port: port,
            onPlayTarget: (t, {art}) async => launched = t,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('ev_phone_dl_item_s_bb')));
      await tester.pumpAndSettle();

      // W1.3 / G7: tapping a multi-episode series expands inline to single episodes.
      expect(find.byKey(const Key('ev_phone_dl_inline_ep_ep_5')), findsOneWidget);
      expect(find.text('S3E5 · 重操旧业'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_dl_ep_play_ep_5')));
      await tester.pump();

      expect(port.openedIds, ['ep_5']);
      expect(launched?.itemId, 'ep_5');
      expect(launched?.startAt, const Duration(minutes: 12, seconds: 30));

      // Tapping series header again collapses inline episodes.
      await tester.tap(find.byKey(const Key('ev_phone_dl_item_s_bb')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_phone_dl_inline_ep_ep_5')), findsNothing);
    });

    testWidgets('离线时播放器字幕弹层隐藏联网搜索并显示离线不可用', (tester) async {
      await tester.pumpWidget(
        _wrapPhone(
          const Stack(
            children: [
              PhonePlayerSubtitlePopup(
                offline: true,
                subtitlesOff: false,
                subtitleRows: [
                  PhoneTrackRowData(id: 'sub1', title: '中文 · 本地', selected: true),
                ],
                showSearchEntry: true,
              ),
            ],
          ),
          size: const Size(844, 390),
        ),
      );

      expect(find.text('中文 · 本地'), findsOneWidget);
      expect(find.byKey(const Key('phone_sub_row_ai')), findsNothing);
      expect(find.byKey(const Key('phone_tracks_search_entry')), findsNothing);
      expect(find.byKey(const Key('phone_tracks_offline_notice')), findsOneWidget);
      expect(find.textContaining('离线不可用'), findsOneWidget);
    });

    testWidgets('询问面板加入下载调真队列', (tester) async {
      final queue = _RecordingDownloadQueue();
      const target = PlayTarget(itemId: 'ep_cell_1');
      await tester.pumpWidget(
        _wrapPhone(
          PhoneWifiAskSheetContent(
            data: const PhoneWifiAskSheetData(
              playAnywayLabel: '这次照样播 · 约 6.0 GB / 时',
            ),
            onPlayAnyway: () {},
            onQueueDownload: () => queue.enqueueWhenWifi(target),
            onCancel: () {},
          ),
        ),
      );

      await tester.tap(find.text('加入下载 · 连上 Wi-Fi 再下'));
      await tester.pump();
      expect(queue.enqueued.map((t) => t.itemId), ['ep_cell_1']);
    });

    testWidgets('离线时底栏只留下载可用，离线提示页可跳下载', (tester) async {
      final selected = <String>[];
      var wentDownloads = false;
      await tester.pumpWidget(
        _wrapPhone(
          PhoneOfflineNoticePage(
            activeTabId: PhoneNavIds.home,
            onSelectTabId: selected.add,
            onOpenDownloads: () => wentDownloads = true,
          ),
        ),
      );

      expect(find.text('当前处于离线模式'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_phone_tab_home')));
      await tester.pump();
      expect(selected, isEmpty);

      await tester.tap(find.byKey(const Key('ev_phone_tab_downloads')));
      await tester.pump();
      expect(selected, [PhoneNavIds.downloads]);

      await tester.tap(find.byKey(const Key('ev_phone_offline_go_downloads')));
      await tester.pump();
      expect(wentDownloads, isTrue);
    });

    testWidgets('空间上限为不限时用已用加手机剩余空间计算比例，缺省时不画满条', (tester) async {
      final withFree = mapPhoneDownloadsState(
        offline: false,
        pendingSyncCount: 0,
        usedBytes: _gb(0.7),
        limitMb: 0,
        deviceFreeBytes: _gb(42.0),
        zoneBytes: {PhoneStorageZone.tv: _gb(0.7)},
        active: const [],
        completed: const [],
      );
      expect(withFree.effectiveLimitLabel, '手机剩 42 GB');
      expect(withFree.effectiveBarCapacityGb, closeTo(42.7, 0.05));

      final withoutFree = mapPhoneDownloadsState(
        offline: false,
        pendingSyncCount: 0,
        usedBytes: _gb(0.7),
        limitMb: 0,
        deviceFreeBytes: null,
        zoneBytes: {PhoneStorageZone.tv: _gb(0.7)},
        active: const [],
        completed: const [],
      );
      expect(withoutFree.effectiveLimitLabel, '不限');
      expect(withoutFree.effectiveBarCapacityGb, greaterThanOrEqualTo(40.0));
    });

    testWidgets('已下载条目显示 subtitleNotice 提示', (tester) async {
      final state = mapPhoneDownloadsState(
        offline: false,
        pendingSyncCount: 0,
        usedBytes: _gb(1.2),
        limitMb: 0,
        deviceFreeBytes: _gb(20.0),
        zoneBytes: {PhoneStorageZone.movie: _gb(1.2)},
        active: const [],
        completed: [
          PhoneDownloadGroupRecord(
            id: 'm_nas',
            title: '测试电影',
            entries: [
              PhoneDownloadEntryRecord(
                itemId: 'm_nas',
                title: '测试电影',
                zone: PhoneStorageZone.movie,
                status: PhoneDownloadEntryStatus.complete,
                bytes: _gb(1.2),
                subtitleNotice: '字幕未拷贝（NAS 未授权）',
              ),
            ],
          ),
        ],
      );
      expect(state.downloaded.single.subtitle, '1.2 GB · 字幕未拷贝（NAS 未授权）');
    });

    testWidgets('下载页本地文件丢失时提示并提供重新下载（Wi-Fi 直接先删再下，移动网络走询问面板）', (
      tester,
    ) async {
      final port = _FakeDownloadsPort(
        usedBytes: _gb(1.0),
        limitMb: 0,
        deviceFreeBytes: _gb(20.0),
        zoneBytes: {PhoneStorageZone.movie: _gb(1.0)},
        completed: [
          PhoneDownloadGroupRecord(
            id: 'm_lost',
            title: '丢失的电影',
            entries: [
              PhoneDownloadEntryRecord(
                itemId: 'm_lost',
                title: '丢失的电影',
                zone: PhoneStorageZone.movie,
                status: PhoneDownloadEntryStatus.complete,
                bytes: _gb(1.0),
              ),
            ],
          ),
        ],
      )..missingIds.add('m_lost');

      PlayTarget? launched;
      final wifiNet = _StaticNetworkMonitor(PhoneNetworkKind.wifi);
      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadsView(
            port: port,
            networkMonitor: wifiNet,
            onPlayTarget: (t, {art}) async => launched = t,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('ev_phone_dl_item_m_lost')));
      await tester.pump();
      expect(launched, isNull);
      expect(find.byKey(const Key('ev_phone_download_missing_sheet')), findsOneWidget);
      expect(find.text('这一集的文件不在手机上了'), findsOneWidget);
      expect(find.text('重新下载'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_phone_download_missing_redownload')));
      await tester.pump();
      expect(port.callLog, ['delete:m_lost', 'download:m_lost']);

      // Re-add item and test cellular network ask sheet
      port.callLog.clear();
      port.completed = [
        PhoneDownloadGroupRecord(
          id: 'm_lost',
          title: '丢失的电影',
          entries: [
            PhoneDownloadEntryRecord(
              itemId: 'm_lost',
              title: '丢失的电影',
              zone: PhoneStorageZone.movie,
              status: PhoneDownloadEntryStatus.complete,
              bytes: _gb(1.0),
            ),
          ],
        ),
      ];
      port.emit();

      final cellNet = _StaticNetworkMonitor(PhoneNetworkKind.cellular);
      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadsView(
            port: port,
            networkMonitor: cellNet,
            onPlayTarget: (t, {art}) async => launched = t,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('ev_phone_dl_item_m_lost')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ev_phone_download_missing_redownload')));
      await tester.pump();

      expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsOneWidget);
      expect(find.text('正在用移动网络'), findsOneWidget);
      expect(port.callLog, isEmpty);

      await tester.tap(find.byKey(const Key('phone_wifi_ask_queue_download')));
      await tester.pump();
      expect(port.callLog, ['delete:m_lost', 'enqueueWhenWifi:m_lost']);
    });

    testWidgets('W7.4 剧集 Wi-Fi 询问显示目标单集码率', (tester) async {
      final services = EmbyViewServices(
        preferences: _StubDetailPreferences(policy: MobileNetworkPlaybackPolicy.wifiOnly),
        accounts: _StubDetailAccounts(),
        sessionId: 'stub_series',
        data: _StubDetailData(
          const MediaDetail(
            card: MediaCard(id: 'series', kind: MediaKind.series, title: '测试剧'),
            playTarget: PlayTarget(itemId: 'episode', seriesId: 'series', seasonId: 'season'),
          ),
          episodeRows: const SeasonEpisodes(
            season: SeasonSummary(id: 'season', name: 'S1', number: 1, total: 1),
            episodes: [
              EpisodeCard(card: MediaCard(id: 'episode', kind: MediaKind.episode, title: '测试集'),
                  episodeNumber: 1, bitrateBps: 8000000),
            ],
            playedCount: 0,
          ),
        ),
      );
      await tester.pumpWidget(_wrapPhone(PhoneDetailView(
        services: services, itemId: 'series',
        networkMonitor: _StaticNetworkMonitor(PhoneNetworkKind.cellular),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.pumpAndSettle();
      expect(find.text('这次照样播 · 约 3.6 GB / 时'), findsOneWidget);
      expect(find.textContaining('流量未知'), findsNothing);
    });

    testWidgets('详情页已下载文件丢失时在线提示并照旧在线播，离线只提示不播', (tester) async {
      final logic = _StubDetailDownloadsLogic(
        offline: false,
        entry: PhoneDownloadedEntry(
          itemId: 'm_detail_1',
          title: '丢失测试片',
          category: DownloadCategory.movie,
          status: PhoneDownloadStatus.complete,
          bytes: _gb(1.0),
        ),
        openResult: null,
      );
      final services = EmbyViewServices(
        preferences: _StubDetailPreferences(),
        accounts: _StubDetailAccounts(),
        sessionId: 'stub_session',
        data: _StubDetailData(
          const MediaDetail(
            card: MediaCard(
              id: 'm_detail_1',
              kind: MediaKind.movie,
              title: '丢失测试片',
              art: CardArtwork(),
            ),
          ),
        ),
      );
      final played = <PlayTarget>[];

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm_detail_1',
            downloadsLogic: logic,
            networkMonitor: _StaticNetworkMonitor(PhoneNetworkKind.wifi),
            onPlayTarget: (t, {art}) async => played.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.pump();
      expect(find.text('这一集的文件不在手机上了'), findsOneWidget);
      expect(played.map((t) => t.itemId), ['m_detail_1']);

      // Offline: only show prompt, do not call onPlayTarget.
      played.clear();
      logic.offline = true;
      await tester.pumpWidget(
        _wrapPhone(
          PhoneDetailView(
            services: services,
            itemId: 'm_detail_1',
            downloadsLogic: logic,
            networkMonitor: _StaticNetworkMonitor(PhoneNetworkKind.offline),
            onPlayTarget: (t, {art}) async => played.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
      await tester.pump();
      expect(find.text('这一集的文件不在手机上了'), findsOneWidget);
      expect(played, isEmpty);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('排队中（queued）与下载中、等 Wi-Fi 区分显示，不画进度环/进度条', (
      tester,
    ) async {
      final state = mapPhoneDownloadsState(
        offline: false,
        pendingSyncCount: 0,
        usedBytes: 0,
        limitMb: 40 * 1024,
        zoneBytes: const {},
        active: [
          PhoneDownloadEntryRecord(
            itemId: 'q_1',
            title: 'S1:E2',
            seriesTitle: '示例剧',
            seasonNumber: 1,
            episodeNumber: 2,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.queued,
            bytes: 0,
            totalBytes: _mb(600),
            progress: 0.0,
          ),
          PhoneDownloadEntryRecord(
            itemId: 'd_1',
            title: 'S1:E1',
            seriesTitle: '示例剧',
            seasonNumber: 1,
            episodeNumber: 1,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.downloading,
            bytes: _mb(200),
            totalBytes: _mb(600),
            bytesPerSecond: _mb(10),
            progress: 0.33,
          ),
          PhoneDownloadEntryRecord(
            itemId: 'w_1',
            title: 'S1:E3',
            seriesTitle: '示例剧',
            seasonNumber: 1,
            episodeNumber: 3,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.waitingWifi,
            bytes: 0,
            totalBytes: _mb(600),
            progress: 0.0,
          ),
        ],
        completed: const [],
      );
      expect(state.activeTasks.map((t) => t.id), ['d_1', 'w_1', 'q_1']);
      expect(state.activeTasks[0].status, PhoneDownloadTaskStatus.active);
      expect(state.activeTasks[0].progress, isNotNull);
      expect(state.activeTasks[1].status, PhoneDownloadTaskStatus.waitingWifi);
      expect(state.activeTasks[1].subtitle, '等 Wi-Fi');
      expect(state.activeTasks[2].status, PhoneDownloadTaskStatus.queued);
      expect(state.activeTasks[2].subtitle, '排队中');
      expect(state.activeTasks[2].progress, isNull);

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: state)));
      expect(find.byKey(const Key('ev_phone_dl_queued_q_1')), findsOneWidget);
      expect(find.text('排队中'), findsOneWidget);
      expect(find.text('等 Wi-Fi'), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_dl_pause_q_1')), findsNothing);
      expect(find.byKey(const Key('ev_phone_dl_pause_d_1')), findsOneWidget);

      // Detail page: movie queued action & episode queued icon (no progress ring).
      final movieDetail = mapPhoneDetailState(
        detail: const MediaDetail(
          card: MediaCard(
            id: 'm_q',
            kind: MediaKind.movie,
            title: '排队电影',
            art: CardArtwork(),
          ),
        ),
        loading: false,
        error: null,
        people: const [],
        quality: null,
        seasons: const [],
        seasonIndex: 0,
        episodesBySeason: const {},
        loadingEpisodes: false,
        favorite: false,
        played: false,
        subtitleChipLabel: '字幕',
        downloadStatuses: {
          'm_q': (
            state: PhoneEpisodeDownloadState.queued,
            percent: 0,
            waitingWifi: false,
          ),
        },
      );
      expect(
        movieDetail.downloadPhase,
        EvDownloadPhase.downloading,
      );
    });

    testWidgets('离线且待回写时同时展示待回写与字幕提示，不截断待回写', (tester) async {
      final group = PhoneDownloadGroupRecord(
        id: 's_off',
        title: '测试剧集',
        entries: [
          PhoneDownloadEntryRecord(
            itemId: 'ep_off_1',
            title: '第一集',
            seriesId: 's_off',
            seriesTitle: '测试剧集',
            seasonNumber: 1,
            episodeNumber: 1,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _mb(650),
            pendingSync: true,
            position: const Duration(minutes: 4, seconds: 12),
            subtitleNotice: '字幕未拷贝（NAS 未授权）',
          ),
        ],
      );
      final movieGroup = PhoneDownloadGroupRecord(
        id: 'm_off',
        title: '测试电影',
        entries: [
          PhoneDownloadEntryRecord(
            itemId: 'm_off',
            title: '测试电影',
            zone: PhoneStorageZone.movie,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _gb(1.5),
            pendingSync: true,
            position: const Duration(minutes: 15, seconds: 5),
            subtitleNotice: '字幕未拷贝（NAS 未授权）',
          ),
        ],
      );

      final state = mapPhoneDownloadsState(
        offline: true,
        pendingSyncCount: 2,
        usedBytes: _gb(2.1),
        limitMb: 0,
        deviceFreeBytes: _gb(15.0),
        zoneBytes: {
          PhoneStorageZone.tv: _mb(650),
          PhoneStorageZone.movie: _gb(1.5),
        },
        active: const [],
        completed: [group, movieGroup],
      );
      expect(
        state.downloaded[0].subtitle,
        'S1E1 看到 4:12 · 待同步\n字幕未拷贝（NAS 未授权）',
      );
      expect(
        state.downloaded[1].subtitle,
        '看到 15:05 · 待同步\n字幕未拷贝（NAS 未授权）',
      );

      final episodes = mapPhoneDownloadedEpisodes(group: group, offline: true);
      expect(
        episodes.single.subtitle,
        '看到 4:12 · 待同步\n字幕未拷贝（NAS 未授权）',
      );

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: state)));
      expect(
        find.text('S1E1 看到 4:12 · 待同步\n字幕未拷贝（NAS 未授权）'),
        findsOneWidget,
      );
      expect(
        find.text('看到 15:05 · 待同步\n字幕未拷贝（NAS 未授权）'),
        findsOneWidget,
      );
    });

    testWidgets('下载设置分栏页展示看完自动删除、空间上限与只用 Wi-Fi 下载', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapPhone(
          const PhoneDownloadsSettingsPage(
            autoDeleteWatched: true,
            storageLimit: '不限',
            wifiOnlyDownload: true,
          ),
          size: const Size(390, 620),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_phone_settings_auto_delete')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_settings_storage_limit')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_settings_wifi_only')), findsOneWidget);
    });

    test('下载中列表按 正在下载 > 暂停 > 等 Wi-Fi > 排队中(入队先后) > 失败 排序', () {
      final state = mapPhoneDownloadsState(
        offline: false,
        pendingSyncCount: 0,
        usedBytes: 0,
        limitMb: 0,
        zoneBytes: const {},
        active: [
          PhoneDownloadEntryRecord(
            itemId: 'fail_1',
            title: 'F1',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.failed,
            bytes: 0,
            totalBytes: _mb(500),
          ),
          PhoneDownloadEntryRecord(
            itemId: 'q_first',
            title: 'Q1',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.queued,
            bytes: 0,
            totalBytes: _mb(500),
          ),
          PhoneDownloadEntryRecord(
            itemId: 'wifi_1',
            title: 'W1',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.waitingWifi,
            bytes: 0,
            totalBytes: _mb(500),
          ),
          PhoneDownloadEntryRecord(
            itemId: 'q_second',
            title: 'Q2',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.queued,
            bytes: 0,
            totalBytes: _mb(500),
          ),
          PhoneDownloadEntryRecord(
            itemId: 'pause_1',
            title: 'P1',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.paused,
            bytes: _mb(100),
            totalBytes: _mb(500),
            progress: 0.2,
          ),
          PhoneDownloadEntryRecord(
            itemId: 'dl_1',
            title: 'D1',
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.downloading,
            bytes: _mb(200),
            totalBytes: _mb(500),
            progress: 0.4,
          ),
        ],
        completed: const [],
      );

      expect(
        state.activeTasks.map((t) => t.id).toList(),
        ['dl_1', 'pause_1', 'wifi_1', 'q_first', 'q_second', 'fail_1'],
      );
    });

    testWidgets('下载首页长列表滚动后缩到一条时遮挡消失，非空→空→非空切换后遮挡状态正确', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      PhoneDownloadsState buildState(int count) => PhoneDownloadsState(
        usedGb: count * 1.2,
        limitGb: 40,
        downloaded: [
          for (var i = 0; i < count; i++)
            PhoneDownloadedItem(
              card: MediaCard(
                id: 'dl_$i',
                kind: MediaKind.movie,
                title: '已下载影片 $i',
                year: 2024,
                art: const CardArtwork(),
              ),
              subtitle: '1080p · 1.2 GB',
              bytes: _mb(1200),
            ),
        ],
      );

      final shield = find.byKey(const Key('ev_phone_topbar_shield'));

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: buildState(15))));
      await tester.pumpAndSettle();
      expect(shield, findsNothing);

      // Scroll down -> shield appears.
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(shield, findsOneWidget);

      // Shrink list to 1 item -> scroll position clamps to 0 -> shield disappears.
      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: buildState(1))));
      await tester.pumpAndSettle();
      expect(shield, findsNothing);

      // Non-empty (scrolled) -> empty -> non-empty -> shield must reset to hidden.
      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: buildState(15))));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(shield, findsOneWidget);

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: buildState(0))));
      await tester.pumpAndSettle();
      expect(shield, findsNothing);

      await tester.pumpWidget(_wrapPhone(PhoneDownloadsPage(state: buildState(15))));
      await tester.pumpAndSettle();
      expect(shield, findsNothing);

      // Scrolling again brings the shield back.
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(shield, findsOneWidget);
    });

    testWidgets('剧集下载详情页长列表滚动后缩到一条时遮挡消失', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      List<PhoneDownloadedEpisodeItem> buildEpisodes(int count) => [
        for (var i = 1; i <= count; i++)
          PhoneDownloadedEpisodeItem(
            id: 'ep_$i',
            title: 'S1:E$i 第 $i 集',
            subtitle: '600 MB',
            bytes: _mb(600),
          ),
      ];

      final shield = find.byKey(const Key('ev_phone_topbar_shield'));

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadedSeriesPage(
            seriesTitle: '测试剧集',
            summary: '已下载 15 集',
            episodes: buildEpisodes(15),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(shield, findsNothing);

      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(shield, findsOneWidget);

      await tester.pumpWidget(
        _wrapPhone(
          PhoneDownloadedSeriesPage(
            seriesTitle: '测试剧集',
            summary: '已下载 1 集',
            episodes: buildEpisodes(1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(shield, findsNothing);
    });
  });
}

class _StaticNetworkMonitor implements PhoneNetworkMonitor {
  _StaticNetworkMonitor(this.kind);
  final PhoneNetworkKind kind;

  @override
  Future<PhoneNetworkKind> currentNetwork() async => kind;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

class _StubDetailDownloadsLogic extends ChangeNotifier
    implements DownloadsLogic {
  _StubDetailDownloadsLogic({
    required this.offline,
    this.entry,
    this.openResult,
  });

  @override
  bool offline;
  @override
  List<PhoneDownloadedEntry> get active => const [];
  final PhoneDownloadedEntry? entry;
  final PlayTarget? openResult;

  @override
  PhoneDownloadedEntry? statusFor(String itemId) =>
      entry?.itemId == itemId ? entry : null;

  @override
  Future<PlayTarget?> openDownloaded(String itemId) async => openResult;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubDetailAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot =>
      const AccountSnapshot(phase: AccountPhase.signedIn);

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubDetailPreferences implements EmbyViewPreferences {
  _StubDetailPreferences({this.policy = MobileNetworkPlaybackPolicy.original});
  final MobileNetworkPlaybackPolicy policy;
  @override
  LocalPreferences get current => LocalPreferences(mobileNetworkPlaybackPolicy: policy);

  @override
  Stream<LocalPreferences> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubDetailData implements EmbyViewData {
  _StubDetailData(this._detail, {this.episodeRows});
  final MediaDetail _detail;
  final SeasonEpisodes? episodeRows;

  @override
  Future<MediaDetail> detail(String itemId) async => _detail;

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => [if (episodeRows != null) episodeRows!.season];

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async =>
      episodeRows ?? const SeasonEpisodes(
        season: SeasonSummary(id: '', name: '', number: 1, total: 0),
        episodes: [],
        playedCount: 0,
      );

  @override
  Future<List<PersonCredit>> people(String itemId) async => const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async =>
      const [];

  @override
  Future<MediaQuality?> quality(String itemId) async => null;

  @override
  Future<List<ChapterMark>> chapters(
    String itemId, {
    String? mediaSourceId,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
