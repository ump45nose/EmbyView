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
}) {
  final chips = <EvTvSpecChip>[];
  if (card.kind == MediaKind.series) {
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
