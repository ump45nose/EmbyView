import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Colors;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_media_info.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:url_launcher/url_launcher.dart';

export 'ev_detail_media_info.dart' show EvDetailMediaInfoSection;

/// Validates [raw] as an external `http` or `https` URL with a non-empty host.
Uri? evParseExternalHttpUri(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasScheme) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return null;
  if (uri.host.isEmpty) return null;
  return uri;
}

/// Movie detail first-row franchise strip mirroring `collStrip` & `.collrow`
/// in `.spec/mockups/proto.js` & `proto.css`.
class EvDetailCollectionStrip extends StatelessWidget {
  const EvDetailCollectionStrip({
    super.key,
    required this.membership,
    required this.currentItemId,
    required this.onOpenItem,
    required this.onOpenCollection,
    this.onPlayItem,
  });

  final CollectionMembership membership;
  final String currentItemId;
  final ValueChanged<MediaCard> onOpenItem;
  final VoidCallback onOpenCollection;
  final ValueChanged<MediaCard>? onPlayItem;

  @override
  Widget build(BuildContext context) {
    final items = membership.items;
    if (items.isEmpty) return const SizedBox.shrink();
    return EvShelf(
      key: const Key('ev_detail_franchise_shelf'),
      title: '${membership.displayName} 系列',
      badge: '第 ${membership.position} / ${membership.total} 部',
      moreLabel: '查看全部 ›',
      onMoreTap: onOpenCollection,
      itemCount: items.length,
      style: EvCardStyle.poster,
      itemBuilder: (context, i) => _EvCollectionStripCard(
        key: Key('ev_detail_franchise_card_${items[i].id}'),
        index: i,
        card: items[i],
        isCurrent: items[i].id == currentItemId,
        onTap: () => onOpenItem(items[i]),
        onPlay: onPlayItem != null ? () => onPlayItem!(items[i]) : null,
      ),
    );
  }
}

class _EvCollectionStripCard extends StatelessWidget {
  const _EvCollectionStripCard({
    super.key,
    required this.index,
    required this.card,
    required this.isCurrent,
    required this.onTap,
    this.onPlay,
  });

  final int index;
  final MediaCard card;
  final bool isCurrent;
  final VoidCallback onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final sub = [
      '第 ${index + 1} 部',
      if (card.year != null) '${card.year}',
    ].join(' · ');

    return EvCard(
      card: card,
      style: EvCardStyle.poster,
      subtitle: sub,
      alwaysShowLabel: true,
      restingBorder: isCurrent && !t.isPaper ? Border.all(color: t.indBg, width: 2) : null,
      restingShadows: isCurrent && t.isPaper
          ? [BoxShadow(offset: Offset(s.rem(0.375), s.rem(0.375)), color: const Color(0xFFD97757))]
          : null,
      artworkOverlay: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: s.rem(0.5),
            bottom: s.rem(0.25),
            child: Text(
              '${index + 1}',
              style: t.displayStyle(s.rem(3.25), color: Colors.white, height: 1.0).copyWith(
                fontWeight: t.isPaper ? FontWeight.w500 : FontWeight.w800,
                shadows: const [
                  Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.60)),
                ],
              ),
            ),
          ),
          if (isCurrent)
            Positioned(
              top: s.rem(0.5),
              right: s.rem(0.5),
              child: Container(
                key: const Key('ev_detail_franchise_here_badge'),
                height: s.rem(1.5),
                padding: EdgeInsets.symmetric(horizontal: s.rem(0.5)),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.indBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '本片',
                  style: t.bodyStyle(s.font(0.75), fontWeight: FontWeight.w700, color: t.indFg),
                ),
              ),
            ),
        ],
      ),
      onTap: onTap,
      onPlay: onPlay,
    );
  }
}

/// Horizontal cast & crew carousel reusing [EvShelf] layout & scrollbar (`.person`).
class EvDetailPeopleShelf extends StatelessWidget {
  const EvDetailPeopleShelf({super.key, required this.people, this.onOpenPerson});
  final List<PersonCredit> people;
  final ValueChanged<PersonCredit>? onOpenPerson;

  @override
  Widget build(BuildContext context) => people.isEmpty
      ? const SizedBox.shrink()
      : EvShelf(key: const Key('ev_detail_people_shelf'), title: '演职员', badge: '${people.length} 位',
          itemCount: people.length, cardBaseRem: EvShelfLayout.personBaseRem,
          itemBuilder: (_, i) => _EvPersonTile(
            key: Key('ev_detail_person_${people[i].id}'),
            person: people[i],
            onTap: onOpenPerson != null ? () => onOpenPerson!(people[i]) : null,
          ));
}

class _EvPersonTile extends StatefulWidget {
  const _EvPersonTile({super.key, required this.person, this.onTap});
  final PersonCredit person;
  final VoidCallback? onTap;
  @override State<_EvPersonTile> createState() => _EvPersonTileState();
}

class _EvPersonTileState extends State<_EvPersonTile> {
  bool _hov = false, _focused = false, _failed = false;
  bool get _hi => _hov || _focused;
  @override void didUpdateWidget(_EvPersonTile old) { super.didUpdateWidget(old); if (old.person.avatar?.cacheKey != widget.person.avatar?.cacheKey) _failed = false; }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), p = widget.person;
    final sub = (p.character?.trim().isNotEmpty ?? false)
        ? p.character!.trim()
        : (const {'director': '导演', 'writer': '编剧', 'producer': '制片', 'actor': '演员', 'composer': '配乐'}[p.role.trim().toLowerCase()] ?? p.role.trim());
    Widget init() => Text(p.name.trim().isNotEmpty ? p.name.trim()[0] : '?', style: t.bodyStyle(s.font(1.75), fontWeight: FontWeight.w500, color: t.ink3));
    final clickable = widget.onTap != null;

    return Semantics(
      button: clickable,
      label: sub.isNotEmpty ? '${p.name}，$sub' : p.name,
      child: Focus(
        canRequestFocus: clickable,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, event) {
          if (!clickable || !evIsActivateKey(event)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: clickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hov = true), onExit: (_) => setState(() => _hov = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedScale(scale: _hi ? 1.06 : 1, duration: EvDurations.normal, curve: EvCurves.spring, child: AspectRatio(
                aspectRatio: 1,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.fill2,
                    border: Border.all(
                      color: _focused ? t.indBg : t.line,
                      width: _focused ? 2.0 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias, alignment: Alignment.center,
                  child: p.avatar != null && !_failed
                      ? Image(image: p.avatar!.image, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true, filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) { WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && !_failed) setState(() => _failed = true); }); return init(); })
                      : init(),
                ),
              )),
              SizedBox(height: s.rem(0.75)),
              Text(
                p.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: t.ink).copyWith(
                  decoration: _hi && clickable ? TextDecoration.underline : TextDecoration.none,
                  decorationColor: t.ink4,
                ),
              ),
              if (sub.isNotEmpty) ...[SizedBox(height: s.rem(0.125)), Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.bodyStyle(s.font(0.8125), color: t.ink3))],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Detail metadata table (`.facts`) with interactive genre/studio/external-link
/// chips and the responsive multi-column Media Info track cards below.
class EvDetailFactsSection extends StatelessWidget {
  const EvDetailFactsSection({
    super.key,
    required this.detail,
    this.seasons = const [],
    this.quality,
    this.subtitlesEnabled = false,
    this.subtitleAvailability,
    this.activeVersion,
    this.onOpenGenre,
    this.onOpenStudio,
    this.onOpenExternalUrl,
    this.enableAnimations = true,
  });

  final MediaDetail detail;
  final List<SeasonSummary> seasons;
  final MediaQuality? quality;
  final bool subtitlesEnabled;
  final SubtitleAvailability? subtitleAvailability;
  final MediaVersion? activeVersion;
  final ValueChanged<NamedRef>? onOpenGenre;
  final ValueChanged<NamedRef>? onOpenStudio;
  final FutureOr<void> Function(Uri url)? onOpenExternalUrl;
  final bool enableAnimations;

  Future<void> _handleOpenExternalUrl(String rawUrl) async {
    final uri = evParseExternalHttpUri(rawUrl);
    if (uri == null) return;
    if (onOpenExternalUrl != null) {
      await onOpenExternalUrl!(uri);
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), card = detail.card;
    final v = activeVersion;
    final isSeries = card.kind == MediaKind.series, isCol = card.kind == MediaKind.collection;
    final base = t.bodyStyle(s.font(0.9375), color: t.ink, height: 1.5);

    final sCount = seasons.isNotEmpty ? seasons.length : (card.childCount ?? 0);
    final eCount = detail.episodeCount ?? seasons.fold<int>(0, (a, x) => a + x.total);
    final cCount = detail.collectionItems.isNotEmpty ? detail.collectionItems.length : (card.childCount ?? 0);
    final scaleVal = isSeries
        ? [if (sCount > 0) '$sCount 季', if (eCount > 0) '$eCount 集'].join(' · ')
        : isCol
        ? (cCount > 0 ? '$cCount 部' : '—')
        : (card.duration != null && card.duration! > Duration.zero ? '${math.max(1, card.duration!.inMinutes)} 分钟' : '—');

    final versionSummary = detail.versions.length > 1 && v != null
        ? '${detail.versions.length} 个 · 正在用 ${v.resolution} ${v.name}${v.formattedSizeGb.isNotEmpty ? '（${v.formattedSizeGb}）' : ''}'
        : null;

    Widget txt(String val) => Text(val.isEmpty ? '—' : val, style: base);
    final scalarEntries = <(String, Widget)>[
      (isSeries ? '首播' : '上映', txt(card.year?.toString() ?? '—')),
      (isSeries || isCol ? '规模' : '片长', txt(scaleVal)),
      (
        '评分',
        txt([
          if (card.score != null && card.score! > 0) '★ ${card.score!.toStringAsFixed(1)}',
          if (card.rating?.trim().isNotEmpty ?? false) card.rating!.trim(),
        ].join(' · ')),
      ),
      if (versionSummary != null)
        ('版本', Text(versionSummary, key: const Key('ev_detail_facts_version'), style: base)),
    ];

    final hasGenreRefs = detail.genreRefs.isNotEmpty;
    final hasGenreFallback = !hasGenreRefs && card.genres.isNotEmpty;
    final hasStudioRefs = detail.studioRefs.isNotEmpty;
    final hasStudioFallback = !hasStudioRefs && detail.studios.isNotEmpty;
    final hasExternalLinks = detail.externalLinks.isNotEmpty;

    final linkKeys = <String, int>{};
    Key externalLinkKey(String name) {
      final count = (linkKeys[name] ?? 0) + 1;
      linkKeys[name] = count;
      return Key(count == 1 ? 'ev_detail_ext_link_$name' : 'ev_detail_ext_link_${name}_$count');
    }

    final wideEntries = <(String, Widget)>[
      if (hasGenreRefs)
        (
          '类型',
          Wrap(
            key: const Key('ev_detail_facts_genres'),
            spacing: s.rem(0.5),
            runSpacing: s.rem(0.5),
            children: [
              for (final ref in detail.genreRefs)
                _EvDetailMetaChip(
                  key: Key('ev_detail_genre_${ref.id}'),
                  label: ref.name,
                  onTap: onOpenGenre != null ? () => onOpenGenre!(ref) : null,
                ),
            ],
          ),
        )
      else if (hasGenreFallback)
        ('类型', txt(card.genres.join('、'))),
      if (hasStudioRefs)
        (
          '工作室',
          Wrap(
            key: const Key('ev_detail_facts_studios'),
            spacing: s.rem(0.5),
            runSpacing: s.rem(0.5),
            children: [
              for (final ref in detail.studioRefs)
                _EvDetailMetaChip(
                  key: Key('ev_detail_studio_${ref.id}'),
                  label: ref.name,
                  onTap: onOpenStudio != null ? () => onOpenStudio!(ref) : null,
                ),
            ],
          ),
        )
      else if (hasStudioFallback)
        ('工作室', txt(detail.studios.join('、'))),
      if (hasExternalLinks)
        (
          '数据库链接',
          Wrap(
            key: const Key('ev_detail_facts_external_links'),
            spacing: s.rem(0.5),
            runSpacing: s.rem(0.5),
            children: [
              for (final link in detail.externalLinks)
                _EvDetailMetaChip(
                  key: externalLinkKey(link.name),
                  label: link.name,
                  external: true,
                  onTap: () => unawaited(_handleOpenExternalUrl(link.url)),
                ),
            ],
          ),
        ),
    ];

    Widget row(String dt, Widget dd, {bool alignCenter = false}) => Container(
      padding: EdgeInsets.symmetric(vertical: s.rem(0.6875)),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.line))),
      child: Row(
        crossAxisAlignment: alignCenter ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: s.rem(5.5),
            child: Text(dt, style: t.bodyStyle(s.font(0.9375), color: t.ink3, height: 1.5)),
          ),
          SizedBox(width: s.rem(1.25)),
          Expanded(child: dd),
        ],
      ),
    );

    return Padding(
      key: const Key('ev_detail_facts'),
      padding: EdgeInsets.fromLTRB(s.gutter, 0, s.gutter, s.rem(6)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: s.rem(0.75)),
            child: Text('信息', style: t.shelfStyle(s.font(1.5))),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: s.rem(64)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < scalarEntries.length; i += 2)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: row(scalarEntries[i].$1, scalarEntries[i].$2)),
                      SizedBox(width: s.rem(3)),
                      Expanded(
                        child: i + 1 < scalarEntries.length
                            ? row(scalarEntries[i + 1].$1, scalarEntries[i + 1].$2)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                for (final entry in wideEntries)
                  row(entry.$1, entry.$2, alignCenter: true),
              ],
            ),
          ),
          EvDetailMediaInfoSection(
            detail: detail,
            quality: quality,
            subtitlesEnabled: subtitlesEnabled,
            subtitleAvailability: subtitleAvailability,
            activeVersion: activeVersion,
            enableAnimations: enableAnimations,
          ),
        ],
      ),
    );
  }
}

class _EvDetailMetaChip extends StatelessWidget {
  const _EvDetailMetaChip({
    super.key,
    required this.label,
    this.external = false,
    this.onTap,
  });

  final String label;
  final bool external;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final isPaper = t.isPaper;
    final radius = BorderRadius.circular(isPaper ? s.rem(0.4375) : 999.0);

    return EvInteractive(
      label: external ? '$label，在浏览器中打开' : label,
      onTap: onTap,
      builder: (_, hovered, focused) {
        final hi = hovered || focused;
        final bg = isPaper
            ? const Color(0xFFFFFFFF)
            : (hi ? t.fill2 : t.fill);
        final borderColor = isPaper
            ? (hi ? const Color(0xFF141413) : const Color(0xFFE8E6DC))
            : (focused ? t.focusColor : (hi ? t.glassEdge : t.line));
        final shadows = isPaper && hi
            ? [BoxShadow(offset: Offset(s.rem(0.15), s.rem(0.15)), color: const Color(0xFFD97757))]
            : null;
        final offset = isPaper && hi ? Offset(-s.rem(0.0625), -s.rem(0.0625)) : Offset.zero;

        return Transform.translate(
          offset: offset,
          child: AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.soft,
            padding: EdgeInsets.symmetric(
              horizontal: s.rem(0.75),
              vertical: s.rem(0.3125),
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(
                color: borderColor,
                width: focused && !isPaper ? 1.5 : 1.0,
              ),
              boxShadow: shadows,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyStyle(
                    s.font(0.875),
                    fontWeight: FontWeight.w500,
                    color: hi ? t.ink : (isPaper ? t.ink : t.ink2),
                    height: 1.25,
                  ),
                ),
                if (external) ...[
                  SizedBox(width: s.rem(0.375)),
                  EvIcon(
                    EvIcons.externalLink,
                    size: s.rem(0.8125),
                    color: hi ? (isPaper ? t.brand : t.ink) : t.ink3,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
