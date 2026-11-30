import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_word_details.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kWhite = Color(0xFFFFFFFF);
const _kTerracottaDeep = Color(0xFFB5532F);

/// Interactive bilingual subtitle overlay rendered over video during Learning Mode.
/// Supports word clicking, hover auto-pause, 3-level masking + peek, sofa D-pad
/// word stepping, and a compact floating lookup card when the side panel is closed.
class EvLearningSubtitleOverlay extends StatelessWidget {
  const EvLearningSubtitleOverlay({
    super.key,
    required this.controller,
    required this.controlsVisible,
    required this.panelOpen,
    this.bottomOffset,
    this.scrubHovering = false,
    this.creditsActive = false,
    this.hidden = false,
    this.onOpenSubtitlesTab,
    this.onStartAiSubtitles,
    this.onOpenLearningPanel,
  });

  final EvLearningController controller;
  final bool controlsVisible;
  final bool panelOpen;
  final double? bottomOffset;
  final bool scrubHovering;
  final bool creditsActive;
  final bool hidden;
  final VoidCallback? onOpenSubtitlesTab;
  final VoidCallback? onStartAiSubtitles;
  final VoidCallback? onOpenLearningPanel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ctrl = controller;
        if (!ctrl.enabled || creditsActive || scrubHovering || hidden) {
          return const SizedBox.shrink();
        }
        final cue = ctrl.displayCue;
        if (cue == null && !ctrl.hasLookupOpen) {
          return const SizedBox.shrink();
        }
        final showCueBox = cue != null &&
            !(ctrl.maskMode == LearningMaskMode.blind &&
                !ctrl.peeking &&
                !ctrl.wordFocusActive &&
                // The open lookup reveals only its own sentence; blind
                // listening continues for later lines while it stays open.
                !(ctrl.hasLookupOpen && ctrl.selectedCue?.id == cue.id));
        if (!showCueBox && (panelOpen || !ctrl.hasLookupOpen)) {
          return const SizedBox.shrink();
        }
        final theme = EvTheme.of(context);
        final scale = EvScale.of(context);
        // Learning subtitle height stays fixed regardless of controls visibility
        // so words never jump away from the pointer while hovering or clicking.
        final resolvedBottom = bottomOffset ?? scale.rem(10.5);

        return AnimatedPositioned(
          key: const Key('ev_learning_subtitle_overlay'),
          duration: const Duration(milliseconds: 350),
          curve: const Cubic(0.2, 0.8, 0.2, 1.0),
          left: scale.rem(1.5),
          right: panelOpen ? scale.rem(30.5) : scale.rem(1.5),
          bottom: resolvedBottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!panelOpen && ctrl.hasLookupOpen)
                Padding(
                  padding: EdgeInsets.only(bottom: scale.rem(0.75)),
                  child: _FloatingLookupCard(
                    controller: ctrl,
                    maxHeight: (scale.size.height - resolvedBottom - scale.rem(7))
                        .clamp(scale.rem(6), scale.rem(26))
                        .toDouble(),
                    onOpenPanel: onOpenLearningPanel,
                  ),
                ),
              if (showCueBox)
                _InteractiveCueBox(
                  cue: cue,
                  controller: ctrl,
                  theme: theme,
                  scale: scale,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _InteractiveCueBox extends StatefulWidget {
  const _InteractiveCueBox({
    required this.cue,
    required this.controller,
    required this.theme,
    required this.scale,
  });

  final BilingualCue cue;
  final EvLearningController controller;
  final EvTheme theme;
  final EvScale scale;

  @override
  State<_InteractiveCueBox> createState() => _InteractiveCueBoxState();
}

class _InteractiveCueBoxState extends State<_InteractiveCueBox> {
  bool _cueHovered = false;
  String? _hoveredWordKey;

  @override
  void didUpdateWidget(_InteractiveCueBox old) {
    super.didUpdateWidget(old);
    if (old.cue.id != widget.cue.id && _hoveredWordKey != null) {
      _hoveredWordKey = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cue = widget.cue;
    final controller = widget.controller;
    final theme = widget.theme;
    final scale = widget.scale;
    final mask = controller.maskMode;
    final revealAll = controller.peeking;

    // Split multi-line foreign cues into separate Wraps so newline tokens never
    // create 2-line punctuation boxes that misalign vertically with words.
    final lines = [
      for (final raw in cue.foreignText.split('\n'))
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
    final effectiveLines = lines.isEmpty ? [cue.foreignText.trim()] : lines;

    var wordOrdinal = -1;
    final hasTranslation = cue.translation?.trim().isNotEmpty == true;
    final unmaskedTranslation =
        mask == LearningMaskMode.bilingual || revealAll || _cueHovered;
    final showBlurredTranslation =
        hasTranslation && mask == LearningMaskMode.foreignOnly && !unmaskedTranslation;
    final showTranslation = hasTranslation && unmaskedTranslation;
    final showTranslating =
        !hasTranslation && (mask == LearningMaskMode.bilingual || revealAll) && controller.translatingCurrentCue;

    final foreignBase =
        (theme.isPaper
                ? theme.serifStyle(
                    scale.font(1.875),
                    fontWeight: FontWeight.w600,
                    color: _kWhite,
                    height: 1.35,
                  )
                : theme.bodyStyle(
                    scale.font(1.875),
                    fontWeight: FontWeight.w600,
                    color: _kWhite,
                    height: 1.35,
                  ))
            .copyWith(
              shadows: const [
                Shadow(
                  offset: Offset(0, 1),
                  blurRadius: 4,
                  color: Color(0xE6000000),
                ),
                Shadow(
                  offset: Offset(0, 2),
                  blurRadius: 10,
                  color: Color(0xCC000000),
                ),
              ],
            );

    final showBackdrop =
        _cueHovered ||
        controller.wordFocusActive ||
        (controller.hasLookupOpen && controller.selectedCue?.id == cue.id) ||
        controller.loopingCue?.id == cue.id;

    return MouseRegion(
      onEnter: (_) {
        setState(() => _cueHovered = true);
        controller.setSubtitleHovered(true);
      },
      onExit: (_) {
        setState(() {
          _cueHovered = false;
          _hoveredWordKey = null;
        });
        controller.setSubtitleHovered(false);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scale.rem(54.0)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(scale.rem(1.0)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: AnimatedContainer(
              key: Key('ev_learning_cue_${cue.id}'),
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(
                horizontal: scale.rem(1.6),
                vertical: scale.rem(0.9),
              ),
              decoration: BoxDecoration(
                color: showBackdrop
                    ? const Color(0x99101014)
                    : const Color(0x6B000000),
                borderRadius: BorderRadius.circular(scale.rem(1.0)),
                border: Border.all(
                  color: controller.loopingCue?.id == cue.id
                      ? (theme.isPaper
                            ? const Color.fromRGBO(217, 119, 87, 0.65)
                            : const Color(0x99F3B48F))
                      : showBackdrop
                      ? const Color(0x24FFFFFF)
                      : const Color(0x00000000),
                ),
              ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var lineIdx = 0; lineIdx < effectiveLines.length; lineIdx++)
                Builder(
                  builder: (_) {
                    final tokens = tokenizeLearningText(
                      effectiveLines[lineIdx],
                    );
                    return Wrap(
                      alignment: WrapAlignment.center,
                      runAlignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (var i = 0; i < tokens.length; i++)
                          Builder(
                            builder: (_) {
                              final token = tokens[i];
                              if (!token.isWord) {
                                return Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: scale.rem(0.05),
                                  ),
                                  child: Text(token.text, style: foreignBase),
                                );
                              }
                              wordOrdinal++;
                              final myOrd = wordOrdinal;
                              final lookupWord = token.lookupWord ?? token.text;
                              final wordKey = '${cue.id}:$lineIdx:$i';
                              final isSelected =
                                  controller.selectedCue?.id == cue.id &&
                                  controller.selectedWord != null &&
                                  normalizeLearningWord(
                                        controller.selectedWord!,
                                      ) ==
                                      normalizeLearningWord(lookupWord);
                              final isFocused =
                                  controller.wordFocusActive &&
                                  controller.focusedWordIndex == myOrd;
                              final isHovered = _hoveredWordKey == wordKey;
                              final isSaved = controller.isWordSaved(
                                lookupWord,
                              );

                              final wordAccent = theme.isPaper
                                  ? const Color(0xFFD97757)
                                  : const Color(0xFFF3B48F);
                              final bg = isSelected || isFocused
                                  ? (theme.isPaper
                                        ? const Color.fromRGBO(217, 119, 87, 0.30)
                                        : const Color(0x38F3B48F))
                                  : (isHovered || isSaved)
                                  ? (theme.isPaper
                                        ? const Color.fromRGBO(217, 119, 87, 0.22)
                                        : const Color(0x2EF3B48F))
                                  : const Color(0x00000000);

                              return MouseRegion(
                                cursor: SystemMouseCursors.click,
                                onEnter: (_) =>
                                    setState(() => _hoveredWordKey = wordKey),
                                onExit: (_) {
                                  if (_hoveredWordKey == wordKey) {
                                    setState(() => _hoveredWordKey = null);
                                  }
                                },
                                child: GestureDetector(
                                  key: Key('ev_learning_word_${cue.id}_$myOrd'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => unawaited(
                                    controller.lookupWordInCue(lookupWord, cue),
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: scale.rem(0.18),
                                      vertical: scale.rem(0.05),
                                    ),
                                    decoration: BoxDecoration(
                                      color: bg,
                                      borderRadius: BorderRadius.circular(
                                        scale.rem(0.25),
                                      ),
                                      border: isFocused
                                          ? Border.all(
                                              color: wordAccent,
                                              width: 1.5,
                                            )
                                          : (isSelected || isHovered || isSaved)
                                          ? Border(
                                              bottom: BorderSide(
                                                color: wordAccent,
                                                width: 2.0,
                                              ),
                                            )
                                          : null,
                                    ),
                                    child: Text(token.text, style: foreignBase),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              if (showTranslation)
                Padding(
                  padding: EdgeInsets.only(top: scale.rem(0.375)),
                  child: Text(
                    cue.translation!,
                    key: const Key('ev_learning_cue_translation'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme
                        .bodyStyle(
                          scale.font(1.25),
                          fontWeight: FontWeight.w500,
                          color: const Color(0xE6F5F5F7),
                          height: 1.35,
                        )
                        .copyWith(
                          shadows: const [
                            Shadow(
                              offset: Offset(0, 1),
                              blurRadius: 4,
                              color: Color(0xE6000000),
                            ),
                          ],
                        ),
                  ),
                )
              else if (showBlurredTranslation)
                Padding(
                  padding: EdgeInsets.only(top: scale.rem(0.375)),
                  child: ImageFiltered(
                    key: const Key('ev_learning_cue_translation_masked'),
                    imageFilter: ui.ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0),
                    child: Text(
                      cue.translation!,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.font(1.25),
                        fontWeight: FontWeight.w500,
                        color: const Color(0x8CFFFFFF),
                        height: 1.35,
                      ),
                    ),
                  ),
                )
              else if (showTranslating)
                Padding(
                  padding: EdgeInsets.only(top: scale.rem(0.3)),
                  child: Text(
                    '正在翻译…',
                    key: const Key('ev_learning_cue_translating'),
                    style: theme.bodyStyle(
                      scale.font(0.875),
                      color: const Color(0xB3FFFFFF),
                    ),
                  ),
                ),
              if (controller.wordFocusActive)
                Padding(
                  padding: EdgeInsets.only(top: scale.rem(0.35)),
                  child: Text(
                    controller.hasLookupOpen
                        ? '←/→ 切词 · Enter/A 收藏 · ↑/↓ 精讲 · Esc/B 继续'
                        : '←/→ 选词 · Enter/A 查词 · Esc/B 继续',
                    key: const Key('ev_learning_word_focus_hint'),
                    style: theme.bodyStyle(
                      scale.font(0.75),
                      color: const Color(0xB3FFFFFF),
                    ),
                  ),
                ),
            ],
          ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingLookupCard extends StatelessWidget {
  const _FloatingLookupCard({
    required this.controller,
    required this.maxHeight,
    this.onOpenPanel,
  });

  final EvLearningController controller;
  final VoidCallback? onOpenPanel;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final paper = pal.isPaper;
    final cue = controller.selectedCue;
    if (cue == null) return const SizedBox.shrink();

    final bg = paper
        ? const Color.fromRGBO(250, 249, 245, 0.94)
        : const Color.fromRGBO(26, 26, 31, 0.84);
    final border = paper
        ? const Color.fromRGBO(20, 20, 19, 0.09)
        : const Color.fromRGBO(255, 255, 255, 0.09);
    final ink = pal.ink;
    final sub = pal.subInk;
    final accent = paper ? _kTerracottaDeep : const Color(0xD9FFFFFF);
    final word = controller.selectedWord;
    final isSentence = controller.showingSentenceAnalysis;
    final saved = word != null && controller.isWordSaved(word, currentItemOnly: true);

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(34.0), maxHeight: maxHeight),
      child: ClipRRect(
        key: const Key('ev_learning_floating_lookup'),
        borderRadius: BorderRadius.circular(s.rem(1.25)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: paper ? 30 : 38,
            sigmaY: paper ? 30 : 38,
          ),
          child: Container(
            padding: EdgeInsets.all(s.rem(1.0)),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(s.rem(1.25)),
              border: Border.all(color: border),
              boxShadow: [
                BoxShadow(
                  offset: Offset(0, s.rem(paper ? 0.5 : 0.75)),
                  blurRadius: s.rem(paper ? 1.75 : 2.5),
                  color: Color.fromRGBO(0, 0, 0, paper ? 0.18 : 0.42),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(s.rem(0.1875)),
                        decoration: BoxDecoration(
                          color: pal.segBg,
                          borderRadius: BorderRadius.circular(s.rem(0.625)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SegTab(
                              label: '释义',
                              active: !isSentence,
                              pal: pal,
                              onTap: () =>
                                  controller.switchLookupTab(sentence: false),
                            ),
                            _SegTab(
                              key: const Key('ev_floating_sentence_tab'),
                              label: '整句精讲',
                              active: isSentence,
                              pal: pal,
                              onTap: () =>
                                  controller.switchLookupTab(sentence: true),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (onOpenPanel != null)
                        _IconCircleBtn(
                          tooltip: '学习面板',
                          icon: EvIcons.panelRight,
                          fg: sub,
                          hoverBg: pal.rowHover,
                          onTap: onOpenPanel!,
                        ),
                      _IconCircleBtn(
                        key: const Key('ev_floating_lookup_close'),
                        tooltip: '关闭 (Esc)',
                        icon: EvIcons.x,
                        fg: sub,
                        hoverBg: pal.rowHover,
                        onTap: () =>
                            controller.closeLookup(exitWordFocusToo: true),
                      ),
                    ],
                  ),
                  SizedBox(height: s.rem(0.75)),
                  if (!isSentence) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: s.rem(0.5),
                            children: [
                              Text(
                                controller.wordResult?.lemma.isNotEmpty == true
                                    ? controller.wordResult!.lemma
                                    : (word ?? ''),
                                style: paper
                                    ? t.serifStyle(
                                        s.font(1.25),
                                        fontWeight: FontWeight.w600,
                                        color: ink,
                                      )
                                    : t.bodyStyle(
                                        s.font(1.1875),
                                        fontWeight: FontWeight.w700,
                                        color: ink,
                                      ),
                              ),
                              if (controller.wordResult?.phonetic.isNotEmpty ==
                                  true)
                                Text(
                                  controller.wordResult!.phonetic,
                                  style: t.bodyStyle(s.font(0.875), color: sub),
                                ),
                               if (controller
                                       .wordResult
                                       ?.partOfSpeech
                                       .isNotEmpty ==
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
                                       color: accent,
                                     ),
                                   ),
                                 ),
                            ],
                          ),
                        ),
                        if (word != null)
                          _IconCircleBtn(
                            key: const Key('ev_floating_speak_btn'),
                            tooltip: '朗读发音',
                            icon: EvIcons.vol,
                            fg: ink,
                            hoverBg: pal.rowHover,
                            onTap: () => controller.speak(word),
                          ),
                        SizedBox(width: s.rem(0.25)),
                        if (word != null)
                          _MiniChipButton(
                            key: const Key('ev_floating_save_btn'),
                            label: saved ? '移出生词本' : '生词本',
                            icon: saved ? EvIcons.x : EvIcons.star,
                            fg: saved ? pal.ink : pal.primaryFg,
                            bg: saved ? pal.ghostBg : pal.primaryBg,
                            onTap: () =>
                                unawaited(controller.saveCurrentWord()),
                          ),
                      ],
                    ),
                    SizedBox(height: s.rem(0.5)),
                    EvWordLookupContent(
                      controller: controller,
                      pal: pal,
                      errorColor: paper
                          ? const Color(0xFFC8463A)
                          : const Color(0xFFFF8A80),
                    ),
                  ] else ...[
                    if (controller.sentenceLoading)
                      Text(
                        '正在拆解整句语法与地道表达…',
                        style: t.bodyStyle(s.font(0.875), color: sub),
                      )
                     else if (controller.sentenceError != null)
                       Text(
                         controller.sentenceError!,
                         style: t.bodyStyle(
                           s.font(0.875),
                           color: paper ? const Color(0xFFC8463A) : const Color(0xFFFF8A80),
                         ),
                       )
                    else if (controller.sentenceResult case final res?) ...[
                      if (res.structure.isNotEmpty)
                        Text(
                          res.structure,
                          style: t.bodyStyle(
                            s.font(0.9375),
                            fontWeight: FontWeight.w600,
                            color: ink,
                            height: 1.45,
                          ),
                        ),
                      if (res.keyPhrases.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: s.rem(0.45)),
                          child: Wrap(
                            spacing: s.rem(0.375),
                            runSpacing: s.rem(0.375),
                            children: [
                              for (final p in res.keyPhrases)
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: s.rem(0.5),
                                    vertical: s.rem(0.22),
                                  ),
                                  decoration: BoxDecoration(
                                    color: pal.badgeBg,
                                    borderRadius: BorderRadius.circular(
                                      s.rem(0.4375),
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
                          padding: EdgeInsets.only(top: s.rem(0.4)),
                          child: Text(
                            res.notes,
                            style: t.bodyStyle(
                              s.font(0.8125),
                              color: sub,
                              height: 1.4,
                            ),
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SegTab extends StatelessWidget {
  const _SegTab({
    super.key,
    required this.label,
    required this.active,
    required this.pal,
    required this.onTap,
  });

  final String label;
  final bool active;
  final EvPanelPalette pal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return evPanelTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(
          horizontal: s.rem(0.6875),
          vertical: s.rem(0.28),
        ),
        decoration: BoxDecoration(
          color: active ? pal.segActiveBg : const Color(0x00000000),
          borderRadius: BorderRadius.circular(s.rem(0.4375)),
        ),
        child: Text(
          label,
          style: t.bodyStyle(
            s.font(0.8125),
            fontWeight: FontWeight.w600,
            color: active ? pal.segActiveFg : pal.segInactiveFg,
          ),
        ),
      ),
    );
  }
}

class _IconCircleBtn extends StatefulWidget {
  const _IconCircleBtn({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.fg,
    required this.hoverBg,
    required this.onTap,
  });

  final String tooltip;
  final EvIconData icon;
  final Color fg;
  final Color hoverBg;
  final VoidCallback onTap;

  @override
  State<_IconCircleBtn> createState() => _IconCircleBtnState();
}

class _IconCircleBtnState extends State<_IconCircleBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: s.rem(2.0),
            height: s.rem(2.0),
            decoration: BoxDecoration(
              color: _hovered ? widget.hoverBg : const Color(0x00000000),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: EvIcon(widget.icon, size: s.rem(0.9375), color: widget.fg),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniChipButton extends StatelessWidget {
  const _MiniChipButton({
    super.key,
    required this.label,
    this.icon,
    required this.fg,
    required this.bg,
    required this.onTap,
  });

  final String label;
  final EvIconData? icon;
  final Color fg;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: s.rem(0.6875),
            vertical: s.rem(0.3),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(t.isPaper ? s.rem(0.5) : 999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: s.rem(0.3),
            children: [
              if (icon != null) EvIcon(icon!, size: s.rem(0.8125), color: fg),
              Text(
                label,
                style: t.bodyStyle(
                  s.font(0.8125),
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
