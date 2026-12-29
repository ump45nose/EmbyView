import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shared/deletion_marks.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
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

class _LiveSession implements PlaybackSession {
  _LiveSession(MediaCard card) : snapshot = _of(card, 1);
  static PlaybackSnapshot _of(MediaCard card, int generation) => PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(itemId: card.id),
    item: card,
    phase: PlaybackPhase.playing,
    firstFrameLatency: Duration.zero,
    duration: const Duration(hours: 2),
  );
  final changesController = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  @override
  PlaybackSnapshot snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => changesController.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF101014));
  void show(MediaCard card) => changesController.add(snapshot = _of(card, snapshot.generation + 1));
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

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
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
