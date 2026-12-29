import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/phone/home/phone_home_page.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_metrics.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_page.dart';
import 'package:moonfin/embyview/ui/phone/wall/phone_wall_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

import 'shared_test_helpers.dart';

class _AzWallListing implements WallListing {
  _AzWallListing(this._items, {required Map<String, int> letterOffsets})
      : info = WallInfo(total: _items.length, letterOffsets: letterOffsets);

  final List<MediaCard> _items;
  @override
  final WallInfo info;

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(
      items: _items.sublist(offset, end),
      total: _items.length,
      nextOffset: end < _items.length ? end : null,
    );
  }
}

class _FakePlayback extends Fake implements EmbyViewPlayback {}

class _AzWallData extends FakeData {
  _AzWallData(this._listing);

  final WallListing _listing;

  @override
  Future<WallListing> openWall(WallQuery query) async => _listing;

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
}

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
  testWidgets('A–Z 跳转目标条目不在第一列时，保持目标字母高亮，用户滚动后才按可见区更新', (tester) async {
    // 3 列网格：0..19 为 A/L，20 在第 7 行第 3 列（20 % 3 == 2），为 M 的第一部片。
    final items = List<MediaCard>.generate(
      90,
      (i) => MediaCard(
        id: 'm_$i',
        kind: MediaKind.movie,
        title: i < 20 ? 'L-$i' : 'M-$i',
      ),
    );
    final listing = _AzWallListing(
      items,
      letterOffsets: const {'A': 0, 'L': 12, 'M': 20, 'Z': 75},
    );
    final services = EmbyViewServices(
      sessionId: 'phone_az_test',
      accounts: FakeAccounts(),
      data: _AzWallData(listing),
      playback: _FakePlayback(),
      preferences: FakePreferences(),
      immersion: FakeImmersion(),
    );

    await tester.pumpWidget(
      _wrap(
        PhoneWallView(
          services: services,
          initialQuery: const (
            scope: ZoneWallScope('z_movie'),
            sort: WallSort.title,
            sortOrder: WallSortOrder.ascending,
            watched: WatchFilter.all,
            genreId: null,
            years: null,
            technology: null,
          ),
          title: '电影',
          iconKey: 'nav_movie',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 初始高亮为 A
    var page = tester.widget<PhoneWallPage>(find.byType(PhoneWallPage));
    expect(page.state.activeLetter, 'A');

    // 点右侧 A–Z 导轨上的 M（M 在第 3 列，该行首格 index=18 属于 L）
    await tester.tap(find.text('M').last);
    await tester.pumpAndSettle();

    // 必须保持 M 高亮，不能被滚动回调改回 L
    page = tester.widget<PhoneWallPage>(find.byType(PhoneWallPage));
    expect(page.state.activeLetter, 'M');

    // 用户自己向上拖回顶部后，恢复按可见区更新为 A
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
    await tester.pumpAndSettle();

    page = tester.widget<PhoneWallPage>(find.byType(PhoneWallPage));
    expect(page.state.activeLetter, 'A');
  });

  testWidgets('分区图标在影院与纸面主题下均使用文字同色，不按分区上色', (tester) async {
    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      final expectedTheme = mode == ThemeMode.paper ? EvTheme.paper : EvTheme.cinema;
      await tester.pumpWidget(
        _wrap(
          PhoneHomePage(
            state: PhoneHomeState(
              zones: const [
                PhoneHomeZoneChip(id: 'z_movie', label: '电影', icon: EvIcons.navMovie),
                PhoneHomeZoneChip(id: 'z_anime', label: '番剧', icon: EvIcons.navAnime),
                PhoneHomeZoneChip(id: 'z_tv', label: '剧集', icon: EvIcons.navTv),
                PhoneHomeZoneChip(id: 'z_doc', label: '纪录片', icon: EvIcons.navDoc),
                PhoneHomeZoneChip(id: 'z_box', label: '合集', icon: EvIcons.navBox),
              ],
              shelves: const [
                PhoneHomeShelf(
                  id: 'anime',
                  title: '番剧',
                  icon: EvIcons.navAnime,
                  items: [MediaCard(id: 'a1', kind: MediaKind.series, title: '王者天下')],
                ),
                PhoneHomeShelf(
                  id: 'movie',
                  title: '电影',
                  icon: EvIcons.navMovie,
                  items: [MediaCard(id: 'm1', kind: MediaKind.movie, title: '沙丘')],
                ),
              ],
            ),
          ),
          mode: mode,
        ),
      );
      await tester.pump();

      final zoneIcons = tester.widgetList<PhoneZoneIcon>(find.byType(PhoneZoneIcon)).toList();
      expect(zoneIcons.length, greaterThanOrEqualTo(2));

      // 货架头部的 PhoneZoneIcon 统一使用文字次色（单色），不按分区上色
      final shelfZoneIcons = tester.widgetList<EvIcon>(
        find.descendant(
          of: find.descendant(
            of: find.byType(PhoneSectionHeader),
            matching: find.byType(PhoneZoneIcon),
          ),
          matching: find.byType(EvIcon),
        ),
      ).toList();
      expect(shelfZoneIcons.length, 2);
      for (final icon in shelfZoneIcons) {
        expect(icon.color, PhoneColors.mutedFg(expectedTheme));
        expect(expectedTheme.zoneColors, isNot(contains(icon.color)));
      }
      expect(shelfZoneIcons[0].color, shelfZoneIcons[1].color);

      // 独立 PhoneZoneIcon 默认使用主文字色 theme.ink
      await tester.pumpWidget(
        _wrap(
          const Row(
            children: [
              PhoneZoneIcon(EvIcons.navMovie),
              PhoneZoneIcon(EvIcons.navAnime),
              PhoneZoneIcon(EvIcons.navTv),
              PhoneZoneIcon(EvIcons.navDoc),
              PhoneZoneIcon(EvIcons.navBox),
            ],
          ),
          mode: mode,
        ),
      );
      final standaloneIcons = tester.widgetList<EvIcon>(find.byType(EvIcon)).toList();
      expect(standaloneIcons.length, 5);
      for (final icon in standaloneIcons) {
        expect(icon.color, expectedTheme.ink);
        expect(expectedTheme.zoneColors, isNot(contains(icon.color)));
        // 纸面主题和底部标签一样用手绘线条，不填橙色
        expect(icon.forcePaper, isNull);
        expect(icon.fillOpacity, mode == ThemeMode.paper ? 0.0 : isNull);
      }
    }
  });
}
