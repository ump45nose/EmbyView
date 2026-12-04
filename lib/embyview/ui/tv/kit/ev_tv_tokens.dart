import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// Dual-theme visual tokens for TV surfaces, focus indicators, and player overlays.
///
/// Always derives focus colors from the base Cinema / Paper theme so `EvTheme.toOnImage()`
/// never flips Paper focus to light-on-light.
@immutable
class EvTvTokens {
  const EvTvTokens._({
    required this.isPaper,
    required this.focusBg,
    required this.focusFg,
    required this.glass,
    required this.solid,
    required this.ink,
    required this.inkMuted,
    required this.accent,
    required this.activeBg,
    required this.activeFg,
    required this.scrim,
    required this.hintBg,
    required this.hintFg,
  });

  static const EvTvTokens cinema = EvTvTokens._(
    isPaper: false,
    focusBg: Color(0xFFF5F5F7),
    focusFg: Color(0xFF0B0B0D),
    glass: Color.fromRGBO(24, 24, 29, 0.88),
    solid: Color.fromRGBO(22, 22, 27, 0.96),
    ink: Color(0xFFFFFFFF),
    inkMuted: Color.fromRGBO(255, 255, 255, 0.78),
    accent: Color(0xFFF3B48F),
    activeBg: Color.fromRGBO(245, 245, 247, 0.13),
    activeFg: Color(0xFFFFFFFF),
    scrim: Color.fromRGBO(0, 0, 0, 0.50),
    hintBg: Color.fromRGBO(0, 0, 0, 0.62),
    hintFg: Color.fromRGBO(255, 255, 255, 0.92),
  );

  static const EvTvTokens paper = EvTvTokens._(
    isPaper: true,
    focusBg: Color(0xFF141413),
    focusFg: Color(0xFFFAF9F5),
    glass: Color.fromRGBO(250, 249, 245, 0.95),
    solid: Color(0xFFFAF9F5),
    ink: Color(0xFF141413),
    inkMuted: Color(0xFF3D3D3A),
    accent: Color(0xFFB5532F),
    activeBg: Color(0xFF141413),
    activeFg: Color(0xFFFAF9F5),
    scrim: Color.fromRGBO(0, 0, 0, 0.50),
    hintBg: Color.fromRGBO(0, 0, 0, 0.62),
    hintFg: Color.fromRGBO(255, 255, 255, 0.92),
  );

  static EvTvTokens fromTheme(EvTheme theme) => theme.isPaper ? paper : cinema;

  static EvTvTokens of(BuildContext context) => fromTheme(EvTheme.of(context));

  final bool isPaper;
  final Color focusBg;
  final Color focusFg;
  final Color glass;
  final Color solid;
  final Color ink;
  final Color inkMuted;
  final Color accent;
  final Color activeBg;
  final Color activeFg;
  final Color scrim;
  final Color hintBg;
  final Color hintFg;

  /// Paper pause card uses a dark serif title instead of a white transparent logo.
  bool get useLogoOnPauseCard => !isPaper;

  /// Back-to-front focus ring shadows (Cinema: 4 du white + compact <=12 du shadow;
  /// Paper: 3 du ink + (8, 8) du terracotta `#D97757` offset block).
  List<BoxShadow> focusRing(EvTvScale scale) => isPaper
      ? [
          BoxShadow(
            color: const Color(0xFFD97757),
            offset: Offset(scale.dp(8), scale.dp(8)),
            spreadRadius: scale.dp(3),
          ),
          BoxShadow(color: focusBg, spreadRadius: scale.dp(3)),
        ]
      : [
          BoxShadow(
            color: const Color.fromRGBO(0, 0, 0, 0.55),
            offset: Offset(0, scale.dp(8)),
            blurRadius: scale.dp(12),
            spreadRadius: scale.dp(2),
          ),
          BoxShadow(color: const Color(0xFFFFFFFF), spreadRadius: scale.dp(4)),
        ];

  TextStyle pauseTitle(EvTvScale s) => isPaper
      ? EvTheme.paper.serifStyle(
          s.display(54),
          fontWeight: FontWeight.w500,
          color: ink,
          height: 1.15,
        )
      : EvTheme.cinema.displayStyle(
          s.display(54),
          color: ink,
          height: 1.15,
        );
}
