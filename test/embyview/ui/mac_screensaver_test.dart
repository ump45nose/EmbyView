import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Page, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/prefs/account_idle.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/shell/ev_screensaver.dart';

final Uint8List _kPng = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==');

class _Preview implements PreviewRef {
  const _Preview(this.id, this.name);
  @override final String id, name;
  @override Duration? get duration => const Duration(minutes: 2);
}

class _Art implements ArtworkRef {
  _Art(this.id) : cacheKey = 'saver_$id', image = MemoryImage(_kPng);
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  @override ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1920;
  @override int? get height => 1080;
}

MediaCard _card(String id, String title, {MediaKind kind = MediaKind.movie, int? year, String? series, int? s, int? e, Duration? dur, bool logo = true}) {
  final bg = _Art('${id}_bg'), plan = ArtworkPlan(layers: [ArtworkLayer(source: bg, fit: ArtworkFit.cover)], fallbackColor: 0xFF1F2A3A);
  return MediaCard(
    id: id, kind: kind, title: title, year: year, seriesName: series, seasonNumber: s, episodeNumber: e, duration: dur,
    art: CardArtwork(poster: plan, landscape: plan, stage: plan, backdrops: [bg], logo: logo ? _Art('${id}_logo') : null),
  );
}

class _Prefs implements EmbyViewPreferences {
  _Prefs([this._cur = const LocalPreferences()]);
  LocalPreferences _cur;
  final _c = StreamController<LocalPreferences>.broadcast();
  @override LocalPreferences get current => _cur;
  @override Stream<LocalPreferences> get changes => _c.stream;
  @override Future<void> update(LocalPreferences v) async { _cur = v; _c.add(v); }
  @override Future<Set<SecretKind>> configuredSecrets() async => const {};
  Future<void> close() => _c.close();
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Accounts implements EmbyViewAccounts {
  _Accounts(this._snap);
  AccountSnapshot _snap;
  final _c = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override AccountSnapshot get snapshot => _snap;
  @override Stream<AccountSnapshot> get changes => _c.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  void emit(AccountSnapshot next) { _snap = next; _c.add(next); }
  Future<void> close() => _c.close();
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Data implements EmbyViewData {
  _Data(this.homeData);
  final HomeData homeData;
  @override Future<List<ZoneTile>> zones() async => homeData.zones;
  @override Future<HomeData> home({required ShelfSort seriesSort}) async => homeData;
  @override Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();
  @override Future<Page<ResumeCard>> continueWatching({String? zoneId, int offset = 0, int limit = 20}) async =>
      Page(items: homeData.continueWatching, total: homeData.continueWatching.length);
  @override Future<ZoneFacets> customZoneFacets() async => const ZoneFacets();
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Immersion implements ImmersionPlayback {
  final _c = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  ImmersionSnapshot _snap = const ImmersionSnapshot();
  int stopCalls = 0;
  @override ImmersionSnapshot get snapshot => _snap;
  @override Stream<ImmersionSnapshot> get changes => _c.stream;
  @override Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override Future<void> showMutedVideo(PreviewRef? video) async {}
  @override Future<void> playTheme(PreviewRef? song) async {
    _snap = ImmersionSnapshot(theme: song == null ? PreviewState.idle : PreviewState.ready);
    _c.add(_snap);
  }
  @override Future<void> setThemeMuted(bool muted) async {}
  @override Future<void> stop() async { stopCalls++; _snap = const ImmersionSnapshot(); _c.add(_snap); }
  Future<void> close() => _c.close();
}

AccountSnapshot _signedIn(String id, String name) => AccountSnapshot(
  phase: AccountPhase.signedIn, current: AccountProfile(id: id, displayName: name),
  profiles: [AccountProfile(id: id, displayName: name)], sessionId: 'sess_$id',
);

HomeData _sampleHome() => HomeData(
  continueWatching: [
    ResumeCard(
      card: _card('shogun_e4', '八重篱', kind: MediaKind.episode, series: '幕府将军', year: 2024, s: 1, e: 4, dur: const Duration(minutes: 60)),
      target: const PlayTarget(itemId: 'shogun_e4', episodeNumber: 4),
      position: const Duration(minutes: 38), duration: const Duration(minutes: 60),
    ),
  ],
  recentMovies: HomeShelf(id: 'recent', title: '最近', items: [_card('dune_2', '沙丘2', year: 2024, logo: false)]),
);

({EmbyViewServices services, _Prefs prefs, _Accounts accounts, _Immersion imm, AccountIdleService idle}) _makeEnv({
  LocalPreferences prefs = const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(minutes: 1)),
  String userId = 'u1', String userName = 'Alice', HomeData? home,
}) {
  final p = _Prefs(prefs), a = _Accounts(_signedIn(userId, userName)), im = _Immersion();
  final idle = AccountIdleService(preferences: p, onIdle: im.stop);
  final svc = EmbyViewServices(preferences: p, accounts: a, sessionId: 'sess_$userId', data: _Data(home ?? _sampleHome()), immersion: im, idle: idle);
  return (services: svc, prefs: p, accounts: a, imm: im, idle: idle);
}

void main() {
  group('W4.2 Mac screensaver', () {
    testWidgets('C4.3: idle shows backdrop carousel, time-only clock, and ClearLogo/title across Cinema/Paper & sizes', (tester) async {
      for (final (size, mode) in [
        (const Size(1440, 900), ThemeMode.cinema), (const Size(1440, 900), ThemeMode.paper),
        (const Size(2560, 1440), ThemeMode.cinema), (const Size(2560, 1440), ThemeMode.paper),
      ]) {
        tester.view..physicalSize = size..devicePixelRatio = 1.0;
        final env = _makeEnv(prefs: LocalPreferences(theme: mode, screensaverEnabled: true, screensaverDelay: const Duration(minutes: 1)));

        await tester.pumpWidget(MaterialApp(home: EvShell(
          services: env.services, configureWindow: false, enableStageMotion: false,
          screensaverClock: () => DateTime(2026, 12, 5, 9, 5),
          screensaverCycleDuration: const Duration(seconds: 5),
          homeBuilder: (_) => const Center(child: Text('HOME')),
        )));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_screensaver')), findsNothing);

        await tester.pump(const Duration(minutes: 1, seconds: 1));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);
        final clockFinder = find.byKey(const Key('ev_screensaver_clock'));
        expect(clockFinder, findsOneWidget);
        expect(find.descendant(of: clockFinder, matching: find.text('09:05')), findsOneWidget);
        expect(find.descendant(of: clockFinder, matching: find.byType(Text)), findsOneWidget);
        expect(find.textContaining('12 月'), findsNothing);
        expect(find.textContaining('周六'), findsNothing);
        expect(find.byKey(const Key('ev_screensaver_logo')), findsOneWidget);
        expect(find.textContaining('第 1 季第 4 集'), findsNothing);

        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_screensaver_title')), findsOneWidget);
        expect(find.text('沙丘2'), findsOneWidget);
        expect(find.text('沙丘2 · 2024'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        unawaited(env.idle.close()); unawaited(env.prefs.close()); unawaited(env.accounts.close()); unawaited(env.imm.close());
        await tester.pump();
      }
      tester.view.reset();
    });

    testWidgets('C4.3: mouse hover/click/scroll and key wake screensaver without leaking to underlying page', (tester) async {
      tester.view..physicalSize = const Size(1440, 900)..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final env = _makeEnv();
      var taps = 0, keys = 0;
      final scroll = ScrollController(), focus = FocusNode();
      addTearDown(() async { scroll.dispose(); focus.dispose(); await env.idle.close(); await env.prefs.close(); await env.accounts.close(); await env.imm.close(); });

      await tester.pumpWidget(MaterialApp(home: EvShell(
        services: env.services, configureWindow: false, enableStageMotion: false,
        homeBuilder: (_) => SingleChildScrollView(controller: scroll, child: SizedBox(height: 2400, child: Align(
          alignment: Alignment.topCenter,
          child: Padding(padding: const EdgeInsets.only(top: 260), child: Focus(
            focusNode: focus,
            onKeyEvent: (_, e) { if (e is KeyDownEvent || e is KeyUpEvent) { keys++; return KeyEventResult.handled; } return KeyEventResult.ignored; },
            child: GestureDetector(key: const Key('under_btn'), onTap: () => taps++, child: const SizedBox(width: 240, height: 80, child: Center(child: Text('BTN')))),
          )),
        ))),
      )));
      await tester.pumpAndSettle();

      Future<void> enterIdle() async {
        await tester.pump(const Duration(minutes: 1, seconds: 1));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);
      }

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(100, 100));
      await mouse.moveTo(const Offset(110, 100));
      await tester.pump();

      await enterIdle();
      await mouse.moveTo(const Offset(160, 120));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);

      await enterIdle();
      await tester.tapAt(tester.getCenter(find.byKey(const Key('under_btn'))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(taps, 0);

      await enterIdle();
      tester.binding.handlePointerEvent(const PointerScrollEvent(position: Offset(720, 450), scrollDelta: Offset(0, 180)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(scroll.offset, 0.0);

      focus.requestFocus();
      await tester.pump();
      await enterIdle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(keys, 0);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Back delivered as an action (Android 13+ TV) wakes the screensaver and goes nowhere', (tester) async {
      final env = _makeEnv();
      addTearDown(() async { await env.idle.close(); await env.prefs.close(); await env.accounts.close(); await env.imm.close(); });
      var backs = 0;
      final shell = EvShellController()..onBack = () { backs++; return true; };
      await tester.pumpWidget(MaterialApp(home: EvScreensaverHost(services: env.services, shell: shell, child: const Text('page'))));
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);

      expect(shell.handleMenuAction(EvMenuAction.back), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(backs, 0);

      expect(shell.handleMenuAction(EvMenuAction.back), isTrue);
      expect(backs, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('C4.3: modals/menus/dialogs block IdleBlock.modal, disabling prevents entry, account switch clears slides', (tester) async {
      tester.view..physicalSize = const Size(1440, 900)..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final envA = _makeEnv();
      final envB = _makeEnv(
        userId: 'u2', userName: 'Bob',
        home: HomeData(recentMovies: HomeShelf(id: 'b', title: '最近', items: [_card('b1', '星际穿越', year: 2014, logo: false)])),
      );
      final shell = EvShellController();
      final svcNotifier = ValueNotifier<EmbyViewServices>(envA.services);
      addTearDown(() async {
        shell.dispose(); svcNotifier.dispose();
        await envA.idle.close(); await envA.prefs.close(); await envA.accounts.close(); await envA.imm.close();
        await envB.idle.close(); await envB.prefs.close(); await envB.accounts.close(); await envB.imm.close();
      });

      await tester.pumpWidget(MaterialApp(home: ValueListenableBuilder<EmbyViewServices>(
        valueListenable: svcNotifier,
        builder: (_, svc, _) => EvShell(services: svc, controller: shell, configureWindow: false, enableStageMotion: false, homeBuilder: (_) => const Center(child: Text('HOME'))),
      )));
      await tester.pumpAndSettle();

      // Avatar menu -> modal blocked; close -> unblocked
      await tester.tap(find.byKey(const Key('ev_topbar_avatar')));
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, contains(IdleBlock.modal));
      await tester.pump(const Duration(minutes: 2));
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      await tester.tap(find.byKey(const Key('ev_avatar_menu_scrim')));
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      // Shortcuts overlay & modal dialog -> modal blocked; close -> unblocked
      shell.showShortcuts();
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, contains(IdleBlock.modal));
      shell.closeShortcuts();
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      final ctx = tester.element(find.text('HOME'));
      unawaited(showDialog<void>(context: ctx, builder: (_) => const Center(child: Text('DLG'))));
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, contains(IdleBlock.modal));
      Navigator.of(ctx).pop();
      await tester.pumpAndSettle();
      expect(envA.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      // Disable screensaver -> never enters; re-enable -> enters and shows Account A film
      await envA.prefs.update(envA.prefs.current.copyWith(screensaverEnabled: false));
      await tester.pump(const Duration(minutes: 2));
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      await envA.prefs.update(envA.prefs.current.copyWith(screensaverEnabled: true));
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('ev_saver_slide_shogun_e4')), findsOneWidget);

      // Switch account -> clears old slides immediately and shows Account B film on next idle
      envA.accounts.emit(_signedIn('u2', 'Bob'));
      envB.idle.reset();
      svcNotifier.value = envB.services;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('星际穿越'), findsOneWidget);
      expect(find.byKey(const ValueKey('ev_saver_slide_shogun_e4')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('C4.3b & Stage4: 1m delay + >2m mouse browsing keeps theme playing; 1m idle stops theme & shows screensaver; Stage4 overlays block modal', (tester) async {
      tester.view..physicalSize = const Size(1440, 900)..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final env = _makeEnv(prefs: const LocalPreferences(screensaverEnabled: true, screensaverDelay: Duration(minutes: 5), themeMusic: true));
      final shell = EvShellController();
      addTearDown(() async { shell.dispose(); await env.idle.close(); await env.prefs.close(); await env.accounts.close(); await env.imm.close(); });

      await tester.pumpWidget(MaterialApp(home: buildStageFourTestShell(services: env.services, shellController: shell, showOnboardingOverlay: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await env.imm.playTheme(const _Preview('t1', 'Theme'));
      await env.prefs.update(env.prefs.current.copyWith(screensaverDelay: const Duration(minutes: 1)));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(300, 300));

      // Continuous mouse move / scroll / click for 2m20s -> theme stays playing, no screensaver
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(seconds: 20));
        if (i % 3 == 0) { await mouse.moveTo(Offset(320.0 + i * 15, 320)); }
        else if (i % 3 == 1) { tester.binding.handlePointerEvent(const PointerScrollEvent(position: Offset(400, 400), scrollDelta: Offset(0, 60))); }
        else { await tester.tapAt(const Offset(500, 500)); }
        await tester.pump();
        expect(env.idle.snapshot.isIdle, isFalse);
        expect(env.imm.stopCalls, 0);
        expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      }

      // Stop mouse: 59s still active, +2s -> idle stops theme immediately and shows screensaver
      await tester.pump(const Duration(seconds: 59));
      expect(env.imm.stopCalls, 0);
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 50));
      expect(env.idle.snapshot.isIdle, isTrue);
      expect(env.imm.stopCalls, greaterThanOrEqualTo(1));
      expect(env.imm.snapshot.theme, PreviewState.idle);
      expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);

      await mouse.moveTo(const Offset(620, 420));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);

      // Stage 4 overlays (Command Palette & Settings Zone Editor) report IdleBlock.modal
      shell.onToggleCommandPalette?.call();
      await tester.pump();
      expect(env.idle.snapshot.blockers, contains(IdleBlock.modal));
      shell.onToggleCommandPalette?.call();
      await tester.pump();
      expect(env.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      shell.onManageZones?.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('ev_zone_add')));
      await tester.pump();
      expect(env.idle.snapshot.blockers, contains(IdleBlock.modal));
      await tester.tap(find.byKey(const Key('ev_zone_cancel')));
      await tester.pump();
      expect(env.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('trackpad PointerPanZoom keeps idle alive & wakes screensaver, while zero-delta hover does neither', (tester) async {
      tester.view..physicalSize = const Size(1440, 900)..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final env = _makeEnv();
      final scroll = ScrollController();
      addTearDown(() async { scroll.dispose(); await env.idle.close(); await env.prefs.close(); await env.accounts.close(); await env.imm.close(); });

      await tester.pumpWidget(MaterialApp(home: EvShell(
        services: env.services, configureWindow: false, enableStageMotion: false,
        homeBuilder: (_) => SingleChildScrollView(controller: scroll, child: const SizedBox(height: 2400)),
      )));
      await tester.pumpAndSettle();

      // Seed hover position, then send trackpad pan-zoom updates across 90s -> stays active.
      const hoverPos = Offset(300, 300);
      tester.binding.handlePointerEvent(const PointerHoverEvent(position: hoverPos));
      await tester.pump();

      const panDevice = 42;
      tester.binding.handlePointerEvent(const PointerPanZoomStartEvent(device: panDevice, position: Offset(720, 450)));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 30));
        tester.binding.handlePointerEvent(PointerPanZoomUpdateEvent(
          device: panDevice, position: const Offset(720, 450), pan: Offset(0, -40.0 * (i + 1)), panDelta: const Offset(0, -40),
        ));
        await tester.pump();
        expect(env.idle.snapshot.isIdle, isFalse);
        expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      }
      tester.binding.handlePointerEvent(const PointerPanZoomEndEvent(device: panDevice, position: Offset(720, 450)));
      await tester.pump();

      // Zero-delta synthetic hover at same position must NOT reset idle timer.
      await tester.pump(const Duration(seconds: 40));
      tester.binding.handlePointerEvent(const PointerHoverEvent(position: hoverPos));
      await tester.pump(const Duration(seconds: 21));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);

      // Zero-delta hover while screensaver is active must NOT wake it.
      tester.binding.handlePointerEvent(const PointerHoverEvent(position: hoverPos));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);

      // Trackpad two-finger scroll wakes screensaver without scrolling underlying page.
      final offsetBefore = scroll.offset;
      const wakeDevice = 43;
      tester.binding.handlePointerEvent(const PointerPanZoomStartEvent(device: wakeDevice, position: Offset(720, 450)));
      tester.binding.handlePointerEvent(const PointerPanZoomUpdateEvent(
        device: wakeDevice, position: Offset(720, 450), pan: Offset(0, -60), panDelta: Offset(0, -60),
      ));
      tester.binding.handlePointerEvent(const PointerPanZoomEndEvent(device: wakeDevice, position: Offset(720, 450)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(scroll.offset, offsetBefore);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Stage4: home avatar menu releases IdleBlock.modal on push, Cmd+K wake does not open palette, and shortcut recording blocks idle & ignores waking keys', (tester) async {
      tester.view..physicalSize = const Size(1440, 900)..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final env = _makeEnv();
      final shell = EvShellController();
      addTearDown(() async { shell.dispose(); await env.idle.close(); await env.prefs.close(); await env.accounts.close(); await env.imm.close(); });

      await tester.pumpWidget(MaterialApp(home: buildStageFourTestShell(services: env.services, shellController: shell, showOnboardingOverlay: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Open Home avatar menu -> modal blocked; jump to Stage 4 Settings -> modal block released!
      await tester.tap(find.byKey(const Key('ev_topbar_avatar')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(env.idle.snapshot.blockers, contains(IdleBlock.modal));
      shell.onOpenSettings?.call();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(env.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      // 2. Enter screensaver -> wake via Cmd+K must NOT penetrate to open Command Palette.
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);
      expect(shell.screensaverActive, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);
      expect(find.byKey(const Key('ev_palette_box')), findsNothing);
      expect(shell.screensaverActive, isFalse);

      // Subsequent Cmd+K after post-frame clears screensaverActive opens palette normally.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(find.byKey(const Key('ev_palette_box')), findsOneWidget);
      shell.onToggleCommandPalette?.call();
      await tester.pump();

      // 3. Shortcut recording acquires IdleBlock.modal, ignores keys while screensaverActive, and releases on cancel & dispose.
      await tester.tap(find.byKey(const Key('ev_settings_nav_shortcuts')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_playPause')));
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_recording_playPause')), findsOneWidget);
      expect(env.idle.snapshot.blockers, contains(IdleBlock.modal));
      await tester.pump(const Duration(minutes: 2));
      expect(find.byKey(const Key('ev_screensaver')), findsNothing);

      // While screensaverActive is true, recording handler ignores hardware keys.
      shell.setScreensaverActive(true);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_recording_playPause')), findsOneWidget);
      expect(env.prefs.current.shortcuts.bindingFor(ShortcutAction.playPause), ShortcutBinding.key(LogicalKeyboardKey.space));
      shell.setScreensaverActive(false);

      // Cancel recording -> modal block released.
      await tester.tap(find.byKey(const Key('ev_shortcut_cancel_playPause')));
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcut_recording_playPause')), findsNothing);
      expect(env.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));

      // Start recording again then dispose host -> modal block released cleanly.
      await tester.tap(find.byKey(const Key('ev_shortcut_bind_playPause')));
      await tester.pump();
      expect(env.idle.snapshot.blockers, contains(IdleBlock.modal));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(shell.hasModalBlock, isFalse);
      expect(env.idle.snapshot.blockers, isNot(contains(IdleBlock.modal)));
    });
  });
}
