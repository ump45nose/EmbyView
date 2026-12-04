import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// Horizontal TV focus group that stops at its left/right edges (swallowing
/// `←` on the first item and `→` on the last item) and delegates `↑`/`↓`
/// exits via [onExitUp] / [onExitDown].
class EvTvEdgeStopGroup extends StatefulWidget {
  const EvTvEdgeStopGroup({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.focusNodes,
    this.initialFocusIndex = 0,
    this.autofocus = false,
    this.spacingDu = 12.0,
    this.mainAxisSize = MainAxisSize.min,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.expandItems = false,
    this.onFocusedIndexChanged,
    this.onExitUp,
    this.onExitDown,
    this.onActivity,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, FocusNode focusNode)
      itemBuilder;
  final List<FocusNode>? focusNodes;
  final int initialFocusIndex;
  final bool autofocus;
  final double spacingDu;
  final MainAxisSize mainAxisSize;
  final MainAxisAlignment mainAxisAlignment;
  final CrossAxisAlignment crossAxisAlignment;
  final bool expandItems;
  final ValueChanged<int>? onFocusedIndexChanged;
  final VoidCallback? onExitUp;
  final VoidCallback? onExitDown;
  final VoidCallback? onActivity;

  @override
  State<EvTvEdgeStopGroup> createState() => _EvTvEdgeStopGroupState();
}

class _EvTvEdgeStopGroupState extends State<EvTvEdgeStopGroup> {
  final List<FocusNode> _ownedNodes = [];
  int _focusedIndex = 0;

  @override
  void initState() {
    super.initState();
    _syncNodes();
    if (widget.autofocus && widget.itemCount > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.itemCount <= 0) return;
        final idx = widget.initialFocusIndex.clamp(0, widget.itemCount - 1);
        final node = _nodeAt(idx);
        if (node.canRequestFocus && !node.hasFocus) {
          node.requestFocus();
        }
      });
    }
  }

  @override
  void didUpdateWidget(EvTvEdgeStopGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount ||
        !identical(oldWidget.focusNodes, widget.focusNodes)) {
      _syncNodes();
    }
  }

  void _syncNodes() {
    if (widget.focusNodes != null) {
      for (final n in _ownedNodes) {
        n.dispose();
      }
      _ownedNodes.clear();
      return;
    }
    while (_ownedNodes.length < widget.itemCount) {
      _ownedNodes.add(
        FocusNode(debugLabel: 'ev_tv_edge_stop_${_ownedNodes.length}'),
      );
    }
    while (_ownedNodes.length > widget.itemCount) {
      _ownedNodes.removeLast().dispose();
    }
  }

  FocusNode _nodeAt(int index) =>
      widget.focusNodes != null ? widget.focusNodes![index] : _ownedNodes[index];

  void _moveFocus(int from, int delta) {
    var idx = from + delta;
    while (idx >= 0 && idx < widget.itemCount) {
      final candidate = _nodeAt(idx);
      if (candidate.canRequestFocus) {
        candidate.requestFocus();
        return;
      }
      idx += delta;
    }
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      widget.onActivity?.call();
    }
    final action = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (action == EvTvAction.left) {
      if (index > 0) {
        _moveFocus(index, -1);
      }
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.right) {
      if (index + 1 < widget.itemCount) {
        _moveFocus(index, 1);
      }
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.up && widget.onExitUp != null) {
      widget.onExitUp!();
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.down && widget.onExitDown != null) {
      widget.onExitDown!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    for (final n in _ownedNodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) return const SizedBox.shrink();
    final scale = EvTvScale.of(context);
    final gap = scale.dp(widget.spacingDu);

    final children = <Widget>[];
    for (var i = 0; i < widget.itemCount; i++) {
      if (i > 0 && gap > 0) {
        children.add(SizedBox(width: gap));
      }
      final node = _nodeAt(i);
      Widget item = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (hasFocus) {
          if (hasFocus && _focusedIndex != i) {
            _focusedIndex = i;
            widget.onFocusedIndexChanged?.call(i);
          }
        },
        onKeyEvent: (_, event) => _handleKey(i, event),
        child: widget.itemBuilder(context, i, node),
      );
      if (widget.expandItems) {
        item = Expanded(child: item);
      }
      children.add(item);
    }

    return Row(
      mainAxisSize: widget.expandItems ? MainAxisSize.max : widget.mainAxisSize,
      mainAxisAlignment: widget.mainAxisAlignment,
      crossAxisAlignment: widget.crossAxisAlignment,
      children: children,
    );
  }
}
