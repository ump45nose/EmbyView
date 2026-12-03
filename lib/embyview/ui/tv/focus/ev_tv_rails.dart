import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// Imperative handle for [EvTvHorizontalRail].
class EvTvHorizontalRailController extends ChangeNotifier {
  int _focusedIndex = 0;
  void Function(int index)? _focusHandler;

  int get focusedIndex => _focusedIndex;
  void focusIndex(int index) => _focusHandler?.call(index);
  void focusRemembered() => _focusHandler?.call(_focusedIndex);
  void _setIndex(int i) { if (_focusedIndex != i) { _focusedIndex = i; notifyListeners(); } }
}

/// Fixed-position horizontal TV rail: focused card stays at left safe-area slot
/// while the track translates underneath, clamping at track ends.
class EvTvHorizontalRail extends StatefulWidget {
  const EvTvHorizontalRail({
    super.key, required this.itemCount, required this.itemExtent, required this.height,
    required this.itemBuilder, this.itemSpacing, this.padding, this.controller,
    this.initialFocusedIndex = 0, this.onFocusedIndexChanged,
    this.onExitLeft, this.onExitRight, this.onExitUp, this.onExitDown,
  });

  final int itemCount, initialFocusedIndex;
  final double itemExtent, height;
  final double? itemSpacing;
  final EdgeInsets? padding;
  final Widget Function(BuildContext, int index, FocusNode node, bool focused) itemBuilder;
  final EvTvHorizontalRailController? controller;
  final ValueChanged<int>? onFocusedIndexChanged;
  final VoidCallback? onExitLeft, onExitRight, onExitUp, onExitDown;

  @override
  State<EvTvHorizontalRail> createState() => _EvTvHorizontalRailState();
}

class _EvTvHorizontalRailState extends State<EvTvHorizontalRail> {
  final ScrollController _scroll = ScrollController();
  final Map<int, FocusNode> _nodes = {};
  final ValueNotifier<int?> _activeIdx = ValueNotifier<int?>(null);
  late int _focusedIndex = _clamp(widget.initialFocusedIndex);
  int _scrollToken = 0;

  int _clamp(int i) => widget.itemCount <= 0 ? 0 : i.clamp(0, widget.itemCount - 1);
  FocusNode _node(int i) => _nodes.putIfAbsent(i, () => FocusNode(debugLabel: 'ev_tv_rail_$i'));
  double _offsetOf(int i) => (i * (widget.itemExtent + (widget.itemSpacing ?? EvTvScale.of(context).dp(32))))
      .clamp(0.0, math.max(0.0, _scroll.position.maxScrollExtent)).toDouble();

  @override void initState() { super.initState(); widget.controller?.._setIndex(_focusedIndex).._focusHandler = _focusItem; }

  @override
  void didUpdateWidget(EvTvHorizontalRail old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      old.controller?._focusHandler = null;
      widget.controller?.._setIndex(_focusedIndex).._focusHandler = _focusItem;
    }
    if (old.itemCount != widget.itemCount) {
      _focusedIndex = _clamp(_focusedIndex);
      for (final k in _nodes.keys.where((i) => i >= widget.itemCount).toList()) { _nodes.remove(k)?.dispose(); }
    }
  }

  void _scrollTo(int index) {
    if (!_scroll.hasClients || !mounted) return;
    final target = _offsetOf(index);
    if ((_scroll.offset - target).abs() < 0.5) return;
    final fast = EvTvHoldScrollScope.maybeOf(context, listen: false)?.isFastScrolling ?? false;
    final token = ++_scrollToken;
    unawaited(_scroll.animateTo(target, duration: fast ? const Duration(milliseconds: 80) : EvDurations.normal, curve: fast ? Curves.linear : EvCurves.out)
        .catchError((Object _) { if (token == _scrollToken && _scroll.hasClients) _scroll.jumpTo(target); }));
  }

  void _focusItem(int index) {
    if (widget.itemCount <= 0 || !mounted) return;
    final next = _clamp(index), n = _node(next);
    if (evTvFocusUsable(n)) { n.requestFocus(); return; }
    if (_scroll.hasClients) _scroll.jumpTo(_offsetOf(next));
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_node(next))) _node(next).requestFocus(); });
  }

  KeyEventResult _handleKey(int i, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.right) { i + 1 < widget.itemCount ? _focusItem(i + 1) : widget.onExitRight?.call(); return KeyEventResult.handled; }
    if (a == EvTvAction.left) { i > 0 ? _focusItem(i - 1) : widget.onExitLeft?.call(); return KeyEventResult.handled; }
    if (a == EvTvAction.up && widget.onExitUp != null) { widget.onExitUp!(); return KeyEventResult.handled; }
    if (a == EvTvAction.down && widget.onExitDown != null) { widget.onExitDown!(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    widget.controller?._focusHandler = null;
    for (final n in _nodes.values) { n.dispose(); }
    _activeIdx.dispose();
    _scroll.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount <= 0) return SizedBox(height: widget.height);
    final scale = EvTvScale.of(context), spacing = widget.itemSpacing ?? scale.dp(32);
    final pad = widget.padding ?? EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(26), scale.safeHorizontal, scale.dp(20));
    return RepaintBoundary(child: SizedBox(height: widget.height, child: ListView.builder(
      controller: _scroll, scrollDirection: Axis.horizontal, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
      scrollCacheExtent: ScrollCacheExtent.pixels(widget.itemExtent + spacing),
      padding: pad,
      itemCount: widget.itemCount,
      itemBuilder: (ctx, i) => Padding(padding: EdgeInsets.only(right: i == widget.itemCount - 1 ? 0 : spacing), child: SizedBox(
        width: widget.itemExtent,
        child: OverflowBox(
          alignment: Alignment.topCenter, minWidth: widget.itemExtent, maxWidth: widget.itemExtent, minHeight: 0, maxHeight: double.infinity,
          child: Focus(skipTraversal: true, onKeyEvent: (_, e) => _handleKey(i, e), onFocusChange: (hasFocus) {
            if (hasFocus) {
              final shouldNotify = _focusedIndex != i || _activeIdx.value != i;
              _focusedIndex = i; widget.controller?._setIndex(i);
              _activeIdx.value = i;
              _scrollTo(i);
              if (shouldNotify) widget.onFocusedIndexChanged?.call(i);
            } else if (_activeIdx.value == i) { _activeIdx.value = null; }
          }, child: widget.itemBuilder(ctx, i, _node(i), _activeIdx.value == i)),
        ),
      )),
    )));
  }
}

/// Imperative handle for [EvTvVerticalRows].
class EvTvVerticalRowsController extends ChangeNotifier {
  int _activeRow = 0;
  void Function(int row)? _focusHandler;

  int get activeRow => _activeRow;
  void focusRow(int index) => _focusHandler?.call(index);
  void focusActiveRow() => _focusHandler?.call(_activeRow);
  void _setActiveRow(int i) { if (_activeRow != i) { _activeRow = i; notifyListeners(); } }
}

/// Vertical TV row switcher keeping the focused row in the upper-middle band.
class EvTvVerticalRows extends StatefulWidget {
  const EvTvVerticalRows({
    super.key, required this.rowCount, required this.rowBuilder, this.controller,
    this.focusedRowAlignment = 0.36, this.topPadding = 0, this.bottomPadding,
    this.rowSpacing, this.onActiveRowChanged, this.onExitTop,
  });

  final int rowCount;
  final Widget Function(BuildContext, int index, bool isActive, bool isAboveActive) rowBuilder;
  final EvTvVerticalRowsController? controller;
  final double focusedRowAlignment, topPadding;
  final double? bottomPadding, rowSpacing;
  final ValueChanged<int>? onActiveRowChanged;
  final VoidCallback? onExitTop;

  @override
  State<EvTvVerticalRows> createState() => _EvTvVerticalRowsState();
}

class _EvTvVerticalRowsState extends State<EvTvVerticalRows> {
  final ScrollController _scroll = ScrollController();
  final List<GlobalKey> _keys = [];
  final List<FocusScopeNode> _scopes = [];
  int _activeRow = 0;

  @override void initState() { super.initState(); _syncRows(); widget.controller?._focusHandler = _focusRow; }
  @override void didUpdateWidget(EvTvVerticalRows old) { super.didUpdateWidget(old); if (old.rowCount != widget.rowCount) _syncRows(); }

  void _syncRows() {
    while (_keys.length < widget.rowCount) { final i = _keys.length; _keys.add(GlobalKey(debugLabel: 'ev_tv_vrow_$i')); _scopes.add(FocusScopeNode(debugLabel: 'ev_tv_vrow_scope_$i')); }
    while (_keys.length > widget.rowCount) { _keys.removeLast(); _scopes.removeLast().dispose(); }
    if (widget.rowCount > 0 && _activeRow >= widget.rowCount) _activeRow = widget.rowCount - 1;
  }

  void _focusRow(int index) {
    if (widget.rowCount <= 0 || !mounted) return;
    final i = index.clamp(0, widget.rowCount - 1);
    if (_scopes[i].canRequestFocus) _scopes[i].requestFocus();
    _activateRow(i);
  }

  void _activateRow(int index) {
    final changed = _activeRow != index;
    if (changed && mounted) setState(() => _activeRow = index);
    widget.controller?._setActiveRow(index);
    if (changed) widget.onActiveRowChanged?.call(index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = mounted && _scroll.hasClients && index < _keys.length ? _keys[index].currentContext : null;
      if (ctx != null) unawaited(Scrollable.ensureVisible(ctx, alignment: index == 0 ? 0.0 : widget.focusedRowAlignment, duration: EvDurations.medium, curve: EvCurves.out));
    });
  }

  @override
  void dispose() {
    widget.controller?._focusHandler = null;
    for (final s in _scopes) { s.dispose(); }
    _scroll.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context), spacing = widget.rowSpacing ?? scale.dp(36);
    return SingleChildScrollView(
      controller: _scroll, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.only(top: widget.topPadding, bottom: widget.bottomPadding ?? scale.dp(240)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < widget.rowCount; i++) Padding(
          key: _keys[i], padding: EdgeInsets.only(bottom: i == widget.rowCount - 1 ? 0 : spacing),
          child: FocusScope(
            node: _scopes[i], onFocusChange: (f) { if (f) _activateRow(i); },
            onKeyEvent: (_, e) {
              final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
              if (a == EvTvAction.up) { i > 0 ? _focusRow(i - 1) : widget.onExitTop?.call(); return KeyEventResult.handled; }
              if (a == EvTvAction.down) { if (i + 1 < widget.rowCount) _focusRow(i + 1); return KeyEventResult.handled; }
              return KeyEventResult.ignored;
            },
            child: widget.rowBuilder(context, i, i == _activeRow, i < _activeRow),
          ),
        ),
      ]),
    );
  }
}
