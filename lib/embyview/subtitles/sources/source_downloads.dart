part of 'subtitle_sources.dart';

const _fileLimit = 8 * 1024 * 1024;

String? _format(String? value) {
  final lower = value?.toLowerCase();
  if (lower == null) return null;
  if (lower.contains('subrip')) return 'srt';
  if (lower.contains('substation')) {
    return lower.contains('advanced') ? 'ass' : 'ssa';
  }
  if (lower == 'webvtt') return 'vtt';
  return const {'srt', 'ass', 'ssa', 'vtt'}.contains(lower) ? lower : null;
}

String? _fileFormat(String name) => _format(path.posix.extension(name).replaceFirst('.', ''));

String? _archiveFormat(String name) {
  final ext = path.posix.extension(name).replaceFirst('.', '').toLowerCase();
  return const {'zip', 'rar', '7z'}.contains(ext) ? ext : null;
}

/// Resolves a user-visible file format label for search candidates, preserving
/// composite labels like `ass/srt` (common on ASSRT) and archive extensions.
String? _displayFormat(String? raw, [String? filename]) {
  final strict = _format(raw);
  if (strict != null) return strict;
  if (raw != null && raw.trim().isNotEmpty) {
    final lower = raw.toLowerCase();
    final found = <String>[];
    for (final token in const ['ass', 'ssa', 'srt', 'vtt', 'sup', 'sub', 'zip', 'rar', '7z']) {
      if (RegExp('(^|[^a-z0-9])$token([^a-z0-9]|\$)').hasMatch(lower) && !found.contains(token)) {
        found.add(token);
      }
    }
    if (found.isNotEmpty) return found.join('/');
  }
  if (filename != null && filename.isNotEmpty) {
    return _fileFormat(filename) ?? _archiveFormat(filename);
  }
  return null;
}

bool _isSubtitleFile(String name) =>
    _fileFormat(name) != null || _archiveFormat(name) != null;

Uri? _downloadUri(Object? value, Set<String> domains) {
  final raw = _string(value);
  final uri = raw == null ? null : Uri.tryParse(raw);
  if (uri == null || !_isProviderHost(uri, domains)) return null;
  return uri.scheme == 'http' && !uri.hasPort ? uri.replace(scheme: 'https') : uri;
}

bool _isProviderHost(Uri uri, Set<String> domains) =>
    domains.any((domain) => uri.host == domain || uri.host.endsWith('.$domain'));

extension on SubtitleSearchScope {
  _ProviderHit _fileHit(
    Uri url,
    String name,
    SubtitleQuery query,
    Set<String> domains, {
    String? language,
    String? format,
    String? releaseGroup,
    String? match,
  }) => _ProviderHit(
    name: name,
    match: match,
    language: language,
    format: format ?? _fileFormat(name) ?? _archiveFormat(name),
    releaseGroup: releaseGroup,
    download: () => _downloadFile(url, name, query, domains, language: language, format: format),
  );

  Future<SubtitleDownload> _downloadFile(
    Uri url,
    String name,
    SubtitleQuery query,
    Set<String> domains, {
    String? language,
    String? format,
  }) async {
    final uri = _downloadUri(url.toString(), domains);
    if (uri == null) throw _invalidResponse;
    final response = await _request(uri, downloadDomains: domains);
    var bytes = response.bodyBytes;
    final signature = String.fromCharCodes(bytes.take(6));
    if (signature.startsWith('PK\x03\x04')) {
      final archive = ZipDecoder().decodeBytes(bytes);
      final members = {
        for (final file in archive)
          if (file.isFile && !file.isSymbolicLink && file.size <= _fileLimit) file.name: file,
      };
      name = _archiveMember(query, members.keys);
      bytes = members[name]!.content;
    } else if (signature == '7z\xbc\xaf\x27\x1c' || signature == 'Rar!\x1a\x07') {
      final rar = signature.startsWith('Rar!');
      (name, bytes) = Platform.isAndroid
          ? await _readAndroidArchive(bytes, query, rar: rar)
          : await _readMacArchive(bytes, query, rar: rar);
    }
    final inferred = _sniffFormat(bytes);
    final header = response.headers['content-type']?.toLowerCase() ?? '';
    if (bytes.isEmpty || (inferred == null && (header.contains('html') || header.contains('json')))) {
      throw const EmbyViewFailure('字幕来源未返回字幕文件', retryable: true);
    }
    final resolvedFormat = _fileFormat(name) ?? inferred ?? format;
    if (resolvedFormat == null) {
      throw const EmbyViewFailure('字幕格式无法识别');
    }
    return SubtitleDownload(bytes: bytes, language: _languageFromName(name) ?? language, format: resolvedFormat);
  }
}

String _archiveMember(SubtitleQuery query, Iterable<String> entries) {
  final members = entries.where((name) => _fileFormat(name) != null && _matchesEpisode(query, name)).toList();
  if (members.isEmpty) {
    throw const EmbyViewFailure('字幕压缩包中没有与当前影片匹配的文本字幕');
  }
  int rank(String name) => _rank(query, name, _languageFromName(name));
  members.sort((a, b) => rank(b).compareTo(rank(a)));
  return members.first;
}

String? _sniffFormat(Uint8List bytes) {
  final prefix = utf8.decode(bytes.take(1024).toList(), allowMalformed: true).replaceFirst('\uFEFF', '').trimLeft();
  if (prefix.startsWith('WEBVTT')) return 'vtt';
  if (prefix.startsWith('[Script Info]')) return 'ass';
  if (prefix.contains('-->')) return 'srt';
  return null;
}

// macOS libarchive emits only the selected member to stdout. 7z requires a
// seekable archive, so keep the input in a private temporary directory.
Future<(String, Uint8List)> _readMacArchive(
  Uint8List bytes,
  SubtitleQuery query, {
  required bool rar,
}) async {
  if (!Platform.isMacOS) throw const EmbyViewFailure('此设备不支持该字幕压缩格式');
  final temp = await Directory.systemTemp.createTemp('ev_subtitle_archive_');
  try {
    final input = await File(
      path.join(temp.path, rar ? 'input.rar' : 'input.7z'),
    ).writeAsBytes(bytes);
    final listing = await _readMacTar(['-tf', input.path]);
    final name = _archiveMember(query, utf8.decode(listing).split('\n'));
    final literal = name.replaceAllMapped(
      RegExp(r'[\\*?\[]'),
      (match) => '\\${match[0]}',
    );
    return (name, await _readMacTar(['-xOf', input.path, '--', literal]));
  } finally {
    await temp.delete(recursive: true);
  }
}

Future<Uint8List> _readMacTar(List<String> args) async {
  final process = await Process.start('/usr/bin/tar', args);
  try {
    final [_, data, status] = await Future.wait<Object?>([
      process.stderr.drain<void>(),
      _collect(process.stdout, _fileLimit),
      process.exitCode,
    ], eagerError: true).timeout(_requestTimeout);
    if (status != 0) throw const EmbyViewFailure('字幕压缩包无法打开');
    return data as Uint8List;
  } finally {
    process.kill();
  }
}

// Only a selected, bounded member is read. Neither archive-supplied names nor
// its directory tree are passed to the media-directory store as output paths.
Future<(String, Uint8List)> _readAndroidArchive(
  Uint8List bytes,
  SubtitleQuery query, {
  required bool rar,
}) async {
  final temp = await (await getTemporaryDirectory()).createTemp(
    'ev_subtitle_archive_',
  );
  try {
    final input = await File(
      path.join(temp.path, rar ? 'input.rar' : 'input.7z'),
    ).writeAsBytes(bytes);
    late final List<String> names;
    if (rar) {
      final result = await Rar.listRarContents(rarFilePath: input.path);
      if (result['success'] != true) throw const EmbyViewFailure('字幕压缩包无法打开');
      names = (result['files'] as List).cast<String>();
    } else {
      names = await ArchiveExtract.list7zMembers(input.path, _fileLimit);
    }
    final name = _archiveMember(query, names);
    late final Uint8List? content;
    if (rar) {
      final output = File(path.join(temp.path, 'selected'));
      if (!await Rar.extractMember(
        archivePath: input.path,
        member: name,
        outputPath: output.path,
        maxBytes: _fileLimit,
      )) {
        throw const EmbyViewFailure('字幕压缩包无法打开');
      }
      content = await _collect(output.openRead(), _fileLimit);
    } else {
      content = await ArchiveExtract.read7zMember(input.path, name, _fileLimit);
    }
    if (content == null || content.isEmpty || content.length > _fileLimit)
      throw const EmbyViewFailure('字幕压缩包无法打开');
    return (name, content);
  } on EmbyViewFailure {
    rethrow;
  } catch (_) {
    throw const EmbyViewFailure('字幕压缩包无法打开');
  } finally {
    await temp.delete(recursive: true);
  }
}
