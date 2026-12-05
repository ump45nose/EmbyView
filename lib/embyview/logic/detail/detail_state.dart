import '../../contracts/media.dart';
import '../../contracts/subtitles.dart';

const _unchanged = Object();

enum DetailSubtitleMode { auto, track, off }

final class DetailSubtitleSelection {
  const DetailSubtitleSelection.auto()
    : mode = DetailSubtitleMode.auto,
      streamIndex = null,
      chipLabel = '中文';
  const DetailSubtitleSelection.off()
    : mode = DetailSubtitleMode.off,
      streamIndex = null,
      chipLabel = '关闭';
  const DetailSubtitleSelection.track({
    required this.streamIndex,
    required this.chipLabel,
  }) : mode = DetailSubtitleMode.track;

  final DetailSubtitleMode mode;
  final int? streamIndex;
  final String chipLabel;
}

final class DetailState {
  DetailState({
    this.detail,
    this.sampleEpisodeDetail,
    this.loading = true,
    this.error,
    List<PersonCredit> people = const [],
    List<MediaCard> similar = const [],
    this.themeMedia = const ThemeMedia(),
    this.quality,
    List<SafeEpisodeStill> safeStills = const [],
    List<SeasonSummary> seasons = const [],
    this.seasonIndex = 0,
    Map<String, SeasonEpisodes> episodesBySeason = const {},
    Map<String, String> seasonErrors = const {},
    this.loadingEpisodes = false,
    this.favorite = false,
    this.played = false,
    this.savingFavorite = false,
    this.savingPlayed = false,
    Set<String> episodeSavingIds = const {},
    this.selectedVersionId,
    this.subtitleSelection = const DetailSubtitleSelection.auto(),
    Map<String, DetailSubtitleSelection> subtitleSelectionByEpisode = const {},
    this.itemAvailability,
    Map<String, SubtitleAvailability> episodeAvailability = const {},
    Map<String, MediaDetail> episodeDetails = const {},
    this.actionError,
  }) : people = List.unmodifiable(people),
       similar = List.unmodifiable(similar),
       safeStills = List.unmodifiable(safeStills),
       seasons = List.unmodifiable(seasons),
       episodesBySeason = Map.unmodifiable(episodesBySeason),
       seasonErrors = Map.unmodifiable(seasonErrors),
       episodeSavingIds = Set.unmodifiable(episodeSavingIds),
       subtitleSelectionByEpisode = Map.unmodifiable(
         subtitleSelectionByEpisode,
       ),
       episodeAvailability = Map.unmodifiable(episodeAvailability),
       episodeDetails = Map.unmodifiable(episodeDetails);

  final MediaDetail? detail;
  final MediaDetail? sampleEpisodeDetail;
  final bool loading;
  final Object? error;
  final List<PersonCredit> people;
  final List<MediaCard> similar;
  final ThemeMedia themeMedia;
  final MediaQuality? quality;
  final List<SafeEpisodeStill> safeStills;
  final List<SeasonSummary> seasons;
  final int seasonIndex;
  final Map<String, SeasonEpisodes> episodesBySeason;
  final Map<String, String> seasonErrors;
  final bool loadingEpisodes;
  final bool favorite;
  final bool played;
  final bool savingFavorite;
  final bool savingPlayed;
  final Set<String> episodeSavingIds;
  final String? selectedVersionId;
  final DetailSubtitleSelection subtitleSelection;
  final Map<String, DetailSubtitleSelection> subtitleSelectionByEpisode;
  final SubtitleAvailability? itemAvailability;
  final Map<String, SubtitleAvailability> episodeAvailability;
  final Map<String, MediaDetail> episodeDetails;
  final String? actionError;

  SeasonSummary? get currentSeason => seasons.isEmpty
      ? null
      : seasons[seasonIndex.clamp(0, seasons.length - 1)];
  SeasonEpisodes? get currentEpisodes => episodesBySeason[currentSeason?.id];

  DetailState copyWith({
    Object? detail = _unchanged,
    Object? sampleEpisodeDetail = _unchanged,
    bool? loading,
    Object? error = _unchanged,
    List<PersonCredit>? people,
    List<MediaCard>? similar,
    ThemeMedia? themeMedia,
    Object? quality = _unchanged,
    List<SafeEpisodeStill>? safeStills,
    List<SeasonSummary>? seasons,
    int? seasonIndex,
    Map<String, SeasonEpisodes>? episodesBySeason,
    Map<String, String>? seasonErrors,
    bool? loadingEpisodes,
    bool? favorite,
    bool? played,
    bool? savingFavorite,
    bool? savingPlayed,
    Set<String>? episodeSavingIds,
    Object? selectedVersionId = _unchanged,
    DetailSubtitleSelection? subtitleSelection,
    Map<String, DetailSubtitleSelection>? subtitleSelectionByEpisode,
    Object? itemAvailability = _unchanged,
    Map<String, SubtitleAvailability>? episodeAvailability,
    Map<String, MediaDetail>? episodeDetails,
    Object? actionError = _unchanged,
  }) => DetailState(
    detail: identical(detail, _unchanged)
        ? this.detail
        : detail as MediaDetail?,
    sampleEpisodeDetail: identical(sampleEpisodeDetail, _unchanged)
        ? this.sampleEpisodeDetail
        : sampleEpisodeDetail as MediaDetail?,
    loading: loading ?? this.loading,
    error: identical(error, _unchanged) ? this.error : error,
    people: people ?? this.people,
    similar: similar ?? this.similar,
    themeMedia: themeMedia ?? this.themeMedia,
    quality: identical(quality, _unchanged)
        ? this.quality
        : quality as MediaQuality?,
    safeStills: safeStills ?? this.safeStills,
    seasons: seasons ?? this.seasons,
    seasonIndex: seasonIndex ?? this.seasonIndex,
    episodesBySeason: episodesBySeason ?? this.episodesBySeason,
    seasonErrors: seasonErrors ?? this.seasonErrors,
    loadingEpisodes: loadingEpisodes ?? this.loadingEpisodes,
    favorite: favorite ?? this.favorite,
    played: played ?? this.played,
    savingFavorite: savingFavorite ?? this.savingFavorite,
    savingPlayed: savingPlayed ?? this.savingPlayed,
    episodeSavingIds: episodeSavingIds ?? this.episodeSavingIds,
    selectedVersionId: identical(selectedVersionId, _unchanged)
        ? this.selectedVersionId
        : selectedVersionId as String?,
    subtitleSelection: subtitleSelection ?? this.subtitleSelection,
    subtitleSelectionByEpisode:
        subtitleSelectionByEpisode ?? this.subtitleSelectionByEpisode,
    itemAvailability: identical(itemAvailability, _unchanged)
        ? this.itemAvailability
        : itemAvailability as SubtitleAvailability?,
    episodeAvailability: episodeAvailability ?? this.episodeAvailability,
    episodeDetails: episodeDetails ?? this.episodeDetails,
    actionError: identical(actionError, _unchanged)
        ? this.actionError
        : actionError as String?,
  );
}
