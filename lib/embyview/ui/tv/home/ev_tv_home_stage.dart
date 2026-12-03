import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-bleed TV home stage: Backdrop + Cinema/Paper scrims + ClearLogo / title
/// + score/year/genres/duration + conditional spec chips + 2-line overview + hints.
class EvTvHomeStage extends StatelessWidget {
  const EvTvHomeStage({super.key, required this.card, this.compact = false, this.dimmed = false, this.showResumeHint = true});

  final MediaCard? card;
  final bool compact, dimmed, showResumeHint;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), card = this.card, bg = theme.bg;
    final leftStops = theme.isPaper ? const [0.0, 0.30, 0.64] : const [0.0, 0.28, 0.62];
    final leftAlphas = theme.isPaper ? const [0.96, 0.82, 0.0] : const [0.92, 0.70, 0.0];

    return RepaintBoundary(child: Stack(fit: StackFit.expand, children: [
      ColoredBox(color: bg),
      AnimatedSwitcher(
        duration: EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
        child: card == null
            ? ColoredBox(key: const ValueKey('ev_tv_stage_bg_empty'), color: bg)
            : SizedBox.expand(key: ValueKey('ev_tv_stage_bg_${card.id}'), child: EvTvArtwork(
                plan: evTvBackdropPlan(card), designWidth: EvTvScale.designWidth, overrideFit: BoxFit.cover,
                showFallbackTitle: false, deferDuringFastScroll: true,
              )),
      ),
      IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.centerLeft, end: Alignment.centerRight, stops: leftStops,
        colors: [for (final a in leftAlphas) bg.withValues(alpha: a)],
      )))),
      IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: const [0.0, 0.30, 0.62],
        colors: [bg, bg.withValues(alpha: 0.90), bg.withValues(alpha: 0.0)],
      )))),
      if (card != null)
        AnimatedPositioned(
          key: const Key('ev_tv_stage_info_pos'), duration: EvDurations.medium, curve: EvCurves.out,
          left: scale.safeHorizontal, top: scale.dp(compact ? 75 : 225), width: scale.dp(1050),
          child: AnimatedSwitcher(
            duration: EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
            layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(anim), child: child),
            ),
            child: _buildInfo(theme, scale, card),
          ),
        ),
    ]));
  }

  Widget _buildInfo(EvTheme theme, EvTvScale scale, MediaCard card) {
    final displayTitle = card.seriesName?.trim().isNotEmpty == true ? card.seriesName!.trim() : card.title;
    final genres = evTvDisplayGenres(card.genres), dur = card.duration != null ? evTvFormatDuration(card.duration!) : '';
    final chips = evTvSpecChips(card), overview = card.overview?.trim() ?? '';
    final scoreColor = evTvScoreColor(theme), metaStyle = theme.bodyStyle(scale.bodyFont(22), color: theme.ink2, height: 1.2);

    return Column(
      key: ValueKey('ev_tv_stage_info_${card.id}_$compact'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EvTvLogoOrTitle(
          logo: card.art.logo, title: displayTitle, titleKey: const Key('ev_tv_stage_title_fallback'),
          maxWidthDu: compact ? 480 : 560, maxHeightDu: compact ? 110 : 145,
          titleStyle: theme.displayStyle(scale.displayFont(compact ? 38 : 48), color: theme.ink, height: 1.12),
        ),
        SizedBox(height: scale.dp(compact ? 14 : 22)),
        Wrap(key: const Key('ev_tv_stage_meta'), crossAxisAlignment: WrapCrossAlignment.center, spacing: scale.dp(18), runSpacing: scale.dp(8), children: [
          if (card.score != null && card.score! > 0)
            Row(mainAxisSize: MainAxisSize.min, children: [
              EvIcon(EvIcons.star, size: scale.dp(21), color: scoreColor), SizedBox(width: scale.dp(5)),
              Text(card.score!.toStringAsFixed(1), style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w700, color: scoreColor, height: 1.0)),
            ]),
          if (card.year != null) Text('${card.year}', style: metaStyle),
          if (genres.isNotEmpty) Text(genres, style: metaStyle),
          if (dur.isNotEmpty) Text(dur, style: metaStyle),
          for (final c in chips) EvTvChip(key: Key('ev_tv_spec_chip_${c.label}'), label: c.label, highlighted: c.highlighted),
        ]),
        if (!dimmed && overview.isNotEmpty) ...[
          SizedBox(height: scale.dp(compact ? 12 : 18)),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: scale.dp(820)),
            child: Text(overview, key: const Key('ev_tv_stage_overview'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.bodyFont(23), color: theme.ink2, height: 1.52)),
          ),
        ],
        if (!compact && !dimmed) ...[
          SizedBox(height: scale.dp(18)),
          Row(key: const Key('ev_tv_stage_hint'), mainAxisSize: MainAxisSize.min, children: [
            const EvTvKeyCap(label: 'OK'), SizedBox(width: scale.dp(10)),
            Text('打开详情', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
            if (showResumeHint) ...[
              SizedBox(width: scale.dp(22)), const EvTvKeyCap(label: '▶❚❚'), SizedBox(width: scale.dp(10)),
              Text('直接续播', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
            ],
          ]),
        ],
      ],
    );
  }
}
