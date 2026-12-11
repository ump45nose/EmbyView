import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';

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
/// 4. On close (`dispose`), restores focus to [returnFocusNode] (or whichever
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
        _focusInitialTarget();
        // Re-assert on the next frame in case a Navigator route scope claimed
        // focus during initial mount.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_scope.hasFocus) _focusInitialTarget();
        });
      });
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

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final isEditing = EvKeyMapper.isTextInputFocused();
    if (EvKeyMapper.isBackKey(event.logicalKey, isEditingText: isEditing)) {
      if (event is KeyDownEvent) {
        widget.onDismiss?.call();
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
    _ownedScope?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        EvBackIntent: CallbackAction<EvBackIntent>(
          onInvoke: (_) {
            widget.onDismiss?.call();
            return null;
          },
        ),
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
