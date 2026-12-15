import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/host.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/logic/living_room/living_room_logic.dart';

class _Host extends Fake implements EmbyViewHost {
  _Host(this.snapshot);
  @override
  EmbyViewHostSnapshot snapshot;
  final events = StreamController<EmbyViewHostSnapshot>.broadcast(sync: true);
  @override
  Stream<EmbyViewHostSnapshot> get changes => events.stream;
  int exitCalls = 0;
  @override
  Future<void> exit() async {
    exitCalls++;
  }

  void update(EmbyViewHostSnapshot next) {
    snapshot = next;
    events.add(next);
  }

  void connect(bool connected) =>
      update(snapshot.copyWith(gamepadConnected: connected));
}

class _Preferences extends Fake implements EmbyViewPreferences {
  _Preferences({bool guideSeen = false})
    : current = LocalPreferences(gamepadGuideSeen: guideSeen);
  @override
  LocalPreferences current;
  @override
  Future<void> update(LocalPreferences value) async {
    current = value;
  }
}

class _Player extends Fake implements PlaybackSession {
  _Player({this.phase = PlaybackPhase.playing});
  PlaybackPhase phase;
  Completer<void>? pauseGate;
  int pauseCalls = 0, resumeCalls = 0;
  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(
    generation: 0,
    target: const PlayTarget(itemId: 'movie'),
    phase: phase,
  );
  @override
  Future<void> pause() {
    pauseCalls++;
    phase = PlaybackPhase.paused;
    return pauseGate?.future ?? Future<void>.value();
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
    phase = PlaybackPhase.playing;
  }
}

class _Harness {
  _Harness({
    String? launcherName,
    bool connected = true,
    bool guideSeen = false,
  }) {
    host = _Host(
      EmbyViewHostSnapshot(
        launcherName: launcherName,
        exitsToLauncher: launcherName != null,
        gamepadConnected: connected,
      ),
    );
    prefs = _Preferences(guideSeen: guideSeen);
    logic = LivingRoomLogic(
      host: host,
      preferences: prefs,
      gamepadInputEvents: inputs.stream,
    );
    guideSub = logic.openGamepadGuide.listen((_) => guideEvents++);
  }
  late final _Host host;
  late final _Preferences prefs;
  late final LivingRoomLogic logic;
  final inputs = StreamController<void>.broadcast(sync: true);
  late final StreamSubscription<void> guideSub;
  int guideEvents = 0;
  LivingRoomState get state => logic.state.value;
  void close() {
    logic.dispose();
    unawaited(guideSub.cancel());
    unawaited(inputs.close());
    unawaited(host.events.close());
  }
}

void withLogic(
  void Function(FakeAsync clock, _Harness h) check, {
  String? launcherName,
  bool connected = true,
  bool guideSeen = false,
}) {
  fakeAsync((clock) {
    final h = _Harness(
      launcherName: launcherName,
      connected: connected,
      guideSeen: guideSeen,
    );
    try {
      check(clock, h);
    } finally {
      h.close();
      clock.flushMicrotasks();
    }
  });
}

void main() {
  test('two root confirmations within three seconds exit exactly once', () {
    withLogic((clock, h) {
      h.logic.onConfirmExit();
      expect(h.state.exitCapsule?.message, '再按返回 回到 SOFALUD');
      expect(h.host.exitCalls, 0);
      clock.elapse(const Duration(milliseconds: 2999));
      h.logic.onConfirmExit();
      h.logic.onConfirmExit();
      expect(h.host.exitCalls, 1);
      clock.elapse(const Duration(seconds: 4));
      expect(h.host.exitCalls, 1);
    }, launcherName: 'SOFALUD');
  });

  test('standalone / launcher captions and identity changes are reflected', () {
    withLogic((clock, h) {
      h.logic.onConfirmExit();
      expect(h.state.exitCapsule?.message, '再按返回 退出 EmbyView');
      h.host.update(
        h.host.snapshot.copyWith(
          launcherName: 'BigPicture',
          exitsToLauncher: true,
        ),
      );
      expect(h.state.exitCapsule?.launcherName, 'BigPicture');
      expect(h.state.exitCapsule?.message, '再按返回 回到 BigPicture');
      clock.elapse(const Duration(seconds: 3));
      expect(h.state.exitCapsule, isNull);
    });
  });

  test('confirmation expires at three seconds; the next Back starts again', () {
    withLogic((clock, h) {
      h.logic.onConfirmExit();
      clock.elapse(const Duration(milliseconds: 2999));
      expect(h.state.exitCapsule, isNotNull);
      clock.elapse(const Duration(milliseconds: 1));
      expect(h.state.exitCapsule, isNull);
      h.logic.onConfirmExit();
      expect(h.state.exitCapsule, isNotNull);
      expect(h.host.exitCalls, 0);
    });
  });

  test('another key dismisses confirmation and cancels its timer', () {
    withLogic((clock, h) {
      h.logic.onConfirmExit();
      clock.elapse(const Duration(seconds: 2));
      h.logic.onOtherKey();
      expect(h.state.exitCapsule, isNull);
      h.logic.onConfirmExit();
      clock.elapse(const Duration(seconds: 1));
      expect(h.state.exitCapsule, isNotNull);
      expect(h.host.exitCalls, 0);
    });
  });

  test(
    'only first actual gamepad input opens guide; closing persists seen',
    () {
      withLogic((clock, h) {
        expect(h.guideEvents, 0);
        h.host.connect(true);
        expect(h.guideEvents, 0);
        h.inputs.add(null);
        expect(h.guideEvents, 1);
        expect(h.prefs.current.gamepadGuideSeen, isFalse);
        h.inputs.add(null);
        expect(h.guideEvents, 1);
        h.logic.markGuideSeen();
        clock.flushMicrotasks();
        expect(h.prefs.current.gamepadGuideSeen, isTrue);
        h.inputs.add(null);
        expect(h.guideEvents, 1);
        final next = LivingRoomLogic(
          host: h.host,
          preferences: h.prefs,
          gamepadInputEvents: h.inputs.stream,
        );
        var nextEvents = 0;
        final sub = next.openGamepadGuide.listen((_) => nextEvents++);
        h.inputs.add(null);
        expect(nextEvents, 0);
        next.dispose();
        unawaited(sub.cancel());
      });
    },
  );

  test(
    'persisted seen preference suppresses guide including after reconnect',
    () {
      withLogic((clock, h) {
        h.inputs.add(null);
        h.host.connect(false);
        h.host.connect(true);
        h.inputs.add(null);
        expect(h.guideEvents, 0);
      }, guideSeen: true);
    },
  );

  test('playing disconnect pauses once, keeps notice; reconnect clears without resume', () {
    withLogic((clock, h) {
      final player = _Player();
      h.logic.bindPlayback(player);
      h.host.connect(false);
      clock.flushMicrotasks();
      expect(player.pauseCalls, 1);
      expect(h.state.disconnectNotice, LivingRoomDisconnectNotice.playerPaused);
      clock.elapse(const Duration(seconds: 10));
      expect(h.state.disconnectNotice, LivingRoomDisconnectNotice.playerPaused);
      h.host.connect(false);
      expect(player.pauseCalls, 1);
      h.host.connect(true);
      expect(h.state.disconnectNotice, isNull);
      expect(player.resumeCalls, 0);
      expect(player.phase, PlaybackPhase.paused);
    });
  });

  test('browsing disconnect notifies then fades; initial disconnected state is quiet', () {
    withLogic((clock, h) {
      expect(h.state.disconnectNotice, isNull);
      h.host.connect(false);
      expect(h.state.disconnectNotice, isNull);
      h.host.connect(true);
      h.host.connect(false);
      expect(h.state.disconnectNotice, LivingRoomDisconnectNotice.browsing);
      clock.elapse(LivingRoomLogic.browsingNoticeDuration);
      expect(h.state.disconnectNotice, isNull);
    }, connected: false);
  });

  test('paused playback is not paused again and other keys clear notices', () {
    withLogic((clock, h) {
      final player = _Player(phase: PlaybackPhase.paused);
      h.logic.bindPlayback(player);
      h.host.connect(false);
      expect(player.pauseCalls, 0);
      expect(h.state.disconnectNotice, LivingRoomDisconnectNotice.browsing);
      h.logic.onOtherKey();
      expect(h.state.disconnectNotice, isNull);
      h.host.connect(true);
      player.phase = PlaybackPhase.playing;
      h.host.connect(false);
      clock.flushMicrotasks();
      expect(h.state.disconnectNotice, LivingRoomDisconnectNotice.playerPaused);
      h.logic.onOtherKey();
      expect(h.state.disconnectNotice, isNull);
    });
  });

  test('late pause completion cannot revive a notice after reconnect or player replacement', () {
    withLogic((clock, h) {
      final player = _Player()..pauseGate = Completer<void>();
      h.logic.bindPlayback(player);
      h.host.connect(false);
      h.host.connect(true);
      player.pauseGate!.complete();
      clock.flushMicrotasks();
      expect(h.state.disconnectNotice, isNull);
      expect(player.resumeCalls, 0);
      final replacement = _Player()..pauseGate = Completer<void>();
      h.logic.bindPlayback(replacement);
      h.host.connect(false);
      h.logic.bindPlayback(null);
      replacement.pauseGate!.complete();
      clock.flushMicrotasks();
      expect(h.state.disconnectNotice, isNull);
    });
  });

  test('disposal cancels timers and subscriptions without exiting or reopening guide', () {
    withLogic((clock, h) {
      h.logic.onConfirmExit();
      h.host.connect(false);
      h.logic.dispose();
      clock.elapse(const Duration(seconds: 4));
      h.host.connect(true);
      h.inputs.add(null);
      h.logic.onConfirmExit();
      expect(h.host.exitCalls, 0);
      expect(h.guideEvents, 0);
    });
  });
}
