import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/embyview/downloads/plugin_staging_cleanup.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';

class _MockDownloader extends Mock implements bgd.FileDownloader {}

class _MockDatabase extends Mock implements bgd.Database {}

class _MockStorage extends Mock implements bgd.PersistentStorage {}

void main() {
  test(
    'cleanupPluginTaskStaging deletes failed task temp file and resume data while preserving paused task',
    () async {
      final work = await Directory.current.createTemp('.r4-4c-task-');
      addTearDown(() => work.delete(recursive: true));
      final incoming = Directory('${work.path}/.incoming')..createSync();
      final failedTemp = File(
        '${incoming.path}/com.bbflight.background_downloader101',
      )..writeAsBytesSync(List.filled(1024, 1));
      final pausedTemp = File(
        '${incoming.path}/com.bbflight.background_downloader202',
      )..writeAsBytesSync(List.filled(2048, 2));

      final failedTask = bgd.DownloadTask(
        taskId: 'task-failed',
        url: 'https://fixture.invalid/a',
        filename: 'a.mkv',
      );
      final failedResume = bgd.ResumeData(failedTask, failedTemp.path, 1024);

      final dl = _MockDownloader();
      final db = _MockDatabase();
      final storage = _MockStorage();
      when(() => dl.database).thenReturn(db);
      when(() => db.storage).thenReturn(storage);
      when(
        () => storage.retrieveResumeData('task-failed'),
      ).thenAnswer((_) async => failedResume);
      when(
        () => storage.removeResumeData('task-failed'),
      ).thenAnswer((_) async {});
      when(
        () => db.deleteRecordWithId('task-failed'),
      ).thenAnswer((_) async {});

      await cleanupPluginTaskStaging('task-failed', downloader: dl);

      expect(failedTemp.existsSync(), isFalse);
      expect(pausedTemp.existsSync(), isTrue);
      verify(() => storage.removeResumeData('task-failed')).called(1);
      verify(() => db.deleteRecordWithId('task-failed')).called(1);
    },
  );

  test(
    'cleanupPluginItemStaging removes transcoded and 115 segmented staging files for deleted item only',
    () async {
      final work = await Directory.current.createTemp('.r4-4c-item-');
      addTearDown(() => work.delete(recursive: true));
      final incoming = Directory('${work.path}/.incoming')..createSync();
      final savePath = '${work.path}/EmbyViewPhone/s1/item-a/media.mkv';
      final partsDir = SegmentedTransfer.partsFor(savePath);

      final segTemp = File(
        '${incoming.path}/com.bbflight.background_downloader301',
      )..writeAsBytesSync(List.filled(512, 3));
      final transcodeTemp = File(
        '${incoming.path}/com.bbflight.background_downloader302',
      )..writeAsBytesSync(List.filled(512, 4));
      final otherPausedTemp = File(
        '${incoming.path}/com.bbflight.background_downloader303',
      )..writeAsBytesSync(List.filled(512, 5));

      final segTask = bgd.DownloadTask(
        taskId: 'seg-a-1',
        url: 'https://fixture.invalid/seg',
        filename: '0.evpart-1-1.pending',
        group: SegmentedTransfer.group,
        metaData: jsonEncode({
          'savePath': '${partsDir.path}/0.evpart-1-1.pending',
          'EmbyViewJobServerId': 's1',
        }),
      );
      final transcodeTask = bgd.DownloadTask(
        taskId: 'transcode-a',
        url: 'https://fixture.invalid/transcode',
        filename: 'media.mp4',
        metaData: jsonEncode({
          'itemId': 'item-a',
          'EmbyViewJobServerId': 's1',
          'savePath': savePath,
        }),
      );
      final otherTask = bgd.DownloadTask(
        taskId: 'paused-b',
        url: 'https://fixture.invalid/other',
        filename: 'other.mkv',
        metaData: jsonEncode({
          'itemId': 'item-b',
          'EmbyViewJobServerId': 's1',
        }),
      );

      final dl = _MockDownloader();
      final db = _MockDatabase();
      final storage = _MockStorage();
      when(() => dl.database).thenReturn(db);
      when(() => db.storage).thenReturn(storage);
      when(() => storage.retrieveAllResumeData()).thenAnswer(
        (_) async => [
          bgd.ResumeData(segTask, segTemp.path, 512),
          bgd.ResumeData(transcodeTask, transcodeTemp.path, 512),
          bgd.ResumeData(otherTask, otherPausedTemp.path, 512),
        ],
      );
      when(() => storage.removeResumeData(any())).thenAnswer((_) async {});
      when(() => db.deleteRecordWithId(any())).thenAnswer((_) async {});

      await cleanupPluginItemStaging(
        itemId: 'item-a',
        serverId: 's1',
        savePath: savePath,
        downloader: dl,
      );

      expect(segTemp.existsSync(), isFalse);
      expect(transcodeTemp.existsSync(), isFalse);
      expect(otherPausedTemp.existsSync(), isTrue);
      verify(() => storage.removeResumeData('seg-a-1')).called(1);
      verify(() => storage.removeResumeData('transcode-a')).called(1);
      verifyNever(() => storage.removeResumeData('paused-b'));
    },
  );

  test(
    'sweepPluginStagingDir deletes unmapped ENOSPC leftovers while protecting paused resume temp files',
    () async {
      final work = await Directory.current.createTemp('.r4-4c-sweep-');
      addTearDown(() => work.delete(recursive: true));
      final incoming = Directory('${work.path}/.incoming')..createSync();

      final leftover = File(
        '${incoming.path}/com.bbflight.background_downloader999',
      )..writeAsBytesSync(List.filled(4096, 9));
      final pausedFile = File(
        '${incoming.path}/com.bbflight.background_downloader888',
      )..writeAsBytesSync(List.filled(4096, 8));
      final unrelated = File('${incoming.path}/keep.txt')
        ..writeAsStringSync('keep');

      final pausedTask = bgd.DownloadTask(
        taskId: 'paused-1',
        url: 'https://fixture.invalid/paused',
        filename: 'p.mkv',
      );
      final pausedRecord = bgd.TaskRecord(
        pausedTask,
        bgd.TaskStatus.paused,
        0.5,
        8192,
      );
      final pausedResume = bgd.ResumeData(pausedTask, pausedFile.path, 4096);

      // While another task is running, fresh unmapped files stay untouched.
      final runningRecord = bgd.TaskRecord(
        bgd.DownloadTask(
          taskId: 'running-1',
          url: 'https://fixture.invalid/run',
          filename: 'r.mkv',
        ),
        bgd.TaskStatus.running,
        0.1,
        8192,
      );
      await sweepPluginStagingDir(
        staging: incoming,
        hasInFlightDownloads: false,
        resumeData: [pausedResume],
        records: [pausedRecord, runningRecord],
      );
      expect(leftover.existsSync(), isTrue);
      expect(pausedFile.existsSync(), isTrue);

      // Once nothing is running/enqueued (only paused task remains), unmapped
      // leftover is deleted immediately while paused task's temp file stays.
      await sweepPluginStagingDir(
        staging: incoming,
        hasInFlightDownloads: false,
        resumeData: [pausedResume],
        records: [pausedRecord],
      );
      expect(leftover.existsSync(), isFalse);
      expect(pausedFile.existsSync(), isTrue);
      expect(unrelated.existsSync(), isTrue);
    },
  );
}
