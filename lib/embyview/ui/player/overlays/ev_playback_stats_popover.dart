import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';

/// Top-right technical playback statistics popover anchored below the player
/// tech pill. Expands with a spring scale + fade motion and supports both
/// Cinema (frosted dark glass + 1px top highlight) and Paper (`#FAF9F5` + fine
/// `#E8E6DC` border) themes.
class EvPlaybackStatsPopover extends StatefulWidget {
  const EvPlaybackStatsPopover({
    super.key,
    required this.open,
    required this.snapshot,
    this.panelOpen = false,
    required this.onClose,
  });

  final bool open;
  final PlaybackSnapshot snapshot;
  final bool panelOpen;
  final VoidCallback onClose;

  @override
  State<EvPlaybackStatsPopover> createState() => _EvPlaybackStatsPopoverState();
}

class _EvPlaybackStatsPopoverState extends State<EvPlaybackStatsPopover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final CurvedAnimation _fade, _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 180),
      value: widget.open ? 1.0 : 0.0,
    );
    _fade = CurvedAnimation(
      parent: _ctrl,
      curve: EvCurves.soft,
      reverseCurve: EvCurves.soft,
    );
    _scale = CurvedAnimation(
      parent: _ctrl,
      curve: EvCurves.spring,
      reverseCurve: EvCurves.soft,
    );
    _ctrl.addStatusListener(_onAnimStatus);
  }

  void _onAnimStatus(AnimationStatus status) {
    if (mounted && status == AnimationStatus.dismissed) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(EvPlaybackStatsPopover old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _ctrl.value = widget.open ? 1.0 : 0.0;
      } else if (widget.open) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onAnimStatus);
    _fade.dispose();
    _scale.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  static String? _formatOrigin(MediaOrigin? origin) => switch (origin) {
    MediaOrigin.direct115 => '115 网盘直连',
    MediaOrigin.nasLocal => '本地片库',
    null => null,
  };

  static String? _formatTrackSource(PlaybackTrackSource? src) => switch (src) {
    PlaybackTrackSource.embedded => '内嵌',
    PlaybackTrackSource.embyExternal => '外挂',
    PlaybackTrackSource.nas => 'NAS 本地',
    PlaybackTrackSource.online => '在线下载',
    PlaybackTrackSource.ai => 'AI 字幕',
    null => null,
  };

  static String _formatCodec(String raw) {
    final clean = raw.trim();
    return switch (clean.toLowerCase()) {
      'hevc' || 'h265' => 'HEVC',
      'h264' || 'avc' => 'H.264',
      'av1' => 'AV1',
      'vp9' => 'VP9',
      'eac3' => 'E-AC-3',
      'ac3' => 'AC-3',
      'truehd' => 'TrueHD',
      'dts' => 'DTS',
      'aac' => 'AAC',
      'flac' => 'FLAC',
      'opus' => 'Opus',
      'subrip' => 'SRT',
      'pgssub' => 'PGS',
      'dvdsub' => 'VobSub',
      _ => clean.toUpperCase(),
    };
  }

  static String? _inferBitDepth(String? profile) {
    final p = profile?.trim().toLowerCase() ?? '';
    if (p.isEmpty) return null;
    if (p.contains('12')) return '12-bit';
    if (p.contains('10')) return '10-bit';
    if (p.contains('8')) return '8-bit';
    return null;
  }

  static String? _formatChannels(int? channels, String? layout) {
    final l = layout?.trim();
    if (l != null && l.isNotEmpty) return l;
    if (channels == null || channels <= 0) return null;
    return switch (channels) {
      1 => '1.0',
      2 => '2.0',
      6 => '5.1',
      8 => '7.1',
      _ => '$channels 声道',
    };
  }

  static int? _totalBitrate(PlaybackStats stats) {
    final v = stats.videoBitrateBps;
    final a = stats.audioBitrateBps;
    if (v != null && v > 0 && a != null && a > 0) return v + a;
    if (v != null && v > 0) return v;
    if (a != null && a > 0) return a;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _ctrl.isDismissed) {
      return const SizedBox.shrink();
    }

    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    // Player chrome is always Cinema dark regardless of the app's browse theme.
    const paper = false;
    final vw = s.size.width > 0 ? s.size.width : 1440.0;
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final cardW = math.min(s.rem(23.5), math.max(s.rem(18.0), vw - s.gutter * 2));
    final maxH = math.max(s.rem(14.0), vh - s.rem(6.5));
    final rightOffset = (widget.panelOpen ? s.rem(29.0) : 0.0) + s.gutter;

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !widget.open,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('ev_stats_popover_scrim'),
                behavior: HitTestBehavior.translucent,
                onTap: widget.onClose,
              ),
            ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 600),
              curve: EvCurves.out,
              top: s.rem(3.875),
              right: rightOffset,
              width: cardW,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final f = _fade.value.clamp(0.0, 1.0);
                  final sc = 0.92 + 0.08 * _scale.value;
                  return Opacity(
                    opacity: f,
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - f) * -s.rem(0.45)),
                      child: Transform.scale(
                        alignment: Alignment.topRight,
                        scale: sc,
                        child: child,
                      ),
                    ),
                  );
                },
                child: _buildCard(t, s, paper, maxH),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(EvTheme t, EvScale s, bool paper, double maxH) {
    final radius = BorderRadius.circular(s.rem(1.25));
    final bg = paper
        ? const Color(0xFFFAF9F5)
        : const Color.fromRGBO(24, 24, 30, 0.84);
    final border = paper
        ? const Color(0xFFE8E6DC)
        : const Color.fromRGBO(255, 255, 255, 0.10);
    final ink = paper ? const Color(0xFF141413) : const Color(0xFFF5F5F7);
    final sub = paper
        ? const Color(0xFF66655F)
        : const Color.fromRGBO(245, 245, 247, 0.58);
    final divider = paper
        ? const Color(0xFFE8E6DC)
        : const Color.fromRGBO(255, 255, 255, 0.08);
    final shadows = paper
        ? t.glassShadow
        : const [
            BoxShadow(
              offset: Offset(0, 12),
              blurRadius: 36,
              color: Color.fromRGBO(0, 0, 0, 0.45),
            ),
          ];

    final sections = _buildSections(t, s, paper, ink, sub);

    final inner = Stack(
      children: [
        if (!paper)
          const Positioned(
            left: 1,
            right: 1,
            top: 0,
            height: 1,
            child: IgnorePointer(
              child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.18)),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  s.rem(1.0),
                  s.rem(0.875),
                  s.rem(0.75),
                  s.rem(0.75),
                ),
                child: Row(
                  children: [
                    EvIcon(
                      EvIcons.info,
                      size: s.rem(1.0),
                      color: paper ? const Color(0xFFB5532F) : ink,
                    ),
                    SizedBox(width: s.rem(0.45)),
                    Expanded(
                      child: Text(
                        '播放统计信息',
                        style: t.bodyStyle(
                          s.font(0.9375),
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                    EvInteractive(
                      key: const Key('ev_stats_popover_close'),
                      label: '关闭播放统计信息',
                      tooltip: '关闭',
                      onTap: widget.onClose,
                      builder: (_, hovered, focused) => Container(
                        width: s.rem(1.875),
                        height: s.rem(1.875),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hovered
                              ? (paper
                                    ? const Color(0xFFF0EEE6)
                                    : const Color.fromRGBO(255, 255, 255, 0.12))
                              : evTransparent,
                          border: focused
                              ? Border.all(color: t.focusColor, width: 1.5)
                              : null,
                        ),
                        child: EvIcon(EvIcons.x, size: s.rem(0.875), color: sub),
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 1, color: divider),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    s.rem(1.0),
                    s.rem(0.75),
                    s.rem(1.0),
                    s.rem(0.9375),
                  ),
                  child: sections.isEmpty
                      ? Padding(
                          key: const Key('ev_stats_empty'),
                          padding: EdgeInsets.symmetric(vertical: s.rem(0.75)),
                          child: Text(
                            '暂无详细播放统计信息',
                            style: t.bodyStyle(s.font(0.875), color: sub),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < sections.length; i++) ...[
                              if (i > 0) ...[
                                SizedBox(height: s.rem(0.6875)),
                                Container(height: 1, color: divider),
                                SizedBox(height: s.rem(0.6875)),
                              ],
                              sections[i],
                            ],
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final box = Container(
      key: const Key('ev_stats_popover'),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: Border.all(color: border),
      ),
      child: inner,
    );

    return Container(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: ClipRRect(
        borderRadius: radius,
        child: paper
            ? box
            : BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                child: box,
              ),
      ),
    );
  }

  List<Widget> _buildSections(
    EvTheme t,
    EvScale s,
    bool paper,
    Color ink,
    Color sub,
  ) {
    final stats = widget.snapshot.stats;
    if (stats == null) {
      final fallbackRows = <(String, Widget)>[];
      final quality = widget.snapshot.quality;
      if (quality?.resolution?.trim().isNotEmpty == true) {
        fallbackRows.add(('分辨率', _valText(t, s, quality!.resolution!.trim(), ink)));
      }
      final range = evNormalizeVideoRange(quality?.videoRange, includeSdr: true);
      if (range != null) {
        fallbackRows.add(('动态范围', _valText(t, s, range, ink)));
      }
      if (quality?.audioLabel?.trim().isNotEmpty == true) {
        fallbackRows.add(('音频', _valText(t, s, quality!.audioLabel!.trim(), ink)));
      }
      final origin = _formatOrigin(quality?.origin);
      if (origin != null) {
        fallbackRows.add(('来源', _valText(t, s, origin, ink)));
      }
      if (fallbackRows.isEmpty) return const [];
      return [_section(t, s, '播放', fallbackRows, sub)];
    }

    final sections = <Widget>[];

    // 1. 播放
    final playRows = <(String, Widget)>[
      ('播放方式', _methodBadge(t, s, paper, stats.playMethod)),
    ];
    if (stats.playMethod == PlaybackMethod.transcode &&
        stats.transcodeReasons.isNotEmpty) {
      playRows.add((
        '转码原因',
        _valText(t, s, stats.transcodeReasons.join('、'), ink),
      ));
    }
    final totalBps = evFormatBitrateBps(_totalBitrate(stats));
    if (totalBps != null) {
      playRows.add(('总码率', _valText(t, s, totalBps, ink)));
    }
    final origin = _formatOrigin(stats.origin ?? widget.snapshot.quality?.origin);
    if (origin != null) {
      playRows.add(('来源', _valText(t, s, origin, ink)));
    }
    final containerSize = [
      if (stats.container?.trim().isNotEmpty == true)
        stats.container!.trim().toUpperCase(),
      ?evFormatFileSizeBytes(stats.fileSizeBytes),
    ].join(' · ');
    if (containerSize.isNotEmpty) {
      playRows.add(('容器与体积', _valText(t, s, containerSize, ink)));
    }
    if (stats.fileName?.trim().isNotEmpty == true) {
      playRows.add(('文件', _valText(t, s, stats.fileName!.trim(), ink)));
    }
    sections.add(_section(t, s, '播放', playRows, sub));

    // 2. 视频
    final videoRows = <(String, Widget)>[];
    final codecProfile = [
      if (stats.videoCodec?.trim().isNotEmpty == true)
        _formatCodec(stats.videoCodec!),
      if (stats.videoProfile?.trim().isNotEmpty == true)
        stats.videoProfile!.trim(),
    ].join(' · ');
    if (codecProfile.isNotEmpty) {
      videoRows.add(('编码', _valText(t, s, codecProfile, ink)));
    }
    if (stats.videoWidth != null &&
        stats.videoHeight != null &&
        stats.videoWidth! > 0 &&
        stats.videoHeight! > 0) {
      videoRows.add((
        '分辨率',
        _valText(t, s, '${stats.videoWidth}×${stats.videoHeight}', ink),
      ));
    }
    final fps = evFormatFrameRate(stats.videoFrameRate);
    if (fps != null) {
      videoRows.add(('帧率', _valText(t, s, fps, ink)));
    }
    final rangeParts = [
      ?evNormalizeVideoRange(stats.videoRange, includeSdr: true),
      ?_inferBitDepth(stats.videoProfile),
    ].join(' · ');
    if (rangeParts.isNotEmpty) {
      videoRows.add(('动态范围', _valText(t, s, rangeParts, ink)));
    }
    final videoBitrate = evFormatBitrateBps(stats.videoBitrateBps);
    if (videoBitrate != null &&
        stats.audioBitrateBps != null &&
        stats.audioBitrateBps! > 0) {
      videoRows.add(('视频码率', _valText(t, s, videoBitrate, ink)));
    }
    if (videoRows.isNotEmpty) {
      sections.add(_section(t, s, '视频', videoRows, sub));
    }

    // 3. 音频
    final audioRows = <(String, Widget)>[];
    if (stats.audioCodec?.trim().isNotEmpty == true) {
      audioRows.add(('编码', _valText(t, s, _formatCodec(stats.audioCodec!), ink)));
    }
    final ch = _formatChannels(stats.audioChannels, stats.audioChannelLayout);
    if (ch != null) {
      audioRows.add(('声道', _valText(t, s, ch, ink)));
    }
    final sr = evFormatSampleRate(stats.audioSampleRate);
    if (sr != null) {
      audioRows.add(('采样率', _valText(t, s, sr, ink)));
    }
    final audioBitrate = evFormatBitrateBps(stats.audioBitrateBps);
    if (audioBitrate != null) {
      audioRows.add(('码率', _valText(t, s, audioBitrate, ink)));
    }
    if (audioRows.isNotEmpty) {
      sections.add(_section(t, s, '音频', audioRows, sub));
    }

    // 4. 字幕
    final subRows = <(String, Widget)>[];
    final subTitle = stats.subtitleTitle?.trim();
    if (subTitle != null && subTitle.isNotEmpty) {
      subRows.add(('轨道', _valText(t, s, subTitle, ink)));
    } else if (widget.snapshot.selectedSubtitleId == null) {
      subRows.add(('轨道', _valText(t, s, '已关闭', sub)));
    }
    final subMeta = [
      if (stats.subtitleFormat?.trim().isNotEmpty == true)
        _formatCodec(stats.subtitleFormat!),
      ?_formatTrackSource(stats.subtitleSource),
    ].join(' · ');
    if (subMeta.isNotEmpty) {
      subRows.add(('格式与来源', _valText(t, s, subMeta, ink)));
    }
    if (subRows.isNotEmpty) {
      sections.add(_section(t, s, '字幕', subRows, sub));
    }

    return sections;
  }

  Widget _methodBadge(
    EvTheme t,
    EvScale s,
    bool paper,
    PlaybackMethod method,
  ) {
    final (bg, fg) = switch (method) {
      PlaybackMethod.directPlay => (
        paper
            ? const Color.fromRGBO(181, 83, 47, 0.12)
            : const Color.fromRGBO(52, 199, 89, 0.18),
        paper ? const Color(0xFFB5532F) : const Color(0xFF5CE07B),
      ),
      PlaybackMethod.directStream => (
        paper
            ? const Color(0xFFF0EEE6)
            : const Color.fromRGBO(255, 255, 255, 0.12),
        paper ? const Color(0xFF3D3D3A) : const Color(0xFFF5F5F7),
      ),
      PlaybackMethod.transcode => (
        paper
            ? const Color.fromRGBO(181, 107, 18, 0.14)
            : const Color.fromRGBO(255, 159, 10, 0.18),
        paper ? const Color(0xFFB56B12) : const Color(0xFFFFD57E),
      ),
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(0.45),
        vertical: s.rem(0.1),
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(s.rem(0.375)),
      ),
      child: Text(
        evPlaybackMethodLabel(method),
        style: t.bodyStyle(
          s.font(0.75),
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _valText(EvTheme t, EvScale s, String text, Color color) => Text(
    text,
    textAlign: TextAlign.right,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: t
        .bodyStyle(s.font(0.8125), fontWeight: FontWeight.w500, color: color)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
  );

  Widget _section(
    EvTheme t,
    EvScale s,
    String title,
    List<(String, Widget)> rows,
    Color sub,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsets.only(bottom: s.rem(0.4)),
        child: Text(
          title,
          style: t.bodyStyle(
            s.font(0.75),
            fontWeight: FontWeight.w700,
            color: sub,
          ),
        ),
      ),
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) SizedBox(height: s.rem(0.32)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              rows[i].$1,
              style: t.bodyStyle(s.font(0.8125), color: sub),
            ),
            SizedBox(width: s.rem(0.75)),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: rows[i].$2,
              ),
            ),
          ],
        ),
      ],
    ],
  );
}
