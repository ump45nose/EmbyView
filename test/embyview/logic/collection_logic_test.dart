import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/collection/collection_logic.dart';

class Prefs implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Events implements PlaybackEvents {
  final controller = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => controller.stream;
  final watched = StreamController<WatchedChanged>.broadcast(sync: true);
  final reported = <List<String>>[];
  @override
  Stream<WatchedChanged> get watchedChanged => watched.stream;
  @override
  void reportWatchedChanged(WatchedChanged event) {
    reported.add(event.itemIds);
    watched.add(event);
  }
}

MediaCard card(String id) =>
    MediaCard(id: id, title: id, kind: MediaKind.movie);
CollectionDetail detail([String id = 'a']) => CollectionDetail(
  card: card('collection'),
  rawName: 'collection',
  items: [
    CollectionItem(card: card(id)),
    CollectionItem(card: card('b')),
  ],
);

class Data implements EmbyViewData {
  int calls = 0;
  bool fail = false;
  final changes = <(String, bool)>[];
  final playedItems = <String, bool>{};
  final pending = <Completer<CollectionDetail>>[];
  bool delayed = false;
  @override
  Future<CollectionDetail> collection(String id) {
    calls++;
    if (delayed) {
      final c = Completer<CollectionDetail>();
      pending.add(c);
      return c.future;
    }
    return Future.value(
      CollectionDetail(
        card: card('collection'),
        rawName: 'collection',
        items: [
          for (final id in ['a', 'b'])
            CollectionItem(card: card(id), played: playedItems[id] ?? false),
        ],
      ),
    );
  }

  @override
  Future<void> setPlayed(String id, bool played) async {
    changes.add((id, played));
    if (fail && id == 'b') throw const EmbyViewFailure('离线');
    playedItems[id] = played;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Data data;
  late Events events;
  late CollectionLogic logic;
  setUp(() {
    data = Data();
    events = Events();
    logic = CollectionLogic(
      services: EmbyViewServices(
        preferences: Prefs(),
        accounts: Accounts(),
        data: data,
        playbackEvents: events,
      ),
      collectionId: 'c',
    );
  });
  tearDown(() async {
    logic.dispose();
    await events.controller.close();
  });
  test('C4.1.1 batch failure reloads actual server state', () async {
    await logic.load();
    expect(logic.state.next!.item.card.id, 'a');
    expect(logic.primaryTarget(sequential: true)!.queueItemIds, ['a', 'b']);
    expect(logic.primaryTarget()!.queueItemIds, ['a']);
    expect(logic.queueFrom('b'), ['b']);
    data.fail = true;
    await logic.toggleAllPlayed();
    expect(data.changes, [('a', true), ('b', true)]);
    expect(logic.state.actionError, '全部标为已看失败：离线');
    expect(logic.state.detail!.items.first.isDone, true);
    expect(logic.state.detail!.items.last.isDone, false);
  });
  test('single film resumes only when in progress', () {
    final film = card('a');
    CollectionItem item(
      String targetId,
      Duration position, {
      Duration? startAt,
      Duration? duration,
      bool played = false,
    }) => CollectionItem(
      card: film,
      played: played,
      resume: ResumeCard(
        card: film,
        target: PlayTarget(itemId: targetId, startAt: startAt),
        position: position,
        duration: duration,
      ),
    );
    expect(
      logic.itemTarget(item('a', const Duration(minutes: 5))).startAt,
      const Duration(minutes: 5),
    );
    expect(
      logic
          .itemTarget(
            item(
              'a',
              const Duration(minutes: 5),
              startAt: const Duration(minutes: 3),
            ),
          )
          .startAt,
      const Duration(minutes: 5),
    );
    expect(
      logic.itemTarget(item('b', const Duration(minutes: 5))).startAt,
      const Duration(minutes: 5),
    );
    expect(
      logic
          .itemTarget(item('a', const Duration(minutes: 5), played: true))
          .startAt,
      isNull,
    );
    expect(
      logic
          .itemTarget(
            item(
              'a',
              const Duration(minutes: 86),
              duration: const Duration(minutes: 100),
            ),
          )
          .startAt,
      isNull,
    );
    expect(logic.itemTarget(item('a', Duration.zero)).startAt, isNull);
    expect(logic.itemTarget(CollectionItem(card: film)).startAt, isNull);
  });
  test('C4.1.1 batch marks all and refreshes', () async {
    await logic.load();
    await logic.toggleAllPlayed();
    expect(data.changes, [('a', true), ('b', true)]);
    expect(data.calls, 2);
    expect(logic.state.saving, isFalse);
    expect(events.reported, [
      ['a', 'b'],
    ]);
  });
  test('a partly failed batch reports only the items it wrote', () async {
    await logic.load();
    data.fail = true;
    await logic.toggleAllPlayed();
    expect(events.reported, [
      ['a'],
    ]);
  });
  testWidgets('failure message clears after five seconds', (tester) async {
    await logic.load();
    data.fail = true;
    await logic.toggleAllPlayed();
    expect(logic.state.actionError, isNotNull);
    await tester.pump(const Duration(seconds: 5));
    expect(logic.state.actionError, isNull);
  });
  test('C4.1.2 only relevant playback refreshes', () async {
    await logic.load();
    events.controller.add(const PlaybackEnded([PlayTarget(itemId: 'other')]));
    await Future<void>.delayed(Duration.zero);
    expect(data.calls, 1);
    events.controller.add(const PlaybackEnded([PlayTarget(itemId: 'a')]));
    await Future<void>.delayed(Duration.zero);
    expect(data.calls, 2);
  });
  test('C4.1.4 stale loads discarded', () async {
    data.delayed = true;
    final first = logic.load();
    final second = logic.load();
    data.pending[1].complete(detail('new'));
    await second;
    data.pending[0].complete(detail('old'));
    await first;
    expect(logic.state.detail!.items.first.card.id, 'new');
  });
  test('playback refresh during first load still shows its failure', () async {
    data.delayed = true;
    unawaited(logic.load());
    events.controller.add(const PlaybackEnded([PlayTarget(itemId: 'a')]));
    expect(data.pending, hasLength(2));
    data.pending[1].completeError(const EmbyViewFailure('离线'));
    await Future<void>.delayed(Duration.zero);
    expect(logic.state.loading, isFalse);
    expect(logic.state.error, isNotNull);
  });
}
