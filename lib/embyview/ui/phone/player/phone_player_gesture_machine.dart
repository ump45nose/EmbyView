import 'dart:math';

enum PlayerGesturePhase {
  idle,
  pressed,
  waiting,
  second,
  bar,
  horizontal,
  brightness,
  volume,
}

enum PlayerGestureAction {
  none,
  pass,
  capture,
  toggle,
  revert,
  revertBack,
  revertForward,
  startBar,
  updateBar,
  startHorizontal,
  updateHorizontal,
  commit,
  cancelScrub,
  startBrightness,
  brightness,
  startVolume,
  volume,
  endLevel,
}

/// One pointer owns the gesture until release. Coordinates are player-local,
/// times are monotonic milliseconds. Only [PlayerGesturePhase.waiting] owns a double-tap window.
class PlayerGestureMachine {
  PlayerGestureMachine({
    required this.doubleTapSlop,
    required this.touchSlop,
    required this._locked,
    required this._seekable,
  });

  static const window = Duration(milliseconds: 260);
  final double doubleTapSlop;
  final double touchSlop;
  bool _locked;
  bool _seekable;
  bool _inPip = false;
  bool _disposed = false;
  PlayerGesturePhase _phase = PlayerGesturePhase.idle;
  PlayerGesturePhase get phase => _phase;
  bool get scrubbing =>
      _phase == PlayerGesturePhase.bar ||
      _phase == PlayerGesturePhase.horizontal;
  int? _pointer;
  Point<double>? _origin;
  int? _firstUp;
  Rectangle<double>? _bar;
  Rectangle<double>? get activeBar => _bar;

  // The move crossing touch slop may be the only one before release. Include
  // sub-threshold moves too, so event coalescing doesn't change the distance.
  double _initialDragDelta = 0;
  double get initialDragDelta => _initialDragDelta;

  /// Hit testing may be speculative. Only a real down consumes the window.
  PlayerGestureAction route(Point<double> at, int ms) =>
      _phase == PlayerGesturePhase.waiting &&
          ms - _firstUp! <= window.inMilliseconds &&
          _origin!.distanceTo(at) <= doubleTapSlop
      ? PlayerGestureAction.capture
      : PlayerGestureAction.pass;

  PlayerGestureAction down(
    int pointer,
    Point<double> at,
    int ms, {
    bool control = false,
    Rectangle<double>? bar,
  }) {
    if (_disposed || _inPip) return PlayerGestureAction.none;
    if (_pointer != null) {
      return control ? PlayerGestureAction.pass : PlayerGestureAction.none;
    }
    final second = route(at, ms) == PlayerGestureAction.capture;
    _reset();
    if (control && !second) return PlayerGestureAction.pass;
    _phase = second ? PlayerGesturePhase.second : PlayerGesturePhase.pressed;
    _pointer = pointer;
    _origin = at;
    if (bar != null && bar.width > 0 && bar.containsPoint(at)) _bar = bar;
    return PlayerGestureAction.capture;
  }

  PlayerGestureAction move(
    int pointer,
    Point<double> at, {
    required double width,
  }) {
    if (_pointer != pointer) return PlayerGestureAction.none;
    switch (_phase) {
      case PlayerGesturePhase.bar:
        return PlayerGestureAction.updateBar;
      case PlayerGesturePhase.horizontal:
        return PlayerGestureAction.updateHorizontal;
      case PlayerGesturePhase.brightness:
        return PlayerGestureAction.brightness;
      case PlayerGesturePhase.volume:
        return PlayerGestureAction.volume;
      case PlayerGesturePhase.idle:
      case PlayerGesturePhase.waiting:
        return PlayerGestureAction.none;
      case PlayerGesturePhase.pressed:
      case PlayerGesturePhase.second:
        final start = _origin!;
        if (start.distanceTo(at) <= touchSlop) return PlayerGestureAction.none;
        final bar = _bar;
        final horizontal = (at.x - start.x).abs() >= (at.y - start.y).abs();
        // End the tap before considering any blocked drag or choosing an axis.
        _reset();
        if (_locked || (!_seekable && (bar != null || horizontal))) {
          return PlayerGestureAction.none;
        }
        _pointer = pointer;
        if (bar != null) {
          _bar = bar;
          _phase = PlayerGesturePhase.bar;
          return PlayerGestureAction.startBar;
        }
        _initialDragDelta = horizontal ? at.x - start.x : at.y - start.y;
        if (horizontal) {
          _phase = PlayerGesturePhase.horizontal;
          return PlayerGestureAction.startHorizontal;
        }
        if (start.x < width / 2) {
          _phase = PlayerGesturePhase.brightness;
          return PlayerGestureAction.startBrightness;
        }
        _phase = PlayerGesturePhase.volume;
        return PlayerGestureAction.startVolume;
    }
  }

  PlayerGestureAction up(
    int pointer,
    Point<double> at,
    int ms, {
    required double width,
  }) {
    if (_pointer != pointer) return PlayerGestureAction.none;
    final previous = _phase;
    _reset();
    switch (previous) {
      case PlayerGesturePhase.pressed:
        _phase = PlayerGesturePhase.waiting;
        _origin = at;
        _firstUp = ms;
        return PlayerGestureAction.toggle;
      case PlayerGesturePhase.second:
        if (_locked) return PlayerGestureAction.revert;
        return at.x < width / 2
            ? PlayerGestureAction.revertBack
            : PlayerGestureAction.revertForward;
      case PlayerGesturePhase.bar:
      case PlayerGesturePhase.horizontal:
        return PlayerGestureAction.commit;
      case PlayerGesturePhase.volume:
      case PlayerGesturePhase.brightness:
        return PlayerGestureAction.endLevel;
      case PlayerGesturePhase.idle:
      case PlayerGesturePhase.waiting:
        return PlayerGestureAction.none;
    }
  }

  PlayerGestureAction interrupt() => _reset();
  PlayerGestureAction timeout() => _phase == PlayerGesturePhase.waiting
      ? _reset()
      : PlayerGestureAction.none;
  PlayerGestureAction cancel(int pointer) =>
      _pointer == pointer ? _reset() : PlayerGestureAction.none;

  PlayerGestureAction lockChanged(bool locked) {
    _locked = locked;
    return _reset();
  }

  PlayerGestureAction seekableChanged(bool seekable) {
    _seekable = seekable;
    return seekable ? PlayerGestureAction.none : _reset();
  }

  PlayerGestureAction pipChanged(bool inPip) {
    _inPip = inPip;
    return _reset();
  }

  // Buffering changes playback feedback only. Keep the pointer and deadline.
  PlayerGestureAction bufferingChanged(bool buffering) =>
      PlayerGestureAction.none;

  PlayerGestureAction dispose() {
    _disposed = true;
    return _reset();
  }

  PlayerGestureAction _reset() {
    final action = switch (_phase) {
      PlayerGesturePhase.bar ||
      PlayerGesturePhase.horizontal => PlayerGestureAction.cancelScrub,
      PlayerGesturePhase.brightness ||
      PlayerGesturePhase.volume => PlayerGestureAction.endLevel,
      _ => PlayerGestureAction.none,
    };
    _phase = PlayerGesturePhase.idle;
    _pointer = null;
    _origin = null;
    _firstUp = null;
    _bar = null;
    _initialDragDelta = 0;
    return action;
  }
}
