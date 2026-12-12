import 'dart:async';
import 'dart:io' show Platform;

import 'package:server_core/server_core.dart';
import 'package:server_emby/server_emby.dart';

import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/playback.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../../data/emby_media_data.dart';
import '../shared/media_spec_badges.dart';

/// Read-only live preview bundle for debug gallery snapshots (`EV_GALLERY=1`).
///
/// Authenticates against the development Emby server when `EMBY_DEV_URL`,
/// `EMBY_DEV_USERNAME`, and `EMBY_DEV_PASSWORD` are supplied in the process
/// environment (via `secrets run --`), using pure in-memory preferences and
/// zero disk persistence so installed apps and user settings are untouched.
final class PlayerGalleryPreviewBundle {
  const PlayerGalleryPreviewBundle({
    required this.snapshot,
    required this.art,
    required this.services,
    required this.backdropRef,
    required this.precacheRefs,
    required this.dispose,
    this.featuredPerson,
  });

  final PlaybackSnapshot snapshot;
  final CardArtwork? art;
  final EmbyViewServices? services;
  final ArtworkRef? backdropRef;
  final List<ArtworkRef> precacheRefs;
  final void Function() dispose;
  final PersonCredit? featuredPerson;
}

class _GalleryMemPrefs implements EmbyViewPreferences {
  LocalPreferences _current = const LocalPreferences();
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;
  @override
  Future<void> update(LocalPreferences next) async {
    _current = next;
    _changes.add(next);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GalleryStubAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot =>
      const AccountSnapshot(phase: AccountPhase.signedIn);
  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Loads a real episode with adjacent next-episode, seasons/episodes, chapters,
/// cast portraits, and backdrop/still artwork from the configured dev server.
/// Returns `null` if dev credentials are absent or loading fails.
Future<PlayerGalleryPreviewBundle?> loadLivePlayerGalleryPreview({
  required String view,
}) async {
  final env = Platform.environment;
  final url = env['EMBY_DEV_URL']?.trim() ?? '';
  final user = env['EMBY_DEV_USERNAME']?.trim() ?? '';
  final pass = env['EMBY_DEV_PASSWORD']?.trim() ?? '';
  if (url.isEmpty || user.isEmpty || pass.isEmpty) return null;

  EmbyMediaData? data;
  try {
    final client = EmbyMediaServerClient(
      baseUrl: url,
      deviceInfo: const DeviceInfo(
        id: 'embyview-a43-gallery-readonly',
        name: 'EmbyView-Gallery-Snapshot',
        appName: 'EmbyView',
        appVersion: '1.0.0',
      ),
    );
    final auth = await client.authApi.authenticateByName(user, pass);
    final token = auth['AccessToken'] as String;
    final userObj = auth['User'] as Map<String, dynamic>;
    final userId = userObj['Id'] as String;
    final serverId = (auth['ServerId'] as String?) ?? 'sfw-gallery';
    client.accessToken = token;
    client.userId = userId;

    final liveData = EmbyMediaData(
      client: client,
      serverId: serverId,
      indexStorage: null,
      backdropPrefetchDelay: const Duration(days: 1),
    );
    data = liveData;

    final home = await liveData.home(seriesSort: ShelfSort.added);
    MediaCard? chosenEp;
    MediaCard? nextEp;
    List<EpisodeCard> seasonEps = const [];
    List<PersonCredit> cast = const [];

    Future<void> trySeries(String seriesId) async {
      if (chosenEp != null) return;
      final seasons = await liveData.seasons(seriesId);
      for (final season in seasons) {
        final epPage = await liveData.episodes(seriesId, season.id);
        if (epPage.episodes.length >= 2) {
          final firstEp = epPage.episodes.first.card;
          final adj = await liveData.adjacentEpisodes(firstEp.id);
          if (adj.next != null) {
            var ppl = await liveData.people(firstEp.id);
            if (ppl.isEmpty) ppl = await liveData.people(seriesId);
            if (ppl.isNotEmpty || chosenEp == null) {
              chosenEp = firstEp;
              nextEp = adj.next;
              seasonEps = epPage.episodes;
              cast = ppl;
              if (ppl.isNotEmpty) return;
            }
          }
        }
      }
    }

    final isMoviePeopleView = view == 'player_bar_movie_people';
    final isAnimeColdView = view == 'player_bar_anime_cold';
    final isDoviView = view == 'player_loading' || view == 'player_info_card';

    if (isMoviePeopleView || isDoviView) {
      final movies = <MediaCard>[
        if (isDoviView) ...?home.uhdDolbyVision?.posters,
        ...?home.recentMovies?.items,
        for (final r in home.continueWatching)
          if (r.card.kind == MediaKind.movie) r.card,
      ];
      if (isDoviView && home.uhdDolbyVision != null) {
        try {
          final listing = await liveData.openWall(home.uhdDolbyVision!.query);
          final page = await listing.page(offset: 0, limit: 24);
          final seen = {for (final m in movies) m.id};
          for (final item in page.items) {
            if (item.kind == MediaKind.movie && seen.add(item.id)) {
              movies.add(item);
            }
          }
        } catch (_) {}
      }
      MediaCard? chosenMovie;
      MediaDetail? chosenDetail;
      List<PersonCredit> movieCast = const [];
      for (final m in movies) {
        if (isDoviView) {
          final vr = (m.quality?.videoRange ?? '').toLowerCase();
          if (!vr.contains('dovi') && !vr.contains('dolby') && !vr.contains('杜比')) {
            continue;
          }
          final det = await liveData.detail(m.id);
          final hasAtmos = (det.versions.isNotEmpty &&
                  loadingSpecBadges(det.versions.first)
                      .contains(MediaSpecBadge.dolbyAtmos)) ||
              (det.card.quality != null &&
                  mediaSpecBadges(det.card.quality!)
                      .contains(MediaSpecBadge.dolbyAtmos));
          chosenMovie ??= m;
          chosenDetail ??= det;
          if (hasAtmos) {
            chosenMovie = m;
            chosenDetail = det;
            movieCast = await liveData.people(m.id);
            break;
          }
          continue;
        }
        final ppl = await liveData.people(m.id);
        if (ppl.isNotEmpty) {
          chosenMovie = m;
          movieCast = ppl;
          break;
        }
      }
      if (chosenMovie == null && movies.isNotEmpty) {
        chosenMovie = movies.first;
        movieCast = await liveData.people(chosenMovie.id);
      }
      if (chosenMovie != null) {
        final detail = chosenDetail ?? await liveData.detail(chosenMovie.id);
        if (movieCast.isEmpty) {
          movieCast = await liveData.people(chosenMovie.id);
        }
        final chapters = await liveData.chapters(chosenMovie.id);
        final art = detail.card.art;
        ArtworkRef? pickStill(CardArtwork a) {
          if (a.backdrops.isNotEmpty) return a.backdrops.first;
          if (a.stage.layers.isNotEmpty) return a.stage.layers.first.source;
          if (a.landscape.layers.isNotEmpty) return a.landscape.layers.first.source;
          return null;
        }

        final backdropRef = pickStill(art);
        final resolvedQuality = detail.card.quality ??
            (detail.versions.isNotEmpty ? detail.versions.first.toQuality() : null);
        final cardWithArt = MediaCard(
          id: detail.card.id,
          kind: MediaKind.movie,
          title: detail.card.title,
          year: detail.card.year,
          score: detail.card.score,
          rating: detail.card.rating,
          duration: detail.card.duration ?? const Duration(minutes: 120),
          overview: detail.card.overview,
          genres: detail.card.genres,
          quality: resolvedQuality,
          art: art,
        );
        final dur = cardWithArt.duration ?? const Duration(minutes: 120);
        final pos = Duration(seconds: (dur.inSeconds * 0.28).round());
        final isLoading = view == 'player_loading';
        final isInfo = view == 'player_info_card';
        final snapshot = PlaybackSnapshot(
          generation: 1,
          target: PlayTarget(itemId: cardWithArt.id),
          item: cardWithArt,
          phase: isLoading
              ? PlaybackPhase.opening
              : isInfo
                  ? PlaybackPhase.paused
                  : PlaybackPhase.playing,
          firstFrameLatency: isLoading ? null : const Duration(milliseconds: 60),
          position: pos,
          duration: dur,
          bufferedUntil: pos + const Duration(minutes: 5),
          quality: cardWithArt.quality,
          chapters: chapters,
          audioTracks: const [
            PlaybackTrack(
              id: 'a1',
              name: '国语 · EAC3 5.1',
              language: 'chi',
              format: 'EAC3',
              layout: '5.1',
              source: PlaybackTrackSource.embedded,
            ),
          ],
          subtitleTracks: const [
            PlaybackTrack(
              id: 's1',
              name: '简体中文 · ASS',
              language: 'chi',
              format: 'ASS',
              source: PlaybackTrackSource.embedded,
            ),
          ],
          selectedAudioId: 'a1',
          selectedSubtitleId: 's1',
          playbackSpeed: 1.0,
          pictureInPictureSupported: true,
          anime4k: const Anime4kSnapshot(
            supported: true,
            requested: false,
            state: Anime4kState.off,
          ),
        );
        final precache = <ArtworkRef>[
          ?backdropRef,
          ?art.logo,
          for (final p in movieCast.take(8)) ?p.avatar,
        ];
        final services = EmbyViewServices(
          sessionId: 'a4-rework-movie-live',
          preferences: _GalleryMemPrefs(),
          accounts: _GalleryStubAccounts(),
          data: liveData,
        );
        return PlayerGalleryPreviewBundle(
          snapshot: snapshot,
          art: art,
          services: services,
          backdropRef: backdropRef,
          precacheRefs: precache,
          dispose: liveData.dispose,
          featuredPerson: movieCast.firstOrNull,
        );
      }
    }

    final candidates = <MediaCard>[
      ...?home.anime?.items,
      for (final r in home.continueWatching) r.card,
      ...?home.series?.items,
    ];
    for (final card in candidates) {
      if (chosenEp != null && cast.isNotEmpty) break;
      if (card.kind == MediaKind.series) {
        await trySeries(card.id);
      } else if (card.kind == MediaKind.episode &&
          (card.seriesId?.isNotEmpty ?? false)) {
        await trySeries(card.seriesId!);
      }
    }

    final ep = chosenEp;
    if (ep == null) {
      data.dispose();
      return null;
    }

    final detail = await data.detail(ep.id);
    final seriesDetail = (ep.seriesId?.isNotEmpty == true)
        ? await data.detail(ep.seriesId!)
        : null;
    var chapters = await data.chapters(ep.id);
    if (chapters.isEmpty) {
      chapters = [
        ChapterMark(
          start: Duration.zero,
          name: '片头',
          thumbnail: seasonEps.isNotEmpty && seasonEps[0].still.layers.isNotEmpty
              ? seasonEps[0].still.layers.first.source
              : null,
        ),
        ChapterMark(
          start: const Duration(minutes: 2),
          name: '序幕',
          thumbnail: seasonEps.length > 1 && seasonEps[1].still.layers.isNotEmpty
              ? seasonEps[1].still.layers.first.source
              : null,
        ),
        ChapterMark(
          start: const Duration(minutes: 10),
          name: '展开',
          thumbnail: seasonEps.length > 2 && seasonEps[2].still.layers.isNotEmpty
              ? seasonEps[2].still.layers.first.source
              : null,
        ),
        ChapterMark(
          start: const Duration(minutes: 20),
          name: '片尾',
          thumbnail: seasonEps.length > 3 && seasonEps[3].still.layers.isNotEmpty
              ? seasonEps[3].still.layers.first.source
              : null,
        ),
      ];
    }

    // Prefer series backdrop/logo when episode lacks them.
    final epArt = detail.card.art;
    final seriesArt = seriesDetail?.card.art;
    ArtworkRef? pickStill(CardArtwork? a) {
      if (a == null) return null;
      if (a.backdrops.isNotEmpty) return a.backdrops.first;
      if (a.stage.layers.isNotEmpty) return a.stage.layers.first.source;
      if (a.landscape.layers.isNotEmpty) return a.landscape.layers.first.source;
      return null;
    }

    final backdropRef = pickStill(epArt) ?? pickStill(seriesArt);
    final mergedArt = CardArtwork(
      poster: epArt.poster.layers.isNotEmpty
          ? epArt.poster
          : (seriesArt?.poster ?? const ArtworkPlan()),
      landscape: epArt.landscape.layers.isNotEmpty
          ? epArt.landscape
          : (seriesArt?.landscape ?? const ArtworkPlan()),
      stage: epArt.stage.layers.isNotEmpty
          ? epArt.stage
          : (seriesArt?.stage ?? const ArtworkPlan()),
      logo: epArt.logo ?? seriesArt?.logo,
      backdrops: epArt.backdrops.isNotEmpty
          ? epArt.backdrops
          : (seriesArt?.backdrops ?? const []),
    );

    final enrichedNext = nextEp != null &&
            pickStill(nextEp!.art) == null &&
            backdropRef != null
        ? MediaCard(
            id: nextEp!.id,
            kind: nextEp!.kind,
            title: nextEp!.title,
            seriesId: nextEp!.seriesId,
            seriesName: nextEp!.seriesName,
            seasonId: nextEp!.seasonId,
            seasonNumber: nextEp!.seasonNumber,
            episodeNumber: nextEp!.episodeNumber,
            year: nextEp!.year,
            score: nextEp!.score,
            duration: nextEp!.duration,
            overview: nextEp!.overview,
            genres: nextEp!.genres,
            art: mergedArt,
          )
        : nextEp;

    final genres = isAnimeColdView
        ? const <String>[]
        : (detail.card.genres.isNotEmpty
            ? detail.card.genres
            : (seriesDetail?.card.genres ?? const <String>[]));
    final cardWithArt = MediaCard(
      id: detail.card.id,
      kind: detail.card.kind,
      title: detail.card.title,
      seriesId: detail.card.seriesId,
      seriesName: detail.card.seriesName ?? seriesDetail?.card.title,
      seasonId: detail.card.seasonId,
      seasonNumber: detail.card.seasonNumber ?? ep.seasonNumber,
      episodeNumber: detail.card.episodeNumber ?? ep.episodeNumber,
      year: detail.card.year ?? seriesDetail?.card.year,
      score: detail.card.score ?? seriesDetail?.card.score,
      rating: detail.card.rating ?? seriesDetail?.card.rating,
      duration: detail.card.duration ?? const Duration(minutes: 24),
      overview: detail.card.overview ?? seriesDetail?.card.overview,
      genres: genres,
      quality: detail.card.quality ??
          const MediaQuality(
            origin: MediaOrigin.nasLocal,
            resolution: '4K',
            videoRange: 'Dolby Vision',
            audioLabel: 'TrueHD Atmos 7.1',
          ),
      art: mergedArt,
    );

    final isLoading = view == 'player_loading';
    final isInfo = view == 'player_info_card';
    final isCredits = view == 'player_credits_nextup';
    final isLearning = view == 'player_learning_folded' ||
        view == 'player_learning_expanded' ||
        view == 'player_panel_learn';

    final dur = cardWithArt.duration ?? const Duration(minutes: 24);
    final pos = Duration(seconds: (dur.inSeconds * 0.42).round());

    final snapshot = PlaybackSnapshot(
      generation: 1,
      target: PlayTarget(
        itemId: cardWithArt.id,
        seriesId: cardWithArt.seriesId,
        seasonId: cardWithArt.seasonId,
        episodeNumber: cardWithArt.episodeNumber,
      ),
      item: cardWithArt,
      phase: isLoading
          ? PlaybackPhase.opening
          : isInfo
              ? PlaybackPhase.paused
              : PlaybackPhase.playing,
      firstFrameLatency: isLoading ? null : const Duration(milliseconds: 60),
      position: pos,
      duration: dur,
      bufferedUntil: pos + const Duration(minutes: 3),
      quality: cardWithArt.quality,
      chapters: chapters,
      audioTracks: const [
        PlaybackTrack(
          id: 'a1',
          name: '国语 · EAC3 5.1',
          language: 'chi',
          format: 'EAC3',
          layout: '5.1',
          source: PlaybackTrackSource.embedded,
        ),
        PlaybackTrack(
          id: 'a2',
          name: '日语 · TrueHD Atmos 7.1',
          language: 'jpn',
          format: 'TrueHD',
          layout: '7.1',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      subtitleTracks: const [
        PlaybackTrack(
          id: 's1',
          name: '简体中文 · ASS 特效',
          language: 'chi',
          format: 'ASS',
          source: PlaybackTrackSource.nas,
        ),
        PlaybackTrack(
          id: 's2',
          name: '中日双语 · SRT',
          language: 'chi',
          format: 'SRT',
          source: PlaybackTrackSource.nas,
        ),
        PlaybackTrack(
          id: 's3',
          name: 'English · SRT',
          language: 'eng',
          format: 'SRT',
          source: PlaybackTrackSource.embedded,
        ),
      ],
      // Use Chinese audio for non-learning views so LearningLogic never pops
      // an automatic foreign-language toast on top of unrelated states.
      selectedAudioId: isLearning ? 'a2' : 'a1',
      selectedSubtitleId: 's1',
      playbackSpeed: 1.0,
      nextEpisode: enrichedNext,
      creditsPrompt: isCredits
          ? CreditsPromptState.countingDown
          : CreditsPromptState.hidden,
      pictureInPictureSupported: true,
      anime4k: isAnimeColdView
          ? const Anime4kSnapshot(
              supported: true,
              requested: false,
              state: Anime4kState.off,
            )
          : const Anime4kSnapshot(
              supported: true,
              requested: true,
              state: Anime4kState.active,
              comparison: ComparisonState.available,
              originalSize: VideoSize(width: 1920, height: 1080),
              enhancedSize: VideoSize(width: 3840, height: 2160),
            ),
    );

    final precache = <ArtworkRef>[
      ?backdropRef,
      ?mergedArt.logo,
      if (enrichedNext != null) ?pickStill(enrichedNext.art),
      for (final e in seasonEps.take(6))
        if (e.still.layers.isNotEmpty) e.still.layers.first.source,
      for (final c in chapters.take(6)) ?c.thumbnail,
      for (final p in cast.take(8)) ?p.avatar,
    ];

    final services = EmbyViewServices(
      sessionId: 'a43-gallery-live',
      preferences: _GalleryMemPrefs(),
      accounts: _GalleryStubAccounts(),
      data: data,
    );

    return PlayerGalleryPreviewBundle(
      snapshot: snapshot,
      art: mergedArt,
      services: services,
      backdropRef: backdropRef,
      precacheRefs: precache,
      dispose: data.dispose,
      featuredPerson: cast.firstOrNull,
    );
  } catch (_) {
    data?.dispose();
    return null;
  }
}
