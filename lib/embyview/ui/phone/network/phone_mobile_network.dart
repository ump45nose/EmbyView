import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';

/// Simplified network transport category used by phone mobile-network rules.
enum PhoneNetworkKind { wifi, cellular, offline, other }

/// Deprecated legacy start-of-playback decision kept only until
/// `test/embyview/logic/mobile_network_playback_test.dart` stops referencing it.
/// Phone UI now calls shared `mobileNetworkPlaybackDecision` directly.
@Deprecated('Use shared mobileNetworkPlaybackDecision in logic/player/')
enum PhonePlaybackStartDecision {
  playDirectly,
  playWithPill,
  askWifiOnly,
}

/// Deprecated legacy mid-playback network switch action kept only for
/// `test/embyview/logic/mobile_network_playback_test.dart`.
@Deprecated('Use shared mobileNetworkPlaybackDecision in logic/player/')
enum PhoneNetworkSwitchAction {
  none,
  showPillOnly,
  showPillAndPauseAsk,
}

/// Maps `connectivity_plus` results into [PhoneNetworkKind].
/// Wi-Fi or Ethernet takes precedence over cellular when multiple interfaces are up.
PhoneNetworkKind classifyConnectivityResults(List<ConnectivityResult> results) {
  if (results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet)) {
    return PhoneNetworkKind.wifi;
  }
  if (results.contains(ConnectivityResult.mobile)) {
    return PhoneNetworkKind.cellular;
  }
  if (results.isEmpty || results.every((r) => r == ConnectivityResult.none)) {
    return PhoneNetworkKind.offline;
  }
  return PhoneNetworkKind.other;
}

@Deprecated('Use shared mobileNetworkPlaybackDecision in logic/player/')
PhonePlaybackStartDecision decideMobileNetworkPlayback({
  required PhoneNetworkKind network,
  required MobileNetworkPlaybackPolicy policy,
}) {
  if (network != PhoneNetworkKind.cellular) {
    return PhonePlaybackStartDecision.playDirectly;
  }
  return switch (policy) {
    MobileNetworkPlaybackPolicy.original => PhonePlaybackStartDecision.playWithPill,
    MobileNetworkPlaybackPolicy.wifiOnly => PhonePlaybackStartDecision.askWifiOnly,
    MobileNetworkPlaybackPolicy.never => PhonePlaybackStartDecision.askWifiOnly,
  };
}

@Deprecated('Use shared mobileNetworkPlaybackDecision in logic/player/')
PhoneNetworkSwitchAction decideInPlayerNetworkSwitch({
  required PhoneNetworkKind previous,
  required PhoneNetworkKind next,
  required MobileNetworkPlaybackPolicy policy,
}) {
  if (previous == PhoneNetworkKind.cellular || next != PhoneNetworkKind.cellular) {
    return PhoneNetworkSwitchAction.none;
  }
  return switch (policy) {
    MobileNetworkPlaybackPolicy.original => PhoneNetworkSwitchAction.showPillOnly,
    MobileNetworkPlaybackPolicy.wifiOnly => PhoneNetworkSwitchAction.showPillAndPauseAsk,
    MobileNetworkPlaybackPolicy.never => PhoneNetworkSwitchAction.showPillAndPauseAsk,
  };
}

/// Session-scoped one-time mobile-network permission holder for Android phone.
///
/// The actual playback decision (`play` / `ask` / `block`) is evaluated by the
/// shared `mobileNetworkPlaybackDecision(...)` rule in `logic/player/`.
/// This holder only tracks the per-viewing one-time grant and cross-route
/// handoff when the user chooses "这次照样播" under `wifiOnly` ("先问").
class PhoneMobilePlaybackPermit {
  PhoneMobilePlaybackPermit({bool initiallyAllowedOnce = false})
      : _allowedOnce = initiallyAllowedOnce;

  bool _allowedOnce;

  bool get allowedOnceForSession => _allowedOnce;

  void grantForCurrentViewing() {
    _allowedOnce = true;
  }

  void revoke() {
    _allowedOnce = false;
  }

  @Deprecated('Use shared mobileNetworkPlaybackDecision in logic/player/')
  bool isPermitted({
    required PhoneNetworkKind network,
    required MobileNetworkPlaybackPolicy policy,
  }) {
    if (network != PhoneNetworkKind.cellular) return true;
    return switch (policy) {
      MobileNetworkPlaybackPolicy.original => true,
      MobileNetworkPlaybackPolicy.wifiOnly => _allowedOnce,
      MobileNetworkPlaybackPolicy.never => false,
    };
  }

  // One-shot handoff from pre-launch ask sheet (Home/Detail) or in-player
  // reopen ("这次照样播" / version switch) to the next PhonePlayerPage, bound to
  // a specific [itemId] with a 30-second TTL so it never leaks to another item.
  static String? _pendingItemId;
  static DateTime? _pendingIssuedAt;
  static const Duration pendingGrantTtl = Duration(seconds: 30);

  static void armPendingLaunchGrant(String itemId, {DateTime? now}) {
    if (itemId.isEmpty) {
      clearPendingLaunchGrant();
      return;
    }
    _pendingItemId = itemId;
    _pendingIssuedAt = now ?? DateTime.now();
  }

  static bool takePendingLaunchGrant(String itemId, {DateTime? now}) {
    final armedId = _pendingItemId;
    final issuedAt = _pendingIssuedAt;
    if (armedId == null || issuedAt == null) return false;
    final current = now ?? DateTime.now();
    if (current.difference(issuedAt) > pendingGrantTtl) {
      clearPendingLaunchGrant();
      return false;
    }
    if (armedId != itemId) return false;
    clearPendingLaunchGrant();
    return true;
  }

  static void clearPendingLaunchGrant() {
    _pendingItemId = null;
    _pendingIssuedAt = null;
  }
}

/// Resolves total media bitrate in bps for mobile-network traffic estimation.
///
/// Priority:
/// 1. Explicit container/total [totalBitrateBps] when positive.
/// 2. Sum of positive [videoBitrateBps] + [audioBitrateBps].
/// 3. Container [fileSizeBytes] divided by [duration].
int? resolveTotalBitrateBps({
  int? totalBitrateBps,
  int? videoBitrateBps,
  int? audioBitrateBps,
  int? fileSizeBytes,
  Duration? duration,
}) {
  if (totalBitrateBps != null && totalBitrateBps > 0) {
    return totalBitrateBps;
  }
  final v = (videoBitrateBps != null && videoBitrateBps > 0) ? videoBitrateBps : 0;
  final a = (audioBitrateBps != null && audioBitrateBps > 0) ? audioBitrateBps : 0;
  if (v + a > 0) {
    return v + a;
  }
  final sec = duration?.inSeconds ?? 0;
  if (fileSizeBytes != null && fileSizeBytes > 0 && sec > 0) {
    return (fileSizeBytes * 8) ~/ sec;
  }
  return null;
}

/// Estimates hourly data usage in GB (decimal, 1 GB = 10^9 bytes) from [bitrateBps].
/// Formula: `bitrateBps * 3600 / 8 / 1e9`. Returns `null` when bitrate is unknown.
double? estimateHourlyTrafficGb(int? bitrateBps) {
  if (bitrateBps == null || bitrateBps <= 0) return null;
  return (bitrateBps * 3600.0 / 8.0) / 1000000000.0;
}

/// Formats hourly traffic estimate for UI display (one decimal place, or `流量未知`).
String formatHourlyTraffic(int? bitrateBps) {
  final gb = estimateHourlyTrafficGb(bitrateBps);
  if (gb == null) return '流量未知';
  return '约 ${gb.toStringAsFixed(1)} GB / 时';
}

/// Short policy label shown inside the player's mobile-network reminder pill.
String mobilePolicyPillLabel(MobileNetworkPlaybackPolicy policy) => switch (policy) {
  MobileNetworkPlaybackPolicy.original => '原画',
  MobileNetworkPlaybackPolicy.wifiOnly => '只在 Wi-Fi',
  MobileNetworkPlaybackPolicy.never => '不播',
};

/// Settings row summary text for the mobile-network policy.
String mobilePolicySettingsSummary(MobileNetworkPlaybackPolicy policy) => switch (policy) {
  MobileNetworkPlaybackPolicy.original => '原画 · 起播提醒',
  MobileNetworkPlaybackPolicy.wifiOnly => '只在 Wi-Fi',
  MobileNetworkPlaybackPolicy.never => '不播',
};

/// Builds the full reminder pill label: `移动网络 · <策略> · <流量>`.
String formatMobileNetworkPillText({
  required MobileNetworkPlaybackPolicy policy,
  int? bitrateBps,
}) => '移动网络 · ${mobilePolicyPillLabel(policy)} · ${formatHourlyTraffic(bitrateBps)}';

/// Builds the primary action label on the Wi-Fi-only prompt sheet.
String formatWifiOnlyPlayAnywayLabel(int? bitrateBps) =>
    '这次照样播 · ${formatHourlyTraffic(bitrateBps)}';

/// Injectable network monitor so tests can drive Wi-Fi / cellular transitions.
abstract interface class PhoneNetworkMonitor {
  Future<PhoneNetworkKind> currentNetwork();
  Stream<PhoneNetworkKind> get onNetworkChanged;
}

/// Default [PhoneNetworkMonitor] backed by `connectivity_plus`.
class ConnectivityPhoneNetworkMonitor implements PhoneNetworkMonitor {
  ConnectivityPhoneNetworkMonitor({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  static final PhoneNetworkMonitor shared = ConnectivityPhoneNetworkMonitor();

  @override
  Future<PhoneNetworkKind> currentNetwork() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return classifyConnectivityResults(results);
    } catch (_) {
      return PhoneNetworkKind.other;
    }
  }

  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => _connectivity
      .onConnectivityChanged
      .map(classifyConnectivityResults)
      .distinct();
}

/// Download queue port called by the mobile-network Wi-Fi-only prompt.
abstract interface class PhoneDownloadQueue {
  Future<String> enqueueWhenWifi(PlayTarget target);
}
