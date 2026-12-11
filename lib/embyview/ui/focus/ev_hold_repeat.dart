import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';

/// Detects held directional keys and rapid key repeats so shelves and pages
/// can defer heavy work until navigation settles.
class EvKeyHoldController extends ChangeNotifier {
  EvKeyHoldController({
    this.rapidKeyThreshold = const Duration(milliseconds: 280),
    this.safetyReleaseDelay = const Duration(milliseconds: 260),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration rapidKeyThreshold;
  final Duration safetyReleaseDelay;
  final DateTime Function() _clock;
  final Set<LogicalKeyboardKey> _held = {};
  final ValueNotifier<bool> _fastScrolling = ValueNotifier<bool>(false);
  DateTime? _lastDirAt;
  Timer? _safetyTimer;
  bool _sawRepeat = false;
  bool _disposed = false;

  bool get isFastScrolling => _fastScrolling.value;
  ValueListenable<bool> get fastScrollingListenable => _fastScrolling;

  bool handleKeyEvent(KeyEvent event) {
    if (_disposed || !EvKeyMapper.isDirectionalKey(event.logicalKey)) {
      return false;
    }
    final now = _clock();
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final isRepeat = event is KeyRepeatEvent;
      if (isRepeat) _sawRepeat = true;
      final rapid =
          isRepeat ||
          (_lastDirAt != null &&
              now.difference(_lastDirAt!) <= rapidKeyThreshold);
      _lastDirAt = now;
      _held.add(event.logicalKey);
      if (rapid) _setFast(true);
      _safetyTimer?.cancel();
      if (isFastScrolling || _held.isNotEmpty) {
        _safetyTimer = Timer(safetyReleaseDelay, resetHold);
      }
    } else if (event is KeyUpEvent) {
      _held.remove(event.logicalKey);
      if (_held.isEmpty) {
        if (!isFastScrolling) {
          _safetyTimer?.cancel();
          _safetyTimer = null;
          _sawRepeat = false;
        } else if (_sawRepeat) {
          resetHold();
        }
      }
    }
    return false;
  }

  void resetHold() {
    if (_disposed) return;
    _held.clear();
    _sawRepeat = false;
    _safetyTimer?.cancel();
    _safetyTimer = null;
    _setFast(false);
  }

  void _setFast(bool next) {
    if (_fastScrolling.value == next) return;
    _fastScrolling.value = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _safetyTimer?.cancel();
    _fastScrolling.dispose();
    super.dispose();
  }
}

/// Exposes [EvKeyHoldController] to descendant widgets.
class EvKeyHoldScope extends InheritedNotifier<EvKeyHoldController> {
  const EvKeyHoldScope({
    super.key,
    required EvKeyHoldController controller,
    required super.child,
  }) : super(notifier: controller);

  static EvKeyHoldController? maybeOf(
    BuildContext context, {
    bool listen = true,
  }) =>
      (listen
              ? context.dependOnInheritedWidgetOfExactType<EvKeyHoldScope>()
              : context.getInheritedWidgetOfExactType<EvKeyHoldScope>())
          ?.notifier;
}

/// Distinguishes a short back press from a long-press back ("return to Home").
///
/// Verified against Google TV `goBack` repeat events (B0): starts a hold timer
/// on [KeyDownEvent], keeps it running across [KeyRepeatEvent], fires
/// [onLongPress] once when [holdDuration] elapses, and only invokes
/// [onShortPress] on [KeyUpEvent] if [onLongPress] has not fired.
class EvBackHoldDetector {
  EvBackHoldDetector({
    this.holdDuration = const Duration(milliseconds: 650),
    this.onShortPress,
    this.onLongPress,
  });

  final Duration holdDuration;
  final VoidCallback? onShortPress;
  final VoidCallback? onLongPress;

  LogicalKeyboardKey? _activeKey;
  Timer? _timer;
  bool _longTriggered = false;
  bool _disposed = false;

  bool get isHolding => _activeKey != null;

  bool handleKeyEvent(KeyEvent event, {bool isEditingText = false}) {
    if (_disposed) return false;
    if (!EvKeyMapper.isBackKey(event.logicalKey, isEditingText: isEditingText)) {
      return false;
    }
    if (event is KeyDownEvent) {
      if (_activeKey == event.logicalKey) return true;
      _activeKey = event.logicalKey;
      _longTriggered = false;
      _timer?.cancel();
      _timer = Timer(holdDuration, () {
        if (_disposed || _activeKey == null || _longTriggered) return;
        _longTriggered = true;
        onLongPress?.call();
      });
      return true;
    }
    if (event is KeyRepeatEvent) {
      return _activeKey == event.logicalKey;
    }
    if (event is KeyUpEvent) {
      if (_activeKey != event.logicalKey) return false;
      final wasLong = _longTriggered;
      cancel();
      if (!wasLong) {
        onShortPress?.call();
      }
      return true;
    }
    return false;
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _activeKey = null;
    _longTriggered = false;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
