import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../kit/phone_widgets.dart';
import 'phone_downloads_page.dart';

/// Pure status enum mirroring `PhoneDownloadStatus` without importing `logic/`.
enum PhoneDownloadEntryStatus {
  queued,
  waitingWifi,
  downloading,
  paused,
  failed,
  complete,
}

/// Pure data record representing one download entry for mapping & previews.
@immutable
class PhoneDownloadEntryRecord {
  const PhoneDownloadEntryRecord({
    required this.itemId,
    required this.title,
    required this.zone,
    required this.status,
    required this.bytes,
    this.totalBytes = 0,
    this.bytesPerSecond,
    this.progress = 0,
    this.error,
    this.shortfallBytes,
    this.seriesId,
    this.seriesTitle,
    this.seasonNumber,
    this.episodeNumber,
    this.posterPath,
    this.thumbPath,
    this.seriesPosterPath,
    this.posterImage,
    this.thumbImage,
    this.card,
    this.subtitleLanguages = const [],
    this.subtitleNotice,
    this.deleteAt,
    this.pendingSync = false,
    this.position = Duration.zero,
  });

  final String itemId;
  final String title;
  final PhoneStorageZone zone;
  final PhoneDownloadEntryStatus status;
  final int bytes;
  final int totalBytes;
  final int? bytesPerSecond;
  final double progress;
  final String? error;
  final int? shortfallBytes;
  final String? seriesId;
  final String? seriesTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? posterPath;
  final String? thumbPath;
  final String? seriesPosterPath;
  final ImageProvider<Object>? posterImage;
  final ImageProvider<Object>? thumbImage;
  final MediaCard? card;
  final List<String> subtitleLanguages;
  final String? subtitleNotice;
  final DateTime? deleteAt;
  final bool pendingSync;
  final Duration position;
}

/// Pure data record representing a completed download group (movie or series).
@immutable
class PhoneDownloadGroupRecord {
  const PhoneDownloadGroupRecord({
    required this.id,
    required this.title,
    required this.entries,
    this.seriesPosterPath,
    this.posterImage,
  });

  final String id;
  final String title;
  final List<PhoneDownloadEntryRecord> entries;
  final String? seriesPosterPath;
  final ImageProvider<Object>? posterImage;

  bool get isSeries => entries.isNotEmpty && entries.first.seriesId != null;
  int get bytes => entries.fold(0, (sum, e) => sum + e.bytes);
  int get episodeCount => entries.length;
  PhoneDownloadEntryRecord? get pending {
    for (final e in entries) {
      if (e.pendingSync) return e;
    }
    return null;
  }
}

/// Abstract port allowing [PhoneDownloadsView] to bind to real `DownloadsLogic`
/// or deterministic fakes in previews and widget tests without importing `logic/`.
abstract class PhoneDownloadsPort implements Listenable {
  int get usedBytes;
  int get limitBytes;
  int get limitMb;
  int? get deviceFreeBytes;
  Map<PhoneStorageZone, int> get zoneBytes;
  List<PhoneDownloadEntryRecord> get active;
  List<PhoneDownloadGroupRecord> get completed;
  bool get offline;
  int get pendingSyncCount;
  int get removeWatchedHours;
  bool get wifiOnly;

  Future<String> download(PlayTarget target);
  Future<String> enqueueWhenWifi(PlayTarget target);
  Future<void> pause(String itemId);
  Future<void> resume(String itemId);
  Future<void> retry(String itemId);
  Future<void> delete(String itemId);
  Future<PlayTarget?> openDownloaded(String itemId);
  Future<void> setRemoveWatchedHours(int hours);
  Future<void> setLimitMb(int mb);
  Future<void> setWifiOnly(bool enabled);
}

const double _bytesPerGb = 1024.0 * 1024.0 * 1024.0;
const double _bytesPerMb = 1024.0 * 1024.0;
const double _bytesPerKb = 1024.0;

double bytesToGb(int bytes) => bytes <= 0 ? 0.0 : bytes / _bytesPerGb;

String formatDownloadBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes >= _bytesPerGb) {
    return '${(bytes / _bytesPerGb).toStringAsFixed(1)} GB';
  }
  if (bytes >= _bytesPerMb) {
    return '${(bytes / _bytesPerMb).toStringAsFixed(0)} MB';
  }
  return '${(bytes / _bytesPerKb).clamp(1, 999).toStringAsFixed(0)} KB';
}

String formatDownloadSpeed(int bytesPerSecond) {
  if (bytesPerSecond <= 0) return '';
  if (bytesPerSecond >= _bytesPerMb) {
    return '${(bytesPerSecond / _bytesPerMb).toStringAsFixed(1)} MB/s';
  }
  return '${(bytesPerSecond / _bytesPerKb).clamp(1, 999).toStringAsFixed(0)} KB/s';
}

String formatStorageLimitLabel(int limitMb) {
  if (limitMb <= 0) return '不限';
  final gb = limitMb / 1024.0;
  if ((gb - gb.roundToDouble()).abs() < 0.05) {
    return '${gb.round()} GB';
  }
  return '${gb.toStringAsFixed(1)} GB';
}

String formatPlaybackPosition(Duration position) {
  final totalSeconds = position.inSeconds < 0 ? 0 : position.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    return '$hours:$mm:$ss';
  }
  return '$minutes:$ss';
}

String _shortLang(String raw) {
  final lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return '';
  if (lower == 'chi' ||
      lower == 'zho' ||
      lower == 'zh' ||
      lower.startsWith('zh-') ||
      lower.startsWith('zh_') ||
      lower.contains('chinese') ||
      lower.contains('中') ||
      lower.contains('简') ||
      lower.contains('繁')) {
    return '中';
  }
  if (lower == 'eng' ||
      lower == 'en' ||
      lower.startsWith('en-') ||
      lower.contains('english') ||
      lower.contains('英')) {
    return '英';
  }
  if (lower == 'jpn' ||
      lower == 'ja' ||
      lower.contains('japanese') ||
      lower.contains('日')) {
    return '日';
  }
  if (lower == 'kor' ||
      lower == 'ko' ||
      lower.contains('korean') ||
      lower.contains('韩')) {
    return '韩';
  }
  return raw.trim();
}

String formatSubtitleLanguages(List<String> languages) {
  final labels = <String>[];
  for (final raw in languages) {
    final label = _shortLang(raw);
    if (label.isNotEmpty && !labels.contains(label)) {
      labels.add(label);
    }
  }
  if (labels.isEmpty) return '';
  return '${labels.join(' / ')}字幕';
}

String? formatDeleteChip(DateTime? deleteAt, {DateTime? now}) {
  if (deleteAt == null) return null;
  final current = (now ?? DateTime.now()).toLocal();
  final target = deleteAt.toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final targetDay = DateTime(target.year, target.month, target.day);
  final diffDays = targetDay.difference(today).inDays;
  if (diffDays <= 0) return '看完 · 今天删';
  if (diffDays == 1) return '看完 · 明天删';
  return '看完 · $diffDays 天后删';
}

String formatActiveTaskTitle(PhoneDownloadEntryRecord entry) {
  final series = entry.seriesTitle;
  if (series != null && series.isNotEmpty) {
    final s = entry.seasonNumber;
    final e = entry.episodeNumber;
    if (s != null && e != null) {
      return '$series · S$s:E$e';
    }
    if (e != null) {
      return '$series · E$e';
    }
    return '$series · ${entry.title}';
  }
  return entry.title;
}

String formatEpisodeRowTitle(PhoneDownloadEntryRecord entry) {
  final s = entry.seasonNumber;
  final e = entry.episodeNumber;
  if (s != null && e != null) {
    return 'S$s:E$e · ${entry.title}';
  }
  if (e != null) {
    return 'E$e · ${entry.title}';
  }
  return entry.title;
}

String formatActiveProgressSubtitle(PhoneDownloadEntryRecord entry) {
  final effectiveBytes = effectiveDownloadEntryBytes(entry);
  final effectiveProgress = effectiveDownloadEntryProgress(entry);
  final prefix = entry.status == PhoneDownloadEntryStatus.paused
      ? '已暂停 · '
      : '';
  final String sizePart;
  if (entry.totalBytes > 0) {
    if (entry.totalBytes >= _bytesPerGb) {
      final got = (effectiveBytes / _bytesPerGb).toStringAsFixed(1);
      final total = (entry.totalBytes / _bytesPerGb).toStringAsFixed(1);
      sizePart = '$got / $total GB';
    } else {
      final got = (effectiveBytes / _bytesPerMb).toStringAsFixed(0);
      final total = (entry.totalBytes / _bytesPerMb).toStringAsFixed(0);
      sizePart = '$got / $total MB';
    }
  } else if (effectiveBytes > 0) {
    sizePart = formatDownloadBytes(effectiveBytes);
  } else if (effectiveProgress > 0) {
    sizePart = '${(effectiveProgress * 100).round()}%';
  } else if (entry.status == PhoneDownloadEntryStatus.paused) {
    return '已暂停';
  } else {
    return '准备下载…';
  }
  final pct = effectiveProgress > 0 ? '${(effectiveProgress * 100).round()}%' : '';
  final speed = entry.status == PhoneDownloadEntryStatus.downloading &&
          (entry.bytesPerSecond ?? 0) > 0
      ? formatDownloadSpeed(entry.bytesPerSecond!)
      : '';
  if (speed.isNotEmpty) {
    return pct.isNotEmpty ? '$prefix$sizePart · $pct · $speed' : '$prefix$sizePart · $speed';
  }
  if (pct.isNotEmpty && entry.totalBytes > 0) {
    return '$prefix$sizePart · $pct';
  }
  return '$prefix$sizePart';
}

/// Computes retained bytes for an entry so paused/recovering tasks never flash 0.0.
int effectiveDownloadEntryBytes(PhoneDownloadEntryRecord entry) {
  if (entry.bytes > 0) return entry.bytes;
  if (entry.totalBytes > 0 && entry.progress > 0) {
    return (entry.totalBytes * entry.progress.clamp(0.0, 1.0)).round();
  }
  return 0;
}

/// Computes effective progress in `[0.0, 1.0]` from progress or retained bytes.
double effectiveDownloadEntryProgress(PhoneDownloadEntryRecord entry) {
  if (entry.progress > 0) return entry.progress.clamp(0.0, 1.0);
  if (entry.totalBytes > 0 && entry.bytes > 0) {
    return (entry.bytes / entry.totalBytes).clamp(0.0, 1.0);
  }
  return 0.0;
}

String formatFailedSubtitle(PhoneDownloadEntryRecord entry) {
  final shortfall = entry.shortfallBytes;
  if (shortfall != null && shortfall > 0) {
    final gb = (shortfall / _bytesPerGb).toStringAsFixed(1);
    return '空间不足 · 差 $gb GB';
  }
  final raw = entry.error?.trim() ?? '';
  return raw.isNotEmpty ? raw : '下载失败';
}

ImageProvider<Object>? _resolveLocalOrArtImage({
  ImageProvider<Object>? explicit,
  List<String?> localPaths = const [],
  List<ArtworkPlan?> plans = const [],
  List<ArtworkRef> fallbackRefs = const [],
}) {
  if (explicit != null) return explicit;
  for (final localPath in localPaths) {
    if (localPath != null && localPath.isNotEmpty) {
      final file = File(localPath);
      if (file.existsSync()) return FileImage(file);
    }
  }
  for (final plan in plans) {
    final resolved = resolveArtworkImage(plan);
    if (resolved != null) return resolved;
  }
  for (final ref in fallbackRefs) {
    return ref.image;
  }
  return null;
}

/// Pure mapper from download records to [PhoneDownloadsState].
PhoneDownloadsState mapPhoneDownloadsState({
  required bool offline,
  required int pendingSyncCount,
  required int usedBytes,
  required int limitMb,
  int? deviceFreeBytes,
  required Map<PhoneStorageZone, int> zoneBytes,
  required List<PhoneDownloadEntryRecord> active,
  required List<PhoneDownloadGroupRecord> completed,
  DateTime? now,
}) {
  const orderedZones = [
    (PhoneStorageZone.tv, '剧集'),
    (PhoneStorageZone.movie, '电影'),
    (PhoneStorageZone.anime, '番剧'),
  ];
  final effectiveZoneBytes = Map<PhoneStorageZone, int>.from(zoneBytes);
  var retainedActiveBytes = 0;
  for (final entry in active) {
    if (entry.status == PhoneDownloadEntryStatus.complete) continue;
    final retained = effectiveDownloadEntryBytes(entry);
    if (retained > 0) {
      retainedActiveBytes += retained;
      effectiveZoneBytes.update(
        entry.zone,
        (v) => v + retained,
        ifAbsent: () => retained,
      );
    }
  }
  final effectiveUsedBytes = usedBytes + retainedActiveBytes;
  final segments = <PhoneStorageSegment>[];
  for (final (zone, label) in orderedZones) {
    final bytes = effectiveZoneBytes[zone] ?? 0;
    if (bytes > 0) {
      segments.add(
        PhoneStorageSegment(
          zone: zone,
          label: label,
          gb: bytesToGb(bytes),
        ),
      );
    }
  }

  int activeTaskRank(PhoneDownloadTaskStatus status) => switch (status) {
    PhoneDownloadTaskStatus.active => 0,
    PhoneDownloadTaskStatus.paused => 1,
    PhoneDownloadTaskStatus.waitingWifi => 2,
    PhoneDownloadTaskStatus.queued => 3,
    PhoneDownloadTaskStatus.failed => 4,
  };

  final activeTasks = <PhoneDownloadTask>[];
  {
    final indexed = <(int, PhoneDownloadTask)>[];
    for (var i = 0; i < active.length; i++) {
      final entry = active[i];
      final status = offline && entry.status != PhoneDownloadEntryStatus.failed
          ? PhoneDownloadTaskStatus.paused : switch (entry.status) {
        PhoneDownloadEntryStatus.queued => PhoneDownloadTaskStatus.queued,
        PhoneDownloadEntryStatus.waitingWifi =>
          PhoneDownloadTaskStatus.waitingWifi,
        PhoneDownloadEntryStatus.paused => PhoneDownloadTaskStatus.paused,
        PhoneDownloadEntryStatus.failed => PhoneDownloadTaskStatus.failed,
        PhoneDownloadEntryStatus.downloading ||
        PhoneDownloadEntryStatus.complete => PhoneDownloadTaskStatus.active,
      };
      final subtitle = switch (status) {
        PhoneDownloadTaskStatus.queued => '排队中',
        PhoneDownloadTaskStatus.waitingWifi => '等 Wi-Fi',
        PhoneDownloadTaskStatus.failed => formatFailedSubtitle(entry),
        PhoneDownloadTaskStatus.paused when offline => '已暂停 · 等网络',
        PhoneDownloadTaskStatus.active ||
        PhoneDownloadTaskStatus.paused => formatActiveProgressSubtitle(entry),
      };
      final entryProgress = effectiveDownloadEntryProgress(entry);
      final entryBytes = effectiveDownloadEntryBytes(entry);
      indexed.add((
        i,
        PhoneDownloadTask(
          id: entry.itemId,
          title: formatActiveTaskTitle(entry),
          status: status,
          subtitle: subtitle,
          progress: status == PhoneDownloadTaskStatus.active ||
                  status == PhoneDownloadTaskStatus.paused ||
                  entryProgress > 0
              ? entryProgress
              : null,
          thumb: _resolveLocalOrArtImage(
            explicit: entry.thumbImage,
            localPaths: [
              entry.thumbPath,
              entry.posterPath,
              entry.seriesPosterPath,
            ],
            plans: [
              entry.card?.art.landscape,
              entry.card?.art.stage,
              entry.card?.art.poster,
            ],
            fallbackRefs: entry.card?.art.backdrops ?? const [],
          ),
          bytes: entryBytes,
        ),
      ));
    }
    indexed.sort((a, b) {
      final cmp = activeTaskRank(a.$2.status).compareTo(
        activeTaskRank(b.$2.status),
      );
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });
    activeTasks.addAll(indexed.map((e) => e.$2));
  }

  final downloaded = <PhoneDownloadedItem>[];
  var watchedCleanupBytes = 0;
  for (final group in completed) {
    if (group.entries.isEmpty) continue;
    for (final ep in group.entries) {
      if (ep.deleteAt != null) {
        watchedCleanupBytes += ep.bytes;
      }
    }
    final first = group.entries.first;
    final poster = _resolveLocalOrArtImage(
      explicit: group.posterImage ?? first.posterImage,
      localPaths: [
        group.seriesPosterPath,
        first.seriesPosterPath,
        first.posterPath,
        first.thumbPath,
      ],
      plans: [
        first.card?.art.landscape,
        first.card?.art.stage,
        first.card?.art.poster,
      ],
      fallbackRefs: first.card?.art.backdrops ?? const [],
    );
    if (group.isSeries) {
      final pending = group.pending;
      final notice = group.entries
          .map((e) => e.subtitleNotice?.trim())
          .where((n) => n != null && n.isNotEmpty)
          .firstOrNull;
      final String subtitle;
      if (offline && pending != null) {
        final code = pending.seasonNumber != null &&
                pending.episodeNumber != null
            ? 'S${pending.seasonNumber}:E${pending.episodeNumber} '
            : pending.episodeNumber != null
                ? 'E${pending.episodeNumber} '
                : '';
        final pendingText =
            '${code}看到 ${formatPlaybackPosition(pending.position)} · 待回写';
        subtitle = notice != null ? '$pendingText\n$notice' : pendingText;
      } else {
        final base = '${group.episodeCount} 集 · ${formatDownloadBytes(group.bytes)}';
        subtitle = notice != null ? '$base · $notice' : base;
      }
      final anyWatchedChip = offline
          ? null
          : group.entries
              .map((e) => formatDeleteChip(e.deleteAt, now: now))
              .where((c) => c != null)
              .firstOrNull;
      final episodes = mapPhoneDownloadedEpisodes(
        group: group,
        offline: offline,
        now: now,
      );
      downloaded.add(
        PhoneDownloadedItem(
          id: group.id,
          title: group.title,
          card: first.card ??
              MediaCard(
                id: group.id,
                kind: MediaKind.series,
                title: group.title,
                art: CardArtwork(poster: ArtworkPlan(fallbackTitle: group.title)),
              ),
          posterImage: poster,
          subtitle: subtitle,
          statusChip: anyWatchedChip,
          isSeries: true,
          bytes: group.bytes,
          episodeCount: group.episodeCount,
          episodes: episodes,
          pendingSync: pending != null,
        ),
      );
    } else {
      final notice = first.subtitleNotice?.trim() ?? '';
      final String subtitle;
      if (offline && first.pendingSync) {
        final pendingText = '看到 ${formatPlaybackPosition(first.position)} · 待回写';
        subtitle = notice.isNotEmpty ? '$pendingText\n$notice' : pendingText;
      } else {
        final subs = formatSubtitleLanguages(first.subtitleLanguages);
        final size = formatDownloadBytes(first.bytes);
        final parts = <String>[
          size,
          if (subs.isNotEmpty) subs,
          if (notice.isNotEmpty) notice,
        ];
        subtitle = parts.join(' · ');
      }
      downloaded.add(
        PhoneDownloadedItem(
          id: first.itemId,
          title: first.title,
          card: first.card ??
              MediaCard(
                id: first.itemId,
                kind: MediaKind.movie,
                title: first.title,
                art: CardArtwork(poster: ArtworkPlan(fallbackTitle: first.title)),
              ),
          posterImage: poster,
          subtitle: subtitle,
          statusChip: offline ? null : formatDeleteChip(first.deleteAt, now: now),
          pendingSync: first.pendingSync,
          isSeries: false,
          bytes: first.bytes,
          episodeCount: 1,
        ),
      );
    }
  }

  final usedGb = bytesToGb(effectiveUsedBytes);
  final String limitLabel;
  final double barCapacityGb;
  if (limitMb > 0) {
    limitLabel = formatStorageLimitLabel(limitMb);
    barCapacityGb = limitMb / 1024.0;
  } else if (deviceFreeBytes != null && deviceFreeBytes > 0) {
    final freeGb = bytesToGb(deviceFreeBytes);
    final freeText = freeGb >= 10
        ? freeGb.round().toString()
        : freeGb.toStringAsFixed(1);
    limitLabel = '手机剩 $freeText GB';
    barCapacityGb = usedGb + freeGb;
  } else {
    limitLabel = '不限';
    barCapacityGb = math.max(usedGb * 4.0, 40.0);
  }

  return PhoneDownloadsState(
    offline: offline,
    pendingSyncCount: pendingSyncCount,
    usedGb: usedGb,
    limitGb: limitMb <= 0 ? 0 : (limitMb / 1024.0).round(),
    limitLabel: limitLabel,
    barCapacityGb: barCapacityGb,
    watchedCleanupBytes: watchedCleanupBytes,
    segments: segments,
    activeTasks: activeTasks,
    downloaded: downloaded,
  );
}

/// Pure mapper for the series downloaded-episodes drill-down page.
List<PhoneDownloadedEpisodeItem> mapPhoneDownloadedEpisodes({
  required PhoneDownloadGroupRecord group,
  required bool offline,
  DateTime? now,
}) {
  return [
    for (final ep in group.entries)
      PhoneDownloadedEpisodeItem(
        id: ep.itemId,
        title: formatEpisodeRowTitle(ep),
        subtitle: () {
          final notice = ep.subtitleNotice?.trim() ?? '';
          if (offline && ep.pendingSync) {
            final pendingText =
                '看到 ${formatPlaybackPosition(ep.position)} · 待回写';
            return notice.isNotEmpty ? '$pendingText\n$notice' : pendingText;
          }
          final size = formatDownloadBytes(ep.bytes);
          final subs = formatSubtitleLanguages(ep.subtitleLanguages);
          final parts = <String>[
            size,
            if (subs.isNotEmpty) subs,
            if (notice.isNotEmpty) notice,
          ];
          return parts.join(' · ');
        }(),
        thumb: _resolveLocalOrArtImage(
          explicit: ep.thumbImage ?? ep.posterImage,
          localPaths: [
            ep.thumbPath,
            ep.posterPath,
            ep.seriesPosterPath,
            group.seriesPosterPath,
          ],
          plans: [
            ep.card?.art.landscape,
            ep.card?.art.stage,
            ep.card?.art.poster,
          ],
          fallbackRefs: ep.card?.art.backdrops ?? const [],
        ),
        statusChip: offline ? null : formatDeleteChip(ep.deleteAt, now: now),
        pendingSync: ep.pendingSync,
        bytes: ep.bytes,
      ),
  ];
}
