import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/person/person_logic.dart';

class Prefs implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

PersonWork work(
  String title,
  int year,
  double score,
  PersonWorkRole role, [
  MediaKind kind = MediaKind.movie,
]) => PersonWork(
  card: MediaCard(
    id: title,
    title: title,
    kind: kind,
    year: year,
    score: score,
  ),
  role: role,
);

class Data implements EmbyViewData {
  final pending = <Completer<PersonDetail>>[];
  @override
  Future<PersonDetail> person(
    String id, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) {
    final c = Completer<PersonDetail>();
    pending.add(c);
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Data data;
  late PersonLogic logic;
  setUp(() {
    data = Data();
    logic = PersonLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
      ),
      personId: 'p',
    );
  });
  tearDown(() => logic.dispose());
  test('C4.1.3 grouping, filtering and Mac sorting', () async {
    final f = logic.load();
    data.pending.single.complete(
      PersonDetail(
        id: 'p',
        name: 'P',
        works: [
          work('B', 2020, 9, PersonWorkRole.actor),
          work('A', 2020, 8, PersonWorkRole.actor),
          work('C', 2022, 7, PersonWorkRole.director, MediaKind.series),
        ],
      ),
    );
    await f;
    expect(logic.state.works.map((w) => w.card.title), ['C', 'A', 'B']);
    expect(logic.state.groups.map((g) => g.id), [
      'role_actor',
      'role_director',
    ]);
    logic.setSort(PersonSort.score);
    expect(logic.state.works.first.card.title, 'B');
    logic.setFilter('tv');
    expect(logic.state.works.single.card.title, 'C');
  });
  test('C4.1.4 ignores old person result', () async {
    final a = logic.load();
    final b = logic.load();
    data.pending[1].complete(const PersonDetail(id: 'p', name: 'new'));
    await b;
    data.pending[0].complete(const PersonDetail(id: 'p', name: 'old'));
    await a;
    expect(logic.state.person!.name, 'new');
  });
  test('C4.1.3 groups mixed media by type when role is shared', () async {
    final f = logic.load();
    data.pending.single.complete(
      PersonDetail(
        id: 'p',
        name: 'P',
        works: [
          work('film', 2020, 1, PersonWorkRole.actor),
          work('series', 2021, 2, PersonWorkRole.actor, MediaKind.series),
        ],
      ),
    );
    await f;
    expect(logic.state.groups.map((g) => g.id), ['kind_movie', 'kind_series']);
  });
}
