import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/legacy_download_engine.dart';
import 'package:moonfin/embyview/downloads/emby_file_version.dart';
import 'package:moonfin/embyview/downloads/segmented_transfer.dart';
import 'package:playback_core/playback_core.dart';

void main() {
  const date = '2026-12-12T14:23:00Z';
  late Directory root;
  setUp(() async => root = await Directory.current.createTemp('.ev-version-'));
  tearDown(() => root.delete(recursive: true));

  const strm = EmbyFileVersion(
    'mediasource_70119',
    '2026-11-11T08:29:18.0000000Z',
    0,
  );

  test(
    'version outage backs off then releases the transfer with draft intact',
    () async {
      final target = '${root.path}/70119';
      final draft = File('$target.partial')..writeAsBytesSync([1]);
      File('${draft.path}.resume.json').writeAsStringSync(
        jsonEncode({'total': 156022049, 'emby': strm.checkpoint(156022049)}),
      );
      final calls = <int>[], clock = Stopwatch()..start();
      await expectLater(
        LegacyDownloadEngine().downloadResumable(
          'http://127.0.0.1:1/70119',
          target,
          options: Options(),
          cancelToken: CancelToken(),
          onReceiveProgress: (_, _) => fail('no transfer'),
          pauseEvents: const Stream.empty(),
          isPaused: () => false,
          waitUntilResumed: () async {},
          readVersion: () async {
            calls.add(clock.elapsedMilliseconds);
            throw const SocketException('offline');
          },
        ),
        throwsA(isA<DownloadVersionUnavailable>()),
      );
      expect(calls, hasLength(3));
      expect(calls[1] - calls[0], greaterThanOrEqualTo(950));
      expect(calls[2] - calls[1], greaterThanOrEqualTo(1950));
      expect(draft.readAsBytesSync(), [1]);
    },
  );

  for (final scenario in ['date', 'etag', 'same', 'missing']) {
    test(
      'assembled 115 file requires a matching manifest: $scenario',
      () async {
        final old = '${root.path}/old', next = '${root.path}/next';
        File(old).writeAsBytesSync([1, 2, 3]);
        final parts = await SegmentedTransfer.partsFor(old).create();
        if (scenario != 'missing') {
          File('${parts.path}/manifest.json').writeAsStringSync(
            jsonEncode({
              'source': strm.source,
              'size': 3,
              'partBytes': 3,
              ...SegmentProof(
                3,
                scenario == 'etag' ? '"old"' : null,
                strm,
              ).fields,
            }),
          );
        }
        final current = scenario == 'date'
            ? EmbyFileVersion(strm.source, date, 0)
            : strm;
        final proof = SegmentProof(
          3,
          scenario == 'etag' ? '"new"' : null,
          current,
        );
        await SegmentedTransfer.adoptCommitted(
          old,
          next,
          total: 3,
          mediaSourceId: strm.source,
          partBytes: 3,
          validated: true,
          proof: proof,
        );
        expect(File(next).existsSync(), scenario == 'same');
        if (scenario == 'same') {
          expect(
            SegmentedTransfer.compatible(next, proof, strm.source, 3),
            isTrue,
          );
        }
      },
    );
  }

  for (final scenario in [
    'same',
    'empty',
    'zero',
    'pointer',
    'size',
    'date',
    'source',
    'missing',
    'wrong total',
    'full response',
    '416',
  ]) {
    test('ordinary draft after restart: $scenario', () async {
      final previous = EmbyFileVersion('source', date, switch (scenario) {
        'empty' => null,
        'zero' => 0,
        'pointer' => 2,
        _ => 6,
      });
      final current = switch (scenario) {
        'size' => const EmbyFileVersion('source', date, 9),
        'date' => const EmbyFileVersion('source', '2026-12-12T14:23:01Z', 6),
        'source' => const EmbyFileVersion('other', date, 6),
        'missing' => null,
        _ => previous,
      };
      final target = File('${root.path}/film');
      final draft = File('${target.path}.partial')..writeAsBytesSync([1, 2, 3]);
      File('${draft.path}.resume.json').writeAsStringSync(
        jsonEncode({'total': 6, 'emby': previous.checkpoint(6)}),
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final ranges = <String?>[];
      final replacement = [
        9,
        8,
        7,
        6,
        5,
        4,
        if (scenario == 'size') ...[3, 2, 1],
      ];
      server.listen((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        expect(request.headers.value('if-range'), isNull);
        final response = request.response;
        if (range != null && scenario == '416') {
          response.statusCode = 416;
        } else if (range != null && scenario != 'full response') {
          response.statusCode = 206;
          response.headers.set(
            'content-range',
            scenario == 'wrong total' ? 'bytes 3-5/9' : 'bytes 3-5/6',
          );
          response.contentLength = 3;
          response.add([4, 5, 6]);
        } else {
          response.contentLength = replacement.length;
          response.add(replacement);
        }
        await response.close();
      });
      await LegacyDownloadEngine().downloadResumable(
        'http://127.0.0.1:${server.port}/file',
        target.path,
        options: Options(),
        cancelToken: CancelToken(),
        onReceiveProgress: (_, _) {},
        pauseEvents: const Stream.empty(),
        isPaused: () => false,
        waitUntilResumed: () async {},
        readVersion: () async => current,
        expectedBytes: 6,
      );
      final match = ['same', 'empty', 'zero', 'pointer'].contains(scenario);
      expect(ranges, switch (scenario) {
        'wrong total' || '416' => ['bytes=3-', null],
        'full response' => ['bytes=3-'],
        _ => [match ? 'bytes=3-' : null],
      });
      expect(
        target.readAsBytesSync(),
        match ? [1, 2, 3, 4, 5, 6] : replacement,
      );
      expect(draft.existsSync(), false);
    });
  }

  for (final scenario in [
    'same',
    'zero',
    'pointer',
    'date',
    'size',
    'total',
    '200',
    'etag',
  ]) {
    test('115 part adoption through a fresh HTTP probe: $scenario', () async {
      final old = '${root.path}/old', next = '${root.path}/next';
      final parts = await SegmentedTransfer.partsFor(old).create();
      final first = EmbyFileVersion(
        'source',
        date,
        scenario == 'zero'
            ? 0
            : scenario == 'pointer'
            ? 1
            : 6,
      );
      final current = switch (scenario) {
        'date' => const EmbyFileVersion('source', '2026-12-13T14:23:00Z', 6),
        'size' => const EmbyFileVersion('source', date, 8),
        _ => first,
      };
      File('${parts.path}/manifest.json').writeAsStringSync(
        jsonEncode({
          'size': 6,
          'partBytes': 3,
          'source': 'source',
          ...SegmentProof(6, scenario == 'etag' ? '"old"' : null, first).fields,
        }),
      );
      File('${parts.path}/0.part').writeAsBytesSync([1, 2, 3]);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        expect(r.headers.value('range'), 'bytes=0-0');
        if (scenario == '200') {
          r.response.contentLength = 6;
          r.response.add([6, 5, 4, 3, 2, 1]);
        } else {
          r.response.statusCode = 206;
          r.response.headers.set(
            'content-range',
            'bytes 0-0/${scenario == 'total' ? 7 : 6}',
          );
          if (scenario == 'etag') r.response.headers.set('etag', '"new"');
          r.response.add([1]);
        }
        await r.response.close();
      });
      final proof = await SegmentedTransfer.probe(
        StreamResolutionResult(
          streamUrl: 'http://127.0.0.1:${server.port}/movie',
          mediaSourceId: 'source',
          playMethod: StreamPlayMethod.directPlay,
        ),
        current,
      );
      await SegmentedTransfer.adoptCommitted(
        old,
        next,
        total: proof.total,
        mediaSourceId: 'source',
        partBytes: 3,
        validated: false,
        proof: proof,
      );
      expect(
        await SegmentedTransfer.committedBytes(next),
        ['same', 'zero', 'pointer'].contains(scenario) ? 3 : 0,
      );
      if (scenario == '200') expect(proof.ranges, false);
    });
  }
}
