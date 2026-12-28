import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../embyview.dart'
    show distinctSubtitleText, normalizeLearningWord, tokenizeLearningText;
import '../../../contracts/playback.dart';
import '../../../contracts/subtitles.dart';
import '../../player/overlays/ev_live_subtitle_layer.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_motion.dart';
import 'phone_player_metrics.dart';

/// Single source of truth for phone player subtitle safe insets (logical dp),
/// shared by both Flutter [PhonePlayerSubtitleLayer] and native
/// `PlaybackSession.setSubtitleSafeInsets(...)` (Media3 / mpv on Android).
///
/// When [forNative] is true, PiP and unobstructed states return zero: the
/// native view moves subtitles for any non-zero inset, and passing the display
/// cutout here would do that for the whole film.
EdgeInsets resolvePhonePlayerSubtitleSafeInsets({
  required EdgeInsets mediaPadding,
  required bool controlsVisible,
  required bool panelOpen,
  required bool creditsOpen,
  required bool lookupOpen,
  required bool compactPip,
  bool forNative = false,
}) {
  if (compactPip) {
    return forNative
        ? EdgeInsets.zero
        : const EdgeInsets.fromLTRB(8.0, 0.0, 8.0, 8.0);
  }
  final padL = math.max(0.0, mediaPadding.left);
  final padR = math.max(0.0, mediaPadding.right);
  final padB = math.max(0.0, mediaPadding.bottom);
  if (lookupOpen) {
    return EdgeInsets.fromLTRB(
      forNative ? padL : math.max(20.0, padL + 12.0),
      0.0,
      math.max(396.0, padR + 384.0),
      math.max(46.0, padB + 36.0),
    );
  }
  if (panelOpen) {
    return EdgeInsets.fromLTRB(
      forNative ? padL : math.max(20.0, padL + 12.0),
      0.0,
      math.max(344.0, padR + 336.0),
      forNative ? padB : math.max(22.0, padB + 14.0),
    );
  }
  if (creditsOpen) {
    return EdgeInsets.fromLTRB(
      forNative ? padL : math.max(20.0, padL + 12.0),
      0.0,
      math.max(324.0, padR + 312.0),
      forNative ? padB : math.max(22.0, padB + 14.0),
    );
  }
  // The same on both sides, cutout or not: the lines belong to the picture and
  // stay on its center.
  final side = math.max(20.0, math.max(padL, padR) + 12.0);
  if (controlsVisible) {
    // Sides stay as they are without controls: a narrower line would wrap
    // differently, and the words would jump as well as rise.
    return EdgeInsets.fromLTRB(
      forNative ? 0.0 : side,
      0.0,
      forNative ? 0.0 : side,
      PhonePlayerMetrics.bottomPadFor(padB) +
          PhonePlayerMetrics.barHeight +
          2.0,
    );
  }
  return forNative
      ? EdgeInsets.zero
      : EdgeInsets.fromLTRB(
          side,
          0.0,
          side,
          math.max(18.0, padB + 10.0),
        );
}

/// Subtitle text overlay for the phone landscape player.
/// The type size never changes with what else is on screen: controls lift the
/// lines, a right panel or lookup card moves them left.
class PhonePlayerSubtitleLayer extends StatelessWidget {
  const PhonePlayerSubtitleLayer({
    super.key,
    required this.primaryText,
    this.secondaryText,
    this.panelOpen = false,
    this.creditsOpen = false,
    this.lookupOpen = false,
    this.controlsVisible = false,
    this.compactPip = false,
    this.interactiveWords = false,
    this.highlightedWord,
    this.onWordTap,
  });

  final String? primaryText;
  final String? secondaryText;
  final bool panelOpen;
  final bool creditsOpen;
  final bool lookupOpen;
  final bool controlsVisible;
  final bool compactPip;
  final bool interactiveWords;
  final String? highlightedWord;
  final ValueChanged<String>? onWordTap;

  static final RegExp _assTagRe = RegExp(r'\{[^}]*\}');
  static final RegExp _htmlTagRe = RegExp(r'<[^>]+>');

  static String cleanCueText(String raw) {
    return raw
        .replaceAll(_assTagRe, '')
        .replaceAll(_htmlTagRe, '')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .trim();
  }

  /// Resolves active primary & secondary text from [PlaybackSnapshot] and
  /// [SubtitleSnapshot] at [position].
  static ({String? primary, String? secondary}) resolveTexts({
    required PlaybackSnapshot playback,
    required SubtitleSnapshot? subtitleSnapshot,
    required bool customTextActive,
  }) {
    final selId = playback.selectedSubtitleId;
    if (selId == null || selId.isEmpty) {
      return (primary: null, secondary: null);
    }
    final allowed = playback.subtitleOverlayId != null ||
        customTextActive ||
        (playback.nativeSubtitlesSuppressed &&
            subtitleSnapshot?.selectedTrackId == selId);
    if (!allowed) {
      return (primary: null, secondary: null);
    }

    final pos = playback.position;
    final validSub =
        subtitleSnapshot != null && subtitleSnapshot.generation == playback.generation
            ? subtitleSnapshot
            : null;

    SubtitleCue? secCue;
    if ((playback.secondarySubtitleId?.isNotEmpty ?? false) &&
        validSub != null &&
        validSub.secondaryTrackId == playback.secondarySubtitleId &&
        validSub.secondaryCues != null &&
        validSub.secondaryCues!.isNotEmpty) {
      secCue = EvLiveSubtitleLayer.activeCueAt(validSub.secondaryCues!, pos);
    }

    final hasDocCues = validSub != null &&
        validSub.cues != null &&
        validSub.cues!.isNotEmpty &&
        validSub.selectedTrackId == selId;

    if (hasDocCues) {
      final pri = EvLiveSubtitleLayer.activeCueAt(validSub.cues!, pos);
      final priRaw = pri == null ? '' : cleanCueText(pri.text);
      final priTrans =
          pri?.translation == null ? '' : cleanCueText(pri!.translation!);
      final secRaw = secCue == null ? '' : cleanCueText(secCue.text);
      final live = playback.liveNativeSubtitle;
      final effectiveSec = secRaw.isNotEmpty
          ? secRaw
          : ((playback.secondarySubtitleId?.isNotEmpty ?? false) &&
                  live != null &&
                  !live.isBitmap
              ? cleanCueText(live.secondaryText ?? '')
              : '');
      final priText = pri == null
          ? null
          : (priTrans.isNotEmpty
              ? priTrans
              : (priRaw.isNotEmpty ? priRaw : null));
      final secText = effectiveSec.isNotEmpty
          ? effectiveSec
          : (priTrans.isNotEmpty && priRaw.isNotEmpty && priRaw != priTrans
              ? priRaw
              : null);
      return (primary: priText, secondary: distinctSubtitleText(priText, secText));
    }

    final live = playback.liveNativeSubtitle;
    if (live != null && !live.isBitmap) {
      final pRaw = cleanCueText(live.primaryText ?? '');
      final sRaw = playback.secondarySubtitleId == null
          ? ''
          : cleanCueText(live.secondaryText ?? '');
      if (pRaw.isNotEmpty || sRaw.isNotEmpty) {
        final priText = pRaw.isNotEmpty ? pRaw : sRaw;
        final secText = secCue?.text.trim().isNotEmpty == true
            ? cleanCueText(secCue!.text)
            : (pRaw.isNotEmpty && sRaw.isNotEmpty && sRaw != pRaw
                ? sRaw
                : null);
        return (primary: priText, secondary: distinctSubtitleText(priText, secText));
      }
    }
    return (primary: null, secondary: null);
  }

  @override
  Widget build(BuildContext context) {
    final hasPrimary = primaryText != null && primaryText!.isNotEmpty;
    final hasSecondary = distinctSubtitleText(primaryText, secondaryText) != null;
    if (!hasPrimary && !hasSecondary) return const SizedBox.shrink();

    final theme = EvTheme.of(context);
    const shadows = kPhonePlayerSubtitleShadow;

    final primarySize = compactPip ? 11.0 : 22.0;
    final secondarySize = compactPip ? 9.5 : 18.0;
    final canTapWords = !compactPip && interactiveWords && onWordTap != null;
    final renderTokenized = !compactPip &&
        hasPrimary &&
        (interactiveWords || (highlightedWord?.isNotEmpty ?? false));
    final normalizedHighlight = highlightedWord == null
        ? null
        : normalizeLearningWord(highlightedWord!);

    final primaryBaseStyle = theme
        .bodyStyle(
          primarySize,
          fontWeight: FontWeight.w500,
          color: const Color(0xFFFFFFFF),
          height: 1.35,
        )
        .copyWith(shadows: shadows);

    Widget buildPrimary() {
      if (!renderTokenized) {
        return Text(
          primaryText!,
          key: const Key('phone_player_subtitle_primary'),
          textAlign: TextAlign.center,
          maxLines: compactPip ? 2 : 3,
          overflow: TextOverflow.ellipsis,
          style: primaryBaseStyle,
        );
      }
      final lines = [
        for (final raw in primaryText!.split('\n'))
          if (raw.trim().isNotEmpty) raw.trim(),
      ];
      final effectiveLines = lines.isEmpty ? [primaryText!.trim()] : lines;
      var wordIndex = 0;

      return Column(
        key: const Key('phone_player_subtitle_primary'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var lineIdx = 0; lineIdx < effectiveLines.length; lineIdx++)
            Wrap(
              alignment: WrapAlignment.center,
              runAlignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final token in tokenizeLearningText(effectiveLines[lineIdx]))
                  if (!token.isWord)
                    Text(token.text, style: primaryBaseStyle)
                  else
                    Builder(
                      builder: (_) {
                        final idx = wordIndex++;
                        final lookupWord = token.lookupWord ?? token.text;
                        final isHit = normalizedHighlight != null &&
                            normalizedHighlight.isNotEmpty &&
                            normalizeLearningWord(lookupWord) ==
                                normalizedHighlight;
                        final wordChild = isHit
                            ? Container(
                                key: Key('phone_subtitle_word_hit_$idx'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color.fromRGBO(
                                    255,
                                    255,
                                    255,
                                    0.92,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  token.text,
                                  style: theme.bodyStyle(
                                    primarySize,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF111111),
                                    height: 1.35,
                                  ),
                                ),
                              )
                            : Text(token.text, style: primaryBaseStyle);
                        if (!canTapWords) return wordChild;
                        return GestureDetector(
                          key: Key('phone_subtitle_word_$idx'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onWordTap!(lookupWord),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: wordChild,
                          ),
                        );
                      },
                    ),
              ],
            ),
        ],
      );
    }

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasPrimary) buildPrimary(),
        if (hasSecondary) ...[
          const SizedBox(height: 2),
          IgnorePointer(
            child: Text(
              secondaryText!,
              key: const Key('phone_player_subtitle_secondary'),
              textAlign: TextAlign.center,
              maxLines: compactPip ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: theme
                  .bodyStyle(
                    secondarySize,
                    fontWeight: FontWeight.w400,
                    color: const Color.fromRGBO(255, 255, 255, 0.82),
                    height: 1.35,
                  )
                  .copyWith(shadows: shadows),
            ),
          ),
        ],
      ],
    );

    final media = MediaQuery.of(context);
    final insets = resolvePhonePlayerSubtitleSafeInsets(
      mediaPadding: media.padding,
      controlsVisible: controlsVisible,
      panelOpen: panelOpen,
      creditsOpen: creditsOpen,
      lookupOpen: lookupOpen,
      compactPip: compactPip,
      forNative: false,
    );

    return AnimatedPositioned(
      key: const Key('phone_player_subtitles'),
      duration: PhoneMotion.resolve(context, const Duration(milliseconds: 240)),
      curve: EvCurves.osd,
      left: insets.left,
      right: insets.right,
      bottom: insets.bottom,
      child: canTapWords ? content : IgnorePointer(child: content),
    );
  }
}
