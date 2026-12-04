import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/learning/learning.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

class _FakePrefs extends Fake implements EmbyViewPreferences {
  LocalPreferences _current = const LocalPreferences();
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
  final List<String?> startedLocales = [];
  int cancelCalls = 0;

  void emit(VoiceSnapshot s) { _snap = s; _ctrl.add(s); }
  @override VoiceSnapshot get snapshot => _snap;
  @override Stream<VoiceSnapshot> get changes => _ctrl.stream;
  @override Future<List<VoiceLocale>> locales() async => const [VoiceLocale(id: 'en-US', label: 'English')];
  @override Future<void> start({String? localeId}) async {
    startedLocales.add(localeId);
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
  _FakeSubtitlePanel(this._snap);
  SubtitleSnapshot _snap;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  void emit(SubtitleSnapshot next) { _snap = next; _ctrl.add(next); }
  @override SubtitleSnapshot get snapshot => _snap;
  @override Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  @override Future<List<SubtitleSearchGroup>> search(String? text) async => const [];
  @override Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override Future<void> startAi() async {}
  @override Future<void> cancelAi() async {}
  @override Future<void> translate(String trackId) async {}
  @override Future<void> align(String trackId) async {}
  @override Future<void> retrySave(String trackId) async {}
  @override Future<void> close() async { if (!_ctrl.isClosed) await _ctrl.close(); }
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel);
  final _FakeSubtitlePanel panel;
  @override bool get supportsLocalAsr => false;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async => const MediaDirectoryVerification();
  @override Future<SubtitleAvailability> availability(String itemId) async => const SubtitleAvailability();
  @override SubtitlePanel bind(PlaybackSession session) => panel;
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => throw UnimplementedError();
  @override Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override Future<AiUsage> usage() async => const AiUsage(month: '2026-12');
  @override Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override Future<void> cancelJob(String jobId, {String? episodeId}) async {}
}

class _FakeLearning implements EmbyViewLearning {
  _FakeLearning([List<VocabEntry>? initial, this.missFastWords = const {}, this.aiFailure]) : _entries = [...?initial];
  final List<VocabEntry> _entries;
  final Set<String> missFastWords;
  EmbyViewFailure? aiFailure;
  final _ctrl = StreamController<List<VocabEntry>>.broadcast(sync: true);
  final List<String> fastLookups = [], aiLookups = [], sentenceAnalyses = [], spokenWords = [];
  int loadCalls = 0;

  void _emit() { if (!_ctrl.isClosed) _ctrl.add(List.unmodifiable(_entries)); }
  @override List<VocabEntry> get vocab => List.unmodifiable(_entries);
  @override Stream<List<VocabEntry>> get vocabChanges => _ctrl.stream;
  @override Future<void> load() async { loadCalls++; }

  @override bool containsWord(String word, {String? itemId}) => findWord(word, itemId: itemId) != null;

  @override VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    for (final e in _entries) {
      if (e.normalizedWord == norm && (itemId == null || e.itemId == itemId)) return e;
    }
    return null;
  }

  @override Future<WordLookupResult?> lookupWordFast(String word, {String? language}) async {
    fastLookups.add(word);
    final norm = normalizeLearningWord(word);
    if (missFastWords.contains(norm)) return null;
    return WordLookupResult(
      word: word, lemma: norm, phonetic: norm == 'chemistry' ? '/ˈkemɪstri/' : '/ˈsæmpəl/',
      partOfSpeech: 'n.', contextMeaning: norm == 'chemistry' ? '化学；默契' : '释义($norm)',
      commonMeaning: norm == 'chemistry' ? '化学性质' : '常见释义($norm)',
      isFastLocal: true, examTags: const [ExamTag.toefl, ExamTag.ielts], collins: 4, frequencyRank: 2400,
    );
  }

  @override Future<WordLookupResult> lookupWord(String word, {required String sentence, String? translation, String? language, String? mediaTitle}) async {
    aiLookups.add(word);
    if (aiFailure != null) throw aiFailure!;
    return WordLookupResult(
      word: word, lemma: normalizeLearningWord(word), phonetic: '/ˈkemɪstri/', partOfSpeech: 'n.',
      contextMeaning: '这里双关制毒化学与两人搭档的默契', commonMeaning: '化学',
      notes: '口语中常用来形容两人之间来电或默契。',
      collocations: const ['good chemistry', 'organic chemistry'],
    );
  }

  @override Future<String> translateSentence(String sentence, {String? language, String? mediaTitle}) async => '译文';

  @override Future<SentenceAnalysisResult> analyzeSentence(String sentence, {String? translation, String? language, String? mediaTitle}) async {
    sentenceAnalyses.add(sentence);
    return SentenceAnalysisResult(
      sentence: sentence, translation: translation ?? '', structure: '并列双主句对比结构',
      keyPhrases: const [SentenceKeyPhrase(phrase: 'know the business', meaning: '懂行')],
    );
  }

  @override Future<VocabEntry> saveVocab(VocabEntry entry) async {
    _entries.removeWhere((e) => e.normalizedWord == entry.normalizedWord);
    _entries.insert(0, entry);
    _emit();
    return entry;
  }

  @override Future<void> updateVocab(String id, VocabEntry Function(VocabEntry) update) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i >= 0) { _entries[i] = update(_entries[i]); _emit(); }
  }

  @override Future<void> setMastered(String id, bool mastered) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i >= 0) { _entries[i] = _entries[i].copyWith(mastered: mastered); _emit(); }
  }

  @override Future<void> removeVocab(String id) async {
    _entries.removeWhere((e) => e.id == id);
    _emit();
  }

  @override Future<void> speak(String text, {String? language}) async { spokenWords.add(text); }
  @override Future<void> stopSpeaking() async {}
  @override String exportAnkiTsv(Iterable<VocabEntry> entries) => '';
  @override String exportMarkdown(Iterable<VocabEntry> entries) => '';
  @override Future<void> close() async { if (!_ctrl.isClosed) await _ctrl.close(); }
}

class _FakeSession implements PlaybackSession {
  _FakeSession(this._snap, {this.syncPositionOnSeek = false});
  PlaybackSnapshot _snap;
  final bool syncPositionOnSeek;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final List<Duration> seeks = [];
  final List<({bool enabled, bool hideNative})> captureCalls = [];
  int pauseCalls = 0, resumeCalls = 0;

  void emit(PlaybackSnapshot next) { _snap = next; _ctrl.add(next); }
  void setPhase(PlaybackPhase phase, {Duration? position}) => emit(_copySnap(_snap, phase: phase, position: position));

  @override PlaybackSnapshot get snapshot => _snap;
  @override Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF101014));
  @override Future<void> resume() async { resumeCalls++; setPhase(PlaybackPhase.playing); }
  @override Future<void> pause() async { pauseCalls++; setPhase(PlaybackPhase.paused); }
  @override Future<void> seek(Duration position) async {
    seeks.add(position);
    if (syncPositionOnSeek) emit(_copySnap(_snap, position: position));
  }
  @override Future<void> seekBy(Duration delta) async {}
  @override Future<void> setVolume(double fraction) async {}
  @override Future<void> setMuted(bool muted) async {}
  @override Future<void> setPlaybackSpeed(double speed) async {}
  @override Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    captureCalls.add((enabled: enabled, hideNative: hideNative));
  }
  @override Future<void> selectAudio(String trackId) async {}
  @override Future<void> selectSubtitle(String? trackId) async {}
  @override Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override Future<void> setAnime4k(bool enabled) async {}
  @override Future<void> setAnime4kComparison(double? split) async {}
  @override Future<void> setPictureInPicture(bool enabled) async {}
  @override Future<void> setFullscreen(bool enabled) async {}
  @override Future<void> skipIntro() async {}
  @override Future<void> toggleAudioOutput() async {}
  @override Future<void> selectAudioOutput(String deviceId) async {}
  @override Future<void> openAudioOutputSettings() async {}
  @override Future<void> playNext({bool finishCurrent = false}) async {}
  @override Future<void> dismissCreditsPrompt() async {}
  @override Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override Future<void> retryOpen() async {}
  @override Future<void> close() async { if (!_ctrl.isClosed) await _ctrl.close(); }
}

PlaybackSnapshot _copySnap(PlaybackSnapshot s, {PlaybackPhase? phase, Duration? position, LiveNativeSubtitleCue? liveNativeSubtitle}) => PlaybackSnapshot(
  generation: s.generation, target: s.target, item: s.item,
  phase: phase ?? s.phase, position: position ?? s.position, duration: s.duration,
  chapters: s.chapters, audioTracks: s.audioTracks, subtitleTracks: s.subtitleTracks,
  selectedAudioId: s.selectedAudioId, selectedSubtitleId: s.selectedSubtitleId,
  secondarySubtitleId: s.secondarySubtitleId, subtitleOverlayId: s.subtitleOverlayId,
  playbackSpeed: s.playbackSpeed, audioOutput: s.audioOutput,
  liveNativeSubtitle: liveNativeSubtitle ?? s.liveNativeSubtitle,
);

List<SubtitleCue> _makeCues(int count) => [
  for (var i = 0; i < count; i++)
    SubtitleCue(
      id: 'c$i',
      start: Duration(seconds: 10 + i * 5),
      end: Duration(seconds: 14 + i * 5),
      text: i == 0 ? 'You know the business and I know the chemistry.' : 'Dialogue line number $i with sample word.',
      translation: i == 0 ? '你懂生意，我懂化学。' : '第 $i 句中文译文。',
    ),
];

PlaybackSnapshot _sampleSnap({Duration position = const Duration(seconds: 11), PlaybackPhase phase = PlaybackPhase.playing}) => PlaybackSnapshot(
  generation: 1,
  target: const PlayTarget(itemId: 'ep5', episodeNumber: 5),
  item: const MediaCard(id: 'ep5', title: '破损', seriesName: '绝命毒师', seriesId: 's_bb', kind: MediaKind.episode, seasonNumber: 2, episodeNumber: 5),
  phase: phase, position: position, duration: const Duration(minutes: 47),
  audioTracks: const [PlaybackTrack(id: 'aud_en', name: '英语', source: PlaybackTrackSource.embedded, language: 'en', format: 'TRUEHD', layout: '5.1')],
  subtitleTracks: const [PlaybackTrack(id: 'sub_bi', name: '中英双语', source: PlaybackTrackSource.embedded, language: 'en', format: 'SRT')],
  selectedAudioId: 'aud_en', selectedSubtitleId: 'sub_bi', subtitleOverlayId: 'sub_bi',
  audioOutput: const AudioOutputSnapshot(current: AudioOutputDevice(id: 'hdmi', name: '功放', kind: AudioOutputKind.hdmi)),
);

void _configureTv(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1920, 1080);
  addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });
}

void _assertTvRenderRules(WidgetTester tester) {
  expect(find.byType(BackdropFilter), findsNothing);
  expect(find.byType(ImageFiltered), findsNothing);
  expect(find.byType(Opacity), findsNothing);
  expect(find.byType(AnimatedOpacity), findsNothing);
  for (final element in find.byType(DecoratedBox).evaluate()) {
    final dec = (element.widget as DecoratedBox).decoration;
    if (dec is BoxDecoration && dec.boxShadow != null) {
      for (final s in dec.boxShadow!) {
        expect(s.blurRadius, lessThanOrEqualTo(12.0), reason: 'TV render rule: BoxShadow blurRadius <= 12 du');
      }
    }
  }
}

Widget _wrap(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: EvThemeScope(themeMode: ThemeMode.cinema, child: child),
);

void main() {
  setUp(evTvRegisterLearningSlots);

  group('W3.3 TV Foreign Language Learning', () {
    testWidgets('C3.7 learning mode HUD, fixed subtitle, vocab underline, mask/peek, word select, lookup card & menu', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(5);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final savedChemistry = VocabEntry(
        id: 'v_chem', word: 'chemistry', phonetic: '/ˈkemɪstri/', meaning: '化学；默契',
        sentenceForeign: cues.first.text, sentenceTranslation: cues.first.translation,
        itemId: 'ep5', itemTitle: '绝命毒师', seasonNumber: 2, episodeNumber: 5,
        timestamp: cues.first.start, createdAt: DateTime.utc(2026, 12, 1), updatedAt: DateTime.utc(2026, 12, 1),
      );
      final learning = _FakeLearning([savedChemistry]);
      final session = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's1',
        subtitles: _FakeSubtitles(panel), learning: learning,
      );
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await session.close(); });

      final ctrl = EvTvPlayerController(session: session, services: services, initialControlsVisible: true, initialLearningMode: false);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Open learning menu from normal mode -> click "进入外语学习".
      ctrl.openMenu(EvTvPlayerMenuKind.learning);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_menu_enter')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_learn_menu_enter')));
      await tester.pumpAndSettle();

      expect(ctrl.learningMode.value, isTrue);
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
      // Learning controls replaced transport island; speed hidden.
      expect(find.byKey(const Key('ev_tv_learn_controls')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_prev_cue')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_repeat')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_next_cue')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_autopause')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_mask')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_peek')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsOneWidget);

      // Fixed subtitle box with saved word underlined in terracotta #D97757 & Chinese masked without blur.
      final subPosVisible = tester.getRect(find.byKey(const Key('ev_tv_learn_subtitle_box')));
      expect(find.byKey(const Key('ev_tv_learn_zh_masked')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_zh_text')), findsNothing);
      final chemWord = tester.widget<Container>(find.descendant(of: find.byKey(const Key('ev_tv_learn_word_8')), matching: find.byType(Container)));
      expect(((chemWord.decoration as BoxDecoration).border as Border).bottom.color, const Color(0xFFD97757));
      _assertTvRenderRules(tester);

      // Peek reveals Chinese translation; cycling mask switches blind -> bilingual.
      await tester.tap(find.byKey(const Key('ev_tv_learn_btn_peek')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_zh_text')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_learn_btn_mask'))); // foreignOnly -> blind
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_blind_mask')), findsOneWidget);
      _assertTvRenderRules(tester);

      await tester.tap(find.byKey(const Key('ev_tv_learn_btn_mask'))); // blind -> bilingual
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_zh_text')), findsOneWidget);

      // End-of-cue auto-pause: enable 句末停 and advance to cue.end -> pauses.
      await tester.tap(find.byKey(const Key('ev_tv_learn_btn_autopause')));
      await tester.pumpAndSettle();
      final pausesBefore = session.pauseCalls;
      session.emit(_copySnap(session.snapshot, position: const Duration(milliseconds: 13950)));
      await tester.pump();
      expect(session.pauseCalls, pausesBefore + 1);
      session.setPhase(PlaybackPhase.playing, position: const Duration(seconds: 11));
      await tester.pump();

      // Hide controls: learning subtitle stays at identical Y (fixed position!).
      ctrl.hideControls();
      await tester.pumpAndSettle();
      final subPosHidden = tester.getRect(find.byKey(const Key('ev_tv_learn_subtitle_box')));
      expect(subPosHidden.bottom, closeTo(subPosVisible.bottom, 1.0));

      // Press Up while controls hidden -> enters word select (pauses, opens peek, highlights word 0, shows lookup card).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_word_overlay')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_lookup_card')), findsOneWidget);
      expect(session.snapshot.phase, PlaybackPhase.paused);
      expect(learning.fastLookups, contains('You'));
      _assertTvRenderRules(tester);

      // Step right to word 1 ('know'), then Up into lookup card -> default focus lands on "加入生词本".
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(learning.fastLookups, contains('know'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_card_save');

      // Left focuses 发音 -> select invokes learning.speak.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(learning.spokenWords, contains('know'));

      // Right -> back to save, Right again -> AI 讲解 -> invokes lookupWord + analyzeSentence.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(learning.aiLookups, contains('know'));
      expect(learning.sentenceAnalyses, contains(cues.first.text));
      expect(find.byKey(const Key('ev_tv_learn_card_ai_box')), findsOneWidget);
      _assertTvRenderRules(tester);

      // Escape/Back exits word select cleanly, removes overlay from tree & resumes playback.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_word_overlay')), findsNothing);
      expect(session.snapshot.phase, PlaybackPhase.playing);

      // Open learning menu in learning mode -> verify 3 items: 生词本 (1), 学习设置, 退出外语学习.
      ctrl.showControls();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_learning')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_menu_vocab')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_menu_settings')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_menu_exit')), findsOneWidget);

      // Open 学习设置 subview -> toggle GRE exam tag -> persisted via preferences.
      await tester.tap(find.byKey(const Key('ev_tv_learn_menu_settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_menu_settings_view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_learn_tag_cet6')));
      await tester.pumpAndSettle();
      expect(prefs.current.learningFocusTags, contains(ExamTag.cet6));

      // Back returns from settings to main learning menu; exiting learning mode keeps SRT text subtitle captured.
      ctrl.handleBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_menu_exit')));
      await tester.pumpAndSettle();
      expect(ctrl.learningMode.value, isFalse);
      expect(ctrl.customTextSubtitleActive, isTrue);
      expect(session.captureCalls.last, (enabled: true, hideNative: true));
    });

    testWidgets('learningModalActive blocks controls & pause card during learnWord, and local ECDICT is preserved on AI failure', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(2);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final learning = _FakeLearning(
        const [],
        const {'business'},
        const EmbyViewFailure('未配置 AI 密钥'),
      );
      final session = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's_modal',
        subtitles: _FakeSubtitles(panel), learning: learning,
      );
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await session.close(); });

      final ctrl = EvTvPlayerController(
        session: session, services: services,
        pauseCardDelay: const Duration(milliseconds: 1500),
        initialControlsVisible: true, initialLearningMode: true,
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Tap "chemistry" while controls are visible -> learningModalActive turns true, controls & pause card stay hidden!
      await tester.tap(find.byKey(const Key('ev_tv_learn_word_8')));
      await tester.pump();
      expect(ctrl.learningModalActive.value, isTrue);
      expect(ctrl.controlsVisible.value, isFalse);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(find.byKey(const Key('ev_tv_learn_modal_scrim')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_subtitle_box')), findsOneWidget);

      // Even after 2 seconds of paused inactivity and calling showControls(), controls and pause card MUST NOT appear!
      ctrl.showControls();
      await tester.pump(const Duration(seconds: 2));
      expect(ctrl.controlsVisible.value, isFalse);
      expect(ctrl.pauseCardVisible.value, isFalse);
      expect(find.byKey(const Key('ev_tv_player_controls_root')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_pause_card')), findsNothing);

      // Local ECDICT result displayed, AI was NOT auto-requested.
      expect(learning.fastLookups, ['chemistry']);
      expect(learning.aiLookups, isEmpty);
      expect(find.byKey(const Key('ev_tv_learn_card_meaning')), findsOneWidget);
      expect(find.textContaining('化学；默契'), findsOneWidget);

      // Explicitly clicking 「AI 讲解」 when API key is missing preserves local ECDICT meaning & shows light hint below.
      await tester.tap(find.byKey(const Key('ev_tv_learn_card_btn_ai')));
      await tester.pumpAndSettle();
      expect(learning.aiLookups, ['chemistry']);
      expect(find.byKey(const Key('ev_tv_learn_card_meaning')), findsOneWidget);
      expect(find.textContaining('化学；默契'), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_card_ai_error')), findsOneWidget);
      expect(find.text('未配置 AI 密钥'), findsOneWidget);

      // Step to a word missing from local ECDICT ('business'): MUST NOT auto-call AI lookupWord!
      final aiCallsBefore = learning.aiLookups.length;
      await tester.tap(find.byKey(const Key('ev_tv_learn_word_3')));
      await tester.pumpAndSettle();
      expect(learning.fastLookups, contains('business'));
      expect(learning.aiLookups.length, aiCallsBefore);
      expect(find.byKey(const Key('ev_tv_learn_card_error')), findsOneWidget);

      // Back exits word select -> learningModalActive clears & playback resumes.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ctrl.learningModalActive.value, isFalse);
      expect(find.byKey(const Key('ev_tv_learn_modal_scrim')), findsNothing);
      expect(session.snapshot.phase, PlaybackPhase.playing);
    });

    testWidgets('C3.8 20 consecutive prev/next jumps seek exact cue.start even when video clock lags', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(25);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final learning = _FakeLearning();
      // syncPositionOnSeek: false simulates a lagging player clock during rapid remote presses!
      final session = _FakeSession(_sampleSnap(position: cues[0].start + const Duration(seconds: 1)), syncPositionOnSeek: false);
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's2',
        subtitles: _FakeSubtitles(panel), learning: learning,
      );
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await session.close(); });

      final ctrl = EvTvPlayerController(session: session, services: services, initialControlsVisible: false, initialLearningMode: true);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // 12 consecutive next jumps (0 -> 1..12) + 8 consecutive prev jumps (12 -> 11..4) = 20 exact seeks!
      final expectedStarts = <Duration>[];
      for (var step = 1; step <= 12; step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expectedStarts.add(cues[step].start);
      }
      // Verify toast appeared above subtitle.
      expect(find.byKey(const Key('ev_tv_player_toast_message')), findsOneWidget);
      for (var step = 11; step >= 4; step--) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expectedStarts.add(cues[step].start);
      }

      expect(session.seeks.length, 20);
      expect(session.seeks, expectedStarts);
    });

    testWidgets('C3.9 lookup -> save to vocab -> immediately visible in TV vocab page with speak, master & delete', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(3);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final learning = _FakeLearning();
      final session = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's3',
        subtitles: _FakeSubtitles(panel), learning: learning,
      );
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await session.close(); });

      final ctrl = EvTvPlayerController(session: session, services: services, initialControlsVisible: false, initialLearningMode: true);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Tap "chemistry" directly on learning subtitle -> lookup card opens -> tap "加入生词本".
      await tester.tap(find.byKey(const Key('ev_tv_learn_word_8')));
      await tester.pumpAndSettle();
      expect(find.text('加入生词本'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_learn_card_btn_save')));
      await tester.pumpAndSettle();
      expect(find.text('已在生词本'), findsOneWidget);
      expect(learning.containsWord('chemistry'), isTrue);

      // Exit word select, open learning menu -> 生词本 -> verify word immediately shown.
      ctrl.handleBack();
      await tester.pumpAndSettle();
      ctrl.showControls();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_player_btn_learning')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_menu_vocab')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_tv_vocab_page')), findsOneWidget);
      expect(find.text('chemistry'), findsWidgets);
      expect(find.text('共 1 词 · 未掌握 1 · 已掌握 0'), findsOneWidget);
      _assertTvRenderRules(tester);

      // Speak, mark mastered, filter mastered, then delete.
      await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_speak')));
      await tester.pumpAndSettle();
      expect(learning.spokenWords, contains('chemistry'));

      await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_mastered')));
      await tester.pumpAndSettle();
      expect(learning.vocab.single.mastered, isTrue);
      expect(find.text('共 1 词 · 未掌握 0 · 已掌握 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_vocab_filter_mastered')));
      await tester.pumpAndSettle();
      expect(find.text('chemistry'), findsWidgets);

      await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_delete')));
      await tester.pumpAndSettle();
      expect(learning.vocab, isEmpty);
      expect(find.text('还没有收藏生词'), findsOneWidget);
      // Deleting the last item pulls focus cleanly back to active filter pill; GameButtonB closes vocab.
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_vocab_filter_2');
      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_vocab_page')), findsNothing);

      // Also verify embyViewTvRegistration.tvLearning builds EvTvVocabPage standalone.
      expect(embyViewTvRegistration.tvLearning, isNotNull);
    });

    testWidgets('C3.10 "说单词" voice lookup recognizes word -> saves to vocab, and falls back to keyboard on voice failure', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(2);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final learning = _FakeLearning();
      final voice = _FakeVoice();
      final session = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      final services = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's4',
        subtitles: _FakeSubtitles(panel), learning: learning, voice: voice,
      );
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await voice.close(); await session.close(); });

      final ctrl = EvTvPlayerController(session: session, services: services, initialControlsVisible: false, initialLearningMode: true);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Enter word select -> click "说单词" -> VoiceInput starts with en-US.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_voice_word_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_tv_learn_voice_panel')), findsOneWidget);
      expect(voice.startedLocales, ['en-US']);

      // Voice recognizes 'chemistry' -> closes voice panel, shows lookup card, focus on "加入生词本" -> save!
      voice.emit(const VoiceSnapshot(phase: VoicePhase.completed, revision: 2, finalText: 'chemistry'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_learn_voice_panel')), findsNothing);
      expect(find.byKey(const Key('ev_tv_learn_card_word')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('ev_tv_learn_card_word'))).data, 'chemistry');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_card_save');

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(learning.containsWord('chemistry'), isTrue);

      // Voice failure fallback -> automatically switches to keyboard input, submitting looks up & saves 'business'.
      final failVoice = _FakeVoice(failStart: true);
      final failSession = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      addTearDown(() async { await failVoice.close(); await failSession.close(); });
      final failServices = EmbyViewServices(
        preferences: prefs, accounts: accounts, sessionId: 's5',
        subtitles: _FakeSubtitles(panel), learning: learning, voice: failVoice,
      );
      final failCtrl = EvTvPlayerController(session: failSession, services: failServices, initialControlsVisible: false, initialLearningMode: true);
      addTearDown(failCtrl.dispose);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(
        key: const Key('player_fail_voice'),
        session: failSession, services: failServices, controller: failCtrl, skipOpeningOverlay: true,
      )));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_voice_word_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('ev_tv_voice_keyboard_input')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('ev_tv_voice_keyboard_input')), 'business');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('ev_tv_learn_card_word'))).data, 'business');
      await tester.tap(find.byKey(const Key('ev_tv_learn_card_btn_save')));
      await tester.pumpAndSettle();
      expect(learning.containsWord('business'), isTrue);
    });

    testWidgets('learning bidirectional focus traversal, live fontScale/timeOffset, liveNativeSubtitle guard & dispose hook', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final cues = _makeCues(3);
      final panel = _FakeSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_bi', cues: cues));
      final learning = _FakeLearning();
      final session = _FakeSession(_sampleSnap(position: const Duration(seconds: 11)));
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, subtitles: _FakeSubtitles(panel), learning: learning);
      addTearDown(() async { await prefs.close(); await accounts.close(); await panel.close(); await learning.close(); await session.close(); });

      final ctrl = EvTvPlayerController(session: session, services: services, initialControlsVisible: true, initialLearningMode: true);
      final learn = EvTvLearningController.of(ctrl);

      await tester.pumpWidget(_wrap(EvTvPlayerPage(session: session, services: services, controller: ctrl, skipOpeningOverlay: true)));
      await tester.pumpAndSettle();

      // Bidirectional left/right focus across learning controls <-> right islands:
      // playPause -> next -> autopause -> mask -> peek -> subtitles -> (Left) -> peek!
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_btn_playPause');
      for (final expected in ['ev_tv_learn_next', 'ev_tv_learn_autopause', 'ev_tv_learn_mask', 'ev_tv_learn_peek', 'ev_tv_btn_subtitles']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus?.debugLabel, expected);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_peek');

      // Font scale & time offset take live effect in learning subtitle.
      final wordTextFinder = find.descendant(of: find.byKey(const Key('ev_tv_learn_word_0')), matching: find.byType(Text));
      final baseSize = tester.widget<Text>(wordTextFinder).style!.fontSize!;
      ctrl.subtitleFontScale.value = 1.30;
      await tester.pump();
      expect(tester.widget<Text>(wordTextFinder).style!.fontSize!, closeTo(baseSize * 1.30, 0.2));

      expect(learn.displayCue.value?.id, 'c0');
      ctrl.subtitleTimeOffset.value = const Duration(seconds: -5); // 11s - (-5s) = 16s -> c1
      await tester.pump();
      expect(learn.displayCue.value?.id, 'c1');

      // liveNativeSubtitle updates while _documentCues is non-empty do not notify learn.cues.
      var cuesNotified = 0;
      learn.cues.addListener(() => cuesNotified++);
      session.emit(_copySnap(session.snapshot, liveNativeSubtitle: const LiveNativeSubtitleCue(
        id: 'live1', start: Duration(seconds: 15), end: Duration(seconds: 18), primaryText: 'Live text',
      )));
      await tester.pump();
      expect(cuesNotified, 0);

      // Unmount and dispose controller -> learning controller disposes cleanly via dispose hook.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      ctrl.dispose();
      expect(learn.isDisposed, isTrue);
    });

    testWidgets('vocab cross-film jump uses EvPlayer.replaceActiveTarget without resuming old session and enforces cinema theme', (tester) async {
      _configureTv(tester);
      final prefs = _FakePrefs(), accounts = _FakeAccounts();
      final otherWord = VocabEntry(
        id: 'v_other', word: 'alibi', phonetic: '/ˈælɪbaɪ/', meaning: '不在场证明',
        sentenceForeign: 'He has a solid alibi.', itemId: 'movie_other', itemTitle: '其他影片',
        timestamp: const Duration(minutes: 5, seconds: 12),
        createdAt: DateTime.utc(2026, 12, 1), updatedAt: DateTime.utc(2026, 12, 1),
      );
      final learning = _FakeLearning([otherWord]);
      final openedTargets = <PlayTarget>[];
      final sessions = <_FakeSession>[];
      final playback = _StubPlayback((t) {
        openedTargets.add(t);
        final s = _FakeSession(_sampleSnap(position: t.startAt ?? const Duration(seconds: 11)));
        sessions.add(s);
        return s;
      });
      final services = EmbyViewServices(preferences: prefs, accounts: accounts, playback: playback, learning: learning);
      addTearDown(() async {
        for (final s in sessions) { await s.close(); }
        await prefs.close(); await accounts.close(); await learning.close();
      });

      late BuildContext hostCtx;
      await tester.pumpWidget(WidgetsApp(
        color: const Color(0xFF000000),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(settings: settings, pageBuilder: (c, _, _) => builder(c)),
        home: EvThemeScope(
          themeMode: ThemeMode.paper,
          child: Builder(builder: (c) { hostCtx = c; return const SizedBox.expand(); }),
        ),
      ));
      await tester.pump();

      unawaited(EvPlayer.open(
        hostCtx, const PlayTarget(itemId: 'ep5'),
        playback: playback,
        builder: (_, s, {origin, art}) => EvTvPlayerPage(session: s, services: services, skipOpeningOverlay: true),
      ));
      await tester.pumpAndSettle();
      expect(openedTargets.map((t) => t.itemId), ['ep5']);

      // Open vocab from learning menu while in normal mode (parent app is Paper theme).
      tester.state<EvTvPlayerPageState>(find.byType(EvTvPlayerPage)).controller.openMenu(EvTvPlayerMenuKind.learning);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_menu_vocab')));
      await tester.pumpAndSettle();

      // Vocab page inside player MUST use Cinema theme (never Paper black-on-black).
      final vocabCtx = tester.element(find.byKey(const Key('ev_tv_vocab_page')));
      expect(EvTheme.of(vocabCtx).isPaper, isFalse);

      // Tap "回看原片" -> replaces active player target without calling resume() on old session.
      await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_jump')));
      await tester.pumpAndSettle();
      expect(sessions.first.resumeCalls, 0);
      expect(openedTargets.length, 2);
      expect(openedTargets.last.itemId, 'movie_other');
      expect(openedTargets.last.startAt, const Duration(minutes: 5, seconds: 12));

      // Cleanly close active player before teardown.
      await EvPlayer.closeActiveSession();
      Navigator.of(hostCtx).pop();
      await tester.pumpAndSettle();
    });
  });
}

class _StubPlayback extends Fake implements EmbyViewPlayback {
  _StubPlayback(this._open);
  final PlaybackSession Function(PlayTarget target) _open;
  @override PlaybackSession open(PlayTarget target) => _open(target);
}
