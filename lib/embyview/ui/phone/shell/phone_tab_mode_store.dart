import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Display mode for the phone floating bottom tab bar (`设置 → 外观 → 底部标签`).
enum PhoneTabBarMode {
  iconAndText('both', '图标 + 文字'),
  icon('icon', '图标'),
  text('text', '文字');

  const PhoneTabBarMode(this.storageKey, this.label);

  final String storageKey;
  final String label;

  static PhoneTabBarMode parse(String? raw) => switch (raw?.trim().toLowerCase()) {
    'icon' => PhoneTabBarMode.icon,
    'text' => PhoneTabBarMode.text,
    'both' || 'iconandtext' || 'icon_and_text' => PhoneTabBarMode.iconAndText,
    _ => PhoneTabBarMode.iconAndText,
  };
}

/// Phone-local store for [PhoneTabBarMode], defaulting to [PhoneTabBarMode.iconAndText].
///
/// Persists to [SharedPreferences] when available and falls back to in-memory
/// state in headless widget tests.
class PhoneTabBarModeStore {
  PhoneTabBarModeStore._();

  static const _prefKey = 'ev_phone_tab_bar_mode';

  static final ValueNotifier<PhoneTabBarMode> notifier =
      ValueNotifier<PhoneTabBarMode>(PhoneTabBarMode.iconAndText);

  static bool _loaded = false;
  static int _writeEpoch = 0;

  static PhoneTabBarMode get current => notifier.value;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    final epoch = _writeEpoch;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (epoch != _writeEpoch) return;
      final raw = prefs.getString(_prefKey);
      if (raw != null && raw.isNotEmpty) {
        notifier.value = PhoneTabBarMode.parse(raw);
      }
    } catch (_) {
      // MissingPluginException in pure widget tests: keep in-memory default.
    }
  }

  static Future<void> setMode(PhoneTabBarMode mode) async {
    _loaded = true;
    _writeEpoch++;
    if (notifier.value != mode) {
      notifier.value = mode;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, mode.storageKey);
    } catch (_) {
      // Ignore persistence errors in headless tests.
    }
  }

  @visibleForTesting
  static void resetForTest([
    PhoneTabBarMode mode = PhoneTabBarMode.iconAndText,
  ]) {
    _loaded = true;
    notifier.value = mode;
  }
}
