import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:path/path.dart' as p;

import 'segmented_transfer.dart';

bool _isPluginStagingFile(String path) =>
    p.basename(path).startsWith('com.bbflight.background_downloader');

Future<void> _deleteTempFile(String path) async {
  if (path.isEmpty || !_isPluginStagingFile(path)) return;
  try {
    final file = File(path);
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

/// Removes the plugin's staging temp file and resume entry for a single
/// non-resumable failed or cancelled task. Never call on paused tasks.
Future<void> cleanupPluginTaskStaging(
  String taskId, {
  bgd.FileDownloader? downloader,
  bool deleteRecord = true,
}) async {
  if (taskId.isEmpty) return;
  final dl = downloader ?? bgd.FileDownloader();
  try {
    // ignore: invalid_use_of_visible_for_testing_member
    final storage = dl.database.storage;
    final resume = await storage.retrieveResumeData(taskId);
    if (resume != null) {
      await _deleteTempFile(resume.tempFilepath);
      await storage.removeResumeData(taskId);
    }
    if (deleteRecord) {
      await dl.database.deleteRecordWithId(taskId);
    }
  } catch (_) {}
}

/// Removes plugin staging temp files and resume entries belonging to [itemId]
/// (including both single-file plugin tasks and 115 segmented tasks) when the
/// download fails permanently, is cancelled, or is deleted.
Future<void> cleanupPluginItemStaging({
  required String itemId,
  String? serverId,
  String? savePath,
  bgd.FileDownloader? downloader,
}) async {
  final dl = downloader ?? bgd.FileDownloader();
  final normalizedSave = savePath == null ? null : p.normalize(savePath);
  final normalizedPartsDir = savePath == null
      ? null
      : p.normalize(SegmentedTransfer.partsFor(savePath).path);
  try {
    // ignore: invalid_use_of_visible_for_testing_member
    final storage = dl.database.storage;
    final allResume = await storage.retrieveAllResumeData();
    for (final resume in allResume) {
      if (!_matchesItem(
        resume.task,
        itemId: itemId,
        serverId: serverId,
        normalizedSave: normalizedSave,
        normalizedPartsDir: normalizedPartsDir,
      )) {
        continue;
      }
      await _deleteTempFile(resume.tempFilepath);
      await storage.removeResumeData(resume.task.taskId);
      await dl.database.deleteRecordWithId(resume.task.taskId);
    }
  } catch (_) {}
}

bool _matchesItem(
  bgd.Task task, {
  required String itemId,
  String? serverId,
  String? normalizedSave,
  String? normalizedPartsDir,
}) {
  if (task.metaData.isEmpty) return false;
  final dynamic decoded;
  try {
    decoded = jsonDecode(task.metaData);
  } on FormatException {
    return false;
  }
  if (decoded is! Map) return false;
  final metaServer = decoded['EmbyViewJobServerId'];
  if (serverId != null && metaServer is String && metaServer != serverId) {
    return false;
  }
  if (decoded['itemId'] == itemId) return true;
  final rawSave = decoded['savePath'];
  if (rawSave is String && rawSave.isNotEmpty) {
    final norm = p.normalize(rawSave);
    if (normalizedSave != null && norm == normalizedSave) return true;
    if (normalizedPartsDir != null && p.dirname(norm) == normalizedPartsDir) {
      return true;
    }
  }
  return false;
}

/// Sweeps unreferenced plugin staging files inside [staging] (`.incoming/`),
/// while always preserving files referenced by resumable paused tasks in
/// [resumeData].
Future<void> sweepPluginStagingDir({
  required Directory staging,
  required bool hasInFlightDownloads,
  Iterable<bgd.ResumeData> resumeData = const [],
  Iterable<bgd.TaskRecord> records = const [],
  DateTime? now,
}) async {
  if (!await staging.exists()) return;
  final protected = {
    for (final data in resumeData) p.normalize(data.tempFilepath),
  };
  final hasActivePluginTask = records.any(
    (r) =>
        r.status == bgd.TaskStatus.enqueued ||
        r.status == bgd.TaskStatus.running ||
        r.status == bgd.TaskStatus.waitingToRetry,
  );
  final canSweepUnmapped = !hasInFlightDownloads && !hasActivePluginTask;
  final clock = now ?? DateTime.now();
  await for (final entity in staging.list(followLinks: false)) {
    if (entity is! File) continue;
    if (!_isPluginStagingFile(entity.path)) continue;
    if (protected.contains(p.normalize(entity.path))) continue;
    final shouldDelete =
        canSweepUnmapped ||
        clock.difference(entity.statSync().modified) > const Duration(days: 7);
    if (shouldDelete) {
      try {
        await entity.delete();
      } catch (_) {}
    }
  }
}
