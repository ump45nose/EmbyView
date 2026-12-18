import 'dart:async';

import 'package:dio/dio.dart';

import 'transfer_failure.dart';

class DownloadVersionUnavailable implements Exception {
  const DownloadVersionUnavailable();
}

/// A failed metadata lookup must not enter the transfer's indefinite
/// connection retry loop. Relinquish the worker after two retries.
Future<T> queryDownloadVersion<T>(
  Future<T> Function() read,
  CancelToken token,
) async {
  for (var attempt = 0; ; attempt++) {
    if (token.isCancelled) throw token.cancelError!;
    try {
      return await read();
    } catch (error) {
      if (!isTransferConnectionFailure(error)) rethrow;
      if (attempt >= 2) throw const DownloadVersionUnavailable();
      await Future.any([
        Future<void>.delayed(Duration(seconds: 1 << attempt)),
        token.whenCancel.then<void>((e) => throw e),
      ]);
    }
  }
}

/// Emby may report the size of the .strm pointer, not the movie.
class EmbyFileVersion {
  const EmbyFileVersion(this.source, this.modified, this.size);

  final String source, modified;
  final int? size;

  static EmbyFileVersion? read(Map<String, dynamic> item, String? source) {
    if (source == null || source.isEmpty) return null;
    final sources = item['MediaSources'];
    if (sources is! List) return null;
    for (final entry in sources.whereType<Map>()) {
      if (entry['Id'] != source) continue;
      final date = item['DateModified'] ?? entry['DateModified'];
      if (date is! String || DateTime.tryParse(date) == null) return null;
      return EmbyFileVersion(source, date, int.tryParse('${entry['Size']}'));
    }
    return null;
  }

  Map<String, dynamic> checkpoint(int total) => {
    'id': source,
    'modified': modified,
    'size': total,
    'fromResponse': size != total,
  };

  bool matches(Object? saved, int total) =>
      saved is Map &&
      saved['id'] == source &&
      saved['modified'] == modified &&
      saved['size'] == total &&
      (saved['fromResponse'] == true || size == total);
}

typedef ReadEmbyVersion = Future<EmbyFileVersion?> Function();

/// The Range probe and the Emby snapshot jointly describe a set of parts.
class SegmentProof {
  const SegmentProof(
    this.total,
    this.validator,
    this.version, {
    this.ranges = true,
  });
  final int total;
  final String? validator;
  final EmbyFileVersion? version;
  final bool ranges;

  Map<String, dynamic> get fields => {
    'validator': validator,
    if (version != null) 'emby': version!.checkpoint(total),
  };

  bool accepts(Map old) {
    if (!ranges || old['size'] != total) return false;
    if (old['validator'] != null) return old['validator'] == validator;
    return version?.matches(old['emby'], total) == true;
  }
}

class RestartSegments implements Exception {
  const RestartSegments();
}
