import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';
import 'package:moonfin/embyview/ui/shelf/ev_artwork.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Visual presentation modes for the screensaver:
/// - [backdropWithLogo]: full-bleed backdrop + ClearLogo at bottom-left + clock.
/// - [backdropTitleOnly]: full-bleed backdrop + serif/display title at bottom-left + clock.
/// - [clockOnly]: no backdrop available — solid dark `#09090B` canvas + clock only.
enum EvScreensaverMode { backdropWithLogo, backdropTitleOnly, clockOnly }

/// Resolves which of the three screensaver visual states to display for [slide].
EvScreensaverMode resolveEvScreensaverMode(
  ShellSaverSlide? slide, {
  bool logoFailed = false,
}) {
  if (slide == null || slide.backdropPlan.layers.isEmpty) {
    return EvScreensaverMode.clockOnly;
  }
  if (slide.logo != null && !logoFailed) {
    return EvScreensaverMode.backdropWithLogo;
  }
  return EvScreensaverMode.backdropTitleOnly;
}

const _kWhite = Color(0xFFFFFFFF);
const _kClockShadow = [Shadow(offset: Offset(0, 3), blurRadius: 14, color: Color.fromRGBO(0, 0, 0, 0.52))];
const _kClockVignette = FittedBox(
  fit: BoxFit.fill,
  child: SizedBox.square(
    dimension: 100,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.24, 0.0),
          radius: 0.70,
          colors: [Color.fromRGBO(0, 0, 0, 0.42), Color.fromRGBO(0, 0, 0, 0.0)],
          stops: [0.0, 0.70],
        ),
      ),
    ),
  ),
);
const _kTitleShadow = [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.50))];
const _kLogoSpotShadow = IgnorePointer(
  child: DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(-0.76, 0.84),
        radius: 0.72,
        colors: [Color.fromRGBO(0, 0, 0, 0.42), Color.fromRGBO(0, 0, 0, 0.0)],
        stops: [0.0, 1.0],
      ),
    ),
  ),
);

/// Pure presentation layer for the screensaver, rendering the three visual states
/// ([EvScreensaverMode.backdropWithLogo], [EvScreensaverMode.backdropTitleOnly],
/// and [EvScreensaverMode.clockOnly]) across desktop/big-screen and Cinema/Paper.
class EvScreensaverSurface extends StatelessWidget {
  const EvScreensaverSurface({
    super.key,
    required this.slide,
    required this.now,
    this.kenBurns,
    this.motionDisabled = false,
  });

  final ShellSaverSlide? slide;
  final DateTime now;
  final Animation<double>? kenBurns;
  final bool motionDisabled;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final mode = resolveEvScreensaverMode(slide);
    final activeSlide = mode == EvScreensaverMode.clockOnly ? null : slide;
    final captionMaxWidth = math.max(
      0.0,
      math.min(scale.vw(58), scale.rem(60)),
    );

    Widget titleOf(ShellSaverSlide s) => Text(
      s.title,
      key: const Key('ev_screensaver_title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme
          .displayStyle(scale.font(2.5), color: _kWhite, height: 1.12)
          .copyWith(shadows: _kTitleShadow),
    );

    Widget buildBackdrop(ShellSaverSlide s) {
      final artwork = RepaintBoundary(
        child: SizedBox.expand(
          child: EvArtwork(
            plan: s.backdropPlan,
            overrideFit: BoxFit.cover,
            animateFade: false,
            showFallbackTitle: false,
          ),
        ),
      );
      if (kenBurns == null || motionDisabled) return artwork;
      return AnimatedBuilder(
        animation: kenBurns!,
        builder: (_, child) {
          final t = Curves.easeInOut.transform(kenBurns!.value);
          return Transform.scale(
            scale: 1.04 + 0.08 * t,
            child: FractionalTranslation(
              translation: Offset(-0.015 + 0.03 * t, 0),
              child: child,
            ),
          );
        },
        child: artwork,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.none,
      child: ColoredBox(
        key: const Key('ev_screensaver'),
        color: const Color(0xFF09090B),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (activeSlide != null)
              Positioned.fill(
                child: AnimatedSwitcher(
                  key: const Key('ev_screensaver_switcher'),
                  duration: motionDisabled
                      ? Duration.zero
                      : EvDurations.crossfade,
                  switchInCurve: EvCurves.soft,
                  switchOutCurve: EvCurves.soft,
                  child: Stack(
                    key: ValueKey('ev_saver_slide_${activeSlide.itemId}'),
                    fit: StackFit.expand,
                    children: [
                      buildBackdrop(activeSlide),
                      _kLogoSpotShadow,
                      Positioned(
                        key: const Key('ev_screensaver_caption'),
                        left: scale.gutter,
                        bottom: scale.rem(4.0),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: captionMaxWidth),
                          child: mode == EvScreensaverMode.backdropWithLogo
                              ? ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: scale.rem(24.0),
                                    maxHeight: scale.rem(6.5),
                                  ),
                                  child: Stack(
                                    alignment: Alignment.bottomLeft,
                                    children: [
                                      if (EvTheme.blurEnabledOf(context))
                                        ExcludeSemantics(
                                          child: IgnorePointer(
                                            child: Transform.translate(
                                              offset: const Offset(0, 2),
                                              child: ImageFiltered(
                                                imageFilter: ui.ImageFilter.blur(
                                                  sigmaX: 6,
                                                  sigmaY: 6,
                                                ),
                                                child: ColorFiltered(
                                                  colorFilter:
                                                      const ColorFilter.mode(
                                                        Color.fromRGBO(
                                                          0,
                                                          0,
                                                          0,
                                                          0.50,
                                                        ),
                                                        BlendMode.srcIn,
                                                      ),
                                                  child: Image(
                                                    image:
                                                        activeSlide.logo!.image,
                                                    fit: BoxFit.contain,
                                                    alignment:
                                                        Alignment.bottomLeft,
                                                    filterQuality:
                                                        FilterQuality.low,
                                                    errorBuilder: (_, _, _) =>
                                                        const SizedBox.shrink(),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      Image(
                                        key: const Key('ev_screensaver_logo'),
                                        image: activeSlide.logo!.image,
                                        fit: BoxFit.contain,
                                        alignment: Alignment.bottomLeft,
                                        filterQuality: FilterQuality.medium,
                                        errorBuilder: (_, _, _) =>
                                            titleOf(activeSlide),
                                      ),
                                    ],
                                  ),
                                )
                              : titleOf(activeSlide),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              key: const Key('ev_screensaver_clock'),
              right: scale.gutter,
              top: scale.rem(3.5),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: IgnorePointer(
                        child: FractionalTranslation(
                          translation: const Offset(-0.15, 0.0),
                          child: Transform.scale(
                            scaleX: 1.9,
                            scaleY: 2.2,
                            child: _kClockVignette,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    time,
                    style: theme
                        .displayStyle(
                          scale.font(5.5),
                          color: _kWhite,
                          height: 1.0,
                        )
                        .copyWith(
                          fontWeight: FontWeight.w200,
                          letterSpacing: -scale.rem(0.12),
                          fontFeatures: const [FontFeature.tabularFigures()],
                          shadows: _kClockShadow,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EvScreensaverView extends StatefulWidget {
  const _EvScreensaverView({required this.logic, required this.clock, required this.cycleDuration});
  final ShellSaverLogic logic;
  final DateTime Function() clock;
  final Duration cycleDuration;
  @override
  State<_EvScreensaverView> createState() => _EvScreensaverViewState();
}

class _EvScreensaverViewState extends State<_EvScreensaverView> with SingleTickerProviderStateMixin {
  late final AnimationController _kenBurns = AnimationController(vsync: this, duration: EvDurations.kenBurns);
  late DateTime _now = widget.clock();
  Timer? _clockTimer, _cycleTimer;
  bool _motionDisabled = false;

  @override
  void initState() {
    super.initState();
    _kenBurns.repeat(reverse: true);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = widget.clock();
      if (mounted && (next.minute != _now.minute || next.hour != _now.hour)) setState(() => _now = next);
    });
    _restartCycle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable != _motionDisabled) { _motionDisabled = disable; disable ? _kenBurns.stop() : _kenBurns.repeat(reverse: true); }
  }

  @override
  void didUpdateWidget(_EvScreensaverView old) {
    super.didUpdateWidget(old);
    if (old.cycleDuration != widget.cycleDuration) _restartCycle();
  }

  void _restartCycle() {
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(widget.cycleDuration, (_) { if (mounted) widget.logic.advance(); });
  }

  @override
  void dispose() { _clockTimer?.cancel(); _cycleTimer?.cancel(); _kenBurns.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.logic,
    builder: (_, _) => EvScreensaverSurface(
      slide: widget.logic.state.current,
      now: _now,
      kenBurns: _kenBurns,
      motionDisabled: _motionDisabled,
    ),
  );
}

/// Top-level Mac screensaver host: reports mouse/key activity, syncs [IdleBlock.modal],
/// isolates slides per account, and consumes the first waking event cleanly.
class EvScreensaverHost extends StatefulWidget {
  const EvScreensaverHost({
    super.key, required this.services, required this.child, this.shell, this.immersion,
    this.modalBlocked = false, this.clock = DateTime.now, this.cycleDuration = EvDurations.heroCycle,
  });
  final EmbyViewServices services;
  final EvShellController? shell;
  final Immersion? immersion;
  final bool modalBlocked;
  final DateTime Function() clock;
  final Duration cycleDuration;
  final Widget child;
  @override
  State<EvScreensaverHost> createState() => _EvScreensaverHostState();
}

class _EvScreensaverHostState extends State<EvScreensaverHost> {
  late ShellSaverLogic _logic;
  bool _isCurrentRoute = true, _wasActive = false;
  FocusNode? _preSaverFocus;
  LogicalKeyboardKey? _swallowKeyUp;
  Offset? _lastHoverPos;

  bool get _modalBlocked => widget.modalBlocked || (widget.shell?.hasModalBlock ?? false) || (widget.shell?.shortcutsOpen ?? false) || (!_isCurrentRoute && !EvPlayer.isOpening);
  bool get _saverActive => _logic.state.active;

  @override
  void initState() {
    super.initState();
    widget.shell?..addListener(_syncModal)..modalBlockListenable.addListener(_syncModal);
    HardwareKeyboard.instance.addHandler(_onKey);
    _logic = _createLogic();
    _logic.addListener(_onLogicChanged);
    _syncModal();
    if (_logic.state.active) {
      _handleActivated();
    }
  }

  ShellSaverLogic _createLogic() => ShellSaverLogic(
    services: widget.services,
    cache: widget.shell?.homeCache,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cur = ModalRoute.of(context)?.isCurrent ?? true;
    if (cur != _isCurrentRoute) { _isCurrentRoute = cur; _syncModal(); }
  }

  @override
  void didUpdateWidget(EvScreensaverHost old) {
    super.didUpdateWidget(old);
    if (!identical(old.shell, widget.shell)) {
      old.shell?..removeListener(_syncModal)..modalBlockListenable.removeListener(_syncModal)..setScreensaverActive(false);
      widget.shell?..addListener(_syncModal)..modalBlockListenable.addListener(_syncModal)..setScreensaverActive(_saverActive)..onWakeScreensaver = _wake;
    }
    if (!identical(old.services, widget.services) ||
        old.services.sessionId != widget.services.sessionId ||
        !identical(old.shell?.homeCache, widget.shell?.homeCache)) {
      if (old.services.sessionId != widget.services.sessionId) {
        _preSaverFocus = null;
        _swallowKeyUp = null;
      }
      _logic.removeListener(_onLogicChanged);
      _logic.dispose();
      _wasActive = false;
      _logic = _createLogic();
      _logic.addListener(_onLogicChanged);
      _syncModal();
      if (_logic.state.active) {
        _handleActivated();
      } else {
        widget.shell?.setScreensaverActive(false);
      }
      return;
    }
    _syncModal();
  }

  void _syncModal() {
    _logic.setModalBlocked(_modalBlocked);
  }

  void _handleActivated() {
    _preSaverFocus = FocusManager.instance.primaryFocus;
    _wasActive = true;
    widget.shell?..setScreensaverActive(true)..onWakeScreensaver = _wake;
    unawaited(widget.immersion?.stopAll());
  }

  void _onLogicChanged() {
    if (!mounted) return;
    final active = _logic.state.active;
    if (active && !_wasActive) {
      _handleActivated();
      _rebuild();
    } else if (!active && _wasActive) {
      _wasActive = false;
      _preSaverFocus = null;
      _swallowKeyUp = null;
      widget.shell?.setScreensaverActive(false);
      _rebuild();
    }
  }

  void _rebuild() {
    if (!mounted) return;
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() {}); });
    } else {
      setState(() {});
    }
  }

  void _wake({bool notifyIdle = true, bool deferShellClear = false}) {
    if (!_saverActive) return;
    final restore = _preSaverFocus; _preSaverFocus = null; _wasActive = false;
    if (!deferShellClear) widget.shell?.setScreensaverActive(false);
    _logic.wake(notifyIdle: notifyIdle);
    _rebuild();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (deferShellClear && !_saverActive) widget.shell?.setScreensaverActive(false);
      if (restore != null && restore.context != null && restore.canRequestFocus) restore.requestFocus();
    });
  }

  bool _onKey(KeyEvent e) {
    if (!mounted || !_isCurrentRoute) return false;
    if (_swallowKeyUp != null && e is KeyUpEvent && e.logicalKey == _swallowKeyUp) { _swallowKeyUp = null; return true; }
    if (_saverActive) { if (e is KeyDownEvent || e is KeyRepeatEvent) { _swallowKeyUp = e.logicalKey; _wake(deferShellClear: true); } return true; }
    if (e is KeyDownEvent || e is KeyRepeatEvent) _logic.activity();
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.shell?..removeListener(_syncModal)..modalBlockListenable.removeListener(_syncModal)..setScreensaverActive(false);
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    super.dispose();
  }

  void _onPointer() => _saverActive ? _wake() : _logic.activity();

  void _onHover(PointerHoverEvent e) {
    final prev = _lastHoverPos; _lastHoverPos = e.position;
    if (prev == null || (e.position - prev).distanceSquared > 0) _onPointer();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: _saverActive ? HitTestBehavior.opaque : HitTestBehavior.translucent,
    onPointerDown: (_) => _onPointer(), onPointerMove: (_) => _onPointer(),
    onPointerHover: _onHover, onPointerSignal: (_) => _onPointer(),
    onPointerPanZoomStart: (_) => _onPointer(), onPointerPanZoomUpdate: (_) => _onPointer(),
    child: Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: _saverActive, child: IgnorePointer(ignoring: _saverActive, child: TickerMode(enabled: !_saverActive, child: widget.child))),
      if (_saverActive)
        Positioned.fill(
          key: const Key('ev_screensaver_overlay'),
          child: _EvScreensaverView(logic: _logic, clock: widget.clock, cycleDuration: widget.cycleDuration),
        ),
    ]),
  );
}
