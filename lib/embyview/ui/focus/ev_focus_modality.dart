import 'package:flutter/widgets.dart';

/// Global focus visibility modality:
/// - `false` (pointer mode): mouse / trackpad is active, focus rings are hidden.
/// - `true` (keyboard mode): directional / remote / gamepad key was pressed,
///   focus rings are immediately shown.
class EvFocusModalityController extends ValueNotifier<bool> {
  EvFocusModalityController({bool initialKeyboardMode = false})
    : super(initialKeyboardMode);

  bool get isKeyboardMode => value;

  void enterKeyboardMode() {
    if (!value) value = true;
  }

  void enterPointerMode() {
    if (value) value = false;
  }
}

/// Exposes whether keyboard / remote / gamepad focus rings should be visible.
///
/// Components read [EvFocusModality.isKeyboardMode] rather than tracking input
/// devices individually. When no [EvFocusModality] ancestor is mounted (such as
/// isolated component unit tests), [isKeyboardMode] defaults to `true`.
class EvFocusModality extends InheritedNotifier<EvFocusModalityController> {
  const EvFocusModality({
    super.key,
    required EvFocusModalityController controller,
    required super.child,
  }) : super(notifier: controller);

  static EvFocusModalityController? maybeControllerOf(
    BuildContext context, {
    bool listen = false,
  }) =>
      (listen
              ? context.dependOnInheritedWidgetOfExactType<EvFocusModality>()
              : context.getInheritedWidgetOfExactType<EvFocusModality>())
          ?.notifier;

  static bool isKeyboardMode(BuildContext context, {bool listen = true}) {
    final controller = maybeControllerOf(context, listen: listen);
    return controller?.isKeyboardMode ?? true;
  }
}
