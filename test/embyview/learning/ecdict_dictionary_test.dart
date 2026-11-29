import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/learning/ecdict_dictionary.dart';
import 'package:moonfin/embyview/learning/learning_ai_client.dart';
import 'package:moonfin/embyview/learning/learning_service.dart';
import 'package:moonfin/embyview/learning/learning_vocab_store.dart';

// Same line format as tool/build_ecdict_asset.py writes.
const _sample = '#ECDICT\tv1\n'
    "E\tperceive\tpә'si:v\tv.\tvt. 感觉, 认知, 理解, 意识到\t2\t0\ttoefl ielts cet6 cet4 ky\t2165\tp:perceived/d:perceived/i:perceiving/3:perceives\n"
    "E\tbetter\t'betә\tadj. adv.\tadj. 较好的\\nadv. 比较好\t5\t1\tielts gk\t452\t0:good/1:r/s:betters\n"
    'E\tabate\tә\'beit\tv.\tvt. 减少, 减轻\t1\t0\tgre toefl\t13243\tp:abated\n'
    'E\tobscure\tәb\'skjuә\tadj.\tadj. 模糊的\t0\t0\t\t0\t\n'
    'R\tperceived\tperceive\n'
    'R\tperceiving\tperceive\n';

EcdictDictionary _dictionary({void Function()? onLoad}) => EcdictDictionary(
  loadBytes: () async {
    onLoad?.call();
    return gzip.encode(utf8.encode(_sample));
  },
);

void main() {
  group('EcdictDictionary', () {
    test('hit returns lemma, phonetic, POS, meaning, tags, stars, rank and forms', () async {
      final res = (await _dictionary().lookup('perceive'))!;
      expect(res.isFastLocal, isTrue);
      expect(res.lemma, 'perceive');
      expect(res.phonetic, "/pә'si:v/");
      expect(res.partOfSpeech, 'v.');
      expect(res.commonMeaning, 'vt. 感觉, 认知, 理解, 意识到');
      expect(res.examTags, [ExamTag.toefl, ExamTag.ielts, ExamTag.cet6, ExamTag.cet4, ExamTag.ky]);
      expect(res.collins, 2);
      expect(res.oxford3000, isFalse);
      expect(res.frequencyRank, 2165);
      expect(res.forms.map((f) => '${f.label} ${f.form}'), [
        '过去式 perceived', '过去分词 perceived', '现在分词 perceiving', '三单 perceives',
      ]);

      final better = (await _dictionary().lookup('better'))!;
      expect(better.commonMeaning, 'adj. 较好的\nadv. 比较好');
      expect(better.oxford3000, isTrue);
      expect(better.forms.first.label, '原形');
      expect(better.forms.first.form, 'good');
    });

    test('an inflected form resolves to its lemma entry', () async {
      final res = (await _dictionary().lookup('perceived'))!;
      expect(res.word, 'perceived');
      expect(res.lemma, 'perceive');
      expect(res.examTags, contains(ExamTag.cet4));
    });

    test('case, punctuation, curly apostrophes and possessives are normalized', () async {
      final dict = _dictionary();
      expect((await dict.lookup('"PERCEIVING,"'))?.lemma, 'perceive');
      expect((await dict.lookup('Abate!'))?.lemma, 'abate');
      expect((await dict.lookup('Abate’s'))?.lemma, 'abate');
    });

    test('unknown words return null; empty facts stay empty', () async {
      final dict = _dictionary();
      expect(await dict.lookup('zzzyx'), isNull);
      expect(await dict.lookup('...'), isNull);
      final plain = (await dict.lookup('obscure'))!;
      expect(plain.examTags, isEmpty);
      expect(plain.frequencyRank, isNull);
      expect(plain.forms, isEmpty);
    });

    test('the asset is read and parsed once, then served from memory', () async {
      var loads = 0;
      final dict = _dictionary(onLoad: () => loads++);
      await Future.wait([dict.lookup('perceive'), dict.lookup('abate')]);
      await dict.lookup('better');
      expect(loads, 1);
    });

    test('bundled asset parses with the same reader', () async {
      final bytes = await File(ecdictAssetPath).readAsBytes();
      final dict = EcdictDictionary(loadBytes: () async => bytes);
      final res = (await dict.lookup('perceived'))!;
      expect(res.lemma, 'perceive');
      expect(res.examTags, isNotEmpty);
      expect(res.frequencyRank, isNotNull);
    });
  });

  test('frequency bands use plain labels with fixed cut-offs', () {
    expect(frequencyBandLabel(null), isNull);
    expect(frequencyBandLabel(0), isNull);
    expect(frequencyBandLabel(1), '高频');
    expect(frequencyBandLabel(3000), '高频');
    expect(frequencyBandLabel(3001), '常用');
    expect(frequencyBandLabel(10000), '常用');
    expect(frequencyBandLabel(10001), '进阶');
    expect(frequencyBandLabel(30000), '进阶');
    expect(frequencyBandLabel(30001), '少见');
  });

  test('visible exam tags follow the focus set in fixed order', () {
    expect(
      visibleExamTags(const [ExamTag.cet4, ExamTag.toefl, ExamTag.gre], defaultLearningFocusTags),
      [ExamTag.gre, ExamTag.toefl],
    );
    expect(visibleExamTags(const [ExamTag.cet4], const {ExamTag.gre}), isEmpty);
  });

  group('EmbyViewLearningService local lookup', () {
    late Directory tempDir;
    setUp(() async => tempDir = await Directory.systemTemp.createTemp('ev_ecdict_'));
    tearDown(() async => tempDir.delete(recursive: true));

    EmbyViewLearningService service(List<String> nativeCalls) => EmbyViewLearningService(
      profileScopeId: 'srv/u',
      preferences: () => const LocalPreferences(),
      readTranslationKey: (_) async => null,
      storageDirectory: () async => tempDir,
      dictionary: _dictionary(),
      nativeDictionaryLookup: (word) async {
        nativeCalls.add(word);
        return null;
      },
    );

    test('English and unknown languages use ECDICT; other languages skip it', () async {
      final calls = <String>[];
      final s = service(calls);
      expect((await s.lookupWordFast('perceived', language: 'eng'))?.lemma, 'perceive');
      expect((await s.lookupWordFast('abate'))?.lemma, 'abate');
      expect(calls, isEmpty);
      expect(await s.lookupWordFast('abate', language: 'jpn'), isNull);
      expect(await s.lookupWordFast('zzzyx', language: 'en'), isNull);
      expect(calls, ['abate', 'zzzyx']);
      await s.close();
    });
  });

  group('VocabEntry learner fields', () {
    final now = DateTime.utc(2026, 11, 29);
    VocabEntry entry() => VocabEntry(
      id: 'a', word: 'perceive', meaning: '', sentenceForeign: 'I perceive it.',
      itemId: 'film', itemTitle: 'Film', timestamp: Duration.zero, createdAt: now, updatedAt: now,
    );

    test('old JSON without the new keys still loads with empty details', () {
      final old = Map<String, dynamic>.from(entry().toJson())
        ..removeWhere((k, _) => !{'id', 'word', 'meaning', 'createdAt'}.contains(k));
      final e = VocabEntry.fromJson(old);
      expect(e.examTags, isEmpty);
      expect(e.frequencyRank, isNull);
      expect(e.examples, isEmpty);
      expect(e.hasLocalDetails, isFalse);
      expect(e.hasAiDetails, isFalse);
    });

    test('local and AI lookups merge in and survive a JSON round-trip', () async {
      final local = (await _dictionary().lookup('perceive'))!;
      const ai = WordLookupResult(
        word: 'perceive', lemma: 'perceive', phonetic: '', partOfSpeech: '',
        contextMeaning: '察觉到', commonMeaning: '',
        collocations: ['perceive as 视为'], synonyms: ['notice'], antonyms: ['ignore'],
        examples: [WordExample(en: 'I perceived a change.', zh: '我察觉到变化。')],
      );
      final merged = entry().withLookup(local).withLookup(ai);
      expect(merged.meaning, 'vt. 感觉, 认知, 理解, 意识到');
      expect(merged.phonetic, "/pә'si:v/");
      final back = VocabEntry.fromJson(jsonDecode(jsonEncode(merged.toJson())) as Map<String, dynamic>);
      expect(back.examTags, local.examTags);
      expect(back.collins, 2);
      expect(back.frequencyRank, 2165);
      expect(back.forms.length, 4);
      expect(back.contextMeaning, '察觉到');
      expect(back.collocations, ['perceive as 视为']);
      expect(back.synonyms, ['notice']);
      expect(back.antonyms, ['ignore']);
      expect(back.examples.single.zh, '我察觉到变化。');
    });

    test('store update rewrites a saved entry but never resurrects a removed one', () async {
      final dir = await Directory.systemTemp.createTemp('ev_vocab_update_');
      addTearDown(() => dir.delete(recursive: true));
      final store = LearningVocabStore(storageDirectory: () async => dir);
      await store.upsert(entry());
      await store.update('a', (e) => e.copyWith(synonyms: const ['notice']));
      expect(store.entries.single.synonyms, ['notice']);
      await store.remove('a');
      await store.update('a', (e) => e.copyWith(synonyms: const ['x']));
      expect(store.entries, isEmpty);
      await store.close();
    });

    test('exports carry word forms, exam tags and examples', () async {
      final local = (await _dictionary().lookup('perceive'))!;
      final e = entry().withLookup(local).copyWith(
        examples: const [WordExample(en: 'I perceived a change.', zh: '我察觉到变化。')],
      );
      final tsv = LearningVocabStore.exportAnkiTsv([e]);
      expect(tsv, contains('托福'));
      expect(tsv, contains('过去式 perceived'));
      expect(tsv, contains('I perceived a change. 我察觉到变化。'));
      final md = LearningVocabStore.exportMarkdown([e]);
      expect(md, contains('**考试**：托福 雅思 六级 四级 考研'));
      expect(md, contains('**词形**：过去式 perceived'));
      expect(md, contains('I perceived a change. — 我察觉到变化。'));
    });
  });

  test('AI lookup parses the learner supplement and caches it', () async {
    final dir = await Directory.systemTemp.createTemp('ev_ai_supplement_');
    addTearDown(() => dir.delete(recursive: true));
    var calls = 0;
    String? prompt;
    final client = LearningAiClient(
      preferences: () => const LocalPreferences(translationBaseUrl: 'https://api.example.com/v1', translationModel: 'm'),
      readTranslationKey: (_) async => 'k',
      storageDirectory: () async => dir,
      clientFactory: () => MockClient((request) async {
        calls++;
        prompt = request.body;
        final content = jsonEncode({
          'word': 'perceive', 'lemma': 'perceive', 'contextMeaning': '察觉到',
          'collocations': ['perceive as 视为', 'perceive that 意识到', 'clearly perceive 清楚地察觉', 'extra'],
          'synonyms': ['notice', 'sense'], 'antonyms': ['ignore'],
          'examples': [{'en': 'I perceived a change.', 'zh': '我察觉到变化。'}],
        });
        return http.Response(jsonEncode({'choices': [{'message': {'content': content}}]}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    final res = await client.lookupWord('perceive', sentence: 'I perceive it.');
    expect(res.collocations, hasLength(3));
    expect(res.synonyms, ['notice', 'sense']);
    expect(res.antonyms, ['ignore']);
    expect(res.examples.single.en, 'I perceived a change.');
    expect(prompt, contains('collocations'));
    final again = await client.lookupWord('Perceive', sentence: 'I perceive it.');
    expect(again.fromCache, isTrue);
    expect(again.examples.single.zh, '我察觉到变化。');
    expect(calls, 1);
  });
}
