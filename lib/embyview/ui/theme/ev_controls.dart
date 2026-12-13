import 'dart:ui' as ui;

import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

const Color evTransparent = Color(0x00000000);
const Color evDangerColor = Color(0xFFE5484D);

/// Shared desktop interactive wrapper handling semantics, keyboard/gamepad
/// focus, hover cursor, tactile press scale, and activation keys (`Enter` / `Space`).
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
    this.pressScale = 0.97,
    this.onPressedChanged,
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
  final double pressScale;
  final ValueChanged<bool>? onPressedChanged;
  final Widget Function(BuildContext context, bool hovered, bool focused)
  builder;

  @override
  State<EvInteractive> createState() => _EvInteractiveState();
}

class _EvInteractiveState extends State<EvInteractive> {
  FocusNode? _ownedFocusNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _active => widget.enabled && widget.onTap != null;
  FocusNode get _focusNode {
    final node = widget.focusNode ?? (_ownedFocusNode ??= FocusNode(debugLabel: 'ev_interactive'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvInteractive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode == null && widget.focusNode != null) {
      _ownedFocusNode?.dispose();
      _ownedFocusNode = null;
    }
    if (!_active && _pressed) {
      _setPressed(false);
    }
  }

  @override
  void dispose() {
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _setPressed(bool next) {
    if (_pressed == next) return;
    setState(() => _pressed = next);
    widget.onPressedChanged?.call(next);
  }

  void _handleTap() {
    if (!_active) return;
    // Clear any stale keyboard focus ring on another interactive control
    // without stealing focus from page-level keyboard handlers (e.g. player).
    evDismissStaleInteractiveFocus();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showFocus = EvFocusModality.isKeyboardMode(context);
    final built = widget.builder(
      context,
      _active && _hovered,
      _active && _focused && showFocus,
    );
    final scaled = widget.pressScale != 1.0
        ? AnimatedScale(
            scale: _active && _pressed ? widget.pressScale : 1.0,
            duration: disableAnimations
                ? Duration.zero
                : (_pressed
                      ? const Duration(milliseconds: 90)
                      : const Duration(milliseconds: 220)),
            curve: _pressed ? EvCurves.soft : EvCurves.spring,
            child: built,
          )
        : built;

    Widget child = Semantics(
      button: widget.toggled == null ? _active : null,
      selected: widget.selected,
      toggled: widget.toggled,
      enabled: _active,
      label: widget.label ?? widget.tooltip,
      child: Focus(
        focusNode: _focusNode,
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
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
            _setPressed(false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _active ? (_) => _setPressed(true) : null,
            onTapUp: _active ? (_) => _setPressed(false) : null,
            onTapCancel: _active ? () => _setPressed(false) : null,
            onTap: _active ? _handleTap : null,
            child: scaled,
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

/// Segmented selector mirroring `.seg` in `proto.css`, with a smooth sliding
/// pill indicator and tactile press feedback across Cinema and Paper themes.
class EvSegmentedControl<T> extends StatefulWidget {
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
  State<EvSegmentedControl<T>> createState() => _EvSegmentedControlState<T>();
}

class _EvSegmentedControlState<T> extends State<EvSegmentedControl<T>>
    with SingleTickerProviderStateMixin {
  final GlobalKey _rowKey = GlobalKey();
  final Map<int, GlobalKey> _optionKeys = <int, GlobalKey>{};

  late final AnimationController _slideCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final CurvedAnimation _slideCurve = CurvedAnimation(
    parent: _slideCtrl,
    curve: EvCurves.spring,
  );

  double _fromLeft = 0.0;
  double _fromW = 0.0;
  double _toLeft = 0.0;
  double _toW = 0.0;
  bool _measured = false;
  bool _measureScheduled = false;
  bool _pendingInstant = false;
  int _measureRetries = 0;
  int? _pressedIndex;

  int get _selectedIndex =>
      widget.options.indexWhere((o) => o.value == widget.value);

  GlobalKey _keyForIndex(int index) =>
      _optionKeys.putIfAbsent(index, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _scheduleMeasure(instant: true);
  }

  @override
  void didUpdateWidget(EvSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final optionsChanged =
        oldWidget.options.length != widget.options.length ||
        Iterable.generate(oldWidget.options.length).any(
          (i) =>
              oldWidget.options[i].label != widget.options[i].label ||
              oldWidget.options[i].value != widget.options[i].value,
        );
    if (optionsChanged) {
      _optionKeys.removeWhere((i, _) => i >= widget.options.length);
    }
    if (optionsChanged || oldWidget.value != widget.value || !_measured) {
      _scheduleMeasure(instant: optionsChanged || !_measured);
    }
  }

  @override
  void dispose() {
    _slideCurve.dispose();
    _slideCtrl.dispose();
    super.dispose();
  }

  void _scheduleMeasure({bool instant = false}) {
    if (instant) _pendingInstant = true;
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      final useInstant = _pendingInstant;
      _pendingInstant = false;
      if (mounted) _measure(instant: useInstant);
    });
  }

  double get _curLeft =>
      ui.lerpDouble(_fromLeft, _toLeft, _slideCurve.value) ?? _toLeft;
  double get _curW =>
      (ui.lerpDouble(_fromW, _toW, _slideCurve.value) ?? _toW)
          .clamp(0.0, double.infinity);

  void _measure({bool instant = false}) {
    final idx = _selectedIndex;
    if (idx < 0) {
      _measureRetries = 0;
      if (_measured) setState(() => _measured = false);
      return;
    }
    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _optionKeys[idx]?.currentContext?.findRenderObject() as RenderBox?;
    if (rowBox == null ||
        itemBox == null ||
        !rowBox.hasSize ||
        !itemBox.hasSize ||
        itemBox.size.width <= 0) {
      if (_measureRetries < 6) {
        _measureRetries++;
        _scheduleMeasure(instant: instant || !_measured);
      }
      return;
    }
    _measureRetries = 0;
    final nextL = itemBox.localToGlobal(Offset.zero, ancestor: rowBox).dx;
    final nextW = itemBox.size.width;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (!_measured || instant || disableAnimations || !tickersEnabled) {
      setState(() {
        _fromLeft = _toLeft = nextL;
        _fromW = _toW = nextW;
        _measured = true;
      });
      _slideCtrl.value = 1.0;
      return;
    }
    if ((_toLeft - nextL).abs() < 0.5 && (_toW - nextW).abs() < 0.5) return;
    _fromLeft = _curLeft;
    _fromW = _curW;
    _toLeft = nextL;
    _toW = nextW;
    _slideCtrl.forward(from: 0.0);
  }

  BoxDecoration _pillDecoration(EvTheme t, EvScale s) {
    final radius = BorderRadius.circular(s.rem(0.4375));
    if (t.isPaper) {
      return BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: radius,
        border: Border.all(color: const Color(0xFFE0DED4), width: 0.75),
        boxShadow: const [
          BoxShadow(
            offset: Offset(0, 1),
            blurRadius: 2,
            color: Color.fromRGBO(20, 20, 19, 0.12),
          ),
        ],
      );
    }
    return BoxDecoration(
      color: const Color(0xFF363640),
      borderRadius: radius,
      border: Border.all(
        color: const Color.fromRGBO(255, 255, 255, 0.18),
        width: 1.0,
      ),
      boxShadow: const [
        BoxShadow(
          offset: Offset(0, 2),
          blurRadius: 6,
          color: Color.fromRGBO(0, 0, 0, 0.35),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final itemH = s.tapHeight(1.875);
    final selectedIdx = _selectedIndex;
    final hasMeasuredIndicator = _measured && _curW > 0 && selectedIdx >= 0;
    final pillDec = _pillDecoration(t, s);
    final pillPressed = _pressedIndex != null && _pressedIndex == selectedIdx;

    return Container(
      padding: EdgeInsets.all(s.rem(0.1875)),
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: BorderRadius.circular(s.rem(0.625)),
      ),
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scheduleMeasure(instant: true);
          return false;
        },
        child: SizeChangedLayoutNotifier(
          child: Stack(
            key: _rowKey,
            clipBehavior: Clip.none,
            children: [
              if (hasMeasuredIndicator)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _slideCurve,
                      builder: (_, _) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: _curLeft,
                            top: 0,
                            width: _curW,
                            height: itemH,
                            child: AnimatedScale(
                              scale: pillPressed ? 0.96 : 1.0,
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 140),
                              curve: pillPressed
                                  ? EvCurves.soft
                                  : EvCurves.spring,
                              child: DecoratedBox(
                                key: const Key('ev_segmented_indicator'),
                                decoration: pillDec,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < widget.options.length; i++)
                    Builder(
                      key: _keyForIndex(i),
                      builder: (_) {
                        final o = widget.options[i];
                        final sel = o.value == widget.value;
                        final canInteract =
                            o.enabled && widget.onChanged != null;
                        final isPressed = _pressedIndex == i;
                        return EvInteractive(
                          key: o.key,
                          selected: sel,
                          label: o.label,
                          enabled: canInteract,
                          pressScale: 1.0,
                          onPressedChanged: (pressed) {
                            if (pressed) {
                              if (_pressedIndex != i) {
                                setState(() => _pressedIndex = i);
                              }
                            } else if (_pressedIndex == i) {
                              setState(() => _pressedIndex = null);
                            }
                          },
                          onTap: canInteract
                              ? () => widget.onChanged!(o.value)
                              : null,
                          builder: (_, hovered, focused) {
                            final useFallbackPill =
                                sel && !hasMeasuredIndicator;
                            return Opacity(
                              opacity: canInteract ? 1.0 : 0.4,
                              child: AnimatedScale(
                                scale: isPressed ? 0.96 : 1.0,
                                duration: disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 140),
                                curve: isPressed
                                    ? EvCurves.soft
                                    : EvCurves.spring,
                                child: AnimatedContainer(
                                  duration: disableAnimations
                                      ? Duration.zero
                                      : EvDurations.fast,
                                  curve: EvCurves.soft,
                                  height: itemH,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: s.rem(0.8125),
                                  ),
                                  alignment: Alignment.center,
                                  decoration: useFallbackPill
                                      ? pillDec.copyWith(
                                          border: focused
                                              ? Border.all(
                                                  color: t.focusColor,
                                                  width: 1.5,
                                                )
                                              : pillDec.border,
                                        )
                                      : BoxDecoration(
                                          color: !sel && hovered
                                              ? t.fill
                                              : evTransparent,
                                          borderRadius: BorderRadius.circular(
                                            s.rem(0.4375),
                                          ),
                                          border: focused
                                              ? Border.all(
                                                  color: t.focusColor,
                                                  width: 1.5,
                                                )
                                              : null,
                                        ),
                                  child: Text(
                                    o.label,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: t.bodyStyle(
                                      s.font(0.875),
                                      fontWeight: sel
                                          ? FontWeight.w500
                                          : FontWeight.w400,
                                      color: (sel || hovered || focused)
                                          ? t.ink
                                          : t.ink2,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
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
    final h = widget.height ?? s.tapHeight(2.875);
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
                        Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: (_, event) => evHandleTextFieldDirectionalKey(
                            _node,
                            event,
                            value: widget.controller.value,
                          ),
                          child: EditableText(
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
