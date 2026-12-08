import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/search/search_logic.dart';

class Prefs implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const film = MediaCard(id: 'film', title: 'Film', kind: MediaKind.movie);
const series = MediaCard(id: 'series', title: 'Series', kind: MediaKind.series);

class Data implements EmbyViewData {
  final calls = <String>[];
  final records = <String>[];
  final pending = <Completer<SearchResults>>[];
  List<PersonCredit> credits = [];
  final peopleCalls = <String>[];
  Completer<List<PersonCredit>>? peopleGate;
  Completer<MediaDetail>? detailGate;
  MediaDetail detailValue = const MediaDetail(
    card: series,
    playTarget: PlayTarget(itemId: 'episode'),
  );
  final genreCalls = <String?>[];
  Completer<List<SearchGenreTile>>? genreGate;
  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async =>
      const SearchLanding(
        recentTerms: ['recent'],
        shelves: [
          HomeShelf(id: 'recommended', title: 'Recommended', items: [film]),
        ],
      );
  @override
  Future<List<SearchGenreTile>> searchGenres({String? zoneId}) async {
    genreCalls.add(zoneId);
    return genreGate?.future ??
        const [
          SearchGenreTile(
            name: '科幻',
            count: 5,
            query: (
              scope: WallScope.genre('scifi', name: '科幻'),
              sort: WallSort.title,
              sortOrder: null,
              watched: WatchFilter.all,
              genreId: null,
              years: null,
              technology: null,
            ),
          ),
        ];
  }

  @override
  Future<void> recordSearchTerm(String text) async {
    records.add(text);
  }

  @override
  Future<SearchResults> search(
    String text, {
    String? zoneId,
    int offset = 0,
    int limit = 20,
  }) {
    calls.add('$text:$offset:$limit');
    final c = Completer<SearchResults>();
    pending.add(c);
    return c.future;
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    peopleCalls.add(itemId);
    return peopleGate == null ? credits : peopleGate!.future;
  }

  @override
  Future<MediaDetail> detail(String itemId) async =>
      detailGate == null ? detailValue : detailGate!.future;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

SearchGroup group(
  String id,
  List<MediaCard> items, {
  int total = 2,
  int? next = 1,
}) => SearchGroup(
  libraryId: id,
  name: id,
  items: items,
  total: total,
  nextOffset: next,
);
void main() {
  late Data data;
  late SearchLogic logic;
  setUp(() {
    data = Data();
    logic = SearchLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
      ),
    );
  });
  tearDown(() => logic.dispose());
  test('C4.2.1 landing loads recent terms and recommendations', () async {
    await logic.loadLanding();
    expect(logic.state.landing!.recentTerms, ['recent']);
    expect(logic.state.landing!.shelves.single.items.single.id, 'film');
    expect(logic.state.landing!.genres, isEmpty);
    expect(data.genreCalls, isEmpty);
    expect(
      () => logic.state.landing!.shelves.single.items.clear(),
      throwsUnsupportedError,
    );
    expect(logic.state.loadingLanding, false);
  });

  SearchLogic phoneLogic() {
    final phone = SearchLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
      ),
      includeGenres: true,
      zoneId: 'movies',
    );
    addTearDown(phone.dispose);
    return phone;
  }

  test(
    'W7.5 phone publishes landing before pending genres, then merges genres',
    () async {
      final phone = phoneLogic();
      data.genreGate = Completer<List<SearchGenreTile>>();
      await phone.loadLanding();
      expect(data.genreCalls, ['movies']);
      expect(phone.state.loadingLanding, false);
      final before = phone.state.landing!;
      expect(before.recentTerms, ['recent']);
      expect(before.shelves.single.items.single.id, 'film');
      expect(before.genres, isEmpty);
      final gate = data.genreGate!;
      data.genreGate = null;
      gate.complete(await data.searchGenres());
      await Future<void>.delayed(Duration.zero);
      expect(phone.state.landing!.recentTerms, same(before.recentTerms));
      expect(phone.state.landing!.shelves, same(before.shelves));
      final genre = phone.state.landing!.genres.single;
      expect(genre.name, '科幻');
      expect(genre.count, 5);
      expect((genre.query.scope as GenreWallScope).genreId, 'scifi');
      expect(() => phone.state.landing!.genres.clear(), throwsUnsupportedError);
      expect(phone.state.landingError, isNull);
    },
  );

  test(
    'W7.5 genre timeout and failure leave published landing intact',
    () async {
      final phone = phoneLogic();
      for (final error in [TimeoutException('slow'), StateError('failed')]) {
        final gate = data.genreGate = Completer<List<SearchGenreTile>>();
        await phone.loadLanding();
        final before = phone.state.landing!;
        gate.completeError(error);
        await Future<void>.delayed(Duration.zero);
        expect(phone.state.landing, same(before));
        expect(before.genres, isEmpty);
        expect(phone.state.loadingLanding, false);
        expect(phone.state.landingError, isNull);
      }
    },
  );

  test('W7.5 stale genre response cannot replace newer landing', () async {
    final phone = phoneLogic();
    final old = data.genreGate = Completer<List<SearchGenreTile>>();
    await phone.loadLanding();
    final latest = data.genreGate = Completer<List<SearchGenreTile>>();
    await phone.loadLanding();
    final before = phone.state.landing;
    data.genreGate = null;
    old.complete(await data.searchGenres());
    await Future<void>.delayed(Duration.zero);
    expect(phone.state.landing, same(before));
    latest.complete([]);
    await Future<void>.delayed(Duration.zero);
    expect(phone.state.landing, same(before));
  });
  test('C4.2.2 stale search ignored and pages deduplicated', () async {
    final a = logic.submit('a');
    final b = logic.submit('b');
    data.pending[1].complete(
      SearchResults(
        groups: [
          group('films', [film]),
        ],
        nextOffset: 1,
      ),
    );
    await b;
    data.pending[0].complete(const SearchResults());
    await a;
    expect(logic.state.resultQuery, 'b');
    final more = logic.loadMore(1);
    const second = MediaCard(
      id: 'second',
      title: 'Second',
      kind: MediaKind.movie,
    );
    data.pending[2].complete(
      SearchResults(
        groups: [
          group('films', [film, second], next: null),
        ],
      ),
    );
    await more;
    expect(logic.state.results!.groups.single.items.map((c) => c.id), [
      'film',
      'second',
    ]);
    expect(data.calls, ['a:0:20', 'b:0:20', 'b:1:20']);
  });
  test('C4.2.3 people groups and fallback deduplicate by id', () async {
    const p = MediaCard(id: 'p', title: 'Person', kind: MediaKind.movie);
    final first = logic.submit('person');
    data.pending.last.complete(
      SearchResults(
        groups: [
          group('people', [p, p]),
        ],
      ),
    );
    await first;
    expect(logic.state.people.map((p) => p.id), ['p']);
    data.credits = [
      const PersonCredit(id: 'x', name: 'Person X', role: 'actor'),
      const PersonCredit(id: 'x', name: 'Person X', role: 'actor'),
    ];
    final second = logic.submit('person');
    data.pending.last.complete(const SearchResults(bestMatch: film));
    await second;
    await Future<void>.delayed(Duration.zero);
    expect(logic.state.people.map((p) => p.id), ['x']);
  });
  test(
    'C4.2.4 best match series resolves episode and movies play directly',
    () async {
      await logic.prepareBestMatch(series);
      expect(logic.state.playTarget!.itemId, 'episode');
      await logic.prepareBestMatch(film);
      expect(logic.state.playTarget!.itemId, 'film');
      data.detailValue = const MediaDetail(card: series);
      await logic.prepareBestMatch(series);
      expect(logic.state.playError, '没有可播放的分集。');
    },
  );
  testWidgets(
    'C4.2.5 composing cancels debounce and history, commit schedules both',
    (tester) async {
      logic.updateInput('a');
      await tester.pump(const Duration(milliseconds: 100));
      logic.updateInput('ab', composing: true);
      await tester.pump(const Duration(seconds: 2));
      expect(data.calls, isEmpty);
      expect(data.records, isEmpty);
      logic.updateInput('ab');
      await tester.pump(const Duration(milliseconds: 180));
      expect(data.calls, ['ab:0:20']);
      data.pending.last.complete(const SearchResults());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1320));
      expect(data.records, ['ab']);
    },
  );
  test('dispose drops pending search notification', () async {
    final other = SearchLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
      ),
    );
    final future = other.submit('x');
    var notifications = 0;
    other.addListener(() => notifications++);
    other.dispose();
    data.pending.last.complete(const SearchResults());
    await future;
    expect(notifications, 0);
  });
  test(
    'results appear before gated credits and paging never refetches people',
    () async {
      data.peopleGate = Completer<List<PersonCredit>>();
      final search = logic.submit('q');
      data.pending.last.complete(
        SearchResults(
          bestMatch: film,
          groups: [
            group('films', [film]),
          ],
          nextOffset: 1,
        ),
      );
      await search;
      expect(logic.state.results!.bestMatch!.id, 'film');
      expect(logic.state.searching, false);
      expect(logic.state.people, isEmpty);
      expect(data.peopleCalls, ['film']);
      final more = logic.loadMore(1);
      data.pending.last.complete(
        SearchResults(
          groups: [
            group('films', [series]),
          ],
        ),
      );
      await more;
      expect(data.peopleCalls, ['film']);
      data.peopleGate!.complete([
        const PersonCredit(id: 'p', name: 'P', role: 'actor'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(logic.state.people.single.id, 'p');
      expect(logic.state.searching, false);
      expect(logic.state.results!.groups.single.items.length, 2);
    },
  );
  test('old background credits are discarded', () async {
    data.peopleGate = Completer<List<PersonCredit>>();
    final first = logic.submit('old');
    data.pending.last.complete(const SearchResults(bestMatch: film));
    await first;
    final second = logic.submit('new');
    data.pending.last.complete(const SearchResults());
    await second;
    data.peopleGate!.complete([
      const PersonCredit(id: 'old', name: 'Old', role: 'actor'),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(logic.state.people, isEmpty);
  });
  test(
    'composing can prepare and consume playback exactly once without history',
    () async {
      logic.updateInput('p', composing: true);
      final seen = <String?>[];
      logic.addListener(() => seen.add(logic.state.playTarget?.itemId));
      await logic.prepareBestMatch(film);
      expect(seen.where((id) => id == 'film').length, 1);
      expect(logic.takePlayTarget()!.itemId, 'film');
      expect(logic.takePlayTarget(), isNull);
      expect(seen.last, isNull);
      expect(data.records, isEmpty);
    },
  );
  testWidgets(
    'immediate initial search records after delay; retry does not record',
    (tester) async {
      final initial = logic.searchNow('hello', recordHistory: true);
      expect(data.calls, ['hello:0:20']);
      data.pending.last.complete(const SearchResults());
      await initial;
      await tester.pump(const Duration(milliseconds: 1499));
      expect(data.records, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(data.records, ['hello']);
      final retry = logic.searchNow('hello');
      expect(data.calls.length, 2);
      data.pending.last.complete(const SearchResults());
      await retry;
      await tester.pump(const Duration(seconds: 2));
      expect(data.records, ['hello']);
    },
  );
  testWidgets(
    'typing during first pending search retains searching until new result',
    (tester) async {
      logic.updateInput('a');
      await tester.pump(const Duration(milliseconds: 180));
      expect(logic.state.searching, true);
      logic.updateInput('ab');
      expect(logic.state.searching, true);
      data.pending.first.complete(const SearchResults(bestMatch: film));
      await tester.pump();
      expect(logic.state.results, isNull);
      await tester.pump(const Duration(milliseconds: 180));
      data.pending.last.complete(const SearchResults());
      await tester.pump();
      expect(logic.state.searching, false);
      await tester.pump(const Duration(seconds: 2));
    },
  );
  testWidgets('retry after failure preserves the original history deadline', (
    tester,
  ) async {
    logic.updateInput('abc');
    await tester.pump(const Duration(milliseconds: 180));
    data.pending.single.completeError(Exception('offline'));
    await tester.pump();
    expect(logic.state.searchError, '搜索失败，请重试。');
    await tester.pump(const Duration(milliseconds: 620));
    final retry = logic.searchNow('abc');
    expect(data.calls, ['abc:0:20', 'abc:0:20']);
    data.pending.last.complete(const SearchResults());
    await retry;
    await tester.pump(const Duration(milliseconds: 699));
    expect(data.records, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(data.records, ['abc']);
  });
  testWidgets(
    'retry during composition searches without changing input or recording',
    (tester) async {
      logic.updateInput('abc');
      await tester.pump(const Duration(milliseconds: 180));
      data.pending.single.completeError(Exception('offline'));
      await tester.pump();
      logic.updateInput('拼音', composing: true);
      final retry = logic.searchNow('abc');
      expect(data.calls, ['abc:0:20', 'abc:0:20']);
      expect(logic.state.query, '拼音');
      expect(logic.state.composing, true);
      data.pending.last.complete(const SearchResults());
      await retry;
      expect(logic.state.resultQuery, 'abc');
      await tester.pump(const Duration(seconds: 2));
      expect(data.records, isEmpty);
    },
  );
  test('supplementPeople: false skips background people fetches', () async {
    final macLogic = SearchLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
      ),
      supplementPeople: false,
    );
    addTearDown(macLogic.dispose);
    await macLogic.loadLanding();
    expect(data.genreCalls, isEmpty);
    data.credits = [const PersonCredit(id: 'p1', name: 'Actor', role: 'actor')];
    final search = macLogic.submit('q');
    data.pending.last.complete(const SearchResults(bestMatch: film));
    await search;
    await Future<void>.delayed(Duration.zero);
    expect(data.peopleCalls, isEmpty);
    expect(macLogic.state.people, isEmpty);
  });
  testWidgets(
    'recordOnPause: false skips pause history while submit still records once',
    (tester) async {
      final tvLogic = SearchLogic(
        services: EmbyViewServices(
          preferences: Prefs(),
          accounts: Accounts(),
          data: data,
        ),
        recordOnPause: false,
      );
      addTearDown(tvLogic.dispose);
      await tvLogic.loadLanding();
      expect(data.genreCalls, isEmpty);
      tvLogic.updateInput('i');
      await tester.pump(const Duration(milliseconds: 180));
      data.pending.last.complete(const SearchResults());
      await tester.pump(const Duration(seconds: 2));
      expect(data.records, isEmpty);

      final submitted = tvLogic.submit('inception');
      data.pending.last.complete(const SearchResults());
      await submitted;
      await tester.pump(const Duration(seconds: 2));
      expect(data.records, ['inception']);
    },
  );
  test('cancelPlay invalidates in-flight prepareBestMatch and suppresses late error or target', () async {
    final gate = Completer<MediaDetail>();
    data.detailGate = gate;
    final pendingPlay = logic.prepareBestMatch(series);
    expect(logic.state.playingCardId, 'series');

    logic.cancelPlay();
    expect(logic.state.playingCardId, isNull);
    expect(logic.state.playTarget, isNull);
    expect(logic.state.playError, isNull);

    gate.completeError(const EmbyViewFailure('网络失败'));
    await pendingPlay;
    expect(logic.state.playingCardId, isNull);
    expect(logic.state.playTarget, isNull);
    expect(logic.state.playError, isNull);
  });
}
