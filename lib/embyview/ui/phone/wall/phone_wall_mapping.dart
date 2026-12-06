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
  return '${years.from ?? ''}-${years.to ?? ''}';
}

YearRange? phoneWallDecadeRange(String? decadeId) => switch (decadeId) {
  '2020s' => const YearRange(from: 2020),
  '2010s' => const YearRange(from: 2010, to: 2019),
  '2000s' => const YearRange(from: 2000, to: 2009),
  'earlier' => const YearRange(to: 1999),
  _ => null,
};

String _watchFilterLabel(WatchFilter filter) => switch (filter) {
  WatchFilter.all => '全部',
  WatchFilter.unplayed => '未看',
  WatchFilter.played => '看过',
  WatchFilter.favorite => '收藏',
};

String _decadeLabel(String id) => switch (id) {
  'earlier' => '更早',
  _ => id,
};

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
  bool filterSheetOpen = false,
  WallQuery? draftQuery,
  bool zoneSheetOpen = false,
  List<ZoneTile> availableZones = const [],
  String? selectedZoneId,
  double devicePixelRatio = 2.0,
}) {
  final effectiveUnit = unit.isNotEmpty ? unit : '部';
  final countLabel = info != null ? '${info.total} $effectiveUnit' : '';
  final hasActiveFilters =
      query.watched != WatchFilter.all ||
      query.genreId != null ||
      query.years != null ||
      query.technology != null;

  final posterWidth = math.max(120, (112 * devicePixelRatio).round());

  if (loading && info == null) {
    return PhoneWallState(
      title: title,
      icon: icon,
      countLabel: countLabel,
      loading: true,
      showBack: showBack,
      canSwitchZone: canSwitchZone,
      downloadBadge: 0,
    );
  }

  if (error != null && info == null) {
    return PhoneWallState(
      title: title,
      icon: icon,
      countLabel: countLabel,
      errorTitle: '片库没加载出来',
      errorDetails: error.reason,
      showBack: showBack,
      canSwitchZone: canSwitchZone,
      downloadBadge: 0,
    );
  }

  final total = info?.total ?? 0;
  final chips = <PhoneWallChip>[];
  String? emptySummary;

  if (total == 0 && hasActiveFilters) {
    final parts = <String>[];
    if (query.watched != WatchFilter.all) {
      final lbl = _watchFilterLabel(query.watched);
      parts.add(lbl);
      chips.add(PhoneWallChip(id: 'clear_watched', label: lbl, selected: true, removable: true));
    }
    if (query.genreId != null) {
      final lbl = facets.genres
              .where((g) => g.value == query.genreId)
              .firstOrNull
              ?.label ??
          query.genreId!;
      parts.add(lbl);
      chips.add(PhoneWallChip(id: 'clear_genre', label: lbl, selected: true, removable: true));
    }
    final decId = _decadeIdForRange(query.years);
    if (decId != null) {
      final lbl = _decadeLabel(decId);
      parts.add(lbl);
      chips.add(PhoneWallChip(id: 'clear_years', label: lbl, selected: true, removable: true));
    }
    if (query.technology != null) {
      final lbl = facets.technologies
              .where((t) => t.value == query.technology)
              .firstOrNull
              ?.label ??
          query.technology!.name;
      parts.add(lbl);
      chips.add(PhoneWallChip(id: 'clear_tech', label: lbl, selected: true, removable: true));
    }
    emptySummary = parts.join(' · ');
  } else {
    int? countForWatch(WatchFilter f) =>
        facets.watched.where((o) => o.value == f).firstOrNull?.count;
    chips.add(
      PhoneWallChip(
        id: 'watch_all',
        label: '全部',
        count: (countForWatch(WatchFilter.all) ?? info?.total)?.toString(),
        selected: query.watched == WatchFilter.all && query.technology == null,
      ),
    );
    chips.add(
      PhoneWallChip(
        id: 'watch_unplayed',
        label: '未看',
        count: countForWatch(WatchFilter.unplayed)?.toString(),
        selected: query.watched == WatchFilter.unplayed,
      ),
    );
    chips.add(
      PhoneWallChip(
        id: 'watch_favorite',
        label: '收藏',
        count: countForWatch(WatchFilter.favorite)?.toString(),
        selected: query.watched == WatchFilter.favorite,
      ),
    );
    for (final tech in facets.technologies.take(2)) {
      chips.add(
        PhoneWallChip(
          id: 'tech_${tech.value.name}',
          label: tech.label,
          count: tech.count?.toString(),
          selected: query.technology == tech.value,
        ),
      );
    }
  }

  PhoneWallFilterSheetState? filterSheet;
  if (filterSheetOpen) {
    final dq = draftQuery ?? query;
    filterSheet = PhoneWallFilterSheetState(
      sort: dq.sort,
      descending: dq.effectiveSortOrder == WallSortOrder.descending,
      watchFilter: dq.watched,
      genres: [
        for (final g in facets.genres)
          PhoneWallFacetChip(id: g.value, label: g.label),
      ],
      selectedGenreId: dq.genreId,
      decades: const [
        PhoneWallFacetChip(id: '2020s', label: '2020s'),
        PhoneWallFacetChip(id: '2010s', label: '2010s'),
        PhoneWallFacetChip(id: '2000s', label: '2000s'),
        PhoneWallFacetChip(id: 'earlier', label: '更早'),
      ],
      selectedDecadeId: _decadeIdForRange(dq.years),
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
          countLabel: '${z.total} ${z.unit.isNotEmpty ? z.unit : '部'}',
        ),
    ];
  }

  final letterKeys = info?.letterOffsets.keys.toSet();
  final showAz = query.sort == WallSort.title && (letterKeys?.isNotEmpty ?? false);

  return PhoneWallState(
    title: title,
    icon: icon,
    countLabel: countLabel,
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
        posterImage: resolveArtworkImage(card.art.poster, physicalWidth: posterWidth),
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
    filterSheet: filterSheet,
    zoneSheetOptions: zoneSheetOptions,
    selectedZoneId: selectedZoneId,
    downloadBadge: 0,
  );
}
