import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';

/// Shared stack of currently open [EvFocusFence] overlays under an [EvFocusRoot].
///
/// Every mounted [EvFocusFence] automatically registers itself here on mount and
/// stays registered until it is fully unmounted (including through any closing
/// animation until the overlay exits and focus is restored). While any fence is
/// on the stack, host left-edge / zone-switch shortcuts stay blocked and Back /
/// Esc is consumed by the top fence without leaking to lower layers or popping
/// the underlying page.
class EvFocusFenceRegistry {
  final List<({Object token, VoidCallback? onDismiss})> _stack = [];

  bool get hasActiveFence => _stack.isNotEmpty;

  bool isTop(Object token) =>
      _stack.isNotEmpty && identical(_stack.last.token, token);

  void register(Object token, VoidCallback? onDismiss) {
    final idx = _stack.indexWhere((e) => identical(e.token, token));
    if (idx >= 0) {
      _stack[idx] = (token: token, onDismiss: onDismiss);
      return;
    }
    _stack.add((token: token, onDismiss: onDismiss));
  }

  void unregister(Object token) {
    _stack.removeWhere((e) => identical(e.token, token));
  }

  /// Dismisses the topmost active fence, if any. Returns `true` if a fence was
  /// active (consuming the Back action even if its [onDismiss] is null).
  bool dismissTop() {
    if (_stack.isEmpty) return false;
    final top = _stack.last;
    top.onDismiss?.call();
    return true;
  }

  static EvFocusFenceRegistry? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<EvFocusFenceRegistryScope>()
      ?.registry;
}

/// Inherited scope exposing an [EvFocusFenceRegistry] to descendant [EvFocusFence]s.
class EvFocusFenceRegistryScope extends InheritedWidget {
  const EvFocusFenceRegistryScope({
    super.key,
    required this.registry,
    required super.child,
  });

  final EvFocusFenceRegistry registry;

  @override
  bool updateShouldNotify(EvFocusFenceRegistryScope oldWidget) =>
      !identical(registry, oldWidget.registry);
}

/// Marks a descendant control inside an [EvFocusFence] as the currently
/// selected initial focus target when [EvFocusFence.initialFocusNode] is not
/// explicitly provided.
class EvFocusFenceSelected extends StatelessWidget {
  const EvFocusFenceSelected({
    super.key,
    this.selected = true,
    required this.child,
  });

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Modal / popover focus fence implementing the unified overlay focus rules:
/// 1. On open, automatically focuses [initialFocusNode], or the first
///    descendant marked as selected (via [EvFocusFenceSelected] or
///    `Semantics(selected: true)`), or falls back to the first focusable child.
/// 2. Traps directional keys (`↑↓←→`) inside the fence so pressing an arrow
///    at any edge never leaks focus outside (and never opens the left rail).
/// 3. Intercepts Back / Esc (`Escape` / `goBack` / `gameButtonB`) to invoke
///    [onDismiss].
/// 4. Stays active and registered in [EvFocusFenceRegistry] from mount until
///    actual unmount (`dispose`), covering the entire closing animation so keys
///    cannot leak to underlying layers or the host before focus is restored.
/// 5. On close (`dispose`), restores focus to [returnFocusNode] (or whichever
///    control held focus immediately before the fence opened).
class EvFocusFence extends StatefulWidget {
  const EvFocusFence({
    super.key,
    this.onDismiss,
    this.initialFocusNode,
    this.returnFocusNode,
    this.scopeNode,
    this.autofocus = true,
    this.trapDirections = true,
    this.debugLabel,
    required this.child,
  });

  final VoidCallback? onDismiss;
  final FocusNode? initialFocusNode;
  final FocusNode? returnFocusNode;
  final FocusScopeNode? scopeNode;
  final bool autofocus;
  final bool trapDirections;
  final String? debugLabel;
  final Widget child;

  @override
  State<EvFocusFence> createState() => _EvFocusFenceState();
}

class _EvFocusFenceState extends State<EvFocusFence> {
  final Object _registryToken = Object();
  EvFocusFenceRegistry? _registry;
  FocusScopeNode? _ownedScope;
  FocusNode? _previousFocus;
  bool _restored = false;

  FocusScopeNode get _scope =>
      widget.scopeNode ??
      (_ownedScope ??= FocusScopeNode(
        debugLabel: widget.debugLabel ?? 'ev_focus_fence',
      ));

  @override
  void initState() {
    super.initState();
    final primary = FocusManager.instance.primaryFocus;
    _previousFocus =
        widget.returnFocusNode ??
        (primary != null && primary != FocusManager.instance.rootScope
            ? primary
            : null);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_registry != null && !_registry!.isTop(_registryToken)) return;
        _focusInitialTarget();
        // Re-assert on the next frame in case a Navigator route scope claimed
        // focus during initial mount.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !_scope.hasFocus &&
              (_registry == null || _registry!.isTop(_registryToken))) {
            _focusInitialTarget();
          }
        });
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = EvFocusFenceRegistry.maybeOf(context);
    if (!identical(next, _registry)) {
      _registry?.unregister(_registryToken);
      _registry = next;
      _registry?.register(_registryToken, widget.onDismiss);
    }
  }

  @override
  void didUpdateWidget(EvFocusFence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scopeNode == null && widget.scopeNode != null) {
      _ownedScope?.dispose();
      _ownedScope = null;
    }
    if (widget.returnFocusNode != null) {
      _previousFocus = widget.returnFocusNode;
    }
    if (oldWidget.onDismiss != widget.onDismiss) {
      _registry?.register(_registryToken, widget.onDismiss);
    }
    if (!oldWidget.autofocus && widget.autofocus && !_scope.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_scope.hasFocus &&
            (_registry == null || _registry!.isTop(_registryToken))) {
          _focusInitialTarget();
        }
      });
    }
  }

  static bool _isMarkedSelected(FocusNode node) {
    final ctx = node.context;
    if (ctx == null) return false;
    final marker = ctx.findAncestorWidgetOfExactType<EvFocusFenceSelected>();
    if (marker != null && marker.selected) return true;
    final sem = ctx.findAncestorWidgetOfExactType<Semantics>();
    if (sem != null && sem.properties.selected == true) return true;
    return false;
  }

  FocusNode? _resolveInitialTarget() {
    final explicit = widget.initialFocusNode;
    if (explicit != null && explicit.canRequestFocus) {
      return explicit;
    }
    FocusNode? firstFocusable;
    for (final n in _scope.traversalDescendants) {
      if (!n.canRequestFocus || n.skipTraversal) continue;
      firstFocusable ??= n;
      if (_isMarkedSelected(n)) return n;
    }
    return firstFocusable;
  }

  void _focusInitialTarget() {
    if (!mounted) return;
    final target = _resolveInitialTarget();
    if (target != null) {
      _scope.requestFocus(target);
    } else if (_scope.canRequestFocus) {
      _scope.requestFocus();
    }
  }

  void _restorePreviousFocus() {
    if (_restored) return;
    _restored = true;
    final target = _previousFocus;
    if (target == null) return;
    final ctx = target.context;
    if (target.canRequestFocus && ctx != null && ctx.mounted) {
      target.requestFocus();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nextCtx = target.context;
        if (target.canRequestFocus && nextCtx != null && nextCtx.mounted) {
          target.requestFocus();
        }
      });
    }
  }

  void _dismiss() {
    if (_registry != null) {
      _registry!.dismissTop();
    } else {
      widget.onDismiss?.call();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final isEditing = EvKeyMapper.isTextInputFocused();
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: isEditing)) {
      if (event is KeyDownEvent) {
        _dismiss();
      }
      return KeyEventResult.handled;
    }
    if (!widget.trapDirections) return KeyEventResult.ignored;

    final dir = EvKeyMapper.directionFor(event.logicalKey);
    if (dir == null) return KeyEventResult.ignored;

    final primary = FocusManager.instance.primaryFocus;
    final editable = evEditableTextStateFor(primary);
    if (editable != null &&
        !evShouldExitTextField(
          editable.textEditingValue,
          dir,
          isSingleLine: editable.widget.maxLines == 1,
        )) {
      return KeyEventResult.ignored;
    }

    if (primary == null || primary == _scope || !primary.ancestors.contains(_scope)) {
      _focusInitialTarget();
    } else {
      EvSpatialTraversalPolicy.moveFrom(primary, _scope, dir);
    }
    // Always consume directional keys at fence boundaries so focus never leaks
    // outside (e.g. pressing Left at the left edge never opens the left rail).
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _restorePreviousFocus();
    _registry?.unregister(_registryToken);
    _registry = null;
    _ownedScope?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        EvBackIntent: CallbackAction<EvBackIntent>(
          onInvoke: (_) {
            _dismiss();
            return null;
          },
        ),
        EvPrevZoneIntent: CallbackAction<EvPrevZoneIntent>(onInvoke: (_) => null),
        EvNextZoneIntent: CallbackAction<EvNextZoneIntent>(onInvoke: (_) => null),
        DirectionalFocusIntent: _EvFenceDirectionalAction(this),
      },
      child: FocusScope(
        node: _scope,
        autofocus: widget.autofocus,
        onKeyEvent: _handleKeyEvent,
        child: FocusTraversalGroup(
          policy: EvSpatialTraversalPolicy(),
          child: widget.child,
        ),
      ),
    );
  }
}

class _EvFenceDirectionalAction extends Action<DirectionalFocusIntent> {
  _EvFenceDirectionalAction(this.state);
  final _EvFocusFenceState state;

  @override
  bool isEnabled(DirectionalFocusIntent intent) {
    if (!state.widget.trapDirections) return false;
    final editable = evEditableTextStateFor(FocusManager.instance.primaryFocus);
    if (editable != null) {
      return evShouldExitTextField(
        editable.textEditingValue,
        intent.direction,
        isSingleLine: editable.widget.maxLines == 1,
      );
    }
    return true;
  }

  @override
  void invoke(DirectionalFocusIntent intent) {
    final primary = FocusManager.instance.primaryFocus;
    final scope = state._scope;
    if (primary == null ||
        primary == scope ||
        !primary.ancestors.contains(scope)) {
      state._focusInitialTarget();
      return;
    }
    EvSpatialTraversalPolicy.moveFrom(primary, scope, intent.direction);
  }
}
