import 'dart:typed_data';

import '../preferences.dart';

enum MediaEntryKind { file, directory, missing, other }

class MediaDirectoryEntry {
  const MediaDirectoryEntry({required this.name, required this.kind});
  final String name;
  final MediaEntryKind kind;
}

abstract interface class MediaDirectory {
  MediaFolderStatus get status;
  String get authorizationIdentity;
  Future<MediaEntryKind> type(String relativePath);
  Future<List<MediaDirectoryEntry>> list(String relativeDirectory);
  Future<Uint8List> read(String relativePath, {int? maxBytes});
  Future<bool> isWritable(String relativeDirectory);
  Future<void> verifyDirectory(String relativeDirectory);
  Future<void> createDirectory(String relativeDirectory);
  Future<void> writeAtomic(String relativePath, Uint8List bytes);
  Future<void> rename(String from, String to, {bool replace = false});
  Future<void> delete(String relativePath);
  Future<void> close();
}

typedef MediaDirectoryProvider = Future<MediaDirectory> Function();
typedef MappedSubtitleMedia = ({
  String directory,
  String baseName,
  String embyDirectory,
  String mediaPath,
});
