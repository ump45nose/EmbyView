import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

/// Audio tracks + Audio output popup menu (`playerAudio` in `tv.html`).
class EvTvAudioMenu extends StatefulWidget {
  const EvTvAudioMenu({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvAudioMenu> createState() => _EvTvAudioMenuState();
}

class _EvTvAudioMenuState extends State<EvTvAudioMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_audio_menu_scope');
  final List<FocusNode> _nodes = [];

  void _syncNodes(int count, int initial) {
    if (!evTvResizeFocusNodes(_nodes, count, 'ev_tv_audio_opt')) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _nodes.isEmpty) return;
      final t = _nodes[initial.clamp(0, _nodes.length - 1)];
      if (evTvFocusUsable(t)) t.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    _scope.dispose();
    super.dispose();
  }

  String _audioTitle(PlaybackTrack tr) {
    final name = tr.name.trim(), commentary = name.contains('评论') || name.toLowerCase().contains('commentary');
    final lang = evTrackLanguage(tr.language, name);
    final base = lang.code == 'en' ? '英语' : lang.code == 'zh' ? '中文'
        : (lang.code != null && lang.title.isNotEmpty) ? lang.title : (name.isNotEmpty ? name : '未知音轨');
    return commentary ? '$base · 导演评论' : base;
  }

  String _audioMeta(PlaybackTrack tr, AudioOutputSnapshot out, bool selected) {
    final fmt = tr.format?.trim().toUpperCase();
    final codec = switch (fmt) { 'TRUEHD' => 'TrueHD', 'EAC3' => 'E-AC-3', 'AC3' => 'AC3', null || '' => null, _ => fmt };
    final layout = tr.layout?.trim();
    final spec = [?codec, if (layout != null && layout.isNotEmpty) layout].join(' ');
    return [if (spec.isNotEmpty) spec, if (selected && out.delivery == AudioDelivery.passthrough) '直通'].join(' · ');
  }

  EvIconData _deviceIcon(AudioOutputKind k) => switch (k) {
    AudioOutputKind.hdmi => EvTvPlayerIcons.amp,
    AudioOutputKind.bluetooth => EvTvPlayerIcons.headphones,
    AudioOutputKind.speaker => EvIcons.vol,
    AudioOutputKind.other || AudioOutputKind.unknown => EvTvPlayerIcons.amp,
  };

  String _deviceTitle(AudioOutputDevice dev) {
    final raw = dev.name.trim();
    if (dev.kind == AudioOutputKind.speaker || raw.isEmpty || raw.toLowerCase().contains('sdk_google')) {
      return '本机扬声器';
    }
    return raw;
  }

  String _deviceSubtitle(AudioOutputDevice dev, AudioOutputSnapshot out) {
    if (out.pendingDeviceId == dev.id) return '切换中…';
    if (out.current?.id == dev.id) {
      return switch (dev.kind) {
        AudioOutputKind.hdmi => out.delivery == AudioDelivery.passthrough ? '当前设备 · HDMI 原码直通' : '当前设备 · 本机解码',
        AudioOutputKind.bluetooth => out.delivery == AudioDelivery.passthrough ? '当前设备 · 蓝牙直通' : '当前设备 · 蓝牙 · 本机解码立体声',
        AudioOutputKind.speaker => '当前设备 · 本机解码',
        AudioOutputKind.other || AudioOutputKind.unknown => out.delivery == AudioDelivery.passthrough ? '当前设备 · 原码直通' : '当前设备 · 本机解码',
      };
    }
    return switch (dev.kind) {
      AudioOutputKind.hdmi => 'HDMI · 原码直通',
      AudioOutputKind.bluetooth => '蓝牙 · 已连接 · 切过去改为本机解码立体声',
      AudioOutputKind.speaker => '扬声器 · 本机解码',
      AudioOutputKind.other || AudioOutputKind.unknown => '外接输出',
    };
  }

  Future<void> _runOutput(Future<void> Function() fn, String fallbackErr, {bool close = false, AudioOutputDevice? confirmDevice}) async {
    final c = widget.controller;
    c.reportActivity();
    if (close) c.closeMenu();
    try {
      await fn();
      if (confirmDevice != null) {
        c.showToast('已切到 ${_deviceTitle(confirmDevice)}', subtitle: '本机解码', icon: _deviceIcon(confirmDevice.kind));
      }
    }
    on EmbyViewFailure catch (f) { c.showToast(f.reason, icon: EvIcons.warn); }
    catch (_) { c.showToast(fallbackErr, icon: EvIcons.warn); }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: c.metaSnapshot,
      builder: (_, snap, _) {
        final tracks = snap.audioTracks, out = snap.audioOutput;
        final devices = out.devices.isNotEmpty ? out.devices : (out.current != null ? [out.current!] : const <AudioOutputDevice>[]);
        final selIdx = tracks.indexWhere((t) => t.id == snap.selectedAudioId);
        _syncNodes(tracks.length + devices.length + 1, selIdx >= 0 ? selIdx : 0);

        KeyEventResult onKey(int i, KeyEvent e) => evTvMenuListKey(
          _nodes, i, e, onBack: c.closeMenu, onHorizontal: (_) => c.switchMenu(EvTvPlayerMenuKind.subtitles),
        );
        var cursor = 0;

        return FocusScope(
          node: _scope, autofocus: true,
          child: EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_audio'), widthDu: 590,
            header: EvTvPlayerMenuTrackTabs(active: EvTvPlayerMenuKind.audio, onSwitch: c.switchMenu),
            footer: const EvTvPlayerMenuFooter(hints: [
              (keyCap: '▲ ▼', text: '选择'), (keyCap: 'OK', text: '确定'),
              (keyCap: '◀ ▶', text: '换到字幕'), (keyCap: '返回', text: '关闭'),
            ]),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EvTvPlayerMenuHeader(title: '音轨'),
                if (tracks.isEmpty)
                  Padding(padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(10)),
                    child: Text('无可选音轨', style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.50))))
                else
                  for (var i = 0; i < tracks.length; i++) Builder(builder: (_) {
                    final tr = tracks[i], idx = cursor++, sel = tr.id == snap.selectedAudioId;
                    return EvTvPlayerMenuOption(
                      key: Key('ev_tv_audio_track_${tr.id}'), focusNode: _nodes[idx], checked: sel, currentAccent: sel,
                      title: _audioTitle(tr), subtitle: _audioMeta(tr, out, sel), tag: i == 0 ? '默认' : null,
                      onActivity: c.reportActivity, onKeyEvent: (_, e) => onKey(idx, e),
                      onSelect: () { unawaited(c.session.selectAudio(tr.id)); c.closeMenu(); },
                    );
                  }),
                const EvTvPlayerMenuSep(),
                const EvTvPlayerMenuHeader(title: '声音输出'),
                if (out.failure != null && out.failure!.reason.trim().isNotEmpty)
                  Padding(key: const Key('ev_tv_audio_output_error'), padding: EdgeInsets.fromLTRB(scale.dp(16), 0, scale.dp(16), scale.dp(8)),
                    child: Text(out.failure!.reason, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color(0xFFFF8E80)))),
                if (devices.isEmpty)
                  Padding(padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(6)),
                    child: Text('未发现可切换的声音输出设备', style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.50))))
                else
                  for (final dev in devices) Builder(builder: (_) {
                    final idx = cursor++, isCur = out.current?.id == dev.id, isPend = out.pendingDeviceId == dev.id;
                    return EvTvPlayerMenuOption(
                      key: Key('ev_tv_audio_output_${dev.id}'), focusNode: _nodes[idx],
                      icon: _deviceIcon(dev.kind), checked: isCur, currentAccent: isCur,
                      title: _deviceTitle(dev),
                      subtitle: _deviceSubtitle(dev, out), tag: isPend ? '切换中' : (isCur ? '当前' : null),
                      onActivity: c.reportActivity, onKeyEvent: (_, e) => onKey(idx, e),
                      onSelect: () => unawaited(_runOutput(() => c.session.selectAudioOutput(dev.id), '切换声音输出失败', close: isCur, confirmDevice: isCur ? dev : null)),
                    );
                  }),
                const EvTvPlayerMenuSep(),
                Builder(builder: (_) {
                  final idx = cursor++;
                  return EvTvPlayerMenuOption(
                    key: const Key('ev_tv_audio_bt_settings'), focusNode: _nodes[idx],
                    icon: EvTvPlayerIcons.bt, title: '打开系统蓝牙设置', subtitle: '连接新的蓝牙耳机或音箱', showChevron: true,
                    onActivity: c.reportActivity, onKeyEvent: (_, e) => onKey(idx, e),
                    onSelect: () => unawaited(_runOutput(c.session.openAudioOutputSettings, '无法打开系统蓝牙设置', close: true)),
                  );
                }),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// Playback speed popup menu (`0.5×` – `2.0×`).
class EvTvSpeedMenu extends StatefulWidget {
  const EvTvSpeedMenu({super.key, required this.controller});
  final EvTvPlayerController controller;

  @override
  State<EvTvSpeedMenu> createState() => _EvTvSpeedMenuState();
}

class _EvTvSpeedMenuState extends State<EvTvSpeedMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_speed_menu_scope');
  late final _nodes = List.generate(evPlaybackSpeedOptions.length, (i) => FocusNode(debugLabel: 'ev_tv_speed_opt_$i'));

  @override
  void initState() {
    super.initState();
    final cur = widget.controller.snapshot.value.playbackSpeed;
    final initial = evPlaybackSpeedOptions.indexWhere((r) => (r - cur).abs() < 0.01);
    final idx = initial >= 0 ? initial : 2;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_nodes[idx])) _nodes[idx].requestFocus(); });
  }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: c.metaSnapshot,
      builder: (_, snap, _) => FocusScope(
        node: _scope, autofocus: true,
        child: EvTvPlayerMenuShell(
          surfaceKey: const Key('ev_tv_menu_speed'), widthDu: 380,
          header: const EvTvPlayerMenuHeader(title: '播放倍速'),
          footer: const EvTvPlayerMenuFooter(hints: [(keyCap: '▲ ▼', text: '选择'), (keyCap: 'OK', text: '确定'), (keyCap: '返回', text: '关闭')]),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < evPlaybackSpeedOptions.length; i++) Builder(builder: (_) {
                final rate = evPlaybackSpeedOptions[i], sel = (rate - snap.playbackSpeed).abs() < 0.01;
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_speed_opt_$rate'), focusNode: _nodes[i], checked: sel, currentAccent: sel,
                  title: evFormatPlaybackSpeed(rate), tag: (rate - 1.0).abs() < 0.01 ? '默认' : null,
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: c.closeMenu),
                  onSelect: () { unawaited(c.session.setPlaybackSpeed(rate)); c.closeMenu(); },
                );
              }),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Learning menu popup shell (`learnMenu` in `tv.html`, `430 du` wide).
/// Delegates menu items to W3.3 via [contentBuilder] or [EvTvPlayerRegistry.learningMenuContentBuilder].
class EvTvLearningMenu extends StatefulWidget {
  const EvTvLearningMenu({super.key, required this.controller, this.contentBuilder});
  final EvTvPlayerController controller;
  final EvTvPlayerLearningMenuContentBuilder? contentBuilder;

  @override
  State<EvTvLearningMenu> createState() => _EvTvLearningMenuState();
}

class _EvTvLearningMenuState extends State<EvTvLearningMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_learning_menu_scope');
  final _fallbackFocus = FocusNode(debugLabel: 'ev_tv_learning_menu_fallback');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if ((widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder) == null && evTvFocusUsable(_fallbackFocus)) {
        _fallbackFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() { _fallbackFocus.dispose(); _scope.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, slotBuilder = widget.contentBuilder ?? EvTvPlayerRegistry.learningMenuContentBuilder;
    return FocusScope(
      node: _scope, autofocus: true,
      child: EvTvPlayerMenuShell(
        surfaceKey: const Key('ev_tv_menu_learning'), widthDu: 430,
        header: const EvTvPlayerMenuHeader(title: '外语学习'),
        child: slotBuilder != null
            ? SingleChildScrollView(child: slotBuilder(context, c, () => c.closeMenu()))
            : ValueListenableBuilder<bool>(
                valueListenable: c.learningMode,
                builder: (_, inLearning, _) => EvTvPlayerMenuOption(
                  key: const Key('ev_tv_learning_fallback_toggle'), focusNode: _fallbackFocus,
                  icon: inLearning ? EvIcons.x : EvIcons.learn,
                  title: inLearning ? '退出外语学习' : '进入外语学习',
                  onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back
                      ? (() { c.closeMenu(); return KeyEventResult.handled; }())
                      : KeyEventResult.ignored,
                  onSelect: () { c.setLearningMode(!inLearning); c.closeMenu(); },
                ),
              ),
      ),
    );
  }
}
