import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/logic/detail/detail_logic.dart';

MediaCard _card(
  String id, {
  MediaKind kind = MediaKind.movie,
  bool flag = false,
}) => MediaCard(id: id, kind: kind, title: id, played: flag, favorite: flag);

const _seasons = [
  SeasonSummary(id: 's1', number: 1, name: 'S1', total: 1),
  SeasonSummary(id: 's2', number: 2, name: 'S2', total: 1),
  SeasonSummary(id: 's3', number: 3, name: 'S3', total: 1),
];
SeasonEpisodes _episodes(String id, {bool played = false}) => SeasonEpisodes(
  season: _seasons.firstWhere((s) => s.id == id),
  episodes: [
    EpisodeCard(
      card: _card('e${id.substring(1)}', kind: MediaKind.episode),
      episodeNumber: 1,
      bitrateBps: 8000000,
      played: played,
      resumePosition: played ? null : const Duration(minutes: 4),
    ),
  ],
  playedCount: played ? 1 : 0,
);

class _Artwork implements ArtworkRef {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Data implements EmbyViewData {
  MediaDetail root = MediaDetail(card: _card('root', kind: MediaKind.series));
  List<SeasonSummary> seasonList = _seasons;
  final detailCalls = <String>[];
  final episodeCalls = <String>[];
  int seasonCalls = 0, stillCalls = 0;
  final flags = <(String, bool)>[];
  final favoriteCalls = <bool>[];
  final remembered = <MediaVersion>[];
  bool failFlags = false;
  bool allPlayed = false;
  bool firstPlayed = false;
  int? aggregatePlayedCount;
  Future<MediaDetail> Function()? rootRequest;
  final pending = <String, Completer<SeasonEpisodes>>{};
  @override
  Future<MediaDetail> detail(String id) async {
    detailCalls.add(id);
    return id == 'root'
        ? (rootRequest == null ? root : await rootRequest!())
        : MediaDetail(card: _card(id, kind: MediaKind.episode));
  }

  @override
  Future<List<SeasonSummary>> seasons(String id) async {
    seasonCalls++;
    return seasonList;
  }

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String id) async {
    episodeCalls.add(id);
    if (pending.containsKey(id)) return pending[id]!.future;
    final result = _episodes(id, played: allPlayed || (id == 's1' && firstPlayed));
    return aggregatePlayedCount == null ? result : SeasonEpisodes(
      season: result.season, episodes: result.episodes, playedCount: aggregatePlayedCount!,
    );
  }

  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String id) async {
    stillCalls++;
    return [SafeEpisodeStill(image: _Artwork(), episodeNumber: stillCalls)];
  }

  @override
  Future<List<PersonCredit>> people(String id) async => const [
    PersonCredit(id: 'person', name: 'Person', role: 'Actor'),
  ];
  @override
  Future<List<MediaCard>> similar(String id, {int limit = 16}) async => [
    _card('similar'),
  ];
  @override
  Future<ThemeMedia> themeMedia(String id) async => const ThemeMedia();
  @override
  Future<MediaQuality?> quality(String id) async =>
      const MediaQuality(resolution: '1080P');
  @override
  Future<void> setFavorite(String id, bool favorite) async {
    favoriteCalls.add(favorite);
    if (failFlags) throw const EmbyViewFailure('离线');
  }

  @override
  Future<void> setPlayed(String id, bool played) async {
    flags.add((id, played));
    if (failFlags) throw StateError('offline');
    if (id == 'root') allPlayed = played;
  }

  @override
  Future<void> rememberMediaVersion(String id, MediaVersion version) async {
    remembered.add(version);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Events implements PlaybackEvents {
  final controller = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => controller.stream;
  void emit(PlayTarget target) => controller.add(PlaybackEnded([target]));
  final watched = StreamController<WatchedChanged>.broadcast(sync: true);
  final reported = <List<String>>[];
  @override
  Stream<WatchedChanged> get watchedChanged => watched.stream;
  @override
  void reportWatchedChanged(WatchedChanged event) {
    reported.add(event.itemIds);
    watched.add(event);
  }
}

class _Prefs implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Playback implements EmbyViewPlayback {
  final prepares = <(String, String?)>[];
  @override
  Future<void> prepare(String id, {String? mediaSourceId}) async {
    prepares.add((id, mediaSourceId));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Subtitles implements EmbyViewSubtitles {
  final calls = <String>[];
  @override
  Future<SubtitleAvailability> availability(String id) async {
    calls.add(id);
    return const SubtitleAvailability(nasTrackCount: 1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Data data;
  late _Events events;
  late _Playback playback;
  late _Subtitles subtitles;
  late DetailLogic logic;
  bool disposed = false;
  setUp(() {
    data = _Data();
    events = _Events();
    playback = _Playback();
    subtitles = _Subtitles();
    disposed = false;
    logic = DetailLogic(
      itemId: 'root',
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: data,
        playbackEvents: events,
        playback: playback,
        subtitles: subtitles,
      ),
    );
  });
  tearDown(() async {
    if (!disposed) logic.dispose();
    await events.controller.close();
  });

  test(
    'grouped NextUp selects its season number when the season Id is aliased',
    () async {
      const episode = MediaCard(
        id: 'e2',
        kind: MediaKind.episode,
        title: '第二季首集',
        seasonId: 'alias-s2',
        seasonNumber: 2,
        episodeNumber: 1,
      );
      data.root = MediaDetail(
        card: _card('root', kind: MediaKind.series),
        resume: const ResumeCard(
          card: episode,
          target: PlayTarget(itemId: 'e2', seasonId: 'alias-s2'),
          position: Duration(minutes: 4),
        ),
      );
      await logic.load();
      expect(logic.state.currentSeason!.id, 's2');
      expect(logic.nextUpEpisode!.card.id, 'e2');
      expect(logic.resumeLine, 'S2 E1');
      expect(logic.hasResumeProgress, isTrue);
      expect(logic.seasonProgress(_seasons[1]).progressLabel, '0 / 1');
    },
  );

  test('loaded seasons preserve the facade aggregate when episode flags are unavailable', () async {
    data.aggregatePlayedCount = 1;
    await logic.load();
    expect(logic.state.currentEpisodes!.playedCount, 1);
    expect(logic.seasonProgress(logic.state.currentSeason!).allWatched, isTrue);
  });

  test(
    'C2.1 series played refreshes seasons, current episodes and safe stills',
    () async {
      await logic.load();
      await logic.selectSeason(1);
      final before = logic.state;
      final action = logic.togglePlayed();
      expect(logic.state.played, isTrue);
      expect(logic.state.savingPlayed, isTrue);
      await action;
      expect(data.flags, [('root', true)]);
      expect(data.seasonCalls, 2);
      expect(data.stillCalls, 2);
      expect(before.safeStills.single.episodeNumber, 1);
      expect(logic.state.safeStills.single.episodeNumber, 2);
      expect(logic.state.currentSeason!.id, 's2');
      expect(logic.state.currentEpisodes!.playedCount, 1);
      expect(logic.state.episodesBySeason.keys, ['s2']);
      expect(logic.state.savingPlayed, isFalse);
      expect(before.played, isFalse);
      expect(before.currentEpisodes!.playedCount, 0);
    },
  );

  test(
    'C2.2 related playback refreshes root flags and all cached seasons',
    () async {
      await logic.load();
      await logic.selectSeason(1);
      data.root = MediaDetail(
        card: _card('root', kind: MediaKind.series, flag: true),
      );
      data.allPlayed = true;
      data.seasonList = [_seasons[1], _seasons[0], _seasons[2]];
      final calls = data.detailCalls.length;
      events.emit(const PlayTarget(itemId: 'unrelated'));
      await _settle();
      expect(data.detailCalls.length, calls);
      events.emit(const PlayTarget(itemId: 'e2', seriesId: 'root'));
      await _settle();
      expect(data.detailCalls.length, calls + 1);
      expect(logic.state.favorite, isTrue);
      expect(logic.state.played, isTrue);
      expect(logic.state.detail, same(data.root));
      expect(logic.state.currentSeason!.id, 's2');
      expect(logic.state.episodesBySeason.values.map((s) => s.playedCount), [
        1,
        1,
      ]);
      expect(data.episodeCalls, ['s1', 's2', 's2', 's1']);
    },
  );

  test(
    'C2.2 playback of a collection member refreshes collection detail',
    () async {
      data.root = MediaDetail(
        card: _card('root', kind: MediaKind.collection),
        collectionItems: [_card('member')],
      );
      await logic.load();
      data.root = MediaDetail(
        card: _card('root', kind: MediaKind.collection, flag: true),
      );
      events.emit(const PlayTarget(itemId: 'member'));
      await _settle();
      expect(data.detailCalls, ['root', 'root']);
      expect(logic.state.favorite, isTrue);
    },
  );

  testWidgets(
    'C2.3 optimistic flag failure rolls back and clears after 5 seconds',
    (tester) async {
      await logic.load();
      data.failFlags = true;
      final favorite = logic.toggleFavorite();
      expect(logic.state.favorite, isTrue);
      await favorite;
      expect(logic.state.favorite, isFalse);
      expect(logic.state.savingFavorite, isFalse);
      expect(logic.state.actionError, '收藏失败：离线');
      await tester.pump(const Duration(seconds: 4));
      expect(logic.state.actionError, isNotNull);
      await tester.pump(const Duration(seconds: 1));
      expect(logic.state.actionError, isNull);
      final played = logic.togglePlayed();
      expect(logic.state.played, isTrue);
      await played;
      expect(logic.state.played, isFalse);
      expect(logic.state.savingPlayed, isFalse);
      expect(logic.state.actionError, '标为已看失败：请稍后重试');
      await tester.pump(const Duration(seconds: 5));
      expect(logic.state.actionError, isNull);
    },
  );

  test('the sample episode follows Play once an episode is finished', () async {
    data.root = MediaDetail(
      card: _card('root', kind: MediaKind.series),
      playTarget: const PlayTarget(itemId: 'e1', seasonId: 's1'),
    );
    await logic.load();
    await _settle();
    expect(logic.state.sampleEpisodeDetail!.card.id, 'e1');
    data.root = MediaDetail(
      card: _card('root', kind: MediaKind.series),
      playTarget: const PlayTarget(itemId: 'e2', seasonId: 's2'),
    );
    events.emit(const PlayTarget(itemId: 'e1', seriesId: 'root'));
    await _settle();
    expect(logic.primaryTarget().itemId, 'e2');
    expect(logic.state.sampleEpisodeDetail!.card.id, 'e2');
  });

  test('C2.4 resume season wins, prior seasons cached, sample and availability loaded', () async {
    data.root = MediaDetail(
      card: _card('root', kind: MediaKind.series),
      playTarget: const PlayTarget(itemId: 'e2', seasonId: 's2'),
    );
    await logic.load();
    await _settle();
    expect(logic.state.currentSeason!.id, 's2');
    expect(logic.nextUpEpisode!.card.id, 'e2');
    expect(logic.state.sampleEpisodeDetail!.card.id, 'e2');
    expect(logic.state.itemAvailability!.nasTrackCount, 1);
    expect(logic.state.episodeAvailability['e2']!.nasTrackCount, 1);
    await logic.selectSeason(0);
    expect(data.episodeCalls, ['s2', 's1']);
    expect(logic.state.currentSeason!.id, 's1');
    expect(logic.state.people.single.id, 'person');
    expect(logic.state.similar.single.id, 'similar');
  });

  test(
    'C2.4 first unfinished season and cache reused; retry handles failure',
    () async {
      data.firstPlayed = true;
      await logic.load();
      expect(logic.state.currentSeason!.id, 's2');
      await logic.selectSeason(0);
      expect(data.episodeCalls, ['s1', 's2']);
      final pending = data.pending['s3'] = Completer<SeasonEpisodes>();
      final selection = logic.selectSeason(2);
      pending.completeError(const EmbyViewFailure('季加载失败'));
      await selection;
      expect(logic.state.seasonErrors['s3'], '季加载失败');
      data.pending.remove('s3');
      await logic.retrySeason();
      expect(logic.state.currentEpisodes!.season.id, 's3');
      expect(logic.state.seasonErrors, isEmpty);
    },
  );

  test(
    'C2.5 outdated load result and notification after dispose discarded',
    () async {
      final first = Completer<MediaDetail>(), second = Completer<MediaDetail>();
      data.rootRequest = () => first.future;
      final old = logic.load();
      data.rootRequest = () => second.future;
      final current = logic.load();
      second.complete(MediaDetail(card: _card('new')));
      await current;
      first.complete(MediaDetail(card: _card('old')));
      await old;
      expect(logic.state.detail!.card.id, 'new');
      final third = Completer<MediaDetail>();
      data.rootRequest = () => third.future;
      final pending = logic.load();
      final before = logic.state;
      logic.dispose();
      disposed = true;
      third.complete(data.root);
      await pending;
      events.emit(const PlayTarget(itemId: 'root'));
      await _settle();
      expect(logic.state, same(before));
    },
  );

  test(
    'C2.5 old season cannot update current loading, data or error',
    () async {
      await logic.load();
      final a = data.pending['s2'] = Completer<SeasonEpisodes>();
      final b = data.pending['s3'] = Completer<SeasonEpisodes>();
      final old = logic.selectSeason(1);
      final current = logic.selectSeason(2);
      a.complete(_episodes('s2'));
      await old;
      expect(logic.state.currentSeason!.id, 's3');
      expect(logic.state.loadingEpisodes, isTrue);
      expect(logic.state.episodesBySeason.containsKey('s2'), isFalse);
      b.complete(_episodes('s3'));
      await current;
      expect(logic.state.currentEpisodes!.season.id, 's3');
      expect(logic.state.loadingEpisodes, isFalse);
      expect(
        () => logic.state.episodesBySeason.clear(),
        throwsUnsupportedError,
      );
      expect(
        () => logic.state.currentEpisodes!.episodes.clear(),
        throwsUnsupportedError,
      );
    },
  );

  test(
    'C2.6 target carries movie resume, remembered version, queue and subtitles',
    () async {
      const low = MediaVersion(id: 'low', name: 'Low', resolution: '1080P');
      const high = MediaVersion(id: 'high', name: 'High', resolution: '4K');
      const position = Duration(minutes: 9);
      data.root = MediaDetail(
        card: _card('root'),
        versions: [low, high],
        rememberedVersionId: low.id,
        resume: ResumeCard(
          card: _card('root'),
          target: const PlayTarget(
            itemId: 'root',
            queueItemIds: ['root', 'next'],
          ),
          position: position,
        ),
      );
      await logic.load();
      expect(logic.primaryTarget().mediaSourceId, 'low');
      expect(logic.primaryTarget().startAt, position);
      logic.selectVersion(high);
      logic.selectSubtitle(
        const DetailSubtitleSelection.track(streamIndex: 3, chipLabel: '中文'),
      );
      expect(data.remembered, [high]);
      expect(playback.prepares, [('root', 'low'), ('root', 'high')]);
      final target = logic.primaryTarget();
      expect(target.mediaSourceId, 'high');
      expect(target.queueItemIds, ['root', 'next']);
      expect(target.startAt, position);
      expect(target.preferredSubtitleStreamIndex, 3);

      // The player switches back to the low version while the page remains mounted.
      events.emit(target);
      await _settle();
      expect(logic.primaryTarget().mediaSourceId, low.id);
      expect(logic.state.quality?.resolution, low.resolution);
      expect(logic.primaryTarget().preferredSubtitleStreamIndex, 3);
    },
  );

  test(
    'C2.6 positive resume fills missing startAt without an active version',
    () async {
      const position = Duration(minutes: 9);
      data.root = MediaDetail(
        card: _card('root'),
        resume: ResumeCard(
          card: _card('root'),
          target: const PlayTarget(itemId: 'root'),
          position: position,
        ),
      );
      await logic.load();
      expect(logic.activeVersion, isNull);
      expect(logic.primaryTarget().startAt, position);
    },
  );

  test('C2.6 zero resume does not fill missing startAt', () async {
    data.root = MediaDetail(
      card: _card('root'),
      resume: ResumeCard(
        card: _card('root'),
        target: const PlayTarget(itemId: 'root'),
        position: Duration.zero,
      ),
    );
    await logic.load();
    expect(logic.activeVersion, isNull);
    expect(logic.primaryTarget().startAt, isNull);
  });

  test('C2.5 newer playback refresh wins and stale episode reads cannot undo a saved flag', () async {
    await logic.load();
    final oldDetail = Completer<MediaDetail>();
    data.rootRequest = () => oldDetail.future;
    events.emit(const PlayTarget(itemId: 'root'));
    data.rootRequest = null;
    data.root = MediaDetail(
      card: _card('root', kind: MediaKind.series, flag: true),
    );
    final pending = data.pending['s1'] = Completer<SeasonEpisodes>();
    events.emit(const PlayTarget(itemId: 'root'));
    await _settle();
    await logic.toggleEpisodePlayed(
      logic.state.currentEpisodes!.episodes.single,
    );
    pending.complete(_episodes('s1'));
    await _settle();
    oldDetail.complete(
      MediaDetail(card: _card('root', kind: MediaKind.series)),
    );
    await _settle();
    expect(logic.state.favorite, isTrue);
    expect(logic.state.currentEpisodes!.playedCount, 1);
    expect(logic.state.currentEpisodes!.episodes.single.played, isTrue);
  });

  test('marking watched reports the change for home; favorites and failures do not', () async {
    await logic.load();
    final ep = logic.nextUpEpisode!;
    await logic.toggleFavorite();
    expect(events.reported, isEmpty);
    await logic.togglePlayed();
    expect(events.reported, [
      ['root'],
    ]);
    await logic.toggleEpisodePlayed(ep);
    expect(events.reported, [
      ['root'],
      ['e1'],
    ]);
    data.failFlags = true;
    await logic.togglePlayed();
    await logic.toggleEpisodePlayed(ep);
    expect(events.reported, hasLength(2));
  });

  test('C2.6 episode target uses per-episode preference and resume; episode played updates cache', () async {
    await logic.load();
    final ep = logic.nextUpEpisode!;
    logic.selectSubtitle(const DetailSubtitleSelection.off());
    logic.selectSubtitle(
      const DetailSubtitleSelection.track(streamIndex: 5, chipLabel: 'English'),
      episodeId: ep.card.id,
    );
    final target = logic.episodeTarget(ep);
    expect(target.itemId, 'e1');
    expect(target.seriesId, 'root');
    expect(target.seasonId, 's1');
    expect(target.episodeNumber, 1);
    expect(target.startAt, const Duration(minutes: 4));
    expect(target.preferredSubtitleStreamIndex, 5);
    expect(target.preferredSubtitleOff, isFalse);
    expect(logic.primaryTarget().preferredSubtitleStreamIndex, 5);
    final action = logic.toggleEpisodePlayed(ep);
    expect(logic.state.episodeSavingIds, {'e1'});
    await action;
    expect(logic.state.currentEpisodes!.playedCount, 1);
    expect(logic.state.currentEpisodes!.episodes.single.resumePosition, isNull);
    expect(logic.state.currentEpisodes!.episodes.single.bitrateBps, 8000000);
    expect(logic.state.episodeSavingIds, isEmpty);
    await logic.loadEpisodeDetail('e1');
    expect(logic.state.episodeDetails['e1']!.card.id, 'e1');
    final calls = subtitles.calls.length;
    await logic.loadEpisodeAvailability('e1');
    expect(subtitles.calls.length, calls);
    await logic.loadEpisodeAvailability('e1', force: true);
    expect(subtitles.calls.length, calls + 1);
  });

  test('optional switches skip safe stills and per-episode subtitle availability queries', () async {
    logic.dispose();
    disposed = true;
    final tvLogic = DetailLogic(
      itemId: 'root',
      fetchSafeStills: false,
      fetchEpisodeAvailability: false,
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: data,
        playbackEvents: events,
        playback: playback,
        subtitles: subtitles,
      ),
    );
    addTearDown(tvLogic.dispose);

    await tvLogic.load();
    await tvLogic.selectSeason(1);
    await tvLogic.togglePlayed();
    events.emit(const PlayTarget(itemId: 'root'));
    await _settle();
    await tvLogic.loadEpisodeAvailability('e1', force: true);

    expect(data.stillCalls, 0);
    expect(tvLogic.state.safeStills, isEmpty);
    expect(subtitles.calls.where((id) => id != 'root'), isEmpty);
    expect(tvLogic.state.episodeAvailability, isEmpty);
  });

  test('single version keeps its file audio label in the header quality', () async {
    data.root = MediaDetail(
      card: _card('root'),
      versions: const [
        MediaVersion(
          id: 'only',
          name: 'Only',
          resolution: '4K',
          audioLabel: 'DTS 5.1',
        ),
      ],
    );
    await logic.load();
    expect(logic.activeVersion, isNull);
    expect(logic.state.quality?.audioLabel, 'DTS 5.1');
    expect(logic.state.quality?.resolution, '4K');
  });
}
