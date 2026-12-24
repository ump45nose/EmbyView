import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_scale.dart';
import '../../theme/ev_primitives.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_tab_bar_cover.dart';
import '../kit/phone_widgets.dart';

export '../../../contracts/preferences.dart' show PhoneTabBarMode;

/// Parses a route/query string value into [PhoneTabBarMode].
PhoneTabBarMode parsePhoneTabBarMode(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'icon' => PhoneTabBarMode.icon,
      'text' => PhoneTabBarMode.text,
      'both' || 'iconandtext' || 'icon_and_text' => PhoneTabBarMode.iconAndText,
      _ => PhoneTabBarMode.iconAndText,
    };

/// Canonical IDs for non-zone top-level navigation destinations.
abstract final class PhoneNavIds {
  static const String home = 'home';
  static const String favorites = 'fav';
  static const String downloads = 'downloads';
}

/// Sidebar drawer button icon matching `proto.js` `DSPEC.sidebar`.
const EvIconData phoneSidebarIcon = EvIconData(
  'sidebar',
  'r 3,4.5,18,15 | p 9.2,4.5 9.2,19.5 | p 5.2,8.4 7,8.4 | p 5.2,11.4 7,11.4',
);

/// Single item in the floating bottom tab bar (`首页` + top 3 zones + `下载`).
@immutable
class PhoneNavTabItem {
  const PhoneNavTabItem({
    required this.id,
    required this.label,
    required this.icon,
    this.isZone = false,
  });

  final String id;
  final String label;
  final EvIconData icon;
  final bool isZone;

  bool get isDownloads => id == PhoneNavIds.downloads;
}

/// Single row in the slide-out zone drawer (`首页`, `收藏`, all zones, `下载`).
@immutable
class PhoneDrawerItem {
  const PhoneDrawerItem({
    required this.id,
    required this.label,
    required this.icon,
    this.isZone = false,
    this.gapBefore = false,
    this.newCount = 0,
    this.downloadProgress,
  });

  final String id;
  final String label;
  final EvIconData icon;
  final bool isZone;
  final bool gapBefore;
  final int newCount;
  final double? downloadProgress;
}

/// Single option in the top-bar segmented switcher (`首页｜收藏` or `主页｜全部`).
@immutable
class PhoneTopBarSegment {
  const PhoneTopBarSegment({
    required this.id,
    required this.label,
    required this.selected,
  });

  final String id;
  final String label;
  final bool selected;
}

/// Configuration for the top-level floating navigation bar (`PhoneTopBar`).
@immutable
class PhoneTopBarConfig {
  const PhoneTopBarConfig({
    required this.segments,
    this.onSelectSegment,
    this.onOpenDrawer,
    this.onOpenSearch,
    this.onOpenSettings,
    this.profileId = '',
    this.profileImage,
    this.showBackdropFade = false,
  });

  final List<PhoneTopBarSegment> segments;
  final ValueChanged<String>? onSelectSegment;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenSettings;
  final String profileId;
  final ImageProvider<Object>? profileImage;
  final bool showBackdropFade;
}

/// The one bottom tab bar shared by all top-level pages. It sits above the page
/// transition, so the highlight answers a tap at once no matter how long the
/// page behind it takes, and slides away for secondary pages and sheets.
class PhoneHostTabBar extends StatefulWidget {
  const PhoneHostTabBar({
    super.key,
    required this.visible,
    required this.cover,
    required this.chrome,
  });

  final bool visible;
  final PhoneTabBarCover cover;
  final PhoneShellChromeData chrome;

  @override
  State<PhoneHostTabBar> createState() => _PhoneHostTabBarState();
}

class _PhoneHostTabBarState extends State<PhoneHostTabBar>
    with SingleTickerProviderStateMixin {
  static const double _height = 64;

  late final AnimationController _controller;

  bool get _wanted =>
      widget.visible && !widget.cover.covered;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      reverseDuration: EvDurations.fast,
      value: _wanted ? 1.0 : 0.0,
    )..addStatusListener((_) {
        if (mounted) setState(() {});
      });
    widget.cover.addListener(_sync);
  }

  @override
  void didUpdateWidget(PhoneHostTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cover, widget.cover)) {
      oldWidget.cover.removeListener(_sync);
      widget.cover.addListener(_sync);
    }
    _sync();
  }

  void _sync() {
    if (PhoneMotion.isDisabled(context)) {
      _controller.value = _wanted ? 1.0 : 0.0;
    } else {
      _wanted ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    widget.cover.removeListener(_sync);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.isDismissed) return const SizedBox.shrink();
    final bottom = phoneTabBarBottom(context);
    final chrome = widget.chrome;
    // Sliding (not fading) keeps the glass blur intact on the way.
    return Positioned(
      left: 20,
      right: 20,
      bottom: bottom,
      child: IgnorePointer(
        ignoring: !_wanted,
        child: AnimatedBuilder(
          animation: _controller,
          child: PhoneTabBar(
            tabs: chrome.tabs,
            activeTabId: chrome.activeTabId,
            mode: chrome.tabBarMode,
            onSelect: chrome.onSelectTabId,
            downloadProgress: chrome.downloadProgress,
            offlineDim: chrome.offlineDim,
          ),
          builder: (context, child) {
            final t = _controller.status == AnimationStatus.reverse
                ? EvCurves.soft.transform(_controller.value)
                : EvCurves.out.transform(_controller.value);
            return Transform.translate(
              offset: Offset(
                0,
                (1.0 - t) * (_height + bottom + 24.0),
              ),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

/// Distance from the screen bottom to the floating tab bar.
double phoneTabBarBottom(BuildContext context) => math.max(
  PhoneMetrics.tabBarBottom,
  MediaQuery.paddingOf(context).bottom + 8.0,
);

/// Host-provided navigation chrome state inherited by [PhoneShellScaffold].
@immutable
class PhoneShellChromeData {
  const PhoneShellChromeData({
    required this.tabs,
    required this.activeTabId,
    required this.tabBarMode,
    this.downloadProgress,
    this.offlineDim = false,
    this.onSelectTabId,
    this.topBar,
  });

  final List<PhoneNavTabItem> tabs;
  final String activeTabId;
  final PhoneTabBarMode tabBarMode;

  /// Active download progress in `[0.0, 1.0]`, or `null` when idle.
  final double? downloadProgress;
  final bool offlineDim;
  final ValueChanged<String>? onSelectTabId;
  final PhoneTopBarConfig? topBar;
}

/// Provides [PhoneShellChromeData] from [EvPhoneHost] to descendant scaffolds.
class PhoneShellChromeScope extends InheritedWidget {
  const PhoneShellChromeScope({
    super.key,
    required this.data,
    required super.child,
  });

  final PhoneShellChromeData data;

  static PhoneShellChromeData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PhoneShellChromeScope>()?.data;

  @override
  bool updateShouldNotify(PhoneShellChromeScope oldWidget) =>
      data != oldWidget.data;
}

/// Default minimal bottom tab list used when a page is pumped standalone in tests.
const List<PhoneNavTabItem> defaultPhoneNavTabs = [
  PhoneNavTabItem(
    id: PhoneNavIds.home,
    label: '首页',
    icon: EvIcons.navHome,
  ),
  PhoneNavTabItem(
    id: PhoneNavIds.downloads,
    label: '下载',
    icon: EvIcons.download,
  ),
];

/// Top-level phone navigation bar (Navigation v3):
/// drawer button · segmented switcher · spacer · search button · avatar button.
class PhoneTopBar extends StatelessWidget {
  const PhoneTopBar({
    super.key,
    required this.config,
  });

  final PhoneTopBarConfig config;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final barTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;

    final bar = Padding(
      padding: EdgeInsets.fromLTRB(14, barTop, 14, 12),
      child: SizedBox(
        height: 52,
        child: Row(
          key: const Key('ev_phone_topbar'),
          children: [
            _TopBarGlassCircleButton(
              key: const Key('ev_phone_top_drawer'),
              icon: phoneSidebarIcon,
              semanticLabel: '全部分区',
              onTap: config.onOpenDrawer,
            ),
            const SizedBox(width: 6),
            _TopBarSegmentedPill(
              segments: config.segments,
              onSelect: config.onSelectSegment,
            ),
            const Spacer(),
            _TopBarGlassCircleButton(
              key: const Key('ev_phone_top_search'),
              icon: EvIcons.navSearch,
              semanticLabel: '搜索',
              active: theme.isPaper,
              onTap: config.onOpenSearch,
            ),
            const SizedBox(width: 6),
            Semantics(
              button: true,
              label: '设置',
              child: PhonePressScale(
                child: GestureDetector(
                  key: const Key('ev_phone_top_avatar'),
                  behavior: HitTestBehavior.opaque,
                  onTap: config.onOpenSettings,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.line,
                            width: 1,
                          ),
                        ),
                        child: PhoneAvatar(
                          profileId: config.profileId,
                          image: config.profileImage,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final fadeDuration = PhoneMotion.resolve(context, EvDurations.fast);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: config.showBackdropFade ? 1.0 : 0.0,
              duration: fadeDuration,
              curve: EvCurves.soft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.72, 1.0],
                    colors: [
                      theme.bg,
                      theme.bg,
                      theme.bg.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        bar,
      ],
    );
  }
}

class _TopBarGlassCircleButton extends StatelessWidget {
  const _TopBarGlassCircleButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.active = false,
    this.onTap,
  });

  final EvIconData icon;
  final String semanticLabel;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final circle = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: theme.glassBlur
            ? theme.bg.withValues(alpha: theme.isPaper ? 0.76 : 0.50)
            : theme.glassSolid,
        border: Border.all(color: theme.line, width: 1),
      ),
      alignment: Alignment.center,
      child: EvIcon(
        icon,
        size: 24,
        color: theme.ink,
        active: active,
      ),
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      child: PhonePressScale(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ClipOval(
            child: theme.glassBlur
                ? BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                    child: circle,
                  )
                : circle,
          ),
        ),
      ),
    );
  }
}

class _TopBarSegmentedPill extends StatelessWidget {
  const _TopBarSegmentedPill({
    required this.segments,
    this.onSelect,
  });

  final List<PhoneTopBarSegment> segments;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final duration = PhoneMotion.resolve(context, EvDurations.fast);
    final curve = PhoneMotion.emphasizedCurve(context);
    final count = segments.length;
    final selectedIndex = segments.indexWhere((s) => s.selected);
    final indicatorAlignX = count > 1 && selectedIndex >= 0
        ? -1.0 + 2.0 * (selectedIndex / (count - 1))
        : 0.0;

    return ClipRRect(
      key: const Key('ev_phone_top_segment'),
      borderRadius: BorderRadius.circular(999),
      child: evBackdropBlur(
        context,
        sigma: 20,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: theme.glassBlur
                ? theme.bg.withValues(alpha: theme.isPaper ? 0.76 : 0.50)
                : theme.glassSolid,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: theme.line, width: 1),
          ),
          child: IntrinsicWidth(
            child: Stack(
              children: [
                if (count > 0 && selectedIndex >= 0)
                  Positioned.fill(
                    child: AnimatedAlign(
                      key: const Key('ev_phone_top_seg_indicator'),
                      alignment: Alignment(indicatorAlignX, 0),
                      duration: duration,
                      curve: curve,
                      child: FractionallySizedBox(
                        widthFactor: 1.0 / count,
                        heightFactor: 1.0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: theme.indBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final seg in segments)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: seg.selected,
                          label: seg.label,
                          child: PhonePressScale(
                            pressedScale: 0.96,
                            child: GestureDetector(
                              key: Key('ev_phone_top_seg_${seg.id}'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onSelect?.call(seg.id),
                              child: Container(
                                height: 36,
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                alignment: Alignment.center,
                                child: AnimatedDefaultTextStyle(
                                  duration: duration,
                                  curve: EvCurves.soft,
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    weight: FontWeight.w600,
                                    color: seg.selected ? theme.indFg : theme.ink2,
                                  ),
                                  child: Text(
                                    seg.label,
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating pill bottom tab bar (Navigation v3):
/// Home + top 3 zones (in settings order) + Downloads.
/// Supports 3 display modes: `iconAndText`, `icon`, `text`.
class PhoneTabBar extends StatelessWidget {
  const PhoneTabBar({
    super.key,
    required this.tabs,
    required this.activeTabId,
    this.mode = PhoneTabBarMode.iconAndText,
    this.onSelect,
    this.downloadProgress,
    this.offlineDim = false,
  });

  final List<PhoneNavTabItem> tabs;
  final String activeTabId;
  final PhoneTabBarMode mode;
  final ValueChanged<String>? onSelect;

  /// Active download progress in `[0.0, 1.0]`, or `null` when no active download.
  final double? downloadProgress;
  final bool offlineDim;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final effectiveActive =
        activeTabId == PhoneNavIds.favorites ? PhoneNavIds.home : activeTabId;
    return PhoneGlass(
      key: const Key('ev_phone_tabbar'),
      height: 64,
      borderRadius: 32,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: _NavTabButton(
                item: tabs[i],
                selected: tabs[i].id == effectiveActive,
                mode: mode,
                downloadProgress: tabs[i].isDownloads ? downloadProgress : null,
                dimmed: offlineDim && !tabs[i].isDownloads,
                theme: theme,
                onTap: () => onSelect?.call(tabs[i].id),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NavTabButton extends StatelessWidget {
  const _NavTabButton({
    required this.item,
    required this.selected,
    required this.mode,
    required this.downloadProgress,
    required this.dimmed,
    required this.theme,
    required this.onTap,
  });

  final PhoneNavTabItem item;
  final bool selected;
  final PhoneTabBarMode mode;
  final double? downloadProgress;
  final bool dimmed;
  final EvTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? theme.indFg : theme.ink2;
    final bg = selected ? theme.indBg : const Color(0x00000000);
    final hasProgress = downloadProgress != null;
    final duration = PhoneMotion.resolve(context, EvDurations.fast);
    final ringDuration = PhoneMotion.resolve(context, EvDurations.normal);

    Widget buildIcon() {
      // Paper bottom tabs use the shared hand-drawn doodle strokes in pure
      // monochrome (`#app.phone[data-theme="anthropic"] .ptabs .fl{display:none}`),
      // while cinema keeps crisp duotone geometry.
      final iconWidget = EvIcon(
        item.icon,
        size: 22,
        color: fg,
        active: theme.isPaper ? false : selected,
        fillOpacity: theme.isPaper ? 0.0 : null,
      );
      if (!hasProgress) return iconWidget;
      final ringSize = mode == PhoneTabBarMode.icon ? 38.0 : 32.0;
      return SizedBox(
        width: ringSize,
        height: ringSize,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(
                  begin: 0.0,
                  end: downloadProgress!.clamp(0.0, 1.0),
                ),
                duration: ringDuration,
                curve: EvCurves.out,
                builder: (_, value, _) => CustomPaint(
                  key: const Key('ev_phone_tab_download_ring'),
                  painter: _NavProgressRingPainter(
                    progress: value,
                    trackColor: theme.fill3,
                    activeColor: fg,
                    strokeWidth: 1.75,
                  ),
                ),
              ),
            ),
            iconWidget,
          ],
        ),
      );
    }

    final Widget content = switch (mode) {
      PhoneTabBarMode.iconAndText => Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          buildIcon(),
          SizedBox(height: hasProgress ? 0 : 2),
          AnimatedDefaultTextStyle(
            duration: duration,
            curve: EvCurves.soft,
            style: PhoneText.body(
              theme,
              size: 14,
              weight: FontWeight.w600,
              color: fg,
              height: 1.1,
            ),
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
          ),
        ],
      ),
      PhoneTabBarMode.icon => Center(child: buildIcon()),
      PhoneTabBarMode.text => Stack(
        alignment: Alignment.center,
        children: [
          AnimatedDefaultTextStyle(
            duration: duration,
            curve: EvCurves.soft,
            style: PhoneText.body(
              theme,
              size: 15,
              weight: FontWeight.w600,
              color: fg,
            ),
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
          ),
          if (hasProgress)
            Positioned(
              bottom: 7,
              child: ClipRRect(
                key: const Key('ev_phone_tab_download_line'),
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  width: 28,
                  height: 3,
                  child: ColoredBox(
                    color: theme.fill3,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: ringDuration,
                        curve: EvCurves.out,
                        widthFactor: downloadProgress!.clamp(0.0, 1.0),
                        heightFactor: 1.0,
                        child: ColoredBox(color: fg),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    };

    return Semantics(
      button: true,
      selected: selected,
      enabled: !dimmed,
      label: item.label,
      child: PhonePressScale(
        enabled: !dimmed,
        child: GestureDetector(
          key: Key('ev_phone_tab_${item.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: dimmed ? null : onTap,
          child: AnimatedOpacity(
            opacity: dimmed ? 0.35 : 1.0,
            duration: duration,
            curve: EvCurves.soft,
            child: AnimatedContainer(
              duration: duration,
              curve: EvCurves.soft,
              height: mode == PhoneTabBarMode.iconAndText ? 54 : 48,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(
                  mode == PhoneTabBarMode.iconAndText ? 24 : 999,
                ),
              ),
              alignment: Alignment.center,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// Slide-out zone navigation drawer opened via the top-left drawer button.
/// Sits below the status bar, lists Home · Favorites · all zones · Downloads.
/// Animates from the left (`EvDurations.medium`, spring/out) with a fading scrim,
/// and reverses cleanly on dismiss. Swiping left anywhere (scrim or panel)
/// moves the panel with the finger and closes it past the halfway point or on a
/// left fling; otherwise it settles back open.
class PhoneZoneDrawer extends StatefulWidget {
  const PhoneZoneDrawer({
    super.key,
    required this.items,
    required this.activeId,
    required this.onSelect,
    required this.onDismiss,
    this.open = true,
  });

  final List<PhoneDrawerItem> items;
  final String activeId;
  final ValueChanged<String> onSelect;
  final VoidCallback onDismiss;
  final bool open;

  static const double panelWidth = 264;

  /// Horizontal release speed (logical px/s) that decides open/close on its own.
  static const double flingVelocity = 365;

  @override
  State<PhoneZoneDrawer> createState() => _PhoneZoneDrawerState();
}

class _PhoneZoneDrawerState extends State<PhoneZoneDrawer>
    with SingleTickerProviderStateMixin {
  /// Visible fraction of the panel: 0 = off-screen, 1 = fully open. Unbounded so
  /// the cinema spring may overshoot; easing lives in the animation, which keeps
  /// the value linear to the finger while dragging.
  late final AnimationController _controller;
  bool _initialized = false;
  bool _shown = false;
  bool _dragging = false;
  bool _closingFromDrag = false;

  /// Panel travel per unit of [_controller]; the extra 5% hides its shadow.
  static const double _travel = 1.05;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  void _jumpTo(bool open) {
    _dragging = false;
    _controller.value = open ? 1.0 : 0.0;
    _shown = open;
  }

  void _settle(bool open, {bool fromDrag = false}) {
    _dragging = false;
    if (PhoneMotion.isDisabled(context)) {
      _jumpTo(open);
      return;
    }
    if (open) {
      _shown = true;
      unawaited(
        _controller.animateTo(
          1.0,
          duration: fromDrag ? EvDurations.fast : EvDurations.medium,
          curve: fromDrag ? EvCurves.out : PhoneMotion.emphasizedCurve(context),
        ),
      );
      return;
    }
    // The panel is already moving when released, so only the rest of the way is
    // animated, starting at speed; a tap plays the full eased exit.
    _controller
        .animateTo(
          0.0,
          duration: fromDrag
              ? EvDurations.fast * _controller.value.clamp(0.5, 1.0)
              : EvDurations.normal,
          curve: fromDrag ? EvCurves.out : EvCurves.out.flipped,
        )
        .whenComplete(() {
          if (mounted && !widget.open) setState(() => _shown = false);
        });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      if (widget.open) _settle(true);
    } else if (PhoneMotion.isDisabled(context)) {
      _jumpTo(widget.open);
    }
  }

  @override
  void didUpdateWidget(PhoneZoneDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    final releasedByDrag = _closingFromDrag;
    _closingFromDrag = false;
    _settle(widget.open, fromDrag: !widget.open && releasedByDrag);
  }

  void _onDragStart(DragStartDetails _) {
    _dragging = true;
    _controller.value = _controller.value.clamp(0.0, 1.0);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _controller.value =
        (_controller.value +
                details.delta.dx / (PhoneZoneDrawer.panelWidth * _travel))
            .clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    final velocity = details.primaryVelocity ?? 0;
    final close = velocity.abs() >= PhoneZoneDrawer.flingVelocity
        ? velocity < 0
        : _controller.value < 0.5;
    if (!close) {
      _settle(true, fromDrag: true);
      return;
    }
    _closingFromDrag = true;
    widget.onDismiss();
  }

  void _onDragCancel() {
    if (_dragging && widget.open) _settle(true, fromDrag: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) {
      return const SizedBox.shrink();
    }
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final panelTopPadding = topInset > 0 ? topInset + 16.0 : 56.0;
    final panelBg = theme.isPaper
        ? const Color.fromRGBO(250, 249, 245, 0.96)
        : const Color.fromRGBO(24, 24, 28, 0.95);
    const panelRadius = BorderRadius.horizontal(right: Radius.circular(28));

    final panel = Container(
      decoration: BoxDecoration(
        borderRadius: panelRadius,
        boxShadow: theme.glassShadow,
      ),
      child: ClipRRect(
        borderRadius: panelRadius,
        child: evBackdropBlur(
          context,
          sigma: 28,
          child: Container(
            decoration: BoxDecoration(
              color: panelBg,
              borderRadius: panelRadius,
              border: Border(
                right: BorderSide(color: theme.line, width: 1),
              ),
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(12, panelTopPadding, 12, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in widget.items) ...[
                    if (item.gapBefore) const SizedBox(height: 14),
                    _DrawerRow(
                      item: item,
                      selected: item.id == widget.activeId,
                      theme: theme,
                      onTap: () => widget.onSelect(item.id),
                    ),
                    const SizedBox(height: 2),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned.fill(
      key: const Key('ev_phone_drawer'),
      child: IgnorePointer(
        ignoring: !widget.open,
        child: GestureDetector(
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: _onDragUpdate,
          onHorizontalDragEnd: _onDragEnd,
          onHorizontalDragCancel: _onDragCancel,
          child: AnimatedBuilder(
            animation: _controller,
            child: RepaintBoundary(child: panel),
            builder: (context, child) {
              final v = _controller.value;
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('ev_phone_drawer_scrim'),
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onDismiss,
                      child: ColoredBox(
                        color: Color.fromRGBO(0, 0, 0, 0.45 * v.clamp(0.0, 1.0)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: PhoneZoneDrawer.panelWidth,
                    child: FractionalTranslation(
                      translation: Offset(-_travel * (1.0 - v), 0),
                      child: child,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DrawerRow extends StatelessWidget {
  const _DrawerRow({
    required this.item,
    required this.selected,
    required this.theme,
    required this.onTap,
  });

  final PhoneDrawerItem item;
  final bool selected;
  final EvTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? theme.indFg : theme.ink2;
    final newColor = theme.isPaper
        ? const Color(0xFF4B8A3A)
        : const Color(0xFF30D158);
    final duration = PhoneMotion.resolve(context, EvDurations.fast);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: PhonePressScale(
        child: GestureDetector(
          key: Key('ev_phone_drawer_item_${item.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: duration,
            curve: EvCurves.soft,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: selected ? theme.indBg : const Color(0x00000000),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                item.isZone
                    ? PhoneZoneIcon(item.icon, size: 22, color: fg, active: selected)
                    : EvIcon(
                        item.icon,
                        size: 22,
                        color: fg,
                        active: selected,
                        fillOpacity: theme.isPaper ? 0.0 : null,
                      ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(
                      theme,
                      size: 17,
                      weight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (item.newCount > 0)
                  Text(
                    '+${item.newCount}',
                    style: PhoneText.body(
                      theme,
                      size: 14,
                      weight: FontWeight.w700,
                      color: selected ? fg : newColor,
                      tabular: true,
                    ),
                  )
                else if (item.downloadProgress != null)
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: 0.0,
                        end: item.downloadProgress!.clamp(0.0, 1.0),
                      ),
                      duration: PhoneMotion.resolve(context, EvDurations.normal),
                      curve: EvCurves.out,
                      builder: (_, value, _) => CustomPaint(
                        key: const Key('ev_phone_drawer_download_ring'),
                        painter: _NavProgressRingPainter(
                          progress: value,
                          trackColor: theme.fill3,
                          activeColor: fg,
                          strokeWidth: 2.5,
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

class _NavProgressRingPainter extends CustomPainter {
  const _NavProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_NavProgressRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor ||
      old.strokeWidth != strokeWidth;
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

/// Phone page scaffold hosting page content, optional floating top bar,
/// bottom gradient fade under the floating tab bar, and optional overlay.
class PhoneShellScaffold extends StatelessWidget {
  const PhoneShellScaffold({
    super.key,
    required this.body,
    this.activeTabId,
    this.tabs,
    this.tabBarMode,
    this.onSelectTabId,
    this.downloadProgress,
    this.offlineDim,
    this.showTabBar = true,
    this.showTopBar = false,
    this.topBarConfig,
    this.bottomFadeHeight = 108,
    this.hasDarkTopBackdrop = false,
    this.overlay,
  });

  final Widget body;
  final String? activeTabId;
  final List<PhoneNavTabItem>? tabs;
  final PhoneTabBarMode? tabBarMode;
  final ValueChanged<String>? onSelectTabId;
  final double? downloadProgress;
  final bool? offlineDim;
  final bool showTabBar;
  final bool showTopBar;
  final PhoneTopBarConfig? topBarConfig;
  final double bottomFadeHeight;
  final bool hasDarkTopBackdrop;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final chrome = PhoneShellChromeScope.maybeOf(context);
    final resolvedTabs = tabs ?? chrome?.tabs ?? defaultPhoneNavTabs;
    final resolvedActiveId =
        activeTabId ?? chrome?.activeTabId ?? PhoneNavIds.home;
    final resolvedMode =
        tabBarMode ?? chrome?.tabBarMode ?? PhoneTabBarMode.iconAndText;
    final resolvedOnSelect = onSelectTabId ?? chrome?.onSelectTabId;
    final resolvedProgress = downloadProgress ?? chrome?.downloadProgress;
    final resolvedOffline = offlineDim ?? chrome?.offlineDim ?? false;
    final resolvedTopBar = topBarConfig ?? (showTopBar ? chrome?.topBar : null);
    final ownTabBar = showTabBar && PhoneTabBarCoverScope.maybeOf(context) == null;

    final content = PhoneTabBarCovering(
      covering: !showTabBar,
      child: PhoneSystemUiRegion(
        hasDarkTopBackdrop: hasDarkTopBackdrop,
        child: ColoredBox(
          color: theme.bg,
          child: Stack(
            fit: StackFit.expand,
            children: [
              body,
              if (resolvedTopBar != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: PhoneTopBar(config: resolvedTopBar),
                ),
              if (showTabBar && bottomFadeHeight > 0)
                PhoneBottomFade(height: bottomFadeHeight),
              if (ownTabBar)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: phoneTabBarBottom(context),
                  child: PhoneTabBar(
                    tabs: resolvedTabs,
                    activeTabId: resolvedActiveId,
                    mode: resolvedMode,
                    onSelect: resolvedOnSelect,
                    downloadProgress: resolvedProgress,
                    offlineDim: resolvedOffline,
                  ),
                ),
              ?overlay,
            ],
          ),
        ),
      ),
    );
    if (EvScaleScope.maybeOf(context) == EvSizeClass.phone) {
      return content;
    }
    return EvScaleScope(
      sizeClass: EvSizeClass.phone,
      child: content,
    );
  }
}

/// Offline notice shown on non-download pages while the device has no network.
/// Keeps the bottom tab bar mounted with non-download tabs dimmed & disabled.
/// When [cachedContent] is provided (cached home shelves or persistent zone
/// cache on home), renders it below the existing offline notice.
class PhoneOfflineNoticePage extends StatelessWidget {
  const PhoneOfflineNoticePage({
    super.key,
    required this.activeTabId,
    required this.onOpenDownloads,
    this.onSelectTabId,
    this.cachedContent,
  });

  final String activeTabId;
  final VoidCallback onOpenDownloads;
  final ValueChanged<String>? onSelectTabId;
  final Widget? cachedContent;

  Widget _buildNotice() => PhoneEmptyState(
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
  );

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return PhoneShellScaffold(
      activeTabId: activeTabId,
      onSelectTabId: onSelectTabId,
      offlineDim: true,
      bottomFadeHeight: cachedContent == null ? 0 : 108,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          if (cachedContent == null)
            Positioned(
              left: 0,
              right: 0,
              top: 260,
              child: _buildNotice(),
            )
          else
            SingleChildScrollView(
              key: const Key('ev_phone_offline_cached_scroll'),
              padding: EdgeInsets.fromLTRB(
                0,
                topInset + 56,
                0,
                PhoneMetrics.tabBarClearance,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNotice(),
                  const SizedBox(height: 28),
                  cachedContent!,
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Cold-start launch splash overlay matching `proto.css` `.splash` (lines
/// 1701–1709):
/// - App icon enters with `@keyframes ipop` (scale `0.8 → 1.0`, opacity `0 → 1`,
///   `900ms`, `EvCurves.spring` in cinema / `EvCurves.out` in paper).
/// - `EmbyView` wordmark rises in after 150ms (`800ms`, `EvCurves.out`).
/// - Thin indeterminate progress bar `.sbar` rises in after 300ms and glides
///   across (`1400ms`, `EvCurves.soft`).
/// - When [visible] becomes `false` (initial home content arrived), smoothly
///   fades out (`350ms`, `EvCurves.soft`) with a subtle `1.0 → 1.03` scale over
///   the already-rendered home underneath (zero flash), then unmounts.
class PhoneLaunchSplashOverlay extends StatefulWidget {
  const PhoneLaunchSplashOverlay({
    super.key,
    required this.visible,
    this.animateEntrance = true,
    this.maxVisibleDuration,
    this.onDismissed,
  });

  final bool visible;
  final bool animateEntrance;
  /// Optional hard cap from the moment this splash first becomes visible.
  /// Used by startup hosts so the 1.5s cap covers session restoration as well.
  final Duration? maxVisibleDuration;
  final VoidCallback? onDismissed;

  static bool _startupHandoffPending = false;
  static DateTime? _entranceStartedAt;
  static double _lastEnterValue = 0.0;
  static bool _timedOut = false;
  static int _activeInstanceCount = 0;
  static bool _systemSplashExited = false;
  static bool _splashChannelInstalled = false;
  static bool? _supportsThemedSplash;
  static ThemeMode? _lastSyncedSplashTheme;
  static Timer? _systemSplashFallbackTimer;
  static final List<VoidCallback> _systemSplashExitWaiters = [];
  static const MethodChannel _phoneSplashChannel = MethodChannel(
    'embyview/phone_splash',
  );

  /// Android 12+ SplashScreen spec (when icon background matches window
  /// background): foreground drawable sits in a 288dp canvas masked to a
  /// 192dp circle (`288 * 2/3 = 192dp`). Verified pixel-for-pixel on API 34.
  static const double systemSplashCanvasDp = 288.0;
  static const double systemSplashCircleDp = 192.0;

  /// Test-only override to simulate Android platform channel behavior on desktop test runners.
  @visibleForTesting
  static bool? debugOverrideIsAndroid;

  /// Test-only override for API 33+ `SplashScreen.setSplashScreenTheme` support.
  @visibleForTesting
  static bool? debugOverrideSupportsThemedSplash;

  static bool get _isAndroidPlatform =>
      debugOverrideIsAndroid ?? (!kIsWeb && Platform.isAndroid);

  static bool get _hasThemedSplashSupport =>
      debugOverrideSupportsThemedSplash ?? (_supportsThemedSplash ?? true);

  /// Persists the next cold-start Android 13+ (API 33+) system splash theme
  /// so paper theme boots on a light `#FAF9F5` canvas and cinema on `#0A0A0A`.
  /// No-op on non-Android platforms or Android 12 (API 31–32).
  static Future<void> syncSystemSplashTheme(ThemeMode mode) async {
    if (!_isAndroidPlatform) return;
    if (_lastSyncedSplashTheme == mode && _supportsThemedSplash != null) return;
    _lastSyncedSplashTheme = mode;
    try {
      final supported = await _phoneSplashChannel.invokeMethod<bool>(
        'setSplashTheme',
        mode.name,
      );
      if (supported != null) {
        _supportsThemedSplash = supported;
      }
    } catch (_) {
      // Channel unavailable on desktop/TV/tests.
    }
  }

  /// Whether the active launch splash already reached its 1.5s timeout cap.
  static bool get hasTimedOut => _timedOut;

  static void _removeSystemSplashWaiter(VoidCallback waiter) {
    _systemSplashExitWaiters.remove(waiter);
    if (_systemSplashExitWaiters.isEmpty) {
      _systemSplashFallbackTimer?.cancel();
      _systemSplashFallbackTimer = null;
    }
  }

  static void _ensureSplashChannel() {
    if (_splashChannelInstalled) return;
    _splashChannelInstalled = true;
    _phoneSplashChannel.setMethodCallHandler((call) async {
      if (call.method == 'onSystemSplashExited') {
        _markSystemSplashExited();
      }
    });
  }

  static void _markSystemSplashExited() {
    _systemSplashFallbackTimer?.cancel();
    _systemSplashFallbackTimer = null;
    if (_systemSplashExited) return;
    _systemSplashExited = true;
    final waiters = List<VoidCallback>.of(_systemSplashExitWaiters);
    _systemSplashExitWaiters.clear();
    for (final cb in waiters) {
      cb();
    }
  }

  static void _whenSystemSplashExited(VoidCallback onReady) {
    if (_systemSplashExited || !_isAndroidPlatform) {
      onReady();
      return;
    }
    _ensureSplashChannel();
    _systemSplashExitWaiters.add(onReady);
    unawaited(
      _phoneSplashChannel
          .invokeMethod<bool>('isSystemSplashExited')
          .then((exited) {
            if (exited == true) {
              _markSystemSplashExited();
            }
          })
          .catchError((Object _) {
            _markSystemSplashExited();
          }),
    );
    if (_supportsThemedSplash == null) {
      unawaited(
        _phoneSplashChannel
            .invokeMethod<bool>('supportsThemedSplash')
            .then((supported) {
              if (supported != null) {
                _supportsThemedSplash = supported;
              }
            })
            .catchError((Object _) {}),
      );
    }
    _systemSplashFallbackTimer?.cancel();
    _systemSplashFallbackTimer = Timer(
      const Duration(milliseconds: 900),
      _markSystemSplashExited,
    );
  }

  /// Timestamp when the active cold-start splash entrance began, shared across
  /// the startup-to-home handoff so total splash duration stays capped at 1.5s.
  static DateTime? get entranceStartedAt => _entranceStartedAt;

  /// Marks that the phone startup route already displayed this splash so the
  /// incoming [EvPhoneHost] continues seamlessly without replaying entrance.
  static void markStartupHandoff() {
    if (_activeInstanceCount == 0 || _timedOut) {
      clearStartupTimeline();
    }
    _startupHandoffPending = true;
  }

  /// Consumes and returns whether a startup handoff is pending.
  static bool consumeStartupHandoff() {
    final pending = _startupHandoffPending;
    _startupHandoffPending = false;
    return pending;
  }

  /// Clears static splash handoff state (for tests, after dismiss, or when the
  /// splash is unmounted without handing off to another splash overlay).
  static void clearStartupTimeline({bool resetSystemSplash = false}) {
    _startupHandoffPending = false;
    _entranceStartedAt = null;
    _lastEnterValue = 0.0;
    _timedOut = false;
    _systemSplashFallbackTimer?.cancel();
    _systemSplashFallbackTimer = null;
    _systemSplashExitWaiters.clear();
    if (resetSystemSplash) {
      _systemSplashExited = false;
      _supportsThemedSplash = null;
      _lastSyncedSplashTheme = null;
    }
  }

  @override
  State<PhoneLaunchSplashOverlay> createState() =>
      _PhoneLaunchSplashOverlayState();
}

class _PhoneLaunchSplashOverlayState extends State<PhoneLaunchSplashOverlay>
    with TickerProviderStateMixin {
  Ticker? _enterTicker;
  Duration? _lastEnterTick;
  double _enterValue = 0.0;
  late final AnimationController _exitCtrl;
  AnimationController? _barCtrl;
  Timer? _maxVisibleTimer;
  VoidCallback? _pendingSplashExitWaiter;
  bool _initialized = false;
  bool _entranceStarted = false;
  bool _selfTimedOut = false;
  bool _dismissedNotified = false;

  static const int _entranceDurationMs = 750;
  // Clamp each animation tick so cold-start JIT / shader compilation stalls
  // can never consume the entire circle-to-squircle morph in a single frame.
  static const int _maxFrameStepMs = 32;

  bool get _effectivelyVisible => widget.visible && !_selfTimedOut;

  @override
  void initState() {
    super.initState();
    PhoneLaunchSplashOverlay._activeInstanceCount++;
    if (PhoneLaunchSplashOverlay._timedOut) {
      _selfTimedOut = true;
    }
    if (widget.animateEntrance) {
      _enterValue = PhoneLaunchSplashOverlay._lastEnterValue.clamp(0.0, 1.0);
    } else {
      _enterValue = 1.0;
    }
    _exitCtrl = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      value: _effectivelyVisible ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && !_dismissedNotified) {
          _dismissedNotified = true;
          _enterTicker?.stop();
          _barCtrl?.stop();
          if (!_selfTimedOut) {
            PhoneLaunchSplashOverlay.clearStartupTimeline();
          }
          _notifyDismissed();
          if (mounted) setState(() {});
        }
      });
  }

  void _notifyDismissed({bool deferToPostFrame = false}) {
    if (!deferToPostFrame) {
      widget.onDismissed?.call();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onDismissed?.call();
    });
  }

  void _armMaxVisibleTimer() {
    final maxDur = widget.maxVisibleDuration;
    if (maxDur == null || _selfTimedOut || !widget.visible || _maxVisibleTimer != null) {
      return;
    }
    final startedAt = PhoneLaunchSplashOverlay._entranceStartedAt ?? DateTime.now();
    PhoneLaunchSplashOverlay._entranceStartedAt ??= startedAt;
    final remaining = maxDur - DateTime.now().difference(startedAt);
    if (remaining <= Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _triggerMaxVisibleTimeout();
      });
    } else {
      _maxVisibleTimer = Timer(remaining, _triggerMaxVisibleTimeout);
    }
  }

  void _triggerMaxVisibleTimeout() {
    if (!mounted || _selfTimedOut) return;
    _selfTimedOut = true;
    PhoneLaunchSplashOverlay._timedOut = true;
    _maxVisibleTimer?.cancel();
    _maxVisibleTimer = null;
    if (PhoneMotion.isDisabled(context)) {
      _enterTicker?.stop();
      _barCtrl?.stop();
      final shouldNotify = !_dismissedNotified;
      _dismissedNotified = true;
      _exitCtrl.value = 0.0;
      if (shouldNotify) {
        _notifyDismissed();
      }
      setState(() {});
    } else {
      setState(() {});
      _exitCtrl.reverse();
    }
  }

  void _onEnterTick(Duration elapsed) {
    final prev = _lastEnterTick;
    _lastEnterTick = elapsed;
    if (prev == null) return;
    final rawDeltaMs = (elapsed - prev).inMilliseconds;
    if (rawDeltaMs <= 0) return;
    final clampedMs = rawDeltaMs.clamp(1, _maxFrameStepMs);
    final next = (_enterValue + clampedMs / _entranceDurationMs).clamp(0.0, 1.0);
    if (next != _enterValue) {
      _enterValue = next;
      PhoneLaunchSplashOverlay._lastEnterValue = next;
      if (mounted) setState(() {});
    }
    if (_enterValue >= 1.0) {
      _enterTicker?.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = PhoneMotion.isDisabled(context);
    if (!_initialized) {
      _initialized = true;
      if (disabled) {
        _enterValue = 1.0;
        PhoneLaunchSplashOverlay._lastEnterValue = 1.0;
        if (!_effectivelyVisible) {
          _dismissedNotified = true;
          _exitCtrl.value = 0.0;
        } else {
          _armMaxVisibleTimer();
        }
      } else {
        if (_effectivelyVisible) {
          // Start the hard 1.5s cap clock as soon as the Flutter overlay mounts,
          // running in parallel with the 900ms native splash-exit channel
          // fallback so a missing native callback can never push timeout to 2.4s.
          PhoneLaunchSplashOverlay._entranceStartedAt ??= DateTime.now();
          _armMaxVisibleTimer();
          _scheduleEntranceStart();
          _barCtrl ??= AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 1400),
          )..repeat();
        }
      }
    } else if (disabled) {
      _enterTicker?.stop();
      _enterValue = 1.0;
      PhoneLaunchSplashOverlay._lastEnterValue = 1.0;
      _barCtrl?.dispose();
      _barCtrl = null;
      if (!_effectivelyVisible) {
        final shouldNotify = !_dismissedNotified;
        _dismissedNotified = true;
        _exitCtrl.value = 0.0;
        if (shouldNotify) {
          _notifyDismissed(deferToPostFrame: true);
        }
      }
    }
  }

  void _scheduleEntranceStart() {
    if (_entranceStarted) return;
    _entranceStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_effectivelyVisible) return;
      void onReady() {
        _pendingSplashExitWaiter = null;
        if (!mounted || !_effectivelyVisible) return;
        // Record the visible-splash clock if not already armed on mount.
        PhoneLaunchSplashOverlay._entranceStartedAt ??= DateTime.now();
        if (_enterValue >= 1.0) return;
        if (PhoneMotion.isDisabled(context)) {
          setState(() {
            _enterValue = 1.0;
            PhoneLaunchSplashOverlay._lastEnterValue = 1.0;
          });
          return;
        }
        _lastEnterTick = null;
        _enterTicker ??= createTicker(_onEnterTick);
        if (!_enterTicker!.isActive) {
          _enterTicker!.start();
        }
      }

      _pendingSplashExitWaiter = onReady;
      PhoneLaunchSplashOverlay._whenSystemSplashExited(onReady);
    });
  }

  @override
  void didUpdateWidget(PhoneLaunchSplashOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible && !widget.visible) {
      if (PhoneMotion.isDisabled(context)) {
        _enterTicker?.stop();
        _barCtrl?.stop();
        final shouldNotify = !_dismissedNotified;
        _dismissedNotified = true;
        _exitCtrl.value = 0.0;
        if (shouldNotify) {
          PhoneLaunchSplashOverlay.clearStartupTimeline();
          _notifyDismissed(deferToPostFrame: true);
        }
      } else {
        _exitCtrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _maxVisibleTimer?.cancel();
    _maxVisibleTimer = null;
    final waiter = _pendingSplashExitWaiter;
    _pendingSplashExitWaiter = null;
    if (waiter != null) {
      PhoneLaunchSplashOverlay._removeSystemSplashWaiter(waiter);
    }
    _enterTicker?.dispose();
    _exitCtrl.dispose();
    _barCtrl?.dispose();
    PhoneLaunchSplashOverlay._activeInstanceCount =
        math.max(0, PhoneLaunchSplashOverlay._activeInstanceCount - 1);
    scheduleMicrotask(() {
      if (PhoneLaunchSplashOverlay._activeInstanceCount == 0) {
        PhoneLaunchSplashOverlay.clearStartupTimeline();
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectivelyVisible = _effectivelyVisible;
    if (!effectivelyVisible && _exitCtrl.isDismissed) {
      return const SizedBox.shrink();
    }
    final theme = EvTheme.of(context);
    const barWidth = 160.0;
    // On API 33+, LaunchThemePaper already renders `#FAF9F5` so the overlay
    // starts directly on `theme.bg` with zero dark flash. On API 31–32, system
    // splash is fixed at `#0A0A0A`, so the overlay smoothly cross-fades from
    // `#0A0A0A` into the paper backdrop.
    final systemSplashBg =
        (theme.isPaper && PhoneLaunchSplashOverlay._hasThemedSplashSupport)
        ? theme.bg
        : const Color(0xFF0A0A0A);

    return Positioned.fill(
      key: const Key('ev_phone_launch_splash'),
      child: IgnorePointer(
        ignoring: !effectivelyVisible,
        child: AnimatedBuilder(
          animation: _exitCtrl,
          builder: (context, child) {
            final exitT = EvCurves.soft.transform(_exitCtrl.value);
            final scale = 1.0 + 0.03 * (1.0 - exitT);
            return Opacity(
              opacity: exitT.clamp(0.0, 1.0),
              child: Transform.scale(scale: scale, child: child),
            );
          },
          child: Builder(
            builder: (context) {
              final raw = widget.animateEntrance ? _enterValue : 1.0;
              // Morph continuously from Android 12+ circular 160dp system
              // splash icon on #0A0A0A into EmbyView's 116dp squircle icon +
              // themed backdrop (0..450ms).
              final morphT = Curves.easeInOutCubic.transform(
                (raw / 0.60).clamp(0.0, 1.0),
              );
              final bgFadeT = Curves.easeOutCubic.transform(
                (raw / 0.56).clamp(0.0, 1.0),
              );
              // Wordmark rise & fade: 150..560ms
              final wmRaw = ((raw - 0.20) / 0.55).clamp(0.0, 1.0);
              final wmT = Curves.easeOutCubic.transform(wmRaw);
              // Progress bar rise & fade: 260..680ms
              final barRaw = ((raw - 0.35) / 0.55).clamp(0.0, 1.0);
              final barT = Curves.easeOutCubic.transform(barRaw);

              final clipSize =
                  PhoneLaunchSplashOverlay.systemSplashCircleDp +
                  (116.0 - PhoneLaunchSplashOverlay.systemSplashCircleDp) *
                      morphT;
              final startRadius =
                  PhoneLaunchSplashOverlay.systemSplashCircleDp / 2.0;
              final clipRadius = startRadius + (26.0 - startRadius) * morphT;
              final iconCanvasSize =
                  PhoneLaunchSplashOverlay.systemSplashCanvasDp +
                  (144.0 - PhoneLaunchSplashOverlay.systemSplashCanvasDp) *
                      morphT;

              return ColoredBox(
                color: systemSplashBg,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: bgFadeT.clamp(0.0, 1.0),
                      child: const EvBrandBackground(child: SizedBox.expand()),
                    ),
                    Center(
                      child: ClipRRect(
                        key: const Key('ev_phone_splash_icon_clip'),
                        borderRadius: BorderRadius.circular(clipRadius),
                        child: SizedBox(
                          width: clipSize,
                          height: clipSize,
                          child: OverflowBox(
                            maxWidth: iconCanvasSize,
                            maxHeight: iconCanvasSize,
                            child: EvAppIcon(
                              key: const Key('ev_phone_splash_icon'),
                              size: iconCanvasSize,
                              showShadow: false,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: Transform.translate(
                        offset: const Offset(0, 124),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Opacity(
                              opacity: wmT.clamp(0.0, 1.0),
                              child: Transform.translate(
                                offset: Offset(0, 16.0 * (1.0 - wmT)),
                                child: Text(
                                  'EmbyView',
                                  key: const Key('ev_phone_splash_wordmark'),
                                  style: theme.displayStyle(38),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            Opacity(
                              opacity: barT.clamp(0.0, 1.0),
                              child: Transform.translate(
                                offset: Offset(0, 12.0 * (1.0 - barT)),
                                child: Container(
                                  key: const Key('ev_phone_splash_progress'),
                                  width: barWidth,
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: theme.fill2,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  clipBehavior: Clip.hardEdge,
                                  child: _barCtrl == null
                                      ? Align(
                                          alignment: Alignment.centerLeft,
                                          child: Container(
                                            width: barWidth * 0.4,
                                            height: 3,
                                            decoration: BoxDecoration(
                                              color: theme.ink,
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                        )
                                      : AnimatedBuilder(
                                          animation: _barCtrl!,
                                          builder: (_, _) {
                                            final v = EvCurves.soft.transform(
                                              _barCtrl!.value,
                                            );
                                            final segW = barWidth * 0.4;
                                            final dx = (-1.0 + 3.5 * v) * segW;
                                            return Transform.translate(
                                              offset: Offset(dx, 0),
                                              child: Align(
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  width: segW,
                                                  height: 3,
                                                  decoration: BoxDecoration(
                                                    color: theme.ink,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          2,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Passive right-swipe detector that opens [PhoneZoneDrawer] when the user
/// swipes right over a non-horizontally-scrollable region OR when the
/// horizontal scrollable under the finger is already at its leftmost edge
/// (`pixels <= minScrollExtent`).
///
/// - Never enters the gesture arena, so horizontal `ListView`s / `PageView`s
///   scroll normally whenever they are not at the leftmost edge.
/// - Excludes the left system back-gesture zone (`edgeExclusionWidth`, or
///   `MediaQuery.systemGestureInsetsOf(context).left`, whichever is larger) so
///   Android's edge back swipe is never stolen.
class PhoneDrawerSwipeDetector extends StatefulWidget {
  const PhoneDrawerSwipeDetector({
    super.key,
    required this.enabled,
    required this.onOpenDrawer,
    required this.child,
    this.edgeExclusionWidth = 28.0,
    this.triggerDistance = 64.0,
  });

  final bool enabled;
  final VoidCallback onOpenDrawer;
  final Widget child;
  final double edgeExclusionWidth;
  final double triggerDistance;

  @override
  State<PhoneDrawerSwipeDetector> createState() =>
      _PhoneDrawerSwipeDetectorState();
}

class _PhoneDrawerSwipeDetectorState extends State<PhoneDrawerSwipeDetector> {
  int? _activePointer;
  Offset? _startPos;
  bool _cancelled = false;
  bool _triggered = false;

  void _reset() {
    _activePointer = null;
    _startPos = null;
    _cancelled = false;
    _triggered = false;
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_activePointer == null || _cancelled || _triggered) return false;
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      if (notification.metrics.axis == Axis.horizontal) {
        // Horizontal scrollable actively moved within bounds (not overscrolling
        // past the leftmost edge).
        if (delta.abs() > 0.5 &&
            notification.metrics.pixels >=
                notification.metrics.minScrollExtent - 0.5) {
          _cancelled = true;
        }
      } else if (notification.metrics.axis == Axis.vertical &&
          delta.abs() > 2.0) {
        // Vertical scroll won; don't accidentally open drawer on diagonal drags.
        _cancelled = true;
      }
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled) {
      _reset();
      return;
    }
    if (_activePointer != null) {
      // Multi-touch: abort tracking.
      _cancelled = true;
      return;
    }
    final systemLeft = MediaQuery.maybeSystemGestureInsetsOf(context)?.left ?? 0;
    final exclusion = math.max(widget.edgeExclusionWidth, systemLeft);
    if (event.position.dx < exclusion) {
      // Preserve Android left-edge system back gesture.
      _reset();
      return;
    }
    _activePointer = event.pointer;
    _startPos = event.position;
    _cancelled = false;
    _triggered = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!widget.enabled ||
        _activePointer != event.pointer ||
        _cancelled ||
        _triggered ||
        _startPos == null) {
      return;
    }
    final dx = event.position.dx - _startPos!.dx;
    final dy = event.position.dy - _startPos!.dy;
    if (dx < -12.0 || (dy.abs() > 20.0 && dy.abs() > dx.abs())) {
      _cancelled = true;
      return;
    }
    if (dx >= widget.triggerDistance && dx > dy.abs() * 1.3) {
      _triggered = true;
      widget.onOpenDrawer();
    }
  }

  void _onPointerEnd(PointerEvent event) {
    if (_activePointer == event.pointer) {
      _reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerEnd,
        onPointerCancel: _onPointerEnd,
        child: widget.child,
      ),
    );
  }
}
