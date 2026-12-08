import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Top-match spotlight banner for TV search results, aligned with `tv4` `.topmatch`.
class EvTvSearchTopMatch extends StatelessWidget {
  const EvTvSearchTopMatch({
    super.key,
    required this.card,
    required this.query,
    required this.playFocusNode,
    required this.detailFocusNode,
    required this.onPlay,
    required this.onOpenDetail,
    this.playing = false,
    this.playError,
    this.onExitUp,
    this.onExitDown,
    this.onActivity,
  });

  final MediaCard card;
  final String query;
  final FocusNode playFocusNode;
  final FocusNode detailFocusNode;
  final VoidCallback onPlay;
  final VoidCallback onOpenDetail;
  final bool playing;
  final String? playError;
  final VoidCallback? onExitUp;
  final VoidCallback? onExitDown;
  final VoidCallback? onActivity;

  List<TextSpan> _titleSpans(EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final base = theme.displayStyle(scale.display(52), color: theme.ink, height: 1.15);
    final needle = query.trim();
    if (needle.isEmpty) return [TextSpan(text: card.title, style: base)];
    final lower = card.title.toLowerCase();
    final qLower = needle.toLowerCase();
    if (qLower.isEmpty || lower.length != card.title.length) {
      return [TextSpan(text: card.title, style: base)];
    }
    final hl = base.copyWith(color: tokens.accent);
    final spans = <TextSpan>[];
    for (var i = 0; i < card.title.length;) {
      final hit = lower.indexOf(qLower, i);
      if (hit < 0) {
        spans.add(TextSpan(text: card.title.substring(i), style: base));
        break;
      }
      final start = hit.clamp(i, card.title.length);
      final end = (hit + qLower.length).clamp(start, card.title.length);
      if (start > i) {
        spans.add(TextSpan(text: card.title.substring(i, start), style: base));
      }
      if (end > start) {
        spans.add(TextSpan(text: card.title.substring(start, end), style: hl));
      }
      if (end <= i) break;
      i = end;
    }
    return spans;
  }

  Widget _buildMeta(EvTheme theme, EvTvScale scale) {
    final ts = theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink2, height: 1.1);
    final bits = <Widget>[];
    void add(Widget w) {
      if (bits.isNotEmpty) {
        bits.add(
          SizedBox(
            width: math.max(1.0, scale.dp(1.5)),
            height: scale.dp(22),
            child: ColoredBox(color: theme.fill3),
          ),
        );
      }
      bits.add(w);
    }

    if ((card.score ?? 0) > 0) {
      add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.star, size: scale.type.star(scale.type.body), color: evTvScoreColor(theme)),
            SizedBox(width: scale.dp(6)),
            Text(
              card.score!.toStringAsFixed(1),
              style: theme
                  .bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: evTvScoreColor(theme), height: 1.1)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      );
    }
    if (card.year != null) {
      add(Text('${card.year}', style: ts.copyWith(fontFeatures: const [FontFeature.tabularFigures()])));
    }
    final genresText = evTvDisplayGenres(card.genres.take(2).toList());
    if (genresText.isNotEmpty) {
      add(Text(genresText, style: ts));
    }
    if (card.kind == MediaKind.movie && (card.duration ?? Duration.zero) > Duration.zero) {
      final dur = evTvFormatDuration(card.duration!);
      if (dur.isNotEmpty) add(Text(dur, style: ts));
    } else if (card.kind == MediaKind.series && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 季', style: ts));
    } else if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0) {
      add(Text('${card.childCount} 部', style: ts));
    }
    if (card.rating?.trim().isNotEmpty == true) {
      add(Text(card.rating!.trim(), style: ts));
    }

    final chips = evTvSpecChips(card).where((c) => !c.label.contains('季') && !c.label.contains('集')).toList();

    return Wrap(
      key: const Key('ev_tv_search_top_match_meta'),
      spacing: scale.dp(18),
      runSpacing: scale.dp(10),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...bits,
        if (chips.isNotEmpty)
          Wrap(
            spacing: scale.dp(10),
            runSpacing: scale.dp(8),
            children: [for (final chip in chips) EvTvChip(label: chip.label, highlighted: chip.highlighted)],
          ),
      ],
    );
  }

  KeyEventResult _handlePlayKey(FocusNode _, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.right && evTvFocusUsable(detailFocusNode)) {
      detailFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left) return KeyEventResult.handled;
    if (a == EvTvAction.up && onExitUp != null) {
      onExitUp!();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down && onExitDown != null) {
      onExitDown!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleDetailKey(FocusNode _, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left && evTvFocusUsable(playFocusNode)) {
      playFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) return KeyEventResult.handled;
    if (a == EvTvAction.up && onExitUp != null) {
      onExitUp!();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down && onExitDown != null) {
      onExitDown!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final bgPlan = evTvBackdropPlan(card);
    final hasPoster = card.art.poster.layers.isNotEmpty;
    final posterW = scale.dp(188);
    final posterH = scale.dp(282);
    final radius = BorderRadius.circular(scale.dp(24));
    final posterRadius = BorderRadius.circular(scale.dp(14));
    final overview = card.overview?.trim() ?? '';

    return ClipRRect(
      key: const Key('ev_tv_search_top_match'),
      borderRadius: radius,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: scale.dp(344)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.fill,
            borderRadius: radius,
            border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
          ),
          child: Stack(
            children: [
              if (bgPlan.layers.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: theme.isPaper ? 0.34 : 0.58,
                      child: EvTvArtwork(
                        plan: bgPlan,
                        designWidth: 1728,
                        overrideFit: BoxFit.cover,
                        showFallbackTitle: false,
                        deferDuringFastScroll: false,
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: theme.isPaper
                            ? [theme.bg.withValues(alpha: 0.97), theme.bg.withValues(alpha: 0.62)]
                            : [theme.bg.withValues(alpha: 0.95), theme.bg.withValues(alpha: 0.24)],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(scale.dp(32)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (hasPoster) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: posterRadius,
                          boxShadow: [
                            BoxShadow(
                              offset: Offset(0, scale.dp(14)),
                              blurRadius: scale.dp(28),
                              color: const Color.fromRGBO(0, 0, 0, 0.38),
                            ),
                          ],
                        ),
                        child: EvTvArtwork(
                          key: const Key('ev_tv_search_top_match_poster'),
                          plan: card.art.poster,
                          width: posterW,
                          height: posterH,
                          designWidth: 188,
                          aspectRatio: 2 / 3,
                          overrideFit: BoxFit.cover,
                          borderRadius: posterRadius,
                          showFallbackTitle: false,
                          deferDuringFastScroll: false,
                        ),
                      ),
                      SizedBox(width: scale.dp(36)),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(children: _titleSpans(theme, tokens, scale)),
                            key: const Key('ev_tv_search_top_match_title'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: scale.dp(12)),
                          _buildMeta(theme, scale),
                          if (overview.isNotEmpty) ...[
                            SizedBox(height: scale.dp(14)),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: scale.dp(1060)),
                              child: Text(
                                overview,
                                key: const Key('ev_tv_search_top_match_overview'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.bodyStyle(scale.type.body, color: theme.ink2, height: 1.5),
                              ),
                            ),
                          ],
                          SizedBox(height: scale.dp(24)),
                          Wrap(
                            spacing: scale.dp(36),
                            runSpacing: scale.dp(16),
                            children: [
                              EvTvButton.primary(
                                key: const Key('ev_tv_search_top_play'),
                                icon: EvIcons.play,
                                label: playing ? '正在加载…' : '播放',
                                focusNode: playFocusNode,
                                onPressed: playing ? null : onPlay,
                                onKeyEvent: _handlePlayKey,
                                onActivity: onActivity,
                              ),
                              EvTvButton.secondary(
                                key: const Key('ev_tv_search_top_detail'),
                                label: '详情',
                                focusNode: detailFocusNode,
                                onPressed: onOpenDetail,
                                onKeyEvent: _handleDetailKey,
                                onActivity: onActivity,
                              ),
                            ],
                          ),
                          if (playError != null && playError!.isNotEmpty) ...[
                            SizedBox(height: scale.dp(14)),
                            Text(
                              playError!,
                              key: const Key('ev_tv_search_top_play_error'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyStyle(
                                scale.type.aux,
                                fontWeight: FontWeight.w500,
                                color: evTvErrorColor(theme),
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
