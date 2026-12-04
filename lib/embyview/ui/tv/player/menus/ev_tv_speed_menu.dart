import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Playback speed popup menu (`0.5×` – `2.0×`).
class EvTvSpeedMenu extends StatefulWidget {
  const EvTvSpeedMenu({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvSpeedMenu> createState() => _EvTvSpeedMenuState();
}

class _EvTvSpeedMenuState extends State<EvTvSpeedMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_speed_menu_scope');
  late final _nodes = List.generate(evPlaybackSpeedOptions.length, (i) => FocusNode(debugLabel: 'ev_tv_speed_opt_$i'));

  @override
  void initState() {
    super.initState();
    final cur = widget.controller.snapshot.value.playbackSpeed;
    final initial = evPlaybackSpeedOptions.indexWhere((r) => (r - cur).abs() < 0.01);
    final idx = initial >= 0 ? initial : 2;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus(); });
  }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: c.metaSnapshot,
      builder: (_, snap, _) => FocusScope(
        node: _scope, autofocus: true,
        child: EvTvPlayerMenuShell(
          surfaceKey: const Key('ev_tv_menu_speed'), widthDu: 380,
          header: const EvTvPlayerMenuHeader(title: '播放倍速'),
          footer: const EvTvPlayerMenuFooter(hints: [(keyCap: '▲ ▼', text: '选择'), (keyCap: 'OK', text: '确定'), (keyCap: '返回', text: '关闭')]),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < evPlaybackSpeedOptions.length; i++) Builder(builder: (_) {
                final rate = evPlaybackSpeedOptions[i], sel = (rate - snap.playbackSpeed).abs() < 0.01;
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_speed_opt_$rate'), focusNode: _nodes[i], checked: sel, currentAccent: sel,
                  title: evFormatPlaybackSpeed(rate), tag: (rate - 1.0).abs() < 0.01 ? '默认' : null,
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: c.closeMenu),
                  onSelect: () { unawaited(c.session.setPlaybackSpeed(rate)); c.closeMenu(); },
                );
              }),
            ]),
          ),
        ),
      ),
    );
  }
}
