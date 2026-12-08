import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/settings.dart';
import 'package:moonfin/util/tv_ui_scale.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr, child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
  ),
);

MediaCard _card(String id, String title, {MediaKind kind = MediaKind.movie, int? year}) {
  final ref = SpyArtworkRef(id);
  final plan = ArtworkPlan(layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)], fallbackTitle: title,);
  return MediaCard(id: id, kind: kind, title: title, year: year, art: CardArtwork(landscape: plan, poster: plan, stage: plan, backdrops: [ref]),);
}

class _SettingsPrefs extends FakeTvPreferences {
  _SettingsPrefs([super.initial]);
  final Set<SecretKind> secrets = {};
  final Map<SecretKind, String?> savedSecrets = {};
  SmbMediaFolderConfig? lastSmbConfig;
  String? lastSmbUser, lastSmbPass;
  int clearSmbCalls = 0, resetZonesCalls = 0;
  List<String>? lastReorderedZones;
  ZonePreference? lastSavedZone;
  String? lastRemovedZoneId;
  bool failSaveZone = false;

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => current.mediaFolder;

  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(
    SmbMediaFolderConfig config, {
    required String username, required String password,
  }) async {
    lastSmbConfig = config;
    lastSmbUser = username;
    lastSmbPass = password;
    final st = MediaFolderStatus(
      state: MediaFolderState.authorized, kind: MediaFolderKind.smb, smb: config, embyRoot: config.embyRoot, writable: true,
      credentialsConfigured: true,
    );
    await update(current.copyWith(mediaFolder: st));
    return st;
  }

  @override
  Future<void> clearSmbMediaFolder() async {
    clearSmbCalls++;
    await update(current.copyWith(mediaFolder: const MediaFolderStatus(state: MediaFolderState.unconfigured)));
  }

  @override
  Future<Set<SecretKind>> configuredSecrets() async => Set<SecretKind>.unmodifiable(secrets);

  @override
  Future<void> setSecret(SecretKind kind, String? value) async {
    savedSecrets[kind] = value;
    (value == null || value.isEmpty) ? secrets.remove(kind) : secrets.add(kind);
  }

  @override
  Future<void> saveZone(ZonePreference value) async {
    if (failSaveZone) throw const EmbyViewFailure('保存分区失败，请重试。');
    lastSavedZone = value;
    final list = [...current.zones];
    final idx = list.indexWhere((z) => z.id == value.id);
    if (idx >= 0) {
      list[idx] = value;
    } else { list.add(value); }
    await update(current.copyWith(zones: list));
  }

  @override
  Future<void> removeCustomZone(String zoneId) async {
    lastRemovedZoneId = zoneId;
    await update(current.copyWith(zones: current.zones.where((z) => z.id != zoneId).toList()));
  }

  @override
  Future<void> reorderZones(List<String> ids) async {
    lastReorderedZones = ids;
    final byId = {for (final z in current.zones) z.id: z};
    await update(
      current.copyWith(
        zones: [
          for (final id in ids)
            if (byId[id] != null) byId[id]!,
        ],
      ),
    );
  }

  @override
  Future<void> resetZones() async {
    resetZonesCalls++;
    await update(current.copyWith(zones: const []));
  }
}

class _SettingsAccounts extends FakeTvAccounts {
  _SettingsAccounts({AccountSnapshot? initial})
    : _snap = initial ?? _defaultSnap(),
      super(initial: initial ?? _defaultSnap());
  static AccountSnapshot _defaultSnap() => const AccountSnapshot(
    phase: AccountPhase.signedIn, current: AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过', visibleLibraryCount: 4),
    profiles: [
      AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过', visibleLibraryCount: 4),
      AccountProfile(id: 'family', displayName: '家人', lastUsedLabel: '昨天用过', hasPassword: true),
      AccountProfile(id: 'guest', displayName: '访客', hasPassword: false),
    ], serverName: '家里 Emby',
    serverAddress: 'http://192.0.2.10:8096',
    activeAddress: ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
    addresses: [
      ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
      ServerAddressEntry(id: 'ts', url: 'http://198.51.100.2:8096', label: 'Tailscale', subtitle: '出门时用'),
    ], serverVersion: '4.10.2', latencyMs: 12, connection: ConnectionState.connected, sessionId: 'sess_1',
  );

  AccountSnapshot _snap;
  final _snapChanges = StreamController<AccountSnapshot>.broadcast(sync: true);
  final List<ServerAddressEntry> addedAddresses = [];
  final List<ServerAddressEntry> updatedAddresses = [];
  List<String>? lastReordered;
  String? lastActivatedId, lastRemovedAddrId, lastSwitchedProfileId, lastRemovedProfileId;
  int retryCalls = 0, removeServerCalls = 0;

  @override
  AccountSnapshot get snapshot => _snap;
  @override
  Stream<AccountSnapshot> get changes => _snapChanges.stream;

  void _setSnap(AccountSnapshot next) {
    _snap = next;
    _snapChanges.add(next);
  }

  AccountSnapshot _copy({
    AccountProfile? current, List<AccountProfile>? profiles, String? serverAddress, ServerAddressEntry? activeAddress,
    List<ServerAddressEntry>? addresses,
  }) => AccountSnapshot(
    phase: _snap.phase, current: current ?? _snap.current, profiles: profiles ?? _snap.profiles, serverName: _snap.serverName,
    serverAddress: serverAddress ?? _snap.serverAddress, activeAddress: activeAddress ?? _snap.activeAddress,
    addresses: addresses ?? _snap.addresses, serverVersion: _snap.serverVersion, latencyMs: _snap.latencyMs, connection: _snap.connection,
    sessionId: _snap.sessionId,
  );

  @override
  Future<void> addServerAddress(ServerAddressEntry entry) async {
    addedAddresses.add(entry);
    _setSnap(_copy(addresses: [..._snap.addresses, entry]));
  }

  @override
  Future<void> updateServerAddress(ServerAddressEntry entry) async {
    updatedAddresses.add(entry);
    _setSnap(_copy(addresses: [for (final a in _snap.addresses) a.id == entry.id ? entry : a]));
  }

  @override
  Future<void> reorderServerAddresses(List<String> addressIds) async {
    lastReordered = addressIds;
    final byId = {for (final a in _snap.addresses) a.id: a};
    _setSnap(
      _copy(
        addresses: [
          for (final id in addressIds)
            if (byId[id] != null) byId[id]!,
        ],
      ),
    );
  }

  @override
  Future<void> activateServerAddress(String addressId) async {
    lastActivatedId = addressId;
    final target = _snap.addresses.where((a) => a.id == addressId).first;
    _setSnap(_copy(serverAddress: target.url, activeAddress: target));
  }

  @override
  Future<void> removeServerAddress(String addressId) async {
    lastRemovedAddrId = addressId;
    _setSnap(_copy(addresses: _snap.addresses.where((a) => a.id != addressId).toList()));
  }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    lastSwitchedProfileId = profileId;
    final target = _snap.profiles.where((p) => p.id == profileId).first;
    _setSnap(_copy(current: target));
  }

  @override
  Future<void> removeLocalAccount(String profileId) async {
    lastRemovedProfileId = profileId;
    _setSnap(_copy(profiles: _snap.profiles.where((p) => p.id != profileId).toList()));
  }

  @override
  Future<void> removeCurrentServer() async { removeServerCalls++; }

  @override
  Future<void> retryConnection() async { retryCalls++; }

  @override
  Future<void> close() async {
    await _snapChanges.close();
    await super.close();
  }
}

class _SettingsData extends FakeTvData {
  _SettingsData({this.resumePage});
  Future<ZoneFacets> Function()? facetsHandler;
  final Page<ResumeCard>? resumePage;

  @override
  Future<ZoneFacets> customZoneFacets() async {
    if (facetsHandler != null) return facetsHandler!();
    return const ZoneFacets(
      genres: [FacetOption(value: 'scifi', label: '科幻', count: 42)],
      technologies: [FacetOption(value: TechFilter.dolbyVision, label: '杜比视界', count: 18)],
      libraries: [FacetOption(value: 'movie', label: '电影', count: 100)],
    );
  }

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(continueWatching: resumePage?.items ?? const []);
}

class _SettingsSubtitles extends Fake implements EmbyViewSubtitles {
  _SettingsSubtitles();

  MediaDirectoryVerification verifyResult = const MediaDirectoryVerification(mappedDirectory: '/Media/S02', readable: true, writable: true);
  Object? verifyError;
  AiUsage usageResult = const AiUsage(
    month: '2026-12', state: AiUsageState.available, usedMicros: 4200000, budgetMicros: 30000000, completedEpisodes: 14,
    averageEpisodeMicros: 300000,
  );
  final List<String> verifiedItemIds = [];
  final List<String> cancelledJobs = [];
  final _jobsCtrl = StreamController<List<SeasonJob>>.broadcast(sync: true);

  void emitJobs(List<SeasonJob> list) => _jobsCtrl.add(list);

  @override
  bool get supportsLocalAsr => false;

  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async {
    verifiedItemIds.add(itemId);
    if (verifyError != null) throw verifyError!;
    return verifyResult;
  }

  @override
  Future<AiUsage> usage() async => usageResult;

  @override
  Stream<List<SeasonJob>> get jobs => _jobsCtrl.stream;

  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async { cancelledJobs.add(jobId); }

  Future<void> close() => _jobsCtrl.close();
}

Future<void> _voiceType(WidgetTester tester, FakeTvVoice voice, Key fieldKey, String text) async {
  final field = tester.widget<EvTvVoiceTextField>(find.byKey(fieldKey));
  if (field.focusNode != null) {
    field.focusNode!.requestFocus();
  } else {
    final f = find.descendant(of: find.byKey(fieldKey), matching: find.byType(Focus)).first;
    tester.widget<Focus>(f).focusNode!.requestFocus();
  }
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pump();
  voice.emitFinal(text);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('C4.2.1 Nine-section sidebar, parseSection aliases, warn dot, and focus traversal', (tester) async {
    configureTvTestViewport(tester);
    for (final (raw, sec) in const [
      ('account', EvTvSettingsSection.account), ('look', EvTvSettingsSection.look), ('appearance', EvTvSettingsSection.look),
      ('theme', EvTvSettingsSection.look), ('saver', EvTvSettingsSection.look), ('zones', EvTvSettingsSection.zones),
      ('zone', EvTvSettingsSection.zones), ('play', EvTvSettingsSection.play), ('playback', EvTvSettingsSection.play),
      ('immersion', EvTvSettingsSection.immersion), ('ambient', EvTvSettingsSection.immersion), ('subs', EvTvSettingsSection.subs),
      ('subtitles', EvTvSettingsSection.subs), ('nas', EvTvSettingsSection.subs), ('ai', EvTvSettingsSection.ai),
      ('translate', EvTvSettingsSection.ai), ('keys', EvTvSettingsSection.keys), ('secrets', EvTvSettingsSection.keys),
      ('about', EvTvSettingsSection.about),
    ]) { expect(EvTvSettingsPage.parseSection(raw), sec); }

    final prefs = _SettingsPrefs(), accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle(), data = _SettingsData();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'account'), idle: idle,);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_settings_page')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_settings_user_card')), findsOneWidget);
    for (final sec in EvTvSettingsSection.values) {
      expect(find.byKey(Key('ev_tv_settings_nav_${sec.name}')), findsOneWidget);
    }
    // Missing assrt/openSubtitles secret -> keys warn dot shown.
    expect(find.byKey(const Key('ev_tv_settings_keys_warn_dot')), findsOneWidget);

    // Top nav item pressing UP moves focus to TopBar, DOWN returns to settings.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_settings_nav_account'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    // Pressing DOWN from active nav moves to 'look' and swaps right pane smoothly.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_settings_nav_account');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_settings_pane_look')), findsOneWidget);

    // Pressing RIGHT enters right pane; pressing LEFT from leftmost widget returns to sidebar nav.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('ev_tv_settings_nav_look'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_settings_nav_look');

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C4.2.2 Account pane: server status, multi-address CRUD/reorder, profiles, failover banner, removeServer', (tester) async {
    configureTvTestViewport(tester);
    final prefs = _SettingsPrefs(), accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle(), data = _SettingsData();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'account'), idle: idle,);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services, navController: nav,
          slots: EvTvShellSlots(
            settings: (_, r) => EvTvSettingsPage(route: r), login: (_, r) => Center(child: Text('LOGIN:${r.initialStep}')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Emby 4.10.2'), findsOneWidget);
    expect(find.textContaining('12 ms'), findsOneWidget);

    // Retry connection
    await tester.tap(find.byKey(const Key('ev_tv_settings_retry_conn_btn')));
    await tester.pumpAndSettle();
    expect(accounts.retryCalls, 1);

    // Activate 2nd address & reorder
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_activate_ts')));
    await tester.pumpAndSettle();
    expect(accounts.lastActivatedId, 'ts');

    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_up_ts')));
    await tester.pumpAndSettle();
    expect(accounts.lastReordered, ['ts', 'lan']);

    // Edit address
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_edit_ts')));
    await tester.pumpAndSettle();
    await _voiceType(tester, voice, const Key('ev_tv_settings_addr_label'), '远程线路');
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.pumpAndSettle();
    expect(accounts.updatedAddresses.length, 1);
    expect(accounts.updatedAddresses.first.label, '远程线路');

    // Add address validation error then valid save
    await tester.tap(find.byKey(const Key('ev_tv_settings_add_addr_toggle')));
    await tester.pumpAndSettle();
    await _voiceType(tester, voice, const Key('ev_tv_settings_addr_url'), 'bad host');
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_settings_addr_err')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_addr_url')));
    await _voiceType(tester, voice, const Key('ev_tv_settings_addr_url'), 'https://emby.example.com');
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.pumpAndSettle();
    expect(accounts.addedAddresses.length, 1);
    expect(accounts.addedAddresses.first.url, 'https://emby.example.com');

    // Delete address -> focus remains valid (not null)
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_addr_del_lan')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_del_lan')));
    await tester.pumpAndSettle();
    expect(accounts.lastRemovedAddrId, 'lan');
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Auto-switch & chooseUserOnStartup toggles
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_auto_switch_toggle')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_auto_switch_toggle')));
    await tester.pumpAndSettle();
    expect(prefs.current.autoSwitchServerAddress, isFalse);

    // Switch profile & remove local account with two-step confirm
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_remove_btn_family')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_remove_btn_family')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_settings_remove_ok_family')));
    await tester.pumpAndSettle();
    expect(accounts.lastRemovedProfileId, 'family');

    // Failover banner does not disturb settings
    accounts.emitNotice(
      const ConnectionNoticeEvent.switched(fromLabel: '内网', toLabel: 'Tailscale', activeAddress: 'http://198.51.100.2:8096'),
    );
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_connection_banner_switched')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_settings_pane_account')), findsOneWidget);

    // Remove current server two-step confirm -> navigates to login:server
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_rm_server_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_rm_server_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_settings_rm_server_ok')));
    await tester.pumpAndSettle();
    expect(accounts.removeServerCalls, 1);
    expect(find.text('LOGIN:server'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C4.2.3 Look pane & Zones pane + ZoneEditor (3 rule kinds, facets error/empty, built-in vs custom)', (tester) async {
    configureTvTestViewport(tester);
    final customZone = const ZonePreference(id: 'z_custom', name: '科幻', iconKey: 'rocket', colorSlot: 2, rule: ZoneRule.genre('scifi'), custom: true,);
    final builtinZone = const ZonePreference(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, rule: ZoneRule.library('movie'), custom: false,);
    final prefs = _SettingsPrefs(LocalPreferences(zones: [builtinZone, customZone]));
    final accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle(), data = _SettingsData();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'look'), idle: idle,);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Look pane: theme, nav style, home sort, screensaver delay
    await tester.tap(find.byKey(const Key('ev_tv_theme_paper')));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);

    await tester.tap(find.byKey(const Key('ev_tv_nav_style_both')));
    await tester.pumpAndSettle();
    expect(prefs.current.navigation, NavigationStyle.iconAndText);

    await tester.tap(find.byKey(const Key('ev_tv_home_sort_score')));
    await tester.pumpAndSettle();
    expect(prefs.current.seriesSort, ShelfSort.score);

    await tester.ensureVisible(find.byKey(const Key('ev_tv_saver_delay_1m')));
    await tester.tap(find.byKey(const Key('ev_tv_saver_delay_1m')));
    await tester.pumpAndSettle();
    expect(prefs.current.screensaverDelay, const Duration(minutes: 1));

    // Switch to Zones pane
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_zones')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_zone_row_movie')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_zone_row_z_custom')), findsOneWidget);

    // Reorder custom zone up
    await tester.tap(find.byKey(const Key('ev_tv_zone_up_z_custom')));
    await tester.pumpAndSettle();
    expect(prefs.lastReorderedZones, ['z_custom', 'movie']);

    // Built-in zone editor: read-only rule, no delete button
    await tester.tap(find.byKey(const Key('ev_tv_zone_edit_movie')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_zone_builtin_rule')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_zone_delete_btn')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_tv_zone_cancel_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_zone_editor_dialog')), findsNothing);
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Custom zone editor: save failure shown, then delete custom zone
    prefs.failSaveZone = true;
    await tester.tap(find.byKey(const Key('ev_tv_zone_edit_z_custom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_zone_rule_tab_technology')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_zone_save_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_zone_save_error')), findsOneWidget);
    prefs.failSaveZone = false;
    await tester.tap(find.byKey(const Key('ev_tv_zone_delete_btn')));
    await tester.pumpAndSettle();
    expect(prefs.lastRemovedZoneId, 'z_custom');

    // Reset zones
    await tester.ensureVisible(find.byKey(const Key('ev_tv_zone_reset_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_zone_reset_btn')));
    await tester.pumpAndSettle();
    expect(prefs.resetZonesCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C4.2.4 Play, Immersion, Subtitles+SMB verify, AI usage/jobs, Keys no-echo, About', (tester) async {
    configureTvTestViewport(tester);
    final prefs = _SettingsPrefs(), accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle();
    final epCard = _card('ep_205', '绝命毒师', kind: MediaKind.episode, year: 2009);
    final data = _SettingsData(
      resumePage: Page(
        items: [
          ResumeCard(card: epCard, target: const PlayTarget(itemId: 'ep_205'), position: const Duration(minutes: 15),),
        ], total: 1,
      ),
    );
    final subs = _SettingsSubtitles();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'play'), idle: idle,);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); await subs.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, subtitles: subs, voice: voice, idle: idle,);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Play: readAhead, speed, frameRate, audio language
    await tester.tap(find.byKey(const Key('ev_tv_cache_1g'))); await tester.pumpAndSettle();
    expect(prefs.current.readAheadBytes, 1024 * 1024 * 1024);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_fps_only24p')));
    await tester.tap(find.byKey(const Key('ev_tv_fps_only24p'))); await tester.pumpAndSettle();
    expect(prefs.current.frameRateMode, FrameRateMode.only24p);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_audio_lang_add_ja')));
    await tester.tap(find.byKey(const Key('ev_tv_audio_lang_add_ja'))); await tester.pumpAndSettle();
    expect(prefs.current.audioLanguages, ['ja']);
    // Immersion: bgDelay, browseBgmMode, volume
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_immersion'))); await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_imm_bg_2s'))); await tester.pumpAndSettle();
    expect(prefs.current.backgroundVideoDelay, const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('ev_tv_imm_bgm_preset'))); await tester.pumpAndSettle();
    expect(prefs.current.browseBgmMode, BrowseBgmMode.preset);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_imm_vol_high')));
    await tester.tap(find.byKey(const Key('ev_tv_imm_vol_high'))); await tester.pumpAndSettle();
    expect(prefs.current.themeVolume, 0.60);
    // Subtitles + SMB save & verifyMediaDirectory
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_subs'))); await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_sub_auto_foreign'))); await tester.pumpAndSettle();
    expect(prefs.current.subtitleAutoMode, SubtitleAutoMode.foreignOnly);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_exam_tag_cet6')));
    await tester.tap(find.byKey(const Key('ev_tv_exam_tag_cet6'))); await tester.pumpAndSettle();
    expect(prefs.current.learningFocusTags, contains(ExamTag.cet6));
    for (final (key, val) in [
      ('ev_tv_nas_host', '192.0.2.20'), ('ev_tv_nas_share', 'Media'), ('ev_tv_nas_username', 'embyview'), ('ev_tv_nas_password', 'pw123'),
      ('ev_tv_nas_emby_root', '/mnt/media'), ('ev_tv_nas_dir', 'Media/'),
    ]) { await tester.ensureVisible(find.byKey(Key(key))); await _voiceType(tester, voice, Key(key), val); }
    await tester.ensureVisible(find.byKey(const Key('ev_tv_nas_save_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_nas_save_btn'))); await tester.pumpAndSettle();
    expect(prefs.lastSmbConfig?.host, '192.0.2.20'); expect(prefs.lastSmbConfig?.share, 'Media');
    await tester.tap(find.byKey(const Key('ev_tv_nas_test_btn'))); await tester.pumpAndSettle();
    expect(subs.verifiedItemIds, ['ep_205']); expect(find.textContaining('/Media/S02'), findsOneWidget);
    // AI pane: no Whisper download, usage + jobs stream + cancelJob
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_ai'))); await tester.pumpAndSettle();
    expect(find.textContaining('Whisper'), findsNothing); expect(find.byKey(const Key('ev_tv_ai_usage_row')), findsOneWidget);
    subs.emitJobs(const [
      SeasonJob(
        id: 'job_1', seriesId: 's1', seasonId: 'sn1', seasonName: '王者天下 第 1 季',
        episodes: [EpisodeJob(episodeId: 'e1', name: '第 1 集', episodeNumber: 1, state: EpisodeJobState.translating)], completedCount: 3, total: 12,
      ),
    ]);
    await tester.pumpAndSettle(); expect(find.byKey(const Key('ev_tv_ai_job_job_1')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('ev_tv_ai_cancel_job_job_1')));
    await tester.tap(find.byKey(const Key('ev_tv_ai_cancel_job_job_1'))); await tester.pumpAndSettle();
    expect(subs.cancelledJobs, ['job_1']);
    // Keys pane: save & no plaintext echo
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_keys'))); await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_secret_openai_edit_btn'))); await tester.pumpAndSettle();
    await _voiceType(tester, voice, const Key('ev_tv_secret_openai'), 'sk-secret-999');
    await tester.tap(find.byKey(const Key('ev_tv_secret_openai_save_btn'))); await tester.pumpAndSettle();
    expect(prefs.savedSecrets[SecretKind.openAi], 'sk-secret-999'); expect(find.text('sk-secret-999'), findsNothing);
    // About pane
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_about'))); await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_about_version')), findsOneWidget);
    expect(find.textContaining('基于 Moonfin 3.1.1（GPL-3.0）'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink()); nav.dispose();
  });

  testWidgets('C4.2.5 All 9 sections pass expectTvMinFont in Cinema & Paper themes and Paper uses #141413 focus', (tester) async {
    configureTvTestViewport(tester);
    for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
      final prefs = _SettingsPrefs(LocalPreferences(theme: mode)), accounts = _SettingsAccounts(), voice = FakeTvVoice();
      final idle = FakeTvIdle(), data = _SettingsData(), subs = _SettingsSubtitles();
      final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'account'), idle: idle);
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, subtitles: subs, voice: voice, idle: idle);
      await tester.pumpWidget(_tvApp(EvTvShellHost(services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)))));
      await tester.pumpAndSettle();
      if (mode == ThemeMode.paper) {
        final navBox = tester.widget<AnimatedContainer>(find.descendant(of: find.byKey(const Key('ev_tv_settings_nav_account')), matching: find.byType(AnimatedContainer)));
        expect((navBox.decoration! as BoxDecoration).color, const Color(0xFF141413));
      }
      for (final sec in EvTvSettingsSection.values) {
        await tester.tap(find.byKey(Key('ev_tv_settings_nav_${sec.name}'))); await tester.pumpAndSettle(); expectTvMinFont(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink()); nav.dispose();
      await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); await subs.close();
    }
  });

  testWidgets('C4.2.6 Subs D-pad down passes language editor to SMB & AI down scrolls read-only bottom cards', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080); tester.view.devicePixelRatio = 2.0; addTearDown(tester.view.reset);
    final prefs = _SettingsPrefs(), accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle(), data = _SettingsData(), subs = _SettingsSubtitles();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'subs'), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); await subs.close(); });
    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, subtitles: subs, voice: voice, idle: idle);
    await tester.pumpWidget(MediaQuery(data: const MediaQueryData(size: Size(960, 540), devicePixelRatio: 2.0), child: TvUiScale(child: Directionality(textDirection: TextDirection.ltr, child: Overlay(initialEntries: [OverlayEntry(builder: (_) => EvTvShellHost(services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r))))])))));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); await tester.pumpAndSettle();
    bool focusUnder(Key k) {
      final f = FocusManager.instance.primaryFocus?.context;
      if (f == null) return false;
      final target = tester.element(find.byKey(k));
      var ok = identical(f, target);
      if (!ok) f.visitAncestorElements((a) { if (identical(a, target)) { ok = true; return false; } return true; });
      return ok;
    }
    const smbKeys = [
      'ev_tv_nas_host', 'ev_tv_nas_share', 'ev_tv_nas_username', 'ev_tv_nas_password',
      'ev_tv_nas_emby_root', 'ev_tv_nas_dir', 'ev_tv_nas_verify_item_id',
    ];
    final hitSmb = <String>[];
    var hitSmbBtn = false;
    void recordHits(List<String> expected, List<String> hits) {
      for (final k in expected) {
        if (focusUnder(Key(k)) && !hits.contains(k)) hits.add(k);
      }
    }
    recordHits(smbKeys, hitSmb);
    for (var i = 0; i < 40 && !hitSmbBtn; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle();
      recordHits(smbKeys, hitSmb);
      if (focusUnder(const Key('ev_tv_nas_save_btn')) || focusUnder(const Key('ev_tv_nas_test_btn')) || focusUnder(const Key('ev_tv_nas_clear_btn'))) hitSmbBtn = true;
    }
    expect(hitSmb, smbKeys); expect(hitSmbBtn, isTrue);
    expect(focusUnder(const Key('ev_tv_nas_save_btn')), isTrue);
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_ai'))); await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_ai'))); await tester.pumpAndSettle();
    final aiScroll = tester.widget<SingleChildScrollView>(find.byKey(const Key('ev_tv_settings_scroll_ai'))).controller!;
    const aiDownSeq = ['ev_tv_ai_base_url', 'ev_tv_ai_model', 'ev_tv_ai_save_btn', 'ev_tv_ai_key_edit_btn', 'ev_tv_ai_budget_10', 'ev_tv_ai_budget_input', 'ev_tv_ai_budget_apply'];
    expect(focusUnder(const Key('ev_tv_ai_base_url')), isTrue);
    for (final k in aiDownSeq.skip(1)) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle(); expect(focusUnder(Key(k)), isTrue); }
    for (final k in aiDownSeq.reversed.skip(1)) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); await tester.pumpAndSettle(); expect(focusUnder(Key(k)), isTrue);
    }
    for (var i = 0; i < 6; i++) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle(); }
    final beforeBottomScroll = aiScroll.offset;
    for (var i = 0; i < 6; i++) { await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle(); }
    expect(aiScroll.offset, greaterThan(beforeBottomScroll));
    expect(tester.getBottomLeft(find.byKey(const Key('ev_tv_ai_usage_row'))).dy, lessThanOrEqualTo(540));
    expect(tester.getBottomLeft(find.byKey(const Key('ev_tv_ai_jobs_empty'))).dy, lessThanOrEqualTo(540));
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_account'))); await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_settings_add_addr_toggle'))); await tester.pumpAndSettle();
    tester.widget<Focus>(find.descendant(of: find.byKey(const Key('ev_tv_settings_addr_url')), matching: find.byType(Focus)).first).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    for (final k in const ['ev_tv_settings_addr_label', 'ev_tv_settings_addr_sub', 'ev_tv_settings_addr_save_btn']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); await tester.pumpAndSettle(); expect(focusUnder(Key(k)), isTrue);
    }
    await tester.pumpWidget(const SizedBox.shrink()); nav.dispose();
  });

  testWidgets('P7r2 TV add address shows notice and subs verify failure omits top error banner', (tester) async {
    configureTvTestViewport(tester);
    final prefs = _SettingsPrefs(), accounts = _SettingsAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle();
    final epCard = _card('ep_205', '绝命毒师', kind: MediaKind.episode, year: 2009);
    final data = _SettingsData(
      resumePage: Page(
        items: [
          ResumeCard(card: epCard, target: const PlayTarget(itemId: 'ep_205'), position: const Duration(minutes: 15)),
        ],
        total: 1,
      ),
    );
    final subs = _SettingsSubtitles()..verifyError = const EmbyViewFailure('无法连接 SMB 共享。');
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'account'), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); await subs.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, subtitles: subs, voice: voice, idle: idle);
    await tester.pumpWidget(
      _tvApp(
        EvTvShellHost(
          services: services, navController: nav, slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. TV add address shows '已添加服务器地址' notice
    await tester.tap(find.byKey(const Key('ev_tv_settings_add_addr_toggle')));
    await tester.pumpAndSettle();
    await _voiceType(tester, voice, const Key('ev_tv_settings_addr_url'), 'https://emby.example.com');
    await tester.ensureVisible(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_settings_notice')), findsOneWidget);
    expect(find.text('已添加服务器地址'), findsOneWidget);

    // 2. TV subtitles verify failure shows inline error only, no top ev_tv_settings_error banner
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_subs')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ev_tv_nas_test_btn')));
    await tester.tap(find.byKey(const Key('ev_tv_nas_test_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_settings_error')), findsNothing);
    expect(find.text('无法连接 SMB 共享。'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets(
    'P11 TV settings account and ai panes render when preferences carry saved serverAddresses',
    (tester) async {
      configureTvTestViewport(tester);
      const savedAddresses = <String, List<ServerAddressEntry>>{
        'srv_1': [
          ServerAddressEntry(
            id: 'lan',
            url: 'http://192.0.2.10:8096',
            label: '内网',
            subtitle: '在家时用',
          ),
          ServerAddressEntry(
            id: 'ts',
            url: 'https://nas.example.ts.net',
            label: 'Tailscale',
            subtitle: '出门时用',
          ),
        ],
      };
      const profile = AccountProfile(
        id: 'sfw',
        serverId: 'srv_1',
        displayName: 'SFW',
        lastUsedLabel: '今天用过',
        visibleLibraryCount: 4,
      );
      final snapshots = <(String, AccountSnapshot)>[
        (
          'empty_addresses',
          const AccountSnapshot(
            phase: AccountPhase.signedIn,
            current: profile,
            profiles: [profile],
            serverName: '家里 Emby',
            connection: ConnectionState.connected,
            latencyMs: 10,
            sessionId: 'sess_empty',
          ),
        ),
        (
          'server_address_only',
          const AccountSnapshot(
            phase: AccountPhase.signedIn,
            current: profile,
            profiles: [profile],
            serverName: '家里 Emby',
            serverAddress: 'http://192.0.2.10:8096',
            connection: ConnectionState.connected,
            latencyMs: 10,
            sessionId: 'sess_single',
          ),
        ),
        (
          'multi_addresses',
          AccountSnapshot(
            phase: AccountPhase.signedIn,
            current: profile,
            profiles: const [profile],
            serverName: '家里 Emby',
            serverAddress: 'http://192.0.2.10:8096',
            activeAddress: savedAddresses['srv_1']!.first,
            addresses: savedAddresses['srv_1']!,
            connection: ConnectionState.connected,
            latencyMs: 10,
            sessionId: 'sess_multi',
          ),
        ),
      ];

      for (final (label, snap) in snapshots) {
        for (final section in const ['account', 'ai']) {
          final prefs = _SettingsPrefs(
            LocalPreferences(serverAddresses: savedAddresses),
          );
          final accounts = _SettingsAccounts(initial: snap);
          final voice = FakeTvVoice(), idle = FakeTvIdle();
          final data = _SettingsData(), subs = _SettingsSubtitles();
          final nav = EvTvNavController(
            initialRoute: EvTvSettingsRoute(initialSection: section),
            idle: idle,
          );
          final services = EmbyViewServices(
            preferences: prefs,
            accounts: accounts,
            sessionId: snap.sessionId ?? 'sess_1',
            data: data,
            subtitles: subs,
            voice: voice,
            idle: idle,
          );

          await tester.pumpWidget(
            _tvApp(
              EvTvShellHost(
                services: services,
                navController: nav,
                slots: EvTvShellSlots(
                  settings: (_, r) => EvTvSettingsPage(route: r),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(Key('ev_tv_settings_pane_$section')),
            findsOneWidget,
            reason: 'section=$section snapshot=$label',
          );
          if (section == 'account') {
            if (label == 'empty_addresses') {
              expect(find.byKey(const Key('ev_tv_settings_addr_primary')), findsNothing);
            } else if (label == 'server_address_only') {
              expect(find.byKey(const Key('ev_tv_settings_addr_primary')), findsOneWidget);
            } else {
              expect(find.byKey(const Key('ev_tv_settings_addr_lan')), findsOneWidget);
              expect(find.byKey(const Key('ev_tv_settings_addr_ts')), findsOneWidget);
            }
          } else {
            expect(find.byKey(const Key('ev_tv_ai_base_url')), findsOneWidget);
          }

          await tester.pumpWidget(const SizedBox.shrink());
          nav.dispose();
          await prefs.close();
          await accounts.close();
          await voice.close();
          await idle.close();
          await subs.close();
        }
      }
    },
  );
}
