import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_titles_logic.dart';
import 'package:moonfin/embyview/logic/shared/deletion_marks.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_download_speed_overlays.dart';
import 'package:moonfin/embyview/ui/wall/ev_pick_list.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';

class _Listing implements WallListing {
  _Listing(this.cards);
  final List<MediaCard> cards;
  @override
  late final info = WallInfo(total: cards.length, letterOffsets: const {});
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final end = math.min(cards.length, offset + limit);
    return Page(items: cards.sublist(offset, end), total: cards.length, nextOffset: end < cards.length ? end : null);
  }
}

class _OrderedListing extends _Listing implements OrderedWallListing {
  _OrderedListing(super.cards);
  @override
  int? indexOf(String itemId) {
    final index = cards.indexWhere((card) => card.id == itemId);
    return index < 0 ? null : index;
  }
}

class _ZoneData extends _Data implements TitleWallSource {
  _ZoneData(super.cards, {this.lookup});
  int lookups = 0;
  final Future<void>? lookup;
  @override
  Future<WallQuery?> titleWallFor(String itemId) async {
    lookups++;
    await lookup;
    return _query;
  }
  @override
  Future<WallListing> openWall(WallQuery query) async => _OrderedListing(cards);
}

class _Data implements EmbyViewData, DeletionQueueSource {
  _Data(this.cards);
  final List<MediaCard> cards;
  final queued = <String>{};

  @override
  Future<WallListing> openWall(WallQuery query) async => _Listing(cards);
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
  @override
  Future<List<ZoneTile>> zones() async => const [];
  @override
  Future<DeletionQueue> deletionQueue() async => (itemIds: {...queued}, seriesIds: const <String>{});
  @override
  Future<DeletionQueue> setQueuedForDeletion(String itemId, bool on) async {
    on ? queued.add(itemId) : queued.remove(itemId);
    return deletionQueue();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements PlaybackSession {
  _Session(PlayTarget target) : snapshot = PlaybackSnapshot(generation: 1, target: target, phase: PlaybackPhase.playing);
  @override
  final PlaybackSnapshot snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => const Stream.empty();
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LiveSession implements PlaybackSession, PlaybackTitleControl {
  _LiveSession(MediaCard card, {List<String> queue = const [], MediaCard? next})
      : snapshot = _of(card, 1, queue: queue, next: next);
  int steps = 0;
  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    steps++;
    if (snapshot.nextEpisode case final card?) show(card);
  }
  final asked = <PlayTarget>[];
  final gone = <String>{};
  (String, List<String>)? queued;
  bool holdTitles = false;
  @override
  Future<void> queueTitles(String itemId, List<String> ids) async => queued = (itemId, ids);
  @override
  Future<void> playTitle(PlayTarget target) async {
    asked.add(target);
    if (gone.contains(target.itemId)) throw const EmbyViewFailure('没有找到影片');
    if (!holdTitles) show(_film(int.parse(target.itemId.substring(1))));
  }

  static PlaybackSnapshot _of(MediaCard card, int generation, {
    bool started = true, List<String> queue = const [], MediaCard? next,
  }) => PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(itemId: card.id, queueItemIds: queue),
    nextEpisode: next,
    item: card,
    phase: PlaybackPhase.playing,
    firstFrameLatency: started ? Duration.zero : null,
    duration: const Duration(hours: 2),
  );
  final changesController = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  @override
  PlaybackSnapshot snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => changesController.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF101014));
  void show(MediaCard card, {bool started = true}) =>
      changesController.add(snapshot = _of(card, snapshot.generation + 1, started: started));
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.isMethod ? Future<void>.value() : super.noSuchMethod(invocation);
}

class _Playback implements EmbyViewPlayback {
  final opened = <PlayTarget>[];
  @override
  PlaybackSession open(PlayTarget target) {
    opened.add(target);
    return _Session(target);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'a', displayName: 'a'),
    profiles: [AccountProfile(id: 'a', displayName: 'a')],
    sessionId: 's',
  );
  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaCard _film(int i, {bool canDelete = true}) => MediaCard(
  id: 'm$i',
  kind: MediaKind.movie,
  title: '影片 $i',
  year: 2000 + i % 25,
  canDelete: canDelete,
  onCloud: i == 1,
  art: CardArtwork(poster: ArtworkPlan(fallbackTitle: '影片 $i')),
);

const _size = Size(1440, 900);
const _query = (
  scope: WallScope.zone('movie'),
  sort: WallSort.title,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

Future<({EvShellController shell, _Data data, _Playback playback})> _pump(
  WidgetTester tester, {
  int total = 300,
  bool canDelete = true,
}) async {
  tester.view
    ..physicalSize = _size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final shell = EvShellController(initial: const EvWallDestination(_query, title: '电影'));
  addTearDown(shell.dispose);
  final data = _Data([for (var i = 0; i < total; i++) _film(i, canDelete: canDelete)]);
  final playback = _Playback();
  final pageBuilder = EvPlayer.pageBuilder;
  EvPlayer.pageBuilder = (_, _, {origin, art}) => const Center(child: Text('player'));
  addTearDown(() => EvPlayer.pageBuilder = pageBuilder);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      pageRouteBuilder: <T>(settings, builder) =>
          PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
      home: EvShell(
        services: EmbyViewServices(
          preferences: _Preferences(),
          accounts: _Accounts(),
          sessionId: 's',
          data: data,
          playback: playback,
        ),
        controller: shell,
        configureWindow: false,
        enableStageMotion: false,
        wallBuilder: (_, query, title) => EvWallPage(initialQuery: query, title: title),
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  return (shell: shell, data: data, playback: playback);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  testWidgets('the shortcut opens the list; Delete marks and moves on; Enter plays the rest in order', (tester) async {
    final app = await _pump(tester);
    expect(app.shell.handleMenuAction(EvMenuAction.pickList), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('ev_pick_list')), findsOneWidget);
    expect(find.byKey(const ValueKey('ev_pick_m0')), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.delete);
    await _press(tester, LogicalKeyboardKey.delete);
    expect(app.data.queued, {'m0', 'm1'});
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.backspace);
    expect(app.data.queued, {'m0'}, reason: 'pressing again takes the mark back and stays');
    // The menu shortcut acts on the list while it is open.
    expect(app.shell.handleMenuAction(EvMenuAction.markForDeletion), isTrue);
    await tester.pump();
    expect(app.data.queued, {'m0', 'm1'});

    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final target = app.playback.opened.single;
    expect(EvPlayerTitles.maybeOf(tester.element(find.text('player', skipOffstage: false))), isNotNull);
    expect(target.itemId, 'm0');
    expect(target.queueItemIds.take(3), ['m0', 'm2', 'm3'], reason: 'marked titles are left out');
    expect(target.queueItemIds, hasLength(20));

    // Back from the player the list is still there, on the same title.
    await tester.pump(const Duration(seconds: 1));
    Navigator.of(tester.element(find.text('player'))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.delete);
    expect(app.data.queued, {'m1'}, reason: 'm0 was chosen and had been marked');
  });

  testWidgets('End jumps through unloaded pages without moving the wall; Esc closes', (tester) async {
    final app = await _pump(tester);
    app.shell.handleMenuAction(EvMenuAction.pickList);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _press(tester, LogicalKeyboardKey.end);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('ev_pick_m299')), findsOneWidget);
    expect(find.byKey(const ValueKey('ev_wall_card_m0')), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(EvPickList), findsNothing);
    expect(app.shell.current, isA<EvWallDestination>());
  });

  testWidgets('without delete permission no delete action is shown and the key does nothing', (tester) async {
    final app = await _pump(tester, canDelete: false);
    app.shell.handleMenuAction(EvMenuAction.pickList);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _press(tester, LogicalKeyboardKey.delete);
    expect(app.data.queued, isEmpty);
    expect(find.byKey(const ValueKey('ev_pick_delete_m0')), findsNothing);
    expect(find.byKey(const ValueKey('ev_card_cloud')), findsOneWidget);
  });

  testWidgets('outside the list the shortcut marks the focused card', (tester) async {
    final app = await _pump(tester);
    final card = find.byKey(const ValueKey('ev_wall_card_m2'));
    final node = Focus.of(tester.element(find.descendant(of: card, matching: find.byType(EvArtwork)).first));
    node.requestFocus();
    await tester.pump();
    expect(app.shell.handleMenuAction(EvMenuAction.markForDeletion), isTrue);
    await tester.pump();
    expect(app.data.queued, {'m2'});
    expect(find.byKey(const ValueKey('ev_card_delete_veil')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the player marks what is playing, not the title before it', (tester) async {
    tester.view
      ..physicalSize = _size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = _Data([_film(0), _film(3)]);
    final session = _LiveSession(_film(0));
    addTearDown(session.changesController.close);
    final shell = EvShellController(initial: const EvHomeDestination());
    addTearDown(shell.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
        home: EvThemeScope(
          themeMode: ThemeMode.cinema,
          child: EvDeletionScope(
            marks: DeletionMarks.of(
              EmbyViewServices(preferences: _Preferences(), accounts: _Accounts(), sessionId: 's', data: data),
            ),
            child: EvPlayerPage(session: session, preferences: () => const LocalPreferences()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(shell.handleMenuAction(EvMenuAction.markForDeletion), isTrue);
    await tester.pump();
    expect(data.queued, {'m0'});
    session.show(_film(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(shell.handleMenuAction(EvMenuAction.markForDeletion), isTrue);
    await tester.pump();
    expect(data.queued, {'m0', 'm3'});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  group('in the player', () {
    Future<({EvShellController shell, _Data data, _LiveSession session, PlayerTitlesLogic titles})> pumpPlayer(
      WidgetTester tester, {
      int playing = 100,
      List<String> queue = const [],
      MediaCard? next,
      Future<void>? lookup,
      ShortcutBindings shortcuts = const ShortcutBindings.defaults(),
      CardArtwork? art,
    }) async {
      tester.view
        ..physicalSize = _size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final data = _ZoneData([for (var i = 0; i < 300; i++) _film(i)], lookup: lookup);
      final services = EmbyViewServices(
        preferences: _Preferences(), accounts: _Accounts(), sessionId: 's', data: data,
      );
      final session = _LiveSession(_film(playing), queue: queue, next: next);
      final titles = PlayerTitlesLogic(services: services);
      final shell = EvShellController(initial: const EvHomeDestination());
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          pageRouteBuilder: <T>(settings, builder) =>
              PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
          home: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvDeletionScope(
              marks: DeletionMarks.of(services),
              child: EvPlayerTitles(
                titles: titles,
                child: EvPlayerPage(
                  session: session,
                  art: art,
                  preferences: () => LocalPreferences(shortcuts: shortcuts),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      addTearDown(() async {
        titles.dispose();
        shell.dispose();
        await session.changesController.close();
      });
      return (shell: shell, data: data, session: session, titles: titles);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    }

    for (final direct in [true, false]) {
      testWidgets('collection stops at its last film even with zone neighbours, direct=$direct', (tester) async {
        final app = await pumpPlayer(tester,
          queue: direct ? ['m100'] : ['m100', 'm120'],
          next: direct ? null : _film(120),
        );
        final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await pointer.addPointer(location: const Offset(300, 300));
        await pointer.moveTo(const Offset(320, 320));
        await tester.pump(const Duration(milliseconds: 400));
        if (!direct) {
          await tester.tap(find.byKey(const Key('ev_player_next')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(app.session.snapshot.item!.id, 'm120');
        }
        expect((app.data as _ZoneData).lookups, 1);
        expect(app.titles.wall, isNotNull);
        expect(app.titles.ownsOrder, isFalse);
        expect(app.titles.next, isNull);
        expect(app.titles.opening, isFalse);
        expect(find.byKey(const Key('ev_player_next')), findsNothing);
        await _press(tester, LogicalKeyboardKey.keyN);
        expect(app.shell.handleMenuAction(EvMenuAction.nextEpisode), isTrue);
        await tester.pump();
        expect(app.session.asked, isEmpty);
        expect(app.session.queued, isNull);
        expect(app.session.steps, direct ? 0 : 1);
        await pointer.removePointer();
        await close(tester);
      });
    }

    testWidgets('a failed pick leaves the collection in control', (tester) async {
      final app = await pumpPlayer(tester, queue: ['m100']);
      app.session.gone.add('m101');
      final wall = app.titles.wall!;
      expect(await app.titles.play(wall.playTargetAt(101)!, 101), '没有找到影片');
      await tester.pump();
      expect(app.titles.ownsOrder, isFalse);
      expect(app.titles.next, isNull);
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.asked.map((t) => t.itemId), ['m101']);
      expect(app.session.queued, isNull);
      await close(tester);
    });

    testWidgets('only choosing from the list releases a collection boundary', (tester) async {
      final app = await pumpPlayer(tester, queue: ['m100']);
      Future<void> openList() async {
        expect(app.shell.handleMenuAction(EvMenuAction.pickList), isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('ev_pick_list')), findsOneWidget);
      }
      await openList();
      await _press(tester, LogicalKeyboardKey.escape);
      expect(app.titles.ownsOrder, isFalse);
      expect(app.session.queued, isNull);
      await openList();
      await tester.tap(find.byKey(const ValueKey('ev_pick_m101')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.titles.ownsOrder, isTrue);
      expect(app.session.queued?.$2.first, 'm102');
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.asked.map((t) => t.itemId), ['m101', 'm102']);
      await close(tester);
    });

    testWidgets('N and ⇧N step through the zone of a film opened elsewhere', (tester) async {
      final app = await pumpPlayer(tester);
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.asked.last.itemId, 'm101');
      expect(app.session.queued?.$1, 'm101');
      expect(app.session.queued?.$2.take(2), ['m102', 'm103']);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _press(tester, LogicalKeyboardKey.keyN);
      await _press(tester, LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(app.session.asked.map((t) => t.itemId), ['m101', 'm100', 'm99']);
      // Presses while a title is still loading count from the one asked for.
      app.session.holdTitles = true;
      for (var i = 0; i < 3; i++) {
        await _press(tester, LogicalKeyboardKey.keyN);
      }
      expect(app.session.asked.last.itemId, 'm102');
      await close(tester);
    });

    testWidgets('the artwork the player opened with stays with that film', (tester) async {
      const art = CardArtwork(poster: ArtworkPlan(fallbackTitle: '影片 100'));
      final app = await pumpPlayer(tester, art: art);
      CardArtwork? shown() => tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).art;
      CardArtwork? opening() => tester.widget<EvPlayerOpeningOverlay>(find.byType(EvPlayerOpeningOverlay)).art;
      expect((shown(), opening()), (art, art));
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.snapshot.item?.id, 'm101');
      expect((shown(), opening()), (null, null), reason: 'the new film brings its own');
      app.session.show(_film(100));
      await tester.pump(const Duration(milliseconds: 100));
      expect((shown(), opening()), (art, art));
      await close(tester);
    });

    testWidgets('a title that is gone from the server is stepped over', (tester) async {
      final app = await pumpPlayer(tester);
      app.session.gone.add('m101');
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(find.text('没有找到影片'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.asked.map((t) => t.itemId), ['m101', 'm102']);
      await close(tester);
    });

    testWidgets('what plays by itself follows later marks and pages', (tester) async {
      final app = await pumpPlayer(tester, playing: 98);
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.queued?.$2.first, 'm100');
      unawaited(DeletionMarks.of(EmbyViewServices(
        preferences: _Preferences(), accounts: _Accounts(), sessionId: 's', data: app.data,
      ))!.toggle(_film(100)));
      await tester.pump();
      expect(app.session.queued?.$1, 'm99');
      expect(app.session.queued?.$2.first, 'm101');
      // The last title of a page goes on to the next page.
      for (final end in [119, 179, 239]) {
        app.session.show(_film(end - 1));
        await tester.pump(const Duration(milliseconds: 100));
        await _press(tester, LogicalKeyboardKey.keyN);
        await tester.pump(const Duration(milliseconds: 100));
        expect(app.session.queued?.$1, 'm$end');
        expect(app.session.queued?.$2.first, 'm${end + 1}');
        expect(app.session.queued?.$2, hasLength(19));
      }
      await close(tester);
    });

    testWidgets('there and straight back still plays the next one by itself', (tester) async {
      final app = await pumpPlayer(tester);
      await _press(tester, LogicalKeyboardKey.keyN);
      await _press(tester, LogicalKeyboardKey.keyN, shift: true);
      expect(app.session.queued?.$2.first, 'm101');
      app.session.holdTitles = true;
      // The other film took the queue over, with or without having shown.
      for (final shown in [true, false]) {
        await _press(tester, LogicalKeyboardKey.keyN);
        if (shown) app.session.show(_film(101), started: false);
        app.session.queued = null;
        await _press(tester, LogicalKeyboardKey.keyN, shift: true);
        if (shown) {
          app.session
            ..show(_film(100), started: false)
            ..show(_film(100));
        }
        await tester.pump();
        expect(app.session.queued?.$1, 'm100', reason: 'shown: $shown');
        expect(app.session.queued?.$2.first, 'm101', reason: 'shown: $shown');
      }
      await close(tester);
    });

    testWidgets('choosing the running film takes back a switch still loading', (tester) async {
      final app = await pumpPlayer(tester);
      app.session.holdTitles = true;
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.titles.switching, isTrue);
      expect(app.shell.handleMenuAction(EvMenuAction.pickList), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('ev_pick_m100')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.session.asked.map((t) => t.itemId), ['m101', 'm100']);
      expect(app.titles.switching, isFalse);
      await close(tester);
    });

    testWidgets('a key the player uses never marks for deletion', (tester) async {
      final app = await pumpPlayer(
        tester,
        shortcuts: ShortcutBindings.fromOverrides({
          ShortcutAction.markForDeletion: ShortcutBinding.key(LogicalKeyboardKey.keyN),
        }),
      );
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.data.queued, isEmpty);
      expect(app.session.asked.single.itemId, 'm101');
      await close(tester);
    });

    testWidgets('⌘L while the list is still loading opens it once it is there', (tester) async {
      final lookup = Completer<void>();
      await pumpPlayer(tester, lookup: lookup.future);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(find.text('正在载入片单'), findsOneWidget);
      expect(find.byKey(const Key('ev_pick_list')), findsNothing);
      lookup.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_pick_list')), findsOneWidget);
      await close(tester);
    });

    testWidgets('both buttons and the list button are on the bar; the ends have none', (tester) async {
      final app = await pumpPlayer(tester, playing: 0);
      expect(app.titles.previous, isNull);
      expect(app.titles.next?.id, 'm1');
      expect(app.shell.handleMenuAction(EvMenuAction.nextEpisode), isTrue);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: const Offset(300, 300));
      await pointer.moveTo(const Offset(320, 320));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_player_previous')), findsOneWidget);
      expect(find.byKey(const Key('ev_player_next')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_player_titles')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_pick_list')), findsOneWidget);
      await pointer.removePointer();
      await close(tester);
    });

    testWidgets('the list opens at the playing film, marks, and plays the chosen one in place', (tester) async {
      final app = await pumpPlayer(tester);
      // The keys themselves: under the player the shell does not hear them.
      Future<void> command(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      }
      Future<void> toggle() async {
        await command(LogicalKeyboardKey.keyL);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      await toggle();
      final playing = find.byKey(const ValueKey('ev_pick_m100'));
      expect(find.descendant(of: playing, matching: find.byKey(const ValueKey('ev_pick_playing'))), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await command(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(app.data.queued, {'m101'}, reason: 'the chosen title, not the playing one');
      await _press(tester, LogicalKeyboardKey.enter);
      expect(app.session.asked.single.itemId, 'm102');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_pick_list')), findsNothing);
      expect(app.titles.previous?.id, 'm100', reason: 'marked titles are stepped over');

      await toggle();
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('ev_pick_list')), findsNothing);
      expect(find.byType(EvPlayerPage), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.keyN);
      expect(app.session.asked.last.itemId, 'm103', reason: 'keys work again after closing');
      await close(tester);
    });
  });

  testWidgets('a short pause after a skip is not reported as buffering', (tester) async {
    Widget host(bool buffering) => Directionality(
      textDirection: TextDirection.ltr,
      child: EvSustainedBuffering(buffering: buffering, builder: (_, stalled) => Text(stalled ? 'stalled' : 'quiet')),
    );
    await tester.pumpWidget(host(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('quiet'), findsOneWidget);
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('quiet'), findsOneWidget);
    await tester.pumpWidget(host(true));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('stalled'), findsOneWidget);
    await tester.pumpWidget(host(false));
    expect(find.text('quiet'), findsOneWidget);
  });
}
