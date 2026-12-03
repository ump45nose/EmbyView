import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/learning/ev_tv_learning_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kVocabUnderline = Color(0xFFD97757);
const _kVocabTint = Color.fromRGBO(217, 119, 87, 0.18);

/// Fixed-position TV learning subtitle box plugged into W3.1's `learningSubtitleBuilder`.
/// Zero `BackdropFilter`, zero `ImageFiltered`, zero steady-state `Opacity`.
class EvTvLearningSubtitle extends StatefulWidget {
  const EvTvLearningSubtitle({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvLearningSubtitle> createState() => _EvTvLearningSubtitleState();
}

class _EvTvLearningSubtitleState extends State<EvTvLearningSubtitle> {
  late EvTvLearningController _learn;

  @override void initState() { super.initState(); _learn = EvTvLearningController.of(widget.controller)..attachHost(); }

  @override
  void didUpdateWidget(EvTvLearningSubtitle old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) { _learn.detachHost(); _learn = EvTvLearningController.of(widget.controller)..attachHost(); }
  }

  @override void dispose() { _learn.detachHost(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        c.creditsState, c.pauseCardVisible, c.scrubFocused, c.scrubTarget, c.activeDrawer,
        c.subtitleRightOffsetDu, c.subtitleFontScale,
        _learn.displayCue, _learn.maskMode, _learn.peeking, _learn.wordSelectActive, _learn.focusedWordIndex,
        _learn.vocabVersion, _learn.vocabOpen,
      ]),
      builder: (_, _) {
        final cue = _learn.displayCue.value;
        if (cue == null || c.isCreditsActive || c.pauseCardVisible.value || c.scrubFocused.value || c.hasActiveScrub || c.hasOpenDrawer || _learn.vocabOpen.value) {
          return const SizedBox.shrink();
        }
        final fScale = c.subtitleFontScale.value, mask = _learn.maskMode.value, selecting = _learn.wordSelectActive.value;
        final peek = _learn.peeking.value || selecting, blindMasked = mask == LearningMaskMode.blind && !peek;
        final zhMasked = (mask == LearningMaskMode.foreignOnly || mask == LearningMaskMode.blind) && !peek;
        final foreignSize = scale.displayFont(48 * fScale), translation = cue.translation?.trim() ?? '';

        var wordCursor = 0;
        final foreignChildren = <Widget>[];
        for (final tok in tokenizeLearningText(cue.foreignText)) {
          if (!tok.isWord) {
            foreignChildren.add(Text(tok.text, style: theme.bodyStyle(foreignSize, fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF), height: 1.25)));
            continue;
          }
          final wIdx = wordCursor++, focused = selecting && wIdx == _learn.focusedWordIndex.value;
          final saved = !focused && _learn.isWordSaved(tok.lookupWord ?? tok.text);
          foreignChildren.add(GestureDetector(
            key: Key('ev_tv_learn_word_$wIdx'), behavior: HitTestBehavior.opaque, onTap: () => _learn.enterWordSelect(initialWordIndex: wIdx),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(focused ? 8 : (saved ? 5 : 2)), vertical: scale.dp(2)),
              decoration: BoxDecoration(
                color: focused ? const Color(0xFFFFFFFF) : (saved ? _kVocabTint : const Color(0x00000000)),
                borderRadius: BorderRadius.circular(scale.dp(focused ? 10 : 6)),
                border: saved ? Border(bottom: BorderSide(color: _kVocabUnderline, width: scale.dp(3))) : null,
                boxShadow: focused ? [
                  BoxShadow(color: const Color.fromRGBO(255, 255, 255, 0.30), spreadRadius: scale.dp(4)),
                  BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.40), offset: Offset(0, scale.dp(4)), blurRadius: scale.dp(10)),
                ] : null,
              ),
              child: Text(tok.text, style: theme.bodyStyle(foreignSize, fontWeight: FontWeight.w600, color: focused ? const Color(0xFF0B0B0D) : const Color(0xFFFFFFFF), height: 1.25)),
            ),
          ));
        }

        return AnimatedPositioned(
          key: const Key('ev_tv_learn_subtitle_pos'), duration: EvDurations.normal, curve: EvCurves.out,
          left: scale.dp(96), right: scale.dp(96 + c.subtitleRightOffsetDu.value), bottom: scale.dp(selecting ? 220 : 280),
          child: Center(
            child: RepaintBoundary(
              child: Container(
                key: const Key('ev_tv_learn_subtitle_box'), constraints: BoxConstraints(maxWidth: scale.dp(1580)),
                padding: EdgeInsets.fromLTRB(scale.dp(36), scale.dp(20), scale.dp(36), scale.dp(22)),
                decoration: BoxDecoration(
                  color: const Color.fromRGBO(14, 14, 18, 0.74), borderRadius: BorderRadius.circular(scale.dp(23)),
                  border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.11)),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (blindMasked) _maskPill(theme, scale, key: const Key('ev_tv_learn_blind_mask'), text: '盲听遮罩 · 点偷看或按 ▲ 查词')
                  else Wrap(key: const Key('ev_tv_learn_foreign_line'), alignment: WrapAlignment.center, runAlignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center, runSpacing: scale.dp(4), children: foreignChildren),
                  if (translation.isNotEmpty && !blindMasked) ...[
                    SizedBox(height: scale.dp(10)),
                    if (zhMasked) _maskPill(theme, scale, key: const Key('ev_tv_learn_zh_masked'), text: '译文已遮罩 · 点偷看显示')
                    else Text(translation, key: const Key('ev_tv_learn_zh_text'), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(scale.bodyFont(31 * fScale), fontWeight: FontWeight.w500, color: const Color.fromRGBO(255, 255, 255, 0.88), height: 1.32)),
                  ],
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _maskPill(EvTheme theme, EvTvScale scale, {required Key key, required String text}) => Container(
    key: key, padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(8)),
    decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.14), borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color.fromRGBO(243, 180, 143, 0.24))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      EvIcon(EvIcons.eyeOff, size: scale.dp(20), color: const Color.fromRGBO(255, 255, 255, 0.72), forcePaper: false),
      SizedBox(width: scale.dp(10)),
      Text(text, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.auxFont(21), fontWeight: FontWeight.w500, color: const Color.fromRGBO(255, 255, 255, 0.76), height: 1.0)),
    ]),
  );
}
