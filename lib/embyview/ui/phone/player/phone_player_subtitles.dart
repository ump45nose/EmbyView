import 'package:flutter/widgets.dart';

import '../../../contracts/playback.dart';
import '../../../contracts/subtitles.dart';
import '../../player/overlays/ev_live_subtitle_layer.dart';
import '../../theme/ev_theme.dart';

/// Subtitle text overlay for the phone landscape player.
/// Primary line >= 20px, secondary line >= 18px; shifts left when a right panel
/// is open (matching `U3-tracks`).
class PhonePlayerSubtitleLayer extends StatelessWidget {
  const PhonePlayerSubtitleLayer({
    super.key,
    required this.primaryText,
    this.secondaryText,
    this.panelOpen = false,
    this.controlsVisible = false,
    this.compactPip = false,
  });

  final String? primaryText;
  final String? secondaryText;
  final bool panelOpen;
  final bool controlsVisible;
  final bool compactPip;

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
      return (primary: priText, secondary: secText);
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
        return (primary: priText, secondary: secText);
      }
    }
    return (primary: null, secondary: null);
  }

  @override
  Widget build(BuildContext context) {
    final hasPrimary = primaryText != null && primaryText!.isNotEmpty;
    final hasSecondary = secondaryText != null && secondaryText!.isNotEmpty;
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

    final primarySize = compactPip ? 11.0 : (panelOpen ? 20.0 : 22.0);
    final secondarySize = compactPip ? 9.5 : 18.0;

    return AnimatedPositioned(
      key: const Key('phone_player_subtitles'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: compactPip ? 8 : 20,
      right: compactPip ? 8 : (panelOpen ? 380 : 20),
      bottom: compactPip ? 8 : (controlsVisible ? 98 : 34),
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasPrimary)
              Text(
                primaryText!,
                key: const Key('phone_player_subtitle_primary'),
                textAlign: TextAlign.center,
                maxLines: compactPip ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                style: theme
                    .bodyStyle(
                      primarySize,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFFFFFFFF),
                      height: 1.35,
                    )
                    .copyWith(shadows: shadows),
              ),
            if (hasSecondary) ...[
              const SizedBox(height: 2),
              Text(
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
            ],
          ],
        ),
      ),
    );
  }
}
