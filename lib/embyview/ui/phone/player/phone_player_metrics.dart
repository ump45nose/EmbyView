import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Where the landscape player's controls sit. The scrub view draws its timeline
/// from the same numbers, so the bar stays put when a drag starts.
abstract final class PhonePlayerMetrics {
  static const double buttonRowHeight = 48.0;
  static const double timelineHeight = 32.0;
  static const double barHeight = buttonRowHeight + timelineHeight;

  /// The visible left edge of the back arrow, the lock, the timeline and the
  /// first button; the same on the right.
  static double sidePad(EdgeInsets safe) =>
      math.max(32.0, math.max(safe.left, safe.right) + 12.0);

  static double bottomPadFor(double safeBottom) =>
      math.max(8.0, safeBottom + 4.0);

  /// From the bottom of the screen to the top of the button row.
  static double buttonRowTop(EdgeInsets safe) =>
      bottomPadFor(safe.bottom) + buttonRowHeight;

  /// From the bottom of the screen to the top of the timeline.
  static double barTop(EdgeInsets safe) => bottomPadFor(safe.bottom) + barHeight;
}

/// Dark copies of the text around it, without blur: blurred text is worked out
/// again for every frame drawn over the video, which stalls the player.
const List<Shadow> kPhonePlayerTextShadow = [
  Shadow(offset: Offset(0, 1), color: Color.fromRGBO(0, 0, 0, 0.35)),
  Shadow(offset: Offset(0.5, 0.5), color: Color.fromRGBO(0, 0, 0, 0.25)),
  Shadow(offset: Offset(-0.5, 0.5), color: Color.fromRGBO(0, 0, 0, 0.25)),
];

/// The same for subtitles, which have no scrim behind them.
const List<Shadow> kPhonePlayerSubtitleShadow = [
  Shadow(offset: Offset(0, 1.8), color: Color.fromRGBO(0, 0, 0, 0.35)),
  Shadow(offset: Offset(0.9, 0.9), color: Color.fromRGBO(0, 0, 0, 0.55)),
  Shadow(offset: Offset(-0.9, 0.9), color: Color.fromRGBO(0, 0, 0, 0.55)),
  Shadow(offset: Offset(0.9, -0.9), color: Color.fromRGBO(0, 0, 0, 0.55)),
  Shadow(offset: Offset(-0.9, -0.9), color: Color.fromRGBO(0, 0, 0, 0.55)),
];
