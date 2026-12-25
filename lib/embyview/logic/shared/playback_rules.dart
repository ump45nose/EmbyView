import '../../contracts/media.dart';

/// Shared by home and detail. A next episode has an identity even before playback.
bool hasResumeProgress(ResumeCard? resume) =>
    resume != null && resume.position > Duration.zero;

/// 剩余时间的唯一写法，所有端、所有页面都用它，向上取整到分钟。
/// 「即将看完」「剩 9 分钟」「剩 1 小时」「剩 1 小时 05 分」。
String remainingLabel(Duration remaining) {
  if (remaining <= Duration.zero) return '即将看完';
  final minutes = (remaining.inSeconds / 60).ceil().clamp(1, 99999);
  final hours = minutes ~/ 60, rest = minutes % 60;
  if (hours == 0) return '剩 $rest 分钟';
  return rest == 0
      ? '剩 $hours 小时'
      : '剩 $hours 小时 ${rest.toString().padLeft(2, '0')} 分';
}

/// 影片或单集总时长的唯一写法：四舍五入到分钟，只写分钟，如「117 分钟」。
/// 时长未知或为零时返回空，由调用方省略这一项。
String? runtimeLabel(Duration? duration) {
  if (duration == null || duration <= Duration.zero) return null;
  final minutes = (duration.inSeconds / 60).round();
  return '${minutes < 1 ? 1 : minutes} 分钟';
}

/// 单集卡的已看标记优先于服务器仍保留的播放进度。
String episodeCaption(EpisodeCard episode) {
  if (episode.played == true) return '已看';
  final duration = episode.card.duration;
  final position = episode.resumePosition ?? Duration.zero;
  if (position > Duration.zero && duration != null && duration > Duration.zero) {
    return remainingLabel(duration - position);
  }
  return runtimeLabel(duration) ?? '';
}

/// Missing progress or duration never invents a remaining time.
String resumeCaption(ResumeCard? resume) {
  if (resume == null) return '';
  final card = resume.episode ?? resume.card;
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
  if (hasResumeProgress(resume) &&
      duration != null &&
      duration > Duration.zero) {
    parts.add(remainingLabel(duration - resume.position));
  }
  return parts.join(' · ');
}

/// Uses server counts until a refreshed, loaded season supplies newer counts.
/// All completed seasons show the check; only the current partial season counts.
({bool allWatched, String? progressLabel}) seasonWatchProgress(
  SeasonSummary season, {
  bool current = false,
  SeasonEpisodes? loaded,
}) {
  final matching = loaded?.season.id == season.id ? loaded : null;
  final total = matching == null ? season.total : matching.season.total;
  final played = (matching?.playedCount ?? season.playedCount).clamp(
    0,
    total < 0 ? 0 : total,
  );
  final allWatched = total > 0 && played == total;
  return (
    allWatched: allWatched,
    progressLabel: !allWatched && current && total > 0
        ? '$played / $total'
        : null,
  );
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
