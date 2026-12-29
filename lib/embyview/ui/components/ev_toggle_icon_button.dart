import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/components/ev_icon_button.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';

/// Semantic kind for [EvToggleIconButton].
enum EvToggleIconKind { favorite, watched }

/// Toggleable icon button (`.btn.ib.fav` / `.btn.ib.seen`) that preserves
/// keyboard/remote focus in place when toggled.
/// - Favorite active: red filled heart (`#FF453A`)
/// - Watched active: solid terracotta (`#D97757`) background with white check
class EvToggleIconButton extends StatelessWidget {
  const EvToggleIconButton({
    super.key,
    required this.kind,
    required this.value,
    this.onChanged,
    this.tooltip,
    this.semanticLabel,
    this.focusNode,
    this.onImage,
    this.size,
    this.previewFocused = false,
  });

  const EvToggleIconButton.favorite({
    super.key,
    required this.value,
    this.onChanged,
    this.tooltip,
    this.semanticLabel,
    this.focusNode,
    this.onImage,
    this.size,
    this.previewFocused = false,
  }) : kind = EvToggleIconKind.favorite;

  const EvToggleIconButton.watched({
    super.key,
    required this.value,
    this.onChanged,
    this.tooltip,
    this.semanticLabel,
    this.focusNode,
    this.onImage,
    this.size,
    this.previewFocused = false,
  }) : kind = EvToggleIconKind.watched;

  final EvToggleIconKind kind;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? tooltip;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool? onImage;

  /// Button diameter; the size class decides when omitted.
  final double? size;
  final bool previewFocused;

  static const Color favoriteActiveColor = Color(0xFFFF453A);
  static const Color watchedActiveBg = Color(0xFFD97757);

  @override
  Widget build(BuildContext context) {
    final defaultTip = switch (kind) {
      EvToggleIconKind.favorite => value ? '已收藏' : '收藏',
      EvToggleIconKind.watched => value ? '已看' : '标为已看',
    };
    final effectiveTip = tooltip ?? defaultTip;
    final onPressed = onChanged == null ? null : () => onChanged!(!value);

    return switch (kind) {
      EvToggleIconKind.favorite => EvIconButton(
        tooltip: effectiveTip,
        semanticLabel: semanticLabel ?? effectiveTip,
        toggled: value,
        focusNode: focusNode,
        onImage: onImage,
        size: size,
        iconSize: size == null ? null : size! / 2,
        previewFocused: previewFocused,
        foregroundColor: value ? favoriteActiveColor : null,
        onPressed: onPressed,
        iconBuilder: (_, color, size) => EvHeartGlyph(
          size: size,
          // Focus recolors plain icons; a saved heart stays red on it.
          color: value ? favoriteActiveColor : color,
          filled: value,
        ),
      ),
      EvToggleIconKind.watched => EvIconButton(
        icon: EvIcons.check,
        tooltip: effectiveTip,
        semanticLabel: semanticLabel ?? effectiveTip,
        toggled: value,
        focusNode: focusNode,
        onImage: onImage,
        size: size,
        iconSize: size == null ? null : size! / 2,
        previewFocused: previewFocused,
        backgroundColor: value ? watchedActiveBg : null,
        foregroundColor: value ? const Color(0xFFFFFFFF) : null,
        onPressed: onPressed,
      ),
    };
  }
}
