import '../contracts/learning.dart';
import '../contracts/subtitles.dart';

final _kAssTags = RegExp(r'\{\\[^}]*\}');
final _kHtmlTags = RegExp(r'<[^>]+>');
final _kAssNewline = RegExp(r'\\[Nn]');
final _kCjkChar = RegExp(r'[\u4E00-\u9FFF\u3400-\u4DBF\uF900-\uFAFF]');
final _kKanaChar = RegExp(r'[\u3040-\u309F\u30A0-\u30FF\u31F0-\u31FF]');
final _kHangulChar = RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]');
final _kLatinWord = RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿ]+(?:['’\-][A-Za-zÀ-ÖØ-öø-ÿ]+)*");
final _kNonLatinWord = RegExp(
  r'[\u3040-\u309F\u30A0-\u30FF\u4E00-\u9FFF\u3400-\u4DBF\uAC00-\uD7AF]+',
);

/// Cleans ASS/HTML markup from subtitle cue text while preserving line breaks.
String cleanSubtitleCueText(String raw) {
  final replaced = raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(_kAssNewline, '\n')
      .replaceAll(_kAssTags, '')
      .replaceAll(_kHtmlTags, '');
  final lines = [
    for (final line in replaced.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  return lines.join('\n');
}

/// The line a Chinese track shows. AI cues hold the heard sentence in
/// [SubtitleCue.text] and its Chinese line in [SubtitleCue.translation].
String chineseSubtitleCueText(SubtitleCue cue) {
  final translation = cleanSubtitleCueText(cue.translation ?? '');
  return translation.isNotEmpty ? translation : cleanSubtitleCueText(cue.text);
}

/// Keeps a second subtitle/translation only when it differs from the first.
/// Ignore subtitle styling and line wrapping, not punctuation or case.
String? distinctSubtitleText(String? primary, String? secondary) {
  String normalized(String? text) => cleanSubtitleCueText(text ?? '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final candidate = normalized(secondary);
  return candidate.isEmpty || candidate == normalized(primary)
      ? null
      : secondary;
}

/// Card translations are Chinese glosses, independent of track labels.
String? nativeSubtitleTranslation(String? primary, String? secondary) {
  bool isChinese(String? text) {
    final cleaned = cleanSubtitleCueText(text ?? '');
    return _kCjkChar.hasMatch(cleaned) &&
        !_kKanaChar.hasMatch(cleaned) &&
        !_kHangulChar.hasMatch(cleaned);
  }

  final distinct = distinctSubtitleText(primary, secondary);
  return isChinese(distinct) && !isChinese(primary) ? distinct : null;
}

/// Returns true if the language code or track title refers to Chinese.
bool isChineseLanguageCode(String? language) {
  if (language == null || language.trim().isEmpty) return false;
  final norm = language.trim().toLowerCase();
  return norm == 'zh' ||
      norm == 'zho' ||
      norm == 'chi' ||
      norm == 'chs' ||
      norm == 'cht' ||
      norm.startsWith('zh-') ||
      norm.startsWith('zh_') ||
      norm.contains('chinese') ||
      norm.contains('中文') ||
      norm.contains('简体') ||
      norm.contains('繁体') ||
      norm.contains('繁體');
}

bool _isPredominantlyChinese(String text) {
  final cleaned = text.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) return false;
  // Japanese lines contain kana alongside kanji; treat kana lines as foreign.
  if (_kKanaChar.hasMatch(cleaned) || _kHangulChar.hasMatch(cleaned)) {
    return false;
  }
  final cjkCount = _kCjkChar.allMatches(cleaned).length;
  if (cjkCount == 0) return false;
  final latinCount = RegExp(r'[A-Za-z]').allMatches(cleaned).length;
  return cjkCount >= latinCount && cjkCount / cleaned.length >= 0.25;
}

bool _hasForeignLetters(String text) =>
    RegExp(r'[A-Za-zÀ-ÖØ-öø-ÿ]').hasMatch(text) ||
    _kKanaChar.hasMatch(text) ||
    _kHangulChar.hasMatch(text);

bool _trackLooksChinese(List<SubtitleCue> cues, String? language) {
  if (isChineseLanguageCode(language)) return true;
  if (cues.isEmpty) return false;
  final sample = cues.take(20);
  var zhCount = 0;
  var total = 0;
  for (final cue in sample) {
    final text = cleanSubtitleCueText(cue.text);
    if (text.isEmpty) continue;
    total++;
    if (_isPredominantlyChinese(text)) zhCount++;
  }
  return total > 0 && zhCount / total >= 0.6;
}

/// Splits a single cue that may contain both a foreign line and a Chinese line.
({String foreign, String? translation}) splitBilingualLines(String rawText) {
  final cleaned = cleanSubtitleCueText(rawText);
  if (cleaned.isEmpty) return (foreign: '', translation: null);
  final lines = cleaned.split('\n');
  if (lines.length < 2) {
    return (foreign: cleaned, translation: null);
  }
  final foreignLines = <String>[];
  final zhLines = <String>[];
  for (final line in lines) {
    if (_isPredominantlyChinese(line) && !_hasForeignLetters(line)) {
      zhLines.add(line);
    } else if (_isPredominantlyChinese(line) &&
        _cjkShare(line) > 0.5) {
      zhLines.add(line);
    } else {
      foreignLines.add(line);
    }
  }
  if (foreignLines.isNotEmpty && zhLines.isNotEmpty) {
    return (
      foreign: foreignLines.join(' '),
      translation: zhLines.join('\n'),
    );
  }
  return (foreign: cleaned, translation: null);
}

double _cjkShare(String text) {
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  if (compact.isEmpty) return 0;
  return _kCjkChar.allMatches(compact).length / compact.length;
}

/// Builds aligned [BilingualCue] items from primary and optional secondary tracks.
List<BilingualCue> buildBilingualCues({
  required List<SubtitleCue>? primaryCues,
  List<SubtitleCue>? secondaryCues,
  String? primaryLanguage,
  String? secondaryLanguage,
}) {
  if (primaryCues == null || primaryCues.isEmpty) {
    if (secondaryCues == null || secondaryCues.isEmpty) {
      return const [];
    }
    return buildBilingualCues(
      primaryCues: secondaryCues,
      primaryLanguage: secondaryLanguage,
    );
  }

  // Case 1: Dual tracks available — align by time overlap.
  if (secondaryCues != null && secondaryCues.isNotEmpty) {
    final primaryIsZh = _trackLooksChinese(primaryCues, primaryLanguage);
    final secondaryIsZh = _trackLooksChinese(secondaryCues, secondaryLanguage);
    final foreignCues = primaryIsZh && !secondaryIsZh ? secondaryCues : primaryCues;
    final translationCues = primaryIsZh && !secondaryIsZh ? primaryCues : secondaryCues;
    return _alignTracks(
      foreignCues,
      translationCues,
      translationIsZh: primaryIsZh || secondaryIsZh,
    );
  }

  // Case 2: Single track (AI bilingual cue.text + cue.translation, or single-file
  // bilingual SRT/ASS, or pure foreign subtitle).
  final result = <BilingualCue>[];
  for (final cue in primaryCues) {
    final hasExplicitTranslation = cue.translation?.trim().isNotEmpty == true;
    if (hasExplicitTranslation) {
      final foreign = cleanSubtitleCueText(cue.text);
      final translation = cleanSubtitleCueText(cue.translation!);
      if (foreign.isEmpty && translation.isEmpty) continue;
      result.add(
        BilingualCue(
          id: cue.id,
          start: cue.start,
          end: cue.end,
          foreignText: foreign.isNotEmpty ? foreign : translation,
          translation: foreign.isNotEmpty
              ? distinctSubtitleText(foreign, translation)
              : null,
        ),
      );
      continue;
    }
    final split = splitBilingualLines(cue.text);
    if (split.foreign.isEmpty) continue;
    result.add(
      BilingualCue(
        id: cue.id,
        start: cue.start,
        end: cue.end,
        foreignText: split.foreign,
        translation: split.translation,
      ),
    );
  }
  result.sort((a, b) => a.start.compareTo(b.start));
  return List.unmodifiable(result);
}

List<BilingualCue> _alignTracks(
  List<SubtitleCue> foreignCues,
  List<SubtitleCue> translationCues, {
  required bool translationIsZh,
}) {
  final sortedForeign = [...foreignCues]..sort((a, b) => a.start.compareTo(b.start));
  final sortedTrans = [...translationCues]..sort((a, b) => a.start.compareTo(b.start));
  final result = <BilingualCue>[];
  const tolerance = Duration(milliseconds: 250);
  var scanStart = 0;

  for (final cue in sortedForeign) {
    final foreign = cleanSubtitleCueText(cue.text);
    if (foreign.isEmpty) continue;
    while (scanStart < sortedTrans.length &&
        sortedTrans[scanStart].end + tolerance < cue.start) {
      scanStart++;
    }
    final matchedLines = <String>[];
    var bestOverlap = Duration.zero;
    String? bestSingle;
    for (var i = scanStart; i < sortedTrans.length; i++) {
      final cand = sortedTrans[i];
      if (cand.start > cue.end + tolerance) break;
      final start = cand.start > cue.start ? cand.start : cue.start;
      final end = cand.end < cue.end ? cand.end : cue.end;
      final overlap = end - start;
      final cleaned = translationIsZh
          ? chineseSubtitleCueText(cand)
          : cleanSubtitleCueText(cand.text);
      if (cleaned.isEmpty) continue;
      if (overlap > Duration.zero) {
        if (!matchedLines.contains(cleaned)) {
          matchedLines.add(cleaned);
        }
        if (overlap > bestOverlap) {
          bestOverlap = overlap;
          bestSingle = cleaned;
        }
      } else {
        bestSingle ??= cleaned;
      }
    }
    final translation = matchedLines.isNotEmpty
        ? matchedLines.join('\n')
        : bestSingle;
    result.add(
      BilingualCue(
        id: cue.id,
        start: cue.start,
        end: cue.end,
        foreignText: foreign,
        translation: distinctSubtitleText(foreign, translation),
      ),
    );
  }
  return List.unmodifiable(result);
}

/// Tokenizes foreign subtitle text into clickable words and raw separators.
List<LearningToken> tokenizeLearningText(String text) {
  if (text.isEmpty) return const [];
  final tokens = <LearningToken>[];
  final matcher = RegExp('${_kLatinWord.pattern}|${_kNonLatinWord.pattern}');
  var cursor = 0;

  for (final match in matcher.allMatches(text)) {
    if (match.start > cursor) {
      tokens.add(
        LearningToken(
          text: text.substring(cursor, match.start),
          isWord: false,
          startOffset: cursor,
          endOffset: match.start,
        ),
      );
    }
    final raw = match.group(0)!;
    final lookup = normalizeLearningWord(raw);
    tokens.add(
      LearningToken(
        text: raw,
        lookupWord: lookup.isEmpty ? null : raw,
        isWord: lookup.isNotEmpty,
        startOffset: match.start,
        endOffset: match.end,
      ),
    );
    cursor = match.end;
  }

  if (cursor < text.length) {
    tokens.add(
      LearningToken(
        text: text.substring(cursor),
        isWord: false,
        startOffset: cursor,
        endOffset: text.length,
      ),
    );
  }
  return List.unmodifiable(tokens);
}

/// Binary-searches the index of the cue covering [position], or `-1` if none.
int activeBilingualCueIndex(List<BilingualCue> cues, Duration position) {
  if (cues.isEmpty) return -1;
  var low = 0;
  var high = cues.length - 1;
  var candidate = -1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (cues[mid].start <= position) {
      candidate = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  // Walk back briefly in case overlapping cues exist.
  for (var i = candidate; i >= 0 && i >= candidate - 4; i--) {
    final cue = cues[i];
    if (cue.start <= position && position < cue.end) {
      return i;
    }
  }
  return -1;
}

/// Finds the nearest cue index at or before [position], useful for prev/next nav.
int nearestBilingualCueIndex(List<BilingualCue> cues, Duration position) {
  if (cues.isEmpty) return -1;
  final active = activeBilingualCueIndex(cues, position);
  if (active >= 0) return active;
  var low = 0;
  var high = cues.length - 1;
  var best = -1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (cues[mid].start <= position) {
      best = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  return best;
}
