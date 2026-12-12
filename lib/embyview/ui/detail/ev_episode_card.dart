import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

const _kEaseOut = Cubic(0.2, 0.8, 0.2, 1.0);
const _kTabular = [FontFeature.tabularFigures()];

enum EvEpisodeSubtitleBadgeKind { none, queued, processing, completeAi, completeChinese, partial, failed }

@immutable
class EvEpisodeSubtitleBadge {
  const EvEpisodeSubtitleBadge({this.kind = EvEpisodeSubtitleBadgeKind.none, this.label = '', this.tooltip, this.cancellable = false});
  static const none = EvEpisodeSubtitleBadge();
  final EvEpisodeSubtitleBadgeKind kind;
  final String label;
  final String? tooltip;
  final bool cancellable;
  bool get visible => kind != EvEpisodeSubtitleBadgeKind.none && label.isNotEmpty;
}

/// Episode card matching `.ep` in v2:
/// - Resting: 16:9 still, `▶ 下一集` + 2px ring on next-up, dimmed + check on watched,
///   resume progress bar, `idx · name`, and remaining/watched/duration subtitle.
/// - Hover (250ms): lifts `translateY(-0.4rem) scale(1.04)`, pops center play button,
///   reveals top-right `ⓘ` info trigger, and replaces subtitle with 2-line overview.
class EvEpisodeCard extends StatefulWidget {
  const EvEpisodeCard({
    super.key,
    required this.card,
    required this.episode,
    this.seriesTitle,
    this.width,
    this.isNextUp = false,
    this.hideUnwatchedOverview = true,
    this.subtitleBadge = EvEpisodeSubtitleBadge.none,
    this.accentColor,
    this.focusNode,
    this.onTap,
    this.onActivateWithOrigin,
    this.onOpenInfo,
    this.onHoverChanged,
    this.onFocusChanged,
    this.onCancelSubtitleJob,
  });

  final MediaCard card;
  final EpisodeCard episode;
  final String? seriesTitle;
  final double? width;
  final bool isNextUp;
  final bool hideUnwatchedOverview;
  final EvEpisodeSubtitleBadge subtitleBadge;
  final Color? accentColor;
  final FocusNode? focusNode;
  final VoidCallback? onTap, onCancelSubtitleJob;
  final void Function(Rect origin)? onActivateWithOrigin;
  final void Function(Rect anchorRect)? onOpenInfo;
  final ValueChanged<bool>? onHoverChanged, onFocusChanged;

  static const Duration spoilerRevealDelay = Duration(milliseconds: 600);

  static String displayTitle(EpisodeCard ep, {String? seriesTitle}) {
    final raw = ep.card.title.trim();
    if (raw.isNotEmpty && !RegExp(r'^第\s*\d+\s*集$').hasMatch(raw) && !RegExp(r'^Episode\s+\d+$', caseSensitive: false).hasMatch(raw)) {
      return raw;
    }
    if (seriesTitle != null && seriesTitle.trim().isNotEmpty) return seriesTitle.trim();
    return ep.episodeNumber != null ? '第 ${ep.episodeNumber} 集' : raw;
  }

  static double? resumeProgress(EpisodeCard ep) {
    final pos = ep.resumePosition, dur = ep.card.duration;
    return (pos == null || pos <= Duration.zero || dur == null || dur <= Duration.zero)
        ? null
        : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  State<EvEpisodeCard> createState() => _EvEpisodeCardState();
}

class _EvEpisodeCardState extends State<EvEpisodeCard> {
  static const _white = Color(0xFFFFFFFF);
  final _artKey = GlobalKey();
  bool _hov = false, _foc = false, _pressed = false, _spoilerRevealed = false;
  Timer? _spoilerTimer;

  bool get _hi => _hov || _foc;

  bool get _isUnwatchedSpoiler {
    if (!widget.hideUnwatchedOverview) return false;
    final ep = widget.episode;
    if (ep.played == true) return false;
    return EvEpisodeCard.resumeProgress(ep) == null;
  }

  void _syncSpoilerTimer() {
    _spoilerTimer?.cancel();
    _spoilerTimer = null;
    if (!_hi) {
      _spoilerRevealed = false;
      return;
    }
    if (!_isUnwatchedSpoiler) {
      _spoilerRevealed = true;
      return;
    }
    _spoilerRevealed = false;
    _spoilerTimer = Timer(EvEpisodeCard.spoilerRevealDelay, () {
      if (mounted && _hi) setState(() => _spoilerRevealed = true);
    });
  }

  void _setStateFlag({bool? hov, bool? foc}) {
    if (hov != null && _hov == hov) return;
    if (foc != null && _foc == foc) return;
    final wasHi = _hi;
    setState(() {
      if (hov != null) {
        _hov = hov;
        if (!hov) _pressed = false;
      }
      if (foc != null) _foc = foc;
      if (_hi != wasHi) _syncSpoilerTimer();
    });
    if (hov != null) widget.onHoverChanged?.call(hov);
    if (foc != null) widget.onFocusChanged?.call(foc);
  }

  @override
  void dispose() {
    _spoilerTimer?.cancel();
    super.dispose();
  }

  Rect _artRect() {
    final box = _artKey.currentContext?.findRenderObject() as RenderBox?;
    return box != null && box.hasSize ? (box.localToGlobal(Offset.zero) & box.size) : Rect.zero;
  }

  void _activate() {
    widget.onActivateWithOrigin?.call(_artRect());
    widget.onTap?.call();
  }

  String _subtitleLine(EpisodeCard ep, double? prog) {
    final dur = ep.card.duration;
    if (prog != null && dur != null && dur > Duration.zero) {
      final rem = dur - (ep.resumePosition ?? Duration.zero);
      final mins = math.max(1, rem.inMinutes);
      return '剩 $mins 分钟';
    }
    if (ep.played == true) return '已看';
    if (dur != null && dur > Duration.zero) {
      return '${math.max(1, dur.inMinutes)} 分钟';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final ep = widget.episode;
    final p = EvEpisodeCard.resumeProgress(ep);
    final title = EvEpisodeCard.displayTitle(ep, seriesTitle: widget.seriesTitle);
    final ov = ep.card.overview?.trim() ?? '';
    final sub = _subtitleLine(ep, p);
    final showOverview = _hi && ov.isNotEmpty && (!_isUnwatchedSpoiler || _spoilerRevealed);
    final epNum = ep.episodeNumber;

    final liftTransform = _pressed
        ? (Matrix4.translationValues(0, -s.rem(0.15), 0)..multiply(Matrix4.diagonal3Values(0.99, 0.99, 1.0)))
        : _hi
            ? (Matrix4.translationValues(0, -s.rem(0.4), 0)..multiply(Matrix4.diagonal3Values(1.04, 1.04, 1.0)))
            : Matrix4.identity();

    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: _kEaseOut,
      transformAlignment: Alignment.center,
      transform: liftTransform,
      width: widget.width ?? s.rem(17.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildArt(t, s, BorderRadius.circular(s.rem(t.isPaper ? 0.5 : 0.75)), p, ep.played == true),
          SizedBox(height: s.rem(0.6)),
          Text.rich(
            TextSpan(
              children: [
                if (epNum != null) ...[
                  TextSpan(text: '$epNum'),
                  TextSpan(text: ' · ', style: TextStyle(color: t.ink3, fontWeight: FontWeight.w500)),
                ],
                TextSpan(text: title),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodyStyle(s.rem(0.9375), fontWeight: FontWeight.w600, color: t.ink),
          ),
          if (showOverview)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.3)),
              child: Text(
                ov,
                key: Key('ev_episode_overview_${ep.card.id}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(s.rem(0.8125), color: t.ink2, height: 1.5),
              ),
            )
          else if (sub.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: s.rem(0.2)),
              child: Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(s.rem(0.8125), color: t.ink3).copyWith(fontFeatures: _kTabular),
              ),
            ),
        ],
      ),
    );

    return Semantics(
      button: true,
      focused: _foc,
      label: epNum != null ? '第 $epNum 集 $title' : title,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (v) => _setStateFlag(foc: v),
        onKeyEvent: (_, e) {
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          _activate();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => _setStateFlag(hov: true),
          onExit: (_) => _setStateFlag(hov: false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _activate,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: body,
          ),
        ),
      ),
    );
  }

  Widget _buildArt(EvTheme t, EvScale s, BorderRadius rad, double? prog, bool played) {
    final isP = t.isPaper;
    final b = widget.subtitleBadge;
    final accent = isP ? const Color(0xFFB5532F) : const Color(0xFFF3B48F);
    final priBg = isP ? const Color(0xFFB5532F) : const Color(0xFFF5F5F7);
    final priFg = isP ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);

    final Color borderColor;
    final double borderW;
    if (_hi) {
      borderColor = t.ink.withValues(alpha: 0.72);
      borderW = 2.0;
    } else if (widget.isNextUp) {
      borderColor = t.ink;
      borderW = 2.0;
    } else {
      borderColor = t.line;
      borderW = 1.0;
    }

    final shadows = _hi
        ? [BoxShadow(offset: Offset(0, s.rem(1.0)), blurRadius: s.rem(2.4), color: const Color.fromRGBO(0, 0, 0, 0.55))]
        : widget.isNextUp
            ? [BoxShadow(offset: Offset(0, s.rem(0.75)), blurRadius: s.rem(2.0), color: const Color.fromRGBO(0, 0, 0, 0.45))]
            : [BoxShadow(offset: Offset(0, s.rem(0.25)), blurRadius: s.rem(0.75), color: const Color.fromRGBO(0, 0, 0, 0.25))];

    final overlay = Stack(
      fit: StackFit.expand,
      children: [
        if (played && !widget.isNextUp && !_hi)
          const IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.35))),
        // Hover play circle overlay
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _hi ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: ColoredBox(
              color: const Color.fromRGBO(0, 0, 0, 0.22),
              child: Center(
                child: AnimatedScale(
                  scale: _hi ? 1.0 : 0.8,
                  duration: const Duration(milliseconds: 250),
                  curve: _kEaseOut,
                  child: Container(
                    width: s.rem(3.25),
                    height: s.rem(3.25),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.fromRGBO(255, 255, 255, 0.92),
                    ),
                    child: Padding(
                      padding: EdgeInsets.only(left: s.rem(0.15)),
                      child: EvIcon(EvIcons.play, size: s.rem(1.25), color: const Color(0xFF0B0B0D), active: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Top-left badge: `▶ 下一集` (if next-up) and subtitle status badge (bottom-left when next-up occupies top-left)
        if (widget.isNextUp)
          Positioned(
            left: s.rem(0.6),
            top: s.rem(0.6),
            child: Container(
              key: Key('ev_episode_next_${widget.episode.card.id}'),
              height: s.rem(1.6),
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.6)),
              decoration: BoxDecoration(
                color: priBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: s.rem(0.25),
                children: [
                  EvIcon(EvIcons.play, size: s.rem(0.75), color: priFg, active: true),
                  Text('下一集', style: t.bodyStyle(s.rem(0.78), fontWeight: FontWeight.w700, color: priFg)),
                ],
              ),
            ),
          ),
        if (b.visible)
          Positioned(
            left: s.rem(0.5),
            top: widget.isNextUp ? null : s.rem(0.5),
            bottom: widget.isNextUp ? (prog != null ? s.rem(0.7) : s.rem(0.5)) : null,
            child: _subBadge(t, s, b),
          ),
        // Top-right: watched checkmark (fades out on hover)
        if (played)
          Positioned(
            right: s.rem(0.5),
            top: s.rem(0.5),
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _hi ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                  key: Key('ev_episode_played_${widget.episode.card.id}'),
                  width: s.rem(1.6),
                  height: s.rem(1.6),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color.fromRGBO(0, 0, 0, 0.55),
                  ),
                  child: EvIcon(EvIcons.check, size: s.rem(0.9), color: _white),
                ),
              ),
            ),
          ),
        // Top-right: `ⓘ` episode info trigger (fades in on hover)
        if (widget.onOpenInfo != null)
          Positioned(
            right: s.rem(0.5),
            top: s.rem(0.5),
            child: IgnorePointer(
              ignoring: !_hi,
              child: AnimatedOpacity(
                opacity: _hi ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Semantics(
                  button: true,
                  label: '单集详情',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: Key('ev_episode_info_${widget.episode.card.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onOpenInfo!(_artRect()),
                      child: Container(
                        width: s.rem(2.0),
                        height: s.rem(2.0),
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromRGBO(0, 0, 0, 0.62),
                        ),
                        child: EvIcon(EvIcons.info, size: s.rem(1.0), color: _white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        // Bottom resume progress bar
        if (prog != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 4,
            child: Stack(
              key: Key('ev_episode_progress_${widget.episode.card.id}'),
              children: [
                const Positioned.fill(child: ColoredBox(color: Color.fromRGBO(255, 255, 255, 0.25))),
                FractionallySizedBox(
                  widthFactor: prog.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: ColoredBox(color: accent),
                ),
              ],
            ),
          ),
        // Border ring
        IgnorePointer(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            decoration: BoxDecoration(
              borderRadius: rad,
              border: Border.all(color: borderColor, width: borderW),
            ),
          ),
        ),
      ],
    );

    return AnimatedContainer(
      key: _artKey,
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: t.fill2,
        borderRadius: rad,
        boxShadow: shadows,
      ),
      child: EvArtwork(
        plan: widget.episode.still,
        aspectRatio: 16 / 9,
        overrideFit: BoxFit.cover,
        borderRadius: rad,
        overlay: overlay,
      ),
    );
  }

  Widget _subBadge(EvTheme t, EvScale s, EvEpisodeSubtitleBadge b) {
    final p = t.isPaper;
    final (bg, fg, ic, icon) = switch (b.kind) {
      EvEpisodeSubtitleBadgeKind.completeAi => (const Color.fromRGBO(0, 0, 0, 0.56), _white, p ? const Color(0xFFE8A88A) : const Color(0xFFF3B48F), EvIcons.aisub),
      EvEpisodeSubtitleBadgeKind.completeChinese => (const Color.fromRGBO(0, 0, 0, 0.56), _white, p ? const Color(0xFFE8A88A) : const Color(0xFF7FD3A6), EvIcons.cc),
      EvEpisodeSubtitleBadgeKind.partial => (const Color.fromRGBO(40, 32, 16, 0.72), const Color(0xFFFFD88A), const Color(0xFFFFB547), EvIcons.cc),
      EvEpisodeSubtitleBadgeKind.queued => (const Color.fromRGBO(0, 0, 0, 0.42), const Color.fromRGBO(255, 255, 255, 0.78), const Color.fromRGBO(255, 255, 255, 0.56), EvIcons.aisub),
      EvEpisodeSubtitleBadgeKind.processing => (p ? const Color.fromRGBO(181, 83, 47, 0.85) : const Color.fromRGBO(68, 52, 118, 0.78), _white, p ? const Color(0xFFFFE5D9) : const Color(0xFFDCD0FF), EvIcons.aisub),
      EvEpisodeSubtitleBadgeKind.failed => (const Color.fromRGBO(110, 24, 24, 0.78), const Color(0xFFFFC2C2), const Color(0xFFFF7A7A), EvIcons.aisub),
      EvEpisodeSubtitleBadgeKind.none => (const Color(0x00000000), _white, _white, EvIcons.aisub),
    };
    final pill = Container(
      key: Key('ev_episode_sub_badge_${widget.episode.card.id}'),
      height: s.rem(1.6),
      padding: EdgeInsets.symmetric(horizontal: s.rem(0.5)),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvIcon(icon, size: s.rem(0.95), color: ic),
          SizedBox(width: s.rem(0.3)),
          Text(b.label, style: t.bodyStyle(s.rem(0.78), fontWeight: FontWeight.w600, color: fg, height: 1)),
          if (b.cancellable && widget.onCancelSubtitleJob != null) ...[
            SizedBox(width: s.rem(0.3)),
            Semantics(
              button: true,
              label: '取消本集生成',
              child: GestureDetector(
                key: Key('ev_episode_sub_cancel_${widget.episode.card.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onCancelSubtitleJob,
                child: Padding(
                  padding: EdgeInsets.all(s.rem(0.1)),
                  child: EvIcon(EvIcons.x, size: s.rem(0.78), color: fg),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return (b.tooltip?.isNotEmpty ?? false) ? Semantics(tooltip: b.tooltip!, child: pill) : pill;
  }
}
