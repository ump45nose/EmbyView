import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/learning/learning.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';

import 'tv_test_helpers.dart';

class _FakeVoice implements VoiceInput {
  _FakeVoice();
  VoiceSnapshot _snap = const VoiceSnapshot();
  final _ctrl = StreamController<VoiceSnapshot>.broadcast(sync: true);
  final List<String?> startedLocales = [];

  void emit(VoiceSnapshot s) { _snap = s; _ctrl.add(s); }
  @override VoiceSnapshot get snapshot => _snap;
  @override Stream<VoiceSnapshot> get changes => _ctrl.stream;
  @override Future<List<VoiceLocale>> locales() async => const [VoiceLocale(id: 'en-US', label: 'English')];
  @override Future<void> start({String? localeId}) async {
    startedLocales.add(localeId);
    emit(const VoiceSnapshot(phase: VoicePhase.listening, revision: 1));
  }
  @override Future<void> stop() async {}
  @override Future<void> cancel() async {}
  Future<void> close() => _ctrl.close();
}

class _FakeLearning implements EmbyViewLearning {
  _FakeLearning([List<VocabEntry>? initial, this.aiFailure]) : _entries = [...?initial];
  final List<VocabEntry> _entries;
  EmbyViewFailure? aiFailure;
  final _ctrl = StreamController<List<VocabEntry>>.broadcast(sync: true);
  final List<String> fastLookups = [], aiLookups = [], spokenWords = [], translations = [];

  void _emit() { if (!_ctrl.isClosed) _ctrl.add(List.unmodifiable(_entries)); }
  @override List<VocabEntry> get vocab => List.unmodifiable(_entries);
  @override Stream<List<VocabEntry>> get vocabChanges => _ctrl.stream;
  @override Future<void> load() async {}
  @override bool containsWord(String word, {String? itemId}) => findWord(word, itemId: itemId) != null;
  @override VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    return _entries.where((e) => e.normalizedWord == norm && (itemId == null || e.itemId == itemId)).firstOrNull;
  }

  @override
  Future<WordLookupResult?> lookupWordFast(String word, {String? language}) async {
    fastLookups.add(word);
    final norm = normalizeLearningWord(word);
    return WordLookupResult(
      word: word, lemma: norm, phonetic: '/rɪdʒ/', partOfSpeech: 'n.',
      contextMeaning: '山脊线', commonMeaning: '山脊，山脉',
      isFastLocal: true, examTags: const [ExamTag.toefl, ExamTag.ielts],
      collins: 3, oxford3000: true, frequencyRank: 4120,
      forms: const [WordForm(label: '复数', form: 'ridges')],
    );
  }

  @override
  Future<WordLookupResult> lookupWord(
    String word, {required String sentence, String? translation, String? language, String? mediaTitle}
  ) async {
    aiLookups.add(word);
    if (aiFailure != null) throw aiFailure!;
    return WordLookupResult(
      word: word, lemma: normalizeLearningWord(word), phonetic: '/rɪdʒ/', partOfSpeech: 'n.',
      contextMeaning: '指城北的分水岭防线', commonMeaning: '山脊，山脉',
      collocations: const ['cross a ridge', 'along the ridge'],
      synonyms: const ['crest', 'spine'], antonyms: const ['valley'],
    );
  }

  @override
  Future<String> translateSentence(String sentence, {String? language, String? mediaTitle}) async {
    translations.add(sentence);
    return '译文';
  }
  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {String? translation, String? language, String? mediaTitle}
  ) async {
    if (aiFailure != null) throw aiFailure!;
    return SentenceAnalysisResult(
      sentence: sentence, translation: translation ?? '',
      structure: 'We must + 动词原形表示强烈必要',
      keyPhrases: const [SentenceKeyPhrase(phrase: 'cross the ridge', meaning: '翻过山脊线')],
    );
  }

  @override Future<VocabEntry> saveVocab(VocabEntry entry) async {
    _entries.removeWhere((e) => e.id == entry.id || e.normalizedWord == entry.normalizedWord);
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

PlaybackSnapshot _snap({
  Duration position = const Duration(seconds: 11),
  PlaybackPhase phase = PlaybackPhase.playing,
}) => PlaybackSnapshot(
  generation: 1,
  target: const PlayTarget(itemId: 'ep1', seriesId: 's1', episodeNumber: 5),
  phase: phase, position: position, duration: const Duration(minutes: 45),
  item: const MediaCard(
    id: 'ep1', kind: MediaKind.episode, title: '重操旧业',
    seriesId: 's1', seriesName: '绝命毒师', seasonNumber: 3, episodeNumber: 5,
  ),
  subtitleTracks: const [
    PlaybackTrack(id: 'sub_en', name: 'English', source: PlaybackTrackSource.embedded, language: 'en', format: 'srt'),
  ],
  selectedSubtitleId: 'sub_en', subtitleOverlayId: 'sub_en',
);

List<SubtitleCue> _foreignOnlyCues() => const [
  SubtitleCue(id: 'c1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Cross that ridge now.'),
  SubtitleCue(id: 'c2', start: Duration(seconds: 15), end: Duration(seconds: 19), text: 'Do not look back.'),
];

List<SubtitleCue> _cues() => const [
  SubtitleCue(id: 'c1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Cross that ridge now.\n现在翻过那道山脊。'),
  SubtitleCue(id: 'c2', start: Duration(seconds: 15), end: Duration(seconds: 19), text: 'Do not look back.\n不要回头。'),
];

VocabEntry _entry({
  String id = 'v1', String word = 'ridge', String itemId = 'ep1', String itemTitle = '绝命毒师',
  bool mastered = false, int? rank = 4120, bool withAi = true,
}) => VocabEntry(
  id: id, kind: VocabKind.word, word: word, phonetic: '/rɪdʒ/', partOfSpeech: 'n.',
  meaning: '山脊，山脉', contextMeaning: withAi ? '城墙外的山脊线' : '',
  sentenceForeign: 'Cross that ridge now.', sentenceTranslation: '现在翻过那道山脊。',
  itemId: itemId, itemTitle: itemTitle, seasonNumber: 3, episodeNumber: 5,
  timestamp: const Duration(seconds: 10), mastered: mastered,
  examTags: const [ExamTag.toefl, ExamTag.ielts], collins: 3, oxford3000: true, frequencyRank: rank,
  collocations: withAi ? const ['along the ridge'] : const [],
  createdAt: DateTime.utc(2026, 12, 5), updatedAt: DateTime.utc(2026, 12, 5),
);

Future<({
  FakeTvPlaybackSession session,
  _FakeLearning learning,
  _FakeVoice voice,
  EvTvPlayerController ctrl,
})> _mountPlayer(
  WidgetTester tester, {
  ThemeMode themeMode = ThemeMode.cinema,
  PlaybackPhase phase = PlaybackPhase.playing,
  List<VocabEntry>? vocab,
  EmbyViewFailure? aiFailure,
  bool learningAutoSaveWord = true,
  bool foreignOnly = false,
}) async {
  configureTvTestViewport(tester);
  EvTvPlayerRegistry.resetForTest();
  evTvRegisterPlayerDrawerSlots();
  evTvRegisterPlayerPanelSlots();
  evTvRegisterLearningSlots();

  final prefs = FakeTvPreferences(LocalPreferences(theme: themeMode, learningAutoSaveWord: learningAutoSaveWord));
  final accounts = FakeTvAccounts();
  final voice = _FakeVoice();
  final learning = _FakeLearning(vocab, aiFailure);
  final session = FakeTvPlaybackSession(_snap(phase: phase));
  final panel = FakeTvSubtitlePanel(SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_en', cues: foreignOnly ? _foreignOnlyCues() : _cues()));
  final subs = FakeTvSubtitles(panel);
  final services = EmbyViewServices(
    preferences: prefs, accounts: accounts, sessionId: 's1',
    data: FakeTvData(), subtitles: subs, learning: learning, voice: voice,
  );
  final ctrl = EvTvPlayerController(
    session: session, services: services,
    initialControlsVisible: false, initialLearningMode: true, skipOpeningOverlay: true,
  );
  addTearDown(() async {
    ctrl.dispose();
    await session.close();
    await panel.close();
    await learning.close();
    await voice.close();
    await prefs.close();
    await accounts.close();
    EvTvPlayerRegistry.resetForTest();
  });

  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: EvThemeScope(
        preferences: prefs,
        child: EvTvPlayerPage(
          session: session, services: services, controller: ctrl,
          initialControlsVisible: false, initialLearningMode: true, skipOpeningOverlay: true,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (session: session, learning: learning, voice: voice, ctrl: ctrl);
}

void main() {
  testWidgets('C7.2.1 cue nav, single repeat, auto pause, word-select without auto-lookup, and voice pill', (tester) async {
    final env = await _mountPlayer(tester);
    final learn = EvTvLearningController.of(env.ctrl);

    // ←/→ switches cues in learning none mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(learn.displayCue?.id, 'c2');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(learn.displayCue?.id, 'c1');

    // Single-sentence repeat loops at cue end; disabling clears loop.
    learn.setSingleRepeat(true, announce: false);
    env.session.emit(_snap(position: const Duration(milliseconds: 13960)));
    await tester.pump();
    expect(env.session.seeks.last, const Duration(seconds: 10));
    learn.setSingleRepeat(false, announce: false);
    expect(learn.state.loopingCue, isNull);

    // Auto-pause pauses at cue end; OK resumes.
    learn.toggleAutoPause();
    env.session.emit(_snap(position: const Duration(seconds: 11)));
    await tester.pump();
    env.session.emit(_snap(position: const Duration(milliseconds: 13950)));
    await tester.pump();
    expect(env.session.pauseCalls, greaterThanOrEqualTo(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(env.session.resumeCalls, greaterThanOrEqualTo(1));
    learn.toggleAutoPause();

    // ↑ enters word select; ←/→ moves highlight without opening dict modal; reaches 说单词 pill.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(learn.wordSelectActive, isTrue);
    expect(env.ctrl.surface.value.isNone, isTrue);
    expect(env.learning.fastLookups, isEmpty);
    expect(find.byKey(const Key('ev_tv_learn_voice_word_btn')), findsOneWidget);

    // 4 words ("Cross", "that", "ridge", "now") -> 4 rights reach voice pill index 4.
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(learn.isVoicePillFocused, isTrue);
    expect(env.ctrl.surface.value.isNone, isTrue);

    // OK on 说单词 opens voice input; voice completion opens modal(dict); Back returns to word-select.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(learn.voiceLookupOpen, isTrue);
    env.voice.emit(const VoiceSnapshot(phase: VoicePhase.completed, revision: 2, finalText: 'ridge'));
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
    expect(find.byKey(const Key('ev_tv_learn_lookup_card')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value.isNone, isTrue);
    expect(learn.wordSelectActive, isTrue);
  });

  testWidgets('word select and dict lookup on a foreign-only cue send no translation request', (tester) async {
    final env = await _mountPlayer(tester, foreignOnly: true, learningAutoSaveWord: false);
    final learn = EvTvLearningController.of(env.ctrl);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(learn.wordSelectActive, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
    expect(env.learning.translations, isEmpty);
  });

  testWidgets('C7.2.2 floating dict card: no x, default save focus, speak, sentence tab, retry, leftPanel stack, pauseOnLookup', (tester) async {
    final env = await _mountPlayer(tester, aiFailure: const EmbyViewFailure('网关限流，请稍后重试', code: '429'), learningAutoSaveWord: false);
    final learn = EvTvLearningController.of(env.ctrl);

    // Enter word select, step to "ridge" (index 2), press OK -> opens dict modal.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(learn.focusedWordIndex, 2);

    final pausesBefore = env.session.pauseCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(env.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
    expect(env.session.pauseCalls, greaterThan(pausesBefore));
    // Zero mouse × button inside lookup card.
    expect(
      find.descendant(
        of: find.byKey(const Key('ev_tv_learn_lookup_card')),
        matching: find.byWidgetPredicate((w) => w is EvIcon && w.icon == EvIcons.x),
      ),
      findsNothing,
    );

    // Default focus on save button; OK saves; ← moves to speak; ↑ moves to top bar.
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_card_save');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(learn.logic.isWordSaved('ridge', currentItemOnly: true), isTrue);
    expect(find.text('移出生词本'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_card_speak');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(env.learning.spokenWords, contains('ridge'));

    // ↑ to top bar -> → to 整句精讲 -> OK triggers AI (fails with retry) -> clear error and retry succeeds.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_dict_tab_def');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_dict_tab_sentence');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_learn_card_ai_error')), findsOneWidget);

    env.learning.aiFailure = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.textContaining('We must + 动词原形'), findsOneWidget);

    // Navigate to 学习面板 -> pushes leftPanel -> Back returns to modal(dict).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_dict_btn_panel');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));

    // Back from modal(dict) returns to word-select on index 2 and resumes playback.
    final resumesBefore = env.session.resumeCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.ctrl.surface.value.isNone, isTrue);
    expect(learn.wordSelectActive, isTrue);
    expect(learn.focusedWordIndex, 2);
    expect(env.session.resumeCalls, greaterThan(resumesBefore));

    // When pauseOnLookup is false, opening and closing dict does not pause/resume.
    learn.togglePauseOnLookup();
    final p2 = env.session.pauseCalls, r2 = env.session.resumeCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(env.session.pauseCalls, p2);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(env.session.resumeCalls, r2);
  });

  testWidgets('C7.2.3 vocab page: browse & in-player, no export, confirm delete, enrich retry, jump, empty states', (tester) async {
    configureTvTestViewport(tester);
    final prefs = FakeTvPreferences(const LocalPreferences(theme: ThemeMode.cinema));
    final accounts = FakeTvAccounts();
    final opened = <PlayTarget>[];
    final learning = _FakeLearning(
      [_entry(id: 'v1', word: 'ridge', withAi: true), _entry(id: 'v2', word: 'paradox', withAi: false, rank: 9860)],
      const EmbyViewFailure('AI 服务暂时不可用', code: '500'),
    );
    final services = EmbyViewServices(
      preferences: prefs, accounts: accounts, sessionId: 's1', data: FakeTvData(),
      learning: learning,
      openPlayer: (_, target, {origin, art}) async { opened.add(target); },
    );
    addTearDown(() async { await learning.close(); await prefs.close(); await accounts.close(); });

    // Route wiring via embyViewTvRegistration.tvLearning hosts EvTvAppHost with back button.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: embyViewTvRegistration.tvLearning!(tester.element(find.byType(View)), services),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ev_tv_vocab_title')), findsOneWidget);
    expect(find.byKey(const Key('ev_tv_topbar_back')), findsOneWidget);
    expect(find.textContaining('Anki'), findsNothing);
    expect(find.textContaining('Markdown'), findsNothing);
    expect(find.textContaining('导出'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_vocab_filter_0');

    // Delete requires inline remote confirmation (cancel keeps, confirm removes).
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_delete_v1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_vocab_delete_confirm_v1')), findsOneWidget);
    expect(learning.vocab.length, 2);
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_cancel_delete_v1')));
    await tester.pumpAndSettle();
    expect(learning.vocab.length, 2);

    // Enrich failure shows error + retry; retry succeeds.
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_enrich_v2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_vocab_enrich_err_v2')), findsOneWidget);
    learning.aiFailure = null;
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_enrich_v2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_vocab_more_box_v2')), findsOneWidget);

    // ▶ 回看 opens player at entry timestamp.
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_jump_v1')));
    await tester.pump();
    expect(opened.single.itemId, 'ep1');
    expect(opened.single.startAt, const Duration(seconds: 10));

    // Confirm delete removes v1; filtering mastered shows no-match empty state.
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_delete_v1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_confirm_delete_v1')));
    await tester.pumpAndSettle();
    expect(learning.vocab.length, 1);

    await tester.tap(find.byKey(const Key('ev_tv_vocab_filter_mastered')));
    await tester.pumpAndSettle();
    expect(find.text('没有符合筛选条件的生词'), findsOneWidget);

    // Delete last word -> empty notebook state.
    await tester.tap(find.byKey(const Key('ev_tv_vocab_filter_all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_delete_v2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_tv_vocab_btn_confirm_delete_v2')));
    await tester.pumpAndSettle();
    expect(find.text('生词本还是空的'), findsOneWidget);
  });

  testWidgets('C7.2.4 dual-theme min font >= 28, zero BackdropFilter, paper dark-ink focus, zero legacy font calls', (tester) async {
    // Source scan: zero legacy font methods in learning/** and ev_tv_learning_popup.dart.
    final legacyRe = RegExp(r'\b(auxFont|bodyFont|displayFont|minAuxFontDu|minBodyFontDu)\b');
    final files = [
      ...Directory('lib/embyview/ui/tv/learning').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
      File('lib/embyview/ui/tv/player/menus/ev_tv_learning_popup.dart'),
    ];
    for (final f in files) {
      expect(legacyRe.hasMatch(f.readAsStringSync()), isFalse, reason: 'Legacy font call in ${f.path}');
    }

    // Paper theme dict modal: min font >= 28, zero BackdropFilter, dark-ink #141413 focus on save btn.
    final env = await _mountPlayer(tester, themeMode: ThemeMode.paper);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expectTvMinFont(tester);
    final saveContainer = tester.widget<AnimatedContainer>(
      find.descendant(of: find.byKey(const Key('ev_tv_learn_card_btn_save')), matching: find.byType(AnimatedContainer)),
    );
    expect((saveContainer.decoration as BoxDecoration).color, const Color(0xFF141413));

    // In-player vocab overlay in Paper theme: min font >= 28, zero BackdropFilter, dark-ink focus.
    EvTvLearningController.of(env.ctrl).openVocab();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_tv_vocab_back_play')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expectTvMinFont(tester);
  });
}
