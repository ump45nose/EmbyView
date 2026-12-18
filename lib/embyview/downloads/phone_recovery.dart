import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'emby_file_version.dart';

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

/// Only strong entity tags and valid HTTP dates can guard an If-Range request.
String? phoneValidator(String? value) {
  if (value == null) return null;
  if (RegExp(r'^"[!#-~\x80-\xff]*"$').hasMatch(value)) return value;
  try {
    return HttpDate.format(HttpDate.parse(value)) == value ? value : null;
  } on HttpException {
    return null;
  }
}

/// The quota counts the entire title. A validated draft only reduces the
/// additional disk space needed alongside reservations and the safety margin.
int phoneDiskRequired(
  int total,
  int retained, {
  int margin = 0,
  int reserved = 0,
}) => total - retained + margin + reserved;

typedef PhoneCheckpoint = ({int bytes, int total, String? validator});

PhoneCheckpoint? phoneCheckpoint(
  File draft, {
  int? expectedSize,
  EmbyFileVersion? version,
}) {
  try {
    final bytes = draft.lengthSync();
    final record = jsonDecode(
      File('${draft.path}.resume.json').readAsStringSync(),
    );
    if (record is! Map) return null;
    final validator = phoneValidator(
      record['validator'] is String ? record['validator'] as String : null,
    );
    final total = record['total'];
    if (total is! int ||
        (validator == null &&
            version?.matches(record['emby'], total) != true) ||
        bytes <= 0 ||
        bytes > total ||
        (expectedSize != null && total != expectedSize)) {
      return null;
    }
    // Even an apparently complete draft must revalidate against the server.
    final offset = bytes == total ? bytes - 1 : bytes;
    return offset == 0
        ? null
        : (bytes: offset, total: total, validator: validator);
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

void adoptPhonePartial(
  String oldPath,
  String newPath, {
  required int expectedSize,
  EmbyFileVersion? version,
}) {
  final draft = File('$oldPath.partial');
  if (phoneCheckpoint(draft, expectedSize: expectedSize, version: version) ==
      null) {
    return;
  }
  File('${draft.path}.resume.json').renameSync('$newPath.partial.resume.json');
  draft.renameSync('$newPath.partial');
}
