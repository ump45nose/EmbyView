import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_chapters_cast_drawers.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_episodes_drawer.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Default W3.2 drawer dispatcher plugged into [EvTvPlayerPage].
Widget? evTvDefaultPlayerDrawerBuilder(BuildContext context, EvTvPlayerController controller, EvTvPlayerDrawerKind drawer) => switch (drawer) {
  EvTvPlayerDrawerKind.episodes => EvTvEpisodesDrawer(controller: controller),
  EvTvPlayerDrawerKind.chapters => EvTvChaptersDrawer(controller: controller),
  EvTvPlayerDrawerKind.cast => EvTvCastDrawer(controller: controller),
  EvTvPlayerDrawerKind.none => null,
};

/// Shared horizontal D-pad key handler for drawer card rails.
KeyEventResult evTvDrawerRailKey(
  BuildContext context, List<FocusNode> nodes, int idx, KeyEvent e, {
  VoidCallback? onUp, required VoidCallback onExit,
}) {
  EvTvHoldScrollScope.maybeOf(context, listen: false)?.handleKeyEvent(e);
  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
  if (a == EvTvAction.left) { if (idx > 0 && evTvFocusUsable(nodes[idx - 1])) nodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
  if (a == EvTvAction.right) { if (idx + 1 < nodes.length && evTvFocusUsable(nodes[idx + 1])) nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
  if (a == EvTvAction.up && onUp != null) { onUp(); return KeyEventResult.handled; }
  if (a == EvTvAction.down || a == EvTvAction.back) { onExit(); return KeyEventResult.handled; }
  return KeyEventResult.ignored;
}

/// Animated host for the player drawer slot above the bottom control bar.
class EvTvPlayerDrawerHost extends StatelessWidget {
  const EvTvPlayerDrawerHost({super.key, required this.controller, required this.builder});
  final EvTvPlayerController controller;
  final EvTvPlayerDrawerBuilder? builder;

  @override
  Widget build(BuildContext context) => EvTvPlayerSlotHost<EvTvPlayerDrawerKind>(
    listenable: controller.activeDrawer, noneValue: EvTvPlayerDrawerKind.none,
    slotKey: (d) => Key('ev_tv_player_drawer_slot_${d.name}'), bottomDu: 250, slideDu: 28, fullWidth: true,
    contentBuilder: (ctx, d) => builder?.call(ctx, controller, d),
  );
}

/// Shared solid glass drawer surface mirroring `.pv-drawer.solid` in `tv.html`.
class EvTvPlayerDrawerShell extends StatelessWidget {
  const EvTvPlayerDrawerShell({
    super.key, this.surfaceKey, required this.leadingHeader, required this.child,
    this.hintText = '回到底栏换章节、人物', this.footer,
  });

  final Key? surfaceKey;
  final Widget leadingHeader, child;
  final String hintText;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return EvTvGlass(
      key: surfaceKey, solid: true, opaqueSolid: true,
      borderRadius: BorderRadius.circular(scale.dp(28)),
      padding: EdgeInsets.fromLTRB(scale.dp(26), scale.dp(20), scale.dp(26), scale.dp(22)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: leadingHeader),
          SizedBox(width: scale.dp(16)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const EvTvKeyCap(label: '▼'),
            SizedBox(width: scale.dp(8)),
            Text(hintText, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.56))),
          ]),
        ]),
        SizedBox(height: scale.dp(18)),
        child,
        if (footer != null) ...[SizedBox(height: scale.dp(12)), footer!],
      ]),
    );
  }
}
