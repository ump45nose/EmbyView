import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_widgets.dart';
import 'phone_detail_page.dart';

String _formatRuntime(Duration d) {
  final totalMin = math.max(1, (d.inSeconds / 60).round());
  final h = totalMin ~/ 60;
  final m = totalMin % 60;
  if (h > 0 && m > 0) return '$h 时 $m 分';
  if (h > 0) return '$h 小时';
  return '$m 分钟';
}

String _formatRemainingMin(Duration pos, Duration? total) {
  if (total == null || total <= Duration.zero) return '';
  final rem = total - pos;
  final mins = math.max(1, (rem.inSeconds / 60).ceil());
  return '剩 $mins 分';
}

double? _progress(Duration? pos, Duration? total) {
  if (pos == null || total == null || pos <= Duration.zero || total <= Duration.zero) {
    return null;
  }
  return (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

typedef PhoneDetailDownloadStatus = ({
  PhoneEpisodeDownloadState state,
  int percent,
  bool waitingWifi,
});

/// Pure mapping from shared detail data/status fields to [PhoneDetailState].
PhoneDetailState mapPhoneDetailState({
  required MediaDetail? detail,
  required bool loading,
  required Object? error,
  required List<PersonCredit> people,
  required MediaQuality? quality,
  required List<SeasonSummary> seasons,
  required int seasonIndex,
  required Map<String, SeasonEpisodes> episodesBySeason,
  required bool loadingEpisodes,
  required bool favorite,
  required bool played,
  String subtitleChipLabel = '中文',
  String? actionError,
  String? nextUpEpisodeId,
  int? nextUpSeasonNumber,
  int? nextUpEpisodeNumber,
  Duration? nextUpResumePosition,
  Duration? nextUpDuration,
  Map<String, PhoneDetailDownloadStatus> downloadStatuses = const {},
  int downloadBadge = 0,
  double devicePixelRatio = 2.0,
}) {
  if (loading && detail == null) {
    return const PhoneDetailState(loading: true, downloadBadge: 0);
  }
  if (error != null && detail == null) {
    return PhoneDetailState(
      errorTitle: '详情没加载出来',
      errorDetails: error is EmbyViewFailure ? error.reason : '$error',
      downloadBadge: 0,
    );
  }
  if (detail == null) {
    return const PhoneDetailState(
      errorTitle: '详情没加载出来',
      errorDetails: '未找到影片信息',
      downloadBadge: 0,
    );
  }

  final card = detail.card;
  final isSeries = card.kind == MediaKind.series;
  final backdropWidth = math.max(390, (390 * devicePixelRatio).round());
  final logoWidth = math.max(200, (200 * devicePixelRatio).round());
  final stillWidth = math.max(144, (144 * devicePixelRatio).round());
  final castWidth = math.max(76, (76 * devicePixelRatio).round());

  final backdrop = card.art.backdrops.isNotEmpty
      ? card.art.backdrops.first.imageForWidth(backdropWidth)
      : resolveArtworkImage(card.art.stage, physicalWidth: backdropWidth) ??
          resolveArtworkImage(card.art.landscape, physicalWidth: backdropWidth);
  final logo = card.art.logo?.imageForWidth(logoWidth);

  final metaParts = <String>[];
  if (card.score != null && card.score! > 0) {
    final s = card.score!;
    final formatted = s == s.roundToDouble() ? s.toInt().toString() : s.toStringAsFixed(1);
    metaParts.add('★ $formatted');
  }
  if (card.year != null && card.year! > 0) {
    metaParts.add('${card.year}');
  }
  if (card.genres.isNotEmpty) {
    metaParts.add(card.genres.take(2).join(' / '));
  }
  if (isSeries && seasons.isNotEmpty) {
    metaParts.add('${seasons.length} 季');
  } else if (!isSeries && card.duration != null && card.duration! > Duration.zero) {
    metaParts.add(_formatRuntime(card.duration!));
  }
  if (card.rating != null && card.rating!.isNotEmpty) {
    metaParts.add(card.rating!);
  }

  final techTags = <String>[];
  final q = quality ?? card.quality;
  if (q != null) {
    if (q.resolution != null && q.resolution!.isNotEmpty) techTags.add(q.resolution!);
    if (q.videoRange != null && q.videoRange!.isNotEmpty) techTags.add(q.videoRange!);
    if (q.audioLabel != null && q.audioLabel!.isNotEmpty) techTags.add(q.audioLabel!);
  }

  String primaryLabel;
  double? primaryProgress;
  if (isSeries) {
    final sn = nextUpSeasonNumber;
    final en = nextUpEpisodeNumber;
    final pos = nextUpResumePosition ?? detail.resume?.position;
    final dur = nextUpDuration ?? detail.resume?.duration;
    primaryProgress = _progress(pos, dur);
    final rem = (pos != null && pos > Duration.zero) ? _formatRemainingMin(pos, dur) : '';
    if (sn != null && en != null) {
      primaryLabel = rem.isNotEmpty ? '第 $sn 季第 $en 集 · $rem' : '第 $sn 季第 $en 集';
    } else if (en != null) {
      primaryLabel = rem.isNotEmpty ? '第 $en 集 · $rem' : '第 $en 集';
    } else {
      primaryLabel = '开始播放';
    }
  } else {
    final resume = detail.resume;
    if (resume != null && resume.position > Duration.zero) {
      final rem = _formatRemainingMin(resume.position, resume.duration ?? card.duration);
      primaryLabel = rem.isNotEmpty ? '继续 · $rem' : '继续播放';
      primaryProgress = _progress(resume.position, resume.duration ?? card.duration);
    } else {
      primaryLabel = '播放';
    }
  }

  final movieDl = !isSeries ? downloadStatuses[card.id] : null;
  final actions = <PhoneDetailAction>[
    PhoneDetailAction(
      id: 'watchlist',
      icon: favorite ? EvIcons.check : EvIcons.plus,
      label: favorite ? '已在片单' : '片单',
    ),
    PhoneDetailAction(
      id: 'played',
      icon: EvIcons.check,
      label: '已看',
      highlightedSuccess: played,
    ),
    if (!isSeries)
      switch (movieDl?.state) {
        PhoneEpisodeDownloadState.downloaded => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.ok,
            label: '已下载',
            highlightedSuccess: true,
          ),
        PhoneEpisodeDownloadState.waitingWifi => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.wifi,
            label: '等 Wi-Fi',
          ),
        PhoneEpisodeDownloadState.paused => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.play,
            label: '已暂停',
          ),
        PhoneEpisodeDownloadState.queued => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.clock,
            label: '排队中',
          ),
        PhoneEpisodeDownloadState.downloading => PhoneDetailAction(
            id: 'download',
            icon: EvIcons.download,
            label: '下载中 ${movieDl!.percent}%',
          ),
        PhoneEpisodeDownloadState.failed => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.refresh,
            label: '重试下载',
          ),
        PhoneEpisodeDownloadState.none || null => const PhoneDetailAction(
            id: 'download',
            icon: EvIcons.download,
            label: '下载',
          ),
      },
    PhoneDetailAction(
      id: 'subtitle',
      icon: EvIcons.cc,
      label: subtitleChipLabel,
    ),
  ];

  final safeSeasonIdx = seasons.isEmpty ? 0 : seasonIndex.clamp(0, seasons.length - 1);
  final mappedSeasons = <PhoneDetailSeason>[];
  for (final s in seasons) {
    final loaded = episodesBySeason[s.id];
    final total = s.total > 0 ? s.total : (loaded?.episodes.length ?? 0);
    final done = loaded?.playedCount ?? 0;
    final completed = total > 0 && done >= total;
    mappedSeasons.add(
      PhoneDetailSeason(
        id: s.id,
        label: s.name.isNotEmpty ? s.name : (s.number != null ? '第 ${s.number} 季' : '特别篇'),
        completed: completed,
        progressText: (!completed && done > 0 && total > 0) ? '$done / $total' : null,
      ),
    );
  }

  final currentSeasonId = seasons.isEmpty ? null : seasons[safeSeasonIdx].id;
  final currentEps = currentSeasonId == null
      ? const <EpisodeCard>[]
      : (episodesBySeason[currentSeasonId]?.episodes ?? const <EpisodeCard>[]);

  final mappedEpisodes = <PhoneDetailEpisode>[];
  for (var i = 0; i < currentEps.length; i++) {
    final ep = currentEps[i];
    final epNum = ep.episodeNumber ?? (i + 1);
    final isCurrent = nextUpEpisodeId != null && ep.card.id == nextUpEpisodeId;
    final epPlayed = ep.played == true;
    final epProg = epPlayed ? null : _progress(ep.resumePosition, ep.card.duration);
    String epMeta;
    if (epPlayed) {
      epMeta = '已看';
    } else if (ep.resumePosition != null && ep.resumePosition! > Duration.zero) {
      final rem = _formatRemainingMin(ep.resumePosition!, ep.card.duration);
      epMeta = rem.isNotEmpty ? rem : '继续播放';
    } else if (ep.card.duration != null && ep.card.duration! > Duration.zero) {
      epMeta = _formatRuntime(ep.card.duration!);
    } else {
      epMeta = '';
    }
    final epDl = downloadStatuses[ep.card.id];
    mappedEpisodes.add(
      PhoneDetailEpisode(
        id: ep.card.id,
        number: epNum,
        title: ep.card.title,
        meta: epMeta,
        still: resolveArtworkImage(ep.still, physicalWidth: stillWidth) ??
            resolveArtworkImage(ep.card.art.landscape, physicalWidth: stillWidth),
        played: epPlayed,
        isCurrent: isCurrent,
        progress: epProg,
        downloadState: epDl?.state ?? PhoneEpisodeDownloadState.none,
        downloadPercent: epDl?.percent ?? 0,
      ),
    );
  }

  final mappedCast = [
    for (final p in people.take(12))
      PhoneDetailCastMember(
        id: p.id,
        name: p.name,
        role: p.character?.isNotEmpty == true ? p.character! : p.role,
        portrait: p.avatar?.imageForWidth(castWidth),
      ),
  ];

  return PhoneDetailState(
    card: card,
    backdrop: backdrop,
    logo: logo,
    metaLine: metaParts.join(' · '),
    techTags: techTags,
    primaryLabel: primaryLabel,
    primaryProgress: primaryProgress,
    actions: actions,
    overview: card.overview ?? '',
    seasons: mappedSeasons,
    selectedSeasonIndex: safeSeasonIdx,
    loadingEpisodes: loadingEpisodes,
    episodes: mappedEpisodes,
    cast: mappedCast,
    actionError: actionError,
    downloadBadge: downloadBadge,
  );
}
