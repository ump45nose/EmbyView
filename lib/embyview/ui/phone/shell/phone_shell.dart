import 'package:flutter/services.dart';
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
      enabled: !dimmed,
      label: tab.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: dimmed ? null : onTap,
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

/// Computes the system bar overlay style for a phone page from [theme] and
/// whether the status bar sits over dark top artwork ([hasDarkTopBackdrop]).
SystemUiOverlayStyle phoneSystemUiOverlayStyle(
  EvTheme theme, {
  bool hasDarkTopBackdrop = false,
}) {
  final statusIconBrightness = (theme.isPaper && !hasDarkTopBackdrop)
      ? Brightness.dark
      : Brightness.light;
  final navIconBrightness = theme.isPaper ? Brightness.dark : Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: statusIconBrightness,
    statusBarBrightness: statusIconBrightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarIconBrightness: navIconBrightness,
  );
}

/// Declaratively applies [phoneSystemUiOverlayStyle] for a phone page so
/// status-bar icon brightness tracks theme changes, route switches, and
/// returning from the cinema-locked player.
class PhoneSystemUiRegion extends StatelessWidget {
  const PhoneSystemUiRegion({
    super.key,
    required this.child,
    this.hasDarkTopBackdrop = false,
  });

  final Widget child;
  final bool hasDarkTopBackdrop;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: phoneSystemUiOverlayStyle(
        theme,
        hasDarkTopBackdrop: hasDarkTopBackdrop,
      ),
      child: child,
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
    this.hasDarkTopBackdrop = false,
    this.overlay,
  });

  final Widget body;
  final PhoneTab currentTab;
  final ValueChanged<PhoneTab>? onSelectTab;
  final int downloadBadge;
  final bool offlineDim;
  final bool showTabBar;
  final double bottomFadeHeight;
  final bool hasDarkTopBackdrop;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneSystemUiRegion(
      hasDarkTopBackdrop: hasDarkTopBackdrop,
      child: ColoredBox(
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
      ),
    );
  }
}

/// Offline notice shown on non-download pages while the device has no network.
/// Keeps the bottom tab bar mounted with non-download tabs dimmed & disabled.
class PhoneOfflineNoticePage extends StatelessWidget {
  const PhoneOfflineNoticePage({
    super.key,
    required this.currentTab,
    required this.onOpenDownloads,
    this.onSelectTab,
  });

  final PhoneTab currentTab;
  final VoidCallback onOpenDownloads;
  final ValueChanged<PhoneTab>? onSelectTab;

  @override
  Widget build(BuildContext context) {
    return PhoneShellScaffold(
      currentTab: currentTab,
      onSelectTab: onSelectTab,
      downloadBadge: 0,
      offlineDim: true,
      bottomFadeHeight: 0,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          Positioned(
            left: 0,
            right: 0,
            top: 260,
            child: PhoneEmptyState(
              key: const Key('ev_phone_offline_notice'),
              illustration: EvIcons.illPlug,
              illustrationSize: 96,
              title: '当前处于离线模式',
              message: '连上网络后可浏览片库，现在可以看已下载的影片',
              actions: [
                PhoneButton(
                  key: const Key('ev_phone_offline_go_downloads'),
                  label: '去看已下载',
                  icon: EvIcons.download,
                  style: PhoneButtonStyle.primary,
                  onTap: onOpenDownloads,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
