import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:playback_core/playback_core.dart' show StreamResolutionResult;

import '../../data/models/aggregated_item.dart';
import '../../data/services/legacy_download_engine.dart';
import '../contracts/common.dart';
import '../subtitles/store/subtitle_media.dart';
import '../subtitles/subtitle_service.dart';
import 'download_source.dart';
import 'download_subtitles.dart';
import 'emby_file_version.dart';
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
  final _foregroundBlocked = <String, Completer<void>>{};

  void setForegroundBlocked(String id, bool blocked) {
    if (!blocked) {
      _foregroundBlocked.remove(id)?.complete();
    } else if (!_foregroundBlocked.containsKey(id)) {
      _foregroundBlocked[id] = Completer<void>();
      _pauseEvents.add(id);
    }
  }

  Future<void> _wait(String id, {bool network = true}) async {
    while (true) {
      final gate =
          _paused[id] ??
          _foregroundBlocked[id] ??
          (network ? _wifiBlocked[id] : null);
      if (gate == null) return;
      await gate.future;
    }
  }

  final _wifiPolicy = <String, bool>{};

  /// Network policy never clears a manual pause or a foreground hold.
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
      isPaused(id) ||
      _foregroundBlocked.containsKey(id) ||
      _wifiBlocked.containsKey(id);
  // Unlike a user pause, a failed version check relinquishes the worker.
  final _waitingForVersion = <String>{};
  void waitForVersion(String id) => _waitingForVersion.add(id);
  void networkRestored() => _waitingForVersion.clear();
  bool isPaused(String id) =>
      _paused.containsKey(id) || _waitingForVersion.contains(id);
  void pause(String id) {
    _paused.putIfAbsent(id, Completer<void>.new);
    _pauseEvents.add(id);
  }

  void resume(String id) {
    _waitingForVersion.remove(id);
    _paused.remove(id)?.complete();
  }

  void dispose() {
    resolver.dispose();
    unawaited(_pauseEvents.close());
  }

  Future<void> waitForNetwork(String id, CancelToken token) =>
      Future.any([_wait(id), token.whenCancel.then<void>((e) => throw e)]);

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
    final version = EmbyFileVersion.read(item.rawData, address.mediaSourceId);
    var initialAddress = address;
    SegmentProof probe;
    try {
      probe = await SegmentedTransfer.probe(address, version);
    } on EmbyViewFailure catch (error) {
      if (error.httpStatus != 403) rethrow;
      initialAddress = await renew();
      probe = await SegmentedTransfer.probe(initialAddress, version);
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
      total: probe.total,
      probe: probe,
      initialAddress: initialAddress,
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
      isPaused: () => isTransferPaused(item.id),
      foregroundBlocked: () => _foregroundBlocked.containsKey(item.id),
      waitUntilResumed: () => _wait(item.id),
      waitUntilAssemblyAllowed: () => _wait(item.id, network: false),
      refreshNetworkPolicy: () async => await refreshNetworkPolicy?.call(),
    );
  }
}

class PhoneTransferPlan {
  PhoneTransferPlan({
    required this.itemId,
    required this.mediaSourceId,
    required this.total,
    this.probe,
    this.initialAddress,
    required this.segmentedTransfer,
    required this.container,
    required this.subtitles,
    required this.category,
    required this.fresh,
    required this.waitUntilResumed,
    required this.pauseEvents,
    required this.isPaused,
    this.foregroundBlocked,
    this.waitUntilAssemblyAllowed,
    this.refreshNetworkPolicy,
  });
  final String itemId;
  final String mediaSourceId;
  int total;
  SegmentProof? probe;
  final StreamResolutionResult? initialAddress;
  ReadEmbyVersion? readVersion;
  SegmentProof? get proof => readVersion == null ? null : probe;

  bool canAdopt(String path) => SegmentedTransfer.compatible(
    path,
    proof,
    mediaSourceId,
    segmentedTransfer.partBytes,
  );
  final SegmentedTransfer segmentedTransfer;
  final String container;
  final DownloadSubtitleBundle subtitles;
  final String category;
  final FreshDownloadAddress fresh;
  final Future<void> Function() waitUntilResumed;
  final Stream<void> pauseEvents;
  final bool Function() isPaused;
  final bool Function()? foregroundBlocked;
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
    // Each attempt owns a private directory. Only previously checked, complete
    // parts can cross attempts. Never resume the plugin's opaque temp file.
    var reset = false;
    var address = proof == null ? null : initialAddress;
    Future<EmbyFileVersion> currentVersion() async {
      final current = await queryDownloadVersion(readVersion!, cancelToken);
      if (current == null || current.source != mediaSourceId) {
        throw const RestartSegments();
      }
      return current;
    }

    while (true) {
      await Future.any([
        waitUntilResumed(),
        cancelToken.whenCancel.then<void>((e) => throw e),
      ]);
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      // A source which initially ignored Range may now support resuming
      // its whole-file draft. The fresh probe validated its actual length.
      if (proof?.ranges == false || File('$path.partial').existsSync()) {
        final address = await fresh();
        return LegacyDownloadEngine().downloadResumable(
          address.streamUrl,
          path,
          options: Options(headers: address.requestHeaders),
          cancelToken: cancelToken,
          expectedBytes: total,
          readVersion: readVersion,
          refreshRequest: () async {
            final next = await fresh();
            return (url: next.streamUrl, headers: next.requestHeaders);
          },
          pauseEvents: pauseEvents,
          isPaused: isPaused,
          waitUntilResumed: waitUntilResumed,
          refreshNetworkPolicy: refreshNetworkPolicy,
          onReceiveProgress: (got, size) => onProgress(got, size),
        );
      }
      try {
        await segmentedTransfer.transfer(
          destination: File(path),
          total: total,
          mediaSourceId: mediaSourceId,
          proof: proof,
          freshAddress: fresh,
          initialAddress: address,
          verifyResume: proof == null
              ? null
              : (renewed, snapshot) async {
                  final current = await currentVersion();
                  final checked = await SegmentedTransfer.probe(
                    renewed,
                    current,
                  );
                  if (!checked.accepts({'size': total, ...snapshot.fields})) {
                    throw RestartSegments(current);
                  }
                },
          verifyCompletion: proof == null
              ? null
              : () async {
                  await SegmentedTransfer.cancellable(
                    waitUntilResumed(),
                    cancelToken,
                  );
                  final current = await currentVersion();
                  if (!proof!.matchesVersion(current)) {
                    throw RestartSegments(current);
                  }
                },
          cancelToken: cancelToken,
          wifiOnly: wifiOnly(),
          wifiRequired: wifiOnly,
          onProgress: onProgress,
          publish: publish,
          pauseEvents: pauseEvents,
          isPaused: isPaused,
          foregroundBlocked: foregroundBlocked,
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
        return Response(
          requestOptions: RequestOptions(path: ''),
          statusCode: 200,
        );
      } on RestartSegments catch (change) {
        await SegmentedTransfer.discard(path);
        if (reset || cancelToken.isCancelled) rethrow;
        reset = true;
        await SegmentedTransfer.cancellable(waitUntilResumed(), cancelToken);
        final version = change.replacement ?? await currentVersion();
        address = await fresh();
        probe = await SegmentedTransfer.probe(address, version);
        total = probe!.total;
        onProgress(0, total);
      }
    }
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
