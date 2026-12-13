import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_page.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

MediaCard _cardWithoutArt(String id, String title) => MediaCard(
      id: id,
      kind: MediaKind.series,
      title: title,
      art: CardArtwork(
        poster: ArtworkPlan(fallbackTitle: title),
        landscape: ArtworkPlan(fallbackTitle: title),
      ),
    );

Widget _wrap(Widget child, {ThemeMode mode = ThemeMode.cinema}) {
  return MediaQuery(
    data: const MediaQueryData(size: Size(390, 844)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: EvThemeScope(
        themeMode: mode,
        child: child,
      ),
    ),
  );
}

void main() {
  testWidgets('PhonePoster and PhoneThumb show fallback block + title when image is null', (tester) async {
    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              PhonePoster(width: 116, fallbackTitle: '无图番剧'),
              PhoneThumb(width: 200, fallbackTitle: '无图继续观看', progress: 0.4),
            ],
          ),
          mode: mode,
        ),
      );
      expect(find.byKey(const ValueKey('phone_artwork_fallback')), findsNWidgets(2));
      expect(find.text('无图番剧'), findsOneWidget);
      expect(find.text('无图继续观看'), findsOneWidget);
    }
  });

  testWidgets('PhoneWallPage renders fallback title for posterless item', (tester) async {
    final card = _cardWithoutArt('s-1', '缺海报番剧');
    await tester.pumpWidget(
      _wrap(
        PhoneWallPage(
          state: PhoneWallState.fromList(
            title: '番剧',
            icon: EvIcons.byKey('anime'),
            countLabel: '1 部剧',
            items: [PhoneWallItem(card: card, unwatchedDot: true)],
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('phone_artwork_fallback')), findsOneWidget);
    // Title renders on both the poster fallback and the 2-line caption below it.
    expect(find.text('缺海报番剧'), findsAtLeastNWidgets(1));
  });

  testWidgets('PhoneHomePage renders fallback title for posterless continue watching and shelf cards', (tester) async {
    final heroCard = _cardWithoutArt('hero-1', '头图剧');
    final cwCard = _cardWithoutArt('cw-1', '无图续播剧');
    final shelfCard = _cardWithoutArt('sh-1', '无图货架剧');
    await tester.pumpWidget(
      _wrap(
        PhoneHomePage(
          state: PhoneHomeState(
            zones: [PhoneHomeZoneChip(id: 'z-1', label: '番剧', icon: EvIcons.byKey('anime'))],
            hero: PhoneHomeHero(
              card: heroCard,
              metaItems: const ['2026'],
            ),
            continueWatching: [
              PhoneHomeResumeItem(card: cwCard, subtitle: 'E1 · 剩 20 分', progress: 0.3),
            ],
            shelves: [
              PhoneHomeShelf(
                id: 'z-1',
                title: '番剧',
                icon: EvIcons.byKey('anime'),
                items: [shelfCard],
              ),
            ],
          ),
        ),
      ),
    );
    final fallbacks = find.byKey(const ValueKey('phone_artwork_fallback'));
    expect(fallbacks, findsNWidgets(2));
    expect(find.descendant(of: fallbacks, matching: find.text('无图续播剧')), findsOneWidget);
    expect(find.descendant(of: fallbacks, matching: find.text('无图货架剧')), findsOneWidget);
  });
}
