import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';
import 'package:playback_core/playback_core.dart';

const address = StreamResolutionResult(
  streamUrl: 'https://download.115.com/fixture',
  mediaSourceId: 'source',
  playMethod: StreamPlayMethod.directPlay,
);

void main() {
  test(
    'failed segment retries only itself; fresh address for every range',
    () async {
      final dir = await Directory.current.createTemp('.segment-test-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/video');
      final ranges = <(int, int)>[];
      final progress = <int>[];
      var resolutions = 0;
      final transfer = SegmentedTransfer(
        partBytes: 4,
        downloadPart:
            (_, destination, start, end, total, token, wifi, report) async {
              expect(total, 10);
              expect(wifi, isTrue);
              ranges.add((start, end));
              if (ranges.length == 2) throw StateError('HTTP 403');
              await destination.writeAsBytes([
                for (var i = start; i <= end; i++) i,
              ]);
            },
      );
      await transfer.transfer(
        destination: file,
        total: 10,
        mediaSourceId: 'source',
        freshAddress: () async {
          resolutions++;
          return address;
        },
        cancelToken: CancelToken(),
        wifiOnly: true,
        onProgress: (done, _, {bytesPerSecond}) => progress.add(done),
      );
      expect(ranges, [(0, 3), (4, 7), (4, 7), (8, 9)]);
      expect(resolutions, 4);
      expect(progress, [4, 4, 8, 10]);
      expect(await file.readAsBytes(), List.generate(10, (i) => i));
      await SegmentedTransfer.discard(file.path);
      expect(await SegmentedTransfer.partsFor(file.path).exists(), isFalse);
    },
  );

  test(
    'three failures retain committed checkpoint; restarted transfer skips it',
    () async {
      final dir = await Directory.current.createTemp('.segment-restart-test-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/video');
      final ranges = <int>[];
      Future<void> run(bool fail) =>
          SegmentedTransfer(
            partBytes: 4,
            downloadPart:
                (_, destination, start, end, total, token, wifi, report) async {
                  ranges.add(start);
                  if (fail && start == 4) throw StateError('403');
                  await destination.writeAsBytes([
                    for (var i = start; i <= end; i++) i,
                  ]);
                },
          ).transfer(
            destination: file,
            total: 10,
            mediaSourceId: 'source',
            freshAddress: () async => address,
            cancelToken: CancelToken(),
            wifiOnly: false,
            onProgress: (_, _, {bytesPerSecond}) {},
          );
      await expectLater(run(true), throwsStateError);
      expect(ranges, [0, 4, 4, 4]);
      expect(
        await File('${SegmentedTransfer.partsFor(file.path).path}/0.part')
            .length(),
        4,
      );
      ranges.clear();
      await run(false);
      expect(ranges, [4, 8]);
      expect(await file.readAsBytes(), List.generate(10, (i) => i));
      await SegmentedTransfer.discard(file.path);
    },
  );
  test(
    'a refreshed address or a restart cannot change a checkpoint version',
    () async {
      final dir = await Directory.current.createTemp('.segment-version-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/video');
      final ranges = <int>[];
      var resolutions = 0;
      final transfer = SegmentedTransfer(
        partBytes: 4,
        downloadPart: (_, path, start, end, total, token, wifi, report) async {
          ranges.add(start);
          if (ranges.length == 2) throw StateError('HTTP 403');
          await path.writeAsBytes([for (var i = start; i <= end; i++) i]);
        },
      );
      Future<void> run(String version) => transfer.transfer(
        destination: file,
        total: 8,
        mediaSourceId: version,
        freshAddress: () async => ++resolutions == 3
            ? const StreamResolutionResult(
                streamUrl: 'https://download.115.com/other',
                mediaSourceId: 'other',
                playMethod: StreamPlayMethod.directPlay,
              )
            : address,
        cancelToken: CancelToken(),
        wifiOnly: false,
        onProgress: (_, _, {bytesPerSecond}) {},
      );
      final wrongVersion = throwsA(
        isA<EmbyViewFailure>().having(
          (e) => e.reason,
          'reason',
          contains('版本'),
        ),
      );
      await expectLater(run('source'), wrongVersion);
      await expectLater(run('other'), wrongVersion);
      expect(await file.exists(), isFalse);
      expect(ranges, [0, 4]);
      expect(resolutions, 3);
      await run('source');
      expect(ranges, [0, 4, 4]);
      expect(await file.readAsBytes(), List.generate(8, (i) => i));
    },
  );

  test('deleted old native attempt can finish late without corrupting new download', () async {
    final dir = await Directory.current.createTemp('.segment-isolation-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/video');
    final entered = Completer<File>(),
        release = Completer<void>(),
        lateDone = Completer<void>();
    final token = CancelToken();
    Future<void> run(SegmentedTransfer engine, CancelToken cancel) =>
        engine.transfer(
          destination: file,
          total: 4,
          mediaSourceId: 'source',
          freshAddress: () async => address,
          cancelToken: cancel,
          wifiOnly: false,
          onProgress: (_, __, {bytesPerSecond}) {},
        );
    final old = run(
      SegmentedTransfer(
        partBytes: 4,
        downloadPart: (_, path, start, end, total, cancel, wifi, report) async {
          entered.complete(path);
          await release.future; // deliberately ignores native cancellation
          await path.parent.create(recursive: true);
          await path.writeAsBytes([9, 9, 9, 9]);
          lateDone.complete();
        },
      ),
      token,
    );
    final oldPath = await entered.future;
    final abandoned = expectLater(old, throwsA(isA<DioException>()));
    token.cancel();
    await abandoned;
    await SegmentedTransfer.discard(file.path);
    final newEngine = SegmentedTransfer(
      partBytes: 4,
      downloadPart: (_, path, start, end, total, cancel, wifi, report) async {
        expect(path.path, isNot(oldPath.path));
        await path.writeAsBytes([1, 2, 3, 4]);
      },
    );
    await run(newEngine, CancelToken());
    release.complete();
    await lateDone.future;
    // The abandoned attempt has its own cleanup, never a checkpoint.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
    expect(
      await File('${SegmentedTransfer.partsFor(file.path).path}/0.part')
          .readAsBytes(),
      [1, 2, 3, 4],
    );
    expect(await oldPath.exists(), false);
  });

  test(
    'startup sweep removes only unreferenced phone temporary filenames',
    () async {
      final dir = await Directory.current.createTemp('.segment-orphan-');
      addTearDown(() => dir.delete(recursive: true));
      final root = await Directory('${dir.path}/EmbyViewPhone').create();
      final parts = await Directory(
        '${root.path}/server/item/media.mkv.embyview-parts',
      ).create(recursive: true);
      Future<File> make(String path) => File(path).writeAsBytes([1]);
      final keep = await make('${parts.path}/0.evpart-1-1.pending');
      final orphan = await make('${parts.path}/4.evpart-2-2.pending');
      final legacy = await make('${parts.path}/8.part.pending');
      final legacyManifest = await make('${parts.path}/manifest.json.new');
      final legacyDraft = await make(
        '${parts.parent.path}/media.mkv.assembling',
      );
      final checkpoint = await make('${parts.path}/0.part');
      final manifest = await make('${parts.path}/manifest.json');
      final unrelated = await make('${parts.path}/random.pending');
      final draft = await make(
        '${parts.parent.path}/media.mkv.assembling.evpart-3-3',
      );
      final unrelatedDraft = await make(
        '${parts.parent.path}/custom.assembling',
      );
      final outside = await make('${dir.path}/media.mkv.assembling.evpart-4-4');
      await SegmentedTransfer.sweepOrphanTemps(root, {keep.path});
      for (final f in [
        keep,
        checkpoint,
        manifest,
        unrelated,
        unrelatedDraft,
        outside,
      ]) {
        expect(await f.exists(), true);
      }
      for (final f in [orphan, legacy, draft, legacyManifest, legacyDraft]) {
        expect(await f.exists(), false);
      }
    },
  );

  test('probe uses actual HTTP 206 Content-Range decimal size', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      expect(req.headers.value('range'), 'bytes=0-0');
      expect(req.headers.value('user-agent'), 'Mozilla/5.0');
      req.response.statusCode = 206;
      req.response.headers.set('Content-Range', 'bytes 0-0/791853344');
      req.response.contentLength = 1;
      req.response.add([42]);
      await req.response.close();
    });
    final size = await SegmentedTransfer.probeSize(
      StreamResolutionResult(
        streamUrl: 'http://127.0.0.1:${server.port}/file',
        mediaSourceId: 'source',
        playMethod: StreamPlayMethod.directPlay,
        requestHeaders: const {'User-Agent': 'Mozilla/5.0'},
      ),
    );
    expect(size, 791853344);
  });

  test(
    'exactly divisible size, continuous progress and speed inside segments',
    () async {
      final work = await Directory.current.createTemp('.segment-boundary-');
      addTearDown(() => work.delete(recursive: true));
      final file = File('${work.path}/video');
      final ranges = <(int, int)>[];
      final samples = <(int, int?)>[];
      await SegmentedTransfer(
        partBytes: 4,
        downloadPart: (_, dest, start, end, total, token, wifi, report) async {
          ranges.add((start, end));
          report(1, 6400000);
          report(3, 6500000);
          await dest.writeAsBytes(
            List.generate(end - start + 1, (i) => start + i),
          );
        },
      ).transfer(
        destination: file,
        total: 8,
        mediaSourceId: 'source',
        freshAddress: () async => address,
        cancelToken: CancelToken(),
        wifiOnly: false,
        onProgress: (received, total, {bytesPerSecond}) =>
            samples.add((received, bytesPerSecond)),
      );
      expect(ranges, [(0, 3), (4, 7)]);
      expect(samples, [
        (1, 6400000),
        (3, 6500000),
        (4, null),
        (5, 6400000),
        (7, 6500000),
        (8, null),
      ]);
      expect(await file.readAsBytes(), List.generate(8, (i) => i));
    },
  );

  test('interrupted assembly frees draft and resumes from verified parts', () async {
    final work = await Directory.current.createTemp('.assembly-interrupt-');
    addTearDown(() => work.delete(recursive: true));
    final file = File('${work.path}/video');
    final token = CancelToken();
    var downloads = 0, writes = 0;
    PartDownload part =
        (_, dest, start, end, total, token, wifi, progress) async {
          downloads++;
          await dest.writeAsBytes(
            List.generate(end - start + 1, (i) => start + i),
          );
        };
    Future<void> run(SegmentedTransfer transfer, CancelToken cancel) =>
        transfer.transfer(
          destination: file,
          total: 8,
          mediaSourceId: 'source',
          freshAddress: () async => address,
          cancelToken: cancel,
          wifiOnly: false,
          onProgress: (_, _, {bytesPerSecond}) {},
        );
    await expectLater(
      run(
        SegmentedTransfer(
          partBytes: 4,
          downloadPart: part,
          writeChunk: (out, chunk) async {
            await out.writeFrom(chunk);
            if (++writes == 1) token.cancel('interrupted');
          },
        ),
        token,
      ),
      throwsA(isA<DioException>()),
    );
    expect(await file.exists(), false);
    expect(await SegmentedTransfer.assemblyDraft(file.path).exists(), false);
    expect(await SegmentedTransfer.committedBytes(file.path), 8);
    // Simulate an actual kill leaving a partial draft and a pre-fix short file.
    await SegmentedTransfer.assemblyDraft(file.path).writeAsBytes([1, 2]);
    await file.writeAsBytes([1, 2]);
    await SegmentedTransfer.cleanupUncommittedAssembly(
      file.path,
      validated: false,
    );
    expect(await file.exists(), false);
    expect(await SegmentedTransfer.assemblyDraft(file.path).exists(), false);
    await run(
      SegmentedTransfer(partBytes: 4, downloadPart: part),
      CancelToken(),
    );
    expect(downloads, 2);
    expect(await file.readAsBytes(), List.generate(8, (i) => i));
  });

  test('disk-full during assembly does not lose completed parts or expose partial video', () async {
    final work = await Directory.current.createTemp('.assembly-full-');
    addTearDown(() => work.delete(recursive: true));
    final file = File('${work.path}/video');
    var downloads = 0;
    PartDownload part =
        (_, dest, start, end, total, token, wifi, progress) async {
          downloads++;
          await dest.writeAsBytes(
            List.generate(end - start + 1, (i) => start + i),
          );
        };
    Future<void> run(SegmentedTransfer transfer) => transfer.transfer(
      destination: file,
      total: 8,
      mediaSourceId: 'source',
      freshAddress: () async => address,
      cancelToken: CancelToken(),
      wifiOnly: false,
      onProgress: (_, _, {bytesPerSecond}) {},
    );
    await expectLater(
      run(
        SegmentedTransfer(
          partBytes: 4,
          downloadPart: part,
          writeChunk: (out, chunk) async {
            await out.writeFrom(chunk.sublist(0, 1));
            throw const FileSystemException('No space left on device');
          },
        ),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await file.exists(), false);
    expect(await SegmentedTransfer.assemblyDraft(file.path).exists(), false);
    expect(await SegmentedTransfer.committedBytes(file.path), 8);
    await run(SegmentedTransfer(partBytes: 4, downloadPart: part));
    expect(downloads, 2);
    expect(await file.length(), 8);
  });
  test('pause during assembly blocks writes until resumed', () async {
    final work = await Directory.current.createTemp('.assembly-pause-');
    addTearDown(() => work.delete(recursive: true));
    final file = File('${work.path}/video');
    final gate = Completer<void>(), waiting = Completer<void>();
    var writes = 0;
    bool paused = false;
    final done =
        SegmentedTransfer(
          partBytes: 4,
          downloadPart:
              (_, dest, start, end, total, token, wifi, progress) async {
                await dest.writeAsBytes(
                  List.generate(end - start + 1, (i) => start + i),
                );
              },
          writeChunk: (out, chunk) async {
            await out.writeFrom(chunk);
            if (++writes == 1) paused = true;
          },
        ).transfer(
          destination: file,
          total: 8,
          mediaSourceId: 'source',
          freshAddress: () async => address,
          cancelToken: CancelToken(),
          wifiOnly: false,
          onProgress: (_, _, {bytesPerSecond}) {},
          waitUntilResumed: () async {
            if (paused) {
              if (!waiting.isCompleted) waiting.complete();
              await gate.future;
            }
          },
        );
    await waiting.future.timeout(const Duration(seconds: 3));
    expect(writes, 1);
    expect(await file.exists(), false);
    paused = false;
    gate.complete();
    await done;
    expect(writes, 2);
    expect(await file.length(), 8);
  });
}
