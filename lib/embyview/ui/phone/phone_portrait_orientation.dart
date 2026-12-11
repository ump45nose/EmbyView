import 'dart:async';

import 'package:flutter/services.dart';

/// The standalone login and signed-in phone shell share the portrait lock.
abstract final class PhonePortraitOrientation {
  static final _owners = Set<Object>.identity();

  static void acquire(Object owner) {
    if (!_owners.add(owner) || _owners.length != 1) return;
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]),
    );
  }

  static void release(Object owner) {
    // Hosts can overlap and dispose in either order during navigation.
    if (!_owners.remove(owner) || _owners.isNotEmpty) return;
    unawaited(SystemChrome.setPreferredOrientations(const []));
  }
}
