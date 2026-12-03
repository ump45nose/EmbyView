import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../contracts/common.dart';
import '../../contracts/internal/media_directory.dart';
import '../../contracts/preferences.dart';
import 'media_directory_paths.dart';

/// No SMB path or credential is exported as a local file. The Android channel
/// retains the authenticated session and performs all server-side file operations.
final class SmbMediaDirectory implements MediaDirectory {
  SmbMediaDirectory._(
    this._status,
    this.authorizationIdentity,
    this._channel,
    this._handle,
  );
  static Future<SmbMediaDirectory> open(
    SmbMediaFolderConfig config,
    String username,
    String password, {
    required String identity,
    MethodChannel channel = const MethodChannel('embyview/smb'),
  }) async {
    final result = await _invoke<Map<Object?, Object?>>(channel, 'open', {
      'host': config.host,
      'port': config.port,
      'share': config.share,
      'directory': config.directory,
      'username': username,
      'password': password,
    });
    return SmbMediaDirectory._(
      MediaFolderStatus(
        state: MediaFolderState.authorized,
        kind: MediaFolderKind.smb,
        smb: config,
        embyRoot: config.embyRoot,
        credentialsConfigured: true,
        writable: result!['writable'] as bool,
        reason: result['writable'] == false ? folderReadOnly.reason : null,
      ),
      identity,
      channel,
      result['handle'] as String,
    );
  }

  MediaFolderStatus _status;
  @override
  MediaFolderStatus get status => _status;
  Future<MediaFolderStatus> refreshStatus() async {
    await verifyDirectory('.');
    final writable = await isWritable('.');
    return _status = MediaFolderStatus(
      state: MediaFolderState.authorized,
      kind: MediaFolderKind.smb,
      smb: status.smb,
      embyRoot: status.embyRoot,
      credentialsConfigured: true,
      writable: writable,
      reason: writable ? null : folderReadOnly.reason,
    );
  }

  @override
  final String authorizationIdentity;
  final MethodChannel _channel;
  final String _handle;
  bool _closed = false;

  static Future<T?> _invoke<T>(
    MethodChannel channel,
    String method,
    Map<String, Object?> args,
  ) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'path' => pathOutsideRoot,
        'read_only' => folderReadOnly,
        'closed' => directoryChanged,
        'denied'
            when [
              'mkdir',
              'writeAtomic',
              'rename',
              'delete',
            ].contains(method) =>
          folderReadOnly,
        'denied' => const EmbyViewFailure(
          'SMB 账号或目录权限被拒绝。',
          retryable: true,
          code: 'subtitle_smb_denied',
        ),
        _ => const EmbyViewFailure(
          '无法访问 SMB 媒体目录，请检查连接或权限。',
          retryable: true,
          code: 'subtitle_smb_unavailable',
        ),
      };
    } on MissingPluginException {
      throw folderUnavailable;
    }
  }

  Future<T?> _call<T>(
    String method,
    String path, [
    Map<String, Object?> options = const {},
  ]) async {
    if (_closed) throw directoryChanged;
    checkedRelativeParts(path);
    final result = await _invoke<T>(_channel, method, {
      'handle': _handle,
      'path': path,
      ...options,
    });
    if (_closed) throw directoryChanged;
    return result;
  }

  @override
  Future<MediaEntryKind> type(String relativePath) async => MediaEntryKind
      .values
      .byName((await _call<String>('type', relativePath))!);
  @override
  Future<List<MediaDirectoryEntry>> list(String relativeDirectory) async => [
    for (final entry in (await _call<List<Object?>>(
      'list',
      relativeDirectory,
    ))!.cast<Map>())
      MediaDirectoryEntry(
        name: entry['name'] as String,
        kind: MediaEntryKind.values.byName(entry['kind'] as String),
      ),
  ];
  @override
  Future<Uint8List> read(String relativePath, {int? maxBytes}) async =>
      (await _call<Uint8List>('read', relativePath, {'maxBytes': ?maxBytes}))!;
  @override
  Future<bool> isWritable(String relativeDirectory) async =>
      (await _call<bool>('isWritable', relativeDirectory))!;
  @override
  Future<void> verifyDirectory(String relativeDirectory) async {
    if (await type(relativeDirectory) != MediaEntryKind.directory)
      throw pathOutsideRoot;
  }

  @override
  Future<void> createDirectory(String relativeDirectory) =>
      _call<void>('mkdir', relativeDirectory);
  @override
  Future<void> writeAtomic(String relativePath, Uint8List bytes) =>
      _call<void>('writeAtomic', relativePath, {'bytes': bytes});
  @override
  Future<void> rename(String from, String to, {bool replace = false}) {
    checkedRelativeParts(to);
    return _call<void>('rename', from, {'to': to, 'replace': replace});
  }

  @override
  Future<void> delete(String relativePath) =>
      _call<void>('delete', relativePath);
  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _invoke<void>(_channel, 'close', {'handle': _handle});
  }
}
