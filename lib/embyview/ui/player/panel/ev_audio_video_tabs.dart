import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/player/panel/ev_player_panel.dart';

/// Audio track selection tab inside [EvPlayerPanel].
class EvAudioTab extends StatelessWidget {
  const EvAudioTab({super.key, required this.snapshot, required this.onSelectAudio});

  final PlaybackSnapshot snapshot;
  final ValueChanged<String> onSelectAudio;

  static bool _isCommentary(PlaybackTrack track) {
    final nameLower = track.name.toLowerCase();
    return track.name.contains('评论') ||
        nameLower.contains('commentary') ||
        track.id.toLowerCase() == 'cm';
  }

  static String _techSummary(PlaybackTrack t) => [
    for (final v in [t.format, t.layout])
      if (v != null && v.trim().isNotEmpty) v.trim(),
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final tracks = snapshot.audioTracks;
    final displayInfos = evDisambiguateTracks(
      tracks,
      baseTitleOf: (tr) {
        final lang = evTrackLanguage(tr.language, tr.name);
        if (lang.code != null && lang.title.isNotEmpty) return lang.title;
        return tr.name.trim().isNotEmpty ? tr.name.trim() : lang.title;
      },
      formatKeyOf: (tr) => (tr.format ?? '').trim().toLowerCase(),
    );
    String? firstNonCommentaryId;
    for (final tr in tracks) {
      if (!_isCommentary(tr)) {
        firstNonCommentaryId = tr.id;
        break;
      }
    }
    return Column(
      key: const Key('ev_panel_audio_tab'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
      children: [
        const EvPanelHeading('音轨', topMargin: 0.5),
        Container(
          padding: EdgeInsets.all(s.rem(0.25)),
          decoration: BoxDecoration(color: pal.cardBg, borderRadius: BorderRadius.circular(s.rem(1.0)), border: Border.all(color: pal.cardBorder)),
          child: tracks.isEmpty
              ? Padding(padding: EdgeInsets.all(s.rem(0.875)), child: Text('无可选音轨', style: t.bodyStyle(s.font(0.875), color: pal.subInk)))
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < tracks.length; i++) ...[
                    Builder(builder: (_) {
                      final track = tracks[i];
                      final info = displayInfos[i];
                      final commentary = _isCommentary(track);
                      final isOriginal = !commentary && (track.id == firstNonCommentaryId || track.name.contains('原声'));
                      final selected = track.id == snapshot.selectedAudioId;
                      final tech = _techSummary(track);
                      final roleTag = commentary ? '评论' : (isOriginal ? '原声' : null);
                      final icon = commentary
                          ? EvIcons.mic
                          : (isOriginal ? EvIcons.audio : EvIcons.vol);
                      final iconColor = selected
                          ? pal.ink
                          : const Color.fromRGBO(245, 245, 247, 0.64);
                      return EvPanelTrackRow(
                        key: Key('ev_audio_track_${track.id}'),
                        selected: selected,
                        title: info.semanticLabel,
                        titleWidget: EvTrackTitleRow(
                          title: info.baseTitle,
                          ordinal: info.ordinal,
                          extra: info.extra,
                          fontSize: s.font(1.0),
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                        subtitleWidget: (roleTag != null || tech.isNotEmpty)
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: s.rem(0.375),
                                children: [
                                  if (roleTag != null) EvPanelHairlineTag(roleTag),
                                  if (tech.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        tech,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.bodyStyle(s.font(0.8125), color: pal.subInk),
                                      ),
                                    ),
                                ],
                              )
                            : null,
                        onTap: () => onSelectAudio(track.id),
                        badge: SizedBox(
                          width: s.rem(1.625),
                          height: s.rem(1.625),
                          child: Center(
                            child: EvIcon(
                              icon,
                              size: s.rem(1.25),
                              color: iconColor,
                              active: selected,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ]),
        ),
      ],
    );
  }
}

/// Video settings tab (playback speed, aspect/zoom ratio, and Anime4K
/// enhancement) inside [EvPlayerPanel].
class EvVideoTab extends StatelessWidget {
  const EvVideoTab({
    super.key,
    required this.snapshot,
    required this.onToggleAnime4k,
    required this.onStartCompare,
    this.onSetPlaybackSpeed,
    this.onSetZoomMode,
  });

  final PlaybackSnapshot snapshot;
  final VoidCallback onToggleAnime4k, onStartCompare;
  final ValueChanged<double>? onSetPlaybackSpeed;
  final ValueChanged<VideoZoomMode>? onSetZoomMode;

  static String stateLabel(Anime4kState state) => switch (state) {
    Anime4kState.active => '已生效',
    Anime4kState.pending => '启用中',
    Anime4kState.degraded => '已降级',
    Anime4kState.failed => '启用失败',
    Anime4kState.unsupported => '不支持',
    Anime4kState.off => '已关闭',
  };

  static String _sizeText(VideoSize? sz, String? fallback) =>
      sz != null && sz.height > 0 ? '${sz.height}p' : (fallback?.trim().isNotEmpty == true ? fallback!.trim() : '—');

  static String _speedChipLabel(double speed) {
    final rounded2 = (speed * 100).round();
    if (rounded2 % 10 == 0) {
      return (rounded2 / 100).toStringAsFixed(1);
    }
    return (rounded2 / 100).toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final a4k = snapshot.anime4k;
    final canCompare = a4k.state == Anime4kState.active && a4k.comparison == ComparisonState.available;
    final showReason = (a4k.requested && a4k.state != Anime4kState.active && a4k.state != Anime4kState.pending) ||
        ((a4k.state == Anime4kState.failed || a4k.state == Anime4kState.degraded || a4k.state == Anime4kState.unsupported) &&
            a4k.reason?.trim().isNotEmpty == true);
    final reasonText = a4k.reason?.trim().isNotEmpty == true ? a4k.reason!.trim() : stateLabel(a4k.state);
    final inputText = _sizeText(a4k.originalSize, snapshot.quality?.resolution ?? snapshot.item?.quality?.resolution);
    final outputText = _sizeText(a4k.enhancedSize, '—');

    final speedIdx = evPlaybackSpeedOptions.indexWhere(
      (v) => (v - snapshot.playbackSpeed).abs() < 0.01,
    );
    const zoomModes = [VideoZoomMode.fit, VideoZoomMode.fill, VideoZoomMode.stretch];
    final zoomIdx = zoomModes.indexOf(snapshot.zoomMode);

    Widget stat(String label, String val) => Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.625)),
        decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.06), borderRadius: BorderRadius.circular(s.rem(0.75))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(0.8125), color: pal.subInk)),
          SizedBox(height: s.rem(0.125)),
          Text(val, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w700, color: pal.ink).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    );

    return Column(
      key: const Key('ev_panel_video_tab'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
      children: [
        EvPanelHeading('播放倍速', trailing: evFormatPlaybackSpeed(snapshot.playbackSpeed), topMargin: 0.5),
        _PanelSpringSegmented<double>(
          key: const Key('ev_video_speed_seg'),
          options: [
            for (final rate in evPlaybackSpeedOptions)
              _SpringSegmentItem<double>(
                value: rate,
                label: _speedChipLabel(rate),
                semanticLabel: '播放倍速 ${evFormatPlaybackSpeed(rate)}',
                key: Key('ev_video_speed_$rate'),
              ),
          ],
          selectedIndex: speedIdx,
          tabular: true,
          onSelected: onSetPlaybackSpeed,
        ),
        EvPanelHeading('画面比例', trailing: evZoomModeLabel(snapshot.zoomMode), topMargin: 1.125),
        _PanelSpringSegmented<VideoZoomMode>(
          key: const Key('ev_video_zoom_seg'),
          options: [
            for (final mode in zoomModes)
              _SpringSegmentItem<VideoZoomMode>(
                value: mode,
                label: evZoomModeLabel(mode),
                semanticLabel: '画面比例 ${evZoomModeLabel(mode)}',
                key: Key('ev_video_zoom_${mode.name}'),
              ),
          ],
          selectedIndex: zoomIdx,
          onSelected: onSetZoomMode,
        ),
        const EvPanelHeading('画面增强', topMargin: 1.125),
        Container(
          key: const Key('ev_video_a4k_card'), padding: EdgeInsets.all(s.rem(1.125)),
          decoration: BoxDecoration(color: pal.cardBg, borderRadius: BorderRadius.circular(s.rem(1.25)), border: Border.all(color: pal.cardBorder)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(
                width: s.rem(2.625), height: s.rem(2.625), padding: EdgeInsets.all(s.rem(0.5)),
                decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.10), borderRadius: BorderRadius.circular(s.rem(0.75))),
                child: EvIcon(EvIcons.a4k, size: s.rem(1.625), color: pal.ink),
              ),
              SizedBox(width: s.rem(0.75)),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Anime4K', style: t.bodyStyle(s.font(1.0625), fontWeight: FontWeight.w700, color: pal.ink)),
                  Text(stateLabel(a4k.state), style: t.bodyStyle(s.font(0.8125), color: pal.subInk)),
                ]),
              ),
              _PanelToggle(key: const Key('ev_video_a4k_toggle'), value: a4k.requested, onTap: onToggleAnime4k, pal: pal),
            ]),
            SizedBox(height: s.rem(0.75)),
            Text('线条重建放大，1080p 番剧在 4K 显示器上更清晰。只在 Mac 上提供。', style: t.bodyStyle(s.font(0.875), color: pal.subInk, height: 1.5)),
            if (showReason) ...[
              SizedBox(height: s.rem(0.75)),
              Container(
                key: const Key('ev_video_a4k_reason'),
                padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.625)),
                decoration: BoxDecoration(
                  color: const Color.fromRGBO(255, 159, 10, 0.16),
                  borderRadius: BorderRadius.circular(s.rem(0.75)),
                  border: Border.all(color: const Color.fromRGBO(255, 159, 10, 0.35)),
                ),
                child: Text(reasonText, style: t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w500, color: const Color(0xFFFFD57E), height: 1.45)),
              ),
            ],
            SizedBox(height: s.rem(0.875)),
            Row(spacing: s.rem(0.5), children: [stat('输入', inputText), stat('输出', outputText), stat('状态', stateLabel(a4k.state))]),
            SizedBox(height: s.rem(0.875)),
            EvPanelButton(key: const Key('ev_video_compare_btn'), icon: EvIcons.cmp, label: '拖动中线对比原画', enabled: canCompare, onPressed: canCompare ? onStartCompare : null),
          ]),
        ),
      ],
    );
  }
}

class _SpringSegmentItem<T> {
  const _SpringSegmentItem({
    required this.value,
    required this.label,
    required this.semanticLabel,
    this.key,
  });

  final T value;
  final String label;
  final String semanticLabel;
  final Key? key;
}

class _PanelSpringSegmented<T> extends StatelessWidget {
  const _PanelSpringSegmented({
    super.key,
    required this.options,
    required this.selectedIndex,
    required this.onSelected,
    this.tabular = false,
  });

  final List<_SpringSegmentItem<T>> options;
  final int selectedIndex;
  final ValueChanged<T>? onSelected;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), pal = EvPanelPalette.of(t);
    final pad = s.rem(0.25);
    final h = s.rem(2.125);
    final radius = BorderRadius.circular(s.rem(0.75));
    final pillRadius = BorderRadius.circular(s.rem(0.55));
    final count = options.length;

    return Container(
      height: h + pad * 2,
      decoration: BoxDecoration(
        color: pal.segBg,
        borderRadius: radius,
        border: Border.all(color: pal.cardBorder),
      ),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final innerW = (constraints.maxWidth - pad * 2).clamp(0.0, double.infinity);
          final segW = count > 0 ? innerW / count : 0.0;
          final hasSelection = selectedIndex >= 0 && selectedIndex < count && segW > 0;
          return Stack(
            children: [
              if (hasSelection)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 360),
                  curve: EvCurves.spring,
                  left: pad + selectedIndex * segW,
                  top: pad,
                  width: segW,
                  height: h,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: pal.segActiveBg,
                        borderRadius: pillRadius,
                        boxShadow: const [
                          BoxShadow(
                            offset: Offset(0, 1),
                            blurRadius: 5,
                            color: Color.fromRGBO(0, 0, 0, 0.28),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.all(pad),
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: EvInteractive(
                            key: options[i].key,
                            selected: i == selectedIndex,
                            label: options[i].semanticLabel,
                            enabled: onSelected != null,
                            onTap: onSelected != null ? () => onSelected!(options[i].value) : null,
                            builder: (_, hovered, focused) {
                              final active = i == selectedIndex;
                              final fg = active
                                  ? pal.segActiveFg
                                  : (hovered || focused ? pal.ink : pal.segInactiveFg);
                              final baseStyle = t.bodyStyle(
                                s.font(0.8125),
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: fg,
                              );
                              return Container(
                                height: h,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: pillRadius,
                                  border: focused
                                      ? Border.all(color: t.focusColor, width: 1.5)
                                      : null,
                                ),
                                child: Text(
                                  options[i].label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: tabular
                                      ? baseStyle.copyWith(fontFeatures: const [FontFeature.tabularFigures()])
                                      : baseStyle,
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PanelToggle extends StatelessWidget {
  const _PanelToggle({super.key, required this.value, required this.onTap, required this.pal});
  final bool value;
  final VoidCallback onTap;
  final EvPanelPalette pal;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), w = s.rem(2.875), h = s.rem(1.6875), knob = s.rem(1.3125);
    return EvInteractive(
      toggled: value,
      label: value ? '关闭 Anime4K' : '开启 Anime4K',
      onTap: onTap,
      builder: (_, _, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: w,
        height: h,
        padding: EdgeInsets.all((h - knob) / 2),
        decoration: BoxDecoration(
          color: value ? pal.toggleOn : pal.toggleOff,
          borderRadius: BorderRadius.circular(999),
          border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 280),
          curve: EvCurves.spring,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: knob,
            height: knob,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFFFFFFF),
              boxShadow: [BoxShadow(offset: Offset(0, 1), blurRadius: 3, color: Color.fromRGBO(0, 0, 0, 0.25))],
            ),
          ),
        ),
      ),
    );
  }
}
