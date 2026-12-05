import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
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

enum PhoneDownloadTaskStatus { active, waitingWifi, failed }

@immutable
class PhoneDownloadTask {
  const PhoneDownloadTask({
    required this.id,
    required this.title,
    required this.status,
    required this.subtitle,
    this.progress,
    this.thumb,
  });

  final String id;
  final String title;
  final PhoneDownloadTaskStatus status;
  final String subtitle;
  final double? progress;
  final ImageProvider<Object>? thumb;
}

@immutable
class PhoneDownloadedItem {
  const PhoneDownloadedItem({
    required this.card,
    required this.subtitle,
    this.statusChip,
    this.pendingSync = false,
  });

  final MediaCard card;
  final String subtitle;
  final String? statusChip;
  final bool pendingSync;
}

/// Immutable state for [PhoneDownloadsPage].
@immutable
class PhoneDownloadsState {
  const PhoneDownloadsState({
    this.offline = false,
    this.pendingSyncCount = 0,
    this.usedGb = 0,
    this.limitGb = 40,
    this.segments = const [],
    this.activeTasks = const [],
    this.downloaded = const [],
  });

  final bool offline;
  final int pendingSyncCount;
  final double usedGb;
  final int limitGb;
  final List<PhoneStorageSegment> segments;
  final List<PhoneDownloadTask> activeTasks;
  final List<PhoneDownloadedItem> downloaded;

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
    this.onRetryTask,
    this.onTapDownloaded,
    this.onGoLibrary,
    this.onSelectTab,
  });

  final PhoneDownloadsState state;
  final VoidCallback? onOpenSettings;
  final ValueChanged<PhoneDownloadTask>? onPauseTask;
  final ValueChanged<PhoneDownloadTask>? onRetryTask;
  final ValueChanged<MediaCard>? onTapDownloaded;
  final VoidCallback? onGoLibrary;
  final ValueChanged<PhoneTab>? onSelectTab;

  Color _zoneColor(EvTheme theme, PhoneStorageZone zone) => switch (zone) {
    PhoneStorageZone.tv => PhoneColors.chart2(theme),
    PhoneStorageZone.movie => PhoneColors.chart5(theme),
    PhoneStorageZone.anime => PhoneColors.chart1(theme),
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneShellScaffold(
      currentTab: PhoneTab.downloads,
      onSelectTab: onSelectTab,
      downloadBadge: 0,
      offlineDim: state.offline,
      bottomFadeHeight: state.isEmpty ? 0 : 80,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          if (state.isEmpty)
            _DownloadsEmptyBody(
              limitGb: state.limitGb,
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
                            child: _OfflineBanner(pendingSyncCount: state.pendingSyncCount),
                          )
                        else
                          Positioned(
                            right: PhoneMetrics.topBarPaddingHorizontal,
                            top: PhoneMetrics.topBarPaddingTop,
                            child: PhoneIconButton(
                              icon: EvIcons.gear,
                              semanticLabel: '下载设置',
                              onTap: onOpenSettings,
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
                    padding: const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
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
                              '/ ${state.limitGb} GB',
                              style: PhoneText.meta(theme, size: 17),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _StorageBar(
                          limitGb: state.limitGb,
                          segments: [
                            for (final s in state.segments)
                              (s.gb, _zoneColor(theme, s.zone)),
                          ],
                        ),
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
                    ),
                  ),
                  // Active tasks (online only)
                  if (!state.offline && state.activeTasks.isNotEmpty) ...[
                    const PhoneListHeader(
                      title: '下载中',
                      margin: EdgeInsets.fromLTRB(32, 26, 20, 10),
                    ),
                    PhoneListCard(
                      children: [
                        for (final task in state.activeTasks)
                          _DownloadTaskRow(
                            task: task,
                            onPause: () => onPauseTask?.call(task),
                            onRetry: () => onRetryTask?.call(task),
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
                          _DownloadedItemRow(
                            item: item,
                            offline: state.offline,
                            onTap: () => onTapDownloaded?.call(item.card),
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

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.pendingSyncCount});

  final int pendingSyncCount;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final warn = PhoneColors.warning(theme);
    return Container(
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
              style: PhoneText.body(theme, size: 15),
            ),
          ),
          if (pendingSyncCount > 0)
            Text(
              '$pendingSyncCount 条进度待回写',
              style: PhoneText.meta(theme, size: 14),
            ),
        ],
      ),
    );
  }
}

class _StorageBar extends StatelessWidget {
  const _StorageBar({
    required this.limitGb,
    required this.segments,
  });

  final int limitGb;
  final List<(double gb, Color color)> segments;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final total = limitGb <= 0 ? 1.0 : limitGb.toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        height: 8,
        color: PhoneColors.track(theme),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            return Row(
              children: [
                for (var i = 0; i < segments.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Container(
                    width: (maxW * (segments[i].$1 / total)).clamp(0.0, maxW),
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
    this.onRetry,
  });

  final PhoneDownloadTask task;
  final VoidCallback? onPause;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Padding(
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
                  style: PhoneText.body(theme, size: 15, weight: FontWeight.w600),
                ),
                if (task.status == PhoneDownloadTaskStatus.active) ...[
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
                  Text(task.subtitle, style: PhoneText.meta(theme, size: 14)),
                ] else if (task.status == PhoneDownloadTaskStatus.waitingWifi) ...[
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
            PhoneIconButton(
              icon: EvIcons.pause,
              size: 40,
              iconSize: 18,
              glass: false,
              semanticLabel: '暂停',
              onTap: onPause,
            ),
          ] else if (task.status == PhoneDownloadTaskStatus.failed) ...[
            const SizedBox(width: 10),
            PhoneIconButton(
              icon: EvIcons.refresh,
              size: 40,
              iconSize: 18,
              glass: false,
              semanticLabel: '重试',
              onTap: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class _DownloadedItemRow extends StatelessWidget {
  const _DownloadedItemRow({
    required this.item,
    required this.offline,
    this.onTap,
  });

  final PhoneDownloadedItem item;
  final bool offline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PhonePoster(
              image: resolveArtworkImage(item.card.art.poster),
              width: 48,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.card.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(theme, size: 16, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (offline && item.pendingSync)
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
            else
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

class _DownloadsEmptyBody extends StatelessWidget {
  const _DownloadsEmptyBody({
    required this.limitGb,
    this.onOpenSettings,
    this.onGoLibrary,
  });

  final int limitGb;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onGoLibrary;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Stack(
      children: [
        Positioned(
          right: PhoneMetrics.topBarPaddingHorizontal,
          top: PhoneMetrics.topBarPaddingTop,
          child: PhoneIconButton(
            icon: EvIcons.gear,
            semanticLabel: '下载设置',
            onTap: onOpenSettings,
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
            message: '0 / $limitGb GB',
            actions: [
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
