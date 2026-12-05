import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controls.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_menu.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_overlay.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_subtitle.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

export 'ev_tv_learning_controller.dart';
export 'ev_tv_learning_controls.dart';
export 'ev_tv_learning_menu.dart';
export 'ev_tv_learning_overlay.dart';
export 'ev_tv_learning_subtitle.dart';
export 'ev_tv_vocab_page.dart';

EvTvPlayerLayerBuilder? _wrappedModalBuilder;
EvTvPlayerLayerBuilder? _prevModalBuilder;

/// Registers all TV Foreign Language Learning slots onto [EvTvPlayerRegistry],
/// including `leftPanel` and the `modal` slot wrapper (preserving `person` modal).
void evTvRegisterLearningSlots() {
  EvTvPlayerRegistry.learningControlsBuilder = (ctx, ctrl, playFocus, onExitUp, onExitRight) =>
      EvTvLearningControls(
        controller: ctrl,
        playFocusNode: playFocus,
        onExitUp: onExitUp,
        onExitRight: onExitRight,
      );
  EvTvPlayerRegistry.learningSubtitleBuilder = (ctx, ctrl) =>
      EvTvLearningSubtitle(controller: ctrl);
  EvTvPlayerRegistry.learningOverlayBuilder = (ctx, ctrl) =>
      EvTvLearningOverlay(controller: ctrl);
  EvTvPlayerRegistry.learningMenuContentBuilder = null;

  EvTvPlayerRegistry.register(EvTvPlayerSlot.leftPanel, (ctx, ctrl, s) {
    if (s.kind != EvTvSurfaceKind.leftPanel) return const SizedBox.shrink();
    return EvTvLeftLearningPanel(controller: ctrl);
  });

  final curModal = EvTvPlayerRegistry.builderFor(EvTvPlayerSlot.modal);
  if (_wrappedModalBuilder == null || !identical(curModal, _wrappedModalBuilder)) {
    _prevModalBuilder = curModal;
    _wrappedModalBuilder = (ctx, ctrl, s) {
      if (s.kind == EvTvSurfaceKind.modal && s.modalKind == EvTvModalKind.person) {
        return _prevModalBuilder?.call(ctx, ctrl, s) ?? const SizedBox.shrink();
      }
      return EvTvPlayerRegistry.learningOverlayBuilder?.call(ctx, ctrl) ?? const SizedBox.shrink();
    };
  }
  EvTvPlayerRegistry.register(EvTvPlayerSlot.modal, _wrappedModalBuilder!);
}
