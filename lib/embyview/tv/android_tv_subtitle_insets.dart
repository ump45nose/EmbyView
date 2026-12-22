import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../ui/player/ev_player_page.dart';

/// Converts [EvPlayerChromeLayout] from the shared player into logical-pixel
/// safe insets for Android TV's native subtitle surface.
EdgeInsets resolveAndroidTvSubtitleSafeInsets(EvPlayerChromeLayout layout) {
  if (layout.creditsVisible && layout.creditsRightWidth > 0) {
    return EdgeInsets.only(right: layout.creditsRightWidth);
  }
  if (layout.sidePanelOpen && layout.sidePanelWidth > 0) {
    return EdgeInsets.only(right: layout.sidePanelWidth);
  }
  if (layout.drawerBottomHeight > 0) {
    return EdgeInsets.only(bottom: layout.drawerBottomHeight);
  }
  if (layout.controlsVisible && layout.controlsHeight > 0) {
    return EdgeInsets.only(bottom: layout.controlsHeight);
  }
  return EdgeInsets.zero;
}

/// Mac and Windows draw the controls and the drawer over a full-window picture,
/// so native subtitles only need room at the bottom.
EdgeInsets resolveDesktopSubtitleSafeInsets(EvPlayerChromeLayout layout) => EdgeInsets.only(
  bottom: math.max(layout.drawerBottomHeight, layout.controlsHeight),
);
