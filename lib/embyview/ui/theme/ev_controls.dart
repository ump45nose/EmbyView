import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

const Color evTransparent = Color(0x00000000);
const Color evDangerColor = Color(0xFFE5484D);

/// Shared desktop interactive wrapper handling semantics, keyboard/gamepad
/// focus, hover cursor, and activation keys (`Enter` / `Space`).
class EvInteractive extends StatefulWidget {
  const EvInteractive({
    super.key,
    this.onTap,
    this.enabled = true,
    this.selected,
    this.toggled,
    this.label,
    this.tooltip,
    this.focusNode,
    this.canRequestFocus = true,
    required this.builder,
  });

  final VoidCallback? onTap;
  final bool enabled;
  final bool? selected;
  final bool? toggled;
  final String? label;
  final String? tooltip;
  final FocusNode? focusNode;
  final bool canRequestFocus;
  final Widget Function(BuildContext context, bool hovered, bool focused)
  builder;

  @override
  State<EvInteractive> createState() => _EvInteractiveState();
}

class _EvInteractiveState extends State<EvInteractive> {
  bool _hovered = false;
  bool _focused = false;

  bool get _active => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    Widget child = Semantics(
      button: widget.toggled == null ? _active : null,
      selected: widget.selected,
      toggled: widget.toggled,
      enabled: _active,
      label: widget.label ?? widget.tooltip,
      child: Focus(
        focusNode: widget.focusNode,
        canRequestFocus: _active && widget.canRequestFocus,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_active || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _active ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _active ? widget.onTap : null,
            child: widget.builder(
              context,
              _active && _hovered,
              _active && _focused,
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip != null &&
        widget.tooltip!.isNotEmpty &&
        Overlay.maybeOf(context) != null) {
      child = Tooltip(message: widget.tooltip!, child: child);
    }
    return child;
  }
}

class EvSegmentOption<T> {
  const EvSegmentOption({
    required this.value,
    required this.label,
    this.key,
    this.enabled = true,
  });

  final T value;
  final String label;
  final Key? key;
  final bool enabled;
}

/// Segmented selector mirroring `.seg` in `proto.css`.
class EvSegmentedControl<T> extends StatelessWidget {
  const EvSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<EvSegmentOption<T>> options;
  final T? value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final activeBg = t.isPaper ? const Color(0xFFFFFFFF) : t.glassSolid;
    return Container(
      padding: EdgeInsets.all(s.rem(0.1875)),
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: BorderRadius.circular(s.rem(0.625)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in options)
            EvInteractive(
              key: o.key,
              selected: o.value == value,
              label: o.label,
              enabled: o.enabled && onChanged != null,
              onTap: o.enabled && onChanged != null
                  ? () => onChanged!(o.value)
                  : null,
              builder: (_, hovered, focused) {
                final sel = o.value == value;
                return Opacity(
                  opacity: o.enabled && onChanged != null ? 1.0 : 0.4,
                  child: AnimatedContainer(
                    duration: EvDurations.fast,
                    curve: EvCurves.soft,
                    height: s.rem(1.875),
                    padding: EdgeInsets.symmetric(horizontal: s.rem(0.8125)),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sel ? activeBg : evTransparent,
                      borderRadius: BorderRadius.circular(s.rem(0.4375)),
                      border: focused
                          ? Border.all(color: t.focusColor, width: 1.5)
                          : null,
                      boxShadow: sel
                          ? [
                              BoxShadow(
                                offset: const Offset(0, 1),
                                blurRadius: t.isPaper ? 2 : 3,
                                color: t.isPaper
                                    ? const Color.fromRGBO(20, 20, 19, 0.12)
                                    : const Color.fromRGBO(0, 0, 0, 0.15),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      o.label,
                      maxLines: 1,
                      softWrap: false,
                      style: t.bodyStyle(
                        s.font(0.875),
                        fontWeight: sel ? FontWeight.w500 : FontWeight.w400,
                        color: (sel || hovered) ? t.ink : t.ink2,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Unified themed single-line input & search field supporting left-aligned
/// stacked placeholder, clickable whole container, leading icon, clear button,
/// and dual-theme focus highlight ring.
class EvTextField extends StatefulWidget {
  const EvTextField({
    super.key,
    this.inputKey,
    required this.controller,
    this.focusNode,
    this.placeholder,
    this.leadingIcon,
    this.leadingIconSize,
    this.clearable = false,
    this.onCleared,
    this.obscureText = false,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.height,
    this.horizontalPadding,
    this.borderRadius,
    this.backgroundColor,
    this.focusedBackgroundColor,
    this.borderColor,
    this.accentColor,
    this.textColor,
    this.placeholderColor,
    this.iconColor,
    this.fontSize,
    this.placeholderFontSize,
    this.onChanged,
    this.onSubmitted,
  });

  final Key? inputKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final EvIconData? leadingIcon;
  final double? leadingIconSize;
  final bool clearable;
  final VoidCallback? onCleared;
  final bool obscureText;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final double? height;
  final double? horizontalPadding;
  final BorderRadius? borderRadius;
  final Color? backgroundColor;
  final Color? focusedBackgroundColor;
  final Color? borderColor;
  final Color? accentColor;
  final Color? textColor;
  final Color? placeholderColor;
  final Color? iconColor;
  final double? fontSize;
  final double? placeholderFontSize;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<EvTextField> createState() => _EvTextFieldState();
}

class _EvTextFieldState extends State<EvTextField> {
  FocusNode? _ownedNode;

  FocusNode get _node =>
      widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_text_field'));

  @override
  void didUpdateWidget(EvTextField oldWidget) {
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

  void _clear() {
    widget.controller.clear();
    widget.onChanged?.call('');
    widget.onCleared?.call();
    _node.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final h = widget.height ?? s.rem(2.875);
    final hPad = widget.horizontalPadding ?? s.rem(0.875);
    final radius = widget.borderRadius ?? BorderRadius.circular(s.rem(0.75));
    final fSize = widget.fontSize ?? s.font(0.9375);
    final phSize = widget.placeholderFontSize ?? s.font(0.875);
    final ink = widget.textColor ?? t.ink;
    final sub = widget.placeholderColor ?? t.ink3;
    final icColor = widget.iconColor ?? sub;
    final focusAccent =
        widget.accentColor ?? (t.isPaper ? t.brand : t.focusColor);

    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _node.requestFocus,
        child: ListenableBuilder(
          listenable: Listenable.merge([_node, widget.controller]),
          builder: (_, _) {
            final focused = _node.hasFocus;
            final isEmpty = widget.controller.text.isEmpty;
            final bg = focused
                ? (widget.focusedBackgroundColor ??
                      widget.backgroundColor ??
                      t.fill2)
                : (widget.backgroundColor ??
                      (t.isPaper ? const Color(0xFFFAF9F5) : t.fill2));
            final bColor = focused
                ? focusAccent
                : (widget.borderColor ?? t.line);
            return AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: h,
              padding: EdgeInsets.symmetric(horizontal: hPad),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: Border.all(
                  color: bColor,
                  width: focused ? 1.5 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  if (widget.leadingIcon != null) ...[
                    EvIcon(
                      widget.leadingIcon!,
                      size: widget.leadingIconSize ?? s.rem(0.9375),
                      color: icColor,
                    ),
                    SizedBox(width: s.rem(0.5)),
                  ],
                  Expanded(
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        if (widget.placeholder != null &&
                            widget.placeholder!.isNotEmpty &&
                            isEmpty)
                          IgnorePointer(
                            child: Text(
                              widget.placeholder!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyStyle(phSize, color: sub),
                            ),
                          ),
                        EditableText(
                          key: widget.inputKey,
                          controller: widget.controller,
                          focusNode: _node,
                          obscureText: widget.obscureText,
                          keyboardType: widget.keyboardType,
                          textInputAction: widget.textInputAction,
                          maxLines: 1,
                          inputFormatters: [
                            if (widget.maxLength != null)
                              LengthLimitingTextInputFormatter(
                                widget.maxLength,
                              ),
                          ],
                          onChanged: widget.onChanged,
                          onSubmitted: widget.onSubmitted,
                          style: t.bodyStyle(fSize, color: ink),
                          cursorColor:
                              widget.accentColor ??
                              (t.isPaper ? const Color(0xFFB5532F) : ink),
                          backgroundCursorColor: t.ink4,
                          selectionColor:
                              (widget.accentColor ??
                                      (t.isPaper ? t.brand : t.ink))
                                  .withValues(alpha: 0.26),
                        ),
                      ],
                    ),
                  ),
                  if (widget.clearable && !isEmpty) ...[
                    SizedBox(width: s.rem(0.375)),
                    EvInteractive(
                      label: '清空输入',
                      canRequestFocus: false,
                      onTap: _clear,
                      builder: (_, hovered, _) => Container(
                        width: s.rem(1.375),
                        height: s.rem(1.375),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hovered ? t.fill2 : evTransparent,
                        ),
                        child: EvIcon(
                          EvIcons.x,
                          size: s.rem(0.8125),
                          color: hovered ? ink : icColor,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Modal / popover backdrop barrier that catches taps to dismiss AND blocks
/// pointer hover pass-through to underlying shelves/cards.
class EvModalScrim extends StatelessWidget {
  const EvModalScrim({
    super.key,
    this.color = evTransparent,
    required this.onDismiss,
  });

  final Color color;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      opaque: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onDismiss,
        child: ColoredBox(color: color),
      ),
    );
  }
}

/// Compact inline destructive confirmation pill matching account removal and
/// vocabulary card deletion (`确认删除？ [删除] [取消]`).
class EvInlineConfirm extends StatelessWidget {
  const EvInlineConfirm({
    super.key,
    this.prompt = '确认删除？',
    this.confirmLabel = '删除',
    this.cancelLabel = '取消',
    this.confirmKey,
    this.cancelKey,
    required this.onConfirm,
    required this.onCancel,
  });

  final String prompt;
  final String confirmLabel;
  final String cancelLabel;
  final Key? confirmKey;
  final Key? cancelKey;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final dangerBg = t.isPaper
        ? const Color(0xFFC8463A)
        : const Color(0xFFE5484D);
    final pillBg = t.isPaper
        ? const Color(0xFFFBECE8)
        : const Color.fromRGBO(229, 72, 77, 0.14);
    final pillBorder = t.isPaper
        ? const Color(0xFFEFC9BF)
        : const Color.fromRGBO(229, 72, 77, 0.35);
    final promptFg = t.isPaper
        ? const Color(0xFFC8463A)
        : const Color(0xFFFF7B7B);

    return Container(
      padding: EdgeInsets.fromLTRB(
        s.rem(0.5625),
        s.rem(0.1875),
        s.rem(0.25),
        s.rem(0.1875),
      ),
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: BorderRadius.circular(
          t.isPaper ? s.rem(0.5) : 999.0,
        ),
        border: Border.all(color: pillBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            prompt,
            style: t.bodyStyle(
              s.font(0.8125),
              fontWeight: FontWeight.w600,
              color: promptFg,
            ),
          ),
          SizedBox(width: s.rem(0.375)),
          EvInteractive(
            key: confirmKey,
            label: confirmLabel,
            onTap: onConfirm,
            builder: (_, hovered, focused) => Container(
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.55),
                vertical: s.rem(0.1875),
              ),
              decoration: BoxDecoration(
                color: hovered
                    ? dangerBg.withValues(alpha: 0.88)
                    : dangerBg,
                borderRadius: BorderRadius.circular(
                  t.isPaper ? s.rem(0.375) : 999.0,
                ),
                border: focused
                    ? Border.all(color: t.focusColor, width: 1.5)
                    : null,
              ),
              child: Text(
                confirmLabel,
                style: t.bodyStyle(
                  s.font(0.8125),
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFFFFFFF),
                ),
              ),
            ),
          ),
          SizedBox(width: s.rem(0.2)),
          EvInteractive(
            key: cancelKey,
            label: cancelLabel,
            onTap: onCancel,
            builder: (_, hovered, focused) => Container(
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.45),
                vertical: s.rem(0.1875),
              ),
              decoration: BoxDecoration(
                color: hovered ? t.fill2 : evTransparent,
                borderRadius: BorderRadius.circular(
                  t.isPaper ? s.rem(0.375) : 999.0,
                ),
                border: focused
                    ? Border.all(color: t.focusColor, width: 1.5)
                    : null,
              ),
              child: Text(
                cancelLabel,
                style: t.bodyStyle(
                  s.font(0.8125),
                  fontWeight: FontWeight.w500,
                  color: t.ink2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
