import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/offline_playback_tracker.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';

DownloadedItemsCompanion movie({String? path}) => DownloadedItemsCompanion(
  itemId: const Value('film'),
  serverId: const Value('server'),
  type: const Value('Movie'),
  name: const Value('film'),
  metadataJson: Value(
    jsonEncode({
      'Id': 'film',
      'Name': 'film',
      'Type': 'Movie',
      'RunTimeTicks': 1000000000,
    }),
  ),
  localFilePath: Value(path),
  downloadStatus: const Value(2),
);

void main() {
  late OfflineDatabase db;
  late PhoneOfflineRepository a, b;
  setUp(() {
    db = OfflineDatabase(NativeDatabase.memory());
    a = PhoneOfflineRepository(db, 'server', userId: 'a');
    b = PhoneOfflineRepository(db, 'server', userId: 'b');
  });
  tearDown(() => db.close());

  test(
    'late old job writes cannot recreate or overwrite the new generation',
    () async {
      await a.upsertItem(movie());
      final old = (await a.beginJob('film'))!;
      final delayed = Completer<void>();
      final late = a.inJob(old, () async {
        await delayed.future;
        await a.updateDownloadStatus('film', 3, error: 'old job');
        await a.setLocalFilePath('film', 'old-file');
        await a.setImagePaths('film', poster: 'old-poster');
        await a.upsertItem(movie(path: 'old-file'));
        await a.deleteItem('film');
      });
      expect(
        (await a.invalidateAndDelete(
          'film',
          expectedGeneration: old.generation,
        )).removed,
        true,
      );
      final next = (await b.beginJob('film'))!;
      expect(next.generation, greaterThan(old.generation));
      await b.inJob(next, () => b.upsertItem(movie(path: 'new-file')));
      delayed.complete();
      await late;
      final row = (await b.getItem('film'))!;
      expect(row.jobGeneration, next.generation);
      expect(row.localFilePath, 'new-file');
      expect(row.downloadStatus, 2);
      expect(row.posterPath, isNull);
    },
  );

  test('delete during staged subtitle copy leaves only the new generation formal file', () async {
    final dir = await Directory.current.createTemp('.phone-job-subtitles-');
    addTearDown(() => dir.delete(recursive: true));
    await a.upsertItem(movie());
    final old = (await a.beginJob('film'))!;
    final oldDir = await old.directory(dir).create(recursive: true);
    final oldDraft = File('${oldDir.path}/media_sub_1.srt.evasset-old.tmp');
    final oldFormal = File('${oldDir.path}/media_sub_1.srt');
    final entered = Completer<void>(), release = Completer<void>();
    final late = a.inJob(old, () async {
      await oldDraft.writeAsString('old partial');
      entered.complete();
      await release.future;
      await oldDraft.writeAsString('old content');
      return a.publishJobFile(oldDraft, oldFormal);
    });
    await entered.future;
    await a.invalidateAndDelete('film');
    final next = (await b.beginJob('film'))!;
    final nextDir = await next.directory(dir).create(recursive: true);
    final newDraft = File('${nextDir.path}/media_sub_1.srt.evasset-new.tmp');
    final newFormal = File('${nextDir.path}/media_sub_1.srt');
    await b.inJob(next, () async {
      await b.upsertItem(movie(path: '${nextDir.path}/media.mkv'));
      await newDraft.writeAsString('new subtitle');
      expect(await b.publishJobFile(newDraft, newFormal), true);
    });
    release.complete();
    expect(await late, false);
    expect(await oldDraft.exists(), false);
    expect(await oldFormal.exists(), false);
    expect(await newFormal.readAsString(), 'new subtitle');
  });

  test(
    'users share downloads but not pending records or sync commit identity',
    () async {
      await a.upsertItem(movie());
      await OfflinePlaybackTracker.recordPhonePosition(
        a,
        'film',
        const Duration(seconds: 20),
        const Duration(seconds: 100),
      );
      final snapshot = (await a.getUnsyncedProgress()).single;
      expect((await b.getItem('film'))!.playbackPositionTicks, 0);
      expect(await b.getUnsyncedProgress(), isEmpty);
      await OfflinePlaybackTracker.recordPhonePosition(
        b,
        'film',
        const Duration(seconds: 30),
        const Duration(seconds: 100),
      );
      final newSnapshot = (await b.getUnsyncedProgress()).single;
      expect(
        await b.commitPhoneProgress(snapshot, 200000000, snapshot.metadataJson),
        false,
      );
      expect(
        await a.commitPhoneProgress(snapshot, 200000000, snapshot.metadataJson),
        true,
      );
      expect(
        (await b.getUnsyncedProgress()).single.playbackPositionTicks,
        newSnapshot.playbackPositionTicks,
      );
      expect((await a.getItem('film'))!.progressSynced, true);
      expect((await b.getItem('film'))!.progressSynced, false);
    },
  );

  test('legacy pending progress is claimed once, survives deletion, is not visible to another user', () async {
    final legacy = PhoneOfflineRepository(db, 'server');
    await legacy.upsertItem(
      movie().copyWith(
        playbackPositionTicks: const Value(70000000),
        progressSynced: const Value(false),
      ),
    );
    expect(
      (await a.getUnsyncedProgress()).single.playbackPositionTicks,
      70000000,
    );
    expect(await b.getUnsyncedProgress(), isEmpty);
    await b.invalidateAndDelete('film');
    expect(
      (await a.getUnsyncedProgress()).single.playbackPositionTicks,
      70000000,
    );
  });
}
