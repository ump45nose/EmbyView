import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_scrub_bar.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_top_bar.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

const _kTabular = [FontFeature.tabularFigures()];
const kEvTvPlayerAccentWarm = Color(0xFFF3B48F);

/// Shared focus shadows for TV player & learning bottom-bar control buttons.
List<BoxShadow> evTvPlayerFocusShadows(EvTvScale scale, {double spreadDu = 4, double ringAlpha = 0.30}) => [
  BoxShadow(color: Color.fromRGBO(255, 255, 255, ringAlpha), spreadRadius: scale.dp(spreadDu)),
  BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.45), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(12)),
];

Widget evTvPlayerControlIsland(EvTvScale scale, {Key? key, required List<Widget> children}) => EvTvGlass(
  key: key, borderRadius: BorderRadius.circular(999), padding: EdgeInsets.symmetric(horizontal: scale.dp(7)),
  child: SizedBox(height: scale.dp(76), child: Row(mainAxisSize: MainAxisSize.min, children: [
    for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: scale.dp(4)), children[i]],
  ])),
);

Widget evTvPlayerPlayButton(
  EvTvScale scale, {
  required EvTvPlayerController controller, required FocusNode focusNode, required bool playing,
  required FocusOnKeyEventCallback onKeyEvent,
}) {
  final sz = scale.dp(78);
  return Padding(
    padding: EdgeInsets.symmetric(horizontal: scale.dp(4)),
    child: EvTvFocusable(
      key: const Key('ev_tv_player_btn_play_pause'), kind: EvTvFocusKind.button, focusNode: focusNode,
      semanticLabel: playing ? '暂停' : '播放', onActivity: () => controller.pokeInteraction(),
      onFocusChange: (f) { if (f) controller.rememberFocus(EvTvPlayerButtonId.playPause); },
      onKeyEvent: onKeyEvent, onSelect: () => unawaited(controller.togglePlayPause()),
      builder: (_, focused) => AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, width: sz, height: sz,
        decoration: BoxDecoration(shape: BoxShape.circle, color: focused ? const Color(0xFFFFFFFF) : const Color(0xFFF5F5F7),
          boxShadow: focused ? evTvPlayerFocusShadows(scale, spreadDu: 7, ringAlpha: 0.35) : null),
        child: Center(child: AnimatedSwitcher(
          duration: EvDurations.medium, switchInCurve: EvCurves.spring, switchOutCurve: EvCurves.soft,
          transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: AnimatedBuilder(animation: anim,
            builder: (_, c) => Transform.rotate(angle: (1 - anim.value) * (-math.pi / 2), child: Transform.scale(scale: 0.4 + 0.6 * anim.value, child: c)), child: child)),
          child: EvIcon(playing ? EvIcons.pause : EvIcons.play, key: ValueKey(playing ? 'pause' : 'play'), size: scale.dp(32), color: const Color(0xFF0B0B0D), forcePaper: false),
        )),
      ),
    ),
  );
}

Widget evTvPlayerControlButton(
  EvTheme theme, EvTvScale scale, {
  required Key key, required FocusNode focusNode, required String semantic, required EvIconData icon,
  String? label, String? subLabel, double maxLabelW = 150, double minWidthDu = 58, double hPadWithLabelDu = 15,
  bool showDown = false, bool tabular = false, bool active = false, bool accentOn = false,
  Animation<double>? spin, int dir = 1, VoidCallback? onFocusGained,
  required FocusOnKeyEventCallback onKeyEvent, required VoidCallback onActivity, required VoidCallback onSelect,
}) {
  final hasLabel = label != null && label.isNotEmpty, hasSub = subLabel != null && subLabel.isNotEmpty;
  return EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, focusNode: focusNode, semanticLabel: hasSub ? '$semantic $subLabel' : semantic,
    onActivity: onActivity, onFocusChange: onFocusGained == null ? null : (f) { if (f) onFocusGained(); },
    onKeyEvent: onKeyEvent, onSelect: onSelect,
    builder: (_, focused) {
      final bg = focused ? const Color(0xFFFFFFFF) : (active ? const Color.fromRGBO(255, 255, 255, 0.18) : const Color(0x00000000));
      final fg = focused ? const Color(0xFF0B0B0D) : (accentOn ? kEvTvPlayerAccentWarm : const Color(0xFFFFFFFF));
      final subFg = focused ? const Color.fromRGBO(11, 11, 13, 0.58) : const Color.fromRGBO(255, 255, 255, 0.62);
      Widget ic = EvIcon(icon, size: scale.dp(26), color: fg, forcePaper: false);
      if (spin != null) {
        ic = AnimatedBuilder(animation: spin, builder: (_, c) => Transform.rotate(angle: dir * 2 * math.pi * EvCurves.out.transform(spin.value), child: Transform.scale(scale: 1 - 0.1 * math.sin(math.pi * spin.value), child: c)), child: ic);
      }
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(60), constraints: BoxConstraints(minWidth: scale.dp(minWidthDu)),
        padding: EdgeInsets.symmetric(horizontal: scale.dp(hasLabel ? hPadWithLabelDu : 11)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? evTvPlayerFocusShadows(scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          ic,
          if (hasLabel) ...[
            SizedBox(width: scale.dp(hasSub ? 7 : 8)),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(maxLabelW)),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false,
                style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w500, color: fg, height: 1.0).copyWith(fontFeatures: tabular ? _kTabular : null))),
          ],
          if (hasSub) ...[SizedBox(width: scale.dp(5)), Text(subLabel, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w500, color: subFg, height: 1.0))],
          if (showDown) ...[SizedBox(width: scale.dp(5)), EvIcon(EvIcons.down, size: scale.dp(16), color: fg.withValues(alpha: fg.a * 0.55), forcePaper: false)],
        ]),
      );
    },
  );
}

/// TV player HUD controls: top title/capsule, scrub bar, and 4 glass-island groups
/// (zero `BackdropFilter`, unmounts completely after fade-out).
class EvTvPlayerControls extends StatefulWidget {
  const EvTvPlayerControls({
    super.key, required this.controller, this.art, this.learningControlsBuilder,
    this.onRequestMenu, this.onRequestDrawer,
  });

  final EvTvPlayerController controller;
  final CardArtwork? art;
  final EvTvPlayerLearningControlsBuilder? learningControlsBuilder;
  final ValueChanged<EvTvPlayerMenuKind>? onRequestMenu;
  final ValueChanged<EvTvPlayerDrawerKind>? onRequestDrawer;

  @override
  State<EvTvPlayerControls> createState() => EvTvPlayerControlsState();
}

class EvTvPlayerControlsState extends State<EvTvPlayerControls> with TickerProviderStateMixin {
  late final _visCtrl = AnimationController(vsync: this, duration: EvDurations.normal, reverseDuration: EvDurations.slow, value: widget.controller.controlsVisible.value ? 1.0 : 0.0);
  late final _visFade = CurvedAnimation(parent: _visCtrl, curve: EvCurves.out, reverseCurve: EvCurves.soft);
  late final _visSpring = CurvedAnimation(parent: _visCtrl, curve: EvCurves.spring, reverseCurve: EvCurves.soft);
  late final _spinL = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final _spinR = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));

  final GlobalKey _topBandKey = GlobalKey();
  final GlobalKey _bottomBandKey = GlobalKey();
  final FocusNode _scrubFocus = FocusNode(debugLabel: 'ev_tv_player_scrub');
  final Map<EvTvPlayerButtonId, FocusNode> _nodes = {for (final id in EvTvPlayerButtonId.values) id: FocusNode(debugLabel: 'ev_tv_btn_${id.name}')};
  bool _animating = false;
  int _lastSeekL = 0, _lastSeekR = 0;

  @override
  void initState() {
    super.initState();
    _lastSeekL = widget.controller.seekLeftNonce.value;
    _lastSeekR = widget.controller.seekRightNonce.value;
    _visCtrl.addStatusListener(_onVisStatus);
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) { _detach(oldWidget.controller); _attach(widget.controller); }
  }

  void _attach(EvTvPlayerController c) {
    c.controlsVisible.addListener(_onVisibleChanged);
    c.learningModalActive.addListener(_onLearningModalChanged);
    c.seekLeftNonce.addListener(_onSeekL);
    c.seekRightNonce.addListener(_onSeekR);
    c.onRequestFocusButton = focusButton;
    c.onRequestFocusScrub = focusScrubBar;
  }

  void _detach(EvTvPlayerController c) {
    if (!c.isDisposed) {
      c.controlsVisible.removeListener(_onVisibleChanged);
      c.learningModalActive.removeListener(_onLearningModalChanged);
      c.seekLeftNonce.removeListener(_onSeekL);
      c.seekRightNonce.removeListener(_onSeekR);
    }
    if (c.onRequestFocusButton == focusButton) c.onRequestFocusButton = null;
    if (c.onRequestFocusScrub == focusScrubBar) c.onRequestFocusScrub = null;
  }

  void _onLearningModalChanged() {
    if (!mounted) return;
    if (widget.controller.learningModalActive.value) {
      _visCtrl.value = 0.0;
      setState(() => _animating = false);
    } else {
      setState(() {});
    }
  }

  void _onVisibleChanged() {
    if (widget.controller.learningModalActive.value) {
      _visCtrl.value = 0.0;
      if (_animating && mounted) setState(() => _animating = false);
      return;
    }
    final vis = widget.controller.controlsVisible.value;
    if (vis && _visCtrl.status != AnimationStatus.completed) {
      if (!_animating && mounted) setState(() => _animating = true);
      _visCtrl.forward();
    } else if (!vis && _visCtrl.status != AnimationStatus.dismissed) {
      if (!_animating && mounted) setState(() => _animating = true);
      _visCtrl.reverse();
    }
  }

  void _onVisStatus(AnimationStatus s) {
    if ((s == AnimationStatus.completed || s == AnimationStatus.dismissed) && _animating && mounted) setState(() => _animating = false);
  }

  void _onSeekL() { if (widget.controller.seekLeftNonce.value != _lastSeekL) { _lastSeekL = widget.controller.seekLeftNonce.value; if (widget.controller.controlsVisible.value) _spinL.forward(from: 0); } }
  void _onSeekR() { if (widget.controller.seekRightNonce.value != _lastSeekR) { _lastSeekR = widget.controller.seekRightNonce.value; if (widget.controller.controlsVisible.value) _spinR.forward(from: 0); } }

  void focusButton(EvTvPlayerButtonId id) {
    if (!mounted) return;
    final ids = _visibleOrder(widget.controller.metaSnapshot.value);
    final target = ids.contains(id) ? id : (ids.contains(EvTvPlayerButtonId.playPause) ? EvTvPlayerButtonId.playPause : ids.firstOrNull);
    if (target != null && evTvFocusUsable(_nodes[target])) _nodes[target]!.requestFocus();
  }

  void focusScrubBar() { if (mounted && evTvFocusUsable(_scrubFocus)) _scrubFocus.requestFocus(); }

  List<EvTvPlayerButtonId> _visibleOrder(PlaybackSnapshot snap) {
    final c = widget.controller, learn = c.learningMode.value;
    return [
      if (!learn && snap.previousEpisode != null) EvTvPlayerButtonId.prevEpisode,
      if (!learn) EvTvPlayerButtonId.back10,
      EvTvPlayerButtonId.playPause,
      if (!learn) EvTvPlayerButtonId.fwd10,
      if (!learn && snap.nextEpisode != null) EvTvPlayerButtonId.nextEpisode,
      EvTvPlayerButtonId.subtitles, EvTvPlayerButtonId.audio,
      if (!learn) EvTvPlayerButtonId.speed,
      if (c.hasEpisodes) EvTvPlayerButtonId.episodes,
      if (c.hasChapters) EvTvPlayerButtonId.chapters,
      EvTvPlayerButtonId.cast,
      if (c.showAudioOutputButton) EvTvPlayerButtonId.audioOutput,
      EvTvPlayerButtonId.learning,
    ];
  }

  KeyEventResult _handleKey(EvTvPlayerButtonId id, FocusNode _, KeyEvent event) {
    final c = widget.controller;
    if (event is KeyDownEvent || event is KeyRepeatEvent) c.pokeInteraction(suppressPauseCard: true);
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.up) { if (event is KeyDownEvent) { c.rememberFocus(id); focusScrubBar(); } return KeyEventResult.handled; }
    if (a == EvTvAction.left && id == EvTvPlayerButtonId.subtitles && c.learningMode.value && c.onRequestFocusLearningTail != null) {
      c.onRequestFocusLearningTail!();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left || a == EvTvAction.right) {
      final order = _visibleOrder(c.metaSnapshot.value), idx = order.indexOf(id), next = idx + (a == EvTvAction.left ? -1 : 1);
      if (idx >= 0 && next >= 0 && next < order.length && evTvFocusUsable(_nodes[order[next]])) _nodes[order[next]]!.requestFocus();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.playPause && event is KeyDownEvent) { unawaited(c.togglePlayPause()); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _visCtrl.removeStatusListener(_onVisStatus);
    _visCtrl.dispose(); _spinL.dispose(); _spinR.dispose(); _scrubFocus.dispose();
    for (final n in _nodes.values) { n.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.learningModalActive.value) return const SizedBox.shrink();
    final vis = widget.controller.controlsVisible.value;
    if (!vis && !_animating) return const SizedBox.shrink();
    final scale = EvTvScale.of(context), c = widget.controller;
    final barW = math.max(1.0, scale.viewport.width - scale.safeHorizontal * 2);

    final topBand = RepaintBoundary(
      key: _topBandKey,
      child: Stack(fit: StackFit.expand, children: [
        const IgnorePointer(child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.fromRGBO(0, 0, 0, 0.60), Color(0x00000000)])),
        )),
        Positioned(left: scale.safeHorizontal, right: scale.safeHorizontal, top: scale.safeVertical, child: EvTvPlayerTopBar(controller: c)),
      ]),
    );

    final bottomBand = RepaintBoundary(
      key: _bottomBandKey,
      child: Stack(fit: StackFit.expand, children: [
        const IgnorePointer(child: DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: [0, 0.5, 1], colors: [Color.fromRGBO(0, 0, 0, 0.78), Color.fromRGBO(0, 0, 0, 0.35), Color(0x00000000)])),
        )),
        Positioned(
          left: scale.safeHorizontal, right: scale.safeHorizontal, bottom: scale.dp(48),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EvTvPlayerScrubBar(controller: c, art: widget.art, focusNode: _scrubFocus, barWidth: barW, onExitDown: () => focusButton(c.lastControlButtonId)),
            SizedBox(height: scale.dp(13)),
            RepaintBoundary(
              child: ListenableBuilder(
                listenable: Listenable.merge([c.metaSnapshot, c.activeMenu, c.activeDrawer, c.learningMode]),
                builder: (ctx, _) => _buildRow(ctx, scale),
              ),
            ),
          ]),
        ),
      ]),
    );

    final topChild = !_animating
        ? topBand
        : FadeTransition(opacity: _visFade, child: topBand);
    final bottomChild = !_animating
        ? bottomBand
        : AnimatedBuilder(
            animation: _visCtrl,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, scale.dp(18) * (1.0 - _visSpring.value)),
              child: child,
            ),
            child: FadeTransition(opacity: _visFade, child: bottomBand),
          );

    return IgnorePointer(
      ignoring: !vis,
      child: Stack(key: const Key('ev_tv_player_controls_root'), fit: StackFit.expand, children: [
        Positioned(left: 0, right: 0, top: 0, height: scale.dp(230), child: topChild),
        Positioned(left: 0, right: 0, bottom: 0, height: scale.dp(500), child: bottomChild),
      ]),
    );
  }

  Widget _buildRow(BuildContext context, EvTvScale scale) {
    final theme = EvTheme.of(context), c = widget.controller, snap = c.metaSnapshot.value;
    final menu = c.activeMenu.value, drawer = c.activeDrawer.value, learn = c.learningMode.value;
    final playing = snap.phase != PlaybackPhase.paused && snap.phase != PlaybackPhase.ended;
    final out = evTvAudioOutputButtonInfo(snap.audioOutput);
    final learnBuilder = widget.learningControlsBuilder ?? EvTvPlayerRegistry.learningControlsBuilder;
    void openMenu(EvTvPlayerMenuKind k) => widget.onRequestMenu != null ? widget.onRequestMenu!(k) : c.toggleMenu(k);
    void openDrawer(EvTvPlayerDrawerKind k) => widget.onRequestDrawer != null ? widget.onRequestDrawer!(k) : c.toggleDrawer(k);

    final leftGroup = learn && learnBuilder != null
        ? learnBuilder(context, c, _nodes[EvTvPlayerButtonId.playPause]!, focusScrubBar, () => focusButton(EvTvPlayerButtonId.subtitles))
        : evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_transport'), children: [
            if (snap.previousEpisode != null) _btn(theme, scale, EvTvPlayerButtonId.prevEpisode, 'ev_tv_player_btn_prev', '上一集', EvIcons.prev, onSelect: () => unawaited(c.playPrevious())),
            _btn(theme, scale, EvTvPlayerButtonId.back10, 'ev_tv_player_btn_back10', '后退 10 秒', EvIcons.back10, spin: _spinL, dir: -1, onSelect: () => unawaited(c.seekBy(const Duration(seconds: -10)))),
            evTvPlayerPlayButton(scale, controller: c, focusNode: _nodes[EvTvPlayerButtonId.playPause]!, playing: playing, onKeyEvent: (n, e) => _handleKey(EvTvPlayerButtonId.playPause, n, e)),
            _btn(theme, scale, EvTvPlayerButtonId.fwd10, 'ev_tv_player_btn_fwd10', '前进 10 秒', EvIcons.fwd10, spin: _spinR, dir: 1, onSelect: () => unawaited(c.seekBy(const Duration(seconds: 10)))),
            if (snap.nextEpisode != null) _btn(theme, scale, EvTvPlayerButtonId.nextEpisode, 'ev_tv_player_btn_next', '下一集', EvIcons.next, onSelect: () => unawaited(c.playNext(finishCurrent: true))),
          ]);

    return Row(key: const Key('ev_tv_player_control_row'), children: [
      leftGroup,
      const Spacer(),
      evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_tracks'), children: [
        _btn(theme, scale, EvTvPlayerButtonId.subtitles, 'ev_tv_player_btn_subs', '字幕', EvIcons.cc, label: evFormatSubtitleChipLabel(snap), showDown: true, active: menu == EvTvPlayerMenuKind.subtitles, onSelect: () => openMenu(EvTvPlayerMenuKind.subtitles)),
        _btn(theme, scale, EvTvPlayerButtonId.audio, 'ev_tv_player_btn_audio', '音轨', EvIcons.audio, label: evFormatAudioChipLabel(snap), showDown: true, active: menu == EvTvPlayerMenuKind.audio, onSelect: () => openMenu(EvTvPlayerMenuKind.audio)),
        if (!learn) _btn(theme, scale, EvTvPlayerButtonId.speed, 'ev_tv_player_btn_speed', '倍速', EvTvPlayerIcons.speed, label: evFormatPlaybackSpeed(snap.playbackSpeed), tabular: true, active: menu == EvTvPlayerMenuKind.speed, onSelect: () => openMenu(EvTvPlayerMenuKind.speed)),
      ]),
      SizedBox(width: scale.dp(12)),
      evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_drawer'), children: [
        if (c.hasEpisodes) _btn(theme, scale, EvTvPlayerButtonId.episodes, 'ev_tv_player_btn_episodes', '选集', EvIcons.grid, label: learn ? null : (evFormatSeasonEpisodeCode(snap.item, snap.target) ?? '选集'), tabular: true, active: drawer == EvTvPlayerDrawerKind.episodes, onSelect: () => openDrawer(EvTvPlayerDrawerKind.episodes)),
        if (c.hasChapters) _btn(theme, scale, EvTvPlayerButtonId.chapters, 'ev_tv_player_btn_chapters', '章节', EvIcons.chapters, label: learn ? null : (evActiveChapterInfo(snap.chapters, snap.position)?.code ?? '章节'), tabular: true, active: drawer == EvTvPlayerDrawerKind.chapters, onSelect: () => openDrawer(EvTvPlayerDrawerKind.chapters)),
        _btn(theme, scale, EvTvPlayerButtonId.cast, 'ev_tv_player_btn_cast', '人物', EvIcons.users, active: drawer == EvTvPlayerDrawerKind.cast, onSelect: () => openDrawer(EvTvPlayerDrawerKind.cast)),
      ]),
      SizedBox(width: scale.dp(12)),
      evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_output'), children: [
        if (c.showAudioOutputButton) _btn(theme, scale, EvTvPlayerButtonId.audioOutput, 'ev_tv_player_btn_audio_output', '声音输出', out.icon, label: out.label, maxLabelW: 136, accentOn: out.highlighted, onSelect: () => unawaited(c.toggleAudioOutput())),
        _btn(theme, scale, EvTvPlayerButtonId.learning, 'ev_tv_player_btn_learning', '外语学习', EvIcons.learn, accentOn: learn, active: menu == EvTvPlayerMenuKind.learning, onSelect: () => openMenu(EvTvPlayerMenuKind.learning)),
      ]),
    ]);
  }

  Widget _btn(
    EvTheme theme, EvTvScale scale, EvTvPlayerButtonId id, String keyId, String semantic, EvIconData icon, {
    String? label, double maxLabelW = 150, bool showDown = false, bool tabular = false,
    bool active = false, bool accentOn = false, Animation<double>? spin, int dir = 1, required VoidCallback onSelect,
  }) => evTvPlayerControlButton(
    theme, scale, key: Key(keyId), focusNode: _nodes[id]!, semantic: semantic, icon: icon,
    label: label, maxLabelW: maxLabelW, showDown: showDown, tabular: tabular, active: active, accentOn: accentOn,
    spin: spin, dir: dir, onFocusGained: () => widget.controller.rememberFocus(id),
    onActivity: () => widget.controller.pokeInteraction(suppressPauseCard: true),
    onKeyEvent: (n, e) => _handleKey(id, n, e), onSelect: onSelect,
  );
}
