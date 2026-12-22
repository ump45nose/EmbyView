import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../kit/phone_widgets.dart';
import 'phone_collection_page.dart';

String _formatScore(double s) =>
    s == s.roundToDouble() ? s.toInt().toString() : s.toStringAsFixed(1);

int _minutes(Duration d) => math.max(1, (d.inSeconds / 60).round());

String _formatMinutes(Duration d) => '${_minutes(d)} 分钟';

String _formatTotal(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '共 $m 分';
  return m == 0 ? '共 $h 小时' : '共 $h 小时 $m 分';
}

/// Pure mapping from shared collection data/status fields to [PhoneCollectionState].
PhoneCollectionState mapPhoneCollectionState({
  required CollectionDetail? detail,
  required bool loading,
  required Object? error,
  required CollectionNextTarget? next,
  required bool saving,
  String? actionError,
  int downloadBadge = 0,
  double devicePixelRatio = 2.0,
}) {
  if (loading && detail == null) {
    return PhoneCollectionState(
      loading: true,
      downloadBadge: downloadBadge,
    );
  }
  if (error != null && detail == null) {
    return PhoneCollectionState(
      errorTitle: '合集没加载出来',
      errorDetails: error is EmbyViewFailure ? error.reason : '$error',
      downloadBadge: downloadBadge,
    );
  }
  if (detail == null) {
    return PhoneCollectionState(
      errorTitle: '合集没加载出来',
      errorDetails: '未找到合集信息',
      downloadBadge: downloadBadge,
    );
  }

  final items = detail.items;
  final backdropWidth = math.max(390, (390 * devicePixelRatio).round());
  final logoWidth = math.max(240, (240 * devicePixelRatio).round());
  final thumbWidth = math.max(320, (320 * devicePixelRatio).round());

  final card = detail.card;
  final fallbackBackdrop = items.isEmpty
      ? null
      : resolvePhoneHeroPoster(items.first.card, physicalWidth: backdropWidth);
  final backdrop =
      resolvePhoneHeroPoster(card, physicalWidth: backdropWidth) ??
      fallbackBackdrop;
  final logo = card.art.logo?.imageForWidth(logoWidth);

  final years = [
    for (final item in items)
      if (item.card.year != null && item.card.year! > 0) item.card.year!,
  ]..sort();
  final doneCount = items.where((item) => item.isDone).length;
  final allPlayed = items.isNotEmpty && doneCount == items.length;

  final durations = [
    for (final item in items)
      if ((item.card.duration ?? Duration.zero) > Duration.zero)
        item.card.duration!,
  ];
  // Summed from the rounded per-film minutes, so it matches the list below.
  // A series only reports one episode's length and some films report none; any
  // of those would make the total too short, so it is left out instead.
  final totalKnown = durations.length == items.length &&
      items.every(
        (item) =>
            item.card.kind == MediaKind.movie ||
            item.card.kind == MediaKind.episode,
      );
  final totalMinutes = totalKnown
      ? durations.fold<int>(0, (sum, d) => sum + _minutes(d))
      : 0;
  final scores = [
    for (final item in items)
      if (item.card.score != null && item.card.score! > 0) item.card.score!,
  ];

  final entries = <PhoneCollectionEntry>[
    for (final item in items)
      PhoneCollectionEntry(
        card: item.card,
        displayTitle: item.card.title,
        metaLine: [
          if (item.card.year != null && item.card.year! > 0)
            '${item.card.year}',
          if (item.card.duration != null && item.card.duration! > Duration.zero)
            _formatMinutes(item.card.duration!),
          if (item.card.score != null && item.card.score! > 0)
            '★ ${_formatScore(item.card.score!)}',
        ].join(' · '),
        played: item.isDone,
        progress: item.isInProgress ? item.resumeFraction : null,
        overview: item.card.overview?.trim() ?? '',
        thumbImage: resolveArtworkImage(
          item.card.art.landscape,
          physicalWidth: thumbWidth,
        ),
      ),
  ];

  return PhoneCollectionState(
    title: detail.displayName,
    score: scores.isEmpty
        ? null
        : (scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(1),
    metaItems: [
      if (years.isNotEmpty)
        years.first == years.last
            ? '${years.first}'
            : '${years.first}–${years.last}',
      if (totalMinutes > 0) _formatTotal(totalMinutes),
    ],
    overview: card.overview?.trim() ?? '',
    backdrop: backdrop,
    logo: logo,
    entries: entries,
    nextActionLabel: next?.buttonLabel,
    allPlayedLabel: items.isEmpty
        ? null
        : (allPlayed ? '取消全部已看' : '全部已看'),
    allPlayed: allPlayed,
    saving: saving,
    actionError: actionError,
    downloadBadge: downloadBadge,
  );
}
