import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

/// Carry the ordinary HTTP engine's offset and If-Range validator together.
/// The caller holds the current job lease and checks the media source.
void adoptPhonePartial(
  String oldPath,
  String newPath, {
  required int expectedSize,
}) {
  final draft = File('$oldPath.partial');
  final checkpoint = File('${draft.path}.resume.json');
  if (!draft.existsSync() || !checkpoint.existsSync()) return;
  final bytes = draft.lengthSync();
  if (bytes <= 0 || bytes > expectedSize) return;
  try {
    final record = jsonDecode(checkpoint.readAsStringSync());
    if (record is! Map || record['total'] != expectedSize) return;
  } on FormatException {
    return;
  }
  if (bytes == expectedSize) {
    draft.renameSync(newPath);
    checkpoint.deleteSync();
    return;
  }
  checkpoint.renameSync('$newPath.partial.resume.json');
  draft.renameSync('$newPath.partial');
}
