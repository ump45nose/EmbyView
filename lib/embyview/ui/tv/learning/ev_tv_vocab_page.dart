import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_button.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_states.dart';

enum _TvVocabFilter { all, review, mastered }

const _kTabular = [FontFeature.tabularFigures()];

/// Full-screen TV Vocabulary Notebook (`生词本`) for standalone route and in-player overlay.
class EvTvVocabPage extends StatefulWidget {
  const EvTvVocabPage({
    super.key, this.services, this.learning, this.inPlayer = false, this.onBack, this.onJumpToClip,
  });

  final EmbyViewServices? services;
  final EmbyViewLearning? learning;
  final bool inPlayer;
  final VoidCallback? onBack;
  final void Function(VocabEntry entry)? onJumpToClip;

  @override
  State<EvTvVocabPage> createState() => _EvTvVocabPageState();
}

class _EvTvVocabPageState extends State<EvTvVocabPage> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_vocab_scope');
  final _filterNodes = List.generate(3, (i) => FocusNode(debugLabel: 'ev_tv_vocab_filter_$i'));
  final _speakNode = FocusNode(debugLabel: 'ev_tv_vocab_speak');
  final _masterNode = FocusNode(debugLabel: 'ev_tv_vocab_master');
  final _jumpNode = FocusNode(debugLabel: 'ev_tv_vocab_jump');
  final _deleteNode = FocusNode(debugLabel: 'ev_tv_vocab_delete');
  final List<FocusNode> _rowNodes = [];
  final _filter = ValueNotifier<_TvVocabFilter>(_TvVocabFilter.all);
  final _selectedId = ValueNotifier<String?>(null);
  final _notice = ValueNotifier<String?>(null);
  Timer? _noticeTimer;
  bool _initialFocusDone = false;

  EmbyViewServices? get _services => widget.services ?? EvTvScope.maybeOf(context)?.services;
  EmbyViewLearning? get _learning => widget.learning ?? _services?.learning;
  Set<ExamTag> get _focusTags => _services?.preferences.current.learningFocusTags ?? defaultLearningFocusTags;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_learning != null) unawaited(_learning!.load().catchError((_) {}));
      if (!_initialFocusDone) {
        _initialFocusDone = true;
        final t = _rowNodes.isNotEmpty ? _rowNodes.first : _filterNodes.first;
        if (evTvFocusUsable(t)) t.requestFocus();
      }
    });
  }

  void _syncRowNodes(int count) {
    final resized = evTvResizeFocusNodes(_rowNodes, count, 'ev_tv_vocab_row');
    if (resized || count == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (count == 0) {
          if (!_filterNodes.any((n) => n.hasFocus)) {
            final t = _filterNodes[_filter.value.index];
            if (evTvFocusUsable(t)) t.requestFocus();
          }
        } else if (!_scope.hasFocus) {
          final t = _rowNodes.first;
          if (evTvFocusUsable(t)) t.requestFocus();
        }
      });
    }
  }

  void _showNotice(String msg) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    _notice.value = msg;
    _noticeTimer = Timer(const Duration(seconds: 3), () { if (mounted) _notice.value = null; });
  }

  void _handleBack() {
    if (widget.onBack != null) { widget.onBack!(); return; }
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) nav.pop();
  }

  void _jumpToClip(VocabEntry e) {
    if (widget.onJumpToClip != null) { widget.onJumpToClip!(e); return; }
    final open = _services?.openPlayer;
    if (open != null && e.itemId.isNotEmpty) {
      unawaited(open(context, PlayTarget(itemId: e.itemId, startAt: e.timestamp, episodeNumber: e.episodeNumber)));
    }
  }

  Future<void> _run(Future<void> Function(EmbyViewLearning svc) op, String ok, String err) async {
    final svc = _learning;
    if (svc == null) return;
    try { await op(svc); if (ok.isNotEmpty) _showNotice(ok); }
    catch (e) { _showNotice(e is EmbyViewFailure ? e.reason : err); }
  }

  List<VocabEntry> _filtered(List<VocabEntry> all, _TvVocabFilter f) => switch (f) {
    _TvVocabFilter.all => all,
    _TvVocabFilter.review => [for (final e in all) if (!e.mastered) e],
    _TvVocabFilter.mastered => [for (final e in all) if (e.mastered) e],
  };

  @override
  void dispose() {
    _noticeTimer?.cancel();
    for (final n in [..._filterNodes, ..._rowNodes, _speakNode, _masterNode, _jumpNode, _deleteNode]) { n.dispose(); }
    _filter.dispose(); _selectedId.dispose(); _notice.dispose(); _scope.dispose();
    super.dispose();
  }

  KeyEventResult _filterKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.left && idx > 0) { _filterNodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right && idx + 1 < _filterNodes.length) { _filterNodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down && _rowNodes.isNotEmpty) { _rowNodes.first.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _handleBack(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  KeyEventResult _rowKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.up) { (idx > 0 ? _rowNodes[idx - 1] : _filterNodes[_filter.value.index]).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down && idx + 1 < _rowNodes.length) { _rowNodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right && evTvFocusUsable(_speakNode)) { _speakNode.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _handleBack(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  KeyEventResult _actionKey(int idx, List<FocusNode> nodes, List<VocabEntry> visible, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.left) {
      if (idx > 0) { nodes[idx - 1].requestFocus(); }
      else {
        final ci = visible.indexWhere((v) => v.id == _selectedId.value);
        final t = ci >= 0 && ci < _rowNodes.length ? _rowNodes[ci] : _rowNodes.firstOrNull;
        if (evTvFocusUsable(t)) t!.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right && idx + 1 < nodes.length) { nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) { _filterNodes[_filter.value.index].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _handleBack(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), svc = _learning;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) { if (!didPop) _handleBack(); },
      child: FocusScope(
        node: _scope, autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
            _handleBack();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ColoredBox(
        key: const Key('ev_tv_vocab_page'),
        color: widget.inPlayer ? const Color.fromRGBO(9, 9, 11, 0.96) : theme.bg,
        child: Padding(
          padding: scale.safePadding,
          child: StreamBuilder<List<VocabEntry>>(
            stream: svc?.vocabChanges, initialData: svc?.vocab ?? const [],
            builder: (_, snap) {
              final all = snap.data ?? svc?.vocab ?? const [];
              final mastered = all.where((e) => e.mastered).length, review = all.length - mastered;
              return ValueListenableBuilder<_TvVocabFilter>(
                valueListenable: _filter,
                builder: (_, activeFilter, _) {
                  final visible = _filtered(all, activeFilter);
                  _syncRowNodes(visible.length);
                  if (visible.isEmpty) { if (_selectedId.value != null) _selectedId.value = null; }
                  else if (_selectedId.value == null || !visible.any((e) => e.id == _selectedId.value)) { _selectedId.value = visible.first.id; }

                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Text('生词本', key: const Key('ev_tv_vocab_title'), style: theme.displayStyle(scale.displayFont(46), color: theme.ink)),
                      SizedBox(width: scale.dp(20)),
                      Text('共 ${all.length} 词 · 未掌握 $review · 已掌握 $mastered', key: const Key('ev_tv_vocab_stats'),
                        style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink3).copyWith(fontFeatures: _kTabular)),
                      const Spacer(),
                      ValueListenableBuilder<String?>(valueListenable: _notice, builder: (_, msg, _) => msg == null ? const SizedBox.shrink() : Container(
                        key: const Key('ev_tv_vocab_notice'), padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
                        decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(999)),
                        child: Text(msg, style: theme.bodyStyle(scale.auxFont(20), color: theme.brand, fontWeight: FontWeight.w600)),
                      )),
                    ]),
                    SizedBox(height: scale.dp(20)),
                    _buildFilterRow(theme, scale, activeFilter, all.length, review, mastered),
                    SizedBox(height: scale.dp(22)),
                    Expanded(
                      child: visible.isEmpty
                          ? Center(child: EvTvEmptyState(
                              title: all.isEmpty ? '还没有收藏生词' : '当前筛选下没有词条',
                              description: all.isEmpty ? '在播放时进入外语学习，按 ▲ 查词并加入生词本。' : '切换到「全部」查看已收藏词条。',
                            ))
                          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(flex: 44, child: RepaintBoundary(child: _buildList(theme, scale, visible))),
                              SizedBox(width: scale.dp(26)),
                              Expanded(flex: 56, child: RepaintBoundary(
                                child: ValueListenableBuilder<String?>(
                                  valueListenable: _selectedId,
                                  builder: (_, selId, _) => _buildDetail(theme, scale, visible.where((e) => e.id == selId).firstOrNull ?? visible.first, visible),
                                ),
                              )),
                            ]),
                    ),
                    SizedBox(height: scale.dp(14)),
                    Row(children: [
                      for (final (cap, txt) in [('▲ ▼', '选词'), ('◀ ▶', '切操作'), ('OK', '执行'), ('返回', widget.inPlayer ? '回到播放' : '返回')]) ...[
                        EvTvKeyCap(label: cap), SizedBox(width: scale.dp(8)),
                        Text(txt, style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3)), SizedBox(width: scale.dp(22)),
                      ],
                    ]),
                  ]);
                },
              );
            },
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildFilterRow(EvTheme theme, EvTvScale scale, _TvVocabFilter active, int total, int review, int mastered) {
    final defs = [
      (_TvVocabFilter.all, '全部', total, 'ev_tv_vocab_filter_all'),
      (_TvVocabFilter.review, '未掌握', review, 'ev_tv_vocab_filter_review'),
      (_TvVocabFilter.mastered, '已掌握', mastered, 'ev_tv_vocab_filter_mastered'),
    ];
    return Row(children: [
      for (var i = 0; i < defs.length; i++) ...[
        if (i > 0) SizedBox(width: scale.dp(12)),
        EvTvFocusable(
          key: Key(defs[i].$4), kind: EvTvFocusKind.tab, focusNode: _filterNodes[i], semanticLabel: '${defs[i].$2} ${defs[i].$3}',
          onKeyEvent: (_, e) => _filterKey(i, e), onSelect: () => _filter.value = defs[i].$1,
          builder: (_, focused) {
            final sel = active == defs[i].$1;
            final bg = focused ? EvTvFocusStyle.invertedBg(theme) : (sel ? theme.fill3 : theme.fill);
            final fg = focused ? EvTvFocusStyle.invertedFg(theme) : (sel ? theme.ink : theme.ink2);
            return AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(50),
              padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(defs[i].$2, style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: fg)),
                SizedBox(width: scale.dp(8)),
                Text('${defs[i].$3}', style: theme.bodyStyle(scale.auxFont(19), color: fg.withValues(alpha: fg.a * 0.72)).copyWith(fontFeatures: _kTabular)),
              ]),
            );
          },
        ),
      ],
    ]);
  }

  static String _clipMeta(VocabEntry e) =>
      [if (e.itemTitle.isNotEmpty) e.itemTitle, if (e.episodeLabel.isNotEmpty) e.episodeLabel, evTvFormatCueTime(e.timestamp)].join(' · ');

  Widget _buildList(EvTheme theme, EvTvScale scale, List<VocabEntry> entries) => ListView.separated(
    key: const Key('ev_tv_vocab_list'), itemCount: entries.length, separatorBuilder: (_, _) => SizedBox(height: scale.dp(10)),
    itemBuilder: (_, i) {
      final entry = entries[i];
      return ValueListenableBuilder<String?>(
        valueListenable: _selectedId,
        builder: (_, selId, _) {
          final selected = selId == entry.id;
          return EvTvFocusable(
            key: Key('ev_tv_vocab_item_${entry.id}'), kind: EvTvFocusKind.button, enableScale: false,
            focusNode: _rowNodes[i], semanticLabel: '${entry.word} ${entry.meaning}',
            onFocusChange: (f) { if (f) _selectedId.value = entry.id; }, onKeyEvent: (_, e) => _rowKey(i, e),
            onSelect: () { _selectedId.value = entry.id; if (evTvFocusUsable(_speakNode)) _speakNode.requestFocus(); },
            builder: (_, focused) {
              final bg = focused ? EvTvFocusStyle.invertedBg(theme) : (selected ? theme.fill2 : theme.fill);
              final fg = focused ? EvTvFocusStyle.invertedFg(theme) : theme.ink, subFg = focused ? fg.withValues(alpha: 0.66) : theme.ink3;
              final meaning = (entry.contextMeaning.isNotEmpty ? entry.contextMeaning : entry.meaning).replaceAll('\n', ' · ');
              return AnimatedContainer(
                duration: EvDurations.fast, curve: EvCurves.out, padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(14)),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(16)),
                  border: Border.all(color: focused ? bg : (selected ? theme.line : const Color(0x00000000))),
                  boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Flexible(child: Text(entry.word, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.displayStyle(scale.bodyFont(27), color: fg))),
                    if (entry.phonetic.isNotEmpty) ...[SizedBox(width: scale.dp(10)), Text(entry.phonetic, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: subFg))],
                    const Spacer(),
                    if (entry.mastered) Container(
                      padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(3)),
                      decoration: BoxDecoration(color: focused ? fg.withValues(alpha: 0.14) : evTvOkColor(theme).withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                      child: Text('已掌握', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: focused ? fg : evTvOkColor(theme), height: 1.0)),
                    ),
                  ]),
                  if (meaning.isNotEmpty) ...[SizedBox(height: scale.dp(5)), Text(meaning, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(22), color: focused ? fg.withValues(alpha: 0.84) : theme.ink2))],
                  SizedBox(height: scale.dp(5)),
                  Text(_clipMeta(entry), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: subFg).copyWith(fontFeatures: _kTabular)),
                ]),
              );
            },
          );
        },
      );
    },
  );

  Widget _buildDetail(EvTheme theme, EvTvScale scale, VocabEntry entry, List<VocabEntry> visible) {
    final tags = visibleExamTags(entry.examTags, _focusTags), band = frequencyBandLabel(entry.frequencyRank);
    final canJump = entry.itemId.isNotEmpty && (widget.onJumpToClip != null || _services?.openPlayer != null);
    final actionNodes = [_speakNode, _masterNode, if (canJump) _jumpNode, _deleteNode];

    return EvTvGlass(
      key: const Key('ev_tv_vocab_detail'), solid: true, borderRadius: BorderRadius.circular(scale.dp(24)), padding: EdgeInsets.all(scale.dp(30)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Flexible(child: Text(entry.word, style: theme.displayStyle(scale.displayFont(42), color: theme.ink))),
          if (entry.phonetic.isNotEmpty) ...[SizedBox(width: scale.dp(14)), Text(entry.phonetic, style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink3))],
          if (entry.partOfSpeech.isNotEmpty) ...[SizedBox(width: scale.dp(12)), Text(entry.partOfSpeech, style: theme.bodyStyle(scale.auxFont(20), color: theme.brand, fontWeight: FontWeight.w600))],
        ]),
        if (tags.isNotEmpty || band != null || entry.collins > 0) ...[
          SizedBox(height: scale.dp(12)),
          Wrap(spacing: scale.dp(8), runSpacing: scale.dp(8), children: [
            for (final t in tags) EvTvChip(label: t.label),
            if (entry.collins > 0) EvTvChip(label: '柯林斯 ${'★' * entry.collins.clamp(1, 5)}'),
            if (band != null) EvTvChip(label: band),
          ]),
        ],
        SizedBox(height: scale.dp(18)),
        Expanded(
          child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (entry.contextMeaning.isNotEmpty) ...[Text(entry.contextMeaning, style: theme.bodyStyle(scale.bodyFont(25), fontWeight: FontWeight.w600, color: theme.ink, height: 1.45)), SizedBox(height: scale.dp(10))],
            if (entry.meaning.isNotEmpty && entry.meaning != entry.contextMeaning) ...[Text(entry.meaning, style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink2, height: 1.5)), SizedBox(height: scale.dp(14))],
            if (entry.sentenceForeign.isNotEmpty) Container(
              padding: EdgeInsets.all(scale.dp(18)), decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(16))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(entry.sentenceForeign, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w500, color: theme.ink, height: 1.45)),
                if (entry.sentenceTranslation?.trim().isNotEmpty == true) ...[SizedBox(height: scale.dp(6)), Text(entry.sentenceTranslation!.trim(), style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3, height: 1.4))],
                SizedBox(height: scale.dp(10)),
                Text(_clipMeta(entry), style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3).copyWith(fontFeatures: _kTabular)),
              ]),
            ),
            if (entry.collocations.isNotEmpty) ...[SizedBox(height: scale.dp(12)), Text('常见搭配：${entry.collocations.take(4).join(' · ')}', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink2, height: 1.45))],
            if (entry.notes.isNotEmpty) ...[SizedBox(height: scale.dp(8)), Text(entry.notes, style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3, height: 1.45))],
          ])),
        ),
        SizedBox(height: scale.dp(18)),
        Wrap(spacing: scale.dp(12), runSpacing: scale.dp(10), children: [
          EvTvButton.secondary(key: const Key('ev_tv_vocab_btn_speak'), focusNode: _speakNode, icon: EvIcons.vol, label: '发音',
            onKeyEvent: (_, e) => _actionKey(0, actionNodes, visible, e), onPressed: () => unawaited(_run((s) => s.speak(entry.word, language: 'en'), '', '当前设备不支持发音'))),
          EvTvButton.primary(key: const Key('ev_tv_vocab_btn_mastered'), focusNode: _masterNode, icon: EvIcons.check,
            label: entry.mastered ? '取消已掌握' : '标已掌握', onKeyEvent: (_, e) => _actionKey(1, actionNodes, visible, e),
            onPressed: () => unawaited(_run((s) => s.setMastered(entry.id, !entry.mastered), !entry.mastered ? '已将「${entry.word}」标为已掌握' : '已将「${entry.word}」移回待复习', '更新失败，请重试'))),
          if (canJump) EvTvButton.secondary(key: const Key('ev_tv_vocab_btn_jump'), focusNode: _jumpNode, icon: EvIcons.play, label: '回看原片',
            onKeyEvent: (_, e) => _actionKey(2, actionNodes, visible, e), onPressed: () => _jumpToClip(entry)),
          EvTvButton.secondary(key: const Key('ev_tv_vocab_btn_delete'), focusNode: _deleteNode, icon: EvIcons.x, label: '删除',
            onKeyEvent: (_, e) => _actionKey(actionNodes.length - 1, actionNodes, visible, e),
            onPressed: () => unawaited(_run((s) => s.removeVocab(entry.id), '已删除「${entry.word}」', '删除失败，请重试'))),
        ]),
      ]),
    );
  }
}
