import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_document.dart';

const ass =
    '[V4+ Styles]\r\nStyle: Default,Arial,42,&H00FFFFFF,&H00000000\r\n[Events]\r\n'
    'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\r\n'
    'Dialogue: 0,0:00:08.25,0:00:09.50,Default,,0,0,0,,{\\i1}Later, with comma\r\n'
    'Dialogue: 0,0:00:02.03,0:00:03.50,Default,,0,0,0,,你好\\N世界\r\n'
    'Dialogue: 0,0:00:04.00,0:00:05.00,Default,,0,0,0,,{\\p1}m 0 0 l 4 4\r\n';

const legacyChineseSubtitleTestName = 'C1.20 GBK and Big5 subtitle decoding preserves bytes and produces identical dialogue';

// Shared check for the host test and Android integration-test runner. The fixed
// bytes are independent fixtures, never obtained by encoding with our decoder.
void checkLegacyChineseSubtitleDecoding() {
  const prefix = '1\r\n00:00:02,030 --> 00:00:03,500\r\n';
  const dialogue = '測試繁體字幕';
  const fixtures = [
    ('GBK', 'zh-CN', [0x9c, 0x79, 0xd4, 0x87, 0xb7, 0xb1, 0xf3, 0x77, 0xd7, 0xd6, 0xc4, 0xbb]),
    ('BIG5', 'zh-TW', [0xb4, 0xfa, 0xb8, 0xd5, 0xc1, 0x63, 0xc5, 0xe9, 0xa6, 0x72, 0xb9, 0xf5]),
  ];
  for (final (encoding, language, body) in fixtures) {
    final original = [...ascii.encode(prefix), ...body, 0x0d, 0x0a];
    expect(() => utf8.decode(original), throwsFormatException);
    // Exercise the actual platform decoder both explicitly and through the
    // language-based legacy fallback used by downloaded subtitles.
    for (final encodingHint in [encoding, null]) {
      final document = SubtitleDocument.parse(original, format: 'srt', encoding: encodingHint, language: language);
      expect(document.originalBytes, original, reason: encoding);
      expect(document.playbackBytes, utf8.encode('$prefix$dialogue\r\n'), reason: encoding);
      final cue = document.cues!.single;
      expect(cue.text, dialogue, reason: encoding);
      expect((cue.start.inMilliseconds, cue.end.inMilliseconds), (2030, 3500));
    }
  }
}

void main() {
  test(legacyChineseSubtitleTestName, checkLegacyChineseSubtitleDecoding);

  test('ASS script and style stay intact while dialogue uses file timings', () {
    final input = utf8.encode('\uFEFF$ass');
    final document = SubtitleDocument.parse(input, format: 'ass');
    expect(document.playbackBytes, input);
    final cues = document.cues!;
    expect(cues.map((cue) => cue.text), ['你好\n世界', 'Later, with comma']);
    expect((cues.first.start.inMilliseconds, cues.first.end.inMilliseconds), (2030, 3500));

    final shifted = document.withTimings([
      SubtitleCue(
        id: cues.first.id,
        start: const Duration(seconds: 3),
        end: const Duration(seconds: 4),
        text: cues.first.text,
      ),
    ]);
    expect((shifted.cues!.first.id, shifted.cues!.first.start.inSeconds), (cues.first.id, 3));
    final expected = ass.replaceFirst('0:00:02.03,0:00:03.50', '0:00:03.00,0:00:04.00');
    expect(shifted.playbackBytes, utf8.encode('\uFEFF$expected'));
  });

  test('legacy ASS converts encoding only and preserves the original bytes', () {
    const header = '[Events]\nDialogue: 0,0:00:02.03,0:00:03.50,Default,,0,0,0,,';
    final input = [...ascii.encode(header), 0xb2, 0xe2, 0xca, 0xd4];
    final document = SubtitleDocument.parse(input, format: 'ass', encoding: 'GBK');
    expect(document.originalBytes, input);
    expect(utf8.decode(document.playbackBytes), '$header测试');
    expect(document.cues!.first.text, '测试');
  });

  test('legacy SRT preserves original bytes, converts Latin-1, and rejects invalid GBK', () {
    const text = '1\n00:00:00,010 --> 00:00:01,000\ncafé\n';
    final payload = latin1.encode(text);
    final document = SubtitleDocument.parse(
      payload,
      format: 'srt',
      encoding: 'ISO-8859-1',
    );
    expect(document.originalBytes, payload);
    expect(document.cues!.single.text, 'café');
    expect(
      () => SubtitleDocument.parse([0x81], format: 'srt', encoding: 'GBK'),
      throwsFormatException,
    );
  });

  test('UTF-16 SRT, WebVTT settings and graphic dialogue are distinct', () {
    const srt = '1\r\n00:00:07,402 --> 00:00:08,100\r\n<i>句子</i>\r\n';
    final utf16 = [
      0xff,
      0xfe,
      for (final unit in srt.codeUnits) ...[unit & 0xff, unit >> 8],
    ];
    final document = SubtitleDocument.parse(utf16, format: 'subrip');
    expect(utf8.decode(document.playbackBytes), srt);
    expect(document.cues!.single.text, '句子');
    expect(document.cues!.single.start, const Duration(milliseconds: 7402));
    const text =
        'WEBVTT\n\nNOTE ignored\n00:01.000 --> 00:02.000\nFake text\n\n'
        '00:07.402 --> 00:08.100 align:start\n真实对白\n';
    final vtt = SubtitleDocument.parse(utf8.encode(text), format: 'webvtt');
    expect(vtt.cues!.single.text, '真实对白');
    expect(vtt.cues!.single.start, document.cues!.single.start);
    expect(SubtitleDocument.parse([80, 71], format: 'pgs').cues, isNull);
    expect(SubtitleDocument.parse([], format: 'srt').cues, isEmpty);
  });
}
