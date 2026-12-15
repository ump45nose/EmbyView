import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

final Uint8List _kPng1x1 = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeArt implements ArtworkRef {
  _FakeArt(this.id);
  @override
  final String id;
  @override
  String get cacheKey => 'fake_$id';
  @override
  ImageProvider<Object> get image => MemoryImage(_kPng1x1);
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => MemoryImage(_kPng1x1);
  @override
  double? get aspectRatio => 16 / 9;
  @override
  int? get width => 1920;
  @override
  int? get height => 1080;
}

class _FakePrefs extends Fake implements EmbyViewPreferences {
  _FakePrefs({ThemeMode themeMode = ThemeMode.cinema})
    : _current = LocalPreferences(theme: themeMode);
  LocalPreferences _current;
  final _ctrl = StreamController<LocalPreferences>.broadcast(sync: true);
  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;
  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _ctrl.add(value);
  }
  Future<void> close() => _ctrl.close();
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  final _ctrl = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(phase: AccountPhase.signedIn);
  @override
  Stream<AccountSnapshot> get changes => _ctrl.stream;
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  Future<void> close() => _ctrl.close();
}

class _FakeData extends Fake implements EmbyViewData {
  _FakeData({
    this.seasonList = const [],
    this.episodesBySeason = const {},
    this.personList = const [],
    this.personDetails = const {},
    this.detailById = const {},
    this.failPersonOnce = false,
    this.peopleCompleter,
  });

  final List<SeasonSummary> seasonList;
  final Map<String, List<EpisodeCard>> episodesBySeason;
  final List<PersonCredit> personList;
  final Map<String, PersonDetail> personDetails;
  final Map<String, MediaDetail> detailById;
  bool failPersonOnce;
  final Completer<List<PersonCredit>>? peopleCompleter;
  int personCalls = 0;
  final List<String> detailCalls = [];

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    final custom = detailById[itemId];
    if (custom != null) return custom;
    return MediaDetail(
      card: MediaCard(
        id: itemId,
        title: '绝命毒师',
        kind: MediaKind.episode,
        seriesId: 's_bb',
        seasonId: 'sea_2',
      ),
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => seasonList;

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    final s = seasonList.firstWhere(
      (e) => e.id == seasonId,
      orElse: () => SeasonSummary(id: seasonId, name: '第 1 季', total: 0),
    );
    return SeasonEpisodes(
      season: s,
      episodes: episodesBySeason[seasonId] ?? const [],
      playedCount: 0,
    );
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    if (peopleCompleter != null) return peopleCompleter!.future;
    return personList;
  }

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async {
    personCalls++;
    if (failPersonOnce) {
      failPersonOnce = false;
      throw const EmbyViewFailure('连接超时');
    }
    return personDetails[personId] ??
        PersonDetail(id: personId, name: name ?? '演职员 $personId');
  }
}

class _FakeSession implements PlaybackSession, PlaybackQueueControl {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _FakeSession(this._snap);
  PlaybackSnapshot _snap;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final List<String> playedEpisodes = [];
  final List<Duration> seeks = [];
  int pauseCalls = 0;
  int resumeCalls = 0;

  void emit(PlaybackSnapshot next) {
    _snap = next;
    _ctrl.add(next);
  }

  PlaybackSnapshot _copyPhase(PlaybackPhase phase) => PlaybackSnapshot(
    generation: _snap.generation,
    target: _snap.target,
    item: _snap.item,
    phase: phase,
    position: _snap.position,
    duration: _snap.duration,
    chapters: _snap.chapters,
    audioTracks: _snap.audioTracks,
    subtitleTracks: _snap.subtitleTracks,
    selectedAudioId: _snap.selectedAudioId,
    selectedSubtitleId: _snap.selectedSubtitleId,
    secondarySubtitleId: _snap.secondarySubtitleId,
    subtitleOverlayId: _snap.subtitleOverlayId,
    playbackSpeed: _snap.playbackSpeed,
    audioOutput: _snap.audioOutput,
    previousEpisode: _snap.previousEpisode,
    nextEpisode: _snap.nextEpisode,
  );

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF101014));
  @override
  Future<void> resume() async {
    resumeCalls++;
    emit(_copyPhase(PlaybackPhase.playing));
  }
  @override
  Future<void> pause() async {
    pauseCalls++;
    emit(_copyPhase(PlaybackPhase.paused));
  }
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> seekBy(Duration delta) async {}
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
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
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> playPrevious() async {}
  @override
  Future<bool> playEpisode(String itemId) async {
    playedEpisodes.add(itemId);
    return true;
  }
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() async {
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

void _configureTv(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1920, 1080);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _wrap(Widget child, {ThemeMode mode = ThemeMode.cinema}) => Directionality(
  textDirection: TextDirection.ltr,
  child: EvThemeScope(themeMode: mode, child: child),
);

PlaybackSnapshot _seriesSnap({bool withChapters = true}) {
  final art = _FakeArt('ep5');
  return PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'ep5', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 5),
    item: MediaCard(
      id: 'ep5',
      title: '重操旧业',
      kind: MediaKind.episode,
      seriesId: 's_bb',
      seriesName: '绝命毒师',
      seasonId: 'sea_2',
      seasonNumber: 2,
      episodeNumber: 5,
      duration: const Duration(minutes: 48),
      art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: art)])),
    ),
    phase: PlaybackPhase.playing,
    position: const Duration(minutes: 16),
    duration: const Duration(minutes: 48),
    chapters: withChapters
        ? [
            ChapterMark(start: Duration.zero, name: '序幕', thumbnail: _FakeArt('ch0')),
            ChapterMark(start: const Duration(minutes: 12), name: '谈判', thumbnail: _FakeArt('ch1')),
            ChapterMark(start: const Duration(minutes: 30), name: '尾声', thumbnail: _FakeArt('ch2')),
          ]
        : const [],
  );
}

PlaybackSnapshot _movieSnap({bool withChapters = true}) {
  final art = _FakeArt('mv1');
  return PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'mv_inception'),
    item: MediaCard(
      id: 'mv_inception',
      title: '盗梦空间',
      kind: MediaKind.movie,
      duration: const Duration(minutes: 148),
      art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: art)])),
    ),
    phase: PlaybackPhase.playing,
    position: const Duration(hours: 1, minutes: 45, seconds: 5),
    duration: const Duration(minutes: 148),
    chapters: withChapters
        ? [
            ChapterMark(start: Duration.zero, name: '梦境一层', thumbnail: _FakeArt('mch0')),
            ChapterMark(start: const Duration(minutes: 45), name: '旋转走廊', thumbnail: _FakeArt('mch1')),
          ]
        : const [],
  );
}

List<EpisodeCard> _manyEpisodes() => [
  for (var i = 1; i <= 10; i++)
    EpisodeCard(
      card: MediaCard(
        id: 'ep$i',
        title: i == 5 ? '重操旧业' : '第$i集标题',
        kind: MediaKind.episode,
        seriesId: 's_bb',
        seasonId: 'sea_2',
        episodeNumber: i,
        duration: const Duration(minutes: 48),
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('ep$i'))])),
      ),
      episodeNumber: i,
      played: i < 5,
    ),
];

List<PersonCredit> _manyPeople() => [
  for (var i = 0; i < 12; i++)
    PersonCredit(
      id: 'p_$i',
      name: i == 0
          ? 'Bryan Cranston'
          : i == 3
              ? 'Dean Norris'
              : 'Actor Name $i',
      role: 'Actor',
      character: i == 0
          ? 'Walter White'
          : i == 3
              ? 'Hank Schrader'
              : 'Character $i',
      avatar: i.isEven ? _FakeArt('av_$i') : null,
    ),
];

void main() {
  setUp(() {
    EvTvPlayerRegistry.resetForTest();
    evTvRegisterPlayerDrawerSlots();
  });

  group('C5.3.1 — Top slide-down unified drawer shell, tabs, seasons & edge clamp', () {
    testWidgets('series shows 选集|章节|人物 + seasons from top, no × close, edges clamp without closing', (tester) async {
      _configureTv(tester);
      final s1Ep1 = EpisodeCard(
        card: MediaCard(
          id: 's1e1',
          title: '试播集',
          kind: MediaKind.episode,
          seriesId: 's_bb',
          seasonId: 'sea_1',
          episodeNumber: 1,
          duration: const Duration(minutes: 58),
        ),
        episodeNumber: 1,
      );
      final data = _FakeData(
        seasonList: const [
          SeasonSummary(id: 'sea_1', name: '第 1 季', number: 1, total: 7),
          SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 13),
        ],
        episodesBySeason: {'sea_1': [s1Ep1], 'sea_2': _manyEpisodes()},
        personList: _manyPeople(),
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_seriesSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      // Press Up in none -> opens topDrawer(episodes) positioned at top.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      final slotFinder = find.byKey(const Key('ev_tv_player_drawer_slot_episodes'));
      expect(slotFinder, findsOneWidget);
      final slotPositioned = tester.widget<Positioned>(slotFinder);
      expect(slotPositioned.top, isNotNull);
      expect(slotPositioned.bottom, isNull);

      // Zero BackdropFilter, zero ImageFiltered, zero steady-state Opacity / FadeTransition.
      expect(find.descendant(of: slotFinder, matching: find.byType(BackdropFilter)), findsNothing);
      expect(find.descendant(of: slotFinder, matching: find.byType(ImageFiltered)), findsNothing);
      expect(find.descendant(of: slotFinder, matching: find.byType(Opacity)), findsNothing);
      expect(find.descendant(of: slotFinder, matching: find.byType(FadeTransition)), findsNothing);

      // No mouse × close button, no legacy hint text, no legacy overview footer.
      expect(find.text('×'), findsNothing);
      expect(find.textContaining('回到底栏'), findsNothing);
      expect(find.byKey(const Key('ev_tv_drawer_ep_overview')), findsNothing);

      // 3 segment tabs + multi-season pills.
      expect(find.byKey(const Key('ev_tv_drawer_tab_episodes')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_tab_chapters')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_tab_cast')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_season_sea_1')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_season_sea_2')), findsOneWidget);

      // Up from episode rail moves to active season pill (sea_2); Right clamps at edge without closing.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_season_1');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_season_1');

      // Left to sea_1 -> OK switches season and loads s1e1.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_season_0');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_ep_s1e1')), findsOneWidget);

      // Left from leftmost season pill moves into rightmost segment tab without closing.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_drawer_tab_cast');

      // Right from rightmost segment tab goes back to season pill.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_ep_season_0');

      // Left back into tabs -> Left switches to chapters keeping focus on chapters tab.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_drawer_tab_chapters');

      // Left to episodes -> another Left clamps at leftmost edge without closing.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_drawer_tab_episodes');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsOneWidget);

      // Press Back closes drawer cleanly.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsNothing);
    });

    testWidgets('movie shows only 章节|人物 tabs and clamps left/right edges', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final data = _FakeData(personList: _manyPeople());
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_tab_episodes')), findsNothing);
      expect(find.byKey(const Key('ev_tv_drawer_tab_chapters')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_tab_cast')), findsOneWidget);

      // Move up to chapters tab, press Left -> clamped (does not close).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsOneWidget);

      // Press Right -> switches to cast; press Right again -> clamped (does not close).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsOneWidget);
    });
  });

  group('C5.3.2 — Episodes, Chapters & Cast rails, fade edges, loading & empty states', () {
    testWidgets('episodes rail shows playing badge/progress, watched check, fade mask & switches episode', (tester) async {
      _configureTv(tester);
      final data = _FakeData(
        seasonList: const [SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 10)],
        episodesBySeason: {'sea_2': _manyEpisodes()},
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_seriesSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      // Current episode (ep5) has playing badge, progress bar, remaining minutes; ep4 has watched checkmark.
      expect(find.byKey(const Key('ev_tv_drawer_ep_playing_badge')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_ep_progress')), findsOneWidget);
      expect(find.text('5 · 重操旧业'), findsOneWidget);
      expect(find.text('剩 32 分钟'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_drawer_ep_watched_ep4')), findsOneWidget);
      expect(find.text('已看'), findsWidgets);
      expect(find.text('48 分钟'), findsWidgets);

      // Scrolled to middle (ep5): both left and right fade mask active.
      final fadeState = tester.state<EvTvDrawerFadeRailState>(find.byType(EvTvDrawerFadeRail));
      expect(fadeState.fadeLeft, isTrue);
      expect(fadeState.fadeRight, isTrue);
      expect(find.byType(ShaderMask), findsOneWidget);

      // Move right to ep6 and select -> plays ep6 and closes drawer.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.playedEpisodes, ['ep6']);
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsNothing);
    });

    testWidgets('chapters drawer seeks on OK and shows empty state when no chapters', (tester) async {
      _configureTv(tester);
      final session = _FakeSession(_movieSnap(withChapters: true));
      addTearDown(session.close);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('1 · 梦境一层'), findsOneWidget);
      expect(find.text('2 · 旋转走廊'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_drawer_chapter_1')));
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(minutes: 45)]);
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsNothing);

      // Empty chapters state.
      final emptySession = _FakeSession(_movieSnap(withChapters: false));
      addTearDown(emptySession.close);
      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        key: const ValueKey('empty_chapters'),
        session: emptySession,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('当前影片没有章节信息'), findsOneWidget);
    });

    testWidgets('cast drawer covers loading and empty states', (tester) async {
      _configureTv(tester);
      final completer = Completer<List<PersonCredit>>();
      final data = _FakeData(peopleCompleter: completer);
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('正在加载演职人员…'), findsOneWidget);

      completer.complete(const []);
      await tester.pumpAndSettle();
      expect(find.text('暂无演职人员信息'), findsOneWidget);
    });
  });

  group('C5.3.3 — Person modal pause/resume, non-first actor focus/scroll restore & work switch', () {
    testWidgets('3rd+ actor opens modal, pauses, unmounts drawer, returns via button & Back restoring exact focus & scroll', (tester) async {
      _configureTv(tester);
      final people = _manyPeople();
      final targetActor = people[4]; // 5th actor (index 4, >= 3rd)
      final otherMovie = MediaCard(
        id: 'mv_dark_knight',
        title: '蝙蝠侠：黑暗骑士',
        kind: MediaKind.movie,
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('dk'))])),
      );
      final data = _FakeData(
        personList: people,
        personDetails: {
          targetActor.id: PersonDetail(
            id: targetActor.id,
            name: targetActor.name,
            birthDateUtc: DateTime.utc(1976, 5, 25),
            birthPlace: '爱尔兰',
            overview: '知名演员简介。',
            works: [
              PersonWork(card: otherMovie, role: PersonWorkRole.actor),
            ],
          ),
        },
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      await tester.pumpAndSettle();

      // Move right 4 times to reach index 4 (5th actor) so the horizontal rail scrolls.
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_cast_card_4');
      final railBefore = tester.widget<ListView>(find.byKey(const Key('ev_tv_drawer_cast_rail')));
      final offsetBefore = railBefore.controller!.offset;
      expect(offsetBefore, greaterThan(0));

      // Press OK -> opens modal(person), pauses playback, unmounts cast drawer completely.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 1);
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsNothing);
      expect(find.byKey(const Key('ev_tv_person_modal')), findsOneWidget);
      expect(find.text(targetActor.name), findsOneWidget);
      expect(find.text('蝙蝠侠：黑暗骑士'), findsOneWidget);
      expect(find.textContaining('播放已自动暂停在 1:45:05'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_person_modal_resume');

      // 1) Click primary '返回继续播放' button -> resumes playback & restores exact focus + scroll offset on actor index 4.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.resumeCalls, 1);
      expect(find.byKey(const Key('ev_tv_person_modal')), findsNothing);
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_cast_card_4');
      final railAfterBtn = tester.widget<ListView>(find.byKey(const Key('ev_tv_drawer_cast_rail')));
      expect(railAfterBtn.controller!.offset, closeTo(offsetBefore, 2.0));

      // 2) Reopen actor index 4 -> press Remote Back -> resumes playback & restores exact focus + scroll offset again.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 2);
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsNothing);
      expect(find.byKey(const Key('ev_tv_person_modal')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(session.resumeCalls, 2);
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_cast_card_4');
      final railAfterBack = tester.widget<ListView>(find.byKey(const Key('ev_tv_drawer_cast_rail')));
      expect(railAfterBack.controller!.offset, closeTo(offsetBefore, 2.0));
    });

    testWidgets('selecting another work replaces target without calling session.resume()', (tester) async {
      _configureTv(tester);
      final people = _manyPeople();
      final otherMovie = MediaCard(
        id: 'mv_dark_knight',
        title: '蝙蝠侠：黑暗骑士',
        kind: MediaKind.movie,
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('dk'))])),
      );
      final data = _FakeData(
        personList: people,
        personDetails: {
          people.first.id: PersonDetail(
            id: people.first.id,
            name: people.first.name,
            works: [
              // Current playing item should be filtered out.
              PersonWork(
                card: const MediaCard(id: 'mv_inception', title: '盗梦空间', kind: MediaKind.movie),
                role: PersonWorkRole.actor,
              ),
              PersonWork(card: otherMovie, role: PersonWorkRole.actor),
            ],
          ),
        },
      );
      final openedTargets = <PlayTarget>[];
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        data: data,
        openPlayer: (_, target, {origin, art}) async {
          openedTargets.add(target);
        },
      );
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      final replacedTargets = <PlayTarget>[];
      ctrl.onReplaceTarget = (t) {
        replacedTargets.add(t);
        return true;
      };

      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      // Current movie filtered out, other movie shown.
      expect(find.byKey(const Key('ev_tv_person_work_mv_inception')), findsNothing);
      expect(find.byKey(const Key('ev_tv_person_work_mv_dark_knight')), findsOneWidget);

      // Move Up from resume button to work card -> OK switches target without resuming old session.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(replacedTargets.map((t) => t.itemId), ['mv_dark_knight']);
      expect(openedTargets, isEmpty);
      expect(session.resumeCalls, 0);
      expect(ctrl.surface.value.isNone, isTrue);
    });

    testWidgets('selecting a series work resolves detail().playTarget before switching', (tester) async {
      _configureTv(tester);
      final people = _manyPeople();
      final seriesCard = MediaCard(
        id: 'series_bcs',
        title: '风骚律师',
        kind: MediaKind.series,
        art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('bcs'))])),
      );
      const resolvedTarget = PlayTarget(
        itemId: 'bcs_s1e1',
        seriesId: 'series_bcs',
        seasonId: 'bcs_s1',
        episodeNumber: 1,
      );
      final data = _FakeData(
        personList: people,
        personDetails: {
          people.first.id: PersonDetail(
            id: people.first.id,
            name: people.first.name,
            works: [
              PersonWork(card: seriesCard, role: PersonWorkRole.actor),
            ],
          ),
        },
        detailById: {
          'series_bcs': MediaDetail(
            card: seriesCard,
            playTarget: resolvedTarget,
          ),
        },
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      final replacedTargets = <PlayTarget>[];
      ctrl.onReplaceTarget = (t) {
        replacedTargets.add(t);
        return true;
      };

      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_person_work_series_bcs')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(data.detailCalls, ['series_bcs']);
      expect(replacedTargets, hasLength(1));
      expect(replacedTargets.single.itemId, 'bcs_s1e1');
      expect(replacedTargets.single.seriesId, 'series_bcs');
      expect(replacedTargets.single.seasonId, 'bcs_s1');
      expect(replacedTargets.single.episodeNumber, 1);
      expect(session.resumeCalls, 0);
      expect(ctrl.surface.value.isNone, isTrue);
    });

    testWidgets('person modal handles QA payload==null, empty works, and error retry', (tester) async {
      _configureTv(tester);
      final people = _manyPeople();
      final data = _FakeData(
        personList: people,
        failPersonOnce: true,
        personDetails: {
          people.first.id: PersonDetail(
            id: people.first.id,
            name: people.first.name,
            works: const [],
          ),
        },
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      // QA deep link opens modal(person) with payload == null.
      ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.person));
      await tester.pumpAndSettle();

      expect(session.pauseCalls, 1);
      expect(find.text('Bryan Cranston'), findsOneWidget);
      expect(find.text('Emby 暂无这位演职员的简介。'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_person_modal_error')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_person_modal_retry_btn')), findsOneWidget);

      // Up from resume button focuses retry button -> OK retries and transitions to empty state.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_person_modal_retry');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(data.personCalls, 2);
      expect(find.byKey(const Key('ev_tv_person_modal_empty')), findsOneWidget);
      expect(find.text('片库中暂无其他参演作品'), findsOneWidget);
    });

    testWidgets('cast drawer keeps focus across session ticks', (tester) async {
      _configureTv(tester);
      final data = _FakeData(personList: _manyPeople());
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_movieSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_cast_card_3');

      session.emit(session._copyPhase(PlaybackPhase.playing));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_cast_card_3');
    });

    testWidgets('episodes drawer keeps focus across session ticks', (tester) async {
      _configureTv(tester);
      final data = _FakeData(
        seasonList: const [SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 10)],
        episodesBySeason: {'sea_2': _manyEpisodes()},
      );
      final prefs = _FakePrefs();
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_seriesSnap());
      addTearDown(() async {
        await session.close();
        await prefs.close();
        await accounts.close();
      });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session,
        services: services,
        skipOpeningOverlay: true,
        initialControlsVisible: false,
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      final before = FocusManager.instance.primaryFocus?.debugLabel;

      session.emit(session._copyPhase(PlaybackPhase.playing));
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, before);
    });
  });

  group('C5.3.4 — Typography gate & Dual-theme Paper deep-ink focus', () {
    test('drawer/** contains zero legacy font method calls', () {
      final dir = Directory('lib/embyview/ui/tv/player/drawer');
      expect(dir.existsSync(), isTrue);
      final legacy = RegExp(r'\.(?:auxFont|bodyFont|displayFont)\(');
      final offenders = <String>[];
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        if (legacy.hasMatch(src)) offenders.add(f.path);
      }
      expect(offenders, isEmpty, reason: 'Legacy font methods found in: $offenders');
    });

    for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
      testWidgets('${mode.name} theme passes expectTvMinFont across all drawer tabs & person modal + Paper deep-ink focus', (tester) async {
        _configureTv(tester);
        final people = _manyPeople();
        final otherMovie = MediaCard(
          id: 'mv_dark_knight',
          title: '蝙蝠侠：黑暗骑士',
          kind: MediaKind.movie,
          art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('dk'))])),
        );
        final data = _FakeData(
          seasonList: const [
            SeasonSummary(id: 'sea_1', name: '第 1 季', number: 1, total: 7),
            SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 10),
          ],
          episodesBySeason: {'sea_2': _manyEpisodes()},
          personList: people,
          personDetails: {
            people.first.id: PersonDetail(
              id: people.first.id,
              name: people.first.name,
              birthDateUtc: DateTime.utc(1956, 3, 7),
              birthPlace: '美国洛杉矶',
              overview: '代表作包括《绝命毒师》。',
              works: [PersonWork(card: otherMovie, role: PersonWorkRole.actor)],
            ),
          },
        );
        final prefs = _FakePrefs(themeMode: mode);
        final accounts = _FakeAccounts();
        final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
        final session = _FakeSession(_seriesSnap());
        addTearDown(() async {
          await session.close();
          await prefs.close();
          await accounts.close();
        });

        await tester.pumpWidget(_wrap(
          EvTvPlayerPage(
            session: session,
            services: services,
            skipOpeningOverlay: true,
            initialControlsVisible: false,
          ),
          mode: mode,
        ));
        await tester.pumpAndSettle();

        final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;

        // 1. Episodes drawer
        ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        // 2. Chapters drawer
        ctrl.replaceTop(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.chapters));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        // 3. Cast drawer
        ctrl.replaceTop(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        // 4. Person modal
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expectTvMinFont(tester);

        if (mode == ThemeMode.paper) {
          final resumeBtn = find.byKey(const Key('ev_tv_person_modal_resume_btn'));
          final container = tester.widget<AnimatedContainer>(
            find.descendant(of: resumeBtn, matching: find.byType(AnimatedContainer)),
          );
          final dec = container.decoration! as BoxDecoration;
          expect(dec.color, const Color(0xFF141413));
          final text = tester.widget<Text>(
            find.descendant(of: resumeBtn, matching: find.text('返回继续播放')),
          );
          expect(text.style?.color, const Color(0xFFFAF9F5));
        }
      });
    }

    for (final viewport in const [Size(1920, 1080), Size(960, 540)]) {
      testWidgets(
        'drawers & person modal have zero RenderFlex overflow at ${viewport.width.toInt()}x${viewport.height.toInt()} with 1.12x textScaler',
        (tester) async {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = viewport;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final overflowErrors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            if (details.exceptionAsString().contains('RenderFlex overflowed')) {
              overflowErrors.add(details);
            }
            prevOnError?.call(details);
          };
          addTearDown(() => FlutterError.onError = prevOnError);

          final cnPeople = [
            PersonCredit(
              id: 'p_cn_0',
              name: '布莱恩·克兰斯顿',
              role: 'Actor',
              character: '沃尔特·怀特',
              avatar: _FakeArt('cn_av_0'),
            ),
            PersonCredit(
              id: 'p_cn_1',
              name: '亚伦·保尔',
              role: 'Actor',
              character: '杰西·平克曼',
              avatar: _FakeArt('cn_av_1'),
            ),
          ];
          final works = [
            PersonWork(
              card: MediaCard(
                id: 'mv_cn_1',
                title: '风骚律师：终极审判',
                kind: MediaKind.movie,
                art: CardArtwork(
                  landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('w1'))]),
                ),
              ),
              role: PersonWorkRole.actor,
            ),
            PersonWork(
              card: MediaCard(
                id: 'mv_cn_2',
                title: '哥斯拉：怪兽之王',
                kind: MediaKind.movie,
                art: CardArtwork(
                  landscape: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('w2'))]),
                ),
              ),
              role: PersonWorkRole.actor,
            ),
          ];
          final data = _FakeData(
            seasonList: const [
              SeasonSummary(id: 'sea_1', name: '第 1 季', number: 1, total: 7),
              SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 10),
            ],
            episodesBySeason: {'sea_2': _manyEpisodes()},
            personList: cnPeople,
            personDetails: {
              'p_cn_0': PersonDetail(
                id: 'p_cn_0',
                name: '布莱恩·克兰斯顿',
                birthDateUtc: DateTime.utc(1956, 3, 7),
                birthPlace: '美国加利福尼亚州洛杉矶',
                overview: '美国知名男演员、编剧、导演与制片人，因主演经典剧集《绝命毒师》广受赞誉。',
                works: works,
              ),
            },
          );
          final prefs = _FakePrefs();
          final accounts = _FakeAccounts();
          final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
          final session = _FakeSession(_seriesSnap(withChapters: true));
          addTearDown(() async {
            await session.close();
            await prefs.close();
            await accounts.close();
          });

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: viewport,
                textScaler: const TextScaler.linear(1.12),
              ),
              child: _wrap(
                EvTvPlayerPage(
                  session: session,
                  services: services,
                  skipOpeningOverlay: true,
                  initialControlsVisible: false,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;

          // 1. EvTvEpisodesDrawer (episode title + remaining time two-line Chinese)
          ctrl.open(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));
          await tester.pumpAndSettle();
          expect(find.text('5 · 重操旧业'), findsOneWidget);
          expect(find.text('剩 32 分钟'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 2. EvTvChaptersDrawer
          ctrl.replaceTop(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.chapters));
          await tester.pumpAndSettle();
          expect(find.text('1 · 序幕'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 3. EvTvCastDrawer (name + character two-line Chinese)
          ctrl.replaceTop(const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast));
          await tester.pumpAndSettle();
          expect(find.text('布莱恩·克兰斯顿'), findsOneWidget);
          expect(find.text('饰 沃尔特·怀特'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // 4. EvTvPersonModal (with works rail) & check safe-area fit
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('ev_tv_person_modal_works_rail')), findsOneWidget);
          expect(find.text('风骚律师：终极审判'), findsOneWidget);
          final modalRect = tester.getRect(find.byKey(const Key('ev_tv_person_modal')));
          final safeV = 54.0 * (viewport.width / 1920.0);
          expect(modalRect.top, greaterThanOrEqualTo(safeV));
          expect(modalRect.bottom, lessThanOrEqualTo(viewport.height - safeV));
          expect(tester.takeException(), isNull);

          expect(overflowErrors, isEmpty);
        },
      );
    }
  });
}
