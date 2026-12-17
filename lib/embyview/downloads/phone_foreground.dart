import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../data/services/local_notification_bootstrap.dart';

/// The phone scheduler runs one item at a time. The token distinguishes a
/// cancelled attempt from its replacement, even for the same episode.
class PhoneForeground {
  PhoneForeground(this._publish);

  static final PhoneForeground? android = Platform.isAndroid
      ? PhoneForeground(_AndroidProgress().publish)
      : null;
  final Future<void> Function(int?) _publish;
  Object? _owner;
  String? _id;
  Future<void> Function()? _onTimeout;
  int _percent = -1;
  bool _paused = false;
  Future<void> _tail = Future.value();

  Future<void> begin(
    Object owner,
    String id, {
    bool paused = false,
    Future<void> Function()? onTimeout,
  }) {
    _onTimeout = onTimeout;
    _owner = owner;
    _id = id;
    _paused = paused;
    _percent = -1;
    return _send(paused ? null : _percent);
  }

  Future<void> progress(Object owner, double value) {
    if (!identical(owner, _owner)) return _tail;
    final percent = value < 0 ? -1 : (value * 100).floor().clamp(0, 99);
    if (_percent == percent) return _tail;
    _percent = percent;
    return _paused ? _tail : _send(percent);
  }

  Future<void> pause(String id, bool paused) {
    if (_id != id || _paused == paused) return _tail;
    _paused = paused;
    return _send(paused ? null : _percent);
  }

  Future<void> finish(Object owner) {
    if (!identical(owner, _owner)) return _tail;
    _onTimeout = null;
    _owner = _id = null;
    return _paused ? _tail : _send(null);
  }

  Future<void> _send(int? percent) =>
      _tail = _tail.then((_) => _publish(percent)).catchError((Object error) {
        // A failed update cannot block the subsequent stop or the next job.
        debugPrint(
          '[EmbyView:download] notification error: ${error.runtimeType}',
        );
      });
}

class PhoneDownloadSettings {
  static const _channel = MethodChannel('embyview/downloads');
  static Future<bool> _call(String method) async =>
      Platform.isAndroid && await _channel.invokeMethod<bool>(method) == true;

  static Future<bool> isIgnoringBatteryOptimizations() =>
      _call('batteryExempt');
  static Future<bool> openBatterySettings() => _call('batterySettings');
  static Future<bool> openAppSettings() => _call('appSettings');
  static Future<bool> notificationsEnabled() => _call('notificationsEnabled');
  static Future<bool> openNotificationSettings() =>
      _call('notificationSettings');
}

class _AndroidProgress with WidgetsBindingObserver {
  static const _id = 4404;
  static const _route = '/embyview/downloads';
  final _bootstrap = LocalNotificationBootstrap.instance;
  bool _running = false;
  bool _pending = false;
  Timer? _deadline;
  bool _limited = false;

  // Target SDK 35+: dataSync gets six hours in the background, shared
  // across jobs. Leave time for the plugin to stop before Service.onTimeout.
  void _scheduleDeadline(AppLifecycleState? state) {
    if (!_limited || !_running || state == AppLifecycleState.resumed) {
      _deadline?.cancel();
      _deadline = null;
    } else {
      _deadline ??= Timer(const Duration(hours: 5, minutes: 55), () async {
        await PhoneForeground.android?._onTimeout?.call();
      });
    }
  }

  // A Wi-Fi-only queue can become eligible while the app is backgrounded.
  // Android 12+ can refuse foreground startup until the Activity returns.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _scheduleDeadline(state);
    if (state == AppLifecycleState.resumed && _pending) {
      final owner = PhoneForeground.android!;
      if (owner._owner != null && !owner._paused) {
        unawaited(owner._send(owner._percent));
      }
    }
  }

  Future<void> publish(int? percent) async {
    final android = _bootstrap.plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()!;
    if (_pending) WidgetsBinding.instance.removeObserver(this);
    _pending = false;
    try {
      if (percent == null) {
        if (!_running) return;
        try {
          await android.stopForegroundService();
          await _bootstrap.plugin.cancel(id: _id);
        } finally {
          _running = false;
          WidgetsBinding.instance.removeObserver(this);
          _scheduleDeadline(null);
          await PhoneDownloadSettings._call('release');
        }
        return;
      }
      const title = '正在下载';
      final body = percent < 0 ? '准备中' : '已下载 $percent%';
      final details = AndroidNotificationDetails(
        'moonfin_downloads',
        'Downloads',
        importance: Importance.low,
        priority: Priority.low,
        category: AndroidNotificationCategory.progress,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        showProgress: true,
        maxProgress: 100,
        indeterminate: percent < 0,
        progress: percent < 0 ? 0 : percent,
      );
      if (!_running) {
        await _bootstrap.initialize();
        // Notification permission controls visibility, never service startup.
        await android.startForegroundService(
          id: _id,
          title: title,
          body: body,
          notificationDetails: details,
          payload: _route,
          startType: AndroidServiceStartType.startNotSticky,
          foregroundServiceTypes: {
            AndroidServiceForegroundType.foregroundServiceTypeDataSync,
          },
        );
        _running = true;
        _limited = await PhoneDownloadSettings._call('retain');
        WidgetsBinding.instance.addObserver(this);
        _scheduleDeadline(WidgetsBinding.instance.lifecycleState);
      } else {
        await android.show(
          id: _id,
          title: title,
          body: body,
          notificationDetails: details,
          payload: _route,
        );
      }
    } on PlatformException {
      if (!_running && percent != null) {
        _pending = true;
        WidgetsBinding.instance.addObserver(this);
      }
      debugPrint('[EmbyView:download] foreground notification unavailable');
    }
  }
}
