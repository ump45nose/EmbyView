import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Top-match spotlight banner mirroring `.topmatch` in `.spec/mockups/proto.css` / `proto.js`.
class EvSearchTopMatch extends StatelessWidget {
  const EvSearchTopMatch({
    super.key,
    required this.card,
    required this.query,
    required this.onPlay,
    required this.onOpenDetail,
    this.detailFocusNode,
    this.playing = false,
    this.playError,
  });

  final MediaCard card;
  final String query;
  final ValueChanged<Rect?> onPlay;
  final FocusNode? detailFocusNode;
  final bool playing;
  final String? playError;
  final VoidCallback onOpenDetail;

  /// Picture-only backdrop: stage layers may carry a title or logo overlay
  /// (used when a still has no artwork title), which would ghost behind the
  /// card's own title and buttons.
  ArtworkPlan? _backdropPlan() {
    final stage = card.art.stage;
    if (stage.layers.isNotEmpty) {
      return ArtworkPlan(
        layers: [for (final l in stage.layers) ArtworkLayer(source: l.source, fit: l.fit, blurred: l.blurred)],
        fallbackColor: stage.fallbackColor,
      );
    }
    if (card.art.backdrops.isEmpty) return null;
    return ArtworkPlan(
      layers: [ArtworkLayer(source: card.art.backdrops.first, fit: ArtworkFit.cover)],
      fallbackColor: card.art.poster.fallbackColor,
    );
  }

  List<TextSpan> _titleSpans(EvTheme t, EvScale s) {
    final base = t.displayStyle(s.font(2.25), color: t.ink, height: 1.15);
    final needle = query.trim();
    if (needle.isEmpty) return [TextSpan(text: card.title, style: base)];
    final lower = card.title.toLowerCase(), qLower = needle.toLowerCase();
    if (qLower.isEmpty || lower.length != card.title.length) return [TextSpan(text: card.title, style: base)];
    final hl = base.copyWith(color: t.isPaper ? const Color(0xFFB5532F) : t.brand);
    final spans = <TextSpan>[];
    for (var i = 0; i < card.title.length;) {
      final hit = lower.indexOf(qLower, i);
      if (hit < 0) { spans.add(TextSpan(text: card.title.substring(i), style: base)); break; }
      final start = hit.clamp(i, card.title.length), end = (hit + qLower.length).clamp(start, card.title.length);
      if (start > i) spans.add(TextSpan(text: card.title.substring(i, start), style: base));
      if (end > start) spans.add(TextSpan(text: card.title.substring(start, end), style: hl));
      if (end <= i) break;
      i = end;
    }
    return spans;
  }

  Widget _buildMeta(EvTheme t, EvScale s) {
    final ts = t.bodyStyle(s.font(1.0625), fontWeight: FontWeight.w500, color: t.ink2);
    final bits = <Widget>[];
    void add(Widget w) {
      if (bits.isNotEmpty) bits.add(SizedBox(width: 1, height: s.rem(0.875), child: ColoredBox(color: t.fill3)));
      bits.add(w);
    }
    if ((card.score ?? 0) > 0) add(EvScoreBadge(score: card.score!));
    if (card.year != null) add(Text('${card.year}', style: ts));
    if (card.genres.isNotEmpty) add(Text(card.genres.take(2).join(' / '), style: ts));
    if (card.kind == MediaKind.movie && (card.duration ?? Duration.zero) > Duration.zero) {
      final m = math.max(1, card.duration!.inMinutes);
      add(Text(m < 60 ? '$m 分' : '${m ~/ 60} 小时 ${m % 60} 分', style: ts));
    } else if (card.kind == MediaKind.series && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 季', style: ts));
    } else if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 部', style: ts));
    }
    if (card.rating?.trim().isNotEmpty ?? false) add(Text(card.rating!.trim(), style: ts));

    final q = card.quality;
    final specBadges = q != null ? mediaSpecBadges(q) : const <MediaSpecBadge>[];
    final aud = q?.audioLabel?.trim();
    final hasAtmos = specBadges.contains(MediaSpecBadge.dolbyAtmos);
    final showNeutralAud = !hasAtmos && aud != null && aud.isNotEmpty;
    return Wrap(
      key: const Key('ev_search_top_match_meta'),
      spacing: s.rem(0.875),
      runSpacing: s.rem(0.5),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...bits,
        if (specBadges.isNotEmpty || showNeutralAud)
          Wrap(
            spacing: s.rem(0.5),
            runSpacing: s.rem(0.375),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (specBadges.isNotEmpty)
                EvSpecBadgeRow(badges: specBadges, onDark: !t.isPaper, spacing: s.rem(0.5)),
              if (showNeutralAud)
                EvNeutralSpecBadge(label: aud, onDark: !t.isPaper),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final bgPlan = _backdropPlan(), hasPoster = card.art.poster.layers.isNotEmpty;
    final posterW = s.rem(9.0), posterH = posterW * 1.5;
    final radius = BorderRadius.circular(s.rem(1.25)), pRadius = BorderRadius.circular(s.rem(t.posterRadius));
    final overview = card.overview?.trim() ?? '';

    return ClipRRect(
      key: const Key('ev_search_top_match'), borderRadius: radius,
      child: ConstrainedBox(constraints: BoxConstraints(minHeight: s.rem(17.0)), child: DecoratedBox(
        decoration: BoxDecoration(color: t.fill, borderRadius: radius),
        child: Stack(children: [
          if (bgPlan != null) Positioned.fill(child: IgnorePointer(child: Opacity(opacity: 0.6,
            child: EvArtwork(plan: bgPlan, overrideFit: BoxFit.cover, showFallbackTitle: false)))),
          Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: t.isPaper ? [t.bg.withValues(alpha: 0.97), t.bg.withValues(alpha: 0.50)] : [t.bg.withValues(alpha: 0.95), t.bg.withValues(alpha: 0.20)],
          ))))),
          Padding(padding: EdgeInsets.all(s.rem(1.5)), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (hasPoster) ...[
              DecoratedBox(
                decoration: BoxDecoration(borderRadius: pRadius, boxShadow: [BoxShadow(offset: Offset(0, s.rem(1.0)), blurRadius: s.rem(2.0), color: const Color.fromRGBO(0, 0, 0, 0.40))]),
                child: EvArtwork(key: const Key('ev_search_top_match_poster'), plan: card.art.poster, width: posterW, height: posterH, decodeWidth: posterW, overrideFit: BoxFit.cover, borderRadius: pRadius),
              ),
              SizedBox(width: s.rem(2.0)),
            ],
            Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: _titleSpans(t, s)), key: const Key('ev_search_top_match_title'), maxLines: 2, overflow: TextOverflow.ellipsis),
              SizedBox(height: s.rem(0.5)),
              _buildMeta(t, s),
              if (overview.isNotEmpty)
                Padding(padding: EdgeInsets.only(top: s.rem(0.625)), child: ConstrainedBox(constraints: BoxConstraints(maxWidth: s.rem(38.0)),
                  child: Text(overview, key: const Key('ev_search_top_match_overview'), maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(s.font(1.0), color: t.ink2, height: 1.6)))),
              SizedBox(height: s.rem(1.25)),
              Wrap(spacing: s.rem(0.75), runSpacing: s.rem(0.5), crossAxisAlignment: WrapCrossAlignment.center, children: [
                Builder(builder: (c) => AnimatedOpacity(
                  opacity: playing ? 0.55 : 1.0,
                  duration: EvDurations.fast,
                  child: EvPlayButton(
                    key: const Key('ev_search_top_play'),
                    onImage: false,
                    progress: card.progress ?? 0.0,
                    semanticLabel: playing ? '正在加载' : '播放',
                    onPressed: playing ? null : () {
                      final box = c.findRenderObject() as RenderBox?;
                      onPlay(box != null && box.hasSize ? (box.localToGlobal(Offset.zero) & box.size) : null);
                    },
                  ),
                )),
                EvButton.ghost(
                  key: const Key('ev_search_top_detail'),
                  focusNode: detailFocusNode,
                  small: true,
                  glass: true,
                  label: '详情',
                  onPressed: onOpenDetail,
                ),
              ]),
              if (playError != null)
                Padding(padding: EdgeInsets.only(top: s.rem(0.5)),
                  child: Text(playError!, style: t.bodyStyle(s.font(0.875), color: t.ink2))),
            ])),
          ])),
        ]),
      )),
    );
  }
}
