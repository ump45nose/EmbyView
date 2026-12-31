import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';

class _FakeLearning implements EmbyViewLearning {
  _FakeLearning([List<VocabEntry>? initial]) : _entries = [...?initial];
  final List<VocabEntry> _entries;
  EmbyViewFailure? aiFailure;
  Completer<WordLookupResult?>? delayedFast;
  Completer<void>? saveGate;
  bool missLocal = false;
  final _ctrl = StreamController<List<VocabEntry>>.broadcast(sync: true);
  final List<String> fastLookups = [], aiLookups = [], spokenWords = [];
  final List<String> translated = [];
  Completer<String>? delayedTranslation;

  void _emit() {
    if (!_ctrl.isClosed) _ctrl.add(List.unmodifiable(_entries));
  }

  @override
  List<VocabEntry> get vocab => List.unmodifiable(_entries);
  @override
  Stream<List<VocabEntry>> get vocabChanges => _ctrl.stream;
  @override
  Future<void> load() async {}
  @override
  bool containsWord(String word, {String? itemId}) =>
      findWord(word, itemId: itemId) != null;
  @override
  VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    return _entries
        .where(
          (e) =>
              e.normalizedWord == norm &&
              (itemId == null || e.itemId == itemId),
        )
        .firstOrNull;
  }

  @override
  Future<WordLookupResult?> lookupWordFast(
    String word, {
    String? language,
  }) async {
    fastLookups.add(word);
    if (delayedFast != null) return delayedFast!.future;
    if (missLocal) return null;
    final norm = normalizeLearningWord(word);
    return WordLookupResult(
      word: word,
      lemma: norm,
      phonetic: '/rɪdʒ/',
      partOfSpeech: 'n.',
      contextMeaning: '山脊线',
      commonMeaning: '山脊，山脉',
      isFastLocal: true,
      examTags: const [ExamTag.toefl, ExamTag.ielts],
      collins: 3,
      oxford3000: true,
      frequencyRank: 4120,
      forms: const [WordForm(label: '复数', form: 'ridges')],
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
    aiLookups.add(word);
    if (aiFailure != null) throw aiFailure!;
    return WordLookupResult(
      word: word,
      lemma: normalizeLearningWord(word),
      phonetic: '/rɪdʒ/',
      partOfSpeech: 'n.',
      contextMeaning: '指城北的分水岭防线',
      commonMeaning: '山脊，山脉',
      collocations: const ['cross a ridge', 'along the ridge'],
      synonyms: const ['crest', 'spine'],
      antonyms: const ['valley'],
    );
  }

  @override
  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  }) async {
    translated.add(sentence);
    return delayedTranslation?.future ?? '译文';
  }
  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) async {
    if (aiFailure != null) throw aiFailure!;
    return SentenceAnalysisResult(
      sentence: sentence,
      translation: translation ?? '',
      structure: 'We must + 动词原形表示强烈必要',
      keyPhrases: const [
        SentenceKeyPhrase(phrase: 'cross the ridge', meaning: '翻过山脊线'),
      ],
    );
  }

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) async {
    await saveGate?.future;
    _entries.removeWhere(
      (e) =>
          e.id == entry.id ||
          (e.itemId == entry.itemId &&
              e.normalizedWord == entry.normalizedWord),
    );
    _entries.insert(0, entry);
    _emit();
    return entry;
  }

  @override
  Future<void> updateVocab(
    String id,
    VocabEntry Function(VocabEntry) update,
  ) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _entries[i] = update(_entries[i]);
      _emit();
    }
  }

  @override
  Future<void> setMastered(String id, bool mastered) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _entries[i] = _entries[i].copyWith(mastered: mastered);
      _emit();
    }
  }

  @override
  Future<void> removeVocab(String id) async {
    _entries.removeWhere((e) => e.id == id);
    _emit();
  }

  @override
  Future<void> speak(String text, {String? language}) async {
    spokenWords.add(text);
  }

  @override
  Future<void> stopSpeaking() async {}
  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) => '';
  @override
  String exportMarkdown(Iterable<VocabEntry> entries) => '';
  @override
  Future<void> close() async {
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

const cue = BilingualCue(
  id: 'c1',
  start: Duration(seconds: 10),
  end: Duration(seconds: 14),
  foreignText: 'Cross that ridge now.',
  translation: '翻过山脊',
);
const cue2 = BilingualCue(
  id: 'c2',
  start: Duration(seconds: 15),
  end: Duration(seconds: 19),
  foreignText: 'Do not look back.',
  translation: '不要回头',
);

class _Session implements PlaybackSession {
  final events = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final calls = <String>[];
  Completer<void>? delayPause, delaySecondary;
  bool failSeek = false;
  @override
  PlaybackSnapshot snapshot = const PlaybackSnapshot(
    generation: 1,
    target: PlayTarget(itemId: 'film1'),
    phase: PlaybackPhase.playing,
    position: Duration(seconds: 11),
  );
  @override
  Stream<PlaybackSnapshot> get changes => events.stream;
  void emit(
    int seconds, {
    int gen = 1,
    PlaybackPhase phase = PlaybackPhase.playing,
  }) {
    snapshot = PlaybackSnapshot(
      generation: gen,
      target: PlayTarget(itemId: 'film$gen'),
      phase: phase,
      position: Duration(seconds: seconds),
    );
    events.add(snapshot);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    if (failSeek) throw StateError('failed');
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    await delayPause?.future;
  }

  @override
  Future<void> resume() async {
    calls.add('resume');
  }

  @override
  Future<void> selectSecondarySubtitle(String? id) async {
    calls.add('secondary:$id');
    await delaySecondary?.future;
  }

  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async {
    calls.add('capture:$enabled:$hideNative');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Prefs implements EmbyViewPreferences {
  bool autoSave = false;
  @override
  LocalPreferences get current =>
      LocalPreferences(learningAutoSaveWord: autoSave);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Panel implements SubtitlePanel {
  final events = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  @override
  SubtitleSnapshot snapshot = const SubtitleSnapshot(
    generation: 1,
    cues: [
      SubtitleCue(
        id: 'c1',
        start: Duration(seconds: 10),
        end: Duration(seconds: 14),
        text: 'Cross that ridge now.\n翻过山脊',
      ),
      SubtitleCue(
        id: 'c2',
        start: Duration(seconds: 15),
        end: Duration(seconds: 19),
        text: 'Do not look back.\n不要回头',
      ),
    ],
  );
  @override
  Stream<SubtitleSnapshot> get changes => events.stream;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _HangingCapture implements ClipCapturer {
  final started = Completer<void>();
  final gate = Completer<Uint8List?>();
  @override
  Future<Uint8List?> capture({required Duration start, required Duration end}) {
    started.complete();
    return gate.future;
  }
}

class _CapabilityLearning extends _FakeLearning implements VocabSyncCapability {
  final statuses = StreamController<VocabSyncStatus>.broadcast(sync: true);
  @override
  VocabSyncStatus currentSyncStatus = const VocabSyncStatus(
    VocabSyncState.localOnly,
  );
  @override
  Stream<VocabSyncStatus> get syncStatus => statuses.stream;
  final clips = <String, Uint8List>{};
  @override
  Future<String> writeClip(String id, Uint8List bytes) async {
    final file = '$id.m4a';
    clips[file] = bytes;
    return file;
  }

  @override
  Future<Uint8List> readClip(String file) async => clips[file]!;
  @override
  Future<void> close() async {
    await statuses.close();
    await super.close();
  }
}

class _Capture implements ClipCapturer {
  final ranges = <(Duration, Duration)>[];
  bool missing = false, failed = false;
  @override
  Future<Uint8List?> capture({
    required Duration start,
    required Duration end,
  }) async {
    ranges.add((start, end));
    if (failed) throw StateError('capture failed');
    return missing ? null : Uint8List.fromList([1, 2, 3]);
  }
}

class _Voice implements VoiceInput {
  final stream = StreamController<VoiceSnapshot>.broadcast(sync: true);
  @override
  VoiceSnapshot snapshot = const VoiceSnapshot();
  @override
  Stream<VoiceSnapshot> get changes => stream.stream;
  String? locale;
  int cancellations = 0;
  void emit(VoiceSnapshot next) {
    snapshot = next;
    stream.add(next);
  }

  @override
  Future<void> start({String? localeId}) async {
    locale = localeId;
  }

  @override
  Future<void> cancel() async {
    cancellations++;
  }

  @override
  Future<void> stop() async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> flush() => Future<void>.delayed(Duration.zero);
void main() {
  late LearningLogic logic;
  late _Session session;
  late _Panel panel;
  late _FakeLearning service;
  late _Capture capture;
  late _Prefs prefs;
  late _Voice voice;
  late StreamController<VocabSyncStatus> sync;
  late List<String> written;
  bool writerFails = false;
  bool writerEnabled = false;
  setUp(() {
    session = _Session();
    panel = _Panel();
    service = _FakeLearning();
    capture = _Capture();
    prefs = _Prefs();
    voice = _Voice();
    sync = StreamController<VocabSyncStatus>.broadcast(sync: true);
    written = [];
    writerFails = writerEnabled = false;
    logic = LearningLogic(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        learning: service,
        voice: voice,
      ),
      session: session,
      subtitlePanel: panel,
      clipCapturer: capture,
      clipWriter: (id, bytes) async {
        if (!writerEnabled || writerFails) throw StateError('NAS unavailable');
        expect(service.vocab.any((e) => e.id == id && e.clip == null), true);
        expect(bytes, [1, 2, 3]);
        written.add(id);
        return '$id.m4a';
      },
      syncStatus: sync.stream,
      currentSyncStatus: const VocabSyncStatus(VocabSyncState.localOnly),
    );
    logic.setEnabled(true);
  });
  tearDown(() async {
    logic.dispose();
    await session.events.close();
    await panel.events.close();
    await service.close();
    await voice.stream.close();
    await sync.close();
  });
  test('C4.7.1 follow, previous replay, next, loop and end pause', () async {
    expect(logic.state.activeCue?.foreignText, cue.foreignText);
    session.emit(12);
    logic.jumpPreviousCue();
    expect(session.calls, contains('seek:10000'));
    logic.jumpNextCue();
    expect(session.calls, contains('seek:15000'));
    session.emit(16);
    logic.toggleLoopCurrent();
    session.emit(19);
    expect(session.calls.last, 'seek:15000');
    logic.toggleLoopCurrent();
    logic.toggleAutoPause();
    session.emit(16);
    session.emit(19);
    expect(session.calls.last, 'pause');
  });
  test('C4.7.2 immutable masking and peek resets on cue change', () {
    final old = logic.state;
    logic.setMaskMode(LearningMaskMode.foreignOnly);
    logic.setPeeking(true);
    expect(logic.state.peeking, true);
    expect(old.maskMode, LearningMaskMode.bilingual);
    session.emit(16);
    expect(logic.state.peeking, false);
  });
  test('C4.7.3 local and AI lookup, spoken word, pause and resume', () async {
    await logic.lookupWordInCue('ridge', cue);
    await flush();
    expect(logic.state.wordResult?.lemma, 'ridge');
    expect(logic.state.aiSupplement, isNotNull);
    expect(session.calls, contains('pause'));
    logic.closeLookup(exitWordFocusToo: true);
    await flush();
    expect(session.calls, contains('resume'));
    await logic.lookupSpokenWord('back');
    expect(logic.state.selectedWord, 'back');
  });
  test('C4.7.4 save and toggle by current item', () async {
    await logic.lookupWordInCue('ridge', cue);
    await logic.saveCurrentWord();
    expect(logic.state.vocab.single.word, 'ridge');
    expect(logic.state.vocab.single.clip, isNull);
    await logic.saveCurrentWord();
    expect(logic.state.vocab, isEmpty);
  });
  test('C4.7.5 notebook pauses and restores, deletion', () async {
    await logic.openNotebook();
    expect(logic.state.notebookOpen, true);
    expect(session.calls.last, 'pause');
    await logic.closeNotebook();
    expect(session.calls.last, 'resume');
    await logic.lookupWordInCue('ridge', cue);
    await logic.saveCurrentWord();
    await logic.removeVocabEntry(logic.state.vocab.single);
    expect(logic.state.vocab, isEmpty);
  });
  test('C4.7.6 generation, disable and dispose reset', () async {
    await logic.lookupWordInCue('ridge', cue);
    logic.toggleLoopCurrent();
    session.emit(0, gen: 2);
    expect(logic.state.cues, isEmpty);
    expect(logic.state.selectedWord, isNull);
    expect(logic.state.loopingCue, isNull);
    logic.setEnabled(false);
    expect(logic.state.enabled, false);
    logic.dispose();
    expect(session.events.hasListener, false);
    expect(panel.events.hasListener, false);
  });

  test('C4.7.1 TV offset controls seek and native paired text', () async {
    logic.setSubtitleOffset(const Duration(seconds: 2));
    session.emit(13);
    expect(logic.state.activeCue?.foreignText, cue.foreignText);
    await logic.repeatCurrentCue();
    expect(session.calls.last, 'seek:12000');
    expect(logic.state.notice, '重播本句 · 0:10');
    await logic.jumpNextCue();
    expect(session.calls.last, 'seek:17000');
    expect(logic.state.notice, '下一句 · 0:15');
    await logic.jumpPreviousCue();
    expect(session.calls.last, 'seek:12000');
    expect(logic.state.notice, '上一句 · 0:10');
    await logic.jumpToCueById('c2');
    expect(session.calls.last, 'seek:17000');
    expect(logic.state.notice, '跳转台词 · 0:15');
    const en = PlaybackTrack(
      id: 'en',
      name: 'English',
      language: 'en',
      source: PlaybackTrackSource.embedded,
    );
    const zh = PlaybackTrack(
      id: 'zh',
      name: 'Chinese',
      language: 'zh',
      source: PlaybackTrackSource.embedded,
    );
    panel.snapshot = const SubtitleSnapshot(
      generation: 2,
      secondaryCues: [
        SubtitleCue(
          id: 'zh1',
          start: Duration(seconds: 10),
          end: Duration(seconds: 14),
          text: '翻过山脊',
        ),
      ],
    );
    session.snapshot = const PlaybackSnapshot(
      generation: 2,
      target: PlayTarget(itemId: 'new'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 13),
      subtitleTracks: [en, zh],
      selectedSubtitleId: 'en',
      secondarySubtitleId: 'zh',
      liveNativeSubtitle: LiveNativeSubtitleCue(
        id: 'n',
        start: Duration(seconds: 10),
        end: Duration(seconds: 14),
        primaryText: 'Cross that ridge now.',
      ),
    );
    session.events.add(session.snapshot);
    expect(logic.state.activeCue?.foreignText, cue.foreignText);
    expect(logic.state.activeCue?.translation, cue.translation);
  });
  group('two tracks, only one with a full document', () {
    PlaybackTrack track(String id, String lang, PlaybackTrackSource source) =>
        PlaybackTrack(id: id, name: id, language: lang, source: source);
    void play({
      required PlaybackTrack primary,
      required PlaybackTrack secondary,
      required String? primaryText,
      required String? secondaryText,
    }) {
      session.snapshot = PlaybackSnapshot(
        generation: 2,
        target: const PlayTarget(itemId: 'new'),
        phase: PlaybackPhase.playing,
        position: const Duration(seconds: 11),
        subtitleTracks: [primary, secondary],
        selectedSubtitleId: primary.id,
        secondarySubtitleId: secondary.id,
        liveNativeSubtitle: LiveNativeSubtitleCue(
          id: 'n',
          start: const Duration(seconds: 10),
          end: const Duration(seconds: 14),
          primaryText: primaryText,
          secondaryText: secondaryText,
        ),
      );
      session.events.add(session.snapshot);
    }

    test('an embedded primary stays visible beside an external second track', () {
      panel.snapshot = const SubtitleSnapshot(
        generation: 2,
        secondaryCues: [
          SubtitleCue(id: 's1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: '副字幕'),
        ],
      );
      play(
        primary: track('a', 'chi', PlaybackTrackSource.embedded),
        secondary: track('b', 'zh', PlaybackTrackSource.embyExternal),
        primaryText: '主字幕',
        secondaryText: '副字幕',
      );
      expect(logic.state.activeCue?.foreignText, '主字幕');
      expect(logic.state.activeCue?.translation, '副字幕');

      play(
        primary: track('a', 'chi', PlaybackTrackSource.embedded),
        secondary: track('b', 'zh', PlaybackTrackSource.embyExternal),
        primaryText: '只有主字幕',
        secondaryText: null,
      );
      expect(logic.state.activeCue?.foreignText, '只有主字幕');
    });

    test('a foreign document keeps its sentence list and takes the embedded Chinese line', () {
      panel.snapshot = const SubtitleSnapshot(
        generation: 2,
        cues: [
          SubtitleCue(id: 'e1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Cross that ridge.'),
          SubtitleCue(id: 'e2', start: Duration(seconds: 20), end: Duration(seconds: 24), text: 'Go.'),
        ],
      );
      play(
        primary: track('a', 'en', PlaybackTrackSource.embyExternal),
        secondary: track('b', 'zh', PlaybackTrackSource.embedded),
        primaryText: 'Cross that ridge.',
        secondaryText: '翻过山脊',
      );
      expect(logic.state.cues, hasLength(2));
      expect(logic.state.activeCue?.foreignText, 'Cross that ridge.');
      expect(logic.state.activeCue?.translation, '翻过山脊');
    });
  });

  group('a ready-made Chinese track is never replaced by live translation', () {
    const en = PlaybackTrack(
      id: 'en', name: 'English', language: 'eng', format: 'subrip',
      source: PlaybackTrackSource.embedded, supportsSecondarySubtitle: true,
    );
    const zh = PlaybackTrack(
      id: 'zh', name: 'Chinese Simplified', language: 'chi', format: 'subrip',
      source: PlaybackTrackSource.embedded, supportsSecondarySubtitle: true,
    );
    // Longer than the 180 ms delay before a live translation request.
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 260));

    void play({
      int seconds = 11,
      String? primary = 'en',
      String? secondary = 'zh',
      List<PlaybackTrack> tracks = const [en, zh],
      (int, int, String?, String?)? line,
    }) {
      session.snapshot = PlaybackSnapshot(
        generation: 2,
        target: const PlayTarget(itemId: 'episode'),
        phase: PlaybackPhase.playing,
        position: Duration(seconds: seconds),
        subtitleTracks: tracks,
        selectedSubtitleId: primary,
        secondarySubtitleId: secondary,
        liveNativeSubtitle: line == null
            ? null
            : LiveNativeSubtitleCue(
                id: 'native_${line.$1}_${line.$2}',
                start: Duration(seconds: line.$1),
                end: Duration(seconds: line.$2),
                primaryText: line.$3,
                secondaryText: line.$4,
              ),
      );
      session.events.add(session.snapshot);
    }

    void expectNoTranslation() {
      expect(service.translated, isEmpty);
      expect(logic.state.translatingCurrentCue, isFalse);
    }

    setUp(() {
      panel.snapshot = const SubtitleSnapshot(generation: 2);
      // Keeps a request in flight, as a slow translation service would.
      service.delayedTranslation = Completer<String>();
    });

    const ass = PlaybackTrack(
      id: 'ass', name: '中文特效', language: 'zh', format: 'ass',
      source: PlaybackTrackSource.embedded,
    );
    const pgs = PlaybackTrack(
      id: 'pgs', name: '中文图片', language: 'zh', format: 'pgssub',
      source: PlaybackTrackSource.embedded,
    );

    test('auto pair skips unsupported tracks and waits for the active track', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null, tracks: const [en, ass, pgs, zh]);
      expect(session.calls.where((c) => c.startsWith('secondary:')), ['secondary:zh']);
      expect(logic.state.notice, isNot(contains('已自动组合')));
      play();
      expect(logic.state.notice, isNot(contains('已自动组合')));
      session.delaySecondary!.complete();
      await flush();
      expect(logic.state.notice, isNot(contains('已自动组合')));
      play(line: (10, 14, null, '翻过山脊'));
      expect(logic.state.notice, isNot(contains('已自动组合')));
      play(line: (10, 14, 'Cross that ridge.', '翻过山脊'));
      expect(logic.state.notice, '已自动组合双语字幕：Chinese Simplified');
      final revision = logic.state.noticeRevision;
      play(line: (15, 18, 'Go.', '走吧。'));
      expect(logic.state.noticeRevision, revision);
    });

    test('auto pair ignores stale native dialogue after a seek while selection completes', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null);
      play(line: (10, 14, 'Before seeking.', '拖动前。'));
      await session.seek(const Duration(seconds: 75));
      play(seconds: 75, line: (10, 14, 'Before seeking.', '拖动前。'));
      session.delaySecondary!.complete();
      await flush();
      expect(logic.state.notice, isNot(contains('已自动组合')));
      play(seconds: 75, line: (80, 84, 'A later line.', '下一句。'));
      expect(logic.state.notice, isNot(contains('已自动组合')));
      play(seconds: 75, line: (74, 78, 'After seeking.', '拖动后。'));
      expect(logic.state.notice, contains('已自动组合'));
    });

    test('auto pair waits for the current interval with an offset and an open native cue', () async {
      logic.setSubtitleOffset(const Duration(seconds: 2));
      session.delaySecondary = Completer<void>();
      play(secondary: null);
      play();
      session.delaySecondary!.complete();
      await flush();
      // At the end of the old interval (14 s + 2 s), do not reuse that line.
      play(seconds: 16, line: (10, 14, 'Before.', '上一句。'));
      expect(logic.state.notice, isNot(contains('已自动组合')));
      // Media3 reports an initial point before it learns the end of a cue.
      play(seconds: 16, line: (14, 14, 'Now.', '这一句。'));
      expect(logic.state.notice, contains('已自动组合'));
    });

    test('auto pair accepts matching document text and ignores other tracks', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null);
      play();
      session.delaySecondary!.complete();
      await flush();
      for (final id in ['old', 'zh']) {
        panel.snapshot = SubtitleSnapshot(
          generation: 2, selectedTrackId: 'en', secondaryTrackId: id,
          cues: const [
            SubtitleCue(id: 'e', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Hello'),
          ],
          secondaryCues: const [
            SubtitleCue(id: 'z', start: Duration(seconds: 10), end: Duration(seconds: 14), text: '你好'),
          ],
        );
        play(seconds: 5);
        expect(logic.state.notice, isNot(contains('已自动组合')));
        play();
        expect(logic.state.notice?.contains('已自动组合') == true, id == 'zh');
      }
    });

    test('clearing the selected pair cancels a pending notice', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null);
      play();
      session.delaySecondary!.complete();
      await flush();
      play(secondary: null);
      play(line: (10, 14, 'Go.', '走吧。'));
      expect(logic.state.notice, isNot(contains('已自动组合')));
    });

    test('auto pair reports unavailable tracks once without selecting them', () async {
      play(secondary: null, tracks: const [en, ass, pgs]);
      await flush();
      expect(session.calls.where((c) => c.startsWith('secondary:')), isEmpty);
      expect(logic.state.notice, contains('没有可叠加'));
      final revision = logic.state.noticeRevision;
      play(secondary: null, tracks: const [en, ass, pgs]);
      await flush();
      expect(logic.state.noticeRevision, revision);
    });

    for (final outcome in ['ignored', 'disabled', 'failed', 'switched']) {
      test('auto pair never claims success when $outcome', () async {
        final messages = <String?>[];
        logic.addListener(() => messages.add(logic.state.notice));
        session.delaySecondary = Completer<void>();
        play(secondary: null);
        if (outcome == 'disabled') {
          logic.setEnabled(false);
          play();
        }
        if (outcome == 'switched') session.emit(10, gen: 3);
        if (outcome == 'failed') {
          session.delaySecondary!.completeError(const EmbyViewFailure('无法叠加'));
        } else {
          session.delaySecondary!.complete();
        }
        await flush();
        expect(messages.whereType<String>().where((m) => m.contains('已自动组合')), isEmpty);
        if (outcome == 'failed') expect(logic.state.notice, '无法叠加');
      });
    }

    test('Chinese line that starts late', () async {
      play(line: (10, 14, 'Cross that ridge.', null));
      await settle();
      expect(logic.state.activeCue?.foreignText, 'Cross that ridge.');
      expectNoTranslation();
      play(line: (10, 14, 'Cross that ridge.', '翻过山脊'));
      expect(logic.state.activeCue?.translation, '翻过山脊');
    });

    test('Chinese line that ends early stays with its sentence', () async {
      play(line: (10, 14, 'Cross that ridge.', '翻过山脊'));
      play(seconds: 13, line: (10, 14, 'Cross that ridge.', null));
      await settle();
      expect(logic.state.activeCue?.translation, '翻过山脊');
      expectNoTranslation();
    });

    test('previous Chinese line lingering over the next sentence is not kept', () async {
      play(line: (10, 14, 'Cross that ridge.', '翻过山脊'));
      play(seconds: 15, line: (15, 19, '[owl hoots]', '翻过山脊'));
      play(seconds: 16, line: (15, 19, '[owl hoots]', null));
      await settle();
      expect(logic.state.activeCue?.foreignText, '[owl hoots]');
      expect(logic.state.activeCue?.translation, isNull);
      expectNoTranslation();
    });

    test('sentence without a Chinese counterpart in two loaded documents', () async {
      panel.snapshot = const SubtitleSnapshot(
        generation: 2,
        cues: [
          SubtitleCue(id: 'e1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: '[owl hoots]'),
          SubtitleCue(id: 'e2', start: Duration(seconds: 20), end: Duration(seconds: 24), text: 'Go.'),
        ],
        secondaryCues: [
          SubtitleCue(id: 'z2', start: Duration(seconds: 20), end: Duration(seconds: 24), text: '走吧。'),
        ],
      );
      play();
      await settle();
      expect(logic.state.activeCue?.foreignText, '[owl hoots]');
      expectNoTranslation();
    });

    test('music notes and punctuation do not discredit a Chinese track', () async {
      for (final (i, mark) in ['♪', '…', '♫'].indexed) {
        play(seconds: 10 + i * 3, line: (10 + i * 3, 12 + i * 3, mark, mark));
      }
      play(seconds: 21, line: (20, 24, 'Walk.', null));
      await settle();
      expectNoTranslation();
    });

    test('two loaded documents whose times never line up', () async {
      panel.snapshot = const SubtitleSnapshot(
        generation: 2,
        cues: [SubtitleCue(id: 'e', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Go.')],
        secondaryCues: [SubtitleCue(id: 'z', start: Duration(seconds: 60), end: Duration(seconds: 64), text: '走吧。')],
      );
      play();
      await settle();
      expect(logic.state.activeCue?.foreignText, 'Go.');
      expectNoTranslation();
    });

    test('a repeated short sentence does not inherit the earlier Chinese line', () async {
      play(line: (10, 11, 'Go!', '走！'));
      play(seconds: 12, line: (12, 14, 'Go!', null));
      await settle();
      expect(logic.state.activeCue?.foreignText, 'Go!');
      expect(logic.state.activeCue?.translation, isNull);
      expectNoTranslation();
    });

    test('live translation resumes when switching on the Chinese track fails', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null, line: (10, 14, 'Cross that ridge.', null));
      await settle();
      expectNoTranslation();
      session.delaySecondary!.completeError(StateError('failed'));
      await settle();
      expect(service.translated, ['Cross that ridge.']);
    });

    group('finished AI subtitles', () {
      const ai = PlaybackTrack(
        id: 'ai', name: '中文', language: 'zh', format: 'srt', source: PlaybackTrackSource.ai,
      );
      // Saved AI subtitles carry the heard sentence and its Chinese line.
      const heard = [
        SubtitleCue(id: 'a1', start: Duration(seconds: 10), end: Duration(seconds: 14),
            text: 'Cross that ridge.', translation: '翻过山脊'),
        SubtitleCue(id: 'a2', start: Duration(seconds: 30), end: Duration(seconds: 34),
            text: 'Go.', translation: '走吧。'),
      ];

      test('use their Chinese line beside an online foreign track', () async {
        panel.snapshot = const SubtitleSnapshot(
          generation: 2,
          tracks: [SubtitleTrackState(trackId: 'ai', origin: SubtitleOrigin.ai)],
          secondaryCues: heard,
        );
        play(tracks: const [en, ai], secondary: 'ai', line: (10, 14, 'Cross that ridge.', null));
        await settle();
        expect(logic.state.activeCue?.translation, '翻过山脊');
        expectNoTranslation();
        play(seconds: 21, tracks: const [en, ai], secondary: 'ai', line: (20, 24, '[owl hoots]', null));
        await settle();
        expect(logic.state.activeCue?.translation, isNull);
        expectNoTranslation();
      });

      test('use their Chinese line beside a loaded foreign document', () async {
        panel.snapshot = const SubtitleSnapshot(
          generation: 2,
          cues: [
            SubtitleCue(id: 'e1', start: Duration(seconds: 10), end: Duration(seconds: 14), text: 'Cross that ridge.'),
            SubtitleCue(id: 'e2', start: Duration(seconds: 20), end: Duration(seconds: 24), text: '[owl hoots]'),
          ],
          tracks: [SubtitleTrackState(trackId: 'ai', origin: SubtitleOrigin.ai)],
          secondaryCues: heard,
        );
        play(tracks: const [en, ai], secondary: 'ai');
        await settle();
        expect(logic.state.activeCue?.translation, '翻过山脊');
        play(seconds: 21, tracks: const [en, ai], secondary: 'ai');
        await settle();
        expect(logic.state.activeCue?.translation, isNull);
        expectNoTranslation();
      });

      test('that stop halfway leave the rest to live translation', () async {
        panel.snapshot = const SubtitleSnapshot(
          generation: 2,
          tracks: [SubtitleTrackState(trackId: 'ai', origin: SubtitleOrigin.ai, isComplete: false)],
          secondaryCues: heard,
        );
        play(seconds: 51, tracks: const [en, ai], secondary: 'ai', line: (50, 54, 'Walk.', null));
        await settle();
        expect(service.translated, ['Walk.']);
      });
    });

    test('Chinese as primary, foreign as second track, and peeking', () async {
      play(primary: 'zh', secondary: 'en', line: (10, 14, null, 'Cross that ridge.'));
      await settle();
      expectNoTranslation();
      logic.setMaskMode(LearningMaskMode.foreignOnly);
      logic.setPeeking(true);
      expectNoTranslation();
    });

    test('while the matching Chinese track is still being switched on', () async {
      session.delaySecondary = Completer<void>();
      play(secondary: null, line: (10, 14, 'Cross that ridge.', null));
      expect(session.calls, contains('secondary:zh'));
      await settle();
      expectNoTranslation();
    });

    test('request already in flight is dropped once a Chinese track is chosen', () async {
      const other = PlaybackTrack(
        id: 'zh', name: 'Chinese Simplified', language: 'chi', format: 'subrip',
        source: PlaybackTrackSource.nas,
      );
      play(tracks: const [en], secondary: null, line: (10, 14, 'Cross that ridge.', null));
      await settle();
      expect(logic.state.translatingCurrentCue, isTrue);
      play(tracks: const [en, other], line: (10, 14, 'Cross that ridge.', null));
      expect(logic.state.translatingCurrentCue, isFalse);
      service.delayedTranslation!.complete('译文');
      await flush();
      expect(logic.state.activeCue?.translation, isNull);
    });

    test('live translation still serves tracks that cannot supply Chinese', () async {
      Future<void> translates(List<PlaybackTrack> tracks, String? secondary) async {
        service.translated.clear();
        play(primary: null, secondary: null, tracks: tracks);
        play(tracks: tracks, secondary: secondary, line: (10, 14, 'Line for $secondary', null));
        await settle();
        expect(service.translated, ['Line for $secondary']);
        expect(logic.state.translatingCurrentCue, isTrue);
      }

      await translates(const [en], null);
      const ai = PlaybackTrack(id: 'ai', name: '中文', language: 'zh', source: PlaybackTrackSource.ai);
      await translates(const [en, ai], 'ai');
      const forced = PlaybackTrack(
        id: 'forced', name: '中文', language: 'zh', isForced: true, source: PlaybackTrackSource.embedded,
      );
      await translates(const [en, forced], 'forced');
      const picture = PlaybackTrack(
        id: 'pgs', name: '中文', language: 'zh', format: 'pgssub', source: PlaybackTrackSource.embedded,
      );
      await translates(const [en, picture], 'pgs');
    });

    test('a Chinese label on a track that only repeats the foreign text does not block it', () async {
      // One line reported again and again is still one line.
      for (var end = 14; end < 18; end++) {
        play(line: (10, end, 'Line 0', 'Line 0'));
      }
      await settle();
      expectNoTranslation();
      for (var i = 1; i < 3; i++) {
        play(seconds: 10 + i * 5, line: (10 + i * 5, 14 + i * 5, 'Line $i', 'Line $i'));
      }
      await settle();
      expect(service.translated, ['Line 2']);
    });
  });

  test('mislabeled native track does not duplicate display cue or saved translation', () async {
    panel.snapshot = const SubtitleSnapshot(generation: 2);
    session.snapshot = const PlaybackSnapshot(
      generation: 2,
      target: PlayTarget(itemId: 'new'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      subtitleTracks: [
        PlaybackTrack(id: 'zh', name: 'Chinese Simplified', language: 'zh-CN',
            source: PlaybackTrackSource.embedded),
        PlaybackTrack(id: 'en', name: 'English', language: 'eng',
            source: PlaybackTrackSource.embedded),
      ],
      selectedSubtitleId: 'zh',
      secondarySubtitleId: 'en',
      liveNativeSubtitle: LiveNativeSubtitleCue(
        id: 'n', start: Duration(seconds: 10), end: Duration(seconds: 14),
        primaryText: r'{\an8}Cross that ridge\Nnow.',
        secondaryText: 'Cross that ridge now.',
      ),
    );
    session.events.add(session.snapshot);
    final active = logic.state.activeCue!;
    expect(active.foreignText, 'Cross that ridge now.');
    expect(active.translation, isNull);
    await logic.lookupWordInCue('ridge', active);
    await logic.saveCurrentWord();
    expect(logic.state.vocab.single.sentenceForeign, 'Cross that ridge now.');
    expect(logic.state.vocab.single.sentenceTranslation, isNull);
  });

  test('mislabeled native track keeps differing display text but does not save English translation', () async {
    panel.snapshot = const SubtitleSnapshot(generation: 2);
    session.snapshot = const PlaybackSnapshot(
      generation: 2,
      target: PlayTarget(itemId: 'new'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      subtitleTracks: [
        PlaybackTrack(id: 'zh', name: 'Chinese Simplified', language: 'zh-CN',
            source: PlaybackTrackSource.embedded),
        PlaybackTrack(id: 'en', name: 'English', language: 'eng',
            source: PlaybackTrackSource.embedded),
      ],
      selectedSubtitleId: 'zh',
      secondarySubtitleId: 'en',
      liveNativeSubtitle: LiveNativeSubtitleCue(
        id: 'n', start: Duration(seconds: 10), end: Duration(seconds: 14),
        primaryText: r'{\an8}Cross that ridge\Nnow, please.',
        secondaryText: 'Cross that ridge now.',
      ),
    );
    session.events.add(session.snapshot);
    final active = logic.state.activeCue!;
    expect(active.foreignText, 'Cross that ridge now.');
    expect(active.translation, contains('please.'));
    await logic.lookupWordInCue('ridge', active);
    await logic.saveCurrentWord();
    expect(logic.state.vocab.single.sentenceForeign, 'Cross that ridge now.');
    expect(logic.state.vocab.single.sentenceTranslation, isNull);
  });

  test('C4.7.3 AI errors preserve local result; explicit speech starts device input', () async {
    service.aiFailure = const EmbyViewFailure(
      'bad AI',
      code: 'learning_ai_credentials',
    );
    await logic.lookupWordInCue('ridge', cue);
    await flush();
    expect(logic.state.wordResult?.lemma, 'ridge');
    expect(logic.state.aiSupplementNote, contains('AI 未配置'));
    logic.closeLookup();
    await flush();
    logic.togglePauseOnLookup();
    session.calls.clear();
    await logic.openVoiceLookup();
    expect(voice.locale, 'en-US');
    voice.emit(
      const VoiceSnapshot(
        revision: 1,
        phase: VoicePhase.completed,
        finalText: 'ridge',
      ),
    );
    await flush();
    expect(logic.state.selectedWord, 'ridge');
    expect(logic.state.voiceLookupOpen, false);
    expect(session.calls, isNot(contains('pause')));
    service.aiFailure = null;
    await logic.requestAiExplain();
    expect(logic.state.aiSupplement, isNotNull);
    await logic.analyzeCueSentence(cue);
    expect(logic.state.sentenceResult, isNotNull);
    await logic.speak('ridge');
    expect(service.spokenWords, ['ridge']);
  });
  test(
    'C4.7.4 capture → write with stable id → update clip, and failure fallback',
    () async {
      writerEnabled = true;
      await logic.lookupWordInCue('ridge', cue);
      await logic.saveCurrentWord();
      await flush();
      final saved = logic.state.vocab.single;
      expect(capture.ranges.single, (
        const Duration(seconds: 9),
        const Duration(seconds: 15),
      ));
      expect(written, [saved.id]);
      expect(saved.clip, '${saved.id}.m4a');
      await logic.saveCurrentWord();
      expect(logic.state.vocab, isEmpty);
      capture.missing = true;
      await logic.saveCurrentWord();
      await flush();
      expect(logic.state.vocab.single.clip, isNull);
      await logic.saveCurrentWord();
      capture.missing = false;
      capture.failed = true;
      await logic.saveCurrentWord();
      await flush();
      expect(logic.state.vocab.single.clip, isNull);
      await logic.saveCurrentWord();
      capture.failed = false;
      writerFails = true;
      await logic.saveCurrentWord();
      await flush();
      expect(logic.state.vocab.single.clip, isNull);
      expect(written.length, 1);
    },
  );
  test(
    'C4.7.5 sync snapshots and originally paused notebook never resume',
    () async {
      expect(logic.state.syncStatus?.state, VocabSyncState.localOnly);
      final old = logic.state;
      sync.add(const VocabSyncStatus(VocabSyncState.failed, reason: 'offline'));
      expect(old.syncStatus?.state, VocabSyncState.localOnly);
      expect(logic.state.syncStatus?.reason, 'offline');
      session.emit(11, phase: PlaybackPhase.paused);
      session.calls.clear();
      await logic.openNotebook();
      await logic.closeNotebook();
      expect(session.calls, isEmpty);
    },
  );
  test(
    'C4.7.6 in-flight lookup and pending pause cannot affect new episode',
    () async {
      service.delayedFast = Completer<WordLookupResult?>();
      session.delayPause = Completer<void>();
      final pending = logic.lookupWordInCue('ridge', cue);
      logic.closeLookup();
      session.emit(0, gen: 2);
      service.delayedFast!.complete(null);
      session.delayPause!.complete();
      await pending;
      await flush();
      expect(logic.state.selectedWord, isNull);
      expect(logic.state.wordResult, isNull);
      expect(service.aiLookups, isEmpty);
      expect(session.calls, isNot(contains('resume')));
      int notifications = 0;
      logic.addListener(() => notifications++);
      logic.dispose();
      sync.add(const VocabSyncStatus(VocabSyncState.synced));
      session.emit(11, gen: 2);
      expect(notifications, 0);
      expect(sync.hasListener, false);
    },
  );

  test(
    'C4.7.4 Mac auto-save uses clip pipeline and per-item deduplication',
    () async {
      prefs.autoSave = true;
      writerEnabled = true;
      await logic.lookupWordInCue('ridge', cue);
      await flush();
      expect(logic.state.vocab.single.clip, isNotNull);
      await logic.lookupWordInCue('ridge', cue);
      expect(written.length, 1);
      expect(logic.state.vocab.length, 1);
      panel.snapshot = const SubtitleSnapshot(generation: 2);
      session.emit(11, gen: 2);
      await logic.lookupWordInCue('ridge', cue);
      await flush();
      expect(logic.state.vocab.length, 2);
      expect(written.length, 2);
    },
  );
  test('C4.7.4 absent clip capturer still saves', () async {
    logic.dispose();
    logic = LearningLogic(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        learning: service,
      ),
      session: session,
      subtitlePanel: panel,
      clipWriter: (id, bytes) async {
        fail('without capturer must not write');
      },
    );
    logic.setEnabled(true);
    await logic.lookupWordInCue('ridge', cue);
    await logic.saveCurrentWord();
    expect(logic.state.vocab.single.clip, isNull);
  });
  test('C4.7.6 closing learning discards delayed lookup, no late AI', () async {
    service.delayedFast = Completer<WordLookupResult?>();
    final pending = logic.lookupWordInCue('ridge', cue);
    logic.setEnabled(false);
    service.delayedFast!.complete(null);
    await pending;
    expect(logic.state.enabled, false);
    expect(logic.state.selectedWord, isNull);
    expect(logic.state.lookupLoading, false);
    expect(service.aiLookups, isEmpty);
    expect(session.calls, contains('capture:false:false'));
  });

  test(
    'C4.7.5 closing notebook waits for pause, change episode discards resume',
    () async {
      session.delayPause = Completer<void>();
      final opening = logic.openNotebook();
      final closing = logic.closeNotebook();
      expect(logic.state.notebookOpen, true);
      expect(session.calls, isNot(contains('resume')));
      session.emit(0, gen: 2);
      session.delayPause!.complete();
      await Future.wait([opening, closing]);
      expect(logic.state.notebookOpen, false);
      expect(session.calls, isNot(contains('resume')));
    },
  );

  test(
    'C4.7.3 manual resume via buffering clears lookup pause ownership',
    () async {
      await logic.lookupWordInCue('ridge', cue);
      session.emit(11, phase: PlaybackPhase.paused);
      session.emit(11, phase: PlaybackPhase.buffering);
      session.emit(11, phase: PlaybackPhase.playing);
      session.emit(11, phase: PlaybackPhase.paused);
      session.calls.clear();
      logic.closeLookup();
      await flush();
      expect(session.calls, isNot(contains('resume')));
    },
  );
  test(
    'C4.7.3 open card can pause again after playback resumes via buffering',
    () async {
      await logic.lookupWordInCue('ridge', cue);
      session.emit(11, phase: PlaybackPhase.paused);
      session.emit(11, phase: PlaybackPhase.buffering);
      session.emit(11, phase: PlaybackPhase.playing);
      session.calls.clear();
      await logic.lookupWordInCue('cross', cue);
      expect(session.calls, ['pause']);
      session.emit(11, phase: PlaybackPhase.paused);
      logic.closeLookup();
      await flush();
      expect(session.calls, ['pause', 'resume']);
    },
  );
  test(
    'C4.7.1 pending jump anchors rapid navigation and exact notices',
    () async {
      panel.snapshot = SubtitleSnapshot(
        generation: 1,
        cues: [
          ...panel.snapshot.cues!,
          const SubtitleCue(
            id: 'c3',
            start: Duration(seconds: 20),
            end: Duration(seconds: 24),
            text: 'Go now.\n走吧。',
          ),
        ],
      );
      panel.events.add(panel.snapshot);
      session.calls.clear();
      await logic.jumpPreviousCue();
      expect(logic.state.notice, '已经是第一句 · 0:10');
      session.emit(12);
      await logic.jumpPreviousCue();
      expect(logic.state.notice, '重播本句 · 0:10');
      session.calls.clear();
      await logic.jumpNextCue();
      expect(logic.state.activeCue?.id, 'c2');
      expect(logic.state.displayCue?.id, 'c2');
      expect(logic.state.notice, '下一句 · 0:15');
      // Stale position tick must not displace the requested cue.
      session.emit(12, phase: PlaybackPhase.buffering);
      expect(logic.state.activeCue?.id, 'c2');
      await logic.jumpNextCue();
      expect(logic.state.activeCue?.id, 'c3');
      expect(logic.state.notice, '下一句 · 0:20');
      await logic.jumpNextCue();
      expect(logic.state.notice, '已经是最后一句');
      expect(session.calls, ['seek:15000', 'seek:20000']);
      await logic.jumpPreviousCue();
      expect(logic.state.activeCue?.id, 'c2');
      expect(logic.state.notice, '上一句 · 0:15');
      await logic.repeatCurrentCue();
      expect(logic.state.notice, '重播本句 · 0:15');
      await logic.jumpToCueById('c1');
      expect(logic.state.notice, '跳转台词 · 0:10');
      session.emit(11);
      expect(logic.state.activeCue?.id, 'c1');
      session.emit(16);
      expect(logic.state.activeCue?.id, 'c2');
    },
  );
  test('C4.7.1 cue notice uses Mac hour formatting', () async {
    await logic.jumpToCue(
      const BilingualCue(
        id: 'later',
        start: Duration(hours: 1, minutes: 2, seconds: 3),
        end: Duration(hours: 1, minutes: 2, seconds: 6),
        foreignText: 'Later.',
      ),
    );
    expect(logic.state.notice, '跳转台词 · 1:02:03');
  });
  test(
    'C4.7.1 failed seek rolls pending cue back to actual position',
    () async {
      session.failSeek = true;
      await logic.jumpNextCue();
      expect(logic.state.activeCue?.id, 'c1');
      expect(logic.state.notice, '操作失败，请重试。');
      session.failSeek = false;
      await logic.jumpNextCue();
      expect(logic.state.activeCue?.id, 'c2');
    },
  );
  test('C4.7.2 Mac shortcut hint mapping and beginPeek', () {
    logic.dispose();
    logic = LearningLogic(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        learning: service,
      ),
      session: session,
      subtitlePanel: panel,
      shortcutLabels: const {
        ShortcutAction.learningPeek: 'P',
        ShortcutAction.toggleLearningMode: 'L',
      },
    );
    logic.beginPeek();
    expect(logic.state.maskMode, LearningMaskMode.foreignOnly);
    expect(logic.state.notice, '仅显示外语（按住 P 偷看中文）');
    logic.cycleMaskMode();
    expect(logic.state.notice, '盲听模式（按 P 偷看）');
    logic.cycleMaskMode();
    expect(logic.state.notice, '双语字幕');
    logic.cycleMaskMode();
    expect(logic.state.notice, '仅显示外语（按 P 偷看中文）');
  });
  test(
    'C4.7.6 setEnabled(false) allows next item auto-entry; toggle blocks it',
    () {
      logic.dispose();
      logic = LearningLogic(
        services: EmbyViewServices(
          preferences: prefs,
          accounts: _Accounts(),
          learning: service,
        ),
        session: session,
        subtitlePanel: panel,
        shortcutLabels: const {ShortcutAction.toggleLearningMode: 'L'},
      );
      void foreign(int gen) {
        session.snapshot = PlaybackSnapshot(
          generation: gen,
          target: PlayTarget(itemId: 'film$gen'),
          phase: PlaybackPhase.playing,
          subtitleTracks: const [
            PlaybackTrack(
              id: 'en',
              name: 'English',
              source: PlaybackTrackSource.embedded,
              language: 'en',
            ),
          ],
          selectedSubtitleId: 'en',
        );
        session.events.add(session.snapshot);
      }

      foreign(1);
      expect(logic.state.enabled, true);
      expect(logic.state.notice, '外语片已自动进入学习模式 · 按 L 退出');
      logic.setEnabled(false);
      foreign(1);
      expect(logic.state.enabled, false);
      foreign(2);
      expect(logic.state.enabled, true);
      logic.toggleEnabled();
      foreign(3);
      expect(logic.state.enabled, false);
    },
  );
  test(
    'C4.7.4 hanging capture cannot block confirmation, save marker or toggle',
    () async {
      logic.dispose();
      final hang = _HangingCapture();
      logic = LearningLogic(
        services: EmbyViewServices(
          preferences: prefs,
          accounts: _Accounts(),
          learning: service,
        ),
        session: session,
        subtitlePanel: panel,
        clipCapturer: hang,
        clipWriter: (id, bytes) async => '$id.m4a',
      );
      logic.setEnabled(true);
      await logic.lookupWordInCue('ridge', cue);
      await logic.saveCurrentWord().timeout(const Duration(seconds: 1));
      expect(logic.state.vocab.single.clip, isNull);
      expect(logic.state.notice, '已加入生词本「ridge」');
      expect(logic.state.savingWord, false);
      await hang.started.future.timeout(const Duration(seconds: 1));
      expect(hang.gate.isCompleted, false);
      await logic.saveCurrentWord().timeout(const Duration(seconds: 1));
      expect(logic.state.vocab, isEmpty);
      // The platform never completes capture; disposal must not wait either.
    },
  );
  test('C4.7.5 optional service capability supplies status and clip I/O without injection', () async {
    logic.dispose();
    final capability = _CapabilityLearning();
    addTearDown(capability.close);
    logic = LearningLogic(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        learning: capability,
      ),
      session: session,
      subtitlePanel: panel,
      clipCapturer: capture,
    );
    logic.setEnabled(true);
    expect(logic.state.syncStatus?.state, VocabSyncState.localOnly);
    capability.statuses.add(const VocabSyncStatus(VocabSyncState.pending));
    expect(logic.state.syncStatus?.state, VocabSyncState.pending);
    await logic.lookupWordInCue('ridge', cue);
    await logic.saveCurrentWord();
    await flush();
    final file = logic.state.vocab.single.clip!;
    expect(await capability.readClip(file), [1, 2, 3]);
    logic.dispose();
    expect(capability.statuses.hasListener, false);
  });

  test(
    'C4.7.4 hanging capture cannot block Mac auto-save or local lookup',
    () async {
      logic.dispose();
      final hang = _HangingCapture();
      prefs.autoSave = true;
      logic = LearningLogic(
        services: EmbyViewServices(
          preferences: prefs,
          accounts: _Accounts(),
          learning: service,
        ),
        session: session,
        subtitlePanel: panel,
        clipCapturer: hang,
        clipWriter: (id, bytes) async => '$id.m4a',
      );
      logic.setEnabled(true);
      await logic
          .lookupWordInCue('ridge', cue)
          .timeout(const Duration(seconds: 1));
      expect(logic.state.wordResult?.lemma, 'ridge');
      expect(logic.state.vocab.single.word, 'ridge');
      expect(logic.state.savingWord, false);
      await hang.started.future.timeout(const Duration(seconds: 1));
      expect(hang.gate.isCompleted, false);
    },
  );

  test('switching primary subtitle track discards stale in-flight lookup and AI results', () async {
    service.delayedFast = Completer<WordLookupResult?>();
    session.snapshot = const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'film1'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      subtitleTracks: [
        PlaybackTrack(
          id: 'en1',
          name: 'English 1',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
        PlaybackTrack(
          id: 'en2',
          name: 'English 2',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      selectedSubtitleId: 'en1',
    );
    session.events.add(session.snapshot);

    final pending = logic.lookupWordInCue('ridge', cue);
    session.snapshot = const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'film1'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      subtitleTracks: [
        PlaybackTrack(
          id: 'en1',
          name: 'English 1',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
        PlaybackTrack(
          id: 'en2',
          name: 'English 2',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      selectedSubtitleId: 'en2',
    );
    session.events.add(session.snapshot);

    service.delayedFast!.complete(
      const WordLookupResult(
        word: 'ridge',
        lemma: 'ridge',
        phonetic: '/rɪdʒ/',
        partOfSpeech: 'n.',
        contextMeaning: '山脊',
        commonMeaning: '山脊',
        isFastLocal: true,
      ),
    );
    await pending;
    await flush();

    expect(logic.state.selectedWord, isNull);
    expect(logic.state.wordResult, isNull);
    expect(service.aiLookups, isEmpty);
  });

  test('switching primary subtitle track during a word save does not leave the word stuck saving', () async {
    PlaybackSnapshot onTrack(String id) => PlaybackSnapshot(
      generation: 1,
      target: const PlayTarget(itemId: 'film1'),
      phase: PlaybackPhase.playing,
      position: const Duration(seconds: 11),
      subtitleTracks: const [
        PlaybackTrack(
          id: 'en1',
          name: 'English 1',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
        PlaybackTrack(
          id: 'en2',
          name: 'English 2',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      selectedSubtitleId: id,
    );
    session.snapshot = onTrack('en1');
    session.events.add(session.snapshot);
    await logic.lookupWordInCue('ridge', cue);
    await flush();

    service.saveGate = Completer<void>();
    final saving = logic.saveCurrentWord();
    await flush();
    expect(logic.state.savingWord, isTrue);
    session.snapshot = onTrack('en2');
    session.events.add(session.snapshot);
    service.saveGate!.complete();
    service.saveGate = null;
    await saving;
    await flush();
    expect(service.vocab.map((e) => e.normalizedWord), ['ridge']);

    await logic.lookupWordInCue('ridge', cue);
    await flush();
    expect(logic.state.savingWord, isFalse);
    await logic.saveCurrentWord();
    await flush();
    expect(service.vocab, isEmpty);
  });

  test('TV opt-out switches suppress unshown auto-enable, auto-pair, auto-translate and auto-AI requests', () async {
    logic.dispose();
    session.calls.clear();
    service.aiLookups.clear();
    session.snapshot = const PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(itemId: 'film1'),
      phase: PlaybackPhase.playing,
      position: Duration(seconds: 11),
      subtitleTracks: [
        PlaybackTrack(
          id: 'en',
          name: 'English',
          language: 'en',
          source: PlaybackTrackSource.embedded,
        ),
        PlaybackTrack(
          id: 'zh',
          name: '中文',
          language: 'zh',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      selectedSubtitleId: 'en',
    );
    logic = LearningLogic(
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        learning: service,
      ),
      session: session,
      subtitlePanel: panel,
      manageNativeCapture: false,
      autoEnableOnForeign: false,
      autoPairBilingualTrack: false,
      autoTranslateBilingual: false,
      autoAiSupplement: false,
    );
    expect(logic.state.enabled, isFalse);
    logic.setEnabled(true);
    expect(session.calls, isEmpty);

    await logic.lookupWordInCue('ridge', cue);
    await flush();
    expect(logic.state.wordResult?.lemma, 'ridge');
    expect(logic.state.aiSupplement, isNull);
    expect(service.aiLookups, isEmpty);

    // Explicit AI request still works on demand.
    await logic.requestAiExplain();
    expect(logic.state.aiSupplement, isNotNull);
    expect(service.aiLookups, ['ridge']);
  });
}
