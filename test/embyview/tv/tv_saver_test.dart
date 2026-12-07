import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
  ),
);

MediaCard _card(String id, String title, {MediaKind kind = MediaKind.movie, int? year = 2024, bool withLogo = true}) {
  final ref = SpyArtworkRef(id);
  final plan = ArtworkPlan(
    layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
  return MediaCard(
    id: id,
    kind: kind,
    title: title,
    year: year,
    art: CardArtwork(
      landscape: plan,
      poster: plan,
      stage: plan,
      backdrops: [ref],
      logo: withLogo ? SpyArtworkRef('${id}_logo') : null,
    ),
  );
}

void main() {
  testWidgets('C4.3.1 & C4.3.3 Opaque #09090B backdrop, max 24 slides, 9s cycle, logo/title/resume/clock & minFont', (
    tester,
  ) async {
    configureTvTestViewport(tester);
    final feed = EvTvSaverFeed();
    addTearDown(feed.dispose);

    // 30 items -> capped at 24 slides; first is resume episode, second has no logo.
    final resumeCard = _card('s_ep', '幕府将军', kind: MediaKind.episode, year: 2024, withLogo: true);
    final noLogoMovie = _card('m_nologo', '无图标电影', year: 2021, withLogo: false);
    final extras = [for (var i = 0; i < 28; i++) _card('m_$i', '影片 $i', year: 2000 + i)];
    feed.updateFromHome(
      HomeData(
        continueWatching: [
          ResumeCard(
            card: MediaCard(
              id: 's_ep',
              kind: MediaKind.episode,
              title: '八重篱',
              seriesId: '60034',
              seriesName: '幕府将军',
              year: 2024,
              seasonNumber: 1,
              episodeNumber: 4,
              duration: const Duration(minutes: 60),
              art: resumeCard.art,
            ),
            target: const PlayTarget(itemId: 's_ep'),
            position: const Duration(minutes: 38),
            duration: const Duration(minutes: 60),
          ),
        ],
        recentMovies: HomeShelf(id: 'recent', title: '最近', items: [noLogoMovie, ...extras]),
      ),
    );
    expect(feed.slides.length, lessThanOrEqualTo(24));

    await tester.pumpWidget(
      _tvApp(
        EvThemeScope(
          themeMode: ThemeMode.cinema,
          child: EvTvScreensaver(onWake: () {}, feed: feed, clock: () => DateTime(2026, 12, 4, 15, 19)),
        ),
      ),
    );
    await tester.pump();

    // Opaque #09090B background.
    final bgBox = tester.widget<ColoredBox>(find.byKey(const Key('ev_tv_screensaver')));
    expect(bgBox.color, const Color(0xFF09090B));

    // Top-right clock & date.
    expect(find.text('15:19'), findsOneWidget);
    expect(find.text('12 月 4 日 周五'), findsOneWidget);

    // Bottom-left logo & resume caption.
    expect(find.byKey(const Key('ev_tv_screensaver_logo')), findsOneWidget);
    expect(find.textContaining('第 1 季第 4 集'), findsOneWidget);
    expect(find.textContaining('剩 22 分钟'), findsOneWidget);

    expectTvMinFont(tester);

    // Advance 9s cycle -> crossfades to second slide (no logo -> display title + year).
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byKey(const ValueKey('ev_tv_saver_slide_m_nologo')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_screensaver_title')), findsOneWidget);
    expect(find.text('无图标电影 · 2021'), findsOneWidget);

    expectTvMinFont(tester);

    // Empty feed falls back to EmbyView brand wordmark and still passes minFont.
    feed.clear();
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_screensaver_brand')), findsOneWidget);
    expect(find.text('EmbyView'), findsOneWidget);
    expectTvMinFont(tester);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('C4.3.2 IdleBlock prevents activation; D-pad/OK/Back/KeyRepeat wake once without leak & restore focus', (
    tester,
  ) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final idle = FakeTvIdle();
    final data = FakeTvData();
    final feed = EvTvSaverFeed();
    feed.updateFromHome(
      HomeData(
        recentMovies: HomeShelf(id: 'r', title: '最近', items: [_card('m1', '盗梦空间')]),
      ),
    );

    final btnFocus = FocusNode(debugLabel: 'pre_saver_btn');
    var btnClicks = 0;

    final nav = EvTvNavController(initialRoute: const EvTvHomeRoute(), idle: idle);
    addTearDown(() async {
      btnFocus.dispose();
      feed.dispose();
      await prefs.close();
      await accounts.close();
      await idle.close();
      nav.dispose();
    });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: accounts.snapshot.sessionId, data: data, idle: idle);

    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services,
          navController: nav,
          slots: EvTvShellSlots(
            home: (_, _) => Center(
              child: EvTvButton.primary(
                key: const Key('test_home_btn'),
                label: '目标按钮',
                focusNode: btnFocus,
                autofocus: true,
                onPressed: () => btnClicks++,
              ),
            ),
            screensaver: (_, onWake) =>
                EvTvScreensaver(onWake: onWake, feed: feed, clock: () => DateTime(2026, 12, 4, 21, 5)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(btnFocus.hasFocus, isTrue);

    // Push a second route? Keep a second route on stack to verify Back wake doesn't pop it!
    nav.push(const EvTvDetailRoute('m1'));
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();
    btnFocus.requestFocus();
    await tester.pump();
    expect(btnFocus.hasFocus, isTrue);

    // Blocked by playback -> triggerIdle does NOT open screensaver.
    idle.setBlocked(IdleBlock.playback, true);
    idle.triggerIdle();
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);
    idle.setBlocked(IdleBlock.playback, false);

    // Blocked by modal -> triggerIdle does NOT open screensaver.
    final modalToken = nav.openModal(onClose: () {});
    idle.triggerIdle();
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);
    nav.closeModal(token: modalToken, restoreFocus: true);
    await tester.pump();

    // Test waking with: arrowDown, select (OK), escape (Back), and KeyRepeatEvent.
    for (final key in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.select, LogicalKeyboardKey.escape]) {
      idle.triggerIdle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_tv_screensaver')), findsOneWidget);

      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);
      expect(btnClicks, 0, reason: 'Wake key $key must not leak to underlying button');
      expect(btnFocus.hasFocus, isTrue, reason: 'Focus must restore to pre-saver button');
    }

    // Repeat event while screensaver is open wakes cleanly without leaking.
    idle.triggerIdle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('ev_tv_screensaver')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);
    expect(btnClicks, 0);
    expect(btnFocus.hasFocus, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
