import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Learning menu popup shell (`learnMenu` in `tv.html`, `430 du` wide).
/// Delegates menu items to W3.3 via [contentBuilder] or [EvTvPlayerRegistry.learningMenuContentBuilder].
class EvTvLearningMenu extends StatefulWidget {
  const EvTvLearningMenu({super.key, required this.controller, this.contentBuilder});
  final EvTvPlayerController controller;
  final EvTvPlayerLearningMenuContentBuilder? contentBuilder;

  @override
  State<EvTvLearningMenu> createState() => _EvTvLearningMenuState();
}

class _EvTvLearningMenuState extends State<EvTvLearningMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_learning_menu_scope');
  final _fallbackFocus = FocusNode(debugLabel: 'ev_tv_learning_menu_fallback');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if ((widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder) == null && evTvFocusUsable(_fallbackFocus)) {
        _fallbackFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() { _fallbackFocus.dispose(); _scope.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, slotBuilder = widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder;
    return FocusScope(
      node: _scope, autofocus: true,
      child: EvTvPlayerMenuShell(
        surfaceKey: const Key('ev_tv_menu_learning'), widthDu: 430,
        header: const EvTvPlayerMenuHeader(title: '外语学习'),
        child: slotBuilder != null
            ? SingleChildScrollView(child: slotBuilder(context, c, () => c.closeMenu()))
            : ValueListenableBuilder<bool>(
                valueListenable: c.learningMode,
                builder: (_, inLearning, _) => EvTvPlayerMenuOption(
                  key: const Key('ev_tv_learning_fallback_toggle'), focusNode: _fallbackFocus,
                  icon: inLearning ? EvIcons.x : EvIcons.learn,
                  title: inLearning ? '退出外语学习' : '进入外语学习',
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back
                      ? (() { c.closeMenu(); return KeyEventResult.handled; }())
                      : KeyEventResult.ignored,
                  onSelect: () { c.setLearningMode(!inLearning); c.closeMenu(); },
                ),
              ),
      ),
    );
  }
}
