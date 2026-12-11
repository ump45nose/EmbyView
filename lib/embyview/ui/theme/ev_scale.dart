import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';

/// Interface size class: desktop (near viewing, mouse/trackpad) vs big screen
/// (3 m viewing, remote/gamepad).
enum EvSizeClass {
  desk,
  big;

  /// Resolves the device default size class when the user has not chosen one:
  /// - Mac & desktop Windows: [desk]
  /// - Android TV: [big]
  /// - Windows launched from SOFALUD (`EmbyViewHost.exitsToLauncher == true`): [big]
  static EvSizeClass defaultForDevice({
    TargetPlatform? platform,
    bool isAndroidTv = false,
    bool exitsToLauncher = false,
  }) {
    if (isAndroidTv) return EvSizeClass.big;
    final target = platform ?? defaultTargetPlatform;
    if (target == TargetPlatform.windows && exitsToLauncher) {
      return EvSizeClass.big;
    }
    return EvSizeClass.desk;
  }

  /// Resolves an explicit [UiSizePreference] or falls back to [defaultForDevice].
  static EvSizeClass resolve(
    UiSizePreference? preference, {
    TargetPlatform? platform,
    bool isAndroidTv = false,
    bool exitsToLauncher = false,
  }) => switch (preference) {
    UiSizePreference.desk => EvSizeClass.desk,
    UiSizePreference.big => EvSizeClass.big,
    null => defaultForDevice(
      platform: platform,
      isAndroidTv: isAndroidTv,
      exitsToLauncher: exitsToLauncher,
    ),
  };

  /// Converts this runtime size class to its persisted preference enum.
  UiSizePreference toPreference() => switch (this) {
    EvSizeClass.desk => UiSizePreference.desk,
    EvSizeClass.big => UiSizePreference.big,
  };
}

/// The four canonical typography tiers shared across desktop and big-screen
/// modes (`aux` 0.8125rem, `body` 0.9375rem, `label` 1.0625rem, `title` 1.25rem).
enum EvFontTier { aux, body, label, title }

/// Propagates the active [EvSizeClass] down the widget tree so switching
/// between desktop and big-screen re-lays out immediately without restart.
class EvScaleScope extends InheritedWidget {
  const EvScaleScope({
    super.key,
    required this.sizeClass,
    required super.child,
  });

  final EvSizeClass sizeClass;

  static EvSizeClass? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvScaleScope>()?.sizeClass;

  static EvSizeClass of(BuildContext context) =>
      maybeOf(context) ?? EvSizeClass.desk;

  @override
  bool updateShouldNotify(EvScaleScope oldWidget) =>
      oldWidget.sizeClass != sizeClass;
}

/// Linear viewport scale matching `mockups/proto/proto.js` `layout()`:
/// - Desktop (`desk`): `rem = 10.86 + 0.00357 * width` (1440 px -> 16.00 px, 2560 px -> 20.00 px).
/// - Big screen (`big`): `rem = 0.01795 * width` (1920 px -> 34.464 px ≈ 34.5 px).
@immutable
class EvScale {
  const EvScale._(this.size, this.remSize, this.sizeClass);

  factory EvScale.fromSize(
    Size size, {
    EvSizeClass sizeClass = EvSizeClass.desk,
  }) {
    final width = size.width < 0 ? 0.0 : size.width;
    final remSize = switch (sizeClass) {
      EvSizeClass.desk =>
        ((10.86 + 0.00357 * width) * 100).roundToDouble() / 100,
      EvSizeClass.big => 0.01795 * width,
    };
    return EvScale._(size, remSize, sizeClass);
  }

  static EvScale of(BuildContext context) => EvScale.fromSize(
    MediaQuery.sizeOf(context),
    sizeClass: EvScaleScope.of(context),
  );

  final Size size;

  /// Root `rem` size in logical pixels.
  final double remSize;

  /// Active size class (`desk` or `big`).
  final EvSizeClass sizeClass;

  bool get isBig => sizeClass == EvSizeClass.big;

  /// Scale factor relative to 16 px root `rem`.
  double get factor => remSize / 16.0;

  /// Minimum font size floor (`0.8125rem`: 13 px at 1440w desk, ≥ 28 px at 1920w big).
  double get minFontSize => rem(0.8125);

  /// Horizontal page gutter (`4.5rem` desk for legacy pages, `5.75rem` big).
  double get gutter => rem(isBig ? 5.75 : 4.5);

  /// Bottom peek height revealing the first shelf row (`8.5rem` desk, `4.5rem` big).
  double get peek => rem(isBig ? 4.5 : 8.5);

  /// Horizontal gap between cards in a shelf track (`1.25rem` desk, `1.0rem` big).
  double get cardGap => rem(isBig ? 1.0 : 1.25);

  /// Canvas-fitted card width matching `proto.js layout()`: integer cards plus
  /// a 1/4 peek of the next card.
  double fitCardWidth(double baseRem) {
    final g = isBig ? 5.75 : 6.5;
    final avail = math.max(0.0, size.width - rem(g));
    final gap = cardGap;
    final denom = baseRem * remSize + gap;
    if (denom <= 0 || avail <= 0) return rem(baseRem);
    final n = math.max(1, (avail / denom - 0.25).round());
    return (avail - n * gap) / (n + 0.25);
  }

  /// Vertical poster card width (big base 6.5rem, desk base 11rem).
  double get posterCardWidth => fitCardWidth(isBig ? 6.5 : 11.0);

  /// Landscape card width (big base 11rem, desk base 19.5rem).
  double get landscapeCardWidth => fitCardWidth(isBig ? 11.0 : 19.5);

  /// Episode card width (big base 11rem, desk base 20rem).
  double get episodeCardWidth => fitCardWidth(isBig ? 11.0 : 20.0);

  /// Cast/person card width (big base 4.75rem, desk base 7.5rem).
  double get personCardWidth => fitCardWidth(isBig ? 4.75 : 7.5);

  /// Poster wall minimum grid column width (`6.25rem` big, `11.0rem` desk).
  double get wallMinTileWidth => rem(isBig ? 6.25 : 11.0);

  /// Standard action button height (`3.25rem` desk, `2.5rem` big).
  double get buttonHeight => rem(isBig ? 2.5 : 3.25);

  /// Circular/square icon button dimension (`3.25rem` desk, `2.5rem` big).
  double get iconButtonSize => rem(isBig ? 2.5 : 3.25);

  /// Icon size inside [EvIconButton] (`1.625rem` desk, `1.25rem` big).
  double get iconButtonIconSize => rem(isBig ? 1.25 : 1.625);

  /// Player OSD control bar button height/min-width (`3.5rem` desk, `2.875rem` big).
  double get playerBarButtonSize => rem(isBig ? 2.875 : 3.5);

  /// Player OSD control bar icon size (`2.0rem` desk, `1.5rem` big).
  double get playerBarIconSize => rem(isBig ? 1.5 : 2.0);

  /// Converts `rem` units to logical pixels.
  double rem(double units) => units * remSize;

  /// Converts a pixel value designed for 1440 px width to current viewport pixels.
  double px(double pxAt1440) => pxAt1440 * factor;

  /// Viewport height percentage (`--vh = height / 100`).
  double vh(double percent) => size.height * (percent / 100.0);

  /// Viewport width percentage (`--vw = width / 100`).
  double vw(double percent) => size.width * (percent / 100.0);

  /// Unified four-tier typography sizing:
  /// - [EvFontTier.aux]: `0.8125rem` (28 px at 1920w big)
  /// - [EvFontTier.body]: `0.9375rem` (32 px at 1920w big)
  /// - [EvFontTier.label]: `1.0625rem` (≈37 px at 1920w big)
  /// - [EvFontTier.title]: `1.25rem` (≥43 px at 1920w big)
  double fontTier(EvFontTier tier) => switch (tier) {
    EvFontTier.aux => rem(0.8125),
    EvFontTier.body => rem(0.9375),
    EvFontTier.label => rem(1.0625),
    EvFontTier.title => rem(1.25),
  };

  double get fontAux => fontTier(EvFontTier.aux);
  double get fontBody => fontTier(EvFontTier.body);
  double get fontLabel => fontTier(EvFontTier.label);
  double get fontTitle => fontTier(EvFontTier.title);

  /// Font size clamped to [minFontSize] (never below 28 px at 1920w in big mode).
  double font(double remUnits) => math.max(minFontSize, rem(remUnits));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EvScale &&
          other.size == size &&
          other.remSize == remSize &&
          other.sizeClass == sizeClass;

  @override
  int get hashCode => Object.hash(size, remSize, sizeClass);
}
