import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kTextShadow = [Shadow(color: Color.fromRGBO(0, 0, 0, 0.80), offset: Offset(0, 1), blurRadius: 4)];

typedef _AuroraInfo = ({
  List<({double start, double end})> segments,
  double tipAnchor,
  String tipText,
});

/// Full-width TV scrub bar with chapter marks, buffer bar, AI translation aurora
/// coverage band/tip, learning repeat range, throttled preview card, accelerating
/// ±10s hold stepping, OK commit, and Back cancel-to-origin.
class EvTvPlayerScrubBar extends StatefulWidget {
  const EvTvPlayerScrubBar({
    super.key,
    required this.controller,
    this.art,
    required this.focusNode,
    required this.barWidth,
    required this.onExitDown,
  });

  final EvTvPlayerController controller;
  final CardArtwork? art;
  final FocusNode focusNode;
  final double barWidth;
  final VoidCallback onExitDown;

  @override
  State<EvTvPlayerScrubBar> createState() => _EvTvPlayerScrubBarState();
}

class _EvTvPlayerScrubBarState extends State<EvTvPlayerScrubBar> {
  static const Duration _kThumbThrottle = Duration(milliseconds: 260);
  static const double _kPreviewWidthDu = 360.0;

  final ValueNotifier<ThumbnailFrame?> _preview = ValueNotifier(null);
  Timer? _throttleTimer;
  DateTime? _lastThumbAt;
  Duration? _queuedPos;
  int _token = 0;

  final ValueNotifier<Object?> _barKey = ValueNotifier<Object?>(null);

  Object _computeBarKey(EvTvPlayerController c) {
    final s = c.snapshot.value;
    final sub = c.subtitleSnapshot.value;
    final ai = sub?.ai;
    final learn = c.learningMode.value;
    final cue = learn ? _activeCue(sub?.cues, s.position) : null;
    return (
      c.scrubFocused.value,
      c.scrubTarget.value,
      c.scrubOrigin.value,
      s.position.inSeconds,
      s.bufferedUntil.inSeconds,
      s.duration?.inSeconds ?? 0,
      s.chapters.length,
      learn,
      ai?.state,
      ai?.coverageStart?.inSeconds,
      ai?.coverageEnd?.inSeconds,
      ai?.coverage.length,
      ai?.coverage.isNotEmpty == true ? ai!.coverage.last.end.inSeconds : null,
      cue?.id,
    );
  }

  void _syncBarKey() {
    if (!mounted) return;
    _barKey.value = _computeBarKey(widget.controller);
  }

  @override
  void initState() {
    super.initState();
    _barKey.value = _computeBarKey(widget.controller);
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvPlayerScrubBar old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _detach(old.controller);
      _attach(widget.controller);
      _barKey.value = _computeBarKey(widget.controller);
    }
  }

  void _attach(EvTvPlayerController c) {
    c.snapshot.addListener(_syncBarKey);
    c.subtitleSnapshot.addListener(_syncBarKey);
    c.learningMode.addListener(_syncBarKey);
    c.scrubFocused.addListener(_onScrubChanged);
    c.scrubTarget.addListener(_onScrubChanged);
    c.scrubOrigin.addListener(_syncBarKey);
    c.scrubFast.addListener(_onFastChanged);
  }

  void _detach(EvTvPlayerController c) {
    if (c.isDisposed) return;
    c.snapshot.removeListener(_syncBarKey);
    c.subtitleSnapshot.removeListener(_syncBarKey);
    c.learningMode.removeListener(_syncBarKey);
    c.scrubFocused.removeListener(_onScrubChanged);
    c.scrubTarget.removeListener(_onScrubChanged);
    c.scrubOrigin.removeListener(_syncBarKey);
    c.scrubFast.removeListener(_onFastChanged);
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    _detach(widget.controller);
    _barKey.dispose();
    _preview.dispose();
    super.dispose();
  }

  void _onScrubChanged() {
    _syncBarKey();
    final c = widget.controller;
    if (!c.scrubFocused.value && c.scrubTarget.value == null) {
      _throttleTimer?.cancel();
      _throttleTimer = null;
      _queuedPos = null;
      _token++;
      _preview.value = null;
      return;
    }
    _requestThumb(c.scrubTarget.value ?? c.snapshot.value.position);
  }

  void _onFastChanged() {
    if (!widget.controller.scrubFast.value && _queuedPos != null) {
      final pos = _queuedPos!;
      _queuedPos = null;
      _throttleTimer?.cancel();
      _throttleTimer = null;
      unawaited(_fetchThumb(pos));
    }
  }

  void _requestThumb(Duration pos) {
    final now = widget.controller.clock();
    final elapsed = _lastThumbAt != null ? now.difference(_lastThumbAt!) : _kThumbThrottle;
    if (!widget.controller.scrubFast.value || elapsed >= _kThumbThrottle) {
      _queuedPos = null;
      _throttleTimer?.cancel();
      _throttleTimer = null;
      _lastThumbAt = now;
      unawaited(_fetchThumb(pos));
      return;
    }
    _queuedPos = pos;
    _throttleTimer ??= Timer(_kThumbThrottle - elapsed, () {
      _throttleTimer = null;
      final q = _queuedPos;
      if (!mounted || q == null) return;
      _queuedPos = null;
      _lastThumbAt = widget.controller.clock();
      unawaited(_fetchThumb(q));
    });
  }

  Future<void> _fetchThumb(Duration pos) async {
    final tok = ++_token;
    try {
      final frame = await widget.controller.session.thumbnailAt(pos);
      if (mounted && tok == _token && (widget.controller.scrubFocused.value || widget.controller.scrubTarget.value != null)) {
        _preview.value = frame;
      }
    } catch (_) {}
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) widget.controller.reportActivity();
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    switch (a) {
      case EvTvAction.left:
        widget.controller.stepScrub(-1, isRepeat: event is KeyRepeatEvent);
        return KeyEventResult.handled;
      case EvTvAction.right:
        widget.controller.stepScrub(1, isRepeat: event is KeyRepeatEvent);
        return KeyEventResult.handled;
      case EvTvAction.select:
        if (event is KeyDownEvent) unawaited(widget.controller.commitScrub());
        return KeyEventResult.handled;
      case EvTvAction.back:
        if (event is KeyDownEvent) widget.controller.cancelScrub();
        return KeyEventResult.handled;
      case EvTvAction.down:
        if (event is KeyDownEvent) {
          widget.controller.cancelScrub(restoreControlFocus: false);
          widget.onExitDown();
        }
        return KeyEventResult.handled;
      case EvTvAction.playPause:
        if (event is KeyDownEvent) unawaited(widget.controller.togglePlayPause());
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  static SubtitleCue? _activeCue(List<SubtitleCue>? cues, Duration pos) {
    if (cues == null || cues.isEmpty) return null;
    for (final cue in cues) {
      if (pos >= cue.start && pos <= cue.end) return cue;
    }
    return null;
  }

  static _AuroraInfo? _resolveAurora(AiRun? ai, PlaybackSnapshot snap, int totalMs) {
    if (ai == null || totalMs <= 0) return null;
    final segs = <({double start, double end})>[];
    Duration maxEnd = Duration.zero;
    if (ai.coverage.isNotEmpty) {
      for (final r in ai.coverage) {
        final s = (r.start.inMilliseconds / totalMs).clamp(0.0, 1.0);
        final e = (r.end.inMilliseconds / totalMs).clamp(0.0, 1.0);
        if (e > s) {
          segs.add((start: s, end: e));
          if (r.end > maxEnd) maxEnd = r.end;
        }
      }
    } else if (ai.coverageEnd != null) {
      final startDur = ai.coverageStart ?? Duration.zero;
      final s = (startDur.inMilliseconds / totalMs).clamp(0.0, 1.0);
      final e = (ai.coverageEnd!.inMilliseconds / totalMs).clamp(0.0, 1.0);
      if (e > s) {
        segs.add((start: s, end: e));
        maxEnd = ai.coverageEnd!;
      }
    } else if (ai.state == AiRunState.completed) {
      segs.add((start: 0.0, end: 1.0));
      maxEnd = snap.duration ?? Duration.zero;
    }
    if (segs.isEmpty) return null;

    final String tipText;
    if (ai.state == AiRunState.completed) {
      tipText = 'AI 中字已覆盖全片';
    } else if (ai.state == AiRunState.catchingUp || maxEnd <= snap.position) {
      tipText = 'AI 翻译追赶中';
    } else {
      tipText = 'AI 翻译已领先 ${evFormatLeadDuration(maxEnd - snap.position)}';
    }
    var anchor = segs.first.end;
    for (final seg in segs) {
      if (seg.end > anchor) anchor = seg.end;
    }
    return (segments: segs, tipAnchor: anchor, tipText: tipText);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return RepaintBoundary(
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: c.setScrubFocused,
        onKeyEvent: _handleKey,
        child: ValueListenableBuilder<Object?>(
          valueListenable: _barKey,
          builder: (_, _, _) {
            final snap = c.snapshot.value, subSnap = c.subtitleSnapshot.value;
            final focused = c.scrubFocused.value, target = c.scrubTarget.value;
            final totalMs = snap.duration?.inMilliseconds ?? 0;
            final pos = target ?? snap.position;
            final curF = totalMs > 0 ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            final bufF = totalMs > 0 ? (snap.bufferedUntil.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            final rem = totalMs > 0 ? Duration(milliseconds: math.max(0, totalMs - pos.inMilliseconds)) : Duration.zero;
            final showPrev = focused || target != null;
            final aurora = _resolveAurora(subSnap?.ai, snap, totalMs);
            final showAuroraTip = aurora != null && target == null && !showPrev;
            final repeatCue = c.learningMode.value && totalMs > 0 ? _activeCue(subSnap?.cues, snap.position) : null;

            return Column(
              key: const Key('ev_tv_player_scrub_section'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  key: const Key('ev_tv_player_scrub_bar'),
                  height: scale.dp(32),
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                    if (showAuroraTip) _buildAuroraTip(theme, tokens, scale, aurora),
                    if (showPrev) _buildPreview(theme, tokens, scale, snap, pos, curF),
                    _buildTrack(tokens, scale, snap, totalMs, bufF, curF, focused, aurora, repeatCue),
                  ]),
                ),
                SizedBox(height: scale.dp(4)),
                _buildTimes(theme, scale, pos, rem),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrack(
    EvTvTokens tokens,
    EvTvScale scale,
    PlaybackSnapshot snap,
    int totalMs,
    double bufF,
    double curF,
    bool focused,
    _AuroraInfo? aurora,
    SubtitleCue? repeatCue,
  ) {
    final barH = scale.dp(focused ? 10 : 6), rad = BorderRadius.circular(barH / 2);
    final knob = scale.dp(focused ? 32 : 20), barW = math.max(1.0, widget.barWidth);
    final fillCol = tokens.isPaper ? const Color(0xFFD97757) : const Color(0xFFFFFFFF);
    final knobCol = tokens.isPaper ? const Color(0xFFFAF9F5) : const Color(0xFFFFFFFF);
    final knobRing = tokens.isPaper
        ? const Color.fromRGBO(217, 119, 87, 0.38)
        : Color.fromRGBO(255, 255, 255, focused ? 0.34 : 0.18);
    final auroraColors = tokens.isPaper
        ? const [Color(0xFFD97757), Color(0xFFE8A88A), Color(0xFFD97757)]
        : const [Color(0xFFA87BFF), Color(0xFF6CC0FF), Color(0xFF5CE8C8)];
    final auroraGlow = tokens.isPaper
        ? const Color.fromRGBO(217, 119, 87, 0.75)
        : const Color.fromRGBO(132, 160, 255, 0.90);

    return SizedBox(
      width: barW,
      height: scale.dp(32),
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
        if (aurora != null)
          Positioned(
            key: const Key('ev_tv_player_scrub_aurora_bar'),
            left: 0,
            right: 0,
            bottom: (scale.dp(32) + barH) / 2 + scale.dp(3),
            height: scale.dp(6),
            child: Stack(children: [
              for (final seg in aurora.segments)
                Positioned(
                  left: seg.start * barW,
                  width: math.max(scale.dp(6), (seg.end - seg.start) * barW),
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(scale.dp(3)),
                      gradient: LinearGradient(colors: auroraColors),
                      boxShadow: [BoxShadow(color: auroraGlow, blurRadius: scale.dp(10), spreadRadius: scale.dp(1))],
                    ),
                  ),
                ),
            ]),
          ),
        AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: barH,
          width: barW,
          decoration: BoxDecoration(
            color: const Color.fromRGBO(255, 255, 255, 0.24),
            borderRadius: rad,
            boxShadow: focused
                ? [BoxShadow(color: Color.fromRGBO(255, 255, 255, tokens.isPaper ? 0.45 : 0.35), spreadRadius: scale.dp(1.5))]
                : null,
          ),
          child: Stack(fit: StackFit.expand, children: [
            if (bufF > 0)
              Positioned(
                key: const Key('ev_tv_player_scrub_buffered_bar'),
                left: 0,
                top: 0,
                bottom: 0,
                width: bufF * barW,
                child: DecoratedBox(decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.32), borderRadius: rad)),
              ),
            if (curF > 0)
              Positioned(
                key: const Key('ev_tv_player_scrub_played_bar'),
                left: 0,
                top: 0,
                bottom: 0,
                width: curF * barW,
                child: DecoratedBox(decoration: BoxDecoration(color: fillCol, borderRadius: rad)),
              ),
            if (repeatCue != null && totalMs > 0)
              Positioned(
                key: const Key('ev_tv_player_scrub_repeat_bar'),
                left: (repeatCue.start.inMilliseconds / totalMs).clamp(0.0, 1.0) * barW,
                width: math.max(scale.dp(6), ((repeatCue.end - repeatCue.start).inMilliseconds / totalMs).clamp(0.0, 1.0) * barW),
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97757),
                    borderRadius: BorderRadius.circular(scale.dp(2)),
                  ),
                ),
              ),
            if (totalMs > 0 && snap.chapters.length > 1)
              for (var i = 1; i < snap.chapters.length; i++)
                Positioned(
                  left: ((snap.chapters[i].start.inMilliseconds / totalMs).clamp(0.0, 1.0) * barW) - scale.dp(1.75),
                  top: 0,
                  bottom: 0,
                  width: scale.dp(3.5),
                  child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.55)),
                ),
          ]),
        ),
        Positioned(
          left: (curF * barW - knob / 2).clamp(-knob / 2, barW - knob / 2),
          child: AnimatedContainer(
            key: const Key('ev_tv_player_scrub_knob'),
            duration: EvDurations.fast,
            curve: EvCurves.out,
            width: knob,
            height: knob,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: knobCol,
              boxShadow: [BoxShadow(color: knobRing, spreadRadius: scale.dp(focused ? 8 : 6))],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildAuroraTip(EvTheme theme, EvTvTokens tokens, EvTvScale scale, _AuroraInfo aurora) {
    final barW = math.max(1.0, widget.barWidth);
    final estW = scale.dp(320);
    final left = (aurora.tipAnchor * barW - estW / 2).clamp(0.0, math.max(0.0, barW - estW)).toDouble();
    final bg = tokens.isPaper ? tokens.solid : const Color.fromRGBO(30, 26, 50, 0.92);
    final fg = tokens.isPaper ? tokens.accent : const Color(0xFFDCD0FF);
    final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(159, 123, 255, 0.35);

    return Positioned(
      key: const Key('ev_tv_player_scrub_aurora_tip'),
      left: left,
      bottom: scale.dp(36),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border, width: 1),
          boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.40), offset: Offset(0, scale.dp(4)), blurRadius: scale.dp(10))],
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(EvIcons.aisub, size: scale.type.icon(scale.type.aux), color: fg, forcePaper: tokens.isPaper),
            SizedBox(width: scale.dp(8)),
            Text(
              aurora.tipText,
              maxLines: 1,
              softWrap: false,
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: fg, height: 1.0),
            ),
          ]),
        ),
      ),
    );
  }

  ArtworkRef? _fallbackPreviewArt(PlaybackSnapshot snap, ({int index, String code, String title})? ch) {
    if (ch != null && ch.index >= 0 && ch.index < snap.chapters.length) {
      final chapThumb = snap.chapters[ch.index].thumbnail;
      if (chapThumb != null) return chapThumb;
    }
    ArtworkRef? pick(CardArtwork? art) {
      if (art == null) return null;
      if (art.landscape.layers.isNotEmpty) return art.landscape.layers.first.source;
      if (art.backdrops.isNotEmpty) return art.backdrops.first;
      if (art.stage.layers.isNotEmpty) return art.stage.layers.first.source;
      return null;
    }
    return pick(widget.art) ?? pick(snap.item?.art);
  }

  Widget _buildPreview(EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot snap, Duration pos, double curF) {
    final w = scale.dp(_kPreviewWidthDu), barW = math.max(w, widget.barWidth);
    final left = (curF * barW - w / 2).clamp(0.0, math.max(0.0, barW - w)).toDouble();
    final ch = evActiveChapterInfo(snap.chapters, pos), physW = scale.physicalWidthForDesign(_kPreviewWidthDu);

    final thumbBox = Container(
      height: w * 9 / 16,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF111111),
        borderRadius: tokens.isPaper
            ? BorderRadius.vertical(top: Radius.circular(scale.dp(10)))
            : BorderRadius.circular(scale.dp(14)),
        border: tokens.isPaper ? null : Border.all(color: const Color.fromRGBO(255, 255, 255, 0.85), width: scale.dp(2)),
        boxShadow: tokens.isPaper
            ? null
            : [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.60), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12))],
      ),
      child: ValueListenableBuilder<ThumbnailFrame?>(
        valueListenable: _preview,
        builder: (_, f, _) {
          final ref = f?.image ?? _fallbackPreviewArt(snap, ch);
          return ref == null
              ? const ColoredBox(color: Color(0xFF1B1B22))
              : Image(
                  key: ValueKey('ev_tv_scrub_thumb_${ref.cacheKey}_$physW'),
                  image: ResizeImage.resizeIfNeeded(physW, null, ref.imageForWidth(physW)),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1B1B22)),
                );
        },
      ),
    );

    final timeStyle = theme
        .bodyStyle(
          scale.type.aux,
          fontWeight: FontWeight.w700,
          color: tokens.isPaper ? tokens.accent : const Color(0xFFFFFFFF),
          height: 1.1,
        )
        .copyWith(fontFeatures: _kTabular, shadows: tokens.isPaper ? null : _kTextShadow);
    final chapStyle = theme
        .bodyStyle(
          scale.type.aux,
          color: tokens.isPaper ? tokens.inkMuted : const Color.fromRGBO(255, 255, 255, 0.88),
          height: 1.1,
        )
        .copyWith(shadows: tokens.isPaper ? null : _kTextShadow);

    final caption = Padding(
      padding: tokens.isPaper
          ? EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(10))
          : EdgeInsets.only(top: scale.dp(10)),
      child: Row(
        mainAxisAlignment: tokens.isPaper ? MainAxisAlignment.start : MainAxisAlignment.center,
        children: [
          Text(evFormatPlayerTime(pos), key: const Key('ev_tv_player_scrub_preview_time'), style: timeStyle),
          if (ch != null) ...[
            SizedBox(width: scale.dp(10)),
            Flexible(
              child: Text(
                '第 ${ch.index + 1} 章 · ${ch.title}',
                key: const Key('ev_tv_player_scrub_preview_chapter'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: chapStyle,
              ),
            ),
          ],
        ],
      ),
    );

    final content = tokens.isPaper
        ? Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: tokens.solid,
              borderRadius: BorderRadius.circular(scale.dp(10)),
              border: Border.all(color: const Color(0xFFE8E6DC), width: 1),
              boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.40), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [thumbBox, caption]),
          )
        : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [thumbBox, caption]);

    return Positioned(
      key: const Key('ev_tv_player_scrub_preview'),
      left: left,
      bottom: scale.dp(40),
      width: w,
      child: RepaintBoundary(child: content),
    );
  }

  Widget _buildTimes(EvTheme theme, EvTvScale scale, Duration pos, Duration rem) {
    final tStyle = theme
        .bodyStyle(scale.type.aux, color: const Color.fromRGBO(255, 255, 255, 0.85), height: 1.1)
        .copyWith(fontFeatures: _kTabular, shadows: _kTextShadow);
    return Row(key: const Key('ev_tv_player_times'), children: [
      Text(evFormatPlayerTime(pos), key: const Key('ev_tv_player_time_current'), style: tStyle),
      const Spacer(),
      Text(evFormatRemainingLine(rem, widget.controller.clock()), key: const Key('ev_tv_player_time_remaining'), style: tStyle),
    ]);
  }
}
