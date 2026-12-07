import 'package:flutter/foundation.dart';

/// Subtitle display / masking mode during Foreign Language Learning Mode.
enum LearningMaskMode {
  /// Show both foreign text and Chinese translation.
  bilingual,

  /// Show foreign text only (hide Chinese translation).
  foreignOnly,

  /// Hide both foreign text and Chinese translation for blind listening.
  blind,
}

/// Entry kind stored in the vocabulary & quote notebook.
enum VocabKind { word, quote }

/// Aligned bilingual subtitle cue used by Learning Mode.
@immutable
class BilingualCue {
  const BilingualCue({
    required this.id,
    required this.start,
    required this.end,
    required this.foreignText,
    this.translation,
  });

  final String id;
  final Duration start;
  final Duration end;
  final String foreignText;
  final String? translation;

  Duration get duration => end > start ? end - start : Duration.zero;
}

/// A clickable or non-clickable segment of a foreign subtitle line.
@immutable
class LearningToken {
  const LearningToken({
    required this.text,
    this.lookupWord,
    required this.isWord,
    required this.startOffset,
    required this.endOffset,
  });

  final String text;
  final String? lookupWord;
  final bool isWord;
  final int startOffset;
  final int endOffset;
}

/// Exam word lists from ECDICT tags, declared in display order.
enum ExamTag {
  gre('GRE'),
  toefl('托福'),
  ielts('雅思'),
  cet6('六级'),
  cet4('四级'),
  ky('考研'),
  gk('高考'),
  zk('中考');

  const ExamTag(this.label);
  final String label;

  static ExamTag? fromName(String raw) {
    final norm = raw.trim().toLowerCase();
    return ExamTag.values.where((t) => t.name == norm).firstOrNull;
  }
}

const Set<ExamTag> defaultLearningFocusTags = {
  ExamTag.gre,
  ExamTag.toefl,
  ExamTag.ielts,
};

/// The exam tags of a word the user chose to see, in [ExamTag] order.
List<ExamTag> visibleExamTags(Iterable<ExamTag> tags, Set<ExamTag> focus) {
  final present = tags.toSet();
  return [
    for (final t in ExamTag.values)
      if (present.contains(t) && focus.contains(t)) t,
  ];
}

/// Plain-language band for a corpus frequency rank (1 = most common).
String? frequencyBandLabel(int? rank) {
  if (rank == null || rank <= 0) return null;
  if (rank <= 3000) return '高频';
  if (rank <= 10000) return '常用';
  if (rank <= 30000) return '进阶';
  return '少见';
}

/// One inflected form such as 过去式 → perceived, or 原形 → good.
@immutable
class WordForm {
  const WordForm({required this.label, required this.form});

  final String label;
  final String form;

  Map<String, dynamic> toJson() => {'label': label, 'form': form};

  static List<WordForm> listFromJson(Object? raw) => [
    for (final item in (raw is List ? raw : const []))
      if (item is Map &&
          (item['form'] ?? '').toString().trim().isNotEmpty)
        WordForm(
          label: (item['label'] ?? '').toString().trim(),
          form: item['form'].toString().trim(),
        ),
  ];
}

/// Example sentence with its Chinese translation.
@immutable
class WordExample {
  const WordExample({required this.en, this.zh = ''});

  final String en;
  final String zh;

  Map<String, dynamic> toJson() => {'en': en, 'zh': zh};

  static List<WordExample> listFromJson(Object? raw) => [
    for (final item in (raw is List ? raw : const []))
      if (item is Map && (item['en'] ?? '').toString().trim().isNotEmpty)
        WordExample(
          en: item['en'].toString().trim(),
          zh: (item['zh'] ?? '').toString().trim(),
        )
      else if (item is String && item.trim().isNotEmpty)
        WordExample(en: item.trim()),
  ];
}

List<String> _stringList(Object? raw) => [
  for (final item in (raw is List ? raw : const []))
    if (item != null && item.toString().trim().isNotEmpty) item.toString().trim(),
];

List<ExamTag> _examTagList(Object? raw) => [
  for (final item in (raw is List ? raw : const []))
    ?ExamTag.fromName(item.toString()),
];

/// Word lookup result from the bundled dictionary, the macOS dictionary or AI.
///
/// Local results ([isFastLocal]) carry dictionary facts (tags, stars, rank,
/// forms). AI results carry the in-context meaning, collocations, synonyms,
/// antonyms and examples.
@immutable
class WordLookupResult {
  const WordLookupResult({
    required this.word,
    required this.lemma,
    required this.phonetic,
    required this.partOfSpeech,
    required this.contextMeaning,
    required this.commonMeaning,
    this.notes = '',
    this.fromCache = false,
    this.isFastLocal = false,
    this.examTags = const [],
    this.collins = 0,
    this.oxford3000 = false,
    this.frequencyRank,
    this.forms = const [],
    this.collocations = const [],
    this.synonyms = const [],
    this.antonyms = const [],
    this.examples = const [],
  });

  final String word;
  final String lemma;
  final String phonetic;
  final String partOfSpeech;
  final String contextMeaning;
  final String commonMeaning;
  final String notes;
  final bool fromCache;
  final bool isFastLocal;
  final List<ExamTag> examTags;

  /// Collins stars, 0–5.
  final int collins;
  final bool oxford3000;

  /// Contemporary corpus rank (ECDICT frq, else bnc); null when unknown.
  final int? frequencyRank;
  final List<WordForm> forms;
  final List<String> collocations;
  final List<String> synonyms;
  final List<String> antonyms;
  final List<WordExample> examples;

  Map<String, dynamic> toJson() => {
    'word': word,
    'lemma': lemma,
    'phonetic': phonetic,
    'partOfSpeech': partOfSpeech,
    'contextMeaning': contextMeaning,
    'commonMeaning': commonMeaning,
    'notes': notes,
    'collocations': collocations,
    'synonyms': synonyms,
    'antonyms': antonyms,
    'examples': [for (final e in examples) e.toJson()],
  };

  factory WordLookupResult.fromJson(
    Map<String, dynamic> json, {
    bool fromCache = false,
  }) => WordLookupResult(
    word: (json['word'] ?? '').toString(),
    lemma: (json['lemma'] ?? json['word'] ?? '').toString(),
    phonetic: (json['phonetic'] ?? '').toString(),
    partOfSpeech: (json['partOfSpeech'] ?? json['pos'] ?? '').toString(),
    contextMeaning: (json['contextMeaning'] ?? json['meaning'] ?? '').toString(),
    commonMeaning: (json['commonMeaning'] ?? '').toString(),
    notes: (json['notes'] ?? '').toString(),
    fromCache: fromCache,
    collocations: _stringList(json['collocations']),
    synonyms: _stringList(json['synonyms']),
    antonyms: _stringList(json['antonyms']),
    examples: WordExample.listFromJson(json['examples']),
  );
}

/// Key expression highlighted inside a sentence breakdown.
@immutable
class SentenceKeyPhrase {
  const SentenceKeyPhrase({required this.phrase, required this.meaning});

  final String phrase;
  final String meaning;

  Map<String, dynamic> toJson() => {'phrase': phrase, 'meaning': meaning};

  factory SentenceKeyPhrase.fromJson(Map<String, dynamic> json) =>
      SentenceKeyPhrase(
        phrase: (json['phrase'] ?? '').toString(),
        meaning: (json['meaning'] ?? '').toString(),
      );
}

/// AI grammar, idiom, and nuance breakdown for an entire dialogue line.
@immutable
class SentenceAnalysisResult {
  const SentenceAnalysisResult({
    required this.sentence,
    required this.translation,
    required this.structure,
    this.keyPhrases = const [],
    this.notes = '',
    this.fromCache = false,
  });

  final String sentence;
  final String translation;
  final String structure;
  final List<SentenceKeyPhrase> keyPhrases;
  final String notes;
  final bool fromCache;

  SentenceAnalysisResult copyWith({bool? fromCache}) => SentenceAnalysisResult(
    sentence: sentence,
    translation: translation,
    structure: structure,
    keyPhrases: keyPhrases,
    notes: notes,
    fromCache: fromCache ?? this.fromCache,
  );

  Map<String, dynamic> toJson() => {
    'sentence': sentence,
    'translation': translation,
    'structure': structure,
    'keyPhrases': [for (final p in keyPhrases) p.toJson()],
    'notes': notes,
  };

  factory SentenceAnalysisResult.fromJson(
    Map<String, dynamic> json, {
    bool fromCache = false,
  }) => SentenceAnalysisResult(
    sentence: (json['sentence'] ?? '').toString(),
    translation: (json['translation'] ?? '').toString(),
    structure: (json['structure'] ?? '').toString(),
    keyPhrases: [
      for (final raw in (json['keyPhrases'] as List? ?? const []))
        if (raw is Map) SentenceKeyPhrase.fromJson(Map<String, dynamic>.from(raw)),
    ],
    notes: (json['notes'] ?? '').toString(),
    fromCache: fromCache,
  );
}

/// Saved word or dialogue quote bound to a specific film/episode timestamp.
@immutable
class VocabEntry {
  const VocabEntry({
    required this.id,
    this.kind = VocabKind.word,
    required this.word,
    this.phonetic = '',
    this.partOfSpeech = '',
    required this.meaning,
    this.notes = '',
    required this.sentenceForeign,
    this.sentenceTranslation,
    required this.itemId,
    required this.itemTitle,
    this.seasonNumber,
    this.episodeNumber,
    required this.timestamp,
    this.mastered = false,
    this.reviewCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.clip,
    this.contextMeaning = '',
    this.examTags = const [],
    this.collins = 0,
    this.oxford3000 = false,
    this.frequencyRank,
    this.forms = const [],
    this.collocations = const [],
    this.synonyms = const [],
    this.antonyms = const [],
    this.examples = const [],
  });

  final String id;
  final VocabKind kind;
  final String word;
  final String phonetic;
  final String partOfSpeech;
  final String meaning;
  final String notes;
  final String sentenceForeign;
  final String? sentenceTranslation;
  final String itemId;
  final String itemTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final Duration timestamp;
  final bool mastered;
  final int reviewCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final String? clip;

  /// AI meaning of the word in [sentenceForeign].
  final String contextMeaning;
  final List<ExamTag> examTags;
  final int collins;
  final bool oxford3000;
  final int? frequencyRank;
  final List<WordForm> forms;
  final List<String> collocations;
  final List<String> synonyms;
  final List<String> antonyms;
  final List<WordExample> examples;

  bool get hasLocalDetails =>
      examTags.isNotEmpty ||
      collins > 0 ||
      oxford3000 ||
      frequencyRank != null ||
      forms.isNotEmpty;

  bool get hasAiDetails =>
      contextMeaning.isNotEmpty ||
      collocations.isNotEmpty ||
      synonyms.isNotEmpty ||
      antonyms.isNotEmpty ||
      examples.isNotEmpty;

  /// Merges a lookup into this entry: a local result fills dictionary facts,
  /// an AI result fills the in-context explanation. Existing basics are kept.
  VocabEntry withLookup(WordLookupResult r) {
    final dictMeaning = [r.contextMeaning, r.commonMeaning]
        .where((m) => m.trim().isNotEmpty)
        .join('\n');
    final base = copyWith(
      phonetic: phonetic.isEmpty ? r.phonetic : null,
      partOfSpeech: partOfSpeech.isEmpty ? r.partOfSpeech : null,
      meaning: meaning.isEmpty
          ? (r.isFastLocal
                ? dictMeaning
                : (r.contextMeaning.isNotEmpty ? r.contextMeaning : r.commonMeaning))
          : null,
      notes: notes.isEmpty && r.notes.isNotEmpty ? r.notes : null,
    );
    if (r.isFastLocal) {
      return base.copyWith(
        examTags: r.examTags,
        collins: r.collins,
        oxford3000: r.oxford3000,
        frequencyRank: r.frequencyRank,
        forms: r.forms,
      );
    }
    return base.copyWith(
      contextMeaning: r.contextMeaning,
      collocations: r.collocations,
      synonyms: r.synonyms,
      antonyms: r.antonyms,
      examples: r.examples,
    );
  }

  String get normalizedWord => normalizeLearningWord(word);

  String get episodeLabel {
    if (seasonNumber != null && episodeNumber != null) {
      final s = seasonNumber!.toString().padLeft(2, '0');
      final e = episodeNumber!.toString().padLeft(2, '0');
      return 'S${s}E$e';
    }
    if (episodeNumber != null) {
      return '第 ${episodeNumber!} 集';
    }
    return '';
  }

  static const _keepField = Object();

  VocabEntry copyWith({
    String? id,
    VocabKind? kind,
    String? word,
    String? phonetic,
    String? partOfSpeech,
    String? meaning,
    String? notes,
    String? sentenceForeign,
    String? sentenceTranslation,
    String? itemId,
    String? itemTitle,
    int? seasonNumber,
    int? episodeNumber,
    Duration? timestamp,
    bool? mastered,
    int? reviewCount,
    DateTime? createdAt,
    DateTime? updatedAt,
    Object? deletedAt = _keepField,
    Object? clip = _keepField,
    String? contextMeaning,
    List<ExamTag>? examTags,
    int? collins,
    bool? oxford3000,
    int? frequencyRank,
    List<WordForm>? forms,
    List<String>? collocations,
    List<String>? synonyms,
    List<String>? antonyms,
    List<WordExample>? examples,
  }) => VocabEntry(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    word: word ?? this.word,
    phonetic: phonetic ?? this.phonetic,
    partOfSpeech: partOfSpeech ?? this.partOfSpeech,
    meaning: meaning ?? this.meaning,
    notes: notes ?? this.notes,
    sentenceForeign: sentenceForeign ?? this.sentenceForeign,
    sentenceTranslation: sentenceTranslation ?? this.sentenceTranslation,
    itemId: itemId ?? this.itemId,
    itemTitle: itemTitle ?? this.itemTitle,
    seasonNumber: seasonNumber ?? this.seasonNumber,
    episodeNumber: episodeNumber ?? this.episodeNumber,
    timestamp: timestamp ?? this.timestamp,
    mastered: mastered ?? this.mastered,
    reviewCount: reviewCount ?? this.reviewCount,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: identical(deletedAt, _keepField)
        ? this.deletedAt
        : deletedAt as DateTime?,
    clip: identical(clip, _keepField) ? this.clip : clip as String?,
    contextMeaning: contextMeaning ?? this.contextMeaning,
    examTags: examTags ?? this.examTags,
    collins: collins ?? this.collins,
    oxford3000: oxford3000 ?? this.oxford3000,
    frequencyRank: frequencyRank ?? this.frequencyRank,
    forms: forms ?? this.forms,
    collocations: collocations ?? this.collocations,
    synonyms: synonyms ?? this.synonyms,
    antonyms: antonyms ?? this.antonyms,
    examples: examples ?? this.examples,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'word': word,
    'phonetic': phonetic,
    'partOfSpeech': partOfSpeech,
    'meaning': meaning,
    'notes': notes,
    'sentenceForeign': sentenceForeign,
    'sentenceTranslation': sentenceTranslation,
    'itemId': itemId,
    'itemTitle': itemTitle,
    'seasonNumber': seasonNumber,
    'episodeNumber': episodeNumber,
    'timestampMs': timestamp.inMilliseconds,
    'mastered': mastered,
    'reviewCount': reviewCount,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
    if (clip != null) 'clip': clip,
    if (contextMeaning.isNotEmpty) 'contextMeaning': contextMeaning,
    if (examTags.isNotEmpty) 'examTags': [for (final t in examTags) t.name],
    if (collins > 0) 'collins': collins,
    if (oxford3000) 'oxford3000': true,
    if (frequencyRank != null) 'frequencyRank': frequencyRank,
    if (forms.isNotEmpty) 'forms': [for (final f in forms) f.toJson()],
    if (collocations.isNotEmpty) 'collocations': collocations,
    if (synonyms.isNotEmpty) 'synonyms': synonyms,
    if (antonyms.isNotEmpty) 'antonyms': antonyms,
    if (examples.isNotEmpty) 'examples': [for (final e in examples) e.toJson()],
  };

  factory VocabEntry.fromJson(Map<String, dynamic> json) {
    final created = DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final updated = DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
        created;
    return VocabEntry(
      id: (json['id'] ?? '').toString(),
      kind: VocabKind.values.where((k) => k.name == json['kind']).firstOrNull ??
          VocabKind.word,
      word: (json['word'] ?? '').toString(),
      phonetic: (json['phonetic'] ?? '').toString(),
      partOfSpeech: (json['partOfSpeech'] ?? '').toString(),
      meaning: (json['meaning'] ?? '').toString(),
      notes: (json['notes'] ?? '').toString(),
      sentenceForeign: (json['sentenceForeign'] ?? '').toString(),
      sentenceTranslation: json['sentenceTranslation'] as String?,
      itemId: (json['itemId'] ?? '').toString(),
      itemTitle: (json['itemTitle'] ?? '').toString(),
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
      timestamp: Duration(
        milliseconds: (json['timestampMs'] as num?)?.toInt() ?? 0,
      ),
      mastered: json['mastered'] == true,
      reviewCount: (json['reviewCount'] as num?)?.toInt() ?? 0,
      createdAt: created,
      updatedAt: updated,
      deletedAt: json['deletedAt'] == null
          ? null
          : DateTime.parse(json['deletedAt'] as String),
      clip: json['clip'] as String?,
      contextMeaning: (json['contextMeaning'] ?? '').toString(),
      examTags: _examTagList(json['examTags']),
      collins: (json['collins'] as num?)?.toInt() ?? 0,
      oxford3000: json['oxford3000'] == true,
      frequencyRank: (json['frequencyRank'] as num?)?.toInt(),
      forms: WordForm.listFromJson(json['forms']),
      collocations: _stringList(json['collocations']),
      synonyms: _stringList(json['synonyms']),
      antonyms: _stringList(json['antonyms']),
      examples: WordExample.listFromJson(json['examples']),
    );
  }
}

/// Normalizes a word for case-insensitive matching and lookup cache keys.
String normalizeLearningWord(String raw) =>
    raw.trim().replaceAll(RegExp(r'^[\p{P}\p{S}\s]+|[\p{P}\p{S}\s]+$', unicode: true), '').toLowerCase();

/// Per-(server, user) Foreign Language Assisted Learning service contract.
abstract interface class EmbyViewLearning {
  List<VocabEntry> get vocab;
  Stream<List<VocabEntry>> get vocabChanges;

  Future<void> load();

  bool containsWord(String word, {String? itemId});

  VocabEntry? findWord(String word, {String? itemId});

  /// Local lookup: the bundled ECDICT for English (or unknown language), then
  /// the macOS system dictionary. Returns null when neither knows the word.
  Future<WordLookupResult?> lookupWordFast(String word, {String? language});

  /// AI lookup in the sentence context; for a local hit it supplies the
  /// in-context meaning, collocations, synonyms/antonyms and examples.
  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  });

  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  });

  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  });

  Future<VocabEntry> saveVocab(VocabEntry entry);

  /// Rewrites entry [id] with [update] if it is still in the notebook.
  Future<void> updateVocab(String id, VocabEntry Function(VocabEntry) update);

  Future<void> setMastered(String id, bool mastered);

  Future<void> removeVocab(String id);

  Future<void> speak(String text, {String? language});

  Future<void> stopSpeaking();

  String exportAnkiTsv(Iterable<VocabEntry> entries);

  String exportMarkdown(Iterable<VocabEntry> entries);

  Future<void> close();
}

/// Optional platform capture of the original audio for a subtitle time range.
/// Returns null when capture is unavailable (e.g. audio passthrough).
abstract interface class ClipCapturer {
  Future<Uint8List?> capture({required Duration start, required Duration end});
}

/// State of the local vocabulary replica and its NAS mirror.
enum VocabSyncState { localOnly, synced, pending, failed }

final class VocabSyncStatus {
  const VocabSyncStatus(this.state, {this.reason});
  final VocabSyncState state;
  final String? reason;
}

/// Optional NAS notebook capabilities; the core learning interface is unchanged.
abstract interface class VocabSyncCapability {
  Stream<VocabSyncStatus> get syncStatus;
  VocabSyncStatus get currentSyncStatus;
  Future<String> writeClip(String entryId, Uint8List bytes);
  Future<Uint8List> readClip(String fileName);
}
