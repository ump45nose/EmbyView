import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/components/ev_component_glyphs.dart';
import 'package:moonfin/embyview/ui/components/ev_icon_button.dart';
import 'package:moonfin/embyview/ui/components/ev_play_button.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Desktop and big-screen Downloads page (G7, `proto.css` L2426–2445, L2948–2964,
/// L3172–3184).
///
/// Reads state solely from [EvDownloadsPort] (backed by [DownloadsLogic]) and
/// never touches data facades directly.
class EvDownloadsPage extends StatefulWidget {
  const EvDownloadsPage({
    super.key,
    this.port,
    this.onOpenSettings,
    this.onPlayTarget,
    this.initialExpandedGroupId,
    this.now,
  });

  final EvDownloadsPort? port;
  final VoidCallback? onOpenSettings;
  final void Function(PlayTarget target, CardArtwork art)? onPlayTarget;
  final String? initialExpandedGroupId;
  final DateTime? now;

  @override
  State<EvDownloadsPage> createState() => _EvDownloadsPageState();
}

class _EvDownloadsPageState extends State<EvDownloadsPage> {
  static const Color _kOkGreen = Color(0xFF30D158);
  static const Color _kWarnCinema = Color(0xFFE0A43A);
  static const Color _kWarnPaper = Color(0xFF9A6510);
  static const Color _kErrCinema = Color(0xFFE8604C);
  static const Color _kErrPaper = Color(0xFFC84331);
  static const Color _kTagBgCinema = Color.fromRGBO(245, 177, 76, 0.16);
  static const Color _kTagFgCinema = Color(0xFFF5B14C);
  static const Color _kTagBgPaper = Color.fromRGBO(217, 119, 87, 0.16);
  static const Color _kTagFgPaper = Color(0xFF9A4A26);

  EvDownloadsPort? _port;
  bool _stageCleared = false;
  late String? _expandedGroupId = widget.initialExpandedGroupId;
  bool _clearingWatched = false;
  String? _statusToast;
  Timer? _toastTimer;

  EvDownloadsPort? get _effectivePort =>
      widget.port ?? evCurrentDownloadsPort();

  @override
  void initState() {
    super.initState();
    _bindPort(_effectivePort);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindPort(_effectivePort);
    if (!_stageCleared) {
      _stageCleared = true;
      final scope = EvScope.maybeOf(context);
      if (scope != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          scope.stage.setMode(EvStageMode.ambient);
          scope.stage.setBaseBackdrop(null);
          scope.stage.clearPreviewBackdrop();
          scope.stage.setScrollProgress(0.0);
        });
      }
    }
  }

  @override
  void didUpdateWidget(EvDownloadsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.port, widget.port)) {
      _bindPort(_effectivePort);
    }
  }

  void _bindPort(EvDownloadsPort? next) {
    if (identical(_port, next)) return;
    _port?.removeListener(_onPortChanged);
    _port = next;
    _port?.addListener(_onPortChanged);
  }

  void _onPortChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _port?.removeListener(_onPortChanged);
    _toastTimer?.cancel();
    super.dispose();
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _statusToast = message);
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _statusToast = null);
    });
  }

  Future<void> _handleClearWatched(EvDownloadsPort port) async {
    if (_clearingWatched) return;
    final bytesBefore = port.watchedBytes;
    final hadStorageShortfall = port.active.any(
      (e) =>
          e.status == PhoneDownloadStatus.failed &&
          (e.shortfallBytes ?? 0) > 0,
    );
    setState(() => _clearingWatched = true);
    try {
      final deleted = await port.clearWatched();
      if (!mounted) return;
      if (deleted > 0) {
        final freed = evFormatDownloadBytes(bytesBefore);
        final wakeSuffix = hadStorageShortfall ? ' · 卡住的任务继续下载' : '';
        _showToast('已清理看完的下载 · 腾出 $freed$wakeSuffix');
      }
    } finally {
      if (mounted) setState(() => _clearingWatched = false);
    }
  }

  Future<void> _handlePlayEntry(
    EvDownloadsPort port,
    PhoneDownloadedEntry entry,
  ) async {
    final target = await port.openDownloaded(entry.itemId);
    if (!mounted || target == null) return;
    final art = entry.card?.art ?? const CardArtwork();
    if (widget.onPlayTarget != null) {
      widget.onPlayTarget!(target, art);
      return;
    }
    unawaited(EvPlayer.open(context, target, art: art));
  }

  Future<void> _handleDeleteGroup(
    EvDownloadsPort port,
    PhoneDownloadGroup group,
  ) async {
    final freed = evFormatDownloadBytes(group.bytes);
    for (final entry in group.entries) {
      await port.delete(entry.itemId);
    }
    if (!mounted) return;
    if (_expandedGroupId == group.id) {
      setState(() => _expandedGroupId = null);
    }
    _showToast('已删除离线文件 · 腾出 $freed');
  }

  Future<void> _handleDeleteEpisode(
    EvDownloadsPort port,
    PhoneDownloadedEntry entry,
  ) async {
    final freed = evFormatDownloadBytes(entry.bytes);
    await port.delete(entry.itemId);
    if (!mounted) return;
    final epNum = entry.episodeNumber;
    final label = epNum != null ? '已删除第 $epNum 集' : '已删除离线文件';
    _showToast('$label · 腾出 $freed');
  }

  void _openSettings() {
    if (widget.onOpenSettings != null) {
      widget.onOpenSettings!();
      return;
    }
    EvScope.maybeOf(context)?.shell.onOpenSettings?.call();
  }

  @override
  Widget build(BuildContext context) {
    final port = _port ?? _effectivePort;
    final active = port?.active ?? const <PhoneDownloadedEntry>[];
    final completed = port?.completed ?? const <PhoneDownloadGroup>[];
    final isEmpty = active.isEmpty && completed.isEmpty;

    return EvGutterScope.quiet(
      child: Builder(
        builder: (context) {
          final t = EvTheme.of(context);
          final s = EvScale.of(context);

          return Stack(
      fit: StackFit.expand,
      children: [
        SingleChildScrollView(
          key: const Key('ev_downloads_scroll'),
          padding: EdgeInsets.fromLTRB(
            s.gutter,
            s.rem(6.0),
            s.gutter,
            s.rem(4.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(t, s, port),
              if (port != null && (port.offline || port.pendingSyncCount > 0))
                _buildStatusNote(t, s, port),
              if (active.isNotEmpty) ...[
                _buildActiveSection(t, s, port!, active),
                SizedBox(height: s.rem(2.5)),
              ],
              if (completed.isNotEmpty)
                _buildCompletedSection(t, s, port!, completed),
              if (isEmpty) _buildEmptyState(t, s),
            ],
          ),
        ),
        if (_statusToast != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: s.rem(2.0),
            child: IgnorePointer(
              child: Center(
                child: EvGlass(
                  key: const Key('ev_downloads_toast'),
                  borderRadius: BorderRadius.circular(999),
                  padding: EdgeInsets.symmetric(
                    horizontal: s.rem(1.25),
                    vertical: s.rem(0.625),
                  ),
                  child: Text(
                    _statusToast!,
                    style: t.bodyStyle(
                      s.fontBody,
                      fontWeight: FontWeight.w500,
                      color: t.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
        },
      ),
    );
  }

  Widget _buildHeader(EvTheme t, EvScale s, EvDownloadsPort? port) {
    final usedBytes = port?.usedBytes ?? 0;
    final limitMb = port?.limitMb ?? 40 * 1024;
    final limitBytes = port?.limitBytes ?? limitMb * 1024 * 1024;
    final categories = port?.categoryBytes ?? const <DownloadCategory, int>{};

    final orderedCats = <(DownloadCategory, String, Color)>[
      (DownloadCategory.series, '剧集', t.tv),
      (DownloadCategory.movie, '电影', t.movie),
      (DownloadCategory.anime, '番剧', t.anime),
    ];

    final nonZeroCats = [
      for (final item in orderedCats)
        if ((categories[item.$1] ?? 0) > 0) (item.$1, item.$2, item.$3, categories[item.$1]!),
    ];

    final totalBarBase = limitBytes > 0
        ? math.max(limitBytes, usedBytes)
        : math.max(usedBytes, 1);
    final freeBytes = limitBytes > 0 ? math.max(0, limitBytes - usedBytes) : 0;

    return Padding(
      padding: EdgeInsets.only(bottom: s.rem(2.0)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              '下载',
              style: t.displayStyle(s.font(2.5), height: 1.08),
            ),
          ),
          SizedBox(width: s.rem(2.0)),
          SizedBox(
            key: const Key('ev_downloads_storage'),
            width: s.rem(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      evFormatDownloadGbNumber(usedBytes),
                      style: t
                          .bodyStyle(
                            s.font(2.25),
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                            height: 1.0,
                          )
                          .copyWith(
                            letterSpacing: -s.font(2.25) * 0.02,
                            fontFeatures: const [ui.FontFeature.tabularFigures()],
                          ),
                    ),
                    SizedBox(width: s.rem(0.375)),
                    Expanded(
                      child: Text(
                        '/ ${evFormatStorageLimit(limitMb)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t
                            .bodyStyle(s.fontBody, color: t.ink3)
                            .copyWith(
                              fontFeatures: const [ui.FontFeature.tabularFigures()],
                            ),
                      ),
                    ),
                    EvIconButton(
                      key: const Key('ev_downloads_settings_btn'),
                      icon: EvIcons.gear,
                      tooltip: '下载设置',
                      size: s.rem(2.5),
                      iconSize: s.rem(1.125),
                      onImage: false,
                      onPressed: _openSettings,
                    ),
                  ],
                ),
                SizedBox(height: s.rem(0.5)),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    key: const Key('ev_downloads_storage_bar'),
                    height: s.rem(0.5),
                    child: nonZeroCats.isEmpty
                        ? ColoredBox(color: t.fill2)
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < nonZeroCats.length; i++) ...[
                                if (i > 0) const SizedBox(width: 2),
                                Expanded(
                                  flex: math.max(
                                    1,
                                    ((nonZeroCats[i].$4 / totalBarBase) * 1000)
                                        .round(),
                                  ),
                                  child: ColoredBox(color: nonZeroCats[i].$3),
                                ),
                              ],
                              if (freeBytes > 0) ...[
                                const SizedBox(width: 2),
                                Expanded(
                                  flex: math.max(
                                    1,
                                    ((freeBytes / totalBarBase) * 1000).round(),
                                  ),
                                  child: ColoredBox(color: t.fill2),
                                ),
                              ],
                            ],
                          ),
                  ),
                ),
                if (nonZeroCats.isNotEmpty) ...[
                  SizedBox(height: s.rem(0.5)),
                  Wrap(
                    spacing: s.rem(1.0),
                    runSpacing: s.rem(0.375),
                    children: [
                      for (final cat in nonZeroCats)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: s.rem(0.5),
                              height: s.rem(0.5),
                              decoration: BoxDecoration(
                                color: cat.$3,
                                shape: BoxShape.circle,
                              ),
                            ),
                            SizedBox(width: s.rem(0.375)),
                            Text(
                              '${cat.$2} ${evFormatDownloadGbNumber(cat.$4)}',
                              style: t
                                  .bodyStyle(s.fontAux, color: t.ink2)
                                  .copyWith(
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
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
        ],
      ),
    );
  }

  Widget _buildStatusNote(EvTheme t, EvScale s, EvDownloadsPort port) {
    final warnColor = t.isPaper ? _kWarnPaper : _kWarnCinema;
    final pending = port.pendingSyncCount;
    final headline = port.offline ? '离线中' : '$pending 条观看进度待同步';
    final detail = port.offline
        ? (pending > 0
            ? '$pending 条观看进度待同步（联网后自动同步到 Emby）'
            : '已离线 · 可播放已下载内容')
        : '联网后自动同步到 Emby';

    return Padding(
      padding: EdgeInsets.only(bottom: s.rem(1.25)),
      child: Align(
        alignment: Alignment.centerLeft,
        child: EvGlass(
          key: const Key('ev_downloads_status_note'),
          borderRadius: BorderRadius.circular(999),
          padding: EdgeInsets.fromLTRB(
            s.rem(0.875),
            s.rem(0.45),
            s.rem(1.125),
            s.rem(0.45),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(
                EvIcons.warn,
                size: s.rem(1.125),
                color: warnColor,
              ),
              SizedBox(width: s.rem(0.5)),
              Text(
                headline,
                style: t.bodyStyle(
                  s.fontBody,
                  fontWeight: FontWeight.w600,
                  color: t.ink,
                ),
              ),
              SizedBox(width: s.rem(0.625)),
              Text(
                detail,
                style: t.bodyStyle(
                  s.fontAux,
                  fontWeight: FontWeight.w500,
                  color: t.ink3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveSection(
    EvTheme t,
    EvScale s,
    EvDownloadsPort port,
    List<PhoneDownloadedEntry> active,
  ) {
    return Column(
      key: const Key('ev_downloads_active_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < active.length; i++) ...[
          if (i > 0) SizedBox(height: s.rem(0.75)),
          _buildActiveRow(t, s, port, active[i]),
        ],
      ],
    );
  }

  Widget _buildActiveRow(
    EvTheme t,
    EvScale s,
    EvDownloadsPort port,
    PhoneDownloadedEntry entry,
  ) {
    final warnColor = t.isPaper ? _kWarnPaper : _kWarnCinema;
    final errColor = t.isPaper ? _kErrPaper : _kErrCinema;
    final pct = (entry.progress.clamp(0.0, 1.0) * 100).round();
    final isFailed = entry.status == PhoneDownloadStatus.failed;
    final isDownloading = entry.status == PhoneDownloadStatus.downloading;
    final isPaused = entry.status == PhoneDownloadStatus.paused;
    final shortfall = entry.shortfallBytes;

    final String statusText;
    final Color statusColor;
    if (isFailed) {
      if (entry.migrationFailed) {
        final err = entry.error?.trim() ?? '';
        statusText = err.isNotEmpty ? err : '旧版下载迁移失败，请重试';
      } else if (shortfall != null && shortfall > 0) {
        statusText = '空间不足 · 差 ${evFormatDownloadGbNumber(shortfall)} GB';
      } else {
        final err = entry.error?.trim() ?? '';
        statusText = err.isNotEmpty ? err : '下载失败';
      }
      statusColor = errColor;
    } else if (port.offline) {
      statusText = '已暂停 · 等网络';
      statusColor = warnColor;
    } else if (isDownloading) {
      final speed = evFormatDownloadSpeed(entry.bytesPerSecond ?? 0);
      statusText = speed.isNotEmpty ? '$pct%　$speed' : '$pct%';
      statusColor = t.ink2;
    } else if (isPaused) {
      statusText = pct > 0 ? '已暂停 · $pct%' : '已暂停';
      statusColor = t.ink2;
    } else if (port.supportsWifiOnly &&
        entry.status == PhoneDownloadStatus.waitingWifi) {
      statusText = '等待 Wi-Fi';
      statusColor = warnColor;
    } else {
      statusText = '排队中';
      statusColor = t.ink2;
    }

    final showProgress =
        isDownloading || isPaused || (port.offline && entry.progress > 0);
    final progressValue = showProgress ? entry.progress.clamp(0.0, 1.0) : 0.0;
    final title = (entry.seriesTitle?.trim().isNotEmpty ?? false)
        ? entry.seriesTitle!.trim()
        : entry.title;
    final sub = evFormatActiveSubtitle(entry);
    final btnSize = s.rem(s.isBig ? 2.5 : 2.5);

    final showActionBtn = !port.offline || (isFailed && entry.migrationFailed);

    return Container(
      key: Key('ev_dl_active_row_${entry.itemId}'),
      padding: EdgeInsets.fromLTRB(
        s.rem(0.75),
        s.rem(0.75),
        s.rem(1.0),
        s.rem(0.75),
      ),
      decoration: BoxDecoration(
        color: t.fill,
        borderRadius: BorderRadius.circular(s.rem(1.0)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final reservedWidth =
              s.rem(9.0) +
              s.rem(1.25) +
              s.rem(1.0) +
              s.rem(0.875) +
              btnSize +
              (showActionBtn ? btnSize + s.rem(0.5) : 0.0);
          final available = math.max(0.0, constraints.maxWidth - reservedWidth);
          final statusMaxWidth = math.min(s.rem(22.0), available * 0.45);
          final statusMinWidth = math.min(s.rem(8.0), statusMaxWidth);

          return Row(
            children: [
              _DownloadThumb(
                image: evResolveDownloadThumb(entry),
                width: s.rem(9.0),
                radius: s.rem(0.5),
              ),
              SizedBox(width: s.rem(1.25)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStyle(
                        s.fontLabel,
                        fontWeight: FontWeight.w600,
                        color: t.ink,
                      ),
                    ),
                    if (sub.isNotEmpty) ...[
                      SizedBox(height: s.rem(0.25)),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyStyle(s.fontAux, color: t.ink3),
                      ),
                    ],
                    SizedBox(height: s.rem(0.5)),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: s.rem(28.0)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: s.rem(0.25),
                          child: LayoutBuilder(
                            builder: (_, box) => Stack(
                              fit: StackFit.expand,
                              children: [
                                ColoredBox(color: t.fill2),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 240),
                                    width: box.maxWidth * progressValue,
                                    color: t.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: s.rem(1.0)),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: statusMinWidth,
                  maxWidth: statusMaxWidth,
                ),
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  textAlign: TextAlign.right,
                  style: t
                      .bodyStyle(
                        s.font(0.875),
                        fontWeight: isFailed || port.offline
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: statusColor,
                      )
                      .copyWith(
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                ),
              ),
              SizedBox(width: s.rem(0.875)),
              if (showActionBtn) ...[
                if (isFailed)
                  EvIconButton(
                    key: Key('ev_dl_retry_${entry.itemId}'),
                    icon: EvIcons.retry,
                    tooltip: '重试',
                    size: btnSize,
                    onImage: false,
                    onPressed: () => unawaited(port.retry(entry.itemId)),
                  )
                else if (isDownloading)
                  EvIconButton(
                    key: Key('ev_dl_pause_${entry.itemId}'),
                    icon: EvIcons.pause,
                    tooltip: '暂停',
                    size: btnSize,
                    onImage: false,
                    onPressed: () => unawaited(port.pause(entry.itemId)),
                  )
                else
                  EvIconButton(
                    key: Key('ev_dl_resume_${entry.itemId}'),
                    icon: EvIcons.play,
                    tooltip: '继续',
                    size: btnSize,
                    onImage: false,
                    onPressed: () => unawaited(port.resume(entry.itemId)),
                  ),
                SizedBox(width: s.rem(0.5)),
              ],
              EvIconButton(
                key: Key('ev_dl_cancel_${entry.itemId}'),
                icon: EvIcons.x,
                tooltip: '取消',
                size: btnSize,
                onImage: false,
                onPressed: () => unawaited(port.delete(entry.itemId)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompletedSection(
    EvTheme t,
    EvScale s,
    EvDownloadsPort port,
    List<PhoneDownloadGroup> completed,
  ) {
    final watchedBytes = port.watchedBytes;
    return Column(
      key: const Key('ev_downloads_completed_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: s.rem(1.0)),
          child: Row(
            children: [
              EvIcon(
                EvIcons.download,
                size: s.rem(1.25),
                color: _kOkGreen,
              ),
              SizedBox(width: s.rem(0.5)),
              Text(
                '已下载',
                style: t.shelfStyle(s.font(1.25)),
              ),
              const Spacer(),
              if (watchedBytes > 0)
                _ClearWatchedButton(
                  key: const Key('ev_downloads_clear_watched_btn'),
                  label: '清理已看完 · ${evFormatDownloadBytes(watchedBytes)}',
                  busy: _clearingWatched,
                  onPressed: () => unawaited(_handleClearWatched(port)),
                ),
            ],
          ),
        ),
        for (var i = 0; i < completed.length; i++) ...[
          if (i > 0) SizedBox(height: s.rem(0.75)),
          _buildCompletedGroup(t, s, port, completed[i]),
        ],
      ],
    );
  }

  Widget _buildCompletedGroup(
    EvTheme t,
    EvScale s,
    EvDownloadsPort port,
    PhoneDownloadGroup group,
  ) {
    final entries = group.entries;
    if (entries.isEmpty) return const SizedBox.shrink();
    final first = entries.first;
    final canExpand = group.isSeries && entries.length > 1;
    final isOpen = canExpand && _expandedGroupId == group.id;
    final subtitle = evFormatCompletedSubtitle(group);

    final allWatched = entries.every((e) => e.watched);
    DateTime? earliestDeleteAt;
    for (final e in entries) {
      if (e.deleteAt != null &&
          (earliestDeleteAt == null || e.deleteAt!.isBefore(earliestDeleteAt))) {
        earliestDeleteAt = e.deleteAt;
      }
    }
    final deleteTag = port.removeWatchedHours >= 0
        ? evFormatDeleteTag(earliestDeleteAt, now: widget.now)
        : null;
    final showSeenCheck =
        allWatched && deleteTag == null && port.removeWatchedHours < 0;

    final primaryEntry = group.pending ?? first;
    final rowRadius = s.rem(1.0);
    final btnSize = s.rem(2.5);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: Key('ev_dl_done_row_${group.id}'),
          padding: EdgeInsets.fromLTRB(
            s.rem(0.75),
            s.rem(0.75),
            s.rem(1.0),
            s.rem(0.75),
          ),
          decoration: BoxDecoration(
            color: t.fill,
            borderRadius: isOpen
                ? BorderRadius.vertical(top: Radius.circular(rowRadius))
                : BorderRadius.circular(rowRadius),
          ),
          child: Row(
            children: [
              _DownloadThumb(
                image: evResolveDownloadThumb(
                  first,
                  seriesPosterPath: group.seriesPosterPath,
                ),
                width: s.rem(9.0),
                radius: s.rem(0.5),
              ),
              SizedBox(width: s.rem(1.25)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      group.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStyle(
                        s.fontLabel,
                        fontWeight: FontWeight.w600,
                        color: t.ink,
                      ),
                    ),
                    SizedBox(height: s.rem(0.25)),
                    if (canExpand)
                      _ExpandEpisodesButton(
                        key: Key('ev_dl_expand_${group.id}'),
                        label: subtitle,
                        expanded: isOpen,
                        onPressed: () {
                          setState(() {
                            _expandedGroupId = isOpen ? null : group.id;
                          });
                        },
                      )
                    else
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyStyle(s.fontAux, color: t.ink3),
                      ),
                  ],
                ),
              ),
              if (deleteTag != null) ...[
                SizedBox(width: s.rem(0.75)),
                Container(
                  key: Key('ev_dl_tag_${group.id}'),
                  padding: EdgeInsets.symmetric(
                    horizontal: s.rem(0.75),
                    vertical: s.rem(0.3125),
                  ),
                  decoration: BoxDecoration(
                    color: t.isPaper ? _kTagBgPaper : _kTagBgCinema,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    deleteTag,
                    style: t.bodyStyle(
                      s.fontAux,
                      fontWeight: FontWeight.w600,
                      color: t.isPaper ? _kTagFgPaper : _kTagFgCinema,
                    ),
                  ),
                ),
              ] else if (showSeenCheck) ...[
                SizedBox(width: s.rem(0.75)),
                EvIcon(
                  EvIcons.check,
                  size: s.rem(1.125),
                  color: t.ink2,
                ),
              ],
              SizedBox(width: s.rem(0.875)),
              EvPlayButton(
                key: Key('ev_dl_play_${group.id}'),
                tooltip: '播放离线文件',
                onImage: false,
                onPressed: () => unawaited(_handlePlayEntry(port, primaryEntry)),
              ),
              SizedBox(width: s.rem(0.5)),
              EvIconButton(
                key: Key('ev_dl_delete_${group.id}'),
                tooltip: '删除离线文件',
                size: btnSize,
                onImage: false,
                iconBuilder: (_, color, size) =>
                    EvTrashGlyph(size: size, color: color),
                onPressed: () => unawaited(_handleDeleteGroup(port, group)),
              ),
            ],
          ),
        ),
        if (isOpen)
          Container(
            key: Key('ev_dl_episodes_${group.id}'),
            padding: EdgeInsets.fromLTRB(
              s.rem(10.75),
              s.rem(0.25),
              s.rem(1.0),
              s.rem(0.75),
            ),
            decoration: BoxDecoration(
              color: t.fill,
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(rowRadius),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ep in entries) _buildEpisodeRow(t, s, port, ep),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildEpisodeRow(
    EvTheme t,
    EvScale s,
    EvDownloadsPort port,
    PhoneDownloadedEntry ep,
  ) {
    final code = evEpisodeCode(ep);
    final epSize = evFormatDownloadBytes(ep.bytes);
    final epBtnSize = s.rem(2.25);

    return Container(
      key: Key('ev_dl_ep_${ep.itemId}'),
      padding: EdgeInsets.symmetric(vertical: s.rem(0.5)),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: s.rem(4.0),
            child: Text(
              code.isNotEmpty ? code : '单集',
              style: t
                  .bodyStyle(
                    s.fontAux,
                    fontWeight: FontWeight.w600,
                    color: t.ink3,
                  )
                  .copyWith(
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
            ),
          ),
          SizedBox(width: s.rem(0.875)),
          Expanded(
            child: Text(
              ep.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyStyle(s.fontBody, color: t.ink),
            ),
          ),
          SizedBox(width: s.rem(0.875)),
          Text(
            epSize,
            style: t
                .bodyStyle(s.fontAux, color: t.ink3)
                .copyWith(
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
          ),
          SizedBox(width: s.rem(0.875)),
          EvIconButton(
            key: Key('ev_dl_ep_play_${ep.itemId}'),
            icon: EvIcons.play,
            tooltip: '播放离线文件',
            size: epBtnSize,
            iconSize: s.rem(0.95),
            onImage: false,
            onPressed: () => unawaited(_handlePlayEntry(port, ep)),
          ),
          SizedBox(width: s.rem(0.5)),
          EvIconButton(
            key: Key('ev_dl_ep_delete_${ep.itemId}'),
            tooltip: '删除这一集',
            size: epBtnSize,
            iconSize: s.rem(0.95),
            onImage: false,
            iconBuilder: (_, color, size) =>
                EvTrashGlyph(size: size, color: color),
            onPressed: () => unawaited(_handleDeleteEpisode(port, ep)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(EvTheme t, EvScale s) {
    return Padding(
      key: const Key('ev_downloads_empty'),
      padding: EdgeInsets.symmetric(vertical: s.rem(8.0)),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(
              EvIcons.download,
              size: s.rem(2.5),
              color: t.ink4,
            ),
            SizedBox(height: s.rem(1.0)),
            Text(
              '还没有下载',
              style: t.shelfStyle(s.font(1.25), color: t.ink2),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadThumb extends StatelessWidget {
  const _DownloadThumb({
    required this.image,
    required this.width,
    required this.radius,
  });

  final ImageProvider<Object>? image;
  final double width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final height = width * 9 / 16;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: image != null
            ? Image(
                image: image!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(color: t.cardBg),
              )
            : ColoredBox(
                color: t.cardBg,
                child: Center(
                  child: EvIcon(
                    EvIcons.film,
                    size: height * 0.42,
                    color: t.ink4,
                  ),
                ),
              ),
      ),
    );
  }
}

class _ClearWatchedButton extends StatefulWidget {
  const _ClearWatchedButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  State<_ClearWatchedButton> createState() => _ClearWatchedButtonState();
}

class _ClearWatchedButtonState extends State<_ClearWatchedButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final showFocus = _focused && EvFocusModality.isKeyboardMode(context);
    final fg = showFocus ? t.indFg : t.ink;
    final bg = showFocus
        ? t.indBg
        : (_hovered ? t.fill3 : t.fill2);

    return Semantics(
      button: true,
      label: widget.label,
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (widget.busy || !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onPressed();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.busy ? null : widget.onPressed,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: s.rem(2.25),
              padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: showFocus ? t.indBg : t.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvTrashGlyph(size: s.rem(0.95), color: fg),
                  SizedBox(width: s.rem(0.45)),
                  Text(
                    widget.label,
                    style: t.bodyStyle(
                      s.fontAux,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandEpisodesButton extends StatefulWidget {
  const _ExpandEpisodesButton({
    super.key,
    required this.label,
    required this.expanded,
    required this.onPressed,
  });

  final String label;
  final bool expanded;
  final VoidCallback onPressed;

  @override
  State<_ExpandEpisodesButton> createState() => _ExpandEpisodesButtonState();
}

class _ExpandEpisodesButtonState extends State<_ExpandEpisodesButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final showFocus = _focused && EvFocusModality.isKeyboardMode(context);
    final fg = showFocus ? t.indFg : (_hovered ? t.ink : t.ink3);
    final bg = showFocus
        ? t.indBg
        : (_hovered ? t.fill2 : const Color(0x00000000));

    return Semantics(
      button: true,
      label: widget.expanded ? '${widget.label}，收起单集' : '${widget.label}，展开单集',
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.375),
                vertical: s.rem(0.125),
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(s.rem(0.375)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStyle(s.fontAux, color: fg),
                    ),
                  ),
                  SizedBox(width: s.rem(0.25)),
                  AnimatedRotation(
                    turns: widget.expanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: EvCurves.out,
                    child: EvIcon(
                      EvIcons.down,
                      size: s.rem(0.875),
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
