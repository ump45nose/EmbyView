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
  bool queueAccepts = false, failNext = false, failSkip = false;
  Completer<void>? pendingSkip;
  final selected = <String>[];
  final seeks = <Duration>[];
  @override
  Future<void> skipIntro() async {
    skips++;
    if (failSkip) throw StateError('seek failed');
    await pendingSkip?.future;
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
  final favoriteCalls = <(String, bool)>[];
  final playedCalls = <(String, bool)>[];
  final pendingEpisodes = <String, Completer<SeasonEpisodes>>{};
  final detailById = <String, MediaDetail>{};
  final peopleByItem = <String, List<PersonCredit>>{};
  Completer<List<PersonCredit>>? pendingPeople;
  Completer<PersonDetail>? pendingPerson;
  Completer<void>? pendingFavorite;
  Completer<void>? pendingPlayed;
  bool failRemember = false;
  bool failFavorite = false;
  bool failPlayed = false;
  bool failDetail = false;
  @override
  Future<MediaDetail> detail(String itemId) async {
    detailCalls.add(itemId);
    if (failDetail) throw const EmbyViewFailure('详情不可用');
    final custom = detailById[itemId];
    if (custom != null) return custom;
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
    if (peopleByItem.containsKey(itemId)) return peopleByItem[itemId]!;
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

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    favoriteCalls.add((itemId, favorite));
    if (pendingFavorite != null) await pendingFavorite!.future;
    if (failFavorite) throw const EmbyViewFailure('收藏同步失败');
  }

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    playedCalls.add((itemId, played));
    if (pendingPlayed != null) await pendingPlayed!.future;
    if (failPlayed) throw const EmbyViewFailure('已看同步失败');
  }
}

class _Prefs extends Fake implements EmbyViewPreferences {
  @override
  LocalPreferences current = const LocalPreferences();
}

class _Accounts extends Fake implements EmbyViewAccounts {
  _Accounts({
    AccountSnapshot initial = const AccountSnapshot(
      phase: AccountPhase.signedIn,
      serverAddress: 'https://emby.example.com',
      connection: ConnectionState.connected,
    ),
  }) : _snapshot = initial;

  AccountSnapshot _snapshot;
  final stream = StreamController<AccountSnapshot>.broadcast(sync: true);

  @override
  AccountSnapshot get snapshot => _snapshot;

  @override
  Stream<AccountSnapshot> get changes => stream.stream;

  void emit(AccountSnapshot next) {
    _snapshot = next;
    stream.add(next);
  }
}

class _Events implements PlaybackEvents {
  final stream = StreamController<PlaybackEnded>.broadcast(sync: true);
  @override
  Stream<PlaybackEnded> get ended => stream.stream;
  @override
  Stream<WatchedChanged> get watchedChanged => const Stream.empty();
  @override
  void reportWatchedChanged(WatchedChanged event) {}
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Session session;
  late _Data data;
  late _Events events;
  late _Prefs prefs;
  late PlayerFlowLogic logic;
  setUp(() {
    session = _Session();
    data = _Data();
    events = _Events();
    prefs = _Prefs();
    logic = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: prefs,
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

  test('W7.7 shared Mac/TV/phone default leaves intro manual', () async {
    expect(prefs.current.autoSkipIntro, isFalse);
    session.push(snap(seconds: 10));
    await settle();
    expect(session.skips, 0);
    expect(logic.state.canSkipIntro, isTrue);
    await logic.skipIntro();
    expect(session.skips, 1);
  });

  test('W7.7 disabled preference leaves intro manual', () async {
    prefs.current = prefs.current.copyWith(autoSkipIntro: true)
        .copyWith(autoSkipIntro: false);
    session.push(snap(seconds: 10));
    await settle();
    expect(session.skips, 0);
    await logic.skipIntro();
    expect(session.skips, 1);
  });

  test('W7.7 auto skip once, even during pending seek or after rewind', () async {
    prefs.current = prefs.current.copyWith(autoSkipIntro: true);
    session.push(snap(seconds: 9));
    await settle();
    expect(session.skips, 0);
    session.pendingSkip = Completer<void>();
    session.push(snap(seconds: 10));
    await settle();
    expect(session.skips, 1);
    session.push(snap(seconds: 11));
    await settle();
    expect(session.skips, 1);
    session.pendingSkip!.complete();
    session.pendingSkip = null;
    await settle();
    session.push(snap(seconds: 12));
    session.push(snap(seconds: 30));
    await settle();
    session.push(snap(seconds: 10));
    await settle();
    expect(session.skips, 1);
    // Source reopen (e.g. subtitle switch) must not undo the user's rewind.
    session.push(snap(generation: 2, seconds: 10));
    await settle();
    expect(session.skips, 1);
    expect(logic.state.canSkipIntro, isTrue);
    await logic.skipIntro();
    expect(session.skips, 2);

    // Each different segment and next item gets its own automatic skip.
    session.push(snap(
      generation: 2,
      seconds: 50,
      introRange: const TimeRange(
        start: Duration(seconds: 50),
        end: Duration(seconds: 60),
      ),
    ));
    await settle();
    expect(session.skips, 3);
    session.push(snap(generation: 3, card: _next, seconds: 10));
    await settle();
    expect(session.skips, 4);
  });

  test('W7.7 auto skip initial eligible snapshot', () async {
    prefs.current = prefs.current.copyWith(autoSkipIntro: true);
    session.push(snap(seconds: 10));
    logic.dispose();
    logic = PlayerFlowLogic(
      session: session,
      services: EmbyViewServices(
        preferences: prefs,
        accounts: _Accounts(),
        data: data,
      ),
    );
    await settle();
    expect(session.skips, 1);
  });

  test('W7.7 failed auto skip reports existing error, no automatic retry', () async {
    prefs.current = prefs.current.copyWith(autoSkipIntro: true);
    session.failSkip = true;
    session.push(snap(seconds: 10));
    await settle();
    expect(logic.state.actionError, '跳过片头失败');
    expect(session.skips, 1);
    session.push(snap(seconds: 11));
    session.push(snap(seconds: 30));
    session.push(snap(seconds: 10));
    await settle();
    expect(session.skips, 1);
    session.failSkip = false;
    await logic.skipIntro();
    expect(session.skips, 2);
    expect(logic.state.actionError, isNull);
  });

  test('W7.7 enabled preference does not interfere with credits or next', () async {
    prefs.current = prefs.current.copyWith(autoSkipIntro: true);
    session.push(snap(seconds: 10, credits: CreditsPromptState.countingDown));
    await settle();
    expect(session.skips, 0);
    expect(logic.state.creditsActive, isTrue);
    await logic.creditsElapsed(
      logic.state.creditsRun, const Duration(milliseconds: 5500),
    );
    expect(session.nexts, 1);
    expect(session.finished, isTrue);
    expect(session.skips, 0);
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

  test('episode selection survives offline playback and incomplete metadata', () {
    final offline = logic.state.copyWith(
      connectionState: ConnectionState.disconnected,
      playback: const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'e0'),
        item: _prev,
        phase: PlaybackPhase.playing,
      ),
    );
    expect(offline.canSelectEpisodes, isTrue);
    expect(offline.hasNextItem, isFalse);

    session.push(const PlaybackSnapshot(
      generation: 2,
      target: PlayTarget(itemId: 'e1', seriesId: 'series'),
      phase: PlaybackPhase.opening,
    ));
    expect(logic.state.canSelectEpisodes, isTrue);
    session.push(const PlaybackSnapshot(
      generation: 3,
      target: PlayTarget(itemId: 'e2'),
      phase: PlaybackPhase.opening,
      previousEpisode: _ep,
    ));
    expect(logic.state.canSelectEpisodes, isTrue);
    expect(logic.state.hasNextItem, isFalse);

    // 连播合集里的电影还没载入时，也不闪出「选集」。
    session.push(const PlaybackSnapshot(
      generation: 4,
      target: PlayTarget(itemId: 'movie-a'),
      phase: PlaybackPhase.opening,
      nextEpisode: MediaCard(id: 'movie-b', kind: MediaKind.movie, title: 'Movie B'),
    ));
    expect(logic.state.hasNextItem, isTrue);
    expect(logic.state.canSelectEpisodes, isFalse);
  });

  test('movie queue next uses the session for manual, credits and countdown actions', () async {
    const first = MediaCard(id: 'movie-a', kind: MediaKind.movie, title: 'Movie A');
    const next = MediaCard(id: 'movie-b', kind: MediaKind.movie, title: 'Movie B');
    session.push(snap(card: first, next: next));
    expect(logic.state.hasNextItem, isTrue);
    expect(logic.state.canSelectEpisodes, isFalse);
    await logic.playNext();
    expect(session.nexts, 1);
    expect(session.finished, isFalse, reason: 'a film skipped half way is not watched');

    session.push(snap(card: first, next: next, credits: CreditsPromptState.countingDown));
    final manualRun = logic.state.creditsRun;
    expect(logic.state.creditsActive, isTrue);
    await logic.playNext(creditsRun: manualRun);
    await logic.creditsElapsed(manualRun, const Duration(seconds: 6));
    expect(session.nexts, 2);

    session.push(snap(generation: 2, card: first, next: next, credits: CreditsPromptState.countingDown));
    final countdownRun = logic.state.creditsRun;
    await logic.creditsElapsed(countdownRun, const Duration(seconds: 5));
    expect(session.nexts, 2);
    await logic.creditsElapsed(countdownRun, const Duration(milliseconds: 5500));
    await logic.creditsElapsed(countdownRun, const Duration(seconds: 6));
    expect(session.nexts, 3);

    session.push(snap(generation: 3, card: next, next: null, credits: CreditsPromptState.countingDown));
    expect(logic.state.hasNextItem, isFalse);
    expect(logic.state.canSelectEpisodes, isFalse);
    expect(logic.state.creditsActive, isFalse);
    await logic.playNext();
    await logic.playNext(creditsRun: logic.state.creditsRun);
    await logic.creditsElapsed(logic.state.creditsRun, const Duration(seconds: 6));
    expect(session.nexts, 3);
  });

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

  test('F1: progress tick preserves list identity for people, episodes, seasons, and chapters', () async {
    const chapters = [ChapterMark(start: Duration(seconds: 10))];
    session.push(snap(seconds: 5, chapters: chapters));
    await logic.loadCast();
    await logic.loadEpisodes();
    final peopleBefore = logic.state.people;
    final episodesBefore = logic.state.episodes;
    final seasonsBefore = logic.state.seasons;
    final chaptersBefore = logic.state.chapters;
    expect(peopleBefore, isNotEmpty);
    expect(episodesBefore, isNotEmpty);
    expect(seasonsBefore, isNotEmpty);

    session.push(snap(seconds: 6, chapters: chapters));
    expect(identical(logic.state.people, peopleBefore), isTrue);
    expect(identical(logic.state.episodes, episodesBefore), isTrue);
    expect(identical(logic.state.seasons, seasonsBefore), isTrue);
    expect(identical(logic.state.chapters, chaptersBefore), isTrue);
  });

  test('F2: toggleFavorite and togglePlayed support success, failure rollback, busy rejection, and stale item drop', () async {
    // Success
    final favOk = await logic.toggleFavorite();
    expect(favOk, (ok: true, value: true, error: null));
    expect(logic.state.isFavorite, isTrue);
    expect(logic.state.favoriteBusy, isFalse);

    // Failure rollback + error message
    data.failFavorite = true;
    final favFail = await logic.toggleFavorite();
    expect(favFail, (ok: false, value: true, error: '收藏同步失败'));
    expect(logic.state.isFavorite, isTrue);
    expect(logic.state.favoriteBusy, isFalse);
    data.failFavorite = false;

    // Busy rejection + stale item change drop
    final pendingFav = Completer<void>();
    data.pendingFavorite = pendingFav;
    final inFlight = logic.toggleFavorite();
    expect(logic.state.favoriteBusy, isTrue);
    final rejected = await logic.toggleFavorite();
    expect(rejected.ok, isFalse);
    expect(rejected.error, isNull);
    session.push(snap(generation: 2, card: _next));
    pendingFav.complete();
    final staleRes = await inFlight;
    expect(staleRes.ok, isFalse);
    expect(logic.state.itemId, 'e2');
    expect(logic.state.isFavorite, isFalse);
    expect(logic.state.favoriteBusy, isFalse);
    data.pendingFavorite = null;

    // Played: success, failure rollback, busy rejection, stale item drop
    final playedOk = await logic.togglePlayed();
    expect(playedOk, (ok: true, value: true, error: null));
    expect(logic.state.isPlayed, isTrue);

    data.failPlayed = true;
    final playedFail = await logic.togglePlayed();
    expect(playedFail, (ok: false, value: true, error: '已看同步失败'));
    expect(logic.state.isPlayed, isTrue);
    data.failPlayed = false;

    final pendingPlay = Completer<void>();
    data.pendingPlayed = pendingPlay;
    final inFlightPlay = logic.togglePlayed();
    expect(logic.state.playedBusy, isTrue);
    final rejectedPlay = await logic.togglePlayed();
    expect(rejectedPlay.ok, isFalse);
    session.push(snap(generation: 3, card: _ep));
    pendingPlay.complete();
    final stalePlay = await inFlightPlay;
    expect(stalePlay.ok, isFalse);
    expect(logic.state.isPlayed, isFalse);
    expect(logic.state.playedBusy, isFalse);
  });

  test('F2: serverAddress and connectionState initialize, track updates, survive item change, and unsubscribe on dispose', () async {
    final accounts = _Accounts(
      initial: const AccountSnapshot(
        phase: AccountPhase.signedIn,
        serverAddress: 'http://192.168.1.10:8096',
        connection: ConnectionState.connected,
      ),
    );
    final local = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: accounts,
        data: data,
      ),
      session: session,
    );
    expect(local.state.serverAddress, 'http://192.168.1.10:8096');
    expect(local.state.connectionState, ConnectionState.connected);

    accounts.emit(
      const AccountSnapshot(
        phase: AccountPhase.signedIn,
        serverAddress: 'http://192.168.1.10:8096',
        activeAddress: ServerAddressEntry(id: 'a2', url: 'https://remote.example.com'),
        connection: ConnectionState.disconnected,
      ),
    );
    expect(local.state.serverAddress, 'https://remote.example.com');
    expect(local.state.connectionState, ConnectionState.disconnected);

    // Preserved across generation/item change
    session.push(snap(generation: 2, card: _next));
    expect(local.state.serverAddress, 'https://remote.example.com');
    expect(local.state.connectionState, ConnectionState.disconnected);

    // Unsubscribed on dispose
    expect(accounts.stream.hasListener, isTrue);
    local.dispose();
    expect(accounts.stream.hasListener, isFalse);
    await accounts.stream.close();
  });

  test('F2 & N5: loadCast(loadDetail: false) skips detail unless fallback needed, preserves switch on playback-ended, and avoids detail retry loop', () async {
    // 1. People non-empty -> no detail call
    data.peopleByItem['e1'] = const [_person];
    data.peopleCalls.clear();
    session.push(snap(generation: 2));
    await logic.loadCast(loadDetail: false);
    expect(data.detailCalls, isEmpty);
    expect(logic.state.people, const [_person]);

    // Playback-ended refresh preserves loadDetail: false
    events.stream.add(const PlaybackEnded([PlayTarget(itemId: 'e1')]));
    await settle();
    expect(data.detailCalls, isEmpty);
    expect(data.peopleCalls, ['e1', 'e1']);

    // 2. People empty & seriesId missing -> falls back to detail(itemId) once
    data.peopleByItem.clear();
    data.peopleCalls.clear();
    data.detailCalls.clear();
    const epNoSeries = MediaCard(id: 'e_noseries', title: 'NoSeries', kind: MediaKind.episode);
    data.detailById['e_noseries'] = const MediaDetail(
      card: MediaCard(id: 'e_noseries', title: 'NoSeries', kind: MediaKind.episode, seriesId: 'series'),
    );
    session.push(snap(generation: 3, card: epNoSeries));
    await logic.loadCast(loadDetail: false);
    expect(data.detailCalls, ['e_noseries']);
    expect(data.peopleCalls, ['e_noseries', 'series']);
    expect(logic.state.people, const [_person]);

    // 3. N5: Mac loadCast(loadDetail: true) when detail fails should not re-fetch on subsequent open
    data.detailCalls.clear();
    data.peopleCalls.clear();
    data.failDetail = true;
    data.peopleByItem['e2'] = const [_person];
    session.push(snap(generation: 4, card: _next));
    await logic.loadCast();
    expect(data.detailCalls, ['e2']);
    expect(logic.state.detail, isNull);
    expect(logic.state.people, const [_person]);
    await logic.loadCast();
    expect(data.detailCalls, ['e2']);
    expect(data.peopleCalls, ['e2']);
  });

  test('F2: playPersonWork(resolveSeriesTarget: true) covers queue, series detail/fallback, and movie target', () async {
    await logic.loadPerson(_person);

    // Branch 1a: same-series episode uses queue when available (success)
    session.queueAccepts = true;
    await logic.playPersonWork(_next, resolveSeriesTarget: true);
    expect(session.selected, ['e2']);
    expect(logic.takeReplacementTarget(), isNull);
    expect(logic.state.actionError, isNull);

    // Branch 1b: same-series episode queue returns false -> actionError
    session.queueAccepts = false;
    await logic.playPersonWork(_next, resolveSeriesTarget: true);
    expect(logic.state.actionError, '未能切换到该集');
    expect(logic.takeReplacementTarget(), isNull);

    // Branch 2a: MediaKind.series resolves detail().playTarget
    const seriesWork = MediaCard(id: 'ser_bcs', title: 'BCS', kind: MediaKind.series);
    const resolvedTarget = PlayTarget(
      itemId: 'bcs_s1e1',
      seriesId: 'ser_bcs',
      seasonId: 'bcs_s1',
      episodeNumber: 1,
    );
    data.detailById['ser_bcs'] = const MediaDetail(card: seriesWork, playTarget: resolvedTarget);
    await logic.playPersonWork(seriesWork, resolveSeriesTarget: true);
    final tSeries = logic.takeReplacementTarget()!;
    expect(tSeries.itemId, 'bcs_s1e1');
    expect(tSeries.seriesId, 'ser_bcs');
    expect(tSeries.seasonId, 'bcs_s1');
    expect(tSeries.episodeNumber, 1);

    // Branch 2b: MediaKind.series detail fails -> falls back to PlayTarget(itemId, seriesId)
    data.failDetail = true;
    await logic.playPersonWork(seriesWork, resolveSeriesTarget: true);
    final tFallback = logic.takeReplacementTarget()!;
    expect(tFallback.itemId, 'ser_bcs');
    expect(tFallback.seriesId, 'ser_bcs');
    data.failDetail = false;

    // Branch 3: movie / other work preserves metadata fields
    const movieWork = MediaCard(
      id: 'mv_1',
      title: 'Movie',
      kind: MediaKind.movie,
      seriesId: 'col_1',
      seasonId: 'sea_x',
      episodeNumber: 7,
    );
    await logic.playPersonWork(movieWork, resolveSeriesTarget: true);
    final tMovie = logic.takeReplacementTarget()!;
    expect(tMovie.itemId, 'mv_1');
    expect(tMovie.seriesId, 'col_1');
    expect(tMovie.seasonId, 'sea_x');
    expect(tMovie.episodeNumber, 7);
  });

  test('N3: seekChapter returns true on seek and false when ignored while actionBusy', () async {
    const ch = ChapterMark(start: Duration(seconds: 42));
    expect(await logic.seekChapter(ch), isTrue);
    expect(session.seeks, [const Duration(seconds: 42)]);

    // Simulate actionBusy by starting playPersonWork with pending series detail
    await logic.loadPerson(_person);
    const seriesWork = MediaCard(id: 'ser_busy', title: 'Busy', kind: MediaKind.series);
    final gate = Completer<MediaDetail>();
    final busyData = _BusyDetailData(gate);
    final local = PlayerFlowLogic(
      services: EmbyViewServices(preferences: _Prefs(), accounts: _Accounts(), data: busyData),
      session: session,
    );
    addTearDown(local.dispose);
    await local.loadPerson(_person);
    final pendingAction = local.playPersonWork(seriesWork, resolveSeriesTarget: true);
    expect(local.state.actionBusy, isTrue);
    expect(await local.seekChapter(ch), isFalse);
    gate.complete(const MediaDetail(card: seriesWork));
    await pendingAction;
  });

  test('F2: cold-start episode with empty genres resolves isAnime via parent series probe', () async {
    final probed = <(String, String?)>[];
    final coldSession = _Session()
      ..snapshot = snap(
        generation: 1,
        card: const MediaCard(
          id: 'ep_cold',
          title: 'Episode 1',
          kind: MediaKind.episode,
          seriesId: 'anime_series',
        ),
      );
    addTearDown(coldSession.stream.close);
    final local = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: data,
      ),
      session: coldSession,
      isAnimeProbe: (itemId, {seriesId}) async {
        probed.add((itemId, seriesId));
        return seriesId == 'anime_series';
      },
    );
    addTearDown(local.dispose);
    await settle();
    expect(probed, [('ep_cold', 'anime_series')]);
    expect(local.state.isAnime, isTrue);
  });

  test('F3: generation 0 -> 1 automatically probes people inside PlayerFlowLogic without race', () async {
    final raceData = _Data()..peopleByItem['mv_live'] = const [_person];
    final raceSession = _Session()
      ..snapshot = const PlaybackSnapshot(
        generation: 0,
        target: PlayTarget(itemId: 'mv_live'),
        phase: PlaybackPhase.opening,
      );
    addTearDown(raceSession.stream.close);
    final local = PlayerFlowLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        data: raceData,
      ),
      session: raceSession,
    );
    addTearDown(local.dispose);
    // Immediately advance generation 0 -> 1 before initial microtask settles.
    raceSession.push(
      const PlaybackSnapshot(
        generation: 1,
        target: PlayTarget(itemId: 'mv_live'),
        item: MediaCard(id: 'mv_live', title: 'Movie', kind: MediaKind.movie),
        phase: PlaybackPhase.playing,
      ),
    );
    await settle();
    expect(local.state.hasPeople, isTrue);
    expect(local.state.people, const [_person]);
  });

  group('#125 player in-playback version switch', () {
    test('loadDetail fetches detail lazily without people and skips when offline', () async {
      await settle();
      final peopleBefore = data.peopleCalls.length;
      await logic.loadDetail();
      expect(data.detailCalls, ['e1']);
      expect(data.peopleCalls.length, peopleBefore);
      expect(logic.state.detail?.versions.length, 2);

      // Second call uses cached detail.
      await logic.loadDetail();
      expect(data.detailCalls, ['e1']);

      // Offline skips detail fetch on new item.
      final offlineAccounts = _Accounts(
        initial: const AccountSnapshot(
          phase: AccountPhase.signedIn,
          connection: ConnectionState.disconnected,
        ),
      );
      final offlineLogic = PlayerFlowLogic(
        services: EmbyViewServices(
          preferences: prefs,
          accounts: offlineAccounts,
          data: data,
        ),
        session: session,
      );
      addTearDown(offlineLogic.dispose);
      await offlineLogic.loadDetail();
      expect(data.detailCalls, ['e1']);
      expect(offlineLogic.state.detail, isNull);
    });

    test('activeVersionId prefers actual playback mediaSourceId over default rule', () async {
      // Default rule (bestQuality) would pick 4k, but playback is actually playing hd.
      session.push(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(itemId: 'e1'),
          item: _ep,
          phase: PlaybackPhase.playing,
          mediaSourceId: 'hd',
        ),
      );
      await logic.loadDetail();
      expect(logic.resolveVersion(logic.state.detail!)?.id, '4k');
      expect(logic.activeVersionId(), 'hd');

      // Falls back to target.mediaSourceId when snapshot.mediaSourceId is absent.
      session.push(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(itemId: 'e1', mediaSourceId: 'hd'),
          item: _ep,
          phase: PlaybackPhase.preparing,
        ),
      );
      expect(logic.activeVersionId(), 'hd');
    });

    test('switchVersion preserves position, queue, metadata and remembers version', () async {
      session.push(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(
            itemId: 'e1',
            startAt: Duration(minutes: 2),
            seriesId: 'series',
            seasonId: 's2',
            episodeNumber: 1,
            mediaSourceId: '4k',
            queueItemIds: ['e1', 'e2', 'e3'],
            preferredSubtitleStreamIndex: 3,
          ),
          item: _ep,
          phase: PlaybackPhase.playing,
          position: Duration(minutes: 14, seconds: 32),
          mediaSourceId: '4k',
        ),
      );
      await logic.loadDetail();

      // Selecting already-active version is a no-op.
      final same = await logic.switchVersion(_version4k);
      expect(same, isNull);
      expect(logic.state.replacementTarget, isNull);
      expect(data.remembered, isEmpty);

      // Switching to another version preserves current position, queue and persists memory.
      final switched = await logic.switchVersion(_version);
      expect(switched, isNotNull);
      expect(switched!.itemId, 'e1');
      expect(switched.mediaSourceId, 'hd');
      expect(switched.startAt, const Duration(minutes: 14, seconds: 32));
      expect(switched.queueItemIds, ['e1', 'e2', 'e3']);
      expect(switched.seriesId, 'series');
      expect(switched.seasonId, 's2');
      expect(switched.episodeNumber, 1);
      expect(switched.preferredSubtitleStreamIndex, 3);
      expect(data.remembered, [('e1', 'hd')]);
      expect(logic.state.rememberedVersionId, 'hd');
      expect(logic.takeReplacementTarget()?.mediaSourceId, 'hd');
    });

    test('switchVersion falls back to target.startAt when position is zero', () async {
      session.push(
        const PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(
            itemId: 'e1',
            startAt: Duration(minutes: 7),
            mediaSourceId: '4k',
            queueItemIds: ['e1', 'e2'],
          ),
          item: _ep,
          phase: PlaybackPhase.preparing,
          position: Duration.zero,
          mediaSourceId: '4k',
        ),
      );
      await logic.loadDetail();

      final switched = await logic.switchVersion(_version);
      expect(switched?.startAt, const Duration(minutes: 7));
      expect(switched?.queueItemIds, ['e1', 'e2']);
    });
  });
}

class _BusyDetailData extends _Data {
  _BusyDetailData(this._gate);
  final Completer<MediaDetail> _gate;
  @override
  Future<MediaDetail> detail(String itemId) => _gate.future;
}
