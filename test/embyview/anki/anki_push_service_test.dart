import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moonfin/embyview/anki/anki_channel.dart';
import 'package:moonfin/embyview/anki/anki_push_service.dart';
import 'package:moonfin/embyview/contracts/learning.dart';

class _Learning extends Fake implements EmbyViewLearning, VocabSyncCapability {
  @override
  List<VocabEntry> vocab = [];
  final changes = StreamController<List<VocabEntry>>.broadcast();
  final statuses = StreamController<VocabSyncStatus>.broadcast();
  @override
  Stream<List<VocabEntry>> get vocabChanges => changes.stream;
  @override
  Stream<VocabSyncStatus> get syncStatus => statuses.stream;
  VocabSyncState syncState = VocabSyncState.synced;
  bool loadFails = false;
  @override
  VocabSyncStatus get currentSyncStatus => VocabSyncStatus(syncState);
  @override
  Future<void> load() async {
    if (loadFails) throw StateError('load failed');
  }

  @override
  Future<Uint8List> readClip(String fileName) async =>
      Uint8List.fromList([1, 2]);
}

class _Channel implements AnkiChannel {
  final notes = <String, (int, List<String>)>{};
  final deleted = <int>{};
  int upserts = 0;
  int inserts = 0;
  int updates = 0;
  int keyQueries = 0;
  int idQueries = 0;
  int tagCalls = 0;
  int _nextId = 1;
  int rounds = 0;
  int media = 0;
  bool fail = false;
  bool keyQueryFails = false;
  bool idQueryFails = false;
  bool tagFails = false;
  PlatformException? modelFailure;
  PlatformException? writeFailure;
  AnkiAvailability availability = AnkiAvailability.available;
  AnkiAvailability permissionResult = AnkiAvailability.available;
  Completer<void>? gate;
  @override
  Future<AnkiAvailability> status() async => availability;
  @override
  Future<AnkiAvailability> requestPermission() async =>
      availability = permissionResult;
  @override
  Future<void> ensureDeckAndModel() async {
    rounds++;
    await gate?.future;
    if (modelFailure != null) throw modelFailure!;
  }

  @override
  Future<int?> findNote(String key) async {
    keyQueries++;
    if (keyQueryFails) throw StateError('query failed, no confirmed absence');
    return notes[key]?.$1;
  }

  @override
  Future<bool> noteExists(int noteId, String key) async {
    idQueries++;
    if (idQueryFails) throw StateError('ID query failed');
    return notes[key]?.$1 == noteId;
  }

  @override
  Future<int> upsertNote(
    int? noteId,
    List<String> fields,
    List<String> tags,
  ) async {
    if (fail) throw StateError('test failure');
    if (writeFailure != null) throw writeFailure!;
    upserts++;
    if (noteId == null) {
      inserts++;
    } else {
      updates++;
      expect(notes[fields.first]?.$1, noteId);
    }
    final id = noteId ?? _nextId++;
    final updatedFields = List<String>.of(fields);
    if (noteId != null && updatedFields[5].isEmpty) {
      updatedFields[5] = notes[fields.first]!.$2[5];
    }
    notes[fields.first] = (id, updatedFields);
    deleted.remove(id);
    return id;
  }

  @override
  Future<String> storeMedia(Uint8List bytes) async {
    media++;
    return 'clip_123.m4a';
  }

  @override
  Future<void> addTag(int noteId, String tag) async {
    expect(tag, 'embyview-deleted');
    tagCalls++;
    if (tagFails) throw StateError('tag update failed');
    deleted.add(noteId);
  }
}

VocabEntry word(
  String id, {
  int version = 1,
  bool deleted = false,
  String? clip,
  String? translation,
}) {
  final time = DateTime.utc(2026, 1, version);
  return VocabEntry(
    id: id,
    word: 'ridge',
    meaning: 'meaning $version',
    sentenceForeign: 'a ridge',
    sentenceTranslation: translation,
    itemId: 'item',
    itemTitle: 'movie',
    timestamp: const Duration(seconds: 12),
    createdAt: DateTime.utc(2026),
    updatedAt: time,
    deletedAt: deleted ? time : null,
    clip: clip,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Learning learning;
  late _Channel channel;
  late AnkiPushService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    learning = _Learning();
    channel = _Channel();
    service = AnkiPushService(
      learning: learning,
      profileScopeId: 'server/user',
      channel: channel,
    );
  });
  tearDown(() async {
    await service.close();
    await learning.changes.close();
    await learning.statuses.close();
  });

  test(
    'new, updated, unchanged, deleted and previously unpushed deletion',
    () async {
      learning.vocab = [word('a'), word('b', clip: 'b.m4a')];
      await service.push();
      expect(channel.upserts, 2);
      expect(channel.notes['a']!.$2[6], '');
      expect(channel.notes['b']!.$2[6], '[sound:clip_123.m4a]');
      expect(channel.media, 1);
      final id = channel.notes['a']!.$1;
      learning.vocab = [word('a', version: 2), word('b', clip: 'b.m4a')];
      await service.push();
      expect(channel.upserts, 3);
      expect(channel.notes['a']!.$1, id);
      expect(channel.notes['a']!.$2[3], 'meaning 2');
      await service.push();
      expect(channel.upserts, 3);
      learning.vocab = [
        word('a', version: 3, deleted: true),
        word('c', deleted: true),
      ];
      await service.push();
      expect(channel.deleted, {id});
      expect(channel.notes.containsKey('c'), false);
      expect(service.state.value.pendingCount, 0);
    },
  );

  test('non-Chinese translations from synced entries are not exported to Anki', () async {
    learning.vocab = [
      word('a', translation: 'a\nridge'),
      word('b', translation: '一座山脊'),
      word('c', translation: 'a ridge ahead'),
      word('d', translation: '欢迎 Twilight Sparkle！'),
    ];
    await service.push();
    expect(channel.notes['a']!.$2[4], 'a ridge');
    expect(channel.notes['a']!.$2[5], '');
    expect(channel.notes['b']!.$2[5], '一座山脊');
    expect(channel.notes['c']!.$2[5], '');
    expect(channel.notes['d']!.$2[5], '欢迎 Twilight Sparkle！');
  });

  test('old note keeps manual translation unless a new translation is supplied', () async {
    learning.vocab = [word('a')];
    await service.push();
    final originalId = channel.notes['a']!.$1;
    // The user edits the existing card in AnkiDroid, not the synced vocab.
    channel.notes['a']!.$2[5] = '手动修改的中文译文';
    learning.vocab = [word('a', version: 2, translation: 'a ridge ahead')];
    await service.push();
    expect(channel.notes['a']!.$1, originalId);
    expect(channel.notes['a']!.$2[3], 'meaning 2');
    expect(channel.notes['a']!.$2[5], '手动修改的中文译文');
    learning.vocab = [word('a', version: 3, translation: '新的中文译文')];
    await service.push();
    expect(channel.notes['a']!.$1, originalId);
    expect(channel.notes['a']!.$2[5], '新的中文译文');
    expect(channel.inserts, 1);
    expect(channel.updates, 2);
  });

  test('missing model field is readable, prevents writes, and remains retryable', () async {
    const message = 'AnkiDroid 生词模板缺少字段：Translation，请恢复字段后重试';
    final error = PlatformException(code: 'ANKI_MODEL_FIELDS', message: message);
    learning.vocab = [word('a')];
    channel.modelFailure = error;
    await service.push();
    expect(channel.upserts, 0);
    expect(service.state.value.pendingCount, 1);
    expect(service.state.value.lastError, message);

    channel.modelFailure = null;
    await service.push();
    expect(channel.inserts, 1);
    expect(service.state.value.lastError, isNull);

    // The model may be edited again after the round's initial validation.
    channel.writeFailure = error;
    learning.vocab = [word('a', version: 2)];
    await service.push();
    expect(channel.updates, 0);
    expect(service.state.value.pendingCount, 1);
    expect(service.state.value.lastError, message);
    channel.writeFailure = null;
    await service.push();
    expect(channel.updates, 1);
    expect(service.state.value.lastError, isNull);
  });

  test(
    'local record isolated by server and user and persists across service',
    () async {
      learning.vocab = [word('a')];
      await service.push();
      for (final scope in ['server/user', 'server2/user', 'server/user2']) {
        final other = AnkiPushService(
          learning: learning,
          profileScopeId: scope,
          channel: channel,
        );
        await other.push();
        await other.close();
      }
      expect(channel.upserts, 3);
      expect(channel.notes.length, 1);
    },
  );

  test('requests during a round coalesce into one follow-up', () async {
    learning.vocab = [word('a')];
    channel.gate = Completer<void>();
    final first = service.push();
    await Future<void>.delayed(Duration.zero);
    expect(channel.rounds, 1);
    learning.vocab = [word('a'), word('b')];
    final second = service.push();
    final third = service.push();
    channel.gate!.complete();
    await Future.wait([first, second, third]);
    expect(channel.rounds, 2);
    expect(channel.upserts, 2);
  });

  test('a failed entry is retried on the next round', () async {
    learning.vocab = [word('a')];
    channel.fail = true;
    await service.push();
    expect(service.state.value.pendingCount, 1);
    expect(service.state.value.lastError, isNotNull);
    channel.fail = false;
    await service.push();
    expect(channel.upserts, 1);
    expect(service.state.value.pendingCount, 0);
    expect(service.state.value.lastError, isNull);
  });
  test(
    'trusted synced or localOnly snapshot tags absent notes and restores them',
    () async {
      for (final mode in [VocabSyncState.synced, VocabSyncState.localOnly]) {
        learning.syncState = mode;
        learning.vocab = [word('a'), word('b')];
        await service.refresh();
        final id = channel.notes['a']!.$1;
        learning.vocab = [word('b')];
        await service.push();
        expect(channel.deleted, {id});
        expect(channel.notes.length, 2);
        expect(service.state.value.pendingCount, 0);
        // Restoration may retain its previous updatedAt; deleted state alone
        // must force an update rather than create another note.
        learning.vocab = [word('a'), word('b')];
        await service.push();
        expect(channel.deleted, isEmpty);
        expect(channel.notes['a']!.$1, id);
        expect(channel.notes.length, 2);
      }
    },
  );

  test('failed load, pending or failed sync never infer deletion', () async {
    learning.vocab = [word('a')];
    await service.refresh();
    learning.vocab = [];
    learning.loadFails = true;
    await service.refresh();
    expect(channel.deleted, isEmpty);
    learning.loadFails = false;
    for (final mode in [VocabSyncState.pending, VocabSyncState.failed]) {
      learning.syncState = mode;
      await service.refresh();
      expect(channel.deleted, isEmpty);
    }
    learning.syncState = VocabSyncState.localOnly;
    await service.refresh();
    expect(channel.deleted, {channel.notes['a']!.$1});
  });

  test(
    'persisted record is not deleted before successful initial load',
    () async {
      learning.vocab = [word('a')];
      await service.refresh();
      final restarted = AnkiPushService(
        learning: learning,
        profileScopeId: 'server/user',
        channel: channel,
      );
      learning.vocab = [];
      learning.syncState = VocabSyncState.localOnly;
      await restarted.push();
      expect(channel.deleted, isEmpty);
      learning.loadFails = true;
      await restarted.refresh();
      expect(channel.deleted, isEmpty);
      learning.loadFails = false;
      await restarted.refresh();
      expect(channel.deleted, {channel.notes['a']!.$1});
      await restarted.close();
    },
  );
  test(
    'failed Key query never inserts, successful empty query can retry',
    () async {
      learning.vocab = [word('a')];
      channel.keyQueryFails = true;
      await service.refresh();
      expect(channel.inserts, 0);
      expect(service.state.value.pendingCount, 1);
      expect(service.state.value.lastError, isNotNull);
      channel.keyQueryFails = false;
      await service.push();
      expect(channel.inserts, 1);
      expect(service.state.value.pendingCount, 0);
    },
  );

  test('known note goes by ID, unchanged notes never query, failed ID query retries', () async {
    learning.vocab = [word('a')];
    await service.refresh();
    final id = channel.notes['a']!.$1;
    expect(channel.keyQueries, 1);
    expect(channel.idQueries, 0);
    await service.refresh();
    expect(channel.keyQueries, 1);
    expect(channel.idQueries, 0);
    learning.vocab = [word('a', version: 2)];
    channel.idQueryFails = true;
    await service.push();
    expect(channel.inserts, 1);
    expect(channel.updates, 0);
    expect(service.state.value.pendingCount, 1);
    channel.idQueryFails = false;
    // Even a broken Key lookup must not obstruct update by recorded ID.
    channel.keyQueryFails = true;
    await service.push();
    expect(channel.keyQueries, 1);
    expect(channel.idQueries, 2);
    expect(channel.notes['a']!.$1, id);
    expect(channel.updates, 1);
    expect(channel.inserts, 1);
  });

  test(
    'tag failure stays pending for both implicit and explicit deletion',
    () async {
      for (final explicit in [false, true]) {
        learning.vocab = [word('a')];
        await service.refresh();
        final id = channel.notes['a']!.$1;
        final beforeCalls = channel.tagCalls;
        channel.tagFails = true;
        learning.vocab = explicit ? [word('a', version: 2, deleted: true)] : [];
        await service.push();
        expect(channel.deleted, isEmpty);
        expect(channel.tagCalls, beforeCalls + 1);
        expect(service.state.value.pendingCount, 1);
        channel.tagFails = false;
        final restarted = AnkiPushService(
          learning: learning,
          profileScopeId: 'server/user',
          channel: channel,
        );
        await restarted.refresh();
        expect(channel.deleted, {id});
        expect(restarted.state.value.pendingCount, 0);
        await restarted.close();
        // Use original service to finish its pending round and restore.
        await service.push();
        learning.vocab = [word('a', version: 3)];
        await service.push();
        expect(channel.deleted, isEmpty);
        expect(channel.notes['a']!.$1, id);
      }
      expect(channel.keyQueries, 1);
    },
  );

  test('manually deleted note is never recreated, even after restart or restoration', () async {
    learning.vocab = [word('a')];
    await service.refresh();
    channel.notes.remove('a');
    // No-change refresh deliberately does no per-note I/O.
    await service.refresh();
    expect(channel.idQueries, 0);
    expect(channel.notes, isEmpty);
    learning.vocab = [word('a', version: 2)];
    await service.push();
    expect(channel.idQueries, 1);
    expect(channel.notes, isEmpty);
    expect(service.state.value.pendingCount, 0);
    expect(service.state.value.pushedCount, 0);
    final restarted = AnkiPushService(
      learning: learning,
      profileScopeId: 'server/user',
      channel: channel,
    );
    learning.vocab = [];
    await restarted.refresh();
    learning.vocab = [word('a', version: 3)];
    await restarted.refresh();
    expect(channel.idQueries, 1);
    expect(channel.keyQueries, 1);
    expect(channel.notes, isEmpty);
    learning.vocab = [word('a', version: 3), word('new-id')];
    await restarted.push();
    expect(channel.notes.keys, ['new-id']);
    expect(channel.inserts, 2);
    expect(restarted.state.value.pushedCount, 1);
    await restarted.close();
  });

  test(
    'permission state changes to needsSetup or available and resumes pushing',
    () async {
      for (final granted in [
        AnkiAvailability.needsSetup,
        AnkiAvailability.available,
      ]) {
        channel.availability = AnkiAvailability.notAuthorized;
        channel.permissionResult = granted;
        await service.refresh();
        expect(
          service.state.value.availability,
          AnkiAvailability.notAuthorized,
        );
        expect(await service.requestPermission(), granted);
        expect(service.state.value.availability, granted);
      }
      channel.availability = AnkiAvailability.notAuthorized;
      learning.vocab = [word('a')];
      await service.refresh();
      expect(channel.inserts, 0);
      expect(service.state.value.pendingCount, 1);
      channel.permissionResult = AnkiAvailability.available;
      await service.requestPermission();
      expect(channel.inserts, 1);
      expect(service.state.value.pendingCount, 0);
    },
  );
}
