import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'segmented_transfer.dart';

import '../contracts/common.dart';
import '../subtitles/store/media_directory_paths.dart';
import '../subtitles/store/subtitle_media.dart';
import '../subtitles/store/subtitle_store.dart';

/// A NAS sidecar prepared before storage admission. Its stream index and
/// filename follow Moonfin's existing OfflineStreamResolver convention.
class DownloadSubtitle {
  const DownloadSubtitle._(this.index, this.language, this.format, this.bytes);

  final int index;
  final String language;
  final String format;
  final Uint8List bytes;

  Map<String, dynamic> get stream => {
    'Index': index,
    'Type': 'Subtitle',
    'IsExternal': true,
    'Language': language,
    'Codec': format,
  };

  File fileFor(File video) => File(
    p.join(
      video.parent.path,
      '${p.basenameWithoutExtension(video.path)}_sub_$index.$format',
    ),
  );
}

/// Reads from the existing NAS subtitle store. Call before the size check so
/// the same bytes are counted and copied, rather than estimating text sizes.
/// The caller owns the destination and must persist [streams] in the offline
/// metadata before marking the download complete.
class DownloadSubtitleBundle {
  DownloadSubtitleBundle._(this.subtitles, {this.skippedReason});

  static const nasUnavailable = '字幕未拷贝（NAS 未授权）';
  final String? skippedReason;

  static Future<DownloadSubtitleBundle> optionalNas(
    Future<DownloadSubtitleBundle> Function() load,
  ) async {
    try {
      return await load();
    } on EmbyViewFailure catch (e) {
      if (e.code != folderUnavailable.code) rethrow;
      return DownloadSubtitleBundle._(const [], skippedReason: nasUnavailable);
    }
  }

  final List<DownloadSubtitle> subtitles;
  int get sizeBytes => subtitles.fold(0, (sum, s) => sum + s.bytes.length);
  List<Map<String, dynamic>> get streams => [
    for (final s in subtitles) s.stream,
  ];

  static Future<DownloadSubtitleBundle> load(
    SubtitleStore store,
    SubtitleMedia media, {
    required Iterable<int> occupiedIndices,
  }) async {
    final scan = await store.scan(media);
    if (scan.failure != null) throw scan.failure!;
    final used = occupiedIndices.toSet();
    var next = 0;
    final result = <DownloadSubtitle>[];
    for (final track in scan.nasTracks) {
      while (used.contains(next)) {
        next++;
      }
      result.add(
        DownloadSubtitle._(
          next,
          track.language,
          track.document.format,
          track.document.playbackBytes,
        ),
      );
      used.add(next++);
    }
    return DownloadSubtitleBundle._(List.unmodifiable(result));
  }

  /// The video destination must be account-scoped. Do not overwrite a file
  /// belonging to another stream; the caller must reserve the indices first.
  Future<void> copyBeside(File video, {PublishDownloadFile? publish}) async {
    for (final subtitle in subtitles) {
      final file = subtitle.fileFor(video);
      if (publish == null && await file.exists()) {
        throw const FileSystemException('Download subtitle index already used');
      }
      if (publish == null) {
        await file.writeAsBytes(subtitle.bytes, flush: true);
      } else {
        final draft = File('${file.path}.evasset-${const Uuid().v4()}.tmp');
        try {
          await draft.writeAsBytes(subtitle.bytes, flush: true);
          if (!await publish(draft, file)) throw const StaleDownloadJob();
        } finally {
          try {
            if (await draft.exists()) await draft.delete();
          } catch (_) {}
        }
      }
    }
  }
}
