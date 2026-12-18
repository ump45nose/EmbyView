import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/database/offline_database.dart';
import 'package:moonfin/data/services/legacy_download_engine.dart';
import 'package:moonfin/embyview/downloads/phone_foreground.dart';
import 'package:moonfin/embyview/downloads/phone_recovery.dart';
import 'package:moonfin/embyview/downloads/scoped_offline_repository.dart';
import 'package:moonfin/embyview/logic/downloads/retained_download_bytes.dart';

void main() {
  test('failed notification cannot strand foreground ownership', () async {
    final events = <int?>[];
    final foreground = PhoneForeground((percent) async {
      events.add(percent);
      if (percent == 20) throw StateError('notification unavailable');
    });
    final owner = Object();
    await foreground.begin(owner, 'a');
    await foreground.progress(owner, .20);
    await foreground.finish(owner);
    expect(events, [-1, 20, null]);
  });

  test(
    'one foreground owner across queue handover; idle and pause release it',
    () async {
      final events = <int?>[];
      final foreground = PhoneForeground(
        (percent) async => events.add(percent),
      );
      final first = Object(), second = Object();
      await foreground.finish(first);
      expect(events, isEmpty);
      await foreground.begin(first, 'a');
      await foreground.progress(first, .34);
      await foreground.progress(first, .341);
      await foreground.pause('a', true);
      await foreground.pause('a', false);
      await foreground.begin(second, 'b');
      await foreground.finish(first);
      await foreground.progress(first, .8);
      await foreground.finish(second);
      expect(events, [-1, 34, null, 34, -1, null]);
    },
  );

  test('new job inherits only a matching, complete resume record', () async {
    final dir = await Directory.current.createTemp('.resume-');
    addTearDown(() => dir.delete(recursive: true));
    final old = '${dir.path}/old', next = '${dir.path}/next';
    final draft = File('$old.partial')..writeAsBytesSync([1, 2, 3]);
    final state = File('${draft.path}.resume.json')
      ..writeAsStringSync(jsonEncode({'total': 8, 'validator': '"v1"'}));
    adoptPhonePartial(old, next, expectedSize: 9);
    expect(draft.existsSync(), isTrue);
    adoptPhonePartial(old, next, expectedSize: 8);
    expect(File('$next.partial').readAsBytesSync(), [1, 2, 3]);
    expect(
      File('$next.partial.resume.json').readAsStringSync(),
      contains('v1'),
    );
    expect(state.existsSync(), isFalse);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.headers.value('range'), 'bytes=3-');
      expect(request.headers.value('if-range'), '"v1"');
      request.response
        ..statusCode = 206
        ..headers.set('Content-Range', 'bytes 3-7/8')
        ..contentLength = 5
        ..add([4, 5, 6, 7, 8]);
      await request.response.close();
    });
    await LegacyDownloadEngine().downloadResumable(
      'http://127.0.0.1:${server.port}/movie',
      next,
      options: Options(),
      cancelToken: CancelToken(),
      expectedBytes: 8,
      onReceiveProgress: (_, _) {},
      pauseEvents: const Stream.empty(),
      isPaused: () => false,
      waitUntilResumed: () async {},
    );
    expect(File(next).readAsBytesSync(), [1, 2, 3, 4, 5, 6, 7, 8]);
  });

  test(
    'pause survives reopening the queue and retains partial file bytes',
    () async {
      final db = OfflineDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = PhoneOfflineRepository(db, 'server', userId: 'user');
      final dir = await Directory.current.createTemp('.pause-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/video';
      File('$path.partial').writeAsBytesSync([1, 2, 3]);
      await repo.upsertItem(
        DownloadedItemsCompanion(
          serverId: const Value('server'),
          itemId: const Value('id'),
          name: const Value('movie'),
          type: const Value('Movie'),
          metadataJson: const Value('{}'),
          localFilePath: Value(path),
          downloadStatus: const Value(1),
        ),
      );
      const key = 'EmbyViewDownloadPaused';
      await repo.patchQueue('id', (raw) => raw[key] = true);
      final reopened = PhoneOfflineRepository(db, 'server', userId: 'user');
      final row = (await reopened.getItem('id'))!;
      expect(row.parsedMetadata[key], true);
      expect(row.downloadStatus, 1);
      expect((await retainedDownloadBytes(row)).mediaBytes, 3);
      await reopened.patchQueue('id', (raw) => raw.remove(key));
      expect((await repo.getItem('id'))!.parsedMetadata[key], isNull);
    },
  );
  test(
    'Wi-Fi and user suspension overlap without releasing the gate early',
    () async {
      final events = <int?>[];
      final ack = Completer<void>();
      var blocked = false;
      final host = PhoneForeground((percent) async {
        events.add(percent);
        if (events.length == 3) await ack.future;
      });
      final owner = Object();
      await host.begin(owner, 'a', gate: (v) => blocked = v);
      expect(blocked, isFalse);
      await host.networkBlocked('a', true);
      expect(blocked, isTrue);
      final resume = host.networkBlocked('a', false);
      await Future<void>.delayed(Duration.zero);
      expect(blocked, isTrue);
      ack.complete();
      await resume;
      expect(blocked, isFalse);
      await host.pause('a', true);
      await host.networkBlocked('a', true);
      await host.networkBlocked('a', false);
      expect(blocked, isTrue);
      expect(events.whereType<int>(), [-1, -1]);
      await host.finish(owner);
    },
  );

  test(
    'denied start waits for foreground; timeout pauses the current job',
    () async {
      var blocked = false, timeout = false, denied = true;
      final notices = <bool>[];
      final host = PhoneForeground((p) async {
        if (denied && p != null) throw StateError('start refused');
      }, onWaiting: (v) async => notices.add(v));
      final owner = Object();
      await host.begin(
        owner,
        'ep',
        gate: (v) => blocked = v,
        onTimeout: () async => timeout = true,
      );
      expect(blocked, isTrue);
      expect(host.waitingFor('ep'), isTrue);
      denied = false;
      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(notices, [true, false]);
      expect(blocked, isFalse);
      await host.interrupted();
      expect(timeout && blocked, isTrue);
      await host.finish(owner);
    },
  );

  test('10 GiB job with 8 GiB verified needs only 2 GiB plus margin', () async {
    final dir = await Directory.current.createTemp('.capacity-');
    addTearDown(() => dir.delete(recursive: true));
    const gb = 1024 * 1024 * 1024;
    final draft = File('${dir.path}/film.partial');
    final file = draft.openSync(mode: FileMode.write);
    file.truncateSync(8 * gb);
    file.closeSync();
    File('${draft.path}.resume.json')
        .writeAsStringSync(jsonEncode({'total': 10 * gb, 'validator': '"a"'}));
    final saved = phoneCheckpoint(draft, expectedSize: 10 * gb)!;
    expect(phoneDiskRequired(10 * gb, saved.bytes, margin: 128), 2 * gb + 128);
    expect(
      phoneDiskRequired(10 * gb, saved.bytes, margin: 128, reserved: gb),
      3 * gb + 128,
    );
    expect(phoneDiskRequired(10 * gb, 0, margin: 128), 10 * gb + 128);
    expect(phoneCheckpoint(draft, expectedSize: 11 * gb), isNull);
  });

  for (final validator in [
    null,
    'W/"a"',
    'bad',
    '"a"',
    'Wed, 21 Oct 2015 07:28:00 GMT',
  ]) {
    test(
      'changed same-size original restarts cleanly with validator $validator',
      () async {
        final dir = await Directory.current.createTemp('.validator-');
        addTearDown(() => dir.delete(recursive: true));
        final path = '${dir.path}/movie';
        final valid =
            validator == '"a"' || validator?.startsWith('Wed') == true;
        File('$path.partial').writeAsBytesSync([1, 2, 3]);
        File(
          '$path.partial.resume.json',
        ).writeAsStringSync(jsonEncode({'validator': validator, 'total': 6}));
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((r) async {
          expect(r.headers.value('range'), valid ? 'bytes=3-' : null);
          expect(r.headers.value('if-range'), valid ? validator : null);
          r.response.headers.set('ETag', '"b"');
          r.response.contentLength = 6;
          r.response.add([9, 8, 7, 6, 5, 4]);
          await r.response.close();
        });
        await LegacyDownloadEngine().downloadResumable(
          'http://127.0.0.1:${server.port}/film',
          path,
          options: Options(),
          cancelToken: CancelToken(),
          expectedBytes: 6,
          onReceiveProgress: (_, _) {},
          pauseEvents: const Stream.empty(),
          isPaused: () => false,
          waitUntilResumed: () async {},
        );
        expect(File(path).readAsBytesSync(), [9, 8, 7, 6, 5, 4]);
      },
    );
  }

  test('full draft revalidates last byte before publishing', () async {
    final dir = await Directory.current.createTemp('.full-');
    addTearDown(() => dir.delete(recursive: true));
    final old = '${dir.path}/old', next = '${dir.path}/new';
    File('$old.partial').writeAsBytesSync([1, 2, 3]);
    File('$old.partial.resume.json')
        .writeAsStringSync(jsonEncode({'total': 3, 'validator': '"v1"'}));
    adoptPhonePartial(old, next, expectedSize: 3);
    expect(File(next).existsSync(), false);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      expect(r.headers.value('range'), 'bytes=2-');
      expect(r.headers.value('if-range'), '"v1"');
      r.response
        ..statusCode = 206
        ..headers.set('Content-Range', 'bytes 2-2/3')
        ..contentLength = 1
        ..add([4]);
      await r.response.close();
    });
    await LegacyDownloadEngine().downloadResumable(
      'http://127.0.0.1:${server.port}/film',
      next,
      options: Options(),
      cancelToken: CancelToken(),
      expectedBytes: 3,
      onReceiveProgress: (_, _) {},
      pauseEvents: const Stream.empty(),
      isPaused: () => false,
      waitUntilResumed: () async {},
    );
    expect(File(next).readAsBytesSync(), [1, 2, 4]);
  });

  for (final lateReply in [false, true]) {
    testWidgets(
      'missing start closes the gate and retry ignores late reply=$lateReply',
      (tester) async {
        final pending = Completer<void>();
        final calls = <int?>[], notices = <bool>[];
        final host = PhoneForeground((percent) async {
          calls.add(percent);
          if (calls.length == 1) await pending.future;
        }, onWaiting: (value) async => notices.add(value));
        var blocked = false;
        final owner = Object();
        final start = host.begin(
          owner,
          'item',
          gate: (value) => blocked = value,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 10));
        await start;
        expect(host.waitingFor('item'), true);
        expect(calls, [-1, null]);
        expect(notices, [true]);
        expect(blocked, true);
        if (lateReply) {
          pending.complete();
          await tester.pump();
          expect(blocked, true);
        }
        host.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(blocked, false);
        expect(notices, [true, false]);
        await host.finish(owner);
        expect(calls, [-1, null, -1, null]);
      },
    );
  }

  test(
    'cold queue consumes native timeout before draining even if Flutter died',
    () async {
      final db = OfflineDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = PhoneOfflineRepository(db, 'server', userId: 'user');
      await repo.upsertItem(
        DownloadedItemsCompanion(
          serverId: const Value('server'),
          itemId: const Value('id'),
          name: const Value('movie'),
          type: const Value('Movie'),
          metadataJson: const Value('{"EmbyViewDownloadQueued":true}'),
          downloadStatus: const Value(1),
        ),
      );
      final key = PhoneForeground.key(repo, 'id');
      final markers = [key];
      final reopened = PhoneOfflineRepository(db, 'server', userId: 'user');
      await PhoneForeground.restoreTimeouts(
        reopened,
        markers: markers,
        acknowledge: (id) async {
          expect(
            (await reopened.getItem('id'))!
                .parsedMetadata['EmbyViewDownloadPaused'],
            true,
          );
          markers.remove(id);
        },
      );
      expect(markers, isEmpty);
      expect(
        PhoneForeground.key(
          PhoneOfflineRepository(db, 'server', userId: 'other'),
          'id',
        ),
        isNot(key),
      );
      expect(
        (await reopened.getItem('id'))!
            .parsedMetadata['EmbyViewDownloadPaused'],
        true,
      );
    },
  );
}
