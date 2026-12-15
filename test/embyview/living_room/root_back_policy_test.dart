import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';

void main() {
  test('default collapseRail preserves short Back and held Back behavior', () {
    final nav = NavLogic();
    addTearDown(nav.dispose);
    expect(nav.rootBackPolicy, RootBackPolicy.collapseRail);
    expect(nav.back(), NavBackResult.railExpanded);
    expect(nav.back(), NavBackResult.railCollapsed);
    nav.push(const NavDetail('movie'));
    nav.expandRail();
    expect(nav.back(), NavBackResult.railCollapsed);
    expect(nav.back(), NavBackResult.popped);
    nav.selectChannel(const NavZone('films'));
    nav.push(const NavDetail('movie'));
    nav.holdBack();
    expect(nav.state.current, isA<NavHome>());
    expect(nav.state.canPop, isFalse);
    expect(nav.state.railMode, NavRailMode.collapsed);
  });

  for (final policy in [RootBackPolicy.confirmExit, RootBackPolicy.system]) {
    final expected = policy == RootBackPolicy.confirmExit
        ? NavBackResult.confirmExit
        : NavBackResult.none;
    test('$policy applies only to expanded home/zone/favorites roots', () {
      final nav = NavLogic(rootBackPolicy: policy);
      addTearDown(nav.dispose);
      for (final root in [
        const NavHome(),
        const NavZone('films'),
        const NavFavorites(),
      ]) {
        nav.selectChannel(root);
        expect(nav.back(), NavBackResult.railExpanded);
        expect(nav.back(), expected);
        expect(nav.state.railMode, NavRailMode.expanded);
        expect(nav.state.stack, [root]);
        expect(nav.back(), expected);

        nav.push(const NavDetail('movie'));
        nav.expandRail();
        expect(nav.back(), NavBackResult.railCollapsed);
        expect(nav.back(), NavBackResult.popped);
        expect(nav.state.current, same(root));
      }
      nav.selectChannel(const NavSearch());
      nav.expandRail();
      expect(nav.back(), NavBackResult.railCollapsed);
      nav.selectChannel(const NavFavorites());
      expect(nav.back(wallAtTop: false), NavBackResult.scrollWallToTop);
      expect(nav.state.railMode, NavRailMode.dots);
    });
  }
}
