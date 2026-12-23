import 'dart:async';

import 'package:flutter/material.dart' show MaterialPage;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

import 'shared_test_helpers.dart';

class _FakePlayback extends Fake implements EmbyViewPlayback {}

class _SettingsFakePreferences extends FakePreferences {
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

class _SettingsFakeData extends FakeData {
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
  final accounts = FakeAccounts(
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
  testWidgets('PhoneSettingsView binds account, look, playback, subtitle langs, sources, learning and about to SettingsLogic', (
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
    var openedVocab = false;
    await tester.pumpWidget(
      _wrapPhone(
        PhoneSettingsView(
          services: services,
          settingsLogic: logic,
          ankiPushState: ankiState,
          onOpenVocab: () => openedVocab = true,
          onSwitchUser: () => switchedUser = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Account card + top group (生词本, 切换用户) + bottom logout + no AI/NAS on phone (G6)
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('家庭影院'), findsOneWidget);
    expect(find.byKey(const Key('ev_phone_settings_logout')), findsOneWidget);
    expect(find.text('AI 翻译'), findsNothing);
    expect(find.text('NAS 字幕目录'), findsNothing);

    await tester.tap(find.byKey(const Key('ev_phone_settings_vocab')));
    await tester.pump();
    expect(openedVocab, isTrue);

    await tester.tap(find.byKey(const Key('ev_phone_settings_switch_user')));
    await tester.pump();
    expect(switchedUser, isTrue);

    // 2. Appearance section (theme 3-way)
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_look')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('纸面'));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);

    await tester.tap(find.text('昼夜自动'));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.automatic);
    await tester.tap(find.byKey(const Key('ev_phone_settings_section_back')));
    await tester.pumpAndSettle();

    // 2b. Playback section -> Auto skip intro toggle
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_playback')));
    await tester.pumpAndSettle();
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
    prefs.updateError = null;
    logic.clearNotice();
    await tester.tap(find.byKey(const Key('ev_phone_settings_section_back')));
    await tester.pumpAndSettle();

    // 3. Subtitles section -> Default subtitle & Subtitle sources
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_subtitles')));
    await tester.pumpAndSettle();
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
    await tester.tap(find.byKey(const Key('ev_phone_settings_section_back')));
    await tester.pumpAndSettle();

    // 4. Learning section -> Learning mode
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_learning')));
    await tester.pumpAndSettle();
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
    await tester.tap(find.byKey(const Key('ev_phone_settings_section_back')));
    await tester.pumpAndSettle();

    // 5. About section
    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_about')));
    await tester.pumpAndSettle();
    expect(find.text('版本'), findsOneWidget);
    expect(find.text('1.2.3'), findsOneWidget);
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

    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_learning')));
    await tester.pumpAndSettle();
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
      formatSubtitleSourcesSummary(const {SubtitleSource.assrt}),
      '已启用 1 / ${SubtitleSource.values.length}',
    );
    expect(
      formatSubtitleSourcesSummary(const {}),
      '已关闭',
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

    await tester.tap(find.byKey(const Key('ev_phone_settings_sec_subtitles')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认字幕'));
    await tester.pumpAndSettle();
    final menu = EvMenuChannel.instance;
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    await tester.pumpAndSettle();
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

      final sections = <(Key, Type)>[
        (const Key('ev_phone_settings_sec_look'), PhoneAppearanceSettingsPage),
        (const Key('ev_phone_settings_sec_playback'), PhonePlaybackSettingsPage),
        (const Key('ev_phone_settings_sec_downloads'), PhoneDownloadsSettingsPage),
        (const Key('ev_phone_settings_sec_subtitles'), PhoneSubtitlesHubSettingsPage),
        (const Key('ev_phone_settings_sec_learning'), PhoneLearningHubSettingsPage),
        (const Key('ev_phone_settings_sec_about'), PhoneAboutSettingsPage),
      ];

      for (final (sectionKey, pageType) in sections) {
        await tester.tap(find.byKey(sectionKey));
        await tester.pumpAndSettle();

        expect(find.byType(pageType), findsOneWidget, reason: 'open $sectionKey');
        expect(find.byType(PhoneSettingsPage), findsNothing, reason: 'in $sectionKey');

        // Android app.dart dispatches system back through InlineBackInterceptor first.
        expect(
          InlineBackInterceptor.handleBack(),
          isTrue,
          reason: 'InlineBackInterceptor must consume system back in $sectionKey',
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(PhoneSettingsPage),
          findsOneWidget,
          reason: 'system back from $sectionKey must return to PhoneSettingsPage',
        );
        expect(find.byType(pageType), findsNothing, reason: 'closed $sectionKey');
      }

      // Production app.dart checks the inline interceptor before dispatching
      // to the root menu; the main page must consume back as well.
      expect(InlineBackInterceptor.handleBack(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(PhoneSettingsPage), findsNothing);
      expect(InlineBackInterceptor.handleBack(), isFalse);
    },
  );

  testWidgets(
    'Phone learning settings shows AI lookup fields, reuses keychain secret block, and gates connection test',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prefs = _SettingsFakePreferences(
        const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
      );
      final services = _makeServices(prefs: prefs);
      var testRequests = 0;
      final mockHttp = MockClient((req) async {
        testRequests++;
        return http.Response(
          '{"choices":[{"message":{"content":"你什么都不懂，琼恩·雪诺。"}}]}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final logic = SettingsLogic(
        services: services,
        buildInfo: const EvBuildInfo(version: '1.2.3', commit: 'abcdef1'),
        diagnosticsExporter: EvDiagnosticsExporter(
          logDirectoriesLoader: () async => const [],
          recentInMemoryEntriesLoader: () => const [],
        ),
        httpClient: mockHttp,
        readTranslationKey: (_) async =>
            prefs.secrets.contains(SecretKind.openAi) ? 'sk-fake-test' : null,
      );
      addTearDown(logic.dispose);
      await logic.load();

      await tester.pumpWidget(
        _wrapPhone(
          PhoneSettingsView(
            services: services,
            settingsLogic: logic,
            initialSection: PhoneSettingsSection.learning,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhoneLearningHubSettingsPage), findsOneWidget);
      expect(find.text('AI 查词'), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_ai_lookup_url_input')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_ai_lookup_model_input')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_ai_lookup_key_input')), findsOneWidget);
      expect(find.byKey(const Key('ev_phone_ai_lookup_test_btn')), findsOneWidget);

      // Without a saved key, status is 未配置 and connection test is disabled.
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_phone_ai_lookup_key_status'))).data,
        '未配置',
      );
      final disabledBtn = tester.widget<PhoneButton>(
        find.byKey(const Key('ev_phone_ai_lookup_test_btn')),
      );
      expect(disabledBtn.onTap, isNull);
      expect(find.text('先填写密钥'), findsOneWidget);

      // Save a fake API key into the keychain via SettingsLogic.
      final keyField = find.descendant(
        of: find.byKey(const Key('ev_phone_ai_lookup_key_input')),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(keyField);
      await tester.enterText(keyField, 'sk-fake-demo-0000');
      await tester.pump();

      final saveKeyBtn = find.byKey(const Key('ev_phone_ai_lookup_key_save'));
      await tester.ensureVisible(saveKeyBtn);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(saveKeyBtn);
      await tester.pumpAndSettle();

      expect(prefs.savedSecretCalls[SecretKind.openAi], 'sk-fake-demo-0000');
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_phone_ai_lookup_key_status'))).data,
        '已配置',
      );

      // Connection test button is now enabled and shows desktop's result wording.
      final testBtnFinder = find.byKey(const Key('ev_phone_ai_lookup_test_btn'));
      final enabledBtn = tester.widget<PhoneButton>(testBtnFinder);
      expect(enabledBtn.onTap, isNotNull);

      await tester.ensureVisible(testBtnFinder);
      await tester.tap(testBtnFinder);
      await tester.pumpAndSettle();

      expect(testRequests, 1);
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_phone_ai_lookup_test_status'))).data,
        '可用',
      );
      expect(find.text('你什么都不懂，琼恩·雪诺。'), findsOneWidget);
    },
  );

  testWidgets(
    'Changing AI lookup address clears key draft and prevents saving old key to new service',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prefs = _SettingsFakePreferences(
        const LocalPreferences(
          translationBaseUrl: 'https://service-a.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
      );
      final services = _makeServices(prefs: prefs);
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

      await tester.pumpWidget(
        _wrapPhone(
          PhoneSettingsView(
            services: services,
            settingsLogic: logic,
            initialSection: PhoneSettingsSection.learning,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final keyEditable = find.descendant(
        of: find.byKey(const Key('ev_phone_ai_lookup_key_input')),
        matching: find.byType(EditableText),
      );
      final urlEditable = find.descendant(
        of: find.byKey(const Key('ev_phone_ai_lookup_url_input')),
        matching: find.byType(EditableText),
      );

      // Type a draft key under service A without saving.
      await tester.ensureVisible(keyEditable);
      await tester.enterText(keyEditable, 'sk-service-a-draft');
      await tester.pump();
      expect(
        tester.widget<EditableText>(keyEditable).controller.text,
        'sk-service-a-draft',
      );

      // Switch URL to service B: draft must be cleared immediately.
      await tester.ensureVisible(urlEditable);
      await tester.enterText(urlEditable, 'https://service-b.example.com/v1');
      await tester.pump();
      expect(
        tester.widget<EditableText>(keyEditable).controller.text,
        isEmpty,
      );

      // Save service B address, then tap "保存密钥": old draft must NOT be saved.
      final saveEndpointBtn = find.byKey(const Key('ev_phone_ai_lookup_save_btn'));
      await tester.ensureVisible(saveEndpointBtn);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(saveEndpointBtn);
      await tester.pumpAndSettle();

      expect(prefs.current.translationBaseUrl, 'https://service-b.example.com/v1');
      expect(
        tester.widget<EditableText>(keyEditable).controller.text,
        isEmpty,
      );

      final saveKeyBtn = find.byKey(const Key('ev_phone_ai_lookup_key_save'));
      await tester.ensureVisible(saveKeyBtn);
      await tester.tap(saveKeyBtn);
      await tester.pumpAndSettle();

      expect(prefs.savedSecretCalls[SecretKind.openAi], isNull);
      expect(prefs.secrets.contains(SecretKind.openAi), isFalse);
      expect(
        tester.widget<Text>(find.byKey(const Key('ev_phone_ai_lookup_key_status'))).data,
        '未配置',
      );

      // Even a direct saveSecret with service A's stale editingOrigin is rejected.
      final staleOk = await logic.saveSecret(
        SecretKind.openAi,
        'sk-service-a-draft',
        editingOrigin: 'https://service-a.example.com',
      );
      expect(staleOk, isFalse);
      expect(prefs.savedSecretCalls[SecretKind.openAi], isNull);
    },
  );

  testWidgets(
    'settings section subpage shows ev_phone_topbar_shield only after scrolling past threshold',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final (mode, glassBlur) in [
        (ThemeMode.cinema, true),
        (ThemeMode.paper, true),
        (ThemeMode.cinema, false),
        (ThemeMode.paper, false),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              themeMode: mode,
              glassBlur: glassBlur,
              child: PhoneLearningHubSettingsPage(
                state: const PhoneSettingsState(
                  ankiSummary: '128 词',
                  ankiTone: PhoneSettingsStatusTone.ok,
                  learningModeSummary: '自动收藏 · 3 个词表',
                ),
                aiBaseUrl: 'https://api.openai.com/v1',
                aiModel: 'gpt-5.4-mini',
                aiKeyConfigured: true,
                onBack: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shieldFinder = find.byKey(const Key('ev_phone_topbar_shield'));
        expect(shieldFinder, findsNothing);

        // Scroll past rampStart (16px).
        final scrollView = find.byType(SingleChildScrollView);
        await tester.drag(scrollView, const Offset(0, -160));
        await tester.pumpAndSettle();

        expect(shieldFinder, findsOneWidget);
        // No blur in either glass mode: it would end in a hard line at the
        // bottom of the shield. Solid under the buttons, then fades out.
        expect(
          find.descendant(of: shieldFinder, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
        final box = tester.widget<DecoratedBox>(
          find.descendant(of: shieldFinder, matching: find.byType(DecoratedBox)),
        );
        final grad = (box.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(grad.colors[0].a, 1.0);
        expect(grad.colors[1].a, 1.0);
        expect(grad.colors.last.a, 0.0);

        // Scroll back to top -> shield disappears.
        await tester.drag(scrollView, const Offset(0, 300));
        await tester.pumpAndSettle();
        expect(shieldFinder, findsNothing);
      }
    },
  );
}
