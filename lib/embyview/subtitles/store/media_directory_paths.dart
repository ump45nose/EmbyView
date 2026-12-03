import 'package:path/path.dart' as p;
import 'package:unorm_dart/unorm_dart.dart' as unicode;

import '../../contracts/common.dart';
import '../../contracts/internal/media_directory.dart';

const folderUnavailable = EmbyViewFailure(
  '媒体目录尚未授权或挂载。',
  retryable: true,
  code: 'subtitle_folder_unavailable',
);
const pathOutsideRoot = EmbyViewFailure(
  '该媒体源的文件路径不在已授权的媒体目录内。',
  code: 'subtitle_path_outside_root',
);
const folderReadOnly = EmbyViewFailure(
  '已授权的媒体目录当前不可写入。',
  retryable: true,
  code: 'subtitle_folder_read_only',
);
const directoryChanged = EmbyViewFailure('媒体目录授权已变更。', retryable: true);
const ambiguousMediaName = EmbyViewFailure(
  '目录中存在多个名称等价的文件，已保留原文件。',
  code: 'subtitle_path_ambiguous',
);

// Only comparison keys are normalized. The actual listed names remain the
// paths used for IO and the filename input to legacy sidecar record hashes.
String canonicalMediaName(String name) => unicode.nfc(name);
String subtitleNameKey(String name) => unicode.nfc(name.toLowerCase());

// A Mac mount can expose NFD while SMB exposes NFC for the same server file.
// Existing record hashes used the raw filename, not a canonical key.
Set<String> equivalentRecordNames(String filename) {
  final raw = filename.toLowerCase();
  return {raw, unicode.nfc(raw), unicode.nfd(raw)};
}

List<String> checkedRelativeParts(String path) {
  if (path.isEmpty || path == '.') return const [];
  final parts = path.split('/');
  if (parts.any(
    (part) =>
        part.isEmpty ||
        part == '.' ||
        part == '..' ||
        part.contains(RegExp(r'[\\:\x00-\x1f]')),
  )) {
    throw pathOutsideRoot;
  }
  return parts;
}

String displayMediaDirectory(MediaDirectory root, String relative) {
  final status = root.status;
  final smb = status.smb;
  return smb != null
      ? p.posix.join(smb.share, smb.directory, relative)
      : p.join(status.localRoot!, relative);
}
