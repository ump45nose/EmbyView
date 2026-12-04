import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

enum EvTvPlayerSlot {
  pauseLayer,
  subtitleLayer,
  bottomBar,
  bottomPopup,
  topDrawer,
  rightPanel,
  leftPanel,
  modal,
  topBar,
  lockCapsule,
  skipIntro,
  toast,
  credits,
  opening,
}

typedef EvTvPlayerLayerBuilder = Widget Function(
  BuildContext context,
  EvTvPlayerController c,
  EvTvPlayerSurface s,
);

typedef EvTvPlayerMenuBuilder = Widget? Function(
  BuildContext context,
  EvTvPlayerController controller,
  EvTvPlayerMenuKind menu,
);
typedef EvTvPlayerDrawerBuilder = Widget? Function(
  BuildContext context,
  EvTvPlayerController controller,
  EvTvPlayerDrawerKind drawer,
);
typedef EvTvPlayerLearningControlsBuilder = Widget Function(
  BuildContext context,
  EvTvPlayerController controller,
  FocusNode playFocusNode,
  VoidCallback onExitUp,
  VoidCallback onExitRight,
);
typedef EvTvPlayerLearningSubtitleBuilder = Widget Function(
  BuildContext context,
  EvTvPlayerController controller,
);
typedef EvTvPlayerLearningOverlayBuilder = Widget? Function(
  BuildContext context,
  EvTvPlayerController controller,
);
typedef EvTvPlayerLearningMenuContentBuilder = Widget Function(
  BuildContext context,
  EvTvPlayerController controller,
  VoidCallback onDismiss,
);

/// Global slot registry for TV player layers and legacy W3.2 / W3.3 builders.
abstract final class EvTvPlayerRegistry {
  static EvTvPlayerMenuBuilder? menuBuilder;
  static EvTvPlayerDrawerBuilder? drawerBuilder;
  static EvTvPlayerLearningControlsBuilder? learningControlsBuilder;
  static EvTvPlayerLearningSubtitleBuilder? learningSubtitleBuilder;
  static EvTvPlayerLearningOverlayBuilder? learningOverlayBuilder;
  static EvTvPlayerLearningMenuContentBuilder? learningMenuContentBuilder;

  static final Map<EvTvPlayerSlot, EvTvPlayerLayerBuilder> _slots = {};

  static void register(EvTvPlayerSlot slot, EvTvPlayerLayerBuilder builder) {
    _slots[slot] = builder;
  }

  static EvTvPlayerLayerBuilder? builderFor(EvTvPlayerSlot slot) => _slots[slot];

  static bool hasSurfaceSlot(EvTvSurfaceKind kind) => switch (kind) {
        EvTvSurfaceKind.none ||
        EvTvSurfaceKind.locked ||
        EvTvSurfaceKind.scrub ||
        EvTvSurfaceKind.bottomBar ||
        EvTvSurfaceKind.bottomPopup ||
        EvTvSurfaceKind.topDrawer =>
          true,
        EvTvSurfaceKind.rightPanel => _slots.containsKey(EvTvPlayerSlot.rightPanel),
        EvTvSurfaceKind.leftPanel => _slots.containsKey(EvTvPlayerSlot.leftPanel),
        EvTvSurfaceKind.modal => _slots.containsKey(EvTvPlayerSlot.modal),
      };

  @visibleForTesting
  static void resetForTest() {
    _slots.clear();
  }
}
