import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../kit/phone_widgets.dart';
import 'phone_wall_page.dart';

String? _decadeIdForRange(YearRange? years) {
  if (years == null) return null;
  if (years.from == 2020 && years.to == null) return '2020s';
  if (years.from == 2010 && years.to == 2019) return '2010s';
  if (years.from == 2000 && years.to == 2009) return '2000s';
  if (years.from == null && years.to == 1999) return 'earlier';
  if (years.from != null && years.from == years.to) return '${years.from}';
  return '${years.from ?? ''}-${years.to ?? ''}';
}

YearRange? phoneWallDecadeRange(String? decadeId) {
  if (decadeId == null || decadeId.isEmpty) return null;
  final singleYear = int.tryParse(decadeId);
  if (singleYear != null) {
    return YearRange(from: singleYear, to: singleYear);
  }
  return switch (decadeId) {
    '2020s' => const YearRange(from: 2020),
    '2010s' => const YearRange(from: 2010, to: 2019),
    '2000s' => const YearRange(from: 2000, to: 2009),
    'earlier' => const YearRange(to: 1999),
    _ => null,
  };
}

String phoneWallSortLabel(WallSort sort) => switch (sort) {
  WallSort.title => '标题',
  WallSort.added => '最近添加',
  WallSort.year => '年份',
  WallSort.score => '评分',
  WallSort.random => '随机',
};

String _watchFilterLabel(WatchFilter filter) => switch (filter) {
  WatchFilter.all => '全部',
  WatchFilter.unplayed => '未看',
  WatchFilter.played => '已看',
  WatchFilter.favorite => '收藏',
};

String _decadeLabel(String id) => switch (id) {
  'earlier' => '更早',
  _ => id,
};

String _techLabel(TechFilter tech, List<FacetOption<TechFilter>> options) =>
    options.where((t) => t.value == tech).firstOrNull?.label ??
    switch (tech) {
      TechFilter.uhd4k => '4K',
      TechFilter.dolbyVision => '杜比视界',
      TechFilter.hdr => 'HDR',
      TechFilter.surround51 => '5.1',
    };

String _posterSubline(MediaCard card, WallSort sort) {
  if (sort == WallSort.score) {
    final score = card.rating?.trim();
    if (score != null && score.isNotEmpty) {
      return '★ $score';
    }
  }
  if (card.year != null && card.year! > 0) {
    return '${card.year}';
  }
  return '';
}

/// Pure mapping from shared wall data/status fields to [PhoneWallState].
PhoneWallState mapPhoneWallState({
  required String title,
  required EvIconData icon,
  required String unit,
  required WallQuery query,
  required WallInfo? info,
  required WallFacets facets,
  required Map<int, List<MediaCard>> pages,
  required Map<int, EmbyViewFailure> pageErrors,
  required int pageSize,
  required bool loading,
  required EmbyViewFailure? error,
  String? activeLetter,
  bool showBack = true,
  bool canSwitchZone = false,
  bool sortSheetOpen = false,
  bool filterSheetOpen = false,
  WallQuery? draftQuery,
  bool zoneSheetOpen = false,
  List<ZoneTile> availableZones = const [],
  String? selectedZoneId,
  double devicePixelRatio = 2.0,
  List<PersonCredit> people = const [],
  bool peopleLoading = false,
  bool showsPeople = false,
  String? peopleError,
  String? emptyTitle,
}) {
  final effectiveUnit = unit.isNotEmpty ? unit : '部';
  final activeFilterCount =
      (query.watched != WatchFilter.all ? 1 : 0) +
      (query.genreId != null ? 1 : 0) +
      (query.years != null ? 1 : 0) +
      (query.technology != null ? 1 : 0);
  final hasActiveFilters = activeFilterCount > 0;
  final sortDescending = query.effectiveSortOrder == WallSortOrder.descending;

  final posterWidth = math.max(120, (112 * devicePixelRatio).round());

  if (loading && info == null) {
    return PhoneWallState(
      title: title,
      icon: icon,
      countLabel: '',
      sort: query.sort,
      sortDescending: sortDescending,
      activeFilterCount: activeFilterCount,
      loading: true,
      showBack: showBack,
      canSwitchZone: canSwitchZone,
      downloadBadge: 0,
      people: people,
      peopleLoading: peopleLoading,
      showsPeople: showsPeople,
    );
  }

  if (error != null && info == null) {
    return PhoneWallState(
      title: title,
      icon: icon,
      countLabel: '',
      sort: query.sort,
      sortDescending: sortDescending,
      activeFilterCount: activeFilterCount,
      errorTitle: '加载海报墙失败，请重试',
      errorDetails: error.reason,
      showBack: showBack,
      canSwitchZone: canSwitchZone,
      downloadBadge: 0,
    );
  }

  final total = info?.total ?? 0;
  final chips = <PhoneWallChip>[];
  String? emptySummary;

  if (hasActiveFilters) {
    final parts = <String>[];
    if (query.watched != WatchFilter.all) {
      final lbl = _watchFilterLabel(query.watched);
      parts.add(lbl);
      chips.add(
        PhoneWallChip(
          id: 'clear_watched',
          label: lbl,
          selected: true,
          removable: true,
        ),
      );
    }
    if (query.genreId != null) {
      final lbl =
          facets.genres
              .where((g) => g.value == query.genreId)
              .firstOrNull
              ?.label ??
          query.genreId!;
      parts.add(lbl);
      chips.add(
        PhoneWallChip(
          id: 'clear_genre',
          label: lbl,
          selected: true,
          removable: true,
        ),
      );
    }
    final decId = _decadeIdForRange(query.years);
    if (decId != null) {
      final lbl = _decadeLabel(decId);
      parts.add(lbl);
      chips.add(
        PhoneWallChip(
          id: 'clear_years',
          label: lbl,
          selected: true,
          removable: true,
        ),
      );
    }
    if (query.technology != null) {
      final lbl = _techLabel(query.technology!, facets.technologies);
      parts.add(lbl);
      chips.add(
        PhoneWallChip(
          id: 'clear_tech',
          label: lbl,
          selected: true,
          removable: true,
        ),
      );
    }
    if (total == 0) {
      emptySummary = parts.join(' · ');
    }
  }

  PhoneWallSortSheetState? sortSheet;
  if (sortSheetOpen) {
    sortSheet = PhoneWallSortSheetState(
      sort: query.sort,
      descending: sortDescending,
    );
  }

  PhoneWallFilterSheetState? filterSheet;
  if (filterSheetOpen) {
    final dq = draftQuery ?? query;
    int? countForWatch(WatchFilter f) =>
        facets.watched.where((o) => o.value == f).firstOrNull?.count;
    final yearChips = facets.years.isNotEmpty
        ? [
            for (final y in facets.years.take(12))
              PhoneWallFacetChip(
                id: _decadeIdForRange(y.value) ?? y.label,
                label: y.label,
                count: y.count,
              ),
          ]
        : const [
            PhoneWallFacetChip(id: '2020s', label: '2020s'),
            PhoneWallFacetChip(id: '2010s', label: '2010s'),
            PhoneWallFacetChip(id: '2000s', label: '2000s'),
            PhoneWallFacetChip(id: 'earlier', label: '更早'),
          ];
    filterSheet = PhoneWallFilterSheetState(
      sort: dq.sort,
      descending: dq.effectiveSortOrder == WallSortOrder.descending,
      watchFilter: dq.watched,
      watchCounts: {
        for (final wf in WatchFilter.values)
          if (countForWatch(wf) != null) wf: countForWatch(wf)!,
      },
      genres: [
        for (final g in facets.genres)
          PhoneWallFacetChip(id: g.value, label: g.label, count: g.count),
      ],
      selectedGenreId: dq.genreId,
      decades: yearChips,
      selectedDecadeId: _decadeIdForRange(dq.years),
      technologies: [
        for (final t in facets.technologies)
          PhoneWallTechChip(
            value: t.value,
            label: t.label,
            count: t.count,
          ),
      ],
      selectedTechnology: dq.technology,
      resultCount: total,
      unit: effectiveUnit,
    );
  }

  List<PhoneWallZoneOption>? zoneSheetOptions;
  if (zoneSheetOpen && availableZones.isNotEmpty) {
    zoneSheetOptions = [
      for (final z in availableZones)
        PhoneWallZoneOption(
          id: z.id,
          name: z.name,
          icon: EvIcons.byKey(z.iconKey),
          countLabel: '',
        ),
    ];
  }

  final letterKeys = info?.letterOffsets.keys.toSet();
  final showAz =
      query.sort == WallSort.title && (letterKeys?.isNotEmpty ?? false);

  return PhoneWallState(
    title: title,
    icon: icon,
    countLabel: '',
    sort: query.sort,
    sortDescending: sortDescending,
    activeFilterCount: activeFilterCount,
    chips: chips,
    itemCount: total,
    itemAt: (index) {
      if (index < 0 || index >= total) return null;
      final page = pages[index ~/ pageSize];
      final local = index % pageSize;
      if (page == null || local >= page.length) return null;
      final card = page[local];
      return PhoneWallItem(
        card: card,
        posterImage: resolveArtworkImage(
          card.art.poster,
          physicalWidth: posterWidth,
        ),
        subline: _posterSubline(card, query.sort),
        played: card.played == true,
        unwatchedDot: card.played == false && (card.unplayedCount ?? 0) > 0,
      );
    },
    hasPageErrorAt: (index) => pageErrors.containsKey(index ~/ pageSize),
    emptySummary: emptySummary,
    activeLetter: activeLetter,
    availableLetters: letterKeys,
    showAzRail: showAz,
    showBack: showBack,
    canSwitchZone: canSwitchZone,
    sortSheet: sortSheet,
    filterSheet: filterSheet,
    zoneSheetOptions: zoneSheetOptions,
    selectedZoneId: selectedZoneId,
    downloadBadge: 0,
    people: people,
    peopleLoading: peopleLoading,
    showsPeople: showsPeople,
    peopleError: peopleError,
    emptyTitle: emptyTitle,
  );
}
