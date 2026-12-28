import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:background_downloader/background_downloader.dart' as bgd;
import 'package:path/path.dart' as p;

import '../../../data/database/offline_database.dart';
import '../../../util/platform_detection.dart';
import '../../downloads/phone_transfer_hook.dart';
import '../../downloads/segmented_transfer.dart';

/// Storage includes subtitles and staging copies; media bytes count each
/// retained range once, so a staging copy cannot inflate the card's progress.
typedef RetainedDownloadBytes = ({int storageBytes, int mediaBytes});

Future<RetainedDownloadBytes> retainedDownloadBytes(
  DownloadedItem row, {
  Iterable<bgd.ResumeData> nativeResumeData = const [],
}) async {
  final path = row.localFilePath;
  if (path == null || path.isEmpty) return (storageBytes: 0, mediaBytes: 0);
  final seen = <String>{};
  Future<int> size(String path) async {
    if (!seen.add(p.normalize(path))) return 0;
    try {
      return await File(path).length();
    } on FileSystemException {
      // The disk may be off limits for now, and a publish can create the file between length() and an exists() retry.
      // Count the observed snapshot. The database commit triggers a refresh.
      return 0;
    }
  }

  // The folder can be deleted right before the listing, or be off limits.
  Future<List<File>> filesIn(Directory dir) async {
    try {
      return [
        await for (final entry in dir.list(followLinks: false))
          if (entry is File) entry,
      ];
    } on FileSystemException {
      return const [];
    }
  }

  final video = File(path);
  final finalBytes = await size(path);
  final partialBytes = row.downloadStatus != 2 &&
          row.parsedMetadata[evSegmentedDownloadKey] != true &&
          (!PlatformDetection.isMacOS || utf8.encode('${p.basename(path)}.partial').length <= 255)
      ? await size('$path.partial')
      : 0;
  var storage = finalBytes + partialBytes;
  final ranges = <int, int>{};
  final partName = RegExp(
    r'^(\d+)\.(?:part|(?:part|evpart-\d+-\d+)\.pending)$',
  );
  final parts = SegmentedTransfer.partsFor(path);
  if (row.parsedMetadata[evSegmentedDownloadKey] == true &&
      await parts.exists()) {
    for (final file in await filesIn(parts)) {
      final match = partName.firstMatch(p.basename(file.path));
      if (match == null) continue;
      final bytes = await size(file.path);
      storage += bytes;
      final start = int.parse(match[1]!);
      ranges[start] = math.max(ranges[start] ?? 0, bytes);
    }
    for (final data in nativeResumeData) {
      if (data.task.group != SegmentedTransfer.group) continue;
      final dynamic decoded;
      try {
        decoded = jsonDecode(data.task.metaData);
      } on FormatException {
        continue;
      }
      if (decoded is! Map) continue;
      final destination = decoded['savePath'];
      if (destination is! String ||
          p.normalize(p.dirname(destination)) != p.normalize(parts.path) ||
          (decoded['EmbyViewJobGeneration'] != null &&
              decoded['EmbyViewJobGeneration'] != row.jobGeneration) ||
          (decoded['EmbyViewJobServerId'] != null &&
              decoded['EmbyViewJobServerId'] != row.serverId))
        continue;
      final match = partName.firstMatch(p.basename(destination));
      if (match == null) continue;
      final bytes = await size(data.tempFilepath);
      storage += bytes;
      final start = int.parse(match[1]!);
      ranges[start] = math.max(ranges[start] ?? 0, bytes);
    }
  }
  final subtitlePrefix = '${p.basenameWithoutExtension(path)}_sub_';
  final assemblyPrefix = '${p.basename(path)}.assembling';
  for (final file in await filesIn(video.parent)) {
    final name = p.basename(file.path);
    if (name.startsWith(subtitlePrefix) ||
        name == assemblyPrefix ||
        name.startsWith('$assemblyPrefix.evpart-')) {
      storage += await size(file.path);
    }
  }
  return (
    storageBytes: storage,
    mediaBytes: math.max(math.max(finalBytes, partialBytes), ranges.values.fold<int>(0, (a, b) => a + b)),
  );
}
