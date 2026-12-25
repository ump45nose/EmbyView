import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/components/ev_download_button.dart';

/// Read-only state and action port for desktop / big-screen downloads UI.
///
/// Wraps [DownloadsLogic] in production and allows pure in-memory fakes in
/// unit tests and `EV_SNAPSHOT` captures without touching real preferences or
/// disk downloads.
abstract class EvDownloadsPort implements Listenable {
  int get usedBytes;
  int get limitBytes;
  int get limitMb;
  Map<DownloadCategory, int> get categoryBytes;
  List<PhoneDownloadedEntry> get active;
  List<PhoneDownloadGroup> get completed;
  bool get offline;
  int get pendingSyncCount;
  int get removeWatchedHours;
  bool get supportsWifiOnly;
  bool get hasActiveTransfer;
  double get activeProgress;
  int get watchedBytes;

  PhoneDownloadedEntry? statusFor(String itemId);
  Future<DownloadResult> download(PlayTarget target);
  Future<void> pause(String itemId);
  Future<void> resume(String itemId);
  Future<void> retry(String itemId);
  Future<void> delete(String itemId);
  Future<int> clearWatched();
  Future<PlayTarget?> openDownloaded(String itemId);
}

/// Optional test / snapshot override for [evCurrentDownloadsPort].
@visibleForTesting
EvDownloadsPort? evDownloadsPortOverride;

EvDownloadsLogicPort? _cachedAdapter;
DownloadsLogic? _cachedLogic;

/// Returns the active desktop downloads port (override or [DownloadsLogic.current]).
EvDownloadsPort? evCurrentDownloadsPort() {
  final override = evDownloadsPortOverride;
  if (override != null) return override;
  final logic = DownloadsLogic.current;
  if (logic == null) {
    _cachedAdapter = null;
    _cachedLogic = null;
    return null;
  }
  if (!identical(_cachedLogic, logic)) {
    _cachedLogic = logic;
    _cachedAdapter = EvDownloadsLogicPort(logic);
  }
  return _cachedAdapter;
}

/// Production adapter backed directly by [DownloadsLogic].
class EvDownloadsLogicPort implements EvDownloadsPort {
  EvDownloadsLogicPort(this.logic);

  final DownloadsLogic logic;

  @override
  void addListener(VoidCallback listener) => logic.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => logic.removeListener(listener);

  @override
  int get usedBytes => logic.usedBytes;

  @override
  int get limitBytes => logic.limitBytes;

  @override
  int get limitMb => logic.limitMb;

  @override
  Map<DownloadCategory, int> get categoryBytes => logic.categoryBytes;

  @override
  List<PhoneDownloadedEntry> get active => logic.active;

  @override
  List<PhoneDownloadGroup> get completed => logic.completed;

  @override
  bool get offline => logic.offline;

  @override
  int get pendingSyncCount => logic.pendingSyncCount;

  @override
  int get removeWatchedHours => logic.removeWatchedHours;

  @override
  bool get supportsWifiOnly => logic.supportsWifiOnly;

  @override
  bool get hasActiveTransfer => logic.hasActiveTransfer;

  @override
  double get activeProgress => logic.activeProgress;

  @override
  int get watchedBytes => logic.watchedBytes;

  @override
  PhoneDownloadedEntry? statusFor(String itemId) => logic.statusFor(itemId);

  @override
  Future<DownloadResult> download(PlayTarget target) => logic.download(target);

  @override
  Future<void> pause(String itemId) => logic.pause(itemId);

  @override
  Future<void> resume(String itemId) => logic.resume(itemId);

  @override
  Future<void> retry(String itemId) => logic.retry(itemId);

  @override
  Future<void> delete(String itemId) => logic.delete(itemId);

  @override
  Future<int> clearWatched() => logic.clearWatched();

  @override
  Future<PlayTarget?> openDownloaded(String itemId) =>
      logic.openDownloaded(itemId);
}

const double _bytesPerGb = 1024.0 * 1024.0 * 1024.0;
const double _bytesPerMb = 1024.0 * 1024.0;
const double _bytesPerKb = 1024.0;

EvDownloadPhase evDownloadPhaseFor(PhoneDownloadedEntry? entry) {
  return switch (entry?.status) {
    PhoneDownloadStatus.complete => EvDownloadPhase.downloaded,
    PhoneDownloadStatus.downloading ||
    PhoneDownloadStatus.queued ||
    PhoneDownloadStatus.waitingWifi => EvDownloadPhase.downloading,
    _ => EvDownloadPhase.idle,
  };
}

String? evDownloadSizeLabel(PhoneDownloadedEntry? entry) {
  if (entry == null) return null;
  final bytes = entry.bytes > 0 ? entry.bytes : entry.totalBytes;
  if (bytes <= 0) return null;
  return evFormatDownloadBytes(bytes);
}

String evFormatDownloadBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes >= _bytesPerGb) {
    return '${(bytes / _bytesPerGb).toStringAsFixed(1)} GB';
  }
  if (bytes >= _bytesPerMb) {
    return '${math.max(1, (bytes / _bytesPerMb).round())} MB';
  }
  return '${math.max(1, (bytes / _bytesPerKb).round())} KB';
}

String evFormatDownloadGbNumber(int bytes) {
  if (bytes <= 0) return '0.0';
  return (bytes / _bytesPerGb).toStringAsFixed(1);
}

String evFormatStorageLimit(int limitMb) {
  if (limitMb <= 0) return '不限';
  final gb = limitMb / 1024.0;
  if ((gb - gb.roundToDouble()).abs() < 0.05) {
    return '${gb.round()} GB';
  }
  return '${gb.toStringAsFixed(1)} GB';
}

String evFormatDownloadSpeed(int bytesPerSecond) {
  if (bytesPerSecond <= 0) return '';
  if (bytesPerSecond >= _bytesPerMb) {
    final mbps = bytesPerSecond / _bytesPerMb;
    return mbps >= 10
        ? '${mbps.round()} MB/s'
        : '${mbps.toStringAsFixed(1)} MB/s';
  }
  return '${math.max(1, (bytesPerSecond / _bytesPerKb).round())} KB/s';
}

String evEpisodeCode(PhoneDownloadedEntry entry) {
  final s = entry.seasonNumber;
  final e = entry.episodeNumber;
  if (s != null && e != null) return 'S${s}E$e';
  if (e != null) return 'E$e';
  return '';
}

/// Formats episode summary like `3 集 · S3E5–E7` or `S1E2`.
String evFormatEpisodeRange(List<PhoneDownloadedEntry> entries) {
  if (entries.isEmpty) return '';
  if (entries.length == 1) {
    final code = evEpisodeCode(entries.first);
    return code.isNotEmpty ? '1 集 · $code' : '1 集';
  }
  final first = entries.first;
  final last = entries.last;
  final fs = first.seasonNumber;
  final fe = first.episodeNumber;
  final ls = last.seasonNumber;
  final le = last.episodeNumber;
  if (fs != null && fe != null && ls != null && le != null) {
    final range = fs == ls ? 'S${fs}E$fe–E$le' : 'S${fs}E$fe–S${ls}E$le';
    return '${entries.length} 集 · $range';
  }
  return '${entries.length} 集';
}

/// Formats active download row subtitle: e.g. `S3E5 · 1.3 GB` or `2.1 GB`.
String evFormatActiveSubtitle(PhoneDownloadedEntry entry) {
  final parts = <String>[];
  final code = evEpisodeCode(entry);
  if (code.isNotEmpty) {
    parts.add(code);
  }
  final sizeBytes = entry.totalBytes > 0 ? entry.totalBytes : entry.bytes;
  if (sizeBytes > 0) {
    parts.add(evFormatDownloadBytes(sizeBytes));
  }
  return parts.join(' · ');
}

/// Formats completed group subtitle: e.g. `3 集 · S3E5–E7 · 2.1 GB` or `3.4 GB`.
String evFormatCompletedSubtitle(PhoneDownloadGroup group) {
  final sizeText = evFormatDownloadBytes(group.bytes);
  if (group.isSeries) {
    final range = evFormatEpisodeRange(group.entries);
    if (range.isNotEmpty) return '$range · $sizeText';
  }
  return sizeText;
}

/// Formats automatic watched deletion chip: `看完 · 今天删` / `看完 · 明天删` / `看完 · N 天后删`.
String? evFormatDeleteTag(DateTime? deleteAt, {DateTime? now}) {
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

/// Resolves a local file or artwork image for a download entry without throwing.
ImageProvider<Object>? evResolveDownloadThumb(
  PhoneDownloadedEntry entry, {
  String? seriesPosterPath,
}) {
  for (final path in [
    entry.thumbPath,
    entry.posterPath,
    seriesPosterPath,
    entry.seriesPosterPath,
  ]) {
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) return FileImage(file);
    }
  }
  final art = entry.card?.art;
  if (art != null) {
    for (final plan in [art.landscape, art.stage, art.poster]) {
      if (plan == null) continue;
      for (final layer in plan.layers) {
        return layer.source.image;
      }
    }
    for (final ref in art.backdrops) {
      return ref.image;
    }
  }
  return null;
}
