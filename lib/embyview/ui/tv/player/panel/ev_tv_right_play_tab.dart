import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kPaperBorder = Color(0xFFE8E6DC);
const _kPaperSubFill = Color(0xFFF0EEE6);
const _kPaperOlive = Color(0xFF5F7346);
const _kPaperTerracotta = Color(0xFFB5532F);
const _kPaperWarn = Color(0xFFB56B12);
const _kCinemaOk = Color(0xFF4FD18B);
const _kCinemaWarn = Color(0xFFFFD57E);
const _kCinemaError = Color(0xFFFF8E80);
const _kZoomModes = [VideoZoomMode.fit, VideoZoomMode.fill, VideoZoomMode.stretch];
final _kBtBrandRe = RegExp(
  r'^(?:Sony|Apple|Bose|Samsung|JBL|Sennheiser|Xiaomi|Huawei|Edifier|Anker|Marshall|Beats)\s+',
  caseSensitive: false,
);

/// Right-panel `播放` tab: full-width lock button, connection & video settings,
/// audio output devices / Bluetooth settings, and embedded 4-group playback stats.
class EvTvRightPlayTab extends StatefulWidget {
  const EvTvRightPlayTab({
    super.key,
    required this.controller,
    required this.onExitUp,
    required this.onBack,
    this.autofocusLock = true,
  });

  final EvTvPlayerController controller;
  final VoidCallback onExitUp;
  final VoidCallback onBack;
  final bool autofocusLock;

  @override
  State<EvTvRightPlayTab> createState() => EvTvRightPlayTabState();
}

class EvTvRightPlayTabState extends State<EvTvRightPlayTab> {
  final _scrollCtrl = ScrollController();
  final _lockBtnFocus = FocusNode(debugLabel: 'ev_tv_right_play_lock_btn');
  final _frameRateFocus = FocusNode(debugLabel: 'ev_tv_right_play_framerate');
  final List<FocusNode> _zoomNodes = [
    FocusNode(debugLabel: 'ev_tv_right_play_zoom_fit'),
    FocusNode(debugLabel: 'ev_tv_right_play_zoom_fill'),
    FocusNode(debugLabel: 'ev_tv_right_play_zoom_stretch'),
  ];
  final _anime4kFocus = FocusNode(debugLabel: 'ev_tv_right_play_anime4k');
  final List<FocusNode> _outputNodes = [];
  final _statsFocus = FocusNode(debugLabel: 'ev_tv_right_play_stats');

  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  LocalPreferences _prefs = const LocalPreferences();
  AccountSnapshot? _account;
  bool _initialFocusApplied = false;

  @override
  void initState() {
    super.initState();
    _attachServices();
    if (widget.autofocusLock) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _initialFocusApplied) return;
        _initialFocusApplied = true;
        focusFirst();
      });
    }
  }

  @override
  void didUpdateWidget(EvTvRightPlayTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detachServices();
      _attachServices();
    }
  }

  void _attachServices() {
    final services = widget.controller.services;
    final prefs = services?.preferences;
    if (prefs != null) {
      _prefs = prefs.current;
      _prefsSub = prefs.changes.listen((n) { if (mounted) setState(() => _prefs = n); });
    } else {
      _prefs = const LocalPreferences();
    }
    final accounts = services?.accounts;
    if (accounts != null) {
      _account = accounts.snapshot;
      _accountsSub = accounts.changes.listen((n) { if (mounted) setState(() => _account = n); });
    } else {
      _account = null;
    }
  }

  void _detachServices() {
    unawaited(_prefsSub?.cancel());
    _prefsSub = null;
    unawaited(_accountsSub?.cancel());
    _accountsSub = null;
  }

  @override
  void dispose() {
    _detachServices();
    _scrollCtrl.dispose();
    _lockBtnFocus.dispose();
    _frameRateFocus.dispose();
    for (final n in _zoomNodes) { n.dispose(); }
    _anime4kFocus.dispose();
    for (final n in _outputNodes) { n.dispose(); }
    _statsFocus.dispose();
    super.dispose();
  }

  void focusFirst() => _focusNode(_lockBtnFocus);

  void _focusNode(FocusNode? node) {
    if (evTvFocusUsable(node)) node!.requestFocus();
  }

  void _ensureVisibleFor(FocusNode node) {
    final ctx = node.context;
    if (ctx == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ctx.mounted) return;
      unawaited(Scrollable.ensureVisible(
        ctx, alignment: 0.35, duration: const Duration(milliseconds: 140),
        curve: EvCurves.out, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ));
    });
  }

  void _syncOutputNodes(int count) {
    while (_outputNodes.length < count) {
      _outputNodes.add(FocusNode(debugLabel: 'ev_tv_right_play_out_${_outputNodes.length}'));
    }
    while (_outputNodes.length > count) {
      _outputNodes.removeLast().dispose();
    }
  }

  void _triggerLock() {
    widget.controller.reportActivity();
    widget.controller.open(const EvTvPlayerSurface.locked());
  }

  void _cycleFrameRateMode() {
    widget.controller.reportActivity();
    final prefs = widget.controller.services?.preferences;
    final next = switch (_prefs.frameRateMode) {
      FrameRateMode.off => FrameRateMode.auto,
      FrameRateMode.auto => FrameRateMode.only24p,
      FrameRateMode.only24p => FrameRateMode.off,
    };
    if (prefs == null) {
      setState(() => _prefs = _prefs.copyWith(frameRateMode: next));
      return;
    }
    unawaited(prefs.update(prefs.current.copyWith(frameRateMode: next)).catchError((_) {}));
  }

  void _selectZoom(VideoZoomMode mode) {
    widget.controller.reportActivity();
    unawaited(widget.controller.session.setZoomMode(mode).catchError((Object e) {
      widget.controller.showToast(e is EmbyViewFailure ? e.reason : '切换画面比例失败', icon: EvIcons.warn);
    }));
  }

  void _toggleAnime4k(bool currentlyRequested) {
    widget.controller.reportActivity();
    unawaited(widget.controller.session.setAnime4k(!currentlyRequested).catchError((Object e) {
      widget.controller.showToast(e is EmbyViewFailure ? e.reason : '切换 Anime4K 失败', icon: EvIcons.warn);
    }));
  }

  Future<void> _runOutput(Future<void> Function() fn, String fallbackErr) async {
    final c = widget.controller;
    c.reportActivity();
    try {
      await fn();
    } on EmbyViewFailure catch (f) {
      c.showToast(f.reason, icon: EvIcons.warn);
    } catch (_) {
      c.showToast(fallbackErr, icon: EvIcons.warn);
    }
  }

  static String _frameRateModeLabel(FrameRateMode mode) => switch (mode) {
    FrameRateMode.off => '关闭',
    FrameRateMode.auto => '自动',
    FrameRateMode.only24p => '仅 24p',
  };

  static String _formatFpsNumber(double value) {
    final nearest = value.roundToDouble();
    if ((value - nearest).abs() < 0.01) return '${nearest.toInt()}';
    return value.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static String _anime4kStateLabel(Anime4kState state) => switch (state) {
    Anime4kState.active => '已生效',
    Anime4kState.pending => '启用中',
    Anime4kState.degraded => '已降级',
    Anime4kState.failed => '启用失败',
    Anime4kState.unsupported => '不支持',
    Anime4kState.off => '已关闭',
  };

  static String _audioSpec(PlaybackTrack tr) {
    final fmt = tr.format?.trim().toUpperCase();
    final codec = switch (fmt) {
      'TRUEHD' => 'TrueHD', 'EAC3' => 'E-AC-3', 'AC3' => 'AC3', null || '' => null, _ => fmt,
    };
    final layout = tr.layout?.trim();
    return [?codec, if (layout != null && layout.isNotEmpty) layout].join(' ');
  }

  static String _nonBtTitle(AudioOutputDevice dev) {
    final raw = dev.name.trim();
    if (dev.kind == AudioOutputKind.hdmi) return raw.isNotEmpty ? raw : '功放';
    if (dev.kind == AudioOutputKind.speaker || raw.isEmpty || raw.toLowerCase().contains('sdk_google')) {
      return '电视扬声器';
    }
    return raw;
  }

  static String _nonBtSubtitle(AudioOutputDevice dev, AudioOutputSnapshot out, String activeSpec) {
    if (out.pendingDeviceId == dev.id) return '切换中…';
    final isCur = out.current?.id == dev.id;
    final isPass = isCur ? out.delivery == AudioDelivery.passthrough : dev.kind == AudioOutputKind.hdmi;
    return [if (activeSpec.isNotEmpty) activeSpec, isPass ? '原码直通' : 'PCM'].join(' · ');
  }

  static String _shortBtName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '蓝牙耳机';
    final short = trimmed.replaceFirst(_kBtBrandRe, '').trim();
    return short.isNotEmpty ? short : trimmed;
  }

  static String _formatCodec(String raw) => switch (raw.trim().toLowerCase()) {
    'hevc' || 'h265' => 'HEVC', 'h264' || 'avc' => 'H.264', 'av1' => 'AV1', 'vp9' => 'VP9',
    'eac3' => 'E-AC-3', 'ac3' => 'AC-3', 'truehd' => 'TrueHD', 'dts' => 'DTS', 'aac' => 'AAC',
    'flac' => 'FLAC', 'opus' => 'Opus', 'subrip' => 'SRT', 'webvtt' => 'VTT',
    'pgssub' || 'hdmv_pgs_subtitle' => 'PGS', 'dvdsub' || 'dvd_subtitle' => 'VobSub',
    _ => raw.trim().toUpperCase(),
  };

  static String? _inferBitDepth(String? profile) {
    final p = profile?.trim().toLowerCase() ?? '';
    if (p.contains('12')) return '12-bit';
    if (p.contains('10')) return '10-bit';
    if (p.contains('8')) return '8-bit';
    return null;
  }

  static String? _formatChannels(int? channels, String? layout) {
    final l = layout?.trim();
    if (l != null && l.isNotEmpty) return l;
    if (channels == null || channels <= 0) return null;
    return switch (channels) { 1 => '1.0', 2 => '2.0', 6 => '5.1', 8 => '7.1', _ => '$channels 声道' };
  }

  static String? _formatTrackSource(PlaybackTrackSource? src) => switch (src) {
    PlaybackTrackSource.embedded => '内嵌', PlaybackTrackSource.embyExternal => '外挂',
    PlaybackTrackSource.nas => 'NAS 本地', PlaybackTrackSource.online => '在线下载',
    PlaybackTrackSource.ai => 'AI 字幕', null => null,
  };

  static int? _totalBitrate(PlaybackStats s) {
    final v = s.videoBitrateBps, a = s.audioBitrateBps;
    if (v != null && v > 0 && a != null && a > 0) return v + a;
    if (v != null && v > 0) return v;
    return (a != null && a > 0) ? a : null;
  }

  Widget _sectionHeader(EvTheme theme, EvTvTokens tokens, EvTvScale scale, String title) => Padding(
    padding: EdgeInsets.fromLTRB(scale.dp(6), scale.dp(22), scale.dp(6), scale.dp(10)),
    child: Text(
      title, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600,
        color: tokens.isPaper ? tokens.inkMuted : const Color.fromRGBO(255, 255, 255, 0.55), height: 1.15),
    ),
  );

  Widget _buildLockButton(EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final isPaper = tokens.isPaper;
    return Padding(
      padding: EdgeInsets.only(top: scale.dp(6), bottom: scale.dp(4)),
      child: EvTvFocusable(
        key: const Key('ev_tv_right_play_lock_btn'),
        kind: EvTvFocusKind.button,
        enableScale: false,
        focusNode: _lockBtnFocus,
        semanticLabel: '锁定画面，防误触',
        onActivity: widget.controller.reportActivity,
        onFocusChange: (f) { if (f) _ensureVisibleFor(_lockBtnFocus); },
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
          if (a == EvTvAction.up) { widget.onExitUp(); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusNode(_frameRateFocus); return KeyEventResult.handled; }
          if (a == EvTvAction.left || a == EvTvAction.right) return KeyEventResult.handled;
          if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
        onSelect: _triggerLock,
        builder: (_, focused) {
          final bg = isPaper ? (focused ? tokens.focusBg : _kPaperTerracotta) : const Color(0xFFF5F5F7);
          final fg = isPaper ? (focused ? tokens.focusFg : const Color(0xFFFFFFFF)) : const Color(0xFF0B0B0D);
          final subFg = isPaper ? fg.withValues(alpha: 0.78) : const Color.fromRGBO(11, 11, 13, 0.62);
          final border = focused
              ? Border.all(color: isPaper ? tokens.focusFg : const Color(0xFF0B0B0D), width: math.max(2.5, scale.dp(3)))
              : null;
          final shadows = focused
              ? [BoxShadow(color: isPaper ? tokens.focusBg : const Color(0xFFFFFFFF), spreadRadius: scale.dp(isPaper ? 4 : 3))]
              : null;
          return AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out,
            height: scale.dp(92), padding: EdgeInsets.symmetric(horizontal: scale.dp(24)),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border, boxShadow: shadows),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              EvIcon(EvIcons.lock, size: scale.dp(28), color: fg, forcePaper: false),
              SizedBox(width: scale.dp(12)),
              Flexible(child: Text.rich(TextSpan(children: [
                TextSpan(text: '锁定画面', style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: fg, height: 1.1)),
                TextSpan(text: ' · 防误触', style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: subFg, height: 1.1)),
              ]), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          );
        },
      ),
    );
  }

  Widget _buildToggleSettingRow(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, {
    required Key key, required Key statusKey, required FocusNode node,
    required String title, required String subtitle, required String statusLabel,
    required Color statusColor, required Color subInk,
    required FocusNode? upTarget, required FocusNode? downTarget,
    required VoidCallback onSelect,
  }) {
    final isPaper = tokens.isPaper;
    return Padding(
      padding: EdgeInsets.all(scale.dp(6)),
      child: EvTvFocusable(
        key: key, kind: EvTvFocusKind.button, enableScale: false, focusNode: node,
        semanticLabel: '$title，$statusLabel',
        onActivity: widget.controller.reportActivity,
        onFocusChange: (f) { if (f) _ensureVisibleFor(node); },
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
          if (a == EvTvAction.up) { _focusNode(upTarget); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusNode(downTarget); return KeyEventResult.handled; }
          if (a == EvTvAction.left || a == EvTvAction.right) return KeyEventResult.handled;
          if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
        onSelect: onSelect,
        builder: (_, focused) {
          final rowBg = isPaper
              ? (focused ? tokens.focusBg : const Color(0x00000000))
              : (focused ? const Color.fromRGBO(255, 255, 255, 0.14) : const Color(0x00000000));
          final titleFg = isPaper && focused ? tokens.focusFg : tokens.ink;
          final descFg = isPaper && focused ? tokens.focusFg.withValues(alpha: 0.78) : subInk;
          final statFg = isPaper && focused ? tokens.focusFg : statusColor;
          final border = !isPaper && focused
              ? Border.all(color: const Color(0xFFFFFFFF), width: math.max(2.0, scale.dp(3)))
              : null;
          return AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out,
            padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(12)),
            decoration: BoxDecoration(color: rowBg, borderRadius: BorderRadius.circular(scale.dp(18)), border: border),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: titleFg, height: 1.15)),
                SizedBox(height: scale.dp(4)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.aux, color: descFg, height: 1.2).copyWith(fontFeatures: _kTabular)),
              ])),
              SizedBox(width: scale.dp(12)),
              Text(statusLabel, key: statusKey, maxLines: 1, softWrap: false,
                style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: statFg, height: 1.15)),
            ]),
          );
        },
      ),
    );
  }

  Widget _buildConnectionAndVideoCard(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot snap, {
    required bool showAnime4k, required FocusNode? firstOutputNode,
  }) {
    final isPaper = tokens.isPaper;
    final cardBg = isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.05);
    final cardBorder = isPaper ? _kPaperBorder : const Color.fromRGBO(255, 255, 255, 0.07);
    final dividerColor = isPaper ? _kPaperBorder : const Color.fromRGBO(255, 255, 255, 0.08);
    final subInk = isPaper ? tokens.inkMuted : const Color.fromRGBO(255, 255, 255, 0.58);
    final okColor = isPaper ? _kPaperOlive : _kCinemaOk;
    final errorColor = isPaper ? _kPaperTerracotta : _kCinemaError;
    final warnColor = isPaper ? _kPaperWarn : _kCinemaWarn;

    final origin = snap.stats?.origin ?? snap.quality?.origin;
    final isDirect115 = origin == MediaOrigin.direct115;
    final speed = evFormatDownloadSpeed(snap.downloadSpeedBytesPerSec);
    final rawAddr = _account?.activeAddress?.url ?? _account?.serverAddress;
    final displayAddr = (rawAddr != null && rawAddr.trim().isNotEmpty) ? formatServerAddressForDisplay(rawAddr) : null;
    final originSub = <String>[
      if (isDirect115) ...['strm', ?speed, if (_prefs.preResolve115) '已预解析']
      else ...['SMB', speed ?? '直接播放原画'],
      if (displayAddr != null && displayAddr.isNotEmpty) displayAddr,
    ].join(' · ');

    final isDisconnected = _account?.connection == ConnectionState.disconnected;
    final isBuffering = snap.phase == PlaybackPhase.buffering ||
        snap.phase == PlaybackPhase.opening || snap.phase == PlaybackPhase.preparing;
    final connLabel = isDisconnected ? '离线/重连中' : (isBuffering ? '缓冲中' : '已连接');
    final connColor = isDisconnected ? errorColor : (isBuffering ? subInk : okColor);

    final frMode = _prefs.frameRateMode;
    final fr = snap.frameRate;
    final srcFps = fr.sourceFps ?? snap.stats?.videoFrameRate;
    final displayHz = fr.displayHz;
    final frSub = (srcFps != null && displayHz != null && srcFps > 0 && displayHz > 0)
        ? '${_formatFpsNumber(srcFps)} → 电视 ${_formatFpsNumber(displayHz)} Hz'
        : (srcFps != null && srcFps > 0)
            ? '源片 ${_formatFpsNumber(srcFps)} fps · ${_frameRateModeLabel(frMode)}'
            : (fr.state == FrameRateState.unsupported ? '当前设备不支持自动切换' : '按 OK 切换：关闭 / 自动 / 仅 24p');
    final frMatched = fr.state == FrameRateState.matched && frMode != FrameRateMode.off;
    final frStatusLabel = frMatched ? '已匹配' : (fr.state == FrameRateState.switching ? '切换中…' : _frameRateModeLabel(frMode));

    final zoomIdx = _kZoomModes.indexOf(snap.zoomMode).clamp(0, 2);
    final activeZoomNode = _zoomNodes[zoomIdx];
    final a4k = snap.anime4k;
    final a4kStatusColor = switch (a4k.state) {
      Anime4kState.active => okColor, Anime4kState.degraded => warnColor,
      Anime4kState.failed => errorColor, _ => subInk,
    };

    return Container(
      key: const Key('ev_tv_right_play_connection_card'),
      decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(scale.dp(24)), border: Border.all(color: cardBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          key: const Key('ev_tv_right_play_origin_row'),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(18)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(isDirect115 ? '115 直连' : 'NAS 本地', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.15)),
              SizedBox(height: scale.dp(4)),
              Text(originSub, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.type.aux, color: subInk, height: 1.25).copyWith(fontFeatures: _kTabular)),
            ])),
            SizedBox(width: scale.dp(14)),
            Text(connLabel, key: const Key('ev_tv_right_play_connection_status'), maxLines: 1, softWrap: false,
              style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: connColor, height: 1.15)),
          ]),
        ),
        Container(height: 1, color: dividerColor),
        _buildToggleSettingRow(
          theme, tokens, scale,
          key: const Key('ev_tv_right_play_framerate_row'),
          statusKey: const Key('ev_tv_right_play_framerate_status'),
          node: _frameRateFocus, title: '帧率匹配', subtitle: frSub,
          statusLabel: frStatusLabel, statusColor: frMatched ? okColor : subInk, subInk: subInk,
          upTarget: _lockBtnFocus, downTarget: activeZoomNode, onSelect: _cycleFrameRateMode,
        ),
        Container(height: 1, color: dividerColor),
        Padding(
          key: const Key('ev_tv_right_play_zoom_row'),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(14)),
          child: Row(children: [
            Text('画面比例', maxLines: 1, softWrap: false,
              style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.15)),
            const Spacer(),
            Container(
              key: const Key('ev_tv_right_play_zoom_seg'),
              padding: EdgeInsets.all(scale.dp(4)),
              decoration: BoxDecoration(
                color: isPaper ? _kPaperSubFill : const Color.fromRGBO(255, 255, 255, 0.08),
                borderRadius: BorderRadius.circular(scale.dp(14)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < _kZoomModes.length; i++) ...[
                  if (i > 0) SizedBox(width: scale.dp(4)),
                  _buildZoomSegment(theme, tokens, scale, index: i, mode: _kZoomModes[i],
                    selected: snap.zoomMode == _kZoomModes[i],
                    downTarget: showAnime4k ? _anime4kFocus : (firstOutputNode ?? _statsFocus)),
                ],
              ]),
            ),
          ]),
        ),
        if (showAnime4k) ...[
          Container(height: 1, color: dividerColor),
          _buildToggleSettingRow(
            theme, tokens, scale,
            key: const Key('ev_tv_right_play_anime4k_row'),
            statusKey: const Key('ev_tv_right_play_anime4k_status'),
            node: _anime4kFocus, title: 'Anime4K',
            subtitle: a4k.reason?.trim().isNotEmpty == true ? a4k.reason!.trim() : '线条重建画质增强',
            statusLabel: _anime4kStateLabel(a4k.state), statusColor: a4kStatusColor, subInk: subInk,
            upTarget: activeZoomNode, downTarget: firstOutputNode ?? _statsFocus,
            onSelect: () => _toggleAnime4k(a4k.requested),
          ),
        ],
      ]),
    );
  }

  Widget _buildZoomSegment(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, {
    required int index, required VideoZoomMode mode, required bool selected, required FocusNode downTarget,
  }) {
    final isPaper = tokens.isPaper;
    final label = evZoomModeLabel(mode);
    final node = _zoomNodes[index];
    return EvTvFocusable(
      key: Key('ev_tv_right_play_zoom_${mode.name}'),
      kind: EvTvFocusKind.button, enableScale: false, focusNode: node,
      semanticLabel: '画面比例 $label',
      onActivity: widget.controller.reportActivity,
      onFocusChange: (f) { if (f) _ensureVisibleFor(node); },
      onKeyEvent: (_, e) {
        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
        if (a == EvTvAction.left) { if (index > 0) _focusNode(_zoomNodes[index - 1]); return KeyEventResult.handled; }
        if (a == EvTvAction.right) { if (index + 1 < _zoomNodes.length) _focusNode(_zoomNodes[index + 1]); return KeyEventResult.handled; }
        if (a == EvTvAction.up) { _focusNode(_frameRateFocus); return KeyEventResult.handled; }
        if (a == EvTvAction.down) { _focusNode(downTarget); return KeyEventResult.handled; }
        if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      onSelect: () => _selectZoom(mode),
      builder: (_, focused) {
        final bg = isPaper
            ? (focused ? tokens.focusBg : (selected ? const Color(0xFFFFFFFF) : const Color(0x00000000)))
            : (focused
                ? (selected ? const Color.fromRGBO(255, 255, 255, 0.24) : const Color.fromRGBO(255, 255, 255, 0.14))
                : (selected ? const Color.fromRGBO(255, 255, 255, 0.18) : const Color(0x00000000)));
        final fg = isPaper
            ? (focused ? tokens.focusFg : (selected ? tokens.ink : tokens.inkMuted))
            : (focused || selected ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.62));
        final border = isPaper
            ? (!focused && selected ? Border.all(color: _kPaperBorder) : null)
            : (focused ? Border.all(color: const Color(0xFFFFFFFF), width: math.max(2.0, scale.dp(3))) : null);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out,
          padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(8)),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(10)), border: border),
          child: Text(label, maxLines: 1, softWrap: false,
            style: theme.bodyStyle(scale.type.body, fontWeight: (selected || focused) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.15)),
        );
      },
    );
  }

  Widget _buildAudioOutputSection(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot snap, {
    required List<AudioOutputDevice> nonBtDevices, required List<AudioOutputDevice> btDevices, required FocusNode upTarget,
  }) {
    final isPaper = tokens.isPaper;
    final out = snap.audioOutput;
    final activeTrack = snap.audioTracks.where((t) => t.id == snap.selectedAudioId).firstOrNull ?? snap.audioTracks.firstOrNull;
    final activeSpec = activeTrack != null ? _audioSpec(activeTrack) : '';
    var cursor = 0;
    final rows = <Widget>[];

    Widget buildRow({
      required Key key, required int idx, required EvIconData icon, required String title,
      required String subtitle, required bool selected, required bool showChevron, required VoidCallback onSelect,
    }) {
      final node = _outputNodes[idx], total = _outputNodes.length;
      return EvTvFocusable(
        key: key, kind: EvTvFocusKind.button, enableScale: false, focusNode: node,
        semanticLabel: '$title，$subtitle',
        onActivity: widget.controller.reportActivity,
        onFocusChange: (f) { if (f) _ensureVisibleFor(node); },
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
          if (a == EvTvAction.up) { _focusNode(idx == 0 ? upTarget : _outputNodes[idx - 1]); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusNode(idx + 1 < total ? _outputNodes[idx + 1] : _statsFocus); return KeyEventResult.handled; }
          if (a == EvTvAction.left || a == EvTvAction.right) return KeyEventResult.handled;
          if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
        onSelect: onSelect,
        builder: (_, focused) {
          final bg = isPaper
              ? (focused ? tokens.focusBg : (selected ? _kPaperSubFill : const Color(0x00000000)))
              : (focused ? const Color.fromRGBO(255, 255, 255, 0.14) : (selected ? const Color.fromRGBO(255, 255, 255, 0.10) : const Color(0x00000000)));
          final titleFg = isPaper ? (focused ? tokens.focusFg : tokens.ink) : const Color(0xFFFFFFFF);
          final subFg = isPaper ? (focused ? tokens.focusFg.withValues(alpha: 0.78) : tokens.inkMuted) : const Color.fromRGBO(255, 255, 255, 0.58);
          final badgeBg = isPaper
              ? (focused ? const Color.fromRGBO(255, 255, 255, 0.16) : (selected ? const Color(0xFFFFFFFF) : _kPaperSubFill))
              : const Color.fromRGBO(255, 255, 255, 0.10);
          final badgeFg = isPaper ? (focused ? tokens.focusFg : tokens.ink) : const Color.fromRGBO(255, 255, 255, 0.88);
          final border = !isPaper && focused ? Border.all(color: const Color(0xFFFFFFFF), width: math.max(2.0, scale.dp(3))) : null;
          return AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out,
            padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(12)),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(18)), border: border),
            child: Row(children: [
              Container(
                width: scale.dp(54), height: scale.dp(54), alignment: Alignment.center,
                decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(scale.dp(14))),
                child: EvIcon(icon, size: scale.dp(26), color: badgeFg, forcePaper: isPaper && !focused),
              ),
              SizedBox(width: scale.dp(16)),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: titleFg, height: 1.15)),
                SizedBox(height: scale.dp(3)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.aux, color: subFg, height: 1.2)),
              ])),
              SizedBox(width: scale.dp(12)),
              if (selected) EvIcon(EvIcons.check, size: scale.dp(26), color: titleFg, forcePaper: false)
              else if (showChevron) EvIcon(EvIcons.right, size: scale.dp(24), color: subFg, forcePaper: false),
            ]),
          );
        },
      );
    }

    for (final dev in nonBtDevices) {
      rows.add(buildRow(
        key: Key('ev_tv_right_play_audio_out_${dev.id}'), idx: cursor++, icon: EvIcons.audio,
        title: _nonBtTitle(dev), subtitle: _nonBtSubtitle(dev, out, activeSpec),
        selected: out.current?.id == dev.id, showChevron: false,
        onSelect: () => unawaited(_runOutput(() => widget.controller.session.selectAudioOutput(dev.id), '切换声音输出失败')),
      ));
    }
    if (btDevices.isNotEmpty) {
      for (final bt in btDevices) {
        rows.add(buildRow(
          key: Key('ev_tv_right_play_audio_out_${bt.id}'), idx: cursor++, icon: EvTvPlayerIcons.headphones,
          title: '蓝牙耳机', subtitle: out.pendingDeviceId == bt.id ? '切换中…' : '${_shortBtName(bt.name)} · 电视解码为 2.0',
          selected: out.current?.id == bt.id, showChevron: false,
          onSelect: () => unawaited(_runOutput(() => widget.controller.session.selectAudioOutput(bt.id), '切换声音输出失败')),
        ));
      }
    } else {
      rows.add(buildRow(
        key: const Key('ev_tv_right_play_bt_settings'), idx: cursor++, icon: EvTvPlayerIcons.headphones,
        title: '连接蓝牙耳机…', subtitle: '未连接耳机 · 打开系统蓝牙设置',
        selected: false, showChevron: true,
        onSelect: () => unawaited(_runOutput(widget.controller.session.openAudioOutputSettings, '无法打开系统蓝牙设置')),
      ));
    }

    return Container(
      key: const Key('ev_tv_right_play_audio_output_list'),
      padding: EdgeInsets.all(scale.dp(6)),
      decoration: BoxDecoration(
        color: isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.05),
        borderRadius: BorderRadius.circular(scale.dp(24)),
        border: Border.all(color: isPaper ? _kPaperBorder : const Color.fromRGBO(255, 255, 255, 0.07)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (out.failure != null && out.failure!.reason.trim().isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(scale.dp(14), scale.dp(8), scale.dp(14), scale.dp(8)),
            child: Text(out.failure!.reason, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.bodyStyle(scale.type.aux, color: isPaper ? _kPaperTerracotta : _kCinemaError)),
          ),
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) SizedBox(height: scale.dp(4)), rows[i]],
      ]),
    );
  }

  Widget _buildStatsCard(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot snap, {required FocusNode upTarget}
  ) {
    final isPaper = tokens.isPaper;
    final stats = snap.stats;
    final cardBg = isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.05);
    final cardBorder = isPaper ? _kPaperBorder : const Color.fromRGBO(255, 255, 255, 0.07);
    final dividerColor = isPaper ? _kPaperBorder : const Color.fromRGBO(255, 255, 255, 0.08);
    final subInk = isPaper ? tokens.inkMuted : const Color.fromRGBO(255, 255, 255, 0.56);

    Widget buildBody(bool focused) {
      final border = focused
          ? Border.all(color: isPaper ? tokens.focusBg : const Color(0xFFFFFFFF), width: math.max(2.0, scale.dp(3)))
          : Border.all(color: cardBorder);
      if (stats == null) {
        return Container(
          key: const Key('ev_tv_right_play_stats_card'),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(22)),
          decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(scale.dp(24)), border: border),
          child: Text('暂无播放统计数据', key: const Key('ev_tv_right_play_stats_empty'),
            style: theme.bodyStyle(scale.type.body, color: subInk)),
        );
      }

      final groups = <Widget>[];
      final speed = evFormatDownloadSpeed(snap.downloadSpeedBytesPerSec);
      final totalBps = evFormatBitrateBps(_totalBitrate(stats));
      final containerSize = [
        if (stats.container?.trim().isNotEmpty == true) stats.container!.trim().toUpperCase(),
        ?evFormatFileSizeBytes(stats.fileSizeBytes),
      ].join(' · ');
      final playRows = <(String, Widget)>[
        ('播放方式', _methodBadge(theme, scale, isPaper, stats.playMethod)),
        if (stats.playMethod == PlaybackMethod.transcode && stats.transcodeReasons.isNotEmpty)
          ('转码原因', _statValue(theme, scale, stats.transcodeReasons.join('、'), tokens.ink)),
        if (totalBps != null) ('总码率', _statValue(theme, scale, totalBps, tokens.ink)),
        if (speed != null) ('下载速度', _statValue(theme, scale, speed, tokens.ink)),
        if (containerSize.isNotEmpty) ('容器与体积', _statValue(theme, scale, containerSize, tokens.ink)),
        if (stats.fileName?.trim().isNotEmpty == true) ('文件', _statValue(theme, scale, stats.fileName!.trim(), tokens.ink)),
      ];
      groups.add(_statGroup(theme, scale, key: const Key('ev_tv_right_play_stats_group_play'), title: '播放', rows: playRows, subInk: subInk));

      final codecProfile = [
        if (stats.videoCodec?.trim().isNotEmpty == true) _formatCodec(stats.videoCodec!),
        if (stats.videoProfile?.trim().isNotEmpty == true) stats.videoProfile!.trim(),
      ].join(' · ');
      final fps = evFormatFrameRate(stats.videoFrameRate);
      final rangeParts = [?evNormalizeVideoRange(stats.videoRange, includeSdr: true), ?_inferBitDepth(stats.videoProfile)].join(' · ');
      final vBitrate = evFormatBitrateBps(stats.videoBitrateBps);
      final videoRows = <(String, Widget)>[
        if (codecProfile.isNotEmpty) ('编码', _statValue(theme, scale, codecProfile, tokens.ink)),
        if ((stats.videoWidth ?? 0) > 0 && (stats.videoHeight ?? 0) > 0)
          ('分辨率', _statValue(theme, scale, '${stats.videoWidth}×${stats.videoHeight}', tokens.ink)),
        if (fps != null) ('帧率', _statValue(theme, scale, fps, tokens.ink)),
        if (rangeParts.isNotEmpty) ('动态范围', _statValue(theme, scale, rangeParts, tokens.ink)),
        if (vBitrate != null) ('码率', _statValue(theme, scale, vBitrate, tokens.ink)),
      ];
      if (videoRows.isNotEmpty) {
        groups.add(_statGroup(theme, scale, key: const Key('ev_tv_right_play_stats_group_video'), title: '视频', rows: videoRows, subInk: subInk));
      }

      final ch = _formatChannels(stats.audioChannels, stats.audioChannelLayout);
      final sr = evFormatSampleRate(stats.audioSampleRate);
      final aBitrate = evFormatBitrateBps(stats.audioBitrateBps);
      final audioRows = <(String, Widget)>[
        if (stats.audioCodec?.trim().isNotEmpty == true) ('编码', _statValue(theme, scale, _formatCodec(stats.audioCodec!), tokens.ink)),
        if (ch != null) ('声道', _statValue(theme, scale, ch, tokens.ink)),
        if (sr != null) ('采样率', _statValue(theme, scale, sr, tokens.ink)),
        if (aBitrate != null) ('码率', _statValue(theme, scale, aBitrate, tokens.ink)),
      ];
      if (audioRows.isNotEmpty) {
        groups.add(_statGroup(theme, scale, key: const Key('ev_tv_right_play_stats_group_audio'), title: '音频', rows: audioRows, subInk: subInk));
      }

      final selSub = snap.selectedSubtitleId != null
          ? snap.subtitleTracks.where((t) => t.id == snap.selectedSubtitleId).firstOrNull : null;
      final subTitle = stats.subtitleTitle?.trim().isNotEmpty == true ? stats.subtitleTitle!.trim() : selSub?.name.trim();
      final rawSubFmt = stats.subtitleFormat?.trim().isNotEmpty == true ? stats.subtitleFormat! : selSub?.format;
      final subMeta = [
        if (rawSubFmt != null && rawSubFmt.trim().isNotEmpty) _formatCodec(rawSubFmt),
        ?_formatTrackSource(stats.subtitleSource ?? selSub?.source),
      ].join(' · ');
      final subRows = <(String, Widget)>[
        ('轨道', _statValue(theme, scale, (subTitle != null && subTitle.isNotEmpty) ? subTitle : '已关闭',
            (subTitle != null && subTitle.isNotEmpty) ? tokens.ink : subInk)),
        if (subMeta.isNotEmpty) ('格式与来源', _statValue(theme, scale, subMeta, tokens.ink)),
      ];
      groups.add(_statGroup(theme, scale, key: const Key('ev_tv_right_play_stats_group_sub'), title: '字幕', rows: subRows, subInk: subInk));

      return Container(
        key: const Key('ev_tv_right_play_stats_card'),
        padding: EdgeInsets.all(scale.dp(20)),
        decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(scale.dp(24)), border: border),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) ...[SizedBox(height: scale.dp(14)), Container(height: 1, color: dividerColor), SizedBox(height: scale.dp(14))],
            groups[i],
          ],
        ]),
      );
    }

    return EvTvFocusable(
      kind: EvTvFocusKind.card, enableScale: false, focusNode: _statsFocus, semanticLabel: '播放统计',
      onActivity: widget.controller.reportActivity,
      onFocusChange: (f) { if (f) _ensureVisibleFor(_statsFocus); },
      onKeyEvent: (_, e) {
        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
        if (a == EvTvAction.up) {
          if (_scrollCtrl.hasClients && _scrollCtrl.offset > scale.dp(120)) {
            unawaited(_scrollCtrl.animateTo(math.max(0.0, _scrollCtrl.offset - scale.dp(180)),
                duration: const Duration(milliseconds: 140), curve: EvCurves.out));
            return KeyEventResult.handled;
          }
          _focusNode(upTarget);
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.down) {
          if (_scrollCtrl.hasClients) {
            final maxOff = _scrollCtrl.position.maxScrollExtent;
            if (_scrollCtrl.offset < maxOff - 2) {
              unawaited(_scrollCtrl.animateTo(math.min(maxOff, _scrollCtrl.offset + scale.dp(180)),
                  duration: const Duration(milliseconds: 140), curve: EvCurves.out));
            }
          }
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.left || a == EvTvAction.right) return KeyEventResult.handled;
        if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => buildBody(focused),
    );
  }

  Widget _methodBadge(EvTheme theme, EvTvScale scale, bool isPaper, PlaybackMethod method) {
    final (bg, fg) = switch (method) {
      PlaybackMethod.directPlay => (
        isPaper ? const Color.fromRGBO(95, 115, 70, 0.14) : const Color.fromRGBO(79, 209, 139, 0.18),
        isPaper ? _kPaperOlive : _kCinemaOk,
      ),
      PlaybackMethod.directStream => (
        isPaper ? _kPaperSubFill : const Color.fromRGBO(255, 255, 255, 0.12),
        isPaper ? const Color(0xFF3D3D3A) : const Color(0xFFF5F5F7),
      ),
      PlaybackMethod.transcode => (
        isPaper ? const Color.fromRGBO(181, 107, 18, 0.14) : const Color.fromRGBO(255, 159, 10, 0.18),
        isPaper ? _kPaperWarn : _kCinemaWarn,
      ),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(3)),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(10))),
      child: Text(evPlaybackMethodLabel(method),
        style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: fg, height: 1.15)),
    );
  }

  Widget _statValue(EvTheme theme, EvTvScale scale, String text, Color color) => Text(
    text, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
    style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: color, height: 1.2).copyWith(fontFeatures: _kTabular),
  );

  Widget _statGroup(
    EvTheme theme, EvTvScale scale, {
    required Key key, required String title, required List<(String, Widget)> rows, required Color subInk,
  }) => Column(key: key, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Padding(
      padding: EdgeInsets.only(bottom: scale.dp(10)),
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: subInk, height: 1.15)),
    ),
    for (var i = 0; i < rows.length; i++) ...[
      if (i > 0) SizedBox(height: scale.dp(8)),
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Text(rows[i].$1, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, color: subInk, height: 1.2)),
        SizedBox(width: scale.dp(16)),
        Expanded(child: Align(alignment: Alignment.centerRight, child: rows[i].$2)),
      ]),
    ],
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: widget.controller.snapshot,
      builder: (_, snap, _) {
        final showAnime4k = snap.anime4k.state != Anime4kState.unsupported;
        final out = snap.audioOutput;
        final allDevices = out.devices.isNotEmpty
            ? out.devices : (out.current != null ? [out.current!] : const <AudioOutputDevice>[]);
        final nonBtDevices = allDevices.where((d) => d.kind != AudioOutputKind.bluetooth).toList();
        final btDevices = allDevices.where((d) => d.kind == AudioOutputKind.bluetooth).toList();
        _syncOutputNodes(nonBtDevices.length + (btDevices.isNotEmpty ? btDevices.length : 1));

        final activeZoomNode = _zoomNodes[_kZoomModes.indexOf(snap.zoomMode).clamp(0, 2)];
        final firstOut = _outputNodes.isNotEmpty ? _outputNodes.first : null;
        final lastOut = _outputNodes.isNotEmpty ? _outputNodes.last : null;

        return SingleChildScrollView(
          key: const Key('ev_tv_right_play_tab'),
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(scale.dp(24), scale.dp(4), scale.dp(24), scale.dp(28)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _buildLockButton(theme, tokens, scale),
            _sectionHeader(theme, tokens, scale, '连接与画面'),
            _buildConnectionAndVideoCard(theme, tokens, scale, snap, showAnime4k: showAnime4k, firstOutputNode: firstOut),
            _sectionHeader(theme, tokens, scale, '声音输出'),
            _buildAudioOutputSection(theme, tokens, scale, snap,
              nonBtDevices: nonBtDevices, btDevices: btDevices, upTarget: showAnime4k ? _anime4kFocus : activeZoomNode),
            _sectionHeader(theme, tokens, scale, '播放统计'),
            _buildStatsCard(theme, tokens, scale, snap, upTarget: lastOut ?? (showAnime4k ? _anime4kFocus : activeZoomNode)),
          ]),
        );
      },
    );
  }
}
