import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Shared pill chip (`.chip`) for filters, search suggestions, and subtitle languages:
/// - Normal: subtle fill + hairline border
/// - Selected (`on`): solid inverted fill (`indBg` / `indFg`)
/// - Optional muted [count] in tabular figures
/// - Focused: unified solid focus capsule (`#F5F5F7` / `#0B0B0D` in Cinema or on-image,
///   `#141413` / `#FAF9F5` in Paper off-image) with outer focus halo.
class EvChip extends StatefulWidget {
  const EvChip({
    super.key,
    required this.label,
    this.count,
    this.selected = false,
    this.onPressed,
    this.focusNode,
    this.onImage,
    this.previewFocused = false,
  });

  final String label;
  final Object? count;
  final bool selected;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool? onImage;
  final bool previewFocused;

  @override
  State<EvChip> createState() => _EvChipState();
}

class _EvChipState extends State<EvChip> {
  FocusNode? _ownedNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;
  bool _isFocusedVisible(BuildContext context) =>
      widget.previewFocused ||
      (_enabled && _focused && EvFocusModality.isKeyboardMode(context));

  FocusNode get _node {
    final node = widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_chip'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvChip oldWidget) {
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
          spreadRadius: s.rem(0.2),
          blurRadius: 0,
        ),
      ];
    } else if (widget.selected) {
      bg = t.indBg;
      fg = t.indFg;
      border = null;
    } else if (t.isPaper && onImage) {
      bg = _hovered
          ? const Color.fromRGBO(255, 255, 255, 0.22)
          : const Color.fromRGBO(255, 255, 255, 0.12);
      fg = const Color(0xFFF5F5F7);
      border = const Color.fromRGBO(255, 255, 255, 0.20);
    } else if (t.isPaper) {
      bg = _hovered ? const Color(0xFFF0EEE6) : const Color(0xFFFFFFFF);
      fg = _hovered ? t.ink : t.ink2;
      border = const Color(0xFFE8E6DC);
    } else {
      bg = _hovered ? t.fill2 : t.fill;
      fg = _hovered ? t.ink : t.ink2;
      border = t.line;
    }

    final scaleVal = _pressed ? 0.95 : (showFocused ? 1.04 : 1.0);
    final countText = widget.count?.toString();

    final visual = AnimatedScale(
      scale: scaleVal,
      duration: disableAnimations ? Duration.zero : EvDurations.fast,
      curve: _pressed ? EvCurves.soft : EvCurves.spring,
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        height: s.tapHeight(2.375),
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.0625)),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: border != null ? Border.all(color: border, width: 1.0) : null,
          boxShadow: shadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              maxLines: 1,
              softWrap: false,
              style: t.bodyStyle(
                s.fontBody,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
            if (countText != null && countText.isNotEmpty) ...[
              SizedBox(width: s.rem(0.5)),
              Text(
                countText,
                maxLines: 1,
                softWrap: false,
                style: t
                    .bodyStyle(
                      s.fontAux,
                      fontWeight: FontWeight.w500,
                      color: fg.withValues(alpha: fg.a * 0.55),
                    )
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ],
        ),
      ),
    );

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: _enabled,
      label: countText != null ? '${widget.label} $countText' : widget.label,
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
  }
}
