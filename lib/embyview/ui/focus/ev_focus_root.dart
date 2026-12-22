import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_fence.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/focus/ev_hold_repeat.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';
import 'package:moonfin/util/platform_detection.dart';

/// Diagnostic trace callback for back-key events handled by [EvFocusRoot].
///
/// Implementations must never receive text contents; [details] only carries
/// structured key metadata and timer decisions.
typedef EvBackKeyTraceCallback =
    void Function(String event, Map<String, Object?> details);

typedef EvOsKeyQuery = Future<bool?> Function(int virtualKey);

/// Pure state machine tracking back-key short-press vs long-press hold timing.
///
/// Requires both [KeyEvent.physicalKey] and [KeyEvent.logicalKey] to match the
/// armed press before ending it, so scan-code-0 key synthesis (which maps
/// multiple logical keys onto the same physical key `0x1600000000`) does not
/// prematurely end a held back key on an unrelated key's `KeyUpEvent`.
class EvBackHoldTracker {
  EvBackHoldTracker({
    required this.holdDuration,
    required this.isPhysicalKeyPressed,
    this.isOsKeyPressed,
    this.onBack,
    this.onBackHold,
    this.onTrace,
  });

  Duration holdDuration;
  final bool Function(PhysicalKeyboardKey physicalKey) isPhysicalKeyPressed;
  EvOsKeyQuery? isOsKeyPressed;
  VoidCallback? onBack;
  VoidCallback? onBackHold;
  EvBackKeyTraceCallback? onTrace;

  Timer? _timer;
  Timer? _osPoll;
  PhysicalKeyboardKey? _heldPhysicalKey;
  LogicalKeyboardKey? _heldLogicalKey;
  bool _holdFired = false;
  bool _physicalKeyAliased = false;

  bool get isHolding => _heldPhysicalKey != null || _heldLogicalKey != null;

  bool get isPhysicalKeyAliased => _physicalKeyAliased;

  bool matchesHeldKey(KeyEvent event) =>
      _heldPhysicalKey != null &&
      _heldLogicalKey != null &&
      event.physicalKey == _heldPhysicalKey &&
      event.logicalKey == _heldLogicalKey;

  bool _isAliasUp(KeyEvent event) =>
      event is KeyUpEvent &&
      _heldPhysicalKey != null &&
      event.physicalKey == _heldPhysicalKey &&
      event.logicalKey != _heldLogicalKey;

  void _clearHeldState() {
    _timer?.cancel();
    _timer = null;
    _osPoll?.cancel();
    _osPoll = null;
    _heldPhysicalKey = null;
    _heldLogicalKey = null;
    _holdFired = false;
    _physicalKeyAliased = false;
  }

  void traceKeyEvent(
    KeyEvent event, {
    required String source,
    required String decision,
    required bool held,
  }) {
    final trace = onTrace;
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

  void _traceTimer({
    required PhysicalKeyboardKey physicalKey,
    required LogicalKeyboardKey? logicalKey,
    required String decision,
  }) {
    final trace = onTrace;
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

  void arm(KeyDownEvent event, {required String source}) {
    _clearHeldState();
    _heldPhysicalKey = event.physicalKey;
    _heldLogicalKey = event.logicalKey;
    final query = isOsKeyPressed;
    final vk = switch (event.logicalKey) {
      LogicalKeyboardKey.escape => 0x1b, // VK_ESCAPE
      LogicalKeyboardKey.browserBack => 0xa6, // VK_BROWSER_BACK
      _ => null,
    };
    if (query != null &&
        PlatformDetection.isWindows &&
        event.physicalKey.usbHidUsage == 0x1600000000 &&
        vk != null) {
      _watchOsKey(query, vk);
    } else {
      _timer = Timer(holdDuration, _onTimer);
    }
    traceKeyEvent(event, source: source, decision: 'armed', held: false);
  }

  // Windows may never send KeyUp for injected scan-code-zero events.
  // Keep watching after a hold so the next press can arm again.
  void _watchOsKey(EvOsKeyQuery query, int vk) {
    const interval = Duration(milliseconds: 50);
    late final Timer poll;
    var pending = false;
    var sample = 0;

    Future<void> check({bool deadline = false}) async {
      // The deadline needs a fresh sample, even if a prior call is late.
      if (pending && !deadline) return;
      pending = true;
      final id = ++sample;
      bool? pressed;
      try {
        pressed = await query(vk).timeout(interval);
      } catch (_) {
        // A missing or unresponsive host leaves the original timer in charge.
      }
      if (!poll.isActive || id != sample) return;
      pending = false;
      if (pressed == null) {
        poll.cancel();
        if (_holdFired) {
          _clearHeldState();
        } else if (deadline) {
          _onTimer();
        }
        return;
      }
      if (pressed && !deadline) return;
      final held = _holdFired;
      final physical = _heldPhysicalKey!;
      final logical = _heldLogicalKey;
      if (pressed) {
        _holdFired = true;
      } else {
        _clearHeldState();
      }
      _traceTimer(
        physicalKey: physical,
        logicalKey: logical,
        decision: pressed
            ? 'hold_os_pressed'
            : (held ? 'release_after_hold_os' : 'short_os_released'),
      );
      if (pressed) {
        onBackHold?.call();
      } else if (!held) {
        onBack?.call();
      }
    }

    _timer = Timer(holdDuration, () {
      if (poll.isActive) {
        unawaited(check(deadline: true));
      } else {
        _onTimer();
      }
    });
    _osPoll = poll = Timer.periodic(interval, (_) => unawaited(check()));
  }

  /// Processes events related to an already-armed back key press.
  ///
  /// Returns `true` if the event was consumed (matching release, repeat, or
  /// duplicate down). Returns `false` for unrelated events, including an
  /// aliased `KeyUpEvent` sharing the same physical key with a different
  /// logical key.
  bool handleHeldKeyEvent(
    KeyEvent event, {
    required String source,
    bool canFireShort = true,
    bool recordAlias = true,
  }) {
    if (event is KeyUpEvent) {
      if (matchesHeldKey(event)) {
        final fired = _holdFired;
        _clearHeldState();
        final decision = fired
            ? 'release_after_hold'
            : (canFireShort ? 'short' : 'ignored_unmounted');
        traceKeyEvent(event, source: source, decision: decision, held: true);
        if (!fired && canFireShort) {
          onBack?.call();
        }
        return true;
      }
      if (_isAliasUp(event)) {
        if (recordAlias) {
          _physicalKeyAliased = true;
          traceKeyEvent(
            event,
            source: source,
            decision: 'ignored_alias_up',
            held: true,
          );
        }
        return false;
      }
      return false;
    }
    if (!isHolding) return false;
    if (event is KeyRepeatEvent && matchesHeldKey(event)) {
      traceKeyEvent(event, source: source, decision: 'repeat', held: true);
      return true;
    }
    if (event is KeyDownEvent && matchesHeldKey(event)) {
      traceKeyEvent(
        event,
        source: source,
        decision: 'ignored_already_held',
        held: true,
      );
      return true;
    }
    return false;
  }

  void _onTimer() {
    _timer = null;
    final physicalKey = _heldPhysicalKey;
    final logicalKey = _heldLogicalKey;
    if (physicalKey == null) return;
    if (!_physicalKeyAliased && !isPhysicalKeyPressed(physicalKey)) {
      _clearHeldState();
      _traceTimer(
        physicalKey: physicalKey,
        logicalKey: logicalKey,
        decision: 'short_unpressed_on_timer',
      );
      onBack?.call();
      return;
    }
    _holdFired = true;
    _traceTimer(
      physicalKey: physicalKey,
      logicalKey: logicalKey,
      decision: 'hold',
    );
    onBackHold?.call();
  }

  void dispose() {
    _clearHeldState();
  }
}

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
    this.isOsKeyPressed,
    this.backHoldDuration = const Duration(milliseconds: 600),
    this.onPrevZone,
    this.onNextZone,
    this.onMenu,
    this.onLeftEdge,
    this.isHeroContext,
    this.platform,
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
  final EvOsKeyQuery? isOsKeyPressed;

  final Duration backHoldDuration;
  final VoidCallback? onPrevZone;
  final VoidCallback? onNextZone;
  final VoidCallback? onMenu;
  final VoidCallback? onLeftEdge;
  final EvHeroContextPredicate? isHeroContext;

  /// Optional platform override for testing platform-specific behavior
  /// (e.g. suppressing stale mouse hover after keyboard focus on Windows).
  final TargetPlatform? platform;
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
  late final EvBackHoldTracker _backTracker = EvBackHoldTracker(
    holdDuration: widget.backHoldDuration,
    isOsKeyPressed: widget.isOsKeyPressed,
    isPhysicalKeyPressed: (key) =>
        HardwareKeyboard.instance.physicalKeysPressed.contains(key),
    onBack: () {
      if (mounted) widget.onBack?.call();
    },
    onBackHold: () {
      if (mounted) widget.onBackHold?.call();
    },
    onTrace: widget.onBackKeyTrace,
  );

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
    _backTracker
      ..holdDuration = widget.backHoldDuration
      ..isOsKeyPressed = widget.isOsKeyPressed
      ..onTrace = widget.onBackKeyTrace;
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
    _backTracker.dispose();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _backKeyHost.dispose();
    _ownedModality?.dispose();
    _ownedHold?.dispose();
    super.dispose();
  }

  KeyEventResult _handleBackKeyEvent(
    KeyEvent event, {
    String source = 'focus',
  }) {
    if (_backTracker.handleHeldKeyEvent(
      event,
      source: source,
      canFireShort: mounted,
      recordAlias: source == 'hardware',
    )) {
      return KeyEventResult.handled;
    }

    if (widget.onBackHold == null) return KeyEventResult.ignored;
    final isBackRaw = EvKeyMapper.isBackKey(
      event.logicalKey,
      isEditingText: false,
    );
    if (widget.shouldIgnoreBackKey?.call() == true) {
      if (isBackRaw) {
        _backTracker.traceKeyEvent(
          event,
          source: source,
          decision: 'ignored_should_ignore',
          held: _backTracker.isHolding,
        );
      }
      return KeyEventResult.ignored;
    }
    final editing = EvKeyMapper.isTextInputFocused();
    if (!EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      if (isBackRaw && editing) {
        _backTracker.traceKeyEvent(
          event,
          source: source,
          decision: 'ignored_editing',
          held: _backTracker.isHolding,
        );
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      if (_fences.dismissTop()) {
        _backTracker.traceKeyEvent(
          event,
          source: source,
          decision: 'dismissed_fence',
          held: _backTracker.isHolding,
        );
        return KeyEventResult.handled;
      }
      if (widget.onBackKeyDownDismiss?.call() == true) {
        _backTracker.traceKeyEvent(
          event,
          source: source,
          decision: 'dismissed_overlay',
          held: _backTracker.isHolding,
        );
        return KeyEventResult.handled;
      }
      _backTracker.arm(event, source: source);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyUpEvent && _backTracker.matchesHeldKey(event)) {
      _hold.handleKeyEvent(event);
      _backTracker.handleHeldKeyEvent(
        event,
        source: 'hardware',
        canFireShort: mounted,
      );
      return true;
    }
    _hold.handleKeyEvent(event);
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      if (EvKeyMapper.isNavigationInputKey(event.logicalKey)) {
        _modality.enterKeyboardMode();
      }
    }
    if (_backTracker.handleHeldKeyEvent(
      event,
      source: 'hardware',
      canFireShort: mounted,
      recordAlias: true,
    )) {
      return true;
    }
    if (!mounted || (widget.onBackHold == null && widget.onBack == null)) {
      return false;
    }
    final isBackRaw = EvKeyMapper.isBackKey(
      event.logicalKey,
      isEditingText: false,
    );
    if (ModalRoute.of(context)?.isCurrent == false) {
      if (isBackRaw) {
        _backTracker.traceKeyEvent(
          event,
          source: 'hardware',
          decision: 'ignored_not_current_route',
          held: _backTracker.isHolding,
        );
      }
      return false;
    }
    if (widget.shouldIgnoreBackKey?.call() == true) {
      if (isBackRaw) {
        _backTracker.traceKeyEvent(
          event,
          source: 'hardware',
          decision: 'ignored_should_ignore',
          held: _backTracker.isHolding,
        );
      }
      return false;
    }
    final editing = EvKeyMapper.isTextInputFocused();
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: editing)) {
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || _backKeyHost.ancestors.contains(primary)) {
        if (widget.onBackHold != null) {
          return _handleBackKeyEvent(event, source: 'hardware') ==
              KeyEventResult.handled;
        }
        if (event is KeyDownEvent) {
          if (_fences.dismissTop()) return true;
          widget.onBack?.call();
          return true;
        }
      }
    } else if (isBackRaw && editing) {
      _backTracker.traceKeyEvent(
        event,
        source: 'hardware',
        decision: 'ignored_editing',
        held: _backTracker.isHolding,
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

  bool _isWindowsPlatform() {
    final override = widget.platform;
    if (override != null) return override == TargetPlatform.windows;
    return PlatformDetection.isWindows;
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

    final content = EvFocusFenceRegistryScope(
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
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: _onPointerHover,
      onPointerMove: _onPointerMove,
      onPointerDown: _onPointerDown,
      child: ListenableBuilder(
        listenable: _modality,
        child: content,
        builder: (_, child) => _EvHoverSuppressor(
          suppressHover: _isWindowsPlatform() && _modality.isKeyboardMode,
          child: child,
        ),
      ),
    );
  }
}

/// Suppresses descendant [MouseRegion] hover hits while keyboard focus
/// navigation is active on Windows, without blocking pointer clicks, drags, or
/// [Listener] hover callbacks (such as player control auto-hide).
class _EvHoverSuppressor extends SingleChildRenderObjectWidget {
  const _EvHoverSuppressor({required this.suppressHover, super.child});

  final bool suppressHover;

  @override
  _RenderEvHoverSuppressor createRenderObject(BuildContext context) =>
      _RenderEvHoverSuppressor(suppressHover: suppressHover);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEvHoverSuppressor renderObject,
  ) {
    renderObject.suppressHover = suppressHover;
  }
}

class _RenderEvHoverSuppressor extends RenderProxyBox {
  _RenderEvHoverSuppressor({required bool suppressHover})
    : _suppressHover = suppressHover;

  bool _suppressHover;

  bool get suppressHover => _suppressHover;

  set suppressHover(bool value) {
    if (_suppressHover == value) return;
    _suppressHover = value;
    // Triggers a frame so RendererBinding runs MouseTracker.updateAllDevices()
    // post-frame and immediately dispatches onExit / onEnter for stationary
    // pointers.
    markNeedsPaint();
  }

  static HitTestEntry<HitTestTarget> _cloneEntry(
    HitTestEntry<HitTestTarget> entry,
  ) {
    if (entry is BoxHitTestEntry) {
      return BoxHitTestEntry(entry.target, entry.localPosition);
    }
    if (entry is SliverHitTestEntry) {
      return SliverHitTestEntry(
        entry.target,
        mainAxisPosition: entry.mainAxisPosition,
        crossAxisPosition: entry.crossAxisPosition,
      );
    }
    return HitTestEntry<HitTestTarget>(entry.target);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (!_suppressHover) {
      return super.hitTestChildren(result, position: position);
    }
    final probe = BoxHitTestResult();
    final hit = super.hitTestChildren(probe, position: position);
    if (!hit) return false;
    var added = false;
    for (final entry in probe.path) {
      if (entry.target is RenderMouseRegion) continue;
      final clone = _cloneEntry(entry);
      final transform = entry.transform;
      if (transform == null || transform.isIdentity()) {
        result.add(clone);
      } else {
        result.addWithOutOfBandPosition(
          rawTransform: transform,
          hitTest: (r) {
            r.add(clone);
            return true;
          },
        );
      }
      added = true;
    }
    return added;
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
