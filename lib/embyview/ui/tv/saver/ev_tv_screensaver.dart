import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-screen opaque `#09090B` TV backdrop screensaver aligned with `tv4` (`proto.js:3592-3625`).
class EvTvScreensaver extends StatefulWidget {
  const EvTvScreensaver({
    super.key,
    required this.onWake,
    this.feed,
    this.data,
    this.services,
    this.clock = DateTime.now,
    this.cycleDuration = EvDurations.heroCycle,
  });

  final VoidCallback onWake;
  final EvTvSaverFeed? feed;
  final EmbyViewData? data;
  final EmbyViewServices? services;
  final DateTime Function() clock;
  final Duration cycleDuration;

  @override
  State<EvTvScreensaver> createState() => _EvTvScreensaverState();
}

class _EvTvScreensaverState extends State<EvTvScreensaver> with SingleTickerProviderStateMixin {
  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static const _maxSlides = 24;
  static const _white = Color(0xFFFFFFFF);
  static const _clockShadow = [Shadow(offset: Offset(0, 3), blurRadius: 14, color: Color.fromRGBO(0, 0, 0, 0.52))];
  static const _capShadow = [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.62))];

  late final AnimationController _kenBurns = AnimationController(vsync: this, duration: EvDurations.kenBurns);
  final FocusNode _focusNode = FocusNode(debugLabel: 'ev_tv_screensaver');
  EvTvSaverFeed? _ownedFeed;
  List<EvTvSaverSlide> _slides = const [];
  int _index = 0;
  late DateTime _now = widget.clock();
  Timer? _clockTimer, _cycleTimer;
  bool _fetchedFallback = false;
  bool _motionDisabled = false;
  bool _waking = false;

  EvTvSaverFeed? get _activeFeed => widget.feed ?? _ownedFeed;

  @override
  void initState() {
    super.initState();
    _kenBurns.repeat(reverse: true);
    widget.feed?.addListener(_syncFromFeed);
    _syncFromFeed();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = widget.clock();
      if (mounted && (next.minute != _now.minute || next.hour != _now.hour || next.day != _now.day)) {
        setState(() => _now = next);
      }
    });
    _restartCycleTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_waking && _focusNode.canRequestFocus && !_focusNode.hasFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable != _motionDisabled) {
      _motionDisabled = disable;
      disable ? _kenBurns.stop() : _kenBurns.repeat(reverse: true);
    }
    if (_slides.isEmpty && !_fetchedFallback) {
      final data = widget.data ?? widget.services?.data ?? EvTvScope.maybeOf(context)?.services.data;
      if (data != null) {
        _fetchedFallback = true;
        unawaited(_loadFallbackSlides(data));
      }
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
    final raw = _activeFeed?.slides ?? const <EvTvSaverSlide>[];
    final next = raw.length > _maxSlides ? raw.sublist(0, _maxSlides) : raw;
    if (!mounted) {
      _slides = next;
      return;
    }
    setState(() {
      _slides = next;
      if (_slides.isEmpty || _index >= _slides.length) _index = 0;
    });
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
      if (mounted && _slides.length > 1) {
        setState(() => _index = (_index + 1) % _slides.length);
      }
    });
  }

  void _triggerWake() {
    if (_waking) return;
    _waking = true;
    widget.onWake();
  }

  String _formatTime(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _formatDate(DateTime t) => '${t.month} 月 ${t.day} 日 ${_weekdays[(t.weekday - 1).clamp(0, 6)]}';

  String _captionFor(EvTvSaverSlide s) =>
      s.caption?.trim().isNotEmpty == true ? s.caption!.trim() : (s.year != null ? '${s.title} · ${s.year}' : s.title);

  @override
  void dispose() {
    widget.feed?.removeListener(_syncFromFeed);
    _ownedFeed
      ?..removeListener(_syncFromFeed)
      ..dispose();
    _clockTimer?.cancel();
    _cycleTimer?.cancel();
    _kenBurns.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final slide = _slides.isNotEmpty ? _slides[_index % _slides.length] : null;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent || e is KeyRepeatEvent) {
          _triggerWake();
          return KeyEventResult.handled;
        }
        if (e is KeyUpEvent) return KeyEventResult.handled;
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _triggerWake,
        child: ColoredBox(
          key: const Key('ev_tv_screensaver'),
          color: const Color(0xFF09090B),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (slide != null)
                Positioned.fill(
                  child: AnimatedSwitcher(
                    key: const Key('ev_tv_screensaver_switcher'),
                    duration: _motionDisabled ? Duration.zero : EvDurations.crossfade,
                    switchInCurve: EvCurves.soft,
                    switchOutCurve: EvCurves.soft,
                    child: Stack(
                      key: ValueKey('ev_tv_saver_slide_${slide.itemId}'),
                      fit: StackFit.expand,
                      children: [
                        AnimatedBuilder(
                          animation: _kenBurns,
                          builder: (_, child) {
                            final t = _motionDisabled ? 0.0 : Curves.easeInOut.transform(_kenBurns.value);
                            return Transform.scale(
                              scale: 1.04 + 0.08 * t,
                              child: FractionalTranslation(translation: Offset(-0.015 + 0.03 * t, 0), child: child),
                            );
                          },
                          child: RepaintBoundary(
                            child: SizedBox.expand(
                              child: EvTvArtwork(
                                plan: slide.backdropPlan,
                                designWidth: 1920,
                                overrideFit: BoxFit.cover,
                                showFallbackTitle: false,
                                deferDuringFastScroll: false,
                              ),
                            ),
                          ),
                        ),
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                stops: [0.0, 0.44],
                                colors: [Color.fromRGBO(0, 0, 0, 0.64), Color.fromRGBO(0, 0, 0, 0.0)],
                              ),
                            ),
                          ),
                        ),
                        const IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.0, 0.34],
                                colors: [Color.fromRGBO(0, 0, 0, 0.44), Color.fromRGBO(0, 0, 0, 0.0)],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          key: const Key('ev_tv_screensaver_caption'),
                          left: scale.safeHorizontal,
                          bottom: scale.dp(80),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: scale.dp(1060)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                EvTvLogoOrTitle(
                                  key: ValueKey('ev_tv_saver_logo_${slide.itemId}'),
                                  logo: slide.logo,
                                  title: slide.title,
                                  logoKey: const Key('ev_tv_screensaver_logo'),
                                  titleKey: const Key('ev_tv_screensaver_title'),
                                  maxWidthDu: 480,
                                  maxHeightDu: 130,
                                  maxLines: 1,
                                  paperShadow: false,
                                  titleStyle: theme
                                      .displayStyle(scale.display(60), color: _white, height: 1.12)
                                      .copyWith(shadows: _capShadow),
                                ),
                                SizedBox(height: scale.dp(16)),
                                Text(
                                  _captionFor(slide),
                                  key: const Key('ev_tv_screensaver_subtitle'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme
                                      .bodyStyle(scale.type.body, color: _white.withValues(alpha: 0.88))
                                      .copyWith(shadows: _capShadow),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        stops: [0.0, 0.40],
                        colors: [Color.fromRGBO(0, 0, 0, 0.58), Color.fromRGBO(0, 0, 0, 0.0)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: scale.safeHorizontal,
                  bottom: scale.dp(80),
                  child: Text(
                    'EmbyView',
                    key: const Key('ev_tv_screensaver_brand'),
                    style: theme
                        .displayStyle(scale.display(56), color: _white.withValues(alpha: 0.86))
                        .copyWith(shadows: _capShadow),
                  ),
                ),
              ],
              Positioned(
                key: const Key('ev_tv_screensaver_clock'),
                right: scale.safeHorizontal,
                top: scale.dp(66),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatTime(_now),
                      style: theme
                          .displayStyle(scale.display(112), color: _white, height: 1.0)
                          .copyWith(
                            fontWeight: FontWeight.w200,
                            letterSpacing: -scale.dp(2),
                            fontFeatures: const [FontFeature.tabularFigures()],
                            shadows: _clockShadow,
                          ),
                    ),
                    SizedBox(height: scale.dp(10)),
                    Text(
                      _formatDate(_now),
                      style: theme
                          .bodyStyle(scale.type.label, color: _white.withValues(alpha: 0.84))
                          .copyWith(shadows: _clockShadow),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
