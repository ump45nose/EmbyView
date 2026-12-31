import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../contracts/accounts.dart';
import '../contracts/internal/media_directory.dart';
import '../subtitles/store/local_media_directory.dart';
import '../subtitles/store/smb_media_directory.dart';
import '../subtitles/store/media_directory_paths.dart';
import '../contracts/common.dart';
import '../contracts/learning.dart';
import '../contracts/media.dart';
import '../contracts/playback.dart';
import '../contracts/preferences.dart';
import '../contracts/shortcuts.dart';
import '../contracts/subtitles.dart';
import '../platform_mode.dart';

/// Device choices are independent of Moonfin's per-user preference scope.
class MachinePreferences implements EmbyViewPreferences {
  MachinePreferences._(
    this._store,
    this._secrets,
    this._folder,
    this._defaults,
    this._loadDefaultZones,
    this._smbChannel,
    this._useSmb,
    this._defaultGlassBlur,
  ) {
    try {
      final raw = _store.getString(_key);
      final stored = raw == null ? <String, dynamic>{} : jsonDecode(raw) as Map;
      // Before the user-set marker existed, glass was on by default
      // everywhere, so a stored `false` can only be a manual choice.
      _glassBlurUserSet = stored['glassBlurUserSet'] == true ||
          (!stored.containsKey('glassBlurUserSet') && stored['glassBlur'] == false);
      _current = _decode(stored);
      final smb = stored['smbMediaFolder'];
      if (smb is Map) {
        _smbConfig = SmbMediaFolderConfig(host: smb['host'] as String, port: smb['port'] as int,
          share: smb['share'] as String, directory: smb['directory'] as String, embyRoot: smb['embyRoot'] as String);
        _smbIdentity = smb['identity'] as String;
      }
      _localIdentity = stored['mediaFolderIdentity'] as String? ?? '';

    } catch (_) {
      _current = LocalPreferences(zones: _defaults, glassBlur: _defaultGlassBlur);
    }
  }

  static const _key = 'embyview.machine.v1';
  static Future<MachinePreferences> open({
    SharedPreferences? store,
    FlutterSecureStorage secrets = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
    MethodChannel folder = const MethodChannel('embyview/media_folder'),
    MethodChannel smbChannel = const MethodChannel('embyview/smb'),
    bool? useSmb,
    List<ZonePreference> defaultZones = const [],
    Future<List<ZonePreference>> Function()? loadDefaultZones,
    bool? defaultGlassBlur,
  }) async {
    final result = MachinePreferences._(
      store ?? await SharedPreferences.getInstance(),
      secrets,
      folder,
      List.unmodifiable(defaultZones),
      loadDefaultZones,
      smbChannel,
      useSmb ?? (Platform.isAndroid || Platform.isWindows),
      defaultGlassBlur ?? defaultGlassBlurForPlatform(isAndroidTv: isEmbyViewAndroidTv),
    );
    if (result._useSmb || result._smbConfig != null) {
      await result._openSmb(connect: false);
    } else {
      await result.mediaFolderStatus();
    }
    return result;
  }

  final SharedPreferences _store;
  final FlutterSecureStorage _secrets;
  final MethodChannel _folder;
  final MethodChannel _smbChannel;
  final bool _useSmb;
  SmbMediaFolderConfig? _smbConfig;
  String _smbIdentity = '', _localIdentity = '';
  MediaDirectory? _directory;
  Future<void> _directoryTail = Future.value();
  Future<T> _serialDirectory<T>(Future<T> Function() operation) {
    final result = _directoryTail.then((_) => operation());
    _directoryTail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
  Future<void> _invalidateDirectory() async {
    final old = _directory;
    _directory = null;
    try { await old?.close(); } catch (_) { /* Stale connection is gone. */ }
  }
  Future<void> invalidateMediaDirectory() => _serialDirectory(_invalidateDirectory);
  static String _smbCredentialKey(String identity) => 'embyview.smb.credentials.$identity';

  Future<MediaDirectory> mediaDirectory() => _serialDirectory(() async {
    if (_useSmb || _smbConfig != null) {
      final old = _directory;
      if (old != null) {
        try { await old.verifyDirectory('.'); return old; } catch (_) { await _invalidateDirectory(); }
      }
      final status = await _openSmb();
      final directory = _directory;
      if (directory != null) return directory;
      throw EmbyViewFailure(status.reason ?? folderUnavailable.reason, retryable: true, code: folderUnavailable.code);
    }
    final status = await _localFolderStatus();
    if (status.state != MediaFolderState.authorized || status.localRoot == null) {
      await _invalidateDirectory();
      throw EmbyViewFailure(status.reason ?? folderUnavailable.reason, retryable: true, code: folderUnavailable.code);
    }
    final candidate = await LocalMediaDirectory.open(status);
    final identity = '${candidate.authorizationIdentity}:$_localIdentity';
    if (_directory?.authorizationIdentity == identity && _directory?.status.writable == status.writable) {
      await candidate.close();
      return _directory!;
    }
    await candidate.close();
    await _invalidateDirectory();
    return _directory = await LocalMediaDirectory.open(status, identity: identity, preserveLegacyJobs: _localIdentity.isEmpty);
  });

  /// Glass is off by default on Android TV and on everywhere else; only a
  /// value the user changed in Settings overrides the platform default.
  static bool defaultGlassBlurForPlatform({required bool isAndroidTv}) => !isAndroidTv;

  final List<ZonePreference> _defaults;
  final Future<List<ZonePreference>> Function()? _loadDefaultZones;
  final bool _defaultGlassBlur;
  bool _glassBlurUserSet = false;
  final _changes = StreamController<LocalPreferences>.broadcast(sync: true);
  late LocalPreferences _current;
  Future<void> _write = Future.value();
  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  Future<void> _save(FutureOr<LocalPreferences> Function() value) {
    final operation = _write.then((_) async {
      final next = await value();
      if (next.glassBlur != _current.glassBlur) _glassBlurUserSet = true;
      final candidate = _decode(
        _encode(next),
        mediaFolder: _current.mediaFolder,
      );
      try {
        if (!await _store.setString(_key, jsonEncode(_encode(candidate)))) {
          throw StateError('Preference write rejected');
        }
      } catch (_) {
        throw const EmbyViewFailure('无法保存本机设置，请重试。', retryable: true);
      }
      _current = candidate;
      _changes.add(_current);
    });
    _write = operation.catchError((_) {});
    return operation;
  }

  @override
  Future<void> update(LocalPreferences value) => _save(() => value);
  LocalPreferences _withZones(List<ZonePreference> zones) => _decode({
    ..._encode(_current),
    'zones': zones.map(_zoneJson).toList(),
  }, mediaFolder: _current.mediaFolder);

  Future<List<ZonePreference>> _editableZones({bool reset = false}) async {
    if (!reset && _current.zones.isNotEmpty) return _current.zones;
    try {
      return List.unmodifiable(await _loadDefaultZones?.call() ?? _defaults);
    } catch (error) {
      if (error is EmbyViewFailure) rethrow;
      throw const EmbyViewFailure('无法读取默认片库，设置未更改。', retryable: true);
    }
  }

  @override
  Future<void> saveZone(ZonePreference value) => _save(() async {
    final zones = [...await _editableZones()];
    final index = zones.indexWhere((z) => z.id == value.id);
    if (index < 0) {
      zones.add(value);
    } else {
      zones[index] = value;
    }
    return _withZones(zones);
  });
  @override
  Future<void> removeCustomZone(String zoneId) => _save(
    () async => _withZones(
      (await _editableZones())
          .where((z) => z.id != zoneId || !z.custom)
          .toList(),
    ),
  );
  @override
  Future<void> reorderZones(List<String> ids) => _save(() async {
    final remaining = {for (final z in await _editableZones()) z.id: z};
    final ordered = <ZonePreference>[];
    for (final id in ids) {
      final z = remaining.remove(id);
      if (z != null) ordered.add(z);
    }
    return _withZones([...ordered, ...remaining.values]);
  });
  @override
  Future<void> resetZones() =>
      _save(() async => _withZones(await _editableZones(reset: true)));

  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async {
    if (!embyRoot.startsWith('/')) {
      throw const EmbyViewFailure('请填写 Emby 的绝对媒体根路径。');
    }
    try {
      final result = await _folder.invokeMapMethod<String, dynamic>(
        'authorize',
        {'embyRoot': embyRoot},
      );
      if (result?['cancelled'] == true) return false;
      await invalidateMediaDirectory();
      _localIdentity = const Uuid().v4();
      await _save(() => _current);
      _publishFolder(_folderStatus(result ?? {}, embyRoot));
      return _current.mediaFolder.state == MediaFolderState.authorized;
    } on MissingPluginException {
      throw const EmbyViewFailure('当前环境未提供媒体目录授权。');
    } on PlatformException {
      throw const EmbyViewFailure('无法授权媒体目录，请重新选择。', retryable: true);
    }
  }

  @override
  Future<MediaFolderStatus> mediaFolderStatus() => _serialDirectory(() async {
    if (_useSmb || _smbConfig != null) {
      final root = _directory;
      if (root is SmbMediaDirectory) {
        try {
          final status = await root.refreshStatus();
          _publishFolder(status);
          return status;
        } catch (_) { await _invalidateDirectory(); }
      }
      return _openSmb();
    }
    final status = await _localFolderStatus();
    if (status.state != MediaFolderState.authorized || _directory?.status.localRoot != status.localRoot ||
        _directory?.status.embyRoot != status.embyRoot) await _invalidateDirectory();
    return status;
  });

  Future<MediaFolderStatus> _localFolderStatus() async {
    try {
      final result = await _folder.invokeMapMethod<String, dynamic>('status');
      _publishFolder(
        _folderStatus(result ?? {}, _current.mediaFolder.embyRoot),
      );
    } on MissingPluginException {
      _publishFolder(
        const MediaFolderStatus(state: MediaFolderState.unconfigured),
      );
    } on PlatformException {
      _publishFolder(
        MediaFolderStatus(
          state: MediaFolderState.invalid,
          embyRoot: _current.mediaFolder.embyRoot,
          reason: '无法读取目录授权，请重新选择。',
        ),
      );
    }
    return _current.mediaFolder;
  }

  Future<MediaFolderStatus> _openSmb({bool connect = true}) async {
    final config = _smbConfig;
    MediaFolderStatus status(MediaFolderState state, {bool configured = false, String? reason}) => MediaFolderStatus(
      state: state, kind: MediaFolderKind.smb, smb: config, embyRoot: config?.embyRoot ?? '/mnt/media',
      credentialsConfigured: configured, reason: reason);
    MediaFolderStatus value;
    if (config == null) {
      value = status(MediaFolderState.unconfigured);
    } else {
      var configured = false;
      try {
        final raw = await _readKey(_smbCredentialKey(_smbIdentity));
        final credentials = raw == null ? null : jsonDecode(raw);
        final user = credentials is List && credentials.length == 2 ? credentials[0] as String? : null;
        final password = credentials is List && credentials.length == 2 ? credentials[1] as String? : null;
        configured = user?.isNotEmpty == true && password?.isNotEmpty == true;
        if (!configured) {
          value = status(MediaFolderState.denied, reason: '请填写 SMB 用户名与密码。');
        } else if (!connect) {
          value = status(MediaFolderState.unmounted, configured: true, reason: '尚未连接 SMB 媒体目录。');
        } else {
          final root = await SmbMediaDirectory.open(config, user!, password!, identity: _smbIdentity, channel: _smbChannel);
          _directory = root;
          value = root.status;
        }
      } on EmbyViewFailure catch (error) {
        value = status(switch (error.code) {
          'subtitle_smb_denied' => MediaFolderState.denied,
          'subtitle_path_outside_root' => MediaFolderState.invalid,
          _ => MediaFolderState.unmounted,
        }, configured: configured, reason: error.reason);
      } catch (_) {
        value = status(MediaFolderState.invalid, configured: configured, reason: '无法读取 SMB 配置与凭据。');
      }
    }
    _publishFolder(value);
    return value;
  }

  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(SmbMediaFolderConfig config, {
    required String username, required String password,
  }) => _serialDirectory(() async {
    final host = config.host.trim();
    if (host.isEmpty || host.contains(RegExp(r'[/\\@\s]')) || config.port < 1 || config.port > 65535 ||
        !config.embyRoot.startsWith('/') || config.embyRoot.startsWith('//') ||
        p.posix.split(config.embyRoot).contains('..') ||
        checkedRelativeParts(config.share).length != 1) {
      throw const EmbyViewFailure('请填写有效的 SMB 主机、共享、媒体根路径与凭据。');
    }
    checkedRelativeParts(config.directory);
    final previous = _smbConfig;
    final previousIdentity = _smbIdentity;
    // Resolve each omitted field from secure storage before changing anything.
    // Keep the old credential identity until the new configuration is persisted.
    var user = username;
    var pass = password;
    if ((user.isEmpty || pass.isEmpty) && previous != null && previousIdentity.isNotEmpty) {
      final raw = await _readKey(_smbCredentialKey(previousIdentity));
      if (raw != null) {
        try {
          final stored = jsonDecode(raw);
          if (stored is List && stored.length == 2) {
            if (user.isEmpty && stored[0] is String) user = stored[0] as String;
            if (pass.isEmpty && stored[1] is String) pass = stored[1] as String;
          }
        } on FormatException {
          // Invalid stored credentials require the missing fields to be supplied.
        }
      }
    }
    if (user.isEmpty || pass.isEmpty) {
      throw const EmbyViewFailure('请填写有效的 SMB 主机、共享、媒体根路径与凭据。');
    }
    final identity = const Uuid().v4();
    try {
      await _secrets.write(key: _smbCredentialKey(identity), value: jsonEncode([user, pass]));
    } catch (_) { throw const EmbyViewFailure('无法保存 SMB 凭据。', retryable: true); }
    _smbConfig = SmbMediaFolderConfig(host: host, port: config.port, share: config.share,
      directory: config.directory, embyRoot: p.posix.normalize(config.embyRoot));
    _smbIdentity = identity;
    try { await _save(() => _current); }
    catch (_) {
      _smbConfig = previous;
      _smbIdentity = previousIdentity;
      try { await _secrets.delete(key: _smbCredentialKey(identity)); } catch (_) {}
      rethrow;
    }
    await _invalidateDirectory();
    if (previousIdentity.isNotEmpty) {
      try { await _secrets.delete(key: _smbCredentialKey(previousIdentity)); } catch (_) {}
    }
    return _openSmb();
  });

  @override
  Future<void> clearSmbMediaFolder() => _serialDirectory(() async {
    final previous = _smbConfig;
    final identity = _smbIdentity;
    _smbConfig = null;
    _smbIdentity = '';
    try { await _save(() => _current); }
    catch (_) { _smbConfig = previous; _smbIdentity = identity; rethrow; }
    await _invalidateDirectory();
    try {
      if (identity.isNotEmpty) await _secrets.delete(key: _smbCredentialKey(identity));
    } catch (_) { throw const EmbyViewFailure('无法清除 SMB 凭据。', retryable: true); }
    if (_useSmb) { await _openSmb(); } else { await _localFolderStatus(); }
  });

  MediaFolderStatus _folderStatus(Map<String, dynamic> value, String root) {
    final state = value['authorized'] == true
        ? MediaFolderState.authorized
        : _enum(
            MediaFolderState.values,
            value['state'],
            value['stale'] == true
                ? MediaFolderState.invalid
                : MediaFolderState.unconfigured,
          );
    return MediaFolderStatus(
      state: state,
      embyRoot: value['embyRoot'] as String? ?? root,
      localRoot: state == MediaFolderState.authorized
          ? value['path'] as String?
          : null,
      writable: state == MediaFolderState.authorized
          ? value['writable'] as bool?
          : null,
      reason: value['reason'] as String?,
    );
  }

  void _publishFolder(MediaFolderStatus status) {
    _current = _decode(_encode(_current), mediaFolder: status);
    _changes.add(_current);
  }

  String _secretKey(SecretKind kind, [Uri? translationBase]) {
    final name = 'embyview.secret.${kind.name}';
    if (kind != SecretKind.openAi) return name;
    final origin = (translationBase ?? parseTranslationBaseUrl(_current.translationBaseUrl))?.origin;
    if (origin == null) throw const EmbyViewFailure('请在设置中填写有效的翻译服务地址。', code: 'subtitle_translation_url');
    // Existing installations used the unqualified key for the official OpenAI service.
    return origin == Uri.parse(defaultTranslationBaseUrl).origin ? name : '$name.$origin';
  }

  Future<String?> readTranslationKey(Uri base) => _readKey(_secretKey(SecretKind.openAi, base));

  /// Internal subtitle/provider port; never exported through the UI contract.
  Future<String?> readSecret(SecretKind kind) => _readKey(_secretKey(kind));

  Future<String?> _readKey(String key) async {
    try {
      return await _secrets.read(key: key);
    } catch (_) {
      throw const EmbyViewFailure('无法读取钥匙串，请检查系统授权。', retryable: true);
    }
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => Set.unmodifiable({
    for (final kind in SecretKind.values)
      if ((kind != SecretKind.openAi || parseTranslationBaseUrl(_current.translationBaseUrl) != null) &&
          (await readSecret(kind))?.trim().isNotEmpty == true) kind,
  });

  @override
  Future<void> setSecret(SecretKind kind, String? value) async {
    final key = _secretKey(kind);
    try {
      if (value == null || value.trim().isEmpty) {
        await _secrets.delete(key: key);
      } else {
        await _secrets.write(key: key, value: value.trim());
      }
    } catch (_) {
      throw const EmbyViewFailure('无法保存钥匙串，请检查系统授权。', retryable: true);
    }
  }

  Map<String, Object?> _encode(LocalPreferences p) => {
    'mediaFolderIdentity': _localIdentity,
    if (_smbConfig case final config?) 'smbMediaFolder': {
      'host': config.host, 'port': config.port, 'share': config.share,
      'directory': config.directory, 'embyRoot': config.embyRoot, 'identity': _smbIdentity,
    },
    'theme': p.theme.name,
    'glassBlur': p.glassBlur,
    'glassBlurUserSet': _glassBlurUserSet,
    'uiSize': p.uiSize?.name,
    'seriesSort': p.seriesSort.name,
    'chooseUser': p.chooseUserOnStartup,
    'onboardingDismissed': p.onboardingDismissed,
    'gamepadGuideSeen': p.gamepadGuideSeen,
    'autoSwitchServerAddress': p.autoSwitchServerAddress,
    'serverAddresses': {
      for (final entry in p.serverAddresses.entries)
        entry.key: entry.value.map(_serverAddressJson).toList(),
    },
    'serverAliases': p.serverAliases,
    'backgroundVideo': p.backgroundVideo,
    'backgroundDelay': p.backgroundVideoDelay.inMilliseconds,
    'trailerDelay': p.detailTrailerDelay?.inSeconds,
    'themeMusic': p.themeMusic,
    'themeVolume': p.themeVolume,
    'browseBgmMode': p.browseBgmMode.name,
    'browseBgmPreset': p.browseBgmPreset.name,
    'browseBgmCustomPath': p.browseBgmCustomPath,
    'browseBgmCustomName': p.browseBgmCustomName,
    'quickLook': p.quickLook,
    'hideOverview': p.hideUnwatchedOverview,
    'preResolve115': p.preResolve115,
    'readAheadBytes': p.readAheadBytes,
    'downloadSpeedDisplay': p.downloadSpeedDisplay.name,
    'videoZoomMode': p.videoZoomMode.name,
    'autoPlayNext': p.autoPlayNext,
    'autoSkipIntro': p.autoSkipIntro,
    'frameRateMode': p.frameRateMode.name,
    'screensaverEnabled': p.screensaverEnabled,
    'screensaverDelay': p.screensaverDelay.inMicroseconds,
    'defaultVersionRule': p.defaultVersionRule.name,
    'warnHighBitrateOnExternalNetwork': p.warnHighBitrateOnExternalNetwork,
    'mobileNetworkPlaybackPolicy': p.mobileNetworkPlaybackPolicy.name,
    'phoneTabBarMode': p.phoneTabBarMode.name,
    'anime4kAnime': p.anime4kForAnime,
    'anime4kOther': p.anime4kForOther,
    'audioLanguages': p.audioLanguages,
    'subtitleLanguages': p.subtitleLanguages,
    'subtitleAutoMode': p.subtitleAutoMode.name,
    'subtitleSources': p.subtitleSources.map((s) => s.name).toList(),
    'translationBaseUrl': p.translationBaseUrl,
    'translationModel': p.translationModel,
    'budget': p.monthlyBudgetMicros,
    'learningAutoSaveWord': p.learningAutoSaveWord,
    'learningFocusTags': [for (final t in p.learningFocusTags) t.name],
    'shortcuts': p.shortcuts.toJson(),
    'zones': p.zones.map(_zoneJson).toList(),
  };
  LocalPreferences _decode(
    Map stored, {
    MediaFolderStatus mediaFolder = const MediaFolderStatus(
      state: MediaFolderState.unconfigured,
    ),
  }) {
    final d = LocalPreferences(zones: _defaults, glassBlur: _defaultGlassBlur);
    final p = {..._encode(d), ...stored};
    return LocalPreferences(
      theme: _enum(ThemeMode.values, p['theme'], d.theme),
      glassBlur: _glassBlurUserSet && p['glassBlur'] is bool ? p['glassBlur'] as bool : d.glassBlur,
      uiSize: _nullableEnum(UiSizePreference.values, p['uiSize']),
      seriesSort: _enum(ShelfSort.values, p['seriesSort'], d.seriesSort),
      chooseUserOnStartup: p['chooseUser'] as bool,
      onboardingDismissed: p['onboardingDismissed'] is bool
          ? p['onboardingDismissed'] as bool
          : d.onboardingDismissed,
      gamepadGuideSeen: p['gamepadGuideSeen'] is bool
          ? p['gamepadGuideSeen'] as bool
          : d.gamepadGuideSeen,
      autoSwitchServerAddress: p['autoSwitchServerAddress'] is bool
          ? p['autoSwitchServerAddress'] as bool
          : d.autoSwitchServerAddress,
      serverAddresses: _decodeServerAddresses(p['serverAddresses']),
      serverAliases: _decodeServerAliases(p['serverAliases']),
      backgroundVideo: p['backgroundVideo'] as bool,
      backgroundVideoDelay: Duration(
        milliseconds: (p['backgroundDelay'] as int).clamp(0, 60000),
      ),
      detailTrailerDelay: [8, 12, 20].contains(p['trailerDelay'])
          ? Duration(seconds: p['trailerDelay'] as int)
          : null,
      themeMusic: p['themeMusic'] as bool,
      themeVolume: (p['themeVolume'] as num).toDouble().clamp(0, 1),
      browseBgmMode: _enum(
        BrowseBgmMode.values,
        p['browseBgmMode'],
        d.browseBgmMode,
      ),
      browseBgmPreset: _enum(
        BrowseBgmPreset.values,
        p['browseBgmPreset'],
        d.browseBgmPreset,
      ),
      browseBgmCustomPath: (p['browseBgmCustomPath'] as String?)?.trim().isNotEmpty == true
          ? (p['browseBgmCustomPath'] as String).trim()
          : null,
      browseBgmCustomName: (p['browseBgmCustomName'] as String?)?.trim().isNotEmpty == true
          ? (p['browseBgmCustomName'] as String).trim()
          : null,
      quickLook: p['quickLook'] as bool,
      hideUnwatchedOverview: p['hideOverview'] as bool,
      preResolve115: p['preResolve115'] as bool,
      readAheadBytes: (p['readAheadBytes'] as int).clamp(0, 1024 * 1024 * 1024),
      // Missing/unknown values use the current default; stored modes are preserved.
      downloadSpeedDisplay: _enum(
        DownloadSpeedDisplayMode.values,
        // 'always' (up to build 30000248) showed it over the bare picture.
        p['downloadSpeedDisplay'] == 'always'
            ? DownloadSpeedDisplayMode.withControls.name
            : p['downloadSpeedDisplay'],
        d.downloadSpeedDisplay,
      ),
      videoZoomMode: _enum(VideoZoomMode.values, p['videoZoomMode'], d.videoZoomMode),
      autoPlayNext: p['autoPlayNext'] as bool,
      autoSkipIntro: p['autoSkipIntro'] is bool
          ? p['autoSkipIntro'] as bool
          : d.autoSkipIntro,
      frameRateMode: _enum(FrameRateMode.values, p['frameRateMode'], d.frameRateMode),
      screensaverEnabled: p['screensaverEnabled'] is bool
          ? p['screensaverEnabled'] as bool
          : d.screensaverEnabled,
      screensaverDelay: p['screensaverDelay'] is int && (p['screensaverDelay'] as int) > 0
          ? Duration(microseconds: p['screensaverDelay'] as int)
          : d.screensaverDelay,
      defaultVersionRule: _enum(
        DefaultVersionRule.values,
        p['defaultVersionRule'],
        d.defaultVersionRule,
      ),
      warnHighBitrateOnExternalNetwork:
          p['warnHighBitrateOnExternalNetwork'] is bool
          ? p['warnHighBitrateOnExternalNetwork'] as bool
          : d.warnHighBitrateOnExternalNetwork,
      mobileNetworkPlaybackPolicy: _enum(
        MobileNetworkPlaybackPolicy.values,
        p['mobileNetworkPlaybackPolicy'],
        d.mobileNetworkPlaybackPolicy,
      ),
      phoneTabBarMode: _enum(
        PhoneTabBarMode.values,
        p['phoneTabBarMode'],
        d.phoneTabBarMode,
      ),
      anime4kForAnime: p['anime4kAnime'] as bool,
      anime4kForOther: p['anime4kOther'] as bool,
      audioLanguages: _decodeLanguages(
        stored.containsKey('audioLanguages') ? stored['audioLanguages'] : d.audioLanguages,
        d.audioLanguages,
      ),
      subtitleLanguages: _decodeLanguages(
        stored.containsKey('subtitleLanguages') ? stored['subtitleLanguages'] : d.subtitleLanguages,
        d.subtitleLanguages,
      ),
      subtitleAutoMode: stored.containsKey('subtitleAutoMode')
          ? _enum(SubtitleAutoMode.values, stored['subtitleAutoMode'], d.subtitleAutoMode)
          : stored['autoChinese'] is bool
          ? ((stored['autoChinese'] as bool) ? SubtitleAutoMode.always : SubtitleAutoMode.off)
          : d.subtitleAutoMode,
      subtitleSources: Set.unmodifiable(
        SubtitleSource.values.where(
          (s) => (p['subtitleSources'] as List).contains(s.name),
        ),
      ),
      translationBaseUrl: (p['translationBaseUrl'] as String?)?.trim() ?? d.translationBaseUrl,
      translationModel: (p['translationModel'] as String?)?.trim() ?? d.translationModel,
      monthlyBudgetMicros: (p['budget'] as int).clamp(0, 1000000000000),
      learningAutoSaveWord: p['learningAutoSaveWord'] is bool
          ? p['learningAutoSaveWord'] as bool
          : d.learningAutoSaveWord,
      learningFocusTags: p['learningFocusTags'] is List
          ? Set.unmodifiable({
              for (final raw in p['learningFocusTags'] as List)
                ?ExamTag.fromName(raw.toString()),
            })
          : d.learningFocusTags,
      shortcuts: ShortcutBindings.fromJson(p['shortcuts']),
      mediaFolder: mediaFolder,
      zones: List.unmodifiable(
        (p['zones'] as List).map((z) => _zone(z as Map)),
      ),
    );
  }

  Map<String, Object?> _zoneJson(ZonePreference z) => {
    'id': z.id,
    'name': z.name,
    'icon': z.iconKey,
    'color': z.colorSlot,
    'custom': z.custom,
    'rule': switch (z.rule) {
      LibraryZoneRule r => ['library', r.libraryId],
      GenreZoneRule r => ['genre', r.genreId],
      TechnologyZoneRule r => ['technology', r.technology.name],
    },
  };
  ZonePreference _zone(Map z) {
    final r = z['rule'] as List;
    final rule = switch (r[0]) {
      'library' => ZoneRule.library(r[1] as String),
      'genre' => ZoneRule.genre(r[1] as String),
      'technology' => ZoneRule.technology(
        TechFilter.values.byName(r[1] as String),
      ),
      _ => throw const FormatException('Unknown zone rule'),
    };
    return ZonePreference(
      id: z['id'] as String,
      name: z['name'] as String,
      iconKey: z['icon'] as String,
      colorSlot: z['color'] as int,
      rule: rule,
      custom: z['custom'] as bool,
    );
  }

  Map<String, Object?> _serverAddressJson(ServerAddressEntry a) => {
    'id': a.id,
    'url': a.url,
    'label': a.label,
    'subtitle': a.subtitle,
  };

  Map<String, List<ServerAddressEntry>> _decodeServerAddresses(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, List<ServerAddressEntry>>{};
    for (final entry in raw.entries) {
      final serverId = entry.key;
      final list = entry.value;
      if (serverId is! String || serverId.isEmpty || list is! List) continue;
      final parsed = <ServerAddressEntry>[];
      for (final item in list) {
        if (item is! Map) continue;
        final id = item['id'];
        final url = item['url'];
        if (id is! String || id.isEmpty || url is! String || url.isEmpty) {
          continue;
        }
        parsed.add(
          ServerAddressEntry(
            id: id,
            url: url,
            label: item['label'] as String? ?? '',
            subtitle: item['subtitle'] as String? ?? '',
          ),
        );
      }
      if (parsed.isNotEmpty) {
        out[serverId] = List.unmodifiable(parsed);
      }
    }
    return Map.unmodifiable(out);
  }

  Map<String, String> _decodeServerAliases(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final k = entry.key;
      final v = entry.value;
      if (k is String && k.trim().isNotEmpty && v is String && v.trim().isNotEmpty) {
        out[k.trim()] = v.trim();
      }
    }
    return Map.unmodifiable(out);
  }

  List<String> _decodeLanguages(Object? raw, List<String> fallback) {
    if (raw is! List) return fallback;
    final seen = <String>{};
    final out = <String>[];
    for (final item in raw) {
      if (item is! String) continue;
      final normalized = normalizePreferenceLanguageCode(item);
      if (normalized == null || !seen.add(normalized)) continue;
      out.add(normalized);
    }
    return List.unmodifiable(out);
  }

  T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;

  T? _nullableEnum<T extends Enum>(List<T> values, Object? name) =>
      name is String ? values.where((v) => v.name == name).firstOrNull : null;

  Future<void> close() async {
    await _write;
    await invalidateMediaDirectory();
    await _changes.close();
  }
}
