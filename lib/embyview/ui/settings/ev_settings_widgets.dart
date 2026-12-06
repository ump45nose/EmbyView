import 'dart:math' as math;

import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

export 'package:moonfin/embyview/ui/theme/ev_controls.dart';

String evTechFilterLabel(TechFilter tech) => switch (tech) {
  TechFilter.uhd4k => '4K',
  TechFilter.dolbyVision => '杜比视界',
  TechFilter.hdr => 'HDR',
  TechFilter.surround51 => '5.1',
};

String evZoneRuleDescription(ZonePreference z, {ZoneFacets? facets}) =>
    switch (z.rule) {
      LibraryZoneRule(:final libraryId) =>
        '片库「${facets?.libraries.where((o) => o.value == libraryId).firstOrNull?.label ?? (z.name.isNotEmpty ? z.name : libraryId)}」',
      GenreZoneRule(:final genreId) =>
        '类型「${facets?.genres.where((o) => o.value == genreId).firstOrNull?.label ?? genreId}」',
      TechnologyZoneRule(:final technology) =>
        '画质 / 音轨「${facets?.technologies.where((o) => o.value == technology).firstOrNull?.label ?? evTechFilterLabel(technology)}」',
    };

String evFormatMicros(int micros, {bool trimZeroCents = false}) {
  final d = micros / 1000000.0;
  return trimZeroCents && micros % 1000000 == 0
      ? '\$${d.toInt()}'
      : '\$${d.toStringAsFixed(2)}';
}

Widget evPaneTitle(EvTheme t, EvScale s, String text) => Padding(
  padding: EdgeInsets.only(top: s.rem(0.5), bottom: s.rem(1.75)),
  child: Text(text, style: t.displayStyle(s.font(2.25))),
);

Widget evValueText(EvTheme t, EvScale s, String text) =>
    Text(text, style: t.bodyStyle(s.font(0.9375), color: t.ink3));

/// Settings group container mirroring `.group` + `.gbox` in `proto.css`.
class EvSettingsGroup extends StatelessWidget {
  const EvSettingsGroup({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context),
        s = EvScale.of(context),
        r = BorderRadius.circular(s.rem(1.0));
    return Padding(
      padding: EdgeInsets.only(bottom: s.rem(1.75)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title!.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                left: s.rem(0.25),
                bottom: s.rem(0.625),
              ),
              child: Text(
                title!,
                style: t.bodyStyle(
                  s.font(0.875),
                  fontWeight: FontWeight.w600,
                  color: t.ink3,
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: t.isPaper ? const Color(0xFFFFFFFF) : t.fill,
              borderRadius: r,
              border: Border.all(color: t.line, width: 1),
            ),
            child: ClipRRect(
              borderRadius: r,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      SizedBox(height: 1, child: ColoredBox(color: t.line)),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Single settings row mirroring `.grow` in `proto.css`.
class EvSettingsRow extends StatelessWidget {
  const EvSettingsRow({
    super.key,
    this.leading,
    required this.title,
    this.titleWidget,
    this.subtitle,
    this.subtitleColor,
    this.bottom,
    this.trailing,
  });
  final Widget? leading, titleWidget, bottom, trailing;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: s.rem(3.75)),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: s.rem(1.125),
          vertical: s.rem(0.8125),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, SizedBox(width: s.rem(1.0))],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleWidget ??
                      Text(
                        title,
                        style: t.bodyStyle(
                          s.font(1.0),
                          fontWeight: FontWeight.w500,
                          color: t.ink,
                        ),
                      ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    SizedBox(height: s.rem(0.25)),
                    Text(
                      subtitle!,
                      style: t.bodyStyle(
                        s.font(0.875),
                        color: subtitleColor ?? t.ink3,
                        height: 1.45,
                      ),
                    ),
                  ],
                  ?bottom,
                ],
              ),
            ),
            if (trailing != null) ...[SizedBox(width: s.rem(1.0)), trailing!],
          ],
        ),
      ),
    );
  }
}

/// Toggle switch mirroring `.toggle` in `proto.css` with hover glow,
/// elastic press scale, and thumb stretch feedback.
class EvToggle extends StatefulWidget {
  const EvToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<EvToggle> createState() => _EvToggleState();
}

class _EvToggleState extends State<EvToggle> {
  bool _pressed = false;

  @override
  void didUpdateWidget(EvToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged == null && _pressed) {
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final enabled = widget.onChanged != null;
    final onColor = t.isPaper
        ? const Color(0xFFB5532F)
        : const Color(0xFF34C759);
    final thumbSize = s.rem(1.3125);
    final thumbWidth = _pressed && enabled ? thumbSize * 1.24 : thumbSize;

    return EvInteractive(
      toggled: widget.value,
      label: widget.semanticLabel,
      enabled: enabled,
      pressScale: 1.0,
      onPressedChanged: (pressed) {
        if (_pressed != pressed) setState(() => _pressed = pressed);
      },
      onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
      builder: (_, hovered, focused) {
        final activeHover = enabled && (hovered || focused);
        final offColor = activeHover
            ? (t.isPaper
                  ? const Color(0xFFDAD7CC)
                  : const Color.fromRGBO(245, 245, 247, 0.30))
            : t.fill3;
        final trackColor = widget.value
            ? (activeHover
                  ? (t.isPaper
                        ? const Color(0xFFC45C36)
                        : const Color(0xFF3FD265))
                  : onColor)
            : offColor;
        final List<BoxShadow>? trackGlow = activeHover
            ? [
                BoxShadow(
                  color: widget.value
                      ? onColor.withValues(alpha: t.isPaper ? 0.28 : 0.34)
                      : (t.isPaper
                            ? const Color.fromRGBO(20, 20, 19, 0.08)
                            : const Color.fromRGBO(255, 255, 255, 0.12)),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null;

        return Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: AnimatedScale(
            scale: !enabled
                ? 1.0
                : _pressed
                ? 0.94
                : activeHover
                ? 1.03
                : 1.0,
            duration: disableAnimations
                ? Duration.zero
                : (_pressed
                      ? const Duration(milliseconds: 100)
                      : const Duration(milliseconds: 220)),
            curve: _pressed ? EvCurves.soft : EvCurves.spring,
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 250),
              curve: EvCurves.soft,
              width: s.rem(2.875),
              height: s.rem(1.6875),
              padding: EdgeInsets.all(s.rem(0.1875)),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(999),
                border: focused
                    ? Border.all(color: t.focusColor, width: 1.5)
                    : null,
                boxShadow: trackGlow,
              ),
              child: AnimatedAlign(
                duration: disableAnimations
                    ? Duration.zero
                    : EvDurations.normal,
                curve: EvCurves.spring,
                alignment: widget.value
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  curve: _pressed ? EvCurves.soft : EvCurves.spring,
                  width: thumbWidth,
                  height: thumbSize,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: const [
                      BoxShadow(
                        offset: Offset(0, 1),
                        blurRadius: 3,
                        color: Color.fromRGBO(0, 0, 0, 0.3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

enum EvStatusTone { ok, warn, error }

class EvStatusIndicator extends StatelessWidget {
  const EvStatusIndicator({
    super.key,
    required this.label,
    this.tone = EvStatusTone.ok,
  });
  final String label;
  final EvStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final (dot, txt) = switch (tone) {
      EvStatusTone.ok => (
        t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF34C759),
        t.ink,
      ),
      EvStatusTone.warn => (
        const Color(0xFFFFB547),
        t.isPaper ? const Color(0xFFB56B12) : const Color(0xFFE3A03C),
      ),
      EvStatusTone.error => (evDangerColor, evDangerColor),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: s.rem(0.5),
          height: s.rem(0.5),
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        SizedBox(width: s.rem(0.375)),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: t.bodyStyle(
            s.font(0.875),
            fontWeight: FontWeight.w500,
            color: txt,
          ),
        ),
      ],
    );
  }
}

class EvMeterBar extends StatelessWidget {
  const EvMeterBar({super.key, required this.progress, this.exceeded = false});
  final double progress;
  final bool exceeded;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Container(
      height: s.rem(0.375),
      margin: EdgeInsets.only(top: s.rem(0.625)),
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: BorderRadius.circular(3),
      ),
      clipBehavior: Clip.antiAlias,
      child: Align(
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(
            end: progress.isNaN ? 0.0 : progress.clamp(0.0, 1.0),
          ),
          duration: EvDurations.stage,
          curve: EvCurves.out,
          builder: (_, v, _) => FractionallySizedBox(
            widthFactor: v,
            heightFactor: 1.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: exceeded
                    ? evDangerColor
                    : (t.isPaper ? const Color(0xFFD97757) : null),
                gradient: (!exceeded && !t.isPaper)
                    ? const LinearGradient(
                        colors: [Color(0xFF7BE0A5), Color(0xFF5FB8FF)],
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EvSettingsChip extends StatelessWidget {
  const EvSettingsChip({
    super.key,
    required this.label,
    this.count,
    this.selected = false,
    this.onTap,
  });
  final String label;
  final int? count;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return EvInteractive(
      selected: selected,
      label: label,
      enabled: onTap != null,
      onTap: onTap,
      builder: (_, hovered, focused) {
        final hi = hovered || focused;
        final bg = selected
            ? t.indBg
            : hi
            ? t.fill2
            : (t.isPaper ? const Color(0xFFFFFFFF) : t.fill);
        final fg = selected ? t.indFg : (hi ? t.ink : t.ink2);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.soft,
          height: s.rem(2.0),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: focused
                ? Border.all(color: t.focusColor, width: 1.5)
                : (selected ? null : Border.all(color: t.line, width: 1)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                style: t.bodyStyle(
                  s.font(0.875),
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
              if (count != null) ...[
                SizedBox(width: s.rem(0.375)),
                Text(
                  '$count',
                  style: t
                      .bodyStyle(
                        s.font(0.8125),
                        fontWeight: FontWeight.w500,
                        color: fg.withValues(alpha: fg.a * 0.55),
                      )
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class EvPulseDot extends StatelessWidget {
  const EvPulseDot({super.key});
  @override
  Widget build(BuildContext context) {
    final d = EvScale.of(context).rem(0.5);
    final c = EvTheme.of(context).isPaper
        ? const Color(0xFFD97757)
        : const Color(0xFFB28CFF);
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: d)],
      ),
    );
  }
}

class EvChevronIcon extends StatelessWidget {
  const EvChevronIcon({
    super.key,
    required this.up,
    required this.size,
    required this.color,
  });
  final bool up;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: up ? math.pi : 0,
    child: EvIcon(EvIcons.down, size: size, color: color),
  );
}

/// Settings text input delegating to [EvTextField].
class EvSettingsTextField extends StatelessWidget {
  const EvSettingsTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.placeholder,
    this.obscureText = false,
    this.maxLength,
    this.accentColor,
    this.keyboardType,
    this.height,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final bool obscureText;
  final int? maxLength;
  final Color? accentColor;
  final TextInputType? keyboardType;
  final double? height;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    return EvTextField(
      controller: controller,
      focusNode: focusNode,
      placeholder: placeholder,
      obscureText: obscureText,
      maxLength: maxLength,
      accentColor: accentColor,
      keyboardType: keyboardType,
      height: height ?? s.rem(2.625),
      horizontalPadding: s.rem(0.875),
      borderRadius: BorderRadius.circular(s.rem(0.625)),
      fontSize: s.font(0.9375),
      placeholderFontSize: s.font(0.9375),
      onSubmitted: onSubmitted,
    );
  }
}
