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
import 'package:moonfin/embyview/ui/detail/ev_detail_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/search/ev_search_page.dart';
import 'package:moonfin/embyview/ui/wall/ev_wall_page.dart';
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

Future<void> _settle(WidgetTester tester, [int ms = 350]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

String? _currentDetailItemId(WidgetTester tester) {
  final finder = find.byType(EvDetailPage);
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<EvDetailPage>(finder.first).itemId;
}

FocusNode? _focusCard(WidgetTester tester, Finder cardFinder) {
  final target = find
      .descendant(
        of: cardFinder,
        matching: find.byType(MouseRegion),
      )
      .first;
  final node = Focus.of(tester.element(target));
  node.requestFocus();
  return node;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final serverUrl = _readEnv('EMBY_DEV_URL', _kEnvUrl);
  final username = _readEnv('EMBY_DEV_USERNAME', _kEnvUser);
  final password = _readEnv('EMBY_DEV_PASSWORD', _kEnvPass);
  final hasCredentials =
      serverUrl.isNotEmpty && username.isNotEmpty && password.isNotEmpty;

  testWidgets(
    'A7 real-host detail back navigation (wall & search, big & desk)',
    (tester) async {
      if (Platform.isMacOS) {
        await windowManager.ensureInitialized();
      }
      SharedPreferences.setMockInitialValues({});
      final memStore = await SharedPreferences.getInstance();

      final client = EmbyMediaServerClient(
        baseUrl: serverUrl,
        deviceInfo: const DeviceInfo(
          id: 'embyview-a7-back-test',
          name: 'EmbyView A7 Back Test',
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

      Future<void> runTierPass({
        required UiSizePreference uiSize,
        required Size logicalSize,
        required String tierSuffix,
      }) async {
        final prefs = _MemoryPrefs(
          LocalPreferences(
            theme: ThemeMode.cinema,
            uiSize: uiSize,
            onboardingDismissed: true,
            backgroundVideo: false,
            themeMusic: false,
            browseBgmMode: BrowseBgmMode.off,
          ),
        );
        final accounts = _MemoryAccounts(profile, 'a7-back-$tierSuffix');
        final data = EmbyMediaData(
          client: client,
          serverId: serverId,
          activeServerId: () => serverId,
          zonePreferences: () => prefs.current.zones,
          indexStorage: memStore,
        );
        final shell = EvShellController();

        try {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: logicalSize,
                devicePixelRatio: 1.0,
              ),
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
                      sessionId: 'a7-back-$tierSuffix',
                      data: data,
                    ),
                    shellController: shell,
                    showOnboardingOverlay: false,
                  ),
                ),
              ),
            ),
          );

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

          final movieZone = shell.zones.firstWhere(
            (z) => z.name.contains('电影'),
            orElse: () => shell.zones.first,
          );

          // ── Flow 1: Wall -> Detail 1 -> Detail 2 -> Back -> Detail 1 -> Back -> Wall (focus preserved) ──
          nav.openPanelWall(
            (
              scope: WallScope.zone(movieZone.id),
              sort: WallSort.title,
              sortOrder: null,
              watched: WatchFilter.all,
              genreId: null,
              years: null,
              technology: null,
            ),
            title: movieZone.name,
          );
          final wallCardsFinder = find.descendant(
            of: find.byType(EvWallPage),
            matching: find.byType(EvCard),
          );
          await _pumpWait(
            tester,
            () =>
                find.byType(EvWallPage).evaluate().isNotEmpty &&
                wallCardsFinder.evaluate().isNotEmpty,
            timeout: const Duration(seconds: 25),
          );
          await _settle(tester, 500);

          // Pick a visible wall card whose detail has at least one similar item.
          final visibleCards = wallCardsFinder.evaluate().toList();
          expect(visibleCards, isNotEmpty);
          int chosenWallIdx = 0;
          MediaCard? chosenWallCard;
          for (var i = 0; i < visibleCards.length && i < 12; i++) {
            final card = (visibleCards[i].widget as EvCard).card;
            final similar = await data.similar(card.id, limit: 4);
            if (similar.isNotEmpty) {
              chosenWallIdx = i;
              chosenWallCard = card;
              break;
            }
          }
          expect(
            chosenWallCard,
            isNotNull,
            reason: 'Need a wall item with similar items for 2-level detail test',
          );
          final wallCardFinder = wallCardsFinder.at(chosenWallIdx);
          final wallCardFocus = _focusCard(tester, wallCardFinder);
          await _settle(tester, 200);
          expect(FocusManager.instance.primaryFocus, same(wallCardFocus));

          // Enter Detail 1 via keyboard Enter on the focused wall card.
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () =>
                _currentDetailItemId(tester) == chosenWallCard!.id &&
                find
                    .byKey(const Key('ev_detail_similar_shelf'))
                    .evaluate()
                    .isNotEmpty,
            timeout: const Duration(seconds: 20),
          );
          await _settle(tester, 400);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix wall->detail1 id=${chosenWallCard!.id} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );

          // Enter Detail 2 from Detail 1's similar shelf.
          final similarCardFinder = find
              .descendant(
                of: find.byKey(const Key('ev_detail_similar_shelf')),
                matching: find.byType(EvCard),
              )
              .first;
          final detail2Id =
              tester.widget<EvCard>(similarCardFinder).card.id;
          await tester.ensureVisible(similarCardFinder);
          await _settle(tester, 250);
          _focusCard(tester, similarCardFinder);
          await _settle(tester, 150);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () =>
                _currentDetailItemId(tester) == detail2Id &&
                find
                    .byKey(const Key('ev_detail_play_btn'))
                    .evaluate()
                    .isNotEmpty,
            timeout: const Duration(seconds: 20),
          );
          await _settle(tester, 400);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix detail1->detail2 id=$detail2Id navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );

          // Back #1: Detail 2 -> Detail 1
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 600);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix after back#1 detailId=${_currentDetailItemId(tester)} shell=${shell.current.runtimeType} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );
          expect(
            _currentDetailItemId(tester),
            chosenWallCard.id,
            reason: 'First back from Detail 2 must return to Detail 1',
          );

          // Back #2: Detail 1 -> Wall, focus restored to original card
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 600);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix after back#2 detailId=${_currentDetailItemId(tester)} shell=${shell.current.runtimeType} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );
          expect(
            find.byType(EvDetailPage),
            findsNothing,
            reason: 'Second back must leave detail page',
          );
          expect(
            shell.current,
            isA<EvWallDestination>(),
            reason: 'Second back must return to wall, not home',
          );
          expect(
            FocusManager.instance.primaryFocus,
            same(wallCardFocus),
            reason: 'Focus must return to the original wall card',
          );
          debugPrint('[A7_BACK] tier=$tierSuffix wall_flow PASS');

          // ── Flow 2: Search -> Results -> Detail 1 -> Detail 2 -> Back -> Detail 1 -> Back -> Search ──
          nav.selectChannel(const NavSearch());
          await _pumpWait(
            tester,
            () =>
                find.byType(EvSearchPage).evaluate().isNotEmpty &&
                find.byKey(const Key('ev_search_input')).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 15),
          );
          await _settle(tester, 350);

          final fullTitle = chosenWallCard.title.trim();
          final searchQuery = fullTitle.length >= 2
              ? fullTitle.substring(0, 2)
              : fullTitle;
          await tester.enterText(
            find.byKey(const Key('ev_search_input')),
            searchQuery,
          );
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await _pumpWait(
            tester,
            () =>
                find.byKey(const Key('ev_search_results')).evaluate().isNotEmpty &&
                find
                    .descendant(
                      of: find.byKey(const Key('ev_search_results')),
                      matching: find.byType(EvCard),
                    )
                    .evaluate()
                    .isNotEmpty,
            timeout: const Duration(seconds: 25),
          );
          await _settle(tester, 400);

          final searchResultCards = find.descendant(
            of: find.byKey(const Key('ev_search_results')),
            matching: find.byType(EvCard),
          );
          final searchCardElements = searchResultCards.evaluate().toList();
          expect(searchCardElements, isNotEmpty);

          int chosenSearchIdx = 0;
          MediaCard? chosenSearchCard;
          for (var i = 0; i < searchCardElements.length; i++) {
            final card = (searchCardElements[i].widget as EvCard).card;
            if (card.id == chosenWallCard.id) {
              chosenSearchIdx = i;
              chosenSearchCard = card;
              break;
            }
          }
          chosenSearchCard ??=
              (searchCardElements[0].widget as EvCard).card;
          final searchCardFinder = searchResultCards.at(chosenSearchIdx);
          await tester.ensureVisible(searchCardFinder);
          await _settle(tester, 200);
          final searchCardFocus = _focusCard(tester, searchCardFinder);
          await _settle(tester, 200);
          expect(FocusManager.instance.primaryFocus, same(searchCardFocus));

          // Enter Detail 1 from search result
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () =>
                _currentDetailItemId(tester) == chosenSearchCard!.id &&
                find
                    .byKey(const Key('ev_detail_similar_shelf'))
                    .evaluate()
                    .isNotEmpty,
            timeout: const Duration(seconds: 20),
          );
          await _settle(tester, 400);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix search->detail1 id=${chosenSearchCard.id} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );

          // Enter Detail 2 from Detail 1's similar shelf
          final searchSimilarCard = find
              .descendant(
                of: find.byKey(const Key('ev_detail_similar_shelf')),
                matching: find.byType(EvCard),
              )
              .first;
          final searchDetail2Id =
              tester.widget<EvCard>(searchSimilarCard).card.id;
          await tester.ensureVisible(searchSimilarCard);
          await _settle(tester, 250);
          _focusCard(tester, searchSimilarCard);
          await _settle(tester, 150);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () =>
                _currentDetailItemId(tester) == searchDetail2Id &&
                find
                    .byKey(const Key('ev_detail_play_btn'))
                    .evaluate()
                    .isNotEmpty,
            timeout: const Duration(seconds: 20),
          );
          await _settle(tester, 400);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix search detail1->detail2 id=$searchDetail2Id navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );

          // Back #1: Detail 2 -> Detail 1
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 600);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix search back#1 detailId=${_currentDetailItemId(tester)} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );
          expect(
            _currentDetailItemId(tester),
            chosenSearchCard.id,
            reason: 'First back from search Detail 2 must return to Detail 1',
          );

          // Back #2: Detail 1 -> Search, query/results/focus preserved
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 600);
          debugPrint(
            '[A7_BACK] tier=$tierSuffix search back#2 hasSearch=${find.byType(EvSearchPage).evaluate().isNotEmpty} navStack=${nav.state.stack.map((e) => e.runtimeType).toList()}',
          );
          expect(
            find.byType(EvSearchPage),
            findsOneWidget,
            reason: 'Second back must return to Search page',
          );
          final editable = tester.widget<EditableText>(
            find.byKey(const Key('ev_search_input')),
          );
          expect(
            editable.controller.text,
            searchQuery,
            reason: 'Search query text must be preserved on back',
          );
          expect(
            find.byKey(const Key('ev_search_results')),
            findsOneWidget,
            reason: 'Search results must be preserved on back',
          );
          final searchCardFocusLabel = searchCardFocus?.debugLabel;
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            searchCardFocusLabel,
            reason: 'Focus must return to the original search result card',
          );
          debugPrint('[A7_BACK] tier=$tierSuffix search_flow PASS');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 100));
          data.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        }
      }

      // Pass 1: Big-screen tier (1920x1080)
      await runTierPass(
        uiSize: UiSizePreference.big,
        logicalSize: const Size(1920, 1080),
        tierSuffix: 'big',
      );

      // Pass 2: Desktop tier (1440x900)
      await runTierPass(
        uiSize: UiSizePreference.desk,
        logicalSize: const Size(1440, 900),
        tierSuffix: 'desk',
      );
    },
    skip: !hasCredentials,
  );
}
