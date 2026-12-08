import '../../../anki/anki_channel.dart';
import '../../../contracts/accounts.dart';
import '../../../contracts/learning.dart';
import '../../../contracts/preferences.dart';
import '../../../contracts/subtitles.dart';
import '../downloads/phone_downloads_mapping.dart';
import '../network/phone_mobile_network.dart';
import 'phone_anki_page.dart';
import 'phone_settings_page.dart';
import 'phone_settings_subpages.dart';

/// Pure mapping helpers for Phone Settings (`PhoneSettingsPage`,
/// `PhoneAnkiSettingsPage`, `PhoneNasSettingsPage`).
/// Does not import `logic/` or `data/`.

String formatSubtitleLanguagesSummary(
  List<String> languages,
  SubtitleAutoMode autoMode,
) {
  if (autoMode == SubtitleAutoMode.off) return '关闭';
  if (languages.isEmpty) return '跟随影片';
  final first = subtitleLanguageLabel(languages.first);
  if (languages.length == 1) return first;
  return '$first 等 ${languages.length} 项';
}

String formatSubtitleSourcesSummary(
  Set<SubtitleSource> sources, {
  required bool missingSecrets,
}) {
  if (sources.isEmpty) return '已关闭';
  if (missingSecrets) return '已启用 ${sources.length} 项 · 缺密钥';
  return '已启用 ${sources.length} / ${SubtitleSource.values.length}';
}

String formatAiSummary({
  required bool apiKeyConfigured,
  required bool loadingSecrets,
  required String model,
}) {
  if (loadingSecrets) return '读取中…';
  if (!apiKeyConfigured) return '未配置密钥';
  final m = model.trim();
  return m.isEmpty ? '已配置' : '已配置 · $m';
}

String formatLearningModeSummary({
  required bool autoSaveWord,
  required Set<ExamTag> focusTags,
}) {
  final parts = <String>[
    autoSaveWord ? '自动收藏' : '手动收藏',
    '${focusTags.length} 个词表',
  ];
  return parts.join(' · ');
}

({String label, PhoneSettingsStatusTone tone, String detail}) mapPhoneNasStatus({
  required MediaFolderStatus status,
  MediaDirectoryVerification? verification,
  String? verifiedItemTitle,
}) {
  if (verification != null) {
    final ok =
        verification.readable &&
        verification.writable &&
        verification.failure == null;
    final detailParts = <String>[
      if (verification.mappedDirectory?.isNotEmpty == true)
        '映射目录 ${verification.mappedDirectory}',
      verification.readable ? '可读' : '不可读',
      verification.writable ? '可写' : '不可写',
      if (verifiedItemTitle?.isNotEmpty == true && verification.failure == null)
        '用《$verifiedItemTitle》验证通过',
      if (verification.failure != null) '失败：${verification.failure!.reason}',
    ];
    return (
      label: ok ? '验证通过 · 可写' : '验证失败',
      tone: ok ? PhoneSettingsStatusTone.ok : PhoneSettingsStatusTone.error,
      detail: detailParts.join(' · '),
    );
  }

  final (label, tone) = switch (status.state) {
    MediaFolderState.authorized =>
      status.writable == false
          ? ('已连接 · 只读', PhoneSettingsStatusTone.warn)
          : ('已连接 · 可写', PhoneSettingsStatusTone.ok),
    MediaFolderState.unconfigured => ('未配置', PhoneSettingsStatusTone.warn),
    MediaFolderState.denied => ('拒绝访问', PhoneSettingsStatusTone.error),
    MediaFolderState.unmounted => ('未连接', PhoneSettingsStatusTone.warn),
    MediaFolderState.invalid => ('配置无效', PhoneSettingsStatusTone.error),
  };

  final detail = status.reason?.isNotEmpty == true
      ? status.reason!
      : '直连 NAS 读写片子同目录字幕（片名.zh.ass）';
  return (label: label, tone: tone, detail: detail);
}

PhoneNasSettingsState mapPhoneNasSettingsState({
  required MediaFolderStatus status,
  MediaDirectoryVerification? verification,
  String? verifiedItemTitle,
  bool busy = false,
  String? notice,
  String? error,
}) {
  final mapped = mapPhoneNasStatus(
    status: status,
    verification: verification,
    verifiedItemTitle: verifiedItemTitle,
  );
  final smb = status.smb;
  final initialHost = (smb == null || smb.host.isEmpty)
      ? ''
      : (smb.port != 445 ? '${smb.host}:${smb.port}' : smb.host);
  return PhoneNasSettingsState(
    statusLabel: mapped.label,
    statusTone: mapped.tone,
    statusDetail: mapped.detail,
    credentialsConfigured: status.credentialsConfigured,
    initialHost: initialHost,
    initialShare: smb?.share ?? '',
    initialEmbyRoot: smb?.embyRoot ?? status.embyRoot,
    initialDirectory: smb?.directory ?? '',
    busy: busy,
    notice: notice,
    error: error,
  );
}

({String summary, PhoneSettingsStatusTone tone, bool connected})
_mapAnkiRowSummary({
  required AnkiAvailability? availability,
  required int pushedCount,
  required int pendingCount,
  required String? lastError,
}) {
  return switch (availability) {
    AnkiAvailability.notInstalled => (
      summary: '未安装',
      tone: PhoneSettingsStatusTone.neutral,
      connected: false,
    ),
    AnkiAvailability.notAuthorized => (
      summary: '未授权',
      tone: PhoneSettingsStatusTone.warn,
      connected: false,
    ),
    AnkiAvailability.needsSetup => (
      summary: '待初始化',
      tone: PhoneSettingsStatusTone.warn,
      connected: false,
    ),
    AnkiAvailability.available => (
      summary: lastError != null
          ? '推送出错'
          : (pendingCount > 0 ? '$pushedCount 词 · 待推 $pendingCount' : '$pushedCount 词'),
      tone: lastError != null
          ? PhoneSettingsStatusTone.error
          : PhoneSettingsStatusTone.ok,
      connected: true,
    ),
    null => (
      summary: '$pushedCount 词',
      tone: PhoneSettingsStatusTone.neutral,
      connected: false,
    ),
  };
}

PhoneSettingsState mapPhoneSettingsState({
  required LocalPreferences prefs,
  required AccountSnapshot account,
  required MediaFolderStatus mediaStatus,
  required Set<SecretKind> configuredSecrets,
  required bool loadingSecrets,
  required bool hasMissingSecrets,
  required String versionLabel,
  required String upstreamLabel,
  required String logSizeLabel,
  bool exportingLogs = false,
  MediaDirectoryVerification? verification,
  String? verifiedItemTitle,
  bool autoDeleteWatched = false,
  int? storageLimitMb,
  bool wifiOnlyDownload = true,
  AnkiAvailability? ankiAvailability,
  int ankiPushedCount = 0,
  int ankiPendingCount = 0,
  String? ankiLastError,
  String? notice,
  String? error,
}) {
  final current = account.current;
  final profileId = current?.id ?? '';
  final profileName = current?.displayName.trim().isNotEmpty == true
      ? current!.displayName.trim()
      : 'EmbyView';
  final resolvedName = resolveServerDisplayName(
    alias: prefs.serverAliasFor(
      serverId: current?.serverId ?? account.profiles.firstOrNull?.serverId,
      serverName: account.serverName,
      serverAddress: account.activeAddress?.url ?? account.serverAddress,
    ),
    reportedName: account.serverName,
  );
  final displayAddr = formatServerAddressForDisplay(
    account.activeAddress?.url ?? account.serverAddress ?? '',
  );
  final serverName = resolvedName.isNotEmpty
      ? resolvedName
      : (displayAddr.isNotEmpty ? displayAddr : 'Emby 服务器');

  final nas = mapPhoneNasStatus(
    status: mediaStatus,
    verification: verification,
    verifiedItemTitle: verifiedItemTitle,
  );
  final anki = _mapAnkiRowSummary(
    availability: ankiAvailability,
    pushedCount: ankiPushedCount,
    pendingCount: ankiPendingCount,
    lastError: ankiLastError,
  );

  return PhoneSettingsState(
    profileId: profileId,
    profileName: profileName,
    serverName: serverName,
    themeMode: prefs.theme,
    mobileNetSummary: mobilePolicySettingsSummary(
      prefs.mobileNetworkPlaybackPolicy,
    ),
    skipIntro: prefs.autoSkipIntro,
    defaultSubtitle: formatSubtitleLanguagesSummary(
      prefs.subtitleLanguages,
      prefs.subtitleAutoMode,
    ),
    autoDeleteWatched: autoDeleteWatched,
    storageLimit: storageLimitMb != null
        ? formatStorageLimitLabel(storageLimitMb)
        : '40 GB',
    wifiOnlyDownload: wifiOnlyDownload,
    ankiWordCount: ankiPushedCount,
    ankiConnected: anki.connected,
    ankiSummary: anki.summary,
    ankiTone: anki.tone,
    learningModeSummary: formatLearningModeSummary(
      autoSaveWord: prefs.learningAutoSaveWord,
      focusTags: prefs.learningFocusTags,
    ),
    subtitleSourcesSummary: formatSubtitleSourcesSummary(
      prefs.subtitleSources,
      missingSecrets: hasMissingSecrets,
    ),
    subtitleSourcesWarning: hasMissingSecrets,
    aiSummary: formatAiSummary(
      apiKeyConfigured: configuredSecrets.contains(SecretKind.openAi),
      loadingSecrets: loadingSecrets,
      model: prefs.translationModel,
    ),
    nasSummary: nas.label,
    nasTone: nas.tone,
    versionLabel: versionLabel,
    upstreamLabel: upstreamLabel,
    logSizeLabel: logSizeLabel,
    exportingLogs: exportingLogs,
    notice: notice,
    error: error,
  );
}

PhoneAnkiSettingsState mapPhoneAnkiSettingsState({
  required AnkiAvailability? availability,
  required int pushedCount,
  required int pendingCount,
  required String? lastError,
  required bool pushing,
  VocabSyncStatus? syncStatus,
  int totalVocabCount = 0,
  String? notice,
}) {
  final (statusKind, statusLabel) = switch (availability) {
    AnkiAvailability.available => (PhoneAnkiStatusKind.connected, '已连接'),
    AnkiAvailability.notAuthorized => (
      PhoneAnkiStatusKind.notAuthorized,
      '未授权访问数据库',
    ),
    AnkiAvailability.needsSetup => (PhoneAnkiStatusKind.needsSetup, '待初始化'),
    AnkiAvailability.notInstalled => (PhoneAnkiStatusKind.notInstalled, '未安装'),
    null => (PhoneAnkiStatusKind.checking, '正在检查…'),
  };

  final cleanError =
      lastError != null && lastError.trim().isNotEmpty ? lastError.trim() : null;

  final vocabSourceLabel = switch (syncStatus?.state) {
    VocabSyncState.synced => 'NAS · 已同步',
    VocabSyncState.pending => 'NAS · 待同步',
    VocabSyncState.failed => 'NAS · 同步失败',
    VocabSyncState.localOnly || null => '仅本机生词表',
  };
  final vocabSyncReason = syncStatus?.reason?.trim();
  final effectiveTotal = totalVocabCount > 0
      ? totalVocabCount
      : (pushedCount + pendingCount);

  return PhoneAnkiSettingsState(
    statusKind: statusKind,
    statusLabel: statusLabel,
    pushedCount: pushedCount,
    pendingCount: pendingCount,
    lastError: cleanError,
    deckName: 'EmbyView 生词',
    cardSummary: '释义 · 原句 · 原声',
    vocabSourceLabel: vocabSourceLabel,
    vocabSummary: '$effectiveTotal 词',
    vocabSyncReason:
        vocabSyncReason != null && vocabSyncReason.isNotEmpty
            ? vocabSyncReason
            : null,
    waitingCount: pendingCount,
    pushing: pushing,
    notice: notice,
  );
}
