import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/open/ev_player_opening.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_pause_overlay.dart';

final Uint8List _kPng1x1 = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _MemArt implements ArtworkRef {
  const _MemArt(this.cacheKey);
  @override
  String get id => cacheKey;
  @override
  final String cacheKey;
  @override
  ImageProvider<Object> get image => MemoryImage(_kPng1x1);
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double? get aspectRatio => 16 / 9;
  @override
  int? get width => 160;
  @override
  int? get height => 90;
}

class _A42Session implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _A42Session(this._snap, {this.hasThumbnails = true});
  final bool hasThumbnails;
  PlaybackSnapshot _snap;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final List<Duration> seeks = [];
  final List<Duration> thumbRequests = [];
  int pauses = 0, resumes = 0, playNextCalls = 0;

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  void _emit(PlaybackSnapshot next) {
    _snap = next;
    _changes.add(next);
  }

  @override
  Future<void> pause() async {
    pauses++;
    _emit(_copy(phase: PlaybackPhase.paused));
  }

  @override
  Future<void> resume() async {
    resumes++;
    _emit(_copy(phase: PlaybackPhase.playing));
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    _emit(_copy(position: position));
  }

  @override
  Future<void> seekBy(Duration delta) => seek(_snap.position + delta);
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async => _emit(_copy(playbackSpeed: speed));
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override
  Future<void> selectAudio(String trackId) async => _emit(_copy(selectedAudioId: trackId));
  @override
  Future<void> selectSubtitle(String? trackId) async => _emit(_copy(selectedSubtitleId: trackId));
  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    playNextCalls++;
  }
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async {
    thumbRequests.add(position);
    if (!hasThumbnails) return null;
    return ThumbnailFrame(position: position, image: _MemArt('thumb_${position.inSeconds}'));
  }
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() => _changes.close();

  PlaybackSnapshot _copy({
    PlaybackPhase? phase,
    Duration? position,
    double? playbackSpeed,
    String? selectedAudioId,
    String? selectedSubtitleId,
  }) => PlaybackSnapshot(
    generation: _snap.generation,
    target: _snap.target,
    item: _snap.item,
    phase: phase ?? _snap.phase,
    firstFrameLatency: _snap.firstFrameLatency,
    position: position ?? _snap.position,
    duration: _snap.duration,
    bufferedUntil: _snap.bufferedUntil,
    quality: _snap.quality,
    chapters: _snap.chapters,
    audioTracks: _snap.audioTracks,
    subtitleTracks: _snap.subtitleTracks,
    selectedAudioId: selectedAudioId ?? _snap.selectedAudioId,
    selectedSubtitleId: selectedSubtitleId ?? _snap.selectedSubtitleId,
    playbackSpeed: playbackSpeed ?? _snap.playbackSpeed,
    nextEpisode: _snap.nextEpisode,
    anime4k: _snap.anime4k,
  );
}

PlaybackSnapshot _episodeSnap() => PlaybackSnapshot(
  generation: 1,
  target: const PlayTarget(itemId: 'ep9', seriesId: 's1', episodeNumber: 9),
  item: const MediaCard(
    id: 'ep9',
    kind: MediaKind.episode,
    title: '暴雨将至',
    seriesId: 's1',
    seriesName: '葬送的芙莉莲',
    seasonNumber: 1,
    episodeNumber: 9,
    year: 2023,
    score: 9.2,
    overview: '测试剧集简介。',
    genres: ['动画'],
    quality: MediaQuality(
      origin: MediaOrigin.nasLocal,
      resolution: '4K',
      videoRange: 'Dolby Vision',
      audioLabel: 'TrueHD Atmos 7.1',
    ),
  ),
  phase: PlaybackPhase.playing,
  firstFrameLatency: const Duration(milliseconds: 50),
  position: const Duration(minutes: 5),
  duration: const Duration(minutes: 24),
  bufferedUntil: const Duration(minutes: 8),
  quality: const MediaQuality(
    origin: MediaOrigin.nasLocal,
    resolution: '4K',
    videoRange: 'Dolby Vision',
    audioLabel: 'TrueHD Atmos 7.1',
  ),
  chapters: const [
    ChapterMark(start: Duration.zero, name: '片头'),
    ChapterMark(start: Duration(minutes: 2), name: '正片'),
  ],
  audioTracks: const [
    PlaybackTrack(id: 'a1', name: '日语 5.1', language: 'jpn', format: 'EAC3', layout: '5.1', source: PlaybackTrackSource.embedded),
  ],
  subtitleTracks: const [
    PlaybackTrack(id: 's1', name: '简体中文', language: 'chi', format: 'ass', source: PlaybackTrackSource.embedded),
  ],
  selectedAudioId: 'a1',
  selectedSubtitleId: 's1',
  nextEpisode: const MediaCard(
    id: 'ep10',
    kind: MediaKind.episode,
    title: '下一集',
    seriesId: 's1',
    seasonNumber: 1,
    episodeNumber: 10,
  ),
  anime4k: const Anime4kSnapshot(supported: true, state: Anime4kState.off),
);

double? _minRenderedFontSize(WidgetTester tester) {
  double? minSize;
  void visitSpan(InlineSpan span, double inherited) {
    final eff = span.style?.fontSize ?? inherited;
    if (span is TextSpan) {
      if (span.text != null && span.text!.trim().isNotEmpty) {
        if (minSize == null || eff < minSize!) minSize = eff;
      }
      for (final c in span.children ?? const <InlineSpan>[]) {
        visitSpan(c, eff);
      }
    }
  }
  void visit(RenderObject obj) {
    if (obj is RenderParagraph) {
      visitSpan(obj.text, obj.text.style?.fontSize ?? 14.0);
    }
    obj.visitChildren(visit);
  }
  visit(tester.binding.rootElement!.renderObject!);
  return minSize;
}

void main() {
  for (final key in [LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight]) {
    testWidgets('U5 hidden controls call thumbnailAt while holding ${key.keyLabel} without images', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final session = _A42Session(_episodeSnap(), hasThumbnails: false);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              themeMode: ThemeMode.paper,
              sizeClass: EvSizeClass.big,
              child: EvPlayerPage(session: session, onClose: () {}),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump(const Duration(milliseconds: 100));
      }
      final target = key == LogicalKeyboardKey.arrowLeft
          ? const Duration(minutes: 4, seconds: 30)
          : const Duration(minutes: 5, seconds: 30);
      expect(session.thumbRequests.last, target);
      expect(session.seeks, isEmpty);
      expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);
      expect(find.byKey(const Key('ev_player_trick_card')), findsNothing);
      expect(find.byKey(const Key('ev_player_trick_compact')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.sendKeyUpEvent(key);
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.seeks, [target]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('U5 full keyboard traversal, hold-to-seek preview, next episode, and big-screen zero-blur + font floor >= 28', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final session = _A42Session(_episodeSnap());
    var exited = 0;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.paper,
            sizeClass: EvSizeClass.big,
            child: EvPlayerPage(
              session: session,
              onClose: () => exited++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));

    // 1. Starts hidden (G3)
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);

    // 2. Hold Right (KeyDown + 3 repeats) accumulates preview without committing seek until KeyUp
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.seeks, isEmpty);
    expect(session.thumbRequests, isNotEmpty);
    expect(find.byKey(const Key('ev_player_trick_card')), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.seeks, [const Duration(minutes: 5, seconds: 30)]);

    // 3. OK shows bar on progress; ↓ enters button row; → visits every button with real FocusNode
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isTrue);
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus, PlayerBarFocus.progress);

    // Big-screen assertions: zero BackdropFilter / ImageFiltered and font floor >= 28px
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    final minFont = _minRenderedFontSize(tester);
    expect(minFont, isNotNull);
    expect(minFont!, greaterThanOrEqualTo(27.99));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus, PlayerBarFocus.buttons);

    final visited = <String>[];
    for (var i = 0; i < 20; i++) {
      final label = FocusManager.instance.primaryFocus?.debugLabel ?? '';
      if (visited.isEmpty || visited.last != label) visited.add(label);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(visited.first, 'ev_player_btn_playPause');
    expect(visited, contains('ev_player_btn_nextEpisode'));
    expect(visited, contains('ev_player_btn_information'));
    expect(visited, contains('ev_player_btn_speed'));
    expect(visited, contains('ev_player_btn_subtitles'));
    expect(visited.last, 'ev_player_btn_audio');

    // 4. ↑ returns to progress; Esc hides bar; next Esc exits player
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus, PlayerBarFocus.progress);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);
    expect(exited, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 100));
    expect(exited, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('opening overlay renders staggered loadingSpecBadges with zero ImageFiltered in big-screen mode', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.big,
            child: EvPlayerOpeningOverlay(
              snapshot: _episodeSnap(),
              specBadges: const [
                MediaSpecBadge.uhd4k,
                MediaSpecBadge.dolbyVision,
                MediaSpecBadge.dolbyAtmos,
              ],
              uiFirstFrameLatency: null,
              done: false,
              holdVisible: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1500));

    expect(find.text('葬送的芙莉莲'), findsOneWidget);
    expect(find.byKey(const Key('ev_player_opening_episode')), findsOneWidget);
    expect(find.text('S1E9 · 暴雨将至'), findsOneWidget);
    expect(find.byKey(const Key('ev_player_opening_specs')), findsOneWidget);
    expect(find.byKey(const Key('ev_opening_spec_uhd4k')), findsOneWidget);
    expect(find.byKey(const Key('ev_opening_spec_dolbyVision')), findsOneWidget);
    expect(find.byKey(const Key('ev_opening_spec_dolbyAtmos')), findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('opening overlay and pause info card show identical spec badges and no full-width 7.1 fallback bar', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const version = MediaVersion(
      id: 'v-dovi',
      name: '4K DoVi Atmos',
      resolution: '4K',
      width: 3840,
      height: 1600,
      videoRange: 'DOVI',
      audioLabel: 'TrueHD 全景声 7.1',
    );
    const detail = MediaDetail(
      card: MediaCard(
        id: 'm-dovi',
        kind: MediaKind.movie,
        title: '蜘蛛侠：英雄远征',
        year: 2019,
        score: 7.4,
        duration: Duration(minutes: 129),
        quality: MediaQuality(
          resolution: '4K',
          videoRange: 'DOVI',
          audioLabel: '7.1',
        ),
      ),
      versions: [version],
    );
    final snap = PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'm-dovi', mediaSourceId: 'v-dovi'),
      item: detail.card,
      phase: PlaybackPhase.paused,
      duration: const Duration(minutes: 129),
      quality: const MediaQuality(
        resolution: '4K',
        videoRange: 'DOVI',
        audioLabel: '7.1',
      ),
    );

    // 1. Loading overlay with selected version
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: EvPlayerOpeningOverlay(
              snapshot: snap,
              version: version,
              uiFirstFrameLatency: null,
              done: false,
              holdVisible: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1500));

    expect(find.byKey(const Key('ev_spec_badge_uhd4k')), findsOneWidget);
    expect(find.byKey(const Key('ev_spec_badge_dolbyVision')), findsOneWidget);
    expect(find.byKey(const Key('ev_spec_badge_dolbyAtmos')), findsOneWidget);

    // 2. Pause / info card with detail + same snapshot (snapshot audioLabel is only '7.1')
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: Stack(
              fit: StackFit.expand,
              children: [
                EvPauseOverlay(
                  visible: true,
                  snapshot: snap,
                  detail: detail,
                  isManualInfo: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_spec_badge_uhd4k')), findsOneWidget);
    expect(find.byKey(const Key('ev_spec_badge_dolbyVision')), findsOneWidget);
    expect(find.byKey(const Key('ev_spec_badge_dolbyAtmos')), findsOneWidget);
    expect(find.text('7.1'), findsNothing);

    // 3. EvNeutralSpecBadge hugs content width inside a Wrap
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: Wrap(
                  children: [
                    EvNeutralSpecBadge(
                      key: Key('neutral_71'),
                      label: '7.1',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final neutralSize = tester.getSize(find.byKey(const Key('neutral_71')));
    expect(neutralSize.width, lessThan(120));
  });

  testWidgets('speed popover includes 画面调整 and 播放统计 rows inside EvFocusFence', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var videoOpened = 0, statsToggled = 0, closed = 0;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            child: Stack(
              fit: StackFit.expand,
              children: [
                EvPlayerQuickPopover(
                  kind: EvPlayerPopoverKind.speed,
                  snapshot: _episodeSnap(),
                  statsOpen: true,
                  onSelectSubtitle: (_) {},
                  onSelectAudio: (_) {},
                  onSetSpeed: (_) {},
                  onOpenVideoPanel: () => videoOpened++,
                  onToggleStats: () => statsToggled++,
                  onClose: () => closed++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_pop_speed_video')), findsOneWidget);
    expect(find.byKey(const Key('ev_pop_speed_stats')), findsOneWidget);
    expect(find.text('画面调整'), findsOneWidget);
    expect(find.text('播放统计'), findsOneWidget);

    // All 6 speed chips share a single horizontal row.
    final firstY = tester.getTopLeft(find.byKey(const Key('ev_pop_speed_0.5'))).dy;
    final lastY = tester.getTopLeft(find.byKey(const Key('ev_pop_speed_2.0'))).dy;
    expect(lastY, closeTo(firstY, 0.5));

    // Esc inside EvFocusFence invokes onClose
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 1);

    await tester.tap(find.byKey(const Key('ev_pop_speed_video')));
    await tester.tap(find.byKey(const Key('ev_pop_speed_stats')));
    expect(videoOpened, 1);
    expect(statsToggled, 1);
  });
}
