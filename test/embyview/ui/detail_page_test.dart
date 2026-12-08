import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_page.dart';
import 'package:moonfin/embyview/ui/detail/ev_detail_sections.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/contracts/downloads.dart';
import 'package:moonfin/embyview/logic/downloads/downloads_logic.dart';
import 'package:moonfin/embyview/ui/downloads/ev_downloads_port.dart';
import 'package:moonfin/embyview/ui/phone/detail/phone_detail_view.dart';
import 'package:moonfin/embyview/logic/downloads/phone_mobile_network.dart';

final Uint8List _kPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArtworkRef implements ArtworkRef {
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  _FakeArtworkRef(
    this.id, {
    this.aspectRatio = 16 / 9,
    this.width = 1920,
    this.height = 1080,
  }) : cacheKey = 'detail_test_$id',
       image = MemoryImage(_kPngBytes);

  @override
  final String id;
  @override
  final String cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  final double? aspectRatio;
  @override
  final int? width;
  @override
  final int? height;
}

class _FakePreviewRef implements PreviewRef {
  const _FakePreviewRef({required this.id, required this.name, this.duration});

  @override
  final String id;
  @override
  final String name;
  @override
  final Duration? duration;
}

class _FakePreferences implements EmbyViewPreferences {
  _FakePreferences([LocalPreferences initial = const LocalPreferences()])
    : _current = initial;

  LocalPreferences _current;
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  final _changes = StreamController<AccountSnapshot>.broadcast();
  final _snapshot = const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'sfw', displayName: 'sfw'),
    profiles: [AccountProfile(id: 'sfw', displayName: 'sfw')],
    sessionId: 'detail-sess-1',
  );

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => _changes.stream;

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlaybackSession implements PlaybackSession {
  _FakePlaybackSession(this.target);
  final PlayTarget target;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();

  @override
  PlaybackSnapshot get snapshot => PlaybackSnapshot(generation: 1, target: target);

  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;

  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayback implements EmbyViewPlayback {
  final List<String> prepareCalls = [];
  final List<PlayTarget> openedTargets = [];

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {
    prepareCalls.add(itemId);
  }

  @override
  PlaybackSession open(PlayTarget target) {
    openedTargets.add(target);
    return _FakePlaybackSession(target);
  }
}

class _FakeImmersionPlayback implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast();
  ImmersionSnapshot _snapshot = const ImmersionSnapshot();

  final List<PreviewRef?> playThemeCalls = [];
  final List<PreviewRef?> showVideoCalls = [];
  final List<bool> muteCalls = [];
  int stopCalls = 0;

  void emit(ImmersionSnapshot next) {
    _snapshot = next;
    _changes.add(next);
  }

  @override
  ImmersionSnapshot get snapshot => _snapshot;

  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;

  @override
  Widget videoSurface({Key? key}) => ColoredBox(key: key, color: const Color(0xFF000000));

  @override
  Future<void> showMutedVideo(PreviewRef? video) async {
    showVideoCalls.add(video);
    _snapshot = ImmersionSnapshot(
      video: video == null ? PreviewState.idle : PreviewState.ready,
      theme: _snapshot.theme,
      themePosition: _snapshot.themePosition,
      themeDuration: _snapshot.themeDuration,
      themeMuted: _snapshot.themeMuted,
    );
    _changes.add(_snapshot);
  }

  @override
  Future<void> playTheme(PreviewRef? song) async {
    playThemeCalls.add(song);
    _snapshot = ImmersionSnapshot(
      video: _snapshot.video,
      theme: song == null ? PreviewState.idle : PreviewState.ready,
      themePosition: song == null ? Duration.zero : _snapshot.themePosition,
      themeDuration: song?.duration,
      themeMuted: _snapshot.themeMuted,
    );
    _changes.add(_snapshot);
  }

  @override
  Future<void> setThemeMuted(bool muted) async {
    muteCalls.add(muted);
    _snapshot = ImmersionSnapshot(
      video: _snapshot.video,
      theme: _snapshot.theme,
      themePosition: _snapshot.themePosition,
      themeDuration: _snapshot.themeDuration,
      themeMuted: muted,
    );
    _changes.add(_snapshot);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _snapshot = const ImmersionSnapshot();
    _changes.add(_snapshot);
  }

  Future<void> close() => _changes.close();
}

class _FakeSubtitles implements EmbyViewSubtitles {
  _FakeSubtitles({
    Map<String, SubtitleAvailability>? availabilityById,
    this.quoteBuilder,
  }) : _availabilityById = availabilityById ?? {};

  final Map<String, SubtitleAvailability> _availabilityById;
  final Future<SeasonQuote> Function(String seriesId, String seasonId)? quoteBuilder;
  final _jobsController = StreamController<List<SeasonJob>>.broadcast();
  List<SeasonJob> _currentJobs = const [];

  final List<String> availabilityCalls = [];
  final List<(String, String)> quoteCalls = [];
  final List<SeasonQuote> queueCalls = [];
  final List<(String, String?)> cancelCalls = [];

  void emitJobs(List<SeasonJob> jobs) {
    _currentJobs = jobs;
    _jobsController.add(jobs);
  }

  @override
  Future<SubtitleAvailability> availability(String itemId) async {
    availabilityCalls.add(itemId);
    return _availabilityById[itemId] ?? const SubtitleAvailability();
  }

  @override
  Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) async {
    quoteCalls.add((seriesId, seasonId));
    if (quoteBuilder != null) return quoteBuilder!(seriesId, seasonId);
    return SeasonQuote(
      id: 'quote_${seriesId}_$seasonId',
      seriesId: seriesId,
      seasonId: seasonId,
      seasonName: '第 2 季',
      episodeIds: const ['s2_e2', 's2_e3'],
      completedCount: 1,
      pendingCount: 2,
      estimatedCostMicros: 1450000,
      budget: BudgetState.available,
      reason: '本月剩余预算充足',
    );
  }

  @override
  Future<String> queueSeason(SeasonQuote quote) async {
    queueCalls.add(quote);
    return 'job_${quote.seasonId}';
  }

  @override
  Stream<List<SeasonJob>> get jobs => Stream.multi((controller) {
    controller.add(_currentJobs);
    final sub = _jobsController.stream.listen(controller.add, onDone: controller.close);
    controller.onCancel = sub.cancel;
  }, isBroadcast: true);

  @override
  Future<void> cancelJob(String jobId, {String? episodeId}) async {
    cancelCalls.add((jobId, episodeId));
  }

  Future<void> close() => _jobsController.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDetailData implements EmbyViewData {
  _FakeDetailData({
    required this.details,
    this.seasonsBySeries = const {},
    this.episodesBySeason = const {},
    this.peopleByItem = const {},
    this.similarByItem = const {},
    this.themeByItem = const {},
    this.safeStillsBySeries = const {},
    this.qualityByItem = const {},
    this.onSeasons,
    this.onSafeStills,
    this.onSetFavorite,
    this.onSetPlayed,
  });

  final Map<String, MediaDetail> details;
  final Map<String, List<SeasonSummary>> seasonsBySeries;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final Map<String, List<PersonCredit>> peopleByItem;
  final Map<String, List<MediaCard>> similarByItem;
  final Map<String, ThemeMedia> themeByItem;
  final Map<String, List<SafeEpisodeStill>> safeStillsBySeries;
  final Map<String, MediaQuality> qualityByItem;
  final Future<List<SeasonSummary>> Function(String seriesId)? onSeasons;
  final Future<List<SafeEpisodeStill>> Function(String seriesId)? onSafeStills;
  final Future<void> Function(String itemId, bool favorite)? onSetFavorite;
  final Future<void> Function(String itemId, bool played)? onSetPlayed;

  final List<(String, bool)> favoriteCalls = [];
  final List<(String, bool)> playedCalls = [];

  @override
  Future<MediaDetail> detail(String itemId) async {
    final d = details[itemId];
    if (d == null) throw const EmbyViewFailure('未找到条目');
    return d;
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async =>
      onSeasons != null ? onSeasons!(seriesId) : (seasonsBySeries[seriesId] ?? const []);

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async =>
      episodesBySeason['$seriesId:$seasonId']!;

  @override
  Future<List<PersonCredit>> people(String itemId) async =>
      peopleByItem[itemId] ?? const [];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async =>
      (similarByItem[itemId] ?? const []).take(limit).toList();

  @override
  Future<ThemeMedia> themeMedia(String itemId) async =>
      themeByItem[itemId] ?? const ThemeMedia();

  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async =>
      onSafeStills != null ? onSafeStills!(seriesId) : (safeStillsBySeries[seriesId] ?? const []);

  @override
  Future<MediaQuality?> quality(String itemId) async => qualityByItem[itemId];

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((itemId, favorite));
    if (onSetFavorite != null) return onSetFavorite!(itemId, favorite);
  }

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    playedCalls.add((itemId, played));
    if (onSetPlayed != null) return onSetPlayed!(itemId, played);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaCard _makeCard({
  required String id,
  required String title,
  MediaKind kind = MediaKind.movie,
  String? libraryId,
  int year = 2024,
  double score = 8.9,
  List<String> genres = const ['科幻', '动作', '冒险', '惊悚'],
  Duration? duration = const Duration(minutes: 148),
  String? rating = 'PG-13',
  String? overview = '一位盗梦专家在潜意识深处植入想法，踏上危险而迷人的梦境之旅。',
  int? childCount,
  MediaQuality? quality,
  bool withLogo = true,
  int backdropCount = 3,
  bool? played,
  bool? favorite,
  int? episodeNumber,
}) {
  final bds = [
    for (var i = 0; i < backdropCount; i++) _FakeArtworkRef('bd_${id}_$i'),
  ];
  final poster = _FakeArtworkRef('poster_$id', aspectRatio: 2 / 3, width: 600, height: 900);
  final logo = withLogo ? _FakeArtworkRef('logo_$id', aspectRatio: 3.0, width: 900, height: 300) : null;
  return MediaCard(
    id: id,
    kind: kind,
    libraryId: libraryId,
    title: title,
    year: year,
    score: score,
    genres: genres,
    duration: duration,
    rating: rating,
    overview: overview,
    childCount: childCount,
    quality: quality,
    played: played,
    favorite: favorite,
    episodeNumber: episodeNumber,
    art: CardArtwork(
      landscape: ArtworkPlan(
        layers: [if (bds.isNotEmpty) ArtworkLayer(source: bds.first, fit: ArtworkFit.cover)],
        fallbackTitle: title,
      ),
      poster: ArtworkPlan(
        layers: [ArtworkLayer(source: poster)],
        fallbackTitle: title,
      ),
      stage: ArtworkPlan(
        layers: [if (bds.isNotEmpty) ArtworkLayer(source: bds.first, fit: ArtworkFit.cover)],
        fallbackTitle: title,
      ),
      backdrops: bds,
      logo: logo,
    ),
  );
}

EpisodeCard _makeEpisode({
  required String id,
  required String seriesId,
  required String seasonId,
  required int number,
  required String title,
  required String overview,
  bool? played,
  Duration? resumePosition,
  Duration duration = const Duration(minutes: 45),
}) {
  final stillRef = _FakeArtworkRef('still_$id');
  final card = MediaCard(
    id: id,
    kind: MediaKind.episode,
    title: title,
    overview: overview,
    duration: duration,
    played: played,
    seriesId: seriesId,
    seasonId: seasonId,
    episodeNumber: number,
    art: CardArtwork(
      stage: ArtworkPlan(
        layers: [ArtworkLayer(source: stillRef, fit: ArtworkFit.cover)],
        fallbackTitle: title,
      ),
    ),
  );
  return EpisodeCard(
    card: card,
    episodeNumber: number,
    played: played,
    resumePosition: resumePosition,
    still: ArtworkPlan(
      layers: [ArtworkLayer(source: stillRef, fit: ArtworkFit.cover)],
      fallbackTitle: '第 $number 集',
    ),
  );
}

_FakeDetailData _buildFixtureData({
  List<SafeEpisodeStill>? seriesSafeStills,
  PreviewRef? seriesTrailer,
  PreviewRef? movieTrailer,
  bool movieWithLogo = true,
}) {
  final movieCard = _makeCard(
    id: 'm1',
    title: '盗梦空间',
    kind: MediaKind.movie,
    libraryId: 'movie',
    year: 2010,
    score: 9.4,
    genres: const ['科幻', '动作', '悬疑', '剧情'],
    duration: const Duration(minutes: 148),
    rating: 'PG-13',
    quality: const MediaQuality(
      resolution: '4K',
      videoRange: '杜比视界',
      audioLabel: 'Atmos',
      origin: MediaOrigin.direct115,
    ),
    withLogo: movieWithLogo,
    backdropCount: 3,
  );

  final movieDetail = MediaDetail(
    card: movieCard,
    tagline: '你的头脑就是犯罪现场。',
    studios: const ['华纳兄弟', '传奇影业'],
    playTarget: const PlayTarget(itemId: 'm1'),
    embeddedSubtitleLanguages: const ['zh', 'en'],
  );

  final seriesCard = _makeCard(
    id: 's1',
    title: '王者天下',
    kind: MediaKind.series,
    libraryId: 'anime',
    year: 2012,
    score: 9.1,
    genres: const ['历史', '战争', '动作'],
    duration: const Duration(minutes: 25),
    rating: 'TV-14',
    childCount: 2,
    quality: const MediaQuality(
      resolution: '1080p',
      audioLabel: '5.1',
      origin: MediaOrigin.nasLocal,
    ),
    withLogo: false,
    backdropCount: 2,
  );

  final seriesResume = ResumeCard(
    card: seriesCard,
    target: const PlayTarget(
      itemId: 's2_e2',
      startAt: Duration(minutes: 12),
      seriesId: 's1',
      seasonId: 'sea2',
      episodeNumber: 2,
    ),
    position: const Duration(minutes: 12),
    duration: const Duration(minutes: 25),
  );

  final seriesDetail = MediaDetail(
    card: seriesCard,
    studios: const ['Studio Pierrot'],
    episodeCount: 5,
    resume: seriesResume,
    playTarget: seriesResume.target,
    embeddedSubtitleLanguages: const ['ja'],
  );

  final colCard = _makeCard(
    id: 'c1',
    title: '诺兰精选合集',
    kind: MediaKind.collection,
    libraryId: 'box',
    year: 2020,
    childCount: 2,
  );
  final colDetail = MediaDetail(
    card: colCard,
    collectionItems: [
      movieCard,
      _makeCard(id: 'm2', title: '星际穿越', libraryId: 'movie', year: 2014),
    ],
  );

  const sea1 = SeasonSummary(id: 'sea1', name: '季 1', number: 1, total: 2);
  const sea2 = SeasonSummary(id: 'sea2', name: '第 2 季', number: 2, total: 3);

  final s1Episodes = SeasonEpisodes(
    season: sea1,
    playedCount: 2,
    episodes: [
      _makeEpisode(
        id: 's1_e1',
        seriesId: 's1',
        seasonId: 'sea1',
        number: 1,
        title: '无名少年',
        overview: '战国时代的乱世开端。',
        played: true,
      ),
      _makeEpisode(
        id: 's1_e2',
        seriesId: 's1',
        seasonId: 'sea1',
        number: 2,
        title: '命运的邂逅',
        overview: '信与政初次相遇。',
        played: true,
      ),
    ],
  );

  final s2Episodes = SeasonEpisodes(
    season: sea2,
    playedCount: 1,
    episodes: [
      _makeEpisode(
        id: 's2_e1',
        seriesId: 's1',
        seasonId: 'sea2',
        number: 1,
        title: '新世代崛起',
        overview: '已经看过的第一集简介内容。',
        played: true,
      ),
      _makeEpisode(
        id: 's2_e2',
        seriesId: 's1',
        seasonId: 'sea2',
        number: 2,
        title: '静谧的战场',
        overview: '正在观看中的第二集简介内容。',
        played: false,
        resumePosition: const Duration(minutes: 12),
        duration: const Duration(minutes: 25),
      ),
      _makeEpisode(
        id: 's2_e3',
        seriesId: 's1',
        seasonId: 'sea2',
        number: 3,
        title: '剧透预警标题',
        overview: '这是一条高度剧透的未看集简介。',
        played: false,
      ),
    ],
  );

  final people = [
    PersonCredit(
      id: 'p1',
      name: '克里斯托弗·诺兰',
      role: 'Director',
      avatar: _FakeArtworkRef('av1', aspectRatio: 1, width: 200, height: 200),
    ),
    const PersonCredit(id: 'p2', name: '副导演甲', role: 'Director'),
    const PersonCredit(id: 'p3', name: '第三导演不显示在首屏', role: 'Director'),
    PersonCredit(
      id: 'p4',
      name: '莱昂纳多·迪卡普里奥',
      role: 'Actor',
      character: '柯布',
      avatar: _FakeArtworkRef('av4', aspectRatio: 1, width: 200, height: 200),
    ),
    const PersonCredit(id: 'p5', name: '约瑟夫·高登-莱维特', role: 'Actor', character: '亚瑟'),
    const PersonCredit(id: 'p6', name: '艾略特·佩吉', role: 'Actor', character: '阿里阿德涅'),
    const PersonCredit(id: 'p7', name: '汤姆·哈迪', role: 'Actor', character: '伊姆斯'),
    const PersonCredit(id: 'p8', name: '第五主演仅在演职员表', role: 'Actor', character: '齐藤'),
  ];

  final similar = [
    _makeCard(id: 'sim1', title: '星际穿越', libraryId: 'movie', year: 2014),
    _makeCard(id: 'sim2', title: '致命魔术', libraryId: 'movie', year: 2006),
    _makeCard(id: 'sim3', title: '信条', libraryId: 'movie', year: 2020),
  ];

  return _FakeDetailData(
    details: {'m1': movieDetail, 's1': seriesDetail, 'c1': colDetail},
    seasonsBySeries: {'s1': const [sea1, sea2]},
    episodesBySeason: {'s1:sea1': s1Episodes, 's1:sea2': s2Episodes},
    peopleByItem: {'m1': people, 's1': people},
    similarByItem: {'m1': similar, 's1': similar},
    themeByItem: {
      'm1': ThemeMedia(
        songs: const [
          _FakePreviewRef(id: 'song_m1', name: 'Time', duration: Duration(seconds: 100)),
        ],
        trailer: movieTrailer ??
            const _FakePreviewRef(
              id: 'tr_m1',
              name: '盗梦空间预告片',
              duration: Duration(seconds: 60),
            ),
      ),
      's1': ThemeMedia(
        songs: const [
          _FakePreviewRef(id: 'song_s1', name: 'PRIDE', duration: Duration(seconds: 90)),
        ],
        trailer: seriesTrailer,
      ),
    },
    safeStillsBySeries: {
      's1': seriesSafeStills ??
          [
            SafeEpisodeStill(image: _FakeArtworkRef('safe_1'), seasonNumber: 1, episodeNumber: 1, seasonName: '第 1 季'),
            SafeEpisodeStill(image: _FakeArtworkRef('safe_2'), seasonNumber: 1, episodeNumber: 2, seasonName: '第 1 季'),
            SafeEpisodeStill(image: _FakeArtworkRef('safe_3'), seasonNumber: 2, episodeNumber: 1, seasonName: '第 2 季'),
          ],
    },
  );
}

class _FakePlaybackEvents implements PlaybackEvents {
  final _ended = StreamController<PlaybackEnded>.broadcast();

  @override
  Stream<PlaybackEnded> get ended => _ended.stream;

  void emit(PlaybackEnded event) => _ended.add(event);

  final reportedWatched = <List<String>>[];
  @override
  Stream<WatchedChanged> get watchedChanged => const Stream.empty();
  @override
  void reportWatchedChanged(WatchedChanged event) => reportedWatched.add(event.itemIds);

  Future<void> close() => _ended.close();
}

class _Harness {
  _Harness({
    required this.prefs,
    required this.accounts,
    required this.data,
    required this.playback,
    required this.playbackEvents,
    required this.immersionPlayback,
    required this.subtitles,
    required this.stage,
    required this.immersion,
    required this.shell,
    required this.services,
  });

  final _FakePreferences prefs;
  final _FakeAccounts accounts;
  final _FakeDetailData data;
  final _FakePlayback playback;
  final _FakePlaybackEvents playbackEvents;
  final _FakeImmersionPlayback immersionPlayback;
  final _FakeSubtitles? subtitles;
  final EvStageController stage;
  final Immersion immersion;
  final EvShellController shell;
  final EmbyViewServices services;

  Future<void> dispose() async {
    immersion.dispose();
    stage.dispose();
    shell.dispose();
    await prefs.close();
    await accounts.close();
    await playbackEvents.close();
    await immersionPlayback.close();
    await subtitles?.close();
  }
}

_Harness _createHarness({
  LocalPreferences initialPrefs = const LocalPreferences(),
  _FakeDetailData? data,
  _FakeSubtitles? subtitles,
  bool withSubtitles = true,
  ValueChanged<String>? onOpenDetail,
}) {
  final prefs = _FakePreferences(initialPrefs);
  final accounts = _FakeAccounts();
  final resolvedData = data ?? _buildFixtureData();
  final playback = _FakePlayback();
  final playbackEvents = _FakePlaybackEvents();
  final immersionPlayback = _FakeImmersionPlayback();
  final resolvedSubs = withSubtitles ? (subtitles ?? _FakeSubtitles()) : null;
  final services = EmbyViewServices(
    preferences: prefs,
    accounts: accounts,
    sessionId: 'detail-sess-1',
    data: resolvedData,
    playback: playback,
    playbackEvents: playbackEvents,
    immersion: immersionPlayback,
    subtitles: resolvedSubs,
  );
  final stage = EvStageController();
  final immersion = Immersion(stage: stage, services: services);
  final shell = EvShellController(
    zones: const [
      ZoneTile(id: 'anime', name: '番剧', iconKey: 'nav_anime', colorSlot: 0, total: 12, unit: '部'),
      ZoneTile(id: 'movie', name: '电影', iconKey: 'nav_movie', colorSlot: 1, total: 100, unit: '部'),
    ],
    onOpenDetail: onOpenDetail,
  );
  return _Harness(
    prefs: prefs,
    accounts: accounts,
    data: resolvedData,
    playback: playback,
    playbackEvents: playbackEvents,
    immersionPlayback: immersionPlayback,
    subtitles: resolvedSubs,
    stage: stage,
    immersion: immersion,
    shell: shell,
    services: services,
  );
}

Widget _wrapDetail(
  _Harness h, {
  required Widget child,
  Size size = const Size(1440, 900),
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: EvThemeScope(
        preferences: h.prefs,
        child: EvScope(
          services: h.services,
          stage: h.stage,
          immersion: h.immersion,
          shell: h.shell,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                EvStage(controller: h.stage, immersion: h.immersion, enableMotion: false),
                child,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: ListenableBuilder(
                    listenable: h.shell,
                    builder: (_, _) => EvTopBar(
                      hideAvatar: h.shell.hideAvatar,
                      showBack: h.shell.showBack,
                      scrolled: h.shell.scrolled,
                      topFade: h.shell.topFade,
                      rightActions: h.shell.rightActions,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _MixedEpisodes extends _FakeDetailData implements MediaVersionSource {
  _MixedEpisodes(_FakeDetailData data) : super(
    details: data.details, seasonsBySeries: data.seasonsBySeries, episodesBySeason: data.episodesBySeason,
  );
  final picked = <String, String>{};
  @override
  Future<MediaVersionOptions> versionOptions(String itemId) async => (
    versions: const [
      MediaVersion(id: 'local', name: '本地', resolution: '4K'),
      MediaVersion(id: 'remote', name: '云盘', resolution: '1080p', origin: MediaOrigin.direct115),
    ],
    rememberedVersionId: picked[itemId],
    lastVersionTaste: null,
  );
  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion version) async => picked[itemId] = version.id;
}

class _Downloads extends ChangeNotifier implements DownloadsLogic, EvDownloadsPort {
  final added = <PlayTarget>[];
  @override
  final List<PhoneDownloadedEntry> active = [];
  @override
  PhoneDownloadedEntry? statusFor(String itemId) => null;
  @override
  bool get offline => false;
  @override
  Future<DownloadResult> download(PlayTarget target) async {
    added.add(target);
    return DownloadResult.queued;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wifi implements PhoneNetworkMonitor {
  @override
  Future<PhoneNetworkKind> currentNetwork() async => PhoneNetworkKind.wifi;
  @override
  Stream<PhoneNetworkKind> get onNetworkChanged => const Stream.empty();
}

void main() {
  for (final phone in [false, true]) {
    testWidgets('episode and movie play and download retain separate version choices phone=$phone', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = phone ? const Size(390, 844) : const Size(1440, 900);
      addTearDown(tester.view.reset);
      final data = _MixedEpisodes(_buildFixtureData());
      final h = _createHarness(data: data, initialPrefs: const LocalPreferences(detailTrailerDelay: null));
      addTearDown(h.dispose);
      final downloads = _Downloads();
      evDownloadsPortOverride = downloads;
      addTearDown(() { evDownloadsPortOverride = null; downloads.dispose(); });
      final played = <PlayTarget>[];
      Future<void> advance() async {
        if (phone) {
          // The detail hero animates continuously.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump(const Duration(milliseconds: 300));
        } else {
          await tester.pumpAndSettle();
        }
      }
      Future<void> showDetail(String id) => tester.pumpWidget(phone
          ? MaterialApp(home: EvThemeScope(preferences: h.prefs, sizeClass: EvSizeClass.phone, child: PhoneDetailView(
              services: h.services, itemId: id, downloadsLogic: downloads, networkMonitor: _Wifi(),
              onPlayTarget: (target, {art}) async => played.add(target),
            )))
          : _wrapDetail(h, child: EvDetailPage(
              itemId: id, enableAnimations: false, onPlayTarget: (target, _, _) => played.add(target),
            )));
      await showDetail('s1');
      await advance();
      Future<void> tap(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await advance();
        await tester.tap(button);
        await advance();
      }
      await tap(phone ? 'ev_phone_ep_card_s2_e2' : 'ev_episode_card_s2_e2');
      expect(find.text('选择播放版本'), findsOneWidget);
      await tap('ev_version_row_remote');
      expect(played.single.itemId, 's2_e2');
      expect(played.single.mediaSourceId, 'remote');
      expect(data.picked, {'s2_e2': 'remote'});
      if (phone) {
        await tap('ev_phone_ep_dl_s2_e2');
      } else {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_episode_card_s2_e2'))));
        await advance();
        await tap('ev_episode_info_s2_e2');
        await tap('ev_detail_epinfo_download');
      }
      expect(find.text('选择下载版本'), findsOneWidget);
      await tap('ev_version_row_local');
      expect(downloads.added.single.itemId, 's2_e2');
      expect(downloads.added.single.mediaSourceId, 'local');
      expect(data.picked, {'s2_e2': 'local'});

      data.details['m1'] = MediaDetail(
        card: data.details['m1']!.card,
        versions: (await data.versionOptions('m1')).versions,
        playTarget: const PlayTarget(itemId: 'm1'),
      );
      await showDetail('m1');
      await advance();
      if (phone) {
        await tap('ev_phone_detail_play');
      } else {
        await tap('ev_detail_version_btn');
      }
      await tap('ev_version_row_remote');
      if (!phone) await tap('ev_detail_play_btn');
      expect(played.last.itemId, 'm1');
      expect(played.last.mediaSourceId, 'remote');
      await tap(phone ? 'ev_phone_detail_download' : 'ev_detail_download_btn');
      expect(find.text('选择下载版本'), findsOneWidget);
      await tap('ev_version_row_local');
      expect(downloads.added.last.itemId, 'm1');
      expect(downloads.added.last.mediaSourceId, 'local');
      expect(data.picked, {'s2_e2': 'local', 'm1': 'local'});
    });
  }

  testWidgets('episode resume fill has a nonzero height matching its track', (tester) async {
    final h = _createHarness();
    addTearDown(h.dispose);
    final episode = _makeEpisode(
      id: 'progress',
      seriesId: 'series',
      seasonId: 'season',
      number: 1,
      title: 'Episode',
      overview: '',
      duration: const Duration(minutes: 25),
      resumePosition: const Duration(minutes: 12),
    );
    await tester.pumpWidget(_wrapDetail(
      h,
      child: Center(child: EvEpisodeCard(card: episode.card, episode: episode, width: 320)),
    ));
    await tester.pumpAndSettle();
    final track = find.byKey(const Key('ev_episode_progress_progress'));
    final fill = tester.widget<FractionallySizedBox>(
      find.descendant(of: track, matching: find.byType(FractionallySizedBox)),
    );
    final fillSize = tester.getSize(find.byWidget(fill.child!));
    expect(fillSize.height, greaterThan(0));
    expect(fillSize.height, tester.getSize(track).height);
    expect(fillSize.width, closeTo(tester.getSize(track).width * 12 / 25, 0.01));
  });

  testWidgets('Esc closes the version popover while the page keeps focus on play', (tester) async {
    final h = _createHarness(initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false));
    addTearDown(h.dispose);
    final data = h.services.data! as _FakeDetailData;
    data.details['m1'] = MediaDetail(
      card: data.details['m1']!.card,
      versions: const [
        MediaVersion(id: 'local', name: '本地', resolution: '4K'),
        MediaVersion(id: 'remote', name: '云盘', resolution: '1080p', origin: MediaOrigin.direct115),
      ],
      playTarget: const PlayTarget(itemId: 'm1'),
    );
    await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 'm1', enableAnimations: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ev_detail_version_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_version_row_local')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_version_row_local')), findsNothing);
  });

  testWidgets('episode info popover keeps its actions visible inside a 1440x852 window', (tester) async {
    const window = Size(1440, 852);
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = _createHarness(initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false));
    addTearDown(h.dispose);
    await tester.pumpWidget(
      _wrapDetail(h, size: window, child: EvDetailPage(itemId: 's1', enableAnimations: false)),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final card = find.byKey(const Key('ev_episode_card_s2_e2'));

    Future<void> expectActionsVisible() async {
      await mouse.moveTo(tester.getCenter(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ev_episode_info_s2_e2')));
      await tester.pumpAndSettle();
      final pop = tester.getRect(find.byKey(const Key('ev_detail_epinfo_popover')));
      expect(Offset.zero & window, _containsRect(pop));
      for (final key in const ['ev_detail_epinfo_play', 'ev_detail_epinfo_played']) {
        expect(pop, _containsRect(tester.getRect(find.byKey(Key(key)))), reason: key);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_detail_epinfo_popover')), findsNothing);
    }

    // The card scrolled to the very top leaves no room above it.
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await expectActionsVisible();
    // The card low in the window opens the popover above it.
    unawaited(Scrollable.ensureVisible(tester.element(card), alignment: 0.75));
    await tester.pumpAndSettle();
    expect(tester.getRect(card).top, greaterThan(400));
    await expectActionsVisible();
  });

  testWidgets('episode exit refreshes series detail and played state without resetting its page', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = _createHarness(initialPrefs: const LocalPreferences(detailTrailerDelay: null));
    addTearDown(h.dispose);
    PlayTarget? next;
    await tester.pumpWidget(_wrapDetail(h, child: EvDetailPage(itemId: 's1', enableAnimations: false, onPlayTarget: (t, _, _) => next = t)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_episode_played_s2_e2')), findsNothing);

    final old = h.data.episodesBySeason['s1:sea2']!;
    h.data.episodesBySeason['s1:sea2'] = SeasonEpisodes(
      season: old.season,
      playedCount: 2,
      episodes: [
        old.episodes.first,
        EpisodeCard(card: old.episodes[1].card, episodeNumber: 2, played: true, still: old.episodes[1].still),
        old.episodes.last,
      ],
    );
    final detail = h.data.details['s1']!;
    h.data.details['s1'] = MediaDetail(card: detail.card, playTarget: const PlayTarget(itemId: 's2_e3', seriesId: 's1'));
    h.playbackEvents.emit(const PlaybackEnded([PlayTarget(itemId: 's2_e2', seriesId: 's1')]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ev_detail_loading')), findsNothing);
    expect(find.byKey(const Key('ev_episode_played_s2_e2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ev_detail_play_btn')));
    await tester.pumpAndSettle();
    expect(next?.itemId, 's2_e3');
  });

  group('C4.1 Theme music, prepare preflight, chrome, and cleanup', () {
    testWidgets(
      'prepares playback, updates chrome, plays theme with live ring progress, mutes, and stops theme/video on leave',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness(
          initialPrefs: const LocalPreferences(
            detailTrailerDelay: Duration(seconds: 8),
            themeMusic: true,
          ),
        );
        addTearDown(h.dispose);

        final showDetail = ValueNotifier<bool>(true);
        addTearDown(showDetail.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: ValueListenableBuilder<bool>(
              valueListenable: showDetail,
              builder: (_, visible, _) => visible
                  ? const EvDetailPage(itemId: 'm1', enableAnimations: false)
                  : const SizedBox.expand(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // 1. playback.prepare & immersion.playTheme invoked.
        expect(h.playback.prepareCalls, ['m1']);
        expect(h.immersionPlayback.playThemeCalls.length, 1);
        expect(h.immersionPlayback.playThemeCalls.first?.id, 'song_m1');

        // 2. Shell chrome updated for detail page (unified top bar: back + tabs + avatar).
        expect(h.shell.hideTabs, isFalse);
        expect(h.shell.hideAvatar, isFalse);
        expect(h.shell.showBack, isTrue);
        expect(find.byKey(const Key('ev_detail_status_pill')), findsNothing);

        // 3. Theme capsule stays hidden until trailer playback starts.
        expect(find.byKey(const Key('ev_detail_theme_capsule')), findsNothing);

        // 4. Trigger trailer video -> theme capsule appears in top bar, mute toggles.
        await tester.tap(find.byKey(const Key('ev_detail_trailer_btn')));
        await tester.pump();
        await tester.pump();
        expect(h.immersionPlayback.showVideoCalls.last?.id, 'tr_m1');
        expect(find.byKey(const Key('ev_detail_theme_capsule')), findsOneWidget);
        expect(find.byKey(const Key('ev_detail_theme_ring')), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_detail_theme_mute')));
        await tester.pump();
        expect(h.immersionPlayback.muteCalls, [true]);

        await tester.tap(find.byKey(const Key('ev_detail_theme_mute')));
        await tester.pump();
        expect(h.immersionPlayback.muteCalls, [true, false]);

        // 5. Leave detail page while EvStage & EvTopBar remain mounted.
        showDetail.value = false;
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(h.immersionPlayback.playThemeCalls.last, isNull);
        expect(h.immersionPlayback.showVideoCalls.last, isNull);
        expect(h.shell.hideTabs, isFalse);
        expect(h.shell.hideAvatar, isFalse);
        expect(h.shell.showBack, isFalse);
      },
    );

    testWidgets('play button uses MediaDetail.playTarget / ResumeCard.target and stops media', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final h = _createHarness();
      addTearDown(h.dispose);

      PlayTarget? playedTarget;
      await tester.pumpWidget(
        _wrapDetail(
          h,
          child: EvDetailPage(
            itemId: 's1',
            enableAnimations: false,
            onPlayTarget: (target, art, origin) => playedTarget = target,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ev_detail_play_btn')));
      await tester.pump();

      expect(playedTarget, isNotNull);
      expect(playedTarget!.itemId, 's2_e2');
      expect(playedTarget!.episodeNumber, 2);
      expect(h.immersionPlayback.playThemeCalls.last, isNull);
    });
  });

  group('C4.2 Movie & Series layout, themes, viewports, rotation, trailer/safe stills, episodes, hover & facts', () {
    testWidgets(
      'movie and series render cleanly with zero overflow in cinema & paper themes at 1440x900 and 2560x1440',
      (tester) async {
        for (final size in const [Size(1440, 900), Size(2560, 1440)]) {
          for (final themeMode in const [ThemeMode.cinema, ThemeMode.paper]) {
            for (final itemId in const ['m1', 's1', 'c1']) {
              tester.view.physicalSize = size;
              tester.view.devicePixelRatio = 1.0;

              final h = _createHarness(
                initialPrefs: LocalPreferences(
                  theme: themeMode,

                ),
              );
              await tester.pumpWidget(
                _wrapDetail(
                  h,
                  size: size,
                  child: EvDetailPage(itemId: itemId, enableAnimations: false),
                ),
              );
              await tester.pumpAndSettle();

              final scale = EvScale.fromSize(size);
              final heroRect = tester.getRect(find.byKey(const Key('ev_detail_hero')));
              final expectedHeroH = itemId == 's1'
                  ? (scale.vh(100) - scale.rem(19.25)).clamp(scale.rem(26.0), scale.vh(100) - scale.rem(14.0))
                  : (scale.vh(100) - scale.rem(10.5)).clamp(scale.rem(28.0), scale.vh(100) - scale.rem(8.0));
              expect(heroRect.height, closeTo(expectedHeroH, 1.0));
              expect(find.byKey(const Key('ev_detail_more_btn')), findsNothing);
              for (final btnKey in const [Key('ev_detail_favorite_btn'), Key('ev_detail_played_btn')]) {
                final btnFinder = find.byKey(btnKey);
                expect(btnFinder, findsOneWidget);
                final toggleBtn = tester.widget<EvToggleIconButton>(btnFinder);
                expect(toggleBtn.onChanged, isNotNull, reason: '$btnKey should be wired in $themeMode at $size');
              }
              expect(
                tester.takeException(),
                isNull,
                reason: 'No overflow for $itemId in $themeMode at $size',
              );

              if (itemId == 'c1') {
                expect(find.byKey(const Key('ev_detail_collection_shelf')), findsOneWidget);
              }

              await tester.pumpWidget(const SizedBox.shrink());
              await h.dispose();
            }
          }
        }
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'movie hero metadata, director/actors cap, 7s backdrop rotation, dot click, trailer countdown, people & facts',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: Duration(seconds: 8)),
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: const EvDetailPage(itemId: 'm1', enableAnimations: false),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Hero content: logo, meta, tagline, overview, credits (max 2 directors, max 4 actors).
        final heroFinder = find.byKey(const Key('ev_detail_hero'));
        expect(find.byKey(const ValueKey<String>('ev_detail_logo_detail_test_logo_m1')), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.textContaining('9.4')), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.text('科幻 / 动作 / 悬疑')), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))), findsOneWidget);
        expect(find.descendant(of: heroFinder, matching: find.text('115 直连')), findsNothing);
        expect(find.descendant(of: heroFinder, matching: find.text('你的头脑就是犯罪现场。')), findsOneWidget);

        final creditsFinder = find.byKey(const Key('ev_detail_credits'));
        expect(creditsFinder, findsOneWidget);
        final creditsText = tester
            .widgetList<Text>(find.descendant(of: creditsFinder, matching: find.byType(Text)))
            .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
            .join();
        expect(creditsText, contains('克里斯托弗·诺兰、副导演甲'));
        expect(creditsText, isNot(contains('第三导演')));
        expect(creditsText, contains('莱昂纳多·迪卡普里奥、约瑟夫·高登-莱维特、艾略特·佩吉、汤姆·哈迪'));
        expect(creditsText, isNot(contains('第五主演')));

        // Initial backdrop is index 0; after 8s rotates to index 1 (and trailer triggers at 8s), with no backdrop dots.
        expect(h.stage.activeBackdropKey, contains('detail_test_bd_m1_0'));
        expect(find.byKey(const Key('ev_detail_bg_dot_0')), findsNothing);
        await tester.pump(const Duration(seconds: 7));
        expect(find.text('1 秒后播放预告'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('预告片'), findsOneWidget);
        expect(find.byKey(const Key('ev_detail_trailer_stop')), findsOneWidget);
        expect(h.immersionPlayback.showVideoCalls.last?.id, 'tr_m1');

        // Clicking trailer capsule stops live trailer and restores backdrop.
        await tester.tap(find.byKey(const Key('ev_detail_trailer_btn')));
        await tester.pump();
        expect(find.byKey(const Key('ev_detail_trailer_stop')), findsNothing);

        // Movie scroll veil blurs (detailNoBlur == false).
        expect(h.stage.mode, EvStageMode.detail);
        expect(h.stage.detailNoBlur, isFalse);

        // People carousel and bottom 3-column facts exist, with studio moved into 信息 column.
        expect(find.byKey(const Key('ev_detail_people_shelf')), findsOneWidget);
        expect(find.text('第五主演仅在演职员表'), findsOneWidget);
        expect(find.byKey(const Key('ev_detail_facts')), findsOneWidget);
        expect(find.text('关于这部电影'), findsNothing);
        expect(find.text('信息'), findsOneWidget);
        expect(find.text('规格'), findsOneWidget);
        expect(find.text('华纳兄弟 · 传奇影业'), findsOneWidget);
        expect(find.text('文件'), findsOneWidget);
        expect(find.textContaining('115 直连'), findsOneWidget);
        expect(find.text('148 分钟'), findsOneWidget);
      },
    );

    testWidgets(
      'safe episode stills: <3 hides pill & does not play; >=3 plays slideshow labeled with season/episode every 3.2s at top 4.75rem',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Case A: < 3 safe stills -> no trailer pill.
        final hFew = _createHarness(
          data: _buildFixtureData(
            seriesSafeStills: [
              SafeEpisodeStill(image: _FakeArtworkRef('only_1'), seasonNumber: 1, episodeNumber: 1),
              SafeEpisodeStill(image: _FakeArtworkRef('only_2'), seasonNumber: 1, episodeNumber: 2),
            ],
          ),
        );
        await tester.pumpWidget(
          _wrapDetail(
            hFew,
            child: const EvDetailPage(itemId: 's1', enableAnimations: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_trailer_btn')), findsNothing);
        expect(find.byKey(const Key('ev_detail_safe_still_label')), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await hFew.dispose();

        // Case B: >= 3 safe stills -> countdown & 3.2s slideshow with dynamic season/episode labels at top 4.75rem.
        final hMany = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: Duration(seconds: 8)),
          data: _buildFixtureData(
            seriesSafeStills: [
              SafeEpisodeStill(
                image: _FakeArtworkRef('safe_a'),
                seasonNumber: 2,
                episodeNumber: 1,
                seasonName: '第 2 季',
              ),
              SafeEpisodeStill(
                image: _FakeArtworkRef('safe_b'),
                episodeNumber: 4,
                seasonName: '季 3',
              ),
              SafeEpisodeStill(
                image: _FakeArtworkRef('safe_c'),
                episodeNumber: 7,
              ),
              SafeEpisodeStill(
                image: _FakeArtworkRef('safe_d'),
              ),
            ],
          ),
        );
        addTearDown(hMany.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            hMany,
            child: const EvDetailPage(itemId: 's1', enableAnimations: false),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('8 秒后播放片段'), findsOneWidget);
        // Tap pill early to start safe still slideshow (shown only inside the trailer capsule, no top banner).
        await tester.tap(find.byKey(const Key('ev_detail_trailer_btn')));
        await tester.pump();

        expect(find.byKey(const Key('ev_detail_safe_still_label')), findsNothing);
        expect(find.byKey(const Key('ev_detail_trailer_stop')), findsOneWidget);
        expect(find.text('正片片段 · S2E1'), findsOneWidget);
        expect(hMany.stage.activeBackdropKey, contains('detail_test_safe_a'));

        await tester.pump(const Duration(milliseconds: 3200));
        expect(hMany.stage.activeBackdropKey, contains('detail_test_safe_b'));
        expect(find.text('正片片段 · E4'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 3200));
        expect(hMany.stage.activeBackdropKey, contains('detail_test_safe_c'));
        expect(find.text('正片片段 · E7'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 3200));
        expect(hMany.stage.activeBackdropKey, contains('detail_test_safe_d'));
        expect(find.text('正片片段'), findsOneWidget);

        // Tap again to stop and restore backdrop.
        await tester.tap(find.byKey(const Key('ev_detail_trailer_btn')));
        await tester.pump();
        expect(find.byKey(const Key('ev_detail_trailer_stop')), findsNothing);
        expect(hMany.stage.activeBackdropKey, contains('detail_test_bd_s1_0'));
      },
    );

    testWidgets(
      'series auto-selects first unwatched season, switches seasons, protects unwatched overview (0.6s reveal), and swaps stage backdrop on 100ms hover',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness(
          initialPrefs: const LocalPreferences(
            detailTrailerDelay: null,
            hideUnwatchedOverview: true,
          ),
        );
        addTearDown(h.dispose);

        PlayTarget? epTarget;
        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: EvDetailPage(
              itemId: 's1',
              enableAnimations: false,
              onPlayTarget: (t, _, _) => epTarget = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Series stage mode uses detailNoBlur == true.
        expect(h.stage.mode, EvStageMode.detail);
        expect(h.stage.detailNoBlur, isTrue);

        // Season 1 has all episodes watched -> auto-selected Season 2 (progress shown inline in tab: 1 / 3).
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_season_tab_sea2')),
            matching: find.text('1 / 3'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ev_episode_card_s2_e1')), findsOneWidget);
        expect(find.byKey(const Key('ev_episode_card_s2_e3')), findsOneWidget);

        // EvEpisodeCard exposes public card & episode properties for W4.4 quick look.
        final epWidget = tester.widget<EvEpisodeCard>(find.byKey(const Key('ev_episode_card_s2_e3')));
        expect(epWidget.card.id, 's2_e3');
        expect(epWidget.episode.episodeNumber, 3);

        // Played checkmark only on watched episode s2_e1.
        expect(find.byKey(const Key('ev_episode_played_s2_e1')), findsOneWidget);
        expect(find.byKey(const Key('ev_episode_played_s2_e2')), findsNothing);
        expect(find.byKey(const Key('ev_episode_played_s2_e3')), findsNothing);

        // v2: overview appears on hover (and after 0.6s for unwatched spoiler protection), not at rest.
        expect(find.byKey(const Key('ev_episode_overview_s2_e1')), findsNothing);
        expect(find.byKey(const Key('ev_episode_overview_s2_e3')), findsNothing);

        // Scroll down so episode cards are comfortably visible.
        await tester.drag(find.byKey(const Key('ev_detail_scroller')), const Offset(0, -350));
        await tester.pumpAndSettle();

        // Hover unwatched episode s2_e3:
        // - before 100ms: rapid sweep does not switch backdrop yet
        // - at 100ms: stage switches to blurred episode still (previewBlur: true, veilLifted: true)
        // - at 600ms: unwatched overview reveals!
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        final ep3Center = tester.getCenter(find.byKey(const Key('ev_episode_card_s2_e3')));
        await mouse.moveTo(ep3Center);
        await tester.pump(const Duration(milliseconds: 50));
        expect(h.stage.previewBackdrop, isNull);
        expect(h.stage.veilLifted, isFalse);

        await tester.pump(const Duration(milliseconds: 350));
        expect(h.stage.veilLifted, isTrue);
        expect(h.stage.previewBackdrop, isNotNull);
        expect(h.stage.previewBlur, isTrue);
        expect(h.stage.activeBackdropKey, contains('detail_test_still_s2_e3'));
        expect(find.byKey(const Key('ev_episode_overview_s2_e3')), findsNothing);

        await tester.pump(const Duration(milliseconds: 220));
        expect(find.byKey(const Key('ev_episode_overview_s2_e3')), findsOneWidget);

        // Move away: overview hides, and after 900ms stage restores base backdrop.
        await mouse.moveTo(const Offset(5, 5));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('ev_episode_overview_s2_e3')), findsNothing);
        await tester.pump(const Duration(milliseconds: 750));
        expect(h.stage.veilLifted, isFalse);
        expect(h.stage.previewBlur, isFalse);
        expect(h.stage.activeBackdropKey, contains('detail_test_bd_s1_0'));

        // Tap episode s2_e2 to play with resumePosition & season/episode metadata.
        await tester.tap(find.byKey(const Key('ev_episode_card_s2_e2')));
        await tester.pump();
        expect(epTarget?.itemId, 's2_e2');
        expect(epTarget?.startAt, const Duration(minutes: 12));
        expect(epTarget?.seriesId, 's1');
        expect(epTarget?.seasonId, 'sea2');
        expect(epTarget?.episodeNumber, 2);

        // Switch to Season 1 (normalized label 「第 1 季」 with completed check icon).
        await tester.tap(find.byKey(const Key('ev_detail_season_tab_sea1')));
        await tester.pumpAndSettle();
        expect(find.text('第 1 季'), findsOneWidget);
        expect(find.byKey(const Key('ev_episode_card_s1_e1')), findsOneWidget);
      },
    );

    testWidgets(
      'scrolled detail episode hover switches previewBackdrop onto top Stack slot with opacity 1.0 and soft 0.30 veil (blur 0) within 400ms in paper and cinema themes',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final themeMode in const [ThemeMode.paper, ThemeMode.cinema]) {
          final h = _createHarness(
            initialPrefs: LocalPreferences(
              theme: themeMode,
              detailTrailerDelay: null,
              themeMusic: false,
            ),
          );
          // Pre-seed stage with a prior backdrop (like navigating from browse page)
          // so entering detail page puts series backdrop on slot 1, forcing first
          // episode hover to switch active slot 1 -> 0.
          h.stage.setBaseBackdrop(
            ArtworkPlan(
              layers: [ArtworkLayer(source: _FakeArtworkRef('prior_home'), fit: ArtworkFit.cover)],
              fallbackTitle: 'Home',
            ),
          );

          await tester.pumpWidget(
            _wrapDetail(
              h,
              child: const EvDetailPage(itemId: 's1', enableAnimations: false),
            ),
          );
          await tester.pumpAndSettle();

          // Scroll down past the full veil threshold (scrollProgress == 1.0) while keeping episode cards in view.
          final scroller = tester.widget<SingleChildScrollView>(
            find.byKey(const Key('ev_detail_scroller')),
          ).controller!;
          scroller.jumpTo(560);
          await tester.pumpAndSettle();
          expect(h.stage.scrollProgress, closeTo(1.0, 1e-6));

          if (themeMode == ThemeMode.paper) {
            expect(find.byKey(const Key('ev_stage_veil_fill')), findsNothing);
            expect(
              tester.widget<AnimatedOpacity>(find.byKey(const Key('ev_stage_frame'))).opacity,
              closeTo(0.14, 0.01),
            );
            expect(
              tester.widget<ImageFiltered>(find.byKey(const Key('ev_stage_frame_blur'))).enabled,
              isTrue,
            );
          }

          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);

          Stack backdropStack() => tester.widget<Stack>(
            find.ancestor(
              of: find.byKey(const ValueKey<String>('ev_stage_slot_0')),
              matching: find.byType(Stack),
            ).first,
          );

          // Hover episode s2_e2 and advance 550ms (100ms debounce + 450ms v2 transition).
          await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_episode_card_s2_e2'))));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 450));

          expect(h.stage.previewBackdrop, isNotNull);
          expect(stageArtworkKey(h.stage.previewBackdrop), contains('detail_test_still_s2_e2'));
          expect(h.stage.veilLifted, isTrue);

          final topKey1 = backdropStack().children[1].key! as ValueKey<String>;
          final topSlot1 = find.byKey(topKey1);
          expect(
            find.descendant(
              of: topSlot1,
              matching: find.byKey(const ValueKey<String>('detail_test_still_s2_e2')),
            ),
            findsOneWidget,
            reason: 'New episode still must be on top Stack slot in $themeMode',
          );
          final topAnimOpacity1 = tester.widget<AnimatedOpacity>(
            find.descendant(of: topSlot1, matching: find.byType(AnimatedOpacity)),
          );
          final topFade1 = tester.widget<FadeTransition>(
            find.descendant(of: topSlot1, matching: find.byType(FadeTransition)),
          );
          expect(topAnimOpacity1.opacity, 1.0);
          expect(topFade1.opacity.value, 1.0);

          final veilFill = tester.widget<ColoredBox>(find.byKey(const Key('ev_stage_veil_fill')));
          expect(veilFill.color.a, closeTo(0.30, 0.01));
          final expectedBg = themeMode == ThemeMode.paper ? EvTheme.paper.bg : EvTheme.cinema.bg;
          expect(veilFill.color.toARGB32() & 0x00FFFFFF, expectedBg.toARGB32() & 0x00FFFFFF);
          expect(
            find.descendant(
              of: find.byKey(const Key('ev_stage_veil')),
              matching: find.byType(BackdropFilter),
            ),
            findsNothing,
          );

          // Hover a second episode s2_e3 (toggling slot again) and verify 450ms top-slot full opacity.
          await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_episode_card_s2_e3'))));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pump(const Duration(milliseconds: 450));

          expect(stageArtworkKey(h.stage.previewBackdrop), contains('detail_test_still_s2_e3'));
          final topKey2 = backdropStack().children[1].key! as ValueKey<String>;
          expect(topKey2, isNot(topKey1));
          final topSlot2 = find.byKey(topKey2);
          expect(
            find.descendant(
              of: topSlot2,
              matching: find.byKey(const ValueKey<String>('detail_test_still_s2_e3')),
            ),
            findsOneWidget,
          );
          expect(
            tester.widget<FadeTransition>(
              find.descendant(of: topSlot2, matching: find.byType(FadeTransition)),
            ).opacity.value,
            1.0,
          );

          // Clean up hover & timers before next iteration.
          await mouse.moveTo(const Offset(5, 5));
          await tester.pump(const Duration(milliseconds: 950));
          await tester.pumpAndSettle();
          await mouse.removePointer();
          await tester.pumpWidget(const SizedBox.shrink());
          await h.dispose();
        }
      },
    );
  });

  group('C4.3 EmbyViewSubtitles season generation state machine & null-subtitles hiding', () {
    testWidgets('hides AI season button and episode subtitle badges when subtitles service is null', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final h = _createHarness(withSubtitles: false);
      addTearDown(h.dispose);

      await tester.pumpWidget(
        _wrapDetail(
          h,
          child: const EvDetailPage(itemId: 's1', enableAnimations: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ev_detail_ai_season_btn')), findsNothing);
      expect(find.byKey(const Key('ev_episode_sub_badge_s2_e1')), findsNothing);
      expect(find.byKey(const Key('ev_episode_sub_badge_s2_e2')), findsNothing);
      expect(find.byKey(const Key('ev_episode_sub_badge_s2_e3')), findsNothing);
    });

    testWidgets(
      'distinguishes complete vs partial availability, quotes & queues season, streams job states, and supports episode & season cancel',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var budgetExceededFirst = true;
        final subs = _FakeSubtitles(
          availabilityById: const {
            's2_e1': SubtitleAvailability(
              chinese: ChineseSubtitleState.complete,
              hasAiChinese: true,
            ),
            's2_e2': SubtitleAvailability(
              chinese: ChineseSubtitleState.partial,
              reason: '仅覆盖前半集',
            ),
            's2_e3': SubtitleAvailability(
              chinese: ChineseSubtitleState.canGenerate,
            ),
          },
          quoteBuilder: (seriesId, seasonId) async {
            if (budgetExceededFirst) {
              budgetExceededFirst = false;
              return SeasonQuote(
                id: 'quote_exceeded',
                seriesId: seriesId,
                seasonId: seasonId,
                seasonName: '第 2 季',
                episodeIds: const ['s2_e2', 's2_e3'],
                completedCount: 1,
                pendingCount: 2,
                estimatedCostMicros: 2500000,
                budget: BudgetState.exceeded,
                reason: '本月已达到 30 美元预算上限',
              );
            }
            return SeasonQuote(
              id: 'quote_ok',
              seriesId: seriesId,
              seasonId: seasonId,
              seasonName: '第 2 季',
              episodeIds: const ['s2_e2', 's2_e3'],
              completedCount: 1,
              pendingCount: 2,
              estimatedCostMicros: 1200000,
              budget: BudgetState.available,
              reason: '预计耗时约 4 分钟',
            );
          },
        );

        final h = _createHarness(
          initialPrefs: const LocalPreferences(

            detailTrailerDelay: null,
          ),
          subtitles: subs,
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: const EvDetailPage(itemId: 's1', enableAnimations: false),
          ),
        );
        await tester.pumpAndSettle();

        // Only s2_e1 (complete) counts toward 「AI 中字 1 / 3」; s2_e2 is next-up so top-left badge shows 「下一集」.
        expect(find.text('AI 中字 1 / 3'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e1')),
            matching: find.text('AI 中字'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_card_s2_e2')),
            matching: find.text('下一集'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ev_episode_sub_badge_s2_e3')), findsNothing);

        // Scroll episodes bar into clear view.
        await tester.drag(find.byKey(const Key('ev_detail_scroller')), const Offset(0, -300));
        await tester.pumpAndSettle();

        // 1st click: budget exceeded quote -> confirm disabled, shows reason, close with cancel.
        await tester.tap(find.byKey(const Key('ev_detail_ai_season_btn')));
        await tester.pumpAndSettle();
        expect(subs.quoteCalls.length, 1);
        expect(find.byKey(const Key('ev_season_quote_dialog')), findsOneWidget);
        expect(find.text('\$2.50'), findsOneWidget);
        expect(find.text('已超出本月预算'), findsOneWidget);
        expect(find.text('本月已达到 30 美元预算上限'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_season_quote_confirm')));
        await tester.pump();
        expect(subs.queueCalls, isEmpty);

        await tester.tap(find.byKey(const Key('ev_season_quote_cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_season_quote_dialog')), findsNothing);

        // 2nd click: budget available quote -> confirm calls queueSeason(quote).
        await tester.tap(find.byKey(const Key('ev_detail_ai_season_btn')));
        await tester.pumpAndSettle();
        expect(find.text('\$1.20'), findsOneWidget);
        expect(find.text('预算可用'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_season_quote_confirm')));
        await tester.pumpAndSettle();
        expect(subs.queueCalls.length, 1);
        expect(subs.queueCalls.single.id, 'quote_ok');

        // Stream job update 1: queued + transcribing.
        subs.emitJobs(const [
          SeasonJob(
            id: 'job_sea2',
            seriesId: 's1',
            seasonId: 'sea2',
            seasonName: '第 2 季',
            completedCount: 1,
            total: 3,
            episodes: [
              EpisodeJob(episodeId: 's2_e1', name: 'E1', state: EpisodeJobState.completed),
              EpisodeJob(episodeId: 's2_e2', name: 'E2', state: EpisodeJobState.transcribing),
              EpisodeJob(episodeId: 's2_e3', name: 'E3', state: EpisodeJobState.queued),
            ],
          ),
        ]);
        await tester.pumpAndSettle();

        expect(find.text('AI 中字 1 / 3'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e2')),
            matching: find.text('听写中'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e3')),
            matching: find.text('排队中'),
          ),
          findsOneWidget,
        );

        // Single-episode cancel on queued s2_e3.
        await tester.tap(find.byKey(const Key('ev_episode_sub_cancel_s2_e3')));
        await tester.pump();
        expect(subs.cancelCalls, [('job_sea2', 's2_e3')]);

        // Stream job update 2: s2_e2 translating -> completed, s2_e3 translating.
        subs.emitJobs(const [
          SeasonJob(
            id: 'job_sea2',
            seriesId: 's1',
            seasonId: 'sea2',
            seasonName: '第 2 季',
            completedCount: 2,
            total: 3,
            episodes: [
              EpisodeJob(episodeId: 's2_e1', name: 'E1', state: EpisodeJobState.completed),
              EpisodeJob(episodeId: 's2_e2', name: 'E2', state: EpisodeJobState.completed),
              EpisodeJob(episodeId: 's2_e3', name: 'E3', state: EpisodeJobState.translating),
            ],
          ),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('AI 中字 2 / 3'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e2')),
            matching: find.text('AI 中字'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e3')),
            matching: find.text('翻译中'),
          ),
          findsOneWidget,
        );

        // v2: Clicking AI pill while active opens EvAiSeasonPopover -> click 「取消整季…」 -> in-place confirm -> 「取消整季」.
        await tester.tap(find.byKey(const Key('ev_detail_ai_season_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_ai_popover')), findsOneWidget);
        await tester.tap(find.byKey(const Key('ev_detail_ai_cancel_trigger')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_ai_confirm_box')), findsOneWidget);
        await tester.tap(find.byKey(const Key('ev_detail_ai_confirm_cancel_btn')));
        await tester.pumpAndSettle();
        expect(subs.cancelCalls.last, ('job_sea2', null));

        // Final failed state renders 「失败」.
        subs.emitJobs(const [
          SeasonJob(
            id: 'job_sea2',
            seriesId: 's1',
            seasonId: 'sea2',
            seasonName: '第 2 季',
            completedCount: 2,
            total: 3,
            episodes: [
              EpisodeJob(episodeId: 's2_e1', name: 'E1', state: EpisodeJobState.completed),
              EpisodeJob(episodeId: 's2_e2', name: 'E2', state: EpisodeJobState.completed),
              EpisodeJob(
                episodeId: 's2_e3',
                name: 'E3',
                state: EpisodeJobState.failed,
                failure: EmbyViewFailure('网络超时'),
              ),
            ],
          ),
        ]);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_sub_badge_s2_e3')),
            matching: find.text('失败'),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('Regressions: quality merge, immersion failure reset + countdown restart, disabled secondary buttons, concurrent series fetch', () {
    testWidgets('merges data.quality fields into card.quality, disables unwired hero buttons, and resets trailer & restarts countdown on failure', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final card = _makeCard(
        id: 'm_merge', title: '字段合并测试', backdropCount: 3,
        quality: const MediaQuality(resolution: '4K', origin: MediaOrigin.nasLocal),
      );
      final data = _FakeDetailData(
        details: {'m_merge': MediaDetail(card: card, playTarget: const PlayTarget(itemId: 'm_merge'))},
        qualityByItem: {'m_merge': const MediaQuality(videoRange: 'Dolby Vision', audioLabel: 'Atmos')},
        themeByItem: {'m_merge': const ThemeMedia(trailer: _FakePreviewRef(id: 'tr_merge', name: '预告片'))},
      );
      final h = _createHarness(
        initialPrefs: const LocalPreferences(detailTrailerDelay: Duration(seconds: 4)),
        data: data,
      );
      addTearDown(h.dispose);

      await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 'm_merge', enableAnimations: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 1. Field-level quality merge keeps card fields and adds data.quality fields.
      final heroFinder = find.byKey(const Key('ev_detail_hero'));
      expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_uhd4k'))), findsOneWidget);
      expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_dolbyVision'))), findsOneWidget);
      expect(find.descendant(of: heroFinder, matching: find.byKey(const Key('ev_spec_badge_dolbyAtmos'))), findsOneWidget);
      expect(find.descendant(of: heroFinder, matching: find.text('NAS 本地')), findsNothing);
      expect(find.text('本地片库'), findsOneWidget);

      // 2. More button removed; favorite & played action buttons are wired and clearly visible.
      expect(find.byKey(const Key('ev_detail_more_btn')), findsNothing);
      expect(find.byKey(const Key('ev_detail_favorite_btn')), findsOneWidget);
      expect(find.byKey(const Key('ev_detail_played_btn')), findsOneWidget);
      expect(tester.widget<EvToggleIconButton>(find.byKey(const Key('ev_detail_favorite_btn'))).onChanged, isNotNull);
      expect(tester.widget<EvToggleIconButton>(find.byKey(const Key('ev_detail_played_btn'))).onChanged, isNotNull);

      // 3. Start trailer, emit video failure -> resets trailerLive, restarts ticking countdown, and unlocks 7s backdrop rotation.
      await tester.tap(find.byKey(const Key('ev_detail_trailer_btn')));
      await tester.pump();
      expect(find.text('预告片'), findsOneWidget);

      h.immersionPlayback.emit(const ImmersionSnapshot(video: PreviewState.failed));
      await tester.pump();
      expect(find.text('4 秒后播放预告'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('3 秒后播放预告'), findsOneWidget);

      // Stop manually after starting again, and verify 8s backdrop rotation is unlocked (not frozen).
      final initialBd = h.stage.activeBackdropKey;
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('1 秒后播放预告'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('预告片'), findsOneWidget);
      h.immersionPlayback.emit(const ImmersionSnapshot(video: PreviewState.idle));
      await tester.pump();
      expect(find.text('4 秒后播放预告'), findsOneWidget);
      // Let 4s pass (total 8s since start -> v2 backdrop rotated on 8s interval!).
      await tester.pump(const Duration(seconds: 4));
      expect(h.stage.activeBackdropKey, isNot(initialBd));
    });

    testWidgets('starts seasons and safeEpisodeStills concurrently in _loadSeries', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final seasonsC = Completer<List<SeasonSummary>>();
      final stillsC = Completer<List<SafeEpisodeStill>>();
      var seasonsStarted = false, stillsStarted = false;

      final sCard = _makeCard(id: 's_conc', title: '并发剧集', kind: MediaKind.series, childCount: 1);
      final data = _FakeDetailData(
        details: {'s_conc': MediaDetail(card: sCard)},
        onSeasons: (_) { seasonsStarted = true; return seasonsC.future; },
        onSafeStills: (_) { stillsStarted = true; return stillsC.future; },
      );
      final h = _createHarness(initialPrefs: const LocalPreferences(detailTrailerDelay: null), data: data);
      addTearDown(h.dispose);

      await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 's_conc', enableAnimations: false)));
      await tester.pump();
      await tester.pump();

      expect(seasonsStarted, isTrue);
      expect(stillsStarted, isTrue);

      seasonsC.complete(const []);
      stillsC.complete(const []);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Visual review: Favorite & Played action buttons, rollback, series refresh, and no more button', () {
    EvIcon buttonIcon(WidgetTester tester, Key key) =>
        tester.widget<EvIcon>(find.descendant(of: find.byKey(key), matching: find.byType(EvIcon)));

    Tooltip buttonTooltip(WidgetTester tester, Key key) =>
        tester.widget<Tooltip>(find.descendant(of: find.byKey(key), matching: find.byType(Tooltip)));

    testWidgets(
      'removes more button, toggles favorite icon/highlight with re-entry guard, and rolls back with error message on failure',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Completer<void>? inFlight;
        var failNext = false;
        final movieCard = _makeCard(id: 'm_fav', title: '收藏测试电影', favorite: false, played: false);
        final data = _FakeDetailData(
          details: {'m_fav': MediaDetail(card: movieCard, playTarget: const PlayTarget(itemId: 'm_fav'))},
          onSetFavorite: (id, fav) async {
            final pending = inFlight;
            if (pending != null) return pending.future;
            if (failNext) throw const EmbyViewFailure('服务器拒绝写入');
          },
        );
        final h = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
          data: data,
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 'm_fav', enableAnimations: false)));
        await tester.pumpAndSettle();

        const favKey = Key('ev_detail_favorite_btn');
        expect(find.byKey(const Key('ev_detail_more_btn')), findsNothing);
        expect(tester.widget<EvToggleIconButton>(find.byKey(favKey)).value, isFalse);
        expect(buttonTooltip(tester, favKey).message, '收藏');

        // Start in-flight write: optimistic switch to filled heart, ignore second tap while busy.
        inFlight = Completer<void>();
        await tester.tap(find.byKey(favKey));
        await tester.pump();
        expect(tester.widget<EvToggleIconButton>(find.byKey(favKey)).value, isTrue);
        expect(buttonTooltip(tester, favKey).message, '已收藏');
        expect(data.favoriteCalls, [('m_fav', true)]);

        await tester.tap(find.byKey(favKey));
        await tester.pump();
        expect(data.favoriteCalls.length, 1, reason: 'In-flight favorite request must ignore re-entrant taps');

        inFlight.complete();
        inFlight = null;
        await tester.pumpAndSettle();
        expect(tester.widget<EvToggleIconButton>(find.byKey(favKey)).value, isTrue);

        // Second tap unfavorites back to outline heart.
        await tester.tap(find.byKey(favKey));
        await tester.pumpAndSettle();
        expect(data.favoriteCalls, [('m_fav', true), ('m_fav', false)]);
        expect(tester.widget<EvToggleIconButton>(find.byKey(favKey)).value, isFalse);
        expect(buttonTooltip(tester, favKey).message, '收藏');

        // Write failure rolls back immediately and shows clear error banner, dismissible by user.
        failNext = true;
        await tester.tap(find.byKey(favKey));
        await tester.pumpAndSettle();
        expect(tester.widget<EvToggleIconButton>(find.byKey(favKey)).value, isFalse);
        expect(buttonTooltip(tester, favKey).message, '收藏');
        expect(find.byKey(const Key('ev_detail_action_error')), findsOneWidget);
        expect(find.textContaining('收藏失败：服务器拒绝写入'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_detail_action_error_dismiss')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_action_error')), findsNothing);
      },
    );

    testWidgets(
      'toggles played highlight on series targeting whole seriesId, refreshes episodes list, and rolls back on failure',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var seriesAllPlayed = false;
        var failNext = false;
        const sea1 = SeasonSummary(id: 'sea1', name: '第 1 季', number: 1, total: 2);
        SeasonEpisodes buildEps(bool allPlayed) => SeasonEpisodes(
          season: sea1,
          playedCount: allPlayed ? 2 : 1,
          episodes: [
            _makeEpisode(id: 'e1', seriesId: 's_play', seasonId: 'sea1', number: 1, title: '第一集', overview: '简介1', played: true),
            _makeEpisode(id: 'e2', seriesId: 's_play', seasonId: 'sea1', number: 2, title: '第二集', overview: '简介2', played: allPlayed),
          ],
        );

        final episodesMap = <String, SeasonEpisodes>{'s_play:sea1': buildEps(false)};
        final seriesCard = _makeCard(
          id: 's_play',
          title: '整剧已看测试',
          kind: MediaKind.series,
          childCount: 1,
          played: false,
          withLogo: false,
        );
        final data = _FakeDetailData(
          details: {'s_play': MediaDetail(card: seriesCard, episodeCount: 2)},
          seasonsBySeries: {'s_play': const [sea1]},
          episodesBySeason: episodesMap,
          onSetPlayed: (id, played) async {
            if (failNext) throw const EmbyViewFailure('网络异常');
            seriesAllPlayed = played;
            episodesMap['s_play:sea1'] = buildEps(seriesAllPlayed);
          },
        );
        final h = _createHarness(
          initialPrefs: const LocalPreferences(theme: ThemeMode.paper, detailTrailerDelay: null, themeMusic: false),
          data: data,
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 's_play', enableAnimations: false)));
        await tester.pumpAndSettle();

        const playedKey = Key('ev_detail_played_btn');
        expect(buttonTooltip(tester, playedKey).message, '标为已看');
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_season_tab_sea1')),
            matching: find.text('1 / 2'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('ev_episode_played_e2')), findsNothing);

        // Tap played -> calls setPlayed with seriesId, highlights button, refreshes episodes to all played.
        await tester.tap(find.byKey(playedKey));
        await tester.pumpAndSettle();
        expect(data.playedCalls, [('s_play', true)]);
        expect(buttonTooltip(tester, playedKey).message, '已看');
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_season_tab_sea1')),
            matching: find.text('1 / 2'),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('ev_episode_played_e2')), findsOneWidget);

        // Verify active highlight fill color on played button (terracotta brand color).
        final activeContainer = tester.widget<AnimatedContainer>(
          find.descendant(of: find.byKey(playedKey), matching: find.byType(AnimatedContainer)),
        );
        expect((activeContainer.decoration! as BoxDecoration).color, EvTheme.paper.brand);

        // Failing unmark rolls back to played == true and shows error message.
        failNext = true;
        await tester.tap(find.byKey(playedKey));
        await tester.pumpAndSettle();
        expect(buttonTooltip(tester, playedKey).message, '已看');
        expect(find.byKey(const Key('ev_detail_action_error')), findsOneWidget);
        expect(find.textContaining('取消已看失败：网络异常'), findsOneWidget);
      },
    );
  });

  group('Horizontal scroll rows: no system scrollbar, header sliders only', () {
    testWidgets(
      'detail page horizontal rows disable system scrollbars; episode slider clicks and drags',
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final seriesCard = _makeCard(
          id: 's_scroll',
          title: '滚动条测试剧集',
          kind: MediaKind.series,
          childCount: 8,
          withLogo: false,
        );
        final seasons = [
          for (var i = 1; i <= 8; i++)
            SeasonSummary(id: 'sea_$i', name: '第 $i 季', number: i, total: 10),
        ];
        final episodes = SeasonEpisodes(
          season: seasons.first,
          playedCount: 2,
          episodes: [
            for (var i = 1; i <= 10; i++)
              _makeEpisode(
                id: 'ep_$i',
                seriesId: 's_scroll',
                seasonId: 'sea_1',
                number: i,
                title: '第 $i 集标题',
                overview: '第 $i 集简介内容。',
                played: i <= 2,
              ),
          ],
        );
        final similar = [
          for (var i = 1; i <= 12; i++)
            _makeCard(id: 'sim_$i', title: '相似推荐 $i', libraryId: 'movie', year: 2020 + (i % 5)),
        ];
        final people = [
          for (var i = 1; i <= 16; i++)
            PersonCredit(id: 'p_$i', name: '演职员 $i', role: i <= 2 ? 'Director' : 'Actor', character: '角色 $i'),
        ];

        final data = _FakeDetailData(
          details: {'s_scroll': MediaDetail(card: seriesCard, episodeCount: 80)},
          seasonsBySeries: {'s_scroll': seasons},
          episodesBySeason: {'s_scroll:sea_1': episodes},
          similarByItem: {'s_scroll': similar},
          peopleByItem: {'s_scroll': people},
        );
        final h = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
          data: data,
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 's_scroll', enableAnimations: false)));
        await tester.pumpAndSettle();

        // 1. No system Scrollbar or RawScrollbar anywhere on the detail page (even under macOS target platform).
        expect(find.byType(Scrollbar), findsNothing);
        expect(find.byType(RawScrollbar), findsNothing);

        // 2. All 4 horizontal SingleChildScrollViews (season tabs, episode track, similar shelf, people shelf)
        //    inherit a ScrollConfiguration with scrollbars disabled.
        final horizFinder = find.byWidgetPredicate(
          (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
        );
        expect(horizFinder, findsNWidgets(4));
        const sentinel = SizedBox.shrink();
        for (final el in tester.elementList(horizFinder)) {
          final built = ScrollConfiguration.of(el).buildScrollbar(
            el,
            sentinel,
            ScrollableDetails.horizontal(),
          );
          expect(identical(built, sentinel), isTrue);
        }

        // 3. All 3 overflowing horizontal tracks render right-aligned header sliders (no bottom scrollbar).
        final episodesSection = find.byKey(const Key('ev_detail_episodes_section'));
        final similarShelf = find.byKey(const Key('ev_detail_similar_shelf'));
        final peopleShelf = find.byKey(const Key('ev_detail_people_shelf'));
        expect(find.byKey(const ValueKey('ev_shelf_scrollbar_opacity')), findsNothing);
        for (final section in [episodesSection, similarShelf, peopleShelf]) {
          final sliderFinder = find.descendant(
            of: section,
            matching: find.byKey(const ValueKey('ev_shelf_header_slider')),
          );
          expect(sliderFinder, findsOneWidget);
        }

        // 4. Similar and people sliders sit flush right against the quiet gutter (never centered).
        final quietGutter = EvScale.fromSize(const Size(1440, 900), quietNav: true).gutter;
        final similarSliderRect = tester.getRect(
          find.descendant(of: similarShelf, matching: find.byKey(const ValueKey('ev_shelf_header_slider'))),
        );
        expect(similarSliderRect.right, closeTo(1440.0 - quietGutter, 1.5));

        // 5. Horizontal scroll on episodes track advances its header slider offset.
        final epSliderBefore = tester.widget<EvShelfHeaderSlider>(
          find.descendant(of: episodesSection, matching: find.byKey(const ValueKey('ev_shelf_header_slider'))),
        );
        final epTrack = tester.widget<SingleChildScrollView>(find.byKey(const Key('ev_detail_episodes_track')));
        epTrack.controller!.jumpTo(epTrack.controller!.offset + 240);
        await tester.pumpAndSettle();
        final epSliderAfter = tester.widget<EvShelfHeaderSlider>(
          find.descendant(of: episodesSection, matching: find.byKey(const ValueKey('ev_shelf_header_slider'))),
        );
        expect(epSliderAfter.offset, greaterThan(epSliderBefore.offset));

        // 6. Clicking the slider track jumps the row, dragging the thumb scrolls it back.
        final epCtrl = epTrack.controller!;
        final epSlider = find.descendant(of: episodesSection, matching: find.byKey(const ValueKey('ev_shelf_header_slider')));
        await tester.ensureVisible(epSlider);
        await tester.pumpAndSettle();
        final epRect = tester.getRect(epSlider);
        await tester.tapAt(Offset(epRect.right - 2, epRect.center.dy));
        await tester.pumpAndSettle();
        expect(epCtrl.offset, closeTo(epCtrl.position.maxScrollExtent, 1.0));
        await tester.drag(
          find.descendant(of: epSlider, matching: find.byKey(const ValueKey('ev_shelf_header_slider_thumb'))),
          Offset(-epRect.width, 0),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        expect(epCtrl.offset, closeTo(0.0, 1.0));
      },
    );

    testWidgets(
      'long detail overview shows expand trigger that opens full overview dialog, while short overview omits it',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final longOverview = List.filled(18, '这是一段很长的电影剧情介绍，用来验证超过两行时可以点击展开完整内容。').join();
        final longDetail = MediaDetail(
          card: _makeCard(id: 'mov_long', title: '长简介电影', overview: longOverview),
          tagline: '漫长旅途的起点',
        );
        final shortDetail = MediaDetail(
          card: _makeCard(id: 'mov_short', title: '短简介电影', overview: '简短介绍。'),
        );

        final data = _FakeDetailData(details: {'mov_long': longDetail, 'mov_short': shortDetail});
        final h = _createHarness(data: data);
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 'mov_long', enableAnimations: false)));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_detail_overview_expand')), findsOneWidget);
        await tester.tap(find.byKey(const Key('ev_detail_overview_expand')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_detail_overview_dialog')), findsOneWidget);
        expect(find.text(longOverview), findsWidgets);

        await tester.tap(find.byKey(const Key('ev_detail_overview_dialog_close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_overview_dialog')), findsNothing);

        await tester.pumpWidget(_wrapDetail(h, child: const EvDetailPage(itemId: 'mov_short', enableAnimations: false)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_overview_expand')), findsNothing);
      },
    );
  });

  group('Clickable metadata (genre, studio, external links) and multi-column Media Info track cards', () {
    const kVideoStream4k = MediaStreamDetail(
      type: MediaStreamType.video,
      index: 0,
      title: '4K HEVC Dolby Vision',
      codec: 'hevc',
      profile: 'Main 10',
      level: 153,
      width: 3840,
      height: 2160,
      aspectRatio: '16:9',
      isInterlaced: false,
      frameRate: 23.976,
      bitrateBps: 58000000,
      colorPrimaries: 'bt2020',
      colorSpace: 'bt2020nc',
      colorTransfer: 'smpte2084',
      bitDepth: 10,
      pixelFormat: 'yuv420p10le',
      refFrames: 1,
    );
    const kAudioStreamAtmos = MediaStreamDetail(
      type: MediaStreamType.audio,
      index: 1,
      title: 'English TrueHD 7.1 (默认)',
      embeddedTitle: 'Atmos 7.1',
      language: 'eng',
      codec: 'truehd',
      profile: 'Dolby TrueHD + Atmos',
      channelLayout: '7.1',
      channels: 8,
      sampleRate: 48000,
      bitDepth: 24,
      isDefault: true,
    );
    const kSubStreamZh = MediaStreamDetail(
      type: MediaStreamType.subtitle,
      index: 2,
      title: '简体中文 (SUBRIP)',
      embeddedTitle: '中英双语',
      language: 'chi',
      codec: 'subrip',
      width: 1920,
      height: 1080,
      isDefault: true,
      isForced: true,
      isHearingImpaired: true,
      isExternal: true,
    );
    const kVideoStream1080 = MediaStreamDetail(
      type: MediaStreamType.video,
      index: 0,
      title: '1080p H.264',
      codec: 'h264',
      profile: 'High',
      level: 4.1,
      width: 1920,
      height: 1080,
      frameRate: 24.0,
      bitrateBps: 8500000,
    );
    const kAudioStreamDts = MediaStreamDetail(
      type: MediaStreamType.audio,
      index: 1,
      title: 'DTS 5.1',
      language: 'jpn',
      codec: 'dts',
      channelLayout: '5.1',
      channels: 6,
      sampleRate: 48000,
    );

    testWidgets(
      'genre & studio chips open poster wall with expected WallScope, external links validate http/https and invoke callback, and empty refs fall back to plain text',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final richCard = _makeCard(
          id: 'm_meta',
          title: '沙丘',
          genres: const ['科幻', '冒险'],
          quality: const MediaQuality(resolution: '4K', origin: MediaOrigin.nasLocal),
        );
        final fallbackCard = _makeCard(
          id: 'm_plain',
          title: '纯文本降级电影',
          genres: const ['悬疑', '犯罪'],
          quality: const MediaQuality(resolution: '1080p', origin: MediaOrigin.nasLocal),
        );

        final data = _FakeDetailData(
          details: {
            'm_meta': MediaDetail(
              card: richCard,
              studios: const ['Warner Bros.', 'Legendary Pictures'],
              genreRefs: const [
                NamedRef(id: 'g-scifi', name: '科幻'),
                NamedRef(id: 'g-adv', name: '冒险'),
              ],
              studioRefs: const [
                NamedRef(id: 's-wb', name: 'Warner Bros.'),
                NamedRef(id: 's-leg', name: 'Legendary Pictures'),
              ],
              externalLinks: const [
                ExternalLink(name: 'IMDb', url: 'https://www.imdb.com/title/tt1160419'),
                ExternalLink(name: 'TheMovieDb', url: 'http://www.themoviedb.org/movie/438631'),
                ExternalLink(name: 'BadScheme', url: 'javascript:alert(1)'),
              ],
              streams: const [kVideoStream4k, kAudioStreamAtmos, kSubStreamZh],
            ),
            'm_plain': MediaDetail(
              card: fallbackCard,
              studios: const ['独立制片厂'],
            ),
          },
        );

        final h = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
          data: data,
        );
        addTearDown(h.dispose);

        final openedWalls = <(WallQuery, String?)>[];
        final openedUrls = <Uri>[];

        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: EvDetailPage(
              itemId: 'm_meta',
              enableAnimations: false,
              onOpenWall: (q, {title}) => openedWalls.add((q, title)),
              onOpenExternalUrl: (uri) => openedUrls.add(uri),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll to facts section.
        await tester.ensureVisible(find.byKey(const Key('ev_detail_facts_external_links')));
        await tester.pumpAndSettle();

        // Tap genre chip -> GenreWallScope('g-scifi', name: '科幻').
        await tester.tap(find.byKey(const Key('ev_detail_genre_g-scifi')));
        await tester.pump();
        expect(openedWalls, hasLength(1));
        expect(openedWalls.last.$1.scope, isA<GenreWallScope>());
        final gScope = openedWalls.last.$1.scope as GenreWallScope;
        expect(gScope.genreId, 'g-scifi');
        expect(gScope.name, '科幻');
        expect(openedWalls.last.$2, '科幻');

        // Tap studio chip -> StudioWallScope('s-wb', name: 'Warner Bros.').
        await tester.tap(find.byKey(const Key('ev_detail_studio_s-wb')));
        await tester.pump();
        expect(openedWalls, hasLength(2));
        expect(openedWalls.last.$1.scope, isA<StudioWallScope>());
        final sScope = openedWalls.last.$1.scope as StudioWallScope;
        expect(sScope.studioId, 's-wb');
        expect(sScope.name, 'Warner Bros.');
        expect(openedWalls.last.$2, 'Warner Bros.');

        // Tap external links: https & http succeed, javascript: is rejected.
        // v2: plain underlined text links (no icon), with TheMovieDb mapped to TMDB.
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_ext_link_IMDb')),
            matching: find.byType(EvIcon),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_ext_link_TMDB')),
            matching: find.text('TMDB'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('ev_detail_ext_link_IMDb')));
        await tester.tap(find.byKey(const Key('ev_detail_ext_link_TMDB')));
        await tester.tap(find.byKey(const Key('ev_detail_ext_link_BadScheme')));
        await tester.pump();
        expect(openedUrls.map((u) => u.toString()), [
          'https://www.imdb.com/title/tt1160419',
          'http://www.themoviedb.org/movie/438631',
        ]);

        // Without explicit onOpenWall callback, falls back to shell.openWall.
        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: const EvDetailPage(itemId: 'm_meta', enableAnimations: false),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('ev_detail_genre_g-adv')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_detail_genre_g-adv')));
        await tester.pump();
        expect(h.shell.current, isA<EvWallDestination>());
        final dest = h.shell.current as EvWallDestination;
        expect(dest.query.scope, isA<GenreWallScope>());
        expect((dest.query.scope as GenreWallScope).genreId, 'g-adv');
        expect(dest.title, '冒险');

        // Empty genreRefs/studioRefs gracefully fall back to plain text without clickable chips.
        await tester.pumpWidget(
          _wrapDetail(
            h,
            child: const EvDetailPage(itemId: 'm_plain', enableAnimations: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_facts_genres')), findsNothing);
        expect(find.byKey(const Key('ev_detail_facts_studios')), findsNothing);
        expect(find.byKey(const Key('ev_detail_facts_external_links')), findsNothing);
        final factsFinder = find.byKey(const Key('ev_detail_facts'));
        expect(find.descendant(of: factsFinder, matching: find.text('悬疑 · 犯罪')), findsOneWidget);
        expect(find.descendant(of: factsFinder, matching: find.text('独立制片厂')), findsOneWidget);
        expect(evParseExternalHttpUri('ftp://example.com/a'), isNull);
        expect(evParseExternalHttpUri('not a url'), isNull);
      },
    );

    testWidgets(
      'renders multi-column Media Info track cards with file summary, responds to 4/2/1 column breakpoints, updates on version switch, and degrades cleanly without streams in both Cinema and Paper themes',
      (tester) async {
        const v4k = MediaVersion(
          id: 'v4k',
          name: 'UHD Remux',
          resolution: '4K',
          width: 3840,
          height: 2160,
          videoRange: '杜比视界',
          audioLabel: 'TrueHD 7.1',
          sizeBytes: 64424509440,
          bitrateBps: 62000000,
          origin: MediaOrigin.direct115,
          fileName: 'Dune.2021.2160p.Remux.mkv',
          streams: [kVideoStream4k, kAudioStreamAtmos, kSubStreamZh],
        );
        const v1080 = MediaVersion(
          id: 'v1080',
          name: '1080p WebRip',
          resolution: '1080p',
          width: 1920,
          height: 1080,
          audioLabel: 'DTS 5.1',
          sizeBytes: 6442450944,
          bitrateBps: 8500000,
          origin: MediaOrigin.nasLocal,
          fileName: 'Dune.2021.1080p.mp4',
          streams: [kVideoStream1080, kAudioStreamDts],
        );

        final movieCard = _makeCard(
          id: 'm_ver',
          title: '沙丘',
          quality: v4k.toQuality(),
        );
        final noStreamsCard = _makeCard(
          id: 'm_nostreams',
          title: '无轨道降级影片',
          quality: const MediaQuality(
            resolution: '1080p',
            videoRange: 'HDR10',
            audioLabel: '5.1',
            origin: MediaOrigin.nasLocal,
          ),
        );

        final data = _FakeDetailData(
          details: {
            'm_ver': MediaDetail(
              card: movieCard,
              versions: const [v4k, v1080],
              streams: const [kVideoStream4k, kAudioStreamAtmos, kSubStreamZh],
            ),
            'm_nostreams': MediaDetail(
              card: noStreamsCard,
              embeddedSubtitleLanguages: const ['zh', 'en'],
            ),
          },
        );

        // Verify responsive column count helper & layout at 4 / 2 / 1 breakpoints.
        expect(EvDetailMediaInfoSection.columnsForWidth(1296), 4);
        expect(EvDetailMediaInfoSection.columnsForWidth(800), 2);
        expect(EvDetailMediaInfoSection.columnsForWidth(480), 1);

        for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
          tester.view.physicalSize = const Size(1440, 900);
          tester.view.devicePixelRatio = 1.0;

          final h = _createHarness(
            initialPrefs: LocalPreferences(
              theme: mode,
              detailTrailerDelay: null,
              themeMusic: false,
            ),
            data: data,
          );

          await tester.pumpWidget(
            _wrapDetail(
              h,
              child: const EvDetailPage(itemId: 'm_ver', enableAnimations: true),
            ),
          );
          await tester.pumpAndSettle();

          // v2: File summary and tracks live inside About -> 「文件与轨道」, with full track cards collapsed by default behind ev_detail_tracks_toggle.
          expect(find.byKey(const Key('ev_detail_facts')), findsOneWidget);
          expect(find.textContaining('60.0 GB'), findsOneWidget);
          expect(find.byKey(const Key('ev_detail_tracks_toggle')), findsOneWidget);
          expect(find.byKey(const Key('ev_detail_media_card_video_0')), findsNothing);

          // Expand tracks to reveal EvDetailMediaInfoSection with full track cards & filename.
          await tester.ensureVisible(find.byKey(const Key('ev_detail_tracks_toggle')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('ev_detail_tracks_toggle')));
          await tester.pumpAndSettle();

          final summary = find.byKey(const Key('ev_detail_media_summary'));
          expect(summary, findsOneWidget);
          expect(find.text('Dune.2021.2160p.Remux.mkv'), findsOneWidget);
          expect(find.descendant(of: summary, matching: find.text('云盘直连')), findsOneWidget);
          expect(find.descendant(of: summary, matching: find.text('MKV')), findsOneWidget);
          expect(find.descendant(of: summary, matching: find.text('60.0 GB')), findsOneWidget);
          expect(find.descendant(of: summary, matching: find.text('62 Mbps')), findsOneWidget);

          // All 3 track cards (Video, Audio, Subtitle) render on row 0 in 4-column wide layout.
          expect(find.byKey(const Key('ev_detail_media_row_0')), findsOneWidget);
          expect(find.byKey(const Key('ev_detail_media_row_1')), findsNothing);
          expect(find.byKey(const Key('ev_detail_media_card_video_0')), findsOneWidget);
          expect(find.byKey(const Key('ev_detail_media_card_audio_1')), findsOneWidget);
          expect(find.byKey(const Key('ev_detail_media_card_subtitle_2')), findsOneWidget);

          // Check rich field values across video, audio, subtitle cards.
          expect(find.text('4K HEVC Dolby Vision'), findsOneWidget);
          expect(find.text('3840×2160'), findsOneWidget);
          expect(find.text('23.976 fps'), findsWidgets);
          expect(find.text('yuv420p10le'), findsOneWidget);
          expect(find.text('Atmos 7.1'), findsOneWidget);
          expect(find.text('48000 Hz'), findsOneWidget);
          expect(find.text('中英双语'), findsOneWidget);
          expect(find.text('强制'), findsOneWidget);
          expect(find.text('听力障碍'), findsOneWidget);
          expect(find.text('外部'), findsOneWidget);

          // Hover a track card in both themes to verify hover transition renders cleanly.
          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);
          await tester.ensureVisible(find.byKey(const Key('ev_detail_media_card_video_0')));
          await tester.pumpAndSettle();
          await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_detail_media_card_video_0'))));
          await tester.pumpAndSettle();
          await mouse.moveTo(const Offset(5, 5));
          await mouse.removePointer();

          // Switch version to 1080p -> Media Info updates to MP4, 本地片库, 1080p H.264, DTS 5.1, no subtitle card.
          final scroller = tester.widget<SingleChildScrollView>(find.byKey(const Key('ev_detail_scroller'))).controller!;
          scroller.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('ev_detail_version_btn')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('ev_version_row_v1080')));
          await tester.pumpAndSettle();

          expect(find.descendant(of: summary, matching: find.text('本地片库')), findsOneWidget);
          expect(find.descendant(of: summary, matching: find.text('MP4')), findsOneWidget);
          expect(find.text('Dune.2021.1080p.mp4'), findsWidgets);
          expect(find.text('1080p H.264'), findsOneWidget);
          expect(find.text('1920×1080'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byKey(const Key('ev_detail_media_card_audio_1')),
              matching: find.text('DTS 5.1'),
            ),
            findsOneWidget,
          );
          expect(find.byKey(const Key('ev_detail_media_card_subtitle_2')), findsNothing);
          expect(tester.takeException(), isNull);

          // Responsive 4 / 2 / 1 column breakpoints of EvDetailMediaInfoSection directly.
          const fourTracksDetail = MediaDetail(
            card: MediaCard(id: 'm_grid', kind: MediaKind.movie, title: 'Grid Test'),
            streams: [kVideoStream4k, kAudioStreamAtmos, kAudioStreamDts, kSubStreamZh],
          );
          for (final (width, expectedRows) in const [(1280.0, 1), (800.0, 2), (480.0, 4)]) {
            await tester.pumpWidget(
              MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(size: Size(width, 900)),
                  child: EvThemeScope(
                    themeMode: mode,
                    child: Scaffold(
                      body: SingleChildScrollView(
                        child: SizedBox(
                          width: width,
                          child: const EvDetailMediaInfoSection(
                            detail: fourTracksDetail,
                            enableAnimations: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            for (var r = 0; r < expectedRows; r++) {
              expect(find.byKey(Key('ev_detail_media_row_$r')), findsOneWidget);
            }
            expect(find.byKey(Key('ev_detail_media_row_$expectedRows')), findsNothing);
            expect(tester.takeException(), isNull);
          }

          // Fallback when streams are empty: shows About card file info cleanly without track grid or toggle.
          tester.view.physicalSize = const Size(1440, 900);
          await tester.pumpWidget(
            _wrapDetail(
              h,
              size: const Size(1440, 900),
              child: const EvDetailPage(itemId: 'm_nostreams', enableAnimations: false),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('ev_detail_media_grid')), findsNothing);
          expect(find.byKey(const Key('ev_detail_tracks_toggle')), findsNothing);
          expect(find.text('1080p · HDR10'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
          await h.dispose();
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'v2 detail popovers: pre-play subtitle picker (off & movie AI subtitle), episode info ⓘ popover, and season error retry',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. Movie pre-play subtitle picker: select 关闭, then select 生成 AI 中字
        final playedTargets = <PlayTarget>[];
        final hMovie = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
        );
        addTearDown(hMovie.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            hMovie,
            child: EvDetailPage(
              itemId: 'm1',
              enableAnimations: false,
              onPlayTarget: (t, _, _) => playedTargets.add(t),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_detail_sub_btn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('ev_detail_sub_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_sub_popover')), findsOneWidget);
        expect(find.byKey(const Key('ev_detail_sub_ai_action')), findsOneWidget);

        await tester.tap(find.byKey(const Key('ev_detail_sub_opt_off')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_sub_popover')), findsNothing);
        await tester.tap(find.byKey(const Key('ev_detail_play_btn')));
        await tester.pump();
        expect(playedTargets.last.preferredSubtitleOff, isTrue);

        // Movie AI subtitle action launches player with startAiSubtitle: true
        await tester.tap(find.byKey(const Key('ev_detail_sub_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_detail_sub_ai_action')));
        await tester.pumpAndSettle();
        expect(playedTargets.last.startAiSubtitle, isTrue);

        // 2. Series: hover episode card -> click ⓘ -> episode info popover opens; and season error card retries cleanly
        var failSeason2 = true;
        final baseData = _buildFixtureData();
        final flakyData = _FlakySeasonData(
          baseData,
          shouldFailSeason: (sid) => sid == 'sea2' && failSeason2,
        );
        final hSeries = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
          data: flakyData,
        );
        addTearDown(hSeries.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            hSeries,
            child: EvDetailPage(
              itemId: 's1',
              enableAnimations: false,
              onPlayTarget: (t, _, _) => playedTargets.add(t),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Season 2 failed to load -> error card visible with retry button
        expect(find.byKey(const Key('ev_detail_season_error_card')), findsOneWidget);
        failSeason2 = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_season_error_card')), findsNothing);
        expect(find.byKey(const Key('ev_episode_card_s2_e2')), findsOneWidget);

        // Hover episode s2_e2 -> click ⓘ -> episode info popover opens
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(find.byKey(const Key('ev_episode_card_s2_e2'))));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_episode_info_s2_e2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_detail_epinfo_popover')), findsOneWidget);
      },
    );

    testWidgets(
      'v2 facts section: 3 borderless columns (信息/语言/规格) without total heading, deduplicated subtitle languages, SXXEXX badge for series only, external link abbreviations, and 1280x800 3-column fit',
      (tester) async {
        expect(evFormatExternalLinkName('TheMovieDb'), 'TMDB');
        expect(evFormatExternalLinkName('TheTVDB'), 'TVDB');
        expect(evFormatExternalLinkName('IMDb'), 'IMDb');
        expect(evFormatExternalLinkName('Trakt'), 'Trakt');

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const seriesFactsDetail = MediaDetail(
          card: MediaCard(
            id: 's_v2',
            kind: MediaKind.series,
            title: '绝命毒师',
            year: 2008,
            genres: ['剧情', '犯罪', '惊悚'],
            rating: 'TV-MA',
            score: 8.9,
            quality: MediaQuality(
              origin: MediaOrigin.direct115,
              resolution: '1080p',
              videoRange: 'SDR',
              audioLabel: 'TrueHD 5.1',
            ),
          ),
          genreRefs: [
            NamedRef(id: 'g1', name: '剧情'),
            NamedRef(id: 'g2', name: '犯罪'),
            NamedRef(id: 'g3', name: '惊悚'),
          ],
          studios: ['AMC', 'High Bridge Productions'],
          studioRefs: [
            NamedRef(id: 'st1', name: 'AMC'),
            NamedRef(id: 'st2', name: 'High Bridge Productions'),
          ],
          externalLinks: [
            ExternalLink(name: 'IMDb', url: 'https://www.imdb.com/title/tt0903747'),
            ExternalLink(name: 'TheMovieDb', url: 'https://www.themoviedb.org/tv/1396'),
            ExternalLink(name: 'TheTVDB', url: 'https://thetvdb.com/series/breaking-bad'),
            ExternalLink(name: 'Trakt', url: 'https://trakt.tv/shows/breaking-bad'),
          ],
          versions: [
            MediaVersion(
              id: 'v_ep',
              name: '1080p',
              resolution: '1080p',
              width: 1920,
              height: 1080,
              videoRange: 'SDR',
              sizeBytes: 3435973837,
              origin: MediaOrigin.direct115,
              streams: [
                MediaStreamDetail(
                  index: 0,
                  type: MediaStreamType.video,
                  title: '1080p HEVC',
                  codec: 'hevc',
                  width: 1920,
                  height: 1080,
                  frameRate: 23.976,
                ),
                MediaStreamDetail(
                  index: 1,
                  type: MediaStreamType.audio,
                  title: 'TrueHD 5.1',
                  codec: 'truehd',
                  channels: 6,
                  channelLayout: '5.1',
                  language: 'eng',
                  isDefault: true,
                ),
                MediaStreamDetail(
                  index: 2,
                  type: MediaStreamType.subtitle,
                  codec: 'ass',
                  language: 'chs',
                  title: '简体中文 ASS',
                ),
                MediaStreamDetail(
                  index: 3,
                  type: MediaStreamType.subtitle,
                  codec: 'subrip',
                  language: 'chs',
                  title: '简体中文 SRT',
                ),
                MediaStreamDetail(
                  index: 4,
                  type: MediaStreamType.subtitle,
                  codec: 'ass',
                  language: 'zh',
                  title: '中英双语 ASS',
                ),
                MediaStreamDetail(
                  index: 5,
                  type: MediaStreamType.subtitle,
                  codec: 'ass',
                  language: 'cht',
                  title: '繁体中文',
                ),
              ],
            ),
          ],
        );

        for (final mode in const [ThemeMode.cinema, ThemeMode.paper]) {
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(size: Size(1280, 800), devicePixelRatio: 1.0),
                child: EvThemeScope(
                  themeMode: mode,
                  child: SingleChildScrollView(
                    child: EvDetailFactsSection(
                      detail: seriesFactsDetail,
                      activeVersion: seriesFactsDetail.versions.first,
                      sampleEpisodeCode: 'S02E05',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull, reason: 'mode=$mode');
          expect(find.text('关于这部剧'), findsNothing);
          expect(find.text('关于这部电影'), findsNothing);
          expect(find.text('关于这个合集'), findsNothing);
          expect(find.text('信息'), findsOneWidget);
          expect(find.text('语言'), findsOneWidget);
          expect(find.text('规格'), findsOneWidget);
          expect(find.text('S02E05'), findsOneWidget);
          expect(find.text('评分'), findsNothing);
          expect(find.text('分级'), findsNothing);
          expect(find.text('首播'), findsNothing);
          expect(find.text('英语 · TrueHD 5.1'), findsOneWidget);
          expect(find.text('简体中文、中英双语、繁体中文'), findsOneWidget);
          expect(find.text('1080p · HEVC · SDR · 23.976 fps'), findsOneWidget);
          expect(find.text('3.2 GB · 115 直连'), findsOneWidget);
          expect(find.text('IMDb'), findsOneWidget);
          expect(find.text('TMDB'), findsOneWidget);
          expect(find.text('TVDB'), findsOneWidget);
          expect(find.text('Trakt'), findsOneWidget);

          // At 1280x800, all 3 columns sit horizontally side-by-side on the same y.
          final yInfo = tester.getTopLeft(find.text('信息')).dy;
          final yLang = tester.getTopLeft(find.text('语言')).dy;
          final ySpec = tester.getTopLeft(find.text('规格')).dy;
          expect(yLang, closeTo(yInfo, 1.0));
          expect(ySpec, closeTo(yInfo, 1.0));
        }

        // Empty media info omits the 规格 column completely.
        const noSpecDetail = MediaDetail(
          card: MediaCard(
            id: 'col_v2',
            kind: MediaKind.collection,
            title: '三部曲合集',
            genres: ['科幻'],
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1280, 800), devicePixelRatio: 1.0),
              child: EvThemeScope(
                themeMode: ThemeMode.paper,
                child: const SingleChildScrollView(
                  child: EvDetailFactsSection(detail: noSpecDetail),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('信息'), findsOneWidget);
        expect(find.text('语言'), findsNothing);
        expect(find.text('规格'), findsNothing);
      },
    );

    test('evCrewRoleLabel maps Emby crew roles to <=2 Chinese chars and falls back to 其他', () {
      expect(evCrewRoleLabel('Conductor'), '指挥');
      expect(evCrewRoleLabel('Lyricist'), '作词');
      expect(evCrewRoleLabel('Arranger'), '编曲');
      expect(evCrewRoleLabel('Editor'), '剪辑');
      expect(evCrewRoleLabel('Engineer'), '混音');
      expect(evCrewRoleLabel('Mixer'), '混音');
      expect(evCrewRoleLabel('Remixer'), '混音');
      expect(evCrewRoleLabel('GuestStar'), '客串');
      expect(evCrewRoleLabel('Creator'), '主创');
      expect(evCrewRoleLabel('Author'), '原著');
      expect(evCrewRoleLabel('Translator'), '翻译');
      expect(evCrewRoleLabel('Artist'), '艺人');
      expect(evCrewRoleLabel('AlbumArtist'), '艺人');
      expect(evCrewRoleLabel('UnknownRole'), '其他');
      expect(evCrewRoleLabel(''), '其他');
      expect(evCrewRoleLabel('   '), '其他');
    });

    testWidgets(
      'EvDetailFactsSection places 其他 duty last after recognized crew labels',
      (tester) async {
        const detail = MediaDetail(
          card: MediaCard(
            id: 'm_crew_order',
            kind: MediaKind.movie,
            title: '幕后排序测试',
          ),
        );
        const people = [
          PersonCredit(id: 'p_unknown', name: '未知人员', role: 'FoleyArtist'),
          PersonCredit(id: 'p_cond', name: '久石让', role: 'Conductor'),
          PersonCredit(id: 'p_dir', name: '宫崎骏', role: 'Director'),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1280, 800), devicePixelRatio: 1.0),
              child: EvThemeScope(
                themeMode: ThemeMode.paper,
                child: const SingleChildScrollView(
                  child: EvDetailFactsSection(detail: detail, people: people),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('导演'), findsOneWidget);
        expect(find.text('指挥'), findsOneWidget);
        expect(find.text('其他'), findsOneWidget);
        expect(find.text('Conductor'), findsNothing);
        expect(find.text('FoleyArtist'), findsNothing);

        final yDir = tester.getTopLeft(find.text('导演')).dy;
        final yCond = tester.getTopLeft(find.text('指挥')).dy;
        final yOther = tester.getTopLeft(find.text('其他')).dy;
        expect(yDir, lessThan(yCond));
        expect(yCond, lessThan(yOther));
      },
    );

    testWidgets(
      'paper detail hero inactive action buttons use ink icon on white ghost surface',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final h = _createHarness(
          initialPrefs: const LocalPreferences(theme: ThemeMode.paper),
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(
          _wrapDetail(
            h,
            size: const Size(1440, 900),
            child: const EvDetailPage(itemId: 'm1', enableAnimations: false),
          ),
        );
        await tester.pumpAndSettle();

        for (final key in const [Key('ev_detail_favorite_btn'), Key('ev_detail_played_btn')]) {
          final btn = find.byKey(key);
          expect(btn, findsOneWidget);
          final box = tester.widget<AnimatedContainer>(
            find.descendant(of: btn, matching: find.byType(AnimatedContainer)),
          );
          final deco = box.decoration as BoxDecoration;
          expect(deco.color, const Color(0xFFFFFFFF));
          expect(deco.border, Border.all(color: const Color(0xFFD1CFC5), width: 1));
        }
        final playedIcon = tester.widget<EvIcon>(
          find.descendant(of: find.byKey(const Key('ev_detail_played_btn')), matching: find.byType(EvIcon)),
        );
        expect(playedIcon.color, EvTheme.paper.ink);
        expect(playedIcon.color, isNot(Colors.white));
      },
    );

    testWidgets(
      'F1 subtitle off and specific track preference apply to similar and collection card plays',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _buildFixtureData();
        final baseMovie = data.details['m1']!;
        final collMember = _makeCard(id: 'coll_m2', title: '盗梦空间 2');
        final collItem = _makeCard(id: 'coll_item_1', title: '合集成员 A');
        final simItem = _makeCard(id: 'sim_m1', title: '星际穿越');
        data.details['m1'] = MediaDetail(
          card: baseMovie.card,
          playTarget: baseMovie.playTarget,
          streams: const [
            MediaStreamDetail(
              type: MediaStreamType.subtitle,
              index: 3,
              title: '简体中文',
              language: 'chi',
              codec: 'ass',
            ),
            MediaStreamDetail(
              type: MediaStreamType.subtitle,
              index: 4,
              title: 'English',
              language: 'eng',
              codec: 'srt',
            ),
          ],
          collection: CollectionMembership(
            id: 'col_1',
            name: '诺兰系列',
            position: 1,
            total: 2,
            items: [baseMovie.card, collMember],
          ),
          collectionItems: [collItem],
        );
        data.similarByItem['m1'] = [simItem];

        final h = _createHarness(
          initialPrefs: const LocalPreferences(detailTrailerDelay: null, themeMusic: false),
          data: data,
        );
        addTearDown(h.dispose);

        final played = <PlayTarget>[];
        await tester.pumpWidget(
          _wrapDetail(
            h,
            size: const Size(1440, 900),
            child: EvDetailPage(
              itemId: 'm1',
              enableAnimations: false,
              onPlayTarget: (t, _, _) => played.add(t),
            ),
          ),
        );
        await tester.pumpAndSettle();

        void triggerCollectionAndSimilarPlays() {
          final strip = tester.widget<EvDetailCollectionStrip>(find.byType(EvDetailCollectionStrip));
          strip.onPlayItem!(collMember);
          final collCard = tester.widget<EvCard>(
            find.descendant(
              of: find.byKey(const Key('ev_detail_collection_shelf')),
              matching: find.byType(EvCard),
            ).first,
          );
          collCard.onPlay!();
          final simCard = tester.widget<EvCard>(
            find.descendant(
              of: find.byKey(const Key('ev_detail_similar_shelf')),
              matching: find.byType(EvCard),
            ).first,
          );
          simCard.onPlay!();
        }

        // 1. Subtitle off -> collection strip, collection shelf, and similar shelf inherit preferredSubtitleOff = true
        await tester.tap(find.byKey(const Key('ev_detail_sub_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_detail_sub_opt_off')));
        await tester.pumpAndSettle();

        triggerCollectionAndSimilarPlays();
        expect(played.map((t) => t.itemId), ['coll_m2', 'coll_item_1', 'sim_m1']);
        for (final t in played) {
          expect(t.preferredSubtitleOff, isTrue);
          expect(t.preferredSubtitleStreamIndex, isNull);
        }

        // 2. Specific track (stream 4) -> all three inherit preferredSubtitleStreamIndex = 4
        played.clear();
        await tester.tap(find.byKey(const Key('ev_detail_sub_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ev_detail_sub_opt_stream_4')));
        await tester.pumpAndSettle();

        triggerCollectionAndSimilarPlays();
        expect(played.map((t) => t.itemId), ['coll_m2', 'coll_item_1', 'sim_m1']);
        for (final t in played) {
          expect(t.preferredSubtitleOff, isFalse);
          expect(t.preferredSubtitleStreamIndex, 4);
        }
      },
    );

    testWidgets(
      'R5 big-screen movie detail raises hero (play center ~63%, similar title ~73%, posters peeking) without shifting big series or desktop movie',
      (tester) async {
        const bigSize = Size(1920, 1080);
        tester.view.physicalSize = bigSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final movieCard = _makeCard(
          id: 'm_big',
          title: '沙丘 2',
          kind: MediaKind.movie,
          duration: const Duration(minutes: 166),
        );
        final seriesCard = _makeCard(
          id: 's_big',
          title: '绝命毒师',
          kind: MediaKind.series,
          childCount: 5,
        );
        final similar = [
          for (var i = 1; i <= 8; i++) _makeCard(id: 'sim_b_$i', title: '相似电影 $i'),
        ];
        final data = _FakeDetailData(
          details: {
            'm_big': MediaDetail(card: movieCard),
            's_big': MediaDetail(card: seriesCard, episodeCount: 62),
          },
          similarByItem: {'m_big': similar, 's_big': similar},
        );

        // 1. Big-screen movie @ 1920x1080: Play button center ~63%, Similar title center ~73%, posters revealed.
        final bigHarness = _createHarness(
          initialPrefs: const LocalPreferences(
            uiSize: UiSizePreference.big,
            detailTrailerDelay: null,
            themeMusic: false,
          ),
          data: data,
        );
        addTearDown(bigHarness.dispose);

        await tester.pumpWidget(_wrapDetail(
          bigHarness,
          size: bigSize,
          child: const EvDetailPage(itemId: 'm_big', enableAnimations: false),
        ));
        await tester.pumpAndSettle();

        final playRect = tester.getRect(find.byKey(const Key('ev_detail_play_btn')));
        final similarTitleRect = tester.getRect(find.text('相似推荐'));
        final firstSimilarCard = tester.getRect(
          find.descendant(
            of: find.byKey(const Key('ev_detail_similar_shelf')),
            matching: find.byType(EvCard),
          ).first,
        );
        expect(playRect.center.dy / bigSize.height, closeTo(0.633, 0.03));
        expect(similarTitleRect.center.dy / bigSize.height, closeTo(0.73, 0.03));
        expect(firstSimilarCard.top, lessThan(bigSize.height - 150));

        // 2. Big-screen series @ 1920x1080 reserves 12rem: season tabs + one whole episode still.
        await tester.pumpWidget(_wrapDetail(
          bigHarness,
          size: bigSize,
          child: const EvDetailPage(itemId: 's_big', enableAnimations: false),
        ));
        await tester.pumpAndSettle();
        final bigScale = EvScale.fromSize(bigSize, sizeClass: EvSizeClass.big, quietNav: true);
        final bigSeriesHero = tester.getRect(find.byKey(const Key('ev_detail_hero')));
        expect(bigSeriesHero.height, closeTo(bigSize.height - bigScale.rem(12.0), 1.0));

        // 3. Desktop movie @ 1728x945 keeps 10.5rem stripReserve unchanged.
        const deskSize = Size(1728, 945);
        tester.view.physicalSize = deskSize;
        final deskHarness = _createHarness(
          initialPrefs: const LocalPreferences(
            uiSize: UiSizePreference.desk,
            detailTrailerDelay: null,
            themeMusic: false,
          ),
          data: data,
        );
        addTearDown(deskHarness.dispose);
        await tester.pumpWidget(_wrapDetail(
          deskHarness,
          size: deskSize,
          child: const EvDetailPage(itemId: 'm_big', enableAnimations: false),
        ));
        await tester.pumpAndSettle();
        final deskScale = EvScale.fromSize(deskSize, sizeClass: EvSizeClass.desk, quietNav: true);
        final deskMovieHero = tester.getRect(find.byKey(const Key('ev_detail_hero')));
        expect(deskMovieHero.height, closeTo(deskSize.height - deskScale.rem(10.5), 1.0));
      },
    );

    for (final theme in [ThemeMode.cinema, ThemeMode.paper]) {
      testWidgets(
        'big-screen movie keeps every action on one row under the tagline ($theme)',
        (tester) async {
          const bigSize = Size(1920, 1080);
          tester.view.physicalSize = bigSize;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          const quality = MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: 'Atmos');
          final card = _makeCard(
            id: 'm_row',
            title: '戴高乐之战',
            kind: MediaKind.movie,
            year: 2026,
            score: 7.8,
            genres: const ['历史', '剧情', '战争'],
            duration: const Duration(minutes: 159),
            quality: quality,
            withLogo: true,
          );
          final harness = _createHarness(
            initialPrefs: LocalPreferences(
              theme: theme,
              uiSize: UiSizePreference.big,
              detailTrailerDelay: null,
              themeMusic: false,
            ),
            data: _FakeDetailData(details: {
              'm_row': MediaDetail(
                card: card,
                tagline: '你的头脑就是犯罪现场。',
                resume: ResumeCard(
                  card: card,
                  target: const PlayTarget(itemId: 'm_row', startAt: Duration(minutes: 115)),
                  position: const Duration(minutes: 115),
                  duration: const Duration(minutes: 159),
                ),
                versions: const [
                  MediaVersion(id: 'v1', name: '4K', resolution: '4K', videoRange: '杜比视界'),
                  MediaVersion(id: 'v2', name: '1080p', resolution: '1080p'),
                ],
              ),
            }),
          );
          addTearDown(harness.dispose);
          await tester.pumpWidget(_wrapDetail(
            harness,
            size: bigSize,
            child: const EvDetailPage(itemId: 'm_row', enableAnimations: false),
          ));
          await tester.pumpAndSettle();

          Rect at(String key) => tester.getRect(find.byKey(Key(key)));
          final play = at('ev_detail_play_btn');
          for (final key in [
            'ev_detail_restart_btn',
            'ev_detail_version_btn',
            'ev_detail_sub_btn',
            'ev_detail_favorite_btn',
            'ev_detail_played_btn',
            'ev_detail_download_btn',
          ]) {
            expect(at(key).center.dy, closeTo(play.center.dy, 1.0), reason: key);
          }
          expect(play.center.dy / bigSize.height, closeTo(0.633, 0.03));
          final tagline = at('ev_detail_tagline');
          expect(tagline.bottom, lessThan(at('ev_detail_meta').top));
          expect(tagline.top, greaterThan(100));
        },
      );
    }

    testWidgets('big-screen tagline gives way before the play button leaves the tappable area', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final card = MediaCard(
        id: 'm_dense',
        title: '神奇的动物世界：来自亚马逊丛林深处的故事和传说',
        kind: MediaKind.movie,
        overview: '很长的电影简介' * 50,
        year: 2026,
        score: 7.8,
        rating: 'PG-13',
        genres: const ['科幻', '动作', '冒险'],
        duration: const Duration(minutes: 159),
        quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: 'Atmos'),
      );
      final harness = _createHarness(
        initialPrefs: const LocalPreferences(
          theme: ThemeMode.paper,
          uiSize: UiSizePreference.big,
          detailTrailerDelay: null,
          themeMusic: false,
        ),
        data: _FakeDetailData(details: {
          'm_dense': MediaDetail(
            card: card,
            tagline: '一切从这里开始。',
            resume: ResumeCard(
              card: card,
              target: const PlayTarget(itemId: 'm_dense', startAt: Duration(minutes: 115)),
              position: const Duration(minutes: 115),
              duration: const Duration(minutes: 159),
            ),
            collection: CollectionMembership(id: 'c', name: '神奇动物', position: 1, total: 4, items: [card]),
          ),
        }),
      );
      addTearDown(harness.dispose);
      for (final height in [1080.0, 1060.0]) {
        final size = Size(1920, height);
        tester.view.physicalSize = size;
        final played = <PlayTarget>[];
        await tester.pumpWidget(_wrapDetail(
          harness,
          size: size,
          child: EvDetailPage(
            key: ValueKey(height),
            itemId: 'm_dense',
            enableAnimations: false,
            onPlayTarget: (target, _, _) => played.add(target),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('ev_detail_tagline')), findsNothing);
        final center = tester.getCenter(find.byKey(const Key('ev_detail_play_btn')));
        await tester.tapAt(center);
        await tester.pump();
        await tester.tapAt(center + const Offset(0, 20));
        await tester.pump();
        expect(played, hasLength(2), reason: 'height $height');
      }
    });

    for (final theme in [ThemeMode.cinema, ThemeMode.paper]) {
      testWidgets('big-screen series title gives way before the play button leaves the tappable area ($theme)', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final card = MediaCard(
          id: 's_dense',
          title: '神奇的动物世界：来自亚马逊丛林深处的故事和传说与其他',
          kind: MediaKind.series,
          overview: '很长的剧集简介' * 50,
          year: 2026,
          score: 7.8,
          rating: 'TV-MA',
          genres: const ['科幻与奇幻', '动作与冒险', '战争与政治'],
          quality: const MediaQuality(resolution: '4K', videoRange: '杜比视界', audioLabel: 'Atmos'),
        );
        final harness = _createHarness(
          initialPrefs: LocalPreferences(
            theme: theme,
            uiSize: UiSizePreference.big,
            detailTrailerDelay: null,
            themeMusic: false,
          ),
          data: _FakeDetailData(details: {
            's_dense': MediaDetail(
              card: card,
              episodeCount: 128,
              resume: ResumeCard(
                card: card,
                target: const PlayTarget(itemId: 's_dense', startAt: Duration(minutes: 15)),
                position: const Duration(minutes: 15),
                duration: const Duration(minutes: 59),
              ),
            ),
          }),
        );
        addTearDown(harness.dispose);
        for (final size in const [Size(1280, 720), Size(1920, 1080), Size(3840, 2160), Size(2520, 1080)]) {
          tester.view.physicalSize = size;
          final played = <PlayTarget>[];
          await tester.pumpWidget(_wrapDetail(
            harness,
            size: size,
            child: EvDetailPage(
              key: ValueKey(size),
              itemId: 's_dense',
              enableAnimations: false,
              onPlayTarget: (target, _, _) => played.add(target),
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size');
          final play = tester.getRect(find.byKey(const Key('ev_detail_play_btn')));
          await tester.tapAt(play.center);
          await tester.pump();
          await tester.tapAt(Offset(play.center.dx, play.bottom - play.height / 6));
          await tester.pump();
          expect(played, hasLength(2), reason: '$size');
          final title = tester.getRect(find.byKey(const Key('ev_detail_wordmark')));
          expect(title.top, greaterThanOrEqualTo(0), reason: '$size');
          expect(title.height, greaterThan(size.height / 20), reason: '$size');
        }
      });
    }

    testWidgets(
      'R5 addendum 2: next-up badge sits bottom-left above progress bar, subtitle badge stays top-left, cast/collection titles omit counts, and episodes-to-similar spacing matches mockup',
      (tester) async {
        const deskSize = Size(1728, 945);
        tester.view.physicalSize = deskSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final seriesCard = _makeCard(
          id: 's_r5',
          title: '测试剧集',
          kind: MediaKind.series,
          year: 2024,
        );
        const s1 = SeasonSummary(id: 'sea_r5_1', number: 1, name: '第 1 季', total: 3, playedCount: 1);
        const ep1 = EpisodeCard(
          card: MediaCard(id: 'ep_r5_1', title: '开端', kind: MediaKind.episode, duration: Duration(minutes: 48)),
          episodeNumber: 1,
          played: true,
        );
        const ep2 = EpisodeCard(
          card: MediaCard(id: 'ep_r5_2', title: '转折', kind: MediaKind.episode, duration: Duration(minutes: 48)),
          episodeNumber: 2,
          // 30:40 left: the card and the line above the row both round up.
          resumePosition: Duration(minutes: 17, seconds: 20),
        );
        final data = _FakeDetailData(
          details: {
            's_r5': MediaDetail(
              card: seriesCard,
              resume: ResumeCard(
                card: seriesCard,
                episode: ep2.card,
                target: PlayTarget(
                  itemId: ep2.card.id,
                  seriesId: 's_r5',
                  seasonId: 'sea_r5_1',
                  episodeNumber: 2,
                  startAt: const Duration(minutes: 17),
                ),
                position: const Duration(minutes: 17, seconds: 20),
                duration: const Duration(minutes: 48),
              ),
              collectionItems: [
                for (var i = 0; i < 3; i++)
                  _makeCard(id: 'col_$i', title: '合集片 $i', year: 2020 + i),
              ],
            ),
            // Series carry no media specs; the next episode supplies them.
            ep2.card.id: MediaDetail(
              card: _makeCard(
                id: ep2.card.id,
                title: '转折',
                kind: MediaKind.episode,
                quality: const MediaQuality(resolution: '1080p'),
              ),
              // The card leaves plain stereo out; the file names it.
              versions: const [
                MediaVersion(id: 'v_r5', name: '1080p', resolution: '1080p', audioLabel: 'AAC 2.0'),
              ],
            ),
          },
          seasonsBySeries: {'s_r5': const [s1]},
          episodesBySeason: {
            's_r5:sea_r5_1': SeasonEpisodes(season: s1, episodes: [ep1, ep2], playedCount: 1),
          },
          peopleByItem: {
            's_r5': [
              for (var i = 0; i < 4; i++)
                PersonCredit(id: 'p_$i', name: '演员 $i', role: 'Actor'),
            ],
          },
          similarByItem: {
            's_r5': [
              for (var i = 0; i < 6; i++)
                _makeCard(id: 'sim_r5_$i', title: '相似 $i', year: 2023),
            ],
          },
        );
        final subs = _FakeSubtitles(
          availabilityById: {
            'ep_r5_1': const SubtitleAvailability(chinese: ChineseSubtitleState.complete),
            'ep_r5_2': const SubtitleAvailability(chinese: ChineseSubtitleState.complete),
          },
        );
        final h = _createHarness(
          initialPrefs: const LocalPreferences(
            uiSize: UiSizePreference.desk,
            detailTrailerDelay: null,
            themeMusic: false,
          ),
          data: data,
          subtitles: subs,
        );
        addTearDown(h.dispose);

        await tester.pumpWidget(_wrapDetail(
          h,
          size: deskSize,
          child: const EvDetailPage(itemId: 's_r5', enableAnimations: false),
        ));
        await tester.pumpAndSettle();

        // 1. On next-up episode (ep_r5_2): subtitle badge stays top-left, next-up sits bottom-left cleanly above progress bar.
        final ep1Sub = tester.getRect(find.byKey(const Key('ev_episode_sub_badge_ep_r5_1')));
        final ep2Sub = tester.getRect(find.byKey(const Key('ev_episode_sub_badge_ep_r5_2')));
        final ep2Next = tester.getRect(find.byKey(const Key('ev_episode_next_ep_r5_2')));
        final ep2Prog = tester.getRect(find.byKey(const Key('ev_episode_progress_ep_r5_2')));
        expect(ep2Sub.top, closeTo(ep1Sub.top, 1.0));
        expect(ep2Next.top, greaterThan(ep2Sub.bottom));
        expect(ep2Next.bottom, lessThanOrEqualTo(ep2Prog.top - 4.0));

        // 2. Cast shelf and collection shelf titles omit count badges, while season progress remains.
        expect(find.text('演职员'), findsOneWidget);
        expect(find.widgetWithText(EvNeutralSpecBadge, '1080p'), findsOneWidget);
        expect(find.widgetWithText(EvNeutralSpecBadge, 'AAC 2.0'), findsOneWidget);
        expect(find.text('4 位'), findsNothing);
        expect(find.text('合集内容'), findsOneWidget);
        expect(find.text('3 部'), findsNothing);
        expect(find.text('1 / 3'), findsOneWidget);

        // 3. Tightened vertical spacing from episode subtitle center to next shelf title center (~68pt at desk).
        final epSubText = tester.getRect(
          find.descendant(
            of: find.byKey(const Key('ev_episode_card_ep_r5_2')),
            matching: find.text('剩 31 分钟'),
          ),
        );
        final nextShelfTitle = tester.getRect(find.text('合集内容'));
        final centerDelta = nextShelfTitle.center.dy - epSubText.center.dy;
        expect(centerDelta, inInclusiveRange(56.0, 74.0));
      },
    );
  });
}

class _FlakySeasonData extends _FakeDetailData {
  _FlakySeasonData(
    _FakeDetailData base, {
    required this.shouldFailSeason,
  }) : super(
         details: base.details,
         seasonsBySeries: base.seasonsBySeries,
         episodesBySeason: base.episodesBySeason,
         peopleByItem: base.peopleByItem,
         similarByItem: base.similarByItem,
         themeByItem: base.themeByItem,
         safeStillsBySeries: base.safeStillsBySeries,
         qualityByItem: base.qualityByItem,
       );

  final bool Function(String seasonId) shouldFailSeason;

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    if (shouldFailSeason(seasonId)) {
      throw const EmbyViewFailure('连接服务器超时');
    }
    return super.episodes(seriesId, seasonId);
  }
}

Matcher _containsRect(Rect inner) => predicate<Rect>(
  (outer) =>
      inner.left >= outer.left - 0.5 &&
      inner.top >= outer.top - 0.5 &&
      inner.right <= outer.right + 0.5 &&
      inner.bottom <= outer.bottom + 0.5,
  'contains $inner',
);
