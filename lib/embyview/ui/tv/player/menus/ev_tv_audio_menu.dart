import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

final RegExp _kBtBrandRe = RegExp(
  r'^(?:Sony|Apple|Bose|Samsung|JBL|Sennheiser|Xiaomi|Huawei|Edifier|Anker|Marshall|Beats)\s+',
  caseSensitive: false,
);

/// Audio tracks + Audio output popup menu aligned with `p04-pop-audio-bt.png`
/// and `p05-pop-audio-nobt.png` (`proto.js:2115-2123`).
class EvTvAudioMenu extends StatefulWidget {
  const EvTvAudioMenu({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvAudioMenu> createState() => _EvTvAudioMenuState();
}

class _EvTvAudioMenuState extends State<EvTvAudioMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_audio_menu_scope');
  final List<FocusNode> _nodes = [];
  bool _initialFocusScheduled = false;

  void _syncNodes(int count, int initial) {
    final resized = evTvResizeFocusNodes(_nodes, count, 'ev_tv_audio_opt');
    if (!resized && _initialFocusScheduled) return;
    _initialFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _nodes.isEmpty) return;
      final t = _nodes[initial.clamp(0, _nodes.length - 1)];
      if (evTvFocusUsable(t)) t.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _scope.dispose();
    super.dispose();
  }

  String _audioTitle(PlaybackTrack tr) {
    final name = tr.name.trim();
    final commentary =
        name.contains('评论') || name.toLowerCase().contains('commentary');
    final lang = evTrackLanguage(tr.language, name);
    final base = lang.code == 'en'
        ? '英语'
        : lang.code == 'zh'
            ? '中文'
            : (lang.code != null && lang.title.isNotEmpty)
                ? lang.title
                : (name.isNotEmpty ? name : '未知音轨');
    return commentary ? '$base · 导演评论' : base;
  }

  String _audioSpec(PlaybackTrack tr) {
    final fmt = tr.format?.trim().toUpperCase();
    final codec = switch (fmt) {
      'TRUEHD' => 'TrueHD',
      'EAC3' => 'E-AC-3',
      'AC3' => 'AC3',
      null || '' => null,
      _ => fmt,
    };
    final layout = tr.layout?.trim();
    return [?codec, if (layout != null && layout.isNotEmpty) layout].join(' ');
  }

  String _nonBtTitle(AudioOutputDevice dev) {
    final raw = dev.name.trim();
    if (dev.kind == AudioOutputKind.hdmi) {
      return raw.isNotEmpty ? raw : '功放';
    }
    if (dev.kind == AudioOutputKind.speaker ||
        raw.isEmpty ||
        raw.toLowerCase().contains('sdk_google')) {
      return '电视扬声器';
    }
    return raw;
  }

  String _nonBtSubtitle(
    AudioOutputDevice dev,
    AudioOutputSnapshot out,
    String activeSpec,
  ) {
    if (out.pendingDeviceId == dev.id) return '切换中…';
    final isCur = out.current?.id == dev.id;
    final isPassthrough = isCur
        ? out.delivery == AudioDelivery.passthrough
        : dev.kind == AudioOutputKind.hdmi;
    final mode = isPassthrough ? '原码直通' : 'PCM';
    return [if (activeSpec.isNotEmpty) activeSpec, mode].join(' · ');
  }

  String _shortBtName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '蓝牙耳机';
    final short = trimmed.replaceFirst(_kBtBrandRe, '').trim();
    return short.isNotEmpty ? short : trimmed;
  }

  Future<void> _runOutput(
    Future<void> Function() fn,
    String fallbackErr, {
    bool close = false,
  }) async {
    final c = widget.controller;
    c.reportActivity();
    if (close) c.closeMenu();
    try {
      await fn();
    } on EmbyViewFailure catch (f) {
      c.showToast(f.reason, icon: EvIcons.warn);
    } catch (_) {
      c.showToast(fallbackErr, icon: EvIcons.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;

    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: c.metaSnapshot,
      builder: (_, snap, _) {
        final tracks = snap.audioTracks;
        final out = snap.audioOutput;
        final allDevices = out.devices.isNotEmpty
            ? out.devices
            : (out.current != null
                  ? [out.current!]
                  : const <AudioOutputDevice>[]);
        final nonBtDevices = allDevices
            .where((d) => d.kind != AudioOutputKind.bluetooth)
            .toList();
        final btDevices = allDevices
            .where((d) => d.kind == AudioOutputKind.bluetooth)
            .toList();
        final activeTrack =
            tracks.where((t) => t.id == snap.selectedAudioId).firstOrNull ??
            tracks.firstOrNull;
        final activeSpec = activeTrack != null ? _audioSpec(activeTrack) : '';

        final outputRowCount =
            nonBtDevices.length + (btDevices.isNotEmpty ? btDevices.length : 1);
        final totalCount = tracks.length + outputRowCount;
        final selIdx = tracks.indexWhere((t) => t.id == snap.selectedAudioId);
        _syncNodes(totalCount, selIdx >= 0 ? selIdx : 0);

        KeyEventResult onKey(int i, KeyEvent e) =>
            evTvMenuListKey(_nodes, i, e, onBack: c.closeMenu);

        var cursor = 0;
        final mutedFg = tokens.isPaper
            ? tokens.inkMuted
            : const Color.fromRGBO(255, 255, 255, 0.54);

        final trackWidgets = <Widget>[
          if (tracks.isEmpty)
            Padding(
              key: const Key('ev_tv_audio_empty'),
              padding: EdgeInsets.symmetric(
                horizontal: scale.dp(16),
                vertical: scale.dp(12),
              ),
              child: Text(
                '无可选音轨',
                style: theme.bodyStyle(scale.type.body, color: mutedFg),
              ),
            )
          else
            for (var i = 0; i < tracks.length; i++)
              () {
                final tr = tracks[i];
                final idx = cursor++;
                final sel = tr.id == snap.selectedAudioId;
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_audio_track_${tr.id}'),
                  focusNode: _nodes[idx],
                  checked: sel,
                  currentAccent: sel,
                  title: _audioTitle(tr),
                  subtitle: _audioSpec(tr),
                  tag: i == 0 ? '默认' : null,
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => onKey(idx, e),
                  onSelect: () {
                    unawaited(
                      c.session.selectAudio(tr.id).catchError((_) {}),
                    );
                    c.closeMenu();
                  },
                );
              }(),
        ];

        final outputWidgets = <Widget>[
          const EvTvPlayerMenuSep(),
          const EvTvPlayerMenuHeader(title: '声音输出'),
          if (out.failure != null &&
              out.failure!.reason.trim().isNotEmpty)
            Padding(
              key: const Key('ev_tv_audio_output_error'),
              padding: EdgeInsets.fromLTRB(
                scale.dp(16),
                0,
                scale.dp(16),
                scale.dp(8),
              ),
              child: Text(
                out.failure!.reason,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(
                  scale.type.aux,
                  color: tokens.isPaper
                      ? const Color(0xFFB3261E)
                      : const Color(0xFFFF8E80),
                ),
              ),
            ),
          for (final dev in nonBtDevices)
            () {
              final idx = cursor++;
              final isCur = out.current?.id == dev.id;
              return EvTvPlayerMenuOption(
                key: Key('ev_tv_audio_output_${dev.id}'),
                focusNode: _nodes[idx],
                checked: isCur,
                currentAccent: isCur,
                title: _nonBtTitle(dev),
                subtitle: _nonBtSubtitle(dev, out, activeSpec),
                trailingIcon: EvIcons.audio,
                onActivity: c.reportActivity,
                onKeyEvent: (_, e) => onKey(idx, e),
                onSelect: () => unawaited(
                  _runOutput(
                    () => c.session.selectAudioOutput(dev.id),
                    '切换声音输出失败',
                  ),
                ),
              );
            }(),
          if (btDevices.isNotEmpty)
            for (final bt in btDevices)
              () {
                final idx = cursor++;
                final isCur = out.current?.id == bt.id;
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_audio_output_${bt.id}'),
                  focusNode: _nodes[idx],
                  checked: isCur,
                  currentAccent: isCur,
                  title: '蓝牙耳机',
                  subtitle: out.pendingDeviceId == bt.id
                      ? '切换中…'
                      : '${_shortBtName(bt.name)} · 电视解码为 2.0',
                  trailingIcon: EvTvPlayerIcons.headphones,
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => onKey(idx, e),
                  onSelect: () => unawaited(
                    _runOutput(
                      () => c.session.selectAudioOutput(bt.id),
                      '切换声音输出失败',
                    ),
                  ),
                );
              }()
          else
            () {
              final idx = cursor++;
              return EvTvPlayerMenuOption(
                key: const Key('ev_tv_audio_menu_bt_settings'),
                focusNode: _nodes[idx],
                icon: EvTvPlayerIcons.headphones,
                title: '连接蓝牙耳机…',
                subtitle: '未连接耳机 · 打开系统蓝牙设置',
                showChevron: true,
                onActivity: c.reportActivity,
                onKeyEvent: (_, e) => onKey(idx, e),
                onSelect: () => unawaited(
                  _runOutput(
                    c.session.openAudioOutputSettings,
                    '无法打开系统蓝牙设置',
                    close: true,
                  ),
                ),
              );
            }(),
        ];

        return FocusScope(
          node: _scope,
          autofocus: true,
          child: EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_audio'),
            widthDu: 570,
            maxHeightDu: 780,
            header: const EvTvPlayerMenuHeader(title: '音轨'),
            footer: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: outputWidgets,
            ),
            child: EvTvPlayerMenuFadeScroll(
              maxHeightDu: 386,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: trackWidgets,
              ),
            ),
          ),
        );
      },
    );
  }
}
