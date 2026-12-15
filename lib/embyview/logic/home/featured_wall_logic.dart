import 'package:flutter/foundation.dart';

import '../../contracts/media.dart';

/// Canonical G8 featured poster wall group order (at most 4-char titles).
const List<HomeFeature> kFeaturedWallOrder = [
  HomeFeature.topUnwatched,
  HomeFeature.uhdDolbyVision,
  HomeFeature.shortHighRated,
  HomeFeature.foreignOriginal,
  HomeFeature.dolbyAtmos,
  HomeFeature.longSavedUnwatched,
];

/// Display title (≤ 4 chars) for each featured wall group.
String featuredWallTitle(HomeFeature feature) => switch (feature) {
  HomeFeature.topUnwatched => '高分未看',
  HomeFeature.uhdDolbyVision => '4K 杜比',
  HomeFeature.shortHighRated => '两小时内',
  HomeFeature.foreignOriginal => '外语原声',
  HomeFeature.dolbyAtmos => '全景声',
  HomeFeature.longSavedUnwatched => '久藏未看',
};

/// Resolves the ordered non-empty featured wall groups from [HomeData].
/// Falls back to legacy [HomeData.shortHighRated] / [HomeData.uhdDolbyVision]
/// when [HomeData.featuredGroups] is empty (e.g. in legacy test fixtures).
List<FeatureSpread> resolveFeaturedWallGroups(HomeData home) {
  final source = home.featuredGroups.isNotEmpty
      ? home.featuredGroups
      : <FeatureSpread>[
          if (home.uhdDolbyVision != null) home.uhdDolbyVision!,
          if (home.shortHighRated != null) home.shortHighRated!,
        ];
  final byKind = <HomeFeature, FeatureSpread>{};
  for (final group in source) {
    if (group.posters.isNotEmpty || group.total > 0) {
      byKind.putIfAbsent(group.feature, () => group);
    }
  }
  return [
    for (final kind in kFeaturedWallOrder)
      if (byKind.containsKey(kind)) byKind[kind]!,
  ];
}

/// Pure state & rotation controller for the G8 Featured Poster Wall.
///
/// Rules (requirements G8):
/// - Cycles through the available groups every [autoRotateInterval] (8s).
/// - Once the user manually switches (`→` button, `→` key, or horizontal swipe),
///   automatic group rotation stops permanently ([manualSwitched] == true).
/// - Hovering, focusing, or scrolling out of viewport pauses both the countdown
///   ring and the poster-wall scrolling animation.
final class FeaturedWallLogic extends ChangeNotifier {
  FeaturedWallLogic({
    List<FeatureSpread> groups = const [],
    this.autoRotateInterval = const Duration(seconds: 8),
  }) : _groups = List.unmodifiable(groups);

  final Duration autoRotateInterval;

  List<FeatureSpread> _groups;
  int _activeIndex = 0;
  bool _manualSwitched = false;
  bool _hovered = false;
  bool _focused = false;
  bool _inViewport = true;

  List<FeatureSpread> get groups => _groups;
  bool get isEmpty => _groups.isEmpty;
  int get activeIndex => _groups.isEmpty ? 0 : _activeIndex.clamp(0, _groups.length - 1);
  FeatureSpread? get activeGroup => _groups.isEmpty ? null : _groups[activeIndex];
  bool get manualSwitched => _manualSwitched;
  bool get hovered => _hovered;
  bool get focused => _focused;
  bool get inViewport => _inViewport;

  /// Whether interaction or viewport visibility pauses motion & countdown.
  bool get isPaused => _hovered || _focused || !_inViewport;

  /// Whether the 8-second auto-advance countdown ring should be visible.
  bool get showCountdownRing => _groups.length > 1 && !_manualSwitched;

  /// Whether the 8-second auto-advance countdown should actively tick.
  bool get shouldTickCountdown => showCountdownRing && !isPaused;

  /// Whether the tilted poster columns should actively scroll.
  bool get shouldAnimateWall =>
      !isEmpty && (activeGroup?.posters.isNotEmpty ?? false) && !isPaused;

  void updateGroups(List<FeatureSpread> next) {
    final prevFeature = activeGroup?.feature;
    _groups = List.unmodifiable(next);
    if (_groups.isEmpty) {
      _activeIndex = 0;
    } else if (prevFeature != null) {
      final preserved = _groups.indexWhere((g) => g.feature == prevFeature);
      _activeIndex = preserved >= 0 ? preserved : 0;
    } else {
      _activeIndex = _activeIndex.clamp(0, _groups.length - 1);
    }
    notifyListeners();
  }

  /// Advances by [delta] (wraps around). When [manual] is true, locks out
  /// future automatic group rotation.
  bool step(int delta, {bool manual = false}) {
    var changed = false;
    if (manual && !_manualSwitched) {
      _manualSwitched = true;
      changed = true;
    }
    if (_groups.length > 1 && delta != 0) {
      final next = (activeIndex + delta) % _groups.length;
      final normalized = next < 0 ? next + _groups.length : next;
      if (normalized != _activeIndex) {
        _activeIndex = normalized;
        changed = true;
      }
    }
    if (changed) notifyListeners();
    return changed;
  }

  /// Called when the 8-second countdown finishes naturally.
  void onCountdownCompleted() {
    if (!shouldTickCountdown) return;
    step(1, manual: false);
  }

  void setHovered(bool value) {
    if (_hovered == value) return;
    _hovered = value;
    notifyListeners();
  }

  void setFocused(bool value) {
    if (_focused == value) return;
    _focused = value;
    notifyListeners();
  }

  void setInViewport(bool value) {
    if (_inViewport == value) return;
    _inViewport = value;
    notifyListeners();
  }
}
