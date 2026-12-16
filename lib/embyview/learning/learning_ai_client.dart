import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride, defaultTargetPlatform, kIsWeb;
import 'package:http/http.dart' as http;

import '../../util/platform_detection.dart';
import '../contracts/common.dart';
import '../contracts/learning.dart';
import '../contracts/preferences.dart';

const _kMaxCacheEntries = 2000;

/// Word cache entries from older prompts lack the learner supplement.
const _kWordCacheVersion = 'v2';

const _kForcePhoneLayout = bool.fromEnvironment('EMBYVIEW_FORCE_PHONE');

TargetPlatform _effectiveTargetPlatform() {
  if (debugDefaultTargetPlatformOverride != null) {
    return debugDefaultTargetPlatformOverride!;
  }
  if (!kIsWeb) {
    if (Platform.isAndroid) return TargetPlatform.android;
    if (Platform.isIOS) return TargetPlatform.iOS;
    if (Platform.isMacOS) return TargetPlatform.macOS;
    if (Platform.isWindows) return TargetPlatform.windows;
    if (Platform.isLinux) return TargetPlatform.linux;
  }
  return defaultTargetPlatform;
}

/// Settings path label pointing users to where the AI lookup endpoint & API
/// key live on the current platform:
/// - Phone: 「设置 → 外语学习 → AI 查词」
/// - Desktop & TV: 「设置 → AI 字幕」
String learningAiSettingsPathLabel({bool? isPhone}) {
  final target = _effectiveTargetPlatform();
  final phone =
      isPhone ??
      (_kForcePhoneLayout ||
          ((target == TargetPlatform.android || target == TargetPlatform.iOS) &&
              !PlatformDetection.isTvDevice &&
              !PlatformDetection.isTV));
  return phone ? '设置 → 外语学习 → AI 查词' : '设置 → AI 字幕';
}

/// OpenAI-compatible AI word lookup & sentence grammar breakdown client with
/// local persistent disk cache. Reuses the user's configured translation endpoint
/// and keychain secret from [MachinePreferences].
final class LearningAiClient {
  LearningAiClient({
    required this.preferences,
    required this.readTranslationKey,
    required Future<Directory> Function() storageDirectory,
    http.Client Function()? clientFactory,
    this.requestTimeout = const Duration(seconds: 30),
    this.isPhone,
  }) : _storageDirectory = storageDirectory,
       _clientFactory = clientFactory ?? http.Client.new;

  final LocalPreferences Function() preferences;
  final Future<String?> Function(Uri base) readTranslationKey;
  final Future<Directory> Function() _storageDirectory;
  final http.Client Function() _clientFactory;
  final Duration requestTimeout;
  final bool? isPhone;

  String get _settingsPath => learningAiSettingsPathLabel(isPhone: isPhone);

  final Map<String, Map<String, dynamic>> _wordCache = {};
  final Map<String, Map<String, dynamic>> _sentenceCache = {};
  final Map<String, String> _translationCache = {};
  Future<void>? _loaded;
  bool _dirty = false;

  Future<void> _ensureLoaded() => _loaded ??= _loadDiskCache();

  Future<File> _cacheFile() async {
    final dir = await _storageDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/lookup_cache.json');
  }

  Future<void> _loadDiskCache() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final words = decoded['words'];
      if (words is Map) {
        for (final entry in words.entries) {
          if (entry.value is Map &&
              entry.key.toString().startsWith('$_kWordCacheVersion|')) {
            _wordCache[entry.key.toString()] =
                Map<String, dynamic>.from(entry.value as Map);
          }
        }
      }
      final sentences = decoded['sentences'];
      if (sentences is Map) {
        for (final entry in sentences.entries) {
          if (entry.value is Map) {
            _sentenceCache[entry.key.toString()] =
                Map<String, dynamic>.from(entry.value as Map);
          }
        }
      }
      final translations = decoded['translations'];
      if (translations is Map) {
        for (final entry in translations.entries) {
          final v = entry.value?.toString().trim() ?? '';
          if (v.isNotEmpty) {
            _translationCache[entry.key.toString()] = v;
          }
        }
      }
    } catch (_) {
      // Corrupt cache is safely ignored and overwritten on next save.
    }
  }

  Future<void> _saveDiskCache() async {
    if (!_dirty) return;
    _dirty = false;
    try {
      _trimMap(_wordCache, _kMaxCacheEntries);
      _trimMap(_sentenceCache, _kMaxCacheEntries ~/ 2);
      while (_translationCache.length > _kMaxCacheEntries) {
        _translationCache.remove(_translationCache.keys.first);
      }
      final file = await _cacheFile();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'words': _wordCache,
          'sentences': _sentenceCache,
          'translations': _translationCache,
        }),
      );
      await tmp.rename(file.path);
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  void _trimMap(Map<String, Map<String, dynamic>> map, int limit) {
    while (map.length > limit) {
      map.remove(map.keys.first);
    }
  }

  String _wordCacheKey(String word, String sentence, String? language) =>
      '$_kWordCacheVersion|${normalizeLearningWord(word)}|${sentence.trim().toLowerCase()}|${(language ?? '').trim().toLowerCase()}';

  String _sentenceCacheKey(String sentence, String? language) =>
      '${sentence.trim().toLowerCase()}|${(language ?? '').trim().toLowerCase()}';

  Future<({Uri url, String model, String key})> _resolveEndpoint() async {
    final prefs = preferences();
    final base = parseTranslationBaseUrl(prefs.translationBaseUrl);
    final model = prefs.translationModel.trim();
    if (base == null) {
      throw EmbyViewFailure(
        '请在「$_settingsPath」中填写有效的 AI 服务地址。',
        code: 'learning_ai_url',
      );
    }
    if (model.isEmpty) {
      throw EmbyViewFailure(
        '请在「$_settingsPath」中填写模型名称。',
        code: 'learning_ai_model',
      );
    }
    final key = (await readTranslationKey(base))?.trim();
    if (key == null || key.isEmpty) {
      throw EmbyViewFailure(
        '请在「$_settingsPath」中填写 API 密钥，以启用 AI 语境查词与整句精讲。',
        code: 'learning_ai_credentials',
      );
    }
    final cleanPath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return (
      url: base.replace(path: '$cleanPath/chat/completions'),
      model: model,
      key: key,
    );
  }

  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  }) async {
    await _ensureLoaded();
    final trimmedWord = word.trim();
    if (trimmedWord.isEmpty) {
      throw const EmbyViewFailure('请选择要查询的单词。');
    }
    final key = _wordCacheKey(trimmedWord, sentence, language);
    final cached = _wordCache[key];
    if (cached != null) {
      return WordLookupResult.fromJson(cached, fromCache: true);
    }

    final endpoint = await _resolveEndpoint();
    final prompt = [
      '请根据以下影视台词语境，用简洁中文为学习者讲解目标词，并只返回严格 JSON 对象（不要任何多余说明，不要给词形变化）：',
      '{"word":"原词","lemma":"词元/原型","phonetic":"国际音标或假名读音","partOfSpeech":"词性简写如 n./v./adj.","contextMeaning":"在本句语境下的贴切中文释义（简洁准确）","commonMeaning":"常见基础释义（可简短列出1-2个）","collocations":["2-3 个常见搭配，每项形如 搭配 中文"],"synonyms":["1-3 个近义词"],"antonyms":["0-2 个反义词，没有则空数组"],"examples":[{"en":"1-2 个地道例句","zh":"中文翻译"}],"notes":"简短语感提示（没有则留空字符串）"}',
      '',
      if (mediaTitle != null && mediaTitle.trim().isNotEmpty) '作品：${mediaTitle.trim()}',
      if (language != null && language.trim().isNotEmpty) '台词语言：${language.trim()}',
      '目标词：$trimmedWord',
      '原句：${sentence.trim()}',
      if (translation != null && translation.trim().isNotEmpty) '参考译文：${translation.trim()}',
    ].join('\n');

    final json = await _callChatJson(
      endpoint,
      system: '你是精通影视外语教学的词典助手。只输出合法 JSON，字段值简洁自然。',
      user: prompt,
      maxTokens: 560,
    );

    final result = WordLookupResult(
      word: (json['word']?.toString().trim().isNotEmpty == true)
          ? json['word'].toString().trim()
          : trimmedWord,
      lemma: (json['lemma']?.toString().trim().isNotEmpty == true)
          ? json['lemma'].toString().trim()
          : trimmedWord,
      phonetic: (json['phonetic'] ?? '').toString().trim(),
      partOfSpeech: (json['partOfSpeech'] ?? json['pos'] ?? '').toString().trim(),
      contextMeaning: (json['contextMeaning'] ?? json['meaning'] ?? '').toString().trim(),
      commonMeaning: (json['commonMeaning'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      fromCache: false,
      collocations: _strings(json['collocations'], 3),
      synonyms: _strings(json['synonyms'], 3),
      antonyms: _strings(json['antonyms'], 2),
      examples: WordExample.listFromJson(json['examples']).take(2).toList(),
    );
    _wordCache[key] = result.toJson();
    _dirty = true;
    unawaited(_saveDiskCache());
    return result;
  }

  static List<String> _strings(Object? raw, int max) => [
    for (final item in (raw is List ? raw : const []))
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ].take(max).toList();

  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) async {
    await _ensureLoaded();
    final trimmed = sentence.trim();
    if (trimmed.isEmpty) {
      throw const EmbyViewFailure('当前没有可解析的台词。');
    }
    final key = _sentenceCacheKey(trimmed, language);
    final cached = _sentenceCache[key];
    if (cached != null) {
      return SentenceAnalysisResult.fromJson(cached, fromCache: true);
    }

    final endpoint = await _resolveEndpoint();
    final prompt = [
      '请精讲以下影视台词的语法结构、固定搭配和地道语感，只返回严格 JSON 对象（不要多余文字）：',
      '{"translation":"自然贴切的中文翻译","structure":"一句话点明核心句型/时态/语法结构","keyPhrases":[{"phrase":"重点词组或表达","meaning":"简明中文解释"}],"notes":"口语语气、省略、文化背景或易错点（1-2句，没有可留空）"}',
      '',
      if (mediaTitle != null && mediaTitle.trim().isNotEmpty) '作品：${mediaTitle.trim()}',
      if (language != null && language.trim().isNotEmpty) '台词语言：${language.trim()}',
      '台词：$trimmed',
      if (translation != null && translation.trim().isNotEmpty) '字幕译文：${translation.trim()}',
    ].join('\n');

    final json = await _callChatJson(
      endpoint,
      system: '你是影视外语精讲导师。讲解紧扣口语语境、重点突出、绝不啰嗦，只输出合法 JSON。',
      user: prompt,
      maxTokens: 420,
    );

    final phrases = <SentenceKeyPhrase>[
      for (final raw in (json['keyPhrases'] as List? ?? const []))
        if (raw is Map)
          SentenceKeyPhrase(
            phrase: (raw['phrase'] ?? '').toString().trim(),
            meaning: (raw['meaning'] ?? '').toString().trim(),
          ),
    ].where((p) => p.phrase.isNotEmpty).toList(growable: false);

    final result = SentenceAnalysisResult(
      sentence: trimmed,
      translation: (json['translation']?.toString().trim().isNotEmpty == true)
          ? json['translation'].toString().trim()
          : (translation?.trim() ?? ''),
      structure: (json['structure'] ?? '').toString().trim(),
      keyPhrases: phrases,
      notes: (json['notes'] ?? '').toString().trim(),
      fromCache: false,
    );
    _sentenceCache[key] = result.toJson();
    _dirty = true;
    unawaited(_saveDiskCache());
    return result;
  }

  Future<String> translateSentence(
    String sentence, {
    String? language,
    String? mediaTitle,
  }) async {
    await _ensureLoaded();
    final trimmed = sentence.trim();
    if (trimmed.isEmpty) return '';
    final key = _sentenceCacheKey(trimmed, language);
    final cached = _translationCache[key];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final endpoint = await _resolveEndpoint();
    final prompt = [
      if (mediaTitle != null && mediaTitle.trim().isNotEmpty)
        '作品：${mediaTitle.trim()}',
      if (language != null && language.trim().isNotEmpty)
        '语言：${language.trim()}',
      '台词：$trimmed',
    ].join('\n');

    final raw = await _callChatContent(
      endpoint,
      system: '你是专业影视字幕翻译。只输出自然地道的一行简体中文译文，不要加引号、前缀或解释。',
      user: prompt,
      maxTokens: 120,
    );
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'^[「『"“]+|[」』"”]+$'), '')
        .replaceAll(RegExp(r'\s*\n+\s*'), ' ')
        .trim();
    if (cleaned.isEmpty) {
      throw const EmbyViewFailure('未能获取译文，请重试。', retryable: true);
    }
    _translationCache[key] = cleaned;
    _dirty = true;
    unawaited(_saveDiskCache());
    return cleaned;
  }

  Future<Map<String, dynamic>> _callChatJson(
    ({Uri url, String model, String key}) endpoint, {
    required String system,
    required String user,
    int? maxTokens,
  }) async {
    final content = await _callChatContent(
      endpoint,
      system: system,
      user: user,
      maxTokens: maxTokens,
    );
    return _extractJsonObject(content);
  }

  Future<String> _callChatContent(
    ({Uri url, String model, String key}) endpoint, {
    required String system,
    required String user,
    int? maxTokens,
  }) async {
    final client = _clientFactory();
    try {
      final body = <String, dynamic>{
        'model': endpoint.model,
        'temperature': 0.2,
        'messages': [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': user},
        ],
      };
      if (maxTokens != null) {
        body['max_tokens'] = maxTokens;
      }
      final response = await client
          .post(
            endpoint.url,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Bearer ${endpoint.key}',
            },
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw EmbyViewFailure(
          'AI 密钥无效或无权限，请检查「$_settingsPath」。',
          code: 'learning_ai_auth',
          httpStatus: response.statusCode,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw EmbyViewFailure(
          'AI 服务返回异常（HTTP ${response.statusCode}），请稍后重试。',
          retryable: true,
          code: 'learning_ai_http',
          httpStatus: response.statusCode,
        );
      }

      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (payload is! Map) {
        throw const EmbyViewFailure('AI 返回格式无法解析，请重试。', retryable: true);
      }
      final choices = payload['choices'];
      final first = choices is List && choices.isNotEmpty ? choices.first : null;
      final message = first is Map ? first['message'] : null;
      return message is Map ? message['content']?.toString() ?? '' : '';
    } on EmbyViewFailure {
      rethrow;
    } on TimeoutException {
      throw const EmbyViewFailure('AI 查词超时，请检查网络后重试。', retryable: true);
    } catch (error) {
      throw EmbyViewFailure('无法连接 AI 服务：$error', retryable: true);
    } finally {
      client.close();
    }
  }

  Map<String, dynamic> _extractJsonObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const EmbyViewFailure('AI 未返回有效内容，请重试。', retryable: true);
    }
    var candidate = trimmed;
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false)
        .firstMatch(trimmed);
    if (fence != null) {
      candidate = fence.group(1)!.trim();
    }
    final firstBrace = candidate.indexOf('{');
    final lastBrace = candidate.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      candidate = candidate.substring(firstBrace, lastBrace + 1);
    }
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    throw const EmbyViewFailure('AI 释义结果格式异常，请重试。', retryable: true);
  }
}
