import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../components/ev_delete_mark.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_primitives.dart';
import '../../theme/ev_theme.dart';
import 'phone_metrics.dart';
import 'phone_motion.dart';
import 'phone_tab_bar_cover.dart';

/// Linear stroke play triangle matching the stroke weight of other list icons
/// in both cinema and paper themes (unlike solid [EvIcons.play]).
const EvIconData phoneLinearPlayIcon = EvIconData(
  'play_outline',
  'B 7,4.6 19.6,12 7,19.4',
);

/// Resolves the vertical poster image for full-bleed phone hero/detail backdrops,
/// falling back to stage / backdrop / landscape when a poster is unavailable.
ImageProvider<Object>? resolvePhoneHeroPoster(
  MediaCard card, {
  required int physicalWidth,
}) =>
    resolveArtworkImage(card.art.poster, physicalWidth: physicalWidth) ??
    resolveArtworkImage(card.art.stage, physicalWidth: physicalWidth) ??
    (card.art.backdrops.isNotEmpty
        ? card.art.backdrops.first.imageForWidth(physicalWidth)
        : null) ??
    resolveArtworkImage(card.art.landscape, physicalWidth: physicalWidth);

/// Full-bleed vertical poster backdrop pinned behind phone home, zone, detail,
/// collection, and person screens:
/// - Covers the viewport (`BoxFit.cover`), slightly cropped horizontally,
///   aligned toward the top (`Alignment(0, -0.58)`) so portraits/faces stay visible.
/// - Slow Ken Burns (`EvDurations.kenBurns` 30s, scale 1.03→1.14 + gentle drift),
///   page-enter settle (`EvDurations.ambient`, scale 1.07→1 + brightness lift),
///   and 1.1s crossfade when the hero image swaps.
/// - Automatically stops its Ken Burns ticker when scrolled off-screen
///   (`scrollOffset > 220`), when [TickerMode] is disabled (route off-top),
///   when app is not resumed, or when system animations are disabled.
/// - Accepts [scrollOffsetListenable] so scroll updates repaint only the
///   backdrop without rebuilding the entire page.
class PhonePosterBackdrop extends StatefulWidget {
  const PhonePosterBackdrop({
    super.key,
    required this.image,
    this.scrollOffset = 0,
    this.scrollOffsetListenable,
    this.paperFadeStart = 0.28,
    this.paperFadeEnd = 0.56,
    this.cinemaFadeStart = 0.36,
    this.cinemaFadeEnd = 0.78,
    this.alignment = const Alignment(0, -0.58),
    this.blurMax = 22.0,
    this.baseBlur = 0.0,
    this.enableKenBurns = true,
    this.swapDirection = 1,
    this.paperTopBrightenFraction = 0.16,
    this.fallbackImage,
    this.pageController,
    this.pageImages,
    this.pageFallbackImages,
  });

  final ImageProvider<Object>? image;
  final double scrollOffset;
  final ValueListenable<double>? scrollOffsetListenable;
  final double paperFadeStart;
  final double paperFadeEnd;
  final double cinemaFadeStart;
  final double cinemaFadeEnd;
  final Alignment alignment;
  final double blurMax;
  final double baseBlur;
  final bool enableKenBurns;

  /// Horizontal slide direction when [image] changes (`+1` slides in from
  /// right, `-1` slides in from left).
  final int swapDirection;

  /// Screen-height fraction covered by the subtle light top scrim in paper
  /// theme (`0.16` for home / zone-home, `0.14` for detail / collection).
  final double paperTopBrightenFraction;

  /// Optional already-cached thumbnail image shown immediately underneath
  /// [image] while [image] is still decoding, preventing any black/blank flash.
  final ImageProvider<Object>? fallbackImage;

  /// Optional [PageController] and per-page image lists so adjacent hero swipes
  /// slide the previous and next posters edge-to-edge in lockstep with the finger.
  final PageController? pageController;
  final List<ImageProvider<Object>?>? pageImages;
  final List<ImageProvider<Object>?>? pageFallbackImages;

  @override
  State<PhonePosterBackdrop> createState() => _PhonePosterBackdropState();
}

class _PhonePosterBackdropState extends State<PhonePosterBackdrop>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _kbController;
  late final AnimationController _settleController;
  late final AnimationController _swapController;
  ImageProvider<Object>? _previousImage;
  ImageProvider<Object>? _previousFallback;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool _initialized = false;
  bool _disableAnimations = false;
  bool _tickerEnabled = true;

  double get _currentScrollOffset =>
      widget.scrollOffsetListenable?.value ?? widget.scrollOffset;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _kbController = AnimationController(
      vsync: this,
      duration: EvDurations.kenBurns,
    );
    _settleController = AnimationController(
      vsync: this,
      duration: EvDurations.ambient,
      value: 0.0,
    );
    _swapController = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _previousImage != null) {
          if (mounted) {
            setState(() {
              _previousImage = null;
              _previousFallback = null;
            });
          }
        }
      });
    widget.scrollOffsetListenable?.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    _syncKenBurns();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = PhoneMotion.isDisabled(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!_initialized) {
      _initialized = true;
      if (_disableAnimations || !_tickerEnabled) {
        _settleController.value = 1.0;
      } else if (widget.image != null) {
        _settleController.forward();
      } else {
        _settleController.value = 1.0;
      }
    } else if (_disableAnimations) {
      _settleController.value = 1.0;
      _swapController.value = 1.0;
      _previousImage = null;
    }
    _syncKenBurns();
  }

  @override
  void didUpdateWidget(PhonePosterBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollOffsetListenable != widget.scrollOffsetListenable) {
      oldWidget.scrollOffsetListenable?.removeListener(_onScrollChanged);
      widget.scrollOffsetListenable?.addListener(_onScrollChanged);
    }
    if (oldWidget.image != widget.image) {
      final pageCtrl = widget.pageController;
      final isLivePageScroll =
          pageCtrl != null &&
          pageCtrl.hasClients &&
          pageCtrl.page != null &&
          (pageCtrl.page! - pageCtrl.page!.roundToDouble()).abs() > 0.002;
      if (_disableAnimations || !_tickerEnabled || isLivePageScroll) {
        _previousImage = null;
        _previousFallback = null;
        _swapController.value = 1.0;
      } else {
        _previousImage = oldWidget.image;
        _previousFallback = oldWidget.fallbackImage;
        _swapController.forward(from: 0.0);
        if (oldWidget.image == null && widget.image != null) {
          _settleController.forward(from: 0.0);
        }
      }
    }
    _syncKenBurns();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncKenBurns();
  }

  void _syncKenBurns() {
    final shouldRun =
        widget.enableKenBurns &&
        widget.image != null &&
        !_disableAnimations &&
        _tickerEnabled &&
        _lifecycleState == AppLifecycleState.resumed &&
        _currentScrollOffset <= 220.0;
    if (shouldRun) {
      if (!_kbController.isAnimating) {
        _kbController.repeat(reverse: true);
      }
    } else if (_kbController.isAnimating) {
      _kbController.stop();
    }
  }

  @override
  void dispose() {
    widget.scrollOffsetListenable?.removeListener(_onScrollChanged);
    WidgetsBinding.instance.removeObserver(this);
    _kbController.dispose();
    _settleController.dispose();
    _swapController.dispose();
    super.dispose();
  }

  Widget _buildImageWidget(
    ImageProvider<Object> provider,
    EvTheme theme, {
    ImageProvider<Object>? fallback,
    Key? key,
  }) {
    final fallbackLayer = fallback == null
        ? ColoredBox(color: PhoneColors.muted(theme))
        : Image(
            image: fallback,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
            alignment: widget.alignment,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => ColoredBox(color: PhoneColors.muted(theme)),
          );
    return Image(
      key: key,
      image: provider,
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      alignment: widget.alignment,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return Stack(
          fit: StackFit.expand,
          children: [fallbackLayer, child],
        );
      },
      errorBuilder: (_, _, _) => fallbackLayer,
    );
  }

  Widget _buildSlidePair({
    required Widget first,
    required Widget second,
    required double fraction,
    required double direction,
  }) {
    return ClipRect(
      child: LayoutBuilder(
        builder: (_, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 390.0;
          final shift = (fraction.clamp(0.0, 1.0) * w).roundToDouble();
          final firstDx = direction >= 0 ? -shift : shift;
          final secondDx = direction >= 0 ? (w - shift) : -(w - shift);
          return Stack(
            fit: StackFit.expand,
            children: [
              Transform.translate(
                key: const Key('ev_phone_poster_slide_out'),
                offset: Offset(firstDx, 0),
                child: first,
              ),
              Transform.translate(
                key: const Key('ev_phone_poster_slide_in'),
                offset: Offset(secondDx, 0),
                child: second,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildForOffset(BuildContext context, double scrollOffset) {
    final theme = EvTheme.of(context);
    if (widget.image == null && _previousImage == null) {
      return const PhoneAmbient();
    }
    final topInset = MediaQuery.paddingOf(context).top;
    final screenH = MediaQuery.sizeOf(context).height;
    // Fully fogged after half a screen, as in the mockup. The bottom fade rises
    // with the text, so the poster stays visible above the title while the text
    // always sits on the solid part of the fade.
    final progress = (scrollOffset / (screenH * 0.5)).clamp(0.0, 1.0);
    final fadeLift = 2.0 * math.max(0.0, scrollOffset) / screenH;
    final sigma = widget.baseBlur + progress * widget.blurMax;
    final paperTopScrimFade = (1.0 - (scrollOffset / 96.0).clamp(0.0, 1.0));
    final paperStatusBandHeight = (topInset > 0 ? topInset : 32.0) + 16.0;
    final paperTopBrightenHeight = screenH * widget.paperTopBrightenFraction;
    final cinemaTopScrimAlpha = theme.isPaper ? 0.0 : 0.42;
    final fadeStart = theme.isPaper ? widget.paperFadeStart : widget.cinemaFadeStart;
    final fadeEnd = theme.isPaper ? widget.paperFadeEnd : widget.cinemaFadeEnd;
    final fadeMid = fadeStart + (fadeEnd - fadeStart) * 0.55;
    final fogAlpha = theme.isPaper ? (progress * 0.94) : (progress * 0.64);

    final currentImg = widget.image == null
        ? (widget.fallbackImage != null
            ? _buildImageWidget(widget.fallbackImage!, theme)
            : ColoredBox(color: PhoneColors.muted(theme)))
        : _buildImageWidget(
            widget.image!,
            theme,
            fallback: widget.fallbackImage,
            key: const Key('ev_phone_poster_backdrop_img'),
          );

    Widget buildBaseArtwork() {
      if (_previousImage != null && _swapController.value < 1.0) {
        final prevImg = _buildImageWidget(
          _previousImage!,
          theme,
          fallback: _previousFallback,
        );
        final dir = widget.swapDirection >= 0 ? 1.0 : -1.0;
        return AnimatedBuilder(
          animation: _swapController,
          builder: (_, _) {
            final slideT = Curves.easeOutCubic
                .transform(_swapController.value)
                .clamp(0.0, 1.0);
            return _buildSlidePair(
              first: prevImg,
              second: currentImg,
              fraction: slideT,
              direction: dir,
            );
          },
        );
      }
      return currentImg;
    }

    Widget artworkLayer;
    final pageCtrl = widget.pageController;
    final pageImgs = widget.pageImages;
    final pageFallbacks = widget.pageFallbackImages;
    if (pageCtrl != null &&
        pageImgs != null &&
        pageImgs.length > 1 &&
        !_disableAnimations) {
      artworkLayer = AnimatedBuilder(
        animation: pageCtrl,
        builder: (_, _) {
          if (pageCtrl.hasClients && pageCtrl.page != null) {
            final maxPage = (pageImgs.length - 1).toDouble();
            final page = pageCtrl.page!.clamp(0.0, maxPage);
            final leftIdx = page.floor();
            final rightIdx = (leftIdx + 1).clamp(0, pageImgs.length - 1);
            final frac = page - leftIdx;
            if (frac > 0.001 && leftIdx != rightIdx) {
              Widget pageImgAt(int idx) {
                final img = pageImgs[idx];
                final fb = (pageFallbacks != null && idx < pageFallbacks.length)
                    ? pageFallbacks[idx]
                    : null;
                if (img != null) {
                  return _buildImageWidget(img, theme, fallback: fb);
                }
                if (fb != null) {
                  return _buildImageWidget(fb, theme);
                }
                return ColoredBox(color: PhoneColors.muted(theme));
              }

              return _buildSlidePair(
                first: pageImgAt(leftIdx),
                second: pageImgAt(rightIdx),
                fraction: frac,
                direction: 1.0,
              );
            }
          }
          return buildBaseArtwork();
        },
      );
    } else {
      artworkLayer = buildBaseArtwork();
    }

    // Apply Ken Burns (scale 1.03→1.14 + subtle drift) and page-enter settle
    // (scale 1.07→1 + brightness lift) when animations are enabled.
    Widget poster = artworkLayer;
    if (!_disableAnimations) {
      poster = LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 390.0;
          final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 844.0;
          return AnimatedBuilder(
            animation: Listenable.merge([_kbController, _settleController]),
            child: artworkLayer,
            builder: (_, child) {
              final kbT = widget.enableKenBurns
                  ? Curves.easeInOut.transform(_kbController.value)
                  : 0.0;
              final kbScale = widget.enableKenBurns ? (1.03 + 0.11 * kbT) : 1.0;
              final dx = widget.enableKenBurns ? (-0.016 * w * kbT) : 0.0;
              final dy = widget.enableKenBurns ? (-0.012 * h * kbT) : 0.0;
              final settleT = EvCurves.out.transform(_settleController.value);
              final settleScale = 1.07 - 0.07 * settleT;
              final dimAlpha = (1.0 - settleT) * 0.35;
              Widget transformed = Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.scale(
                  scale: kbScale * settleScale,
                  child: child,
                ),
              );
              if (dimAlpha > 0.005) {
                transformed = Stack(
                  fit: StackFit.expand,
                  children: [
                    transformed,
                    ColoredBox(color: Color.fromRGBO(0, 0, 0, dimAlpha)),
                  ],
                );
              }
              return ClipRect(child: transformed);
            },
          );
        },
      );
    }

    if (sigma > 0.1 && theme.glassBlur) {
      poster = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: poster,
      );
    }

    return Positioned.fill(
      key: const Key('ev_phone_poster_backdrop'),
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            poster,
            // Top scrim: cinema uses subtle dark gradient; paper uses a 2-layer
            // light veil matching the mockup (0.55->0 across top 16%/14% plus
            // 0.85->0 over the status bar band) so dark posters stay crisp
            // while dark status text and top controls remain readable.
            if (theme.isPaper && paperTopScrimFade > 0.01) ...[
              Positioned(
                key: const Key('ev_phone_paper_top_brighten'),
                left: 0,
                right: 0,
                top: 0,
                height: paperTopBrightenHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 1.0],
                      colors: [
                        theme.bg.withValues(alpha: 0.55 * paperTopScrimFade),
                        theme.bg.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                key: const Key('ev_phone_paper_status_brighten'),
                left: 0,
                right: 0,
                top: 0,
                height: paperStatusBandHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.0, 1.0],
                      colors: [
                        theme.bg.withValues(alpha: 0.85 * paperTopScrimFade),
                        theme.bg.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ] else if (cinemaTopScrimAlpha > 0.01)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.14],
                    colors: [
                      Color.fromRGBO(11, 11, 13, cinemaTopScrimAlpha),
                      const Color(0x00000000),
                    ],
                  ),
                ),
              ),
            // Bottom fade into theme.bg.
            DecoratedBox(
              key: const Key('ev_phone_poster_bottom_fade'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(0, -1 - fadeLift),
                  end: Alignment(0, 1 - fadeLift),
                  stops: [fadeStart, fadeMid, fadeEnd, 1.0],
                  colors: [
                    theme.bg.withValues(alpha: 0.0),
                    theme.bg.withValues(alpha: theme.isPaper ? 0.78 : 0.70),
                    theme.bg,
                    theme.bg,
                  ],
                ),
              ),
            ),
            // Progressive scroll fog.
            if (fogAlpha > 0.01)
              ColoredBox(color: theme.bg.withValues(alpha: fogAlpha)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.scrollOffsetListenable;
    if (listenable != null) {
      return ValueListenableBuilder<double>(
        valueListenable: listenable,
        builder: (context, offset, _) => _buildForOffset(context, offset),
      );
    }
    return _buildForOffset(context, widget.scrollOffset);
  }
}

/// Tracks primary vertical scroll offset for [PhoneTopBarBackdropShield].
///
/// Syncs both user scroll updates ([ScrollNotification]) and content-shrink /
/// viewport adjustments ([ScrollMetricsNotification]), and safely resets to 0
/// when the observed scrollable unmounts or switches content.
class PhoneScrollOffsetTracker extends ValueNotifier<double> {
  PhoneScrollOffsetTracker([super.initial = 0.0]);

  bool _disposed = false;
  bool _flushScheduled = false;
  double? _pendingValue;

  void sync(double rawPixels) {
    if (_disposed) return;
    final next = rawPixels < 0 ? 0.0 : rawPixels;
    if (!hasListeners ||
        SchedulerBinding.instance.schedulerPhase !=
            SchedulerPhase.persistentCallbacks) {
      _pendingValue = null;
      if ((next - value).abs() > 0.5) {
        value = next;
      }
      return;
    }
    _pendingValue = next;
    if (!_flushScheduled) {
      _flushScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _flushScheduled = false;
        final pending = _pendingValue;
        _pendingValue = null;
        if (!_disposed && pending != null && (pending - value).abs() > 0.5) {
          value = pending;
        }
      });
    }
  }

  void reset() => sync(0.0);

  @override
  void dispose() {
    _disposed = true;
    _pendingValue = null;
    super.dispose();
  }
}

/// Observes a primary vertical scrollable [child] and forwards both
/// [ScrollNotification] and [ScrollMetricsNotification] into [tracker].
/// Automatically resets [tracker] to 0 when the wrapped scrollable unmounts.
class PhoneScrollOffsetObserver extends StatefulWidget {
  const PhoneScrollOffsetObserver({
    super.key,
    required this.tracker,
    required this.child,
  });

  final PhoneScrollOffsetTracker tracker;
  final Widget child;

  @override
  State<PhoneScrollOffsetObserver> createState() =>
      _PhoneScrollOffsetObserverState();
}

class _PhoneScrollOffsetObserverState extends State<PhoneScrollOffsetObserver> {
  @override
  void dispose() {
    widget.tracker.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
          widget.tracker.sync(n.metrics.pixels);
        }
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
            widget.tracker.sync(n.metrics.pixels);
          }
          return false;
        },
        child: widget.child,
      ),
    );
  }
}

/// Top status-bar + floating top-bar backdrop shield that fades in once the
/// user scrolls past the home/zone hero poster, preventing scrolled content
/// from bleeding between top-bar buttons while keeping status-bar icons crisp.
class PhoneTopBarBackdropShield extends StatelessWidget {
  const PhoneTopBarBackdropShield({
    super.key,
    this.scrollOffset = 0,
    this.scrollOffsetListenable,
    this.rampStart = 16.0,
    this.rampDistance = 80.0,
    this.height,
  });

  final double scrollOffset;
  final ValueListenable<double>? scrollOffsetListenable;
  final double rampStart;
  final double rampDistance;
  final double? height;

  Widget _buildForOffset(BuildContext context, double offset) {
    final opacity = ((offset - rampStart) / rampDistance).clamp(0.0, 1.0);
    if (opacity <= 0.01) return const SizedBox.shrink();
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final barTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;
    final totalHeight = height ?? (barTop + 52.0 + 18.0);
    return Positioned(
      key: const Key('ev_phone_topbar_shield'),
      left: 0,
      right: 0,
      top: 0,
      height: totalHeight,
      child: IgnorePointer(
        child: Opacity(
          opacity: opacity,
          // Solid colour fading to nothing. A backdrop blur here would stop dead
          // at the clip line and cut a hard edge across the content below.
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.70, 1.0],
                colors: [theme.bg, theme.bg, theme.bg.withValues(alpha: 0.0)],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = scrollOffsetListenable;
    if (listenable != null) {
      return ValueListenableBuilder<double>(
        valueListenable: listenable,
        builder: (context, offset, _) => _buildForOffset(context, offset),
      );
    }
    return _buildForOffset(context, scrollOffset);
  }
}

/// Top status-bar background shield that fades in once the user scrolls past
/// the hero poster, keeping status-bar text crisp over scrolled content.
class PhoneStatusBarShield extends StatelessWidget {
  const PhoneStatusBarShield({
    super.key,
    this.scrollOffset = 0,
    this.scrollOffsetListenable,
    this.rampDistance = 72.0,
  });

  final double scrollOffset;
  final ValueListenable<double>? scrollOffsetListenable;
  final double rampDistance;

  Widget _buildForOffset(BuildContext context, double offset) {
    final topInset = MediaQuery.paddingOf(context).top;
    if (topInset <= 0) return const SizedBox.shrink();
    final opacity = (offset / rampDistance).clamp(0.0, 1.0);
    if (opacity <= 0.01) return const SizedBox.shrink();
    final theme = EvTheme.of(context);
    final totalHeight = topInset + 16;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: totalHeight,
      child: IgnorePointer(
        child: Opacity(
          opacity: opacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, topInset / totalHeight, 1.0],
                colors: [
                  theme.bg,
                  theme.bg,
                  theme.bg.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenable = scrollOffsetListenable;
    if (listenable != null) {
      return ValueListenableBuilder<double>(
        valueListenable: listenable,
        builder: (context, offset, _) => _buildForOffset(context, offset),
      );
    }
    return _buildForOffset(context, scrollOffset);
  }
}

/// Resolves solid media icons (`play`, `pause`, `next`) to hand-drawn doodle
/// strokes in paper theme (`proto.js` DSPEC), keeping solid geometry in cinema.
EvIconData resolvePhoneIcon(EvIconData icon, {required bool isPaper}) {
  if (!isPaper) return icon;
  return switch (icon.key) {
    'play' => const EvIconData('play', 'B 7,4.6 19.6,12 7,19.4'),
    'pause' => const EvIconData('pause', 'R 6,4.5,4,15 | R 14,4.5,4,15'),
    'next' => const EvIconData('next', 'B 5.4,5.6 14.6,12 5.4,18.4 | p 17.6,5.6 17.6,18.4'),
    _ => icon,
  };
}

/// Monochrome zone icon (anime / movie / tv / doc / box) in the text color:
/// crisp lines in cinema, the same hand-drawn strokes as the bottom tabs in paper.
class PhoneZoneIcon extends StatelessWidget {
  const PhoneZoneIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color,
    this.active = false,
  });

  final EvIconData icon;
  final double size;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return EvIcon(
      icon,
      size: size,
      color: color ?? theme.ink,
      active: active,
      fillOpacity: theme.isPaper ? 0.0 : null,
    );
  }
}

/// Frosted glass container (`.glass`) for floating controls, chips, and tab bar.
class PhoneGlass extends StatelessWidget {
  const PhoneGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding,
    this.width,
    this.height,
    this.color,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final sigma = theme.isPaper ? 18.0 : 28.0;
    final radius = BorderRadius.circular(borderRadius);
    final shadows = theme.isPaper
        ? const [
            BoxShadow(
              offset: Offset(0, 4),
              blurRadius: 16,
              color: Color.fromRGBO(20, 20, 19, 0.08),
            ),
            BoxShadow(
              offset: Offset(0, 1),
              blurRadius: 3,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 8),
              blurRadius: 28,
              color: Color.fromRGBO(0, 0, 0, 0.28),
            ),
          ];

    final glassBox = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (theme.glassBlur ? PhoneColors.glass(theme) : theme.glassSolid),
        borderRadius: radius,
        border: Border.all(
          color: PhoneColors.glassBorder(theme),
          width: 1,
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (!theme.isPaper && theme.glassBlur)
            Positioned(
              top: 0,
              left: 8,
              right: 8,
              height: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0x00FFFFFF),
                      PhoneColors.glassTopEdge(theme),
                      const Color(0x00FFFFFF),
                    ],
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: theme.glassBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: glassBox,
              )
            : glassBox,
      ),
    );
  }
}

/// Clean neutral stage backdrop for cinema/paper empty, error, downloads,
/// settings, login, users, search, person, and offline screens (matches
/// `proto.css` `.stage` without colored red/blue/green ambient blobs).
class PhoneAmbient extends StatelessWidget {
  const PhoneAmbient({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    if (theme.isPaper) return const SizedBox.shrink();
    return const Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(painter: _PhoneAmbientPainter()),
      ),
    );
  }
}

class _PhoneAmbientPainter extends CustomPainter {
  const _PhoneAmbientPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = math.max(size.width * 1.2, size.height * 0.9);
    final center = Offset(size.width * 0.85, 0);
    final paint = Paint()
      ..shader = const RadialGradient(
        stops: [0.0, 0.45, 0.75],
        colors: [
          Color.fromRGBO(40, 40, 48, 0.50),
          Color.fromRGBO(40, 40, 48, 0.14),
          Color(0x00000000),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Round "back" control used at the top left of every phone page.
class PhoneBackButton extends StatelessWidget {
  const PhoneBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => PhoneRoundButton(
    icon: EvIcons.left,
    semanticLabel: '返回',
    onPressed: onPressed,
  );
}

/// Circular top-bar button (`44×44`, `border-radius: 50%`) matching `.chrome .back`
/// in `proto.css` across both cinema and paper themes.
class PhoneRoundButton extends StatelessWidget {
  const PhoneRoundButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    this.onPressed,
    this.size = PhoneMetrics.iconBtnSize,
    this.iconSize = 22,
  });

  final EvIconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final enabled = onPressed != null;
    final bg = theme.isPaper
        ? const Color(0xFFFFFFFF)
        : (theme.glassBlur ? theme.glass : theme.glassSolid);
    final borderColor = theme.isPaper
        ? const Color(0xFFE8E6DC)
        : theme.glassBorder;
    final shadows = theme.isPaper
        ? const [
            BoxShadow(
              offset: Offset(0, 4),
              blurRadius: 16,
              color: Color.fromRGBO(20, 20, 19, 0.08),
            ),
            BoxShadow(
              offset: Offset(0, 1),
              blurRadius: 3,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : theme.glassShadow;

    final inner = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        border: Border.all(color: borderColor, width: 1),
      ),
      alignment: Alignment.center,
      child: EvIcon(
        icon,
        size: iconSize,
        color: theme.ink,
        active: false,
      ),
    );

    final circle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: shadows,
      ),
      child: ClipOval(
        child: !theme.isPaper && theme.glassBlur
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: inner,
              )
            : inner,
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: PhonePressScale(
        enabled: enabled,
        pressedScale: 0.94,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.4,
            child: circle,
          ),
        ),
      ),
    );
  }
}

/// Blurred artwork ambient backdrop fading cleanly into `theme.bg`.
class PhoneAmbientImage extends StatelessWidget {
  const PhoneAmbientImage({
    super.key,
    required this.image,
    this.top = 0,
    this.height = 700,
    this.opacity = 0.55,
  });

  final ImageProvider<Object>? image;
  final double top;
  final double height;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    if (image == null || theme.isPaper) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: height + top + 40,
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: -80,
              top: top,
              width: 550,
              height: height,
              child: Opacity(
                opacity: opacity,
                child: theme.glassBlur
                    ? ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                        child: Image(
                          image: image!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      )
                    : Image(
                        image: image!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.45, 0.92],
                  colors: [
                    theme.bg.withValues(alpha: 0.30),
                    theme.bg.withValues(alpha: 0.55),
                    theme.bg,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum PhoneButtonStyle { primary, secondary, ghost, plain }

/// Pill action button (`.btn`) with optional bottom progress bar.
class PhoneButton extends StatelessWidget {
  const PhoneButton({
    super.key,
    required this.label,
    this.icon,
    this.iconSize = 20,
    this.style = PhoneButtonStyle.primary,
    this.height = PhoneMetrics.buttonHeight,
    this.expand = false,
    this.progress,
    this.onTap,
    this.textColor,
    this.pressedScale = 0.97,
  });

  final String label;
  final EvIconData? icon;
  final double iconSize;
  final PhoneButtonStyle style;
  final double height;
  final bool expand;
  final double? progress;
  final VoidCallback? onTap;
  final Color? textColor;
  final double pressedScale;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final Color bg;
    final Color fg;
    Border? border;
    switch (style) {
      case PhoneButtonStyle.primary:
        bg = theme.priBg;
        fg = theme.priFg;
      case PhoneButtonStyle.secondary:
        bg = PhoneColors.secondary(theme);
        fg = theme.ink;
      case PhoneButtonStyle.ghost:
        bg = const Color(0x00000000);
        fg = theme.ink;
        border = Border.all(color: PhoneColors.input(theme), width: 1);
      case PhoneButtonStyle.plain:
        bg = const Color(0x00000000);
        fg = textColor ?? PhoneColors.mutedFg(theme);
    }
    final effectiveFg = textColor ?? fg;
    final radius = BorderRadius.circular(height / 2);
    final enabled = onTap != null;

    final button = PhonePressScale(
      enabled: enabled,
      pressedScale: pressedScale,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
        borderRadius: radius,
        child: Container(
          width: expand ? double.infinity : null,
          height: height,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
            border: border,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      EvIcon(
                        resolvePhoneIcon(icon!, isPaper: theme.isPaper),
                        size: iconSize,
                        color: effectiveFg,
                        active: false,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.body(
                          theme,
                          size: 16,
                          weight: FontWeight.w600,
                          color: effectiveFg,
                          tabular: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (progress != null && progress! > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress!.clamp(0.0, 1.0),
                      child: Container(
                        color: theme.isPaper
                            ? const Color.fromRGBO(255, 255, 255, 0.55)
                            : const Color.fromRGBO(0, 0, 0, 0.35),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    );
    if (!enabled) {
      return Opacity(opacity: 0.4, child: button);
    }
    return button;
  }
}

/// Small bordered technical badge (`.tag`, e.g. `1080p`, `5.1`).
class PhoneTag extends StatelessWidget {
  const PhoneTag(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: PhoneColors.input(theme), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: PhoneText.body(
              theme,
              size: 14,
              weight: FontWeight.w600,
              color: PhoneColors.subtle(theme),
              tabular: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Resolves the best [ImageProvider] from an [ArtworkPlan], preferring a width-sized
/// variant via [ArtworkRef.imageForWidth] when [physicalWidth] is provided.
ImageProvider<Object>? resolveArtworkImage(
  ArtworkPlan? plan, {
  int? physicalWidth,
}) {
  if (plan == null || plan.layers.isEmpty) return null;
  final source = plan.layers.first.source;
  if (physicalWidth != null && physicalWidth > 0) {
    return source.imageForWidth(physicalWidth);
  }
  return source.image;
}

/// 2:3 vertical poster card (`.pos`).
class PhonePoster extends StatelessWidget {
  const PhonePoster({
    super.key,
    this.image,
    this.fallbackTitle,
    this.fallbackColor,
    this.width,
    this.progress,
    this.played = false,
    this.unwatchedDot = false,
    this.compactBadge = false,
    this.statusCard,
    this.onTap,
  });

  final ImageProvider<Object>? image;
  final String? fallbackTitle;
  final int? fallbackColor;
  final double? width;
  final double? progress;
  final bool played;
  final bool unwatchedDot;
  final bool compactBadge;

  /// Adds the cloud badge and the pending-delete veil for this title.
  final MediaCard? statusCard;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.posterRadius(theme);
    final radius = BorderRadius.circular(r);
    final hasProgress = progress != null && progress! > 0;
    final title = fallbackTitle?.trim() ?? '';
    final shadow = theme.isPaper
        ? const [
            BoxShadow(
              blurRadius: 0,
              spreadRadius: 1,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 6),
              blurRadius: 18,
              color: Color.fromRGBO(0, 0, 0, 0.35),
            ),
          ];

    Widget buildFallback() {
      if (title.isEmpty) return ColoredBox(color: PhoneColors.muted(theme));
      return _PhoneArtworkFallback(
        title: title,
        fallbackColor: fallbackColor,
        maxLines: 3,
        bottomPadding: hasProgress ? 18 : 10,
      );
    }

    Widget card = Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 2 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null)
                buildFallback()
              else ...[
                ColoredBox(color: PhoneColors.muted(theme)),
                Image(
                  image: image!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => buildFallback(),
                ),
              ],
              if (hasProgress)
                _CardProgressBar(progress: progress!),
              if (played)
                Positioned(
                  right: 6,
                  top: 6,
                  child: _SeenBadge(size: compactBadge ? 22 : 26),
                ),
              if (!played && unwatchedDot)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: PhoneColors.brand(theme),
                      shape: BoxShape.circle,
                      boxShadow: const [
                        BoxShadow(
                          spreadRadius: 2,
                          color: Color.fromRGBO(0, 0, 0, 0.25),
                        ),
                      ],
                    ),
                  ),
                ),
              if (statusCard case final status?
                  when EvCardStatusLayer.needed(status))
                EvCardStatusLayer(card: status, badgeSize: compactBadge ? 22 : 26),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      card = PhonePressScale(
        child: GestureDetector(onTap: onTap, child: card),
      );
    }
    return card;
  }
}

/// 16:9 landscape thumbnail card (`.thm`).
class PhoneThumb extends StatelessWidget {
  const PhoneThumb({
    super.key,
    this.image,
    this.fallbackTitle,
    this.fallbackColor,
    this.width,
    this.progress,
    this.played = false,
    this.onTap,
  });

  final ImageProvider<Object>? image;
  final String? fallbackTitle;
  final int? fallbackColor;
  final double? width;
  final double? progress;
  final bool played;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final radius = BorderRadius.circular(r);
    final hasProgress = progress != null && progress! > 0;
    final title = fallbackTitle?.trim() ?? '';
    final shadow = theme.isPaper
        ? const [
            BoxShadow(
              blurRadius: 0,
              spreadRadius: 1,
              color: Color.fromRGBO(20, 20, 19, 0.06),
            ),
          ]
        : const [
            BoxShadow(
              offset: Offset(0, 6),
              blurRadius: 18,
              color: Color.fromRGBO(0, 0, 0, 0.35),
            ),
          ];

    Widget buildFallback() {
      if (title.isEmpty) return ColoredBox(color: PhoneColors.muted(theme));
      return _PhoneArtworkFallback(
        title: title,
        fallbackColor: fallbackColor,
        maxLines: 2,
        bottomPadding: hasProgress ? 20 : 10,
      );
    }

    Widget card = Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image == null)
                buildFallback()
              else ...[
                ColoredBox(color: PhoneColors.muted(theme)),
                Image(
                  image: image!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => buildFallback(),
                ),
              ],
              if (hasProgress)
                _CardProgressBar(progress: progress!),
              if (played)
                const Positioned(
                  right: 6,
                  top: 6,
                  child: _SeenBadge(size: 26),
                ),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      card = PhonePressScale(
        child: GestureDetector(onTap: onTap, child: card),
      );
    }
    return card;
  }
}

/// Fallback artwork block ("底色块 + 片名") matching [EvArtwork] when a media
/// item has no poster/thumb image or the image fails to load.
class _PhoneArtworkFallback extends StatelessWidget {
  const _PhoneArtworkFallback({
    required this.title,
    this.fallbackColor,
    this.maxLines = 3,
    this.bottomPadding = 10,
  });

  final String title;
  final int? fallbackColor;
  final int maxLines;
  final double bottomPadding;

  static const int _defaultFallbackColor = 0xff292522;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isPaper = theme.isPaper;
    final rawColor = fallbackColor ?? _defaultFallbackColor;
    final tint = rawColor == _defaultFallbackColor
        ? theme.zoneColor(title.codeUnits.fold<int>(0, (h, c) => h * 31 + c))
        : Color(rawColor);

    return DecoratedBox(
      key: const ValueKey('phone_artwork_fallback'),
      decoration: isPaper
          ? const BoxDecoration(color: Color(0xFFE8E6DC))
          : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(-0.35, -1.0),
                end: Alignment(0.35, 1.0),
                colors: [Color(0xFF26262D), Color(0xFF141418)],
              ),
            ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.bottomLeft,
            radius: 1.2,
            stops: isPaper ? const [0.0, 0.65] : const [0.0, 0.60],
            colors: [
              tint.withValues(alpha: isPaper ? 0.45 : 0.50),
              tint.withValues(alpha: 0.0),
            ],
          ),
        ),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 10, 10, bottomPadding),
            child: Text(
              title,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(
                theme,
                size: 14,
                weight: FontWeight.w600,
                color: isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF),
                height: 1.25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardProgressBar extends StatelessWidget {
  const _CardProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 10,
      right: 10,
      bottom: 9,
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: ColoredBox(
          color: const Color.fromRGBO(255, 255, 255, 0.30),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress.clamp(0.0, 1.0),
              heightFactor: 1.0,
              child: const SizedBox.expand(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeenBadge extends StatelessWidget {
  const _SeenBadge({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final blurOn = EvTheme.blurEnabledOf(context);
    final inner = Container(
      width: size,
      height: size,
      color: blurOn
          ? const Color.fromRGBO(0, 0, 0, 0.48)
          : const Color.fromRGBO(20, 20, 24, 0.90),
      alignment: Alignment.center,
      child: EvIcon(
        EvIcons.check,
        size: size * 0.62,
        color: const Color(0xFFFFFFFF),
        active: false,
      ),
    );
    return ClipOval(
      child: blurOn
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: inner,
            )
          : inner,
    );
  }
}

/// Circular profile avatar: [image] when it is available, otherwise (none set,
/// still loading or failed) a deterministic face doodle.
class PhoneAvatar extends StatelessWidget {
  const PhoneAvatar({
    super.key,
    required this.profileId,
    this.image,
    this.size = 34,
    this.backgroundColor,
  });

  final String profileId;
  final ImageProvider<Object>? image;
  final double size;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final doodle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor ?? PhoneColors.chart1(theme),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: EvIcon(
        EvIcons.faceFor(profileId),
        size: size * 0.72,
        color: const Color(0xFF141413),
        active: false,
        forcePaper: true,
      ),
    );
    final photo = image;
    if (photo == null) return doodle;
    return ClipOval(
      child: Image(
        image: photo,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        frameBuilder: (_, child, frame, sync) =>
            sync || frame != null ? child : doodle,
        errorBuilder: (_, _, _) => doodle,
      ),
    );
  }
}

/// Score pill followed by hairline-separated facts under a hero title.
class PhoneHeroMetaRow extends StatelessWidget {
  const PhoneHeroMetaRow({
    super.key,
    this.score,
    this.items = const [],
  });

  final String? score;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final dividerColor = theme.isPaper
        ? const Color(0xFFD1CFC5)
        : theme.ink.withValues(alpha: 0.24);
    final starColor = theme.isPaper
        ? const Color(0xFFD97757)
        : const Color(0xFFF5B73B);
    final pillBg = theme.isPaper
        ? const Color(0xFFF0EEE6)
        : const Color.fromRGBO(255, 255, 255, 0.14);

    final children = <Widget>[];
    if (score != null && score!.isNotEmpty) {
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(EvIcons.star, size: 13, color: starColor, active: false),
              const SizedBox(width: 4),
              Text(
                score!,
                style: PhoneText.body(
                  theme,
                  size: 14,
                  weight: FontWeight.w700,
                  color: theme.ink,
                  tabular: true,
                ),
              ),
            ],
          ),
        ),
      );
    }
    for (final item in items) {
      if (children.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Container(
              width: 1,
              height: 12,
              color: dividerColor,
            ),
          ),
        );
      }
      children.add(
        Text(
          item,
          style: PhoneText.body(
            theme,
            size: 14,
            color: PhoneColors.subtle(theme),
            tabular: true,
          ),
        ),
      );
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 6,
      children: children,
    );
  }
}

/// Section header row (`.sh`) with optional monochrome leading icon and chevron.
class PhoneSectionHeader extends StatelessWidget {
  const PhoneSectionHeader({
    super.key,
    required this.title,
    this.leadingIcon,
    this.showChevron = true,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
  });

  final String title;
  final EvIconData? leadingIcon;
  final bool showChevron;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (leadingIcon != null) ...[
              PhoneZoneIcon(
                leadingIcon!,
                size: 22,
                color: PhoneColors.mutedFg(theme),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PhoneText.section(theme),
              ),
            ),
            if (showChevron)
              EvIcon(
                EvIcons.right,
                size: 18,
                color: PhoneColors.mutedFg(theme),
                active: false,
              ),
          ],
        ),
      ),
    );
  }
}

/// Skeleton loading block (`.sk`).
class PhoneSkeleton extends StatelessWidget {
  const PhoneSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: theme.isPaper
            ? PhoneColors.muted(theme)
            : const Color.fromRGBO(255, 255, 255, 0.08),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Centered empty / error state block (`.empty`).
class PhoneEmptyState extends StatelessWidget {
  const PhoneEmptyState({
    super.key,
    this.illustration,
    this.illustrationSize = 96,
    this.title,
    this.message,
    this.actions = const [],
  });

  final EvIconData? illustration;
  final double illustrationSize;
  final String? title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (illustration != null)
            EvIcon(
              illustration!,
              size: illustrationSize,
              color: theme.ink,
              active: true,
            ),
          if (title != null) ...[
            const SizedBox(height: 18),
            Text(
              title!,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(22, fontWeight: FontWeight.w600, height: 1.25),
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: PhoneText.meta(theme, size: 15, height: 1.45),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 24),
            ...actions,
          ],
        ],
      ),
    );
  }
}

/// Bottom gradient fade into `theme.bg` under the floating tab bar (`.pfade`).
class PhoneBottomFade extends StatelessWidget {
  const PhoneBottomFade({super.key, this.height = 108});

  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              stops: const [0.0, 0.55, 1.0],
              colors: [
                theme.bg,
                theme.bg.withValues(alpha: 0.82),
                theme.bg.withValues(alpha: 0.0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual tone for [PhoneNoticePill].
enum PhoneNoticeTone { info, warning, success }

/// Explains near the bottom edge why an action such as saving a favorite failed.
class PhoneActionErrorBanner extends StatelessWidget {
  const PhoneActionErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final danger = PhoneColors.destructive(theme);
    return PhoneGlass(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          EvIcon(EvIcons.alert, size: 18, color: danger, active: false),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(theme, size: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified floating notice pill shown above the bottom tab bar for offline,
/// mobile-network, connection-switched/recovered, and delete/action feedback.
class PhoneNoticePill extends StatelessWidget {
  const PhoneNoticePill({
    super.key,
    required this.message,
    this.tone = PhoneNoticeTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final PhoneNoticeTone tone;
  final EvIconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final dotColor = switch (tone) {
      PhoneNoticeTone.success =>
        theme.isPaper ? const Color(0xFF3E8E41) : const Color(0xFF30D158),
      PhoneNoticeTone.warning => PhoneColors.warning(theme),
      PhoneNoticeTone.info => PhoneColors.mutedFg(theme),
    };
    final actionBg = theme.isPaper ? const Color(0xFFC6613F) : theme.ink;
    final actionFg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.bg;

    final pill = PhoneGlass(
      key: const Key('ev_phone_notice_pill'),
      borderRadius: 24,
      padding: EdgeInsets.fromLTRB(
        16,
        actionLabel != null ? 6 : 11,
        actionLabel != null ? 8 : 16,
        actionLabel != null ? 6 : 11,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            EvIcon(icon!, size: 18, color: dotColor, active: false)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(
                theme,
                size: 14,
                weight: FontWeight.w500,
                color: theme.ink,
                tabular: true,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 12),
            Semantics(
              button: true,
              label: actionLabel,
              child: GestureDetector(
                key: const Key('ev_phone_notice_pill_action'),
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: actionBg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    actionLabel!,
                    style: PhoneText.body(
                      theme,
                      size: 14,
                      weight: FontWeight.w600,
                      color: actionFg,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (onAction == null) return pill;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onAction,
      child: pill,
    );
  }
}

/// Scrim + frosted bottom sheet (`.scrim` + `.sheet`) with bottom slide + popin
/// entrance (`EvDurations.normal`, spring/out, origin bottomCenter) and
/// reversible dismiss animation.
///
/// Pass [visible] = `false` to animate out cleanly before unmounting; tapping
/// the scrim also plays the reverse animation before invoking [onDismiss].
class PhoneBottomSheetOverlay extends StatefulWidget {
  const PhoneBottomSheetOverlay({
    super.key,
    required this.child,
    this.onDismiss,
    this.visible = true,
  });

  final Widget child;
  final VoidCallback? onDismiss;
  final bool visible;

  @override
  State<PhoneBottomSheetOverlay> createState() => _PhoneBottomSheetOverlayState();
}

class _PhoneBottomSheetOverlayState extends State<PhoneBottomSheetOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _initialized = false;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      reverseDuration: EvDurations.fast,
      value: 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) {
          final wasDismissing = _dismissing;
          _dismissing = false;
          if (wasDismissing) {
            widget.onDismiss?.call();
          } else if (mounted) {
            setState(() {});
          }
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      if (widget.visible) {
        if (PhoneMotion.isDisabled(context)) {
          _controller.value = 1.0;
        } else {
          _controller.forward();
        }
      }
    } else if (PhoneMotion.isDisabled(context)) {
      _controller.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(PhoneBottomSheetOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      _dismissing = false;
      if (PhoneMotion.isDisabled(context)) {
        _controller.value = widget.visible ? 1.0 : 0.0;
      } else if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  void _handleScrimTap() {
    if (widget.onDismiss == null || _dismissing) return;
    if (PhoneMotion.isDisabled(context)) {
      widget.onDismiss!();
      return;
    }
    setState(() => _dismissing = true);
    _controller.reverse();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    final theme = EvTheme.of(context);
    const radius = BorderRadius.vertical(top: Radius.circular(24));
    final enterCurve = PhoneMotion.emphasizedCurve(context);

    final sheetCard = Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: theme.isPaper
            ? const [
                BoxShadow(
                  offset: Offset(0, -8),
                  blurRadius: 32,
                  color: Color.fromRGBO(20, 20, 19, 0.14),
                ),
              ]
            : const [
                BoxShadow(
                  offset: Offset(0, -12),
                  blurRadius: 48,
                  color: Color.fromRGBO(0, 0, 0, 0.55),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: evBackdropBlur(
          context,
          sigma: 40,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 34),
            decoration: BoxDecoration(
              color: theme.glassBlur ? PhoneColors.sheetBg(theme) : theme.glassSolid,
              borderRadius: radius,
              border: Border(
                top: BorderSide(
                  color: PhoneColors.glassBorder(theme),
                  width: 1,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: PhoneColors.faint(theme),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                widget.child,
              ],
            ),
          ),
        ),
      ),
    );

    return Positioned.fill(
      child: PhoneTabBarCovering(
        covering: widget.visible && !_dismissing,
        child: IgnorePointer(
          ignoring: !widget.visible || _dismissing,
          child: AnimatedBuilder(
            animation: _controller,
            child: sheetCard,
            builder: (context, child) {
              final v = _controller.value;
              final scrimAlpha = 0.40 * EvCurves.soft.transform(v).clamp(0.0, 1.0);
              final curveT = _controller.status == AnimationStatus.reverse
                  ? EvCurves.soft.transform(v)
                  : enterCurve.transform(v);
              final slideY = (1.0 - curveT).clamp(0.0, 1.0);
              final scale = 0.96 + 0.04 * curveT.clamp(0.0, 1.08);
              final opacity = EvCurves.soft.transform((v * 1.6).clamp(0.0, 1.0));
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _handleScrimTap,
                      child: ColoredBox(
                        color: Color.fromRGBO(0, 0, 0, scrimAlpha),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Opacity(
                      opacity: opacity.clamp(0.0, 1.0),
                      child: FractionalTranslation(
                        translation: Offset(0, slideY * 0.35),
                        child: Transform.scale(
                          scale: scale,
                          alignment: Alignment.bottomCenter,
                          child: child,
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
    );
  }
}

/// Hosts an optional [child] inside [PhoneBottomSheetOverlay] so closing it
/// (setting [child] to `null` via any action, scrim tap, or back press) plays
/// the reverse slide-down & scrim-fade animation before unmounting.
class PhoneBottomSheetHost extends StatefulWidget {
  const PhoneBottomSheetHost({
    super.key,
    required this.child,
    this.onDismiss,
  });

  final Widget? child;
  final VoidCallback? onDismiss;

  @override
  State<PhoneBottomSheetHost> createState() => _PhoneBottomSheetHostState();
}

class _PhoneBottomSheetHostState extends State<PhoneBottomSheetHost> {
  Widget? _retainedChild;

  @override
  void initState() {
    super.initState();
    _retainedChild = widget.child;
  }

  @override
  void didUpdateWidget(PhoneBottomSheetHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child != null) {
      _retainedChild = widget.child;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.child ?? _retainedChild;
    if (activeChild == null) return const SizedBox.shrink();
    return PhoneBottomSheetOverlay(
      visible: widget.child != null,
      onDismiss: widget.onDismiss,
      child: activeChild,
    );
  }
}

/// Segmented control (`.seg`) for sort / theme selectors.
/// Indicator `.sgi` glides across items via `left` + `width` (`280ms`,
/// `EvCurves.out`); pressed item scales to `0.96`; disabled dims to `0.4`.
class PhoneSegmented<T> extends StatefulWidget {
  const PhoneSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T>? onChanged;

  static const Duration indicatorDuration = Duration(milliseconds: 280);
  static const Duration textDuration = Duration(milliseconds: 200);
  static const double pressedScale = 0.96;

  @override
  State<PhoneSegmented<T>> createState() => _PhoneSegmentedState<T>();
}

class _PhoneSegmentedState<T> extends State<PhoneSegmented<T>> {
  final GlobalKey _trackKey = GlobalKey();
  List<GlobalKey> _itemKeys = const [];
  Rect? _indicatorRect;
  bool _hasMeasured = false;
  bool _measureScheduled = false;

  @override
  void initState() {
    super.initState();
    _syncKeys();
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(PhoneSegmented<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _syncKeys();
    }
    _scheduleMeasure();
  }

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.items.length,
      (_) => GlobalKey(),
      growable: false,
    );
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      _measureSelected();
    });
  }

  void _measureSelected() {
    final idx = widget.items.indexWhere((e) => e.$1 == widget.selected);
    if (idx < 0 || idx >= _itemKeys.length) return;
    final trackBox =
        _trackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox =
        _itemKeys[idx].currentContext?.findRenderObject() as RenderBox?;
    if (trackBox == null ||
        itemBox == null ||
        !trackBox.hasSize ||
        !itemBox.hasSize) {
      return;
    }
    final offset = itemBox.localToGlobal(Offset.zero, ancestor: trackBox);
    final next = Rect.fromLTWH(
      offset.dx,
      offset.dy,
      itemBox.size.width,
      itemBox.size.height,
    );
    if (_indicatorRect != next || !_hasMeasured) {
      setState(() {
        _indicatorRect = next;
        _hasMeasured = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final enabled = widget.onChanged != null;
    final indicatorDuration = PhoneMotion.resolve(
      context,
      PhoneSegmented.indicatorDuration,
    );
    final textDuration = PhoneMotion.resolve(
      context,
      PhoneSegmented.textDuration,
    );
    final count = widget.items.length;
    final selectedIndex = widget.items.indexWhere(
      (item) => item.$1 == widget.selected,
    );

    final indicatorDecoration = BoxDecoration(
      color: theme.isPaper
          ? const Color(0xFFFFFFFF)
          : const Color.fromRGBO(255, 255, 255, 0.20),
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        if (theme.isPaper)
          const BoxShadow(
            offset: Offset(0, 1),
            blurRadius: 2,
            color: Color.fromRGBO(20, 20, 19, 0.12),
          )
        else
          const BoxShadow(
            offset: Offset(0, 1),
            blurRadius: 3,
            color: Color.fromRGBO(0, 0, 0, 0.15),
          ),
      ],
    );

    final control = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PhoneColors.secondary(theme),
        borderRadius: BorderRadius.circular(22),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fallbackWidth =
              count > 0 && constraints.maxWidth.isFinite
                  ? constraints.maxWidth / count
                  : 0.0;
          final measured = _indicatorRect;
          final left = measured != null
              ? measured.left
              : (selectedIndex >= 0 ? selectedIndex * fallbackWidth : 0.0);
          final width = measured != null ? measured.width : fallbackWidth;

          return Stack(
            key: _trackKey,
            children: [
              if (count > 0 && selectedIndex >= 0 && width > 0)
                AnimatedPositioned(
                  key: const Key('ev_phone_seg_indicator'),
                  left: left,
                  top: 0,
                  bottom: 0,
                  width: width,
                  duration: _hasMeasured ? indicatorDuration : Duration.zero,
                  curve: EvCurves.out,
                  child: IgnorePointer(
                    child: DecoratedBox(decoration: indicatorDecoration),
                  ),
                ),
              Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: PhonePressScale(
                        enabled: enabled,
                        pressedScale: PhoneSegmented.pressedScale,
                        pressDuration: const Duration(milliseconds: 100),
                        releaseDuration: const Duration(milliseconds: 300),
                        releaseCurve: EvCurves.spring,
                        child: GestureDetector(
                          key: _itemKeys[i],
                          behavior: HitTestBehavior.opaque,
                          onTap: enabled
                              ? () => widget.onChanged!(widget.items[i].$1)
                              : null,
                          child: Container(
                            height: 40,
                            alignment: Alignment.center,
                            child: AnimatedDefaultTextStyle(
                              duration: textDuration,
                              curve: EvCurves.soft,
                              style: PhoneText.body(
                                theme,
                                size: 15,
                                weight: widget.items[i].$1 == widget.selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: widget.items[i].$1 == widget.selected
                                    ? theme.ink
                                    : PhoneColors.subtle(theme),
                              ),
                              child: Text(widget.items[i].$2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );

    if (!enabled) {
      return Opacity(opacity: 0.4, child: control);
    }
    return control;
  }
}

/// Section header above grouped lists (`.lhead`), added for W1.3.
class PhoneListHeader extends StatelessWidget {
  const PhoneListHeader({
    super.key,
    required this.title,
    this.icon,
    this.count,
    this.margin,
  });

  final String title;
  final EvIconData? icon;
  final String? count;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final effectiveMargin = margin ?? const EdgeInsets.fromLTRB(20, 26, 20, 10);
    final fg = PhoneColors.mutedFg(theme);
    return Padding(
      padding: effectiveMargin,
      child: Row(
        children: [
          if (icon != null) ...[
            EvIcon(
              resolvePhoneIcon(icon!, isPaper: theme.isPaper),
              size: 18,
              color: fg,
              active: false,
            ),
            const SizedBox(width: 8),
          ],
          Text(title, style: PhoneText.listHead(theme, color: fg)),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text(
              count!,
              style: PhoneText.listHead(theme, color: fg).copyWith(
                fontWeight: FontWeight.w400,
                fontFeatures: PhoneMetrics.tabularNums,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grouped rounded card container (`.list`) with optional inner hairline dividers, added for W1.3.
class PhoneListCard extends StatelessWidget {
  const PhoneListCard({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.symmetric(horizontal: PhoneMetrics.pagePadding),
    this.padding,
    this.selected = false,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final r = PhoneMetrics.cardRadius(theme);
    final border = selected
        ? Border.all(color: theme.ink, width: 2)
        : theme.isPaper
            ? Border.all(color: theme.line, width: 1)
            : null;

    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: PhoneColors.card(theme),
        borderRadius: BorderRadius.circular(r),
        border: border,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, color: theme.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Toggle switch (`.toggle`, 52×32) matching `proto.css` lines 825–828 & 913–921:
/// - Track background color: `250ms`
/// - Thumb translation: `350ms`, `EvCurves.spring`
/// - Press: whole switch scales to `0.94` (`100ms`), thumb stretches horizontally
///   by `1.6275 / 1.3125` (`26 → 32.2`, `160ms`, `EvCurves.spring`), extending
///   leftward when checked.
/// - Paper theme active color `#B5532F` with `rgba(181, 83, 47, .28)` glow;
///   cinema theme `#34C759` with `rgba(52, 199, 89, .34)` glow.
class PhoneSwitch extends StatefulWidget {
  const PhoneSwitch({
    super.key,
    required this.value,
    this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  static const double trackWidth = 52.0;
  static const double trackHeight = 32.0;
  static const double trackPadding = 3.0;
  static const double thumbSize = 26.0;
  static const double stretchedThumbWidth = 32.2; // 26 * (1.6275 / 1.3125)
  static const double pressedScale = 0.94;
  static const Duration bgDuration = Duration(milliseconds: 250);
  static const Duration thumbMoveDuration = Duration(milliseconds: 350);
  static const Duration thumbStretchDuration = Duration(milliseconds: 160);
  static const Duration pressScaleDuration = Duration(milliseconds: 100);
  static const Duration releaseScaleDuration = Duration(milliseconds: 220);

  @override
  State<PhoneSwitch> createState() => _PhoneSwitchState();
}

class _PhoneSwitchState extends State<PhoneSwitch> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed == next || !mounted) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final enabled = widget.onChanged != null;
    final bgDuration = PhoneMotion.resolve(context, PhoneSwitch.bgDuration);
    final moveDuration = PhoneMotion.resolve(
      context,
      PhoneSwitch.thumbMoveDuration,
    );
    final stretchDuration = PhoneMotion.resolve(
      context,
      PhoneSwitch.thumbStretchDuration,
    );
    final scaleDuration = PhoneMotion.resolve(
      context,
      _pressed
          ? PhoneSwitch.pressScaleDuration
          : PhoneSwitch.releaseScaleDuration,
    );

    final activeBg = theme.isPaper
        ? const Color(0xFFB5532F)
        : const Color(0xFF34C759);
    final glowColor = theme.isPaper
        ? (widget.value
              ? const Color.fromRGBO(181, 83, 47, 0.28)
              : const Color.fromRGBO(20, 20, 19, 0.08))
        : (widget.value
              ? const Color.fromRGBO(52, 199, 89, 0.34)
              : const Color.fromRGBO(255, 255, 255, 0.12));

    final thumbWidth = (_pressed && enabled)
        ? PhoneSwitch.stretchedThumbWidth
        : PhoneSwitch.thumbSize;
    final thumbLeft = widget.value
        ? PhoneSwitch.trackWidth - PhoneSwitch.trackPadding - thumbWidth
        : PhoneSwitch.trackPadding;

    final sw = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: enabled ? (_) => _setPressed(true) : null,
      onPointerUp: enabled ? (_) => _setPressed(false) : null,
      onPointerCancel: enabled ? (_) => _setPressed(false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
        child: AnimatedScale(
          key: const Key('ev_phone_switch_scale'),
          scale: (_pressed && enabled) ? PhoneSwitch.pressedScale : 1.0,
          duration: scaleDuration,
          curve: _pressed ? EvCurves.soft : EvCurves.spring,
          child: AnimatedContainer(
            key: const Key('ev_phone_switch_track'),
            width: PhoneSwitch.trackWidth,
            height: PhoneSwitch.trackHeight,
            duration: bgDuration,
            curve: EvCurves.soft,
            decoration: BoxDecoration(
              color: widget.value ? activeBg : PhoneColors.input(theme),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                if (_pressed && enabled)
                  BoxShadow(
                    blurRadius: 8,
                    spreadRadius: 1,
                    color: glowColor,
                  )
                else if (widget.value && theme.isPaper)
                  const BoxShadow(
                    blurRadius: 6,
                    spreadRadius: 0.5,
                    color: Color.fromRGBO(181, 83, 47, 0.18),
                  ),
              ],
            ),
            child: Stack(
              children: [
                AnimatedPositioned(
                  key: const Key('ev_phone_switch_thumb_pos'),
                  left: thumbLeft,
                  top: PhoneSwitch.trackPadding,
                  duration: _pressed ? stretchDuration : moveDuration,
                  curve: EvCurves.spring,
                  child: AnimatedContainer(
                    key: const Key('ev_phone_switch_thumb'),
                    width: thumbWidth,
                    height: PhoneSwitch.thumbSize,
                    duration: stretchDuration,
                    curve: EvCurves.spring,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(
                        PhoneSwitch.thumbSize / 2,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          offset: Offset(0, 1),
                          blurRadius: 3,
                          color: Color.fromRGBO(0, 0, 0, 0.30),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!enabled) {
      return Opacity(opacity: 0.4, child: sw);
    }
    return sw;
  }
}

/// Radio indicator (`.radio`, 24×24) with `300ms` `EvCurves.spring` scale motion.
class PhoneRadio extends StatefulWidget {
  const PhoneRadio({super.key, required this.selected});

  final bool selected;

  static const Duration motionDuration = Duration(milliseconds: 300);

  @override
  State<PhoneRadio> createState() => _PhoneRadioState();
}

class _PhoneRadioState extends State<PhoneRadio>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: PhoneRadio.motionDuration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(PhoneRadio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      if (PhoneMotion.isDisabled(context)) {
        _pulse.value = 1.0;
      } else {
        _pulse.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final activeColor = theme.isPaper ? theme.priBg : PhoneColors.brand(theme);
    final duration = PhoneMotion.resolve(context, PhoneRadio.motionDuration);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = EvCurves.spring.transform(_pulse.value);
        final scale = _pulse.isAnimating
            ? (widget.selected ? 0.86 + 0.14 * t : 1.0)
            : 1.0;
        return Transform.scale(scale: scale, child: child);
      },
      child: AnimatedContainer(
        width: 24,
        height: 24,
        duration: duration,
        curve: EvCurves.spring,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: widget.selected ? activeColor : PhoneColors.input(theme),
            width: widget.selected ? 7 : 2,
          ),
        ),
      ),
    );
  }
}

/// Settings confirmation toast matching `.set-toast` / `.sbbar.ok` in
/// `proto.css` (lines 900–909 & 2122–2124).
class PhoneSettingsToast extends StatefulWidget {
  const PhoneSettingsToast({
    super.key,
    required this.text,
    this.isError = false,
  });

  final String text;
  final bool isError;

  @override
  State<PhoneSettingsToast> createState() => _PhoneSettingsToastState();
}

class _PhoneSettingsToastState extends State<PhoneSettingsToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (PhoneMotion.isDisabled(context)) {
      _enter.value = 1.0;
    } else if (_enter.status == AnimationStatus.dismissed) {
      _enter.forward();
    }
  }

  @override
  void didUpdateWidget(PhoneSettingsToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.isError != widget.isError) {
      if (PhoneMotion.isDisabled(context)) {
        _enter.value = 1.0;
      } else {
        _enter.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isPaper = theme.isPaper;
    final Color bg;
    final Border border;
    final List<BoxShadow> shadows;
    final Color textColor;
    final Color dotColor;

    if (widget.isError) {
      final err = isPaper
          ? const Color(0xFFC8463A)
          : const Color(0xFFE5484D);
      bg = const Color.fromRGBO(229, 72, 77, 0.14);
      border = Border.all(
        color: const Color.fromRGBO(229, 72, 77, 0.45),
        width: 1,
      );
      shadows = const [];
      textColor = err;
      dotColor = err;
    } else if (isPaper) {
      bg = const Color(0xFFFFFFFF);
      border = Border.all(color: const Color(0xFFD1CFC5), width: 1);
      shadows = const [
        BoxShadow(
          offset: Offset(0, 4),
          blurRadius: 14,
          color: Color.fromRGBO(20, 20, 19, 0.06),
        ),
      ];
      textColor = theme.ink;
      dotColor = const Color(0xFF5F7346);
    } else {
      bg = theme.glassSolid;
      border = Border.all(color: theme.glassEdge, width: 1);
      shadows = theme.glassShadow;
      textColor = theme.ink;
      dotColor = const Color(0xFF34C759);
    }

    return AnimatedBuilder(
      animation: _enter,
      builder: (context, child) {
        final t = EvCurves.out.transform(_enter.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, -6.0 * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: border,
          boxShadow: shadows,
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.text,
                style: PhoneText.body(
                  theme,
                  size: 14,
                  weight: FontWeight.w500,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
