import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// TV pause card & four-edge directional hints mirroring `.pausecard` / `.ehints` in tv4 (`p17` / `p18`).
class EvTvPauseOverlay extends StatefulWidget {
  const EvTvPauseOverlay({super.key, required this.controller, this.art});
  final EvTvPlayerController controller;
  final CardArtwork? art;

  @override
  State<EvTvPauseOverlay> createState() => _EvTvPauseOverlayState();
}

class _EvTvPauseOverlayState extends State<EvTvPauseOverlay> with SingleTickerProviderStateMixin {
  static final _hintsOpacityTween = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: EvCurves.soft)), weight: 8),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 77),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: EvCurves.soft)), weight: 15),
  ]);

  late final _hintsCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
  late final _hintsOpacity = _hintsOpacityTween.animate(_hintsCtrl);
  int _lastHintsNonce = 0;
  bool _hintsActive = false, _sawPausedSinceTrigger = false, _hintsShownForPause = false, _wasPauseCardVisible = false;

  @override
  void initState() {
    super.initState();
    _lastHintsNonce = widget.controller.pauseHintsNonce.value;
    _wasPauseCardVisible = widget.controller.pauseCardVisible.value;
    _hintsCtrl.addStatusListener(_onHintsStatus);
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvPauseOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      _detach(old.controller);
      _lastHintsNonce = widget.controller.pauseHintsNonce.value;
      _wasPauseCardVisible = widget.controller.pauseCardVisible.value;
      _hintsActive = _sawPausedSinceTrigger = _hintsShownForPause = false;
      _hintsCtrl.reset();
      _attach(widget.controller);
    }
  }

  void _attach(EvTvPlayerController c) {
    c.pauseHintsNonce.addListener(_onHintsNonce);
    for (final l in [c.qaFlags, c.surface, c.snapshot, c.pauseCardVisible]) { l.addListener(_onStateChanged); }
  }

  void _detach(EvTvPlayerController c) {
    c.pauseHintsNonce.removeListener(_onHintsNonce);
    for (final l in [c.qaFlags, c.surface, c.snapshot, c.pauseCardVisible]) { l.removeListener(_onStateChanged); }
  }

  void _onHintsStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed && _hintsActive && mounted && !widget.controller.qaFlags.value.pinTransient) {
      setState(() => _hintsActive = false);
    }
  }

  void _startHints({required bool sawPaused}) {
    _sawPausedSinceTrigger = sawPaused;
    _hintsShownForPause = true;
    setState(() => _hintsActive = true);
    if (widget.controller.qaFlags.value.pinTransient) {
      _hintsCtrl..stop()..value = 0.5;
    } else {
      _hintsCtrl.forward(from: 0.0);
    }
  }

  void _cancelHints({required bool resetPause}) {
    if (resetPause) _hintsShownForPause = false;
    _sawPausedSinceTrigger = false;
    if (_hintsActive || _hintsCtrl.isAnimating) {
      _hintsCtrl..stop()..value = 0.0;
      setState(() => _hintsActive = false);
    }
  }

  void _onHintsNonce() {
    final next = widget.controller.pauseHintsNonce.value;
    if (next == _lastHintsNonce || !mounted) return;
    _lastHintsNonce = next;
    if (!widget.controller.surface.value.isNone || widget.controller.learningModalActive.value) return;
    _startHints(sawPaused: widget.controller.snapshot.value.phase == PlaybackPhase.paused);
  }

  void _onStateChanged() {
    if (!mounted) return;
    final c = widget.controller;
    final phase = c.snapshot.value.phase;
    final cardVisible = c.pauseCardVisible.value;
    final cardJustAppeared = cardVisible && !_wasPauseCardVisible;
    _wasPauseCardVisible = cardVisible;

    if (!c.surface.value.isNone || c.learningModalActive.value || phase == PlaybackPhase.ended || phase == PlaybackPhase.failed) {
      _cancelHints(resetPause: true);
      return;
    }
    if (phase == PlaybackPhase.paused) {
      _sawPausedSinceTrigger = true;
      if (cardJustAppeared && !_hintsShownForPause) {
        _startHints(sawPaused: true);
        return;
      }
    } else if (_sawPausedSinceTrigger) {
      _cancelHints(resetPause: true);
      return;
    }
    if (c.qaFlags.value.pinTransient && (_hintsActive || cardVisible)) {
      _hintsCtrl..stop()..value = 0.5;
      if (!_hintsActive) setState(() => _hintsActive = true);
    } else if (!c.qaFlags.value.pinTransient && _hintsActive && !_hintsCtrl.isAnimating) {
      _hintsCtrl.forward(from: 0.85);
    }
  }

  @override
  void dispose() {
    if (!widget.controller.isDisposed) _detach(widget.controller);
    _hintsCtrl.removeStatusListener(_onHintsStatus);
    _hintsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([c.pauseCardVisible, c.learningModalActive, c.learningMode, c.surface, c.qaFlags]),
      builder: (context, _) {
        if (c.learningModalActive.value) return const SizedBox.shrink();
        final showCard = c.pauseCardVisible.value && !c.learningMode.value;
        final pinHints = c.qaFlags.value.pinTransient && c.pauseCardVisible.value && c.surface.value.isNone;
        final showHints = (_hintsActive || pinHints) && c.surface.value.isNone;
        if (!showCard && !showHints) return const SizedBox.shrink();
        final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
        return IgnorePointer(
          child: RepaintBoundary(
            child: Stack(
              key: const Key('ev_tv_player_pause_overlay'), fit: StackFit.expand,
              children: [
                if (showCard)
                  Positioned(
                    left: scale.dp(108), bottom: scale.dp(112), width: scale.dp(900),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: scale.dp(760)),
                      child: EvTvVisibilityFade(
                        visible: showCard, duration: EvDurations.normal, curve: EvCurves.soft,
                        child: ValueListenableBuilder<PlaybackSnapshot>(
                          valueListenable: c.snapshot,
                          builder: (_, snap, _) => _pauseCard(snap, theme, tokens, scale),
                        ),
                      ),
                    ),
                  ),
                if (showHints) _edgeHints(pinHints || c.qaFlags.value.pinTransient, c.learningMode.value, c.hasEpisodes, theme, tokens, scale),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _pauseCard(PlaybackSnapshot snap, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final item = snap.item, logo = widget.art?.logo ?? item?.art.logo;
    final isEp = item?.kind == MediaKind.episode || (item?.episodeNumber ?? snap.target.episodeNumber) != null;
    final seriesOrTitle = isEp && (item?.seriesName?.trim().isNotEmpty == true)
        ? item!.seriesName!.trim()
        : (item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId);
    final heading = _heading(item, snap.target, isEp: isEp);
    final overview = item?.overview?.trim() ?? '';
    final totalMs = snap.duration?.inMilliseconds ?? item?.duration?.inMilliseconds ?? 0;
    final remText = totalMs > 0
        ? evFormatPauseRemainingLine(Duration(milliseconds: math.max(0, totalMs - snap.position.inMilliseconds)), widget.controller.clock())
        : '';
    final specRow = _specRow(snap, item, theme, tokens, scale);

    final content = Column(
      key: const Key('ev_tv_player_pause_card'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tokens.useLogoOnPauseCard && logo != null) ...[
          EvTvLogoOrTitle(logo: logo, title: seriesOrTitle, maxWidthDu: 380, maxHeightDu: 96, paperShadow: false,
            titleKey: const Key('ev_tv_player_pause_title'), titleStyle: tokens.pauseTitle(scale)),
          SizedBox(height: scale.dp(16)),
        ] else ...[
          Text(seriesOrTitle, key: const Key('ev_tv_player_pause_title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: tokens.pauseTitle(scale)),
          SizedBox(height: scale.dp(12)),
        ],
        Text('已暂停', key: const Key('ev_tv_player_pause_kicker'),
          style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: tokens.accent).copyWith(letterSpacing: scale.dp(2.4))),
        if (heading.isNotEmpty) ...[
          SizedBox(height: scale.dp(10)),
          Text(heading, key: const Key('ev_tv_player_pause_heading'), maxLines: 2, overflow: TextOverflow.ellipsis,
            style: tokens.isPaper
                ? EvTheme.paper.serifStyle(scale.type.title, fontWeight: FontWeight.w500, color: tokens.ink, height: 1.2)
                : theme.displayStyle(scale.type.title, color: tokens.ink, height: 1.2)),
        ],
        if (specRow != null) ...[SizedBox(height: scale.dp(12)), specRow],
        if (overview.isNotEmpty) ...[
          SizedBox(height: scale.dp(14)),
          Text(overview, key: const Key('ev_tv_player_pause_overview'), maxLines: 3, overflow: TextOverflow.ellipsis,
            style: theme.bodyStyle(scale.type.body, color: tokens.inkMuted, height: 1.55)),
        ],
        if (remText.isNotEmpty) ...[
          SizedBox(height: scale.dp(16)),
          Text(remText, key: const Key('ev_tv_player_pause_remaining'),
            style: theme.bodyStyle(scale.type.body, color: tokens.isPaper ? const Color(0xFF66655F) : const Color.fromRGBO(255, 255, 255, 0.62))
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ],
    );
    if (!tokens.isPaper) return content;
    return DecoratedBox(
      key: const Key('ev_tv_player_pause_paper_surface'),
      decoration: BoxDecoration(
        color: tokens.solid, borderRadius: BorderRadius.circular(scale.dp(12)), border: Border.all(color: const Color(0xFFE8E6DC)),
        boxShadow: [BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.35), offset: Offset(0, scale.dp(16)), blurRadius: scale.dp(48))],
      ),
      child: Padding(padding: EdgeInsets.fromLTRB(scale.dp(40), scale.dp(34), scale.dp(40), scale.dp(32)), child: content),
    );
  }

  Widget? _specRow(PlaybackSnapshot snap, MediaCard? item, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final hasScore = item?.score != null && item!.score! > 0;
    final dur = item?.duration ?? snap.duration;
    final rating = item?.rating?.trim() ?? '';
    final meta = <String>[
      if (hasScore) item.score!.toStringAsFixed(1),
      if (item?.year != null && item!.year! > 0) '${item.year}',
      if (dur != null && dur.inMinutes > 0) evTvFormatDuration(dur),
      if (rating.isNotEmpty) rating,
    ];
    final q = snap.quality ?? item?.quality;
    final tags = <String>[
      if (q?.resolution?.trim().isNotEmpty == true) q!.resolution!.trim(),
      if (evNormalizeVideoRange(q?.videoRange) != null) evNormalizeVideoRange(q?.videoRange)!,
      if (q?.audioLabel?.trim().isNotEmpty == true) q!.audioLabel!.trim(),
    ];
    if (meta.isEmpty && tags.isEmpty) return null;
    final badgeBorder = tokens.isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.35);
    final metaStyle = theme.bodyStyle(scale.type.body, color: tokens.inkMuted);
    return Wrap(
      key: const Key('ev_tv_player_pause_spec'), spacing: scale.dp(12), runSpacing: scale.dp(8), crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < meta.length; i++)
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (i > 0) ...[Text('·', style: metaStyle), SizedBox(width: scale.dp(12))],
            if (i == 0 && hasScore) ...[EvIcon(EvIcons.star, size: scale.type.star(scale.type.body), color: tokens.inkMuted), SizedBox(width: scale.dp(6))],
            Text(meta[i], style: metaStyle),
          ]),
        for (final t in tags)
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(scale.dp(6)), border: Border.all(color: badgeBorder)),
            child: Padding(padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(2)),
              child: Text(t, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.inkMuted))),
          ),
      ],
    );
  }

  Widget _edgeHints(bool pinned, bool learning, bool hasEpisodes, EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    Widget pill(Key key, String text, {Widget? lead, Widget? trail}) => DecoratedBox(
      key: key, decoration: BoxDecoration(color: tokens.hintBg, borderRadius: BorderRadius.circular(999)),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (lead != null) ...[lead, SizedBox(width: scale.dp(10))],
          Text(text, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: tokens.hintFg, height: 1.15)),
          if (trail != null) ...[SizedBox(width: scale.dp(10)), trail],
        ]),
      ),
    );
    Widget ic(EvIconData d) => EvIcon(d, size: scale.type.marker(scale.type.aux), color: tokens.hintFg, forcePaper: false);
    final hints = Stack(key: const Key('ev_tv_pause_hints'), fit: StackFit.expand, children: [
      Positioned(top: scale.dp(24), left: 0, right: 0, child: Center(child: pill(const Key('ev_tv_pause_hint_up'),
        learning ? '逐词与语音查词' : (hasEpisodes ? '选集 · 章节 · 人物' : '章节 · 人物'), lead: Transform.rotate(angle: math.pi, child: ic(EvIcons.down))))),
      Positioned(left: scale.dp(108), top: scale.dp(104), child: pill(const Key('ev_tv_pause_hint_left'), learning ? '上一句' : '外语学习', lead: ic(EvIcons.left))),
      Positioned(right: scale.dp(36), top: scale.dp(104), child: pill(const Key('ev_tv_pause_hint_right'), learning ? '下一句' : '字幕 · 锁定与播放信息', trail: ic(EvIcons.right))),
      Positioned(bottom: scale.dp(24), left: 0, right: 0, child: Center(child: pill(const Key('ev_tv_pause_hint_down'),
        learning ? '学习栏 · 菜单键更多' : '进度 · 字幕 · 音轨与耳机 · 倍速', lead: ic(EvIcons.down)))),
    ]);
    return pinned ? hints : FadeTransition(key: const Key('ev_tv_pause_hints_fade'), opacity: _hintsOpacity, child: hints);
  }

  static String _heading(MediaCard? item, PlayTarget target, {required bool isEp}) {
    if (!isEp) return '';
    final epNum = item?.episodeNumber ?? target.episodeNumber, sNum = item?.seasonNumber;
    final prefix = [if (sNum != null && sNum > 0) '第 $sNum 季', if (epNum != null && epNum > 0) '第 $epNum 集'].join();
    final raw = item?.title.trim() ?? '';
    final distinct = raw.isNotEmpty && !evIsGenericEpisodeTitle(raw, episodeNumber: epNum);
    if (prefix.isNotEmpty) return distinct ? '$prefix · $raw' : prefix;
    return evFormatPauseEpisodeTitle(item, target) ?? raw;
  }
}
