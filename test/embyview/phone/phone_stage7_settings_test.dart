import 'dart:async';

import 'package:flutter/material.dart' show MaterialPage;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/anki/anki_push_service.dart';
import 'package:moonfin/embyview/data/build_info.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/ui/phone/kit/phone_widgets.dart';
import 'package:moonfin/ui/widgets/overlay_sheet.dart' show InlineBackInterceptor;
import 'package:moonfin/embyview/ui/phone/phone_host.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_more_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_preview.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_anki_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_mapping.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_page.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_subpages.dart';
import 'package:moonfin/embyview/ui/phone/settings/phone_settings_view.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';

import '../tv/tv_test_helpers.dart';

class _FakePlayback extends Fake implements EmbyViewPlayback {}

class _SettingsFakePreferences extends FakeTvPreferences {
  _SettingsFakePreferences([super.initial]);

  Object? updateError;
  final Set<SecretKind> secrets = {};
  final Map<SecretKind, String?> savedSecretCalls = {};
  SmbMediaFolderConfig? configuredSmb;
  String? configuredSmbUser;
  String? configuredSmbPass;
  MediaFolderStatus folderStatus = const MediaFolderStatus(
    state: MediaFolderState.unconfigured,
  );

  @override
  Future<void> update(LocalPreferences next) async {
    if (updateError != null) throw updateError!;
    await super.update(next);
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => Set.of(secrets);

  @override
  Future<void> setSecret(SecretKind kind, String? value) async {
    savedSecretCalls[kind] = value;
    if (value == null || value.isEmpty) {
      secrets.remove(kind);
    } else {
      secrets.add(kind);
    }
  }

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => folderStatus;

  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(
    SmbMediaFolderConfig config, {
    required String username,
    required String password,
  }) async {
    configuredSmb = config;
    configuredSmbUser = username;
    configuredSmbPass = password;
    folderStatus = MediaFolderStatus(
      state: MediaFolderState.authorized,
      kind: MediaFolderKind.smb,
      smb: config,
      embyRoot: config.embyRoot,
      writable: true,
      credentialsConfigured: folderStatus.credentialsConfigured ||
          (username.isNotEmpty && password.isNotEmpty),
    );
    await update(current.copyWith(mediaFolder: folderStatus));
    return folderStatus;
  }

  @override
  Future<void> clearSmbMediaFolder() async {
    configuredSmb = null;
    configuredSmbUser = null;
    configuredSmbPass = null;
    folderStatus = const MediaFolderStatus(
      state: MediaFolderState.unconfigured,
    );
    await update(current.copyWith(mediaFolder: folderStatus));
  }
}

class _SettingsFakeSubtitles extends Fake implements EmbyViewSubtitles {
  MediaDirectoryVerification verifyResult = const MediaDirectoryVerification(
    mappedDirectory: '/Movies',
    readable: true,
    writable: true,
  );

  @override
  Stream<List<SeasonJob>> get jobs => const Stream.empty();

  @override
  Future<AiUsage> usage() async => const AiUsage(
    state: AiUsageState.localOnly,
    month: '2026-12',
    budgetMicros: 30000000,
    usedMicros: 0,
    completedEpisodes: 0,
  );

  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(
    String itemId, {
    String? mediaSourceId,
  }) async => verifyResult;
}

class _SettingsFakeData extends FakeTvData {
  @override
  Future<HomeData> home({ShelfSort seriesSort = ShelfSort.added}) async =>
      const HomeData(
        recentMovies: HomeShelf(
          id: 'movies',
          title: '电影',
          items: [
            MediaCard(
              id: 'item-1',
              kind: MediaKind.movie,
              title: '盗梦空间',
            ),
          ],
        ),
      );
}

Widget _wrapPhone(Widget child, {ThemeMode theme = ThemeMode.cinema}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: EvThemeScope(
        themeMode: theme,
        child: child,
      ),
    ),
  );
}

EmbyViewServices _makeServices({
  required _SettingsFakePreferences prefs,
  _SettingsFakeSubtitles? subtitles,
}) {
  final accounts = FakeTvAccounts(
    initial: const AccountSnapshot(
      phase: AccountPhase.signedIn,
      current: AccountProfile(
        id: 'u1',
        displayName: 'alice',
        serverId: 'srv1',
      ),
      serverName: '家庭影院',
      serverAddress: 'http://127.0.0.1:8096',
    ),
  );
  return EmbyViewServices(
    accounts: accounts,
    preferences: prefs,
    data: _SettingsFakeData(),
    playback: _FakePlayback(),
    subtitles: subtitles ?? _SettingsFakeSubtitles(),
  );
}

class _SinglePageRouterDelegate extends RouterDelegate<Object>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Object> {
  _SinglePageRouterDelegate(this.child);

  final Widget child;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: navigatorKey,
      pages: [
        MaterialPage<void>(
          key: const ValueKey('root'),
          child: child,
        ),
      ],
      onDidRemovePage: (_) {},
    );
  }

  @override
  Future<void> setNewRoutePath(Object configuration) async {}
}

void main() {
  testWidgets('PhoneSettingsView binds account, theme, subtitle langs, sources, AI, NAS, learning and about to SettingsLogic', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final prefs = _SettingsFakePreferences(
      const LocalPreferences(
        theme: ThemeMode.cinema,
        subtitleLanguages: ['zh', 'en'],
        subtitleAutoMode: SubtitleAutoMode.always,
      ),
    );
    final subs = _SettingsFakeSubtitles();
    final services = _makeServices(prefs: prefs, subtitles: subs);
    final logic = SettingsLogic(
      services: services,
      buildInfo: const EvBuildInfo(version: '1.2.3', commit: 'abcdef1'),
      diagnosticsExporter: EvDiagnosticsExporter(
        logDirectoriesLoader: () async => const [],
        recentInMemoryEntriesLoader: () => const [],
      ),
    );
    addTearDown(logic.dispose);
    await logic.load();

    final ankiState = ValueNotifier<AnkiPushState>(
      const AnkiPushState(
        availability: AnkiAvailability.available,
        pushedCount: 42,
        pendingCount: 3,
      ),
    );
    addTearDown(ankiState.dispose);

    var switchedUser = false;
    await tester.pumpWidget(
      _wrapPhone(
        PhoneSettingsView(
          services: services,
          settingsLogic: logic,
          ankiPushState: ankiState,
          onSwitchUser: () => switchedUser = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Account card
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('家庭影院'), findsOneWidget);
    await tester.tap(find.text('切换'));
    await tester.pump();
    expect(switchedUser, isTrue);

    // 2. Appearance 3-way
    await tester.tap(find.text('纸面'));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);

    await tester.tap(find.text('昼夜自动'));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.automatic);

    // 2b. Auto skip intro toggle (persists via setAutoSkipIntro and surfaces save error)
    expect(prefs.current.autoSkipIntro, isFalse);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('ev_phone_settings_skip_intro')),
        matching: find.byType(PhoneSwitch),
      ),
    );
    await tester.pumpAndSettle();
    expect(prefs.current.autoSkipIntro, isTrue);

    prefs.updateError = const EmbyViewFailure('保存跳过片头失败');
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('ev_phone_settings_skip_intro')),
        matching: find.byType(PhoneSwitch),
      ),
    );
    await tester.pumpAndSettle();
    expect(prefs.current.autoSkipIntro, isTrue);
    expect(find.byKey(const Key('ev_phone_settings_error')), findsOneWidget);
    expect(find.text('保存跳过片头失败'), findsOneWidget);
    prefs.updateError = null;
    logic.clearNotice();
    await tester.pumpAndSettle();

    // 3. Default subtitle subpage
    await tester.tap(find.byKey(const Key('ev_phone_settings_default_subtitle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_subtitle_lang_page')), findsOneWidget);

    await tester.tap(find.text('仅外语'));
    await tester.pumpAndSettle();
    expect(prefs.current.subtitleAutoMode, SubtitleAutoMode.foreignOnly);

    await tester.tap(find.byKey(const Key('ev_phone_sub_lang_add_ja')));
    await tester.pumpAndSettle();
    expect(prefs.current.subtitleLanguages, ['zh', 'en', 'ja']);

    prefs.updateError = const EmbyViewFailure('默认字幕保存失败');
    await tester.tap(find.text('自动匹配'));
    await tester.pumpAndSettle();
    expect(find.text('默认字幕保存失败'), findsOneWidget);
    expect(prefs.current.subtitleAutoMode, SubtitleAutoMode.foreignOnly);
    prefs.updateError = null;
    await tester.tap(find.text('自动匹配'));
    await tester.pumpAndSettle();
    expect(find.text('默认字幕保存失败'), findsNothing);

    await tester.tap(find.byKey(const Key('ev_phone_subtitle_lang_back')));
    await tester.pumpAndSettle();

    // 4. Subtitle sources subpage
    final scroll = find.byKey(const Key('ev_phone_settings_scroll'));
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_subtitle_sources')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_subtitle_sources')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_subtitle_sources_page')), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_secret_assrt_status')), findsOneWidget);
    expect(find.text('未配置'), findsNWidgets(2));

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('ev_phone_sub_source_xunlei')),
        matching: find.byType(GestureDetector),
      ),
    );
    await tester.pumpAndSettle();
    expect(prefs.current.subtitleSources.contains(SubtitleSource.xunlei), isFalse);

    await tester.tap(find.byKey(const Key('ev_phone_subtitle_sources_back')));
    await tester.pumpAndSettle();

    // 5. AI translation subpage
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_ai')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_ai')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_ai_page')), findsOneWidget);
    expect(find.text('未配置'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_ai_model_input')),
        matching: find.byType(EditableText),
      ),
      'gpt-5-mini',
    );
    await tester.tap(find.byKey(const Key('ev_phone_ai_save_btn')));
    await tester.pumpAndSettle();
    expect(prefs.current.translationModel, 'gpt-5-mini');

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_ai_key_input')),
        matching: find.byType(EditableText),
      ),
      'sk-test-secret-1234',
    );
    await tester.tap(find.byKey(const Key('ev_phone_ai_key_save')));
    await tester.pumpAndSettle();
    expect(prefs.secrets.contains(SecretKind.openAi), isTrue);
    expect(find.text('已配置'), findsOneWidget);
    // Secret plaintext must not remain visible
    expect(find.text('sk-test-secret-1234'), findsNothing);

    await tester.tap(find.byKey(const Key('ev_phone_ai_back')));
    await tester.pumpAndSettle();

    // 6. NAS connection subpage
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_nas')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_nas')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_nas_page')), findsOneWidget);
    expect(find.text('凭据未配置'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_nas_host')),
        matching: find.byType(EditableText),
      ),
      '127.0.0.1:4445',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_nas_share')),
        matching: find.byType(EditableText),
      ),
      'Media',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_nas_username')),
        matching: find.byType(EditableText),
      ),
      'smbuser',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_nas_password')),
        matching: find.byType(EditableText),
      ),
      'smbpass',
    );
    await tester.ensureVisible(find.byKey(const Key('ev_phone_nas_save_btn')));
    await tester.tap(find.byKey(const Key('ev_phone_nas_save_btn')));
    await tester.pumpAndSettle();
    expect(prefs.configuredSmb?.host, '127.0.0.1');
    expect(prefs.configuredSmb?.port, 4445);
    expect(prefs.configuredSmb?.share, 'Media');
    expect(find.text('凭据已配置'), findsOneWidget);
    expect(find.text('smbpass'), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('ev_phone_nas_verify_btn')));
    await tester.tap(find.byKey(const Key('ev_phone_nas_verify_btn')));
    await tester.pumpAndSettle();
    expect(find.text('验证通过 · 可写'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_phone_nas_back')));
    await tester.pumpAndSettle();

    // Re-enter NAS with blank credentials and edit the address.
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_nas')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_nas')));
    await tester.pumpAndSettle();
    expect(find.text('已配置，留空保持不变'), findsNWidgets(2));
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('ev_phone_nas_host')),
        matching: find.byType(EditableText),
      ),
      '127.0.0.2:4445',
    );
    await tester.ensureVisible(find.byKey(const Key('ev_phone_nas_save_btn')));
    await tester.tap(find.byKey(const Key('ev_phone_nas_save_btn')));
    await tester.pumpAndSettle();
    expect(prefs.configuredSmb?.host, '127.0.0.2');
    expect(prefs.configuredSmbUser, '');
    expect(prefs.configuredSmbPass, '');
    expect(find.text('凭据已配置'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_phone_nas_back')));
    await tester.pumpAndSettle();

    // Learning mode: a rejected write is visible in the subpage.
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_learning_mode')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_learning_mode')));
    await tester.pumpAndSettle();
    final autoSaveSwitch = find.descendant(
      of: find.byKey(const Key('ev_phone_learning_auto_save')),
      matching: find.byType(PhoneSwitch),
    );
    final oldAutoSave = prefs.current.learningAutoSaveWord;
    prefs.updateError = const EmbyViewFailure('学习模式保存失败');
    await tester.tap(autoSaveSwitch);
    await tester.pumpAndSettle();
    expect(find.text('学习模式保存失败'), findsOneWidget);
    expect(prefs.current.learningAutoSaveWord, oldAutoSave);
    prefs.updateError = null;
    await tester.tap(autoSaveSwitch);
    await tester.pumpAndSettle();
    expect(prefs.current.learningAutoSaveWord, !oldAutoSave);
    expect(find.text('学习模式保存失败'), findsNothing);
    await tester.tap(find.byKey(const Key('ev_phone_learning_mode_back')));
    await tester.pumpAndSettle();

    // 7. About section
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_export_logs')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    expect(find.text('版本 1.2.3（abcdef1）'), findsOneWidget);
    expect(find.text('基于 Moonfin 3.1.1'), findsOneWidget);
    expect(find.text('导出诊断日志'), findsOneWidget);
  });

  testWidgets('AnkiDroid subpage renders missing, unauthorized, connected and failure states', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final prefs = _SettingsFakePreferences();
    final services = _makeServices(prefs: prefs);
    final logic = SettingsLogic(services: services);
    addTearDown(logic.dispose);

    final ankiState = ValueNotifier<AnkiPushState>(
      const AnkiPushState(
        availability: AnkiAvailability.notInstalled,
        pendingCount: 12,
      ),
    );
    addTearDown(ankiState.dispose);

    var requestedPermission = 0;
    var pushedNow = 0;

    await tester.pumpWidget(
      _wrapPhone(
        PhoneSettingsView(
          services: services,
          settingsLogic: logic,
          ankiPushState: ankiState,
          onRequestAnkiPermission: () async => requestedPermission++,
          onPushAnkiNow: () async => pushedNow++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scroll = find.byKey(const Key('ev_phone_settings_scroll'));
    await tester.scrollUntilVisible(
      find.byKey(const Key('ev_phone_settings_anki')),
      200,
      scrollable: find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('ev_phone_settings_anki')));
    await tester.pumpAndSettle();

    // 1. Not installed
    expect(find.text('没装 AnkiDroid'), findsOneWidget);
    expect(find.text('12 个词等着推送'), findsOneWidget);

    // 2. Not authorized -> authorize button
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.notAuthorized,
      pushedCount: 0,
      pendingCount: 5,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_anki_authorize_btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_phone_anki_authorize_btn')));
    await tester.pump();
    expect(requestedPermission, 1);

    // 3. Available with 0 pending -> no 立即同步 button, no 新词自动推送 switch
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushedCount: 128,
      pendingCount: 0,
    );
    await tester.pumpAndSettle();
    expect(find.text('128'), findsOneWidget);
    expect(find.text('新词自动推送'), findsNothing);
    expect(find.text('立即同步'), findsNothing);
    expect(find.byKey(const Key('ev_phone_anki_push_btn')), findsNothing);

    // 4. Available with pending > 0 -> 立即推送 N 个
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushedCount: 128,
      pendingCount: 2,
    );
    await tester.pumpAndSettle();
    expect(find.text('立即推送 2 个'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_phone_anki_push_btn')));
    await tester.pump();
    expect(pushedNow, 1);

    // 5. Error state -> single lastError line + 重试 button (no 重建牌组)
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushedCount: 127,
      pendingCount: 1,
      lastError: 'AnkiDroid 牌组或模板不可用，稍后重试',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_phone_anki_fail_list')), findsOneWidget);
    expect(find.text('AnkiDroid 牌组或模板不可用，稍后重试'), findsOneWidget);
    expect(find.text('重建牌组'), findsNothing);
    await tester.tap(find.byKey(const Key('ev_phone_anki_retry_btn')));
    await tester.pump();
    expect(pushedNow, 2);
  });

  test('C7.7 preview routes are registered and mapping helpers handle edge cases', () {
    clearPhonePreviewRegistryForTesting();
    registerW13MorePreviews();
    for (final (page, state) in const [
      ('settings', 'paper'),
      ('settings', 'default'),
      ('settings', 'u6'),
      ('settings', 'anki'),
      ('anki', 'ok'),
      ('anki', 'fail'),
      ('anki', 'missing'),
    ]) {
      expect(lookupPhonePreview(page, state), isNotNull, reason: '$page/$state');
    }

    expect(
      formatSubtitleLanguagesSummary(const ['zh', 'en'], SubtitleAutoMode.off),
      '关闭',
    );
    expect(
      formatSubtitleSourcesSummary(
        const {SubtitleSource.assrt},
        missingSecrets: true,
      ),
      contains('缺密钥'),
    );
    final nasStatus = mapPhoneNasStatus(
      status: const MediaFolderStatus(state: MediaFolderState.denied),
    );
    expect(nasStatus.tone, PhoneSettingsStatusTone.error);

    // Container-ID server name resolves to default friendly name (consistent with users & login)
    final containerIdMapped = mapPhoneSettingsState(
      prefs: const LocalPreferences(),
      account: const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: AccountProfile(id: 'u1', displayName: 'sfw', serverId: 's1'),
        serverName: '36cd351e7e51',
        serverAddress: 'http://127.0.0.1:28096',
      ),
      mediaStatus: const MediaFolderStatus(state: MediaFolderState.unconfigured),
      configuredSecrets: const {},
      loadingSecrets: false,
      hasMissingSecrets: false,
      versionLabel: '版本 1.0.0',
      upstreamLabel: '基于 Moonfin 3.1.1',
      logSizeLabel: '0 B',
    );
    expect(containerIdMapped.serverName, defaultFriendlyServerName);

    // VocabSyncStatus reflects localOnly vs NAS synced
    final localAnki = mapPhoneAnkiSettingsState(
      availability: AnkiAvailability.available,
      pushedCount: 0,
      pendingCount: 0,
      lastError: null,
      pushing: false,
      syncStatus: const VocabSyncStatus(VocabSyncState.localOnly),
    );
    expect(localAnki.vocabSourceLabel, '仅本机生词表');

    final nasAnki = mapPhoneAnkiSettingsState(
      availability: AnkiAvailability.available,
      pushedCount: 10,
      pendingCount: 0,
      lastError: null,
      pushing: false,
      syncStatus: const VocabSyncStatus(VocabSyncState.synced),
    );
    expect(nasAnki.vocabSourceLabel, 'NAS · 已同步');
    for (final pending in [0, 3]) {
      final missing = mapPhoneAnkiSettingsState(
        availability: AnkiAvailability.notInstalled,
        pushedCount: 7,
        pendingCount: pending,
        lastError: null,
        pushing: false,
        totalVocabCount: 20,
      );
      expect(missing.waitingCount, pending);
      expect(missing.pendingCount, pending);
      expect(missing.vocabSummary, '20 词');
    }
  });

  testWidgets('temporary phone menu owner restores the settings host back action', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final services = _makeServices(prefs: _SettingsFakePreferences());
    await tester.pumpWidget(WidgetsApp(
      color: const Color(0xFF000000),
      builder: (_, _) => EvPhoneHost(
        services: services,
        initialRoute: '/embyview/settings',
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSettingsPage), findsOneWidget);

    await tester.tap(find.text('默认字幕'));
    await tester.pumpAndSettle();
    final menu = EvMenuChannel.instance;
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSettingsPage), findsOneWidget);
    final temporary = menu.registerHandler((_, _) => true, restorePrevious: true);
    menu.unregisterHandler(temporary);
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(PhoneSettingsPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Android system back in any settings subpage returns to settings main page before leaving settings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prefs = _SettingsFakePreferences(
        const LocalPreferences(
          theme: ThemeMode.cinema,
          subtitleLanguages: ['zh', 'en'],
          subtitleAutoMode: SubtitleAutoMode.always,
        ),
      );
      final services = _makeServices(prefs: prefs);
      final delegate = _SinglePageRouterDelegate(
        EvPhoneHost(
          services: services,
          initialRoute: '/embyview/settings',
        ),
      );
      addTearDown(delegate.dispose);
      final backDispatcher = RootBackButtonDispatcher();

      await tester.pumpWidget(
        WidgetsApp.router(
          color: const Color(0xFF000000),
          routerDelegate: delegate,
          backButtonDispatcher: backDispatcher,
          builder: (context, child) => MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhoneSettingsPage), findsOneWidget);

      final subpages = <(String, Type)>[
        ('默认字幕', PhoneSubtitleLangSettingsPage),
        ('AnkiDroid', PhoneAnkiSettingsPage),
        ('学习模式', PhoneLearningModeSettingsPage),
        ('字幕来源', PhoneSubtitleSourcesSettingsPage),
        ('AI 翻译', PhoneAiSettingsPage),
        ('NAS 字幕目录', PhoneNasSettingsPage),
      ];

      for (final (label, pageType) in subpages) {
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text(label),
          200,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();

        expect(find.byType(pageType), findsOneWidget, reason: 'open $label');
        expect(find.byType(PhoneSettingsPage), findsNothing, reason: 'in $label');

        // Android app.dart dispatches system back through InlineBackInterceptor first.
        expect(
          InlineBackInterceptor.handleBack(),
          isTrue,
          reason: 'InlineBackInterceptor must consume system back in $label',
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(PhoneSettingsPage),
          findsOneWidget,
          reason: 'system back from $label must return to PhoneSettingsPage',
        );
        expect(find.byType(pageType), findsNothing, reason: 'closed $label');
      }

      // Production app.dart checks the inline interceptor before dispatching
      // to the root menu; the main page must consume back as well.
      expect(InlineBackInterceptor.handleBack(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(PhoneSettingsPage), findsNothing);
      expect(InlineBackInterceptor.handleBack(), isFalse);
    },
  );
}
