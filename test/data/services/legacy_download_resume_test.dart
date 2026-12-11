import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/legacy_download_engine.dart';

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
}
