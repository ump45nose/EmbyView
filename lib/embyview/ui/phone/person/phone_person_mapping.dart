import 'dart:math' as math;

import '../../../contracts/common.dart';
import '../../../contracts/media.dart';
import '../../../logic/person/person_name.dart';
import 'phone_person_page.dart';

String _roleChipLabel(PersonWorkRole role) => switch (role) {
  PersonWorkRole.actor => '演员',
  PersonWorkRole.director => '导演',
  PersonWorkRole.writer => '编剧',
  PersonWorkRole.producer => '制片',
};

/// Pure mapping from shared person data/status fields to [PhonePersonState].
PhonePersonState mapPhonePersonState({
  required PersonDetail? person,
  required bool loading,
  required Object? error,
  required String filter,
  required bool sortByScore,
  required List<PersonWork> filteredWorks,
  String? fallbackName,
  int downloadBadge = 0,
  double devicePixelRatio = 2.0,
  bool favorite = false,
  String? actionError,
}) {
  if (loading && person == null) {
    return PhonePersonState(
      loading: true,
      name: fallbackName ?? '',
      downloadBadge: downloadBadge,
    );
  }
  if (error != null && person == null) {
    return PhonePersonState(
      errorTitle: '人物信息没加载出来',
      errorDetails: error is EmbyViewFailure ? error.reason : '$error',
      downloadBadge: downloadBadge,
    );
  }
  if (person == null) {
    return PhonePersonState(
      errorTitle: '人物信息没加载出来',
      errorDetails: '未找到人物信息',
      downloadBadge: downloadBadge,
    );
  }

  final portraitWidth = math.max(180, (120 * devicePixelRatio).round());
  final portrait = person.portrait?.imageForWidth(portraitWidth);

  final metaParts = <String>[];
  final identity = personIdentityLabel(person).trim();
  if (identity.isNotEmpty) {
    metaParts.add(identity);
  }
  final birthYear = person.birthDateUtc?.year;
  if (birthYear != null && birthYear > 0) {
    metaParts.add('$birthYear');
  }
  final birthPlace = person.birthPlace?.trim() ?? '';
  if (birthPlace.isNotEmpty) {
    metaParts.add(birthPlace);
  }

  final allWorks = person.works;
  final roleChips = <PhonePersonRoleChip>[];
  String? singleWorkHint;

  if (allWorks.length == 1) {
    roleChips.add(
      const PhonePersonRoleChip(
        id: 'all',
        label: '库里',
        count: '1',
        selected: true,
      ),
    );
    singleWorkHint = '库里只有这一部';
  } else if (allWorks.length > 1) {
    final roles = personWorkFilterKinds(allWorks);
    roleChips.add(
      PhonePersonRoleChip(
        id: 'all',
        label: '全部',
        count: '${allWorks.length}',
        selected: filter == 'all',
      ),
    );
    if (roles.length > 1) {
      for (final role in roles) {
        final count = allWorks.where((w) => w.hasRole(role)).length;
        roleChips.add(
          PhonePersonRoleChip(
            id: role.name,
            label: _roleChipLabel(role),
            count: '$count',
            selected: filter == role.name,
          ),
        );
      }
    } else {
      final seriesCount =
          allWorks.where((w) => w.card.kind == MediaKind.series).length;
      if (seriesCount > 0 && seriesCount < allWorks.length) {
        roleChips.add(
          PhonePersonRoleChip(
            id: 'tv',
            label: '剧集',
            count: '$seriesCount',
            selected: filter == 'tv',
          ),
        );
      }
    }
  }

  final works = [for (final w in filteredWorks) w.card];

  return PhonePersonState(
    name: personNameLines(
      person.name.isNotEmpty ? person.name : (fallbackName ?? ''),
    ).join('\n'),
    metaLine: metaParts.join(' · '),
    portrait: portrait,
    roleChips: roleChips,
    sortLabel: allWorks.length > 1 ? (sortByScore ? '按评分' : '按年份') : null,
    works: works,
    singleWorkHint: singleWorkHint,
    downloadBadge: downloadBadge,
    favorite: favorite,
    favoriteKnown: person.favorite != null,
    actionError: actionError,
  );
}
