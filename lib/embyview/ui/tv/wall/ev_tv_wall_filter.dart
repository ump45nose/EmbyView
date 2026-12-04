import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

enum EvTvWallFilterKind { sort, genre, year, watched, technology }

bool evTvSameWallScope(WallScope a, WallScope b) => switch ((a, b)) {
  (ZoneWallScope(zoneId: final x), ZoneWallScope(zoneId: final y)) => x == y,
  (FeatureWallScope(feature: final x), FeatureWallScope(feature: final y)) => x == y,
  (GenreWallScope(genreId: final x), GenreWallScope(genreId: final y)) => x == y,
  (StudioWallScope(studioId: final x), StudioWallScope(studioId: final y)) => x == y,
  _ => false,
};

bool evTvSameYearRange(YearRange? a, YearRange? b) => a?.from == b?.from && a?.to == b?.to;

bool evTvSameWallQuery(WallQuery a, WallQuery b) =>
    evTvSameWallScope(a.scope, b.scope) && a.sort == b.sort && a.effectiveSortOrder == b.effectiveSortOrder && a.watched == b.watched &&
    a.genreId == b.genreId && evTvSameYearRange(a.years, b.years) && a.technology == b.technology;

bool evTvHasActiveWallFilters(WallQuery q) =>
    q.watched != WatchFilter.all || q.genreId != null || q.years != null || q.technology != null;

String evTvWallSortLabel(WallSort sort) => switch (sort) {
  WallSort.added => '最近添加', WallSort.title => '名称', WallSort.year => '年份', WallSort.score => '评分', WallSort.random => '随机',
};

String evTvWatchFilterLabel(WatchFilter filter) => switch (filter) {
  WatchFilter.all => '全部', WatchFilter.unplayed => '未看', WatchFilter.played => '已看', WatchFilter.favorite => '收藏',
};

String evTvTechFilterLabel(TechFilter filter) => switch (filter) {
  TechFilter.uhd4k => '4K', TechFilter.dolbyVision => '杜比视界', TechFilter.hdr => 'HDR', TechFilter.surround51 => '5.1',
};

String evTvYearRangeLabel(YearRange r) {
  if (r.from != null && r.to != null) return r.from == r.to ? '${r.from}' : '${r.from}–${r.to}';
  if (r.from != null) return '${r.from} 以后';
  return r.to != null ? '${r.to} 以前' : '全部';
}

/// Parsed result of a spoken or typed wall filter utterance.
@immutable
class EvTvWallVoiceFilterResult {
  const EvTvWallVoiceFilterResult({this.sort, this.watched, this.genreId, this.years, this.technology, this.matchedLabels = const [], this.fallbackKeyword});
  final WallSort? sort;
  final WatchFilter? watched;
  final String? genreId, fallbackKeyword;
  final YearRange? years;
  final TechFilter? technology;
  final List<String> matchedLabels;
  bool get hasStructuredFilter => sort != null || watched != null || genreId != null || years != null || technology != null;
}

/// Parses spoken filter expressions such as 「2020 年以后的科幻片」「4K 杜比视界 未看」
/// into structured [WallQuery] conditions, or falls back to a search keyword.
EvTvWallVoiceFilterResult parseVoiceWallFilter(String rawText, WallFacets facets) {
  final text = rawText.trim();
  if (text.isEmpty) return const EvTvWallVoiceFilterResult();
  final low = text.toLowerCase(), matched = <String>[];

  YearRange? years;
  final rangeM = RegExp(r'(19\d{2}|20\d{2})\s*年?\s*(?:到|至|-|~|—)\s*(19\d{2}|20\d{2})\s*年?').firstMatch(text);
  final afterM = RegExp(r'(19\d{2}|20\d{2})\s*年?\s*(?:以后|之后|以来|后|起|\+)').firstMatch(text);
  final beforeM = RegExp(r'(19\d{2}|20\d{2})\s*年?\s*(?:以前|之前|前)').firstMatch(text);
  final decadeM = RegExp(r'(?:19|20)?(80|90|00|10|20)\s*年代').firstMatch(text);
  final singleM = RegExp(r'(19\d{2}|20\d{2})\s*年?').firstMatch(text);
  if (rangeM != null) {
    final a = int.parse(rangeM.group(1)!), b = int.parse(rangeM.group(2)!);
    years = YearRange(from: a <= b ? a : b, to: a <= b ? b : a);
  } else if (afterM != null) { years = YearRange(from: int.parse(afterM.group(1)!)); }
  else if (beforeM != null) { years = YearRange(to: int.parse(beforeM.group(1)!)); }
  else if (decadeM != null) { final d = int.parse(decadeM.group(1)!), base = d >= 50 ? 1900 + d : 2000 + d; years = YearRange(from: base, to: base + 9); }
  else if (singleM != null) { final y = int.parse(singleM.group(1)!); years = YearRange(from: y, to: y); }
  if (years != null) matched.add(evTvYearRangeLabel(years));

  TechFilter? tech;
  if (RegExp(r'杜比视界|杜比|dolby|\bdv\b').hasMatch(low)) { tech = TechFilter.dolbyVision; }
  else if (RegExp(r'hdr10\+?|hdr|hlg').hasMatch(low)) { tech = TechFilter.hdr; }
  else if (RegExp(r'4k|2160p?|超清|uhd').hasMatch(low)) { tech = TechFilter.uhd4k; }
  else if (RegExp(r'5\.1|环绕|全景声|atmos').hasMatch(low)) { tech = TechFilter.surround51; }
  if (tech != null) matched.add(evTvTechFilterLabel(tech));

  WatchFilter? watched;
  if (RegExp(r'未看|没看过|没看|unplayed').hasMatch(low)) { watched = WatchFilter.unplayed; }
  else if (RegExp(r'已看|看过|played').hasMatch(low)) { watched = WatchFilter.played; }
  else if (RegExp(r'收藏|喜欢|favorite').hasMatch(low)) { watched = WatchFilter.favorite; }
  if (watched != null) matched.add(evTvWatchFilterLabel(watched));

  WallSort? sort;
  if (RegExp(r'高分|评分|好评').hasMatch(low)) { sort = WallSort.score; }
  else if (RegExp(r'最新|最近添加|新片').hasMatch(low)) { sort = WallSort.added; }
  else if (RegExp(r'随机|随便').hasMatch(low)) { sort = WallSort.random; }
  else if (RegExp(r'按年份|年份排').hasMatch(low)) { sort = WallSort.year; }
  else if (RegExp(r'按名称|拼音|字母').hasMatch(low)) { sort = WallSort.title; }
  if (sort != null) matched.add(evTvWallSortLabel(sort));

  String? genreId;
  final sortedGenres = [...facets.genres]..sort((a, b) => b.label.length.compareTo(a.label.length));
  for (final g in sortedGenres) {
    final lbl = g.label.trim();
    if (lbl.isNotEmpty && low.contains(lbl.toLowerCase())) { genreId = g.value; matched.add(lbl); break; }
  }
  final hasStructured = sort != null || watched != null || genreId != null || years != null || tech != null;
  return EvTvWallVoiceFilterResult(
    sort: sort, watched: watched, genreId: genreId, years: years, technology: tech,
    matchedLabels: matched, fallbackKeyword: hasStructured ? null : text,
  );
}

@immutable
class EvTvWallFilterOption {
  const EvTvWallFilterOption({required this.label, required this.selected, required this.onSelect, this.count});
  final String label;
  final bool selected;
  final int? count;
  final VoidCallback onSelect;
}

/// Horizontal row of filter chips + voice filter chip mirroring `.fchips` in `tv.html`.
class EvTvWallFilterBar extends StatelessWidget {
  const EvTvWallFilterBar({
    super.key, required this.query, required this.facets, required this.chipNodes,
    required this.onOpenFilter, required this.onOpenVoiceFilter, required this.onExitUp, required this.onExitDown,
    this.voiceHint, this.onActivity,
  });

  final WallQuery query;
  final WallFacets facets;
  final List<FocusNode> chipNodes;
  final ValueChanged<EvTvWallFilterKind> onOpenFilter;
  final VoidCallback onOpenVoiceFilter, onExitUp, onExitDown;
  final String? voiceHint;
  final VoidCallback? onActivity;

  String _sortV() => facets.sorts.where((o) => o.value == query.sort).firstOrNull?.label ?? evTvWallSortLabel(query.sort);
  String _genreV() => query.genreId == null ? '全部' : (facets.genres.where((o) => o.value == query.genreId).firstOrNull?.label ?? query.genreId!);
  String _yearV() => query.years == null ? '全部' : (facets.years.where((o) => evTvSameYearRange(o.value, query.years)).firstOrNull?.label ?? evTvYearRangeLabel(query.years!));
  String _watchV() => facets.watched.where((o) => o.value == query.watched).firstOrNull?.label ?? evTvWatchFilterLabel(query.watched);
  String _techV() => query.technology == null ? '全部' : (facets.technologies.where((o) => o.value == query.technology).firstOrNull?.label ?? evTvTechFilterLabel(query.technology!));

  KeyEventResult _handleKey(int idx, KeyEvent event) {
    final a = EvTvGamepadMapper.resolveEvent(event, allowRepeat: true);
    if (a == EvTvAction.left) { if (idx > 0 && chipNodes[idx - 1].canRequestFocus) chipNodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right) { if (idx + 1 < chipNodes.length && chipNodes[idx + 1].canRequestFocus) chipNodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) { onExitUp(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { onExitDown(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final items = [
      (key: 'sort', k: '排序', v: _sortV(), set: false, kind: EvTvWallFilterKind.sort),
      (key: 'genre', k: '类型', v: _genreV(), set: query.genreId != null, kind: EvTvWallFilterKind.genre),
      (key: 'year', k: '年代', v: _yearV(), set: query.years != null, kind: EvTvWallFilterKind.year),
      (key: 'watched', k: '状态', v: _watchV(), set: query.watched != WatchFilter.all, kind: EvTvWallFilterKind.watched),
      (key: 'tech', k: '规格', v: _techV(), set: query.technology != null, kind: EvTvWallFilterKind.technology),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal, clipBehavior: Clip.none, physics: const NeverScrollableScrollPhysics(),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) SizedBox(width: scale.dp(10)),
          _chip(theme, scale, key: Key('ev_tv_wall_chip_${items[i].key}'), node: chipNodes[i], prefix: items[i].k, label: items[i].v,
            active: items[i].set, onSelect: () => onOpenFilter(items[i].kind), onKey: (_, e) => _handleKey(i, e)),
        ],
        SizedBox(width: scale.dp(10)),
        _chip(theme, scale, key: const Key('ev_tv_wall_chip_voice'), node: chipNodes[5], icon: EvIcons.mic,
          label: voiceHint?.isNotEmpty == true ? voiceHint! : '说个条件筛选', active: false, onSelect: onOpenVoiceFilter, onKey: (_, e) => _handleKey(5, e)),
      ]),
    );
  }

  Widget _chip(EvTheme theme, EvTvScale scale, {required Key key, required FocusNode node, String? prefix, EvIconData? icon,
      required String label, required bool active, required VoidCallback onSelect, required FocusOnKeyEventCallback onKey}) => EvTvFocusable(
    key: key, kind: EvTvFocusKind.tab, focusNode: node, onSelect: onSelect, onKeyEvent: onKey, onActivity: onActivity,
    semanticLabel: prefix != null ? '$prefix $label' : label,
    builder: (_, focused) {
      final inv = focused || active, bg = inv ? EvTvFocusStyle.invertedBg(theme) : theme.fill, fg = inv ? EvTvFocusStyle.invertedFg(theme) : theme.ink;
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(48), padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[EvIcon(icon, size: scale.dp(22), color: fg), SizedBox(width: scale.dp(8))],
          if (prefix != null) ...[Text(prefix, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w500, color: inv ? fg.withValues(alpha: fg.a * 0.65) : theme.ink3, height: 1.0)), SizedBox(width: scale.dp(8))],
          Text(label, style: theme.bodyStyle(scale.bodyFont(21), fontWeight: FontWeight.w600, color: fg, height: 1.0)),
        ]),
      );
    },
  );
}

/// D-pad modal option picker for wall sort/filter facets.
class EvTvWallOptionMenu extends StatelessWidget {
  const EvTvWallOptionMenu({super.key, required this.title, required this.options, required this.onDismiss, this.onActivity});
  final String title;
  final List<EvTvWallFilterOption> options;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final sel = options.indexWhere((o) => o.selected);
    return EvTvPopupMenu(
      surfaceKey: const Key('ev_tv_wall_filter_menu'), title: title, itemCount: options.length,
      initialFocusIndex: sel >= 0 ? sel : 0, minWidthDu: 340, maxWidthDu: 460, maxHeightDu: 560,
      radiusDu: 22, paddingDu: 14, onDismiss: onDismiss,
      itemBuilder: (_, i, node, onKey) {
        final o = options[i];
        return EvTvMenuRow(
          key: Key('ev_tv_wall_opt_${o.label}'), focusNode: node, onSelect: o.onSelect, onKeyEvent: onKey,
          onActivity: onActivity, semanticLabel: o.label, minHeightDu: 50, verticalPadDu: 13,
          builder: (_, focused, fg) {
            final rowFg = focused ? fg : (o.selected ? theme.brand : theme.ink);
            return Row(children: [
              SizedBox(width: scale.dp(26), child: o.selected ? EvIcon(EvIcons.check, size: scale.dp(20), color: rowFg) : null),
              SizedBox(width: scale.dp(8)),
              Expanded(child: Text(o.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.bodyFont(22), fontWeight: o.selected || focused ? FontWeight.w600 : FontWeight.w500, color: rowFg))),
              if (o.count != null) Text('${o.count}', style: theme.bodyStyle(scale.auxFont(19), color: rowFg.withValues(alpha: rowFg.a * 0.65))),
            ]);
          },
        );
      },
    );
  }
}

/// Modal voice/keyboard overlay for wall natural-language filtering.
class EvTvWallVoiceOverlay extends StatefulWidget {
  const EvTvWallVoiceOverlay({super.key, required this.voice, required this.onSubmitted, required this.onDismiss, this.onActivity});
  final VoiceInput? voice;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onDismiss;
  final VoidCallback? onActivity;

  @override
  State<EvTvWallVoiceOverlay> createState() => _EvTvWallVoiceOverlayState();
}

class _EvTvWallVoiceOverlayState extends State<EvTvWallVoiceOverlay> {
  final FocusNode _fieldNode = FocusNode(debugLabel: 'ev_tv_wall_voice_field');
  @override void dispose() { _fieldNode.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Center(child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.dp(880)),
      child: EvTvGlass(
        key: const Key('ev_tv_wall_voice_overlay'), solid: true, borderRadius: BorderRadius.circular(scale.dp(26)), padding: EdgeInsets.all(scale.dp(28)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('语音筛选', style: theme.displayStyle(scale.displayFont(30), color: theme.ink)),
          SizedBox(height: scale.dp(8)),
          Text('试着说「2020 年以后的科幻片」「4K 未看」或直接说片名', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
          SizedBox(height: scale.dp(20)),
          EvTvVoiceTextField(
            voice: widget.voice, focusNode: _fieldNode, autofocus: true, autoStartVoice: true,
            label: '筛选条件', hintText: '说出年代、类型、规格或关键词', onActivity: widget.onActivity,
            onSubmitted: (t) => t.trim().isNotEmpty ? widget.onSubmitted(t.trim()) : widget.onDismiss(),
          ),
        ]),
      ),
    ));
  }
}
