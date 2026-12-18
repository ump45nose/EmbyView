import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/downloads/native_transfer_receipt.dart';

/// Simulates desktop background_downloader's worker isolate lifecycle:
/// `processStatusUpdateInIsolate` calls `onTaskFinished` WITHOUT awaiting
/// the returned Future, and immediately terminates the isolate.
void _workerIsolateMain(List<Object> args) {
  final replyPort = args[0] as SendPort;
  final taskId = args[1] as String;
  final savePath = args[2] as String;
  final task = bgd.DownloadTask(
    taskId: taskId,
    url: 'https://fixture.invalid/$taskId',
    filename: '$taskId.part',
    metaData: jsonEncode({'savePath': savePath}),
  );
  final update = bgd.TaskStatusUpdate(task, bgd.TaskStatus.complete);
  // Intentionally fire-and-forget, matching desktop/isolate.dart:317.
  unawaited(recordPhoneNativeStatus(update));
  replyPort.send('done');
}

int? _countOpenFds() {
  final fdDir = Platform.isMacOS
      ? Directory('/dev/fd')
      : Platform.isLinux
      ? Directory('/proc/self/fd')
      : null;
  if (fdDir == null || !fdDir.existsSync()) return null;
  return fdDir.listSync().length;
}

void main() {
  test(
    '4f: completing N segments in short-lived isolates leaves no draft files and does not leak file descriptors',
    () async {
      final work = await Directory.current.createTemp('.r4-4f-receipts-');
      addTearDown(() => work.delete(recursive: true));

      // Warm up one isolate so any one-time VM/runtime FDs are accounted for.
      Future<void> runOneSegment(int index) async {
        final done = ReceivePort();
        final taskId = 'seg-$index';
        final savePath = '${work.path}/$index.part';
        await Isolate.spawn(_workerIsolateMain, [
          done.sendPort,
          taskId,
          savePath,
        ]);
        await done.first;
        done.close();
      }

      await runOneSegment(0);
      final baselineFds = _countOpenFds();

      const segmentCount = 25;
      for (var i = 1; i <= segmentCount; i++) {
        await runOneSegment(i);
      }

      // 1. Every receipt is atomically written and readable.
      for (var i = 0; i <= segmentCount; i++) {
        final read = readPhoneNativeStatus('${work.path}/$i.part', 'seg-$i');
        expect(read, isNotNull, reason: 'receipt $i should be persisted');
        expect(read!.status, bgd.TaskStatus.complete);
      }

      // 2. Zero *.new draft files remain on disk.
      final leftoverDrafts = work
          .listSync()
          .where((e) => e.path.endsWith('.new'))
          .toList();
      expect(leftoverDrafts, isEmpty);

      // 3. Open file descriptor count does not grow with N.
      final afterFds = _countOpenFds();
      if (baselineFds != null && afterFds != null) {
        expect(
          afterFds - baselineFds,
          lessThan(segmentCount ~/ 2),
          reason:
              'FD count grew from $baselineFds to $afterFds after $segmentCount segments',
        );
      }

      // 4. On macOS, verify via lsof that zero *.new handles are held open.
      if (Platform.isMacOS) {
        final lsof = Process.runSync('lsof', ['-p', '$pid']);
        if (lsof.exitCode == 0) {
          final leakedLines = (lsof.stdout as String)
              .split('\n')
              .where((line) => line.contains('.native-state.json.'))
              .toList();
          expect(leakedLines, isEmpty);
        }
      }
    },
  );
}
