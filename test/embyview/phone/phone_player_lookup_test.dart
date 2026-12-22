import 'dart:async';
import 'dart:io' show Directory, File;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/anki/anki_push_service.dart';
import 'package:moonfin/embyview/contracts/learning.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_clip_audio_player.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_system_bridge.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_player_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_preview.dart';

import 'shared_test_helpers.dart';

class _StubPlatformBridge extends PhonePlayerPlatformBridge {
  const _StubPlatformBridge();
  @override
  Future<void> enterLandscape() async {}
  @override
  Future<void> exitLandscape() async {}
  @override
  Future<double> getVolume() async => 0.5;
  @override
  Future<void> setVolume(double level) async {}
  @override
  Future<double> getBrightness() async => 0.5;
  @override
  Future<void> setBrightness(double level) async {}
  @override
  Future<void> resetBrightness() async {}
}

class _FakeSystemBridge implements PhonePlayerSystemBridge {
  final _pipCtrl = StreamController<bool>.broadcast();
  final _pipActionCtrl = StreamController<String>.broadcast();
  final _mediaActionCtrl = StreamController<String>.broadcast();
  bool _inPip = false;

  void emitPip(bool value) {
    _inPip = value;
    _pipCtrl.add(value);
  }

  @override
  bool get isInPiP => _inPip;
  @override
  Stream<bool> get onPiPChanged => _pipCtrl.stream;
  @override
  Stream<String> get onPiPAction => _pipActionCtrl.stream;
  @override
  Stream<String> get onMediaSessionAction => _mediaActionCtrl.stream;
  @override
  Stream<PhoneNetworkWaitingSnapshot> get onNetworkWaitingChanged =>
      const Stream.empty();
  @override
  Future<PhoneNetworkWaitingSnapshot?> readNetworkWaiting() async => null;
  @override
  Future<void> configureAutoPiP({
    required bool enabled,
    required bool isPlaying,
    required bool hasNext,
    Object? owner,
  }) async {}
  @override
  Future<bool> enterPiP({required bool isPlaying, required bool hasNext}) async =>
      true;
  @override
  Future<void> updatePiPActions({
    required bool isPlaying,
    required bool hasNext,
  }) async {}
  @override
  Future<void> updateNowPlayingMetadata({
    required String title,
    required String subtitle,
    String? artworkUrl,
    required bool hasNext,
    required bool hasPrevious,
  }) async {}
  @override
  void setAutoNextPermitGuard(
    FutureOr<bool> Function()? guard, {
    Object? owner,
  }) {}
  @override
  void clearAutoNextPermitGuard(Object? owner) {}
  @override
  void claimPermitOwnership(Object? owner) {}
  @override
  Future<void> setPhonePlaybackPermitState({
    required bool wifiOnly,
    required bool allowedOnce,
    required bool sessionClosed,
    Object? owner,
  }) async {}
  @override
  Future<void> clearPhonePlaybackPermitState(Object? owner) async {}

  Future<void> close() async {
    await _pipCtrl.close();
    await _pipActionCtrl.close();
    await _mediaActionCtrl.close();
  }
}

class _FakeSubtitlePanel implements SubtitlePanel {
  _FakeSubtitlePanel(this._snap);
  SubtitleSnapshot _snap;
  final _ctrl = StreamController<SubtitleSnapshot>.broadcast();

  @override
  SubtitleSnapshot get snapshot => _snap;
  @override
  Stream<SubtitleSnapshot> get changes => _ctrl.stream;
  @override
  Future<void> close() => _ctrl.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles(this.panel);
  final SubtitlePanel panel;
  @override
  bool get supportsLocalAsr => false;
  @override
  SubtitlePanel bind(PlaybackSession session) => panel;
  @override
  Future<void> close() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLearning implements EmbyViewLearning, VocabSyncCapability {
  final List<VocabEntry> _vocab = [];
  final _ctrl = StreamController<List<VocabEntry>>.broadcast();
  final _syncCtrl = StreamController<VocabSyncStatus>.broadcast();
  final List<String> spoken = [];
  final Map<String, Uint8List> storedClips = {};
  Completer<void>? saveGate;
  WordLookupResult? fastResult = const WordLookupResult(
    word: 'ridge',
    lemma: 'ridge',
    phonetic: '/rɪdʒ/',
    partOfSpeech: 'n.',
    commonMeaning: '山脊，山脉；狭长的隆起',
    contextMeaning: '',
    examTags: [ExamTag.toefl, ExamTag.ielts, ExamTag.cet6, ExamTag.ky],
    isFastLocal: true,
  );

  @override
  List<VocabEntry> get vocab => List.unmodifiable(_vocab);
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
    for (final e in _vocab) {
      if (e.deletedAt != null) continue;
      if (itemId != null && e.itemId != itemId) continue;
      if (normalizeLearningWord(e.word) == norm) return e;
    }
    return null;
  }

  @override
  Future<WordLookupResult?> lookupWordFast(
    String word, {
    String? language,
  }) async {
    if (normalizeLearningWord(word) == 'ridge') return fastResult;
    return WordLookupResult(
      word: word,
      lemma: word,
      phonetic: '',
      partOfSpeech: 'v.',
      commonMeaning: '$word 释义',
      contextMeaning: '',
      isFastLocal: true,
    );
  }

  @override
  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  }) async =>
      fastResult ??
      WordLookupResult(
        word: word,
        lemma: word,
        phonetic: '',
        partOfSpeech: '',
        commonMeaning: '释义',
        contextMeaning: '',
      );

  @override
  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  }) async => '';

  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) async =>
      const SentenceAnalysisResult(
        sentence: '',
        translation: '',
        structure: '',
      );

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) async {
    final gate = saveGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    _vocab.add(entry);
    _ctrl.add(vocab);
    return entry;
  }

  @override
  Future<void> updateVocab(
    String id,
    VocabEntry Function(VocabEntry) update,
  ) async {
    final i = _vocab.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _vocab[i] = update(_vocab[i]);
      _ctrl.add(vocab);
    }
  }

  @override
  Future<void> setMastered(String id, bool mastered) async {}

  @override
  Future<void> removeVocab(String id) async {
    _vocab.removeWhere((e) => e.id == id);
    _ctrl.add(vocab);
  }

  @override
  Future<void> speak(String text, {String? language}) async {
    spoken.add(text);
  }

  @override
  Future<void> stopSpeaking() async {}
  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) => '';
  @override
  String exportMarkdown(Iterable<VocabEntry> entries) => '';
  @override
  Stream<VocabSyncStatus> get syncStatus => _syncCtrl.stream;
  @override
  VocabSyncStatus get currentSyncStatus =>
      const VocabSyncStatus(VocabSyncState.synced);
  @override
  Future<String> writeClip(String entryId, Uint8List bytes) async {
    final name = '$entryId.m4a';
    storedClips[name] = bytes;
    return name;
  }
  @override
  Future<Uint8List> readClip(String fileName) async =>
      storedClips[fileName] ?? Uint8List(0);
  @override
  Future<void> close() async {
    await _syncCtrl.close();
    await _ctrl.close();
  }
}

class _FakeClipCapturer implements ClipCapturer {
  _FakeClipCapturer(this.bytes);
  Uint8List? bytes;
  int captureCalls = 0;
  final List<({Duration start, Duration end})> requests = [];

  @override
  Future<Uint8List?> capture({
    required Duration start,
    required Duration end,
  }) async {
    captureCalls++;
    requests.add((start: start, end: end));
    return bytes;
  }
}

class _FakeClipAudioPlayer implements PhoneClipAudioPlayer {
  final List<Uint8List> played = [];
  int prepareCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> prepare() async {
    prepareCalls++;
  }

  @override
  Future<void> play(Uint8List bytes) async {
    played.add(bytes);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _FakePlaybackSession implements PlaybackSession {
  _FakePlaybackSession(this._snap);
  PlaybackSnapshot _snap;
  final _ctrl = StreamController<PlaybackSnapshot>.broadcast();

  PlaybackSnapshot _clone({PlaybackPhase? phase, Duration? position}) =>
      PlaybackSnapshot(
        generation: _snap.generation,
        target: _snap.target,
        phase: phase ?? _snap.phase,
        position: position ?? _snap.position,
        duration: _snap.duration,
        selectedSubtitleId: _snap.selectedSubtitleId,
        subtitleOverlayId: _snap.subtitleOverlayId,
        subtitleTracks: _snap.subtitleTracks,
        audioTracks: _snap.audioTracks,
        selectedAudioId: _snap.selectedAudioId,
      );

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _ctrl.stream;
  @override
  Widget videoSurface({Key? key}) =>
      ColoredBox(key: key, color: const Color(0xFF000000));
  @override
  Future<void> pause() async {
    _snap = _clone(phase: PlaybackPhase.paused);
    _ctrl.add(_snap);
  }
  @override
  Future<void> resume() async {
    _snap = _clone(phase: PlaybackPhase.playing);
    _ctrl.add(_snap);
  }
  @override
  Future<void> seek(Duration position) async {
    _snap = _clone(position: position);
    _ctrl.add(_snap);
  }
  @override
  Future<void> seekBy(Duration delta) => seek(_snap.position + delta);
  @override
  Future<void> setLearningCapture({
    required bool enabled,
    bool hideNative = false,
  }) async {}
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> close() async {
    await _ctrl.close();
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('C6.5 预览路由 player/lookup、collected、denied 已注册且渲染正常', (
    tester,
  ) async {
    registerW31PlayerPreviews();
    for (final stateName in ['lookup', 'collected', 'denied']) {
      final entry = lookupPhonePreview('player', stateName);
      expect(entry, isNotNull, reason: 'player/$stateName should be registered');
      expect(entry!.landscape, isTrue);

      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EvPhonePreviewPage(
            page: 'player',
            stateName: stateName,
            themeName: 'cinema',
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);
      expect(find.text('ridge'), findsWidgets);
    }
  });

  Widget buildHarness({
    required _FakePlaybackSession session,
    required _FakeSubtitlePanel panel,
    required _FakeLearning learning,
    required _FakeSystemBridge systemBridge,
    required _FakeClipCapturer clipCapturer,
    required _FakeClipAudioPlayer clipAudioPlayer,
    required ValueNotifier<AnkiPushState> ankiState,
    Future<void> Function(bool)? onClipEnabled,
    Future<void> Function()? onClipDispose,
    Future<AnkiAvailability> Function()? onRequestAuth,
    Duration ankiPushOutcomeTimeout = const Duration(milliseconds: 120),
  }) {
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
      subtitles: _FakeSubtitles(panel),
      learning: learning,
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(844, 390)),
        child: PhonePlayerPage(
          session: session,
          services: services,
          platformBridge: const _StubPlatformBridge(),
          platformCoordinator: PhonePlayerPlatformCoordinator(),
          systemBridge: systemBridge,
          clipCapturer: clipCapturer,
          onClipCaptureEnabledChanged: onClipEnabled,
          onDisposeClipCapturer: onClipDispose,
          clipAudioPlayer: clipAudioPlayer,
          ankiPushState: ankiState,
          onRequestAnkiPermission: onRequestAuth,
          initialControlsVisible: false,
          collectFadeDelay: const Duration(milliseconds: 50),
          collectCapsuleDuration: const Duration(milliseconds: 200),
          ankiPushOutcomeTimeout: ankiPushOutcomeTimeout,
        ),
      ),
    );
  }

  _FakePlaybackSession makeEnglishSession() {
    return _FakePlaybackSession(
      PlaybackSnapshot(
        generation: 1,
        target: const PlayTarget(itemId: 'ep-1'),
        phase: PlaybackPhase.playing,
        position: const Duration(seconds: 12),
        duration: const Duration(minutes: 20),
        selectedSubtitleId: 'en_1',
        subtitleOverlayId: 'en_1',
        subtitleTracks: const [
          PlaybackTrack(
            id: 'en_1',
            name: 'English',
            language: 'eng',
            format: 'srt',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        audioTracks: const [
          PlaybackTrack(
            id: 'a_en',
            name: 'English',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        selectedAudioId: 'a_en',
      ),
    );
  }

  _FakeSubtitlePanel makeEnglishPanel() {
    return _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'en_1',
        cues: [
          SubtitleCue(
            id: 'cue-1',
            start: Duration(seconds: 10),
            end: Duration(seconds: 15),
            text: 'We must cross that ridge before reinforcements arrive.',
            translation: '我们必须在援军赶到前越过那道山脊。',
          ),
        ],
      ),
    );
  }

  testWidgets('点词查词暂停、隐藏手势、朗读、播原声、点空白关闭恢复播放，且同步启用截取', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(Uint8List.fromList([1, 2, 3, 4]));
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );
    final enabledEvents = <bool>[];
    var disposedCapturer = false;

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
        onClipEnabled: (v) async => enabledEvents.add(v),
        onClipDispose: () async => disposedCapturer = true,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Auto-enabled for English subtitles -> clip capturer enabled.
    expect(enabledEvents, contains(true));
    // Gesture layer is active before lookup.
    expect(find.byKey(const Key('phone_player_gesture_slot')), findsOneWidget);

    // Tap "ridge" (index 4: We=0, must=1, cross=2, that=3, ridge=4).
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump();
    await tester.pump();

    // Paused, paused HUD visible, lookup card visible, gesture layer disabled.
    expect(session.snapshot.phase, PlaybackPhase.paused);
    expect(find.byKey(const Key('phone_lookup_paused_hud')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);
    expect(find.byKey(const Key('phone_player_gesture_slot')), findsNothing);
    expect(find.byKey(const Key('phone_player_controls_slot')), findsNothing);
    expect(find.text('山脊，山脉；狭长的隆起'), findsOneWidget);
    expect(find.text('托福'), findsOneWidget);
    expect(find.text('雅思'), findsOneWidget);

    // Tap speak button.
    await tester.tap(find.byKey(const Key('phone_lookup_speak_btn')));
    await tester.pump();
    expect(learning.spoken, ['ridge']);

    // Tap original clip button -> plays captured bytes.
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played.length, 1);

    // Tap outside scrim -> closes lookup and resumes playback.
    await tester.tapAt(const Offset(100, 150));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);
    expect(session.snapshot.phase, PlaybackPhase.playing);

    // Unmount disposes capturer.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(disposedCapturer, isTrue);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('收词成功出绿色胶囊并自动淡出回播放；无原声片段时原声按钮禁用', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null); // No clip captured.
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump();
    await tester.pump();

    // Clip button is disabled when no clip captured.
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played, isEmpty);

    // Collect word -> card immediately shows 已收, capsule waits for push round.
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('已收'), findsOneWidget);
    expect(find.text('ridge → AnkiDroid'), findsNothing);

    // Push round runs: pushing true -> false with no error.
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: true,
      pendingCount: 1,
    );
    await tester.pump();
    expect(find.text('ridge → AnkiDroid'), findsNothing);

    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: false,
      pushedCount: 1,
      pendingCount: 0,
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('ridge → AnkiDroid'), findsOneWidget);

    // Wait for fade (50ms) + close (320ms) timers.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);
    expect(session.snapshot.phase, PlaybackPhase.playing);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('未授权出带「授权」按钮胶囊，点授权恢复；未装 AnkiDroid 出对应文案；进画中画关闭查词卡', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null);
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.notAuthorized),
    );
    var authCalls = 0;

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
        onRequestAuth: () async {
          authCalls++;
          ankiState.value = const AnkiPushState(
            availability: AnkiAvailability.available,
            pushing: true,
            pendingCount: 1,
          );
          ankiState.value = const AnkiPushState(
            availability: AnkiAvailability.available,
            pushing: false,
            pushedCount: 1,
            pendingCount: 0,
          );
          return AnkiAvailability.available;
        },
      ),
    );
    await tester.pump();
    await tester.pump();

    // Open lookup & collect while notAuthorized.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('已收 ridge · AnkiDroid 未授权'), findsOneWidget);
    expect(find.byKey(const Key('phone_collect_capsule_authorize')), findsOneWidget);
    // Card stays open while notAuthorized.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);

    // Tap authorize -> switches to pushed capsule and closes card.
    await tester.tap(find.byKey(const Key('phone_collect_capsule_authorize')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(authCalls, 1);
    expect(find.text('ridge → AnkiDroid'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);

    // Not installed copy.
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.notInstalled,
    );
    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // cross
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('已收 cross · 装 AnkiDroid 后自动推送'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));

    // Entering PiP closes lookup card.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_1'))); // must
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);
    systemBridge.emitPip(true);
    await tester.pump();
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 1：暂停在句中时原声按钮可用且 capture 的 end 等于暂停位置；不足 0.5 秒禁用；恢复后再查可截整句', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Cue is 10s..15s (full clip 9s..16s), paused mid-sentence at 12s.
    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(Uint8List.fromList([1, 2, 3, 4]));
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Tap "ridge" mid-sentence at position 12s -> capture(9s, 12s).
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump(const Duration(milliseconds: 10));

    expect(clipCapturer.requests.length, 1);
    expect(clipCapturer.requests.last.start, const Duration(seconds: 9));
    expect(clipCapturer.requests.last.end, const Duration(seconds: 12));

    // Original audio button is enabled and plays captured bytes.
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played.length, 1);

    // Close lookup, advance position past cue.end + 1s (17s), re-open lookup
    // on a cue at 10s..15s? Advance to 14.9s (still inside cue) -> re-captures up to 14.9s.
    await tester.tapAt(const Offset(100, 150));
    await tester.pump(const Duration(milliseconds: 10));
    await session.seek(const Duration(milliseconds: 14900));
    await tester.pump();

    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(clipCapturer.requests.length, 2);
    expect(clipCapturer.requests.last.start, const Duration(seconds: 9));
    expect(clipCapturer.requests.last.end, const Duration(milliseconds: 14900));

    // Close lookup and test < 0.5s guard: cue 0s..5s, position 300ms -> disabled.
    await tester.tapAt(const Offset(100, 150));
    await tester.pump(const Duration(milliseconds: 10));
    final shortPanel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'en_1',
        cues: [
          SubtitleCue(
            id: 'cue-short',
            start: Duration.zero,
            end: Duration(seconds: 5),
            text: 'Quick start ridge line.',
          ),
        ],
      ),
    );
    final shortSession = _FakePlaybackSession(
      PlaybackSnapshot(
        generation: 1,
        target: const PlayTarget(itemId: 'ep-short'),
        phase: PlaybackPhase.playing,
        position: const Duration(milliseconds: 300),
        duration: const Duration(minutes: 20),
        selectedSubtitleId: 'en_1',
        subtitleOverlayId: 'en_1',
        subtitleTracks: const [
          PlaybackTrack(
            id: 'en_1',
            name: 'English',
            language: 'eng',
            format: 'srt',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        audioTracks: const [
          PlaybackTrack(
            id: 'a_en',
            name: 'English',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        selectedAudioId: 'a_en',
      ),
    );
    final shortCapturer = _FakeClipCapturer(Uint8List.fromList([9, 8, 7]));
    final shortAudio = _FakeClipAudioPlayer();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(
      buildHarness(
        session: shortSession,
        panel: shortPanel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: shortCapturer,
        clipAudioPlayer: shortAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    expect(shortCapturer.requests, isEmpty);
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(shortAudio.played, isEmpty);

    await shortPanel.close();
    await shortSession.close();
    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 2 #1：播放中点词进画中画恢复播放；本来暂停时点词进画中画保持暂停', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null);
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Case A: playing -> tap word (pauses) -> enter PiP -> resumes playing.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(session.snapshot.phase, PlaybackPhase.paused);
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);

    systemBridge.emitPip(true);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);
    expect(session.snapshot.phase, PlaybackPhase.playing);

    // Leave PiP, pause explicitly, then tap word -> enter PiP -> stays paused.
    systemBridge.emitPip(false);
    await tester.pump();
    await session.pause();
    await tester.pump();
    expect(session.snapshot.phase, PlaybackPhase.paused);

    await tester.tap(find.byKey(const Key('phone_subtitle_word_4')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);

    systemBridge.emitPip(true);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);
    expect(session.snapshot.phase, PlaybackPhase.paused);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 2 #2：旧查词卡的异步收词/推送回调不干扰新打开的查词卡', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null);
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.notAuthorized),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Open card A ("ridge") and hold saveVocab mid-flight.
    learning.saveGate = Completer<void>();
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump();

    // Switch immediately to card B ("cross") before card A's save completes.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // cross
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('cross'), findsWidgets);

    // Complete card A's save -> must NOT show card A's capsule or close card B.
    learning.saveGate!.complete();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('已收 ridge · AnkiDroid 未授权'), findsNothing);
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);
    expect(find.text('cross'), findsWidgets);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 2 #3：收词推送失败与超时分别出对应胶囊，且查词卡已收状态不等推送', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null);
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
        ankiPushOutcomeTimeout: const Duration(milliseconds: 80),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Case A: push fails -> shows failure capsule without authorize button.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_4'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('已收'), findsOneWidget);
    expect(find.byKey(const Key('phone_collect_capsule_text')), findsNothing);

    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: true,
      pendingCount: 1,
    );
    await tester.pump();
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: false,
      pendingCount: 1,
      lastError: '部分生词推送失败，稍后重试',
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('已收 ridge · AnkiDroid 推送失败'), findsOneWidget);
    expect(find.byKey(const Key('phone_collect_capsule_authorize')), findsNothing);

    // Wait for fade + close.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);

    // Case B: push times out -> shows deferred capsule.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // cross
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('已收'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('已收 cross · 稍后推送到 AnkiDroid'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  test('返工 2 #6：MediaKitPhoneClipAudioPlayer.prepare 清空试听子目录残留文件', () async {
    final tempRoot = await Directory.systemTemp.createTemp('ev_r2_clip_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    });
    final stale = File('${tempRoot.path}/stale_old.m4a');
    await stale.writeAsBytes([1, 2, 3]);
    expect(await stale.exists(), isTrue);
    final realPlayer = MediaKitPhoneClipAudioPlayer(previewDirectory: tempRoot);
    await realPlayer.prepare();
    expect(await stale.exists(), isFalse);
    await realPlayer.dispose();
  });

  testWidgets('返工 2 #4/#5：后备片段仅同句复用、播放结束关查词卡', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // #4: Saved clip from a DIFFERENT sentence on the same item must NOT be reused.
    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final now = DateTime.now().toUtc();
    learning.storedClips['old_clip.m4a'] = Uint8List.fromList([7, 8, 9]);
    await learning.saveVocab(
      VocabEntry(
        id: 'ep-1_ridge_old',
        kind: VocabKind.word,
        word: 'ridge',
        meaning: '山脊',
        sentenceForeign: 'A completely different sentence with ridge.',
        itemId: 'ep-1',
        itemTitle: 'Ep 1',
        timestamp: const Duration(seconds: 3),
        createdAt: now,
        updatedAt: now,
        clip: 'old_clip.m4a',
      ),
    );
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null); // live capture returns null
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(clipAudio.prepareCalls, 1);

    await tester.tap(find.byKey(const Key('phone_subtitle_word_4'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played, isEmpty);

    // #5: PlaybackPhase.ended closes the lookup card.
    expect(find.byKey(const Key('phone_player_lookup_card')), findsOneWidget);
    session._snap = session._clone(phase: PlaybackPhase.ended);
    session._ctrl.add(session._snap);
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byKey(const Key('phone_player_lookup_card')), findsNothing);

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 3 #1：旧推送轮在跑时收词，忽略旧轮成功，等新轮失败出推送失败胶囊', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final session = makeEnglishSession();
    final panel = makeEnglishPanel();
    final learning = _FakeLearning();
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null);
    final clipAudio = _FakeClipAudioPlayer();
    // An older push round is already in progress before collecting this word.
    final ankiState = ValueNotifier(
      const AnkiPushState(
        availability: AnkiAvailability.available,
        pushing: true,
        pendingCount: 1,
      ),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
        ankiPushOutcomeTimeout: const Duration(seconds: 5),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('phone_subtitle_word_4'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('phone_lookup_collect_btn')));
    await tester.pump(const Duration(milliseconds: 10));

    // Card shows 已收 immediately, no capsule yet.
    expect(find.text('已收'), findsOneWidget);
    expect(find.byKey(const Key('phone_collect_capsule_text')), findsNothing);

    // Older round finishes successfully -> MUST NOT show success capsule.
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: false,
      pushedCount: 1,
      pendingCount: 0,
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('ridge → AnkiDroid'), findsNothing);
    expect(find.byKey(const Key('phone_collect_capsule_text')), findsNothing);

    // Next round (for this word) starts (false -> true) and fails.
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: true,
      pushedCount: 1,
      pendingCount: 1,
    );
    await tester.pump();
    ankiState.value = const AnkiPushState(
      availability: AnkiAvailability.available,
      pushing: false,
      pushedCount: 1,
      pendingCount: 1,
      lastError: 'AnkiDroid 推送失败，稍后重试',
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.text('已收 ridge · AnkiDroid 推送失败'), findsOneWidget);
    expect(find.text('ridge → AnkiDroid'), findsNothing);

    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 350));

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });

  testWidgets('返工 3 #2：可截范围不足 0.5 秒时不走后备保持禁用；足 0.5 秒且实时截不到时复用同句后备', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const sentence = 'Quick start ridge line.';
    final now = DateTime.now().toUtc();
    final learning = _FakeLearning();
    learning.storedClips['same_sentence.m4a'] = Uint8List.fromList([9, 8, 7, 6]);
    await learning.saveVocab(
      VocabEntry(
        id: 'ep-r3_ridge_1',
        kind: VocabKind.word,
        word: 'ridge',
        meaning: '山脊',
        sentenceForeign: sentence,
        itemId: 'ep-r3',
        itemTitle: 'Ep R3',
        timestamp: const Duration(seconds: 1),
        createdAt: now,
        updatedAt: now,
        clip: 'same_sentence.m4a',
      ),
    );

    final panel = _FakeSubtitlePanel(
      const SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'en_1',
        cues: [
          SubtitleCue(
            id: 'cue-r3',
            start: Duration.zero,
            end: Duration(seconds: 5),
            text: sentence,
          ),
        ],
      ),
    );
    final session = _FakePlaybackSession(
      PlaybackSnapshot(
        generation: 1,
        target: const PlayTarget(itemId: 'ep-r3'),
        phase: PlaybackPhase.playing,
        position: const Duration(milliseconds: 300), // < 0.5s
        duration: const Duration(minutes: 20),
        selectedSubtitleId: 'en_1',
        subtitleOverlayId: 'en_1',
        subtitleTracks: const [
          PlaybackTrack(
            id: 'en_1',
            name: 'English',
            language: 'eng',
            format: 'srt',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        audioTracks: const [
          PlaybackTrack(
            id: 'a1',
            name: 'English',
            language: 'eng',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        selectedAudioId: 'a1',
      ),
    );
    final systemBridge = _FakeSystemBridge();
    final clipCapturer = _FakeClipCapturer(null); // live capture returns null
    final clipAudio = _FakeClipAudioPlayer();
    final ankiState = ValueNotifier(
      const AnkiPushState(availability: AnkiAvailability.available),
    );

    await tester.pumpWidget(
      buildHarness(
        session: session,
        panel: panel,
        learning: learning,
        systemBridge: systemBridge,
        clipCapturer: clipCapturer,
        clipAudioPlayer: clipAudio,
        ankiState: ankiState,
      ),
    );
    await tester.pump();
    await tester.pump();

    // Case 1: capturable range is 300ms (< 0.5s) -> disabled, must NOT use fallback.
    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    expect(clipCapturer.requests, isEmpty);
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played, isEmpty);

    // Close lookup, advance to 2s (>= 0.5s), tap again -> live returns null -> uses same-sentence fallback.
    await tester.tapAt(const Offset(100, 150));
    await tester.pump(const Duration(milliseconds: 10));
    await session.seek(const Duration(seconds: 2));
    await tester.pump();

    await tester.tap(find.byKey(const Key('phone_subtitle_word_2'))); // ridge
    await tester.pump(const Duration(milliseconds: 10));
    expect(clipCapturer.requests.length, 1);
    await tester.tap(find.byKey(const Key('phone_lookup_clip_btn')));
    await tester.pump();
    expect(clipAudio.played.length, 1);
    expect(clipAudio.played.first, Uint8List.fromList([9, 8, 7, 6]));

    await systemBridge.close();
    await panel.close();
    await learning.close();
    await session.close();
  });
}
