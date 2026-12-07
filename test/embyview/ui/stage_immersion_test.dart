import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage.dart';
import 'package:moonfin/embyview/ui/stage/ev_stage_controller.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

// 1x1 valid transparent PNG for synchronous MemoryImage decoding in tests.
final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtworkRef implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArtworkRef(this.id)
    : cacheKey = 'cache:$id',
      image = MemoryImage(_kPngBytes);

  @override
  final String id;

  @override
  final String cacheKey;

  @override
  final ImageProvider<Object> image;

  @override
  double? get aspectRatio => 16 / 9;

  @override
  int? get width => 1920;

  @override
  int? get height => 1080;
}

class _FakePreviewRef implements PreviewRef {
  const _FakePreviewRef(this.id, {this.name = '', this.duration});

  @override
  final String id;

  @override
  final String name;

  @override
  final Duration? duration;
}

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences initial = const LocalPreferences()])
    : _current = initial;

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  _FakeAccounts({String sessionId = 'session-1'})
    : _snapshot = AccountSnapshot(
        phase: AccountPhase.signedIn,
        sessionId: sessionId,
      );

  final AccountSnapshot _snapshot;

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeData implements EmbyViewData {
  _FakeData({this.onThemeMedia});

  Future<ThemeMedia> Function(String itemId)? onThemeMedia;
  final List<String> themeMediaCalls = [];

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    themeMediaCalls.add(itemId);
    if (onThemeMedia != null) return onThemeMedia!(itemId);
    return const ThemeMedia();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImmersionPlayback implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  ImmersionSnapshot _snapshot = const ImmersionSnapshot();

  final List<PreviewRef?> videoCalls = [];
  final List<PreviewRef?> themeCalls = [];
  final List<bool> muteCalls = [];
  int stopCalls = 0;

  PreviewRef? activeVideo;
  PreviewRef? activeTheme;

  @override
  ImmersionSnapshot get snapshot => _snapshot;

  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;

  void _emit(ImmersionSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  Future<void> showMutedVideo(PreviewRef? video) async {
    videoCalls.add(video);
    activeVideo = video;
    _emit(
      ImmersionSnapshot(
        video: video == null ? PreviewState.idle : PreviewState.ready,
        theme: _snapshot.theme,
        themePosition: _snapshot.themePosition,
        themeDuration: _snapshot.themeDuration,
        themeMuted: _snapshot.themeMuted,
      ),
    );
  }

  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key ?? const Key('fake_video_surface'), color: const Color(0xFFE53935));

  @override
  Future<void> playTheme(PreviewRef? song) async {
    themeCalls.add(song);
    activeTheme = song;
    _emit(
      ImmersionSnapshot(
        video: _snapshot.video,
        theme: song == null ? PreviewState.idle : PreviewState.ready,
        themePosition: Duration.zero,
        themeDuration: song?.duration,
        themeMuted: _snapshot.themeMuted,
      ),
    );
  }

  @override
  Future<void> setThemeMuted(bool muted) async {
    muteCalls.add(muted);
    _emit(
      ImmersionSnapshot(
        video: _snapshot.video,
        theme: _snapshot.theme,
        themePosition: _snapshot.themePosition,
        themeDuration: _snapshot.themeDuration,
        themeMuted: muted,
      ),
    );
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    activeVideo = null;
    activeTheme = null;
    _emit(const ImmersionSnapshot());
  }

  Future<void> close() => _changes.close();
}

MediaCard _card(String id, {bool blurred = false}) => MediaCard(
  id: id,
  kind: MediaKind.movie,
  title: '影片 $id',
  art: CardArtwork(
    stage: ArtworkPlan(
      layers: [
        ArtworkLayer(
          source: _FakeArtworkRef('bd_$id'),
          fit: ArtworkFit.cover,
          blurred: blurred,
        ),
      ],
      fallbackTitle: '影片 $id',
    ),
  ),
);

EmbyViewServices _services({
  required _FakePreferences prefs,
  required _FakeData data,
  required _FakeImmersionPlayback playback,
  String sessionId = 'session-1',
}) => EmbyViewServices(
  preferences: prefs,
  accounts: _FakeAccounts(sessionId: sessionId),
  sessionId: sessionId,
  data: data,
  immersion: playback,
);

Widget _stageHarness({
  required EvStageController controller,
  Immersion? immersion,
  ThemeMode themeMode = ThemeMode.cinema,
  bool enableMotion = true,
}) => MediaQuery(
  data: const MediaQueryData(size: Size(1440, 900)),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(
      themeMode: themeMode,
      child: EvStage(
        controller: controller,
        immersion: immersion,
        enableMotion: enableMotion,
      ),
    ),
  ),
);

void main() {
  group('C3.5 card dwell, muted video fade-in, Ken Burns, and scrolled veil lift', () {
    testWidgets(
      'switches backdrop at 0.4s, fetches themeMedia & shows muted video at 1.7s, restores on leave',
      (tester) async {
        final prefs = _FakePreferences();
        final clip = const _FakePreviewRef('clip-1', name: '预告片段');
        final data = _FakeData(
          onThemeMedia: (id) async =>
              id == 'card-1' ? ThemeMedia(backgroundVideo: clip) : const ThemeMedia(),
        );
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final baseCard = _card('base');
        final targetCard = _card('card-1');
        stage.setBaseBackdrop(baseCard.art.stage);

        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(
          _stageHarness(controller: stage, immersion: immersion, enableMotion: false),
        );

        var heroSynced = 0;
        immersion.onCardHoverStart(
          targetCard,
          scrolledDown: false,
          onBackdropReady: () => heroSynced++,
        );

        // Before 0.4s: base backdrop stays, no themeMedia
        await tester.pump(const Duration(milliseconds: 350));
        expect(stage.activeBackdropKey, stageArtworkKey(baseCard.art.stage));
        expect(heroSynced, 0);
        expect(data.themeMediaCalls, isEmpty);

        // At 0.4s: stage switches to hovered card backdrop & notifies hero
        await tester.pump(const Duration(milliseconds: 60));
        expect(stage.activeBackdropKey, stageArtworkKey(targetCard.art.stage));
        expect(immersion.activePreviewItemId, 'card-1');
        expect(heroSynced, 1);
        expect(stage.veilLifted, isFalse);
        expect(data.themeMediaCalls, isEmpty);
        expect(stage.videoVisible, isFalse);

        // Before 1.7s (total 1.61s): still no video call
        await tester.pump(const Duration(milliseconds: 1200));
        expect(data.themeMediaCalls, isEmpty);
        expect(playback.videoCalls, isEmpty);

        // Cross 1.7s: calls themeMedia & showMutedVideo, fades in video & capsule
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump();
        expect(data.themeMediaCalls, ['card-1']);
        expect(playback.videoCalls, [clip]);
        expect(stage.videoVisible, isTrue);
        expect(immersion.isVideoVisible, isTrue);
        expect(stage.videoLabel, isNotNull);
        expect(find.byKey(const Key('ev_stage_vlabel')), findsOneWidget);
        expect(find.text(stage.videoLabel!), findsOneWidget);

        final videoLayer = tester.widget<AnimatedOpacity>(
          find.byKey(const Key('ev_stage_video_layer')),
        );
        expect(videoLayer.opacity, 1.0);

        // Leave card: stops video and restores base backdrop
        immersion.onCardHoverEnd(cardId: 'card-1');
        await tester.pump();
        expect(stage.videoVisible, isFalse);
        expect(playback.videoCalls.last, isNull);
        expect(playback.activeVideo, isNull);
        expect(stage.activeBackdropKey, stageArtworkKey(baseCard.art.stage));
        expect(immersion.activePreviewItemId, isNull);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'keeps Ken Burns active without calling showMutedVideo when backgroundVideo is absent',
      (tester) async {
        final prefs = _FakePreferences();
        final data = _FakeData(onThemeMedia: (_) async => const ThemeMedia());
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final card = _card('no-video');
        stage.setBaseBackdrop(_card('base').art.stage);

        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(
          _stageHarness(controller: stage, immersion: immersion, enableMotion: true),
        );

        immersion.onCardHoverStart(card);
        await tester.pump(const Duration(milliseconds: 450));
        expect(stage.activeBackdropKey, stageArtworkKey(card.art.stage));

        await tester.pump(const Duration(milliseconds: 1350));
        expect(data.themeMediaCalls, ['no-video']);
        expect(playback.videoCalls, isEmpty);
        expect(stage.videoVisible, isFalse);

        // Verify Ken Burns transform keeps advancing on the visible backdrop.
        final kbFinder = find.byKey(const Key('ev_stage_kenburns'));
        expect(kbFinder, findsWidgets);
        final before = tester.widget<Transform>(kbFinder.last).transform.clone();
        await tester.pump(const Duration(seconds: 3));
        final after = tester.widget<Transform>(kbFinder.last).transform.clone();
        expect(after, isNot(equals(before)));

        immersion.onCardHoverEnd(cardId: 'no-video');
        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'scrolled down hover swaps backdrop & lifts veil without syncing hero, lowers on leave',
      (tester) async {
        final prefs = _FakePreferences();
        final data = _FakeData();
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final baseCard = _card('base');
        final hoverCard = _card('scrolled-card');
        stage
          ..setBaseBackdrop(baseCard.art.stage)
          ..setScrollProgress(0.8);

        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(
          _stageHarness(controller: stage, immersion: immersion, enableMotion: false),
        );

        var heroSynced = 0;
        immersion.onCardHoverStart(
          hoverCard,
          scrolledDown: true,
          onBackdropReady: () => heroSynced++,
        );

        await tester.pump(const Duration(milliseconds: 450));
        expect(stage.activeBackdropKey, stageArtworkKey(hoverCard.art.stage));
        expect(stage.veilLifted, isTrue);
        expect(heroSynced, 0);

        final liftedVeil = EvStage.computeVeil(
          mode: EvStageMode.hero,
          scrollProgress: 0.8,
          detailNoBlur: false,
          veilLifted: true,
          isPaper: false,
        );
        final normalVeil = EvStage.computeVeil(
          mode: EvStageMode.hero,
          scrollProgress: 0.8,
          detailNoBlur: false,
          veilLifted: false,
          isPaper: false,
        );
        expect(liftedVeil.opacity, lessThan(normalVeil.opacity));
        expect(liftedVeil.blurSigma, lessThan(normalVeil.blurSigma));

        immersion.onCardHoverEnd(cardId: 'scrolled-card');
        await tester.pump();
        expect(stage.veilLifted, isFalse);
        expect(stage.activeBackdropKey, stageArtworkKey(baseCard.art.stage));

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'respects backgroundVideo preference toggle and custom delay',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(
            backgroundVideo: false,
            backgroundVideoDelay: Duration(milliseconds: 1000),
          ),
        );
        final clip = const _FakePreviewRef('clip-pref');
        final data = _FakeData(
          onThemeMedia: (_) async => ThemeMedia(backgroundVideo: clip),
        );
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        immersion.onCardHoverStart(_card('c1'));
        await tester.pump(const Duration(milliseconds: 2000));
        expect(data.themeMediaCalls, isEmpty);
        expect(playback.videoCalls, isEmpty);

        // Enable background video with 1.0s custom delay.
        await prefs.update(
          const LocalPreferences(
            backgroundVideo: true,
            backgroundVideoDelay: Duration(milliseconds: 1000),
          ),
        );
        immersion.onCardHoverStart(_card('c2'));
        await tester.pump(const Duration(milliseconds: 1050));
        expect(data.themeMediaCalls, ['c2']);
        expect(playback.videoCalls, [clip]);

        immersion.onCardHoverEnd();
        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );
  });

  group('C3.6 rapid sweep, focus/player stop, single-stream, and rebind', () {
    testWidgets(
      'sweeping 10 cards at 80ms each triggers 0 themeMedia/video calls and leaves 0 dangling timers',
      (tester) async {
        final prefs = _FakePreferences();
        final data = _FakeData(
          onThemeMedia: (_) async =>
              const ThemeMedia(backgroundVideo: _FakePreviewRef('clip')),
        );
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final base = _card('base');
        stage.setBaseBackdrop(base.art.stage);
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(
          _stageHarness(controller: stage, immersion: immersion, enableMotion: false),
        );

        for (var i = 0; i < 10; i++) {
          final card = _card('sweep-$i');
          immersion.onCardHoverStart(card);
          await tester.pump(const Duration(milliseconds: 80));
        }
        immersion.onCardHoverEnd();

        // Advance well past 1.7s to guarantee no timer leaked.
        await tester.pump(const Duration(seconds: 3));
        expect(data.themeMediaCalls, isEmpty);
        expect(playback.videoCalls, isEmpty);
        expect(stage.activeBackdropKey, stageArtworkKey(base.art.stage));
        expect(stage.videoVisible, isFalse);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'discards stale in-flight themeMedia response after card hover ends',
      (tester) async {
        final completer = Completer<ThemeMedia>();
        final prefs = _FakePreferences();
        final data = _FakeData(onThemeMedia: (_) => completer.future);
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        immersion.onCardHoverStart(_card('slow'));
        await tester.pump(const Duration(milliseconds: 1750));
        expect(data.themeMediaCalls, ['slow']);

        // User moves away before themeMedia finishes.
        immersion.onCardHoverEnd(cardId: 'slow');
        completer.complete(
          const ThemeMedia(backgroundVideo: _FakePreviewRef('late-clip')),
        );
        await tester.pump();

        expect(playback.videoCalls, isEmpty);
        expect(stage.videoVisible, isFalse);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'window blur (lifecycle != resumed) and enterPlayer immediately stop video and theme',
      (tester) async {
        final prefs = _FakePreferences();
        final data = _FakeData();
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(
          _stageHarness(controller: stage, immersion: immersion, enableMotion: false),
        );

        // Start one muted video + one theme song.
        const video = _FakePreviewRef('v1', name: '预告');
        const song = _FakePreviewRef('s1', name: '主题曲', duration: Duration(seconds: 60));
        await immersion.showMutedVideo(video, label: '预告片 · 静音');
        await immersion.playTheme(song);
        await tester.pump();
        expect(playback.activeVideo, video);
        expect(playback.activeTheme, song);
        expect(stage.videoVisible, isTrue);

        // Window loses focus -> EvStage WidgetsBindingObserver stops everything.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(immersion.isWindowActive, isFalse);
        expect(playback.stopCalls, 1);
        expect(playback.activeVideo, isNull);
        expect(playback.activeTheme, isNull);
        expect(stage.videoVisible, isFalse);

        // While window inactive, starting new previews is ignored.
        await immersion.showMutedVideo(video);
        await immersion.playTheme(song);
        expect(playback.activeVideo, isNull);
        expect(playback.activeTheme, isNull);

        // Window regains focus -> previews allowed again.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(immersion.isWindowActive, isTrue);
        await immersion.showMutedVideo(video);
        await immersion.playTheme(song);
        expect(playback.activeVideo, video);
        expect(playback.activeTheme, song);

        // Enter main player -> immediately stops video and theme.
        immersion.enterPlayer();
        await tester.pump();
        expect(immersion.isPlayerActive, isTrue);
        expect(playback.stopCalls, 2);
        expect(playback.activeVideo, isNull);
        expect(playback.activeTheme, isNull);
        expect(stage.videoVisible, isFalse);

        // Blocked while player active, restored after exitPlayer.
        await immersion.playTheme(song);
        expect(playback.activeTheme, isNull);
        immersion.exitPlayer();
        await immersion.playTheme(song);
        expect(playback.activeTheme, song);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    test(
      'enforces single video & single theme, forwards mute, and stops old service on rebind',
      () async {
        final prefsA = _FakePreferences();
        final dataA = _FakeData();
        final playbackA = _FakeImmersionPlayback();
        final servicesA = _services(
          prefs: prefsA,
          data: dataA,
          playback: playbackA,
          sessionId: 'acct-a',
        );

        final prefsB = _FakePreferences();
        final dataB = _FakeData();
        final playbackB = _FakeImmersionPlayback();
        final servicesB = _services(
          prefs: prefsB,
          data: dataB,
          playback: playbackB,
          sessionId: 'acct-b',
        );

        final stage = EvStageController();
        final immersion = Immersion(stage: stage, services: servicesA);

        const v1 = _FakePreviewRef('v1');
        const v2 = _FakePreviewRef('v2');
        const s1 = _FakePreviewRef('s1');
        const s2 = _FakePreviewRef('s2');

        await immersion.showMutedVideo(v1);
        await immersion.showMutedVideo(v2);
        await immersion.playTheme(s1);
        await immersion.playTheme(s2);
        await immersion.setThemeMuted(true);

        expect(playbackA.activeVideo, v2);
        expect(playbackA.activeTheme, s2);
        expect(playbackA.muteCalls, [true]);
        expect(immersion.snapshot.themeMuted, isTrue);

        // Rebind to account B -> stops account A previews and clears stage preview.
        await immersion.rebind(servicesB);
        expect(playbackA.stopCalls, 1);
        expect(playbackA.activeVideo, isNull);
        expect(playbackA.activeTheme, isNull);
        expect(stage.videoVisible, isFalse);
        expect(stage.previewBackdrop, isNull);

        // Subsequent playback targets account B only.
        await immersion.showMutedVideo(v1);
        await immersion.playTheme(s1);
        expect(playbackB.activeVideo, v1);
        expect(playbackB.activeTheme, s1);
        expect(playbackA.activeVideo, isNull);

        immersion.dispose();
        stage.dispose();
        await playbackA.close();
        await playbackB.close();
        await prefsA.close();
        await prefsB.close();
      },
    );
  });

  group('EvStage visual modes, blurred fallback, and paper theme rules', () {
    testWidgets(
      'blurred poster fill disables Ken Burns and applies blur filter',
      (tester) async {
        final stage = EvStageController();
        stage.setBaseBackdrop(_card('poster-only', blurred: true).art.stage);

        await tester.pumpWidget(
          _stageHarness(controller: stage, enableMotion: true),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byKey(const Key('ev_stage_blurfill')), findsOneWidget);
        expect(find.byKey(const Key('ev_stage_kenburns')), findsNothing);

        stage.dispose();
      },
    );

    testWidgets(
      'paper theme renders warm bottom edge fading on scroll, and detailNoBlur / ambient specs match proto',
      (tester) async {
        final stage = EvStageController();
        stage
          ..setBaseBackdrop(_card('paper').art.stage)
          ..setMode(EvStageMode.detail, detailNoBlur: true);

        await tester.pumpWidget(
          _stageHarness(
            controller: stage,
            themeMode: ThemeMode.paper,
            enableMotion: false,
          ),
        );

        expect(find.byKey(const Key('ev_stage_paper_edge')), findsOneWidget);
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_scrim'))).opacity,
          closeTo(1.0, 1e-6),
        );

        // Scrolling fades out paper scrim & bottom warm-white edge.
        stage.setScrollProgress(0.6);
        await tester.pump();
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_scrim'))).opacity,
          closeTo(0.4, 1e-6),
        );

        // Detail series no-blur vs paper subtle blur.
        final cinemaSeries = EvStage.computeVeil(
          mode: EvStageMode.detail,
          scrollProgress: 1.0,
          detailNoBlur: true,
          veilLifted: false,
          isPaper: false,
        );
        expect(cinemaSeries.opacity, closeTo(0.62, 1e-6));
        expect(cinemaSeries.blurSigma, 0.0);

        // Paper detail lower page uses flat paper bg with blurred low-opacity backdrop
        // (no separate veil tint/BackdropFilter when veil is not lifted).
        final paperSeries = EvStage.computeVeil(
          mode: EvStageMode.detail,
          scrollProgress: 1.0,
          detailNoBlur: true,
          veilLifted: false,
          isPaper: true,
        );
        expect(paperSeries.opacity, closeTo(0.0, 1e-6));
        expect(paperSeries.blurSigma, closeTo(0.0, 1e-6));

        // Ambient mode hides scrim, applies blur + scale + opacity inside RepaintBoundary, and adds 0.35 veil.
        stage
          ..setMode(EvStageMode.ambient)
          ..setScrollProgress(0.0);
        await tester.pumpAndSettle();
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_scrim'))).opacity,
          0.0,
        );
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_frame'))).opacity,
          closeTo(0.14, 1e-6),
        );
        expect(
          tester.widget<AnimatedScale>(find.byKey(const Key('ev_stage_frame_scale'))).scale,
          closeTo(1.15, 1e-6),
        );
        expect(
          tester.widget<ImageFiltered>(find.byKey(const Key('ev_stage_frame_blur'))).enabled,
          isTrue,
        );
        expect(find.byKey(const Key('ev_stage_frame_boundary')), findsOneWidget);
        final paperVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(paperVeil.color.a, closeTo(0.35, 0.02));
        expect(paperVeil.color.toARGB32() & 0x00FFFFFF, EvTheme.paper.bg.toARGB32() & 0x00FFFFFF);

        // Cinema ambient mode applies opacity 0.30, scale 1.15, blur(60), and dark 0.35 veil.
        await tester.pumpWidget(
          _stageHarness(controller: stage, themeMode: ThemeMode.cinema, enableMotion: false),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_frame'))).opacity,
          closeTo(0.30, 1e-6),
        );
        expect(
          tester.widget<AnimatedScale>(find.byKey(const Key('ev_stage_frame_scale'))).scale,
          closeTo(1.15, 1e-6),
        );
        final cinemaBlur = tester.widget<ImageFiltered>(find.byKey(const Key('ev_stage_frame_blur')));
        expect(cinemaBlur.enabled, isTrue);
        final cinemaVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(cinemaVeil.color.a, closeTo(0.35, 0.02));
        expect(cinemaVeil.color.toARGB32() & 0x00FFFFFF, EvTheme.cinema.bg.toARGB32() & 0x00FFFFFF);

        stage.dispose();
      },
    );

    testWidgets(
      'allowVideo: false skips video timer and EvStage avoids double rebuilds on scroll',
      (tester) async {
        final prefs = _FakePreferences();
        const clip = _FakePreviewRef('clip-skip');
        final data = _FakeData(onThemeMedia: (_) async => const ThemeMedia(backgroundVideo: clip));
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
        );

        await tester.pumpWidget(_stageHarness(controller: stage, immersion: immersion, enableMotion: false));
        immersion.onCardHoverStart(_card('paper-scroll'), scrolledDown: true, allowVideo: false);
        await tester.pump(const Duration(milliseconds: 2000));
        expect(stage.activeBackdropKey, stageArtworkKey(_card('paper-scroll').art.stage));
        expect(data.themeMediaCalls, isEmpty);
        expect(playback.videoCalls, isEmpty);

        // Track State rebuild count via Inherited/element dirtying when scrolling.
        final stageEl = tester.element(find.byType(EvStage));
        var stageNotifications = 0;
        stage.addListener(() => stageNotifications++);
        var immersionNotifications = 0;
        immersion.addListener(() => immersionNotifications++);
        stage.setScrollProgress(0.5);
        expect(stageNotifications, 1);
        expect(immersionNotifications, 1);
        expect(stageEl.dirty, isTrue);
        await tester.pump();
        expect(stageEl.dirty, isFalse);

        immersion.onCardHoverEnd();
        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'ev_stage_vlabel sits at top == scale.rem(4.75) below the top bar, and paper detail veilLifted retains soft 0.30*p warm-white veil without blur while animating smoothly',
      (tester) async {
        const size = Size(1440, 900);
        final scale = EvScale.fromSize(size);
        final stage = EvStageController()
          ..setBaseBackdrop(_card('series-base').art.stage)
          ..setMode(EvStageMode.detail, detailNoBlur: true)
          ..setScrollProgress(0.8)
          ..setVideoState(visible: true, label: '预告片 · 静音');

        await tester.pumpWidget(
          _stageHarness(
            controller: stage,
            themeMode: ThemeMode.paper,
            enableMotion: false,
          ),
        );
        await tester.pumpAndSettle();

        // 1. vlabel sits at top == scale.rem(4.75) (below top bar, never covered).
        final vlabelRect = tester.getRect(find.byKey(const Key('ev_stage_vlabel')));
        expect(vlabelRect.top, closeTo(scale.rem(4.75), 0.5));
        final positioned = tester.widget<Positioned>(
          find.ancestor(
            of: find.byKey(const Key('ev_stage_vlabel')),
            matching: find.byType(Positioned),
          ).first,
        );
        expect(positioned.top, closeTo(scale.rem(4.75), 1e-6));

        // 2. Paper detail scrolled down: lifting veil + setting episode preview animates smoothly
        //    over 260ms (not 0ms snap) from 0.0 -> 0.30 * p while restoring backdrop frame opacity.
        stage
          ..setVideoState(visible: false)
          ..setVeilLifted(true)
          ..setPreviewBackdrop(_card('ep-6').art.stage);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Mid-transition at 50ms: veil opacity is between 0.0 and settled 0.24 (not snapped).
        final midVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(midVeil.color.a, greaterThan(0.0));
        expect(midVeil.color.a, lessThan(0.22));

        // By 260ms total (50ms + 210ms), veil lift has finished smoothly.
        await tester.pump(const Duration(milliseconds: 220));
        final settledPaperSpec = EvStage.computeVeil(
          mode: EvStageMode.detail,
          scrollProgress: 0.8,
          detailNoBlur: true,
          veilLifted: true,
          isPaper: true,
        );
        expect(settledPaperSpec.opacity, closeTo(0.30 * 0.8, 1e-6));
        expect(settledPaperSpec.blurSigma, 0.0);

        final settledPaperVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(settledPaperVeil.color.a, closeTo(0.30 * 0.8, 0.01));
        expect(
          settledPaperVeil.color.toARGB32() & 0x00FFFFFF,
          EvTheme.paper.bg.toARGB32() & 0x00FFFFFF,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_stage_veil')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // 3. Cinema theme detail veilLifted stays unchanged (dark bg, alpha = 0.30 * p, blur = 0).
        await tester.pumpWidget(
          _stageHarness(
            controller: stage,
            themeMode: ThemeMode.cinema,
            enableMotion: false,
          ),
        );
        await tester.pumpAndSettle();
        final cinemaSpec = EvStage.computeVeil(
          mode: EvStageMode.detail,
          scrollProgress: 0.8,
          detailNoBlur: true,
          veilLifted: true,
          isPaper: false,
        );
        expect(cinemaSpec.opacity, closeTo(0.30 * 0.8, 1e-6));
        expect(cinemaSpec.blurSigma, 0.0);

        final settledCinemaVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(settledCinemaVeil.color.a, closeTo(0.30 * 0.8, 0.01));
        expect(
          settledCinemaVeil.color.toARGB32() & 0x00FFFFFF,
          EvTheme.cinema.bg.toARGB32() & 0x00FFFFFF,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_stage_veil')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        stage.dispose();
      },
    );

    testWidgets(
      'active backdrop slot renders on top across 0->1->0 transitions, preview fades in fast (240ms), base backdrop keeps EvDurations.crossfade, and veil lift (260ms) vs lower (900ms)',
      (tester) async {
        final stage = EvStageController()
          ..setBaseBackdrop(_card('base-0').art.stage)
          ..setMode(EvStageMode.detail, detailNoBlur: true)
          ..setScrollProgress(1.0);

        await tester.pumpWidget(
          _stageHarness(
            controller: stage,
            themeMode: ThemeMode.paper,
            enableMotion: false,
          ),
        );
        await tester.pumpAndSettle();

        Stack backdropStack() => tester.widget<Stack>(
          find.ancestor(
            of: find.byKey(const ValueKey<String>('ev_stage_slot_0')),
            matching: find.byType(Stack),
          ).first,
        );

        AnimatedOpacity slotAnimatedOpacity(int slot) => tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(ValueKey<String>('ev_stage_slot_$slot')),
            matching: find.byType(AnimatedOpacity),
          ),
        );

        double slotRenderedOpacity(int slot) => tester.widget<FadeTransition>(
          find.descendant(
            of: find.byKey(ValueKey<String>('ev_stage_slot_$slot')),
            matching: find.byType(FadeTransition),
          ),
        ).opacity.value;

        // Initial: slot 0 active on top (index 1), slot 1 inactive on bottom (index 0).
        expect(backdropStack().children[0].key, const ValueKey<String>('ev_stage_slot_1'));
        expect(backdropStack().children[1].key, const ValueKey<String>('ev_stage_slot_0'));
        expect(slotAnimatedOpacity(0).duration, EvDurations.crossfade);
        expect(slotAnimatedOpacity(0).curve, EvCurves.soft);
        expect(slotRenderedOpacity(0), 1.0);

        // 1. Normal setBaseBackdrop switches 0 -> 1 and keeps EvDurations.crossfade (1100ms).
        stage.setBaseBackdrop(_card('base-1').art.stage);
        await tester.pump();
        expect(backdropStack().children[0].key, const ValueKey<String>('ev_stage_slot_0'));
        expect(backdropStack().children[1].key, const ValueKey<String>('ev_stage_slot_1'));
        expect(slotAnimatedOpacity(1).duration, EvDurations.crossfade);
        expect(slotAnimatedOpacity(1).curve, EvCurves.soft);
        await tester.pump(const Duration(milliseconds: 260));
        expect(slotRenderedOpacity(1), lessThan(0.8));
        await tester.pumpAndSettle();
        expect(slotRenderedOpacity(1), 1.0);

        // 2. Preview backdrop switches 1 -> 0: slot 0 moves to top (not occluded by slot 1)
        //    and fades in with 450ms / EvCurves.out, reaching 1.0 within 450ms.
        stage
          ..setVeilLifted(true)
          ..setPreviewBackdrop(_card('ep-1').art.stage);
        await tester.pump();
        expect(backdropStack().children[0].key, const ValueKey<String>('ev_stage_slot_1'));
        expect(backdropStack().children[1].key, const ValueKey<String>('ev_stage_slot_0'));
        expect(slotAnimatedOpacity(0).duration, const Duration(milliseconds: 450));
        expect(slotAnimatedOpacity(0).curve, EvCurves.out);
        expect(slotAnimatedOpacity(0).opacity, 1.0);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('ev_stage_slot_0')),
            matching: find.byKey(const ValueKey<String>('cache:bd_ep-1')),
          ),
          findsOneWidget,
        );

        await tester.pump(const Duration(milliseconds: 450));
        expect(slotRenderedOpacity(0), 1.0);
        expect(slotRenderedOpacity(1), 0.0);

        // Unwatched preview sets previewBlur=true and clears it on clearPreviewBackdrop.
        stage.setPreviewBackdrop(_card('ep-2').art.stage, blurred: true);
        await tester.pump();
        expect(stage.previewBlur, isTrue);
        expect(find.byType(ImageFiltered), findsOneWidget);

        // Veil lift completes by 260ms total.
        final liftedVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(liftedVeil.color.a, closeTo(0.30, 0.01));
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_stage_veil')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        // 3. Clearing preview restores base backdrop with EvDurations.crossfade (1100ms)
        //    and lowers veil over 900ms (still mid-transition at 300ms).
        stage
          ..setVeilLifted(false)
          ..clearPreviewBackdrop();
        await tester.pump();
        expect(stage.previewBlur, isFalse);
        expect(backdropStack().children[0].key, const ValueKey<String>('ev_stage_slot_1'));
        expect(backdropStack().children[1].key, const ValueKey<String>('ev_stage_slot_0'));
        expect(slotAnimatedOpacity(0).duration, EvDurations.crossfade);
        expect(slotAnimatedOpacity(0).curve, EvCurves.soft);

        await tester.pump(const Duration(milliseconds: 300));
        final loweringVeil = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
        expect(loweringVeil.color.a, lessThan(0.28));
        expect(loweringVeil.color.a, greaterThan(0.02));

        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_stage_veil_fill')), findsNothing);
        expect(
          tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_frame'))).opacity,
          closeTo(0.14, 1e-6),
        );
        expect(
          tester.widget<ImageFiltered>(find.byKey(const Key('ev_stage_frame_blur'))).enabled,
          isTrue,
        );

        stage.dispose();
      },
    );
  });

  group('Home & Zone Browse BGM', () {
    testWidgets(
      'movieTheme plays Emby theme song when available and falls back continuously to preset BGM when absent',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(
            browseBgmMode: BrowseBgmMode.movieTheme,
            browseBgmPreset: BrowseBgmPreset.cinemaNight,
          ),
        );
        const movieSong = _FakePreviewRef('song-m1', name: 'M1 Theme');
        const presetCinema = _FakePreviewRef('bgm:preset:cinemaNight', name: '夜幕影院');
        const presetWarm = _FakePreviewRef('bgm:preset:warmPaper', name: '午后暖光');

        final data = _FakeData(
          onThemeMedia: (id) async =>
              id == 'm1' ? const ThemeMedia(songs: [movieSong]) : const ThemeMedia(),
        );
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
          presetBgmResolver: (p) async =>
              p.browseBgmPreset == BrowseBgmPreset.warmPaper ? presetWarm : presetCinema,
        );

        final homeOwner = Object();
        final m1 = _card('m1');
        final m2 = _card('m2');
        final m3 = _card('m3');

        // Initial hero m1 has a theme song -> plays movie theme immediately.
        immersion.syncBrowseBgm(owner: homeOwner, active: true, heroCard: m1);
        await tester.pump();
        expect(playback.activeTheme, movieSong);
        expect(immersion.isBrowseBgmPlaying, isTrue);
        expect(immersion.activeThemeIsPreset, isFalse);
        expect(immersion.activeThemeLabel, '影片 m1');

        // Rotate Hero to m2 (no theme song) -> waits 450ms dwell then falls back to preset.
        immersion.syncBrowseBgm(owner: homeOwner, active: true, heroCard: m2);
        await tester.pump(const Duration(milliseconds: 200));
        expect(playback.activeTheme, movieSong);
        await tester.pump(const Duration(milliseconds: 300));
        expect(playback.activeTheme, presetCinema);
        expect(immersion.isBrowseBgmPlaying, isTrue);
        expect(immersion.activeThemeIsPreset, isTrue);
        expect(immersion.activeThemeLabel, '夜幕影院');
        final themeCallsAfterM2 = playback.themeCalls.length;

        // Rotate Hero to m3 (also no theme song) -> keeps preset continuous without restarting.
        immersion.syncBrowseBgm(owner: homeOwner, active: true, heroCard: m3);
        await tester.pump(const Duration(milliseconds: 500));
        expect(playback.activeTheme, presetCinema);
        expect(playback.themeCalls.length, themeCallsAfterM2);

        // Switching preset preference switches immediately to warmPaper.
        await prefs.update(
          prefs.current.copyWith(browseBgmPreset: BrowseBgmPreset.warmPaper),
        );
        await tester.pump();
        expect(playback.activeTheme, presetWarm);
        expect(immersion.activeThemeLabel, '午后暖光');

        // Switching mode to preset ignores movie theme songs even on m1.
        await prefs.update(
          prefs.current.copyWith(browseBgmMode: BrowseBgmMode.preset),
        );
        immersion.syncBrowseBgm(owner: homeOwner, active: true, heroCard: m1);
        await tester.pump(const Duration(milliseconds: 500));
        expect(playback.activeTheme, presetWarm);

        // Switching mode to off stops BGM immediately.
        await prefs.update(
          prefs.current.copyWith(browseBgmMode: BrowseBgmMode.off),
        );
        await tester.pump();
        expect(playback.activeTheme, isNull);
        expect(immersion.isBrowseBgmPlaying, isFalse);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );

    testWidgets(
      'respects owner handoff, detail theme precedence, player pause/resume, and window blur/resume',
      (tester) async {
        final prefs = _FakePreferences(
          const LocalPreferences(
            browseBgmMode: BrowseBgmMode.preset,
            browseBgmPreset: BrowseBgmPreset.cinemaNight,
          ),
        );
        const preset = _FakePreviewRef('bgm:preset:cinemaNight', name: '夜幕影院');
        const detailSong = _FakePreviewRef('detail-song', name: '详情主题曲');
        final data = _FakeData();
        final playback = _FakeImmersionPlayback();
        final stage = EvStageController();
        final immersion = Immersion(
          stage: stage,
          services: _services(prefs: prefs, data: data, playback: playback),
          presetBgmResolver: (_) async => preset,
        );

        final homeOwner = Object();
        final zoneOwner = Object();

        immersion.syncBrowseBgm(owner: homeOwner, active: true, heroCard: _card('h1'));
        await tester.pump();
        expect(playback.activeTheme, preset);

        // New page (zoneOwner) takes ownership before old page (homeOwner) disposes.
        immersion.syncBrowseBgm(owner: zoneOwner, active: true, heroCard: _card('z1'));
        immersion.syncBrowseBgm(owner: homeOwner, active: false);
        await tester.pump();
        expect(playback.activeTheme, preset);
        expect(immersion.isBrowseBgmPlaying, isTrue);

        // Detail theme song overrides browse BGM, and stopTheme restores browse BGM.
        await immersion.playTheme(detailSong);
        expect(playback.activeTheme, detailSong);
        expect(immersion.isBrowseBgmPlaying, isFalse);
        await immersion.stopTheme();
        await tester.pump();
        expect(playback.activeTheme, preset);
        expect(immersion.isBrowseBgmPlaying, isTrue);

        // enterPlayer stops browse BGM; exitPlayer resumes it.
        immersion.enterPlayer();
        await tester.pump();
        expect(playback.activeTheme, isNull);
        immersion.exitPlayer();
        await tester.pump();
        expect(playback.activeTheme, preset);

        // Window blur stops browse BGM; window active resumes it.
        immersion.setWindowActive(false);
        await tester.pump();
        expect(playback.activeTheme, isNull);
        immersion.setWindowActive(true);
        await tester.pump();
        expect(playback.activeTheme, preset);

        // Active owner releasing stops browse BGM.
        immersion.syncBrowseBgm(owner: zoneOwner, active: false);
        await tester.pump();
        expect(playback.activeTheme, isNull);

        immersion.dispose();
        stage.dispose();
        await playback.close();
        await prefs.close();
      },
    );
  });
}
