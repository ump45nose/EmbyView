import 'dart:io';

import 'package:playback_core/playback_core.dart';
import 'package:playback_emby/playback_emby.dart';
import 'package:server_core/server_core.dart';

import '../../data/database/offline_database.dart';
import '../../data/services/offline_playback_tracker.dart';
import '../../playback/offline_stream_resolver.dart';
import '../downloads/scoped_offline_repository.dart';

/// Resolves the same downloaded row used by the phone downloads page.
class PhoneLocalPlayback {
  PhoneLocalPlayback(this.repository, {this.onStopped});
  final Future<void> Function()? onStopped;
  bool _localStopped = false;

  Future<void> notifyStopped() async {
    _localStopped = true;
    await onStopped?.call();
  }

  Future<void> afterSessionClosed() async {
    if (!_localStopped) return;
    _localStopped = false;
    await onStopped?.call();
  }

  final PhoneOfflineRepository repository;

  Future<DownloadedItem?> row(String id, {String? mediaSourceId}) async {
    final row = await repository.getItem(id);
    if (row == null ||
        row.downloadStatus != 2 ||
        row.localFilePath == null ||
        !await File(row.localFilePath!).exists())
      return null;
    if (mediaSourceId != null) {
      final raw = repository.rowToRawData(row);
      final stored =
          raw['EmbyViewDownloadMediaSource'] ??
          (raw['MediaSources'] as List?)?.firstOrNull?['Id'];
      if (stored != null && stored != mediaSourceId) return null;
    }
    return row;
  }
}

class PhoneLocalStreamResolver extends EmbyMediaStreamResolver {
  PhoneLocalStreamResolver(super.client, this.local);
  final PhoneLocalPlayback local;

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
    final itemId = MediaStreamResolver.extractItemId(mediaItem);
    final row = await local.row(itemId, mediaSourceId: mediaSourceId);
    if (row != null) {
      final result = await OfflineStreamResolver(local.repository)
          .resolve(itemId);
      if (result != null) {
        final raw = local.repository.rowToRawData(row);
        return StreamResolutionResult(
          streamUrl: File(result.url).uri.toString(),
          mediaSourceId:
              raw['EmbyViewDownloadMediaSource'] as String? ??
              result.mediaSourceId,
          isLocalMedia: true,
          playMethod: StreamPlayMethod.directPlay,
          mediaStreams: result.mediaStreams,
          externalSubtitles: [
            for (final sub in result.externalSubtitles)
              ExternalSubtitle(
                deliveryUrl: File(sub.path).uri.toString(),
                title: sub.title,
                language: sub.language,
                codec: sub.codec ?? 'srt',
                streamIndex: sub.index,
              ),
          ],
          selectedAudioStreamIndex: audioStreamIndex,
          selectedSubtitleStreamIndex: subtitleStreamIndex,
        );
      }
    }
    return super.resolve(
      mediaItem,
      deviceProfile: deviceProfile,
      maxStreamingBitrate: maxStreamingBitrate,
      audioStreamIndex: audioStreamIndex,
      subtitleStreamIndex: subtitleStreamIndex,
      startTimeTicks: startTimeTicks,
      mediaSourceId: mediaSourceId,
      enableDirectPlay: enableDirectPlay,
      enableDirectStream: enableDirectStream,
      enableTranscoding: enableTranscoding,
    );
  }
}

/// No network play session is created for local media. The manager still
/// drives its normal session lifecycle; local progress is written on its
/// periodic report and final stop, then SyncService pushes it on reconnect.
class PhoneLocalPlayerService extends EmbyPlaySessionService {
  PhoneLocalPlayerService(MediaServerClient client, this.local) : super(client);
  final PhoneLocalPlayback local;
  Future<void> _writes = Future.value();

  Future<void> _record(dynamic item, Duration position) {
    final id = MediaStreamResolver.extractItemId(item);
    final raw = item as Map;
    final duration = Duration(
      microseconds: ((raw['RunTimeTicks'] as num?)?.toInt() ?? 0) ~/ 10,
    );
    final task = _writes
        .catchError((_) {})
        .then(
          (_) => OfflinePlaybackTracker.recordPhonePosition(
            local.repository,
            id,
            position,
            duration,
          ),
        );
    _writes = task;
    return task;
  }

  @override
  Future<void> onPlaybackStart(
    dynamic item,
    StreamResolutionResult resolution, {
    int? positionTicks,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) async {
    if (!resolution.isLocalMedia) {
      await super.onPlaybackStart(
        item,
        resolution,
        positionTicks: positionTicks,
        audioStreamIndex: audioStreamIndex,
        subtitleStreamIndex: subtitleStreamIndex,
      );
    }
  }

  @override
  Future<void> onPlaybackProgress(
    dynamic item,
    StreamResolutionResult resolution,
    Duration position, {
    bool isPaused = false,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? volumeLevel,
    bool? isMuted,
  }) => resolution.isLocalMedia
      ? _record(item, position)
      : super.onPlaybackProgress(
          item,
          resolution,
          position,
          isPaused: isPaused,
          audioStreamIndex: audioStreamIndex,
          subtitleStreamIndex: subtitleStreamIndex,
          volumeLevel: volumeLevel,
          isMuted: isMuted,
        );

  @override
  Future<void> onPlaybackStop(
    dynamic item,
    StreamResolutionResult resolution,
    Duration position, {
    bool releaseLiveStream = true,
  }) => resolution.isLocalMedia
      ? _record(item, position).then((_) => local.notifyStopped())
      : super.onPlaybackStop(
          item,
          resolution,
          position,
          releaseLiveStream: releaseLiveStream,
        );
}
