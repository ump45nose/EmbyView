import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_fence.dart';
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
    this.fenceRegistry,
    this.fallbackScope,
    this.initialFocusResolver,
    this.onBack,
    this.onBackHold,
    this.onBackKeyDownDismiss,
    this.shouldIgnoreBackKey,
    this.backHoldDuration = const Duration(milliseconds: 600),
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
  final EvFocusFenceRegistry? fenceRegistry;
  final FocusScopeNode? fallbackScope;
  final EvInitialFocusResolver? initialFocusResolver;
  final VoidCallback? onBack;
  final VoidCallback? onBackHold;

  /// Optional callback invoked on Back KeyDown when [onBackHold] is set.
  /// Return `true` if an immediate overlay was dismissed (skipping the hold
  /// timer and KeyUp short-press).
  final bool Function()? onBackKeyDownDismiss;

  /// Optional predicate suppressing Back key handling (e.g. while recording
  /// a shortcut or while a screensaver is active).
  final bool Function()? shouldIgnoreBackKey;

  final Duration backHoldDuration;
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
  final FocusNode _backKeyHost = FocusNode(
    skipTraversal: true,
    canRequestFocus: false,
    debugLabel: 'ev_focus_root_back_host',
  );
  EvFocusModalityController? _ownedModality;
  EvKeyHoldController? _ownedHold;
  EvFocusFenceRegistry? _ownedFences;
  Offset? _lastPointerPos;
  Timer? _backHoldTimer;
  LogicalKeyboardKey? _heldBackKey;
  bool _backHoldFired = false;
  bool _backHoldRechecked = false;
  final Stopwatch _backHoldClock = Stopwatch();

  /// A hold timer firing this far past its deadline means the UI isolate
  /// stalled after key-down, so the matching key-up may still be queued.
  static const Duration _backHoldStallSlack = Duration(milliseconds: 150);
  static const Duration _backHoldRecheck = Duration(milliseconds: 50);

  EvFocusModalityController get _modality =>
      widget.modalityController ??
      (_ownedModality ??= EvFocusModalityController(
        initialKeyboardMode: widget.initialKeyboardMode,
      ));

  EvKeyHoldController get _hold =>
      widget.holdController ?? (_ownedHold ??= EvKeyHoldController());

  EvFocusFenceRegistry get _fences =>
      widget.fenceRegistry ?? (_ownedFences ??= EvFocusFenceRegistry());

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
    _backHoldTimer?.cancel();
    _backHoldTimer = null;
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _backKeyHost.dispose();
    _ownedModality?.dispose();
    _ownedHold?.dispose();
    super.dispose();
  }

  void _onBackHoldTimer() {
    _backHoldTimer = null;
    if (!mounted || _heldBackKey == null) return;
    // A short press whose key-up is queued behind a stalled frame must not
    // turn into a hold: give queued input one more turn before deciding.
    final lateBy = _backHoldClock.elapsed - widget.backHoldDuration;
    if (!_backHoldRechecked && lateBy > _backHoldStallSlack) {
      _backHoldRechecked = true;
      _backHoldTimer = Timer(_backHoldRecheck, _onBackHoldTimer);
      return;
    }
    _backHoldFired = true;
    widget.onBackHold?.call();
  }

  KeyEventResult _handleBackKeyEvent(KeyEvent event) {
    if (widget.onBackHold == null) return KeyEventResult.ignored;
    if (widget.shouldIgnoreBackKey?.call() == true) {
      return KeyEventResult.ignored;
    }
    final editing = EvKeyMapper.isTextInputFocused();
    if (!EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      if (_fences.dismissTop()) {
        return KeyEventResult.handled;
      }
      if (widget.onBackKeyDownDismiss?.call() == true) {
        return KeyEventResult.handled;
      }
      _heldBackKey = event.logicalKey;
      _backHoldFired = false;
      _backHoldRechecked = false;
      _backHoldClock
        ..reset()
        ..start();
      _backHoldTimer?.cancel();
      _backHoldTimer = Timer(widget.backHoldDuration, _onBackHoldTimer);
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent && _heldBackKey == event.logicalKey) {
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent && _heldBackKey == event.logicalKey) {
      _backHoldTimer?.cancel();
      _backHoldTimer = null;
      final fired = _backHoldFired;
      _heldBackKey = null;
      _backHoldFired = false;
      if (!fired) {
        widget.onBack?.call();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _onHardwareKey(KeyEvent event) {
    _hold.handleKeyEvent(event);
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (EvKeyMapper.isNavigationInputKey(event.logicalKey)) {
        _modality.enterKeyboardMode();
      }
    }
    if (!mounted || widget.onBackHold == null) return false;
    if (_heldBackKey == event.logicalKey &&
        (event is KeyUpEvent || event is KeyRepeatEvent)) {
      return _handleBackKeyEvent(event) == KeyEventResult.handled;
    }
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    if (widget.shouldIgnoreBackKey?.call() == true) return false;
    final editing = EvKeyMapper.isTextInputFocused();
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || _backKeyHost.ancestors.contains(primary)) {
        return _handleBackKeyEvent(event) == KeyEventResult.handled;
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
    final useTimedBack = widget.onBackHold != null;
    final actions = <Type, Action<Intent>>{
      DirectionalFocusIntent: EvSpatialFocusAction(
        fallbackScope: widget.fallbackScope,
        initialFocusResolver: widget.initialFocusResolver,
        isHeroContext: widget.isHeroContext,
        onLeftEdge: widget.onLeftEdge == null
            ? null
            : () {
                if (_fences.hasActiveFence) return;
                widget.onLeftEdge!();
              },
      ),
      if (widget.onBack != null)
        EvBackIntent: CallbackAction<EvBackIntent>(
          onInvoke: (_) {
            if (_fences.dismissTop()) return null;
            widget.onBack!();
            return null;
          },
        ),
      if (widget.onBackHold != null)
        EvBackHoldIntent: CallbackAction<EvBackHoldIntent>(
          onInvoke: (_) {
            if (_fences.dismissTop()) return null;
            widget.onBackHold!();
            return null;
          },
        ),
      if (widget.onPrevZone != null)
        EvPrevZoneIntent: _EvNonTextCallbackAction<EvPrevZoneIntent>(() {
          if (_fences.hasActiveFence) return;
          widget.onPrevZone!();
        }),
      if (widget.onNextZone != null)
        EvNextZoneIntent: _EvNonTextCallbackAction<EvNextZoneIntent>(() {
          if (_fences.hasActiveFence) return;
          widget.onNextZone!();
        }),
      if (widget.onMenu != null)
        EvMenuIntent: _EvNonTextCallbackAction<EvMenuIntent>(widget.onMenu!),
    };

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: _onPointerHover,
      onPointerMove: _onPointerMove,
      onPointerDown: _onPointerDown,
      child: EvFocusFenceRegistryScope(
        registry: _fences,
        child: EvFocusModality(
          controller: _modality,
          child: EvKeyHoldScope(
            controller: _hold,
            child: Shortcuts(
              shortcuts: useTimedBack
                  ? evNavShortcutsWithoutBack
                  : evDefaultNavShortcuts,
              child: Actions(
                actions: actions,
                child: FocusTraversalGroup(
                  policy: EvSpatialTraversalPolicy(
                    isHeroContext: widget.isHeroContext,
                  ),
                  child: Focus(
                    focusNode: _backKeyHost,
                    skipTraversal: true,
                    canRequestFocus: false,
                    onKeyEvent: useTimedBack
                        ? (_, e) => _handleBackKeyEvent(e)
                        : null,
                    child: widget.child,
                  ),
                ),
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
