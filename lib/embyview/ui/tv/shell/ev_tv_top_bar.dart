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

class _EvTvTopBarDimScope extends InheritedWidget {
  const _EvTvTopBarDimScope({required this.dimmed, required super.child});
  final bool dimmed;
  static bool isDimmed(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_EvTvTopBarDimScope>()?.dimmed ?? false;
  @override
  bool updateShouldNotify(_EvTvTopBarDimScope oldWidget) => oldWidget.dimmed != dimmed;
}

/// Optional theme-music indicator pill in the top-right slot of [EvTvTopBar].
class EvTvThemeCapsule extends StatelessWidget {
  const EvTvThemeCapsule({super.key, this.label = '主题曲', this.playing = true, this.focusNode, this.onPressed, this.onKeyEvent, this.onActivity});

  final String label;
  final bool playing;
  final FocusNode? focusNode;
  final VoidCallback? onPressed, onActivity;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final dimmed = _EvTvTopBarDimScope.isDimmed(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.tab, focusNode: focusNode, onSelect: onPressed, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: label,
      builder: (_, focused) {
        final rawFg = focused ? EvTvFocusStyle.invertedFg(theme) : theme.ink2;
        final fg = (!focused && dimmed) ? rawFg.withValues(alpha: rawFg.a * 0.58) : rawFg;
        final barColor = focused ? fg : (dimmed ? theme.brand.withValues(alpha: 0.58) : theme.brand);
        final pad = EdgeInsets.symmetric(horizontal: scale.dp(18));
        final pill = Row(mainAxisSize: MainAxisSize.min, children: [
          EvIcon(EvIcons.music, size: scale.dp(22), color: fg), SizedBox(width: scale.dp(9)),
          Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w500, color: fg, height: 1.0)),
          if (playing) ...[
            SizedBox(width: scale.dp(9)),
            SizedBox(height: scale.dp(18), child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final f in const [0.40, 1.00, 0.65, 0.85])
                Container(width: scale.dp(3.5), height: scale.dp(18 * f), margin: EdgeInsets.only(right: scale.dp(3)),
                  decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(scale.dp(2)))),
            ])),
          ],
        ]);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(44),
          decoration: BoxDecoration(color: focused ? EvTvFocusStyle.invertedBg(theme) : null, borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
          child: focused ? Padding(padding: pad, child: Center(child: pill)) : EvTvGlass(dimmed: dimmed, borderRadius: BorderRadius.circular(999), padding: pad, child: Center(child: pill)),
        );
      },
    );
  }
}

/// TV top navigation bar: dims to 55% while browsing, brightens to 100% on focus.
class EvTvTopBar extends StatefulWidget {
  const EvTvTopBar({
    super.key, required this.zones, required this.activeTabId, this.profile, this.forceLit = false,
    this.themeCapsule, this.themeCapsuleFocusNode, this.avatarFocusNode,
    this.onTabSelected, this.onAvatarPressed, this.onExitBottom, this.onFocusChange, this.onActivity,
  });

  final List<ZoneTile> zones;
  final String? activeTabId;
  final AccountProfile? profile;
  final bool forceLit;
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
  late final FocusNode avatarFocusNode = widget.avatarFocusNode ?? FocusNode(debugLabel: 'ev_tv_topbar_avatar');
  bool _hasFocus = false;

  bool get isLit => _hasFocus || widget.forceLit;

  List<({String id, String label, EvIconData? icon})> get _tabs => [
    (id: 'home', label: '首页', icon: null),
    for (final z in widget.zones) (id: z.id, label: z.name, icon: null),
    (id: 'search', label: '搜索', icon: EvIcons.mic),
  ];

  FocusNode _tabNode(String id) => _tabNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_tab_$id'));

  void focusActiveTab() {
    final tabs = _tabs, node = _tabNode(tabs.where((t) => t.id == widget.activeTabId).firstOrNull?.id ?? tabs.first.id);
    if (node.canRequestFocus) node.requestFocus();
  }

  void focusAvatar() { if (avatarFocusNode.canRequestFocus) avatarFocusNode.requestFocus(); }

  KeyEventResult _handleKey(FocusNode current, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    final nodes = [for (final t in _tabs) _tabNode(t.id), if (widget.themeCapsule != null && widget.themeCapsuleFocusNode != null) widget.themeCapsuleFocusNode!, avatarFocusNode];
    final idx = nodes.indexOf(current);
    if (a == EvTvAction.left) { if (idx > 0 && nodes[idx - 1].canRequestFocus) nodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right) { if (idx >= 0 && idx + 1 < nodes.length && nodes[idx + 1].canRequestFocus) nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { widget.onExitBottom?.call(); return KeyEventResult.handled; }
    return a == EvTvAction.up ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  void didUpdateWidget(EvTvTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final valid = {for (final t in _tabs) t.id};
    for (final k in _tabNodes.keys.where((k) => !valid.contains(k)).toList()) { _tabNodes.remove(k)?.dispose(); }
  }

  @override
  void dispose() {
    for (final n in _tabNodes.values) { n.dispose(); }
    if (widget.avatarFocusNode == null) avatarFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), tabs = _tabs;
    final profile = widget.profile, name = profile?.displayName.trim() ?? '';
    final lit = isLit, dimmed = !lit;
    final dimFactor = lit ? 1.0 : 0.55;
    Color dimColor(Color c) => lit ? c : c.withValues(alpha: c.a * dimFactor);

    return Focus(
      skipTraversal: true,
      onFocusChange: (f) { if (_hasFocus != f) { setState(() => _hasFocus = f); widget.onFocusChange?.call(f); } },
      child: _EvTvTopBarDimScope(
        dimmed: dimmed,
        child: SizedBox(key: const Key('ev_tv_topbar_opacity'), height: scale.dp(60), child: Row(children: [
          Container(width: scale.dp(36), height: scale.dp(36), alignment: Alignment.center,
            decoration: BoxDecoration(color: dimColor(theme.brand), borderRadius: BorderRadius.circular(scale.dp(10))),
            child: EvIcon(EvIcons.play, size: scale.dp(22), color: lit ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.72))),
          SizedBox(width: scale.dp(12)),
          Text('EmbyView', style: theme.displayStyle(scale.displayFont(26), color: dimColor(theme.ink), height: 1.0)),
          const Spacer(),
          EvTvGlass(dimmed: dimmed, borderRadius: BorderRadius.circular(999), padding: EdgeInsets.all(scale.dp(5)), child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < tabs.length; i++) ...[
              if (i > 0) SizedBox(width: scale.dp(4)),
              EvTvFocusable(
                key: Key('ev_tv_tab_${tabs[i].id}'), kind: EvTvFocusKind.tab, focusNode: _tabNode(tabs[i].id),
                onSelect: () => widget.onTabSelected?.call(tabs[i].id), onKeyEvent: _handleKey, onActivity: widget.onActivity, semanticLabel: tabs[i].label,
                builder: (_, focused) {
                  final active = tabs[i].id == widget.activeTabId;
                  final bg = focused ? EvTvFocusStyle.invertedBg(theme) : (active ? dimColor(theme.fill2) : const Color(0x00000000));
                  final fg = focused ? EvTvFocusStyle.invertedFg(theme) : dimColor(active ? theme.ink : theme.ink2);
                  return AnimatedContainer(
                    duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(50), padding: EdgeInsets.symmetric(horizontal: scale.dp(22)), alignment: Alignment.center,
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (tabs[i].icon != null) ...[EvIcon(tabs[i].icon!, size: scale.dp(24), color: fg), SizedBox(width: scale.dp(8))],
                      Text(tabs[i].label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: (active || focused) ? FontWeight.w700 : FontWeight.w500, color: fg, height: 1.0)),
                    ]),
                  );
                },
              ),
            ],
          ])),
          const Spacer(),
          if (widget.themeCapsule != null) ...[widget.themeCapsule!, SizedBox(width: scale.dp(14))],
          EvTvFocusable(
            key: const Key('ev_tv_topbar_avatar'), kind: EvTvFocusKind.tab, focusNode: avatarFocusNode,
            onSelect: widget.onAvatarPressed, onKeyEvent: _handleKey, onActivity: widget.onActivity,
            semanticLabel: name.isNotEmpty ? '用户 $name' : '用户菜单',
            builder: (_, focused) => Stack(children: [
              EvTvUserAvatar(
                designDiameter: 50, avatar: profile?.avatar, profileId: profile?.id,
                fallbackTitle: name.isNotEmpty ? name.characters.first.toUpperCase() : 'U',
                focused: focused, faceScale: theme.isPaper ? 0.72 : 0.64,
              ),
              if (dimmed && !focused)
                Positioned.fill(child: IgnorePointer(child: DecoratedBox(
                  decoration: BoxDecoration(color: theme.bg.withValues(alpha: 0.42), shape: BoxShape.circle),
                ))),
            ]),
          ),
        ])),
      ),
    );
  }
}
