import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';

import '../repositories/offline_repository.dart';
import '../../embyview/downloads/scoped_offline_repository.dart';
import 'sync_service.dart';

class OfflinePlaybackTracker {
  final OfflineRepository _repo;
  PhoneOfflineRepository? _phoneSessionRepo;
  Timer? _progressTimer;
  StreamSubscription<Duration>? _positionSub;
  String? _activeItemId;
  Duration _lastPosition = Duration.zero;
  Duration _itemDuration = Duration.zero;
  bool _markedComplete = false;

  OfflinePlaybackTracker(this._repo);

  // EmbyView: the phone reports the actual latest position, including a seek
  // backwards; record the time and completion explicitly in the offline row.
  static Future<void> recordPhonePosition(
    OfflineRepository repo,
    String itemId,
    Duration position,
    Duration duration,
  ) async {
    final row = await repo.getItem(itemId);
    if (row == null || row.downloadStatus != 2) return;
    final played = duration > Duration.zero && position >= duration * .9;
    final ticks = played ? 0 : position.inMicroseconds * 10;
    // EmbyView: the persisted timestamp is UTC even if the phone changes zone.
    final now = DateTime.now().toUtc().toIso8601String();
    if (repo is PhoneOfflineRepository && repo.userId != null) {
      await repo.recordUserPosition(itemId, ticks, played, now);
      return;
    }
    final raw = repo.rowToRawData(row);
    raw[SyncService.phoneRecordedAtKey] = now;
    raw[SyncService.phonePlayedKey] = played;
    raw['UserData'] = {
      ...?raw['UserData'] as Map?,
      'Played': played,
      'PlaybackPositionTicks': ticks,
      'LastPlayedDate': now,
    };
    await repo.upsertItem(
      row
          .toCompanion(false)
          .copyWith(
            metadataJson: Value(jsonEncode(raw)),
            playbackPositionTicks: Value(ticks),
            progressSynced: const Value(false),
          ),
    );
  }

  Future<void> startTracking({
    required String itemId,
    required Duration duration,
    required Stream<Duration> positionStream,
  }) async {
    // Await the previous session's cleanup (including its final DB write)
    // before setting up the new session.  Without this await, the old
    // stopTracking() would asynchronously null-out _activeItemId AFTER
    // we've already assigned the new one, causing every subsequent save
    // to silently no-op.
    await stopTracking();

    // Bind the recording to the user who started playback, not the next
    // authenticated client a delayed stop might see.
    final getIt = GetIt.instance;
    _phoneSessionRepo = getIt.isRegistered<MediaServerClient>()
        ? SyncService.phoneRepositoryFor(getIt<MediaServerClient>()) : null;
    _activeItemId = itemId;
    _itemDuration = duration;
    _markedComplete = false;

    _positionSub = positionStream.listen((pos) => _lastPosition = pos);

    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _saveProgress();
    });
  }

  Future<void> _saveProgress() async {
    if (_activeItemId == null) return;

    final manager = GetIt.instance<PlaybackManager>();
    final managerPos = manager.currentPlaybackPosition;
    final bestPosition = managerPos > _lastPosition
        ? managerPos
        : _lastPosition;

    if (bestPosition <= Duration.zero) return;

    if (!_markedComplete &&
        _itemDuration > Duration.zero &&
        bestPosition.inMilliseconds / _itemDuration.inMilliseconds > 0.9) {
      _markedComplete = true;
      await _savePosition(0);
      return;
    }

    if (!_markedComplete) {
      final ticks = bestPosition.inMicroseconds * 10;
      await _savePosition(ticks);
    }
  }

  Future<void> _savePosition(int ticks) async {
    final id = _activeItemId;
    if (id == null) return;
    final phone = _phoneSessionRepo;
    if (phone?.userId != null) {
      await phone!.recordUserPosition(id, ticks, ticks == 0, DateTime.now().toUtc().toIso8601String());
    } else {
      await _repo.updatePlaybackPosition(id, ticks);
    }
  }

  Future<void> stopTracking() async {
    _progressTimer?.cancel();
    _progressTimer = null;

    // Snapshot the best position BEFORE cancelling the stream subscription,
    // so _lastPosition is as fresh as possible for the final save.
    if (_activeItemId != null) {
      try {
        final manager = GetIt.instance<PlaybackManager>();
        final pos = manager.currentPlaybackPosition;
        if (pos > _lastPosition) {
          _lastPosition = pos;
        }
      } catch (_) {
        // GetIt may not have the manager registered yet during init.
      }
    }

    _positionSub?.cancel();
    _positionSub = null;

    await _saveProgress();
    _activeItemId = null;
    _phoneSessionRepo = null;
    _lastPosition = Duration.zero;
    _itemDuration = Duration.zero;
    _markedComplete = false;
  }
}
