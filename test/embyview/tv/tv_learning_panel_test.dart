import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/learning/learning.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_page.dart';
import 'package:moonfin/embyview/ui/tv/player/panel/ev_tv_right_panel.dart';

import 'tv_test_helpers.dart';

class _FakeLearning extends Fake implements EmbyViewLearning {
  _FakeLearning([List<VocabEntry>? initial]) : _vocab = List.of(initial ?? const []);
  final List<VocabEntry> _vocab;
  final _changes = StreamController<List<VocabEntry>>.broadcast(sync: true);
  final List<String> fastLookups = [];
  final List<String> spokenWords = [];

  @override List<VocabEntry> get vocab => List.unmodifiable(_vocab);
  @override Stream<List<VocabEntry>> get vocabChanges => _changes.stream;
  @override Future<void> load() async {}
  @override bool containsWord(String word, {String? itemId}) => findWord(word, itemId: itemId) != null;
  @override VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    return _vocab.where((v) => normalizeLearningWord(v.word) == norm && (itemId == null || v.itemId == itemId)).firstOrNull;
  }
  @override Future<VocabEntry> saveVocab(VocabEntry entry) async {
    _vocab.removeWhere((v) => v.id == entry.id);
    _vocab.insert(0, entry);
    _changes.add(vocab);
    return entry;
  }
  @override Future<void> removeVocab(String id) async {
    _vocab.removeWhere((v) => v.id == id);
    _changes.add(vocab);
  }
  @override Future<void> speak(String text, {String? language}) async { spokenWords.add(text); }
  @override Future<WordLookupResult?> lookupWordFast(String word, {String? language}) async {
    fastLookups.add(word);
    return WordLookupResult(
      word: word, lemma: word.toLowerCase(), phonetic: '/test/', partOfSpeech: 'n.',
      commonMeaning: '测试释义', contextMeaning: '语境释义',
    );
  }
  @override Future<void> close() => _changes.close();
}

PlaybackSnapshot _snap({
  String itemId = 'ep1',
  int generation = 1,
  Duration position = const Duration(seconds: 11),
  PlaybackPhase phase = PlaybackPhase.playing,
  bool withEpisode = true,
  LiveNativeSubtitleCue? liveNativeSubtitle,
  List<PlaybackTrack>? subtitleTracks,
  String? selectedSubtitleId = 'sub_en',
  String? secondarySubtitleId,
}) => PlaybackSnapshot(
  generation: generation,
  target: PlayTarget(itemId: itemId, seriesId: withEpisode ? 's1' : null, episodeNumber: withEpisode ? 5 : null),
  phase: phase,
  position: position,
  duration: const Duration(minutes: 45),
  item: MediaCard(
    id: itemId,
    kind: withEpisode ? MediaKind.episode : MediaKind.movie,
    title: withEpisode ? '重操旧业' : '起义',
    seriesId: withEpisode ? 's1' : null,
    seriesName: withEpisode ? '绝命毒师' : null,
    seasonNumber: withEpisode ? 3 : null,
    episodeNumber: withEpisode ? 5 : null,
  ),
  subtitleTracks: subtitleTracks ?? const [
    PlaybackTrack(id: 'sub_en', name: 'English', source: PlaybackTrackSource.embedded, language: 'en', format: 'srt'),
    PlaybackTrack(id: 'sub_zh', name: '简体中文', source: PlaybackTrackSource.embedded, language: 'zh', format: 'srt'),
  ],
  selectedSubtitleId: selectedSubtitleId,
  secondarySubtitleId: secondarySubtitleId,
  liveNativeSubtitle: liveNativeSubtitle,
);

List<SubtitleCue> _enCues() => const [
  SubtitleCue(id: 'c1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'We must cross that ridge before dawn.\n天亮之前，我们必须越过那道山脊'),
  SubtitleCue(id: 'c2', start: Duration(seconds: 15), end: Duration(seconds: 19), text: 'The torches on the wall are going out.\n城墙上的火把正在熄灭'),
  SubtitleCue(id: 'c3', start: Duration(seconds: 20), end: Duration(seconds: 24), text: 'Go, and do not look back.\n走吧，别回头'),
];

VocabEntry _sampleVocab({String id = 'v1', String word = 'ridge', String itemId = 'ep1'}) => VocabEntry(
  id: id, kind: VocabKind.word, word: word, phonetic: '/rɪdʒ/', partOfSpeech: 'n.',
  meaning: '山脊', sentenceForeign: 'We must cross that ridge before dawn.',
  sentenceTranslation: '天亮之前，我们必须越过那道山脊',
  itemId: itemId, itemTitle: '绝命毒师', seasonNumber: 3, episodeNumber: 5,
  timestamp: const Duration(seconds: 10),
  createdAt: DateTime.utc(2026, 12, 5), updatedAt: DateTime.utc(2026, 12, 5),
);

Future<({
  FakeTvPlaybackSession session,
  FakeTvSubtitlePanel panel,
  _FakeLearning learning,
  FakeTvPreferences prefs,
  EvTvPlayerController ctrl,
})> _mountPlayer(
  WidgetTester tester, {
  ThemeMode themeMode = ThemeMode.cinema,
  bool initialControlsVisible = false,
  bool initialLearningMode = false,
  List<SubtitleCue>? cues,
  List<VocabEntry>? vocab,
  PlaybackSnapshot? initialSnap,
}) async {
  configureTvTestViewport(tester);
  EvTvPlayerRegistry.resetForTest();
  evTvRegisterPlayerPanelSlots();
  evTvRegisterLearningSlots();

  final prefs = FakeTvPreferences(LocalPreferences(theme: themeMode));
  final accounts = FakeTvAccounts();
  final voice = FakeTvVoice();
  final snap = initialSnap ?? _snap();
  final session = FakeTvPlaybackSession(snap);
  final panel = FakeTvSubtitlePanel(SubtitleSnapshot(
    generation: snap.generation,
    selectedTrackId: snap.selectedSubtitleId,
    cues: cues,
  ));
  final learning = _FakeLearning(vocab);
  final services = EmbyViewServices(
    preferences: prefs,
    accounts: accounts,
    sessionId: 'sess_w71',
    subtitles: FakeTvSubtitles(panel),
    learning: learning,
    voice: voice,
  );
  final ctrl = EvTvPlayerController(
    session: session,
    services: services,
    initialControlsVisible: initialControlsVisible,
    initialLearningMode: initialLearningMode,
    skipOpeningOverlay: true,
  );
  addTearDown(() async {
    ctrl.dispose();
    await prefs.close();
    await accounts.close();
    await voice.close();
    await panel.close();
    await learning.close();
    await session.close();
    EvTvPlayerRegistry.resetForTest();
  });

  await tester.pumpWidget(wrapTvPlayerTest(
    EvTvPlayerPage(
      session: session,
      services: services,
      controller: ctrl,
      initialControlsVisible: initialControlsVisible,
      initialLearningMode: initialLearningMode,
      skipOpeningOverlay: true,
    ),
    themeMode: themeMode,
  ));
  await tester.pumpAndSettle();
  return (session: session, panel: panel, learning: learning, prefs: prefs, ctrl: ctrl);
}

void main() {
  group('W7.1 Left learning panel, controls, popup & return-stack bridge', () {
    testWidgets('C7.1.1 left panel dual themes, no BackdropFilter, Paper dark-ink focus & horizontal edge clamping', (tester) async {
      for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        final h = await _mountPlayer(tester, themeMode: mode, cues: _enCues(), vocab: [_sampleVocab()]);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();

        expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
        expect(find.byKey(const Key('ev_tv_left_panel')), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expectTvMinFont(tester);

        // Default focus lands on banner 开启/退出 button.
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_learn_toggle');
        if (mode == ThemeMode.paper) {
          final btnBox = tester.widget<AnimatedContainer>(
            find.descendant(of: find.byKey(const Key('ev_tv_left_learn_toggle')), matching: find.byType(AnimatedContainer)),
          );
          expect((btnBox.decoration as BoxDecoration).color, const Color(0xFF141413));
        }

        // Move down to mask segment (双语显示 | 仅外语 | 盲听) and clamp at both edges.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_mask_bilingual');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_mask_bilingual');

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_mask_blind');

        // Move down to toggle chips (单句复读 | 句末暂停 | 查词暂停) and clamp at both edges.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_chip_repeat');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_chip_repeat');

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_chip_lookup_pause');
      }
    });

    testWidgets('C7.1.2 dialogue 4Hz focus stability, search, blind mask, no-text dual buttons & film vocab tab', (tester) async {
      final h = await _mountPlayer(tester, cues: _enCues(), vocab: [_sampleVocab()]);
      final learn = EvTvLearningController.of(h.ctrl);
      h.ctrl.open(const EvTvPlayerSurface.leftPanel());
      await tester.pumpAndSettle();

      // Focus first dialogue slot, then push 4Hz playback updates across cues -> focus stays locked!
      tester.widget<EvTvFocusable>(find.byKey(const Key('ev_tv_left_dlg_slot_0'))).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      final beforeLabel = FocusManager.instance.primaryFocus?.debugLabel;
      expect(beforeLabel, 'ev_tv_left_cue_0');

      for (var sec = 12; sec <= 22; sec += 2) {
        h.session.emit(_snap(position: Duration(seconds: sec)));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_left_cue_0');

      // Blind mode hides foreign text with prompt.
      learn.setMaskMode(LearningMaskMode.blind);
      await tester.pumpAndSettle();
      expect(find.textContaining('盲听已隐藏原文'), findsWidgets);
      learn.setMaskMode(LearningMaskMode.bilingual);
      await tester.pumpAndSettle();

      // Search filters cues and shows no-match empty hint.
      await tester.enterText(find.byKey(const Key('ev_tv_left_dlg_input')), 'zzzz_nomatch');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_left_dlg_nomatch')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_left_dlg_clear_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_left_dlg_nomatch')), findsNothing);

      // Switch to 本片生词 tab: speak, jump, remove & 查看全部生词.
      await tester.tap(find.byKey(const Key('ev_tv_left_tab_vocab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_left_vocab_row_v1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_tv_left_vocab_speak_v1')));
      await tester.pumpAndSettle();
      expect(h.learning.spokenWords, contains('ridge'));

      await tester.tap(find.byKey(const Key('ev_tv_left_vocab_all_btn')));
      await tester.pumpAndSettle();
      expect(learn.vocabOpen.value, isTrue);
      expect(h.session.snapshot.phase, PlaybackPhase.paused);
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(learn.vocabOpen.value, isFalse);
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
      expect(h.session.snapshot.phase, PlaybackPhase.playing);

      // No-text empty state -> dual buttons push rightPanel(subs) and Back returns to leftPanel.
      h.panel.emit(const SubtitleSnapshot(generation: 1, selectedTrackId: 'sub_en', cues: []));
      await tester.tap(find.byKey(const Key('ev_tv_left_tab_dlg')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_tv_left_dlg_empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ev_tv_left_btn_choose_subs')));
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());

      await tester.tap(find.byKey(const Key('ev_tv_left_btn_online_subs')));
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true));
      expect(h.ctrl.surface.value.focusSearch, isTrue);
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
    });

    testWidgets('C7.1.3 learning bottom bar islands & right controls', (tester) async {
      final h = await _mountPlayer(tester, initialControlsVisible: true, initialLearningMode: true, cues: _enCues());
      expect(h.ctrl.learningMode.value, isTrue);
      expect(find.byKey(const Key('ev_tv_learn_island_transport')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_island_tools')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_prev_cue')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_repeat')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_play_pause')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_next_cue')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_autopause')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_mask')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_learn_btn_peek')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_subs')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_audio')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_speed')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_learning')), findsOneWidget);
      expect(find.byKey(const Key('ev_tv_player_btn_next')), findsNothing);
      expectTvMinFont(tester);
    });

    testWidgets('C7.1.4 menu key, 5-entry learning popup stack & word-select/lookup separation', (tester) async {
      final h = await _mountPlayer(tester, initialLearningMode: true, cues: _enCues(), vocab: [_sampleVocab()]);
      final learn = EvTvLearningController.of(h.ctrl);
      expect(learn.maskMode.value, LearningMaskMode.bilingual);
      expect(learn.pauseOnLookup.value, isTrue);

      // Remote menu key opens bottomPopup(learn), default focus on 生词本.
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_tv_learn_pop_opt_0');
      expectTvMinFont(tester);

      // 1) 生词本 -> pauses playback, Back returns to bottomPopup(learn) & resumes.
      await tester.tap(find.byKey(const Key('ev_tv_learn_pop_vocab')));
      await tester.pumpAndSettle();
      expect(learn.vocabOpen.value, isTrue);
      expect(h.session.snapshot.phase, PlaybackPhase.paused);
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(learn.vocabOpen.value, isFalse);
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));
      expect(h.session.snapshot.phase, PlaybackPhase.playing);

      // 2) 学习设置与对白 -> pushes leftPanel, Back returns to bottomPopup(learn).
      await tester.tap(find.byKey(const Key('ev_tv_learn_pop_panel')));
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.leftPanel());
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));

      // 3) 选集 · 章节 · 人物 -> pushes topDrawer(episodes), Back returns to bottomPopup(learn).
      await tester.tap(find.byKey(const Key('ev_tv_learn_pop_drawer')));
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes));
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));

      // 4) 锁定与播放信息 -> pushes rightPanel(play), Back returns to bottomPopup(learn).
      await tester.tap(find.byKey(const Key('ev_tv_learn_pop_play')));
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
      h.ctrl.back();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));

      // Close popup back to none and verify word-select vs lookup separation.
      h.ctrl.close();
      await tester.pumpAndSettle();
      learn.enterWordSelect();
      await tester.pump();
      expect(learn.wordSelectActive.value, isTrue);
      expect(learn.lookup.value, isNull);
      expect(h.learning.fastLookups, isEmpty);
      expect(h.session.snapshot.phase, PlaybackPhase.playing);
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.none());

      // Step through all words to the trailing voice pill without triggering lookup.
      final totalWords = learn.currentWordTokens().length;
      for (var i = 0; i < totalWords; i++) {
        expect(learn.stepWord(1), isTrue);
      }
      expect(learn.isVoicePillFocused, isTrue);
      expect(learn.stepWord(1), isFalse); // edge clamp
      expect(h.learning.fastLookups, isEmpty);

      // Step back onto a word and open lookup -> pauses (pauseOnLookup == true) & pushes modal(dict).
      expect(learn.stepWord(-1), isTrue);
      final targetIdx = learn.focusedWordIndex.value;
      await learn.openWordLookup();
      await tester.pump();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
      expect(h.session.snapshot.phase, PlaybackPhase.paused);
      expect(h.learning.fastLookups, isNotEmpty);

      // Push leftPanel on top of modal(dict): Back pops to modal(dict) still paused, next Back pops to none & resumes keeping word focus!
      expect(h.ctrl.open(const EvTvPlayerSurface.leftPanel()), isTrue);
      await tester.pump();
      h.ctrl.back();
      await tester.pump();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
      expect(h.session.snapshot.phase, PlaybackPhase.paused);

      h.ctrl.back();
      await tester.pump();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.none());
      expect(h.session.snapshot.phase, PlaybackPhase.playing);
      expect(learn.wordSelectActive.value, isTrue);
      expect(learn.focusedWordIndex.value, targetIdx);

      // Next Back exits word select.
      h.ctrl.back();
      await tester.pump();
      expect(learn.wordSelectActive.value, isFalse);

      // pauseOnLookup == false does not pause during lookup.
      learn.togglePauseOnLookup();
      expect(learn.pauseOnLookup.value, isFalse);
      learn.enterWordSelect(initialWordIndex: 0);
      await learn.openWordLookup();
      await tester.pump();
      expect(h.session.snapshot.phase, PlaybackPhase.playing);
      h.ctrl.back();
      h.ctrl.back();
      await tester.pump();

      // Same-item generation bump preserves learning state & switches.
      learn.setSingleRepeat(true, announce: false);
      h.session.emit(_snap(generation: 2, position: const Duration(seconds: 11)));
      await tester.pump();
      expect(h.ctrl.learningMode.value, isTrue);
      expect(learn.singleRepeatEnabled.value, isTrue);
      expect(learn.pauseOnLookup.value, isFalse);

      // 5) 退出外语学习 closes popup & disables learning mode.
      h.ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_tv_learn_pop_exit')));
      await tester.pumpAndSettle();
      expect(h.ctrl.learningMode.value, isFalse);
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.none());
    });

    testWidgets('C7.1.4 embedded foreign live cue pairs with external Chinese subtitle track', (tester) async {
      final h = await _mountPlayer(
        tester,
        initialLearningMode: true,
        initialSnap: _snap(
          selectedSubtitleId: 'sub_en',
          secondarySubtitleId: 'sub_zh',
          position: const Duration(seconds: 11),
        ),
        cues: null,
      );
      final learn = EvTvLearningController.of(h.ctrl);
      h.panel.emit(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_en',
        cues: null,
        secondaryCues: [
          SubtitleCue(id: 'zh1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: '天亮之前，我们必须越过那道山脊'),
        ],
      ));
      h.session.emit(_snap(
        selectedSubtitleId: 'sub_en',
        secondarySubtitleId: 'sub_zh',
        position: const Duration(seconds: 11),
        liveNativeSubtitle: const LiveNativeSubtitleCue(
          id: 'live1',
          start: Duration(seconds: 10),
          end: Duration(seconds: 14),
          primaryText: 'We must cross that ridge before dawn.',
        ),
      ));
      await tester.pump();

      expect(learn.displayCue.value?.foreignText, 'We must cross that ridge before dawn.');
      expect(learn.displayCue.value?.translation, '天亮之前，我们必须越过那道山脊');
    });

    testWidgets('C7.1.5 late-arriving secondaryCues backfills translation onto existing liveNativeSubtitle', (tester) async {
      final h = await _mountPlayer(
        tester,
        initialLearningMode: true,
        initialSnap: _snap(
          selectedSubtitleId: 'sub_en',
          secondarySubtitleId: 'sub_zh',
          position: const Duration(seconds: 11),
          liveNativeSubtitle: const LiveNativeSubtitleCue(
            id: 'live1',
            start: Duration(seconds: 10),
            end: Duration(seconds: 14),
            primaryText: 'We must cross that ridge before dawn.',
          ),
        ),
        cues: null,
      );
      final learn = EvTvLearningController.of(h.ctrl);
      expect(learn.displayCue.value?.foreignText, 'We must cross that ridge before dawn.');
      expect(learn.displayCue.value?.translation, isNull);

      h.panel.emit(const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'sub_en',
        cues: null,
        secondaryCues: [
          SubtitleCue(id: 'zh1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: '天亮之前，我们必须越过那道山脊'),
        ],
      ));
      await tester.pump();

      expect(learn.displayCue.value?.foreignText, 'We must cross that ridge before dawn.');
      expect(learn.displayCue.value?.translation, '天亮之前，我们必须越过那道山脊');
      expect(learn.cues.value.first.translation, '天亮之前，我们必须越过那道山脊');
    });

    testWidgets('C7.1.6 vocab from bottomPopup(learn) hides top bar & Back restores popup', (tester) async {
      final h = await _mountPlayer(tester, cues: _enCues(), vocab: [_sampleVocab()], initialLearningMode: true);
      expect(h.ctrl.open(const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn)), isTrue);
      await tester.pumpAndSettle();
      EvTvLearningController.of(h.ctrl).openVocab();
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.modal(EvTvModalKind.dict));
      expect(h.session.snapshot.phase, PlaybackPhase.paused);
      expect(h.learning.fastLookups, isEmpty);
      expect(find.byKey(const Key('ev_tv_player_top_bar')), findsNothing);
      expect(find.byKey(const Key('ev_tv_player_title')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.ctrl.surface.value, const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn));
      expect(h.session.snapshot.phase, PlaybackPhase.playing);
    });

    testWidgets('C7.1.7 exiting learningMode keeps native sub hidden for MIME subrip + null cues', (tester) async {
      final h = await _mountPlayer(tester, cues: null, initialSnap: _snap(selectedSubtitleId: 'sub_en',
        subtitleTracks: const [PlaybackTrack(id: 'sub_en', name: 'English', source: PlaybackTrackSource.embedded, language: 'en', format: 'application/x-subrip')]));
      h.ctrl.learningMode.value = true; await tester.pump();
      h.ctrl.learningMode.value = false; await tester.pump();
      expect(h.session.captureCalls.where((c) => !c.enabled || !c.hideNative), isEmpty);
    });
  });
}
