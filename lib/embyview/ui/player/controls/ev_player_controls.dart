import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_scrub_bar.dart';
import 'package:moonfin/embyview/ui/player/learning/ev_learning_controller.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_download_speed_overlays.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

const _kClear = Color(0x00000000);
const _kOnVideoInk = Color(0xFFF5F5F7);
const _kOnVideoInk2 = Color.fromRGBO(245, 245, 247, 0.78);
const _kTabular = [FontFeature.tabularFigures()];
const _kMs180 = Duration(milliseconds: 180);
const _kMs300 = Duration(milliseconds: 300);
const _kMs350 = Duration(milliseconds: 350);
const _kMs450 = Duration(milliseconds: 450);
const _kEaseOut = Cubic(0.2, 0.8, 0.2, 1.0);

/// Top and bottom player OSD control overlay matching v2 design specification:
/// - Top bar: Back, Series + `S02E05　集名`, ⓘ stats button, Lock button.
/// - Bottom bar: Scrub bar + single-row glass islands (Volume | Transport / Learning |
///   Subtitles · Audio · Speed | Episodes · Chapters · Cast | Learning · A4K · PiP · Fullscreen).
/// - All buttons carry hover tooltips (`0.35s` delay) showing label and shortcut (`· KEY`).
class EvPlayerControls extends StatefulWidget {
  const EvPlayerControls({
    super.key,
    required this.snapshot,
    this.art,
    this.aiRun,
    this.flashAuroraTip = false,
    required this.visible,
    required this.panelOpen,
    this.sheetOpen = false,
    this.activePanelTab,
    this.activeSheetTab,
    this.activePopover,
    this.hasEpisodes = false,
    this.pauseCardVisible = false,
    this.infoOpen = false,
    this.screenLocked = false,
    this.onToggleLock,
    this.statsOpen = false,
    this.onToggleStats,
    this.downloadSpeedDisplay = DownloadSpeedDisplayMode.always,
    this.onToggleInfo,
    this.onToggleSheetTab,
    this.onTogglePopover,
    this.learningController,
    this.onToggleLearning,
    this.seekLeftNonce = 0,
    this.seekRightNonce = 0,
    this.forcedScrubHoverFraction,
    this.clock = DateTime.now,
    this.onBack,
    this.onTogglePlay,
    required this.onSeek,
    this.onSeekBy,
    this.onSetVolume,
    this.onToggleMute,
    this.onSetPlaybackSpeed,
    this.onPlayPrevious,
    this.onPlayNext,
    this.onOpenPanelTab,
    this.onToggleAnime4k,
    this.onTogglePip,
    this.onToggleFullscreen,
    this.onThumbnailAt,
    this.onScrubHoverChanged,
    this.onScrubbingChanged,
    this.onBottomBarHoverChanged,
    this.onBackdropTap,
  });

  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final AiRun? aiRun;
  final bool flashAuroraTip, visible, panelOpen, sheetOpen, hasEpisodes;
  final bool pauseCardVisible, infoOpen, screenLocked, statsOpen;
  final DownloadSpeedDisplayMode downloadSpeedDisplay;
  final EvPlayerPopoverKind? activePopover;
  final VoidCallback? onToggleLock, onToggleStats, onToggleInfo;
  final ValueChanged<String>? onToggleSheetTab;
  final ValueChanged<EvPlayerPopoverKind>? onTogglePopover;
  final EvLearningController? learningController;
  final VoidCallback? onToggleLearning;
  final String? activePanelTab, activeSheetTab;
  final int seekLeftNonce, seekRightNonce;
  final double? forcedScrubHoverFraction;
  final DateTime Function() clock;
  final VoidCallback? onBack, onTogglePlay, onToggleMute, onPlayPrevious, onPlayNext;
  final VoidCallback? onToggleAnime4k, onTogglePip, onToggleFullscreen, onBackdropTap;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration>? onSeekBy;
  final ValueChanged<double>? onSetVolume, onSetPlaybackSpeed;
  final ValueChanged<String>? onOpenPanelTab;
  final Future<ThumbnailFrame?> Function(Duration position)? onThumbnailAt;
  final ValueChanged<bool>? onScrubHoverChanged, onScrubbingChanged, onBottomBarHoverChanged;

  @override
  State<EvPlayerControls> createState() => _EvPlayerControlsState();
}

class _EvPlayerControlsState extends State<EvPlayerControls>
    with TickerProviderStateMixin {
  late final AnimationController _spinL, _spinR, _a4kGlow;
  bool _volDrag = false;
  bool get _a4kActive => widget.snapshot.anime4k.state == Anime4kState.active;

  @override
  void initState() {
    super.initState();
    _spinL = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _spinR = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
    _a4kGlow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncGlow();
  }

  @override
  void didUpdateWidget(EvPlayerControls old) {
    super.didUpdateWidget(old);
    if (widget.seekLeftNonce != old.seekLeftNonce) _spinL.forward(from: 0);
    if (widget.seekRightNonce != old.seekRightNonce) _spinR.forward(from: 0);
    _syncGlow();
  }

  void _syncGlow() {
    if (_a4kActive && widget.visible) {
      if (!_a4kGlow.isAnimating) _a4kGlow.repeat(reverse: true);
    } else if (_a4kGlow.isAnimating) {
      _a4kGlow.stop();
    }
  }

  @override
  void dispose() {
    _spinL.dispose();
    _spinR.dispose();
    _a4kGlow.dispose();
    super.dispose();
  }

  Widget _island(EvScale s, {EdgeInsets? padding, Widget? child}) => _GlassPill(
    height: s.rem(3.25),
    padding: padding ?? EdgeInsets.symmetric(horizontal: s.rem(0.3)),
    child: child!,
  );

  Widget _iconBtn(
    EvScale s,
    EvPanelPalette pal, {
    required String keyId,
    required String label,
    String? tooltip,
    required EvIconData icon,
    VoidCallback? onTap,
    bool active = false,
    bool accentOn = false,
    bool preferBelow = false,
    Animation<double>? spin,
    int dir = 1,
  }) {
    final sz = s.rem(2.65);
    return _Btn(
      key: Key(keyId),
      label: label,
      tooltip: tooltip ?? label,
      preferBelow: preferBelow,
      selected: active || accentOn,
      pressScale: 0.94,
      onTap: onTap,
      builder: (hov) {
        final bg = active ? pal.selectedChipBg : (hov ? pal.fill2 : _kClear);
        final fg = active ? pal.selectedChipFg : (accentOn ? pal.accent : pal.ink);
        Widget ic = EvIcon(icon, size: s.rem(1.25), color: fg, forcePaper: false);
        if (spin != null) {
          ic = AnimatedBuilder(
            animation: spin,
            builder: (_, c) => Transform.rotate(
              angle: dir * 2 * math.pi * EvCurves.out.transform(spin.value),
              child: Transform.scale(scale: 1 - 0.1 * math.sin(math.pi * spin.value), child: c),
            ),
            child: ic,
          );
        }
        return AnimatedContainer(
          duration: _kMs180,
          width: sz,
          height: sz,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Center(child: ic),
        );
      },
    );
  }

  Widget _chipBtn(
    EvTheme t,
    EvScale s,
    EvPanelPalette pal, {
    required String keyId,
    required String label,
    required String tooltip,
    required EvIconData icon,
    String? text,
    String? text2,
    bool showDown = false,
    bool tabular = false,
    bool active = false,
    bool accentOn = false,
    bool compact = false,
    VoidCallback? onTap,
  }) {
    final hasText = (text != null && text.isNotEmpty) || (text2 != null && text2.isNotEmpty);
    return _Btn(
      key: Key(keyId),
      label: label,
      tooltip: tooltip,
      selected: active || accentOn,
      pressScale: 0.94,
      onTap: onTap,
      builder: (hov) {
        final bg = active ? pal.selectedChipBg : (hov ? pal.fill2 : _kClear);
        final fg = active ? pal.selectedChipFg : (accentOn ? pal.accent : pal.ink);
        final fg2 = active
            ? pal.selectedChipFg
            : (accentOn ? pal.accent.withValues(alpha: 0.85) : pal.ink2);
        return AnimatedContainer(
          duration: _kMs180,
          height: s.rem(2.65),
          constraints: BoxConstraints(minWidth: s.rem(2.65)),
          padding: EdgeInsets.symmetric(
            horizontal: hasText ? s.rem(compact ? 0.6 : 0.82) : s.rem(0.55),
          ),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: s.rem(0.42),
            children: [
              EvIcon(icon, size: s.rem(1.2), color: fg, forcePaper: false),
              if (text != null && text.isNotEmpty)
                Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  style: t
                      .bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: fg)
                      .copyWith(fontFeatures: tabular ? _kTabular : null),
                ),
              if (text2 != null && text2.isNotEmpty)
                Text(
                  text2,
                  maxLines: 1,
                  softWrap: false,
                  style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: fg2),
                ),
              if (showDown)
                EvIcon(
                  EvIcons.down,
                  size: s.rem(0.8),
                  color: active ? fg : fg.withValues(alpha: 0.55),
                  forcePaper: false,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _playBtn(EvScale s, EvPanelPalette pal, bool playing, String tooltip) {
    final sz = s.rem(3.4);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.18)),
      child: _Btn(
        key: const Key('ev_player_play_pause'),
        label: playing ? '暂停' : '播放',
        tooltip: tooltip,
        hoverScale: 1.06,
        pressScale: 0.94,
        onTap: widget.onTogglePlay,
        builder: (hov) => AnimatedContainer(
          duration: _kMs180,
          width: sz,
          height: sz,
          decoration: BoxDecoration(color: hov ? pal.playBtnHoverBg : pal.playBtnBg, shape: BoxShape.circle),
          child: Center(
            child: AnimatedSwitcher(
              duration: _kMs450,
              switchInCurve: EvCurves.spring,
              switchOutCurve: EvCurves.soft,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: AnimatedBuilder(
                  animation: anim,
                  builder: (_, c) => Transform.rotate(
                    angle: (1 - anim.value) * (-math.pi / 2),
                    child: Transform.scale(scale: 0.4 + 0.6 * anim.value, child: c),
                  ),
                  child: child,
                ),
              ),
              child: EvIcon(
                playing ? EvIcons.pause : EvIcons.play,
                key: ValueKey(playing ? 'pause' : 'play'),
                size: s.rem(1.4),
                color: pal.playBtnFg,
                forcePaper: false,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _a4kBtn(EvScale s, EvPanelPalette pal) {
    final sz = s.rem(2.65), on = _a4kActive;
    final fg = on ? const Color(0xFF1C1206) : pal.ink;
    return _Btn(
      key: const Key('ev_player_a4k'),
      label: 'Anime4K 画质增强',
      tooltip: 'Anime4K 画质增强',
      selected: on,
      pressScale: 0.94,
      onTap: widget.onToggleAnime4k,
      builder: (hov) => AnimatedBuilder(
        animation: _a4kGlow,
        builder: (_, child) {
          final p = Curves.easeInOut.transform(_a4kGlow.value);
          final deco = on
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment(-0.8, -0.6),
                    end: Alignment(0.8, 0.6),
                    colors: [Color(0xFFFFD57E), Color(0xFFFF9D57)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      blurRadius: s.rem(1.1 + 0.45 * p),
                      color: Color.fromRGBO(255, 176, 90, 0.38 + 0.24 * p),
                    ),
                  ],
                )
              : BoxDecoration(shape: BoxShape.circle, color: hov ? pal.fill2 : _kClear);
          return Container(width: sz, height: sz, decoration: deco, child: child);
        },
        child: Center(
          child: EvIcon(EvIcons.a4k, size: s.rem(1.25), color: fg, forcePaper: false),
        ),
      ),
    );
  }

  Widget _volumeBar(EvScale s, EvPanelPalette pal, double vol) {
    void emit(double dx, double w) {
      if (w > 0) widget.onSetVolume?.call((dx / w).clamp(0.0, 1.0));
    }

    return SizedBox(
      width: s.rem(5.5),
      height: s.rem(2.4),
      child: LayoutBuilder(
        builder: (_, c) {
          final cw = c.maxWidth;
          if (cw <= 1) return const SizedBox.shrink();
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: const Key('ev_player_volume_slider'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => emit(d.localPosition.dx, cw),
              onHorizontalDragStart: (d) {
                setState(() => _volDrag = true);
                emit(d.localPosition.dx, cw);
              },
              onHorizontalDragUpdate: (d) => emit(d.localPosition.dx, cw),
              onHorizontalDragEnd: (_) => setState(() => _volDrag = false),
              onHorizontalDragCancel: () => setState(() => _volDrag = false),
              child: Center(
                child: AnimatedContainer(
                  duration: _kMs180,
                  width: cw,
                  height: _volDrag ? 6.0 : 4.0,
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: pal.volTrackBg,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: vol.clamp(0.0, 1.0),
                    heightFactor: 1.0,
                    child: SizedBox.expand(child: ColoredBox(color: pal.volTrackFill)),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _topBar(EvTheme t, EvScale s, EvPanelPalette pal, ShortcutBindings sc) {
    final snap = widget.snapshot;
    final item = snap.item;
    final isEp = item?.kind == MediaKind.episode || (item?.episodeNumber ?? snap.target.episodeNumber) != null;
    final mainTitle = isEp
        ? (item?.seriesName?.trim().isNotEmpty == true ? item!.seriesName!.trim() : (item?.title.trim() ?? ''))
        : (item?.title.trim() ?? '');
    final meta = evPlayerEpisodeMeta(item, snap.target);
    final leftPad = snap.fullscreen ? s.rem(1.5) : s.rem(5.75);
    final speedBytes = snap.downloadSpeedBytesPerSec;
    final speedText = evFormatDownloadSpeed(speedBytes);
    final showSpeedPill =
        speedBytes != null &&
        speedText != null &&
        (widget.downloadSpeedDisplay == DownloadSpeedDisplayMode.always ||
            (widget.downloadSpeedDisplay ==
                    DownloadSpeedDisplayMode.bufferingOnly &&
                snap.phase == PlaybackPhase.buffering));

    return AnimatedPositioned(
      duration: _kMs350,
      curve: _kEaseOut,
      left: 0,
      right: widget.panelOpen ? s.rem(29.0) : 0,
      top: 0,
      child: AnimatedContainer(
        duration: _kMs350,
        curve: _kEaseOut,
        transform: Matrix4.translationValues(0, widget.visible ? 0 : -s.rem(0.6), 0),
        padding: EdgeInsets.fromLTRB(leftPad, s.rem(1.25), s.rem(1.5), 0),
        child: Row(
          children: [
            _Btn(
              key: const Key('ev_player_back'),
              label: '返回详情',
              tooltip: '返回详情 · Esc',
              preferBelow: true,
              hoverScale: 1.05,
              pressScale: 0.94,
              onTap: widget.onBack,
              builder: (hov) => _GlassPill(
                width: s.rem(2.75),
                height: s.rem(2.75),
                hovered: hov,
                child: Center(child: EvIcon(EvIcons.left, size: s.rem(1.25), color: pal.ink, forcePaper: false)),
              ),
            ),
            SizedBox(width: s.rem(1.0)),
            Expanded(
              child: Column(
                key: const Key('ev_player_top_title'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (mainTitle.isNotEmpty)
                    Text(
                      mainTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.displayStyle(s.font(1.35), color: _kOnVideoInk),
                    ),
                  if (meta.primary.isNotEmpty || meta.secondary.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: s.rem(0.1)),
                      child: Text.rich(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        TextSpan(
                          style: t.bodyStyle(s.font(0.9375), color: _kOnVideoInk2),
                          children: [
                            if (meta.primary.isNotEmpty)
                              TextSpan(
                                text: meta.primary,
                                style: TextStyle(
                                  color: _kOnVideoInk,
                                  fontWeight: t.isPaper ? FontWeight.w500 : FontWeight.w600,
                                ),
                              ),
                            if (meta.secondary.isNotEmpty)
                              TextSpan(
                                text: meta.primary.isNotEmpty ? '\u3000${meta.secondary}' : meta.secondary,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(width: s.rem(1.0)),
            if (showSpeedPill) ...[
              _Btn(
                key: const Key('ev_player_speed_pill'),
                label: '下载速度 $speedText',
                tooltip: '播放统计 · 下载速度',
                preferBelow: true,
                selected: widget.statsOpen,
                hoverScale: 1.04,
                pressScale: 0.94,
                onTap: widget.onToggleStats,
                builder: (hov) => _GlassPill(
                  height: s.rem(2.75),
                  padding: EdgeInsets.symmetric(horizontal: s.rem(0.75)),
                  hovered: hov,
                  active: widget.statsOpen,
                  child: EvDownloadSpeedReadout(
                    bytesPerSec: speedBytes,
                    phase: snap.phase,
                    label: speedText,
                    iconSize: s.rem(1.0),
                    fontSize: s.font(0.875),
                    spacing: s.rem(0.32),
                  ),
                ),
              ),
              SizedBox(width: s.rem(0.6)),
            ],
            _Btn(
              key: const Key('ev_player_tech_pill'),
              label: '播放统计',
              tooltip: '播放统计',
              preferBelow: true,
              selected: widget.statsOpen,
              hoverScale: 1.05,
              pressScale: 0.94,
              onTap: widget.onToggleStats,
              builder: (hov) => _GlassPill(
                width: s.rem(2.75),
                height: s.rem(2.75),
                hovered: hov,
                active: widget.statsOpen,
                child: Center(
                  child: EvIcon(
                    EvIcons.info,
                    size: s.rem(1.25),
                    color: widget.statsOpen ? pal.accent : pal.ink,
                    forcePaper: false,
                  ),
                ),
              ),
            ),
            if (widget.onToggleLock != null) ...[
              SizedBox(width: s.rem(0.75)),
              _Btn(
                key: const Key('ev_player_lock'),
                label: '锁定画面',
                tooltip: sc.tooltipDotKey('锁定画面', ShortcutAction.toggleScreenLock),
                preferBelow: true,
                selected: widget.screenLocked,
                hoverScale: 1.05,
                pressScale: 0.94,
                onTap: widget.onToggleLock,
                builder: (hov) => _GlassPill(
                  width: s.rem(2.5),
                  height: s.rem(2.5),
                  hovered: hov,
                  child: Center(child: EvIcon(EvIcons.lock, size: s.rem(1.15), color: pal.ink, forcePaper: false)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final snap = widget.snapshot;
    final ctrl = widget.learningController;
    final isLearning = ctrl?.enabled == true;
    final compact = isLearning && s.size.width <= 1320;
    final sc = ctrl?.shortcuts ?? const ShortcutBindings.defaults();

    final epCode = evFormatSeasonEpisodeCode(snap.item, snap.target);
    final chInfo = evActiveChapterInfo(snap.chapters, snap.position);
    final subLabel = evFormatSubtitleChipLabel(snap);
    final audioLabel = evFormatAudioChipLabel(snap);
    final speedLabel = evFormatPlaybackSpeed(snap.playbackSpeed);
    final showEpisodes = widget.hasEpisodes || epCode != null;

    final maskSecondary = ctrl == null
        ? null
        : switch (ctrl.maskMode) {
            LearningMaskMode.bilingual => null,
            LearningMaskMode.foreignOnly => '译文',
            LearningMaskMode.blind => '盲听',
          };

    final bottomLeft = widget.panelOpen ? s.rem(2.0) : s.rem(3.0);
    final bottomRight = widget.panelOpen ? s.rem(31.0) : s.rem(3.0);

    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedOpacity(
        opacity: widget.visible ? 1.0 : 0.0,
        duration: _kMs350,
        curve: Curves.ease,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('ev_player_osd_backdrop'),
                behavior: HitTestBehavior.translucent,
                onTap: widget.onBackdropTap,
                child: AnimatedOpacity(
                  opacity: (widget.panelOpen || widget.sheetOpen) ? 0.55 : 1.0,
                  duration: _kMs350,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: s.rem(10.0),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x99000000), _kClear],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: s.rem(22.0),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              stops: [0.0, 0.5, 1.0],
                              colors: [Color(0xC7000000), Color(0x59000000), _kClear],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _topBar(t, s, pal, sc),
            AnimatedPositioned(
              duration: _kMs350,
              curve: _kEaseOut,
              left: bottomLeft,
              right: bottomRight,
              bottom: s.rem(1.5),
              child: MouseRegion(
                onEnter: (_) => widget.onBottomBarHoverChanged?.call(true),
                onExit: (_) => widget.onBottomBarHoverChanged?.call(false),
                child: AnimatedContainer(
                  duration: _kMs350,
                  curve: _kEaseOut,
                  transform: Matrix4.translationValues(0, widget.visible ? 0 : s.rem(0.8), 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      EvPlayerScrubBar(
                        position: snap.position,
                        duration: snap.duration,
                        bufferedUntil: snap.bufferedUntil,
                        chapters: snap.chapters,
                        aiRun: widget.aiRun,
                        loopRange: ctrl?.loopRange,
                        flashAuroraTip: widget.flashAuroraTip,
                        visible: widget.visible,
                        generation: snap.generation,
                        onThumbnailAt: widget.onThumbnailAt,
                        onSeek: widget.onSeek,
                        onHoverChanged: widget.onScrubHoverChanged,
                        onScrubbingChanged: widget.onScrubbingChanged,
                        forcedHoverFraction: widget.forcedScrubHoverFraction,
                        clock: widget.clock,
                      ),
                      SizedBox(height: s.rem(0.55)),
                      LayoutBuilder(
                        builder: (_, constraints) => FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.center,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: constraints.maxWidth),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              spacing: s.rem(0.75),
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                // Volume island
                                _island(
                                  s,
                                  padding: EdgeInsets.only(left: s.rem(0.3), right: compact ? s.rem(0.3) : s.rem(0.9)),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: compact ? 0 : s.rem(0.5),
                                    children: [
                                      _iconBtn(
                                        s,
                                        pal,
                                        keyId: 'ev_player_mute',
                                        label: snap.muted ? '取消静音' : '静音',
                                        tooltip: sc.tooltipDotKey(snap.muted ? '取消静音' : '静音', ShortcutAction.toggleMute),
                                        icon: snap.muted || snap.volume <= 0 ? EvIcons.mute : EvIcons.vol,
                                        onTap: widget.onToggleMute,
                                      ),
                                      if (!compact) _volumeBar(s, pal, snap.muted ? 0.0 : snap.volume),
                                    ],
                                  ),
                                ),
                                SizedBox(width: s.rem(0.75)),
                                // Center transport or learning islands
                                if (isLearning && ctrl != null) ...[
                                  KeyedSubtree(
                                    key: const Key('ev_player_learning_bar'),
                                    child: _island(
                                      s,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: s.rem(0.12),
                                        children: [
                                          _iconBtn(
                                            s,
                                            pal,
                                            keyId: 'ev_learn_osd_prev',
                                            label: '上一句',
                                            tooltip: sc.tooltipDotKey('上一句', ShortcutAction.previousCue),
                                            icon: EvIcons.prev,
                                            onTap: ctrl.jumpPreviousCue,
                                          ),
                                          _iconBtn(
                                            s,
                                            pal,
                                            keyId: 'ev_learn_osd_loop',
                                            label: '单句复读',
                                            tooltip: sc.tooltipDotKey('单句复读', ShortcutAction.learningLoopCue),
                                            icon: EvIcons.repeat,
                                            accentOn: ctrl.loopingCue != null,
                                            onTap: ctrl.toggleLoopCurrent,
                                          ),
                                          _playBtn(
                                            s,
                                            pal,
                                            snap.phase == PlaybackPhase.playing,
                                            sc.tooltipDotKey('播放 / 暂停', ShortcutAction.playPause),
                                          ),
                                          _iconBtn(
                                            s,
                                            pal,
                                            keyId: 'ev_learn_osd_next',
                                            label: '下一句',
                                            tooltip: sc.tooltipDotKey('下一句', ShortcutAction.nextCue),
                                            icon: EvIcons.next,
                                            onTap: ctrl.jumpNextCue,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: s.rem(0.75)),
                                  _island(
                                    s,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: s.rem(0.12),
                                      children: [
                                        _chipBtn(
                                          t,
                                          s,
                                          pal,
                                          keyId: 'ev_learn_osd_autopause',
                                          label: '句末自动暂停',
                                          tooltip: sc.tooltipDotKey('句末自动暂停', ShortcutAction.learningAutoPause),
                                          icon: EvIcons.endpause,
                                          text: '句末停',
                                          accentOn: ctrl.autoPause,
                                          compact: compact,
                                          onTap: ctrl.toggleAutoPause,
                                        ),
                                        _chipBtn(
                                          t,
                                          s,
                                          pal,
                                          keyId: 'ev_learn_osd_mask',
                                          label: '字幕遮罩',
                                          tooltip: sc.tooltipDotKey('字幕遮罩', ShortcutAction.learningCycleMask),
                                          icon: EvIcons.mask,
                                          text: '遮罩',
                                          text2: compact ? null : maskSecondary,
                                          accentOn: ctrl.maskMode != LearningMaskMode.bilingual,
                                          compact: compact,
                                          onTap: ctrl.cycleMaskMode,
                                        ),
                                        _chipBtn(
                                          t,
                                          s,
                                          pal,
                                          keyId: 'ev_learn_osd_peek',
                                          label: '偷看译文',
                                          tooltip: sc.tooltipDotKey('偷看译文', ShortcutAction.learningPeek),
                                          icon: EvIcons.eye,
                                          text: '偷看',
                                          accentOn: ctrl.peeking,
                                          compact: compact,
                                          onTap: () {
                                            if (ctrl.maskMode == LearningMaskMode.bilingual) {
                                              ctrl.handlePeekKeyDown();
                                            } else {
                                              ctrl.togglePeeking();
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else
                                  _island(
                                    s,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: s.rem(0.15),
                                      children: [
                                        if (snap.previousEpisode != null)
                                          _iconBtn(
                                            s,
                                            pal,
                                            keyId: 'ev_player_prev',
                                            label: '上一集',
                                            tooltip: sc.tooltipDotKey('上一集', ShortcutAction.previousEpisode),
                                            icon: EvIcons.prev,
                                            onTap: widget.onPlayPrevious,
                                          ),
                                        _iconBtn(
                                          s,
                                          pal,
                                          keyId: 'ev_player_back10',
                                          label: '后退 10 秒',
                                          tooltip: sc.tooltipDotKey('后退 10 秒', ShortcutAction.seekBackward),
                                          icon: EvIcons.back10,
                                          spin: _spinL,
                                          dir: -1,
                                          onTap: () => widget.onSeekBy?.call(const Duration(seconds: -10)),
                                        ),
                                        _playBtn(
                                          s,
                                          pal,
                                          snap.phase == PlaybackPhase.playing,
                                          sc.tooltipDotKey('播放 / 暂停', ShortcutAction.playPause),
                                        ),
                                        _iconBtn(
                                          s,
                                          pal,
                                          keyId: 'ev_player_fwd10',
                                          label: '前进 10 秒',
                                          tooltip: sc.tooltipDotKey('前进 10 秒', ShortcutAction.seekForward),
                                          icon: EvIcons.fwd10,
                                          spin: _spinR,
                                          dir: 1,
                                          onTap: () => widget.onSeekBy?.call(const Duration(seconds: 10)),
                                        ),
                                        if (snap.nextEpisode != null)
                                          _iconBtn(
                                            s,
                                            pal,
                                            keyId: 'ev_player_next',
                                            label: '下一集',
                                            tooltip: sc.tooltipDotKey('下一集', ShortcutAction.nextEpisode),
                                            icon: EvIcons.next,
                                            onTap: widget.onPlayNext,
                                          ),
                                      ],
                                    ),
                                  ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                // Right island 1: Subtitles · Audio · Speed
                                _island(
                                  s,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: s.rem(0.12),
                                    children: [
                                      _chipBtn(
                                        t,
                                        s,
                                        pal,
                                        keyId: 'ev_player_tab_subs',
                                        label: '字幕 $subLabel',
                                        tooltip: sc.tooltipDotKey('字幕', ShortcutAction.toggleSubtitleMenu),
                                        icon: EvIcons.cc,
                                        text: subLabel,
                                        showDown: !compact,
                                        compact: compact,
                                        active: widget.activePopover == EvPlayerPopoverKind.subs ||
                                            (widget.panelOpen && widget.activePanelTab == 'subs'),
                                        onTap: () {
                                          if (widget.onTogglePopover != null) {
                                            widget.onTogglePopover!(EvPlayerPopoverKind.subs);
                                          } else {
                                            widget.onOpenPanelTab?.call('subs');
                                          }
                                        },
                                      ),
                                      _chipBtn(
                                        t,
                                        s,
                                        pal,
                                        keyId: 'ev_player_tab_audio',
                                        label: '音轨 $audioLabel',
                                        tooltip: sc.tooltipDotKey('音轨', ShortcutAction.toggleAudioMenu),
                                        icon: EvIcons.audio,
                                        text: audioLabel,
                                        showDown: !compact,
                                        compact: compact,
                                        active: widget.activePopover == EvPlayerPopoverKind.audio ||
                                            (widget.panelOpen && widget.activePanelTab == 'audio'),
                                        onTap: () {
                                          if (widget.onTogglePopover != null) {
                                            widget.onTogglePopover!(EvPlayerPopoverKind.audio);
                                          } else {
                                            widget.onOpenPanelTab?.call('audio');
                                          }
                                        },
                                      ),
                                      _chipBtn(
                                        t,
                                        s,
                                        pal,
                                        keyId: 'ev_player_speed',
                                        label: '播放倍速 $speedLabel',
                                        tooltip: '倍速 · - / =',
                                        icon: EvIcons.slowSpeed,
                                        text: speedLabel,
                                        tabular: true,
                                        compact: compact,
                                        active: widget.activePopover == EvPlayerPopoverKind.speed,
                                        accentOn: (snap.playbackSpeed - 1.0).abs() > 0.01,
                                        onTap: () {
                                          if (widget.onTogglePopover != null) {
                                            widget.onTogglePopover!(EvPlayerPopoverKind.speed);
                                          } else if (widget.onSetPlaybackSpeed != null) {
                                            widget.onSetPlaybackSpeed!(evNextPlaybackSpeed(snap.playbackSpeed));
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: s.rem(0.75)),
                                // Right island 2: Episodes · Chapters · Cast drawer toggles
                                _island(
                                  s,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: s.rem(0.12),
                                    children: [
                                      if (showEpisodes)
                                        _chipBtn(
                                          t,
                                          s,
                                          pal,
                                          keyId: 'ev_player_episodes',
                                          label: '选集',
                                          tooltip: '选集',
                                          icon: EvIcons.eps,
                                          text: epCode,
                                          tabular: true,
                                          compact: compact,
                                          active: widget.sheetOpen && widget.activeSheetTab == 'episodes',
                                          onTap: widget.onToggleSheetTab != null
                                              ? () => widget.onToggleSheetTab!('episodes')
                                              : null,
                                        ),
                                      _chipBtn(
                                        t,
                                        s,
                                        pal,
                                        keyId: 'ev_player_chapters',
                                        label: '章节',
                                        tooltip: chInfo != null ? '章节 · ${chInfo.title}' : '章节',
                                        icon: EvIcons.chapters,
                                        text: chInfo?.code,
                                        tabular: true,
                                        compact: compact,
                                        active: widget.sheetOpen && widget.activeSheetTab == 'chapters',
                                        onTap: widget.onToggleSheetTab != null
                                            ? () => widget.onToggleSheetTab!('chapters')
                                            : null,
                                      ),
                                      _iconBtn(
                                        s,
                                        pal,
                                        keyId: 'ev_player_cast',
                                        label: '人物',
                                        tooltip: '人物',
                                        icon: EvIcons.users,
                                        active: widget.sheetOpen && widget.activeSheetTab == 'cast',
                                        onTap: widget.onToggleSheetTab != null
                                            ? () => widget.onToggleSheetTab!('cast')
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: s.rem(0.75)),
                                // Right island 3: Learning · A4K · PiP · Fullscreen
                                _island(
                                  s,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: s.rem(0.12),
                                    children: [
                                      if (widget.learningController != null || widget.onToggleLearning != null)
                                        _iconBtn(
                                          s,
                                          pal,
                                          keyId: 'ev_player_learning',
                                          label: '外语学习',
                                          tooltip: sc.tooltipDotKey('外语学习', ShortcutAction.toggleLearningMode),
                                          icon: EvIcons.learn,
                                          accentOn: isLearning,
                                          active: widget.activePopover == EvPlayerPopoverKind.learn,
                                          onTap: () {
                                            if (isLearning && widget.onTogglePopover != null) {
                                              widget.onTogglePopover!(EvPlayerPopoverKind.learn);
                                            } else {
                                              (widget.onToggleLearning ?? () => widget.learningController?.toggleEnabled())();
                                            }
                                          },
                                        ),
                                      _a4kBtn(s, pal),
                                      _iconBtn(
                                        s,
                                        pal,
                                        keyId: 'ev_player_pip',
                                        label: '画中画',
                                        tooltip: '画中画',
                                        icon: EvIcons.pip,
                                        accentOn: snap.pictureInPicture,
                                        onTap: widget.onTogglePip,
                                      ),
                                      _iconBtn(
                                        s,
                                        pal,
                                        keyId: 'ev_player_fullscreen',
                                        label: snap.fullscreen ? '退出全屏' : '全屏',
                                        tooltip: sc.tooltipDotKey(snap.fullscreen ? '退出全屏' : '全屏', ShortcutAction.toggleFullscreen),
                                        icon: EvIcons.full,
                                        accentOn: snap.fullscreen,
                                        onTap: widget.onToggleFullscreen,
                                      ),
                                    ],
                                  ),
                                ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({
    this.width,
    this.height,
    this.padding,
    this.hovered = false,
    this.active = false,
    required this.child,
  });

  final double? width, height;
  final EdgeInsetsGeometry? padding;
  final bool hovered, active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(EvTheme.of(context));
    final r = BorderRadius.circular(999);
    final bg = active ? pal.glassActiveBg : (hovered ? pal.glassHoverBg : pal.glassBg);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: pal.softShadow(s),
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: pal.blurSigma, sigmaY: pal.blurSigma),
          child: AnimatedContainer(
            duration: _kMs180,
            padding: padding,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: r,
              border: Border.all(
                color: active ? pal.glassActiveBorder : pal.glassBorder,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (pal.glassEdgeTop.a > 0)
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 0,
                    height: 1,
                    child: IgnorePointer(child: ColoredBox(color: pal.glassEdgeTop)),
                  ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Btn extends StatefulWidget {
  const _Btn({
    super.key,
    required this.label,
    this.tooltip,
    this.preferBelow = false,
    this.selected,
    this.hoverScale = 1.0,
    this.pressScale = 0.94,
    required this.onTap,
    required this.builder,
  });

  final String label;
  final String? tooltip;
  final bool preferBelow;
  final bool? selected;
  final double hoverScale, pressScale;
  final VoidCallback? onTap;
  final Widget Function(bool hovered) builder;

  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool _hov = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final tip = widget.tooltip ?? widget.label;
    Widget child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() {
        _hov = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? widget.pressScale : (_hov ? widget.hoverScale : 1.0),
          duration: _kMs300,
          curve: EvCurves.spring,
          child: widget.builder(_hov),
        ),
      ),
    );
    if (tip.isNotEmpty && Overlay.maybeOf(context) != null) {
      child = Tooltip(
        message: tip,
        waitDuration: const Duration(milliseconds: 350),
        showDuration: const Duration(seconds: 4),
        preferBelow: widget.preferBelow,
        verticalOffset: s.rem(1.85),
        padding: EdgeInsets.symmetric(horizontal: s.rem(0.65), vertical: s.rem(0.4)),
        decoration: BoxDecoration(
          color: const Color.fromRGBO(20, 20, 24, 0.94),
          borderRadius: BorderRadius.circular(s.rem(0.5)),
          boxShadow: [
            BoxShadow(
              offset: Offset(0, s.rem(0.4)),
              blurRadius: s.rem(1.2),
              color: const Color.fromRGBO(0, 0, 0, 0.4),
            ),
          ],
        ),
        textStyle: TextStyle(
          color: _kOnVideoInk,
          fontSize: s.font(0.8125),
          fontWeight: FontWeight.w500,
          decoration: TextDecoration.none,
        ),
        child: child,
      );
    }
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      tooltip: tip,
      child: child,
    );
  }
}
