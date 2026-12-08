import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/detail/detail_state.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_media_info.dart';
import 'package:moonfin/embyview/ui/kit.dart';

export 'package:moonfin/embyview/logic/detail/detail_state.dart'
    show DetailSubtitleMode, DetailSubtitleSelection;

const _kEaseOut = Cubic(0.2, 0.8, 0.2, 1.0);
const _kTabular = [FontFeature.tabularFigures()];

/// One subtitle option shown inside [EvDetailSubtitlePopover].
@immutable
class DetailSubtitleOption {
  const DetailSubtitleOption({
    required this.id,
    required this.title,
    required this.chipLabel,
    this.subtitle,
    this.tag,
    this.streamIndex,
    this.isOff = false,
    this.isAuto = false,
  });

  final String id;
  final String title;
  final String chipLabel;
  final String? subtitle;
  final String? tag;
  final int? streamIndex;
  final bool isOff;
  final bool isAuto;
}

/// Builds pre-play subtitle options from [streams], [embeddedLanguages], and [availability].
List<DetailSubtitleOption> buildDetailSubtitleOptions({
  required List<MediaStreamDetail> streams,
  List<String> embeddedLanguages = const [],
  SubtitleAvailability? availability,
}) {
  final options = <DetailSubtitleOption>[
    const DetailSubtitleOption(
      id: 'auto',
      title: '自动',
      chipLabel: '中文',
      subtitle: '中文优先',
      isAuto: true,
    ),
  ];

  final subStreams = streams.where((s) => s.type == MediaStreamType.subtitle).toList();
  for (final st in subStreams) {
    final lang = st.language?.trim().isNotEmpty == true
        ? EvDetailMediaInfoSection.formatLanguage(st.language!)
        : null;
    final rawTitle = st.title?.trim().isNotEmpty == true
        ? st.title!.trim()
        : (lang ?? '字幕 #${st.index}');
    final chip = _shortChipLabel(rawTitle, st.language);
    final rawCodec = st.codec?.trim();
    final codec = _formatSubtitleCodec(rawCodec);
    final src = st.isExternal ? 'NAS 同目录' : '内嵌';
    final subParts = <String>[
      if (codec != null && codec.isNotEmpty) codec,
      src,
    ];
    final isAss = codec == 'ASS' || codec == 'SSA';
    options.add(
      DetailSubtitleOption(
        id: 'stream_${st.index}',
        title: rawTitle,
        chipLabel: chip,
        subtitle: subParts.join(' · '),
        tag: isAss ? '特效' : (st.isDefault ? '默认' : null),
        streamIndex: st.index,
      ),
    );
  }

  if (subStreams.isEmpty && embeddedLanguages.isNotEmpty) {
    final seen = <String>{};
    for (var i = 0; i < embeddedLanguages.length; i++) {
      final formatted = EvDetailMediaInfoSection.formatLanguage(embeddedLanguages[i]);
      if (formatted.isEmpty || !seen.add(formatted)) continue;
      options.add(
        DetailSubtitleOption(
          id: 'lang_$i',
          title: formatted,
          chipLabel: _shortChipLabel(formatted, embeddedLanguages[i]),
          subtitle: '内嵌',
          streamIndex: i,
        ),
      );
    }
  }

  if (availability != null && availability.hasAiChinese == true) {
    final alreadyHasAi = options.any((o) => o.title.contains('AI'));
    if (!alreadyHasAi) {
      options.add(
        const DetailSubtitleOption(
          id: 'ai_ready',
          title: 'AI 中字',
          chipLabel: 'AI 中字',
          subtitle: 'NAS 同目录 · 已就绪',
        ),
      );
    }
  }

  options.add(
    const DetailSubtitleOption(
      id: 'off',
      title: '关闭',
      chipLabel: '关闭',
      isOff: true,
    ),
  );
  return options;
}

String? _formatSubtitleCodec(String? raw) {
  final clean = raw?.trim() ?? '';
  if (clean.isEmpty) return null;
  return switch (clean.toLowerCase()) {
    'subrip' => 'SRT',
    'pgssub' => 'PGS',
    'dvdsub' => 'VobSub',
    'mov_text' => 'TX3G',
    _ => clean.toUpperCase(),
  };
}

String _shortChipLabel(String title, String? lang) {
  final lower = '$title ${lang ?? ''}'.toLowerCase();
  if (lower.contains('双语') || lower.contains('中英')) return '双语';
  if (lower.contains('ai')) return 'AI 中字';
  if (lower.contains('中') || lower.contains('zh') || lower.contains('chi') || lower.contains('chs') || lower.contains('cht')) {
    return '中文';
  }
  if (lower.contains('英') || lower.contains('en')) return '英语';
  if (lower.contains('日') || lower.contains('ja') || lower.contains('jpn')) return '日语';
  if (lower.contains('韩') || lower.contains('ko')) return '韩语';
  return title.length <= 4 ? title : title.substring(0, 4);
}

/// Shared 220ms spring pop-in container for detail popovers.
class _PopInWrapper extends StatefulWidget {
  const _PopInWrapper({
    required this.alignment,
    required this.child,
  });

  final Alignment alignment;
  final Widget child;

  @override
  State<_PopInWrapper> createState() => _PopInWrapperState();
}

class _PopInWrapperState extends State<_PopInWrapper> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        final t = _kEaseOut.transform(_ctrl.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * s.rem(0.6)),
            child: Transform.scale(
              scale: 0.96 + 0.04 * t,
              alignment: widget.alignment,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Pre-play subtitle picker popover (`detail-subs` / `detail-movie-subs`).
class EvDetailSubtitlePopover extends StatelessWidget {
  const EvDetailSubtitlePopover({
    super.key,
    required this.options,
    required this.selection,
    required this.anchorRect,
    required this.isMovie,
    this.subtitlesEnabled = true,
    required this.onSelect,
    this.onStartAiSubtitle,
    this.onOpenSubtitleSearch,
    required this.onDismiss,
  });

  final List<DetailSubtitleOption> options;
  final DetailSubtitleSelection selection;
  final Rect anchorRect;
  final bool isMovie;
  final bool subtitlesEnabled;
  final ValueChanged<DetailSubtitleSelection> onSelect;
  final VoidCallback? onStartAiSubtitle;
  final VoidCallback? onOpenSubtitleSearch;
  final VoidCallback onDismiss;

  bool _isSelected(DetailSubtitleOption o) {
    if (o.isAuto) return selection.mode == DetailSubtitleMode.auto;
    if (o.isOff) return selection.mode == DetailSubtitleMode.off;
    return selection.mode == DetailSubtitleMode.track && selection.streamIndex == o.streamIndex;
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final vw = s.size.width > 0 ? s.size.width : 1440.0;
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final margin = s.rem(1.0);
    final popW = math.min(s.rem(22.0), math.max(s.rem(17.0), vw - s.rem(2.0)));
    final left = anchorRect.left.clamp(margin, math.max(margin, vw - popW - margin)).toDouble();
    final spaceAbove = anchorRect.top - margin;
    final openDown = spaceAbove < s.rem(14.0);
    final top = openDown ? (anchorRect.bottom + s.rem(0.65)).clamp(margin, vh - s.rem(8.0)).toDouble() : null;
    final bottom = openDown ? null : (vh - anchorRect.top + s.rem(0.75)).clamp(margin, vh - s.rem(8.0)).toDouble();

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDismiss},
      child: FocusScope(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: EvModalScrim(
                key: const Key('ev_detail_sub_popover_scrim'),
                onDismiss: onDismiss,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              width: popW,
              child: _PopInWrapper(
                alignment: openDown ? Alignment.topLeft : Alignment.bottomLeft,
                child: EvGlass(
                  key: const Key('ev_detail_sub_popover'),
                  solid: true,
                  borderRadius: BorderRadius.circular(s.rem(1.0)),
                  padding: EdgeInsets.all(s.rem(0.5)),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(s.rem(10), vh * 0.56)),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.55), s.rem(0.75), s.rem(0.45)),
                            child: Text(
                              '字幕',
                              style: t.bodyStyle(s.rem(0.8125), fontWeight: FontWeight.w600, color: t.ink3),
                            ),
                          ),
                          for (final opt in options)
                            _PopOptionRow(
                              key: Key('ev_detail_sub_opt_${opt.id}'),
                              selected: _isSelected(opt),
                              title: opt.title,
                              subtitle: opt.subtitle,
                              tag: opt.tag,
                              onTap: () {
                                if (opt.isAuto) {
                                  onSelect(const DetailSubtitleSelection.auto());
                                } else if (opt.isOff) {
                                  onSelect(const DetailSubtitleSelection.off());
                                } else {
                                  onSelect(
                                    DetailSubtitleSelection.track(
                                      streamIndex: opt.streamIndex,
                                      chipLabel: opt.chipLabel,
                                    ),
                                  );
                                }
                              },
                            ),
                          if (subtitlesEnabled && (onStartAiSubtitle != null || onOpenSubtitleSearch != null)) ...[
                            Container(height: 1, color: t.line, margin: EdgeInsets.symmetric(horizontal: s.rem(0.5), vertical: s.rem(0.35))),
                            if (isMovie && onStartAiSubtitle != null)
                              _PopOptionRow(
                                key: const Key('ev_detail_sub_ai_action'),
                                leadingIcon: EvIcons.aisub,
                                title: '生成 AI 中字',
                                trailingArrow: true,
                                onTap: onStartAiSubtitle!,
                              ),
                            if (onOpenSubtitleSearch != null)
                              _PopOptionRow(
                                key: const Key('ev_detail_sub_search_action'),
                                leadingIcon: EvIcons.search,
                                title: '在线搜索字幕…',
                                onTap: onOpenSubtitleSearch!,
                              ),
                          ],
                        ],
                      ),
                    ),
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

/// Episode quick-info popover triggered by hovering an episode card and clicking `ⓘ` (`detail-epinfo`).
class EvEpisodeInfoPopover extends StatelessWidget {
  const EvEpisodeInfoPopover({
    super.key,
    required this.episode,
    this.episodeDetail,
    this.seasonLabel,
    this.availability,
    required this.anchorRect,
    this.playedBusy = false,
    required this.onPlay,
    required this.onTogglePlayed,
    this.onOpenSubtitlePicker,
    required this.onDismiss,
  });

  final EpisodeCard episode;
  final MediaDetail? episodeDetail;
  final String? seasonLabel;
  final SubtitleAvailability? availability;
  final Rect anchorRect;
  final bool playedBusy;
  final VoidCallback onPlay;
  final VoidCallback onTogglePlayed;
  final void Function(Rect anchorRect)? onOpenSubtitlePicker;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final vw = s.size.width > 0 ? s.size.width : 1440.0;
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final margin = s.rem(1.25);
    final topSafe = s.rem(4.75);
    final popW = math.min(s.rem(30.0), math.max(s.rem(22.0), vw - s.rem(2.5)));
    final left = (anchorRect.center.dx - popW / 2).clamp(margin, math.max(margin, vw - popW - margin)).toDouble();
    // Opens above the episode card; when the card sits high in a short window
    // it opens below instead. The height never exceeds the window, and the
    // actions stay pinned under the scrolling body so they are never cut off.
    final gap = s.rem(0.75), minH = s.rem(16.0);
    final spaceAbove = anchorRect.top - gap - topSafe;
    final spaceBelow = vh - anchorRect.bottom - gap - margin;
    final openBelow = spaceAbove < minH && spaceBelow > spaceAbove;
    final maxH = math.min(vh - topSafe - margin, math.max(minH, openBelow ? spaceBelow : spaceAbove));
    final double? top = openBelow
        ? (anchorRect.bottom + gap).clamp(topSafe, math.max(topSafe, vh - margin - maxH)).toDouble()
        : null;
    final double? bottom = openBelow
        ? null
        : (vh - anchorRect.top + gap).clamp(margin, math.max(margin, vh - topSafe - maxH)).toDouble();

    final ep = episode;
    final card = episodeDetail?.card ?? ep.card;
    final played = ep.played == true;
    final unwatched = !played && (ep.resumePosition ?? Duration.zero) <= Duration.zero;
    final still = ep.still.layers.isNotEmpty ? ep.still.layers.first.source : null;
    final epTitle = ep.episodeNumber != null ? '第 ${ep.episodeNumber} 集 · ${card.title}' : card.title;
    final mins = card.duration != null && card.duration! > Duration.zero ? math.max(1, card.duration!.inMinutes) : null;
    final metaParts = <String>[
      if (seasonLabel != null && seasonLabel!.isNotEmpty) seasonLabel!,
      if (mins != null) '$mins 分钟',
      if (card.year != null) '${card.year}',
    ];
    final q = episodeDetail?.card.quality ?? card.quality;
    final qualityLine = [
      if (q?.resolution?.trim().isNotEmpty == true) q!.resolution!.trim(),
      if (q?.videoRange?.trim().isNotEmpty == true) q!.videoRange!.trim(),
      if (q?.audioLabel?.trim().isNotEmpty == true) q!.audioLabel!.trim(),
    ].join(' · ');

    final subLine = _buildSubtitleSummary(episodeDetail?.streams ?? const [], availability);
    final origin = episodeDetail?.versions.firstOrNull?.origin ?? q?.origin;
    final sizeStr = EvDetailMediaInfoSection.formatSizeBytes(episodeDetail?.versions.firstOrNull?.sizeBytes);
    final sourceLine = [
      if (origin == MediaOrigin.direct115) '115 直连' else if (origin == MediaOrigin.nasLocal) '本地片库',
      if (sizeStr != null) sizeStr,
    ].join(' · ');

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDismiss},
      child: FocusScope(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: EvModalScrim(
                key: const Key('ev_detail_epinfo_scrim'),
                onDismiss: onDismiss,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              width: popW,
              child: _PopInWrapper(
                alignment: openBelow ? Alignment.topCenter : Alignment.bottomCenter,
                child: EvGlass(
                  key: const Key('ev_detail_epinfo_popover'),
                  solid: true,
                  borderRadius: BorderRadius.circular(s.rem(1.0)),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxH),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (still != null)
                                  ClipRRect(
                                    borderRadius: BorderRadius.vertical(top: Radius.circular(s.rem(1.0))),
                                    child: AspectRatio(
                                      aspectRatio: 16 / 8,
                                      child: ClipRect(
                                        child: unwatched
                                            ? Transform.scale(
                                                scale: 1.05,
                                                child: ImageFiltered(
                                                  imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                                                  child: Image(image: still.image, fit: BoxFit.cover, gaplessPlayback: true),
                                                ),
                                              )
                                            : Image(image: still.image, fit: BoxFit.cover, gaplessPlayback: true),
                                      ),
                                    ),
                                  ),
                                Padding(
                                  padding: EdgeInsets.fromLTRB(s.rem(1.25), s.rem(1.0), s.rem(1.25), 0),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        epTitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.bodyStyle(s.rem(1.125), fontWeight: FontWeight.w700, color: t.ink),
                                      ),
                                      if (metaParts.isNotEmpty)
                                        Padding(
                                          padding: EdgeInsets.only(top: s.rem(0.3), bottom: s.rem(0.65)),
                                          child: Text(
                                            metaParts.join(' · '),
                                            style: t.bodyStyle(s.rem(0.875), color: t.ink3),
                                          ),
                                        ),
                                      if (card.overview?.trim().isNotEmpty == true)
                                        Text(
                                          card.overview!.trim(),
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.bodyStyle(s.rem(0.9375), color: t.ink2, height: 1.6),
                                        ),
                                      if (qualityLine.isNotEmpty || subLine.isNotEmpty || sourceLine.isNotEmpty) ...[
                                        SizedBox(height: s.rem(0.85)),
                                        Column(
                                          mainAxisSize: MainAxisSize.min,
                                          spacing: s.rem(0.35),
                                          children: [
                                            if (qualityLine.isNotEmpty) _kvRow(t, s, '画质', qualityLine),
                                            if (subLine.isNotEmpty) _kvRow(t, s, '字幕', subLine),
                                            if (sourceLine.isNotEmpty) _kvRow(t, s, '来源', sourceLine),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(s.rem(1.25), s.rem(1.05), s.rem(1.25), s.rem(1.25)),
                          child: Row(
                            spacing: s.rem(0.6),
                            children: [
                              EvButton.primary(
                                key: const Key('ev_detail_epinfo_play'),
                                icon: EvIcons.play,
                                label: '播放',
                                small: true,
                                onPressed: onPlay,
                              ),
                              EvButton.ghost(
                                key: const Key('ev_detail_epinfo_played'),
                                icon: EvIcons.check,
                                label: played ? '已看' : '标为已看',
                                small: true,
                                onPressed: playedBusy ? null : onTogglePlayed,
                              ),
                              if (onOpenSubtitlePicker != null)
                                Builder(
                                  builder: (btnCtx) => EvButton.ghost(
                                    key: const Key('ev_detail_epinfo_subs'),
                                    icon: EvIcons.cc,
                                    round: true,
                                    small: true,
                                    tooltip: '选择本集字幕',
                                    onPressed: () {
                                      final box = btnCtx.findRenderObject() as RenderBox?;
                                      final rect = box != null && box.hasSize
                                          ? (box.localToGlobal(Offset.zero) & box.size)
                                          : anchorRect;
                                      onOpenSubtitlePicker!(rect);
                                    },
                                  ),
                                ),
                            ],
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
    );
  }

  String _buildSubtitleSummary(List<MediaStreamDetail> streams, SubtitleAvailability? av) {
    final parts = <String>[];
    final subs = streams.where((s) => s.type == MediaStreamType.subtitle);
    for (final st in subs.take(2)) {
      final lang = st.language?.trim().isNotEmpty == true
          ? EvDetailMediaInfoSection.formatLanguage(st.language!)
          : (st.title?.trim() ?? '字幕');
      final codec = _formatSubtitleCodec(st.codec);
      parts.add(codec != null && codec.isNotEmpty ? '$lang $codec' : lang);
    }
    if (av?.hasAiChinese == true) {
      parts.add('AI 中字已生成');
    } else if (parts.isEmpty && av?.chinese == ChineseSubtitleState.complete) {
      parts.add('中文字幕已就绪');
    }
    return parts.join(' · ');
  }

  Widget _kvRow(EvTheme t, EvScale s, String k, String v) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: s.rem(3.8),
        child: Text(k, style: t.bodyStyle(s.rem(0.875), color: t.ink3)),
      ),
      Expanded(
        child: Text(
          v,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.bodyStyle(s.rem(0.875), color: t.ink),
        ),
      ),
    ],
  );
}

/// AI season progress popover with in-place confirmation before cancelling (`detail-ai`, `detail-ai-confirm`).
class EvAiSeasonPopover extends StatefulWidget {
  const EvAiSeasonPopover({
    super.key,
    required this.job,
    required this.seasonLabel,
    required this.anchorRect,
    required this.onConfirmCancel,
    required this.onDismiss,
  });

  final SeasonJob job;
  final String seasonLabel;
  final Rect anchorRect;
  final VoidCallback onConfirmCancel;
  final VoidCallback onDismiss;

  @override
  State<EvAiSeasonPopover> createState() => _EvAiSeasonPopoverState();
}

class _EvAiSeasonPopoverState extends State<EvAiSeasonPopover> {
  bool _confirming = false;

  String _stateTag(EpisodeJob ej) => switch (ej.state) {
    EpisodeJobState.completed => '完成',
    EpisodeJobState.translating => '翻译中',
    EpisodeJobState.transcribing => '听写中',
    EpisodeJobState.reading => '读取中',
    EpisodeJobState.queued => '排队',
    EpisodeJobState.failed => '失败',
    EpisodeJobState.cancelled => '已取消',
  };

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), job = widget.job;
    final vw = s.size.width > 0 ? s.size.width : 1440.0;
    final vh = s.size.height > 0 ? s.size.height : 900.0;
    final margin = s.rem(1.0);
    final popW = math.min(s.rem(24.0), math.max(s.rem(19.0), vw - s.rem(2.0)));
    final right = (vw - widget.anchorRect.right).clamp(margin, math.max(margin, vw - popW - margin)).toDouble();
    final bottom = (vh - widget.anchorRect.top + s.rem(0.75)).clamp(margin, math.max(margin, vh - s.rem(12.0))).toDouble();

    final eps = job.episodes;
    final activeIdx = eps.indexWhere(
      (e) =>
          e.state == EpisodeJobState.reading ||
          e.state == EpisodeJobState.transcribing ||
          e.state == EpisodeJobState.translating,
    );
    final startIdx = activeIdx > 2 ? activeIdx - 2 : 0;
    final visible = eps.skip(startIdx).take(5).toList();
    final remainingQueued = eps
        .skip(startIdx + visible.length)
        .where((e) => e.state == EpisodeJobState.queued)
        .length;
    final activeEp = activeIdx >= 0 ? eps[activeIdx] : null;
    final activeLabel = activeEp != null
        ? (activeEp.episodeNumber != null ? '第 ${activeEp.episodeNumber} 集' : activeEp.name)
        : '正在生成的剧集';

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onDismiss},
      child: FocusScope(
        autofocus: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: EvModalScrim(
                key: const Key('ev_detail_ai_popover_scrim'),
                onDismiss: widget.onDismiss,
              ),
            ),
            Positioned(
              right: right,
              bottom: bottom,
              width: popW,
              child: _PopInWrapper(
                alignment: Alignment.bottomRight,
                child: EvGlass(
                  key: const Key('ev_detail_ai_popover'),
                  solid: true,
                  borderRadius: BorderRadius.circular(s.rem(1.0)),
                  padding: EdgeInsets.all(s.rem(0.5)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.55), s.rem(0.75), s.rem(0.45)),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'AI 中字 · ${widget.seasonLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.bodyStyle(s.rem(0.8125), fontWeight: FontWeight.w600, color: t.ink3),
                              ),
                            ),
                            Text(
                              '${job.completedCount} / ${job.total}',
                              style: t
                                  .bodyStyle(s.rem(0.8125), fontWeight: FontWeight.w600, color: t.ink3)
                                  .copyWith(fontFeatures: _kTabular),
                            ),
                          ],
                        ),
                      ),
                      for (final ej in visible)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.45)),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ej.episodeNumber != null ? '第 ${ej.episodeNumber} 集 · ${ej.name}' : ej.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodyStyle(s.rem(0.9), color: t.ink),
                                ),
                              ),
                              SizedBox(width: s.rem(0.5)),
                              Container(
                                padding: EdgeInsets.symmetric(horizontal: s.rem(0.4), vertical: s.rem(0.1)),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(s.rem(0.3)),
                                  border: Border.all(color: t.line),
                                ),
                                child: Text(
                                  _stateTag(ej),
                                  style: t.bodyStyle(s.rem(0.75), color: t.ink3),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (remainingQueued > 0)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.4)),
                          child: Text(
                            '另 $remainingQueued 集排队',
                            style: t.bodyStyle(s.rem(0.85), color: t.ink3),
                          ),
                        ),
                      Container(height: 1, color: t.line, margin: EdgeInsets.symmetric(horizontal: s.rem(0.5), vertical: s.rem(0.35))),
                      if (_confirming)
                        Container(
                          key: const Key('ev_detail_ai_confirm_box'),
                          margin: EdgeInsets.all(s.rem(0.35)),
                          padding: EdgeInsets.all(s.rem(0.85)),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(240, 179, 92, 0.14),
                            borderRadius: BorderRadius.circular(s.rem(0.7)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '停掉$activeLabel，已完成的 ${job.completedCount} 集保留。',
                                style: t.bodyStyle(s.rem(0.875), color: t.ink2, height: 1.5),
                              ),
                              SizedBox(height: s.rem(0.7)),
                              Row(
                                spacing: s.rem(0.5),
                                children: [
                                  EvInteractive(
                                    key: const Key('ev_detail_ai_confirm_cancel_btn'),
                                    label: '取消整季',
                                    onTap: widget.onConfirmCancel,
                                    builder: (_, hov, foc) => Container(
                                      height: s.rem(2.25),
                                      padding: EdgeInsets.symmetric(horizontal: s.rem(0.9)),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: hov ? const Color(0xFFD66047) : const Color(0xFFC8553D),
                                        borderRadius: BorderRadius.circular(999),
                                        border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                                      ),
                                      child: Text(
                                        '取消整季',
                                        style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF)),
                                      ),
                                    ),
                                  ),
                                  EvInteractive(
                                    key: const Key('ev_detail_ai_keep_btn'),
                                    label: '继续生成',
                                    onTap: () => setState(() => _confirming = false),
                                    builder: (_, hov, foc) => Container(
                                      height: s.rem(2.25),
                                      padding: EdgeInsets.symmetric(horizontal: s.rem(0.9)),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: hov ? t.fill3 : t.fill2,
                                        borderRadius: BorderRadius.circular(999),
                                        border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
                                      ),
                                      child: Text(
                                        '继续生成',
                                        style: t.bodyStyle(s.rem(0.875), fontWeight: FontWeight.w600, color: t.ink),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        )
                      else
                        _PopOptionRow(
                          key: const Key('ev_detail_ai_cancel_trigger'),
                          leadingIcon: EvIcons.x,
                          title: '取消整季…',
                          titleColor: const Color(0xFFE0765C),
                          onTap: () => setState(() => _confirming = true),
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

class _PopOptionRow extends StatelessWidget {
  const _PopOptionRow({
    super.key,
    this.selected = false,
    this.leadingIcon,
    required this.title,
    this.subtitle,
    this.tag,
    this.titleColor,
    this.trailingArrow = false,
    required this.onTap,
  });

  final bool selected;
  final EvIconData? leadingIcon;
  final String title;
  final String? subtitle;
  final String? tag;
  final Color? titleColor;
  final bool trailingArrow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final accent = t.isPaper ? const Color(0xFFB5532F) : const Color(0xFFF3B48F);

    return EvInteractive(
      label: title,
      selected: selected,
      onTap: onTap,
      builder: (_, hov, foc) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.55)),
        decoration: BoxDecoration(
          color: hov ? t.fill2 : const Color(0x00000000),
          borderRadius: BorderRadius.circular(s.rem(0.6)),
          border: foc ? Border.all(color: t.focusColor, width: 1.5) : null,
        ),
        child: Row(
          children: [
            if (leadingIcon != null) ...[
              EvIcon(leadingIcon!, size: s.rem(1.1), color: titleColor ?? t.ink2),
              SizedBox(width: s.rem(0.7)),
            ] else ...[
              SizedBox(
                width: s.rem(1.1),
                child: selected ? EvIcon(EvIcons.check, size: s.rem(1.05), color: accent) : null,
              ),
              SizedBox(width: s.rem(0.7)),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyStyle(s.rem(0.9375), fontWeight: FontWeight.w500, color: titleColor ?? t.ink),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStyle(s.rem(0.8), color: t.ink3),
                    ),
                ],
              ),
            ),
            if (tag != null && tag!.isNotEmpty) ...[
              SizedBox(width: s.rem(0.5)),
              Container(
                padding: EdgeInsets.symmetric(horizontal: s.rem(0.35), vertical: s.rem(0.05)),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(s.rem(0.3)),
                  border: Border.all(color: t.line),
                ),
                child: Text(tag!, style: t.bodyStyle(s.rem(0.75), color: t.ink3)),
              ),
            ],
            if (trailingArrow) ...[
              SizedBox(width: s.rem(0.4)),
              EvIcon(EvIcons.right, size: s.rem(0.95), color: t.ink3),
            ],
          ],
        ),
      ),
    );
  }
}
