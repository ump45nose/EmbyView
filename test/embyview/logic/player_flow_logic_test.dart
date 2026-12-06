import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';

const _intro = TimeRange(
  start: Duration(seconds: 10),
  end: Duration(seconds: 30),
);
const _ep = MediaCard(
  id: 'e1',
  title: 'One',
  kind: MediaKind.episode,
  seriesId: 'series',
  seasonId: 's2',
  seasonNumber: 2,
);
const _next = MediaCard(
  id: 'e2',
  title: 'Two',
  kind: MediaKind.episode,
  seriesId: 'series',
  seasonId: 's2',
);
const _prev = MediaCard(id: 'e0', title: 'Zero', kind: MediaKind.episode);
const _seasons = [
  SeasonSummary(id: 's1', name: 'One', number: 1, total: 1),
  SeasonSummary(id: 's2', name: 'Two', number: 2, total: 1),
];
const _person = PersonCredit(id: 'p', name: 'Person', role: 'Actor');
const _version = MediaVersion(id: 'hd', name: 'HD', resolution: '1080P');
const _version4k = MediaVersion(id: '4k', name: '4K', resolution: '4K');

PlaybackSnapshot snap({
  int generation = 1,
  MediaCard card = _ep,
  PlaybackPhase phase = PlaybackPhase.playing,
  int seconds = 0,
  CreditsPromptState credits = CreditsPromptState.hidden,
  MediaCard? next = _next,
  List<ChapterMark> chapters = const [],
  TimeRange? introRange = _intro,
}) => PlaybackSnapshot(
  generation: generation,
  target: PlayTarget(itemId: card.id),
  item: card,
  phase: phase,
  position: Duration(seconds: seconds),
  introRange: introRange,
  creditsPrompt: credits,
  nextEpisode: next,
  previousEpisode: _prev,
  chapters: chapters,
);

class _Session extends Fake implements PlaybackSession, PlaybackQueueControl {
  final stream = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  @override
  PlaybackSnapshot snapshot = snap();
  @override
  Stream<PlaybackSnapshot> get changes => stream.stream;
  void push(PlaybackSnapshot value) {
    snapshot = value;
    stream.add(value);
  }

  int skips = 0, nexts = 0, dismisses = 0, previous = 0;
  bool? finished;
  bool queueAccepts = false, failNext = false;
  final selected = <String>[];
  final seeks = <Duration>[];
  @override
  Future<void> skipIntro() async {
    skips++;
  }

  @override
  Future<void> playNext({bool finishCurrent = false}) async {
    nexts++;
    finished = finishCurrent;
    if (failNext) throw const EmbyViewFailure('离线');
  }

  @override
  Future<void> dismissCreditsPrompt() async {
    dismisses++;
  }

  @override
  Future<void> playPrevious() async {
    previous++;
  }

  @override
  Future<bool> playEpisode(String itemId) async {
    selected.add(itemId);
    return queueAccepts;
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }
}

SeasonEpisodes _episodes(String id) => SeasonEpisodes(
  season: _seasons.firstWhere((s) => s.id == id),
  episodes: [
    EpisodeCard(
      card: MediaCard(id: 'ep-$id', title: id, kind: MediaKind.episode),
      episodeNumber: 1,
      resumePosition: const Duration(minutes: 2),
    ),
  ],
  playedCount: 0,
);

class _Data extends Fake implements EmbyViewData {
  final peopleCalls = <String>[];
  final detailCalls = <String>[];
  final episodeCalls = <String>[];
  final remembered = <(String, String)>[];
  final pendingEpisodes = <String, Completer<SeasonEpisodes>>{};
  Completer<List<PersonCredit>>? pendingPeople;
  Completer<PersonDetail>? pendingPerson;
  bool failRemember = false;
  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    return MediaDetail(
      card: itemId == _ep.id ? _ep : _next,
      versions: const [_version, _version4k],
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async => _seasons;
  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    episodeCalls.add(seasonId);
    return pendingEpisodes[seasonId]?.future ?? _episodes(seasonId);
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    peopleCalls.add(itemId);
    if (pendingPeople != null) return pendingPeople!.future;
    return itemId == 'series' ? [_person] : [];
  }

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async => pendingPerson?.future ?? PersonDetail(id: personId, name: name!);
  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion version) async {
    if (failRemember) throw StateError('offline');
    remembered.add((itemId, version.id));
  }
}

class _Prefs extends Fake implements EmbyViewPreferences {
  @override
  LocalPreferences get current => const LocalPreferences();
}

class _Accounts extends Fake implements EmbyViewAccounts {}

class _Events implements PlaybackEvents {
  final stream = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => stream.stream;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Session session;
  late _Data data;
  late _Events events;
  late PlayerFlowLogic logic;
  setUp(() {
    session = _Session();
    data = _Data();
    events = _Events();
    logic = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: data,
        playbackEvents: events,
      ),
      session: session,
    );
  });
  tearDown(() async {
    logic.dispose();
    await session.stream.close();
    await events.stream.close();
  });

  test(
    'C4.5b.1 intro boundaries, phase, overlay suppression, manual skip',
    () async {
      session.push(snap(seconds: 9));
      expect(logic.state.canSkipIntro, false);
      session.push(snap(seconds: 10));
      expect(logic.state.showSkipIntro(openingDone: true), true);
      expect(logic.state.showSkipIntro(openingDone: false), false);
      expect(
        logic.state.showSkipIntro(openingDone: true, blocked: true),
        false,
      );
      await logic.skipIntro();
      expect(session.skips, 1);
      session.push(snap(seconds: 29, phase: PlaybackPhase.paused));
      expect(logic.state.canSkipIntro, true);
      session.push(snap(seconds: 30));
      expect(logic.state.canSkipIntro, false);
      session.push(snap(seconds: 10, phase: PlaybackPhase.opening));
      expect(logic.state.canSkipIntro, false);
      await logic.skipIntro();
      expect(session.skips, 1);
      session.push(snap(seconds: 10, phase: PlaybackPhase.buffering));
      expect(logic.state.showSkipIntro(openingDone: true), true);
      session.push(snap(seconds: 10, credits: CreditsPromptState.countingDown));
      expect(logic.state.showSkipIntro(openingDone: true), false);
      await logic.skipIntro();
      expect(session.skips, 1);
      session.push(snap(seconds: 30));
      expect(logic.state.showSkipIntro(openingDone: true), false);
    },
  );

  test('C4.5b.1 dismiss TV intro prompt without seeking; reset per item or generation', () async {
    session.push(snap(seconds: 10));
    final before = logic.state;
    expect(before.showSkipIntro(openingDone: true), true);
    logic.dismissIntroPrompt();
    expect(logic.state.introPromptDismissed, true);
    expect(logic.state.dismissedIntroStart, _intro.start);
    expect(logic.state.showSkipIntro(openingDone: true), false);
    expect(before.introPromptDismissed, false);
    await logic.skipIntro();
    expect(session.skips, 0);
    expect(session.seeks, isEmpty);

    // Leaving and seeking back into the same intro must not re-open it.
    session.push(snap(seconds: 30));
    session.push(snap(seconds: 10));
    expect(logic.state.showSkipIntro(openingDone: true), false);

    // A different start matches TV's dismissal semantics.
    session.push(
      snap(
        seconds: 11,
        introRange: const TimeRange(
          start: Duration(seconds: 11),
          end: Duration(seconds: 30),
        ),
      ),
    );
    expect(logic.state.showSkipIntro(openingDone: true), true);

    // Item change alone resets, even if the new intro has identical times.
    session.push(snap(seconds: 10, card: _next));
    expect(logic.state.dismissedIntroStart, null);
    expect(logic.state.showSkipIntro(openingDone: true), true);
    logic.dismissIntroPrompt();
    expect(logic.state.introPromptDismissed, true);

    // Generation change alone also resets.
    session.push(snap(seconds: 10, card: _next, generation: 2));
    expect(logic.state.dismissedIntroStart, null);
    expect(logic.state.showSkipIntro(openingDone: true), true);
    await logic.skipIntro();
    expect(session.skips, 1);
  });

  test(
    'C4.5b.2 Mac countdown grace, one-shot, stale runs, cancel and queue',
    () async {
      session.push(snap(credits: CreditsPromptState.countingDown));
      final run = logic.state.creditsRun;
      expect(logic.state.creditsActive, true);
      await logic.creditsElapsed(run, const Duration(seconds: 5));
      expect(session.nexts, 0);
      await logic.creditsElapsed(run, const Duration(milliseconds: 5500));
      await logic.creditsElapsed(run, const Duration(seconds: 6));
      expect(session.nexts, 1);
      expect(session.finished, true);
      session.push(
        snap(generation: 2, credits: CreditsPromptState.countingDown),
      );
      final run2 = logic.state.creditsRun;
      await logic.creditsElapsed(run, const Duration(seconds: 6));
      expect(session.nexts, 1);
      await logic.dismissCreditsPrompt(creditsRun: run2);
      await logic.creditsElapsed(run2, const Duration(seconds: 6));
      expect(session.dismisses, 1);
      expect(session.nexts, 1);
      session.push(snap(generation: 2, credits: CreditsPromptState.dismissed));
      expect(logic.state.creditsActive, false);
      await logic.playPrevious();
      expect(session.previous, 1);
      session.failNext = true;
      session.push(
        snap(generation: 2, credits: CreditsPromptState.countingDown),
      );
      await logic.playNext(creditsRun: logic.state.creditsRun);
      expect(logic.state.actionError, '离线');
      expect(logic.state.creditsHandled, false);
    },
  );

  test('C4.5b.3 resume is item-scoped; restart preserves all target hints', () {
    final base = PlayTarget(
      itemId: _ep.id,
      mediaSourceId: 'source',
      preferredSubtitleStreamIndex: 4,
      queueItemIds: ['e1', 'e2'],
      seriesId: 'series',
      seasonId: 's2',
      startAiSubtitle: true,
    );
    final resume = ResumeCard(
      card: _ep,
      target: base,
      position: const Duration(minutes: 3),
      duration: null,
    );
    expect(
      PlayerFlowLogic.resumeTarget(base, resume: resume).startAt,
      resume.position,
    );
    expect(
      PlayerFlowLogic.resumeTarget(
        const PlayTarget(itemId: 'other'),
        resume: resume,
      ).startAt,
      null,
    );
    final restart = PlayerFlowLogic.resumeTarget(
      base,
      resume: resume,
      fromBeginning: true,
    );
    expect(restart.startAt, Duration.zero);
    expect(restart.mediaSourceId, 'source');
    expect(restart.preferredSubtitleStreamIndex, 4);
    expect(restart.queueItemIds, base.queueItemIds);
    expect(restart.startAiSubtitle, true);
    expect(
      PlayerFlowLogic.resumeTarget(restart, resume: resume).startAt,
      Duration.zero,
    );
  });

  test(
    'C4.5b.3 queue first, off-queue resume and explicit restart target',
    () async {
      const ep = EpisodeCard(
        card: _next,
        episodeNumber: 2,
        resumePosition: Duration(minutes: 2),
      );
      session.queueAccepts = true;
      await logic.playEpisode(ep);
      expect(session.selected, ['e2']);
      expect(logic.takeReplacementTarget(), null);
      session.queueAccepts = false;
      await logic.playEpisode(ep);
      expect(logic.takeReplacementTarget()?.startAt, ep.resumePosition);
      expect(logic.takeReplacementTarget(), null);
      await logic.playEpisode(ep, fromBeginning: true);
      expect(logic.takeReplacementTarget()?.startAt, Duration.zero);
      expect(session.selected.length, 2);
    },
  );

  test(
    'C4.5b.4 season selection/cache and stale results; chapter selection',
    () async {
      await logic.loadEpisodes();
      expect(logic.state.currentSeason?.id, 's2');
      final original = logic.state;
      final delayed = Completer<SeasonEpisodes>();
      data.pendingEpisodes['s1'] = delayed;
      final pending = logic.selectSeason(0);
      expect(logic.state.loadingEpisodes, true);
      await logic.selectSeason(1);
      delayed.complete(_episodes('s1'));
      await pending;
      expect(logic.state.currentSeason?.id, 's2');
      expect(logic.state.episodes.single.card.id, 'ep-s2');
      expect(logic.state.loadingEpisodes, false);
      expect(original.seasonIndex, 1);
      expect(() => original.episodes.clear(), throwsUnsupportedError);
      const chapters = [
        ChapterMark(start: Duration(seconds: 20)),
        ChapterMark(start: Duration(seconds: 5)),
      ];
      session.push(snap(seconds: 15, chapters: chapters));
      expect(logic.state.activeChapterIndex, 1);
      await logic.seekChapter(chapters.first);
      expect(session.seeks, [const Duration(seconds: 20)]);
      events.stream.add(const PlaybackEnded([PlayTarget(itemId: 'unrelated')]));
      await settle();
      expect(data.episodeCalls, ['s2', 's1']);
      events.stream.add(
        const PlaybackEnded([PlayTarget(itemId: 'e0', seriesId: 'series')]),
      );
      await settle();
      expect(data.episodeCalls, ['s2', 's1', 's2']);
    },
  );

  test(
    'C4.5b.4 cast falls back to series, person request is invalidated on close',
    () async {
      await logic.loadCast();
      expect(data.peopleCalls, ['e1', 'series']);
      expect(logic.state.people, [_person]);
      final delayed = Completer<PersonDetail>();
      data.pendingPerson = delayed;
      final pending = logic.loadPerson(_person);
      logic.closePerson();
      delayed.complete(const PersonDetail(id: 'p', name: 'Person'));
      await pending;
      expect(logic.state.personDetail, null);
      expect(logic.state.loadingPerson, false);
      data.pendingPerson = null;
      await logic.loadPerson(_person);
      expect(logic.state.personDetail?.id, 'p');
      expect(session.seeks, isEmpty);
    },
  );

  test(
    'version rule, explicit memory, failure preserves previous choice',
    () async {
      await logic.loadCast();
      final detail = logic.state.detail!;
      expect(logic.resolveVersion(detail)?.id, '4k');
      await logic.rememberVersion(_version);
      expect(data.remembered, [('e1', 'hd')]);
      expect(logic.resolveVersion(detail)?.id, 'hd');
      data.failRemember = true;
      await logic.rememberVersion(_version4k);
      expect(logic.resolveVersion(detail)?.id, 'hd');
      expect(logic.state.actionError, '保存版本失败');
    },
  );

  test('C4.5b.5 generation/item change clears drawers, prompt, memory and pending results', () async {
    await logic.loadEpisodes();
    await logic.loadCast();
    await logic.rememberVersion(_version);
    final people = Completer<List<PersonCredit>>();
    data.pendingPeople = people;
    final pending = logic.loadCast(refresh: true);
    session.push(snap(generation: 2, card: _next));
    people.complete([_person]);
    await pending;
    expect(logic.state.itemId, 'e2');
    expect(logic.state.seasons, isEmpty);
    expect(logic.state.people, isEmpty);
    expect(logic.state.detail, null);
    expect(logic.state.rememberedVersionId, null);
    expect(logic.state.loadingPeople, false);
    expect(logic.state.creditsHandled, false);
  });

  test(
    'C4.5b.4 failed season fetch falls back to queue and can retry',
    () async {
      final pending = Completer<SeasonEpisodes>();
      data.pendingEpisodes['s2'] = pending;
      final loading = logic.loadEpisodes();
      await settle();
      pending.completeError(StateError('offline'));
      await loading;
      expect(logic.state.episodes.map((e) => e.card.id), ['e0', 'e1', 'e2']);
      expect(logic.state.episodesError, '加载该季剧集失败');
      data.pendingEpisodes.clear();
      await logic.loadEpisodes();
      expect(logic.state.episodes.single.card.id, 'ep-s2');
      expect(logic.state.episodesError, null);
    },
  );

  test('C4.5b.4 person work selection uses only the work ID (Mac)', () async {
    await logic.loadPerson(_person);
    await logic.playPersonWork(_ep);
    expect(logic.state.actionError, '当前正在播放《One》');
    expect(logic.takeReplacementTarget(), null);
    session.queueAccepts = true;
    await logic.playPersonWork(_next);
    final episodeTarget = logic.takeReplacementTarget()!;
    expect(episodeTarget.itemId, 'e2');
    expect(episodeTarget.seriesId, null);
    expect(episodeTarget.seasonId, null);
    expect(episodeTarget.episodeNumber, null);
    expect(episodeTarget.startAt, null);
    expect(session.selected, isEmpty);
    const series = MediaCard(
      id: 'other-series',
      title: 'Series',
      kind: MediaKind.series,
    );
    await logic.playPersonWork(series);
    final seriesTarget = logic.takeReplacementTarget()!;
    expect(seriesTarget.itemId, 'other-series');
    expect(seriesTarget.seriesId, null);
    expect(seriesTarget.startAt, null);
    expect(data.detailCalls, isEmpty);
    expect(session.seeks, isEmpty);
  });

  test('dispose cancels streams and drops pending results', () async {
    final pending = Completer<List<PersonCredit>>();
    data.pendingPeople = pending;
    final load = logic.loadCast();
    var notified = 0;
    logic.addListener(() => notified++);
    logic.dispose();
    session.push(snap(generation: 2));
    pending.complete([_person]);
    await load;
    expect(notified, 0);
    // Replace disposed fixture so tearDown can dispose normally.
    logic = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: data,
      ),
      session: session,
    );
  });
}
