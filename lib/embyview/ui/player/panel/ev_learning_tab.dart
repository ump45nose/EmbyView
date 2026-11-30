import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_word_details.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kPaperTerracotta = Color(0xFFD97757);
const _kPaperDeep = Color(0xFFB5532F);

/// Right-hand player panel 「学习」 tab: mask & playback controls, full-film
/// scrollable bilingual dialogue with clickable words, film vocab list, and
/// an embedded bottom AI lookup / sentence-explanation drawer.
///
/// Strict dual-theme separation: Cinema mode uses clean monochrome white/gray
/// glass highlights; Paper mode uses warm white cards & terracotta bookmark accents.
class EvLearningTab extends StatefulWidget {
  const EvLearningTab({
    super.key,
    required this.controller,
    required this.onSeek,
    this.onOpenSubtitlesTab,
    this.onStartAiSubtitles,
    this.onOpenVocab,
  });

  final EvLearningController controller;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onOpenSubtitlesTab;
  final VoidCallback? onStartAiSubtitles;
  final VoidCallback? onOpenVocab;

  @override
  State<EvLearningTab> createState() => _EvLearningTabState();
}

class _EvLearningTabState extends State<EvLearningTab> {
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'ev_learning_search');
  final _listScroll = ScrollController();
  final Map<String, GlobalKey> _cueRowKeys = {};

  String _subTab = 'dialogue'; // 'dialogue' | 'vocab'
  String _query = '';
  bool _autoFollow = true;
  int _lastScrolledCueIndex = -1;

  GlobalKey _keyForCue(String id) => _cueRowKeys.putIfAbsent(id, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(EvLearningTab old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      old.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _cueRowKeys.clear();
      _lastScrolledCueIndex = -1;
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_autoFollow && _subTab == 'dialogue' && _query.isEmpty) {
      final cues = widget.controller.cues;
      final idx = widget.controller.activeCueIndex;
      if (idx >= 0 && idx < cues.length && idx != _lastScrolledCueIndex) {
        _lastScrolledCueIndex = idx;
        final cueId = cues[idx].id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_autoFollow || _subTab != 'dialogue' || _query.isNotEmpty) return;
          final ctx = _cueRowKeys[cueId]?.currentContext;
          if (ctx != null && ctx.mounted) {
            unawaited(
              Scrollable.ensureVisible(
                ctx,
                alignment: 0.25,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
              ),
            );
            return;
          }
          if (_listScroll.hasClients && cues.length > 1) {
            final frac = (idx / (cues.length - 1)).clamp(0.0, 1.0);
            _listScroll.jumpTo(frac * _listScroll.position.maxScrollExtent);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              final retryCtx = _cueRowKeys[cueId]?.currentContext;
              if (retryCtx != null && retryCtx.mounted) {
                unawaited(Scrollable.ensureVisible(retryCtx, alignment: 0.25));
              }
            });
          }
        });
      }
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final filmVocab = ctrl.vocabForCurrentItem();

        return Column(
          key: const Key('ev_learning_tab'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildModeBanner(t, s, pal, ctrl),
            SizedBox(height: s.rem(0.625)),
            _buildMaskSegmented(t, s, pal, ctrl),
            SizedBox(height: s.rem(0.5)),
            _buildToggleChips(t, s, pal, ctrl),
            SizedBox(height: s.rem(0.75)),
            _buildSubTabs(t, s, pal, ctrl.cues.length, filmVocab.length),
            SizedBox(height: s.rem(0.625)),
            if (_subTab == 'dialogue') ...[
              _buildSearchBox(t, s, pal),
              SizedBox(height: s.rem(0.5)),
              Expanded(child: _buildDialogueList(t, s, pal, ctrl)),
            ] else ...[
              if (widget.onOpenVocab != null) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: EvInteractive(
                    key: const Key('ev_learn_view_all_vocab'),
                    label: '查看全部生词',
                    onTap: widget.onOpenVocab!,
                    builder: (_, hovered, focused) => Padding(
                      padding: EdgeInsets.symmetric(vertical: s.rem(0.25)),
                      child: Text(
                        '查看全部生词 →',
                        style: t
                            .bodyStyle(
                              s.font(0.8125),
                              fontWeight: FontWeight.w600,
                              color: focused ? t.focusColor : pal.checkColor,
                            )
                            .copyWith(
                              decoration: hovered || focused
                                  ? TextDecoration.underline
                                  : null,
                            ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: s.rem(0.375)),
              ],
              Expanded(child: _buildFilmVocabList(t, s, pal, ctrl, filmVocab)),
            ],
            if (ctrl.hasLookupOpen) ...[
              SizedBox(height: s.rem(0.5)),
              Flexible(child: _EmbeddedLookupDrawer(controller: ctrl)),
            ],
          ],
        );
      },
    );
  }

  Widget _buildModeBanner(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    EvLearningController ctrl,
  ) {
    final active = ctrl.enabled;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(0.75),
        vertical: s.rem(0.55),
      ),
      decoration: BoxDecoration(
        color: active ? pal.rowSelected : pal.cardBg,
        borderRadius: BorderRadius.circular(s.rem(0.75)),
        border: Border.all(
          color: active
              ? (pal.isPaper
                    ? const Color(0xFFD1CFC5)
                    : const Color.fromRGBO(255, 255, 255, 0.16))
              : pal.cardBorder,
        ),
      ),
      child: Row(
        children: [
          EvIcon(
            EvIcons.book,
            size: s.rem(1.0625),
            color: active ? pal.checkColor : pal.subInk,
          ),
          SizedBox(width: s.rem(0.5)),
          Expanded(
            child: Text(
              active
                  ? () {
                      final key = ctrl.shortcuts.shortLabelFor(
                        ShortcutAction.toggleLearningMode,
                      );
                      return key == null ? '学习模式已开启' : '学习模式已开启（快捷键 $key）';
                    }()
                  : '开启学习模式，在画面点词与盲听',
              style: t.bodyStyle(
                s.font(0.8125),
                fontWeight: FontWeight.w600,
                color: pal.ink,
              ),
            ),
          ),
          SizedBox(width: s.rem(0.5)),
          evPanelTap(
            key: const Key('ev_learning_panel_toggle_mode'),
            label: active ? '退出学习模式' : '开启学习模式',
            focusRadius: BorderRadius.circular(pal.isPaper ? s.rem(0.5) : 999),
            onTap: ctrl.toggleEnabled,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.75),
                vertical: s.rem(0.32),
              ),
              decoration: BoxDecoration(
                color: active
                    ? (pal.isPaper ? const Color(0xFFFFFFFF) : pal.ghostBg)
                    : pal.primaryBg,
                borderRadius: BorderRadius.circular(
                  pal.isPaper ? s.rem(0.5) : 999,
                ),
                border: active && pal.isPaper
                    ? Border.all(color: const Color(0xFFD1CFC5))
                    : null,
              ),
              child: Text(
                active ? '退出' : '开启',
                style: t.bodyStyle(
                  s.font(0.8125),
                  fontWeight: FontWeight.w600,
                  color: active ? pal.ghostFg : pal.primaryFg,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaskSegmented(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    EvLearningController ctrl,
  ) {
    const items = [
      (LearningMaskMode.bilingual, '双语显示', Key('ev_mask_bilingual')),
      (LearningMaskMode.foreignOnly, '仅外语', Key('ev_mask_foreign')),
      (LearningMaskMode.blind, '盲听', Key('ev_mask_blind')),
    ];
    return Container(
      padding: EdgeInsets.all(s.rem(0.2)),
      decoration: BoxDecoration(
        color: pal.segBg,
        borderRadius: BorderRadius.circular(s.rem(0.6875)),
      ),
      child: Row(
        children: [
          for (final (mode, label, key) in items)
            Expanded(
              child: evPanelTap(
                key: key,
                label: label,
                selected: ctrl.maskMode == mode,
                focusRadius: BorderRadius.circular(s.rem(0.5)),
                onTap: () {
                  if (!ctrl.enabled) ctrl.setEnabled(true);
                  ctrl.setMaskMode(mode);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: s.rem(1.9375),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ctrl.maskMode == mode
                        ? pal.segActiveBg
                        : evTransparent,
                    borderRadius: BorderRadius.circular(s.rem(0.5)),
                    boxShadow: ctrl.maskMode == mode && pal.isPaper
                        ? const [
                            BoxShadow(
                              offset: Offset(0, 1),
                              blurRadius: 2,
                              color: Color.fromRGBO(20, 20, 19, 0.10),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    label,
                    style: t.bodyStyle(
                      s.font(0.8125),
                      fontWeight: FontWeight.w600,
                      color: ctrl.maskMode == mode
                          ? pal.segActiveFg
                          : pal.segInactiveFg,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildToggleChips(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    EvLearningController ctrl,
  ) {
    Widget tile(
      String keyId,
      EvIconData icon,
      String label,
      bool active,
      VoidCallback onTap,
    ) {
      final fg = active ? pal.primaryFg : pal.ink;
      return Expanded(
        child: evPanelTap(
          key: Key(keyId),
          label: label,
          selected: active,
          focusRadius: BorderRadius.circular(s.rem(0.625)),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(
              horizontal: s.rem(0.5),
              vertical: s.rem(0.45),
            ),
            decoration: BoxDecoration(
              color: active ? pal.primaryBg : pal.cardBg,
              borderRadius: BorderRadius.circular(s.rem(0.625)),
              border: Border.all(
                color: active ? pal.primaryBg : pal.cardBorder,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: s.rem(0.3),
              children: [
                EvIcon(icon, size: s.rem(0.875), color: fg),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: t.bodyStyle(
                      s.font(0.8125),
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      spacing: s.rem(0.375),
      children: [
        tile(
          'ev_learn_chip_loop',
          EvIcons.refresh,
          '单句复读',
          ctrl.loopingCue != null,
          () {
            if (!ctrl.enabled) ctrl.setEnabled(true);
            ctrl.toggleLoopCurrent();
          },
        ),
        tile(
          'ev_learn_chip_autopause',
          EvIcons.pauseCue,
          '句末暂停',
          ctrl.autoPause,
          () {
            if (!ctrl.enabled) ctrl.setEnabled(true);
            ctrl.toggleAutoPause();
          },
        ),
        tile(
          'ev_learn_chip_hoverpause',
          EvIcons.eye,
          '悬停暂停',
          ctrl.hoverPause,
          ctrl.toggleHoverPause,
        ),
      ],
    );
  }

  Widget _buildSubTabs(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    int cueCount,
    int vocabCount,
  ) {
    Widget tab(String id, String label, String keyId) {
      final active = _subTab == id;
      return evPanelTap(
        key: Key(keyId),
        label: label,
        selected: active,
        onTap: () => setState(() => _subTab = id),
        child: Container(
          padding: EdgeInsets.only(bottom: s.rem(0.375)),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? pal.checkColor : evTransparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            style: t.bodyStyle(
              s.font(0.875),
              fontWeight: FontWeight.w600,
              color: active ? pal.ink : pal.subInk,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.cardBorder, width: 1)),
      ),
      child: Row(
        children: [
          tab('dialogue', '全片对白 ($cueCount)', 'ev_learn_subtab_dialogue'),
          SizedBox(width: s.rem(1.125)),
          tab('vocab', '本片生词 ($vocabCount)', 'ev_learn_subtab_vocab'),
          const Spacer(),
          if (_subTab == 'dialogue')
            evPanelTap(
              label: _autoFollow ? '取消自动跟随' : '开启自动跟随',
              onTap: () => setState(() => _autoFollow = !_autoFollow),
              child: Padding(
                padding: EdgeInsets.only(bottom: s.rem(0.375)),
                child: Text(
                  _autoFollow ? '跟随' : '未跟随',
                  style: t.bodyStyle(
                    s.font(0.8125),
                    fontWeight: FontWeight.w500,
                    color: _autoFollow ? pal.checkColor : pal.subInk,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchBox(EvTheme t, EvScale s, EvPanelPalette pal) {
    return EvTextField(
      inputKey: const Key('ev_learning_search_input'),
      controller: _searchCtrl,
      focusNode: _searchFocus,
      leadingIcon: EvIcons.search,
      leadingIconSize: s.rem(0.875),
      placeholder: '搜索台词或单词…',
      clearable: true,
      height: s.rem(2.25),
      horizontalPadding: s.rem(0.6875),
      borderRadius: BorderRadius.circular(s.rem(0.625)),
      backgroundColor: pal.cardBg,
      focusedBackgroundColor: pal.isPaper
          ? const Color(0xFFFFFFFF)
          : const Color.fromRGBO(255, 255, 255, 0.09),
      borderColor: pal.cardBorder,
      accentColor: pal.isPaper ? _kPaperTerracotta : t.focusColor,
      textColor: pal.ink,
      placeholderColor: pal.subInk,
      iconColor: pal.subInk,
      fontSize: s.font(0.8125),
      placeholderFontSize: s.font(0.8125),
      onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
    );
  }

  Widget _buildDialogueList(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    EvLearningController ctrl,
  ) {
    if (!ctrl.hasCues) {
      return Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(s.rem(1.25)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvIcon(EvIcons.book, size: s.rem(2.0), color: pal.subInk),
                SizedBox(height: s.rem(0.625)),
                Text(
                  '当前字幕轨没有可解析的文本对白',
                  textAlign: TextAlign.center,
                  style: t.bodyStyle(
                    s.font(0.9375),
                    fontWeight: FontWeight.w600,
                    color: pal.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.375)),
                Text(
                  '可切换为 SRT / ASS / 外挂文本字幕，或直接启动 AI 实时听写。',
                  textAlign: TextAlign.center,
                  style: t.bodyStyle(
                    s.font(0.8125),
                    color: pal.subInk,
                    height: 1.45,
                  ),
                ),
                SizedBox(height: s.rem(0.875)),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: s.rem(0.5),
                  runSpacing: s.rem(0.5),
                  children: [
                    if (widget.onOpenSubtitlesTab != null)
                      SizedBox(
                        width: s.rem(10.5),
                        child: EvPanelButton(
                          label: '选择字幕轨',
                          onPressed: widget.onOpenSubtitlesTab,
                        ),
                      ),
                    if (widget.onStartAiSubtitles != null)
                      SizedBox(
                        width: s.rem(10.5),
                        child: EvPanelButton(
                          label: '开启 AI 字幕',
                          icon: EvIcons.aisub,
                          primary: true,
                          onPressed: widget.onStartAiSubtitles,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final filtered = _query.isEmpty
        ? ctrl.cues
        : [
            for (final c in ctrl.cues)
              if (c.foreignText.toLowerCase().contains(_query) ||
                  (c.translation?.toLowerCase().contains(_query) ?? false))
                c,
          ];

    if (filtered.isEmpty) {
      return Center(
        child: Text(
          '没有匹配「$_query」的台词',
          style: t.bodyStyle(s.font(0.875), color: pal.subInk),
        ),
      );
    }

    final activeAccent = pal.isPaper ? _kPaperDeep : pal.ink;
    final bookmarkColor = pal.isPaper ? _kPaperDeep : const Color(0xFFF5F5F7);
    final savedUnderlineColor = pal.isPaper
        ? _kPaperTerracotta
        : const Color.fromRGBO(255, 255, 255, 0.55);

    return ListView.separated(
      controller: _listScroll,
      padding: EdgeInsets.only(bottom: s.rem(0.75)),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => SizedBox(height: s.rem(0.375)),
      itemBuilder: (context, index) {
        final cue = filtered[index];
        final isActive = ctrl.activeCue?.id == cue.id;
        final isLoop = ctrl.loopingCue?.id == cue.id;
        final hideZh =
            _query.isEmpty && ctrl.maskMode != LearningMaskMode.bilingual;
        final hideForeign =
            _query.isEmpty && ctrl.maskMode == LearningMaskMode.blind;
        final foreignLines = [
          for (final raw in cue.foreignText.split('\n'))
            if (raw.trim().isNotEmpty) raw.trim(),
        ];
        final effectiveLines = foreignLines.isEmpty
            ? [cue.foreignText.trim()]
            : foreignLines;

        final radius = BorderRadius.circular(s.rem(0.6875));
        return Container(
          key: Key('ev_learn_dialogue_row_${cue.id}'),
          decoration: BoxDecoration(
            color: isActive ? pal.rowSelected : pal.cardBg,
            borderRadius: radius,
            border: Border.all(
              color: (isActive || isLoop)
                  ? (pal.isPaper
                        ? const Color(0xFFD9CFC6)
                        : const Color.fromRGBO(255, 255, 255, 0.22))
                  : pal.cardBorder,
            ),
          ),
          child: KeyedSubtree(
            key: _keyForCue(cue.id),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                children: [
                  if (isActive)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 2.5,
                      child: ColoredBox(color: bookmarkColor),
                    ),
                  Padding(
                    padding: EdgeInsets.all(s.rem(0.625)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            evPanelTap(
                              label: '跳转到 ${evFormatPlayerTime(cue.start)}',
                              onTap: () => ctrl.jumpToCue(cue),
                              child: Text(
                                evFormatPlayerTime(cue.start),
                                style: t
                                    .bodyStyle(
                                      s.font(0.8125),
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: isActive
                                          ? activeAccent
                                          : pal.subInk,
                                    )
                                    .copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                            if (isLoop) ...[
                              SizedBox(width: s.rem(0.375)),
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.rem(0.375),
                                  vertical: s.rem(0.0625),
                                ),
                                decoration: BoxDecoration(
                                  color: pal.isPaper
                                      ? const Color.fromRGBO(181, 83, 47, 0.14)
                                      : const Color.fromRGBO(
                                          255,
                                          255,
                                          255,
                                          0.16,
                                        ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '复读中',
                                  style: t.bodyStyle(
                                    s.font(0.75),
                                    fontWeight: FontWeight.w600,
                                    color: pal.isPaper
                                        ? _kPaperDeep
                                        : const Color(0xFFFFFFFF),
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                            evPanelTap(
                              tooltip: '单句复读',
                              onTap: () {
                                if (!ctrl.enabled) ctrl.setEnabled(true);
                                ctrl.toggleLoopCue(cue);
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.rem(0.25),
                                ),
                                child: EvIcon(
                                  EvIcons.refresh,
                                  size: s.rem(0.875),
                                  color: isLoop ? activeAccent : pal.subInk,
                                ),
                              ),
                            ),
                            evPanelTap(
                              key: Key('ev_learn_row_explain_${cue.id}'),
                              tooltip: '整句精讲',
                              onTap: () =>
                                  unawaited(ctrl.analyzeCueSentence(cue)),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.rem(0.25),
                                ),
                                child: EvIcon(
                                  EvIcons.spark,
                                  size: s.rem(0.875),
                                  color: pal.subInk,
                                ),
                              ),
                            ),
                            evPanelTap(
                              tooltip: '收藏金句',
                              onTap: () => unawaited(ctrl.saveCueAsQuote(cue)),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: s.rem(0.25),
                                ),
                                child: EvIcon(
                                  EvIcons.star,
                                  size: s.rem(0.875),
                                  color: pal.subInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: s.rem(0.3)),
                        if (hideForeign)
                          evPanelTap(
                            onTap: () => ctrl.jumpToCue(cue),
                            child: Text(
                              '盲听已隐藏原文（点击跳转该句）',
                              style: t.bodyStyle(
                                s.font(0.8125),
                                color: pal.subInk,
                              ),
                            ),
                          )
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final line in effectiveLines)
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    for (final token in tokenizeLearningText(
                                      line,
                                    ))
                                      if (!token.isWord)
                                        Text(
                                          token.text,
                                          style: t.bodyStyle(
                                            s.font(0.875),
                                            color: pal.ink,
                                            height: 1.4,
                                          ),
                                        )
                                      else
                                        evPanelTap(
                                          canRequestFocus: false,
                                          onTap: () => unawaited(
                                            ctrl.lookupWordInCue(
                                              token.lookupWord ?? token.text,
                                              cue,
                                            ),
                                          ),
                                          child: Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: s.rem(0.1),
                                            ),
                                            decoration: ctrl.isWordSaved(
                                              token.lookupWord ?? token.text,
                                              currentItemOnly: true,
                                            )
                                                ? BoxDecoration(
                                                    border: Border(
                                                      bottom: BorderSide(
                                                        color:
                                                            savedUnderlineColor,
                                                        width: 1.5,
                                                      ),
                                                    ),
                                                  )
                                                : null,
                                            child: Text(
                                              token.text,
                                              style: t.bodyStyle(
                                                s.font(0.875),
                                                fontWeight: isActive
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                color: pal.ink,
                                                height: 1.4,
                                              ),
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                            ],
                          ),
                        if (cue.translation?.trim().isNotEmpty == true &&
                            !hideZh)
                          Padding(
                            padding: EdgeInsets.only(top: s.rem(0.2)),
                            child: evPanelTap(
                              canRequestFocus: false,
                              onTap: () => ctrl.jumpToCue(cue),
                              child: Text(
                                cue.translation!,
                                style: t.bodyStyle(
                                  s.font(0.8125),
                                  color: pal.subInk,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFilmVocabList(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal,
    EvLearningController ctrl,
    List<VocabEntry> entries,
  ) {
    if (entries.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(s.rem(1.25)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvIcon(EvIcons.star, size: s.rem(1.75), color: pal.subInk),
                SizedBox(height: s.rem(0.5)),
                Text(
                  '本片还没有收藏生词',
                  style: t.bodyStyle(
                    s.font(0.9375),
                    fontWeight: FontWeight.w600,
                    color: pal.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.3)),
                Text(
                  '点击画面或对白中的任意单词查词并加入生词本。',
                  textAlign: TextAlign.center,
                  style: t.bodyStyle(s.font(0.8125), color: pal.subInk),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final jumpColor = pal.isPaper ? _kPaperDeep : pal.ink;

    return ListView.separated(
      padding: EdgeInsets.only(bottom: s.rem(0.75)),
      itemCount: entries.length,
      separatorBuilder: (_, _) => SizedBox(height: s.rem(0.45)),
      itemBuilder: (_, index) {
        final e = entries[index];
        return Container(
          key: Key('ev_learn_vocab_row_${e.id}'),
          padding: EdgeInsets.all(s.rem(0.6875)),
          decoration: BoxDecoration(
            color: pal.cardBg,
            borderRadius: BorderRadius.circular(s.rem(0.75)),
            border: Border.all(color: pal.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: s.rem(0.375),
                      children: [
                        Text(
                          e.word,
                          style: pal.isPaper
                              ? t.serifStyle(
                                  s.font(0.9375),
                                  fontWeight: FontWeight.w600,
                                  color: pal.ink,
                                )
                              : t.bodyStyle(
                                  s.font(0.9375),
                                  fontWeight: FontWeight.w700,
                                  color: pal.ink,
                                ),
                        ),
                        if (e.phonetic.isNotEmpty)
                          Text(
                            e.phonetic,
                            style: t.bodyStyle(
                              s.font(0.8125),
                              color: pal.subInk,
                            ),
                          ),
                      ],
                    ),
                  ),
                  evPanelTap(
                    tooltip: '发音',
                    onTap: () => ctrl.speak(e.word),
                    child: Padding(
                      padding: EdgeInsets.all(s.rem(0.2)),
                      child: EvIcon(
                        EvIcons.vol,
                        size: s.rem(0.875),
                        color: pal.subInk,
                      ),
                    ),
                  ),
                  evPanelTap(
                    tooltip: '跳转片段',
                    onTap: () => widget.onSeek(e.timestamp),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: s.rem(0.35)),
                      child: Text(
                        '▶ ${evFormatPlayerTime(e.timestamp)}',
                        style: t
                            .bodyStyle(
                              s.font(0.8125),
                              fontWeight: FontWeight.w600,
                              color: jumpColor,
                            )
                            .copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ),
                  ),
                  evPanelTap(
                    key: Key('ev_learn_vocab_remove_${e.id}'),
                    tooltip: '移出生词本',
                    onTap: () => unawaited(ctrl.removeVocabEntry(e)),
                    child: Padding(
                      padding: EdgeInsets.all(s.rem(0.2)),
                      child: EvIcon(
                        EvIcons.x,
                        size: s.rem(0.8125),
                        color: pal.subInk,
                      ),
                    ),
                  ),
                ],
              ),
              if (e.meaning.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: s.rem(0.25)),
                  child: Text(
                    e.meaning,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(s.font(0.8125), color: pal.ink),
                  ),
                ),
              if (e.sentenceForeign.isNotEmpty && e.kind == VocabKind.word)
                Padding(
                  padding: EdgeInsets.only(top: s.rem(0.25)),
                  child: Text(
                    e.sentenceForeign,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(s.font(0.8125), color: pal.subInk),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _EmbeddedLookupDrawer extends StatelessWidget {
  const _EmbeddedLookupDrawer({required this.controller});

  final EvLearningController controller;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final cue = controller.selectedCue;
    if (cue == null) return const SizedBox.shrink();

    final isSentence = controller.showingSentenceAnalysis;
    final word = controller.selectedWord;
    final saved =
        word != null && controller.isWordSaved(word, currentItemOnly: true);
    final errColor = pal.isPaper
        ? const Color(0xFFC8463A)
        : const Color(0xFFFF8A80);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: s.rem(15.5)),
      child: Container(
        key: const Key('ev_learning_embedded_lookup'),
        padding: EdgeInsets.all(s.rem(0.75)),
        decoration: BoxDecoration(
          color: pal.isPaper
              ? const Color(0xFFFFFFFF)
              : const Color.fromRGBO(255, 255, 255, 0.07),
          borderRadius: BorderRadius.circular(s.rem(0.875)),
          border: Border.all(
            color: pal.isPaper
                ? pal.cardBorder
                : const Color.fromRGBO(255, 255, 255, 0.12),
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(s.rem(0.15)),
                    decoration: BoxDecoration(
                      color: pal.segBg,
                      borderRadius: BorderRadius.circular(s.rem(0.55)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        evPanelTap(
                          label: '释义',
                          selected: !isSentence,
                          onTap: () =>
                              controller.switchLookupTab(sentence: false),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s.rem(0.55),
                              vertical: s.rem(0.22),
                            ),
                            decoration: BoxDecoration(
                              color: !isSentence
                                  ? pal.segActiveBg
                                  : evTransparent,
                              borderRadius: BorderRadius.circular(s.rem(0.4)),
                            ),
                            child: Text(
                              '释义',
                              style: t.bodyStyle(
                                s.font(0.8125),
                                fontWeight: FontWeight.w600,
                                color: !isSentence
                                    ? pal.segActiveFg
                                    : pal.segInactiveFg,
                              ),
                            ),
                          ),
                        ),
                        evPanelTap(
                          key: const Key('ev_embedded_sentence_tab'),
                          label: '整句精讲',
                          selected: isSentence,
                          onTap: () =>
                              controller.switchLookupTab(sentence: true),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s.rem(0.55),
                              vertical: s.rem(0.22),
                            ),
                            decoration: BoxDecoration(
                              color: isSentence
                                  ? pal.segActiveBg
                                  : evTransparent,
                              borderRadius: BorderRadius.circular(s.rem(0.4)),
                            ),
                            child: Text(
                              '整句精讲',
                              style: t.bodyStyle(
                                s.font(0.8125),
                                fontWeight: FontWeight.w600,
                                color: isSentence
                                    ? pal.segActiveFg
                                    : pal.segInactiveFg,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  evPanelTap(
                    key: const Key('ev_embedded_lookup_close'),
                    tooltip: '关闭',
                    onTap: () => controller.closeLookup(),
                    child: Padding(
                      padding: EdgeInsets.all(s.rem(0.15)),
                      child: EvIcon(
                        EvIcons.x,
                        size: s.rem(0.875),
                        color: pal.subInk,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: s.rem(0.5)),
              if (!isSentence) ...[
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: s.rem(0.375),
                        children: [
                          Text(
                            controller.wordResult?.lemma.isNotEmpty == true
                                ? controller.wordResult!.lemma
                                : (word ?? ''),
                            style: pal.isPaper
                                ? t.serifStyle(
                                    s.font(1.125),
                                    fontWeight: FontWeight.w600,
                                    color: pal.ink,
                                  )
                                : t.bodyStyle(
                                    s.font(1.0625),
                                    fontWeight: FontWeight.w700,
                                    color: pal.ink,
                                  ),
                          ),
                          if (controller.wordResult?.phonetic.isNotEmpty ==
                              true)
                            Text(
                              controller.wordResult!.phonetic,
                              style: t.bodyStyle(
                                s.font(0.8125),
                                color: pal.subInk,
                              ),
                            ),
                          if (controller.wordResult?.partOfSpeech.isNotEmpty ==
                              true)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: s.rem(0.375),
                                vertical: s.rem(0.0625),
                              ),
                              decoration: BoxDecoration(
                                color: pal.badgeBg,
                                borderRadius: BorderRadius.circular(
                                  s.rem(0.3125),
                                ),
                              ),
                              child: Text(
                                controller.wordResult!.partOfSpeech,
                                style: t.bodyStyle(
                                  s.font(0.8125),
                                  fontWeight: FontWeight.w600,
                                  color: pal.checkColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (word != null)
                      evPanelTap(
                        key: const Key('ev_embedded_speak_btn'),
                        tooltip: '朗读发音',
                        onTap: () => controller.speak(word),
                        child: Padding(
                          padding: EdgeInsets.all(s.rem(0.25)),
                          child: EvIcon(
                            EvIcons.vol,
                            size: s.rem(0.9375),
                            color: pal.ink,
                          ),
                        ),
                      ),
                    if (word != null)
                      evPanelTap(
                        key: const Key('ev_embedded_save_btn'),
                        label: saved ? '移出生词本' : '生词本',
                        onTap: () => unawaited(controller.saveCurrentWord()),
                        child: Container(
                          margin: EdgeInsets.only(left: s.rem(0.25)),
                          padding: EdgeInsets.symmetric(
                            horizontal: s.rem(0.55),
                            vertical: s.rem(0.25),
                          ),
                          decoration: BoxDecoration(
                            color: saved ? pal.ghostBg : pal.primaryBg,
                            borderRadius: BorderRadius.circular(
                              pal.isPaper ? s.rem(0.45) : 999,
                            ),
                          ),
                          child: Text(
                            saved ? '移出生词本' : '生词本',
                            style: t.bodyStyle(
                              s.font(0.8125),
                              fontWeight: FontWeight.w600,
                              color: saved ? pal.ghostFg : pal.primaryFg,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: s.rem(0.4)),
                EvWordLookupContent(
                  controller: controller,
                  pal: pal,
                  errorColor: errColor,
                ),
              ] else ...[
                if (controller.sentenceLoading)
                  Text(
                    '正在精讲整句结构与表达…',
                    style: t.bodyStyle(s.font(0.8125), color: pal.subInk),
                  )
                else if (controller.sentenceError != null)
                  Text(
                    controller.sentenceError!,
                    style: t.bodyStyle(s.font(0.8125), color: errColor),
                  )
                else if (controller.sentenceResult case final res?) ...[
                  if (res.translation.isNotEmpty)
                    Text(
                      res.translation,
                      style: t.bodyStyle(
                        s.font(0.875),
                        fontWeight: FontWeight.w600,
                        color: pal.ink,
                      ),
                    ),
                  if (res.structure.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: s.rem(0.25)),
                      child: Text(
                        res.structure,
                        style: t.bodyStyle(
                          s.font(0.8125),
                          color: pal.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (res.keyPhrases.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: s.rem(0.35)),
                      child: Wrap(
                        spacing: s.rem(0.3),
                        runSpacing: s.rem(0.3),
                        children: [
                          for (final p in res.keyPhrases)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: s.rem(0.45),
                                vertical: s.rem(0.18),
                              ),
                              decoration: BoxDecoration(
                                color: pal.badgeBg,
                                borderRadius: BorderRadius.circular(
                                  s.rem(0.35),
                                ),
                              ),
                              child: Text(
                                '${p.phrase} · ${p.meaning}',
                                style: t.bodyStyle(
                                  s.font(0.8125),
                                  color: pal.badgeFg,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (res.notes.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: s.rem(0.3)),
                      child: Text(
                        res.notes,
                        style: t.bodyStyle(
                          s.font(0.8125),
                          color: pal.subInk,
                          height: 1.35,
                        ),
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.only(top: s.rem(0.45)),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: evPanelTap(
                        label: '收藏金句',
                        onTap: () => unawaited(controller.saveCueAsQuote(cue)),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: s.rem(0.65),
                            vertical: s.rem(0.28),
                          ),
                          decoration: BoxDecoration(
                            color: pal.ghostBg,
                            borderRadius: BorderRadius.circular(
                              pal.isPaper ? s.rem(0.45) : 999,
                            ),
                          ),
                          child: Text(
                            '收藏金句',
                            style: t.bodyStyle(
                              s.font(0.8125),
                              fontWeight: FontWeight.w600,
                              color: pal.ghostFg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
