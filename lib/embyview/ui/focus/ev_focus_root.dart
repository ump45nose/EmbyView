import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_fence.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/focus/ev_hold_repeat.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';

/// Diagnostic trace callback for back-key events handled by [EvFocusRoot].
///
/// Implementations must never receive text contents; [details] only carries
/// structured key metadata and timer decisions.
typedef EvBackKeyTraceCallback =
    void Function(String event, Map<String, Object?> details);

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
    this.onBackKeyTrace,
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

  /// Optional trace sink reporting back-key events and hold timer decisions.
  final EvBackKeyTraceCallback? onBackKeyTrace;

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
  PhysicalKeyboardKey? _heldBackPhysicalKey;
  LogicalKeyboardKey? _heldBackLogicalKey;
  bool _backHoldFired = false;

  bool get _isHoldingBack =>
      _heldBackPhysicalKey != null || _heldBackLogicalKey != null;

  bool _matchesHeldBackKey(KeyEvent event) =>
      (_heldBackPhysicalKey != null &&
          event.physicalKey == _heldBackPhysicalKey) ||
      (_heldBackLogicalKey != null && event.logicalKey == _heldBackLogicalKey);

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

  void _traceBackKey(
    KeyEvent event, {
    required String source,
    required String decision,
    required bool held,
  }) {
    final trace = widget.onBackKeyTrace;
    if (trace == null) return;
    final eventType = switch (event) {
      KeyDownEvent() => 'down',
      KeyRepeatEvent() => 'repeat',
      KeyUpEvent() => 'up',
      _ => 'other',
    };
    trace(decision, <String, Object?>{
      'eventType': eventType,
      'source': source,
      'logicalKeyId': '0x${event.logicalKey.keyId.toRadixString(16)}',
      'physicalKeyId': '0x${event.physicalKey.usbHidUsage.toRadixString(16)}',
      'hasCharacter': event.character != null && event.character!.isNotEmpty,
      'held': held,
      'decision': decision,
    });
  }

  void _traceBackKeyTimer({
    required PhysicalKeyboardKey physicalKey,
    required LogicalKeyboardKey? logicalKey,
    required String decision,
  }) {
    final trace = widget.onBackKeyTrace;
    if (trace == null) return;
    trace(decision, <String, Object?>{
      'eventType': 'timer',
      'source': 'timer',
      'logicalKeyId': logicalKey == null
          ? null
          : '0x${logicalKey.keyId.toRadixString(16)}',
      'physicalKeyId': '0x${physicalKey.usbHidUsage.toRadixString(16)}',
      'hasCharacter': false,
      'held': true,
      'decision': decision,
    });
  }

  bool _releaseHeldBackKey(KeyEvent event, {required String source}) {
    if (!_matchesHeldBackKey(event)) return false;
    _backHoldTimer?.cancel();
    _backHoldTimer = null;
    final fired = _backHoldFired;
    _heldBackPhysicalKey = null;
    _heldBackLogicalKey = null;
    _backHoldFired = false;
    final decision = fired
        ? 'release_after_hold'
        : (mounted ? 'short' : 'ignored_unmounted');
    _traceBackKey(event, source: source, decision: decision, held: true);
    if (!fired && mounted) {
      widget.onBack?.call();
    }
    return true;
  }

  void _onBackHoldTimer() {
    _backHoldTimer = null;
    final physicalKey = _heldBackPhysicalKey;
    final logicalKey = _heldBackLogicalKey;
    if (!mounted || physicalKey == null) return;
    if (!HardwareKeyboard.instance.physicalKeysPressed.contains(physicalKey)) {
      _heldBackPhysicalKey = null;
      _heldBackLogicalKey = null;
      _backHoldFired = false;
      _traceBackKeyTimer(
        physicalKey: physicalKey,
        logicalKey: logicalKey,
        decision: 'short_unpressed_on_timer',
      );
      widget.onBack?.call();
      return;
    }
    _backHoldFired = true;
    _traceBackKeyTimer(
      physicalKey: physicalKey,
      logicalKey: logicalKey,
      decision: 'hold',
    );
    widget.onBackHold?.call();
  }

  KeyEventResult _handleBackKeyEvent(
    KeyEvent event, {
    String source = 'focus',
  }) {
    if (event is KeyUpEvent && _matchesHeldBackKey(event)) {
      _releaseHeldBackKey(event, source: source);
      return KeyEventResult.handled;
    }
    if (_isHoldingBack) {
      if (event is KeyRepeatEvent && _matchesHeldBackKey(event)) {
        _traceBackKey(event, source: source, decision: 'repeat', held: true);
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          _heldBackPhysicalKey != null &&
          event.physicalKey == _heldBackPhysicalKey) {
        _traceBackKey(
          event,
          source: source,
          decision: 'ignored_already_held',
          held: true,
        );
        return KeyEventResult.handled;
      }
    }

    if (widget.onBackHold == null) return KeyEventResult.ignored;
    final isBackRaw = EvKeyMapper.isBackKey(
      event.logicalKey,
      isEditingText: false,
    );
    if (widget.shouldIgnoreBackKey?.call() == true) {
      if (isBackRaw) {
        _traceBackKey(
          event,
          source: source,
          decision: 'ignored_should_ignore',
          held: _isHoldingBack,
        );
      }
      return KeyEventResult.ignored;
    }
    final editing = EvKeyMapper.isTextInputFocused();
    if (!EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      if (isBackRaw && editing) {
        _traceBackKey(
          event,
          source: source,
          decision: 'ignored_editing',
          held: _isHoldingBack,
        );
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      if (_fences.dismissTop()) {
        _traceBackKey(
          event,
          source: source,
          decision: 'dismissed_fence',
          held: _isHoldingBack,
        );
        return KeyEventResult.handled;
      }
      if (widget.onBackKeyDownDismiss?.call() == true) {
        _traceBackKey(
          event,
          source: source,
          decision: 'dismissed_overlay',
          held: _isHoldingBack,
        );
        return KeyEventResult.handled;
      }
      _heldBackPhysicalKey = event.physicalKey;
      _heldBackLogicalKey = event.logicalKey;
      _backHoldFired = false;
      _backHoldTimer?.cancel();
      _backHoldTimer = Timer(widget.backHoldDuration, _onBackHoldTimer);
      _traceBackKey(event, source: source, decision: 'armed', held: false);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyUpEvent && _matchesHeldBackKey(event)) {
      _hold.handleKeyEvent(event);
      _releaseHeldBackKey(event, source: 'hardware');
      return true;
    }
    _hold.handleKeyEvent(event);
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (EvKeyMapper.isNavigationInputKey(event.logicalKey)) {
        _modality.enterKeyboardMode();
      }
    }
    if (_isHoldingBack) {
      if (event is KeyRepeatEvent && _matchesHeldBackKey(event)) {
        _traceBackKey(
          event,
          source: 'hardware',
          decision: 'repeat',
          held: true,
        );
        return true;
      }
      if (event is KeyDownEvent &&
          _heldBackPhysicalKey != null &&
          event.physicalKey == _heldBackPhysicalKey) {
        _traceBackKey(
          event,
          source: 'hardware',
          decision: 'ignored_already_held',
          held: true,
        );
        return true;
      }
    }
    if (!mounted || widget.onBackHold == null) return false;
    final isBackRaw = EvKeyMapper.isBackKey(
      event.logicalKey,
      isEditingText: false,
    );
    if (ModalRoute.of(context)?.isCurrent == false) {
      if (isBackRaw) {
        _traceBackKey(
          event,
          source: 'hardware',
          decision: 'ignored_not_current_route',
          held: _isHoldingBack,
        );
      }
      return false;
    }
    if (widget.shouldIgnoreBackKey?.call() == true) {
      if (isBackRaw) {
        _traceBackKey(
          event,
          source: 'hardware',
          decision: 'ignored_should_ignore',
          held: _isHoldingBack,
        );
      }
      return false;
    }
    final editing = EvKeyMapper.isTextInputFocused();
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || _backKeyHost.ancestors.contains(primary)) {
        return _handleBackKeyEvent(event, source: 'hardware') ==
            KeyEventResult.handled;
      }
    } else if (isBackRaw && editing) {
      _traceBackKey(
        event,
        source: 'hardware',
        decision: 'ignored_editing',
        held: _isHoldingBack,
      );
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
