import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../data/services/local_notification_bootstrap.dart';
import 'scoped_offline_repository.dart';

/// One phone scheduler slot. Both transports wait on the same gate until
/// Android acknowledges startForeground, the engine binding and the wake lock.
class PhoneForeground with WidgetsBindingObserver {
  PhoneForeground(
    this._publish, {
    this.onWaiting,
    this.timeout = const Duration(seconds: 10),
  });
  final Duration timeout;
  String? _key;

  static String key(PhoneOfflineRepository repo, String id) => sha256
      .convert(utf8.encode(jsonEncode([repo.serverId, repo.userId, id])))
      .toString();

  static Future<void> clearTimeout(String owner) async {
    try {
      if (await PhoneDownloadSettings._channel.invokeMethod<bool>(
            'clearTimeout',
            owner,
          ) ==
          true) {
        return;
      }
    } catch (_) {
      // The durable row is already paused. A later startup can retry.
    }
    debugPrint('[EmbyView:download] timeout acknowledgement failed');
  }

  // Read before the queue subscribes to DB changes or drains. Acknowledge
  // only after the pause has reached the scoped database.
  static Future<void> restoreTimeouts(
    PhoneOfflineRepository repo, {
    List<String>? markers,
    Future<List<String>?> Function()? read,
    Future<void> Function(String)? acknowledge,
  }) async {
    if (markers == null && read == null && !Platform.isAndroid) return;
    final List<String>? pending;
    try {
      pending =
          markers ??
          await (read?.call() ??
              PhoneDownloadSettings._channel.invokeListMethod<String>(
                'timeouts',
              ));
    } catch (_) {
      debugPrint('[EmbyView:download] timeout markers unavailable');
      return;
    }
    if (pending == null || pending.isEmpty) return;
    for (final row in await repo.getItems()) {
      final owner = key(repo, row.itemId);
      if (!pending.contains(owner)) continue;
      await repo.patchQueue(
        row.itemId,
        (raw) => raw['EmbyViewDownloadPaused'] = true,
      );
      await (acknowledge ?? clearTimeout)(owner);
    }
  }

  static final PhoneForeground? android = Platform.isAndroid
      ? _android()
      : null;

  static PhoneForeground _android() {
    const channel = PhoneDownloadSettings._channel;
    late final PhoneForeground host;
    host = PhoneForeground((percent) async {
      if (percent == null) {
        await channel.invokeMethod<bool>('release');
      } else if (await channel.invokeMethod<bool>('publish', {
            'owner': host._key,
            'percent': percent,
          }) !=
          true) {
        throw StateError('Foreground unavailable');
      }
    }, onWaiting: _waitingNotice);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'interrupted') await host.interrupted();
    });
    WidgetsBinding.instance.addObserver(host);
    return host;
  }

  static Future<void> _waitingNotice(bool waiting) async {
    final bootstrap = LocalNotificationBootstrap.instance;
    await bootstrap.initialize();
    if (!waiting) {
      await bootstrap.plugin.cancel(id: 4405);
      return;
    }
    await bootstrap.plugin.show(
      id: 4405,
      title: '下载已暂停',
      body: '请回到应用继续下载',
      payload: '/embyview/downloads',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'moonfin_downloads',
          '下载',
          onlyAlertOnce: true,
        ),
      ),
    );
  }

  final Future<void> Function(int?) _publish;
  final Future<void> Function(bool)? onWaiting;
  Object? _owner;
  String? _id;
  void Function(bool)? _gate;
  Future<void> Function()? _onTimeout;
  int _percent = -1;
  bool _paused = false, _blocked = false, _waiting = false;
  Future<void> _tail = Future.value();

  bool waitingFor(String id) => _id == id && _waiting;
  bool get _eligible => _owner != null && !_paused && !_blocked;

  Future<void> begin(
    Object owner,
    String id, {
    String? key,
    bool paused = false,
    bool blocked = false,
    void Function(bool)? gate,
    Future<void> Function()? onTimeout,
  }) {
    _gate?.call(false);
    _owner = owner;
    _key = key;
    _id = id;
    _gate = gate;
    _onTimeout = onTimeout;
    _paused = paused;
    _blocked = blocked;
    _percent = -1;
    return _sync();
  }

  Future<void> progress(Object owner, double value) {
    if (!identical(owner, _owner)) return _tail;
    final percent = value < 0 ? -1 : (value * 100).floor().clamp(0, 99);
    if (_percent == percent) return _tail;
    _percent = percent;
    if (!_eligible || _waiting) return _tail;
    return _tail = _tail.then((_) async {
      if (!identical(owner, _owner) || !_eligible || _waiting) return;
      try {
        await _publish(percent).timeout(timeout);
      } catch (_) {
        // A failed progress repaint does not invalidate the running service.
        debugPrint('[EmbyView:download] notification update unavailable');
      }
    });
  }

  Future<void> pause(String id, bool paused) {
    if (_id != id || (_paused == paused && !_waiting)) return _tail;
    _paused = paused;
    return _sync();
  }

  Future<void> networkBlocked(String id, bool blocked) {
    if (_id != id || _blocked == blocked) return _tail;
    _blocked = blocked;
    return _sync();
  }

  Future<void> interrupted() async {
    final id = _id;
    if (id == null) return;
    final callback = _onTimeout;
    final stopped = pause(id, true);
    await callback?.call();
    await stopped;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _eligible && _waiting) {
      unawaited(_sync());
    }
  }

  Future<void> finish(Object owner) {
    if (!identical(owner, _owner)) return _tail;
    _onTimeout = null;
    _owner = _id = null;
    _gate?.call(false);
    _gate = null;
    return _sync();
  }

  Future<void> _sync() {
    _gate?.call(true);
    final owner = _owner;
    return _tail = _tail.then((_) async {
      if (!identical(owner, _owner)) return;
      final start = _eligible;
      var waiting = false;
      try {
        await _publish(start ? _percent : null).timeout(timeout);
      } on TimeoutException {
        waiting = start;
        // Serialized release also covers a successful native start whose
        // reply was lost. Never let a missing release reply block a retry.
        if (start) unawaited(_publish(null).catchError((_) {}));
      } catch (_) {
        waiting = start;
        debugPrint('[EmbyView:download] foreground service unavailable');
      }
      if (!identical(owner, _owner)) return;
      final changed = _waiting != waiting;
      _waiting = waiting;
      if (start && _eligible) _gate?.call(waiting);
      if (changed) {
        try {
          await onWaiting?.call(waiting);
        } catch (_) {
          // Notification permission can be denied. Keep the gate closed.
        }
      }
    });
  }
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
