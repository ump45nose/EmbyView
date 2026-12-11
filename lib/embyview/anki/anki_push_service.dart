import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../contracts/learning.dart';
import '../learning/bilingual_cue_builder.dart';
import 'anki_channel.dart';

export 'anki_channel.dart' show AnkiAvailability;

@immutable
class AnkiPushState {
  const AnkiPushState({
    this.availability,
    this.pushedCount = 0,
    this.pendingCount = 0,
    this.lastError,
    this.pushing = false,
  });

  /// Null until the first availability check completes.
  /// Checks installation first, then database permission. Initialization
  /// cannot be checked before authorization: show the permission prompt
  /// first, then ask the user to open AnkiDroid once if needsSetup is returned.
  final AnkiAvailability? availability;

  /// Previously pushed active entries, excluding confirmed user-deleted notes.
  final int pushedCount;
  final int pendingCount;
  final String? lastError;
  final bool pushing;
}

class _PushRecord {
  const _PushRecord(
    this.updatedAt,
    this.noteId,
    this.deleted, {
    this.userDeleted = false,
  });

  factory _PushRecord.fromJson(Map<String, dynamic> json) => _PushRecord(
    DateTime.parse(json['updatedAt'] as String),
    json['noteId'] as int?,
    json['deleted'] as bool,
    userDeleted: json['userDeleted'] as bool? ?? false,
  );

  final DateTime updatedAt;
  final int? noteId;
  final bool deleted;
  // Permanent for this entry id; even subsequent changes/restorations cannot
  // recreate a note the user removed directly from AnkiDroid.
  final bool userDeleted;

  Map<String, dynamic> toJson() => {
    'updatedAt': updatedAt.toIso8601String(),
    'noteId': noteId,
    'deleted': deleted,
    'userDeleted': userDeleted,
  };
}

/// One instance belongs to one authenticated server/user session.
class AnkiPushService with WidgetsBindingObserver {
  AnkiPushService({
    required this.learning,
    required String profileScopeId,
    this.channel = const MethodChannelAnki(),
    Future<SharedPreferences> Function()? preferences,
  }) : _storageKey =
           'embyview.anki.push.v1.${sha256.convert(utf8.encode(profileScopeId))}',
       _preferences = preferences ?? SharedPreferences.getInstance;

  /// Session entry point for phone UI; null on all other platforms or logout.
  static final ValueNotifier<AnkiPushService?> active = ValueNotifier(null);
  final ValueNotifier<AnkiPushState> state = ValueNotifier(
    const AnkiPushState(),
  );
  final EmbyViewLearning learning;
  final AnkiChannel channel;
  final String _storageKey;
  final Future<SharedPreferences> Function() _preferences;
  final Map<String, _PushRecord> _records = {};
  final Map<String, String> _entryErrors = {};
  StreamSubscription<List<VocabEntry>>? _vocabSubscription;
  StreamSubscription<VocabSyncStatus>? _syncSubscription;
  Future<void>? _running;
  Future<void>? _refreshing;
  bool _queued = false;
  bool _closed = false;
  bool _started = false;
  bool _loaded = false;
  // A successful explicit load is the first reliable snapshot, even when
  // the local notebook is genuinely empty and emits no initial change.
  bool _snapshotLoaded = false;

  bool get _canInferDeletion =>
      _snapshotLoaded &&
      const {
        VocabSyncState.synced,
        VocabSyncState.localOnly,
      }.contains(_sync?.currentSyncStatus.state);
  VocabSyncCapability? get _sync =>
      learning is VocabSyncCapability ? learning as VocabSyncCapability : null;

  void start() {
    if (_closed || _started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _vocabSubscription = learning.vocabChanges.listen((_) => unawaited(push()));
    _syncSubscription = _sync?.syncStatus.listen((status) {
      if (status.state == VocabSyncState.synced) unawaited(push());
    });
    active.value = this;
    unawaited(refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) unawaited(refresh());
  }

  /// Reload NAS replica on startup or foreground, then enqueue a push.
  Future<void> refresh() {
    if (_closed) return Future.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    _snapshotLoaded = false;
    try {
      await learning.load();
      _snapshotLoaded = true;
    } catch (_) {
      // A failed remote sync need not prevent pushing the local replica.
    }
    await push();
  }

  Future<AnkiAvailability> requestPermission() async {
    if (_closed) throw StateError('Anki session closed');
    final availability = await channel.requestPermission();
    if (!_closed) await push();
    return availability;
  }

  /// Enqueue one round. All requests during a round coalesce into one follow-up.
  Future<void> push() {
    if (_closed) return Future.value();
    _queued = true;
    return _running ??= _drain().whenComplete(() => _running = null);
  }

  Future<void> _drain() async {
    while (_queued && !_closed) {
      _queued = false;
      try {
        await _round();
      } catch (error) {
        if (!_closed) {
          state.value = AnkiPushState(
            availability: state.value.availability,
            pushedCount: state.value.pushedCount,
            pendingCount: state.value.pendingCount,
            lastError: _pushError(error, 'AnkiDroid 推送失败，稍后重试'),
          );
        }
      }
    }
  }

  // Only the native bridge's own schema validation messages are safe to
  // display; all arbitrary provider errors keep the existing generic wording.
  String _pushError(Object error, String fallback) =>
      error is PlatformException && error.code == 'ANKI_MODEL_FIELDS'
      ? error.message ?? 'AnkiDroid 生词模板字段不完整，请检查模板后重试'
      : fallback;

  bool _needsPush(VocabEntry entry) {
    final record = _records[entry.id];
    if (record == null) return true;
    if (record.userDeleted) return false;
    return entry.updatedAt.isAfter(record.updatedAt) ||
        (entry.deletedAt != null) != record.deleted;
  }

  Future<void> _round() async {
    final prefs = await _preferences();
    if (!_loaded) {
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final records = jsonDecode(raw) as Map<String, dynamic>;
        _records.addAll(
          records.map(
            (id, record) => MapEntry(
              id,
              _PushRecord.fromJson(record as Map<String, dynamic>),
            ),
          ),
        );
      }
      _loaded = true;
    }
    if (_closed) return;
    final entries = List<VocabEntry>.of(learning.vocab);
    final presentIds = entries.map((e) => e.id).toSet();
    final missing = _canInferDeletion
        ? _records.entries
              .where(
                (e) =>
                    !e.value.deleted &&
                    !e.value.userDeleted &&
                    !presentIds.contains(e.key),
              )
              .map((e) => e.key)
              .toList()
        : <String>[];
    final pendingIds = {
      ...entries.where(_needsPush).map((e) => e.id),
      ...missing,
    };
    _entryErrors.removeWhere((id, _) => !pendingIds.contains(id));
    final availability = await channel.status();
    if (_closed) return;
    String? error;
    void publish({required bool pushing}) {
      if (_closed) return;
      state.value = AnkiPushState(
        availability: availability,
        pushedCount: entries
            .where(
              (e) =>
                  e.deletedAt == null &&
                  _records[e.id]?.userDeleted != true &&
                  !_needsPush(e),
            )
            .length,
        pendingCount:
            entries.where(_needsPush).length +
            missing
                .where(
                  (id) =>
                      _records[id]?.deleted == false &&
                      _records[id]?.userDeleted != true,
                )
                .length,
        lastError:
            error ?? (_entryErrors.isEmpty ? null : _entryErrors.values.last),
        pushing: pushing,
      );
    }

    publish(pushing: availability == AnkiAvailability.available);
    if (availability != AnkiAvailability.available) return;
    try {
      await channel.ensureDeckAndModel();
      for (final entry in entries.where(_needsPush)) {
        if (_closed) return;
        try {
          final record = await _pushEntry(entry);
          if (record == null) return;
          await _saveRecord(prefs, entry.id, record);
        } catch (error) {
          _entryErrors[entry.id] = _pushError(error, '部分生词推送失败，稍后重试');
        }
      }
      for (final id in missing) {
        if (_closed) return;
        // A new sync/load or a restoration can arrive during provider I/O.
        // Never infer deletion from an obsolete or incomplete snapshot.
        if (!_stillMissing(id)) continue;
        try {
          final previous = _records[id]!;
          final noteId = previous.noteId;
          // Records for never-pushed tombstones have no note ID. They are
          // already handled and cannot be mistaken for a manually removed note.
          if (noteId == null) {
            await _saveRecord(
              prefs,
              id,
              _PushRecord(previous.updatedAt, null, true),
            );
            continue;
          }
          final exists = await channel.noteExists(noteId, id);
          if (_closed) return;
          if (!_stillMissing(id)) continue;
          if (!exists) {
            await _saveRecord(
              prefs,
              id,
              _PushRecord(previous.updatedAt, noteId, false, userDeleted: true),
            );
            continue;
          }
          await channel.addTag(noteId, 'embyview-deleted');
          await _saveRecord(
            prefs,
            id,
            _PushRecord(previous.updatedAt, noteId, true),
          );
        } catch (error) {
          _entryErrors[id] = _pushError(error, '部分生词删除标签同步失败，稍后重试');
        }
      }
    } catch (failure) {
      error = _pushError(failure, 'AnkiDroid 牌组或模板不可用，稍后重试');
    } finally {
      publish(pushing: false);
    }
  }

  bool _stillMissing(String id) =>
      _canInferDeletion && !learning.vocab.any((entry) => entry.id == id);

  Future<void> _saveRecord(
    SharedPreferences prefs,
    String id,
    _PushRecord record,
  ) async {
    final next = {..._records, id: record};
    final saved = await prefs.setString(
      _storageKey,
      jsonEncode(next.map((id, record) => MapEntry(id, record.toJson()))),
    );
    if (!saved) throw StateError('Anki push record not saved');
    _records[id] = record;
    _entryErrors.remove(id);
  }

  Future<_PushRecord?> _pushEntry(VocabEntry entry) async {
    final previous = _records[entry.id];
    final knownId = previous?.noteId;
    final int? noteId;
    if (knownId != null) {
      // Once a note ID is recorded, never fall back to Key search or insert.
      // Query errors throw; only a normal empty cursor is a confirmed removal.
      final exists = await channel.noteExists(knownId, entry.id);
      if (_closed) return null;
      if (!exists) {
        return _PushRecord(entry.updatedAt, knownId, false, userDeleted: true);
      }
      noteId = knownId;
    } else {
      // No previously pushed note ID (including a never-pushed tombstone).
      // This also recovers a crash after inserting but before persisting.
      noteId = await channel.findNote(entry.id);
    }
    if (_closed) return null;
    if (entry.deletedAt != null) {
      if (noteId != null) await channel.addTag(noteId, 'embyview-deleted');
      return _PushRecord(entry.updatedAt, noteId, true);
    }
    var audio = '';
    if (entry.clip != null) {
      final capability = _sync;
      if (capability == null) throw StateError('Clip capability unavailable');
      final bytes = await capability.readClip(entry.clip!);
      if (_closed) return null;
      if (bytes.isEmpty) throw StateError('Empty clip');
      audio = '[sound:${await channel.storeMedia(bytes)}]';
    }
    if (_closed) return null;
    final timestamp = entry.timestamp;
    final h = timestamp.inHours;
    final m = (timestamp.inMinutes % 60).toString().padLeft(2, '0');
    final s = (timestamp.inSeconds % 60).toString().padLeft(2, '0');
    final source = [
      entry.itemTitle,
      if (entry.episodeLabel.isNotEmpty) entry.episodeLabel,
      if (h > 0) '$h:$m:$s' else '$m:$s',
    ].join(' · ');
    String field(String value) => const HtmlEscape()
        .convert(value)
        .replaceAll('\u001f', ' ')
        .replaceAll('\n', '<br>');
    final id = await channel.upsertNote(
      noteId,
      [
        entry.id,
        field(
          entry.kind == VocabKind.quote ? entry.sentenceForeign : entry.word,
        ),
        field(
          [
            entry.phonetic,
            entry.partOfSpeech,
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
        field(entry.meaning),
        field(entry.sentenceForeign),
        field(nativeSubtitleTranslation(entry.sentenceForeign, entry.sentenceTranslation) ?? ''),
        audio,
        field(source),
      ],
      ['EmbyView', ...entry.examTags.map((tag) => tag.label)],
    );
    return _PushRecord(entry.updatedAt, id, false);
  }

  /// Invalidate synchronously, then wait for in-flight work before switching.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (active.value == this) active.value = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    await _vocabSubscription?.cancel();
    await _syncSubscription?.cancel();
    await _refreshing;
    await _running;
    state.dispose();
  }
}
