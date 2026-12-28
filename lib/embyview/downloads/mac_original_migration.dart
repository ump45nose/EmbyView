import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:path/path.dart' as p;

/// Only the Mac whole-file engine writes this flag. Older plugin jobs also
/// persisted a generation, media source and final path before completion.
const evMacNativeOriginalKey = 'EmbyViewMacNativeOriginal';
const evMacOriginalOwnerKey = 'EmbyViewJobUserId';

/// Paths can spell one file differently: letter case, Unicode form or a linked
/// folder. Ask the filesystem about the file and its draft, not only the text.
bool isSameMacOriginal(String a, String b) {
  if (p.normalize(a).toLowerCase() == p.normalize(b).toLowerCase()) return true;
  if (p.extension(a).toLowerCase() != p.extension(b).toLowerCase()) return false;
  for (final suffix in const ['', '.partial']) {
    try {
      if (FileSystemEntity.identicalSync('$a$suffix', '$b$suffix')) return true;
    } on FileSystemException {
      // At least one of them is not there.
    }
  }
  return false;
}

/// A file is only known to be gone when its folder can be read. A drive that
/// is unplugged or not permitted yet must not look like a deleted download.
/// Returns null when readable, otherwise whether the folder itself is missing.
/// Names can be listed in a folder whose files are off limits, so the [file]
/// has to report by itself that it does not exist.
Future<bool?> macFolderMissing(Directory dir, {File? file}) async {
  try {
    try {
      await file?.length();
    } on PathNotFoundException {
      // Gone, provided the folder below really is readable.
    }
    await dir.list(followLinks: false).isEmpty;
    return null;
  } on FileSystemException catch (failure) {
    return failure.osError?.errorCode == 2;
  }
}

final _quarantineName = RegExp(r'(^invalid-[0-9]+[.]quarantine|[.]invalid-[0-9]+)$');

bool isMacOriginalQuarantine(String path) => _quarantineName.hasMatch(p.basename(path));

final _pluginName = RegExp(r'^com[.]bbflight[.]background_downloader[0-9]+$');

enum MacOriginalFileFailure implements Exception {
  invalid('文件校验失败，点重试将保留原文件并重新下载'),
  unknownSize('无法确认文件完整，点重试将保留原文件并重新下载'),
  unavailable('暂时无法处理原文件，请稍后重试');

  const MacOriginalFileFailure(this.message);
  final String message;
}

typedef RetireMacTask = Future<void> Function(
  Task task,
  TaskRecord? record, {
  required bool allowDiscard,
});

/// Keep only the approved tasks for this account and item. A live worker
/// may have no database record and can disappear before a manual retry.
class MacOriginalMigration {
  static const _unknown = '暂时无法确认旧版下载是否已停止，请稍后重试';
  final _tasks = <String, (Task, TaskRecord?)>{};
  final _records = <String>{};
  final _destinations = <int, Map<String, int>>{};

  Map<String, int> destinations(int generation) =>
      _destinations[generation] ?? const {};

  int _failures = 0;
  bool _busy = false;
  bool _needsDiscovery = false;
  String? error;

  void discoveryFailed() {
    _needsDiscovery = true;
    _failures++;
    error = _unknown;
  }

  void track(
    Task task,
    TaskRecord? record, {
    required bool live,
    required int generation,
    required String? destination,
  }) {
    if (destination != null) {
      (_destinations[generation] ??= {})[destination] = record?.expectedFileSize ?? 0;
    }
    _records.add(task.taskId);
    if (live || record?.status != TaskStatus.complete) {
      _tasks[task.taskId] = (task, record);
    }
  }

  Future<bool> run({
    required bool manual,
    required Future<void> Function() discover,
    required RetireMacTask retire,
    required Future<void> Function() recover,
  }) async {
    if (_busy) return false;
    _busy = true;
    try {
      if (_needsDiscovery) {
        try {
          await discover();
          _needsDiscovery = false;
        } catch (_) {
          discoveryFailed();
          return false;
        }
      }
      // Only a deliberate retry after three failed attempts can discard
      // a stale record. Each worker still has to pass the liveness check.
      final allowDiscard = manual && _failures >= 3;
      for (final (task, record) in _tasks.values.toList()) {
        await retire(task, record, allowDiscard: allowDiscard);
        _tasks.remove(task.taskId);
      }
      try {
        await recover();
      } on MacOriginalFileFailure catch (failure) {
        error = failure.message;
        return false;
      } on FileSystemException {
        error = MacOriginalFileFailure.unavailable.message;
        return false;
      }
      // Retain the only durable destination until the row has been committed.
      for (final id in _records) {
        try {
          await FileDownloader().database.deleteRecordWithId(id);
        } catch (_) {
          // The worker is stopped and the committed row owns recovery now.
        }
      }
      return true;
    } catch (failure) {
      _failures++;
      error = switch (failure) {
        _StopFailure.running => '旧版下载仍在进行，请等它停止后再重试',
        _StopFailure.unknown => _unknown,
        _StopFailure.rejected => '旧版下载没能停止，点重试会重新开始',
        _ => '旧版下载没能清理完，请点重试',
      };
      return false;
    } finally {
      _busy = false;
    }
  }
}

enum _StopFailure implements Exception { running, unknown, rejected }

Future<void> _stopWorker(
  FileDownloader downloader,
  String id,
  bool allowDiscard,
) async {
  var cancelled = false;
  try {
    cancelled = await downloader.cancelTaskWithId(id);
  } catch (_) {
    // A plugin error is not proof the worker stopped.
  }
  if (!cancelled && !allowDiscard) throw _StopFailure.rejected;

  try {
    // Desktop cancellation sends a message to the worker. Allow an
    // acknowledged cancellation time to finish before checking again.
    for (var attempt = 0; await downloader.taskForId(id) != null; attempt++) {
      if (!cancelled || attempt >= 20) throw _StopFailure.running;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (allowDiscard &&
        (await downloader.allTasks(allGroups: true))
            .any((task) => task.taskId == id)) {
      throw _StopFailure.running;
    }
  } on _StopFailure {
    rethrow;
  } catch (_) {
    throw _StopFailure.unknown;
  }
}

/// [staging] is the plugin's configured directory, separate from the new
/// engine's EmbyView/Downloads tree. Do not sweep other groups' files.
Future<void> retireMacPluginTask(
  Task task,
  TaskRecord? record,
  String? staging, {
  required bool allowDiscard,
}) async {
  final downloader = FileDownloader();
  // Cancel can erase the only mapping from task id to random staging name.
  // ignore: invalid_use_of_visible_for_testing_member
  final storage = downloader.database.storage;
  final resume = await storage.retrieveResumeData(task.taskId);
  await _stopWorker(downloader, task.taskId, allowDiscard);
  if (resume != null && resume.task.taskId == task.taskId) {
    final path = p.normalize(resume.tempFilepath);
    if (staging != null &&
        p.equals(p.dirname(path), staging) &&
        _pluginName.hasMatch(p.basename(path)) &&
        await FileSystemEntity.type(path, followLinks: false) ==
            FileSystemEntityType.file) {
      try {
        await File(path).delete();
      } on PathNotFoundException {
        // Cancellation already removed this draft.
      }
    }
    await storage.removeResumeData(task.taskId);
  } else if (record != null && staging != null) {
    await _removeInterruptedOriginal(record, Directory(staging));
  }
}

// The desktop worker removes its resume mapping while running. After a
// crash only its last byte count remains. Never sweep a shared directory
// by name alone, or guess between multiple plausible writers or files.
Future<void> _removeInterruptedOriginal(
  TaskRecord record,
  Directory staging,
) async {
  if (record.status != TaskStatus.running ||
      record.expectedFileSize <= 0 ||
      record.progress <= 0) {
    return;
  }
  final downloader = FileDownloader();
  final live = await downloader.allTasks(allGroups: true);
  final records = await downloader.database.allRecords();
  // ignore: invalid_use_of_visible_for_testing_member
  final mapped = await downloader.database.storage.retrieveAllResumeData();
  final protected = {for (final data in mapped) p.normalize(data.tempFilepath)};
  final mappedIds = {for (final data in mapped) data.task.taskId};
  final others = {
    for (final task in live) task.taskId: task,
    for (final other in records)
      if (!other.status.isFinalState ||
          !other.task.creationTime.isBefore(record.task.creationTime))
        other.taskId: other.task,
  }..remove(record.taskId);
  final byId = {for (final other in records) other.taskId: other};
  bool couldBelongTo(Task task, FileStat stat) {
    if (mappedIds.contains(task.taskId) ||
        stat.modified.isBefore(task.creationTime)) {
      return false;
    }
    final other = byId[task.taskId];
    if (other == null || other.expectedFileSize <= 0) return true;
    return stat.size <= other.expectedFileSize &&
        stat.size >= (other.expectedFileSize * other.progress).round();
  }

  final reported = (record.expectedFileSize * record.progress).round();
  File? candidate;
  await for (final entry in staging.list(followLinks: false)) {
    if (entry is! File ||
        !_pluginName.hasMatch(p.basename(entry.path)) ||
        protected.contains(p.normalize(entry.path))) {
      continue;
    }
    final stat = await entry.stat();
    if (stat.modified.isBefore(record.task.creationTime) ||
        stat.size < reported ||
        stat.size > record.expectedFileSize ||
        others.values.any((task) => couldBelongTo(task, stat))) {
      continue;
    }
    if (candidate != null) return;
    candidate = entry;
  }
  await candidate?.delete();
}
