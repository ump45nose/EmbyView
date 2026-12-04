import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Canonical A–Z initials (ascending order) mirroring `proto.js` (`vWall`).
const List<String> kEvTvWallLetters = [
  '#',
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
];

/// Returns ordered A–Z keys for title sorting: `# A..Z` when ascending,
/// `Z..A #` when descending.
List<String> evTvWallLettersForOrder({required bool descending}) => descending
    ? const [
        'Z', 'Y', 'X', 'W', 'V', 'U', 'T', 'S', 'R', 'Q', 'P', 'O', 'N',
        'M', 'L', 'K', 'J', 'I', 'H', 'G', 'F', 'E', 'D', 'C', 'B', 'A',
        '#',
      ]
    : kEvTvWallLetters;

/// Right-edge A–Z index rail mirroring `.az` in tv4 (`b04-wall-movie.png`).
///
/// Automatically skips dimmed letters absent from [letterOffsets] during D-pad
/// up/down navigation, and floats a large letter bubble on the left while
/// focused or actively jumping.
class EvTvWallAlphaBar extends StatefulWidget {
  const EvTvWallAlphaBar({
    super.key,
    required this.letterOffsets,
    required this.activeLetter,
    required this.onLetterFocused,
    required this.onExitLeft,
    this.descending = false,
    this.showBubble = false,
    this.onActivity,
  });

  final Map<String, int> letterOffsets;
  final String activeLetter;
  final ValueChanged<String> onLetterFocused;
  final VoidCallback onExitLeft;
  final bool descending;
  final bool showBubble;
  final VoidCallback? onActivity;

  @override
  State<EvTvWallAlphaBar> createState() => EvTvWallAlphaBarState();
}

class EvTvWallAlphaBarState extends State<EvTvWallAlphaBar> {
  final Map<String, FocusNode> _nodes = {};
  String? _focusedLetter;

  List<String> get _letters => evTvWallLettersForOrder(descending: widget.descending);

  FocusNode _nodeFor(String letter) =>
      _nodes.putIfAbsent(letter, () => FocusNode(debugLabel: 'ev_tv_az_$letter'));

  bool _isAvailable(String letter) => widget.letterOffsets.containsKey(letter);

  /// Moves focus into the A–Z rail at [letter] (or the nearest available letter).
  bool focusLetter([String? letter]) {
    final letters = _letters;
    String? pick;
    if (letter != null && letters.contains(letter) && _isAvailable(letter)) {
      pick = letter;
    } else if (letters.contains(widget.activeLetter) && _isAvailable(widget.activeLetter)) {
      pick = widget.activeLetter;
    } else {
      for (final l in letters) {
        if (_isAvailable(l)) {
          pick = l;
          break;
        }
      }
    }
    if (pick == null) return false;
    final node = _nodeFor(pick);
    if (!node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  String? _nextAvailable(int fromIdx, int step) {
    final letters = _letters;
    for (var i = fromIdx + step; i >= 0 && i < letters.length; i += step) {
      if (_isAvailable(letters[i])) return letters[i];
    }
    return null;
  }

  KeyEventResult _handleKey(int idx, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.up) {
      final prev = _nextAvailable(idx, -1);
      if (prev != null) _nodeFor(prev).requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      final next = _nextAvailable(idx, 1);
      if (next != null) _nodeFor(next).requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left || a == EvTvAction.select || a == EvTvAction.back) {
      widget.onExitLeft();
      return KeyEventResult.handled;
    }
    return a == EvTvAction.right ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final letters = _letters;
    final active = _focusedLetter ?? widget.activeLetter;
    final activeIdx = letters.indexOf(active);
    final cellW = scale.dp(46);
    final cellH = scale.dp(32);
    final bubbleSize = scale.dp(84);
    final bubbleVisible = _focusedLetter != null || widget.showBubble;
    final double bubbleTop = activeIdx >= 0
        ? (activeIdx * cellH - (bubbleSize - cellH) / 2)
            .clamp(0.0, math.max(0.0, letters.length * cellH - bubbleSize))
            .toDouble()
        : 0.0;

    return Stack(
      key: const Key('ev_tv_wall_alpha_bar'),
      clipBehavior: Clip.none,
      children: [
        if (bubbleVisible && activeIdx >= 0)
          Positioned(
            right: cellW + scale.dp(18),
            top: bubbleTop,
            child: IgnorePointer(
              child: EvTvGlass(
                key: const Key('ev_tv_wall_alpha_bubble'),
                solid: true,
                borderRadius: BorderRadius.circular(scale.dp(20)),
                child: SizedBox(
                  width: bubbleSize,
                  height: bubbleSize,
                  child: Center(
                    child: Text(
                      letters[activeIdx],
                      maxLines: 1,
                      softWrap: false,
                      style: theme.displayStyle(
                        scale.display(48),
                        color: tokens.ink,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        SizedBox(
          width: cellW,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < letters.length; i++)
                _buildLetterCell(
                  theme: theme,
                  tokens: tokens,
                  scale: scale,
                  letter: letters[i],
                  index: i,
                  activeIdx: activeIdx,
                  cellW: cellW,
                  cellH: cellH,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLetterCell({
    required EvTheme theme,
    required EvTvTokens tokens,
    required EvTvScale scale,
    required String letter,
    required int index,
    required int activeIdx,
    required double cellW,
    required double cellH,
  }) {
    final available = _isAvailable(letter);
    final isCurrent = letter == (_focusedLetter ?? widget.activeLetter);
    final dist = activeIdx >= 0 ? (index - activeIdx).abs() : 6;
    final proximityAlpha = math.max(0.32, 1.0 - dist * 0.14);

    if (!available) {
      return SizedBox(
        key: Key('ev_tv_wall_az_$letter'),
        width: cellW,
        height: cellH,
        child: Center(
          child: Text(
            letter,
            maxLines: 1,
            softWrap: false,
            style: theme.bodyStyle(
              scale.type.aux,
              fontWeight: FontWeight.w600,
              color: theme.ink.withValues(alpha: theme.isPaper ? 0.16 : 0.14),
              height: 1.0,
            ),
          ),
        ),
      );
    }

    return EvTvFocusable(
      key: Key('ev_tv_wall_az_$letter'),
      kind: EvTvFocusKind.tab,
      focusNode: _nodeFor(letter),
      enableScale: false,
      onActivity: widget.onActivity,
      onSelect: widget.onExitLeft,
      onKeyEvent: (_, e) => _handleKey(index, e),
      onFocusChange: (focused) {
        if (focused) {
          if (_focusedLetter != letter) setState(() => _focusedLetter = letter);
          widget.onLetterFocused(letter);
        } else if (_focusedLetter == letter) {
          setState(() => _focusedLetter = null);
        }
      },
      semanticLabel: '字母 $letter',
      builder: (_, focused) {
        final Color bg;
        final Color fg;
        if (focused) {
          bg = tokens.focusBg;
          fg = tokens.focusFg;
        } else if (isCurrent) {
          bg = theme.isPaper ? tokens.accent : const Color(0xFFEAEAEF);
          fg = theme.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);
        } else {
          bg = const Color(0x00000000);
          fg = theme.ink.withValues(alpha: proximityAlpha);
        }
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          width: cellW,
          height: cellH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(scale.dp(10)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Text(
            letter,
            maxLines: 1,
            softWrap: false,
            style: theme.bodyStyle(
              scale.type.aux,
              fontWeight: (focused || isCurrent) ? FontWeight.w700 : FontWeight.w600,
              color: fg,
              height: 1.0,
            ),
          ),
        );
      },
    );
  }
}
