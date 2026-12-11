import 'package:playback_core/playback_core.dart';
import 'package:playback_emby/playback_emby.dart';
import 'package:server_core/server_core.dart';

import '../contracts/common.dart';
import '../playback/resolved_stream_resolver.dart';
import '../playback/source_resolution.dart';

/// Resolves an original-quality download using the same authenticated
/// PlaybackInfo and redirect implementation as the player. One instance must
/// belong to one server/user session; never retain it across account changes.
class PhoneDownloadSourceResolver {
  PhoneDownloadSourceResolver(MediaServerClient client)
    : this.withDelegate(
        delegate: EmbyMediaStreamResolver(client),
        serverUrl: () => client.baseUrl,
        userId:
            client.userId ?? (throw StateError('Download account unavailable')),
      );

  PhoneDownloadSourceResolver.withDelegate({
    required MediaStreamResolver delegate,
    required String Function() serverUrl,
    required String userId,
    RedirectRequest? redirectRequest,
  }) : _serverUrl = serverUrl,
       _cache = PlaybackRedirectCache(request: redirectRequest) {
    _resolver = EmbyViewStreamResolver(
      delegate: delegate,
      cache: _cache,
      serverUrl: serverUrl,
      user: userId,
      userAgent: embyViewPlaybackUserAgent,
    );
  }

  final String Function() _serverUrl;
  final PlaybackRedirectCache _cache;
  late final EmbyViewStreamResolver _resolver;
  bool _closed = false;

  /// A null result leaves ordinary server-hosted files on Moonfin's original
  /// download path. A remote file must resolve directly to 115, with no
  /// server credentials in its request. Every invocation requests a fresh
  /// address (including retry/resume), not the player's cached address.
  Future<StreamResolutionResult?> resolve(
    Map<String, dynamic> item, {
    String? mediaSourceId,
  }) async {
    if (_closed) throw const EmbyViewFailure('下载账号已切换。');
    try {
      final result = await _resolver.resolve(
        item,
        mediaSourceId: mediaSourceId,
        enableDirectStream: false,
        enableTranscoding: false,
        freshAddress: true,
      );
      if (_closed) throw const EmbyViewFailure('下载账号已切换。');
      if (mediaSourceId != null && result.mediaSourceId != mediaSourceId) {
        throw const EmbyViewFailure('所选下载版本已不存在。');
      }
      final uri = Uri.parse(result.streamUrl);
      if (result.playMethod != StreamPlayMethod.directPlay ||
          result.isLocalMedia ||
          result.liveStreamId != null ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        throw const EmbyViewFailure('此片源不能下载原画。');
      }
      if (PlaybackRedirectCache.sameOrigin(uri, Uri.parse(_serverUrl()))) {
        // Never silently route a known strm object through Emby's large-file
        // proxy when a gateway fails to offer the direct original address.
        if ((item['Path'] as String?)?.toLowerCase().endsWith('.strm') ==
            true) {
          throw const EmbyViewFailure('未取得 115 原画直连地址。', retryable: true);
        }
        return null;
      }
      if (!is115MediaHost(uri.host)) {
        throw const EmbyViewFailure('未取得 115 原画直连地址。', retryable: true);
      }
      return result;
    } on EmbyViewFailure {
      rethrow;
    } catch (error) {
      // Do not expose an exception carrying a signed URL or credentials.
      throw EmbyViewFailure(
        '暂时无法取得下载地址，请重试。',
        retryable: true,
        httpStatus: extractPlaybackHttpStatus(error),
      );
    }
  }

  void dispose() {
    _closed = true;
    _cache.close();
    _resolver.forget();
  }
}
