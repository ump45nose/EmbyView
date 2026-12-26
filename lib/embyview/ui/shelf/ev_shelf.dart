import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/components/ev_shelf_header.dart';
import 'package:moonfin/embyview/ui/shelf/ev_card.dart';
import 'package:moonfin/embyview/ui/shelf/ev_skeleton.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Pure layout calculator mirroring `proto.js` `fit(base)` so every shelf fits
/// an integer number of full cards plus exactly 0.25 of the next card peeking.
abstract final class EvShelfLayout {
  static const double landscapeBaseRem = 19.5;
  static const double posterBaseRem = 11.0;
  static const double episodeBaseRem = 20.0;
  static const double personBaseRem = 7.5;
  static const double gapRem = 1.25;
  static const double peekFraction = 0.25;

  static double baseRemFor(
    EvCardStyle style, {
    EvSizeClass sizeClass = EvSizeClass.desk,
  }) => switch (sizeClass) {
    EvSizeClass.big =>
      style == EvCardStyle.landscape
          ? EvScale.bigLandscapeRem
          : EvScale.bigPosterRem,
    EvSizeClass.phone => style == EvCardStyle.landscape ? 15.0 : 6.5,
    EvSizeClass.desk =>
      style == EvCardStyle.landscape ? landscapeBaseRem : posterBaseRem,
  };

  /// Inter-card gap (`1.25rem` desk, `1.0rem` big, `0.75rem` phone).
  static double gap(EvScale scale) => scale.cardGap;

  /// Integer count of full cards visible inside `viewportWidth - gutter`.
  static int visibleFullCards({
    required double viewportWidth,
    required EvScale scale,
    required EvCardStyle style,
    double? baseRem,
  }) {
    final avail = math.max(0.0, viewportWidth - scale.gutter);
    final unit =
        scale.rem(baseRem ?? baseRemFor(style, sizeClass: scale.sizeClass)) +
        gap(scale);
    return unit <= 0 ? 1 : math.max(1, (avail / unit - peekFraction).round());
  }

  /// Exact card width so `n` full cards + `n` gaps + `0.25` card == `avail`.
  static double cardWidth({
    required double viewportWidth,
    required EvScale scale,
    required EvCardStyle style,
    double? baseRem,
  }) {
    final avail = math.max(0.0, viewportWidth - scale.gutter);
    final g = gap(scale);
    final n = visibleFullCards(
      viewportWidth: viewportWidth, scale: scale, style: style, baseRem: baseRem,
    );
    return math.max(0.0, (avail - n * g) / (n + peekFraction));
  }
}

/// Horizontal media shelf using [EvShelfHeader] (position slider + always-visible
/// 「查看全部」), [EvShelfLayout] for `N + 0.25` peek width, and auto-scroll for
/// keyboard-focused cards with `--g` scroll padding.
class EvShelf extends StatefulWidget {
  const EvShelf({
    super.key,
    required this.title,
    this.items = const [],
    this.resumeItems,
    this.itemCount,
    this.itemBuilder,
    this.style = EvCardStyle.poster,
    this.badge,
    this.newBadge,
    this.moreLabel,
    this.onMoreTap,
    this.loading = false,
    this.skeletonCount = 6,
    this.cardBaseRem,
    this.onCardTap,
    this.onCardPlay,
    this.onCardActivateWithOrigin,
    this.onCardHoverChanged,
    this.onCardFocusChanged,
    this.cardFocusNodeBuilder,
    this.onCardKeyEvent,
    this.controller,
  });

  final String title;
  final List<MediaCard> items;
  final List<ResumeCard>? resumeItems;
  final int? itemCount;
  final IndexedWidgetBuilder? itemBuilder;
  final EvCardStyle style;
  final String? badge;
  final String? newBadge;
  final String? moreLabel;
  final VoidCallback? onMoreTap;
  final bool loading;
  final int skeletonCount;
  final double? cardBaseRem;
  final ValueChanged<MediaCard>? onCardTap;
  final ValueChanged<MediaCard>? onCardPlay;
  final void Function(MediaCard card, Rect origin)? onCardActivateWithOrigin;
  final void Function(MediaCard card, bool hovered)? onCardHoverChanged;
  final void Function(MediaCard card, bool focused)? onCardFocusChanged;
  final FocusNode? Function(int index)? cardFocusNodeBuilder;
  final KeyEventResult Function(int index, KeyEvent event)? onCardKeyEvent;
  final ScrollController? controller;

  @override
  State<EvShelf> createState() => _EvShelfState();
}

class _EvShelfState extends State<EvShelf> {
  ScrollController? _ownedController;
  double? _sliderFraction;
  double _sliderOffset = 0.0;

  ScrollController get _controller => widget.controller ?? (_ownedController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncHeaderSlider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeaderSlider());
  }

  @override
  void didUpdateWidget(EvShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownedController)?.removeListener(_syncHeaderSlider);
      _controller.addListener(_syncHeaderSlider);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeaderSlider());
  }

  @override
  void dispose() {
    _controller.removeListener(_syncHeaderSlider);
    _ownedController?.dispose();
    super.dispose();
  }

  void _syncHeaderSlider() {
    if (!mounted) return;
    if (!_controller.hasClients) {
      if (_sliderFraction != null) setState(() => _sliderFraction = null);
      return;
    }
    final pos = _controller.position;
    if (!pos.hasViewportDimension || !pos.hasContentDimensions) return;
    final viewport = pos.viewportDimension, maxExtent = pos.maxScrollExtent;
    final total = viewport + maxExtent;
    final frac = total <= 0 ? 1.0 : (viewport / total).clamp(0.0, 1.0);
    final overflows = frac <= 0.995 && maxExtent > 0.5;
    final nextFrac = overflows ? frac : null;
    final nextOffset = overflows
        ? (pos.pixels / maxExtent).clamp(0.0, 1.0) * (1.0 - frac).clamp(0.0, 1.0)
        : 0.0;
    if (nextFrac != _sliderFraction || (nextOffset - _sliderOffset).abs() > 0.002) {
      setState(() {
        _sliderFraction = nextFrac;
        _sliderOffset = nextOffset;
      });
    }
  }

  int get _effectiveCount => widget.itemBuilder != null
      ? (widget.itemCount ?? widget.resumeItems?.length ?? widget.items.length)
      : (widget.resumeItems?.length ?? widget.items.length);

  void _ensureVisible(int i, double cardW, double gap, double gutter, double vw) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    if (!pos.hasContentDimensions) return;
    final left = gutter + i * (cardW + gap), right = left + cardW;
    double? target;
    if (left - gutter < pos.pixels) {
      target = (left - gutter).clamp(0.0, pos.maxScrollExtent);
    } else if (right + gutter > pos.pixels + vw) {
      // Snap to a card edge so the first visible card lines up with the title.
      final step = cardW + gap;
      target = (((right + gutter - vw) / step - 0.01).ceil() * step).clamp(0.0, pos.maxScrollExtent);
    }
    if (target != null && (target - pos.pixels).abs() > 0.5) {
      _controller.animateTo(target, duration: EvDurations.normal, curve: EvCurves.out);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return EvShelfSkeleton(
        style: widget.style,
        count: widget.skeletonCount,
        title: widget.title.isNotEmpty ? widget.title : null,
        baseRem: widget.cardBaseRem,
      );
    }

    final scale = EvScale.of(context);
    final gutter = scale.gutter, gap = EvShelfLayout.gap(scale);
    final count = _effectiveCount;

    return Padding(
      padding: EdgeInsets.only(bottom: scale.rem(scale.isBig ? 0.5 : 0.75)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vw = constraints.hasBoundedWidth && constraints.maxWidth > 0
              ? constraints.maxWidth
              : scale.size.width;
          final cardW = EvShelfLayout.cardWidth(
            viewportWidth: vw, scale: scale, style: widget.style, baseRem: widget.cardBaseRem,
          );

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(scale, gutter),
              NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => _syncHeaderSlider());
                  return false;
                },
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                  child: _buildShelfRail(context, scale, count, cardW, gap, gutter, vw),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(EvScale scale, double gutter) {
    final hasMore = widget.onMoreTap != null;
    final rawMoreLabel = widget.moreLabel?.trim() ?? '';
    final moreLabel = hasMore ? (rawMoreLabel.isNotEmpty ? rawMoreLabel : '查看全部') : '';
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 0),
      child: EvShelfHeader(
        title: widget.title,
        subtitle: widget.badge,
        newBadge: widget.newBadge,
        sliderOffset: _sliderOffset,
        sliderFraction: _sliderFraction,
        showAllLabel: moreLabel,
        onShowAll: widget.onMoreTap,
      ),
    );
  }

  Widget _buildShelfRail(
    BuildContext context,
    EvScale scale,
    int count,
    double cardW,
    double gap,
    double gutter,
    double vw,
  ) {
    final topPad = scale.rem(scale.isBig ? 0.5 : 0.875);
    final bottomPad = scale.rem(0.75);
    if (widget.itemBuilder != null) {
      return SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.fromLTRB(gutter, topPad, gutter, bottomPad),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) SizedBox(width: gap),
              _buildItem(context, i, cardW, gap, gutter, vw),
            ],
          ],
        ),
      );
    }

    // Standard EvCard shelves use a lazy horizontal ListView with fixed
    // itemExtent so only visible + adjacent cards mount and fetch covers.
    final artHeight = cardW / EvCard.aspectRatioFor(widget.style);
    final collectionTopPad = widget.style == EvCardStyle.collection ? scale.rem(0.625) : 0.0;
    final isLandscape = widget.style == EvCardStyle.landscape;
    final hasSubtitle = isLandscape &&
        (widget.resumeItems != null ||
            widget.items.any((c) => c.year != null || c.genres.isNotEmpty));
    // Extra vertical allowance covers 7% focus scale + Bravia CJK 1.28x line height.
    final titleBlockHeight = scale.rem(0.375) +
        scale.font(1.0) * 1.45 +
        (hasSubtitle ? scale.rem(0.1875) + scale.font(0.875) * 1.45 : 0.0) +
        scale.rem(scale.isBig ? 0.75 : 0.5);
    final listHeight = topPad + collectionTopPad + artHeight + titleBlockHeight + bottomPad;

    return SizedBox(
      height: listHeight,
      child: ListView.builder(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        scrollCacheExtent: ScrollCacheExtent.pixels(cardW + gap),
        itemExtent: cardW + gap,
        padding: EdgeInsets.fromLTRB(gutter, topPad, math.max(0.0, gutter - gap), bottomPad),
        itemCount: count,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsets.only(right: gap),
          child: Align(
            alignment: Alignment.topLeft,
            child: _buildItem(context, i, cardW, gap, gutter, vw),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int i, double cardW, double gap, double gutter, double vw) {
    if (widget.itemBuilder != null) {
      return Focus(
        skipTraversal: true,
        onFocusChange: (f) { if (f) _ensureVisible(i, cardW, gap, gutter, vw); },
        child: SizedBox(width: cardW, child: widget.itemBuilder!(context, i)),
      );
    }
    final resume = widget.resumeItems?[i];
    final card = resume?.card ?? widget.items[i];
    final isLandscape = widget.style == EvCardStyle.landscape;
    Widget item = EvCard(
      card: card,
      style: widget.style,
      resume: resume,
      width: cardW,
      alwaysShowLabel: true,
      showSubtitle: isLandscape,
      focusNode: widget.cardFocusNodeBuilder?.call(i),
      onTap: widget.onCardTap != null ? () => widget.onCardTap!(card) : null,
      onPlay: widget.onCardPlay != null ? () => widget.onCardPlay!(card) : null,
      onActivateWithOrigin: widget.onCardActivateWithOrigin != null
          ? (origin) => widget.onCardActivateWithOrigin!(card, origin)
          : null,
      onHoverChanged: widget.onCardHoverChanged != null
          ? (hovered) => widget.onCardHoverChanged!(card, hovered)
          : null,
      onFocusChanged: (f) {
        if (f) _ensureVisible(i, cardW, gap, gutter, vw);
        widget.onCardFocusChanged?.call(card, f);
      },
    );
    if (widget.onCardKeyEvent != null) {
      item = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) => widget.onCardKeyEvent!(i, event),
        child: item,
      );
    }
    return item;
  }
}
