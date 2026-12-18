import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:background_downloader/background_downloader.dart' as bgd;

File phoneNativeReceipt(String destination) =>
    File('$destination.native-state.json');

const _portName = 'embyview.phone.native.finished';
ReceivePort? _port;
final _listeners = <String, (Zone, void Function(bgd.TaskStatusUpdate))>{};

/// The live result must not depend on free disk space. Android's callback
/// engine can notify this isolate even when an ENOSPC receipt cannot be saved.
void Function() listenPhoneNativeStatus(
  String taskId,
  void Function(bgd.TaskStatusUpdate) listener,
) {
  if (_port == null) {
    final port = _port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
    port.listen((dynamic value) {
      final update = bgd.TaskStatusUpdate.fromJson(
        Map<String, dynamic>.from(value as Map),
      );
      final target = _listeners[update.task.taskId];
      if (target != null) target.$1.runUnary(target.$2, update);
    });
  }
  _listeners[taskId] = (Zone.current, listener);
  return () {
    _listeners.remove(taskId);
    if (_listeners.isEmpty) {
      IsolateNameServer.removePortNameMapping(_portName);
      _port?.close();
      _port = null;
    }
  };
}

int _draftSeq = 0;

/// Android invokes this in its callback engine, after posting the normal
/// status. The plugin can replace that status with waitingToRetry and discard
/// its exception; retain the original result before consulting connectivity.
///
/// Desktop background_downloader invokes this synchronously inside a worker
/// isolate right before the isolate exits (without awaiting the returned
/// Future). Writing synchronously ensures the draft file descriptor is closed
/// and renamed before the isolate terminates, preventing 0-byte FD leaks.
@pragma('vm:entry-point')
Future<void> recordPhoneNativeStatus(bgd.TaskStatusUpdate update) async {
  IsolateNameServer.lookupPortByName(_portName)?.send(update.toJson());
  // The absolute private path also works in Android's callback engine without
  // asking another plugin to resolve a base directory.
  final meta = update.task.metaData.isEmpty
      ? const {}
      : jsonDecode(update.task.metaData) as Map;
  final file = phoneNativeReceipt(
    meta['savePath'] as String? ?? await update.task.filePath(),
  );
  if (!file.parent.existsSync()) return; // Never revive a deleted generation.
  final draft = File('${file.path}.${update.task.taskId}.${_draftSeq++}.new');
  try {
    draft.writeAsStringSync(jsonEncode(update.toJson()), flush: true);
    draft.renameSync(file.path);
  } on FileSystemException {
    // Completion still has the normal callback and exact-size disk check.
  } finally {
    try {
      if (draft.existsSync()) draft.deleteSync();
    } on FileSystemException {
      // Ignore cleanup races with a concurrent directory deletion.
    }
  }
}

bgd.TaskStatusUpdate? readPhoneNativeStatus(String destination, String taskId) {
  final file = phoneNativeReceipt(destination);
  if (!file.existsSync()) return null;
  try {
    final update = bgd.TaskStatusUpdate.fromJsonString(file.readAsStringSync());
    return update.task.taskId == taskId ? update : null;
  } on FormatException {
    return null;
  }
}

bool isNativeConnectionFailure(bgd.TaskStatusUpdate update) {
  if (update.exception is bgd.TaskHttpException ||
      update.exception is bgd.TaskFileSystemException)
    return false;
  final description = update.exception?.description.toLowerCase() ?? '';
  if (description.contains('certificate') || description.contains('ssl'))
    return false;
  return update.exception is bgd.TaskConnectionException ||
      description.contains('socket') ||
      description.contains('timeout') ||
      description.contains('network');
}
