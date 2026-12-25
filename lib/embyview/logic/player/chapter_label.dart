import 'dart:convert';
import 'dart:typed_data';

import '../../subtitles/model/subtitle_encoding.dart';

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

// Only reject damaged markers, not ordinary questions ending in a rare
// character (e.g. 她是董璇?) or repeated question marks.
final RegExp _kGarbledChapterPattern = RegExp(
  r'[\uFFFD\x00-\x1F\x7F-\x9F]|^(?:绗|鑺)\?|^章节\?+$',
);
final RegExp _kGenericChapterPattern = RegExp(
  r'^(?:'
  r'(?:chapter|ch\.?)\s*[:：_\-\.#]?\s*\d+'
  r'|第\s*\d+\s*章'
  r'|章节\s*[:：_\-\.#]?\s*\d+'
  r'|\d+'
  r'|[\s\?\？\-\–\—\.\·\_:：#]+'
  r')$',
  caseSensitive: false,
);

bool _isLatin1MojibakeCandidate(String s) {
  var hasUtf8Pair = false;
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u > 0xFF) return false;
    if (u >= 0xC2 && u <= 0xF4 && i + 1 < units.length) {
      final next = units[i + 1];
      if (next >= 0x80 && next <= 0xBF) {
        hasUtf8Pair = true;
      }
    }
  }
  return hasUtf8Pair;
}

/// A final Latin-1 non-breaking space can be part of a UTF-8 character
/// (e.g. 章 ends in 0xA0), so try decoding before trimming.
String? sanitizeChapterName(String? raw) {
  if (raw == null) return null;
  var cleaned = raw;
  if (_isLatin1MojibakeCandidate(raw)) {
    try {
      cleaned = utf8.decode(raw.codeUnits);
    } on FormatException {
      // A genuine Latin-1 title is already readable.
    }
  }
  cleaned = cleaned.trim();
  if (cleaned.isEmpty) return null;
  final numbered = _kMojibakeNumberedChapterRe.firstMatch(cleaned);
  if (numbered != null) {
    final unit = _kMojibakeChapterUnits[numbered[2]];
    final number = int.tryParse(numbered[1]!);
    if (unit == '章' || number == null) return null;
    return '第 $number $unit';
  }
  if (_kGarbledChapterPattern.hasMatch(cleaned)) return null;
  return _repairGbkMojibakeChapterTitle(cleaned) ?? cleaned;
}

/// The chapter position is authoritative. Only named chapters need a separate
/// number prefix in the phone drawer.
({String title, bool numbered}) chapterLabel(String? raw, int index) {
  final cleaned = sanitizeChapterName(raw);
  if (cleaned == null || _kGenericChapterPattern.hasMatch(cleaned)) {
    return (title: '第 ${index + 1} 章', numbered: true);
  }
  final normalized = cleaned.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final mapped = _kEnglishChapterNames[normalized];
  if (mapped != null) return (title: mapped, numbered: false);
  for (final (pattern, prefix, unit) in [
    (_kEnglishPartNumberRe, '第 ', ' 部分'),
    (_kEnglishSceneNumberRe, '场景 ', ''),
    (_kEnglishActNumberRe, '第 ', ' 幕'),
  ]) {
    final match = pattern.firstMatch(cleaned);
    if (match == null) continue;
    final number = int.tryParse(match[1]!);
    if (number != null) return (title: '$prefix$number$unit', numbered: false);
  }
  return (title: cleaned, numbered: false);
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
