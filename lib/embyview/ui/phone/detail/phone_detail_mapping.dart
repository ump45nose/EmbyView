import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../kit/phone_widgets.dart';
import 'phone_detail_page.dart';

String _formatRuntime(Duration d) {
  final totalMin = math.max(1, (d.inSeconds / 60).round());
  return '$totalMin 分钟';
}

double? _progress(Duration? pos, Duration? total) {
  if (pos == null ||
      total == null ||
      pos <= Duration.zero ||
      total <= Duration.zero) {
    return null;
  }
  return (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

String _formatScore(double s) =>
    s == s.roundToDouble() ? s.toInt().toString() : s.toStringAsFixed(1);

String _stripRatingCountryPrefix(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return '';
  final idx = text.lastIndexOf(':');
  if (idx >= 0 && idx + 1 < text.length) {
    final stripped = text.substring(idx + 1).trim();
    if (stripped.isNotEmpty) return stripped;
  }
  return text;
}

MediaQuality? _resolveQualityFromDetail(
  MediaQuality? explicit,
  MediaDetail detail,
  MediaDetail? sampleEpisode,
) {
  if (explicit != null &&
      ((explicit.resolution?.isNotEmpty ?? false) ||
          (explicit.videoRange?.isNotEmpty ?? false) ||
          (explicit.audioLabel?.isNotEmpty ?? false))) {
    return explicit;
  }
  final candidates = <MediaQuality?>[
    detail.card.quality,
    if (detail.versions.isNotEmpty) detail.versions.first.toQuality(),
    sampleEpisode?.card.quality,
    if (sampleEpisode != null && sampleEpisode.versions.isNotEmpty)
      sampleEpisode.versions.first.toQuality(),
  ];
  for (final q in candidates) {
    if (q != null &&
        ((q.resolution?.isNotEmpty ?? false) ||
            (q.videoRange?.isNotEmpty ?? false) ||
            (q.audioLabel?.isNotEmpty ?? false))) {
      return q;
    }
  }
  final streams = detail.streams.isNotEmpty
      ? detail.streams
      : (sampleEpisode?.streams ?? const <MediaStreamDetail>[]);
  if (streams.isEmpty) return explicit ?? detail.card.quality;
  final video = streams
      .where((s) => s.type == MediaStreamType.video)
      .firstOrNull;
  final audio = streams
      .where((s) => s.type == MediaStreamType.audio)
      .firstOrNull;
  String? res;
  if (video != null) {
    final h = video.height ?? 0;
    final w = video.width ?? 0;
    if (w >= 3800 || h >= 2000) {
      res = '4K';
    } else if (w >= 1900 || h >= 1000) {
      res = '1080p';
    } else if (w >= 1200 || h >= 680) {
      res = '720p';
    }
  }
  String? audioLabel;
  if (audio != null) {
    final layout = (audio.channelLayout ?? '').trim();
    final codec = (audio.codec ?? '').trim().toUpperCase();
    if (layout.isNotEmpty && codec.isNotEmpty) {
      audioLabel = '$codec $layout';
    } else if (layout.isNotEmpty) {
      audioLabel = layout;
    } else if ((audio.channels ?? 0) >= 6) {
      audioLabel = codec.isNotEmpty ? '$codec 5.1' : '5.1';
    } else if ((audio.channels ?? 0) == 2) {
      audioLabel = codec.isNotEmpty ? '$codec 2.0' : '2.0';
    }
  }
  if (res == null && audioLabel == null) return explicit ?? detail.card.quality;
  return MediaQuality(resolution: res, audioLabel: audioLabel);
}

String _seasonTabLabel(SeasonSummary s) {
  if (s.number != null && s.number! > 0) {
    return 'S${s.number}';
  }
  if (s.name.trim().isNotEmpty) return s.name.trim();
  return '特别篇';
}

List<PhoneDetailSubtitleOption> _collectSubtitleOptions(
  MediaDetail detail,
  MediaDetail? sampleEpisode,
  PhoneDetailSubtitleMode activeMode,
  int? activeStreamIndex,
) {
  final streams = detail.streams.isNotEmpty
      ? detail.streams
      : (sampleEpisode?.streams ?? const <MediaStreamDetail>[]);
  final subStreams = streams
      .where((s) => s.type == MediaStreamType.subtitle)
      .toList();
  final options = <PhoneDetailSubtitleOption>[
    PhoneDetailSubtitleOption(
      mode: PhoneDetailSubtitleMode.auto,
      chipLabel: '中文',
      label: '自动（默认中文）',
      selected: activeMode == PhoneDetailSubtitleMode.auto,
    ),
  ];
  for (final s in subStreams) {
    final title = (s.title ?? s.embeddedTitle ?? '').trim();
    final lang = (s.language ?? '').trim();
    final label = title.isNotEmpty
        ? title
        : (lang.isNotEmpty ? lang : '字幕 #${s.index}');
    final chipLabel = lang.toLowerCase().contains('zh') ||
            lang.toLowerCase().contains('chi') ||
            label.contains('中')
        ? (label.toUpperCase().contains('AI') ? 'AI 中字' : '中文')
        : (lang.isNotEmpty ? lang.toUpperCase() : label);
    options.add(
      PhoneDetailSubtitleOption(
        mode: PhoneDetailSubtitleMode.track,
        streamIndex: s.index,
        chipLabel: chipLabel,
        label: label,
        selected:
            activeMode == PhoneDetailSubtitleMode.track &&
            activeStreamIndex == s.index,
      ),
    );
  }
  options.add(
    PhoneDetailSubtitleOption(
      mode: PhoneDetailSubtitleMode.off,
      chipLabel: '关闭',
      label: '关闭字幕',
      selected: activeMode == PhoneDetailSubtitleMode.off,
    ),
  );
  return options;
}

List<PhoneDetailInfoRow> _collectInfoRows(
  MediaDetail detail,
  MediaDetail? sampleEpisode,
) {
  final rows = <PhoneDetailInfoRow>[];
  if (detail.card.genres.isNotEmpty) {
    rows.add(
      PhoneDetailInfoRow(
        label: '类型',
        value: detail.card.genres.join(' · '),
      ),
    );
  }
  if (detail.studios.isNotEmpty) {
    rows.add(
      PhoneDetailInfoRow(
        label: '出品',
        value: detail.studios.join(' · '),
      ),
    );
  }
  return rows;
}

List<PhoneDetailInfoRow> _collectLanguageRows(
  MediaDetail detail,
  MediaDetail? sampleEpisode,
) {
  final streams = detail.streams.isNotEmpty
      ? detail.streams
      : (sampleEpisode?.streams ?? const <MediaStreamDetail>[]);
  final audioLabels = <String>[];
  final subLabels = <String>[];
  for (final s in streams) {
    if (s.type == MediaStreamType.audio) {
      final parts = [
        if ((s.language ?? '').trim().isNotEmpty) s.language!.trim(),
        if ((s.codec ?? '').trim().isNotEmpty) s.codec!.trim().toUpperCase(),
        if ((s.channelLayout ?? '').trim().isNotEmpty) s.channelLayout!.trim(),
      ];
      final text = (s.title ?? '').trim().isNotEmpty
          ? s.title!.trim()
          : parts.join(' · ');
      if (text.isNotEmpty && !audioLabels.contains(text)) {
        audioLabels.add(text);
      }
    } else if (s.type == MediaStreamType.subtitle) {
      final text = (s.title ?? s.language ?? '').trim();
      if (text.isNotEmpty && !subLabels.contains(text)) {
        subLabels.add(text);
      }
    }
  }
  if (subLabels.isEmpty && detail.embeddedSubtitleLanguages.isNotEmpty) {
    subLabels.addAll(detail.embeddedSubtitleLanguages);
  }
  final rows = <PhoneDetailInfoRow>[];
  if (audioLabels.isNotEmpty) {
    rows.add(PhoneDetailInfoRow(label: '音频', value: audioLabels.take(4).join('、')));
  }
  if (subLabels.isNotEmpty) {
    rows.add(PhoneDetailInfoRow(label: '字幕', value: subLabels.take(6).join('、')));
  }
  return rows;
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
  PhoneDetailSubtitleMode subtitleMode = PhoneDetailSubtitleMode.auto,
  int? subtitleStreamIndex,
  MediaDetail? sampleEpisodeDetail,
  List<MediaCard> similar = const [],
  String? resumeLine,
  String Function(EpisodeCard)? episodeResumeLineOf,
  ({bool allWatched, String? progressLabel}) Function(SeasonSummary)?
      seasonProgressOf,
  String? actionError,
  String? nextUpEpisodeId,
  Duration? nextUpDuration,
  Map<String, PhoneDetailDownloadStatus> downloadStatuses = const {},
  EvDownloadPhase? primaryDownloadPhase,
  double primaryDownloadProgress = 0.0,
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
  final posterWidth = math.max(390, (390 * devicePixelRatio).round());
  final logoWidth = math.max(240, (240 * devicePixelRatio).round());
  final stillWidth = math.max(264, (264 * devicePixelRatio).round());
  final castWidth = math.max(84, (84 * devicePixelRatio).round());

  // Full-bleed vertical poster background (fallback to stage / backdrop / landscape).
  final backdrop = resolvePhoneHeroPoster(card, physicalWidth: posterWidth);
  final logo = card.art.logo?.imageForWidth(logoWidth);

  final scoreText = (card.score != null && card.score! > 0)
      ? _formatScore(card.score!)
      : null;

  final metaParts = <String>[];
  if (card.year != null && card.year! > 0) {
    metaParts.add('${card.year}');
  }
  if (card.genres.isNotEmpty) {
    metaParts.add(card.genres.take(3).join(' / '));
  }
  if (isSeries) {
    final epTotal = detail.episodeCount ??
        seasons.fold<int>(0, (sum, s) => sum + s.total);
    if (seasons.isNotEmpty && epTotal > 0) {
      metaParts.add('${seasons.length} 季 · $epTotal 集');
    } else if (seasons.isNotEmpty) {
      metaParts.add('${seasons.length} 季');
    }
  } else {
    if (card.duration != null && card.duration! > Duration.zero) {
      metaParts.add(formatPhoneRuntime(card.duration!));
    }
    final movieRem = (resumeLine ?? '').trim();
    if (movieRem.isNotEmpty) {
      metaParts.add(movieRem);
    }
  }

  final techTags = <String>[];
  final q = _resolveQualityFromDetail(quality, detail, sampleEpisodeDetail);
  if (q != null) {
    if (q.resolution != null && q.resolution!.isNotEmpty) {
      techTags.add(q.resolution!);
    }
    if (q.videoRange != null && q.videoRange!.isNotEmpty) {
      techTags.add(q.videoRange!);
    }
    if (q.audioLabel != null && q.audioLabel!.isNotEmpty) {
      techTags.add(q.audioLabel!);
    }
  }

  final resume = detail.resume;
  final primaryProgress =
      (resume != null && resume.position > Duration.zero)
          ? (_progress(
                resume.position,
                resume.duration ?? nextUpDuration ?? card.duration,
              ) ??
              0.0)
          : 0.0;
  final effectiveResumeLine = isSeries ? (resumeLine ?? '').trim() : '';

  // Resolve primary download phase (movie or next-up episode).
  final primaryDlKey = isSeries
      ? (nextUpEpisodeId ?? detail.resume?.target.itemId ?? detail.playTarget?.itemId ?? card.id)
      : card.id;
  final primaryDlStatus = downloadStatuses[primaryDlKey];
  final resolvedDlPhase = primaryDownloadPhase ??
      switch (primaryDlStatus?.state) {
        PhoneEpisodeDownloadState.downloaded => EvDownloadPhase.downloaded,
        PhoneEpisodeDownloadState.downloading ||
        PhoneEpisodeDownloadState.queued ||
        PhoneEpisodeDownloadState.paused ||
        PhoneEpisodeDownloadState.waitingWifi => EvDownloadPhase.downloading,
        PhoneEpisodeDownloadState.failed ||
        PhoneEpisodeDownloadState.none ||
        null => EvDownloadPhase.idle,
      };
  final resolvedDlProgress = primaryDownloadPhase != null
      ? primaryDownloadProgress
      : ((primaryDlStatus?.percent ?? 0) / 100.0).clamp(0.0, 1.0);

  final safeSeasonIdx =
      seasons.isEmpty ? 0 : seasonIndex.clamp(0, seasons.length - 1);
  final mappedSeasons = [
    for (final s in seasons)
      () {
        final prog = seasonProgressOf?.call(s);
        return PhoneDetailSeason(
          id: s.id,
          label: _seasonTabLabel(s),
          completed: prog?.allWatched ?? false,
          progressText: prog?.progressLabel,
        );
      }(),
  ];

  final currentSeasonId = seasons.isEmpty ? null : seasons[safeSeasonIdx].id;
  final currentEps = currentSeasonId == null
      ? const <EpisodeCard>[]
      : (episodesBySeason[currentSeasonId]?.episodes ?? const <EpisodeCard>[]);

  var nextUpIndexInSeason = -1;
  final mappedEpisodes = <PhoneDetailEpisode>[];
  for (var i = 0; i < currentEps.length; i++) {
    final ep = currentEps[i];
    final epNum = ep.episodeNumber ?? (i + 1);
    final isCurrent = nextUpEpisodeId != null && ep.card.id == nextUpEpisodeId;
    if (isCurrent) nextUpIndexInSeason = i;
    final epPlayed = ep.played == true;
    final epResumePos =
        (ep.resumePosition != null && ep.resumePosition! > Duration.zero)
            ? ep.resumePosition
            : null;
    final epDur =
        (ep.card.duration != null && ep.card.duration! > Duration.zero)
            ? ep.card.duration
            : null;
    final epProg = epPlayed ? null : _progress(epResumePos, epDur);
    String epMeta;
    if (epPlayed) {
      epMeta = '已看';
    } else if (epResumePos != null) {
      final sharedLine = (episodeResumeLineOf?.call(ep) ?? '').trim();
      epMeta = sharedLine.isNotEmpty
          ? sharedLine
          : (epDur != null ? _formatRuntime(epDur) : '');
    } else if (epDur != null) {
      epMeta = _formatRuntime(epDur);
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
        still:
            resolveArtworkImage(ep.still, physicalWidth: stillWidth) ??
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
    for (final p in people.take(16))
      PhoneDetailCastMember(
        id: p.id,
        name: p.name,
        role: p.character?.isNotEmpty == true ? p.character! : evLocalizePersonRole(p.role),
        portrait: p.avatar?.imageForWidth(castWidth),
      ),
  ];

  final coll = detail.collection;
  final collItems = (coll != null && coll.items.isNotEmpty)
      ? coll.items
      : detail.collectionItems;

  return PhoneDetailState(
    card: card,
    backdrop: backdrop,
    logo: logo,
    tagline: (detail.tagline ?? '').trim(),
    score: scoreText,
    metaLine: [
      if (scoreText != null) '★ $scoreText',
      ...metaParts,
    ].join(' · '),
    metaItems: metaParts,
    contentRating: _stripRatingCountryPrefix(card.rating),
    techTags: techTags,
    resumeLine: effectiveResumeLine,
    primaryProgress: primaryProgress,
    favorite: favorite,
    played: played,
    downloadPhase: resolvedDlPhase,
    downloadProgress: resolvedDlProgress,
    subtitleChipLabel: subtitleChipLabel,
    subtitleOptions: _collectSubtitleOptions(
      detail,
      sampleEpisodeDetail,
      subtitleMode,
      subtitleStreamIndex,
    ),
    overview: (card.overview ?? '').trim(),
    seasons: mappedSeasons,
    selectedSeasonIndex: safeSeasonIdx,
    nextUpIndexInSeason: nextUpIndexInSeason,
    loadingEpisodes: loadingEpisodes,
    episodes: mappedEpisodes,
    collection: coll,
    collectionItems: collItems,
    similar: similar,
    cast: mappedCast,
    infoRows: _collectInfoRows(detail, sampleEpisodeDetail),
    languageRows: _collectLanguageRows(detail, sampleEpisodeDetail),
    actionError: actionError,
    downloadBadge: downloadBadge,
  );
}
