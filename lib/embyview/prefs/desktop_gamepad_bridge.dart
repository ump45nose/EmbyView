import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gamepads/gamepads.dart';
import 'package:window_manager/window_manager.dart';

import '../../util/focus/gamepad/gamepad_suppressor.dart';
import '../contracts/host.dart';

/// Identifies the button glyph profile for a desktop gamepad.
///
/// Matches Sony USB vendor ID (`0x054C`) or PlayStation/DualSense keywords to
/// [EvGamepadProfile.ds5], and Microsoft (`0x045E`) or Xbox keywords to
/// [EvGamepadProfile.xbox]. When neither vendor ID nor name identifies a known
/// family, defaults to [EvGamepadProfile.ds5] under the `SOFALUD` launcher and
/// [EvGamepadProfile.xbox] otherwise.
EvGamepadProfile resolveGamepadProfile({
  int? vendorId,
  String? name,
  String? launcherName,
}) {
  final explicit = _matchExplicitGamepadProfile(vendorId: vendorId, name: name);
  if (explicit != null) return explicit;
  return _defaultProfileForLauncher(launcherName);
}

EvGamepadProfile? _matchExplicitGamepadProfile({
  int? vendorId,
  String? name,
}) {
  if (vendorId == 0x054C) return EvGamepadProfile.ds5;
  if (vendorId == 0x045E) return EvGamepadProfile.xbox;
  final lower = name?.toLowerCase() ?? '';
  if (lower.isEmpty) return null;
  for (final token in _ds5BrandTokens) {
    if (lower.contains(token)) return EvGamepadProfile.ds5;
  }
  for (final token in _xboxNameTokens) {
    if (lower.contains(token)) return EvGamepadProfile.xbox;
  }
  if (lower.contains('wireless controller')) {
    return EvGamepadProfile.ds5;
  }
  return null;
}

EvGamepadProfile _defaultProfileForLauncher(String? launcherName) =>
    launcherName?.trim().toLowerCase() == 'sofalud'
        ? EvGamepadProfile.ds5
        : EvGamepadProfile.xbox;

const List<String> _ds5BrandTokens = <String>[
  'dualsense',
  'dualshock',
  'playstation',
  'ps5',
  'ps4',
  'sony',
];

const List<String> _xboxNameTokens = <String>[
  'xbox',
  'xinput',
  'microsoft',
];

@immutable
class DesktopGamepadState {
  const DesktopGamepadState({
    required this.connected,
    required this.profile,
  });

  final bool connected;
  final EvGamepadProfile profile;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesktopGamepadState &&
          other.connected == connected &&
          other.profile == profile;

  @override
  int get hashCode => Object.hash(connected, profile);
}

enum _DesktopPadKey {
  up,
  down,
  left,
  right,
  a,
  b,
  x,
  y,
  start,
  select,
  leftBumper,
  rightBumper,
}

/// Bridges `package:gamepads` input inside the Flutter desktop app into the
/// [LogicalKeyboardKey]s recognized by the shared focus key map.
///
/// Suppresses Moonfin's upstream 3-button `GamepadNavigationScope` via
/// [GamepadSuppressor] while running, tracks active connections and DS5/Xbox
/// profiles, and gates all input on window focus and resumed app lifecycle.
class DesktopGamepadBridge with WindowListener, WidgetsBindingObserver {
  DesktopGamepadBridge({
    Stream<NormalizedGamepadEvent>? events,
    Stream<GamepadConnectionEvent>? connectionEvents,
    Future<List<GamepadController>> Function()? listGamepads,
    bool Function(KeyEvent event)? dispatchKeyEvent,
    String? launcherName,
    this.onGamepadInput,
    Duration initialRepeatDelay = defaultInitialRepeatDelay,
    Duration subsequentRepeatDelay = defaultSubsequentRepeatDelay,
    double deadzone = defaultDeadzone,
  }) : _events = events,
       _connectionEvents = connectionEvents,
       _listGamepads = listGamepads,
       _dispatchKeyEvent = dispatchKeyEvent,
       _launcherName = launcherName,
       _initialRepeatDelay = initialRepeatDelay,
       _subsequentRepeatDelay = subsequentRepeatDelay,
       _deadzone = deadzone {
    _state = DesktopGamepadState(
      connected: false,
      profile: _defaultProfileForLauncher(launcherName),
    );
  }

  static const double defaultDeadzone = 0.5;
  static const Duration defaultInitialRepeatDelay = Duration(milliseconds: 450);
  static const Duration defaultSubsequentRepeatDelay = Duration(
    milliseconds: 150,
  );

  /// Distinct private-use USB HID usage range so synthetic desktop gamepad
  /// events never collide with physical keys or [GamepadKeySynthesizer].
  static const int _physicalBase = 0x0FF00201;

  static const Map<_DesktopPadKey, LogicalKeyboardKey> _logicalKeys = {
    _DesktopPadKey.up: LogicalKeyboardKey.arrowUp,
    _DesktopPadKey.down: LogicalKeyboardKey.arrowDown,
    _DesktopPadKey.left: LogicalKeyboardKey.arrowLeft,
    _DesktopPadKey.right: LogicalKeyboardKey.arrowRight,
    _DesktopPadKey.a: LogicalKeyboardKey.gameButtonA,
    _DesktopPadKey.b: LogicalKeyboardKey.gameButtonB,
    _DesktopPadKey.x: LogicalKeyboardKey.gameButtonX,
    _DesktopPadKey.y: LogicalKeyboardKey.gameButtonY,
    _DesktopPadKey.start: LogicalKeyboardKey.gameButtonStart,
    _DesktopPadKey.select: LogicalKeyboardKey.gameButtonSelect,
    _DesktopPadKey.leftBumper: LogicalKeyboardKey.gameButtonLeft1,
    _DesktopPadKey.rightBumper: LogicalKeyboardKey.gameButtonRight1,
  };

  final Stream<NormalizedGamepadEvent>? _events;
  final Stream<GamepadConnectionEvent>? _connectionEvents;
  final Future<List<GamepadController>> Function()? _listGamepads;
  final bool Function(KeyEvent event)? _dispatchKeyEvent;
  final VoidCallback? onGamepadInput;
  final Duration _initialRepeatDelay;
  final Duration _subsequentRepeatDelay;
  final double _deadzone;

  final Stopwatch _clock = Stopwatch()..start();
  final StreamController<DesktopGamepadState> _stateChanges =
      StreamController<DesktopGamepadState>.broadcast(sync: true);
  final Map<String, ({String name, int? vendorId})> _connected =
      <String, ({String name, int? vendorId})>{};
  final Set<String> _disconnectedIds = <String>{};
  final Map<GamepadAxis, int> _axisDirection = <GamepadAxis, int>{};
  final Set<_DesktopPadKey> _held = <_DesktopPadKey>{};
  final Map<_DesktopPadKey, Timer> _repeatTimers = <_DesktopPadKey, Timer>{};

  StreamSubscription<NormalizedGamepadEvent>? _eventSub;
  StreamSubscription<GamepadConnectionEvent>? _connectionSub;

  String? _launcherName;
  late DesktopGamepadState _state;
  bool _started = false;
  bool _disposed = false;
  bool _windowFocused = true;
  bool _lifecycleResumed = true;

  DesktopGamepadState get state => _state;
  Stream<DesktopGamepadState> get changes => _stateChanges.stream;
  bool get isActive => _started && !_disposed && _windowFocused && _lifecycleResumed;

  @visibleForTesting
  Set<LogicalKeyboardKey> get pressedLogicalKeys =>
      Set<LogicalKeyboardKey>.unmodifiable(_held.map((k) => _logicalKeys[k]!));

  void start() {
    if (_started || _disposed) return;
    _started = true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _lifecycleResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    GamepadSuppressor.push();
    WidgetsBinding.instance.addObserver(this);
    windowManager.addListener(this);
    _eventSub = (_events ?? Gamepads.normalizedEvents).listen(
      _onGamepadEvent,
      onError: (Object _) {},
    );
    _connectionSub = (_connectionEvents ?? Gamepads.connectionEvents).listen(
      _onConnectionEvent,
      onError: (Object _) {},
    );
    unawaited(_probeInitialGamepads());
  }

  void updateLauncherName(String? launcherName) {
    if (_launcherName == launcherName) return;
    _launcherName = launcherName;
    _recomputeState();
  }

  Future<void> _probeInitialGamepads() async {
    try {
      final controllers = await (_listGamepads ?? Gamepads.list)();
      try {
        if (!_disposed) {
          for (final controller in controllers) {
            if (_disconnectedIds.contains(controller.id)) continue;
            _connected[controller.id] = (
              name: controller.name,
              vendorId: controller.vendorId,
            );
          }
          _recomputeState();
        }
      } finally {
        for (final controller in controllers) {
          try {
            await controller.dispose();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> _enrichVendorId(String gamepadId) async {
    try {
      final controllers = await (_listGamepads ?? Gamepads.list)();
      try {
        if (_disposed) return;
        for (final controller in controllers) {
          if (controller.id == gamepadId && _connected.containsKey(gamepadId)) {
            _connected[gamepadId] = (
              name: controller.name.isNotEmpty
                  ? controller.name
                  : _connected[gamepadId]!.name,
              vendorId: controller.vendorId,
            );
            _recomputeState();
            break;
          }
        }
      } finally {
        for (final controller in controllers) {
          try {
            await controller.dispose();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  void _onConnectionEvent(GamepadConnectionEvent event) {
    if (_disposed) return;
    switch (event.type) {
      case GamepadConnectionEventType.connected:
        _disconnectedIds.remove(event.gamepadId);
        final existingVendor = _connected[event.gamepadId]?.vendorId;
        _connected[event.gamepadId] = (
          name: event.name,
          vendorId: existingVendor,
        );
        _recomputeState();
        if (_matchExplicitGamepadProfile(
              vendorId: existingVendor,
              name: event.name,
            ) ==
            null) {
          unawaited(_enrichVendorId(event.gamepadId));
        }
      case GamepadConnectionEventType.disconnected:
        _disconnectedIds.add(event.gamepadId);
        _connected.remove(event.gamepadId);
        releaseAll();
        _recomputeState();
    }
  }

  void _recomputeState() {
    if (_disposed) return;
    EvGamepadProfile? matched;
    final entries = _connected.values.toList(growable: false);
    for (var i = entries.length - 1; i >= 0; i--) {
      final device = entries[i];
      matched = _matchExplicitGamepadProfile(
        vendorId: device.vendorId,
        name: device.name,
      );
      if (matched != null) break;
    }
    final next = DesktopGamepadState(
      connected: _connected.isNotEmpty,
      profile: matched ?? _defaultProfileForLauncher(_launcherName),
    );
    if (next == _state) return;
    _state = next;
    if (!_stateChanges.isClosed) {
      _stateChanges.add(next);
    }
  }

  @override
  void onWindowFocus() {
    _windowFocused = true;
  }

  @override
  void onWindowBlur() {
    _windowFocused = false;
    releaseAll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _lifecycleResumed = resumed;
    if (!resumed) {
      releaseAll();
    }
  }

  void _onGamepadEvent(NormalizedGamepadEvent event) {
    if (!isActive) return;
    final button = event.button;
    if (button != null) {
      final key = _keyForButton(button);
      if (key == null) return;
      final pressed = event.value != 0;
      if (pressed) {
        onGamepadInput?.call();
        _press(key, repeat: _isDirectional(key));
      } else {
        _release(key);
      }
      return;
    }
    final axis = event.axis;
    if (axis == null ||
        (axis != GamepadAxis.leftStickX && axis != GamepadAxis.leftStickY)) {
      return;
    }
    final direction = _quantiseAxis(event.value);
    final previous = _axisDirection[axis] ?? 0;
    if (direction == previous) return;
    _axisDirection[axis] = direction;

    final (negative, positive) = axis == GamepadAxis.leftStickX
        ? (_DesktopPadKey.left, _DesktopPadKey.right)
        : (_DesktopPadKey.down, _DesktopPadKey.up);
    if (previous == -1) _release(negative);
    if (previous == 1) _release(positive);
    if (direction != 0) {
      onGamepadInput?.call();
    }
    if (direction == -1) _press(negative, repeat: true);
    if (direction == 1) _press(positive, repeat: true);
  }

  int _quantiseAxis(double value) => value > _deadzone
      ? 1
      : value < -_deadzone
          ? -1
          : 0;

  _DesktopPadKey? _keyForButton(GamepadButton button) => switch (button) {
    GamepadButton.dpadUp => _DesktopPadKey.up,
    GamepadButton.dpadDown => _DesktopPadKey.down,
    GamepadButton.dpadLeft => _DesktopPadKey.left,
    GamepadButton.dpadRight => _DesktopPadKey.right,
    GamepadButton.a => _DesktopPadKey.a,
    GamepadButton.b => _DesktopPadKey.b,
    GamepadButton.x => _DesktopPadKey.x,
    GamepadButton.y => _DesktopPadKey.y,
    GamepadButton.start => _DesktopPadKey.start,
    GamepadButton.back || GamepadButton.touchpad => _DesktopPadKey.select,
    GamepadButton.leftBumper => _DesktopPadKey.leftBumper,
    GamepadButton.rightBumper => _DesktopPadKey.rightBumper,
    _ => null,
  };

  bool _isDirectional(_DesktopPadKey key) => switch (key) {
    _DesktopPadKey.up ||
    _DesktopPadKey.down ||
    _DesktopPadKey.left ||
    _DesktopPadKey.right => true,
    _ => false,
  };

  void _press(_DesktopPadKey key, {required bool repeat}) {
    if (!_held.add(key)) return;
    _emit(key, _PadEventKind.down);
    if (repeat) {
      _repeatTimers[key]?.cancel();
      _repeatTimers[key] = Timer(_initialRepeatDelay, () => _onRepeat(key));
    }
  }

  void _onRepeat(_DesktopPadKey key) {
    if (!isActive || !_held.contains(key)) return;
    _emit(key, _PadEventKind.repeat);
    _repeatTimers[key] = Timer(_subsequentRepeatDelay, () => _onRepeat(key));
  }

  void _release(_DesktopPadKey key) {
    _repeatTimers.remove(key)?.cancel();
    if (!_held.remove(key)) return;
    _emit(key, _PadEventKind.up);
  }

  void releaseAll() {
    for (final timer in _repeatTimers.values) {
      timer.cancel();
    }
    _repeatTimers.clear();
    _axisDirection.clear();
    for (final key in _held.toList(growable: false)) {
      _held.remove(key);
      _emit(key, _PadEventKind.up);
    }
  }

  bool _emit(_DesktopPadKey key, _PadEventKind kind) {
    final physical = PhysicalKeyboardKey(_physicalBase + key.index);
    final logical = _logicalKeys[key]!;
    final time = _clock.elapsed;
    final event = switch (kind) {
      _PadEventKind.down => KeyDownEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: time,
      ),
      _PadEventKind.repeat => KeyRepeatEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: time,
      ),
      _PadEventKind.up => KeyUpEvent(
        physicalKey: physical,
        logicalKey: logical,
        timeStamp: time,
      ),
    };
    final override = _dispatchKeyEvent;
    if (override != null) return override(event);
    if (HardwareKeyboard.instance.handleKeyEvent(event)) return true;
    // ignore: deprecated_member_use
    return ServicesBinding.instance.keyEventManager.keyMessageHandler?.call(
          // ignore: deprecated_member_use
          KeyMessage([event], null),
        ) ??
        false;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    releaseAll();
    if (_started) {
      _started = false;
      windowManager.removeListener(this);
      WidgetsBinding.instance.removeObserver(this);
      GamepadSuppressor.pop();
    }
    await _eventSub?.cancel();
    _eventSub = null;
    await _connectionSub?.cancel();
    _connectionSub = null;
    await _stateChanges.close();
  }
}

enum _PadEventKind { down, repeat, up }
