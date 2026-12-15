import '../../contracts/preferences.dart';

/// Semantic tone for NAS media folder status indicators.
enum MediaFolderBadgeTone { ok, warn, error }

/// Pure presentation model for NAS / media folder status, shared by
/// Settings -> Subtitles and the first-run onboarding card.
final class MediaFolderDisplay {
  const MediaFolderDisplay({
    required this.isSmb,
    required this.configured,
    required this.statusLabel,
    required this.statusTone,
    required this.locationSummary,
    required this.settingsSubtitle,
    required this.mappingTitle,
    required this.mappingSubtitle,
    required this.onboardingLabel,
    required this.onboardingSubtitle,
    required this.onboardingActionLabel,
    required this.usesLocalFolderPicker,
    required this.embyRoot,
  });

  factory MediaFolderDisplay.fromStatus(MediaFolderStatus status) {
    final isSmb = status.kind == MediaFolderKind.smb || status.smb != null;
    final configured = status.state == MediaFolderState.authorized;
    if (isSmb) {
      final smb = status.smb;
      final smbPath = _formatSmbPath(smb);
      final root = _effectiveEmbyRoot(smb?.embyRoot, status.embyRoot);
      final locationSummary = smbPath.isNotEmpty
          ? (root.isNotEmpty ? '$smbPath · $root' : smbPath)
          : '尚未配置 SMB 共享';
      final (statusLabel, statusTone) = switch (status.state) {
        MediaFolderState.authorized =>
          status.writable == false
              ? ('SMB 已连接 · 只读', MediaFolderBadgeTone.warn)
              : status.writable == true
              ? ('SMB 已连接 · 可写', MediaFolderBadgeTone.ok)
              : ('SMB 已连接', MediaFolderBadgeTone.ok),
        MediaFolderState.unmounted => ('SMB 无法连接', MediaFolderBadgeTone.warn),
        MediaFolderState.denied => ('SMB 拒绝访问', MediaFolderBadgeTone.error),
        MediaFolderState.invalid => ('SMB 凭据失效', MediaFolderBadgeTone.error),
        MediaFolderState.unconfigured => ('未配置 SMB', MediaFolderBadgeTone.warn),
      };
      final onboardingLabel = smbPath.isNotEmpty
          ? (root.isNotEmpty ? '$smbPath · $root' : smbPath)
          : (root.isNotEmpty ? 'SMB · $root' : '已配置 SMB');
      final mappingSubtitle = smbPath.isNotEmpty
          ? '已通过 SMB 访问 $smbPath，将 Emby 媒体根路径（${root.isNotEmpty ? root : '/mnt/media'}）映射到共享目录'
          : '通过 SMB 访问 NAS 共享，将 Emby 媒体根路径（默认 /mnt/media）映射到共享目录';
      return MediaFolderDisplay(
        isSmb: true,
        configured: configured,
        statusLabel: statusLabel,
        statusTone: statusTone,
        locationSummary: locationSummary,
        settingsSubtitle:
            '$locationSummary · 文件名按 Emby 规则（片名.zh.ass），写完通知 Emby 重新识别',
        mappingTitle: 'SMB 媒体根路径映射',
        mappingSubtitle: mappingSubtitle,
        onboardingLabel: onboardingLabel,
        onboardingSubtitle:
            'AI 字幕和下载的字幕通过 SMB 写到片子同目录，电视、手机上的 Emby 也能用。',
        onboardingActionLabel: '去设置…',
        usesLocalFolderPicker: false,
        embyRoot: root.isNotEmpty ? root : '/mnt/media',
      );
    }

    final localRoot = status.localRoot?.trim() ?? '';
    final root = _effectiveEmbyRoot(null, status.embyRoot);
    final locationSummary =
        localRoot.isNotEmpty ? localRoot : '尚未授权本机目录';
    final (statusLabel, statusTone) = switch (status.state) {
      MediaFolderState.authorized =>
        status.writable == false
            ? ('已挂载 · 只读', MediaFolderBadgeTone.warn)
            : status.writable == true
            ? ('已挂载 · 可写', MediaFolderBadgeTone.ok)
            : ('已授权', MediaFolderBadgeTone.ok),
      MediaFolderState.unmounted => ('未挂载', MediaFolderBadgeTone.warn),
      MediaFolderState.denied => ('拒绝访问', MediaFolderBadgeTone.error),
      MediaFolderState.invalid => ('授权失效', MediaFolderBadgeTone.error),
      MediaFolderState.unconfigured => ('未配置', MediaFolderBadgeTone.warn),
    };
    return MediaFolderDisplay(
      isSmb: false,
      configured: configured,
      statusLabel: statusLabel,
      statusTone: statusTone,
      locationSummary: locationSummary,
      settingsSubtitle:
          '$locationSummary · 文件名按 Emby 规则（片名.zh.ass），写完通知 Emby 重新识别',
      mappingTitle: 'Emby 媒体根路径映射',
      mappingSubtitle: '将 Emby 返回的媒体根路径（默认 /mnt/media）映射到本机已挂载目录',
      onboardingLabel: localRoot.isNotEmpty ? localRoot : '已授权本机目录',
      onboardingSubtitle:
          'AI 字幕和下载的字幕写到片子同目录，电视、手机上的 Emby 也能用。需要允许访问 NAS 的媒体文件夹。',
      onboardingActionLabel: '选择文件夹…',
      usesLocalFolderPicker: true,
      embyRoot: root.isNotEmpty ? root : '/mnt/media',
    );
  }

  static String _formatSmbPath(SmbMediaFolderConfig? smb) {
    if (smb == null) return '';
    final host = smb.host.trim();
    final share = smb.share.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (host.isEmpty || share.isEmpty) return '';
    final hostPart = smb.port != 445 ? '$host:${smb.port}' : host;
    final dir = smb.directory.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return dir.isEmpty ? 'smb://$hostPart/$share' : 'smb://$hostPart/$share/$dir';
  }

  static String _effectiveEmbyRoot(String? primary, String fallback) {
    final p = primary?.trim() ?? '';
    if (p.isNotEmpty) return p;
    return fallback.trim();
  }

  final bool isSmb;
  final bool configured;
  final String statusLabel;
  final MediaFolderBadgeTone statusTone;
  final String locationSummary;
  final String settingsSubtitle;
  final String mappingTitle;
  final String mappingSubtitle;
  final String onboardingLabel;
  final String onboardingSubtitle;
  final String onboardingActionLabel;
  final bool usesLocalFolderPicker;
  final String embyRoot;
}
