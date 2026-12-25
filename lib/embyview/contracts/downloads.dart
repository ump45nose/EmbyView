import 'media.dart';

enum DownloadResultStatus { queued, waitingWifi, alreadyDownloaded, failed }

/// Outcome of a download request, separate from the ongoing transfer state.
class DownloadResult {
  const DownloadResult(this.status, this.message);
  const DownloadResult.failed(String message)
    : this(DownloadResultStatus.failed, message);

  static const queued = DownloadResult(DownloadResultStatus.queued, '已加入下载');
  static const waitingWifi = DownloadResult(
    DownloadResultStatus.waitingWifi,
    '已加入下载 · 等 Wi-Fi',
  );
  static const alreadyDownloaded = DownloadResult(
    DownloadResultStatus.alreadyDownloaded,
    '已下载',
  );

  final DownloadResultStatus status;
  final String message;

  bool get isAdded =>
      status == DownloadResultStatus.queued ||
      status == DownloadResultStatus.waitingWifi;
}

/// Download queue port called by the mobile-network Wi-Fi-only prompt.
abstract interface class PhoneDownloadQueue {
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target);
}
