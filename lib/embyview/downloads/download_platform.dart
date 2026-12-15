import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/database/offline_database.dart';
import '../../data/services/storage_path_service.dart';
import 'scoped_offline_repository.dart';

enum DownloadPlatform {
  unsupported,
  androidPhone,
  desktop;

  static DownloadPlatform resolve({
    required bool isAndroid,
    required bool isPhone,
    required bool isTv,
    required bool isMacOS,
    required bool isWindows,
  }) {
    if (isAndroid && isTv) return unsupported;
    if (isAndroid && isPhone) return androidPhone;
    if (isMacOS || isWindows) return desktop;
    return unsupported;
  }

  bool get supportsDownloads => this != unsupported;
  bool get supportsWifiOnly => this == androidPhone;

  PhoneOfflineRepository? repository(
    OfflineDatabase db,
    String serverId,
    String userId, {
    PhoneOfflineRepository? phoneRepository,
  }) => !supportsDownloads
      ? null
      : this == androidPhone && phoneRepository != null
      ? phoneRepository
      : PhoneOfflineRepository(db, serverId, userId: userId);
}

/// Desktop downloads always stay in the app's private support directory.
/// The inherited image/staging helpers resolve through this same root.
class DesktopDownloadStorage extends StoragePathService {
  DesktopDownloadStorage({Future<Directory> Function()? applicationSupport})
    : _applicationSupport =
          applicationSupport ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _applicationSupport;
  Directory? _root;

  @override
  Future<Directory> getOfflineRoot() async {
    final root = _root ??= Directory(
      p.join((await _applicationSupport()).path, 'EmbyView', 'Downloads'),
    );
    await root.create(recursive: true);
    return root;
  }
}
