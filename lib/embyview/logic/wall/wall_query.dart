import '../../contracts/media.dart';

bool sameWallScope(WallScope a, WallScope b) => switch ((a, b)) {
  (FavoritesWallScope(), FavoritesWallScope()) => true,
  (ZoneWallScope(zoneId: final x), ZoneWallScope(zoneId: final y)) => x == y,
  (FeatureWallScope(feature: final x), FeatureWallScope(feature: final y)) =>
    x == y,
  (GenreWallScope(genreId: final x), GenreWallScope(genreId: final y)) =>
    x == y,
  (StudioWallScope(studioId: final x), StudioWallScope(studioId: final y)) =>
    x == y,
  _ => false,
};

bool sameYearRange(YearRange? a, YearRange? b) =>
    a?.from == b?.from && a?.to == b?.to;

bool sameWallGenreId(String? a, String? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  final sa = a.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
  final sb = b.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
  if (sa.isEmpty || sb.isEmpty) return sa.isEmpty && sb.isEmpty;
  return sa.length == sb.length && sa.containsAll(sb);
}

final _kNumericGenreIdPattern = RegExp(r'^\d+(?:\s*,\s*\d+)*$');

/// Resolves a human-readable genre name for [genreId] (which may be a
/// comma-separated merged ID such as `"597,73"` whose ordering can differ
/// between zone rail and wall facets).
///
/// Returns `null` while facets are still loading and [genreId] looks like a raw
/// numeric ID so the chip never flashes `"597,73 ×"`.
String? resolveWallGenreLabel(
  String genreId,
  List<FacetOption<String>> genreFacets, {
  List<NamedRef> fallbackGenres = const [],
  String? wallTitle,
  bool facetsLoading = false,
}) {
  final trimmed = genreId.trim();
  if (trimmed.isEmpty) return null;

  for (final option in genreFacets) {
    if (option.value == trimmed || sameWallGenreId(option.value, trimmed)) {
      if (option.label.trim().isNotEmpty) return option.label.trim();
    }
  }

  final parts = trimmed.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  if (parts.length > 1) {
    final labels = <String>[];
    for (final part in parts) {
      final hit = genreFacets.where((o) =>
          o.value == part ||
          o.value.split(',').map((s) => s.trim()).contains(part)).firstOrNull;
      if (hit != null && hit.label.trim().isNotEmpty && !labels.contains(hit.label.trim())) {
        labels.add(hit.label.trim());
      }
    }
    if (labels.isNotEmpty) return labels.join(' · ');
  }

  for (final ref in fallbackGenres) {
    if (ref.id == trimmed || sameWallGenreId(ref.id, trimmed)) {
      if (ref.name.trim().isNotEmpty) return ref.name.trim();
    }
  }

  final looksNumeric = _kNumericGenreIdPattern.hasMatch(trimmed);
  if (looksNumeric && wallTitle != null && wallTitle.contains('·')) {
    final suffix = wallTitle.split('·').last.trim();
    if (suffix.isNotEmpty) return suffix;
  }

  if (looksNumeric && facetsLoading) return null;
  return trimmed;
}

bool sameWallQuery(WallQuery a, WallQuery b) =>
    sameWallScope(a.scope, b.scope) &&
    a.sort == b.sort &&
    a.effectiveSortOrder == b.effectiveSortOrder &&
    a.watched == b.watched &&
    sameWallGenreId(a.genreId, b.genreId) &&
    sameYearRange(a.years, b.years) &&
    a.technology == b.technology;

int activeWallFilterCount(WallQuery q) =>
    (q.watched != WatchFilter.all ? 1 : 0) +
    (q.genreId != null ? 1 : 0) +
    (q.years != null ? 1 : 0) +
    (q.technology != null ? 1 : 0);

bool hasActiveWallFilters(WallQuery q) => activeWallFilterCount(q) > 0;

String wallSortLabel(WallSort sort) => switch (sort) {
  WallSort.added => '最近添加',
  WallSort.title => '名称',
  WallSort.year => '年份',
  WallSort.score => '评分',
  WallSort.random => '随机',
};

String watchFilterLabel(WatchFilter filter) => switch (filter) {
  WatchFilter.all => '全部',
  WatchFilter.unplayed => '未看',
  WatchFilter.played => '已看',
  WatchFilter.favorite => '收藏',
};

String techFilterLabel(TechFilter filter) => switch (filter) {
  TechFilter.uhd4k => '4K',
  TechFilter.dolbyVision => '杜比视界',
  TechFilter.hdr => 'HDR',
  TechFilter.surround51 => '5.1',
};

String yearRangeLabel(YearRange r) {
  if (r.from != null && r.to != null) {
    return r.from == r.to ? '${r.from}' : '${r.from}–${r.to}';
  }
  if (r.from != null) return '${r.from} 以后';
  return r.to != null ? '${r.to} 以前' : '全部';
}

/// Parsed result of a spoken or typed wall filter utterance.
class WallVoiceFilterResult {
  const WallVoiceFilterResult({
    this.sort,
    this.watched,
    this.genreId,
    this.years,
    this.technology,
    this.matchedLabels = const [],
    this.fallbackKeyword,
  });
  final WallSort? sort;
  final WatchFilter? watched;
  final String? genreId, fallbackKeyword;
  final YearRange? years;
  final TechFilter? technology;
  final List<String> matchedLabels;
  bool get hasStructuredFilter =>
      sort != null ||
      watched != null ||
      genreId != null ||
      years != null ||
      technology != null;

  WallQuery applyTo(WallQuery query) => (
    scope: query.scope,
    sort: sort ?? query.sort,
    sortOrder: sort != null ? null : query.sortOrder,
    watched: watched ?? query.watched,
    genreId: genreId ?? query.genreId,
    years: years ?? query.years,
    technology: technology ?? query.technology,
  );
}

/// Parses spoken filter expressions such as 「2020 年以后的科幻片」「4K 杜比视界 未看」
/// into structured [WallQuery] conditions, or falls back to a search keyword.
WallVoiceFilterResult parseVoiceWallFilter(String rawText, WallFacets facets) {
  final text = rawText.trim();
  if (text.isEmpty) return const WallVoiceFilterResult();
  final low = text.toLowerCase(), matched = <String>[];

  YearRange? years;
  final rangeM = RegExp(
    r'(19\d{2}|20\d{2})\s*年?\s*(?:到|至|-|~|—)\s*(19\d{2}|20\d{2})\s*年?',
  ).firstMatch(text);
  final afterM = RegExp(r'(19\d{2}|20\d{2})\s*年?\s*(?:以后|之后|以来|后|起|\+)')
      .firstMatch(text);
  final beforeM = RegExp(r'(19\d{2}|20\d{2})\s*年?\s*(?:以前|之前|前)')
      .firstMatch(text);
  final decadeM = RegExp(r'(?:19|20)?(80|90|00|10|20)\s*年代').firstMatch(text);
  final singleM = RegExp(r'(19\d{2}|20\d{2})\s*年?').firstMatch(text);
  if (rangeM != null) {
    final a = int.parse(rangeM.group(1)!), b = int.parse(rangeM.group(2)!);
    years = YearRange(from: a <= b ? a : b, to: a <= b ? b : a);
  } else if (afterM != null) {
    years = YearRange(from: int.parse(afterM.group(1)!));
  } else if (beforeM != null) {
    years = YearRange(to: int.parse(beforeM.group(1)!));
  } else if (decadeM != null) {
    final d = int.parse(decadeM.group(1)!),
        base = d >= 50 ? 1900 + d : 2000 + d;
    years = YearRange(from: base, to: base + 9);
  } else if (singleM != null) {
    final y = int.parse(singleM.group(1)!);
    years = YearRange(from: y, to: y);
  }
  if (years != null) matched.add(yearRangeLabel(years));

  TechFilter? tech;
  if (RegExp(r'杜比视界|杜比|dolby|\bdv\b').hasMatch(low)) {
    tech = TechFilter.dolbyVision;
  } else if (RegExp(r'hdr10\+?|hdr|hlg').hasMatch(low)) {
    tech = TechFilter.hdr;
  } else if (RegExp(r'4k|2160p?|超清|uhd').hasMatch(low)) {
    tech = TechFilter.uhd4k;
  } else if (RegExp(r'5\.1|环绕|全景声|atmos').hasMatch(low)) {
    tech = TechFilter.surround51;
  }
  if (tech != null) matched.add(techFilterLabel(tech));

  WatchFilter? watched;
  if (RegExp(r'未看|没看过|没看|unplayed').hasMatch(low)) {
    watched = WatchFilter.unplayed;
  } else if (RegExp(r'已看|看过|played').hasMatch(low)) {
    watched = WatchFilter.played;
  } else if (RegExp(r'收藏|喜欢|favorite').hasMatch(low)) {
    watched = WatchFilter.favorite;
  }
  if (watched != null) matched.add(watchFilterLabel(watched));

  WallSort? sort;
  if (RegExp(r'高分|评分|好评').hasMatch(low)) {
    sort = WallSort.score;
  } else if (RegExp(r'最新|最近添加|新片').hasMatch(low)) {
    sort = WallSort.added;
  } else if (RegExp(r'随机|随便').hasMatch(low)) {
    sort = WallSort.random;
  } else if (RegExp(r'按年份|年份排').hasMatch(low)) {
    sort = WallSort.year;
  } else if (RegExp(r'按名称|拼音|字母').hasMatch(low)) {
    sort = WallSort.title;
  }
  if (sort != null) matched.add(wallSortLabel(sort));

  String? genreId;
  final sortedGenres = [...facets.genres]
    ..sort((a, b) => b.label.length.compareTo(a.label.length));
  for (final g in sortedGenres) {
    final lbl = g.label.trim();
    if (lbl.isNotEmpty && low.contains(lbl.toLowerCase())) {
      genreId = g.value;
      matched.add(lbl);
      break;
    }
  }
  final hasStructured =
      sort != null ||
      watched != null ||
      genreId != null ||
      years != null ||
      tech != null;
  return WallVoiceFilterResult(
    sort: sort,
    watched: watched,
    genreId: genreId,
    years: years,
    technology: tech,
    matchedLabels: List.unmodifiable(matched),
    fallbackKeyword: hasStructured ? null : text,
  );
}
