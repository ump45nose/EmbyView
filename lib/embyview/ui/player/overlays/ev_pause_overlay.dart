import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';

const _kTabular = [FontFeature.tabularFigures()];

/// Darkened scrim rendered behind player OSD controls whenever the pause / info
/// overlay is visible so the video dims while controls remain legible.
class EvPauseOverlayScrim extends StatelessWidget {
  const EvPauseOverlayScrim({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 800),
        curve: EvCurves.soft,
        child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.58)),
      ),
    );
  }
}

/// Information-only pause & film info overlay (`.pausecard`, A4-2).
///
/// Displays logo / title, episode heading, rating/year/duration metadata,
/// unified [EvSpecBadgeRow] (4K, Dolby Vision, HDR10+, HDR, Dolby Atmos),
/// and synopsis — with no action buttons.
class EvPauseOverlay extends StatelessWidget {
  const EvPauseOverlay({
    super.key,
    required this.visible,
    required this.snapshot,
    this.art,
    this.detail,
    this.isManualInfo = false,
    this.includeScrim = true,
    this.onResume,
    this.onDismiss,
    this.clock = DateTime.now,
  });

  final bool visible;
  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final MediaDetail? detail;
  final bool isManualInfo;
  final bool includeScrim;
  final VoidCallback? onResume;
  final VoidCallback? onDismiss;
  final DateTime Function() clock;

  static double cardLeft(EvScale s) => s.rem((s.isBig ? 5.75 : 3.0) + 0.125);
  static double cardWidth(EvScale s) => math.min(s.rem(38), s.size.width * 0.56);

  MediaCard? get _card => detail?.card ?? snapshot.item;

  String? _resolveTitle(ArtworkRef? logo) {
    final epTitle = evFormatPauseEpisodeTitle(
      snapshot.item ?? detail?.card,
      snapshot.target,
    );
    if (epTitle != null) return epTitle;
    final raw = _card?.title.trim() ?? '';
    return logo == null && raw.isNotEmpty ? raw : null;
  }

  Widget _dot() => Container(
    width: 3,
    height: 3,
    decoration: const BoxDecoration(
      color: Color.fromRGBO(255, 255, 255, 0.36),
      shape: BoxShape.circle,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final cardData = _card;
    final logo = art?.logo ?? detail?.card.art.logo ?? snapshot.item?.art.logo;
    final title = _resolveTitle(logo);
    final overview = (detail?.card.overview ?? snapshot.item?.overview)?.trim();
    final eyebrowSize = scale.font(0.875);
    final score = cardData?.score;
    final year = cardData?.year;
    final runtime = runtimeLabel(cardData?.duration ?? snapshot.duration);
    final rating = cardData?.rating?.trim();
    final specBadges = playbackSpecBadges(
      snapshot: snapshot,
      detail: detail,
    );

    final hasSpecMeta =
        (score != null && score > 0) ||
        year != null ||
        runtime != null ||
        (rating != null && rating.isNotEmpty) ||
        specBadges.isNotEmpty;

    final cardContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (logo != null)
          Padding(
            padding: EdgeInsets.only(bottom: scale.rem(1.25)),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: scale.rem(4.75),
                maxWidth: scale.rem(19),
              ),
              child: Image(
                image: logo.image,
                fit: BoxFit.contain,
                alignment: Alignment.bottomLeft,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(bottom: scale.rem(0.75)),
          child: Text(
            isManualInfo ? '影片信息' : '已暂停',
            key: const Key('ev_pause_eyebrow'),
            style: theme
                .bodyStyle(
                  eyebrowSize,
                  fontWeight: FontWeight.w600,
                  color: const Color.fromRGBO(255, 255, 255, 0.62),
                )
                .copyWith(letterSpacing: eyebrowSize * 0.12),
          ),
        ),
        if (title != null)
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(
              scale.font(2.0),
              fontWeight: FontWeight.w700,
              color: const Color(0xFFFFFFFF),
              height: 1.2,
            ),
          ),
        if (hasSpecMeta)
          Padding(
            padding: EdgeInsets.only(top: scale.rem(0.625)),
            child: Wrap(
              key: const Key('ev_pause_spec_meta'),
              spacing: scale.rem(0.5),
              runSpacing: scale.rem(0.35),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (score != null && score > 0)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: scale.rem(0.45),
                      vertical: scale.rem(0.1),
                    ),
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(255, 255, 255, 0.14),
                      borderRadius: BorderRadius.circular(scale.rem(0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: scale.rem(0.22),
                      children: [
                        EvIcon(
                          EvIcons.star,
                          size: scale.rem(0.8125),
                          color: const Color(0xFFF5C451),
                          forcePaper: false,
                        ),
                        Text(
                          score.toStringAsFixed(1),
                          style: theme
                              .bodyStyle(
                                scale.font(0.8125),
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFFFFFF),
                              )
                              .copyWith(fontFeatures: _kTabular),
                        ),
                      ],
                    ),
                  ),
                if (year != null)
                  Text(
                    '$year',
                    style: theme
                        .bodyStyle(
                          scale.font(0.8125),
                          color: const Color.fromRGBO(255, 255, 255, 0.78),
                        )
                        .copyWith(fontFeatures: _kTabular),
                  ),
                if (year != null && runtime != null) _dot(),
                if (runtime != null)
                  Text(
                    runtime,
                    style: theme
                        .bodyStyle(
                          scale.font(0.8125),
                          color: const Color.fromRGBO(255, 255, 255, 0.78),
                        )
                        .copyWith(fontFeatures: _kTabular),
                  ),
                if (rating != null && rating.isNotEmpty) ...[
                  if (year != null || runtime != null) _dot(),
                  Text(
                    rating,
                    style: theme.bodyStyle(
                      scale.font(0.8125),
                      color: const Color.fromRGBO(255, 255, 255, 0.78),
                    ),
                  ),
                ],
                if (specBadges.isNotEmpty)
                  EvSpecBadgeRow(badges: specBadges, onDark: true),
              ],
            ),
          ),
        if (overview != null && overview.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: scale.rem(0.75)),
            child: Text(
              overview,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(
                scale.font(1.0),
                color: const Color.fromRGBO(255, 255, 255, 0.78),
                height: 1.6,
              ),
            ),
          ),
      ],
    );

    final card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: cardContent,
    );

    return IgnorePointer(
      ignoring: !visible,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (includeScrim) EvPauseOverlayScrim(visible: visible),
          Positioned(
            left: cardLeft(scale),
            bottom: scale.rem(11.5),
            width: cardWidth(scale),
            child: AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 450),
              curve: const Cubic(0.2, 0.8, 0.2, 1.0),
              child: AnimatedContainer(
                key: const Key('ev_player_pause_card'),
                duration: const Duration(milliseconds: 450),
                curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                transform: Matrix4.translationValues(
                  0.0,
                  visible ? 0.0 : scale.rem(2.0),
                  0.0,
                ),
                child: card,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
