import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';

class _FakePlaybackSession implements PlaybackSession {
  @override Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}

  _FakePlaybackSession(this._snapshot);

  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final List<Duration> seeks = [];
  final List<double> speeds = [];
  final List<bool> suppressions = [];
  int pauseCount = 0;
  int resumeCount = 0;
  bool closed = false;
  Completer<void>? pauseGate;

  @override
  PlaybackSnapshot get snapshot => _snapshot;

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  void emit(PlaybackSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> pause() async {
    pauseCount++;
    await pauseGate?.future;
    emit(PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _snapshot.target,
      item: _snapshot.item,
      phase: PlaybackPhase.paused,
      position: _snapshot.position,
      duration: _snapshot.duration,
      subtitleTracks: _snapshot.subtitleTracks,
      selectedSubtitleId: _snapshot.selectedSubtitleId,
      playbackSpeed: _snapshot.playbackSpeed,
      nativeSubtitlesSuppressed: _snapshot.nativeSubtitlesSuppressed,
    ));
  }

  @override
  Future<void> resume() async {
    resumeCount++;
    emit(PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _snapshot.target,
      item: _snapshot.item,
      phase: PlaybackPhase.playing,
      position: _snapshot.position,
      duration: _snapshot.duration,
      subtitleTracks: _snapshot.subtitleTracks,
      selectedSubtitleId: _snapshot.selectedSubtitleId,
      playbackSpeed: _snapshot.playbackSpeed,
      nativeSubtitlesSuppressed: _snapshot.nativeSubtitlesSuppressed,
    ));
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    emit(PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _snapshot.target,
      item: _snapshot.item,
      phase: _snapshot.phase,
      position: position,
      duration: _snapshot.duration,
      subtitleTracks: _snapshot.subtitleTracks,
      selectedSubtitleId: _snapshot.selectedSubtitleId,
      playbackSpeed: _snapshot.playbackSpeed,
      nativeSubtitlesSuppressed: _snapshot.nativeSubtitlesSuppressed,
    ));
  }

  @override
  Future<void> seekBy(Duration delta) => seek(_snapshot.position + delta);

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    speeds.add(speed);
  }

  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}

  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {
    suppressions.add(suppressed);
  }

  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    suppressions.add(hideNative);
  }

  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setMuted(bool muted) async {}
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
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async => null;
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() async {
    closed = true;
    await _changes.close();
  }
}

class _NotebookPlayback implements EmbyViewPlayback {
  final targets = <PlayTarget>[];
  final sessions = <_FakePlaybackSession>[];

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}

  @override
  PlaybackSession open(PlayTarget target) {
    targets.add(target);
    final session = _FakePlaybackSession(PlaybackSnapshot(
      generation: 1, target: target, phase: PlaybackPhase.playing,
      position: target.startAt ?? const Duration(seconds: 11),
      duration: const Duration(minutes: 120),
      firstFrameLatency: const Duration(milliseconds: 20),
    ));
    sessions.add(session);
    return session;
  }
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snapshot);

  final SubtitleSnapshot _snapshot;
  final retries = <String>[];
  final _changes = StreamController<SubtitleSnapshot>.broadcast();

  @override
  SubtitleSnapshot get snapshot => _snapshot;

  @override
  Stream<SubtitleSnapshot> get changes => _changes.stream;

  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async => const [];
  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {}
  @override
  Future<void> startAi() async {}
  @override
  Future<void> cancelAi() async {}
  @override
  Future<void> translate(String trackId) async {}
  @override
  Future<void> align(String trackId) async {}
  @override
  Future<void> retrySave(String trackId) async { retries.add(trackId); }
  @override
  Future<void> close() async => _changes.close();
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel);
  final _FakeSubtitlePanel panel;

  @override
  SubtitlePanel bind(PlaybackSession session) => panel;

  @override
  Future<SubtitleAvailability> availability(String itemId) async =>
      const SubtitleAvailability();
  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) =>
      throw UnimplementedError();
  @override
  Future<String> queueSeason(SeasonQuote quote) => throw UnimplementedError();
  @override
  Future<AiUsage> usage() async => const AiUsage(month: '2026-11');
  @override
  Stream<List<SeasonJob>> get jobs => const Stream.empty();
  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async {}
  @override bool get supportsLocalAsr => true;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) async => const MediaDirectoryVerification();

}

class _FakeLearning implements EmbyViewLearning {
  final List<VocabEntry> _entries = [];
  final _changes = StreamController<List<VocabEntry>>.broadcast();
  final List<String> spoken = [];
  final List<String> lookedUpWords = [];
  final List<String> fastLookedUpWords = [];
  final List<String> translatedSentences = [];
  final List<String> analyzedSentences = [];
  bool enableFastLookupReturn = false;
  String? lookupLemma;
  bool failNextVocabWrite = false;
  /// When set, AI word lookups wait for it so tests can deliver results late.
  Completer<void>? lookupGate;
  /// When set, AI word lookups fail with it (e.g. AI not configured).
  EmbyViewFailure? aiFailure;
  /// Extra dictionary facts returned by the local lookup.
  List<ExamTag> localTags = const [ExamTag.gre, ExamTag.cet4, ExamTag.toefl];

  void _checkVocabWrite() {
    if (!failNextVocabWrite) return;
    failNextVocabWrite = false;
    throw const EmbyViewFailure('生词本写入失败，记录未更改，请重试。', retryable: true);
  }

  @override
  List<VocabEntry> get vocab => List.unmodifiable(_entries);

  @override
  Stream<List<VocabEntry>> get vocabChanges => _changes.stream;

  @override
  Future<void> load() async {}

  @override
  bool containsWord(String word, {String? itemId}) =>
      findWord(word, itemId: itemId) != null;

  @override
  VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    for (final e in _entries) {
      if (e.normalizedWord == norm && (itemId == null || e.itemId == itemId)) {
        return e;
      }
    }
    return null;
  }

  @override
  Future<WordLookupResult?> lookupWordFast(
    String word, {
    String? language,
  }) async {
    fastLookedUpWords.add(word);
    if (!enableFastLookupReturn) return null;
    return WordLookupResult(
      word: word,
      lemma: lookupLemma ?? word.toLowerCase(),
      phonetic: '/ˈdraʊzi/',
      partOfSpeech: 'adj.',
      contextMeaning: '昏昏欲睡的（本机词典）',
      commonMeaning: '',
      fromCache: true,
      isFastLocal: true,
      examTags: localTags,
      collins: 3,
      oxford3000: true,
      frequencyRank: 4200,
      forms: const [WordForm(label: '比较级', form: 'drowsier')],
    );
  }

  @override
  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  }) async {
    lookedUpWords.add(word);
    await lookupGate?.future;
    if (aiFailure case final failure?) throw failure;
    return WordLookupResult(
      word: word,
      lemma: lookupLemma ?? word.toLowerCase(),
      phonetic: '/fɪər/',
      partOfSpeech: 'n.',
      contextMeaning: '恐惧（测试释义）',
      commonMeaning: '害怕；担忧',
      notes: '经典台词用词',
      collocations: const ['in fear of 害怕'],
      synonyms: const ['dread'],
      antonyms: const ['courage'],
      examples: const [WordExample(en: 'Fear is the mind-killer.', zh: '恐惧是思维杀手。')],
    );
  }

  @override
  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  }) async {
    translatedSentences.add(sentence);
    return '我觉得你有点犯困了。';
  }

  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) async {
    analyzedSentences.add(sentence);
    return SentenceAnalysisResult(
      sentence: sentence,
      translation: translation ?? '测试译文',
      structure: '主系表隐喻句式',
      keyPhrases: const [
        SentenceKeyPhrase(phrase: 'mind-killer', meaning: '思维的杀手'),
      ],
      notes: '语调庄严克制',
    );
  }

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) async {
    _checkVocabWrite();
    _entries.removeWhere((e) => e.id == entry.id);
    _entries.insert(0, entry);
    _changes.add(vocab);
    return entry;
  }

  @override
  Future<void> updateVocab(String id, VocabEntry Function(VocabEntry) update) async {
    _checkVocabWrite();
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _entries[i] = update(_entries[i]);
    _changes.add(vocab);
  }

  @override
  Future<void> setMastered(String id, bool mastered) async {
    _checkVocabWrite();
    final i = _entries.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _entries[i] = _entries[i].copyWith(mastered: mastered);
      _changes.add(vocab);
    }
  }

  @override
  Future<void> removeVocab(String id) async {
    _checkVocabWrite();
    _entries.removeWhere((e) => e.id == id);
    _changes.add(vocab);
  }

  @override
  Future<void> speak(String text, {String? language}) async {
    spoken.add(text);
  }

  @override
  Future<void> stopSpeaking() async {}

  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) =>
      entries.map((e) => '${e.word}\t${e.meaning}').join('\n');

  @override
  String exportMarkdown(Iterable<VocabEntry> entries) =>
      '# Export\n${entries.map((e) => '- ${e.word}').join('\n')}';

  @override
  Future<void> close() async => _changes.close();
}

class _FakePrefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    serverName: 'Home Emby',
    current: AccountProfile(
      id: 'srv/u1',
      serverId: 'srv',
      displayName: 'Alice',
    ),
  );

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrap(Widget child, {ThemeMode mode = ThemeMode.cinema}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(
      themeMode: mode,
      child: Overlay(
        initialEntries: [
          OverlayEntry(builder: (_) => child),
        ],
      ),
    ),
  );
}

void main() {
  test('vocab write failures keep the same lookup, report failures and allow retry', () async {
    final session = _FakePlaybackSession(const PlaybackSnapshot(
      generation: 1, target: PlayTarget(itemId: 'film'), phase: PlaybackPhase.paused,
    ));
    final learning = _FakeLearning()
      ..failNextVocabWrite = true
      ..lookupLemma = 'get';
    final toasts = <String>[];
    final controller = LearningLogic(session: session, learning: learning);
    var lastNoticeRev = 0;
    controller.addListener(() {
      final st = controller.state;
      if (st.notice != null && st.noticeRevision != lastNoticeRev) {
        lastNoticeRev = st.noticeRevision;
        toasts.add(st.notice!);
      }
    });
    const cue = BilingualCue(id: 'c', start: Duration(seconds: 1), end: Duration(seconds: 2), foreignText: 'Getting');
    await controller.lookupWordInCue('Getting', cue);
    final result = controller.state.wordResult;
    expect(result, isNotNull);
    expect(controller.state.lookupError, isNull);
    expect(learning.vocab, isEmpty);
    expect(controller.isWordSaved('Getting', currentItemOnly: true), isFalse);
    expect(toasts.last, contains('写入失败'));

    learning.failNextVocabWrite = true;
    await controller.saveCurrentWord();
    expect(learning.vocab, isEmpty);
    expect(controller.state.wordResult, same(result));
    expect(toasts.last, contains('写入失败'));
    await controller.saveCurrentWord();
    expect(learning.vocab, hasLength(1));
    expect(controller.isWordSaved('Getting', currentItemOnly: true), isTrue);
    expect(toasts.last, contains('已加入'));
    learning.failNextVocabWrite = true;
    await controller.saveCurrentWord();
    expect(learning.vocab, hasLength(1));
    expect(controller.isWordSaved('Getting', currentItemOnly: true), isTrue);
    expect(toasts.last, contains('写入失败'));
    await controller.saveCurrentWord();
    expect(learning.vocab, isEmpty);
    expect(controller.isWordSaved('Getting', currentItemOnly: true), isFalse);

    learning.failNextVocabWrite = true;
    await controller.saveCueAsQuote(cue);
    expect(learning.vocab, isEmpty);
    expect(toasts.last, contains('写入失败'));
    await controller.saveCueAsQuote(cue);
    expect(learning.vocab.single.kind, VocabKind.quote);
    expect(toasts.last, contains('已收藏金句'));
    controller.dispose();
    await learning.close();
    await session.close();
  });

  testWidgets('EvPlayerPage learning mode: word click, lookup, save, speed, mask & loop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'dune-1'),
        item: MediaCard(
          id: 'dune-1',
          kind: MediaKind.movie,
          title: 'Dune',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: 11),
        duration: Duration(minutes: 120),
        firstFrameLatency: Duration(milliseconds: 120),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:2',
            name: 'English & Chinese',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
          ),
        ],
        selectedSubtitleId: '1:2',
      ),
    );
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: '1:2',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(seconds: 10),
            end: Duration(seconds: 14),
            text: 'Fear is the mind-killer.\n恐惧是思维的杀手。',
          ),
          SubtitleCue(
            id: 'c2',
            start: Duration(seconds: 20),
            end: Duration(seconds: 24),
            text: 'I must not fear.\n我绝不能恐惧。',
          ),
        ],
      ),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          preferences: () => const LocalPreferences(learningAutoSaveWord: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // English subtitles enter Learning Mode automatically on open.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_learning')), findsOneWidget);

    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
    expect(session.suppressions, contains(true));
    expect(find.text('恐惧是思维的杀手。'), findsOneWidget);

    // Tap the first word ("Fear") to trigger contextual AI lookup & pause playback.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();

    expect(session.pauseCount, greaterThanOrEqualTo(1));
    expect(learning.lookedUpWords, contains('Fear'));
    expect(find.byKey(const Key('ev_learning_floating_lookup')), findsOneWidget);
    expect(find.text('恐惧（测试释义）'), findsOneWidget);

    // Speak & save the word to vocab book.
    await tester.tap(find.byKey(const Key('ev_floating_speak_btn')));
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(learning.spoken, contains('Fear'));
    expect(learning.vocab, hasLength(1));

    // Switch floating card to 整句精讲.
    await tester.tap(find.byKey(const Key('ev_floating_sentence_tab')));
    await tester.pumpAndSettle();
    expect(find.text('主系表隐喻句式'), findsOneWidget);

    // Close lookup & test hotkeys: H (foreignOnly -> blind), R (loop); S no longer changes speed.
    await tester.tap(find.byKey(const Key('ev_floating_lookup_close')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_learn_osd_slow')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    expect(session.speeds, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    // Foreign-only mode hides Chinese cleanly without any persistent hint pill.
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsNothing);
    expect(find.byKey(const Key('ev_learning_translation_mask')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    // Blind mode hides both lines cleanly without any persistent pill.
    expect(find.byKey(const Key('ev_learning_cue_c1')), findsNothing);
    expect(find.byKey(const Key('ev_learning_blind_pill')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    // Advance playhead to end of cue c1 while playing -> should loop seek back to 10s.
    session.emit(PlaybackSnapshot(
      generation: 1,
      target: session.snapshot.target,
      item: session.snapshot.item,
      phase: PlaybackPhase.playing,
      position: const Duration(seconds: 13, milliseconds: 960),
      duration: session.snapshot.duration,
      subtitleTracks: session.snapshot.subtitleTracks,
      selectedSubtitleId: session.snapshot.selectedSubtitleId,
    ));
    await tester.pump();
    expect(session.seeks, contains(const Duration(seconds: 10)));

    // Open Learning side panel tab via learning menu popover (ev_player_learning -> ev_pop_learn_settings).
    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_player_popover_learn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_pop_learn_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_tab')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_chip_loop')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_chip_autopause')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_chip_hoverpause')), findsOneWidget);
    expect(find.byKey(const Key('ev_learn_chip_slow')), findsNothing);
    expect(find.byKey(const Key('ev_learn_dialogue_row_c1')), findsOneWidget);
  });

  testWidgets('EvPlayerPage learning mode recognizes PGS live OCR cue without error banner or auto-opening panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'hp-2'),
        item: MediaCard(
          id: 'hp-2',
          kind: MediaKind.movie,
          title: '哈利·波特与密室',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(minutes: 42, seconds: 29),
        duration: Duration(minutes: 161),
        firstFrameLatency: Duration(milliseconds: 100),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:3',
            name: 'English',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'pgssub',
          ),
        ],
        selectedSubtitleId: '1:3',
      ),
    );
    // PGS track supplies null text cues in SubtitleSnapshot.
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: '1:3',
        cues: null,
      ),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          preferences: () => const LocalPreferences(learningAutoSaveWord: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // English PGS track auto-enters Learning Mode: no error banner over video,
    // side panel stays closed.
    expect(find.byKey(const Key('ev_learning_no_text_prompt')), findsNothing);
    expect(find.byKey(const Key('ev_learning_tab')), findsNothing);

    // Native engine emits Vision-OCR'd PGS cue.
    session.emit(
      PlaybackSnapshot(
        generation: 1,
        target: session.snapshot.target,
        item: session.snapshot.item,
        phase: PlaybackPhase.playing,
        position: const Duration(minutes: 42, seconds: 29),
        duration: session.snapshot.duration,
        subtitleTracks: session.snapshot.subtitleTracks,
        selectedSubtitleId: session.snapshot.selectedSubtitleId,
        liveNativeSubtitle: const LiveNativeSubtitleCue(
          id: 'pgs_2548000_2552000',
          start: Duration(minutes: 42, seconds: 28),
          end: Duration(minutes: 42, seconds: 32),
          primaryText: "I think you're getting a bit drowsy.",
          isBitmap: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsOneWidget);
    expect(find.text('drowsy'), findsOneWidget);
    // Lookup card stays hidden until a word is clicked.
    expect(find.byKey(const Key('ev_learning_floating_lookup')), findsNothing);

    // Click "drowsy" -> compact floating lookup pops up while side panel stays closed.
    await tester.tap(find.text('drowsy'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_floating_lookup')), findsOneWidget);
    expect(find.byKey(const Key('ev_learning_tab')), findsNothing);
    expect(learning.lookedUpWords, contains('drowsy'));
  });

  testWidgets('fast local lookup, auto-save setting, gamepad word-focus, and PGS peek translation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'hp-2'),
        item: MediaCard(
          id: 'hp-2',
          kind: MediaKind.movie,
          title: '哈利·波特与密室',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(minutes: 42, seconds: 29),
        duration: Duration(minutes: 161),
        firstFrameLatency: Duration(milliseconds: 100),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:3',
            name: 'English',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'pgssub',
          ),
        ],
        selectedSubtitleId: '1:3',
        liveNativeSubtitle: LiveNativeSubtitleCue(
          id: 'pgs_2548000_2552000',
          start: Duration(minutes: 42, seconds: 28),
          end: Duration(minutes: 42, seconds: 32),
          primaryText: "You're getting.\n- A bit drowsy?",
          isBitmap: true,
        ),
      ),
    );
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(generation: 1, selectedTrackId: '1:3', cues: null),
    );
    final learning = _FakeLearning()..enableFastLookupReturn = true;

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          preferences: () => const LocalPreferences(
            learningAutoSaveWord: true,
          ),
          initialLearningEnabled: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    // Bilingual mode auto-translates single-language PGS English line!
    expect(learning.translatedSentences, isNotEmpty);
    expect(find.text('我觉得你有点犯困了。'), findsOneWidget);

    // Multi-line cue splits into 2 separate Wrap rows so punctuation aligns per line.
    final wraps = tester.widgetList<Wrap>(find.descendant(
      of: find.byKey(const Key('ev_learning_cue_pgs_2548000_2552000')),
      matching: find.byType(Wrap),
    ));
    expect(wraps.length, 2);

    // Word-focus shortcut (`W`) enters word-focus mode, arrowRight steps word, select confirms lookup!
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_word_focus_hint')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // Local dictionary shows at once and is auto-saved; AI supplements it
    // in the background without a button.
    expect(learning.fastLookedUpWords, contains('getting'));
    expect(find.text('昏昏欲睡的（本机词典）'), findsOneWidget);
    expect(find.byKey(const Key('ev_floating_ai_upgrade_btn')), findsNothing);
    expect(learning.vocab, hasLength(1));
    expect(learning.lookedUpWords, contains('getting'));
    expect(find.textContaining('恐惧（测试释义）'), findsOneWidget);
    expect(learning.vocab.single.contextMeaning, '恐惧（测试释义）');
    expect(learning.vocab.single.examples.single.zh, '恐惧是思维杀手。');
  });

  testWidgets('holding P (KeyRepeatEvent) and pressing P while unfocused are handled without unhandled fall-through', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'dune-1'),
        item: MediaCard(
          id: 'dune-1',
          kind: MediaKind.movie,
          title: 'Dune',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: 11),
        duration: Duration(minutes: 120),
        firstFrameLatency: Duration(milliseconds: 100),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:2',
            name: 'English & Chinese',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
          ),
        ],
        selectedSubtitleId: '1:2',
      ),
    );
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: '1:2',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(seconds: 10),
            end: Duration(seconds: 14),
            text: 'Fear is the mind-killer.\n恐惧是思维的杀手。',
          ),
        ],
      ),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          initialBarFocus: PlayerBarFocus.buttons,
          initialMoreExpanded: true,
          idleHideDelay: const Duration(days: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // English subtitles auto-enter learning mode; exit by hand (L) first.
    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();

    // Pressing P directly from normal playback enters foreign-only learning mode.
    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsOneWidget);
    expect(find.byKey(const Key('ev_learning_cue_c1')), findsOneWidget);
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsNothing);

    // Unfocus the player node (simulating hover/click elsewhere) and hold P to peek.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    final downHandled = await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
    final repeatHandled = await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(downHandled, isTrue);
    expect(repeatHandled, isTrue);
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsOneWidget);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsNothing);

    // Cycle back to bilingual (blind -> bilingual), then P enters foreign-only directly.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsNothing);
  });

  testWidgets('auto-save defaults on and Lock mode keeps video playing, blocks OSD/Space, and allows lookup/unlock/exit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Default preference auto-saves looked-up words.
    expect(const LocalPreferences().learningAutoSaveWord, isTrue);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'dune-1'),
        item: MediaCard(
          id: 'dune-1',
          kind: MediaKind.movie,
          title: 'Dune',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: 11),
        duration: Duration(minutes: 120),
        firstFrameLatency: Duration(milliseconds: 100),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:2',
            name: 'English & Chinese',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
            format: 'srt',
          ),
        ],
        selectedSubtitleId: '1:2',
      ),
    );
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: '1:2',
        cues: [
          SubtitleCue(
            id: 'c1',
            start: Duration(seconds: 10),
            end: Duration(seconds: 14),
            text: 'Fear is the mind-killer.\n恐惧是思维的杀手。',
          ),
        ],
      ),
    );
    final learning = _FakeLearning()..enableFastLookupReturn = true;
    var exited = false;

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          preferences: () => const LocalPreferences(),
          initialLearningEnabled: true,
          onClose: () => exited = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_lock_layer')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();

    // Locked via K after opening: only the prompt across the bottom shows, and
    // the subtitles clear it.
    expect(find.byKey(const Key('ev_lock_layer')), findsOneWidget);
    expect(find.byKey(const Key('ev_lock_unlock')), findsOneWidget);
    expect(find.byKey(const Key('ev_lock_exit_player')), findsNothing);
    expect(find.text('画面已锁定'), findsOneWidget);
    expect(find.textContaining('已锁定画面'), findsNothing);
    expect(
      tester.getRect(find.byKey(const Key('ev_learning_word_c1_0'))).bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(const Key('ev_lock_layer'))).top),
    );
    final subtitleTopWhilePrompted = tester.getRect(find.byKey(const Key('ev_learning_word_c1_0'))).top;

    // After 2.4s idle, the lock prompt hides completely (0.0); moving the pointer or
    // hovering its area wakes it back to 1.0, and idle hides it again.
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    AnimatedOpacity lockPromptOpacity() => tester.widget<AnimatedOpacity>(
      find.byKey(const Key('ev_lock_unlock_opacity')),
    );
    expect(lockPromptOpacity().opacity, closeTo(0.0, 0.01));
    expect(
      tester.getRect(find.byKey(const Key('ev_learning_word_c1_0'))).top,
      greaterThan(subtitleTopWhilePrompted),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(640, 450));
    await tester.pumpAndSettle();
    // Moving the pointer in the player wakes the lock prompt.
    await mouse.moveTo(const Offset(660, 450));
    await tester.pumpAndSettle();
    expect(lockPromptOpacity().opacity, closeTo(1.0, 0.05));

    // After pointer stops moving away from it, it hides again.
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    expect(lockPromptOpacity().opacity, closeTo(0.0, 0.01));

    // Moving over the unlock button wakes and keeps it visible.
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_lock_unlock'))));
    await tester.pumpAndSettle();
    expect(lockPromptOpacity().opacity, closeTo(1.0, 0.05));
    await tester.pump(const Duration(milliseconds: 3000));
    await tester.pumpAndSettle();
    expect(lockPromptOpacity().opacity, closeTo(1.0, 0.05));

    // Leaving it hides it again after delay.
    await mouse.moveTo(const Offset(640, 450));
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pumpAndSettle();
    expect(lockPromptOpacity().opacity, closeTo(0.0, 0.01));
    await mouse.removePointer();

    // Clicking a word in Lock mode looks it up & auto-saves WITHOUT pausing playback!
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 0);
    expect(find.byKey(const Key('ev_learning_floating_lookup')), findsOneWidget);
    expect(learning.vocab, hasLength(1));

    // Keyboard shortcuts (e.g. R loop cue, Space play/pause) STILL work while locked!
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    expect(session.speeds, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(session.pauseCount, 1);

    // Unlock via K key restores unlocked state & exposes independent lock icon button.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_lock_layer')), findsNothing);
    expect(find.byKey(const Key('ev_player_lock')), findsOneWidget);

    // Re-lock via independent lock icon button, then tap the unlock button, and back button to exit.
    await tester.tap(find.byKey(const Key('ev_player_lock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_lock_layer')), findsOneWidget);
    expect(find.text('解锁'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_lock_unlock')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_lock_layer')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_player_back')));
    await tester.pump();
    expect(exited, isTrue);
  });

  // Two-line Dune fixture shared by the persistent lookup tests below.
  _FakePlaybackSession lookupSession() => _FakePlaybackSession(
    const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'dune-1'),
      item: MediaCard(id: 'dune-1', kind: MediaKind.movie, title: 'Dune', art: CardArtwork()),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      duration: Duration(minutes: 120),
      firstFrameLatency: Duration(milliseconds: 20),
      subtitleTracks: [
        PlaybackTrack(id: '1:2', name: 'English & Chinese', language: 'eng', source: PlaybackTrackSource.embedded, format: 'srt'),
      ],
      selectedSubtitleId: '1:2',
    ),
  );
  _FakeSubtitlePanel lookupPanel() => _FakeSubtitlePanel(
    const SubtitleSnapshot(
      generation: 1,
      selectedTrackId: '1:2',
      cues: [
        SubtitleCue(id: 'c1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Fear is the mind-killer.\n恐惧是思维的杀手。'),
        SubtitleCue(id: 'c2', start: Duration(seconds: 20), end: Duration(seconds: 24), text: 'I must not fear.\n我绝不能恐惧。'),
      ],
    ),
  );
  void playAt(_FakePlaybackSession session, Duration position) {
    final s = session.snapshot;
    session.emit(PlaybackSnapshot(
      generation: s.generation, target: s.target, item: s.item, phase: PlaybackPhase.playing,
      position: position, duration: s.duration, subtitleTracks: s.subtitleTracks, selectedSubtitleId: s.selectedSubtitleId,
    ));
  }
  const lookupCard = Key('ev_learning_floating_lookup');
  Finder inCard(String text) => find.descendant(of: find.byKey(lookupCard), matching: find.text(text));

  testWidgets('lookup card stays open while playback continues; only ×, Esc or another word change it', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    final learning = _FakeLearning()..lookupGate = Completer<void>();
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: learning,
      preferences: () => const LocalPreferences(learningAutoSaveWord: false),
      initialLearningEnabled: true,
    )));
    await tester.pumpAndSettle();

    // Clicking "Fear" pauses and opens the card while the AI answer is pending.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 1);
    expect(session.snapshot.phase, PlaybackPhase.paused);
    expect(inCard('Fear'), findsOneWidget);
    expect(find.text('恐惧（测试释义）'), findsNothing);

    // Space resumes playback and leaves the card open.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(session.resumeCount, 1);
    expect(session.snapshot.phase, PlaybackPhase.playing);
    expect(find.byKey(lookupCard), findsOneWidget);

    // Playback reaches the next line; the card still explains the clicked word.
    playAt(session, const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_cue_c2')), findsOneWidget);
    expect(find.byKey(const Key('ev_learning_cue_c1')), findsNothing);
    expect(inCard('Fear'), findsOneWidget);

    // The late AI answer still fills the card for the original word.
    learning.lookupGate!.complete();
    await tester.pumpAndSettle();
    expect(inCard('恐惧（测试释义）'), findsOneWidget);
    expect(inCard('fear'), findsOneWidget);

    // 整句精讲 page belongs to the clicked sentence, not the one now playing.
    await tester.tap(find.byKey(const Key('ev_floating_sentence_tab')));
    await tester.pumpAndSettle();
    expect(learning.analyzedSentences, ['Fear is the mind-killer.']);
    expect(find.text('主系表隐喻句式'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space); // resume after the tab tap paused
    await tester.pumpAndSettle();
    expect(session.snapshot.phase, PlaybackPhase.playing);

    // With the card open, controls still auto-hide during playback.
    final osd = find.ancestor(of: find.byKey(const Key('ev_player_osd_backdrop')), matching: find.byType(IgnorePointer)).first;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(osd).ignoring, isTrue);
    expect(find.byKey(lookupCard), findsOneWidget);

    // Clicking the picture only toggles playback (first click reveals controls).
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(osd).ignoring, isFalse);
    final pausesBefore = session.pauseCount;
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle();
    expect(session.pauseCount, pausesBefore + 1);
    expect(session.snapshot.phase, PlaybackPhase.paused);
    expect(find.byKey(lookupCard), findsOneWidget);
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle();
    expect(session.snapshot.phase, PlaybackPhase.playing);
    expect(find.byKey(lookupCard), findsOneWidget);

    // Clicking another word swaps the card to that word.
    await tester.tap(find.byKey(const Key('ev_learning_word_c2_1')));
    await tester.pumpAndSettle();
    expect(learning.lookedUpWords, ['Fear', 'must']);
    expect(inCard('must'), findsOneWidget);
    expect(inCard('fear'), findsNothing);

    // Esc closes the card and resumes the pause the lookup caused.
    final resumesBefore = session.resumeCount;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(lookupCard), findsNothing);
    expect(session.resumeCount, resumesBefore + 1);

    // × closes it too.
    await tester.tap(find.byKey(const Key('ev_learning_word_c2_3')));
    await tester.pumpAndSettle();
    expect(find.byKey(lookupCard), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_floating_lookup_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(lookupCard), findsNothing);
  });

  testWidgets('Lock mode: clicking the picture leaves the lookup card open', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: _FakeLearning(),
      preferences: () => const LocalPreferences(learningAutoSaveWord: false),
      initialLearningEnabled: true,
      initialBarFocus: PlayerBarFocus.buttons,
      idleHideDelay: const Duration(days: 1),
      pauseDelay: const Duration(days: 1),
    )));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('ev_lock_layer')).evaluate().isEmpty) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('ev_lock_layer')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 0);
    expect(find.byKey(lookupCard), findsOneWidget);

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_lock_lookup_dismiss')), findsNothing);
    expect(find.byKey(lookupCard), findsOneWidget);
    expect(session.snapshot.phase, PlaybackPhase.playing);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(session.snapshot.phase, PlaybackPhase.paused);
    expect(find.byKey(lookupCard), findsOneWidget);
  });

  testWidgets('hover pause turns into a lookup pause; after resuming, hover pause resumes on leave', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: _FakeLearning(),
      preferences: () => const LocalPreferences(learningAutoSaveWord: false),
      initialLearningEnabled: true,
      initialBarFocus: PlayerBarFocus.buttons,
      idleHideDelay: const Duration(days: 1),
      pauseDelay: const Duration(days: 1),
    )));
    await tester.pumpAndSettle();

    final cue = find.byKey(const Key('ev_learning_cue_c1'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 20));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(cue));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 1);
    expect(session.snapshot.phase, PlaybackPhase.paused);

    // Clicking a word during the hover pause keeps the video paused on leave.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 1);
    expect(find.byKey(lookupCard), findsOneWidget);
    await mouse.moveTo(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(session.resumeCount, 0);
    expect(session.snapshot.phase, PlaybackPhase.paused);

    // User resumes with the card open; a fresh hover pause resumes on leave.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(session.resumeCount, 1);
    await mouse.moveTo(tester.getCenter(cue));
    await tester.pumpAndSettle();
    expect(session.pauseCount, 2);
    expect(session.snapshot.phase, PlaybackPhase.paused);
    await mouse.moveTo(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(session.resumeCount, 2);
    expect(session.snapshot.phase, PlaybackPhase.playing);
    expect(find.byKey(lookupCard), findsOneWidget);
  });

  Future<_FakePlaybackSession> pumpLookupPage(
    WidgetTester tester,
    _FakeLearning learning, {
    LocalPreferences prefs = const LocalPreferences(learningAutoSaveWord: false),
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final session = lookupSession();
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: learning,
      preferences: () => prefs,
      initialLearningEnabled: true,
    )));
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('local dictionary result shows at once; AI supplement appends when it arrives', (tester) async {
    final learning = _FakeLearning()
      ..enableFastLookupReturn = true
      ..localTags = const [ExamTag.cet4, ExamTag.toefl, ExamTag.gre]
      ..lookupGate = Completer<void>();
    await pumpLookupPage(tester, learning);

    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(inCard('昏昏欲睡的（本机词典）'), findsOneWidget);
    // Default focus lists: GRE, 托福, 雅思 — shown in that fixed order; 四级 hidden.
    expect(inCard('GRE'), findsOneWidget);
    expect(inCard('托福'), findsOneWidget);
    expect(inCard('四级'), findsNothing);
    expect(tester.getTopLeft(inCard('GRE')).dx, lessThan(tester.getTopLeft(inCard('托福')).dx));
    for (final text in ['柯林斯 ★★★', '牛津 3000', '常用', '第 4200 位', '词形  比较级 drowsier', 'AI 补充中…']) {
      expect(inCard(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('恐惧（测试释义）'), findsNothing);
    expect(find.byKey(const Key('ev_floating_ai_upgrade_btn')), findsNothing);
    expect(learning.lookedUpWords, ['Fear']);

    learning.lookupGate!.complete();
    await tester.pumpAndSettle();
    expect(inCard('AI 补充中…'), findsNothing);
    expect(inCard('昏昏欲睡的（本机词典）'), findsOneWidget);
    final card = find.byKey(lookupCard);
    expect(find.descendant(of: card, matching: find.textContaining('本句')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('in fear of 害怕')), findsOneWidget);
    expect(inCard('近义 dread    反义 courage'), findsOneWidget);
    expect(inCard('恐惧是思维杀手。'), findsOneWidget);
  });

  testWidgets('focus word lists from settings decide which exam tags show; facts always show', (tester) async {
    final learning = _FakeLearning()
      ..enableFastLookupReturn = true
      ..localTags = const [ExamTag.gre, ExamTag.cet4];
    await pumpLookupPage(tester, learning, prefs: const LocalPreferences(
      learningAutoSaveWord: false,
      learningFocusTags: {ExamTag.cet4},
    ));
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(inCard('四级'), findsOneWidget);
    expect(inCard('GRE'), findsNothing);
    expect(inCard('柯林斯 ★★★'), findsOneWidget);
    expect(inCard('牛津 3000'), findsOneWidget);
    expect(inCard('常用'), findsOneWidget);
  });

  testWidgets('AI not configured leaves the local result and one short note', (tester) async {
    final learning = _FakeLearning()
      ..enableFastLookupReturn = true
      ..aiFailure = const EmbyViewFailure('请填写 API 密钥', code: 'learning_ai_credentials');
    await pumpLookupPage(tester, learning);
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(inCard('昏昏欲睡的（本机词典）'), findsOneWidget);
    expect(inCard('AI 未配置，语境讲解不可用（设置 → AI 字幕）'), findsOneWidget);
    expect(find.byKey(const Key('ev_word_ai_details')), findsNothing);
  });

  testWidgets('auto-save stays silent, 移出生词本 button and 本片生词 remove take the word out', (tester) async {
    final learning = _FakeLearning()..enableFastLookupReturn = true;
    await pumpLookupPage(tester, learning, prefs: const LocalPreferences());
    Finder saveLabel(String text) => find.descendant(
      of: find.byKey(const Key('ev_floating_save_btn')), matching: find.text(text));

    // Auto-save saves silently without popping a toast; the AI supplement lands in the saved entry.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(learning.vocab, hasLength(1));
    expect(learning.vocab.single.examTags, isNotEmpty);
    expect(learning.vocab.single.collocations, ['in fear of 害怕']);
    expect(find.textContaining('已自动加入生词本'), findsNothing);
    expect(saveLabel('移出生词本'), findsOneWidget);

    // The card button removes, then saves, then removes again.
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(learning.vocab, isEmpty);
    expect(saveLabel('生词本'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(learning.vocab, hasLength(1));
    expect(saveLabel('移出生词本'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(learning.vocab, isEmpty);

    // 本片生词 rows have their own remove button.
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    final id = learning.vocab.single.id;
    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_pop_learn_settings')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('ev_embedded_save_btn')), matching: find.text('移出生词本')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_learn_subtab_vocab')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('ev_learn_vocab_row_$id')), findsOneWidget);
    await tester.tap(find.byKey(Key('ev_learn_vocab_remove_$id')));
    await tester.pumpAndSettle();
    expect(learning.vocab, isEmpty);
    expect(find.byKey(Key('ev_learn_vocab_row_$id')), findsNothing);
  });

  testWidgets('notebook: 补全讲解 fills local facts now and AI later; tag filter and frequency sort', (tester) async {
    tester.view.physicalSize = const Size(700, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final learning = _FakeLearning()
      ..enableFastLookupReturn = true
      ..lookupGate = Completer<void>();
    VocabEntry word(String id, String w, int day, {List<ExamTag> tags = const [], int? rank, bool ai = false}) => VocabEntry(
      id: id, word: w, meaning: '$w 释义', sentenceForeign: '$w here.', itemId: 'dune-1', itemTitle: '沙丘',
      timestamp: Duration(seconds: day), createdAt: DateTime.utc(2026, 11, day), updatedAt: DateTime.utc(2026, 11, day),
      examTags: tags, frequencyRank: rank, collins: tags.isEmpty ? 0 : 1,
      contextMeaning: ai ? '$w 本句' : '', examples: ai ? [WordExample(en: '$w example.', zh: '$w 例句')] : const [],
    );
    await learning.saveVocab(word('c', 'take', 1, tags: const [ExamTag.ielts], rank: 63, ai: true));
    await learning.saveVocab(word('b', 'abate', 2, tags: const [ExamTag.gre], rank: 13243, ai: true));
    await learning.saveVocab(word('a', 'drowsy', 3));

    await tester.pumpWidget(_wrap(EvVocabPage(
      learning: learning,
      preferences: () => const LocalPreferences(),
    )));
    await tester.pumpAndSettle();
    double y(String id) => tester.getTopLeft(find.byKey(Key('ev_vocab_card_$id'))).dy;
    Finder inVocabCard(String id, String text) =>
        find.descendant(of: find.byKey(Key('ev_vocab_card_$id')), matching: find.text(text));

    // Newest first by default; frequency sort puts common words first, unknown last.
    expect(y('a'), lessThan(y('b')));
    expect(y('b'), lessThan(y('c')));
    await tester.tap(find.byKey(const Key('ev_vocab_sort_frequency')));
    await tester.pumpAndSettle();
    expect(y('c'), lessThan(y('b')));
    expect(y('b'), lessThan(y('a')));

    // Tag filter offers only focus lists that have words.
    expect(find.byKey(const Key('ev_vocab_tag_gre')), findsOneWidget);
    expect(find.byKey(const Key('ev_vocab_tag_ielts')), findsOneWidget);
    expect(find.byKey(const Key('ev_vocab_tag_cet4')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_vocab_tag_gre')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_card_b')), findsOneWidget);
    expect(find.byKey(const Key('ev_vocab_card_a')), findsNothing);
    expect(find.byKey(const Key('ev_vocab_card_c')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_vocab_tag_all')));
    await tester.pumpAndSettle();

    // Only the old record offers 补全讲解.
    expect(find.byKey(const Key('ev_vocab_complete_b')), findsNothing);
    expect(find.byKey(const Key('ev_vocab_complete_c')), findsNothing);
    await tester.tap(find.byKey(const Key('ev_vocab_complete_a')));
    await tester.pumpAndSettle();
    final a = learning.vocab.firstWhere((e) => e.id == 'a');
    expect(a.frequencyRank, 4200);
    expect(a.hasAiDetails, isFalse);
    expect(inVocabCard('a', 'GRE'), findsOneWidget);
    expect(inVocabCard('a', '四级'), findsNothing);
    expect(inVocabCard('a', '常用'), findsOneWidget);
    expect(inVocabCard('a', '补全中…'), findsOneWidget);

    learning.lookupGate!.complete();
    await tester.pumpAndSettle();
    final done = learning.vocab.firstWhere((e) => e.id == 'a');
    expect(done.contextMeaning, '恐惧（测试释义）');
    expect(done.examples.single.zh, '恐惧是思维杀手。');
    expect(find.byKey(const Key('ev_vocab_complete_a')), findsNothing);
    expect(inVocabCard('a', '恐惧是思维杀手。'), findsNothing);
    await tester.tap(find.byKey(const Key('ev_vocab_expand_a')));
    await tester.pumpAndSettle();
    expect(inVocabCard('a', '恐惧是思维杀手。'), findsOneWidget);
    expect(inVocabCard('a', '词形  比较级 drowsier'), findsOneWidget);
  });

  testWidgets('settings offer 重点词表 multi-select and no 极速点词 toggle', (tester) async {
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    var prefs = const LocalPreferences();
    await tester.pumpWidget(_wrap(StatefulBuilder(builder: (context, setState) => SingleChildScrollView(
      child: EvSubtitlesSettingsPane(
        prefs: prefs,
        onUpdatePrefs: (next) => setState(() => prefs = next),
        onAuthorizeFolder: (_) async {},
        onRecheckFolder: () async {},
      ),
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_toggle_learning_fast_lookup')), findsNothing);
    final xs = [for (final tag in ExamTag.values) tester.getTopLeft(find.byKey(Key('ev_learning_focus_${tag.name}'))).dx];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(ExamTag.values.map((t) => t.label), ['GRE', '托福', '雅思', '六级', '四级', '考研', '高考', '中考']);
    await tester.tap(find.byKey(const Key('ev_learning_focus_cet6')));
    await tester.pumpAndSettle();
    expect(prefs.learningFocusTags, {ExamTag.gre, ExamTag.toefl, ExamTag.ielts, ExamTag.cet6});
    await tester.tap(find.byKey(const Key('ev_learning_focus_gre')));
    await tester.pumpAndSettle();
    expect(prefs.learningFocusTags, {ExamTag.toefl, ExamTag.ielts, ExamTag.cet6});
  });

  testWidgets('EvVocabPage filters, jumps to timestamp, and exports Anki/Markdown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final learning = _FakeLearning();
    final now = DateTime.utc(2026, 11, 28, 12, 0);
    await learning.saveVocab(
      VocabEntry(
        id: 'v1',
        word: 'litany',
        phonetic: '/ˈlɪtəni/',
        partOfSpeech: 'n.',
        meaning: '祷文',
        sentenceForeign: 'The Litany Against Fear.',
        sentenceTranslation: '反恐惧祷文。',
        itemId: 'dune-1',
        itemTitle: '沙丘',
        timestamp: const Duration(minutes: 12, seconds: 34),
        createdAt: now,
        updatedAt: now,
      ),
    );

    VocabEntry? jumped;
    String? exportedName;
    String? exportedContent;

    await tester.pumpWidget(
      _wrap(
        EvVocabPage(
          learning: learning,
          onJumpToClip: (e) => jumped = e,
          onExportFile: ({required suggestedName, required content}) async {
            exportedName = suggestedName;
            exportedContent = content;
            return '/tmp/$suggestedName';
          },
        ),
        mode: ThemeMode.paper,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('生词本'), findsOneWidget);
    expect(find.text('litany'), findsOneWidget);

    // Jump back to exact clip timestamp.
    await tester.tap(find.byKey(const Key('ev_vocab_jump_v1')));
    await tester.pump();
    expect(jumped?.itemId, 'dune-1');
    expect(jumped?.timestamp, const Duration(minutes: 12, seconds: 34));

    // Toggle mastery & filter.
    learning.failNextVocabWrite = true;
    await tester.tap(find.byKey(const Key('ev_vocab_master_v1')));
    await tester.pumpAndSettle();
    expect(learning.vocab.single.mastered, isFalse);
    expect(find.textContaining('生词本写入失败'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('ev_vocab_master_v1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_vocab_filter_review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_card_v1')), findsNothing);

    await tester.tap(find.byKey(const Key('ev_vocab_filter_mastered')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_card_v1')), findsOneWidget);

    // Export Anki TSV.
    await tester.tap(find.byKey(const Key('ev_vocab_export_anki')));
    await tester.pumpAndSettle();
    expect(exportedName, 'embyview-vocab.tsv');
    expect(exportedContent, contains('litany\t祷文'));

    // Inline two-step delete confirmation: cancel first, then retry after write failure.
    await tester.tap(find.byKey(const Key('ev_vocab_delete_v1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_confirm_v1')), findsOneWidget);
    expect(learning.vocab, hasLength(1));
    await tester.tap(find.byKey(const Key('ev_vocab_delete_cancel_v1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_confirm_v1')), findsNothing);
    expect(learning.vocab, hasLength(1));

    learning.failNextVocabWrite = true;
    await tester.tap(find.byKey(const Key('ev_vocab_delete_v1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_vocab_delete_confirm_v1')));
    await tester.pumpAndSettle();
    expect(learning.vocab, hasLength(1));
    expect(find.textContaining('生词本写入失败'), findsOneWidget);
    expect(find.byKey(const Key('ev_vocab_confirm_v1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('ev_vocab_delete_confirm_v1')));
    await tester.pumpAndSettle();
    expect(learning.vocab, isEmpty);
  });

  testWidgets('EvAvatarMenu renders 生词本 entry when callback provided', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      _wrap(
        EvAvatarMenu(
          services: EmbyViewServices(
            preferences: _FakePrefs(),
            accounts: _FakeAccounts(),
          ),
          onOpenVocab: () => opened = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_avatar_menu_vocab')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_avatar_menu_vocab')));
    await tester.pump();
    expect(opened, isTrue);
  });
  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('player notebook preserves transport at 900x600 ($mode)', (tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final session = _FakePlaybackSession(const PlaybackSnapshot(
        generation: 1, target: PlayTarget(itemId: 'dune'),
        phase: PlaybackPhase.playing, position: Duration(seconds: 11),
        duration: Duration(minutes: 120), firstFrameLatency: Duration(milliseconds: 20),
      ));
      final learning = _FakeLearning();
      var closed = false;
      await tester.pumpWidget(_wrap(EvPlayerPage(
        session: session, learning: learning, initialPanelOpen: true,
        initialPanelTab: 'learn', initialLearningEnabled: true,
        onClose: () => closed = true,
      ), mode: mode));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_learn_subtab_vocab')));
      await tester.pumpAndSettle();
      final open = find.byKey(const Key('ev_learn_view_all_vocab'));
      expect(open, findsOneWidget); // reachable even when this film has no vocabulary
      await tester.tap(open);
      await tester.tap(open, warnIfMissed: false); // re-entry before rebuild
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_vocab_page')), findsOneWidget);
      expect(session.pauseCount, 1);
      expect(session.snapshot.phase, PlaybackPhase.paused);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(session.resumeCount, 0);
      await tester.tap(find.byKey(const Key('ev_player_vocab_back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_vocab_page')), findsNothing);
      expect(find.byKey(const Key('ev_learn_view_all_vocab')), findsOneWidget);
      expect(session.resumeCount, 1);
      expect(session.seeks, isEmpty);
      expect(session.snapshot.position, const Duration(seconds: 11));

      // A previously paused movie must not resume upon Escape.
      await session.pause();
      await tester.pumpAndSettle();
      final openGesture = find.descendant(of: open, matching: find.byType(GestureDetector));
      Focus.of(tester.element(openGesture)).requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_vocab_page')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(session.resumeCount, 1);
      expect(session.snapshot.phase, PlaybackPhase.paused);

      // Selecting a clip intentionally seeks and plays it instead.
      final now = DateTime.utc(2026, 11, 28);
      await learning.saveVocab(VocabEntry(
        id: 'same', word: 'litany', meaning: '祷文', sentenceForeign: 'The litany.', itemId: 'dune', itemTitle: '沙丘',
        timestamp: const Duration(seconds: 90), createdAt: now, updatedAt: now,
      ));
      await tester.pumpAndSettle();
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_vocab_jump_same')));
      await tester.pumpAndSettle();
      expect(session.seeks, [const Duration(seconds: 90)]);
      expect(session.resumeCount, 2);
      expect(session.snapshot.phase, PlaybackPhase.playing);

      // Closing the player is not a normal notebook return.
      await tester.tap(open);
      await tester.pumpAndSettle();
      EvPlayer.activePlayerActions!.closePlayer!();
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(session.resumeCount, 2);
    });
  }

  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('word lookup text obeys font floor in a narrow window ($mode)', (tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final session = _FakePlaybackSession(const PlaybackSnapshot(
        generation: 1, target: PlayTarget(itemId: 'dune'),
        phase: PlaybackPhase.playing, position: Duration(seconds: 11),
        firstFrameLatency: Duration(milliseconds: 20),
        duration: Duration(minutes: 120),
        subtitleTracks: [PlaybackTrack(id: 'track', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded, format: 'srt')],
        selectedSubtitleId: 'track',
      ));
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(
        generation: 1, selectedTrackId: 'track', cues: [SubtitleCue(
          id: 'c1', start: Duration(seconds: 10), end: Duration(seconds: 15), text: 'Fear is the mind-killer.',
        )],
      ));
      final learning = _FakeLearning()..enableFastLookupReturn = true;
      await tester.pumpWidget(_wrap(EvPlayerPage(
        session: session, learning: learning, subtitles: _FakeSubtitles(panel),
        preferences: () => const LocalPreferences(learningAutoSaveWord: false),
        initialLearningEnabled: true,
      ), mode: mode));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
      await tester.pumpAndSettle();
      final minFont = EvScale.fromSize(const Size(900, 600)).minFontSize;
      for (final text in ['昏昏欲睡的（本机词典）', 'GRE', '常用', '第 4200 位', '词形  比较级 drowsier', '经典台词用词']) {
        expect(tester.widget<Text>(find.text(text)).style?.fontSize, greaterThanOrEqualTo(minFont));
      }
      await tester.tap(find.byKey(const Key('ev_player_learning')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_pop_learn_settings')));
      await tester.pumpAndSettle();
      for (final text in ['昏昏欲睡的（本机词典）', 'GRE', '第 4200 位', '经典台词用词']) {
        expect(tester.widget<Text>(find.text(text)).style?.fontSize, greaterThanOrEqualTo(minFont));
      }
    });
  }

  for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('subtitle save failure and retry stay legible at 900x600 ($mode)', (tester) async {
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final session = _FakePlaybackSession(const PlaybackSnapshot(
        generation: 1, target: PlayTarget(itemId: 'dune'), phase: PlaybackPhase.playing,
        firstFrameLatency: Duration(milliseconds: 20),
        subtitleTracks: [PlaybackTrack(id: 'track', name: 'English', source: PlaybackTrackSource.online, format: 'srt')],
        selectedSubtitleId: 'track',
      ));
      final panel = _FakeSubtitlePanel(const SubtitleSnapshot(generation: 1, tracks: [
        SubtitleTrackState(trackId: 'track', origin: SubtitleOrigin.online, save: SubtitleSaveState.failed, index: SubtitleIndexState.unrecognized),
      ]));
      await tester.pumpWidget(_wrap(EvPlayerPage(
        session: session, subtitles: _FakeSubtitles(panel), initialPanelOpen: true,
      ), mode: mode));
      await tester.pumpAndSettle();
      final minFont = EvScale.fromSize(const Size(900, 600)).minFontSize;
      final meta = tester.widget<Text>(find.textContaining('保存失败'));
      expect(meta.style?.fontSize, greaterThanOrEqualTo(minFont));
      expect(meta.maxLines, isNull);
      expect(tester.widget<Text>(find.text('重试')).style?.fontSize, greaterThanOrEqualTo(minFont));
      await tester.tap(find.byKey(const Key('ev_sub_retry_track')));
      await tester.pumpAndSettle();
      expect(panel.retries, ['track']);
    });
  }

  testWidgets('notebook waits for pause before returning and ignores completion after player close', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final session = _FakePlaybackSession(const PlaybackSnapshot(
      generation: 1, target: PlayTarget(itemId: 'dune'),
      phase: PlaybackPhase.playing, firstFrameLatency: Duration(milliseconds: 20),
    ))..pauseGate = Completer<void>();
    var closed = false;
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session, learning: _FakeLearning(), initialPanelOpen: true,
      initialPanelTab: 'learn', initialLearningEnabled: true, onClose: () => closed = true,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_subtab_vocab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_view_all_vocab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_player_vocab_back')));
    await tester.pump();
    expect(session.resumeCount, 0);
    session.pauseGate!.complete();
    await tester.pumpAndSettle();
    expect(session.resumeCount, 1);

    session.pauseGate = Completer<void>();
    await tester.tap(find.byKey(const Key('ev_learn_view_all_vocab')));
    await tester.pumpAndSettle();
    EvPlayer.activePlayerActions!.closePlayer!();
    session.pauseGate!.complete();
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(session.resumeCount, 1);
  });

  testWidgets('notebook clip in another film replaces the player after close', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final playback = _NotebookPlayback();
    final learning = _FakeLearning();
    final now = DateTime.utc(2026, 11, 28);
    await learning.saveVocab(VocabEntry(
      id: 'different', word: 'wand', meaning: '魔杖', sentenceForeign: 'A wand.', itemId: 'hp', itemTitle: '哈利波特',
      timestamp: const Duration(seconds: 99), createdAt: now, updatedAt: now,
    ));
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_wrap(Navigator(
      key: nav,
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        pageBuilder: (context, _, _) => GestureDetector(
          key: const Key('open_notebook_test_player'), behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(EvPlayer.open(context, const PlayTarget(itemId: 'dune'),
            playback: playback,
            builder: (_, session, {origin, art}) => EvPlayerPage(
              session: session, learning: learning, initialPanelOpen: true,
              initialPanelTab: 'learn', initialLearningEnabled: true,
            ),
          )),
          child: const SizedBox.expand(),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open_notebook_test_player')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_subtab_vocab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_view_all_vocab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_vocab_jump_different')));
    await tester.pumpAndSettle();
    expect(playback.targets.map((target) => target.itemId), ['dune', 'hp']);
    expect(playback.targets.last.startAt, const Duration(seconds: 99));
    expect(playback.sessions.first.closed, isTrue);
    expect(playback.sessions.first.resumeCount, 0);
    expect(find.byKey(const Key('ev_vocab_page')), findsNothing);
    expect(find.byKey(const Key('ev_player_page')), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(playback.sessions.last.closed, isTrue);
    expect(EvPlayer.isOpening, isFalse);
  });

  testWidgets('generation change invalidates notebook return without resuming stale playback', (tester) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final session = _FakePlaybackSession(const PlaybackSnapshot(
      generation: 1, target: PlayTarget(itemId: 'dune'),
      phase: PlaybackPhase.playing, firstFrameLatency: Duration(milliseconds: 20),
    ));
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session, learning: _FakeLearning(), initialPanelOpen: true,
      initialPanelTab: 'learn', initialLearningEnabled: true,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_subtab_vocab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_learn_view_all_vocab')));
    await tester.pumpAndSettle();
    session.emit(const PlaybackSnapshot(
      generation: 2, target: PlayTarget(itemId: 'different'),
      phase: PlaybackPhase.paused, position: Duration(seconds: 66),
      firstFrameLatency: Duration(milliseconds: 20),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_vocab_page')), findsNothing);
    expect(session.resumeCount, 0);
    expect(session.snapshot.position, const Duration(seconds: 66));
  });

  testWidgets('pressing P without any subtitle track or cues shows toast instead of entering empty foreign-only mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'no-sub-film'),
        item: MediaCard(
          id: 'no-sub-film',
          kind: MediaKind.movie,
          title: 'Silent Film',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: 15),
        duration: Duration(minutes: 90),
        firstFrameLatency: Duration(milliseconds: 80),
        subtitleTracks: [],
        selectedSubtitleId: null,
      ),
    );
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(generation: 1, selectedTrackId: null, cues: null),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          initialBarFocus: PlayerBarFocus.buttons,
          initialMoreExpanded: true,
          idleHideDelay: const Duration(days: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Normal mode with no subtitles: pressing P shows toast and stays out of learning mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(find.text('当前没有可用字幕，无法切换仅外语'), findsOneWidget);
    expect(find.byKey(const Key('ev_learning_subtitle_overlay')), findsNothing);
    expect(find.byKey(const Key('ev_player_learning_bar')), findsNothing);
    expect(session.suppressions, isEmpty);

    // Even if learning mode is explicitly turned on in bilingual mode with no subtitles,
    // pressing P still shows toast and does not silently enter foreign-only mode.
    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    expect(session.suppressions, [false]);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pump();
    expect(find.text('当前没有可用字幕，无法切换仅外语'), findsOneWidget);
    expect(session.suppressions, [false]);
  });

  testWidgets('pressing P during embedded subtitle gap immediately suppresses native subtitles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = _FakePlaybackSession(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'embedded-gap'),
        item: MediaCard(
          id: 'embedded-gap',
          kind: MediaKind.movie,
          title: 'Embedded Movie',
          art: CardArtwork(),
        ),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: 5),
        duration: Duration(minutes: 120),
        firstFrameLatency: Duration(milliseconds: 80),
        subtitleTracks: [
          PlaybackTrack(
            id: '1:3',
            name: '简体 & English',
            language: 'chi',
            source: PlaybackTrackSource.embedded,
            format: 'ass',
          ),
        ],
        selectedSubtitleId: '1:3',
        liveNativeSubtitle: null,
      ),
    );
    // Embedded subtitle during a dialogue gap: selected track exists, but no cues yet.
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(generation: 1, selectedTrackId: '1:3', cues: null),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          initialBarFocus: PlayerBarFocus.buttons,
          initialMoreExpanded: true,
          idleHideDelay: const Duration(days: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(session.suppressions, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();

    // Immediately enters foreign-only learning mode and requests hideNative: true
    // so the next embedded Chinese line will not flash natively.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsOneWidget);
    expect(session.suppressions, contains(true));
    expect(session.suppressions.last, isTrue);

    // Open learning menu popover via ev_player_learning and tap 「退出外语学习」 to exit and restore native subtitles.
    await tester.tap(find.byKey(const Key('ev_player_learning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_pop_learn_exit')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_pop_learn_exit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learn_osd_autopause')), findsNothing);
    expect(session.suppressions.last, isFalse);
  });

  // Auto-enter fixtures: English / Chinese subtitle tracks, selection controlled per test.
  const autoEnTrack = PlaybackTrack(id: 'en', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded, format: 'srt');
  const autoZhTrack = PlaybackTrack(id: 'zh', name: '简体中文', language: 'chi', source: PlaybackTrackSource.embedded, format: 'srt');
  PlaybackSnapshot autoSnap({
    int generation = 1,
    String itemId = 'film-1',
    List<PlaybackTrack> tracks = const [autoEnTrack],
    String? selected,
    List<PlaybackTrack> audioTracks = const [],
    String? audioId,
  }) => PlaybackSnapshot(
    generation: generation,
    target: PlayTarget(itemId: itemId),
    item: MediaCard(id: itemId, kind: MediaKind.episode, title: itemId, art: const CardArtwork()),
    phase: PlaybackPhase.playing,
    position: const Duration(seconds: 11),
    duration: const Duration(minutes: 40),
    firstFrameLatency: const Duration(milliseconds: 20),
    subtitleTracks: tracks,
    selectedSubtitleId: selected,
    audioTracks: audioTracks,
    selectedAudioId: audioId,
  );
  Future<void> pumpAutoPlayer(WidgetTester tester, _FakePlaybackSession session) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      learning: _FakeLearning(),
      preferences: () => const LocalPreferences(),
      initialBarFocus: PlayerBarFocus.progress,
    )));
    await tester.pumpAndSettle();
  }
  Finder learningBar() => find.byKey(const Key('ev_learn_osd_autopause'));

  testWidgets('English subtitles auto-enter learning mode on open with an exit hint', (tester) async {
    final session = _FakePlaybackSession(autoSnap(selected: 'en'));
    await pumpAutoPlayer(tester, session);
    expect(learningBar(), findsOneWidget);
    expect(find.text('外语片已自动进入学习模式 · 按 L 退出'), findsOneWidget);
  });

  testWidgets('auto-entry gives the exit hint time before reporting no pair', (tester) async {
    final session = _FakePlaybackSession(autoSnap(selected: 'en'));
    await pumpAutoPlayer(tester, session);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('外语片已自动进入学习模式 · 按 L 退出'), findsOneWidget);
    expect(find.text('没有可叠加的双语字幕'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('没有可叠加的双语字幕'), findsOneWidget);
    expect(learningBar(), findsOneWidget);
  });

  testWidgets('L exits during the hint and cancels the pending pair notice', (tester) async {
    final session = _FakePlaybackSession(autoSnap(selected: 'en'));
    await pumpAutoPlayer(tester, session);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(learningBar(), findsNothing);
    expect(find.text('已退出学习模式'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('没有可叠加的双语字幕'), findsNothing);
    expect(learningBar(), findsNothing);
  });

  testWidgets('subtitle selected after playback starts still auto-enters learning mode', (tester) async {
    final session = _FakePlaybackSession(autoSnap());
    await pumpAutoPlayer(tester, session);
    expect(learningBar(), findsNothing);

    session.emit(autoSnap(selected: 'en'));
    await tester.pumpAndSettle();
    expect(learningBar(), findsOneWidget);
  });

  testWidgets('Chinese-only subtitles never auto-enter learning mode', (tester) async {
    final session = _FakePlaybackSession(autoSnap(tracks: const [autoZhTrack], selected: 'zh'));
    await pumpAutoPlayer(tester, session);
    expect(learningBar(), findsNothing);

    session.emit(autoSnap(
      tracks: const [autoZhTrack],
      selected: 'zh',
      audioTracks: const [PlaybackTrack(id: 'a', name: '国语', language: 'zh', source: PlaybackTrackSource.embedded)],
      audioId: 'a',
    ));
    await tester.pumpAndSettle();
    expect(learningBar(), findsNothing);
  });

  testWidgets('manual exit keeps learning mode off for the next episode; manual re-enable still works', (tester) async {
    final session = _FakePlaybackSession(autoSnap(selected: 'en'));
    await pumpAutoPlayer(tester, session);
    expect(learningBar(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(learningBar(), findsNothing);

    session.emit(autoSnap(generation: 2, itemId: 'film-2', selected: 'en'));
    await tester.pumpAndSettle();
    expect(learningBar(), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(learningBar(), findsOneWidget);
  });

  test('foreign detection: Japanese audio with Chinese subtitles enters, unknown languages do not', () async {
    final session = _FakePlaybackSession(autoSnap());
    final ctrl = LearningLogic(session: session, preferences: () => const LocalPreferences());
    const ja = PlaybackTrack(id: 'ja', name: '日语', language: 'jpn', source: PlaybackTrackSource.embedded);
    const unknownSub = PlaybackTrack(id: 'u', name: '', language: 'und', source: PlaybackTrackSource.embedded);

    // Chinese subtitle, audio language unknown -> stays off.
    session.emit(autoSnap(itemId: 'a', tracks: const [autoZhTrack], selected: 'zh',
        audioTracks: const [PlaybackTrack(id: 'x', name: 'AAC 5.1', source: PlaybackTrackSource.embedded)], audioId: 'x'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.enabled, isFalse);
    // Subtitle with neither language nor name -> stays off.
    session.emit(autoSnap(itemId: 'a', tracks: const [unknownSub], selected: 'u'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.enabled, isFalse);
    // Track name decides when the language code is empty.
    session.emit(autoSnap(itemId: 'a', tracks: const [PlaybackTrack(id: 'n', name: '简体', source: PlaybackTrackSource.nas)], selected: 'n'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.enabled, isFalse);
    // Japanese audio, Chinese subtitle -> enters.
    session.emit(autoSnap(itemId: 'a', tracks: const [autoZhTrack], selected: 'zh', audioTracks: const [ja], audioId: 'ja'));
    await Future<void>.delayed(Duration.zero);
    expect(ctrl.state.enabled, isTrue);
    ctrl.dispose();
    await session.close();
  });

  testWidgets('settings no longer offer auto-lock on playback start', (tester) async {
    tester.view.physicalSize = const Size(1440, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_wrap(SingleChildScrollView(
      child: EvPlaySettingsPane(prefs: const LocalPreferences(), onUpdatePrefs: (_) {}),
    )));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_toggle_autoplay_next')), findsOneWidget);
    expect(find.byKey(const Key('ev_toggle_learning_auto_lock')), findsNothing);
  });

  testWidgets('subtitle hover backdrop resets when hovered cue ends so next cue is not stuck selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const cue1 = SubtitleCue(
      id: 'c1',
      start: Duration(seconds: 2),
      end: Duration(seconds: 6),
      text: "I'll come back later.",
      translation: '我待会儿再来。',
    );
    const cue2 = SubtitleCue(
      id: 'c2',
      start: Duration(seconds: 10),
      end: Duration(seconds: 14),
      text: 'See you tomorrow.',
      translation: '明天见。',
    );
    final baseSnap = const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'hover-bug'),
      item: MediaCard(
        id: 'hover-bug',
        kind: MediaKind.movie,
        title: 'Hover Test',
        art: CardArtwork(),
      ),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 3),
      duration: Duration(minutes: 60),
      firstFrameLatency: Duration(milliseconds: 20),
      subtitleTracks: [
        PlaybackTrack(
          id: 'en',
          name: 'English',
          language: 'en',
          source: PlaybackTrackSource.embedded,
          format: 'srt',
        ),
      ],
      selectedSubtitleId: 'en',
    );
    final session = _FakePlaybackSession(baseSnap);
    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'en',
        cues: [cue1, cue2],
      ),
    );
    final learning = _FakeLearning();

    await tester.pumpWidget(
      _wrap(
        EvPlayerPage(
          session: session,
          subtitles: _FakeSubtitles(panel),
          learning: learning,
          initialLearningEnabled: true,
          initialBarFocus: PlayerBarFocus.buttons,
          idleHideDelay: const Duration(days: 1),
          pauseDelay: const Duration(days: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cue1Finder = find.byKey(const Key('ev_learning_cue_c1'));
    expect(cue1Finder, findsOneWidget);

    // Move mouse over cue 1 -> dark hover backdrop appears.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(cue1Finder));
    await tester.pumpAndSettle();
    final cue1Box = tester.widget<AnimatedContainer>(cue1Finder);
    expect((cue1Box.decoration as BoxDecoration).color, const Color(0xAD101014));

    // Cue 1 ends while pointer was hovering (advance into gap at 8s), then move pointer away.
    session.emit(PlaybackSnapshot(
      generation: baseSnap.generation,
      target: baseSnap.target,
      item: baseSnap.item,
      phase: PlaybackPhase.playing,
      position: const Duration(seconds: 8),
      duration: baseSnap.duration,
      firstFrameLatency: baseSnap.firstFrameLatency,
      subtitleTracks: baseSnap.subtitleTracks,
      selectedSubtitleId: baseSnap.selectedSubtitleId,
    ));
    await tester.pumpAndSettle();
    expect(cue1Finder, findsNothing);

    await mouse.moveTo(const Offset(20, 20));
    await tester.pumpAndSettle();

    // Cue 2 appears while mouse is far away -> backdrop must be transparent (not stuck hovered).
    session.emit(PlaybackSnapshot(
      generation: baseSnap.generation,
      target: baseSnap.target,
      item: baseSnap.item,
      phase: PlaybackPhase.playing,
      position: const Duration(seconds: 11),
      duration: baseSnap.duration,
      firstFrameLatency: baseSnap.firstFrameLatency,
      subtitleTracks: baseSnap.subtitleTracks,
      selectedSubtitleId: baseSnap.selectedSubtitleId,
    ));
    await tester.pumpAndSettle();

    final cue2Finder = find.byKey(const Key('ev_learning_cue_c2'));
    expect(cue2Finder, findsOneWidget);
    final cue2Box = tester.widget<AnimatedContainer>(cue2Finder);
    expect((cue2Box.decoration as BoxDecoration).color, const Color(0x00000000));
  });

  testWidgets('learning mode: foreign-only hides Chinese mask and subtitle drops down when controls fade out', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: _FakeLearning(),
      initialLearningEnabled: true,
    )));
    await tester.pumpAndSettle();

    final cueFinder = find.byKey(const Key('ev_learning_cue_c1'));
    expect(cueFinder, findsOneWidget);
    // Switch bilingual -> foreign-only: Chinese is hidden cleanly without blur mask.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_learning_cue_translation')), findsNothing);
    expect(find.byKey(const Key('ev_learning_cue_translation_masked')), findsNothing);
    final bottomWithControls = tester.getBottomLeft(cueFinder).dy;

    // Wait >3.2s for controls to hide -> learning subtitle drops closer to bottom.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final bottomHiddenControls = tester.getBottomLeft(cueFinder).dy;
    expect(bottomHiddenControls, greaterThan(bottomWithControls + 40.0));
  });

  testWidgets('removing a word from vocab immediately clears its saved underline and highlight', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    final learning = _FakeLearning();
    // Seed same word saved in a DIFFERENT film to verify current-item removal clears subtitle underline.
    await learning.saveVocab(VocabEntry(
      id: 'other_fear',
      kind: VocabKind.word,
      word: 'fear',
      meaning: '恐惧',
      sentenceForeign: 'Other film.',
      itemId: 'other-film',
      itemTitle: 'Other',
      timestamp: Duration.zero,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ));

    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: learning,
      preferences: () => const LocalPreferences(learningAutoSaveWord: true),
      initialLearningEnabled: true,
    ), mode: ThemeMode.paper));
    await tester.pumpAndSettle();

    BoxDecoration wordDecoration() {
      final wordBox = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(const Key('ev_learning_word_c1_0')),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return wordBox.decoration as BoxDecoration;
    }

    // Initially not saved in current film -> no saved underline.
    expect(wordDecoration().border, isNull);

    // Tap "Fear" -> auto-saved to current film -> shows saved underline & tint.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    expect(wordDecoration().border, isNotNull);
    expect(wordDecoration().color, const Color(0x38F3B48F)); // player is always cinema

    // Click 「移出生词本」 -> saved underline & tint vanish immediately even while lookup card stays open.
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(wordDecoration().border, isNull);
    expect(wordDecoration().color, const Color(0x26FFFFFF));

    // Closing lookup card restores completely plain transparent word with no underline.
    await tester.tap(find.byKey(const Key('ev_floating_lookup_close')));
    await tester.pumpAndSettle();
    expect(wordDecoration().border, isNull);
    expect(wordDecoration().color, const Color(0x00000000));
  });

  testWidgets('Mac player page passes ClipCapturer to LearningLogic and writes clip filename on word save', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final session = lookupSession();
    final learning = _FakeClipLearning();
    final capturer = _FakeClipCapturer();

    await tester.pumpWidget(_wrap(EvPlayerPage(
      session: session,
      subtitles: _FakeSubtitles(lookupPanel()),
      learning: learning,
      clipCapturer: capturer,
      preferences: () => const LocalPreferences(learningAutoSaveWord: false),
      initialLearningEnabled: true,
    )));
    await tester.pumpAndSettle();

    // Tap "Fear" (cue c1: 10s..14s) and save it manually.
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();

    expect(capturer.requests, [(const Duration(seconds: 9), const Duration(seconds: 15))]);
    expect(learning.vocab, hasLength(1));
    final saved = learning.vocab.single;
    expect(saved.clip, '${saved.id}.m4a');
    expect(learning.clips[saved.clip], [7, 8, 9]);

    // When capturer returns null, saving another word still succeeds with clip == null.
    capturer.returnNull = true;
    await tester.tap(find.byKey(const Key('ev_learning_word_c1_3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_floating_save_btn')));
    await tester.pumpAndSettle();
    expect(learning.vocab, hasLength(2));
    expect(learning.vocab.first.clip, isNull);
  });

}

class _FakeClipCapturer implements ClipCapturer {
  final List<(Duration, Duration)> requests = [];
  bool returnNull = false;

  @override
  Future<Uint8List?> capture({required Duration start, required Duration end}) async {
    requests.add((start, end));
    return returnNull ? null : Uint8List.fromList([7, 8, 9]);
  }
}

class _FakeClipLearning extends _FakeLearning implements VocabSyncCapability {
  final _sync = StreamController<VocabSyncStatus>.broadcast();
  final Map<String, Uint8List> clips = {};

  @override
  VocabSyncStatus get currentSyncStatus => const VocabSyncStatus(VocabSyncState.synced);

  @override
  Stream<VocabSyncStatus> get syncStatus => _sync.stream;

  @override
  Future<String> writeClip(String entryId, Uint8List bytes) async {
    final name = '$entryId.m4a';
    clips[name] = bytes;
    return name;
  }

  @override
  Future<Uint8List> readClip(String fileName) async => clips[fileName]!;

  @override
  Future<void> close() async {
    await _sync.close();
    await super.close();
  }
}
