import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kPaperBrand = Color(0xFFD97757);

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

/// Unified pause & film info overlay mirroring `.pausecard` and `.player.paused`.
///
/// Shown automatically after pausing (eyebrow `已暂停`, tap resumes playback) or
/// manually recalled during playback via the player info trigger (eyebrow `影片信息`,
/// tap dismisses without altering playback state). Also surfaces rating/specs and
/// quick favorite / mark-played actions directly on the card.
class EvPauseOverlay extends StatelessWidget {
  const EvPauseOverlay({
    super.key,
    required this.visible,
    required this.snapshot,
    this.art,
    this.detail,
    this.isManualInfo = false,
    this.includeScrim = true,
    this.isFavorite = false,
    this.isPlayed = false,
    this.favoriteBusy = false,
    this.playedBusy = false,
    this.onResume,
    this.onDismiss,
    this.onToggleFavorite,
    this.onTogglePlayed,
    this.clock = DateTime.now,
  });

  final bool visible;
  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final MediaDetail? detail;
  final bool isManualInfo;
  final bool includeScrim;
  final bool isFavorite, isPlayed, favoriteBusy, playedBusy;
  final VoidCallback? onResume;
  final VoidCallback? onDismiss;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onTogglePlayed;
  final DateTime Function() clock;

  MediaCard? get _card => detail?.card ?? snapshot.item;

  String? _resolveTitle(ArtworkRef? logo) {
    final epTitle = evFormatPauseEpisodeTitle(snapshot.item ?? detail?.card, snapshot.target);
    if (epTitle != null) return epTitle;
    final raw = _card?.title.trim() ?? '';
    return logo == null && raw.isNotEmpty ? raw : null;
  }

  String? _formatRemainingMeta() {
    final dur = snapshot.duration ?? _card?.duration;
    if (dur == null || dur <= Duration.zero) return null;
    final rem = dur > snapshot.position ? dur - snapshot.position : Duration.zero;
    return evFormatPauseRemainingLine(rem, clock());
  }

  Widget _metaTag(EvTheme theme, EvScale scale, EvPanelPalette pal, String text) {
    final paper = pal.isPaper;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: scale.rem(0.4), vertical: scale.rem(0.08)),
      decoration: BoxDecoration(
        color: paper ? pal.fill2 : const Color.fromRGBO(255, 255, 255, 0.08),
        borderRadius: BorderRadius.circular(scale.rem(0.28)),
        border: Border.all(
          color: paper ? pal.solidBorder : const Color.fromRGBO(255, 255, 255, 0.22),
          width: 1,
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: theme.bodyStyle(
          scale.rem(0.72),
          fontWeight: FontWeight.w600,
          color: paper ? pal.ink2 : const Color.fromRGBO(255, 255, 255, 0.88),
        ),
      ),
    );
  }

  Widget _dot(EvPanelPalette pal) => Container(
    width: 3,
    height: 3,
    decoration: BoxDecoration(
      color: pal.isPaper ? const Color.fromRGBO(20, 20, 19, 0.30) : const Color.fromRGBO(255, 255, 255, 0.36),
      shape: BoxShape.circle,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final pal = EvPanelPalette.of(theme);
    final paper = pal.isPaper;
    final cardData = _card;
    final logo = art?.logo ?? detail?.card.art.logo ?? snapshot.item?.art.logo;
    final title = _resolveTitle(logo);
    final overview = (detail?.card.overview ?? snapshot.item?.overview)?.trim();
    final meta = _formatRemainingMeta();
    final eyebrowSize = scale.font(0.875);
    final score = cardData?.score;
    final year = cardData?.year;
    final dur = cardData?.duration ?? snapshot.duration;
    final durMins = dur != null && dur > Duration.zero
        ? math.max(1, (dur.inSeconds / 60).round())
        : null;
    final rating = cardData?.rating?.trim();
    final quality = snapshot.quality ?? cardData?.quality;
    final qRes = quality?.resolution?.trim();
    final qRange = evNormalizeVideoRange(quality?.videoRange);
    final qAudio = quality?.audioLabel?.trim();
    final dvJoined = [
      if (qRes != null && qRes.isNotEmpty) qRes,
      if (qRange != null && qRange.isNotEmpty) qRange,
    ].join(' · ');
    final hasSpecMeta =
        (score != null && score > 0) ||
        year != null ||
        durMins != null ||
        (rating != null && rating.isNotEmpty) ||
        dvJoined.isNotEmpty ||
        (qAudio != null && qAudio.isNotEmpty);

    final infoHeaderAndBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (logo != null)
          Padding(
            padding: EdgeInsets.only(bottom: scale.rem(1.25)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: scale.rem(4.75), maxWidth: scale.rem(19)),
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
                  color: paper ? pal.accent : const Color.fromRGBO(255, 255, 255, 0.62),
                )
                .copyWith(letterSpacing: eyebrowSize * 0.12),
          ),
        ),
        if (title != null)
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: paper
                ? theme.displayStyle(
                    scale.rem(1.75),
                    color: pal.ink,
                    height: 1.2,
                  )
                : theme.bodyStyle(
                    scale.rem(2.0),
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
                      color: paper ? pal.fill2 : const Color.fromRGBO(255, 255, 255, 0.14),
                      borderRadius: BorderRadius.circular(scale.rem(0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: scale.rem(0.22),
                      children: [
                        EvIcon(
                          EvIcons.star,
                          size: scale.rem(0.75),
                          color: paper ? _kPaperBrand : const Color(0xFFF5C451),
                          forcePaper: false,
                        ),
                        Text(
                          score.toStringAsFixed(1),
                          style: theme
                              .bodyStyle(
                                scale.rem(0.75),
                                fontWeight: FontWeight.w700,
                                color: paper ? pal.ink : const Color(0xFFFFFFFF),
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
                          scale.rem(0.8125),
                          color: paper ? pal.ink2 : const Color.fromRGBO(255, 255, 255, 0.78),
                        )
                        .copyWith(fontFeatures: _kTabular),
                  ),
                if (year != null && durMins != null) _dot(pal),
                if (durMins != null)
                  Text(
                    '$durMins 分钟',
                    style: theme
                        .bodyStyle(
                          scale.rem(0.8125),
                          color: paper ? pal.ink2 : const Color.fromRGBO(255, 255, 255, 0.78),
                        )
                        .copyWith(fontFeatures: _kTabular),
                  ),
                if (rating != null && rating.isNotEmpty) ...[
                  if (year != null || durMins != null) _dot(pal),
                  Text(
                    rating,
                    style: theme.bodyStyle(
                      scale.rem(0.8125),
                      color: paper ? pal.ink2 : const Color.fromRGBO(255, 255, 255, 0.78),
                    ),
                  ),
                ],
                if (dvJoined.isNotEmpty) _metaTag(theme, scale, pal, dvJoined),
                if (qAudio != null && qAudio.isNotEmpty) _metaTag(theme, scale, pal, qAudio),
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
                scale.rem(1.0),
                color: paper ? pal.ink2 : const Color.fromRGBO(255, 255, 255, 0.78),
                height: 1.6,
              ),
            ),
          ),
      ],
    );

    final hasActions = onToggleFavorite != null || onTogglePlayed != null;
    final cardContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        infoHeaderAndBody,
        if (meta != null || hasActions)
          Padding(
            padding: EdgeInsets.only(top: scale.rem(0.875)),
            child: Wrap(
              spacing: scale.rem(0.625),
              runSpacing: scale.rem(0.5),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (meta != null)
                  Text(
                    meta,
                    style: theme
                        .bodyStyle(
                          scale.rem(0.9375),
                          color: paper ? pal.ink3 : const Color.fromRGBO(255, 255, 255, 0.62),
                        )
                        .copyWith(fontFeatures: _kTabular),
                  ),
                if (onToggleFavorite != null)
                  _PauseActionButton(
                    key: const Key('ev_pause_favorite_btn'),
                    icon: EvIcons.heart,
                    label: isFavorite ? '已收藏' : '收藏',
                    active: isFavorite,
                    busy: favoriteBusy,
                    pal: pal,
                    onTap: onToggleFavorite,
                  ),
                if (onTogglePlayed != null)
                  _PauseActionButton(
                    key: const Key('ev_pause_played_btn'),
                    icon: EvIcons.check,
                    label: isPlayed ? '已看' : '标为已看',
                    active: isPlayed,
                    busy: playedBusy,
                    pal: pal,
                    onTap: onTogglePlayed,
                  ),
              ],
            ),
          ),
      ],
    );
    final card = GestureDetector(
      // Clicking the pause card itself must not accidentally resume playback.
      // Playback resumes via the play button, Space, or clicking outside the card.
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: paper
          ? Container(
              padding: EdgeInsets.fromLTRB(
                scale.rem(2.0),
                scale.rem(1.75),
                scale.rem(2.0),
                scale.rem(1.6),
              ),
              decoration: BoxDecoration(
                color: pal.paperCardBg,
                borderRadius: BorderRadius.circular(scale.rem(0.625)),
                border: Border.all(color: pal.solidBorder, width: 1),
                boxShadow: [
                  BoxShadow(
                    offset: Offset(0, scale.rem(1.0)),
                    blurRadius: scale.rem(3.0),
                    color: const Color.fromRGBO(0, 0, 0, 0.35),
                  ),
                ],
              ),
              child: cardContent,
            )
          : cardContent,
    );

    return IgnorePointer(
      ignoring: !visible,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (includeScrim) EvPauseOverlayScrim(visible: visible),
          Positioned(
            left: scale.gutter,
            bottom: paper ? scale.rem(17.0) : scale.rem(12.0),
            width: math.min(scale.rem(38), scale.size.width * 0.48),
            child: AnimatedOpacity(
              opacity: visible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 450),
              curve: const Cubic(0.2, 0.8, 0.2, 1.0),
              child: AnimatedContainer(
                key: const Key('ev_player_pause_card'),
                duration: const Duration(milliseconds: 450),
                curve: const Cubic(0.2, 0.8, 0.2, 1.0),
                transform: Matrix4.translationValues(0.0, visible ? 0.0 : scale.rem(2.0), 0.0),
                child: card,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PauseActionButton extends StatefulWidget {
  const _PauseActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.busy,
    required this.pal,
    this.onTap,
  });

  final EvIconData icon;
  final String label;
  final bool active, busy;
  final EvPanelPalette pal;
  final VoidCallback? onTap;

  @override
  State<_PauseActionButton> createState() => _PauseActionButtonState();
}

class _PauseActionButtonState extends State<_PauseActionButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _popCtrl;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _popCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void didUpdateWidget(_PauseActionButton old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _popCtrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _popCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final pal = widget.pal;
    final paper = pal.isPaper;
    final enabled = widget.onTap != null && !widget.busy;
    final radius = BorderRadius.circular(999);

    return EvInteractive(
      enabled: enabled,
      toggled: widget.active,
      label: widget.label,
      onTap: widget.onTap,
      builder: (_, hov, foc) {
        final Color bg;
        final Color fg;
        Color? borderColor;
        if (widget.active) {
          bg = paper ? pal.accent : const Color(0xEBFFFFFF);
          fg = paper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D);
        } else if (paper) {
          bg = hov ? const Color(0xFFE8E6DC) : pal.fill2;
          fg = pal.ink;
          borderColor = pal.solidBorder;
        } else {
          bg = hov
              ? const Color.fromRGBO(255, 255, 255, 0.22)
              : const Color.fromRGBO(255, 255, 255, 0.11);
          fg = const Color(0xF2FFFFFF);
          borderColor = const Color.fromRGBO(255, 255, 255, 0.20);
        }
        return Listener(
          onPointerDown: enabled ? (_) => setState(() => _down = true) : null,
          onPointerUp: (_) => setState(() => _down = false),
          onPointerCancel: (_) => setState(() => _down = false),
          child: Opacity(
            opacity: widget.busy ? 0.6 : 1.0,
            child: AnimatedScale(
              scale: _down ? 0.92 : 1.0,
              duration: const Duration(milliseconds: 250),
              curve: EvCurves.spring,
              child: AnimatedContainer(
                duration: EvDurations.fast,
                height: s.rem(1.875),
                padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: radius,
                  border: foc
                      ? Border.all(color: t.focusColor, width: 1.5)
                      : (borderColor != null ? Border.all(color: borderColor, width: 1) : null),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: s.rem(0.35),
                  children: [
                    AnimatedBuilder(
                      animation: _popCtrl,
                      builder: (_, child) {
                        final v = _popCtrl.value;
                        final scale = v == 0 || v == 1
                            ? 1.0
                            : (v < 0.55
                                ? 0.6 + (1.28 - 0.6) * (v / 0.55)
                                : 1.28 - 0.28 * ((v - 0.55) / 0.45));
                        return Transform.scale(scale: scale, child: child);
                      },
                      child: EvIcon(
                        widget.icon,
                        size: s.rem(0.875),
                        color: fg,
                        active: widget.active,
                        forcePaper: false,
                      ),
                    ),
                    Text(
                      widget.label,
                      maxLines: 1,
                      softWrap: false,
                      style: t.bodyStyle(s.rem(0.75), fontWeight: FontWeight.w600, color: fg),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
