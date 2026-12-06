import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../contracts/common.dart';
import '../contracts/internal/media_directory.dart';
import '../contracts/learning.dart';

enum VocabSyncState { localOnly, synced, pending, failed }

final class VocabSyncStatus {
  const VocabSyncStatus(this.state, {this.reason});
  final VocabSyncState state;
  final String? reason;
}

/// Per-(server, user) complete local replica and shared NAS notebook.
final class LearningVocabStore {
  LearningVocabStore({
    required this._storageDirectory,
    String? profileScopeId,
    MediaDirectoryProvider? mediaDirectory,
    this._isMediaDirectoryConfigured,
  }) : _mediaDirectory = mediaDirectory,
       _sharedDirectory = profileScopeId == null
           ? null
           : '.embyview/vocab/$profileScopeId',
       _status = VocabSyncStatus(
         mediaDirectory == null
             ? VocabSyncState.localOnly
             : VocabSyncState.pending,
       ) {
    if (mediaDirectory != null) {
      final parts = profileScopeId?.split('/');
      if (parts == null ||
          parts.length != 2 ||
          parts.any((p) => !_safeName(p))) {
        throw ArgumentError('Expected encoded server/user profile scope');
      }
    }
  }

  final Future<Directory> Function() _storageDirectory;
  final MediaDirectoryProvider? _mediaDirectory;
  final bool Function()? _isMediaDirectoryConfigured;
  final String? _sharedDirectory;
  final _changes = StreamController<List<VocabEntry>>.broadcast();
  final _syncStatuses = StreamController<VocabSyncStatus>.broadcast();
  VocabSyncStatus _status;
  final List<VocabEntry> _entries = [];
  bool _loaded = false;
  bool _needsUpgrade = false;
  bool _syncDue = false;
  bool _hasUnpushedChanges = false;
  String? _lastSyncedDigest;
  Timer? _syncTimer;
  Timer? _retryTimer;
  int _retryGeneration = 0;
  static const _initialRetrySeconds = 30;
  static const _maxRetrySeconds = 300;
  int _retrySeconds = _initialRetrySeconds;
  Future<void> _pendingWrites = Future.value();
  Future<void>? _closeFuture;
  bool _closed = false;

  List<VocabEntry> get entries =>
      List.unmodifiable(_entries.where((e) => e.deletedAt == null));
  Stream<List<VocabEntry>> get changes => _changes.stream;
  Stream<VocabSyncStatus> get syncStatus => _syncStatuses.stream;
  VocabSyncStatus get currentSyncStatus => _status;

  Future<void> load() => _enqueue(() async {
    await _ensureLocalLoaded();
    await _sync();
  });

  Future<void> _ensureLocalLoaded() async {
    if (_loaded) return;
    await _loadFromDisk();
    _loaded = true;
  }

  static bool _safeName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains(RegExp(r'[/\\:\x00-\x1f]'));

  static ({List<VocabEntry> entries, bool version2}) _decode(String text) {
    final decoded = jsonDecode(text);
    final version = decoded is Map ? decoded['version'] : null;
    final list = decoded is Map ? decoded['entries'] : decoded;
    if (list is! List || (version != null && version != 1 && version != 2)) {
      throw const FormatException('Unsupported vocabulary format');
    }
    final entries = <VocabEntry>[];
    for (final item in list) {
      if (item is! Map ||
          item['id'] is! String ||
          (item['id'] as String).isEmpty) {
        throw const FormatException('Invalid vocabulary entry');
      }
      if (version == 2 &&
          (DateTime.tryParse('${item['createdAt']}') == null ||
              DateTime.tryParse('${item['updatedAt']}') == null)) {
        throw const FormatException('Invalid vocabulary timestamp');
      }
      entries.add(VocabEntry.fromJson(Map<String, dynamic>.from(item)));
    }
    _sort(entries);
    return (entries: entries, version2: version == 2);
  }

  static void _sort(List<VocabEntry> entries) => entries.sort((a, b) {
    final byDate = b.createdAt.compareTo(a.createdAt);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });

  static String _encode(List<VocabEntry> entries) => jsonEncode({
    'version': 2,
    'entries': [for (final e in entries) e.toJson()],
  });

  static bool _sameWord(VocabEntry a, VocabEntry b) =>
      a.kind == VocabKind.word &&
      b.kind == VocabKind.word &&
      a.itemId == b.itemId &&
      a.normalizedWord.isNotEmpty &&
      a.normalizedWord == b.normalizedWord;

  static VocabEntry _mergeEntry(VocabEntry a, VocabEntry b) {
    final created = a.createdAt.compareTo(b.createdAt);
    final earliest = created < 0 || (created == 0 && a.id.compareTo(b.id) <= 0)
        ? a
        : b;
    final updated = a.updatedAt.compareTo(b.updatedAt);
    // A deterministic tie-break prevents alternating writes; deletion wins
    // the exact same timestamp rather than accidentally reviving a record.
    final aWins =
        updated > 0 ||
        (updated == 0 &&
            ((a.deletedAt != null) != (b.deletedAt != null)
                ? a.deletedAt != null
                : jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson())) >=
                      0));
    final winner = aWins ? a : b;
    final loser = aWins ? b : a;
    return winner.copyWith(
      id: earliest.id,
      createdAt: earliest.createdAt,
      reviewCount: a.reviewCount > b.reviewCount
          ? a.reviewCount
          : b.reviewCount,
      clip: winner.clip?.isNotEmpty == true ? winner.clip : loser.clip,
    );
  }

  static List<VocabEntry> _merge(
    List<VocabEntry> local,
    List<VocabEntry> remote,
  ) {
    final byId = <String, VocabEntry>{};
    for (final e in [...local, ...remote]) {
      final previous = byId[e.id];
      byId[e.id] = previous == null ? e : _mergeEntry(previous, e);
    }
    final byWord = <(String, String), VocabEntry>{};
    final result = <VocabEntry>[];
    for (final e in byId.values) {
      if (e.kind != VocabKind.word || e.normalizedWord.isEmpty) {
        result.add(e);
        continue;
      }
      final key = (e.itemId, e.normalizedWord);
      final previous = byWord[key];
      byWord[key] = previous == null ? e : _mergeEntry(previous, e);
    }
    result.addAll(byWord.values);
    _sort(result);
    return result;
  }

  void _setStatus(VocabSyncState state, {String? reason}) {
    if (_status.state == state && _status.reason == reason) return;
    _status = VocabSyncStatus(state, reason: reason);
    if (!_syncStatuses.isClosed) _syncStatuses.add(_status);
  }

  // Walk parents one at a time: LocalMediaDirectory rejects lookups beneath
  // missing parents. Do not create anything before validating an existing file.
  Future<bool> _directoryExists(
    MediaDirectory root,
    String directory, {
    bool create = false,
  }) async {
    var path = '';
    for (final part in directory.split('/')) {
      path = path.isEmpty ? part : '$path/$part';
      final type = await root.type(path);
      if (type == MediaEntryKind.missing) {
        if (!create) return false;
        await root.createDirectory(path);
      } else if (type != MediaEntryKind.directory) {
        throw const FormatException('Invalid vocabulary directory');
      }
    }
    return true;
  }

  Future<void> _sync() async {
    _syncTimer?.cancel();
    _syncTimer = null;
    _syncDue = false;
    _cancelRetry();
    final provider = _mediaDirectory;
    if (provider == null) {
      _setStatus(VocabSyncState.localOnly);
      _retrySeconds = _initialRetrySeconds;
      return;
    }
    try {
      final root = await provider();
      final directory = _sharedDirectory!;
      final path = '$directory/vocab.json';
      final exists = await _directoryExists(root, directory);
      final type = exists ? await root.type(path) : MediaEntryKind.missing;
      final List<VocabEntry> remote;
      var remoteV2 = false;
      if (type == MediaEntryKind.missing) {
        remote = [];
      } else if (type == MediaEntryKind.file) {
        final bytes = await root.read(path);
        final decoded = _decode(utf8.decode(bytes));
        remote = decoded.entries;
        remoteV2 = decoded.version2;
      } else {
        throw const FormatException('Invalid vocabulary file');
      }
      final merged = _merge(_entries, remote);
      final encoded = _encode(merged);
      final remoteContentChanged = encoded != _encode(remote);
      if (!remoteV2 || remoteContentChanged) {
        // Even a previously synced local copy may need to heal a lost NAS
        // write. If this upload fails, keep retrying the outstanding data.
        if (remoteContentChanged && _entries.isNotEmpty) {
          _hasUnpushedChanges = true;
        }
        if (root.status.writable == false) {
          _setStatus(VocabSyncState.failed, reason: 'NAS 媒体目录只读，未能同步生词。');
          return;
        }
        await _directoryExists(root, directory, create: true);
        await root.writeAtomic(path, Uint8List.fromList(utf8.encode(encoded)));
      }
      // At this point all local records are present on NAS, regardless of
      // whether updating the local copy subsequently succeeds.
      _hasUnpushedChanges = false;
      if (_needsUpgrade || encoded != _encode(_entries)) {
        await _persist(merged);
        _needsUpgrade = false;
        if (encoded != _encode(_entries)) _publish(merged);
      }
      await _rememberSynced(encoded);
      _setStatus(VocabSyncState.synced);
    } on FormatException {
      _setStatus(VocabSyncState.failed, reason: 'NAS 生词本格式损坏，未覆盖原文件。');
    } on TypeError {
      _setStatus(VocabSyncState.failed, reason: 'NAS 生词本格式损坏，未覆盖原文件。');
    } catch (error) {
      // Both directory implementations report read-only with this code.
      // A Mac mount can also become read-only after it was authorized.
      if ((error is EmbyViewFailure &&
              error.code == 'subtitle_folder_read_only') ||
          (error is FileSystemException &&
              const {1, 13, 30}.contains(error.osError?.errorCode))) {
        _setStatus(VocabSyncState.failed, reason: 'NAS 媒体目录不可写，未能同步生词。');
      } else if (error is EmbyViewFailure &&
          error.code == 'learning_vocab_write') {
        _setStatus(VocabSyncState.failed, reason: error.reason);
      } else {
        _setStatus(
          _isMediaDirectoryConfigured?.call() == false
              ? VocabSyncState.localOnly
              : VocabSyncState.pending,
        );
      }
    } finally {
      _scheduleRetry();
    }
  }

  void _cancelRetry() {
    _retryGeneration++;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  bool get _shouldRetry =>
      !_closed &&
      _hasUnpushedChanges &&
      _status.state == VocabSyncState.pending;

  void _scheduleRetry() {
    if (!_shouldRetry || _isMediaDirectoryConfigured?.call() == false) {
      _cancelRetry();
      _retrySeconds = _initialRetrySeconds;
      return;
    }
    final generation = _retryGeneration;
    _retryTimer = Timer(Duration(seconds: _retrySeconds), () {
      _retryTimer = null;
      if (_closed) return;
      unawaited(
        _enqueue(() async {
          // A foreground refresh or new local commit may have superseded the
          // timer while it was waiting in the serial queue.
          if (generation != _retryGeneration || !_shouldRetry || _syncDue) {
            return;
          }
          if (_isMediaDirectoryConfigured?.call() == false) {
            _setStatus(VocabSyncState.localOnly);
            _retrySeconds = _initialRetrySeconds;
            return;
          }
          await _sync();
        }).catchError((_) {}),
      );
    });
    final doubled = _retrySeconds * 2;
    _retrySeconds = doubled > _maxRetrySeconds ? _maxRetrySeconds : doubled;
  }

  void _scheduleSync() {
    if (_mediaDirectory == null) return;
    _hasUnpushedChanges = true;
    _cancelRetry();
    _syncDue = true;
    _setStatus(
      _isMediaDirectoryConfigured?.call() == false
          ? VocabSyncState.localOnly
          : VocabSyncState.pending,
    );
    if (_closed) return;
    _syncTimer ??= Timer(const Duration(seconds: 2), () {
      _syncTimer = null;
      if (!_closed) unawaited(load().catchError((_) {}));
    });
  }

  Future<MediaDirectory> _clipRoot() async {
    final provider = _mediaDirectory;
    if (provider == null) {
      throw const EmbyViewFailure('尚未配置媒体目录。', retryable: true);
    }
    return provider();
  }

  Future<String> writeClip(String entryId, Uint8List bytes) =>
      _enqueue(() async {
        if (entryId.isEmpty) throw ArgumentError('Invalid entry id');
        final root = await _clipRoot();
        final directory = '$_sharedDirectory/clips';
        await _directoryExists(root, directory, create: true);
        final name = '${Uri.encodeComponent(entryId)}.m4a';
        final path = '$directory/$name';
        final type = await root.type(path);
        if (type == MediaEntryKind.missing) {
          await root.writeAtomic(path, bytes);
        } else if (type != MediaEntryKind.file) {
          throw const FormatException('Invalid clip file');
        }
        return name;
      });

  Future<Uint8List> readClip(String fileName) => _enqueue(() async {
    if (!_safeName(fileName)) throw ArgumentError('Invalid clip name');
    final root = await _clipRoot();
    return root.read('$_sharedDirectory/clips/$fileName');
  });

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
      final decoded = _decode(await file.readAsString());
      _needsUpgrade = !decoded.version2;
      // A local-only digest distinguishes a clean restart from a notebook
      // changed offline; an absent/damaged marker conservatively means dirty.
      if (_mediaDirectory != null && decoded.entries.isNotEmpty) {
        _lastSyncedDigest = await _readSyncDigest(file);
        _hasUnpushedChanges =
            _lastSyncedDigest != _digest(_encode(decoded.entries));
      }
      _publish(decoded.entries);
    } catch (_) {
      // Never treat an unreadable existing notebook as empty: doing so would
      // overwrite the only copy on the next save. A later load can retry.
      throw const EmbyViewFailure(
        '无法读取生词本，已有记录未被覆盖，请重试。',
        code: 'learning_vocab_load',
        retryable: true,
      );
    }
  }

  static String _digest(String encoded) =>
      sha256.convert(utf8.encode(encoded)).toString();

  static File _syncDigestFile(File vocab) =>
      File('${vocab.parent.path}/vocab.synced');

  Future<String?> _readSyncDigest(File vocab) async {
    try {
      return await _syncDigestFile(vocab).readAsString();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _rememberSynced(String encoded) async {
    if (_entries.isEmpty) return;
    final digest = _digest(encoded);
    if (_lastSyncedDigest == digest) return;
    try {
      // Only record a checkpoint after both replicas have committed.
      // A torn/missing checkpoint cannot match the full digest, so an
      // interrupted write is safe and will conservatively retry on restart.
      await _syncDigestFile(await _vocabFile())
          .writeAsString(digest, flush: true);
      _lastSyncedDigest = digest;
    } catch (_) {
      // Checkpoint bookkeeping must never make a successful sync fail.
    }
  }

  Future<void> _persist(List<VocabEntry> entries) async {
    Directory? temp;
    try {
      final file = await _vocabFile();
      // A same-filesystem rename replaces the existing notebook atomically.
      temp = await file.parent.createTemp('.vocab-');
      final tmp = File('${temp.path}/vocab.json');
      await tmp.writeAsString(_encode(entries), flush: true);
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
      _changes.add(this.entries);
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
    _needsUpgrade = false;
    _publish(next);
    _scheduleSync();
  }

  bool containsWord(String word, {String? itemId}) =>
      findWord(word, itemId: itemId) != null;

  VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    if (norm.isEmpty) return null;
    for (final entry in _entries) {
      if (entry.deletedAt != null || entry.kind != VocabKind.word) continue;
      if (entry.normalizedWord != norm) continue;
      if (itemId != null && entry.itemId != itemId) continue;
      return entry;
    }
    return null;
  }

  Future<VocabEntry> upsert(VocabEntry entry) => _enqueue(() async {
    await _ensureLocalLoaded();
    final next = List<VocabEntry>.of(_entries);
    var idx = next.indexWhere((e) => e.id == entry.id);
    if (idx < 0) idx = next.indexWhere((e) => _sameWord(e, entry));
    final saved = idx >= 0
        ? entry.copyWith(
            id: next[idx].id,
            createdAt: next[idx].createdAt,
            mastered: next[idx].mastered,
            reviewCount: next[idx].reviewCount > entry.reviewCount
                ? next[idx].reviewCount
                : entry.reviewCount,
            updatedAt: _nextUpdate(next[idx]),
            deletedAt: null,
            clip: entry.clip?.isNotEmpty == true ? entry.clip : next[idx].clip,
          )
        : entry.copyWith(deletedAt: null);
    if (idx >= 0) {
      next[idx] = saved;
    } else {
      next.insert(0, saved);
    }
    _sort(next);
    await _commit(next);
    return saved;
  });

  static DateTime _nextUpdate(VocabEntry entry) {
    final now = DateTime.now().toUtc();
    return now.isAfter(entry.updatedAt)
        ? now
        : entry.updatedAt.add(const Duration(microseconds: 1));
  }

  /// Applies [update] to entry [id]; a removed entry stays removed.
  Future<void> update(String id, VocabEntry Function(VocabEntry) update) =>
      _enqueue(() async {
        await _ensureLocalLoaded();
        final idx = _entries.indexWhere((e) => e.id == id);
        if (idx < 0 || _entries[idx].deletedAt != null) return;
        final next = List<VocabEntry>.of(_entries);
        next[idx] = update(next[idx])
            .copyWith(id: id, updatedAt: _nextUpdate(_entries[idx]));
        await _commit(next);
      });

  Future<void> setMastered(String id, bool mastered) => _enqueue(() async {
    await _ensureLocalLoaded();
    final next = List<VocabEntry>.of(_entries);
    final idx = next.indexWhere((e) => e.id == id);
    if (idx < 0 || _entries[idx].deletedAt != null) return;
    final cur = next[idx];
    next[idx] = cur.copyWith(
      mastered: mastered,
      reviewCount: cur.reviewCount + 1,
      updatedAt: _nextUpdate(_entries[idx]),
    );
    await _commit(next);
  });

  Future<void> remove(String id) => _enqueue(() async {
    await _ensureLocalLoaded();
    final next = List<VocabEntry>.of(_entries);
    final idx = next.indexWhere((e) => e.id == id);
    if (idx < 0 || next[idx].deletedAt != null) return;
    final now = _nextUpdate(next[idx]);
    next[idx] = next[idx].copyWith(deletedAt: now, updatedAt: now);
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
    _syncTimer?.cancel();
    _cancelRetry();
    await _pendingWrites;
    if (_syncDue) await _sync();
    await _changes.close();
    await _syncStatuses.close();
  }
}
