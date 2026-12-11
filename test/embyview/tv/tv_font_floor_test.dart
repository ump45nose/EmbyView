import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/data/build_info.dart';
import 'package:moonfin/embyview/logic/settings/settings_state.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/tv/home/home.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/learning/learning.dart';
import 'package:moonfin/embyview/ui/tv/login/login.dart';
import 'package:moonfin/embyview/ui/tv/player/player.dart';
import 'package:moonfin/embyview/ui/tv/saver/saver.dart';
import 'package:moonfin/embyview/ui/tv/settings/settings.dart';

import 'tv_test_helpers.dart';

const WallQuery _kMovieWallQuery = (
  scope: ZoneWallScope('movie'),
  sort: WallSort.added,
  sortOrder: null,
  watched: WatchFilter.all,
  genreId: null,
  years: null,
  technology: null,
);

MediaCard _card(
  String id,
  String title, {
  MediaKind kind = MediaKind.movie,
  int year = 2024,
  String? seriesId,
  String? seriesName,
  int? seasonNumber,
  int? episodeNumber,
}) {
  final ref = SpyArtworkRef(id);
  final plan = ArtworkPlan(
    layers: [ArtworkLayer(source: ref, fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
  return MediaCard(
    id: id,
    kind: kind,
    title: title,
    seriesId: seriesId,
    seriesName: seriesName,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    year: year,
    rating: '8.9',
    overview: '$title 的完整剧情简介，用于检验双主题电视端字号下限与排版。',
    duration: const Duration(minutes: 52),
    art: CardArtwork(
      landscape: plan,
      poster: plan,
      stage: plan,
      backdrops: [ref],
      logo: SpyArtworkRef('${id}_logo'),
    ),
  );
}

class _FloorAccounts extends FakeTvAccounts {
  _FloorAccounts({super.initial});
  @override
  Future<void> retryConnection() async {}
}

class _FloorImmersion extends FakeTvImmersion {
  final _changes = StreamController<ImmersionSnapshot>.broadcast(sync: true);
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;
  @override
  Future<void> playTheme(PreviewRef? song) async {}
  @override
  Future<void> setThemeMuted(bool muted) async {}
  Future<void> close() => _changes.close();
}

class _FloorPrefs extends FakeTvPreferences {
  _FloorPrefs(ThemeMode mode) : super(LocalPreferences(theme: mode));

  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {SecretKind.assrt};

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => current.mediaFolder;
}

class _FloorWallListing implements WallListing {
  _FloorWallListing(this._items) : info = WallInfo(total: _items.length);
  final List<MediaCard> _items;
  @override
  final WallInfo info;
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    if (offset >= _items.length) return Page(items: const [], total: _items.length);
    final end = (offset + limit).clamp(0, _items.length);
    return Page(items: _items.sublist(offset, end), total: _items.length);
  }
}

class _FloorData extends Fake implements EmbyViewData {
  _FloorData() {
    movie = _card('m_dune', '沙丘：第二部', year: 2024);
    series = _card('s_bb', '绝命毒师', kind: MediaKind.series, year: 2008);
    ep5 = _card(
      'ep_5',
      '破损',
      kind: MediaKind.episode,
      seriesId: 's_bb',
      seriesName: '绝命毒师',
      seasonNumber: 2,
      episodeNumber: 5,
    );
    ep6 = _card(
      'ep_6',
      '躲猫猫',
      kind: MediaKind.episode,
      seriesId: 's_bb',
      seriesName: '绝命毒师',
      seasonNumber: 2,
      episodeNumber: 6,
    );
    leadActor = PersonCredit(
      id: 'p_1',
      name: '布莱恩·克兰斯顿',
      role: '演员',
      character: 'Walter White',
      avatar: SpyArtworkRef('p_1'),
    );
    season2 = const SeasonSummary(id: 'sea_2', name: '第 2 季', number: 2, total: 13);
    zoneTiles = const [
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 120, unit: '部'),
      ZoneTile(id: 'tv', name: '剧集', iconKey: 'nav_tv', colorSlot: 2, total: 48, unit: '部'),
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 3, total: 36, unit: '部'),
    ];
  }

  late final MediaCard movie;
  late final MediaCard series;
  late final MediaCard ep5;
  late final MediaCard ep6;
  late final PersonCredit leadActor;
  late final SeasonSummary season2;
  late final List<ZoneTile> zoneTiles;

  @override
  Future<List<ZoneTile>> zones() async => zoneTiles;

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) async => HomeData(
    zones: zoneTiles,
    continueWatching: [
      ResumeCard(
        card: ep5,
        target: const PlayTarget(itemId: 'ep_5', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 5),
        position: const Duration(minutes: 16),
        duration: const Duration(minutes: 47),
      ),
    ],
    recentMovies: HomeShelf(id: 'rm', title: '最近添加 · 电影', items: [movie], total: 1),
    series: HomeShelf(id: 'rs', title: '剧集', items: [series], total: 1),
  );

  @override
  Future<ZoneData> zone(String zoneId) async => ZoneData(
    zone: zoneTiles.first,
    all: _kMovieWallQuery,
    addedThisMonth: 6,
    recommendations: [HomeRecommendation(card: movie, reason: RecommendationReason.daily)],
    continueWatching: [
      ResumeCard(
        card: movie,
        target: const PlayTarget(itemId: 'm_dune'),
        position: const Duration(minutes: 20),
        duration: const Duration(minutes: 166),
      ),
    ],
    latest: HomeShelf(id: 'latest', title: '近期热门', items: [movie, series], total: 2),
    genreCounts: const [
      FacetOption(value: '科幻', label: '科幻', count: 24),
      FacetOption(value: '剧情', label: '剧情', count: 18),
    ],
    collage: [SpyArtworkRef('c1'), SpyArtworkRef('c2')],
  );

  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();

  @override
  Future<WallListing> openWall(WallQuery query) async => _FloorWallListing([movie, series]);

  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets(
    sorts: [
      FacetOption(value: WallSort.added, label: '最近添加'),
      FacetOption(value: WallSort.title, label: '片名 A–Z'),
    ],
    watched: [
      FacetOption(value: WatchFilter.all, label: '全部'),
      FacetOption(value: WatchFilter.unplayed, label: '未看'),
    ],
    genres: [
      FacetOption(value: 'g_scifi', label: '科幻', count: 24),
      FacetOption(value: 'g_drama', label: '剧情', count: 18),
    ],
    years: [
      FacetOption(value: YearRange(from: 2020, to: 2026), label: '2020 年代'),
    ],
    technologies: [
      FacetOption(value: TechFilter.uhd4k, label: '4K'),
    ],
  );

  @override
  Future<ZoneFacets> customZoneFacets() async => const ZoneFacets(
    libraries: [FacetOption(value: 'lib_m', label: '电影库', count: 120)],
    genres: [FacetOption(value: '科幻', label: '科幻', count: 24)],
    technologies: [FacetOption(value: TechFilter.uhd4k, label: '4K', count: 30)],
  );

  @override
  Future<MediaDetail> detail(String itemId) async {
    if (itemId == 's_bb') {
      return MediaDetail(
        card: series,
        tagline: '化学老师的双面人生',
        episodeCount: 62,
        playTarget: const PlayTarget(itemId: 'ep_5', seriesId: 's_bb', seasonId: 'sea_2', episodeNumber: 5),
      );
    }
    return MediaDetail(
      card: movie,
      tagline: '愿你的刀刃碎裂',
      versions: const [
        MediaVersion(
          id: 'v_4k',
          name: '2160p Remux',
          resolution: '2160p',
          videoRange: 'HDR10',
          audioLabel: 'TrueHD 7.1',
          sizeBytes: 68 * 1024 * 1024 * 1024,
        ),
        MediaVersion(
          id: 'v_1080',
          name: '1080p WEB-DL',
          resolution: '1080p',
          audioLabel: 'DDP 5.1',
          sizeBytes: 12 * 1024 * 1024 * 1024,
        ),
      ],
      rememberedVersionId: 'v_4k',
      playTarget: const PlayTarget(itemId: 'm_dune', mediaSourceId: 'v_4k'),
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => [season2];

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async => SeasonEpisodes(
    season: season2,
    episodes: [
      EpisodeCard(card: ep5, episodeNumber: 5, played: false, resumePosition: const Duration(minutes: 16)),
      EpisodeCard(card: ep6, episodeNumber: 6, played: false),
    ],
    playedCount: 0,
  );

  @override
  Future<MediaQuality?> quality(String itemId) async =>
      const MediaQuality(resolution: '2160p', audioLabel: 'TrueHD 7.1', origin: MediaOrigin.direct115);

  @override
  Future<List<PersonCredit>> people(String itemId) async => [leadActor];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async => [movie, series];

  @override
  Future<CollectionDetail> collection(String collectionId) async => CollectionDetail(
    card: _card(collectionId, '沙丘系列合集', kind: MediaKind.collection),
    rawName: '沙丘系列合集',
    items: [CollectionItem(card: movie)],
  );

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async => PersonDetail(
    id: personId,
    name: name ?? '布莱恩·克兰斯顿',
    primaryRole: roleHint ?? '演员',
    overview: '美国演员、编剧与导演，代表作《绝命毒师》。',
    works: [PersonWork(card: series, role: PersonWorkRole.actor, character: 'Walter White')],
  );

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async =>
      const SearchLanding(recentTerms: ['沙丘', '绝命毒师']);

  @override
  Future<SearchResults> search(
    String query, {
    String? zoneId,
    int offset = 0,
    int limit = 20,
  }) async => SearchResults(
    bestMatch: movie,
    groups: [
      SearchGroup(libraryId: 'movies', name: '电影', items: [movie], total: 1),
    ],
    total: 1,
  );
}

class _FloorSubPanel extends FakeTvSubtitlePanel {
  _FloorSubPanel(super.snapshot);

  @override
  Future<List<SubtitleSearchGroup>> search(String? text) async => const [
    SubtitleSearchGroup(
      source: SubtitleSource.assrt,
      candidates: [
        SubtitleCandidate(
          id: 'cand_1',
          source: SubtitleSource.assrt,
          name: 'Breaking.Bad.S02E05.2160p.BluRay.chs&eng.ass',
          language: 'chi',
          format: 'ass',
        ),
      ],
    ),
  ];
}

class _FloorLearning implements EmbyViewLearning {
  _FloorLearning(List<VocabEntry> initial) : _entries = [...initial];
  final List<VocabEntry> _entries;
  final _ctrl = StreamController<List<VocabEntry>>.broadcast(sync: true);

  @override
  List<VocabEntry> get vocab => List.unmodifiable(_entries);
  @override
  Stream<List<VocabEntry>> get vocabChanges => _ctrl.stream;
  @override
  Future<void> load() async {}
  @override
  bool containsWord(String word, {String? itemId}) => findWord(word, itemId: itemId) != null;
  @override
  VocabEntry? findWord(String word, {String? itemId}) {
    final norm = normalizeLearningWord(word);
    return _entries.where((e) => e.normalizedWord == norm && (itemId == null || e.itemId == itemId)).firstOrNull;
  }

  @override
  Future<WordLookupResult?> lookupWordFast(String word, {String? language}) async => WordLookupResult(
    word: word,
    lemma: normalizeLearningWord(word),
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

  @override
  Future<WordLookupResult> lookupWord(
    String word, {
    required String sentence,
    String? translation,
    String? language,
    String? mediaTitle,
  }) async => WordLookupResult(
    word: word,
    lemma: normalizeLearningWord(word),
    phonetic: '/rɪdʒ/',
    partOfSpeech: 'n.',
    contextMeaning: '指城北的分水岭防线',
    commonMeaning: '山脊，山脉',
    collocations: const ['cross a ridge'],
    synonyms: const ['crest'],
  );

  @override
  Future<String> translateSentence(String sentence, {String? language, String? mediaTitle}) async => '我们必须翻过山脊线。';

  @override
  Future<SentenceAnalysisResult> analyzeSentence(
    String sentence, {
    String? translation,
    String? language,
    String? mediaTitle,
  }) async => SentenceAnalysisResult(
    sentence: sentence,
    translation: translation ?? '我们必须翻过山脊线。',
    structure: 'must + 动词原形表示强烈必要',
    keyPhrases: const [SentenceKeyPhrase(phrase: 'cross the ridge', meaning: '翻过山脊线')],
  );

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) async => entry;
  @override
  Future<void> updateVocab(String id, VocabEntry Function(VocabEntry) update) async {}
  @override
  Future<void> removeVocab(String id) async {}
  @override
  Future<void> setMastered(String id, bool mastered) async {}
  @override
  Future<void> speak(String text, {String? language}) async {}
  @override
  Future<void> stopSpeaking() async {}
  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) => '';
  @override
  String exportMarkdown(Iterable<VocabEntry> entries) => '';

  @override
  Future<void> close() => _ctrl.close();
}

VocabEntry _sampleVocab(String id, String word) => VocabEntry(
  id: id,
  word: word,
  phonetic: '/rɪdʒ/',
  partOfSpeech: 'n.',
  meaning: '山脊，山脉',
  contextMeaning: '山脊线',
  sentenceForeign: 'We must cross the ridge before nightfall.',
  sentenceTranslation: '天黑前我们必须翻过山脊线。',
  itemId: 'ep_5',
  itemTitle: '绝命毒师 S02E05',
  timestamp: const Duration(minutes: 16, seconds: 20),
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
  examTags: const [ExamTag.toefl, ExamTag.ielts],
  collins: 3,
  oxford3000: true,
  frequencyRank: 4120,
  collocations: const ['cross a ridge'],
  synonyms: const ['crest'],
);

PlaybackSnapshot _richPlayerSnapshot({
  PlaybackPhase phase = PlaybackPhase.playing,
  TimeRange? introRange,
  CreditsPromptState creditsPrompt = CreditsPromptState.hidden,
  EmbyViewFailure? failure,
}) {
  final base = sampleTvEpisodeSnapshot(
    phase: phase,
    introRange: introRange,
    creditsPrompt: creditsPrompt,
    failure: failure,
    audioOutput: const AudioOutputSnapshot(
      switchingSupported: true,
      current: AudioOutputDevice(
        id: 'bt_xm5',
        name: 'Sony WH-1000XM5 降噪耳机',
        kind: AudioOutputKind.bluetooth,
      ),
      devices: [
        AudioOutputDevice(id: 'hdmi_1', name: '功放', kind: AudioOutputKind.hdmi),
        AudioOutputDevice(id: 'bt_xm5', name: 'Sony WH-1000XM5 降噪耳机', kind: AudioOutputKind.bluetooth),
      ],
      delivery: AudioDelivery.decoded,
      lastBluetoothDeviceId: 'bt_xm5',
      lastBluetoothDeviceName: 'Sony WH-1000XM5 降噪耳机',
    ),
  );
  return PlaybackSnapshot(
    generation: base.generation,
    target: base.target,
    item: MediaCard(
      id: 'ep_5',
      kind: MediaKind.episode,
      title: '破损与抉择：长标题边界测试',
      seriesId: 's_bb',
      seriesName: '绝命毒师：完整珍藏版',
      seasonNumber: 2,
      episodeNumber: 5,
      overview: base.item!.overview,
      duration: base.duration,
      art: CardArtwork(
        landscape: ArtworkPlan(layers: [ArtworkLayer(source: SpyArtworkRef('ep_land'))]),
        logo: SpyArtworkRef('ep_logo'),
      ),
    ),
    phase: phase,
    position: base.position,
    duration: base.duration,
    bufferedUntil: base.bufferedUntil,
    quality: const MediaQuality(resolution: '2160p', audioLabel: 'TrueHD 7.1 Atmos', origin: MediaOrigin.direct115),
    chapters: base.chapters,
    audioTracks: const [
      PlaybackTrack(id: 'a_en', name: '英语 TrueHD 7.1 Atmos', language: 'eng', source: PlaybackTrackSource.embedded, format: 'TrueHD', layout: '7.1'),
      PlaybackTrack(id: 'a_zh', name: '国语配音 DDP 5.1', language: 'chi', source: PlaybackTrackSource.embedded, format: 'EAC3', layout: '5.1'),
    ],
    subtitleTracks: const [
      PlaybackTrack(id: 'sub_en', name: 'English (SRT)', language: 'eng', source: PlaybackTrackSource.nas, format: 'srt'),
      PlaybackTrack(id: 'sub_zh', name: '中文（简体 · NAS 外挂）', language: 'chi', source: PlaybackTrackSource.nas, format: 'ass'),
    ],
    selectedAudioId: 'a_en',
    selectedSubtitleId: 'sub_en',
    secondarySubtitleId: 'sub_zh',
    playbackSpeed: 1.25,
    stats: const PlaybackStats(
      playMethod: PlaybackMethod.directPlay,
      videoCodec: 'HEVC Main 10',
      videoWidth: 3840,
      videoHeight: 2160,
      videoFrameRate: 23.976,
      videoRange: 'HDR10',
      videoBitrateBps: 48500000,
      audioCodec: 'TrueHD Atmos',
      audioChannelLayout: '7.1',
      audioBitrateBps: 4200000,
      subtitleTitle: '中文（简体 · NAS 外挂）',
      subtitleFormat: 'ass',
      origin: MediaOrigin.direct115,
    ),
    previousEpisode: base.previousEpisode,
    nextEpisode: base.nextEpisode,
    creditsPrompt: creditsPrompt,
    introRange: introRange,
    audioOutput: base.audioOutput,
    failure: failure,
  );
}

SubtitleSnapshot _richSubtitleSnapshot() => const SubtitleSnapshot(
  generation: 1,
  selectedTrackId: 'sub_en',
  secondaryTrackId: 'sub_zh',
  cues: [
    SubtitleCue(
      id: 'c1',
      start: Duration(minutes: 16, seconds: 15),
      end: Duration(minutes: 16, seconds: 25),
      text: 'We must cross the ridge before nightfall.',
    ),
    SubtitleCue(
      id: 'c2',
      start: Duration(minutes: 16, seconds: 26),
      end: Duration(minutes: 16, seconds: 34),
      text: 'Stay alert and watch the canyon.',
    ),
  ],
  secondaryCues: [
    SubtitleCue(
      id: 's1',
      start: Duration(minutes: 16, seconds: 15),
      end: Duration(minutes: 16, seconds: 25),
      text: '天黑前我们必须翻过山脊线。',
    ),
  ],
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Widget _appShell(Widget home) => WidgetsApp(
  color: const Color(0xFF09090B),
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (ctx, _, _) => builder(ctx),
  ),
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    evTvRegisterPlayerDrawerSlots();
    evTvRegisterPlayerPanelSlots();
    evTvRegisterLearningSlots();
  });

  test('C8.1.1 static scan: zero legacy font methods and zero < 28 literal fontSize in lib/embyview/ui/tv', () {
    final tvDir = Directory('lib/embyview/ui/tv');
    expect(tvDir.existsSync(), isTrue);

    final dartFiles = tvDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(dartFiles, isNotEmpty);

    final legacyRe = RegExp(r'\b(auxFont|bodyFont|displayFont)\s*\(|\b(minAuxFontDu|minBodyFontDu)\b');
    final literalFontRe = RegExp(r'fontSize\s*:\s*(?:[a-zA-Z_][a-zA-Z0-9_]*\.dp\(\s*)?(\d+(?:\.\d+)?)');
    final emojiTriangleRe = RegExp('[\u25C0\u25B6]');

    final legacyHits = <String>[];
    final smallFontHits = <String>[];
    final emojiTriangleHits = <String>[];

    for (final file in dartFiles) {
      final path = file.path.replaceAll('\\', '/');
      final content = file.readAsStringSync();
      for (final m in legacyRe.allMatches(content)) {
        legacyHits.add('$path: ${m.group(0)}');
      }
      if (!path.endsWith('/ev_tv_shader_warmup.dart')) {
        for (final m in literalFontRe.allMatches(content)) {
          final size = double.tryParse(m.group(1)!);
          if (size != null && size < EvTvScale.minFontDu) {
            smallFontHits.add('$path: ${m.group(0)}');
          }
        }
      }
      if (!path.endsWith('/ev_tv_glass.dart') && !path.endsWith('/ev_tv_voice_field.dart')) {
        final codeOnly = content
            .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
            .replaceAll(RegExp(r'(^|\s)//.*$', multiLine: true), '');
        for (final m in emojiTriangleRe.allMatches(codeOnly)) {
          emojiTriangleHits.add('$path: U+${m.group(0)!.codeUnitAt(0).toRadixString(16).toUpperCase()}');
        }
      }
    }

    expect(legacyHits, isEmpty, reason: 'Legacy TV font helpers found:\n${legacyHits.join('\n')}');
    expect(smallFontHits, isEmpty, reason: 'Literal fontSize < 28 found:\n${smallFontHits.join('\n')}');
    expect(
      emojiTriangleHits,
      isEmpty,
      reason: 'Bare Unicode triangle emoji (U+25C0/U+25B6) found outside EvTvKeyCap mapping; use U+25C4/U+25BA:\n${emojiTriangleHits.join('\n')}',
    );
  });

  for (final themeMode in [ThemeMode.cinema, ThemeMode.paper]) {
    testWidgets('C8.1.2a all 12 TV browse & admin pages satisfy >= 28du effective font in ${themeMode.name}', (tester) async {
      configureTvTestViewport(tester);

      final prefs = _FloorPrefs(themeMode);
      final accounts = _FloorAccounts(
        initial: const AccountSnapshot(
          phase: AccountPhase.signedIn,
          current: AccountProfile(id: 'u1', displayName: '客厅账号', serverId: 's1'),
          profiles: [
            AccountProfile(id: 'u1', displayName: '客厅账号', serverId: 's1'),
            AccountProfile(id: 'u2', displayName: '儿童模式', serverId: 's1'),
          ],
          serverName: '家里 Emby',
          serverAddress: 'http://192.0.2.10:8096',
          connection: ConnectionState.connected,
          sessionId: 'sess_floor',
        ),
      );
      final data = _FloorData();
      final idle = FakeTvIdle();
      final voice = FakeTvVoice();
      final immersion = _FloorImmersion();
      final subPanel = _FloorSubPanel(_richSubtitleSnapshot());
      final subtitles = FakeTvSubtitles(subPanel);
      final learning = _FloorLearning([_sampleVocab('v1', 'ridge')]);
      final emptyLearning = _FloorLearning(const []);

      addTearDown(() async {
        await prefs.close();
        await accounts.close();
        await idle.close();
        await voice.close();
        await immersion.close();
        await subPanel.close();
        await learning.close();
        await emptyLearning.close();
      });

      EmbyViewServices makeServices({EmbyViewLearning? vocabSvc}) => EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_floor',
        data: data,
        subtitles: subtitles,
        immersion: immersion,
        idle: idle,
        voice: voice,
        learning: vocabSvc ?? learning,
      );

      Future<void> checkHostRoute(EvTvRoute route, {EmbyViewLearning? vocabSvc, Future<void> Function()? afterMount}) async {
        final nav = EvTvNavController(initialRoute: route, idle: idle);
        await tester.pumpWidget(_appShell(EvTvAppHost(services: makeServices(vocabSvc: vocabSvc), navController: nav)));
        await _settle(tester);
        expectTvMinFont(tester);
        if (afterMount != null) await afterMount();
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        nav.dispose();
      }

      // 1. Home & 2. Zone
      await checkHostRoute(const EvTvHomeRoute());
      await checkHostRoute(const EvTvZoneRoute('movie', title: '电影'));

      // 3. Wall + sort & filter popovers
      await checkHostRoute(
        const EvTvWallRoute(_kMovieWallQuery, zoneId: 'movie', title: '电影'),
        afterMount: () async {
          await tester.tap(find.byKey(const Key('ev_tv_wall_sort_button')));
          await _settle(tester);
          expect(find.byKey(const Key('ev_tv_wall_sort_popover')), findsOneWidget);
          expectTvMinFont(tester);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _settle(tester);
          await tester.tap(find.byKey(const Key('ev_tv_wall_filter_button')));
          await _settle(tester);
          expect(find.byKey(const Key('ev_tv_wall_filter_popover')), findsOneWidget);
          expectTvMinFont(tester);
        },
      );

      // 4. Detail: movie (with multi-version picker) & series
      await checkHostRoute(
        const EvTvDetailRoute('m_dune'),
        afterMount: () async {
          await tester.tap(find.byKey(const Key('ev_tv_detail_version_btn')));
          await _settle(tester);
          expectTvMinFont(tester);
        },
      );
      await checkHostRoute(const EvTvDetailRoute('s_bb'));

      // 5. Collection, 6. Person, 7. Search
      await checkHostRoute(const EvTvCollectionRoute('col_1'));
      await checkHostRoute(const EvTvPersonRoute('p_1', name: '布莱恩·克兰斯顿'));
      await checkHostRoute(const EvTvSearchRoute(initialQuery: '沙丘'));

      // 8. Settings: all 9 sections
      for (final section in EvTvSettingsSection.values) {
        await checkHostRoute(EvTvSettingsRoute(initialSection: section.name));
      }

      // 9. Users
      await checkHostRoute(const EvTvUsersRoute());

      // 10. Login: all 5 steps
      const connectedSrv = EvConnectedServer(id: 'srv1', name: '家里 Emby', address: 'https://emby.local:8920', version: '4.10.2');
      const loginUser = EvLoginUser(id: 'u1', name: '客厅账号', hasPassword: true, serverId: 'srv1');
      for (final step in EvLoginStep.values) {
        await tester.pumpWidget(wrapTvPlayerTest(
          EvTvLoginPage(
            services: makeServices(),
            preferences: prefs,
            voice: voice,
            initialStep: step,
            initialAddress: 'https://emby.local:8920',
            initialServer: connectedSrv,
            initialDiscoveredServers: const [
              EvDiscoveredServer(id: 'srv1', name: '家里 Emby', address: 'http://192.0.2.10:8096', version: '4.10.2'),
            ],
            initialUsers: const [loginUser],
            initialSelectedUser: loginUser,
            initialCertChallenge: const EvCertChallenge(
              address: 'https://emby.local:8920',
              host: 'emby.local',
              fingerprint: 'AA:BB:CC:DD:EE:FF',
            ),
            initialFailure: const EvConnectFailure(
              address: 'https://emby.local:8920',
              reason: '无法连接服务器，请检查局域网地址与端口。',
            ),
          ),
          themeMode: themeMode,
        ));
        await _settle(tester);
        expectTvMinFont(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      }

      // 11. Screensaver
      final homeData = await data.home(seriesSort: ShelfSort.added);
      final saverFeed = EvTvSaverFeed()..updateFromHome(homeData);
      addTearDown(saverFeed.dispose);
      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvScreensaver(onWake: () {}, feed: saverFeed, clock: () => DateTime(2026, 12, 5, 20, 30)),
        themeMode: themeMode,
      ));
      await _settle(tester);
      expectTvMinFont(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      // 12. Vocab page: populated & empty
      await checkHostRoute(const EvTvVocabRoute(), vocabSvc: learning);
      await checkHostRoute(const EvTvVocabRoute(), vocabSvc: emptyLearning);

      // 13. Living-room E1–E3 overlays (DS5 & Xbox profiles)
      for (final profile in EvGamepadProfile.values) {
        await tester.pumpWidget(wrapTvPlayerTest(
          Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 135,
                left: 0,
                right: 0,
                child: Center(
                  child: EvTvBackConfirmCapsule(profile: profile, launcherName: 'SOFALUD'),
                ),
              ),
              Positioned(
                top: 88,
                left: 0,
                right: 0,
                child: const Center(
                  child: EvTvGamepadDisconnectToast(visible: true, subtitle: '已暂停 · 连上后继续'),
                ),
              ),
            ],
          ),
          themeMode: themeMode,
        ));
        await _settle(tester);
        expectTvMinFont(tester);

        await tester.pumpWidget(wrapTvPlayerTest(
          EvTvGamepadGuideModal(profile: profile, onDismiss: () {}),
          themeMode: themeMode,
        ));
        await _settle(tester);
        expectTvMinFont(tester);
      }

      // 14. About pane with gamepad guide entry enabled
      await tester.pumpWidget(wrapTvPlayerTest(
        SingleChildScrollView(
          child: EvTvAboutSettingsPane(
            state: SettingsState(
              prefs: const LocalPreferences(),
              account: FakeTvAccounts().snapshot,
              buildInfo: EvBuildInfo.current,
              mediaStatus: const LocalPreferences().mediaFolder,
            ),
            showGamepadGuide: true,
            onOpenGamepadGuide: () {},
          ),
        ),
        themeMode: themeMode,
      ));
      await _settle(tester);
      expectTvMinFont(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('C8.1.2b all TV player overlays satisfy >= 28du effective font in ${themeMode.name}', (tester) async {
      configureTvTestViewport(tester);

      final prefs = _FloorPrefs(themeMode);
      final accounts = _FloorAccounts();
      final data = _FloorData();
      final voice = FakeTvVoice();
      final subPanel = _FloorSubPanel(_richSubtitleSnapshot());
      final subtitles = FakeTvSubtitles(subPanel);
      final learning = _FloorLearning([_sampleVocab('v1', 'ridge')]);
      final services = EmbyViewServices(
        preferences: prefs,
        accounts: accounts,
        sessionId: 'sess_player',
        data: data,
        subtitles: subtitles,
        voice: voice,
        learning: learning,
      );

      final session = FakeTvPlaybackSession(_richPlayerSnapshot(phase: PlaybackPhase.opening));
      final ctrl = EvTvPlayerController(
        session: session,
        services: services,
        initialControlsVisible: false,
        pauseCardDelay: Duration.zero,
      );

      addTearDown(() async {
        ctrl.dispose();
        await session.close();
        await prefs.close();
        await accounts.close();
        await voice.close();
        await subPanel.close();
        await learning.close();
      });

      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvPlayerPage(
          session: session,
          services: services,
          controller: ctrl,
          initialControlsVisible: false,
          autoTickCredits: false,
          autoTickRetry: false,
        ),
        themeMode: themeMode,
      ));

      // 1. Opening overlay
      await _settle(tester);
      expectTvMinFont(tester);

      // 2. Failed (115 error card)
      session.emit(_richPlayerSnapshot(
        phase: PlaybackPhase.failed,
        failure: const EmbyViewFailure('115 直连地址已过期，请按确认键重试。', code: '403'),
      ));
      await _settle(tester);
      expectTvMinFont(tester);

      // 3. Playing none + Skip Intro overlay
      session.emit(_richPlayerSnapshot(
        phase: PlaybackPhase.playing,
        introRange: const TimeRange(start: Duration(minutes: 15), end: Duration(minutes: 18)),
      ));
      await _settle(tester);
      expectTvMinFont(tester);

      // 4. Pause card + 4-edge hints
      session.emit(_richPlayerSnapshot(phase: PlaybackPhase.paused));
      await _settle(tester);
      expectTvMinFont(tester);

      // 5. Credits next-episode countdown card
      session.emit(_richPlayerSnapshot(
        phase: PlaybackPhase.playing,
        creditsPrompt: CreditsPromptState.countingDown,
      ));
      await _settle(tester);
      expectTvMinFont(tester);

      // Clear credits for remaining overlays
      session.emit(_richPlayerSnapshot(phase: PlaybackPhase.playing));
      await _settle(tester);

      // 6. Lock screen single capsule
      ctrl.open(const EvTvPlayerSurface.locked());
      await _settle(tester);
      expectTvMinFont(tester);
      ctrl.close();
      await _settle(tester);

      // 7. Full-width scrub bar + aurora scrim
      ctrl.open(const EvTvPlayerSurface.scrub());
      ctrl.scrubTarget.value = const Duration(minutes: 24, seconds: 10);
      await _settle(tester);
      expectTvMinFont(tester);
      ctrl.scrubTarget.value = null;

      // 8a. Normal bottom bar (longest copy combo)
      ctrl.setLearningMode(false);
      ctrl.open(const EvTvPlayerSurface.bottomBar());
      await _settle(tester);
      expectTvMinFont(tester);

      // 8b. Foreign language learning bottom bar (longest copy combo)
      ctrl.setLearningMode(true);
      ctrl.open(const EvTvPlayerSurface.bottomBar());
      await _settle(tester);
      expectTvMinFont(tester);

      // 9. Four bottom popups: subs, audio, speed, learn
      for (final popup in EvTvBottomPopup.values) {
        ctrl.open(EvTvPlayerSurface.bottomPopup(popup));
        await _settle(tester);
        expectTvMinFont(tester);
      }

      // 10. Top 3-in-1 drawer: episodes, chapters, cast
      for (final tab in EvTvDrawerTab.values) {
        ctrl.open(EvTvPlayerSurface.topDrawer(tab));
        await _settle(tester);
        expectTvMinFont(tester);
      }

      // 11. Right panel: subs (with cues + online search) & play (with stats card)
      ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs));
      await _settle(tester);
      expectTvMinFont(tester);
      ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true));
      await _settle(tester);
      expectTvMinFont(tester);
      ctrl.open(const EvTvPlayerSurface.rightPanel(EvTvRightTab.play));
      await _settle(tester);
      expectTvMinFont(tester);

      // 12. Left learning panel: 全片对白 & 本片生词
      ctrl.open(const EvTvPlayerSurface.leftPanel());
      await _settle(tester);
      expectTvMinFont(tester);
      final vocabTab = find.byKey(const Key('ev_tv_left_tab_vocab'));
      if (vocabTab.evaluate().isNotEmpty) {
        await tester.tap(vocabTab);
        await _settle(tester);
        expectTvMinFont(tester);
      }

      // 13a. Person modal
      ctrl.open(EvTvPlayerSurface.modal(EvTvModalKind.person, payload: data.leadActor));
      await _settle(tester);
      expectTvMinFont(tester);

      // 13b. Dict word lookup modal
      ctrl.open(const EvTvPlayerSurface.modal(EvTvModalKind.dict));
      await _settle(tester);
      expectTvMinFont(tester);

      // 13c. In-player embedded vocab page
      await tester.pumpWidget(wrapTvPlayerTest(
        EvTvVocabPage(
          inPlayer: true,
          services: services,
          learning: learning,
          playerController: ctrl,
        ),
        themeMode: themeMode,
      ));
      await _settle(tester);
      expectTvMinFont(tester);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  }
}
