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

PhoneHomeHero _buildPhoneHero({
  required MediaCard heroCard,
  ResumeCard? heroResume,
  PlayTarget? heroTarget,
  required String Function(ResumeCard?) resumeLineOf,
  required int posterWidth,
  required int thumbWidth,
  required int logoWidth,
  required Map<String, bool> favoriteOverrides,
  PhoneHeroDownloadInfo Function(String itemId)? downloadStatusFor,
}) {
  final displayTitle = (heroCard.seriesName?.isNotEmpty ?? false)
      ? heroCard.seriesName!
      : heroCard.title;
  final favKey = heroCard.seriesId ?? heroCard.id;
  final isFav = favoriteOverrides[favKey] ?? (heroCard.favorite == true);
  final dl =
      (heroTarget != null ? downloadStatusFor?.call(heroTarget.itemId) : null) ??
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
  final fallbackThumb =
      resolveArtworkImage(heroCard.art.landscape, physicalWidth: thumbWidth) ??
      (heroResume != null && !identical(heroResume.card, heroCard)
          ? resolveArtworkImage(
              heroResume.card.art.landscape,
              physicalWidth: thumbWidth,
            )
          : null) ??
      resolveArtworkImage(heroCard.art.stage, physicalWidth: thumbWidth);
  final logo =
      heroCard.art.logo?.imageForWidth(logoWidth) ??
      heroResume?.card.art.logo?.imageForWidth(logoWidth);

  return PhoneHomeHero(
    card: heroCard,
    target: heroTarget,
    title: displayTitle,
    score: _formatScore(heroCard.score),
    metaItems: _heroMetaItems(heroCard),
    overview: (heroCard.overview ?? heroResume?.card.overview ?? '').trim(),
    resumeLine: resumeLineOf(heroResume),
    progress: progress,
    backdrop: poster,
    fallbackThumb: fallbackThumb,
    logo: logo,
    isFavorite: isFav,
    showDownload: heroCard.kind != MediaKind.collection,
    downloadPhase: dl.phase,
    downloadProgress: dl.progress,
  );
}

/// Stable media identity for matching a hero item across refreshes/reorders.
String phoneHeroIdentity(MediaCard card) => card.seriesId ?? card.id;

/// Selects the ordered hero list and active hero for Home / Zone homepage:
/// - When `continueWatching` is non-empty, builds a swipeable hero list from
///   every item in `continueWatching` (enriched with matching recommendation
///   metadata if present).
/// - Otherwise builds heroes from `recommendations` (or [fallbackCard]).
/// Returns the selected [hero], full [heroes] list, clamped [selectedIndex],
/// and deduplicated [remainingContinue] excluding the currently active hero.
///
/// When [selectedHeroId] is provided, the active item is resolved by matching
/// card identity (`card.id` or `card.seriesId ?? card.id`) rather than positional
/// index, so list reorders on refresh preserve the user's selected film.
({
  PhoneHomeHero? hero,
  List<PhoneHomeHero> heroes,
  int selectedIndex,
  List<ResumeCard> remainingContinue,
}) selectPhoneHero({
  required List<ResumeCard> continueWatching,
  required List<HomeRecommendation> recommendations,
  MediaCard? fallbackCard,
  required String Function(ResumeCard?) resumeLineOf,
  required double devicePixelRatio,
  Map<String, bool> favoriteOverrides = const {},
  PhoneHeroDownloadInfo Function(String itemId)? downloadStatusFor,
  int selectedIndex = 0,
  String? selectedHeroId,
}) {
  final posterWidth = math.max(390, (390 * devicePixelRatio).round());
  final thumbWidth = math.max(200, (200 * devicePixelRatio).round());
  final logoWidth = math.max(260, (260 * devicePixelRatio).round());

  final heroes = <PhoneHomeHero>[];
  final remaining = <ResumeCard>[];

  if (continueWatching.isNotEmpty) {
    var clampedIndex = selectedIndex.clamp(0, continueWatching.length - 1);
    if (selectedHeroId != null && selectedHeroId.isNotEmpty) {
      final matched = continueWatching.indexWhere(
        (item) =>
            item.card.id == selectedHeroId ||
            phoneHeroIdentity(item.card) == selectedHeroId,
      );
      clampedIndex = matched >= 0 ? matched : 0;
    }
    for (final item in continueWatching) {
      final matchKey = phoneHeroIdentity(item.card);
      final recMatch = recommendations
          .where((r) => phoneHeroIdentity(r.card) == matchKey)
          .firstOrNull;
      heroes.add(
        _buildPhoneHero(
          heroCard: recMatch?.card ?? item.card,
          heroResume: item,
          heroTarget: item.target,
          resumeLineOf: resumeLineOf,
          posterWidth: posterWidth,
          thumbWidth: thumbWidth,
          logoWidth: logoWidth,
          favoriteOverrides: favoriteOverrides,
          downloadStatusFor: downloadStatusFor,
        ),
      );
    }
    final active = continueWatching[clampedIndex];
    final activeKey = phoneHeroIdentity(active.card);
    for (var i = 0; i < continueWatching.length; i++) {
      if (i == clampedIndex) continue;
      final item = continueWatching[i];
      final itemKey = phoneHeroIdentity(item.card);
      if (item.card.id == active.card.id || itemKey == activeKey) continue;
      remaining.add(item);
    }
    return (
      hero: heroes[clampedIndex],
      heroes: heroes,
      selectedIndex: clampedIndex,
      remainingContinue: remaining,
    );
  } else if (recommendations.isNotEmpty) {
    final capped = recommendations.take(10).toList(growable: false);
    var clampedIndex = selectedIndex.clamp(0, capped.length - 1);
    if (selectedHeroId != null && selectedHeroId.isNotEmpty) {
      final matched = capped.indexWhere(
        (rec) =>
            rec.card.id == selectedHeroId ||
            phoneHeroIdentity(rec.card) == selectedHeroId,
      );
      clampedIndex = matched >= 0 ? matched : 0;
    }
    for (final rec in capped) {
      heroes.add(
        _buildPhoneHero(
          heroCard: rec.card,
          heroResume: rec.resume,
          heroTarget: rec.resume?.target ?? PlayTarget(itemId: rec.card.id),
          resumeLineOf: resumeLineOf,
          posterWidth: posterWidth,
          thumbWidth: thumbWidth,
          logoWidth: logoWidth,
          favoriteOverrides: favoriteOverrides,
          downloadStatusFor: downloadStatusFor,
        ),
      );
    }
    return (
      hero: heroes[clampedIndex],
      heroes: heroes,
      selectedIndex: clampedIndex,
      remainingContinue: remaining,
    );
  } else if (fallbackCard != null) {
    final single = _buildPhoneHero(
      heroCard: fallbackCard,
      heroTarget: PlayTarget(itemId: fallbackCard.id),
      resumeLineOf: resumeLineOf,
      posterWidth: posterWidth,
      thumbWidth: thumbWidth,
      logoWidth: logoWidth,
      favoriteOverrides: favoriteOverrides,
      downloadStatusFor: downloadStatusFor,
    );
    return (
      hero: single,
      heroes: [single],
      selectedIndex: 0,
      remainingContinue: remaining,
    );
  }

  return (
    hero: null,
    heroes: const [],
    selectedIndex: 0,
    remainingContinue: remaining,
  );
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
  int selectedHeroIndex = 0,
  String? selectedHeroId,
  String? toastMessage,
  String? toastActionLabel,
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
    selectedIndex: selectedHeroIndex,
    selectedHeroId: selectedHeroId,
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
    heroes: selection.heroes,
    selectedHeroIndex: selection.selectedIndex,
    continueWatching: continueItems,
    shelves: shelves,
    downloadBadge: 0,
    toastMessage: toastMessage,
    toastActionLabel: toastActionLabel,
  );
}
