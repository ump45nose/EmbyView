import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';

/// Binary 0 <-> 1 visibility fade that only wraps its child in a `FadeTransition`
/// during the transition itself. In steady state it returns [child] directly
/// when visible or [hiddenPlaceholder] (default `SizedBox.shrink`) when hidden.
class EvTvVisibilityFade extends StatefulWidget {
  const EvTvVisibilityFade({
    super.key,
    required this.visible,
    required this.child,
    this.duration = EvDurations.fast,
    this.curve = EvCurves.out,
    this.hiddenPlaceholder = const SizedBox.shrink(),
  });

  final bool visible;
  final Widget child;
  final Duration duration;
  final Curve curve;
  final Widget hiddenPlaceholder;

  @override
  State<EvTvVisibilityFade> createState() => _EvTvVisibilityFadeState();
}

class _EvTvVisibilityFadeState extends State<EvTvVisibilityFade> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.visible ? 1.0 : 0.0,
  );
  late CurvedAnimation _anim = CurvedAnimation(parent: _ctrl, curve: widget.curve);
  late bool _animating = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if ((status == AnimationStatus.completed || status == AnimationStatus.dismissed) && _animating && mounted) {
      setState(() => _animating = false);
    }
  }

  @override
  void didUpdateWidget(EvTvVisibilityFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) _ctrl.duration = widget.duration;
    if (oldWidget.curve != widget.curve) {
      _anim.dispose();
      _anim = CurvedAnimation(parent: _ctrl, curve: widget.curve);
    }
    if (oldWidget.visible != widget.visible) {
      _animating = true;
      if (widget.visible) { _ctrl.forward(); } else { _ctrl.reverse(); }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_animating) {
      return widget.visible ? widget.child : widget.hiddenPlaceholder;
    }
    return FadeTransition(opacity: _anim, child: widget.child);
  }
}

/// Shared TV status & score accent colors across Cinema and Paper themes.
Color evTvScoreColor(EvTheme theme) => theme.isPaper ? const Color(0xFFB5532F) : const Color(0xFFF5C451);
Color evTvOkColor(EvTheme theme) => theme.isPaper ? const Color(0xFF5F8A4E) : const Color(0xFF7FD3A6);
Color evTvErrorColor(EvTheme theme) => theme.isPaper ? const Color(0xFFC8463A) : const Color(0xFFFF6B5A);
Color evTvWarnColor(EvTheme theme) => theme.isPaper ? const Color(0xFFB5532F) : const Color(0xFFFFB547);

const kEvTvAvatarPalette = [
  Color(0xFFE8C27A), Color(0xFF7FA7FF), Color(0xFF5FD3A6),
  Color(0xFFFF8060), Color(0xFFB7A6FF), Color(0xFFEC78AA),
];

/// Media specification chip data rendered on TV stage and detail headers.
@immutable
class EvTvSpecChip {
  const EvTvSpecChip(this.label, {this.highlighted = false});
  final String label;
  final bool highlighted;
}

/// Builds specification chips strictly from real metadata on [card].
List<EvTvSpecChip> evTvSpecChips(
  MediaCard card, {
  MediaQuality? qualityOverride,
  int? seasonsCount,
  int? totalEpisodes,
  bool includeRating = false,
  bool includeSeriesSpan = true,
}) {
  final chips = <EvTvSpecChip>[];
  if (includeSeriesSpan && card.kind == MediaKind.series) {
    final sc = seasonsCount ?? card.childCount ?? 0, ec = totalEpisodes ?? 0;
    if (sc > 0 && ec > 0) { chips.add(EvTvSpecChip('$sc 季 · $ec 集')); }
    else if (sc > 0) { chips.add(EvTvSpecChip('$sc 季')); }
    else if (ec > 0) { chips.add(EvTvSpecChip('$ec 集')); }
  }
  final rating = includeRating ? (card.rating?.trim() ?? '') : '';
  if (rating.isNotEmpty) chips.add(EvTvSpecChip(rating));
  final q = qualityOverride ?? card.quality;
  if (q == null) return chips;
  final res = q.resolution?.trim() ?? '';
  if (res.isNotEmpty) {
    final up = res.toUpperCase();
    final is4k = up == '4K' || up == '2160P' || up.contains('4K');
    chips.add(EvTvSpecChip(is4k ? '4K' : res, highlighted: is4k));
  }
  final vr = q.videoRange?.trim() ?? '';
  if (vr.isNotEmpty && vr.toUpperCase() != 'SDR') {
    final low = vr.toLowerCase();
    if (low.contains('杜比') || low.contains('dolby') || low.contains('dovi')) {
      chips.add(const EvTvSpecChip('杜比视界', highlighted: true));
    } else if (low.contains('hdr') || low.contains('hlg') || includeRating) {
      chips.add(EvTvSpecChip(vr, highlighted: true));
    }
  }
  final audio = q.audioLabel?.trim() ?? '';
  if (audio.isNotEmpty) {
    final low = audio.toLowerCase();
    final isAtmos = low.contains('全景声') || low.contains('atmos');
    chips.add(EvTvSpecChip(isAtmos ? '全景声' : audio, highlighted: isAtmos));
  }
  return chips;
}

/// Picks up to 3 display genres (preferring Chinese labels when available).
String evTvDisplayGenres(List<String> genres) {
  if (genres.isEmpty) return '';
  final zh = genres.where((g) => RegExp(r'[\u4e00-\u9fff]').hasMatch(g)).toList();
  return (zh.isNotEmpty ? zh : genres).take(3).join(' / ');
}

/// Formats media duration like `2 小时 53 分` or `47 分钟`.
String evTvFormatDuration(Duration duration) {
  final m = duration.inMinutes;
  if (m <= 0) return '';
  final h = m ~/ 60, rem = m % 60;
  if (h <= 0) return '$rem 分钟';
  return rem == 0 ? '$h 小时' : '$h 小时 ${rem.toString().padLeft(2, '0')} 分';
}

/// Formats remaining playback duration like `剩 31 分钟` or `剩 1 小时 08 分`.
String evTvFormatRemaining(Duration remaining) {
  final mins = (remaining.inSeconds / 60).ceil().clamp(1, 99999);
  return '剩 ${evTvFormatDuration(Duration(minutes: mins))}';
}

/// Extracts a clean backdrop [ArtworkPlan] without embedded mini-logo/text overlays.
ArtworkPlan evTvBackdropPlan(MediaCard card, {bool fallbackPoster = false}) {
  List<ArtworkLayer> clean(List<ArtworkLayer> ls) => [for (final l in ls) ArtworkLayer(source: l.source, fit: ArtworkFit.cover, blurred: l.blurred)];
  if (card.art.stage.layers.isNotEmpty) return ArtworkPlan(layers: clean(card.art.stage.layers), fallbackColor: card.art.stage.fallbackColor);
  if (card.art.backdrops.isNotEmpty) return ArtworkPlan(layers: [for (final b in card.art.backdrops) ArtworkLayer(source: b, fit: ArtworkFit.cover)], fallbackColor: card.art.stage.fallbackColor);
  if (card.art.landscape.layers.isNotEmpty) return ArtworkPlan(layers: clean(card.art.landscape.layers), fallbackColor: card.art.landscape.fallbackColor);
  if (fallbackPoster && card.art.poster.layers.isNotEmpty) return ArtworkPlan(layers: clean(card.art.poster.layers), fallbackColor: card.art.poster.fallbackColor);
  return ArtworkPlan(fallbackColor: card.art.stage.fallbackColor);
}

/// ClearLogo image with automatic fallback to a styled display title on absence/error.
class EvTvLogoOrTitle extends StatefulWidget {
  const EvTvLogoOrTitle({
    super.key, required this.logo, required this.title, required this.maxWidthDu,
    required this.maxHeightDu, required this.titleStyle, this.logoKey, this.titleKey,
    this.maxLines = 2, this.animateConstraints = false, this.paperShadow = true,
  });

  final ArtworkRef? logo;
  final String title;
  final double maxWidthDu, maxHeightDu;
  final TextStyle titleStyle;
  final Key? logoKey, titleKey;
  final int maxLines;
  final bool animateConstraints, paperShadow;

  @override
  State<EvTvLogoOrTitle> createState() => _EvTvLogoOrTitleState();
}

class _EvTvLogoOrTitleState extends State<EvTvLogoOrTitle> {
  String? _failedKey;

  @override
  void didUpdateWidget(EvTvLogoOrTitle old) {
    super.didUpdateWidget(old);
    if (old.logo?.cacheKey != widget.logo?.cacheKey) _failedKey = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), logo = widget.logo;
    final fallback = Text(widget.title, key: widget.titleKey, maxLines: widget.maxLines, overflow: TextOverflow.ellipsis, style: widget.titleStyle);
    if (logo == null || _failedKey == logo.cacheKey) return fallback;
    final physW = scale.physicalWidthForDesign(widget.maxWidthDu);
    final constraints = BoxConstraints(maxWidth: scale.dp(widget.maxWidthDu), maxHeight: scale.dp(widget.maxHeightDu));
    final provider = ResizeImage.resizeIfNeeded(physW, null, logo.imageForWidth(physW));
    final img = Image(
      key: ValueKey('ev_tv_logo_${logo.cacheKey}_$physW'),
      image: provider,
      fit: BoxFit.contain, alignment: Alignment.bottomLeft, gaplessPlayback: true, filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _failedKey != logo.cacheKey) setState(() => _failedKey = logo.cacheKey); });
        return fallback;
      },
    );
    Widget art = img;
    if (theme.isPaper && widget.paperShadow) {
      Widget shadowLayer(double dxDu, double dyDu, Color tint) => Transform.translate(
        offset: Offset(scale.dp(dxDu), scale.dp(dyDu)),
        child: Image(
          image: provider, fit: BoxFit.contain, alignment: Alignment.bottomLeft,
          gaplessPlayback: true, filterQuality: FilterQuality.medium,
          color: tint, colorBlendMode: BlendMode.srcIn,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
      art = Stack(
        key: const Key('ev_tv_logo_paper_shadow'),
        alignment: Alignment.bottomLeft,
        clipBehavior: Clip.none,
        children: [
          IgnorePointer(child: shadowLayer(0.0, 3.2, const Color.fromRGBO(20, 20, 19, 0.24))),
          IgnorePointer(child: shadowLayer(-1.4, 1.2, const Color.fromRGBO(20, 20, 19, 0.28))),
          IgnorePointer(child: shadowLayer(1.4, 1.2, const Color.fromRGBO(20, 20, 19, 0.28))),
          IgnorePointer(child: shadowLayer(0.0, 1.5, const Color.fromRGBO(20, 20, 19, 0.62))),
          img,
        ],
      );
    }
    return widget.animateConstraints
        ? AnimatedContainer(key: widget.logoKey, duration: EvDurations.normal, curve: EvCurves.out, alignment: Alignment.bottomLeft, constraints: constraints, child: art)
        : ConstrainedBox(key: widget.logoKey, constraints: constraints, child: art);
  }
}

/// Circular TV user avatar with clean [EvIcons.faceFor] fallback while loading or offline.
class EvTvUserAvatar extends StatefulWidget {
  const EvTvUserAvatar({
    super.key, required this.designDiameter, this.avatar, this.profileId,
    this.fallbackTitle = 'U', this.backgroundColor = const Color(0xFFE8C27A),
    this.focused = false, this.border, this.faceScale = 0.62,
  });

  final double designDiameter, faceScale;
  final ArtworkRef? avatar;
  final String? profileId;
  final String fallbackTitle;
  final Color backgroundColor;
  final bool focused;
  final BoxBorder? border;

  @override
  State<EvTvUserAvatar> createState() => _EvTvUserAvatarState();
}

class _EvTvUserAvatarState extends State<EvTvUserAvatar> {
  String? _failedKey;

  @override
  void didUpdateWidget(EvTvUserAvatar old) {
    super.didUpdateWidget(old);
    if (old.avatar?.cacheKey != widget.avatar?.cacheKey) _failedKey = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context), d = scale.dp(widget.designDiameter);
    final avatar = widget.avatar;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(color: widget.backgroundColor),
      child: Center(
        key: const Key('ev_tv_avatar_fallback_icon'),
        child: EvIcon(
          EvIcons.faceFor(widget.profileId ?? 'sfw'), size: d * widget.faceScale,
          color: theme.isPaper ? const Color(0xFF141413) : const Color(0xFF1B1B1F), forcePaper: true,
        ),
      ),
    );
    Widget inner = fallback;
    if (avatar != null && _failedKey != avatar.cacheKey) {
      final physW = scale.physicalWidthForDesign(widget.designDiameter);
      inner = Image(
        key: ValueKey('ev_tv_avatar_${avatar.cacheKey}_$physW'),
        image: ResizeImage.resizeIfNeeded(physW, null, avatar.imageForWidth(physW)),
        width: d, height: d, fit: BoxFit.cover, gaplessPlayback: false, filterQuality: FilterQuality.medium,
        frameBuilder: (_, child, frame, sync) => (sync || frame != null) ? child : fallback,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _failedKey != avatar.cacheKey) setState(() => _failedKey = avatar.cacheKey);
          });
          return fallback;
        },
      );
    }
    return AnimatedContainer(
      duration: EvDurations.fast, curve: EvCurves.out, width: d, height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: widget.focused ? tokens.focusRing(scale) : null,
      ),
      foregroundDecoration: widget.border != null
          ? BoxDecoration(shape: BoxShape.circle, border: widget.border)
          : null,
      child: ClipOval(child: SizedBox.expand(child: inner)),
    );
  }
}

/// Shared focusable row for TV popup menus (avatar menu, wall filters, detail modals).
class EvTvMenuRow extends StatelessWidget {
  const EvTvMenuRow({
    super.key, required this.focusNode, required this.onSelect, required this.onKeyEvent,
    required this.semanticLabel, required this.builder, this.onActivity,
    this.minHeightDu = 56, this.verticalPadDu = 10,
  });

  final FocusNode focusNode;
  final VoidCallback onSelect;
  final VoidCallback? onActivity;
  final FocusOnKeyEventCallback onKeyEvent;
  final String semanticLabel;
  final Widget Function(BuildContext context, bool focused, Color fg) builder;
  final double minHeightDu, verticalPadDu;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, enableScale: false, focusNode: focusNode,
      onSelect: onSelect, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: semanticLabel,
      builder: (ctx, focused) {
        final fg = focused ? tokens.focusFg : theme.ink;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out,
          constraints: BoxConstraints(minHeight: scale.dp(minHeightDu)),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(verticalPadDu)),
          decoration: BoxDecoration(
            color: focused ? tokens.focusBg : const Color(0x00000000),
            borderRadius: BorderRadius.circular(scale.dp(14)),
          ),
          child: builder(ctx, focused, fg),
        );
      },
    );
  }
}

/// Shared modal popup menu container managing focus scope, item nodes, and D-pad nav.
class EvTvPopupMenu extends StatefulWidget {
  const EvTvPopupMenu({
    super.key, this.surfaceKey, required this.itemCount, required this.itemBuilder,
    required this.onDismiss, this.title, this.header, this.initialFocusIndex = 0,
    this.minWidthDu, this.maxWidthDu = 560, this.maxHeightDu = 720,
    this.radiusDu = 24, this.paddingDu = 16, this.scrollable = true, this.onHorizontal,
  });

  final Key? surfaceKey;
  final int itemCount, initialFocusIndex;
  final Widget Function(BuildContext context, int index, FocusNode node, FocusOnKeyEventCallback onKey) itemBuilder;
  final VoidCallback? onDismiss;
  final String? title;
  final Widget? header;
  final double? minWidthDu;
  final double maxWidthDu, maxHeightDu, radiusDu, paddingDu;
  final bool scrollable;
  final void Function(int index, int delta)? onHorizontal;

  @override
  State<EvTvPopupMenu> createState() => _EvTvPopupMenuState();
}

class _EvTvPopupMenuState extends State<EvTvPopupMenu> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ev_tv_popup_scope');
  late List<FocusNode> _nodes = _createNodes(widget.itemCount);

  static List<FocusNode> _createNodes(int count) =>
      List.generate(count, (i) => FocusNode(debugLabel: 'ev_tv_popup_item_$i'));

  @override void initState() { super.initState(); _focusInitial(); }

  @override
  void didUpdateWidget(EvTvPopupMenu old) {
    super.didUpdateWidget(old);
    if (old.itemCount != widget.itemCount) {
      for (final n in _nodes) { n.dispose(); }
      _nodes = _createNodes(widget.itemCount);
      _focusInitial();
    }
  }

  void _focusInitial() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _nodes.isEmpty) return;
    final t = _nodes[widget.initialFocusIndex.clamp(0, _nodes.length - 1)];
    if (t.canRequestFocus) t.requestFocus();
  });

  @override
  void dispose() { for (final n in _nodes) { n.dispose(); } _scope.dispose(); super.dispose(); }

  KeyEventResult _handleKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.up) { if (idx > 0 && _nodes[idx - 1].canRequestFocus) _nodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { if (idx + 1 < _nodes.length && _nodes[idx + 1].canRequestFocus) _nodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (widget.onHorizontal != null && (a == EvTvAction.left || a == EvTvAction.right)) { widget.onHorizontal!(idx, a == EvTvAction.left ? -1 : 1); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { widget.onDismiss?.call(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final items = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.header != null) widget.header!,
      if (widget.title != null)
        Padding(padding: EdgeInsets.fromLTRB(scale.dp(16), scale.dp(8), scale.dp(16), scale.dp(10)),
          child: Text(widget.title!, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: theme.ink3))),
      for (var i = 0; i < widget.itemCount; i++) widget.itemBuilder(context, i, _nodes[i], (_, e) => _handleKey(i, e)),
    ]);
    return FocusScope(
      node: _scope, autofocus: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: widget.minWidthDu != null ? scale.dp(widget.minWidthDu!) : 0,
          maxWidth: scale.dp(widget.maxWidthDu), maxHeight: scale.dp(widget.maxHeightDu),
        ),
        child: EvTvGlass(
          key: widget.surfaceKey, solid: true,
          borderRadius: BorderRadius.circular(scale.dp(widget.radiusDu)), padding: EdgeInsets.all(scale.dp(widget.paddingDu)),
          child: widget.scrollable ? SingleChildScrollView(child: items) : items,
        ),
      ),
    );
  }
}

/// Item descriptor for [EvTvSingleLineRow] controlling omission priority and pinning.
@immutable
class EvTvSingleLineItem {
  const EvTvSingleLineItem({
    required this.child,
    this.priority = 0,
    this.pinned = false,
  });

  final Widget child;

  /// Higher-priority items are retained longer when space is tight; ties prefer earlier items.
  final int priority;

  /// Pinned items (e.g. interactive controls) are never omitted and truncate in place if needed.
  final bool pinned;
}

/// Single-line horizontal row that vertically centers children, measures each
/// item at its natural single-line width, omits non-pinned items that do not
/// fit (removing omitted items from paint, hit-testing, semantics, and focus),
/// and always preserves pinned items with single-line ellipsis truncation.
class EvTvSingleLineRow extends StatefulWidget {
  const EvTvSingleLineRow({
    super.key,
    this.spacing = 0.0,
    this.stopOnFirstOverflow = false,
    this.children = const [],
    this.items,
  });

  final double spacing;

  /// When `true`, non-pinned items are omitted as a contiguous suffix starting
  /// at the first item that overflows (useful when items carry leading separators).
  /// When `false` (default), non-pinned items are tried individually in
  /// descending [EvTvSingleLineItem.priority] order so a wide item never causes
  /// narrower same-priority items to be skipped in favor of lower-priority ones.
  final bool stopOnFirstOverflow;
  final List<Widget> children;
  final List<EvTvSingleLineItem>? items;

  List<EvTvSingleLineItem> get _resolvedItems =>
      items ?? [for (final c in children) EvTvSingleLineItem(child: c)];

  @override
  State<EvTvSingleLineRow> createState() => _EvTvSingleLineRowState();
}

class _EvTvSingleLineRowState extends State<EvTvSingleLineRow> {
  final List<FocusNode> _nodes = [];

  void _syncNodes(int count) {
    while (_nodes.length < count) {
      _nodes.add(
        FocusNode(
          debugLabel: 'ev_tv_single_line_item_${_nodes.length}',
          canRequestFocus: false,
          skipTraversal: true,
        ),
      );
    }
    while (_nodes.length > count) {
      _nodes.removeLast().dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _syncNodes(widget._resolvedItems.length);
  }

  @override
  void didUpdateWidget(EvTvSingleLineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes(widget._resolvedItems.length);
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    _nodes.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget._resolvedItems;
    _syncNodes(items.length);
    return _EvTvSingleLineLayout(
      spacing: widget.spacing,
      stopOnFirstOverflow: widget.stopOnFirstOverflow,
      children: [
        for (var i = 0; i < items.length; i++)
          _EvTvSingleLineItemData(
            priority: items[i].priority,
            pinned: items[i].pinned,
            focusNode: _nodes[i],
            child: Focus.withExternalFocusNode(
              focusNode: _nodes[i],
              child: DefaultTextStyle.merge(
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                child: items[i].child,
              ),
            ),
          ),
      ],
    );
  }
}

class _EvTvSingleLineItemData extends ParentDataWidget<_EvTvSingleLineRowParentData> {
  const _EvTvSingleLineItemData({
    required this.priority,
    required this.pinned,
    required this.focusNode,
    required super.child,
  });

  final int priority;
  final bool pinned;
  final FocusNode focusNode;

  @override
  void applyParentData(RenderObject renderObject) {
    final pd = renderObject.parentData! as _EvTvSingleLineRowParentData;
    var needsLayout = false;
    if (pd.priority != priority) {
      pd.priority = priority;
      needsLayout = true;
    }
    if (pd.pinned != pinned) {
      pd.pinned = pinned;
      needsLayout = true;
    }
    if (!identical(pd.focusNode, focusNode)) {
      pd.focusNode = focusNode;
      needsLayout = true;
    }
    if (needsLayout) {
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _EvTvSingleLineLayout;
}

class _EvTvSingleLineLayout extends MultiChildRenderObjectWidget {
  const _EvTvSingleLineLayout({
    required this.spacing,
    required this.stopOnFirstOverflow,
    required super.children,
  });

  final double spacing;
  final bool stopOnFirstOverflow;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEvTvSingleLineRow(spacing, stopOnFirstOverflow);

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) {
    final ro = renderObject as _RenderEvTvSingleLineRow;
    ro.spacing = spacing;
    ro.stopOnFirstOverflow = stopOnFirstOverflow;
  }
}

class _EvTvSingleLineRowParentData extends ContainerBoxParentData<RenderBox> {
  int priority = 0;
  bool pinned = false;
  FocusNode? focusNode;
  bool visible = false;
}

class _RenderEvTvSingleLineRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EvTvSingleLineRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EvTvSingleLineRowParentData> {
  _RenderEvTvSingleLineRow(this._spacing, this._stopOnFirstOverflow);

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  bool _stopOnFirstOverflow;
  bool get stopOnFirstOverflow => _stopOnFirstOverflow;
  set stopOnFirstOverflow(bool value) {
    if (_stopOnFirstOverflow == value) return;
    _stopOnFirstOverflow = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EvTvSingleLineRowParentData) {
      child.parentData = _EvTvSingleLineRowParentData();
    }
  }

  @override
  void performLayout() {
    final children = <RenderBox>[];
    for (RenderBox? c = firstChild; c != null; c = childAfter(c)) {
      children.add(c);
    }
    if (children.isEmpty) {
      size = constraints.constrain(Size.zero);
      return;
    }

    final maxW = constraints.maxWidth;
    final unbounded = BoxConstraints(maxHeight: constraints.maxHeight);
    final naturalW = List<double>.filled(children.length, 0.0);
    final nextVisible = List<bool>.filled(children.length, false);
    final pinnedIndices = <int>[];
    final flexIndices = <int>[];

    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final pd = c.parentData! as _EvTvSingleLineRowParentData;
      c.layout(unbounded, parentUsesSize: true);
      naturalW[i] = c.size.width;
      if (pd.pinned) {
        pinnedIndices.add(i);
      } else {
        flexIndices.add(i);
      }
    }

    var usedW = 0.0;
    var visibleCount = 0;

    // 1. Reserve space for pinned items first; if they exceed maxW, constrain them in place.
    if (pinnedIndices.isNotEmpty) {
      var pinnedTotalW = 0.0;
      for (var k = 0; k < pinnedIndices.length; k++) {
        if (k > 0) pinnedTotalW += _spacing;
        pinnedTotalW += naturalW[pinnedIndices[k]];
      }
      if (!maxW.isFinite || pinnedTotalW <= maxW + 0.01) {
        for (final idx in pinnedIndices) {
          nextVisible[idx] = true;
        }
        usedW = pinnedTotalW;
        visibleCount = pinnedIndices.length;
      } else {
        final totalGap = _spacing * (pinnedIndices.length - 1);
        final share = math.max(0.0, (maxW - totalGap) / pinnedIndices.length);
        final bounded = BoxConstraints(maxWidth: share, maxHeight: constraints.maxHeight);
        usedW = 0.0;
        for (var k = 0; k < pinnedIndices.length; k++) {
          final idx = pinnedIndices[k];
          final c = children[idx];
          c.layout(bounded, parentUsesSize: true);
          nextVisible[idx] = true;
          if (k > 0) usedW += _spacing;
          usedW += c.size.width;
        }
        visibleCount = pinnedIndices.length;
      }
    }

    // 2. Fit non-pinned items: contiguous prefix when stopOnFirstOverflow is true,
    // otherwise try every item in descending priority order (ties left-to-right).
    if (flexIndices.isNotEmpty) {
      if (_stopOnFirstOverflow) {
        for (final idx in flexIndices) {
          final gap = visibleCount == 0 ? 0.0 : _spacing;
          final w = naturalW[idx];
          if (!maxW.isFinite || usedW + gap + w <= maxW + 0.01) {
            nextVisible[idx] = true;
            usedW += gap + w;
            visibleCount++;
          } else {
            break;
          }
        }
      } else {
        flexIndices.sort((a, b) {
          final pa = (children[a].parentData! as _EvTvSingleLineRowParentData).priority;
          final pb = (children[b].parentData! as _EvTvSingleLineRowParentData).priority;
          final cmp = pb.compareTo(pa);
          return cmp != 0 ? cmp : a.compareTo(b);
        });
        for (final idx in flexIndices) {
          final gap = visibleCount == 0 ? 0.0 : _spacing;
          final w = naturalW[idx];
          if (!maxW.isFinite || usedW + gap + w <= maxW + 0.01) {
            nextVisible[idx] = true;
            usedW += gap + w;
            visibleCount++;
          }
        }
      }
    }

    // 3. Position visible items in original visual order and sync focusability & semantics.
    var x = 0.0;
    var maxH = 0.0;
    var placed = 0;
    var visibilityChanged = false;

    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final pd = c.parentData! as _EvTvSingleLineRowParentData;
      final vis = nextVisible[i];
      if (pd.visible != vis) {
        pd.visible = vis;
        visibilityChanged = true;
      }
      final node = pd.focusNode;
      if (node != null) {
        node.descendantsAreFocusable = vis;
        node.descendantsAreTraversable = vis;
      }
      if (vis) {
        if (placed > 0) x += _spacing;
        pd.offset = Offset(x, 0.0);
        x += c.size.width;
        maxH = math.max(maxH, c.size.height);
        placed++;
      } else {
        pd.offset = Offset.zero;
      }
    }

    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final pd = c.parentData! as _EvTvSingleLineRowParentData;
      if (pd.visible) {
        pd.offset = Offset(pd.offset.dx, (maxH - c.size.height) / 2);
      }
    }

    if (visibilityChanged) {
      markNeedsSemanticsUpdate();
    }

    size = constraints.constrain(Size(x, maxH));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    RenderBox? child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _EvTvSingleLineRowParentData;
      if (pd.visible) {
        context.paintChild(child, pd.offset + offset);
      }
      child = pd.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    RenderBox? child = lastChild;
    while (child != null) {
      final pd = child.parentData! as _EvTvSingleLineRowParentData;
      if (pd.visible) {
        final isHit = result.addWithPaintOffset(
          offset: pd.offset,
          position: position,
          hitTest: (BoxHitTestResult res, Offset transformed) =>
              child!.hitTest(res, position: transformed),
        );
        if (isHit) return true;
      }
      child = pd.previousSibling;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    RenderBox? child = firstChild;
    while (child != null) {
      final pd = child.parentData! as _EvTvSingleLineRowParentData;
      if (pd.visible) visitor(child);
      child = pd.nextSibling;
    }
  }
}
