import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_audio_menu.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_learning_popup.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_speed_menu.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_subtitles_menu.dart';

const kEvTvPlayerMenuAccent = Color(0xFFF3B48F);

/// Default W3.2 popup menu dispatcher plugged into [EvTvPlayerPage].
Widget? evTvDefaultPlayerMenuBuilder(
  BuildContext context, EvTvPlayerController controller, EvTvPlayerMenuKind menu, {
  EvTvPlayerLearningMenuContentBuilder? learningMenuContentBuilder,
}) => switch (menu) {
  EvTvPlayerMenuKind.subtitles => EvTvSubtitlesMenu(controller: controller),
  EvTvPlayerMenuKind.audio => EvTvAudioMenu(controller: controller),
  EvTvPlayerMenuKind.speed => EvTvSpeedMenu(controller: controller),
  EvTvPlayerMenuKind.learning => EvTvLearningMenu(controller: controller, contentBuilder: learningMenuContentBuilder),
  EvTvPlayerMenuKind.none => null,
};

/// Shared vertical D-pad handler for menu lists (up/down, optional horizontal, back).
KeyEventResult evTvMenuListKey(
  List<FocusNode> nodes, int idx, KeyEvent e, {
  VoidCallback? onBack, VoidCallback? onTopExit, ValueChanged<int>? onHorizontal,
}) {
  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
  if (a == EvTvAction.up) {
    if (idx > 0 && evTvFocusUsable(nodes[idx - 1])) { nodes[idx - 1].requestFocus(); } else { onTopExit?.call(); }
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.down) { if (idx + 1 < nodes.length && evTvFocusUsable(nodes[idx + 1])) nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
  if (onHorizontal != null && (a == EvTvAction.left || a == EvTvAction.right)) { onHorizontal(a == EvTvAction.left ? -1 : 1); return KeyEventResult.handled; }
  if (a == EvTvAction.back) { onBack?.call(); return KeyEventResult.handled; }
  return KeyEventResult.ignored;
}

/// Resizes [nodes] in place when [count] changes, keeping existing nodes and
/// deferring disposal of removed surplus nodes to post-frame (safe during `build`).
bool evTvResizeFocusNodes(List<FocusNode> nodes, int count, String prefix) {
  if (nodes.length == count) return false;
  if (nodes.length < count) {
    while (nodes.length < count) {
      nodes.add(FocusNode(debugLabel: '${prefix}_${nodes.length}'));
    }
  } else {
    final removed = nodes.sublist(count);
    nodes.removeRange(count, nodes.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final n in removed) { n.dispose(); }
    });
  }
  return true;
}

/// Spring-slide slot host shared by popup menus and drawers.
/// The solid content moves as a cached layer; group opacity would allocate
/// a second large translucent framebuffer over the native video surface.
class EvTvPlayerSlotHost<T> extends StatefulWidget {
  const EvTvPlayerSlotHost({
    super.key, required this.listenable, required this.noneValue, required this.contentBuilder,
    required this.slotKey, required this.bottomDu, required this.slideDu,
    this.fullWidth = false, this.scaleIn = false,
  });

  final ValueNotifier<T> listenable;
  final T noneValue;
  final Widget? Function(BuildContext context, T value) contentBuilder;
  final Key Function(T value) slotKey;
  final double bottomDu, slideDu;
  final bool fullWidth, scaleIn;

  @override
  State<EvTvPlayerSlotHost<T>> createState() => _EvTvPlayerSlotHostState<T>();
}

class _EvTvPlayerSlotHostState<T> extends State<EvTvPlayerSlotHost<T>> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this, duration: EvDurations.normal, reverseDuration: EvDurations.fast,
    value: widget.listenable.value != widget.noneValue ? 1.0 : 0.0,
  );
  late final _spring = CurvedAnimation(parent: _anim, curve: EvCurves.spring, reverseCurve: EvCurves.soft);
  final GlobalKey _contentKey = GlobalKey();
  late T _rendered = widget.listenable.value;
  bool _animating = false;

  @override void initState() { super.initState(); _anim.addStatusListener(_onStatus); widget.listenable.addListener(_onChanged); }

  @override
  void didUpdateWidget(EvTvPlayerSlotHost<T> old) {
    super.didUpdateWidget(old);
    if (!identical(old.listenable, widget.listenable)) {
      old.listenable.removeListener(_onChanged); widget.listenable.addListener(_onChanged); _onChanged();
    }
  }

  void _onChanged() {
    final next = widget.listenable.value;
    if (next != widget.noneValue) {
      final wasClosed = _rendered == widget.noneValue || _anim.status == AnimationStatus.dismissed || _anim.status == AnimationStatus.reverse;
      setState(() { _rendered = next; if (wasClosed) _animating = true; });
      if (wasClosed) _anim.forward();
    } else if (_rendered != widget.noneValue) {
      if (mounted) setState(() => _animating = true);
      _anim.reverse();
    }
  }

  void _onStatus(AnimationStatus s) {
    if (!mounted) return;
    if (s == AnimationStatus.completed && _animating) { setState(() => _animating = false); }
    else if (s == AnimationStatus.dismissed) { setState(() { _animating = false; _rendered = widget.noneValue; }); }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged); _anim.removeStatusListener(_onStatus);
    _spring.dispose(); _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.listenable.value, value = active != widget.noneValue ? active : _rendered;
    if (value == widget.noneValue || (!_animating && active == widget.noneValue)) return const SizedBox.shrink();
    final built = widget.contentBuilder(context, value);
    if (built == null) return const SizedBox.shrink();
    final scale = EvTvScale.of(context), child = RepaintBoundary(key: _contentKey, child: built);

    return Positioned(
      key: widget.slotKey(value), left: widget.fullWidth ? scale.safeHorizontal : null,
      right: scale.safeHorizontal, bottom: scale.dp(widget.bottomDu),
      child: IgnorePointer(
        ignoring: active == widget.noneValue,
        child: !_animating
            ? child
            : AnimatedBuilder(
                animation: _anim,
                builder: (_, c) {
                  final v = _spring.value;
                  Widget t = widget.scaleIn ? Transform.scale(scale: 0.96 + 0.04 * v, alignment: Alignment.bottomRight, child: c) : c!;
                  return Transform.translate(offset: Offset(0, scale.dp(widget.slideDu) * (1.0 - v)), child: t);
                },
                child: child,
              ),
      ),
    );
  }
}

/// Animated host for the player popup menu slot (`EvDurations.normal` + `EvCurves.spring`).
class EvTvPlayerMenuHost extends StatelessWidget {
  const EvTvPlayerMenuHost({super.key, required this.controller, required this.builder});
  final EvTvPlayerController controller;
  final EvTvPlayerMenuBuilder? builder;

  @override
  Widget build(BuildContext context) => EvTvPlayerSlotHost<EvTvPlayerMenuKind>(
    listenable: controller.activeMenu, noneValue: EvTvPlayerMenuKind.none,
    slotKey: (m) => Key('ev_tv_player_menu_slot_${m.name}'), bottomDu: 162, slideDu: 20, scaleIn: true,
    contentBuilder: (ctx, m) => builder?.call(ctx, controller, m),
  );
}

/// Solid TV popup menu surface mirroring `.pv-pop.solid` in `tv.html` (zero blur).
class EvTvPlayerMenuShell extends StatelessWidget {
  const EvTvPlayerMenuShell({super.key, this.surfaceKey, required this.child, this.header, this.footer, this.widthDu = 590, this.maxHeightDu = 760});
  final Key? surfaceKey;
  final Widget child;
  final Widget? header, footer;
  final double widthDu, maxHeightDu;

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: scale.dp(widthDu), maxWidth: scale.dp(widthDu), maxHeight: scale.dp(maxHeightDu)),
      child: EvTvGlass(
        key: surfaceKey, solid: true, opaqueSolid: true, borderRadius: BorderRadius.circular(scale.dp(23)), padding: EdgeInsets.all(scale.dp(12)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [?header, Flexible(child: ClipRect(child: child)), ?footer]),
      ),
    );
  }
}

/// Section header row inside a player popup menu (`.pv-pop h4`).
class EvTvPlayerMenuHeader extends StatelessWidget {
  const EvTvPlayerMenuHeader({super.key, required this.title, this.leading, this.trailing});
  final String title;
  final Widget? leading, trailing;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(scale.dp(16), scale.dp(10), scale.dp(16), scale.dp(8)),
      child: Row(children: [
        if (leading != null) ...[leading!, SizedBox(width: scale.dp(10))],
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: const Color.fromRGBO(255, 255, 255, 0.62)))),
        ?trailing,
      ]),
    );
  }
}

/// Subtitles / Audio switchable header tabs showing active tab + `◀ ▶` cue.
class EvTvPlayerMenuTrackTabs extends StatelessWidget {
  const EvTvPlayerMenuTrackTabs({super.key, required this.active, required this.onSwitch, this.trailing});
  final EvTvPlayerMenuKind active;
  final ValueChanged<EvTvPlayerMenuKind> onSwitch;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    Widget tab(EvTvPlayerMenuKind k, String label, Key key) {
      final on = active == k;
      return GestureDetector(
        key: key, behavior: HitTestBehavior.opaque, onTap: on ? null : () => onSwitch(k),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(5)),
          decoration: BoxDecoration(color: on ? const Color.fromRGBO(255, 255, 255, 0.14) : const Color(0x00000000), borderRadius: BorderRadius.circular(999)),
          child: Text(label, style: theme.bodyStyle(scale.auxFont(19), fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            color: on ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.50))),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(scale.dp(12), scale.dp(8), scale.dp(14), scale.dp(8)),
      child: Row(children: [tab(EvTvPlayerMenuKind.subtitles, '字幕', const Key('ev_tv_menu_tab_subs')), SizedBox(width: scale.dp(6)), tab(EvTvPlayerMenuKind.audio, '音轨', const Key('ev_tv_menu_tab_audio')), const Spacer(), ?trailing]),
    );
  }
}

/// Hairline horizontal divider inside a popup menu (`.pv-pop .sep`).
class EvTvPlayerMenuSep extends StatelessWidget {
  const EvTvPlayerMenuSep({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, margin: EdgeInsets.symmetric(horizontal: EvTvScale.of(context).dp(16), vertical: EvTvScale.of(context).dp(7)), color: const Color.fromRGBO(255, 255, 255, 0.12));
}

/// Focusable option row mirroring `.pv-opt` in `tv.html`.
class EvTvPlayerMenuOption extends StatelessWidget {
  const EvTvPlayerMenuOption({
    super.key, this.focusNode, this.autofocus = false, required this.title, this.subtitle,
    this.tag, this.checked = false, this.currentAccent = false, this.icon, this.iconColor,
    this.showChevron = false, this.trailing, this.onSelect, this.onFocusChange, this.onKeyEvent, this.onActivity,
  });

  final FocusNode? focusNode;
  final bool autofocus, checked, currentAccent, showChevron;
  final String title;
  final String? subtitle, tag;
  final EvIconData? icon;
  final Color? iconColor;
  final Widget? trailing;
  final VoidCallback? onSelect, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, enableScale: false, focusNode: focusNode, autofocus: autofocus,
      onSelect: onSelect, onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity,
      semanticLabel: subtitle != null && subtitle!.isNotEmpty ? '$title，$subtitle' : title,
      builder: (_, focused) {
        final fg = focused ? const Color(0xFF0B0B0D) : (currentAccent ? kEvTvPlayerMenuAccent : const Color(0xFFF5F5F7));
        final subFg = focused ? const Color.fromRGBO(0, 0, 0, 0.58) : const Color.fromRGBO(255, 255, 255, 0.56);
        final leadColor = focused ? const Color(0xFF0B0B0D) : (iconColor ?? (checked || currentAccent ? kEvTvPlayerMenuAccent : const Color.fromRGBO(255, 255, 255, 0.72)));

        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, constraints: BoxConstraints(minHeight: scale.dp(58)),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(9)),
          decoration: BoxDecoration(
            color: focused ? const Color(0xFFFFFFFF) : const Color(0x00000000), borderRadius: BorderRadius.circular(scale.dp(14)),
            boxShadow: focused ? [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.38), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(10))] : null,
          ),
          child: Row(children: [
            SizedBox(width: scale.dp(28), child: Center(child: icon != null
                ? EvIcon(icon!, size: scale.dp(24), color: leadColor, forcePaper: false)
                : (checked ? EvIcon(EvIcons.check, size: scale.dp(24), color: leadColor, forcePaper: false) : const SizedBox.shrink()))),
            SizedBox(width: scale.dp(14)),
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.2)),
              if (subtitle != null && subtitle!.isNotEmpty) ...[SizedBox(height: scale.dp(3)), Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: subFg, height: 1.25))],
            ])),
            if (tag != null && tag!.isNotEmpty) ...[
              SizedBox(width: scale.dp(10)),
              Container(padding: EdgeInsets.symmetric(horizontal: scale.dp(9), vertical: scale.dp(3)),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(scale.dp(6)), border: Border.all(color: focused ? const Color.fromRGBO(0, 0, 0, 0.22) : const Color.fromRGBO(255, 255, 255, 0.22))),
                child: Text(tag!, maxLines: 1, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w500, color: subFg, height: 1.0))),
            ],
            if (trailing != null) ...[SizedBox(width: scale.dp(10)), trailing!],
            if (showChevron) ...[SizedBox(width: scale.dp(8)), EvIcon(EvIcons.right, size: scale.dp(20), color: subFg, forcePaper: false)],
          ]),
        );
      },
    );
  }
}

/// Footer hint bar with remote key caps (`.pv-foot`).
class EvTvPlayerMenuFooter extends StatelessWidget {
  const EvTvPlayerMenuFooter({super.key, required this.hints});
  final List<({String? keyCap, String text})> hints;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final style = theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.52));
    return Padding(
      padding: EdgeInsets.fromLTRB(scale.dp(16), scale.dp(10), scale.dp(16), scale.dp(4)),
      child: Wrap(spacing: scale.dp(12), runSpacing: scale.dp(6), crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final h in hints) Row(mainAxisSize: MainAxisSize.min, children: [if (h.keyCap?.isNotEmpty == true) ...[EvTvKeyCap(label: h.keyCap!), SizedBox(width: scale.dp(6))], Text(h.text, style: style)]),
      ]),
    );
  }
}
