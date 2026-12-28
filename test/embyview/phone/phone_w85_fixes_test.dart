import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/phone/collection/phone_collection_page.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_page.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_controls.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_subtitles.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_anki_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/shell/phone_shell.dart';
import 'package:moonfin/embyview/ui/phone/users/phone_users_page.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

Widget _wrap({
  required ThemeMode themeMode,
  required Widget child,
  Size size = const Size(390, 844),
  EdgeInsets padding = const EdgeInsets.only(top: 44, bottom: 24),
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(size: size, padding: padding),
      child: EvThemeScope(themeMode: themeMode, child: child),
    ),
  );
}

SystemUiOverlayStyle _topOverlayStyle(WidgetTester tester) {
  final regions = tester
      .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
        find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      )
      .toList();
  expect(regions, isNotEmpty);
  return regions.last.value;
}

final _fakeBackdrop = MemoryImage(
  Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]),
);

void main() {
  group('W8.5 status bar icon brightness', () {
    test('phoneSystemUiOverlayStyle resolves paper vs cinema and dark top', () {
      const paper = EvTheme.paper;
      const cinema = EvTheme.cinema;

      final paperLightTop = phoneSystemUiOverlayStyle(paper);
      expect(paperLightTop.statusBarIconBrightness, Brightness.dark);
      expect(paperLightTop.systemNavigationBarIconBrightness, Brightness.dark);

      final paperDarkTop = phoneSystemUiOverlayStyle(
        paper,
        hasDarkTopBackdrop: true,
      );
      expect(paperDarkTop.statusBarIconBrightness, Brightness.light);
      expect(paperDarkTop.systemNavigationBarIconBrightness, Brightness.dark);

      final cinemaLightTop = phoneSystemUiOverlayStyle(cinema);
      expect(cinemaLightTop.statusBarIconBrightness, Brightness.light);
      expect(cinemaLightTop.systemNavigationBarIconBrightness, Brightness.light);
    });

    testWidgets('light paper pages use dark status bar icons and switch with theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: const PhoneShellScaffold(body: SizedBox.expand()),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.cinema,
          child: const PhoneShellScaffold(body: SizedBox.expand()),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.light);
    });

    testWidgets('home and detail with top backdrop use dark icons in paper and light icons in cinema', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: PhoneHomePage(
            state: PhoneHomeState(
              hero: PhoneHomeHero(
                card: const MediaCard(
                  id: '1',
                  title: 'Test Movie',
                  kind: MediaKind.movie,
                ),
                metaItems: const ['2024'],
                backdrop: _fakeBackdrop,
              ),
            ),
          ),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: PhoneDetailPage(
            state: PhoneDetailState(
              card: const MediaCard(
                id: 'm1',
                title: 'Test Movie',
                kind: MediaKind.movie,
              ),
              backdrop: _fakeBackdrop,
            ),
          ),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.cinema,
          child: PhoneHomePage(
            state: PhoneHomeState(
              hero: PhoneHomeHero(
                card: const MediaCard(
                  id: '1',
                  title: 'Test Movie',
                  kind: MediaKind.movie,
                ),
                metaItems: const ['2024'],
                backdrop: _fakeBackdrop,
              ),
            ),
          ),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.light);
    });

    testWidgets('settings, anki, and users pages use dark icons in paper', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: const PhoneSettingsPage(state: PhoneSettingsState()),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: const PhoneAnkiSettingsPage(state: PhoneAnkiSettingsState()),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: const PhoneUsersPage(state: PhoneUsersState()),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);
    });

    testWidgets('returning from cinema player overlay restores paper dark icons', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: Navigator(
            key: navKey,
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) =>
                  const PhoneShellScaffold(body: SizedBox.expand()),
            ),
          ),
        ),
      );
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

      navKey.currentState!.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: PhoneSystemUiRegion(
              hasDarkTopBackdrop: true,
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.light);

      navKey.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 900));
      expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);
    });

    testWidgets(
      'paper detail and collection keep dark status bar icons over top brightening layer and after scrolling',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final episodes = [
          for (var i = 1; i <= 12; i++)
            PhoneDetailEpisode(
              id: 'ep_$i',
              number: i,
              title: '第 $i 集',
              meta: '24 分',
            ),
        ];

        await tester.pumpWidget(
          _wrap(
            themeMode: ThemeMode.paper,
            child: PhoneDetailPage(
              state: PhoneDetailState(
                card: const MediaCard(
                  id: 's1',
                  title: '测试剧集',
                  kind: MediaKind.series,
                ),
                backdrop: _fakeBackdrop,
                episodes: episodes,
                cast: const [
                  PhoneDetailCastMember(id: 'c1', name: '演员 A', role: '主角'),
                ],
                infoRows: const [
                  PhoneDetailInfoRow(label: '类型', value: '剧情 · 犯罪'),
                  PhoneDetailInfoRow(label: '出品', value: 'AMC'),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

        final detailScroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('ev_phone_detail_scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        detailScroll.position.jumpTo(160);
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

        detailScroll.position.jumpTo(0);
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

        final entries = [
          for (var i = 1; i <= 12; i++)
            PhoneCollectionEntry(
              card: MediaCard(
                id: 'c_$i',
                title: '合集影片 $i',
                kind: MediaKind.movie,
              ),
              displayTitle: '合集影片 $i',
              metaLine: '202$i',
            ),
        ];

        await tester.pumpWidget(
          _wrap(
            themeMode: ThemeMode.paper,
            child: PhoneCollectionPage(
              state: PhoneCollectionState(
                title: '测试合集',
                metaItems: const ['12 部影片'],
                backdrop: _fakeBackdrop,
                entries: entries,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

        final collScroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        collScroll.position.jumpTo(300);
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);

        collScroll.position.jumpTo(0);
        await tester.pump(const Duration(milliseconds: 900));
        expect(_topOverlayStyle(tester).statusBarIconBrightness, Brightness.dark);
      },
    );
  });

  group('W8.5 subtitle offset with player controls', () {
    testWidgets(
      'controls visible lifts bilingual subtitles clear of the bar without resizing them',
      (tester) async {
        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Widget buildPlayer({required bool controlsVisible}) {
          return _wrap(
            themeMode: ThemeMode.cinema,
            size: const Size(844, 390),
            padding: EdgeInsets.zero,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PhonePlayerSubtitleLayer(
                  primaryText:
                      'How far do we have to go?',
                  secondaryText: '你真是太体贴了，愿意和我们分享这个特别的仪式，不过……',
                  controlsVisible: controlsVisible,
                ),
                if (controlsVisible)
                  const Positioned.fill(
                    child: PhonePlayerControlsOverlay(
                      title: 'Test Show',
                      episodeMeta: 'S1E1 · Test Episode',
                      isPlaying: true,
                      position: Duration(minutes: 5),
                      duration: Duration(minutes: 24),
                      bufferedUntil: Duration(minutes: 8),
                    ),
                  ),
              ],
            ),
          );
        }

        await tester.pumpWidget(buildPlayer(controlsVisible: true));
        await tester.pump(const Duration(milliseconds: 900));

        final subRectVisible = tester.getRect(
          find.byKey(const Key('phone_player_subtitles')),
        );
        final playPauseRect = tester.getRect(
          find.byKey(const Key('phone_player_play_pause')),
        );
        final progressRect = tester.getRect(
          find.byKey(const Key('phone_player_progress_bar')),
        );

        expect(
          subRectVisible.bottom,
          lessThanOrEqualTo(progressRect.top),
          reason: 'Subtitles should sit above the progress bar when controls are visible',
        );
        expect(
          subRectVisible.top,
          greaterThanOrEqualTo(playPauseRect.bottom),
          reason: 'Subtitles must not overlap the centered play/pause button',
        );

        await tester.pumpWidget(buildPlayer(controlsVisible: false));
        await tester.pump(const Duration(milliseconds: 900));

        final subRectHidden = tester.getRect(
          find.byKey(const Key('phone_player_subtitles')),
        );
        expect(
          subRectHidden.bottom,
          greaterThan(subRectVisible.bottom),
          reason: 'Subtitles should return lower when controls hide',
        );
        expect(
          subRectHidden.size,
          subRectVisible.size,
          reason: 'Controls move the subtitles; they never scale or rewrap them',
        );
      },
    );
  });

  group('W8.5 detail bottom inset', () {
    testWidgets('last episode scrolls completely above floating bottom tab bar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final episodes = [
        for (var i = 1; i <= 12; i++)
          PhoneDetailEpisode(
            id: 'ep_$i',
            number: i,
            title: '第 $i 集标题',
            meta: '24 分',
          ),
      ];

      await tester.pumpWidget(
        _wrap(
          themeMode: ThemeMode.paper,
          child: PhoneDetailPage(
            state: PhoneDetailState(
              card: const MediaCard(
                id: 's1',
                title: '测试剧集',
                kind: MediaKind.series,
              ),
              backdrop: _fakeBackdrop,
              episodes: episodes,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      final epRailFinder = find.byKey(const Key('ev_phone_detail_episodes'));
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: epRailFinder, matching: find.byType(Scrollable)),
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      expect(
        find.byKey(const Key('ev_phone_tabbar')),
        findsNothing,
        reason: 'Detail is a pushed secondary page and hides the bottom tab bar',
      );
      final lastEpRect = tester.getRect(
        find.byKey(const Key('ev_phone_ep_card_ep_12')),
      );
      expect(
        lastEpRect.bottom,
        lessThan(844),
        reason: 'Last episode card must be fully visible inside viewport',
      );
    });
  });
}
