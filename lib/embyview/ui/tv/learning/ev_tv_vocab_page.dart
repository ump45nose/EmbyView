import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_states.dart';

enum _TvVocabFilter { all, review, mastered }
enum _TvVocabSort { recent, frequency }

const _kTabular = [FontFeature.tabularFigures()];
const _kPaperBorder = Color(0xFFE8E6DC), _kPaperSubFill = Color(0xFFF3F1EA), _kPaperTagBg = Color(0xFFF6ECE6);
const _kPaperClearMuted = Color(0xFF66655F), _kWhite = Color(0xFFFFFFFF), _kClear = Color(0x00000000);
Color _w(double a) => Color.fromRGBO(255, 255, 255, a);

/// TV Vocabulary Notebook (`生词本`, `b16`, `b17`) for browse route and solid
/// full-screen in-player overlay. Zero desktop export, zero `BackdropFilter`, zero legacy fonts.
class EvTvVocabPage extends StatefulWidget {
  const EvTvVocabPage({
    super.key, this.services, this.learning, this.playerController,
    this.inPlayer = false, this.onBack, this.onJumpToClip,
  });
  final EmbyViewServices? services;
  final EmbyViewLearning? learning;
  final EvTvPlayerController? playerController;
  final bool inPlayer;
  final VoidCallback? onBack;
  final void Function(VocabEntry entry)? onJumpToClip;
  @override
  State<EvTvVocabPage> createState() => _EvTvVocabPageState();
}

class _EvTvVocabPageState extends State<EvTvVocabPage> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_vocab_scope');
  final _backPlayNode = FocusNode(debugLabel: 'ev_tv_vocab_back_play');
  final _filterNodes = List.generate(3, (i) => FocusNode(debugLabel: 'ev_tv_vocab_filter_$i'));
  final _searchNode = FocusNode(debugLabel: 'ev_tv_vocab_search');
  final _clearSearchNode = FocusNode(debugLabel: 'ev_tv_vocab_search_clear');
  final _sortNodes = [FocusNode(debugLabel: 'ev_tv_vocab_sort_recent'), FocusNode(debugLabel: 'ev_tv_vocab_sort_freq')];
  final _queryCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final Map<String, FocusNode> _confirmDeleteNodes = {}, _cancelDeleteNodes = {}, _deleteBtnNodes = {};
  _TvVocabFilter _filter = _TvVocabFilter.all;
  _TvVocabSort _sort = _TvVocabSort.recent;
  ExamTag? _selectedTag;
  String? _selectedFilm, _confirmDeleteId, _notice;
  final Set<String> _expandedIds = {}, _enrichingIds = {};
  final Map<String, String> _enrichErrors = {};
  Timer? _noticeTimer;
  bool _initialFocusDone = false;

  EmbyViewServices? get _services => widget.services ?? EvTvScope.maybeOf(context)?.services;
  EmbyViewLearning? get _learning => widget.learning ?? _services?.learning;

  @override
  void initState() {
    super.initState();
    _queryCtrl.addListener(_onQueryChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_learning != null) unawaited(_learning!.load().catchError((_) {}));
      if (!_initialFocusDone) {
        _initialFocusDone = true;
        if (evTvFocusUsable(_filterNodes.first)) _filterNodes.first.requestFocus();
      }
    });
  }

  void _onQueryChanged() { if (mounted) setState(() {}); }

  void _showNotice(String msg) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = msg);
    _noticeTimer = Timer(const Duration(seconds: 4), () { if (mounted) setState(() => _notice = null); });
  }

  void _handleBack() {
    if (_confirmDeleteId != null) {
      final id = _confirmDeleteId!;
      setState(() => _confirmDeleteId = null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final node = _deleteBtnNodes[id];
        if (mounted && evTvFocusUsable(node)) node!.requestFocus();
      });
      return;
    }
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

  Future<void> _enrichEntry(VocabEntry entry) async {
    final svc = _learning;
    if (svc == null || _enrichingIds.contains(entry.id)) return;
    setState(() { _enrichingIds.add(entry.id); _enrichErrors.remove(entry.id); });
    try {
      final ai = await svc.lookupWord(entry.word, sentence: entry.sentenceForeign.isNotEmpty ? entry.sentenceForeign : entry.word, translation: entry.sentenceTranslation, mediaTitle: entry.itemTitle);
      await svc.saveVocab(entry.withLookup(ai));
      if (mounted) { setState(() { _enrichingIds.remove(entry.id); _expandedIds.add(entry.id); }); _showNotice('已补全「${entry.word}」的 AI 讲解'); }
    } catch (e) {
      final reason = e is EmbyViewFailure ? e.reason : 'AI 讲解补全失败，请重试';
      if (mounted) { setState(() { _enrichingIds.remove(entry.id); _enrichErrors[entry.id] = reason; }); _showNotice(reason); }
    }
  }

  void _startDeleteConfirm(String id) {
    setState(() => _confirmDeleteId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cancelNode = _cancelDeleteNodes[id];
      if (mounted && evTvFocusUsable(cancelNode)) cancelNode!.requestFocus();
    });
  }

  FocusNode _confirmNodeFor(String id) => _confirmDeleteNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_vocab_del_ok_$id'));
  FocusNode _cancelNodeFor(String id) => _cancelDeleteNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_vocab_del_cancel_$id'));
  FocusNode _deleteNodeFor(String id) => _deleteBtnNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_vocab_del_btn_$id'));

  List<VocabEntry> _filterAndSort(List<VocabEntry> all) {
    final q = _queryCtrl.text.trim().toLowerCase();
    final out = <VocabEntry>[];
    for (final e in all) {
      if (_filter == _TvVocabFilter.review && e.mastered) continue;
      if (_filter == _TvVocabFilter.mastered && !e.mastered) continue;
      if (_selectedTag != null && !e.examTags.contains(_selectedTag)) continue;
      if (_selectedFilm != null && e.itemTitle != _selectedFilm) continue;
      if (q.isNotEmpty && !'${e.word} ${e.meaning} ${e.contextMeaning} ${e.sentenceForeign} ${e.itemTitle}'.toLowerCase().contains(q)) continue;
      out.add(e);
    }
    if (_sort == _TvVocabSort.frequency) {
      out.sort((a, b) {
        final cmp = (a.frequencyRank ?? 999999).compareTo(b.frequencyRank ?? 999999);
        return cmp != 0 ? cmp : b.createdAt.compareTo(a.createdAt);
      });
    } else {
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return out;
  }

  String _playingBannerText() {
    final snap = widget.playerController?.snapshot.value;
    if (snap == null) return '正在播放';
    final item = snap.item, series = item?.seriesName?.trim() ?? '', title = item?.title.trim() ?? '';
    final name = series.isNotEmpty ? (item?.episodeNumber != null ? '$series 第 ${item!.episodeNumber} 集' : series) : title;
    return ['正在播放', if (name.isNotEmpty) name, evTvFormatCueTime(snap.position)].join(' · ');
  }

  static String _clipMeta(VocabEntry e) => [if (e.itemTitle.isNotEmpty) e.itemTitle, if (e.episodeLabel.isNotEmpty) e.episodeLabel, evTvFormatCueTime(e.timestamp)].join(' · ');

  @override
  void dispose() {
    _noticeTimer?.cancel(); _queryCtrl.removeListener(_onQueryChanged); _queryCtrl.dispose(); _scrollCtrl.dispose();
    for (final n in [_backPlayNode, ..._filterNodes, _searchNode, _clearSearchNode, ..._sortNodes, ..._confirmDeleteNodes.values, ..._cancelDeleteNodes.values, ..._deleteBtnNodes.values]) { n.dispose(); }
    _scope.dispose(); super.dispose();
  }

  void _focusTopExit() {
    if (widget.inPlayer) { if (evTvFocusUsable(_backPlayNode)) _backPlayNode.requestFocus(); }
    else { EvTvScope.maybeOf(context)?.requestTopBarFocus(); }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), isPaper = tokens.isPaper, svc = _learning;
    return PopScope(
      canPop: false, onPopInvokedWithResult: (didPop, _) { if (!didPop) _handleBack(); },
      child: FocusScope(
        node: _scope, autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              EvTvGamepadMapper.resolveEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused()) == EvTvAction.back) {
            _handleBack();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ColoredBox(
          key: const Key('ev_tv_vocab_page'),
          color: widget.inPlayer ? (isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D)) : theme.bg,
          child: StreamBuilder<List<VocabEntry>>(
            stream: svc?.vocabChanges, initialData: svc?.vocab ?? const [],
            builder: (_, snap) {
              final all = snap.data ?? svc?.vocab ?? const [];
              final masteredCount = all.where((e) => e.mastered).length, reviewCount = all.length - masteredCount;
              final visible = _filterAndSort(all);
              final tagCounts = <ExamTag, int>{}, filmCounts = <String, int>{};
              for (final e in all) {
                for (final t in e.examTags) { tagCounts[t] = (tagCounts[t] ?? 0) + 1; }
                if (e.itemTitle.trim().isNotEmpty) filmCounts[e.itemTitle] = (filmCounts[e.itemTitle] ?? 0) + 1;
              }
              const coreTags = [ExamTag.gre, ExamTag.toefl, ExamTag.ielts, ExamTag.cet6, ExamTag.cet4, ExamTag.ky];

              return SingleChildScrollView(
                controller: _scrollCtrl,
                padding: EdgeInsets.fromLTRB(scale.dp(widget.inPlayer ? 120 : 186), scale.dp(widget.inPlayer ? 48 : 146), scale.dp(widget.inPlayer ? 120 : 186), scale.dp(72)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (widget.inPlayer) ...[_buildInPlayerHeader(theme, tokens, scale, isPaper), SizedBox(height: scale.dp(24))],
                  _buildHeader(theme, tokens, scale, isPaper, all.length, reviewCount, masteredCount),
                  SizedBox(height: scale.dp(24)),
                  _buildPrimaryFilterRow(theme, tokens, scale, isPaper, all.length, reviewCount, masteredCount),
                  if (all.isNotEmpty) ...[
                    SizedBox(height: scale.dp(16)),
                    _buildTagAndSortRow(theme, tokens, scale, isPaper, all.length, coreTags, tagCounts),
                    if (filmCounts.isNotEmpty) ...[SizedBox(height: scale.dp(14)), _buildFilmRow(theme, tokens, scale, isPaper, all.length, filmCounts)],
                  ],
                  SizedBox(height: scale.dp(26)),
                  if (visible.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: scale.dp(72)),
                      child: Center(child: EvTvEmptyState(
                        title: all.isEmpty ? '生词本还是空的' : '没有符合筛选条件的生词',
                        description: all.isEmpty ? '播放影片时按遥控器 ← 开启外语学习，按 ↑ 即可逐词或语音查词并收藏到这里。' : '试试清空搜索关键词或切换筛选标签。',
                      )),
                    )
                  else _buildTwoColGrid(theme, tokens, scale, isPaper, visible),
                ]),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildInPlayerHeader(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) => Row(children: [
    EvTvFocusable(
      key: const Key('ev_tv_vocab_back_play'), kind: EvTvFocusKind.button, enableScale: false,
      focusNode: _backPlayNode, semanticLabel: '返回播放', onSelect: _handleBack,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (isPaper ? _kWhite : _w(0.10));
        final fg = focused ? tokens.focusFg : tokens.ink;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(54), padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999),
            border: Border.all(color: focused ? bg : (isPaper ? _kPaperBorder : _w(0.16))), boxShadow: focused ? tokens.focusRing(scale) : null),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(EvIcons.left, size: scale.type.icon(scale.type.aux), color: fg, forcePaper: isPaper),
            SizedBox(width: scale.dp(8)),
            Text('返回播放', maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
          ]),
        );
      },
    ),
    SizedBox(width: scale.dp(20)),
    Expanded(child: Text(_playingBannerText(), key: const Key('ev_tv_vocab_playing_meta'), maxLines: 1, overflow: TextOverflow.ellipsis,
      style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.68)).copyWith(fontFeatures: _kTabular))),
  ]);

  Widget _buildHeader(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, int total, int review, int mastered) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('生词本', key: const Key('ev_tv_vocab_title'), style: theme.displayStyle(scale.display(54), color: tokens.ink, height: 1.12)),
        SizedBox(height: scale.dp(8)),
        Text('共 $total 条记录 · 待复习 $review · 已掌握 $mastered', key: const Key('ev_tv_vocab_stats'),
          style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.66), height: 1.2).copyWith(fontFeatures: _kTabular)),
      ])),
      if (_notice != null)
        Container(
          key: const Key('ev_tv_vocab_notice'), padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(10)),
          decoration: BoxDecoration(color: isPaper ? _kPaperSubFill : _w(0.12), borderRadius: BorderRadius.circular(999), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.14))),
          child: Text(_notice!, style: theme.bodyStyle(scale.type.aux, color: tokens.accent, fontWeight: FontWeight.w600)),
        ),
    ],
  );

  Widget _buildPrimaryFilterRow(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, int total, int review, int mastered) {
    final defs = [
      (_TvVocabFilter.all, '全部 ($total)', 'ev_tv_vocab_filter_all'),
      (_TvVocabFilter.review, '待复习 ($review)', 'ev_tv_vocab_filter_review'),
      (_TvVocabFilter.mastered, '已掌握 ($mastered)', 'ev_tv_vocab_filter_mastered'),
    ];
    return Row(children: [
      Container(
        padding: EdgeInsets.all(scale.dp(4)),
        decoration: BoxDecoration(color: isPaper ? _kPaperSubFill : _w(0.08), borderRadius: BorderRadius.circular(scale.dp(16)), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.12))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < defs.length; i++) ...[
            if (i > 0) SizedBox(width: scale.dp(4)),
            EvTvFocusable(
              key: Key(defs[i].$3), kind: EvTvFocusKind.tab, enableScale: false, focusNode: _filterNodes[i], semanticLabel: defs[i].$2,
              onSelect: () => setState(() => _filter = defs[i].$1),
              onKeyEvent: (_, e) {
                final a = EvTvGamepadMapper.resolveEvent(e);
                if (a == EvTvAction.up) { _focusTopExit(); return KeyEventResult.handled; }
                if (a == EvTvAction.left && i > 0) { _filterNodes[i - 1].requestFocus(); return KeyEventResult.handled; }
                if (a == EvTvAction.right) {
                  if (i + 1 < defs.length) { _filterNodes[i + 1].requestFocus(); }
                  else if (evTvFocusUsable(_searchNode)) { _searchNode.requestFocus(); }
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              builder: (_, focused) {
                final sel = _filter == defs[i].$1;
                final bg = focused ? tokens.focusBg : (sel ? (isPaper ? _kWhite : _w(0.18)) : _kClear);
                final fg = focused ? tokens.focusFg : (sel ? tokens.ink : (isPaper ? tokens.inkMuted : _w(0.74)));
                return AnimatedContainer(
                  duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(50), padding: EdgeInsets.symmetric(horizontal: scale.dp(20)), alignment: Alignment.center,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(12)), boxShadow: focused ? tokens.focusRing(scale) : null),
                  child: Text(defs[i].$2, maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.type.aux, fontWeight: (sel || focused) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0).copyWith(fontFeatures: _kTabular)),
                );
              },
            ),
          ],
        ]),
      ),
      const Spacer(),
      SizedBox(
        width: scale.dp(460),
        child: Row(children: [
          Expanded(child: EvTvVoiceTextField(
            key: const Key('ev_tv_vocab_search'), voice: _services?.voice, controller: _queryCtrl, focusNode: _searchNode,
            hintText: '说出或输入词条、释义...', onChanged: (_) => setState(() {}), onSubmitted: (_) => setState(() {}),
          )),
          if (_queryCtrl.text.isNotEmpty) ...[
            SizedBox(width: scale.dp(8)),
            EvTvFocusable(
              key: const Key('ev_tv_vocab_search_clear'), kind: EvTvFocusKind.button, enableScale: false,
              focusNode: _clearSearchNode, semanticLabel: '清空搜索', onSelect: () => setState(() => _queryCtrl.clear()),
              builder: (_, focused) => Container(
                width: scale.dp(48), height: scale.dp(48), alignment: Alignment.center,
                decoration: BoxDecoration(color: focused ? tokens.focusBg : (isPaper ? _kPaperSubFill : _w(0.10)), shape: BoxShape.circle),
                child: EvIcon(EvIcons.x, size: scale.type.iconButton(scale.dp(48)), color: focused ? tokens.focusFg : (isPaper ? _kPaperClearMuted : _w(0.76)), forcePaper: isPaper),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _buildTagAndSortRow(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, int total, List<ExamTag> coreTags, Map<ExamTag, int> tagCounts) {
    final sortDefs = [(_TvVocabSort.recent, '收藏时间', 'ev_tv_vocab_sort_recent'), (_TvVocabSort.frequency, '词频（常见优先）', 'ev_tv_vocab_sort_freq')];
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(child: Wrap(spacing: scale.dp(10), runSpacing: scale.dp(10), children: [
        _filterChip(key: const Key('ev_tv_vocab_tag_all'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
          label: '全部词表', count: total, selected: _selectedTag == null, onSelect: () => setState(() => _selectedTag = null)),
        for (final t in coreTags)
          _filterChip(key: Key('ev_tv_vocab_tag_${t.name}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
            label: t.label, count: tagCounts[t] ?? 0, selected: _selectedTag == t, onSelect: () => setState(() => _selectedTag = _selectedTag == t ? null : t)),
      ])),
      SizedBox(width: scale.dp(16)),
      Container(
        padding: EdgeInsets.all(scale.dp(4)),
        decoration: BoxDecoration(color: isPaper ? _kPaperSubFill : _w(0.08), borderRadius: BorderRadius.circular(scale.dp(14)), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.12))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < sortDefs.length; i++) ...[
            if (i > 0) SizedBox(width: scale.dp(4)),
            EvTvFocusable(
              key: Key(sortDefs[i].$3), kind: EvTvFocusKind.tab, enableScale: false, focusNode: _sortNodes[i], semanticLabel: sortDefs[i].$2,
              onSelect: () => setState(() => _sort = sortDefs[i].$1),
              builder: (_, focused) {
                final sel = _sort == sortDefs[i].$1;
                final bg = focused ? tokens.focusBg : (sel ? (isPaper ? _kWhite : _w(0.18)) : _kClear);
                final fg = focused ? tokens.focusFg : (sel ? tokens.ink : (isPaper ? tokens.inkMuted : _w(0.72)));
                return AnimatedContainer(
                  duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(46), padding: EdgeInsets.symmetric(horizontal: scale.dp(16)), alignment: Alignment.center,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(10)), boxShadow: focused ? tokens.focusRing(scale) : null),
                  child: Text(sortDefs[i].$2, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: (sel || focused) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0)),
                );
              },
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _buildFilmRow(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, int total, Map<String, int> filmCounts) => Wrap(
    spacing: scale.dp(10), runSpacing: scale.dp(10),
    children: [
      _filterChip(key: const Key('ev_tv_vocab_film_all'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
        label: '全部影片', count: total, selected: _selectedFilm == null, onSelect: () => setState(() => _selectedFilm = null)),
      for (final entry in filmCounts.entries)
        _filterChip(key: Key('ev_tv_vocab_film_${entry.key}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
          label: entry.key, count: entry.value, selected: _selectedFilm == entry.key,
          onSelect: () => setState(() => _selectedFilm = _selectedFilm == entry.key ? null : entry.key)),
    ],
  );

  Widget _filterChip({
    required Key key, required EvTheme theme, required EvTvTokens tokens, required EvTvScale scale,
    required bool isPaper, required String label, required int count, required bool selected, required VoidCallback onSelect,
  }) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, enableScale: false, semanticLabel: '$label $count', onSelect: onSelect,
    builder: (_, focused) {
      final bg = focused ? tokens.focusBg : (selected ? tokens.activeBg : (isPaper ? _kWhite : _w(0.08)));
      final fg = focused ? tokens.focusFg : (selected ? tokens.activeFg : (isPaper ? tokens.ink : _w(0.86)));
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(46), padding: EdgeInsets.symmetric(horizontal: scale.dp(18)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999),
          border: Border.all(color: focused || selected ? bg : (isPaper ? _kPaperBorder : _w(0.12))), boxShadow: focused ? tokens.focusRing(scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: (selected || focused) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0)),
          SizedBox(width: scale.dp(8)),
          Text('$count', maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, color: fg.withValues(alpha: 0.68), height: 1.0).copyWith(fontFeatures: _kTabular)),
        ]),
      );
    },
  );

  Widget _buildTwoColGrid(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, List<VocabEntry> visible) => Column(
    key: const Key('ev_tv_vocab_grid'), crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < visible.length; i += 2) ...[
        if (i > 0) SizedBox(height: scale.dp(22)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _buildVocabCard(theme, tokens, scale, isPaper, visible[i])),
          SizedBox(width: scale.dp(24)),
          Expanded(child: i + 1 < visible.length ? _buildVocabCard(theme, tokens, scale, isPaper, visible[i + 1]) : const SizedBox.shrink()),
        ]),
      ],
    ],
  );

  Widget _buildVocabCard(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, VocabEntry entry) {
    final cardBg = isPaper ? _kWhite : const Color.fromRGBO(24, 24, 29, 0.94);
    final quoteBg = isPaper ? _kPaperSubFill : _w(0.06), tagBg = isPaper ? _kPaperTagBg : _w(0.10), tagFg = isPaper ? tokens.accent : _w(0.84);
    final band = frequencyBandLabel(entry.frequencyRank);
    final hasExtra = entry.forms.isNotEmpty || entry.collocations.isNotEmpty || entry.synonyms.isNotEmpty || entry.antonyms.isNotEmpty || entry.examples.isNotEmpty || entry.notes.trim().isNotEmpty;
    final expanded = _expandedIds.contains(entry.id), enriching = _enrichingIds.contains(entry.id), enrichErr = _enrichErrors[entry.id];
    final confirmingDelete = _confirmDeleteId == entry.id;
    final canJump = entry.itemId.isNotEmpty && (widget.onJumpToClip != null || _services?.openPlayer != null);
    final meaning = entry.meaning.trim().isNotEmpty ? entry.meaning.trim() : entry.contextMeaning.trim();

    return Container(
      key: Key('ev_tv_vocab_item_${entry.id}'), padding: EdgeInsets.all(scale.dp(26)),
      decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(scale.dp(24)), border: Border.all(color: isPaper ? _kPaperBorder : _w(0.10))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: scale.dp(10), runSpacing: scale.dp(4), children: [
            Text(entry.word, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.1)),
            if (entry.phonetic.isNotEmpty)
              Text(entry.phonetic, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.60))),
            if (entry.partOfSpeech.isNotEmpty) _infoBadge(theme, scale, entry.partOfSpeech, bg: tagBg, fg: tagFg),
          ])),
          SizedBox(width: scale.dp(10)),
          _cardIconBtn(key: Key('ev_tv_vocab_btn_speak_${entry.id}'), tokens: tokens, scale: scale, isPaper: isPaper,
            icon: EvIcons.vol, label: '发音', onSelect: () => unawaited(_run((s) => s.speak(entry.word, language: 'en'), '', '当前设备不支持发音'))),
          SizedBox(width: scale.dp(8)),
          if (confirmingDelete)
            Row(key: Key('ev_tv_vocab_delete_confirm_${entry.id}'), mainAxisSize: MainAxisSize.min, children: [
              _cardPillBtn(
                key: Key('ev_tv_vocab_btn_confirm_delete_${entry.id}'), focusNode: _confirmNodeFor(entry.id),
                theme: theme, tokens: tokens, scale: scale, isPaper: isPaper, label: '确认删除', danger: true,
                onSelect: () { setState(() => _confirmDeleteId = null); unawaited(_run((s) => s.removeVocab(entry.id), '已删除「${entry.word}」', '删除失败，请重试')); },
                onKeyEvent: (_, e) { final a = EvTvGamepadMapper.resolveEvent(e); if (a == EvTvAction.right) { _cancelNodeFor(entry.id).requestFocus(); return KeyEventResult.handled; } return a == EvTvAction.left ? KeyEventResult.handled : KeyEventResult.ignored; },
              ),
              SizedBox(width: scale.dp(6)),
              _cardPillBtn(
                key: Key('ev_tv_vocab_btn_cancel_delete_${entry.id}'), focusNode: _cancelNodeFor(entry.id),
                theme: theme, tokens: tokens, scale: scale, isPaper: isPaper, label: '取消',
                onSelect: () { setState(() => _confirmDeleteId = null); WidgetsBinding.instance.addPostFrameCallback((_) { final n = _deleteBtnNodes[entry.id]; if (mounted && evTvFocusUsable(n)) n!.requestFocus(); }); },
                onKeyEvent: (_, e) { final a = EvTvGamepadMapper.resolveEvent(e); if (a == EvTvAction.left) { _confirmNodeFor(entry.id).requestFocus(); return KeyEventResult.handled; } return a == EvTvAction.right ? KeyEventResult.handled : KeyEventResult.ignored; },
              ),
            ])
          else ...[
            _cardPillBtn(
              key: Key('ev_tv_vocab_btn_mastered_${entry.id}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
              icon: entry.mastered ? EvIcons.check : null, label: entry.mastered ? '已掌握' : '待复习', active: entry.mastered,
              onSelect: () => unawaited(_run((s) => s.setMastered(entry.id, !entry.mastered), !entry.mastered ? '已将「${entry.word}」标为已掌握' : '已将「${entry.word}」移回待复习', '更新失败，请重试')),
            ),
            SizedBox(width: scale.dp(8)),
            _cardIconBtn(key: Key('ev_tv_vocab_btn_delete_${entry.id}'), focusNode: _deleteNodeFor(entry.id),
              tokens: tokens, scale: scale, isPaper: isPaper, icon: EvIcons.x, label: '删除', onSelect: () => _startDeleteConfirm(entry.id)),
          ],
        ]),
        if (meaning.isNotEmpty) ...[
          SizedBox(height: scale.dp(12)),
          Text(meaning, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.4)),
        ],
        if (entry.examTags.isNotEmpty || entry.collins > 0 || entry.oxford3000 || band != null) ...[
          SizedBox(height: scale.dp(12)),
          Wrap(spacing: scale.dp(8), runSpacing: scale.dp(8), children: [
            for (final t in entry.examTags) _infoBadge(theme, scale, t.label, bg: tagBg, fg: tagFg),
            if (entry.collins > 0) _infoBadge(theme, scale, '柯林斯 ${'★' * entry.collins.clamp(1, 5)}', bg: tagBg, fg: tagFg),
            if (entry.oxford3000) _infoBadge(theme, scale, '牛津 3000', bg: tagBg, fg: tagFg),
            if (band != null) _infoBadge(theme, scale, entry.frequencyRank != null ? '$band 第 ${entry.frequencyRank} 位' : band, bg: tagBg, fg: tagFg),
          ]),
        ],
        if (entry.sentenceForeign.isNotEmpty) ...[
          SizedBox(height: scale.dp(14)),
          Container(
            padding: EdgeInsets.all(scale.dp(16)),
            decoration: BoxDecoration(color: quoteBg, borderRadius: BorderRadius.circular(scale.dp(16))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(entry.sentenceForeign, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.4)),
              if (entry.sentenceTranslation?.trim().isNotEmpty == true) ...[
                SizedBox(height: scale.dp(6)),
                Text(entry.sentenceTranslation!.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.68), height: 1.35)),
              ],
              if (entry.contextMeaning.trim().isNotEmpty) ...[
                SizedBox(height: scale.dp(6)),
                Text('本句  ${entry.contextMeaning.trim()}', maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.35)),
              ],
            ]),
          ),
        ],
        if (expanded && hasExtra) ...[
          SizedBox(height: scale.dp(12)),
          Container(
            key: Key('ev_tv_vocab_more_box_${entry.id}'), padding: EdgeInsets.all(scale.dp(14)),
            decoration: BoxDecoration(color: quoteBg, borderRadius: BorderRadius.circular(scale.dp(14))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (entry.forms.isNotEmpty)
                Text('词形：${entry.forms.map((f) => f.label.isNotEmpty ? '${f.label} ${f.form}' : f.form).join(' · ')}', style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.4)),
              if (entry.collocations.isNotEmpty)
                Text('搭配：${entry.collocations.take(4).join(' · ')}', style: theme.bodyStyle(scale.type.aux, color: tokens.ink, height: 1.4)),
              if (entry.synonyms.isNotEmpty || entry.antonyms.isNotEmpty)
                Text([if (entry.synonyms.isNotEmpty) '近义 ${entry.synonyms.take(4).join(', ')}', if (entry.antonyms.isNotEmpty) '反义 ${entry.antonyms.take(4).join(', ')}'].join('   '),
                  style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.80), height: 1.4)),
              if (entry.notes.trim().isNotEmpty)
                Text(entry.notes.trim(), style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.76), height: 1.4)),
            ]),
          ),
        ],
        if (enrichErr != null) ...[
          SizedBox(height: scale.dp(8)),
          Text(enrichErr, key: Key('ev_tv_vocab_enrich_err_${entry.id}'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.type.aux, color: isPaper ? const Color(0xFFB53D2A) : const Color(0xFFFF9B8C))),
        ],
        if (hasExtra || !entry.hasAiDetails) ...[
          SizedBox(height: scale.dp(12)),
          Wrap(spacing: scale.dp(10), runSpacing: scale.dp(8), children: [
            if (hasExtra)
              _cardPillBtn(key: Key('ev_tv_vocab_btn_more_${entry.id}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
                label: expanded ? '收起' : '更多讲解', onSelect: () => setState(() => expanded ? _expandedIds.remove(entry.id) : _expandedIds.add(entry.id))),
            if (!entry.hasAiDetails)
              _cardPillBtn(key: Key('ev_tv_vocab_btn_enrich_${entry.id}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
                icon: enrichErr != null ? EvIcons.refresh : EvIcons.spark,
                label: enriching ? '补全中…' : (enrichErr != null ? '重试补全' : '补全讲解'),
                onSelect: enriching ? null : () => unawaited(_enrichEntry(entry))),
          ]),
        ],
        SizedBox(height: scale.dp(14)),
        Row(children: [
          Expanded(child: Text(_clipMeta(entry), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.type.aux, color: isPaper ? tokens.inkMuted : _w(0.58)).copyWith(fontFeatures: _kTabular))),
          if (canJump) ...[
            SizedBox(width: scale.dp(10)),
            _cardPillBtn(key: Key('ev_tv_vocab_btn_jump_${entry.id}'), theme: theme, tokens: tokens, scale: scale, isPaper: isPaper,
              icon: EvIcons.play, label: '回看', onSelect: () => _jumpToClip(entry)),
          ],
        ]),
      ]),
    );
  }

  Widget _infoBadge(EvTheme theme, EvTvScale scale, String text, {required Color bg, required Color fg}) => Container(
    padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(4)),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(8))),
    child: Text(text, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: fg, height: 1.05)),
  );

  Widget _cardIconBtn({
    required Key key, FocusNode? focusNode, required EvTvTokens tokens, required EvTvScale scale,
    required bool isPaper, required EvIconData icon, required String label, required VoidCallback onSelect,
  }) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, enableScale: false, focusNode: focusNode, semanticLabel: label, onSelect: onSelect,
    builder: (_, focused) {
      final bg = focused ? tokens.focusBg : (isPaper ? _kWhite : _w(0.08));
      final fg = focused ? tokens.focusFg : (isPaper ? tokens.ink : _w(0.84));
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, width: scale.dp(48), height: scale.dp(48), alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999),
          border: Border.all(color: focused ? bg : (isPaper ? _kPaperBorder : _w(0.14))), boxShadow: focused ? tokens.focusRing(scale) : null),
        child: EvIcon(icon, size: scale.type.iconButton(scale.dp(48)), color: fg, forcePaper: isPaper),
      );
    },
  );

  Widget _cardPillBtn({
    required Key key, FocusNode? focusNode, required EvTheme theme, required EvTvTokens tokens, required EvTvScale scale,
    required bool isPaper, EvIconData? icon, required String label, bool active = false, bool danger = false,
    VoidCallback? onSelect, FocusOnKeyEventCallback? onKeyEvent,
  }) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, enableScale: false, focusNode: focusNode, semanticLabel: label, onSelect: onSelect, onKeyEvent: onKeyEvent,
    builder: (_, focused) {
      final bg = focused ? tokens.focusBg : (danger ? const Color(0xFFD93829) : (active ? tokens.activeBg : (isPaper ? _kWhite : _w(0.10))));
      final fg = focused ? tokens.focusFg : (danger ? _kWhite : (active ? tokens.activeFg : tokens.ink));
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(46), padding: EdgeInsets.symmetric(horizontal: scale.dp(16)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999),
          border: Border.all(color: focused || active || danger ? bg : (isPaper ? _kPaperBorder : _w(0.16))), boxShadow: focused ? tokens.focusRing(scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[EvIcon(icon, size: scale.type.icon(scale.type.aux), color: fg, forcePaper: isPaper), SizedBox(width: scale.dp(6))],
          Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: (active || focused || danger) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0)),
        ]),
      );
    },
  );
}
