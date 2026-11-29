import 'dart:async';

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

/// Unified v2 "关于这部剧 / 关于这部电影" section merging basic metadata and
/// concise file/track summary into a 2-column grid (`1fr : 1.25fr`), with the
/// full track grid collapsed by default behind `全部 N 条轨道`.
class EvDetailFactsSection extends StatefulWidget {
  const EvDetailFactsSection({
    super.key,
    required this.detail,
    this.seasons = const [],
    this.quality,
    this.subtitlesEnabled = false,
    this.subtitleAvailability,
    this.activeVersion,
    this.sampleEpisodeCode,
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
  final String? sampleEpisodeCode;
  final ValueChanged<NamedRef>? onOpenGenre;
  final ValueChanged<NamedRef>? onOpenStudio;
  final FutureOr<void> Function(Uri url)? onOpenExternalUrl;
  final bool enableAnimations;

  @override
  State<EvDetailFactsSection> createState() => _EvDetailFactsSectionState();
}

class _EvDetailFactsSectionState extends State<EvDetailFactsSection> {
  bool _tracksExpanded = false;

  Future<void> _handleOpenExternalUrl(String rawUrl) async {
    final uri = evParseExternalHttpUri(rawUrl);
    if (uri == null) return;
    if (widget.onOpenExternalUrl != null) {
      await widget.onOpenExternalUrl!(uri);
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  List<MediaStreamDetail> _resolvedStreams() {
    final v = widget.activeVersion ?? (widget.detail.versions.length == 1 ? widget.detail.versions.first : null);
    return (v != null && v.streams.isNotEmpty) ? v.streams : widget.detail.streams;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), detail = widget.detail, card = detail.card;
    final v = widget.activeVersion ?? (detail.versions.length == 1 ? detail.versions.first : null);
    final q = v != null ? v.toQuality() : (widget.quality ?? card.quality);
    final isSeries = card.kind == MediaKind.series;
    final isCol = card.kind == MediaKind.collection;
    final sectionTitle = isSeries ? '关于这部剧' : (isCol ? '关于这个合集' : '关于这部电影');
    final base = t.bodyStyle(s.rem(0.9375), color: t.ink, height: 1.5);
    final streams = _resolvedStreams();

    final linkKeys = <String, int>{};
    Key externalLinkKey(String name) {
      final count = (linkKeys[name] ?? 0) + 1;
      linkKeys[name] = count;
      return Key(count == 1 ? 'ev_detail_ext_link_$name' : 'ev_detail_ext_link_${name}_$count');
    }

    final leftRows = <(String, Widget)>[
      if (card.year != null) (isSeries ? '首播' : '上映', Text('${card.year}', style: base)),
      if (detail.genreRefs.isNotEmpty)
        (
          '类型',
          Wrap(
            key: const Key('ev_detail_facts_genres'),
            spacing: s.rem(0.45),
            runSpacing: s.rem(0.45),
            children: [
              for (final ref in detail.genreRefs)
                _EvDetailMetaChip(
                  key: Key('ev_detail_genre_${ref.id}'),
                  label: ref.name,
                  onTap: widget.onOpenGenre != null ? () => widget.onOpenGenre!(ref) : null,
                ),
            ],
          ),
        )
      else if (card.genres.isNotEmpty)
        ('类型', Text(card.genres.join(' / '), style: base)),
      if (detail.studioRefs.isNotEmpty)
        (
          '出品',
          Wrap(
            key: const Key('ev_detail_facts_studios'),
            spacing: s.rem(0.45),
            runSpacing: s.rem(0.45),
            children: [
              for (final ref in detail.studioRefs)
                _EvDetailMetaChip(
                  key: Key('ev_detail_studio_${ref.id}'),
                  label: ref.name,
                  onTap: widget.onOpenStudio != null ? () => widget.onOpenStudio!(ref) : null,
                ),
            ],
          ),
        )
      else if (detail.studios.isNotEmpty)
        ('出品', Text(detail.studios.join(' · '), style: base)),
      if (card.rating?.trim().isNotEmpty ?? false) ('分级', Text(card.rating!.trim(), style: base)),
      if (card.score != null && card.score! > 0) ('评分', Text('★ ${card.score!.toStringAsFixed(1)}', style: base)),
      if (detail.externalLinks.isNotEmpty)
        (
          '链接',
          Wrap(
            key: const Key('ev_detail_facts_external_links'),
            spacing: s.rem(0.45),
            runSpacing: s.rem(0.45),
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

    final videoStreams = streams.where((x) => x.type == MediaStreamType.video).toList();
    final audioStreams = streams.where((x) => x.type == MediaStreamType.audio).toList();
    final subStreams = streams.where((x) => x.type == MediaStreamType.subtitle).toList();

    final firstVideo = videoStreams.firstOrNull;
    final videoMain = [
      if (q?.resolution?.trim().isNotEmpty == true) q!.resolution!.trim()
      else if (firstVideo?.height != null) '${firstVideo!.height}p',
      if (firstVideo?.codec?.trim().isNotEmpty == true) firstVideo!.codec!.trim().toUpperCase(),
      if (q?.videoRange?.trim().isNotEmpty == true) q!.videoRange!.trim() else if (firstVideo != null) 'SDR',
    ].join(' · ');
    final videoExtra = EvDetailMediaInfoSection.formatFrameRate(firstVideo?.frameRate);

    final firstAudio = audioStreams.where((x) => x.isDefault).firstOrNull ?? audioStreams.firstOrNull;
    final audioMain = firstAudio != null
        ? [
            if (firstAudio.language?.trim().isNotEmpty == true) EvDetailMediaInfoSection.formatLanguage(firstAudio.language!),
            if (firstAudio.codec?.trim().isNotEmpty == true) firstAudio.codec!.trim().toUpperCase(),
            if (firstAudio.channelLayout?.trim().isNotEmpty == true) firstAudio.channelLayout!.trim(),
            if (firstAudio.isDefault) '（默认）',
          ].join(' ')
        : (q?.audioLabel?.trim() ?? '');
    final audioExtra = audioStreams.length > 1 ? '另 ${audioStreams.length - 1} 条' : null;

    final subPreview = subStreams.take(3).map((st) {
      final lang = st.language?.trim().isNotEmpty == true
          ? EvDetailMediaInfoSection.formatLanguage(st.language!)
          : (st.title?.trim() ?? '字幕');
      final rawCodec = st.codec?.trim() ?? '';
      final codec = switch (rawCodec.toLowerCase()) {
        '' => null,
        'subrip' => 'SRT',
        'pgssub' => 'PGS',
        'dvdsub' => 'VobSub',
        'mov_text' => 'TX3G',
        _ => rawCodec.toUpperCase(),
      };
      final baseName = codec != null && codec.isNotEmpty ? '$lang $codec' : lang;
      return st.isDefault ? '$baseName（默认）' : baseName;
    }).join(' · ');
    final subExtra = subStreams.length > 3 ? '另 ${subStreams.length - 3} 条' : null;

    final origin = v?.origin ?? q?.origin;
    final originName = origin == MediaOrigin.direct115 ? '115 直连' : (origin == MediaOrigin.nasLocal ? '本地片库' : null);
    final sizeStr = EvDetailMediaInfoSection.formatSizeBytes(v?.sizeBytes);
    final sourceMain = [if (originName != null) originName, if (sizeStr != null) sizeStr].join(' · ');

    final rightRows = <(String, String, String?, Key?)>[
      if (detail.versions.length > 1 && v != null)
        ('版本', v.name.trim().isNotEmpty ? v.name.trim() : v.resolution, '共 ${detail.versions.length} 个', const Key('ev_detail_facts_version')),
      if (videoMain.isNotEmpty) ('视频', videoMain, videoExtra, null),
      if (audioMain.isNotEmpty) ('音频', audioMain, audioExtra, null),
      if (subPreview.isNotEmpty)
        ('字幕', subPreview, subExtra, null)
      else if (widget.subtitleAvailability?.hasAiChinese == true)
        ('字幕', 'AI 中字已就绪', null, null)
      else if (widget.subtitleAvailability?.chinese == ChineseSubtitleState.complete)
        ('字幕', '中文字幕已就绪', null, null),
      if (sourceMain.isNotEmpty) ('来源', sourceMain, null, null),
    ];

    Widget cardBox({required Widget child}) => Container(
      decoration: BoxDecoration(
        color: t.isPaper ? const Color(0xFFFFFFFF) : t.fill,
        borderRadius: BorderRadius.circular(s.rem(1.0)),
        border: Border.all(color: t.isPaper ? t.line : t.glassBorder),
        boxShadow: t.isPaper ? t.cardShadow : null,
      ),
      padding: EdgeInsets.symmetric(horizontal: s.rem(1.5), vertical: s.rem(1.25)),
      child: child,
    );

    final basicCard = cardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('基本信息', style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w600, color: t.ink3)),
          SizedBox(height: s.rem(0.8)),
          for (var i = 0; i < leftRows.length; i++) ...[
            if (i > 0) SizedBox(height: s.rem(0.55)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: s.rem(4.6),
                  child: Text(leftRows[i].$1, style: t.bodyStyle(s.rem(0.9375), color: t.ink3, height: 1.5)),
                ),
                SizedBox(width: s.rem(0.75)),
                Expanded(child: leftRows[i].$2),
              ],
            ),
          ],
        ],
      ),
    );

    final tracksCard = cardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('文件与轨道', style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w600, color: t.ink3)),
              const Spacer(),
              if (widget.sampleEpisodeCode != null && widget.sampleEpisodeCode!.isNotEmpty)
                Text(
                  widget.sampleEpisodeCode!,
                  style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w500, color: t.ink3),
                ),
            ],
          ),
          SizedBox(height: s.rem(0.8)),
          if (rightRows.isEmpty)
            Text('暂无轨道信息', style: t.bodyStyle(s.rem(0.9375), color: t.ink3))
          else
            for (var i = 0; i < rightRows.length; i++) ...[
              if (i > 0) SizedBox(height: s.rem(0.6)),
              Row(
                key: rightRows[i].$4,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(
                    width: s.rem(3.8),
                    child: Text(rightRows[i].$1, style: t.bodyStyle(s.rem(0.9375), color: t.ink3)),
                  ),
                  SizedBox(width: s.rem(0.65)),
                  Expanded(
                    child: Text(
                      rightRows[i].$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: base,
                    ),
                  ),
                  if (rightRows[i].$3 != null && rightRows[i].$3!.isNotEmpty) ...[
                    SizedBox(width: s.rem(0.75)),
                    Text(
                      rightRows[i].$3!,
                      style: t.bodyStyle(s.rem(0.8125), color: t.ink3),
                    ),
                  ],
                ],
              ),
            ],
          if (streams.isNotEmpty) ...[
            SizedBox(height: s.rem(1.0)),
            Align(
              alignment: Alignment.centerLeft,
              child: EvInteractive(
                key: const Key('ev_detail_tracks_toggle'),
                label: _tracksExpanded ? '收起轨道' : '全部 ${streams.length} 条轨道',
                onTap: () => setState(() => _tracksExpanded = !_tracksExpanded),
                builder: (_, hov, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: s.rem(0.35),
                  children: [
                    Text(
                      _tracksExpanded ? '收起轨道' : '全部 ${streams.length} 条轨道',
                      style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w600, color: hov ? t.ink : t.ink2),
                    ),
                    AnimatedRotation(
                      turns: _tracksExpanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: EvIcon(EvIcons.down, size: s.rem(0.95), color: hov ? t.ink : t.ink2),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Padding(
      key: const Key('ev_detail_facts'),
      padding: EdgeInsets.fromLTRB(s.gutter, s.rem(1.25), s.gutter, s.rem(5.0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: s.rem(1.0)),
            child: Text(sectionTitle, style: t.shelfStyle(s.rem(1.375))),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: s.rem(84)),
            child: LayoutBuilder(
              builder: (_, c) {
                final wide = c.maxWidth >= s.rem(48);
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 100, child: basicCard),
                      SizedBox(width: s.rem(1.25)),
                      Expanded(flex: 125, child: tracksCard),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: s.rem(1.0),
                  children: [basicCard, tracksCard],
                );
              },
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: EvCurves.out,
            alignment: Alignment.topCenter,
            child: _tracksExpanded
                ? EvDetailMediaInfoSection(
                    detail: detail,
                    quality: widget.quality,
                    subtitlesEnabled: widget.subtitlesEnabled,
                    subtitleAvailability: widget.subtitleAvailability,
                    activeVersion: widget.activeVersion,
                    enableAnimations: widget.enableAnimations,
                  )
                : const SizedBox.shrink(),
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
