import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Unified player bottom-bar button (`.osd .cb`):
/// - Height / min-width: `3.5rem` desk / `2.875rem` big
/// - Icon size: `2.0rem` desk / `1.5rem` big
/// - Variants: icon only, icon + current value [label], or [active] state
/// - Focus: solid white `#F5F5F7` pill with `#0B0B0D` foreground and `1.06` scale.
class EvPlayerBarButton extends StatefulWidget {
  const EvPlayerBarButton({
    super.key,
    required this.icon,
    this.label,
    this.active = false,
    this.primary = false,
    this.highlighted = false,
    this.activeAccent = const Color(0xFFFFD57E),
    this.tooltip,
    this.semanticLabel,
    this.onPressed,
    this.focusNode,
    this.previewFocused = false,
  });

  final EvIconData icon;
  final String? label;
  final bool active;
  final bool primary;
  final bool highlighted;
  final Color activeAccent;
  final String? tooltip;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool previewFocused;

  @override
  State<EvPlayerBarButton> createState() => _EvPlayerBarButtonState();
}

class _EvPlayerBarButtonState extends State<EvPlayerBarButton> {
  FocusNode? _ownedNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;
  bool _isFocusedVisible(BuildContext context) =>
      widget.previewFocused ||
      (_enabled && _focused && EvFocusModality.isKeyboardMode(context));

  FocusNode get _node {
    final node =
        widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_player_bar_btn'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvPlayerBarButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode == null && widget.focusNode != null) {
      _ownedNode?.dispose();
      _ownedNode = null;
    }
  }

  @override
  void dispose() {
    _ownedNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final h = s.playerBarButtonSize;
    final icSize = s.playerBarIconSize;
    final hasLabel = widget.label != null && widget.label!.isNotEmpty;

    final showFocused = _isFocusedVisible(context);
    final Color bg;
    final Color fg;
    final List<BoxShadow>? shadows;
    if (widget.primary) {
      bg = const Color(0xFFF5F5F7);
      fg = const Color(0xFF0B0B0D);
      shadows = showFocused
          ? [
              BoxShadow(
                spreadRadius: s.rem(0.25),
                blurRadius: 0,
                color: const Color.fromRGBO(255, 255, 255, 0.35),
              ),
            ]
          : null;
    } else if (showFocused) {
      bg = const Color(0xFFF5F5F7);
      fg = const Color(0xFF0B0B0D);
      shadows = null;
    } else if (widget.highlighted) {
      bg = const Color.fromRGBO(245, 245, 247, 0.16);
      fg = widget.active ? widget.activeAccent : const Color(0xFFF5F5F7);
      shadows = null;
    } else if (_hovered) {
      bg = const Color.fromRGBO(245, 245, 247, 0.14);
      fg = widget.active ? widget.activeAccent : const Color(0xFFF5F5F7);
      shadows = null;
    } else {
      bg = const Color(0x00000000);
      fg = widget.active ? widget.activeAccent : const Color(0xFFF5F5F7);
      shadows = null;
    }

    final scaleVal = _pressed ? 0.94 : (showFocused ? 1.06 : 1.0);

    final visual = AnimatedScale(
      scale: scaleVal,
      duration: disableAnimations ? Duration.zero : EvDurations.fast,
      curve: _pressed ? EvCurves.soft : EvCurves.spring,
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        constraints: BoxConstraints(minWidth: h, minHeight: h),
        height: h,
        padding: hasLabel
            ? EdgeInsets.fromLTRB(s.rem(0.75), 0, s.rem(1.0), 0)
            : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          boxShadow: shadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            EvIcon(widget.icon, size: icSize, color: fg, forcePaper: false),
            if (hasLabel) ...[
              SizedBox(width: s.rem(0.5)),
              Text(
                widget.label!,
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(
                  s.isBig ? s.fontAux : s.font(0.9375),
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    Widget result = Semantics(
      button: true,
      selected: widget.active,
      enabled: _enabled,
      label: widget.semanticLabel ?? widget.tooltip ?? widget.label,
      child: Focus(
        focusNode: _node,
        canRequestFocus: _enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled ||
              e.logicalKey == LogicalKeyboardKey.space ||
              !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
            onTap: _enabled ? widget.onPressed : null,
            child: visual,
          ),
        ),
      ),
    );

    if (widget.tooltip != null &&
        widget.tooltip!.isNotEmpty &&
        Overlay.maybeOf(context) != null) {
      result = Tooltip(message: widget.tooltip!, child: result);
    }
    return result;
  }
}
