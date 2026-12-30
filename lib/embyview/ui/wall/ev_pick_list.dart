import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// The wall's titles as a plain list for picking quickly: ↑↓ choose, Enter
/// plays, Delete marks and moves on, Esc closes. One focus node drives the
/// whole list, since a wall may hold ten thousand titles.
class EvPickList extends StatefulWidget {
  const EvPickList({
    super.key,
    required this.source,
    required this.initialIndex,
    this.playingId,
    required this.onPlay,
    required this.onOpen,
    required this.onClose,
  });

  /// The wall being listed; pages are read through [WallLogic.share].
  final WallLogic source;
  final int initialIndex;

  /// The title on screen, when the list is opened over the player.
  final String? playingId;
  final void Function(MediaCard card, PlayTarget target, int index) onPlay;

  /// Collections have nothing to play and open instead.
  final ValueChanged<MediaCard> onOpen;
  final VoidCallback onClose;

  @override
  State<EvPickList> createState() => EvPickListState();
}

/// Slides the pick list in from the right edge and back out.
class EvPickListPresence extends StatelessWidget {
  const EvPickListPresence({super.key, required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      ignoring: child == null,
      child: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 240),
        reverseDuration: still ? Duration.zero : const Duration(milliseconds: 160),
        switchInCurve: EvCurves.out,
        switchOutCurve: EvCurves.soft,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(begin: const Offset(0.12, 0), end: Offset.zero).animate(animation),
            child: child,
          ),
        ),
        child: child,
      ),
    );
  }
}

class EvPickListState extends State<EvPickList> {
  late final WallLogic _logic = widget.source.share();
  late int _selected = widget.initialIndex.clamp(0, math.max(0, _total - 1));
  final _focus = FocusNode(debugLabel: 'ev_pick_list');
  final _fence = Object();
  final _scroll = ScrollController();
  EvFocusFenceRegistry? _fences;
  double _rowHeight = 0;
  bool _placed = false;

  int get _total => _logic.state.info?.total ?? 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rowHeight = EvScale.of(context).rem(2.875);
    // Behind the player or another page the list keeps its place but must not
    // hold Back or the keyboard.
    final fences = TickerMode.valuesOf(context).enabled ? EvFocusFenceRegistry.maybeOf(context) : null;
    final shown = TickerMode.valuesOf(context).enabled;
    if (!identical(fences, _fences)) {
      _fences?.unregister(_fence);
      _fences = fences?..register(_fence, widget.onClose);
    }
    if (shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focus.requestFocus();
        if (!_placed) _reveal(center: true);
        _placed = true;
      });
    }
  }

  @override
  void dispose() {
    _fences?.unregister(_fence);
    _focus.dispose();
    _scroll.dispose();
    _logic.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (_total == 0) return;
    final next = index.clamp(0, _total - 1);
    if (next == _selected) return;
    setState(() => _selected = next);
    _reveal();
  }

  void _reveal({bool center = false}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final view = position.viewportDimension, top = _selected * _rowHeight;
    final target = center
        ? top - (view - _rowHeight) / 2
        : math.min(top, math.max(position.pixels, top + _rowHeight - view));
    final to = target.clamp(0.0, position.maxScrollExtent);
    if (to != position.pixels) _scroll.jumpTo(to);
  }

  void _activate(int index) {
    final card = _logic.cardAt(index);
    if (card == null) {
      final page = index ~/ _logic.pageSize;
      if (_logic.state.pageErrors.containsKey(page)) unawaited(_logic.retryPage(page));
      return;
    }
    _select(index);
    final marks = evDeletionMarksOf(context);
    final target = _logic.playTargetAt(index, skip: marks?.isMarked);
    if (target == null) {
      widget.onOpen(card);
    } else {
      widget.onPlay(card, target, index);
    }
  }

  /// Marks the chosen title and steps to the next one, so a run of titles
  /// takes one key each. Taking a mark back stays on the title.
  void markSelected() {
    final card = _logic.cardAt(_selected);
    if (card == null || !evCanDelete(context, card)) return;
    final marking = !evDeletionMarksOf(context)!.isMarked(card);
    evToggleDeletion(context, card);
    if (marking) _select(_selected + 1);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed || keyboard.isControlPressed || keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey, first = event is KeyDownEvent;
    // Backspace means Back elsewhere; in a list of files it deletes.
    if (EvKeyMapper.isBackKey(key) && key != LogicalKeyboardKey.backspace) {
      if (first) widget.onClose();
      return KeyEventResult.handled;
    }
    if (EvKeyMapper.isActivateKey(key)) {
      if (first) _activate(_selected);
      return KeyEventResult.handled;
    }
    final page = _scroll.hasClients && _rowHeight > 0
        ? math.max(1, _scroll.position.viewportDimension ~/ _rowHeight - 1)
        : 10;
    switch (key) {
      case LogicalKeyboardKey.delete ||
          LogicalKeyboardKey.backspace ||
          LogicalKeyboardKey.contextMenu ||
          LogicalKeyboardKey.gameButtonY:
        // Holding the key must not sweep through the list.
        if (first) markSelected();
      case LogicalKeyboardKey.home:
        _select(0);
      case LogicalKeyboardKey.end:
        _select(_total - 1);
      case LogicalKeyboardKey.pageUp:
        _select(_selected - page);
      case LogicalKeyboardKey.pageDown:
        _select(_selected + page);
      default:
        switch (EvKeyMapper.directionFor(key)) {
          case TraversalDirection.up:
            _select(_selected - 1);
          case TraversalDirection.down:
            _select(_selected + 1);
          case TraversalDirection.left || TraversalDirection.right:
            break;
          case null:
            return KeyEventResult.ignored;
        }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    return Semantics(
      container: true,
      label: '片单',
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: EvGlass(
          key: const Key('ev_pick_list'),
          solid: true,
          padding: EdgeInsets.symmetric(vertical: scale.rem(0.5)),
          child: ClipRect(
            child: ListenableBuilder(
              listenable: _logic,
              builder: (context, _) => ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.symmetric(horizontal: scale.rem(0.5)),
                itemExtent: _rowHeight,
                itemCount: _total,
                itemBuilder: (context, index) {
                  final page = index ~/ _logic.pageSize;
                  _logic.requestPage(page);
                  final card = _logic.cardAt(index);
                  if (card == null) {
                    final failed = _logic.state.pageErrors.containsKey(page);
                    return _Placeholder(
                      selected: index == _selected,
                      failed: failed,
                      onTap: failed ? () => _activate(index) : null,
                      theme: theme,
                      scale: scale,
                    );
                  }
                  return _PickRow(
                    key: ValueKey('ev_pick_${card.id}'),
                    card: card,
                    selected: index == _selected,
                    playing: card.id == widget.playingId,
                    onTap: () => _activate(index),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickRow extends StatefulWidget {
  const _PickRow({
    super.key,
    required this.card,
    required this.selected,
    required this.playing,
    required this.onTap,
  });

  final MediaCard card;
  final bool selected, playing;
  final VoidCallback onTap;

  @override
  State<_PickRow> createState() => _PickRowState();
}

class _PickRowState extends State<_PickRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final card = widget.card;
    return EvDeleteMarkBuilder(
      card: card,
      builder: (context, marked, _) {
        final deletable = evCanDelete(context, card);
        final ink = marked ? theme.ink3 : theme.ink;
        return Semantics(
          button: true,
          selected: widget.selected,
          label: [card.title, if (widget.playing) '正在播放', if (card.onCloud) '网盘', if (marked) '今晚删除'].join('，'),
          excludeSemantics: true,
          onTap: widget.onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.selected ? theme.fill3 : (_hovered ? theme.fill2 : null),
                  borderRadius: BorderRadius.circular(scale.rem(0.5)),
                  border: widget.selected ? Border.all(color: theme.focusColor, width: 1.5) : null,
                ),
                child: Padding(
                  padding: EdgeInsets.only(left: scale.rem(0.75), right: scale.rem(0.25)),
                  child: Row(
                    children: [
                      if (widget.playing) ...[
                        EvIcon(EvIcons.play, key: const ValueKey('ev_pick_playing'), size: scale.rem(0.875), color: ink),
                        SizedBox(width: scale.rem(0.5)),
                      ],
                      Expanded(
                        child: Text(
                          card.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(scale.font(1.0), color: ink, fontWeight: FontWeight.w500)
                              .copyWith(decoration: marked ? TextDecoration.lineThrough : null),
                        ),
                      ),
                      if (card.onCloud) ...[
                        SizedBox(width: scale.rem(0.5)),
                        EvIcon(EvIcons.cloud, size: scale.rem(1.0), color: theme.ink3),
                      ],
                      if (card.year != null) ...[
                        SizedBox(width: scale.rem(0.75)),
                        Text('${card.year}', style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3)),
                      ],
                      // The slot is reserved so years stay aligned.
                      if (deletable)
                        SizedBox(
                          width: scale.rem(2.25),
                          child: marked || _hovered || widget.selected
                              ? GestureDetector(
                                  key: ValueKey('ev_pick_delete_${card.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => evToggleDeletion(context, card),
                                  child: Center(
                                    child: EvIcon(
                                      marked ? EvIcons.undo : EvIcons.trash,
                                      size: scale.rem(1.0625),
                                      color: marked ? EvDeleteMarkButton.activeColor : theme.ink2,
                                    ),
                                  ),
                                )
                              : null,
                        )
                      else
                        SizedBox(width: scale.rem(0.5)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.selected,
    required this.failed,
    required this.onTap,
    required this.theme,
    required this.scale,
  });

  final bool selected, failed;
  final VoidCallback? onTap;
  final EvTheme theme;
  final EvScale scale;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? theme.fill3 : null,
        borderRadius: BorderRadius.circular(scale.rem(0.5)),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: scale.rem(0.75)),
          child: failed
              ? Text('加载失败，点按重试', style: theme.bodyStyle(scale.font(1.0), color: theme.ink3))
              : FractionallySizedBox(
                  widthFactor: 0.5,
                  child: Container(
                    height: scale.rem(0.75),
                    decoration: BoxDecoration(
                      color: theme.fill2,
                      borderRadius: BorderRadius.circular(scale.rem(0.375)),
                    ),
                  ),
                ),
        ),
      ),
    ),
  );
}
