import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/downloads.dart';
import '../../../contracts/media.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/downloads/phone_mobile_network.dart';
import '../../shell/ev_menu_channel.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../network/phone_wifi_ask_sheet.dart';
import 'phone_downloads_mapping.dart';
import 'phone_downloads_page.dart';

PhoneStorageZone _mapCategory(DownloadCategory category) => switch (category) {
  DownloadCategory.series => PhoneStorageZone.tv,
  DownloadCategory.movie => PhoneStorageZone.movie,
  DownloadCategory.anime => PhoneStorageZone.anime,
};

PhoneDownloadEntryStatus _mapStatus(PhoneDownloadStatus status) =>
    switch (status) {
      PhoneDownloadStatus.queued => PhoneDownloadEntryStatus.queued,
      PhoneDownloadStatus.waitingWifi => PhoneDownloadEntryStatus.waitingWifi,
      PhoneDownloadStatus.downloading => PhoneDownloadEntryStatus.downloading,
      PhoneDownloadStatus.paused => PhoneDownloadEntryStatus.paused,
      PhoneDownloadStatus.failed => PhoneDownloadEntryStatus.failed,
      PhoneDownloadStatus.complete => PhoneDownloadEntryStatus.complete,
    };

PhoneDownloadEntryRecord _mapEntry(PhoneDownloadedEntry entry) =>
    PhoneDownloadEntryRecord(
      itemId: entry.itemId,
      title: entry.title,
      zone: _mapCategory(entry.category),
      status: _mapStatus(entry.status),
      bytes: entry.retainedBytes,
      totalBytes: entry.totalBytes,
      bytesPerSecond: entry.bytesPerSecond,
      progress: entry.progress,
      error: entry.error,
      shortfallBytes: entry.shortfallBytes,
      seriesId: entry.seriesId,
      seriesTitle: entry.seriesTitle,
      seasonNumber: entry.seasonNumber,
      episodeNumber: entry.episodeNumber,
      posterPath: entry.posterPath,
      thumbPath: entry.thumbPath,
      seriesPosterPath: entry.seriesPosterPath,
      card: entry.card,
      subtitleLanguages: entry.subtitleLanguages,
      subtitleNotice: entry.subtitleNotice,
      deleteAt: entry.deleteAt,
      pendingSync: entry.pendingSync,
      position: entry.position,
    );

/// Adapter binding [DownloadsLogic] to [PhoneDownloadsPort].
class DownloadsLogicPort implements PhoneDownloadsPort {
  DownloadsLogicPort(this.logic);

  final DownloadsLogic logic;

  @override
  void addListener(VoidCallback listener) => logic.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => logic.removeListener(listener);

  @override
  int get usedBytes => logic.usedBytes;

  @override
  int get limitBytes => logic.limitBytes;

  @override
  int get limitMb => logic.limitMb;

  @override
  int? get deviceFreeBytes => logic.deviceFreeBytes;

  @override
  Map<PhoneStorageZone, int> get zoneBytes => {
    for (final e in logic.categoryBytes.entries) _mapCategory(e.key): e.value,
  };

  @override
  List<PhoneDownloadEntryRecord> get active => [
    for (final e in logic.active) _mapEntry(e),
  ];

  @override
  List<PhoneDownloadGroupRecord> get completed => [
    for (final g in logic.completed)
      PhoneDownloadGroupRecord(
        id: g.id,
        title: g.title,
        seriesPosterPath: g.seriesPosterPath,
        entries: [for (final e in g.entries) _mapEntry(e)],
      ),
  ];

  @override
  bool get offline => logic.offline;

  @override
  int get pendingSyncCount => logic.pendingSyncCount;

  @override
  int get removeWatchedHours => logic.removeWatchedHours;

  @override
  bool get wifiOnly => logic.wifiOnly;

  @override
  Future<DownloadResult> download(PlayTarget target) => logic.download(target);

  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) =>
      logic.enqueueWhenWifi(target);

  @override
  Future<void> pause(String itemId) => logic.pause(itemId);

  @override
  Future<void> resume(String itemId) => logic.resume(itemId);

  @override
  Future<void> retry(String itemId) => logic.retry(itemId);

  @override
  Future<void> delete(String itemId) => logic.delete(itemId);

  @override
  Future<int> clearWatched() => logic.clearWatched();

  @override
  Future<PlayTarget?> openDownloaded(String itemId) =>
      logic.openDownloaded(itemId);

  @override
  Future<void> setRemoveWatchedHours(int hours) =>
      logic.setRemoveWatchedHours(hours);

  @override
  Future<void> setLimitMb(int mb) => logic.setLimitMb(mb);

  @override
  Future<void> setWifiOnly(bool enabled) => logic.setWifiOnly(enabled);
}

class _PendingDelete {
  const _PendingDelete({
    required this.title,
    required this.message,
    required this.itemIds,
  });

  final String title;
  final String message;
  final List<String> itemIds;
}

class _MissingItem {
  const _MissingItem({required this.itemId, required this.title});

  final String itemId;
  final String title;
}

/// Stateful wiring view connecting [DownloadsLogic] (or an injected
/// [PhoneDownloadsPort]) to [PhoneDownloadsPage] and [PhoneDownloadedSeriesPage].
class PhoneDownloadsView extends StatefulWidget {
  const PhoneDownloadsView({
    super.key,
    this.logic,
    this.port,
    this.networkMonitor,
    this.now,
    this.forceOffline = false,
    this.onOpenSettings,
    this.onOpenBackgroundDownloadSettings,
    this.onPlayTarget,
    this.onGoLibrary,
    this.onSelectTabId,
    this.onNotice,
  });

  final DownloadsLogic? logic;
  final PhoneDownloadsPort? port;
  final PhoneNetworkMonitor? networkMonitor;
  final DateTime Function()? now;
  final bool forceOffline;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenBackgroundDownloadSettings;
  final Future<void> Function(PlayTarget target, {CardArtwork? art})?
      onPlayTarget;
  final VoidCallback? onGoLibrary;
  final ValueChanged<String>? onSelectTabId;
  final ValueChanged<String>? onNotice;

  @override
  State<PhoneDownloadsView> createState() => _PhoneDownloadsViewState();
}

class _PhoneDownloadsViewState extends State<PhoneDownloadsView>
    with PhoneRouteAware {
  PhoneDownloadsPort? _port;
  String? _selectedSeriesId;
  final Set<String> _expandedSeriesIds = <String>{};
  _PendingDelete? _pendingDelete;
  _MissingItem? _missingItem;
  _MissingItem? _pendingWifiRedownload;
  Object? _menuToken;
  Widget? _shownPage;

  PhoneNetworkMonitor get _networkMonitor =>
      widget.networkMonitor ?? ConnectivityPhoneNetworkMonitor.shared;

  @override
  void initState() {
    super.initState();
    _bindPort();
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleBack() : false,
      restorePrevious: true,
    );
  }

  // A sheet left open does not wait for the next visit.
  @override
  void onRouteHidden() {
    _pendingDelete = null;
    _missingItem = null;
    _pendingWifiRedownload = null;
    _shownPage = null;
  }

  @override
  void onRouteShown() {}

  void _bindPort() {
    if (widget.port != null) {
      _port = widget.port;
    } else {
      final logic = widget.logic ?? DownloadsLogic.current;
      _port = logic == null ? null : DownloadsLogicPort(logic);
    }
  }

  @override
  void didUpdateWidget(PhoneDownloadsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.port != widget.port || oldWidget.logic != widget.logic) {
      _bindPort();
    }
  }

  @override
  void dispose() {
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
      _menuToken = null;
    }
    super.dispose();
  }

  bool _handleBack() {
    if (routeHidden) return false;
    if (_pendingWifiRedownload != null) {
      setState(() => _pendingWifiRedownload = null);
      return true;
    }
    if (_missingItem != null) {
      setState(() => _missingItem = null);
      return true;
    }
    if (_pendingDelete != null) {
      setState(() => _pendingDelete = null);
      return true;
    }
    if (_selectedSeriesId != null) {
      setState(() => _selectedSeriesId = null);
      return true;
    }
    return false;
  }

  Future<void> _openItem(
    String itemId, {
    required String title,
    CardArtwork? art,
  }) async {
    final port = _port;
    if (port == null) return;
    final target = await port.openDownloaded(itemId);
    if (!mounted) return;
    if (target == null) {
      setState(() {
        _missingItem = _MissingItem(itemId: itemId, title: title);
      });
      return;
    }
    await widget.onPlayTarget?.call(target, art: art);
  }

  Future<void> _requestRedownloadMissing() async {
    final missing = _missingItem;
    final port = _port;
    setState(() => _missingItem = null);
    if (missing == null || port == null || port.offline) return;
    final network = await _networkMonitor.currentNetwork();
    if (!mounted) return;
    if (network == PhoneNetworkKind.cellular) {
      setState(() => _pendingWifiRedownload = missing);
      return;
    }
    await port.delete(missing.itemId);
    await port.download(PlayTarget(itemId: missing.itemId));
  }

  Future<void> _confirmWifiRedownload({required bool waitWifi}) async {
    final pending = _pendingWifiRedownload;
    final port = _port;
    setState(() => _pendingWifiRedownload = null);
    if (pending == null || port == null) return;
    await port.delete(pending.itemId);
    final target = PlayTarget(itemId: pending.itemId);
    if (waitWifi) {
      await port.enqueueWhenWifi(target);
    } else {
      await port.download(target);
    }
  }

  void _requestDeleteTask(PhoneDownloadTask task) {
    setState(() {
      _pendingDelete = _PendingDelete(
        title: '删除「${task.title}」？',
        message: '将取消下载并清理已下载数据',
        itemIds: [task.id],
      );
    });
  }

  void _requestDeleteGroup(PhoneDownloadedItem item, PhoneDownloadsPort port) {
    final group = port.completed
        .where((g) => g.id == item.effectiveId)
        .firstOrNull;
    final ids = group != null
        ? [for (final e in group.entries) e.itemId]
        : [item.effectiveId];
    final message = item.isSeries
        ? '将删除 ${item.episodeCount} 集，释放 ${formatDownloadBytes(item.bytes)} 本地空间'
        : '将释放 ${formatDownloadBytes(item.bytes)} 本地空间';
    setState(() {
      _pendingDelete = _PendingDelete(
        title: '删除「${item.effectiveTitle}」？',
        message: message,
        itemIds: ids,
      );
    });
  }

  void _requestDeleteEpisode(PhoneDownloadedEpisodeItem ep) {
    setState(() {
      _pendingDelete = _PendingDelete(
        title: '删除「${ep.title}」？',
        message: '将释放 ${formatDownloadBytes(ep.bytes)} 本地空间',
        itemIds: [ep.id],
      );
    });
  }

  Future<void> _confirmDelete() async {
    final pending = _pendingDelete;
    final port = _port;
    setState(() => _pendingDelete = null);
    if (pending == null || port == null) return;
    for (final id in pending.itemIds) {
      await port.delete(id);
    }
    widget.onNotice?.call('已删除本地下载');
  }

  Future<void> _clearWatched(PhoneDownloadsPort port) async {
    var expectedFreedBytes = 0;
    for (final group in port.completed) {
      for (final entry in group.entries) {
        if (entry.deleteAt != null) {
          expectedFreedBytes += entry.bytes;
        }
      }
    }
    final removed = await port.clearWatched();
    if (removed <= 0) return;
    final msg = expectedFreedBytes > 0
        ? '已清理已看完 · ${formatDownloadBytes(expectedFreedBytes)}'
        : '已清理 $removed 项已看完';
    widget.onNotice?.call(msg);
  }

  void _toggleExpandSeries(String seriesId) {
    setState(() {
      if (_expandedSeriesIds.contains(seriesId)) {
        _expandedSeriesIds.remove(seriesId);
      } else {
        _expandedSeriesIds.add(seriesId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final port = _port;
    if (port == null) {
      return PhoneDownloadsPage(
        state: const PhoneDownloadsState(limitGb: 40),
        onOpenSettings: widget.onOpenSettings,
        onGoLibrary: widget.onGoLibrary,
        onSelectTabId: widget.onSelectTabId,
      );
    }

    return PopScope(
      canPop: routeHidden ||
          _pendingWifiRedownload == null &&
              _missingItem == null &&
              _pendingDelete == null &&
              _selectedSeriesId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: ListenableBuilder(
        listenable: port,
        builder: (context, _) {
          // Progress ticks do not redraw a page nobody sees.
          final shown = _shownPage;
          if (routeHidden && shown != null) return shown;
          final Widget? overlay;
          if (_pendingWifiRedownload != null) {
            overlay = PhoneBottomSheetOverlay(
              onDismiss: () => setState(() => _pendingWifiRedownload = null),
              child: PhoneWifiAskSheetContent(
                data: PhoneWifiAskSheetData(
                  title: '正在用移动网络',
                  subtitle: port.wifiOnly ? '设置 · 只用 Wi-Fi 下载' : '当前使用移动网络',
                  playAnywayLabel: '这次照样下',
                  queueDownloadLabel: '加入下载 · 连上 Wi-Fi 再下',
                ),
                onPlayAnyway: () =>
                    unawaited(_confirmWifiRedownload(waitWifi: false)),
                onQueueDownload: () =>
                    unawaited(_confirmWifiRedownload(waitWifi: true)),
                onCancel: () => setState(() => _pendingWifiRedownload = null),
              ),
            );
          } else if (_missingItem != null) {
            overlay = PhoneDownloadMissingSheet(
              title: _missingItem!.title,
              offline: port.offline,
              onRedownload: () => unawaited(_requestRedownloadMissing()),
              onDismiss: () => setState(() => _missingItem = null),
            );
          } else if (_pendingDelete != null) {
            overlay = PhoneDownloadDeleteSheet(
              title: _pendingDelete!.title,
              message: _pendingDelete!.message,
              onConfirm: () => unawaited(_confirmDelete()),
              onCancel: () => setState(() => _pendingDelete = null),
            );
          } else {
            overlay = null;
          }

          final selectedGroup = _selectedSeriesId == null
              ? null
              : port.completed
                  .where((g) => g.id == _selectedSeriesId && g.isSeries)
                  .firstOrNull;
          if (selectedGroup != null && selectedGroup.entries.isNotEmpty) {
            final episodes = mapPhoneDownloadedEpisodes(
              group: selectedGroup,
              offline: port.offline,
              now: widget.now?.call(),
            );
            return _shownPage = PhoneDownloadedSeriesPage(
              seriesTitle: selectedGroup.title,
              summary:
                  '${selectedGroup.episodeCount} 集 · ${formatDownloadBytes(selectedGroup.bytes)}',
              episodes: episodes,
              offline: port.offline,
              pendingSyncCount: port.pendingSyncCount,
              onBack: () => setState(() => _selectedSeriesId = null),
              onTapEpisode: (ep) {
                final match = selectedGroup.entries
                    .where((e) => e.itemId == ep.id)
                    .firstOrNull;
                unawaited(
                  _openItem(ep.id, title: ep.title, art: match?.card?.art),
                );
              },
              onDeleteEpisode: _requestDeleteEpisode,
              overlay: overlay,
            );
          }

          final effectiveOffline = widget.forceOffline || port.offline;
          final showBgBanner = port is DownloadsLogicPort
              ? port.logic.showBackgroundDownloadBanner
              : false;
          final state = mapPhoneDownloadsState(
            offline: effectiveOffline,
            pendingSyncCount: port.pendingSyncCount,
            usedBytes: port.usedBytes,
            limitMb: port.limitMb,
            deviceFreeBytes: port.deviceFreeBytes,
            zoneBytes: port.zoneBytes,
            active: port.active,
            completed: port.completed,
            now: widget.now?.call(),
            showBackgroundDownloadBanner: showBgBanner,
          );
          return _shownPage = PhoneDownloadsPage(
            state: state,
            onOpenSettings: widget.onOpenSettings,
            onTapBackgroundDownloadBanner:
                widget.onOpenBackgroundDownloadSettings ??
                widget.onOpenSettings,
            onDismissBackgroundDownloadBanner: port is DownloadsLogicPort
                ? () => unawaited(port.logic.dismissBackgroundDownloadBanner())
                : null,
            onClearWatched: () => unawaited(_clearWatched(port)),
            onPauseTask: (t) => unawaited(port.pause(t.id)),
            onResumeTask: (t) => unawaited(port.resume(t.id)),
            onRetryTask: (t) => unawaited(port.retry(t.id)),
            onDeleteTask: _requestDeleteTask,
            expandedSeriesIds: _expandedSeriesIds,
            onToggleExpandSeries: _toggleExpandSeries,
            onTapDownloadedItem: (item) {
              if (item.isSeries) {
                setState(() => _selectedSeriesId = item.effectiveId);
              } else {
                unawaited(
                  _openItem(
                    item.effectiveId,
                    title: item.effectiveTitle,
                    art: item.card.art,
                  ),
                );
              }
            },
            onDeleteDownloadedItem: (item) => _requestDeleteGroup(item, port),
            onTapDownloadedEpisode: (ep) {
              final match = port.completed
                  .expand((g) => g.entries)
                  .where((e) => e.itemId == ep.id)
                  .firstOrNull;
              unawaited(
                _openItem(ep.id, title: ep.title, art: match?.card?.art),
              );
            },
            onDeleteDownloadedEpisode: _requestDeleteEpisode,
            onGoLibrary: widget.onGoLibrary,
            onSelectTabId: widget.onSelectTabId,
            overlay: overlay,
          );
        },
      ),
    );
  }
}
