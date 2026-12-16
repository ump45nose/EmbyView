import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/playback/playback_thumbnails.dart';
import 'package:server_core/server_core.dart';

class _Artwork implements ArtworkRef {
  const _Artwork(this.id, [this.provider]);
  final ImageProvider<Object>? provider;
  @override
  final String id;
  @override
  String get cacheKey => id;
  @override
  ImageProvider<Object> get image =>
      provider ?? const NetworkImage('https://image.test/chapter');
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double get aspectRatio => 16 / 9;
  @override
  int get width => 320;
  @override
  int get height => 180;
}

class _Items extends Fake implements ItemsApi {}

class _Images extends Fake implements ImageApi {
  final requests = <(String, String?, int)>[];
  @override
  String getTrickplayTileImageUrl(
    String itemId, {
    required int width,
    required int index,
    String? mediaSourceId,
  }) {
    requests.add((itemId, mediaSourceId, index));
    return 'https://image.test/$itemId/$index';
  }
}

class _Trickplay extends Fake implements TrickplayApi {
  Future<TrickplayThumbnailSet?> Function(String itemId)? load;
  final setRequests = <(String, String?)>[];
  final frameRequests = <(String, String?, int)>[];
  @override
  Future<TrickplayThumbnailSet?> getThumbnailSet(
    String itemId, {
    required int width,
    String? mediaSourceId,
  }) async {
    setRequests.add((itemId, mediaSourceId));
    return load == null ? null : await load!(itemId);
  }

  @override
  String getFrameImageUrl(
    String itemId, {
    required int width,
    required int positionTicks,
    required String imageTag,
    String? mediaSourceId,
  }) {
    frameRequests.add((itemId, mediaSourceId, positionTicks));
    return 'https://image.test/$itemId/$positionTicks';
  }
}

class _Client extends Fake implements MediaServerClient {
  @override
  String get baseUrl => 'https://server.test';
  @override
  String? get accessToken => null;
  @override
  final _Items itemsApi = _Items();
  @override
  final _Images imageApi = _Images();
  @override
  final _Trickplay trickplayApi = _Trickplay();
}

const _chapterImage = _Artwork('chapter');
const _chapters = [ChapterMark(start: Duration.zero, thumbnail: _chapterImage)];
const _set = TrickplayThumbnailSet(
  aspectRatio: 16 / 9,
  thumbnails: [
    TrickplayThumbnail(positionTicks: 0, imageTag: 'frame-0'),
    TrickplayThumbnail(positionTicks: 100000000, imageTag: 'frame-10'),
  ],
);

void main() {
  testWidgets('a failed preview image loads the current chapter; two failed images stay unavailable', (tester) async {
    final client = _Client();
    client.trickplayApi.load = (_) async => _set;
    final thumbnails = PlaybackThumbnails(client, 'user');
    await thumbnails.load('episode', 'source', {});
    final chapter = _Artwork('valid-chapter', MemoryImage(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    )));
    Future<ImageInfo> resolve(ArtworkRef art) {
      final result = Completer<ImageInfo>();
      final stream = art.image.resolve(ImageConfiguration.empty);
      late ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        stream.removeListener(listener);
        result.complete(info);
      }, onError: (Object error, StackTrace? stack) {
        stream.removeListener(listener);
        result.completeError(error, stack);
      });
      stream.addListener(listener);
      return result.future;
    }
    await tester.runAsync(() async {
      // Flutter's test HTTP client returns 400 for the preview URL.
      final frame = thumbnails.at(Duration.zero, chapters: [ChapterMark(start: Duration.zero, thumbnail: chapter)])!;
      final image = await resolve(frame.image);
      expect(image.image.width, 1);
      expect(image.image.height, 1);
      image.dispose();
      final badChapter = _Artwork('invalid-chapter', MemoryImage(Uint8List.fromList([0])));
      final failed = thumbnails.at(Duration.zero, chapters: [ChapterMark(start: Duration.zero, thumbnail: badChapter)])!;
      await expectLater(resolve(failed.image), throwsA(isA<Exception>()));
    });
  });

  test(
    'individual preview frames take priority over the current chapter image',
    () async {
      final client = _Client();
      client.trickplayApi.load = (_) async => _set;
      final thumbnails = PlaybackThumbnails(client, 'user');
      await thumbnails.load('episode', 'source', {});

      final frame = thumbnails.at(
        const Duration(seconds: 15),
        chapters: _chapters,
      )!;
      expect(frame.image, isNot(same(_chapterImage)));
      expect(frame.position, const Duration(seconds: 10));
      expect(client.trickplayApi.setRequests, [('episode', 'source')]);
      expect(client.trickplayApi.frameRequests, [
        ('episode', 'source', 100000000),
      ]);
    },
  );

  test(
    'sprite previews take priority and avoid a redundant thumbnail-set query',
    () async {
      final client = _Client();
      final thumbnails = PlaybackThumbnails(client, 'user');
      await thumbnails.load('episode', 'source', {
        'Trickplay': {
          'source': {
            '320': {
              'Width': 320,
              'Height': 180,
              'TileWidth': 2,
              'TileHeight': 2,
              'Interval': 10000,
            },
          },
        },
      });

      final frame = thumbnails.at(
        const Duration(seconds: 45),
        chapters: _chapters,
      )!;
      expect(frame.image, isNot(same(_chapterImage)));
      expect(frame.position, const Duration(seconds: 40));
      expect(client.trickplayApi.setRequests, isEmpty);
      expect(client.imageApi.requests, [('episode', 'source', 1)]);
    },
  );

  test(
    'missing previews use only the active chapter, including exact boundaries',
    () async {
      final thumbnails = PlaybackThumbnails(_Client(), 'user');
      await thumbnails.load('episode', 'source', {});
      const lateImage = _Artwork('late-chapter');
      const chapters = [
        ChapterMark(start: Duration(seconds: 40), thumbnail: lateImage),
        ChapterMark(start: Duration.zero, thumbnail: _chapterImage),
        ChapterMark(start: Duration(seconds: 20)),
      ];

      expect(
        thumbnails.at(const Duration(seconds: -1), chapters: chapters)!.image,
        same(_chapterImage),
      );
      expect(
        thumbnails.at(const Duration(seconds: 19), chapters: chapters)!.image,
        same(_chapterImage),
      );
      expect(
        thumbnails.at(const Duration(seconds: 20), chapters: chapters),
        isNull,
      );
      expect(
        thumbnails.at(const Duration(seconds: 39), chapters: chapters),
        isNull,
      );
      final late = thumbnails.at(
        const Duration(seconds: 40),
        chapters: chapters,
      )!;
      expect(late.image, same(lateImage));
      expect(late.position, const Duration(seconds: 40));
      expect(
        thumbnails.at(const Duration(seconds: 90), chapters: chapters)!.image,
        same(lateImage),
      );
    },
  );

  test('before the first chapter and when all images are absent use the time-only fallback', () async {
    final thumbnails = PlaybackThumbnails(_Client(), 'user');
    await thumbnails.load('episode', 'source', {});
    expect(
      thumbnails.at(
        Duration.zero,
        chapters: const [
          ChapterMark(start: Duration(seconds: 10), thumbnail: _chapterImage),
        ],
      ),
      isNull,
    );
    expect(thumbnails.at(const Duration(seconds: 15)), isNull);
    expect(
      thumbnails.at(
        const Duration(seconds: 15),
        chapters: const [ChapterMark(start: Duration.zero)],
      ),
      isNull,
    );
  });

  test(
    'a failed optional thumbnail-set request still allows chapter images',
    () async {
      final client = _Client();
      client.trickplayApi.load = (_) async => throw StateError('unavailable');
      final thumbnails = PlaybackThumbnails(client, 'user');
      await thumbnails.load('episode', 'source', {});
      expect(
        thumbnails.at(Duration.zero, chapters: _chapters)!.image,
        same(_chapterImage),
      );
    },
  );

  test('invalid sprite metadata does not hide a valid thumbnail set', () async {
    final client = _Client();
    client.trickplayApi.load = (_) async => _set;
    final thumbnails = PlaybackThumbnails(client, 'user');
    await thumbnails.load('episode', 'source', {
      'Trickplay': {
        'source': {
          '320': {'Width': 0},
        },
      },
    });
    expect(
      thumbnails.at(Duration.zero, chapters: _chapters)!.image,
      isNot(same(_chapterImage)),
    );
    expect(client.trickplayApi.setRequests, [('episode', 'source')]);
  });

  test(
    'late preview loads and cleared sessions cannot leak the previous episode',
    () async {
      final client = _Client();
      final old = Completer<TrickplayThumbnailSet?>();
      client.trickplayApi.load = (item) =>
          item == 'old' ? old.future : Future.value();
      final thumbnails = PlaybackThumbnails(client, 'user');
      final oldLoad = thumbnails.load('old', 'old-source', {});
      await pumpEventQueue();
      await thumbnails.load('new', 'new-source', {});
      old.complete(_set);
      await oldLoad;
      expect(thumbnails.at(Duration.zero), isNull);
      expect(
        thumbnails.at(Duration.zero, chapters: _chapters)!.image,
        same(_chapterImage),
      );
      client.trickplayApi.load = (_) async => _set;
      await thumbnails.load('new', 'new-source', {});
      expect(thumbnails.at(Duration.zero), isNotNull);
      thumbnails.clear();
      expect(thumbnails.at(Duration.zero), isNull);
    },
  );
}
