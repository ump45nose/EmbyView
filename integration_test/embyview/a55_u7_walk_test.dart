import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart' show buildStageFourTestShell;
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

String _readEnv(String key, String compileTimeValue) {
  if (compileTimeValue.isNotEmpty) return compileTimeValue;
  return Platform.environment[key] ?? '';
}

const _kEnvUrl = String.fromEnvironment('EMBY_DEV_URL');
const _kEnvUser = String.fromEnvironment('EMBY_DEV_USERNAME');
const _kEnvPass = String.fromEnvironment('EMBY_DEV_PASSWORD');

class _MemoryPrefs implements EmbyViewPreferences {
  _MemoryPrefs(this._cur);
  LocalPreferences _cur;
  final _ctrl = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _cur;
  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;
  @override
  Future<void> update(LocalPreferences next) async {
    _cur = next;
    _ctrl.add(next);
  }

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => _cur.mediaFolder;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<void> close() => _ctrl.close();
}

class _MemoryAccounts implements EmbyViewAccounts {
  _MemoryAccounts(AccountProfile profile, String sessionId)
      : _snap = AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: profile,
          profiles: [profile],
          sessionId: sessionId,
        );

  final AccountSnapshot _snap;
  final _c = StreamController<AccountSnapshot>.broadcast();
  final _n = StreamController<ConnectionNoticeEvent>.broadcast();

  @override
  AccountSnapshot get snapshot => _snap;
  @override
  Stream<AccountSnapshot> get changes => _c.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => _n.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<void> close() async {
    await _c.close();
    await _n.close();
  }
}

Future<void> _pumpWait(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  Duration step = const Duration(milliseconds: 100),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(step);
    if (condition()) return;
  }
}

Future<void> _settle(WidgetTester tester, [int ms = 250]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

const _kGenericFocusLabels = {
  'ev_interactive',
  'ev_stage4_scope',
  'ev_side_rail_scope',
  'ev_button',
  'ev_icon_button',
  'ev_toggle_icon_button',
};

const _kContainerKeys = {
  'ev_hero',
  'ev_hero_actions',
  'ev_detail_actions',
  'ev_detail_people_shelf',
  'ev_detail_franchise_shelf',
  'ev_person_page',
  'ev_person_scroller',
  'ev_collection_page',
  'ev_collection_scroller',
  'ev_collection_hero',
  'ev_collection_order_section',
  'ev_collection_horizontal_track',
  'ev_collection_grid',
  'ev_wall_scroll_view',
  'ev_wall_grid',
  'ev_search_scroller',
  'ev_search_field',
  'ev_search_landing',
  'ev_search_results',
  'ev_downloads_scroll',
  'ev_downloads_storage',
  'ev_vocab_page',
  'ev_avatar_menu',
  'ev_settings_pane_switcher',
};

/// Resolves the nearest readable identifier (`ValueKey<String>` or specific
/// `debugLabel`) for the currently focused node.
String _focusedIdentifier() {
  final node = FocusManager.instance.primaryFocus;
  if (node == null) return '<none>';
  final label = node.debugLabel ?? '';
  if (label.startsWith('ev_') && !_kGenericFocusLabels.contains(label)) {
    return label;
  }
  final ctx = node.context;
  if (ctx != null) {
    String? foundKey;
    ctx.visitAncestorElements((el) {
      final k = el.widget.key;
      if (k is ValueKey<String> &&
          k.value.startsWith('ev_') &&
          !_kContainerKeys.contains(k.value)) {
        foundKey = k.value;
        return false;
      }
      return true;
    });
    if (foundKey != null) return foundKey!;
  }
  return label.isNotEmpty ? label : node.runtimeType.toString();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  int settleMs = 180,
}) async {
  await tester.sendKeyEvent(key);
  await _settle(tester, settleMs);
}

Future<bool> _walkUntilKey(
  WidgetTester tester,
  LogicalKeyboardKey direction,
  bool Function(String id) matcher, {
  int maxSteps = 20,
  Set<String>? reached,
}) async {
  final initial = _focusedIdentifier();
  reached?.add(initial);
  if (matcher(initial)) return true;
  for (var i = 0; i < maxSteps; i++) {
    await _press(tester, direction);
    final id = _focusedIdentifier();
    reached?.add(id);
    if (matcher(id)) return true;
  }
  return false;
}

Future<bool> _walkRailTo(
  WidgetTester tester,
  NavLogic nav,
  LogicalKeyboardKey direction,
  bool Function(NavRailRow row) matcher, {
  int maxSteps = 18,
  Set<String>? reached,
}) async {
  String rowTag(NavRailRow r) => r.kind == NavRowKind.zone
      ? 'ev_rail_row_zone_${r.zoneId}'
      : 'ev_rail_row_${r.kind.name}';
  NavRailRow? currentRow() {
    final rows = nav.state.rows;
    final idx = nav.state.focusedRow;
    if (idx < 0 || idx >= rows.length) return null;
    return rows[idx];
  }

  final init = currentRow();
  if (init != null) {
    reached?.add(rowTag(init));
    if (matcher(init)) return true;
  }
  for (var i = 0; i < maxSteps; i++) {
    await _press(tester, direction);
    final cur = currentRow();
    if (cur != null) {
      reached?.add(rowTag(cur));
      if (matcher(cur)) return true;
    }
  }
  return false;
}

Future<Map<String, dynamic>> _fetchUserData(
  EmbyMediaServerClient client,
  String itemId,
) async {
  final item = await client.itemsApi.getItem(itemId);
  return (item['UserData'] as Map?)?.cast<String, dynamic>() ?? const {};
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final serverUrl = _readEnv('EMBY_DEV_URL', _kEnvUrl);
  final username = _readEnv('EMBY_DEV_USERNAME', _kEnvUser);
  final password = _readEnv('EMBY_DEV_PASSWORD', _kEnvPass);
  final hasCredentials =
      serverUrl.isNotEmpty && username.isNotEmpty && password.isNotEmpty;

  testWidgets(
    'A5-5 U7 full keyboard-only walk across all pages on real macOS host',
    (tester) async {
      if (Platform.isMacOS) {
        await windowManager.ensureInitialized();
      }
      SharedPreferences.setMockInitialValues({});
      final memStore = await SharedPreferences.getInstance();

      final client = EmbyMediaServerClient(
        baseUrl: serverUrl,
        deviceInfo: const DeviceInfo(
          id: 'embyview-a55-u7-walk',
          name: 'EmbyView A5-5 U7 Walk',
          appName: 'EmbyViewTest',
          appVersion: '1.0.0',
        ),
      );

      final auth = await client.authApi.authenticateByName(username, password);
      final token = auth['AccessToken'] as String;
      final userMap = auth['User'] as Map<String, dynamic>;
      final userId = userMap['Id'] as String;
      final displayName = (userMap['Name'] as String?) ?? username;
      final serverId =
          (auth['ServerId'] ?? userMap['ServerId'] ?? 'srv') as String;
      client.accessToken = token;
      client.userId = userId;

      final profile = AccountProfile(
        id: '${Uri.encodeComponent(serverId)}/${Uri.encodeComponent(userId)}',
        displayName: displayName,
        serverId: serverId,
      );

      final prefs = _MemoryPrefs(
        const LocalPreferences(
          theme: ThemeMode.cinema,
          uiSize: UiSizePreference.desk,
          onboardingDismissed: true,
          backgroundVideo: false,
          themeMusic: false,
          browseBgmMode: BrowseBgmMode.off,
        ),
      );
      final accounts = _MemoryAccounts(profile, 'a55-u7-walk');
      final data = EmbyMediaData(
        client: client,
        serverId: serverId,
        activeServerId: () => serverId,
        zonePreferences: () => prefs.current.zones,
        indexStorage: memStore,
      );
      final shell = EvShellController();
      const logicalSize = Size(1440, 900);

      final pageReports = <String, Map<String, Object>>{};

      void recordReport(
        String page, {
        required Set<String> reached,
        required List<String> triggered,
        List<String> unreachable = const [],
      }) {
        pageReports[page] = {
          'reached': reached.toList(),
          'triggered': triggered,
          'unreachable': unreachable,
        };
        debugPrint(
          'U7_REPORT:$page reached=${reached.toList()} triggered=$triggered unreachable=$unreachable',
        );
      }

      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: logicalSize, devicePixelRatio: 1.0),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: logicalSize.width,
              maxWidth: logicalSize.width,
              minHeight: logicalSize.height,
              maxHeight: logicalSize.height,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: buildStageFourTestShell(
                  services: EmbyViewServices(
                    preferences: prefs,
                    accounts: accounts,
                    sessionId: 'a55-u7-walk',
                    data: data,
                  ),
                  shellController: shell,
                  showOnboardingOverlay: false,
                ),
              ),
            ),
          ),
        );

        // Wait for Home hero to load.
        await _pumpWait(
          tester,
          () =>
              shell.zones.isNotEmpty &&
              shell.navLogic != null &&
              find.byKey(const Key('ev_hero_play_btn')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 25),
        );
        expect(shell.zones, isNotEmpty);
        final nav = shell.navLogic!;
        await nav.prefetchZoneRails();
        await _settle(tester, 300);

        // ============================================================
        // 1. 首页 (Home)
        // ============================================================
        final homeReached = <String>{};
        final homeTriggered = <String>[];
        final homeUnreachable = <String>[];

        expect(shell.onFocusPrimaryAction?.call(), isTrue);
        await _settle(tester, 150);
        homeReached.add(_focusedIdentifier());

        // Walk Hero action row with ArrowRight.
        for (var i = 0; i < 6; i++) {
          await _press(tester, LogicalKeyboardKey.arrowRight);
          homeReached.add(_focusedIdentifier());
        }
        // Walk back to leftmost Hero action.
        for (var i = 0; i < 6; i++) {
          await _press(tester, LogicalKeyboardKey.arrowLeft);
          homeReached.add(_focusedIdentifier());
        }
        // If rail expanded because of leftmost ArrowLeft, collapse it back.
        if (nav.state.railMode == NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape);
          homeTriggered.add('rail_expand_collapse_by_left_edge');
        }

        // Up to top-right utility bar (search / downloads / avatar) and back down.
        expect(shell.onFocusPrimaryAction?.call(), isTrue);
        await _settle(tester, 120);
        await _press(tester, LogicalKeyboardKey.arrowUp);
        homeReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        homeReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        homeReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowDown);
        homeReached.add(_focusedIdentifier());

        // Down to first shelf row and move across cards.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        homeReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        homeReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowUp);
        homeReached.add(_focusedIdentifier());

        // Verify Hero detail button is reachable and enter Detail page.
        expect(shell.onFocusPrimaryAction?.call(), isTrue);
        await _settle(tester, 120);
        final foundHeroDetail = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          (id) => id == 'ev_media_info' || id == 'ev_hero_detail_btn' || id.contains('detail'),
          maxSteps: 6,
          reached: homeReached,
        );
        expect(foundHeroDetail, isTrue, reason: 'Home hero detail button must be reachable via ArrowRight');
        homeTriggered.add('ev_media_info');
        recordReport(
          'home',
          reached: homeReached,
          triggered: homeTriggered,
          unreachable: homeUnreachable,
        );

        // ============================================================
        // 2. 详情页 (Detail) + 3. 人物页 (Person)
        // ============================================================
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_detail_play_btn')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20),
        );
        await _settle(tester, 300);

        final detailReached = <String>{};
        final detailTriggered = <String>[];
        final detailUnreachable = <String>[];
        final initialDetailFocus = _focusedIdentifier();
        detailReached.add(initialDetailFocus);
        expect(
          initialDetailFocus,
          anyOf('ev_detail_play', 'ev_detail_play_btn'),
          reason:
              'Entering Detail page must place initial focus on primary play button',
        );

        // Walk detail action row.
        for (var i = 0; i < 6; i++) {
          await _press(tester, LogicalKeyboardKey.arrowRight);
          detailReached.add(_focusedIdentifier());
        }

        // Toggle favorite on Detail item and immediately toggle back, verifying UserData unchanged.
        final homeSnap = await data.home(seriesSort: prefs.current.seriesSort);
        final heroCard = homeSnap.continueWatching.isNotEmpty
            ? homeSnap.continueWatching.first.card
            : (homeSnap.recommendations.isNotEmpty
                  ? homeSnap.recommendations.first.card
                  : null);

        // Return to play btn then walk to fav btn.
        shell.onFocusPrimaryAction?.call();
        await _settle(tester, 120);
        final reachedFav = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          (id) => id.contains('fav'),
          maxSteps: 6,
          reached: detailReached,
        );
        if (reachedFav && heroCard != null) {
          final beforeUd = await _fetchUserData(client, heroCard.id);
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 600);
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 600);
          final afterUd = await _fetchUserData(client, heroCard.id);
          expect(
            afterUd['IsFavorite'],
            beforeUd['IsFavorite'],
            reason: 'U7 favorite toggle must revert cleanly on Emby server',
          );
          detailTriggered.add('favorite_toggle_reverted');
        }

        // Walk down to cast/person row and enter Person page via keyboard.
        var enteredPerson = false;
        final personReached = <String>{};
        final personTriggered = <String>[];
        final personUnreachable = <String>[];

        shell.onFocusPrimaryAction?.call();
        await _settle(tester, 120);
        for (var i = 0; i < 12; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
          final id = _focusedIdentifier();
          detailReached.add(id);
          if (id.contains('person') || id.contains('cast')) {
            await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
            await _pumpWait(
              tester,
              () => find.byKey(const Key('ev_person_page')).evaluate().isNotEmpty,
              timeout: const Duration(seconds: 15),
            );
            enteredPerson =
                find.byKey(const Key('ev_person_page')).evaluate().isNotEmpty;
            if (enteredPerson) {
              detailTriggered.add('open_person_via_cast');
              break;
            }
          }
        }

        recordReport(
          'detail',
          reached: detailReached,
          triggered: detailTriggered,
          unreachable: detailUnreachable,
        );

        if (enteredPerson) {
          await _settle(tester, 300);
          personReached.add(_focusedIdentifier());
          for (var i = 0; i < 5; i++) {
            await _press(tester, LogicalKeyboardKey.arrowDown);
            personReached.add(_focusedIdentifier());
          }
          await _press(tester, LogicalKeyboardKey.arrowRight);
          personReached.add(_focusedIdentifier());
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 350);
          personTriggered.add('escape_back');
        } else {
          personUnreachable.add('person_not_entered_from_first_detail');
        }
        recordReport(
          'person',
          reached: personReached,
          triggered: personTriggered,
          unreachable: personUnreachable,
        );

        // Return from Detail to Home.
        await _press(tester, LogicalKeyboardKey.escape, settleMs: 350);
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_hero_play_btn')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 10),
        );

        // ============================================================
        // 4. 海报墙 & 筛选 (Poster Wall & Filter)
        // ============================================================
        final wallReached = <String>{};
        final wallTriggered = <String>[];
        final wallUnreachable = <String>[];

        // Esc expands rail -> move to first zone -> ArrowRight -> Enter "全部"
        await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        expect(nav.state.railMode, NavRailMode.expanded);
        final reachedZone = await _walkRailTo(
          tester,
          nav,
          LogicalKeyboardKey.arrowDown,
          (r) => r.kind == NavRowKind.zone,
          maxSteps: 10,
          reached: wallReached,
        );
        expect(reachedZone, isTrue);
        await _press(tester, LogicalKeyboardKey.arrowRight, settleMs: 250);
        wallReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_wall_filter_button')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20),
        );
        await _settle(tester, 300);
        wallReached.add(_focusedIdentifier());

        // Walk up/right to sort and filter buttons.
        await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowUp,
          (id) =>
              id == 'ev_wall_sort_focus' ||
              id == 'ev_wall_filter_focus' ||
              id == 'ev_wall_sort_button' ||
              id == 'ev_wall_filter_button',
          maxSteps: 4,
          reached: wallReached,
        );
        final reachedFilter = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowRight,
          (id) =>
              id == 'ev_wall_filter_focus' || id == 'ev_wall_filter_button',
          maxSteps: 6,
          reached: wallReached,
        );
        if (reachedFilter) {
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 300);
          final popoverVisible =
              find.byKey(const Key('ev_wall_popover_close')).evaluate().isNotEmpty;
          if (popoverVisible) {
            wallTriggered.add('open_filter_popover');
            wallReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.arrowDown);
            wallReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.escape, settleMs: 250);
            wallTriggered.add('close_filter_popover');
          }
        } else {
          wallUnreachable.add('ev_wall_filter_button');
        }
        // Walk down to poster grid.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        wallReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        wallReached.add(_focusedIdentifier());

        recordReport(
          'wall',
          reached: wallReached,
          triggered: wallTriggered,
          unreachable: wallUnreachable,
        );

        // ============================================================
        // 5. 合集页 (Collection)
        // ============================================================
        final collReached = <String>{};
        final collTriggered = <String>[];
        final collUnreachable = <String>[];

        // Open rail and navigate to BoxSet / Collection zone if available.
        await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        if (nav.state.railMode != NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        }
        final boxZone = shell.zones.where((z) => z.name.contains('合集')).firstOrNull;
        if (boxZone != null) {
          final foundBoxRail = await _walkRailTo(
            tester,
            nav,
            LogicalKeyboardKey.arrowDown,
            (r) => r.kind == NavRowKind.zone && r.zoneId == boxZone.id,
            maxSteps: 14,
            reached: collReached,
          );
          if (foundBoxRail) {
            await _press(tester, LogicalKeyboardKey.arrowRight, settleMs: 250);
            await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
            await _pumpWait(
              tester,
              () => find.byKey(const Key('ev_wall_grid')).evaluate().isNotEmpty ||
                  find.byKey(const Key('ev_wall_filter_button')).evaluate().isNotEmpty,
              timeout: const Duration(seconds: 15),
            );
            await _settle(tester, 300);
            // Focus first card in collection wall and press Enter.
            await _press(tester, LogicalKeyboardKey.arrowDown);
            await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
            await _pumpWait(
              tester,
              () => find.byKey(const Key('ev_collection_page')).evaluate().isNotEmpty,
              timeout: const Duration(seconds: 15),
            );
            if (find.byKey(const Key('ev_collection_page')).evaluate().isNotEmpty) {
              collTriggered.add('open_collection_page');
              collReached.add(_focusedIdentifier());
              for (var i = 0; i < 4; i++) {
                await _press(tester, LogicalKeyboardKey.arrowRight);
                collReached.add(_focusedIdentifier());
              }
              await _press(tester, LogicalKeyboardKey.arrowDown);
              collReached.add(_focusedIdentifier());
              await _press(tester, LogicalKeyboardKey.arrowRight);
              collReached.add(_focusedIdentifier());
              await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
              collTriggered.add('escape_back');
            } else {
              collUnreachable.add('ev_collection_page');
            }
          }
        } else {
          collUnreachable.add('no_collection_zone_in_account');
        }
        recordReport(
          'collection',
          reached: collReached,
          triggered: collTriggered,
          unreachable: collUnreachable,
        );

        // ============================================================
        // 6. 搜索页 (Search)
        // ============================================================
        final searchReached = <String>{};
        final searchTriggered = <String>[];
        final searchUnreachable = <String>[];

        if (nav.state.railMode != NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
          if (nav.state.railMode != NavRailMode.expanded) {
            await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
          }
        }
        final reachedSearchRow = await _walkRailTo(
          tester,
          nav,
          LogicalKeyboardKey.arrowUp,
          (r) => r.kind == NavRowKind.search,
          maxSteps: 14,
          reached: searchReached,
        );
        expect(reachedSearchRow, isTrue);
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_search_input')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 15),
        );
        searchTriggered.add('open_search_page');
        searchReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowDown);
        searchReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowDown);
        searchReached.add(_focusedIdentifier());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        searchReached.add(_focusedIdentifier());
        recordReport(
          'search',
          reached: searchReached,
          triggered: searchTriggered,
          unreachable: searchUnreachable,
        );

        // ============================================================
        // 7. 下载页 (Downloads)
        // ============================================================
        final dlReached = <String>{};
        final dlTriggered = <String>[];
        final dlUnreachable = <String>[];

        await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        if (nav.state.railMode != NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        }
        final reachedDlRow = await _walkRailTo(
          tester,
          nav,
          LogicalKeyboardKey.arrowDown,
          (r) => r.kind == NavRowKind.downloads,
          maxSteps: 16,
          reached: dlReached,
        );
        if (reachedDlRow) {
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
          await _pumpWait(
            tester,
            () => find.byKey(const Key('ev_downloads_scroll')).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 10),
          );
          if (find.byKey(const Key('ev_downloads_scroll')).evaluate().isNotEmpty) {
            dlTriggered.add('open_downloads_page');
            dlReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.arrowUp);
            dlReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.arrowDown);
            dlReached.add(_focusedIdentifier());
          } else {
            dlUnreachable.add('ev_downloads_scroll');
          }
        } else {
          dlUnreachable.add('ev_rail_row_downloads');
        }
        recordReport(
          'downloads',
          reached: dlReached,
          triggered: dlTriggered,
          unreachable: dlUnreachable,
        );

        // ============================================================
        // 8. 设置页 (Settings) + 快捷键速查
        // ============================================================
        final settingsReached = <String>{};
        final settingsTriggered = <String>[];
        final settingsUnreachable = <String>[];

        await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        if (nav.state.railMode != NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
        }
        final reachedAvatar = await _walkRailTo(
          tester,
          nav,
          LogicalKeyboardKey.arrowDown,
          (r) => r.kind == NavRowKind.avatar,
          maxSteps: 16,
          reached: settingsReached,
        );
        expect(reachedAvatar, isTrue);
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 300);
        // Avatar menu opens -> walk to Settings row.
        final reachedSettingsMenu = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          (id) => id.contains('settings'),
          maxSteps: 8,
          reached: settingsReached,
        );
        expect(reachedSettingsMenu, isTrue);
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_settings_nav_account')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 15),
        );
        settingsTriggered.add('open_settings_page');
        settingsReached.add(_focusedIdentifier());

        // Walk down through settings sections to shortcuts.
        final reachedShortcutsNav = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          (id) => id == 'ev_settings_nav_shortcuts',
          maxSteps: 16,
          reached: settingsReached,
        );
        if (reachedShortcutsNav) {
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 300);
          settingsTriggered.add('select_shortcuts_pane');
          await _press(tester, LogicalKeyboardKey.arrowRight, settleMs: 250);
          settingsReached.add(_focusedIdentifier());
          final reachedOverlayBtn = await _walkUntilKey(
            tester,
            LogicalKeyboardKey.arrowUp,
            (id) => id == 'ev_settings_open_shortcuts_overlay',
            maxSteps: 14,
            reached: settingsReached,
          );
          if (reachedOverlayBtn) {
            await _press(tester, LogicalKeyboardKey.enter, settleMs: 350);
            if (find.byKey(const Key('ev_shortcuts_overlay')).evaluate().isNotEmpty) {
              settingsTriggered.add('open_shortcuts_overlay');
              await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
              settingsTriggered.add('close_shortcuts_overlay');
            }
          }
        } else {
          settingsUnreachable.add('ev_settings_nav_shortcuts');
        }
        recordReport(
          'settings',
          reached: settingsReached,
          triggered: settingsTriggered,
          unreachable: settingsUnreachable,
        );

        // Close Settings back to previous page.
        await _press(tester, LogicalKeyboardKey.escape, settleMs: 350);

        // ============================================================
        // 9. 生词本页 (Vocabulary)
        // ============================================================
        final vocabReached = <String>{};
        final vocabTriggered = <String>[];
        final vocabUnreachable = <String>[];

        if (nav.state.railMode != NavRailMode.expanded) {
          await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
          if (nav.state.railMode != NavRailMode.expanded) {
            await _press(tester, LogicalKeyboardKey.escape, settleMs: 300);
          }
        }
        await _walkRailTo(
          tester,
          nav,
          LogicalKeyboardKey.arrowDown,
          (r) => r.kind == NavRowKind.avatar,
          maxSteps: 16,
          reached: vocabReached,
        );
        await _press(tester, LogicalKeyboardKey.enter, settleMs: 300);
        final reachedVocabMenu = await _walkUntilKey(
          tester,
          LogicalKeyboardKey.arrowDown,
          (id) => id.contains('vocab'),
          maxSteps: 8,
          reached: vocabReached,
        );
        if (reachedVocabMenu) {
          await _press(tester, LogicalKeyboardKey.enter, settleMs: 400);
          await _pumpWait(
            tester,
            () => find.byKey(const Key('ev_vocab_page')).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 15),
          );
          if (find.byKey(const Key('ev_vocab_page')).evaluate().isNotEmpty) {
            vocabTriggered.add('open_vocab_page');
            vocabReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.arrowRight);
            vocabReached.add(_focusedIdentifier());
            await _press(tester, LogicalKeyboardKey.arrowDown);
            vocabReached.add(_focusedIdentifier());
          } else {
            vocabUnreachable.add('ev_vocab_page');
          }
        } else {
          vocabUnreachable.add('avatar_menu_vocab');
        }
        recordReport(
          'vocab',
          reached: vocabReached,
          triggered: vocabTriggered,
          unreachable: vocabUnreachable,
        );

        // Overall assertions: all core pages were visited via keyboard only.
        expect(homeTriggered, contains('ev_media_info'));
        expect(wallTriggered, contains('open_filter_popover'));
        expect(searchTriggered, contains('open_search_page'));
        expect(settingsTriggered, contains('open_settings_page'));
        expect(vocabTriggered, contains('open_vocab_page'));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 200));
        await prefs.close();
        await accounts.close();
      }
    },
    skip: !hasCredentials,
  );
}
