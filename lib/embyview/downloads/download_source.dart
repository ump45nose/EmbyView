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
      final sources = (item['MediaSources'] as List? ?? const [])
          .whereType<Map>();
      Map? sourceFor(String id) =>
          sources.where((s) => s['Id']?.toString() == id).firstOrNull;
      if (mediaSourceId != null &&
          sources.isNotEmpty &&
          sourceFor(mediaSourceId) == null) {
        throw const EmbyViewFailure('所选下载版本已不存在。');
      }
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
      // Path belongs to the title's primary version. The chosen source can
      // instead be a file on Emby, or a remote original on a local title.
      final source = sourceFor(result.mediaSourceId);
      final remote = _isRemote(source);
      if (PlaybackRedirectCache.sameOrigin(uri, Uri.parse(_serverUrl()))) {
        if (remote ?? _isStrm(item['Path'])) {
          throw const EmbyViewFailure('未取得 115 原画直连地址。', retryable: true);
        }
        if (mediaSourceId != null && source == null) {
          throw const EmbyViewFailure('无法确认所选下载版本，请刷新后重试。');
        }
        return null;
      }
      if (remote == false) {
        throw const EmbyViewFailure('未取得所选本地版本的 Emby 原文件。');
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

  static bool _isStrm(Object? path) =>
      path?.toString().toLowerCase().endsWith('.strm') == true;

  static bool? _isRemote(Map? source) {
    final protocol = source?['Protocol']?.toString().toLowerCase();
    final path = source?['Path']?.toString().toLowerCase() ?? '';
    if (protocol == 'http' ||
        protocol == 'https' ||
        path.startsWith('http://') ||
        path.startsWith('https://') ||
        _isStrm(path) ||
        source?['IsRemote'] == true) {
      return true;
    }
    if (protocol == 'file' || path.isNotEmpty) return false;
    return null;
  }

  void dispose() {
    _closed = true;
    _cache.close();
    _resolver.forget();
  }
}
