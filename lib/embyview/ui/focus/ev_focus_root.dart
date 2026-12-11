import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/focus/ev_hold_repeat.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';

/// App-root focus coordinator providing:
/// 1. Single global [EvFocusModality] (mouse/pointer hides focus rings;
///    directional / remote / gamepad keys reveal them immediately).
/// 2. Global [EvSpatialTraversalPolicy] + [EvSpatialFocusAction] + default
///    navigation [Shortcuts] / [Actions] (back, long-press back, prev/next zone,
///    menu).
/// 3. Shared [EvKeyHoldController] for rapid directional repeat detection.
class EvFocusRoot extends StatefulWidget {
  const EvFocusRoot({
    super.key,
    this.initialKeyboardMode = false,
    this.modalityController,
    this.holdController,
    this.onBack,
    this.onBackHold,
    this.onPrevZone,
    this.onNextZone,
    this.onMenu,
    this.onLeftEdge,
    this.isHeroContext,
    required this.child,
  });

  final bool initialKeyboardMode;
  final EvFocusModalityController? modalityController;
  final EvKeyHoldController? holdController;
  final VoidCallback? onBack;
  final VoidCallback? onBackHold;
  final VoidCallback? onPrevZone;
  final VoidCallback? onNextZone;
  final VoidCallback? onMenu;
  final VoidCallback? onLeftEdge;
  final EvHeroContextPredicate? isHeroContext;
  final Widget child;

  @override
  State<EvFocusRoot> createState() => _EvFocusRootState();
}

class _EvFocusRootState extends State<EvFocusRoot> {
  EvFocusModalityController? _ownedModality;
  EvKeyHoldController? _ownedHold;
  Offset? _lastPointerPos;

  EvFocusModalityController get _modality =>
      widget.modalityController ??
      (_ownedModality ??= EvFocusModalityController(
        initialKeyboardMode: widget.initialKeyboardMode,
      ));

  EvKeyHoldController get _hold =>
      widget.holdController ?? (_ownedHold ??= EvKeyHoldController());

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didUpdateWidget(EvFocusRoot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.modalityController == null &&
        widget.modalityController != null) {
      _ownedModality?.dispose();
      _ownedModality = null;
    }
    if (oldWidget.holdController == null && widget.holdController != null) {
      _ownedHold?.dispose();
      _ownedHold = null;
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _ownedModality?.dispose();
    _ownedHold?.dispose();
    super.dispose();
  }

  bool _onHardwareKey(KeyEvent event) {
    _hold.handleKeyEvent(event);
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (EvKeyMapper.isNavigationInputKey(event.logicalKey)) {
        _modality.enterKeyboardMode();
      }
    }
    return false;
  }

  void _onPointerHover(PointerHoverEvent event) {
    if (_lastPointerPos != null && _lastPointerPos == event.position) return;
    _lastPointerPos = event.position;
    _modality.enterPointerMode();
  }

  void _onPointerMove(PointerMoveEvent event) {
    _lastPointerPos = event.position;
    _modality.enterPointerMode();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.trackpad ||
        event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus) {
      _lastPointerPos = event.position;
      _modality.enterPointerMode();
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Type, Action<Intent>>{
      DirectionalFocusIntent: EvSpatialFocusAction(
        isHeroContext: widget.isHeroContext,
        onLeftEdge: widget.onLeftEdge,
      ),
      if (widget.onBack != null)
        EvBackIntent: CallbackAction<EvBackIntent>(
          onInvoke: (_) {
            widget.onBack!();
            return null;
          },
        ),
      if (widget.onBackHold != null)
        EvBackHoldIntent: CallbackAction<EvBackHoldIntent>(
          onInvoke: (_) {
            widget.onBackHold!();
            return null;
          },
        ),
      if (widget.onPrevZone != null)
        EvPrevZoneIntent: _EvNonTextCallbackAction<EvPrevZoneIntent>(
          widget.onPrevZone!,
        ),
      if (widget.onNextZone != null)
        EvNextZoneIntent: _EvNonTextCallbackAction<EvNextZoneIntent>(
          widget.onNextZone!,
        ),
      if (widget.onMenu != null)
        EvMenuIntent: _EvNonTextCallbackAction<EvMenuIntent>(widget.onMenu!),
    };

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: _onPointerHover,
      onPointerMove: _onPointerMove,
      onPointerDown: _onPointerDown,
      child: EvFocusModality(
        controller: _modality,
        child: EvKeyHoldScope(
          controller: _hold,
          child: Shortcuts(
            shortcuts: evDefaultNavShortcuts,
            child: Actions(
              actions: actions,
              child: FocusTraversalGroup(
                policy: EvSpatialTraversalPolicy(
                  isHeroContext: widget.isHeroContext,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvNonTextCallbackAction<T extends Intent> extends Action<T> {
  _EvNonTextCallbackAction(this.onInvokeCallback);
  final VoidCallback onInvokeCallback;

  @override
  bool isEnabled(T intent) => !EvKeyMapper.isTextInputFocused();

  @override
  Object? invoke(T intent) {
    onInvokeCallback();
    return null;
  }
}
