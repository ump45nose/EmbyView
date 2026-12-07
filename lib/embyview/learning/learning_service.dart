import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../contracts/internal/media_directory.dart';
import '../contracts/learning.dart';
import '../contracts/preferences.dart';
import 'ecdict_dictionary.dart';
import 'learning_ai_client.dart';
import 'learning_speech.dart';
import 'learning_vocab_store.dart';

const _kDictChannel = MethodChannel('embyview/dictionary');

/// Concrete per-(server, user) Foreign Language Assisted Learning service.
final class EmbyViewLearningService
    implements EmbyViewLearning, VocabSyncCapability {
  EmbyViewLearningService({
    required String profileScopeId,
    required LocalPreferences Function() preferences,
    required Future<String?> Function(Uri base) readTranslationKey,
    Future<Directory> Function()? storageDirectory,
    MediaDirectoryProvider? mediaDirectory,
    http.Client Function()? clientFactory,
    LearningSpeech? speech,
    Future<String?> Function(String word)? nativeDictionaryLookup,
    EcdictDictionary? dictionary,
  }) : _speech = speech ?? LearningSpeech(),
       _dictionary = dictionary ?? EcdictDictionary.shared,
       _nativeDictionaryLookup =
           nativeDictionaryLookup ?? _defaultNativeDictionaryLookup {
    Future<Directory> resolveDir() async {
      if (storageDirectory != null) return storageDirectory();
      final support = await getApplicationSupportDirectory();
      final safeScope = Uri.encodeComponent(profileScopeId);
      return Directory('${support.path}/embyview_learning/$safeScope');
    }

    _store = LearningVocabStore(
      storageDirectory: resolveDir,
      profileScopeId: profileScopeId,
      mediaDirectory: mediaDirectory,
      isMediaDirectoryConfigured: () =>
          preferences().mediaFolder.state != MediaFolderState.unconfigured,
    );
    if (mediaDirectory != null) {
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(_store.load().catchError((_) {})),
      );
    }
    _ai = LearningAiClient(
      preferences: preferences,
      readTranslationKey: readTranslationKey,
      storageDirectory: resolveDir,
      clientFactory: clientFactory,
    );
    // Warm up the notebook for player lookups. Explicit load/mutations retry
    // and report failures to their caller instead of losing an async error.
    unawaited(_store.load().catchError((_) {}));
  }

  AppLifecycleListener? _lifecycle;
  late final LearningVocabStore _store;
  late final LearningAiClient _ai;
  final LearningSpeech _speech;
  final Future<String?> Function(String word) _nativeDictionaryLookup;
  final EcdictDictionary _dictionary;
  final Map<String, WordLookupResult?> _fastCache = {};

  static Future<String?> _defaultNativeDictionaryLookup(String word) async {
    if (!Platform.isMacOS) return null;
    try {
      return await _kDictChannel.invokeMethod<String>('lookup', {'word': word});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  List<VocabEntry> get vocab => _store.entries;

  @override
  Stream<List<VocabEntry>> get vocabChanges => _store.changes;

  @override
  Stream<VocabSyncStatus> get syncStatus => _store.syncStatus;
  @override
  VocabSyncStatus get currentSyncStatus => _store.currentSyncStatus;

  @override
  Future<String> writeClip(String entryId, Uint8List bytes) =>
      _store.writeClip(entryId, bytes);
  @override
  Future<Uint8List> readClip(String fileName) => _store.readClip(fileName);

  @override
  Future<void> load() => _store.load();

  @override
  bool containsWord(String word, {String? itemId}) =>
      _store.containsWord(word, itemId: itemId);

  @override
  VocabEntry? findWord(String word, {String? itemId}) =>
      _store.findWord(word, itemId: itemId);

  @override
  Future<WordLookupResult?> lookupWordFast(
    String word, {
    String? language,
  }) async {
    final norm = normalizeLearningWord(word);
    if (norm.isEmpty) return null;
    if (ecdictCoversLanguage(language)) {
      try {
        final hit = await _dictionary.lookup(word);
        if (hit != null) return hit;
      } catch (error) {
        // A broken bundled asset must not block lookups; macOS and AI remain.
        debugPrint('ECDICT unavailable: $error');
      }
    }
    if (_fastCache.containsKey(norm)) {
      return _fastCache[norm];
    }
    final raw = await _nativeDictionaryLookup(word.trim());
    if (raw == null || raw.trim().isEmpty) {
      _fastCache[norm] = null;
      return null;
    }
    final parsed = parseMacOsDictionaryDefinition(word.trim(), raw);
    _fastCache[norm] = parsed;
    return parsed;
  }

  @override
  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  }) => _ai.lookupWord(
    word,
    sentence: sentence,
    translation: translation,
    language: language,
    mediaTitle: mediaTitle,
  );

  @override
  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  }) => _ai.translateSentence(
    sentence,
    language: language,
    mediaTitle: mediaTitle,
  );

  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) => _ai.analyzeSentence(
    sentence,
    translation: translation,
    language: language,
    mediaTitle: mediaTitle,
  );

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) => _store.upsert(entry);

  @override
  Future<void> updateVocab(
    String id,
    VocabEntry Function(VocabEntry) update,
  ) => _store.update(id, update);

  @override
  Future<void> setMastered(String id, bool mastered) =>
      _store.setMastered(id, mastered);

  @override
  Future<void> removeVocab(String id) => _store.remove(id);

  @override
  Future<void> speak(String text, {String? language}) =>
      _speech.speak(text, language: language);

  @override
  Future<void> stopSpeaking() => _speech.stop();

  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) =>
      LearningVocabStore.exportAnkiTsv(entries);

  @override
  String exportMarkdown(Iterable<VocabEntry> entries) =>
      LearningVocabStore.exportMarkdown(entries);

  @override
  Future<void> close() async {
    _lifecycle?.dispose();
    _lifecycle = null;
    // Cancel the store's retry timer as soon as this account is disposed,
    // even if stopping speech is slow or fails.
    final closingStore = _store.close();
    try {
      await _speech.stop();
    } finally {
      await closingStore;
    }
  }
}

/// Parses raw text returned by macOS `DCSCopyTextDefinition` (Oxford
/// Chinese-English or New Oxford American Dictionary) into a crisp
/// [WordLookupResult] marked with [WordLookupResult.isFastLocal].
WordLookupResult? parseMacOsDictionaryDefinition(
  String queriedWord,
  String raw,
) {
  final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;

  var lemma = queriedWord.trim();
  var phonetic = '';
  var body = text;

  final pipes = text.split('|');
  if (pipes.length >= 3) {
    final head = pipes[0]
        .trim()
        .replaceAll(RegExp(r'[¹²³⁴⁵⁶⁷⁸⁹⁰\d]+$'), '')
        .trim();
    if (head.isNotEmpty) lemma = head;
    phonetic = _extractPhonetic(pipes[1]);
    body = pipes.sublist(2).join(' | ').trim();
  } else if (pipes.length == 2) {
    body = pipes[1].trim();
  }

  final posMatch = RegExp(
    r'^(?:(?:transitive|intransitive|phrasal|modal|auxiliary)\s+)?'
    r'(noun|verb|adjective|adverb|preposition|conjunction|pronoun|interjection|determiner|exclamation|abbreviation|prefix|suffix)\b[.,]?\s*',
    caseSensitive: false,
  ).firstMatch(body);
  var pos = '';
  if (posMatch != null) {
    pos = _abbreviatePos(posMatch.group(1)!.toLowerCase());
    body = body.substring(posMatch.end).trim();
  }

  final hasCjk = RegExp(r'[\u4e00-\u9fff]').hasMatch(body);
  final meanings = hasCjk ? _extractCjkMeanings(body) : _extractEnglishMeanings(body);
  if (meanings.isEmpty) return null;

  final primary = meanings.take(2).join('；');
  final extra = meanings.length > 2 ? meanings.skip(2).take(2).join('；') : '';

  return WordLookupResult(
    word: queriedWord.trim(),
    lemma: lemma,
    phonetic: phonetic,
    partOfSpeech: pos,
    contextMeaning: primary,
    commonMeaning: extra,
    notes: '',
    fromCache: true,
    isFastLocal: true,
  );
}

String _extractPhonetic(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  final ame = RegExp(r'AmE\s+([^,|;]+)').firstMatch(s);
  final bre = RegExp(r'BrE\s+([^,|;]+)').firstMatch(s);
  var picked = (ame?.group(1) ?? bre?.group(1) ?? s.split(',').first).trim();
  if (picked.isEmpty) return '';
  if (!picked.startsWith('/') && !picked.startsWith('[')) {
    picked = '/$picked/';
  }
  return picked;
}

String _abbreviatePos(String word) => switch (word) {
  'noun' => 'n.',
  'verb' => 'v.',
  'adjective' => 'adj.',
  'adverb' => 'adv.',
  'preposition' => 'prep.',
  'conjunction' => 'conj.',
  'pronoun' => 'pron.',
  'interjection' || 'exclamation' => 'interj.',
  'determiner' => 'det.',
  'abbreviation' => 'abbr.',
  _ => word,
};

List<String> _extractCjkMeanings(String body) {
  // Stop before secondary sections like PHRASES / DERIVATIVES / ORIGIN / idiomatic blocks.
  final trimmedBody = body.split(
    RegExp(r'\b(?:PHRASES|DERIVATIVES|ORIGIN|PHRASAL VERBS)\b'),
  ).first;

  // Split by circled sense numbers ① ② ③ ... or numbered senses.
  final chunks = trimmedBody
      .split(RegExp(r'[①②③④⑤⑥⑦⑧⑨⑩]|\b\d+\.\s'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty);

  final results = <String>[];
  final seen = <String>{};
  for (final chunk in chunks) {
    // Strip example clauses starting with ▸ and usage hints ‹...›.
    final beforeExample = chunk.split('▸').first.replaceAll(RegExp(r'‹[^›]*›'), '');
    // Extract Chinese definition phrases (stops cleanly before tone-marked pinyin).
    final matches = RegExp(
      r'[\u4e00-\u9fff][\u4e00-\u9fff\u3000-\u303f\uff00-\uffef；，、（）·]*',
    ).allMatches(beforeExample);
    final parts = <String>[];
    for (final m in matches) {
      final seg = m.group(0)!.replaceAll(RegExp(r'^[；，、（）·]+|[；，、（）·]+$'), '').trim();
      if (seg.isNotEmpty) parts.add(seg);
    }
    if (parts.isEmpty) continue;
    final joined = parts.join('，');
    if (seen.add(joined)) {
      results.add(joined);
      if (results.length >= 4) break;
    }
  }
  return results;
}

List<String> _extractEnglishMeanings(String body) {
  final trimmedBody = body.split(
    RegExp(r'\b(?:PHRASES|DERIVATIVES|ORIGIN|PHRASAL VERBS)\b'),
  ).first;
  final chunks = trimmedBody
      .split(RegExp(r'[①②③④⑤]|\b\d+\.\s|•\s'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty);

  final results = <String>[];
  for (final chunk in chunks) {
    final cleaned = chunk.split(RegExp(r'[:▸]')).first.trim();
    if (cleaned.isEmpty) continue;
    final capped = cleaned.length > 96 ? '${cleaned.substring(0, 96).trim()}…' : cleaned;
    results.add(capped);
    if (results.length >= 2) break;
  }
  return results;
}
