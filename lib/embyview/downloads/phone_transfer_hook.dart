import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:playback_core/playback_core.dart' show StreamResolutionResult;

import '../../data/models/aggregated_item.dart';
import '../contracts/common.dart';
import '../subtitles/store/subtitle_media.dart';
import '../subtitles/subtitle_service.dart';
import 'download_source.dart';
import 'download_subtitles.dart';
import 'segmented_transfer.dart';

const evSegmentedDownloadKey = 'EmbyViewSegmentedDownload';
const evDownloadMediaSourceKey = 'EmbyViewDownloadMediaSource';
const evDownloadSubtitleNoticeKey = 'EmbyViewDownloadSubtitleNotice';

class PhoneTransferHook {
  PhoneTransferHook({
    required this.resolver,
    required this.subtitles,
    required this.isAnime,
    this.segmentedTransfer,
  });
  final PhoneDownloadSourceResolver resolver;
  final AccountSubtitles subtitles;
  final bool? Function(Map<String, dynamic>) isAnime;
  final SegmentedTransfer? segmentedTransfer;
  Future<void> Function()? refreshNetworkPolicy;
  final _paused = <String, Completer<void>>{};
  final _wifiBlocked = <String, Completer<void>>{};
  final _wifiPolicy = <String, bool>{};

  /// Native segments pause in place, retaining their resume data. Manual
  /// pause remains separate from the network gate.
  void setWifiPolicy(
    String id, {
    required bool needsWifi,
    required bool blocked,
  }) {
    final previous = _wifiPolicy[id];
    _wifiPolicy[id] = needsWifi;
    final wasBlocked = _wifiBlocked.containsKey(id);
    if (blocked) {
      _wifiBlocked.putIfAbsent(id, Completer<void>.new);
    } else {
      _wifiBlocked.remove(id)?.complete();
    }
    if ((previous != null && previous != needsWifi) ||
        (blocked && !wasBlocked)) {
      _pauseEvents.add(id);
    }
  }

  void clearWifiPolicy(String id) {
    _wifiPolicy.remove(id);
    _wifiBlocked.remove(id)?.complete();
  }

  final _pauseEvents = StreamController<String>.broadcast();
  Stream<void> pauseEventsFor(String id) =>
      _pauseEvents.stream.where((value) => value == id).map((_) {});
  bool isTransferPaused(String id) =>
      isPaused(id) || _wifiBlocked.containsKey(id);
  bool isPaused(String id) => _paused.containsKey(id);
  void pause(String id) {
    _paused.putIfAbsent(id, Completer<void>.new);
    _pauseEvents.add(id);
  }

  void resume(String id) => _paused.remove(id)?.complete();
  void dispose() {
    resolver.dispose();
    unawaited(_pauseEvents.close());
  }

  Future<void> waitForNetwork(String id, CancelToken token) => Future.any([
    () async {
      while (_paused.containsKey(id) || _wifiBlocked.containsKey(id)) {
        await (_paused[id] ?? _wifiBlocked[id])!.future;
      }
    }(),
    token.whenCancel.then<void>((e) => throw e),
  ]);

  static String _container(String? value) {
    final container = value?.toLowerCase().split(',').first;
    return const {
          'mkv',
          'mp4',
          'mov',
          'avi',
          'ts',
          'webm',
          'm4v',
        }.contains(container)
        ? container!
        : 'mkv';
  }

  Future<PhoneTransferPlan?> prepare(
    AggregatedItem item,
    String? sourceId,
  ) async {
    final address = await resolver.resolve(
      item.rawData,
      mediaSourceId: sourceId,
    );
    if (address == null) return null;
    Future<StreamResolutionResult> renew() async {
      final next = await resolver.resolve(
        item.rawData,
        mediaSourceId: address.mediaSourceId,
      );
      if (next == null || next.mediaSourceId != address.mediaSourceId) {
        throw const EmbyViewFailure('未取得所选版本的 115 直连地址。', retryable: true);
      }
      return next;
    }

    // The initial size probe happens before segment retries are available.
    int total;
    try {
      total = await SegmentedTransfer.probeSize(address);
    } on EmbyViewFailure catch (error) {
      if (error.httpStatus != 403) rethrow;
      total = await SegmentedTransfer.probeSize(await renew());
    }
    final bundle = await DownloadSubtitleBundle.optionalNas(() async {
      final subtitleItem = await subtitles.library.item(
        item.id,
        address.mediaSourceId,
      );
      return DownloadSubtitleBundle.load(
        subtitles.store,
        SubtitleMedia.fromPlayback(
          subtitleItem.source,
          duration: subtitleItem.duration,
        ),
        occupiedIndices: [
          ...item.mediaStreams.map((s) => s['Index']).whereType<int>(),
          ...subtitleItem.streams.map((s) => s['Index']).whereType<int>(),
          ...address.mediaStreams.map((s) => s['Index']).whereType<int>(),
        ],
      );
    });
    return PhoneTransferPlan(
      itemId: item.id,
      mediaSourceId: address.mediaSourceId,
      total: total,
      segmentedTransfer: segmentedTransfer ?? SegmentedTransfer(),
      container: _container(
        address.container ??
            item.mediaSources.firstOrNull?['Container'] as String?,
      ),
      subtitles: bundle,
      category:
          item.rawData['EmbyViewDownloadCategory'] == 'anime' ||
              isAnime(item.rawData) == true
          ? 'anime'
          : item.type == 'Movie'
          ? 'movie'
          : 'series',
      fresh: renew,
      pauseEvents: _pauseEvents.stream.where((id) => id == item.id).map((_) {}),
      isPaused: () => isPaused(item.id) || _wifiBlocked.containsKey(item.id),
      waitUntilResumed: () async {
        while (_paused.containsKey(item.id) ||
            _wifiBlocked.containsKey(item.id)) {
          await (_paused[item.id] ?? _wifiBlocked[item.id])!.future;
        }
      },
      waitUntilAssemblyAllowed: () async {
        while (_paused.containsKey(item.id)) {
          await _paused[item.id]!.future;
        }
      },
      refreshNetworkPolicy: () async => await refreshNetworkPolicy?.call(),
    );
  }
}

class PhoneTransferPlan {
  PhoneTransferPlan({
    required this.itemId,
    required this.mediaSourceId,
    required this.total,
    required this.segmentedTransfer,
    required this.container,
    required this.subtitles,
    required this.category,
    required this.fresh,
    required this.waitUntilResumed,
    required this.pauseEvents,
    required this.isPaused,
    this.waitUntilAssemblyAllowed,
    this.refreshNetworkPolicy,
  });
  final String itemId;
  final String mediaSourceId;
  final int total;
  final SegmentedTransfer segmentedTransfer;
  final String container;
  final DownloadSubtitleBundle subtitles;
  final String category;
  final FreshDownloadAddress fresh;
  final Future<void> Function() waitUntilResumed;
  final Stream<void> pauseEvents;
  final bool Function() isPaused;
  final Future<void> Function()? waitUntilAssemblyAllowed;
  final Future<void> Function()? refreshNetworkPolicy;
  int get sizeBytes => total + subtitles.sizeBytes;

  Map<String, dynamic> metadata(Map<String, dynamic> raw) => {
    ...raw,
    evSegmentedDownloadKey: true,
    evDownloadMediaSourceKey: mediaSourceId,
    'EmbyViewDownloadCategory': category,
    evDownloadSubtitleNoticeKey: subtitles.skippedReason,
  };

  Future<Response> transfer(
    String path,
    CancelToken cancelToken,
    bool Function() wifiOnly,
    SegmentProgress onProgress, {
    PublishDownloadFile? publish,
  }) async {
    await segmentedTransfer.transfer(
      destination: File(path),
      total: total,
      mediaSourceId: mediaSourceId,
      freshAddress: fresh,
      cancelToken: cancelToken,
      wifiOnly: wifiOnly(),
      wifiRequired: wifiOnly,
      onProgress: onProgress,
      publish: publish,
      pauseEvents: pauseEvents,
      isPaused: isPaused,
      waitUntilResumed: () => Future.any([
        waitUntilResumed(),
        cancelToken.whenCancel.then<void>((e) => throw e),
      ]),
      waitUntilAssemblyAllowed: () => Future.any([
        (waitUntilAssemblyAllowed ?? waitUntilResumed)(),
        cancelToken.whenCancel.then<void>((e) => throw e),
      ]),
      refreshNetworkPolicy: refreshNetworkPolicy,
    );
    return Response(requestOptions: RequestOptions(path: ''), statusCode: 200);
  }

  Future<void> copySubtitles(
    String path, {
    PublishDownloadFile? publish,
  }) async {
    final video = File(path);
    // The stable per-item directory belongs to this transfer; a crash could
    // have occurred after copying the sidecars but before committing the row.
    for (final subtitle in subtitles.subtitles) {
      final file = subtitle.fileFor(video);
      if (publish == null && await file.exists()) await file.delete();
    }
    await subtitles.copyBeside(video, publish: publish);
    debugPrint(
      '[EmbyView:download] NAS subtitles=${subtitles.subtitles.length} bytes=${subtitles.sizeBytes}',
    );
  }
}
