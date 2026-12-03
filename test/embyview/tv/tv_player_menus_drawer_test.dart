import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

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
  @override final String id;
  @override String get cacheKey => 'fake_$id';
  @override ImageProvider<Object> get image => MemoryImage(_kPng1x1);
  @override ImageProvider<Object> imageForWidth(int physicalWidth) { requestedWidths.add(physicalWidth); return MemoryImage(_kPng1x1); }
  final List<int> requestedWidths = [];
  @override double? get aspectRatio => 16 / 9;
  @override int? get width => 1920;
  @override int? get height => 1080;
}

class _FakePrefs extends Fake implements EmbyViewPreferences {
  _FakePrefs([this._current = const LocalPreferences()]);
  LocalPreferences _current;
  final _ctrl = StreamController<LocalPreferences>.broadcast(sync: true);
  final List<LocalPreferences> updated = [];
  @override LocalPreferences get current => _current;
  @override Stream<LocalPreferences> get changes => _ctrl.stream;
  @override Future<void> update(LocalPreferences value) async { _current = value; updated.add(value); _ctrl.add(value); }
  Future<void> close() => _ctrl.close();
}

class _FakeAccounts extends Fake implements EmbyViewAccounts {
  final _ctrl = StreamController<AccountSnapshot>.broadcast(sync: true);
  @override AccountSnapshot get snapshot => const AccountSnapshot(phase: AccountPhase.signedIn);
  @override Stream<AccountSnapshot> get changes => _ctrl.stream;
  @override Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  Future<void> close() => _ctrl.close();
}

class _FakeVoice implements VoiceInput {
  _FakeVoice({this.failStart = false});
  final bool failStart;
  VoiceSnapshot _snap = const VoiceSnapshot();
  final _ctrl = StreamController<VoiceSnapshot>.broadcast(sync: true);
  int startCalls = 0, cancelCalls = 0;

  void emit(VoiceSnapshot s) { _snap = s; _ctrl.add(s); }
  @override VoiceSnapshot get snapshot => _snap;
  @override Stream<VoiceSnapshot> get changes => _ctrl.stream;
  @override Future<List<VoiceLocale>> locales() async => const [VoiceLocale(id: 'zh-CN', label: '中文')];
  @override Future<void> start({String? localeId}) async {
    startCalls++;
    if (failStart) {
      emit(const VoiceSnapshot(phase: VoicePhase.failed, revision: 1, failureKind: VoiceFailureKind.unavailable));
      return;
    }
    emit(const VoiceSnapshot(phase: VoicePhase.listening, revision: 1));
  }
  @override Future<void> stop() async {}
  @override Future<void> cancel() async { cancelCalls++; }
  Future<void> close() => _ctrl.close();
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snap, {this.searchGroups = const []});
  SubtitleSnapshot _snap;
  List<SubtitleSearchGroup> searchGroups;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  final List<String?> searchQueries = [];
  final List<SubtitleCandidate> usedCandidates = [];
  final List<String> translatedIds = [], alignedIds = [], retriedIds = [];
  int startAiCalls = 0, cancelAiCalls = 0;

  void emit(SubtitleSnapshot next) { _snap = next; _ctrl.add(next); }
  @override SubtitleSnapshot get snapshot => _snap;
  @override Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  @override Future<List<SubtitleSearchGroup>> search(String? text) async { searchQueries.add(text); return searchGroups; }
  @override Future<void> useCandidate(SubtitleCandidate candidate) async { usedCandidates.add(candidate); }
  @override Future<void> startAi() async { startAiCalls++; }
  @override Future<void> cancelAi() async { cancelAiCalls++; }
  @override Future<void> translate(String trackId) async { translatedIds.add(trackId); }
  @override Future<void> align(String trackId) async { alignedIds.add(trackId); }
  @override Future<void> retrySave(String trackId) async { retriedIds.add(trackId); }
  @override Future<void> close() async { if (!_ctrl.isClosed) await _ctrl.close(); }
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel, {this.supportsLocalAsr = false});
  final _FakeSubtitlePanel panel;
  @override final bool supportsLocalAsr;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async => const MediaDirectoryVerification();
  @override Future<SubtitleAvailability> availability(String itemId) async => const SubtitleAvailability();
  @override SubtitlePanel bind(PlaybackSession session) => panel;
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => throw UnimplementedError();
  @override Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override Future<AiUsage> usage() async => const AiUsage(month: '2026-12');
  @override Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override Future<void> cancelJob(String jobId, {String? episodeId}) async {}
}

class _FakeData extends Fake implements EmbyViewData {
  _FakeData({this.seasonList = const [], this.episodesBySeason = const {}, this.personList = const []});
  final List<SeasonSummary> seasonList;
  final Map<String, List<EpisodeCard>> episodesBySeason;
  final List<PersonCredit> personList;

  @override Future<MediaDetail> detail(String itemId) async => MediaDetail(card: MediaCard(id: itemId, title: '绝命毒师', kind: MediaKind.episode, seriesId: 's_bb', seasonId: 'sea_2'));
  @override Future<List<SeasonSummary>> seasons(String seriesId) async => seasonList;
  @override Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    final s = seasonList.firstWhere((e) => e.id == seasonId, orElse: () => SeasonSummary(id: seasonId, name: '第 1 季', total: 0));
    return SeasonEpisodes(season: s, episodes: episodesBySeason[seasonId] ?? const [], playedCount: 0);
  }
  @override Future<List<PersonCredit>> people(String itemId) async => personList;
}

class _FakeSession implements PlaybackSession, PlaybackQueueControl {
  _FakeSession(this._snap);
  PlaybackSnapshot _snap;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final List<String?> selectedSubs = [];
  final List<String> selectedAudios = [], selectedOutputs = [], playedEpisodes = [];
  final List<double> setSpeeds = [];
  final List<Duration> seeks = [];
  int openBtSettingsCalls = 0;

  void emit(PlaybackSnapshot next) { _snap = next; _ctrl.add(next); }
  @override PlaybackSnapshot get snapshot => _snap;
  @override Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF101014));
  @override Future<void> resume() async {}
  @override Future<void> pause() async {}
  @override Future<void> seek(Duration position) async { seeks.add(position); }
  @override Future<void> seekBy(Duration delta) async {}
  @override Future<void> setVolume(double fraction) async {}
  @override Future<void> setMuted(bool muted) async {}
  @override Future<void> setPlaybackSpeed(double speed) async { setSpeeds.add(speed); }
  @override Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override Future<void> selectAudio(String trackId) async { selectedAudios.add(trackId); }
  @override Future<void> selectSubtitle(String? trackId) async {
    selectedSubs.add(trackId);
    emit(PlaybackSnapshot(
      generation: _snap.generation, target: _snap.target, item: _snap.item, phase: _snap.phase,
      position: _snap.position, duration: _snap.duration, chapters: _snap.chapters,
      audioTracks: _snap.audioTracks, subtitleTracks: _snap.subtitleTracks,
      selectedAudioId: _snap.selectedAudioId, selectedSubtitleId: trackId,
      secondarySubtitleId: _snap.secondarySubtitleId, subtitleOverlayId: trackId,
      playbackSpeed: _snap.playbackSpeed, audioOutput: _snap.audioOutput,
      previousEpisode: _snap.previousEpisode, nextEpisode: _snap.nextEpisode,
    ));
  }
  @override Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override Future<void> setAnime4k(bool enabled) async {}
  @override Future<void> setAnime4kComparison(double? split) async {}
  @override Future<void> setPictureInPicture(bool enabled) async {}
  @override Future<void> setFullscreen(bool enabled) async {}
  @override Future<void> skipIntro() async {}
  @override Future<void> toggleAudioOutput() async {}
  @override Future<void> selectAudioOutput(String deviceId) async { selectedOutputs.add(deviceId); }
  @override Future<void> openAudioOutputSettings() async { openBtSettingsCalls++; }
  @override Future<void> playNext({bool finishCurrent = false}) async {}
  @override Future<void> playPrevious() async {}
  @override Future<bool> playEpisode(String itemId) async { playedEpisodes.add(itemId); return true; }
  @override Future<void> dismissCreditsPrompt() async {}
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override Future<void> retryOpen() async {}
  @override Future<void> close() async { if (!_ctrl.isClosed) await _ctrl.close(); }
}

void _configureTv(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1920, 1080);
  addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });
}

Widget _wrap(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
);

PlaybackSnapshot _sampleSnap({
  String? selectedSub = 'sub_zh',
  String? selectedAudio = 'aud_en',
  double speed = 1.0,
  AudioOutputSnapshot? audioOutput,
}) {
  final art = _FakeArt('ep5');
  return PlaybackSnapshot(
    generation: 1,
    target: const PlayTarget(itemId: 'ep5', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 5),
    item: MediaCard(
      id: 'ep5', title: '破损', kind: MediaKind.episode, seriesId: 's_bb', seriesName: '绝命毒师',
      seasonId: 'sea_2', seasonNumber: 2, episodeNumber: 5, duration: const Duration(minutes: 47),
      art: CardArtwork(landscape: ArtworkPlan(layers: [ArtworkLayer(source: art)])),
    ),
    phase: PlaybackPhase.playing,
    position: const Duration(minutes: 16, seconds: 20),
    duration: const Duration(minutes: 47),
    chapters: [
      ChapterMark(start: Duration.zero, name: 'Intro', thumbnail: _FakeArt('ch0')),
      ChapterMark(start: const Duration(minutes: 12), name: '谈判', thumbnail: _FakeArt('ch1')),
      ChapterMark(start: const Duration(minutes: 30), name: '尾声', thumbnail: _FakeArt('ch2')),
    ],
    audioTracks: const [
      PlaybackTrack(id: 'aud_en', name: 'English', language: 'en', source: PlaybackTrackSource.embedded, format: 'truehd', layout: '5.1'),
      PlaybackTrack(id: 'aud_cm', name: 'English Commentary', language: 'en', source: PlaybackTrackSource.embedded, format: 'ac3', layout: '2.0'),
    ],
    subtitleTracks: const [
      PlaybackTrack(id: 'sub_zh', name: '简体中文', language: 'zh-hans', source: PlaybackTrackSource.embedded, format: 'ass'),
      PlaybackTrack(id: 'sub_bi', name: '中英双语', language: 'zh', source: PlaybackTrackSource.nas, format: 'srt'),
      PlaybackTrack(id: 'sub_en', name: 'English', language: 'en', source: PlaybackTrackSource.embedded, format: 'srt', supportsSecondarySubtitle: true),
    ],
    selectedAudioId: selectedAudio,
    selectedSubtitleId: selectedSub,
    subtitleOverlayId: selectedSub,
    playbackSpeed: speed,
    audioOutput: audioOutput ?? const AudioOutputSnapshot(
      switchingSupported: true,
      current: AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi),
      delivery: AudioDelivery.passthrough,
      devices: [
        AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi),
        AudioOutputDevice(id: 'bt_1', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth),
      ],
    ),
  );
}

void main() {
  group('C3.4 — Subtitles live preview, Audio & Output, Speed, Learning slot & Render rules', () {
    testWidgets('subtitle focus live-previews (debounced), Back restores original, OK commits, Left/Right switches to Audio', (tester) async {
      _configureTv(tester);
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_zh'));
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel));
      final session = _FakeSession(_sampleSnap(selectedSub: 'sub_zh'));
      addTearDown(() async { await session.close(); await panel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Open subtitles menu.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsOneWidget);

      // TV rendering rules: zero BackdropFilter, zero ImageFiltered, zero steady-state Opacity/FadeTransition inside menu.
      final menuScope = find.byKey(const Key('ev_tv_player_menu_slot_subtitles'));
      expect(find.descendant(of: menuScope, matching: find.byType(BackdropFilter)), findsNothing);
      expect(find.descendant(of: menuScope, matching: find.byType(ImageFiltered)), findsNothing);
      expect(find.descendant(of: menuScope, matching: find.byType(Opacity)), findsNothing);
      expect(find.descendant(of: menuScope, matching: find.byType(FadeTransition)), findsNothing);

      // Subtitle shifts left while menu is open.
      final pos = tester.widget<AnimatedPositioned>(find.byKey(const Key('ev_tv_player_subtitle_pos')));
      expect(pos.right, closeTo(48 + 686, 1));

      // Move focus down onto '中英双语' (sub_bi) -> debounced preview fires selectSubtitle('sub_bi').
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 50));
      expect(session.selectedSubs, isEmpty); // still debouncing
      await tester.pump(const Duration(milliseconds: 150));
      expect(session.selectedSubs, ['sub_bi']);

      // Press Back -> restores original subtitle ('sub_zh') and unmounts menu completely.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);
      expect(session.selectedSubs.last, 'sub_zh');

      // Reopen subtitles menu -> move to sub_bi -> press OK -> commits sub_bi & closes.
      session.selectedSubs.clear();
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsNothing);
      expect(session.snapshot.selectedSubtitleId, 'sub_bi');

      // Reopen subtitles menu -> press Right -> switches to Audio menu; press Left -> back to Subtitles.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_audio')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsOneWidget);

      // Secondary subtitle toggle is D-pad focusable via Up from top item and toggled via OK.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // sub_bi -> sub_zh
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // sub_zh -> off
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp); // off -> secondary toggle
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_sub_secondary_toggle');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_sub_sec_off')), findsOneWidget);
    });

    testWidgets('audio menu selects track, audio output device, shows failure & opens Bluetooth settings', (tester) async {
      _configureTv(tester);
      final session = _FakeSession(_sampleSnap(
        audioOutput: const AudioOutputSnapshot(
          switchingSupported: true,
          current: AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi),
          delivery: AudioDelivery.passthrough,
          pendingDeviceId: 'bt_1',
          failure: EmbyViewFailure('蓝牙连接超时'),
          devices: [
            AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi),
            AudioOutputDevice(id: 'bt_1', name: 'Sony WH-1000XM5', kind: AudioOutputKind.bluetooth),
            AudioOutputDevice(id: 'spk_1', name: 'sdk_google_atv64_amati_arm64', kind: AudioOutputKind.speaker),
          ],
        ),
      ));
      addTearDown(session.close);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_audio')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_audio_output_error')), findsOneWidget);
      expect(find.text('切换中'), findsOneWidget);
      expect(find.text('本机扬声器'), findsOneWidget);
      expect(find.text('sdk_google_atv64_amati_arm64'), findsNothing);

      // Select Bluetooth output device.
      await tester.tap(find.byKey(const Key('ev_tv_audio_output_bt_1')));
      await tester.pump();
      expect(session.selectedOutputs, ['bt_1']);

      // Select commentary audio track.
      await tester.tap(find.byKey(const Key('ev_tv_audio_track_aud_cm')));
      await tester.pumpAndSettle();
      expect(session.selectedAudios, ['aud_cm']);
      expect(find.byKey(const Key('ev_tv_menu_audio')), findsNothing);

      // Reopen & tap Bluetooth settings.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_audio')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_audio_bt_settings')));
      await tester.pumpAndSettle();
      expect(session.openBtSettingsCalls, 1);
    });

    testWidgets('speed menu selects speed and learning menu shell hosts W3.3 slot builder', (tester) async {
      _configureTv(tester);
      final session = _FakeSession(_sampleSnap(speed: 1.0));
      addTearDown(session.close);
      var dismissedBySlot = false;

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session, skipOpeningOverlay: true,
        learningMenuContentBuilder: (_, _, onDismiss) => GestureDetector(
          key: const Key('w33_learning_slot_item'),
          onTap: () { dismissedBySlot = true; onDismiss(); },
          child: const Text('生词本（W3.3 插槽）'),
        ),
      )));
      await tester.pumpAndSettle();

      // Open Speed menu & pick 1.5x.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_speed')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_speed')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_speed_opt_1.5')));
      await tester.pumpAndSettle();
      expect(session.setSpeeds, [1.5]);
      expect(find.byKey(const Key('ev_tv_menu_speed')), findsNothing);

      // Open Learning menu -> renders W3.3 slot content & dismisses cleanly.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_learning')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_learning')), findsOneWidget);
      expect(find.byKey(const Key('w33_learning_slot_item')), findsOneWidget);
      await tester.tap(find.byKey(const Key('w33_learning_slot_item')));
      await tester.pumpAndSettle();
      expect(dismissedBySlot, isTrue);
      expect(find.byKey(const Key('ev_tv_menu_learning')), findsNothing);
    });
  });

  group('C3.4 — Episodes, Chapters & Cast drawers', () {
    testWidgets('episodes drawer shows seasons, updates focused overview locally, plays episode & closes on Down', (tester) async {
      _configureTv(tester);
      final ep4 = EpisodeCard(card: MediaCard(id: 'ep4', title: '跌落', kind: MediaKind.episode, episodeNumber: 4, overview: '第四集简介内容', duration: const Duration(minutes: 45)), episodeNumber: 4, played: true);
      final ep5 = EpisodeCard(card: MediaCard(id: 'ep5', title: '破损', kind: MediaKind.episode, episodeNumber: 5, overview: '第五集正在播放的简介', duration: const Duration(minutes: 47)), episodeNumber: 5);
      final ep6 = EpisodeCard(card: MediaCard(id: 'ep6', title: '躲猫猫', kind: MediaKind.episode, episodeNumber: 6, overview: '第六集焦点联动简介', duration: const Duration(minutes: 48)), episodeNumber: 6);
      final s1Ep1 = EpisodeCard(card: MediaCard(id: 's1e1', title: '试播集', kind: MediaKind.episode, episodeNumber: 1, overview: '第一季首集'), episodeNumber: 1);

      final data = _FakeData(
        seasonList: const [SeasonSummary(id: 'sea_1', name: '第 1 季', number: 1, total: 7), SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 13)],
        episodesBySeason: {'sea_1': [s1Ep1], 'sea_2': [ep4, ep5, ep6]},
      );
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_sampleSnap());
      addTearDown(() async { await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_episodes')));
      await tester.pumpAndSettle();

      // Drawer open, controls still visible, zero BackdropFilter / ImageFiltered / steady-state Opacity.
      final drawerSlot = find.byKey(const Key('ev_tv_player_drawer_slot_episodes'));
      expect(drawerSlot, findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsOneWidget);
      expect(find.descendant(of: drawerSlot, matching: find.byType(BackdropFilter)), findsNothing);
      expect(find.descendant(of: drawerSlot, matching: find.byType(ImageFiltered)), findsNothing);
      expect(find.descendant(of: drawerSlot, matching: find.byType(Opacity)), findsNothing);
      expect(find.descendant(of: drawerSlot, matching: find.byType(FadeTransition)), findsNothing);

      // Initially focused on current episode (ep5) -> shows ep5 overview.
      expect(find.text('第五集正在播放的简介'), findsOneWidget);

      // Move right to ep6 -> overview updates locally to ep6.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('第六集焦点联动简介'), findsOneWidget);

      // Press OK -> plays ep6 and closes drawer.
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(session.playedEpisodes, ['ep6']);
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsNothing);

      // Reopen drawer -> switch season to 第 1 季 -> shows s1e1 -> Down closes drawer.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_episodes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_drawer_season_sea_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_ep_s1e1')), findsOneWidget);

      // Down from season pill moves focus into episode rail; second Down closes drawer.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_episodes')), findsNothing);
    });

    testWidgets('chapters drawer seeks on OK and cast drawer exits player & pushes EvTvPersonRoute', (tester) async {
      _configureTv(tester);
      final data = _FakeData(personList: [
        PersonCredit(id: 'p_cranston', name: 'Bryan Cranston', role: 'Actor', character: 'Walter White', avatar: _FakeArt('p1')),
        const PersonCredit(id: 'p_paul', name: 'Aaron Paul', role: 'Actor', character: 'Jesse Pinkman'),
      ]);
      final prefs = _FakePrefs(), accounts = _FakeAccounts(), nav = EvTvNavController();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, data: data);
      final session = _FakeSession(_sampleSnap());
      var closed = 0;
      addTearDown(() async { nav.dispose(); await session.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        session: session, services: services, nav: nav, skipOpeningOverlay: true, onClose: () => closed++,
      )));
      await tester.pumpAndSettle();

      // Open Chapters drawer & tap chapter 2 (30:00).
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_chapters')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_drawer_chapter_2')));
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(minutes: 30)]);
      expect(find.byKey(const Key('ev_tv_drawer_chapters')), findsNothing);

      // Open Cast drawer & tap Bryan Cranston -> closes player & pushes EvTvPersonRoute.
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_cast')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_drawer_cast')), findsOneWidget);
      expect(find.text('Bryan Cranston'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_drawer_person_p_cranston')));
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(nav.current, isA<EvTvPersonRoute>());
      expect((nav.current as EvTvPersonRoute).personId, 'p_cranston');
    });
  });

  group('C3.5 & C3.6 — Online search, Style/Offset & AI translation subpages', () {
    testWidgets('C3.5 online search supports voice input, keyboard fallback, candidate activation & save state', (tester) async {
      _configureTv(tester);
      const cand = SubtitleCandidate(id: 'cand_1', source: SubtitleSource.assrt, name: 'Breaking.Bad.S02E05.中英.ass', language: '简体中文', format: 'ass');
      final panel = _FakeSubtitlePanel(
        const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_zh'),
        searchGroups: const [
          SubtitleSearchGroup(source: SubtitleSource.assrt, candidates: [cand]),
          SubtitleSearchGroup(source: SubtitleSource.openSubtitles, failure: EmbyViewFailure('未配置 API Key')),
        ],
      );
      final voice = _FakeVoice();
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel), voice: voice);
      final session = _FakeSession(_sampleSnap());
      addTearDown(() async { await voice.close(); await session.close(); await panel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_sub_entry_search')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('ev_tv_menu_sub_search')), findsOneWidget);
      expect(voice.startCalls, 1);
      expect(find.byKey(const Key('ev_tv_sub_src_err_openSubtitles')), findsOneWidget);

      // Voice recognizes text -> calls panel.search('绝命毒师').
      voice.emit(const VoiceSnapshot(phase: VoicePhase.completed, revision: 2, finalText: '绝命毒师'));
      await tester.pumpAndSettle();
      expect(panel.searchQueries, contains('绝命毒师'));

      // Source filter pills are D-pad focusable: Down from voice field -> Right -> OK filters candidates.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_sub_src_0');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // 迅雷 (0)
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_sub_src_1');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_sub_cand_cand_1')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // 全部
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_sub_cand_cand_1')), findsOneWidget);

      // Select candidate -> calls useCandidate & displays live NAS save status.
      await tester.tap(find.byKey(const Key('ev_tv_sub_cand_cand_1')));
      await tester.pumpAndSettle();
      expect(panel.usedCandidates.map((c) => c.id), ['cand_1']);

      panel.emit(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'sub_dl_1',
        tracks: [SubtitleTrackState(trackId: 'sub_dl_1', origin: SubtitleOrigin.online, active: true, save: SubtitleSaveState.saved, candidateId: 'cand_1')],
      ));
      await tester.pumpAndSettle();
      expect(find.text('已存 NAS'), findsOneWidget);

      // Back returns to subtitle main list (does NOT close menu).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_menu_subtitles')), findsOneWidget);
    });

    testWidgets('C3.5 online search falls back to screen keyboard cleanly when voice fails or is absent', (tester) async {
      _configureTv(tester);
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1));
      final voice = _FakeVoice(failStart: true);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel), voice: voice);
      final session = _FakeSession(_sampleSnap());
      addTearDown(() async { await voice.close(); await session.close(); await panel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_sub_entry_search')));
      await tester.pumpAndSettle();

      // Voice failed -> keyboard input is mounted and failure notice shown, never stuck.
      expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_voice_failure')), findsOneWidget);
    });

    testWidgets('style & offset subpage adjusts live position/size/offset and persists subtitleAutoMode in LocalPreferences', (tester) async {
      _configureTv(tester);
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1));
      final prefs = _FakePrefs(const LocalPreferences(subtitleAutoMode: SubtitleAutoMode.always));
      final accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel));
      final session = _FakeSession(_sampleSnap());
      addTearDown(() async { await session.close(); await panel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      final ctrl = tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller;
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_sub_entry_style')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_menu_sub_style')), findsOneWidget);
      // Step font size right -> 115%.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(ctrl.subtitleFontScale.value, closeTo(1.15, 0.01));

      // Move down to position & step right -> updates live subtitleBottomOverrideDu to 110.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(ctrl.subtitleBottomOverrideDu.value, 110.0);

      // Tap auto-subtitle preference -> updates LocalPreferences.subtitleAutoMode.
      await tester.tap(find.byKey(const Key('ev_tv_sub_pref_auto')));
      await tester.pumpAndSettle();
      expect(prefs.current.subtitleAutoMode, SubtitleAutoMode.foreignOnly);
      expect(prefs.updated.length, 1);
    });

    testWidgets('C3.6 AI subpage hides local ASR when supportsLocalAsr == false, translates EN track, shows progress, cancel & retrySave', (tester) async {
      _configureTv(tester);
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_en'));
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel, supportsLocalAsr: false));
      final session = _FakeSession(_sampleSnap(selectedSub: 'sub_en'));
      addTearDown(() async { await session.close(); await panel.close(); await prefs.close(); await accounts.close(); });

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_tv_player_btn_subs')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_sub_entry_ai')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_menu_sub_ai')), findsOneWidget);
      // Local ASR entry must NOT appear when supportsLocalAsr == false.
      expect(find.byKey(const Key('ev_tv_sub_ai_start_asr')), findsNothing);

      // Translate English track.
      await tester.tap(find.byKey(const Key('ev_tv_sub_ai_translate_sub_en')));
      await tester.pumpAndSettle();
      expect(panel.translatedIds, ['sub_en']);
      expect(panel.startAiCalls, 0);

      // Emit generating progress -> displays badge & cancel button.
      panel.emit(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'sub_ai',
        ai: AiRun(generation: 1, state: AiRunState.generating, startedAt: Duration.zero, coverageStart: Duration.zero, coverageEnd: Duration(minutes: 20)),
        tracks: [SubtitleTrackState(trackId: 'sub_ai', origin: SubtitleOrigin.ai, active: true, save: SubtitleSaveState.saving)],
      ));
      await tester.pumpAndSettle();
      expect(find.text('翻译中'), findsOneWidget);
      expect(find.text('保存中…'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_ai_cancel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_sub_ai_cancel')));
      await tester.pump();
      expect(panel.cancelAiCalls, 1);

      // Emit failed NAS save -> shows retry action & calls panel.retrySave('sub_ai').
      panel.emit(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'sub_ai',
        ai: AiRun(generation: 1, state: AiRunState.completed, startedAt: Duration.zero, coverageStart: Duration.zero, coverageEnd: Duration(minutes: 47)),
        tracks: [SubtitleTrackState(trackId: 'sub_ai', origin: SubtitleOrigin.ai, active: true, save: SubtitleSaveState.failed, failure: EmbyViewFailure('SMB 写入超时'))],
      ));
      await tester.pumpAndSettle();
      expect(find.text('已完成'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_sub_save_retry_sub_ai')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_sub_save_retry_sub_ai')));
      await tester.pump();
      expect(panel.retriedIds, ['sub_ai']);
    });
  });
}
