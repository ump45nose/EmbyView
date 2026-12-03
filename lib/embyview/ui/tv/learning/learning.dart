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

/// Registers all 4 W3.3 TV learning slots onto [EvTvPlayerRegistry] so
/// [EvTvPlayerPage] ships with full Foreign Language Learning out of the box.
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
  EvTvPlayerRegistry.learningMenuContentBuilder = (ctx, ctrl, onDismiss) =>
      EvTvLearningMenuContent(controller: ctrl, onDismiss: onDismiss);
}
