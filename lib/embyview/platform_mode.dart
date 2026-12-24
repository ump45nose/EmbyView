import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show appFlavor;

import '../util/platform_detection.dart';

/// Compile-time switch allowing macOS builds to run the phone layout for
/// development and preview.
const bool kEmbyViewForcePhone = bool.fromEnvironment('EMBYVIEW_FORCE_PHONE');

/// Canonical check for whether the current device uses the EmbyView phone UI:
/// Android non-TV on the `embyview` flavor, or macOS with [forcePhone] enabled.
bool isEmbyViewPhoneDevice({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
  bool isMacOS = false,
  bool forcePhone = false,
}) => (isAndroid && !isTV && flavor == 'embyview') || (isMacOS && forcePhone);

/// Live phone-UI predicate shared by app routing and platform-specific copy.
bool get isEmbyViewPhone => isEmbyViewPhoneDevice(
  isAndroid: PlatformDetection.isAndroid,
  isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
  flavor: appFlavor,
  isMacOS: PlatformDetection.isMacOS,
  forcePhone: kEmbyViewForcePhone,
);

/// Canonical check for the EmbyView Android TV build (TV hardware, not a
/// phone-layout capable device, `embyview` flavor).
bool isEmbyViewAndroidTvDevice({
  required bool isAndroid,
  required bool isTV,
  required String? flavor,
}) => isAndroid && isTV && flavor == 'embyview';

/// Live Android TV predicate shared by app routing and preference defaults.
bool get isEmbyViewAndroidTv => isEmbyViewAndroidTvDevice(
  isAndroid: PlatformDetection.isAndroid,
  isTV: PlatformDetection.isTV && !PlatformDetection.canUsePhoneLayout,
  flavor: appFlavor,
);

/// "This device" in copy shared by Mac, Windows and TV. The Mac form ends with
/// the space that separates a Latin word from the Chinese after it.
String get evThisDevice => isEmbyViewAndroidTv
    ? '这台电视'
    : switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.linux => '这台电脑',
        _ => '这台 Mac ',
      };

bool get _isMacCopy => evThisDevice.contains('Mac');

/// Where secrets are kept, in words this device's user knows.
String get evKeyStore => _isMacCopy ? '本机钥匙串' : '本机';

/// Anime4K ships with the Mac player only.
bool get evOffersAnime4k => _isMacCopy;
