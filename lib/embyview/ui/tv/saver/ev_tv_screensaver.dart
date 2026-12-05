import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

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

/// Full-screen TV backdrop screensaver showing backdrop, title logo, and time.
class EvTvScreensaver extends StatefulWidget {
  const EvTvScreensaver({super.key, required this.onWake, this.feed, this.data, this.clock = DateTime.now, this.cycleDuration = EvDurations.heroCycle});

  final VoidCallback onWake;
  final EvTvSaverFeed? feed;
  final EmbyViewData? data;
  final DateTime Function() clock;
  final Duration cycleDuration;

  @override
  State<EvTvScreensaver> createState() => _EvTvScreensaverState();
}

class _EvTvScreensaverState extends State<EvTvScreensaver> with SingleTickerProviderStateMixin {
  late final AnimationController _kenBurns = AnimationController(vsync: this, duration: EvDurations.kenBurns);
  final FocusNode _focusNode = FocusNode(debugLabel: 'ev_tv_screensaver');
  EvTvSaverFeed? _ownedFeed;
  List<EvTvSaverSlide> _slides = const [];
  int _index = 0;
  late DateTime _now = widget.clock();
  Timer? _clockTimer, _cycleTimer;
  bool _fetchedFallback = false;

  EvTvSaverFeed? get _activeFeed => widget.feed ?? _ownedFeed;

  @override
  void initState() {
    super.initState();
    _kenBurns.repeat(reverse: true);
    widget.feed?.addListener(_syncFromFeed);
    _syncFromFeed();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = widget.clock();
      if (mounted && (next.minute != _now.minute || next.hour != _now.hour)) setState(() => _now = next);
    });
    _restartCycleTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_slides.isEmpty && !_fetchedFallback) {
      final data = widget.data ?? EvTvScope.maybeOf(context)?.services.data;
      if (data != null) { _fetchedFallback = true; unawaited(_loadFallbackSlides(data)); }
    }
  }

  @override
  void didUpdateWidget(EvTvScreensaver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.feed, widget.feed)) {
      oldWidget.feed?.removeListener(_syncFromFeed);
      widget.feed?.addListener(_syncFromFeed);
      _syncFromFeed();
    }
    if (oldWidget.cycleDuration != widget.cycleDuration) _restartCycleTimer();
  }

  void _syncFromFeed() {
    final next = _activeFeed?.slides ?? const <EvTvSaverSlide>[];
    if (!mounted) { _slides = next; return; }
    setState(() { _slides = next; if (_slides.isEmpty || _index >= _slides.length) _index = 0; });
  }

  Future<void> _loadFallbackSlides(EmbyViewData data) async {
    try {
      final home = await data.home(seriesSort: ShelfSort.added);
      if (!mounted || (widget.feed?.slides.isNotEmpty ?? false)) return;
      (_ownedFeed ??= EvTvSaverFeed()..addListener(_syncFromFeed)).updateFromHome(home);
    } catch (_) {}
  }

  void _restartCycleTimer() {
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(widget.cycleDuration, (_) {
      if (mounted && _slides.length > 1) setState(() => _index = (_index + 1) % _slides.length);
    });
  }

  String _formatTime(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    widget.feed?.removeListener(_syncFromFeed);
    _ownedFeed?..removeListener(_syncFromFeed)..dispose();
    _clockTimer?.cancel(); _cycleTimer?.cancel(); _kenBurns.dispose(); _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final slide = _slides.isNotEmpty ? _slides[_index % _slides.length] : null;
    const white = Color(0xFFFFFFFF);
    const titleShadow = [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.50))];

    return Focus(
      focusNode: _focusNode, autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent || e is KeyRepeatEvent) { widget.onWake(); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: widget.onWake,
        child: ColoredBox(
          key: const Key('ev_tv_screensaver'), color: const Color(0xFF09090B),
          child: Stack(fit: StackFit.expand, children: [
            if (slide != null)
              Positioned.fill(
                child: AnimatedSwitcher(
                  key: const Key('ev_tv_screensaver_switcher'),
                  duration: EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
                  child: Stack(
                    key: ValueKey('ev_tv_saver_slide_${slide.itemId}'),
                    fit: StackFit.expand,
                    children: [
                      AnimatedBuilder(
                        animation: _kenBurns,
                        builder: (_, child) {
                          final t = Curves.easeInOut.transform(_kenBurns.value);
                          return Transform.scale(scale: 1.04 + 0.08 * t, child: FractionalTranslation(translation: Offset(-0.015 + 0.03 * t, 0), child: child));
                        },
                        child: RepaintBoundary(
                          child: SizedBox.expand(
                            child: EvTvArtwork(plan: slide.backdropPlan, designWidth: 1920, overrideFit: BoxFit.cover, showFallbackTitle: false, deferDuringFastScroll: false),
                          ),
                        ),
                      ),
                      const IgnorePointer(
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
                      ),
                      Positioned(
                        key: const Key('ev_tv_screensaver_caption'), left: scale.safeHorizontal, bottom: scale.dp(80),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: scale.dp(960)),
                          child: slide.logo != null
                              ? Stack(
                                  alignment: Alignment.bottomLeft,
                                  children: [
                                    ExcludeSemantics(
                                      child: IgnorePointer(
                                        child: Transform.translate(
                                          offset: const Offset(0, 2),
                                          child: ImageFiltered(
                                            imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                                            child: ColorFiltered(
                                              colorFilter: const ColorFilter.mode(Color.fromRGBO(0, 0, 0, 0.50), BlendMode.srcIn),
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(maxWidth: scale.dp(450), maxHeight: scale.dp(120)),
                                                child: Image(image: slide.logo!.image, fit: BoxFit.contain, alignment: Alignment.bottomLeft, filterQuality: FilterQuality.low, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    EvTvLogoOrTitle(
                                      key: ValueKey('ev_tv_saver_logo_${slide.itemId}'),
                                      logo: slide.logo, title: slide.title, logoKey: const Key('ev_tv_screensaver_logo'),
                                      maxWidthDu: 450, maxHeightDu: 120, maxLines: 1, paperShadow: false,
                                      titleStyle: theme.displayStyle(scale.displayFont(46), color: white).copyWith(shadows: titleShadow),
                                    ),
                                  ],
                                )
                              : EvTvLogoOrTitle(
                                  key: ValueKey('ev_tv_saver_logo_${slide.itemId}'),
                                  logo: null, title: slide.title, logoKey: const Key('ev_tv_screensaver_logo'),
                                  maxWidthDu: 450, maxHeightDu: 120, maxLines: 1, paperShadow: false,
                                  titleStyle: theme.displayStyle(scale.displayFont(46), color: white).copyWith(shadows: titleShadow),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              key: const Key('ev_tv_screensaver_clock'), right: scale.safeHorizontal, top: scale.dp(66),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: IgnorePointer(
                        child: FractionalTranslation(
                          translation: const Offset(-0.15, 0.0),
                          child: Transform.scale(scaleX: 1.9, scaleY: 2.2, child: _kClockVignette),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    _formatTime(_now),
                    style: theme.displayStyle(scale.displayFont(132), color: white, height: 1.0).copyWith(
                      fontWeight: FontWeight.w200,
                      letterSpacing: -scale.dp(2),
                      fontFeatures: const [FontFeature.tabularFigures()],
                      shadows: _kClockShadow,
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
