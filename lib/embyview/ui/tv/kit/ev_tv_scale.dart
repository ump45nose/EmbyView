import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Proportional TV layout scale anchored to a 1920x1080 design canvas (4K / 2).
@immutable
class EvTvScale {
  const EvTvScale._(this.viewport, this.devicePixelRatio);

  static const double designWidth = 1920.0, designHeight = 1080.0;
  static const double safeHorizontalDu = 96.0, safeVerticalDu = 54.0;
  static const double minFontDu = 28.0;
  static const double iconStrokeScale = 1.25;
  static const int defaultImageCacheEntries = 320, defaultImageCacheBytes = 128 * 1024 * 1024;

  factory EvTvScale.fromViewport(Size viewport, {double devicePixelRatio = 1.0}) => EvTvScale._(
    Size(viewport.width > 0 ? viewport.width : designWidth, viewport.height > 0 ? viewport.height : designHeight),
    devicePixelRatio > 0 ? devicePixelRatio : 1.0,
  );

  static EvTvScale of(BuildContext context) => EvTvScale.fromViewport(
    MediaQuery.maybeSizeOf(context) ?? const Size(designWidth, designHeight),
    devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
  );

  /// Caps Flutter's decoded image cache for 32-bit TV memory budgets.
  static void configureImageCache({int maxEntries = defaultImageCacheEntries, int maxBytes = defaultImageCacheBytes}) {
    final c = PaintingBinding.instance.imageCache;
    c.maximumSize = maxEntries;
    c.maximumSizeBytes = maxBytes;
  }

  final Size viewport;
  final double devicePixelRatio;

  double get factor => math.min(viewport.width / designWidth, viewport.height / designHeight);
  double dp(double du) => du * factor;
  double px4k(double px) => (px * 0.5) * factor;
  double get safeHorizontal => dp(safeHorizontalDu);
  double get safeVertical => dp(safeVerticalDu);
  EdgeInsets get safePadding => EdgeInsets.symmetric(horizontal: safeHorizontal, vertical: safeVertical);
  EvTvType get type => EvTvType(aux: dp(28.0), body: dp(32.0), label: dp(36.0), title: dp(48.0));
  double display(double du) => dp(math.max(48.0, du));

  int physicalWidthForLogical(double logicalWidth) =>
      math.max(1, ((logicalWidth.isFinite && logicalWidth > 0 ? logicalWidth : 1.0) * devicePixelRatio).ceil());
  int physicalWidthForDesign(double du) => physicalWidthForLogical(dp(du));

  @override
  bool operator ==(Object other) => identical(this, other) || (other is EvTvScale && other.viewport == viewport && other.devicePixelRatio == devicePixelRatio);
  @override
  int get hashCode => Object.hash(viewport, devicePixelRatio);
}

/// Four-tier TV typography scale in scaled logical pixels (28 / 32 / 36 / 48 du).
@immutable
class EvTvType {
  const EvTvType({
    required this.aux,
    required this.body,
    required this.label,
    required this.title,
  });

  final double aux;
  final double body;
  final double label;
  final double title;

  /// Icon side length paired with text at [fontSize] (1.0x).
  double icon(double fontSize) => fontSize;

  /// Small marker (dropdown caret, close ×, trailing chevron, check badge) at 0.7x [fontSize].
  double marker(double fontSize) => fontSize * 0.7;

  /// Star glyph preceding a score at 0.85x [fontSize].
  double star(double fontSize) => fontSize * 0.85;

  /// Icon side length inside an icon-only circular button of [buttonHeight] (0.5x).
  double iconButton(double buttonHeight) => buttonHeight * 0.5;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EvTvType &&
          other.aux == aux &&
          other.body == body &&
          other.label == label &&
          other.title == title);

  @override
  int get hashCode => Object.hash(aux, body, label, title);
}
