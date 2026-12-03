import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/internal/media_directory.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/playback/playback_subtitle_input.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/subtitles/emby_subtitle_library.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_document.dart';
import 'package:moonfin/embyview/subtitles/store/local_media_directory.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_media.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_store.dart';
import 'package:moonfin/embyview/subtitles/subtitle_service.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';

void main() {
  late Directory work;
  late LocalMediaDirectory root;
  const dir = '中文 空格';
  const movie = '$dir/第一集.strm';
  setUp(() async {
    work = await Directory.current.createTemp('.media-directory-');
    await Directory('${work.path}/root/$dir').create(recursive: true);
    await File('${work.path}/root/$movie').writeAsString('fixture-media');
    root = await LocalMediaDirectory.open(
      MediaFolderStatus(
        state: MediaFolderState.authorized,
        localRoot: '${work.path}/root',
        embyRoot: '/media',
        writable: true,
      ),
    );
  });
  tearDown(() async {
    await root.close();
    await work.delete(recursive: true);
  });
  test(
    'P6: unicode mapping, bounded read, atomic replacement and deletion',
    () async {
      final mapped = await mapMedia(
        const SubtitleMedia(
          itemId: 'i',
          mediaSourceId: 's',
          itemFilePath: '/media/$movie',
          mediaSourceFilePath: 'https://example.invalid/stream',
        ),
        root,
      );
      expect(mapped.mediaPath, movie);
      expect(mapped.directory, dir);
      expect(utf8.decode(await root.read(movie, maxBytes: 7)), 'fixture');
      final original = '$dir/第一集.en.srt';
      final replacement = '$dir/replace.srt';
      await root.writeAtomic(original, Uint8List.fromList([1]));
      await root.writeAtomic(replacement, Uint8List.fromList([2]));
      await root.rename(replacement, original, replace: true);
      expect(await root.read(original), [2]);
      expect(
        (await root.list(dir)).map((e) => e.name),
        unorderedEquals(['第一集.strm', '第一集.en.srt']),
      );
      await root.delete(original);
      expect(await root.type(original), MediaEntryKind.missing);
    },
  );
  test('C1.15 verification keeps mapped directory and read result on write failure', () async {
    const media = SubtitleMedia(
      itemId: 'i',
      mediaSourceId: 's',
      itemFilePath: '/media/$movie',
    );
    final good = await verifyMappedMediaDirectory(media, root);
    expect((good.readable, good.writable, good.failure), (true, true, null));
    final readOnly = await LocalMediaDirectory.open(
      MediaFolderStatus(
        state: MediaFolderState.authorized,
        localRoot: '${work.path}/root',
        embyRoot: '/media',
        writable: false,
      ),
    );
    final denied = await verifyMappedMediaDirectory(media, readOnly);
    expect(
      (denied.readable, denied.writable, denied.mappedDirectory),
      (true, false, good.mappedDirectory),
    );
    expect(denied.failure?.code, 'subtitle_folder_read_only');
    final missing = await verifyMappedMediaDirectory(
      const SubtitleMedia(
        itemId: 'i',
        mediaSourceId: 's',
        itemFilePath: '/media/$dir/not-present.strm',
      ),
      root,
    );
    expect(
      (missing.readable, missing.writable, missing.mappedDirectory),
      (false, false, good.mappedDirectory),
    );
    expect(missing.failure?.code, 'subtitle_path_outside_root');
    expect((await root.list(dir)).map((e) => e.name), ['第一集.strm']);
  });
  test(
    'public verification forwards the requested version and TV has no ASR jobs',
    () async {
      final runtime = _Runtime(() async => root);
      final library = _Library('/media/$movie');
      final EmbyViewSubtitles service = AccountSubtitles(
        runtime,
        'fixture/user',
        _Data(),
        library,
      );
      final report = await service.verifyMediaDirectory(
        'episode',
        mediaSourceId: 'edition',
      );
      expect(library.request, ('episode', 'edition'));
      expect((report.readable, report.writable), (true, true));
      expect(service.supportsLocalAsr, false);
      expect(await service.jobs.first, isEmpty);
      await expectLater(
        service.quoteSeason('series', 'season'),
        throwsA(
          isA<EmbyViewFailure>().having(
            (e) => e.code,
            'code',
            'subtitle_asr_unavailable',
          ),
        ),
      );
    },
  );
  test(
    'retained subtitle tracks are isolated by server and user, including during offline playback',
    () async {
      final runtime = _CacheRuntime(
        work,
        () async => throw StateError('offline'),
      );
      final client = EmbyMediaServerClient(
        baseUrl: 'https://fixture.invalid',
        deviceInfo: runtime.device,
      )
        ..userId = 'user'
        ..accessToken = 'fixture-token';
      final one = runtime.bind('server-one/user', _Data(), client);
      final two = runtime.bind('server-two/user', _Data(), client);
      final otherUser = runtime.bind('server-one/other', _Data(), client);
      final reopened = runtime.bind('server-one/user', _Data(), client);
      addTearDown(() async {
        for (final service in [one, two, otherUser, reopened]) {
          await service.close();
        }
        client.dispose();
        await runtime.close();
      });
      const media = SubtitleMedia(
        itemId: 'shared-id',
        mediaSourceId: 'shared-source',
        itemFilePath: '/media/$movie',
      );
      SubtitleDocument document(String text) => SubtitleDocument.srt([
        SubtitleCue(
          id: 'line',
          start: Duration.zero,
          end: const Duration(seconds: 1),
          text: text,
        ),
      ]);
      // Seed the previous app-wide cache; it has no reliable account identity.
      final legacy = SubtitleStore(
        mediaDirectory: runtime.mediaDirectory,
        localDirectory: () async => Directory('${work.path}/tracks'),
      );
      final oldTrack = await legacy.retain(
        media, document('legacy'), language: 'en', origin: SubtitleOrigin.online,
      );
      expect(await one.store.scanLocal(media), isEmpty);
      expect(await two.store.scanLocal(media), isEmpty);
      final trackOne = await one.store.retain(
        media, document('first server'), language: 'en', origin: SubtitleOrigin.ai,
      );
      expect(await two.store.scanLocal(media), isEmpty);
      expect(await otherUser.store.scanLocal(media), isEmpty);
      final trackTwo = await two.store.retain(
        media, document('second server'), language: 'en', origin: SubtitleOrigin.online,
      );
      expect(
        (await reopened.store.scanLocal(media)).single.contentId,
        trackOne.contentId,
      );
      expect(
        (await two.store.scanLocal(media)).single.contentId,
        trackTwo.contentId,
      );
      expect(
        trackOne.localFile!.parent.parent.path,
        isNot(trackTwo.localFile!.parent.parent.path),
      );
      expect(await oldTrack.localFile!.exists(), true);
      expect((await legacy.scanLocal(media)).single.contentId, oldTrack.contentId);
    },
  );
  test(
    'C1.15/18: reject escapes, cross-directory rename and stale authorization',
    () async {
      await Link('${work.path}/root/link').create(work.path);
      await File('${work.path}/outside').writeAsString('not media');
      for (final path in [
        '../outside',
        '/outside',
        'link/outside',
        'x\\outside',
      ]) {
        await expectLater(root.read(path), throwsA(isA<EmbyViewFailure>()));
      }
      await root.writeAtomic('$dir/temp', Uint8List(1));
      await expectLater(
        root.rename('$dir/temp', 'outside'),
        throwsA(isA<EmbyViewFailure>()),
      );
      await root.close();
      await expectLater(root.read(movie), throwsA(isA<EmbyViewFailure>()));
    },
  );
}

class _CacheRuntime extends SubtitleRuntime {
  _CacheRuntime(Directory root, MediaDirectoryProvider provider)
    : local = Future.value(root),
      super(
        _RuntimePreferences(),
        AuthenticationStore(),
        _RuntimeServers(),
        const DeviceInfo(
          id: 'device', name: 'test', appName: 'test', appVersion: '1',
        ),
        _RuntimePlayback(),
        mediaDirectory: provider,
        supportsLocalAsr: false,
      );

  @override
  final Future<Directory> local;
}

class _RuntimePreferences extends Fake implements MachinePreferences {
  @override
  Future<void> invalidateMediaDirectory() async {}
}

class _RuntimeServers extends Fake implements ServerRepository {}

class _RuntimePlayback extends Fake implements PlaybackManager {}

class _Runtime implements SubtitleRuntime {
  _Runtime(this.mediaDirectory);
  @override
  final MediaDirectoryProvider mediaDirectory;
  @override
  bool get supportsLocalAsr => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Data implements EmbyViewData {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Library implements EmbySubtitleLibrary {
  _Library(this.path);
  final String path;
  (String, String?)? request;
  @override
  Future<SubtitleItem> item(String id, [String? sourceId]) async {
    request = (id, sourceId);
    return (
      item: <String, dynamic>{},
      source: PlaybackSubtitleSource(
        generation: 0,
        target: PlayTarget(itemId: id),
        mediaSourceId: sourceId!,
        address: Uri.parse('https://fixture.invalid'),
        headers: {},
        userAgent: 'test',
        itemFilePath: path,
      ),
      streams: <Map<String, dynamic>>[],
      duration: null,
      audioIndex: null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
