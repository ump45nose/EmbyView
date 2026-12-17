import 'dart:io';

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
      ..writeAsStringSync('{"total":8,"validator":"v1"}');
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
      expect(request.headers.value('if-range'), 'v1');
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
}
