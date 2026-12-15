import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/rendering.dart';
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
const _kScreenshotDir = String.fromEnvironment('A2_SCREENSHOT_DIR');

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

Directory? _resolvedScreenshotDir;

Directory? _ensureScreenshotDir() {
  if (_resolvedScreenshotDir != null) return _resolvedScreenshotDir;
  final configured = _readEnv('A2_SCREENSHOT_DIR', _kScreenshotDir);
  if (configured.isEmpty) return null;
  try {
    final target = Directory(configured);
    if (!target.existsSync()) target.createSync(recursive: true);
    final probe = File('${target.path}/.write_probe');
    probe.writeAsStringSync('ok');
    probe.deleteSync();
    _resolvedScreenshotDir = target;
    debugPrint('A2_SCREENSHOT_OUT_DIR:${target.path}');
    return target;
  } catch (_) {
    final fallback = Directory.systemTemp.createTempSync('ev_a2_screens_');
    _resolvedScreenshotDir = fallback;
    debugPrint('A2_SCREENSHOT_OUT_DIR:${fallback.path}');
    return fallback;
  }
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final outDir = _ensureScreenshotDir();
  if (outDir == null) return;
  await tester.pump(const Duration(milliseconds: 250));
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return;
  try {
    final image = await boundary
        .toImage(pixelRatio: 1.0)
        .timeout(const Duration(seconds: 15));
    try {
      final byteData = await image
          .toByteData(format: ui.ImageByteFormat.png)
          .timeout(const Duration(seconds: 15));
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      File('${outDir.path}/$filename').writeAsBytesSync(bytes);
      debugPrint('A2_WROTE_FILE:$filename:${bytes.length}');
    } finally {
      image.dispose();
    }
  } on TimeoutException {
    debugPrint('A2_CAPTURE_TIMEOUT:$filename');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final serverUrl = _readEnv('EMBY_DEV_URL', _kEnvUrl);
  final username = _readEnv('EMBY_DEV_USERNAME', _kEnvUser);
  final password = _readEnv('EMBY_DEV_PASSWORD', _kEnvPass);
  final hasCredentials =
      serverUrl.isNotEmpty && username.isNotEmpty && password.isNotEmpty;

  testWidgets(
    'A2 real-host keyboard navigation (paths 1-6, desk & big U1 <= 9)',
    (tester) async {
      if (Platform.isMacOS) {
        await windowManager.ensureInitialized();
      }
      // Authenticate read-only against the real Emby sfw account with isolated memory storage.
      SharedPreferences.setMockInitialValues({});
      final memStore = await SharedPreferences.getInstance();

      var simulateOffline = false;
      final client = EmbyMediaServerClient(
        baseUrl: serverUrl,
        deviceInfo: const DeviceInfo(
          id: 'embyview-a2-nav-test',
          name: 'EmbyView A2 Nav Test',
          appName: 'EmbyViewTest',
          appVersion: '1.0.0',
        ),
        interceptors: [
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (simulateOffline) {
                handler.reject(
                  DioException.connectionError(
                    requestOptions: options,
                    reason: 'simulated offline',
                  ),
                );
                return;
              }
              handler.next(options);
            },
          ),
        ],
      );

      final auth = await client.authApi.authenticateByName(username, password);
      final token = auth['AccessToken'] as String;
      final userMap = auth['User'] as Map<String, dynamic>;
      final userId = userMap['Id'] as String;
      final displayName = (userMap['Name'] as String?) ?? username;
      final serverId = (auth['ServerId'] ?? userMap['ServerId'] ?? 'srv') as String;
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
        required bool runFullChecks,
      }) async {
        final prefs = _MemoryPrefs(
          LocalPreferences(
            theme: ThemeMode.cinema,
            uiSize: uiSize,
            onboardingDismissed: !runFullChecks,
            backgroundVideo: false,
            themeMusic: false,
            browseBgmMode: BrowseBgmMode.off,
          ),
        );
        final accounts = _MemoryAccounts(profile, 'a2-nav-$tierSuffix');
        final data = EmbyMediaData(
          client: client,
          serverId: serverId,
          activeServerId: () => serverId,
          zonePreferences: () => prefs.current.zones,
          indexStorage: memStore,
        );
        final shell = EvShellController();
        final boundaryKey = GlobalKey();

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
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    home: buildStageFourTestShell(
                      services: EmbyViewServices(
                        preferences: prefs,
                        accounts: accounts,
                        sessionId: 'a2-nav-$tierSuffix',
                        data: data,
                      ),
                      shellController: shell,
                      showOnboardingOverlay: runFullChecks,
                    ),
                  ),
                ),
              ),
            ),
          );

          // Wait for zones & home hero to load.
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

          // Pre-warm zoneRails so U1 panel navigation is deterministic.
          await nav.prefetchZoneRails();
          await _settle(tester, 300);

          // Path 1 (onboarding): Esc dismisses onboarding and returns focus to page scope.
          if (runFullChecks &&
              find.byType(EvOnboardingCard).evaluate().isNotEmpty) {
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 300);
            expect(find.byType(EvOnboardingCard), findsNothing);
            expect(
              FocusManager.instance.primaryFocus?.debugLabel,
              isNot(contains('ModalScope')),
            );
          }

          // Path 1 (Home Esc expand/collapse + screenshot).
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 350);
          expect(nav.state.railMode, NavRailMode.expanded);
          await _capturePng(
            tester,
            boundaryKey,
            'home-esc-expanded-cinema-$tierSuffix.png',
          );

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 350);
          expect(nav.state.railMode, NavRailMode.collapsed);

          // Path 1 (Home leftmost ArrowLeft expands rail).
          expect(shell.onFocusPrimaryAction?.call(), isTrue);
          await _settle(tester, 150);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await _settle(tester, 350);
          expect(nav.state.railMode, NavRailMode.expanded);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 300);
          expect(nav.state.railMode, NavRailMode.collapsed);

          // U1: Pure keyboard from Home Esc to 电影 · 科幻 in <= 9 key presses.
          final movieZone = shell.zones.firstWhere(
            (z) => z.name.contains('电影'),
            orElse: () => shell.zones.first,
          );
          final movieRowIdx = nav.state.rows.indexWhere(
            (r) => r.kind == NavRowKind.zone && r.zoneId == movieZone.id,
          );
          final homeRowIdx = nav.state.rows.indexWhere(
            (r) => r.kind == NavRowKind.home,
          );
          final movieGenres = nav.state.rails[movieZone.id]?.genres ?? const [];
          final scifiIdx = movieGenres.indexWhere((g) => g.name.contains('科幻'));
          expect(movieRowIdx, greaterThan(homeRowIdx));
          expect(scifiIdx, greaterThanOrEqualTo(0));
          final targetGenreRow = (scifiIdx ~/ 3) + 1;
          final targetGenreCol = scifiIdx % 3;

          var u1Keys = 0;
          Future<void> u1Press(LogicalKeyboardKey key) async {
            u1Keys++;
            await tester.sendKeyEvent(key);
            await _settle(tester, 180);
          }

          // 1. Esc expands rail on Home
          await u1Press(LogicalKeyboardKey.escape);
          expect(nav.state.railMode, NavRailMode.expanded);
          // 2..k. Move down to 电影
          for (var i = homeRowIdx; i < movieRowIdx; i++) {
            await u1Press(LogicalKeyboardKey.arrowDown);
          }
          expect(nav.state.genreZoneId, movieZone.id);
          // Enter genre panel (row 0, col 0)
          await u1Press(LogicalKeyboardKey.arrowRight);
          expect(nav.state.focusArea, NavFocusArea.genres);
          // Move down to targetGenreRow
          for (var r = 0; r < targetGenreRow; r++) {
            await u1Press(LogicalKeyboardKey.arrowDown);
          }
          // Move right to targetGenreCol
          for (var c = 0; c < targetGenreCol; c++) {
            await u1Press(LogicalKeyboardKey.arrowRight);
          }
          // Confirm Enter -> opens 电影 · 科幻 wall
          await u1Press(LogicalKeyboardKey.enter);
          await _settle(tester, 650);

          expect(u1Keys, lessThanOrEqualTo(9));
          debugPrint('[A2_NAV] tier=$tierSuffix U1_keys=$u1Keys PASS');
          expect(shell.current, isA<EvWallDestination>());
          expect((shell.current as EvWallDestination).title, contains('科幻'));
          expect(nav.state.railMode, NavRailMode.dots);

          // Path 2: Directly press Esc on panel wall (no click) -> returns to 电影 zone.
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            isNot(contains('ModalScope')),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpWait(
            tester,
            () =>
                shell.current == EvZoneDestination(movieZone.id) &&
                find.byKey(const Key('ev_hero_play_btn')).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 15),
          );
          await _settle(tester, 500);
          expect(shell.current, EvZoneDestination(movieZone.id));
          await _capturePng(
            tester,
            boundaryKey,
            'panel-wall-back-zone-cinema-$tierSuffix.png',
          );

          // Path 6 (Zone page): play ↑ -> top-right Search, Search ↓ -> zone play button.
          expect(shell.onFocusPrimaryAction?.call(), isTrue);
          await _settle(tester, 150);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await _settle(tester, 150);
          final topRightCtx = FocusManager.instance.primaryFocus?.context;
          expect(
            topRightCtx != null &&
                find
                    .descendant(
                      of: find.byKey(const Key('ev_topbar_search')),
                      matching: find.byWidget(topRightCtx.widget),
                    )
                    .evaluate()
                    .isNotEmpty,
            isTrue,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await _settle(tester, 200);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_zone_hero_play',
          );
          await _capturePng(
            tester,
            boundaryKey,
            'zone-topright-down-play-cinema-$tierSuffix.png',
          );

          // Path 3: Open 电影 all wall, scroll deep, 1st Esc -> scroll to top & focus sort, 2nd Esc -> pop.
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
          await _pumpWait(
            tester,
            () =>
                find.byKey(const Key('ev_wall_sort_button')).evaluate().isNotEmpty &&
                find.byType(CustomScrollView).evaluate().isNotEmpty &&
                (tester
                        .widget<CustomScrollView>(
                          find.byType(CustomScrollView).first,
                        )
                        .controller
                        ?.position
                        .maxScrollExtent ??
                    0.0) >
                    500.0,
            timeout: const Duration(seconds: 20),
          );
          await _settle(tester, 650);
          final wallCtrl = tester
              .widget<CustomScrollView>(find.byType(CustomScrollView).first)
              .controller!;
          final deepTarget =
              wallCtrl.position.maxScrollExtent >= 1400.0 ? 1400.0 : 600.0;
          wallCtrl.jumpTo(deepTarget);
          await _settle(tester, 250);
          expect(wallCtrl.offset, greaterThan(400.0));

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 700);
          expect(shell.current, isA<EvWallDestination>());
          expect(wallCtrl.offset, lessThanOrEqualTo(2.0));
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_sort_focus',
          );
          await _capturePng(
            tester,
            boundaryKey,
            'wall-deep-back-top-cinema-$tierSuffix.png',
          );

          // Wall popovers (both desk & big): sort & filter fences trap ← and LB/RB,
          // focus the currently selected item on open, and Esc restores trigger focus.
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () => find
                .byKey(const Key('ev_wall_sort_menu'))
                .evaluate()
                .isNotEmpty,
            timeout: const Duration(seconds: 5),
          );
          await _settle(tester, 300);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_sort_option_title',
          );
          await _capturePng(
            tester,
            boundaryKey,
            'sort-popover-open-cinema-$tierSuffix.png',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await _settle(tester, 200);
          expect(nav.state.railMode, isNot(NavRailMode.expanded));
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
          await _settle(tester, 200);
          expect(
            ((shell.current as EvWallDestination).query.scope as ZoneWallScope)
                .zoneId,
            movieZone.id,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 350);
          expect(find.byKey(const Key('ev_wall_sort_menu')), findsNothing);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_sort_focus',
          );

          // Move right to filter trigger, open filter popover, verify fence & selected focus.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await _settle(tester, 150);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_filter_focus',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpWait(
            tester,
            () => find
                .byKey(const Key('ev_wall_filter_popover'))
                .evaluate()
                .isNotEmpty,
            timeout: const Duration(seconds: 5),
          );
          await _settle(tester, 300);
          final filterFocusedCtx = FocusManager.instance.primaryFocus?.context;
          expect(
            filterFocusedCtx != null &&
                find
                    .descendant(
                      of: find.byKey(const Key('ev_wall_facet_watched_all')),
                      matching: find.byWidget(filterFocusedCtx.widget),
                    )
                    .evaluate()
                    .isNotEmpty,
            isTrue,
          );
          await _capturePng(
            tester,
            boundaryKey,
            'filter-popover-open-cinema-$tierSuffix.png',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await _settle(tester, 200);
          expect(nav.state.railMode, isNot(NavRailMode.expanded));
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
          await _settle(tester, 200);
          expect(
            ((shell.current as EvWallDestination).query.scope as ZoneWallScope)
                .zoneId,
            movieZone.id,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 350);
          expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_filter_focus',
          );
          // Move back to sort button so Path 5 opens sort menu cleanly.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await _settle(tester, 150);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_sort_focus',
          );
          debugPrint('[A2_NAV] tier=$tierSuffix wall_popover_fences PASS');

          // QuickLook closing-animation fence (both desk & big):
          // Focus the leftmost (column 0) card on the wall, open QuickLook with
          // Space, then during the 500ms reverse close animation verify ← / LB / RB / Esc
          // all stay blocked by the fence, and recover cleanly after animation ends.
          final firstCardTarget = find
              .descendant(
                of: find.byType(EvCard).first,
                matching: find.byType(MouseRegion),
              )
              .first;
          Focus.of(tester.element(firstCardTarget)).requestFocus();
          await _settle(tester, 200);
          final qlCardFocus = FocusManager.instance.primaryFocus;
          expect(qlCardFocus, isNotNull);
          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await _pumpWait(
            tester,
            () => find
                .byKey(const Key('ev_quicklook_overlay'))
                .evaluate()
                .isNotEmpty,
            timeout: const Duration(seconds: 5),
          );
          await _settle(tester, 550);

          // Press Esc to start 500ms closing animation; test mid-flight without
          // exhausting the real-host 500ms wall-clock budget on extra sleeps.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump(const Duration(milliseconds: 40));
          expect(find.byKey(const Key('ev_quicklook_overlay')), findsOneWidget);

          // Mid-close ← must NOT expand side rail.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          expect(nav.state.railMode, isNot(NavRailMode.expanded));

          // Mid-close directional + LB/RB must NOT switch zone.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
          await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
          await tester.pump();
          expect(shell.current, isA<EvWallDestination>());
          expect(
            ((shell.current as EvWallDestination).query.scope as ZoneWallScope)
                .zoneId,
            movieZone.id,
          );

          // Mid-close Esc must be swallowed (must NOT pop wall back to zone).
          expect(find.byKey(const Key('ev_quicklook_overlay')), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          expect(shell.current, isA<EvWallDestination>());
          expect(
            ((shell.current as EvWallDestination).query.scope as ZoneWallScope)
                .zoneId,
            movieZone.id,
          );

          // Wait for 500ms close animation to complete -> overlay unmounted & card focus restored.
          await _pumpWait(
            tester,
            () => find
                .byKey(const Key('ev_quicklook_overlay'))
                .evaluate()
                .isEmpty,
            timeout: const Duration(seconds: 3),
          );
          await _settle(tester, 150);
          expect(find.byKey(const Key('ev_quicklook_overlay')), findsNothing);
          expect(FocusManager.instance.primaryFocus, same(qlCardFocus));

          // After close animation finishes, leftmost ← recovers and expands rail.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await _settle(tester, 350);
          expect(nav.state.railMode, NavRailMode.expanded);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester, 300);
          expect(nav.state.railMode, isNot(NavRailMode.expanded));

          // Return focus to sort button so Path 5 opens sort menu cleanly.
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await _settle(tester, 200);
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'ev_wall_sort_focus',
          );
          debugPrint('[A2_NAV] tier=$tierSuffix quicklook_closing_fence PASS');

          if (runFullChecks) {
            // Path 5: Open sort menu via keyboard (ev_wall_sort_focus is focused),
            // select 评分, then press ] (RB) -> next zone wall keeps WallSort.score.
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await _pumpWait(
              tester,
              () => find
                  .byKey(const Key('ev_wall_sort_option_score'))
                  .evaluate()
                  .isNotEmpty,
              timeout: const Duration(seconds: 5),
            );
            await _settle(tester, 200);
            for (var i = 0; i < 6; i++) {
              if (FocusManager.instance.primaryFocus?.debugLabel ==
                  'ev_wall_sort_option_score') {
                break;
              }
              await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
              await _settle(tester, 120);
            }
            expect(
              FocusManager.instance.primaryFocus?.debugLabel,
              'ev_wall_sort_option_score',
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await _settle(tester, 350);
            // Close sort popover before pressing RB (fence blocks LB/RB while open).
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 350);

            final movieIdx = shell.zones.indexWhere((z) => z.id == movieZone.id);
            final stepKey = movieIdx + 1 < shell.zones.length
                ? LogicalKeyboardKey.bracketRight
                : LogicalKeyboardKey.bracketLeft;
            final expectedNextZoneId = movieIdx + 1 < shell.zones.length
                ? shell.zones[movieIdx + 1].id
                : shell.zones[movieIdx - 1].id;

            await tester.sendKeyEvent(stepKey);
            await _settle(tester, 700);
            expect(shell.current, isA<EvWallDestination>());
            final steppedQuery = (shell.current as EvWallDestination).query;
            expect(steppedQuery.scope, isA<ZoneWallScope>());
            expect((steppedQuery.scope as ZoneWallScope).zoneId, expectedNextZoneId);
            expect(steppedQuery.sort, WallSort.score);

            // Second Esc pops stepped panel wall back to its owning zone.
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 650);
            expect(shell.current, EvZoneDestination(expectedNextZoneId));

            // Favorites channel: Esc expands & collapses rail.
            nav.selectChannel(const NavFavorites());
            await _settle(tester, 650);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 300);
            expect(nav.state.railMode, NavRailMode.expanded);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 300);
            expect(nav.state.railMode, NavRailMode.dots);

            // Path 6 (Detail page) + Path 4 (Hold Esc >= 600ms returns Home).
            final movieZoneData = await data.zone(movieZone.id);
            final sampleCard = movieZoneData.recommendations.firstOrNull?.card ??
                movieZoneData.latest?.items.firstOrNull;
            expect(sampleCard, isNotNull);
            shell.onOpenDetail?.call(sampleCard!.id);
            await _pumpWait(
              tester,
              () => find
                  .byKey(const Key('ev_detail_play_btn'))
                  .evaluate()
                  .isNotEmpty,
              timeout: const Duration(seconds: 15),
            );
            await _settle(tester, 400);

            expect(shell.onFocusPrimaryAction?.call(), isTrue);
            await _settle(tester, 150);
            expect(
              FocusManager.instance.primaryFocus?.debugLabel,
              'ev_detail_play',
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
            await _settle(tester, 150);
            expect(
              FocusManager.instance.primaryFocus?.debugLabel,
              'ev_stage4_topbar_search',
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await _settle(tester, 150);
            expect(
              FocusManager.instance.primaryFocus?.debugLabel,
              'ev_detail_play',
            );

            // Path 4: Long-press Esc (>= 600ms) clears stack and returns Home.
            await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
            await tester.pump(const Duration(milliseconds: 700));
            await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 650);
            expect(shell.current, const EvHomeDestination());
            expect(find.byKey(const Key('ev_detail_play_btn')), findsNothing);
            expect(nav.state.railMode, NavRailMode.collapsed);

            // Path 1 (Offline error page): Esc & leftmost ← expand rail.
            simulateOffline = true;
            nav.openPanelWall(
              (
                scope: WallScope.zone(movieZone.id),
                sort: WallSort.random,
                sortOrder: null,
                watched: WatchFilter.unplayed,
                genreId: null,
                years: null,
                technology: null,
              ),
              title: '离线测试',
            );
            await _pumpWait(
              tester,
              () => find
                  .byKey(const Key('ev_wall_error_state'))
                  .evaluate()
                  .isNotEmpty,
              timeout: const Duration(seconds: 10),
            );
            await _settle(tester, 300);
            // Pop back to zone root and test Esc on offline state
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 500);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 300);
            expect(nav.state.railMode, NavRailMode.expanded);
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester, 300);
            simulateOffline = false;
          }
        } finally {
          simulateOffline = false;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 100));
          data.dispose();
          shell.dispose();
          await prefs.close();
          await accounts.close();
        }
      }

      // Pass 1: Desktop tier (1440x900) — full paths 1-6 + 4 desktop screenshots
      await runTierPass(
        uiSize: UiSizePreference.desk,
        logicalSize: const Size(1440, 900),
        tierSuffix: 'desk',
        runFullChecks: true,
      );

      // Pass 2: Big-screen tier (1920x1080) — U1 <= 9 + 4 big-screen screenshots
      await runTierPass(
        uiSize: UiSizePreference.big,
        logicalSize: const Size(1920, 1080),
        tierSuffix: 'big',
        runFullChecks: false,
      );
    },
    skip: !hasCredentials,
  );
}
