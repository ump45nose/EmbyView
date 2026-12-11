import 'dart:async';

import 'package:flutter/services.dart';

/// The standalone login and signed-in phone shell share the portrait lock.
abstract final class PhonePortraitOrientation {
  static Object? _owner;

  static void acquire(Object owner) {
    _owner = owner;
    unawaited(SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]));
  }

  static void release(Object owner) {
    // Flutter can mount the next host before disposing the previous one.
    if (!identical(_owner, owner)) return;
    _owner = null;
    unawaited(SystemChrome.setPreferredOrientations(const []));
  }
}
