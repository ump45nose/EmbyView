import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../contracts/learning.dart';

/// Gzipped learner dictionary built by `tool/build_ecdict_asset.py`.
const ecdictAssetPath = 'assets/dictionary/ecdict.txt.gz';
const ecdictLicenseAssetPath = 'assets/licenses/ecdict-LICENSE.txt';

bool _licenseRegistered = false;

/// Shows the ECDICT MIT notice on the licenses screen (once per process).
void registerEcdictLicense() {
  if (_licenseRegistered) return;
  _licenseRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'ECDICT',
    ], await rootBundle.loadString(ecdictLicenseAssetPath));
  });
}

/// The bundled dictionary covers English; an unknown language is tried too.
bool ecdictCoversLanguage(String? language) {
  final norm = language?.trim().toLowerCase() ?? '';
  if (norm.isEmpty || norm == 'und' || norm == 'unknown') return true;
  return norm.startsWith('en') || norm.contains('英');
}

const _formLabels = {
  'p': '过去式',
  'd': '过去分词',
  'i': '现在分词',
  '3': '三单',
  'r': '比较级',
  't': '最高级',
  's': '复数',
};

/// In-memory ECDICT index. The asset is decompressed and parsed once, in a
/// background isolate, on the first lookup; later lookups are map reads.
final class EcdictDictionary {
  EcdictDictionary({Future<List<int>> Function()? loadBytes})
    : _loadBytes = loadBytes ?? _loadAsset;

  /// Process-wide instance: the asset is the same for every server and user.
  static final shared = EcdictDictionary();

  final Future<List<int>> Function() _loadBytes;
  Future<_EcdictIndex>? _index;

  static Future<List<int>> _loadAsset() async {
    final data = await rootBundle.load(ecdictAssetPath);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<_EcdictIndex> _open() =>
      _index ??= _loadBytes().then(_parseInBackground);

  // Static so the isolate closure captures only the bytes.
  static Future<_EcdictIndex> _parseInBackground(List<int> bytes) =>
      Isolate.run(() => _EcdictIndex.parse(gzip.decode(bytes)));

  /// Looks [word] up by its normalized form, falling back from an inflected
  /// form to its lemma. Returns null when the word is not in the dictionary.
  Future<WordLookupResult?> lookup(String word) async {
    final norm = normalizeLearningWord(word.replaceAll('’', "'"));
    if (norm.isEmpty) return null;
    final index = await _open();
    return index.lookup(word.trim(), norm);
  }
}

final class _EcdictIndex {
  _EcdictIndex(this._entries, this._forms);

  /// Headword → tab-separated fields after the word.
  final Map<String, String> _entries;

  /// Inflected form → headword.
  final Map<String, String> _forms;

  static _EcdictIndex parse(List<int> bytes) {
    final text = const Utf8Decoder(allowMalformed: true).convert(bytes);
    final entries = <String, String>{};
    final forms = <String, String>{};
    var start = 0;
    while (start < text.length) {
      var end = text.indexOf('\n', start);
      if (end < 0) end = text.length;
      if (end - start > 2) {
        final kind = text.codeUnitAt(start);
        final wordEnd = text.indexOf('\t', start + 2);
        if (wordEnd > 0 && wordEnd < end) {
          final word = text.substring(start + 2, wordEnd);
          final rest = text.substring(wordEnd + 1, end);
          if (kind == 0x45 /* E */ ) {
            entries[word] = rest;
          } else if (kind == 0x52 /* R */ ) {
            forms[word] = rest;
          }
        }
      }
      start = end + 1;
    }
    return _EcdictIndex(entries, forms);
  }

  WordLookupResult? lookup(String queried, String norm) {
    for (final candidate in [
      norm,
      if (norm.endsWith("'s")) norm.substring(0, norm.length - 2),
    ]) {
      final key = _entries.containsKey(candidate)
          ? candidate
          : _forms[candidate];
      final fields = key == null ? null : _entries[key];
      if (key != null && fields != null) {
        return _toResult(queried, key, fields.split('\t'));
      }
    }
    return null;
  }

  WordLookupResult _toResult(String queried, String key, List<String> f) {
    String at(int i) => i < f.length ? f[i] : '';
    final phonetic = at(0).trim();
    final tags = [
      for (final code in at(5).split(' '))
        ?ExamTag.fromName(code),
    ];
    final rank = int.tryParse(at(6)) ?? 0;
    final forms = <WordForm>[];
    for (final part in at(7).split('/')) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      final type = part.substring(0, colon);
      final value = part.substring(colon + 1).trim();
      if (value.isEmpty) continue;
      if (type == '0') {
        if (value.toLowerCase() != key) {
          forms.add(WordForm(label: '原形', form: value));
        }
      } else if (_formLabels[type] case final label?) {
        forms.add(WordForm(label: label, form: value));
      }
    }
    return WordLookupResult(
      word: queried,
      lemma: key,
      phonetic: phonetic.isEmpty ? '' : '/$phonetic/',
      partOfSpeech: at(1),
      contextMeaning: '',
      commonMeaning: at(2).replaceAll(r'\n', '\n'),
      fromCache: true,
      isFastLocal: true,
      examTags: tags,
      collins: int.tryParse(at(3)) ?? 0,
      oxford3000: at(4) == '1',
      frequencyRank: rank > 0 ? rank : null,
      forms: forms,
    );
  }
}
