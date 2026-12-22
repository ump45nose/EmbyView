import 'dart:io';

import 'package:playback_core/playback_core.dart';
import 'package:playback_emby/playback_emby.dart';
import 'package:uuid/uuid.dart';

import '../../data/database/offline_database.dart';
import '../../data/services/offline_playback_tracker.dart';
import '../../playback/offline_stream_resolver.dart';
import '../downloads/scoped_offline_repository.dart';

/// Resolves the same downloaded row used by the phone downloads page.
class PhoneLocalPlayback {
  PhoneLocalPlayback(
    this.repository, {
    this.onStopped,
    this.onStopFailed,
    this.isOnline,
  });
  final bool Function()? isOnline;
  final Future<void> Function()? onStopped;
  final void Function(String itemId, Object error)? onStopFailed;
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

/// 下载片保留本机进度，联网时同时走普通播放的上报链路。
class PhoneLocalPlayerService extends EmbyPlaySessionService {
  PhoneLocalPlayerService(super.client, this.local);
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

  // 本地文件不请求 PlaybackInfo。Emby 仍要求开始、进度、停止使用
  // 同一播放编号。按解析结果隔离，上一集迟到的停止不能结束下一集。
  final _localReports = Expando<StreamResolutionResult>();

  Future<bool> _report(
    dynamic item,
    StreamResolutionResult resolution,
    Future<void> Function(StreamResolutionResult) send, {
    void Function(String, Object)? onFailure,
  }) async {
    if (!resolution.isLocalMedia) {
      await send(resolution);
      return true;
    }
    if (local.isOnline?.call() != true) return true;
    final saved = (item as Map)['EmbyViewDownloadMediaSource'] as String?;
    final source = _localReports[resolution] ??= StreamResolutionResult(
      streamUrl: resolution.streamUrl,
      mediaSourceId: saved == null || saved.isEmpty
          ? resolution.mediaSourceId
          : saved,
      playSessionId:
          resolution.playSessionId ?? const Uuid().v4().replaceAll('-', ''),
      playMethod: StreamPlayMethod.directPlay,
      isLocalMedia: true,
    );
    try {
      await send(source);
      return true;
    } catch (error) {
      onFailure?.call(MediaStreamResolver.extractItemId(item), error);
      return false;
    }
  }

  @override
  Future<void> onPlaybackStart(
    dynamic item,
    StreamResolutionResult resolution, {
    int? positionTicks,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
  }) => _report(
    item,
    resolution,
    (source) => super.onPlaybackStart(
      item,
      source,
      positionTicks: positionTicks,
      audioStreamIndex: audioStreamIndex,
      subtitleStreamIndex: subtitleStreamIndex,
    ),
  );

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
  }) async {
    if (resolution.isLocalMedia) await _record(item, position);
    await _report(
      item,
      resolution,
      (source) => super.onPlaybackProgress(
        item,
        source,
        position,
        isPaused: isPaused,
        audioStreamIndex: audioStreamIndex,
        subtitleStreamIndex: subtitleStreamIndex,
        volumeLevel: volumeLevel,
        isMuted: isMuted,
      ),
    );
  }

  @override
  Future<void> onPlaybackStop(
    dynamic item,
    StreamResolutionResult resolution,
    Duration position, {
    bool releaseLiveStream = true,
  }) async {
    if (resolution.isLocalMedia) await _record(item, position);
    final reported = await _report(
      item,
      resolution,
      (source) => super.onPlaybackStop(
        item,
        source,
        position,
        releaseLiveStream: releaseLiveStream,
      ),
      onFailure: local.onStopFailed,
    );
    if (resolution.isLocalMedia && reported) await local.notifyStopped();
  }
}
