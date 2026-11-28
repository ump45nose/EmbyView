import 'dart:convert';
import 'dart:typed_data';

import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_encoding.dart';

final RegExp _kSeasonNumberRe = RegExp(
  r'^(?:s|sea|season|季|第)[-_\s]*(\d{1,2})(?:\s*季)?$',
  caseSensitive: false,
);
final RegExp _kGenericEpisodeTitleRe = RegExp(
  r'^(?:第\s*(\d+)\s*集|episode\s*(\d*))$',
  caseSensitive: false,
);
final RegExp _kMojibakeNumberedChapterRe = RegExp(
  r'^绗[?\uFFFD]*\s*(\d+)\s*(绔|闆|骞|鍥|璇|鑺)[?\uFFFD]*$',
);
const Map<String, String> _kMojibakeChapterUnits = {
  '绔': '章',
  '闆': '集',
  '骞': '幕',
  '鍥': '回',
  '璇': '话',
  '鑺': '节',
};
const Set<String> _kKnownMojibakeLeadChars = {
  '绗', '绔', '闆', '骞', '鐗', '囧', '搴', '忓', '箷', '灏', '姝', '墖',
  '鍥', '璇', '鑺', '閮', 'ㄥ', '垎', '鍓', '鎯', '鎻', '瑕', '涓', '棰',
  '鍛', '褰', '铔',
};
final RegExp _kEnglishChapterNumberRe = RegExp(
  r'^chapter\s*[-_#:]?\s*(\d+)$',
  caseSensitive: false,
);
final RegExp _kEnglishPartNumberRe = RegExp(
  r'^part\s*[-_#:]?\s*(\d+)$',
  caseSensitive: false,
);
final RegExp _kEnglishSceneNumberRe = RegExp(
  r'^scene\s*[-_#:]?\s*(\d+)$',
  caseSensitive: false,
);
final RegExp _kEnglishActNumberRe = RegExp(
  r'^act\s*[-_#:]?\s*(\d+)$',
  caseSensitive: false,
);

const Map<String, String> _kEnglishChapterNames = {
  'intro': '片头',
  'introduction': '片头',
  'opening': '片头',
  'opening credits': '片头',
  'opening theme': '片头曲',
  'op': '片头',
  'outro': '片尾',
  'ending': '片尾',
  'credits': '片尾',
  'end credits': '片尾',
  'closing credits': '片尾',
  'ending theme': '片尾曲',
  'ed': '片尾',
  'prologue': '序幕',
  'epilogue': '尾声',
  'recap': '前情提要',
  'previously': '前情提要',
  'previously on': '前情提要',
  'preview': '下集预告',
  'next episode': '下集预告',
  'next episode preview': '下集预告',
  'teaser': '预告',
  'title': '片名',
  'title card': '片名',
  'main titles': '片头',
  'post-credits': '片尾彩蛋',
  'post credits': '片尾彩蛋',
  'after credits': '片尾彩蛋',
  'stinger': '片尾彩蛋',
  'intermission': '中场休息',
};

/// Formats a chapter title for Chinese UI display, repairing UTF-8-as-GBK
/// mojibake and localizing generic English placeholders (e.g. `Chapter 1`,
/// `Intro`, `Credits`) while preserving custom titles.
String? evFormatChapterLabel(String? rawName, {int? index}) {
  final trimmed = rawName?.trim() ?? '';
  if (trimmed.isEmpty) {
    return index != null && index >= 0 ? '第 ${index + 1} 章' : null;
  }

  final numberedMojibake = _kMojibakeNumberedChapterRe.firstMatch(trimmed);
  if (numberedMojibake != null) {
    final num = int.tryParse(numberedMojibake.group(1)!);
    final unit = _kMojibakeChapterUnits[numberedMojibake.group(2)!];
    if (num != null && unit != null) return '第 $num $unit';
  }

  final cleaned = _repairGbkMojibakeChapterTitle(trimmed) ?? trimmed;
  if (_isUnrecoverableMojibake(cleaned)) {
    return index != null && index >= 0 ? '第 ${index + 1} 章' : cleaned;
  }

  final chapterMatch = _kEnglishChapterNumberRe.firstMatch(cleaned);
  if (chapterMatch != null) {
    final num = int.tryParse(chapterMatch.group(1)!);
    return num != null ? '第 $num 章' : cleaned;
  }
  final normalized = cleaned.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final mapped = _kEnglishChapterNames[normalized];
  if (mapped != null) return mapped;
  final partMatch = _kEnglishPartNumberRe.firstMatch(cleaned);
  if (partMatch != null) {
    final num = int.tryParse(partMatch.group(1)!);
    return num != null ? '第 $num 部分' : cleaned;
  }
  final sceneMatch = _kEnglishSceneNumberRe.firstMatch(cleaned);
  if (sceneMatch != null) {
    final num = int.tryParse(sceneMatch.group(1)!);
    return num != null ? '场景 $num' : cleaned;
  }
  final actMatch = _kEnglishActNumberRe.firstMatch(cleaned);
  if (actMatch != null) {
    final num = int.tryParse(actMatch.group(1)!);
    return num != null ? '第 $num 幕' : cleaned;
  }
  return cleaned;
}

({int multiByte, int level1, int mojibake}) _classifyGbkBytes(Uint8List bytes) {
  var multiByte = 0;
  var level1 = 0;
  var mojibake = 0;
  var i = 0;
  while (i < bytes.length) {
    final b0 = bytes[i];
    if (b0 < 0x80) {
      i++;
      continue;
    }
    if (i + 1 >= bytes.length) break;
    final b1 = bytes[i + 1];
    multiByte++;
    if (b0 >= 0xB0 && b0 <= 0xD7 && b1 >= 0xA1 && b1 <= 0xFE) {
      level1++;
    } else if ((b0 >= 0x81 && b0 <= 0xA0) ||
        (b1 >= 0x40 && b1 <= 0xA0) ||
        (b0 >= 0xE4 && b0 <= 0xE9) ||
        (b0 >= 0xA1 && b0 <= 0xAF)) {
      mojibake++;
    }
    i += 2;
  }
  return (multiByte: multiByte, level1: level1, mojibake: mojibake);
}

bool _isValidRepairedChapterTitle(String text) {
  var hasCjk = false;
  for (final rune in text.runes) {
    if (rune >= 0x4E00 && rune <= 0x9FFF) {
      hasCjk = true;
      continue;
    }
    if (rune >= 0x20 && rune <= 0x7E) continue;
    if ((rune >= 0x3000 && rune <= 0x303F) ||
        (rune >= 0xFF01 && rune <= 0xFF5E) ||
        rune == 0x00B7 ||
        rune == 0x2014 ||
        rune == 0x2018 ||
        rune == 0x2019 ||
        rune == 0x201C ||
        rune == 0x201D ||
        rune == 0x2026) {
      continue;
    }
    return false;
  }
  return hasCjk;
}

String? _repairGbkMojibakeChapterTitle(String text) {
  if (text.contains('?') || text.contains('\uFFFD')) return null;
  if (!text.runes.any((r) => r >= 0x80)) return null;

  for (final encoding in const ['GBK', 'GB18030']) {
    final rawBytes = encodeWithIconv(text, encoding);
    if (rawBytes == null || rawBytes.isEmpty) continue;
    final origStats = _classifyGbkBytes(rawBytes);
    if (origStats.multiByte < 2 || origStats.mojibake == 0) continue;

    // Require strict lossless round-trip back into the source encoding.
    if (decodeWithIconv(rawBytes, encoding) != text) continue;

    String repaired;
    try {
      repaired = utf8.decode(rawBytes, allowMalformed: false).trim();
    } on FormatException {
      continue;
    }
    if (repaired.isEmpty || repaired == text) continue;
    if (!_isValidRepairedChapterTitle(repaired)) continue;

    final repairedBytes = encodeWithIconv(repaired, 'GBK');
    if (repairedBytes == null || repairedBytes.isEmpty) continue;
    final repairedStats = _classifyGbkBytes(repairedBytes);
    if (repairedStats.multiByte == 0) continue;

    final origL1Ratio = origStats.level1 / origStats.multiByte;
    final repairedL1Ratio = repairedStats.level1 / repairedStats.multiByte;
    if (repairedL1Ratio >= 0.5 && repairedL1Ratio > origL1Ratio) {
      return repaired;
    }
  }
  return null;
}

bool _isRareGbkMojibakeChar(String ch) {
  if (_kKnownMojibakeLeadChars.contains(ch)) return true;
  final rune = ch.runes.first;
  if (rune < 0x80) return false;
  final bytes = encodeWithIconv(ch, 'GBK');
  if (bytes == null || bytes.length != 2) return false;
  final b0 = bytes[0], b1 = bytes[1];
  return (b0 >= 0x81 && b0 <= 0xA0) ||
      (b1 >= 0x40 && b1 <= 0xA0) ||
      (b0 >= 0xE4 && b0 <= 0xE9);
}

bool _isUnrecoverableMojibake(String text) {
  if (text.contains('\uFFFD')) return true;
  if (!text.contains('?')) return false;
  final chars = [for (final r in text.runes) String.fromCharCode(r)];
  for (var i = 0; i < chars.length; i++) {
    if (chars[i] != '?') continue;
    if (i > 0 && _isRareGbkMojibakeChar(chars[i - 1])) return true;
    if (i + 1 < chars.length && _isRareGbkMojibakeChar(chars[i + 1])) {
      return true;
    }
  }
  return false;
}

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

/// Formats the pause card remaining line: `剩 {ceilMinutes} 分钟 · {endClock} 结束`.
String evFormatPauseRemainingLine(Duration remaining, DateTime now) {
  final safe = remaining.isNegative ? Duration.zero : remaining;
  final mins = remaining.inSeconds <= 0 ? 0 : (remaining.inSeconds / 60).ceil();
  return '剩 $mins 分钟 · ${evFormatClockTime(now.add(safe))} 结束';
}

String? _normalizePlayerVideoRange(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'sdr') return null;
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
      _normalizePlayerVideoRange(quality?.videoRange),
      quality?.audioLabel,
    ])
      if (tag != null && tag.trim().isNotEmpty) tag.trim(),
  ];
  return parts.join(' · ');
}

/// Returns `true` when [title] is a generic placeholder such as `第 9 集` or `Episode 9`.
bool evIsGenericEpisodeTitle(String title, {int? episodeNumber}) {
  final match = _kGenericEpisodeTitleRe.firstMatch(title.trim());
  if (match == null) return false;
  final digits = match[1] ?? match[2]!;
  return episodeNumber == null || digits.isEmpty || int.tryParse(digits) == episodeNumber;
}

/// Formats a concise episode heading for pause overlays (`第 N 集 · 集名` or `第 N 集`),
/// or returns `null` for non-episodes.
String? evFormatPauseEpisodeTitle(MediaCard? item, PlayTarget target) {
  final epNum = item?.episodeNumber ?? target.episodeNumber;
  final raw = item?.title.trim() ?? '';
  if (item?.kind == MediaKind.episode || epNum != null) {
    if (epNum == null) return raw.isNotEmpty ? raw : null;
    final distinct = raw.isNotEmpty && !evIsGenericEpisodeTitle(raw, episodeNumber: epNum);
    return distinct ? '第 $epNum 集 · $raw' : '第 $epNum 集';
  }
  return null;
}

/// Formats episode (`第 X 季 · 第 Y 集` + episode title) or movie (`年份` + `时长`) meta.
({String primary, String secondary}) evPlayerEpisodeMeta(
  MediaCard? item,
  PlayTarget target,
) {
  final epNum = item?.episodeNumber ?? target.episodeNumber;
  if (item?.kind == MediaKind.episode || epNum != null) {
    final seasonNum = item?.seasonNumber ?? _parseSeasonNumber(item?.seasonId ?? target.seasonId);
    final primary = [if (seasonNum != null) '第 $seasonNum 季', if (epNum != null) '第 $epNum 集'].join(' · ');
    final raw = item?.title.trim() ?? '';
    final secondary = epNum != null && evIsGenericEpisodeTitle(raw, episodeNumber: epNum) ? '' : raw;
    return (primary: primary, secondary: secondary);
  }
  final primary = item?.year != null ? '${item!.year}' : '';
  final secs = item?.duration?.inSeconds ?? 0;
  final mins = secs > 0 ? (secs / 60).round() : 0;
  return (primary: primary, secondary: mins > 0 ? '$mins 分钟' : '');
}

int? _parseSeasonNumber(String? seasonId) {
  final match = seasonId == null ? null : _kSeasonNumberRe.firstMatch(seasonId.trim());
  final value = match == null ? null : int.tryParse(match.group(1)!);
  return value != null && value > 0 ? value : null;
}
