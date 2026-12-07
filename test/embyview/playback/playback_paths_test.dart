import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/playback/playback_events.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

AccountSnapshot signedIn(String id) => AccountSnapshot(
  phase: AccountPhase.signedIn,
  current: AccountProfile(id: id, displayName: id),
  sessionId: 'account-$id',
);

class Accounts implements EmbyViewAccounts {
  @override
  AccountSnapshot snapshot = signedIn('a');
  final controller = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override
  Stream<AccountSnapshot> get changes => controller.stream;
  void change(AccountSnapshot next) {
    snapshot = next;
    controller.add(next);
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Data implements EmbyViewData, BrowseCacheInvalidator {
  int clears = 0;
  @override
  void invalidateBrowseCache() => clears++;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Preview implements ImmersionPlayback {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Session implements PlaybackSession, PlaybackQueueControl {
  Session(PlayTarget target, {this.closeError})
    : snapshot = PlaybackSnapshot(generation: 1, target: target);
  @override
  PlaybackSnapshot snapshot;
  final Object? closeError;
  int closes = 0;
  final drain = Completer<void>();
  bool drained = false;
  @override
  Future<void> close() async {
    closes++;
    await drain.future;
    if (closeError != null) throw closeError!;
    drained = true;
  }
  @override
  Future<bool> playEpisode(String id) async {
    snapshot = PlaybackSnapshot(generation: 2, target: PlayTarget(itemId: id, seriesId: 'series'));
    return true;
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Playback implements EmbyViewPlayback {
  Session? session;
  Object? nextCloseError;
  Object? nextOpenError;
  @override
  PlaybackSession open(PlayTarget target) {
    if (nextOpenError != null) throw nextOpenError!;
    return session = Session(target, closeError: nextCloseError);
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

EmbyViewEntry makeEntry(Accounts accounts, {EmbyViewRegistration? registration}) =>
    EmbyViewEntry(
      preferences: Prefs(),
      accounts: accounts,
      registration: registration ?? EmbyViewRegistration(),
      createSession: (_) => EmbyViewSessionServices(
        data: Data(),
        playback: Playback(),
        immersion: Preview(),
        dispose: () async {},
      ),
    );

Future<void> changeTo(EmbyViewEntry entry, Accounts accounts, AccountSnapshot next) async {
  final done = Completer<void>();
  void listener() {
    if (entry.services.sessionId == next.sessionId && !done.isCompleted) done.complete();
  }
  entry.addListener(listener);
  accounts.change(next);
  listener();
  await done.future;
  entry.removeListener(listener);
}

void main() {
  LiveTestWidgetsFlutterBinding().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  for (final tv in [true, false]) {
    group(tv ? 'TV' : 'Mac', () {
    late Accounts accounts;
    late EmbyViewEntry entry;
    late PlaybackSession delivered;
    EvScope? deliveredMacScope;
    EvTvScope? deliveredTvScope;
    Widget player(BuildContext ctx, PlaybackSession session, {Rect? origin, CardArtwork? art}) {
      delivered = session;
      if (tv) {
        deliveredMacScope = EvScope.maybeOf(ctx);
        deliveredTvScope = EvTvScope.maybeOf(ctx);
      }
      return GestureDetector(
        key: const Key('close-probe-player'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(ctx).pop(),
        child: const SizedBox.expand(),
      );
    }
    setUp(() async {
      accounts = Accounts();
      final registration = EmbyViewRegistration();
      if (tv) registration.tvPlayer = player;
      entry = makeEntry(accounts, registration: registration);
      await entry.ready;
    });
    tearDown(() async {
      await entry.close();
      entry.dispose();
      await accounts.controller.close();
    });
    testWidgets('${tv ? "TV entry openPlayer" : "Mac EvScope"}: same session, close drain, targets, cache before event', (tester) async {
      final services = entry.services;
      final data = services.data! as Data;
      final playback = services.playback! as Playback;
      final received = <PlaybackEnded>[];
      final clearsAtDelivery = <int>[];
      final drainedAtDelivery = <bool>[];
      final sub = services.playbackEvents!.ended.listen((event) {
        received.add(event);
        clearsAtDelivery.add(data.clears);
        drainedAtDelivery.add(playback.session!.drained);
      });
      final shell = EvShellController();
      final immersion = Immersion();
      final nav = EvTvNavController();
      final hold = EvTvHoldScrollController();
      final legacy = <EvPlaybackEnded>[];
      final legacySub = shell.playbackEnded.listen(legacy.add);
      late BuildContext context;
      final body = Builder(builder: (ctx) {
        context = ctx;
        return const SizedBox.expand();
      });
      await tester.pumpWidget(MaterialApp(home: tv
        ? EvTvScope(services: services, nav: nav, holdScroll: hold,
            requestTopBarFocus: () {}, reportActivity: () {}, child: body)
        : EvScope(services: services, stage: immersion.stage,
            immersion: immersion, shell: shell, child: body)));
      print('PROBE: scope mounted'); const opening = PlayTarget(itemId: 'opening', seriesId: 'series');
      final play = tv
          ? services.openPlayer!(context, opening)
          : EvPlayer.open(context, opening, builder: player);
      await tester.pumpAndSettle();
      print('PROBE: player mounted'); expect(find.byKey(const Key('close-probe-player')), findsOneWidget);
      if (tv) {
        expect(deliveredMacScope, isNull);
        expect(deliveredTvScope?.services.sessionId, 'account-a');
      }
      expect(delivered, same(playback.session));
      expect(delivered, isA<PlaybackQueueControl>());
      expect(await (delivered as PlaybackQueueControl).playEpisode('final'), isTrue);
      print('PROBE: queue changed'); await tester.tap(find.byKey(const Key('close-probe-player')));
      await tester.pumpAndSettle();
      print('PROBE: route popped'); expect(playback.session!.closes, 1);
      expect(received, isEmpty);
      expect(data.clears, 0);
      playback.session!.drain.complete();
      await tester.pumpAndSettle();
      await play; print('PROBE: open future resolved');
      expect(received, hasLength(1));
      expect(received.single.targets.first, same(opening));
      expect(received.single.targets.last.itemId, 'final');
      expect(received.single.touches('series'), isTrue);
      expect(drainedAtDelivery, [true]);
      expect(clearsAtDelivery, [tv ? 1 : 2]); // Mac retains the old invalidation.
      expect(legacy, hasLength(tv ? 0 : 1));
      expect(EvPlayer.isOpening, isFalse);
      // Cancel fake-zone listeners and unmount scopes first; entry/account
      // lifecycle runs in the real async zone, including stream cancellation.
      await tester.pumpWidget(const SizedBox()); print('PROBE: unmounted');
      await sub.cancel(); print('PROBE: cancelled sub');
      await legacySub.cancel(); print('PROBE: cancelled legacy');
      shell.dispose();
      immersion.dispose();
      nav.dispose();
      hold.dispose();

    });

    testWidgets('${tv ? "TV entry openPlayer" : "Mac EvScope"}: emits PlaybackEnded once even when session.close throws', (tester) async {
      final services = entry.services;
      final data = services.data! as Data;
      final playback = (services.playback! as Playback)..nextCloseError = StateError('close failed');
      final received = <PlaybackEnded>[];
      final sub = services.playbackEvents!.ended.listen(received.add);
      final shell = EvShellController();
      final immersion = Immersion();
      final nav = EvTvNavController();
      final hold = EvTvHoldScrollController();
      late BuildContext context;
      final body = Builder(builder: (ctx) {
        context = ctx;
        return const SizedBox.expand();
      });
      await tester.pumpWidget(MaterialApp(home: tv
        ? EvTvScope(services: services, nav: nav, holdScroll: hold,
            requestTopBarFocus: () {}, reportActivity: () {}, child: body)
        : EvScope(services: services, stage: immersion.stage,
            immersion: immersion, shell: shell, child: body)));
      const opening = PlayTarget(itemId: 'opening', seriesId: 'series');
      final play = tv
          ? services.openPlayer!(context, opening)
          : EvPlayer.open(context, opening, builder: player);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('close-probe-player')));
      await tester.pumpAndSettle();
      expect(playback.session!.closes, 1);
      expect(received, isEmpty);

      playback.session!.drain.complete();
      await tester.pumpAndSettle();
      await play;

      expect(received, hasLength(1));
      expect(received.single.targets.first, same(opening));
      expect(received.single.touches('series'), isTrue);
      expect(data.clears, greaterThanOrEqualTo(1));
      expect(EvPlayer.isOpening, isFalse);

      // If opening fails before a session is created, no PlaybackEnded is emitted.
      playback.nextCloseError = null;
      playback.nextOpenError = StateError('open failed');
      await expectLater(
        tv ? services.openPlayer!(context, opening) : EvPlayer.open(context, opening, builder: player),
        throwsStateError,
      );
      expect(received, hasLength(1));
      expect(EvPlayer.isOpening, isFalse);

      await tester.pumpWidget(const SizedBox());
      await sub.cancel();
      shell.dispose();
      immersion.dispose();
      nav.dispose();
      hold.dispose();
    });
    });
  }

  test('entry switch, release/logout and shutdown close old buses; late events isolated', () async {
    final accounts = Accounts();
    final entry = makeEntry(accounts);
    await entry.ready; print('PROBE: entry ready');
    final old = entry.services.playbackEvents! as PlaybackEventBus;
    final oldData = entry.services.data! as Data;
    final oldDone = old.ended.drain<void>();
    await changeTo(entry, accounts, signedIn('b'));
    await oldDone;
    final next = entry.services.playbackEvents! as PlaybackEventBus;
    expect(next, isNot(same(old)));
    final nextEvents = <PlaybackEnded>[];
    final nextDone = Completer<void>();
    next.ended.listen(nextEvents.add, onDone: nextDone.complete);
    old.emit(const PlaybackEnded([PlayTarget(itemId: 'late-a')]));
    next.emit(const PlaybackEnded([PlayTarget(itemId: 'b')]));
    await Future<void>.delayed(Duration.zero);
    expect(oldData.clears, 0);
    expect(nextEvents.map((e) => e.targets.single.itemId), ['b']);
    await entry.releaseCurrentSession();
    await nextDone.future;
    expect(entry.services.playbackEvents, isNull);
    await changeTo(entry, accounts, const AccountSnapshot(phase: AccountPhase.signedOut));
    expect(entry.services.playbackEvents, isNull);
    await changeTo(entry, accounts, signedIn('c'));
    final c = entry.services.playbackEvents! as PlaybackEventBus;
    expect(c, isNot(same(next)));
    final cDone = c.ended.drain<void>();
    // Also test direct signed-out account notification without release.
    await changeTo(entry, accounts, const AccountSnapshot(phase: AccountPhase.signedOut));
    await cDone;
    expect(entry.services.playbackEvents, isNull);
    await changeTo(entry, accounts, signedIn('d'));
    final d = entry.services.playbackEvents! as PlaybackEventBus;
    final dDone = d.ended.drain<void>();
    await entry.close(); print('PROBE: entry closed');
    await dDone;
    expect(entry.services.playbackEvents, isNull);
    entry.dispose();
    await accounts.controller.close(); print('PROBE: accounts closed');
  });
}
