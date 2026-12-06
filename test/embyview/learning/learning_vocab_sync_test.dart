import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/internal/media_directory.dart';
import 'package:moonfin/embyview/contracts/learning.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/learning/learning_vocab_store.dart';
import 'package:moonfin/embyview/learning/learning_service.dart';

const _path = '.embyview/vocab/server/user/vocab.json';

class _MemoryDirectory implements MediaDirectory {
  final files = <String, Uint8List>{};
  final dirs = <String>{'.'};
  bool offline = false;
  bool readOnly = false;
  int writes = 0;
  int opens = 0;

  Future<MediaDirectory> open() async {
    opens++;
    check();
    return this;
  }

  Future<void> Function()? afterRead;

  void check() {
    if (offline) throw StateError('offline');
  }

  @override
  Future<MediaEntryKind> type(String path) async {
    check();
    // Like LocalMediaDirectory, reject a lookup below a missing parent.
    final slash = path.lastIndexOf('/');
    if (slash >= 0 && !dirs.contains(path.substring(0, slash))) {
      throw StateError('missing parent');
    }
    return files.containsKey(path)
        ? MediaEntryKind.file
        : dirs.contains(path)
        ? MediaEntryKind.directory
        : MediaEntryKind.missing;
  }

  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async {
    check();
    final snapshot = Uint8List.fromList(files[path]!);
    await afterRead?.call();
    return snapshot;
  }

  @override
  Future<void> createDirectory(String path) async {
    check();
    if (readOnly) throw StateError('read-only');
    dirs.add(path);
  }

  @override
  Future<void> writeAtomic(String path, Uint8List bytes) async {
    check();
    if (readOnly) throw StateError('read-only');
    expect(dirs, contains(path.substring(0, path.lastIndexOf('/'))));
    writes++;
    files[path] = Uint8List.fromList(bytes);
  }

  @override
  MediaFolderStatus get status => MediaFolderStatus(
    state: MediaFolderState.authorized,
    writable: !readOnly,
  );
  @override
  String get authorizationIdentity => 'fake';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Virtualize timers without virtualizing the real temporary directory I/O.
// Timer callbacks re-enter the test's async zone so the serial queue can drain.
class _FakeClock {
  final _time = FakeAsync();

  Future<void> run(Future<void> Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, delay, callback) =>
          _time.run((_) => Timer(delay, () => zone.runGuarded(callback))),
    ),
  );

  Future<void> advance(Duration duration) async {
    _time.elapse(duration);
    // Drain the real async queue after advancing the virtual timers.
    await Zone.root.run(() => Future<void>.delayed(Duration.zero));
  }
}

VocabEntry _entry(
  String id,
  String word, {
  int day = 1,
  VocabKind kind = VocabKind.word,
}) {
  final time = DateTime.utc(2025, 1, day);
  return VocabEntry(
    id: id,
    kind: kind,
    word: word,
    meaning: word,
    sentenceForeign: word,
    itemId: 'film',
    itemTitle: 'Film',
    timestamp: Duration.zero,
    createdAt: time,
    updatedAt: time,
  );
}

List<dynamic> _entries(Uint8List bytes) =>
    (jsonDecode(utf8.decode(bytes)) as Map)['entries'] as List;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late _MemoryDirectory nas;
  late List<LearningVocabStore> stores;

  LearningVocabStore store(
    String name, {
    bool shared = true,
    String scope = 'server/user',
    bool Function()? configured,
  }) {
    final result = LearningVocabStore(
      storageDirectory: () async => Directory('${temp.path}/$name'),
      profileScopeId: scope,
      mediaDirectory: shared ? nas.open : null,
      isMediaDirectoryConfigured: configured,
    );
    stores.add(result);
    return result;
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('vocab-sync-');
    nas = _MemoryDirectory();
    stores = [];
  });
  tearDown(() async {
    for (final s in stores) {
      await s.close();
    }
    await temp.delete(recursive: true);
  });

  test(
    'C3.1 concurrent snapshots lose one write, next sync heals both',
    () async {
      final a = store('a'), b = store('b');
      await a.load();
      await b.load();
      await a.upsert(_entry('a', 'fear'));
      await b.upsert(_entry('b', 'dune'));
      final aRead = Completer<void>(), bRead = Completer<void>();
      final releaseA = Completer<void>(), releaseB = Completer<void>();
      var reads = 0;
      nas.afterRead = () async {
        if (++reads == 1) {
          aRead.complete();
          await releaseA.future;
        } else {
          bRead.complete();
          await releaseB.future;
        }
      };
      final first = a.load();
      await aRead.future;
      final second = b.load();
      await bRead.future;
      releaseA.complete();
      await first;
      releaseB.complete();
      await second;
      nas.afterRead = null;
      expect(_entries(nas.files[_path]!), hasLength(1));
      await a.load();
      await b.load();
      expect(a.entries.map((e) => e.id), unorderedEquals(['a', 'b']));
      expect(b.entries.map((e) => e.id), unorderedEquals(['a', 'b']));
      expect(_entries(nas.files[_path]!), hasLength(2));
    },
  );

  test('C3.2 v1 migration and profile isolation', () async {
    final dir = await Directory('${temp.path}/a').create();
    final local = File('${dir.path}/vocab.json');
    await local.writeAsString(
      jsonEncode({
        'version': 1,
        'entries': [_entry('a', 'fear').toJson(), _entry('b', 'dune').toJson()],
      }),
    );
    final a = store('a');
    await a.load();
    expect(_entries(nas.files[_path]!), hasLength(2));
    expect(jsonDecode(await local.readAsString())['version'], 2);
    final b = store('b');
    await b.load();
    expect(b.entries, hasLength(2));
    final other = store('other', scope: 'server/other');
    await other.load();
    expect(other.entries, isEmpty);
  });

  test('C3.3 offline, missing config, read-only and recovery', () async {
    nas.offline = true;
    final a = store('a'), local = store('local', shared: false);
    await a.load();
    await a.upsert(_entry('a', 'fear'));
    await local.upsert(_entry('b', 'dune'));
    expect(a.entries, hasLength(1));
    expect(local.entries, hasLength(1));
    expect(a.currentSyncStatus.state, VocabSyncState.pending);
    expect(local.currentSyncStatus.state, VocabSyncState.localOnly);
    nas.offline = false;
    nas.readOnly = true;
    await a.load();
    expect(a.currentSyncStatus.state, VocabSyncState.failed);
    nas.readOnly = false;
    await a.load();
    expect(a.currentSyncStatus.state, VocabSyncState.synced);
    expect(_entries(nas.files[_path]!), hasLength(1));
  });

  test(
    'C3.3 coalesces committed writes and restores offline copy after restart',
    () async {
      final a = store('a');
      await a.load();
      final writes = nas.writes;
      final statuses = <VocabSyncState>[];
      final subscription = a.syncStatus.listen((s) => statuses.add(s.state));
      final synced = a.syncStatus.firstWhere(
        (s) => s.state == VocabSyncState.synced,
      );
      await a.upsert(_entry('a', 'fear'));
      await a.upsert(_entry('b', 'dune'));
      expect(nas.writes, writes);
      await synced.timeout(const Duration(seconds: 5));
      expect(nas.writes, writes + 1);
      expect(statuses, [VocabSyncState.pending, VocabSyncState.synced]);
      await subscription.cancel();
      nas.offline = true;
      await a.upsert(_entry('c', 'sand'));
      await a.close();
      nas.offline = false;
      final restarted = store('a');
      await restarted.load();
      expect(restarted.entries, hasLength(3));
      expect(_entries(nas.files[_path]!), hasLength(3));
    },
  );

  test('C3.3 returning to foreground retries from concrete service', () async {
    final service = EmbyViewLearningService(
      profileScopeId: 'server/user',
      preferences: () => const LocalPreferences(
        mediaFolder: MediaFolderStatus(state: MediaFolderState.authorized),
      ),
      readTranslationKey: (_) async => null,
      storageDirectory: () async => Directory('${temp.path}/service'),
      mediaDirectory: () async => nas,
    );
    addTearDown(service.close);
    nas.offline = true;
    await service.load();
    await service.saveVocab(_entry('a', 'fear'));
    nas.offline = false;
    final synced = service.syncStatus.firstWhere(
      (s) => s.state == VocabSyncState.synced,
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await synced.timeout(const Duration(seconds: 1));
    expect(_entries(nas.files[_path]!), hasLength(1));
  });

  test('U8 automatic retry backs off, uploads without interaction, resets and stops', () async {
    final clock = _FakeClock();
    await clock.run(() async {
      final a = store('a');
      nas.offline = true;
      await a.load();
      // An unavailable NAS with no local changes does not need a retry.
      final cleanOpens = nas.opens;
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, cleanOpens);

      await a.upsert(_entry('a', 'fear'));
      await clock.advance(const Duration(seconds: 2));
      expect(a.currentSyncStatus.state, VocabSyncState.pending);
      var attempts = nas.opens;
      // Each unsuccessful retry doubles the wait, capped at 5 minutes.
      for (final seconds in [30, 60, 120, 240, 300, 300]) {
        await clock.advance(Duration(seconds: seconds - 1));
        expect(nas.opens, attempts);
        await clock.advance(const Duration(seconds: 1));
        expect(nas.opens, ++attempts);
      }

      nas.offline = false;
      final synced = a.syncStatus.firstWhere(
        (s) => s.state == VocabSyncState.synced,
      );
      await clock.advance(const Duration(minutes: 5));
      await synced;
      expect(_entries(nas.files[_path]!).single['id'], 'a');
      expect(nas.opens, ++attempts);
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, attempts);

      // A clean replica does not schedule retries just because load fails.
      nas.offline = true;
      await a.load();
      attempts = nas.opens;
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, attempts);

      // Success reset the delay. A new dirty change starts at 30 seconds.
      await a.upsert(_entry('b', 'dune'));
      await clock.advance(const Duration(seconds: 2));
      attempts = nas.opens;
      await clock.advance(const Duration(seconds: 29));
      expect(nas.opens, attempts);
      await clock.advance(const Duration(seconds: 1));
      expect(nas.opens, ++attempts);
      await a.close();
      nas.offline = false;
      await clock.advance(const Duration(minutes: 30));
      expect(nas.opens, attempts);
      expect(_entries(nas.files[_path]!).single['id'], 'a');
    });
  });

  test(
    'U8 restart retries only a changed or unverified local replica',
    () async {
      final clock = _FakeClock();
      await clock.run(() async {
        final a = store('a');
        await a.upsert(_entry('a', 'fear'));
        await a.load();
        await a.close();

        nas.offline = true;
        final clean = store('a');
        await clean.load();
        final attempts = nas.opens;
        await clock.advance(const Duration(minutes: 10));
        expect(nas.opens, attempts);

        await clean.upsert(_entry('b', 'dune'));
        await clean.close();
        final dirty = store('a');
        await dirty.load();
        expect(dirty.currentSyncStatus.state, VocabSyncState.pending);
        nas.offline = false;
        final synced = dirty.syncStatus.firstWhere(
          (s) => s.state == VocabSyncState.synced,
        );
        await clock.advance(const Duration(seconds: 30));
        await synced;
        expect(_entries(nas.files[_path]!), hasLength(2));
        await dirty.close();
      });
    },
  );

  test('U8 missing configuration, read-only and corrupt files stop automatic retries', () async {
    final clock = _FakeClock();
    await clock.run(() async {
      var configured = false;
      final a = store('a', configured: () => configured);
      nas.offline = true;
      await a.upsert(_entry('a', 'fear'));
      await clock.advance(const Duration(seconds: 2));
      expect(a.currentSyncStatus.state, VocabSyncState.localOnly);
      var attempts = nas.opens;
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, attempts);

      configured = true;
      await a.load();
      expect(a.currentSyncStatus.state, VocabSyncState.pending);
      nas.offline = false;
      nas.readOnly = true;
      await a.load();
      expect(a.currentSyncStatus.state, VocabSyncState.failed);
      expect(a.currentSyncStatus.reason, isNotEmpty);
      attempts = nas.opens;
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, attempts);

      nas.readOnly = false;
      await a.load();
      expect(a.currentSyncStatus.state, VocabSyncState.synced);
      await a.upsert(_entry('b', 'dune'));
      nas.files[_path] = Uint8List.fromList(utf8.encode('{broken'));
      await clock.advance(const Duration(seconds: 2));
      expect(a.currentSyncStatus.state, VocabSyncState.failed);
      attempts = nas.opens;
      await clock.advance(const Duration(minutes: 10));
      expect(nas.opens, attempts);
      expect(utf8.decode(nas.files[_path]!), '{broken');

      nas.files.remove(_path);
      await a.load();
      expect(a.currentSyncStatus.state, VocabSyncState.synced);
      expect(_entries(nas.files[_path]!), hasLength(2));
      await a.close();
    });
  });

  test('C3.4 tombstone hides old data and deliberate save revives', () async {
    final a = store('a'), b = store('b');
    await a.upsert(_entry('a', 'fear'));
    await a.load();
    await b.load();
    await a.remove('a');
    expect(a.entries, isEmpty);
    await a.load();
    await b.load();
    expect(b.entries, isEmpty);
    expect(b.findWord('fear'), isNull);
    expect(_entries(nas.files[_path]!).single['deletedAt'], isNotNull);
    await b.setMastered('a', true);
    expect(b.entries, isEmpty);
    await b.upsert(_entry('b', 'FEAR'));
    expect(b.entries.single.deletedAt, isNull);
    await b.load();
    await a.load();
    expect(a.entries.single.id, 'a');
  });

  test('C3.5 same word merges newest content, oldest identity, max reviews; quotes by id', () async {
    final a = store('a'), b = store('b');
    await a.upsert(_entry('a', 'fear').copyWith(reviewCount: 3));
    await b.upsert(_entry('b', 'Fear!', day: 2).copyWith(meaning: 'new'));
    await a.upsert(_entry('q1', 'fear', kind: VocabKind.quote));
    await b.upsert(_entry('q2', 'fear', kind: VocabKind.quote));
    await a.load();
    await b.load();
    await a.load();
    for (final s in [a, b]) {
      final word = s.entries.singleWhere((e) => e.kind == VocabKind.word);
      expect(word.id, 'a');
      expect(word.createdAt, DateTime.utc(2025));
      expect(word.meaning, 'new');
      expect(word.reviewCount, 3);
      expect(s.entries, hasLength(3));
    }
  });

  test(
    'C3.6 corrupt NAS preserved, local unchanged and failed status',
    () async {
      final a = store('a');
      await a.upsert(_entry('a', 'fear'));
      await a.load();
      final local = File('${temp.path}/a/vocab.json');
      final before = await local.readAsString();
      for (final corrupt in [
        '{"entries":[',
        '{"version":99,"entries":[]}',
        '{"version":2,"entries":[{}]}',
      ]) {
        nas.files[_path] = Uint8List.fromList(utf8.encode(corrupt));
        await a.load();
        expect(a.currentSyncStatus.state, VocabSyncState.failed);
        expect(utf8.decode(nas.files[_path]!), corrupt);
        expect(await local.readAsString(), before);
      }
    },
  );

  test('C3.8 clip round trip, merge fallback and immutable files', () async {
    final a = store('a'), b = store('b');
    final clip = await a.writeClip('a', Uint8List.fromList([1, 2, 3]));
    expect(clip, 'a.m4a');
    final original = _entry('a', 'fear').copyWith(clip: clip);
    expect(VocabEntry.fromJson(original.toJson()).clip, clip);
    await a.upsert(original);
    await b.upsert(_entry('b', 'fear', day: 2));
    await a.load();
    await b.load();
    expect(b.entries.single.clip, clip);
    expect(await b.readClip(clip), [1, 2, 3]);
    expect(await b.writeClip('a', Uint8List.fromList([9])), clip);
    expect(await a.readClip(clip), [1, 2, 3]);
    final encodedClip = await a.writeClip('id/part', Uint8List.fromList([4]));
    expect(encodedClip, 'id%2Fpart.m4a');
    expect(await a.readClip(encodedClip), [4]);
    await b.remove('a');
    await b.load();
    expect(nas.files['.embyview/vocab/server/user/clips/a.m4a'], [1, 2, 3]);
  });
}
