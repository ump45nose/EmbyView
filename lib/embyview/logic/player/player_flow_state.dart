import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../shared/playback_rules.dart';

const _unchanged = Object();

final class PlayerFlowState {
  PlayerFlowState({
    required this.playback,
    this.creditsRun = 0,
    this.creditsHandled = false,
    this.dismissedIntroStart,
    this.actionBusy = false,
    this.actionError,
    this.replacementTarget,
    List<SeasonSummary> seasons = const [],
    this.seasonIndex = 0,
    List<EpisodeCard> episodes = const [],
    this.loadingEpisodes = false,
    this.episodesError,
    this.detail,
    List<PersonCredit> people = const [],
    this.loadingPeople = false,
    this.peopleError,
    this.person,
    this.personDetail,
    this.loadingPerson = false,
    this.personError,
    this.rememberedVersionId,
    this.savingVersion = false,
    this.favoriteOverride,
    this.playedOverride,
    this.favoriteBusy = false,
    this.playedBusy = false,
    this.serverAddress,
    this.connectionState,
    this.isAnime = false,
  }) : seasons = List.unmodifiable(seasons),
       episodes = List.unmodifiable(episodes),
       people = List.unmodifiable(people),
       chapters = List.unmodifiable(playback.chapters);

  const PlayerFlowState._({
    required this.playback,
    required this.creditsRun,
    required this.creditsHandled,
    required this.dismissedIntroStart,
    required this.actionBusy,
    required this.actionError,
    required this.replacementTarget,
    required this.seasons,
    required this.seasonIndex,
    required this.episodes,
    required this.loadingEpisodes,
    required this.episodesError,
    required this.detail,
    required this.people,
    required this.loadingPeople,
    required this.peopleError,
    required this.person,
    required this.personDetail,
    required this.loadingPerson,
    required this.personError,
    required this.rememberedVersionId,
    required this.savingVersion,
    required this.favoriteOverride,
    required this.playedOverride,
    required this.favoriteBusy,
    required this.playedBusy,
    required this.serverAddress,
    required this.connectionState,
    required this.isAnime,
    required this.chapters,
  });

  final PlaybackSnapshot playback;
  final int creditsRun;
  final bool creditsHandled, actionBusy;

  /// The start of the intro explicitly dismissed in this playback generation.
  final Duration? dismissedIntroStart;
  final String? actionError;
  final PlayTarget? replacementTarget;
  final List<SeasonSummary> seasons;
  final int seasonIndex;
  final List<EpisodeCard> episodes;
  final bool loadingEpisodes;
  final String? episodesError;
  final MediaDetail? detail;
  final List<PersonCredit> people;
  final bool loadingPeople;
  final String? peopleError;
  final PersonCredit? person;
  final PersonDetail? personDetail;
  final bool loadingPerson;
  final String? personError, rememberedVersionId;
  final bool savingVersion;
  final bool? favoriteOverride, playedOverride;
  final bool favoriteBusy, playedBusy;
  final String? serverAddress;
  final ConnectionState? connectionState;
  final bool isAnime;
  final List<ChapterMark> chapters;

  bool get isFavorite =>
      favoriteOverride ?? detail?.card.favorite ?? playback.item?.favorite ?? false;
  bool get isPlayed =>
      playedOverride ?? detail?.card.played ?? playback.item?.played ?? false;

  PlayTarget? get nextEpisodeTargetInQueue {
    final current = playback.item;
    if (current == null) return null;
    return nextEpisodeTarget(
      current: current,
      orderedEpisodes: [
        current,
        if (playback.nextEpisode != null) playback.nextEpisode!,
      ],
    );
  }

  String get itemId => playback.target.itemId;
  String? get seriesId =>
      playback.item?.seriesId ??
      playback.target.seriesId ??
      detail?.card.seriesId;
  SeasonSummary? get currentSeason =>
      seasons.isEmpty ? null : seasons[seasonIndex];
  bool get hasNextItem => playback.nextEpisode != null;

  bool get canSelectEpisodes {
    final kind = playback.item?.kind ?? detail?.card.kind;
    if (kind == MediaKind.movie) return false;
    if (kind == MediaKind.episode || kind == MediaKind.series) return true;
    // Keep the queue fallback only while the current item is still loading.
    return (seriesId?.isNotEmpty ?? false) ||
        playback.target.episodeNumber != null ||
        seasons.isNotEmpty ||
        (kind == null && (playback.previousEpisode != null || hasNextItem));
  }

  bool get hasPeople => people.isNotEmpty;
  bool get isOffline => connectionState == ConnectionState.disconnected;
  bool get creditsActive =>
      playback.phase != PlaybackPhase.failed &&
      playback.creditsPrompt == CreditsPromptState.countingDown &&
      hasNextItem;
  bool get introPromptDismissed =>
      dismissedIntroStart != null &&
      dismissedIntroStart == playback.introRange?.start;
  bool get canSkipIntro =>
      playback.canSkipIntro && !creditsActive && !introPromptDismissed;

  int get activeChapterIndex {
    var index = -1;
    Duration? best;
    for (var i = 0; i < chapters.length; i++) {
      final start = chapters[i].start;
      if (start <= playback.position && (best == null || start >= best)) {
        best = start;
        index = i;
      }
    }
    return index;
  }

  /// The page supplies its own display/interaction blockers (opening overlay,
  /// lock, pause card, drawer, popover, scrubbing, person/notebook overlay).
  bool showSkipIntro({required bool openingDone, bool blocked = false}) =>
      canSkipIntro && openingDone && !blocked;

  PlayerFlowState copyWith({
    PlaybackSnapshot? playback,
    int? creditsRun,
    bool? creditsHandled,
    Object? dismissedIntroStart = _unchanged,
    bool? actionBusy,
    Object? actionError = _unchanged,
    Object? replacementTarget = _unchanged,
    List<SeasonSummary>? seasons,
    int? seasonIndex,
    List<EpisodeCard>? episodes,
    bool? loadingEpisodes,
    Object? episodesError = _unchanged,
    Object? detail = _unchanged,
    List<PersonCredit>? people,
    bool? loadingPeople,
    Object? peopleError = _unchanged,
    Object? person = _unchanged,
    Object? personDetail = _unchanged,
    bool? loadingPerson,
    Object? personError = _unchanged,
    Object? rememberedVersionId = _unchanged,
    bool? savingVersion,
    Object? favoriteOverride = _unchanged,
    Object? playedOverride = _unchanged,
    bool? favoriteBusy,
    bool? playedBusy,
    Object? serverAddress = _unchanged,
    Object? connectionState = _unchanged,
    bool? isAnime,
  }) => PlayerFlowState._(
    playback: playback ?? this.playback,
    creditsRun: creditsRun ?? this.creditsRun,
    creditsHandled: creditsHandled ?? this.creditsHandled,
    dismissedIntroStart: identical(dismissedIntroStart, _unchanged)
        ? this.dismissedIntroStart
        : dismissedIntroStart as Duration?,
    actionBusy: actionBusy ?? this.actionBusy,
    actionError: identical(actionError, _unchanged)
        ? this.actionError
        : actionError as String?,
    replacementTarget: identical(replacementTarget, _unchanged)
        ? this.replacementTarget
        : replacementTarget as PlayTarget?,
    seasons: seasons != null ? List.unmodifiable(seasons) : this.seasons,
    seasonIndex: seasonIndex ?? this.seasonIndex,
    episodes: episodes != null ? List.unmodifiable(episodes) : this.episodes,
    loadingEpisodes: loadingEpisodes ?? this.loadingEpisodes,
    episodesError: identical(episodesError, _unchanged)
        ? this.episodesError
        : episodesError as String?,
    detail: identical(detail, _unchanged)
        ? this.detail
        : detail as MediaDetail?,
    people: people != null ? List.unmodifiable(people) : this.people,
    loadingPeople: loadingPeople ?? this.loadingPeople,
    peopleError: identical(peopleError, _unchanged)
        ? this.peopleError
        : peopleError as String?,
    person: identical(person, _unchanged)
        ? this.person
        : person as PersonCredit?,
    personDetail: identical(personDetail, _unchanged)
        ? this.personDetail
        : personDetail as PersonDetail?,
    loadingPerson: loadingPerson ?? this.loadingPerson,
    personError: identical(personError, _unchanged)
        ? this.personError
        : personError as String?,
    rememberedVersionId: identical(rememberedVersionId, _unchanged)
        ? this.rememberedVersionId
        : rememberedVersionId as String?,
    savingVersion: savingVersion ?? this.savingVersion,
    favoriteOverride: identical(favoriteOverride, _unchanged)
        ? this.favoriteOverride
        : favoriteOverride as bool?,
    playedOverride: identical(playedOverride, _unchanged)
        ? this.playedOverride
        : playedOverride as bool?,
    favoriteBusy: favoriteBusy ?? this.favoriteBusy,
    playedBusy: playedBusy ?? this.playedBusy,
    serverAddress: identical(serverAddress, _unchanged)
        ? this.serverAddress
        : serverAddress as String?,
    connectionState: identical(connectionState, _unchanged)
        ? this.connectionState
        : connectionState as ConnectionState?,
    isAnime: isAnime ?? this.isAnime,
    chapters:
        playback != null && !identical(playback.chapters, this.playback.chapters)
        ? List.unmodifiable(playback.chapters)
        : chapters,
  );
}
