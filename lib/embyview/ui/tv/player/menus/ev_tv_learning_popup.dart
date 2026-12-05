import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Learning fallback popup menu (`p15-learn-menu-pop`, `450 du` wide).
///
/// Five D-pad reachable entries pushed onto the D3 return stack:
/// 1) 生词本 (`<N>`) -> in-player vocab overlay (pauses playback, Back returns here)
/// 2) 学习设置与对白 -> `leftPanel`
/// 3) 选集 · 章节 · 人物 (or 章节 · 人物) -> `topDrawer`
/// 4) 锁定与播放信息 -> `rightPanel(play)`
/// 5) 退出外语学习 -> exits learning mode & closes popup
class EvTvLearningMenu extends StatefulWidget {
  const EvTvLearningMenu({super.key, required this.controller, this.contentBuilder});
  final EvTvPlayerController controller;
  final EvTvPlayerLearningMenuContentBuilder? contentBuilder;

  @override
  State<EvTvLearningMenu> createState() => _EvTvLearningMenuState();
}

class _EvTvLearningMenuState extends State<EvTvLearningMenu> {
  late EvTvLearningController _learn;
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_learning_menu_scope');
  final List<FocusNode> _nodes = [
    for (var i = 0; i < 5; i++) FocusNode(debugLabel: 'ev_tv_learn_pop_opt_$i'),
  ];

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if ((widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder) == null &&
          evTvFocusUsable(_nodes.first)) {
        _nodes.first.requestFocus();
      }
    });
  }

  @override
  void didUpdateWidget(EvTvLearningMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
    }
  }

  @override
  void dispose() {
    _learn.detachHost();
    for (final n in _nodes) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final slotBuilder = widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder;
    return FocusScope(
      node: _scope,
      autofocus: true,
      child: EvTvPlayerMenuShell(
        surfaceKey: const Key('ev_tv_menu_learning'),
        widthDu: 450,
        header: const EvTvPlayerMenuHeader(title: '外语学习'),
        child: slotBuilder != null
            ? SingleChildScrollView(child: slotBuilder(context, c, () => c.back()))
            : ListenableBuilder(
                listenable: Listenable.merge([c.metaSnapshot, _learn.vocabVersion]),
                builder: (_, _) {
                  final count = _learn.vocab.length;
                  final hasEps = c.hasEpisodes;
                  EvTvPlayerMenuOption opt(
                    int idx,
                    Key key,
                    EvIconData icon,
                    String title, {
                    String? tag,
                    bool chev = false,
                    required VoidCallback onSelect,
                  }) => EvTvPlayerMenuOption(
                    key: key,
                    focusNode: _nodes[idx],
                    icon: icon,
                    title: title,
                    tag: tag,
                    showChevron: chev,
                    onActivity: c.reportActivity,
                    onKeyEvent: (_, e) => evTvMenuListKey(_nodes, idx, e, onBack: () => c.back()),
                    onSelect: onSelect,
                  );

                  return SingleChildScrollView(
                    child: Column(
                      key: const Key('ev_tv_learn_menu_main'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        opt(
                          0,
                          const Key('ev_tv_learn_pop_vocab'),
                          EvIcons.book,
                          '生词本',
                          tag: count > 0 ? '$count' : null,
                          chev: true,
                          onSelect: _learn.openVocab,
                        ),
                        opt(
                          1,
                          const Key('ev_tv_learn_pop_panel'),
                          EvIcons.gear,
                          '学习设置与对白',
                          chev: true,
                          onSelect: () => c.open(const EvTvPlayerSurface.leftPanel()),
                        ),
                        opt(
                          2,
                          const Key('ev_tv_learn_pop_drawer'),
                          hasEps ? EvIcons.eps : EvIcons.chapters,
                          hasEps ? '选集 · 章节 · 人物' : '章节 · 人物',
                          chev: true,
                          onSelect: () => c.open(
                            EvTvPlayerSurface.topDrawer(hasEps ? EvTvDrawerTab.episodes : EvTvDrawerTab.chapters),
                          ),
                        ),
                        opt(
                          3,
                          const Key('ev_tv_learn_pop_play'),
                          EvIcons.lock,
                          '锁定与播放信息',
                          chev: true,
                          onSelect: () => c.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play)),
                        ),
                        const EvTvPlayerMenuSep(),
                        opt(
                          4,
                          const Key('ev_tv_learn_pop_exit'),
                          EvIcons.x,
                          '退出外语学习',
                          onSelect: () {
                            c.setLearningMode(false);
                            c.close();
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
