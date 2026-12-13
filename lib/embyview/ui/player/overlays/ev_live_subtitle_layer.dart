import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_credits_overlay.dart';

const _kWhite = Color(0xFFFFFFFF);

/// Renders live AI-generated subtitle cues directly over the video surface
/// only after the selected run has taken over from the native renderer.
class EvLiveSubtitleLayer extends StatelessWidget {
  const EvLiveSubtitleLayer({
    super.key, required this.snapshot, this.subtitleSnapshot,
    required this.controlsVisible, required this.panelOpen,
    this.bottomOffset,
    this.scrubHovering = false, this.paused = false, this.creditsActive = false,
  });

  final PlaybackSnapshot snapshot;
  final SubtitleSnapshot? subtitleSnapshot;
  final bool controlsVisible, panelOpen, scrubHovering, paused, creditsActive;
  final double? bottomOffset;

  /// Resolves the active cue matching [position], or `null` when none matches.
  static SubtitleCue? activeCueAt(List<SubtitleCue> cues, Duration position) {
    for (final cue in cues) {
      if (cue.start <= position && position < cue.end) return cue;
    }
    return null;
  }

  SubtitleCue? _resolveCue() {
    final id = snapshot.subtitleOverlayId, subtitles = subtitleSnapshot;
    if (id == null || snapshot.selectedSubtitleId != id || subtitles == null ||
        subtitles.generation != snapshot.generation || subtitles.selectedTrackId != id) {
      return null;
    }
    return activeCueAt(subtitles.cues ?? const [], snapshot.position);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final cue = _resolveCue();
    final raw = cue == null ? null : (cue.translation?.trim().isNotEmpty == true ? cue.translation! : cue.text).trim();
    final text = raw != null && raw.isNotEmpty ? raw : null;
    final visible = text != null && !scrubHovering && !paused;
    final shadows = [
      Shadow(blurRadius: scale.rem(0.5), color: const Color.fromRGBO(0, 0, 0, 0.9)),
      const Shadow(offset: Offset(0, 2), blurRadius: 2, color: Color.fromRGBO(0, 0, 0, 0.8)),
    ];
    final style = theme
        .bodyStyle(scale.font(2.0), fontWeight: FontWeight.w600, color: _kWhite, height: 1.35)
        .copyWith(shadows: shadows);

    final double rightInset;
    final double resolvedBottom;
    if (creditsActive) {
      rightInset = EvCreditsOverlay.subtitleRightOffset(scale);
      resolvedBottom = scale.rem(4.5);
    } else if (panelOpen) {
      rightInset = scale.rem(scale.isBig ? 23.0 : 29.0);
      resolvedBottom = scale.isBig
          ? scale.rem(4.5)
          : (bottomOffset ?? (controlsVisible ? scale.rem(10.5) : scale.rem(4.5)));
    } else {
      rightInset = 0;
      resolvedBottom = bottomOffset ?? (controlsVisible ? scale.rem(10.5) : scale.rem(4.5));
    }

    return AnimatedPositioned(
      key: const Key('ev_player_live_subtitle'),
      duration: const Duration(milliseconds: 350), curve: const Cubic(0.2, 0.8, 0.2, 1.0),
      left: 0, right: rightInset, bottom: resolvedBottom,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0, duration: const Duration(milliseconds: 200), curve: EvCurves.soft,
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: scale.rem(1.5)),
              child: text == null
                  ? const SizedBox.shrink(key: ValueKey('ev_live_sub_empty'))
                  : Padding(
                      key: ValueKey('ev_live_sub_${cue!.id}_$text'),
                      padding: EdgeInsets.symmetric(horizontal: scale.rem(1.0)),
                      child: Text(text, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: style),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
