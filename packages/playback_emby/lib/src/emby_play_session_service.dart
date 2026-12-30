import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

/// Extracts the backing Emby item ID of a merged [MediaSource], falling back
/// to Emby's `mediasource_<itemId>` naming convention when `ItemId` is absent.
String? playbackMediaSourceItemId(Map<dynamic, dynamic>? source, String? mediaSourceId) {
  final direct = source?['ItemId']?.toString().trim();
  if (direct != null && direct.isNotEmpty) return direct;
  final id = mediaSourceId?.trim();
  if (id != null && id.startsWith('mediasource_')) {
    final parsed = id.substring('mediasource_'.length).trim();
    if (parsed.isNotEmpty) return parsed;
  }
  return null;
}

class EmbyPlaySessionService implements PlayerService {
  final MediaServerClient _client;

  EmbyPlaySessionService(this._client);

  @override
  Future<void> onPlaybackStart(
    dynamic mediaItem,
    StreamResolutionResult resolution, {
    int? positionTicks,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) async {
    final report = PlaybackStartReport(
      itemId: _reportedItemId(mediaItem, resolution),
      mediaSourceId: resolution.mediaSourceId,
      playSessionId: resolution.playSessionId,
      playMethod: _toPlayMethod(resolution.playMethod),
      positionTicks: positionTicks,
      audioStreamIndex: audioStreamIndex,
      subtitleStreamIndex: subtitleStreamIndex,
    );
    await _client.playbackApi.reportPlaybackStart(report.toJson());
  }

  @override
  Future<void> onPlaybackProgress(
    dynamic mediaItem,
    StreamResolutionResult resolution,
    Duration position, {
    bool isPaused = false,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? volumeLevel,
    bool? isMuted,
  }) async {
    final report = PlaybackProgressReport(
      itemId: _reportedItemId(mediaItem, resolution),
      mediaSourceId: resolution.mediaSourceId,
      playSessionId: resolution.playSessionId,
      positionTicks: position.inMicroseconds * 10,
      isPaused: isPaused,
      audioStreamIndex: audioStreamIndex,
      subtitleStreamIndex: subtitleStreamIndex,
      volumeLevel: volumeLevel,
      isMuted: isMuted ?? false,
    );
    await _client.playbackApi.reportPlaybackProgress(report.toJson());
  }

  @override
  Future<void> onPlaybackStop(
    dynamic mediaItem,
    StreamResolutionResult resolution,
    Duration position, {
    bool releaseLiveStream = true,
  }) async {
    final report = PlaybackStopReport(
      itemId: _reportedItemId(mediaItem, resolution),
      mediaSourceId: resolution.mediaSourceId,
      playSessionId: resolution.playSessionId,
      positionTicks: position.inMicroseconds * 10,
    );
    Object? reportError;
    StackTrace? reportStackTrace;
    try {
      if (!_isAudiobook(mediaItem)) {
        await _client.playbackApi.reportPlaybackStopped(report.toJson());
      }
    } catch (error, stackTrace) {
      reportError = error;
      reportStackTrace = stackTrace;
    }

    final liveStreamId = resolution.liveStreamId;
    if (releaseLiveStream && liveStreamId != null && liveStreamId.isNotEmpty) {
      try {
        await _client.playbackApi.closeLiveStream(liveStreamId);
      } catch (_) {}
    }

    if (reportError != null) {
      Error.throwWithStackTrace(reportError, reportStackTrace!);
    }
  }

  @override
  Future<void> closeLiveStream(String liveStreamId) async {
    if (liveStreamId.isEmpty) return;
    try {
      await _client.playbackApi.closeLiveStream(liveStreamId);
    } catch (_) {}
  }

  @override
  Future<void> stopTranscoding(StreamResolutionResult resolution) async {
    final playSessionId = resolution.playSessionId;
    if (playSessionId == null || playSessionId.isEmpty) return;
    try {
      await _client.playbackApi.stopActiveEncodings(
        deviceId: _client.deviceInfo.id,
        playSessionId: playSessionId,
      );
    } catch (_) {}
  }

  /// EmbyView: the item of the version being played, not the one the title was
  /// opened from. Emby judges "watched" by the reported item's runtime, and one
  /// without a runtime is marked watched on the first report, losing the resume
  /// point. Versions share their watch state, so the opened item follows. A live
  /// channel has no versions and stays the channel.
  static String _reportedItemId(dynamic mediaItem, StreamResolutionResult resolution) {
    final itemId = MediaStreamResolver.extractItemId(mediaItem);
    if (MediaStreamResolver.isLiveTvItem(mediaItem)) return itemId;
    final sourceId = resolution.mediaSourceId;
    final source = mediaItem is Map
        ? (mediaItem['MediaSources'] as List? ?? const [])
              .whereType<Map>()
              .where((source) => source['Id']?.toString() == sourceId)
              .firstOrNull
        : null;
    return playbackMediaSourceItemId(source, sourceId) ?? itemId;
  }

  static PlayMethod _toPlayMethod(StreamPlayMethod method) => switch (method) {
    StreamPlayMethod.directPlay => PlayMethod.directPlay,
    StreamPlayMethod.directStream => PlayMethod.directStream,
    StreamPlayMethod.transcode => PlayMethod.transcode,
  };

  bool _isAudiobook(dynamic mediaItem) {
    if (mediaItem is Map) {
      final type = mediaItem['Type']?.toString().toLowerCase();
      final mediaType = mediaItem['MediaType']?.toString().toLowerCase();
      return type == 'audiobook' || type == 'audio_book' || mediaType == 'audiobook';
    }
    try {
      final type = mediaItem.type?.toString().toLowerCase();
      final mediaType = mediaItem.mediaType?.toString().toLowerCase();
      return type == 'audiobook' || type == 'audio_book' || mediaType == 'audiobook';
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {}
}
