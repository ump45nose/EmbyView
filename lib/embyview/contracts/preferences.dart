import 'package:flutter/foundation.dart';

import 'accounts.dart';
import 'learning.dart';
import 'media.dart';
import 'playback.dart';
import 'shortcuts.dart';
import 'subtitles.dart';

enum ThemeMode { cinema, paper, automatic }

/// User override for interface size class; `null` on [LocalPreferences.uiSize]
/// means unset (resolved automatically by device).
enum UiSizePreference { desk, big }

enum SecretKind { openAi, assrt, openSubtitles }

enum SubtitleAutoMode { always, foreignOnly, off }

/// When the player shows the download speed: never, only while playback has
/// stalled, or then and whenever the control bar is up.
enum DownloadSpeedDisplayMode { off, bufferingOnly, withControls }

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
/// Keep the persisted legacy names: original = play, wifiOnly = ask first.
enum MobileNetworkPlaybackPolicy { original, wifiOnly, never }

/// Phone bottom tab bar label display mode (phone-only; desktop and TV ignore this field).
enum PhoneTabBarMode { iconAndText, icon, text }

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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SmbMediaFolderConfig &&
          other.host == host &&
          other.port == port &&
          other.share == share &&
          other.directory == directory &&
          other.embyRoot == embyRoot);

  @override
  int get hashCode => Object.hash(host, port, share, directory, embyRoot);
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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MediaFolderStatus &&
          other.kind == kind &&
          other.smb == smb &&
          other.credentialsConfigured == credentialsConfigured &&
          other.state == state &&
          other.embyRoot == embyRoot &&
          other.localRoot == localRoot &&
          other.writable == writable &&
          other.reason == reason);

  @override
  int get hashCode => Object.hash(
    kind,
    smb,
    credentialsConfigured,
    state,
    embyRoot,
    localRoot,
    writable,
    reason,
  );
}

const Object _keepPreferenceField = Object();

class LocalPreferences {
  const LocalPreferences({
    this.theme = ThemeMode.cinema,
    this.glassBlur = true,
    this.uiSize,
    this.seriesSort = ShelfSort.added,
    this.chooseUserOnStartup = true,
    this.onboardingDismissed = false,
    this.gamepadGuideSeen = false,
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
    this.videoZoomMode = VideoZoomMode.fit,
    this.autoPlayNext = true,
    this.autoSkipIntro = false,
    this.frameRateMode = FrameRateMode.off,
    this.screensaverEnabled = true,
    this.screensaverDelay = const Duration(minutes: 5),
    this.defaultVersionRule = DefaultVersionRule.bestQuality,
    this.warnHighBitrateOnExternalNetwork = true,
    this.mobileNetworkPlaybackPolicy = MobileNetworkPlaybackPolicy.original,
    this.phoneTabBarMode = PhoneTabBarMode.iconAndText,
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
  final bool glassBlur;

  /// Explicit interface size override (`desk` / `big`); `null` means unset (device default).
  final UiSizePreference? uiSize;
  final ShelfSort seriesSort;
  final bool chooseUserOnStartup;
  final bool onboardingDismissed;
  final bool gamepadGuideSeen;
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

  /// The picture ratio last picked in the player on this machine.
  final VideoZoomMode videoZoomMode;
  final bool autoPlayNext;
  final bool autoSkipIntro;
  final FrameRateMode frameRateMode;
  final bool screensaverEnabled;
  final Duration screensaverDelay;
  final DefaultVersionRule defaultVersionRule;
  final bool warnHighBitrateOnExternalNetwork;
  final MobileNetworkPlaybackPolicy mobileNetworkPlaybackPolicy;
  final PhoneTabBarMode phoneTabBarMode;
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
    bool? glassBlur,
    Object? uiSize = _keepPreferenceField,
    ShelfSort? seriesSort,
    bool? chooseUserOnStartup,
    bool? onboardingDismissed,
    bool? gamepadGuideSeen,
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
    VideoZoomMode? videoZoomMode,
    bool? autoPlayNext,
    bool? autoSkipIntro,
    FrameRateMode? frameRateMode,
    bool? screensaverEnabled,
    Duration? screensaverDelay,
    DefaultVersionRule? defaultVersionRule,
    bool? warnHighBitrateOnExternalNetwork,
    MobileNetworkPlaybackPolicy? mobileNetworkPlaybackPolicy,
    PhoneTabBarMode? phoneTabBarMode,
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
    glassBlur: glassBlur ?? this.glassBlur,
    uiSize: identical(uiSize, _keepPreferenceField)
        ? this.uiSize
        : uiSize as UiSizePreference?,
    seriesSort: seriesSort ?? this.seriesSort,
    chooseUserOnStartup: chooseUserOnStartup ?? this.chooseUserOnStartup,
    onboardingDismissed: onboardingDismissed ?? this.onboardingDismissed,
    gamepadGuideSeen: gamepadGuideSeen ?? this.gamepadGuideSeen,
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
    videoZoomMode: videoZoomMode ?? this.videoZoomMode,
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
    phoneTabBarMode: phoneTabBarMode ?? this.phoneTabBarMode,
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

  static bool _serverAddressesEqual(
    Map<String, List<ServerAddressEntry>> a,
    Map<String, List<ServerAddressEntry>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || !listEquals(b[entry.key], entry.value)) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalPreferences &&
          other.theme == theme &&
          other.glassBlur == glassBlur &&
          other.uiSize == uiSize &&
          other.seriesSort == seriesSort &&
          other.chooseUserOnStartup == chooseUserOnStartup &&
          other.onboardingDismissed == onboardingDismissed &&
          other.gamepadGuideSeen == gamepadGuideSeen &&
          other.autoSwitchServerAddress == autoSwitchServerAddress &&
          _serverAddressesEqual(other.serverAddresses, serverAddresses) &&
          other.backgroundVideo == backgroundVideo &&
          other.backgroundVideoDelay == backgroundVideoDelay &&
          other.detailTrailerDelay == detailTrailerDelay &&
          other.themeMusic == themeMusic &&
          other.themeVolume == themeVolume &&
          other.browseBgmMode == browseBgmMode &&
          other.browseBgmPreset == browseBgmPreset &&
          other.browseBgmCustomPath == browseBgmCustomPath &&
          other.browseBgmCustomName == browseBgmCustomName &&
          other.quickLook == quickLook &&
          other.hideUnwatchedOverview == hideUnwatchedOverview &&
          other.preResolve115 == preResolve115 &&
          other.readAheadBytes == readAheadBytes &&
          other.downloadSpeedDisplay == downloadSpeedDisplay &&
          other.videoZoomMode == videoZoomMode &&
          other.autoPlayNext == autoPlayNext &&
          other.autoSkipIntro == autoSkipIntro &&
          other.frameRateMode == frameRateMode &&
          other.screensaverEnabled == screensaverEnabled &&
          other.screensaverDelay == screensaverDelay &&
          other.defaultVersionRule == defaultVersionRule &&
          other.warnHighBitrateOnExternalNetwork ==
              warnHighBitrateOnExternalNetwork &&
          other.mobileNetworkPlaybackPolicy == mobileNetworkPlaybackPolicy &&
          other.phoneTabBarMode == phoneTabBarMode &&
          other.anime4kForAnime == anime4kForAnime &&
          other.anime4kForOther == anime4kForOther &&
          listEquals(other.audioLanguages, audioLanguages) &&
          listEquals(other.subtitleLanguages, subtitleLanguages) &&
          other.subtitleAutoMode == subtitleAutoMode &&
          setEquals(other.subtitleSources, subtitleSources) &&
          other.translationBaseUrl == translationBaseUrl &&
          other.translationModel == translationModel &&
          other.monthlyBudgetMicros == monthlyBudgetMicros &&
          other.learningAutoSaveWord == learningAutoSaveWord &&
          setEquals(other.learningFocusTags, learningFocusTags) &&
          other.shortcuts == shortcuts &&
          other.mediaFolder == mediaFolder &&
          listEquals(other.zones, zones));

  @override
  int get hashCode => Object.hashAll([
    theme,
    glassBlur,
    uiSize,
    seriesSort,
    chooseUserOnStartup,
    onboardingDismissed,
    gamepadGuideSeen,
    autoSwitchServerAddress,
    Object.hashAllUnordered([
      for (final e in serverAddresses.entries)
        Object.hash(e.key, Object.hashAll(e.value)),
    ]),
    backgroundVideo,
    backgroundVideoDelay,
    detailTrailerDelay,
    themeMusic,
    themeVolume,
    browseBgmMode,
    browseBgmPreset,
    browseBgmCustomPath,
    browseBgmCustomName,
    quickLook,
    hideUnwatchedOverview,
    preResolve115,
    readAheadBytes,
    downloadSpeedDisplay,
    videoZoomMode,
    autoPlayNext,
    autoSkipIntro,
    frameRateMode,
    screensaverEnabled,
    screensaverDelay,
    defaultVersionRule,
    warnHighBitrateOnExternalNetwork,
    mobileNetworkPlaybackPolicy,
    phoneTabBarMode,
    anime4kForAnime,
    anime4kForOther,
    Object.hashAll(audioLanguages),
    Object.hashAll(subtitleLanguages),
    subtitleAutoMode,
    Object.hashAllUnordered(subtitleSources),
    translationBaseUrl,
    translationModel,
    monthlyBudgetMicros,
    learningAutoSaveWord,
    Object.hashAllUnordered(learningFocusTags),
    shortcuts,
    mediaFolder,
    Object.hashAll(zones),
  ]);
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
