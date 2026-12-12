import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

bool evTvSameWallScope(WallScope a, WallScope b) => switch ((a, b)) {
  (FavoritesWallScope(), FavoritesWallScope()) => true,
  (ZoneWallScope(zoneId: final x), ZoneWallScope(zoneId: final y)) => x == y,
  (FeatureWallScope(feature: final x), FeatureWallScope(feature: final y)) => x == y,
  (GenreWallScope(genreId: final x), GenreWallScope(genreId: final y)) => x == y,
  (StudioWallScope(studioId: final x), StudioWallScope(studioId: final y)) => x == y,
  _ => false,
};

bool evTvSameYearRange(YearRange? a, YearRange? b) => a?.from == b?.from && a?.to == b?.to;

bool evTvSameWallQuery(WallQuery a, WallQuery b) =>
    evTvSameWallScope(a.scope, b.scope) && a.sort == b.sort && a.effectiveSortOrder == b.effectiveSortOrder &&
    a.watched == b.watched && a.genreId == b.genreId && evTvSameYearRange(a.years, b.years) && a.technology == b.technology;

bool evTvHasActiveWallFilters(WallQuery q) =>
    q.watched != WatchFilter.all || q.genreId != null || q.years != null || q.technology != null;

int evTvWallActiveFilterCount(WallQuery q) =>
    (q.watched != WatchFilter.all ? 1 : 0) + (q.genreId != null ? 1 : 0) + (q.years != null ? 1 : 0) + (q.technology != null ? 1 : 0);

String evTvWallSortLabel(WallSort sort) => switch (sort) {
  WallSort.title => '标题', WallSort.added => '最近添加', WallSort.year => '年份', WallSort.score => '评分', WallSort.random => '随机',
};

EvIconData evTvWallSortIcon(WallSort sort) => switch (sort) {
  WallSort.title => EvIcons.sortTitle, WallSort.added => EvIcons.clock, WallSort.year => EvIcons.calendar,
  WallSort.score => EvIcons.ratingStar, WallSort.random => EvIcons.shuffle,
};

String evTvWatchFilterLabel(WatchFilter filter) => switch (filter) {
  WatchFilter.all => '全部', WatchFilter.unplayed => '未看', WatchFilter.played => '已看', WatchFilter.favorite => '收藏',
};

EvIconData evTvWatchFilterIcon(WatchFilter filter) => switch (filter) {
  WatchFilter.all => EvIcons.grid, WatchFilter.unplayed => EvIcons.eyeOff, WatchFilter.played => EvIcons.ok, WatchFilter.favorite => EvIcons.heart,
};

String evTvTechFilterLabel(TechFilter filter) => switch (filter) {
  TechFilter.uhd4k => '4K', TechFilter.dolbyVision => '杜比视界', TechFilter.hdr => 'HDR', TechFilter.surround51 => '5.1',
};

EvIconData evTvTechFilterIcon(TechFilter filter) => switch (filter) {
  TechFilter.uhd4k => EvIcons.a4k, TechFilter.dolbyVision => EvIcons.spark, TechFilter.hdr => EvIcons.sun, TechFilter.surround51 => EvIcons.audio,
};

EvIconData evTvWallGenreIcon(String label) {
  final lower = label.trim().toLowerCase();
  if (lower.contains('科幻') || lower.contains('sci-fi') || lower.contains('science fiction')) return EvIcons.rocket;
  if (lower.contains('爱情') || lower.contains('愛情') || lower.contains('romance')) return EvIcons.heart;
  if (lower.contains('恐怖') || lower.contains('horror')) return EvIcons.ghost;
  if (lower.contains('惊悚') || lower.contains('驚悚') || lower.contains('thriller')) return EvIcons.warn;
  if (lower.contains('音乐') || lower.contains('音樂') || lower.contains('music')) return EvIcons.music;
  if (lower.contains('动作') || lower.contains('動作') || lower.contains('action')) return EvIcons.flame;
  if (lower.contains('动画') || lower.contains('動畫') || lower.contains('动漫') || lower.contains('動漫') || lower.contains('番') || lower.contains('anim')) return EvIcons.navAnime;
  if (lower.contains('纪录') || lower.contains('紀錄') || lower.contains('document')) return EvIcons.navDoc;
  if (lower.contains('奇幻') || lower.contains('魔幻') || lower.contains('fantasy')) return EvIcons.spark;
  if (lower.contains('冒险') || lower.contains('冒險') || lower.contains('adventure')) return EvIcons.globe;
  if (lower.contains('喜剧') || lower.contains('喜劇') || lower.contains('comedy')) return EvIcons.balloon;
  if (lower.contains('历史') || lower.contains('歷史') || lower.contains('history')) return EvIcons.clock;
  if (lower.contains('战争') || lower.contains('戰爭') || lower.contains('war') || lower.contains('犯罪') || lower.contains('crime')) return EvIcons.shield;
  if (lower.contains('悬疑') || lower.contains('懸疑') || lower.contains('mystery')) return EvIcons.search;
  if (lower.contains('家庭') || lower.contains('family') || lower.contains('儿童') || lower.contains('kids')) return EvIcons.navHome;
  if (lower.contains('剧情') || lower.contains('劇情') || lower.contains('drama')) return EvIcons.film;
  if (lower.contains('西部') || lower.contains('western') || lower.contains('传记') || lower.contains('biography')) return EvIcons.crown;
  if (lower.contains('体育') || lower.contains('體育') || lower.contains('sport')) return EvIcons.ball;
  return EvIcons.tag;
}

String evTvYearRangeLabel(YearRange r) {
  if (r.from != null && r.to != null) return r.from == r.to ? '${r.from}' : '${r.from}–${r.to}';
  if (r.from != null) return '${r.from} 以后';
  return r.to != null ? '${r.to} 以前' : '全部';
}

Widget _filterCountBadge(EvTheme theme, EvTvTokens tokens, EvTvScale scale, int count, Key key) {
  final fg = theme.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D);
  return Container(
    key: key,
    constraints: BoxConstraints(minWidth: scale.dp(34)),
    height: scale.dp(34),
    padding: EdgeInsets.symmetric(horizontal: scale.dp(8)),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(999)),
    child: Text(
      '$count', maxLines: 1, softWrap: false,
      style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: fg, height: 1.0)
          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
  );
}

/// Top-bar right filter capsule (`.cfilt` in tv4): circular icon button when
/// unfiltered, expanded pill with numeric badge when active filters exist.
class EvTvWallTopBarFilterButton extends StatelessWidget {
  const EvTvWallTopBarFilterButton({super.key, required this.focusNode, required this.filterCount, required this.onPressed, this.onActivity});
  final FocusNode focusNode;
  final int filterCount;
  final VoidCallback onPressed;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final h = scale.dp(54), wide = filterCount > 0;
    return EvTvFocusable(
      kind: EvTvFocusKind.tab, focusNode: focusNode, onSelect: onPressed, onActivity: onActivity,
      semanticLabel: wide ? '筛选，已选 $filterCount 项' : '筛选',
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (theme.isPaper ? const Color(0xFFFFFFFF) : const Color.fromRGBO(24, 24, 29, 0.78));
        final fg = focused ? tokens.focusFg : (theme.isPaper ? tokens.ink : const Color(0xFFFFFFFF));
        final border = theme.isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.16);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: h, constraints: BoxConstraints(minWidth: h),
          padding: wide ? EdgeInsets.symmetric(horizontal: scale.dp(16)) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(999),
            border: focused ? null : Border.all(color: border, width: math.max(1.0, scale.dp(1))),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            EvIcon(EvIcons.filter, size: scale.type.iconButton(h), color: fg),
            if (wide) ...[SizedBox(width: scale.dp(8)), _filterCountBadge(theme, tokens, scale, filterCount, const Key('ev_tv_wall_chrome_filter_badge'))],
          ]),
        );
      },
    );
  }
}

/// Wall header sort trigger pill (`.tool` in tv4): icon + label + direction arrow + caret.
class EvTvWallSortButton extends StatelessWidget {
  const EvTvWallSortButton({
    super.key, required this.focusNode, required this.sort, required this.sortOrder, required this.label,
    required this.open, required this.onPressed, this.onKeyEvent, this.onActivity,
  });
  final FocusNode focusNode;
  final WallSort sort;
  final WallSortOrder? sortOrder;
  final String label;
  final bool open;
  final VoidCallback onPressed;
  final FocusOnKeyEventCallback? onKeyEvent;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final isAsc = sortOrder == WallSortOrder.ascending;
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, onSelect: onPressed, onKeyEvent: onKeyEvent, onActivity: onActivity,
      semanticLabel: '排序：$label${sort.supportsOrder ? (isAsc ? ' 升序' : ' 降序') : ''}',
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (open ? theme.fill3 : (theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill2));
        final fg = focused ? tokens.focusFg : tokens.ink;
        final border = theme.isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.14);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(56), padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(999),
            border: focused ? null : Border.all(color: border, width: math.max(1.0, scale.dp(1))),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(evTvWallSortIcon(sort), size: scale.type.icon(scale.type.body), color: fg),
            SizedBox(width: scale.dp(10)),
            Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
            if (sort.supportsOrder) ...[
              SizedBox(width: scale.dp(8)),
              AnimatedRotation(
                key: const Key('ev_tv_wall_sort_dir_arrow'), turns: isAsc ? 0.5 : 0.0, duration: EvDurations.medium, curve: EvCurves.spring,
                child: EvIcon(EvIcons.arrowDown, size: scale.type.marker(scale.type.body), color: fg.withValues(alpha: fg.a * 0.82)),
              ),
            ],
            SizedBox(width: scale.dp(6)),
            AnimatedRotation(
              turns: open ? 0.5 : 0.0, duration: EvDurations.fast, curve: EvCurves.out,
              child: EvIcon(EvIcons.down, size: scale.type.marker(scale.type.body), color: fg.withValues(alpha: fg.a * 0.65)),
            ),
          ]),
        );
      },
    );
  }
}

/// Wall header filter trigger pill (`.tool` in tv4): icon + `筛选` + optional count badge.
class EvTvWallFilterButton extends StatelessWidget {
  const EvTvWallFilterButton({
    super.key, required this.focusNode, required this.filterCount, required this.open, required this.onPressed, this.onKeyEvent, this.onActivity,
  });
  final FocusNode focusNode;
  final int filterCount;
  final bool open;
  final VoidCallback onPressed;
  final FocusOnKeyEventCallback? onKeyEvent;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, onSelect: onPressed, onKeyEvent: onKeyEvent, onActivity: onActivity,
      semanticLabel: filterCount > 0 ? '筛选，已选 $filterCount 项' : '筛选',
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (open ? theme.fill3 : (theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill2));
        final fg = focused ? tokens.focusFg : tokens.ink;
        final border = theme.isPaper ? const Color(0xFFD1CFC5) : const Color.fromRGBO(255, 255, 255, 0.14);
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(56), padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
          decoration: BoxDecoration(
            color: bg, borderRadius: BorderRadius.circular(999),
            border: focused ? null : Border.all(color: border, width: math.max(1.0, scale.dp(1))),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(EvIcons.filter, size: scale.type.icon(scale.type.body), color: fg),
            SizedBox(width: scale.dp(10)),
            Text('筛选', maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
            if (filterCount > 0) ...[SizedBox(width: scale.dp(10)), _filterCountBadge(theme, tokens, scale, filterCount, const Key('ev_tv_wall_filter_badge'))],
          ]),
        );
      },
    );
  }
}

/// Removable applied-filter chip rendered below the wall title (`.applied .chip`).
class EvTvWallAppliedChip extends StatelessWidget {
  const EvTvWallAppliedChip({super.key, required this.focusNode, required this.icon, required this.label, required this.onRemove, this.onKeyEvent, this.onActivity});
  final FocusNode focusNode;
  final EvIconData icon;
  final String label;
  final VoidCallback onRemove;
  final FocusOnKeyEventCallback? onKeyEvent;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, onSelect: onRemove, onKeyEvent: onKeyEvent, onActivity: onActivity,
      semanticLabel: '移除筛选 $label',
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (theme.isPaper ? tokens.activeBg : const Color(0xFFEAEAEF));
        final fg = focused ? tokens.focusFg : (theme.isPaper ? tokens.activeFg : const Color(0xFF0B0B0D));
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(48), padding: EdgeInsets.symmetric(horizontal: scale.dp(18)),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? tokens.focusRing(scale) : null),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg),
            SizedBox(width: scale.dp(8)),
            Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg, height: 1.0)),
            SizedBox(width: scale.dp(8)),
            EvIcon(EvIcons.x, size: scale.type.marker(scale.type.body), color: fg.withValues(alpha: fg.a * 0.72)),
          ]),
        );
      },
    );
  }
}

/// Sort menu popover (`.sortpop` in tv4): clicking the active orderable sort
/// flips ascending/descending in place while keeping focus inside the popover.
class EvTvWallSortPopover extends StatefulWidget {
  const EvTvWallSortPopover({
    super.key, required this.currentSort, required this.currentOrder, required this.options,
    required this.onSelectSort, required this.onDismiss, this.onActivity,
  });
  final WallSort currentSort;
  final WallSortOrder? currentOrder;
  final List<FacetOption<WallSort>> options;
  final ValueChanged<WallSort> onSelectSort;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvWallSortPopover> createState() => _EvTvWallSortPopoverState();
}

class _EvTvWallSortPopoverState extends State<EvTvWallSortPopover> {
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ev_tv_wall_sort_scope');
  final Map<WallSort, FocusNode> _nodes = {};

  List<FacetOption<WallSort>> get _items => widget.options.isNotEmpty
      ? widget.options
      : [for (final s in const [WallSort.title, WallSort.added, WallSort.year, WallSort.score, WallSort.random]) FacetOption(value: s, label: evTvWallSortLabel(s))];

  FocusNode _nodeFor(WallSort sort) => _nodes.putIfAbsent(sort, () => FocusNode(debugLabel: 'ev_tv_wall_sort_${sort.name}'));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _nodeFor(widget.currentSort).canRequestFocus) _nodeFor(widget.currentSort).requestFocus();
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    for (final n in _nodes.values) { n.dispose(); }
    super.dispose();
  }

  KeyEventResult _handleRowKey(int index, List<FacetOption<WallSort>> items, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.up) { if (index > 0) _nodeFor(items[index - 1].value).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { if (index + 1 < items.length) _nodeFor(items[index + 1].value).requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.left || a == EvTvAction.right) return KeyEventResult.handled;
    if (a == EvTvAction.back) { widget.onDismiss(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final items = _items, isAsc = widget.currentOrder == WallSortOrder.ascending;
    return FocusScope(
      node: _scope, autofocus: true,
      child: EvTvSolidPanel(
        key: const Key('ev_tv_wall_sort_popover'), side: EvTvPanelSide.center, width: scale.dp(360), padding: EdgeInsets.all(scale.dp(14)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < items.length; i++) () {
            final opt = items[i], selected = opt.value == widget.currentSort;
            return Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : scale.dp(6)),
              child: EvTvFocusable(
                key: Key('ev_tv_wall_sort_opt_${opt.value.name}'), kind: EvTvFocusKind.tab, focusNode: _nodeFor(opt.value),
                enableScale: false, onActivity: widget.onActivity, onSelect: () => widget.onSelectSort(opt.value),
                onKeyEvent: (_, e) => _handleRowKey(i, items, e), semanticLabel: opt.label,
                builder: (_, focused) {
                  final bg = focused ? tokens.focusBg : (selected ? tokens.activeBg : const Color(0x00000000));
                  final fg = focused ? tokens.focusFg : (selected ? tokens.activeFg : tokens.ink);
                  return AnimatedContainer(
                    duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(60), padding: EdgeInsets.symmetric(horizontal: scale.dp(18)),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(14)), boxShadow: focused ? tokens.focusRing(scale) : null),
                    child: Row(children: [
                      EvIcon(evTvWallSortIcon(opt.value), size: scale.type.icon(scale.type.body), color: fg),
                      SizedBox(width: scale.dp(14)),
                      Expanded(child: Text(opt.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: theme.bodyStyle(scale.type.body, fontWeight: (focused || selected) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0))),
                      if (selected)
                        opt.value.supportsOrder
                            ? AnimatedRotation(
                                key: Key('ev_tv_wall_sort_opt_dir_${opt.value.name}'), turns: isAsc ? 0.5 : 0.0, duration: EvDurations.medium, curve: EvCurves.spring,
                                child: EvIcon(EvIcons.arrowDown, size: scale.type.marker(scale.type.body), color: fg),
                              )
                            : EvIcon(EvIcons.check, size: scale.type.marker(scale.type.body), color: fg),
                    ]),
                  );
                },
              ),
            );
          }(),
        ]),
      ),
    );
  }
}

/// Multi-group filter popover (`.filterpop` in tv4 / `b05-wall-filter.png`).
/// Clicking any chip updates the query in place while keeping the popover open
/// and preserving focus on the clicked chip.
class EvTvWallFilterPopover extends StatefulWidget {
  const EvTvWallFilterPopover({
    super.key, required this.query, required this.facets, required this.total, required this.unit,
    required this.loading, required this.onQueryChanged, required this.onClearFilters, required this.onDismiss, this.onActivity,
  });
  final WallQuery query;
  final WallFacets facets;
  final int total;
  final String unit;
  final bool loading;
  final ValueChanged<WallQuery> onQueryChanged;
  final VoidCallback onClearFilters, onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvWallFilterPopover> createState() => _EvTvWallFilterPopoverState();
}

class _EvTvWallFilterPopoverState extends State<EvTvWallFilterPopover> {
  static const int _collapsedLimit = 6;

  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ev_tv_wall_filter_scope');
  final Map<String, FocusNode> _chipNodes = {};
  final Map<String, String> _genreLabels = {};
  final Map<String, String> _yearLabels = {};
  final FocusNode _clearNode = FocusNode(debugLabel: 'ev_tv_wall_filter_clear');
  final FocusNode _applyNode = FocusNode(debugLabel: 'ev_tv_wall_filter_apply');
  bool _genresExpanded = false;
  bool _yearsExpanded = false;

  static String _yearKey(YearRange r) => '${r.from ?? ''}_${r.to ?? ''}';

  void _rememberFacetLabels(WallFacets facets) {
    for (final g in facets.genres) {
      _genreLabels[g.value] = g.label;
    }
    for (final y in facets.years) {
      _yearLabels[_yearKey(y.value)] = y.label;
    }
  }

  List<FacetOption<String>> get _genreOptions {
    final list = List<FacetOption<String>>.of(widget.facets.genres);
    final sel = widget.query.genreId;
    if (sel != null && !list.any((o) => o.value == sel)) {
      list.add(FacetOption<String>(value: sel, label: _genreLabels[sel] ?? sel, count: 0));
    }
    return list;
  }

  List<FacetOption<YearRange>> get _yearOptions {
    final list = List<FacetOption<YearRange>>.of(widget.facets.years);
    final sel = widget.query.years;
    if (sel != null && !list.any((o) => evTvSameYearRange(o.value, sel))) {
      list.add(FacetOption<YearRange>(value: sel, label: _yearLabels[_yearKey(sel)] ?? evTvYearRangeLabel(sel), count: 0));
    }
    return list;
  }

  FocusNode _nodeFor(String id) => _chipNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_wall_fchip_$id'));

  ({List<FacetOption<T>> items, int hiddenCount}) _sliceOptions<T>(
    List<FacetOption<T>> all, {
    required bool expanded,
    required bool Function(T value) isSelected,
  }) {
    if (expanded || all.length <= _collapsedLimit) {
      return (items: all, hiddenCount: 0);
    }
    final visible = all.take(_collapsedLimit).toList();
    if (!visible.any((o) => isSelected(o.value))) {
      for (final o in all.skip(_collapsedLimit)) {
        if (isSelected(o.value)) {
          visible.add(o);
          break;
        }
      }
    }
    return (items: visible, hiddenCount: all.length - visible.length);
  }

  @override
  void initState() {
    super.initState();
    _rememberFacetLabels(widget.facets);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final id = widget.query.genreId != null ? 'genre_${widget.query.genreId}' : 'watched_${widget.query.watched.name}';
      if (_nodeFor(id).canRequestFocus) _nodeFor(id).requestFocus();
    });
  }

  @override
  void didUpdateWidget(EvTvWallFilterPopover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _rememberFacetLabels(widget.facets);
  }

  @override
  void dispose() {
    _scope.dispose();
    _clearNode.dispose();
    _applyNode.dispose();
    for (final n in _chipNodes.values) { n.dispose(); }
    super.dispose();
  }

  List<FacetOption<WatchFilter>> get _watchOptions => widget.facets.watched.isNotEmpty
      ? widget.facets.watched : [for (final w in WatchFilter.values) FacetOption(value: w, label: evTvWatchFilterLabel(w))];

  List<FacetOption<TechFilter>> get _techOptions => widget.facets.technologies.isNotEmpty
      ? widget.facets.technologies : [for (final t in TechFilter.values) FacetOption(value: t, label: evTvTechFilterLabel(t))];

  void _emit({WatchFilter? watched, Object? genreId = _keep, Object? years = _keep, Object? tech = _keep}) => widget.onQueryChanged((
    scope: widget.query.scope, sort: widget.query.sort, sortOrder: widget.query.sortOrder,
    watched: watched ?? widget.query.watched,
    genreId: identical(genreId, _keep) ? widget.query.genreId : genreId as String?,
    years: identical(years, _keep) ? widget.query.years : years as YearRange?,
    technology: identical(tech, _keep) ? widget.query.technology : tech as TechFilter?,
  ));
  static const Object _keep = Object();

  void _ensureVisible(FocusNode node) {
    final ctx = node.context;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: EvDurations.fast, curve: EvCurves.out);
  }

  KeyEventResult _handleScopeKey(FocusNode _, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == null) return KeyEventResult.ignored;
    if (a == EvTvAction.back) { widget.onDismiss(); return KeyEventResult.handled; }
    final dir = switch (a) {
      EvTvAction.left => TraversalDirection.left, EvTvAction.right => TraversalDirection.right,
      EvTvAction.up => TraversalDirection.up, EvTvAction.down => TraversalDirection.down, _ => null,
    };
    if (dir == null) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.handled;
    if (focused == _clearNode && dir == TraversalDirection.right) { _applyNode.requestFocus(); return KeyEventResult.handled; }
    if (focused == _applyNode && dir == TraversalDirection.left) { _clearNode.requestFocus(); return KeyEventResult.handled; }
    if ((focused == _clearNode || focused == _applyNode) && dir == TraversalDirection.down) return KeyEventResult.handled;
    if (!focused.focusInDirection(dir) && dir == TraversalDirection.down && _applyNode.canRequestFocus) _applyNode.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final hasActive = evTvHasActiveWallFilters(widget.query);
    final applyLabel = widget.loading ? '刷新中…' : '显示 ${widget.total} ${widget.unit}';
    final allGenres = _genreOptions;
    final allYears = _yearOptions;
    final genreSlice = _sliceOptions(
      allGenres,
      expanded: _genresExpanded,
      isSelected: (v) => widget.query.genreId == v,
    );
    final yearSlice = _sliceOptions(
      allYears,
      expanded: _yearsExpanded,
      isSelected: (v) => evTvSameYearRange(widget.query.years, v),
    );
    return FocusScope(
      node: _scope, autofocus: true, onKeyEvent: _handleScopeKey,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: EvTvSolidPanel(
          key: const Key('ev_tv_wall_filter_popover'), side: EvTvPanelSide.center, width: scale.dp(780), constraints: BoxConstraints(maxHeight: scale.dp(820)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(scale.dp(24), scale.dp(20), scale.dp(24), scale.dp(16)),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                _sectionHeader(theme, tokens, scale, EvIcons.eye, '观看状态'),
                SizedBox(height: scale.dp(10)),
                Wrap(spacing: scale.dp(10), runSpacing: scale.dp(8), children: [
                  for (final o in _watchOptions) _chip(theme, tokens, scale, id: 'watched_${o.value.name}', icon: evTvWatchFilterIcon(o.value),
                      label: o.label, count: o.count, selected: widget.query.watched == o.value, onSelect: () => _emit(watched: o.value)),
                ]),
                if (allGenres.isNotEmpty) ...[
                  SizedBox(height: scale.dp(16)),
                  _sectionHeader(theme, tokens, scale, EvIcons.tag, '类型'),
                  SizedBox(height: scale.dp(10)),
                  Wrap(spacing: scale.dp(10), runSpacing: scale.dp(8), children: [
                    for (final o in genreSlice.items) _chip(theme, tokens, scale, id: 'genre_${o.value}', icon: evTvWallGenreIcon(o.label),
                        label: o.label, count: o.count, selected: widget.query.genreId == o.value,
                        onSelect: () => _emit(genreId: widget.query.genreId == o.value ? null : o.value)),
                    if (genreSlice.hiddenCount > 0 || (_genresExpanded && allGenres.length > _collapsedLimit))
                      _chip(theme, tokens, scale, id: 'genre_toggle', icon: EvIcons.down, iconTurns: _genresExpanded ? 0.5 : 0.0,
                          label: _genresExpanded ? '收起' : '更多 +${genreSlice.hiddenCount}', selected: false,
                          onSelect: () {
                            setState(() => _genresExpanded = !_genresExpanded);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _ensureVisible(_nodeFor('genre_toggle'));
                            });
                          }),
                  ]),
                ],
                if (allYears.isNotEmpty) ...[
                  SizedBox(height: scale.dp(16)),
                  _sectionHeader(theme, tokens, scale, EvIcons.calendar, '年份'),
                  SizedBox(height: scale.dp(10)),
                  Wrap(spacing: scale.dp(10), runSpacing: scale.dp(8), children: [
                    for (final o in yearSlice.items) _chip(theme, tokens, scale, id: 'year_${o.value.from ?? ''}_${o.value.to ?? ''}',
                        label: o.label, count: o.count, selected: evTvSameYearRange(widget.query.years, o.value),
                        onSelect: () => _emit(years: evTvSameYearRange(widget.query.years, o.value) ? null : o.value)),
                    if (yearSlice.hiddenCount > 0 || (_yearsExpanded && allYears.length > _collapsedLimit))
                      _chip(theme, tokens, scale, id: 'year_toggle', icon: EvIcons.down, iconTurns: _yearsExpanded ? 0.5 : 0.0,
                          label: _yearsExpanded ? '收起' : '更多 +${yearSlice.hiddenCount}', selected: false,
                          onSelect: () {
                            setState(() => _yearsExpanded = !_yearsExpanded);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _ensureVisible(_nodeFor('year_toggle'));
                            });
                          }),
                  ]),
                ],
                SizedBox(height: scale.dp(16)),
                _sectionHeader(theme, tokens, scale, EvIcons.spark, '画质 / 音轨'),
                SizedBox(height: scale.dp(10)),
                Wrap(spacing: scale.dp(10), runSpacing: scale.dp(8), children: [
                  for (final o in _techOptions) _chip(theme, tokens, scale, id: 'tech_${o.value.name}', icon: evTvTechFilterIcon(o.value),
                      label: o.label, count: o.count, selected: widget.query.technology == o.value,
                      onSelect: () => _emit(tech: widget.query.technology == o.value ? null : o.value)),
                ]),
              ]),
            )),
            Container(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(14)),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.line, width: math.max(1.0, scale.dp(1))))),
              child: Row(children: [
                _footerButton(theme, tokens, scale, key: const Key('ev_tv_wall_filter_clear'), node: _clearNode, icon: EvIcons.retry,
                    label: '清除', primary: false, enabled: hasActive, onSelect: hasActive ? widget.onClearFilters : () {}),
                const Spacer(),
                _footerButton(theme, tokens, scale, key: const Key('ev_tv_wall_filter_apply'), node: _applyNode, icon: EvIcons.check,
                    label: applyLabel, primary: true, enabled: true, onSelect: widget.onDismiss),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _footerButton(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, {
    required Key key, required FocusNode node, required EvIconData icon, required String label,
    required bool primary, required bool enabled, required VoidCallback onSelect,
  }) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, focusNode: node, enableScale: false, onActivity: widget.onActivity, onSelect: onSelect, semanticLabel: label,
    builder: (_, focused) {
      final alpha = enabled ? 1.0 : 0.45;
      final bg = focused ? tokens.focusBg : (primary ? (theme.isPaper ? tokens.accent : const Color(0xFFEAEAEF)) : const Color(0x00000000));
      final fg = focused ? tokens.focusFg : (primary ? (theme.isPaper ? const Color(0xFFFFFFFF) : const Color(0xFF0B0B0D)) : tokens.ink.withValues(alpha: tokens.ink.a * alpha));
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(54), padding: EdgeInsets.symmetric(horizontal: scale.dp(primary ? 24 : 20)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? tokens.focusRing(scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg),
          SizedBox(width: scale.dp(8)),
          Text(label, maxLines: 1, softWrap: false,
              style: theme.bodyStyle(scale.type.body, fontWeight: primary ? FontWeight.w700 : FontWeight.w600, color: fg, height: 1.0)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      );
    },
  );

  Widget _sectionHeader(EvTheme theme, EvTvTokens tokens, EvTvScale scale, EvIconData icon, String title) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      EvIcon(icon, size: scale.type.icon(scale.type.aux), color: tokens.inkMuted),
      SizedBox(width: scale.dp(8)),
      Text(title, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: tokens.inkMuted, height: 1.0)),
    ],
  );

  Widget _chip(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, {
    required String id, EvIconData? icon, double iconTurns = 0.0, required String label, int? count, required bool selected, required VoidCallback onSelect,
  }) {
    final node = _nodeFor(id), dimmed = count == 0 && !selected;
    return EvTvFocusable(
      key: Key('ev_tv_wall_fchip_$id'), kind: EvTvFocusKind.tab, focusNode: node, enableScale: false,
      onActivity: widget.onActivity, onSelect: onSelect, onFocusChange: (f) { if (f) _ensureVisible(node); },
      semanticLabel: count != null ? '$label $count' : label,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (selected ? (theme.isPaper ? tokens.activeBg : const Color(0xFFEAEAEF)) : (theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill));
        final fg = focused ? tokens.focusFg : (selected ? (theme.isPaper ? tokens.activeFg : const Color(0xFF0B0B0D)) : tokens.ink);
        final border = (focused || selected) ? null : Border.all(color: theme.isPaper ? const Color(0xFFD1CFC5) : theme.line, width: math.max(1.0, scale.dp(1)));
        return Opacity(
          opacity: (!focused && dimmed) ? 0.42 : 1.0,
          child: AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(46), padding: EdgeInsets.symmetric(horizontal: scale.dp(14)),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border, boxShadow: focused ? tokens.focusRing(scale) : null),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[
                iconTurns == 0.0
                    ? EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg)
                    : AnimatedRotation(turns: iconTurns, duration: EvDurations.fast, curve: EvCurves.out, child: EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg)),
                SizedBox(width: scale.dp(8)),
              ],
              Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, fontWeight: (focused || selected) ? FontWeight.w600 : FontWeight.w500, color: fg, height: 1.0)),
              if (count != null) ...[
                SizedBox(width: scale.dp(6)),
                Text('$count', maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w500, color: fg.withValues(alpha: fg.a * 0.62), height: 1.0)
                        .copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ]),
          ),
        );
      },
    );
  }
}
