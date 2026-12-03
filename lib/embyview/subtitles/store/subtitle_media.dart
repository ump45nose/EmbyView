import 'package:path/path.dart' as p;

import '../../contracts/common.dart';
import '../../contracts/preferences.dart';
import '../../contracts/internal/media_directory.dart';
import 'media_directory_paths.dart';
import 'local_media_directory.dart';
import '../../playback/playback_subtitle_input.dart';

bool isEmbyPosixFilePath(String? path) =>
    path != null && path.startsWith('/') && !path.startsWith('//');

final class SubtitleMedia {
  const SubtitleMedia({
    required this.itemId,
    required this.mediaSourceId,
    this.itemFilePath,
    this.mediaSourceFilePath,
    this.mediaSourceItemId,
    this.duration,
  });

  factory SubtitleMedia.fromPlayback(
    PlaybackSubtitleSource source, {
    Duration? duration,
  }) => SubtitleMedia(
    itemId: source.target.itemId,
    mediaSourceId: source.mediaSourceId,
    itemFilePath: source.itemFilePath,
    mediaSourceFilePath: source.mediaSourceFilePath,
    mediaSourceItemId: source.mediaSourceItemId,
    duration: duration,
  );

  final String itemId;
  final String mediaSourceId;
  final String? itemFilePath;
  final String? mediaSourceFilePath;
  final String? mediaSourceItemId;
  final Duration? duration;

  String? get embyFilePath {
    final item = itemFilePath;
    final source = mediaSourceFilePath;
    final sameItem =
        mediaSourceItemId == null ||
        mediaSourceItemId!.isEmpty ||
        mediaSourceItemId == itemId;
    if (sameItem &&
        isEmbyPosixFilePath(item) &&
        p.posix.extension(item!).toLowerCase() == '.strm') {
      return item;
    }
    if (isEmbyPosixFilePath(source)) return source;
    if (sameItem && isEmbyPosixFilePath(item)) return item;
    return null;
  }
}

MappedSubtitleMedia mediaMapping(SubtitleMedia media, MediaDirectory root) {
  final status = root.status;
  if (status.state != MediaFolderState.authorized) {
    throw EmbyViewFailure(
      status.reason ?? folderUnavailable.reason,
      retryable: true,
      code: folderUnavailable.code,
    );
  }
  final filePath = media.embyFilePath;
  final embyRoot = p.posix.normalize(status.embyRoot);
  if (filePath == null ||
      !embyRoot.startsWith('/') ||
      !filePath.startsWith('/') ||
      filePath.startsWith('//') ||
      filePath.contains('\\') ||
      filePath.contains('\u0000') ||
      p.posix.split(filePath).contains('..') ||
      !p.posix.isWithin(embyRoot, p.posix.normalize(filePath))) {
    throw pathOutsideRoot;
  }
  final relative = p.posix.relative(filePath, from: embyRoot);
  checkedRelativeParts(relative);
  final dirname = p.posix.dirname(relative);
  final directory = dirname == '.' ? '' : dirname;
  return (
    directory: directory,
    baseName: p.posix.basenameWithoutExtension(relative),
    embyDirectory: p.posix.dirname(filePath),
    mediaPath: relative,
  );
}

Future<MappedSubtitleMedia> mapMedia(
  SubtitleMedia media,
  MediaDirectory root, {
  bool writing = false,
}) async {
  var mapped = mediaMapping(media, root);
  if (writing &&
      root.status.writable == false &&
      root.status.kind == MediaFolderKind.local)
    throw folderReadOnly;
  if (root is LocalMediaDirectory) {
    final realPath = await root.canonicalMediaPath(mapped.mediaPath);
    final dirname = p.posix.dirname(realPath);
    mapped = (
      directory: dirname == '.' ? '' : dirname,
      baseName: p.posix.basenameWithoutExtension(realPath),
      embyDirectory: mapped.embyDirectory,
      mediaPath: realPath,
    );
  }
  if (await root.type(mapped.mediaPath) != MediaEntryKind.file)
    throw pathOutsideRoot;
  await root.verifyDirectory(mapped.directory);
  return mapped;
}
