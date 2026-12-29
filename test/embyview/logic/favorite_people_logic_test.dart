import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/person/person_logic.dart';
import 'package:moonfin/embyview/logic/person/person_name.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';

import '../phone/shared_test_helpers.dart';

PersonCredit person(String id) => PersonCredit(id: id, name: id, role: '');

WallQuery favorites({
  WallSort sort = WallSort.title,
  WatchFilter watched = WatchFilter.all,
}) => (
  scope: const WallScope.favorites(),
  sort: sort,
  sortOrder: null,
  watched: watched,
  genreId: null,
  years: null,
  technology: null,
);

class _Listing implements WallListing {
  @override
  final info = const WallInfo(total: 0);
  @override
  Future<Page<MediaCard>> page({
    required int offset,
    required int limit,
  }) async => const Page(items: [], total: 0);
}

class _WallData extends FakeData implements FavoritePeopleSource {
  final requests = <Completer<List<PersonCredit>>>[];
  bool failWall = false;

  @override
  Future<List<PersonCredit>> favoritePeople() {
    final c = Completer<List<PersonCredit>>();
    requests.add(c);
    return c.future;
  }

  @override
  Future<WallListing> openWall(WallQuery query) async {
    if (failWall) throw const EmbyViewFailure('断网');
    return _Listing();
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
}

class _PersonData extends FakeData {
  bool? favorite = false;
  Completer<void>? saving;
  final calls = <(String, bool)>[];

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async => PersonDetail(id: personId, name: '诺兰', favorite: favorite);

  @override
  Future<void> setFavorite(String itemId, bool favorite) {
    calls.add((itemId, favorite));
    return (saving = Completer<void>()).future;
  }
}

EmbyViewServices services(EmbyViewData data) => EmbyViewServices(
  preferences: FakePreferences(),
  accounts: FakeAccounts(),
  data: data,
);

void main() {
  test('姓名最多两行，在最后一个间隔号或空格处断开，不丢字', () {
    expect(personNameLines('莱昂纳多·迪卡普里奥'), ['莱昂纳多·', '迪卡普里奥']);
    expect(personNameLines('约瑟夫·高登-莱维特'), ['约瑟夫·', '高登-莱维特']);
    expect(personNameLines('Robert Downey Jr.'), ['Robert Downey', 'Jr.']);
    expect(personNameLines(' 周星驰 '), ['周星驰']);
    expect(personNameLines(''), ['']);
  });

  group('人物页的收藏', () {
    late _PersonData data;
    late PersonLogic logic;
    setUp(() {
      data = _PersonData();
      logic = PersonLogic(services: services(data), personId: 'p1');
    });
    tearDown(() => logic.dispose());

    test('读出已收藏；点一下先变样，保存期间不重复提交', () async {
      data.favorite = true;
      await logic.load();
      expect(logic.state.favorite, isTrue);

      final saving = logic.toggleFavorite();
      expect(logic.state.favorite, isFalse);
      expect(logic.state.savingFavorite, isTrue);
      await logic.toggleFavorite();
      expect(data.calls, [('p1', false)]);

      data.saving!.complete();
      await saving;
      expect(logic.state.favorite, isFalse);
      expect(logic.state.savingFavorite, isFalse);
    });

    test('没读到收藏状态就不能点，免得把已收藏的人说成没收藏', () async {
      data.favorite = null;
      await logic.load();
      expect(logic.state.favoriteKnown, isFalse);
      await logic.toggleFavorite();
      expect(data.calls, isEmpty);
    });

    test('保存失败恢复原状并说明原因，再点一次可以重试', () async {
      await logic.load();
      var saving = logic.toggleFavorite();
      expect(logic.state.favorite, isTrue);
      data.saving!.completeError(const EmbyViewFailure('无法连接媒体服务器，请重试'));
      await saving;
      expect(logic.state.favorite, isFalse);
      expect(logic.state.actionError, '收藏失败：无法连接媒体服务器，请重试');

      saving = logic.toggleFavorite();
      expect(logic.state.actionError, isNull);
      data.saving!.complete();
      await saving;
      expect(logic.state.favorite, isTrue);
    });

    test('保存途中换了人或关掉页面，迟到的结果不影响界面', () async {
      await logic.load();
      final saving = logic.toggleFavorite();
      final late = data.saving!;
      await logic.load();
      late.completeError(const EmbyViewFailure('断网'));
      await saving;
      expect(logic.state.favorite, isFalse);
      expect(logic.state.actionError, isNull);
      expect(logic.state.savingFavorite, isFalse);
    });
  });

  group('收藏页的人物', () {
    late _WallData data;
    late WallLogic logic;
    setUp(() {
      data = _WallData();
      logic = WallLogic(services: services(data), initialQuery: favorites());
    });
    tearDown(() => logic.dispose());

    test('先占位再显示；换排序不重读，加筛选收起，清掉筛选恢复', () async {
      final loading = logic.reload();
      expect(logic.state.showsPeople, isTrue);
      expect(logic.state.peopleLoading, isTrue);
      data.requests.single.complete([person('a'), person('b')]);
      await loading;
      expect(logic.state.people.map((p) => p.id), ['a', 'b']);
      expect(logic.state.peopleLoading, isFalse);

      await logic.selectSort(WallSort.year);
      expect(logic.state.showsPeople, isTrue);
      expect(logic.state.people, hasLength(2));

      await logic.applyQuery(favorites(watched: WatchFilter.unplayed));
      expect(logic.state.showsPeople, isFalse);
      await logic.resetFilters();
      expect(logic.state.showsPeople, isTrue);
      expect(data.requests, hasLength(1));
    });

    test('读取中换排序，结果照样显示', () async {
      final loading = logic.reload();
      final sorted = logic.selectSort(WallSort.year);
      expect(logic.state.peopleLoading, isTrue);
      data.requests.single.complete([person('a')]);
      await Future.wait([loading, sorted]);
      expect(logic.state.people.single.id, 'a');
      expect(logic.state.peopleLoading, isFalse);
    });

    test('一个人都没有就不出现，下次进来也不闪占位', () async {
      final loading = logic.reload();
      data.requests.single.complete(const []);
      await loading;
      expect(logic.state.showsPeople, isFalse);

      final again = WallLogic(
        services: services(data),
        initialQuery: favorites(),
      );
      addTearDown(again.dispose);
      final second = again.reload();
      expect(again.state.showsPeople, isFalse);
      data.requests.last.complete([person('a')]);
      await second;
      expect(again.state.showsPeople, isTrue);
    });

    test('读取失败有提示，只重试人物', () async {
      final loading = logic.reload();
      data.requests.single.completeError(const EmbyViewFailure('断网'));
      await loading;
      expect(logic.state.peopleError?.reason, '断网');
      expect(logic.state.showsPeople, isFalse);
      expect(logic.state.error, isNull);

      final retry = logic.retryPeople();
      expect(logic.state.peopleError, isNull);
      data.requests.last.complete([person('a')]);
      await retry;
      expect(logic.state.people.single.id, 'a');
    });

    test('整页重试时人物也重读', () async {
      data.failWall = true;
      final loading = logic.reload();
      data.requests.single.completeError(const EmbyViewFailure('断网'));
      await loading;
      expect(logic.state.error, isNotNull);

      data.failWall = false;
      final retry = logic.reload();
      expect(logic.state.peopleError, isNull);
      data.requests.last.complete([person('a')]);
      await retry;
      expect(logic.state.showsPeople, isTrue);
    });

    test('返回时悄悄刷新：取消收藏的人消失，刷新失败保留原样；随机排序也刷新', () async {
      final loading = logic.reload();
      data.requests.single.complete([person('a'), person('b')]);
      await loading;

      final failed = logic.refreshPeople();
      expect(logic.state.people, hasLength(2));
      data.requests.last.completeError(const EmbyViewFailure('断网'));
      await failed;
      expect(logic.state.people, hasLength(2));
      expect(logic.state.peopleError, isNull);

      await logic.selectSort(WallSort.random);
      unawaited(logic.refreshQuietly());
      data.requests.last.complete([person('b')]);
      await pumpEventQueue();
      expect(logic.state.people.single.id, 'b');
    });

    test('其他海报墙不读人物', () async {
      final other = WallLogic(
        services: services(data),
        initialQuery: (
          scope: const WallScope.zone('movie'),
          sort: WallSort.title,
          sortOrder: null,
          watched: WatchFilter.all,
          genreId: null,
          years: null,
          technology: null,
        ),
      );
      addTearDown(other.dispose);
      await other.reload();
      await other.refreshPeople();
      expect(data.requests, isEmpty);
      expect(other.state.showsPeople, isFalse);
      expect(other.state.isUnfilteredFavorites, isFalse);
    });
  });
}
