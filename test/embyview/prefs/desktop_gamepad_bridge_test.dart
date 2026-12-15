import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart';

import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/prefs/desktop_gamepad_bridge.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_root.dart';
import 'package:moonfin/util/focus/gamepad/gamepad_suppressor.dart';

class _FakeController extends Fake implements GamepadController {
  _FakeController({
    required this.id,
    required this.name,
    this.vendorId,
  });

  @override
  final String id;

  @override
  final String name;

  @override
  final int? vendorId;

  @override
  int? get productId => null;

  int disposeCalls = 0;

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

NormalizedGamepadEvent _btn(
  GamepadButton button, {
  required bool pressed,
  String gamepadId = 'pad-1',
}) => NormalizedGamepadEvent(
  gamepadId: gamepadId,
  timestamp: 0,
  value: pressed ? 1.0 : 0.0,
  button: button,
  rawEvent: GamepadEvent(
    gamepadId: gamepadId,
    timestamp: 0,
    type: KeyType.button,
    key: button.name,
    value: pressed ? 1.0 : 0.0,
  ),
);

NormalizedGamepadEvent _axis(
  GamepadAxis axis,
  double value, {
  String gamepadId = 'pad-1',
}) => NormalizedGamepadEvent(
  gamepadId: gamepadId,
  timestamp: 0,
  value: value,
  axis: axis,
  rawEvent: GamepadEvent(
    gamepadId: gamepadId,
    timestamp: 0,
    type: KeyType.analog,
    key: axis.name,
    value: value,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('maps all shared actions through EvKeyMapper and suppresses upstream scope', () async {
    final events = StreamController<NormalizedGamepadEvent>.broadcast(sync: true);
    final connections = StreamController<GamepadConnectionEvent>.broadcast(sync: true);
    final dispatched = <KeyEvent>[];
    var inputCallbacks = 0;

    final initialDepth = GamepadSuppressor.depth.value;
    final bridge = DesktopGamepadBridge(
      events: events.stream,
      connectionEvents: connections.stream,
      listGamepads: () async => const <GamepadController>[],
      dispatchKeyEvent: (event) {
        dispatched.add(event);
        return true;
      },
      onGamepadInput: () => inputCallbacks++,
    );

    bridge.start();
    expect(GamepadSuppressor.depth.value, initialDepth + 1);
    expect(GamepadSuppressor.suppressed, isTrue);

    const cases = <(GamepadButton, LogicalKeyboardKey, EvNavAction)>[
      (GamepadButton.dpadUp, LogicalKeyboardKey.arrowUp, EvNavAction.up),
      (GamepadButton.dpadDown, LogicalKeyboardKey.arrowDown, EvNavAction.down),
      (GamepadButton.dpadLeft, LogicalKeyboardKey.arrowLeft, EvNavAction.left),
      (GamepadButton.dpadRight, LogicalKeyboardKey.arrowRight, EvNavAction.right),
      (GamepadButton.a, LogicalKeyboardKey.gameButtonA, EvNavAction.select),
      (GamepadButton.b, LogicalKeyboardKey.gameButtonB, EvNavAction.back),
      (GamepadButton.x, LogicalKeyboardKey.gameButtonX, EvNavAction.playPause),
      (GamepadButton.y, LogicalKeyboardKey.gameButtonY, EvNavAction.menu),
      (GamepadButton.start, LogicalKeyboardKey.gameButtonStart, EvNavAction.menu),
      (GamepadButton.back, LogicalKeyboardKey.gameButtonSelect, EvNavAction.search),
      (GamepadButton.touchpad, LogicalKeyboardKey.gameButtonSelect, EvNavAction.search),
      (GamepadButton.leftBumper, LogicalKeyboardKey.gameButtonLeft1, EvNavAction.prevZone),
      (GamepadButton.rightBumper, LogicalKeyboardKey.gameButtonRight1, EvNavAction.nextZone),
    ];

    final resolvedActions = <EvNavAction>{};
    for (final (button, expectedKey, expectedAction) in cases) {
      dispatched.clear();
      events.add(_btn(button, pressed: true));
      events.add(_btn(button, pressed: false));
      expect(dispatched, hasLength(2), reason: 'button=$button');
      expect(dispatched[0], isA<KeyDownEvent>());
      expect(dispatched[1], isA<KeyUpEvent>());
      expect(dispatched[0].logicalKey, expectedKey);
      expect(EvKeyMapper.resolve(dispatched[0].logicalKey), expectedAction);
      resolvedActions.add(expectedAction);
    }

    expect(resolvedActions, EvNavAction.values.toSet());
    expect(inputCallbacks, cases.length);

    await bridge.dispose();
    expect(GamepadSuppressor.depth.value, initialDepth);
    await events.close();
    await connections.close();
  });

  test('left stick deadzone 0.5, direction flip, 450ms/150ms repeat, and non-repeating face buttons', () {
    fakeAsync((async) {
      final events = StreamController<NormalizedGamepadEvent>.broadcast(sync: true);
      final connections = StreamController<GamepadConnectionEvent>.broadcast(sync: true);
      final dispatched = <KeyEvent>[];

      final bridge = DesktopGamepadBridge(
        events: events.stream,
        connectionEvents: connections.stream,
        listGamepads: () async => const <GamepadController>[],
        dispatchKeyEvent: (event) {
          dispatched.add(event);
          return true;
        },
      );
      bridge.start();

      // Within deadzone (<= 0.5) -> no key event.
      events.add(_axis(GamepadAxis.leftStickY, 0.5));
      events.add(_axis(GamepadAxis.leftStickY, -0.5));
      events.add(_axis(GamepadAxis.leftStickX, 0.49));
      events.add(_axis(GamepadAxis.leftStickX, -0.49));
      expect(dispatched, isEmpty);

      // Push up (> 0.5) -> arrowUp down, repeats at 450ms, then every 150ms.
      events.add(_axis(GamepadAxis.leftStickY, 0.8));
      expect(dispatched, hasLength(1));
      expect(dispatched.last, isA<KeyDownEvent>());
      expect(dispatched.last.logicalKey, LogicalKeyboardKey.arrowUp);

      async.elapse(const Duration(milliseconds: 449));
      expect(dispatched, hasLength(1));

      async.elapse(const Duration(milliseconds: 1));
      expect(dispatched, hasLength(2));
      expect(dispatched.last, isA<KeyRepeatEvent>());
      expect(dispatched.last.logicalKey, LogicalKeyboardKey.arrowUp);

      async.elapse(const Duration(milliseconds: 150));
      expect(dispatched, hasLength(3));
      expect(dispatched.last, isA<KeyRepeatEvent>());

      // Flick straight down -> releases arrowUp first, then presses arrowDown.
      dispatched.clear();
      events.add(_axis(GamepadAxis.leftStickY, -0.9));
      expect(dispatched, hasLength(2));
      expect(dispatched[0], isA<KeyUpEvent>());
      expect(dispatched[0].logicalKey, LogicalKeyboardKey.arrowUp);
      expect(dispatched[1], isA<KeyDownEvent>());
      expect(dispatched[1].logicalKey, LogicalKeyboardKey.arrowDown);

      // Center stick -> releases arrowDown and stops repeating.
      dispatched.clear();
      events.add(_axis(GamepadAxis.leftStickY, 0.0));
      expect(dispatched, hasLength(1));
      expect(dispatched.single, isA<KeyUpEvent>());
      expect(dispatched.single.logicalKey, LogicalKeyboardKey.arrowDown);
      async.elapse(const Duration(seconds: 1));
      expect(dispatched, hasLength(1));

      // Horizontal stick left/right.
      dispatched.clear();
      events.add(_axis(GamepadAxis.leftStickX, -0.8));
      events.add(_axis(GamepadAxis.leftStickX, 0.8));
      events.add(_axis(GamepadAxis.leftStickX, 0.0));
      expect(dispatched.map((e) => (e.runtimeType, e.logicalKey)).toList(), [
        (KeyDownEvent, LogicalKeyboardKey.arrowLeft),
        (KeyUpEvent, LogicalKeyboardKey.arrowLeft),
        (KeyDownEvent, LogicalKeyboardKey.arrowRight),
        (KeyUpEvent, LogicalKeyboardKey.arrowRight),
      ]);

      // Face button held > 1s must not repeat.
      dispatched.clear();
      events.add(_btn(GamepadButton.a, pressed: true));
      async.elapse(const Duration(seconds: 1));
      expect(dispatched, hasLength(1));
      expect(dispatched.single, isA<KeyDownEvent>());
      events.add(_btn(GamepadButton.a, pressed: false));
      expect(dispatched, hasLength(2));
      expect(dispatched.last, isA<KeyUpEvent>());

      unawaited(bridge.dispose());
      async.flushMicrotasks();
      unawaited(events.close());
      unawaited(connections.close());
    });
  });

  testWidgets('bridge B down/up reaches shared hold timer without firing short Back', (tester) async {
    final events = StreamController<NormalizedGamepadEvent>.broadcast(sync: true);
    final connections = StreamController<GamepadConnectionEvent>.broadcast(sync: true);
    var shortBack = 0, heldBack = 0;
    const holdDuration = Duration(milliseconds: 600);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: EvFocusRoot(
        backHoldDuration: holdDuration,
        onBack: () => shortBack++,
        onBackHold: () => heldBack++,
        child: const Focus(autofocus: true, child: SizedBox(width: 100, height: 100)),
      ),
    ));
    await tester.pump();
    final bridge = DesktopGamepadBridge(
      events: events.stream,
      connectionEvents: connections.stream,
      listGamepads: () async => const [],
    )..start();
    await tester.pump();
    events.add(_btn(GamepadButton.b, pressed: true));
    await tester.pump(holdDuration + const Duration(milliseconds: 50));
    expect(heldBack, 1);
    expect(shortBack, 0);
    events.add(_btn(GamepadButton.b, pressed: false));
    await tester.pump();
    expect(heldBack, 1);
    expect(shortBack, 0);
    expect(bridge.pressedLogicalKeys, isEmpty);

    events.add(_btn(GamepadButton.b, pressed: true));
    await tester.pump(const Duration(milliseconds: 100));
    events.add(_btn(GamepadButton.b, pressed: false));
    await tester.pump();
    expect(shortBack, 1);
    expect(heldBack, 1);
    await tester.runAsync(() async {
      await bridge.dispose();
      await events.close();
      await connections.close();
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('resolveGamepadProfile identifies DS5, Xbox, and launcher defaults', () {
    expect(resolveGamepadProfile(vendorId: 0x054C), EvGamepadProfile.ds5);
    expect(resolveGamepadProfile(vendorId: 0x045E), EvGamepadProfile.xbox);
    expect(
      resolveGamepadProfile(name: 'DualSense Wireless Controller'),
      EvGamepadProfile.ds5,
    );
    expect(
      resolveGamepadProfile(name: 'PlayStation 5 Controller'),
      EvGamepadProfile.ds5,
    );
    expect(
      resolveGamepadProfile(name: 'Xbox Wireless Controller'),
      EvGamepadProfile.xbox,
    );
    expect(
      resolveGamepadProfile(name: 'Generic USB Pad', launcherName: 'SOFALUD'),
      EvGamepadProfile.ds5,
    );
    expect(
      resolveGamepadProfile(name: 'Generic USB Pad', launcherName: 'sofalud'),
      EvGamepadProfile.ds5,
    );
    expect(
      resolveGamepadProfile(name: 'Generic USB Pad', launcherName: null),
      EvGamepadProfile.xbox,
    );
    expect(
      resolveGamepadProfile(name: 'Generic USB Pad', launcherName: 'Steam'),
      EvGamepadProfile.xbox,
    );
  });

  test('disposes initial GamepadControllers from list() and tracks hot-plug state', () async {
    final events = StreamController<NormalizedGamepadEvent>.broadcast(sync: true);
    final connections = StreamController<GamepadConnectionEvent>.broadcast(sync: true);
    final dispatched = <KeyEvent>[];
    final initialController = _FakeController(
      id: 'ds5-1',
      name: 'Wireless Controller',
      vendorId: 0x054C,
    );

    final bridge = DesktopGamepadBridge(
      events: events.stream,
      connectionEvents: connections.stream,
      listGamepads: () async => <GamepadController>[initialController],
      dispatchKeyEvent: (event) {
        dispatched.add(event);
        return true;
      },
      launcherName: 'SOFALUD',
    );
    final states = <DesktopGamepadState>[];
    final sub = bridge.changes.listen(states.add);

    bridge.start();
    await pumpEventQueue();

    expect(initialController.disposeCalls, 1);
    expect(bridge.state.connected, isTrue);
    expect(bridge.state.profile, EvGamepadProfile.ds5);

    // Hold a key and disconnect -> releases key and updates connected state.
    events.add(_btn(GamepadButton.dpadRight, pressed: true, gamepadId: 'ds5-1'));
    expect(bridge.pressedLogicalKeys, {LogicalKeyboardKey.arrowRight});

    connections.add(
      GamepadConnectionEvent(
        gamepadId: 'ds5-1',
        name: 'Wireless Controller',
        type: GamepadConnectionEventType.disconnected,
      ),
    );
    await pumpEventQueue();
    expect(bridge.state.connected, isFalse);
    expect(bridge.pressedLogicalKeys, isEmpty);
    expect(dispatched.last, isA<KeyUpEvent>());
    expect(dispatched.last.logicalKey, LogicalKeyboardKey.arrowRight);

    // Hot-plug an Xbox controller -> profile switches to xbox.
    connections.add(
      GamepadConnectionEvent(
        gamepadId: 'xbox-1',
        name: 'Xbox Wireless Controller',
        type: GamepadConnectionEventType.connected,
      ),
    );
    await pumpEventQueue();
    expect(bridge.state.connected, isTrue);
    expect(bridge.state.profile, EvGamepadProfile.xbox);
    expect(states.last, const DesktopGamepadState(connected: true, profile: EvGamepadProfile.xbox));

    await sub.cancel();
    await bridge.dispose();
    await events.close();
    await connections.close();
  });

  test('window blur and non-resumed lifecycle release held keys and gate gamepad input', () async {
    final events = StreamController<NormalizedGamepadEvent>.broadcast(sync: true);
    final connections = StreamController<GamepadConnectionEvent>.broadcast(sync: true);
    final dispatched = <KeyEvent>[];

    final bridge = DesktopGamepadBridge(
      events: events.stream,
      connectionEvents: connections.stream,
      listGamepads: () async => const <GamepadController>[],
      dispatchKeyEvent: (event) {
        dispatched.add(event);
        return true;
      },
    );
    bridge.start();

    events.add(_btn(GamepadButton.dpadUp, pressed: true));
    expect(dispatched, hasLength(1));
    expect(bridge.pressedLogicalKeys, {LogicalKeyboardKey.arrowUp});

    // Window loses focus -> releases held key and ignores subsequent input.
    bridge.onWindowBlur();
    expect(bridge.pressedLogicalKeys, isEmpty);
    expect(dispatched, hasLength(2));
    expect(dispatched.last, isA<KeyUpEvent>());
    expect(dispatched.last.logicalKey, LogicalKeyboardKey.arrowUp);

    dispatched.clear();
    events.add(_btn(GamepadButton.a, pressed: true));
    events.add(_axis(GamepadAxis.leftStickX, 0.9));
    expect(dispatched, isEmpty);

    // Window regains focus -> input works again.
    bridge.onWindowFocus();
    events.add(_btn(GamepadButton.a, pressed: true));
    expect(dispatched, hasLength(1));
    expect(dispatched.single.logicalKey, LogicalKeyboardKey.gameButtonA);

    // App goes inactive/background -> releases held key and ignores input.
    bridge.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(dispatched, hasLength(2));
    expect(dispatched.last, isA<KeyUpEvent>());
    dispatched.clear();
    events.add(_btn(GamepadButton.b, pressed: true));
    expect(dispatched, isEmpty);

    // Resumed -> input works again.
    bridge.didChangeAppLifecycleState(AppLifecycleState.resumed);
    events.add(_btn(GamepadButton.b, pressed: true));
    expect(dispatched, hasLength(1));
    expect(dispatched.single.logicalKey, LogicalKeyboardKey.gameButtonB);

    await bridge.dispose();
    await events.close();
    await connections.close();
  });
}
