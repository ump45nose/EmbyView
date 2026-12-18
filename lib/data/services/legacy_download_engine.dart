import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart';

import '../../embyview/downloads/emby_file_version.dart';
import '../../embyview/downloads/phone_recovery.dart';
import '../../embyview/downloads/transfer_failure.dart';
import '../../embyview/downloads/verified_publication.dart';

class _RestartOriginal { const _RestartOriginal(); }

Future<void> _downloadIsolateMain(Map<String, Object?> args) async {
  final sendPort = args['sendPort'] as SendPort;
  final url = args['url'] as String;
  final savePath = args['savePath'] as String;
  final headers = (args['headers'] as Map).cast<String, String>();
  final allowSelfSigned = args['allowSelfSigned'] == true;
  final clientCertificate =
      args['clientCertificate'] as ClientCertificateMaterial?;

  final cancelPort = ReceivePort();
  sendPort.send(<String, Object?>{'t': 'r', 'cp': cancelPort.sendPort});

  HttpClient? client;
  RandomAccessFile? raf;
  var cancelled = false;
  final buf = BytesBuilder(copy: false);
  cancelPort.listen((_) {
    cancelled = true;
    // Immediate abort is needed for phone policy pauses; preserve the legacy
    // desktop/TV cancellation path used by the hang guard.
    if (args['resume'] == true) client?.close(force: true);
  });
  try {
    client = HttpClient();
    // The isolate gets its own globals, so the preference has to travel with
    // the arguments rather than being read here. The download URL is the
    // server's own, so its host is the one the setting reaches.
    final serverHost = Uri.parse(url).host;
    client.badCertificateCallback = (_, host, _) =>
        allowSelfSigned && host == serverHost;
    client.idleTimeout = const Duration(seconds: 120);
    if (clientCertificate != null) {
      // The connection factory reads these, and they start out empty in a new
      // isolate.
      gAllowSelfSignedCertificates = allowSelfSigned;
      gIsOwnServerHost = (host) => host == serverHost;
      setClientCertificates([clientCertificate]);
      applyClientCertificates(client);
    }

    final request = await client.getUrl(Uri.parse(url));
    headers.forEach(
      (k, v) => request.headers.set(k, v, preserveHeaderCase: true),
    );
    final resumable = args['resume'] == true;
    final file = File(savePath);
    final version = args['version'] as EmbyFileVersion?;
    final saved = resumable ? phoneCheckpoint(file, version: version) : null;
    var offset = saved?.bytes ?? 0;
    final checkpoint = File('$savePath.resume.json');
    if (saved != null) {
      request.headers.set('Range', 'bytes=$offset-');
      if (saved.validator case final validator?) {
        request.headers.set('If-Range', validator);
      }
    }
    request.headers.set('accept-encoding', 'identity');

    final response = await request.close();
    final statusCode = response.statusCode;

    // A failed Emby-only range proof must never append to the old draft.
    // A 200 already contains the complete replacement and is opened truncated.
    if (saved != null && saved.validator == null && statusCode != 200 &&
        (statusCode != 206 ||
         response.headers.value('content-range') !=
             'bytes $offset-${saved.total - 1}/${saved.total}')) {
      client.close(force: true);
      cancelPort.close();
      await checkpoint.delete();
      await file.delete();
      sendPort.send(<String, Object?>{'t': 'restart'});
      return;
    }
    if (statusCode < 200 || statusCode >= 300) {
      await response.drain<void>().catchError((_) {});
      client.close();
      cancelPort.close();
      sendPort.send(<String, Object?>{'t': 'e', 'sc': statusCode});
      return;
    }

    int? rangeTotal;
    if (resumable && statusCode == 206) {
      final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
          .firstMatch(response.headers.value('content-range') ?? '');
      final start = int.tryParse(match?.group(1) ?? '');
      final end = int.tryParse(match?.group(2) ?? '');
      rangeTotal = int.tryParse(match?.group(3) ?? '');
      final savedTotal = saved?.total;
      final returned = response.headers.value(
        saved?.validator?.startsWith('"') == true ? 'etag' : 'last-modified');
      if (saved?.validator != null && returned != null && returned != saved!.validator) {
        throw const HttpException('Resume validator mismatch');
      }
      if (start != offset ||
          end == null ||
          rangeTotal == null ||
          end != rangeTotal - 1 ||
          end < offset ||
          (savedTotal is int && savedTotal > 0 && savedTotal != rangeTotal) ||
          (response.contentLength >= 0 &&
              response.contentLength != end - offset + 1)) {
        throw const HttpException('Invalid resume byte range');
      }
    } else {
      offset = 0; // A server without Range support must restart the file.
    }
    final contentLength =
        rangeTotal ??
        (response.contentLength < 0 ? -1 : offset + response.contentLength);
    final contentType = response.headers.value('content-type') ?? '';
    sendPort.send(<String, Object?>{
      't': 'h',
      'sc': statusCode,
      'cl': contentLength,
      'ct': contentType,
    });

    // Invalidate old bytes before publishing a replacement validator.
    raf = await file.open(mode: offset > 0 ? FileMode.append : FileMode.write);
    if (offset > 0) {
      final length = await raf.length();
      if (length < offset) throw const HttpException('Resume draft shortened');
      if (length > offset) await raf.truncate(offset);
      await raf.setPosition(offset);
    }
    if (resumable) {
      final validator = offset > 0 ? saved!.validator :
          phoneValidator(response.headers.value('etag')) ??
          phoneValidator(response.headers.value('last-modified'));
      await checkpoint.writeAsString(
        jsonEncode({'validator': validator, 'total': contentLength,
          if (version != null) 'emby': version.checkpoint(contentLength)}),
        flush: true,
      );
    }
    var received = offset;
    sendPort.send(<String, Object?>{
      't': 'p',
      'r': received,
      'l': contentLength,
    });
    const flushAt = 32 * 1024 * 1024;
    var lastPct = -1;
    var lastReportedBytes = 0;
    const bytesReportInterval = 1024 * 1024; // 1 MB for chunked streams

    await for (final chunk in response) {
      if (cancelled) break;
      buf.add(chunk);
      received += chunk.length;
      if (buf.length >= flushAt) await raf.writeFrom(buf.takeBytes());

      if (contentLength > 0) {
        final pct = received * 100 ~/ contentLength;
        if (pct != lastPct) {
          lastPct = pct;
          sendPort.send(<String, Object?>{
            't': 'p',
            'r': received,
            'l': contentLength,
          });
        }
      } else if (received - lastReportedBytes >= bytesReportInterval) {
        lastReportedBytes = received;
        sendPort.send(<String, Object?>{
          't': 'p',
          'r': received,
          'l': contentLength,
        });
      }
    }

    if (buf.length > 0) await raf.writeFrom(buf.takeBytes());
    await raf.flush();
    if (!cancelled &&
        contentLength > 0 &&
        (received != contentLength || await raf.length() != contentLength)) {
      throw const HttpException('Incomplete download body');
    }
    await raf.close();
    raf = null;
    client.close();
    client = null;
    cancelPort.close();
    sendPort.send(<String, Object?>{'t': cancelled ? 'c' : 'd', 'r': received});
  } catch (e) {
    Object failure = e;
    // A policy pause must flush bytes already received before handing the
    // checkpoint to the next Range request.
    if (raf != null && buf.length > 0) {
      try {
        await raf.writeFrom(buf.takeBytes());
        await raf.flush();
      } catch (writeError) {
        failure = writeError;
      }
    }
    await raf?.close().catchError((_) {});
    client?.close(force: true);
    cancelPort.close();
    final interrupted =
        cancelled &&
        (isTransferConnectionFailure(failure) ||
            failure is StateError && failure.toString().contains('HttpClient'));
    sendPort.send(<String, Object?>{
      't': args['resume'] == true
          ? (interrupted ? 'c' : 'e')
          : (cancelled ? 'c' : 'e'),
      'msg': failure.toString(),
      if (args['resume'] == true)
        'kind': failure is HandshakeException
            ? 'tls'
            : failure is FileSystemException
            ? 'disk'
            : isTransferConnectionFailure(failure)
            ? 'connection'
            : 'integrity',
      if (failure is FileSystemException) 'errno': failure.osError?.errorCode,
    });
  }
}

/// The original in-process media download engine: a dedicated Dart Isolate
/// driving `dart:io` HttpClient with buffered file writes.
///
/// Media downloads normally run through the native background_downloader
/// plugin. This engine is the fallback for servers whose TLS certificate the
/// native engine rejects, which it can accept when the user has allowed self
/// signed certificates, and for tasks the native queue never starts.
class LegacyDownloadEngine {
  /// Cancel reason used when the hang guard force-finalizes a download whose
  /// HTTP connection stayed open after all expected bytes arrived.
  static const String guardCancelReason = 'download_guard_timeout';

  /// Downloads [url] to [savePath] using a dedicated Dart Isolate.
  Future<Response> _bufferedDownloadToFile(
    String url,
    String savePath, {
    required Options options,
    required CancelToken cancelToken,
    required void Function(int, int) onReceiveProgress,
    ClientCertificateMaterial? clientCertificate,
    bool resume = false,
    EmbyFileVersion? version,
  }) async {
    final fromIsolate = ReceivePort();

    await Isolate.spawn<Map<String, Object?>>(_downloadIsolateMain, {
      'sendPort': fromIsolate.sendPort,
      'url': url,
      'savePath': savePath,
      'headers': Map<String, String>.from(
        (options.headers ?? <String, dynamic>{}).map(
          (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
        ),
      ),
      'allowSelfSigned': gAllowSelfSignedCertificates,
      'clientCertificate': clientCertificate,
      'resume': resume,
      'version': version,
    });

    SendPort? toIsolate;
    var responseStatus = 200;
    var responseContentLength = -1;
    var responseContentType = '';
    final done = Completer<void>();

    cancelToken.whenCancel.then((_) => toIsolate?.send(null)).ignore();

    fromIsolate.listen((dynamic raw) {
      if (done.isCompleted) return;
      final msg = raw as Map<String, Object?>;
      switch (msg['t'] as String) {
        case 'r':
          toIsolate = msg['cp'] as SendPort;
          if (cancelToken.isCancelled) toIsolate!.send(null);
          break;
        case 'h':
          responseStatus = msg['sc'] as int;
          responseContentLength = msg['cl'] as int;
          responseContentType = msg['ct'] as String? ?? '';
          break;
        case 'p':
          onReceiveProgress(msg['r'] as int, msg['l'] as int);
          break;
        case 'restart':
          fromIsolate.close();
          done.completeError(const _RestartOriginal());
          break;
        case 'd':
          if (resume && responseContentLength < 0) {
            responseContentLength = msg['r'] as int;
          }
          fromIsolate.close();
          done.complete();
          break;
        case 'c':
          fromIsolate.close();
          done.completeError(
            cancelToken.cancelError ??
                DioException(
                  type: DioExceptionType.cancel,
                  requestOptions: RequestOptions(path: url),
                ),
          );
          break;
        case 'e':
          fromIsolate.close();
          final sc = msg['sc'] as int?;
          done.completeError(
            DioException(
              type: sc != null
                  ? DioExceptionType.badResponse
                  : msg['kind'] == 'tls'
                  ? DioExceptionType.badCertificate
                  : msg['kind'] == 'connection'
                  ? DioExceptionType.connectionError
                  : DioExceptionType.unknown,
              requestOptions: RequestOptions(path: url),
              message: msg['msg'] as String?,
              error: msg['kind'] == 'disk'
                  ? FileSystemException(
                      'Download write failed',
                      '',
                      OSError(
                        'Download write failed',
                        msg['errno'] as int? ?? 0,
                      ),
                    )
                  : null,
              response: sc != null
                  ? Response(
                      requestOptions: RequestOptions(path: url),
                      statusCode: sc,
                    )
                  : null,
            ),
          );
          break;
      }
    });

    await done.future;

    final responseHeaders = Headers();
    if (responseContentLength >= 0) {
      responseHeaders.set('content-length', responseContentLength.toString());
    }
    if (responseContentType.isNotEmpty) {
      responseHeaders.set('content-type', responseContentType);
    }
    return Response(
      requestOptions: RequestOptions(path: url, method: 'GET'),
      statusCode: responseStatus,
      headers: responseHeaders,
    );
  }

  /// Phone fallback: preserve the file across network pauses and resume with
  /// a validated Range response. Explicit owner cancellation still exits.
  Future<Response> downloadResumable(
    String url,
    String savePath, {
    required Options options,
    required CancelToken cancelToken,
    required void Function(int, int) onReceiveProgress,
    required Stream<void> pauseEvents,
    required bool Function() isPaused,
    required Future<void> Function() waitUntilResumed,
    int? expectedBytes,
    Future<void> Function()? refreshNetworkPolicy,
    ClientCertificateMaterial? clientCertificate,
    ReadEmbyVersion? readVersion,
    Future<({String url, Map<String, String> headers})> Function()? refreshRequest,
  }) async {
    // A native worker abandoned by the start watchdog can finish late. It
    // writes the final path; the fallback must never truncate that file.
    final draft = File('$savePath.partial');
    final target = File(savePath);
    final checkpoint = File('${draft.path}.resume.json');
    var retry = false;
    final published = Completer<void>();
    StreamSubscription<FileSystemEvent>? publicationWatch;
    try {
      publicationWatch = target.parent.watch().listen((_) {
        if (!published.isCompleted && target.existsSync()) published.complete();
      }, onError: (Object _) {});
    } on FileSystemException {}
    Future<Response> completed(Response? response, {EmbyFileVersion? version}) async {
      // The preflight estimate can belong to the old version, or the .strm
      // pointer. For a fresh Emby snapshot, use the verified HTTP body size.
      final length =
          (version == null ? expectedBytes : null) ??
          int.tryParse(response?.headers.value('content-length') ?? '') ??
          (checkpoint.existsSync()
              ? (jsonDecode(checkpoint.readAsStringSync()) as Map)['total']
                    as int?
              : null);
      // Never bless an unknown-size native output just because it exists.
      if (length == null || length <= 0) {
        throw const HttpException('Unknown completed download length');
      }
      var nativeWon = target.existsSync();
      if (nativeWon) {
        if (target.lengthSync() != length)
          throw const HttpException('Existing download length mismatch');
      } else {
        nativeWon = !publishVerifiedDownload(draft, target, length);
      }
      if (draft.existsSync()) draft.deleteSync();
      if (await checkpoint.exists()) await checkpoint.delete();
      final size = await target.length();
      onReceiveProgress(size, size);
      return nativeWon || response == null
          ? Response(requestOptions: RequestOptions(path: ''), statusCode: 200)
          : response;
    }

    try {
      while (true) {
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        if (target.existsSync()) return await completed(null);
        await Future.any([
          waitUntilResumed(),
          published.future,
          cancelToken.whenCancel.then<void>((e) => throw e),
        ]);
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        if (target.existsSync()) return await completed(null);
        final attempt = CancelToken();
        var received = 0, total = 0;
        void pause() {
          if (total > 0 && received >= total) return;
          attempt.cancel('paused');
        }

        final subscription = pauseEvents.listen((_) => pause());
        unawaited(cancelToken.whenCancel.then((e) => attempt.cancel(e.error)));
        unawaited(
          published.future.then((_) => attempt.cancel('native_complete')),
        );
        if (isPaused()) pause();
        try {
          final version = readVersion == null
              ? null
              : await queryDownloadVersion(readVersion, attempt);
          final replacement = retry ? await refreshRequest?.call() : null;
          retry = true;
          if (attempt.isCancelled) throw attempt.cancelError!;
          final response = await _bufferedDownloadToFile(
            replacement?.url ?? url,
            draft.path,
            options: replacement == null ? options : options.copyWith(headers: replacement.headers),
            cancelToken: attempt,
            resume: true,
            version: version,
            clientCertificate: clientCertificate,
            onReceiveProgress: (got, expected) {
              received = got;
              total = expected;
              onReceiveProgress(got, expected);
            },
          );
          return await completed(response, version: version);
        } on _RestartOriginal {
          continue;
        } catch (error) {
          if (cancelToken.isCancelled) throw cancelToken.cancelError!;
          if (target.existsSync()) return await completed(null);
          final connection = isTransferConnectionFailure(error);
          final policyPause =
              error is DioException &&
              error.type == DioExceptionType.cancel &&
              attempt.cancelError?.error == 'paused';
          if (!connection && !policyPause) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          await refreshNetworkPolicy?.call();
          if (policyPause || isPaused()) continue;
          // Wi-Fi association does not prove Internet reachability. Connection
          // outages wait and retry without spending a content-error budget.
          await Future.any([
            Future<void>.delayed(const Duration(seconds: 2)),
            cancelToken.whenCancel.then<void>((e) => throw e),
          ]);
        } finally {
          await subscription.cancel();
        }
      }
    } finally {
      await publicationWatch?.cancel();
    }
  }

  /// Wraps [_bufferedDownloadToFile] so that once all expected bytes have been
  /// received the future resolves after a short grace period, even if the HTTP
  /// connection hangs open (common behind reverse proxies / keep-alive).
  Future<Response> downloadWithHangGuard(
    String url,
    String savePath, {
    required Options options,
    required CancelToken cancelToken,
    required int estimatedSize,
    required void Function(int, int) onReceiveProgress,
    ClientCertificateMaterial? clientCertificate,
  }) async {
    final bytesComplete = Completer<void>();
    Timer? estimatedCompletionTimer;
    Timer? stallTimer;
    var lastReceived = 0;
    var lastTotal = -1;
    void markBytesCompleteIfPending() {
      if (!bytesComplete.isCompleted) {
        bytesComplete.complete();
      }
    }

    void armEstimatedCompletionTimer() {
      estimatedCompletionTimer?.cancel();
      estimatedCompletionTimer = Timer(
        const Duration(seconds: 5),
        markBytesCompleteIfPending,
      );
    }

    void armStallTimer() {
      stallTimer?.cancel();
      final socketTimeout = const Duration(seconds: 45);
      stallTimer = Timer(socketTimeout, () {
        if (lastReceived > 0 && !bytesComplete.isCompleted) {
          markBytesCompleteIfPending();
        }
      });
    }

    final downloadFuture = _bufferedDownloadToFile(
      url,
      savePath,
      options: options,
      cancelToken: cancelToken,
      clientCertificate: clientCertificate,
      onReceiveProgress: (received, total) {
        lastReceived = received;
        lastTotal = total;
        onReceiveProgress(received, total);
        if (total > 0 && received >= total && !bytesComplete.isCompleted) {
          markBytesCompleteIfPending();
          return;
        }

        if (total <= 0 && estimatedSize > 0 && received >= estimatedSize) {
          armEstimatedCompletionTimer();
        } else {
          estimatedCompletionTimer?.cancel();
        }

        if (total <= 0 && received > 0) {
          armStallTimer();
        }
      },
    );

    final completion = Completer<Response>();

    void completeIfPending(Response value) {
      if (!completion.isCompleted) {
        completion.complete(value);
      }
    }

    void completeErrorIfPending(Object error, [StackTrace? stackTrace]) {
      if (!completion.isCompleted) {
        completion.completeError(error, stackTrace);
      }
    }

    downloadFuture.then(completeIfPending).catchError(completeErrorIfPending);

    bytesComplete.future.then((_) async {
      if (completion.isCompleted) {
        return;
      }

      try {
        final graceTimeout = const Duration(seconds: 120);
        final settled = await downloadFuture.timeout(graceTimeout);
        completeIfPending(settled);
      } on TimeoutException {
        cancelToken.cancel(guardCancelReason);
        final headers = Headers.fromMap({
          if (lastTotal > 0) 'content-length': [lastTotal.toString()],
        });
        completeIfPending(
          Response(
            requestOptions: RequestOptions(
              path: url,
              method: options.method ?? 'GET',
              headers: options.headers,
            ),
            statusCode: 200,
            headers: headers,
            data: null,
            extra: {'guardFinalized': true, 'bytesReceived': lastReceived},
          ),
        );
      } catch (e, st) {
        completeErrorIfPending(e, st);
      }
    }).ignore();

    try {
      return await completion.future;
    } finally {
      estimatedCompletionTimer?.cancel();
      stallTimer?.cancel();
    }
  }
}
