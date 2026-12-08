import 'accounts.dart';
import 'learning.dart';
import 'media.dart';
import 'playback.dart';
import 'shortcuts.dart';
import 'subtitles.dart';

enum ThemeMode { cinema, paper, automatic }

enum NavigationStyle { icon, iconAndText, text }

enum SecretKind { openAi, assrt, openSubtitles }

enum SubtitleAutoMode { always, foreignOnly, off }

enum DownloadSpeedDisplayMode { off, bufferingOnly, always }

enum BrowseBgmMode { off, movieTheme, preset }

enum BrowseBgmPreset { cinemaNight, warmPaper, custom }

String browseBgmModeLabel(BrowseBgmMode mode) => switch (mode) {
  BrowseBgmMode.off => '关闭',
  BrowseBgmMode.movieTheme => '电影主题曲',
  BrowseBgmMode.preset => '预设 BGM',
};

String browseBgmPresetLabel(BrowseBgmPreset preset, {String? customName}) =>
    switch (preset) {
      BrowseBgmPreset.cinemaNight => '夜幕影院',
      BrowseBgmPreset.warmPaper => '午后暖光',
      BrowseBgmPreset.custom => (customName?.trim().isNotEmpty ?? false)
          ? customName!.trim()
          : '本地音频',
    };

enum DefaultVersionRule { bestQuality, lastSimilar, smallestSize }

/// Mobile network playback policy (phone-only; Mac and TV ignore this field).
enum MobileNetworkPlaybackPolicy { original, wifiOnly }

String defaultVersionRuleLabel(DefaultVersionRule rule) => switch (rule) {
  DefaultVersionRule.bestQuality => '画质最高',
  DefaultVersionRule.lastSimilar => '上次选的同类',
  DefaultVersionRule.smallestSize => '体积最小',
};

String defaultVersionRuleSentenceLabel(DefaultVersionRule rule) => switch (rule) {
  DefaultVersionRule.bestQuality => '画质最高',
  DefaultVersionRule.lastSimilar => '上次选的同类版本',
  DefaultVersionRule.smallestSize => '体积最小',
};

typedef LanguageOption = ({String code, String label});

const List<LanguageOption> defaultAudioLanguageOptions = [
  (code: 'zh', label: '中文'),
  (code: 'yue', label: '粤语'),
  (code: 'ja', label: '日语'),
  (code: 'en', label: '英语'),
  (code: 'ko', label: '韩语'),
  (code: 'fr', label: '法语'),
  (code: 'de', label: '德语'),
  (code: 'es', label: '西班牙语'),
];

const List<LanguageOption> defaultSubtitleLanguageOptions = [
  (code: 'zh', label: '简体中文'),
  (code: 'zh-hant', label: '繁体中文'),
  (code: 'ja', label: '日语'),
  (code: 'en', label: '英文'),
  (code: 'ko', label: '韩语'),
  (code: 'fr', label: '法语'),
  (code: 'de', label: '德语'),
  (code: 'es', label: '西班牙语'),
];

/// Normalizes a user preference language code into EmbyView's canonical form.
String? normalizePreferenceLanguageCode(String? raw) {
  final value = raw?.trim().toLowerCase().replaceAll('_', '-') ?? '';
  if (value.isEmpty || value == 'und' || value == 'auto' || value == 'none') {
    return null;
  }
  return switch (value) {
    'zh' || 'zh-cn' || 'zh-sg' || 'zh-hans' || 'chi' || 'zho' || 'cmn' || 'chs' || 'zhs' => 'zh',
    'zh-tw' || 'zh-hk' || 'zh-mo' || 'zh-hant' || 'cht' || 'zht' => 'zh-hant',
    'yue' || 'zh-yue' => 'yue',
    'ja' || 'jpn' || 'jp' => 'ja',
    'en' || 'eng' => 'en',
    'ko' || 'kor' => 'ko',
    'fr' || 'fra' || 'fre' => 'fr',
    'de' || 'deu' || 'ger' => 'de',
    'es' || 'spa' => 'es',
    _ => value,
  };
}

String audioLanguageLabel(String code) {
  final normalized = normalizePreferenceLanguageCode(code) ?? code;
  for (final option in defaultAudioLanguageOptions) {
    if (option.code == normalized) return option.label;
  }
  return normalized == 'zh-hant' ? '中文' : code;
}

String subtitleLanguageLabel(String code) {
  final normalized = normalizePreferenceLanguageCode(code) ?? code;
  for (final option in defaultSubtitleLanguageOptions) {
    if (option.code == normalized) return option.label;
  }
  return normalized == 'yue' ? '粤语' : code;
}

const defaultTranslationBaseUrl = 'https://api.openai.com/v1';
const defaultTranslationModel = 'gpt-5.4-mini';

Uri? parseTranslationBaseUrl(String value) {
  final text = value.trim().replaceFirst(RegExp(r'/+$'), '');
  if (RegExp(r'[\s\\]').hasMatch(text)) return null;
  try {
    final base = Uri.parse(text);
    if (!['https', 'http'].contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        base.port < 1 ||
        base.port > 65535) {
      return null;
    }
    return base;
  } on FormatException {
    return null;
  }
}

enum MediaFolderState { unconfigured, authorized, denied, unmounted, invalid }

enum MediaFolderKind { local, smb }

class SmbMediaFolderConfig {
  const SmbMediaFolderConfig({required this.host, required this.share, required this.embyRoot,
    this.port = 445, this.directory = ''});
  final String host;
  final int port;
  final String share;
  final String directory;
  final String embyRoot;
}

class MediaFolderStatus {
  const MediaFolderStatus({
    required this.state,
    this.embyRoot = '/mnt/media',
    this.localRoot,
    this.writable,
    this.reason,
    this.kind = MediaFolderKind.local,
    this.smb,
    this.credentialsConfigured = false,
  });

  final MediaFolderKind kind;
  final SmbMediaFolderConfig? smb;
  final bool credentialsConfigured;
  final MediaFolderState state;
  final String embyRoot;
  final String? localRoot;
  final bool? writable;
  final String? reason;
}

const Object _keepPreferenceField = Object();

class LocalPreferences {
  const LocalPreferences({
    this.theme = ThemeMode.cinema,
    this.navigation = NavigationStyle.icon,
    this.seriesSort = ShelfSort.added,
    this.chooseUserOnStartup = true,
    this.onboardingDismissed = false,
    this.autoSwitchServerAddress = true,
    this.serverAddresses = const {},
    this.serverAliases = const {},
    this.backgroundVideo = true,
    this.backgroundVideoDelay = const Duration(milliseconds: 1700),
    this.detailTrailerDelay = const Duration(seconds: 12),
    this.themeMusic = true,
    this.themeVolume = 0.35,
    this.browseBgmMode = BrowseBgmMode.movieTheme,
    this.browseBgmPreset = BrowseBgmPreset.cinemaNight,
    this.browseBgmCustomPath,
    this.browseBgmCustomName,
    this.quickLook = true,
    this.hideUnwatchedOverview = true,
    this.preResolve115 = true,
    this.readAheadBytes = 256 * 1024 * 1024,
    this.downloadSpeedDisplay = DownloadSpeedDisplayMode.bufferingOnly,
    this.autoPlayNext = true,
    this.autoSkipIntro = false,
    this.frameRateMode = FrameRateMode.off,
    this.screensaverEnabled = true,
    this.screensaverDelay = const Duration(minutes: 5),
    this.defaultVersionRule = DefaultVersionRule.bestQuality,
    this.warnHighBitrateOnExternalNetwork = true,
    this.mobileNetworkPlaybackPolicy = MobileNetworkPlaybackPolicy.original,
    this.anime4kForAnime = true,
    this.anime4kForOther = false,
    this.audioLanguages = const [],
    this.subtitleLanguages = const ['zh', 'ja', 'en'],
    this.subtitleAutoMode = SubtitleAutoMode.always,
    this.subtitleSources = const {
      SubtitleSource.xunlei,
      SubtitleSource.assrt,
      SubtitleSource.openSubtitles,
      SubtitleSource.anime,
    },
    this.translationBaseUrl = defaultTranslationBaseUrl,
    this.translationModel = defaultTranslationModel,
    this.monthlyBudgetMicros = 30000000,
    this.learningAutoSaveWord = true,
    this.learningFocusTags = defaultLearningFocusTags,
    this.shortcuts = const ShortcutBindings.defaults(),
    this.mediaFolder = const MediaFolderStatus(
      state: MediaFolderState.unconfigured,
    ),
    this.zones = const [],
  });

  final ThemeMode theme;
  final NavigationStyle navigation;
  final ShelfSort seriesSort;
  final bool chooseUserOnStartup;
  final bool onboardingDismissed;
  final bool autoSwitchServerAddress;
  final Map<String, List<ServerAddressEntry>> serverAddresses;
  final Map<String, String> serverAliases;
  final bool backgroundVideo;
  final Duration backgroundVideoDelay;

  /// Null disables detail trailers. Supported delays are 8, 12 and 20 seconds.
  final Duration? detailTrailerDelay;
  final bool themeMusic;
  final double themeVolume;
  final BrowseBgmMode browseBgmMode;
  final BrowseBgmPreset browseBgmPreset;
  final String? browseBgmCustomPath;
  final String? browseBgmCustomName;
  final bool quickLook;
  final bool hideUnwatchedOverview;
  final bool preResolve115;
  final int readAheadBytes;
  final DownloadSpeedDisplayMode downloadSpeedDisplay;
  final bool autoPlayNext;
  final bool autoSkipIntro;
  final FrameRateMode frameRateMode;
  final bool screensaverEnabled;
  final Duration screensaverDelay;
  final DefaultVersionRule defaultVersionRule;
  final bool warnHighBitrateOnExternalNetwork;
  final MobileNetworkPlaybackPolicy mobileNetworkPlaybackPolicy;
  final bool anime4kForAnime;
  final bool anime4kForOther;

  /// Ordered preferred audio language codes. Empty means follow the media default.
  final List<String> audioLanguages;
  final List<String> subtitleLanguages;
  final SubtitleAutoMode subtitleAutoMode;
  final Set<SubtitleSource> subtitleSources;
  final String translationBaseUrl;
  final String translationModel;
  final int monthlyBudgetMicros;
  final bool learningAutoSaveWord;

  /// Exam word lists whose tags the lookup card and notebook show.
  final Set<ExamTag> learningFocusTags;
  final ShortcutBindings shortcuts;
  final MediaFolderStatus mediaFolder;
  final List<ZonePreference> zones;

  /// Looks up a local user-assigned server alias by serverId, address, or reported name.
  String? serverAliasFor({String? serverId, String? serverName, String? serverAddress}) {
    if (serverAliases.isEmpty) return null;
    for (final candidate in [serverId, serverAddress, serverName]) {
      final k = candidate?.trim() ?? '';
      if (k.isNotEmpty) {
        final found = serverAliases[k]?.trim();
        if (found != null && found.isNotEmpty) return found;
      }
    }
    if ((serverId?.trim().isEmpty ?? true) && serverAliases['default']?.trim().isNotEmpty == true) {
      return serverAliases['default']!.trim();
    }
    return null;
  }

  LocalPreferences copyWith({
    ThemeMode? theme,
    NavigationStyle? navigation,
    ShelfSort? seriesSort,
    bool? chooseUserOnStartup,
    bool? onboardingDismissed,
    bool? autoSwitchServerAddress,
    Map<String, List<ServerAddressEntry>>? serverAddresses,
    Map<String, String>? serverAliases,
    bool? backgroundVideo,
    Duration? backgroundVideoDelay,
    Object? detailTrailerDelay = _keepPreferenceField,
    bool? themeMusic,
    double? themeVolume,
    BrowseBgmMode? browseBgmMode,
    BrowseBgmPreset? browseBgmPreset,
    Object? browseBgmCustomPath = _keepPreferenceField,
    Object? browseBgmCustomName = _keepPreferenceField,
    bool? quickLook,
    bool? hideUnwatchedOverview,
    bool? preResolve115,
    int? readAheadBytes,
    DownloadSpeedDisplayMode? downloadSpeedDisplay,
    bool? autoPlayNext,
    bool? autoSkipIntro,
    FrameRateMode? frameRateMode,
    bool? screensaverEnabled,
    Duration? screensaverDelay,
    DefaultVersionRule? defaultVersionRule,
    bool? warnHighBitrateOnExternalNetwork,
    MobileNetworkPlaybackPolicy? mobileNetworkPlaybackPolicy,
    bool? anime4kForAnime,
    bool? anime4kForOther,
    List<String>? audioLanguages,
    List<String>? subtitleLanguages,
    SubtitleAutoMode? subtitleAutoMode,
    Set<SubtitleSource>? subtitleSources,
    String? translationBaseUrl,
    String? translationModel,
    int? monthlyBudgetMicros,
    bool? learningAutoSaveWord,
    Set<ExamTag>? learningFocusTags,
    ShortcutBindings? shortcuts,
    MediaFolderStatus? mediaFolder,
    List<ZonePreference>? zones,
  }) => LocalPreferences(
    theme: theme ?? this.theme,
    navigation: navigation ?? this.navigation,
    seriesSort: seriesSort ?? this.seriesSort,
    chooseUserOnStartup: chooseUserOnStartup ?? this.chooseUserOnStartup,
    onboardingDismissed: onboardingDismissed ?? this.onboardingDismissed,
    autoSwitchServerAddress:
        autoSwitchServerAddress ?? this.autoSwitchServerAddress,
    serverAddresses: serverAddresses ?? this.serverAddresses,
    serverAliases: serverAliases ?? this.serverAliases,
    backgroundVideo: backgroundVideo ?? this.backgroundVideo,
    backgroundVideoDelay: backgroundVideoDelay ?? this.backgroundVideoDelay,
    detailTrailerDelay: identical(detailTrailerDelay, _keepPreferenceField)
        ? this.detailTrailerDelay
        : detailTrailerDelay as Duration?,
    themeMusic: themeMusic ?? this.themeMusic,
    themeVolume: themeVolume ?? this.themeVolume,
    browseBgmMode: browseBgmMode ?? this.browseBgmMode,
    browseBgmPreset: browseBgmPreset ?? this.browseBgmPreset,
    browseBgmCustomPath: identical(browseBgmCustomPath, _keepPreferenceField)
        ? this.browseBgmCustomPath
        : browseBgmCustomPath as String?,
    browseBgmCustomName: identical(browseBgmCustomName, _keepPreferenceField)
        ? this.browseBgmCustomName
        : browseBgmCustomName as String?,
    quickLook: quickLook ?? this.quickLook,
    hideUnwatchedOverview:
        hideUnwatchedOverview ?? this.hideUnwatchedOverview,
    preResolve115: preResolve115 ?? this.preResolve115,
    readAheadBytes: readAheadBytes ?? this.readAheadBytes,
    downloadSpeedDisplay: downloadSpeedDisplay ?? this.downloadSpeedDisplay,
    autoPlayNext: autoPlayNext ?? this.autoPlayNext,
    autoSkipIntro: autoSkipIntro ?? this.autoSkipIntro,
    frameRateMode: frameRateMode ?? this.frameRateMode,
    screensaverEnabled: screensaverEnabled ?? this.screensaverEnabled,
    screensaverDelay: screensaverDelay ?? this.screensaverDelay,
    defaultVersionRule: defaultVersionRule ?? this.defaultVersionRule,
    warnHighBitrateOnExternalNetwork:
        warnHighBitrateOnExternalNetwork ?? this.warnHighBitrateOnExternalNetwork,
    mobileNetworkPlaybackPolicy:
        mobileNetworkPlaybackPolicy ?? this.mobileNetworkPlaybackPolicy,
    anime4kForAnime: anime4kForAnime ?? this.anime4kForAnime,
    anime4kForOther: anime4kForOther ?? this.anime4kForOther,
    audioLanguages: audioLanguages ?? this.audioLanguages,
    subtitleLanguages: subtitleLanguages ?? this.subtitleLanguages,
    subtitleAutoMode: subtitleAutoMode ?? this.subtitleAutoMode,
    subtitleSources: subtitleSources ?? this.subtitleSources,
    translationBaseUrl: translationBaseUrl ?? this.translationBaseUrl,
    translationModel: translationModel ?? this.translationModel,
    monthlyBudgetMicros: monthlyBudgetMicros ?? this.monthlyBudgetMicros,
    learningAutoSaveWord: learningAutoSaveWord ?? this.learningAutoSaveWord,
    learningFocusTags: learningFocusTags ?? this.learningFocusTags,
    shortcuts: shortcuts ?? this.shortcuts,
    mediaFolder: mediaFolder ?? this.mediaFolder,
    zones: zones ?? this.zones,
  );
}

abstract interface class EmbyViewPreferences {
  LocalPreferences get current;
  Stream<LocalPreferences> get changes;
  Future<void> update(LocalPreferences value);
  Future<void> saveZone(ZonePreference value);
  Future<void> removeCustomZone(String zoneId);
  Future<void> reorderZones(List<String> ids);
  Future<void> resetZones();
  Future<bool> authorizeMediaFolder({required String embyRoot});
  Future<MediaFolderStatus> mediaFolderStatus();
  /// Empty username/password keep the corresponding stored SMB credential.
  /// A complete credential pair is required when none is stored.
  Future<MediaFolderStatus> configureSmbMediaFolder(SmbMediaFolderConfig config, {
    required String username, required String password,
  });
  Future<void> clearSmbMediaFolder();
  Future<Set<SecretKind>> configuredSecrets();
  Future<void> setSecret(SecretKind kind, String? value);
}
