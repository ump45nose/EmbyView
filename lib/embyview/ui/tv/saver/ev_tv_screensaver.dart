import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Full-screen opaque `#09090B` TV backdrop screensaver aligned with `tv4` (`proto.js:3592-3625`).
class EvTvScreensaver extends StatefulWidget {
  const EvTvScreensaver({
    super.key,
    required this.onWake,
    this.logic,
    this.services,
    this.feed,
    this.clock = DateTime.now,
    this.cycleDuration = EvDurations.heroCycle,
  });

  final VoidCallback onWake;
  final ShellSaverLogic? logic;
  final EmbyViewServices? services;
  final EvTvSaverFeed? feed;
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
  ShellSaverLogic? _ownedLogic;
  EmbyViewServices? _boundServices;
  String? _boundSessionId;
  List<ShellSaverSlide> _feedSlides = const [];
  int _feedIndex = 0;
  late DateTime _now = widget.clock();
  Timer? _clockTimer, _cycleTimer;
  bool _motionDisabled = false;
  bool _waking = false;

  ShellSaverLogic? get _activeLogic => widget.logic ?? _ownedLogic;

  static ShellSaverSlide _fromFeedSlide(EvTvSaverSlide s) => ShellSaverSlide(
    itemId: s.itemId,
    title: s.title,
    backdropPlan: s.backdropPlan,
    logo: s.logo,
    backdrop: s.backdrop,
    year: s.year,
    caption: s.caption,
  );

  @override
  void initState() {
    super.initState();
    _kenBurns.repeat(reverse: true);
    widget.feed?.addListener(_syncFromFeed);
    _syncFromFeed();
    if (widget.logic != null && widget.logic!.state.slides.isEmpty) {
      unawaited(widget.logic!.load());
    }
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

  void _syncOwnedLogic(BuildContext context) {
    if (widget.logic != null) {
      _ownedLogic?.dispose();
      _ownedLogic = null;
      _boundServices = null;
      _boundSessionId = null;
      return;
    }
    final services = widget.services ?? EvTvScope.maybeOf(context)?.services;
    if (services == null) {
      _ownedLogic?.dispose();
      _ownedLogic = null;
      _boundServices = null;
      _boundSessionId = null;
      return;
    }
    if (_ownedLogic == null ||
        !identical(_boundServices, services) ||
        _boundSessionId != services.sessionId) {
      _ownedLogic?.dispose();
      _boundServices = services;
      _boundSessionId = services.sessionId;
      _ownedLogic = ShellSaverLogic(services: services);
      if (widget.feed == null || widget.feed!.slides.isEmpty) {
        unawaited(_ownedLogic!.load());
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable != _motionDisabled) {
      _motionDisabled = disable;
      disable ? _kenBurns.stop() : _kenBurns.repeat(reverse: true);
    }
    _syncOwnedLogic(context);
  }

  @override
  void didUpdateWidget(EvTvScreensaver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.feed, widget.feed)) {
      oldWidget.feed?.removeListener(_syncFromFeed);
      widget.feed?.addListener(_syncFromFeed);
      _syncFromFeed();
    }
    if (!identical(oldWidget.logic, widget.logic) ||
        !identical(oldWidget.services, widget.services) ||
        oldWidget.services?.sessionId != widget.services?.sessionId) {
      _syncOwnedLogic(context);
      if (widget.logic != null && widget.logic!.state.slides.isEmpty) {
        unawaited(widget.logic!.load());
      }
    }
    if (oldWidget.cycleDuration != widget.cycleDuration) _restartCycleTimer();
  }

  void _syncFromFeed() {
    final raw = widget.feed?.slides ?? const <EvTvSaverSlide>[];
    final capped = raw.length > _maxSlides ? raw.sublist(0, _maxSlides) : raw;
    final next = [for (final s in capped) _fromFeedSlide(s)];
    if (!mounted) {
      _feedSlides = next;
      return;
    }
    setState(() {
      _feedSlides = next;
      if (_feedSlides.isEmpty || _feedIndex >= _feedSlides.length) _feedIndex = 0;
    });
  }

  void _restartCycleTimer() {
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(widget.cycleDuration, (_) {
      if (!mounted) return;
      if (_feedSlides.length > 1) {
        setState(() => _feedIndex = (_feedIndex + 1) % _feedSlides.length);
      } else {
        _activeLogic?.advance();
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

  @override
  void dispose() {
    widget.feed?.removeListener(_syncFromFeed);
    _ownedLogic?.dispose();
    _ownedLogic = null;
    _clockTimer?.cancel();
    _cycleTimer?.cancel();
    _kenBurns.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logic = _activeLogic;
    if (logic != null && widget.feed == null) {
      return ListenableBuilder(
        listenable: logic,
        builder: (context, _) => _buildView(context, logic.state.current),
      );
    }
    if (logic != null) {
      return ListenableBuilder(
        listenable: logic,
        builder: (context, _) {
          final slide = _feedSlides.isNotEmpty
              ? _feedSlides[_feedIndex % _feedSlides.length]
              : logic.state.current;
          return _buildView(context, slide);
        },
      );
    }
    final slide = _feedSlides.isNotEmpty ? _feedSlides[_feedIndex % _feedSlides.length] : null;
    return _buildView(context, slide);
  }

  Widget _buildView(BuildContext context, ShellSaverSlide? slide) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);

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
                                  slide.displayCaption,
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
