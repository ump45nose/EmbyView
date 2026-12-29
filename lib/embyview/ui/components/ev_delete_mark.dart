import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/deletion_marks.dart';
import 'package:moonfin/embyview/ui/components/ev_icon_button.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shelf/ev_card.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Hands [DeletionMarks] to pages that are not hosted inside [EvScope].
class EvDeletionScope extends InheritedWidget {
  const EvDeletionScope({super.key, required this.marks, this.onError, required super.child});

  final DeletionMarks? marks;
  final ValueChanged<String>? onError;

  @override
  bool updateShouldNotify(EvDeletionScope old) => !identical(old.marks, marks);
}

DeletionMarks? evDeletionMarksOf(BuildContext context) =>
    context.getInheritedWidgetOfExactType<EvDeletionScope>()?.marks ??
    DeletionMarks.of(context.getInheritedWidgetOfExactType<EvScope>()?.services);

/// Whether the signed-in user may delete [card]; surfaces hide the action
/// entirely when this is false.
bool evCanDelete(BuildContext context, MediaCard? card) =>
    card != null && card.canDelete && evDeletionMarksOf(context) != null;

/// Rebuilds with the current mark of [card].
class EvDeleteMarkBuilder extends StatefulWidget {
  const EvDeleteMarkBuilder({super.key, required this.card, required this.builder});

  final MediaCard card;
  final Widget Function(BuildContext context, bool marked, Future<String?> Function()? toggle) builder;

  @override
  State<EvDeleteMarkBuilder> createState() => _EvDeleteMarkBuilderState();
}

class _EvDeleteMarkBuilderState extends State<EvDeleteMarkBuilder> {
  DeletionMarks? _marks;
  bool _marked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = evDeletionMarksOf(context);
    if (!identical(next, _marks)) {
      _marks?.removeListener(_sync);
      _marks = next?..addListener(_sync);
      // Outside the build phase: loading notifies every listening card.
      if (next != null) scheduleMicrotask(next.ensureLoaded);
    }
    _marked = _marks?.isMarked(widget.card) ?? false;
  }

  @override
  void didUpdateWidget(EvDeleteMarkBuilder old) {
    super.didUpdateWidget(old);
    _marked = _marks?.isMarked(widget.card) ?? false;
  }

  void _sync() {
    final next = _marks?.isMarked(widget.card) ?? false;
    if (mounted && next != _marked) setState(() => _marked = next);
  }

  @override
  void dispose() {
    _marks?.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _marked, _marks == null ? null : () => _marks!.toggle(widget.card));
}

/// The delete action shown next to favourite and watched. Pressing it again
/// takes the mark back.
class EvDeleteMarkButton extends StatelessWidget {
  const EvDeleteMarkButton({super.key, required this.card, this.focusNode, this.onImage});

  static const Color activeColor = Color(0xFFFF453A);

  final MediaCard card;
  final FocusNode? focusNode;
  final bool? onImage;

  @override
  Widget build(BuildContext context) => EvDeleteMarkBuilder(
    card: card,
    builder: (context, marked, toggle) => EvIconButton(
      icon: marked ? EvIcons.undo : EvIcons.trash,
      tooltip: marked ? '撤销删除' : '删除 · 今晚处理',
      toggled: marked,
      focusNode: focusNode,
      onImage: onImage,
      foregroundColor: marked ? activeColor : null,
      onPressed: toggle == null
          ? null
          : () async {
              final report = evDeletionErrorReporter(context);
              final error = await toggle();
              if (error != null) report?.call(_failure(error));
            },
    ),
  );
}

String _failure(String reason) => '删除标记没有保存：$reason';

/// Resolve before awaiting: the card may be gone when the server answers.
ValueChanged<String>? evDeletionErrorReporter(BuildContext context) {
  final shell = context.getInheritedWidgetOfExactType<EvScope>()?.shell;
  return context.getInheritedWidgetOfExactType<EvDeletionScope>()?.onError ??
      (shell == null ? null : (message) => shell.showSwitchedNotice(message: message));
}

/// Cloud badge and pending-delete veil drawn over a poster or still.
class EvCardStatusLayer extends StatelessWidget {
  const EvCardStatusLayer({super.key, required this.card, this.badgeSize});

  final MediaCard card;
  final double? badgeSize;

  static bool needed(MediaCard card) => card.onCloud || card.canDelete;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final size = badgeSize ?? scale.rem(1.625);
    const white = Color(0xFFFFFFFF);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (card.canDelete)
            EvDeleteMarkBuilder(
              card: card,
              builder: (_, marked, _) => marked
                  ? ColoredBox(
                      key: const ValueKey('ev_card_delete_veil'),
                      color: const Color.fromRGBO(0, 0, 0, 0.62),
                      child: Center(
                        child: EvIcon(EvIcons.trash, size: size * 1.35, color: white),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          if (card.onCloud)
            Positioned(
              left: size * 0.3,
              top: size * 0.3,
              child: Semantics(
                label: '网盘',
                child: Container(
                  key: const ValueKey('ev_card_cloud'),
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color.fromRGBO(0, 0, 0, 0.50),
                    border: theme.isPaper ? Border.all(color: const Color(0xFF141413), width: 1.25) : null,
                  ),
                  child: EvIcon(EvIcons.cloud, size: size * 0.68, color: white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

void evToggleDeletion(BuildContext context, MediaCard card) {
  final report = evDeletionErrorReporter(context);
  unawaited(
    evDeletionMarksOf(context)!.toggle(card).then((error) {
      if (error != null) report?.call(_failure(error));
    }),
  );
}

/// Marks the focused card, or the one under the pointer. False when neither
/// can be deleted, so the key falls through.
bool evToggleDeletionAtFocus() {
  MediaCard? cardAt(BuildContext? context) {
    if (context == null || !context.mounted) return null;
    if (context.widget case final EvCard card) return card.card;
    return context.findAncestorWidgetOfExactType<EvCard>()?.card;
  }

  for (final context in [FocusManager.instance.primaryFocus?.context, EvCard.hoveredContext]) {
    final card = cardAt(context);
    if (card == null || !evCanDelete(context!, card)) continue;
    evToggleDeletion(context, card);
    return true;
  }
  return false;
}
