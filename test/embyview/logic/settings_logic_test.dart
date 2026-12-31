import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/learning.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/shortcuts.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/data/build_info.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';

const tile = ZoneTile(
  id: 'library',
  name: '片库',
  iconKey: 'film',
  colorSlot: 0,
  total: 12,
  unit: '部',
);
const builtin = ZonePreference(
  id: 'library',
  name: '片库',
  iconKey: 'film',
  colorSlot: 0,
  rule: ZoneRule.library('library'),
  custom: false,
);

class Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences();
  final stream = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  Stream<LocalPreferences> get changes => stream.stream;
  bool fail = false;
  int writes = 0;
  Completer<void>? gate;
  final keys = <String, String>{};
  final keyReads = <Completer<Set<SecretKind>>>[];
  bool holdKeys = false;
  String? authorizedRoot;
  SmbMediaFolderConfig? smb;
  String? user, password;
  String secretKey(SecretKind k) => k == SecretKind.openAi
      ? '${k.name}:${parseTranslationBaseUrl(current.translationBaseUrl)?.origin}'
      : k.name;

  @override
  Future<void> update(LocalPreferences value) async {
    await gate?.future;
    if (fail) throw const EmbyViewFailure('无法保存本机设置，请重试。');
    current = value;
    writes++;
    stream.add(value);
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async {
    if (holdKeys) {
      final c = Completer<Set<SecretKind>>();
      keyReads.add(c);
      return c.future;
    }
    return {
      for (final k in SecretKind.values)
        if (keys.containsKey(secretKey(k))) k,
    };
  }

  @override
  Future<void> setSecret(SecretKind k, String? value) async {
    if (value == null) {
      keys.remove(secretKey(k));
    } else {
      keys[secretKey(k)] = value;
    }
  }

  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async {
    authorizedRoot = embyRoot;
    await update(
      current.copyWith(
        mediaFolder: MediaFolderStatus(
          embyRoot: embyRoot,
          state: MediaFolderState.authorized,
          writable: true,
        ),
      ),
    );
    return true;
  }

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => current.mediaFolder;
  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(
    SmbMediaFolderConfig config, {
    required String username,
    required String password,
  }) async {
    smb = config;
    user = username;
    this.password = password;
    await update(
      current.copyWith(
        mediaFolder: MediaFolderStatus(
          kind: MediaFolderKind.smb,
          state: MediaFolderState.authorized,
          smb: config,
          credentialsConfigured: true,
          writable: true,
        ),
      ),
    );
    return current.mediaFolder;
  }

  @override
  Future<void> clearSmbMediaFolder() => update(
    current.copyWith(
      mediaFolder: const MediaFolderStatus(
        state: MediaFolderState.unconfigured,
      ),
    ),
  );
  List<ZonePreference> get zones =>
      current.zones.isEmpty ? [builtin] : current.zones;
  @override
  Future<void> saveZone(ZonePreference z) => update(
    current.copyWith(
      zones: [
        for (final existing in zones)
          if (existing.id == z.id) z else existing,
        if (!zones.any((e) => e.id == z.id)) z,
      ],
    ),
  );
  @override
  Future<void> removeCustomZone(String id) => update(
    current.copyWith(
      zones: zones.where((z) => z.id != id || !z.custom).toList(),
    ),
  );
  @override
  Future<void> reorderZones(List<String> ids) => update(
    current.copyWith(
      zones: [for (final id in ids) zones.firstWhere((z) => z.id == id)],
    ),
  );
  @override
  Future<void> resetZones() => update(current.copyWith(zones: [builtin]));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Accounts implements EmbyViewAccounts {
  @override
  AccountSnapshot snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(
      id: 'profile',
      displayName: '用户',
      serverId: 'server',
    ),
    serverAddress: 'http://example.test',
  );
  final stream = StreamController<AccountSnapshot>.broadcast();
  @override
  Stream<AccountSnapshot> get changes => stream.stream;
  ServerAddressEntry? entry;
  int retries = 0;
  @override
  Future<void> addServerAddress(ServerAddressEntry entry) async =>
      this.entry = entry;
  @override
  Future<void> retryConnection() async {
    retries++;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Data implements EmbyViewData {
  int zoneLoads = 0;
  @override
  Future<List<ZoneTile>> zones() async {
    zoneLoads++;
    return [tile];
  }

  @override
  Future<ZoneFacets> customZoneFacets() async => const ZoneFacets(
    genres: [FacetOption(value: 'classic', label: '经典')],
  );
  HomeData homeData = const HomeData(
    continueWatching: [
      ResumeCard(
        card: MediaCard(id: 'card', title: '影片', kind: MediaKind.movie),
        target: PlayTarget(itemId: 'episode'),
        position: Duration.zero,
      ),
    ],
  );
  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => homeData;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Subs implements EmbyViewSubtitles {
  final stream = StreamController<List<SeasonJob>>.broadcast();
  @override
  Stream<List<SeasonJob>> get jobs => stream.stream;
  int usageLoads = 0;
  String? verified, cancelled;
  Completer<MediaDirectoryVerification>? verificationGate;
  Completer<void>? verificationStarted;
  bool verificationFails = false;
  @override
  Future<AiUsage> usage() async {
    usageLoads++;
    return const AiUsage(month: '2026-12');
  }

  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(
    String itemId, {
    String? mediaSourceId,
  }) async {
    verified = itemId;
    verificationStarted?.complete();
    if (verificationFails) throw const EmbyViewFailure('验证失败');
    if (verificationGate != null) return verificationGate!.future;
    return const MediaDirectoryVerification(readable: true, writable: true);
  }

  @override
  Future<void> cancelJob(String id, {String? episodeId}) async =>
      cancelled = id;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Learning implements EmbyViewLearning {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class SyncLearning extends Learning implements VocabSyncCapability {
  final statuses = StreamController<VocabSyncStatus>.broadcast(sync: true);
  @override
  VocabSyncStatus currentSyncStatus = const VocabSyncStatus(
    VocabSyncState.localOnly,
  );
  @override
  Stream<VocabSyncStatus> get syncStatus => statuses.stream;

  void publish(VocabSyncStatus status) {
    currentSyncStatus = status;
    statuses.add(status);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Prefs prefs;
  late Accounts accounts;
  late Data data;
  late Subs subs;
  late Directory temp;
  late SettingsLogic logic;

  EmbyViewServices services({EmbyViewLearning? learning}) => EmbyViewServices(
    preferences: prefs,
    accounts: accounts,
    data: data,
    subtitles: subs,
    learning: learning,
  );
  EvDiagnosticsExporter exporter() => EvDiagnosticsExporter(
    logDirectoriesLoader: () async => [temp],
    recentInMemoryEntriesLoader: () => [],
  );

  setUp(() async {
    prefs = Prefs();
    accounts = Accounts();
    data = Data();
    subs = Subs();
    temp = await Directory.current.createTemp('settings-test-');
    logic = SettingsLogic(
      services: services(),
      diagnosticsExporter: exporter(),
      buildInfo: const EvBuildInfo(version: '2.3.4', commit: 'abcdef123456'),
      importBgm: () async => (path: '/fake/music.m4a', name: '音乐'),
      clearBgm: (_) async {},
    );
    addTearDown(() async {
      logic.dispose();
      await prefs.stream.close();
      await accounts.stream.close();
      await subs.stream.close();
      await temp.delete(recursive: true);
    });
  });

  test('W7.7 auto skip intro preference uses queued settings writes', () async {
    expect(logic.state.prefs.autoSkipIntro, isFalse);
    expect(await logic.setAutoSkipIntro(true), isTrue);
    expect(logic.state.prefs.autoSkipIntro, isTrue);
    expect(prefs.current.autoSkipIntro, isTrue);
    prefs.fail = true;
    expect(await logic.setAutoSkipIntro(false), isFalse);
    expect(logic.state.prefs.autoSkipIntro, isTrue);
    prefs.fail = false;
    expect(await logic.setAutoSkipIntro(false), isTrue);
    expect(logic.state.prefs.autoSkipIntro, isFalse);
    expect(prefs.current.autoSkipIntro, isFalse);
    expect(prefs.current.autoPlayNext, isTrue);
  });

  test(
    'C4.4.1 all ordinary Mac preference writes persist immediately',
    () async {
      await logic.load();
      final old = logic.state;
      await logic.update(
        (p) => p.copyWith(
          theme: ThemeMode.paper,

          seriesSort: ShelfSort.title,
          chooseUserOnStartup: false,
          autoSwitchServerAddress: false,
          screensaverEnabled: false,
          screensaverDelay: const Duration(minutes: 3),
          backgroundVideo: false,
          backgroundVideoDelay: const Duration(seconds: 1),
          detailTrailerDelay: null,
          themeMusic: false,
          themeVolume: 0.2,
          browseBgmMode: BrowseBgmMode.preset,
          browseBgmPreset: BrowseBgmPreset.warmPaper,
          quickLook: false,
          hideUnwatchedOverview: false,
          preResolve115: false,
          readAheadBytes: 64 * 1024 * 1024,
          downloadSpeedDisplay: DownloadSpeedDisplayMode.withControls,
          autoPlayNext: false,
          frameRateMode: FrameRateMode.auto,
          defaultVersionRule: DefaultVersionRule.smallestSize,
          warnHighBitrateOnExternalNetwork: false,
          anime4kForAnime: false,
          anime4kForOther: true,
          audioLanguages: ['ja', 'en'],
          subtitleLanguages: ['en', 'zh'],
          subtitleAutoMode: SubtitleAutoMode.foreignOnly,
          subtitleSources: {SubtitleSource.xunlei},
          learningAutoSaveWord: false,
          learningFocusTags: {ExamTag.cet6},
        ),
      );
      final saved = prefs.current;
      expect(prefs.writes, 1);
      expect(saved.theme, ThemeMode.paper);

      expect(saved.seriesSort, ShelfSort.title);
      expect(saved.chooseUserOnStartup, false);
      expect(saved.autoSwitchServerAddress, false);
      expect(saved.screensaverEnabled, false);
      expect(saved.screensaverDelay, const Duration(minutes: 3));
      expect(saved.backgroundVideo, false);
      expect(saved.backgroundVideoDelay, const Duration(seconds: 1));
      expect(saved.detailTrailerDelay, isNull);
      expect(saved.themeMusic, false);
      expect(saved.themeVolume, 0.2);
      expect(saved.browseBgmMode, BrowseBgmMode.preset);
      expect(saved.browseBgmPreset, BrowseBgmPreset.warmPaper);
      expect(saved.quickLook, false);
      expect(saved.hideUnwatchedOverview, false);
      expect(saved.preResolve115, false);
      expect(saved.readAheadBytes, 64 * 1024 * 1024);
      expect(saved.downloadSpeedDisplay, DownloadSpeedDisplayMode.withControls);
      expect(saved.autoPlayNext, false);
      expect(saved.frameRateMode, FrameRateMode.auto);
      expect(saved.defaultVersionRule, DefaultVersionRule.smallestSize);
      expect(saved.warnHighBitrateOnExternalNetwork, false);
      expect(saved.anime4kForAnime, false);
      expect(saved.anime4kForOther, true);
      expect(saved.audioLanguages, ['ja', 'en']);
      expect(saved.subtitleLanguages, ['en', 'zh']);
      expect(saved.subtitleAutoMode, SubtitleAutoMode.foreignOnly);
      expect(saved.subtitleSources, {SubtitleSource.xunlei});
      expect(saved.learningAutoSaveWord, false);
      expect(saved.learningFocusTags, {ExamTag.cet6});
      expect(logic.state.prefs.theme, saved.theme);
      expect(old.prefs.theme, ThemeMode.cinema);
      expect(
        () => logic.state.prefs.audioLanguages.add('zh'),
        throwsUnsupportedError,
      );
      await logic.setLanguages([], subtitles: true);
      expect(prefs.current.subtitleLanguages, ['en', 'zh']);
      await logic.setLanguages([], subtitles: false);
      expect(prefs.current.audioLanguages, isEmpty);
      await logic.importBrowseBgm();
      expect(prefs.current.browseBgmPreset, BrowseBgmPreset.custom);
      expect(prefs.current.browseBgmCustomName, '音乐');
      await logic.clearBrowseBgm();
      expect(prefs.current.browseBgmPreset, BrowseBgmPreset.cinemaNight);
      expect(prefs.current.browseBgmCustomPath, isNull);
    },
  );

  test(
    'C4.4.1 concurrent patches do not clobber; failure preserves saved state',
    () async {
      prefs.gate = Completer<void>();
      final a = logic.update((p) => p.copyWith(theme: ThemeMode.paper));
      final b = logic.update((p) => p.copyWith(autoPlayNext: false));
      prefs.gate!.complete();
      await Future.wait([a, b]);
      expect(prefs.current.theme, ThemeMode.paper);
      expect(prefs.current.autoPlayNext, false);
      prefs.fail = true;
      await logic.update((p) => p.copyWith(theme: ThemeMode.cinema));
      expect(logic.state.prefs.theme, ThemeMode.paper);
      expect(logic.state.error, '无法保存本机设置，请重试。');
    },
  );

  test(
    'C4.4.1 alias, address validation, TV retry and AI job/budget',
    () async {
      expect(await logic.saveServerAlias(' 家 '), isTrue);
      expect(prefs.current.serverAliases, {'server': '家'});
      expect(await logic.saveServerAlias(''), isTrue);
      expect(prefs.current.serverAliases, isEmpty);
      expect(await logic.saveAddress(url: 'example.test:8096/'), isTrue);
      expect(accounts.entry!.url, 'http://example.test:8096');
      expect(await logic.saveAddress(url: 'bad address'), isFalse);
      expect(logic.state.error, contains('有效的服务器地址'));
      await logic.retryConnection();
      expect(accounts.retries, 1);
      expect(await logic.saveBudget(r'$12.50'), isTrue);
      expect(prefs.current.monthlyBudgetMicros, 12500000);
      expect(subs.usageLoads, greaterThan(0));
      expect(await logic.saveBudget('NaN'), isFalse);
      expect(logic.state.error, '请输入有效的美元金额');
      expect(prefs.current.monthlyBudgetMicros, 12500000);
      await logic.cancelJob('job');
      expect(subs.cancelled, 'job');
    },
  );

  test('C4.4.2 origin-bound secret status and invalid input', () async {
    await logic.refreshSecrets();
    expect(logic.state.hasMissingSecrets, true);
    final oldOrigin = logic.state.translationOrigin;
    await logic.saveSecret(
      SecretKind.openAi,
      ' fake-key ',
      editingOrigin: oldOrigin,
    );
    expect(logic.state.configuredSecrets, contains(SecretKind.openAi));
    expect(await logic.saveTranslation('invalid', 'model'), isFalse);
    expect(logic.state.error, '请输入有效的翻译服务地址');
    expect(await logic.saveTranslation('https://example.test/v1', ''), isFalse);
    expect(logic.state.error, '请输入翻译模型名称');
    expect(
      await logic.saveTranslation(' https://example.test/v1 ', ' model '),
      isTrue,
    );
    expect(logic.state.prefs.translationModel, 'model');
    expect(logic.state.configuredSecrets, isNot(contains(SecretKind.openAi)));
    await logic.saveSecret(
      SecretKind.openAi,
      'stale',
      editingOrigin: oldOrigin,
    );
    expect(logic.state.error, contains('地址已更改'));
    expect(prefs.keys.values, ['fake-key']);
    final origin = logic.state.translationOrigin;
    await logic.saveSecret(SecretKind.openAi, 'new', editingOrigin: origin);
    expect(logic.state.configuredSecrets, contains(SecretKind.openAi));
    await logic.saveSecret(SecretKind.openAi, null, editingOrigin: origin);
    expect(logic.state.configuredSecrets, isNot(contains(SecretKind.openAi)));
    await logic.saveSecret(SecretKind.assrt, 'fake');
    await logic.saveSecret(SecretKind.openSubtitles, 'fake');
    expect(logic.state.hasMissingSecrets, false);
  });

  test('C4.4.2 stale secret result is discarded', () async {
    prefs.holdKeys = true;
    final first = logic.refreshSecrets();
    final second = logic.refreshSecrets();
    prefs.keyReads[1].complete({SecretKind.assrt});
    await second;
    prefs.keyReads[0].complete({SecretKind.openAi});
    await first;
    expect(logic.state.configuredSecrets, {SecretKind.assrt});
  });

  test(
    'C4.4.2 local authorization, SMB configuration, verify and clear',
    () async {
      await logic.authorizeMediaFolder(' /fake ');
      expect(prefs.authorizedRoot, '/fake');
      expect(logic.state.mediaStatus.state, MediaFolderState.authorized);
      await logic.configureSmb(
        host: '',
        share: '',
        embyRoot: '',
        username: '',
        password: '',
      );
      expect(logic.state.error, contains('请填写 NAS'));
      await logic.configureSmb(
        host: 'smb://example.test:1445',
        share: ' share ',
        embyRoot: ' /fake ',
        directory: ' dir ',
        username: ' user ',
        password: 'fake',
      );
      expect(prefs.smb!.host, 'example.test');
      expect(prefs.smb!.port, 1445);
      expect(prefs.smb!.share, 'share');
      expect(prefs.smb!.directory, 'dir');
      expect(prefs.user, 'user');
      expect(prefs.password, 'fake');
      expect(logic.state.mediaStatus.kind, MediaFolderKind.smb);
      expect(logic.state.mediaStatus.credentialsConfigured, true);
      await logic.verifyMediaFolder();
      expect(subs.verified, 'episode');
      expect(logic.state.verifiedItemTitle, '影片');
      expect(logic.state.verification!.writable, true);
      expect(await logic.configureSmb(
        host: 'other.test',
        share: 'new-share',
        embyRoot: '/new-root',
      ), isTrue);
      expect(prefs.user, '');
      expect(prefs.password, '');
      expect(prefs.smb!.host, 'other.test');
      expect(logic.state.verification, isNull);
      await logic.verifyMediaFolder(itemId: 'explicit');
      expect(subs.verified, 'explicit');
      await logic.clearSmb();
      expect(logic.state.mediaStatus.state, MediaFolderState.unconfigured);
      expect(logic.state.verification, isNull);
    },
  );

  test('editor writes return an independent result, including save failure and retry', () async {
    await logic.load();
    final baseline = prefs.current;
    prefs.fail = true;
    expect(
      await logic.saveTranslation('https://example.test/v1', 'model'),
      isFalse,
    );
    expect(logic.state.error, '无法保存本机设置，请重试。');
    expect(logic.state.prefs.translationBaseUrl, baseline.translationBaseUrl);
    expect(await logic.saveServerAlias('alias'), isFalse);
    expect(logic.state.prefs.serverAliases, isEmpty);
    expect(
      await logic.saveZone(
        name: 'new',
        iconKey: 'star',
        colorSlot: 1,
        rule: const ZoneRule.genre('classic'),
      ),
      isFalse,
    );
    expect(logic.state.displayedZones.map((z) => z.id), [builtin.id]);
    prefs.fail = false;
    expect(
      await logic.saveZone(
        name: 'new',
        iconKey: 'star',
        colorSlot: 1,
        rule: const ZoneRule.genre('classic'),
      ),
      isTrue,
    );
    final zone = logic.state.displayedZones.last;
    prefs.fail = true;
    expect(
      await logic.saveZone(
        initial: zone,
        name: 'changed',
        iconKey: 'star',
        colorSlot: 1,
        rule: const ZoneRule.genre('classic'),
      ),
      isFalse,
    );
    expect(logic.state.displayedZones.last.name, 'new');
    prefs.fail = false;
    // A valid queued write must not inherit the invalid operation's result.
    final failed = logic.saveTranslation('invalid', 'model');
    final saved = logic.saveServerAlias('alias');
    expect(await failed, isFalse);
    expect(await saved, isTrue);
    expect(logic.state.error, isNull);
    expect(logic.state.prefs.serverAliases, {'server': 'alias'});
    expect(
      await logic.saveTranslation('https://example.test/v1', 'model'),
      isTrue,
    );
    expect(
      await logic.saveSecret(
        SecretKind.openAi,
        ' ',
        editingOrigin: logic.state.translationOrigin,
      ),
      isFalse,
    );
    expect(logic.state.error, '请输入密钥。');
    expect(
      await logic.saveSecret(
        SecretKind.openAi,
        'fake',
        editingOrigin: logic.state.translationOrigin,
      ),
      isTrue,
    );
  });

  test(
    'C4.4.2 changed folder clears past success but unrelated prefs do not',
    () async {
      await logic.authorizeMediaFolder('/fake-a');
      await logic.verifyMediaFolder();
      expect(logic.state.verification!.writable, isTrue);
      expect(logic.state.verifiedItemTitle, '影片');
      await prefs.update(prefs.current.copyWith(theme: ThemeMode.paper));
      expect(logic.state.verification!.writable, isTrue);
      // New instance with identical status is a status refresh, not a directory change.
      await prefs.update(
        prefs.current.copyWith(
          mediaFolder: const MediaFolderStatus(
            state: MediaFolderState.authorized,
            embyRoot: '/fake-a',
            writable: true,
          ),
        ),
      );
      expect(logic.state.verification!.writable, isTrue);
      await prefs.update(
        prefs.current.copyWith(
          mediaFolder: const MediaFolderStatus(
            state: MediaFolderState.authorized,
            embyRoot: '/fake-b',
            writable: true,
          ),
        ),
      );
      expect(logic.state.verification, isNull);
      expect(logic.state.verifiedItemTitle, isNull);
    },
  );

  test('C4.4.2 in-flight verification from a changed folder is discarded even after A-B-A', () async {
    await logic.authorizeMediaFolder('/fake-a');
    await logic.verifyMediaFolder();
    final original = prefs.current.mediaFolder;
    subs.verificationGate = Completer<MediaDirectoryVerification>();
    subs.verificationStarted = Completer<void>();
    final pending = logic.verifyMediaFolder();
    expect(logic.state.verification, isNull);
    expect(logic.state.verifiedItemTitle, isNull);
    await subs.verificationStarted!.future;
    await prefs.update(
      prefs.current.copyWith(
        mediaFolder: const MediaFolderStatus(
          state: MediaFolderState.authorized,
          embyRoot: '/fake-b',
          writable: true,
        ),
      ),
    );
    await prefs.update(prefs.current.copyWith(mediaFolder: original));
    subs.verificationGate!.complete(
      const MediaDirectoryVerification(readable: true, writable: true),
    );
    await pending;
    expect(logic.state.verification, isNull);
    expect(logic.state.verifiedItemTitle, isNull);
    expect(logic.state.error, isNull);
  });

  test('C4.4.2 in-flight SMB verification ignores stale success or failure after a path change', () async {
    const oldConfig = SmbMediaFolderConfig(
      host: 'example.test',
      share: 'share',
      embyRoot: '/fake',
      directory: 'old',
    );
    const newConfig = SmbMediaFolderConfig(
      host: 'example.test',
      share: 'share',
      embyRoot: '/fake',
      directory: 'new',
    );
    MediaFolderStatus status(SmbMediaFolderConfig config) => MediaFolderStatus(
      kind: MediaFolderKind.smb,
      state: MediaFolderState.authorized,
      embyRoot: config.embyRoot,
      smb: config,
      credentialsConfigured: true,
      writable: true,
    );
    for (final fail in [false, true]) {
      await prefs.update(
        prefs.current.copyWith(mediaFolder: status(oldConfig)),
      );
      subs.verificationGate = Completer<MediaDirectoryVerification>();
      subs.verificationStarted = Completer<void>();
      final pending = logic.verifyMediaFolder(itemId: 'explicit');
      await subs.verificationStarted!.future;
      await prefs.update(
        prefs.current.copyWith(mediaFolder: status(newConfig)),
      );
      if (fail) {
        subs.verificationGate!.completeError(const EmbyViewFailure('旧目录失败'));
      } else {
        subs.verificationGate!.complete(
          const MediaDirectoryVerification(readable: true, writable: true),
        );
      }
      await pending;
      expect(logic.state.mediaStatus.smb!.directory, 'new');
      expect(logic.state.verification, isNull);
      expect(logic.state.verifiedItemTitle, isNull);
      expect(logic.state.error, isNull);
    }
  });

  test('目录验证优先用电影，没有电影才退到别的条目', () async {
    const show = HomeShelf(
      id: 'tv',
      title: '剧集',
      items: [MediaCard(id: 'show', title: '某剧', kind: MediaKind.series)],
    );
    const zones = [
      ZoneTile(
        id: 'tv',
        name: '剧集',
        iconKey: 'nav_tv',
        colorSlot: 0,
        total: 1,
        unit: '部剧',
        kind: ZoneKind.series,
      ),
    ];
    data.homeData = const HomeData(
      zones: zones,
      series: show,
      recentMovies: HomeShelf(
        id: 'movie',
        title: '电影',
        items: [MediaCard(id: 'film', title: '某片', kind: MediaKind.movie)],
      ),
    );
    await logic.authorizeMediaFolder('/fake');
    await logic.verifyMediaFolder();
    expect(subs.verified, 'film');
    expect(logic.state.verifiedItemTitle, '某片');

    data.homeData = const HomeData(zones: zones, series: show);
    await logic.verifyMediaFolder();
    expect(subs.verified, 'show');
  });

  test(
    'C4.4.2 verification retry failure never leaves a previous success',
    () async {
      await logic.authorizeMediaFolder('/fake');
      await logic.verifyMediaFolder();
      expect(logic.state.verification!.writable, isTrue);
      subs.verificationFails = true;
      await logic.verifyMediaFolder();
      expect(logic.state.error, '验证失败');
      expect(logic.state.verification, isNull);
      expect(logic.state.verifiedItemTitle, isNull);
      subs.verificationFails = false;
      await logic.verifyMediaFolder();
      expect(logic.state.verification!.writable, isTrue);
      subs.verificationGate = Completer<MediaDirectoryVerification>();
      final retry = logic.verifyMediaFolder();
      subs.verificationGate!.complete(
        const MediaDirectoryVerification(failure: EmbyViewFailure('无法读取目录')),
      );
      await retry;
      expect(logic.state.verification!.writable, isFalse);
      expect(logic.state.verification!.failure!.reason, '无法读取目录');
    },
  );

  test(
    'C4.4.3 default zones, facets, save/edit/move/delete/reset and failure',
    () async {
      await logic.load();
      expect(logic.state.displayedZones.single.custom, false);
      expect(logic.state.tilesById['library']!.total, 12);
      expect(
        await logic.saveZone(
          name: ' ',
          iconKey: 'star',
          colorSlot: 4,
          rule: const ZoneRule.genre('classic'),
        ),
        isTrue,
      );
      final z = logic.state.displayedZones.last;
      expect(z.name, '经典');
      expect(z.custom, true);
      expect(
        await logic.saveZone(
          initial: z,
          name: ' 改名 ',
          iconKey: 'star',
          colorSlot: 2,
          rule: const ZoneRule.technology(TechFilter.hdr),
        ),
        isTrue,
      );
      expect(logic.state.displayedZones.last.id, z.id);
      expect(logic.state.displayedZones.last.name, '改名');
      await logic.moveZone(1, -1);
      expect(logic.state.displayedZones.first.id, z.id);
      expect(await logic.removeZone(builtin), isFalse);
      expect(logic.state.displayedZones, hasLength(2));
      prefs.fail = true;
      expect(await logic.removeZone(z), isFalse);
      expect(logic.state.displayedZones, hasLength(2));
      expect(logic.state.error, isNotNull);
      prefs.fail = false;
      expect(await logic.removeZone(z), isTrue);
      expect(logic.state.displayedZones.single.id, 'library');
      await logic.resetZones();
      expect(logic.state.displayedZones.single.id, 'library');
      expect(data.zoneLoads, greaterThan(1));
    },
  );

  test(
    'C4.4.4 version, log size and real sanitized diagnostic export',
    () async {
      final file = File('${temp.path}/recent.log');
      await file.writeAsString('Authorization: Bearer fake-secret-token\n');
      await logic.refreshLogSize();
      expect(logic.state.recentLogBytes, greaterThan(0));
      expect(logic.state.buildInfo.formattedVersion, '版本 2.3.4（abcdef1）');
      final target = '${temp.path}/export.log';
      await logic.exportDiagnostics(destinationPath: target);
      expect(logic.state.diagnostics!.path, target);
      expect(logic.state.notice, contains('已导出脱敏日志'));
      final output = await File(target).readAsString();
      expect(output, contains('版本 2.3.4'));
      expect(output, isNot(contains('fake-secret-token')));
      await logic.exportDiagnostics(destinationPath: temp.path);
      expect(logic.state.error, '导出诊断日志失败，请重试。');
      expect(logic.state.exporting, false);
    },
  );

  test('C4.4.5 reads initial and live sync status via capability', () async {
    final learning = SyncLearning();
    addTearDown(learning.statuses.close);
    logic.dispose();
    logic = SettingsLogic(
      services: services(learning: learning),
      diagnosticsExporter: exporter(),
    );
    expect(logic.state.syncStatus!.state, VocabSyncState.localOnly);
    learning.publish(const VocabSyncStatus(VocabSyncState.pending));
    expect(logic.state.syncStatus!.state, VocabSyncState.pending);
    learning.publish(
      const VocabSyncStatus(VocabSyncState.failed, reason: '只读'),
    );
    expect(logic.state.syncStatus!.state, VocabSyncState.failed);
    expect(logic.state.syncStatus!.reason, '只读');
    learning.publish(const VocabSyncStatus(VocabSyncState.synced));
    expect(logic.state.syncStatus!.state, VocabSyncState.synced);
    final before = logic.state;
    logic.dispose();
    learning.publish(const VocabSyncStatus(VocabSyncState.pending));
    expect(identical(logic.state, before), true);
    logic = SettingsLogic(
      services: services(),
      diagnosticsExporter: exporter(),
    );
  });

  test(
    'C4.4.5 no learning service or no optional capability leaves status null',
    () {
      expect(logic.state.syncStatus, isNull);
      logic.dispose();
      logic = SettingsLogic(
        services: services(learning: Learning()),
        diagnosticsExporter: exporter(),
      );
      expect(logic.state.syncStatus, isNull);
    },
  );

  test('C4.4.1 shortcut conflict confirmation and resets', () async {
    final binding = shortcutActionSpec(ShortcutAction.seekForward)
        .defaultBinding;
    expect(
      logic.shortcutConflict(ShortcutAction.seekBackward, binding),
      ShortcutAction.seekForward,
    );
    await logic.setShortcut(ShortcutAction.seekBackward, binding);
    expect(logic.state.error, contains('已被占用'));
    await logic.setShortcut(
      ShortcutAction.seekBackward,
      binding,
      replaceConflict: true,
    );
    expect(
      prefs.current.shortcuts.bindingFor(ShortcutAction.seekBackward),
      binding,
    );
    expect(
      prefs.current.shortcuts.bindingFor(ShortcutAction.seekForward),
      isNull,
    );
    await logic.resetShortcut(ShortcutAction.seekBackward);
    expect(
      prefs.current.shortcuts.bindingFor(ShortcutAction.seekBackward),
      shortcutActionSpec(ShortcutAction.seekBackward).defaultBinding,
    );
    await logic.resetShortcuts();
    expect(
      prefs.current.shortcuts.bindingFor(ShortcutAction.seekForward),
      binding,
    );
  });

  test('C4.4.1 platform ASR status and model actions', () async {
    logic.dispose();
    SettingsAsrPhase phase = SettingsAsrPhase.notDownloaded;
    logic = SettingsLogic(
      services: services(),
      diagnosticsExporter: exporter(),
      readAsrStatus: () async =>
          (phase: phase, receivedBytes: 0, totalBytes: 100, error: null),
      downloadAsr: () async {
        phase = SettingsAsrPhase.downloading;
      },
      cancelAsr: () async {
        phase = SettingsAsrPhase.notDownloaded;
      },
      deleteAsr: () async {
        phase = SettingsAsrPhase.notDownloaded;
      },
    );
    await logic.refreshAsr();
    expect(logic.state.asrStatus!.phase, SettingsAsrPhase.notDownloaded);
    await logic.downloadAsr();
    expect(logic.state.asrStatus!.phase, SettingsAsrPhase.downloading);
    await logic.cancelAsr();
    expect(logic.state.asrStatus!.phase, SettingsAsrPhase.notDownloaded);
    phase = SettingsAsrPhase.ready;
    await logic.refreshAsr();
    await logic.deleteAsr();
    expect(logic.state.asrStatus!.phase, SettingsAsrPhase.notDownloaded);
  });

  test(
    'C4.4.1 accepted immediate preference writes survive leaving settings',
    () async {
      final pending = logic.update((p) => p.copyWith(theme: ThemeMode.paper));
      final translation = logic.saveTranslation(
        'https://example.test/v1',
        'model',
      );
      logic.dispose();
      await Future.wait([pending, translation]);
      expect(prefs.current.theme, ThemeMode.paper);
      expect(prefs.current.translationModel, 'model');
      logic = SettingsLogic(
        services: services(),
        diagnosticsExporter: exporter(),
      );
    },
  );

  test('disposed logic ignores in-flight results', () async {
    prefs.holdKeys = true;
    final pending = logic.refreshSecrets();
    final before = logic.state;
    logic.dispose();
    prefs.keyReads.single.complete({SecretKind.openAi});
    await pending;
    expect(identical(logic.state, before), true);
    // setUp owns teardown of the replacement instance.
    logic = SettingsLogic(
      services: services(),
      diagnosticsExporter: exporter(),
    );
  });

  test('testTranslation sends max_completion_tokens without max_tokens', () async {
    Map<String, dynamic>? capturedBody;
    logic.dispose();
    logic = SettingsLogic(
      services: services(),
      diagnosticsExporter: exporter(),
      readTranslationKey: (_) async => 'sk-test-token-123456',
      httpClient: MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '你什么都不懂，琼恩·雪诺。'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final result = await logic.testTranslation(
      'https://api.openai.com/v1',
      'gpt-5.4-mini',
    );
    expect(result?.phase, TranslationTestPhase.ok);
    expect(capturedBody, isNotNull);
    expect(capturedBody!['max_completion_tokens'], 64);
    expect(capturedBody!.containsKey('max_tokens'), isFalse);
  });

  test(
    'testTranslation distinguishes HTTP 400 error summary from timeout',
    () async {
      const secret = 'sk-proj-secret-abcdef123456';
      late Future<http.Response> Function(http.Request) handler;
      logic.dispose();
      logic = SettingsLogic(
        services: services(),
        diagnosticsExporter: exporter(),
        readTranslationKey: (_) async => secret,
        httpClient: MockClient((request) => handler(request)),
      );

      // 1. HTTP 400 with error.message (multi-line + echoed secret)
      handler = (_) async => http.Response(
        jsonEncode({
          'error': {
            'message':
                "Unsupported parameter for $secret:\n'max_tokens' is not supported.",
          },
        }),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
      final rejected = await logic.testTranslation(
        'https://api.openai.com/v1',
        'gpt-5.4-mini',
      );
      expect(rejected?.httpStatus, 400);
      final rejectedDesc = describeTranslationTest(
        rejected,
        hasKey: true,
        dirty: false,
      );
      expect(rejectedDesc.statusLabel, '接口拒绝');
      expect(rejectedDesc.tone, TranslationTestTone.error);
      expect(rejectedDesc.isError, isTrue);
      expect(rejectedDesc.subtitle, startsWith('服务拒绝了请求：'));
      expect(rejectedDesc.subtitle, contains("Unsupported parameter"));
      expect(rejectedDesc.subtitle, isNot(contains('10 秒没有回应')));
      expect(rejectedDesc.subtitle, isNot(contains('\n')));
      expect(rejectedDesc.subtitle, isNot(contains(secret)));

      // 2. Timeout preserves original unreachable wording
      handler = (_) async => throw TimeoutException('timed out');
      final timedOut = await logic.testTranslation(
        'https://api.openai.com/v1',
        'gpt-5.4-mini',
      );
      expect(timedOut?.httpStatus, isNull);
      final timeoutDesc = describeTranslationTest(
        timedOut,
        hasKey: true,
        dirty: false,
      );
      expect(timeoutDesc.statusLabel, '连不上');
      expect(
        timeoutDesc.subtitle,
        'api.openai.com 10 秒没有回应：检查地址、端口和网络',
      );
    },
  );

  test(
    'displayedZones mirrors resolved icons from zoneTiles without mutating saved prefs or order',
    () async {
      final saved = <ZonePreference>[
        const ZonePreference(id: 'v_movie', name: '电影', iconKey: 'film', colorSlot: 0, rule: ZoneRule.library('v_movie'), custom: false),
        const ZonePreference(id: 'v_anime', name: '番剧', iconKey: 'series', colorSlot: 1, rule: ZoneRule.library('v_anime'), custom: false),
        const ZonePreference(id: 'v_doc', name: '纪录片', iconKey: 'nav_movie', colorSlot: 2, rule: ZoneRule.library('v_doc'), custom: false),
        const ZonePreference(id: 'v_tv', name: '剧集', iconKey: 'series', colorSlot: 3, rule: ZoneRule.library('v_tv'), custom: false),
      ];
      final state = SettingsState(
        prefs: LocalPreferences(zones: saved),
        account: accounts.snapshot,
        buildInfo: EvBuildInfo.current,
        mediaStatus: const LocalPreferences().mediaFolder,
        zoneTiles: const [
          ZoneTile(id: 'v_movie', name: '电影', iconKey: 'film', colorSlot: 0, total: 10, unit: '部'),
          ZoneTile(id: 'v_anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 1, total: 5, unit: '部剧'),
          ZoneTile(id: 'v_doc', name: '纪录片', iconKey: 'nav_movie', colorSlot: 2, total: 3, unit: '部剧'),
          ZoneTile(id: 'v_tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 3, total: 8, unit: '部剧'),
        ],
      );
      expect(state.displayedZones.map((z) => z.id).toList(), ['v_movie', 'v_anime', 'v_doc', 'v_tv']);
      expect(state.displayedZones.map((z) => z.iconKey).toList(), ['film', 'nav_anime', 'nav_movie', 'nav_tv']);
      expect(state.prefs.zones.map((z) => z.iconKey).toList(), ['film', 'series', 'nav_movie', 'series']);
    },
  );

  test('renaming a zone keeps its stored automatic icon; picking one stores it', () async {
    await logic.load();
    await prefs.update(prefs.current.copyWith(zones: const [
      ZonePreference(id: 'library', name: '电影', iconKey: 'film', colorSlot: 0, rule: ZoneRule.library('library'), custom: false),
      ZonePreference(id: 'v_tv', name: '剧集', iconKey: 'series', colorSlot: 1, rule: ZoneRule.library('v_tv'), custom: false),
    ]));
    // What the editor shows: the resolved icon, not the stored one.
    ZonePreference shown(String id, String icon) => ZonePreference(
      id: id, name: id, iconKey: icon, colorSlot: 0, rule: ZoneRule.library(id), custom: false);
    Future<ZonePreference> save(ZonePreference initial, String icon) async {
      expect(
        await logic.saveZone(initial: initial, name: '改名', iconKey: icon, colorSlot: 0, rule: initial.rule),
        isTrue,
      );
      return prefs.current.zones.firstWhere((z) => z.id == initial.id);
    }

    final renamed = await save(shown('library', 'nav_movie'), 'nav_movie');
    expect((renamed.name, renamed.iconKey), ('改名', 'film'));
    // Without resolved tiles the editor canonicalizes the alias itself.
    expect((await save(shown('v_tv', 'series'), 'nav_tv')).iconKey, 'series');
    expect((await save(shown('library', 'nav_movie'), 'rocket')).iconKey, 'rocket');
  });
}
