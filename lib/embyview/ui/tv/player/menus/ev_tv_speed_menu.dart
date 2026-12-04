import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Horizontal adaptive-width playback speed capsule popup (`p06-pop-speed.png`).
class EvTvSpeedMenu extends StatefulWidget {
  const EvTvSpeedMenu({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvSpeedMenu> createState() => _EvTvSpeedMenuState();
}

class _EvTvSpeedMenuState extends State<EvTvSpeedMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_speed_menu_scope');
  late final _nodes = List.generate(
    evPlaybackSpeedOptions.length,
    (i) => FocusNode(debugLabel: 'ev_tv_speed_opt_$i'),
  );

  @override
  void initState() {
    super.initState();
    final cur = widget.controller.snapshot.value.playbackSpeed;
    final initial = evPlaybackSpeedOptions.indexWhere(
      (r) => (r - cur).abs() < 0.01,
    );
    final idx = initial >= 0 ? initial : 2;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && evTvFocusUsable(_nodes[idx])) {
        _nodes[idx].requestFocus();
      }
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  static String _speedLabel(double rate) =>
      (rate - 2.0).abs() < 0.01 ? '2×' : evFormatPlaybackSpeed(rate);

  KeyEventResult _onPillKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left) {
      if (idx > 0 && evTvFocusUsable(_nodes[idx - 1])) {
        _nodes[idx - 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (idx + 1 < _nodes.length && evTvFocusUsable(_nodes[idx + 1])) {
        _nodes[idx + 1].requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up || a == EvTvAction.down) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      widget.controller.closeMenu();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;

    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: c.metaSnapshot,
      builder: (_, snap, _) => FocusScope(
        node: _scope,
        autofocus: true,
        child: EvTvPlayerMenuShell(
          surfaceKey: const Key('ev_tv_menu_speed'),
          shrinkWrapWidth: true,
          paddingDu: 10,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < evPlaybackSpeedOptions.length; i++) ...[
                if (i > 0) SizedBox(width: scale.dp(6)),
                _buildPill(
                  index: i,
                  rate: evPlaybackSpeedOptions[i],
                  selected: (evPlaybackSpeedOptions[i] - snap.playbackSpeed).abs() < 0.01,
                  theme: theme,
                  tokens: tokens,
                  scale: scale,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPill({
    required int index,
    required double rate,
    required bool selected,
    required EvTheme theme,
    required EvTvTokens tokens,
    required EvTvScale scale,
  }) {
    final label = _speedLabel(rate);
    final c = widget.controller;
    return EvTvFocusable(
      key: Key('ev_tv_speed_opt_$rate'),
      kind: EvTvFocusKind.button,
      enableScale: false,
      focusNode: _nodes[index],
      semanticLabel: '倍速 $label',
      onActivity: c.reportActivity,
      onKeyEvent: (_, e) => _onPillKey(index, e),
      onSelect: () {
        unawaited(c.session.setPlaybackSpeed(rate).catchError((_) {}));
        c.closeMenu();
      },
      builder: (_, focused) {
        final Color bg;
        final Color fg;
        if (focused) {
          bg = tokens.focusBg;
          fg = tokens.focusFg;
        } else if (selected) {
          bg = tokens.isPaper
              ? const Color.fromRGBO(181, 83, 47, 0.14)
              : const Color.fromRGBO(243, 180, 143, 0.16);
          fg = tokens.accent;
        } else {
          bg = const Color(0x00000000);
          fg = tokens.ink;
        }
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(64),
          constraints: BoxConstraints(minWidth: scale.dp(92)),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme
                .bodyStyle(
                  scale.type.body,
                  fontWeight: focused || selected
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: fg,
                  height: 1.0,
                )
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        );
      },
    );
  }
}
