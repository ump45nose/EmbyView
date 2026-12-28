import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/database/offline_database.dart';
import '../../../data/models/aggregated_item.dart';
import '../../../data/services/download_service.dart';
import '../../../data/services/sync_service.dart';
import '../../../data/services/remove_watched_service.dart';
import '../../../preference/user_preferences.dart';
import '../../contracts/downloads.dart';
import '../../contracts/media.dart';
import '../../data/media_mapper.dart';
import '../../downloads/mac_original_migration.dart';
import '../../downloads/phone_foreground.dart';
import '../../downloads/phone_transfer_hook.dart';
import '../../downloads/scoped_offline_repository.dart';
import 'phone_mobile_network.dart';
import 'retained_download_bytes.dart';

enum DownloadCategory { series, movie, anime }

enum PhoneDownloadStatus {
  queued,
  waitingWifi,
  downloading,
  paused,
  failed,
  complete,
}

class PhoneDownloadedEntry {
  const PhoneDownloadedEntry({
    required this.itemId,
    required this.title,
    required this.category,
    required this.status,
    required this.bytes,
    this.totalBytes = 0,
    this.bytesPerSecond,
    this.progress = 0,
    this.error,
    this.migrationFailed = false,
    this.shortfallBytes,
    this.seriesId,
    this.seriesTitle,
    this.seasonNumber,
    this.episodeNumber,
    this.posterPath,
    this.thumbPath,
    this.seriesPosterPath,
    this.card,
    this.recordedAt,
    this.subtitleLanguages = const [],
    this.deleteAt,
    this.subtitleNotice,
    this.pendingSync = false,
    this.watched = false,
    this.position = Duration.zero,
  });
  final String itemId, title;
  final DownloadCategory category;
  final PhoneDownloadStatus status;
  final bool migrationFailed;
  final int bytes, totalBytes;

  /// Actual bytes retained on disk, including resumable partial transfers.
  int get retainedBytes => bytes;
  final int? bytesPerSecond, shortfallBytes;
  final double progress;
  final String? error,
      seriesId,
      seriesTitle,
      posterPath,
      thumbPath,
      seriesPosterPath;
  final int? seasonNumber, episodeNumber;
  final List<String> subtitleLanguages;
  final String? subtitleNotice;
  final MediaCard? card;
  final DateTime? recordedAt;
  final DateTime? deleteAt;
  final bool pendingSync;
  final bool watched;
  final Duration position;
}

class PhoneDownloadGroup {
  PhoneDownloadGroup(
    this.id,
    this.title,
    List<PhoneDownloadedEntry> entries, {
    this.seriesPosterPath,
  }) : entries = List.unmodifiable(entries);
  final String id, title;
  final String? seriesPosterPath;
  final List<PhoneDownloadedEntry> entries;
  bool get isSeries => entries.first.seriesId != null;
  int get bytes => entries.fold(0, (sum, e) => sum + e.bytes);
  int get episodeCount => entries.length;
  PhoneDownloadedEntry? get pending {
    final pending = entries.where((e) => e.pendingSync).toList();
    pending.sort(
      (a, b) => (b.recordedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.recordedAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
    );
    return pending.firstOrNull;
  }

  String? get posterPath => seriesPosterPath ?? entries.first.posterPath;
}

/// Platform adapter for Android background download settings (battery
/// optimization & notifications). Kept in logic layer so UI never imports
/// `PhoneDownloadSettings` directly.
class PhoneBackgroundDownloadAdapter {
  const PhoneBackgroundDownloadAdapter({
    this.isSupported,
    this.isIgnoringBatteryOptimizations,
    this.openBatterySettings,
    this.openAppSettings,
    this.notificationsEnabled,
    this.openNotificationSettings,
  });

  final bool Function()? isSupported;
  final Future<bool> Function()? isIgnoringBatteryOptimizations;
  final Future<bool> Function()? openBatterySettings;
  final Future<bool> Function()? openAppSettings;
  final Future<bool> Function()? notificationsEnabled;
  final Future<bool> Function()? openNotificationSettings;

  bool get supported =>
      isSupported != null ? isSupported!() : (!kIsWeb && Platform.isAndroid);

  Future<bool> readBatteryExempt() => isIgnoringBatteryOptimizations != null
      ? isIgnoringBatteryOptimizations!()
      : PhoneDownloadSettings.isIgnoringBatteryOptimizations();

  Future<bool> launchBatterySettings() => openBatterySettings != null
      ? openBatterySettings!()
      : PhoneDownloadSettings.openBatterySettings();

  Future<bool> launchAppSettings() => openAppSettings != null
      ? openAppSettings!()
      : PhoneDownloadSettings.openAppSettings();

  Future<bool> readNotificationsEnabled() => notificationsEnabled != null
      ? notificationsEnabled!()
      : PhoneDownloadSettings.notificationsEnabled();

  Future<bool> launchNotificationSettings() => openNotificationSettings != null
      ? openNotificationSettings!()
      : PhoneDownloadSettings.openNotificationSettings();
}

/// Use current (injected for Android phone, Mac and Windows), listen with
/// ChangeNotifier, read usedBytes/limitBytes/categoryBytes, active/completed,
/// offline/pendingSyncCount, statusFor(itemId), removeWatchedHours/wifiOnly.
/// Actions: download(PlayTarget), enqueueWhenWifi(PlayTarget), pause/resume/
/// retry/delete(itemId), openDownloaded(itemId) -> PlayTarget?; setters
/// setRemoveWatchedHours, setLimitMb, setWifiOnly. Groups expose episode rows;
/// UI need not access Moonfin DB, prefs, services or Emby APIs.
class DownloadsLogic extends ChangeNotifier
    with WidgetsBindingObserver
    implements PhoneDownloadQueue {
  DownloadsLogic({
    required this.client,
    required this.repository,
    required this.service,
    required this.transfer,
    required this.prefs,
    required this.sync,
    required this.isAnime,
    this.canDownload,
    this.supportsWifiOnly = true,
    this.removeWatched,
    @visibleForTesting this.readNativeResumeData,
    @visibleForTesting this.readTimeouts,
    PhoneNetworkMonitor? network,
    PhoneBackgroundDownloadAdapter? backgroundDownloadAdapter,
  }) : network = network ?? ConnectivityPhoneNetworkMonitor.shared,
       _backgroundAdapter =
           backgroundDownloadAdapter ?? const PhoneBackgroundDownloadAdapter();

  static DownloadsLogic? current;
  final bool supportsWifiOnly;
  final MediaServerClient client;
  final PhoneOfflineRepository repository;
  final DownloadService service;
  final PhoneTransferHook transfer;
  final UserPreferences prefs;
  final SyncService sync;
  final RemoveWatchedService? removeWatched;
  final bool? Function(Map<String, dynamic>) isAnime;
  final bool Function()? canDownload;
  final PhoneNetworkMonitor network;
  final PhoneBackgroundDownloadAdapter _backgroundAdapter;
  final Future<List<bgd.ResumeData>> Function()? readNativeResumeData;
  final Future<List<String>?> Function()? readTimeouts;
  late final _mapper = MediaMapper(
    serverUrl: () => client.baseUrl,
    serverId: repository.serverId,
    user: client.userId ?? '',
    token: client.accessToken ?? '',
  );
  MediaCard? _card(Map<String, dynamic> raw) {
    try {
      return _mapper.card(raw);
    } catch (_) {
      return null;
    }
  }

  static const _queueKey = 'EmbyViewDownloadQueued';
  static const _wifiKey = 'EmbyViewDownloadWifi';
  static const _pausedKey = 'EmbyViewDownloadPaused';
  static const _shortfallKey = 'EmbyViewDownloadShortfall';
  static const _bgGuideDismissedPrefKey =
      'embyview_phone_bg_download_guide_dismissed';
  static const _hasStartedDownloadPrefKey =
      'embyview_phone_has_started_download';
  final _jobs = <String, Future<void>>{};
  final _policyIds = <String>{};
  StreamSubscription? _connectivity, _dbChanges;
  PhoneNetworkKind _kind = PhoneNetworkKind.other;
  bool _ready = false;
  bool _closed = false;
  bool _closing = false;
  final _deleting = <String>{};
  bool _refreshAgain = false, _draining = false;
  Future<void>? _refreshFuture;
  bool _lifecycleObserved = false;

  bool _batteryOptimizationExempt = true;
  bool _notificationsEnabled = true;
  bool _backgroundGuideDismissed = false;
  bool _hasStartedDownload = false;

  /// Whether Android background-download battery/notification settings apply.
  bool get supportsBackgroundDownloadSettings => _backgroundAdapter.supported;

  /// Whether the OS currently exempts this app from battery optimization.
  bool get batteryOptimizationExempt => _batteryOptimizationExempt;

  /// Whether OS notifications are currently enabled for this app.
  bool get notificationsEnabled => _notificationsEnabled;

  /// Whether the user has permanently dismissed the downloads-page guide.
  bool get backgroundGuideDismissed => _backgroundGuideDismissed;

  /// Whether the user has ever started a download on this device.
  bool get hasStartedDownload =>
      _hasStartedDownload || active.isNotEmpty || completed.isNotEmpty;

  /// Whether the dismissible battery-optimization tip should show at the top
  /// of the phone Downloads page.
  bool get showBackgroundDownloadBanner =>
      supportsBackgroundDownloadSettings &&
      hasStartedDownload &&
      !_batteryOptimizationExempt &&
      !_backgroundGuideDismissed;

  int usedBytes = 0;
  int? deviceFreeBytes;
  Map<DownloadCategory, int> categoryBytes = const {};
  List<PhoneDownloadedEntry> active = const [];
  List<PhoneDownloadGroup> completed = const [];
  bool get offline => _kind == PhoneNetworkKind.offline;
  int get pendingSyncCount =>
      completed.expand((g) => g.entries).where((e) => e.pendingSync).length;
  bool get hasActiveTransfer => active.any(
        (e) =>
            e.status == PhoneDownloadStatus.downloading ||
            e.status == PhoneDownloadStatus.queued ||
            e.status == PhoneDownloadStatus.waitingWifi,
      );
  double get activeProgress {
    final running = active
        .where((e) => e.status == PhoneDownloadStatus.downloading)
        .toList(growable: false);
    if (running.isEmpty) return 0.0;
    var sumTotal = 0;
    var sumWeighted = 0.0;
    for (final e in running) {
      if (e.totalBytes > 0) {
        sumTotal += e.totalBytes;
        sumWeighted += e.totalBytes * e.progress.clamp(0.0, 1.0);
      }
    }
    if (sumTotal > 0) return (sumWeighted / sumTotal).clamp(0.0, 1.0);
    final avg =
        running.fold<double>(0.0, (s, e) => s + e.progress.clamp(0.0, 1.0)) /
        running.length;
    return avg.clamp(0.0, 1.0);
  }

  int get watchedBytes => completed
      .expand((g) => g.entries)
      .where((e) => e.watched && !e.pendingSync)
      .fold<int>(0, (sum, e) => sum + e.bytes);
  bool get hasWatchedToClear => watchedBytes > 0;
  int get limitMb => prefs.get(UserPreferences.downloadStorageLimitMb);
  int get limitBytes => limitMb * 1024 * 1024;
  int get removeWatchedHours =>
      prefs.get(UserPreferences.downloadRemoveWatchedAfterHours);
  bool get wifiOnly =>
      supportsWifiOnly && prefs.get(UserPreferences.downloadWifiOnly);

  Future<void> start() async {
    // Desktop opts into the agreed rules once. Preserve explicit unlimited /
    // disabled values and leave the phone's existing preferences untouched.
    if (!supportsWifiOnly) {
      if (!prefs.containsPreference(UserPreferences.downloadStorageLimitMb)) {
        await prefs.set(UserPreferences.downloadStorageLimitMb, 40 * 1024);
      }
      if (!prefs.containsPreference(UserPreferences.downloadRemoveWatchedAfterHours)) {
        await prefs.setRemoveWatchedAfterHours(24);
      }
    }
    transfer.refreshNetworkPolicy = () async {
      final kind = await network.currentNetwork();
      if (_closed || _closing) return;
      _kind = kind;
      SyncService.setPhoneOffline(client, offline);
      _changed();
    };
    _kind = await network.currentNetwork();
    if (_closed) return;
    if (_closing) return;
    if (!SyncService.hasPhoneWrites(client))
      SyncService.openPhoneWrites(client);
    SyncService.setPhoneOffline(client, offline);
    await PhoneForeground.restoreTimeouts(repository, read: readTimeouts);
    await service.recoverPhoneSegmentTasks();
    if (_closed || _closing) return;
    _ready = true;
    service.addListener(_changed);
    prefs.addListener(_changed);
    _dbChanges = repository.watchItemChanges().listen((_) => _changed());
    _connectivity = network.onNetworkChanged.listen((kind) {
      if (_closed || _closing) return;
      if (kind != PhoneNetworkKind.offline) transfer.networkRestored();
      _kind = kind;
      SyncService.setPhoneOffline(client, offline);
      _changed();
      unawaited(flushProgress(PhoneSyncSource.network));
    });
    await refresh();
    await _loadBackgroundDownloadPrefs();
    await refreshBackgroundDownloadStatus();
    await _drain();
    if (!_closed && (removeWatched != null || supportsBackgroundDownloadSettings)) {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleObserved = true;
      if (removeWatched != null) {
        unawaited(flushProgress());
      }
    }
  }

  Future<void> _loadBackgroundDownloadPrefs() async {
    if (!supportsBackgroundDownloadSettings) return;
    try {
      final sp = await SharedPreferences.getInstance();
      _backgroundGuideDismissed =
          sp.getBool(_bgGuideDismissedPrefKey) ?? false;
      _hasStartedDownload =
          sp.getBool(_hasStartedDownloadPrefKey) ??
          (active.isNotEmpty || completed.isNotEmpty);
    } catch (_) {}
  }

  Future<void> _markDownloadStarted() async {
    if (_hasStartedDownload) return;
    _hasStartedDownload = true;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_hasStartedDownloadPrefKey, true);
    } catch (_) {}
    if (!_closed && !_closing) notifyListeners();
  }

  /// Refreshes Android battery optimization & notification permission states.
  Future<void> refreshBackgroundDownloadStatus() async {
    if (!supportsBackgroundDownloadSettings || _closed || _closing) return;
    try {
      final exempt = await _backgroundAdapter.readBatteryExempt();
      final notif = await _backgroundAdapter.readNotificationsEnabled();
      if (_closed || _closing) return;
      if (exempt != _batteryOptimizationExempt ||
          notif != _notificationsEnabled) {
        _batteryOptimizationExempt = exempt;
        _notificationsEnabled = notif;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Opens Android battery optimization settings, falling back to app details.
  Future<bool> openBatteryOptimizationSettings() =>
      _openSettingsWithFallback(_backgroundAdapter.launchBatterySettings);

  /// Opens Android notification settings, falling back to app details.
  Future<bool> openNotificationSettings() =>
      _openSettingsWithFallback(_backgroundAdapter.launchNotificationSettings);

  Future<bool> _openSettingsWithFallback(Future<bool> Function() open) async {
    if (!supportsBackgroundDownloadSettings) return false;
    for (final launch in [open, _backgroundAdapter.launchAppSettings]) {
      try {
        if (await launch()) return true;
      } catch (_) {
        // A channel error means this settings page is unavailable.
      }
    }
    return false;
  }

  /// Permanently dismisses the top battery-optimization guide on Downloads page.
  Future<void> dismissBackgroundDownloadBanner() async {
    if (_backgroundGuideDismissed) return;
    _backgroundGuideDismissed = true;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_bgGuideDismissedPrefKey, true);
    } catch (_) {}
    if (!_closed && !_closing) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_closing && !_closed) {
      if (removeWatched != null) unawaited(flushProgress(PhoneSyncSource.resume));
      if (supportsBackgroundDownloadSettings) {
        unawaited(refreshBackgroundDownloadStatus());
      }
    }
  }

  // Enqueue the final position without keeping the player open behind a pass.
  Future<void> localPlaybackStopped() async {
    if (_closing || _closed) return;
    final queued = SyncService.phoneProgressBusy(client);
    final task = flushProgress(PhoneSyncSource.stop);
    if (queued) {
      unawaited(task);
    } else {
      await task;
    }
  }

  void localPlaybackStopFailed(String itemId, Object error) {
    if (_closing || _closed || offline) return;
    sync.phoneStopFailed(
      client,
      serverId: repository.serverId,
      itemId: itemId,
      error: error,
    );
  }

  void _changed() {
    if (_closed || _closing) return;
    // The legacy detail route can also submit a phone-hook task directly.
    final activeIds = {
      ..._jobs.keys,
      for (final entry in service.activeDownloads.entries)
        if (entry.value.isInFlight) entry.key,
    };
    for (final id in _policyIds.difference(activeIds)) {
      service.phoneWifiRequired.remove(id);
      transfer.clearWifiPolicy(id);
      service.setPhoneNetworkBlocked(id, false);
    }
    _policyIds
      ..clear()
      ..addAll(activeIds);
    for (final id in activeIds) {
      final needsWifi = wifiOnly ||
          supportsWifiOnly && service.phoneWifiRequired.contains(id);
      final blocked = offline || needsWifi && _kind != PhoneNetworkKind.wifi;
      transfer.setWifiPolicy(id, needsWifi: needsWifi, blocked: blocked);
      service.setPhoneNetworkBlocked(id, blocked);
    }
    unawaited(refresh());
    unawaited(_drain());
  }

  Future<void> refresh() {
    if (_closed) return Future.value();
    final pending = _refreshFuture;
    if (pending != null) {
      _refreshAgain = true;
      return pending;
    }
    final task = _refresh().whenComplete(() => _refreshFuture = null);
    _refreshFuture = task;
    return task;
  }

  Future<void> _refresh() async {
    do {
      _refreshAgain = false;
      final rows = await repository.getItems();
      final all = await repository.allDeviceRows();
      final nativeResume =
          all.any(
            (r) =>
                r.downloadStatus != 2 &&
                r.localFilePath != null &&
                r.parsedMetadata[evSegmentedDownloadKey] == true,
          )
          ? await _nativeResumeData()
          : const <bgd.ResumeData>[];
      final retained = <(String, String), RetainedDownloadBytes>{};
      final categories = <DownloadCategory, int>{};
      var used = 0;
      for (final row in all.where(_playable)) {
        final disk = await retainedDownloadBytes(
          row,
          nativeResumeData: nativeResume,
        );
        retained[(row.serverId, row.itemId)] = disk;
        final liveInfo = row.serverId == repository.serverId
            ? service.activeDownloads[row.itemId]
            : null;
        final liveInFlight =
            row.downloadStatus != 2 &&
            row.downloadStatus != 3 &&
            liveInfo != null &&
            liveInfo.isInFlight &&
            !liveInfo.isQueued &&
            !offline &&
            !transfer.isPaused(row.itemId) &&
            row.parsedMetadata[_pausedKey] != true;
        final bytes = liveInFlight
            ? math.max(disk.storageBytes, liveInfo.bytesReceived)
            : disk.storageBytes;
        final category = _category(repository.rowToRawData(row), row.type);
        categories.update(category, (v) => v + bytes, ifAbsent: () => bytes);
        used += bytes;
      }
      final running = <PhoneDownloadedEntry>[], done = <PhoneDownloadedEntry>[];
      for (final row in rows.where(_playable)) {
        final raw = repository.rowToRawData(row);
        final info = service.activeDownloads[row.itemId];
        final disk =
            retained[(row.serverId, row.itemId)] ??
            (storageBytes: 0, mediaBytes: 0);
        final totalBytes = (info?.totalBytes ?? 0) > 0
            ? info!.totalBytes
            : row.fileSizeBytes;
        final migrationError = repository.macMigrations[row.itemId]?.error;
        final status = row.downloadStatus == 2
            ? PhoneDownloadStatus.complete
            : migrationError != null ||
              info?.error != null ||
              row.downloadStatus == 3
            ? PhoneDownloadStatus.failed
            : PhoneForeground.android?.waitingFor(row.itemId) == true ||
              transfer.isPaused(row.itemId) || raw[_pausedKey] == true
            ? PhoneDownloadStatus.paused
            : offline
            ? PhoneDownloadStatus.paused
            : _waitForWifi(raw)
            ? PhoneDownloadStatus.waitingWifi
            : info?.isQueued == false
            ? PhoneDownloadStatus.downloading
            : PhoneDownloadStatus.queued;
        final liveActive =
            status == PhoneDownloadStatus.downloading &&
            info != null &&
            info.isInFlight &&
            !info.isQueued;
        final storageBytes = liveActive
            ? math.max(disk.storageBytes, info.bytesReceived)
            : disk.storageBytes;
        final mediaBytes = liveActive
            ? math.max(disk.mediaBytes, info.bytesReceived)
            : disk.mediaBytes;
        final diskProgress = totalBytes > 0
            ? (mediaBytes / totalBytes).clamp(0.0, 0.999)
            : 0.0;
        final liveProgress = liveActive && info.progress > 0
            ? info.progress.clamp(0.0, 0.999)
            : 0.0;
        final entry = PhoneDownloadedEntry(
          itemId: row.itemId,
          title: row.name,
          category: _category(raw, row.type),
          status: status,
          bytes: storageBytes,
          totalBytes: totalBytes,
          bytesPerSecond: info?.bytesPerSecond,
          progress: status == PhoneDownloadStatus.complete
              ? 1
              : math.max(diskProgress, liveProgress),
          migrationFailed: migrationError != null,
          error: migrationError ?? info?.error ?? row.errorMessage,
          shortfallBytes: migrationError != null
              ? null
              : service.phoneStorageShortfalls[row.itemId] ??
                    raw[_shortfallKey] as int?,
          seriesId: row.seriesId,
          seriesTitle: row.seriesName,
          seasonNumber: row.parentIndexNumber,
          episodeNumber: row.indexNumber,
          posterPath: row.posterPath,
          thumbPath: row.thumbPath,
          seriesPosterPath: rows
              .where((r) => r.itemId == row.seriesId && r.type == 'Series')
              .firstOrNull
              ?.posterPath,
          card: _card(raw),
          recordedAt: SyncService.phoneRecordedAt(row),
          subtitleLanguages: [
            for (final s
                in (raw['MediaStreams'] as List? ?? []).whereType<Map>())
              if (s['Type'] == 'Subtitle' && s['Language'] != null)
                s['Language'].toString(),
          ].toSet().toList(),
          deleteAt: _deleteAt(row),
          subtitleNotice: raw[evDownloadSubtitleNoticeKey] as String?,
          pendingSync: !row.progressSynced,
          watched: AggregatedItem.fromOffline(row).isPlayed,
          position: Duration(microseconds: row.playbackPositionTicks ~/ 10),
        );
        (status == PhoneDownloadStatus.complete ? done : running).add(entry);
      }
      final grouped = <String, List<PhoneDownloadedEntry>>{};
      for (final entry in done) {
        grouped
            .putIfAbsent(entry.seriesId ?? entry.itemId, () => [])
            .add(entry);
      }
      if (_closed) return;
      deviceFreeBytes = await service.deviceFreeBytes();
      if (_closed) return;
      usedBytes = used;
      categoryBytes = Map.unmodifiable(categories);
      active = List.unmodifiable(running);
      completed = List.unmodifiable(
        grouped.entries.map((g) {
          g.value.sort(
            (a, b) => (a.seasonNumber ?? 0) != (b.seasonNumber ?? 0)
                ? (a.seasonNumber ?? 0).compareTo(b.seasonNumber ?? 0)
                : (a.episodeNumber ?? 0).compareTo(b.episodeNumber ?? 0),
          );
          return PhoneDownloadGroup(
            g.key,
            g.value.first.seriesTitle ?? g.value.first.title,
            g.value,
            seriesPosterPath: rows
                .where((row) => row.itemId == g.key && row.type == 'Series')
                .firstOrNull
                ?.posterPath,
          );
        }),
      );
      notifyListeners();
    } while (_refreshAgain && !_closed);
  }

  Future<List<bgd.ResumeData>> _nativeResumeData() async {
    if (readNativeResumeData case final read?) return read();
    if (!Platform.isAndroid) return const [];
    // Read only: resume files belong to the native downloader.
    // ignore: invalid_use_of_visible_for_testing_member
    return bgd.FileDownloader().database.storage.retrieveAllResumeData();
  }

  bool _playable(DownloadedItem r) => r.type == 'Episode' || r.type == 'Movie';
  DownloadCategory _category(Map<String, dynamic> raw, String type) =>
      raw['EmbyViewDownloadCategory'] == 'anime' || isAnime(raw) == true
      ? DownloadCategory.anime
      : type == 'Movie'
      ? DownloadCategory.movie
      : DownloadCategory.series;
  bool _waitForWifi(Map<String, dynamic> raw) =>
      (wifiOnly || supportsWifiOnly && raw[_wifiKey] == true) && _kind != PhoneNetworkKind.wifi;
  DateTime? _deleteAt(DownloadedItem row) {
    if (removeWatchedHours < 0 ||
        !row.progressSynced ||
        row.downloadStatus != 2)
      return null;
    final item = AggregatedItem.fromOffline(row);
    final played = item.lastPlayedDate;
    final downloaded = row.downloadedAt;
    final since = DateTime.tryParse(
      prefs.get(UserPreferences.downloadRemoveWatchedSince),
    );
    final kept = prefs.downloadKeptIdsFor(repository.serverId);
    if (!item.isPlayed ||
        played == null ||
        downloaded == null ||
        !played.isAfter(downloaded) ||
        (since != null && !played.isAfter(since)) ||
        kept.contains(row.itemId) ||
        kept.contains(row.seriesId) ||
        row.downloadSource != 'manual')
      return null;
    return played.add(Duration(hours: removeWatchedHours));
  }

  PhoneDownloadedEntry? statusFor(String itemId) => [
    ...active,
    ...completed.expand((g) => g.entries),
  ].where((e) => e.itemId == itemId).firstOrNull;

  Future<DownloadResult> download(PlayTarget target) => _queue(target, false);

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) =>
      _queue(target, true);

  Future<DownloadResult> _queue(PlayTarget target, bool forceWifi) async {
    if (_closed || _closing) {
      return const DownloadResult.failed('下载账号已切换');
    }
    if (canDownload?.call() == false) {
      return const DownloadResult.failed('当前用户没有下载权限');
    }
    final epoch = await repository.generation(target.itemId);
    final old = await repository.getItem(target.itemId);
    if (old?.downloadStatus == 2) return DownloadResult.alreadyDownloaded;
    if (_jobs.containsKey(target.itemId) ||
        old != null && old.downloadStatus != 3) {
      return DownloadResult.queued;
    }
    final Map<String, dynamic> raw;
    try {
      raw = await client.itemsApi.getItem(target.itemId);
    } catch (_) {
      return const DownloadResult.failed('暂时无法取得下载资料，请重试');
    }
    if (_closed || _closing) {
      return const DownloadResult.failed('下载账号已切换');
    }
    if (!const {'Movie', 'Episode'}.contains(raw['Type'])) {
      return const DownloadResult.failed('只能下载影片或单集');
    }
    service.phoneWifiRequired.remove(target.itemId);
    raw[_queueKey] = true;
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      raw[evMacNativeOriginalKey] = true;
    }
    raw[_wifiKey] = supportsWifiOnly && forceWifi;
    raw[evDownloadMediaSourceKey] = target.mediaSourceId;
    var anime = isAnime(raw);
    if (anime == null) {
      try {
        for (final ancestor in await client.itemsApi.getAncestors(
          target.itemId,
        )) {
          anime = isAnime({...raw, 'LibraryId': ancestor['Id']});
          if (anime != null) break;
        }
      } catch (_) {}
    }
    if (anime == true) raw['EmbyViewDownloadCategory'] = 'anime';
    final item = AggregatedItem(
      id: target.itemId,
      serverId: repository.serverId,
      rawData: raw,
    );
    final accepted = await repository.upsertIfGeneration(
      DownloadedItemsCompanion(
        itemId: Value(item.id),
        serverId: Value(repository.serverId),
        type: Value(item.type!),
        name: Value(item.name),
        metadataJson: Value(jsonEncode(raw)),
        downloadStatus: const Value(0),
        seriesId: Value(item.seriesId),
        seriesName: Value(item.seriesName),
        seasonId: Value(item.seasonId),
        indexNumber: Value(item.indexNumber),
        parentIndexNumber: Value(item.parentIndexNumber),
      ),
      epoch,
    );
    if (!accepted) {
      return const DownloadResult.failed('下载作业已变更，请重试');
    }
    if (supportsBackgroundDownloadSettings) {
      await _markDownloadStarted();
      unawaited(refreshBackgroundDownloadStatus());
    }
    await refresh();
    unawaited(_drain());
    return _waitForWifi(raw) ? DownloadResult.waitingWifi : DownloadResult.queued;
  }

  Future<void> _drain() async {
    if (!_ready || _closed || _closing || _draining || offline) return;
    _draining = true;
    try {
      for (final row in await repository.getItems()) {
        if (_closed || _closing) return;
        if (repository.pendingMacMigrations.contains(row.itemId) ||
            _deleting.contains(row.itemId) ||
            _jobs.containsKey(row.itemId) ||
            service.activeDownloads[row.itemId]?.isInFlight == true ||
            row.downloadStatus == 2 ||
            row.downloadStatus == 3)
          continue;
        final raw = repository.rowToRawData(row);
        if (raw[_queueKey] != true && raw[evSegmentedDownloadKey] != true)
          continue;
        if (raw[_pausedKey] == true || transfer.isPaused(row.itemId) || _waitForWifi(raw)) {
          continue;
        }
        service.phoneWifiRequired.remove(row.itemId);
        if (supportsWifiOnly && raw[_wifiKey] == true) {
          service.phoneWifiRequired.add(row.itemId);
        }
        transfer.setWifiPolicy(
          row.itemId,
          needsWifi: wifiOnly || supportsWifiOnly && raw[_wifiKey] == true,
          blocked: false,
        );
        final job = _run(row, raw);
        _jobs[row.itemId] = job;
        unawaited(
          job.whenComplete(() {
            if (!identical(_jobs[row.itemId], job)) return;
            _jobs.remove(row.itemId);
            if (_closing || _closed) return;
            service.phoneWifiRequired.remove(row.itemId);
            _policyIds.remove(row.itemId);
            transfer.clearWifiPolicy(row.itemId);
            service.setPhoneNetworkBlocked(row.itemId, false);
            if (!_closed) _changed();
          }),
        );
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _run(DownloadedItem row, Map<String, dynamic> raw) async {
    await service.downloadItem(
      AggregatedItem.fromOffline(row),
      mediaSourceId: raw[evDownloadMediaSourceKey] as String?,
    );
  }

  Future<void> pause(String id) async {
    await service.setPhonePaused(id, true);
    await repository.patchQueue(id, (raw) => raw[_pausedKey] = true);
    await refresh();
  }

  Future<void> resume(String id) async {
    if (repository.pendingMacMigrations.contains(id)) {
      final migrated = await service.retryMacOriginalMigration(id);
      if (_closing || _closed) return;
      if (!migrated) return refresh();
    }
    await repository.patchQueue(id, (raw) => raw.remove(_pausedKey));
    await service.setPhonePaused(id, false);
    await _drain();
    await refresh();
  }

  Future<void> retry(String id) async {
    if (repository.pendingMacMigrations.contains(id)) return resume(id);
    await repository.beginJob(id);
    await repository.patchQueue(id, (raw) {
      raw.remove(_pausedKey);
      raw.remove(_shortfallKey);
      raw[_queueKey] = true;
    }, status: 0);
    transfer.resume(id);
    await _drain();
    await refresh();
  }

  Future<void> delete(String id) async {
    _deleting.add(id);
    try {
      transfer.resume(id);
      _jobs.remove(id);
      await service.deletePhoneJob(id);
      await refresh();
    } finally {
      service.phoneWifiRequired.remove(id);
      _policyIds.remove(id);
      transfer.clearWifiPolicy(id);
      service.setPhoneNetworkBlocked(id, false);
      _deleting.remove(id);
    }
  }

  /// Manual cleanup ignores the automatic-removal delay/setting. Pending
  /// offline progress stays until synced, so deleting cannot lose a watch.
  /// Returns the number of downloads actually removed from this account.
  Future<int> clearWatched() async {
    if (_closed || _closing) return 0;
    var deleted = 0;
    for (final row in await repository.getItems(onlyCompleted: true)) {
      if (_closed || _closing) break;
      if (!_playable(row) ||
          !row.progressSynced ||
          !AggregatedItem.fromOffline(row).isPlayed)
        continue;
      await delete(row.itemId);
      if (await repository.getItem(row.itemId) == null) deleted++;
    }
    if (deleted > 0) await _wakeStorageFailures();
    await refresh();
    return deleted;
  }

  Future<void> _wakeStorageFailures() async {
    if (_closed || _closing) return;
    for (final row in await repository.getItems()) {
      if (_closed || _closing) return;
      final raw = repository.rowToRawData(row);
      final shortfall =
          service.phoneStorageShortfalls[row.itemId] ??
          raw[_shortfallKey] as int? ??
          0;
      if (row.downloadStatus == 3 &&
          shortfall > 0 &&
          raw[_pausedKey] != true &&
          !transfer.isPaused(row.itemId)) {
        await retry(row.itemId);
      }
    }
  }

  Future<PlayTarget?> openDownloaded(String id) async {
    final row = await repository.getItem(id);
    if (row == null ||
        row.downloadStatus != 2 ||
        row.localFilePath == null ||
        !await File(row.localFilePath!).exists())
      return null;
    return PlayTarget(
      itemId: id,
      startAt: Duration(microseconds: row.playbackPositionTicks ~/ 10),
      seriesId: row.seriesId,
      seasonId: row.seasonId,
      episodeNumber: row.indexNumber,
      mediaSourceId:
          repository.rowToRawData(row)[evDownloadMediaSourceKey] as String?,
    );
  }

  Future<void> setRemoveWatchedHours(int hours) =>
      prefs.setRemoveWatchedAfterHours(hours);
  Future<void> setLimitMb(int mb) =>
      prefs.set(UserPreferences.downloadStorageLimitMb, mb);
  Future<void> setWifiOnly(bool enabled) =>
      prefs.set(UserPreferences.downloadWifiOnly, enabled);

  Future<void> flushProgress([
    PhoneSyncSource source = PhoneSyncSource.startup,
  ]) async {
    try {
      await SyncService.runPhoneOperation(
        client,
        false,
        () async {
          await sync.syncPhoneProgress(client, serverId: repository.serverId);
          if (offline || SyncService.phoneOperationCancelled) return false;
          final deleted =
              await removeWatched?.runSafely(
                client,
                serverId: repository.serverId,
              ) ??
              0;
          if (deleted > 0) {
            await _wakeStorageFailures();
            await refresh();
          }
          return true;
        },
        progressSource: source,
        onClosed: () {
          sync.logClosedProgress(client, source, pendingSyncCount);
        },
      );
    } catch (_) {
      // Failed or cancelled requests retain pending progress.
    }
  }

  void beginClose() {
    if (_closing) return;
    _closing = true;
    SyncService.beginPhoneClose(client);
    service.suspendPhoneDownloads();
  }

  Future<void> close() async {
    beginClose();
    unawaited(_connectivity?.cancel());
    await SyncService.closePhoneWrites(
      client,
      finalFlush: () => flushProgress(PhoneSyncSource.account),
    );
    transfer.dispose();
    dispose();
  }

  @override
  void dispose() {
    if (!_closing) SyncService.cancelPhoneRetries(client);
    transfer.refreshNetworkPolicy = null;
    _closed = true;
    if (_lifecycleObserved) {
      _lifecycleObserved = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    service.removeListener(_changed);
    prefs.removeListener(_changed);
    unawaited(_connectivity?.cancel());
    unawaited(_dbChanges?.cancel());
    if (identical(current, this)) current = null;
    super.dispose();
  }
}
