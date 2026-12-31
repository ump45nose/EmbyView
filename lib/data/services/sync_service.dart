import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math' show min;

import 'package:drift/drift.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';

import '../../util/server_url.dart';
import '../database/offline_database.dart';
import '../offline/connectivity_aware_media_server_client.dart';
import '../../embyview/data/diagnostics_exporter.dart';
import '../../embyview/downloads/scoped_offline_repository.dart';
import '../models/aggregated_item.dart';
import '../offline/offline_media_segments.dart';
import '../repositories/offline_repository.dart';
import 'pending_rating_store.dart';

enum SyncState { idle, syncing, done, error }

class SyncResult {
  final int synced;
  final int failed;
  const SyncResult({required this.synced, required this.failed});
}

// EmbyView: only allow structured values into the exported diagnostics.
typedef PhoneProgressLog = void Function(String, Map<String, Object?>);

void _recordProgress(String event, Map<String, Object?> fields) =>
    EvDiagnosticsLog.instance.record('sync', event, details: fields);

enum PhoneSyncSource {
  startup,
  network,
  resume,
  stop,
  retry,
  account,
  clientReady,
}

({String name, bool retry}) _progressError(Object error) {
  if (error is DioException) {
    if (error.type == DioExceptionType.cancel) {
      return (name: 'cancelled', retry: false);
    }
    final code = error.response?.statusCode;
    if (code != null) {
      return (
        name: 'http_$code',
        retry: code == 408 || code == 429 || (code >= 500 && code < 600),
      );
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.transformTimeout:
        return (name: 'timeout', retry: true);
      case DioExceptionType.connectionError:
        return (name: 'connection', retry: true);
      default:
        if (error.error != null) error = error.error!;
    }
  }
  if (error is TimeoutException) return (name: 'timeout', retry: true);
  if (error is SocketException) return (name: 'connection', retry: true);
  return (name: error.runtimeType.toString(), retry: false);
}

class _PhoneAttempt {
  _PhoneAttempt(this.row, this.log, this.round)
    : recordedAt = SyncService.phoneRecordedAt(row);

  final DownloadedItem row;
  final DateTime? recordedAt;
  final PhoneProgressLog log;
  final Map<String, Object?> round;
  String stage = 'read';
  bool retry = false;
  int? deltaSeconds;

  Map<String, Object?> get fields => {
    ...round,
    'itemId': row.itemId,
    'rule': recordedAt == null ? 'legacy' : 'timestamp',
    'deltaSeconds': ?deltaSeconds,
  };

  bool failed(String step, {Object? error, Map<String, Object?>? extra}) {
    final cause = error == null ? null : _progressError(error);
    if (cause != null) retry = cause.retry;
    log('progress_failed', {
      ...fields,
      'stage': step,
      'error': cause?.name ?? step,
      'retryable': retry,
      ...?extra,
    });
    return false;
  }
}

// EmbyView: remove-watched can also push a phone record independently of
// SyncService's reconnect pass. Account release drains both sources.
class _PhoneWriteGate {
  bool closed = false;
  bool offline = false;
  Timer? retryTimer;
  Set<String> retryIds = const {};
  int epoch = 0;
  int? remaining;
  bool loggedClosed = false;

  void logClosed(PhoneProgressLog log, Map<String, Object?> round, int count) {
    if (count <= 0 || loggedClosed) return;
    loggedClosed = true;
    log('progress_round', {
      ...round,
      'pending': count,
      'synced': 0,
      'failed': 0,
      'reason': 'closed',
    });
  }

  // EmbyView: serialize only progress passes. The enclosing account operations
  // (including final flush and remove-watched) must never queue behind themselves.
  Future<void>? progressTail;
  Future<T> enqueue<T>(Future<T> Function() work) {
    final result = (progressTail ?? Future<void>.value()).then((_) => work());
    late final Future<void> tail;
    tail = result
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() {
          if (identical(progressTail, tail)) progressTail = null;
        });
    progressTail = tail;
    return result;
  }

  void dropRetry(String itemId) {
    if (!retryIds.contains(itemId)) return;
    retryIds.remove(itemId);
    if (retryIds.isEmpty) resetRetry();
  }

  void resetRetry() {
    epoch++;
    retryTimer?.cancel();
    retryTimer = null;
    retryIds = const {};
  }

  final active = <Future<void>>{};
  final token = CancelToken();
  Timer? deadline;
  final expired = Completer<void>();
  final drainClock = Stopwatch();
  PhoneOfflineRepository? repository;
  Future<bool> Function(AggregatedItem, int)? deleteDownload;
}

class SyncService extends ChangeNotifier {
  final OfflineRepository _offlineRepo;
  final PendingRatingStore _pendingRatings;

  SyncState _state = SyncState.idle;
  SyncState get state => _state;

  Timer? _doneResetTimer;

  final PhoneProgressLog _progressLog;
  SyncService(
    this._offlineRepo,
    this._pendingRatings, {
    PhoneProgressLog? progressLog,
  }) : _progressLog = progressLog ?? _recordProgress;

  // EmbyView: only records written by phone local playback use timestamps.
  static const phoneRecordedAtKey = 'EmbyViewOfflineRecordedAt';
  static const phonePlayedKey = 'EmbyViewOfflinePlayed';
  static final _phoneWrites = Expando<_PhoneWriteGate>();

  static final _phoneZone = Object();
  static final _sourceZone = Object();
  static final _reportedSkips = <(String, String, String, String)>{};

  static bool phoneProgressBusy(MediaServerClient client) =>
      _sessionGate(client)?.progressTail != null;

  static MediaServerClient phoneOnlineClient(MediaServerClient client) =>
      client is ConnectivityAwareMediaServerClient
      ? phoneOnlineClient(client.onlineClient)
      : client;

  static _PhoneWriteGate _gate(MediaServerClient client) {
    final known = _phoneWrites[client];
    if (known != null) return known;
    final raw = phoneOnlineClient(client);
    final gate = _phoneWrites[raw] ??= _PhoneWriteGate();
    _phoneWrites[client] = gate;
    return gate;
  }

  static bool hasPhoneWrites(MediaServerClient client) =>
      _phoneWrites[client] != null ||
      _phoneWrites[phoneOnlineClient(client)] != null;

  static void openPhoneWrites(
    MediaServerClient client, {
    MediaServerClient? wrapper,
    PhoneOfflineRepository? repository,
  }) {
    final online = phoneOnlineClient(client);
    final old = _phoneWrites[online];
    // EmbyView: a reused raw client must not carry retries across accounts.
    final previous = old?.repository;
    if (old != null &&
        !old.closed &&
        previous != null &&
        repository != null &&
        (previous.userId != repository.userId ||
            previous.serverId != repository.serverId)) {
      old.closed = true;
      old.resetRetry();
      old.token.cancel('phone account changed');
    }
    if (old == null || old.closed) _phoneWrites[online] = _PhoneWriteGate();
    if (wrapper != null) _phoneWrites[wrapper] = _phoneWrites[online];
    if (repository != null) _phoneWrites[online]!.repository = repository;
  }

  static _PhoneWriteGate? _sessionGate(MediaServerClient client) =>
      (Zone.current[_phoneZone] as _PhoneWriteGate?) ??
      _phoneWrites[client] ??
      _phoneWrites[phoneOnlineClient(client)];
  static PhoneOfflineRepository? phoneRepositoryFor(MediaServerClient client) =>
      _sessionGate(client)?.repository;
  static Future<bool> Function(AggregatedItem, int)? phoneDeleteFor(
    MediaServerClient client,
  ) => _sessionGate(client)?.deleteDownload;
  static void bindPhoneDelete(
    MediaServerClient client,
    Future<bool> Function(AggregatedItem, int) deleteDownload,
  ) {
    _gate(client).deleteDownload = deleteDownload;
  }

  // Seal synchronously, including operations using the offline wrapper. The
  // deadline covers fetch, write, readback and the final drain as one unit.
  static void beginPhoneClose(MediaServerClient client) {
    final gate = _gate(client);
    if (gate.closed) return;
    gate.closed = true;
    gate.resetRetry();
    gate.drainClock.start();
    debugPrint('[EmbyView:sync] account drain start');
    // Reserve the tail of the 15-second budget for cancellation/disposal
    // and the release continuation itself.
    gate.deadline = Timer(const Duration(milliseconds: 14800), () {
      debugPrint('[EmbyView:sync] account drain deadline; cancelling requests');
      gate.token.cancel('phone account changed');
      if (!gate.expired.isCompleted) gate.expired.complete();
    });
  }

  static Future<T> runPhoneOperation<T>(
    MediaServerClient client,
    T refused,
    Future<T> Function() work, {
    PhoneSyncSource? progressSource,
    VoidCallback? onClosed,
  }) {
    final gate = _gate(client);
    final inherited = Zone.current[_phoneZone];
    final nested = identical(inherited, gate);
    if (inherited != null && !nested) return Future.value(refused);
    if (gate.token.isCancelled || (gate.closed && !nested)) {
      if (gate.closed) onClosed?.call();
      return Future.value(refused);
    }
    if (nested && progressSource == null) return work();
    final result = runZoned(
      work,
      zoneValues: {_phoneZone: gate, _sourceZone: ?progressSource},
    );
    if (nested) return result;
    late final Future<void> settled;
    settled = result
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() => gate.active.remove(settled));
    gate.active.add(settled);
    return result;
  }

  static Future<void> closePhoneWrites(
    MediaServerClient client, {
    Future<void> Function()? finalFlush,
  }) async {
    beginPhoneClose(client);
    final gate = _gate(client);
    Future<void> drain() async {
      while (!gate.token.isCancelled && gate.active.isNotEmpty) {
        await Future.wait(gate.active.toList());
      }
      if (!gate.token.isCancelled && finalFlush != null) {
        await runZoned(finalFlush, zoneValues: {_phoneZone: gate});
      }
    }

    try {
      // The deadline is an upper bound, not just a cancellation signal.
      // Late work remains in the old, sealed zone and cannot start requests
      // or commit an unverified record for the next authenticated session.
      await Future.any<void>([drain(), gate.expired.future]);
    } finally {
      gate.deadline?.cancel();
      gate.token.cancel('phone session closed');
      if (!gate.expired.isCompleted) gate.expired.complete();
      debugPrint(
        '[EmbyView:sync] account drain released elapsedMs=${gate.drainClock.elapsedMilliseconds}',
      );
    }
  }

  static bool get phoneOperationCancelled =>
      _phoneCancelToken?.isCancelled == true;

  static CancelToken? get _phoneCancelToken =>
      (Zone.current[_phoneZone] as _PhoneWriteGate?)?.token;

  static Future<Map<String, dynamic>> readPhoneItem(
    MediaServerClient client,
    String itemId,
  ) async {
    final api = phoneOnlineClient(client).itemsApi;
    final token = _phoneCancelToken;
    if (token?.isCancelled == true) throw token!.cancelError!;
    if (api is EmbyItemsApi) {
      return api.getItem(
        itemId,
        fields: 'UserData,UserDataLastPlayedDate',
        cancelToken: token,
      );
    }
    return api.getItem(itemId, fields: 'UserData,UserDataLastPlayedDate');
  }

  // Emby emits UTC timestamps even when the suffix is omitted.
  static DateTime? phoneUtcDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null || parsed.year <= 1) return null;
    if (parsed.isUtc) return parsed;
    // Parse the original wall-clock digits as UTC, not a local time that
    // could have been normalized through a daylight-saving gap.
    final utc = DateTime.tryParse(
      value.contains('T') || value.contains(' ')
          ? '${value.trim()}Z'
          : '${value.trim()}T00:00:00Z',
    );
    return utc?.toUtc();
  }

  static DateTime? phoneRecordedAt(DownloadedItem row) {
    try {
      return phoneUtcDate(
        (jsonDecode(row.metadataJson) as Map)[phoneRecordedAtKey],
      );
    } catch (_) {
      return null;
    }
  }

  /// Close timestamps take the offline position (phone clock uncertainty).
  static bool? phoneLocalWins(DateTime local, Map<String, dynamic> serverData) {
    final value = serverData['LastPlayedDate'];
    final serverTime = phoneUtcDate(value);
    if (serverTime == null) {
      if (value is String &&
          value.isNotEmpty &&
          (DateTime.tryParse(value)?.year ?? 2) > 1)
        return null;
      return true;
    }
    final difference = local.toUtc().difference(serverTime);
    if (difference.abs() <= const Duration(minutes: 2)) return true;
    return difference > Duration.zero;
  }

  // EmbyView: the stop cleanup path can also sync one record independently.
  static Future<bool> syncPhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
    Map<String, dynamic> serverData,
  ) => _singlePhoneRecord(repo, client, row, serverData);

  static Future<bool> syncPhoneRecordFromServer(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
  ) => _singlePhoneRecord(repo, client, row, null);

  static Future<bool> _singlePhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    DownloadedItem row,
    Map<String, dynamic>? serverData,
  ) => runPhoneOperation(
    client,
    false,
    () {
      final gate = _gate(client);
      final queued = gate.progressTail != null;
      return gate.enqueue(() async {
        if (gate.token.isCancelled) return false;
        final scoped = gate.repository ?? repo;
        // The caller may have read the row before a different pass completed.
        final current = (await scoped.getUnsyncedProgress())
            .where((r) => r.serverId == row.serverId && r.itemId == row.itemId)
            .firstOrNull;
        if (current == null || gate.token.isCancelled) return false;
        const round = {'source': 'stop', 'attempt': 0};
        final attempt = _PhoneAttempt(current, _recordProgress, round);
        if (attempt.recordedAt == null) return false;
        final epoch = gate.epoch;
        var ok = false;
        try {
          if (gate.offline) return false;
          ok = await _resolvePhoneRecord(
            scoped,
            phoneOnlineClient(client),
            attempt,
            queued || current != row ? null : serverData,
          );
          return ok;
        } catch (error) {
          attempt.failed(attempt.stage, error: error);
          rethrow;
        } finally {
          if (!attempt.retry && epoch == gate.epoch) gate.dropRetry(row.itemId);
          if (attempt.retry && epoch == gate.epoch && gate.repository != null) {
            _queueStopped(
              gate,
              client,
              row.serverId,
              row.itemId,
              repo,
              _recordProgress,
            );
          }
          _recordProgress('progress_round', {
            ...round,
            'pending': 1,
            'synced': ok ? 1 : 0,
            'failed': ok || gate.offline ? 0 : 1,
            if (gate.offline) 'reason': 'offline',
          });
        }
      });
    },
    onClosed: () {
      if (!row.progressSynced) {
        const round = {'source': 'stop', 'attempt': 0};
        _gate(client).logClosed(_recordProgress, round, 1);
      }
    },
  );

  static void setPhoneOffline(MediaServerClient client, bool offline) {
    final gate = _gate(client);
    gate.offline = offline;
    if (offline) gate.resetRetry();
  }

  static void cancelPhoneRetries(MediaServerClient client) {
    // A queued stop may still resume after DownloadsLogic.dispose.
    final gate = _sessionGate(client);
    if (gate == null) return;
    gate.offline = true;
    gate.resetRetry();
  }

  static const _delays = [
    Duration(seconds: 5),
    Duration(seconds: 30),
    Duration(minutes: 2),
  ];

  // A failed stop did not run a progress pass. Queue the saved position
  // without waiting on the network or marking the playback session stopped.
  void phoneStopFailed(
    MediaServerClient client, {
    required String serverId,
    required String itemId,
    required Object error,
  }) {
    final gate = _gate(client);
    if (gate.closed || gate.offline) return;
    final cause = _progressError(error);
    _progressLog('progress_stop_failed', {
      'source': 'stop',
      'itemId': itemId,
      'error': cause.name,
      'retryable': cause.retry,
    });
    // Merge after the running pass has published its remaining retries.
    unawaited(
      gate.enqueue(() async {
        if (gate.closed || gate.offline || !identical(_gate(client), gate))
          return;
        if (cause.retry) {
          _queueStopped(
            gate,
            client,
            serverId,
            itemId,
            _offlineRepo,
            _progressLog,
          );
        } else {
          gate.dropRetry(itemId);
        }
      }),
    );
  }

  static void _queueStopped(
    _PhoneWriteGate gate,
    MediaServerClient client,
    String serverId,
    String itemId,
    OfflineRepository repo,
    PhoneProgressLog log,
  ) {
    final ids = {...gate.retryIds, itemId};
    gate.resetRetry();
    _scheduleRetry(gate, client, serverId, ids, 0, repo, log);
  }

  static void _scheduleRetry(
    _PhoneWriteGate gate,
    MediaServerClient client,
    String serverId,
    Set<String> ids,
    int attempt,
    OfflineRepository repo,
    PhoneProgressLog log,
  ) {
    if (ids.isEmpty ||
        attempt >= _delays.length ||
        gate.closed ||
        gate.offline) {
      return;
    }
    gate.retryIds = ids;
    // Timers inherit the caller's zone. A delayed pass must enter as a new
    // tracked operation so account drain waits for it and can cancel it.
    runZoned(() {
      gate.retryTimer = Timer(_delays[attempt], () {
        if (gate.closed || gate.offline || !identical(_gate(client), gate)) {
          return;
        }
        gate.retryTimer = null;
        unawaited(
          _phonePass(
            client,
            serverId,
            PhoneSyncSource.retry,
            repo,
            log,
            only: ids,
            attempt: attempt + 1,
          ),
        );
      });
    }, zoneValues: {_phoneZone: null});
  }

  Future<SyncResult> syncPhoneProgress(
    MediaServerClient client, {
    required String serverId,
  }) => _phonePass(
    client,
    serverId,
    Zone.current[_sourceZone] as PhoneSyncSource? ??
        PhoneSyncSource.clientReady,
    _offlineRepo,
    _progressLog,
  );

  void logClosedProgress(
    MediaServerClient client,
    PhoneSyncSource source,
    int visiblePending,
  ) {
    final gate = _gate(client);
    final count = visiblePending > 0 ? visiblePending : gate.remaining ?? 0;
    gate.logClosed(_progressLog, {'source': source.name, 'attempt': 0}, count);
  }

  // Compare only this account's completed, playable rows with the full queue,
  // before applying a retry's item filter. Diagnostic differences never grant
  // permission to sync an excluded row.
  static void _logExcluded(
    String userId,
    String serverId,
    List<DownloadedItem> visible,
    List<DownloadedItem> all,
    List<DownloadedItem> pending,
    PhoneProgressLog log,
    Map<String, Object?> round,
  ) {
    final queued = pending.map((r) => r.itemId).toSet();
    final recorded = all.map((r) => r.itemId).toSet();
    for (final row in visible) {
      if (row.progressSynced ||
          queued.contains(row.itemId) ||
          (row.type != 'Movie' && row.type != 'Episode')) {
        continue;
      }
      final reason = recorded.contains(row.itemId)
          ? 'server_mismatch'
          : 'flag_mismatch';
      if (_reportedSkips.add((serverId, userId, row.itemId, reason))) {
        log('progress_skipped', {
          ...round,
          'itemId': row.itemId,
          'reason': reason,
        });
      }
    }
  }

  static Future<SyncResult> _phonePass(
    MediaServerClient client,
    String serverId,
    PhoneSyncSource source,
    OfflineRepository fallback,
    PhoneProgressLog log, {
    Set<String>? only,
    int attempt = 0,
  }) async {
    final gate = _gate(client);
    final nested = identical(Zone.current[_phoneZone], gate);
    final refused = gate.closed && !nested;
    final cancelled =
        gate.token.isCancelled || (Zone.current[_phoneZone] != null && !nested);
    const empty = SyncResult(synced: 0, failed: 0);
    final round = {
      'source': source == PhoneSyncSource.clientReady
          ? 'client_ready'
          : source.name,
      'attempt': attempt,
    };
    // Reading the repository can claim legacy rows. Never do that after
    // release, or in a continuation belonging to a different account.
    if (refused) {
      gate.logClosed(log, round, gate.remaining ?? 0);
      return empty;
    }
    if (cancelled) {
      if (gate.remaining != 0) {
        log('progress_round', {
          ...round,
          'pending': gate.remaining ?? 'unknown',
          'synced': 0,
          'failed': 0,
          'reason': 'cancelled',
        });
      }
      return empty;
    }

    Future<SyncResult> run() async {
      if (gate.token.isCancelled ||
          (only != null && !identical(only, gate.retryIds))) {
        return empty;
      }
      if (attempt == 0) gate.resetRetry();
      final epoch = gate.epoch;
      final repo = gate.repository ?? fallback;
      var synced = 0, failed = 0;
      final retry = <String>{};
      final userId = repo is PhoneOfflineRepository ? repo.userId : null;
      final visible = userId == null
          ? null
          : await repo.getItems(onlyCompleted: true);
      if (gate.token.isCancelled) return empty;
      final all = await repo.getUnsyncedProgress();
      final pending = all
          .where((r) => _isFromServer(r, phoneOnlineClient(client), serverId))
          .toList();
      if (visible != null && userId != null) {
        _logExcluded(userId, serverId, visible, all, pending, log, round);
      }
      final rows = only == null
          ? pending
          : pending.where((r) => only.contains(r.itemId)).toList();
      if (epoch == gate.epoch) {
        gate.remaining = pending.length;
        gate.retryIds = const {};
      }
      if (rows.isEmpty) return empty;
      String? reason;
      for (final row in rows) {
        if (gate.token.isCancelled || gate.offline) {
          reason = gate.offline ? 'offline' : 'cancelled';
          break;
        }
        final trace = _PhoneAttempt(row, log, round);
        var ok = false;
        try {
          ok = await _resolvePhoneRecord(
            repo,
            phoneOnlineClient(client),
            trace,
            null,
          );
        } catch (error) {
          trace.failed(trace.stage, error: error);
        }
        if (ok) {
          synced++;
        } else {
          failed++;
          if (trace.retry) retry.add(row.itemId);
        }
      }
      if (gate.token.isCancelled) reason = 'cancelled';
      if (epoch == gate.epoch && reason == null) {
        gate.remaining = pending.length - synced;
        _scheduleRetry(gate, client, serverId, retry, attempt, repo, log);
      }
      log('progress_round', {
        ...round,
        'pending': rows.length,
        'synced': synced,
        'failed': failed,
        'reason': ?reason,
        if (epoch == gate.epoch && gate.retryTimer != null)
          'retrySeconds': _delays[attempt].inSeconds,
      });
      return SyncResult(synced: synced, failed: failed);
    }

    try {
      return await runPhoneOperation(client, empty, () => gate.enqueue(run));
    } catch (error) {
      log('progress_round', {
        ...round,
        'pending': 'unknown',
        'synced': 0,
        'failed': 0,
        'reason': 'local_read',
        'error': _progressError(error).name,
      });
      if (attempt == 0) rethrow;
      return empty;
    }
  }

  // A proxy can return its own 404 on the exact same URL. Require a
  // positive item-specific error, even for JSON and plain-text responses.
  static bool _confirmsMissingItem(Object? body, String itemId) {
    if (body is Map) {
      final status = body['ResponseStatus'] ?? body['responseStatus'] ?? body;
      if (status is! Map) return false;
      for (final fields in [body, status]) {
        final id = fields['ItemId'] ?? fields['itemId'];
        if (id != null && id.toString() != itemId) return false;
      }
      final code = status['ErrorCode'] ?? status['errorCode'] ?? status['code'];
      if (code == 'ItemNotFound' || code == 'ItemNotFoundException') {
        return true;
      }
      body = status['Message'] ?? status['message'];
    }
    if (body is! String) return false;
    final message = body.trim();
    final text = message.toLowerCase();
    return text == 'item not found' ||
        text == 'item not found.' ||
        text == 'item does not exist' ||
        text == 'item does not exist.' ||
        (text.startsWith('item not found: ') &&
            message.substring('item not found: '.length) == itemId);
  }

  static Future<Map<String, dynamic>?> _readProgressItem(
    MediaServerClient client,
    DownloadedItem row,
  ) async {
    try {
      return await readPhoneItem(client, row.itemId);
    } on DioException catch (error) {
      final response = error.response;
      if (error.type != DioExceptionType.badResponse ||
          response == null ||
          response.statusCode != 404 ||
          error.requestOptions.method != 'GET') {
        rethrow;
      }
      final user = row.parsedMetadata['EmbyViewOfflineUserId'] ?? client.userId;
      final type = response.headers.value('content-type')?.toLowerCase();
      if (user == null ||
          !response.realUri.path.endsWith('/Users/$user/Items/${row.itemId}') ||
          type?.contains('text/html') == true ||
          !_confirmsMissingItem(response.data, row.itemId)) {
        rethrow;
      }
      return null;
    }
  }

  // EmbyView: timestamp and legacy records share write, exact readback and
  // compare-and-set. Only the choice of winner and played flag differ.
  static Future<bool> _resolvePhoneRecord(
    OfflineRepository repo,
    MediaServerClient client,
    _PhoneAttempt trace,
    Map<String, dynamic>? serverData,
  ) async {
    final row = trace.row;
    final recordedAt = trace.recordedAt;
    if (serverData == null) {
      final item = await _readProgressItem(client, row);
      if (item == null) return _retireMissingItem(repo, trace);
      serverData = (item['UserData'] as Map?)?.cast<String, dynamic>();
    }
    if (phoneOperationCancelled) return trace.failed('cancelled');
    if (serverData == null) return trace.failed('missing_user_data');
    final bool localWins, played;
    if (recordedAt == null) {
      // Moonfin: played wins; otherwise furthest position wins.
      final serverTicks =
          (serverData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
      played = row.playbackPositionTicks == 0;
      localWins =
          serverData['Played'] != true &&
          (played || serverTicks <= row.playbackPositionTicks);
    } else {
      final serverTime = phoneUtcDate(serverData['LastPlayedDate']);
      trace.deltaSeconds = serverTime?.difference(recordedAt).inSeconds;
      final decision = phoneLocalWins(recordedAt, serverData);
      if (decision == null) return trace.failed('invalid_server_time');
      localWins = decision;
      played = (jsonDecode(row.metadataJson) as Map)[phonePlayedKey] == true;
    }

    final int ticks;
    Map<String, dynamic> resolvedData;
    if (localWins) {
      // Playback can advance while the initial GET is in flight. A write
      // already sent is still protected locally by commitPhoneProgress.
      if (repo is PhoneOfflineRepository) {
        final current = await repo.getItem(row.itemId);
        if (phoneOperationCancelled) return trace.failed('cancelled');
        if (current != null &&
            (current.progressSynced ||
                current.playbackPositionTicks != row.playbackPositionTicks ||
                phoneRecordedAt(current) != recordedAt ||
                current.parsedMetadata[phonePlayedKey] !=
                    row.parsedMetadata[phonePlayedKey])) {
          trace.retry = !current.progressSynced;
          return trace.failed('local_changed');
        }
      }
      trace.stage = 'write';
      ticks = row.playbackPositionTicks;
      final library = client.userLibraryApi;
      if (library is EmbyUserLibraryApi) {
        await library.writePhonePlaybackPosition(
          row.itemId,
          positionTicks: ticks,
          played: played,
          recordedAt: recordedAt ?? DateTime.now().toUtc(),
          cancelToken: _phoneCancelToken,
        );
      } else if (played) {
        await library.markPlayed(row.itemId);
      } else {
        if (recordedAt != null &&
            (serverData['Played'] == true || ticks == 0)) {
          await library.unmarkPlayed(row.itemId);
        }
        await library.updatePlayedPosition(row.itemId, positionTicks: ticks);
      }
      trace.stage = 'readback';
      final item = await _readProgressItem(client, row);
      if (item == null) return _retireMissingItem(repo, trace);
      if (phoneOperationCancelled) return trace.failed('cancelled');
      final actual = (item['UserData'] as Map?)?.cast<String, dynamic>();
      final actualTicks = (actual?['PlaybackPositionTicks'] as num?)?.toInt();
      final actualPlayed = actual?['Played'];
      if (actual == null) {
        return trace.failed('readback', extra: {'error': 'missing_user_data'});
      }
      if (actualTicks != ticks || actualPlayed != played) {
        return trace.failed(
          'mismatch',
          extra: {
            'localTicks': ticks,
            'serverTicks': actualTicks ?? 'missing',
            'localPlayed': played,
            'serverPlayed': actualPlayed is bool ? actualPlayed : 'missing',
          },
        );
      }
      resolvedData = actual;
    } else {
      ticks = serverData['Played'] == true
          ? 0
          : (serverData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
      resolvedData = serverData;
    }
    return _commitProgress(
      repo,
      trace,
      ticks,
      mergeServerUserData(row.metadataJson, resolvedData),
      localWins ? 'written' : 'adopted',
    );
  }

  static Future<bool> _retireMissingItem(
    OfflineRepository repo,
    _PhoneAttempt trace,
  ) => _commitProgress(
    repo,
    trace,
    trace.row.playbackPositionTicks,
    trace.row.metadataJson,
    'missing',
  );

  static Future<bool> _commitProgress(
    OfflineRepository repo,
    _PhoneAttempt trace,
    int ticks,
    String metadata,
    String result,
  ) async {
    if (phoneOperationCancelled) return trace.failed('cancelled');
    trace.stage = 'commit';
    final row = trace.row;
    final committed = await repo.commitPhoneProgress(row, ticks, metadata);
    if (!committed) {
      trace.stage = 'commit_rejected';
      final current = await repo.getItem(row.itemId);
      trace.retry =
          current != null &&
          !current.progressSynced &&
          current.serverId == row.serverId &&
          (current.playbackPositionTicks != row.playbackPositionTicks ||
              phoneRecordedAt(current) != trace.recordedAt);
      return trace.failed(trace.stage);
    }
    trace.log('progress_synced', {...trace.fields, 'result': result});
    return true;
  }

  /// Pushes ratings queued while offline through [client]. Item ids are only
  /// unique within one server, so [serverId] scopes the replay to the server
  /// the client talks to and everything else waits for its own reconnect.
  ///
  /// Runs before the metadata refresh on reconnect, so the refreshed items
  /// come back carrying the rating that was just pushed.
  Future<SyncResult> syncPendingRatings(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return const SyncResult(synced: 0, failed: 0);

    final phone = phoneRepositoryFor(client);
    if (hasPhoneWrites(client)) {
      final userId = phone?.userId;
      if (phone == null || userId == null || phone.serverId != serverId) {
        return const SyncResult(synced: 0, failed: 0);
      }
      return runPhoneOperation(client, const SyncResult(synced: 0, failed: 0),
          () => _replayRatings(phoneOnlineClient(client), serverId, userId));
    }
    return _replayRatings(client, serverId, null);
  }

  Future<SyncResult> _replayRatings(
    MediaServerClient client, String serverId, String? userId,
  ) async {
    var synced = 0, failed = 0;
    for (final entry in _pendingRatings.all) {
      if (entry.serverId != serverId || entry.userId != userId) continue;
      if (userId != null &&
          (phoneOperationCancelled || client.userId != userId)) break;
      try {
        if (entry.clear) {
          await client.userLibraryApi.deleteUserRating(entry.itemId);
        } else if (entry.rating != null) {
          await client.userLibraryApi.updateNumericUserRating(
            entry.itemId,
            rating: entry.rating!,
          );
        } else if (entry.likes != null) {
          await client.userLibraryApi.updateUserRating(
            entry.itemId,
            likes: entry.likes!,
          );
        }
        if (userId != null &&
            (phoneOperationCancelled || client.userId != userId)) break;
        await _pendingRatings.remove(entry.serverId, entry.itemId, userId: userId);
        synced++;
      } catch (e) {
        debugPrint('[Sync] Failed to push rating for ${entry.itemId}: $e');
        failed++;
      }
    }
    return SyncResult(synced: synced, failed: failed);
  }

  /// Whether [row] was downloaded from the server [client] talks to, whose
  /// app server id is [serverId]. Most writers store that id, a few store the
  /// server's base URL instead, so a URL-shaped id is matched the way
  /// MediaServerClientFactory.getClientIfExists resolves one.
  static bool _isFromServer(
    DownloadedItem row,
    MediaServerClient client,
    String serverId,
  ) =>
      isStoredServer(row.serverId, serverId: serverId, baseUrl: client.baseUrl);

  /// Pushes progress recorded offline through [client], furthest progress
  /// winning. Only rows from [serverId] are touched: a server answers a stop
  /// report for an item it does not have with success, so another server's
  /// row would be marked synced without its own server ever hearing of it.
  Future<SyncResult> syncPlaybackProgress(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return const SyncResult(synced: 0, failed: 0);
    // The entire phone pass, including legacy records, uses the sealed gate.
    // Non-phone sessions retain Moonfin's existing path.
    if (hasPhoneWrites(client))
      return syncPhoneProgress(client, serverId: serverId);
    if (_state == SyncState.syncing) {
      return const SyncResult(synced: 0, failed: 0);
    }

    _setState(SyncState.syncing);
    try {
      final unsynced = (await _offlineRepo.getUnsyncedProgress())
          .where((row) => _isFromServer(row, client, serverId))
          .toList();
      if (unsynced.isEmpty) {
        _setState(SyncState.done);
        _scheduleDoneReset();
        return const SyncResult(synced: 0, failed: 0);
      }

      int synced = 0, failed = 0;

      // A server that takes offline progress in one request (Silo) gets the
      // pushes together after the loop, instead of one call per item.
      final userLibrary = client.userLibraryApi;
      final bulk = userLibrary is OfflineProgressSyncApi
          ? userLibrary as OfflineProgressSyncApi
          : null;
      final bulkPushes = <(DownloadedItem, OfflineProgressEntry)>[];

      // Batch-fetch server progress for every unsynced item in one request
      // instead of a round-trip per item on reconnect.
      final serverUserData = await _fetchServerUserData(
        client,
        unsynced
            .where((i) => phoneRecordedAt(i) == null)
            .map((i) => i.itemId)
            .toList(),
      );

      for (final item in unsynced) {
        try {
          final userData = serverUserData[item.itemId];
          // EmbyView: don't guess when server user data couldn't be retrieved.
          if (phoneRecordedAt(item) != null) {
            if (await syncPhoneRecordFromServer(_offlineRepo, client, item)) {
              synced++;
            } else {
              failed++;
            }
            continue;
          }
          if (userData != null) {
            final serverPlayed = userData['Played'] as bool? ?? false;
            final serverTicks = userData['PlaybackPositionTicks'] as int? ?? 0;
            final localPlayed = item.playbackPositionTicks == 0;

            if (serverPlayed) {
              // A played item is the furthest possible progress, so a server
              // completion wins even over a newer partial offline position.
              // Adopt the played state locally.
              await _offlineRepo.setSyncedPlaybackPosition(
                item.itemId,
                0,
                metadataJson: mergeServerUserData(item.metadataJson, userData),
              );
              synced++;
              continue;
            }

            // Otherwise furthest progress wins, but a local completion outranks
            // any partial server position, so leave it to be pushed below.
            if (!localPlayed && serverTicks > item.playbackPositionTicks) {
              await _offlineRepo.setSyncedPlaybackPosition(
                item.itemId,
                serverTicks,
                metadataJson: mergeServerUserData(item.metadataJson, userData),
              );
              synced++;
              continue;
            }
          }

          final entry = bulk == null ? null : _offlineProgressEntry(item);
          if (entry != null) {
            bulkPushes.add((item, entry));
            continue;
          }
          if (item.playbackPositionTicks == 0) {
            await client.userLibraryApi.markPlayed(item.itemId);
          } else {
            final report = PlaybackStopReport(
              itemId: item.itemId,
              mediaSourceId: item.itemId,
              positionTicks: item.playbackPositionTicks,
              runTimeTicks: _runTimeTicks(item.metadataJson),
            );
            await client.playbackApi.reportPlaybackStopped(report.toJson());
          }
          await _offlineRepo.markProgressSynced(item.itemId);
          synced++;
        } catch (e) {
          debugPrint('[Sync] Failed to sync progress for ${item.itemId}: $e');
          failed++;
        }
      }

      if (bulk != null && bulkPushes.isNotEmpty) {
        final limit = bulk.offlineProgressBatchLimit;
        for (var start = 0; start < bulkPushes.length; start += limit) {
          final batch = bulkPushes.sublist(
            start,
            min(start + limit, bulkPushes.length),
          );
          try {
            final taken = await bulk.syncOfflineProgress([
              for (final (_, entry) in batch) entry,
            ]);
            for (final (i, (item, _)) in batch.indexed) {
              if (i < taken.length && taken[i]) {
                await _offlineRepo.markProgressSynced(item.itemId);
                synced++;
              } else {
                debugPrint('[Sync] Server refused progress for ${item.itemId}');
                failed++;
              }
            }
          } catch (e) {
            debugPrint('[Sync] Failed to sync a batch of progress: $e');
            failed += batch.length;
          }
        }
      }

      _setState(failed > 0 && synced == 0 ? SyncState.error : SyncState.done);
      _scheduleDoneReset();
      return SyncResult(synced: synced, failed: failed);
    } finally {
      // EmbyView account teardown waits for real sync completion, not a
      // timeout that leaves a request writing with the old account.
      if (_state == SyncState.syncing) _setState(SyncState.error);
    }
  }

  static int? _runTimeTicks(String metadataJson) {
    try {
      return (jsonDecode(metadataJson) as Map)['RunTimeTicks'] as int?;
    } catch (_) {
      return null;
    }
  }

  /// [item]'s offline progress for a bulk sync, or null when it can't be
  /// expressed there: a played item needs its runtime (it is sent as having
  /// reached the end), so one without falls back to marking it played.
  ///
  /// The store keeps no time for offline progress, so it is stamped now. The
  /// server's own newer progress was already preferred above.
  OfflineProgressEntry? _offlineProgressEntry(DownloadedItem item) {
    var runtimeTicks = 0;
    try {
      final metadata = jsonDecode(item.metadataJson) as Map<String, dynamic>;
      runtimeTicks = (metadata['RunTimeTicks'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    final played = item.playbackPositionTicks == 0;
    if (played && runtimeTicks <= 0) return null;
    return OfflineProgressEntry(
      itemId: item.itemId,
      position: Duration(microseconds: item.playbackPositionTicks ~/ 10),
      runtime: Duration(microseconds: runtimeTicks ~/ 10),
      played: played,
      recordedAt: DateTime.now(),
    );
  }

  /// Returns [metadataJson] with its `UserData` replaced by the server's, so
  /// the offline UI (which reads played/position from metadata) reflects the
  /// adopted progress immediately rather than waiting for a metadata refresh.
  static String mergeServerUserData(
    String metadataJson,
    Map<String, dynamic> userData,
  ) {
    try {
      final decoded = jsonDecode(metadataJson) as Map<String, dynamic>;
      decoded['UserData'] = userData;
      return jsonEncode(decoded);
    } catch (_) {
      return metadataJson;
    }
  }

  /// Fetches the server's `UserData` for [itemIds] in a single query, keyed by
  /// item id. Returns an empty map on failure so callers fall back to pushing
  /// local progress. Ids are stringified because Emby returns them numerically.
  Future<Map<String, Map<String, dynamic>>> _fetchServerUserData(
    MediaServerClient client,
    List<String> itemIds,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    if (itemIds.isEmpty) return result;
    try {
      final response = await client.itemsApi.getItems(
        ids: itemIds,
        fields: 'UserData',
      );
      final items = response['Items'] as List<dynamic>?;
      if (items != null) {
        for (final raw in items) {
          final map = raw as Map<String, dynamic>;
          final id = map['Id']?.toString();
          final userData = map['UserData'] as Map<String, dynamic>?;
          if (id != null && userData != null) {
            result[id] = userData;
          }
        }
      }
    } catch (_) {}
    return result;
  }

  /// Refreshes the metadata of [serverId]'s completed downloads from
  /// [client], media segments included, and pulls newer server progress into
  /// rows with nothing left to push. Other servers' rows wait for their own
  /// server.
  Future<void> refreshMetadata(
    MediaServerClient client, {
    required String? serverId,
  }) async {
    if (serverId == null) return;
    final sessionRepo = phoneRepositoryFor(client) ?? _offlineRepo;
    final items = await sessionRepo.getItems(onlyCompleted: true);
    for (final item in items.where((i) => _isFromServer(i, client, serverId))) {
      try {
        final phoneRow =
            item.metadataJson.contains('"EmbyViewSegmentedDownload":true') ||
            item.metadataJson.contains('"EmbyViewDownloadQueued":true') ||
            phoneRecordedAt(item) != null;
        if (hasPhoneWrites(client)) {
          await runPhoneOperation(client, false, () async {
            final server = await readPhoneItem(client, item.itemId);
            final data = (server['UserData'] as Map?)?.cast<String, dynamic>();
            if (data == null ||
                _phoneCancelToken?.isCancelled == true ||
                !item.progressSynced)
              return false;
            final ticks = data['Played'] == true
                ? 0
                : (data['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
            return sessionRepo.refreshPhoneMetadata(
              item,
              mergeServerUserData(item.metadataJson, data),
              ticks,
            );
          });
          continue;
        }
        final serverData = await withMediaSegments(
          client.itemsApi,
          item.itemId,
          await client.itemsApi.getItem(item.itemId),
          fallback: () => storedMediaSegmentsJson(item.metadataJson),
        );
        final userData = serverData['UserData'] as Map<String, dynamic>?;
        int? serverTicks;
        if (userData != null) {
          final serverPlayed = userData['Played'] as bool? ?? false;
          serverTicks = serverPlayed
              ? 0
              : (userData['PlaybackPositionTicks'] as int? ?? 0);
        }

        // EmbyView: phone download metadata and pending timestamp survive
        // refresh; another server may use the same Emby item id.
        final localItem = phoneRow
            ? (await _offlineRepo.getItemsWithId(item.itemId))
                  .where((r) => r.serverId == item.serverId)
                  .firstOrNull
            : await _offlineRepo.getItem(item.itemId);
        if (localItem == null) continue;
        if (phoneRow) {
          final stored =
              jsonDecode(localItem.metadataJson) as Map<String, dynamic>;
          for (final key in stored.keys.where(
            (k) => k.startsWith('EmbyView'),
          )) {
            serverData[key] = stored[key];
          }
          if (!localItem.progressSynced)
            serverData['UserData'] = stored['UserData'];
          final streams = [...(serverData['MediaStreams'] as List? ?? [])];
          final indices = streams
              .whereType<Map>()
              .map((s) => s['Index'])
              .toSet();
          streams.addAll(
            (stored['MediaStreams'] as List? ?? []).whereType<Map>().where(
              (s) => s['Type'] == 'Subtitle' && !indices.contains(s['Index']),
            ),
          );
          serverData['MediaStreams'] = streams;
        }
        final shouldUpdateTicks =
            localItem.progressSynced && serverTicks != null;
        if (phoneRow) {
          await _offlineRepo.refreshPhoneMetadata(
            localItem,
            jsonEncode(serverData),
            shouldUpdateTicks ? serverTicks : null,
          );
          continue;
        }

        await _offlineRepo.upsertItem(
          DownloadedItemsCompanion(
            itemId: Value(localItem.itemId),
            serverId: Value(localItem.serverId),
            type: Value(localItem.type),
            name: Value(localItem.name),
            metadataJson: Value(jsonEncode(serverData)),
            downloadStatus: Value(localItem.downloadStatus),
            localFilePath: Value(localItem.localFilePath),
            posterPath: Value(localItem.posterPath),
            backdropPath: Value(localItem.backdropPath),
            logoPath: Value(localItem.logoPath),
            thumbPath: Value(localItem.thumbPath),
            downloadProgress: Value(localItem.downloadProgress),
            errorMessage: Value(localItem.errorMessage),
            fileSizeBytes: Value(localItem.fileSizeBytes),
            downloadedAt: Value(localItem.downloadedAt),
            qualityPreset: Value(localItem.qualityPreset),
            downloadSource: Value(localItem.downloadSource),
            seriesId: Value(localItem.seriesId),
            seasonId: Value(localItem.seasonId),
            seriesName: Value(localItem.seriesName),
            seasonName: Value(localItem.seasonName),
            indexNumber: Value(localItem.indexNumber),
            parentIndexNumber: Value(localItem.parentIndexNumber),
            progressSynced: Value(localItem.progressSynced),
            playbackPositionTicks: shouldUpdateTicks
                ? Value(serverTicks)
                : Value(localItem.playbackPositionTicks),
          ),
        );
        // Silo's item doesn't list the subtitles saved beside its download,
        // so their streams are carried over.
        final stored =
            jsonDecode(localItem.metadataJson) as Map<String, dynamic>;
        await _offlineRepo.addMediaStreams(localItem.itemId, [
          for (final s in stored['MediaStreams'] as List? ?? const [])
            if (s is Map<String, dynamic> && s['Type'] == 'Subtitle') s,
        ]);
      } catch (e) {
        debugPrint('[Sync] Failed to refresh metadata for ${item.itemId}: $e');
      }
    }
  }

  void _setState(SyncState newState) {
    _state = newState;
    notifyListeners();
  }

  void _scheduleDoneReset() {
    _doneResetTimer?.cancel();
    _doneResetTimer = Timer(const Duration(seconds: 5), () {
      if (_state == SyncState.done) {
        _setState(SyncState.idle);
      }
    });
  }

  @override
  void dispose() {
    _doneResetTimer?.cancel();
    super.dispose();
  }
}
