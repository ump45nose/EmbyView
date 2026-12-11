import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';

/// Value equality for [WallScope] (contracts do not override `==`).
bool evSameWallScope(WallScope a, WallScope b) => switch ((a, b)) {
  (FavoritesWallScope(), FavoritesWallScope()) => true,
  (ZoneWallScope(zoneId: final x), ZoneWallScope(zoneId: final y)) => x == y,
  (FeatureWallScope(feature: final x), FeatureWallScope(feature: final y)) => x == y,
  (GenreWallScope(genreId: final x), GenreWallScope(genreId: final y)) => x == y,
  (StudioWallScope(studioId: final x), StudioWallScope(studioId: final y)) => x == y,
  _ => false,
};

/// Value equality for [YearRange] (contracts do not override `==`).
bool evSameYearRange(YearRange? a, YearRange? b) => a?.from == b?.from && a?.to == b?.to;

/// Value equality for [WallQuery] records.
bool evSameWallQuery(WallQuery a, WallQuery b) =>
    evSameWallScope(a.scope, b.scope) &&
    a.sort == b.sort &&
    a.effectiveSortOrder == b.effectiveSortOrder &&
    a.watched == b.watched &&
    a.genreId == b.genreId &&
    evSameYearRange(a.years, b.years) &&
    a.technology == b.technology;

/// Active non-default filter count displayed on the wall filter trigger badge.
int evWallActiveFilterCount(WallQuery q) =>
    (q.watched != WatchFilter.all ? 1 : 0) +
    (q.genreId != null ? 1 : 0) +
    (q.years != null ? 1 : 0) +
    (q.technology != null ? 1 : 0);

/// Icon representing a [WallSort] mode across the sort trigger button and menu.
EvIconData evWallSortIcon(WallSort sort) => switch (sort) {
  WallSort.title => EvIcons.sortTitle,
  WallSort.added => EvIcons.clock,
  WallSort.year => EvIcons.calendar,
  WallSort.score => EvIcons.ratingStar,
  WallSort.random => EvIcons.shuffle,
};

/// Icon representing a [WatchFilter] chip.
EvIconData evWallWatchFilterIcon(WatchFilter filter) => switch (filter) {
  WatchFilter.all => EvIcons.grid,
  WatchFilter.unplayed => EvIcons.eyeOff,
  WatchFilter.played => EvIcons.ok,
  WatchFilter.favorite => EvIcons.heart,
};

/// Icon representing a [TechFilter] chip.
EvIconData evWallTechFilterIcon(TechFilter tech) => switch (tech) {
  TechFilter.uhd4k => EvIcons.a4k,
  TechFilter.dolbyVision => EvIcons.spark,
  TechFilter.hdr => EvIcons.sun,
  TechFilter.surround51 => EvIcons.audio,
};

/// Best-effort semantic icon for an Emby genre label (Chinese & English).
EvIconData evWallGenreIcon(String label) {
  final lower = label.trim().toLowerCase();
  if (lower.contains('科幻') || lower.contains('sci-fi') || lower.contains('science fiction')) return EvIcons.rocket;
  if (lower.contains('爱情') || lower.contains('愛情') || lower.contains('romance')) return EvIcons.heart;
  if (lower.contains('恐怖') || lower.contains('horror')) return EvIcons.ghost;
  if (lower.contains('惊悚') || lower.contains('驚悚') || lower.contains('thriller')) return EvIcons.warn;
  if (lower.contains('音乐') || lower.contains('音樂') || lower.contains('music')) return EvIcons.music;
  if (lower.contains('动作') || lower.contains('動作') || lower.contains('action')) return EvIcons.flame;
  if (lower.contains('动画') || lower.contains('動畫') || lower.contains('动漫') || lower.contains('動漫') || lower.contains('番') || lower.contains('anim')) {
    return EvIcons.navAnime;
  }
  if (lower.contains('纪录') || lower.contains('紀錄') || lower.contains('document')) return EvIcons.navDoc;
  if (lower.contains('奇幻') || lower.contains('魔幻') || lower.contains('fantasy')) return EvIcons.spark;
  if (lower.contains('冒险') || lower.contains('冒險') || lower.contains('adventure')) return EvIcons.globe;
  if (lower.contains('喜剧') || lower.contains('喜劇') || lower.contains('comedy')) return EvIcons.balloon;
  if (lower.contains('历史') || lower.contains('歷史') || lower.contains('history')) return EvIcons.clock;
  if (lower.contains('战争') || lower.contains('戰爭') || lower.contains('war') || lower.contains('犯罪') || lower.contains('crime')) {
    return EvIcons.shield;
  }
  if (lower.contains('悬疑') || lower.contains('懸疑') || lower.contains('mystery')) return EvIcons.search;
  if (lower.contains('家庭') || lower.contains('family') || lower.contains('儿童') || lower.contains('kids')) return EvIcons.navHome;
  if (lower.contains('剧情') || lower.contains('劇情') || lower.contains('drama')) return EvIcons.film;
  if (lower.contains('西部') || lower.contains('western') || lower.contains('传记') || lower.contains('biography')) return EvIcons.crown;
  if (lower.contains('体育') || lower.contains('體育') || lower.contains('sport')) return EvIcons.ball;
  return EvIcons.tag;
}

/// Pill chip mirroring `.chip` / `.pop .chip` in `.spec/mockups/proto.css`.
class EvWallChip extends StatefulWidget {
  const EvWallChip({
    super.key,
    required this.label,
    this.icon,
    this.count,
    this.selected = false,
    this.compact = false,
    this.dimmed = false,
    this.removable = false,
    this.onTap,
  });

  final String label;
  final EvIconData? icon;
  final int? count;
  final bool selected, compact, dimmed, removable;
  final VoidCallback? onTap;

  @override
  State<EvWallChip> createState() => _EvWallChipState();
}

class _EvWallChipState extends State<EvWallChip> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final bg = widget.selected
        ? theme.indBg
        : _hi
        ? theme.fill2
        : (theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill);
    final fg = widget.selected ? theme.indFg : (_hi ? theme.ink : theme.ink2);
    final iconSize = scale.rem(widget.compact ? 0.875 : 0.9375);

    return Semantics(
      button: true, selected: widget.selected, focused: _focused, label: widget.label,
      child: Focus(
        canRequestFocus: widget.onTap != null,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (widget.onTap == null || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _pressed ? 0.95 : (_hi ? 1.03 : 1.0),
              duration: disableAnim ? Duration.zero : (_pressed ? const Duration(milliseconds: 90) : const Duration(milliseconds: 240)),
              curve: _pressed ? EvCurves.soft : EvCurves.spring,
              child: AnimatedOpacity(
                opacity: widget.dimmed && !widget.selected ? 0.40 : 1.0,
                duration: disableAnim ? Duration.zero : EvDurations.fast,
                curve: EvCurves.soft,
                child: AnimatedContainer(
                  duration: disableAnim ? Duration.zero : EvDurations.fast,
                  curve: EvCurves.soft,
                  height: scale.rem(widget.compact ? 2.0 : 2.375),
                  padding: EdgeInsets.symmetric(horizontal: scale.rem(widget.compact ? 0.72 : 1.0)),
                  decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(999),
                    border: _focused
                        ? Border.all(color: theme.focusColor, width: 1.5)
                        : (widget.selected ? null : Border.all(color: _hi ? theme.fill3 : theme.line, width: 1)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        EvIcon(
                          widget.icon!,
                          size: iconSize,
                          color: fg.withValues(alpha: widget.selected || _hi ? fg.a : fg.a * 0.82),
                          active: widget.selected || _hi,
                        ),
                        SizedBox(width: scale.rem(0.35)),
                      ],
                      Text(
                        widget.label, maxLines: 1,
                        style: theme.bodyStyle(scale.font(widget.compact ? 0.875 : 0.9375), fontWeight: FontWeight.w500, color: fg),
                      ),
                      if (widget.count != null) ...[
                        SizedBox(width: scale.rem(0.375)),
                        Text(
                          '${widget.count}',
                          style: theme
                              .bodyStyle(scale.font(0.8125), fontWeight: FontWeight.w500, color: fg.withValues(alpha: fg.a * 0.55))
                              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ],
                      if (widget.removable) ...[
                        SizedBox(width: scale.rem(0.375)),
                        EvIcon(EvIcons.x, size: scale.rem(0.75), color: fg.withValues(alpha: fg.a * 0.65)),
                      ],
                    ],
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

/// Compact frosted-glass sort menu rendered strictly from [WallFacets.sorts],
/// with per-sort icons and in-place ascending/descending toggle on the active option.
class EvWallSortMenu extends StatefulWidget {
  const EvWallSortMenu({
    super.key,
    required this.current,
    this.sortOrder,
    required this.options,
    required this.onSelected,
    this.loading = false,
  });

  final WallSort current;
  final WallSortOrder? sortOrder;
  final List<FacetOption<WallSort>> options;
  final ValueChanged<WallSort> onSelected;
  final bool loading;

  @override
  State<EvWallSortMenu> createState() => _EvWallSortMenuState();
}

class _EvWallSortMenuState extends State<EvWallSortMenu> {
  final FocusScopeNode _scopeNode = FocusScopeNode(debugLabel: 'ev_wall_sort_menu_scope');
  List<FocusNode> _itemNodes = const [];

  @override
  void initState() {
    super.initState();
    _syncNodes();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusInitial());
  }

  @override
  void didUpdateWidget(EvWallSortMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) {
      _syncNodes();
    }
  }

  void _syncNodes() {
    for (final n in _itemNodes) {
      n.dispose();
    }
    _itemNodes = List<FocusNode>.generate(
      widget.options.length,
      (i) => FocusNode(debugLabel: 'ev_wall_sort_option_${widget.options[i].value.name}'),
      growable: false,
    );
  }

  void _focusInitial() {
    if (!mounted || _itemNodes.isEmpty) return;
    final selectedIdx = widget.options.indexWhere((o) => o.value == widget.current);
    _itemNodes[selectedIdx >= 0 ? selectedIdx : 0].requestFocus();
  }

  void _moveFocus(int fromIndex, int delta) {
    if (_itemNodes.isEmpty) return;
    final next = (fromIndex + delta) % _itemNodes.length;
    _itemNodes[next < 0 ? next + _itemNodes.length : next].requestFocus();
  }

  @override
  void dispose() {
    for (final n in _itemNodes) {
      n.dispose();
    }
    _scopeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final effectiveOrder = widget.sortOrder ?? widget.current.defaultOrder;
    return FocusScope(
      node: _scopeNode,
      child: IntrinsicWidth(
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: scale.rem(13.25)),
          child: EvGlass(
            key: const Key('ev_wall_sort_menu'),
            borderRadius: BorderRadius.circular(scale.rem(1.0)),
            padding: EdgeInsets.all(scale.rem(0.375)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.loading && widget.options.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: scale.rem(0.75), vertical: scale.rem(0.6875)),
                    child: Text('正在加载排序项…', style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3)),
                  )
                else
                  for (var i = 0; i < widget.options.length; i++)
                    _EvWallSortMenuItem(
                      key: Key('ev_wall_sort_option_${widget.options[i].value.name}'),
                      option: widget.options[i],
                      selected: widget.current == widget.options[i].value,
                      sortOrder: widget.current == widget.options[i].value
                          ? effectiveOrder
                          : widget.options[i].value.defaultOrder,
                      focusNode: _itemNodes[i],
                      onMoveUp: () => _moveFocus(i, -1),
                      onMoveDown: () => _moveFocus(i, 1),
                      onTap: () => widget.onSelected(widget.options[i].value),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EvWallSortMenuItem extends StatefulWidget {
  const _EvWallSortMenuItem({
    super.key,
    required this.option,
    required this.selected,
    required this.sortOrder,
    required this.focusNode,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onTap,
  });

  final FacetOption<WallSort> option;
  final bool selected;
  final WallSortOrder sortOrder;
  final FocusNode focusNode;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onTap;

  @override
  State<_EvWallSortMenuItem> createState() => _EvWallSortMenuItemState();
}

class _EvWallSortMenuItemState extends State<_EvWallSortMenuItem> {
  bool _hovered = false, _focused = false, _pressed = false;
  bool get _hi => _hovered || _focused;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final sort = widget.option.value;
    final ascending = widget.sortOrder == WallSortOrder.ascending;
    final iconColor = widget.selected || _hi ? theme.ink : theme.ink2;
    final rowBg = _hi
        ? theme.fill2
        : (widget.selected ? theme.fill : const Color(0x00000000));
    final orderLabel = sort.supportsOrder ? (ascending ? '升序' : '降序') : '';

    return Semantics(
      button: true,
      selected: widget.selected,
      focused: _focused,
      label: widget.selected && orderLabel.isNotEmpty ? '${widget.option.label}，$orderLabel' : widget.option.label,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent) {
            if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
              widget.onMoveDown();
              return KeyEventResult.handled;
            }
            if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
              widget.onMoveUp();
              return KeyEventResult.handled;
            }
          }
          if (!evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() { _hovered = false; _pressed = false; }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _pressed ? 0.97 : 1.0,
              duration: disableAnim ? Duration.zero : (_pressed ? const Duration(milliseconds: 90) : const Duration(milliseconds: 220)),
              curve: _pressed ? EvCurves.soft : EvCurves.spring,
              child: AnimatedContainer(
                duration: disableAnim ? Duration.zero : const Duration(milliseconds: 160),
                curve: EvCurves.soft,
                padding: EdgeInsets.symmetric(horizontal: scale.rem(0.75), vertical: scale.rem(0.625)),
                decoration: BoxDecoration(
                  color: rowBg,
                  borderRadius: BorderRadius.circular(scale.rem(0.625)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedScale(
                          scale: _hi ? 1.08 : 1.0,
                          duration: disableAnim ? Duration.zero : EvDurations.fast,
                          curve: EvCurves.spring,
                          child: EvIcon(
                            evWallSortIcon(sort),
                            key: Key('ev_wall_sort_icon_${sort.name}'),
                            size: scale.rem(1.0625),
                            color: iconColor,
                            active: widget.selected || _hi,
                          ),
                        ),
                        SizedBox(width: scale.rem(0.625)),
                        Text(
                          widget.option.label,
                          maxLines: 1,
                          softWrap: false,
                          style: theme.bodyStyle(
                            scale.font(0.9375),
                            fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                            color: widget.selected || _hi ? theme.ink : theme.ink2,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(width: scale.rem(1.25)),
                    AnimatedSwitcher(
                      duration: disableAnim ? Duration.zero : EvDurations.fast,
                      switchInCurve: EvCurves.out,
                      switchOutCurve: EvCurves.soft,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim), child: child),
                      ),
                      child: widget.selected
                          ? (sort.supportsOrder
                              ? Container(
                                  key: Key('ev_wall_sort_check_${sort.name}'),
                                  width: scale.rem(1.5),
                                  height: scale.rem(1.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: theme.indBg.withValues(alpha: theme.isPaper ? 0.10 : 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: AnimatedRotation(
                                    key: Key('ev_wall_sort_order_${sort.name}'),
                                    turns: ascending ? 0.5 : 0.0,
                                    duration: disableAnim ? Duration.zero : const Duration(milliseconds: 240),
                                    curve: EvCurves.spring,
                                    child: EvIcon(
                                      EvIcons.arrowDown,
                                      size: scale.rem(0.9375),
                                      color: theme.ink,
                                    ),
                                  ),
                                )
                              : SizedBox(
                                  key: Key('ev_wall_sort_check_${sort.name}'),
                                  width: scale.rem(1.5),
                                  height: scale.rem(1.5),
                                  child: Center(
                                    child: EvIcon(
                                      EvIcons.check,
                                      size: scale.rem(1.0),
                                      color: theme.ink,
                                    ),
                                  ),
                                ))
                          : SizedBox(
                              key: ValueKey('ev_wall_sort_empty_${sort.name}'),
                              width: scale.rem(1.5),
                              height: scale.rem(1.5),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Filter popover rendered strictly from [WallFacets] (no hardcoded options),
/// mirroring `.pop.glass.filterpop` in `.spec/mockups/proto.css` and `proto.js`.
class EvWallFilterPopover extends StatelessWidget {
  const EvWallFilterPopover({
    super.key, required this.current, required this.facets,
    required this.onChanged, required this.onReset, required this.onClose,
    this.totalCount, this.unit = '部', this.loading = false,
  });

  final WallQuery current;
  final WallFacets facets;
  final ValueChanged<WallQuery> onChanged;
  final VoidCallback onReset, onClose;
  final int? totalCount;
  final String unit;
  final bool loading;

  static const Object _keep = Object();

  WallQuery _patch({
    WatchFilter? watched,
    Object? genreId = _keep, Object? years = _keep, Object? technology = _keep,
  }) => (
    scope: current.scope,
    sort: current.sort,
    sortOrder: current.sortOrder,
    watched: watched ?? current.watched,
    genreId: identical(genreId, _keep) ? current.genreId : genreId as String?,
    years: identical(years, _keep) ? current.years : years as YearRange?,
    technology: identical(technology, _keep) ? current.technology : technology as TechFilter?,
  );

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final hasAny = facets.watched.isNotEmpty ||
        facets.genres.isNotEmpty || facets.years.isNotEmpty || facets.technologies.isNotEmpty;

    return SizedBox(
      width: scale.rem(30.5),
      child: EvGlass(
        key: const Key('ev_wall_filter_popover'),
        borderRadius: BorderRadius.circular(scale.rem(1.0)),
        padding: EdgeInsets.all(scale.rem(0.375)),
        child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: scale.vh(68)),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (loading && !hasAny)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: scale.rem(0.75), vertical: scale.rem(1.25)),
                          child: Text('正在加载筛选项…', style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3)),
                        ),
                      if (facets.watched.isNotEmpty)
                        _section(context, EvIcons.eye, '观看状态', [
                          for (final o in facets.watched)
                            EvWallChip(
                              key: Key('ev_wall_facet_watched_${o.value.name}'),
                              icon: evWallWatchFilterIcon(o.value),
                              label: o.label, count: o.count,
                              compact: true, selected: current.watched == o.value, dimmed: o.count == 0,
                              onTap: () => onChanged(_patch(
                                watched: current.watched == o.value && o.value != WatchFilter.all
                                    ? WatchFilter.all
                                    : o.value,
                              )),
                            ),
                        ]),
                      if (facets.genres.isNotEmpty)
                        _section(context, EvIcons.tag, '类型', [
                          for (final o in facets.genres)
                            EvWallChip(
                              key: Key('ev_wall_facet_genre_${o.value}'),
                              icon: evWallGenreIcon(o.label),
                              label: o.label, count: o.count,
                              compact: true, selected: current.genreId == o.value, dimmed: o.count == 0,
                              onTap: () => onChanged(_patch(genreId: current.genreId == o.value ? null : o.value)),
                            ),
                        ]),
                      if (facets.years.isNotEmpty)
                        _section(context, EvIcons.calendar, '年份', [
                          for (final o in facets.years)
                            EvWallChip(
                              key: Key('ev_wall_facet_year_${o.value.from ?? ''}_${o.value.to ?? ''}'),
                              label: o.label, count: o.count, compact: true,
                              selected: evSameYearRange(current.years, o.value), dimmed: o.count == 0,
                              onTap: () => onChanged(_patch(years: evSameYearRange(current.years, o.value) ? null : o.value)),
                            ),
                        ]),
                      if (facets.technologies.isNotEmpty)
                        _section(context, EvIcons.spark, '画质 / 音轨', [
                          for (final o in facets.technologies)
                            EvWallChip(
                              key: Key('ev_wall_facet_tech_${o.value.name}'),
                              icon: evWallTechFilterIcon(o.value),
                              label: o.label, count: o.count,
                              compact: true, selected: current.technology == o.value, dimmed: o.count == 0,
                              onTap: () => onChanged(_patch(technology: current.technology == o.value ? null : o.value)),
                            ),
                        ]),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              margin: EdgeInsets.only(top: scale.rem(0.5)),
              padding: EdgeInsets.fromLTRB(scale.rem(0.75), scale.rem(0.75), scale.rem(0.75), scale.rem(0.375)),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.line, width: 1))),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  EvButton.ghost(
                    key: const Key('ev_wall_popover_reset'),
                    small: true, glass: false, icon: EvIcons.retry, label: '清除', onPressed: onReset,
                  ),
                  EvButton.primary(
                    key: const Key('ev_wall_popover_close'),
                    small: true,
                    icon: EvIcons.check,
                    label: totalCount != null ? '显示 ${evFormatCount(totalCount!)} $unit' : '完成',
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, EvIconData icon, String title, List<Widget> children) {
    final theme = EvTheme.of(context), scale = EvScale.of(context), fs = scale.font(0.8125);
    return Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(scale.rem(0.75), scale.rem(0.75), scale.rem(0.75), scale.rem(0.3)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(icon, size: scale.rem(0.875), color: theme.ink3),
              SizedBox(width: scale.rem(0.375)),
              Text(title, style: theme.bodyStyle(fs, fontWeight: FontWeight.w600, color: theme.ink3).copyWith(letterSpacing: fs * 0.04)),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(scale.rem(0.75), scale.rem(0.2), scale.rem(0.75), scale.rem(0.5)),
          child: Wrap(spacing: scale.rem(0.375), runSpacing: scale.rem(0.375), children: children),
        ),
      ],
    );
  }
}
