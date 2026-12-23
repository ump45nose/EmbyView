import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/home/featured_wall_logic.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/logic/wall/wall_query.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_episodes.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_hero.dart';
import 'package:moonfin/embyview/ui/detail/ev_version_popover.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/quicklook/ev_quicklook.dart';
import 'package:moonfin/embyview/ui/users/ev_users_page.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

class _MemPrefs implements EmbyViewPreferences {
  _MemPrefs([this._cur = const LocalPreferences()]);
  LocalPreferences _cur;
  final _c = StreamController<LocalPreferences>.broadcast();
  @override LocalPreferences get current => _cur;
  @override Stream<LocalPreferences> get changes => _c.stream;
  @override Future<void> update(LocalPreferences next) async { _cur = next; _c.add(next); }
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  Future<void> close() => _c.close();
}

class _MemAccounts implements EmbyViewAccounts {
  _MemAccounts([List<AccountProfile>? profiles, AccountProfile? current])
      : _snap = AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: current ?? (profiles != null && profiles.isNotEmpty ? profiles.first : null),
          profiles: profiles ?? const [],
          sessionId: 'a32b_s1',
        );
  final AccountSnapshot _snap;
  final _c = StreamController<AccountSnapshot>.broadcast();
  final _n = StreamController<ConnectionNoticeEvent>.broadcast();
  @override AccountSnapshot get snapshot => _snap;
  @override Stream<AccountSnapshot> get changes => _c.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => _n.stream;
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  Future<void> close() async { await _c.close(); await _n.close(); }
}

class _FakeWallListing implements WallListing {
  _FakeWallListing(this.items) : info = WallInfo(total: items.length);
  final List<MediaCard> items;
  @override final WallInfo info;
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final end = (offset + limit).clamp(0, items.length);
    return Page(
      items: offset >= items.length ? const [] : items.sublist(offset, end),
      total: items.length,
      nextOffset: end < items.length ? end : null,
    );
  }
}

class _FakeWallData implements EmbyViewData {
  _FakeWallData({this.items = const [], this.facets = const WallFacets()});
  final List<MediaCard> items;
  final WallFacets facets;
  @override Future<WallListing> openWall(WallQuery query) async => _FakeWallListing(items);
  @override Future<WallFacets> wallFacets(WallQuery query) async => facets;
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MediaCard _card(String id, String title, {MediaKind kind = MediaKind.movie, MediaQuality? quality, Duration? duration}) =>
    MediaCard(
      id: id,
      kind: kind,
      title: title,
      year: 2024,
      score: 8.8,
      duration: duration ?? const Duration(minutes: 120),
      quality: quality,
      art: const CardArtwork(),
    );

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('detail hero action row shows ↺ only when resume progress exists and keeps focus on 2-step delete', (tester) async {
    _setSize(tester, const Size(1440, 900));
    final prefs = _MemPrefs();
    addTearDown(prefs.close);

    final movie = _card('m1', '星际穿越', duration: const Duration(minutes: 169));
    final resume = ResumeCard(
      card: movie,
      target: const PlayTarget(itemId: 'm1', startAt: Duration(minutes: 50)),
      position: const Duration(minutes: 50),
      duration: const Duration(minutes: 169),
    );

    Widget buildHero({ResumeCard? res, EvDownloadPhase dlPhase = EvDownloadPhase.idle, VoidCallback? onDelete}) => MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvDetailHero(
          detail: MediaDetail(card: movie, resume: res),
          people: const [],
          backdropCount: 3,
          backdropIndex: 0,
          onSelectBackdrop: (_) {},
          canTrailer: false,
          isTrailerClip: false,
          trailerLive: false,
          countdownSeconds: 0,
          countdownTotalSeconds: 0,
          onToggleTrailer: () {},
          onPlay: (_, _, _) {},
          downloadPhase: dlPhase,
          onConfirmDeleteDownload: onDelete,
        ),
      ),
    );

    // No resume -> no ↺ button, no backdrop dots.
    await tester.pumpWidget(buildHero(res: null));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_detail_play_btn')), findsOneWidget);
    expect(find.byKey(const Key('ev_detail_restart_btn')), findsNothing);
    expect(find.byKey(const Key('ev_detail_bg_dot_0')), findsNothing);
    expect(find.byKey(const Key('ev_detail_movie_remaining')), findsNothing);

    // With resume -> ↺ appears and remaining time appears in meta line.
    var deleted = 0;
    await tester.pumpWidget(buildHero(res: resume, dlPhase: EvDownloadPhase.downloaded, onDelete: () => deleted++));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_detail_restart_btn')), findsOneWidget);
    expect(find.byKey(const Key('ev_detail_movie_remaining')), findsOneWidget);

    // Focus download button, press Enter twice -> armedDelete then confirmDelete without losing focus.
    final dlFocus = Focus.of(tester.element(find.descendant(
      of: find.byKey(const Key('ev_detail_download_btn')),
      matching: find.byType(GestureDetector),
    )));
    dlFocus.requestFocus();
    await tester.pump();
    expect(dlFocus.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(dlFocus.hasFocus, isTrue);
    expect(deleted, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(dlFocus.hasFocus, isTrue);
    expect(deleted, 1);
  });

  testWidgets('series season tabs show ✓ for completed seasons and played/total for current season', (tester) async {
    _setSize(tester, const Size(1440, 900));
    final prefs = _MemPrefs();
    addTearDown(prefs.close);

    const s1 = SeasonSummary(id: 'sea1', name: '第 1 季', number: 1, total: 10, playedCount: 10);
    const s2 = SeasonSummary(id: 'sea2', name: '第 2 季', number: 2, total: 10, playedCount: 3);
    const s3 = SeasonSummary(id: 'sea3', name: '第 3 季', number: 3, total: 10, playedCount: 0);

    await tester.pumpWidget(MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvDetailEpisodesSection(
          seriesId: 'tv1',
          seriesTitle: '权力的游戏',
          seasons: const [s1, s2, s3],
          selectedSeasonIndex: 1,
          seasonEpisodes: null,
          loadingEpisodes: false,
          hideUnwatchedOverview: false,
          subtitlesEnabled: false,
          availabilityByEpisode: const {},
          activeSeasonJob: null,
          completedJobEpisodeIds: const {},
          quotingSeason: false,
          onSelectSeason: (_) {},
          onRequestSeasonQuote: () {},
          onCancelSeasonJob: (_) {},
          onCancelEpisodeJob: (_, _) {},
          onPlayEpisode: (_, _) {},
          onEpisodeHoverChanged: (_, _) {},
          onEpisodeFocusChanged: (_, _) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Completed S1 shows check icon.
    expect(
      find.descendant(of: find.byKey(const Key('ev_detail_season_tab_sea1')), matching: find.byType(EvIcon)),
      findsOneWidget,
    );
    // Current S2 shows "3 / 10".
    expect(
      find.descendant(of: find.byKey(const Key('ev_detail_season_tab_sea2')), matching: find.text('3 / 10')),
      findsOneWidget,
    );
    // Unselected S3 does not show "0 / 10".
    expect(
      find.descendant(of: find.byKey(const Key('ev_detail_season_tab_sea3')), matching: find.text('0 / 10')),
      findsNothing,
    );
  });

  testWidgets('spec badges are unified via media_spec_badges in detail hero and version popover (no header, check only)', (tester) async {
    _setSize(tester, const Size(1440, 900));
    final prefs = _MemPrefs();
    addTearDown(prefs.close);

    const v4k = MediaVersion(
      id: 'v1',
      name: '4K Remux',
      resolution: '4K',
      width: 3840,
      height: 2160,
      videoRange: 'Dolby Vision',
      videoCodec: 'HEVC',
      audioLabel: 'Dolby Atmos',
      sizeBytes: 60 * 1024 * 1024 * 1024,
    );
    const v1080 = MediaVersion(
      id: 'v2',
      name: '1080p BluRay',
      resolution: '1080p',
      width: 1920,
      height: 1080,
      videoRange: 'HDR10+',
      videoCodec: 'H264',
      audioLabel: 'DTS 5.1',
    );
    expect(loadingSpecBadges(v4k), [MediaSpecBadge.uhd4k, MediaSpecBadge.dolbyVision, MediaSpecBadge.dolbyAtmos]);
    expect(loadingSpecBadges(v1080), [MediaSpecBadge.hdr10Plus]);

    await tester.pumpWidget(MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvVersionPopover(
          versions: const [v4k, v1080],
          activeVersion: v4k,
          defaultRule: DefaultVersionRule.bestQuality,
          warnHighBitrate: false,
          anchorRect: const Rect.fromLTWH(80, 600, 200, 48),
          onSelect: (_) {},
          onOpenPlaySettings: () {},
          onDismiss: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Header and "正在用" pill are removed; active version shows check icon only.
    expect(find.text('选择版本'), findsNothing);
    expect(find.text('正在用'), findsNothing);
    expect(
      find.descendant(of: find.byKey(const Key('ev_version_row_v1')), matching: find.byKey(const Key('ev_spec_badge_uhd4k'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('ev_version_row_v1')), matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('ev_version_row_v1')), matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('ev_version_row_v2')), matching: find.byKey(const Key('ev_spec_badge_hdr10Plus'))),
      findsOneWidget,
    );
  });

  testWidgets('quicklook focuses ▶ on open and closes via ×, Space, and Back/Esc', (tester) async {
    _setSize(tester, const Size(1440, 900));
    final prefs = _MemPrefs(const LocalPreferences(backgroundVideo: false));
    final accounts = _MemAccounts();
    final stage = EvStageController();
    final shell = EvShellController();
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1');
    final immersion = Immersion(stage: stage, services: services);
    final controller = EvQuickLookController();
    addTearDown(() async {
      controller.dispose();
      immersion.dispose();
      stage.dispose();
      shell.dispose();
      await prefs.close();
      await accounts.close();
    });

    final movie = _card('q1', '沙丘 2', quality: const MediaQuality(resolution: '4K', videoRange: 'Dolby Vision'));
    await tester.pumpWidget(MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvScope(
          services: services,
          stage: stage,
          immersion: immersion,
          shell: shell,
          child: EvQuickLookHost(controller: controller, child: const SizedBox.expand()),
        ),
      ),
    ));

    // Open -> focus lands on ▶.
    controller.open(EvQuickLookTarget(card: movie));
    await tester.pumpAndSettle();
    expect(controller.isOpen, isTrue);
    final playBtn = tester.widget<EvPlayButton>(find.byKey(const Key('ev_quicklook_play_btn')));
    expect(playBtn.focusNode?.hasFocus, isTrue);

    // Close via × button.
    await tester.tap(find.byKey(const Key('ev_quicklook_close_btn')));
    await tester.pumpAndSettle();
    expect(controller.isOpen, isFalse);

    // Close via Space.
    controller.open(EvQuickLookTarget(card: movie));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(controller.isOpen, isFalse);

    // Close via Esc/Back.
    controller.open(EvQuickLookTarget(card: movie));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(controller.isOpen, isFalse);
  });

  test('wall grid metrics yield >= 6 columns at 1920px big screen and keep 6 columns at 1440px desktop', () {
    final bigScale = EvScale.fromSize(const Size(1920, 1080), sizeClass: EvSizeClass.big);
    final bigMetrics = EvWallGridMetrics.compute(viewportWidth: 1920, scale: bigScale, gridTopOffset: 0);
    expect(bigMetrics.crossAxisCount, greaterThanOrEqualTo(6));

    final deskScale = EvScale.fromSize(const Size(1440, 900), sizeClass: EvSizeClass.desk);
    final deskMetrics = EvWallGridMetrics.compute(viewportWidth: 1440, scale: deskScale, gridTopOffset: 0);
    expect(deskMetrics.crossAxisCount, 6);
  });

  test('wall genre chip resolves merged comma-separated IDs regardless of order', () {
    const facets = [
      FacetOption<String>(value: '73,597', label: '科幻', count: 116),
      FacetOption<String>(value: '42', label: '动作', count: 80),
    ];
    expect(resolveWallGenreLabel('597,73', facets), '科幻');
    expect(resolveWallGenreLabel('73,597', facets), '科幻');
    expect(resolveWallGenreLabel('597,73', const [], wallTitle: '电影 · 科幻'), '科幻');
    expect(resolveWallGenreLabel('597,73', const [], facetsLoading: true), isNull);
    expect(sameWallGenreId('597,73', '73,597'), isTrue);
  });

  testWidgets('wall page resolves all 6 FeatureWallScope titles via featuredWallTitle when title is omitted', (tester) async {
    _setSize(tester, const Size(1440, 900));
    final prefs = _MemPrefs();
    final accounts = _MemAccounts();
    final stage = EvStageController();
    final shell = EvShellController();
    final data = _FakeWallData(items: [_card('f1', '测试片')]);
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1', data: data);
    final immersion = Immersion(stage: stage, services: services);
    addTearDown(() async {
      immersion.dispose();
      stage.dispose();
      shell.dispose();
      await prefs.close();
      await accounts.close();
    });

    for (final feature in kFeaturedWallOrder) {
      await tester.pumpWidget(MaterialApp(
        home: EvThemeScope(
          preferences: prefs,
          child: EvScope(
            services: services,
            stage: stage,
            immersion: immersion,
            shell: shell,
            child: EvWallPage(
              key: ValueKey('wall_${feature.name}'),
              initialQuery: (
                scope: WallScope.feature(feature),
                sort: WallSort.title,
                sortOrder: null,
                watched: WatchFilter.all,
                genreId: null,
                years: null,
                technology: null,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_wall_title')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('ev_wall_title'))).data, featuredWallTitle(feature));
    }
  });

  testWidgets('EvUsersPage gives initial focus to a profile tile on big screen entry', (tester) async {
    _setSize(tester, const Size(1920, 1080));
    final prefs = _MemPrefs(const LocalPreferences(uiSize: UiSizePreference.big));
    const p1 = AccountProfile(id: 'u1', displayName: '影迷甲');
    const p2 = AccountProfile(id: 'u2', displayName: '影迷乙');
    final accounts = _MemAccounts(const [p1, p2], p1);
    final stage = EvStageController();
    final shell = EvShellController();
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 's1');
    final immersion = Immersion(stage: stage, services: services);
    addTearDown(() async {
      immersion.dispose();
      stage.dispose();
      shell.dispose();
      await prefs.close();
      await accounts.close();
    });

    await tester.pumpWidget(MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvScope(
          services: services,
          stage: stage,
          immersion: immersion,
          shell: shell,
          child: const EvUsersPage(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final tileFinder = find.byKey(const Key('ev_users_profile_u1'));
    expect(tileFinder, findsOneWidget);
    final focusWidget = tester.widget<Focus>(
      find.descendant(of: tileFinder, matching: find.byType(Focus)).first,
    );
    expect(focusWidget.focusNode?.hasFocus, isTrue);
  });

  testWidgets('R5 detail action order (play -> restart -> version -> subtitle -> fav -> played -> download) matches ArrowRight/Left focus traversal across optional combinations', (tester) async {
    _setSize(tester, const Size(1728, 945));
    final prefs = _MemPrefs();
    addTearDown(prefs.close);

    final movie = _card(
      'm_ord',
      '沙丘',
      duration: const Duration(minutes: 155),
      quality: const MediaQuality(resolution: '4K', videoRange: 'Dolby Vision', audioLabel: 'Dolby Atmos'),
    );
    final resume = ResumeCard(
      card: movie,
      position: const Duration(minutes: 40),
      duration: const Duration(minutes: 155),
      target: const PlayTarget(itemId: 'm_ord', startAt: Duration(minutes: 40)),
    );
    const v4k = MediaVersion(
      id: 'v1',
      name: '4K DV',
      resolution: '4K',
      width: 3840,
      height: 2160,
      videoRange: 'Dolby Vision',
      videoCodec: 'HEVC',
      audioLabel: 'Dolby Atmos',
    );
    final playFocus = FocusNode();
    addTearDown(playFocus.dispose);

    Future<void> verifyOrder({
      required bool withResume,
      required bool withVersion,
      required bool withSubtitle,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: EvThemeScope(
          preferences: prefs,
          child: EvFocusRoot(
            child: EvDetailHero(
              detail: MediaDetail(
                card: movie,
                resume: withResume ? resume : null,
                versions: withVersion ? const [v4k, v4k] : const [v4k],
              ),
              quality: movie.quality,
              people: const [],
              backdropCount: 1,
              backdropIndex: 0,
              onSelectBackdrop: (_) {},
              canTrailer: false,
              isTrailerClip: false,
              trailerLive: false,
              countdownSeconds: 0,
              countdownTotalSeconds: 0,
              onToggleTrailer: () {},
              onPlay: (_, _, _) {},
              playFocusNode: playFocus,
              versionCount: withVersion ? 2 : 1,
              activeVersion: withVersion ? v4k : null,
              onOpenVersionPicker: withVersion ? (_) {} : null,
              showSubtitlePicker: withSubtitle,
              subtitleChipLabel: '简中',
              onOpenSubtitlePicker: withSubtitle ? (_) {} : null,
              onToggleFavorite: () {},
              onTogglePlayed: () {},
              showDownload: true,
              onStartDownload: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final expectedKeys = <String>[
        'ev_detail_play_btn',
        if (withResume) 'ev_detail_restart_btn',
        if (withVersion) 'ev_detail_version_btn',
        if (withSubtitle) 'ev_detail_sub_btn',
        'ev_detail_favorite_btn',
        'ev_detail_played_btn',
        'ev_detail_download_btn',
      ];
      // Visual left-to-right order matches expectedKeys.
      final centers = [for (final k in expectedKeys) tester.getCenter(find.byKey(Key(k))).dx];
      for (var i = 1; i < centers.length; i++) {
        expect(centers[i], greaterThan(centers[i - 1]), reason: 'expected ${expectedKeys[i]} right of ${expectedKeys[i - 1]}');
      }

      // Keyboard ArrowRight / ArrowLeft focus traversal matches the same sequence.
      playFocus.requestFocus();
      await tester.pump();
      bool isFocusedKey(String key) {
        final primary = FocusManager.instance.primaryFocus;
        if (primary == null || primary.context == null) return false;
        return find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byWidgetPredicate((w) => w is Focus && w.focusNode == primary),
        ).evaluate().isNotEmpty ||
            tester.element(find.byKey(Key(key))) == primary.context ||
            find.ancestor(of: find.byElementPredicate((e) => e == primary.context), matching: find.byKey(Key(key))).evaluate().isNotEmpty;
      }

      expect(isFocusedKey(expectedKeys.first), isTrue);
      for (var i = 1; i < expectedKeys.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(isFocusedKey(expectedKeys[i]), isTrue, reason: 'ArrowRight step $i should focus ${expectedKeys[i]}');
      }
      for (var i = expectedKeys.length - 2; i >= 0; i--) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(isFocusedKey(expectedKeys[i]), isTrue, reason: 'ArrowLeft step $i should focus ${expectedKeys[i]}');
      }
    }

    await verifyOrder(withResume: true, withVersion: true, withSubtitle: true);
    await verifyOrder(withResume: false, withVersion: true, withSubtitle: true);
    await verifyOrder(withResume: true, withVersion: false, withSubtitle: true);
    await verifyOrder(withResume: true, withVersion: true, withSubtitle: false);
    await verifyOrder(withResume: false, withVersion: false, withSubtitle: false);
  });

  testWidgets('R5 version button shows 4K + Dolby Vision spec badges with clear semantics and deduplicates detail info row', (tester) async {
    _setSize(tester, const Size(1728, 945));
    final prefs = _MemPrefs();
    addTearDown(prefs.close);

    final movie = _card(
      'm_ver',
      '沙丘',
      duration: const Duration(minutes: 155),
      quality: const MediaQuality(resolution: '4K', videoRange: 'Dolby Vision', audioLabel: 'Dolby Atmos'),
    );
    const v4kDv = MediaVersion(
      id: 'v1',
      name: '4K DV',
      resolution: '4K',
      width: 3840,
      height: 2160,
      videoRange: 'Dolby Vision',
      videoCodec: 'HEVC',
      audioLabel: 'Dolby Atmos',
    );
    var versionOpened = 0;

    Widget buildHero({required int versionCount}) => MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: EvDetailHero(
          detail: MediaDetail(
            card: movie,
            versions: versionCount > 1 ? const [v4kDv, v4kDv] : const [v4kDv],
          ),
          quality: movie.quality,
          people: const [],
          backdropCount: 1,
          backdropIndex: 0,
          onSelectBackdrop: (_) {},
          canTrailer: false,
          isTrailerClip: false,
          trailerLive: false,
          countdownSeconds: 0,
          countdownTotalSeconds: 0,
          onToggleTrailer: () {},
          onPlay: (_, _, _) {},
          versionCount: versionCount,
          activeVersion: versionCount > 1 ? v4kDv : null,
          onOpenVersionPicker: (_) => versionOpened++,
        ),
      ),
    );

    // 1. Multi-version: version button renders 4K + DV badges (no list icon, no text '4K · 杜比视界'),
    //    semantics clearly states '版本：4K 杜比视界', and meta line only retains Atmos audio badge.
    await tester.pumpWidget(buildHero(versionCount: 2));
    await tester.pumpAndSettle();

    final verBtn = find.byKey(const Key('ev_detail_version_btn'));
    final metaLine = find.byKey(const Key('ev_detail_meta'));
    expect(verBtn, findsOneWidget);
    expect(find.descendant(of: verBtn, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
    expect(find.descendant(of: verBtn, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
    expect(find.descendant(of: verBtn, matching: find.textContaining('·')), findsNothing);
    expect(
      find.descendant(
        of: verBtn,
        matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.list),
      ),
      findsNothing,
    );
    final verSem = tester.getSemantics(verBtn);
    expect(verSem.label, contains('版本：4K 杜比视界'));

    // Meta line deduplicates resolution/HDR and keeps only Atmos audio badge.
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsNothing);
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsNothing);
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))), findsOneWidget);

    await tester.tap(verBtn);
    await tester.pump();
    expect(versionOpened, 1);

    // 2. Single-version (no version button): meta line keeps full 4K + DV + Atmos badges.
    await tester.pumpWidget(buildHero(versionCount: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_detail_version_btn')), findsNothing);
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
    expect(find.descendant(of: metaLine, matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))), findsOneWidget);
  });

  testWidgets('R5 subtitle chip matches sibling button glass surface in cinema and 0.625rem radius in paper', (tester) async {
    _setSize(tester, const Size(1728, 945));
    final movie = _card('m_sub', '沙丘');
    const v4k = MediaVersion(id: 'v1', name: '4K', resolution: '4K', width: 3840, height: 2160);

    Future<void> pumpTheme(ThemeMode mode) async {
      final prefs = _MemPrefs(LocalPreferences(theme: mode));
      addTearDown(prefs.close);
      await tester.pumpWidget(MaterialApp(
        home: EvThemeScope(
          preferences: prefs,
          child: EvDetailHero(
            detail: MediaDetail(card: movie, versions: const [v4k, v4k]),
            people: const [],
            backdropCount: 1,
            backdropIndex: 0,
            onSelectBackdrop: (_) {},
            canTrailer: false,
            isTrailerClip: false,
            trailerLive: false,
            countdownSeconds: 0,
            countdownTotalSeconds: 0,
            onToggleTrailer: () {},
            onPlay: (_, _, _) {},
            versionCount: 2,
            activeVersion: v4k,
            onOpenVersionPicker: (_) {},
            showSubtitlePicker: true,
            subtitleChipLabel: '简中',
            onOpenSubtitlePicker: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    // Cinema: EvGlass with t.glass color and 999 pill radius matching EvVersionButton.
    await pumpTheme(ThemeMode.cinema);
    final subGlass = tester.widget<EvGlass>(
      find.descendant(of: find.byKey(const Key('ev_detail_sub_btn')), matching: find.byType(EvGlass)),
    );
    final verGlass = tester.widget<EvGlass>(
      find.descendant(of: find.byKey(const Key('ev_detail_version_btn')), matching: find.byType(EvGlass)),
    );
    expect(subGlass.color, verGlass.color);
    expect(subGlass.borderRadius, verGlass.borderRadius);

    // Paper: AnimatedContainer with 0.625rem corner radius matching EvVersionButton.
    await pumpTheme(ThemeMode.paper);
    final subBox = tester.widget<AnimatedContainer>(
      find.descendant(of: find.byKey(const Key('ev_detail_sub_btn')), matching: find.byType(AnimatedContainer)),
    ).decoration! as BoxDecoration;
    final verBox = tester.widget<AnimatedContainer>(
      find.descendant(of: find.byKey(const Key('ev_detail_version_btn')), matching: find.byType(AnimatedContainer)),
    ).decoration! as BoxDecoration;
    final scale = EvScale.fromSize(const Size(1728, 945), quietNav: true);
    expect(subBox.borderRadius, BorderRadius.circular(scale.rem(0.625)));
    expect(subBox.borderRadius, verBox.borderRadius);
    expect(subBox.color, verBox.color);
  });

  testWidgets('R5 paper theme: bold shelf header weight, serif wordmark over image logo on detail, and terracotta dot on topbar search icon', (tester) async {
    _setSize(tester, const Size(1728, 945));
    final paperPrefs = _MemPrefs(const LocalPreferences(theme: ThemeMode.paper));
    final cinemaPrefs = _MemPrefs(const LocalPreferences(theme: ThemeMode.cinema));
    addTearDown(() async {
      await paperPrefs.close();
      await cinemaPrefs.close();
    });

    final movieWithLogo = MediaCard(
      id: 'm_logo',
      kind: MediaKind.movie,
      libraryId: 'movie',
      title: '盗梦空间',
      year: 2010,
      art: CardArtwork(
        logo: _LogoArtworkRef('logo_m_logo'),
      ),
    );

    Widget buildScene(EmbyViewPreferences prefs) => MaterialApp(
      home: EvThemeScope(
        preferences: prefs,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const EvTopBar(onSearchTap: _noop),
            const EvShelfHeader(title: '继续观看', showAllLabel: ''),
            Expanded(
              child: EvDetailHero(
                detail: MediaDetail(card: movieWithLogo),
                people: const [],
                backdropCount: 1,
                backdropIndex: 0,
                onSelectBackdrop: (_) {},
                canTrailer: false,
                isTrailerClip: false,
                trailerLive: false,
                countdownSeconds: 0,
                countdownTotalSeconds: 0,
                onToggleTrailer: () {},
                onPlay: (_, _, _) {},
              ),
            ),
          ],
        ),
      ),
    );

    // Paper theme: shelf title uses shelfStyle (w600), detail uses serif wordmark (no image logo),
    // topbar search icon has active terracotta dot.
    await tester.pumpWidget(buildScene(paperPrefs));
    await tester.pumpAndSettle();
    final paperShelfText = tester.widget<Text>(find.text('继续观看'));
    expect(paperShelfText.style?.fontWeight, FontWeight.w600);
    expect(paperShelfText.style?.fontFamily, EvTheme.paper.shelfFamily);
    expect(find.byKey(const Key('ev_detail_wordmark')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ev_detail_logo_test_logo_m_logo')), findsNothing);
    final paperSearchIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('ev_topbar_search')), matching: find.byType(EvIcon)),
    );
    expect(paperSearchIcon.active, isTrue);

    // Cinema theme: detail still displays image logo, topbar search icon stays clean when inactive.
    await tester.pumpWidget(buildScene(cinemaPrefs));
    // Decode the logo for real; while it is loading a text title stands in for it.
    await tester.runAsync(
      () => precacheImage(movieWithLogo.art.logo!.image, tester.element(find.byType(EvDetailHero))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('ev_detail_logo_test_logo_m_logo')), findsOneWidget);
    expect(find.byKey(const Key('ev_detail_wordmark')), findsNothing);
    final cinemaSearchIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('ev_topbar_search')), matching: find.byType(EvIcon)),
    );
    expect(cinemaSearchIcon.active, isFalse);
  });
}

void _noop() {}

final _kTestPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _LogoArtworkRef implements ArtworkRef {
  _LogoArtworkRef(this.id)
    : cacheKey = 'test_$id',
      image = MemoryImage(_kTestPng);
  @override
  final String id, cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  double? get aspectRatio => 3.0;
  @override
  int? get width => 300;
  @override
  int? get height => 100;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
}
