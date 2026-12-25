import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/chapter_label.dart';
import 'package:moonfin/embyview/logic/player/player_tracks_state.dart';
import 'package:moonfin/embyview/logic/shared/playback_rules.dart';

final RegExp _kSeasonNumberRe = RegExp(
  r'^(?:s|sea|season|季|第)[-_\s]*(\d{1,2})(?:\s*季)?$',
  caseSensitive: false,
);
final RegExp _kGenericEpisodeTitleRe = RegExp(
  r'^(?:第\s*(\d+)\s*集|episode\s*(\d*))$',
  caseSensitive: false,
);

/// Formats a playback timestamp as `h:mm:ss` when `>= 1 hour` or `m:ss` otherwise.
String evFormatPlayerTime(Duration d) {
  final totalSeconds = d.isNegative ? 0 : d.inSeconds;
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = (totalSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// Formats a local wall-clock time as `H:mm` (e.g. `21:42`, `9:05`).
String evFormatClockTime(DateTime dt) =>
    '${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';

/// Formats an AI subtitle lead duration (e.g. `3 分 32 秒`, `45 秒`, `2 分`).
String evFormatLeadDuration(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final m = total ~/ 60, s = total % 60;
  if (m <= 0) return '$s 秒';
  return s == 0 ? '$m 分' : '$m 分 $s 秒';
}

/// Formats the scrub bar remaining line: `-{remaining} · {endClock} 结束`.
String evFormatRemainingLine(Duration remaining, DateTime now) {
  final safe = remaining.isNegative ? Duration.zero : remaining;
  return '-${evFormatPlayerTime(safe)} · ${evFormatClockTime(now.add(safe))} 结束';
}

/// Remaining time and projected finish time on the pause card.
String evFormatPauseRemainingLine(Duration remaining, DateTime now) {
  final safe = remaining.isNegative ? Duration.zero : remaining;
  return '${remainingLabel(safe)} · ${evFormatClockTime(now.add(safe))} 结束';
}

String? evNormalizeVideoRange(String? raw, {bool includeSdr = false}) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'sdr') return includeSdr ? 'SDR' : null;
  if (lower == 'dolbyvision' || lower == 'dolby vision' || lower.contains('dovi') || trimmed.contains('杜比')) {
    return '杜比视界';
  }
  return switch (lower) {
    'hdr10plus' || 'hdr10+' => 'HDR10+',
    'hdr10' => 'HDR10',
    'hyperloggamma' || 'hlg' => 'HLG',
    'hdr' => 'HDR',
    _ => trimmed,
  };
}

/// Formats the top-right playback technical pill summary.
String evPlayerTechSummary(MediaQuality? quality) {
  final parts = <String>[
    for (final tag in [
      quality?.resolution,
      evNormalizeVideoRange(quality?.videoRange),
      quality?.audioLabel,
    ])
      if (tag != null && tag.trim().isNotEmpty) tag.trim(),
  ];
  return parts.join(' · ');
}

/// Supported preset playback speeds shown in the video panel and quick cycle button.
const List<double> evPlaybackSpeedOptions = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Formats a playback speed multiplier cleanly (e.g. `0.75×`, `1.0×`, `1.25×`, `2.0×`).
String evFormatPlaybackSpeed(double speed) {
  final safe = speed.isFinite && speed > 0 ? speed : 1.0;
  final rounded2 = (safe * 100).round();
  if (rounded2 % 10 == 0) {
    return '${(rounded2 / 100).toStringAsFixed(1)}×';
  }
  return '${(rounded2 / 100).toStringAsFixed(2)}×';
}

/// Steps up (`delta > 0`) or down (`delta < 0`) in [evPlaybackSpeedOptions] without wrapping.
double evStepPlaybackSpeed(double current, int delta) {
  if (evPlaybackSpeedOptions.isEmpty) return 1.0;
  var closest = 0;
  var minDiff = double.infinity;
  for (var i = 0; i < evPlaybackSpeedOptions.length; i++) {
    final diff = (evPlaybackSpeedOptions[i] - current).abs();
    if (diff < minDiff) {
      minDiff = diff;
      closest = i;
    }
  }
  final nextIdx = (closest + delta).clamp(0, evPlaybackSpeedOptions.length - 1);
  return evPlaybackSpeedOptions[nextIdx];
}

/// Cycles to the next preset speed in [evPlaybackSpeedOptions].
double evNextPlaybackSpeed(double current) {
  for (var i = 0; i < evPlaybackSpeedOptions.length; i++) {
    if ((evPlaybackSpeedOptions[i] - current).abs() < 0.01) {
      return evPlaybackSpeedOptions[(i + 1) % evPlaybackSpeedOptions.length];
    }
  }
  for (final opt in evPlaybackSpeedOptions) {
    if (opt > current + 0.01) return opt;
  }
  return 1.0;
}

/// Localized label for [VideoZoomMode].
String evZoomModeLabel(VideoZoomMode mode) => switch (mode) {
  VideoZoomMode.fit => '适应',
  VideoZoomMode.fill => '铺满',
  VideoZoomMode.stretch => '拉伸',
  VideoZoomMode.ratio16x9 => '16:9',
  VideoZoomMode.ratio21x9 => '21:9',
  VideoZoomMode.ratio4x3 => '4:3',
};

/// Localized label for [PlaybackMethod].
String evPlaybackMethodLabel(PlaybackMethod method) => switch (method) {
  PlaybackMethod.directPlay => '直放',
  PlaybackMethod.directStream => '直接流',
  PlaybackMethod.transcode => '转码',
};

/// Formats bits-per-second as Mbps or kbps, or returns `null` when unavailable.
String? evFormatBitrateBps(int? bps) {
  if (bps == null || bps <= 0) return null;
  if (bps >= 1000000) {
    final mbps = bps / 1000000.0;
    return mbps >= 100 ? '${mbps.round()} Mbps' : '${mbps.toStringAsFixed(1)} Mbps';
  }
  final kbps = (bps / 1000.0).round();
  return kbps > 0 ? '$kbps kbps' : '$bps bps';
}

/// Formats byte counts cleanly as GB / MB / KB, or returns `null` when unavailable.
String? evFormatFileSizeBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return null;
  const gib = 1024 * 1024 * 1024;
  const mib = 1024 * 1024;
  const kib = 1024;
  if (bytes >= gib) {
    final gb = bytes / gib;
    return gb >= 10 ? '${gb.toStringAsFixed(1)} GB' : '${gb.toStringAsFixed(2)} GB';
  }
  if (bytes >= mib) {
    return '${(bytes / mib).toStringAsFixed(0)} MB';
  }
  return '${(bytes / kib).toStringAsFixed(0)} KB';
}

/// Formats a real-time download rate in bytes/sec (e.g. `18.4 MB/s`, `680 KB/s`,
/// `0 KB/s`), or returns `null` when unavailable.
String? evFormatDownloadSpeed(int? bytesPerSec) {
  if (bytesPerSec == null || bytesPerSec < 0) return null;
  if (bytesPerSec == 0) return '0 KB/s';
  const mib = 1024 * 1024;
  const kib = 1024;
  if (bytesPerSec >= mib) {
    final mb = bytesPerSec / mib;
    return mb >= 100 ? '${mb.round()} MB/s' : '${mb.toStringAsFixed(1)} MB/s';
  }
  final kb = (bytesPerSec / kib).round();
  if (kb >= 1024) return '1.0 MB/s';
  return '${kb > 0 ? kb : 1} KB/s';
}

/// Formats frame rate cleanly (e.g. `23.976 fps`, `24 fps`, `60 fps`).
String? evFormatFrameRate(double? fps) {
  if (fps == null || !fps.isFinite || fps <= 0) return null;
  final nearestInt = fps.roundToDouble();
  if ((fps - nearestInt).abs() < 0.01) {
    return '${nearestInt.toInt()} fps';
  }
  var s = fps.toStringAsFixed(3);
  s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '$s fps';
}

/// Formats audio sample rate cleanly (e.g. `48 kHz`, `44.1 kHz`).
String? evFormatSampleRate(int? hz) {
  if (hz == null || hz <= 0) return null;
  if (hz % 1000 == 0) return '${hz ~/ 1000} kHz';
  return '${(hz / 1000).toStringAsFixed(1)} kHz';
}

/// Returns `true` when [title] is a generic placeholder such as `第 9 集` or `Episode 9`.
bool evIsGenericEpisodeTitle(String title, {int? episodeNumber}) {
  final match = _kGenericEpisodeTitleRe.firstMatch(title.trim());
  if (match == null) return false;
  final digits = match[1] ?? match[2]!;
  return episodeNumber == null || digits.isEmpty || int.tryParse(digits) == episodeNumber;
}

/// Formats compact season/episode code (`S1E9` or `E9`, without zero-padding),
/// or `null` for non-episodes.
String? evFormatSeasonEpisodeCode(MediaCard? item, PlayTarget target) {
  final epNum = item?.episodeNumber ?? target.episodeNumber;
  if (item?.kind != MediaKind.episode && epNum == null) return null;
  final seasonNum =
      item?.seasonNumber ?? _parseSeasonNumber(item?.seasonId ?? target.seasonId);
  if (seasonNum != null && epNum != null) {
    return 'S${seasonNum}E$epNum';
  }
  if (epNum != null) return 'E$epNum';
  return null;
}

/// Returns the active chapter index (0-based), formatted code (`CH04`), and
/// display name at [position], or `null` when [chapters] is empty.
({int index, String code, String title})? evActiveChapterInfo(
  List<ChapterMark> chapters,
  Duration position,
) {
  if (chapters.isEmpty) return null;
  var idx = 0;
  for (var i = 0; i < chapters.length; i++) {
    if (chapters[i].start <= position) idx = i;
  }
  final code = 'CH${(idx + 1).toString().padLeft(2, '0')}';
  final title = chapterLabel(chapters[idx].name, idx).title;
  return (index: idx, code: code, title: title);
}

/// Short current-value label for the player bottom-bar subtitle chip (e.g. `中文`, `双语`, `英语`, `关闭`).
String evFormatSubtitleChipLabel(PlaybackSnapshot snap) {
  final selId = snap.selectedSubtitleId;
  if (selId == null || selId.isEmpty) return '关闭';
  final track = snap.subtitleTracks.where((t) => t.id == selId).firstOrNull;
  if (track == null) return '字幕';
  if (track.source == PlaybackTrackSource.ai) return 'AI 中字';
  final lower = track.name.toLowerCase();
  if (track.name.contains('双语') || lower.contains('bilingual') || lower.contains('dual')) {
    return '双语';
  }
  final lang = trackLanguage(track.language, track.name);
  if (lang.code == 'zh') return '中文';
  if (lang.code == 'en') return '英语';
  if (lang.code != null && lang.title.isNotEmpty) return lang.title;
  return lang.title.isNotEmpty && lang.title != '未标明语言' ? lang.title : '字幕';
}

/// Short current-value label for the player bottom-bar audio chip (e.g. `英语 5.1`, `日语 2.0`).
String evFormatAudioChipLabel(PlaybackSnapshot snap) {
  final selId = snap.selectedAudioId;
  final track = (selId != null
          ? snap.audioTracks.where((t) => t.id == selId).firstOrNull
          : null) ??
      snap.audioTracks.firstOrNull;
  if (track == null) return '音轨';
  final lang = trackLanguage(track.language, track.name);
  final langLabel = lang.code == 'en'
      ? '英语'
      : lang.code == 'zh'
          ? '中文'
          : (lang.code != null && lang.title.isNotEmpty)
              ? lang.title
              : (lang.title.isNotEmpty && lang.title != '未标明语言' ? lang.title : '音轨');
  final rawLayout = track.layout?.trim() ?? '';
  String? chLabel;
  if (rawLayout.isNotEmpty) {
    final m = RegExp(r'\b(\d+\.\d+)\b').firstMatch(rawLayout);
    if (m != null) {
      chLabel = m.group(1);
    } else if (rawLayout.toLowerCase().contains('stereo')) {
      chLabel = '2.0';
    } else if (rawLayout.toLowerCase().contains('mono')) {
      chLabel = '1.0';
    }
  }
  return chLabel != null ? '$langLabel $chLabel' : langLabel;
}

/// Formats a concise episode heading for pause overlays (`S02E05 · 集名` or `第 N 集 · 集名`),
/// or returns `null` for non-episodes.
String? evFormatPauseEpisodeTitle(MediaCard? item, PlayTarget target) {
  final epNum = item?.episodeNumber ?? target.episodeNumber;
  final raw = item?.title.trim() ?? '';
  if (item?.kind == MediaKind.episode || epNum != null) {
    final code = evFormatSeasonEpisodeCode(item, target);
    final distinct = raw.isNotEmpty && !evIsGenericEpisodeTitle(raw, episodeNumber: epNum);
    if (code != null) return distinct ? '$code · $raw' : code;
    if (epNum == null) return raw.isNotEmpty ? raw : null;
    return distinct ? '第 $epNum 集 · $raw' : '第 $epNum 集';
  }
  return null;
}

/// Formats episode (`S02E05` + episode title) or movie (`年份` + `时长`) meta.
({String primary, String secondary}) evPlayerEpisodeMeta(
  MediaCard? item,
  PlayTarget target,
) {
  final epNum = item?.episodeNumber ?? target.episodeNumber;
  if (item?.kind == MediaKind.episode || epNum != null) {
    final code = evFormatSeasonEpisodeCode(item, target);
    final seasonNum = item?.seasonNumber ?? _parseSeasonNumber(item?.seasonId ?? target.seasonId);
    final primary = code ?? [if (seasonNum != null) '第 $seasonNum 季', if (epNum != null) '第 $epNum 集'].join(' · ');
    final raw = item?.title.trim() ?? '';
    final secondary = epNum != null && evIsGenericEpisodeTitle(raw, episodeNumber: epNum) ? '' : raw;
    return (primary: primary, secondary: secondary);
  }
  final primary = item?.year != null ? '${item!.year}' : '';
  return (primary: primary, secondary: runtimeLabel(item?.duration) ?? '');
}

int? _parseSeasonNumber(String? seasonId) {
  final match = seasonId == null ? null : _kSeasonNumberRe.firstMatch(seasonId.trim());
  final value = match == null ? null : int.tryParse(match.group(1)!);
  return value != null && value > 0 ? value : null;
}

/// Concise source label for in-player version menus: `'115'` or `'本地'`.
String playerVersionOriginLabel(MediaVersion version) =>
    version.origin == MediaOrigin.direct115 ? '115' : '本地';

String _normalizePlayerVersionCodec(String? raw) {
  final codec = raw?.trim().toUpperCase() ?? '';
  if (codec.isEmpty) return '';
  return switch (codec) {
    'H265' || 'HEVC' => 'HEVC',
    'H264' || 'AVC' => 'H.264',
    _ => codec,
  };
}

/// Joins quality (resolution, range, codec), audio, and optional size into a
/// single subtitle line for both Mac and Phone player version menus.
String playerVersionSubtitle(MediaVersion version) {
  final parts = <String>[];
  final seen = <String>{};
  void addPart(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return;
    if (seen.add(trimmed.toLowerCase())) parts.add(trimmed);
  }

  addPart(version.resolution);
  addPart(version.videoRange);
  addPart(_normalizePlayerVersionCodec(version.videoCodec));
  addPart(version.audioLabel);
  addPart(evFormatFileSizeBytes(version.sizeBytes));
  return parts.join(' · ');
}
