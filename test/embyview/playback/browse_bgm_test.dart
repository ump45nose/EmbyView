import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/internal/authorized_resources.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/playback/browse_bgm.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ev_browse_bgm_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  EvBrowseBgmStore createStore({
    Map<String, List<int>>? assets,
    String? pickedPath,
  }) {
    final map = assets ??
        {
          'assets/audio/ev_bgm_cinema_night.m4a': [1, 2, 3, 4],
          'assets/audio/ev_bgm_warm_paper.m4a': [5, 6, 7, 8, 9],
        };
    return EvBrowseBgmStore(
      supportDirectory: () async => tempDir,
      loadAsset: (key) async {
        final bytes = map[key];
        if (bytes == null) throw StateError('Missing asset $key');
        return ByteData.sublistView(Uint8List.fromList(bytes));
      },
      pickAudioPath: () async => pickedPath,
    );
  }

  test('resolves built-in presets into Application Support and reuses cached files', () async {
    var loadCount = 0;
    final store = EvBrowseBgmStore(
      supportDirectory: () async => tempDir,
      loadAsset: (key) async {
        loadCount++;
        return ByteData.sublistView(Uint8List.fromList([10, 20, 30]));
      },
    );

    final cinema = await store.resolvePreset(
      const LocalPreferences(browseBgmPreset: BrowseBgmPreset.cinemaNight),
    );
    expect(cinema, isA<AuthorizedPreviewRef>());
    expect(cinema!.id, 'bgm:preset:cinemaNight');
    expect(cinema.name, '夜幕影院');
    final cinemaFile = File.fromUri((cinema as AuthorizedPreviewRef).uri);
    expect(await cinemaFile.exists(), isTrue);
    expect(await cinemaFile.readAsBytes(), [10, 20, 30]);
    expect(loadCount, 1);

    // Second call uses cache without re-reading asset bundle.
    final cinemaAgain = await store.resolvePreset(
      const LocalPreferences(browseBgmPreset: BrowseBgmPreset.cinemaNight),
    );
    expect(cinemaAgain!.id, cinema.id);
    expect(loadCount, 1);

    final warm = await store.resolvePreset(
      const LocalPreferences(browseBgmPreset: BrowseBgmPreset.warmPaper),
    );
    expect(warm!.id, 'bgm:preset:warmPaper');
    expect(warm.name, '午后暖光');
    expect(loadCount, 2);
  });

  test('resolves custom audio file and falls back to cinemaNight if missing', () async {
    final customFile = File(p.join(tempDir.path, 'rain.mp3'));
    await customFile.writeAsBytes([7, 7, 7]);
    final store = createStore();

    final custom = await store.resolvePreset(
      LocalPreferences(
        browseBgmPreset: BrowseBgmPreset.custom,
        browseBgmCustomPath: customFile.path,
        browseBgmCustomName: '雨夜白噪',
      ),
    );
    expect(custom, isA<AuthorizedPreviewRef>());
    expect(custom!.name, '雨夜白噪');
    expect((custom as AuthorizedPreviewRef).uri, Uri.file(customFile.path));

    // Delete file -> automatic fallback to cinemaNight.
    await customFile.delete();
    final fallback = await store.resolvePreset(
      LocalPreferences(
        browseBgmPreset: BrowseBgmPreset.custom,
        browseBgmCustomPath: customFile.path,
        browseBgmCustomName: '雨夜白噪',
      ),
    );
    expect(fallback!.id, 'bgm:preset:cinemaNight');
    expect(fallback.name, '夜幕影院');
  });

  test('importLocalAudio copies audio, rejects unsupported extension, and clearCustomAudio cleans up', () async {
    // Cancelled picker returns null.
    expect(await createStore(pickedPath: null).importLocalAudio(), isNull);

    // Unsupported extension throws EmbyViewFailure.
    final badFile = File(p.join(tempDir.path, 'notes.txt'));
    await badFile.writeAsString('hello');
    await expectLater(
      createStore(pickedPath: badFile.path).importLocalAudio(),
      throwsA(isA<EmbyViewFailure>()),
    );

    // Valid audio is copied into embyview_bgm/ and older custom files are removed.
    final source1 = File(p.join(tempDir.path, 'Cafe Jazz.mp3'));
    await source1.writeAsBytes([1, 2, 3]);
    final imported1 = await createStore(pickedPath: source1.path).importLocalAudio();
    expect(imported1, isNotNull);
    expect(imported1!.name, 'Cafe Jazz');
    expect(await File(imported1.path).exists(), isTrue);

    final source2 = File(p.join(tempDir.path, 'LoFi Night.m4a'));
    await source2.writeAsBytes([4, 5, 6, 7]);
    final store2 = createStore(pickedPath: source2.path);
    final imported2 = await store2.importLocalAudio();
    expect(imported2, isNotNull);
    expect(imported2!.name, 'LoFi Night');
    expect(await File(imported2.path).exists(), isTrue);
    expect(await File(imported1.path).exists(), isFalse);

    await store2.clearCustomAudio(currentPath: imported2.path);
    expect(await File(imported2.path).exists(), isFalse);
  });
}
