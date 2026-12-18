import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:path/path.dart' as p;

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
  if (resume != null && resume.task.taskId == task.taskId) {
    final path = p.normalize(resume.tempFilepath);
    if (staging != null &&
        p.equals(p.dirname(path), staging) &&
        p.basename(path).startsWith('com.bbflight.background_downloader') &&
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
  if ((await downloader.allTasks(allGroups: true)).isNotEmpty) return;
  final others = await downloader.database.allRecords();
  if (others.any(
    (other) =>
        other.taskId != record.taskId &&
        (!other.status.isFinalState ||
            !other.task.creationTime.isBefore(record.task.creationTime)),
  )) {
    return;
  }
  // ignore: invalid_use_of_visible_for_testing_member
  final mapped = await downloader.database.storage.retrieveAllResumeData();
  if (mapped.isNotEmpty) return;
  final reported = (record.expectedFileSize * record.progress).round();
  final pattern = RegExp(r'^com\.bbflight\.background_downloader\d+$');
  File? candidate;
  await for (final entry in staging.list(followLinks: false)) {
    if (entry is! File || !pattern.hasMatch(p.basename(entry.path))) continue;
    final stat = await entry.stat();
    if (stat.modified.isBefore(record.task.creationTime) ||
        stat.size < reported ||
        stat.size > record.expectedFileSize) {
      continue;
    }
    if (candidate != null) return;
    candidate = entry;
  }
  await candidate?.delete();
}
