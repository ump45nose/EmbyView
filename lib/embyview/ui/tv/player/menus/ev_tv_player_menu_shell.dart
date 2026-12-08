import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_audio_menu.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_learning_popup.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_speed_menu.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_subtitles_menu.dart';

const kEvTvPlayerMenuAccent = Color(0xFFF3B48F);

/// Default popup menu dispatcher plugged into [EvTvPlayerPage].
Widget? evTvDefaultPlayerMenuBuilder(
  BuildContext context,
  EvTvPlayerController controller,
  EvTvPlayerMenuKind menu, {
  EvTvPlayerLearningMenuContentBuilder? learningMenuContentBuilder,
}) => switch (menu) {
  EvTvPlayerMenuKind.subtitles => EvTvSubtitlesMenu(controller: controller),
  EvTvPlayerMenuKind.audio => EvTvAudioMenu(controller: controller),
  EvTvPlayerMenuKind.speed => EvTvSpeedMenu(controller: controller),
  EvTvPlayerMenuKind.learning => EvTvLearningMenu(
    controller: controller,
    contentBuilder: learningMenuContentBuilder,
  ),
  EvTvPlayerMenuKind.none => null,
};

/// Shared vertical D-pad handler for menu lists (up/down, edge-clamped left/right, back).
KeyEventResult evTvMenuListKey(
  List<FocusNode> nodes,
  int idx,
  KeyEvent e, {
  VoidCallback? onBack,
  VoidCallback? onTopExit,
  ValueChanged<int>? onHorizontal,
}) {
  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
  if (a == EvTvAction.up) {
    if (idx > 0 && evTvFocusUsable(nodes[idx - 1])) {
      nodes[idx - 1].requestFocus();
    } else {
      onTopExit?.call();
    }
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.down) {
    if (idx + 1 < nodes.length && evTvFocusUsable(nodes[idx + 1])) {
      nodes[idx + 1].requestFocus();
    }
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.left || a == EvTvAction.right) {
    onHorizontal?.call(a == EvTvAction.left ? -1 : 1);
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.back) {
    onBack?.call();
    return KeyEventResult.handled;
  }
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
      for (final n in removed) {
        n.dispose();
      }
    });
  }
  return true;
}

/// Spring-slide slot host shared by popup menus and drawers.
/// The solid content moves as a cached layer; group opacity would allocate
/// a second large translucent framebuffer over the native video surface.
class EvTvPlayerSlotHost<T> extends StatefulWidget {
  const EvTvPlayerSlotHost({
    super.key,
    required this.listenable,
    required this.noneValue,
    required this.contentBuilder,
    required this.slotKey,
    required this.bottomDu,
    required this.slideDu,
    this.fullWidth = false,
    this.scaleIn = false,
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

class _EvTvPlayerSlotHostState<T> extends State<EvTvPlayerSlotHost<T>>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: EvDurations.normal,
    reverseDuration: EvDurations.fast,
    value: widget.listenable.value != widget.noneValue ? 1.0 : 0.0,
  );
  late final _spring = CurvedAnimation(
    parent: _anim,
    curve: EvCurves.spring,
    reverseCurve: EvCurves.soft,
  );
  final GlobalKey _contentKey = GlobalKey();
  late T _rendered = widget.listenable.value;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onStatus);
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(EvTvPlayerSlotHost<T> old) {
    super.didUpdateWidget(old);
    if (!identical(old.listenable, widget.listenable)) {
      old.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
      _onChanged();
    }
  }

  void _onChanged() {
    final next = widget.listenable.value;
    if (next != widget.noneValue) {
      final wasClosed =
          _rendered == widget.noneValue ||
          _anim.status == AnimationStatus.dismissed ||
          _anim.status == AnimationStatus.reverse;
      setState(() {
        _rendered = next;
        if (wasClosed) _animating = true;
      });
      if (wasClosed) _anim.forward();
    } else if (_rendered != widget.noneValue) {
      if (mounted) setState(() => _animating = true);
      _anim.reverse();
    }
  }

  void _onStatus(AnimationStatus s) {
    if (!mounted) return;
    if (s == AnimationStatus.completed && _animating) {
      setState(() => _animating = false);
    } else if (s == AnimationStatus.dismissed) {
      setState(() {
        _animating = false;
        _rendered = widget.noneValue;
      });
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    _anim.removeStatusListener(_onStatus);
    _spring.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.listenable.value;
    final value = active != widget.noneValue ? active : _rendered;
    if (value == widget.noneValue || (!_animating && active == widget.noneValue)) {
      return const SizedBox.shrink();
    }
    final built = widget.contentBuilder(context, value);
    if (built == null) return const SizedBox.shrink();
    final scale = EvTvScale.of(context);
    final child = RepaintBoundary(key: _contentKey, child: built);

    return Positioned(
      key: widget.slotKey(value),
      left: widget.fullWidth ? scale.safeHorizontal : null,
      right: scale.safeHorizontal,
      bottom: scale.dp(widget.bottomDu),
      child: IgnorePointer(
        ignoring: active == widget.noneValue,
        child: !_animating
            ? child
            : AnimatedBuilder(
                animation: _anim,
                builder: (_, c) {
                  final v = _spring.value;
                  final t = widget.scaleIn
                      ? Transform.scale(
                          scale: 0.96 + 0.04 * v,
                          alignment: Alignment.bottomRight,
                          child: c,
                        )
                      : c!;
                  return Transform.translate(
                    offset: Offset(0, scale.dp(widget.slideDu) * (1.0 - v)),
                    child: t,
                  );
                },
                child: child,
              ),
      ),
    );
  }
}

/// Animated host for the player popup menu slot (`EvDurations.normal` + `EvCurves.spring`).
class EvTvPlayerMenuHost extends StatelessWidget {
  const EvTvPlayerMenuHost({
    super.key,
    required this.controller,
    required this.builder,
  });
  final EvTvPlayerController controller;
  final EvTvPlayerMenuBuilder? builder;

  @override
  Widget build(BuildContext context) => EvTvPlayerSlotHost<EvTvPlayerMenuKind>(
    listenable: controller.activeMenu,
    noneValue: EvTvPlayerMenuKind.none,
    slotKey: (m) => Key('ev_tv_player_menu_slot_${m.name}'),
    bottomDu: 218,
    slideDu: 20,
    scaleIn: true,
    contentBuilder: (ctx, m) => builder?.call(ctx, controller, m),
  );
}

/// High-opacity solid TV popup menu surface (`EvTvTokens.solid`, zero `BackdropFilter`).
class EvTvPlayerMenuShell extends StatelessWidget {
  const EvTvPlayerMenuShell({
    super.key,
    this.surfaceKey,
    required this.child,
    this.header,
    this.footer,
    this.widthDu = 590,
    this.maxHeightDu = 780,
    this.shrinkWrapWidth = false,
    this.paddingDu = 12,
  });

  final Key? surfaceKey;
  final Widget child;
  final Widget? header, footer;
  final double widthDu, maxHeightDu, paddingDu;
  final bool shrinkWrapWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final border = tokens.isPaper
        ? const Color(0xFFDEDAD0)
        : const Color.fromRGBO(255, 255, 255, 0.12);
    final shadow = BoxShadow(
      color: Color.fromRGBO(0, 0, 0, tokens.isPaper ? 0.14 : 0.45),
      offset: Offset(0, scale.dp(8)),
      blurRadius: scale.dp(14),
    );

    final content = DecoratedBox(
      key: surfaceKey,
      decoration: BoxDecoration(
        color: tokens.solid,
        borderRadius: BorderRadius.circular(scale.dp(20)),
        border: Border.all(color: border, width: 1),
        boxShadow: [shadow],
      ),
      child: Padding(
        padding: EdgeInsets.all(scale.dp(paddingDu)),
        child: shrinkWrapWidth
            ? child
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?header,
                  Flexible(child: ClipRect(child: child)),
                  ?footer,
                ],
              ),
      ),
    );

    return ConstrainedBox(
      constraints: shrinkWrapWidth
          ? BoxConstraints(maxHeight: scale.dp(maxHeightDu))
          : BoxConstraints(
              minWidth: scale.dp(widthDu),
              maxWidth: scale.dp(widthDu),
              maxHeight: scale.dp(maxHeightDu),
            ),
      child: content,
    );
  }
}

/// Vertical scroll wrapper for popup menu option lists that aligns the visible
/// viewport to [maxHeightDu] and overlays a smooth top/bottom [ShaderMask] fade
/// whenever more options extend beyond the viewport (`extentBefore/After > 4`).
class EvTvPlayerMenuFadeScroll extends StatefulWidget {
  const EvTvPlayerMenuFadeScroll({
    super.key,
    required this.child,
    this.maxHeightDu,
    this.fadeHeightDu = 32.0,
    this.controller,
  });

  final Widget child;
  final double? maxHeightDu;
  final double fadeHeightDu;
  final ScrollController? controller;

  @override
  State<EvTvPlayerMenuFadeScroll> createState() =>
      _EvTvPlayerMenuFadeScrollState();
}

class _EvTvPlayerMenuFadeScrollState extends State<EvTvPlayerMenuFadeScroll> {
  static const double _kThreshold = 4.0;
  ScrollController? _owned;
  bool _fadeTop = false;
  bool _fadeBottom = false;

  ScrollController get _ctrl => widget.controller ?? (_owned ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_syncFade);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  @override
  void didUpdateWidget(EvTvPlayerMenuFadeScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      (oldWidget.controller ?? _owned)?.removeListener(_syncFade);
      if (widget.controller != null && _owned != null) {
        _owned!.dispose();
        _owned = null;
      }
      _ctrl.addListener(_syncFade);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  void _syncFade() {
    if (!mounted || !_ctrl.hasClients) return;
    final pos = _ctrl.position;
    if (!pos.hasContentDimensions) return;
    final top = pos.extentBefore > _kThreshold;
    final bottom = pos.extentAfter > _kThreshold;
    if (top != _fadeTop || bottom != _fadeBottom) {
      setState(() {
        _fadeTop = top;
        _fadeBottom = bottom;
      });
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_syncFade);
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context);
    final fadePx = scale.dp(widget.fadeHeightDu);
    Widget content = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _syncFade();
        return false;
      },
      child: SingleChildScrollView(
        controller: _ctrl,
        child: widget.child,
      ),
    );
    if (_fadeTop || _fadeBottom) {
      content = ShaderMask(
        key: const Key('ev_tv_menu_scroll_fade_mask'),
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final h = bounds.height;
          final frac = h > 0 ? (fadePx / h).clamp(0.02, 0.25) : 0.08;
          final List<Color> colors;
          final List<double> stops;
          if (_fadeTop && _fadeBottom) {
            colors = const [
              Color(0x00FFFFFF),
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ];
            stops = [0.0, frac, 1.0 - frac, 1.0];
          } else if (_fadeTop) {
            colors = const [Color(0x00FFFFFF), Color(0xFFFFFFFF)];
            stops = [0.0, frac];
          } else {
            colors = const [Color(0xFFFFFFFF), Color(0x00FFFFFF)];
            stops = [1.0 - frac, 1.0];
          }
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ).createShader(bounds);
        },
        child: content,
      );
    }
    if (widget.maxHeightDu != null) {
      content = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: scale.dp(widget.maxHeightDu!)),
        child: content,
      );
    }
    return content;
  }
}

/// Section header row inside a player popup menu (`.evpop h4`).
class EvTvPlayerMenuHeader extends StatelessWidget {
  const EvTvPlayerMenuHeader({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
  });
  final String title;
  final Widget? leading, trailing;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final fg = tokens.isPaper
        ? tokens.inkMuted
        : const Color.fromRGBO(255, 255, 255, 0.58);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        scale.dp(16),
        scale.dp(10),
        scale.dp(14),
        scale.dp(8),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, SizedBox(width: scale.dp(10))],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(
                scale.type.aux,
                fontWeight: FontWeight.w600,
                color: fg,
                height: 1.15,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Legacy compatibility header tabs (retained for callers outside `menus/`).
class EvTvPlayerMenuTrackTabs extends StatelessWidget {
  const EvTvPlayerMenuTrackTabs({
    super.key,
    required this.active,
    required this.onSwitch,
    this.trailing,
  });
  final EvTvPlayerMenuKind active;
  final ValueChanged<EvTvPlayerMenuKind> onSwitch;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    Widget tab(EvTvPlayerMenuKind k, String label, Key key) {
      final on = active == k;
      return GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: on ? null : () => onSwitch(k),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: scale.dp(14),
            vertical: scale.dp(6),
          ),
          decoration: BoxDecoration(
            color: on ? tokens.activeBg : const Color(0x00000000),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: theme.bodyStyle(
              scale.type.aux,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? tokens.activeFg : tokens.inkMuted,
              height: 1.1,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        scale.dp(12),
        scale.dp(8),
        scale.dp(14),
        scale.dp(8),
      ),
      child: Row(
        children: [
          tab(EvTvPlayerMenuKind.subtitles, '字幕', const Key('ev_tv_menu_tab_subs')),
          SizedBox(width: scale.dp(6)),
          tab(EvTvPlayerMenuKind.audio, '音轨', const Key('ev_tv_menu_tab_audio')),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// Hairline horizontal divider inside a popup menu (`.evpop .sep`).
class EvTvPlayerMenuSep extends StatelessWidget {
  const EvTvPlayerMenuSep({super.key});
  @override
  Widget build(BuildContext context) {
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    return Container(
      height: 1,
      margin: EdgeInsets.symmetric(
        horizontal: scale.dp(14),
        vertical: scale.dp(8),
      ),
      color: tokens.isPaper
          ? const Color(0xFFE5E2D7)
          : const Color.fromRGBO(255, 255, 255, 0.12),
    );
  }
}

/// Focusable option row aligned with `.evopt` in `tv4` and Paper/Cinema dual-theme focus.
class EvTvPlayerMenuOption extends StatelessWidget {
  const EvTvPlayerMenuOption({
    super.key,
    this.focusNode,
    this.autofocus = false,
    required this.title,
    this.subtitle,
    this.tag,
    this.checked = false,
    this.currentAccent = false,
    this.icon,
    this.iconColor,
    this.trailingIcon,
    this.trailingIconColor,
    this.showChevron = false,
    this.trailing,
    this.onSelect,
    this.onFocusChange,
    this.onKeyEvent,
    this.onActivity,
  });

  final FocusNode? focusNode;
  final bool autofocus, checked, currentAccent, showChevron;
  final String title;
  final String? subtitle, tag;
  final EvIconData? icon, trailingIcon;
  final Color? iconColor, trailingIconColor;
  final Widget? trailing;
  final VoidCallback? onSelect, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      enableScale: false,
      focusNode: focusNode,
      autofocus: autofocus,
      onSelect: onSelect,
      onFocusChange: onFocusChange,
      onKeyEvent: onKeyEvent,
      onActivity: onActivity,
      semanticLabel: subtitle != null && subtitle!.isNotEmpty
          ? '$title，$subtitle'
          : title,
      builder: (_, focused) {
        final isPaper = tokens.isPaper;
        final Color bg;
        final Border? border;
        final Color fg;
        final Color subFg;
        final Color leadColor;
        final Color tagBorder;
        final Color tagFg;
        final Color tailColor;

        if (isPaper) {
          bg = focused ? tokens.focusBg : const Color(0x00000000);
          border = null;
          fg = focused ? tokens.focusFg : tokens.ink;
          subFg = focused
              ? const Color.fromRGBO(250, 249, 245, 0.78)
              : tokens.inkMuted;
          leadColor = focused
              ? (checked ? kEvTvPlayerMenuAccent : tokens.focusFg)
              : (iconColor ??
                    (checked || currentAccent
                        ? tokens.accent
                        : tokens.inkMuted));
          tagBorder = focused
              ? const Color.fromRGBO(250, 249, 245, 0.38)
              : const Color(0xFFD5D1C5);
          tagFg = focused ? tokens.focusFg : tokens.inkMuted;
          tailColor = focused
              ? (trailingIconColor == kEvTvPlayerMenuAccent
                    ? kEvTvPlayerMenuAccent
                    : tokens.focusFg)
              : (trailingIconColor ?? tokens.inkMuted);
        } else {
          bg = focused
              ? const Color.fromRGBO(255, 255, 255, 0.10)
              : const Color(0x00000000);
          border = focused
              ? Border.all(
                  color: const Color(0xFFFFFFFF),
                  width: math.max(2.0, scale.dp(2.5)),
                )
              : null;
          fg = focused ? const Color(0xFFFFFFFF) : tokens.ink;
          subFg = focused
              ? const Color.fromRGBO(255, 255, 255, 0.68)
              : const Color.fromRGBO(255, 255, 255, 0.56);
          leadColor = checked
              ? tokens.accent
              : (focused
                    ? (iconColor ?? const Color(0xFFFFFFFF))
                    : (iconColor ?? const Color.fromRGBO(255, 255, 255, 0.72)));
          tagBorder = focused
              ? const Color.fromRGBO(255, 255, 255, 0.28)
              : const Color.fromRGBO(255, 255, 255, 0.18);
          tagFg = focused
              ? const Color.fromRGBO(255, 255, 255, 0.84)
              : const Color.fromRGBO(255, 255, 255, 0.58);
          tailColor =
              trailingIconColor ??
              (focused
                  ? const Color.fromRGBO(255, 255, 255, 0.82)
                  : const Color.fromRGBO(255, 255, 255, 0.54));
        }

        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          constraints: BoxConstraints(minHeight: scale.dp(64)),
          padding: EdgeInsets.symmetric(
            horizontal: scale.dp(16),
            vertical: scale.dp(10),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(scale.dp(14)),
            border: border,
          ),
          child: Row(
            children: [
              SizedBox(
                width: scale.type.icon(scale.type.body),
                child: Center(
                  child: icon != null
                      ? EvIcon(
                          icon!,
                          size: scale.type.icon(scale.type.body),
                          color: leadColor,
                          forcePaper: isPaper,
                        )
                      : (checked
                            ? EvIcon(
                                EvIcons.check,
                                size: scale.type.marker(scale.type.body),
                                color: leadColor,
                                forcePaper: isPaper,
                              )
                            : const SizedBox.shrink()),
                ),
              ),
              SizedBox(width: scale.dp(14)),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.type.body,
                        fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      SizedBox(height: scale.dp(3)),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          scale.type.aux,
                          color: subFg,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (tag != null && tag!.isNotEmpty) ...[
                SizedBox(width: scale.dp(10)),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: scale.dp(10),
                    vertical: scale.dp(3),
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(scale.dp(6)),
                    border: Border.all(color: tagBorder),
                  ),
                  child: Text(
                    tag!,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.bodyStyle(
                      scale.type.aux,
                      fontWeight: FontWeight.w500,
                      color: tagFg,
                      height: 1.05,
                    ),
                  ),
                ),
              ],
              if (trailingIcon != null) ...[
                SizedBox(width: scale.dp(10)),
                EvIcon(
                  trailingIcon!,
                  size: scale.type.icon(scale.type.body),
                  color: tailColor,
                  forcePaper: isPaper,
                ),
              ],
              if (trailing != null) ...[SizedBox(width: scale.dp(10)), trailing!],
              if (showChevron) ...[
                SizedBox(width: scale.dp(8)),
                EvIcon(
                  EvIcons.right,
                  size: scale.type.marker(scale.type.body),
                  color: subFg,
                  forcePaper: isPaper,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Footer hint bar with remote key caps (retained for compatibility with legacy subpages).
class EvTvPlayerMenuFooter extends StatelessWidget {
  const EvTvPlayerMenuFooter({super.key, required this.hints});
  final List<({String? keyCap, String text})> hints;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final style = theme.bodyStyle(scale.type.aux, color: tokens.inkMuted);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        scale.dp(16),
        scale.dp(10),
        scale.dp(16),
        scale.dp(4),
      ),
      child: Wrap(
        spacing: scale.dp(12),
        runSpacing: scale.dp(6),
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final h in hints)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (h.keyCap?.isNotEmpty == true) ...[
                  EvTvKeyCap(label: h.keyCap!),
                  SizedBox(width: scale.dp(6)),
                ],
                Text(h.text, style: style),
              ],
            ),
        ],
      ),
    );
  }
}
