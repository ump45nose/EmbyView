import '../../contracts/media.dart';
import '../../contracts/playback.dart';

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
  }) : seasons = List.unmodifiable(seasons),
       episodes = List.unmodifiable(episodes),
       people = List.unmodifiable(people),
       chapters = List.unmodifiable(playback.chapters);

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
  final List<ChapterMark> chapters;

  String get itemId => playback.target.itemId;
  String? get seriesId =>
      playback.item?.seriesId ??
      playback.target.seriesId ??
      detail?.card.seriesId;
  SeasonSummary? get currentSeason =>
      seasons.isEmpty ? null : seasons[seasonIndex];
  bool get hasEpisodes =>
      (seriesId?.isNotEmpty ?? false) ||
      playback.item?.kind == MediaKind.episode ||
      playback.previousEpisode != null ||
      playback.nextEpisode != null ||
      seasons.isNotEmpty;
  bool get creditsActive =>
      playback.phase != PlaybackPhase.failed &&
      playback.creditsPrompt == CreditsPromptState.countingDown &&
      playback.nextEpisode != null;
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
  }) => PlayerFlowState(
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
    seasons: seasons ?? this.seasons,
    seasonIndex: seasonIndex ?? this.seasonIndex,
    episodes: episodes ?? this.episodes,
    loadingEpisodes: loadingEpisodes ?? this.loadingEpisodes,
    episodesError: identical(episodesError, _unchanged)
        ? this.episodesError
        : episodesError as String?,
    detail: identical(detail, _unchanged)
        ? this.detail
        : detail as MediaDetail?,
    people: people ?? this.people,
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
  );
}
