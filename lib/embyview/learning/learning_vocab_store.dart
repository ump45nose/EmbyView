import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../contracts/common.dart';
import '../contracts/learning.dart';

/// Per-(server, user) local JSON store for saved vocabulary words and quotes.
final class LearningVocabStore {
  LearningVocabStore({required Future<Directory> Function() storageDirectory})
    : _storageDirectory = storageDirectory;

  final Future<Directory> Function() _storageDirectory;
  final _changes = StreamController<List<VocabEntry>>.broadcast();
  final List<VocabEntry> _entries = [];
  Future<void>? _loadFuture;
  Future<void> _pendingWrites = Future.value();
  Future<void>? _closeFuture;
  bool _closed = false;

  List<VocabEntry> get entries => List.unmodifiable(_entries);
  Stream<List<VocabEntry>> get changes => _changes.stream;

  Future<void> load() => _loadFuture ??= _loadFromDisk();

  Future<File> _vocabFile() async {
    final dir = await _storageDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/vocab.json');
  }

  Future<void> _loadFromDisk() async {
    try {
      final file = await _vocabFile();
      if (await FileSystemEntity.type(file.path) ==
          FileSystemEntityType.notFound) {
        return;
      }
      final decoded = jsonDecode(await file.readAsString());
      final list = decoded is Map ? decoded['entries'] : decoded;
      if (list is! List ||
          (decoded is Map &&
              decoded['version'] != null &&
              decoded['version'] != 1)) {
        throw const FormatException('Unsupported vocabulary format');
      }
      final loaded = <VocabEntry>[
        for (final item in list)
          VocabEntry.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
      loaded.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _publish(loaded);
    } catch (_) {
      // Never treat an unreadable existing notebook as empty: doing so would
      // overwrite the only copy on the next save. A later load can retry.
      _loadFuture = null;
      throw const EmbyViewFailure(
        '无法读取生词本，已有记录未被覆盖，请重试。',
        code: 'learning_vocab_load',
        retryable: true,
      );
    }
  }

  Future<void> _persist(List<VocabEntry> entries) async {
    Directory? temp;
    try {
      final file = await _vocabFile();
      // A same-filesystem rename replaces the existing notebook atomically.
      temp = await file.parent.createTemp('.vocab-');
      final tmp = File('${temp.path}/vocab.json');
      await tmp.writeAsString(
        jsonEncode({
          'version': 1,
          'entries': [for (final e in entries) e.toJson()],
        }),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (_) {
      throw const EmbyViewFailure(
        '生词本写入失败，记录未更改，请重试。',
        code: 'learning_vocab_write',
        retryable: true,
      );
    } finally {
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {
          // Failure to remove a temporary file does not undo a committed write.
        }
      }
    }
  }

  void _publish(List<VocabEntry> entries) {
    _entries
      ..clear()
      ..addAll(entries);
    if (!_closed && !_changes.isClosed) {
      _changes.add(List.unmodifiable(_entries));
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    if (_closed) {
      return Future.error(const EmbyViewFailure('当前生词本已关闭，请重新打开。'));
    }
    // Each operation computes its candidate from the last committed state.
    // Return its own failure to the caller without poisoning later operations.
    final result = _pendingWrites.then((_) => operation());
    _pendingWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _commit(List<VocabEntry> next) async {
    await _persist(next);
    _publish(next);
  }

  bool containsWord(String word, {String? itemId}) =>
      findWord(word, itemId: itemId) != null;

  VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    if (norm.isEmpty) return null;
    for (final entry in _entries) {
      if (entry.kind != VocabKind.word) continue;
      if (entry.normalizedWord != norm) continue;
      if (itemId != null && entry.itemId != itemId) continue;
      return entry;
    }
    return null;
  }

  Future<VocabEntry> upsert(VocabEntry entry) => _enqueue(() async {
    await load();
    final next = List<VocabEntry>.of(_entries);
    final norm = entry.normalizedWord;
    final idx = next.indexWhere(
      (e) =>
          e.id == entry.id ||
          (e.kind == entry.kind &&
              e.itemId == entry.itemId &&
              norm.isNotEmpty &&
              e.normalizedWord == norm),
    );
    final saved = idx >= 0
        ? entry.copyWith(
            id: next[idx].id,
            createdAt: next[idx].createdAt,
            mastered: next[idx].mastered,
            reviewCount: next[idx].reviewCount,
            updatedAt: DateTime.now().toUtc(),
          )
        : entry;
    if (idx >= 0) {
      next[idx] = saved;
    } else {
      next.insert(0, saved);
    }
    next.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _commit(next);
    return saved;
  });

  /// Applies [update] to entry [id]; a removed entry stays removed.
  Future<void> update(String id, VocabEntry Function(VocabEntry) update) =>
      _enqueue(() async {
        await load();
        final idx = _entries.indexWhere((e) => e.id == id);
        if (idx < 0) return;
        final next = List<VocabEntry>.of(_entries);
        next[idx] = update(next[idx]).copyWith(
          id: id,
          updatedAt: DateTime.now().toUtc(),
        );
        await _commit(next);
      });

  Future<void> setMastered(String id, bool mastered) => _enqueue(() async {
    await load();
    final next = List<VocabEntry>.of(_entries);
    final idx = next.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    final cur = next[idx];
    next[idx] = cur.copyWith(
      mastered: mastered,
      reviewCount: cur.reviewCount + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    await _commit(next);
  });

  Future<void> remove(String id) => _enqueue(() async {
    await load();
    final next = List<VocabEntry>.of(_entries)..removeWhere((e) => e.id == id);
    if (next.length == _entries.length) return;
    await _commit(next);
  });

  static String formatTimestamp(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String _formsText(List<WordForm> forms) =>
      forms.map((f) => '${f.label} ${f.form}').join('，');

  /// Exports entries as Anki-ready 6-column UTF-8 TSV:
  /// Front (Word) | Phonetic & POS | Meaning | Context Sentence |
  /// Source & Notes | Exam tags, word forms & examples
  static String exportAnkiTsv(Iterable<VocabEntry> entries) {
    String clean(String v) => v
        .replaceAll('\t', ' ')
        .replaceAll('\r\n', '<br>')
        .replaceAll('\n', '<br>')
        .trim();
    final buf = StringBuffer();
    for (final e in entries) {
      final phonPos = [
        if (e.phonetic.trim().isNotEmpty) e.phonetic.trim(),
        if (e.partOfSpeech.trim().isNotEmpty) e.partOfSpeech.trim(),
      ].join(' ');
      final sentence = [
        e.sentenceForeign.trim(),
        if (e.sentenceTranslation?.trim().isNotEmpty == true)
          e.sentenceTranslation!.trim(),
      ].where((s) => s.isNotEmpty).join('<br>');
      final source = [
        e.itemTitle.trim(),
        if (e.episodeLabel.isNotEmpty) e.episodeLabel,
        formatTimestamp(e.timestamp),
        if (e.notes.trim().isNotEmpty) e.notes.trim(),
      ].where((s) => s.isNotEmpty).join(' · ');
      final details = [
        if (e.examTags.isNotEmpty) e.examTags.map((t) => t.label).join(' '),
        if (e.forms.isNotEmpty) _formsText(e.forms),
        for (final x in e.examples) x.zh.isEmpty ? x.en : '${x.en} ${x.zh}',
      ].join('<br>');
      buf.writeln(
        [
          clean(e.word),
          clean(phonPos),
          clean(e.meaning),
          clean(sentence),
          clean(source),
          clean(details),
        ].join('\t'),
      );
    }
    return buf.toString();
  }

  /// Exports entries as structured Markdown with film context & timestamps.
  static String exportMarkdown(Iterable<VocabEntry> entries) {
    final list = entries.toList(growable: false);
    final buf = StringBuffer()
      ..writeln('# EmbyView 生词本')
      ..writeln()
      ..writeln('> 共 ${list.length} 条记录')
      ..writeln();
    for (final e in list) {
      final status = e.mastered ? '已掌握' : '待复习';
      final meta = [
        if (e.phonetic.trim().isNotEmpty) '`${e.phonetic.trim()}`',
        if (e.partOfSpeech.trim().isNotEmpty) '*${e.partOfSpeech.trim()}*',
        status,
      ].join(' · ');
      buf.writeln('## ${e.word}');
      if (meta.isNotEmpty) buf.writeln('- $meta');
      if (e.meaning.trim().isNotEmpty) {
        buf.writeln('- **释义**：${e.meaning.trim().replaceAll('\n', '；')}');
      }
      if (e.examTags.isNotEmpty) {
        buf.writeln('- **考试**：${e.examTags.map((t) => t.label).join(' ')}');
      }
      if (e.forms.isNotEmpty) buf.writeln('- **词形**：${_formsText(e.forms)}');
      if (e.sentenceForeign.trim().isNotEmpty) {
        buf.writeln('- **原句**：${e.sentenceForeign.trim()}');
      }
      if (e.sentenceTranslation?.trim().isNotEmpty == true) {
        buf.writeln('- **译文**：${e.sentenceTranslation!.trim()}');
      }
      final source = [
        e.itemTitle.trim(),
        if (e.episodeLabel.isNotEmpty) e.episodeLabel,
        formatTimestamp(e.timestamp),
      ].where((s) => s.isNotEmpty).join(' · ');
      if (source.isNotEmpty) buf.writeln('- **出处**：$source');
      if (e.notes.trim().isNotEmpty) buf.writeln('- **笔记**：${e.notes.trim()}');
      if (e.examples.isNotEmpty) {
        buf.writeln('- **例句**：');
        for (final x in e.examples) {
          buf.writeln('  - ${x.en}${x.zh.isEmpty ? '' : ' — ${x.zh}'}');
        }
      }
      buf.writeln();
    }
    return buf.toString();
  }

  Future<void> close() => _closeFuture ??= _drainAndClose();

  Future<void> _drainAndClose() async {
    _closed = true;
    await _pendingWrites;
    await _loadFuture?.catchError((_) {});
    await _changes.close();
  }
}
