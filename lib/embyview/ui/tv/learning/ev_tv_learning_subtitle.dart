import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kVocabUnderline = Color(0xFFD97757);
const _kWhite = Color(0xFFFFFFFF);
const _kInkDark = Color(0xFF0B0B0D);

/// TV learning subtitle layer with safe-inset centering, word-by-word selection,
/// and the trailing "说单词" voice lookup pill (`p13`–`p16`).
/// Zero `BackdropFilter`, zero `ImageFiltered`, zero legacy font methods.
class EvTvLearningSubtitle extends StatefulWidget {
  const EvTvLearningSubtitle({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLearningSubtitle> createState() => _EvTvLearningSubtitleState();
}

class _EvTvLearningSubtitleState extends State<EvTvLearningSubtitle> {
  late EvTvLearningController _learn;

  @override
  void initState() {
    super.initState();
    _learn = EvTvLearningController.of(widget.controller)..attachHost();
  }

  @override
  void didUpdateWidget(EvTvLearningSubtitle old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _learn.detachHost();
      _learn = EvTvLearningController.of(widget.controller)..attachHost();
    }
  }

  @override
  void dispose() {
    _learn.detachHost();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;

    return ListenableBuilder(
      listenable: Listenable.merge([
        c.surface,
        c.creditsState,
        c.pauseCardVisible,
        c.scrubFocused,
        c.scrubTarget,
        c.activeDrawer,
        c.subtitleSafeInsetsDu,
        c.subtitleBottomOverrideDu,
        c.subtitleFontScale,
        _learn.displayCue,
        _learn.maskMode,
        _learn.peeking,
        _learn.wordSelectActive,
        _learn.focusedWordIndex,
        _learn.lookup,
        _learn.vocabVersion,
        _learn.vocabOpen,
        _learn.singleRepeatEnabled,
        _learn.loopingCueId,
      ]),
      builder: (_, _) {
        final cue = _learn.displayCue.value;
        final surf = c.surface.value;
        final isPersonModal =
            surf.kind == EvTvSurfaceKind.modal && surf.modalKind == EvTvModalKind.person;
        if (cue == null ||
            c.isCreditsActive ||
            c.pauseCardVisible.value ||
            c.scrubFocused.value ||
            c.hasActiveScrub ||
            c.hasOpenDrawer ||
            isPersonModal ||
            _learn.vocabOpen.value) {
          return const SizedBox.shrink();
        }

        final fScale = c.subtitleFontScale.value;
        final mask = _learn.maskMode.value;
        final selecting = _learn.wordSelectActive.value;
        final isDictModal =
            surf.kind == EvTvSurfaceKind.modal && surf.modalKind == EvTvModalKind.dict;
        final peek = _learn.peeking.value || selecting;
        final blindMasked = mask == LearningMaskMode.blind && !peek;
        final zhMasked =
            (mask == LearningMaskMode.foreignOnly || mask == LearningMaskMode.blind) && !peek;
        final foreignSize = scale.display(48 * fScale);
        final zhSize = math.max(scale.type.body, scale.dp(32 * fScale));
        final translation = cue.translation?.trim() ?? '';
        final safe = c.subtitleSafeInsetsDu.value;
        final showControls = surf.kind == EvTvSurfaceKind.scrub ||
            surf.kind == EvTvSurfaceKind.bottomBar ||
            surf.kind == EvTvSurfaceKind.bottomPopup;
        final boxed = selecting ||
            surf.kind == EvTvSurfaceKind.leftPanel ||
            _learn.loopingCueId.value == cue.id;
        final bottomDu = c.subtitleBottomOverrideDu.value ??
            (selecting ? 64.0 : (showControls ? 226.0 : 88.0));

        final edge = scale.dp(1.5);
        final textShadows = boxed
            ? null
            : [
                Shadow(offset: Offset(-edge, -edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
                Shadow(offset: Offset(edge, -edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
                Shadow(offset: Offset(-edge, edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
                Shadow(offset: Offset(edge, edge), blurRadius: scale.dp(2), color: const Color.fromRGBO(0, 0, 0, 0.88)),
                Shadow(offset: Offset(0, scale.dp(2.5)), blurRadius: scale.dp(8), color: const Color.fromRGBO(0, 0, 0, 0.85)),
              ];

        final baseForeignStyle = (tokens.isPaper && !selecting
                ? theme.serifStyle(foreignSize, fontWeight: FontWeight.w500, color: _kWhite, height: 1.25)
                : theme.bodyStyle(foreignSize, fontWeight: FontWeight.w600, color: _kWhite, height: 1.25))
            .copyWith(shadows: textShadows);

        final lookedNorm = isDictModal && _learn.lookup.value != null
            ? normalizeLearningWord(_learn.lookup.value!.word)
            : '';

        var wordCursor = 0;
        final foreignChildren = <Widget>[];
        for (final tok in tokenizeLearningText(cue.foreignText)) {
          if (!tok.isWord) {
            final sep = tok.text.replaceAll(RegExp(r'\s+'), ' ');
            if (sep.isNotEmpty) foreignChildren.add(Text(sep, style: baseForeignStyle));
            continue;
          }
          final wIdx = wordCursor++;
          final norm = normalizeLearningWord(tok.lookupWord ?? tok.text);
          final focused = selecting && wIdx == _learn.focusedWordIndex.value;
          final looked = isDictModal && lookedNorm.isNotEmpty && norm == lookedNorm;
          final saved = _learn.isWordSaved(tok.lookupWord ?? tok.text);
          final activeBg = focused && !isDictModal
              ? _kWhite
              : (focused || looked
                    ? const Color.fromRGBO(255, 255, 255, 0.16)
                    : const Color(0x00000000));
          final activeFg = focused && !isDictModal ? _kInkDark : _kWhite;
          final activeBorder = focused && !isDictModal
              ? null
              : (focused
                    ? Border.all(color: const Color.fromRGBO(255, 255, 255, 0.82), width: math.max(1.5, scale.dp(2)))
                    : (saved
                          ? Border(bottom: BorderSide(color: _kVocabUnderline, width: math.max(2.0, scale.dp(3))))
                          : null));

          foreignChildren.add(
            GestureDetector(
              key: Key('ev_tv_learn_word_$wIdx'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_learn.openWordLookup(wordIndex: wIdx)),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: scale.dp(focused || looked ? 10 : (saved ? 4 : 2)),
                  vertical: scale.dp(2),
                ),
                decoration: BoxDecoration(
                  color: activeBg,
                  borderRadius: activeBorder is Border && activeBorder.top == BorderSide.none
                      ? null
                      : BorderRadius.circular(scale.dp(10)),
                  border: activeBorder,
                ),
                child: Text(
                  tok.text,
                  style: baseForeignStyle.copyWith(color: activeFg),
                ),
              ),
            ),
          );
        }

        if (selecting) {
          final voiceFocused = _learn.isVoicePillFocused;
          foreignChildren.add(
            GestureDetector(
              key: const Key('ev_tv_learn_voice_word_btn'),
              behavior: HitTestBehavior.opaque,
              onTap: _learn.openVoiceLookup,
              child: Container(
                margin: EdgeInsets.only(left: scale.dp(14)),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
                decoration: BoxDecoration(
                  color: voiceFocused ? _kWhite : const Color.fromRGBO(255, 255, 255, 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: voiceFocused ? _kWhite : const Color.fromRGBO(255, 255, 255, 0.22),
                    width: math.max(1.0, scale.dp(voiceFocused ? 2 : 1)),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvIcon(
                      EvIcons.mic,
                      size: scale.dp(24),
                      color: voiceFocused ? _kInkDark : _kWhite,
                      forcePaper: false,
                    ),
                    SizedBox(width: scale.dp(8)),
                    Text(
                      '说单词',
                      maxLines: 1,
                      softWrap: false,
                      style: theme.bodyStyle(
                        scale.type.aux,
                        fontWeight: FontWeight.w600,
                        color: voiceFocused ? _kInkDark : _kWhite,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final boxBorder = !boxed
            ? null
            : Border.all(
                color: tokens.isPaper && !selecting
                    ? const Color(0xFFD97757)
                    : Color.fromRGBO(255, 255, 255, selecting ? 0.14 : 0.36),
                width: math.max(1.0, scale.dp(1.5)),
              );

        return AnimatedPositioned(
          key: const Key('ev_tv_learn_subtitle_pos'),
          duration: EvDurations.normal,
          curve: EvCurves.out,
          left: scale.dp(48 + safe.left),
          right: scale.dp(48 + safe.right),
          bottom: scale.dp(bottomDu + safe.bottom),
          child: Center(
            child: RepaintBoundary(
              child: Container(
                key: const Key('ev_tv_learn_subtitle_box'),
                constraints: BoxConstraints(maxWidth: scale.dp(1560)),
                padding: boxed
                    ? EdgeInsets.fromLTRB(scale.dp(36), scale.dp(22), scale.dp(36), scale.dp(22))
                    : EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(8)),
                decoration: boxed
                    ? BoxDecoration(
                        color: Color.fromRGBO(12, 12, 16, selecting ? 0.84 : 0.74),
                        borderRadius: BorderRadius.circular(scale.dp(24)),
                        border: boxBorder,
                      )
                    : null,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (blindMasked)
                      _maskPill(
                        theme,
                        scale,
                        key: const Key('ev_tv_learn_blind_mask'),
                        text: '盲听遮罩 · 点偷看或按 ▲ 查词',
                      )
                    else
                      Wrap(
                        key: const Key('ev_tv_learn_foreign_line'),
                        alignment: WrapAlignment.center,
                        runAlignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: scale.dp(6),
                        children: foreignChildren,
                      ),
                    if (translation.isNotEmpty && !blindMasked) ...[
                      SizedBox(height: scale.dp(10)),
                      if (zhMasked)
                        _maskPill(
                          theme,
                          scale,
                          key: const Key('ev_tv_learn_zh_masked'),
                          text: '译文已遮罩 · 点偷看显示',
                        )
                      else
                        Text(
                          translation,
                          key: const Key('ev_tv_learn_zh_text'),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme
                              .bodyStyle(
                                zhSize,
                                fontWeight: FontWeight.w500,
                                color: const Color.fromRGBO(255, 255, 255, 0.88),
                                height: 1.32,
                              )
                              .copyWith(shadows: textShadows),
                        ),
                    ],
                    if (selecting) ...[
                      SizedBox(height: scale.dp(14)),
                      Text(
                        isDictModal
                            ? '◄ 发音 · OK 收藏 · ▲ 释义 / 精讲 · 返回 选词'
                            : '◄ ► 选词 · OK 查词 · 说单词 语音查词 · 返回 退出',
                        key: const Key('ev_tv_learn_word_hint'),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          scale.type.aux,
                          fontWeight: FontWeight.w400,
                          color: const Color.fromRGBO(255, 255, 255, 0.72),
                          height: 1.15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _maskPill(EvTheme theme, EvTvScale scale, {required Key key, required String text}) =>
      Container(
        key: key,
        padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(10)),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(255, 255, 255, 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color.fromRGBO(243, 180, 143, 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(
              EvIcons.eyeOff,
              size: scale.dp(24),
              color: const Color.fromRGBO(255, 255, 255, 0.78),
              forcePaper: false,
            ),
            SizedBox(width: scale.dp(10)),
            Text(
              text,
              maxLines: 1,
              softWrap: false,
              style: theme.bodyStyle(
                scale.type.aux,
                fontWeight: FontWeight.w500,
                color: const Color.fromRGBO(255, 255, 255, 0.84),
                height: 1.0,
              ),
            ),
          ],
        ),
      );
}
