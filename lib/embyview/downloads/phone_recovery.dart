import 'dart:async';

/// Foreground phone recovery cannot inspect the offline rows until the
/// scoped repository and hook have been installed. Both entry points join it.
class PhoneRecoveryBarrier {
  final _installed = Completer<void>();
  Future<void>? _recovery;
  bool _abandoned = false;
  bool get abandoned => _abandoned;

  void abandonBeforeInstall() {
    if (_installed.isCompleted) return;
    _abandoned = true;
    _installed.complete();
  }

  void install() {
    if (!_installed.isCompleted) _installed.complete();
  }

  Future<void> run(Future<void> Function() recover) =>
      _recovery ??= _installed.future.then((_) async {
        if (!_abandoned) await recover();
      });
}
