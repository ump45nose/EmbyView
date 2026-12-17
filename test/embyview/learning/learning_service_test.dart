import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/learning/learning_ai_client.dart';
import 'package:moonfin/embyview/learning/learning_service.dart';
import 'package:moonfin/embyview/learning/learning_speech.dart';
import 'package:moonfin/embyview/learning/learning_vocab_store.dart';

void main() {
  group('LearningVocabStore', () {
    late Directory tempDir;

    VocabEntry entry(String id, String word) {
      final now = DateTime.utc(2026, 11, 28);
      return VocabEntry(
        id: id,
        word: word,
        meaning: word,
        sentenceForeign: word,
        itemId: 'film',
        itemTitle: 'Film',
        timestamp: const Duration(seconds: 3),
        createdAt: now,
        updatedAt: now,
      );
    }

    Matcher retryableFailure(String code) => isA<EmbyViewFailure>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.retryable, 'retryable', true);

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ev_vocab_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'persists, deduplicates, updates mastery, and exports TSV/Markdown',
      () async {
        final store = LearningVocabStore(storageDirectory: () async => tempDir);
        final now = DateTime.utc(2026, 11, 28, 12, 0);

        await store.upsert(
          VocabEntry(
            id: 'e1',
            word: 'mind-killer',
            phonetic: '/ˈmaɪndˌkɪlər/',
            partOfSpeech: 'n.',
            meaning: '思维杀手；理智摧毁者',
            sentenceForeign: 'Fear is the mind-killer.',
            sentenceTranslation: '恐惧是思维的杀手。',
            itemId: 'dune-1',
            itemTitle: '沙丘',
            timestamp: const Duration(minutes: 42, seconds: 15),
            createdAt: now,
            updatedAt: now,
          ),
        );

        // Upserting same word on same film should deduplicate instead of adding twice.
        await store.upsert(
          VocabEntry(
            id: 'e2',
            word: 'Mind-Killer',
            phonetic: '/ˈmaɪndˌkɪlər/',
            partOfSpeech: 'n.',
            meaning: '思维的杀手（更新释义）',
            sentenceForeign: 'Fear is the mind-killer.',
            sentenceTranslation: '恐惧是思维的杀手。',
            itemId: 'dune-1',
            itemTitle: '沙丘',
            timestamp: const Duration(minutes: 42, seconds: 15),
            createdAt: now.add(const Duration(seconds: 5)),
            updatedAt: now.add(const Duration(seconds: 5)),
          ),
        );

        expect(store.entries, hasLength(1));
        expect(store.containsWord('mind-killer', itemId: 'dune-1'), isTrue);
        expect(store.entries.single.meaning, '思维的杀手（更新释义）');

        await store.setMastered(store.entries.single.id, true);
        expect(store.entries.single.mastered, isTrue);

        final tsv = LearningVocabStore.exportAnkiTsv(store.entries);
        expect(tsv, contains('Mind-Killer\t/ˈmaɪndˌkɪlər/ n.\t思维的杀手（更新释义）'));
        expect(tsv, contains('Fear is the mind-killer.<br>恐惧是思维的杀手。'));
        expect(tsv, contains('沙丘 · 42:15'));

        final md = LearningVocabStore.exportMarkdown(store.entries);
        expect(md, contains('# EmbyView 生词本'));
        expect(md, contains('## Mind-Killer'));
        expect(md, contains('已掌握'));

        await store.close();

        // Reload from disk in a fresh store instance.
        final reloaded = LearningVocabStore(
          storageDirectory: () async => tempDir,
        );
        await reloaded.load();
        expect(reloaded.entries, hasLength(1));
        expect(reloaded.entries.single.mastered, isTrue);
        await reloaded.remove(reloaded.entries.single.id);
        expect(reloaded.entries, isEmpty);
        await reloaded.close();
      },
    );

    test('only publishes committed writes; serializes rapid changes', () async {
      final waiting = Completer<void>();
      final writing = Completer<void>();
      var blockNextWrite = false;
      final store = LearningVocabStore(
        storageDirectory: () async {
          if (blockNextWrite) {
            blockNextWrite = false;
            writing.complete();
            await waiting.future;
          }
          return tempDir;
        },
      );
      await store.load();
      final events = <List<VocabEntry>>[];
      final sub = store.changes.listen(events.add);
      blockNextWrite = true;
      final a = store.upsert(entry('a', 'fear'));
      await writing.future;
      final b = store.upsert(entry('b', 'dune'));
      final mastered = store.setMastered('a', true);
      final duplicate = store.upsert(entry('duplicate', 'Fear'));
      final removed = store.remove('b');
      expect(store.entries, isEmpty);
      expect(events, isEmpty);
      waiting.complete();
      await Future.wait([a, b, mastered, duplicate, removed]);
      await store.close();
      await sub.cancel();
      expect(events.map((e) => e.length), [1, 2, 2, 2, 1]);
      final reloaded = LearningVocabStore(
        storageDirectory: () async => tempDir,
      );
      await reloaded.load();
      expect(reloaded.entries.single.id, 'a');
      expect(reloaded.entries.single.mastered, isTrue);
      expect(reloaded.entries.single.reviewCount, 1);
      await reloaded.close();
    });

    test('failed creation, mastery and removal leave disk and state intact; retry succeeds', () async {
      final badDir = Directory('${tempDir.path}/failed');
      await badDir.create();
      // A directory at the destination refuses the final atomic rename.
      await Directory('${badDir.path}/vocab.json').create();
      var fail = false;
      final store = LearningVocabStore(
        storageDirectory: () async => fail ? badDir : tempDir,
      );
      await store.upsert(entry('a', 'fear'));
      final file = File('${tempDir.path}/vocab.json');
      final before = await file.readAsString();
      final events = <List<VocabEntry>>[];
      final sub = store.changes.listen(events.add);
      fail = true;
      for (final operation in [
        () => store.upsert(entry('b', 'dune')),
        () => store.setMastered('a', true),
        () => store.remove('a'),
      ]) {
        await expectLater(
          operation(),
          throwsA(retryableFailure('learning_vocab_write')),
        );
        expect(store.entries.single.id, 'a');
        expect(store.entries.single.mastered, isFalse);
        expect(store.entries.single.reviewCount, 0);
        expect(await file.readAsString(), before);
        expect(events, isEmpty);
      }
      fail = false;
      await store.upsert(entry('b', 'dune'));
      await store.setMastered('a', true);
      await store.remove('b');
      await store.close();
      await sub.cancel();
      final reloaded = LearningVocabStore(
        storageDirectory: () async => tempDir,
      );
      await reloaded.load();
      expect(reloaded.entries.single.id, 'a');
      expect(reloaded.entries.single.mastered, isTrue);
      expect(reloaded.entries.single.reviewCount, 1);
      await reloaded.close();
    });

    test(
      'unreadable legacy data is not overwritten; successful load retries',
      () async {
        final file = File('${tempDir.path}/vocab.json');
        const corrupt = '{"entries":[';
        await file.writeAsString(corrupt);
        final store = LearningVocabStore(storageDirectory: () async => tempDir);
        await expectLater(
          store.load(),
          throwsA(retryableFailure('learning_vocab_load')),
        );
        await expectLater(
          store.upsert(entry('b', 'dune')),
          throwsA(retryableFailure('learning_vocab_load')),
        );
        expect(await file.readAsString(), corrupt);
        // Legacy top-level lists remain readable and will be migrated on save.
        await file.writeAsString(jsonEncode([entry('a', 'fear').toJson()]));
        await store.upsert(entry('b', 'dune'));
        expect(store.entries.map((e) => e.id), unorderedEquals(['a', 'b']));
        await store.close();
        final reloaded = LearningVocabStore(
          storageDirectory: () async => tempDir,
        );
        await reloaded.load();
        expect(reloaded.entries.map((e) => e.id), unorderedEquals(['a', 'b']));
        await reloaded.close();
      },
    );
  });

  group('LearningAiClient', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ev_ai_lookup_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'looks up word with context and serves subsequent hits from disk cache',
      () async {
        var callCount = 0;
        http.Client factory() => MockClient((request) async {
          callCount++;
          expect(request.url.path, endsWith('/chat/completions'));
          expect(request.headers['Authorization'], 'Bearer test-secret');
          final reqBody = jsonDecode(request.body) as Map<String, dynamic>;
          expect(reqBody['max_completion_tokens'], isA<int>());
          expect(reqBody.containsKey('max_tokens'), isFalse);
          final content = jsonEncode({
            'word': 'litany',
            'lemma': 'litany',
            'phonetic': '/ˈlɪtəni/',
            'partOfSpeech': 'n.',
            'contextMeaning': '祷文；连篇累牍的宣言',
            'commonMeaning': '连祷；一长串陈述',
            'notes': '剧中指《反恐惧祷文》',
          });
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '```json\n$content\n```'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final client = LearningAiClient(
          preferences: () => const LocalPreferences(
            translationBaseUrl: 'https://api.example.com/v1',
            translationModel: 'gpt-4o-mini',
          ),
          readTranslationKey: (_) async => 'test-secret',
          storageDirectory: () async => tempDir,
          clientFactory: factory,
        );

        final first = await client.lookupWord(
          'litany',
          sentence: 'The Litany Against Fear.',
          language: 'en',
          mediaTitle: 'Dune',
        );
        expect(first.fromCache, isFalse);
        expect(first.phonetic, '/ˈlɪtəni/');
        expect(first.contextMeaning, contains('祷文'));
        expect(callCount, 1);

        // Second lookup hits in-memory cache with zero API calls.
        final second = await client.lookupWord(
          'Litany',
          sentence: 'The Litany Against Fear.',
          language: 'en',
          mediaTitle: 'Dune',
        );
        expect(second.fromCache, isTrue);
        expect(callCount, 1);
      },
    );

    test('fails with actionable failure when API key is missing', () async {
      final client = LearningAiClient(
        preferences: () => const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
        readTranslationKey: (_) async => null,
        storageDirectory: () async => tempDir,
      );

      await expectLater(
        client.lookupWord('fear', sentence: 'I must not fear.'),
        throwsA(
          isA<EmbyViewFailure>()
              .having((e) => e.code, 'code', 'learning_ai_credentials')
              .having((e) => e.reason, 'reason', contains('设置 → AI 字幕')),
        ),
      );
    });

    test('points missing-key and auth errors to phone settings path on phone and keeps desktop/TV path under forcePhone', () async {
      expect(
        learningAiSettingsPathLabel(
          isAndroid: true,
          isTV: false,
          flavor: 'embyview',
        ),
        '设置 → 外语学习 → AI 查词',
      );
      // Even when EMBYVIEW_FORCE_PHONE is enabled, Android TV and Windows must
      // keep the desktop/TV settings path; only macOS is forced to phone UI.
      expect(
        learningAiSettingsPathLabel(
          isAndroid: true,
          isTV: true,
          flavor: 'embyview',
          isMacOS: false,
          forcePhone: true,
        ),
        '设置 → AI 字幕',
      );
      expect(
        learningAiSettingsPathLabel(
          isAndroid: false,
          isTV: false,
          flavor: null,
          isMacOS: false,
          forcePhone: true,
        ),
        '设置 → AI 字幕',
      );
      expect(
        learningAiSettingsPathLabel(
          isAndroid: false,
          isTV: false,
          flavor: null,
          isMacOS: true,
          forcePhone: true,
        ),
        '设置 → 外语学习 → AI 查词',
      );
      expect(
        learningAiSettingsPathLabel(
          isAndroid: false,
          isTV: false,
          flavor: null,
          isMacOS: true,
          forcePhone: false,
        ),
        '设置 → AI 字幕',
      );

      final missingKeyClient = LearningAiClient(
        preferences: () => const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
        readTranslationKey: (_) async => null,
        storageDirectory: () async => tempDir,
        isPhone: true,
      );

      await expectLater(
        missingKeyClient.lookupWord('fear', sentence: 'I must not fear.'),
        throwsA(
          isA<EmbyViewFailure>()
              .having((e) => e.code, 'code', 'learning_ai_credentials')
              .having(
                (e) => e.reason,
                'reason',
                contains('设置 → 外语学习 → AI 查词'),
              ),
        ),
      );

      final unauthorizedClient = LearningAiClient(
        preferences: () => const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
        readTranslationKey: (_) async => 'invalid-key',
        storageDirectory: () async => tempDir,
        clientFactory: () => MockClient((_) async => http.Response('{}', 401)),
        isPhone: true,
      );

      await expectLater(
        unauthorizedClient.lookupWord('fear', sentence: 'I must not fear.'),
        throwsA(
          isA<EmbyViewFailure>()
              .having((e) => e.code, 'code', 'learning_ai_auth')
              .having(
                (e) => e.reason,
                'reason',
                contains('设置 → 外语学习 → AI 查词'),
              ),
        ),
      );
    });
  });

  test('LearningSpeech maps language hints to expected macOS voices', () {
    expect(LearningSpeech.preferredVoiceForLanguage('en-US'), 'Samantha');
    expect(LearningSpeech.preferredVoiceForLanguage('ja'), 'Kyoko');
    expect(LearningSpeech.preferredVoiceForLanguage('ko'), 'Yuna');
    expect(LearningSpeech.preferredVoiceForLanguage(null), isNull);
  });

  test('parseMacOsDictionaryDefinition extracts lemma, phonetic, POS and concise Chinese', () {
    const raw =
        'drowsy | BrE ˈdraʊzi, AmE ˈdraʊzi | adjective ① (sleepy) 昏昏欲睡的 hūnhūn yù shuì de▸ to feel drowsy 感觉困倦 ② (sleep-inducing) 令人昏昏欲睡的 lìng rén hūnhūn yù shuì de ‹afternoon, atmosphere›';
    final parsed = parseMacOsDictionaryDefinition('Drowsy', raw);
    expect(parsed, isNotNull);
    expect(parsed!.isFastLocal, isTrue);
    expect(parsed.lemma, 'drowsy');
    expect(parsed.phonetic, '/ˈdraʊzi/');
    expect(parsed.partOfSpeech, 'adj.');
    expect(parsed.contextMeaning, contains('昏昏欲睡的'));
    expect(parsed.contextMeaning, isNot(contains('hūnhūn')));
  });

  test(
    'LearningAiClient.translateSentence caches on disk and strips quotes',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'ev_ai_trans_test_',
      );
      addTearDown(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (await tempDir.exists()) {
          try {
            await tempDir.delete(recursive: true);
          } catch (_) {}
        }
      });
      var calls = 0;
      final client = LearningAiClient(
        preferences: () => const LocalPreferences(
          translationBaseUrl: 'https://api.example.com/v1',
          translationModel: 'gpt-4o-mini',
        ),
        readTranslationKey: (_) async => 'secret',
        storageDirectory: () async => tempDir,
        clientFactory: () => MockClient((req) async {
          calls++;
          final reqBody = jsonDecode(req.body) as Map<String, dynamic>;
          expect(reqBody['max_completion_tokens'], isA<int>());
          expect(reqBody.containsKey('max_tokens'), isFalse);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '「我觉得你有点犯困了。」'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final first = await client.translateSentence(
        "I think you're getting a bit drowsy.",
        language: 'eng',
        mediaTitle: '哈利·波特与密室',
      );
      expect(first, '我觉得你有点犯困了。');
      expect(calls, 1);

      final second = await client.translateSentence(
        "I think you're getting a bit drowsy.",
        language: 'eng',
        mediaTitle: '哈利·波特与密室',
      );
      expect(second, '我觉得你有点犯困了。');
      expect(calls, 1);
    },
  );
}
