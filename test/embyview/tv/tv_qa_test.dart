import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/services/deep_link_service.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/qa/qa.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

import 'tv_test_helpers.dart';

class _SpySubtitlePanel extends FakeTvSubtitlePanel {
  _SpySubtitlePanel(super.snapshot);
  int translateCalls = 0, retrySaveCalls = 0;
  @override Future<void> translate(String trackId) async => translateCalls++;
  @override Future<void> retrySave(String trackId) async => retrySaveCalls++;
}

class _MutableFakeAccounts extends Fake implements EmbyViewAccounts {
  _MutableFakeAccounts(this._snapshot);
  AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast(sync: true);
  final _notices = StreamController<ConnectionNoticeEvent>.broadcast(sync: true);
  void emit(AccountSnapshot next) { _snapshot = next; _changes.add(next); }
  @override AccountSnapshot get snapshot => _snapshot;
  @override Stream<AccountSnapshot> get changes => _changes.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => _notices.stream;
  Future<void> close() async { await _changes.close(); await _notices.close(); }
}

PlaybackSnapshot _epSnap({
  String itemId = 'ep_1', int generation = 1, PlaybackPhase phase = PlaybackPhase.playing,
  CreditsPromptState credits = CreditsPromptState.hidden,
}) => PlaybackSnapshot(
  generation: generation, target: PlayTarget(itemId: itemId), phase: phase,
  position: const Duration(minutes: 2), duration: const Duration(minutes: 45), creditsPrompt: credits,
  item: MediaCard(id: itemId, kind: MediaKind.episode, title: 'Ep 1', seriesId: 's1', seriesName: 'Show', seasonNumber: 1, episodeNumber: 1),
  nextEpisode: const MediaCard(id: 'ep_2', kind: MediaKind.episode, title: 'Ep 2', seriesId: 's1', seriesName: 'Show', seasonNumber: 1, episodeNumber: 2),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(EvTvQa.resetForTest);
  tearDown(() {
    EvTvQa.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(EvTvQa.channelName), null);
  });

  group('C1.8.1: no active run returns identical objects', () {
    test('claimSession, preferencesFor, subtitlesFor return original instances', () {
      final session = FakeTvPlaybackSession(_epSnap());
      final prefs = FakeTvPreferences();
      final subs = FakeTvSubtitles(_SpySubtitlePanel(const SubtitleSnapshot(generation: 1)));
      expect(EvTvQa.current.value, isNull);
      expect(identical(EvTvQa.claimSession(session), session), isTrue);
      expect(identical(EvTvQa.preferencesFor(prefs), prefs), isTrue);
      expect(identical(EvTvQa.subtitlesFor(subs), subs), isTrue);
      expect(EvTvQa.subtitlesFor(null), isNull);
    });
  });

  group('C1.8.2: scoping & functional-case rejection', () {
    test('second session, mismatched itemId, and fake=false are not wrapped', () {
      expect(EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', fake: true)), isNotNull);
      final wrongItem = FakeTvPlaybackSession(_epSnap(itemId: 'ep_other'));
      expect(identical(EvTvQa.claimSession(wrongItem), wrongItem), isTrue);

      final first = FakeTvPlaybackSession(_epSnap(itemId: 'ep_1'));
      final wrapped = EvTvQa.claimSession(first);
      expect(wrapped, isA<EvTvQaSession>());
      expect(identical(wrapped, first), isFalse);

      final second = FakeTvPlaybackSession(_epSnap(itemId: 'ep_1'));
      expect(identical(EvTvQa.claimSession(second), second), isTrue);

      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', fake: false));
      final nonFake = FakeTvPlaybackSession(_epSnap(itemId: 'ep_1'));
      expect(identical(EvTvQa.claimSession(nonFake), nonFake), isTrue);
    });

    test('functional cases reject theme or fake and keep current null', () {
      expect(EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_1', fake: true)), isNull);
      expect(EvTvQa.current.value, isNull);
      expect(EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-detail', itemId: 'm_1', theme: ThemeMode.paper)), isNull);
      expect(EvTvQa.current.value, isNull);
      final ok = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_1', startAt: Duration(seconds: 30)));
      expect(ok, isNotNull);
      expect(EvTvQa.current.value, same(ok));
    });
  });

  group('C1.8.3: swallowed operations per frozen field', () {
    test('phase/failure freeze swallows resume and retryOpen; unfrozen ops forward', () async {
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p22-error-115', itemId: 'ep_1', fake: true));
      final real = FakeTvPlaybackSession(_epSnap());
      final wrapped = EvTvQa.claimSession(real) as EvTvQaSession;
      expect(real.pauseCalls, 1);
      expect(wrapped.snapshot.phase, PlaybackPhase.failed);
      expect(wrapped.snapshot.failure?.code, 'rateLimited115');
      await wrapped.resume(); await wrapped.retryOpen();
      expect(real.resumeCalls, 0); expect(real.retryOpenCalls, 0);
      await wrapped.seek(const Duration(seconds: 42)); await wrapped.pause();
      expect(real.seeks, [const Duration(seconds: 42)]); expect(real.pauseCalls, 2);
    });

    test('credits freeze swallows playNext and dismissCreditsPrompt', () async {
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', fake: true));
      final real = FakeTvPlaybackSession(_epSnap());
      final wrapped = EvTvQa.claimSession(real) as EvTvQaSession;
      expect(wrapped.snapshot.creditsPrompt, CreditsPromptState.countingDown);
      await wrapped.playNext(finishCurrent: true); await wrapped.dismissCreditsPrompt();
      expect(real.playNextCalls, 0); expect(real.dismissCreditsCalls, 0);
      await wrapped.seek(const Duration(seconds: 15));
      expect(real.seeks, [const Duration(seconds: 15)]);
    });

    test('intro freeze swallows skipIntro', () async {
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p20-skip-intro', itemId: 'ep_1', fake: true));
      final real = FakeTvPlaybackSession(_epSnap());
      final wrapped = EvTvQa.claimSession(real) as EvTvQaSession;
      expect(wrapped.snapshot.canSkipIntro, isTrue);
      await wrapped.skipIntro();
      expect(real.skipIntroCalls, 0);
      await wrapped.pause();
      expect(real.pauseCalls, 1);
    });

    test('audioOutput freeze swallows selectAudioOutput, toggleAudioOutput, openAudioOutputSettings', () async {
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p04-pop-audio-bt', itemId: 'ep_1', fake: true));
      final real = FakeTvPlaybackSession(_epSnap());
      final wrapped = EvTvQa.claimSession(real) as EvTvQaSession;
      expect(wrapped.snapshot.audioOutput.current?.kind, AudioOutputKind.bluetooth);
      await wrapped.selectAudioOutput('qa_hdmi'); await wrapped.toggleAudioOutput(); await wrapped.openAudioOutputSettings();
      expect(real.selectedOutputs, isEmpty); expect(real.toggleAudioOutputCalls, 0); expect(real.openBtSettingsCalls, 0);
      await wrapped.pause();
      expect(real.pauseCalls, 1);
    });

    test('aiRun freeze swallows SubtitlePanel.translate and retrySave', () async {
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p02-scrub-aurora', itemId: 'ep_1', fake: true));
      final realPanel = _SpySubtitlePanel(const SubtitleSnapshot(generation: 1));
      final wrappedSubs = EvTvQa.subtitlesFor(FakeTvSubtitles(realPanel));
      expect(wrappedSubs, isA<EvTvQaSubtitles>());
      final panel = wrappedSubs!.bind(FakeTvPlaybackSession(_epSnap()));
      expect(panel.snapshot.ai?.state, AiRunState.generating);
      await panel.translate('sub_1'); await panel.retrySave('sub_1');
      expect(realPanel.translateCalls, 0); expect(realPanel.retrySaveCalls, 0);
    });
  });

  group('C1.8.4: all five end reasons restore state transparently', () {
    for (final reason in EvTvQaEndReason.values) {
      test('end by ${reason.name}', () async {
        final realPrefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
        final realPanel = _SpySubtitlePanel(const SubtitleSnapshot(generation: 1));
        final realSession = FakeTvPlaybackSession(_epSnap());
        final nav = EvTvNavController(initialRoute: const EvTvHomeRoute())..push(const EvTvDetailRoute('ep_1'));
        final stackBefore = nav.stack.map((e) => e.route.routeKey).toList();

        final run = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p02-scrub-aurora', itemId: 'ep_1', theme: ThemeMode.paper, fake: true))!;
        final wSession = EvTvQa.claimSession(realSession) as EvTvQaSession;
        final wPrefs = EvTvQa.preferencesFor(realPrefs) as EvTvQaPreferences;
        final wPanel = EvTvQa.subtitlesFor(FakeTvSubtitles(realPanel))!.bind(wSession);

        await wPrefs.update(wPrefs.current.copyWith(autoPlayNext: false));
        expect(realPrefs.current.theme, ThemeMode.cinema);
        expect(realPrefs.current.autoPlayNext, isFalse);

        final snaps = <PlaybackSnapshot>[]; final prefs = <LocalPreferences>[]; final subs = <SubtitleSnapshot>[];
        final s1 = wSession.changes.listen(snaps.add);
        final s2 = wPrefs.changes.listen(prefs.add);
        final s3 = wPanel.changes.listen(subs.add);

        switch (reason) {
          case EvTvQaEndReason.newCase: EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'b01-home-cinema'));
          case EvTvQaEndReason.normalLaunch: EvTvQa.handleNormalLaunch();
          case EvTvQaEndReason.playerExit: await wSession.close();
          case EvTvQaEndReason.generationChanged: realSession.emit(_epSnap(itemId: 'ep_2', generation: 2));
          case EvTvQaEndReason.accountChanged: EvTvQa.handleAccountChanged();
        }

        expect(run.ended, isTrue);
        expect(run.endReason, reason);
        expect(wSession.qaFlags.value, EvTvPlayerQaFlags.none);
        expect(snaps, isNotEmpty);
        expect(wPrefs.current.theme, ThemeMode.cinema);
        expect(prefs.map((p) => p.theme), contains(ThemeMode.cinema));
        expect(subs.last.ai, isNull);
        expect(nav.stack.map((e) => e.route.routeKey).toList(), stackBefore);

        await wSession.resume(); await wSession.playNext();
        expect(realSession.resumeCalls, 1); expect(realSession.playNextCalls, 1);
        await wPanel.translate('sub_1'); await wPanel.retrySave('sub_1');
        expect(realPanel.translateCalls, 1); expect(realPanel.retrySaveCalls, 1);
        await s1.cancel(); await s2.cancel(); await s3.cancel(); nav.dispose(); await realPrefs.close();
      });
    }
  });

  group('C1.8.5: sequential isolation (A5 widget sequence)', () {
    testWidgets('p21 fake -> normalLaunch -> f-play real credits -> p22 fake -> account switch', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final realPrefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = _MutableFakeAccounts(const AccountSnapshot(
        phase: AccountPhase.signedIn, current: AccountProfile(id: 'u1', displayName: 'U1', serverId: 'srv_1'),
        serverAddress: 'http://192.0.2.10:8096', sessionId: 'sess_1',
      ));
      final accSub = accounts.changes.listen((_) => EvTvQa.handleAccountChanged());
      addTearDown(() async { await accSub.cancel(); await accounts.close(); await realPrefs.close(); });
      EmbyViewServices buildServices() => EmbyViewServices(preferences: realPrefs, accounts: accounts, sessionId: accounts.snapshot.sessionId);

      // 1. p21 + fake + paper theme
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', theme: ThemeMode.paper, fake: true));
      final s1 = FakeTvPlaybackSession(_epSnap());
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvPlayerPage(session: EvTvQa.claimSession(s1), services: EvTvQa.servicesFor(buildServices()),
          initialControlsVisible: false, skipOpeningOverlay: true, creditsCountdownDuration: const Duration(seconds: 2)),
      ));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsOneWidget);
      expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_player_page')))).isPaper, isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(s1.playNextCalls, 0);

      // 2. onNormalLaunch -> credits card gone, theme back to cinema
      EvTvQa.handleNormalLaunch();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
      expect(EvTvQa.current.value, isNull);
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsNothing);
      expect(EvTheme.of(tester.element(find.byKey(const Key('ev_tv_player_page')))).isPaper, isFalse);

      // 3. f-play real credits -> playNext fires once
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_1'));
      final s2 = FakeTvPlaybackSession(_epSnap());
      expect(identical(EvTvQa.claimSession(s2), s2), isTrue);
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvPlayerPage(key: const ValueKey('step3'), session: s2, services: EvTvQa.servicesFor(buildServices()),
          initialControlsVisible: false, skipOpeningOverlay: true, creditsCountdownDuration: const Duration(seconds: 2)),
      ));
      await tester.pump();
      s2.emit(_epSnap(credits: CreditsPromptState.countingDown));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(s2.playNextCalls, 1);

      // 4. p22 + fake -> account switch ends run, error card gone, retryOpen 0, next session unwrapped
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p22-error-115', itemId: 'ep_1', fake: true));
      final s3 = FakeTvPlaybackSession(_epSnap());
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvPlayerPage(key: const ValueKey('step4'), session: EvTvQa.claimSession(s3),
          services: EvTvQa.servicesFor(buildServices()), initialControlsVisible: false, retryCountdownSeconds: 2),
      ));
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_player_opening_retry')), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(s3.retryOpenCalls, 0);

      accounts.emit(const AccountSnapshot(
        phase: AccountPhase.signedIn, current: AccountProfile(id: 'u2', displayName: 'U2', serverId: 'srv_1'),
        serverAddress: 'http://192.0.2.10:8096', sessionId: 'sess_2',
      ));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
      expect(EvTvQa.current.value, isNull);
      expect(find.byKey(const Key('ev_tv_player_opening_retry')), findsNothing);
      expect(s3.retryOpenCalls, 0);
      final nextSession = FakeTvPlaybackSession(_epSnap());
      expect(identical(EvTvQa.claimSession(nextSession), nextSession), isTrue);
    });
  });

  group('C1.8.6: case table covers all 39 index.json IDs and f-* cases stay clean', () {
    test('all 39 index.json IDs exist in EvTvQa.cases', () {
      const ids = <String>[
        'b01-home-cinema', 'b02-home-paper', 'b03-zone-anime', 'b04-wall-movie', 'b05-wall-filter',
        'b06-detail-tv', 'b07-detail-movie', 'b08-collection', 'b09-person', 'b10-search',
        'b11-settings-account', 'b12-settings-look-paper', 'b13-profiles', 'b14-login-server',
        'b15-saver', 'b16-vocab-cinema', 'b17-vocab-paper', 'p01-osd-bottom', 'p02-scrub-aurora',
        'p03-pop-subs', 'p04-pop-audio-bt', 'p05-pop-audio-nobt', 'p06-pop-speed', 'p07-drawer-eps',
        'p08-drawer-cast', 'p09-person-modal', 'p10-right-subs-ovl', 'p11-right-subs-search',
        'p12-right-play-stats', 'p13-left-learn-cinema', 'p14-left-learn-paper', 'p15-learn-menu-pop',
        'p16-learn-dict-card', 'p17-pause-cinema', 'p18-pause-paper', 'p19-lock-capsule',
        'p20-skip-intro', 'p21-credits-next', 'p22-error-115',
      ];
      expect(ids.length, 39);
      for (final id in ids) { expect(EvTvQa.cases.containsKey(id), isTrue, reason: 'Missing $id'); }
    });

    test('f-* functional cases have no freeze, pinTransient, or beforeFreeze', () {
      final functional = EvTvQa.cases.values.where((c) => c.id.startsWith('f-')).toList();
      expect(functional.map((c) => c.id), containsAll(['f-detail', 'f-play']));
      for (final c in functional) {
        expect(c.visualOnly, isFalse); expect(c.freeze, isNull);
        expect(c.pinTransient, isFalse); expect(c.beforeFreeze, isNull);
      }
    });
  });

  group('C1.8.7: upstream DeepLinkService ignores tv-qa', () {
    test('DeepLinkService.routeForDeepLink returns null for moonfin://tv-qa?case=x&item=y', () {
      expect(DeepLinkService.routeForDeepLink(Uri.parse('moonfin://tv-qa?case=x&item=y')), isNull);
      expect(DeepLinkService.routeForDeepLink(Uri.parse('moonfin://tv-qa?case=p22-error-115&item=1&fake=1')), isNull);
    });
  });

  group('MethodChannel attach & cold/warm dispatch', () {
    test('attach consumes cold-start case and handles warm onCase / onNormalLaunch', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel(EvTvQa.channelName), (call) async =>
              call.method == 'takeLaunchCase' ? <String, String>{'case': 'f-detail', 'item': 'm_42'} : null);
      await EvTvQa.attach();
      expect(EvTvQa.current.value?.launch.caseId, 'f-detail');
      expect(EvTvQa.current.value?.launch.itemId, 'm_42');

      const codec = StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        EvTvQa.channelName, codec.encodeMethodCall(const MethodCall('onCase', <String, String>{'case': 'b02-home-paper', 'theme': 'paper'})), (_) {},
      );
      expect(EvTvQa.current.value?.launch.caseId, 'b02-home-paper');
      expect(EvTvQa.current.value?.launch.theme, ThemeMode.paper);

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        EvTvQa.channelName, codec.encodeMethodCall(const MethodCall('onNormalLaunch')), (_) {},
      );
      expect(EvTvQa.current.value, isNull);
    });
  });

  group('EvTvQaPlayerHost initialControlsVisible regression (G3)', () {
    testWidgets('normal playback and f-play start at none; p01-osd-bottom starts at bottomBar', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Normal playback (run == null) -> surface == none
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvQaPlayerHost(key: const ValueKey('normal'), session: FakeTvPlaybackSession(_epSnap())),
      ));
      await tester.pump();
      expect(tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller.surface.value,
          const EvTvPlayerSurface.none());

      // Functional case f-play -> surface == none
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_1'));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvQaPlayerHost(key: const ValueKey('f-play'), session: FakeTvPlaybackSession(_epSnap())),
      ));
      await tester.pump();
      expect(tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller.surface.value,
          const EvTvPlayerSurface.none());

      // Visual preset p01-osd-bottom -> surface == bottomBar
      EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p01-osd-bottom', itemId: 'ep_1', fake: true));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvQaPlayerHost(key: const ValueKey('p01'), session: FakeTvPlaybackSession(_epSnap())),
      ));
      await tester.pump();
      expect(tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller.surface.value,
          const EvTvPlayerSurface.bottomBar());
    });
  });

  group('EvTvQa.dispatchRun playback host & lifecycle regression', () {
    testWidgets('direct playback cases mount EvTvPlayerPage (never minimal fallback) and switch cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prevPageBuilder = EvPlayer.pageBuilder;
      EvPlayer.pageBuilder = null;
      addTearDown(() => EvPlayer.pageBuilder = prevPageBuilder);

      final realPrefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = _MutableFakeAccounts(const AccountSnapshot(
        phase: AccountPhase.signedIn, current: AccountProfile(id: 'u1', displayName: 'U1', serverId: 'srv_1'),
        serverAddress: 'http://192.0.2.10:8096', sessionId: 'sess_1',
      ));
      final nav = EvTvNavController(initialRoute: const EvTvHomeRoute());
      final openedSessions = <FakeTvPlaybackSession>[];
      late EmbyViewServices services;
      services = EmbyViewServices(
        preferences: realPrefs,
        accounts: accounts,
        sessionId: 'sess_1',
        openPlayer: (ctx, target, {origin, art}) async {
          await EvPlayer.open(
            ctx, target,
            playback: _FakePlayback((t) {
              final s = FakeTvPlaybackSession(_epSnap(itemId: t.itemId));
              openedSessions.add(s);
              return s;
            }),
            builder: (innerCtx, session, {origin, art}) => EvTvQaPlayerHost(session: session, services: services, art: art),
          );
        },
      );
      addTearDown(() async { nav.dispose(); await accounts.close(); await realPrefs.close(); });

      late BuildContext hostCtx;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) { hostCtx = ctx; return const SizedBox.expand(key: Key('qa_host_root')); },
          ),
        ),
      ));
      await tester.pump();

      void closePlayer() {
        if (!EvPlayer.isOpening) return;
        unawaited(EvPlayer.closeActiveSession());
        final n = Navigator.maybeOf(hostCtx, rootNavigator: true);
        if (n != null && n.canPop()) unawaited(n.maybePop());
      }

      // 1. p21-credits-next + fake -> EvTvPlayerPage with credits overlay (never ev_minimal_player_page)
      final run1 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', fake: true))!;
      unawaited(EvTvQa.dispatchRun(run: run1, context: hostCtx, nav: nav, services: services, closeActivePlayer: closePlayer));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ev_minimal_player_page')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsOneWidget);

      // 2. onNormalLaunch -> credits overlay gone, player still open on real playback
      EvTvQa.handleNormalLaunch();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('ev_tv_credits_overlay')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);

      // 3. Switch directly to p17-pause-cinema while player is open -> closes old, opens new, pauses with hints + card
      final run2 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p17-pause-cinema', itemId: 'ep_1', fake: true))!;
      unawaited(EvTvQa.dispatchRun(run: run2, context: hostCtx, nav: nav, services: services, closeActivePlayer: closePlayer));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.byKey(const Key('ev_minimal_player_page')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);

      // 4. Switch directly to f-play -> EvTvPlayerPage at surface none
      final run3 = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_1'))!;
      unawaited(EvTvQa.dispatchRun(run: run3, context: hostCtx, nav: nav, services: services, closeActivePlayer: closePlayer));
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.byKey(const Key('ev_minimal_player_page')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_page')), findsOneWidget);
      expect(tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller.surface.value,
          const EvTvPlayerSurface.none());

      closePlayer();
      await tester.pump(); await tester.pump(const Duration(milliseconds: 500));
    });

    test('generation 0 -> 1 startup keeps QA run alive; subsequent generation 1 -> 2 or itemId change ends run', () async {
      final run = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p21-credits-next', itemId: 'ep_1', fake: true))!;
      final real = FakeTvPlaybackSession(PlaybackSnapshot(
        generation: 0,
        target: const PlayTarget(itemId: 'ep_1', seriesId: 's1', seasonId: 'sea_1', episodeNumber: 1),
        phase: PlaybackPhase.preparing,
      ));
      final wrapped = EvTvQa.claimSession(real) as EvTvQaSession;
      expect(run.ended, isFalse);

      // Real MoonfinPlaybackSession async open transitions generation 0 -> 1 for the same itemId.
      real.emit(_epSnap(itemId: 'ep_1', generation: 1, phase: PlaybackPhase.playing));
      expect(run.ended, isFalse);
      expect(wrapped.snapshot.creditsPrompt, CreditsPromptState.countingDown);
      expect(wrapped.qaFlags.value.isFrozen(EvTvQaField.credits), isTrue);

      // Subsequent episode switch (generation 1 -> 2) ends the run.
      real.emit(_epSnap(itemId: 'ep_2', generation: 2, phase: PlaybackPhase.playing));
      expect(run.ended, isTrue);
      expect(run.endReason, EvTvQaEndReason.generationChanged);
      expect(wrapped.qaFlags.value, EvTvPlayerQaFlags.none);
    });

    testWidgets('p17 pauseOnReady shows pause card & hints immediately without 1.5s wait; p22 shows error card immediately with prefetched title', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. p17-pause-cinema starting from generation 0 preparing -> generation 1 playing -> instant pause card + pinned hints.
      final p17Run = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p17-pause-cinema', itemId: 'ep_1', theme: ThemeMode.cinema, fake: true))!;
      final p17Real = FakeTvPlaybackSession(const PlaybackSnapshot(
        generation: 0, target: PlayTarget(itemId: 'ep_1'), phase: PlaybackPhase.preparing,
      ));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvQaPlayerHost(key: const ValueKey('p17_gen0'), session: p17Real),
      ));
      await tester.pump();
      expect(p17Run.ended, isFalse);

      p17Real.emit(_epSnap(itemId: 'ep_1', generation: 1, phase: PlaybackPhase.playing));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(p17Run.ended, isFalse);
      expect(p17Real.pauseCalls, 1);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      // Pinned hints stay visible well past 3s.
      await tester.pump(const Duration(seconds: 5));
      expect(find.byKey(const Key('ev_tv_pause_hints')), findsOneWidget);

      // 2. p22-error-115 starting from generation 0 preparing with item == null -> immediate 115 error card using prefetchedItem title.
      final p22Run = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'p22-error-115', itemId: 'ep_1', fake: true))!;
      p22Run.prefetchedItem = const MediaCard(id: 'ep_1', kind: MediaKind.episode, title: '预取剧集标题', seriesId: 's1');
      final p22Real = FakeTvPlaybackSession(const PlaybackSnapshot(
        generation: 0, target: PlayTarget(itemId: 'ep_1'), phase: PlaybackPhase.preparing,
      ));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: EvTvQaPlayerHost(key: const ValueKey('p22_gen0'), session: p22Real),
      ));
      await tester.pump();
      expect(p22Run.ended, isFalse);
      expect(find.byKey(const Key('ev_tv_player_error_card')), findsOneWidget);
      expect(find.text('预取剧集标题'), findsOneWidget);
      expect(find.text('115 暂时限制了播放'), findsOneWidget);

      // When real session reaches playing on generation 1, run stays alive and pauses real playback in background.
      p22Real.emit(_epSnap(itemId: 'ep_1', generation: 1, phase: PlaybackPhase.playing));
      await tester.pump();
      expect(p22Run.ended, isFalse);
      expect(p22Real.pauseCalls, 1);
      expect(find.byKey(const Key('ev_tv_player_error_card')), findsOneWidget);
    });

    testWidgets('dispatchRun prefetches detail metadata, forwards art, and pushes EvTvDetailRoute (online & offline)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final realPrefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
      final accounts = _MutableFakeAccounts(const AccountSnapshot(
        phase: AccountPhase.signedIn, current: AccountProfile(id: 'u1', displayName: 'U1', serverId: 'srv_1'),
        serverAddress: 'http://192.0.2.10:8096', sessionId: 'sess_1',
      ));
      final nav = EvTvNavController(initialRoute: const EvTvHomeRoute());
      addTearDown(() async { nav.dispose(); await accounts.close(); await realPrefs.close(); });

      late BuildContext hostCtx;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) { hostCtx = ctx; return const SizedBox.expand(key: Key('qa_dispatch_root')); },
          ),
        ),
      ));
      await tester.pump();

      // 1. Online episode: fills seriesId / seasonId / episodeNumber / art and pushes EvTvDetailRoute(seriesId).
      final artRef = SpyArtworkRef('ep_logo');
      final openedTargets = <PlayTarget>[];
      final openedArts = <CardArtwork?>[];
      final onlineServices = EmbyViewServices(
        preferences: realPrefs,
        accounts: accounts,
        sessionId: 'sess_1',
        data: _FakeDetailData((id) async => MediaDetail(
          card: MediaCard(
            id: id, kind: MediaKind.episode, title: 'Ep 5',
            seriesId: 'series_42', seasonId: 'season_1', episodeNumber: 5,
            art: CardArtwork(logo: artRef),
          ),
        )),
        openPlayer: (_, target, {origin, art}) async {
          openedTargets.add(target);
          openedArts.add(art);
        },
      );

      final runOnline = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_5', startAt: Duration(seconds: 12)))!;
      await EvTvQa.dispatchRun(run: runOnline, context: hostCtx, nav: nav, services: onlineServices);
      expect(openedTargets, hasLength(1));
      expect(openedTargets.single.itemId, 'ep_5');
      expect(openedTargets.single.startAt, const Duration(seconds: 12));
      expect(openedTargets.single.seriesId, 'series_42');
      expect(openedTargets.single.seasonId, 'season_1');
      expect(openedTargets.single.episodeNumber, 5);
      expect(openedArts.single?.logo, same(artRef));
      expect(nav.stack.map((e) => e.route.routeKey).toList(), [
        const EvTvHomeRoute().routeKey,
        const EvTvDetailRoute('series_42').routeKey,
      ]);

      // 2. Offline / throwing detail: falls back to EvTvDetailRoute(itemId) and still opens player.
      final offlineServices = EmbyViewServices(
        preferences: realPrefs,
        accounts: accounts,
        sessionId: 'sess_1',
        data: _FakeDetailData((_) => Future<MediaDetail>.error(const EmbyViewFailure('offline'))),
        openPlayer: (_, target, {origin, art}) async {
          openedTargets.add(target);
          openedArts.add(art);
        },
      );

      final runOffline = EvTvQa.startLaunch(const EvTvQaLaunch(caseId: 'f-play', itemId: 'ep_offline'))!;
      await EvTvQa.dispatchRun(run: runOffline, context: hostCtx, nav: nav, services: offlineServices);
      expect(openedTargets, hasLength(2));
      expect(openedTargets.last.itemId, 'ep_offline');
      expect(openedTargets.last.seriesId, isNull);
      expect(nav.stack.map((e) => e.route.routeKey).toList(), [
        const EvTvHomeRoute().routeKey,
        const EvTvDetailRoute('ep_offline').routeKey,
      ]);
    });
  });
}

class _FakeDetailData extends Fake implements EmbyViewData {
  _FakeDetailData(this._detail);
  final Future<MediaDetail> Function(String itemId) _detail;
  @override Future<MediaDetail> detail(String itemId) => _detail(itemId);
}

class _FakePlayback implements EmbyViewPlayback {
  _FakePlayback(this._opener);
  final PlaybackSession Function(PlayTarget target) _opener;
  @override Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override PlaybackSession open(PlayTarget target) => _opener(target);
}
