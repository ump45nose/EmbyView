import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../embyview.dart'
    show distinctSubtitleText, normalizeLearningWord, tokenizeLearningText;
import '../../../contracts/playback.dart';
import '../../../contracts/subtitles.dart';
import '../../player/overlays/ev_live_subtitle_layer.dart';
import '../../theme/ev_theme.dart';

/// Single source of truth for phone player subtitle safe insets (logical dp),
/// shared by both Flutter [PhonePlayerSubtitleLayer] and native
/// `PlaybackSession.setSubtitleSafeInsets(...)` (Media3 / mpv on Android).
///
/// When [forNative] is true, PiP and unobstructed states return zero: the
/// native view shrinks ASS subtitles to fit any non-zero inset, so passing the
/// display cutout here would pull positioned signs off the picture for the
/// whole film.
EdgeInsets resolvePhonePlayerSubtitleSafeInsets({
  required EdgeInsets mediaPadding,
  double viewportWidth = 844.0,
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
  final wideLandscape = viewportWidth >= 560.0;
  final controlsBottom = math.max(10.0, padB + 4.0) + 98.0;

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
  if (controlsVisible) {
    return EdgeInsets.fromLTRB(
      wideLandscape
          ? math.max(80.0, padL + 64.0)
          : (forNative ? padL : math.max(20.0, padL + 12.0)),
      0.0,
      wideLandscape
          ? math.max(80.0, padR + 64.0)
          : (forNative ? padR : math.max(20.0, padR + 12.0)),
      controlsBottom,
    );
  }
  return forNative
      ? EdgeInsets.zero
      : EdgeInsets.fromLTRB(
          math.max(20.0, padL + 12.0),
          0.0,
          math.max(20.0, padR + 12.0),
          math.max(18.0, padB + 10.0),
        );
}

/// Subtitle text overlay for the phone landscape player.
/// Primary line >= 20px, secondary line >= 17px; shifts left when a right panel
/// or lookup card is open (matching `U3-tracks` and `U7-lookup`).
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
    const shadows = [
      Shadow(
        offset: Offset(0, 1),
        blurRadius: 3,
        color: Color.fromRGBO(0, 0, 0, 0.80),
      ),
      Shadow(
        blurRadius: 12,
        color: Color.fromRGBO(0, 0, 0, 0.50),
      ),
    ];

    final primarySize = compactPip
        ? 11.0
        : (lookupOpen ? 22.0 : (panelOpen || creditsOpen ? 20.0 : 22.0));
    final secondarySize = compactPip ? 9.5 : (lookupOpen ? 17.0 : 18.0);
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
      viewportWidth: media.size.width,
      controlsVisible: controlsVisible,
      panelOpen: panelOpen,
      creditsOpen: creditsOpen,
      lookupOpen: lookupOpen,
      compactPip: compactPip,
      forNative: false,
    );
    final leftInset = insets.left;
    final rightInset = insets.right;
    final bottomInset = insets.bottom;
    final controlsBottom = bottomInset;

    Widget subtitleChild = canTapWords ? content : IgnorePointer(child: content);
    if (controlsVisible && !compactPip && !lookupOpen) {
      // Keep subtitles above the bottom progress bar and below the centered
      // 76px play/pause button (center - 38px) on every landscape height.
      final centerButtonBottom = media.size.height / 2 - 38.0;
      final maxSubtitleHeight = math.max(
        36.0,
        centerButtonBottom - controlsBottom - 8.0,
      );
      final inner = subtitleChild;
      subtitleChild = LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : math.max(0.0, media.size.width - leftInset - rightInset);
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSubtitleHeight),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomCenter,
              child: SizedBox(width: width, child: inner),
            ),
          );
        },
      );
    }

    return AnimatedPositioned(
      key: const Key('phone_player_subtitles'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: leftInset,
      right: rightInset,
      bottom: bottomInset,
      child: subtitleChild,
    );
  }
}
