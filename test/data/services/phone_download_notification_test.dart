import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/download_notification_service.dart';
import 'package:moonfin/util/platform_detection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'phone results cannot replace Media3 and TV keeps the upstream ID',
    () async {
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final ids = <int>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        PlatformDetection.setTvMode(false);
        debugDefaultTargetPlatformOverride = null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'show') {
          ids.add((call.arguments as Map)['id'] as int);
        }
        return true;
      });
      final service = DownloadNotificationService();
      await service.initialize();
      await service.showComplete(itemName: 'episode');
      await service.showError(itemName: 'episode', error: 'offline');
      expect(ids, [4406, 4406]);
      PlatformDetection.setTvMode(true);
      await service.showComplete(itemName: 'episode');
      expect(ids.last, 1001);
    },
  );
}
