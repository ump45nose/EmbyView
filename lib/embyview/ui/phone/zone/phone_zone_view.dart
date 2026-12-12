import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../contracts/services.dart';
import '../../../logic/zone/zone_logic.dart';
import '../../icons/ev_icons.dart';
import '../home/phone_home_page.dart';
import '../kit/phone_widgets.dart';

/// Stateful wiring view for a phone zone homepage (`主页` segment of a zone),
/// driven by shared [ZoneLogic].
class PhoneZoneView extends StatefulWidget {
  const PhoneZoneView({
    super.key,
    required this.services,
    required this.zoneId,
    this.onOpenWallQuery,
    this.onOpenDetail,
    this.onOpenCollection,
    this.onPlayTarget,
    this.onOpenSettings,
    this.onOpenUsers,
  });

  final EmbyViewServices services;
  final String zoneId;
  final void Function(WallQuery query, String title, String iconKey, String unit)?
      onOpenWallQuery;
  final ValueChanged<String>? onOpenDetail;
  final ValueChanged<String>? onOpenCollection;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})?
      onPlayTarget;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenUsers;

  @override
  State<PhoneZoneView> createState() => _PhoneZoneViewState();
}

class _PhoneZoneViewState extends State<PhoneZoneView> {
  late ZoneLogic _logic;
  int _heroIndex = 0;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = ZoneLogic(services: widget.services, zoneId: widget.zoneId);
    unawaited(_logic.load());
  }

  @override
  void didUpdateWidget(PhoneZoneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.sessionId != widget.services.sessionId ||
        oldWidget.zoneId != widget.zoneId) {
      _logic.dispose();
      _heroIndex = 0;
      _initLogic();
    }
  }

  @override
  void dispose() {
    _logic.dispose();
    super.dispose();
  }

  void _playHero(ZoneState s) {
    final recs = s.recommendations;
    if (recs.isNotEmpty) {
      final rec = recs[_heroIndex.clamp(0, recs.length - 1)];
      final target = rec.resume?.target ?? PlayTarget(itemId: rec.card.id);
      unawaited(widget.onPlayTarget?.call(target, art: rec.card.art));
      return;
    }
    final cw = s.zone?.continueWatching ?? const <ResumeCard>[];
    if (cw.isNotEmpty) {
      unawaited(widget.onPlayTarget?.call(cw.first.target, art: cw.first.card.art));
    }
  }

  void _openHeroDetail(ZoneState s) {
    final recs = s.recommendations;
    if (recs.isNotEmpty) {
      final rec = recs[_heroIndex.clamp(0, recs.length - 1)];
      widget.onOpenDetail?.call(rec.card.seriesId ?? rec.card.id);
      return;
    }
    final cw = s.zone?.continueWatching ?? const <ResumeCard>[];
    if (cw.isNotEmpty) {
      widget.onOpenDetail?.call(cw.first.card.seriesId ?? cw.first.card.id);
    }
  }

  void _openShelf(ZoneState s, String shelfId) {
    final z = s.zone;
    if (z == null) return;
    final candidates = <HomeShelf>[
      if (z.latest != null) z.latest!,
      if (z.highRated != null) z.highRated!,
      ...z.genres,
    ];
    for (final shelf in candidates) {
      if (shelf.id == shelfId && shelf.more != null) {
        widget.onOpenWallQuery?.call(
          shelf.more!,
          shelf.title,
          z.zone.iconKey,
          z.zone.unit,
        );
        return;
      }
    }
    widget.onOpenWallQuery?.call(z.all, z.zone.name, z.zone.iconKey, z.zone.unit);
  }

  PhoneHomeState _mapZoneState(ZoneState s, double dpr) {
    const profileId = 'sfw';
    final zone = s.zone;
    if (s.loading && zone == null) {
      return PhoneHomeState(loading: true, profileId: profileId, downloadBadge: 0);
    }
    if (s.error != null && zone == null) {
      return PhoneHomeState(
        errorTitle: '分区没加载出来',
        errorDetails: s.error is EmbyViewFailure
            ? (s.error! as EmbyViewFailure).reason
            : '${s.error}',
        profileId: profileId,
        downloadBadge: 0,
      );
    }
    if (zone == null) {
      return PhoneHomeState(
        emptyLibraries: true,
        emptySubtitle: '这个分区暂时没有内容',
        profileId: profileId,
        downloadBadge: 0,
      );
    }

    final heroW = math.max(390, (390 * dpr).round());
    final thumbW = math.max(220, (220 * dpr).round());
    final recs = s.recommendations;

    PhoneHomeHero? hero;
    if (recs.isNotEmpty) {
      final idx = _heroIndex.clamp(0, recs.length - 1);
      final rec = recs[idx];
      final card = rec.card;
      final resume = rec.resume;
      final backdrop = card.art.backdrops.isNotEmpty
          ? card.art.backdrops.first.imageForWidth(heroW)
          : (resolveArtworkImage(card.art.stage, physicalWidth: heroW) ??
              resolveArtworkImage(card.art.landscape, physicalWidth: heroW));
      final metaParts = <String>[
        if (card.score != null && card.score! > 0)
          '★ ${card.score == card.score!.roundToDouble() ? card.score!.toInt() : card.score!.toStringAsFixed(1)}',
        if (card.year != null && card.year! > 0) '${card.year}',
        if (card.genres.isNotEmpty) card.genres.take(2).join(' / '),
      ];
      final dur = resume?.duration ?? card.duration;
      final progress = (resume != null && dur != null && dur > Duration.zero)
          ? (resume.position.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      hero = PhoneHomeHero(
        card: card,
        metaLine: metaParts.join(' · '),
        actionLabel: resume != null ? '继续播放' : '播放',
        backdrop: backdrop,
        logo: card.art.logo?.imageForWidth(math.max(250, (250 * dpr).round())),
        progress: progress,
      );
    }

    final continueItems = [
      for (final r in zone.continueWatching)
        PhoneHomeResumeItem(
          card: r.card,
          subtitle: _resumeSubtitle(r),
          progress: _progressFraction(r.position, r.duration ?? r.card.duration),
          thumb: resolveArtworkImage(r.card.art.landscape, physicalWidth: thumbW) ??
              resolveArtworkImage(r.card.art.stage, physicalWidth: thumbW),
        ),
    ];

    final shelves = <PhoneHomeShelf>[];
    void addShelf(HomeShelf? shelf, EvIconData icon) {
      if (shelf == null || shelf.items.isEmpty) return;
      shelves.add(
        PhoneHomeShelf(
          id: shelf.id,
          title: shelf.title,
          icon: icon,
          items: shelf.items,
        ),
      );
    }

    final zoneIcon = EvIcons.byKey(zone.zone.iconKey);
    addShelf(zone.latest, zoneIcon);
    addShelf(zone.highRated, EvIcons.ratingStar);
    for (final g in zone.genres) {
      addShelf(g, zoneIcon);
    }

    return PhoneHomeState(
      hero: hero,
      heroCount: recs.length,
      heroIndex: recs.isEmpty ? 0 : _heroIndex.clamp(0, recs.length - 1),
      continueWatching: continueItems,
      shelves: shelves,
      profileId: profileId,
      downloadBadge: 0,
    );
  }

  static double _progressFraction(Duration position, Duration? duration) {
    if (duration == null || duration <= Duration.zero || position <= Duration.zero) {
      return 0;
    }
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  static String _resumeSubtitle(ResumeCard r) {
    final parts = <String>[];
    final s = r.card.seasonNumber;
    final e = r.card.episodeNumber ?? r.target.episodeNumber;
    if (s != null && e != null) {
      parts.add('S$s:E$e');
    } else if (e != null) {
      parts.add('E$e');
    }
    final dur = r.duration ?? r.card.duration;
    if (dur != null && dur > Duration.zero) {
      final mins = math.max(1, ((dur - r.position).inSeconds / 60).ceil());
      parts.add('剩 $mins 分');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) {
        final s = _logic.state;
        final pageState = _mapZoneState(s, dpr);
        return PhoneHomePage(
          key: Key('ev_phone_zone_page_${widget.zoneId}'),
          state: pageState,
          activeTabId: widget.zoneId,
          showTopBar: true,
          onPlayHero: () => _playHero(s),
          onTapHero: () => _openHeroDetail(s),
          onSelectHeroIndex: (i) => setState(() => _heroIndex = i),
          onTapResumeItem: (card) =>
              widget.onOpenDetail?.call(card.seriesId ?? card.id),
          onTapShelf: (id) => _openShelf(s, id),
          onTapCard: (card) {
            if (card.kind == MediaKind.collection) {
              widget.onOpenCollection?.call(card.id);
            } else {
              widget.onOpenDetail?.call(card.seriesId ?? card.id);
            }
          },
          onTapUser: widget.onOpenSettings,
          onSwitchUser: widget.onOpenUsers,
          onRetry: () => unawaited(_logic.load()),
        );
      },
    );
  }
}
