import '../../contracts/media.dart';

/// Caption for a real resume position. Missing duration never invents a time.
String resumeCaption(ResumeCard? resume) {
  if (resume == null || resume.position <= Duration.zero) return '';
  final card = resume.card;
  final parts = <String>[];
  if (card.kind == MediaKind.episode) {
    if (card.seasonNumber == 0) {
      if (card.title.isNotEmpty) parts.add(card.title);
    } else {
      final season = card.seasonNumber;
      final episode = card.episodeNumber ?? resume.target.episodeNumber;
      if (season != null && episode != null) {
        parts.add('S$season E$episode');
      }
    }
  }
  final duration = resume.duration ?? card.duration;
  if (duration != null && duration > Duration.zero) {
    final remaining = duration - resume.position;
    if (remaining <= Duration.zero) {
      parts.add('即将看完');
    } else {
      final minutes = (remaining.inSeconds / 60).ceil().clamp(1, 99999);
      final hours = minutes ~/ 60, rest = minutes % 60;
      parts.add(
        hours == 0
            ? '剩 $rest 分钟'
            : rest == 0
            ? '剩 $hours 小时'
            : '剩 $hours 小时 ${rest.toString().padLeft(2, '0')} 分',
      );
    }
  }
  return parts.join(' · ');
}

final class DetailNextUp {
  const DetailNextUp({this.season, this.episode, this.seasonNumber});
  final SeasonSummary? season;
  final EpisodeCard? episode;
  final int? seasonNumber;
}

/// Preserves the detail page's loaded-season lookup and current-season fallback.
DetailNextUp selectDetailNextUp({
  required Iterable<SeasonEpisodes> seasons,
  required String? currentSeasonId,
  String? preferredEpisodeId,
  int? fallbackSeasonNumber,
}) {
  SeasonEpisodes? selected;
  EpisodeCard? episode;
  for (final season in seasons) {
    for (final candidate in season.episodes) {
      if (candidate.card.id == preferredEpisodeId) {
        selected = season;
        episode = candidate;
        break;
      }
    }
    if (episode != null) break;
  }
  if (episode == null) {
    final current = seasons
        .where((s) => s.season.id == currentSeasonId)
        .firstOrNull;
    final episodes = current?.episodes ?? const <EpisodeCard>[];
    episode =
        episodes
            .where(
              (e) =>
                  (e.resumePosition ?? Duration.zero) > Duration.zero &&
                  e.played != true,
            )
            .firstOrNull ??
        episodes.where((e) => e.played != true).firstOrNull ??
        episodes.firstOrNull;
    if (episode != null) {
      // The original getter searches all loaded seasons in insertion order.
      selected = seasons
          .where((s) => s.episodes.any((e) => e.card.id == episode!.card.id))
          .firstOrNull;
    }
  }
  return DetailNextUp(
    season: selected?.season,
    episode: episode,
    seasonNumber: selected == null
        ? fallbackSeasonNumber
        : selected.season.number ??
              episode?.card.seasonNumber ??
              fallbackSeasonNumber,
  );
}

/// Ordered episodes must be complete and already in playback order. A known
/// server result, including null, takes precedence over the local list.
PlayTarget? nextEpisodeTarget({
  required MediaCard current,
  List<MediaCard> orderedEpisodes = const [],
  bool serverNextUpKnown = false,
  MediaCard? serverNextUp,
}) {
  if (current.kind != MediaKind.episode) return null;
  MediaCard? next;
  if (serverNextUpKnown) {
    next = serverNextUp;
  } else {
    final index = orderedEpisodes.indexWhere((e) => e.id == current.id);
    if (index >= 0 && index + 1 < orderedEpisodes.length) {
      next = orderedEpisodes[index + 1];
    }
  }
  if (next == null ||
      next.kind != MediaKind.episode ||
      next.id == current.id ||
      (current.seriesId != null &&
          next.seriesId != null &&
          current.seriesId != next.seriesId)) {
    return null;
  }
  return PlayTarget(
    itemId: next.id,
    seriesId: next.seriesId ?? current.seriesId,
    seasonId: next.seasonId,
    episodeNumber: next.episodeNumber,
  );
}
