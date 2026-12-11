import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../contracts/accounts.dart';
import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_widgets.dart';
import 'phone_home_page.dart';

String _formatRemaining(Duration position, Duration? duration) {
  if (duration == null || duration <= Duration.zero) return '';
  final rem = duration - position;
  final mins = math.max(1, (rem.inSeconds / 60).ceil());
  return '剩 $mins 分';
}

double _progressFraction(Duration position, Duration? duration) {
  if (duration == null || duration <= Duration.zero || position <= Duration.zero) {
    return 0;
  }
  return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
}

String _formatCardMeta(MediaCard card) {
  final parts = <String>[];
  if (card.score != null && card.score! > 0) {
    final s = card.score!;
    final formatted = s == s.roundToDouble() ? s.toInt().toString() : s.toStringAsFixed(1);
    parts.add('★ $formatted');
  }
  if (card.year != null && card.year! > 0) {
    parts.add('${card.year}');
  }
  if (card.genres.isNotEmpty) {
    parts.add(card.genres.take(2).join(' / '));
  }
  return parts.join(' · ');
}

String _formatResumeSubtitle(ResumeCard r) {
  final parts = <String>[];
  final card = r.card;
  final s = card.seasonNumber;
  final e = card.episodeNumber ?? r.target.episodeNumber;
  if (s != null && e != null) {
    parts.add('S$s:E$e');
  } else if (e != null) {
    parts.add('E$e');
  }
  final rem = _formatRemaining(r.position, r.duration ?? card.duration);
  if (rem.isNotEmpty) parts.add(rem);
  return parts.join(' · ');
}

ImageProvider<Object>? _heroBackdrop(MediaCard card, int physicalWidth) {
  if (card.art.backdrops.isNotEmpty) {
    return card.art.backdrops.first.imageForWidth(physicalWidth);
  }
  return resolveArtworkImage(card.art.stage, physicalWidth: physicalWidth) ??
      resolveArtworkImage(card.art.landscape, physicalWidth: physicalWidth);
}

/// Pure mapping from shared home data/status fields to [PhoneHomeState].
PhoneHomeState mapPhoneHomeState({
  required HomeData? home,
  required bool loading,
  required Object? error,
  required bool isConnectionFailure,
  required bool showingError,
  required bool emptyLibraries,
  required AccountSnapshot account,
  required List<ZoneTile> zones,
  required int triedAddressCount,
  int heroIndex = 0,
  double devicePixelRatio = 2.0,
}) {
  final profileId = account.current?.id ?? 'sfw';
  final userName = account.current?.displayName ?? '';
  final serverName = (account.serverName?.trim().isNotEmpty ?? false)
      ? account.serverName!.trim()
      : '服务器';

  if (loading && home == null) {
    return PhoneHomeState(
      loading: true,
      profileId: profileId,
      downloadBadge: 0,
    );
  }

  if (showingError) {
    final title = isConnectionFailure ? '连不上$serverName' : '首页没加载出来';
    final details = isConnectionFailure
        ? '已尝试 $triedAddressCount 个地址'
        : (error is EmbyViewFailure ? error.reason : '$error');
    return PhoneHomeState(
      errorTitle: title,
      errorDetails: details,
      profileId: profileId,
      downloadBadge: 0,
    );
  }

  if (emptyLibraries || home == null) {
    final sub = userName.isNotEmpty
        ? '$serverName · $userName 没有可看的片库'
        : '$serverName 没有可看的片库';
    return PhoneHomeState(
      emptyLibraries: true,
      emptySubtitle: sub,
      profileId: profileId,
      downloadBadge: 0,
    );
  }

  final effectiveZones = zones.isNotEmpty ? zones : home.zones;
  final zoneChips = [
    for (final z in effectiveZones)
      PhoneHomeZoneChip(
        id: z.id,
        label: z.name,
        icon: EvIcons.byKey(z.iconKey),
      ),
  ];

  final backdropWidth = math.max(390, (390 * devicePixelRatio).round());
  final logoWidth = math.max(250, (250 * devicePixelRatio).round());
  final thumbWidth = math.max(200, (200 * devicePixelRatio).round());

  PhoneHomeHero? hero;
  final recs = home.recommendations;
  final clampedHeroIndex = recs.isEmpty ? 0 : heroIndex.clamp(0, recs.length - 1);
  if (recs.isNotEmpty) {
    final rec = recs[clampedHeroIndex];
    final resume = rec.resume;
    final rem = resume != null
        ? _formatRemaining(resume.position, resume.duration ?? rec.card.duration)
        : '';
    final actionLabel = resume != null && resume.position > Duration.zero
        ? (rem.isNotEmpty ? '继续 · $rem' : '继续播放')
        : '播放';
    hero = PhoneHomeHero(
      card: rec.card,
      metaLine: _formatCardMeta(rec.card),
      actionLabel: actionLabel,
      progress: resume != null
          ? _progressFraction(resume.position, resume.duration ?? rec.card.duration)
          : 0,
      backdrop: _heroBackdrop(rec.card, backdropWidth),
      logo: rec.card.art.logo?.imageForWidth(logoWidth),
      inWatchlist: rec.card.favorite == true,
    );
  } else if (home.continueWatching.isNotEmpty) {
    final first = home.continueWatching.first;
    final rem = _formatRemaining(first.position, first.duration ?? first.card.duration);
    hero = PhoneHomeHero(
      card: first.card,
      metaLine: _formatCardMeta(first.card),
      actionLabel: rem.isNotEmpty ? '继续 · $rem' : '继续播放',
      progress: _progressFraction(first.position, first.duration ?? first.card.duration),
      backdrop: _heroBackdrop(first.card, backdropWidth),
      logo: first.card.art.logo?.imageForWidth(logoWidth),
      inWatchlist: first.card.favorite == true,
    );
  }

  final continueItems = [
    for (final r in home.continueWatching)
      PhoneHomeResumeItem(
        card: MediaCard(
          id: r.card.id,
          kind: r.card.kind,
          title: (r.card.seriesName?.isNotEmpty ?? false) ? r.card.seriesName! : r.card.title,
          libraryId: r.card.libraryId,
          year: r.card.year,
          score: r.card.score,
          genres: r.card.genres,
          duration: r.duration ?? r.card.duration,
          art: r.card.art,
          seriesId: r.card.seriesId,
          seriesName: r.card.seriesName,
          seasonId: r.card.seasonId,
          seasonNumber: r.card.seasonNumber,
          episodeNumber: r.card.episodeNumber,
        ),
        subtitle: _formatResumeSubtitle(r),
        progress: _progressFraction(r.position, r.duration ?? r.card.duration),
        thumb: resolveArtworkImage(r.card.art.landscape, physicalWidth: thumbWidth) ??
            resolveArtworkImage(r.card.art.stage, physicalWidth: thumbWidth),
      ),
  ];

  final shelves = <PhoneHomeShelf>[];
  void addShelf(HomeShelf? shelf, String fallbackId, String defaultTitle, EvIconData icon) {
    if (shelf == null || shelf.items.isEmpty) return;
    shelves.add(
      PhoneHomeShelf(
        id: shelf.id.isNotEmpty ? shelf.id : fallbackId,
        title: shelf.title.isNotEmpty ? shelf.title : defaultTitle,
        icon: icon,
        items: shelf.items,
      ),
    );
  }

  addShelf(home.anime, 'anime', '番剧 · 新加入', EvIcons.navAnime);
  addShelf(home.recentMovies, 'movie', '电影 · 新加入', EvIcons.navMovie);
  addShelf(home.series, 'tv', '剧集 · 新加入', EvIcons.navTv);
  addShelf(home.documentaries, 'doc', '纪录片 · 新加入', EvIcons.navDoc);
  addShelf(home.collections, 'box', '合集', EvIcons.navBox);

  return PhoneHomeState(
    profileId: profileId,
    zones: zoneChips,
    hero: hero,
    heroCount: recs.isNotEmpty ? math.min(recs.length, 5) : 1,
    heroIndex: clampedHeroIndex,
    continueWatching: continueItems,
    shelves: shelves,
    downloadBadge: 0,
  );
}
