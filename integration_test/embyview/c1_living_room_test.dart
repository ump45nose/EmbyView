import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:gamepads/gamepads.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart'
    show WindowsEmbyViewHost, buildStageFourTestShell;
import 'package:moonfin/embyview/logic/living_room/living_room_logic.dart';
import 'package:moonfin/embyview/logic/shell/nav_logic.dart';
import 'package:moonfin/embyview/prefs/desktop_gamepad_bridge.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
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

class _FakeWindowsHost extends WindowsEmbyViewHost {
  _FakeWindowsHost({
    required super.bridgeFactory,
  });

  int exitCount = 0;

  @override
  Future<void> exit() async {
    exitCount++;
  }
}

class _ControlledPlaybackSession implements PlaybackSession {
  _ControlledPlaybackSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  bool closed = false;

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  void _emit(PlaybackSnapshot next) {
    _snapshot = next;
    if (!_changes.isClosed) _changes.add(next);
  }

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF101014));

  PlaybackSnapshot _with({PlaybackPhase? phase, Duration? position}) =>
      PlaybackSnapshot(
        generation: _snapshot.generation,
        target: _snapshot.target,
        item: _snapshot.item,
        phase: phase ?? _snapshot.phase,
        position: position ?? _snapshot.position,
        duration: _snapshot.duration,
      );

  @override
  Future<void> resume() async {
    _emit(_with(phase: PlaybackPhase.playing));
  }

  @override
  Future<void> pause() async {
    _emit(_with(phase: PlaybackPhase.paused));
  }

  @override
  Future<void> seek(Duration position) async {
    _emit(_with(position: position));
  }

  @override
  Future<void> seekBy(Duration delta) async {
    final next = _snapshot.position + delta;
    await seek(next < Duration.zero ? Duration.zero : next);
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _changes.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _ControlledPlayback implements EmbyViewPlayback {
  _ControlledPlayback(this.item);

  final MediaCard item;
  _ControlledPlaybackSession? lastSession;

  @override
  PlaybackSession open(PlayTarget target) {
    final snap = PlaybackSnapshot(
      generation: 1,
      target: target,
      phase: PlaybackPhase.playing,
      position: const Duration(minutes: 12),
      duration: item.duration ?? const Duration(minutes: 45),
      item: item,
    );
    final session = _ControlledPlaybackSession(snap);
    lastSession = session;
    return session;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpWait(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 25),
  Duration step = const Duration(milliseconds: 100),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(step);
    if (condition()) return;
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
    'C1-2 Windows living-room U11/U12 & gamepad navigation on real host',
    (tester) async {
      if (Platform.isMacOS) {
        await windowManager.ensureInitialized();
      }
      SharedPreferences.setMockInitialValues({});
      final memStore = await SharedPreferences.getInstance();

      final client = EmbyMediaServerClient(
        baseUrl: serverUrl,
        deviceInfo: const DeviceInfo(
          id: 'embyview-c1-living-room-test',
          name: 'EmbyView C1 Living Room Test',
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

      final padEvents = StreamController<NormalizedGamepadEvent>.broadcast();
      final padConns = StreamController<GamepadConnectionEvent>.broadcast();
      DesktopGamepadBridge? bridge;

      final host = _FakeWindowsHost(
        bridgeFactory: (onGamepadInput) {
          bridge = DesktopGamepadBridge(
            events: padEvents.stream,
            connectionEvents: padConns.stream,
            listGamepads: () async => const <GamepadController>[],
            launcherName: 'SOFALUD',
            onGamepadInput: onGamepadInput,
          );
          return bridge!;
        },
      );
      host.applyLaunchArgs(const ['--launcher=SOFALUD'], isRelaunch: false);
      host.start();
      bridge!.onWindowFocus();

      // Ensure connected state is reflected.
      padConns.add(
        GamepadConnectionEvent(
          gamepadId: 'pad-ds5',
          name: 'DualSense Wireless Controller',
          type: GamepadConnectionEventType.connected,
        ),
      );

      final prefs = _MemoryPrefs(
        const LocalPreferences(
          theme: ThemeMode.cinema,
          uiSize: UiSizePreference.big,
          onboardingDismissed: true,
          gamepadGuideSeen: false,
          backgroundVideo: false,
          themeMusic: false,
          browseBgmMode: BrowseBgmMode.off,
        ),
      );
      final accounts = _MemoryAccounts(profile, 'c1-living-room');
      final data = EmbyMediaData(
        client: client,
        serverId: serverId,
        activeServerId: () => serverId,
        zonePreferences: () => prefs.current.zones,
        indexStorage: memStore,
      );
      final fakeItem = const MediaCard(
        id: 'c1-test-item',
        kind: MediaKind.movie,
        title: 'Living Room Test Film',
        duration: Duration(minutes: 90),
      );
      final playback = _ControlledPlayback(fakeItem);
      final shell = EvShellController();

      Future<void> tapPad(
        GamepadButton button, {
        Duration hold = const Duration(milliseconds: 40),
      }) async {
        final ts = DateTime.now().millisecondsSinceEpoch;
        padEvents.add(
          NormalizedGamepadEvent(
            gamepadId: 'pad-ds5',
            timestamp: ts,
            button: button,
            value: 1.0,
            rawEvent: GamepadEvent(
              gamepadId: 'pad-ds5',
              timestamp: ts,
              type: KeyType.button,
              key: button.name,
              value: 1.0,
            ),
          ),
        );
        await tester.pump(hold);
        if (hold >= const Duration(milliseconds: 200)) {
          await Future<void>.delayed(hold);
          await tester.pump();
        }
        final upTs = DateTime.now().millisecondsSinceEpoch;
        padEvents.add(
          NormalizedGamepadEvent(
            gamepadId: 'pad-ds5',
            timestamp: upTs,
            button: button,
            value: 0.0,
            rawEvent: GamepadEvent(
              gamepadId: 'pad-ds5',
              timestamp: upTs,
              type: KeyType.button,
              key: button.name,
              value: 0.0,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
      }

      final prevBuilder = EvPlayer.pageBuilder;
      EvPlayer.pageBuilder = (ctx, session, {origin, art}) =>
          EvPlayerPage(session: session, art: art);

      try {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(1920, 1080),
              devicePixelRatio: 1.0,
            ),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 1920,
              maxWidth: 1920,
              minHeight: 1080,
              maxHeight: 1080,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: buildStageFourTestShell(
                  services: EmbyViewServices(
                    preferences: prefs,
                    accounts: accounts,
                    sessionId: 'c1-living-room',
                    data: data,
                    playback: playback,
                    host: host,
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
        );
        expect(shell.zones, isNotEmpty);
        final nav = shell.navLogic!;
        expect(nav.rootBackPolicy, RootBackPolicy.confirmExit);
        bridge!.onWindowFocus();
        bridge!.didChangeAppLifecycleState(AppLifecycleState.resumed);
        expect(bridge!.isActive, isTrue);

        // 1. U12: First gamepad input opens gamepad shortcuts overlay.
        await tapPad(GamepadButton.dpadRight);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('ev_shortcuts_overlay')), findsOneWidget);
        expect(
          find.byKey(const Key('ev_shortcuts_gamepad_columns')),
          findsOneWidget,
        );

        // Close with ○ (GamepadButton.b) -> persists gamepadGuideSeen.
        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('ev_shortcuts_overlay')), findsNothing);
        expect(prefs.current.gamepadGuideSeen, isTrue);

        // Subsequent gamepad input does NOT reopen the guide.
        await tapPad(GamepadButton.dpadLeft);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_shortcuts_overlay')), findsNothing);

        // 2. U11: Back expands rail -> Back again shows SOFALUD exit capsule -> timeout dismisses.
        expect(nav.state.railMode, isNot(NavRailMode.expanded));
        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 200));
        expect(nav.state.railMode, NavRailMode.expanded);

        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_notice_exit_confirm')), findsOneWidget);
        expect(find.text('再按返回 回到 SOFALUD'), findsOneWidget);
        expect(host.exitCount, 0);

        // Wait past 3s timeout -> capsule fades out without calling exit.
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_notice_exit_confirm')).evaluate().isEmpty,
          timeout: const Duration(seconds: 6),
        );
        expect(find.byKey(const Key('ev_notice_exit_confirm')), findsNothing);
        expect(host.exitCount, 0);

        // Second path: Back shows capsule -> Back within 3s calls host.exit().
        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_notice_exit_confirm')), findsOneWidget);
        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 200));
        expect(host.exitCount, 1);

        // Dismiss expanded rail back to home content (press right arrow).
        await tapPad(GamepadButton.dpadRight);
        await tester.pump(const Duration(milliseconds: 200));

        // 3. Gamepad navigation: R1/L1 switches zone on zone page, long-press ○ returns Home,
        //    ☰ opens poster wall filter.
        nav.collapseRail();
        final firstZone = shell.zones.first;
        nav.selectChannel(NavZone(firstZone.id));
        await tester.pump(const Duration(milliseconds: 250));
        expect(nav.state.current, isA<NavZone>());
        if (shell.zones.length > 1) {
          final beforeId = (nav.state.current as NavZone).zoneId;
          await tapPad(GamepadButton.rightBumper);
          await tester.pump(const Duration(milliseconds: 300));
          expect(nav.state.current, isA<NavZone>());
          expect((nav.state.current as NavZone).zoneId, isNot(beforeId));
          await tapPad(GamepadButton.leftBumper);
          await tester.pump(const Duration(milliseconds: 300));
          expect((nav.state.current as NavZone).zoneId, beforeId);
        }

        // Long-press ○ (B) -> returns to Home.
        await tapPad(
          GamepadButton.b,
          hold: const Duration(milliseconds: 800),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(nav.state.current, isA<NavHome>());

        // Open poster wall for first zone and press ☰ (start) to open filter.
        nav.openPanelWall(
          (
            scope: WallScope.zone(firstZone.id),
            sort: WallSort.title,
            sortOrder: null,
            watched: WatchFilter.all,
            genreId: null,
            years: null,
            technology: null,
          ),
          title: firstZone.name,
        );
        await _pumpWait(
          tester,
          () => find.byKey(const Key('ev_wall_filter_btn')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 15),
        );
        await tapPad(GamepadButton.start);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsOneWidget);
        // Close filter with ○.
        await tapPad(GamepadButton.b);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const Key('ev_wall_filter_popover')), findsNothing);

        // 4. U12 Browsing disconnect notice -> reconnect clears it.
        padConns.add(
          GamepadConnectionEvent(
            gamepadId: 'pad-ds5',
            name: 'DualSense Wireless Controller',
            type: GamepadConnectionEventType.disconnected,
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(const Key('ev_notice_gamepad_disconnected')),
          findsOneWidget,
        );
        expect(find.text('手柄已断开 · 键盘也能操作'), findsOneWidget);

        padConns.add(
          GamepadConnectionEvent(
            gamepadId: 'pad-ds5',
            name: 'DualSense Wireless Controller',
            type: GamepadConnectionEventType.connected,
          ),
        );
        await _pumpWait(
          tester,
          () => find
              .byKey(const Key('ev_notice_gamepad_disconnected'))
              .evaluate()
              .isEmpty,
          timeout: const Duration(seconds: 5),
        );
        expect(
          find.byKey(const Key('ev_notice_gamepad_disconnected')),
          findsNothing,
        );

        // 5. U12 Playback disconnect -> pauses + shows persistent player toast,
        //    reconnect clears toast and does NOT auto-resume; □ toggles play/pause.
        final shellCtx = tester.element(find.byType(EvShell));
        final openFuture = EvPlayer.open(
          shellCtx,
          PlayTarget(itemId: fakeItem.id),
        );
        await _pumpWait(
          tester,
          () =>
              playback.lastSession != null &&
              find.byType(EvPlayerPage).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 10),
        );
        final session = playback.lastSession!;
        expect(session.snapshot.phase, PlaybackPhase.playing);

        // Disconnect gamepad during playback -> pauses + shows top player toast.
        padConns.add(
          GamepadConnectionEvent(
            gamepadId: 'pad-ds5',
            name: 'DualSense Wireless Controller',
            type: GamepadConnectionEventType.disconnected,
          ),
        );
        await _pumpWait(
          tester,
          () =>
              session.snapshot.phase == PlaybackPhase.paused &&
              find
                  .text('手柄已断开 · 已暂停，连上后按播放继续')
                  .evaluate()
                  .isNotEmpty,
          timeout: const Duration(seconds: 5),
        );
        expect(session.snapshot.phase, PlaybackPhase.paused);
        expect(find.text('手柄已断开 · 已暂停，连上后按播放继续'), findsOneWidget);

        // Reconnect -> clears toast, stays paused (never auto-resumes).
        padConns.add(
          GamepadConnectionEvent(
            gamepadId: 'pad-ds5',
            name: 'DualSense Wireless Controller',
            type: GamepadConnectionEventType.connected,
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(session.snapshot.phase, PlaybackPhase.paused);
        expect(EvPlayer.persistentNoticeListenable.value, isNull);

        // Press □ (GamepadButton.x) -> resumes playback.
        await tapPad(GamepadButton.x);
        await tester.pump(const Duration(milliseconds: 250));
        expect(session.snapshot.phase, PlaybackPhase.playing);

        // Exit player cleanly (pump frames so route pop transition completes).
        var openDone = false;
        unawaited(openFuture.whenComplete(() => openDone = true));
        await EvPlayer.closeActiveSession();
        if (shellCtx.mounted) {
          Navigator.of(shellCtx, rootNavigator: true).pop();
        }
        await _pumpWait(
          tester,
          () => openDone,
          timeout: const Duration(seconds: 10),
        );
        expect(openDone, isTrue);
      } finally {
        EvPlayer.pageBuilder = prevBuilder;
        EvPlayer.setPersistentNotice(null);
        await host.dispose();
        await padEvents.close();
        await padConns.close();
        await prefs.close();
        await accounts.close();
      }
    },
    skip: !hasCredentials,
  );
}
