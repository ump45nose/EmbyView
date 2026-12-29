import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';

const _kWhite = Color(0xFFFFFFFF);
const _kBlack = Color(0xFF000000);

/// Tracks UI first-frame latency from player mount until the first post-frame
/// callback after [PlaybackSnapshot] enters a renderable video phase, while
/// logging native [PlaybackSnapshot.firstFrameLatency] separately.
class EvFirstFrameTracker {
  EvFirstFrameTracker({
    DateTime Function()? clock,
    DateTime? startedAt,
    void Function(String message)? log,
  }) : _clock = clock ?? (startedAt != null ? DateTime.now : null),
       _log = log ?? debugPrint,
       _startedAt = startedAt ?? clock?.call(),
       _sw = (clock == null && startedAt == null) ? (Stopwatch()..start()) : null;

  final DateTime Function()? _clock;
  final void Function(String message) _log;
  DateTime? _startedAt;
  final Stopwatch? _sw;
  Duration? _uiLatency, _nativeLatency;
  int? _gen;
  bool _awaiting = false, _loggedNative = false, _disposed = false;

  Duration? get uiFirstFrameLatency => _uiLatency;
  Duration? get nativeFirstFrameLatency => _nativeLatency;
  bool get recorded => _uiLatency != null;

  Duration get elapsed {
    if (_uiLatency != null) return _uiLatency!;
    if (_clock != null && _startedAt != null) {
      final d = _clock().difference(_startedAt!);
      return d.isNegative ? Duration.zero : d;
    }
    return _sw?.elapsed ?? Duration.zero;
  }

  static bool isVideoReady(PlaybackSnapshot s) =>
      s.phase == PlaybackPhase.playing ||
      ((s.phase == PlaybackPhase.paused || s.phase == PlaybackPhase.buffering) &&
          s.firstFrameLatency != null);

  void observe(PlaybackSnapshot snap, {VoidCallback? onRecorded}) {
    if (_disposed) return;
    if (_gen != null && snap.generation != _gen) {
      reset(generation: snap.generation);
    } else {
      _gen ??= snap.generation;
    }
    if (snap.firstFrameLatency != null) {
      _nativeLatency = snap.firstFrameLatency;
      if (recorded && !_loggedNative) {
        _loggedNative = true;
        _log('[EvFirstFrameTracker] gen=${snap.generation} item=${snap.target.itemId} nativeFirstFrameLatency=${_nativeLatency!.inMilliseconds}ms');
      }
    }
    if (recorded || _awaiting || !isVideoReady(snap)) return;
    _awaiting = true;
    final gen = snap.generation, id = snap.target.itemId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _gen != gen) return;
      _awaiting = false;
      if (recorded) return;
      final measured = elapsed;
      _uiLatency = measured;
      _sw?.stop();
      final nativeMs = _nativeLatency?.inMilliseconds;
      _loggedNative = nativeMs != null;
      _log('[EvFirstFrameTracker] gen=$gen item=$id uiFirstFrameLatency=${measured.inMilliseconds}ms nativeFirstFrameLatency=${nativeMs != null ? '${nativeMs}ms' : 'null'}');
      onRecorded?.call();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void reset({int? generation}) {
    if (_disposed) return;
    _gen = generation;
    _uiLatency = _nativeLatency = null;
    _awaiting = _loggedNative = false;
    if (_clock != null) { _startedAt = _clock(); } else { _sw?..reset()..start(); }
  }

  void dispose() { _disposed = true; _sw?.stop(); }
}

/// Clips the player surface from [origin] (or 12% inset) to fullscreen (`0->1`).
class EvPlayerOpeningClip extends StatelessWidget {
  const EvPlayerOpeningClip({
    super.key, required this.child, this.origin,
    required this.expandProgress, this.cornerRadius = 20.0,
  });

  final Widget child;
  final Rect? origin;
  final double expandProgress, cornerRadius;

  @override
  Widget build(BuildContext context) {
    final t = expandProgress.clamp(0.0, 1.0);
    return t >= 1.0 ? child : ClipRRect(clipper: _OpeningClipper(origin, t, cornerRadius), child: child);
  }
}

class _OpeningClipper extends CustomClipper<RRect> {
  const _OpeningClipper(this.origin, this.progress, this.cornerRadius);
  final Rect? origin;
  final double progress, cornerRadius;

  @override
  RRect getClip(Size s) {
    final full = Offset.zero & s;
    final raw = origin ?? Rect.fromLTRB(s.width * 0.12, s.height * 0.12, s.width * 0.88, s.height * 0.88);
    final start = Rect.fromLTRB(
      raw.left.clamp(0.0, s.width), raw.top.clamp(0.0, s.height),
      raw.right.clamp(0.0, s.width), raw.bottom.clamp(0.0, s.height),
    );
    return RRect.fromRectAndRadius(
      Rect.lerp(start, full, progress) ?? full,
      Radius.circular(ui.lerpDouble(cornerRadius, 0.0, progress) ?? 0.0),
    );
  }

  @override
  bool shouldReclip(_OpeningClipper o) =>
      o.origin != origin || o.progress != progress || o.cornerRadius != cornerRadius;
}

/// Full-screen opening overlay (`.prep`) with blurred backdrop, shimmering logo,
/// first-frame status text, and failure retry/back actions.
class EvPlayerOpeningOverlay extends StatefulWidget {
  const EvPlayerOpeningOverlay({
    super.key,
    required this.snapshot,
    this.art,
    this.version,
    this.detail,
    this.specBadges,
    required this.uiFirstFrameLatency,
    required this.done,
    this.holdVisible = false,
    this.retryAttempt = 1,
    this.retryNonce = 0,
    this.retryCountdownSeconds = 30,
    this.autoTickRetry = true,
    this.onBack,
    this.onRetry,
  });

  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final MediaVersion? version;
  final MediaDetail? detail;
  final List<MediaSpecBadge>? specBadges;
  final Duration? uiFirstFrameLatency;
  final bool done, holdVisible, autoTickRetry;
  final int retryAttempt, retryNonce, retryCountdownSeconds;
  final VoidCallback? onBack, onRetry;

  @override
  State<EvPlayerOpeningOverlay> createState() => _EvPlayerOpeningOverlayState();
}

class _EvPlayerOpeningOverlayState extends State<EvPlayerOpeningOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _shimmer;
  late final AnimationController _specCtrl;
  bool _logoFailed = false;
  bool get _hidden => widget.done && !widget.holdVisible;
  bool get _shouldShimmer => !_hidden && widget.snapshot.phase != PlaybackPhase.failed;

  List<MediaSpecBadge> get _resolvedBadges {
    if (widget.specBadges != null) return widget.specBadges!;
    return playbackSpecBadges(
      snapshot: widget.snapshot,
      version: widget.version,
      detail: widget.detail,
    );
  }

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
    _specCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
    if (_shouldShimmer) _shimmer.repeat();
    if (!_hidden && _resolvedBadges.isNotEmpty) {
      _specCtrl.forward();
    }
  }

  @override
  void didUpdateWidget(EvPlayerOpeningOverlay old) {
    super.didUpdateWidget(old);
    if ((old.art?.logo ?? old.snapshot.item?.art.logo)?.cacheKey !=
        (widget.art?.logo ?? widget.snapshot.item?.art.logo)?.cacheKey) {
      _logoFailed = false;
    }
    if (old.snapshot.generation != widget.snapshot.generation ||
        old.snapshot.target.itemId != widget.snapshot.target.itemId) {
      _specCtrl.reset();
      if (!_hidden && _resolvedBadges.isNotEmpty) {
        _specCtrl.forward();
      }
    } else if (!_hidden && _resolvedBadges.isNotEmpty && _specCtrl.value == 0 && !_specCtrl.isAnimating) {
      _specCtrl.forward();
    }
    if (!_shouldShimmer) {
      if (_shimmer.isAnimating) _shimmer.stop();
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    _specCtrl.dispose();
    super.dispose();
  }

  ArtworkRef? _backdrop() =>
      widget.art?.stage.layers.firstOrNull?.source ??
      widget.snapshot.item?.art.stage.layers.firstOrNull?.source ??
      widget.art?.backdrops.firstOrNull ?? widget.snapshot.item?.art.backdrops.firstOrNull ??
      widget.art?.landscape.layers.firstOrNull?.source ??
      widget.snapshot.item?.art.landscape.layers.firstOrNull?.source;

  String _status() {
    final s = widget.snapshot;
    if (s.phase == PlaybackPhase.failed) {
      return s.failure?.reason.trim().isNotEmpty == true ? s.failure!.reason : '播放失败';
    }
    if (widget.uiFirstFrameLatency != null) {
      return '已就绪';
    }
    return s.phase == PlaybackPhase.opening || s.phase == PlaybackPhase.buffering
        ? '正在加载影片…'
        : '正在准备播放…';
  }

  Widget _buildSpecSequence(EvScale scale, List<MediaSpecBadge> badges) {
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _specCtrl,
      builder: (_, _) {
        final elapsedMs = disableAnimations ? 9999.0 : _specCtrl.value * 2400.0;
        return Wrap(
          key: const Key('ev_player_opening_specs'),
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: scale.rem(0.75),
          runSpacing: scale.rem(0.5),
          children: [
            for (var i = 0; i < badges.length; i++)
              _buildStaggeredBadge(badges[i], i, elapsedMs),
          ],
        );
      },
    );
  }

  Widget _buildStaggeredBadge(
    MediaSpecBadge badge,
    int index,
    double elapsedMs,
  ) {
    final startMs = index * 380.0 + 350.0;
    final t = ((elapsedMs - startMs) / 700.0).clamp(0.0, 1.0);
    final eased = EvCurves.out.transform(t);
    final opacity = 0.18 + 0.82 * eased;
    return Opacity(
      key: Key('ev_opening_spec_${badge.name}'),
      opacity: opacity,
      child: EvSpecBadge(badge: badge, onDark: true, scaleFactor: 1.25),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final item = widget.snapshot.item;
    final bg = _backdrop();
    final logo = widget.art?.logo ?? item?.art.logo;
    final episodeHeading = evFormatPauseEpisodeTitle(item, widget.snapshot.target);
    final isEpisode = episodeHeading != null;
    final seriesTitle = item?.seriesName?.trim() ?? '';
    final itemTitle = item?.title.trim() ?? '';
    final title = isEpisode
        ? (seriesTitle.isNotEmpty
            ? seriesTitle
            : (itemTitle.isNotEmpty ? itemTitle : widget.snapshot.target.itemId))
        : (itemTitle.isNotEmpty ? itemTitle : widget.snapshot.target.itemId);
    final failed = widget.snapshot.phase == PlaybackPhase.failed;

    Widget emblem = logo != null && !_logoFailed
        ? ConstrainedBox(
            constraints: BoxConstraints(maxHeight: scale.rem(6.5), maxWidth: scale.rem(24)),
            child: Image(
              key: ValueKey('ev_opening_logo_${logo.cacheKey}'),
              image: logo.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_logoFailed) setState(() => _logoFailed = true);
                });
                return const SizedBox.shrink();
              },
            ),
          )
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: scale.rem(36)),
            child: Text(
              title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.displayStyle(scale.rem(3.5), color: _kWhite, height: 1.08),
            ),
          );

    if (!failed) {
      emblem = AnimatedBuilder(
        animation: _shimmer,
        builder: (_, child) {
          final x = 2.0 - Curves.easeInOut.transform(_shimmer.value) * 4.0;
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (b) => LinearGradient(
              begin: Alignment(x - 0.9, -0.18), end: Alignment(x + 0.9, 0.18),
              stops: const [0.25, 0.5, 0.75],
              colors: const [Color(0x80FFFFFF), _kWhite, Color(0x80FFFFFF)],
            ).createShader(b),
            child: child,
          );
        },
        child: emblem,
      );
    }

    return IgnorePointer(
      ignoring: _hidden,
      child: AnimatedOpacity(
        key: const Key('ev_player_opening'),
        opacity: _hidden ? 0.0 : 1.0,
        // It leaves gently but comes at once: the old picture is already gone.
        duration: _hidden ? const Duration(milliseconds: 800) : Duration.zero,
        curve: EvCurves.soft,
        child: ColoredBox(
          color: _kBlack,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (bg != null)
                ClipRect(
                  child: Opacity(
                    opacity: scale.isBig ? 0.22 : 0.35,
                    child: Transform.scale(
                      scale: 1.1,
                      child: scale.isBig
                          ? Image(
                              key: ValueKey('ev_opening_bg_${bg.cacheKey}'),
                              image: bg.image,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            )
                          : ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                              child: Image(
                                key: ValueKey('ev_opening_bg_${bg.cacheKey}'),
                                image: bg.image,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.low,
                                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                              ),
                            ),
                    ),
                  ),
                ),
              Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: scale.gutter),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      emblem,
                      if (!failed && isEpisode) ...[
                        SizedBox(height: scale.rem(0.75)),
                        Text(
                          episodeHeading,
                          key: const Key('ev_player_opening_episode'),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(
                            scale.font(1.125),
                            fontWeight: FontWeight.w500,
                            color: const Color.fromRGBO(255, 255, 255, 0.78),
                          ),
                        ),
                      ],
                      if (!failed && _resolvedBadges.isNotEmpty) ...[
                        SizedBox(height: scale.rem(1.25)),
                        _buildSpecSequence(scale, _resolvedBadges),
                      ],
                      if (failed) ...[
                        SizedBox(height: scale.rem(1.25)),
                        EvPlayerErrorCard(
                          failure: widget.snapshot.failure,
                          retryAttempt: widget.retryAttempt,
                          retryNonce: widget.retryNonce,
                          countdownSeconds: widget.retryCountdownSeconds,
                          autoTick: widget.autoTickRetry,
                          onRetry: widget.onRetry,
                          onBack: widget.onBack,
                        ),
                      ] else ...[
                        SizedBox(height: scale.rem(_resolvedBadges.isNotEmpty ? 1.0 : 1.5)),
                        Text(
                          _status(),
                          key: const Key('ev_player_opening_status'),
                          textAlign: TextAlign.center,
                          style: theme
                              .bodyStyle(scale.font(0.9375), color: const Color.fromRGBO(255, 255, 255, 0.72))
                              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
