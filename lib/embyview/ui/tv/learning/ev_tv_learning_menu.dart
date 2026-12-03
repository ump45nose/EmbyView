import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_vocab_page.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// W3.3 content plugged into W3.2's [EvTvLearningMenu] shell (`learnMenu`).
///
/// Main view: 生词本 / 学习设置 / 退出外语学习 (or 进入外语学习 when inactive).
/// Settings subview: 遮罩模式 / 句末自动暂停 / 关注考试标签.
class EvTvLearningMenuContent extends StatefulWidget {
  const EvTvLearningMenuContent({
    super.key,
    required this.controller,
    required this.onDismiss,
  });

  final EvTvPlayerController controller;
  final VoidCallback onDismiss;

  @override
  State<EvTvLearningMenuContent> createState() => _EvTvLearningMenuContentState();
}

class _EvTvLearningMenuContentState extends State<EvTvLearningMenuContent> {
  late EvTvLearningController _learn;
  final List<FocusNode> _nodes = [];
  bool _inSettings = false;
  bool _pendingFocusReset = true;

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
    widget.controller.menuBackHook = _handleMenuBack;
  }

  @override
  void didUpdateWidget(EvTvLearningMenuContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      if (oldWidget.controller.menuBackHook == _handleMenuBack) oldWidget.controller.menuBackHook = null;
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
      widget.controller.menuBackHook = _handleMenuBack;
    }
  }

  bool _handleMenuBack() {
    if (!_inSettings) return false;
    setState(() { _inSettings = false; _pendingFocusReset = true; });
    return true;
  }

  void _syncNodes(int count) {
    final resized = evTvResizeFocusNodes(_nodes, count, 'ev_tv_learn_menu_opt');
    if (resized || _pendingFocusReset) {
      _pendingFocusReset = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _nodes.isNotEmpty && evTvFocusUsable(_nodes.first)) {
          _nodes.first.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    if (widget.controller.menuBackHook == _handleMenuBack) widget.controller.menuBackHook = null;
    _learn.detachHost();
    for (final n in _nodes) { n.dispose(); }
    super.dispose();
  }

  void _openVocab(BuildContext context) {
    final c = widget.controller, tvScope = EvTvScope.maybeOf(context), nav = Navigator.maybeOf(context);
    widget.onDismiss();
    if (c.learningMode.value) {
      _learn.openVocab();
      return;
    }
    if (nav != null) {
      final wasPlaying = c.snapshot.value.phase == PlaybackPhase.playing;
      if (wasPlaying) unawaited(c.session.pause());
      unawaited(nav.push<VocabEntry?>(PageRouteBuilder<VocabEntry?>(
        pageBuilder: (pageCtx, _, _) {
          Widget page = EvThemeScope(themeMode: ThemeMode.cinema, clock: c.clock, child: EvTvVocabPage(
            services: c.services, inPlayer: true,
            onBack: () => Navigator.maybeOf(pageCtx)?.pop(),
            onJumpToClip: (entry) => Navigator.maybeOf(pageCtx)?.pop<VocabEntry>(entry),
          ));
          if (tvScope != null) {
            page = EvTvHoldScrollScope(controller: tvScope.holdScroll, child: EvTvScope(
              services: tvScope.services, nav: tvScope.nav, holdScroll: tvScope.holdScroll,
              requestTopBarFocus: tvScope.requestTopBarFocus, reportActivity: tvScope.reportActivity, child: page,
            ));
          }
          return page;
        },
        transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero,
      )).then((jumped) {
        if (c.isDisposed) return;
        if (jumped == null) { if (wasPlaying) unawaited(c.session.resume()); }
        else { evTvJumpToVocabClip(nav.mounted ? nav.context : null, c, jumped); }
      }));
    } else {
      c.setLearningMode(true);
      _learn.openVocab();
    }
  }

  Future<void> _toggleExamTag(ExamTag tag) async {
    final prefs = _learn.preferences;
    if (prefs == null) return;
    final cur = prefs.current;
    final next = Set<ExamTag>.from(cur.learningFocusTags);
    if (!next.add(tag)) next.remove(tag);
    await prefs.update(cur.copyWith(learningFocusTags: next));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, scale = EvTvScale.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c.learningMode, _learn.vocabVersion, _learn.maskMode, _learn.autoPause]),
      builder: (ctx, _) => _inSettings ? _buildSettings(ctx, scale) : _buildMain(ctx),
    );
  }

  Widget _buildMain(BuildContext context) {
    final c = widget.controller, inLearning = c.learningMode.value, count = _learn.vocab.length;
    _syncNodes(3);
    var cur = 0;
    EvTvPlayerMenuOption opt(Key key, EvIconData icon, String title, {String? sub, String? tag, bool chev = false, required VoidCallback tap}) {
      final i = cur++;
      return EvTvPlayerMenuOption(
        key: key, focusNode: _nodes[i], icon: icon, title: title, subtitle: sub, tag: tag, showChevron: chev,
        onActivity: c.reportActivity, onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: widget.onDismiss), onSelect: tap,
      );
    }
    return Column(key: const Key('ev_tv_learn_menu_main'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!inLearning) opt(const Key('ev_tv_learn_menu_enter'), EvIcons.learn, '进入外语学习', sub: '句级复读 · 遮罩译文 · 逐词查词', tap: () { c.setLearningMode(true); widget.onDismiss(); }),
      opt(const Key('ev_tv_learn_menu_vocab'), EvIcons.book, '生词本', tag: '$count', chev: true, tap: () => _openVocab(context)),
      opt(const Key('ev_tv_learn_menu_settings'), EvIcons.gear, '学习设置', chev: true, tap: () => setState(() { _inSettings = true; _pendingFocusReset = true; })),
      if (inLearning) ...[
        const EvTvPlayerMenuSep(),
        opt(const Key('ev_tv_learn_menu_exit'), EvIcons.x, '退出外语学习', tap: () { c.setLearningMode(false); widget.onDismiss(); }),
      ],
    ]);
  }

  Widget _buildSettings(BuildContext context, EvTvScale scale) {
    final c = widget.controller, focusTags = _learn.focusTags;
    const examList = ExamTag.values;
    _syncNodes(2 + examList.length);
    void onBack() => setState(() { _inSettings = false; _pendingFocusReset = true; });
    final maskLabel = switch (_learn.maskMode.value) {
      LearningMaskMode.foreignOnly => '遮罩译文',
      LearningMaskMode.blind => '盲听',
      LearningMaskMode.bilingual => '双语显示',
    };

    return Column(key: const Key('ev_tv_learn_menu_settings_view'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      EvTvPlayerMenuHeader(
        title: '学习设置',
        leading: EvIcon(EvIcons.left, size: scale.dp(18), color: const Color.fromRGBO(255, 255, 255, 0.62), forcePaper: false),
      ),
      EvTvPlayerMenuOption(
        key: const Key('ev_tv_learn_set_mask'), focusNode: _nodes[0],
        icon: EvIcons.mask, title: '遮罩模式', tag: maskLabel, currentAccent: _learn.maskMode.value != LearningMaskMode.bilingual,
        onActivity: c.reportActivity, onKeyEvent: (_, e) => evTvMenuListKey(_nodes, 0, e, onBack: onBack),
        onSelect: _learn.cycleMaskMode,
      ),
      EvTvPlayerMenuOption(
        key: const Key('ev_tv_learn_set_autopause'), focusNode: _nodes[1],
        icon: EvTvPlayerIcons.stopEnd, title: '句末自动暂停', tag: _learn.autoPause.value ? '开' : '关',
        checked: _learn.autoPause.value, currentAccent: _learn.autoPause.value,
        onActivity: c.reportActivity, onKeyEvent: (_, e) => evTvMenuListKey(_nodes, 1, e, onBack: onBack),
        onSelect: _learn.toggleAutoPause,
      ),
      const EvTvPlayerMenuSep(),
      const EvTvPlayerMenuHeader(title: '关注考试标签'),
      for (var i = 0; i < examList.length; i++) Builder(builder: (_) {
        final tag = examList[i], idx = 2 + i, on = focusTags.contains(tag);
        return EvTvPlayerMenuOption(
          key: Key('ev_tv_learn_tag_${tag.name}'), focusNode: _nodes[idx],
          checked: on, currentAccent: on, title: tag.label,
          onActivity: c.reportActivity, onKeyEvent: (_, e) => evTvMenuListKey(_nodes, idx, e, onBack: onBack),
          onSelect: () => unawaited(_toggleExamTag(tag)),
        );
      }),
    ]);
  }
}
