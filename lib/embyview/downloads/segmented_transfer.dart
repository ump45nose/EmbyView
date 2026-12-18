import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;
import 'package:playback_core/playback_core.dart';

import '../../util/download_utils.dart';
import '../contracts/common.dart';
import 'emby_file_version.dart';
import 'phone_recovery.dart';
import 'scoped_offline_repository.dart';
import 'transfer_failure.dart';
import 'native_transfer_receipt.dart';
import 'plugin_staging_cleanup.dart';

class StaleDownloadJob implements Exception {
  const StaleDownloadJob();
}

typedef PublishDownloadFile = Future<bool> Function(File draft, File target);

typedef FreshDownloadAddress = Future<StreamResolutionResult> Function();
typedef PartProgress = void Function(int received, int? bytesPerSecond);
typedef SegmentProgress = void Function(
  int received,
  int total, {
  int? bytesPerSecond,
});
typedef AssemblyWrite = Future<void> Function(
  RandomAccessFile output,
  List<int> bytes,
);

typedef PartDownload = Future<void> Function(
  StreamResolutionResult address,
  File destination,
  int start,
  int end,
  int total,
  CancelToken cancelToken,
  bool wifiOnly,
  PartProgress onProgress,
);

// The native completion callback precedes its database cleanup. A policy
// change during that cleanup must not turn a complete segment into a cancel.
class _SegmentCancelToken extends CancelToken {
  bool complete = false;
  SegmentProof? proof;
  Future<void> Function()? pauseTransfer;
  Future<void> Function()? waitUntilResumed;
  Future<void> Function()? refreshNetworkPolicy;
  bool Function()? isPaused;
  bool Function()? foregroundBlocked;

  @override
  void cancel([Object? reason]) {
    if (reason == 'paused') {
      if (complete) return;
      // WorkManager may reschedule an interrupted worker even if pause()
      // never acknowledged. Retire that attempt before it can bypass a failed
      // foreground start. Committed parts still belong to the queue.
      if (proof != null || foregroundBlocked?.call() == true) {
        super.cancel(reason);
        return;
      }
      if (pauseTransfer != null) {
        unawaited(pauseTransfer!());
        return;
      }
    }
    super.cancel(reason);
  }
}

/// Owns the checkpoint files, not the network engine. Each byte-range is
/// downloaded by background_downloader; only verified segments are committed.
class SegmentedTransfer {
  SegmentedTransfer({
    this.partBytes = 256 * 1024 * 1024,
    PartDownload? downloadPart,
    AssemblyWrite? writeChunk,
  }) : downloadPart = downloadPart ?? nativeDownloadPart,
       writeChunk = writeChunk ?? _writeChunk;

  final int partBytes;
  final PartDownload downloadPart;
  final AssemblyWrite writeChunk;
  static Future<void> _writeChunk(
    RandomAccessFile output,
    List<int> bytes,
  ) async {
    await output.writeFrom(bytes);
  }

  static const group = 'embyviewPhoneSegments';
  static final _nativeCallbacks =
      <
        String,
        (
          void Function(bgd.TaskStatusUpdate),
          void Function(bgd.TaskProgressUpdate),
        )
      >{};
  // Debug-only acceptance switch. The normal entry, size probe, Range
  // scheduler, native plugin and assembly all remain the production path.
  static const _injectSecondSegment403 =
      kDebugMode && bool.fromEnvironment('EMBYVIEW_W51_SEGMENT_403');
  static bool _injected403 = false;
  // A replacement session can recover while a previous Dart owner is
  // still assembling. These private paths are not plugin records.
  static final _activeTemps = <String>{};
  static bool hasActiveWriter(String path) =>
      _activeTemps.contains(p.normalize(path));

  static Directory partsFor(String path) => Directory('$path.embyview-parts');
  static String _attemptId() =>
      'evpart-${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 32)}';
  static final _attemptName = RegExp(r'^\d+\.(evpart-\d+-\d+)\.pending$');
  static final _legacyPendingName = RegExp(r'^\d+\.part\.pending$');
  static final _manifestTemp = RegExp(r'^manifest\.json\.evpart-\d+-\d+\.new$');
  static final _draftName = RegExp(r'\.assembling\.evpart-\d+-\d+$');

  static Future<T> cancellable<T>(Future<T> work, CancelToken token) =>
      Future.any<T>([work, token.whenCancel.then<T>((e) => throw e)]);

  static Future<void> _removeTemp(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Only temporary files owned by this feature under the private download
  /// root. Committed segments, manifest, video and subtitles are never swept.
  static Future<void> sweepOrphanTemps(
    Directory phoneRoot,
    Set<String> referencedPaths, {
    String? serverId,
  }) async {
    if (!await phoneRoot.exists()) return;
    final refs = referencedPaths.map(p.normalize).toSet();
    await for (final entity in phoneRoot.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          refs.contains(p.normalize(entity.path)) ||
          _activeTemps.contains(p.normalize(entity.path)))
        continue;
      final relative = p.split(p.relative(entity.path, from: phoneRoot.path));
      if (serverId != null && relative.first != Uri.encodeComponent(serverId))
        continue;
      final media = RegExp(r'^media\.(mkv|mp4|mov|avi|ts|webm|m4v)$');
      // Layout: server/item/[job-N]/media.ext[.embyview-parts]/filename.
      if (relative.length < 3) continue;
      final hasJob =
          relative.length > 3 && RegExp(r'^job-\d+$').hasMatch(relative[2]);
      final depth = hasJob ? 3 : 2;
      final name = relative.last;
      final receipt = name.indexOf('.native-state.json');
      if (receipt >= 0) {
        final owner = p.join(entity.parent.path, name.substring(0, receipt));
        if (refs.contains(p.normalize(owner)) || hasActiveWriter(owner))
          continue;
      }
      final inParts =
          relative.length == depth + 2 &&
          relative[depth].endsWith('.embyview-parts') &&
          media.hasMatch(
            relative[depth].substring(
              0,
              relative[depth].length - '.embyview-parts'.length,
            ),
          );
      final draftMatch = RegExp(
        r'^(media\.(?:mkv|mp4|mov|avi|ts|webm|m4v))\.assembling(?:\.evpart-\d+-\d+)?$',
      );
      if ((inParts &&
              (_attemptName.hasMatch(name) ||
                  _legacyPendingName.hasMatch(name) ||
                  RegExp(
                    r'^\d+\.evpart-\d+-\d+\.pending\.native-state\.json(?:\..+\.new)?$',
                  ).hasMatch(name) ||
                  _manifestTemp.hasMatch(name) ||
                  name == 'manifest.json.new')) ||
          (relative.length == depth + 1 &&
              (draftMatch.hasMatch(name) ||
                  RegExp(
                    r'^media\.[a-z0-9]+\.native-state\.json(?:\..+\.new)?$',
                  ).hasMatch(name)))) {
        await _removeTemp(entity);
      }
    }
  }

  static Future<int> probeSize(StreamResolutionResult address) async =>
      (await probe(address, null)).total;

  static Future<SegmentProof> probe(StreamResolutionResult address, EmbyFileVersion? version) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await http.getUrl(Uri.parse(address.streamUrl));
      req.followRedirects = false;
      address.requestHeaders.forEach(req.headers.set);
      req.headers.set('Range', 'bytes=0-0');
      req.headers.set('Accept-Encoding', 'identity');
      final response = await req.close().timeout(const Duration(seconds: 30));
      final range = response.headers.value('content-range');
      // Raw Dart regex uses exactly one backslash for decimal digits.
      final match = RegExp(r'^bytes 0-0/(\d+)$').firstMatch(range ?? '');
      final etag = response.headers.value('etag');
      final modified = response.headers.value('last-modified');
      final validator = phoneValidator(etag) ?? phoneValidator(modified);
      await response.listen((_) {}).cancel();
      if (response.statusCode == 200 && response.contentLength > 0) {
        return SegmentProof(response.contentLength, validator, version, ranges: false);
      }
      if (response.statusCode != 206 || match == null) {
        throw EmbyViewFailure(
          response.statusCode == 403
              ? '115 拒绝了下载请求，请稍后重试。'
              : '115 未返回有效的文件大小，请重试。',
          retryable: true,
          httpStatus: response.statusCode,
        );
      }
      final size = int.parse(match.group(1)!);
      if (size <= 0) throw const EmbyViewFailure('115 返回了空文件。');
      debugPrint('[EmbyView:download] probe content-range=bytes 0-0/$size');
      return SegmentProof(
        size,
        validator,
        version,
        etag: etag,
        lastModified: modified,
      );
    } finally {
      http.close(force: true);
    }
  }

  // A one-byte probe may omit headers that the actual ranges supply.
  // Pin each header on first sight, and compare both even when If-Range
  // already uses the stronger one.
  static SegmentProof _checkResponse(
    SegmentProof proof,
    Map<String, String> headers,
  ) {
    final tag = proof.validator;
    final oldEtag = proof.etag ?? (tag?.startsWith('"') == true ? tag : null);
    final oldDate =
        proof.lastModified ?? (tag?.startsWith('"') == false ? tag : null);
    final etag = headers['etag'] ?? oldEtag;
    final date = headers['last-modified'] ?? oldDate;
    if (oldEtag != null && oldEtag != etag ||
        oldDate != null && oldDate != date) {
      throw const RestartSegments();
    }
    if (oldEtag == etag && oldDate == date) return proof;
    return SegmentProof(
      proof.total,
      phoneValidator(etag) ?? phoneValidator(date),
      proof.version,
      etag: etag,
      lastModified: date,
    );
  }

  static Future<void> nativeDownloadPart(
    StreamResolutionResult address,
    File destination,
    int start,
    int end,
    int total,
    CancelToken cancelToken,
    bool wifiOnly,
    PartProgress onProgress,
  ) async {
    final (base, directory, filename) = await splitDownloadPath(
      destination.path,
    );
    final downloader = bgd.FileDownloader();
    HttpServer? fixture;
    var url = address.streamUrl;
    if (_injectSecondSegment403 && start > 0 && !_injected403) {
      _injected403 = true;
      fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      fixture.listen((request) async {
        debugPrint(
          '[EmbyView:download] fixture HTTP 403 range=${request.headers.value('range')}',
        );
        request.response.statusCode = 403;
        await request.response.close();
      });
      url = 'http://127.0.0.1:${fixture.port}/segment';
    }
    final job = PhoneOfflineRepository.activeJobRepository?.job;
    final proof = cancelToken is _SegmentCancelToken ? cancelToken.proof : null;
    final task = bgd.DownloadTask(
      // The plugin identity and its private output filename are one attempt.
      taskId: _attemptName.firstMatch(filename)!.group(1)!,
      url: url,
      filename: filename,
      directory: directory,
      baseDirectory: base,
      group: group,
      headers: {
        ...address.requestHeaders,
        'Range': 'bytes=$start-$end',
        'If-Range': ?proof?.validator,
        'Accept-Encoding': 'identity',
      },
      // Versioned attempts retry through the queue so the plugin cannot
      // splice an opaque staging file before we have verified the version.
      retries: proof == null ? 3 : 0,
      allowPause: proof == null,
      options: bgd.TaskOptions(onTaskFinished: recordPhoneNativeStatus),
      requiresWiFi: wifiOnly,
      metaData: jsonEncode({
        'savePath': destination.path,
        if (job != null) ...{
          'itemId': job.itemId,
          'EmbyViewJobGeneration': job.generation,
          'EmbyViewJobServerId': job.serverId,
          'EmbyViewJobUserId':
              PhoneOfflineRepository.activeJobRepository?.userId,
        },
      }),
      updates: bgd.Updates.statusAndProgress,
      displayName: 'EmbyView · 下载片段',
    );
    if (await destination.exists()) await destination.delete();
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    final done = Completer<void>();
    var active = true, pauseRequested = false, paused = false, resuming = false;
    var prefix = 0;
    Timer? poll, publicationGrace;
    DateTime? publicationObservedAt;
    Future<void> prefixUpdate = Future.value();
    StreamSubscription<FileSystemEvent>? watch;
    final control = cancelToken is _SegmentCancelToken ? cancelToken : null;
    void fail(Object error, [StackTrace? stack]) {
      if (!active) return;
      active = false;
      if (!done.isCompleted) done.completeError(error, stack);
    }

    void complete() {
      if (!active) return;
      active = false;
      if (control != null) control.complete = true;
      if (!done.isCompleted) done.complete();
    }

    void checkPublication() {
      if (!active || cancelToken.isCancelled || proof != null) return;
      try {
        // The plugin's private staging path is never considered here. The
        // destination has to contain the entire requested range, even at .999.
        if (destination.existsSync() &&
            destination.lengthSync() == end - start + 1) {
          if (publicationObservedAt == null) {
            publicationObservedAt = DateTime.now();
            publicationGrace = Timer(
              const Duration(milliseconds: 250),
              checkPublication,
            );
          } else if (DateTime.now().difference(publicationObservedAt!) >=
              const Duration(milliseconds: 250)) {
            complete();
          }
        }
      } on FileSystemException {
        /* Retry while the native move/copy finishes. */
      }
    }

    Future<void> pause() async {
      if (!active || pauseRequested || paused || destination.existsSync())
        return;
      pauseRequested = true;
      try {
        if (!await downloader.pause(task)) pauseRequested = false;
      } catch (_) {
        pauseRequested = false;
      }
    }

    Future<void> capturePrefix({bool required = false}) async {
      // This pinned plugin exposes its resume checkpoint only through its
      // database storage. Read it; never mutate plugin-owned resume state.
      // ignore: invalid_use_of_visible_for_testing_member
      final data = await downloader.database.storage.retrieveResumeData(
        task.taskId,
      );
      if (data == null) {
        if (required) throw StateError('Native resume data not yet available');
        return;
      }
      final retained = File(data.tempFilepath);
      if (data.requiredStartByte < 0 ||
          data.requiredStartByte > end - start ||
          !retained.existsSync() ||
          retained.lengthSync() != data.requiredStartByte) {
        throw const HttpException('Invalid retained segment prefix');
      }
      prefix = data.requiredStartByte;
    }

    Future<void> resumeWhenAllowed() async {
      if (resuming || !paused || !active) return;
      resuming = true;
      try {
        await control?.waitUntilResumed?.call();
        if (!active ||
            cancelToken.isCancelled ||
            control?.isPaused?.call() == true)
          return;
        // ignore: invalid_use_of_visible_for_testing_member
        if (await downloader.database.storage.retrieveResumeData(task.taskId) ==
            null)
          return;
        await capturePrefix(required: true);
        if (await downloader.resume(task)) {
          paused = false;
          pauseRequested = false;
        }
      } catch (error, stack) {
        fail(error, stack);
      } finally {
        resuming = false;
      }
    }

    if (control != null) control.pauseTransfer = pause;
    Future<void> cancel() async {
      if (!active) return;
      fail(cancelToken.cancelError!);
      unawaited(
        downloader
            .cancelTaskWithId(task.taskId)
            .catchError((_) => false)
            .whenComplete(
              () => cleanupPluginTaskStaging(
                task.taskId,
                downloader: downloader,
              ),
            ),
      );
    }

    unawaited(cancelToken.whenCancel.then((_) => cancel()));
    Future<void> handleStatus(bgd.TaskStatusUpdate event) async {
      await prefixUpdate;
      if (!active) return;
      if (event.status == bgd.TaskStatus.complete) {
        final headers = {
          for (final e
              in (event.responseHeaders ?? const <String, String>{}).entries)
            e.key.toLowerCase(): e.value,
        };
        final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
            .firstMatch(headers['content-range'] ?? '');
        final contentLength = int.tryParse(headers['content-length'] ?? '');
        final responseStart = int.tryParse(range?.group(1) ?? '');
        if (proof != null) {
          if (event.responseStatusCode != 206 || range?.group(3) != '$total') {
            fail(const RestartSegments());
            return;
          }
          control!.proof = _checkResponse(proof, headers);
        }
        if (event.responseStatusCode != 206 ||
            range == null ||
            responseStart != start + prefix ||
            int.parse(range.group(2)!) != end ||
            int.parse(range.group(3)!) != total ||
            (headers.containsKey('content-length') && contentLength == null) ||
            (contentLength != null &&
                contentLength != end - responseStart! + 1) ||
            !destination.existsSync() ||
            destination.lengthSync() != end - start + 1) {
          fail(
            const HttpException('Invalid completed segment range or length'),
          );
        } else {
          complete();
        }
      } else if (event.status.isFinalState) {
        if (proof == null && event.status == bgd.TaskStatus.canceled &&
            !cancelToken.isCancelled &&
            destination.existsSync() &&
            destination.lengthSync() == end - start + 1) {
          complete();
          return;
        }
        unawaited(
          cleanupPluginTaskStaging(task.taskId, downloader: downloader),
        );
        final exception = event.exception;
        final code = exception is bgd.TaskHttpException
            ? exception.httpResponseCode
            : event.responseStatusCode;
        if (code != null && code >= 400 ||
            event.status == bgd.TaskStatus.notFound) {
          fail(
            DioException(
              requestOptions: RequestOptions(path: ''),
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: RequestOptions(path: ''),
                statusCode: code ?? 404,
              ),
            ),
          );
        } else if (exception?.description.toLowerCase().contains('ssl') ==
                true ||
            exception?.description.toLowerCase().contains('certificate') ==
                true) {
          fail(const HandshakeException('Certificate verification failed'));
        } else if (exception is bgd.TaskConnectionException) {
          fail(const SocketException('Download connection interrupted'));
        } else if (exception is bgd.TaskFileSystemException) {
          fail(
            FileSystemException(
              exception.description,
              '',
              OSError(
                'Native download write failed',
                exception.description.toLowerCase().contains('no space')
                    ? 28
                    : 0,
              ),
            ),
          );
        } else if (event.status == bgd.TaskStatus.canceled &&
            !cancelToken.isCancelled && Platform.isAndroid) {
          // A network constraint can stop the worker before the connectivity
          // stream closes the gate. Refresh the policy before resolving again.
          fail(const SocketException('Worker interrupted'));
        } else {
          fail(
            StateError(
              exception?.description ?? 'Segment task did not complete',
            ),
          );
        }
      } else if (event.status == bgd.TaskStatus.paused) {
        paused = true;
        pauseRequested = false;
        unawaited(resumeWhenAllowed());
      } else if (event.status == bgd.TaskStatus.running) {
        paused = false;
        if (control?.isPaused?.call() == true) unawaited(pause());
      }
    }

    void status(bgd.TaskStatusUpdate event) {
      if (!active) return;
      if (event.status == bgd.TaskStatus.waitingToRetry) {
        prefixUpdate = capturePrefix().catchError((Object e, StackTrace s) {
          fail(e, s);
        });
        return;
      }
      unawaited(
        handleStatus(event).catchError((Object e, StackTrace s) {
          fail(e, s);
        }),
      );
    }

    final stopNativeStatus = listenPhoneNativeStatus(task.taskId, (event) {
      if (!active || isNativeConnectionFailure(event)) return;
      unawaited(
        handleStatus(event)
            .then((_) async {
              if (event.status != bgd.TaskStatus.complete) {
                await downloader
                    .cancelTaskWithId(task.taskId)
                    .catchError((_) => false);
              }
            })
            .catchError((Object e, StackTrace s) {
              fail(e, s);
            }),
      );
    });

    try {
      // Own the callbacks directly instead of leaving a downloadBatch future
      // and its task callbacks alive when the final channel message is lost.
      if (_nativeCallbacks.isEmpty) {
        downloader.registerCallbacks(
          group: group,
          taskStatusCallback: (e) => _nativeCallbacks[e.task.taskId]?.$1(e),
          taskProgressCallback: (e) => _nativeCallbacks[e.task.taskId]?.$2(e),
        );
      }
      _nativeCallbacks[task.taskId] = (
        status,
        (event) {
          if (!active ||
              cancelToken.isCancelled ||
              event.progress < 0 ||
              event.progress > 1)
            return;
          final length = end - start + 1;
          onProgress(
            (event.progress * length).round().clamp(0, length),
            event.networkSpeed > 0
                ? (event.networkSpeed * 1000000).round()
                : null,
          );
        },
      );
      // Polling also covers unsupported/broken filesystem watchers and retries
      // failed pause requests while the policy remains blocked.
      poll = Timer.periodic(const Duration(seconds: 2), (_) {
        try {
          final receipt = readPhoneNativeStatus(destination.path, task.taskId);
          if (receipt != null && !isNativeConnectionFailure(receipt)) {
            unawaited(
              handleStatus(receipt)
                  .then((_) async {
                    if (receipt.status != bgd.TaskStatus.complete) {
                      await downloader
                          .cancelTaskWithId(task.taskId)
                          .catchError((_) => false);
                    }
                  })
                  .catchError((Object e, StackTrace s) {
                    fail(e, s);
                  }),
            );
            return;
          }
        } on FileSystemException {
          /* Next tick retries the read. */
        }
        checkPublication();
        if (!active) return;
        if (paused) {
          unawaited(resumeWhenAllowed());
        } else if (control?.isPaused?.call() == true) {
          pauseRequested = false;
          unawaited(pause());
        }
      });
      try {
        watch = destination.parent.watch().listen(
          (_) => checkPublication(),
          onError: (Object _) {},
        );
      } on FileSystemException {
        /* Periodic reconciliation remains active. */
      }
      if (!await downloader.enqueue(task))
        throw StateError('Cannot enqueue segment');
      if (!cancelToken.isCancelled && control?.isPaused?.call() == true) {
        control!.cancel('paused');
      }
      await done.future;
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    } finally {
      stopNativeStatus();
      active = false;
      poll?.cancel();
      publicationGrace?.cancel();
      if (Platform.isAndroid && control != null && !control.complete) {
        // A WorkManager constraint stop can report "canceled" before our
        // pause arrives. The fork's ordinary cancel skips paused/retrying
        // tasks. Also retire this exact worker from WorkManager, even then.
        await downloader.cancelTaskWithId(task.taskId).catchError((_) => false);
        try {
          await const MethodChannel('com.bbflight.background_downloader')
              .invokeMethod<void>('killTaskWithId', task.taskId);
        } catch (_) {
          debugPrint('[EmbyView:download] worker cleanup unavailable');
        }
      }
      await watch?.cancel();
      _nativeCallbacks.remove(task.taskId);
      if (_nativeCallbacks.isEmpty)
        downloader.unregisterCallbacks(group: group);
      if (control != null) control.pauseTransfer = null;
      await _removeTemp(phoneNativeReceipt(destination.path));
      await fixture?.close(force: true);
      await downloader.database.deleteRecordWithId(task.taskId);
      if (cancelToken.isCancelled) await _removeTemp(destination);
    }
  }

  Future<void> transfer({
    required File destination,
    required int total,
    required String mediaSourceId,
    required FreshDownloadAddress freshAddress,
    required CancelToken cancelToken,
    required bool wifiOnly,
    required SegmentProgress onProgress,
    bool Function()? wifiRequired,
    Future<void> Function()? waitUntilResumed,
    Future<void> Function()? waitUntilAssemblyAllowed,
    Future<void> Function()? refreshNetworkPolicy,
    Stream<void>? pauseEvents,
    bool Function()? isPaused,
    bool Function()? foregroundBlocked,
    SegmentProof? proof,
    StreamResolutionResult? initialAddress,
    Future<void> Function(StreamResolutionResult, SegmentProof)? verifyResume,
    Future<void> Function()? verifyCompletion,
    PublishDownloadFile? publish,
  }) async {
    void checkCancel() {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    }

    checkCancel();
    final parts = partsFor(destination.path);
    await parts.create(recursive: true);
    final manifest = File(p.join(parts.path, 'manifest.json'));
    String snapshot() => jsonEncode({
      'size': total,
      'partBytes': partBytes,
      'source': mediaSourceId,
      ...?proof?.fields,
    });
    Future<void> saveSnapshot() async {
      final draft = File('${manifest.path}.${_attemptId()}.new');
      _activeTemps.add(p.normalize(draft.path));
      try {
        await draft.writeAsString(snapshot(), flush: true);
        checkCancel();
        draft.renameSync(manifest.path);
      } finally {
        _activeTemps.remove(p.normalize(draft.path));
        await _removeTemp(draft);
      }
    }

    if (await manifest.exists()) {
      if (await manifest.readAsString() != snapshot()) {
        if (proof != null) throw const RestartSegments();
        throw const EmbyViewFailure('下载版本或文件大小已变更，请删除任务后重新下载。');
      }
    } else {
      await saveSnapshot();
    }
    var addressForParts = initialAddress;
    var verify = false;
    for (var start = 0; start < total; start += partBytes) {
      final end = math.min(start + partBytes, total) - 1;
      final length = end - start + 1;
      final part = File(p.join(parts.path, '$start.part'));
      checkCancel();
      if (await part.exists() && await part.length() == length) {
        debugPrint('[EmbyView:download] checkpoint bytes=$start-$end');
        onProgress(end + 1, total);
        continue;
      }
      for (var attempt = 1; ; attempt++) {
        if (isPaused?.call() == true) verify = true;
        await waitUntilResumed?.call();
        checkCancel();
        final pending = File(
          p.join(parts.path, '$start.${_attemptId()}.pending'),
        );
        final partToken = _SegmentCancelToken();
        partToken.waitUntilResumed = waitUntilResumed;
        partToken.refreshNetworkPolicy = refreshNetworkPolicy;
        partToken.isPaused = isPaused;
        partToken.foregroundBlocked = foregroundBlocked;
        partToken.proof = proof;
        unawaited(
          cancelToken.whenCancel.then((e) => partToken.cancel(e.error)),
        );
        final pauseSub = pauseEvents?.listen((_) => partToken.cancel('paused'));
        if (isPaused?.call() == true) partToken.cancel('paused');
        var started = false, settled = false;
        try {
          final address = !verify && addressForParts != null
              ? addressForParts
              : await cancellable(freshAddress(), partToken);
          checkCancel();
          if (partToken.isCancelled) throw partToken.cancelError!;
          if (address.mediaSourceId != mediaSourceId) {
            throw const EmbyViewFailure('下载地址与所选版本不符，已停止下载。');
          }
          debugPrint(
            '[EmbyView:download] Range bytes=$start-$end attempt=$attempt',
          );
          if (verify && verifyResume != null && proof != null) {
            await cancellable(verifyResume(address, proof), partToken);
          }
          if (proof != null) addressForParts = address;
          verify = false;
          var lastLog = start;
          _activeTemps.add(p.normalize(pending.path));
          started = true;
          final work = Future<void>.sync(
            () => downloadPart(
              address,
              pending,
              start,
              end,
              total,
              partToken,
              wifiRequired?.call() ?? wifiOnly,
              (received, rate) {
                if (partToken.isCancelled) return;
                final completed = start + received.clamp(0, length);
                onProgress(completed, total, bytesPerSecond: rate);
                if (completed - lastLog >= 16 * 1024 * 1024) {
                  debugPrint(
                    '[EmbyView:download] progress bytes=$completed/$total speed=${rate ?? 0}',
                  );
                  lastLog = completed;
                }
              },
            ),
          );
          // A late native completion owns only its private attempt file.
          unawaited(
            work.then<void>(
              (_) async {
                settled = true;
                partToken.complete = true;
                if (partToken.isCancelled) {
                  _activeTemps.remove(p.normalize(pending.path));
                  await _removeTemp(pending);
                }
              },
              onError: (Object _, StackTrace __) async {
                settled = true;
                _activeTemps.remove(p.normalize(pending.path));
                await _removeTemp(pending);
              },
            ),
          );
          await cancellable(work, partToken);
          if (!await pending.exists() || await pending.length() != length) {
            throw StateError('Segment size mismatch');
          }
          checkCancel();
          if (partToken.isCancelled) throw partToken.cancelError!;
          if (proof != partToken.proof) {
            proof = partToken.proof;
            await saveSnapshot();
            checkCancel();
          }
          if (publish == null) {
            pending.renameSync(part.path);
          } else if (!await publish(pending, part))
            throw const StaleDownloadJob();
          debugPrint('[EmbyView:download] committed bytes=$start-$end');
          onProgress(end + 1, total);
          break;
        } catch (error) {
          if (error is StaleDownloadJob || error is RestartSegments ||
              error is DownloadVersionUnavailable) {
            rethrow;
          }
          checkCancel();
          verify = true;
          final connection = isTransferConnectionFailure(error);
          final policyPause =
              error is DioException &&
              error.type == DioExceptionType.cancel &&
              partToken.cancelError?.error == 'paused';
          await _removeTemp(pending);
          onProgress(start, total, bytesPerSecond: 0);
          if (!started && error is EmbyViewFailure &&
              error.retryable && error.httpStatus == null) {
            // A stale "connected" snapshot can race address resolution.
            await refreshNetworkPolicy?.call();
            if (isPaused?.call() == true) {
              attempt--;
              continue;
            }
            if (attempt < 3) {
              await cancellable(
                Future<void>.delayed(const Duration(seconds: 2)),
                cancelToken,
              );
              continue;
            }
          }
          // Known content/storage/TLS failures win over a simultaneous network
          // change. Do not disguise them as a policy pause.
          if (!connection && !policyPause) {
            if (isPaused?.call() == true ||
                error is EmbyViewFailure && !error.retryable ||
                error is FileSystemException ||
                error is HandshakeException ||
                error is DioException && error.response?.statusCode != 403 ||
                attempt == 3)
              rethrow;
            continue;
          }
          await refreshNetworkPolicy?.call();
          if (!policyPause && isPaused?.call() != true) {
            // Association with a Wi-Fi AP does not prove reachability.
            await cancellable(
              Future<void>.delayed(const Duration(seconds: 2)),
              cancelToken,
            );
          }
          attempt--; // Neither policy pauses nor outages spend retry attempts.
        } finally {
          if (!started || settled)
            _activeTemps.remove(p.normalize(pending.path));
          await pauseSub?.cancel();
        }
      }
    }
    checkCancel();
    // Write a separate, uncommitted draft. A kill cannot leave a partial
    // file masquerading as the finished media, and a full disk preserves
    // every completed part for a later retry.
    final draft = File('${destination.path}.assembling.${_attemptId()}');
    _activeTemps.add(p.normalize(draft.path));
    RandomAccessFile? output;
    try {
      output = await draft.open(mode: FileMode.write);
      for (var start = 0; start < total; start += partBytes) {
        await for (final chunk in File(
          p.join(parts.path, '$start.part'),
        ).openRead()) {
          await (waitUntilAssemblyAllowed ?? waitUntilResumed)?.call();
          checkCancel();
          await writeChunk(output, chunk);
        }
      }
      await (waitUntilAssemblyAllowed ?? waitUntilResumed)?.call();
      checkCancel();
      await output.flush();
      await output.close();
      output = null;
      if (await draft.length() != total)
        throw StateError('Download size mismatch');
      await (waitUntilAssemblyAllowed ?? waitUntilResumed)?.call();
      checkCancel();
      // Check only once after assembly, while the file is still private.
      await verifyCompletion?.call();
      checkCancel();
      if (publish == null) {
        draft.renameSync(destination.path);
      } else if (!await publish(draft, destination))
        throw const StaleDownloadJob();
    } catch (_) {
      try {
        await output?.close();
      } catch (_) {}
      if (await draft.exists()) await draft.delete();
      rethrow;
    } finally {
      _activeTemps.remove(p.normalize(draft.path));
    }
    debugPrint(
      '[EmbyView:download] assembled bytes=${await destination.length()} expected=$total',
    );
    // Keep checkpoints until the caller commits the offline row.
  }

  static File assemblyDraft(String path) => File('$path.assembling');

  /// Reclaim abandoned assembly bytes before asking the device about free
  /// space. A final file is retained only if the caller has a validated row.
  static Future<void> cleanupUncommittedAssembly(
    String path, {
    required bool validated,
  }) async {
    final draft = assemblyDraft(path);
    if (await draft.exists()) await draft.delete();
    final target = File(path);
    if (await target.parent.exists()) {
      await for (final entity in target.parent.list(followLinks: false)) {
        if (entity is File &&
            entity.path.startsWith('$path.assembling.') &&
            _draftName.hasMatch(p.basename(entity.path))) {
          await _removeTemp(entity);
        }
      }
    }
    if (!validated && await target.exists()) await target.delete();
  }

  static bool compatible(String path, SegmentProof? proof, String id, int partBytes) {
    if (proof == null) return true;
    try {
      final old = jsonDecode(File(p.join(partsFor(path).path, 'manifest.json')).readAsStringSync());
      return old is Map && old['source'] == id && old['partBytes'] == partBytes && proof.accepts(old);
    } on FormatException {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  static Future<void> adoptCommitted(
    String oldPath,
    String newPath, {
    required int total,
    required String mediaSourceId,
    required int partBytes,
    required bool validated,
    SegmentProof? proof,
  }) async {
    if (oldPath == newPath) return;
    final old = File(oldPath), target = File(newPath);
    if (proof != null && proof.ranges && File('$oldPath.partial').existsSync()) {
      adoptPhonePartial(oldPath, newPath, expectedSize: total, version: proof.version);
      if (File('$newPath.partial').existsSync()) return;
    }
    final oldParts = partsFor(oldPath), next = partsFor(newPath);
    final manifest = File(p.join(oldParts.path, 'manifest.json'));
    final expected = jsonEncode({
      'size': total,
      'partBytes': partBytes,
      'source': mediaSourceId,
      ...?proof?.fields,
    });
    if (!compatible(oldPath, proof, mediaSourceId, partBytes) ||
        !manifest.existsSync() ||
        (proof == null && manifest.readAsStringSync() != expected)) return;
    next.createSync(recursive: true);
    File(p.join(next.path, 'manifest.json'))
        .writeAsStringSync(expected, flush: true);
    if (validated && proof != null && old.existsSync() && old.lengthSync() == total) {
      old.renameSync(target.path);
      return;
    }
    for (var start = 0; start < total; start += partBytes) {
      final part = File(p.join(oldParts.path, '$start.part'));
      final length = math.min(partBytes, total - start);
      if (part.existsSync() && part.lengthSync() == length) {
        part.renameSync(p.join(next.path, '$start.part'));
      }
    }
  }

  static Future<int> committedBytes(String path) async {
    final parts = partsFor(path);
    if (!await parts.exists()) return 0;
    var bytes = 0;
    await for (final file in parts.list()) {
      if (file is File && file.path.endsWith('.part'))
        bytes += await file.length();
    }
    return bytes;
  }

  static Future<void> discard(String path) async {
    final parts = partsFor(path);
    if (await parts.exists()) await parts.delete(recursive: true);
    final draft = assemblyDraft(path);
    if (await draft.exists()) await draft.delete();
  }
}
