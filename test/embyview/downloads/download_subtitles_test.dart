import 'dart:io';
import 'dart:async';

import 'package:drift/native.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/downloads/download_subtitles.dart';
import 'package:moonfin/embyview/subtitles/store/local_media_directory.dart';
import 'package:moonfin/embyview/subtitles/store/media_directory_paths.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_media.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_store.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'NAS unavailability produces an empty bundle and a subtitle notice',
    () async {
      final bundle = await DownloadSubtitleBundle.optionalNas(
        () async => throw folderUnavailable,
      );
      expect(bundle.sizeBytes, 0);
      expect(bundle.streams, isEmpty);
      expect(bundle.skippedReason, '字幕未拷贝（NAS 未授权）');
      await expectLater(
        DownloadSubtitleBundle.optionalNas(
          () async => throw StateError('other'),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'real subtitle bundle cannot publish after deleting its generation',
    () async {
      final dir = await Directory.current.createTemp('.nas-copy-generation-');
      final db = OfflineDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      final repo = PhoneOfflineRepository(db, 'server', userId: 'a');
      final nas = await Directory(p.join(dir.path, 'nas')).create();
      const script = '1\n00:00:01,000 --> 00:00:02,000\n你好\n';
      await File(p.join(nas.path, 'episode.strm')).writeAsString('fixture');
      await File(p.join(nas.path, 'episode.zh.srt')).writeAsString(script);
      final store = SubtitleStore(
        mediaDirectory: () => LocalMediaDirectory.open(
          MediaFolderStatus(
            state: MediaFolderState.authorized,
            localRoot: nas.path,
            writable: true,
          ),
        ),
        localDirectory: () async => Directory(p.join(dir.path, 'cache')),
      );
      final bundle = await DownloadSubtitleBundle.load(
        store,
        const SubtitleMedia(
          itemId: 'episode',
          mediaSourceId: 'source',
          itemFilePath: '/mnt/media/episode.strm',
        ),
        occupiedIndices: [],
      );
      final old = (await repo.beginJob('episode'))!;
      final oldDir = await old.directory(dir).create(recursive: true);
      final entered = Completer<void>(), release = Completer<void>();
      final copying = repo.inJob(
        old,
        () => bundle.copyBeside(
          File(p.join(oldDir.path, 'media.mkv')),
          publish: (draft, target) async {
            entered.complete();
            await release.future;
            return repo.publishJobFile(draft, target);
          },
        ),
      );
      final failed = expectLater(copying, throwsA(isA<StaleDownloadJob>()));
      await entered.future;
      await repo.invalidateAndDelete('episode');
      final next = (await repo.beginJob('episode'))!;
      final nextDir = await next.directory(dir).create(recursive: true);
      await repo.inJob(
        next,
        () => bundle.copyBeside(
          File(p.join(nextDir.path, 'media.mkv')),
          publish: repo.publishJobFile,
        ),
      );
      release.complete();
      await failed;
      expect(await oldDir.list().where((f) => f is File).length, 0);
      final output = await nextDir.list().where((f) => f is File).single;
      expect(p.basename(output.path), 'media_sub_0.srt');
      expect(await File(output.path).readAsString(), script);
    },
  );

  test(
    'scan NAS sidecars, count exact bytes, copy with offline stream indices',
    () async {
      final work = await Directory.current.createTemp(
        '.download-subtitles-test-',
      );
      addTearDown(() => work.delete(recursive: true));
      final nas = await Directory(p.join(work.path, 'nas')).create();
      const script = '1\n00:00:01,000 --> 00:00:02,000\n你好\n';
      await File(p.join(nas.path, 'episode.strm')).writeAsString('fixture');
      await File(p.join(nas.path, 'episode.zh.srt')).writeAsString(script);
      await File(p.join(nas.path, 'episode.en.srt'))
          .writeAsString(script.replaceAll('你好', 'Hello'));
      await File(p.join(nas.path, 'other.en.srt')).writeAsString(script);
      final store = SubtitleStore(
        mediaDirectory: () => LocalMediaDirectory.open(
          MediaFolderStatus(
            state: MediaFolderState.authorized,
            localRoot: nas.path,
            writable: true,
          ),
        ),
        localDirectory: () async => Directory(p.join(work.path, 'cache')),
      );
      final bundle = await DownloadSubtitleBundle.load(
        store,
        const SubtitleMedia(
          itemId: 'episode',
          mediaSourceId: 'source',
          itemFilePath: '/mnt/media/episode.strm',
        ),
        occupiedIndices: [0, 1, 3],
      );
      expect(
        bundle.subtitles.map((s) => s.language),
        unorderedEquals(['zh', 'en']),
      );
      expect(bundle.subtitles.map((s) => s.index), [2, 4]);
      final video = File(p.join(work.path, 'Episode.mkv'));
      await bundle.copyBeside(video);
      var sum = 0;
      for (final s in bundle.subtitles) {
        final file = s.fileFor(video);
        expect(await file.readAsBytes(), s.bytes);
        sum += await file.length();
        expect(s.stream['Index'], s.index);
        expect(s.stream['IsExternal'], true);
      }
      expect(sum, bundle.sizeBytes);
      await expectLater(
        bundle.copyBeside(video),
        throwsA(isA<FileSystemException>()),
      );
    },
  );
}
