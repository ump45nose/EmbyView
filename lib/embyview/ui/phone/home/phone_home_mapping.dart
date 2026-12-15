import 'dart:math' as math;

import '../../../contracts/accounts.dart';
import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_widgets.dart';
import 'phone_home_page.dart';

typedef PhoneHeroDownloadInfo = ({EvDownloadPhase phase, double progress});

double _progressFraction(Duration position, Duration? duration) {
  if (duration == null || duration <= Duration.zero || position <= Duration.zero) {
    return 0;
  }
  return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
}

String? _formatScore(double? score) {
  if (score == null || score <= 0) return null;
  return score == score.roundToDouble()
      ? score.toInt().toString()
      : score.toStringAsFixed(1);
}

String _formatRuntimeShort(Duration d) {
  final mins = math.max(1, (d.inSeconds / 60).round());
  return '$mins 分钟';
}

List<String> _heroMetaItems(MediaCard card) {
  final items = <String>[];
  if (card.year != null && card.year! > 0) {
    items.add('${card.year}');
  }
  if (card.genres.isNotEmpty) {
    items.add(card.genres.take(2).join(' / '));
  }
  if (card.kind == MediaKind.series &&
      card.childCount != null &&
      card.childCount! > 0) {
    items.add('${card.childCount} 季');
  } else if (card.kind == MediaKind.movie &&
      card.duration != null &&
      card.duration! > Duration.zero) {
    items.add(_formatRuntimeShort(card.duration!));
  }
  if (card.rating != null && card.rating!.trim().isNotEmpty) {
    items.add(card.rating!.trim());
  }
  return items;
}

/// Selects the hero item for Home / Zone homepage:
/// - Always picks `continueWatching.first` when available (and enriches metadata
///   from a matching recommendation card if present).
/// - Otherwise picks `recommendations.first` (or [fallbackCard]).
/// Returns the built [PhoneHomeHero] and the deduplicated [continueWatching] list.
({PhoneHomeHero? hero, List<ResumeCard> remainingContinue}) selectPhoneHero({
  required List<ResumeCard> continueWatching,
  required List<HomeRecommendation> recommendations,
  MediaCard? fallbackCard,
  required String Function(ResumeCard?) resumeLineOf,
  required double devicePixelRatio,
  Map<String, bool> favoriteOverrides = const {},
  PhoneHeroDownloadInfo Function(String itemId)? downloadStatusFor,
}) {
  final posterWidth = math.max(390, (390 * devicePixelRatio).round());
  final logoWidth = math.max(260, (260 * devicePixelRatio).round());

  MediaCard? heroCard;
  ResumeCard? heroResume;
  PlayTarget? heroTarget;
  final remaining = <ResumeCard>[];

  if (continueWatching.isNotEmpty) {
    final first = continueWatching.first;
    heroResume = first;
    heroTarget = first.target;
    final matchKey = first.card.seriesId ?? first.card.id;
    final recMatch = recommendations
        .where((r) => (r.card.seriesId ?? r.card.id) == matchKey)
        .firstOrNull;
    heroCard = recMatch?.card ?? first.card;
    for (var i = 1; i < continueWatching.length; i++) {
      final item = continueWatching[i];
      final itemKey = item.card.seriesId ?? item.card.id;
      if (item.card.id == first.card.id || itemKey == matchKey) continue;
      remaining.add(item);
    }
  } else if (recommendations.isNotEmpty) {
    final first = recommendations.first;
    heroCard = first.card;
    heroResume = first.resume;
    heroTarget = first.resume?.target ?? PlayTarget(itemId: first.card.id);
  } else if (fallbackCard != null) {
    heroCard = fallbackCard;
    heroTarget = PlayTarget(itemId: fallbackCard.id);
  }

  if (heroCard == null) {
    return (hero: null, remainingContinue: remaining);
  }

  final displayTitle = (heroCard.seriesName?.isNotEmpty ?? false)
      ? heroCard.seriesName!
      : heroCard.title;
  final favKey = heroCard.seriesId ?? heroCard.id;
  final isFav = favoriteOverrides[favKey] ?? (heroCard.favorite == true);
  final dl = (heroTarget != null ? downloadStatusFor?.call(heroTarget.itemId) : null) ??
      (phase: EvDownloadPhase.idle, progress: 0.0);
  final resumeDur = heroResume?.duration ?? heroCard.duration;
  final progress = heroResume != null
      ? _progressFraction(heroResume.position, resumeDur)
      : 0.0;

  final poster =
      resolvePhoneHeroPoster(heroCard, physicalWidth: posterWidth) ??
      (heroResume != null && !identical(heroResume.card, heroCard)
          ? resolvePhoneHeroPoster(heroResume.card, physicalWidth: posterWidth)
          : null);
  final logo =
      heroCard.art.logo?.imageForWidth(logoWidth) ??
      heroResume?.card.art.logo?.imageForWidth(logoWidth);

  final hero = PhoneHomeHero(
    card: heroCard,
    target: heroTarget,
    title: displayTitle,
    score: _formatScore(heroCard.score),
    metaItems: _heroMetaItems(heroCard),
    overview: (heroCard.overview ?? heroResume?.card.overview ?? '').trim(),
    resumeLine: resumeLineOf(heroResume),
    progress: progress,
    backdrop: poster,
    logo: logo,
    isFavorite: isFav,
    showDownload: heroCard.kind != MediaKind.collection,
    downloadPhase: dl.phase,
    downloadProgress: dl.progress,
  );
  return (hero: hero, remainingContinue: remaining);
}

String _resolvePhoneHomeServerName({
  required AccountSnapshot account,
  LocalPreferences? preferences,
}) {
  final alias = preferences?.serverAliasFor(
    serverId: account.current?.serverId ?? account.profiles.firstOrNull?.serverId,
    serverName: account.serverName,
    serverAddress: account.activeAddress?.url ?? account.serverAddress,
  );
  final cleanAlias = alias?.trim() ?? '';
  final cleanReported = account.serverName?.trim() ?? '';
  final hasExplicitName =
      cleanAlias.isNotEmpty ||
      (cleanReported.isNotEmpty && !isContainerIdServerName(cleanReported));
  if (!hasExplicitName) {
    return '服务器';
  }
  return resolveServerDisplayName(
    alias: alias,
    reportedName: account.serverName,
  );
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
  double devicePixelRatio = 2.0,
  required String Function(ResumeCard?) resumeLineOf,
  LocalPreferences? preferences,
  Map<String, bool> favoriteOverrides = const {},
  PhoneHeroDownloadInfo Function(String itemId)? downloadStatusFor,
  String? toastMessage,
}) {
  final profileId = account.current?.id ?? 'sfw';
  final userName = account.current?.displayName ?? '';
  final serverName = _resolvePhoneHomeServerName(
    account: account,
    preferences: preferences,
  );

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

  final thumbWidth = math.max(200, (200 * devicePixelRatio).round());

  final fallbackCard =
      home.anime?.items.firstOrNull ??
      home.recentMovies?.items.firstOrNull ??
      home.series?.items.firstOrNull ??
      home.documentaries?.items.firstOrNull;

  final selection = selectPhoneHero(
    continueWatching: home.continueWatching,
    recommendations: home.recommendations,
    fallbackCard: fallbackCard,
    resumeLineOf: resumeLineOf,
    devicePixelRatio: devicePixelRatio,
    favoriteOverrides: favoriteOverrides,
    downloadStatusFor: downloadStatusFor,
  );

  final continueItems = [
    for (final r in selection.remainingContinue)
      PhoneHomeResumeItem(
        card: MediaCard(
          id: r.card.id,
          kind: r.card.kind,
          title: (r.card.seriesName?.isNotEmpty ?? false)
              ? r.card.seriesName!
              : r.card.title,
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
        subtitle: resumeLineOf(r),
        progress: _progressFraction(r.position, r.duration ?? r.card.duration),
        thumb:
            resolveArtworkImage(r.card.art.landscape, physicalWidth: thumbWidth) ??
            resolveArtworkImage(r.card.art.stage, physicalWidth: thumbWidth),
      ),
  ];

  final shelves = <PhoneHomeShelf>[];
  void addShelf(
    HomeShelf? shelf,
    String fallbackId,
    String defaultTitle,
    EvIconData icon,
  ) {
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
    hero: selection.hero,
    continueWatching: continueItems,
    shelves: shelves,
    downloadBadge: 0,
    toastMessage: toastMessage,
  );
}
