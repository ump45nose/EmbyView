import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_controls.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Variant of [EvGenreItem] inside the 3-column genre popover panel (`.c2 .gg`).
enum EvGenreItemKind { genre, all, shuffle }

/// Single item in the side-rail genre panel (`.gi`, `.gi.all`, `.gi.sh`):
/// - [EvGenreItemKind.genre]: plain text cell (`height: 2.5rem`, `1rem`, `w500`)
/// - [EvGenreItemKind.all]: bold top-row "全部××" with trailing right chevron (`height: 2.75rem`, `1.0625rem`, `w600`)
/// - [EvGenreItemKind.shuffle]: circular 🔀 button (`2.75rem` circle)
/// - Focus: solid capsule (`indBg` / `indFg`, inverted dark ink in paper off-image).
class EvGenreItem extends StatefulWidget {
  const EvGenreItem({
    super.key,
    required this.label,
    this.kind = EvGenreItemKind.genre,
    this.onPressed,
    this.focusNode,
    this.previewFocused = false,
  });

  const EvGenreItem.all({
    super.key,
    required this.label,
    this.onPressed,
    this.focusNode,
    this.previewFocused = false,
  }) : kind = EvGenreItemKind.all;

  const EvGenreItem.shuffle({
    super.key,
    this.label = '随便看看',
    this.onPressed,
    this.focusNode,
    this.previewFocused = false,
  }) : kind = EvGenreItemKind.shuffle;

  final String label;
  final EvGenreItemKind kind;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool previewFocused;

  @override
  State<EvGenreItem> createState() => _EvGenreItemState();
}

class _EvGenreItemState extends State<EvGenreItem> {
  FocusNode? _ownedNode;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;
  bool _isFocusedVisible(BuildContext context) =>
      widget.previewFocused ||
      (_enabled && _focused && EvFocusModality.isKeyboardMode(context));

  FocusNode get _node {
    final node = widget.focusNode ?? (_ownedNode ??= FocusNode(debugLabel: 'ev_genre_item'));
    evMarkInteractiveFocusNode(node);
    return node;
  }

  @override
  void didUpdateWidget(EvGenreItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode == null && widget.focusNode != null) {
      _ownedNode?.dispose();
      _ownedNode = null;
    }
  }

  @override
  void dispose() {
    _ownedNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final focus = evComponentFocusColors(t);

    final isAll = widget.kind == EvGenreItemKind.all;
    final isShuffle = widget.kind == EvGenreItemKind.shuffle;
    final h = s.tapHeight(isAll || isShuffle ? 2.75 : 2.5);

    final showFocused = _isFocusedVisible(context);
    final bg = showFocused
        ? focus.bg
        : (_hovered ? t.fill : evTransparent);
    final fg = showFocused
        ? focus.fg
        : (isAll ? t.ink : t.ink2);

    Widget content;
    if (isShuffle) {
      content = AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        width: h,
        height: h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
        ),
        child: EvIcon(EvIcons.shuffle, size: s.rem(1.25), color: fg),
      );
    } else if (isAll) {
      content = AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        height: h,
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(
                  s.fontLabel,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            SizedBox(width: s.rem(0.25)),
            EvIcon(
              EvIcons.right,
              size: s.rem(0.875),
              color: showFocused ? fg : fg.withValues(alpha: fg.a * 0.6),
            ),
          ],
        ),
      );
    } else {
      content = AnimatedContainer(
        duration: disableAnimations ? Duration.zero : EvDurations.fast,
        curve: EvCurves.soft,
        height: h,
        padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodyStyle(
            s.font(1.0),
            fontWeight: FontWeight.w500,
            color: fg,
          ),
        ),
      );
    }

    final visual = AnimatedScale(
      scale: _pressed ? 0.96 : 1.0,
      duration: disableAnimations ? Duration.zero : EvDurations.fast,
      curve: EvCurves.soft,
      child: content,
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      child: Focus(
        focusNode: _node,
        canRequestFocus: _enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
            onTap: _enabled ? widget.onPressed : null,
            child: visual,
          ),
        ),
      ),
    );
  }
}

/// Three-column equal-width genre panel layout (`.c2` + `.gg`):
/// Top row spans 2 columns for `allItem` + 3rd column right-aligned `shuffleItem`,
/// followed by a subtle divider and 3-column genre rows.
class EvGenrePanel extends StatelessWidget {
  const EvGenrePanel({
    super.key,
    required this.allItem,
    this.shuffleItem,
    required this.genreItems,
    this.maxWidth,
  });

  final Widget allItem;
  final Widget? shuffleItem;
  final List<Widget> genreItems;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final gap = s.rem(0.25);

    final rows = <Widget>[];
    for (var i = 0; i < genreItems.length; i += 3) {
      final chunk = genreItems.sublist(i, (i + 3).clamp(0, genreItems.length));
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
          child: Row(
            children: [
              for (var c = 0; c < 3; c++) ...[
                if (c > 0) SizedBox(width: gap),
                Expanded(
                  child: c < chunk.length ? chunk[c] : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth ?? s.rem(24.0)),
      child: EvGlass(
        borderRadius: BorderRadius.circular(s.rem(1.75)),
        padding: EdgeInsets.all(s.rem(0.75)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(flex: 2, child: allItem),
                SizedBox(width: gap),
                Expanded(
                  flex: 1,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: shuffleItem ?? const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
            if (rows.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  s.rem(1.0),
                  s.rem(0.3125),
                  s.rem(1.0),
                  s.rem(0.375),
                ),
                child: SizedBox(height: 1, child: ColoredBox(color: t.fill2)),
              ),
              ...rows,
            ],
          ],
        ),
      ),
    );
  }
}
