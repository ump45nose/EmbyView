import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/learning.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/ui/phone/player/phone_player_page.dart';

import 'shared_test_helpers.dart';

const _foreign = 'We must cross that ridge.';
const _chinese = '我们必须越过那道山脊。';

class _Learning extends Fake implements EmbyViewLearning {
  @override
  List<VocabEntry> get vocab => const [];
  @override
  Stream<List<VocabEntry>> get vocabChanges => const Stream.empty();
  @override
  Future<void> load() async {}
  @override
  bool containsWord(String word, {String? itemId}) => false;
  @override
  VocabEntry? findWord(String word, {String? itemId}) => null;
  @override
  Future<WordLookupResult?> lookupWordFast(
    String word, {
    String? language,
  }) async => WordLookupResult(
    word: word,
    lemma: word,
    phonetic: '',
    partOfSpeech: 'n.',
    commonMeaning: '山脊',
    contextMeaning: '',
    isFastLocal: true,
  );
}

class _Panel extends Fake implements SubtitlePanel {
  _Panel(this.snapshot);
  @override
  final SubtitleSnapshot snapshot;
  @override
  Stream<SubtitleSnapshot> get changes => const Stream.empty();
  @override
  Future<void> close() async {}
}

class _Subtitles extends Fake implements EmbyViewSubtitles {
  _Subtitles(this.panel);
  final SubtitlePanel panel;
  @override
  bool get supportsLocalAsr => false;
  @override
  SubtitlePanel bind(PlaybackSession session) => panel;
}

class _Session extends Fake implements PlaybackSession {
  _Session(this.snapshot);
  @override
  final PlaybackSnapshot snapshot;
  bool hideNative = false;
  @override
  Stream<PlaybackSnapshot> get changes => const Stream.empty();
  @override
  Widget videoSurface({Key? key}) => SizedBox(key: key);
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> setLearningCapture({
    required bool enabled,
    required bool hideNative,
  }) async => this.hideNative = enabled && hideNative;
}

class _PlatformBridge extends PhonePlayerPlatformBridge {
  const _PlatformBridge();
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

void main() {
  /// Pumps the player and returns the learning logic plus a reader for what is
  /// on screen: the two Flutter lines and whether the native layer is hidden.
  Future<({LearningLogic learning, List<Object?> Function() seen})> pump(
    WidgetTester tester, {
    required String format,
    required bool hasText,
    required bool dual,
    bool enabled = true,
    String language = 'eng',
    String? liveText,
  }) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SubtitleCue cue(String text) => SubtitleCue(
      id: text,
      start: const Duration(seconds: 10),
      end: const Duration(seconds: 15),
      text: text,
    );
    final session = _Session(
      PlaybackSnapshot(
        generation: 1,
        target: const PlayTarget(itemId: 'ep-1'),
        phase: PlaybackPhase.paused,
        firstFrameLatency: const Duration(milliseconds: 100),
        position: const Duration(seconds: 12),
        duration: const Duration(minutes: 20),
        liveNativeSubtitle: liveText == null
            ? null
            : LiveNativeSubtitleCue(
                id: 'live',
                start: const Duration(seconds: 10),
                end: const Duration(seconds: 15),
                primaryText: liveText,
              ),
        selectedSubtitleId: 'main',
        secondarySubtitleId: dual ? 'zh' : null,
        subtitleTracks: [
          PlaybackTrack(
            id: 'main',
            name: 'English',
            language: language,
            format: format,
            source: PlaybackTrackSource.embedded,
          ),
          const PlaybackTrack(
            id: 'zh',
            name: '中文',
            language: 'chi',
            format: 'subrip',
            source: PlaybackTrackSource.embedded,
          ),
        ],
      ),
    );
    final panel = _Panel(
      SubtitleSnapshot(
        generation: 1,
        selectedTrackId: 'main',
        secondaryTrackId: dual ? 'zh' : null,
        cues: hasText ? [cue(dual ? _foreign : '$_foreign\n$_chinese')] : null,
        secondaryCues: dual ? [cue(_chinese)] : null,
      ),
    );
    final services = EmbyViewServices(
      preferences: FakePreferences(),
      accounts: FakeAccounts(),
      subtitles: _Subtitles(panel),
      learning: _Learning(),
    );
    final learning = LearningLogic(
      services: services,
      session: session,
      subtitlePanel: panel,
      manageNativeCapture: false,
      autoEnableOnForeign: false,
      autoPairBilingualTrack: false,
      autoTranslateBilingual: false,
      initialEnabled: enabled,
    );
    addTearDown(learning.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(844, 390)),
          child: PhonePlayerPage(
            session: session,
            services: services,
            learningLogic: learning,
            platformBridge: const _PlatformBridge(),
            platformCoordinator: PhonePlayerPlatformCoordinator(),
            initialControlsVisible: false,
          ),
        ),
      ),
    );
    await tester.pump();

    bool shows(String part) => find
        .textContaining(part, findRichText: true)
        .evaluate()
        .isNotEmpty;
    return (
      learning: learning,
      // The foreign line is split into words while it can be tapped.
      seen: () => [
        if (shows('ridge')) 'foreign',
        if (shows(_chinese)) 'chinese',
        if (!session.hideNative) 'native',
      ],
    );
  }

  const both = ['foreign', 'chinese'];
  for (final (format, dual) in [
    ('subrip', false),
    ('subrip', true),
    ('ass', false),
    ('ass', true),
  ]) {
    testWidgets('有文本的 $format ${dual ? '双轨' : '单轨'}：遮挡与偷看', (tester) async {
      final h = await pump(tester, format: format, hasText: true, dual: dual);
      Future<List<Object?>> after(VoidCallback act) async {
        act();
        await tester.pump();
        return h.seen();
      }

      expect(h.seen(), both);
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.foreignOnly)),
        ['foreign'],
      );
      expect(await after(h.learning.togglePeeking), both);
      expect(await after(h.learning.togglePeeking), ['foreign']);
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.blind)),
        isEmpty,
      );
      expect(await after(h.learning.togglePeeking), both);
      expect(await after(h.learning.togglePeeking), isEmpty);
    });
  }

  for (final dual in [false, true]) {
    testWidgets('没有文本的 ASS ${dual ? '双轨' : '单轨'}：只有盲听才隐藏原生字幕', (
      tester,
    ) async {
      final h = await pump(tester, format: 'ass', hasText: false, dual: dual);
      Future<List<Object?>> after(VoidCallback act) async {
        act();
        await tester.pump();
        return h.seen();
      }

      expect(h.seen(), ['native']);
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.foreignOnly)),
        ['native'],
      );
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.blind)),
        isEmpty,
      );
      expect(await after(h.learning.togglePeeking), ['native']);
      expect(await after(h.learning.togglePeeking), isEmpty);
    });
  }

  for (final (name, text, seen) in [
    ('只有中文', _chinese, 'chinese'),
    ('外语误标成中文', _foreign, 'foreign'),
  ]) {
    testWidgets('$name的实时文本字幕：仅外语不能空屏，盲听照样隐藏', (tester) async {
      final h = await pump(
        tester,
        format: 'subrip',
        hasText: false,
        dual: false,
        language: 'chi',
        liveText: text,
      );
      Future<List<Object?>> after(VoidCallback act) async {
        act();
        await tester.pump();
        return h.seen();
      }

      expect(h.learning.state.hasCues, isFalse);
      expect(h.seen(), [seen]);
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.foreignOnly)),
        [seen],
      );
      expect(
        await after(() => h.learning.setMaskMode(LearningMaskMode.blind)),
        isEmpty,
      );
      expect(await after(h.learning.togglePeeking), [seen]);
      expect(await after(h.learning.togglePeeking), isEmpty);
    });
  }

  testWidgets('图片字幕：盲听时隐藏，偷看时恢复', (tester) async {
    final h = await pump(tester, format: 'pgs', hasText: false, dual: false);
    expect(h.seen(), ['native']);
    h.learning.setMaskMode(LearningMaskMode.blind);
    await tester.pump();
    expect(h.seen(), isEmpty);
    h.learning.togglePeeking();
    await tester.pump();
    expect(h.seen(), ['native']);
  });

  testWidgets('学习模式关掉时遮挡不生效', (tester) async {
    final h = await pump(
      tester,
      format: 'subrip',
      hasText: true,
      dual: true,
      enabled: false,
    );
    h.learning.setMaskMode(LearningMaskMode.blind);
    await tester.pump();
    expect(h.seen(), both);
  });

  testWidgets('盲听时打开查词，外语行照常显示且可点', (tester) async {
    final h = await pump(tester, format: 'subrip', hasText: true, dual: false);
    h.learning.setMaskMode(LearningMaskMode.blind);
    await tester.pump();
    expect(find.byKey(const Key('phone_player_subtitle_primary')), findsNothing);
    unawaited(h.learning.lookupWordInCue('ridge', h.learning.state.cues.first));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const Key('phone_player_subtitle_primary')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('phone_subtitle_word_0')), findsOneWidget);
    expect(
      find.byKey(const Key('phone_player_subtitle_secondary')),
      findsNothing,
    );
  });
}
