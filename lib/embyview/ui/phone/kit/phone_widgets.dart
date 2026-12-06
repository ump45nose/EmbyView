import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import 'phone_metrics.dart';

/// Resolves solid media icons (`play`, `pause`, `next`) to hand-drawn doodle
/// strokes in paper theme (`proto.js` DSPEC), keeping solid geometry in cinema.
EvIconData resolvePhoneIcon(EvIconData icon, {required bool isPaper}) {
  if (!isPaper) return icon;
  return switch (icon.key) {
    'play' => const EvIconData('play', 'B 7,4.6 19.6,12 7,19.4'),
    'pause' => const EvIconData('pause', 'R 6,4.5,4,15 | R 14,4.5,4,15'),
    'next' => const EvIconData('next', 'B 5.4,5.6 14.6,12 5.4,18.4 | p 17.6,5.6 17.6,18.4'),
    _ => icon,
  };
}

/// Monochrome zone icon (anime / movie / tv / doc / box) using cinema's crisp
/// line geometry in both themes and always matching the text color.
class PhoneZoneIcon extends StatelessWidget {
  const PhoneZoneIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color,
    this.active = false,
  });

  final EvIconData icon;
  final double size;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return EvIcon(
      icon,
      size: size,
      color: color ?? theme.ink,
      active: active,
      forcePaper: false,
    );
  }
}

/// Frosted glass container (`.glass`) for floating controls, chips, and tab bar.
class PhoneGlass extends StatelessWidget {
  const PhoneGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding,
    this.width,
    this.height,
    this.color,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final sigma = theme.isPaper ? 18.0 : 28.0;
    final radius = BorderRadius.circular(borderRadius);
    final shadows = theme.isPaper
        ? const [
            BoxShadow(
              offset: Offset(0, 4),
              blurRadius: 16,
              color: Color.fromRGBO(20, 20, 19, 0.08),
            ),
            BoxShadow(
              offset: Offset(0, 1),
              blurRadius: 3,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 8),
              blurRadius: 28,
              color: Color.fromRGBO(0, 0, 0, 0.28),
            ),
          ];

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: color ?? PhoneColors.glass(theme),
              borderRadius: radius,
              border: Border.all(
                color: PhoneColors.glassBorder(theme),
                width: 1,
              ),
            ),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                if (!theme.isPaper)
                  Positioned(
                    top: 0,
                    left: 8,
                    right: 8,
                    height: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0x00FFFFFF),
                            PhoneColors.glassTopEdge(theme),
                            const Color(0x00FFFFFF),
                          ],
                        ),
                      ),
                    ),
                  ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ambient multi-radial glow for cinema empty/error/settings screens (`.amb`).
class PhoneAmbient extends StatelessWidget {
  const PhoneAmbient({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    if (theme.isPaper) return const SizedBox.shrink();
    return const Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(painter: _PhoneAmbientPainter()),
      ),
    );
  }
}

class _PhoneAmbientPainter extends CustomPainter {
  const _PhoneAmbientPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paints = [
      (
        Offset(size.width * 0.10, size.height * 0.06),
        size.width * 0.65,
        const Color.fromRGBO(224, 97, 58, 0.34),
      ),
      (
        Offset(size.width * 0.92, size.height * 0.16),
        size.width * 0.72,
        const Color.fromRGBO(10, 108, 222, 0.30),
      ),
      (
        Offset(size.width * 0.60, size.height * 1.04),
        size.width * 0.62,
        const Color.fromRGBO(48, 209, 88, 0.14),
      ),
    ];
    for (final (center, radius, color) in paints) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, const Color(0x00000000)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Blurred artwork ambient backdrop fading cleanly into `theme.bg`.
class PhoneAmbientImage extends StatelessWidget {
  const PhoneAmbientImage({
    super.key,
    required this.image,
    this.top = 0,
    this.height = 700,
    this.opacity = 0.55,
  });

  final ImageProvider<Object>? image;
  final double top;
  final double height;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    if (image == null || theme.isPaper) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: height + top + 40,
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: -80,
              top: top,
              width: 550,
              height: height,
              child: Opacity(
                opacity: opacity,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                  child: Image(
                    image: image!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.45, 0.92],
                  colors: [
                    theme.bg.withValues(alpha: 0.30),
                    theme.bg.withValues(alpha: 0.55),
                    theme.bg,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular 44×44 (or 40×40) glass / secondary icon button (`.ibtn`).
class PhoneIconButton extends StatelessWidget {
  const PhoneIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.size = PhoneMetrics.iconBtnSize,
    this.iconSize = 22,
    this.glass = true,
    this.semanticLabel,
    this.color,
  });

  final EvIconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool glass;
  final String? semanticLabel;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final iconWidget = Center(
      child: EvIcon(
        resolvePhoneIcon(icon, isPaper: theme.isPaper),
        size: iconSize,
        color: color ?? theme.ink,
        active: false,
      ),
    );
    final Widget body = glass
        ? PhoneGlass(
            width: size,
            height: size,
            borderRadius: size / 2,
            child: iconWidget,
          )
        : Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: PhoneColors.secondary(theme),
              shape: BoxShape.circle,
            ),
            child: iconWidget,
          );
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: body,
      ),
    );
  }
}

enum PhoneButtonStyle { primary, secondary, ghost, plain }

/// Pill action button (`.btn`) with optional bottom progress bar.
class PhoneButton extends StatelessWidget {
  const PhoneButton({
    super.key,
    required this.label,
    this.icon,
    this.iconSize = 20,
    this.style = PhoneButtonStyle.primary,
    this.height = PhoneMetrics.buttonHeight,
    this.expand = false,
    this.progress,
    this.onTap,
    this.textColor,
  });

  final String label;
  final EvIconData? icon;
  final double iconSize;
  final PhoneButtonStyle style;
  final double height;
  final bool expand;
  final double? progress;
  final VoidCallback? onTap;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final Color bg;
    final Color fg;
    Border? border;
    switch (style) {
      case PhoneButtonStyle.primary:
        bg = theme.priBg;
        fg = theme.priFg;
      case PhoneButtonStyle.secondary:
        bg = PhoneColors.secondary(theme);
        fg = theme.ink;
      case PhoneButtonStyle.ghost:
        bg = const Color(0x00000000);
        fg = theme.ink;
        border = Border.all(color: PhoneColors.input(theme), width: 1);
      case PhoneButtonStyle.plain:
        bg = const Color(0x00000000);
        fg = textColor ?? PhoneColors.mutedFg(theme);
    }
    final effectiveFg = textColor ?? fg;
    final radius = BorderRadius.circular(height / 2);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: Container(
          width: expand ? double.infinity : null,
          height: height,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
            border: border,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      EvIcon(
                        resolvePhoneIcon(icon!, isPaper: theme.isPaper),
                        size: iconSize,
                        color: effectiveFg,
                        active: false,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.body(
                          theme,
                          size: 16,
                          weight: FontWeight.w600,
                          color: effectiveFg,
                          tabular: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (progress != null && progress! > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress!.clamp(0.0, 1.0),
                      child: Container(
                        color: theme.isPaper
                            ? const Color.fromRGBO(255, 255, 255, 0.55)
                            : const Color.fromRGBO(0, 0, 0, 0.35),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filter or navigation chip (`.chip`).
class PhoneChip extends StatelessWidget {
  const PhoneChip({
    super.key,
    required this.label,
    this.count,
    this.leading,
    this.trailing,
    this.selected = false,
    this.glass = false,
    this.height = PhoneMetrics.chipHeight,
    this.padding,
    this.onTap,
  });

  final String label;
  final String? count;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final bool glass;
  final double height;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final fg = selected ? theme.bg : theme.ink;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[
          IconTheme.merge(data: IconThemeData(color: fg), child: leading!),
          const SizedBox(width: 6),
        ],
        Text(
          label,
          maxLines: 1,
          style: PhoneText.body(
            theme,
            size: 15,
            weight: selected ? FontWeight.w600 : FontWeight.w400,
            color: fg,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 5),
          Text(
            count!,
            maxLines: 1,
            style: PhoneText.body(
              theme,
              size: 15,
              weight: selected ? FontWeight.w600 : FontWeight.w400,
              color: fg.withValues(alpha: 0.60),
              tabular: true,
            ),
          ),
        ],
        if (trailing != null) ...[
          const SizedBox(width: 5),
          IconTheme.merge(data: IconThemeData(color: fg), child: trailing!),
        ],
      ],
    );

    final effectivePadding =
        padding ?? EdgeInsets.symmetric(horizontal: leading != null ? 12 : 14);

    final Widget box;
    if (glass && !selected) {
      box = PhoneGlass(
        height: height,
        borderRadius: height / 2,
        padding: effectivePadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [row],
        ),
      );
    } else {
      box = Container(
        height: height,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: selected ? theme.ink : PhoneColors.secondary(theme),
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [row],
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: box,
    );
  }
}

/// Small bordered technical badge (`.tag`, e.g. `1080p`, `5.1`).
class PhoneTag extends StatelessWidget {
  const PhoneTag(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: PhoneColors.input(theme), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: PhoneText.body(
              theme,
              size: 14,
              weight: FontWeight.w600,
              color: PhoneColors.subtle(theme),
              tabular: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Resolves the best [ImageProvider] from an [ArtworkPlan], preferring a width-sized
/// variant via [ArtworkRef.imageForWidth] when [physicalWidth] is provided.
ImageProvider<Object>? resolveArtworkImage(
  ArtworkPlan? plan, {
  int? physicalWidth,
}) {
  if (plan == null || plan.layers.isEmpty) return null;
  final source = plan.layers.first.source;
  if (physicalWidth != null && physicalWidth > 0) {
    return source.imageForWidth(physicalWidth);
  }
  return source.image;
}

/// 2:3 vertical poster card (`.pos`).
class PhonePoster extends StatelessWidget {
  const PhonePoster({
    super.key,
    this.image,
    this.fallbackTitle,
    this.fallbackColor,
    this.width,
    this.progress,
    this.played = false,
    this.unwatchedDot = false,
    this.compactBadge = false,
    this.onTap,
  });

  final ImageProvider<Object>? image;
  final String? fallbackTitle;
  final int? fallbackColor;
  final double? width;
  final double? progress;
  final bool played;
  final bool unwatchedDot;
  final bool compactBadge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.posterRadius(theme);
    final radius = BorderRadius.circular(r);
    final hasProgress = progress != null && progress! > 0;
    final title = fallbackTitle?.trim() ?? '';
    final shadow = theme.isPaper
        ? const [
            BoxShadow(
              blurRadius: 0,
              spreadRadius: 1,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 6),
              blurRadius: 18,
              color: Color.fromRGBO(0, 0, 0, 0.35),
            ),
          ];

    Widget buildFallback() {
      if (title.isEmpty) return ColoredBox(color: PhoneColors.muted(theme));
      return _PhoneArtworkFallback(
        title: title,
        fallbackColor: fallbackColor,
        maxLines: 3,
        bottomPadding: hasProgress ? 18 : 10,
      );
    }

    Widget card = Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null)
                buildFallback()
              else ...[
                ColoredBox(color: PhoneColors.muted(theme)),
                Image(
                  image: image!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => buildFallback(),
                ),
              ],
              if (hasProgress)
                _CardProgressBar(progress: progress!),
              if (played)
                Positioned(
                  right: 6,
                  top: 6,
                  child: _SeenBadge(size: compactBadge ? 22 : 26),
                ),
              if (!played && unwatchedDot)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: PhoneColors.brand(theme),
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                          spreadRadius: 2,
                          color: Color.fromRGBO(0, 0, 0, 0.25),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      card = GestureDetector(onTap: onTap, child: card);
    }
    return card;
  }
}

/// 16:9 landscape thumbnail card (`.thm`).
class PhoneThumb extends StatelessWidget {
  const PhoneThumb({
    super.key,
    this.image,
    this.fallbackTitle,
    this.fallbackColor,
    this.width,
    this.progress,
    this.played = false,
    this.onTap,
  });

  final ImageProvider<Object>? image;
  final String? fallbackTitle;
  final int? fallbackColor;
  final double? width;
  final double? progress;
  final bool played;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final radius = BorderRadius.circular(r);
    final hasProgress = progress != null && progress! > 0;
    final title = fallbackTitle?.trim() ?? '';
    final shadow = theme.isPaper
        ? const [
            BoxShadow(
              blurRadius: 0,
              spreadRadius: 1,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 6),
              blurRadius: 18,
              color: Color.fromRGBO(0, 0, 0, 0.35),
            ),
          ];

    Widget buildFallback() {
      if (title.isEmpty) return ColoredBox(color: PhoneColors.muted(theme));
      return _PhoneArtworkFallback(
        title: title,
        fallbackColor: fallbackColor,
        maxLines: 2,
        bottomPadding: hasProgress ? 20 : 10,
      );
    }

    Widget card = Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null)
                buildFallback()
              else ...[
                ColoredBox(color: PhoneColors.muted(theme)),
                Image(
                  image: image!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => buildFallback(),
                ),
              ],
              if (hasProgress)
                _CardProgressBar(progress: progress!),
              if (played)
                const Positioned(
                  right: 6,
                  top: 6,
                  child: _SeenBadge(size: 26),
                ),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      card = GestureDetector(onTap: onTap, child: card);
    }
    return card;
  }
}

/// Fallback artwork block ("底色块 + 片名") matching [EvArtwork] when a media
/// item has no poster/thumb image or the image fails to load.
class _PhoneArtworkFallback extends StatelessWidget {
  const _PhoneArtworkFallback({
    required this.title,
    this.fallbackColor,
    this.maxLines = 3,
    this.bottomPadding = 10,
  });

  final String title;
  final int? fallbackColor;
  final int maxLines;
  final double bottomPadding;

  static const int _defaultFallbackColor = 0xff292522;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isPaper = theme.isPaper;
    final rawColor = fallbackColor ?? _defaultFallbackColor;
    final tint = rawColor == _defaultFallbackColor
        ? theme.zoneColor(title.codeUnits.fold<int>(0, (h, c) => h * 31 + c))
        : Color(rawColor);

    return DecoratedBox(
      key: const ValueKey('phone_artwork_fallback'),
      decoration: isPaper
          ? const BoxDecoration(color: Color(0xFFE8E6DC))
          : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(-0.35, -1.0),
                end: Alignment(0.35, 1.0),
                colors: [Color(0xFF26262D), Color(0xFF141418)],
              ),
            ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.bottomLeft,
            radius: 1.2,
            stops: isPaper ? const [0.0, 0.65] : const [0.0, 0.60],
            colors: [
              tint.withValues(alpha: isPaper ? 0.45 : 0.50),
              tint.withValues(alpha: 0.0),
            ],
          ),
        ),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 10, 10, bottomPadding),
            child: Text(
              title,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(
                theme,
                size: 14,
                weight: FontWeight.w600,
                color: isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF),
                height: 1.25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardProgressBar extends StatelessWidget {
  const _CardProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 10,
      right: 10,
      bottom: 9,
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: ColoredBox(
          color: const Color.fromRGBO(255, 255, 255, 0.30),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress.clamp(0.0, 1.0),
              heightFactor: 1.0,
              child: const SizedBox.expand(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeenBadge extends StatelessWidget {
  const _SeenBadge({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          width: size,
          height: size,
          color: const Color.fromRGBO(0, 0, 0, 0.48),
          alignment: Alignment.center,
          child: EvIcon(
            EvIcons.check,
            size: size * 0.62,
            color: const Color(0xFFFFFFFF),
            active: false,
          ),
        ),
      ),
    );
  }
}

/// Circular profile avatar with deterministic face doodle.
class PhoneAvatar extends StatelessWidget {
  const PhoneAvatar({
    super.key,
    required this.profileId,
    this.size = 34,
    this.backgroundColor,
  });

  final String profileId;
  final double size;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor ?? PhoneColors.chart1(theme),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: EvIcon(
        EvIcons.faceFor(profileId),
        size: size * 0.72,
        color: const Color(0xFF141413),
        active: false,
        forcePaper: true,
      ),
    );
  }
}

/// User avatar button in the top bar.
class PhoneUserButton extends StatelessWidget {
  const PhoneUserButton({
    super.key,
    this.profileId = 'sfw',
    this.size = 40,
    this.onTap,
  });

  final String profileId;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: PhoneGlass(
        width: size,
        height: size,
        borderRadius: size / 2,
        child: Center(
          child: PhoneAvatar(
            profileId: profileId,
            size: size - 6,
          ),
        ),
      ),
    );
  }
}

/// Section header row (`.sh`) with optional monochrome leading icon and chevron.
class PhoneSectionHeader extends StatelessWidget {
  const PhoneSectionHeader({
    super.key,
    required this.title,
    this.leadingIcon,
    this.showChevron = true,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
  });

  final String title;
  final EvIconData? leadingIcon;
  final bool showChevron;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (leadingIcon != null) ...[
              PhoneZoneIcon(
                leadingIcon!,
                size: 22,
                color: PhoneColors.mutedFg(theme),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PhoneText.section(theme),
              ),
            ),
            if (showChevron)
              EvIcon(
                EvIcons.right,
                size: 18,
                color: PhoneColors.mutedFg(theme),
                active: false,
              ),
          ],
        ),
      ),
    );
  }
}

/// Skeleton loading block (`.sk`).
class PhoneSkeleton extends StatelessWidget {
  const PhoneSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: theme.isPaper
            ? PhoneColors.muted(theme)
            : const Color.fromRGBO(255, 255, 255, 0.08),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Centered empty / error state block (`.empty`).
class PhoneEmptyState extends StatelessWidget {
  const PhoneEmptyState({
    super.key,
    this.illustration,
    this.illustrationSize = 96,
    this.title,
    this.message,
    this.actions = const [],
  });

  final EvIconData? illustration;
  final double illustrationSize;
  final String? title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (illustration != null)
            EvIcon(
              illustration!,
              size: illustrationSize,
              color: theme.ink,
              active: true,
            ),
          if (title != null) ...[
            const SizedBox(height: 18),
            Text(
              title!,
              textAlign: TextAlign.center,
              style: theme.isPaper
                  ? theme.serifStyle(24, fontWeight: FontWeight.w500, height: 1.25)
                  : theme.bodyStyle(22, fontWeight: FontWeight.w600, height: 1.25),
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: PhoneText.meta(theme, size: 15, height: 1.45),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 24),
            ...actions,
          ],
        ],
      ),
    );
  }
}

/// Bottom gradient fade into `theme.bg` under the floating tab bar (`.bfade`).
class PhoneBottomFade extends StatelessWidget {
  const PhoneBottomFade({super.key, this.height = 90});

  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              stops: const [0.18, 1.0],
              colors: [theme.bg, theme.bg.withValues(alpha: 0.0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrim + frosted bottom sheet (`.scrim` + `.sheet`).
class PhoneBottomSheetOverlay extends StatelessWidget {
  const PhoneBottomSheetOverlay({
    super.key,
    required this.child,
    this.onDismiss,
  });

  final Widget child;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    const radius = BorderRadius.vertical(top: Radius.circular(24));
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onDismiss,
              child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.40)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: theme.isPaper
                    ? const [
                        BoxShadow(
                          offset: Offset(0, -8),
                          blurRadius: 32,
                          color: Color.fromRGBO(20, 20, 19, 0.14),
                        ),
                      ]
                    : const [
                        BoxShadow(
                          offset: Offset(0, -12),
                          blurRadius: 48,
                          color: Color.fromRGBO(0, 0, 0, 0.55),
                        ),
                      ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 34),
                    decoration: BoxDecoration(
                      color: PhoneColors.sheetBg(theme),
                      borderRadius: radius,
                      border: Border(
                        top: BorderSide(
                          color: PhoneColors.glassBorder(theme),
                          width: 1,
                        ),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 5,
                            margin: const EdgeInsets.only(bottom: 18),
                            decoration: BoxDecoration(
                              color: PhoneColors.faint(theme),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Segmented control (`.seg`) for sort / theme selectors.
class PhoneSegmented<T> extends StatelessWidget {
  const PhoneSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PhoneColors.secondary(theme),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          for (final (value, label) in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged?.call(value),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: value == selected
                      ? BoxDecoration(
                          color: theme.isPaper
                              ? theme.bg
                              : const Color.fromRGBO(255, 255, 255, 0.20),
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: const [
                            BoxShadow(
                              offset: Offset(0, 1),
                              blurRadius: 3,
                              color: Color.fromRGBO(0, 0, 0, 0.18),
                            ),
                          ],
                        )
                      : null,
                  child: Text(
                    label,
                    style: PhoneText.body(
                      theme,
                      size: 15,
                      weight: value == selected ? FontWeight.w600 : FontWeight.w400,
                      color: value == selected
                          ? theme.ink
                          : PhoneColors.subtle(theme),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Circular download progress ring (`.ring`, 34×34).
class PhoneProgressRing extends StatelessWidget {
  const PhoneProgressRing({
    super.key,
    required this.percent,
    this.size = 34,
  });

  final int percent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: (percent / 100).clamp(0.0, 1.0),
          activeColor: theme.ink,
          trackColor: PhoneColors.track(theme),
        ),
        child: Center(
          child: Text(
            '$percent',
            style: PhoneText.body(
              theme,
              size: 11,
              weight: FontWeight.w700,
              color: theme.ink,
              tabular: true,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 3.0;
    final rect = Offset.zero & size;
    final inset = rect.deflate(strokeWidth / 2);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;
    canvas.drawArc(inset, 0, math.pi * 2, false, trackPaint);
    canvas.drawArc(
      inset,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.activeColor != activeColor ||
      old.trackColor != trackColor;
}

/// Section header above grouped lists (`.lhead`), added for W1.3.
class PhoneListHeader extends StatelessWidget {
  const PhoneListHeader({
    super.key,
    required this.title,
    this.icon,
    this.count,
    this.margin,
  });

  final String title;
  final EvIconData? icon;
  final String? count;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final effectiveMargin = margin ??
        (theme.isPaper
            ? const EdgeInsets.fromLTRB(20, 26, 20, 12)
            : const EdgeInsets.fromLTRB(32, 26, 20, 10));
    final fg = theme.isPaper ? theme.ink : PhoneColors.mutedFg(theme);
    return Padding(
      padding: effectiveMargin,
      child: Row(
        children: [
          if (icon != null) ...[
            EvIcon(
              resolvePhoneIcon(icon!, isPaper: theme.isPaper),
              size: 18,
              color: fg,
              active: false,
            ),
            const SizedBox(width: 8),
          ],
          Text(title, style: PhoneText.listHead(theme, color: fg)),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text(
              count!,
              style: PhoneText.listHead(theme, color: fg).copyWith(
                fontWeight: FontWeight.w400,
                fontFeatures: PhoneMetrics.tabularNums,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grouped rounded card container (`.list`) with optional inner hairline dividers, added for W1.3.
class PhoneListCard extends StatelessWidget {
  const PhoneListCard({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.padding,
    this.selected = false,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final border = selected
        ? Border.all(color: theme.ink, width: 2)
        : theme.isPaper
            ? Border.all(color: theme.line, width: 1)
            : null;

    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: PhoneColors.card(theme),
        borderRadius: BorderRadius.circular(r),
        border: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, color: theme.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Toggle switch (`.sw`, 52×32), added for W1.3.
class PhoneSwitch extends StatelessWidget {
  const PhoneSwitch({
    super.key,
    required this.value,
    this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final activeBg = theme.isPaper ? theme.priBg : PhoneColors.success(theme);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Container(
        width: 52,
        height: 32,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? activeBg : PhoneColors.input(theme),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Align(
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(
              color: Color(0xFFFFFFFF),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  offset: Offset(0, 1),
                  blurRadius: 3,
                  color: Color.fromRGBO(0, 0, 0, 0.25),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Radio indicator (`.radio`, 24×24), added for W1.3.
class PhoneRadio extends StatelessWidget {
  const PhoneRadio({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final activeColor = theme.isPaper ? theme.priBg : PhoneColors.brand(theme);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? activeColor : PhoneColors.input(theme),
          width: selected ? 7 : 2,
        ),
      ),
    );
  }
}
