import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';

/// Optional predicate telling [EvSpatialTraversalPolicy] whether the current
/// scrollable context is a hero-backdrop page whose top snap differs slightly
/// from plain scrollable pages.
typedef EvHeroContextPredicate = bool Function(BuildContext context);

/// Optional resolver picking the initial focus target when an arrow key is
/// pressed while no leaf control has focus yet.
typedef EvInitialFocusResolver = FocusNode? Function(FocusScopeNode scope);

/// Returns `true` if a directional key [dir] should exit a text field with
/// [value] instead of moving the caret inside it:
/// - `up` / `down`: exits single-line inputs immediately.
/// - `left`: exits only when the text is empty or the collapsed caret is at 0.
/// - `right`: exits only when the text is empty or the collapsed caret is at
///   the end of the text.
bool evShouldExitTextField(
  TextEditingValue value,
  TraversalDirection dir, {
  bool isSingleLine = true,
}) {
  switch (dir) {
    case TraversalDirection.up:
    case TraversalDirection.down:
      return isSingleLine;
    case TraversalDirection.left:
      if (value.text.isEmpty) return true;
      return value.selection.isCollapsed && value.selection.baseOffset <= 0;
    case TraversalDirection.right:
      if (value.text.isEmpty) return true;
      return value.selection.isCollapsed &&
          value.selection.baseOffset >= value.text.length;
  }
}

/// Inspects the active [EditableTextState] for [node], if any.
EditableTextState? evEditableTextStateFor(FocusNode? node) {
  final ctx = node?.context;
  if (ctx == null || !ctx.mounted) return null;
  if (ctx is StatefulElement && ctx.state is EditableTextState) {
    return ctx.state as EditableTextState;
  }
  return ctx.findAncestorStateOfType<EditableTextState>();
}

/// Handles directional exit from an [EvTextField] / [EditableText].
/// Returns [KeyEventResult.handled] when focus moved out of the text field,
/// otherwise [KeyEventResult.ignored] so normal caret movement runs.
KeyEventResult evHandleTextFieldDirectionalKey(
  FocusNode textNode,
  KeyEvent event, {
  required TextEditingValue value,
  bool isSingleLine = true,
  EvHeroContextPredicate? isHeroContext,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  final dir = EvKeyMapper.directionFor(event.logicalKey);
  if (dir == null) return KeyEventResult.ignored;
  if (!evShouldExitTextField(value, dir, isSingleLine: isSingleLine)) {
    return KeyEventResult.ignored;
  }
  final scope = textNode.enclosingScope;
  if (scope == null) return KeyEventResult.ignored;
  final moved = EvSpatialTraversalPolicy.moveFrom(
    textNode,
    scope,
    dir,
    isHeroContext: isHeroContext,
  );
  return moved ? KeyEventResult.handled : KeyEventResult.ignored;
}

/// Shared spatial nearest-neighbor directional traversal policy extracted from
/// `EvShell` and upgraded so vertical movement aligns by column within the
/// nearest row band without skipping intermediate on-screen rows.
class EvSpatialTraversalPolicy extends ReadingOrderTraversalPolicy {
  EvSpatialTraversalPolicy({this.isHeroContext});

  final EvHeroContextPredicate? isHeroContext;

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final scope = currentNode.enclosingScope;
    if (scope == null) return super.inDirection(currentNode, direction);
    return moveFrom(currentNode, scope, direction, isHeroContext: isHeroContext);
  }

  /// Picks the next focusable node inside [scope] starting from [cur] along
  /// [dir], without mutating focus. Exposed for deterministic unit testing.
  static FocusNode? findTarget(
    FocusNode cur,
    FocusScopeNode scope,
    TraversalDirection dir,
  ) {
    final target = _findTarget(cur, scope, dir);
    if (target != null || _enclosingFocusGroup(cur) != null) return target;
    // A top bar button belongs to no group. When everything below is grouped,
    // as in settings, it would otherwise have no way out.
    return _findTarget(cur, scope, dir, enterGroups: true);
  }

  static FocusNode? _findTarget(
    FocusNode cur,
    FocusScopeNode scope,
    TraversalDirection dir, {
    bool enterGroups = false,
  }) {
    final a = cur.rect;
    if (a.isEmpty) return null;
    final ax = a.center.dx;
    final ay = a.center.dy;
    final horiz =
        dir == TraversalDirection.left || dir == TraversalDirection.right;
    final sign =
        (dir == TraversalDirection.right || dir == TraversalDirection.down)
        ? 1.0
        : -1.0;

    final scopeRect = scope.rect;
    final scopeLeft = scopeRect.width > 0 ? scopeRect.left : 0.0;
    final scopeRight = scopeRect.width > 0 ? scopeRect.right : 1440.0;

    if (horiz) {
      FocusNode? best;
      var bestScore = double.infinity;
      for (final n in scope.traversalDescendants) {
        if (n == cur || !n.canRequestFocus || n.skipTraversal) continue;
        final b = n.rect;
        if (b.isEmpty || b.width <= 0 || b.height <= 0) continue;
        final dx = b.center.dx - ax;
        final dy = b.center.dy - ay;
        if (dx * sign <= 1.0 || dy.abs() > math.max(a.height, b.height) * 0.65) {
          continue;
        }
        final score = dx.abs() + dy.abs() * 3.0;
        if (score < bestScore) {
          bestScore = score;
          best = n;
        }
      }
      return best;
    }

    // Vertical movement:
    // 1) Respect sibling EvFocusGroup boundaries (left/right cross between
    //    panels; up/down stay out of sibling groups like a settings sidebar).
    // 2) Exclude horizontally adjacent items that overlap vertically with `cur`
    //    but have no horizontal overlap (prevents a tall card's edgeGap == 0
    //    from jumping sideways into a neighboring column).
    // 3) Prefer candidates intersecting the horizontal viewport over off-screen
    //    items in horizontal carousels.
    // 4) First pick the nearest row among candidates that horizontally overlap
    //    `cur`; only if none overlap horizontally, fall back to all vertical
    //    candidates (e.g. a left-aligned card moving down to a right-aligned
    //    segmented control).
    // 5) Within that nearest row band, pick the most column-aligned candidate.
    final curGroup = _enclosingFocusGroup(cur);
    final inViewport = <({FocusNode node, Rect rect, double edgeGap, double dy, bool overlapsX})>[];
    final offViewport = <({FocusNode node, Rect rect, double edgeGap, double dy, bool overlapsX})>[];

    for (final n in scope.traversalDescendants) {
      if (n == cur || !n.canRequestFocus || n.skipTraversal) continue;
      final nGroup = _enclosingFocusGroup(n);
      if (!enterGroups && nGroup != null && nGroup != curGroup) continue;
      final b = n.rect;
      if (b.isEmpty || b.width <= 0 || b.height <= 0) continue;
      final dy = b.center.dy - ay;
      if (dy * sign <= 1.0 || dy.abs() <= math.min(a.height, b.height) * 0.45) {
        continue;
      }
      final overlapsX = b.left <= a.right && b.right >= a.left;
      if (!overlapsX) {
        if (dir == TraversalDirection.down && b.top < a.bottom - 1.0) continue;
        if (dir == TraversalDirection.up && b.bottom > a.top + 1.0) continue;
      }
      final edgeGap = dir == TraversalDirection.down
          ? math.max(0.0, b.top - a.bottom)
          : math.max(0.0, a.top - b.bottom);
      final entry = (
        node: n,
        rect: b,
        edgeGap: edgeGap,
        dy: dy.abs(),
        overlapsX: overlapsX,
      );
      final visibleHoriz = b.right > scopeLeft && b.left < scopeRight;
      if (visibleHoriz) {
        inViewport.add(entry);
      } else {
        offViewport.add(entry);
      }
    }

    final viewportPool = inViewport.isNotEmpty ? inViewport : offViewport;
    if (viewportPool.isEmpty) return null;

    final overlappingPool = viewportPool.where((c) => c.overlapsX).toList();
    final pool = overlappingPool.isNotEmpty ? overlappingPool : viewportPool;

    var nearest = pool.first;
    for (final c in pool.skip(1)) {
      if (c.edgeGap < nearest.edgeGap - 1.0 ||
          ((c.edgeGap - nearest.edgeGap).abs() <= 1.0 && c.dy < nearest.dy)) {
        nearest = c;
      }
    }

    final refRect = nearest.rect;
    final band = pool.where((c) {
      final b = c.rect;
      final overlapY =
          math.min(b.bottom, refRect.bottom) - math.max(b.top, refRect.top);
      final minH = math.min(b.height, refRect.height);
      final maxH = math.max(b.height, refRect.height);
      if (overlapY > minH * 0.35) return true;
      return (b.center.dy - refRect.center.dy).abs() <= maxH * 0.5;
    });

    FocusNode? best;
    var bestOverlapsX = false;
    var bestDx = double.infinity;
    var bestDy = double.infinity;

    for (final c in band) {
      final b = c.rect;
      final dx = (b.center.dx - ax).abs();
      final better =
          best == null ||
          (c.overlapsX && !bestOverlapsX) ||
          (c.overlapsX == bestOverlapsX &&
              (dx < bestDx - 0.5 ||
                  ((dx - bestDx).abs() <= 0.5 && c.dy < bestDy)));
      if (better) {
        best = c.node;
        bestOverlapsX = c.overlapsX;
        bestDx = dx;
        bestDy = c.dy;
      }
    }
    return best;
  }

  static Element? _enclosingFocusGroup(FocusNode node) {
    final ctx = node.context;
    if (ctx == null || !ctx.mounted) return null;
    Element? found;
    ctx.visitAncestorElements((el) {
      if (el.widget is EvFocusGroup) {
        found = el;
        return false;
      }
      return true;
    });
    return found;
  }

  static bool moveFrom(
    FocusNode cur,
    FocusScopeNode scope,
    TraversalDirection dir, {
    EvHeroContextPredicate? isHeroContext,
  }) {
    final best = findTarget(cur, scope, dir);
    if (best == null) return false;
    best.requestFocus();
    final horiz =
        dir == TraversalDirection.left || dir == TraversalDirection.right;
    if (!horiz && best.context != null && best.context!.mounted) {
      _scrollVerticallyForFocus(
        best,
        best.rect,
        scope.rect,
        dir,
        isHeroContext: isHeroContext,
      );
    }
    return true;
  }

  static ScrollableState? _findVerticalScrollable(BuildContext context) {
    ScrollableState? found;
    context.visitAncestorElements((el) {
      if (el is StatefulElement && el.state is ScrollableState) {
        final s = el.state as ScrollableState;
        if (s.widget.axisDirection == AxisDirection.down ||
            s.widget.axisDirection == AxisDirection.up) {
          found = s;
          return false;
        }
      }
      return true;
    });
    return found;
  }

  static void _scrollVerticallyForFocus(
    FocusNode node,
    Rect targetRect,
    Rect scopeRect,
    TraversalDirection dir, {
    EvHeroContextPredicate? isHeroContext,
  }) {
    final context = node.context!;
    final vScroll = _findVerticalScrollable(context);
    if (vScroll != null) {
      final pos = vScroll.position;
      // A scroll still running from the last key press would carry the new
      // target off screen after it was judged visible.
      if (pos.isScrollingNotifier.value) pos.jumpTo(pos.pixels);
      final vh = pos.hasViewportDimension && pos.viewportDimension > 0
          ? pos.viewportDimension
          : (scopeRect.height > 0 ? scopeRect.height : 900.0);
      final scrollPixels = pos.pixels;
      // Focus rects are in screen units; a scaled TV canvas scrolls in its own.
      final box = vScroll.context.findRenderObject();
      final unit = box is RenderBox && box.hasSize
          ? (box.globalToLocal(const Offset(0, 1)) - box.globalToLocal(Offset.zero)).dy
          : 1.0;
      final topInViewport = (targetRect.top - scopeRect.top) * unit;
      final bottomInViewport = (targetRect.bottom - scopeRect.top) * unit;
      final topInDoc = scrollPixels + topInViewport;
      final isHeroPage = isHeroContext?.call(context) ?? false;

      if (dir == TraversalDirection.up &&
          scrollPixels > 0.5 &&
          topInDoc < vh &&
          (isHeroPage || topInDoc + targetRect.height * unit <= vh)) {
        try {
          unawaited(
            pos.animateTo(
              0.0,
              duration: EvDurations.normal,
              curve: EvCurves.out,
            ),
          );
        } catch (_) {}
        return;
      }
      if (scrollPixels < vh * 0.25 &&
          topInViewport >= 0 &&
          topInViewport < vh &&
          ((isHeroPage && scrollPixels <= 0.5) || bottomInViewport <= vh)) {
        return;
      }
    }
    reveal(node);
  }

  /// Scrolls [node] to the middle of the page, again if another scroll cut in.
  static void reveal(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted) return;
    final vScroll = _findVerticalScrollable(context);
    try {
      unawaited(
        _reveal(context).then((_) {
          if (_leftOffScreen(node, vScroll)) return _reveal(node.context!);
        }),
      );
    } catch (_) {}
  }

  static Future<void> _reveal(BuildContext context) => Scrollable.ensureVisible(
    context,
    alignment: 0.5,
    duration: EvDurations.normal,
    curve: EvCurves.out,
  );

  /// Whether another scroll interrupted the reveal while [node] kept focus.
  static bool _leftOffScreen(FocusNode node, ScrollableState? vScroll) {
    final context = node.context;
    if (vScroll == null || !vScroll.mounted || !node.hasPrimaryFocus) return false;
    if (context == null || !context.mounted) return false;
    if (EvFocusModality.maybeControllerOf(context, listen: false)?.value != true) {
      return false;
    }
    final box = vScroll.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final view = box.localToGlobal(Offset.zero) & box.size;
    return node.rect.center.dy < view.top || node.rect.center.dy > view.bottom;
  }
}

/// [Action] handling [DirectionalFocusIntent] via [EvSpatialTraversalPolicy],
/// with first-focus fallback and single-line text-field exit support.
class EvSpatialFocusAction extends Action<DirectionalFocusIntent> {
  EvSpatialFocusAction({
    this.fallbackScope,
    this.initialFocusResolver,
    this.isHeroContext,
    this.onLeftEdge,
  });

  final FocusScopeNode? fallbackScope;
  final EvInitialFocusResolver? initialFocusResolver;
  final EvHeroContextPredicate? isHeroContext;
  final VoidCallback? onLeftEdge;

  @override
  bool isEnabled(DirectionalFocusIntent intent) {
    final primary = FocusManager.instance.primaryFocus;
    final editable = evEditableTextStateFor(primary);
    if (editable != null) {
      return evShouldExitTextField(
        editable.textEditingValue,
        intent.direction,
        isSingleLine: editable.widget.maxLines == 1,
      );
    }
    return true;
  }

  static FocusNode? defaultInitialTarget(FocusScopeNode scope) {
    for (final n in scope.traversalDescendants) {
      if (!n.canRequestFocus || n.skipTraversal) continue;
      final r = n.rect;
      if (r.isEmpty || r.width <= 0 || r.height <= 0) continue;
      return n;
    }
    return null;
  }

  @override
  void invoke(DirectionalFocusIntent intent) {
    final p = FocusManager.instance.primaryFocus;
    final rootScope = fallbackScope ?? FocusManager.instance.rootScope;
    if (p == null || p == rootScope || p is FocusScopeNode) {
      final scope = p is FocusScopeNode ? p : rootScope;
      final target =
          initialFocusResolver?.call(scope) ?? defaultInitialTarget(scope);
      if (target != null) {
        target.requestFocus();
      } else if (intent.direction == TraversalDirection.left) {
        onLeftEdge?.call();
      }
      return;
    }
    final moved = EvSpatialTraversalPolicy.moveFrom(
      p,
      p.enclosingScope ?? rootScope,
      intent.direction,
      isHeroContext: isHeroContext,
    );
    if (!moved && intent.direction == TraversalDirection.left) {
      onLeftEdge?.call();
    }
  }
}

/// Structural focus grouping wrapper (row / column / panel) so pages express
/// layout hierarchy using [EvSpatialTraversalPolicy] instead of hand-coding
/// left/right jump tables.
class EvFocusGroup extends StatelessWidget {
  const EvFocusGroup({
    super.key,
    this.descendantsAreFocusable = true,
    this.descendantsAreTraversable = true,
    this.isHeroContext,
    required this.child,
  });

  final bool descendantsAreFocusable;
  final bool descendantsAreTraversable;
  final EvHeroContextPredicate? isHeroContext;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: EvSpatialTraversalPolicy(isHeroContext: isHeroContext),
      descendantsAreFocusable: descendantsAreFocusable,
      descendantsAreTraversable: descendantsAreTraversable,
      child: child,
    );
  }
}
