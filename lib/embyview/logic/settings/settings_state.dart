import '../../contracts/accounts.dart';
import '../../contracts/learning.dart' show VocabSyncStatus;
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/subtitles.dart';
import '../../data/build_info.dart';
import '../../data/diagnostics_exporter.dart';
import 'media_folder_display.dart';

export 'media_folder_display.dart';

/// Platform ASR adapter: the host maps LocalSubtitleAsr.modelStatus to this
/// value. No platform channel or model downloader is owned by page logic.
enum SettingsAsrPhase { notDownloaded, downloading, ready, failed }

typedef SettingsAsrStatus = ({
  SettingsAsrPhase phase,
  int receivedBytes,
  int totalBytes,
  String? error,
});

enum TranslationTestPhase {
  testing,
  ok,
  unreachable,
  unauthorized,
  modelNotFound,
}

final class TranslationTestState {
  const TranslationTestState({
    required this.phase,
    required this.address,
    required this.model,
    this.elapsed,
    this.sampleSource = defaultSampleSource,
    this.sampleTranslation,
    this.availableModels = const [],
    this.detail,
  });

  static const defaultSampleSource = 'You know nothing, Jon Snow.';

  final TranslationTestPhase phase;
  final String address;
  final String model;
  final Duration? elapsed;
  final String sampleSource;
  final String? sampleTranslation;
  final List<String> availableModels;
  final String? detail;

  String get host {
    final trimmed = address.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.isNotEmpty) {
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return trimmed
        .replaceFirst(RegExp(r'^https?://'), '')
        .split('/')
        .first;
  }
}

const _keep = Object();

final class SettingsState {
  const SettingsState({
    required this.prefs,
    required this.account,
    required this.buildInfo,
    required this.mediaStatus,
    this.zoneTiles = const [],
    this.facets,
    this.loadingFacets = false,
    this.facetsError,
    this.configuredSecrets = const {},
    this.loadingSecrets = true,
    this.secretsLoaded = false,
    this.savingTranslation = false,
    this.loadingUsage = false,
    this.usage,
    this.jobs = const [],
    this.busy = false,
    this.error,
    this.notice,
    this.verification,
    this.verifiedItemTitle,
    this.syncStatus,
    this.recentLogBytes,
    this.exporting = false,
    this.diagnostics,
    this.asrStatus,
    this.asrBusy = false,
    this.asrError,
    this.translationTest,
    this.downloadLimitMb = 40 * 1024,
    this.downloadAutoDeleteWatched = true,
  });
  final LocalPreferences prefs;
  final AccountSnapshot account;
  final EvBuildInfo buildInfo;
  final MediaFolderStatus mediaStatus;
  final List<ZoneTile> zoneTiles;
  final ZoneFacets? facets;
  final bool loadingFacets;
  final String? facetsError;
  final Set<SecretKind> configuredSecrets;
  final bool loadingSecrets;
  final bool secretsLoaded;
  final bool savingTranslation;
  final bool loadingUsage;
  final AiUsage? usage;
  final List<SeasonJob> jobs;
  final bool busy;
  final String? error;
  final String? notice;
  final MediaDirectoryVerification? verification;
  final String? verifiedItemTitle;
  final VocabSyncStatus? syncStatus;
  final int? recentLogBytes;
  final bool exporting;
  final EvDiagnosticsExportResult? diagnostics;
  final SettingsAsrStatus? asrStatus;
  final bool asrBusy;
  final String? asrError;
  final TranslationTestState? translationTest;
  final int downloadLimitMb;
  final bool downloadAutoDeleteWatched;
  String? get translationOrigin =>
      parseTranslationBaseUrl(prefs.translationBaseUrl)?.origin;
  MediaFolderDisplay get mediaFolderDisplay =>
      MediaFolderDisplay.fromStatus(mediaStatus);
  String get formattedLogSize => recentLogBytes == null
      ? '计算中…'
      : EvDiagnosticsExporter.formatByteSize(recentLogBytes!);
  bool get hasMissingSecrets =>
      secretsLoaded &&
      ((prefs.subtitleSources.contains(SubtitleSource.assrt) &&
              !configuredSecrets.contains(SecretKind.assrt)) ||
          (prefs.subtitleSources.contains(SubtitleSource.openSubtitles) &&
              !configuredSecrets.contains(SecretKind.openSubtitles)));

  List<ZonePreference> get displayedZones => prefs.zones.isNotEmpty
      ? prefs.zones
      : List<ZonePreference>.unmodifiable(
          zoneTiles.map(
            (t) => ZonePreference(
              id: t.id,
              name: t.name,
              iconKey: t.iconKey,
              colorSlot: t.colorSlot,
              rule: ZoneRule.library(t.id),
              custom: false,
            ),
          ),
        );
  Map<String, ZoneTile> get tilesById =>
      Map<String, ZoneTile>.unmodifiable({
        for (final tile in zoneTiles) tile.id: tile,
      });
  List<ServerAddressEntry> get addresses {
    if (account.addresses.isNotEmpty) {
      return List<ServerAddressEntry>.unmodifiable(account.addresses);
    }
    final raw = account.serverAddress?.trim() ?? '';
    return raw.isEmpty
        ? const []
        : List<ServerAddressEntry>.unmodifiable([
            ServerAddressEntry(
              id: 'primary',
              url: raw,
              label: inferServerAddressLabel(raw),
              subtitle: inferServerAddressSubtitle(raw),
            ),
          ]);
  }

  SettingsState copyWith({
    LocalPreferences? prefs,
    AccountSnapshot? account,
    EvBuildInfo? buildInfo,
    MediaFolderStatus? mediaStatus,
    List<ZoneTile>? zoneTiles,
    Object? facets = _keep,
    bool? loadingFacets,
    Object? facetsError = _keep,
    Set<SecretKind>? configuredSecrets,
    bool? loadingSecrets,
    bool? secretsLoaded,
    bool? savingTranslation,
    bool? loadingUsage,
    Object? usage = _keep,
    List<SeasonJob>? jobs,
    bool? busy,
    Object? error = _keep,
    Object? notice = _keep,
    Object? verification = _keep,
    Object? verifiedItemTitle = _keep,
    Object? syncStatus = _keep,
    Object? recentLogBytes = _keep,
    bool? exporting,
    Object? diagnostics = _keep,
    Object? asrStatus = _keep,
    bool? asrBusy,
    Object? asrError = _keep,
    Object? translationTest = _keep,
    int? downloadLimitMb,
    bool? downloadAutoDeleteWatched,
  }) => SettingsState(
    prefs: prefs ?? this.prefs,
    account: account ?? this.account,
    buildInfo: buildInfo ?? this.buildInfo,
    mediaStatus: mediaStatus ?? this.mediaStatus,
    zoneTiles: zoneTiles ?? this.zoneTiles,
    facets: identical(facets, _keep) ? this.facets : facets as ZoneFacets?,
    loadingFacets: loadingFacets ?? this.loadingFacets,
    facetsError: identical(facetsError, _keep)
        ? this.facetsError
        : facetsError as String?,
    configuredSecrets: configuredSecrets ?? this.configuredSecrets,
    loadingSecrets: loadingSecrets ?? this.loadingSecrets,
    secretsLoaded: secretsLoaded ?? this.secretsLoaded,
    savingTranslation: savingTranslation ?? this.savingTranslation,
    loadingUsage: loadingUsage ?? this.loadingUsage,
    usage: identical(usage, _keep) ? this.usage : usage as AiUsage?,
    jobs: jobs ?? this.jobs,
    busy: busy ?? this.busy,
    error: identical(error, _keep) ? this.error : error as String?,
    notice: identical(notice, _keep) ? this.notice : notice as String?,
    verification: identical(verification, _keep)
        ? this.verification
        : verification as MediaDirectoryVerification?,
    verifiedItemTitle: identical(verifiedItemTitle, _keep)
        ? this.verifiedItemTitle
        : verifiedItemTitle as String?,
    syncStatus: identical(syncStatus, _keep)
        ? this.syncStatus
        : syncStatus as VocabSyncStatus?,
    recentLogBytes: identical(recentLogBytes, _keep)
        ? this.recentLogBytes
        : recentLogBytes as int?,
    exporting: exporting ?? this.exporting,
    diagnostics: identical(diagnostics, _keep)
        ? this.diagnostics
        : diagnostics as EvDiagnosticsExportResult?,
    asrStatus: identical(asrStatus, _keep)
        ? this.asrStatus
        : asrStatus as SettingsAsrStatus?,
    asrBusy: asrBusy ?? this.asrBusy,
    asrError: identical(asrError, _keep) ? this.asrError : asrError as String?,
    translationTest: identical(translationTest, _keep)
        ? this.translationTest
        : translationTest as TranslationTestState?,
    downloadLimitMb: downloadLimitMb ?? this.downloadLimitMb,
    downloadAutoDeleteWatched:
        downloadAutoDeleteWatched ?? this.downloadAutoDeleteWatched,
  );
}
