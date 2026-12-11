import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';

/// Immutable presentation data for the mobile-network Wi-Fi-only confirmation
/// sheet (`U6-wifi-only`).
@immutable
class PhoneWifiAskSheetData {
  const PhoneWifiAskSheetData({
    this.title = '正在用移动网络',
    this.subtitle = '设置 · 只在 Wi-Fi 播放',
    this.playAnywayLabel = '这次照样播 · 约 6.3 GB / 时',
    this.queueDownloadLabel = '加入下载 · 连上 Wi-Fi 再下',
  });

  final String title;
  final String subtitle;
  final String playAnywayLabel;
  final String queueDownloadLabel;
}

/// Reusable content for the mobile-network Wi-Fi-only prompt sheet, used in
/// both portrait detail/home flows and landscape mid-playback network switches.
class PhoneWifiAskSheetContent extends StatelessWidget {
  const PhoneWifiAskSheetContent({
    super.key,
    required this.data,
    this.onPlayAnyway,
    this.onQueueDownload,
    this.onCancel,
  });

  final PhoneWifiAskSheetData data;
  final VoidCallback? onPlayAnyway;
  final VoidCallback? onQueueDownload;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return Column(
      key: const Key('phone_wifi_ask_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            EvIcon(
              EvIcons.cell,
              size: 30,
              color: PhoneColors.warning(theme),
              active: true,
              accentColor: PhoneColors.warning(theme),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.title,
                    style: PhoneText.body(theme, size: 20, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    data.subtitle,
                    style: PhoneText.meta(theme, size: 15),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        PhoneButton(
          key: const Key('phone_wifi_ask_play_anyway'),
          label: data.playAnywayLabel,
          icon: EvIcons.play,
          height: PhoneMetrics.buttonLargeHeight,
          expand: true,
          style: PhoneButtonStyle.primary,
          onTap: onPlayAnyway,
        ),
        const SizedBox(height: 10),
        PhoneButton(
          key: const Key('phone_wifi_ask_queue_download'),
          label: data.queueDownloadLabel,
          icon: EvIcons.download,
          height: PhoneMetrics.buttonLargeHeight,
          expand: true,
          style: PhoneButtonStyle.secondary,
          onTap: onQueueDownload,
        ),
        const SizedBox(height: 10),
        PhoneButton(
          key: const Key('phone_wifi_ask_cancel'),
          label: '取消',
          height: PhoneMetrics.buttonLargeHeight,
          expand: true,
          style: PhoneButtonStyle.plain,
          onTap: onCancel,
        ),
      ],
    );
  }
}
