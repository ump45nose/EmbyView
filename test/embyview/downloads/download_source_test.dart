import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/downloads/download_source.dart';
import 'package:moonfin/embyview/playback/source_resolution.dart';
import 'package:playback_core/playback_core.dart';

class _Delegate extends MediaStreamResolver {
  String url = 'https://gateway.test/film';
  StreamPlayMethod method = StreamPlayMethod.directPlay;
  String source = 'source';
  final requested = <String?>[];

  @override
  Future<StreamResolutionResult> resolve(
    dynamic mediaItem, {
    Map<String, dynamic>? deviceProfile,
    int? maxStreamingBitrate,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? startTimeTicks,
    String? mediaSourceId,
    bool enableDirectPlay = true,
    bool enableDirectStream = true,
    bool enableTranscoding = true,
  }) async {
    requested.add(mediaSourceId);
    expect(enableDirectPlay, isTrue);
    expect(enableDirectStream, isFalse);
    expect(enableTranscoding, isFalse);
    return StreamResolutionResult(
      streamUrl: url,
      mediaSourceId: source,
      playMethod: method,
      requestHeaders: const {'X-Emby-Token': 'fake-token'},
    );
  }
}

void main() {
  const item = {'Id': 'episode'};
  const file = {
    'Id': 'local',
    'ItemId': 'other-item',
    'Protocol': 'File',
    'Path': '/media/movie.mkv',
    'Container': 'mkv',
  };
  const cloud = {
    'Id': 'cloud',
    'Protocol': 'Http',
    'Path': 'https://gateway.test/cloud',
  };
  const mixed = {
    ...item,
    'Path': '/media/movie.strm',
    'MediaSources': [cloud, file],
  };

  test('a local version of a strm title stays on Emby', () async {
    final delegate = _Delegate()
      ..source = 'local'
      ..url = 'https://emby.test/video';
    final resolver = PhoneDownloadSourceResolver.withDelegate(
      delegate: delegate,
      serverUrl: () => 'https://emby.test',
      userId: 'user',
      redirectRequest: (_, _) async => throw StateError('unexpected redirect'),
    );
    addTearDown(resolver.dispose);
    expect(await resolver.resolve(mixed, mediaSourceId: 'local'), isNull);
    expect(delegate.requested, ['local']);
  });

  test(
    'cloud on a local title refuses Emby proxy and unrelated hosts',
    () async {
      final delegate = _Delegate()..source = 'cloud';
      final resolver = PhoneDownloadSourceResolver.withDelegate(
        delegate: delegate,
        serverUrl: () => 'https://emby.test',
        userId: 'user',
        redirectRequest: (_, _) async => RedirectReply(200, null),
      );
      addTearDown(resolver.dispose);
      for (final url in [
        'https://emby.test/video?api_key=secret',
        'https://download.115.com.invalid/movie',
      ]) {
        delegate.url = url;
        await expectLater(
          resolver.resolve({
            ...mixed,
            'Path': '/media/movie.mkv',
            'MediaSources': [file, cloud],
          }, mediaSourceId: 'cloud'),
          throwsA(
            isA<EmbyViewFailure>().having(
              (e) => e.reason,
              'reason',
              '未取得 115 原画直连地址。',
            ),
          ),
        );
      }
    },
  );

  test('a removed or mismatched version never uses a different file', () async {
    final delegate = _Delegate()
      ..url = 'https://emby.test/video'
      ..source = 'local';
    final resolver = PhoneDownloadSourceResolver.withDelegate(
      delegate: delegate,
      serverUrl: () => 'https://emby.test',
      userId: 'user',
    );
    addTearDown(resolver.dispose);
    for (final sources in [
      [cloud],
      [file, cloud],
    ]) {
      await expectLater(
        resolver.resolve({
          ...mixed,
          'MediaSources': sources,
        }, mediaSourceId: 'local'),
        throwsA(
          isA<EmbyViewFailure>().having(
            (e) => e.reason,
            'reason',
            contains('版本'),
          ),
        ),
      );
      delegate.source = 'cloud';
    }
  });

  test('fresh 115 resolution on every attempt, fixed UA, no Emby token', () async {
    var requests = 0;
    final delegate = _Delegate()
      ..source = 'cloud'
      ..url =
          'https://user:pass@gateway.test/film?api_key=secret&X-Emby-Token=secret';
    final resolver = PhoneDownloadSourceResolver.withDelegate(
      delegate: delegate,
      serverUrl: () => 'https://emby.test',
      userId: 'user',
      redirectRequest: (uri, headers) async {
        expect(uri.userInfo, isEmpty);
        expect(uri.query, isEmpty);
        expect(headers, {'User-Agent': 'Mozilla/5.0'});
        return RedirectReply(
          302,
          Uri.parse(
            'https://download.115.com/file?sign=${++requests}&api_key=secret',
          ),
        );
      },
    );
    addTearDown(resolver.dispose);
    final first = await resolver.resolve(mixed, mediaSourceId: 'cloud');
    final second = await resolver.resolve(mixed, mediaSourceId: 'cloud');
    expect(requests, 2);
    expect(delegate.requested, ['cloud', 'cloud']);
    expect(second!.streamUrl, 'https://download.115.com/file?sign=2');
    expect(first!.streamUrl, isNot(second.streamUrl));
    expect(second.requestHeaders, {'User-Agent': 'Mozilla/5.0'});
  });

  test(
    'ordinary server file falls back; transcode and wrong versions refuse',
    () async {
      final delegate = _Delegate()..url = 'https://emby.test/video';
      final resolver = PhoneDownloadSourceResolver.withDelegate(
        delegate: delegate,
        serverUrl: () => 'https://emby.test',
        userId: 'user',
        redirectRequest: (_, _) async =>
            throw StateError('unexpected redirect'),
      );
      addTearDown(resolver.dispose);
      expect(await resolver.resolve(item), isNull);
      await expectLater(
        resolver.resolve(item, mediaSourceId: 'another'),
        throwsA(isA<EmbyViewFailure>()),
      );
      delegate.method = StreamPlayMethod.transcode;
      await expectLater(
        resolver.resolve(item),
        throwsA(isA<EmbyViewFailure>()),
      );
    },
  );
}
