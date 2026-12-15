import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Scoped guard for Android TV's delayed duplicate `onBackPressed()` delivered
/// after closing the legacy layered `tvPlayer`.
///
/// Outside an active `tvPlayer` session and its brief post-close grace window,
/// [blocking] is `false`, so direct sub-routes (e.g. `/embyview/detail/:id`,
/// `/embyview/wall`, `/embyview/person/:id`) keep `PopScope(canPop: true)` and
/// pop normally via `Navigator.maybePop`.
class AndroidTvPlayerBackGuard extends ChangeNotifier {
  AndroidTvPlayerBackGuard({
    this.graceDuration = const Duration(milliseconds: 2000),
  });

  final Duration graceDuration;

  int _openPlayers = 0;
  bool _inGraceWindow = false;
  bool _allowBlockedPop = false;
  bool _poppedInBlockedCallback = false;
  bool _disposed = false;
  bool _notifyScheduled = false;
  Timer? _graceTimer;

  bool get blocking => _openPlayers > 0 || _inGraceWindow;

  void _notifySafe() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_notifyScheduled) return;
      _notifyScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _notifyScheduled = false;
        if (!_disposed) notifyListeners();
      });
      return;
    }
    notifyListeners();
  }

  void onPlayerOpened() {
    final wasBlocking = blocking;
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGraceWindow = false;
    _allowBlockedPop = false;
    _openPlayers++;
    if (!wasBlocking) _notifySafe();
  }

  void onPlayerClosed() {
    if (_openPlayers > 0) _openPlayers--;
    if (_openPlayers > 0) return;
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGraceWindow = true;
    _allowBlockedPop = false;
    _graceTimer = Timer(graceDuration, () {
      _graceTimer = null;
      if (!_inGraceWindow) return;
      _inGraceWindow = false;
      _notifySafe();
    });
    _notifySafe();
  }

  /// Consumes the single delayed duplicate `onBackPressed()` after exiting
  /// `tvPlayer`, immediately restoring `canPop: true` for subsequent Back presses.
  void consumeDuplicateBack() {
    if (!_inGraceWindow) return;
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGraceWindow = false;
    notifyListeners();
  }

  /// Clears any pending post-close grace window (e.g. before an intentional
  /// `Navigator.maybePop` triggered by user Back input).
  ///
  /// Also arms a one-shot pass-through so a same-frame `Navigator.maybePop`
  /// (before `PopScope` rebuilds with `canPop: true`) is forwarded to
  /// `Navigator.pop` by [AndroidTvPlayerBackGuardScope].
  void clear() {
    final wasBlocking = blocking;
    _graceTimer?.cancel();
    _graceTimer = null;
    _inGraceWindow = false;
    if (!blocking) {
      _allowBlockedPop = true;
    }
    if (wasBlocking && !blocking) notifyListeners();
  }

  /// Handles a blocked `PopScope` invocation (`didPop == false`).
  ///
  /// Returns `true` when the pop was intentionally initiated after [clear] in
  /// the same frame (before `PopScope` rebuilt with `canPop: true`), signaling
  /// the caller to invoke `Navigator.pop` immediately. Otherwise consumes the
  /// single delayed duplicate `onBackPressed()` and returns `false`.
  bool handleBlockedPop() {
    if (_allowBlockedPop) {
      _allowBlockedPop = false;
      _poppedInBlockedCallback = true;
      return true;
    }
    consumeDuplicateBack();
    return false;
  }

  /// Clears the one-shot pass-through marker once a pop has already succeeded
  /// through `PopScope(canPop: true)`.
  void clearPendingIntentionalPop() {
    _allowBlockedPop = false;
  }

  /// Clears the post-close grace window and pops [navigator], working even when
  /// invoked in the same frame before `PopScope` rebuilds.
  Future<bool> clearAndMaybePop(NavigatorState navigator) async {
    clear();
    _poppedInBlockedCallback = false;
    try {
      final popped = await navigator.maybePop();
      return popped || _poppedInBlockedCallback;
    } finally {
      _allowBlockedPop = false;
      _poppedInBlockedCallback = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyScheduled = false;
    _graceTimer?.cancel();
    _graceTimer = null;
    _allowBlockedPop = false;
    _poppedInBlockedCallback = false;
    super.dispose();
  }
}

/// Wraps a route subtree with [PopScope] driven by [AndroidTvPlayerBackGuard].
///
/// Absorbs a delayed duplicate `onBackPressed()` after exiting `tvPlayer`,
/// while allowing same-frame intentional pops initiated after
/// [AndroidTvPlayerBackGuard.clear] without waiting for a rebuild frame.
class AndroidTvPlayerBackGuardScope extends StatelessWidget {
  const AndroidTvPlayerBackGuardScope({
    super.key,
    required this.guard,
    required this.child,
    this.enabled = true,
  });

  final AndroidTvPlayerBackGuard guard;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return ListenableBuilder(
      listenable: guard,
      builder: (context, child) => PopScope(
        canPop: !guard.blocking,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            guard.clearPendingIntentionalPop();
            return;
          }
          if (guard.handleBlockedPop() &&
              context.mounted &&
              Navigator.canPop(context)) {
            Navigator.of(context).pop();
          }
        },
        child: child!,
      ),
      child: child,
    );
  }
}

final AndroidTvPlayerBackGuard androidTvPlayerBackGuard =
    AndroidTvPlayerBackGuard();
