import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/embyview/downloads/verified_publication.dart';
import 'package:moonfin/data/services/legacy_download_engine.dart';

class _Draft extends Mock implements File {}

void main() {
  for (final cause in [
    'offline',
    'Wi-Fi policy',
    'error before network event',
    'late native success',
  ]) {
    test('phone fallback retains buffered bytes and resumes after $cause', () async {
      final root = await Directory.current.createTemp('.legacy-phone-resume-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final file = File('${root.path}/video');
      final bytes = List.generate(8192, (i) => i % 251);
      final ranges = <String?>[], validators = <String?>[];
      final events = StreamController<void>.broadcast(sync: true);
      final waiting = Completer<void>(),
          resume = Completer<void>(),
          finishFirst = Completer<void>();
      var blocked = false, didPause = false;
      addTearDown(() async {
        if (!finishFirst.isCompleted) finishFirst.complete();
        await events.close();
        await server.close(force: true);
        await root.delete(recursive: true);
      });
      server.listen((request) async {
        final range = request.headers.value('range');
        ranges.add(range);
        validators.add(request.headers.value('if-range'));
        final start = range == null
            ? 0
            : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        if (ranges.length == 1 && cause == 'error before network event') {
          final socket = await request.response.detachSocket(
            writeHeaders: false,
          );
          socket.add(
            utf8.encode(
              'HTTP/1.1 200 OK\r\nContent-Length: ${bytes.length}\r\nETag: "fixture-v1"\r\nConnection: close\r\n\r\n',
            ),
          );
          socket.add(bytes.sublist(0, 2048));
          await socket.flush();
          await socket.close();
          return;
        }
        request.response.headers.set('etag', '"fixture-v1"');
        request.response.headers.set('accept-ranges', 'bytes');
        request.response.contentLength = bytes.length - start;
        request.response.bufferOutput = false;
        request.response.headers.contentType = ContentType.binary;
        if (start > 0) {
          request.response.statusCode = 206;
          request.response.headers.set(
            'content-range',
            'bytes $start-${bytes.length - 1}/${bytes.length}',
          );
        }
        try {
          if (ranges.length == 1) {
            request.response.add(bytes.sublist(0, 2048));
            await request.response.flush();
            await finishFirst.future;
          } else {
            request.response.add(bytes.sublist(start));
          }
          await request.response.close();
        } catch (_) {}
      });
      final done = LegacyDownloadEngine().downloadResumable(
        'http://127.0.0.1:${server.port}/video',
        file.path,
        options: Options(),
        cancelToken: CancelToken(),
        pauseEvents: events.stream,
        isPaused: () => blocked,
        waitUntilResumed: () async {
          if (!blocked) return;
          if (!waiting.isCompleted) waiting.complete();
          await resume.future;
        },
        refreshNetworkPolicy: () async {
          if (cause == 'error before network event') blocked = true;
        },
        onReceiveProgress: (received, total) {
          if (received == 2048 &&
              cause != 'error before network event' &&
              !didPause) {
            didPause = true;
            blocked = true;
            events.add(null);
          }
        },
      );
      await waiting.future.timeout(const Duration(seconds: 5));
      expect(
        await File('${file.path}.partial').readAsBytes(),
        bytes.sublist(0, 2048),
      );
      expect(await file.exists(), false);
      expect(ranges.length, 1);
      if (cause == 'late native success') {
        final native = File('${file.path}.native');
        await native.writeAsBytes(bytes);
        native.renameSync(file.path);
        await done.timeout(const Duration(seconds: 5));
        expect(ranges.length, 1);
        expect(await file.readAsBytes(), bytes);
        expect(await File('${file.path}.partial').exists(), false);
        return;
      }
      blocked = false;
      resume.complete();
      await done.timeout(const Duration(seconds: 5));
      expect(ranges, [null, 'bytes=2048-']);
      expect(validators.last, '"fixture-v1"');
      expect(await file.readAsBytes(), bytes);
      expect(await File('${file.path}.partial.resume.json').exists(), false);
    });
  }

  for (final range in [
    'bytes 2048-4095/8192',
    'bytes 2047-8191/8192',
    'bytes 2048-8190/8192',
    'bytes 2048-12287/12288',
    'bytes 2048-8191/8192', // correct range, wrong version
  ]) {
    test(
      'resumed download rejects inconsistent response $range without publishing',
      () async {
        final root = await Directory.current.createTemp('.legacy-range-');
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() async {
          await server.close(force: true);
          await root.delete(recursive: true);
        });
        final file = File('${root.path}/video');
        final draft = File('${file.path}.partial');
        await draft.writeAsBytes(List.filled(2048, 7));
        await File('${draft.path}.resume.json')
            .writeAsString(jsonEncode({'validator': '"v1"', 'total': 8192}));
        final changed = range == 'bytes 2048-8191/8192';
        server.listen((request) async {
          expect(request.headers.value('if-range'), '"v1"');
          if (changed) request.response.headers.set('etag', '"v2"');
          request.response.statusCode = 206;
          request.response.headers.set('content-range', range);
          request.response.contentLength = 6144;
          request.response.add(List.filled(6144, 9));
          try {
            await request.response.close();
          } catch (_) {}
        });
        await expectLater(
          LegacyDownloadEngine().downloadResumable(
            'http://127.0.0.1:${server.port}/video',
            file.path,
            options: Options(),
            cancelToken: CancelToken(),
            pauseEvents: const Stream.empty(),
            isPaused: () => false,
            waitUntilResumed: () async {},
            onReceiveProgress: (_, _) {},
          ),
          throwsA(
            isA<DioException>().having(
              (e) => e.message,
              'range failure',
              contains(changed ? 'Resume validator mismatch' : 'Invalid resume byte range'),
            ),
          ),
        );
        expect(await file.exists(), false);
        expect(await draft.length(), 2048);
      },
    );
  }

  test('HTTP failure remains a failure when policy changes offline at the response', () async {
    final root = await Directory.current.createTemp('.legacy-http-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    var blocked = false;
    var refreshed = 0;
    server.listen((request) async {
      blocked = true;
      request.response.statusCode = 404;
      await request.response.close();
    });
    await expectLater(
      LegacyDownloadEngine().downloadResumable(
        'http://127.0.0.1:${server.port}/video',
        '${root.path}/video',
        options: Options(),
        cancelToken: CancelToken(),
        pauseEvents: const Stream.empty(),
        isPaused: () => blocked,
        waitUntilResumed: () async {},
        refreshNetworkPolicy: () async {
          refreshed++;
        },
        onReceiveProgress: (_, _) {},
      ),
      throwsA(
        isA<DioException>().having((e) => e.response?.statusCode, 'HTTP', 404),
      ),
    );
    expect(refreshed, 0);
  });

  test('verified publication does not overwrite a native file appearing after draft validation', () async {
    final root = await Directory.current.createTemp('.legacy-publish-');
    addTearDown(() => root.delete(recursive: true));
    final draft = File('${root.path}/video.partial');
    final target = File('${root.path}/video');
    await draft.writeAsBytes([1, 2, 3, 4]);
    final racingDraft = _Draft();
    when(() => racingDraft.path).thenReturn(draft.path);
    when(() => racingDraft.lengthSync()).thenAnswer((_) {
      // Exactly the former exists()/rename() race window: a native move wins
      // after the complete draft was checked, before fallback publication.
      final native = File('${target.path}.native')
        ..writeAsBytesSync([9, 8, 7, 6]);
      native.renameSync(target.path);
      return 4;
    });
    expect(publishVerifiedDownload(racingDraft, target, 4), false);
    expect(await target.readAsBytes(), [9, 8, 7, 6]);
    expect(await draft.readAsBytes(), [1, 2, 3, 4]);
  });

  test(
    'publication rejects truncated drafts and mismatching preexisting targets',
    () async {
      final root = await Directory.current.createTemp('.legacy-publish-size-');
      addTearDown(() => root.delete(recursive: true));
      final draft = File('${root.path}/video.partial')
        ..writeAsBytesSync([1, 2]);
      final target = File('${root.path}/video');
      expect(
        () => publishVerifiedDownload(draft, target, 4),
        throwsA(isA<HttpException>()),
      );
      expect(target.existsSync(), false);
      draft.writeAsBytesSync([1, 2, 3, 4]);
      target.writeAsBytesSync([9]);
      expect(
        () => publishVerifiedDownload(draft, target, 4),
        throwsA(isA<HttpException>()),
      );
      expect(target.readAsBytesSync(), [9]);
      expect(draft.readAsBytesSync(), [1, 2, 3, 4]);
    },
  );

  test('local write failure is preserved when the response coincides with offline policy', () async {
    final root = await Directory.current.createTemp('.legacy-disk-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });
    final file = File('${root.path}/video');
    await Directory('${file.path}.partial')
        .create(); // A real local open failure.
    var blocked = false;
    server.listen((request) async {
      blocked = true;
      request.response.contentLength = 4;
      request.response.add([1, 2, 3, 4]);
      await request.response.close();
    });
    await expectLater(
      LegacyDownloadEngine().downloadResumable(
        'http://127.0.0.1:${server.port}/video',
        file.path,
        options: Options(),
        cancelToken: CancelToken(),
        pauseEvents: const Stream.empty(),
        isPaused: () => blocked,
        waitUntilResumed: () async {},
        onReceiveProgress: (_, _) {},
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.error,
          'disk failure',
          isA<FileSystemException>(),
        ),
      ),
    );
    expect(file.existsSync(), false);
  });

  for (final truncated in [false, true]) {
    test(
      'shared desktop and TV legacy path validates actual body length truncated=$truncated',
      () async {
        final root = await Directory.current.createTemp('.legacy-shared-');
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() async {
          await server.close(force: true);
          await root.delete(recursive: true);
        });
        server.listen((request) async {
          final socket = await request.response.detachSocket(
            writeHeaders: false,
          );
          socket.add(
            utf8.encode(
              'HTTP/1.1 200 OK\r\nContent-Length: 4096\r\nConnection: close\r\n\r\n',
            ),
          );
          socket.add(List.filled(truncated ? 2048 : 4096, 7));
          await socket.flush();
          await socket.close();
        });
        final file = File('${root.path}/video');
        final run = LegacyDownloadEngine().downloadWithHangGuard(
          'http://127.0.0.1:${server.port}/video',
          file.path,
          options: Options(),
          cancelToken: CancelToken(),
          estimatedSize: 4096,
          onReceiveProgress: (_, _) {},
        );
        if (truncated) {
          await expectLater(run, throwsA(isA<DioException>()));
        } else {
          expect((await run).statusCode, 200);
          expect(file.lengthSync(), 4096);
        }
      },
    );
  }
}
