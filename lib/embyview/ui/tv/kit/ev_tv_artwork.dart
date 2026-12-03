import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';

/// Scoped artwork loading gate (e.g., Wall A–Z jump) that defers new image
/// decodes until jumping settles, without rebuilding already-loaded images.
class EvTvArtworkGate extends InheritedWidget {
  const EvTvArtworkGate({super.key, required this.deferred, required super.child});

  final ValueListenable<bool> deferred;

  static ValueListenable<bool>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EvTvArtworkGate>()?.deferred;

  @override
  bool updateShouldNotify(EvTvArtworkGate oldWidget) => !identical(oldWidget.deferred, deferred);
}

/// Independent outer gate for route returns, including art which opts out of
/// the local A–Z/fast-scroll gate (e.g. a detail or home stage backdrop).
class EvTvReturnArtworkGate extends InheritedWidget {
  const EvTvReturnArtworkGate({super.key, required this.deferred, required super.child});
  final ValueListenable<bool> deferred;
  static ValueListenable<bool>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EvTvReturnArtworkGate>()?.deferred;
  @override
  bool updateShouldNotify(EvTvReturnArtworkGate oldWidget) => !identical(oldWidget.deferred, deferred);
}

/// TV artwork loader requesting `ArtworkRef.imageForWidth(physW)` + `ResizeImage`,
/// deferring new fetches while fast scrolling or gated, without `LayoutBuilder`,
/// `ImageFiltered`, or steady-state `Opacity`.
class EvTvArtwork extends StatefulWidget {
  const EvTvArtwork({
    super.key, required this.plan, this.width, this.height, this.designWidth,
    this.physicalWidthOverride, this.aspectRatio, this.borderRadius, this.overrideFit,
    this.showFallbackTitle = true, this.deferDuringFastScroll = true, this.fadeIn = true, this.overlay,
  });

  factory EvTvArtwork.ref({
    Key? key, required ArtworkRef? source, double? width, double? height,
    double? designWidth, int? physicalWidthOverride, double? aspectRatio, BorderRadius? borderRadius,
    BoxFit fit = BoxFit.cover, bool deferDuringFastScroll = true, bool fadeIn = true,
    String fallbackTitle = '', int fallbackColor = 0xff292522, Widget? overlay,
  }) => EvTvArtwork(
    key: key,
    plan: ArtworkPlan(
      layers: source != null ? [ArtworkLayer(source: source, fit: fit == BoxFit.cover ? ArtworkFit.cover : ArtworkFit.contain)] : const [],
      fallbackColor: fallbackColor, fallbackTitle: fallbackTitle,
    ),
    width: width, height: height, designWidth: designWidth, physicalWidthOverride: physicalWidthOverride,
    aspectRatio: aspectRatio, borderRadius: borderRadius, overrideFit: fit,
    showFallbackTitle: fallbackTitle.isNotEmpty, deferDuringFastScroll: deferDuringFastScroll, fadeIn: fadeIn, overlay: overlay,
  );

  final ArtworkPlan plan;
  final double? width, height, designWidth, aspectRatio;
  final int? physicalWidthOverride;
  final BorderRadius? borderRadius;
  final BoxFit? overrideFit;
  final bool showFallbackTitle, deferDuringFastScroll, fadeIn;
  final Widget? overlay;

  @override
  State<EvTvArtwork> createState() => _EvTvArtworkState();
}

class _EvTvArtworkState extends State<EvTvArtwork> {
  int _idx = 0;
  bool _logoFailed = false;
  String? _loadedKey;
  ValueListenable<bool>? _fastListenable;
  ValueListenable<bool>? _gateListenable;
  ValueListenable<bool>? _returnListenable;
  bool _deferred = false;

  static String _planKey(ArtworkPlan p) =>
      p.layers.map((l) => '${l.source.cacheKey}|${l.logo?.cacheKey}|${l.fit.index}|${l.blurred}|${l.text}').join(';');

  String? get _currentKey {
    final layers = widget.plan.layers;
    return _idx < layers.length ? '${_idx}_${layers[_idx].source.cacheKey}' : null;
  }

  bool get _isDeferredNow =>
      (_returnListenable?.value ?? false) ||
      (widget.deferDuringFastScroll && ((_fastListenable?.value ?? false) || (_gateListenable?.value ?? false)));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncListenables();
  }

  @override
  void didUpdateWidget(EvTvArtwork old) {
    super.didUpdateWidget(old);
    if (_planKey(old.plan) != _planKey(widget.plan)) {
      _idx = 0;
      _logoFailed = false;
      _loadedKey = null;
    }
    if (old.deferDuringFastScroll != widget.deferDuringFastScroll) {
      _syncListenables();
    } else {
      _deferred = _isDeferredNow;
    }
  }

  void _syncListenables() {
    final nextFast = widget.deferDuringFastScroll ? EvTvHoldScrollScope.maybeOf(context, listen: false)?.fastScrollingListenable : null;
    final nextGate = widget.deferDuringFastScroll ? EvTvArtworkGate.maybeOf(context) : null;
    if (!identical(_fastListenable, nextFast)) {
      _fastListenable?.removeListener(_onDeferChanged);
      _fastListenable = nextFast;
      _fastListenable?.addListener(_onDeferChanged);
    }
    if (!identical(_gateListenable, nextGate)) {
      _gateListenable?.removeListener(_onDeferChanged);
      _gateListenable = nextGate;
      _gateListenable?.addListener(_onDeferChanged);
    }
    final nextReturn = EvTvReturnArtworkGate.maybeOf(context);
    if (!identical(_returnListenable, nextReturn)) {
      _returnListenable?.removeListener(_onDeferChanged);
      _returnListenable = nextReturn;
      _returnListenable?.addListener(_onDeferChanged);
    }
    _deferred = _isDeferredNow;
  }

  void _onDeferChanged() {
    final next = _isDeferredNow;
    if (_deferred == next) return;
    _deferred = next;
    // Only rebuild if this artwork hasn't already started loading its current layer.
    final key = _currentKey;
    if (mounted && key != null && _loadedKey != key) {
      setState(() {});
    }
  }

  void _onError(int idx, {bool isLogo = false}) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _idx != idx) return;
    setState(() {
      if (isLogo && idx + 1 >= widget.plan.layers.length) { _logoFailed = true; }
      else { _idx = idx + 1; _logoFailed = false; }
    });
  });

  @override
  void dispose() {
    _fastListenable?.removeListener(_onDeferChanged);
    _gateListenable?.removeListener(_onDeferChanged);
    _returnListenable?.removeListener(_onDeferChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final w = widget.width ?? (widget.designWidth != null ? scale.dp(widget.designWidth!) : scale.viewport.width);
    final h = widget.height ??
        (widget.aspectRatio != null
            ? w / widget.aspectRatio!
            : (widget.designWidth == EvTvScale.designWidth ? scale.viewport.height : w * 9 / 16));
    final portrait = widget.aspectRatio != null ? widget.aspectRatio! < 1.0 : h > w;
    final layers = widget.plan.layers, hasLayer = _idx < layers.length;
    final key = hasLayer ? '${_idx}_${layers[_idx].source.cacheKey}' : null;

    Widget content = Stack(fit: StackFit.expand, children: [
      ColoredBox(color: theme.cardBg),
      if (!hasLayer) _fallback(theme, scale)
      else if (_deferred && key != null && _loadedKey != key)
        KeyedSubtree(key: const ValueKey('ev_tv_artwork_deferred'), child: _fallback(theme, scale))
      else _layer(theme, scale, layers[_idx], _idx, key!, w, h, portrait),
      if (widget.overlay != null) Positioned.fill(child: widget.overlay!),
    ]);
    if (widget.borderRadius != null) content = ClipRRect(borderRadius: widget.borderRadius!, child: content);
    if (widget.width != null || widget.height != null) return SizedBox(width: widget.width, height: widget.height, child: content);
    return widget.aspectRatio != null ? AspectRatio(aspectRatio: widget.aspectRatio!, child: content) : content;
  }

  Widget _layer(EvTheme theme, EvTvScale scale, ArtworkLayer layer, int idx, String key, double w, double h, bool portrait) {
    _loadedKey = key;
    final fit = widget.overrideFit ?? (layer.fit == ArtworkFit.cover ? BoxFit.cover : BoxFit.contain);
    final hasLogo = layer.logo != null && !_logoFailed;
    final text = hasLogo ? null : (layer.text ?? (_logoFailed && widget.plan.fallbackTitle.isNotEmpty ? widget.plan.fallbackTitle : null));
    final hasOverlay = hasLogo || (text != null && text.isNotEmpty);
    final rawPhysW = widget.physicalWidthOverride ??
        scale.physicalWidthForLogical(widget.designWidth != null ? scale.dp(widget.designWidth!) : w);
    final physW = layer.blurred ? math.min(64, rawPhysW) : rawPhysW;
    final imageKey = ValueKey('ev_tv_art_${idx}_${layer.source.cacheKey}_$physW');

    Widget img = Image(
      key: imageKey,
      image: ResizeImage.resizeIfNeeded(physW, null, layer.source.imageForWidth(physW)),
      fit: fit, gaplessPlayback: true, filterQuality: FilterQuality.medium,
      alignment: portrait && fit == BoxFit.cover && hasOverlay ? const Alignment(-0.4, 0.0) : Alignment.center,
      frameBuilder: (_, child, frame, sync) {
        if (sync) return child;
        if (frame == null) return _fallback(theme, scale, loading: true);
        if (!widget.fadeIn) return child;
        return _EvTvImageFadeIn(
          key: ValueKey('ev_tv_art_fade_${idx}_${layer.source.cacheKey}_$physW'),
          child: child,
        );
      },
      errorBuilder: (_, _, _) { _onError(idx); return _fallback(theme, scale, loading: idx + 1 < widget.plan.layers.length); },
    );
    if (layer.blurred) img = ClipRect(child: Transform.scale(scale: 1.08, child: img));
    if (!hasOverlay) return img;
    final logoW = math.max(1, (physW * 0.62).ceil());
    return Stack(fit: StackFit.expand, children: [
      img,
      IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: portrait
          ? const LinearGradient(begin: Alignment.bottomCenter, end: Alignment(0, -0.2), colors: [Color.fromRGBO(0, 0, 0, 0.72), Color.fromRGBO(0, 0, 0, 0)])
          : const LinearGradient(begin: Alignment(-0.36, 1), end: Alignment(0.45, -0.35), stops: [0, 0.58], colors: [Color.fromRGBO(0, 0, 0, 0.62), Color.fromRGBO(0, 0, 0, 0)])))),
      if (hasLogo) Positioned(
        left: w * 0.06, bottom: h * 0.12,
        child: IgnorePointer(child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w * 0.62, maxHeight: h * 0.34),
          child: Image(
            key: ValueKey('ev_tv_art_logo_${idx}_${layer.logo!.cacheKey}'),
            image: ResizeImage.resizeIfNeeded(logoW, null, layer.logo!.imageForWidth(logoW)),
            fit: BoxFit.contain, alignment: Alignment.bottomLeft, filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) { _onError(idx, isLogo: true); return const SizedBox.shrink(); },
          ),
        )),
      ),
      if (text != null && text.isNotEmpty) Positioned(
        left: w * 0.06, right: w * 0.06, bottom: h * 0.11,
        child: IgnorePointer(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.displayStyle(scale.bodyFont(24), color: const Color(0xFFFFFFFF), height: 1.15)
              .copyWith(shadows: const [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.6))]))),
      ),
    ]);
  }

  Widget _fallback(EvTheme theme, EvTvScale scale, {bool loading = false}) {
    final isPaper = theme.isPaper;
    final rawColor = widget.plan.fallbackColor;
    final tint = rawColor == 0xff292522 && widget.plan.fallbackTitle.isNotEmpty
        ? theme.zoneColor(widget.plan.fallbackTitle.codeUnits.fold<int>(0, (h, c) => h * 31 + c))
        : Color(rawColor);
    return DecoratedBox(
      key: ValueKey(loading ? 'ev_tv_artwork_loading' : 'ev_tv_artwork_fallback'),
      decoration: isPaper ? const BoxDecoration(color: Color(0xFFE8E6DC))
          : const BoxDecoration(gradient: LinearGradient(begin: Alignment(-0.35, -1), end: Alignment(0.35, 1), colors: [Color(0xFF26262D), Color(0xFF141418)])),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.bottomLeft, radius: 1.2,
          stops: isPaper ? const [0, 0.65] : const [0, 0.6], colors: [tint.withValues(alpha: isPaper ? 0.45 : 0.50), tint.withValues(alpha: 0)])),
        child: widget.showFallbackTitle && widget.plan.fallbackTitle.isNotEmpty
            ? Align(alignment: Alignment.bottomLeft, child: Padding(padding: EdgeInsets.all(scale.dp(16)),
                child: Text(widget.plan.fallbackTitle, maxLines: 3, overflow: TextOverflow.ellipsis,
                  style: theme.displayStyle(scale.bodyFont(22), color: isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF), height: 1.2))))
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// One-shot `FadeTransition` for asynchronous image decode that unwraps itself
/// completely on completion so steady-state images have zero opacity layer.
class _EvTvImageFadeIn extends StatefulWidget {
  const _EvTvImageFadeIn({super.key, required this.child});
  final Widget child;

  @override
  State<_EvTvImageFadeIn> createState() => _EvTvImageFadeInState();
}

class _EvTvImageFadeInState extends State<_EvTvImageFadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: EvDurations.fast);
  late final Animation<double> _anim = CurvedAnimation(parent: _ctrl, curve: EvCurves.soft);
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted && !_done) setState(() => _done = true);
    });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _done ? widget.child : FadeTransition(opacity: _anim, child: widget.child);
}
