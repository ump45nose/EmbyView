import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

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
    this.progress,
    this.thumb,
    this.bytes = 0,
  });

  final String id;
  final String title;
  final PhoneDownloadTaskStatus status;
  final String subtitle;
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
    this.segments = const [],
    this.activeTasks = const [],
    this.downloaded = const [],
  });

  final bool offline;
  final int pendingSyncCount;
  final double usedGb;
  final int limitGb;
  final String? limitLabel;
  final double? barCapacityGb;
  final List<PhoneStorageSegment> segments;
  final List<PhoneDownloadTask> activeTasks;
  final List<PhoneDownloadedItem> downloaded;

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
class PhoneDownloadsPage extends StatelessWidget {
  const PhoneDownloadsPage({
    super.key,
    required this.state,
    this.onOpenSettings,
    this.onPauseTask,
    this.onResumeTask,
    this.onRetryTask,
    this.onDeleteTask,
    this.onTapDownloaded,
    this.onTapDownloadedItem,
    this.onDeleteDownloadedItem,
    this.onGoLibrary,
    this.onSelectTabId,
    this.overlay,
  });

  final PhoneDownloadsState state;
  final VoidCallback? onOpenSettings;
  final ValueChanged<PhoneDownloadTask>? onPauseTask;
  final ValueChanged<PhoneDownloadTask>? onResumeTask;
  final ValueChanged<PhoneDownloadTask>? onRetryTask;
  final ValueChanged<PhoneDownloadTask>? onDeleteTask;
  final ValueChanged<MediaCard>? onTapDownloaded;
  final ValueChanged<PhoneDownloadedItem>? onTapDownloadedItem;
  final ValueChanged<PhoneDownloadedItem>? onDeleteDownloadedItem;
  final VoidCallback? onGoLibrary;
  final ValueChanged<String>? onSelectTabId;
  final Widget? overlay;

  Color _zoneColor(EvTheme theme, PhoneStorageZone zone) => switch (zone) {
    PhoneStorageZone.tv => PhoneColors.chart2(theme),
    PhoneStorageZone.movie => PhoneColors.chart5(theme),
    PhoneStorageZone.anime => PhoneColors.chart1(theme),
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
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
              offline: state.offline,
              pendingSyncCount: state.pendingSyncCount,
              limitLabel: state.effectiveLimitLabel,
              onOpenSettings: onOpenSettings,
              onGoLibrary: onGoLibrary,
            )
          else
            SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: PhoneMetrics.tabBarClearance),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 150,
                    child: Stack(
                      children: [
                        if (state.offline)
                          Positioned(
                            left: 16,
                            right: 16,
                            top: 44,
                            child: _OfflineBanner(
                              pendingSyncCount: state.pendingSyncCount,
                            ),
                          )
                        else
                          Positioned(
                            right: PhoneMetrics.topBarPaddingHorizontal,
                            top: PhoneMetrics.topBarPaddingTop,
                            child: EvIconButton(
                              key: const Key('ev_phone_downloads_settings'),
                              icon: EvIcons.gear,
                              size: PhoneMetrics.iconBtnSize,
                              iconSize: 22,
                              semanticLabel: '下载设置',
                              onPressed: onOpenSettings,
                            ),
                          ),
                        Positioned(
                          left: PhoneMetrics.pagePadding,
                          top: 98,
                          child: Text('下载', style: PhoneText.title(theme)),
                        ),
                      ],
                    ),
                  ),
                  // Storage summary + zone-colored bar
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PhoneMetrics.pagePadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              state.usedGb.toStringAsFixed(1),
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
                      ],
                    ),
                  ),
                  // Keep paused transfers visible while the device is offline.
                  if (state.activeTasks.isNotEmpty) ...[
                    const PhoneListHeader(
                      title: '下载中',
                      margin: EdgeInsets.fromLTRB(32, 26, 20, 10),
                    ),
                    PhoneListCard(
                      children: [
                        for (final task in state.activeTasks)
                          _SwipeToDeleteRow(
                            itemKey: ValueKey('dl_active_${task.id}'),
                            onRequestDelete: onDeleteTask == null
                                ? null
                                : () => onDeleteTask!(task),
                            child: _DownloadTaskRow(
                              task: task,
                              onPause: () => onPauseTask?.call(task),
                              onResume: () => onResumeTask?.call(task),
                              onRetry: () => onRetryTask?.call(task),
                              onLongPress: onDeleteTask == null
                                  ? null
                                  : () => onDeleteTask!(task),
                            ),
                          ),
                      ],
                    ),
                  ],
                  // Downloaded items
                  if (state.downloaded.isNotEmpty) ...[
                    const PhoneListHeader(title: '已下载'),
                    PhoneListCard(
                      children: [
                        for (final item in state.downloaded)
                          _SwipeToDeleteRow(
                            itemKey: ValueKey('dl_done_${item.effectiveId}'),
                            onRequestDelete: onDeleteDownloadedItem == null
                                ? null
                                : () => onDeleteDownloadedItem!(item),
                            child: _DownloadedItemRow(
                              item: item,
                              offline: state.offline,
                              onTap: () {
                                if (onTapDownloadedItem != null) {
                                  onTapDownloadedItem!(item);
                                } else {
                                  onTapDownloaded?.call(item.card);
                                }
                              },
                              onLongPress: onDeleteDownloadedItem == null
                                  ? null
                                  : () => onDeleteDownloadedItem!(item),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Drill-down page showing downloaded episodes of a single series.
/// Uses the same list card style as [PhoneDownloadsPage].
class PhoneDownloadedSeriesPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneShellScaffold(
      showTabBar: false,
      offlineDim: offline,
      bottomFadeHeight: 0,
      overlay: overlay,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          SingleChildScrollView(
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
                      EvIconButton(
                        key: const Key('ev_phone_dl_series_back'),
                        icon: EvIcons.left,
                        size: PhoneMetrics.iconBtnSize,
                        iconSize: 22,
                        semanticLabel: '返回',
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
                  margin: EdgeInsets.fromLTRB(32, 22, 20, 10),
                ),
                PhoneListCard(
                  children: [
                    for (final ep in episodes)
                      _SwipeToDeleteRow(
                        itemKey: ValueKey('dl_ep_${ep.id}'),
                        onRequestDelete: onDeleteEpisode == null
                            ? null
                            : () => onDeleteEpisode!(ep),
                        child: _DownloadedEpisodeRow(
                          episode: ep,
                          offline: offline,
                          onTap: () => onTapEpisode?.call(ep),
                          onLongPress: onDeleteEpisode == null
                              ? null
                              : () => onDeleteEpisode!(ep),
                        ),
                      ),
                  ],
                ),
              ],
            ),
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

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.pendingSyncCount});

  final int pendingSyncCount;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final warn = PhoneColors.warning(theme);
    return Container(
      key: const Key('ev_phone_downloads_offline_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: warn.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          EvIcon(EvIcons.airplane, size: 20, color: warn, active: false),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '离线 · 只能看已下载',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(theme, size: 15),
            ),
          ),
          if (pendingSyncCount > 0) ...[
            const SizedBox(width: 8),
            Text(
              '$pendingSyncCount 条进度待回写',
              style: PhoneText.meta(theme, size: 14),
            ),
          ],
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
                  Container(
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
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onLongPress,
  });

  final PhoneDownloadTask task;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final hasProgressBar =
        task.status == PhoneDownloadTaskStatus.active ||
        task.status == PhoneDownloadTaskStatus.paused;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            PhoneThumb(image: task.thumb, width: 96),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(
                      theme,
                      size: 15,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (hasProgressBar) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        height: 6,
                        color: PhoneColors.track(theme),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: (task.progress ?? 0).clamp(0.0, 1.0),
                            heightFactor: 1.0,
                            child: Container(color: theme.ink),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      task.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ] else if (task.status == PhoneDownloadTaskStatus.queued) ...[
                    const SizedBox(height: 4),
                    Row(
                      key: Key('ev_phone_dl_queued_${task.id}'),
                      children: [
                        EvIcon(
                          EvIcons.clock,
                          size: 16,
                          color: PhoneColors.mutedFg(theme),
                          active: false,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          task.subtitle,
                          style: PhoneText.meta(theme, size: 14),
                        ),
                      ],
                    ),
                  ] else if (task.status ==
                      PhoneDownloadTaskStatus.waitingWifi) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        EvIcon(
                          EvIcons.wifi,
                          size: 16,
                          color: PhoneColors.warning(theme),
                          active: false,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          task.subtitle,
                          style: PhoneText.meta(
                            theme,
                            size: 14,
                            color: PhoneColors.warning(theme),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        EvIcon(
                          EvIcons.alert,
                          size: 15,
                          color: PhoneColors.destructive(theme),
                          active: false,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            task.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PhoneText.body(
                              theme,
                              size: 14,
                              color: PhoneColors.destructive(theme),
                              tabular: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (task.status == PhoneDownloadTaskStatus.active) ...[
              const SizedBox(width: 10),
              EvIconButton(
                key: Key('ev_phone_dl_pause_${task.id}'),
                icon: EvIcons.pause,
                size: 40,
                iconSize: 18,
                semanticLabel: '暂停',
                onPressed: onPause,
              ),
            ] else if (task.status == PhoneDownloadTaskStatus.paused) ...[
              const SizedBox(width: 10),
              EvIconButton(
                key: Key('ev_phone_dl_resume_${task.id}'),
                icon: EvIcons.play,
                size: 40,
                iconSize: 18,
                semanticLabel: '继续',
                onPressed: onResume,
              ),
            ] else if (task.status == PhoneDownloadTaskStatus.failed) ...[
              const SizedBox(width: 10),
              EvIconButton(
                key: Key('ev_phone_dl_retry_${task.id}'),
                icon: EvIcons.refresh,
                size: 40,
                iconSize: 18,
                semanticLabel: '重试',
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadedItemRow extends StatelessWidget {
  const _DownloadedItemRow({
    required this.item,
    required this.offline,
    this.onTap,
    this.onLongPress,
  });

  final PhoneDownloadedItem item;
  final bool offline;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      key: Key('ev_phone_dl_item_${item.effectiveId}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PhonePoster(
              image: item.posterImage ?? resolveArtworkImage(item.card.art.poster),
              width: 48,
            ),
            const SizedBox(width: 14),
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
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (offline && item.pendingSync && !item.isSeries)
              SizedBox(
                width: 24,
                height: 72,
                child: Center(
                  child: EvIcon(
                    EvIcons.refresh,
                    size: 20,
                    color: PhoneColors.warning(theme),
                    active: false,
                  ),
                ),
              )
            else if (!offline && item.statusChip != null)
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: PhoneColors.secondary(theme),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      item.statusChip!,
                      maxLines: 1,
                      style: PhoneText.body(theme, size: 14, color: theme.ink),
                    ),
                  ],
                ),
              )
            else if (item.isSeries)
              SizedBox(
                width: 20,
                height: 72,
                child: Center(
                  child: EvIcon(
                    EvIcons.right,
                    size: 18,
                    color: PhoneColors.faint(theme),
                    active: false,
                  ),
                ),
              ),
          ],
        ),
      ),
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
    required this.offline,
    required this.pendingSyncCount,
    required this.limitLabel,
    this.onOpenSettings,
    this.onGoLibrary,
  });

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
        if (offline)
          Positioned(
            left: 16,
            right: 16,
            top: 44,
            child: _OfflineBanner(pendingSyncCount: pendingSyncCount),
          )
        else
          Positioned(
            right: PhoneMetrics.topBarPaddingHorizontal,
            top: PhoneMetrics.topBarPaddingTop,
            child: EvIconButton(
              key: const Key('ev_phone_downloads_settings'),
              icon: EvIcons.gear,
              size: PhoneMetrics.iconBtnSize,
              iconSize: 22,
              semanticLabel: '下载设置',
              onPressed: onOpenSettings,
            ),
          ),
        Positioned(
          left: PhoneMetrics.pagePadding,
          top: 98,
          child: Text('下载', style: PhoneText.title(theme)),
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
