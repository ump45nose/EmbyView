import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';

/// Detects held directional keys / rapid repeats to defer intermediate artwork
/// fetches and coalesce stage switches until release + [stageSettleDelay].
class EvTvHoldScrollController extends ChangeNotifier {
  EvTvHoldScrollController({
    this.stageSettleDelay = const Duration(milliseconds: 300),
    this.rapidKeyThreshold = const Duration(milliseconds: 280),
    this.safetyReleaseDelay = const Duration(milliseconds: 260),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration stageSettleDelay, rapidKeyThreshold, safetyReleaseDelay;
  final DateTime Function() _clock;
  final Set<LogicalKeyboardKey> _held = {};
  final ValueNotifier<bool> _fastScrolling = ValueNotifier<bool>(false);
  DateTime? _lastDirAt;
  Timer? _safetyTimer, _stageTimer;
  bool _sawRepeat = false, _hasPending = false, _disposed = false;
  Object? _pendingStageItem, _settledStageItem;
  int _stageCommitCount = 0;

  bool get isFastScrolling => _fastScrolling.value;
  ValueListenable<bool> get fastScrollingListenable => _fastScrolling;
  Object? get pendingStageItem => _pendingStageItem;
  Object? get settledStageItem => _settledStageItem;
  int get stageCommitCount => _stageCommitCount;

  bool handleKeyEvent(KeyEvent event) {
    if (_disposed || !EvTvGamepadMapper.isDirectionalKey(event.logicalKey)) return false;
    final now = _clock();
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final isRepeat = event is KeyRepeatEvent;
      if (isRepeat) _sawRepeat = true;
      final rapid = isRepeat || (_lastDirAt != null && now.difference(_lastDirAt!) <= rapidKeyThreshold);
      _lastDirAt = now; _held.add(event.logicalKey); _stageTimer?.cancel();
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

  void reportStageCandidate(Object? item, {bool immediate = false}) {
    if (_disposed) return;
    _pendingStageItem = item; _stageTimer?.cancel();
    if (immediate) { _hasPending = false; _commit(item); return; }
    _hasPending = true;
    if (!isFastScrolling) _scheduleCommit();
  }

  void resetHold() {
    if (_disposed) return;
    _held.clear(); _sawRepeat = false; _safetyTimer?.cancel(); _safetyTimer = null; _setFast(false);
    if (_hasPending) _scheduleCommit();
  }

  void _setFast(bool next) {
    if (_fastScrolling.value == next) return;
    _fastScrolling.value = next;
    if (next) _stageTimer?.cancel();
    notifyListeners();
  }

  void _scheduleCommit() {
    _stageTimer?.cancel();
    _stageTimer = Timer(stageSettleDelay, () {
      if (_disposed || isFastScrolling || !_hasPending) return;
      _hasPending = false; _commit(_pendingStageItem);
    });
  }

  void _commit(Object? item) {
    if (_settledStageItem == item) return;
    _settledStageItem = item; _stageCommitCount++; notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _safetyTimer?.cancel();
    _stageTimer?.cancel();
    _fastScrolling.dispose();
    super.dispose();
  }
}

/// Exposes [EvTvHoldScrollController] to descendant rails, artwork, and stages.
class EvTvHoldScrollScope extends InheritedNotifier<EvTvHoldScrollController> {
  const EvTvHoldScrollScope({super.key, required EvTvHoldScrollController controller, required super.child})
    : super(notifier: controller);

  static EvTvHoldScrollController? maybeOf(BuildContext context, {bool listen = true}) =>
      (listen ? context.dependOnInheritedWidgetOfExactType<EvTvHoldScrollScope>() : context.getInheritedWidgetOfExactType<EvTvHoldScrollScope>())?.notifier;
}
