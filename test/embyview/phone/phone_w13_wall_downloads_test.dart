import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_mapping.dart';
import 'package:moonfin/embyview/ui/phone/downloads/phone_downloads_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_mapping.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_page.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

Widget _wrap(Widget child, {ThemeMode theme = ThemeMode.cinema}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(390, 844), devicePixelRatio: 2.0),
      child: EvScaleScope(
        sizeClass: EvSizeClass.phone,
        child: EvThemeScope(
          themeMode: theme,
          child: SizedBox(width: 390, height: 844, child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('W1.3 Poster Wall, Bottom Drawers, Downloads & Notice', () {
    test('mapPhoneWallState omits count/default chips, shows applied chips & score subline', () {
      const movie = MediaCard(
        id: 'm1',
        kind: MediaKind.movie,
        title: '阿甘正传',
        year: 1994,
        rating: '8.8',
        art: CardArtwork(),
      );

      final defaultState = mapPhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        unit: '部',
        query: (
          scope: const WallScope.zone('z_movie'),
          sort: WallSort.title,
          sortOrder: WallSortOrder.ascending,
          watched: WatchFilter.all,
          genreId: null,
          years: null,
          technology: null,
        ),
        info: const WallInfo(total: 100, letterOffsets: {'A': 0}),
        facets: const WallFacets(),
        pages: const {0: [movie]},
        pageErrors: const {},
        pageSize: 60,
        loading: false,
        error: null,
      );
      expect(defaultState.countLabel, '');
      expect(defaultState.chips, isEmpty);
      expect(defaultState.activeFilterCount, 0);
      expect(defaultState.showAzRail, isTrue);
      expect(defaultState.itemAt(0)?.subline, '1994');

      final scoreFiltered = mapPhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        unit: '部',
        query: (
          scope: const WallScope.zone('z_movie'),
          sort: WallSort.score,
          sortOrder: WallSortOrder.descending,
          watched: WatchFilter.unplayed,
          genreId: 'g_scifi',
          years: null,
          technology: TechFilter.uhd4k,
        ),
        info: const WallInfo(total: 4, letterOffsets: {}),
        facets: const WallFacets(
          genres: [FacetOption(value: 'g_scifi', label: '科幻', count: 15)],
          technologies: [FacetOption(value: TechFilter.uhd4k, label: '4K', count: 4)],
        ),
        pages: const {0: [movie]},
        pageErrors: const {},
        pageSize: 60,
        loading: false,
        error: null,
      );
      expect(scoreFiltered.activeFilterCount, 3);
      expect(scoreFiltered.chips.map((c) => c.label).toList(), ['未看', '科幻', '4K']);
      expect(scoreFiltered.showAzRail, isFalse);
      expect(scoreFiltered.itemAt(0)?.subline, '★ 8.8');
    });

    test('mapPhoneDownloadsState reads shared retained bytes and usedBytes directly (W1.5)', () {
      const gb = 1024 * 1024 * 1024;
      final state = mapPhoneDownloadsState(
        offline: true,
        pendingSyncCount: 0,
        usedBytes: gb,
        limitMb: 40 * 1024,
        zoneBytes: const {PhoneStorageZone.anime: gb},
        active: const [
          PhoneDownloadEntryRecord(
            itemId: 'ep1',
            title: '第 1 集',
            seriesId: 's1',
            seriesTitle: '王者天下',
            seasonNumber: 1,
            episodeNumber: 9,
            zone: PhoneStorageZone.anime,
            status: PhoneDownloadEntryStatus.paused,
            bytes: gb,
            totalBytes: 2 * gb,
            progress: 0.5,
          ),
        ],
        completed: const [],
      );
      expect(state.usedGb, closeTo(1.0, 0.05));
      expect(state.activeTasks.single.progress, closeTo(0.5, 0.01));
      expect(state.activeTasks.single.bytes, gb);
      expect(state.segments.single.zone, PhoneStorageZone.anime);
      expect(state.segments.single.gb, closeTo(1.0, 0.05));
    });

    testWidgets('PhoneWallPage renders sort and filter full-width bottom drawers', (tester) async {
      await tester.pumpWidget(
        _wrap(
          PhoneWallPage(
            state: PhoneWallState.fromList(
              title: '电影',
              icon: EvIcons.navMovie,
              sortSheet: const PhoneWallSortSheetState(
                sort: WallSort.title,
                descending: false,
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('ev_phone_wall_sort_sheet')), findsOneWidget);
      expect(find.text('最近添加'), findsOneWidget);
      expect(find.text('随机'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          PhoneWallPage(
            state: PhoneWallState.fromList(
              title: '电影',
              icon: EvIcons.navMovie,
              activeFilterCount: 1,
              filterSheet: const PhoneWallFilterSheetState(
                watchFilter: WatchFilter.unplayed,
                genres: [PhoneWallFacetChip(id: 'g1', label: '科幻', count: 15)],
                selectedGenreId: 'g1',
                resultCount: 15,
              ),
            ),
          ),
          theme: ThemeMode.paper,
        ),
      );
      expect(find.byKey(const Key('ev_phone_wall_filter_sheet')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_wall_filter_badge')), findsOneWidget);
      expect(find.text('显示 15 部'), findsOneWidget);
    });

    testWidgets('PhoneDownloadsSettingsPage shows 40GB segmented limit and mobile play options without save path', (tester) async {
      int? selectedLimit;
      MobileNetworkPlaybackPolicy? selectedPolicy;
      await tester.pumpWidget(
        _wrap(
          PhoneDownloadsSettingsPage(
            autoDeleteWatched: true,
            storageLimit: '40 GB',
            storageLimitMb: 40 * 1024,
            wifiOnlyDownload: true,
            mobilePlayPolicy: MobileNetworkPlaybackPolicy.wifiOnly,
            onSelectStorageLimitMb: (mb) => selectedLimit = mb,
            onSelectMobilePlayPolicy: (p) => selectedPolicy = p,
          ),
        ),
      );
      expect(find.text('20 GB'), findsOneWidget);
      expect(find.text('40 GB'), findsOneWidget);
      expect(find.text('80 GB'), findsOneWidget);
      expect(find.text('不限'), findsOneWidget);
      expect(find.text('先问'), findsOneWidget);
      expect(find.text('直接播'), findsOneWidget);
      expect(find.text('不播'), findsOneWidget);
      expect(find.textContaining('保存位置'), findsNothing);

      await tester.tap(find.text('80 GB'));
      await tester.pump();
      expect(selectedLimit, 80 * 1024);

      await tester.ensureVisible(find.text('不播'));
      await tester.tap(find.text('不播'));
      await tester.pump();
      expect(selectedPolicy, MobileNetworkPlaybackPolicy.never);
    });

    testWidgets('PhoneNoticePill renders unified notice with optional action', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          Center(
            child: PhoneNoticePill(
              message: '连不上 Emby · 10 秒后重试',
              tone: PhoneNoticeTone.warning,
              icon: EvIcons.airplane,
              actionLabel: '立即重试',
              onAction: () => tapped = true,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('ev_phone_notice_pill')), findsOneWidget);
      expect(find.text('连不上 Emby · 10 秒后重试'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_phone_notice_pill_action')));
      expect(tapped, isTrue);
    });
  });
}
