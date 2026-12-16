import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/logic/home/featured_wall_logic.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/components/ev_spec_badges.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// G8 Featured Poster Wall (`.feature.fx`), shared across desktop, big-screen,
/// and phone: full-bleed tilted counter-scrolling poster wall with top/bottom
/// fade, left group icon + title, and right-center `→` next-group button with
/// an 8-second auto-advance countdown ring.
class EvFeaturedWall extends StatefulWidget {
  const EvFeaturedWall({
    super.key,
    required this.groups,
    this.logic,
    this.onOpenGroup,
    this.onOpenRail,
    this.onMoveUp,
    this.focusNode,
    this.enableAnimations = true,
  });

  final List<FeatureSpread> groups;

  /// Optional external logic for deterministic testing.
  final FeaturedWallLogic? logic;

  /// Invoked when the user clicks or presses OK on the wall to open the active
  /// group's poster wall.
  final ValueChanged<FeatureSpread>? onOpenGroup;

  /// Invoked when pressing Left while the wall has focus (opens left rail).
  final VoidCallback? onOpenRail;

  /// Invoked when pressing Up while the wall has focus (returns to lead row).
  final VoidCallback? onMoveUp;

  final FocusNode? focusNode;
  final bool enableAnimations;

  /// Extracts portrait-only poster [ArtworkRef]s, filtering out square/landscape
  /// primary images and text-overlay backdrop fallbacks.
  static List<ArtworkRef> filterPortraitPosters(List<MediaCard> cards) {
    final result = <ArtworkRef>[];
    for (final card in cards) {
      final layer = card.art.poster.layers.firstOrNull;
      if (layer == null || layer.text != null) continue;
      final ref = layer.source;
      final ratio = ref.aspectRatio ??
          (ref.width != null && ref.height != null && ref.height! > 0
              ? ref.width! / ref.height!
              : null);
      if (ratio != null && (ratio <= 0 || ratio >= 1.0)) continue;
      result.add(ref);
    }
    return result;
  }

  /// Selects [count] posters for [columnIndex] matching `proto.js` `fxPl()`.
  static List<ArtworkRef> postersForColumn(
    List<ArtworkRef> posters,
    int columnIndex,
    int count,
  ) {
    final n = posters.length;
    if (n == 0 || count <= 0) return const [];
    if (n == 1) return List<ArtworkRef>.filled(count, posters.first);
    return [
      for (var j = 0; j < count; j++)
        posters[(columnIndex * 3 + j * 2 + (n < 10 ? columnIndex : 0)) % n],
    ];
  }

  @override
  State<EvFeaturedWall> createState() => EvFeaturedWallState();
}

class EvFeaturedWallState extends State<EvFeaturedWall>
    with TickerProviderStateMixin {
  static const int _postersPerColumn = 7;

  FeaturedWallLogic? _ownedLogic;
  late final AnimationController _upController;
  late final AnimationController _downController;
  late final AnimationController _countdownController;
  ScrollPosition? _scrollPosition;
  List<ArtworkRef> _portraitPosters = const [];
  HomeFeature? _lastFeature;
  bool _nextHovered = false;
  bool _disableAnimations = false;
  double _dragAccumX = 0.0;
  bool _swipedThisDrag = false;

  FeaturedWallLogic get logic => widget.logic ?? _ownedLogic!;

  bool get isWallAnimating =>
      _upController.isAnimating || _downController.isAnimating;

  bool get isCountdownRunning => _countdownController.isAnimating;

  List<ArtworkRef> get portraitPosters => _portraitPosters;

  @override
  void initState() {
    super.initState();
    if (widget.logic == null) {
      _ownedLogic = FeaturedWallLogic(groups: widget.groups);
    }
    logic.addListener(_onLogicChanged);
    _upController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );
    _downController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 72),
    );
    _countdownController = AnimationController(
      vsync: this,
      duration: logic.autoRotateInterval,
    )..addStatusListener(_onCountdownStatus);
    _refreshPosters();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final nextPos = Scrollable.maybeOf(context)?.position;
    if (!identical(_scrollPosition, nextPos)) {
      _scrollPosition?.removeListener(_checkVisibility);
      _scrollPosition = nextPos;
      _scrollPosition?.addListener(_checkVisibility);
    }
    _syncTickers();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
  }

  @override
  void didUpdateWidget(EvFeaturedWall oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.logic, widget.logic)) {
      (oldWidget.logic ?? _ownedLogic)?.removeListener(_onLogicChanged);
      if (widget.logic == null) {
        _ownedLogic ??= FeaturedWallLogic(groups: widget.groups);
      } else {
        _ownedLogic?.dispose();
        _ownedLogic = null;
      }
      logic.addListener(_onLogicChanged);
      _countdownController.duration = logic.autoRotateInterval;
    }
    if (widget.logic == null && !identical(oldWidget.groups, widget.groups)) {
      logic.updateGroups(widget.groups);
    }
    _refreshPosters();
    _syncTickers();
  }

  void _onLogicChanged() {
    if (!mounted) return;
    final currentFeature = logic.activeGroup?.feature;
    final groupChanged = currentFeature != _lastFeature;
    _refreshPosters();
    if (groupChanged) {
      _countdownController.reset();
    }
    setState(() {});
    _syncTickers(restartCountdown: groupChanged);
  }

  void _refreshPosters() {
    final group = logic.activeGroup;
    _lastFeature = group?.feature;
    _portraitPosters = group == null
        ? const []
        : EvFeaturedWall.filterPortraitPosters(group.posters);
  }

  void _onCountdownStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    logic.onCountdownCompleted();
  }

  void _checkVisibility() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return;
    final vp = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final bool visible;
    if (vp != null && vp.hasSize && vp.attached) {
      final tl = box.localToGlobal(Offset.zero, ancestor: vp);
      final br = box.localToGlobal(
        Offset(box.size.width, box.size.height),
        ancestor: vp,
      );
      visible = br.dy > 0 && tl.dy < vp.size.height && br.dx > 0 && tl.dx < vp.size.width;
    } else {
      final tl = box.localToGlobal(Offset.zero);
      final br = box.localToGlobal(Offset(box.size.width, box.size.height));
      visible = br.dy > 0 && tl.dy < MediaQuery.sizeOf(context).height;
    }
    logic.setInViewport(visible);
    _syncTickers();
  }

  void _syncTickers({bool restartCountdown = false}) {
    final allowAnim = widget.enableAnimations && !_disableAnimations;
    final runWall = allowAnim && logic.shouldAnimateWall && _portraitPosters.isNotEmpty;
    if (runWall) {
      if (!_upController.isAnimating) _upController.repeat();
      if (!_downController.isAnimating) _downController.repeat();
    } else {
      if (_upController.isAnimating) _upController.stop(canceled: false);
      if (_downController.isAnimating) _downController.stop(canceled: false);
    }

    final runCountdown = allowAnim && logic.shouldTickCountdown;
    if (runCountdown) {
      if (restartCountdown || _countdownController.value >= 1.0) {
        _countdownController.forward(from: 0.0);
      } else if (!_countdownController.isAnimating) {
        _countdownController.forward();
      }
    } else {
      if (_countdownController.isAnimating) {
        _countdownController.stop(canceled: false);
      }
      if (!logic.showCountdownRing && _countdownController.value != 0.0) {
        _countdownController.reset();
      }
    }
  }

  void _handleFocusChange(bool focused) {
    logic.setFocused(focused);
    if (!focused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !logic.focused) return;
      if (Scrollable.maybeOf(context) == null) return;
      final disableAnim = !widget.enableAnimations || _disableAnimations;
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: disableAnim ? Duration.zero : EvDurations.medium,
        curve: EvCurves.out,
      );
    });
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      logic.step(1, manual: true);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (widget.onOpenRail != null) {
        widget.onOpenRail!();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (widget.onMoveUp != null) {
        widget.onMoveUp!();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && evIsActivateKey(event)) {
      final group = logic.activeGroup;
      if (group != null) widget.onOpenGroup?.call(group);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _scrollPosition?.removeListener(_checkVisibility);
    logic.removeListener(_onLogicChanged);
    _ownedLogic?.dispose();
    _upController.dispose();
    _downController.dispose();
    _countdownController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final group = logic.activeGroup;
    if (group == null) return const SizedBox.shrink();

    final theme = EvTheme.of(context);
    final scale = EvScale.of(context);
    final isPaper = theme.isPaper;
    final title = featuredWallTitle(group.feature);
    final showFocusFrame =
        logic.focused && EvFocusModality.isKeyboardMode(context);

    final height = scale.isPhone
        ? scale.rem(15.0)
        : scale.isBig
            ? scale.vh(36).clamp(scale.rem(18.0), scale.rem(24.0))
            : scale.vh(40).clamp(scale.rem(18.0), scale.rem(25.0));

    return Padding(
      padding: EdgeInsets.only(bottom: scale.rem(1.0)),
      child: Semantics(
        button: true,
        focused: logic.focused,
        label: title,
        child: Focus(
          focusNode: widget.focusNode,
          onFocusChange: _handleFocusChange,
          onKeyEvent: _handleKey,
          child: MouseRegion(
            cursor: widget.onOpenGroup != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => logic.setHovered(true),
            onExit: (_) => logic.setHovered(false),
            child: GestureDetector(
              key: const Key('ev_featured_wall'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_swipedThisDrag) return;
                widget.onOpenGroup?.call(group);
              },
              onHorizontalDragStart: (_) {
                _dragAccumX = 0.0;
                _swipedThisDrag = false;
              },
              onHorizontalDragUpdate: (d) {
                _dragAccumX += d.delta.dx;
              },
              onHorizontalDragEnd: (_) {
                if (_dragAccumX.abs() >= 50.0) {
                  _swipedThisDrag = true;
                  logic.step(_dragAccumX < 0 ? 1 : -1, manual: true);
                }
                _dragAccumX = 0.0;
              },
              child: SizedBox(
                width: double.infinity,
                height: height,
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth > 0
                        ? constraints.maxWidth
                        : scale.size.width;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_portraitPosters.isNotEmpty)
                          IgnorePointer(
                            child: AnimatedSwitcher(
                              duration: EvDurations.stage,
                              switchInCurve: EvCurves.out,
                              switchOutCurve: EvCurves.soft,
                              child: _buildPosterWall(
                                key: ValueKey<HomeFeature>(group.feature),
                                theme: theme,
                                scale: scale,
                                wallW: w,
                                wallH: height,
                                feature: group.feature,
                              ),
                            ),
                          ),
                        IgnorePointer(child: _buildScrim(theme, scale)),
                        Positioned(
                          left: scale.gutter,
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AnimatedSwitcher(
                                duration: EvDurations.medium,
                                switchInCurve: EvCurves.out,
                                switchOutCurve: EvCurves.soft,
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                  opacity: anim,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.08),
                                      end: Offset.zero,
                                    ).animate(anim),
                                    child: child,
                                  ),
                                ),
                                child: _buildGroupInfo(
                                  key: ValueKey<HomeFeature>(group.feature),
                                  theme: theme,
                                  scale: scale,
                                  feature: group.feature,
                                  title: title,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (logic.groups.length > 1)
                          Positioned(
                            right: scale.gutter,
                            top: 0,
                            bottom: 0,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _buildNextButton(
                                theme: theme,
                                scale: scale,
                                highlighted: _nextHovered || showFocusFrame,
                              ),
                            ),
                          ),
                        if (showFocusFrame)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: scale.rem(0.375),
                                  horizontal: math.max(
                                    0.0,
                                    scale.gutter - scale.rem(1.5),
                                  ),
                                ),
                                child: DecoratedBox(
                                  key: const Key('ev_featured_wall_focus_frame'),
                                  decoration: BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(scale.rem(1.25)),
                                    border: Border.all(
                                      color: isPaper
                                          ? const Color(0xFF141413)
                                          : const Color(0xFFF5F5F7),
                                      width: 3.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScrim(EvTheme theme, EvScale scale) {
    final bg = theme.bg;
    final leftStops = scale.isPhone
        ? const [0.0, 0.30, 0.46, 0.62]
        : const [0.0, 0.17, 0.29, 0.42];
    final rightStops = scale.isPhone ? const [0.0, 0.22] : const [0.0, 0.16];
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              stops: leftStops,
              colors: [
                bg,
                bg.withValues(alpha: scale.isPhone ? 0.94 : 0.96),
                bg.withValues(alpha: scale.isPhone ? 0.50 : 0.60),
                bg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              stops: rightStops,
              colors: [
                bg.withValues(alpha: 0.85),
                bg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGroupInfo({
    Key? key,
    required EvTheme theme,
    required EvScale scale,
    required HomeFeature feature,
    required String title,
  }) {
    final iconBoxH = scale.rem(scale.isPhone ? 2.25 : 3.0);
    final gap = scale.rem(scale.isPhone ? 0.5 : 0.875);
    final titleSize = scale.isPhone ? scale.font(1.0625) : scale.font(1.5);
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: iconBoxH,
          child: Align(
            alignment: Alignment.centerLeft,
            child: _buildGroupIcon(theme, scale, feature, iconBoxH),
          ),
        ),
        SizedBox(height: gap),
        Text(
          title,
          key: const Key('ev_featured_wall_title'),
          maxLines: 1,
          softWrap: false,
          style: theme.bodyStyle(
            titleSize,
            fontWeight: FontWeight.w700,
            color: theme.ink,
          ),
        ),
      ],
    );
  }

  Widget _buildGroupIcon(
    EvTheme theme,
    EvScale scale,
    HomeFeature feature,
    double size,
  ) {
    final onDark = !theme.isPaper;
    return switch (feature) {
      HomeFeature.topUnwatched => EvIcon(EvIcons.star, size: size, color: theme.ink),
      HomeFeature.uhdDolbyVision => EvSpecBadge(
        badge: MediaSpecBadge.dolbyVision,
        onDark: onDark,
        scaleFactor: scale.isPhone ? 1.33 : 1.78,
      ),
      HomeFeature.shortHighRated => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CrescentMoonPainter(color: theme.ink),
        ),
      ),
      HomeFeature.foreignOriginal => EvIcon(EvIcons.lang, size: size, color: theme.ink),
      HomeFeature.dolbyAtmos => EvSpecBadge(
        badge: MediaSpecBadge.dolbyAtmos,
        onDark: onDark,
        scaleFactor: scale.isPhone ? 1.11 : 1.44,
      ),
      HomeFeature.longSavedUnwatched => EvIcon(EvIcons.hourglass, size: size, color: theme.ink),
    };
  }

  Widget _buildNextButton({
    required EvTheme theme,
    required EvScale scale,
    required bool highlighted,
  }) {
    final isPaper = theme.isPaper;
    final btnSize = scale.rem(scale.isPhone ? 2.75 : 3.75);
    final arrowSize = scale.rem(scale.isPhone ? 1.25 : 1.5);
    final bg = highlighted
        ? (isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7))
        : (isPaper ? const Color(0xFFFAF9F5) : theme.bg.withValues(alpha: 0.62));
    final fg = highlighted
        ? (isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF101014))
        : (isPaper ? const Color(0xFF141413) : theme.ink);

    Widget buttonBody = AnimatedContainer(
      duration: EvDurations.normal,
      curve: EvCurves.out,
      width: btnSize,
      height: btnSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        border: Border.all(
          color: isPaper ? const Color(0xFF141413) : theme.line,
          width: isPaper ? 1.5 : 1.0,
        ),
        boxShadow: isPaper
            ? null
            : [
                BoxShadow(
                  offset: Offset(0, scale.rem(0.5)),
                  blurRadius: scale.rem(1.5),
                  color: const Color.fromRGBO(0, 0, 0, 0.25),
                ),
              ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (logic.showCountdownRing)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _countdownController,
                builder: (_, _) => CustomPaint(
                  key: const Key('ev_featured_wall_countdown'),
                  painter: _CountdownRingPainter(
                    progress: _countdownController.value,
                    color: fg,
                    strokeWidth: scale.isBig ? 3.0 : 2.0,
                  ),
                ),
              ),
            ),
          EvIcon(EvIcons.right, size: arrowSize, color: fg),
        ],
      ),
    );

    if (!isPaper && theme.glassBlur) {
      buttonBody = ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: buttonBody,
        ),
      );
    }

    return Semantics(
      button: true,
      label: '下一组',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _nextHovered = true),
        onExit: (_) => setState(() => _nextHovered = false),
        child: GestureDetector(
          key: const Key('ev_featured_wall_next'),
          behavior: HitTestBehavior.opaque,
          onTap: () => logic.step(1, manual: true),
          child: AnimatedScale(
            scale: _nextHovered ? 1.06 : 1.0,
            duration: EvDurations.normal,
            curve: EvCurves.spring,
            child: buttonBody,
          ),
        ),
      ),
    );
  }

  Widget _buildPosterWall({
    Key? key,
    required EvTheme theme,
    required EvScale scale,
    required double wallW,
    required double wallH,
    required HomeFeature feature,
  }) {
    final posters = _portraitPosters;
    final colCount = scale.isPhone ? 7 : (scale.isBig ? 15 : 13);
    final gap = scale.rem(scale.isPhone ? 0.5 : 0.75);
    final planeW = wallW * 1.12;
    final colW = math.max(44.0, (planeW - gap * (colCount - 1)) / colCount);
    final posterH = colW * 1.5;
    final planeH = math.max(wallH * 2.8, posterH * 3.0);
    final postersPerCol = math.max(
      _postersPerColumn,
      (planeH / (posterH + gap)).ceil() + 1,
    );
    final halfCycleH = postersPerCol * (posterH + gap);
    final r = BorderRadius.circular(
      scale.rem(scale.isPhone || theme.isPaper ? 0.375 : 0.5),
    );
    final shadow = theme.isPaper
        ? [
            BoxShadow(
              offset: Offset(0, scale.rem(0.375)),
              blurRadius: scale.rem(1.0),
              color: const Color.fromRGBO(20, 20, 19, 0.18),
            ),
          ]
        : [
            BoxShadow(
              offset: Offset(0, scale.rem(0.75)),
              blurRadius: scale.rem(1.75),
              color: const Color.fromRGBO(0, 0, 0, 0.45),
            ),
          ];

    final highlighted = logic.hovered || logic.focused;

    return ShaderMask(
      key: key,
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.08, 0.92, 1.0],
        colors: [
          Color(0x00000000),
          Color(0xFF000000),
          Color(0xFF000000),
          Color(0x00000000),
        ],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: ClipRect(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: highlighted ? 1.0 : 0.0),
          duration: EvDurations.ambient,
          curve: EvCurves.out,
          builder: (_, t, child) {
            final s = 1.0 + 0.04 * t;
            final m = Matrix4.identity()
              ..setEntry(3, 2, 0.0009)
              ..rotateX((16.0 - 6.0 * t) * math.pi / 180.0)
              ..rotateY((-20.0 + 7.0 * t) * math.pi / 180.0)
              ..rotateZ((10.0 - 3.0 * t) * math.pi / 180.0)
              ..scaleByDouble(s, s, 1.0, 1.0);
            return OverflowBox(
              minWidth: planeW,
              maxWidth: planeW,
              minHeight: planeH,
              maxHeight: planeH,
              child: Transform(
                alignment: Alignment.center,
                transform: m,
                child: child,
              ),
            );
          },
          child: Row(
            key: Key('ev_featured_wall_grid_${feature.name}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var ci = 0; ci < colCount; ci++) ...[
                if (ci > 0) SizedBox(width: gap),
                _buildColumn(
                  ci: ci,
                  feature: feature,
                  colW: colW,
                  posterH: posterH,
                  gap: gap,
                  planeH: planeH,
                  postersPerCol: postersPerCol,
                  halfCycleH: halfCycleH,
                  posters: posters,
                  radius: r,
                  shadow: shadow,
                  cardBg: theme.cardBg,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildColumn({
    required int ci,
    required HomeFeature feature,
    required double colW,
    required double posterH,
    required double gap,
    required double planeH,
    required int postersPerCol,
    required double halfCycleH,
    required List<ArtworkRef> posters,
    required BorderRadius radius,
    required List<BoxShadow> shadow,
    required Color cardBg,
  }) {
    final downward = ci.isOdd;
    final ctrl = downward ? _downController : _upController;
    final phaseOffset = ((ci * 7.3) % 60.0) / 60.0;
    final base = EvFeaturedWall.postersForColumn(posters, ci, postersPerCol);
    final doubled = [...base, ...base];
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final decodeW = (colW * dpr).round().clamp(120, 480);

    final col = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < doubled.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          Container(
            width: colW,
            height: posterH,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: shadow,
              color: cardBg,
            ),
            child: Image(
              key: ValueKey<String>(
                'ev_fw_${feature.name}_${ci}_${i}_${doubled[i].cacheKey}',
              ),
              image: (doubled[i].image is! MemoryImage &&
                      (doubled[i].width == null || doubled[i].width! > decodeW))
                  ? ResizeImage.resizeIfNeeded(decodeW, null, doubled[i].image)
                  : doubled[i].image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, _, _) => ColoredBox(color: cardBg),
            ),
          ),
        ],
      ],
    );

    return SizedBox(
      width: colW,
      height: planeH,
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minWidth: colW,
        maxWidth: colW,
        minHeight: 0,
        maxHeight: double.infinity,
        child: AnimatedBuilder(
          animation: ctrl,
          child: col,
          builder: (_, child) {
            final t = (ctrl.value + phaseOffset) % 1.0;
            return Transform.translate(
              key: Key('ev_featured_col_${feature.name}_$ci'),
              offset: Offset(
                0,
                downward ? -halfCycleH * (1.0 - t) : -halfCycleH * t,
              ),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0) return;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    if (radius <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * p,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_CountdownRingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

class _CrescentMoonPainter extends CustomPainter {
  const _CrescentMoonPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final path = Path();
    // Matches proto.js moon: outer arc center (12,12) r=8.5 from 45° to 315°,
    // inner cutout arc center (22,12) r=7.21 from 123.7° to 236.3°.
    path.addArc(
      Rect.fromCircle(center: Offset(12 * s, 12 * s), radius: 8.5 * s),
      45 * math.pi / 180,
      270 * math.pi / 180,
    );
    path.addArc(
      Rect.fromCircle(center: Offset(22 * s, 12 * s), radius: 7.21 * s),
      123.7 * math.pi / 180,
      112.6 * math.pi / 180,
    );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CrescentMoonPainter old) => old.color != color;
}
