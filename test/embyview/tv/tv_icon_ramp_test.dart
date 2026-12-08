import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/detail/ev_tv_detail_sections.dart';
import 'package:moonfin/embyview/ui/tv/home/ev_tv_home_stage.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

Widget _wrapTv(
  Widget child, {
  ThemeMode themeMode = ThemeMode.cinema,
  Size viewport = const Size(1920, 1080),
  bool withTvStrokeScope = true,
}) {
  Widget body = child;
  if (withTvStrokeScope) {
    body = EvIconStrokeScope(strokeScale: EvTvScale.iconStrokeScale, child: body);
  }
  return MediaQuery(
    data: MediaQueryData(size: viewport, devicePixelRatio: 1.0),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvThemeScope(themeMode: themeMode, child: body),
    ),
  );
}

void main() {
  test('EvTvType icon ramp scales from adjacent font size and button height', () {
    final scale = EvTvScale.fromViewport(const Size(1920, 1080));
    expect(EvTvScale.iconStrokeScale, 1.25);
    expect(scale.type.icon(scale.type.aux), 28.0);
    expect(scale.type.icon(scale.type.body), 32.0);
    expect(scale.type.icon(scale.type.label), 36.0);
    expect(scale.type.icon(scale.type.title), 48.0);
    expect(scale.type.marker(scale.type.aux), closeTo(19.6, 1e-6));
    expect(scale.type.marker(scale.type.body), closeTo(22.4, 1e-6));
    expect(scale.type.marker(scale.type.label), closeTo(25.2, 1e-6));
    expect(scale.type.star(scale.type.body), closeTo(27.2, 1e-6));
    expect(scale.type.star(scale.type.label), closeTo(30.6, 1e-6));
    expect(scale.type.iconButton(scale.dp(60)), 30.0);
    expect(scale.type.iconButton(scale.dp(72)), 36.0);
  });

  testWidgets('EvTvButton and EvTvTopBar icons match adjacent text font size and rules', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const zones = [
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 20, unit: '部'),
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 80, unit: '部'),
    ];

    await tester.pumpWidget(_wrapTv(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvTvTopBar(
            zones: zones,
            activeTabId: 'home',
            showBackButton: true,
            themeCapsule: const EvTvThemeCapsule(label: '主题曲'),
            onTabSelected: (_) {},
            onBackPressed: () {},
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvTvButton.primary(
                key: const Key('btn_pri_label'),
                icon: EvIcons.play,
                label: '立即播放',
                useLabelSize: true,
                onPressed: () {},
              ),
              EvTvButton.secondary(
                key: const Key('btn_sec_body'),
                icon: EvIcons.cc,
                label: '字幕',
                useLabelSize: false,
                onPressed: () {},
              ),
              EvTvButton.icon(
                key: const Key('btn_ico_round'),
                icon: EvIcons.plus,
                heightDu: 60,
                onPressed: () {},
              ),
            ],
          ),
        ],
      ),
    ));
    await tester.pump();

    // Top bar: active tab icon + icon-only tab icon both equal label font size (36),
    // active tab text weight is FontWeight.w500, back button icon is 0.5 * 56 = 28.
    final homeIcon = tester.widget<EvIcon>(find.byKey(const Key('ev_tv_tab_icon_home')));
    final animeIcon = tester.widget<EvIcon>(find.byKey(const Key('ev_tv_tab_icon_anime')));
    final homeLabel = tester.widget<Text>(find.byKey(const Key('ev_tv_tab_label_home')));
    expect(homeLabel.style?.fontSize, 36.0);
    expect(homeLabel.style?.fontWeight, FontWeight.w500);
    expect(homeIcon.size, homeLabel.style?.fontSize);
    expect(animeIcon.size, homeLabel.style?.fontSize);

    final backIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('ev_tv_topbar_back')), matching: find.byType(EvIcon)),
    );
    expect(backIcon.size, 28.0);

    final musicIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byType(EvTvThemeCapsule), matching: find.byType(EvIcon)),
    );
    final musicText = tester.widget<Text>(
      find.descendant(of: find.byType(EvTvThemeCapsule), matching: find.byType(Text)),
    );
    expect(musicIcon.size, musicText.style?.fontSize);

    // Buttons: paired icons match label font size; circular icon button is 0.5x button height.
    final priIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('btn_pri_label')), matching: find.byType(EvIcon)),
    );
    final priText = tester.widget<Text>(
      find.descendant(of: find.byKey(const Key('btn_pri_label')), matching: find.byType(Text)),
    );
    expect(priIcon.size, priText.style?.fontSize);
    expect(priIcon.size, 36.0);

    final secIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('btn_sec_body')), matching: find.byType(EvIcon)),
    );
    final secText = tester.widget<Text>(
      find.descendant(of: find.byKey(const Key('btn_sec_body')), matching: find.byType(Text)),
    );
    expect(secIcon.size, secText.style?.fontSize);
    expect(secIcon.size, 32.0);

    final roundIcon = tester.widget<EvIcon>(
      find.descendant(of: find.byKey(const Key('btn_ico_round')), matching: find.byType(EvIcon)),
    );
    expect(roundIcon.size, 30.0);
  });

  testWidgets('EvIconStrokeScope scales TV strokes by 1.25x while keeping default 1.0x for Mac/phone', (tester) async {
    await tester.pumpWidget(_wrapTv(
      const EvIcon(EvIcons.navHome, size: 24),
      withTvStrokeScope: false,
    ));
    var paint = tester.widget<CustomPaint>(find.byType(CustomPaint));
    expect((paint.painter as EvIconPainter).strokeScale, 1.0);

    for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
      await tester.pumpWidget(_wrapTv(
        const EvIcon(EvIcons.navHome, size: 36),
        themeMode: mode,
        withTvStrokeScope: true,
      ));
      paint = tester.widget<CustomPaint>(find.byType(CustomPaint));
      final painter = paint.painter as EvIconPainter;
      expect(painter.strokeScale, 1.25);
      expect(painter.isPaper, mode == ThemeMode.paper);
    }
  });

  testWidgets('Hero meta stays single-line without wrapping chips, and series detail omits duplicate season chip', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const seriesCard = MediaCard(
      id: 's_bb',
      kind: MediaKind.series,
      title: '绝命毒师',
      year: 2008,
      score: 8.9,
      genres: ['剧情', '犯罪', '惊悚'],
      rating: 'TV-MA',
      childCount: 5,
      quality: MediaQuality(resolution: '4K', videoRange: 'Dolby Vision', audioLabel: 'TrueHD 7.1'),
      art: CardArtwork(),
    );

    await tester.pumpWidget(_wrapTv(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 520,
            child: EvTvHomeStage(
              recommendations: const [HomeRecommendation(card: seriesCard, reason: RecommendationReason.daily)],
              preferences: const LocalPreferences(),
              enableAutoRotate: false,
            ),
          ),
          SizedBox(
            width: 960,
            child: EvTvDetailTitleAndMeta(
              detail: const MediaDetail(card: seriesCard, episodeCount: 62),
              seasonsCount: 5,
              totalEpisodes: 62,
            ),
          ),
        ],
      ),
    ));
    await tester.pump();

    // Home hero meta stays strictly single-line (height <= single row, never wrapped to 2 lines).
    final metaSize = tester.getSize(find.byKey(const Key('ev_tv_stage_meta')));
    expect(metaSize.height, lessThan(60.0));

    // Series detail shows '5 季 · 62 集' in meta, and does NOT emit a duplicate '5 季' chip.
    expect(find.text('5 季 · 62 集'), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_detail_chip_5 季')), findsNothing);
    expect(find.byKey(const Key('ev_tv_detail_chip_4K')), findsOneWidget);
  });

  testWidgets('EvTvSingleLineRow handles empty list, extreme narrow width, and overly-long single tag without overflow or wrap', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      // 1. Empty list
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: const EvTvSingleLineRow(key: Key('empty_row'), spacing: 12, children: []),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('empty_row'))), Size.zero);

      // 2. Extremely narrow width where even the first Row/Text item exceeds maxWidth
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 32),
            child: EvTvSingleLineRow(
              key: const Key('narrow_row'),
              spacing: 12,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    EvIcon(EvIcons.star, size: 28),
                    SizedBox(width: 6),
                    Text('8.9', style: TextStyle(fontSize: 32)),
                  ],
                ),
                const Text('2024', style: TextStyle(fontSize: 32)),
                const Text('4K', style: TextStyle(fontSize: 28)),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('narrow_row'))), Size.zero);
      expect(find.semantics.byLabel('8.9'), findsNothing);
      expect(find.semantics.byLabel('2024'), findsNothing);

      // 3. Overly-long single non-pinned tag is omitted cleanly without wrapping or overflowing
      const longLabel = '这是一段非常非常非常非常长远超容器宽度的单个标签文字';
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: const EvTvSingleLineRow(
              key: Key('long_non_pinned'),
              children: [Text(longLabel, style: TextStyle(fontSize: 32))],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('long_non_pinned'))), Size.zero);
      expect(find.semantics.byLabel(longLabel), findsNothing);

      // 4. Overly-long single pinned tag truncates on one line with ellipsis (no wrap / no overflow)
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: const EvTvSingleLineRow(
              key: Key('long_pinned'),
              items: [
                EvTvSingleLineItem(
                  pinned: true,
                  child: Text(longLabel, style: TextStyle(fontSize: 32, height: 1.1)),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final pinnedSize = tester.getSize(find.byKey(const Key('long_pinned')));
      expect(pinnedSize.width, lessThanOrEqualTo(160.0));
      expect(pinnedSize.height, lessThan(60.0));
      expect(find.semantics.byLabel(longLabel), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('EvTvSingleLineRow excludes omitted items from focus tree while keeping visible/pinned items focusable', (tester) async {
    final semantics = tester.ensureSemantics();
    final firstNode = FocusNode(debugLabel: 'first_item');
    final omittedNode = FocusNode(debugLabel: 'omitted_item');
    addTearDown(() {
      firstNode.dispose();
      omittedNode.dispose();
    });

    Widget buildAtWidth(double width) => _wrapTv(
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: EvTvSingleLineRow(
            spacing: 12,
            items: [
              EvTvSingleLineItem(
                child: EvTvFocusable(
                  key: const Key('focus_first'),
                  kind: EvTvFocusKind.button,
                  focusNode: firstNode,
                  semanticLabel: '第一项',
                  onSelect: () {},
                  builder: (_, _) => const SizedBox(width: 120, height: 40, child: Text('第一项')),
                ),
              ),
              EvTvSingleLineItem(
                child: EvTvFocusable(
                  key: const Key('focus_omitted'),
                  kind: EvTvFocusKind.button,
                  focusNode: omittedNode,
                  semanticLabel: '被省略项',
                  onSelect: () {},
                  builder: (_, _) => const SizedBox(width: 120, height: 40, child: Text('被省略项')),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // Initially wide enough for both: second item can receive focus.
      await tester.pumpWidget(buildAtWidth(300));
      await tester.pump();
      expect(firstNode.canRequestFocus, isTrue);
      expect(omittedNode.canRequestFocus, isTrue);
      omittedNode.requestFocus();
      await tester.pump();
      expect(omittedNode.hasFocus, isTrue);

      // Narrow to 150: second item is omitted -> loses focus, cannot request focus, absent from semantics.
      await tester.pumpWidget(buildAtWidth(150));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(firstNode.canRequestFocus, isTrue);
      expect(omittedNode.hasFocus, isFalse);
      expect(omittedNode.canRequestFocus, isFalse);
      omittedNode.requestFocus();
      await tester.pump();
      expect(omittedNode.hasFocus, isFalse);
      expect(find.semantics.byLabel('被省略项'), findsNothing);
      expect(find.semantics.byLabel('第一项'), findsAtLeast(1));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Movie detail keeps collection link visible and focusable at narrow width while omitting quality chips', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();

    final collNode = FocusNode(debugLabel: 'coll_link_node');
    addTearDown(collNode.dispose);
    var opened = false;

    const movieCard = MediaCard(
      id: 'm_lotr',
      kind: MediaKind.movie,
      title: '指环王：王者归来',
      year: 2003,
      score: 9.3,
      genres: ['剧情', '奇幻', '冒险'],
      duration: Duration(minutes: 201),
      quality: MediaQuality(resolution: '4K', videoRange: 'Dolby Vision', audioLabel: 'TrueHD 7.1 Atmos'),
      art: CardArtwork(),
    );
    const detail = MediaDetail(
      card: movieCard,
      collection: CollectionMembership(
        id: 'col_lotr',
        name: '指环王中土世界加长典藏版三部曲系列',
        position: 3,
        total: 3,
      ),
    );

    try {
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: EvTvDetailTitleAndMeta(
              detail: detail,
              collectionLinkFocusNode: collNode,
              onOpenCollection: () => opened = true,
            ),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      // Collection link is pinned: stays visible, single-line, and focusable even when badges overflow.
      expect(find.semantics.byLabel('指环王中土世界加长典藏版三部曲系列 第 3 部'), findsOneWidget);
      final badgesSize = tester.getSize(find.byKey(const Key('ev_tv_detail_badges')));
      expect(badgesSize.width, lessThanOrEqualTo(360.0));
      expect(badgesSize.height, lessThan(60.0));
      expect(collNode.canRequestFocus, isTrue);
      collNode.requestFocus();
      await tester.pump();
      expect(collNode.hasFocus, isTrue);

      // At least one non-pinned quality chip was omitted to make room for the collection link.
      expect(find.semantics.byLabel('全景声'), findsNothing);
      expect(opened, isFalse);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Series detail prioritizes season span in crowded meta row while deduplicating season chip', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();

    const seriesCard = MediaCard(
      id: 's_bb_crowded',
      kind: MediaKind.series,
      title: '绝命毒师',
      year: 2008,
      score: 8.9,
      genres: ['剧情', '犯罪', '惊悚'],
      rating: 'TV-MA',
      childCount: 5,
      quality: MediaQuality(resolution: '1080p', audioLabel: '5.1'),
      art: CardArtwork(),
    );

    try {
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: const EvTvDetailTitleAndMeta(
              detail: MediaDetail(card: seriesCard, episodeCount: 62),
              seasonsCount: 5,
              totalEpisodes: 62,
            ),
          ),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      final metaSize = tester.getSize(find.byKey(const Key('ev_tv_detail_meta')));
      expect(metaSize.width, lessThanOrEqualTo(460.0));
      expect(metaSize.height, lessThan(60.0));

      // Season span ('5 季 · 62 集') stays visible even when genres and rating must be omitted.
      expect(find.semantics.byLabel('5 季 · 62 集'), findsOneWidget);
      expect(find.semantics.byLabel('剧情 / 犯罪 / 惊悚'), findsNothing);
      expect(find.semantics.byLabel('TV-MA'), findsNothing);
      // No duplicate '5 季' chip in the badge row.
      expect(find.byKey(const Key('ev_tv_detail_chip_5 季')), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('EvTvSingleLineRow avoids priority inversion within same tier while stopOnFirstOverflow keeps contiguous prefix', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      // Priority mode (detail): remaining 100 -> score (prio 1, w 110) omitted,
      // year (prio 1, w 80) retained, rating (prio -1, w 60) omitted.
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: EvTvSingleLineRow(
              key: const Key('prio_no_inversion'),
              spacing: 10,
              items: [
                EvTvSingleLineItem(
                  priority: 1,
                  child: SizedBox(width: 110, height: 32, child: Semantics(label: '评分', child: const SizedBox.expand())),
                ),
                EvTvSingleLineItem(
                  priority: 1,
                  child: SizedBox(width: 80, height: 32, child: Semantics(label: '年份', child: const SizedBox.expand())),
                ),
                EvTvSingleLineItem(
                  priority: -1,
                  child: SizedBox(width: 60, height: 32, child: Semantics(label: '评级', child: const SizedBox.expand())),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.semantics.byLabel('评分'), findsNothing);
      expect(find.semantics.byLabel('年份'), findsOneWidget);
      expect(find.semantics.byLabel('评级'), findsNothing);

      // Contiguous prefix mode (home stage with leading separators): first overflow stops all later items.
      await tester.pumpWidget(_wrapTv(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: EvTvSingleLineRow(
              key: const Key('contiguous_prefix'),
              spacing: 10,
              stopOnFirstOverflow: true,
              children: [
                SizedBox(width: 110, height: 32, child: Semantics(label: '首项', child: const SizedBox.expand())),
                SizedBox(width: 60, height: 32, child: Semantics(label: '次项', child: const SizedBox.expand())),
              ],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('contiguous_prefix'))), Size.zero);
      expect(find.semantics.byLabel('首项'), findsNothing);
      expect(find.semantics.byLabel('次项'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });
}
