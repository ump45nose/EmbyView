import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Unified icon action button (`.btn.ib`):
/// - Cinema theme: circular (`border-radius: 999`)
/// - Paper theme: rounded square (`border-radius: 0.625rem`)
/// - Size: `3.25rem` desk / `2.5rem` big; icon `1.625rem` desk / `1.25rem` big
/// - Focus: solid white `#F5F5F7` bg with dark `#0B0B0D` icon (or inverted
///   `#141413` bg with `#FAF9F5` icon in Paper theme off-image).
class EvIconButton extends StatefulWidget {
  const EvIconButton({
    super.key,
    this.icon,
    this.iconBuilder,
    this.overlay,
    this.tooltip,
    this.semanticLabel,
    this.onPressed,
    this.focusNode,
    this.onImage,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.iconSize,
    this.size,
    this.toggled,
    this.previewFocused = false,
  }) : assert(
         icon != null || iconBuilder != null,
         'Either icon or iconBuilder must be provided.',
       );

  /// Convenience constructor for the "从头播放" restart action.
  factory EvIconButton.restart({
    Key? key,
    String tooltip = '从头播放',
    VoidCallback? onPressed,
    FocusNode? focusNode,
    bool? onImage,
    bool previewFocused = false,
  }) => EvIconButton(
    key: key,
    tooltip: tooltip,
    onPressed: onPressed,
    focusNode: focusNode,
    onImage: onImage,
    previewFocused: previewFocused,
    iconBuilder: (context, color, size) => EvRestartGlyph(size: size, color: color),
  );

  final EvIconData? icon;
  final Widget Function(BuildContext context, Color color, double size)? iconBuilder;
  final Widget? overlay;
  final String? tooltip;
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool? onImage;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;
  final double? iconSize;
  final double? size;
  final bool? toggled;
  final bool previewFocused;

  @override
  State<EvIconButton> createState() => _EvIconButtonState();
}

class _EvIconButtonState extends State<EvIconButton> {
  FocusNode? _ownedNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;
  bool _isFocusedVisible(BuildContext context) =>
      widget.previewFocused ||
      (_enabled && _focused && EvFocusModality.isKeyboardMode(context));

  FocusNode get _node {
    final node = widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_icon_button'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvIconButton oldWidget) {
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
    final onImage = widget.onImage ?? t.onImage;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final dim = widget.size ?? s.iconButtonSize;
    final icSize = widget.iconSize ?? s.iconButtonIconSize;
    final radius = BorderRadius.circular(t.isPaper ? s.rem(0.625) : 999.0);
    final focus = evComponentFocusColors(t, onImage: onImage);

    final showFocused = _isFocusedVisible(context);
    final Color bg;
    final Color fg;
    Color? border;
    List<BoxShadow>? shadows;

    if (showFocused) {
      bg = focus.bg;
      fg = focus.fg;
      border = null;
      shadows = [
        BoxShadow(
          color: focus.halo,
          spreadRadius: s.rem(0.25),
          blurRadius: 0,
        ),
      ];
    } else if (widget.backgroundColor != null) {
      bg = widget.backgroundColor!;
      fg = widget.foregroundColor ?? const Color(0xFFFFFFFF);
      border = widget.borderColor;
    } else if (t.isPaper && onImage) {
      bg = Color.fromRGBO(255, 255, 255, _hovered ? 0.24 : 0.14);
      fg = widget.foregroundColor ?? const Color(0xFFFFFFFF);
      border = widget.borderColor ?? const Color.fromRGBO(255, 255, 255, 0.28);
    } else if (t.isPaper) {
      bg = _hovered ? const Color(0xFFF0EEE6) : const Color(0xFFFFFFFF);
      fg = widget.foregroundColor ?? t.ink;
      border = widget.borderColor ?? const Color(0xFFD1CFC5);
    } else {
      bg = _hovered ? t.fill3 : t.glass;
      fg = widget.foregroundColor ?? t.ink;
      border = widget.borderColor ?? t.glassBorder;
      shadows = t.glassShadow;
    }

    final scaleVal = _pressed
        ? 0.96
        : (showFocused ? 1.06 : 1.0);

    final glyph = widget.iconBuilder != null
        ? widget.iconBuilder!(context, fg, icSize)
        : EvIcon(widget.icon!, size: icSize, color: fg);

    final visual = AnimatedScale(
      scale: scaleVal,
      duration: disableAnimations ? Duration.zero : EvDurations.fast,
      curve: _pressed ? EvCurves.soft : EvCurves.spring,
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        width: dim,
        height: dim,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: border != null ? Border.all(color: border, width: 1.0) : null,
          boxShadow: shadows,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.overlay != null) Positioned.fill(child: widget.overlay!),
            glyph,
          ],
        ),
      ),
    );

    Widget result = Semantics(
      button: widget.toggled == null,
      toggled: widget.toggled,
      enabled: _enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      child: Focus(
        focusNode: _node,
        canRequestFocus: _enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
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
