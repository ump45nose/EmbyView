import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

const _kTabular = [FontFeature.tabularFigures()];

/// Full-width TV scrub bar with chapter marks, buffer bar, throttled preview card,
/// accelerating ±10s hold stepping, OK commit, and Back cancel-to-origin.
class EvTvPlayerScrubBar extends StatefulWidget {
  const EvTvPlayerScrubBar({
    super.key, required this.controller, this.art, required this.focusNode,
    required this.barWidth, required this.onExitDown,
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
  static const double _kPreviewWidthDu = 320.0;

  final ValueNotifier<ThumbnailFrame?> _preview = ValueNotifier(null);
  Timer? _throttleTimer;
  DateTime? _lastThumbAt;
  Duration? _queuedPos;
  int _token = 0;

  final ValueNotifier<Object?> _barKey = ValueNotifier<Object?>(null);

  Object _computeBarKey(EvTvPlayerController c) {
    final s = c.snapshot.value;
    return (
      c.scrubFocused.value,
      c.scrubTarget.value,
      c.scrubOrigin.value,
      s.position.inSeconds,
      s.bufferedUntil.inSeconds,
      s.duration?.inSeconds ?? 0,
      s.chapters.length,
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
    c.scrubFocused.addListener(_onScrubChanged);
    c.scrubTarget.addListener(_onScrubChanged);
    c.scrubOrigin.addListener(_syncBarKey);
    c.scrubFast.addListener(_onFastChanged);
  }

  void _detach(EvTvPlayerController c) {
    if (c.isDisposed) return;
    c.snapshot.removeListener(_syncBarKey);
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
      _throttleTimer?.cancel(); _throttleTimer = null; _queuedPos = null; _token++; _preview.value = null;
      return;
    }
    _requestThumb(c.scrubTarget.value ?? c.snapshot.value.position);
  }

  void _onFastChanged() {
    if (!widget.controller.scrubFast.value && _queuedPos != null) {
      final pos = _queuedPos!;
      _queuedPos = null; _throttleTimer?.cancel(); _throttleTimer = null;
      unawaited(_fetchThumb(pos));
    }
  }

  void _requestThumb(Duration pos) {
    final now = widget.controller.clock();
    final elapsed = _lastThumbAt != null ? now.difference(_lastThumbAt!) : _kThumbThrottle;
    if (!widget.controller.scrubFast.value || elapsed >= _kThumbThrottle) {
      _queuedPos = null; _throttleTimer?.cancel(); _throttleTimer = null; _lastThumbAt = now;
      unawaited(_fetchThumb(pos));
      return;
    }
    _queuedPos = pos;
    _throttleTimer ??= Timer(_kThumbThrottle - elapsed, () {
      _throttleTimer = null;
      final q = _queuedPos;
      if (!mounted || q == null) return;
      _queuedPos = null; _lastThumbAt = widget.controller.clock();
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
      case EvTvAction.left: widget.controller.stepScrub(-1, isRepeat: event is KeyRepeatEvent); return KeyEventResult.handled;
      case EvTvAction.right: widget.controller.stepScrub(1, isRepeat: event is KeyRepeatEvent); return KeyEventResult.handled;
      case EvTvAction.select: if (event is KeyDownEvent) unawaited(widget.controller.commitScrub()); return KeyEventResult.handled;
      case EvTvAction.back: if (event is KeyDownEvent) widget.controller.cancelScrub(); return KeyEventResult.handled;
      case EvTvAction.down: if (event is KeyDownEvent) { widget.controller.cancelScrub(restoreControlFocus: false); widget.onExitDown(); } return KeyEventResult.handled;
      case EvTvAction.playPause: if (event is KeyDownEvent) unawaited(widget.controller.togglePlayPause()); return KeyEventResult.handled;
      default: return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return RepaintBoundary(
      child: Focus(
        focusNode: widget.focusNode, onFocusChange: c.setScrubFocused, onKeyEvent: _handleKey,
        child: ValueListenableBuilder<Object?>(
          valueListenable: _barKey,
          builder: (_, _, _) {
            final snap = c.snapshot.value, focused = c.scrubFocused.value, target = c.scrubTarget.value;
            final origin = c.scrubOrigin.value ?? snap.position, totalMs = snap.duration?.inMilliseconds ?? 0;
            final pos = target ?? snap.position;
            final curF = totalMs > 0 ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            final bufF = totalMs > 0 ? (snap.bufferedUntil.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
            final rem = totalMs > 0 ? Duration(milliseconds: math.max(0, totalMs - pos.inMilliseconds)) : Duration.zero;
            final showPrev = focused || target != null;
            return Column(
              key: const Key('ev_tv_player_scrub_section'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  key: const Key('ev_tv_player_scrub_bar'), height: scale.dp(30),
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                    if (showPrev) _buildPreview(theme, scale, snap, pos, curF),
                    _buildTrack(scale, snap, totalMs, bufF, curF, focused),
                  ]),
                ),
                SizedBox(height: scale.dp(2)),
                _buildTimes(theme, scale, pos, rem, origin, showPrev),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrack(EvTvScale scale, PlaybackSnapshot snap, int totalMs, double bufF, double curF, bool focused) {
    final barH = scale.dp(focused ? 10 : 6), rad = BorderRadius.circular(barH / 2);
    final knob = scale.dp(focused ? 32 : 20), barW = math.max(1.0, widget.barWidth);
    return SizedBox(
      width: barW, height: scale.dp(30),
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
        AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: barH, width: barW,
          decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.24), borderRadius: rad),
          child: Stack(fit: StackFit.expand, children: [
            if (bufF > 0) Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: bufF,
              child: DecoratedBox(decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.32), borderRadius: rad)))),
            if (curF > 0) Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: curF,
              child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: rad)))),
            if (totalMs > 0 && snap.chapters.length > 1)
              for (var i = 1; i < snap.chapters.length; i++)
                Positioned(
                  left: ((snap.chapters[i].start.inMilliseconds / totalMs).clamp(0.0, 1.0) * barW) - scale.dp(1.75),
                  top: 0, bottom: 0, width: scale.dp(3.5),
                  child: const ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.55)),
                ),
          ]),
        ),
        Positioned(
          left: (curF * barW - knob / 2).clamp(-knob / 2, barW - knob / 2),
          child: AnimatedContainer(
            key: const Key('ev_tv_player_scrub_knob'), duration: EvDurations.fast, curve: EvCurves.out, width: knob, height: knob,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFFFFFFF),
              boxShadow: [BoxShadow(color: Color.fromRGBO(255, 255, 255, focused ? 0.30 : 0.18), spreadRadius: scale.dp(focused ? 8 : 6))]),
          ),
        ),
      ]),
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

  Widget _buildPreview(EvTheme theme, EvTvScale scale, PlaybackSnapshot snap, Duration pos, double curF) {
    final w = scale.dp(_kPreviewWidthDu), barW = math.max(w, widget.barWidth);
    final left = (curF * barW - w / 2).clamp(0.0, math.max(0.0, barW - w)).toDouble();
    final ch = evActiveChapterInfo(snap.chapters, pos), physW = scale.physicalWidthForDesign(_kPreviewWidthDu);
    return Positioned(
      key: const Key('ev_tv_player_scrub_preview'), left: left, bottom: scale.dp(38), width: w,
      child: RepaintBoundary(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF111111), borderRadius: BorderRadius.circular(scale.dp(15)),
            border: Border.all(color: const Color(0xFFFFFFFF), width: scale.dp(3)),
            boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.60), offset: Offset(0, scale.dp(8)), blurRadius: scale.dp(12))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: w * 9 / 16,
              child: ValueListenableBuilder<ThumbnailFrame?>(
                valueListenable: _preview,
                builder: (_, f, _) {
                  final ref = f?.image ?? _fallbackPreviewArt(snap, ch);
                  return ref == null
                      ? const ColoredBox(color: Color(0xFF1B1B22))
                      : Image(
                          key: ValueKey('ev_tv_scrub_thumb_${ref.cacheKey}_$physW'),
                          image: ResizeImage.resizeIfNeeded(physW, null, ref.imageForWidth(physW)),
                          fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1B1B22)),
                        );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(10)),
              child: Row(children: [
                Text(evFormatPlayerTime(pos), key: const Key('ev_tv_player_scrub_preview_time'),
                  style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF)).copyWith(fontFeatures: _kTabular)),
                if (ch != null) ...[
                  SizedBox(width: scale.dp(9)),
                  Expanded(child: Text('第 ${ch.index + 1} 章 · ${ch.title}', key: const Key('ev_tv_player_scrub_preview_chapter'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.85)))),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildTimes(EvTheme theme, EvTvScale scale, Duration pos, Duration rem, Duration origin, bool showHints) {
    final tStyle = theme.bodyStyle(scale.auxFont(20), color: const Color.fromRGBO(255, 255, 255, 0.80)).copyWith(fontFeatures: _kTabular);
    final hStyle = theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.72));
    return Row(key: const Key('ev_tv_player_times'), children: [
      Text(evFormatPlayerTime(pos), key: const Key('ev_tv_player_time_current'), style: tStyle),
      Expanded(
        child: showHints
            ? Center(child: SingleChildScrollView(
                scrollDirection: Axis.horizontal, physics: const NeverScrollableScrollPhysics(),
                child: Row(key: const Key('ev_tv_player_scrub_hints'), mainAxisSize: MainAxisSize.min, children: [
                  const EvTvKeyCap(label: '◀ ▶'), SizedBox(width: scale.dp(7)), Text('每下 10 秒，按住加速', style: hStyle),
                  SizedBox(width: scale.dp(18)), const EvTvKeyCap(label: 'OK'), SizedBox(width: scale.dp(7)), Text('跳到这里', style: hStyle),
                  SizedBox(width: scale.dp(18)), const EvTvKeyCap(label: '返回'), SizedBox(width: scale.dp(7)), Text('回到 ${evFormatPlayerTime(origin)}', style: hStyle),
                ]),
              ))
            : const SizedBox.shrink(),
      ),
      Text(evFormatRemainingLine(rem, widget.controller.clock()), key: const Key('ev_tv_player_time_remaining'), style: tStyle),
    ]);
  }
}
