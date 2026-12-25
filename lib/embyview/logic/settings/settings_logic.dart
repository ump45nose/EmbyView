import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/icon_catalog.dart';
import '../../contracts/learning.dart';
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../../contracts/shortcuts.dart';
import '../../data/build_info.dart';
import '../../data/diagnostics_exporter.dart';
import '../../prefs/machine_preferences.dart';
import '../downloads/downloads_logic.dart';
import '../home/home_state.dart';
import 'settings_state.dart';

export 'settings_state.dart';

/// Shared settings for a single services binding. Call [load] once on entry.
/// State: prefs/account/addresses, displayedZones/tilesById/facets/loadingFacets/
/// facetsError, configuredSecrets (never key values), hasMissingSecrets,
/// translationOrigin/loadingSecrets/secretsLoaded/savingTranslation,
/// mediaStatus/verification/verifiedItemTitle, usage/loadingUsage/jobs,
/// syncStatus, buildInfo/recentLogBytes/diagnostics/exporting,
/// asrStatus/asrBusy/asrError, busy/error/notice. Null syncStatus means no
/// bound vocabulary sync capability ([VocabSyncCapability]).
///
/// Preferences: [update] patches the latest saved value and saves immediately
/// (theme, navigation, sorting, screen saver, account switches, playback,
/// immersion, languages, subtitle sources, learning and picture enhancement).
/// [setLanguages], [setShortcut], [shortcutConflict], [resetShortcut] and
/// [resetShortcuts] implement the corresponding editors.
/// AI: [saveTranslation] on submit/blur/leave, [saveBudget] for custom dollars,
/// [refreshSecrets], [saveSecret] (editingOrigin captured when opening key
/// editor), [refreshUsage] and [cancelJob].
/// Account: [saveServerAlias], [saveAddress], [moveAddress], [activateAddress],
/// [removeAddress], [retryConnection], [switchProfile], [signOut],
/// [removeAccount], [removeServer].
/// Zones: [refreshZones], [refreshFacets], [defaultZoneRule], [defaultZoneName],
/// [saveZone], [removeZone], [moveZone], [resetZones].
/// Directory: [refreshMediaFolder], [authorizeMediaFolder], [configureSmb],
/// [clearSmb], [verifyMediaFolder].
/// About: [refreshLogSize], [exportDiagnostics] (host supplies destination or
/// uses existing save dialog); [refreshAsr], [downloadAsr], [cancelAsr],
/// [deleteAsr], [importBrowseBgm], [clearBrowseBgm] use platform adapters.
/// Each queued save/write returns its own `Future<bool>`: true on success, false
/// on failure (error retained in state), or cancellation. The host owns
/// confirmation, focus, routing, platform file picking and closing
/// editors/updating their saved baseline only on success. [clearNotice] dismisses action messages.
/// No playback-completion refresh: neither existing settings page does one.
final class SettingsLogic extends ChangeNotifier {
  SettingsLogic({
    required EmbyViewServices services,
    bool actionNotices = false,
    EvBuildInfo buildInfo = EvBuildInfo.current,
    EvDiagnosticsExporter diagnosticsExporter = const EvDiagnosticsExporter(),
    Future<SettingsAsrStatus> Function()? readAsrStatus,
    Future<void> Function()? downloadAsr,
    Future<void> Function()? cancelAsr,
    Future<void> Function()? deleteAsr,
    Future<({String path, String name})?> Function()? importBgm,
    Future<void> Function(String? currentPath)? clearBgm,
    Future<String?> Function(Uri base)? readTranslationKey,
    http.Client? httpClient,
    Duration translationTestTimeout = const Duration(seconds: 10),
    Future<({int limitMb, bool autoDeleteWatched})> Function()? readDownloadPrefs,
    Future<void> Function(int limitMb)? writeDownloadLimitMb,
    Future<void> Function(bool autoDeleteWatched)? writeDownloadAutoDeleteWatched,
  }) : _services = services,
       // ignore: prefer_initializing_formals
       _actionNotices = actionNotices,
       _exporter = diagnosticsExporter,
       _readAsr = readAsrStatus,
       // ignore: prefer_initializing_formals
       _downloadAsr = downloadAsr,
       // ignore: prefer_initializing_formals
       _cancelAsr = cancelAsr,
       // ignore: prefer_initializing_formals
       _deleteAsr = deleteAsr,
       // ignore: prefer_initializing_formals
       _importBgm = importBgm,
       // ignore: prefer_initializing_formals
       _clearBgm = clearBgm,
       // ignore: prefer_initializing_formals
       _readTranslationKey = readTranslationKey,
       // ignore: prefer_initializing_formals
       _httpClient = httpClient,
       // ignore: prefer_initializing_formals
       _translationTestTimeout = translationTestTimeout,
       // ignore: prefer_initializing_formals
       _readDownloadPrefs = readDownloadPrefs,
       // ignore: prefer_initializing_formals
       _writeDownloadLimitMb = writeDownloadLimitMb,
       // ignore: prefer_initializing_formals
       _writeDownloadAutoDeleteWatched = writeDownloadAutoDeleteWatched,
       _state = SettingsState(
         prefs: _freeze(services.preferences.current),
         account: services.accounts.snapshot,
         buildInfo: buildInfo,
         mediaStatus: services.preferences.current.mediaFolder,
         zoneTiles: List<ZoneTile>.unmodifiable(
           services.data?.cachedZones() ?? const <ZoneTile>[],
         ),
       ) {
    _subs.add(_prefs.changes.listen(_acceptPrefs));
    _subs.add(
      services.accounts.changes.listen((a) {
        _emit(_state.copyWith(account: a));
      }),
    );
    final subtitles = services.subtitles;
    if (subtitles != null) {
      _subs.add(
        subtitles.jobs.listen((jobs) {
          _emit(_state.copyWith(jobs: List.unmodifiable(jobs)));
        }, onError: (Object _) {}),
      );
    }
    final learning = services.learning;
    if (learning is VocabSyncCapability) {
      final capability = learning as VocabSyncCapability;
      _state = _state.copyWith(syncStatus: capability.currentSyncStatus);
      _subs.add(
        capability.syncStatus.listen((status) {
          _emit(_state.copyWith(syncStatus: status));
        }),
      );
    }
  }

  static const themeVolumeOptions = [0.2, 0.35, 0.6];

  final EmbyViewServices _services;
  final bool _actionNotices;
  final EvDiagnosticsExporter _exporter;
  final Future<SettingsAsrStatus> Function()? _readAsr;
  final Future<void> Function()? _downloadAsr, _cancelAsr, _deleteAsr;
  final Future<({String path, String name})?> Function()? _importBgm;
  final Future<void> Function(String?)? _clearBgm;
  final Future<String?> Function(Uri base)? _readTranslationKey;
  final http.Client? _httpClient;
  final Duration _translationTestTimeout;
  final Future<({int limitMb, bool autoDeleteWatched})> Function()?
  _readDownloadPrefs;
  final Future<void> Function(int limitMb)? _writeDownloadLimitMb;
  final Future<void> Function(bool autoDeleteWatched)?
  _writeDownloadAutoDeleteWatched;
  static const _kDownloadLimitKey = 'download_storage_limit_mb';
  static const _kDownloadRemoveWatchedKey =
      'download_remove_watched_after_hours';
  static const _kDownloadRemoveWatchedSinceKey =
      'download_remove_watched_since';
  static const defaultDownloadLimitMb = 40 * 1024;
  final List<StreamSubscription<dynamic>> _subs = [];
  final Map<String, int> _tokens = {};
  SettingsState _state;
  SettingsState get state => _state;
  EmbyViewPreferences get _prefs => _services.preferences;
  EmbyViewAccounts get _accounts => _services.accounts;
  bool _disposed = false;
  int _translationWrites = 0;
  int _mediaVersion = 0;
  Future<void> _writes = Future.value();
  Timer? _asrTimer;

  static LocalPreferences _freeze(LocalPreferences p) => p.copyWith(
    audioLanguages: List<String>.unmodifiable(p.audioLanguages),
    subtitleLanguages: List<String>.unmodifiable(p.subtitleLanguages),
    subtitleSources: Set.unmodifiable(p.subtitleSources),
    learningFocusTags: Set<ExamTag>.unmodifiable(p.learningFocusTags),
    zones: List<ZonePreference>.unmodifiable(p.zones),
    serverAliases: Map<String, String>.unmodifiable(p.serverAliases),
    serverAddresses: Map<String, List<ServerAddressEntry>>.unmodifiable({
      for (final e in p.serverAddresses.entries)
        e.key: List<ServerAddressEntry>.unmodifiable(e.value),
    }),
  );

  void _emit(SettingsState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  int _token(String key) =>
      _tokens.update(key, (v) => v + 1, ifAbsent: () => 1);
  bool _valid(String key, int token) => !_disposed && _tokens[key] == token;
  String _reason(Object error, [String fallback = '操作失败，请重试。']) =>
      error is EmbyViewFailure ? error.reason : fallback;

  // A status refresh may publish a new object for the same directory.
  // Compare all observable directory fields, not object identity.
  static Object _mediaSignature(MediaFolderStatus status) => (
    status.kind,
    status.state,
    status.embyRoot,
    status.localRoot,
    status.writable,
    status.reason,
    status.credentialsConfigured,
    status.smb?.host,
    status.smb?.port,
    status.smb?.share,
    status.smb?.directory,
    status.smb?.embyRoot,
  );

  void _advanceMediaVersion() {
    _mediaVersion++;
    _token('media');
  }

  void _invalidateVerification() {
    _advanceMediaVersion();
    _emit(_state.copyWith(verification: null, verifiedItemTitle: null));
  }

  void _setMediaStatus(MediaFolderStatus status) {
    final changed =
        _mediaSignature(_state.mediaStatus) != _mediaSignature(status);
    if (changed) _advanceMediaVersion();
    _emit(
      changed
          ? _state.copyWith(
              mediaStatus: status,
              verification: null,
              verifiedItemTitle: null,
            )
          : _state.copyWith(mediaStatus: status),
    );
  }

  void _acceptPrefs(LocalPreferences next) {
    if (_disposed) return;
    final before = _state.prefs;
    final mediaChanged =
        _mediaSignature(before.mediaFolder) !=
        _mediaSignature(next.mediaFolder);
    if (mediaChanged) _advanceMediaVersion();
    final originChanged =
        parseTranslationBaseUrl(before.translationBaseUrl)?.origin !=
        parseTranslationBaseUrl(next.translationBaseUrl)?.origin;
    final zoneChanged = !_sameZones(before.zones, next.zones);
    final budgetChanged =
        before.monthlyBudgetMicros != next.monthlyBudgetMicros;
    _emit(
      _state.copyWith(
        prefs: _freeze(next),
        mediaStatus: mediaChanged ? next.mediaFolder : _state.mediaStatus,
        verification: mediaChanged ? null : _state.verification,
        verifiedItemTitle: mediaChanged ? null : _state.verifiedItemTitle,
        configuredSecrets: originChanged
            ? Set<SecretKind>.unmodifiable(
                _state.configuredSecrets.where((k) => k != SecretKind.openAi),
              )
            : _state.configuredSecrets,
        loadingSecrets: originChanged ? true : null,
        secretsLoaded: originChanged ? false : null,
        zoneTiles: zoneChanged
            ? List<ZoneTile>.unmodifiable(
                _services.data?.cachedZones() ?? _state.zoneTiles,
              )
            : _state.zoneTiles,
      ),
    );
    if (originChanged) unawaited(refreshSecrets());
    if (zoneChanged) unawaited(refreshZones());
    if (budgetChanged) unawaited(refreshUsage());
  }

  static bool _sameZones(List<ZonePreference> a, List<ZonePreference> b) {
    Object rule(ZoneRule r) => switch (r) {
      LibraryZoneRule(:final libraryId) => ('library', libraryId),
      GenreZoneRule(:final genreId) => ('genre', genreId),
      TechnologyZoneRule(:final technology) => ('technology', technology),
    };
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if ((x.id, x.name, x.iconKey, x.colorSlot, x.custom, rule(x.rule)) !=
          (y.id, y.name, y.iconKey, y.colorSlot, y.custom, rule(y.rule))) {
        return false;
      }
    }
    return true;
  }

  Future<void> load() async {
    await Future.wait([
      refreshSecrets(),
      refreshMediaFolder(),
      refreshZones(),
      refreshFacets(),
      refreshUsage(),
      refreshLogSize(),
      refreshAsr(),
      if (_readDownloadPrefs != null) refreshDownloadPrefs(),
    ]);
  }

  /// Serialize writes (including key changes) so an older snapshot cannot
  /// overwrite a newer setting. State remains at the saved value on failure.
  Future<bool> _write(
    Future<void> Function() action, {
    String? notice,
    String fallback = '操作失败，请重试。',
    bool persistAfterDispose = false,
  }) {
    if (_disposed) return Future.value(false);
    final operation = _writes.then((_) async {
      if (_disposed && !persistAfterDispose) return false;
      _emit(_state.copyWith(busy: true, error: null, notice: null));
      try {
        await action();
        if (!_disposed) {
          _acceptPrefs(_prefs.current);
          _emit(_state.copyWith(account: _accounts.snapshot, notice: notice));
        }
        return true;
      } catch (e) {
        _emit(_state.copyWith(error: _reason(e, fallback)));
        return false;
      } finally {
        _emit(_state.copyWith(busy: false));
      }
    });
    _writes = operation.then<void>((_) {});
    return operation;
  }

  void clearNotice() => _emit(_state.copyWith(error: null, notice: null));

  Future<bool> update(LocalPreferences Function(LocalPreferences) patch) =>
      _write(() async {
        final next = patch(_prefs.current);
        // Endpoint changes go through the same validation as the Mac form.
        if (next.translationBaseUrl != _prefs.current.translationBaseUrl ||
            next.translationModel != _prefs.current.translationModel) {
          throw const EmbyViewFailure('请使用翻译服务配置保存地址和模型。');
        }
        await _prefs.update(_freeze(next));
      }, persistAfterDispose: true);

  Future<bool> setAutoSkipIntro(bool enabled) =>
      update((p) => p.copyWith(autoSkipIntro: enabled));

  /// Updates the interface size preference (`desk` / `big` / `null` for device default).
  Future<bool> setUiSize(UiSizePreference? size) =>
      update((p) => p.copyWith(uiSize: size));

  /// The language editor may clear audio priority, but must keep at least
  /// one subtitle language. The input order is the matching order.
  Future<bool> setLanguages(List<String> languages, {required bool subtitles}) {
    final values = List<String>.unmodifiable(languages);
    return update((p) {
      if (subtitles && values.isEmpty) return p;
      return subtitles
          ? p.copyWith(subtitleLanguages: values)
          : p.copyWith(audioLanguages: values);
    });
  }

  /// Conflict detection uses the existing shortcut contract. A conflicting
  /// binding is only replaced after the host confirms the replacement.
  ShortcutAction? shortcutConflict(
    ShortcutAction action,
    ShortcutBinding binding,
  ) => _state.prefs.shortcuts.findConflict(action, binding);

  Future<bool> setShortcut(
    ShortcutAction action,
    ShortcutBinding? binding, {
    bool replaceConflict = false,
  }) => update((p) {
    final error = binding?.validationError(shortcutActionSpec(action).scope);
    if (error != null) throw EmbyViewFailure(error);
    if (binding != null &&
        !replaceConflict &&
        p.shortcuts.findConflict(action, binding) != null) {
      throw const EmbyViewFailure('快捷键已被占用，请确认是否替换。');
    }
    return p.copyWith(
      shortcuts: p.shortcuts.withBinding(
        action,
        binding,
        clearConflicts: replaceConflict,
      ),
    );
  });
  Future<bool> resetShortcut(ShortcutAction action) =>
      update((p) => p.copyWith(shortcuts: p.shortcuts.resetAction(action)));
  Future<bool> resetShortcuts() =>
      update((p) => p.copyWith(shortcuts: p.shortcuts.resetAll()));

  Future<bool> saveTranslation(String address, String model) async {
    if (_disposed) return false;
    address = address.trim();
    model = model.trim();
    _translationWrites++;
    _emit(_state.copyWith(savingTranslation: true));
    try {
      return await _write(
        () async {
          if (parseTranslationBaseUrl(address) == null) {
            throw const EmbyViewFailure('请输入有效的翻译服务地址');
          }
          if (model.isEmpty) throw const EmbyViewFailure('请输入翻译模型名称');
          final current = _prefs.current;
          if (current.translationBaseUrl == address &&
              current.translationModel == model) {
            return;
          }
          await _prefs.update(
            current.copyWith(
              translationBaseUrl: address,
              translationModel: model,
            ),
          );
          _acceptPrefs(_prefs.current);
        },
        notice: '已保存翻译服务配置',
        persistAfterDispose: true,
      );
    } finally {
      _translationWrites--;
      _emit(_state.copyWith(savingTranslation: _translationWrites > 0));
    }
  }

  Future<bool> saveBudget(String raw) => _write(
    () async {
      final v = double.tryParse(raw.trim().replaceFirst(RegExp(r'^\$'), ''));
      if (v == null || !v.isFinite || v < 0 || v > 1000000) {
        throw const EmbyViewFailure('请输入有效的美元金额');
      }
      await _prefs.update(
        _prefs.current.copyWith(monthlyBudgetMicros: (v * 1000000).round()),
      );
    },
    notice: _actionNotices ? '已更新每月预算' : null,
    persistAfterDispose: true,
  );

  Future<void> refreshSecrets() async {
    if (_disposed) return;
    final token = _token('secrets');
    _emit(_state.copyWith(loadingSecrets: true));
    try {
      final values = await _prefs.configuredSecrets();
      if (_valid('secrets', token)) {
        _emit(
          _state.copyWith(
            configuredSecrets: Set.unmodifiable(values),
            loadingSecrets: false,
            secretsLoaded: true,
          ),
        );
      }
    } catch (_) {
      if (_valid('secrets', token)) {
        _emit(_state.copyWith(loadingSecrets: false, secretsLoaded: true));
      }
    }
  }

  Future<bool> saveSecret(
    SecretKind kind,
    String? value, {
    String? editingOrigin,
  }) {
    final saving = _translationWrites > 0;
    final clean = value?.trim();

    return _write(
      () async {
        if (clean != null && clean.isEmpty) {
          throw const EmbyViewFailure('请输入密钥。');
        }
        final origin = parseTranslationBaseUrl(
          _prefs.current.translationBaseUrl,
        )?.origin;
        if (kind == SecretKind.openAi &&
            (saving || origin == null || editingOrigin != origin)) {
          throw const EmbyViewFailure('翻译服务地址已更改，请为当前服务填写密钥。');
        }
        await _prefs.setSecret(kind, clean);
        if (kind == SecretKind.openAi) {
          _token('ai_test');
          _emit(_state.copyWith(translationTest: null));
        }
        await refreshSecrets();
      },
      notice: clean == null ? '已清除密钥' : '已保存密钥',
      fallback: '密钥保存失败。请重试。',
    );
  }

  Future<void> refreshUsage() async {
    final service = _services.subtitles;
    if (service == null || _disposed) return;
    final token = _token('usage');
    _emit(_state.copyWith(loadingUsage: true));
    try {
      final usage = await service.usage();
      if (_valid('usage', token)) {
        _emit(_state.copyWith(usage: usage, loadingUsage: false));
      }
    } catch (_) {
      if (_valid('usage', token)) _emit(_state.copyWith(loadingUsage: false));
    }
  }

  Future<bool> cancelJob(String id) => _write(
    () async => _services.subtitles?.cancelJob(id),
    notice: _actionNotices ? '已取消批量任务' : null,
  );

  Future<void> refreshMediaFolder() async {
    if (_disposed) return;
    final token = _token('media');
    try {
      final status = await _prefs.mediaFolderStatus();
      if (_valid('media', token)) _setMediaStatus(status);
    } catch (e) {
      if (_valid('media', token)) _emit(_state.copyWith(error: _reason(e)));
    }
  }

  Future<bool> authorizeMediaFolder(String embyRoot) async {
    var authorized = false;
    final ok = await _write(() async {
      _token('media');
      authorized = await _prefs.authorizeMediaFolder(embyRoot: embyRoot.trim());
      if (authorized) _invalidateVerification();
      await refreshMediaFolder();
    });
    return ok && authorized;
  }

  Future<bool> configureSmb({
    required String host,
    required String share,
    required String embyRoot,
    String directory = '',
    String? username,
    String? password,
  }) => _write(() async {
    final raw = host.trim().replaceFirst(
      RegExp(r'^smb://', caseSensitive: false),
      '',
    );
    final parts = raw.split(':');
    final p = parts.length == 2 ? int.tryParse(parts[1]) : null;
    final validPort = p != null && p > 0 && p <= 65535;
    final server = validPort ? parts[0].trim() : raw;
    if (server.isEmpty || share.trim().isEmpty || embyRoot.trim().isEmpty) {
      throw const EmbyViewFailure('请填写 NAS 地址、共享文件夹和 Emby 媒体路径。');
    }
    _token('media');
    final status = await _prefs.configureSmbMediaFolder(
      SmbMediaFolderConfig(
        host: server,
        port: validPort ? p : 445,
        share: share.trim(),
        embyRoot: embyRoot.trim(),
        directory: directory.trim(),
      ),
      username: username?.trim() ?? '',
      password: password ?? '',
    );
    _invalidateVerification();
    _setMediaStatus(status);
  }, notice: 'NAS 字幕配置已保存');

  Future<bool> clearSmb() => _write(() async {
    _token('media');
    await _prefs.clearSmbMediaFolder();
    _invalidateVerification();
    await refreshMediaFolder();
  }, notice: '已清除 NAS 字幕配置');

  Future<void> verifyMediaFolder({String itemId = ''}) async {
    if (_disposed) return;
    final request = _token('verify');
    _emit(_state.copyWith(verification: null, verifiedItemTitle: null));
    await _write(() async {
      if (!_valid('verify', request)) return;
      _acceptPrefs(_prefs.current);
      final version = _mediaVersion;
      bool current() => _valid('verify', request) && version == _mediaVersion;
      try {
        final subs = _services.subtitles, data = _services.data;
        if (subs == null) throw const EmbyViewFailure('字幕服务暂不可用，无法验证目录。');
        String? title;
        itemId = itemId.trim();
        if (itemId.isEmpty) {
          if (data == null) throw const EmbyViewFailure('片库服务暂不可用，请手动输入影片 ID。');
          final home = await data.home(seriesSort: _prefs.current.seriesSort);
          if (home.continueWatching.isNotEmpty) {
            itemId = home.continueWatching.first.target.itemId;
            title = home.continueWatching.first.card.title;
          } else {
            final candidates = [
              for (final r in home.recommendations) r.card,
              for (final row in orderedHomeShelves(home))
                if (row.kind != ZoneKind.collections) ...row.shelf.items,
            ];
            // 要验证的是影片所在目录：整部剧没有自己的视频文件，有电影就先用电影。
            final first =
                candidates
                    .where((card) => card.kind == MediaKind.movie)
                    .firstOrNull ??
                candidates.firstOrNull;
            itemId = first?.id ?? '';
            title = first?.title;
          }
        }
        if (itemId.isEmpty) throw const EmbyViewFailure('片库里暂时没有可用于验证的影片。');
        _acceptPrefs(_prefs.current);
        if (!current()) return;
        final result = await subs.verifyMediaDirectory(itemId);
        _acceptPrefs(_prefs.current);
        if (!current()) return;
        _emit(_state.copyWith(verification: result, verifiedItemTitle: title));
      } catch (_) {
        _acceptPrefs(_prefs.current);
        if (current()) rethrow;
      }
    }, fallback: '验证 NAS 媒体目录失败。');
  }

  Future<void> refreshZones() async {
    final data = _services.data;
    if (data == null || _disposed) return;
    final token = _token('zones');
    try {
      final zones = await data.zones();
      if (_valid('zones', token)) {
        _emit(_state.copyWith(zoneTiles: List.unmodifiable(zones)));
      }
    } catch (_) {}
  }

  Future<void> refreshFacets() async {
    final data = _services.data;
    if (data == null || _disposed) return;
    final token = _token('facets');
    _emit(_state.copyWith(loadingFacets: true, facetsError: null));
    try {
      final f = await data.customZoneFacets();
      if (_valid('facets', token)) {
        _emit(
          _state.copyWith(
            loadingFacets: false,
            facets: ZoneFacets(
              genres: List.unmodifiable(f.genres),
              technologies: List.unmodifiable(f.technologies),
              libraries: List.unmodifiable(f.libraries),
            ),
          ),
        );
      }
    } catch (e) {
      if (_valid('facets', token)) {
        _emit(
          _state.copyWith(
            loadingFacets: false,
            facetsError: _reason(e, '无法读取筛选条件，请重试。'),
          ),
        );
      }
    }
  }

  /// Mac's default rule order when a new zone editor opens.
  ZoneRule? get defaultZoneRule {
    final facets = _state.facets;
    if (facets == null) return null;
    if (facets.genres.isNotEmpty) {
      return ZoneRule.genre(facets.genres.first.value);
    }
    if (facets.technologies.isNotEmpty) {
      return ZoneRule.technology(facets.technologies.first.value);
    }
    if (facets.libraries.isNotEmpty) {
      return ZoneRule.library(facets.libraries.first.value);
    }
    return null;
  }

  String defaultZoneName(ZoneRule rule) => switch (rule) {
    GenreZoneRule(:final genreId) =>
      _state.facets?.genres
              .where((f) => f.value == genreId)
              .firstOrNull
              ?.label ??
          genreId,
    LibraryZoneRule(:final libraryId) =>
      _state.facets?.libraries
              .where((f) => f.value == libraryId)
              .firstOrNull
              ?.label ??
          libraryId,
    TechnologyZoneRule(:final technology) =>
      _state.facets?.technologies
              .where((f) => f.value == technology)
              .firstOrNull
              ?.label ??
          switch (technology) {
            TechFilter.uhd4k => '4K',
            TechFilter.dolbyVision => '杜比视界',
            TechFilter.hdr => 'HDR',
            TechFilter.surround51 => '5.1',
          },
  };

  Future<bool> saveZone({
    ZonePreference? initial,
    required String name,
    required String iconKey,
    required int colorSlot,
    required ZoneRule rule,
  }) => _write(() async {
    // An existing built-in library may be renamed/restyled but its filter
    // cannot be changed by the Mac editor.
    final chosenRule =
        initial != null && !initial.custom && initial.rule is LibraryZoneRule
        ? initial.rule
        : rule;
    // The editor shows the resolved icon. Keep the stored value unless the
    // user picked another one, so an automatic icon stays automatic.
    final stored = _prefs.current.zones
        .where((z) => z.id == initial?.id)
        .firstOrNull;
    final iconUntouched =
        initial != null &&
        EvIcons.byKey(iconKey).key == EvIcons.byKey(initial.iconKey).key;
    await _prefs.saveZone(
      ZonePreference(
        id: initial?.id ?? 'z_${DateTime.now().microsecondsSinceEpoch}',
        name: name.trim().isEmpty ? defaultZoneName(chosenRule) : name.trim(),
        iconKey: iconUntouched ? (stored?.iconKey ?? iconKey) : iconKey,
        colorSlot: colorSlot,
        rule: chosenRule,
        custom: initial?.custom ?? true,
      ),
    );
    _acceptPrefs(_prefs.current);
    await refreshZones();
  }, fallback: '保存分区失败，请重试。');

  Future<bool> removeZone(ZonePreference zone) => _write(() async {
    if (!zone.custom) {
      throw const EmbyViewFailure('默认片库分区不能删除。');
    }
    await _prefs.removeCustomZone(zone.id);
    _acceptPrefs(_prefs.current);
    await refreshZones();
  }, fallback: '删除分区失败，请重试。');

  Future<bool> moveZone(int index, int delta) => _write(
    () async {
      final ids = _state.displayedZones.map((z) => z.id).toList();
      final target = index + delta;
      if (index < 0 ||
          index >= ids.length ||
          target < 0 ||
          target >= ids.length) {
        return;
      }
      ids.insert(target, ids.removeAt(index));
      await _prefs.reorderZones(ids);
      _acceptPrefs(_prefs.current);
      await refreshZones();
    },
    notice: _actionNotices ? '已更新分区顺序' : null,
  );

  Future<bool> resetZones() => _write(
    () async {
      await _prefs.resetZones();
      _acceptPrefs(_prefs.current);
      await refreshZones();
    },
    notice: _actionNotices ? '已恢复默认分区' : null,
  );

  Future<bool> saveServerAlias(String alias) => update((p) {
    final a = _accounts.snapshot;
    final key = serverAliasKey(
      serverId: a.current?.serverId ?? a.profiles.firstOrNull?.serverId,
      serverName: a.serverName,
      serverAddress: a.activeAddress?.url ?? a.serverAddress,
    );
    final aliases = Map<String, String>.of(p.serverAliases);
    if (alias.trim().isEmpty) {
      aliases.remove(key);
    } else {
      aliases[key] = alias.trim();
    }
    return p.copyWith(serverAliases: aliases);
  });

  Future<bool> saveAddress({
    String? id,
    required String url,
    String label = '',
    String subtitle = '',
  }) => _write(() async {
    final parsed = parseEmbyServerAddress(url);
    if (parsed == null) {
      throw const EmbyViewFailure(
        '请填写有效的服务器地址（如 http://nas.local:8096 或 https://emby.example.com）。',
      );
    }
    final normalized = parsed.toString();
    final entry = ServerAddressEntry(
      id: id ?? 'addr_${DateTime.now().microsecondsSinceEpoch}',
      url: normalized,
      label: label.trim().isEmpty
          ? inferServerAddressLabel(normalized)
          : label.trim(),
      subtitle: subtitle.trim().isEmpty
          ? inferServerAddressSubtitle(normalized)
          : subtitle.trim(),
    );
    if (id == null) {
      await _accounts.addServerAddress(entry);
    } else {
      await _accounts.updateServerAddress(entry);
    }
  },
    notice: _actionNotices
        ? (id == null ? '已添加服务器地址' : '已更新服务器地址')
        : null,
    fallback: '保存地址失败，请重试。',
  );

  Future<bool> moveAddress(int index, int delta) => _write(
    () async {
      final ids = _state.addresses.map((a) => a.id).toList();
      final target = index + delta;
      if (index < 0 ||
          index >= ids.length ||
          target < 0 ||
          target >= ids.length) {
        return;
      }
      ids.insert(target, ids.removeAt(index));
      await _accounts.reorderServerAddresses(ids);
    },
    notice: _actionNotices ? '已更新地址优先级' : null,
  );
  Future<bool> activateAddress(String id) => _write(
    () => _accounts.activateServerAddress(id),
    notice: _actionNotices ? '已切换活跃地址' : null,
  );
  Future<bool> removeAddress(String id) => _write(
    () => _accounts.removeServerAddress(id),
    notice: _actionNotices ? '已删除地址' : null,
  );
  Future<bool> retryConnection({bool silent = false}) => silent
      ? _probeConnection()
      : _write(_accounts.retryConnection, notice: '已重新检测服务器连接');

  Future<bool> _probeConnection() async {
    if (_disposed) return false;
    try {
      await _accounts.retryConnection();
      if (!_disposed) _emit(_state.copyWith(account: _accounts.snapshot));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> switchProfile(String id) {
    final name = _accounts.snapshot.profiles
        .where((p) => p.id == id)
        .firstOrNull
        ?.displayName;
    return _write(
      () async {
        if (_accounts.snapshot.current?.id != id) await _accounts.switchTo(id);
      },
      notice: _actionNotices && name != null ? '已切换到 $name' : null,
    );
  }
  Future<bool> signOut() => _write(_accounts.signOut);
  Future<bool> removeAccount(String id) => _write(
    () => _accounts.removeLocalAccount(id),
    notice: _actionNotices ? '已移出本机账号' : null,
  );
  Future<bool> removeServer() => _write(_accounts.removeCurrentServer);

  Future<bool> importBrowseBgm() async {
    var imported = false;
    final ok = await _write(() async {
      final result = await _importBgm?.call();
      if (result == null || _disposed) return;
      await _prefs.update(
        _prefs.current.copyWith(
          browseBgmPreset: BrowseBgmPreset.custom,
          browseBgmCustomPath: result.path,
          browseBgmCustomName: result.name,
        ),
      );
      imported = true;
    });
    return ok && imported;
  }

  Future<bool> clearBrowseBgm() => _write(() async {
    await _clearBgm?.call(_prefs.current.browseBgmCustomPath);
    if (_disposed) return;
    final p = _prefs.current;
    await _prefs.update(
      p.copyWith(
        browseBgmPreset: p.browseBgmPreset == BrowseBgmPreset.custom
            ? BrowseBgmPreset.cinemaNight
            : p.browseBgmPreset,
        browseBgmCustomPath: null,
        browseBgmCustomName: null,
      ),
    );
  });

  Future<void> refreshAsr() => _asrAction(null);
  Future<void> downloadAsr() => _asrAction(_downloadAsr);
  Future<void> cancelAsr() => _asrAction(_cancelAsr);
  Future<void> deleteAsr() => _asrAction(_deleteAsr);
  Future<void> _asrAction(Future<void> Function()? action) async {
    if (_disposed || _readAsr == null || _state.asrBusy) return;
    final token = _token('asr');
    _asrTimer?.cancel();
    if (action != null) _emit(_state.copyWith(asrBusy: true));
    try {
      await action?.call();
      final status = await _readAsr();
      if (!_valid('asr', token)) return;
      _emit(_state.copyWith(asrStatus: status, asrBusy: false, asrError: null));
      if (status.phase == SettingsAsrPhase.downloading) {
        _asrTimer = Timer(const Duration(milliseconds: 500), refreshAsr);
      }
    } catch (e) {
      if (_valid('asr', token)) {
        _emit(
          _state.copyWith(
            asrStatus: null,
            asrBusy: false,
            asrError: _reason(e, '无法读取模型状态，请重试。'),
          ),
        );
      }
    }
  }

  Future<void> refreshLogSize() async {
    if (_disposed) return;
    final token = _token('logs');
    var bytes = 0;
    try {
      bytes = await _exporter.estimateRecentLogsBytes();
    } catch (_) {}
    if (_valid('logs', token)) _emit(_state.copyWith(recentLogBytes: bytes));
  }

  Future<void> exportDiagnostics({String? destinationPath}) async {
    if (_disposed || _state.exporting) return;
    _emit(
      _state.copyWith(
        exporting: true,
        diagnostics: null,
        error: null,
        notice: null,
      ),
    );
    try {
      final result = destinationPath == null
          ? await evExportDiagnosticsViaDialog(
              exporter: _exporter,
              buildInfo: _state.buildInfo,
            )
          : await _exporter.exportSanitizedBundle(
              destinationPath: destinationPath,
              buildInfo: _state.buildInfo,
            );
      if (result != null) {
        _emit(
          _state.copyWith(
            diagnostics: result,
            notice:
                '已导出脱敏日志（${EvDiagnosticsExporter.formatByteSize(result.byteCount)}）：${result.path}',
          ),
        );
      }
    } catch (e) {
      _emit(_state.copyWith(error: _reason(e, '导出诊断日志失败，请重试。')));
    } finally {
      _emit(_state.copyWith(exporting: false));
    }
  }

  void clearTranslationTest() {
    if (_disposed) return;
    _token('ai_test');
    if (_state.translationTest != null) {
      _emit(_state.copyWith(translationTest: null));
    }
  }

  Future<String?> _resolveTranslationKey(Uri base) async {
    if (_readTranslationKey != null) {
      final k = (await _readTranslationKey(base))?.trim();
      if (k != null && k.isNotEmpty) return k;
      return null;
    }
    final prefs = _services.preferences;
    if (prefs is MachinePreferences) {
      try {
        final direct = (await prefs.readTranslationKey(base))?.trim();
        if (direct != null && direct.isNotEmpty) return direct;
      } catch (_) {}
      try {
        final fallback = (await prefs.readSecret(SecretKind.openAi))?.trim();
        if (fallback != null && fallback.isNotEmpty) return fallback;
      } catch (_) {}
    }
    return null;
  }

  static Uri _joinEndpoint(Uri base, String suffix) {
    final cleanPath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$cleanPath/$suffix');
  }

  static bool _isModelNotFoundResponse(int status, String body) {
    if (status == 404) return true;
    if (status != 400) return false;
    final lower = body.toLowerCase();
    return lower.contains('model_not_found') ||
        (lower.contains('model') &&
            (lower.contains('not found') ||
                lower.contains('does not exist') ||
                lower.contains('not exist') ||
                lower.contains('invalid model') ||
                lower.contains('unknown')));
  }

  static String? _extractErrorMessage(String body, {String? secret}) {
    String? raw;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          raw = err['message'] as String;
        } else if (err is String) {
          raw = err;
        } else if (decoded['message'] is String) {
          raw = decoded['message'] as String;
        }
      }
    } catch (_) {
      return null;
    }
    if (raw == null) return null;
    var sanitized = raw;
    if (secret != null && secret.isNotEmpty) {
      sanitized = sanitized.replaceAll(secret, '***');
    }
    sanitized = sanitized
        .replaceAll(RegExp(r'\bsk-[A-Za-z0-9_-]{8,}\b'), '***')
        .replaceAll(RegExp(r'Bearer\s+\S+', caseSensitive: false), 'Bearer ***')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (sanitized.isEmpty) return null;
    const maxLen = 120;
    if (sanitized.length > maxLen) {
      return '${sanitized.substring(0, maxLen - 1).trimRight()}…';
    }
    return sanitized;
  }

  static String? _extractTranslationText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return null;
      final first = choices.first;
      if (first is! Map) return null;
      final message = first['message'];
      if (message is Map) {
        final content = message['content'];
        if (content is String && content.trim().isNotEmpty) {
          return content.trim();
        }
        if (content is List) {
          final joined = content
              .whereType<Map>()
              .map((part) => part['text'])
              .whereType<String>()
              .join()
              .trim();
          if (joined.isNotEmpty) return joined;
        }
      }
      final text = first['text'];
      if (text is String && text.trim().isNotEmpty) return text.trim();
    } catch (_) {}
    return null;
  }

  Future<List<String>> _fetchAvailableModels(
    http.Client client,
    Uri base,
    String apiKey,
  ) async {
    try {
      final res = await client
          .get(
            _joinEndpoint(base, 'models'),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return const [];
      final data = decoded['data'];
      if (data is! List) return const [];
      final seen = <String>{};
      final models = <String>[];
      for (final entry in data) {
        if (entry is Map && entry['id'] is String) {
          final id = (entry['id'] as String).trim();
          if (id.isNotEmpty && seen.add(id)) {
            models.add(id);
          }
        }
      }
      models.sort();
      return List.unmodifiable(models.take(12));
    } catch (_) {
      return const [];
    }
  }

  /// Sends a live one-line translation probe against [address] & [model]
  /// (even before saving) using the key stored in the local keychain.
  Future<TranslationTestState?> testTranslation(
    String address,
    String model,
  ) async {
    if (_disposed) return null;
    final cleanAddress = address.trim();
    final cleanModel = model.trim();
    final base = parseTranslationBaseUrl(cleanAddress);
    if (base == null || cleanModel.isEmpty) {
      return null;
    }
    final token = _token('ai_test');
    final testing = TranslationTestState(
      phase: TranslationTestPhase.testing,
      address: cleanAddress,
      model: cleanModel,
    );
    _emit(_state.copyWith(translationTest: testing));

    final apiKey = await _resolveTranslationKey(base);
    if (!_valid('ai_test', token)) return null;
    if (apiKey == null || apiKey.isEmpty) {
      _emit(_state.copyWith(translationTest: null));
      return null;
    }

    final ownsClient = _httpClient == null;
    final client = _httpClient ?? http.Client();
    final sw = Stopwatch()..start();
    try {
      final res = await client
          .post(
            _joinEndpoint(base, 'chat/completions'),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': cleanModel,
              'temperature': 0,
              'max_completion_tokens': 64,
              'messages': [
                {
                  'role': 'system',
                  'content': 'Translate the user sentence into natural Simplified Chinese. Reply with only the translation.',
                },
                {
                  'role': 'user',
                  'content': TranslationTestState.defaultSampleSource,
                },
              ],
            }),
          )
          .timeout(_translationTestTimeout);
      sw.stop();
      if (!_valid('ai_test', token)) return null;

      final bodyText = utf8.decode(res.bodyBytes, allowMalformed: true);
      if (res.statusCode == 401 || res.statusCode == 403) {
        final next = TranslationTestState(
          phase: TranslationTestPhase.unauthorized,
          address: cleanAddress,
          model: cleanModel,
          elapsed: sw.elapsed,
        );
        _emit(_state.copyWith(translationTest: next));
        return next;
      }
      if (_isModelNotFoundResponse(res.statusCode, bodyText)) {
        final models = await _fetchAvailableModels(client, base, apiKey);
        if (!_valid('ai_test', token)) return null;
        final next = TranslationTestState(
          phase: TranslationTestPhase.modelNotFound,
          address: cleanAddress,
          model: cleanModel,
          elapsed: sw.elapsed,
          availableModels: models,
        );
        _emit(_state.copyWith(translationTest: next));
        return next;
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final translated = _extractTranslationText(bodyText);
        if (translated != null && translated.isNotEmpty) {
          final next = TranslationTestState(
            phase: TranslationTestPhase.ok,
            address: cleanAddress,
            model: cleanModel,
            elapsed: sw.elapsed,
            sampleSource: TranslationTestState.defaultSampleSource,
            sampleTranslation: translated,
          );
          _emit(_state.copyWith(translationTest: next));
          return next;
        }
      }
      final next = TranslationTestState(
        phase: TranslationTestPhase.unreachable,
        address: cleanAddress,
        model: cleanModel,
        elapsed: sw.elapsed,
        httpStatus: res.statusCode,
        detail: _extractErrorMessage(bodyText, secret: apiKey),
      );
      _emit(_state.copyWith(translationTest: next));
      return next;
    } on TimeoutException {
      if (!_valid('ai_test', token)) return null;
      final next = TranslationTestState(
        phase: TranslationTestPhase.unreachable,
        address: cleanAddress,
        model: cleanModel,
        elapsed: _translationTestTimeout,
      );
      _emit(_state.copyWith(translationTest: next));
      return next;
    } on SocketException {
      if (!_valid('ai_test', token)) return null;
      final next = TranslationTestState(
        phase: TranslationTestPhase.unreachable,
        address: cleanAddress,
        model: cleanModel,
      );
      _emit(_state.copyWith(translationTest: next));
      return next;
    } catch (_) {
      if (!_valid('ai_test', token)) return null;
      final next = TranslationTestState(
        phase: TranslationTestPhase.unreachable,
        address: cleanAddress,
        model: cleanModel,
      );
      _emit(_state.copyWith(translationTest: next));
      return next;
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<void> refreshDownloadPrefs() async {
    if (_disposed) return;
    final token = _token('dl_prefs');
    try {
      if (_readDownloadPrefs != null) {
        final r = await _readDownloadPrefs();
        if (_valid('dl_prefs', token)) {
          _emit(
            _state.copyWith(
              downloadLimitMb: r.limitMb,
              downloadAutoDeleteWatched: r.autoDeleteWatched,
            ),
          );
        }
        return;
      }
      final sp = await SharedPreferences.getInstance();
      if (!_valid('dl_prefs', token)) return;
      final storedLimit = DownloadsLogic.current?.limitMb ?? sp.getInt(_kDownloadLimitKey);
      final storedHours = sp.getInt(_kDownloadRemoveWatchedKey);
      _emit(
        _state.copyWith(
          downloadLimitMb: storedLimit ?? defaultDownloadLimitMb,
          downloadAutoDeleteWatched: storedHours == null ? true : storedHours >= 0,
        ),
      );
    } catch (_) {
      // Keep defaults when SharedPreferences is unavailable (e.g. unit tests).
    }
  }

  Future<bool> setDownloadLimitMb(int limitMb) async {
    if (_disposed) return false;
    final normalized = limitMb < 0 ? 0 : limitMb;
    _emit(_state.copyWith(downloadLimitMb: normalized));
    try {
      // The active queue uses account-scoped preferences and listens to
      // their changes. A direct global write bypasses both.
      final write = _writeDownloadLimitMb ?? DownloadsLogic.current?.setLimitMb;
      if (write != null) {
        await write(normalized);
      } else {
        final sp = await SharedPreferences.getInstance();
        await sp.setInt(_kDownloadLimitKey, normalized);
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> setDownloadAutoDeleteWatched(bool enabled) async {
    if (_disposed) return false;
    _emit(_state.copyWith(downloadAutoDeleteWatched: enabled));
    try {
      if (_writeDownloadAutoDeleteWatched != null) {
        await _writeDownloadAutoDeleteWatched(enabled);
      } else {
        final sp = await SharedPreferences.getInstance();
        final prevHours = sp.getInt(_kDownloadRemoveWatchedKey) ?? -1;
        if (prevHours < 0 && enabled) {
          await sp.setString(
            _kDownloadRemoveWatchedSinceKey,
            DateTime.now().toUtc().toIso8601String(),
          );
        }
        await sp.setInt(_kDownloadRemoveWatchedKey, enabled ? 24 : -1);
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _asrTimer?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }
}
