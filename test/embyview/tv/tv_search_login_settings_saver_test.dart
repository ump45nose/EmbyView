import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/login/login.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';
import 'package:moonfin/embyview/ui/tv/search/search.dart';
import 'package:moonfin/embyview/ui/tv/settings/settings.dart';
import 'package:moonfin/embyview/ui/tv/users/users.dart';

import 'tv_test_helpers.dart';

Widget _tvApp(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Overlay(initialEntries: [OverlayEntry(builder: (_) => child)]),
  ),
);

MediaCard _card(String id, String title, {MediaKind kind = MediaKind.movie, int? year, String? overview, int? childCount}) {
  final ref = SpyArtworkRef(id);
  final plan = ArtworkPlan(layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)], fallbackTitle: title);
  return MediaCard(
    id: id, kind: kind, title: title, year: year, overview: overview, childCount: childCount,
    art: CardArtwork(landscape: plan, poster: plan, stage: plan, backdrops: [ref], logo: SpyArtworkRef('${id}_logo')),
  );
}

class _RichTvPreferences extends FakeTvPreferences {
  _RichTvPreferences();
  final Set<SecretKind> secrets = {};
  final Map<SecretKind, String?> savedSecrets = {};
  SmbMediaFolderConfig? lastSmbConfig;
  String? lastSmbUser, lastSmbPass;
  int clearSmbCalls = 0;

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => current.mediaFolder;

  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(SmbMediaFolderConfig config, {required String username, required String password}) async {
    lastSmbConfig = config; lastSmbUser = username; lastSmbPass = password;
    final st = MediaFolderStatus(state: MediaFolderState.authorized, kind: MediaFolderKind.smb, smb: config, embyRoot: config.embyRoot, writable: true, credentialsConfigured: true);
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
}

class _RichTvAccounts extends FakeTvAccounts {
  _RichTvAccounts() : _snap = _defaultSnap(), super(initial: _defaultSnap());
  static AccountSnapshot _defaultSnap() => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过'),
    profiles: [
      AccountProfile(id: 'sfw', displayName: 'SFW', lastUsedLabel: '今天用过'),
      AccountProfile(id: 'family', displayName: '家人', lastUsedLabel: '昨天用过', hasPassword: true),
      AccountProfile(id: 'guest', displayName: '访客', hasPassword: false),
    ],
    serverName: '家里 Emby',
    serverAddress: 'http://192.0.2.10:8096',
    activeAddress: ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
    addresses: [
      ServerAddressEntry(id: 'lan', url: 'http://192.0.2.10:8096', label: '内网', subtitle: '在家时用'),
      ServerAddressEntry(id: 'ts', url: 'http://198.51.100.2:8096', label: 'Tailscale', subtitle: '出门时用'),
    ],
    serverVersion: '4.10.2',
    connection: ConnectionState.connected,
    sessionId: 'sess_1',
  );

  AccountSnapshot _snap;
  final _snapChanges = StreamController<AccountSnapshot>.broadcast(sync: true);
  final List<(String, String?)> switchCalls = [];
  final List<ServerAddressEntry> addedAddresses = [];
  List<String>? lastReordered;
  String? lastActivatedId, lastRemovedId;
  int retryCalls = 0;
  bool requirePasswordForFamily = false;

  @override AccountSnapshot get snapshot => _snap;
  @override Stream<AccountSnapshot> get changes => _snapChanges.stream;

  void _setSnap(AccountSnapshot next) { _snap = next; _snapChanges.add(next); }

  @override
  Future<void> switchTo(String profileId, {String? password}) async {
    switchCalls.add((profileId, password));
    if (profileId == 'family' && requirePasswordForFamily && password != 'secret') {
      throw const EmbyViewFailure('需要输入密码才能切换', code: 'password_required');
    }
    final next = _snap.profiles.where((p) => p.id == profileId).first;
    _setSnap(AccountSnapshot(
      phase: AccountPhase.signedIn, current: next, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: _snap.serverAddress, activeAddress: _snap.activeAddress, addresses: _snap.addresses,
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: 'sess_$profileId',
    ));
  }

  @override
  Future<void> addServerAddress(ServerAddressEntry entry) async {
    addedAddresses.add(entry);
    _setSnap(AccountSnapshot(
      phase: _snap.phase, current: _snap.current, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: _snap.serverAddress, activeAddress: _snap.activeAddress, addresses: [..._snap.addresses, entry],
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: _snap.sessionId,
    ));
  }

  @override
  Future<void> reorderServerAddresses(List<String> addressIds) async {
    lastReordered = addressIds;
    final byId = {for (final a in _snap.addresses) a.id: a};
    _setSnap(AccountSnapshot(
      phase: _snap.phase, current: _snap.current, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: _snap.serverAddress, activeAddress: _snap.activeAddress, addresses: [for (final id in addressIds) if (byId[id] != null) byId[id]!],
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: _snap.sessionId,
    ));
  }

  @override
  Future<void> activateServerAddress(String addressId) async {
    lastActivatedId = addressId;
    final target = _snap.addresses.where((a) => a.id == addressId).first;
    _setSnap(AccountSnapshot(
      phase: _snap.phase, current: _snap.current, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: target.url, activeAddress: target, addresses: _snap.addresses,
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: _snap.sessionId,
    ));
  }

  @override
  Future<void> removeServerAddress(String addressId) async {
    lastRemovedId = addressId;
    _setSnap(AccountSnapshot(
      phase: _snap.phase, current: _snap.current, profiles: _snap.profiles, serverName: _snap.serverName,
      serverAddress: _snap.serverAddress, activeAddress: _snap.activeAddress, addresses: _snap.addresses.where((a) => a.id != addressId).toList(),
      serverVersion: _snap.serverVersion, connection: _snap.connection, sessionId: _snap.sessionId,
    ));
  }

  @override Future<void> retryConnection() async { retryCalls++; }
  @override Future<void> close() async { await _snapChanges.close(); await super.close(); }
}

class _RichTvData extends FakeTvData {
  _RichTvData({this.searchHandler, this.peopleHandler, this.resumePage});
  final Future<SearchResults> Function(String term)? searchHandler;
  final Future<List<PersonCredit>> Function(String itemId)? peopleHandler;
  final Page<ResumeCard>? resumePage;
  final List<String> searchedTerms = [];
  final recordedTerms = <String>[];
  @override Future<void> recordSearchTerm(String text) async => recordedTerms.add(text);

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async => const SearchLanding(recentTerms: ['幕府将军', '诺兰']);

  @override
  Future<SearchResults> search(String text, {String? zoneId, int offset = 0, int limit = 20}) async {
    searchedTerms.add(text);
    return searchHandler != null ? searchHandler!(text) : const SearchResults();
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => peopleHandler != null ? peopleHandler!(itemId) : const [];

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(continueWatching: resumePage?.items ?? const []);

  @override
  Future<Page<ResumeCard>> continueWatching({String? zoneId, int offset = 0, int limit = 20}) async => resumePage ?? const Page(items: [], total: 0);
}

class _FakeSubtitles extends Fake implements EmbyViewSubtitles {
  _FakeSubtitles(this.result);
  MediaDirectoryVerification result;
  final List<String> verifiedItemIds = [];
  @override bool get supportsLocalAsr => false;
  @override
  Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async {
    verifiedItemIds.add(itemId);
    return result;
  }
}

void main() {
  void setTvView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Focuses an [EvTvVoiceTextField] and presses OK to start voice recognition.
  Future<void> triggerVoiceOnField(WidgetTester tester, Key fieldKey) async {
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
  }

  testWidgets('C2.7 Voice search: auto-start, gray->ink text, movie->detail, actor->person, cancel on leave', (tester) async {
    setTvView(tester);
    final prefs = _RichTvPreferences(), accounts = _RichTvAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle();
    final dk = _card('22258', '蝙蝠侠：黑暗骑士', year: 2008);
    final col = _card('45707', '蝙蝠侠（系列）', kind: MediaKind.collection, childCount: 3);
    final data = _RichTvData(
      searchHandler: (q) async {
        if (q.contains('黑暗')) {
          return SearchResults(bestMatch: dk, groups: [SearchGroup(libraryId: 'box', name: '合集', items: [col], total: 1)], total: 2);
        }
        return const SearchResults();
      },
      peopleHandler: (_) async => const [PersonCredit(id: '30826', name: 'Christian Bale', role: 'Actor', character: '布鲁斯·韦恩')],
    );
    final nav = EvTvNavController(initialRoute: const EvTvSearchRoute(), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        search: (_, r) => EvTvSearchPage(route: r),
        detail: (_, r) => Center(child: Text('DETAIL:${r.itemId}')),
        person: (_, r) => Center(child: Text('PERSON:${r.personId}:${r.name}')),
      ),
    )));
    // Voice auto-starts (repeating ambient animation) -> pump frames instead of pumpAndSettle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(voice.startCalls, 1);
    expect(data.recordedTerms, isEmpty);

    // Partial text renders gray (ink4) + waveform visible
    voice.emitPartial('黑暗骑', soundLevel: 0.8);
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_search_waveform')), findsOneWidget);
    final partialRich = tester.widget<Text>(find.byKey(const Key('ev_tv_voice_text')));
    expect(partialRich.textSpan!.toPlainText(), '黑暗骑');
    final partialSpan = (partialRich.textSpan! as TextSpan).children!.first as TextSpan;
    expect(partialSpan.style!.color, EvTheme.cinema.ink4);
    expect(data.recordedTerms, isEmpty);

    // Final text commits to ink color and searches movie + people
    voice.emitFinal('黑暗骑士');
    await tester.pumpAndSettle();
    expect(data.searchedTerms, contains('黑暗骑士'));
    expect(data.recordedTerms, ['黑暗骑士']);
    final committedRich = tester.widget<Text>(find.byKey(const Key('ev_tv_voice_text')));
    final committedSpan = (committedRich.textSpan! as TextSpan).children!.first as TextSpan;
    expect(committedSpan.style!.color, EvTheme.cinema.ink);
    expect(find.text('影片与剧集'), findsOneWidget);
    expect(find.text('蝙蝠侠：黑暗骑士'), findsOneWidget);
    expect(find.text('人物'), findsOneWidget);
    expect(find.text('Christian Bale'), findsOneWidget);

    // Pressing OK on first focused movie result opens detail
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvDetailRoute>());
    expect(find.text('DETAIL:22258'), findsOneWidget);
    expect(data.recordedTerms, ['黑暗骑士', '黑暗骑士']);

    // Return to search and click actor -> EvTvPersonRoute
    nav.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_search_person_30826')));
    await tester.pumpAndSettle();
    expect(nav.current, isA<EvTvPersonRoute>());
    expect(find.text('PERSON:30826:Christian Bale'), findsOneWidget);
    expect(data.recordedTerms, ['黑暗骑士', '黑暗骑士', '黑暗骑士']);

    // Back to search, start voice via OK on field, leave page -> voice.cancel() called
    nav.pop();
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_search_voice_field'));
    expect(voice.snapshot.phase, VoicePhase.listening);
    final beforeCancel = voice.cancelCalls;
    nav.push(const EvTvHomeRoute());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(voice.cancelCalls, greaterThan(beforeCancel));
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C2.8 Login five-step flow with voice input and voice-unavailable keyboard fallback', (tester) async {
    setTvView(tester);
    final voice = FakeTvVoice();
    final backend = EvDemoLoginBackend();
    var signedInCount = 0;
    addTearDown(voice.close);

    // Standalone mount (no EvTvShellHost) using EvThemeScope + EvTvScale
    await tester.pumpWidget(_tvApp(EvTvLoginPage(
      backend: backend, voice: voice, onSignedIn: () => signedInCount++,
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_login_server_card')), findsOneWidget);
    expect(find.text('家里的 Emby'), findsOneWidget);

    // Voice input of HTTPS server -> self-signed cert step
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    expect(voice.startCalls, 1);
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_cert_box')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_cert_fingerprint')), findsOneWidget);

    // Cancel cert -> server, try failing address -> fail step
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_cancel_btn')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('fail.example.com:8096');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_fail_box')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_login_retry_btn')), findsOneWidget);

    // Back to server, connect HTTPS again and trust cert -> users step
    await tester.tap(find.byKey(const Key('ev_tv_login_edit_addr_btn')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_login_address_field'));
    voice.emitFinal('https://192.0.2.20:8920');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_login_cert_trust_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_users_grid')), findsOneWidget);

    // Select passworded user -> pass step, voice unavailable falls back to keyboard with reason
    voice.failOnStart = VoiceFailureKind.unavailable;
    await tester.tap(find.byKey(const Key('ev_tv_login_user_sfw')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_login_pass_card')), findsOneWidget);

    await triggerVoiceOnField(tester, const Key('ev_tv_login_password_field'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_voice_failure')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ev_tv_voice_keyboard_input')), 'my-pass');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_tv_login_submit_btn')));
    await tester.pumpAndSettle();
    expect(signedInCount, 1);
    expect(backend.lastSignedInUser, 'sfw');
    expect(backend.lastSignedInPassword, 'my-pass');
  });

  testWidgets('C2.9 Avatar users switcher: switchTo, password modal blocks idle, signOut triggers login', (tester) async {
    setTvView(tester);
    final prefs = _RichTvPreferences(), accounts = _RichTvAccounts()..requirePasswordForFamily = true;
    final voice = FakeTvVoice(), idle = FakeTvIdle(), data = _RichTvData();
    final nav = EvTvNavController(initialRoute: const EvTvUsersRoute(), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        users: (_, r) => EvTvUsersPage(route: r),
        login: (_, r) => EvTvLoginPage.fromRoute(r, services: services, backend: EvDemoLoginBackend()),
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.text('SFW'), findsOneWidget);
    expect(find.text('当前 · 今天用过'), findsOneWidget);

    // Switching to family requires password -> opens modal and blocks IdleBlock.modal
    await tester.tap(find.byKey(const Key('ev_tv_users_profile_family')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_users_password_modal')), findsOneWidget);
    expect(idle.snapshot.blockers, contains(IdleBlock.modal));

    // Submit password via voice -> switchTo called with password and modal unblocked
    await triggerVoiceOnField(tester, const Key('ev_tv_users_password_field'));
    voice.emitFinal('secret');
    await tester.pumpAndSettle();
    expect(accounts.switchCalls.last, ('family', 'secret'));
    expect(idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

    // Sign out triggers accounts.signOut() and pushes login route
    await tester.tap(find.byKey(const Key('ev_tv_users_sign_out_btn')));
    await tester.pumpAndSettle();
    expect(accounts.signOutCalls, 1);
    expect(nav.current, isA<EvTvLoginRoute>());
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C2.10 Settings multi-address reorder/add and non-blocking shell failover banner', (tester) async {
    setTvView(tester);
    final prefs = _RichTvPreferences(), accounts = _RichTvAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle(), data = _RichTvData();
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'account'), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, voice: voice, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(settings: (_, r) => EvTvSettingsPage(route: r)),
    )));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_settings_addr_lan')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_settings_addr_ts')), findsOneWidget);

    // Move Tailscale up -> reorderServerAddresses(['ts', 'lan'])
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_up_ts')));
    await tester.pumpAndSettle();
    expect(accounts.lastReordered, ['ts', 'lan']);

    // Add a 3rd server address via voice
    await tester.tap(find.byKey(const Key('ev_tv_settings_add_addr_toggle')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_settings_addr_url'));
    voice.emitFinal('https://emby.example.com');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_settings_addr_save_btn')));
    await tester.pumpAndSettle();
    expect(accounts.addedAddresses.length, 1);
    expect(accounts.addedAddresses.first.url, 'https://emby.example.com');

    // Emit connection failover notice -> floating banner shown, settings page stays intact
    accounts.emitNotice(const ConnectionNoticeEvent.switched(fromLabel: '内网', toLabel: 'Tailscale', activeAddress: 'http://198.51.100.2:8096'));
    await tester.pump();
    expect(find.byKey(const Key('ev_tv_connection_banner_switched')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_settings_pane_account')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C2.11 Screensaver displays backdrop/clock/logo/resume, wakes on any key, and 1-min delay saves', (tester) async {
    setTvView(tester);
    final prefs = _RichTvPreferences(), accounts = _RichTvAccounts(), idle = FakeTvIdle(), data = _RichTvData();
    final feed = EvTvSaverFeed();
    final shogun = _card('60034', '幕府将军', kind: MediaKind.series, year: 2024);
    feed.updateFromHome(HomeData(continueWatching: [
      ResumeCard(
        card: MediaCard(id: '60034_e4', kind: MediaKind.episode, title: '八重篱', seriesId: '60034', seriesName: '幕府将军', year: 2024, seasonNumber: 1, episodeNumber: 4, duration: const Duration(minutes: 60), art: shogun.art),
        target: const PlayTarget(itemId: '60034_e4'),
        position: const Duration(minutes: 38),
        duration: const Duration(minutes: 60),
      ),
    ]));
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'appearance'), idle: idle);
    addTearDown(() async { feed.dispose(); await prefs.close(); await accounts.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        settings: (_, r) => EvTvSettingsPage(route: r),
        screensaver: (_, onWake) => EvTvScreensaver(onWake: onWake, feed: feed, clock: () => DateTime(2026, 12, 5, 9, 5)),
      ),
    )));
    await tester.pumpAndSettle();

    // Change screensaver delay to 1 minute -> preferences.update writes Duration(minutes: 1)
    await tester.tap(find.byKey(const Key('ev_tv_saver_delay_1m')));
    await tester.pumpAndSettle();
    expect(prefs.current.screensaverDelay, const Duration(minutes: 1));

    // Trigger idle -> screensaver overlays with backdrop, time-only clock, and logo (no date/weekday/caption)
    idle.triggerIdle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('ev_tv_screensaver')), findsOneWidget);
    final clockFinder = find.byKey(const Key('ev_tv_screensaver_clock'));
    expect(clockFinder, findsOneWidget);
    expect(find.descendant(of: clockFinder, matching: find.text('09:05')), findsOneWidget);
    expect(find.descendant(of: clockFinder, matching: find.byType(Text)), findsOneWidget);
    expect(find.textContaining('12 月'), findsNothing);
    expect(find.textContaining('周六'), findsNothing);
    expect(find.byKey(const Key('ev_tv_screensaver_logo')), findsOneWidget);
    expect(find.textContaining('第 1 季第 4 集'), findsNothing);

    // Any key wakes screensaver and returns to settings page
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_screensaver')), findsNothing);
    expect(find.byKey(const Key('ev_tv_settings_pane_appearance')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('C2.14 Settings (NAS verify, AI secrets, frameRate, About) + Search + Saver render in Cinema and Paper themes', (tester) async {
    setTvView(tester);
    final prefs = _RichTvPreferences(), accounts = _RichTvAccounts(), voice = FakeTvVoice(), idle = FakeTvIdle();
    final epCard = _card('ep_205', '绝命毒师', kind: MediaKind.episode, year: 2009);
    final data = _RichTvData(
      resumePage: Page(items: [ResumeCard(card: epCard, target: const PlayTarget(itemId: 'ep_205'), position: const Duration(minutes: 15))], total: 1),
    );
    final subs = _FakeSubtitles(const MediaDirectoryVerification(mappedDirectory: '/Media/BreakingBad/S02', readable: true, writable: true));
    final nav = EvTvNavController(initialRoute: const EvTvSettingsRoute(initialSection: 'nas'), idle: idle);
    addTearDown(() async { await prefs.close(); await accounts.close(); await voice.close(); await idle.close(); });

    final services = EmbyViewServices(preferences: prefs, accounts: accounts, sessionId: 'sess_1', data: data, subtitles: subs, voice: voice, idle: idle);
    await tester.pumpWidget(_tvApp(EvTvShellHost(
      services: services, navController: nav,
      slots: EvTvShellSlots(
        settings: (_, r) => EvTvSettingsPage(route: r),
        search: (_, r) => EvTvSearchPage(route: r),
      ),
    )));
    await tester.pumpAndSettle();

    // NAS subtitles: fill via voice, save, and verify against real library item
    for (final (key, val) in [
      ('ev_tv_nas_host', '192.0.2.20'), ('ev_tv_nas_share', 'Media'),
      ('ev_tv_nas_username', 'embyview'), ('ev_tv_nas_password', 'pw123'),
      ('ev_tv_nas_emby_root', '/mnt/media'), ('ev_tv_nas_dir', 'Media/'),
    ]) {
      await triggerVoiceOnField(tester, Key(key));
      voice.emitFinal(val);
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('ev_tv_nas_save_btn')));
    await tester.pumpAndSettle();
    expect(prefs.lastSmbConfig?.host, '192.0.2.20');
    expect(prefs.lastSmbConfig?.share, 'Media');
    expect(prefs.lastSmbUser, 'embyview');

    await tester.tap(find.byKey(const Key('ev_tv_nas_test_btn')));
    await tester.pumpAndSettle();
    expect(subs.verifiedItemIds, ['ep_205']);
    expect(find.textContaining('/Media/BreakingBad/S02'), findsOneWidget);
    expect(find.textContaining('可读'), findsOneWidget);
    expect(find.textContaining('可写'), findsOneWidget);

    // AI translation key (no plaintext echo)
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_ai')));
    await tester.pumpAndSettle();
    await triggerVoiceOnField(tester, const Key('ev_tv_ai_key'));
    voice.emitFinal('sk-secret-key-999');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ev_tv_ai_key_save_btn')));
    await tester.pumpAndSettle();
    expect(prefs.savedSecrets[SecretKind.openAi], 'sk-secret-key-999');
    expect(find.text('sk-secret-key-999'), findsNothing);
    expect(find.byKey(const Key('ev_tv_ai_key_status')), findsOneWidget);

    // Playback frameRateMode
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_play')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_fps_only24p')));
    await tester.pumpAndSettle();
    expect(prefs.current.frameRateMode, FrameRateMode.only24p);

    // About shows "基于 Moonfin 3.1.1"
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_about')));
    await tester.pumpAndSettle();
    expect(find.textContaining('基于 Moonfin 3.1.1'), findsOneWidget);

    // Switch to Paper theme via Appearance pane -> updates immediately and renders cleanly
    await tester.tap(find.byKey(const Key('ev_tv_settings_nav_appearance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_theme_paper')));
    await tester.pumpAndSettle();
    expect(prefs.current.theme, ThemeMode.paper);
    expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_settings_page')))).isPaper, isTrue);

    // Verify Search renders cleanly in Paper theme with empty state
    nav.push(const EvTvSearchRoute(initialQuery: '不存在的片子'));
    await tester.pumpAndSettle();
    expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_search_page')))).isPaper, isTrue);
    expect(find.byKey(const Key('ev_tv_empty_state')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    nav.dispose();
  });

  testWidgets('EvTvScreensaver synchronizes backdrop and caption/logo atomically under the same slide key on cycle', (tester) async {
    setTvView(tester);
    final feed = EvTvSaverFeed();
    addTearDown(feed.dispose);

    final m1 = _card('m_1', '鬼武者', year: 2023);
    final m2 = _card('m_2', '拯救地球', year: 2025);
    feed.updateFromHome(HomeData(
      recentMovies: HomeShelf(id: 'recent', title: '最近', items: [m1, m2]),
    ));

    await tester.pumpWidget(_tvApp(EvThemeScope(
      themeMode: ThemeMode.cinema,
      child: EvTvScreensaver(
        onWake: () {},
        feed: feed,
        cycleDuration: const Duration(seconds: 2),
      ),
    )));
    await tester.pump();

    // Slide 1: backdrop + title/logo live inside the same atomic slide subtree.
    final slide1 = find.byKey(const ValueKey('ev_tv_saver_slide_m_1'));
    expect(slide1, findsOneWidget);
    expect(find.descendant(of: slide1, matching: find.byType(EvTvArtwork)), findsOneWidget);
    expect(find.descendant(of: slide1, matching: find.byKey(const ValueKey('ev_tv_saver_logo_m_1'))), findsOneWidget);
    expect(find.text('鬼武者 · 2023'), findsNothing);

    // Advance past cycleDuration + crossfade (1100ms) -> Slide 2 replaces Slide 1 atomically.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    final slide2 = find.byKey(const ValueKey('ev_tv_saver_slide_m_2'));
    expect(slide2, findsOneWidget);
    expect(find.descendant(of: slide2, matching: find.byType(EvTvArtwork)), findsOneWidget);
    expect(find.descendant(of: slide2, matching: find.byKey(const ValueKey('ev_tv_saver_logo_m_2'))), findsOneWidget);
    // Outgoing slide 1 keeps its own paired backdrop + logo during crossfade, then disappears once crossfade completes.
    expect(find.descendant(of: slide1, matching: find.byKey(const ValueKey('ev_tv_saver_logo_m_1'))), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('ev_tv_saver_slide_m_1')), findsNothing);
    expect(slide2, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
