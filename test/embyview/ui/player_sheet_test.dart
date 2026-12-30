import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/player/overlays/ev_credits_overlay.dart';
import 'package:moonfin/embyview/ui/player/sheet/ev_player_bottom_sheet.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _FakeArt implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArt(this.id) : cacheKey = 'sheet_test_$id', image = MemoryImage(_kPngBytes);
  @override final String id, cacheKey;
  @override final ImageProvider<Object> image;
  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1;
  @override int? get height => 1;
}

class _SheetTestSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}

  _SheetTestSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();
  final List<Duration> seekCalls = [];
  int pauseCalls = 0, resumeCalls = 0, closeCalls = 0;

  @override PlaybackSnapshot get snapshot => _snapshot;
  @override Stream<PlaybackSnapshot> get changes => _ctrl.stream;

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _ctrl.add(next);
  }

  @override Widget videoSurface({Key? key}) => ColoredBox(key: key ?? const Key('sheet_video'), color: const Color(0xFF101018));
  @override Future<void> resume() async { resumeCalls++; emit(_copy(phase: PlaybackPhase.playing)); }
  @override Future<void> pause() async { pauseCalls++; emit(_copy(phase: PlaybackPhase.paused)); }
  @override Future<void> seek(Duration pos) async { seekCalls.add(pos); emit(_copy(position: pos)); }
  @override Future<void> seekBy(Duration delta) async => seek(_snapshot.position + delta);
  @override Future<void> setVolume(double fraction) async {}
  @override Future<void> setMuted(bool muted) async {}
  @override Future<void> setPlaybackSpeed(double speed) async {}
  @override Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override Future<void> selectAudio(String trackId) async {}
  @override Future<void> selectSubtitle(String? trackId) async {}
  @override Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override Future<void> setAnime4k(bool enabled) async {}
  @override Future<void> setAnime4kComparison(double? split) async {}
  @override Future<void> setPictureInPicture(bool enabled) async {}
  @override Future<void> setFullscreen(bool enabled) async {}
  @override Future<void> playNext({bool finishCurrent = false}) async {}
  @override Future<void> dismissCreditsPrompt() async {}
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override Future<void> retryOpen() async {}
  @override Future<void> close() async { closeCalls++; await _ctrl.close(); }

  PlaybackSnapshot _copy({
    int? generation,
    PlayTarget? target,
    MediaCard? item,
    PlaybackPhase? phase,
    Duration? position,
    CreditsPromptState? creditsPrompt,
    MediaCard? nextEpisode,
  }) => PlaybackSnapshot(
    generation: generation ?? _snapshot.generation,
    target: target ?? _snapshot.target,
    item: item ?? _snapshot.item,
    phase: phase ?? _snapshot.phase,
    position: position ?? _snapshot.position,
    duration: _snapshot.duration,
    bufferedUntil: _snapshot.bufferedUntil,
    quality: _snapshot.quality,
    chapters: _snapshot.chapters,
    stats: _snapshot.stats,
    nextEpisode: nextEpisode ?? _snapshot.nextEpisode,
    creditsPrompt: creditsPrompt ?? _snapshot.creditsPrompt,
  );
}

class _FakeSheetData implements EmbyViewData {
  _FakeSheetData({
    required this.details,
    required this.peopleByItem,
    required this.personDetails,
  });

  final Map<String, MediaDetail> details;
  final Map<String, List<PersonCredit>> peopleByItem;
  final Map<String, PersonDetail> personDetails;
  bool failFavorite = false;
  bool failPlayed = false;

  final List<String> detailCalls = [];
  final List<String> peopleCalls = [];
  final List<String> personCalls = [];
  final List<(String, bool)> favoriteCalls = [];
  final List<(String, bool)> playedCalls = [];

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    final d = details[itemId];
    if (d == null) throw const EmbyViewFailure('未找到条目');
    return d;
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    peopleCalls.add(itemId);
    return peopleByItem[itemId] ?? const [];
  }

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async {
    personCalls.add(personId);
    final p = personDetails[personId];
    if (p == null) throw const EmbyViewFailure('加载人物失败');
    return p;
  }

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((itemId, favorite));
    if (failFavorite) throw const EmbyViewFailure('收藏同步失败');
  }

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    playedCalls.add((itemId, played));
    if (failPlayed) throw const EmbyViewFailure('已看同步失败');
  }

  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubPrefs implements EmbyViewPreferences {
  @override LocalPreferences get current => const LocalPreferences();
  @override Stream<LocalPreferences> get changes => const Stream.empty();
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _StubAccounts implements EmbyViewAccounts {
  @override AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'u1', displayName: 'User'),
    profiles: [AccountProfile(id: 'u1', displayName: 'User')],
  );
  @override Stream<AccountSnapshot> get changes => const Stream.empty();
  @override Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override Future<Uri?> probeAndFailover({Duration timeout = const Duration(seconds: 5)}) async => null;
  @override Future<void> retryConnection() async {}
  @override dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _SwitchPlayback implements EmbyViewPlayback {
  _SwitchPlayback(this.sessionsByItem);
  final Map<String, _SheetTestSession> sessionsByItem;
  final List<PlayTarget> openedTargets = [];

  @override Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override
  PlaybackSession open(PlayTarget target) {
    openedTargets.add(target);
    return sessionsByItem[target.itemId]!;
  }
}

MediaCard _inceptionCard({bool favorite = false, bool played = false}) {
  final poster = _FakeArt('poster_22749');
  final backdrop = _FakeArt('backdrop_22749');
  final logo = _FakeArt('logo_22749');
  return MediaCard(
    id: 'm_inception',
    kind: MediaKind.movie,
    title: '盗梦空间',
    year: 2010,
    score: 8.8,
    genres: const ['动作', '科幻', '冒险'],
    duration: const Duration(minutes: 148),
    rating: 'PG-13',
    overview: '道姆·柯布是一位经验老道的窃贼，在人们精神最为脆弱的梦境中窃取潜意识机密。为了重返美国与孩子团聚，他接下了植入意念的不可能任务。',
    favorite: favorite,
    played: played,
    quality: const MediaQuality(
      origin: MediaOrigin.nasLocal,
      resolution: '4K',
      videoRange: 'Dolby Vision',
      audioLabel: 'DTS-HD MA 5.1',
    ),
    art: CardArtwork(
      poster: ArtworkPlan(layers: [ArtworkLayer(source: poster, fit: ArtworkFit.cover)], fallbackTitle: '盗梦空间'),
      stage: ArtworkPlan(layers: [ArtworkLayer(source: backdrop, fit: ArtworkFit.cover)], fallbackTitle: '盗梦空间'),
      backdrops: [backdrop],
      logo: logo,
    ),
  );
}

_FakeSheetData _sampleData() {
  final card = _inceptionCard();
  final leoArt = _FakeArt('cast_leo');
  final workInterstellar = MediaCard(
    id: 'm_interstellar',
    kind: MediaKind.movie,
    title: '星际穿越',
    year: 2014,
    art: CardArtwork(
      poster: ArtworkPlan(layers: [ArtworkLayer(source: _FakeArt('poster_interstellar'), fit: ArtworkFit.cover)], fallbackTitle: '星际穿越'),
    ),
  );
  return _FakeSheetData(
    details: {
      'm_inception': MediaDetail(
        card: card,
        tagline: '你的梦境，就是犯罪现场。',
        studios: const ['Syncopy', 'Legendary Pictures'],
      ),
    },
    peopleByItem: {
      'm_inception': [
        PersonCredit(id: 'p_leo', name: '莱昂纳多·迪卡普里奥', role: 'Actor', character: 'Dom Cobb', avatar: leoArt),
        const PersonCredit(id: 'p_cillian', name: '基里安·墨菲', role: 'Actor', character: 'Robert Fischer'),
        const PersonCredit(id: 'p_nolan', name: '克里斯托弗·诺兰', role: 'Director'),
      ],
    },
    personDetails: {
      'p_leo': PersonDetail(
        id: 'p_leo',
        name: '莱昂纳多·迪卡普里奥',
        primaryRole: 'Actor',
        portrait: leoArt,
        birthDateUtc: DateTime.utc(1974, 11, 11),
        birthPlace: '美国洛杉矶',
        overview: '美国男演员、制片人，在《盗梦空间》中饰演潜意识盗贼道姆·柯布。',
        works: [
          PersonWork(card: card, role: PersonWorkRole.actor, character: 'Dom Cobb'),
          PersonWork(card: workInterstellar, role: PersonWorkRole.actor),
        ],
      ),
      'p_nolan': PersonDetail(
        id: 'p_nolan',
        name: '克里斯托弗·诺兰',
        primaryRole: 'Director',
        birthDateUtc: DateTime.utc(1970, 7, 30),
        birthPlace: '英国伦敦',
        overview: '英国导演、编剧及制片人。',
        works: [
          PersonWork(card: card, role: PersonWorkRole.director),
          PersonWork(card: workInterstellar, role: PersonWorkRole.director),
        ],
      ),
    },
  );
}

PlaybackSnapshot _inceptionSnapshot({
  PlaybackPhase phase = PlaybackPhase.playing,
  Duration position = const Duration(minutes: 56, seconds: 14),
  List<ChapterMark>? chapters,
}) {
  final card = _inceptionCard();
  return PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'm_inception'),
    item: card,
    phase: phase,
    position: position,
    duration: const Duration(minutes: 148),
    quality: card.quality,
    stats: const PlaybackStats(playMethod: PlaybackMethod.directPlay, videoCodec: 'hevc'),
    chapters: chapters ?? [
      ChapterMark(start: Duration.zero, name: '梦境边缘', thumbnail: _FakeArt('ch_1')),
      const ChapterMark(start: Duration(minutes: 48, seconds: 30), name: '暴雨酒店失重'),
      const ChapterMark(start: Duration(hours: 1, minutes: 16, seconds: 5), name: '雪山要塞'),
    ],
  );
}

Widget _wrapPlayer({
  required Widget child,
  Size size = const Size(1440, 900),
  ThemeMode mode = ThemeMode.cinema,
}) => MediaQuery(
  data: MediaQueryData(size: size, devicePixelRatio: 1.0),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(themeMode: mode, child: child),
  ),
);

EmbyViewServices _sheetServices(EmbyViewData data) => EmbyViewServices(
  preferences: _StubPrefs(),
  accounts: _StubAccounts(),
  data: data,
);

void main() {
  testWidgets('选集抽屉按实际剩余时间向上取整，其他集片长四舍五入', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_wrapPlayer(
      child: Stack(children: [
        EvPlayerBottomSheet(
          open: true,
          activeTab: 'episodes',
          snapshot: const PlaybackSnapshot(
            generation: 1,
            target: PlayTarget(itemId: 'a'),
            phase: PlaybackPhase.playing,
          ),
          episodes: const [
            EpisodeCard(
              card: MediaCard(id: 'a', kind: MediaKind.episode, title: '上', duration: Duration(minutes: 80, seconds: 1)),
              episodeNumber: 1,
              resumePosition: Duration(minutes: 20),
            ),
            EpisodeCard(
              card: MediaCard(id: 'b', kind: MediaKind.episode, title: '下', duration: Duration(minutes: 24, seconds: 42)),
              episodeNumber: 2,
            ),
          ],
          onSelectTab: (_) {},
          onClose: () {},
          onSeekChapter: (_) {},
        ),
      ]),
    ));
    await tester.pumpAndSettle();
    expect(find.text('剩 1 小时 01 分'), findsOneWidget);
    expect(find.text('25 分钟'), findsOneWidget);
  });

  group('V3 Player Bottom Sheet & Person Overlay', () {
    testWidgets('sheet toggle, video reflow with 1rem radius, mutual exclusion with panel/stats, OSD stay-awake & Esc close', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _SheetTestSession(_inceptionSnapshot());
      final data = _sampleData();
      var closedPlayer = 0;

      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          clock: () => DateTime(2026, 11, 28, 21, 46),
          onClose: () => closedPlayer++,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      // Detail remains lazy-loaded on open, while people is probed lightly on startup
      // so the cast button is immediately visible in the control bar.
      expect(data.detailCalls, isEmpty);
      expect(data.peopleCalls, ['m_inception']);

      // Show control bar first (controls start hidden during playback per G3).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      // Open chapters directly via dedicated chapters button.
      await tester.tap(find.byKey(const Key('ev_player_chapters')));
      await tester.pumpAndSettle();

      expect(data.detailCalls, ['m_inception']);
      expect(data.peopleCalls, ['m_inception']);
      expect(find.byKey(const Key('ev_sheet_pane_chapters')), findsOneWidget);
      expect(find.byKey(const Key('ev_sheet_tab_info')), findsNothing);

      // Switching directly to cast via dedicated cast button keeps sheet open and switches pane.
      await tester.tap(find.byKey(const Key('ev_player_cast')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_sheet_pane_cast')), findsOneWidget);

      // v2: drawer floats above bottom bar without shrinking or rounding video.
      final videoFrame = tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame));
      expect(videoFrame.sheetOpen, isTrue);
      expect(videoFrame.panelOpen, isFalse);
      final frameBox = tester.widget<AnimatedContainer>(find.byKey(const Key('ev_credits_video_frame_box')));
      expect((frameBox.decoration as BoxDecoration).borderRadius, BorderRadius.zero);

      // OSD controls stay visible past the 3.2s idle timer while sheet is open.
      await tester.pump(const Duration(seconds: 4));
      expect(tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible, isTrue);

      // Tapping subtitle chip opens quick popover and closes bottom drawer; tapping style opens right panel.
      await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);
      expect(find.byKey(const Key('ev_player_popover_subs')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isTrue);

      // Opening bottom sheet closes right panel (and uses cached data without re-fetching).
      await tester.tap(find.byKey(const Key('ev_player_chapters')));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isTrue);
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).panelOpen, isFalse);
      expect(data.detailCalls, hasLength(1));

      // Opening stats popover via speed popover closes bottom sheet.
      await tester.tap(find.byKey(const Key('ev_player_speed')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_pop_speed_stats')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_stats_popover')), findsOneWidget);
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);

      await tester.tap(find.byKey(const Key('ev_player_chapters')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_stats_popover')), findsNothing);

      await tester.tap(find.byKey(const Key('ev_player_chapters')));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);
      expect(closedPlayer, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('a long cast row moves by wheel, mouse drag, trackpad and arrow keys', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = _SheetTestSession(_inceptionSnapshot());
      final data = _sampleData();
      data.peopleByItem['m_inception'] = [
        for (var i = 0; i < 40; i++) PersonCredit(id: 'p$i', name: '演员$i', role: 'Actor'),
      ];
      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          clock: () => DateTime(2026, 11, 28, 21, 46),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_player_cast')));
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('ev_sheet_pane_cast'));
      final position = tester.state<ScrollableState>(
        find.descendant(of: row, matching: find.byType(Scrollable)).first,
      ).position;
      final center = tester.getCenter(row);
      Future<double> moved() async {
        await tester.pumpAndSettle();
        final pixels = position.pixels;
        position.jumpTo(0);
        await tester.pump();
        return pixels;
      }

      final mouse = TestPointer(9, PointerDeviceKind.mouse)..hover(center);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      expect(await moved(), 120);
      await tester.sendEventToBinding(mouse.scroll(const Offset(120, 4)));
      expect(await moved(), 120);
      await tester.dragFrom(center, const Offset(-300, 0), kind: PointerDeviceKind.mouse);
      expect(await moved(), greaterThan(200));
      expect(data.personCalls, isEmpty, reason: 'dragging opens nobody');
      final trackpad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await trackpad.panZoomStart(center);
      await trackpad.panZoomUpdate(center, pan: const Offset(-300, 0));
      await trackpad.panZoomEnd();
      expect(await moved(), greaterThan(200));

      // The focused person stays on screen, up to the last one and back.
      final bounds = tester.getRect(row);
      for (final (key, last) in [(LogicalKeyboardKey.arrowRight, '演员39'), (LogicalKeyboardKey.arrowLeft, '演员0')]) {
        for (var i = 0; i < 40; i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          final focused = primaryFocus!.rect;
          expect(focused.left >= bounds.left - 1 && focused.right <= bounds.right + 1, isTrue, reason: '$key $i $focused');
        }
        expect(primaryFocus!.context!.findAncestorWidgetOfExactType<EvInteractive>()!.label, startsWith(last));
      }

      // Held down, repeats come faster than the row scrolls.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 33));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(primaryFocus!.rect.left, lessThan(bounds.right), reason: 'repeat $i');
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(primaryFocus!.context!.findAncestorWidgetOfExactType<EvInteractive>()!.label, startsWith('演员39'));
      expect(primaryFocus!.rect.right, lessThanOrEqualTo(bounds.right + 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('Pause card appears after 1.5s pause with rating, overview, favorite/played and does not resume when card itself is tapped', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _SheetTestSession(_inceptionSnapshot());
      final data = _sampleData();

      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          clock: () => DateTime(2026, 11, 28, 21, 46),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      // Pause playback via Space -> after 1.5s pause card rises with film metadata.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 1);
      expect(find.text('已暂停'), findsOneWidget);
      expect(find.text('8.8'), findsOneWidget);
      expect(find.text('2010'), findsOneWidget);
      expect(find.text('148 分钟'), findsOneWidget);
      expect(find.text('PG-13'), findsOneWidget);
      expect(find.textContaining('道姆·柯布'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('ev_player_pause_card')),
          matching: find.textContaining('23:17 结束'),
        ),
        findsNothing,
      );

      // Clicking the pause card itself must NOT resume playback.
      await tester.tap(find.byKey(const Key('ev_player_pause_card')));
      await tester.pump();
      expect(session.resumeCalls, 0);

      // A4-2: info/pause card contains only metadata — no favorite/played buttons.
      expect(find.byKey(const Key('ev_pause_favorite_btn')), findsNothing);
      expect(find.byKey(const Key('ev_pause_played_btn')), findsNothing);

      // Space resumes playback and hides pause card cleanly
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(session.resumeCalls, 1);
      final opacity = tester.widget<AnimatedOpacity>(
        find.ancestor(of: find.byKey(const Key('ev_player_pause_card')), matching: find.byType(AnimatedOpacity)).first,
      );
      expect(opacity.opacity, 0.0);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('Chapters tab renders cards without redundant header, highlights active chapter, seeks, and shows empty state', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _SheetTestSession(_inceptionSnapshot());
      final data = _sampleData();

      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          initialSheetOpen: true,
          initialSheetTab: 'chapters',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_sheet_pane_chapters')), findsOneWidget);
      expect(find.text('点击章节直接跳转'), findsNothing);
      expect(find.text('1 · 梦境边缘'), findsOneWidget);
      expect(find.text('2 · 暴雨酒店失重'), findsOneWidget);
      expect(find.text('3 · 雪山要塞'), findsOneWidget);
      expect(find.byKey(const Key('ev_sheet_chapter_fallback_0')), findsNothing);
      expect(find.byKey(const Key('ev_sheet_chapter_fallback_1')), findsOneWidget);
      expect(find.byKey(const Key('ev_sheet_chapter_fallback_2')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_sheet_chapter_2')));
      await tester.pump();
      expect(session.seekCalls, [const Duration(hours: 1, minutes: 16, seconds: 5)]);
      expect(find.text('已跳转至 1:16:05'), findsOneWidget);

      // Empty chapters state
      final emptySession = _SheetTestSession(_inceptionSnapshot(chapters: const []));
      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          key: const ValueKey('empty_chapters'),
          session: emptySession,
          services: _sheetServices(data),
          initialSheetOpen: true,
          initialSheetTab: 'chapters',
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_sheet_chapters_empty')), findsOneWidget);
      expect(find.text('当前影片没有章节信息'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
      await emptySession.close();
    });

    testWidgets('Cast tab renders circular portraits, opens person overlay without pausing playback, and closes on Esc', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _SheetTestSession(_inceptionSnapshot());
      final data = _sampleData();

      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          initialSheetOpen: true,
          initialSheetTab: 'cast',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_sheet_pane_cast')), findsOneWidget);
      expect(find.byKey(const Key('ev_sheet_cast_0')), findsOneWidget);
      expect(find.text('基'), findsOneWidget);
      expect(find.text('Dom Cobb'), findsOneWidget);
      expect(find.text('导演'), findsWidgets);

      // v2: clicking actor card opens person overlay WITHOUT pausing playback.
      await tester.tap(find.byKey(const Key('ev_sheet_cast_0')));
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 0);
      expect(data.personCalls, ['p_leo']);
      expect(find.byKey(const Key('ev_person_overlay')), findsOneWidget);
      expect(find.text('星际穿越'), findsOneWidget);

      // Tapping same movie inside works shows "already playing" toast and stays open
      await tester.tap(find.byKey(const Key('ev_person_overlay_work_m_inception')));
      await tester.pump();
      expect(find.text('当前正在播放《盗梦空间》'), findsOneWidget);
      expect(find.byKey(const Key('ev_person_overlay')), findsOneWidget);

      // Esc closes person overlay first (NOT the bottom sheet)
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_person_overlay')), findsNothing);
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isTrue);

      // Re-opening via director card works; close button closes cleanly
      await tester.tap(find.byKey(const Key('ev_sheet_cast_2')));
      await tester.pumpAndSettle();
      expect(session.pauseCalls, 0);
      expect(find.byKey(const Key('ev_person_overlay')), findsOneWidget);
      expect(find.text('克里斯托弗·诺兰'), findsWidgets);

      await tester.tap(find.byKey(const Key('ev_person_overlay_resume')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_person_overlay')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('clicking another work in person overlay switches playback via EvPlayer.replaceActiveTarget', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final s1 = _SheetTestSession(_inceptionSnapshot());
      final s2 = _SheetTestSession(const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'm_interstellar'),
        item: MediaCard(id: 'm_interstellar', kind: MediaKind.movie, title: '星际穿越', year: 2014),
        phase: PlaybackPhase.playing,
      ));
      final playback = _SwitchPlayback({'m_inception': s1, 'm_interstellar': s2});
      final data = _sampleData();
      final services = EmbyViewServices(
        preferences: _StubPrefs(),
        accounts: _StubAccounts(),
        data: data,
        playback: playback,
      );
      final stage = EvStageController();
      final immersion = Immersion(stage: stage, services: services);
      final shell = EvShellController();
      addTearDown(() {
        immersion.dispose();
        stage.dispose();
        shell.dispose();
      });

      await tester.pumpWidget(
        _wrapPlayer(
          child: EvScope(
            services: services,
            stage: stage,
            immersion: immersion,
            shell: shell,
            child: Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => GestureDetector(
                  key: const Key('launch_player'),
                  onTap: () => unawaited(EvPlayer.open(
                    ctx,
                    const PlayTarget(itemId: 'm_inception'),
                    builder: (_, session, {origin, art}) => EvPlayerPage(
                      session: session,
                      services: services,
                      initialSheetOpen: session.snapshot.target.itemId == 'm_inception',
                      initialSheetTab: 'cast',
                    ),
                  )),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('launch_player')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_sheet_cast_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_person_overlay_work_m_interstellar')));
      await tester.pumpAndSettle();

      expect(playback.openedTargets.map((t) => t.itemId).toList(), ['m_inception', 'm_interstellar']);
      expect(s1.closeCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await s2.close();
    });

    testWidgets('episode falls back to seriesId people when episode people is empty, and sheet auto-closes on lock/credits/item change', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const epCard = MediaCard(
        id: 'ep1',
        kind: MediaKind.episode,
        title: '第一夜',
        seriesId: 'series_1',
        seriesName: '深夜食堂',
        seasonNumber: 1,
        episodeNumber: 1,
      );
      const ep2Card = MediaCard(
        id: 'ep2',
        kind: MediaKind.episode,
        title: '第二夜',
        seriesId: 'series_1',
        seriesName: '深夜食堂',
        seasonNumber: 1,
        episodeNumber: 2,
      );
      final data = _FakeSheetData(
        details: {
          'ep1': const MediaDetail(card: epCard),
          'ep2': const MediaDetail(card: ep2Card),
        },
        peopleByItem: {
          'ep1': const [],
          'series_1': const [PersonCredit(id: 'p_master', name: '小林薰', role: 'Actor', character: '老板')],
        },
        personDetails: const {},
      );
      final session = _SheetTestSession(const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'ep1', seriesId: 'series_1', episodeNumber: 1),
        item: epCard,
        phase: PlaybackPhase.playing,
        duration: Duration(minutes: 24),
        nextEpisode: ep2Card,
      ));

      await tester.pumpWidget(_wrapPlayer(
        child: EvPlayerPage(
          session: session,
          services: _sheetServices(data),
          initialSheetOpen: true,
          initialSheetTab: 'cast',
        ),
      ));
      await tester.pumpAndSettle();

      expect(data.peopleCalls, ['ep1', 'series_1']);
      expect(find.text('小林薰'), findsOneWidget);

      // Entering credits closes sheet
      session.emit(session._copy(creditsPrompt: CreditsPromptState.countingDown));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);

      // Re-open after dismissing credits, then switch episode -> closes sheet & clears cache
      session.emit(session._copy(creditsPrompt: CreditsPromptState.dismissed));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_player_cast')));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isTrue);

      session.emit(session._copy(
        generation: 2,
        target: const PlayTarget(itemId: 'ep2', seriesId: 'series_1', episodeNumber: 2),
        item: ep2Card,
      ));
      await tester.pumpAndSettle();
      expect(tester.widget<EvCreditsVideoFrame>(find.byType(EvCreditsVideoFrame)).sheetOpen, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await session.close();
    });

    testWidgets('renders cleanly with zero overflow across Cinema & Paper themes and 1440x900 / 2560x1440', (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final data = _sampleData();

      for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
        await tester.binding.setSurfaceSize(size);
        for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
          for (final tab in const ['chapters', 'cast']) {
            final session = _SheetTestSession(_inceptionSnapshot());
            await tester.pumpWidget(_wrapPlayer(
              size: size,
              mode: mode,
              child: EvPlayerPage(
                session: session,
                services: _sheetServices(data),
                initialSheetOpen: true,
                initialSheetTab: tab,
              ),
            ));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'size=$size mode=$mode tab=$tab');

            if (tab == 'cast') {
              await tester.tap(find.byKey(const Key('ev_sheet_cast_0')));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: 'person overlay size=$size mode=$mode');
            }

            await tester.pumpWidget(const SizedBox.shrink());
            await session.close();
          }
        }
      }
    });
  });
}
