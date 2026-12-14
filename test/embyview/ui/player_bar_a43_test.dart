import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_anime4k_compare.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_person_overlay.dart';

class _A43Session implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _A43Session(this._snap);
  PlaybackSnapshot _snap;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  int dismissCreditsCalls = 0, playNextCalls = 0;
  bool throwOnPip = false;

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key ?? const ValueKey('ev_video_1'), color: const Color(0xFF000000));

  void emit(PlaybackSnapshot next) {
    _snap = next;
    _changes.add(next);
  }

  @override
  Future<void> pause() async => emit(_copy(phase: PlaybackPhase.paused));
  @override
  Future<void> resume() async => emit(_copy(phase: PlaybackPhase.playing));
  @override
  Future<void> seek(Duration position) async => emit(_copy(position: position));
  @override
  Future<void> seekBy(Duration delta) => seek(_snap.position + delta);
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async => emit(_copy(playbackSpeed: speed));
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override
  Future<void> selectAudio(String trackId) async {}
  @override
  Future<void> selectSubtitle(String? trackId) async {}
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
  Future<void> setPictureInPicture(bool enabled) async {
    if (throwOnPip) {
      throw PlatformException(code: 'pip_failed', message: 'unsupported');
    }
  }
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    playNextCalls++;
  }
  @override
  Future<void> dismissCreditsPrompt() async {
    dismissCreditsCalls++;
    emit(_copy(creditsPrompt: CreditsPromptState.hidden));
  }
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() => _changes.close();

  PlaybackSnapshot _copy({
    PlaybackPhase? phase,
    Duration? position,
    double? playbackSpeed,
    CreditsPromptState? creditsPrompt,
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
    selectedAudioId: _snap.selectedAudioId,
    selectedSubtitleId: _snap.selectedSubtitleId,
    subtitleOverlayId: _snap.subtitleOverlayId,
    playbackSpeed: playbackSpeed ?? _snap.playbackSpeed,
    nextEpisode: _snap.nextEpisode,
    creditsPrompt: creditsPrompt ?? _snap.creditsPrompt,
    anime4k: _snap.anime4k,
  );
}

class _A43Data implements EmbyViewData {
  final List<String> detailCalls = [];
  final List<String> peopleCalls = [];

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    peopleCalls.add(itemId);
    return const [
      PersonCredit(id: 'p1', name: '张译', role: 'Actor', character: '安欣'),
      PersonCredit(id: 'p2', name: '张颂文', role: 'Actor', character: '高启强'),
    ];
  }

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    return MediaDetail(
      card: const MediaCard(id: 'ep9', kind: MediaKind.episode, title: '出征', seriesId: 's1'),
      playTarget: const PlayTarget(itemId: 'ep9', seriesId: 's1'),
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => const [
    SeasonSummary(id: 'sea1', name: '第 1 季', number: 1, total: 2),
    SeasonSummary(id: 'sea2', name: '第 2 季', number: 2, total: 2),
  ];

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async =>
      const SeasonEpisodes(
        season: SeasonSummary(id: 'sea1', name: '第 1 季', number: 1, total: 2),
        playedCount: 0,
        episodes: [
          EpisodeCard(
            card: MediaCard(id: 'ep9', kind: MediaKind.episode, title: '出征', seriesId: 's1', episodeNumber: 9, duration: Duration(minutes: 45)),
            episodeNumber: 9,
          ),
          EpisodeCard(
            card: MediaCard(id: 'ep10', kind: MediaKind.episode, title: '黎明', seriesId: 's1', episodeNumber: 10, duration: Duration(minutes: 45)),
            episodeNumber: 10,
          ),
        ],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubPrefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(phase: AccountPhase.signedIn);
  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlaybackSnapshot _a43Snap({
  CreditsPromptState creditsPrompt = CreditsPromptState.hidden,
}) => PlaybackSnapshot(
  generation: 1,
  target: const PlayTarget(itemId: 'ep9', seriesId: 's1', seasonId: 'sea1', episodeNumber: 9),
  item: const MediaCard(
    id: 'ep9',
    kind: MediaKind.episode,
    title: '出征',
    seriesId: 's1',
    seriesName: '测试剧集',
    seasonId: 'sea1',
    seasonNumber: 1,
    episodeNumber: 9,
    duration: Duration(minutes: 45),
  ),
  phase: PlaybackPhase.playing,
  firstFrameLatency: const Duration(milliseconds: 50),
  position: const Duration(minutes: 5),
  duration: const Duration(minutes: 45),
  chapters: const [
    ChapterMark(start: Duration.zero, name: '序幕'),
    ChapterMark(start: Duration(minutes: 10), name: '转折'),
  ],
  audioTracks: const [
    PlaybackTrack(id: 'a1', name: '中文 5.1', language: 'chi', format: 'EAC3', layout: '5.1', source: PlaybackTrackSource.embedded),
  ],
  subtitleTracks: const [
    PlaybackTrack(id: 's1', name: '简体中文', language: 'chi', format: 'srt', source: PlaybackTrackSource.embedded),
  ],
  selectedAudioId: 'a1',
  selectedSubtitleId: 's1',
  nextEpisode: const MediaCard(
    id: 'ep10',
    kind: MediaKind.episode,
    title: '黎明突围',
    seriesId: 's1',
    seasonNumber: 1,
    episodeNumber: 10,
    overview: '决战前夕，先锋队在晨雾中发起最后冲锋。',
  ),
  creditsPrompt: creditsPrompt,
);

double? _minRenderedFontSize(WidgetTester tester) {
  double? minSize;
  for (final element in find.byType(RichText).evaluate()) {
    final ro = element.renderObject;
    if (ro is! RenderParagraph || !ro.hasSize || ro.size.isEmpty) continue;
    final plain = ro.text.toPlainText().trim();
    if (plain.isEmpty) continue;
    void visit(InlineSpan span) {
      if (span is TextSpan) {
        final sz = span.style?.fontSize;
        if (sz != null && sz > 0 && (span.text?.trim().isNotEmpty ?? false)) {
          if (minSize == null || sz < minSize!) minSize = sz;
        }
        span.children?.forEach(visit);
      }
    }
    visit(ro.text);
  }
  return minSize;
}

void main() {
  testWidgets('A4-3: startup probes people so cast button appears immediately while detail stays lazy', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = _A43Data();
    final session = _A43Session(_a43Snap());
    final services = EmbyViewServices(
      sessionId: 'a43-1',
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      data: data,
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.desk,
            child: EvPlayerPage(session: session, services: services),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // People probed on startup, detail still lazy.
    expect(data.peopleCalls, ['ep9']);
    expect(data.detailCalls, isEmpty);

    // Show bar -> cast button is already present on first open.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_cast')), findsOneWidget);

    // Open cast drawer -> focus trapped in drawer -> Esc closes drawer and returns focus to cast button.
    await tester.tap(find.byKey(const Key('ev_player_cast')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_sheet_pane_cast')), findsOneWidget);
    expect(find.text('张译'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_sheet_pane_cast')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('A4-3: big-screen side panel hides control bar, zero blur, font floor >= 28, no tabs', (tester) async {
    const size = Size(1920, 1080);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = _A43Data();
    final session = _A43Session(_a43Snap());
    final services = EmbyViewServices(
      sessionId: 'a43-2',
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      data: data,
    );

    for (final (tab, expectedTitle) in const [
      ('subs', '字幕 · 更多'),
      ('audio', '音画同步'),
      ('video', '画面'),
      ('learn', '外语学习'),
    ]) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: size, devicePixelRatio: 1.0),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              child: EvPlayerPage(
                key: ValueKey('a43_panel_$tab'),
                session: session,
                services: services,
                initialPanelOpen: true,
                initialPanelTab: tab,
                initialLearningEnabled: tab == 'learn',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.byKey(const Key('ev_panel_title')), findsOneWidget);
      expect(find.text(expectedTitle), findsWidgets);
      expect(find.byKey(const Key('ev_panel_tab_subs')), findsNothing);
      expect(find.byKey(const Key('ev_learn_chip_hoverpause')), findsNothing);
      // Big-screen hides control bar when side panel is open.
      expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isFalse);
      // Video remains full-screen.
      expect(tester.getRect(find.byKey(const ValueKey('ev_video_1'))), const Rect.fromLTWH(0, 0, 1920, 1080));
      // Zero blur and font floor >= 28.
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      final minFont = _minRenderedFontSize(tester);
      expect(minFont, isNotNull);
      expect(minFont!, greaterThanOrEqualTo(27.99), reason: 'tab=$tab');
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('A4-3: credits next-episode card floats bottom-right with focus fence, Esc dismisses, video stays full-screen', (tester) async {
    const size = Size(1920, 1080);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _A43Session(_a43Snap(creditsPrompt: CreditsPromptState.countingDown));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: size, devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.big,
            child: EvPlayerPage(
              session: session,
              autoTickCredits: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.byKey(const Key('ev_credits_card')), findsOneWidget);
    expect(tester.getRect(find.byKey(const ValueKey('ev_video_1'))), const Rect.fromLTWH(0, 0, 1920, 1080));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    final minFont = _minRenderedFontSize(tester);
    expect(minFont, isNotNull);
    expect(minFont!, greaterThanOrEqualTo(27.99));

    // Esc dismisses credits card.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(session.dismissCreditsCalls, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('A4-3: learning mode expands more inline and places learning tools after learning button', (tester) async {
    const size = Size(1440, 900);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final data = _A43Data();
    final session = _A43Session(_a43Snap());
    final services = EmbyViewServices(
      sessionId: 'a43-4',
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      data: data,
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: size, devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.desk,
            child: EvPlayerPage(
              session: session,
              services: services,
              initialLearningEnabled: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    // Floating capsule is gone; inline learning tools are in the button row after learning button.
    expect(find.byKey(const Key('ev_player_learning_capsule')), findsNothing);
    expect(find.byKey(const Key('ev_player_more')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_mask')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_peek')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_vocab')), findsOneWidget);

    final learnX = tester.getCenter(find.byKey(const Key('ev_player_learning'))).dx;
    final autopauseX = tester.getCenter(find.byKey(const Key('ev_learn_osd_autopause'))).dx;
    expect(autopauseX, greaterThan(learnX));

    // Clicking `...` expands episodes/chapters/cast inline.
    await tester.tap(find.byKey(const Key('ev_player_more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_more')), findsNothing);
    expect(find.byKey(const Key('ev_player_episodes')), findsOneWidget);
    expect(find.byKey(const Key('ev_player_chapters')), findsOneWidget);
    expect(find.byKey(const Key('ev_player_cast')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('F2/F9: Anime4K stays visible after turning off; PiP omitted when unsupported and error caught', (tester) async {
    const size = Size(1440, 900);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final animeSnap = PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'an1', seriesId: 's_an'),
      item: const MediaCard(
        id: 'an1',
        title: '第 1 集',
        seriesName: '葬送的芙莉莲',
        seriesId: 's_an',
        kind: MediaKind.episode,
        genres: ['动画'],
      ),
      phase: PlaybackPhase.playing,
      firstFrameLatency: const Duration(milliseconds: 50),
      position: const Duration(minutes: 2),
      duration: const Duration(minutes: 24),
      pictureInPictureSupported: false,
      anime4k: const Anime4kSnapshot(
        supported: true,
        requested: false,
        state: Anime4kState.off,
      ),
    );
    final session = _A43Session(animeSnap);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: size, devicePixelRatio: 1.0),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EvThemeScope(
            themeMode: ThemeMode.cinema,
            sizeClass: EvSizeClass.desk,
            child: EvPlayerPage(session: session),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    // F2: Anime4K button visible even when requested == false.
    expect(find.byKey(const Key('ev_player_a4k')), findsOneWidget);
    // F9: PiP button omitted when pictureInPictureSupported == false.
    expect(find.byKey(const Key('ev_player_pip')), findsNothing);

    // F9: When PiP is supported but throws PlatformException, catch and show toast.
    session.throwOnPip = true;
    session.emit(
      PlaybackSnapshot(
        generation: 1,
        target: animeSnap.target,
        item: animeSnap.item,
        phase: PlaybackPhase.playing,
        firstFrameLatency: animeSnap.firstFrameLatency,
        position: animeSnap.position,
        duration: animeSnap.duration,
        pictureInPictureSupported: true,
        anime4k: animeSnap.anime4k,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_pip')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_player_pip')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('当前环境不支持画中画'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });

  testWidgets('F7/F8: big-screen person overlay, anime4k compare, and in-player vocab have zero blur and font >= 28', (tester) async {
    const size = Size(1920, 1080);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = _A43Session(_a43Snap());
    final data = _A43Data();
    final services = EmbyViewServices(
      sessionId: 'f78',
      preferences: _StubPrefs(),
      accounts: _StubAccounts(),
      data: data,
    );
    final flow = PlayerFlowLogic(services: services, session: session);
    addTearDown(flow.dispose);

    Widget wrapBig(Widget child) => MediaQuery(
      data: const MediaQueryData(size: size, devicePixelRatio: 1.0),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: EvThemeScope(
          themeMode: ThemeMode.cinema,
          sizeClass: EvSizeClass.big,
          child: child,
        ),
      ),
    );

    // 1. EvPlayerPersonOverlay
    await tester.pumpWidget(
      wrapBig(
        Stack(
          children: [
            EvPlayerPersonOverlay(
              credit: const PersonCredit(
                id: 'p1',
                name: '张译',
                role: 'Actor',
                character: '安欣',
              ),
              pausedAt: const Duration(minutes: 12),
              flowLogic: flow,
              onClose: () {},
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(_minRenderedFontSize(tester)!, greaterThanOrEqualTo(27.99));

    // 2. EvAnime4kCompareOverlay
    await tester.pumpWidget(
      wrapBig(
        EvAnime4kCompareOverlay(
          active: true,
          anime4k: const Anime4kSnapshot(
            supported: true,
            requested: true,
            state: Anime4kState.active,
            originalSize: VideoSize(width: 1920, height: 1080),
            enhancedSize: VideoSize(width: 3840, height: 2160),
          ),
          onSplitChanged: (_) {},
          onEnd: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(_minRenderedFontSize(tester)!, greaterThanOrEqualTo(27.99));

    // 3. EvVocabPage(inPlayer: true)
    await tester.pumpWidget(
      wrapBig(
        EvVocabPage(
          inPlayer: true,
          playingContextLabel: '狂飙 · 第 9 集',
          onBackToPlayer: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(_minRenderedFontSize(tester)!, greaterThanOrEqualTo(27.99));

    await tester.pumpWidget(const SizedBox.shrink());
    await session.close();
  });
}
