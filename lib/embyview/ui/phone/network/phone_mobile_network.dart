import '../../../contracts/preferences.dart';
import '../../../logic/downloads/phone_mobile_network.dart';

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
