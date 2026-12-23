import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';
import '../../theme/ev_motion.dart';

enum PhoneStorageZone { tv, movie, anime }

@immutable
class PhoneStorageSegment {
  const PhoneStorageSegment({
    required this.zone,
    required this.label,
    required this.gb,
  });

  final PhoneStorageZone zone;
  final String label;
  final double gb;
}

enum PhoneDownloadTaskStatus { queued, active, paused, waitingWifi, failed }

@immutable
class PhoneDownloadTask {
  const PhoneDownloadTask({
    required this.id,
    required this.title,
    required this.status,
    required this.subtitle,
    this.metaLine,
    this.progress,
    this.thumb,
    this.bytes = 0,
  });

  final String id;
  final String title;
  final PhoneDownloadTaskStatus status;
  final String subtitle;
  final String? metaLine;
  final double? progress;
  final ImageProvider<Object>? thumb;
  final int bytes;
}

@immutable
class PhoneDownloadedItem {
  const PhoneDownloadedItem({
    required this.card,
    required this.subtitle,
    this.id,
    this.title,
    this.posterImage,
    this.statusChip,
    this.pendingSync = false,
    this.isSeries = false,
    this.bytes = 0,
    this.episodeCount = 1,
    this.episodes = const [],
  });

  final MediaCard card;
  final String subtitle;
  final String? id;
  final String? title;
  final ImageProvider<Object>? posterImage;
  final String? statusChip;
  final bool pendingSync;
  final bool isSeries;
  final int bytes;
  final int episodeCount;
  final List<PhoneDownloadedEpisodeItem> episodes;

  String get effectiveId => id ?? card.id;
  String get effectiveTitle => title ?? card.title;
}

@immutable
class PhoneDownloadedEpisodeItem {
  const PhoneDownloadedEpisodeItem({
    required this.id,
    required this.title,
    required this.subtitle,
    this.thumb,
    this.statusChip,
    this.pendingSync = false,
    this.bytes = 0,
  });

  final String id;
  final String title;
  final String subtitle;
  final ImageProvider<Object>? thumb;
  final String? statusChip;
  final bool pendingSync;
  final int bytes;
}

/// Immutable state for [PhoneDownloadsPage].
@immutable
class PhoneDownloadsState {
  const PhoneDownloadsState({
    this.offline = false,
    this.pendingSyncCount = 0,
    this.usedGb = 0,
    this.limitGb = 40,
    this.limitLabel,
    this.barCapacityGb,
    this.watchedCleanupBytes = 0,
    this.segments = const [],
    this.activeTasks = const [],
    this.downloaded = const [],
    this.showBackgroundDownloadBanner = false,
  });

  final bool offline;
  final int pendingSyncCount;
  final double usedGb;
  final int limitGb;
  final String? limitLabel;
  final double? barCapacityGb;
  final int watchedCleanupBytes;
  final List<PhoneStorageSegment> segments;
  final List<PhoneDownloadTask> activeTasks;
  final List<PhoneDownloadedItem> downloaded;
  final bool showBackgroundDownloadBanner;

  String get effectiveLimitLabel =>
      limitLabel ?? (limitGb <= 0 ? '不限' : '$limitGb GB');

  double get effectiveBarCapacityGb {
    if (barCapacityGb != null && barCapacityGb! > 0) return barCapacityGb!;
    if (limitGb > 0) return limitGb.toDouble();
    final fallback = usedGb * 4.0;
    return fallback > 40.0 ? fallback : 40.0;
  }

  bool get isEmpty => activeTasks.isEmpty && downloaded.isEmpty;
}

/// Phone downloads page (default / offline / empty).
/// Storage bar is the only place on phone where zone colors are used.
class PhoneDownloadsPage extends StatefulWidget {
  const PhoneDownloadsPage({
    super.key,
    required this.state,
    this.onOpenSettings,
    this.onClearWatched,
    this.onPauseTask,
    this.onResumeTask,
    this.onRetryTask,
    this.onDeleteTask,
    this.onTapDownloaded,
    this.onTapDownloadedItem,
    this.onDeleteDownloadedItem,
    this.onTapDownloadedEpisode,
    this.onDeleteDownloadedEpisode,
    this.expandedSeriesIds = const {},
    this.onToggleExpandSeries,
    this.onGoLibrary,
    this.onSelectTabId,
    this.onTapBackgroundDownloadBanner,
    this.onDismissBackgroundDownloadBanner,
    this.overlay,
  });

  final PhoneDownloadsState state;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onClearWatched;
  final ValueChanged<PhoneDownloadTask>? onPauseTask;
  final ValueChanged<PhoneDownloadTask>? onResumeTask;
  final ValueChanged<PhoneDownloadTask>? onRetryTask;
  final ValueChanged<PhoneDownloadTask>? onDeleteTask;
  final ValueChanged<MediaCard>? onTapDownloaded;
  final ValueChanged<PhoneDownloadedItem>? onTapDownloadedItem;
  final ValueChanged<PhoneDownloadedItem>? onDeleteDownloadedItem;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onTapDownloadedEpisode;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onDeleteDownloadedEpisode;
  final Set<String> expandedSeriesIds;
  final ValueChanged<String>? onToggleExpandSeries;
  final VoidCallback? onGoLibrary;
  final ValueChanged<String>? onSelectTabId;
  final VoidCallback? onTapBackgroundDownloadBanner;
  final VoidCallback? onDismissBackgroundDownloadBanner;
  final Widget? overlay;

  @override
  State<PhoneDownloadsPage> createState() => _PhoneDownloadsPageState();
}

class _PhoneDownloadsPageState extends State<PhoneDownloadsPage> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  String _formatCleanupBytes(int bytes) {
    const gb = 1024.0 * 1024.0 * 1024.0;
    const mb = 1024.0 * 1024.0;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
    return '${(bytes / 1024.0).clamp(1, 999).toStringAsFixed(0)} KB';
  }

  Color _zoneColor(EvTheme theme, PhoneStorageZone zone) => switch (zone) {
    PhoneStorageZone.tv => PhoneColors.chart2(theme),
    PhoneStorageZone.movie => PhoneColors.chart5(theme),
    PhoneStorageZone.anime => PhoneColors.chart1(theme),
  };

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final onOpenSettings = widget.onOpenSettings;
    final onClearWatched = widget.onClearWatched;
    final onPauseTask = widget.onPauseTask;
    final onResumeTask = widget.onResumeTask;
    final onRetryTask = widget.onRetryTask;
    final onDeleteTask = widget.onDeleteTask;
    final onTapDownloaded = widget.onTapDownloaded;
    final onTapDownloadedItem = widget.onTapDownloadedItem;
    final onDeleteDownloadedItem = widget.onDeleteDownloadedItem;
    final onTapDownloadedEpisode = widget.onTapDownloadedEpisode;
    final onDeleteDownloadedEpisode = widget.onDeleteDownloadedEpisode;
    final expandedSeriesIds = widget.expandedSeriesIds;
    final onToggleExpandSeries = widget.onToggleExpandSeries;
    final onGoLibrary = widget.onGoLibrary;
    final onSelectTabId = widget.onSelectTabId;
    final overlay = widget.overlay;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final headerTop = topInset > 0 ? topInset + 16.0 : 52.0;
    final dlGreen = theme.isPaper
        ? const Color(0xFF3E8E41)
        : const Color(0xFF30D158);
    return PhoneShellScaffold(
      activeTabId: PhoneNavIds.downloads,
      onSelectTabId: onSelectTabId,
      offlineDim: state.offline,
      bottomFadeHeight: state.isEmpty ? 0 : 108,
      overlay: overlay,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          if (state.isEmpty)
            _DownloadsEmptyBody(
              headerTop: headerTop,
              offline: state.offline,
              pendingSyncCount: state.pendingSyncCount,
              limitLabel: state.effectiveLimitLabel,
              onOpenSettings: onOpenSettings,
              onGoLibrary: onGoLibrary,
            )
          else
            PhoneScrollOffsetObserver(
              tracker: _scrollOffset,
              child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                PhoneMetrics.pagePadding,
                headerTop,
                PhoneMetrics.pagePadding,
                PhoneMetrics.tabBarClearance,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('下载', style: PhoneText.title(theme)),
                  if (state.showBackgroundDownloadBanner) ...[
                    const SizedBox(height: 12),
                    _BackgroundDownloadGuideBanner(
                      onTap: widget.onTapBackgroundDownloadBanner ??
                          onOpenSettings,
                      onDismiss: widget.onDismissBackgroundDownloadBanner,
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              state.usedGb.toStringAsFixed(1),
                              key: const Key('ev_phone_downloads_used_gb'),
                              style: PhoneText.title(theme, size: 44).copyWith(
                                height: 1.0,
                                fontFeatures: PhoneMetrics.tabularNums,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '/ ${state.effectiveLimitLabel}',
                              style: PhoneText.meta(theme, size: 17),
                            ),
                          ],
                        ),
                      ),
                      EvIconButton(
                        key: const Key('ev_phone_downloads_settings'),
                        icon: EvIcons.gear,
                        size: PhoneMetrics.iconBtnSize,
                        iconSize: 22,
                        semanticLabel: '下载设置',
                        onPressed: onOpenSettings,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _StorageBar(
                    capacityGb: state.effectiveBarCapacityGb,
                    segments: [
                      for (final s in state.segments)
                        (s.gb, _zoneColor(theme, s.zone)),
                    ],
                  ),
                  if (state.segments.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        for (final s in state.segments)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: _zoneColor(theme, s.zone),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${s.label} ${s.gb.toStringAsFixed(1)}',
                                style: PhoneText.body(
                                  theme,
                                  size: 14,
                                  tabular: true,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                  if (state.offline || state.pendingSyncCount > 0) ...[
                    const SizedBox(height: 16),
                    _OfflineBanner(
                      offline: state.offline,
                      pendingSyncCount: state.pendingSyncCount,
                    ),
                  ],
                  // Active download task cards (full-width title & progress bar)
                  if (state.activeTasks.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    for (var i = 0; i < state.activeTasks.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      _DownloadCardShell(
                        child: _SwipeToDeleteRow(
                          itemKey: ValueKey('dl_active_${state.activeTasks[i].id}'),
                          onRequestDelete: onDeleteTask == null
                              ? null
                              : () => onDeleteTask(state.activeTasks[i]),
                          child: _DownloadTaskRow(
                            task: state.activeTasks[i],
                            offline: state.offline,
                            onPause: () => onPauseTask?.call(state.activeTasks[i]),
                            onResume: () => onResumeTask?.call(state.activeTasks[i]),
                            onRetry: () => onRetryTask?.call(state.activeTasks[i]),
                            onDelete: onDeleteTask == null
                                ? null
                                : () => onDeleteTask(state.activeTasks[i]),
                            onLongPress: onDeleteTask == null
                                ? null
                                : () => onDeleteTask(state.activeTasks[i]),
                          ),
                        ),
                      ),
                    ],
                  ],
                  // Downloaded items section
                  if (state.downloaded.isNotEmpty) ...[
                    const SizedBox(height: 26),
                    Row(
                      children: [
                        EvIcon(
                          EvIcons.download,
                          size: 20,
                          color: dlGreen,
                          active: false,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '已下载',
                          style: PhoneText.body(
                            theme,
                            size: 20,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (state.watchedCleanupBytes > 0)
                          Semantics(
                            button: true,
                            label: '清理已看完',
                            child: GestureDetector(
                              key: const Key('ev_phone_dl_clear_watched'),
                              behavior: HitTestBehavior.opaque,
                              onTap: onClearWatched,
                              child: Container(
                                height: 40,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.isPaper
                                      ? theme.fill2
                                      : const Color.fromRGBO(255, 255, 255, 0.06),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: theme.line,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    EvIcon(
                                      EvIcons.trash,
                                      size: 16,
                                      color: theme.ink,
                                      active: false,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '清理已看完 · ${_formatCleanupBytes(state.watchedCleanupBytes)}',
                                      style: PhoneText.body(
                                        theme,
                                        size: 14,
                                        weight: FontWeight.w500,
                                        tabular: true,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    for (var i = 0; i < state.downloaded.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Builder(
                        builder: (_) {
                          final item = state.downloaded[i];
                          final expanded =
                              item.isSeries &&
                              expandedSeriesIds.contains(item.effectiveId);
                          return _DownloadCardShell(
                            child: _SwipeToDeleteRow(
                              itemKey: ValueKey('dl_done_${item.effectiveId}'),
                              onRequestDelete: onDeleteDownloadedItem == null
                                  ? null
                                  : () => onDeleteDownloadedItem(item),
                              child: _DownloadedItemCard(
                                item: item,
                                offline: state.offline,
                                expanded: expanded,
                                onToggleExpand: item.isSeries &&
                                        item.episodes.isNotEmpty
                                    ? () {
                                        if (onToggleExpandSeries != null) {
                                          onToggleExpandSeries(item.effectiveId);
                                        } else {
                                          onTapDownloadedItem?.call(item);
                                        }
                                      }
                                    : null,
                                onPlay: () {
                                  if (item.isSeries &&
                                      item.episodes.isNotEmpty &&
                                      onTapDownloadedEpisode != null) {
                                    onTapDownloadedEpisode(item.episodes.first);
                                  } else if (onTapDownloadedItem != null) {
                                    onTapDownloadedItem(item);
                                  } else {
                                    onTapDownloaded?.call(item.card);
                                  }
                                },
                                onDelete: onDeleteDownloadedItem == null
                                    ? null
                                    : () => onDeleteDownloadedItem(item),
                                onTapEpisode: onTapDownloadedEpisode,
                                onDeleteEpisode: onDeleteDownloadedEpisode,
                                onLongPress: onDeleteDownloadedItem == null
                                    ? null
                                    : () => onDeleteDownloadedItem(item),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ],
              ),
            ),
            ),
          if (!state.isEmpty)
            PhoneTopBarBackdropShield(
              scrollOffsetListenable: _scrollOffset,
              rampStart: 4.0,
              rampDistance: 36.0,
              height: topInset > 0 ? topInset + 24.0 : 44.0,
            ),
        ],
      ),
    );
  }
}

/// Drill-down page showing downloaded episodes of a single series.
/// Uses the same list card style as [PhoneDownloadsPage].
class PhoneDownloadedSeriesPage extends StatefulWidget {
  const PhoneDownloadedSeriesPage({
    super.key,
    required this.seriesTitle,
    required this.summary,
    required this.episodes,
    this.offline = false,
    this.pendingSyncCount = 0,
    this.onBack,
    this.onTapEpisode,
    this.onDeleteEpisode,
    this.overlay,
  });

  final String seriesTitle;
  final String summary;
  final List<PhoneDownloadedEpisodeItem> episodes;
  final bool offline;
  final int pendingSyncCount;
  final VoidCallback? onBack;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onTapEpisode;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onDeleteEpisode;
  final Widget? overlay;

  @override
  State<PhoneDownloadedSeriesPage> createState() =>
      _PhoneDownloadedSeriesPageState();
}

class _PhoneDownloadedSeriesPageState extends State<PhoneDownloadedSeriesPage> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seriesTitle = widget.seriesTitle;
    final summary = widget.summary;
    final episodes = widget.episodes;
    final offline = widget.offline;
    final pendingSyncCount = widget.pendingSyncCount;
    final onBack = widget.onBack;
    final onTapEpisode = widget.onTapEpisode;
    final onDeleteEpisode = widget.onDeleteEpisode;
    final overlay = widget.overlay;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    return PhoneShellScaffold(
      showTabBar: false,
      offlineDim: offline,
      bottomFadeHeight: 0,
      overlay: overlay,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          PhoneScrollOffsetObserver(
            tracker: _scrollOffset,
            child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PhoneMetrics.topBarPaddingHorizontal,
                    PhoneMetrics.topBarPaddingTop,
                    PhoneMetrics.topBarPaddingHorizontal,
                    0,
                  ),
                  child: Row(
                    children: [
                      PhoneBackButton(
                        key: const Key('ev_phone_dl_series_back'),
                        onPressed: onBack,
                      ),
                      if (offline) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: _OfflineBanner(
                            pendingSyncCount: pendingSyncCount,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PhoneMetrics.pagePadding,
                    16,
                    PhoneMetrics.pagePadding,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        seriesTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.title(theme),
                      ),
                      const SizedBox(height: 6),
                      Text(summary, style: PhoneText.meta(theme, size: 15)),
                    ],
                  ),
                ),
                const PhoneListHeader(
                  title: '已下载剧集',
                  margin: EdgeInsets.fromLTRB(20, 22, 20, 10),
                ),
                PhoneListCard(
                  children: [
                    for (final ep in episodes)
                      _SwipeToDeleteRow(
                        itemKey: ValueKey('dl_ep_${ep.id}'),
                        onRequestDelete: onDeleteEpisode == null
                            ? null
                            : () => onDeleteEpisode(ep),
                        child: _DownloadedEpisodeRow(
                          episode: ep,
                          offline: offline,
                          onTap: () => onTapEpisode?.call(ep),
                          onLongPress: onDeleteEpisode == null
                              ? null
                              : () => onDeleteEpisode(ep),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          ),
          PhoneTopBarBackdropShield(
            scrollOffsetListenable: _scrollOffset,
            rampStart: 4.0,
            rampDistance: 36.0,
            height: topInset > 0 ? topInset + 24.0 : 44.0,
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet prompt when a downloaded item's local file is missing.
class PhoneDownloadMissingSheet extends StatelessWidget {
  const PhoneDownloadMissingSheet({
    super.key,
    required this.title,
    this.offline = false,
    this.onRedownload,
    required this.onDismiss,
  });

  final String title;
  final bool offline;
  final VoidCallback? onRedownload;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final warn = PhoneColors.warning(theme);
    return PhoneBottomSheetOverlay(
      onDismiss: onDismiss,
      child: Column(
        key: const Key('ev_phone_download_missing_sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              EvIcon(EvIcons.alert, size: 26, color: warn, active: false),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '这一集的文件不在手机上了',
                      style: PhoneText.body(
                        theme,
                        size: 18,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      offline
                          ? '$title · 联网后可重新下载'
                          : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          if (!offline && onRedownload != null) ...[
            PhoneButton(
              key: const Key('ev_phone_download_missing_redownload'),
              label: '重新下载',
              icon: EvIcons.download,
              style: PhoneButtonStyle.primary,
              height: PhoneMetrics.buttonLargeHeight,
              expand: true,
              onTap: onRedownload,
            ),
            const SizedBox(height: 10),
          ],
          PhoneButton(
            key: const Key('ev_phone_download_missing_close'),
            label: '关闭',
            style: PhoneButtonStyle.plain,
            height: PhoneMetrics.buttonLargeHeight,
            expand: true,
            onTap: onDismiss,
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet confirmation before deleting a downloaded item or active task.
class PhoneDownloadDeleteSheet extends StatelessWidget {
  const PhoneDownloadDeleteSheet({
    super.key,
    required this.title,
    required this.message,
    required this.onConfirm,
    required this.onCancel,
  });

  final String title;
  final String message;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final danger = PhoneColors.destructive(theme);
    return PhoneBottomSheetOverlay(
      onDismiss: onCancel,
      child: Column(
        key: const Key('ev_phone_download_delete_sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              EvIcon(EvIcons.trash, size: 26, color: danger, active: false),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.body(
                        theme,
                        size: 18,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(message, style: PhoneText.meta(theme, size: 14)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          GestureDetector(
            key: const Key('ev_phone_download_delete_confirm'),
            behavior: HitTestBehavior.opaque,
            onTap: onConfirm,
            child: Container(
              height: PhoneMetrics.buttonLargeHeight,
              decoration: BoxDecoration(
                color: danger,
                borderRadius: BorderRadius.circular(
                  PhoneMetrics.buttonLargeHeight / 2,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                '删除',
                style: PhoneText.body(
                  theme,
                  size: 16,
                  weight: FontWeight.w600,
                  color: const Color(0xFFFFFFFF),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          PhoneButton(
            key: const Key('ev_phone_download_delete_cancel'),
            label: '取消',
            style: PhoneButtonStyle.plain,
            height: PhoneMetrics.buttonLargeHeight,
            expand: true,
            onTap: onCancel,
          ),
        ],
      ),
    );
  }
}

class _SwipeToDeleteRow extends StatelessWidget {
  const _SwipeToDeleteRow({
    required this.itemKey,
    required this.child,
    this.onRequestDelete,
  });

  final Key itemKey;
  final Widget child;
  final VoidCallback? onRequestDelete;

  @override
  Widget build(BuildContext context) {
    if (onRequestDelete == null) return child;
    final theme = EvTheme.of(context);
    final danger = PhoneColors.destructive(theme);
    return Dismissible(
      key: itemKey,
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onRequestDelete!();
        return false;
      },
      background: Container(
        color: danger,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EvIcon(
              EvIcons.trash,
              size: 20,
              color: Color(0xFFFFFFFF),
              active: false,
            ),
            const SizedBox(width: 6),
            Text(
              '删除',
              style: PhoneText.body(
                theme,
                size: 15,
                weight: FontWeight.w600,
                color: const Color(0xFFFFFFFF),
              ),
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}

class _DownloadCardShell extends StatelessWidget {
  const _DownloadCardShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: theme.isPaper
              ? theme.fill2
              : const Color.fromRGBO(255, 255, 255, 0.05),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: theme.isPaper
                ? theme.line
                : const Color.fromRGBO(255, 255, 255, 0.08),
            width: 1,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({
    this.offline = true,
    required this.pendingSyncCount,
  });

  final bool offline;
  final int pendingSyncCount;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final warn = PhoneColors.warning(theme);
    final bg = theme.isPaper
        ? warn.withValues(alpha: 0.10)
        : const Color.fromRGBO(255, 255, 255, 0.05);
    return Container(
      key: const Key('ev_phone_downloads_offline_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: offline ? warn.withValues(alpha: 0.35) : theme.line,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          EvIcon(
            offline ? EvIcons.airplane : EvIcons.refresh,
            size: 20,
            color: warn,
            active: false,
          ),
          const SizedBox(width: 10),
          if (offline) ...[
            Text(
              '离线中',
              style: PhoneText.body(
                theme,
                size: 15,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              pendingSyncCount > 0
                  ? '$pendingSyncCount 条观看进度待同步，联网后自动同步到 Emby'
                  : '离线 · 只能看已下载',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.meta(theme, size: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _StorageBar extends StatelessWidget {
  const _StorageBar({
    required this.capacityGb,
    required this.segments,
  });

  final double capacityGb;
  final List<(double gb, Color color)> segments;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final sumGb = segments.fold<double>(0.0, (acc, s) => acc + s.$1);
    final double denom = capacityGb <= 0
        ? (sumGb > 0 ? sumGb * 4.0 : 1.0)
        : (sumGb > capacityGb ? sumGb : capacityGb);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 8,
        color: PhoneColors.track(theme),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final gapTotal = segments.length > 1 ? (segments.length - 1) * 2.0 : 0.0;
            final usableW = (constraints.maxWidth - gapTotal).clamp(0.0, constraints.maxWidth);
            return Row(
              children: [
                for (var i = 0; i < segments.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  AnimatedContainer(
                    duration: PhoneMotion.resolve(context, EvDurations.normal),
                    curve: EvCurves.out,
                    width: (usableW * (segments[i].$1 / denom)).clamp(0.0, usableW),
                    height: 8,
                    color: segments[i].$2,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DownloadTaskRow extends StatelessWidget {
  const _DownloadTaskRow({
    required this.task,
    this.offline = false,
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onDelete,
    this.onLongPress,
  });

  final PhoneDownloadTask task;
  final bool offline;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    // Match `proto.css` `#app.phone .dlrow` cover width (~25% of screen width).
    final coverW = (screenW * 0.25).clamp(88.0, 124.0);
    final progressValue = (task.progress ?? 0).clamp(0.0, 1.0);
    final showBar =
        task.status == PhoneDownloadTaskStatus.active ||
        task.status == PhoneDownloadTaskStatus.paused ||
        task.status == PhoneDownloadTaskStatus.queued ||
        progressValue > 0;
    final subtitleColor = switch (task.status) {
      PhoneDownloadTaskStatus.failed => PhoneColors.destructive(theme),
      PhoneDownloadTaskStatus.waitingWifi => PhoneColors.warning(theme),
      PhoneDownloadTaskStatus.paused when offline => PhoneColors.warning(theme),
      _ => PhoneColors.mutedFg(theme),
    };
    final hasMetaLine = task.metaLine != null && task.metaLine!.isNotEmpty;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PhoneThumb(
              key: Key('ev_phone_dl_thumb_${task.id}'),
              image: task.thumb,
              width: coverW,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Title spans from text left edge to card right edge
                  Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(
                      theme,
                      size: 16,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (hasMetaLine) ...[
                              Text(
                                task.metaLine!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.meta(theme, size: 13),
                              ),
                              const SizedBox(height: 2),
                            ],
                            Text(
                              task.subtitle,
                              key: task.status == PhoneDownloadTaskStatus.queued
                                  ? Key('ev_phone_dl_queued_${task.id}')
                                  : null,
                              maxLines: hasMetaLine ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.body(
                                theme,
                                size: 13,
                                color: subtitleColor,
                                tabular: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!offline &&
                          task.status == PhoneDownloadTaskStatus.active) ...[
                        EvIconButton(
                          key: Key('ev_phone_dl_pause_${task.id}'),
                          icon: EvIcons.pause,
                          size: 38,
                          iconSize: 17,
                          semanticLabel: '暂停',
                          onPressed: onPause,
                        ),
                        const SizedBox(width: 6),
                      ] else if (!offline &&
                          task.status == PhoneDownloadTaskStatus.paused) ...[
                        EvIconButton(
                          key: Key('ev_phone_dl_resume_${task.id}'),
                          icon: EvIcons.play,
                          size: 38,
                          iconSize: 17,
                          semanticLabel: '继续',
                          onPressed: onResume,
                        ),
                        const SizedBox(width: 6),
                      ] else if (task.status ==
                          PhoneDownloadTaskStatus.failed) ...[
                        EvIconButton(
                          key: Key('ev_phone_dl_retry_${task.id}'),
                          icon: EvIcons.refresh,
                          size: 38,
                          iconSize: 17,
                          semanticLabel: '重试',
                          onPressed: onRetry,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (onDelete != null)
                        EvIconButton(
                          key: Key('ev_phone_dl_cancel_${task.id}'),
                          icon: EvIcons.x,
                          size: 38,
                          iconSize: 16,
                          semanticLabel: '取消下载',
                          onPressed: onDelete,
                        ),
                    ],
                  ),
                  // Progress bar placed inside the right column: starts at text
                  // left edge and spans cleanly to card right edge (never across cover).
                  if (showBar) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: Container(
                        key: Key('ev_phone_dl_progress_${task.id}'),
                        height: 4,
                        color: PhoneColors.track(theme),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AnimatedFractionallySizedBox(
                            duration:
                                PhoneMotion.resolve(context, EvDurations.normal),
                            curve: EvCurves.out,
                            widthFactor: progressValue,
                            heightFactor: 1.0,
                            child: Container(
                              color: task.status == PhoneDownloadTaskStatus.failed
                                  ? PhoneColors.destructive(theme)
                                  : theme.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadedItemCard extends StatelessWidget {
  const _DownloadedItemCard({
    required this.item,
    required this.offline,
    required this.expanded,
    this.onToggleExpand,
    this.onPlay,
    this.onDelete,
    this.onTapEpisode,
    this.onDeleteEpisode,
    this.onLongPress,
  });

  final PhoneDownloadedItem item;
  final bool offline;
  final bool expanded;
  final VoidCallback? onToggleExpand;
  final VoidCallback? onPlay;
  final VoidCallback? onDelete;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onTapEpisode;
  final ValueChanged<PhoneDownloadedEpisodeItem>? onDeleteEpisode;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final coverW = (screenW * 0.25).clamp(88.0, 124.0);
    const paperTerracotta = Color(0xFFC6613F);
    final warnBg = theme.isPaper
        ? paperTerracotta.withValues(alpha: 0.14)
        : const Color(0xFF4A3818);
    final warnFg = theme.isPaper ? paperTerracotta : const Color(0xFFE9BA57);
    final playBg = theme.isPaper ? paperTerracotta : theme.ink;
    final playFg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.bg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          key: Key('ev_phone_dl_item_${item.effectiveId}'),
          behavior: HitTestBehavior.opaque,
          onTap: item.isSeries && onToggleExpand != null
              ? onToggleExpand
              : onPlay,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                PhoneThumb(
                  image: item.posterImage ??
                      resolveArtworkImage(item.card.art.landscape) ??
                      resolveArtworkImage(item.card.art.poster),
                  width: coverW,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.effectiveTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.body(
                          theme,
                          size: 16,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: PhoneText.meta(theme, size: 14),
                            ),
                          ),
                          if (item.isSeries) ...[
                            const SizedBox(width: 4),
                            AnimatedRotation(
                              key: Key('ev_phone_dl_chevron_${item.effectiveId}'),
                              turns: expanded ? 0.5 : 0.0,
                              duration: PhoneMotion.resolve(context, EvDurations.normal),
                              curve: PhoneMotion.emphasizedCurve(context),
                              child: EvIcon(
                                EvIcons.down,
                                size: 16,
                                color: PhoneColors.mutedFg(theme),
                                active: false,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!offline && item.statusChip != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: warnBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            item.statusChip!,
                            maxLines: 1,
                            style: PhoneText.body(
                              theme,
                              size: 14,
                              weight: FontWeight.w500,
                              color: warnFg,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: '播放',
                  child: PhonePressScale(
                    child: GestureDetector(
                      key: Key('ev_phone_dl_play_${item.effectiveId}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onPlay,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: playBg,
                        ),
                        alignment: Alignment.center,
                        child: EvIcon(
                          EvIcons.play,
                          size: 18,
                          color: playFg,
                          active: false,
                        ),
                      ),
                    ),
                  ),
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 8),
                  EvIconButton(
                    key: Key('ev_phone_dl_delete_${item.effectiveId}'),
                    icon: EvIcons.trash,
                    size: 44,
                    iconSize: 18,
                    semanticLabel: '删除',
                    onPressed: onDelete,
                  ),
                ],
              ],
            ),
          ),
        ),
        ClipRect(
          child: AnimatedSize(
            duration: PhoneMotion.resolve(context, EvDurations.normal),
            curve: EvCurves.out,
            alignment: Alignment.topCenter,
            child: (expanded && item.episodes.isNotEmpty)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 1,
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        color: theme.line,
                      ),
                      for (final ep in item.episodes)
                        Padding(
                          key: Key('ev_phone_dl_inline_ep_${ep.id}'),
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => onTapEpisode?.call(ep),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ep.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.body(
                                          theme,
                                          size: 14,
                                          weight: FontWeight.w500,
                                          tabular: true,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        ep.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.meta(theme, size: 14),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (!offline && ep.statusChip != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  ep.statusChip!,
                                  style: PhoneText.body(theme, size: 14, color: warnFg),
                                ),
                              ],
                              const SizedBox(width: 8),
                              EvIconButton(
                                key: Key('ev_phone_dl_ep_play_${ep.id}'),
                                icon: EvIcons.play,
                                size: 38,
                                iconSize: 16,
                                semanticLabel: '播放单集',
                                onPressed: () => onTapEpisode?.call(ep),
                              ),
                              if (onDeleteEpisode != null) ...[
                                const SizedBox(width: 6),
                                EvIconButton(
                                  key: Key('ev_phone_dl_ep_delete_${ep.id}'),
                                  icon: EvIcons.trash,
                                  size: 38,
                                  iconSize: 16,
                                  semanticLabel: '删除单集',
                                  onPressed: () => onDeleteEpisode!(ep),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ),
      ],
    );
  }
}

class _DownloadedEpisodeRow extends StatelessWidget {
  const _DownloadedEpisodeRow({
    required this.episode,
    required this.offline,
    this.onTap,
    this.onLongPress,
  });

  final PhoneDownloadedEpisodeItem episode;
  final bool offline;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      key: Key('ev_phone_dl_episode_${episode.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            PhoneThumb(image: episode.thumb, width: 96),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    episode.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(
                      theme,
                      size: 15,
                      weight: FontWeight.w600,
                      tabular: true,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    episode.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ],
              ),
            ),
            if (offline && episode.pendingSync) ...[
              const SizedBox(width: 8),
              EvIcon(
                EvIcons.refresh,
                size: 20,
                color: PhoneColors.warning(theme),
                active: false,
              ),
            ] else if (!offline && episode.statusChip != null) ...[
              const SizedBox(width: 8),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: PhoneColors.secondary(theme),
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Text(
                  episode.statusChip!,
                  maxLines: 1,
                  style: PhoneText.body(theme, size: 14, color: theme.ink),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadsEmptyBody extends StatelessWidget {
  const _DownloadsEmptyBody({
    required this.headerTop,
    required this.offline,
    required this.pendingSyncCount,
    required this.limitLabel,
    this.onOpenSettings,
    this.onGoLibrary,
  });

  final double headerTop;
  final bool offline;
  final int pendingSyncCount;
  final String limitLabel;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onGoLibrary;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Stack(
      children: [
        Positioned(
          left: PhoneMetrics.pagePadding,
          right: PhoneMetrics.pagePadding,
          top: headerTop,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('下载', style: PhoneText.title(theme))),
                  if (!offline)
                    EvIconButton(
                      key: const Key('ev_phone_downloads_settings'),
                      icon: EvIcons.gear,
                      size: PhoneMetrics.iconBtnSize,
                      iconSize: 22,
                      semanticLabel: '下载设置',
                      onPressed: onOpenSettings,
                    ),
                ],
              ),
              if (offline) ...[
                const SizedBox(height: 12),
                _OfflineBanner(pendingSyncCount: pendingSyncCount),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 290,
          child: PhoneEmptyState(
            illustration: EvIcons.illDl,
            illustrationSize: 96,
            title: '还没有下载',
            message: '0 / $limitLabel',
            actions: [
              if (!offline)
                PhoneButton(
                  label: '去片库',
                  icon: EvIcons.zones,
                  style: PhoneButtonStyle.ghost,
                  onTap: onGoLibrary,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dismissible top banner prompting the user to exempt EmbyView from Android
/// battery optimization after their first download starts.
class _BackgroundDownloadGuideBanner extends StatelessWidget {
  const _BackgroundDownloadGuideBanner({
    this.onTap,
    this.onDismiss,
  });

  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final warn = PhoneColors.warning(theme);
    return PhonePressScale(
      enabled: onTap != null,
      pressedScale: 0.97,
      child: GestureDetector(
        key: const Key('ev_phone_downloads_bg_guide_banner'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            color: warn.withValues(alpha: theme.isPaper ? 0.10 : 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: warn.withValues(alpha: theme.isPaper ? 0.35 : 0.40),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: warn,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '后台下载未放行电池优化',
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        weight: FontWeight.w600,
                        color: theme.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '点此去设置放行，锁屏后下载才不会断',
                      style: PhoneText.meta(theme, size: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '去设置',
                style: PhoneText.body(
                  theme,
                  size: 13,
                  weight: FontWeight.w600,
                  color: warn,
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                key: const Key('ev_phone_downloads_bg_guide_dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: EvIcon(
                    EvIcons.x,
                    size: 16,
                    color: PhoneColors.mutedFg(theme),
                    active: false,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
