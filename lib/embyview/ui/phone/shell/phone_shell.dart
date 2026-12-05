import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';

/// Top-level phone navigation tabs matching `boards.mjs` `tabbar()`.
enum PhoneTab {
  home('首页', EvIcons.navHome),
  library('片库', EvIcons.zones),
  search('搜索', EvIcons.search),
  downloads('下载', EvIcons.download);

  const PhoneTab(this.label, this.icon);
  final String label;
  final EvIconData icon;
}

/// Floating pill bottom tab bar: selected tab expands into a labeled capsule,
/// inactive tabs display icon only; download tab supports a numeric badge.
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.current,
    this.onSelect,
    this.downloadBadge = 0,
    this.offlineDim = false,
  });

  final PhoneTab current;
  final ValueChanged<PhoneTab>? onSelect;
  final int downloadBadge;
  final bool offlineDim;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneGlass(
      key: const Key('ev_phone_tabbar'),
      borderRadius: PhoneMetrics.tabBarRadius,
      padding: const EdgeInsets.all(PhoneMetrics.tabBarPadding),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < PhoneTab.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            _TabItem(
              tab: PhoneTab.values[i],
              selected: PhoneTab.values[i] == current,
              badge: PhoneTab.values[i] == PhoneTab.downloads ? downloadBadge : 0,
              dimmed: offlineDim && PhoneTab.values[i] != PhoneTab.downloads,
              theme: theme,
              onTap: () => onSelect?.call(PhoneTab.values[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.tab,
    required this.selected,
    required this.badge,
    required this.dimmed,
    required this.theme,
    required this.onTap,
  });

  final PhoneTab tab;
  final bool selected;
  final int badge;
  final bool dimmed;
  final EvTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (selected) {
      return Semantics(
        button: true,
        selected: true,
        label: tab.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            key: Key('ev_phone_tab_${tab.name}'),
            height: PhoneMetrics.tabItemHeight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: theme.ink,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvIcon(
                  tab.icon,
                  size: 24,
                  color: theme.bg,
                  active: true,
                ),
                const SizedBox(width: 8),
                Text(
                  tab.label,
                  style: PhoneText.body(
                    theme,
                    size: 16,
                    weight: FontWeight.w600,
                    color: theme.bg,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      selected: false,
      label: tab.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: dimmed ? 0.35 : 1.0,
          child: SizedBox(
            key: Key('ev_phone_tab_${tab.name}'),
            width: PhoneMetrics.tabItemMinWidth,
            height: PhoneMetrics.tabItemHeight,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                EvIcon(
                  tab.icon,
                  size: 26,
                  color: PhoneColors.subtle(theme),
                  active: false,
                ),
                if (badge > 0)
                  Positioned(
                    top: 6,
                    right: 8,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: PhoneColors.brand(theme),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$badge',
                        style: PhoneText.body(
                          theme,
                          size: 12,
                          weight: FontWeight.w700,
                          color: const Color(0xFFFFFFFF),
                          tabular: true,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone page scaffold hosting page content, optional bottom fade, and floating tab bar.
class PhoneShellScaffold extends StatelessWidget {
  const PhoneShellScaffold({
    super.key,
    required this.body,
    this.currentTab = PhoneTab.home,
    this.onSelectTab,
    this.downloadBadge = 2,
    this.offlineDim = false,
    this.showTabBar = true,
    this.bottomFadeHeight = 80,
    this.overlay,
  });

  final Widget body;
  final PhoneTab currentTab;
  final ValueChanged<PhoneTab>? onSelectTab;
  final int downloadBadge;
  final bool offlineDim;
  final bool showTabBar;
  final double bottomFadeHeight;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return ColoredBox(
      color: theme.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          body,
          if (showTabBar && bottomFadeHeight > 0)
            PhoneBottomFade(height: bottomFadeHeight),
          if (showTabBar)
            Positioned(
              left: 0,
              right: 0,
              bottom: PhoneMetrics.tabBarBottom,
              child: Center(
                child: PhoneTabBar(
                  current: currentTab,
                  onSelect: onSelectTab,
                  downloadBadge: downloadBadge,
                  offlineDim: offlineDim,
                ),
              ),
            ),
          ?overlay,
        ],
      ),
    );
  }
}
