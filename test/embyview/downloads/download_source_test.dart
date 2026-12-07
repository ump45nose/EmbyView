import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/downloads/download_source.dart';
import 'package:moonfin/embyview/playback/source_resolution.dart';
import 'package:playback_core/playback_core.dart';

class _Delegate extends MediaStreamResolver {
  String url = 'https://gateway.test/film';
  StreamPlayMethod method = StreamPlayMethod.directPlay;
  String source = 'source';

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
  test(
    'fresh 115 resolution on every attempt, fixed UA, no Emby token',
    () async {
      var requests = 0;
      final resolver = PhoneDownloadSourceResolver.withDelegate(
        delegate: _Delegate(),
        serverUrl: () => 'https://emby.test',
        userId: 'user',
        redirectRequest: (uri, headers) async {
          expect(headers, {'User-Agent': 'Mozilla/5.0'});
          return RedirectReply(
            302,
            Uri.parse('https://download.115.com/file?sign=${++requests}'),
          );
        },
      );
      addTearDown(resolver.dispose);
      final first = await resolver.resolve(item, mediaSourceId: 'source');
      final second = await resolver.resolve(item, mediaSourceId: 'source');
      expect(requests, 2);
      expect(first!.streamUrl, isNot(second!.streamUrl));
      expect(second.requestHeaders, {'User-Agent': 'Mozilla/5.0'});
    },
  );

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
