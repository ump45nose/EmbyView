import 'dart:typed_data';
import 'package:flutter/services.dart';

class ArchiveExtract {
  static const MethodChannel _channel = MethodChannel(
    'com.moonfin.archive_extract',
  );

  static Future<List<String>> extract7z({
    required String archivePath,
    required String destinationPath,
  }) async {
    final result = await _channel.invokeMethod<List<dynamic>>('extract7z', {
      'archivePath': archivePath,
      'destinationPath': destinationPath,
    });
    return result?.cast<String>() ?? [];
  }

  static Future<List<String>> list7zMembers(
    String archivePath,
    int maxBytes,
  ) async =>
      (await _channel.invokeListMethod<String>('list7zMembers', {
        'archivePath': archivePath,
        'maxBytes': maxBytes,
      })) ??
      [];

  static Future<Uint8List?> read7zMember(
    String archivePath,
    String member,
    int maxBytes,
  ) => _channel.invokeMethod<Uint8List>('read7zMember', {
    'archivePath': archivePath,
    'member': member,
    'maxBytes': maxBytes,
  });

  static Future<bool> get isSupported async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
