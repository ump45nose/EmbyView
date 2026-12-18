import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:path/path.dart' as p;

final _pluginName = RegExp(r'^com[.]bbflight[.]background_downloader[0-9]+$');

/// [staging] is the plugin's configured directory, separate from the new
/// engine's EmbyView/Downloads tree. Do not sweep other groups' files.
Future<void> retireMacPluginTask(
  Task task,
  TaskRecord? record,
  String? staging,
) async {
  final downloader = FileDownloader();
  // Cancel can erase the only mapping from task id to random staging name.
  // ignore: invalid_use_of_visible_for_testing_member
  final storage = downloader.database.storage;
  final resume = await storage.retrieveResumeData(task.taskId);
  if (!await downloader.cancelTaskWithId(task.taskId)) {
    throw StateError('Could not cancel legacy Mac download');
  }
  // Desktop cancellation sends a message to the worker. Do not hand over
  // the item while the worker is still listed as running.
  for (
    var attempt = 0;
    await downloader.taskForId(task.taskId) != null;
    attempt++
  ) {
    if (attempt >= 20) throw StateError('Legacy Mac worker still running');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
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
  await downloader.database.deleteRecordWithId(task.taskId);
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
