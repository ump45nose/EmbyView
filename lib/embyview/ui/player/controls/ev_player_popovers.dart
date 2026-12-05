import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

/// Which quick popover is open above the right side of the player control row.
enum EvPlayerPopoverKind { subs, audio, speed, learn }

/// Right-aligned quick popover anchored above `.crow` so center subtitles are
/// never covered. Supports `subs`, `audio`, `speed`, and `learn` menus with
/// 220ms spring pop-in, 140ms pop-out, smooth cross-morph, and keyboard nav.
class EvPlayerQuickPopover extends StatefulWidget {
  const EvPlayerQuickPopover({
    super.key,
    required this.kind,
    required this.snapshot,
    this.subtitleSnapshot,
    this.hasSubtitlePanel = false,
    this.vocabCount = 0,
    this.highlightedIndex = -1,
    required this.onSelectSubtitle,
    this.onSelectSecondarySubtitle,
    required this.onSelectAudio,
    required this.onSetSpeed,
    this.onStartAiSubtitle,
    this.onOpenSubtitleSearch,
    this.onOpenSubtitleStyle,
    this.onOpenAudioSync,
    this.onOpenVocab,
    this.onOpenLearningSettings,
    this.onExitLearning,
    required this.onClose,
  });

  final EvPlayerPopoverKind? kind;
  final PlaybackSnapshot snapshot;
  final SubtitleSnapshot? subtitleSnapshot;
  final bool hasSubtitlePanel;
  final int vocabCount;
  final int highlightedIndex;
  final ValueChanged<String?> onSelectSubtitle;
  final ValueChanged<String?>? onSelectSecondarySubtitle;
  final ValueChanged<String> onSelectAudio;
  final ValueChanged<double> onSetSpeed;
  final VoidCallback? onStartAiSubtitle;
  final VoidCallback? onOpenSubtitleSearch;
  final VoidCallback? onOpenSubtitleStyle;
  final VoidCallback? onOpenAudioSync;
  final VoidCallback? onOpenVocab;
  final VoidCallback? onOpenLearningSettings;
  final VoidCallback? onExitLearning;
  final VoidCallback onClose;

  /// Number of keyboard-selectable options in the active popover (`subs` / `audio`).
  static int selectableCount(EvPlayerPopoverKind? kind, PlaybackSnapshot snap, {bool secondaryMode = false}) {
    if (kind == EvPlayerPopoverKind.subs) {
      if (secondaryMode) {
        return 1 + snap.subtitleTracks.where((t) => t.supportsSecondarySubtitle).length;
      }
      return 1 + snap.subtitleTracks.length;
    }
    if (kind == EvPlayerPopoverKind.audio) {
      return snap.audioTracks.length;
    }
    return 0;
  }

  @override
  State<EvPlayerQuickPopover> createState() => _EvPlayerQuickPopoverState();
}

class _EvPlayerQuickPopoverState extends State<EvPlayerQuickPopover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  EvPlayerPopoverKind? _renderedKind;
  bool _secondaryMode = false;

  @override
  void initState() {
    super.initState();
    _renderedKind = widget.kind;
    _secondaryMode = widget.snapshot.secondarySubtitleId != null;
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 140),
      value: widget.kind != null ? 1.0 : 0.0,
    );
    _ctrl.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (mounted && status == AnimationStatus.dismissed) {
      setState(() => _renderedKind = null);
    }
  }

  @override
  void didUpdateWidget(EvPlayerQuickPopover old) {
    super.didUpdateWidget(old);
    if (widget.kind != null) {
      _renderedKind = widget.kind;
      if (old.kind == null) {
        _secondaryMode = widget.snapshot.secondarySubtitleId != null;
        if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
          _ctrl.value = 1.0;
        } else {
          _ctrl.forward();
        }
      }
    } else if (old.kind != null) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _ctrl.value = 0.0;
        _renderedKind = null;
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onStatus);
    _ctrl.dispose();
    super.dispose();
  }

  static String _sourceLabel(PlaybackTrackSource src) => switch (src) {
    PlaybackTrackSource.embedded => '内嵌',
    PlaybackTrackSource.embyExternal => '外挂',
    PlaybackTrackSource.nas => 'NAS 同目录',
    PlaybackTrackSource.online => '在线下载',
    PlaybackTrackSource.ai => 'AI 生成',
  };

  String _subtitleTrackTitle(PlaybackTrack track) {
    if (track.source == PlaybackTrackSource.ai) return 'AI 中字';
    final name = track.name.trim();
    if (name.contains('双语') || name.toLowerCase().contains('bilingual')) {
      return '中英双语';
    }
    final lang = evTrackLanguage(track.language, name);
    if (lang.code == 'zh') {
      if (lang.title == '简体中文') return '中文（简体）';
      if (lang.title == '繁体中文') return '中文（繁体）';
      return '中文';
    }
    if (lang.code == 'en') return '英语';
    if (lang.code != null && lang.title.isNotEmpty) return lang.title;
    return name.isNotEmpty ? name : '未知字幕';
  }

  String? _subtitleTrackFormat(PlaybackTrack track) {
    final raw = track.format?.trim() ?? '';
    return switch (raw.toLowerCase()) {
      '' => null,
      'subrip' => 'SRT',
      'pgssub' || 'sup' => 'PGS',
      'dvdsub' => 'VobSub',
      'mov_text' => 'TX3G',
      _ => raw.toUpperCase(),
    };
  }

  String _subtitleTrackMeta(PlaybackTrack track) {
    final fmt = _subtitleTrackFormat(track);
    final parts = <String>[
      if (fmt != null && fmt.isNotEmpty) fmt,
      _sourceLabel(track.source),
    ];
    return parts.join(' · ');
  }

  String? _subtitleTrackTag(PlaybackTrack track, int index) {
    final fmt = track.format?.trim().toLowerCase() ?? '';
    if (track.qualifiers.isNotEmpty) return track.qualifiers.first;
    if (fmt == 'ass' || fmt == 'ssa') return '特效';
    if (track.isForced) return '强制';
    if (index == 0 && track.source == PlaybackTrackSource.embedded) return '默认';
    return null;
  }

  String _audioTrackBaseTitle(PlaybackTrack track) {
    final name = track.name.trim();
    final lang = evTrackLanguage(track.language, name);
    return lang.code == 'en'
        ? '英语'
        : lang.code == 'zh'
            ? '中文'
            : (lang.code != null && lang.title.isNotEmpty)
                ? lang.title
                : (name.isNotEmpty ? name : '未知音轨');
  }

  String _audioTrackMeta(PlaybackTrack track) {
    final fmt = track.format?.trim().toUpperCase();
    final layout = track.layout?.trim();
    final parts = <String>[
      if (fmt != null && fmt.isNotEmpty)
        switch (fmt) {
          'TRUEHD' => 'TrueHD',
          'EAC3' => 'E-AC-3',
          'AC3' => 'AC3',
          _ => fmt,
        },
      if (layout != null && layout.isNotEmpty) layout,
    ];
    return parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final activeKind = widget.kind ?? _renderedKind;
    if (activeKind == null && _ctrl.isDismissed) {
      return const SizedBox.shrink();
    }
    final kind = activeKind!;
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final pal = EvPanelPalette.of(t);
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final maxH = math.max(s.rem(14.0), vh - s.rem(12.0));

    final double? width = switch (kind) {
      EvPlayerPopoverKind.subs => s.rem(23.0),
      EvPlayerPopoverKind.audio => s.rem(21.0),
      EvPlayerPopoverKind.speed => null,
      EvPlayerPopoverKind.learn => s.rem(20.0),
    };

    final Widget body = switch (kind) {
      EvPlayerPopoverKind.subs => _buildSubs(t, s, pal, maxH),
      EvPlayerPopoverKind.audio => _buildAudio(t, s, pal, maxH),
      EvPlayerPopoverKind.speed => _buildSpeed(t, s),
      EvPlayerPopoverKind.learn => _buildLearn(t, s, pal),
    };

    final radius = BorderRadius.circular(s.rem(pal.popoverRadiusRem));
    final card = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: pal.softShadow(s),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: pal.blurSigma, sigmaY: pal.blurSigma),
          child: Container(
            key: Key('ev_player_popover_${kind.name}'),
            width: width,
            padding: EdgeInsets.all(kind == EvPlayerPopoverKind.speed ? s.rem(0.6) : s.rem(0.5)),
            decoration: BoxDecoration(
              color: pal.solidBg,
              borderRadius: radius,
              border: Border.all(color: pal.solidBorder),
            ),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: const Cubic(0.2, 0.8, 0.2, 1.0),
              alignment: Alignment.bottomRight,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: KeyedSubtree(key: ValueKey('${kind.name}_$_secondaryMode'), child: body),
              ),
            ),
          ),
        ),
      ),
    );

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: widget.kind == null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: s.rem(5.0),
              bottom: s.rem(5.6),
              child: GestureDetector(
                key: const Key('ev_player_popover_scrim'),
                behavior: HitTestBehavior.translucent,
                onTap: widget.onClose,
              ),
            ),
            Positioned(
              right: s.rem(3.0),
              bottom: s.rem(5.6),
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, child) {
                  final v = const Cubic(0.2, 0.8, 0.2, 1.0).transform(_ctrl.value).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, (1 - v) * s.rem(0.6)),
                      child: Transform.scale(
                        scale: 0.96 + 0.04 * v,
                        alignment: Alignment.bottomRight,
                        child: child,
                      ),
                    ),
                  );
                },
                child: card,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(EvTheme t, EvScale s, EvPanelPalette pal, String title, {Widget? trailing}) => Padding(
    padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.55), s.rem(0.75), s.rem(0.45)),
    child: Row(
      children: [
        Text(
          title,
          style: t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w600, color: pal.ink3).copyWith(letterSpacing: 0.25),
        ),
        const Spacer(),
        ?trailing,
      ],
    ),
  );

  Widget _sep(EvScale s, EvPanelPalette pal) => Container(
    height: 1,
    margin: EdgeInsets.symmetric(horizontal: s.rem(0.5), vertical: s.rem(0.35)),
    color: pal.line,
  );

  Widget _buildSubs(EvTheme t, EvScale s, EvPanelPalette pal, double maxH) {
    final snap = widget.snapshot;
    final tracks = snap.subtitleTracks;
    final hasAiTrack = tracks.any((tr) => tr.source == PlaybackTrackSource.ai);
    final secondaryTracks = tracks.where((tr) => tr.supportsSecondarySubtitle).toList();
    final canSecondary = widget.onSelectSecondarySubtitle != null && secondaryTracks.isNotEmpty;

    final toggle = canSecondary
        ? GestureDetector(
            key: const Key('ev_pop_secondary_toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _secondaryMode = !_secondaryMode);
              if (!_secondaryMode && snap.secondarySubtitleId != null) {
                widget.onSelectSecondarySubtitle?.call(null);
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: s.rem(0.45),
                children: [
                  Text('第二字幕', style: t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w500, color: pal.ink3)),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: s.rem(2.3),
                    height: s.rem(1.35),
                    padding: EdgeInsets.all(s.rem(0.15)),
                    decoration: BoxDecoration(
                      color: _secondaryMode ? pal.toggleOn : pal.toggleOff,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: AnimatedAlign(
                      duration: const Duration(milliseconds: 180),
                      curve: EvCurves.out,
                      alignment: _secondaryMode ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        width: s.rem(1.05),
                        height: s.rem(1.05),
                        decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : null;

    final items = <Widget>[];
    if (_secondaryMode && canSecondary) {
      final secId = snap.secondarySubtitleId;
      final secInfos = evDisambiguateTracks(
        secondaryTracks,
        baseTitleOf: _subtitleTrackTitle,
        formatKeyOf: (tr) => _subtitleTrackFormat(tr) ?? '',
        skipExtra: (tr) => tr.source == PlaybackTrackSource.ai,
      );
      items.add(
        _PopOption(
          key: const Key('ev_pop_sub_sec_off'),
          checked: secId == null,
          highlighted: widget.highlightedIndex == 0,
          title: '关闭第二字幕',
          onTap: () {
            widget.onSelectSecondarySubtitle?.call(null);
            widget.onClose();
          },
        ),
      );
      for (var i = 0; i < secondaryTracks.length; i++) {
        final tr = secondaryTracks[i];
        final info = secInfos[i];
        final sel = tr.id == secId;
        items.add(
          _PopOption(
            key: Key('ev_pop_sub_sec_${tr.id}'),
            checked: sel,
            highlighted: widget.highlightedIndex == i + 1,
            title: info.baseTitle,
            ordinal: info.ordinal,
            extra: info.extra,
            subtitle: _subtitleTrackMeta(tr),
            onTap: () {
              widget.onSelectSecondarySubtitle?.call(tr.id);
              widget.onClose();
            },
          ),
        );
      }
    } else {
      final selId = snap.selectedSubtitleId;
      final subInfos = evDisambiguateTracks(
        tracks,
        baseTitleOf: _subtitleTrackTitle,
        formatKeyOf: (tr) => _subtitleTrackFormat(tr) ?? '',
        skipExtra: (tr) => tr.source == PlaybackTrackSource.ai,
      );
      items.add(
        _PopOption(
          key: const Key('ev_pop_sub_off'),
          checked: selId == null || selId.isEmpty,
          highlighted: widget.highlightedIndex == 0,
          title: '关闭',
          onTap: () {
            widget.onSelectSubtitle(null);
            widget.onClose();
          },
        ),
      );
      for (var i = 0; i < tracks.length; i++) {
        final tr = tracks[i];
        final info = subInfos[i];
        final sel = tr.id == selId;
        items.add(
          _PopOption(
            key: Key('ev_pop_sub_${tr.id}'),
            checked: sel,
            highlighted: widget.highlightedIndex == i + 1,
            title: info.baseTitle,
            ordinal: info.ordinal,
            extra: info.extra,
            subtitle: tr.source == PlaybackTrackSource.ai ? null : _subtitleTrackMeta(tr),
            tag: tr.source == PlaybackTrackSource.ai ? null : _subtitleTrackTag(tr, i),
            trailingIcon: tr.source == PlaybackTrackSource.ai ? EvIcons.aisub : null,
            onTap: () {
              widget.onSelectSubtitle(tr.id);
              widget.onClose();
            },
          ),
        );
      }
      if (!hasAiTrack && widget.hasSubtitlePanel && widget.onStartAiSubtitle != null) {
        items.add(
          _PopOption(
            key: const Key('ev_pop_sub_ai'),
            checked: false,
            title: 'AI 中字',
            trailingIcon: EvIcons.aisub,
            onTap: () {
              widget.onClose();
              widget.onStartAiSubtitle!();
            },
          ),
        );
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(t, s, pal, '字幕', trailing: toggle),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: math.max(s.rem(8), maxH - s.rem(9))),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: items,
            ),
          ),
        ),
        _sep(s, pal),
        if (widget.onOpenSubtitleSearch != null)
          _PopActionRow(
            key: const Key('ev_pop_sub_search'),
            icon: EvIcons.search,
            title: '在线搜索字幕…',
            onTap: () {
              widget.onClose();
              widget.onOpenSubtitleSearch!();
            },
          ),
        if (widget.onOpenSubtitleStyle != null)
          _PopActionRow(
            key: const Key('ev_pop_sub_style'),
            icon: EvIcons.gear,
            title: '样式与偏移',
            showChevron: true,
            onTap: () {
              widget.onClose();
              widget.onOpenSubtitleStyle!();
            },
          ),
      ],
    );
  }

  Widget _buildAudio(EvTheme t, EvScale s, EvPanelPalette pal, double maxH) {
    final snap = widget.snapshot;
    final tracks = snap.audioTracks;
    final audioInfos = evDisambiguateTracks(
      tracks,
      baseTitleOf: _audioTrackBaseTitle,
      formatKeyOf: (tr) => (tr.format ?? '').trim().toLowerCase(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(t, s, pal, '音轨'),
        if (tracks.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.75)),
            child: Text('无可选音轨', style: t.bodyStyle(s.font(0.875), color: pal.ink3)),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.max(s.rem(8), maxH - s.rem(7))),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < tracks.length; i++)
                    _PopOption(
                      key: Key('ev_pop_audio_${tracks[i].id}'),
                      checked: tracks[i].id == snap.selectedAudioId,
                      highlighted: widget.highlightedIndex == i,
                      title: audioInfos[i].baseTitle,
                      ordinal: audioInfos[i].ordinal,
                      extra: audioInfos[i].extra,
                      subtitle: _audioTrackMeta(tracks[i]),
                      tag: i == 0 ? '默认' : null,
                      onTap: () {
                        widget.onSelectAudio(tracks[i].id);
                        widget.onClose();
                      },
                    ),
                ],
              ),
            ),
          ),
        if (widget.onOpenAudioSync != null) ...[
          _sep(s, pal),
          _PopActionRow(
            key: const Key('ev_pop_audio_sync'),
            icon: EvIcons.gear,
            title: '音画同步',
            showChevron: true,
            onTap: () {
              widget.onClose();
              widget.onOpenAudioSync!();
            },
          ),
        ],
      ],
    );
  }

  Widget _buildSpeed(EvTheme t, EvScale s) {
    final cur = widget.snapshot.playbackSpeed;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: s.rem(0.25),
      children: [
        for (final rate in evPlaybackSpeedOptions)
          _SpeedChip(
            key: Key('ev_pop_speed_$rate'),
            label: evFormatPlaybackSpeed(rate),
            selected: (rate - cur).abs() < 0.01,
            onTap: () {
              widget.onSetSpeed(rate);
              widget.onClose();
            },
          ),
      ],
    );
  }

  Widget _buildLearn(EvTheme t, EvScale s, EvPanelPalette pal) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(t, s, pal, '外语学习'),
        if (widget.onOpenVocab != null)
          _PopActionRow(
            key: const Key('ev_pop_learn_vocab'),
            icon: EvIcons.book,
            title: '生词本',
            badge: widget.vocabCount > 0 ? '${widget.vocabCount}' : null,
            showChevron: true,
            onTap: () {
              widget.onClose();
              widget.onOpenVocab!();
            },
          ),
        if (widget.onOpenLearningSettings != null)
          _PopActionRow(
            key: const Key('ev_pop_learn_settings'),
            icon: EvIcons.gear,
            title: '学习设置',
            showChevron: true,
            onTap: () {
              widget.onClose();
              widget.onOpenLearningSettings!();
            },
          ),
        _sep(s, pal),
        if (widget.onExitLearning != null)
          _PopActionRow(
            key: const Key('ev_pop_learn_exit'),
            icon: EvIcons.x,
            title: '退出外语学习',
            onTap: () {
              widget.onClose();
              widget.onExitLearning!();
            },
          ),
      ],
    );
  }
}

class _PopOption extends StatefulWidget {
  const _PopOption({
    super.key,
    required this.checked,
    required this.title,
    this.ordinal,
    this.extra,
    this.subtitle,
    this.tag,
    this.trailingIcon,
    this.highlighted = false,
    required this.onTap,
  });

  final bool checked, highlighted;
  final String title;
  final int? ordinal;
  final String? extra, subtitle, tag;
  final EvIconData? trailingIcon;
  final VoidCallback onTap;

  @override
  State<_PopOption> createState() => _PopOptionState();
}

class _PopOptionState extends State<_PopOption> {
  bool _hov = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final activeBg = (_hov || widget.highlighted || widget.checked) ? pal.fill2 : const Color(0x00000000);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() => _hov = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.55)),
          decoration: BoxDecoration(color: activeBg, borderRadius: BorderRadius.circular(s.rem(0.6))),
          child: Row(
            children: [
              SizedBox(
                width: s.rem(1.15),
                child: widget.checked
                    ? EvIcon(EvIcons.check, size: s.rem(1.05), color: pal.accent, forcePaper: false)
                    : null,
              ),
              SizedBox(width: s.rem(0.65)),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EvTrackTitleRow(
                      title: widget.title,
                      ordinal: widget.ordinal,
                      extra: widget.extra,
                      fontSize: s.font(0.9375),
                      fontWeight: widget.checked ? FontWeight.w600 : FontWeight.w400,
                    ),
                    if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: s.rem(0.08)),
                        child: Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(s.font(0.8125), color: pal.ink3),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.tag != null && widget.tag!.isNotEmpty) ...[
                SizedBox(width: s.rem(0.5)),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: s.rem(0.35), vertical: s.rem(0.06)),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(s.rem(0.3)),
                    border: Border.all(color: pal.line),
                  ),
                  child: Text(widget.tag!, style: t.bodyStyle(s.font(0.75), color: pal.ink3)),
                ),
              ],
              if (widget.trailingIcon != null) ...[
                SizedBox(width: s.rem(0.5)),
                EvIcon(widget.trailingIcon!, size: s.rem(1.15), color: pal.ink2, forcePaper: false),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PopActionRow extends StatefulWidget {
  const _PopActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.badge,
    this.showChevron = false,
    required this.onTap,
  });

  final EvIconData icon;
  final String title;
  final String? badge;
  final bool showChevron;
  final VoidCallback onTap;

  @override
  State<_PopActionRow> createState() => _PopActionRowState();
}

class _PopActionRowState extends State<_PopActionRow> {
  bool _hov = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() => _hov = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.58)),
          decoration: BoxDecoration(
            color: _hov ? pal.fill2 : const Color(0x00000000),
            borderRadius: BorderRadius.circular(s.rem(0.6)),
          ),
          child: Row(
            children: [
              EvIcon(widget.icon, size: s.rem(1.15), color: pal.ink2, forcePaper: false),
              SizedBox(width: s.rem(0.7)),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyStyle(s.font(0.9375), color: pal.ink),
                ),
              ),
              if (widget.badge != null) ...[
                Container(
                  padding: EdgeInsets.symmetric(horizontal: s.rem(0.4), vertical: s.rem(0.06)),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(s.rem(0.3)),
                    border: Border.all(color: pal.line),
                  ),
                  child: Text(
                    widget.badge!,
                    style: t.bodyStyle(s.font(0.75), color: pal.ink3).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
                SizedBox(width: s.rem(0.35)),
              ],
              if (widget.showChevron)
                EvIcon(EvIcons.right, size: s.rem(1.0), color: pal.ink3, forcePaper: false),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedChip extends StatefulWidget {
  const _SpeedChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SpeedChip> createState() => _SpeedChipState();
}

class _SpeedChipState extends State<_SpeedChip> {
  bool _hov = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final bg = widget.selected
        ? pal.speedSelectedBg
        : _hov
            ? pal.fill2
            : const Color(0x00000000);
    final fg = widget.selected ? pal.speedSelectedFg : pal.ink;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hov = true),
      onExit: (_) => setState(() { _hov = false; _down = false; }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: EvCurves.spring,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: s.rem(3.6),
            height: s.rem(2.65),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
            child: Text(
              widget.label,
              maxLines: 1,
              softWrap: false,
              style: t
                  .bodyStyle(s.font(0.9375), fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500, color: fg)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      ),
    );
  }
}
