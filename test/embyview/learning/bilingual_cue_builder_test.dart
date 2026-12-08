import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';

void main() {
  group('bilingual_cue_builder', () {
    test('splits single-track bilingual SRT/ASS cues and strips markup', () {
      final cues = buildBilingualCues(
        primaryCues: const [
          SubtitleCue(
            id: '1',
            start: Duration(seconds: 1),
            end: Duration(seconds: 4),
            text: r'{\an8}<i>Fear is the mind-killer.</i>\N恐惧是思维的杀手。',
          ),
          SubtitleCue(
            id: '2',
            start: Duration(seconds: 5),
            end: Duration(seconds: 8),
            text: '諦めたらそこで試合終了ですよ\n如果放弃的话，比赛就结束了。',
          ),
        ],
      );

      expect(cues, hasLength(2));
      expect(cues[0].foreignText, 'Fear is the mind-killer.');
      expect(cues[0].translation, '恐惧是思维的杀手。');
      expect(cues[1].foreignText, '諦めたらそこで試合終了ですよ');
      expect(cues[1].translation, '如果放弃的话，比赛就结束了。');
    });

    test('aligns primary and secondary subtitle tracks by time overlap', () {
      final zhCues = const [
        SubtitleCue(
          id: 'zh1',
          start: Duration(seconds: 10),
          end: Duration(seconds: 13),
          text: '恐惧是思维的杀手。',
        ),
        SubtitleCue(
          id: 'zh2',
          start: Duration(seconds: 15),
          end: Duration(seconds: 18),
          text: '我必须面对恐惧。',
        ),
      ];
      final enCues = const [
        SubtitleCue(
          id: 'en1',
          start: Duration(seconds: 10, milliseconds: 100),
          end: Duration(seconds: 13, milliseconds: 200),
          text: 'Fear is the mind-killer.',
        ),
        SubtitleCue(
          id: 'en2',
          start: Duration(seconds: 15),
          end: Duration(seconds: 18),
          text: 'I must not fear.',
        ),
      ];

      final aligned = buildBilingualCues(
        primaryCues: zhCues,
        secondaryCues: enCues,
        primaryLanguage: 'chi',
        secondaryLanguage: 'eng',
      );

      expect(aligned, hasLength(2));
      expect(aligned[0].foreignText, 'Fear is the mind-killer.');
      expect(aligned[0].translation, '恐惧是思维的杀手。');
      expect(aligned[1].foreignText, 'I must not fear.');
      expect(aligned[1].translation, '我必须面对恐惧。');
    });

    test('mislabeled Chinese track with identical English dialogue keeps one line', () {
      final cues = buildBilingualCues(
        primaryLanguage: 'zh-CN',
        secondaryLanguage: 'eng',
        primaryCues: const [
          SubtitleCue(id: 'ass', start: Duration.zero,
              end: Duration(seconds: 3), text: r'{\an8}Hello\Nthere.'),
        ],
        secondaryCues: const [
          SubtitleCue(id: 'en', start: Duration.zero,
              end: Duration(seconds: 3), text: 'Hello there.'),
        ],
      );
      expect(cues.single.foreignText, 'Hello there.');
      expect(cues.single.translation, isNull);
      expect(distinctSubtitleText('Hello there.', '你好。'), '你好。');
      expect(distinctSubtitleText('Hello there.', 'Hello again.'), 'Hello again.');
    });

    test('card translations require Chinese text, not track labels', () {
      const primary = "We're just so thrilled you could come for a visit";
      expect(nativeSubtitleTranslation(primary, "$primary before your big trip."), isNull);
      expect(nativeSubtitleTranslation(primary, '很高兴你来拜访。'), '很高兴你来拜访。');
      expect(nativeSubtitleTranslation(primary, '欢迎 Twilight Sparkle！'), '欢迎 Twilight Sparkle！');
      expect(nativeSubtitleTranslation(primary, '<font title="中文">Hello</font>'), isNull);
      expect(nativeSubtitleTranslation('你好。', '欢迎 Twilight Sparkle！'), isNull);
      expect(nativeSubtitleTranslation('こんにちは', '你好。'), '你好。');
    });

    test('preserves AI bilingual cue.text and cue.translation', () {
      final cues = buildBilingualCues(
        primaryCues: const [
          SubtitleCue(
            id: 'ai1',
            start: Duration(seconds: 2),
            end: Duration(seconds: 5),
            text: "Don't look back.",
            translation: '别回头看。',
          ),
        ],
      );

      expect(cues.single.foreignText, "Don't look back.");
      expect(cues.single.translation, '别回头看。');
    });

    test('tokenizes English contractions, hyphens, and punctuation cleanly', () {
      final tokens = tokenizeLearningText("Fear's the mind-killer, don't run!");
      final words = [for (final t in tokens) if (t.isWord) t.text];
      expect(words, ["Fear's", 'the', 'mind-killer', "don't", 'run']);
      expect(tokens.map((t) => t.text).join(), "Fear's the mind-killer, don't run!");
    });

    test('binary search finds active and nearest cues accurately', () {
      final cues = const [
        BilingualCue(
          id: 'a',
          start: Duration(seconds: 5),
          end: Duration(seconds: 8),
          foreignText: 'One',
        ),
        BilingualCue(
          id: 'b',
          start: Duration(seconds: 12),
          end: Duration(seconds: 15),
          foreignText: 'Two',
        ),
      ];

      expect(activeBilingualCueIndex(cues, const Duration(seconds: 3)), -1);
      expect(activeBilingualCueIndex(cues, const Duration(seconds: 6)), 0);
      expect(activeBilingualCueIndex(cues, const Duration(seconds: 10)), -1);
      expect(nearestBilingualCueIndex(cues, const Duration(seconds: 10)), 0);
      expect(activeBilingualCueIndex(cues, const Duration(seconds: 14)), 1);
    });
  });
}
