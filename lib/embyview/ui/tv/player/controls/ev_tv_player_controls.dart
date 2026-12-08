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
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/controls/ev_tv_player_scrub_bar.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_icons.dart';

const _kTabular = [FontFeature.tabularFigures()];

/// Shared focus shadows for TV player & learning bottom-bar control buttons.
List<BoxShadow> evTvPlayerFocusShadows(EvTvScale scale, {double spreadDu = 4, double ringAlpha = 0.30}) => [
  BoxShadow(color: Color.fromRGBO(255, 255, 255, ringAlpha), spreadRadius: scale.dp(spreadDu)),
  BoxShadow(color: const Color.fromRGBO(0, 0, 0, 0.45), offset: Offset(0, scale.dp(6)), blurRadius: scale.dp(12)),
];

Widget evTvPlayerControlIsland(EvTvScale scale, {Key? key, required List<Widget> children}) => Builder(
  key: key,
  builder: (ctx) {
    final tokens = EvTvTokens.of(ctx);
    final border = tokens.isPaper ? const Color(0xFFE8E6DC) : const Color.fromRGBO(255, 255, 255, 0.14);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.glass,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: 1),
        boxShadow: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, tokens.isPaper ? 0.14 : 0.42),
            offset: Offset(0, scale.dp(6)),
            blurRadius: scale.dp(12),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scale.dp(8)),
        child: SizedBox(
          height: scale.dp(80),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: scale.dp(4)), children[i]],
          ]),
        ),
      ),
    );
  },
);

Widget evTvPlayerPlayButton(
  EvTvScale scale, {
  required EvTvPlayerController controller,
  required FocusNode focusNode,
  required bool playing,
  required FocusOnKeyEventCallback onKeyEvent,
}) {
  final sz = scale.dp(80);
  return Padding(
    padding: EdgeInsets.symmetric(horizontal: scale.dp(2)),
    child: EvTvFocusable(
      key: const Key('ev_tv_player_btn_play_pause'),
      kind: EvTvFocusKind.button,
      focusNode: focusNode,
      semanticLabel: playing ? '暂停' : '播放',
      onActivity: () => controller.pokeInteraction(),
      onFocusChange: (f) {
        if (f) controller.rememberFocus(EvTvPlayerButtonId.playPause);
      },
      onKeyEvent: onKeyEvent,
      onSelect: () => unawaited(controller.togglePlayPause()),
      builder: (ctx, focused) {
        final tokens = EvTvTokens.of(ctx);
        final bg = tokens.isPaper
            ? (focused ? const Color(0xFF9F4829) : tokens.accent)
            : (focused ? const Color(0xFFFFFFFF) : const Color(0xFFF5F5F7));
        final fg = tokens.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);
        final shadows = focused
            ? (tokens.isPaper
                ? [BoxShadow(color: tokens.focusBg, spreadRadius: scale.dp(4))]
                : evTvPlayerFocusShadows(scale, spreadDu: 6, ringAlpha: 0.45))
            : null;
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          width: sz,
          height: sz,
          decoration: BoxDecoration(shape: BoxShape.circle, color: bg, boxShadow: shadows),
          child: Center(
            child: AnimatedSwitcher(
              duration: EvDurations.medium,
              switchInCurve: EvCurves.spring,
              switchOutCurve: EvCurves.soft,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: AnimatedBuilder(
                  animation: anim,
                  builder: (_, c) => Transform.rotate(
                    angle: (1 - anim.value) * (-math.pi / 2),
                    child: Transform.scale(scale: 0.4 + 0.6 * anim.value, child: c),
                  ),
                  child: child,
                ),
              ),
              child: EvIcon(
                playing ? EvIcons.pause : EvIcons.play,
                key: ValueKey(playing ? 'pause' : 'play'),
                size: scale.type.iconButton(sz),
                color: fg,
                forcePaper: false,
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget evTvPlayerControlButton(
  EvTheme theme,
  EvTvScale scale, {
  required Key key,
  required FocusNode focusNode,
  required String semantic,
  required EvIconData icon,
  String? label,
  String? subLabel,
  double maxLabelW = 160,
  double minWidthDu = 60,
  double hPadWithLabelDu = 16,
  bool showDown = false,
  bool tabular = false,
  bool active = false,
  bool accentOn = false,
  Animation<double>? spin,
  int dir = 1,
  VoidCallback? onFocusGained,
  required FocusOnKeyEventCallback onKeyEvent,
  required VoidCallback onActivity,
  required VoidCallback onSelect,
}) {
  final hasLabel = label != null && label.isNotEmpty, hasSub = subLabel != null && subLabel.isNotEmpty;
  return EvTvFocusable(
    key: key,
    kind: EvTvFocusKind.button,
    focusNode: focusNode,
    semanticLabel: hasSub ? '$semantic $subLabel' : semantic,
    onActivity: onActivity,
    onFocusChange: onFocusGained == null ? null : (f) { if (f) onFocusGained(); },
    onKeyEvent: onKeyEvent,
    onSelect: onSelect,
    builder: (ctx, focused) {
      final tokens = EvTvTokens.of(ctx);
      final bg = focused
          ? tokens.focusBg
          : (active ? tokens.activeBg : const Color(0x00000000));
      final fg = focused
          ? tokens.focusFg
          : (active ? tokens.activeFg : (accentOn ? tokens.accent : tokens.ink));
      final subFg = focused ? tokens.focusFg.withValues(alpha: 0.72) : tokens.inkMuted;
      Widget ic = EvIcon(
        icon,
        size: hasLabel ? scale.type.icon(scale.type.aux) : scale.type.iconButton(scale.dp(64)),
        color: fg,
        forcePaper: tokens.isPaper,
      );
      if (spin != null) {
        ic = AnimatedBuilder(
          animation: spin,
          builder: (_, c) => Transform.rotate(
            angle: dir * 2 * math.pi * EvCurves.out.transform(spin.value),
            child: Transform.scale(scale: 1 - 0.1 * math.sin(math.pi * spin.value), child: c),
          ),
          child: ic,
        );
      }
      return AnimatedContainer(
        duration: EvDurations.fast,
        curve: EvCurves.out,
        height: scale.dp(64),
        constraints: BoxConstraints(minWidth: scale.dp(minWidthDu)),
        padding: EdgeInsets.symmetric(horizontal: scale.dp(hasLabel ? hPadWithLabelDu : 12)),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          boxShadow: focused
              ? (tokens.isPaper
                  ? [BoxShadow(color: tokens.focusBg, spreadRadius: scale.dp(2))]
                  : evTvPlayerFocusShadows(scale))
              : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          ic,
          if (hasLabel) ...[
            SizedBox(width: scale.dp(hasSub ? 6 : 8)),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: scale.dp(maxLabelW)),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: theme
                    .bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: fg, height: 1.0)
                    .copyWith(fontFeatures: tabular ? _kTabular : null),
              ),
            ),
          ],
          if (hasSub) ...[
            SizedBox(width: scale.dp(5)),
            Text(
              subLabel,
              maxLines: 1,
              softWrap: false,
              style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: subFg, height: 1.0),
            ),
          ],
          if (showDown) ...[
            SizedBox(width: scale.dp(6)),
            Transform.rotate(
              angle: math.pi,
              child: EvIcon(EvIcons.down, size: scale.type.marker(scale.type.aux), color: fg.withValues(alpha: fg.a * 0.60), forcePaper: tokens.isPaper),
            ),
          ],
        ]),
      );
    },
  );
}

/// TV player bottom HUD: full-width scrub bar and streamlined control islands
/// (zero `BackdropFilter`, zero redundant gradient over subtitles, unmounts after fade-out).
class EvTvPlayerControls extends StatefulWidget {
  const EvTvPlayerControls({
    super.key,
    required this.controller,
    this.art,
    this.learningControlsBuilder,
    this.onRequestMenu,
    this.onRequestDrawer,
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
  late final _visCtrl = AnimationController(
    vsync: this,
    duration: EvDurations.normal,
    reverseDuration: EvDurations.slow,
    value: widget.controller.controlsVisible.value ? 1.0 : 0.0,
  );
  late final _visFade = CurvedAnimation(parent: _visCtrl, curve: EvCurves.out, reverseCurve: EvCurves.soft);
  late final _visSpring = CurvedAnimation(parent: _visCtrl, curve: EvCurves.spring, reverseCurve: EvCurves.soft);

  final FocusNode _scrubFocus = FocusNode(debugLabel: 'ev_tv_player_scrub');
  final Map<EvTvPlayerButtonId, FocusNode> _nodes = {
    for (final id in EvTvPlayerButtonId.values) id: FocusNode(debugLabel: 'ev_tv_btn_${id.name}'),
  };
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _visCtrl.addStatusListener(_onVisStatus);
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(EvTvPlayerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detach(oldWidget.controller);
      _attach(widget.controller);
    }
  }

  void _attach(EvTvPlayerController c) {
    c.controlsVisible.addListener(_onVisibleChanged);
    c.learningModalActive.addListener(_onLearningModalChanged);
    c.onRequestFocusButton = focusButton;
    c.onRequestFocusScrub = focusScrubBar;
  }

  void _detach(EvTvPlayerController c) {
    if (!c.isDisposed) {
      c.controlsVisible.removeListener(_onVisibleChanged);
      c.learningModalActive.removeListener(_onLearningModalChanged);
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
    if ((s == AnimationStatus.completed || s == AnimationStatus.dismissed) && _animating && mounted) {
      setState(() => _animating = false);
    }
  }

  void focusButton(EvTvPlayerButtonId id) {
    if (!mounted) return;
    if (widget.controller.learningMode.value &&
        id == EvTvPlayerButtonId.playPause &&
        evTvFocusUsable(_nodes[id])) {
      _nodes[id]!.requestFocus();
      return;
    }
    final ids = _visibleOrder(widget.controller.metaSnapshot.value);
    final target = ids.contains(id)
        ? id
        : (ids.contains(EvTvPlayerButtonId.playPause) ? EvTvPlayerButtonId.playPause : ids.firstOrNull);
    if (target != null && evTvFocusUsable(_nodes[target])) _nodes[target]!.requestFocus();
  }

  void focusScrubBar() {
    if (mounted && evTvFocusUsable(_scrubFocus)) _scrubFocus.requestFocus();
  }

  List<EvTvPlayerButtonId> _visibleOrder(PlaybackSnapshot snap) {
    final learn = widget.controller.learningMode.value;
    return [
      if (!learn) EvTvPlayerButtonId.playPause,
      if (!learn && snap.nextEpisode != null) EvTvPlayerButtonId.nextEpisode,
      EvTvPlayerButtonId.subtitles,
      EvTvPlayerButtonId.audio,
      EvTvPlayerButtonId.speed,
      if (learn) EvTvPlayerButtonId.learning,
    ];
  }

  KeyEventResult _handleKey(EvTvPlayerButtonId id, FocusNode _, KeyEvent event) {
    final c = widget.controller;
    if (event is KeyDownEvent || event is KeyRepeatEvent) c.pokeInteraction(suppressPauseCard: true);
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.up) {
      if (event is KeyDownEvent) {
        c.rememberFocus(id);
        focusScrubBar();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left &&
        id == EvTvPlayerButtonId.subtitles &&
        c.learningMode.value &&
        c.onRequestFocusLearningTail != null) {
      c.onRequestFocusLearningTail!();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.left || a == EvTvAction.right) {
      final order = _visibleOrder(c.metaSnapshot.value);
      final idx = order.indexOf(id);
      final next = idx + (a == EvTvAction.left ? -1 : 1);
      if (idx >= 0 && next >= 0 && next < order.length && evTvFocusUsable(_nodes[order[next]])) {
        _nodes[order[next]]!.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.playPause && event is KeyDownEvent) {
      unawaited(c.togglePlayPause());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _detach(widget.controller);
    _visCtrl.removeStatusListener(_onVisStatus);
    _visCtrl.dispose();
    _scrubFocus.dispose();
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.learningModalActive.value) return const SizedBox.shrink();
    final vis = widget.controller.controlsVisible.value;
    if (!vis && !_animating) return const SizedBox.shrink();
    final scale = EvTvScale.of(context), c = widget.controller;
    final barW = math.max(1.0, scale.viewport.width - scale.safeHorizontal * 2);

    final bottomContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EvTvPlayerScrubBar(
          controller: c,
          art: widget.art,
          focusNode: _scrubFocus,
          barWidth: barW,
          onExitDown: () => focusButton(c.lastControlButtonId),
        ),
        SizedBox(height: scale.dp(12)),
        RepaintBoundary(
          child: ListenableBuilder(
            listenable: Listenable.merge([c.metaSnapshot, c.subtitleSnapshot, c.activeMenu, c.learningMode]),
            builder: (ctx, _) => _buildRow(ctx, scale),
          ),
        ),
      ],
    );

    final bottomChild = !_animating
        ? bottomContent
        : AnimatedBuilder(
            animation: _visCtrl,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, scale.dp(18) * (1.0 - _visSpring.value)),
              child: child,
            ),
            child: FadeTransition(opacity: _visFade, child: bottomContent),
          );

    return IgnorePointer(
      ignoring: !vis,
      child: Stack(
        key: const Key('ev_tv_player_controls_root'),
        fit: StackFit.expand,
        children: [
          Positioned(
            left: scale.safeHorizontal,
            right: scale.safeHorizontal,
            bottom: scale.dp(44),
            child: bottomChild,
          ),
        ],
      ),
    );
  }

  static String _subtitleButtonLabel(PlaybackSnapshot snap, SubtitleSnapshot? subSnap) {
    final ai = subSnap?.ai;
    if (ai != null &&
        (ai.state == AiRunState.generating ||
            ai.state == AiRunState.catchingUp ||
            ai.state == AiRunState.completed)) {
      return 'AI 中字';
    }
    return evFormatSubtitleChipLabel(snap);
  }

  static String _audioButtonLabel(PlaybackSnapshot snap, bool isBt) {
    if (snap.audioTracks.isEmpty) return '无音轨';
    final base = evFormatAudioChipLabel(snap);
    if (!isBt) return base;
    final lang = base.split(' ').first;
    return '$lang · 耳机';
  }

  Widget _buildRow(BuildContext context, EvTvScale scale) {
    final theme = EvTheme.of(context), c = widget.controller, snap = c.metaSnapshot.value;
    final menu = c.activeMenu.value, learn = c.learningMode.value;
    final playing = snap.phase != PlaybackPhase.paused && snap.phase != PlaybackPhase.ended;
    final isBt = snap.audioOutput.current?.kind == AudioOutputKind.bluetooth;
    final speedChanged = (snap.playbackSpeed - 1.0).abs() > 0.01;
    final learnBuilder = widget.learningControlsBuilder ?? EvTvPlayerRegistry.learningControlsBuilder;
    void openMenu(EvTvPlayerMenuKind k) => widget.onRequestMenu != null ? widget.onRequestMenu!(k) : c.toggleMenu(k);

    final leftGroup = learn && learnBuilder != null
        ? learnBuilder(context, c, _nodes[EvTvPlayerButtonId.playPause]!, focusScrubBar, () => focusButton(EvTvPlayerButtonId.subtitles))
        : evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_transport'), children: [
            evTvPlayerPlayButton(
              scale,
              controller: c,
              focusNode: _nodes[EvTvPlayerButtonId.playPause]!,
              playing: playing,
              onKeyEvent: (n, e) => _handleKey(EvTvPlayerButtonId.playPause, n, e),
            ),
            if (snap.nextEpisode != null)
              _btn(
                theme,
                scale,
                EvTvPlayerButtonId.nextEpisode,
                'ev_tv_player_btn_next',
                '下一集',
                EvIcons.next,
                label: '下一集',
                onSelect: () => unawaited(c.playNext(finishCurrent: true)),
              ),
          ]);

    final hPad = learn ? 12.0 : 16.0;
    return Row(key: const Key('ev_tv_player_control_row'), children: [
      leftGroup,
      const Spacer(),
      evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_tracks'), children: [
        _btn(
          theme,
          scale,
          EvTvPlayerButtonId.subtitles,
          'ev_tv_player_btn_subs',
          '字幕',
          EvIcons.cc,
          label: _subtitleButtonLabel(snap, c.subtitleSnapshot.value),
          maxLabelW: learn ? 120 : 160,
          hPadWithLabelDu: hPad,
          showDown: true,
          active: menu == EvTvPlayerMenuKind.subtitles,
          onSelect: () => openMenu(EvTvPlayerMenuKind.subtitles),
        ),
        _btn(
          theme,
          scale,
          EvTvPlayerButtonId.audio,
          'ev_tv_player_btn_audio',
          '音轨',
          isBt ? EvTvPlayerIcons.headphones : EvIcons.audio,
          label: _audioButtonLabel(snap, isBt),
          maxLabelW: learn ? 160 : 210,
          hPadWithLabelDu: hPad,
          showDown: true,
          accentOn: isBt,
          active: menu == EvTvPlayerMenuKind.audio,
          onSelect: () => openMenu(EvTvPlayerMenuKind.audio),
        ),
        _btn(
          theme,
          scale,
          EvTvPlayerButtonId.speed,
          'ev_tv_player_btn_speed',
          '倍速',
          EvTvPlayerIcons.speed,
          label: evFormatPlaybackSpeed(snap.playbackSpeed),
          maxLabelW: 110,
          hPadWithLabelDu: hPad,
          tabular: true,
          accentOn: speedChanged,
          active: menu == EvTvPlayerMenuKind.speed,
          onSelect: () => openMenu(EvTvPlayerMenuKind.speed),
        ),
      ]),
      if (learn) ...[
        SizedBox(width: scale.dp(10)),
        evTvPlayerControlIsland(scale, key: const Key('ev_tv_player_island_learning'), children: [
          _btn(
            theme,
            scale,
            EvTvPlayerButtonId.learning,
            'ev_tv_player_btn_learning',
            '学习',
            EvIcons.learn,
            label: '学习',
            maxLabelW: 90,
            hPadWithLabelDu: hPad,
            showDown: true,
            accentOn: true,
            active: menu == EvTvPlayerMenuKind.learning,
            onSelect: () => openMenu(EvTvPlayerMenuKind.learning),
          ),
        ]),
      ],
    ]);
  }

  Widget _btn(
    EvTheme theme,
    EvTvScale scale,
    EvTvPlayerButtonId id,
    String keyId,
    String semantic,
    EvIconData icon, {
    String? label,
    double maxLabelW = 160,
    double hPadWithLabelDu = 16,
    bool showDown = false,
    bool tabular = false,
    bool active = false,
    bool accentOn = false,
    required VoidCallback onSelect,
  }) => evTvPlayerControlButton(
    theme,
    scale,
    key: Key(keyId),
    focusNode: _nodes[id]!,
    semantic: semantic,
    icon: icon,
    label: label,
    maxLabelW: maxLabelW,
    hPadWithLabelDu: hPadWithLabelDu,
    showDown: showDown,
    tabular: tabular,
    active: active,
    accentOn: accentOn,
    onFocusGained: () => widget.controller.rememberFocus(id),
    onActivity: () => widget.controller.pokeInteraction(suppressPauseCard: true),
    onKeyEvent: (n, e) => _handleKey(id, n, e),
    onSelect: onSelect,
  );
}
