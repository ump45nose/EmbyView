import 'package:flutter/widgets.dart';

import '../../theme/ev_theme.dart';

/// Phone-specific layout metrics and derived semantic tokens matching
/// `paper-cinema` (`tokens.css`) and `mockups/src/phone.css`.
abstract final class PhoneMetrics {
  static const double viewportWidth = 390;
  static const double viewportHeight = 844;
  static const double landscapeWidth = 844;
  static const double landscapeHeight = 390;

  static const double pagePadding = 20;
  static const double topBarPaddingTop = 40;
  static const double topBarPaddingHorizontal = 16;

  static const double iconBtnSize = 44;
  static const double iconBtnSmSize = 40;
  static const double buttonHeight = 48;
  static const double buttonLargeHeight = 52;
  static const double chipHeight = 36;
  static const double topChipHeight = 40;

  static const double tabBarBottom = 20;
  static const double tabBarPadding = 6;
  static const double tabBarRadius = 34;
  static const double tabItemHeight = 52;
  static const double tabItemMinWidth = 58;
  static const double tabBarClearance = 104;

  static double cardRadius(EvTheme theme) => theme.isPaper ? 8 : 12;
  static double posterRadius(EvTheme theme) => theme.isPaper ? 6 : 10;

  static const List<FontFeature> tabularNums = [FontFeature.tabularFigures()];
}

/// Semantic colors for phone UI derived from [EvTheme] and `tokens.css`.
abstract final class PhoneColors {
  /// Accent/brand decoration color: terracotta in paper, iOS blue in cinema.
  static Color brand(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFD97757) : const Color(0xFF0A84FF);

  static Color subtle(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF3D3D3A) : const Color.fromRGBO(235, 235, 245, 0.80);

  static Color mutedFg(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF66655F) : const Color.fromRGBO(235, 235, 245, 0.56);

  static Color faint(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFA3A29B) : const Color.fromRGBO(235, 235, 245, 0.30);

  static Color secondary(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFF0EEE6) : const Color.fromRGBO(255, 255, 255, 0.10);

  static Color muted(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFF0EEE6) : const Color.fromRGBO(255, 255, 255, 0.06);

  static Color card(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(36, 36, 42, 0.46);

  static Color sheetBg(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(30, 30, 35, 0.86);

  static Color input(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.14);

  static Color track(EvTheme theme) =>
      theme.isPaper ? const Color.fromRGBO(20, 20, 19, 0.12) : const Color.fromRGBO(255, 255, 255, 0.22);

  static Color glass(EvTheme theme) =>
      theme.isPaper ? const Color.fromRGBO(255, 255, 255, 0.84) : const Color.fromRGBO(44, 44, 50, 0.42);

  static Color glassBorder(EvTheme theme) =>
      theme.isPaper ? const Color.fromRGBO(20, 20, 19, 0.08) : const Color.fromRGBO(255, 255, 255, 0.09);

  static Color glassTopEdge(EvTheme theme) =>
      theme.isPaper ? const Color(0x00000000) : const Color.fromRGBO(255, 255, 255, 0.30);

  static Color success(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF5F7346) : const Color(0xFF30D158);

  static Color warning(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF8F621A) : const Color(0xFFFF9F0A);

  static Color destructive(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFB8363B) : const Color(0xFFFF453A);

  static Color chart1(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFD97757) : const Color(0xFFFF8060);

  static Color chart2(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF6A9BCC) : const Color(0xFF7FA7FF);

  static Color chart3(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF788C5D) : const Color(0xFF5FD3A6);

  static Color chart4(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFC46686) : const Color(0xFFB7A6FF);

  static Color chart5(EvTheme theme) =>
      theme.isPaper ? const Color(0xFFD4A27F) : const Color(0xFFE8C27A);

  static Color info(EvTheme theme) =>
      theme.isPaper ? const Color(0xFF3F6F9E) : const Color(0xFF64D2FF);
}

/// Phone typography helpers enforcing minimum 14px auxiliary text and 15–17px body.
abstract final class PhoneText {
  static TextStyle title(EvTheme theme, {double size = 30, Color? color}) =>
      theme.isPaper
          ? theme
              .bodyStyle(
                size,
                fontWeight: FontWeight.w700,
                color: color ?? theme.ink,
                height: 1.15,
              )
              .copyWith(letterSpacing: size * -0.01)
          : theme.displayStyle(size, color: color ?? theme.ink, height: 1.15).copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: size * -0.01,
            );

  static TextStyle section(EvTheme theme, {Color? color}) =>
      theme.isPaper
          ? theme.bodyStyle(
              19,
              fontWeight: FontWeight.w600,
              color: color ?? theme.ink,
              height: 1.2,
            )
          : theme.bodyStyle(
              20,
              fontWeight: FontWeight.w600,
              color: color ?? theme.ink,
              height: 1.2,
            );

  static TextStyle listHead(EvTheme theme, {Color? color}) =>
      theme.bodyStyle(15, fontWeight: FontWeight.w600, color: color ?? PhoneColors.mutedFg(theme), height: 1.2);

  static TextStyle body(
    EvTheme theme, {
    double size = 15,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    bool tabular = false,
  }) => theme.bodyStyle(size, fontWeight: weight, color: color ?? theme.ink, height: height).copyWith(
        fontFeatures: tabular ? PhoneMetrics.tabularNums : null,
      );

  static TextStyle meta(
    EvTheme theme, {
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    bool tabular = true,
  }) => theme.bodyStyle(size, fontWeight: weight, color: color ?? PhoneColors.mutedFg(theme), height: height).copyWith(
        fontFeatures: tabular ? PhoneMetrics.tabularNums : null,
      );
}
