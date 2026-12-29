import 'dart:async';

import 'package:flutter/material.dart' show Colors;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_media_info.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/logic/player/player_tracks_state.dart';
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

/// Maps Emby provider labels to concise display names (`TheMovieDb` -> `TMDB`,
/// `TheTVDB` -> `TVDB`, `IMDb`, `Trakt`), preserving unknown names verbatim.
String evFormatExternalLinkName(String raw) {
  final trimmed = raw.trim();
  return switch (trimmed.toLowerCase()) {
    'imdb' => 'IMDb',
    'themoviedb' || 'tmdb' => 'TMDB',
    'thetvdb' || 'tvdb' => 'TVDB',
    'trakt' => 'Trakt',
    _ => trimmed,
  };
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
      accentColor: t.isPaper ? t.brand : null,
      restingBorder: isCurrent && !t.isPaper ? Border.all(color: t.indBg, width: 2) : null,
      restingShadows: t.isPaper
          ? (isCurrent
                ? [BoxShadow(offset: Offset(s.rem(0.375), s.rem(0.375)), color: const Color(0xFFD97757))]
                : [BoxShadow(offset: Offset(s.rem(0.25), s.rem(0.25)), color: const Color.fromRGBO(20, 20, 19, 0.12))])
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

/// Returns true when [person] is an on-screen cast member (actor / guest star).
bool evIsCastCredit(PersonCredit person) {
  final role = person.role.trim().toLowerCase();
  return role.isEmpty ||
      role == 'actor' ||
      role == 'gueststar' ||
      role == 'guest star' ||
      role == '演员' ||
      role == '主演' ||
      role == '客串';
}

/// Normalizes a person role into a concise Chinese label (at most 2 CJK chars).
String evCrewRoleLabel(String rawRole) {
  final trimmed = rawRole.trim();
  return switch (trimmed.toLowerCase()) {
    'director' || '导演' => '导演',
    'writer' || '编剧' => '编剧',
    'producer' || '制片' || '制片人' => '制片',
    'composer' || '配乐' => '配乐',
    'creator' || '主创' => '主创',
    'conductor' || '指挥' => '指挥',
    'lyricist' || '作词' => '作词',
    'arranger' || '编曲' => '编曲',
    'editor' || '剪辑' => '剪辑',
    'engineer' || 'mixer' || 'remixer' || '混音' => '混音',
    'gueststar' || 'guest star' || '客串' => '客串',
    'author' || '原著' => '原著',
    'translator' || '翻译' => '翻译',
    'artist' || 'albumartist' || 'album artist' || '艺人' => '艺人',
    'actor' || '演员' || '主演' => '演员',
    _ => '其他',
  };
}

/// Horizontal cast carousel reusing [EvShelf] layout & scrollbar (`.person`).
/// Displays actors only, ordered with portraits first (stable) and placeholder silhouettes after.
class EvDetailPeopleShelf extends StatelessWidget {
  const EvDetailPeopleShelf({
    super.key,
    required this.people,
    this.onOpenPerson,
    this.controller,
    this.focusPersonId,
    this.personFocusNode,
  });
  final List<PersonCredit> people;
  final ValueChanged<PersonCredit>? onOpenPerson;
  final ScrollController? controller;

  /// The tile of [focusPersonId] is reachable through [personFocusNode].
  final String? focusPersonId;
  final FocusNode? personFocusNode;

  @override
  Widget build(BuildContext context) {
    final cast = people.where(evIsCastCredit).toList();
    if (cast.isEmpty) return const SizedBox.shrink();
    final ordered = <PersonCredit>[
      for (final p in cast)
        if (p.avatar != null) p,
      for (final p in cast)
        if (p.avatar == null) p,
    ];
    // One actor can be credited for several characters; a node fits one tile.
    final focusIndex = ordered.indexWhere((p) => p.id == focusPersonId);
    return EvShelf(
      key: const Key('ev_detail_people_shelf'),
      controller: controller,
      title: '演职员',
      itemCount: ordered.length,
      cardBaseRem: EvShelfLayout.personBaseRem,
      itemBuilder: (_, i) => _EvPersonTile(
        key: Key('ev_detail_person_${ordered[i].id}'),
        person: ordered[i],
        focusNode: i == focusIndex ? personFocusNode : null,
        onTap: onOpenPerson != null ? () => onOpenPerson!(ordered[i]) : null,
      ),
    );
  }
}

class _EvPersonTile extends StatefulWidget {
  const _EvPersonTile({super.key, required this.person, this.focusNode, this.onTap});
  final PersonCredit person;
  final FocusNode? focusNode;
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
        : (p.role.trim().isNotEmpty ? evCrewRoleLabel(p.role) : '');
    final hasAvatar = p.avatar != null && !_failed;
    Widget placeholder() => EvIcon(
      EvIcons.person,
      key: Key('ev_detail_person_placeholder_${p.id}'),
      size: s.rem(2.5),
      color: t.ink4,
    );
    final clickable = widget.onTap != null;

    return Semantics(
      button: clickable,
      label: sub.isNotEmpty ? '${p.name}，$sub' : p.name,
      child: Focus(
        focusNode: widget.focusNode,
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
              AnimatedScale(
                scale: _hi ? 1.06 : 1,
                duration: EvDurations.normal,
                curve: EvCurves.spring,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: FractionallySizedBox(
                    widthFactor: hasAvatar ? 1.0 : 0.82,
                    heightFactor: hasAvatar ? 1.0 : 0.82,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasAvatar
                            ? (t.isPaper ? const Color(0xFFF0EEE6) : t.fill2)
                            : (t.isPaper ? const Color(0xFFF0EEE6) : t.fill),
                      ),
                      foregroundDecoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _focused ? t.indBg : (t.isPaper ? const Color(0xFFE8E6DC) : t.line),
                          width: _focused ? 2.0 : 1.0,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: hasAvatar
                          ? Image(
                              image: p.avatar!.image,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: double.infinity,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                              errorBuilder: (_, _, _) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted && !_failed) setState(() => _failed = true);
                                });
                                return placeholder();
                              },
                            )
                          : placeholder(),
                    ),
                  ),
                ),
              ),
              SizedBox(height: s.rem(0.75)),
              Text(
                p.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: hasAvatar ? t.ink : t.ink2).copyWith(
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

/// Unified v2 detail lower-page facts section with three borderless columns
/// (`信息` / `语言` / `规格`), text links with growing underlines, and a bottom
/// external-links bar (`IMDb` / `TMDB` / `TVDB` / `Trakt`).
class EvDetailFactsSection extends StatefulWidget {
  const EvDetailFactsSection({
    super.key,
    required this.detail,
    this.people = const [],
    this.seasons = const [],
    this.quality,
    this.subtitlesEnabled = false,
    this.subtitleAvailability,
    this.activeVersion,
    this.sampleEpisodeDetail,
    this.sampleEpisodeCode,
    this.onOpenGenre,
    this.onOpenStudio,
    this.onOpenPerson,
    this.onOpenExternalUrl,
    this.enableAnimations = true,
  });

  final MediaDetail detail;
  final List<PersonCredit> people;
  final List<SeasonSummary> seasons;
  final MediaQuality? quality;
  final bool subtitlesEnabled;
  final SubtitleAvailability? subtitleAvailability;
  final MediaVersion? activeVersion;
  final MediaDetail? sampleEpisodeDetail;
  final String? sampleEpisodeCode;
  final ValueChanged<NamedRef>? onOpenGenre;
  final ValueChanged<NamedRef>? onOpenStudio;
  final ValueChanged<PersonCredit>? onOpenPerson;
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

  MediaDetail get _mediaDetail =>
      widget.detail.card.kind == MediaKind.series && widget.sampleEpisodeDetail != null
          ? widget.sampleEpisodeDetail!
          : widget.detail;

  MediaVersion? _resolvedVersion() {
    if (widget.activeVersion != null) return widget.activeVersion;
    final md = _mediaDetail;
    if (md.versions.length == 1) return md.versions.first;
    if (widget.detail.card.kind == MediaKind.series && md.versions.isNotEmpty) {
      return md.versions.first;
    }
    return null;
  }

  List<MediaStreamDetail> _resolvedStreams() {
    final v = _resolvedVersion();
    final md = _mediaDetail;
    return (v != null && v.streams.isNotEmpty) ? v.streams : md.streams;
  }

  static String _normalizeAudioCodec(String raw) {
    final clean = raw.trim();
    return switch (clean.toLowerCase()) {
      'truehd' => 'TrueHD',
      'eac3' => 'E-AC-3',
      'ac3' => 'AC3',
      'dts' => 'DTS',
      'aac' => 'AAC',
      'flac' => 'FLAC',
      'opus' => 'Opus',
      _ => clean.toUpperCase(),
    };
  }

  static String? _formatLanguageName(String? rawLang, {String? title}) {
    final trimmedTitle = title?.trim() ?? '';
    final lowerTitle = trimmedTitle.toLowerCase();
    if (trimmedTitle.contains('双语') || lowerTitle.contains('bilingual') || lowerTitle.contains('dual')) {
      return '中英双语';
    }
    final resolved = trackLanguage(rawLang, trimmedTitle);
    if (resolved.code == 'en') return '英语';
    if (resolved.code == 'zh') return resolved.title;
    if (resolved.code != null && resolved.title.isNotEmpty) return resolved.title;
    final cleanLang = rawLang?.trim() ?? '';
    if (cleanLang.isNotEmpty && cleanLang.toLowerCase() != 'und') {
      final mapped = EvDetailMediaInfoSection.formatLanguage(cleanLang);
      return mapped == '英文' ? '英语' : mapped;
    }
    return null;
  }

  Widget _buildDotSeparatedLinks(
    EvTheme t,
    EvScale s, {
    required Key wrapKey,
    required List<NamedRef> refs,
    required String keyPrefix,
    required ValueChanged<NamedRef>? onOpen,
  }) {
    final dotStyle = t.bodyStyle(s.rem(0.9375), color: t.ink3, height: 1.5);
    return Wrap(
      key: wrapKey,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: s.rem(0.25),
      children: [
        for (var i = 0; i < refs.length; i++) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.45)),
              child: Text('·', style: dotStyle),
            ),
          _EvFactsTextLink(
            key: Key('$keyPrefix${refs[i].id}'),
            label: refs[i].name,
            onTap: onOpen != null ? () => onOpen(refs[i]) : null,
          ),
        ],
      ],
    );
  }

  Widget _buildColumn(
    EvTheme t,
    EvScale s, {
    required Key key,
    required String title,
    String? badge,
    required List<(String, Widget)> rows,
  }) {
    final isPaper = t.isPaper;
    final headerRule = isPaper ? const Color(0xFF141413) : t.fg.withValues(alpha: 0.5);
    final rowRule = isPaper ? const Color(0xFFE8E6DC) : t.line;
    final dtStyle = t.bodyStyle(s.rem(0.9375), color: t.ink3, height: 1.5);

    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.only(bottom: s.rem(0.6)),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: headerRule, width: 1.0)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(title, style: t.shelfStyle(s.font(1.5))),
              if (badge != null && badge.isNotEmpty) ...[
                SizedBox(width: s.rem(0.6)),
                Text(
                  badge,
                  style: t
                      .bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: t.ink3)
                      .copyWith(letterSpacing: s.font(0.875) * 0.02),
                ),
              ],
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          Container(
            padding: EdgeInsets.symmetric(vertical: s.rem(0.7)),
            decoration: i < rows.length - 1
                ? BoxDecoration(border: Border(bottom: BorderSide(color: rowRule, width: 1.0)))
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: s.rem(3.5),
                  child: Text(rows[i].$1, style: dtStyle),
                ),
                Expanded(child: rows[i].$2),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), detail = widget.detail, card = detail.card;
    final md = _mediaDetail;
    final v = _resolvedVersion();
    final q = v != null ? v.toQuality() : (widget.quality ?? md.card.quality ?? card.quality);
    final isSeries = card.kind == MediaKind.series;
    final base = t.bodyStyle(s.rem(0.9375), color: t.ink, height: 1.5);
    final streams = _resolvedStreams();

    // Group non-cast crew by duty label for the 信息 column.
    final crewByDuty = <String, List<PersonCredit>>{};
    final crewSeenByDuty = <String, Set<String>>{};
    for (final p in widget.people) {
      if (evIsCastCredit(p) || p.name.trim().isEmpty) continue;
      final duty = evCrewRoleLabel(p.role);
      final seen = crewSeenByDuty.putIfAbsent(duty, () => <String>{});
      if (seen.add(p.id)) {
        crewByDuty.putIfAbsent(duty, () => <PersonCredit>[]).add(p);
      }
    }
    const standardDuties = ['导演', '编剧', '制片', '配乐', '主创'];
    const fallbackDuty = '其他';
    final orderedDuties = <String>[
      for (final d in standardDuties)
        if (crewByDuty.containsKey(d)) d,
      for (final d in crewByDuty.keys)
        if (!standardDuties.contains(d) && d != fallbackDuty) d,
      if (crewByDuty.containsKey(fallbackDuty)) fallbackDuty,
    ];

    // Column 1: 信息 (类型、出品、幕后职务)
    final infoRows = <(String, Widget)>[
      if (detail.genreRefs.isNotEmpty)
        (
          '类型',
          _buildDotSeparatedLinks(
            t,
            s,
            wrapKey: const Key('ev_detail_facts_genres'),
            refs: detail.genreRefs,
            keyPrefix: 'ev_detail_genre_',
            onOpen: widget.onOpenGenre,
          ),
        )
      else if (card.genres.isNotEmpty)
        ('类型', Text(card.genres.join(' · '), style: base)),
      if (detail.studioRefs.isNotEmpty)
        (
          '出品',
          _buildDotSeparatedLinks(
            t,
            s,
            wrapKey: const Key('ev_detail_facts_studios'),
            refs: detail.studioRefs,
            keyPrefix: 'ev_detail_studio_',
            onOpen: widget.onOpenStudio,
          ),
        )
      else if (detail.studios.isNotEmpty)
        ('出品', Text(detail.studios.join(' · '), style: base)),
      for (final duty in orderedDuties)
        (
          duty,
          Wrap(
            key: Key('ev_detail_facts_crew_$duty'),
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: s.rem(0.25),
            children: [
              for (var i = 0; i < crewByDuty[duty]!.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: s.rem(0.45)),
                    child: Text('·', style: t.bodyStyle(s.rem(0.9375), color: t.ink3, height: 1.5)),
                  ),
                _EvFactsTextLink(
                  key: Key('ev_detail_crew_${duty}_${crewByDuty[duty]![i].id}'),
                  label: crewByDuty[duty]![i].name,
                  onTap: widget.onOpenPerson != null ? () => widget.onOpenPerson!(crewByDuty[duty]![i]) : null,
                ),
              ],
            ],
          ),
        ),
    ];

    final videoStreams = streams.where((x) => x.type == MediaStreamType.video).toList();
    final audioStreams = streams.where((x) => x.type == MediaStreamType.audio).toList();
    final subStreams = streams.where((x) => x.type == MediaStreamType.subtitle).toList();

    // Column 2: 语言 (音频、字幕)
    final firstAudio = audioStreams.where((x) => x.isDefault).firstOrNull ?? audioStreams.firstOrNull;
    final String audioValue;
    if (firstAudio != null) {
      final lang = _formatLanguageName(firstAudio.language, title: firstAudio.title);
      final codecSpec = [
        if (firstAudio.codec?.trim().isNotEmpty == true) _normalizeAudioCodec(firstAudio.codec!),
        if (firstAudio.channelLayout?.trim().isNotEmpty == true) firstAudio.channelLayout!.trim(),
      ].join(' ');
      audioValue = [
        if (lang != null && lang.isNotEmpty) lang,
        if (codecSpec.isNotEmpty) codecSpec,
      ].join(' · ');
    } else {
      audioValue = q?.audioLabel?.trim() ?? '';
    }

    final subLangs = <String>[];
    final seenSubLangs = <String>{};
    void addSubLang(String? name) {
      if (name == null || name.isEmpty) return;
      if (seenSubLangs.add(name)) subLangs.add(name);
    }

    if (subStreams.isNotEmpty) {
      for (final st in subStreams) {
        addSubLang(_formatLanguageName(st.language, title: st.title));
      }
    } else {
      final rawEmb = (v != null && v.embeddedSubtitleLanguages.isNotEmpty)
          ? v.embeddedSubtitleLanguages
          : detail.embeddedSubtitleLanguages;
      for (final raw in rawEmb) {
        addSubLang(_formatLanguageName(raw));
      }
      if (subLangs.isEmpty) {
        if (widget.subtitleAvailability?.hasAiChinese == true) {
          addSubLang('AI 中字');
        } else if (widget.subtitleAvailability?.chinese == ChineseSubtitleState.complete) {
          addSubLang('中文');
        }
      }
    }
    final subValue = subLangs.join('、');

    final languageRows = <(String, Widget)>[
      if (audioValue.isNotEmpty) ('音频', Text(audioValue, style: base)),
      if (subValue.isNotEmpty) ('字幕', Text(subValue, style: base)),
    ];

    // Column 3: 规格 (视频、文件、轨道)
    final firstVideo = videoStreams.firstOrNull;
    final videoRes = q?.resolution?.trim().isNotEmpty == true
        ? q!.resolution!.trim()
        : (firstVideo?.height != null ? '${firstVideo!.height}p' : null);
    final videoCodec = firstVideo?.codec?.trim().isNotEmpty == true
        ? firstVideo!.codec!.trim().toUpperCase()
        : (v?.videoCodec?.trim().isNotEmpty == true ? v!.videoCodec!.trim().toUpperCase() : null);
    final videoRange = evNormalizeVideoRange(q?.videoRange, includeSdr: true) ??
        (firstVideo != null ? 'SDR' : null);
    final videoFps = EvDetailMediaInfoSection.formatFrameRate(firstVideo?.frameRate);
    final videoValue = [
      if (videoRes != null && videoRes.isNotEmpty) videoRes,
      if (videoCodec != null && videoCodec.isNotEmpty) videoCodec,
      if (videoRange != null && videoRange.isNotEmpty) videoRange,
      if (videoFps != null && videoFps.isNotEmpty) videoFps,
    ].join(' · ');

    final origin = v?.origin ?? q?.origin;
    final originName = origin == MediaOrigin.direct115
        ? '115 直连'
        : (origin == MediaOrigin.nasLocal ? '本地片库' : null);
    final sizeStr = EvDetailMediaInfoSection.formatSizeBytes(v?.sizeBytes);
    final fileValue = [
      if (sizeStr != null && sizeStr.isNotEmpty) sizeStr,
      if (originName != null && originName.isNotEmpty) originName,
    ].join(' · ');

    final trackSummary = [
      if (videoStreams.isNotEmpty) '${videoStreams.length} 视频',
      if (audioStreams.isNotEmpty) '${audioStreams.length} 音频',
      if (subStreams.isNotEmpty) '${subStreams.length} 字幕',
    ].join(' · ');

    final specRows = <(String, Widget)>[
      if (videoValue.isNotEmpty) ('视频', Text(videoValue, style: base)),
      if (fileValue.isNotEmpty) ('文件', Text(fileValue, style: base)),
      if (streams.isNotEmpty)
        (
          '轨道',
          Align(
            alignment: Alignment.centerLeft,
            child: _EvFactsTracksToggle(
              key: const Key('ev_detail_tracks_toggle'),
              label: trackSummary.isNotEmpty ? trackSummary : '全部 ${streams.length} 条轨道',
              expanded: _tracksExpanded,
              onTap: () => setState(() => _tracksExpanded = !_tracksExpanded),
            ),
          ),
        ),
    ];

    final columns = <(int, Widget)>[
      if (infoRows.isNotEmpty)
        (
          100,
          _buildColumn(
            t,
            s,
            key: const Key('ev_detail_facts_col_info'),
            title: '信息',
            rows: infoRows,
          ),
        ),
      if (languageRows.isNotEmpty)
        (
          115,
          _buildColumn(
            t,
            s,
            key: const Key('ev_detail_facts_col_language'),
            title: '语言',
            rows: languageRows,
          ),
        ),
      if (specRows.isNotEmpty)
        (
          115,
          _buildColumn(
            t,
            s,
            key: const Key('ev_detail_facts_col_spec'),
            title: '规格',
            badge: isSeries ? widget.sampleEpisodeCode : null,
            rows: specRows,
          ),
        ),
    ];

    if (columns.isEmpty && detail.externalLinks.isEmpty) {
      return const SizedBox.shrink();
    }

    final linkKeys = <String, int>{};
    Key externalLinkKey(String displayName) {
      final count = (linkKeys[displayName] ?? 0) + 1;
      linkKeys[displayName] = count;
      return Key(count == 1 ? 'ev_detail_ext_link_$displayName' : 'ev_detail_ext_link_${displayName}_$count');
    }

    final xlinksRule = t.isPaper ? const Color(0xFFE8E6DC) : t.line;

    return Padding(
      key: const Key('ev_detail_facts'),
      padding: EdgeInsets.fromLTRB(s.gutter, s.rem(1.25), s.gutter, s.rem(5.0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (columns.isNotEmpty)
            LayoutBuilder(
              builder: (_, c) {
                final wide = c.maxWidth >= s.rem(48);
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < columns.length; i++) ...[
                        if (i > 0) SizedBox(width: s.rem(3.5)),
                        Expanded(flex: columns[i].$1, child: columns[i].$2),
                      ],
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: s.rem(2.0),
                  children: [for (final col in columns) col.$2],
                );
              },
            ),
          if (detail.externalLinks.isNotEmpty)
            Container(
              margin: EdgeInsets.only(top: columns.isNotEmpty ? s.rem(1.0) : 0),
              padding: EdgeInsets.only(top: s.rem(1.0)),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: xlinksRule, width: 1.0)),
              ),
              child: Wrap(
                key: const Key('ev_detail_facts_external_links'),
                spacing: s.rem(1.75),
                runSpacing: s.rem(0.5),
                children: [
                  for (final link in detail.externalLinks)
                    Builder(
                      builder: (_) {
                        final displayName = evFormatExternalLinkName(link.name);
                        return _EvFactsExternalLink(
                          key: externalLinkKey(displayName),
                          label: displayName,
                          onTap: () => unawaited(_handleOpenExternalUrl(link.url)),
                        );
                      },
                    ),
                ],
              ),
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: EvCurves.out,
            alignment: Alignment.topCenter,
            child: _tracksExpanded
                ? EvDetailMediaInfoSection(
                    detail: md,
                    quality: q,
                    subtitlesEnabled: widget.subtitlesEnabled,
                    subtitleAvailability: widget.subtitleAvailability,
                    activeVersion: v,
                    enableAnimations: widget.enableAnimations,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Plain text link for genre/studio values whose underline grows left-to-right
/// over 250ms on hover/focus (terracotta `#d97757` / `#b5532f` in Paper,
/// current ink in Cinema).
class _EvFactsTextLink extends StatelessWidget {
  const _EvFactsTextLink({
    super.key,
    required this.label,
    this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final isPaper = t.isPaper;

    return EvInteractive(
      label: label,
      onTap: onTap,
      builder: (_, hovered, focused) {
        final hi = hovered || focused;
        final textColor = isPaper && hi ? const Color(0xFFB5532F) : t.ink;
        final lineColor = isPaper ? const Color(0xFFD97757) : t.ink;
        final lineThickness = isPaper ? 1.5 : 1.0;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 1.5),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                curve: EvCurves.soft,
                style: t.bodyStyle(s.rem(0.9375), color: textColor, height: 1.5),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: hi ? 1.0 : 0.0),
                duration: const Duration(milliseconds: 250),
                curve: EvCurves.soft,
                builder: (_, factor, _) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: factor.clamp(0.0, 1.0),
                    child: Container(height: lineThickness, color: lineColor),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Inline tracks expansion button (`1 视频 · 3 音频 · 10 字幕 ⌄`) inside the
/// `规格` column.
class _EvFactsTracksToggle extends StatelessWidget {
  const _EvFactsTracksToggle({
    super.key,
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return EvInteractive(
      label: expanded ? '收起轨道' : label,
      onTap: onTap,
      builder: (_, hovered, focused) {
        final hi = hovered || focused;
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: s.rem(0.35),
          children: [
            Flexible(
              child: Text(
                label,
                style: t.bodyStyle(s.rem(0.9375), color: t.ink, height: 1.5),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: EvCurves.soft,
              transform: Matrix4.translationValues(0, hi && !expanded ? s.rem(0.12) : 0, 0),
              child: AnimatedRotation(
                turns: expanded ? 0.5 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: EvIcon(
                  EvIcons.down,
                  size: s.rem(0.95),
                  color: t.ink.withValues(alpha: hi ? 0.9 : 0.6),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// External provider text link (`IMDb`, `TMDB`, `TVDB`, `Trakt`) with permanent
/// 1px underline, no icon, and synchronized text + underline hover color shift.
class _EvFactsExternalLink extends StatelessWidget {
  const _EvFactsExternalLink({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final isPaper = t.isPaper;

    return EvInteractive(
      label: '$label，在浏览器中打开',
      onTap: onTap,
      builder: (_, hovered, focused) {
        final hi = hovered || focused;
        final textColor = isPaper
            ? (hi ? const Color(0xFFB5532F) : const Color(0xFF5E5D59))
            : (hi ? t.ink : t.ink2);
        final lineColor = isPaper
            ? (hi ? const Color(0xFFD97757) : const Color(0xFFC2C0B6))
            : (hi ? t.ink : t.fg.withValues(alpha: 0.35));

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: EvCurves.soft,
          padding: EdgeInsets.only(bottom: s.rem(0.18)),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: lineColor, width: 1.0)),
          ),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            curve: EvCurves.soft,
            style: t.bodyStyle(s.rem(0.875), color: textColor, height: 1.25),
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        );
      },
    );
  }
}
