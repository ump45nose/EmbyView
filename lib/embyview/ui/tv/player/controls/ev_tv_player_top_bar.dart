import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Read-only top bar: title/episode meta, centered buffering capsule, and top-right speed capsule.
class EvTvPlayerTopBar extends StatelessWidget {
  const EvTvPlayerTopBar({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final prefs = controller.services?.preferences;
    if (prefs == null) return _buildWithMode(context, DownloadSpeedDisplayMode.always);
    return StreamBuilder<LocalPreferences>(
      stream: prefs.changes, initialData: prefs.current,
      builder: (ctx, snap) => _buildWithMode(ctx, (snap.data ?? prefs.current).downloadSpeedDisplay),
    );
  }

  Widget _buildWithMode(BuildContext context, DownloadSpeedDisplayMode mode) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: Listenable.merge([controller.surface, controller.snapshot, controller.qaFlags]),
          builder: (_, _) {
            final surface = controller.surface.value;
            if (surface.isLocked ||
                surface.kind == EvTvSurfaceKind.topDrawer ||
                surface.kind == EvTvSurfaceKind.rightPanel ||
                surface.kind == EvTvSurfaceKind.leftPanel ||
                surface.kind == EvTvSurfaceKind.modal) {
              return const SizedBox.shrink();
            }
            final snap = controller.snapshot.value;
            final showTitle = surface.kind == EvTvSurfaceKind.scrub || surface.kind == EvTvSurfaceKind.bottomBar || surface.kind == EvTvSurfaceKind.bottomPopup;
            final isBuffering = snap.phase == PlaybackPhase.buffering;
            final speedBytes = snap.downloadSpeedBytesPerSec;
            final speedText = evFormatDownloadSpeed(speedBytes);
            final showSpeed = speedText != null && (mode == DownloadSpeedDisplayMode.always || (mode == DownloadSpeedDisplayMode.bufferingOnly && isBuffering));
            if (!showTitle && !showSpeed && !isBuffering) return const SizedBox.shrink();

            final item = snap.item;
            final isEp = item?.kind == MediaKind.episode || (item?.episodeNumber ?? snap.target.episodeNumber) != null;
            final mainTitle = isEp && (item?.seriesName?.trim().isNotEmpty == true)
                ? item!.seriesName!.trim()
                : (item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId);
            final meta = _meta(item, snap.target);
            final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.14);

            return Stack(
              key: const Key('ev_tv_player_top_bar'),
              alignment: Alignment.topCenter,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: showTitle ? _titleBlock(mainTitle, meta, theme, scale) : const SizedBox.shrink()),
                  if (showSpeed) ...[
                    SizedBox(width: scale.dp(24)),
                    _speedCapsule(speedBytes ?? 0, speedText, isBuffering, border, theme, tokens, scale),
                  ],
                ]),
                if (isBuffering)
                  Align(
                    alignment: Alignment.topCenter,
                    child: _bufferingCapsule(showSpeed, mode == DownloadSpeedDisplayMode.off ? null : speedText, controller.qaFlags.value.pinTransient, border, theme, tokens, scale),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _titleBlock(String title, ({String primary, String secondary}) meta, EvTheme theme, EvTvScale scale) {
    const sh = [Shadow(color: Color.fromRGBO(0, 0, 0, 0.55), offset: Offset(0, 1), blurRadius: 6)];
    return Column(
      key: const Key('ev_tv_player_top_title_block'),
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, key: const Key('ev_tv_player_title'), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.displayStyle(scale.type.label, color: const Color(0xFFFFFFFF), height: 1.15).copyWith(shadows: sh)),
        if (meta.primary.isNotEmpty || meta.secondary.isNotEmpty) ...[
          SizedBox(height: scale.dp(6)),
          Text.rich(
            TextSpan(children: [
              if (meta.primary.isNotEmpty) TextSpan(text: meta.primary, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF)).copyWith(shadows: sh)),
              if (meta.primary.isNotEmpty && meta.secondary.isNotEmpty) const TextSpan(text: '　'),
              if (meta.secondary.isNotEmpty) TextSpan(text: meta.secondary, style: theme.bodyStyle(scale.type.body, color: const Color.fromRGBO(255, 255, 255, 0.78)).copyWith(shadows: sh)),
            ]),
            key: const Key('ev_tv_player_subtitle_meta'), maxLines: 1, overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  Widget _speedCapsule(int bytes, String text, bool buffering, Color border, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final icColor = buffering ? tokens.accent : bytes <= 0 ? tokens.inkMuted : bytes < 3 * 1024 * 1024 ? tokens.accent : evTvOkColor(theme);
    return DecoratedBox(
      key: const Key('ev_tv_player_speed_capsule'),
      decoration: BoxDecoration(color: tokens.glass, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          EvIcon(EvIcons.download, size: scale.type.icon(scale.type.aux), color: icColor),
          SizedBox(width: scale.dp(8)),
          Text(text, key: const Key('ev_tv_player_speed_text'), maxLines: 1, softWrap: false,
            style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.1).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }

  Widget _bufferingCapsule(bool speedShown, String? speedText, bool pinned, Color border, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final label = speedShown || speedText == null ? '正在缓冲…' : '正在缓冲 · $speedText';
    return DecoratedBox(
      key: const Key('ev_tv_player_buffering_capsule'),
      decoration: BoxDecoration(color: tokens.glass, borderRadius: BorderRadius.circular(999), border: Border.all(color: border)),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _BufferingSpinner(
            size: scale.dp(22), strokeWidth: scale.dp(3), pinned: pinned,
            track: tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.22),
            arc: tokens.accent,
          ),
          SizedBox(width: scale.dp(12)),
          Text(label, key: const Key('ev_tv_player_buffering_text'), maxLines: 1, softWrap: false,
            style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.1).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );
  }

  static ({String primary, String secondary}) _meta(MediaCard? item, PlayTarget target) {
    final epNum = item?.episodeNumber ?? target.episodeNumber;
    if (item?.kind == MediaKind.episode || epNum != null) {
      final sNum = item?.seasonNumber;
      final parts = [if (sNum != null && sNum > 0) '第 $sNum 季', if (epNum != null && epNum > 0) '第 $epNum 集'];
      final raw = item?.title.trim() ?? '';
      return (
        primary: parts.isNotEmpty ? parts.join(' · ') : evPlayerEpisodeMeta(item, target).primary,
        secondary: epNum != null && evIsGenericEpisodeTitle(raw, episodeNumber: epNum) ? '' : raw,
      );
    }
    return evPlayerEpisodeMeta(item, target);
  }
}

class _BufferingSpinner extends StatefulWidget {
  const _BufferingSpinner({required this.size, required this.strokeWidth, required this.track, required this.arc, required this.pinned});
  final double size, strokeWidth;
  final Color track, arc;
  final bool pinned;

  @override
  State<_BufferingSpinner> createState() => _BufferingSpinnerState();
}

class _BufferingSpinnerState extends State<_BufferingSpinner> with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

  @override void initState() { super.initState(); if (!widget.pinned) _ctrl.repeat(); }

  @override
  void didUpdateWidget(_BufferingSpinner old) {
    super.didUpdateWidget(old);
    if (old.pinned != widget.pinned) { widget.pinned ? _ctrl.stop() : _ctrl.repeat(); }
  }

  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _ctrl,
    builder: (_, _) => CustomPaint(size: Size.square(widget.size), painter: _SpinnerPainter(_ctrl.value, widget.strokeWidth, widget.track, widget.arc)),
  );
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter(this.progress, this.strokeWidth, this.track, this.arc);
  final double progress, strokeWidth;
  final Color track, arc;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = (Offset.zero & size).deflate(strokeWidth / 2);
    canvas.drawOval(inset, Paint()..style = PaintingStyle.stroke..strokeWidth = strokeWidth..color = track);
    canvas.drawArc(inset, progress * math.pi * 2, math.pi * 0.72, false, Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeWidth = strokeWidth..color = arc);
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.progress != progress || old.strokeWidth != strokeWidth || old.track != track || old.arc != arc;
}
