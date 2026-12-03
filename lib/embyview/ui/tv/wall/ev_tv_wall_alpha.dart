import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Canonical Pinyin A–Z initials matching `.spec/mockups/tv.js` (`V.wall`).
const List<String> kEvTvWallLetters = [
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'W', 'X', 'Y', 'Z', '#',
];

/// Right-edge Pinyin A–Z rail mirroring `.azr.glass` in `tv.html`.
class EvTvWallAlphaBar extends StatefulWidget {
  const EvTvWallAlphaBar({
    super.key, required this.letterOffsets, required this.activeLetter,
    required this.onLetterFocused, required this.onExitLeft, this.onActivity,
  });

  final Map<String, int> letterOffsets;
  final String activeLetter;
  final ValueChanged<String> onLetterFocused;
  final VoidCallback onExitLeft;
  final VoidCallback? onActivity;

  @override
  State<EvTvWallAlphaBar> createState() => EvTvWallAlphaBarState();
}

class EvTvWallAlphaBarState extends State<EvTvWallAlphaBar> {
  final Map<String, FocusNode> _nodes = {};
  FocusNode _nodeFor(String letter) => _nodes.putIfAbsent(letter, () => FocusNode(debugLabel: 'ev_tv_az_$letter'));

  /// Moves focus into the A–Z bar at [letter] (or the current active letter).
  void focusLetter([String? letter]) {
    final target = (letter != null && kEvTvWallLetters.contains(letter))
        ? letter
        : (kEvTvWallLetters.contains(widget.activeLetter) ? widget.activeLetter : kEvTvWallLetters.first);
    final node = _nodeFor(target);
    if (node.canRequestFocus) node.requestFocus();
  }

  KeyEventResult _handleKey(int idx, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.up) { if (idx > 0) _nodeFor(kEvTvWallLetters[idx - 1]).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { if (idx + 1 < kEvTvWallLetters.length) _nodeFor(kEvTvWallLetters[idx + 1]).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.left || a == EvTvAction.select || a == EvTvAction.back) { widget.onExitLeft(); return KeyEventResult.handled; }
    return a == EvTvAction.right ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  void dispose() { for (final n in _nodes.values) { n.dispose(); } super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), hasOffsets = widget.letterOffsets.isNotEmpty;
    return EvTvGlass(
      key: const Key('ev_tv_wall_alpha_bar'), borderRadius: BorderRadius.circular(scale.dp(30)), padding: EdgeInsets.symmetric(vertical: scale.dp(10)),
      child: SizedBox(width: scale.dp(58), child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < kEvTvWallLetters.length; i++) () {
          final letter = kEvTvWallLetters[i], cur = letter == widget.activeLetter;
          final available = !hasOffsets || widget.letterOffsets.containsKey(letter);
          return EvTvFocusable(
            key: Key('ev_tv_wall_az_$letter'), kind: EvTvFocusKind.tab, focusNode: _nodeFor(letter), enableScale: false,
            onActivity: widget.onActivity, onSelect: widget.onExitLeft, onKeyEvent: (_, e) => _handleKey(i, e),
            onFocusChange: (f) { if (f) widget.onLetterFocused(letter); }, semanticLabel: '字母 $letter',
            builder: (_, focused) => Container(
              width: scale.dp(42), height: scale.dp(28),
              margin: EdgeInsets.symmetric(vertical: scale.dp(0.5)), alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused ? EvTvFocusStyle.invertedBg(theme) : const Color(0x00000000),
                borderRadius: BorderRadius.circular(scale.dp(14)), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null,
              ),
              child: Text(letter, style: theme.bodyStyle(
                scale.auxFont(focused ? 21 : 19), fontWeight: focused || cur ? FontWeight.w700 : FontWeight.w600,
                color: focused ? EvTvFocusStyle.invertedFg(theme) : (cur ? theme.ink : (available ? theme.ink3 : theme.ink4)), height: 1.0,
              )),
            ),
          );
        }(),
      ])),
    );
  }
}
