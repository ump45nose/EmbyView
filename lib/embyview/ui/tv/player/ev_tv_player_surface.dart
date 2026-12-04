import 'package:flutter/foundation.dart';

enum EvTvSurfaceKind {
  none,
  scrub,
  bottomBar,
  bottomPopup,
  topDrawer,
  rightPanel,
  leftPanel,
  modal,
  locked,
}

enum EvTvBottomPopup { subs, audio, speed, learn }

enum EvTvDrawerTab { episodes, chapters, cast }

enum EvTvRightTab { subs, play }

enum EvTvModalKind { person, dict }

@immutable
class EvTvPlayerSurface {
  const EvTvPlayerSurface._({
    required this.kind,
    this.bottomPopup,
    this.drawerTab,
    this.rightTab,
    this.modalKind,
    this.focusSearch = false,
    this.payload,
    this.pausedByOpen = false,
  });

  const EvTvPlayerSurface.none() : this._(kind: EvTvSurfaceKind.none);

  const EvTvPlayerSurface.scrub() : this._(kind: EvTvSurfaceKind.scrub);

  const EvTvPlayerSurface.bottomBar() : this._(kind: EvTvSurfaceKind.bottomBar);

  const EvTvPlayerSurface.leftPanel() : this._(kind: EvTvSurfaceKind.leftPanel);

  const EvTvPlayerSurface.locked() : this._(kind: EvTvSurfaceKind.locked);

  const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup popup)
      : this._(kind: EvTvSurfaceKind.bottomPopup, bottomPopup: popup);

  const EvTvPlayerSurface.topDrawer(EvTvDrawerTab tab)
      : this._(kind: EvTvSurfaceKind.topDrawer, drawerTab: tab);

  const EvTvPlayerSurface.rightPanel(EvTvRightTab tab, {bool focusSearch = false})
      : this._(kind: EvTvSurfaceKind.rightPanel, rightTab: tab, focusSearch: focusSearch);

  const EvTvPlayerSurface.modal(
    EvTvModalKind modal, {
    Object? payload,
    bool pausedByOpen = false,
  }) : this._(
          kind: EvTvSurfaceKind.modal,
          modalKind: modal,
          payload: payload,
          pausedByOpen: pausedByOpen,
        );

  final EvTvSurfaceKind kind;
  final EvTvBottomPopup? bottomPopup;
  final EvTvDrawerTab? drawerTab;
  final EvTvRightTab? rightTab;
  final EvTvModalKind? modalKind;
  final bool focusSearch;
  final Object? payload;
  final bool pausedByOpen;

  bool get isNone => kind == EvTvSurfaceKind.none;
  bool get isLocked => kind == EvTvSurfaceKind.locked;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EvTvPlayerSurface &&
        other.kind == kind &&
        other.bottomPopup == bottomPopup &&
        other.drawerTab == drawerTab &&
        other.rightTab == rightTab &&
        other.modalKind == modalKind;
  }

  @override
  int get hashCode => Object.hash(kind, bottomPopup, drawerTab, rightTab, modalKind);

  @override
  String toString() => switch (kind) {
        EvTvSurfaceKind.bottomPopup => 'EvTvPlayerSurface.bottomPopup(${bottomPopup?.name})',
        EvTvSurfaceKind.topDrawer => 'EvTvPlayerSurface.topDrawer(${drawerTab?.name})',
        EvTvSurfaceKind.rightPanel => 'EvTvPlayerSurface.rightPanel(${rightTab?.name})',
        EvTvSurfaceKind.modal => 'EvTvPlayerSurface.modal(${modalKind?.name})',
        _ => 'EvTvPlayerSurface.${kind.name}()',
      };
}
