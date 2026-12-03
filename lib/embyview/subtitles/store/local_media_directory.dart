import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../contracts/internal/media_directory.dart';
import '../../contracts/preferences.dart';
import 'media_directory_paths.dart';

/// Mac security-scoped bookmark access is acquired by MachinePreferences.
/// Every operation is confined to the same resolved root, without following
/// child symlinks (the root itself may be a mount alias).
final class LocalMediaDirectory implements MediaDirectory {
  LocalMediaDirectory._(
    this.status,
    this._root,
    this.authorizationIdentity,
    this.legacyRoot,
  );
  static Future<LocalMediaDirectory> open(
    MediaFolderStatus status, {
    String? identity,
    bool preserveLegacyJobs = false,
  }) async {
    if (status.state != MediaFolderState.authorized || status.localRoot == null) {
      throw folderUnavailable;
    }
    final root = await Directory(status.localRoot!).resolveSymbolicLinks();
    return LocalMediaDirectory._(
      status,
      root,
      identity ?? '${status.embyRoot}:$root',
      preserveLegacyJobs ? root : null,
    );
  }

  @override
  final MediaFolderStatus status;
  final String _root;
  // Non-null only until the first explicit reauthorization of an old bookmark.
  final String? legacyRoot;
  @override
  final String authorizationIdentity;
  bool _closed = false;

  /// Preserve the Mac mount's previous realpath mapping for a media source,
  /// including internal aliases. Ordinary subtitle/ledger operations never
  /// follow links; only the resulting canonical relative media path is used.
  Future<String> canonicalMediaPath(String relative) async {
    if (_closed) throw directoryChanged;
    final parts = checkedRelativeParts(relative);
    if (parts.isEmpty) throw pathOutsideRoot;
    try {
      String path;
      try {
        path = await File(p.joinAll([_root, ...parts])).resolveSymbolicLinks();
      } on FileSystemException {
        // Exact lookup may miss the decomposed name advertised by a Mac SMB
        // mount. Resolve actual directory entries without following links.
        path = await File(await _path(relative)).resolveSymbolicLinks();
      }
      if (!p.isWithin(_root, path)) throw pathOutsideRoot;
      if (!await File(path).exists()) {
        path = await File(await _path(relative)).resolveSymbolicLinks();
      }
      if (!p.isWithin(_root, path) || !await File(path).exists()) {
        throw pathOutsideRoot;
      }
      return p.split(p.relative(path, from: _root)).join('/');
    } on FileSystemException {
      throw pathOutsideRoot;
    }
  }

  Future<String> _actualChild(String directory, String requested) async {
    final key = canonicalMediaName(requested);
    String? actual;
    await for (final entry in Directory(directory).list(followLinks: false)) {
      final name = p.basename(entry.path);
      if (canonicalMediaName(name) != key) continue;
      if (actual != null) throw ambiguousMediaName;
      actual = name;
    }
    return actual ?? requested;
  }

  Future<String> _path(
    String relative, {
    bool allowMissing = false,
    bool actualLeaf = false,
  }) async {
    if (_closed) throw directoryChanged;
    final parts = checkedRelativeParts(relative);
    if (await Directory(_root).resolveSymbolicLinks() != _root) {
      throw pathOutsideRoot;
    }
    var path = _root;
    for (var i = 0; i < parts.length; i++) {
      final parent = path;
      path = p.join(parent, parts[i]);
      var type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound ||
          (actualLeaf && i == parts.length - 1)) {
        path = p.join(parent, await _actualChild(parent, parts[i]));
        type = await FileSystemEntity.type(path, followLinks: false);
      }
      if (type == FileSystemEntityType.link ||
          (i < parts.length - 1 && type != FileSystemEntityType.directory)) {
        throw pathOutsideRoot;
      }
      if (!allowMissing && type == FileSystemEntityType.notFound) {
        throw pathOutsideRoot;
      }
    }
    if (_closed) throw directoryChanged;
    return path;
  }

  Future<void> _checkWrite() async {
    if (_closed) throw directoryChanged;
    if (status.writable == false) throw folderReadOnly;
  }

  static MediaEntryKind _kind(FileSystemEntityType type) => switch (type) {
    FileSystemEntityType.file => MediaEntryKind.file,
    FileSystemEntityType.directory => MediaEntryKind.directory,
    FileSystemEntityType.notFound => MediaEntryKind.missing,
    _ => MediaEntryKind.other,
  };
  @override
  Future<MediaEntryKind> type(String relativePath) async => _kind(
    await FileSystemEntity.type(
      await _path(relativePath, allowMissing: true),
      followLinks: false,
    ),
  );
  @override
  Future<List<MediaDirectoryEntry>> list(String relativeDirectory) async => [
    await for (final entity in Directory(
      await _path(relativeDirectory),
    ).list(followLinks: false))
      MediaDirectoryEntry(
        name: p.basename(entity.path),
        kind: _kind(
          await FileSystemEntity.type(entity.path, followLinks: false),
        ),
      ),
  ];
  @override
  Future<Uint8List> read(String relativePath, {int? maxBytes}) async {
    final file = File(await _path(relativePath));
    if (maxBytes == null) return file.readAsBytes();
    final handle = await file.open();
    try {
      return await handle.read(maxBytes);
    } finally {
      await handle.close();
    }
  }

  @override
  Future<void> verifyDirectory(String relativeDirectory) async {
    if (await type(relativeDirectory) != MediaEntryKind.directory) {
      throw pathOutsideRoot;
    }
  }

  @override
  Future<bool> isWritable(String relativeDirectory) async {
    await verifyDirectory(relativeDirectory);
    if (status.writable == false) return false;
    final test = p.posix.join(
      relativeDirectory,
      '.embyview-${const Uuid().v4()}.tmp',
    );
    try {
      await writeAtomic(test, Uint8List(1));
      await delete(test);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<void> createDirectory(String relativeDirectory) async {
    await _checkWrite();
    await Directory(
      await _path(relativeDirectory, allowMissing: true, actualLeaf: true),
    ).create();
  }

  @override
  Future<void> writeAtomic(String relativePath, Uint8List bytes) async {
    await _checkWrite();
    if (checkedRelativeParts(relativePath).isEmpty) throw pathOutsideRoot;
    final target = await _path(
      relativePath,
      allowMissing: true,
      actualLeaf: true,
    );
    final tmp = File(
      p.join(p.dirname(target), '.embyview-${const Uuid().v4()}.tmp'),
    );
    await tmp.create(exclusive: true);
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await _checkWrite();
      await tmp.rename(
        await _path(relativePath, allowMissing: true, actualLeaf: true),
      );
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  @override
  Future<void> rename(String from, String to, {bool replace = false}) async {
    await _checkWrite();
    if (checkedRelativeParts(from).isEmpty || checkedRelativeParts(to).isEmpty) {
      throw pathOutsideRoot;
    }
    if (canonicalMediaName(p.posix.dirname(from)) !=
        canonicalMediaName(p.posix.dirname(to))) {
      throw pathOutsideRoot;
    }
    final source = await _path(from, actualLeaf: true);
    final target = await _path(to, allowMissing: true, actualLeaf: true);
    if (p.dirname(source) != p.dirname(target)) throw pathOutsideRoot;
    if (!replace &&
        await FileSystemEntity.type(target, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw FileSystemException('Destination exists');
    }
    await File(source).rename(target);
  }

  @override
  Future<void> delete(String relativePath) async {
    await _checkWrite();
    if (checkedRelativeParts(relativePath).isEmpty) throw pathOutsideRoot;
    await File(await _path(relativePath, actualLeaf: true)).delete();
  }

  @override
  Future<void> close() async {
    _closed = true;
  }
}
