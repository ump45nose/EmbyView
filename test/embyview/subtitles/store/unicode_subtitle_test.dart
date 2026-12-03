import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/internal/media_directory.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_document.dart';
import 'package:moonfin/embyview/subtitles/store/local_media_directory.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_store.dart';

// The same server name is shown composed by SMBJ and decomposed by the Mac
// mount. This fake view makes the difference deterministic even on APFS.
const _nfc = 'ごぼ';
const _nfd = 'こ\u3099ほ\u3099';
const _duration = Duration(seconds: 5);
const _media = SubtitleMedia(
  itemId: 'episode',
  mediaSourceId: 'source',
  itemFilePath: '/media/$_nfc.strm',
  duration: _duration,
);

class _View implements MediaDirectory {
  _View(this.root, {required this.mac, this.ambiguous = false});
  final MediaDirectory root;
  final bool mac, ambiguous;
  final writes = <String>[];
  String _disk(String path) => path.replaceAll(_nfc, _nfd);
  String _view(String name) =>
      mac ? name.replaceAll(_nfc, _nfd) : name.replaceAll(_nfd, _nfc);
  @override
  MediaFolderStatus get status => root.status;
  @override
  String get authorizationIdentity => root.authorizationIdentity;
  @override
  Future<MediaEntryKind> type(String relativePath) =>
      root.type(_disk(relativePath));
  @override
  Future<List<MediaDirectoryEntry>> list(String relativeDirectory) async {
    final entries = await root.list(_disk(relativeDirectory));
    return [
      for (final entry in entries) ...[
        MediaDirectoryEntry(name: _view(entry.name), kind: entry.kind),
        if (ambiguous && entry.name.endsWith('.zh.srt'))
          MediaDirectoryEntry(
            name: mac
                ? entry.name.replaceAll(_nfd, _nfc)
                : entry.name.replaceAll(_nfc, _nfd),
            kind: entry.kind,
          ),
      ],
    ];
  }

  @override
  Future<Uint8List> read(String path, {int? maxBytes}) =>
      root.read(_disk(path), maxBytes: maxBytes);
  @override
  Future<bool> isWritable(String path) => root.isWritable(_disk(path));
  @override
  Future<void> verifyDirectory(String path) =>
      root.verifyDirectory(_disk(path));
  @override
  Future<void> createDirectory(String path) =>
      root.createDirectory(_disk(path));
  @override
  Future<void> writeAtomic(String path, Uint8List bytes) {
    writes.add(path);
    return root.writeAtomic(_disk(path), bytes);
  }

  @override
  Future<void> rename(String from, String to, {bool replace = false}) =>
      root.rename(_disk(from), _disk(to), replace: replace);
  @override
  Future<void> delete(String path) => root.delete(_disk(path));
  @override
  Future<void> close() async {}
}

String _legacyMarker(String filename, Uint8List bytes) {
  final content = sha256.convert(bytes).toString();
  final digest = sha256.convert(
    utf8.encode(jsonEncode([filename.toLowerCase(), content])),
  );
  return '.embyview-subtitle-$digest.json';
}

void main() {
  late Directory work;
  late LocalMediaDirectory root;
  late SubtitleDocument document;
  SubtitleStore store(MediaDirectory view, String client) => SubtitleStore(
    mediaDirectory: () async => view,
    localDirectory: () async => Directory('${work.path}/$client'),
  );
  Future<StoredSubtitle> retain(SubtitleStore store) => store.retain(
    _media,
    document,
    language: 'zh',
    origin: SubtitleOrigin.ai,
    coverage: const [TimeRange(start: Duration.zero, end: _duration)],
  );
  setUp(() async {
    work = await Directory.current.createTemp('.subtitle-unicode-');
    final folder = await Directory('${work.path}/share').create();
    await File('${folder.path}/$_nfd.strm').writeAsString('fixture media');
    root = await LocalMediaDirectory.open(
      MediaFolderStatus(
        state: MediaFolderState.authorized,
        localRoot: folder.path,
        embyRoot: '/media',
        writable: true,
      ),
    );
    document = SubtitleDocument.srt(const [
      SubtitleCue(
        id: '1',
        start: Duration(seconds: 1),
        end: Duration(seconds: 2),
        text: '中文字幕',
      ),
    ]);
  });
  tearDown(() async {
    await root.close();
    await work.delete(recursive: true);
  });

  test(
    'NFC TV save and NFD Mac reopen/save share one actual subtitle and record',
    () async {
      final tv = store(_View(root, mac: false), 'tv');
      final macView = _View(root, mac: true);
      final mac = store(macView, 'mac');
      expect((await tv.save(await retain(tv))).state, SubtitleSaveState.saved);
      final before = (await root.list('')).map((e) => e.name).toList();
      final reopened = (await mac.scan(_media)).nasTracks.single;
      expect(reopened.origin, SubtitleOrigin.ai);
      expect(reopened.document.cues!.single.text, '中文字幕');
      expect(
        (await mac.save(await retain(mac))).state,
        SubtitleSaveState.saved,
      );
      expect(
        (await tv.scan(_media)).nasTracks.single.origin,
        SubtitleOrigin.ai,
      );
      final after = (await root.list('')).map((e) => e.name).toList();
      expect(after, unorderedEquals(before));
      expect(after.where((n) => n.endsWith('.zh.srt')), hasLength(1));
      expect(
        after.where((n) => n.startsWith('.embyview-subtitle-')),
        hasLength(1),
      );
    },
  );

  test('legacy NFD filename hash is recognized by NFC client and never creates a second record', () async {
    final filename = '$_nfd.zh.srt';
    await root.writeAtomic(filename, document.playbackBytes);
    final marker = _legacyMarker(filename, document.playbackBytes);
    await root.writeAtomic(
      marker,
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'source': 'source',
            'origin': 'ai',
            'coverage': [
              [0, _duration.inMicroseconds],
            ],
          }),
        ),
      ),
    );
    final tv = store(_View(root, mac: false), 'tv');
    final track = (await tv.scan(_media)).nasTracks.single;
    expect(track.origin, SubtitleOrigin.ai);
    expect(track.isComplete, true);
    expect((await tv.save(await retain(tv))).state, SubtitleSaveState.saved);
    expect(
      (await root.list(''))
          .where((e) => e.name.startsWith('.embyview-subtitle-'))
          .map((e) => e.name),
      [marker],
    );
  });

  test(
    'canonical-equivalent ambiguity refuses to overwrite the existing subtitle',
    () async {
      await root.writeAtomic('$_nfd.zh.srt', document.playbackBytes);
      final view = _View(root, mac: true, ambiguous: true);
      final client = store(view, 'mac');
      final saved = await client.save(
        await retain(client),
        replaceExisting: true,
      );
      expect(saved.state, SubtitleSaveState.failed);
      expect(view.writes, isEmpty);
      expect(await root.read('$_nfd.zh.srt'), document.playbackBytes);
    },
  );
  test(
    'ambiguous legacy record keys do not attribute or overwrite a subtitle',
    () async {
      await root.writeAtomic('$_nfd.zh.srt', document.playbackBytes);
      for (final filename in ['$_nfc.zh.srt', '$_nfd.zh.srt']) {
        await root.writeAtomic(
          _legacyMarker(filename, document.playbackBytes),
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'source': 'source',
                'origin': 'ai',
                'coverage': [
                  [0, _duration.inMicroseconds],
                ],
              }),
            ),
          ),
        );
      }
      final view = _View(root, mac: true);
      final client = store(view, 'mac');
      expect(
        (await client.scan(_media)).nasTracks.single.origin,
        SubtitleOrigin.nas,
      );
      final changed = await client.retain(
        _media,
        SubtitleDocument.srt(const [
          SubtitleCue(
            id: '2',
            start: Duration(seconds: 1),
            end: Duration(seconds: 2),
            text: 'new',
          ),
        ]),
        language: 'zh',
        origin: SubtitleOrigin.ai,
        coverage: const [TimeRange(start: Duration.zero, end: _duration)],
      );
      expect(
        (await client.save(changed, replaceExisting: true)).state,
        SubtitleSaveState.failed,
      );
      expect(view.writes, isEmpty);
      expect(await root.read('$_nfd.zh.srt'), document.playbackBytes);
    },
  );

  test('local port writes through canonical spelling without renaming an existing file', () async {
    await root.writeAtomic('$_nfd.srt', Uint8List.fromList([1]));
    final actual = (await root.list(''))
        .singleWhere((entry) => entry.name.endsWith('.srt'))
        .name;
    expect(await root.read('$_nfc.srt'), [1]);
    await root.writeAtomic('$_nfc.srt', Uint8List.fromList([2]));
    expect(
      (await root.list(''))
          .where((entry) => entry.name.endsWith('.srt'))
          .map((entry) => entry.name),
      [actual],
    );
    expect(await root.read(actual), [2]);
    await root.delete('$_nfc.srt');
    expect(
      (await root.list('')).where((entry) => entry.name.endsWith('.srt')),
      isEmpty,
    );
  });
}
