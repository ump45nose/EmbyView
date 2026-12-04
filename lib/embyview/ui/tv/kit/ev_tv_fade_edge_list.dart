import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// Imperative controller for [EvTvFadeEdgeList].
class EvTvFadeEdgeListController {
  void Function(int index)? _focusHandler;

  void focusIndex(int index) => _focusHandler?.call(index);
}

/// Horizontal scrollable TV list with directional edge-fade [ShaderMask]
/// matching `.prail.fade-l` / `.prail.fade-r` in tv4.
///
/// The linear fade appears only on edges that still have scrollable overflow,
/// and focusing any item automatically scrolls it completely into the viewport.
class EvTvFadeEdgeList extends StatefulWidget {
  const EvTvFadeEdgeList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.itemExtent,
    this.height,
    this.spacingDu = 16.0,
    this.fadeWidthDu = 48.0,
    this.padding,
    this.scrollController,
    this.controller,
    this.initialFocusIndex = 0,
    this.autofocus = false,
    this.onFocusedIndexChanged,
    this.onExitUp,
    this.onExitDown,
    this.onActivity,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, FocusNode focusNode)
      itemBuilder;
  final double? itemExtent;
  final double? height;
  final double spacingDu;
  final double fadeWidthDu;
  final EdgeInsets? padding;
  final ScrollController? scrollController;
  final EvTvFadeEdgeListController? controller;
  final int initialFocusIndex;
  final bool autofocus;
  final ValueChanged<int>? onFocusedIndexChanged;
  final VoidCallback? onExitUp;
  final VoidCallback? onExitDown;
  final VoidCallback? onActivity;

  @override
  State<EvTvFadeEdgeList> createState() => EvTvFadeEdgeListState();
}

class EvTvFadeEdgeListState extends State<EvTvFadeEdgeList> {
  late ScrollController _scroll = widget.scrollController ?? ScrollController();
  final Map<int, FocusNode> _nodes = {};
  bool _fadeLeft = false;
  bool _fadeRight = false;
  int _scrollToken = 0;

  bool get showLeftFade => _fadeLeft;
  bool get showRightFade => _fadeRight;

  FocusNode _nodeAt(int index) =>
      _nodes.putIfAbsent(index, () => FocusNode(debugLabel: 'ev_tv_fade_$index'));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncFade);
    widget.controller?._focusHandler = focusIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncFade();
      if (widget.autofocus && widget.itemCount > 0) {
        focusIndex(widget.initialFocusIndex);
      }
    });
  }

  @override
  void didUpdateWidget(EvTvFadeEdgeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      _scroll.removeListener(_syncFade);
      if (oldWidget.scrollController == null) {
        _scroll.dispose();
      }
      _scroll = widget.scrollController ?? ScrollController();
      _scroll.addListener(_syncFade);
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?._focusHandler = null;
      widget.controller?._focusHandler = focusIndex;
    }
    if (oldWidget.itemCount != widget.itemCount) {
      for (final k in _nodes.keys.where((i) => i >= widget.itemCount).toList()) {
        _nodes.remove(k)?.dispose();
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFade();
    });
  }

  void _syncFade() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!pos.hasContentDimensions) return;
    final left = pos.pixels > 1.0;
    final right = (pos.maxScrollExtent - pos.pixels) > 1.0;
    if (left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
  }

  double _targetOffsetForExtent(int index, EvTvScale scale) {
    final pos = _scroll.position;
    final pad = widget.padding ?? EdgeInsets.zero;
    final spacing = scale.dp(widget.spacingDu);
    final fadePx = scale.dp(widget.fadeWidthDu);
    final extent = widget.itemExtent!;
    final itemStart = pad.left + index * (extent + spacing);
    final itemEnd = itemStart + extent;
    final viewStart = pos.pixels;
    final viewEnd = pos.pixels + pos.viewportDimension;

    final leftMargin = index > 0 ? fadePx : 0.0;
    final rightMargin = index + 1 < widget.itemCount ? fadePx : 0.0;

    double target = pos.pixels;
    if (itemStart < viewStart + leftMargin) {
      target = itemStart - leftMargin;
    } else if (itemEnd > viewEnd - rightMargin) {
      target = itemEnd - pos.viewportDimension + rightMargin;
    }
    return target.clamp(0.0, math.max(0.0, pos.maxScrollExtent)).toDouble();
  }

  void _animateScrollTo(double target) {
    if (!_scroll.hasClients || !mounted) return;
    if ((_scroll.offset - target).abs() < 0.5) return;
    final token = ++_scrollToken;
    unawaited(
      _scroll
          .animateTo(target, duration: EvDurations.fast, curve: EvCurves.out)
          .catchError((Object _) {
            if (token == _scrollToken && _scroll.hasClients) {
              _scroll.jumpTo(target);
            }
          }),
    );
  }

  void _ensureVisible(int index) {
    if (!mounted || !_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      return;
    }
    final scale = EvTvScale.of(context);
    if (widget.itemExtent != null) {
      _animateScrollTo(_targetOffsetForExtent(index, scale));
      return;
    }
    final nodeCtx = _nodes[index]?.context;
    final ro = nodeCtx?.findRenderObject();
    if (ro == null || !ro.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(ro);
    if (viewport == null) return;
    final pos = _scroll.position;
    final revealStart = viewport.getOffsetToReveal(ro, 0.0).offset;
    final revealEnd = viewport.getOffsetToReveal(ro, 1.0).offset;
    final fadePx = scale.dp(widget.fadeWidthDu);
    final leftMargin = index > 0 ? fadePx : 0.0;
    final rightMargin = index + 1 < widget.itemCount ? fadePx : 0.0;

    double target = pos.pixels;
    if (revealStart - leftMargin < pos.pixels) {
      target = revealStart - leftMargin;
    } else if (revealEnd + rightMargin > pos.pixels) {
      target = revealEnd + rightMargin;
    }
    target = target.clamp(0.0, math.max(0.0, pos.maxScrollExtent)).toDouble();
    _animateScrollTo(target);
  }

  void focusIndex(int index) {
    if (widget.itemCount <= 0 || !mounted) return;
    final clamped = index.clamp(0, widget.itemCount - 1);
    final node = _nodeAt(clamped);
    if (evTvFocusUsable(node)) {
      node.requestFocus();
      _ensureVisible(clamped);
      return;
    }
    if (widget.itemExtent != null &&
        _scroll.hasClients &&
        _scroll.position.hasContentDimensions) {
      _scroll.jumpTo(_targetOffsetForExtent(clamped, EvTvScale.of(context)));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetNode = _nodeAt(clamped);
      if (evTvFocusUsable(targetNode)) {
        targetNode.requestFocus();
        _ensureVisible(clamped);
      }
    });
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      widget.onActivity?.call();
    }
    final action = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (action == EvTvAction.left) {
      if (index > 0) focusIndex(index - 1);
      return KeyEventResult.handled;
    }
    if (action == EvTvAction.right) {
      if (index + 1 < widget.itemCount) focusIndex(index + 1);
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

  Widget _wrapItem(BuildContext context, int index, double spacing) {
    final node = _nodeAt(index);
    Widget child = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (hasFocus) {
        if (hasFocus) {
          widget.onFocusedIndexChanged?.call(index);
          _ensureVisible(index);
        }
      },
      onKeyEvent: (_, event) => _handleKey(index, event),
      child: widget.itemBuilder(context, index, node),
    );
    if (widget.itemExtent != null) {
      child = SizedBox(width: widget.itemExtent, child: child);
    }
    if (index + 1 < widget.itemCount && spacing > 0) {
      child = Padding(padding: EdgeInsets.only(right: spacing), child: child);
    }
    return child;
  }

  @override
  void dispose() {
    widget.controller?._focusHandler = null;
    _scroll.removeListener(_syncFade);
    if (widget.scrollController == null) {
      _scroll.dispose();
    }
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) {
      return SizedBox(height: widget.height);
    }
    final scale = EvTvScale.of(context);
    final spacing = scale.dp(widget.spacingDu);
    final fadePx = scale.dp(widget.fadeWidthDu);
    final pad = widget.padding ?? EdgeInsets.zero;

    Widget scrollable;
    if (widget.itemExtent != null) {
      scrollable = ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: pad,
        itemCount: widget.itemCount,
        itemBuilder: (ctx, i) => _wrapItem(ctx, i, spacing),
      );
    } else {
      scrollable = SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: pad,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.itemCount; i++)
              _wrapItem(context, i, spacing),
          ],
        ),
      );
    }

    Widget body = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _syncFade();
        return false;
      },
      child: scrollable,
    );

    if (_fadeLeft || _fadeRight) {
      body = ShaderMask(
        key: const Key('ev_tv_fade_edge_mask'),
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final w = bounds.width;
          final stop = w > 0 ? (fadePx / w).clamp(0.0, 0.45) : 0.0;
          return LinearGradient(
            colors: [
              _fadeLeft ? const Color(0x00000000) : const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              const Color(0xFFFFFFFF),
              _fadeRight ? const Color(0x00000000) : const Color(0xFFFFFFFF),
            ],
            stops: [
              0.0,
              _fadeLeft ? stop : 0.0,
              _fadeRight ? (1.0 - stop) : 1.0,
              1.0,
            ],
          ).createShader(bounds);
        },
        child: body,
      );
    }

    if (widget.height != null) {
      return SizedBox(height: widget.height, child: body);
    }
    return body;
  }
}
