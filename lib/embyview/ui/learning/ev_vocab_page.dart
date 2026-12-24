import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_word_details.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

enum _VocabFilter { all, review, mastered }

enum _VocabSort { recent, frequency }

/// Per-user Vocabulary & Quote Notebook page (`生词本`) supporting both Cinema
/// and Paper themes, ambient stage show-through, inline two-step deletion
/// confirmation, embedded player safe frosted top bar, offline pronunciation,
/// one-click jump back to the exact film timestamp, and Anki TSV / Markdown export.
class EvVocabPage extends StatefulWidget {
  const EvVocabPage({
    super.key,
    this.learning,
    this.inPlayer = false,
    this.playingContextLabel,
    this.onBackToPlayer,
    this.onJumpToClip,
    this.onExportFile,
    this.preferences,
    this.returnFocusNode,
  });

  final EmbyViewLearning? learning;

  /// Supplies the focus word lists; defaults to the scope's preferences.
  final LocalPreferences Function()? preferences;
  final bool inPlayer;
  final String? playingContextLabel;
  final VoidCallback? onBackToPlayer;
  final void Function(VocabEntry entry)? onJumpToClip;
  final Future<String?> Function({
    required String suggestedName,
    required String content,
  })? onExportFile;

  /// Focus target restored when the in-player overlay closes.
  final FocusNode? returnFocusNode;

  @override
  State<EvVocabPage> createState() => _EvVocabPageState();
}

class _EvVocabPageState extends State<EvVocabPage> {
  final _scrollCtrl = ScrollController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'ev_vocab_search');
  final _backToPlayerFocus = FocusNode(debugLabel: 'ev_vocab_back_to_player');
  final Map<String, FocusNode> _deleteFocusNodes = {};

  FocusNode _deleteFocusFor(String id) => _deleteFocusNodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'ev_vocab_delete_$id'),
  );

  void _cancelDeleteConfirm() {
    if (_confirmDeleteId == null) return;
    setState(() => _confirmDeleteId = null);
  }

  _VocabFilter _filter = _VocabFilter.all;
  _VocabSort _sort = _VocabSort.recent;
  ExamTag? _tagFilter;
  final Set<String> _expandedIds = {};
  final Set<String> _enrichingIds = {};
  String? _selectedFilmId;
  String? _confirmDeleteId;
  String _query = '';
  String? _statusNotice;
  Timer? _noticeTimer;

  EmbyViewLearning? get _learning =>
      widget.learning ?? EvScope.maybeOf(context)?.services.learning;

  Set<ExamTag> get _focusTags =>
      (widget.preferences?.call() ??
              EvScope.maybeOf(context)?.services.preferences.current ??
              const LocalPreferences())
          .learningFocusTags;

  /// 补全讲解: the bundled dictionary fills in at once, AI follows; each
  /// part is saved as soon as it arrives.
  Future<void> _completeEntry(VocabEntry entry) async {
    final service = _learning;
    if (service == null || !_enrichingIds.add(entry.id)) return;
    setState(() {});
    var localDone = entry.hasLocalDetails;
    try {
      if (!localDone) {
        final local = await service.lookupWordFast(entry.word);
        if (local != null) {
          await service.updateVocab(entry.id, (e) => e.withLookup(local));
          localDone = true;
        }
      }
      final ai = await service.lookupWord(
        entry.word,
        sentence: entry.sentenceForeign,
        translation: entry.sentenceTranslation,
        mediaTitle: entry.itemTitle,
      );
      await service.updateVocab(entry.id, (e) => e.withLookup(ai));
    } catch (error) {
      final reason = error is EmbyViewFailure ? error.reason : '请稍后重试。';
      _showNotice(localDone ? '已用本机词库补全；AI 讲解未完成：$reason' : '补全失败：$reason');
    } finally {
      if (mounted) setState(() => _enrichingIds.remove(entry.id));
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_syncTopBarScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.inPlayer) {
        EvScope.maybeOf(context)?.stage.setMode(EvStageMode.ambient);
      }
      final service = _learning;
      if (service != null) unawaited(_runVocabOperation(service.load));
    });
  }

  void _syncTopBarScroll() {
    if (!mounted || widget.inPlayer || !_scrollCtrl.hasClients) return;
    EvScope.maybeOf(context)?.shell.setScrollOffset(_scrollCtrl.offset);
  }

  void _showNotice(String text) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _statusNotice = text);
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _statusNotice = null);
    });
  }

  Future<void> _runVocabOperation(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      _showNotice(
        error is EmbyViewFailure ? error.reason : '生词本操作失败，请重试。',
      );
    }
  }

  Future<void> _exportEntries(
    List<VocabEntry> entries, {
    required bool anki,
  }) async {
    final service = _learning;
    if (service == null || entries.isEmpty) {
      _showNotice('当前筛选下没有可导出的词条');
      return;
    }
    final content = anki
        ? service.exportAnkiTsv(entries)
        : service.exportMarkdown(entries);
    final ext = anki ? 'tsv' : 'md';
    final name = 'embyview-vocab.$ext';

    try {
      String? targetPath;
      if (widget.onExportFile != null) {
        targetPath = await widget.onExportFile!(
          suggestedName: name,
          content: content,
        );
      } else {
        targetPath = await FilePicker.saveFile(
          dialogTitle: anki ? '导出 Anki 词表 (TSV)' : '导出 Markdown 生词本',
          fileName: name,
          type: FileType.custom,
          allowedExtensions: [ext],
        );
        if (targetPath != null && targetPath.trim().isNotEmpty) {
          final file = File(targetPath);
          await file.writeAsString(content);
        }
      }
      if (!mounted) return;
      if (targetPath != null && targetPath.trim().isNotEmpty) {
        _showNotice('已导出 ${entries.length} 条记录');
      }
    } catch (err) {
      if (mounted) _showNotice('导出失败：$err');
    }
  }

  void _jumpToClip(VocabEntry entry) {
    if (widget.onJumpToClip != null) {
      widget.onJumpToClip!(entry);
      return;
    }
    unawaited(
      EvPlayer.open(
        context,
        PlayTarget(
          itemId: entry.itemId,
          startAt: entry.timestamp,
          episodeNumber: entry.episodeNumber,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _scrollCtrl.removeListener(_syncTopBarScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _backToPlayerFocus.dispose();
    for (final node in _deleteFocusNodes.values) {
      node.dispose();
    }
    _deleteFocusNodes.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = _learning;

    return EvGutterScope.quiet(
      child: StreamBuilder<List<VocabEntry>>(
        stream: service?.vocabChanges,
        initialData: service?.vocab ?? const [],
        builder: (context, snap) {
          final t = EvTheme.of(context);
          final s = EvScale.of(context);
        final all = snap.data ?? service?.vocab ?? const [];
        final masteredCount = all.where((e) => e.mastered).length;
        final reviewCount = all.length - masteredCount;

        final films = <String, ({String title, int count})>{};
        for (final e in all) {
          if (e.itemId.isNotEmpty) {
            final prev = films[e.itemId];
            films[e.itemId] = (
              title: prev?.title ??
                  (e.itemTitle.isNotEmpty ? e.itemTitle : '影片'),
              count: (prev?.count ?? 0) + 1,
            );
          }
        }
        if (_selectedFilmId != null && !films.containsKey(_selectedFilmId)) {
          _selectedFilmId = null;
        }
        if (_confirmDeleteId != null &&
            all.every((e) => e.id != _confirmDeleteId)) {
          _confirmDeleteId = null;
        }

        final focus = _focusTags;
        final tagCounts = <ExamTag, int>{
          for (final tag in ExamTag.values)
            if (focus.contains(tag))
              tag: all.where((e) => e.examTags.contains(tag)).length,
        }..removeWhere((_, count) => count == 0);
        if (_tagFilter != null && !tagCounts.containsKey(_tagFilter)) {
          _tagFilter = null;
        }

        final filtered = [
          for (final e in all)
            if ((_tagFilter == null || e.examTags.contains(_tagFilter)) &&
                (_filter == _VocabFilter.all ||
                    (_filter == _VocabFilter.review && !e.mastered) ||
                    (_filter == _VocabFilter.mastered && e.mastered)) &&
                (_selectedFilmId == null || e.itemId == _selectedFilmId) &&
                (_query.isEmpty ||
                    e.word.toLowerCase().contains(_query) ||
                    e.meaning.toLowerCase().contains(_query) ||
                    e.sentenceForeign.toLowerCase().contains(_query) ||
                    (e.sentenceTranslation?.toLowerCase().contains(_query) ??
                        false) ||
                    e.itemTitle.toLowerCase().contains(_query)))
              e,
        ]..sort(switch (_sort) {
            _VocabSort.recent => (a, b) => b.createdAt.compareTo(a.createdAt),
            _VocabSort.frequency => (a, b) {
              final ra = a.frequencyRank, rb = b.frequencyRank;
              if (ra != rb) {
                if (ra == null) return 1;
                if (rb == null) return -1;
                return ra.compareTo(rb);
              }
              return b.createdAt.compareTo(a.createdAt);
            },
          });

        final topContentPad = widget.inPlayer
            ? s.rem(5.75)
            : (s.isBig ? s.rem(3.5) : s.rem(6.25));

        final content = Stack(
          key: const Key('ev_vocab_page'),
          fit: StackFit.expand,
          children: [
            if (widget.inPlayer) _VocabPlayerAmbientBackdrop(theme: t),
            LayoutBuilder(
              builder: (_, constraints) {
                final maxInnerW = s.rem(72.0);
                final horizontalPad = constraints.maxWidth > maxInnerW + s.gutter * 2
                    ? (constraints.maxWidth - maxInnerW) / 2
                    : s.gutter;
                final innerWidth = constraints.maxWidth - horizontalPad * 2;
                final twoCols = s.isBig
                    ? innerWidth >= s.rem(52.0)
                    : innerWidth >= 760;
                final rowCount = twoCols
                    ? (filtered.length + 1) ~/ 2
                    : filtered.length;

                return CustomScrollView(
                  controller: _scrollCtrl,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        topContentPad,
                        horizontalPad,
                        s.rem(1.25),
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildHeader(
                              t,
                              s,
                              all.length,
                              reviewCount,
                              masteredCount,
                              filtered,
                            ),
                            if (_statusNotice != null)
                              Padding(
                                padding: EdgeInsets.only(top: s.rem(0.75)),
                                child: Container(
                                  key: const Key('ev_vocab_notice'),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: s.rem(0.875),
                                    vertical: s.rem(0.5),
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.isPaper
                                        ? t.brand.withValues(alpha: 0.14)
                                        : t.glassSolid,
                                    borderRadius: BorderRadius.circular(
                                      s.rem(0.625),
                                    ),
                                    border: Border.all(
                                      color: t.isPaper
                                          ? t.brand.withValues(alpha: 0.4)
                                          : t.glassBorder,
                                    ),
                                  ),
                                  child: Text(
                                    _statusNotice!,
                                    style: t.bodyStyle(
                                      s.font(0.875),
                                      fontWeight: FontWeight.w600,
                                      color: t.ink,
                                    ),
                                  ),
                                ),
                              ),
                            SizedBox(height: s.rem(1.25)),
                            _buildToolbar(
                              t,
                              s,
                              all.length,
                              reviewCount,
                              masteredCount,
                              films,
                              tagCounts,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (all.isEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          0,
                          horizontalPad,
                          s.rem(4.0),
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _buildEmptyState(t, s, hasFilter: false),
                        ),
                      )
                    else if (filtered.isEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          0,
                          horizontalPad,
                          s.rem(4.0),
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _buildEmptyState(t, s, hasFilter: true),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          0,
                          horizontalPad,
                          s.rem(4.0),
                        ),
                        sliver: SliverList.builder(
                          itemCount: rowCount,
                          itemBuilder: (_, rowIdx) {
                            if (!twoCols) {
                              return Padding(
                                padding: EdgeInsets.only(
                                  top: rowIdx == 0 ? 0 : s.rem(0.875),
                                ),
                                child: _buildEntryCard(t, s, filtered[rowIdx]),
                              );
                            }
                            final leftIdx = rowIdx * 2;
                            final rightIdx = leftIdx + 1;
                            return Padding(
                              padding: EdgeInsets.only(
                                top: rowIdx == 0 ? 0 : s.rem(0.875),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _buildEntryCard(
                                      t,
                                      s,
                                      filtered[leftIdx],
                                    ),
                                  ),
                                  SizedBox(width: s.rem(0.875)),
                                  Expanded(
                                    child: rightIdx < filtered.length
                                        ? _buildEntryCard(
                                            t,
                                            s,
                                            filtered[rightIdx],
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
            if (widget.inPlayer)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _buildPlayerSafeTopBar(t, s),
              ),
          ],
        );

        if (widget.inPlayer) {
          return EvFocusFence(
            onDismiss: widget.onBackToPlayer,
            returnFocusNode: widget.returnFocusNode,
            debugLabel: 'ev_player_vocab_fence',
            child: content,
          );
        }
        return FocusTraversalGroup(
          policy: EvSpatialTraversalPolicy(),
          child: content,
        );
      },
      ),
    );
  }

  Widget _buildPlayerSafeTopBar(EvTheme t, EvScale s) {
    final noBlur = (widget.inPlayer && s.isBig) || !t.glassBlur;
    final bar = Container(
      height: s.rem(4.5),
      padding: EdgeInsets.fromLTRB(
        s.isBig ? s.gutter : s.rem(5.75),
        0,
        s.gutter,
        0,
      ),
      decoration: BoxDecoration(
        color: noBlur
            ? (t.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF141418))
            : null,
        gradient: noBlur
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.72, 1.0],
                colors: [
                  t.bg.withValues(alpha: t.isPaper ? 0.90 : 0.84),
                  t.bg.withValues(alpha: t.isPaper ? 0.78 : 0.66),
                  t.bg.withValues(alpha: 0.0),
                ],
              ),
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          EvButton.ghost(
            key: const Key('ev_player_vocab_back'),
            focusNode: _backToPlayerFocus,
            small: true,
            glass: !noBlur,
            icon: EvIcons.left,
            label: '返回播放',
            onPressed: widget.onBackToPlayer,
          ),
          if (widget.playingContextLabel?.isNotEmpty == true) ...[
            SizedBox(width: s.rem(0.875)),
            Expanded(
              child: Text(
                widget.playingContextLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t
                    .bodyStyle(s.font(0.875), color: t.ink3)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
          ],
        ],
      ),
    );
    if (noBlur) {
      return KeyedSubtree(
        key: const Key('ev_vocab_player_topbar'),
        child: bar,
      );
    }
    return ClipRect(
      key: const Key('ev_vocab_player_topbar'),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: bar,
      ),
    );
  }

  Widget _buildHeader(
    EvTheme t,
    EvScale s,
    int total,
    int review,
    int mastered,
    List<VocabEntry> exportable,
  ) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: s.rem(1.0),
      runSpacing: s.rem(0.75),
      children: [
        Text('生词本', style: t.displayStyle(s.font(2.25))),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: s.rem(0.5),
          children: [
            EvButton.ghost(
              key: const Key('ev_vocab_export_anki'),
              small: true,
              glass: !(widget.inPlayer && s.isBig),
              icon: EvIcons.download,
              label: '导出 Anki',
              onPressed: () =>
                  unawaited(_exportEntries(exportable, anki: true)),
            ),
            EvButton.primary(
              key: const Key('ev_vocab_export_md'),
              small: true,
              icon: EvIcons.book,
              label: '导出 Markdown',
              onPressed: () =>
                  unawaited(_exportEntries(exportable, anki: false)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildToolbar(
    EvTheme t,
    EvScale s,
    int total,
    int review,
    int mastered,
    Map<String, ({String title, int count})> films,
    Map<ExamTag, int> tagCounts,
  ) {
    Widget chipItem(
      String keyId,
      String label,
      int count,
      bool active,
      VoidCallback onTap,
    ) => EvChip(
      key: Key(keyId),
      label: label,
      count: count,
      selected: active,
      onPressed: onTap,
    );

    final sortControl = EvSegmentedControl<_VocabSort>(
      value: _sort,
      onChanged: (v) => setState(() => _sort = v),
      options: const [
        EvSegmentOption(
          key: Key('ev_vocab_sort_recent'),
          value: _VocabSort.recent,
          label: '收藏时间',
        ),
        EvSegmentOption(
          key: Key('ev_vocab_sort_frequency'),
          value: _VocabSort.frequency,
          label: '词频（常见优先）',
        ),
      ],
    );

    final tagChips = <Widget>[
      if (tagCounts.isNotEmpty)
        chipItem(
          'ev_vocab_tag_all',
          '全部词表',
          total,
          _tagFilter == null,
          () => setState(() => _tagFilter = null),
        ),
      for (final entry in tagCounts.entries)
        chipItem(
          'ev_vocab_tag_${entry.key.name}',
          entry.key.label,
          entry.value,
          _tagFilter == entry.key,
          () => setState(() => _tagFilter = entry.key),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: s.rem(0.75),
          runSpacing: s.rem(0.625),
          children: [
            EvSegmentedControl<_VocabFilter>(
              value: _filter,
              onChanged: (v) => setState(() => _filter = v),
              options: [
                EvSegmentOption(
                  key: const Key('ev_vocab_filter_all'),
                  value: _VocabFilter.all,
                  label: '全部 ($total)',
                ),
                EvSegmentOption(
                  key: const Key('ev_vocab_filter_review'),
                  value: _VocabFilter.review,
                  label: '待复习 ($review)',
                ),
                EvSegmentOption(
                  key: const Key('ev_vocab_filter_mastered'),
                  value: _VocabFilter.mastered,
                  label: '已掌握 ($mastered)',
                ),
              ],
            ),
            SizedBox(
              width: s.rem(19.0),
              child: EvTextField(
                inputKey: const Key('ev_vocab_search_input'),
                controller: _searchCtrl,
                focusNode: _searchFocus,
                leadingIcon: EvIcons.search,
                leadingIconSize: s.rem(0.9375),
                placeholder: '搜索词条、释义或台词…',
                clearable: true,
                height: s.rem(2.375),
                horizontalPadding: s.rem(0.875),
                borderRadius: BorderRadius.circular(s.rem(0.75)),
                backgroundColor: t.isPaper ? const Color(0xFFFFFFFF) : t.fill,
                focusedBackgroundColor: t.isPaper
                    ? const Color(0xFFFFFFFF)
                    : t.fill2,
                borderColor: t.line,
                fontSize: s.font(0.875),
                placeholderFontSize: s.font(0.875),
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
              ),
            ),
          ],
        ),
        if (total > 0) ...[
          SizedBox(height: s.rem(0.875)),
          if (s.isBig)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: s.rem(0.75),
              runSpacing: s.rem(0.625),
              children: [
                if (tagChips.isNotEmpty)
                  Wrap(
                    spacing: s.rem(0.45),
                    runSpacing: s.rem(0.45),
                    children: tagChips,
                  ),
                sortControl,
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: s.rem(0.45),
                      children: tagChips,
                    ),
                  ),
                ),
                SizedBox(width: s.rem(0.75)),
                sortControl,
              ],
            ),
          if (films.length > 1) ...[
            SizedBox(height: s.rem(0.875)),
            Wrap(
              spacing: s.rem(0.45),
              runSpacing: s.rem(0.45),
              children: [
                chipItem(
                  'ev_vocab_film_all',
                  '全部影片',
                  total,
                  _selectedFilmId == null,
                  () => setState(() => _selectedFilmId = null),
                ),
                for (final entry in films.entries)
                  chipItem(
                    'ev_vocab_film_${entry.key}',
                    entry.value.title,
                    entry.value.count,
                    _selectedFilmId == entry.key,
                    () => setState(() => _selectedFilmId = entry.key),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildEntryCard(EvTheme t, EvScale s, VocabEntry e) {
    final service = _learning;
    final pal = EvPanelPalette.of(t);
    final confirmingDelete = _confirmDeleteId == e.id;
    final isWord = e.kind == VocabKind.word;
    final hasMore = isWord &&
        (e.forms.isNotEmpty ||
            e.collocations.isNotEmpty ||
            e.synonyms.isNotEmpty ||
            e.antonyms.isNotEmpty ||
            e.examples.isNotEmpty);
    final expanded = hasMore && _expandedIds.contains(e.id);
    final enriching = _enrichingIds.contains(e.id);
    final canComplete = isWord && (!e.hasLocalDetails || !e.hasAiDetails);
    final sourceParts = [
      if (e.itemTitle.isNotEmpty) e.itemTitle,
      if (e.episodeLabel.isNotEmpty) e.episodeLabel,
      evFormatPlayerTime(e.timestamp),
    ].join(' · ');

    final cardRadius = BorderRadius.circular(s.rem(t.radius));
    final body = Padding(
      padding: EdgeInsets.all(s.rem(1.125)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (e.kind == VocabKind.quote)
                Container(
                  margin: EdgeInsets.only(right: s.rem(0.5)),
                  padding: EdgeInsets.symmetric(
                    horizontal: s.rem(0.45),
                    vertical: s.rem(0.15),
                  ),
                  decoration: BoxDecoration(
                    color: t.isPaper
                        ? t.brand.withValues(alpha: 0.16)
                        : t.fill2,
                    borderRadius: BorderRadius.circular(s.rem(0.35)),
                  ),
                  child: Text(
                    '金句',
                    style: t.bodyStyle(
                      s.font(0.8125),
                      fontWeight: FontWeight.w600,
                      color: t.isPaper ? const Color(0xFFB5532F) : t.ink,
                    ),
                  ),
                ),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: s.rem(0.5),
                  children: [
                    Text(
                      e.word,
                      style: t.isPaper
                          ? t.serifStyle(
                              s.font(1.25),
                              fontWeight: FontWeight.w600,
                              color: t.ink,
                            )
                          : t.bodyStyle(
                              s.font(1.1875),
                              fontWeight: FontWeight.w700,
                              color: t.ink,
                            ),
                    ),
                    if (e.phonetic.isNotEmpty)
                      Text(
                        e.phonetic,
                        style: t.bodyStyle(s.font(0.875), color: t.ink3),
                      ),
                    if (e.partOfSpeech.isNotEmpty)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: s.rem(0.4375),
                          vertical: s.rem(0.0625),
                        ),
                        decoration: BoxDecoration(
                          color: t.fill2,
                          borderRadius: BorderRadius.circular(s.rem(0.3125)),
                        ),
                        child: Text(
                          e.partOfSpeech,
                          style: t.bodyStyle(
                            s.font(0.8125),
                            fontWeight: FontWeight.w600,
                            color: t.isPaper
                                ? const Color(0xFFB5532F)
                                : t.ink2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: s.rem(0.35)),
              if (confirmingDelete)
                EvFocusFence(
                  onDismiss: _cancelDeleteConfirm,
                  returnFocusNode: _deleteFocusFor(e.id),
                  debugLabel: 'ev_vocab_delete_fence_${e.id}',
                  child: EvInlineConfirm(
                    key: Key('ev_vocab_confirm_${e.id}'),
                    confirmKey: Key('ev_vocab_delete_confirm_${e.id}'),
                    cancelKey: Key('ev_vocab_delete_cancel_${e.id}'),
                    onConfirm: () {
                      if (service == null) return;
                      unawaited(() async {
                        try {
                          await service.removeVocab(e.id);
                          if (mounted && _confirmDeleteId == e.id) {
                            setState(() => _confirmDeleteId = null);
                          }
                        } catch (error) {
                          _showNotice(
                            error is EmbyViewFailure
                                ? error.reason
                                : '生词本操作失败，请重试。',
                          );
                        }
                      }());
                    },
                    onCancel: _cancelDeleteConfirm,
                  ),
                )
              else ...[
                EvButton.ghost(
                  key: Key('ev_vocab_speak_${e.id}'),
                  small: true,
                  round: true,
                  glass: !(widget.inPlayer && s.isBig),
                  tooltip: '发音',
                  onPressed: () =>
                      unawaited(service?.speak(e.word) ?? Future.value()),
                  child: EvIcon(
                    EvIcons.vol,
                    size: s.rem(0.9375),
                    color: t.ink2,
                  ),
                ),
                SizedBox(width: s.rem(0.35)),
                EvInteractive(
                  key: Key('ev_vocab_master_${e.id}'),
                  selected: e.mastered,
                  label: e.mastered ? '已掌握' : '待复习',
                  onTap: () {
                    if (service != null) {
                      unawaited(
                        _runVocabOperation(
                          () => service.setMastered(e.id, !e.mastered),
                        ),
                      );
                    }
                  },
                  builder: (ctx, hovered, focused) {
                    final showFocus =
                        focused && EvFocusModality.isKeyboardMode(ctx);
                    final focusColors = evComponentFocusColors(t);
                    final bg = showFocus
                        ? focusColors.bg
                        : e.mastered
                        ? t.indBg
                        : (hovered
                              ? t.fill2
                              : (t.isPaper
                                    ? const Color(0xFFFFFFFF)
                                    : t.fill));
                    final fg = showFocus
                        ? focusColors.fg
                        : (e.mastered ? t.indFg : t.ink3);
                    return AnimatedContainer(
                      duration: EvDurations.fast,
                      padding: EdgeInsets.symmetric(
                        horizontal: s.rem(0.625),
                        vertical: s.rem(0.28),
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(999),
                        border: showFocus
                            ? null
                            : Border.all(
                                color: e.mastered ? t.indBg : t.line,
                                width: 1.0,
                              ),
                        boxShadow: showFocus
                            ? [
                                BoxShadow(
                                  color: focusColors.halo,
                                  spreadRadius: s.rem(0.2),
                                  blurRadius: 0,
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: s.rem(0.25),
                        children: [
                          if (e.mastered)
                            EvIcon(
                              EvIcons.check,
                              size: s.rem(0.75),
                              color: fg,
                            ),
                          Text(
                            e.mastered ? '已掌握' : '待复习',
                            style: t.bodyStyle(
                              s.font(0.8125),
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                SizedBox(width: s.rem(0.35)),
                EvButton.ghost(
                  key: Key('ev_vocab_delete_${e.id}'),
                  focusNode: _deleteFocusFor(e.id),
                  small: true,
                  round: true,
                  glass: !(widget.inPlayer && s.isBig),
                  tooltip: '删除',
                  onPressed: () => setState(() => _confirmDeleteId = e.id),
                  child: EvIcon(EvIcons.x, size: s.rem(0.875), color: t.ink3),
                ),
              ],
            ],
          ),
          if (e.meaning.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.5)),
              child: Text(
                e.meaning,
                style: t.bodyStyle(
                  s.font(0.9375),
                  fontWeight: FontWeight.w500,
                  color: t.ink,
                  height: 1.45,
                ),
              ),
            ),
          if (e.notes.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.3)),
              child: Text(
                e.notes,
                style: t.bodyStyle(s.font(0.8125), color: t.ink3, height: 1.4),
              ),
            ),
          if (e.kind == VocabKind.word)
            EvWordFacts(
              key: Key('ev_vocab_facts_${e.id}'),
              tags: e.examTags,
              focus: _focusTags,
              collins: e.collins,
              oxford3000: e.oxford3000,
              frequencyRank: e.frequencyRank,
              pal: pal,
            ),
          if (e.sentenceForeign.isNotEmpty && e.kind == VocabKind.word)
            Container(
              margin: EdgeInsets.only(top: s.rem(0.75)),
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.75),
                vertical: s.rem(0.5),
              ),
              decoration: BoxDecoration(
                color: t.fill,
                borderRadius: BorderRadius.circular(s.rem(0.5)),
                border: Border(
                  left: BorderSide(
                    color: t.isPaper ? t.brand : t.ink3,
                    width: 2.0,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.sentenceForeign,
                    style: t.bodyStyle(
                      s.font(0.875),
                      color: t.ink,
                      height: 1.4,
                    ),
                  ),
                  if (e.sentenceTranslation?.trim().isNotEmpty == true)
                    Padding(
                      padding: EdgeInsets.only(top: s.rem(0.2)),
                      child: Text(
                        e.sentenceTranslation!,
                        style: t.bodyStyle(
                          s.font(0.8125),
                          color: t.ink3,
                          height: 1.35,
                        ),
                      ),
                    ),
                  if (e.contextMeaning.isNotEmpty && e.contextMeaning != e.meaning)
                    EvWordAiBlocks(
                      contextMeaning: e.contextMeaning,
                      collocations: const [],
                      synonyms: const [],
                      antonyms: const [],
                      examples: const [],
                      pal: pal,
                    ),
                ],
              ),
            ),
          if (expanded) ...[
            if (e.forms.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: s.rem(0.6)),
                child: EvWordForms(forms: e.forms, pal: pal),
              ),
            EvWordAiBlocks(
              key: Key('ev_vocab_details_${e.id}'),
              contextMeaning: '',
              collocations: e.collocations,
              synonyms: e.synonyms,
              antonyms: e.antonyms,
              examples: e.examples,
              pal: pal,
            ),
          ],
          if (hasMore || canComplete)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.6)),
              child: Wrap(
                spacing: s.rem(0.5),
                runSpacing: s.rem(0.4),
                children: [
                  if (hasMore)
                    EvButton.ghost(
                      key: Key('ev_vocab_expand_${e.id}'),
                      small: true,
                      glass: !(widget.inPlayer && s.isBig),
                      label: expanded ? '收起' : '更多讲解',
                      onPressed: () => setState(() {
                        if (!_expandedIds.remove(e.id)) _expandedIds.add(e.id);
                      }),
                    ),
                  if (canComplete)
                    EvButton.ghost(
                      key: Key('ev_vocab_complete_${e.id}'),
                      small: true,
                      glass: !(widget.inPlayer && s.isBig),
                      icon: EvIcons.spark,
                      label: enriching ? '补全中…' : '补全讲解',
                      onPressed: enriching ? null : () => unawaited(_completeEntry(e)),
                    ),
                ],
              ),
            ),
          SizedBox(height: s.rem(0.75)),
          Row(
            children: [
              Expanded(
                child: Text(
                  sourceParts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t
                      .bodyStyle(s.font(0.8125), color: t.ink3)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
              SizedBox(width: s.rem(0.5)),
              EvButton.ghost(
                key: Key('ev_vocab_jump_${e.id}'),
                small: true,
                glass: !(widget.inPlayer && s.isBig),
                icon: EvIcons.play,
                label: '回看',
                onPressed: () => _jumpToClip(e),
              ),
            ],
          ),
        ],
      ),
    );

    if (t.isPaper || (widget.inPlayer && s.isBig)) {
      return Container(
        key: Key('ev_vocab_card_${e.id}'),
        decoration: BoxDecoration(
          color: t.isPaper ? const Color(0xFFFFFFFF) : const Color(0xF51A1A1F),
          borderRadius: cardRadius,
          border: Border.all(color: t.line),
          boxShadow: t.cardShadow,
        ),
        child: body,
      );
    }
    return EvGlass(
      key: Key('ev_vocab_card_${e.id}'),
      borderRadius: cardRadius,
      shadows: t.cardShadow,
      child: body,
    );
  }

  Widget _buildEmptyState(EvTheme t, EvScale s, {required bool hasFilter}) {
    final child = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(2.0),
        vertical: s.rem(4.0),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvIcon(EvIcons.book, size: s.rem(2.75), color: t.ink3),
          SizedBox(height: s.rem(0.875)),
          Text(
            hasFilter ? '没有符合筛选条件的生词' : '生词本还是空的',
            style: t.bodyStyle(
              s.font(1.125),
              fontWeight: FontWeight.w600,
              color: t.ink,
            ),
          ),
          SizedBox(height: s.rem(0.375)),
          Text(
            hasFilter
                ? '试试清空搜索关键词或切换筛选标签。'
                : isEmbyViewAndroidTv
                ? '播放影片时在控制栏打开学习模式，选中字幕里的单词就能查词，并收藏到这里。'
                : '播放影片时点击右下角书本图标或按 L 进入学习模式，点击字幕中的单词即可查词并收藏到这里。',
            textAlign: TextAlign.center,
            style: t.bodyStyle(s.font(0.9375), color: t.ink3, height: 1.5),
          ),
        ],
      ),
    );
    final r = BorderRadius.circular(s.rem(1.25));
    if (t.isPaper || (widget.inPlayer && s.isBig)) {
      return Container(
        decoration: BoxDecoration(
          color: t.isPaper ? const Color(0xFFFFFFFF) : const Color(0xF51A1A1F),
          borderRadius: r,
          border: Border.all(color: t.line),
          boxShadow: t.cardShadow,
        ),
        child: child,
      );
    }
    return EvGlass(borderRadius: r, child: child);
  }
}

class _VocabPlayerAmbientBackdrop extends StatelessWidget {
  const _VocabPlayerAmbientBackdrop({required this.theme});
  final EvTheme theme;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: theme.bg),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.64, -0.84),
                radius: 1.35,
                colors: theme.isPaper
                    ? const [
                        Color.fromRGBO(217, 119, 87, 0.16),
                        Color(0x00FAF9F5),
                      ]
                    : const [
                        Color.fromRGBO(110, 145, 215, 0.24),
                        Color(0x0009090B),
                      ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.70, 0.76),
                radius: 1.15,
                colors: theme.isPaper
                    ? const [
                        Color.fromRGBO(106, 155, 204, 0.13),
                        Color(0x00FAF9F5),
                      ]
                    : const [
                        Color.fromRGBO(217, 119, 87, 0.14),
                        Color(0x0009090B),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
