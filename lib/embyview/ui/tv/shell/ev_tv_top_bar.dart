import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

class _EvTvTopBarDimScope extends InheritedWidget {
  const _EvTvTopBarDimScope({
    required this.dimmed,
    required this.onImage,
    required super.child,
  });

  final bool dimmed;
  final bool onImage;

  static _EvTvTopBarDimScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_EvTvTopBarDimScope>();

  static bool isDimmed(BuildContext context) => maybeOf(context)?.dimmed ?? false;
  static bool isOnImage(BuildContext context) => maybeOf(context)?.onImage ?? false;

  @override
  bool updateShouldNotify(_EvTvTopBarDimScope oldWidget) =>
      oldWidget.dimmed != dimmed || oldWidget.onImage != onImage;
}

/// Optional theme-music indicator pill in the top-right slot of [EvTvTopBar].
class EvTvThemeCapsule extends StatelessWidget {
  const EvTvThemeCapsule({
    super.key,
    this.label = '主题曲',
    this.playing = true,
    this.focusNode,
    this.onPressed,
    this.onKeyEvent,
    this.onActivity,
  });

  final String label;
  final bool playing;
  final FocusNode? focusNode;
  final VoidCallback? onPressed, onActivity;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final dimmed = _EvTvTopBarDimScope.isDimmed(context);
    final onImage = _EvTvTopBarDimScope.isOnImage(context);
    final useDarkChrome = !theme.isPaper || onImage;
    return EvTvFocusable(
      kind: EvTvFocusKind.tab,
      focusNode: focusNode,
      onSelect: onPressed,
      onKeyEvent: onKeyEvent,
      onActivity: onActivity,
      semanticLabel: label,
      builder: (_, focused) {
        final rawFg = focused
            ? tokens.focusFg
            : (useDarkChrome ? const Color.fromRGBO(255, 255, 255, 0.88) : theme.ink2);
        final fg = (!focused && dimmed) ? rawFg.withValues(alpha: rawFg.a * 0.72) : rawFg;
        final barColor = focused ? fg : (dimmed ? theme.brand.withValues(alpha: 0.72) : theme.brand);
        final pad = EdgeInsets.symmetric(horizontal: scale.dp(18));
        final pill = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.music, size: scale.type.icon(scale.type.aux), color: fg),
            SizedBox(width: scale.dp(9)),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: fg, height: 1.0),
            ),
            if (playing) ...[
              SizedBox(width: scale.dp(9)),
              SizedBox(
                height: scale.dp(18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final f in const [0.40, 1.00, 0.65, 0.85])
                      Container(
                        width: scale.dp(3.5),
                        height: scale.dp(18 * f),
                        margin: EdgeInsets.only(right: scale.dp(3)),
                        decoration: BoxDecoration(
                          color: barColor,
                          borderRadius: BorderRadius.circular(scale.dp(2)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(54),
          decoration: BoxDecoration(
            color: focused ? tokens.focusBg : null,
            borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: focused
              ? Padding(padding: pad, child: Center(child: pill))
              : _TopBarGlass(
                  useDarkChrome: useDarkChrome,
                  dimmed: dimmed,
                  borderRadius: BorderRadius.circular(999),
                  padding: pad,
                  child: Center(child: pill),
                ),
        );
      },
    );
  }
}

class _TopBarGlass extends StatelessWidget {
  const _TopBarGlass({
    required this.useDarkChrome,
    required this.dimmed,
    required this.borderRadius,
    required this.child,
    this.padding,
  });

  final bool useDarkChrome;
  final bool dimmed;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isPaper = EvTheme.of(context).isPaper;
    if (isPaper && useDarkChrome) {
      // Smoked dark glass when floating over hero photography in Paper theme.
      final scale = EvTvScale.of(context);
      final topEdge = Color.fromRGBO(255, 255, 255, dimmed ? 0.06 : 0.14);
      final edgeInset = scale.dp(24);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Color.fromRGBO(20, 20, 24, dimmed ? 0.56 : 0.74),
          borderRadius: borderRadius,
          border: Border.all(
            color: Color.fromRGBO(255, 255, 255, dimmed ? 0.14 : 0.22),
            width: 1,
          ),
        ),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned(
              left: edgeInset,
              right: edgeInset,
              top: 1,
              height: 1,
              child: IgnorePointer(child: ColoredBox(color: topEdge)),
            ),
            if (padding != null) Padding(padding: padding!, child: child) else child,
          ],
        ),
      );
    }
    return EvTvGlass(
      dimmed: dimmed,
      borderRadius: borderRadius,
      padding: padding,
      child: child,
    );
  }
}

/// Centered frosted-pill TV top bar with optional left circular back button,
/// three [NavigationStyle] modes, page-scoped right actions, and user avatar.
class EvTvTopBar extends StatefulWidget {
  const EvTvTopBar({
    super.key,
    required this.zones,
    required this.activeTabId,
    this.profile,
    this.forceLit = false,
    this.navigationStyle = NavigationStyle.icon,
    this.showBackButton = false,
    this.onBackPressed,
    this.topBarActions = const [],
    this.topBarActionFocusNodes = const [],
    this.onImage = false,
    this.themeCapsule,
    this.themeCapsuleFocusNode,
    this.avatarFocusNode,
    this.onTabSelected,
    this.onAvatarPressed,
    this.onExitBottom,
    this.onFocusChange,
    this.onActivity,
  });

  final List<ZoneTile> zones;
  final String? activeTabId;
  final AccountProfile? profile;
  final bool forceLit;
  final NavigationStyle navigationStyle;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final List<Widget> topBarActions;
  final List<FocusNode> topBarActionFocusNodes;
  final bool onImage;
  final Widget? themeCapsule;
  final FocusNode? themeCapsuleFocusNode, avatarFocusNode;
  final ValueChanged<String>? onTabSelected;
  final VoidCallback? onAvatarPressed, onExitBottom, onActivity;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<EvTvTopBar> createState() => EvTvTopBarState();
}

class EvTvTopBarState extends State<EvTvTopBar> {
  final Map<String, FocusNode> _tabNodes = {};
  final FocusNode _backFocusNode = FocusNode(debugLabel: 'ev_tv_topbar_back');
  late final FocusNode avatarFocusNode =
      widget.avatarFocusNode ?? FocusNode(debugLabel: 'ev_tv_topbar_avatar');
  bool _hasFocus = false;

  bool get isLit => _hasFocus || widget.forceLit;

  List<({String id, String label, EvIconData icon})> get _tabs => [
    (id: 'home', label: '首页', icon: EvIcons.navHome),
    for (final z in widget.zones)
      (id: z.id, label: z.name, icon: EvIcons.byKey(z.iconKey)),
    (id: 'search', label: '搜索', icon: EvIcons.navSearch),
  ];

  FocusNode _tabNode(String id) =>
      _tabNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_tab_$id'));

  List<FocusNode> get _focusChain => [
    if (widget.showBackButton) _backFocusNode,
    for (final t in _tabs) _tabNode(t.id),
    for (final n in widget.topBarActionFocusNodes) n,
    if (widget.themeCapsule != null && widget.themeCapsuleFocusNode != null)
      widget.themeCapsuleFocusNode!,
    avatarFocusNode,
  ];

  void focusActiveTab() {
    final tabs = _tabs;
    final targetId =
        tabs.where((t) => t.id == widget.activeTabId).firstOrNull?.id ??
        tabs.first.id;
    final node = _tabNode(targetId);
    if (node.canRequestFocus) node.requestFocus();
  }

  void focusBackButton() {
    if (widget.showBackButton && _backFocusNode.canRequestFocus) {
      _backFocusNode.requestFocus();
    }
  }

  void focusAvatar() {
    if (avatarFocusNode.canRequestFocus) avatarFocusNode.requestFocus();
  }

  KeyEventResult _handleKey(FocusNode current, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    final nodes = _focusChain;
    final idx = nodes.indexOf(current);
    if (a == EvTvAction.left) {
      for (var i = idx - 1; i >= 0; i--) {
        if (evTvFocusUsable(nodes[i])) {
          nodes[i].requestFocus();
          break;
        }
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (idx >= 0) {
        for (var i = idx + 1; i < nodes.length; i++) {
          if (evTvFocusUsable(nodes[i])) {
            nodes[i].requestFocus();
            break;
          }
        }
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      widget.onExitBottom?.call();
      return KeyEventResult.handled;
    }
    return a == EvTvAction.up ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  KeyEventResult _handleActionKey(int actionIndex, KeyEvent event) {
    if (actionIndex >= 0 && actionIndex < widget.topBarActionFocusNodes.length) {
      return _handleKey(widget.topBarActionFocusNodes[actionIndex], event);
    }
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) return _handleKey(primary, event);
    return KeyEventResult.ignored;
  }

  @override
  void didUpdateWidget(EvTvTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final valid = {for (final t in _tabs) t.id};
    for (final k in _tabNodes.keys.where((k) => !valid.contains(k)).toList()) {
      _tabNodes.remove(k)?.dispose();
    }
  }

  @override
  void dispose() {
    _backFocusNode.dispose();
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    if (widget.avatarFocusNode == null) avatarFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final tabs = _tabs;
    final profile = widget.profile;
    final name = profile?.displayName.trim() ?? '';
    final lit = isLit;
    final dimmed = !lit;
    final useDarkChrome = !theme.isPaper || widget.onImage;
    final showIcon = widget.navigationStyle != NavigationStyle.text;
    final labelSize = widget.navigationStyle == NavigationStyle.icon
        ? scale.type.label
        : scale.type.body;

    return Focus(
      skipTraversal: true,
      onFocusChange: (f) {
        if (_hasFocus != f) {
          setState(() => _hasFocus = f);
          widget.onFocusChange?.call(f);
        }
      },
      child: _EvTvTopBarDimScope(
        dimmed: dimmed,
        onImage: widget.onImage,
        child: SizedBox(
          key: const Key('ev_tv_topbar_opacity'),
          height: scale.dp(68),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (widget.showBackButton)
                Positioned(
                  left: 0,
                  child: EvTvFocusable(
                    key: const Key('ev_tv_topbar_back'),
                    kind: EvTvFocusKind.tab,
                    focusNode: _backFocusNode,
                    onSelect: widget.onBackPressed,
                    onKeyEvent: _handleKey,
                    onActivity: widget.onActivity,
                    semanticLabel: '返回',
                    builder: (_, focused) {
                      final fg = focused
                          ? tokens.focusFg
                          : (useDarkChrome
                              ? const Color.fromRGBO(255, 255, 255, 0.90)
                              : theme.ink);
                      final icon = EvIcon(EvIcons.left, size: scale.type.iconButton(scale.dp(56)), color: fg);
                      return AnimatedContainer(
                        duration: EvDurations.fast,
                        curve: EvCurves.out,
                        width: scale.dp(56),
                        height: scale.dp(56),
                        decoration: BoxDecoration(
                          color: focused ? tokens.focusBg : null,
                          shape: BoxShape.circle,
                          boxShadow: focused ? tokens.focusRing(scale) : null,
                        ),
                        child: focused
                            ? Center(child: icon)
                            : _TopBarGlass(
                                useDarkChrome: useDarkChrome,
                                dimmed: dimmed,
                                borderRadius: BorderRadius.circular(999),
                                child: Center(child: icon),
                              ),
                      );
                    },
                  ),
                ),
              Align(
                alignment: Alignment.center,
                child: _TopBarGlass(
                  useDarkChrome: useDarkChrome,
                  dimmed: dimmed,
                  borderRadius: BorderRadius.circular(999),
                  padding: EdgeInsets.all(scale.dp(5)),
                  child: Row(
                    key: const Key('ev_tv_topbar_tabs'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < tabs.length; i++) ...[
                        if (i > 0) SizedBox(width: scale.dp(4)),
                        _buildTab(
                          theme: theme,
                          tokens: tokens,
                          scale: scale,
                          tab: tabs[i],
                          active: tabs[i].id == widget.activeTabId,
                          showIcon: showIcon,
                          showLabel:
                              widget.navigationStyle != NavigationStyle.icon ||
                              tabs[i].id == widget.activeTabId,
                          labelSize: labelSize,
                          useDarkChrome: useDarkChrome,
                          lit: lit,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.topBarActions.length; i++) ...[
                      Focus(
                        skipTraversal: true,
                        canRequestFocus: false,
                        onKeyEvent: (_, e) => _handleActionKey(i, e),
                        child: widget.topBarActions[i],
                      ),
                      SizedBox(width: scale.dp(10)),
                    ],
                    if (widget.themeCapsule != null) ...[
                      Focus(
                        skipTraversal: true,
                        canRequestFocus: false,
                        onKeyEvent: (_, e) => widget.themeCapsuleFocusNode != null
                            ? _handleKey(widget.themeCapsuleFocusNode!, e)
                            : KeyEventResult.ignored,
                        child: widget.themeCapsule!,
                      ),
                      SizedBox(width: scale.dp(12)),
                    ],
                    EvTvFocusable(
                      key: const Key('ev_tv_topbar_avatar'),
                      kind: EvTvFocusKind.tab,
                      focusNode: avatarFocusNode,
                      onSelect: widget.onAvatarPressed,
                      onKeyEvent: _handleKey,
                      onActivity: widget.onActivity,
                      semanticLabel: name.isNotEmpty ? '用户 $name' : '用户菜单',
                      builder: (_, focused) => Stack(
                        children: [
                          EvTvUserAvatar(
                            designDiameter: 54,
                            avatar: profile?.avatar,
                            profileId: profile?.id,
                            fallbackTitle:
                                name.isNotEmpty ? name.characters.first.toUpperCase() : 'U',
                            focused: focused,
                            faceScale: theme.isPaper ? 0.72 : 0.64,
                          ),
                          if (dimmed && !focused)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color.fromRGBO(0, 0, 0, 0.24),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab({
    required EvTheme theme,
    required EvTvTokens tokens,
    required EvTvScale scale,
    required ({String id, String label, EvIconData icon}) tab,
    required bool active,
    required bool showIcon,
    required bool showLabel,
    required double labelSize,
    required bool useDarkChrome,
    required bool lit,
  }) {
    return EvTvFocusable(
      key: Key('ev_tv_tab_${tab.id}'),
      kind: EvTvFocusKind.tab,
      focusNode: _tabNode(tab.id),
      onSelect: () => widget.onTabSelected?.call(tab.id),
      onKeyEvent: _handleKey,
      onActivity: widget.onActivity,
      semanticLabel: tab.label,
      builder: (_, focused) {
        final Color bg;
        final Color fg;
        if (focused) {
          bg = tokens.focusBg;
          fg = tokens.focusFg;
        } else if (active) {
          if (_hasFocus) {
            bg = useDarkChrome ? const Color.fromRGBO(255, 255, 255, 0.20) : theme.fill2;
            fg = useDarkChrome ? const Color(0xFFFFFFFF) : theme.ink;
          } else if (useDarkChrome) {
            bg = const Color.fromRGBO(245, 245, 247, 0.92);
            fg = const Color(0xFF141413);
          } else {
            bg = theme.fill2;
            fg = theme.ink;
          }
        } else {
          bg = const Color(0x00000000);
          fg = useDarkChrome
              ? Color.fromRGBO(255, 255, 255, lit ? 0.86 : 0.76)
              : (lit ? theme.ink2 : theme.ink2.withValues(alpha: 0.78));
        }

        final showTip =
            widget.navigationStyle == NavigationStyle.icon && !active && focused;
        final horizPad = showLabel ? scale.dp(20) : scale.dp(15);

        final List<BoxShadow>? pillShadow = focused
            ? (theme.isPaper
                ? [
                    BoxShadow(
                      color: const Color(0xFFD97757),
                      spreadRadius: scale.dp(2.5),
                    ),
                  ]
                : tokens.focusRing(scale))
            : null;

        final pill = AnimatedContainer(
          key: Key('ev_tv_tab_pill_${tab.id}'),
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(54),
          padding: EdgeInsets.symmetric(horizontal: horizPad),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            boxShadow: pillShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon)
                EvIcon(
                  tab.icon,
                  key: Key('ev_tv_tab_icon_${tab.id}'),
                  size: scale.type.icon(labelSize),
                  color: fg,
                ),
              ClipRect(
                child: AnimatedAlign(
                  alignment: Alignment.centerLeft,
                  widthFactor: showLabel ? 1.0 : 0.0,
                  duration: EvDurations.fast,
                  curve: EvCurves.out,
                  child: AnimatedOpacity(
                    key: Key('ev_tv_tab_label_opacity_${tab.id}'),
                    opacity: showLabel ? 1.0 : 0.0,
                    duration: EvDurations.fast,
                    child: Padding(
                      padding: EdgeInsets.only(left: showIcon ? scale.dp(10) : 0),
                      child: Text(
                        tab.label,
                        key: Key('ev_tv_tab_label_${tab.id}'),
                        maxLines: 1,
                        softWrap: false,
                        style: theme.bodyStyle(
                          labelSize,
                          fontWeight: FontWeight.w500,
                          color: fg,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        if (!showTip) return pill;
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            pill,
            Positioned(
              top: scale.dp(64),
              child: IgnorePointer(
                child: EvTvGlass(
                  key: Key('ev_tv_tab_tip_${tab.id}'),
                  solid: true,
                  borderRadius: BorderRadius.circular(scale.dp(10)),
                  padding: EdgeInsets.symmetric(
                    horizontal: scale.dp(14),
                    vertical: scale.dp(6),
                  ),
                  child: Text(
                    tab.label,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.bodyStyle(
                      scale.type.aux,
                      fontWeight: FontWeight.w600,
                      color: theme.ink,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
