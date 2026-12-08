import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../kit/phone_widgets.dart';
import 'phone_collection_page.dart';

String _formatScore(double s) =>
    s == s.roundToDouble() ? s.toInt().toString() : s.toStringAsFixed(1);

String _formatMinutes(Duration d) =>
    '${math.max(1, (d.inSeconds / 60).round())} 分钟';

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
  final posterWidth = math.max(96, (64 * devicePixelRatio).round());

  final card = detail.card;
  final fallbackBackdrop = items.isEmpty
      ? null
      : (items.first.card.art.backdrops.isNotEmpty
            ? items.first.card.art.backdrops.first.imageForWidth(backdropWidth)
            : resolveArtworkImage(
                items.first.card.art.landscape,
                physicalWidth: backdropWidth,
              ));
  final backdrop = card.art.backdrops.isNotEmpty
      ? card.art.backdrops.first.imageForWidth(backdropWidth)
      : resolveArtworkImage(card.art.stage, physicalWidth: backdropWidth) ??
            resolveArtworkImage(card.art.landscape, physicalWidth: backdropWidth) ??
            fallbackBackdrop;
  final logo = card.art.logo?.imageForWidth(logoWidth);

  final years = [
    for (final item in items)
      if (item.card.year != null && item.card.year! > 0) item.card.year!,
  ]..sort();
  final doneCount = items.where((item) => item.isDone).length;
  final allPlayed = items.isNotEmpty && doneCount == items.length;

  final metaParts = <String>['${items.length} 部'];
  if (years.isNotEmpty) {
    metaParts.add(
      years.first == years.last
          ? '${years.first}'
          : '${years.first} – ${years.last}',
    );
  }
  if (doneCount > 0) {
    metaParts.add('已看 $doneCount');
  }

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
        posterImage: resolveArtworkImage(
          item.card.art.poster,
          physicalWidth: posterWidth,
        ),
      ),
  ];

  return PhoneCollectionState(
    title: detail.displayName,
    metaLine: metaParts.join(' · '),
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
