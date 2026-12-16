import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/data/emby_media_data.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_controls.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Uint8List _kPng1x1 = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _MemThumb implements ArtworkRef {
  const _MemThumb(this.cacheKey);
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

class _InMemoryPrefs implements EmbyViewPreferences {
  _InMemoryPrefs();
  LocalPreferences _current = const LocalPreferences();
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;
  @override
  Future<void> update(LocalPreferences next) async {
    _current = next;
    _changes.add(_current);
  }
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

class _StripArtData implements EmbyViewData {
  _StripArtData(this._inner);
  final EmbyViewData _inner;

  MediaCard _strip(MediaCard c) => MediaCard(
    id: c.id,
    kind: c.kind,
    title: c.title,
    seriesId: c.seriesId,
    seriesName: c.seriesName,
    seasonId: c.seasonId,
    seasonNumber: c.seasonNumber,
    episodeNumber: c.episodeNumber,
    year: c.year,
    score: c.score,
    rating: c.rating,
    duration: c.duration,
    overview: c.overview,
    genres: c.genres,
    quality: c.quality,
  );

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    final list = await _inner.people(itemId);
    return [
      for (final p in list)
        PersonCredit(id: p.id, name: p.name, role: p.role, character: p.character),
    ];
  }

  @override
  Future<MediaDetail> detail(String itemId) async {
    final d = await _inner.detail(itemId);
    return MediaDetail(
      card: _strip(d.card),
      playTarget: d.playTarget,
      versions: d.versions,
      tagline: d.tagline,
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) => _inner.seasons(seriesId);

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    final res = await _inner.episodes(seriesId, seasonId);
    return SeasonEpisodes(
      season: res.season,
      playedCount: res.playedCount,
      episodes: [
        for (final e in res.episodes)
          EpisodeCard(
            card: _strip(e.card),
            episodeNumber: e.episodeNumber,
            played: e.played,
            resumePosition: e.resumePosition,
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LivePlaybackSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  _LivePlaybackSession({
    required PlaybackSnapshot initial,
    required this.onPlayNextEpisode,
  }) : _snap = initial;

  PlaybackSnapshot _snap;
  final Future<PlaybackSnapshot?> Function(MediaCard next) onPlayNextEpisode;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final List<Duration> seekLog = [];
  final List<Duration> thumbLog = [];

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF0A0A0D));

  void _emit(PlaybackSnapshot next) {
    _snap = next;
    _changes.add(next);
  }

  PlaybackSnapshot _copy({
    int? generation,
    PlayTarget? target,
    MediaCard? item,
    PlaybackPhase? phase,
    Duration? position,
    Duration? duration,
    double? playbackSpeed,
    MediaCard? nextEpisode,
    bool clearNext = false,
    CreditsPromptState? creditsPrompt,
  }) => PlaybackSnapshot(
    generation: generation ?? _snap.generation,
    target: target ?? _snap.target,
    item: item ?? _snap.item,
    phase: phase ?? _snap.phase,
    firstFrameLatency: _snap.firstFrameLatency,
    position: position ?? _snap.position,
    duration: duration ?? _snap.duration,
    bufferedUntil: _snap.bufferedUntil,
    quality: _snap.quality,
    chapters: _snap.chapters,
    audioTracks: _snap.audioTracks,
    subtitleTracks: _snap.subtitleTracks,
    selectedAudioId: _snap.selectedAudioId,
    selectedSubtitleId: _snap.selectedSubtitleId,
    playbackSpeed: playbackSpeed ?? _snap.playbackSpeed,
    nextEpisode: clearNext ? null : (nextEpisode ?? _snap.nextEpisode),
    creditsPrompt: creditsPrompt ?? _snap.creditsPrompt,
    anime4k: _snap.anime4k,
  );

  int dismissCreditsCalls = 0;

  void setCreditsPrompt(CreditsPromptState prompt) =>
      _emit(_copy(creditsPrompt: prompt));

  @override
  Future<void> pause() async => _emit(_copy(phase: PlaybackPhase.paused));
  @override
  Future<void> resume() async => _emit(_copy(phase: PlaybackPhase.playing));
  @override
  Future<void> seek(Duration position) async {
    seekLog.add(position);
    _emit(_copy(position: position));
  }
  @override
  Future<void> seekBy(Duration delta) => seek(_snap.position + delta);
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async =>
      _emit(_copy(playbackSpeed: speed));
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {}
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
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    final next = _snap.nextEpisode;
    if (next == null) return;
    final switched = await onPlayNextEpisode(next);
    if (switched != null) _emit(switched);
  }
  @override
  Future<void> dismissCreditsPrompt() async {
    dismissCreditsCalls++;
    _emit(_copy(creditsPrompt: CreditsPromptState.hidden));
  }
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async {
    thumbLog.add(position);
    return ThumbnailFrame(
      position: position,
      image: _MemThumb('thumb_${position.inSeconds}'),
    );
  }
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() => _changes.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final env = Platform.environment;
  final devUrl = env['EMBY_DEV_URL']?.trim() ?? '';
  final devUser = env['EMBY_DEV_USERNAME']?.trim() ?? '';
  final devPass = env['EMBY_DEV_PASSWORD']?.trim() ?? '';
  final skipReason = (devUrl.isEmpty || devUser.isEmpty || devPass.isEmpty)
      ? 'Set EMBY_DEV_URL / EMBY_DEV_USERNAME / EMBY_DEV_PASSWORD via secrets run --'
      : null;

  const compileReportDir = String.fromEnvironment('U5_REPORT_DIR');
  final reportDir = compileReportDir.trim().isNotEmpty
      ? compileReportDir.trim()
      : (env['U5_REPORT_DIR']?.trim() ?? '');

  testWidgets(
    'A4-2 U5 live sfw walkthrough',
    (tester) async {
      final prevHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevHttpOverrides);

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final liveData = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final client = EmbyMediaServerClient(
          baseUrl: devUrl,
          deviceInfo: const DeviceInfo(
            id: 'embyview-a42-u5-readonly',
            name: 'EmbyView-A42-Test',
            appName: 'EmbyView',
            appVersion: '1.0.0',
          ),
        );
        final auth = await client.authApi.authenticateByName(devUser, devPass);
        final token = auth['AccessToken'] as String;
        final user = auth['User'] as Map<String, dynamic>;
        final userId = user['Id'] as String;
        final serverId = (auth['ServerId'] as String?) ?? 'sfw-live';
        client.accessToken = token;
        client.userId = userId;

        final data = EmbyMediaData(
          client: client,
          serverId: serverId,
          indexStorage: prefs,
          backdropPrefetchDelay: const Duration(days: 1),
        );

        final home = await data.home(seriesSort: ShelfSort.added);
        MediaCard? chosenEp;
        MediaCard? nextEp;

        Future<void> trySeries(String seriesId) async {
          if (chosenEp != null) return;
          final seasons = await data.seasons(seriesId);
          for (final season in seasons) {
            final epPage = await data.episodes(seriesId, season.id);
            if (epPage.episodes.length >= 2) {
              final adj = await data.adjacentEpisodes(epPage.episodes.first.card.id);
              if (adj.next != null) {
                chosenEp = epPage.episodes.first.card;
                nextEp = adj.next;
                return;
              }
            }
          }
        }

        final candidates = <MediaCard>[
          ...?home.anime?.items,
          for (final r in home.continueWatching) r.card,
          ...?home.series?.items,
        ];
        for (final card in candidates) {
          if (chosenEp != null) break;
          if (card.kind == MediaKind.episode) {
            final adj = await data.adjacentEpisodes(card.id);
            if (adj.next != null) {
              chosenEp = card;
              nextEp = adj.next;
              break;
            }
          } else if (card.kind == MediaKind.series) {
            await trySeries(card.id);
          }
        }
        if (chosenEp == null) {
          final tvSearch = await data.search('第');
          for (final g in tvSearch.groups) {
            for (final card in g.items) {
              if (chosenEp != null) break;
              if (card.kind == MediaKind.series) {
                await trySeries(card.id);
              }
            }
          }
        }

        final ep = chosenEp!;
        final detail = await data.detail(ep.id);
        final seriesDetail = (ep.seriesId?.isNotEmpty == true)
            ? await data.detail(ep.seriesId!)
            : null;
        final people = await data.people(ep.id);
        final nextAdj = await data.adjacentEpisodes(nextEp!.id);
        return (
          data: data,
          ep: ep,
          nextEp: nextEp!,
          afterNextEp: nextAdj.next,
          detail: detail,
          seriesGenres: seriesDetail?.card.genres ?? const <String>[],
          people: people,
        );
      });

      final data = liveData!.data;
      final ep = liveData.ep;
      final nextEp = liveData.nextEp;
      final afterNextEp = liveData.afterNextEp;
      final detail = liveData.detail;
      final seriesGenres = liveData.seriesGenres;
      final people = liveData.people;
      final duration = detail.card.duration ?? const Duration(minutes: 42);
      final startPos = const Duration(minutes: 5);

      MediaCard stripNetworkArt(MediaCard c) => MediaCard(
        id: c.id,
        kind: c.kind,
        title: c.title,
        seriesId: c.seriesId,
        seriesName: c.seriesName,
        seasonId: c.seasonId,
        seasonNumber: c.seasonNumber,
        episodeNumber: c.episodeNumber,
        year: c.year,
        score: c.score,
        rating: c.rating,
        duration: c.duration,
        overview: c.overview,
        genres: c.genres.isNotEmpty ? c.genres : seriesGenres,
        quality: c.quality,
      );

      PlaybackSnapshot buildSnap(MediaCard card, {MediaCard? next, int gen = 1}) =>
          PlaybackSnapshot(
            generation: gen,
            target: PlayTarget(
              itemId: card.id,
              seriesId: card.seriesId,
              episodeNumber: card.episodeNumber,
            ),
            item: stripNetworkArt(card),
            phase: PlaybackPhase.playing,
            firstFrameLatency: const Duration(milliseconds: 60),
            position: startPos,
            duration: card.duration ?? duration,
            bufferedUntil: startPos + const Duration(minutes: 3),
            quality: card.quality ??
                const MediaQuality(
                  origin: MediaOrigin.nasLocal,
                  resolution: '4K',
                  videoRange: 'Dolby Vision',
                  audioLabel: 'TrueHD Atmos 7.1',
                ),
            chapters: const [
              ChapterMark(start: Duration.zero, name: '片头'),
              ChapterMark(start: Duration(minutes: 3), name: '序幕'),
              ChapterMark(start: Duration(minutes: 15), name: '展开'),
            ],
            audioTracks: const [
              PlaybackTrack(
                id: 'a1',
                name: '原声 5.1',
                language: 'jpn',
                format: 'EAC3',
                layout: '5.1',
                source: PlaybackTrackSource.embedded,
              ),
            ],
            subtitleTracks: const [
              PlaybackTrack(
                id: 's1',
                name: '简体中文',
                language: 'chi',
                format: 'ass',
                source: PlaybackTrackSource.embedded,
              ),
              PlaybackTrack(
                id: 's2',
                name: 'English',
                language: 'eng',
                format: 'srt',
                source: PlaybackTrackSource.embedded,
              ),
            ],
            selectedAudioId: 'a1',
            selectedSubtitleId: 's1',
            nextEpisode: next != null ? stripNetworkArt(next) : null,
            anime4k: const Anime4kSnapshot(
              supported: true,
              state: Anime4kState.off,
            ),
          );

      final memPrefs = _InMemoryPrefs();
      final services = EmbyViewServices(
        sessionId: 'a42-u5-live',
        preferences: memPrefs,
        accounts: _StubAccounts(),
        data: _StripArtData(data),
      );

      // ========== PART A: U5 Live Walkthrough ==========
      final u5Session = _LivePlaybackSession(
        initial: buildSnap(ep, next: nextEp),
        onPlayNextEpisode: (next) async =>
            buildSnap(next, next: afterNextEp, gen: 2),
      );
      var exited = 0;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1440, 900), devicePixelRatio: 1.0),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.desk,
              child: EvPlayerPage(
                session: u5Session,
                services: services,
                onClose: () => exited++,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));

      final u5Report = <String, Object?>{};
      u5Report['episode_id'] = ep.id;
      u5Report['episode_title'] = ep.title;
      u5Report['series_name'] = ep.seriesName;
      u5Report['genres'] = ep.genres.isNotEmpty ? ep.genres : seriesGenres;
      u5Report['next_episode_id'] = nextEp.id;
      u5Report['next_episode_title'] = nextEp.title;
      u5Report['people_count'] = people.length;

      // Step 1: Bar starts hidden
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isFalse,
      );
      u5Report['step1_bar_hidden'] = true;

      // Step 2: Single ← and single →
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 100));
      final afterLeft = u5Session.snapshot.position;
      expect(afterLeft, startPos - const Duration(seconds: 10));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      final afterRight = u5Session.snapshot.position;
      expect(afterRight, startPos);
      u5Report['step2_single_left_right'] = {
        'after_left_sec': afterLeft.inSeconds,
        'after_right_sec': afterRight.inSeconds,
      };

      // Step 3: Hold → for 1.5s (10 repeats at 150ms), check continuous preview + single commit on keyUp
      final seeksBeforeHold = u5Session.seekLog.length;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.pump(const Duration(milliseconds: 150));
      expect(u5Session.seekLog.length, seeksBeforeHold);
      expect(u5Session.thumbLog, isNotEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 100));
      expect(u5Session.seekLog.length, seeksBeforeHold + 1);
      final afterHold = u5Session.snapshot.position;
      expect(afterHold, startPos + const Duration(seconds: 100));
      u5Report['step3_hold_right_1500ms'] = {
        'commits_during_hold': 0,
        'commits_after_release': 1,
        'thumb_requests': u5Session.thumbLog.length,
        'position_after_sec': afterHold.inSeconds,
      };

      // Step 4: Bar remains hidden after ←/→ and ↑ (F1: both desktop and big stay hidden),
      // then OK shows bar on progress.
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isTrue,
      );
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus,
        PlayerBarFocus.progress,
      );
      u5Report['step4_ok_shows_progress'] = true;

      // Step 5: ↓ enters button row; first ensure non-learning mode and walk all buttons,
      // then toggle learning mode ON and walk again to verify folding into `more` + inline learning tools.
      final autoLearningOn =
          find.byKey(const Key('ev_learn_osd_autopause')).evaluate().isNotEmpty;
      u5Report['auto_learning_triggered_on_foreign_audio'] = autoLearningOn;
      if (autoLearningOn) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
        await tester.pump(const Duration(milliseconds: 120));
      }

      Future<List<String>> walkButtonRow() async {
        // Make sure bar is on progress first, then ↓ into button row at index 0.
        if (tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus ==
            PlayerBarFocus.buttons) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.pump(const Duration(milliseconds: 80));
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus,
          PlayerBarFocus.buttons,
        );
        // Ensure we start at index 0 (playPause)
        for (var i = 0; i < 20; i++) {
          if (FocusManager.instance.primaryFocus?.debugLabel ==
              'ev_player_btn_playPause') {
            break;
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump(const Duration(milliseconds: 40));
        }
        final trail = <String>[];
        for (var i = 0; i < 20; i++) {
          final lbl = FocusManager.instance.primaryFocus?.debugLabel ?? 'none';
          if (trail.isEmpty || trail.last != lbl) {
            trail.add(lbl);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump(const Duration(milliseconds: 50));
        }
        return trail;
      }

      final normalTrail = await walkButtonRow();
      u5Report['step5_button_focus_trail_normal'] = normalTrail;
      expect(normalTrail.first, 'ev_player_btn_playPause');
      expect(normalTrail, contains('ev_player_btn_nextEpisode'));
      expect(normalTrail, contains('ev_player_btn_information'));
      expect(normalTrail, contains('ev_player_btn_episodes'));
      expect(normalTrail, contains('ev_player_btn_chapters'));
      if (people.isNotEmpty) {
        expect(normalTrail, contains('ev_player_btn_people'));
      }
      u5Report['step5_people_button_on_startup'] =
          normalTrail.contains('ev_player_btn_people');
      expect(normalTrail, isNot(contains('ev_player_btn_more')));
      expect(normalTrail, contains('ev_player_btn_learning'));
      expect(normalTrail.last, 'ev_player_btn_fullscreen');

      // Walk again with learning mode ON (episodes/chapters/people folded into `more` + inline learning tools).
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pump(const Duration(milliseconds: 120));
      final learningTrail = await walkButtonRow();
      u5Report['step5_button_focus_trail_learning'] = learningTrail;
      expect(learningTrail.first, 'ev_player_btn_playPause');
      expect(learningTrail, contains('ev_player_btn_information'));
      expect(learningTrail, contains('ev_player_btn_more'));
      expect(learningTrail, contains('ev_player_btn_learningAutoPause'));
      expect(learningTrail, contains('ev_player_btn_learningMask'));
      expect(learningTrail, contains('ev_player_btn_learningPeek'));
      expect(learningTrail, contains('ev_player_btn_learningVocab'));
      expect(learningTrail, isNot(contains('ev_player_btn_episodes')));
      expect(learningTrail, isNot(contains('ev_player_btn_chapters')));
      expect(learningTrail.last, 'ev_player_btn_fullscreen');

      // Expand `more` inline and verify episodes/chapters/people appear in place.
      await tester.tap(find.byKey(const Key('ev_player_more')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('ev_player_more')), findsNothing);
      expect(find.byKey(const Key('ev_player_episodes')), findsOneWidget);
      u5Report['step5_learning_more_expanded'] = true;

      // Turn learning mode back OFF for steps 6-12.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pump(const Duration(milliseconds: 120));
      final focusTrail = normalTrail;

      // Step 6: ↑ returns to progress
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).barFocus,
        PlayerBarFocus.progress,
      );
      u5Report['step6_up_to_progress'] = true;

      // Step 7: Next episode via ⏭ (↓ -> → to nextEpisode -> OK)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 60));
      // Walk left back to playPause, then 1 right to nextEpisode
      for (var i = 0; i < focusTrail.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'ev_player_btn_nextEpisode',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 500));
      expect(u5Session.snapshot.target.itemId, nextEp.id);
      u5Report['step7_next_episode_switched'] = u5Session.snapshot.target.itemId;

      // Step 8 (A4-3): Drawer focus fence & Esc return order (episodes + cast)
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(const Key('ev_player_chapters')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const Key('ev_sheet_pane_chapters')), findsOneWidget);
      final seeksBeforeDrawer = u5Session.seekLog.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 80));
      expect(u5Session.seekLog.length, seeksBeforeDrawer);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ev_sheet_pane_chapters')), findsNothing);
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isTrue,
      );
      final drawerReturnFocus = FocusManager.instance.primaryFocus?.debugLabel;
      u5Report['step8_drawer_focus_and_back'] = {
        'seeks_leaked': 0,
        'closed_on_esc': true,
        'return_focus': drawerReturnFocus,
      };

      // Step 9 (A4-3): Side panel single title (no tabs), focus fence & Esc return order
      await tester.tap(find.byKey(const Key('ev_player_tab_subs')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('ev_pop_sub_style')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('ev_panel_title')), findsOneWidget);
      expect(find.text('字幕 · 更多'), findsOneWidget);
      expect(find.byKey(const Key('ev_panel_tab_subs')), findsNothing);
      final seeksBeforePanel = u5Session.seekLog.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 80));
      expect(u5Session.seekLog.length, seeksBeforePanel);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isTrue,
      );
      u5Report['step9_side_panel_single_title_and_back'] = {
        'title': '字幕 · 更多',
        'tabs_removed': true,
        'seeks_leaked': 0,
        'closed_on_esc': true,
      };

      // Step 10 (A4-3): Credits next-episode card focus fence & Esc return order
      if (u5Session.snapshot.nextEpisode != null) {
        u5Session.setCreditsPrompt(CreditsPromptState.countingDown);
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.byKey(const Key('ev_credits_card')), findsOneWidget);
        final seeksBeforeCredits = u5Session.seekLog.length;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 80));
        expect(u5Session.seekLog.length, seeksBeforeCredits);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 350));
        expect(u5Session.dismissCreditsCalls, 1);
        expect(exited, 0);
        u5Report['step10_credits_card_focus_and_back'] = {
          'seeks_leaked': 0,
          'dismissed_on_esc': true,
          'exited_prematurely': false,
        };
      }

      // Step 11: Esc hides bar -> Esc exits player
      if (!tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<EvPlayerControls>(find.byType(EvPlayerControls)).visible,
        isFalse,
      );
      expect(exited, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
      expect(exited, 1);
      u5Report['step11_back_hides_then_exits'] = true;

      final reportJson = const JsonEncoder.withIndent('  ').convert(u5Report);
      debugPrint('[A4_U5] report=${jsonEncode(u5Report)}');
      if (reportDir.isNotEmpty) {
        try {
          final dir = Directory(reportDir);
          if (!dir.existsSync()) dir.createSync(recursive: true);
          await File('${dir.path}/a43-u5-report.json').writeAsString(reportJson);
        } on FileSystemException {
          final fallback = Directory.systemTemp.createTempSync('ev_u5_report_');
          final file = File('${fallback.path}/a43-u5-report.json');
          await file.writeAsString(reportJson);
          debugPrint('[A4_U5] report_fallback=${file.path}');
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await u5Session.close();
      data.dispose();
    },
    skip: skipReason != null,
  );
}
