import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:playback_core/playback_core.dart';

import '../../util/download_utils.dart';
import 'scoped_offline_repository.dart';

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
  Future<void> Function()? pauseTransfer;
  Future<void> Function()? waitUntilResumed;
  Future<void> Function()? refreshNetworkPolicy;
  bool Function()? isPaused;

  @override
  void cancel([Object? reason]) {
    if (reason == 'paused') {
      if (complete) return;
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
                  _manifestTemp.hasMatch(name) ||
                  name == 'manifest.json.new')) ||
          (relative.length == depth + 1 && draftMatch.hasMatch(name))) {
        await _removeTemp(entity);
      }
    }
  }

  static Future<int> probeSize(StreamResolutionResult address) async {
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
      await response.listen((_) {}).cancel();
      if (response.statusCode != 206 || match == null) {
        throw StateError('Download source did not provide a byte range');
      }
      final size = int.parse(match.group(1)!);
      if (size <= 0) throw StateError('Empty download source');
      debugPrint('[EmbyView:download] probe content-range=bytes 0-0/$size');
      return size;
    } finally {
      http.close(force: true);
    }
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
        'Accept-Encoding': 'identity',
      },
      // Keep the native resume data while its connectivity listener catches
      // up with WorkManager. retries=0 clears that data on the first failure.
      retries: 3,
      allowPause: true,
      requiresWiFi: wifiOnly,
      metaData: job == null
          ? ''
          : jsonEncode({
              'itemId': job.itemId,
              'EmbyViewJobGeneration': job.generation,
              'EmbyViewJobServerId': job.serverId,
            }),
      updates: bgd.Updates.statusAndProgress,
      displayName: 'EmbyView · 下载片段',
    );
    if (await destination.exists()) await destination.delete();
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    bgd.TaskStatusUpdate? update;
    var active = true;
    var pauseRequested = false;
    var resuming = false;
    final resumeFailure = Completer<bgd.Batch>();
    final control = cancelToken is _SegmentCancelToken ? cancelToken : null;
    Future<void> pause() async {
      // Native completion publishes the destination before posting status.
      // Never cancel a task merely because 0.999 was its last progress event.
      if (!active || pauseRequested || destination.existsSync()) return;
      pauseRequested = true;
      try {
        if (!await downloader.pause(task)) pauseRequested = false;
      } catch (_) {
        pauseRequested = false;
      }
    }

    if (control != null) control.pauseTransfer = pause;
    Future<void> resumeWhenAllowed() async {
      if (resuming) return;
      resuming = true;
      try {
        await control?.waitUntilResumed?.call();
        if (!active || cancelToken.isCancelled) return;
        pauseRequested = false;
        if (!await downloader.resume(task))
          throw StateError('Native resume unavailable');
      } catch (error, stack) {
        if (active && !resumeFailure.isCompleted)
          resumeFailure.completeError(error, stack);
      } finally {
        resuming = false;
      }
    }

    Future<void> cancel() async {
      if (active) {
        // Best effort only; the Dart owner has already abandoned this path.
        unawaited(
          downloader.cancelTaskWithId(task.taskId).catchError((_) => false),
        );
        unawaited(
          downloader.database
              .deleteRecordWithId(task.taskId)
              .catchError((_) {}),
        );
      }
    }

    unawaited(cancelToken.whenCancel.then((_) => cancel()));
    try {
      // The one-task batch API exposes full native progress updates, unlike
      // download()'s fractional-only callback. The transfer owner can abandon
      // this isolated filename immediately if the native task never stops.
      await Future.any([
        resumeFailure.future,
        downloader.downloadBatch(
          [task],
          taskStatusCallback: (event) {
            if (event.status.isFinalState) {
              update = event;
              active = false;
              if (event.status == bgd.TaskStatus.complete &&
                  cancelToken is _SegmentCancelToken) {
                cancelToken.complete = true;
              }
            }
            if (event.status == bgd.TaskStatus.paused) {
              unawaited(resumeWhenAllowed());
            } else if (event.status == bgd.TaskStatus.waitingToRetry) {
              unawaited(() async {
                await control?.refreshNetworkPolicy?.call();
                if (control?.isPaused?.call() == true) {
                  // The plugin decrements after emitting waitingToRetry. Reset
                  // its task object after refreshing policy, so offline time
                  // cannot spend its transport retry budget either.
                  event.task.retriesRemaining = event.task.retries;
                }
              }());
            } else if (event.status == bgd.TaskStatus.running &&
                control?.isPaused?.call() == true) {
              unawaited(pause());
            }
            if (cancelToken.isCancelled && !event.status.isFinalState)
              unawaited(cancel());
          },
          taskProgressCallback: (event) {
            if (!active ||
                cancelToken.isCancelled ||
                event.progress < 0 ||
                event.progress > 1)
              return;
            final length = end - start + 1;
            final bytes = (event.progress * length).round().clamp(0, length);
            final rate = event.networkSpeed > 0
                ? (event.networkSpeed * 1000000).round()
                : null;
            onProgress(bytes, rate);
          },
        ),
      ]);
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      final result = update;
      if (result == null) throw StateError('Segment task did not complete');
      final range = result.responseHeaders?.entries
          .where((e) => e.key.toLowerCase() == 'content-range')
          .firstOrNull
          ?.value;
      final returnedRange = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
          .firstMatch(range ?? '');
      // A resumed native task appends its verified prefix, while the final
      // response describes only the suffix. The assembled part must still
      // have exactly the original range's length (checked by transfer()).
      if (result.status != bgd.TaskStatus.complete ||
          result.responseStatusCode != 206 ||
          returnedRange == null ||
          int.parse(returnedRange.group(1)!) < start ||
          int.parse(returnedRange.group(1)!) > end ||
          int.parse(returnedRange.group(2)!) != end ||
          int.parse(returnedRange.group(3)!) != total) {
        throw StateError(
          'Segment response invalid (HTTP ${result.responseStatusCode ?? 0})',
        );
      }
    } finally {
      active = false;
      if (control != null) control.pauseTransfer = null;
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
    PublishDownloadFile? publish,
  }) async {
    void checkCancel() {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    }

    checkCancel();
    final parts = partsFor(destination.path);
    await parts.create(recursive: true);
    final manifest = File(p.join(parts.path, 'manifest.json'));
    final expected = jsonEncode({
      'size': total,
      'partBytes': partBytes,
      'source': mediaSourceId,
    });
    if (await manifest.exists()) {
      if (await manifest.readAsString() != expected) {
        throw StateError('Download version changed; delete and download again');
      }
    } else {
      final draft = File('${manifest.path}.${_attemptId()}.new');
      _activeTemps.add(p.normalize(draft.path));
      try {
        await draft.writeAsString(expected, flush: true);
        checkCancel();
        draft.renameSync(manifest.path);
      } finally {
        _activeTemps.remove(p.normalize(draft.path));
        await _removeTemp(draft);
      }
    }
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
        await waitUntilResumed?.call();
        checkCancel();
        final pending = File(
          p.join(parts.path, '$start.${_attemptId()}.pending'),
        );
        final partToken = _SegmentCancelToken();
        partToken.waitUntilResumed = waitUntilResumed;
        partToken.refreshNetworkPolicy = refreshNetworkPolicy;
        partToken.isPaused = isPaused;
        unawaited(
          cancelToken.whenCancel.then((e) => partToken.cancel(e.error)),
        );
        final pauseSub = pauseEvents?.listen((_) => partToken.cancel('paused'));
        if (isPaused?.call() == true) partToken.cancel('paused');
        var started = false, settled = false;
        try {
          final address = await cancellable(freshAddress(), partToken);
          checkCancel();
          if (partToken.isCancelled) throw partToken.cancelError!;
          if (address.mediaSourceId != mediaSourceId) {
            throw StateError('Download version changed');
          }
          debugPrint(
            '[EmbyView:download] Range bytes=$start-$end attempt=$attempt',
          );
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
          if (publish == null) {
            pending.renameSync(part.path);
          } else if (!await publish(pending, part))
            throw const StaleDownloadJob();
          debugPrint('[EmbyView:download] committed bytes=$start-$end');
          onProgress(end + 1, total);
          break;
        } catch (error) {
          if (error is StaleDownloadJob) rethrow;
          checkCancel();
          // A transport error can precede connectivity_plus's event. Refresh
          // policy once before deciding whether this consumes a retry.
          if (partToken.cancelError?.error != 'paused') {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            await refreshNetworkPolicy?.call();
          }
          final paused =
              partToken.cancelError?.error == 'paused' ||
              isPaused?.call() == true;
          await _removeTemp(pending);
          debugPrint(
            '[EmbyView:download] segment failed bytes=$start-$end attempt=$attempt',
          );
          // Uncommitted bytes are lost on retry; show the durable checkpoint.
          onProgress(start, total, bytesPerSecond: 0);
          if (paused) {
            attempt--; // user action isn't a failed network attempt
            continue;
          }
          if (attempt == 3) throw StateError('下载片段失败 · 已重试三次');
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

  static Future<void> adoptCommitted(
    String oldPath,
    String newPath, {
    required int total,
    required String mediaSourceId,
    required int partBytes,
    required bool validated,
  }) async {
    if (oldPath == newPath) return;
    final old = File(oldPath), target = File(newPath);
    if (validated && old.existsSync() && old.lengthSync() == total) {
      old.renameSync(target.path);
      return;
    }
    final oldParts = partsFor(oldPath), next = partsFor(newPath);
    final manifest = File(p.join(oldParts.path, 'manifest.json'));
    final expected = jsonEncode({
      'size': total,
      'partBytes': partBytes,
      'source': mediaSourceId,
    });
    if (!manifest.existsSync() || manifest.readAsStringSync() != expected)
      return;
    next.createSync(recursive: true);
    File(p.join(next.path, 'manifest.json'))
        .writeAsStringSync(expected, flush: true);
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
