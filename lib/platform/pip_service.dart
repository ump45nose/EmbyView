import 'dart:async';

import 'package:flutter/services.dart';

import '../util/platform_detection.dart';

class PipService {
  static const _androidChannel = MethodChannel('org.moonfin.androidtv/pip');
  static const _iosChannel = MethodChannel('org.moonfin.ios/pip');

  MethodChannel? get _activeChannel {
    if (PlatformDetection.isAndroid) return _androidChannel;
    if (PlatformDetection.isIOS) return _iosChannel;
    return null;
  }

  bool _isInPiP = false;
  bool get isInPiP => _isInPiP;

  Object? _autoPiPOwner;

  bool _isIosPiPInitialized = false;

  bool _isScreenLocked = false;
  bool get isScreenLocked => _isScreenLocked;

  final _pipChangedController = StreamController<bool>.broadcast();
  Stream<bool> get onPiPChanged => _pipChangedController.stream;

  final _actionController = StreamController<String>.broadcast();
  Stream<String> get onPiPAction => _actionController.stream;

  final _screenLockController = StreamController<bool>.broadcast();
  Stream<bool> get onScreenLock => _screenLockController.stream;

  final _userLeftAppController = StreamController<void>.broadcast();

  /// Fires when the viewer chose to leave, through home, recents or another
  /// app. A screensaver or a call taking the foreground does not raise this.
  Stream<void> get onUserLeftApp => _userLeftAppController.stream;

  bool _disposed = false;

  PipService() {
    final channel = _activeChannel;
    if (channel != null) {
      channel.setMethodCallHandler(_handleMethod);
    }
  }

  Future<dynamic> _handleMethod(MethodCall call) async {
    if (_disposed) return null;
    switch (call.method) {
      case 'onPiPChanged':
        _isInPiP = call.arguments as bool;
        if (!_pipChangedController.isClosed) {
          _pipChangedController.add(_isInPiP);
        }
        return null;
      case 'onPiPAction':
        if (!_actionController.isClosed) {
          _actionController.add(call.arguments as String);
        }
        return null;
      case 'onScreenLock':
        _isScreenLocked = call.arguments as bool;
        if (!_screenLockController.isClosed) {
          _screenLockController.add(_isScreenLocked);
        }
        return null;
      case 'onUserLeftApp':
        if (!_userLeftAppController.isClosed) {
          _userLeftAppController.add(null);
        }
        return null;
      case 'onPipReady':
        // Native has a bindable PiP source, so PiP requests work from
        // here on.
        _isIosPiPInitialized = true;
        return null;
      default:
        return null;
    }
  }

  Future<void> enableAutoPiP(bool enabled, {Object? owner}) async {
    if (enabled) {
      _autoPiPOwner = owner;
    } else if (owner != null && !identical(_autoPiPOwner, owner)) {
      return;
    } else {
      _autoPiPOwner = null;
    }
    final channel = _activeChannel;
    if (channel == null) return;
    try {
      if (PlatformDetection.isAndroid) {
        await channel.invokeMethod('enableAutoPiP', {'enabled': enabled});
      } else if (PlatformDetection.isIOS && !enabled) {
        await channel.invokeMethod('dismissPiP');
      }
    } catch (_) {}
  }

  Future<bool> startIosPiP() async {
    if (!PlatformDetection.isIOS) return false;
    if (!_isIosPiPInitialized) {
      return false;
    }
    try {
      await _iosChannel.invokeMethod('startPiP');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateIosTimeline({
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
  }) async {
    if (!PlatformDetection.isIOS || !_isIosPiPInitialized) return;
    try {
      await _iosChannel.invokeMethod('updateTimeline', {
        'positionMs': positionMs,
        'durationMs': durationMs,
        'isPlaying': isPlaying,
      });
    } catch (_) {}
  }

  Future<void> updatePiPActions({required bool isPlaying}) async {
    if (PlatformDetection.isAndroid && !_isInPiP) return;
    try {
      final channel = _activeChannel;
      if (channel == null) return;
      if (PlatformDetection.isAndroid) {
        await channel.invokeMethod('updatePiPActions', {'isPlaying': isPlaying});
      } else if (PlatformDetection.isIOS) {
        await channel.invokeMethod('updatePlaybackState', {'isPlaying': isPlaying});
      }
    } catch (_) {}
  }

  /// Phone-only: configures Android auto-PiP and the 2-or-3 button phone PiP action bar
  /// (back 10s, play/pause, optional next episode). TV continues using [enableAutoPiP].
  Future<void> configurePhonePiP({
    required bool autoEnterEnabled,
    required bool isPlaying,
    required bool hasNext,
    Object? owner,
  }) async {
    if (autoEnterEnabled) {
      _autoPiPOwner = owner;
    } else if (owner != null && !identical(_autoPiPOwner, owner)) {
      return;
    } else {
      _autoPiPOwner = null;
    }
    if (!PlatformDetection.isAndroid) return;
    try {
      await _androidChannel.invokeMethod('enableAutoPiP', {
        'enabled': autoEnterEnabled,
        'phoneActions': true,
        'isPlaying': isPlaying,
        'hasNext': hasNext,
      });
    } catch (_) {}
  }

  /// Phone-only: explicitly enters Android PiP mode with phone actions.
  Future<bool> enterPhonePiP({
    required bool isPlaying,
    required bool hasNext,
  }) async {
    if (!PlatformDetection.isAndroid) return false;
    try {
      final result = await _androidChannel.invokeMethod<bool>('enterPiP', {
        'phoneActions': true,
        'isPlaying': isPlaying,
        'hasNext': hasNext,
      });
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// Phone-only: updates PiP actions while in PiP mode (keeps phone action layout).
  Future<void> updatePhonePiPActions({
    required bool isPlaying,
    required bool hasNext,
  }) async {
    if (!PlatformDetection.isAndroid || !_isInPiP) return;
    try {
      await _androidChannel.invokeMethod('updatePiPActions', {
        'phoneActions': true,
        'isPlaying': isPlaying,
        'hasNext': hasNext,
      });
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _activeChannel?.setMethodCallHandler(null);
    _pipChangedController.close();
    _actionController.close();
    _screenLockController.close();
    _userLeftAppController.close();
  }
}
