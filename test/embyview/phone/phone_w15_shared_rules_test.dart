import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/ui/components/ev_player_bar_button.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_mapping.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_view.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_system_bridge.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

class _MemPrefs implements EmbyViewPreferences {
  _MemPrefs(this._current);
  LocalPreferences _current;
  final _ctrl = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;

  @override
  Future<void> update(LocalPreferences next) async {
    _current = next;
    _ctrl.add(_current);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();

  void dispose() => _ctrl.close();
}

class _StubAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
  );

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FixedNetworkMonitor implements PhoneNetworkMonitor {
  _FixedNetworkMonitor(this._kind);
  PhoneNetworkKind _kind;
  final _ctrl = StreamController<PhoneNetworkKind>.broadcast();

  void emit(PhoneNetworkKind next) {
    _kind = next;
    _ctrl.add(next);
  }

  @override
  Future<PhoneNetworkKind> currentNetwork() async => _kind;

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _ctrl.stream;

  void dispose() => _ctrl.close();
}

class _FakeDetailData implements EmbyViewData {
  _FakeDetailData(this._detail, this._seasons, this._episodes);
  final MediaDetail _detail;
  final List<SeasonSummary> _seasons;
  final Map<String, SeasonEpisodes> _episodes;

  @override
  Future<MediaDetail> detail(String itemId) async => _detail;

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => _seasons;

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async =>
      _episodes[seasonId]!;

  @override
  Future<List<PersonCredit>> people(String itemId) async => const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async =>
      const [];

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<MediaQuality?> quality(String itemId) async => null;

  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeDownloadsPort extends ChangeNotifier implements PhoneDownloadsPort {
  _FakeDownloadsPort({
    required this.usedBytes,
    required this.zoneBytes,
    required this.active,
    required this.completed,
    this.clearWatchedReturn = 1,
  });

  @override
  final int usedBytes;
  @override
  int get limitBytes => 40 * 1024 * 1024 * 1024;
  @override
  int get limitMb => 40 * 1024;
  @override
  int? get deviceFreeBytes => 80 * 1024 * 1024 * 1024;
  @override
  final Map<PhoneStorageZone, int> zoneBytes;
  @override
  final List<PhoneDownloadEntryRecord> active;
  @override
  final List<PhoneDownloadGroupRecord> completed;
  @override
  bool get offline => false;
  @override
  int get pendingSyncCount => 0;
  @override
  int get removeWatchedHours => 24;
  @override
  bool get wifiOnly => true;

  final int clearWatchedReturn;
  int clearWatchedCalls = 0;
  final List<String> deletedIds = [];
  final List<String> retriedIds = [];

  @override
  Future<int> clearWatched() async {
    clearWatchedCalls++;
    return clearWatchedReturn;
  }

  @override
  Future<void> delete(String itemId) async => deletedIds.add(itemId);

  @override
  Future<void> retry(String itemId) async => retriedIds.add(itemId);

  @override
  Future<DownloadResult> download(PlayTarget target) async =>
      DownloadResult.queued;
  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async =>
      DownloadResult.waitingWifi;
  @override
  Future<void> pause(String itemId) async {}
  @override
  Future<void> resume(String itemId) async {}
  @override
  Future<PlayTarget?> openDownloaded(String itemId) async => null;
  @override
  Future<void> setRemoveWatchedHours(int hours) async {}
  @override
  Future<void> setLimitMb(int mb) async {}
  @override
  Future<void> setWifiOnly(bool enabled) async {}
}

class _StubPlaybackSession implements PlaybackSession {
  _StubPlaybackSession(this._snapshot);
  final PlaybackSnapshot _snapshot;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();
  bool closed = false;

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();

  void dispose() => _ctrl.close();
}

class _NoopPlatformBridge extends PhonePlayerPlatformBridge {
  const _NoopPlatformBridge();
  @override
  Future<void> enterLandscape() async {}
  @override
  Future<void> exitLandscape() async {}
  @override
  Future<double> getVolume() async => 0.5;
  @override
  Future<void> setVolume(double level) async {}
  @override
  Future<double> getBrightness() async => 0.5;
  @override
  Future<void> setBrightness(double level) async {}
  @override
  Future<void> resetBrightness() async {}
}

class _NoopSystemBridge implements PhonePlayerSystemBridge {
  @override
  bool get isInPiP => false;
  @override
  Stream<bool> get onPiPChanged => const Stream.empty();
  @override
  Stream<String> get onPiPAction => const Stream.empty();
  @override
  Stream<String> get onMediaSessionAction => const Stream.empty();
  @override
  Stream<PhoneNetworkWaitingSnapshot> get onNetworkWaitingChanged =>
      const Stream.empty();
  @override
  Future<PhoneNetworkWaitingSnapshot?> readNetworkWaiting() async => null;
  @override
  Future<bool> enterPiP({required bool isPlaying, required bool hasNext}) async =>
      false;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Widget _wrapPhone(Widget child, {Size size = const Size(390, 844)}) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvScaleScope(
        sizeClass: EvSizeClass.phone,
        child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
      ),
    ),
  );
}

void main() {
  group('W1.5 shared rules integration', () {
    testWidgets(
      'DetailView wires seasonProgress (check on watched season, count on current)',
      (tester) async {
        const s1 = SeasonSummary(
          id: 's1',
          name: 'Season 1',
          number: 1,
          total: 2,
          playedCount: 2,
        );
        const s2 = SeasonSummary(
          id: 's2',
          name: 'Season 2',
          number: 2,
          total: 3,
          playedCount: 1,
        );
        final ep1 = EpisodeCard(
          card: const MediaCard(
            id: 'e21',
            kind: MediaKind.episode,
            title: 'Ep 1',
            art: CardArtwork(),
          ),
          episodeNumber: 1,
          played: true,
        );
        final ep2 = EpisodeCard(
          card: const MediaCard(
            id: 'e22',
            kind: MediaKind.episode,
            title: 'Ep 2',
            art: CardArtwork(),
          ),
          episodeNumber: 2,
          played: false,
        );
        final ep3 = EpisodeCard(
          card: const MediaCard(
            id: 'e23',
            kind: MediaKind.episode,
            title: 'Ep 3',
            art: CardArtwork(),
          ),
          episodeNumber: 3,
          played: false,
        );
        final detail = MediaDetail(
          card: const MediaCard(
            id: 'series1',
            kind: MediaKind.series,
            title: '权力的游戏',
            art: CardArtwork(),
          ),
          resume: ResumeCard(
            card: ep2.card,
            target: const PlayTarget(
              itemId: 'e22',
              seriesId: 'series1',
              seasonId: 's2',
              episodeNumber: 2,
            ),
            position: const Duration(minutes: 10),
            duration: const Duration(minutes: 50),
          ),
        );
        final data = _FakeDetailData(
          detail,
          [s1, s2],
          {
            's1': SeasonEpisodes(season: s1, episodes: const [], playedCount: 2),
            's2': SeasonEpisodes(
              season: s2,
              episodes: [ep1, ep2, ep3],
              playedCount: 1,
            ),
          },
        );
        final prefs = _MemPrefs(const LocalPreferences());
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _StubAccounts(),
          data: data,
          sessionId: 'sess-w15-1',
        );
        addTearDown(prefs.dispose);

        await tester.pumpWidget(
          _wrapPhone(
            PhoneDetailView(services: services, itemId: 'series1'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / 3'), findsOneWidget);
        final s1Tab = find.byKey(const Key('ev_phone_season_tab_s1'));
        expect(s1Tab, findsOneWidget);
        expect(
          find.descendant(of: s1Tab, matching: find.byType(CustomPaint)),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'DetailView blocks cellular playback under policy=never with settings action',
      (tester) async {
        final prefs = _MemPrefs(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.never,
          ),
        );
        final net = _FixedNetworkMonitor(PhoneNetworkKind.cellular);
        const detail = MediaDetail(
          card: MediaCard(
            id: 'm1',
            kind: MediaKind.movie,
            title: '银翼杀手',
            art: CardArtwork(),
          ),
          playTarget: PlayTarget(itemId: 'm1'),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _StubAccounts(),
          data: _FakeDetailData(detail, const [], const {}),
          sessionId: 'sess-w15-2',
        );
        addTearDown(() {
          prefs.dispose();
          net.dispose();
        });

        var playCalled = false;
        var openedSettings = false;
        await tester.pumpWidget(
          _wrapPhone(
            PhoneDetailView(
              services: services,
              itemId: 'm1',
              networkMonitor: net,
              onPlayTarget: (_, {art}) async => playCalled = true,
              onOpenDownloadSettings: () => openedSettings = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('ev_phone_detail_play')));
        await tester.pump();

        expect(playCalled, isFalse);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);
        expect(find.byKey(const Key('ev_phone_notice_pill')), findsOneWidget);
        expect(find.text('当前为移动网络，已设为不播'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_phone_notice_pill_action')));
        await tester.pump();
        expect(openedSettings, isTrue);
      },
    );

    testWidgets(
      'PhonePlayerPage uses PlayerBarSize.phone & EvPlayerBarButton (44px) and blocks never even with once-grant',
      (tester) async {
        final prefs = _MemPrefs(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.original,
          ),
        );
        final net = _FixedNetworkMonitor(PhoneNetworkKind.wifi);
        final session = _StubPlaybackSession(
          const PlaybackSnapshot(
            generation: 1,
            target: PlayTarget(itemId: 'ep1', seriesId: 'ser1'),
            phase: PlaybackPhase.playing,
            position: Duration(minutes: 5),
            duration: Duration(minutes: 45),
            item: MediaCard(
              id: 'ep1',
              kind: MediaKind.episode,
              title: '第一集',
              seriesId: 'ser1',
              seasonNumber: 1,
              episodeNumber: 1,
              art: CardArtwork(),
            ),
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _StubAccounts(),
          sessionId: 'sess-w15-3',
        );
        addTearDown(() {
          prefs.dispose();
          net.dispose();
          session.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: Size(844, 390)),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: PhonePlayerPage(
                session: session,
                services: services,
                platformBridge: const _NoopPlatformBridge(),
                systemBridge: _NoopSystemBridge(),
                networkMonitor: net,
                initialMobileNetworkAllowedOnce: true,
                initialControlsVisible: true,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(EvPlayerBarButton), findsWidgets);
        expect(find.byKey(const Key('phone_player_pip')), findsOneWidget);
        expect(find.byKey(const Key('phone_player_bar_play_pause')), findsNothing);
        final pipSize = tester.getSize(find.byKey(const Key('phone_player_pip')));
        expect(pipSize.height, 44.0);

        await prefs.update(
          prefs.current.copyWith(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.never,
          ),
        );
        net.emit(PhoneNetworkKind.cellular);
        await tester.pump();
        await tester.pump();

        expect(session.closed, isTrue);
        expect(find.byKey(const Key('phone_wifi_ask_sheet')), findsNothing);
        expect(
          find.byKey(const Key('phone_player_mobile_blocked_pill')),
          findsOneWidget,
        );
        expect(find.text('当前为移动网络，已设为不播'), findsOneWidget);
      },
    );

    testWidgets(
      'PhoneDownloadsView clearWatched calls port.clearWatched directly without delete+retry',
      (tester) async {
        final port = _FakeDownloadsPort(
          usedBytes: 2 * 1024 * 1024 * 1024,
          zoneBytes: const {PhoneStorageZone.movie: 2 * 1024 * 1024 * 1024},
          active: const [
            PhoneDownloadEntryRecord(
              itemId: 'a1',
              title: '进行中',
              zone: PhoneStorageZone.movie,
              status: PhoneDownloadEntryStatus.paused,
              bytes: 0,
              totalBytes: 1024 * 1024 * 1024,
              progress: 0.0,
            ),
          ],
          completed: [
            PhoneDownloadGroupRecord(
              id: 'm1',
              title: '已看完电影',
              entries: [
                PhoneDownloadEntryRecord(
                  itemId: 'm1',
                  title: '已看完电影',
                  zone: PhoneStorageZone.movie,
                  status: PhoneDownloadEntryStatus.complete,
                  bytes: 1024 * 1024 * 1024,
                  totalBytes: 1024 * 1024 * 1024,
                  progress: 1.0,
                  deleteAt: DateTime(2026, 12, 15),
                ),
              ],
            ),
          ],
        );
        String? notice;
        await tester.pumpWidget(
          _wrapPhone(
            PhoneDownloadsView(
              port: port,
              now: () => DateTime(2026, 12, 14),
              onNotice: (m) => notice = m,
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('2.0'), findsWidgets);

        await tester.tap(find.byKey(const Key('ev_phone_dl_clear_watched')));
        await tester.pump();

        expect(port.clearWatchedCalls, 1);
        expect(port.deletedIds, isEmpty);
        expect(port.retriedIds, isEmpty);
        expect(notice, contains('已清理已看完'));
      },
    );

    test(
      'mapPhoneDownloadsState does not double-count active bytes or estimate totalBytes*progress',
      () {
        const gb = 1024 * 1024 * 1024;
        final state = mapPhoneDownloadsState(
          offline: false,
          pendingSyncCount: 0,
          usedBytes: gb,
          limitMb: 40 * 1024,
          zoneBytes: const {PhoneStorageZone.movie: gb},
          active: const [
            PhoneDownloadEntryRecord(
              itemId: 'a1',
              title: '新开片段',
              zone: PhoneStorageZone.movie,
              status: PhoneDownloadEntryStatus.downloading,
              bytes: 0,
              totalBytes: 2 * gb,
              progress: 0.5,
            ),
          ],
          completed: const [],
        );
        expect(state.usedGb, closeTo(1.0, 0.01));
        expect(state.activeTasks.single.bytes, 0);
        expect(state.activeTasks.single.metaLine, contains('0.0 / 2.0 GB'));
        expect(state.activeTasks.single.subtitle, contains('50%'));
      },
    );

    testWidgets(
      'PhoneSettingsView downloads section persists MobileNetworkPlaybackPolicy.never directly',
      (tester) async {
        final prefs = _MemPrefs(
          const LocalPreferences(
            mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
          ),
        );
        final services = EmbyViewServices(
          preferences: prefs,
          accounts: _StubAccounts(),
          sessionId: 'sess-w15-4',
        );
        addTearDown(prefs.dispose);

        await tester.pumpWidget(
          _wrapPhone(
            PhoneSettingsView(
              services: services,
              initialSection: PhoneSettingsSection.downloads,
            ),
          ),
        );
        await tester.pump();

        await tester.ensureVisible(find.text('不播'));
        await tester.tap(find.text('不播'));
        await tester.pump();
        expect(
          prefs.current.mobileNetworkPlaybackPolicy,
          MobileNetworkPlaybackPolicy.never,
        );
        expect(find.textContaining('待共用偏好项补充'), findsNothing);
      },
    );
  });
}
