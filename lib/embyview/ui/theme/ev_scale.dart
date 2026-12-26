import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';

/// Interface size class:
/// - [desk]: desktop (near viewing, mouse/trackpad)
/// - [big]: big screen (3 m viewing, remote/gamepad)
/// - [phone]: mobile phone (fixed 16 px root `rem`, touch targets >= 44 px, font >= 14 px)
enum EvSizeClass {
  desk,
  big,
  phone;

  static TargetPlatform _effectivePlatform(TargetPlatform? platform) {
    if (platform != null) return platform;
    if (debugDefaultTargetPlatformOverride != null) {
      return debugDefaultTargetPlatformOverride!;
    }
    if (!kIsWeb) {
      if (Platform.isAndroid) return TargetPlatform.android;
      if (Platform.isIOS) return TargetPlatform.iOS;
      if (Platform.isMacOS) return TargetPlatform.macOS;
      if (Platform.isWindows) return TargetPlatform.windows;
      if (Platform.isLinux) return TargetPlatform.linux;
    }
    return defaultTargetPlatform;
  }

  /// Resolves the device default size class when the user has not chosen one:
  /// - Mac & desktop Windows: [desk]
  /// - Android TV: [big]
  /// - Android (non-TV): [phone]
  /// - Windows launched from SOFALUD (`EmbyViewHost.exitsToLauncher == true`): [big]
  static EvSizeClass defaultForDevice({
    TargetPlatform? platform,
    bool isAndroidTv = false,
    bool exitsToLauncher = false,
  }) {
    if (isAndroidTv) return EvSizeClass.big;
    final target = _effectivePlatform(platform);
    if (target == TargetPlatform.android) return EvSizeClass.phone;
    if (target == TargetPlatform.windows && exitsToLauncher) {
      return EvSizeClass.big;
    }
    return EvSizeClass.desk;
  }

  /// Resolves an explicit [UiSizePreference] or falls back to [defaultForDevice].
  /// Android non-TV devices are always fixed to [EvSizeClass.phone].
  static EvSizeClass resolve(
    UiSizePreference? preference, {
    TargetPlatform? platform,
    bool isAndroidTv = false,
    bool exitsToLauncher = false,
  }) {
    final target = _effectivePlatform(platform);
    if (target == TargetPlatform.android && !isAndroidTv) {
      return EvSizeClass.phone;
    }
    return switch (preference) {
      UiSizePreference.desk => EvSizeClass.desk,
      UiSizePreference.big => EvSizeClass.big,
      null => defaultForDevice(
        platform: platform,
        isAndroidTv: isAndroidTv,
        exitsToLauncher: exitsToLauncher,
      ),
    };
  }

  /// Converts this runtime size class to its persisted preference enum.
  /// Returns `null` for [phone] because phones are fixed to [phone] and do not
  /// persist a desktop/big-screen override.
  UiSizePreference? toPreference() => switch (this) {
    EvSizeClass.desk => UiSizePreference.desk,
    EvSizeClass.big => UiSizePreference.big,
    EvSizeClass.phone => null,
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

/// Propagates whether the subtree uses the narrower quiet-nav horizontal gutter
/// (Wall, Detail, Collection, Settings, Search, Downloads, Person, Vocab,
/// Users) rather than the primary Home/Zone gutter.
class EvGutterScope extends InheritedWidget {
  const EvGutterScope({
    super.key,
    required this.quietNav,
    required super.child,
  });

  const EvGutterScope.primary({super.key, required super.child})
    : quietNav = false;

  const EvGutterScope.quiet({super.key, required super.child})
    : quietNav = true;

  final bool quietNav;

  static bool? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EvGutterScope>()?.quietNav;

  static bool of(BuildContext context) => maybeOf(context) ?? false;

  @override
  bool updateShouldNotify(EvGutterScope oldWidget) =>
      oldWidget.quietNav != quietNav;
}

/// Linear viewport scale matching `mockups/proto/proto.js` `layout()`:
/// - Desktop (`desk`): `rem = 10.86 + 0.00357 * width` (1440 px -> 16.00 px, 2560 px -> 20.00 px).
/// - Big screen (`big`): `rem = 0.01795 * width` (1920 px -> 34.464 px ≈ 34.5 px).
/// - Phone (`phone`): fixed `rem = 16.0` px.
@immutable
class EvScale {
  const EvScale._(
    this.size,
    this.remSize,
    this.sizeClass, {
    this.quietNav = false,
  });

  factory EvScale.fromSize(
    Size size, {
    EvSizeClass sizeClass = EvSizeClass.desk,
    bool quietNav = false,
  }) {
    final width = size.width < 0 ? 0.0 : size.width;
    final remSize = switch (sizeClass) {
      EvSizeClass.desk =>
        ((10.86 + 0.00357 * width) * 100).roundToDouble() / 100,
      EvSizeClass.big => 0.01795 * width,
      EvSizeClass.phone => 16.0,
    };
    return EvScale._(size, remSize, sizeClass, quietNav: quietNav);
  }

  static EvScale of(BuildContext context) => EvScale.fromSize(
    MediaQuery.sizeOf(context),
    sizeClass: EvScaleScope.of(context),
    quietNav: EvGutterScope.of(context),
  );

  final Size size;

  /// Root `rem` size in logical pixels.
  final double remSize;

  /// Active size class (`desk`, `big`, or `phone`).
  final EvSizeClass sizeClass;

  /// Whether this scale was resolved inside an [EvGutterScope.quiet] subtree.
  final bool quietNav;

  bool get isBig => sizeClass == EvSizeClass.big;
  bool get isPhone => sizeClass == EvSizeClass.phone;

  /// Scale factor relative to 16 px root `rem`.
  double get factor => remSize / 16.0;

  /// Minimum font size floor:
  /// - `desk`: `0.8125rem` (13 px at 1440w)
  /// - `big`: `0.8125rem` (≥ 28 px at 1920w)
  /// - `phone`: `max(14.0, 0.8125rem)` (rem 16 × 0.8125 = 13, clamped to ≥ 14 px)
  double get minFontSize => switch (sizeClass) {
    EvSizeClass.phone => math.max(14.0, rem(0.8125)),
    EvSizeClass.desk || EvSizeClass.big => rem(0.8125),
  };

  /// Minimum interactive touch target height (`2.75rem` = 44 px on phone).
  double get minTapHeight => isPhone ? rem(2.75) : 0.0;

  /// Interactive control height clamped to [minTapHeight] on phone.
  double tapHeight(double remUnits) => math.max(minTapHeight, rem(remUnits));

  /// Primary horizontal page gutter for Home and Zone (`6.5rem` desk, `5.75rem` big, `1.25rem` phone).
  double get homeGutter => rem(switch (sizeClass) {
    EvSizeClass.big => 5.75,
    EvSizeClass.phone => 1.25,
    EvSizeClass.desk => 6.5,
  });

  /// Narrower horizontal page gutter for quiet-nav pages (`5.375rem` desk, `5.25rem` big, `1.25rem` phone).
  double get quietGutter => rem(switch (sizeClass) {
    EvSizeClass.big => 5.25,
    EvSizeClass.phone => 1.25,
    EvSizeClass.desk => 5.375,
  });

  /// Horizontal page gutter for the active [EvGutterScope].
  double get gutter => quietNav ? quietGutter : homeGutter;

  /// Bottom peek height revealing the first shelf row (`8.5rem` desk, `4.5rem` big/phone).
  double get peek => rem(switch (sizeClass) {
    EvSizeClass.big || EvSizeClass.phone => 4.5,
    EvSizeClass.desk => 8.5,
  });

  /// Horizontal gap between cards in a shelf track (`1.25rem` desk, `1.0rem` big, `0.75rem` phone).
  double get cardGap => rem(switch (sizeClass) {
    EvSizeClass.big => 1.0,
    EvSizeClass.phone => 0.75,
    EvSizeClass.desk => 1.25,
  });

  /// Big-screen base widths. Cards grow together with the enlarged type: a
  /// 1920-wide row fits 5 posters or 3 landscape cards plus a 1/4 peek, and the
  /// poster wall fits 5 columns.
  static const double bigPosterRem = 8.5;
  static const double bigLandscapeRem = 14.5;
  static const double bigWallTileRem = 8.0;

  /// Canvas-fitted card width matching `proto.js layout()`: integer cards plus
  /// a 1/4 peek of the next card.
  double fitCardWidth(double baseRem) {
    final g = switch (sizeClass) {
      EvSizeClass.big => 5.75,
      EvSizeClass.phone => 1.25,
      EvSizeClass.desk => 6.5,
    };
    final avail = math.max(0.0, size.width - rem(g));
    final gap = cardGap;
    final denom = baseRem * remSize + gap;
    if (denom <= 0 || avail <= 0) return rem(baseRem);
    final n = math.max(1, (avail / denom - 0.25).round());
    return (avail - n * gap) / (n + 0.25);
  }

  /// Vertical poster card width (`8.5rem` big, `6.5rem` phone, `11rem` desk).
  double get posterCardWidth => fitCardWidth(switch (sizeClass) {
    EvSizeClass.big => bigPosterRem,
    EvSizeClass.phone => 6.5,
    EvSizeClass.desk => 11.0,
  });

  /// Landscape card width (`14.5rem` big, `15rem` phone, `19.5rem` desk).
  double get landscapeCardWidth => fitCardWidth(switch (sizeClass) {
    EvSizeClass.big => bigLandscapeRem,
    EvSizeClass.phone => 15.0,
    EvSizeClass.desk => 19.5,
  });

  /// Episode card width (`14.5rem` big, `15rem` phone, `20rem` desk).
  double get episodeCardWidth => fitCardWidth(switch (sizeClass) {
    EvSizeClass.big => bigLandscapeRem,
    EvSizeClass.phone => 15.0,
    EvSizeClass.desk => 20.0,
  });

  /// Cast/person card width (`4.75rem` big, `4.5rem` phone, `7.5rem` desk).
  double get personCardWidth => fitCardWidth(switch (sizeClass) {
    EvSizeClass.big => 4.75,
    EvSizeClass.phone => 4.5,
    EvSizeClass.desk => 7.5,
  });

  /// Poster wall minimum grid column width (`8rem` big, `6.5rem` phone, `11.0rem` desk).
  double get wallMinTileWidth => rem(switch (sizeClass) {
    EvSizeClass.big => bigWallTileRem,
    EvSizeClass.phone => 6.5,
    EvSizeClass.desk => 11.0,
  });

  /// Standard action button height (`3.25rem` desk, `2.5rem` big).
  double get buttonHeight => rem(isBig ? 2.5 : 3.25);

  /// Circular/square icon button dimension (`3.25rem` desk, `2.5rem` big).
  double get iconButtonSize => rem(isBig ? 2.5 : 3.25);

  /// Icon size inside [EvIconButton] (`1.625rem` desk, `1.25rem` big).
  double get iconButtonIconSize => rem(isBig ? 1.25 : 1.625);

  /// Player bar button size (`3.5rem` desk, `2.875rem` big, `2.75rem` phone).
  double get playerBarButtonSize => rem(isPhone ? 2.75 : isBig ? 2.875 : 3.5);

  /// Player bar icon size (`2rem` desk, `1.5rem` big, `1.25rem` phone).
  double get playerBarIconSize => rem(isPhone ? 1.25 : isBig ? 1.5 : 2.0);

  /// Converts `rem` units to logical pixels.
  double rem(double units) => units * remSize;

  /// Converts a pixel value designed for 1440 px width to current viewport pixels.
  double px(double pxAt1440) => pxAt1440 * factor;

  /// Viewport height percentage (`--vh = height / 100`).
  double vh(double percent) => size.height * (percent / 100.0);

  /// Viewport width percentage (`--vw = width / 100`).
  double vw(double percent) => size.width * (percent / 100.0);

  /// Unified four-tier typography sizing (clamped to [minFontSize]):
  /// - [EvFontTier.aux]: `0.8125rem` (13 px desk / ≥ 14 px phone / ≥ 28 px at 1920w big)
  /// - [EvFontTier.body]: `0.9375rem` (15 px desk & phone / 32 px at 1920w big)
  /// - [EvFontTier.label]: `1.0625rem` (17 px desk & phone / ≈37 px at 1920w big)
  /// - [EvFontTier.title]: `1.25rem` (20 px desk & phone / ≥43 px at 1920w big)
  double fontTier(EvFontTier tier) => switch (tier) {
    EvFontTier.aux => font(0.8125),
    EvFontTier.body => font(0.9375),
    EvFontTier.label => font(1.0625),
    EvFontTier.title => font(1.25),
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
          other.sizeClass == sizeClass &&
          other.quietNav == quietNav;

  @override
  int get hashCode => Object.hash(size, remSize, sizeClass, quietNav);
}
