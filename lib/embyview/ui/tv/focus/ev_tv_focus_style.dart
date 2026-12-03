import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

enum EvTvFocusKind { card, button, tab, field }

bool evTvFocusUsable(FocusNode? node) => node != null && node.context != null && node.canRequestFocus;

/// Shared TV focus visual tokens mirroring `--ring`, `.card.fo`, `.btn.fo`, `.tabs b.fo`.
abstract final class EvTvFocusStyle {
  static double scaleFor(EvTvFocusKind kind) => switch (kind) {
    EvTvFocusKind.card => 1.10,
    EvTvFocusKind.button || EvTvFocusKind.tab => 1.06,
    EvTvFocusKind.field => 1.0,
  };

  static Curve curveFor(EvTvFocusKind kind) =>
      kind == EvTvFocusKind.button || kind == EvTvFocusKind.tab ? EvCurves.spring : EvCurves.out;

  static Color invertedBg(EvTheme theme) => theme.indBg;
  static Color invertedFg(EvTheme theme) => theme.indFg;

  /// Back-to-front focus ring shadows (Cinema: 4 du white + compact <=12 du shadow;
  /// Paper: 3 du ink + (8, 8) du terracotta `#D97757` offset block).
  static List<BoxShadow> ringShadows(EvTheme theme, EvTvScale scale) => theme.isPaper
      ? [
          BoxShadow(color: theme.brand, offset: Offset(scale.dp(8), scale.dp(8)), spreadRadius: scale.dp(3)),
          BoxShadow(color: theme.indBg, spreadRadius: scale.dp(3)),
        ]
      : [
          BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.55), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12), spreadRadius: scale.dp(2)),
          BoxShadow(color: const Color(0xFFFFFFFF), spreadRadius: scale.dp(4)),
        ];
}

/// Focus wrapper with unified remote/gamepad actions and focus scale animation.
class EvTvFocusable extends StatefulWidget {
  const EvTvFocusable({
    super.key, required this.builder, this.kind = EvTvFocusKind.card,
    this.focusNode, this.autofocus = false, this.canRequestFocus = true,
    this.enableScale = true, this.onFocusChange, this.onSelect, this.onPlay,
    this.onBack, this.onKeyEvent, this.onActivity, this.semanticLabel,
  });

  final Widget Function(BuildContext context, bool focused) builder;
  final EvTvFocusKind kind;
  final FocusNode? focusNode;
  final bool autofocus, canRequestFocus, enableScale;
  final ValueChanged<bool>? onFocusChange;
  final VoidCallback? onSelect, onPlay, onActivity;
  final bool Function()? onBack;
  final FocusOnKeyEventCallback? onKeyEvent;
  final String? semanticLabel;

  @override
  State<EvTvFocusable> createState() => _EvTvFocusableState();
}

class _EvTvFocusableState extends State<EvTvFocusable> {
  late final FocusNode _node = widget.focusNode ?? FocusNode(debugLabel: 'ev_tv_focus');
  late bool _focused = _node.hasFocus;

  @override
  void dispose() { if (widget.focusNode == null) _node.dispose(); super.dispose(); }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) widget.onActivity?.call();
    final custom = widget.onKeyEvent?.call(node, event);
    if (custom != null && custom != KeyEventResult.ignored) return custom;
    final a = EvTvGamepadMapper.resolveEvent(event);
    if (a == EvTvAction.select && widget.onSelect != null) { widget.onSelect!(); return KeyEventResult.handled; }
    if (a == EvTvAction.playPause && widget.onPlay != null) { widget.onPlay!(); return KeyEventResult.handled; }
    if (a == EvTvAction.back && widget.onBack?.call() == true) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.builder(context, _focused);
    if (widget.kind == EvTvFocusKind.card) {
      child = RepaintBoundary(child: child);
    }
    if (widget.enableScale) {
      child = AnimatedScale(
        scale: _focused ? EvTvFocusStyle.scaleFor(widget.kind) : 1.0,
        duration: EvDurations.fast, curve: EvTvFocusStyle.curveFor(widget.kind), child: child,
      );
    }
    return Semantics(
      button: widget.onSelect != null, focused: _focused, label: widget.semanticLabel,
      child: Focus(
        focusNode: _node, autofocus: widget.autofocus, canRequestFocus: widget.canRequestFocus,
        onFocusChange: (v) { if (_focused != v) setState(() => _focused = v); widget.onFocusChange?.call(v); },
        onKeyEvent: _handleKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect == null ? null : () {
            widget.onActivity?.call();
            if (_node.canRequestFocus) _node.requestFocus();
            widget.onSelect!();
          },
          child: child,
        ),
      ),
    );
  }
}
