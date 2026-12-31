import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/playback/playback_failure.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:moonfin/playback/aether_backend.dart';
import 'package:moonfin/ui/widgets/aether_video_view.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/logic/learning/learning_logic.dart';
import 'package:moonfin/embyview/logic/player/player_titles_logic.dart';
import 'package:moonfin/embyview/logic/wall/wall_logic.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/playback/moonfin_playback.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/player/player_flow_logic.dart';
import 'package:moonfin/embyview/playback/native_playback.dart';
import 'package:moonfin/embyview/playback/playback_subtitle_input.dart';
import 'package:moonfin/embyview/playback/source_resolution.dart';
import 'package:moonfin/embyview/subtitles/ai/subtitle_ai.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_document.dart';
import 'package:moonfin/embyview/subtitles/sources/subtitle_sources.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_store.dart';
import 'package:moonfin/embyview/subtitles/store/local_media_directory.dart';
import 'package:moonfin/embyview/subtitles/subtitle_panel.dart';

class _Backend extends PlayerBackend implements AetherBackend {
  final errors = StreamController<Map<String, dynamic>>.broadcast();
  final urls = <String>[];
  final starts = <Duration>[];
  final seeks = <Duration>[];
  final positions = StreamController<Duration>.broadcast();
  final durations = StreamController<Duration>.broadcast();
  final completed = StreamController<bool>.broadcast();
  bool emitPositions = false;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<Duration> get durationStream => durations.stream;
  @override
  Stream<bool> get completedStream => completed.stream;
  final subtitlePicks = <(int, String?)>[];
  final secondaryPicks = <(int?, String?)>[];
  final secondaryOpenSelections = <Object?>[];
  @override
  Future<void> setSecondarySubtitle({String? url, String? codec, String? language, int? embeddedTrackId}) async {
    secondaryPicks.add((embeddedTrackId, url));
  }

  int? refusedExternal;
  Completer<void>? reopenedExternalWait, releaseReopenedExternal;
  @override
  Future<void> waitForEmbeddedSubtitleCount(int count) async {
    if (urls.length > 1 && releaseReopenedExternal != null) {
      if (reopenedExternalWait?.isCompleted == false) reopenedExternalWait!.complete();
      await releaseReopenedExternal!.future;
    }
  }
  @override
  Future<void> seekTo(Duration position) async { seeks.add(position); at = position; if (emitPositions) positions.add(position); }
  @override
  Future<void> addExternalSubtitle(String url, {String? title, String? language, String? codec}) async {
    if (refusedExternal != null && url.contains('/Subtitles/$refusedExternal/')) throw StateError('registration failed');
  }
  bool failOpen = false, playing = false, runtimeTracks = true;
  bool failDisableSubtitle = false, failSelectSubtitle = false;
  int subtitleDisables = 0;
  Completer<void>? subtitleDisableGate, subtitleSelectGate;
  int asyncFailureOpens = 0;
  Map<String, dynamic> openErrorEvent = {'event': 'error', 'status': 403};
  Completer<void>? stopping, releaseStop, opening, releaseOpen;
  Duration at = Duration.zero;
  @override
  bool get nativelyHandlesStartPosition => true;
  @override
  bool get requiresStartupMediaReadyCheck => false;
  @override
  Stream<Map<String, dynamic>> get errorStream => errors.stream;
  @override
  dynamic noSuchMethod(Invocation call) => switch (call.memberName) {
    #position => at,
    #duration => const Duration(minutes: 30),
    #buffer => Duration.zero,
    #downloadSpeedBytesPerSec => null,
    #isPlaying || #playWhenReady => playing,
    #isBuffering || #isSubtitleLoading => false,
    #playbackSpeed => 1.0,
    #supportsRuntimeTrackSelection => runtimeTracks,
    #canRenderBitmapSubtitles => true,
    #bufferStream => const Stream<Duration>.empty(),
    #downloadSpeedStream => const Stream<int?>.empty(),
    #playingStream || #bufferingStream || #subtitleLoadingStream => const Stream<bool>.empty(),
    #remoteCommandStream => const Stream<Map<String, dynamic>>.empty(),
    #getDeviceProfile => <String, dynamic>{},
    #waitForTracksReady ||
    #waitForEmbeddedSubtitleCount ||
    #setAudioTrack ||
    #setSubtitleRendererMode ||
    #setVolume ||
    #setRepeatMode => Future<void>.value(),
    _ => throw UnimplementedError('${call.memberName}'),
  };
  @override
  Future<void> disableSubtitleTrack() async {
    await subtitleDisableGate?.future;
    subtitleDisables++;
    if (failDisableSubtitle) throw StateError('disable failed');
  }

  @override
  Future<void> setSubtitleTrack(
    int index, {
    bool isBitmapSubtitle = false,
    String? subtitleCodec,
    bool isExternalSubtitle = false,
    String? externalSubtitleUrl,
  }) async {
    await subtitleSelectGate?.future;
    if (failSelectSubtitle) throw StateError('select failed');
    subtitlePicks.add((index, externalSubtitleUrl));
  }
  @override
  Future<void> play(dynamic item, {Duration startPosition = Duration.zero}) async {
    urls.add(item['url'] as String);
    secondaryOpenSelections.add(item['secondarySubtitleTrackId'] ?? item['secondarySubtitleUrl']);
    starts.add(startPosition);
    if (failOpen) throw TimeoutException('opening');
    if (opening?.isCompleted == false) opening!.complete();
    await releaseOpen?.future;
    at = startPosition;
    playing = item['autoPlay'] != false;
    if (urls.length <= asyncFailureOpens) {
      errors.add(openErrorEvent);
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<void> stop() async {
    if (stopping?.isCompleted == false) stopping!.complete();
    await releaseStop?.future;
    playing = false;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> resume() async {
    playing = true;
  }

  @override
  void dispose() {
    errors.close();
    positions.close();
  }
}

class _Native extends Fake implements EmbyViewNativePlayback {
  _Native(this.backend);
  Object? insetError;
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {
    if (insetError case final error?) throw error;
  }

  @override
  final AetherBackend backend;
  final events = StreamController<NativePlaybackSnapshot>.broadcast();
  int generation = 0;
  @override
  NativePlaybackSnapshot get snapshot => NativePlaybackSnapshot(sourceGeneration: generation);
  final outputSelections = <String>[];
  int outputSettings = 0;
  @override
  Future<void> selectAudioOutput(String deviceId) async => outputSelections.add(deviceId);
  @override
  Future<void> openAudioOutputSettings() async { outputSettings++; }

  final animeOptions = <bool>[];
  final externalLoads = <(int, String, bool)>[];
  Completer<void>? selecting, selectGate;
  String? failingSelectionUrl;
  bool failUnselectedLoad = false;
  @override
  Future<void> loadExternalSubtitle(
    String url, {
    String? title,
    String? language,
    String? codec,
    int? sourceGeneration,
    bool select = true,
  }) async {
    expect(sourceGeneration, generation);
    externalLoads.add((sourceGeneration!, url, select));
    if (!select && failUnselectedLoad) {
      throw StateError('播放源已变更或尚未就绪');
    }
    if (select) {
      if (selecting?.isCompleted == false) selecting!.complete();
      await selectGate?.future;
      if (url == failingSelectionUrl) throw NativeSubtitleSelectionFailed();
    }
  }

  @override
  Future<void> supersedeExternalSubtitleSelection() async {}
  @override
  Widget videoSurface({Key? key, required VideoZoomMode zoomMode}) => AetherVideoView(
    key: key, zoomMode: switch (zoomMode) {
      VideoZoomMode.fit => 'fit', VideoZoomMode.stretch => 'stretch', _ => 'autoCrop',
    });
  final mounted = <String>{};
  bool mountSidecars = false;
  @override
  bool hasMountedSubtitle(String url) => !mountSidecars || mounted.contains(url);
  @override
  void stageAdditionalSubtitles(List<NativeSidecar> subtitles) => mounted.addAll(subtitles.map((s) => s.url));
  @override
  bool get fullscreenSupported => false;
  @override
  bool get fullscreen => false;
  @override
  Stream<bool> get fullscreenChanges => const Stream.empty();
  @override
  Stream<Map<String, dynamic>> get remoteCommands => const Stream.empty();
  @override
  Future<void> restoreDisplayMode() async { restores++; }
  int restores = 0;
  final frameRateRequests = <(FrameRateMode, double?)>[];
  @override
  Future<void> setFrameRateMode(FrameRateMode mode, {double? sourceFps}) async {
    frameRateRequests.add((mode, sourceFps));
  }
  @override
  Stream<NativePlaybackSnapshot> get changes => events.stream;
  @override
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})> get subtitleCues =>
      const Stream.empty();
  final learningCaptureRequests = <(int, bool, bool)>[];
  @override
  Future<void> setLearningSubtitleCapture({
    required bool enabled,
    required bool hideNative,
  }) async { learningCaptureRequests.add((generation, enabled, hideNative)); }
  @override
  void configureNextSource({required int sourceGeneration, int? sessionCacheByteBudget, bool anime4k = false}) {
    generation = sourceGeneration;
    animeOptions.add(anime4k);
  }
}

class _CueNative extends _Native {
  _CueNative(super.backend);
  final cues = StreamController<({int sourceGeneration, LiveNativeSubtitleCue? cue})>.broadcast();
  @override
  Stream<({int sourceGeneration, LiveNativeSubtitleCue? cue})> get subtitleCues => cues.stream;
}

class _Audio extends Fake implements NativePlaybackAudioInput {
  int stops = 0;
  @override
  Future<void> stop() async {
    stops++;
  }
}

class _Items extends Fake implements ItemsApi {
  Completer<Map<String, dynamic>>? gate;
  final metadata = <String, Map<String, dynamic>>{};
  List<Map<String, dynamic>> episodes = [];
  bool failEpisodes = false;
  final segments = <String, Future<List<Map<String, dynamic>>>>{};
  @override
  Future<List<Map<String, dynamic>>> getMediaSegments(String itemId) async =>
      segments[itemId] ?? const [];
  @override
  Future<Map<String, dynamic>> getEpisodes(String seriesId, {String? seasonId, String? fields}) async =>
      failEpisodes ? throw StateError('episode list unavailable') : {'Items': episodes};

  @override
  Future<Map<String, dynamic>> getItems({
    bool? serverWide,
    String? parentId,
    List<String>? ids,
    List<String>? includeItemTypes,
    List<String>? excludeItemTypes,
    String? sortBy,
    String? sortOrder,
    int? startIndex,
    int? limit,
    bool? recursive,
    String? searchTerm,
    String? fields,
    List<String>? personIds,
    List<String>? artistIds,
    List<String>? filters,
    List<String>? seriesStatus,
    String? nameStartsWith,
    String? nameLessThan,
    List<String>? genreIds,
    List<String>? genres,
    bool? isFavorite,
    bool? collapseBoxSetItems,
    bool? enableTotalRecordCount,
    String? enableImageTypes,
    int? imageTypeLimit,
    List<String>? tags,
    List<String>? studios,
    DateTime? minPremiereDate,
    String? maxOfficialRating,
    bool? hasParentalRating,
    String? anyProviderIdEquals,
    List<String>? officialRatings,
    List<int>? years,
    List<String>? videoTypes,
    List<String>? audioLanguages,
    List<String>? subtitleLanguages,
    bool? hasSubtitles,
    bool? hasTrailer,
    bool? hasSpecialFeature,
    bool? hasThemeSong,
    bool? hasThemeVideo,
    bool? isHd,
    bool? is4K,
    bool? is3D,
    bool? enableUserData,
  }) async {
    final out = <Map<String, dynamic>>[];
    for (final id in ids ?? const <String>[]) {
      out.add(await getItem(id));
    }
    return {'Items': out, 'TotalRecordCount': out.length};
  }

  int reads = 0;
  @override
  Future<Map<String, dynamic>> getItem(String id, {String? mediaSourceId, String? fields}) async {
    reads++;
    return gate?.future ??
        {
          'Id': id,
          'Type': 'Movie',
          'Name': id,
          'Path': '/library/$id.strm',
          'RunTimeTicks': 18000000000,
          'MediaSources': [
            {'Id': 'source', 'Path': 'https://redirect.test/video'},
          ],
          ...?metadata[id],
        };
  }
}

class _PlaybackApi extends Fake implements PlaybackApi {
  _PlaybackApi(this.baseUrl);
  final String Function() baseUrl;
  final starts = <Map<String, dynamic>>[];
  final stops = <Map<String, dynamic>>[];
  final progresses = <Map<String, dynamic>>[];
  Completer<void>? stopGate;
  Completer<void>? progressGate;
  Completer<void>? compensationStopGate;
  int? compensationStopNumber;
  String? Function()? currentUser;
  final stopUsers = <String?>[];
  Map<String, dynamic> sourcePatch = {};
  Object? playbackInfoError;
  Map<String, dynamic> audio = {'Type': 'Audio', 'Index': 1, 'Language': 'jpn'};
  List<Map<String, dynamic>> subtitles = [];
  List<Map<String, dynamic>>? streamsOverride;
    final requestedMediaSourceIds = <String?>[];
    List<Map<String, dynamic>>? mediaSourcesOverride;
    @override
    Future<Map<String, dynamic>> getPlaybackInfo(
      String itemId, {
      Map<String, dynamic>? requestBody,
      String? userId,
      int? startTimeTicks,
      bool waitForMediaProbe = false,
    }) async {
      requestedMediaSourceIds.add(requestBody?['MediaSourceId'] as String?);
      if (playbackInfoError != null) throw playbackInfoError!;
      return {
        'PlaySessionId': 'session-$itemId',
        'MediaSources': mediaSourcesOverride ??
            [
              {
                'Id': 'source',
                'Path': 'https://redirect.test/video',
                'IsRemote': true,
                'Protocol': 'Http',
                'SupportsDirectPlay': true,
                ...sourcePatch,
                'MediaStreams': streamsOverride ??
                    [
                      {'Type': 'Video', 'Index': 0, 'Width': 1920},
                      audio,
                      ...subtitles,
                    ],
              },
            ],
      };
    }
  @override
  String getStreamUrl(
    String itemId, {
    String? mediaSourceId,
    String? audioStreamIndex,
    String? subtitleStreamIndex,
    String? liveStreamId,
  }) => '${baseUrl()}/Videos/$itemId/stream?Static=true';

  @override
  Future<void> reportPlaybackStart(Map<String, dynamic> info) async {
    starts.add(info);
  }

  @override
  Future<void> reportPlaybackProgress(Map<String, dynamic> info) async {
    progresses.add(info);
    await progressGate?.future;
  }

  @override
  Future<void> reportPlaybackStopped(Map<String, dynamic> info) async {
    stops.add(info);
    stopUsers.add(currentUser?.call());
    await (stops.length == compensationStopNumber ? compensationStopGate : stopGate)?.future;
  }
}

class _Client extends Fake implements MediaServerClient {
  @override
  String baseUrl = 'https://emby.test';
  @override
  String? userId = 'sfw';
  @override
  String? accessToken = 'secret';
  @override
  final _Items itemsApi = _Items();
  @override
  late final _PlaybackApi playbackApi = _PlaybackApi(() => baseUrl);
  @override
  TrickplayApi? get trickplayApi => null;
}

class _OriginalResolver extends MediaStreamResolver {
  int calls = 0;
  @override
  Future<StreamResolutionResult> resolve(
    dynamic mediaItem, {
    Map<String, dynamic>? deviceProfile,
    int? maxStreamingBitrate,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? startTimeTicks,
    String? mediaSourceId,
    bool enableDirectPlay = true,
    bool enableDirectStream = true,
    bool enableTranscoding = true,
  }) async => StreamResolutionResult(
    streamUrl: 'https://cdn.test/${++calls}',
    mediaSourceId: 's',
    playSessionId: 'session-$calls',
    playMethod: StreamPlayMethod.directPlay,
  );
}

class _RecordingDiagnosticsLog extends EvDiagnosticsLog {
  final lines = <String>[];

  @override
  void record(String category, String event, {
    String level = 'INFO',
    Map<String, Object?>? details,
    Object? error,
  }) {
    lines.add('$level [$category] $event $details $error');
  }
}

class _AdjacentData extends Fake implements EmbyViewData, AdjacentEpisodeSource {
  final calls = <String>[];
  final results = <String, Future<AdjacentEpisodes>>{};
  @override
  Future<AdjacentEpisodes> adjacentEpisodes(String episodeId) {
    calls.add(episodeId);
    return results[episodeId] ?? Future.value(AdjacentEpisodes(current:
      MediaCard(id: episodeId, kind: MediaKind.episode, title: episodeId, seriesId: 'series')));
  }
}

class _Zone extends Fake implements EmbyViewData, TitleWallSource, OrderedWallListing {
  static const WallQuery query = (
    scope: WallScope.zone('movies'), sort: WallSort.title, sortOrder: null,
    watched: WatchFilter.all, genreId: null, years: null, technology: null,
  );
  final cards = [
    for (final id in ['movie-a', 'movie-b', 'movie-c'])
      MediaCard(id: id, title: id, kind: MediaKind.movie),
  ];
  @override
  Future<WallQuery?> titleWallFor(String itemId) async => query;
  @override
  Future<WallListing> openWall(WallQuery query) async => this;
  @override
  Future<WallFacets> wallFacets(WallQuery query) async => const WallFacets();
  @override
  WallInfo get info => WallInfo(total: cards.length, letterOffsets: const {});
  @override
  int? indexOf(String itemId) {
    final index = cards.indexWhere((card) => card.id == itemId);
    return index < 0 ? null : index;
  }
  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async =>
      Page(items: cards.skip(offset).take(limit).toList(), total: cards.length);
}

class _Accounts extends Fake implements EmbyViewAccounts {}
class _Prefs extends Fake implements EmbyViewPreferences {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('subtitle inset acknowledgement fails when native layout fails', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: _Client(), native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/video')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    const margins = EdgeInsets.only(left: 1260);
    final error = PlatformException(code: 'INJECTED');
    native.insetError = error;
    await expectLater(session.setSubtitleSafeInsets(margins), throwsA(same(error)));
    native.insetError = null;
    await session.setSubtitleSafeInsets(margins);
  });

  for (final route in ['collection', 'zone', 'explicit pick', 'failed pick']) {
    test('natural end with three zone films and a two-film collection: $route', () async {
      final backend = _Backend();
      final client = _Client();
      var now = DateTime.utc(2026);
      final manager = PlaybackManager()..setBackend(backend);
      manager.clock = () => now;
      final native = _Native(backend);
      final adapter = MoonfinPlaybackAdapter(
        manager: manager, client: client, native: native, audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(
          request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/video')),
        ),
      );
      final services = EmbyViewServices(preferences: _Prefs(), accounts: _Accounts(), data: _Zone());
      final wall = WallLogic(services: services, initialQuery: _Zone.query);
      await wall.reload();
      await pumpEventQueue();
      final titles = PlayerTitlesLogic(services: services, wall: route == 'zone' ? wall : null);
      addTearDown(() async {
        titles.dispose();
        wall.dispose();
        await adapter.dispose();
        await native.events.close();
        manager.dispose();
      });
      final session = adapter.open(route == 'zone'
          ? wall.playTargetAt(0)!
          : const PlayTarget(itemId: 'movie-a', queueItemIds: ['movie-a', 'movie-b']));
      titles.attach(session);
      Future<void> firstFrame() async {
        await pumpEventQueue(times: 30);
        native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation, firstFrame: true));
        await pumpEventQueue(times: 30);
        expect(session.snapshot.firstFrameLatency, isNotNull);
      }
      Future<void> finish() async {
        backend.durations.add(const Duration(minutes: 30));
        backend.at = const Duration(minutes: 30);
        backend.positions.add(backend.at);
        await pumpEventQueue(times: 10);
        now = now.add(const Duration(minutes: 30));
        backend.completed.add(true);
        await pumpEventQueue(times: 50);
      }
      await firstFrame();
      expect(titles.wall!.cardAt(2)!.id, 'movie-c');
      expect(titles.ownsOrder, route == 'zone');
      expect(session.snapshot.nextEpisode?.id, 'movie-b');
      if (route == 'failed pick') {
        backend.failOpen = true;
        await titles.play(titles.wall!.playTargetAt(1)!, 1);
        await pumpEventQueue(times: 50);
        expect(backend.urls.length, greaterThan(1));
        expect(session.snapshot.item?.id, 'movie-b');
        expect(session.snapshot.phase, PlaybackPhase.failed);
        expect(session.snapshot.firstFrameLatency, isNull);
        expect(titles.ownsOrder, isFalse);
        expect(titles.switching, isFalse);
        expect(titles.next, isNull);
        expect(session.snapshot.nextEpisode, isNull);
        expect(session.snapshot.target.queueItemIds, ['movie-a', 'movie-b']);
        expect(manager.queueService.items.map((row) => row['Id']), ['movie-a', 'movie-b']);
        expect(client.playbackApi.starts.map((s) => s['ItemId']), ['movie-a']);
        // A late native frame from the failed open is not a successful pick.
        native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation, firstFrame: true));
        await pumpEventQueue();
        expect(titles.ownsOrder, isFalse);
        expect(titles.next, isNull);
        backend.failOpen = false;
        await titles.step(1);
        await pumpEventQueue(times: 40);
        expect(session.snapshot.item?.id, 'movie-b');
        expect(client.playbackApi.starts.map((s) => s['ItemId']), ['movie-a']);
        await session.retryOpen();
        await firstFrame();
        expect(session.snapshot.item?.id, 'movie-b');
        expect(titles.ownsOrder, isFalse);
        expect(session.snapshot.nextEpisode, isNull);
        expect(manager.queueService.items.map((row) => row['Id']), ['movie-a', 'movie-b']);
        await finish();
        expect(session.snapshot.phase, PlaybackPhase.ended);
        expect(client.playbackApi.starts.map((s) => s['ItemId']), ['movie-a', 'movie-b']);
        return;
      }
      if (route == 'explicit pick') {
        expect(await titles.play(titles.wall!.playTargetAt(1)!, 1), isNull);
        await pumpEventQueue();
        expect(session.snapshot.firstFrameLatency, isNull);
        expect(titles.ownsOrder, isFalse);
        expect(titles.next, isNull);
      } else {
        await finish();
      }
      await firstFrame();
      expect(session.snapshot.item?.id, 'movie-b');
      expect(titles.ownsOrder, route != 'collection');
      expect(session.snapshot.nextEpisode?.id, route == 'collection' ? null : 'movie-c');
      await finish();
      expect(client.playbackApi.starts.map((s) => s['ItemId']),
          ['movie-a', 'movie-b', if (route != 'collection') 'movie-c']);
      expect(client.playbackApi.stops.map((s) => s['ItemId']), ['movie-a', 'movie-b']);
      if (route == 'collection') expect(session.snapshot.phase, PlaybackPhase.ended);
    });
  }

  test('native dialogue queued before a seek cannot confirm the pair at the new position', () async {
    final backend = _Backend()..emitPositions = true;
    final manager = PlaybackManager()..setBackend(backend);
    final native = _CueNative(backend);
    final client = _Client();
    client.playbackApi.subtitles = [
      {'Type': 'Subtitle', 'Index': 2, 'Codec': 'subrip', 'Language': 'eng'},
      {'Type': 'Subtitle', 'Index': 5, 'Codec': 'webvtt', 'Language': 'zh'},
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/video')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.cues.close();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation, firstFrame: true));
    await pumpEventQueue();
    final generation = session.snapshot.generation;
    await session.selectSubtitle('$generation:2');
    await session.seek(const Duration(seconds: 11));
    await pumpEventQueue();
    final learning = LearningLogic(session: session, initialEnabled: true);
    addTearDown(learning.dispose);
    final confirmations = <int>{};
    learning.addListener(() {
      if (learning.state.notice?.contains('已自动组合') == true) {
        confirmations.add(session.snapshot.position.inSeconds);
      }
    });
    await pumpEventQueue(times: 30);
    expect(session.snapshot.secondarySubtitleId, '$generation:5');
    expect(session.snapshot.position.inSeconds, 11);
    void emit(int start) => native.cues.add((
      sourceGeneration: native.generation,
      cue: LiveNativeSubtitleCue(
        id: 'line-$start', start: Duration(seconds: start), end: Duration(seconds: start + 4),
        primaryText: 'Line $start', secondaryText: '台词 $start',
      ),
    ));
    emit(10);
    await session.seek(const Duration(seconds: 85));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.position.inSeconds, 85);
    expect(confirmations, isEmpty);
    emit(84);
    await pumpEventQueue();
    expect(confirmations, {85});
  });

  test('real movie collection session advances A to B through player flow and ends without a next item', () async {
    final backend = _Backend();
    final client = _Client();
    var now = DateTime.utc(2026);
    final manager = PlaybackManager()..setBackend(backend);
    manager.clock = () => now;
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/video')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(
      const PlayTarget(itemId: 'movie-a', queueItemIds: ['movie-a', 'movie-b']),
    );
    await pumpEventQueue(times: 30);
    expect(session.snapshot.item?.kind, MediaKind.movie);
    expect(session.snapshot.nextEpisode?.id, 'movie-b');
    expect(session.snapshot.nextEpisode?.kind, MediaKind.movie);
    expect(manager.queueService.length, 2);

    final flow = PlayerFlowLogic(session: session);
    addTearDown(flow.dispose);
    await flow.playNext();
    await pumpEventQueue(times: 30);
    expect(session.snapshot.target.itemId, 'movie-b');
    expect(session.snapshot.item?.id, 'movie-b');
    expect(session.snapshot.target.queueItemIds, ['movie-a', 'movie-b']);
    expect(session.snapshot.nextEpisode, isNull);
    expect(client.playbackApi.starts.map((s) => s['ItemId']), ['movie-a', 'movie-b']);
    expect(client.playbackApi.stops, hasLength(1));
    expect(client.playbackApi.stops.single['ItemId'], 'movie-a');
    expect(backend.urls, hasLength(2));

    await flow.playNext();
    expect(client.playbackApi.starts, hasLength(2));
    expect(client.playbackApi.stops, hasLength(1));
    expect(backend.urls, hasLength(2));

    backend.durations.add(const Duration(minutes: 30));
    backend.at = const Duration(minutes: 30);
    backend.positions.add(backend.at);
    await pumpEventQueue(times: 10);
    now = now.add(const Duration(minutes: 30));
    backend.completed.add(true);
    await pumpEventQueue(times: 40);
    expect(client.playbackApi.starts, hasLength(2));
    expect(client.playbackApi.stops.last['ItemId'], 'movie-b');
    expect(backend.urls, hasLength(2));
  });

  test('a wall version without a runtime reports the version that plays, so it is not marked watched', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['wall'] = {
      'RunTimeTicks': null,
      'MediaSources': [
        {'Id': 'mediasource_full', 'ItemId': 'full', 'RunTimeTicks': 18000000000},
        {'Id': 'mediasource_wall', 'ItemId': 'wall'},
      ],
    };
    client.playbackApi.sourcePatch = {'Id': 'mediasource_full'};
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'wall'));
    await pumpEventQueue(times: 30);
    backend.at = const Duration(minutes: 1);
    session.setVolume(40);
    await pumpEventQueue(times: 30);
    await session.close();
    final api = client.playbackApi;
    for (final reports in [api.starts, api.progresses, api.stops]) {
      expect(reports, isNotEmpty);
      expect(reports.map((r) => r['ItemId']), everyElement('full'));
      expect(reports.map((r) => r['MediaSourceId']), everyElement('mediasource_full'));
    }
    expect(api.stops.last['PositionTicks'], 600000000);
    expect(session.snapshot.target.itemId, 'wall', reason: 'the page stays on the title it was opened from');
  });

  test('playTitle moves on inside the session, the last call wins, and nothing is marked watched', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    for (final id in ['a', 'b', 'c', 'd']) {
      client.itemsApi.metadata[id] = {
        'Type': 'Movie',
        if (id == 'c') 'UserData': {'PlaybackPositionTicks': 6000000000},
      };
    }
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'a'));
    await pumpEventQueue(times: 30);
    final titles = session as PlaybackTitleControl;

    // Away and straight back: the running title is not reopened.
    unawaited(titles.playTitle(const PlayTarget(itemId: 'b')));
    await titles.playTitle(const PlayTarget(itemId: 'a'));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.target.itemId, 'a');
    expect(backend.urls, hasLength(1));

    backend.at = const Duration(minutes: 1);
    unawaited(titles.playTitle(const PlayTarget(itemId: 'b')));
    await titles.playTitle(const PlayTarget(itemId: 'c'));
    await pumpEventQueue(times: 40);
    expect(session.snapshot.target.itemId, 'c');

    // What follows can change while the title plays, without touching it.
    unawaited(titles.queueTitles('c', ['d', 'a']));
    await titles.queueTitles('c', ['a', 'b']);
    await pumpEventQueue(times: 40);
    expect(session.snapshot.target.itemId, 'c');
    expect(session.snapshot.nextEpisode?.id, 'a');
    expect(manager.queueService.items.skip(manager.queueService.currentIndex + 1).map((i) => (i as Map)['Id']), ['a', 'b']);
    // A title taken off the list goes at once, while the rest is still loading.
    final slow = client.itemsApi.gate = Completer<Map<String, dynamic>>();
    final refill = titles.queueTitles('c', ['b', 'e']);
    expect(manager.queueService.peekNext?['Id'], 'b');
    slow.completeError(StateError('offline'));
    await expectLater(refill, throwsStateError);
    expect(manager.queueService.peekNext?['Id'], 'b');
    client.itemsApi.gate = null;
    await titles.queueTitles('c', ['a', 'b']);
    await pumpEventQueue(times: 40);
    await titles.queueTitles('a', ['d']);
    expect(session.snapshot.nextEpisode?.id, 'a', reason: 'meant for a title no longer playing');
    expect(client.playbackApi.starts.map((s) => s['ItemId']), ['a', 'c']);
    expect(client.playbackApi.stops.single['ItemId'], 'a');
    expect(client.playbackApi.stops.single['PositionTicks'], 600000000, reason: 'left where it was, not at its end');
    expect(backend.starts.last, const Duration(minutes: 10), reason: 'a film left half way resumes');
  });

  group('A4-1 server next episode supplements the queue', () {
    const first = MediaCard(id: 'first', kind: MediaKind.episode, title: 'First',
      seriesId: 'series', seasonNumber: 1, episodeNumber: 10);
    const next = MediaCard(id: 'next', kind: MediaKind.episode, title: 'Next',
      seriesId: 'series', seasonNumber: 2, episodeNumber: 1);
    late _Backend backend;
    late _Client client;
    late _Native native;
    late PlaybackManager manager;
    late _AdjacentData data;
    late MoonfinPlaybackAdapter adapter;
    setUp(() {
      backend = _Backend()..emitPositions = true;
      client = _Client();
      manager = PlaybackManager()..setBackend(backend);
      native = _Native(backend);
      data = _AdjacentData();
      for (final c in [first, next]) {
        client.itemsApi.metadata[c.id] = {'Type': 'Episode', 'SeriesId': 'series',
          'ParentIndexNumber': c.seasonNumber, 'IndexNumber': c.episodeNumber};
      }
      adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native,
        audioInput: _Audio(), data: data, redirectCache: PlaybackRedirectCache(
          request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/video'))));
    });
    tearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });

    test('a normal queued next requires no adjacency request', () async {
      client.itemsApi.episodes = [
        {'Id':'first', 'Type':'Episode', 'SeriesId':'series'},
        {'Id':'next', 'Type':'Episode', 'SeriesId':'series'},
      ];
      final session=adapter.open(const PlayTarget(itemId:'first',seriesId:'series'));
      await pumpEventQueue(times:30);
      expect(session.snapshot.nextEpisode?.id,'next');
      expect(data.calls,isEmpty);
    });

    for (final finished in [false, true]) {
      test('failed full queue supplements cross-season next and preserves reporting finished=$finished', () async {
        client.itemsApi.failEpisodes=true;
        data.results['first']=Future.value(const AdjacentEpisodes(current:first,next:next));
        final session=adapter.open(const PlayTarget(itemId:'first',seriesId:'series'));
        await pumpEventQueue(times:30);
        expect(manager.queueService.length,1);
        expect(session.snapshot.nextEpisode?.seasonNumber,2);
        expect(data.calls,['first']);
        await session.seek(const Duration(seconds:42));
        await Future.wait([session.playNext(finishCurrent:finished), session.playNext(finishCurrent:finished)]);
        await pumpEventQueue(times:30);
        expect(session.snapshot.target.itemId,'next');
        expect(client.playbackApi.starts.map((s)=>s['ItemId']),['first','next']);
        expect(client.playbackApi.stops,hasLength(1));
        expect(client.playbackApi.stops.single['ItemId'],'first');
        expect(client.playbackApi.stops.single['PositionTicks'],finished ? 18000000000 : 420000000);
        expect(backend.urls,hasLength(2));
        expect(session.snapshot.nextEpisode,isNull);
      });
    }

    test('last episode has no next and next action does not seek to the end', () async {
      data.results['first']=Future.value(const AdjacentEpisodes(current:first));
      final session=adapter.open(const PlayTarget(itemId:'first',seriesId:'series'));
      await pumpEventQueue(times:30);
      expect(session.snapshot.nextEpisode,isNull);
      await session.playNext();
      expect(backend.urls,hasLength(1)); expect(backend.seeks,isEmpty);
      expect(data.calls,['first']);
    });

    test('late neighbour result cannot overwrite a newer queued item', () async {
      final gate=Completer<AdjacentEpisodes>(); data.results['first']=gate.future;
      final session=adapter.open(const PlayTarget(itemId:'first',seriesId:'series'));
      await pumpEventQueue(times:30);
      manager.queueService.addToQueue(await client.itemsApi.getItem('next'));
      await pumpEventQueue();
      await session.playNext(); await pumpEventQueue(times:30);
      gate.complete(const AdjacentEpisodes(current:first,next:next));
      await pumpEventQueue();
      expect(session.snapshot.target.itemId,'next'); expect(session.snapshot.nextEpisode,isNull);
    });

    test('failed and mismatched server neighbours cannot invent a next episode', () async {
      data.results['first']=Future.value(const AdjacentEpisodes(current:next,next:first));
      final session=adapter.open(const PlayTarget(itemId:'first',seriesId:'series'));
      await pumpEventQueue(times:30);
      expect(session.snapshot.nextEpisode,isNull);
      expect(session.snapshot.failure,isNull);
    });
  });
  test('C1.25 session lifecycle hook runs synchronously before open and stream ends on close', () async {
    final backend = _Backend();
    final client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final opened = <PlaybackSession>[];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      onSessionOpened: opened.add,
      redirectCache: PlaybackRedirectCache(request: (_, _) async =>
          RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    expect(opened, [same(session)]);
    expect(session.snapshot.phase, PlaybackPhase.preparing);
    final done = session.changes.drain<void>();
    await pumpEventQueue(times: 30);
    await session.pause();
    await session.close();
    await done;
  });
  test('arrow seeks never show the old position again, add up, and fall back when refused', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: _Client(), native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    final bar = PlayerBarLogic(session: session, onButton: (_) {}, onExit: () {},
      buttons: PlayerBarButtons(left: const [], right: const []));
    addTearDown(() async { await bar.dispose(); await adapter.dispose(); await native.events.close(); manager.dispose(); });
    await pumpEventQueue(times: 30);
    Future<void> report(int ms) async { backend.positions.add(Duration(milliseconds: ms)); await pumpEventQueue(); }
    Future<void> tapRight() async {
      await bar.keyDown(PlayerBarKey.right);
      await bar.keyUp(PlayerBarKey.right);
      await pumpEventQueue();
    }
    await report(100000);
    final shown = <int>[];
    final sub = session.changes.listen((s) => shown.add(s.position.inMilliseconds));
    addTearDown(sub.cancel);

    // The engine still samples the old clock while the seeks are in flight.
    await tapRight();
    await report(100250);
    await tapRight();
    await report(110000);
    await tapRight();
    await report(110250);
    expect(backend.seeks, const [Duration(seconds: 110), Duration(seconds: 120), Duration(seconds: 130)]);
    await report(130000);
    await report(130250);
    expect(session.snapshot.position, const Duration(milliseconds: 130250));
    expect(shown, orderedEquals([...shown]..sort()));

    // Turning back before the engine caught up: neither the old position nor
    // the replaced targets may show.
    int position() => session.snapshot.position.inMilliseconds;
    await report(200000);
    await session.seekBy(const Duration(seconds: 10));
    await session.seekBy(const Duration(seconds: 10));
    await session.seekBy(const Duration(seconds: -10));
    for (final stale in [200250, 220000, 220100]) {
      await report(stale);
      expect(position(), 210000);
    }
    await report(210100);
    expect(position(), 210100);

    // Asking for the same place again while it is still on its way.
    await session.seek(const Duration(seconds: 300));
    await session.seek(const Duration(seconds: 300));
    await report(210350);
    expect(position(), 300000);
    await report(300000);

    // Repeating a short line: the first sample may already be past the middle.
    await report(300740);
    await session.seek(const Duration(seconds: 300));
    await report(300760);
    expect(position(), 300000);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    await report(300400);
    expect(position(), 300400);

    // A keyframe landing short of the target still counts as landed.
    await session.seek(const Duration(seconds: 600));
    await report(595000);
    expect(session.snapshot.position, const Duration(seconds: 595));

    // The player never moves: give the real position back.
    await session.seek(const Duration(seconds: 1200));
    await report(595250);
    expect(session.snapshot.position, const Duration(seconds: 1200));
    await Future<void>.delayed(const Duration(milliseconds: 3200));
    expect(session.snapshot.position, const Duration(milliseconds: 595250));
  });

  test('intro range is generation scoped and skip only seeks; frame preference follows the session', () async {
    final backend = _Backend()..emitPositions = true;
    final client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final changes = StreamController<LocalPreferences>.broadcast();
    var prefs = const LocalPreferences(frameRateMode: FrameRateMode.only24p);
    client.itemsApi.segments['movie'] = Future.value([
      {'Type': 'Intro', 'StartTicks': 100000000, 'EndTicks': 300000000},
      {'Type': 'Credits', 'StartTicks': 17000000000},
    ]);
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      preferences: () => prefs, preferenceChanges: changes.stream,
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); await changes.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    final generation = session.snapshot.generation;
    expect(session.snapshot.introRange?.start, const Duration(seconds: 10));
    expect(session.snapshot.introRange?.end, const Duration(seconds: 30));
    expect(session.snapshot.canSkipIntro, false);
    await session.skipIntro();
    expect(backend.seeks, isEmpty);
    await session.seek(const Duration(seconds: 15));
    await pumpEventQueue();
    expect(session.snapshot.position, const Duration(seconds: 15));
    expect(session.snapshot.canSkipIntro, true);
    await session.skipIntro();
    await pumpEventQueue();
    expect(backend.seeks.last, const Duration(seconds: 30));
    expect(session.snapshot.generation, generation);
    expect(backend.urls, hasLength(1));
    expect(session.snapshot.canSkipIntro, false);
    expect(session.snapshot.creditsStart, const Duration(seconds: 1700));
    expect(native.frameRateRequests.last.$1, FrameRateMode.only24p);
    prefs = prefs.copyWith(frameRateMode: FrameRateMode.auto);
    changes.add(prefs);
    await pumpEventQueue();
    expect(native.frameRateRequests.last.$1, FrameRateMode.auto);
    final next = adapter.open(const PlayTarget(itemId: 'withoutIntro'));
    await pumpEventQueue(times: 30);
    expect(next.snapshot.introRange, isNull);
    expect(native.restores, 1);
  });

  test('seek taps in a row add up while the player clock still reports the old place', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      preferences: () => const LocalPreferences(), preferenceChanges: const Stream.empty(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    await session.seek(const Duration(minutes: 4));
    await pumpEventQueue();
    backend.seeks.clear();

    backend.emitPositions = false;
    for (var i = 0; i < 3; i++) {
      await session.seekBy(const Duration(seconds: 10));
    }
    expect(backend.seeks, const [
      Duration(minutes: 4, seconds: 10),
      Duration(minutes: 4, seconds: 20),
      Duration(minutes: 4, seconds: 30),
    ]);
    // The old clock ticks once more: what is shown stays at the target.
    backend.positions.add(const Duration(minutes: 4));
    await pumpEventQueue();
    expect(session.snapshot.position, const Duration(minutes: 4, seconds: 30));

    // Arrived: the clock is followed again.
    backend.positions.add(const Duration(minutes: 4, seconds: 30));
    await pumpEventQueue();
    backend.positions.add(const Duration(minutes: 4, seconds: 33));
    await pumpEventQueue();
    expect(session.snapshot.position, const Duration(minutes: 4, seconds: 33));
  });

  test('chapter fallback is validated for this source and stale segment responses cannot reach the next episode', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final oldSegments = Completer<List<Map<String, dynamic>>>();
    client.itemsApi.segments['old'] = oldSegments.future;
    client.itemsApi.metadata['old'] = {'MediaSources': [{
      'Id': 'source', 'Path': 'https://redirect.test/video',
      'Chapters': [
        {'MarkerType': 1, 'StartPositionTicks': 0},
        {'MarkerType': 0, 'StartPositionTicks': 50000000},
      ],
    }]};
    client.itemsApi.segments['new'] = Future.value([
      {'Type': 'Intro', 'StartTicks': -1, 'EndTicks': 100000000},
      {'Type': 'Intro', 'StartTicks': 100000000, 'EndTicks': 100000000},
      {'Type': 'Intro', 'StartTicks': 100000000, 'EndTicks': 20000000000},
    ]);
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'old', queueItemIds: ['old', 'new']));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.introRange?.start, Duration.zero);
    expect(session.snapshot.introRange?.end, const Duration(seconds: 5));
    final generation = session.snapshot.generation;
    await session.playNext();
    await pumpEventQueue(times: 30);
    expect(session.snapshot.target.itemId, 'new');
    expect(session.snapshot.generation, isNot(generation));
    expect(session.snapshot.introRange, isNull);
    oldSegments.complete([{'Type': 'Intro', 'StartTicks': 100000000, 'EndTicks': 200000000}]);
    await pumpEventQueue();
    expect(session.snapshot.introRange, isNull);
  });

  test('toggle audio selects connected HDMI or most recent available Bluetooth without touching the media', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    const hdmi = AudioOutputDevice(id: 'hdmi', name: 'HDMI', kind: AudioOutputKind.hdmi);
    const speaker = AudioOutputDevice(id: 'speaker', name: 'Speaker', kind: AudioOutputKind.speaker);
    const a = AudioOutputDevice(id: 'a', name: 'A', kind: AudioOutputKind.bluetooth);
    const b = AudioOutputDevice(id: 'b', name: 'B', kind: AudioOutputKind.bluetooth);
    Future<void> update(AudioOutputDevice current, List<AudioOutputDevice> devices, {String? last}) async {
      native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation,
        audioOutput: AudioOutputSnapshot(switchingSupported: true, current: current, devices: devices, lastBluetoothDeviceId: last)));
      await pumpEventQueue();
    }
    await update(a, [a, hdmi]);
    await session.toggleAudioOutput();
    expect(native.outputSelections.last, 'hdmi');
    await update(hdmi, [hdmi, b, a], last: 'b');
    await session.toggleAudioOutput();
    expect(native.outputSelections.last, 'b');
    await update(speaker, [speaker, a, b], last: 'offline');
    await session.toggleAudioOutput();
    expect(native.outputSelections.last, 'a');
    await update(hdmi, [hdmi, b, a]);
    await session.toggleAudioOutput();
    expect(native.outputSelections.last, 'b');
    await update(hdmi, [hdmi]);
    await session.toggleAudioOutput();
    expect(native.outputSettings, 1);
    await update(a, [a, speaker]);
    await expectLater(session.toggleAudioOutput(), throwsA(isA<EmbyViewFailure>()));
    expect(session.snapshot.audioOutput.current, a);
    expect(session.snapshot.audioOutput.failure, isNotNull);
    expect(native.outputSelections, ['hdmi', 'b', 'a', 'b']);
    expect(backend.urls, hasLength(1));
    expect(backend.seeks, isEmpty);
  });

  test('secondary text subtitles overlay without reopening, dedupe and clear on off, AI and next episode', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()
      ..setBackend(backend)
      ..secondarySubtitleTrackSelector = (_, _) => 3;
    final native = _Native(backend);
    client.playbackApi.subtitles = [
      {'Type': 'Subtitle', 'Index': 2, 'Codec': 'ass', 'Language': 'zh'},
      {'Type': 'Subtitle', 'Index': 3, 'Codec': 'subrip', 'Language': 'eng'},
      {'Type': 'Subtitle', 'Index': 4, 'Codec': 'webvtt', 'Language': 'jpn'},
      {'Type': 'Subtitle', 'Index': 5, 'Codec': 'pgssub'},
      {'Type': 'Subtitle', 'Index': 6, 'Codec': 'srt', 'IsExternal': true,
        'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/movie/source/Subtitles/6/Stream.srt'},
    ];
    client.itemsApi.episodes = [
      {'Id': 'movie', 'Type': 'Episode', 'SeriesId': 'series', 'Name': 'First'},
      {'Id': 'next', 'Type': 'Episode', 'SeriesId': 'series', 'Name': 'Second'},
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async =>
          RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
    );
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie', seriesId: 'series'));
    await pumpEventQueue(times: 30);
    final generation = session.snapshot.generation;
    final primary = '$generation:2', english = '$generation:3', japanese = '$generation:4';
    final pgs = '$generation:5', embyExternal = '$generation:6';
    final input = session as PlaybackSubtitleInput;
    final nas = await input.registerExternalSubtitle('file:///nas.srt', generation: generation,
        codec: 'srt', source: PlaybackTrackSource.nas);
    final online = await input.registerExternalSubtitle('file:///online.vtt', generation: generation,
        codec: 'vtt', source: PlaybackTrackSource.online);

    await session.selectSubtitle(primary);
    expect(session.snapshot.subtitleTracks.where((track) => track.supportsSecondarySubtitle).map((track) => track.id),
        unorderedEquals([english, japanese, embyExternal, nas, online]));
    await expectLater(session.selectSecondarySubtitle(pgs), throwsA(isA<EmbyViewFailure>()));
    await session.selectSecondarySubtitle(english);
    expect(backend.secondaryPicks.last.$1, 2);
    expect(session.snapshot.secondarySubtitleId, english);
    expect(session.snapshot.selectedSubtitleId, primary);

    await session.selectSubtitle(japanese);
    expect(session.snapshot.secondarySubtitleId, english);
    await expectLater(session.selectSecondarySubtitle(primary), throwsA(isA<EmbyViewFailure>()));
    await session.selectSubtitle(nas);
    expect(session.snapshot.secondarySubtitleId, english);
    await session.selectSubtitle(english);
    expect(session.snapshot.secondarySubtitleId, isNull);
    expect(backend.secondaryPicks.last, (null, null));

    await session.selectSecondarySubtitle(nas);
    expect(backend.secondaryPicks.last, (null, 'file:///nas.srt'));
    await session.selectSecondarySubtitle(online);
    expect(backend.secondaryPicks.last, (null, 'file:///online.vtt'));
    await session.selectSecondarySubtitle(embyExternal);
    expect(backend.secondaryPicks.last.$1, isNull);
    expect(backend.secondaryPicks.last.$2, contains('/Subtitles/6/Stream.srt'));
    await session.selectSecondarySubtitle(null);
    expect(session.snapshot.secondarySubtitleId, isNull);

    await session.selectSecondarySubtitle(nas);
    await session.selectSecondarySubtitle(english);
    expect(session.snapshot.secondarySubtitleId, isNull);
    await session.selectSecondarySubtitle(nas);
    await session.selectSubtitle(null);
    expect(session.snapshot.secondarySubtitleId, isNull);
    await expectLater(session.selectSecondarySubtitle(nas), throwsA(isA<EmbyViewFailure>()));

    await session.selectSubtitle(primary);
    await session.selectSecondarySubtitle(nas);
    await input.setLiveSubtitle('live', generation: generation, select: true);
    expect(session.snapshot.secondarySubtitleId, isNull);
    expect(session.snapshot.subtitleOverlayId, 'live');
    await expectLater(session.selectSecondarySubtitle(nas), throwsA(isA<EmbyViewFailure>()));
    await session.selectSubtitle(primary);
    await session.selectSecondarySubtitle(english);
    expect(backend.urls, hasLength(1));
    expect(session.snapshot.generation, generation);

    await session.playNext();
    await pumpEventQueue(times: 30);
    expect(session.snapshot.target.itemId, 'next');
    expect(session.snapshot.generation, isNot(generation));
    expect(session.snapshot.secondarySubtitleId, isNull);
    expect(backend.secondaryOpenSelections, [null, null]);
    await expectLater(session.selectSecondarySubtitle(english), throwsA(isA<EmbyViewFailure>()));
  });
  test('direct-play embedded extraction URLs never select an unmounted sidecar', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.subtitles = [
      for (final (index, language) in [(15, 'eng'), (16, 'jpn'), (28, 'rus')])
        {'Type': 'Subtitle', 'Index': index, 'Language': language,
         'Codec': index == 28 ? 'srt' : 'mov_text', 'IsExternal': index == 28,
         'IsTextSubtitleStream': true, 'SupportsExternalStream': true,
         'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/movie/source/Subtitles/$index/Stream.srt'},
    ];
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie', preferredSubtitleStreamIndex: 15));
    await pumpEventQueue(times: 30);
    expect(manager.currentResolution?.playMethod, StreamPlayMethod.directPlay);
    expect(manager.currentResolution?.externalSubtitles.map((s) => s.streamIndex), containsAll([15, 16, 28]));
    expect(backend.subtitlePicks, contains((1, null)));
    final gen = session.snapshot.generation;
    await session.selectSubtitle('$gen:28');
    expect(backend.subtitlePicks.last.$1, 3);
    expect(backend.subtitlePicks.last.$2, contains('/Subtitles/28/'));
    await session.selectSubtitle('$gen:16');
    expect(backend.subtitlePicks.last, (2, null));
    await session.selectSubtitle('$gen:15');
    expect(backend.subtitlePicks.last, (1, null));
    expect(session.snapshot.generation, gen);
    expect(backend.urls, hasLength(1));
  });

  test('mounted local sidecar waits until delayed startup track-off commands finish', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend)..mountSidecars = true;
    client.playbackApi.sourcePatch['DefaultAudioStreamIndex'] = 1;
    client.playbackApi.subtitles = [
      {'Type': 'Subtitle', 'Index': 28, 'Language': 'rus', 'Codec': 'srt',
       'IsExternal': true, 'DeliveryMethod': 'External',
       'DeliveryUrl': '/Videos/movie/source/Subtitles/28/Stream.srt'},
    ];
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie', preferredSubtitleStreamIndex: 28));
    await pumpEventQueue(times: 30);
    final gen = session.snapshot.generation;
    final input = session as PlaybackSubtitleInput;
    final sidecar = await input.registerExternalSubtitle('file:///local-russian.srt', generation: gen, codec: 'srt');
    backend.reopenedExternalWait = Completer();
    backend.releaseReopenedExternal = Completer();
    final change = session.selectSubtitle(sidecar);
    await backend.reopenedExternalWait!.future;
    await pumpEventQueue(times: 30);
    expect(native.externalLoads.where((load) => load.$3), isEmpty);
    backend.releaseReopenedExternal!.complete();
    await change.timeout(const Duration(seconds: 5));
    expect(native.externalLoads.where((load) => load.$3).single.$2, 'file:///local-russian.srt');
    expect(session.snapshot.selectedSubtitleId, endsWith(':external0'));
    expect(session.snapshot.generation, isNot(gen));
  });

  test('same-media sidecar reopen restores capture only on its first native frame', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend)..mountSidecars = true;
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    final gen = session.snapshot.generation;
    native.events.add(NativePlaybackSnapshot(sourceGeneration: gen, firstFrame: true));
    await pumpEventQueue();
    await session.setLearningCapture(enabled: true, hideNative: true);
    expect(native.learningCaptureRequests, [(gen, true, true)]);
    final input = session as PlaybackSubtitleInput;
    final sidecar = await input.registerExternalSubtitle('file:///real.srt', generation: gen, codec: 'srt');
    await session.selectSubtitle(sidecar);
    final current = session.snapshot.generation;
    expect(current, isNot(gen));
    native.events.add(NativePlaybackSnapshot(sourceGeneration: gen, firstFrame: true));
    await pumpEventQueue();
    expect(native.learningCaptureRequests, [(gen, true, true)]);
    native.events.add(NativePlaybackSnapshot(sourceGeneration: current, firstFrame: true));
    await pumpEventQueue();
    expect(native.learningCaptureRequests, [(gen, true, true), (current, true, true)]);
    await session.setLearningCapture(enabled: false, hideNative: false);
    native.events.add(NativePlaybackSnapshot(sourceGeneration: current, firstFrame: true));
    await pumpEventQueue();
    expect(native.learningCaptureRequests, [(gen, true, true), (current, true, true), (current, false, false)]);
  });

  test('receipt failure restores the previous sidecar and ignores a retired request', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
    );
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    final input = session as PlaybackSubtitleInput;
    final generation = session.snapshot.generation;
    final old = await input.registerExternalSubtitle('file:///old.srt', generation: generation, title: '原轨');
    final bad = await input.registerExternalSubtitle('http://127.0.0.1/bad.srt', generation: generation, title: '损坏');
    final newer = await input.registerExternalSubtitle('file:///new.srt', generation: generation, title: '新轨');
    await session.selectSubtitle(old);
    native.failingSelectionUrl = 'http://127.0.0.1/bad.srt';
    await expectLater(session.selectSubtitle(bad), throwsA(isA<EmbyViewFailure>().having(
      (failure) => failure.reason, 'message', '字幕加载失败，已切回 原轨')));
    expect(session.snapshot.selectedSubtitleId, old);
    expect(session.snapshot.subtitleSelectionNotice?.message, '字幕加载失败，已切回 原轨');
    expect(backend.urls, hasLength(1));
    native.selecting = Completer();
    native.selectGate = Completer();
    final pending = session.selectSubtitle(bad);
    await native.selecting!.future;
    final latest = session.selectSubtitle(newer);
    native.selectGate!.complete();
    await Future.wait([pending, latest]);
    expect(session.snapshot.selectedSubtitleId, newer);
    expect(session.snapshot.subtitleSelectionNotice, isNull);
    expect(backend.urls, hasLength(1));
  });
  test('failed automatic external selection switches off without stopping playback', () async {
    final backend = _Backend()..failSelectSubtitle = true;
    final client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.sourcePatch = {'DefaultSubtitleStreamIndex': 3};
    client.playbackApi.subtitles.add({
      'Type': 'Subtitle', 'Index': 3, 'Codec': 'srt', 'IsExternal': true,
      'IsDefault': true, 'DeliveryMethod': 'External',
      'DeliveryUrl': '/Videos/movie/source/Subtitles/3/Stream.srt',
    });
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await session.changes.firstWhere((state) => state.subtitleSelectionNotice != null)
        .timeout(const Duration(seconds: 5));
    expect(session.snapshot.selectedSubtitleId, isNull);
    expect(session.snapshot.subtitleSelectionNotice?.message, '字幕加载失败，已切回 关闭字幕');
    expect(backend.playing, isTrue);
    expect(backend.urls, hasLength(1));
  });
  for (final (autoSelect, indexed) in [(true, false), (false, false), (false, true)]) {
    test('real playback registers all NAS sidecars, auto-select=$autoSelect, indexed=$indexed', () async {
      final directory = await Directory.current.createTemp('.subtitle-playback-');
      final first = '1\n00:00:01,000 --> 00:00:03,000\n第一条\n';
      final second = first.replaceFirst('第一条', '第二条');
      final firstFile = File('${directory.path}/movie.zh.srt');
      final secondFile = File('${directory.path}/movie.zh-cn.srt');
      await File('${directory.path}/movie.strm').writeAsString('https://example.test/movie');
      await firstFile.writeAsString(first);
      await secondFile.writeAsString(second);
      final backend = _Backend();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      final client = _Client();
      client.itemsApi.metadata['movie'] = {'Path': '/mnt/media/movie.strm'};
      if (indexed) {
        // Emby already indexes the first NAS file; keep its original ID
        // rather than adding a second copy of the same subtitle.
        client.playbackApi.subtitles.add({
          'Type': 'Subtitle',
          'Index': 3,
          'Language': 'zho',
          'Codec': 'srt',
          'IsExternal': true,
          'IsTextSubtitleStream': true,
          'DeliveryUrl': '/Videos/movie/source/Subtitles/3/Stream.srt',
          'Path': '/mnt/media/indexed-other-name.srt',
        });
      }
      final adapter = MoonfinPlaybackAdapter(
        manager: manager,
        client: client,
        native: native,
        audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(
          request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
        ),
      );
      var session = adapter.open(const PlayTarget(itemId: 'movie'));
      final store = SubtitleStore(
        mediaDirectory: () => LocalMediaDirectory.open(
            MediaFolderStatus(state: MediaFolderState.authorized, localRoot: directory.path, writable: true)),
        localDirectory: () async => Directory('${directory.path}/cache'),
      );
      final sources = SubtitleSources(readSecret: (_) async => null);
      BoundSubtitlePanel bind(PlaybackSession session) => BoundSubtitlePanel(
        session: session,
        input: session as PlaybackSubtitleInput,
        store: store,
        loadItem: (id, _) async => (
          item: {'Name': id},
          source: (session as PlaybackSubtitleInput).subtitleSource!,
          streams: client.playbackApi.subtitles,
          duration: session.snapshot.duration,
          audioIndex: null,
        ),
        loadDocument: (_, _) async => SubtitleDocument.parse(utf8.encode(first), format: 'srt', language: 'zh'),
        sources: sources,
        processor: SubtitleAiProcessor(
          readTranslationKey: (_) async => null,
          meter: <T>(_, invoke) async => (await invoke()).value,
        ),
        preferences: () => LocalPreferences(
          subtitleAutoMode: autoSelect ? SubtitleAutoMode.always : SubtitleAutoMode.off,
        ),
        onClosed: () {},
        boundaries: const Stream.empty(),
      );
      var panel = bind(session);
      addTearDown(() async {
        if (native.selectGate?.isCompleted == false) native.selectGate!.complete();
        await panel.close();
        sources.close();
        await adapter.dispose();
        await native.events.close();
        manager.dispose();
        await directory.delete(recursive: true);
      });
      await panel.changes
          .firstWhere(
            (state) =>
                state.tracks.length == 2 &&
                state.tracks.every((track) => track.save == SubtitleSaveState.saved) &&
                (autoSelect ? state.selectedTrackId != null : true),
          )
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => throw StateError(
              'phase=${session.snapshot.phase}, failure=${session.snapshot.failure?.reason}, '
              'tracks=${session.snapshot.subtitleTracks.map((t) => (t.id, t.name, t.source))}, '
              'panel=${panel.snapshot.tracks.map((t) => (t.trackId, t.save, t.origin))}, '
              'nativeLoads=${native.externalLoads}',
            ),
          );
      final tracks = session.snapshot.subtitleTracks;
      expect(tracks, hasLength(2));
      expect(tracks.map((track) => track.id).toSet(), hasLength(2));
      expect(panel.snapshot.tracks.map((track) => track.trackId), tracks.map((track) => track.id));
      expect(native.externalLoads.where((call) => !call.$3), hasLength(indexed ? 1 : 2));
      if (autoSelect) {
        expect(panel.snapshot.tracks.where((track) => track.active), hasLength(1));
        expect(native.externalLoads.where((call) => call.$3), hasLength(1));
        final firstId = session.snapshot.selectedSubtitleId!;
        final otherId = tracks.singleWhere((track) => track.id != firstId).id;
        final firstCue = panel.snapshot.cues!.single.text;
        expect(await File.fromUri(Uri.parse(native.externalLoads.last.$2)).readAsString(), contains(firstCue));
        await session.selectSubtitle(otherId);
        await pumpEventQueue();
        expect(panel.snapshot.selectedTrackId, otherId);
        expect(panel.snapshot.tracks.where((track) => track.active), hasLength(1));
        expect(panel.snapshot.cues!.single.text, isNot(firstCue));
        expect(
          await File.fromUri(Uri.parse(native.externalLoads.last.$2)).readAsString(),
          contains(panel.snapshot.cues!.single.text),
        );
        await session.selectSubtitle(firstId);
        await pumpEventQueue();
        expect(panel.snapshot.selectedTrackId, firstId);
        expect(panel.snapshot.cues!.single.text, firstCue);
        expect(await File.fromUri(Uri.parse(native.externalLoads.last.$2)).readAsString(), contains(firstCue));
        final retained = tracks.singleWhere((track) => track.name == 'movie.zh.srt');
        await session.selectSubtitle(retained.id);
        final oldGeneration = session.snapshot.generation;
        // Emby indexes an existing local sidecar between two resolutions.
        client.playbackApi.subtitles.add({
          'Type': 'Subtitle',
          'Index': 3,
          'Language': 'zho',
          'Codec': 'srt',
          'IsExternal': true,
          'IsTextSubtitleStream': true,
          'DeliveryUrl': '/Videos/movie/source/Subtitles/3/Stream.srt',
          'Path': '/mnt/media/indexed-other-name.srt',
        });
        native.selecting = Completer<void>();
        native.selectGate = Completer<void>();
        backend.errors.add({'event': 'error', 'status': 403});
        await native.selecting!.future.timeout(const Duration(seconds: 5));
        expect(session.snapshot.generation, greaterThan(oldGeneration));
        expect(session.snapshot.selectedSubtitleId, isNull, reason: 'native restoration has not succeeded yet');
        if (panel.snapshot.tracks.length != 2) {
          await panel.changes.firstWhere((state) => state.tracks.length == 2).timeout(const Duration(seconds: 5));
        }
        expect(panel.snapshot.selectedTrackId, isNull);
        expect(session.snapshot.subtitleTracks, hasLength(2));
        final indexedId = '${session.snapshot.generation}:3';
        final reconciled = panel.changes.firstWhere((state) =>
          state.tracks.length == 2 &&
          state.tracks.every((track) => track.save == SubtitleSaveState.saved) &&
          state.selectedTrackId == indexedId
        );
        native.selectGate!.complete();
        await reconciled.timeout(const Duration(seconds: 5));
        expect(session.snapshot.subtitleTracks.map((track) => track.source), [
          PlaybackTrackSource.embyExternal, PlaybackTrackSource.nas,
        ]);
        expect(panel.snapshot.cues!.single.text, '第一条');
        expect(panel.snapshot.tracks.where((track) => track.active).single.trackId, indexedId);
        expect(session.snapshot.selectedSubtitleId, indexedId);
        final other = session.snapshot.subtitleTracks.singleWhere((track) => track.id != indexedId).id;
        await session.selectSubtitle(other);
        await session.selectSubtitle(indexedId);
        await pumpEventQueue();
        expect(panel.snapshot.selectedTrackId, indexedId);
        expect(await File.fromUri(Uri.parse(native.externalLoads.last.$2)).readAsString(), contains('第一条'));
        client.playbackApi.subtitles.clear();
        // Open the same episode again through the real adapter, not through
        // a synthetic snapshot. The persisted files must all be listed anew.
        await panel.close();
        await session.close();
        native.externalLoads.clear();
        session = adapter.open(const PlayTarget(itemId: 'movie'));
        panel = bind(session);
        await panel.changes.firstWhere((state) =>
          state.tracks.length == 2 &&
          state.tracks.every((track) => track.save == SubtitleSaveState.saved) &&
          state.selectedTrackId != null
        ).timeout(const Duration(seconds: 5));
        expect(session.snapshot.subtitleTracks.map((track) => track.id), isNot(contains(firstId)));
        expect(panel.snapshot.tracks.where((track) => track.active), hasLength(1));
        expect(native.externalLoads.where((call) => call.$3), hasLength(1));
        await expectLater(session.selectSubtitle(firstId), throwsA(isA<Exception>()));
      } else {
        expect(native.externalLoads.where((call) => call.$3), isEmpty);
        expect(tracks.where((track) => track.source == PlaybackTrackSource.embyExternal), hasLength(indexed ? 1 : 0));
        expect(tracks.where((track) => track.source == PlaybackTrackSource.nas), hasLength(indexed ? 1 : 2));
        if (!indexed) expect(panel.snapshot.selectedTrackId, isNull);
        final nas = tracks.singleWhere((track) => track.name == 'movie.zh-cn.srt');
        await session.selectSubtitle(nas.id);
        await pumpEventQueue();
        expect(panel.snapshot.cues!.single.text, '第二条');
        await session.selectSubtitle(null);
        await pumpEventQueue();
        expect(panel.snapshot.selectedTrackId, isNull);
      }
    });
  }
  test('NAS AI tracks still appear when reopening and immediately seeking before native session ready', () async {
    final directory = await Directory.current.createTemp('.subtitle-reopen-seek-');
    const enSrt = '1\n00:00:01,000 --> 00:00:03,000\nHello world\n';
    const zhSrt = '1\n00:00:01,000 --> 00:00:03,000\n你好世界\n';
    await File('${directory.path}/movie.mkv').writeAsString('video');
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend)..failUnselectedLoad = true;
    final client = _Client();
    client.itemsApi.metadata['movie'] = {
      'Path': '/mnt/media/movie.mkv',
      'MediaSources': [
        {'Id': 'source', 'Path': '/mnt/media/movie.mkv'},
      ],
    };
    final store = SubtitleStore(
      mediaDirectory: () => LocalMediaDirectory.open(
          MediaFolderStatus(state: MediaFolderState.authorized, localRoot: directory.path, writable: true)),
      localDirectory: () async => Directory('${directory.path}/cache'),
    );
    final media = const SubtitleMedia(
      itemId: 'movie',
      mediaSourceId: 'source',
      itemFilePath: '/mnt/media/movie.mkv',
      duration: Duration(minutes: 30),
    );
    for (final (lang, text) in [('en', enSrt), ('zh', zhSrt)]) {
      final doc = SubtitleDocument.parse(utf8.encode(text), format: 'srt', language: lang);
      final retained = await store.retain(
        media,
        doc,
        language: lang,
        origin: SubtitleOrigin.ai,
        pairId: 'pair-1',
        coverage: const [TimeRange(start: Duration(minutes: 24), end: Duration(minutes: 28))],
      );
      expect((await store.save(retained)).state, SubtitleSaveState.saved);
    }
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
      ),
    );
    final sources = SubtitleSources(readSecret: (_) async => null);
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 24)));
    final panel = BoundSubtitlePanel(
      session: session,
      input: session as PlaybackSubtitleInput,
      store: store,
      loadItem: (id, _) async => (
        item: {'Name': id},
        source: (session as PlaybackSubtitleInput).subtitleSource!,
        streams: client.playbackApi.subtitles,
        duration: session.snapshot.duration,
        audioIndex: null,
      ),
      loadDocument: (_, _) async => null,
      sources: sources,
      processor: SubtitleAiProcessor(
        readTranslationKey: (_) async => null,
        meter: <T>(_, invoke) async => (await invoke()).value,
      ),
      preferences: () => const LocalPreferences(subtitleAutoMode: SubtitleAutoMode.off),
      onClosed: () {},
      boundaries: const Stream.empty(),
    );
    addTearDown(() async {
      await panel.close();
      sources.close();
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
      await directory.delete(recursive: true);
    });

    // Seek immediately upon reopen while native loadExternalSubtitle(select: false)
    // is still rejecting because engine.isSessionReady == false.
    final discovered = panel.changes
        .firstWhere(
          (state) =>
              state.tracks.length == 2 &&
              state.tracks.every((t) => t.origin == SubtitleOrigin.ai && t.save == SubtitleSaveState.saved),
        )
        .timeout(const Duration(seconds: 5));
    await session.seek(const Duration(minutes: 25));
    await discovered;
    expect(session.snapshot.subtitleTracks, hasLength(2));
    expect(session.snapshot.subtitleTracks.map((t) => t.language), unorderedEquals(['en', 'zh']));

    // Once the native engine reaches first frame, deferred pre-registration retries
    // and selecting the Chinese AI track renders bilingual dialogue.
    native.failUnselectedLoad = false;
    final loadsBeforeFirstFrame = native.externalLoads.length;
    native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation, firstFrame: true));
    await pumpEventQueue(times: 20);
    expect(native.externalLoads.length, greaterThanOrEqualTo(loadsBeforeFirstFrame + 2));

    final zhTrack = session.snapshot.subtitleTracks.singleWhere((t) => t.language == 'zh');
    await session.selectSubtitle(zhTrack.id);
    await pumpEventQueue();
    expect(session.snapshot.selectedSubtitleId, zhTrack.id);
    expect(panel.snapshot.cues?.single.text, 'Hello world');
    expect(panel.snapshot.cues?.single.translation, '你好世界');
  });
  test('115 direct mov_text switches AI, embedded, AI, off, AI without reopening', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.subtitles.add({
      'Type': 'Subtitle', 'Index': 2, 'Codec': 'mov_text', 'Language': 'zhi', 'IsExternal': false,
      'SupportsExternalStream': true, 'DeliveryMethod': 'Embed',
    });
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async {
        redirects++;
        return RedirectReply(302, Uri.parse('https://cdn.115cdn.net/fixture'));
      }),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 3)));
    await pumpEventQueue(times: 30);
    final input = session as PlaybackSubtitleInput;
    final gen = session.snapshot.generation;
    final embedded = session.snapshot.subtitleTracks.single.id;
    await input.setLiveSubtitle('live', generation: gen, select: true);
    expect(session.snapshot.subtitleOverlayId, 'live');
    for (final (index, pick) in [embedded, 'live', null, 'live'].indexed) {
      backend.at = Duration(minutes: 3, seconds: index + 1);
      await session.selectSubtitle(pick);
      expect(session.snapshot.selectedSubtitleId, pick);
      expect(session.snapshot.subtitleOverlayId, pick == 'live' ? pick : null);
      expect(session.snapshot.generation, gen);
      expect(backend.at, Duration(minutes: 3, seconds: index + 1));
      expect(backend.playing, isTrue);
      expect(backend.urls, hasLength(1));
      expect(redirects, 1);
    }
    expect(backend.subtitlePicks, contains((1, null)));
    expect(input.subtitleSource!.subtitleSwitchFrom, isNull);
  });

  test('declaring an additional secondary sidecar refreshes 115 and preserves paused playhead', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend)..mountSidecars = true;
    final client = _Client();
    client.playbackApi.subtitles.add(
      {'Type': 'Subtitle', 'Index': 2, 'Codec': 'subrip', 'Language': 'zh'},
    );
    int redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async =>
        RedirectReply(302, Uri.parse('https://cdn.115.com/source-${++redirects}'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 3)));
    await pumpEventQueue(times: 30);
    final generation = session.snapshot.generation;
    final secondary = await (session as PlaybackSubtitleInput).registerExternalSubtitle(
      'file:///secondary.srt', generation: generation, codec: 'srt');
    await session.selectSubtitle(session.snapshot.subtitleTracks.first.id);
    expect(backend.urls, hasLength(1));
    await session.pause();
    backend.at = const Duration(minutes: 4);
    await session.selectSecondarySubtitle(secondary);
    expect(backend.urls.map((url) => Uri.parse(url).path), ['/source-1', '/source-2']);
    expect(backend.starts.last, const Duration(minutes: 4));
    expect(backend.playing, isFalse);
    expect(session.snapshot.generation, greaterThan(generation));
    final selected = session.snapshot.secondarySubtitleId;
    expect(selected, isNotNull);
    await session.selectSecondarySubtitle(null);
    await session.selectSecondarySubtitle(selected);
    expect(backend.urls, hasLength(2));
  });

  test('a failed sidecar selection after reopening restores the previous subtitle in the new generation', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend)..mountSidecars = true;
    final client = _Client();
    client.playbackApi.subtitles.add({
      'Type': 'Subtitle', 'Index': 2, 'Codec': 'subrip', 'Title': '原轨',
    });
    int redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async =>
        RedirectReply(302, Uri.parse('https://cdn.115.com/source-${++redirects}'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 3)));
    await pumpEventQueue(times: 30);
    final generation = session.snapshot.generation;
    final bad = await (session as PlaybackSubtitleInput).registerExternalSubtitle(
      'file:///bad.srt', generation: generation, codec: 'srt');
    await session.selectSubtitle(session.snapshot.subtitleTracks.first.id);
    expect(session.snapshot.selectedSubtitleId, '$generation:2');
    final picks = backend.subtitlePicks.length;
    await session.pause();
    backend.at = const Duration(minutes: 4);
    native.failingSelectionUrl = 'file:///bad.srt';

    await expectLater(session.selectSubtitle(bad), throwsA(isA<EmbyViewFailure>()
        .having((failure) => failure.code, 'code', 'subtitleLoadFailed')
        .having((failure) => failure.reason, 'message', '字幕加载失败，已切回 原轨')));
    final newGeneration = session.snapshot.generation;
    expect(newGeneration, greaterThan(generation));
    expect(backend.urls.map((url) => Uri.parse(url).path), ['/source-1', '/source-2']);
    expect(backend.starts.last, const Duration(minutes: 4));
    expect(backend.at, const Duration(minutes: 4));
    expect(backend.playing, isFalse);
    expect(native.externalLoads.where((load) => load.$3), contains((newGeneration, 'file:///bad.srt', true)));
    expect(backend.subtitlePicks.length, greaterThan(picks));
    expect(session.snapshot.selectedSubtitleId, '$newGeneration:2');
    expect(session.snapshot.subtitleSelectionNotice?.message, '字幕加载失败，已切回 原轨');
  });

  for (final track in ['subtitle', 'audio']) {
    test('a required $track reopen renews the redirect before stopping and preserves playback intent at the playhead', () async {
      final backend = _Backend();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      final client = _Client();
      client.playbackApi.subtitles.addAll([
        {'Type': 'Subtitle', 'Index': 2, 'Codec': 'subrip', 'Language': 'zh'},
        {'Type': 'Audio', 'Index': 3, 'Codec': 'aac', 'Language': 'eng'},
        {'Type': 'Subtitle', 'Index': 4, 'Codec': 'srt', 'Language': 'eng', 'IsExternal': true,
         'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/movie/source/Subtitles/4/Stream.srt'},
      ]);
      int redirects = 0;
      final refresh = Completer<RedirectReply>();
      final adapter = MoonfinPlaybackAdapter(
        manager: manager, client: client, native: native, audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(request: (_, _) async {
          if (++redirects == 1) return RedirectReply(302, Uri.parse('https://cdn.115.com/first'));
          return refresh.future;
        }),
      );
      addTearDown(() async {
        await adapter.dispose();
        await native.events.close();
        manager.dispose();
      });
      final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 3)));
      await pumpEventQueue(times: 30);
      final gen = session.snapshot.generation;
      final embedded = session.snapshot.subtitleTracks.first.id;
      final input = session as PlaybackSubtitleInput;
      final external = await input.registerExternalSubtitle('file:///captions.srt', generation: gen);
      await session.selectSubtitle(embedded);
      await session.selectSubtitle(session.snapshot.subtitleTracks.firstWhere((t) => t.source == PlaybackTrackSource.embyExternal).id);
      await session.selectSubtitle(external);
      await input.setLiveSubtitle('live', generation: gen, select: true);
      await session.selectSubtitle(null);
      expect(backend.urls, hasLength(1));
      expect(redirects, 1);
      expect(session.snapshot.generation, gen);
      backend.at = const Duration(minutes: 4);
      backend.runtimeTracks = false;
      Future<void> switchTrack() => track == 'audio'
          ? session.selectAudio(session.snapshot.audioTracks.last.id)
          : session.selectSubtitle(embedded);
      final change = switchTrack();
      await pumpEventQueue();
      expect(redirects, 2);
      expect(backend.playing, isTrue);
      if (track == 'audio') await session.pause();
      refresh.complete(RedirectReply(302, Uri.parse('https://cdn.115.com/second')));
      await change;
      expect(backend.urls.map((url) => Uri.parse(url).path), ['/first', '/second']);
      expect(backend.starts.last, const Duration(minutes: 4));
      expect(backend.playing, track == 'subtitle');
      expect(input.subtitleSource!.subtitleSwitchFrom, track == 'subtitle' ? gen : null);
      expect(adapter.diagnostics.records.where((e) => e.event == 'resolved').last.cacheHit, false);
    });
  }
  for (final action in ['fail', 'cancel', 'audioFail']) {
    test('track renewal $action keeps the active source, playhead and user selection', () async {
      final backend = _Backend();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      final client = _Client();
      client.playbackApi.subtitles.addAll([
        {'Type': 'Subtitle', 'Index': 2, 'Codec': 'srt', 'Language': 'zh'},
        {'Type': 'Audio', 'Index': 3, 'Codec': 'aac', 'Language': 'eng'},
      ]);
      final gate = Completer<RedirectReply>();
      var requests = 0;
      final adapter = MoonfinPlaybackAdapter(
        manager: manager, client: client, native: native, audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(request: (_, _) async => ++requests == 1
            ? RedirectReply(302, Uri.parse('https://cdn.115.com/original')) : gate.future),
      );
      addTearDown(() async {
        await adapter.dispose();
        await native.events.close();
        manager.dispose();
      });
      const start = Duration(minutes: 5);
      final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: start));
      await pumpEventQueue(times: 30);
      final input = session as PlaybackSubtitleInput, gen = session.snapshot.generation;
      await input.setLiveSubtitle('live', generation: gen, select: true);
      final audio = session.snapshot.selectedAudioId;
      backend.runtimeTracks = false;
      final change = action == 'audioFail'
          ? session.selectAudio(session.snapshot.audioTracks.last.id)
          : session.selectSubtitle(session.snapshot.subtitleTracks.first.id);
      final completion = action == 'cancel' ? change : expectLater(change, throwsA(isA<EmbyViewFailure>()));
      await pumpEventQueue();
      expect(requests, 2);
      Future<void>? newer;
      if (action == 'cancel') {
        backend.runtimeTracks = true;
        newer = session.selectSubtitle(null);
        gate.complete(RedirectReply(302, Uri.parse('https://cdn.115.com/retired')));
      } else {
        gate.complete(const RedirectReply(403));
      }
      await completion;
      await newer;
      expect(requests, 2);
      expect(backend.urls, hasLength(1));
      expect(backend.playing, isTrue);
      expect(session.snapshot.generation, gen);
      expect(session.snapshot.position, start);
      expect(session.snapshot.selectedAudioId, audio);
      expect(session.snapshot.subtitleOverlayId, action == 'cancel' ? null : 'live');
      expect(input.subtitleSource!.subtitleSwitchFrom, isNull);
    });
  }
  for (final backToFirst in [false, true]) {
    test('a newer audio pick and backward seek during teardown reach the replacement, backToFirst=$backToFirst', () async {
      final backend = _Backend(), client = _Client();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      client.playbackApi.sourcePatch['DefaultAudioStreamIndex'] = 1;
      client.playbackApi.subtitles.addAll([
        {'Type': 'Audio', 'Index': 2, 'Language': 'en'},
        {'Type': 'Audio', 'Index': 3, 'Language': 'fr'},
      ]);
      final adapter = MoonfinPlaybackAdapter(
        manager: manager, client: client, native: native, audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
      );
      addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
      final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 5)));
      await pumpEventQueue(times: 30);
      final tracks = session.snapshot.audioTracks;
      backend.stopping = Completer();
      backend.releaseStop = Completer();
      final first = session.selectAudio(tracks[1].id);
      await backend.stopping!.future;
      final latestIndex = backToFirst ? 1 : 3;
      final newer = session.selectAudio(tracks[backToFirst ? 0 : 2].id);
      await session.seek(const Duration(minutes: 8));
      await session.seek(const Duration(minutes: 2));
      expect(backend.seeks, isEmpty);
      backend.releaseStop!.complete();
      await Future.wait([first, newer]);
      expect(session.snapshot.selectedAudioId, '${session.snapshot.generation}:$latestIndex');
      expect(backend.starts.skip(1), everyElement(const Duration(minutes: 2)));
      expect(backend.playing, isTrue);
    });
  }

  test('a seek during the new backend open survives the delayed track-restore check', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.subtitles.add({'Type': 'Audio', 'Index': 2, 'Language': 'en'});
    final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))));
    addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 5)));
    await pumpEventQueue(times: 30);
    backend.opening = Completer();
    backend.releaseOpen = Completer();
    final change = session.selectAudio(session.snapshot.audioTracks.last.id);
    await backend.opening!.future;
    await session.seek(const Duration(minutes: 2));
    backend.releaseOpen!.complete();
    await change;
    await Future<void>.delayed(const Duration(milliseconds: 230));
    expect(backend.seeks, [const Duration(minutes: 2)]);
    expect(backend.at, const Duration(minutes: 2));
  });
  for (final (codec, target) in [('ass', const Duration(minutes: 2)), ('ssa', const Duration(minutes: 8))]) {
    test('transcoded $codec keeps the latest seek during audio reopen', () async {
      final backend = _Backend(), client = _Client();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      client.playbackApi.sourcePatch = {
        'IsRemote': false, 'SupportsDirectPlay': false, 'SupportsDirectStream': false,
        'SupportsTranscoding': true, 'TranscodingUrl': '/Videos/movie/master.m3u8',
        'DefaultSubtitleStreamIndex': 3,
      };
      client.playbackApi.subtitles.addAll([
        {'Type': 'Audio', 'Index': 2, 'Language': 'en'},
        {
          'Type': 'Subtitle', 'Index': 3, 'Codec': codec, 'IsExternal': true,
          'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/movie/source/Subtitles/3/Stream.$codec',
        },
      ]);
      final adapter = MoonfinPlaybackAdapter(manager: manager, client: client, native: native, audioInput: _Audio());
      addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
      final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 5)));
      await pumpEventQueue(times: 30);
      expect(manager.currentResolution?.playMethod, StreamPlayMethod.transcode);
      await session.selectSubtitle(session.snapshot.subtitleTracks.single.id);
      expect(manager.subtitleStreamIndex, 3);
      backend.opening = Completer();
      backend.releaseOpen = Completer();
      final change = session.selectAudio(session.snapshot.audioTracks.last.id);
      await backend.opening!.future;
      await session.seek(const Duration(minutes: 1));
      await session.seek(target);
      backend.releaseOpen!.complete();
      await change;
      await Future<void>.delayed(const Duration(milliseconds: 230));
      expect(manager.currentResolution?.playMethod, StreamPlayMethod.transcode);
      expect(manager.subtitleStreamIndex, 3);
      expect(backend.subtitlePicks.last.$2, contains('/Subtitles/3/'));
      expect(backend.seeks, [target]);
      expect(backend.at, target);
    });
  }
  for (final method in ['direct', 'remux']) {
    test('a refused sidecar cannot steal the mounted bitmap or select another ordinal on $method', () async {
      final backend = _Backend()..refusedExternal = 2;
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend), client = _Client();
      if (method == 'remux') client.playbackApi.sourcePatch = {
        'IsRemote': false, 'SupportsDirectPlay': false, 'SupportsDirectStream': true, 'DirectStreamUrl': '/Videos/movie/stream.mkv',
      };
      for (final index in [2, 3, 4]) {
        client.playbackApi.subtitles.add({
          'Type': 'Subtitle', 'Index': index, 'Language': 'eng', 'Codec': 'pgssub',
          'IsExternal': true, 'DeliveryMethod': 'External', 'DeliveryUrl': '/Videos/movie/source/Subtitles/$index/Stream.sup',
        });
      }
      final adapter = MoonfinPlaybackAdapter(
        manager: manager, client: client, native: native, audioInput: _Audio(),
        redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
      );
      addTearDown(() async { await adapter.dispose(); await native.events.close(); manager.dispose(); });
      final session = adapter.open(const PlayTarget(itemId: 'movie'));
      await pumpEventQueue(times: 30);
      expect(manager.currentResolution?.playMethod, method == 'remux' ? StreamPlayMethod.directStream : StreamPlayMethod.directPlay);
      final gen = session.snapshot.generation;
      await session.selectSubtitle('$gen:3');
      expect(backend.urls, hasLength(1));
      expect(backend.subtitlePicks.last.$1, 1);
      expect(backend.subtitlePicks.last.$2, contains('/Subtitles/3/'));
      final picks = backend.subtitlePicks.length;
      await expectLater(session.selectSubtitle('$gen:2'), throwsA(isA<EmbyViewFailure>()));
      backend.failSelectSubtitle = true;
      await expectLater(session.selectSubtitle('$gen:4'), throwsA(isA<EmbyViewFailure>().having((e) => e.reason, 'failure message', contains('字幕加载失败，已切回'))));
      expect(backend.subtitlePicks, hasLength(picks));
      expect(session.snapshot.selectedSubtitleId, '$gen:3');
      expect(backend.urls, hasLength(1));
    });
  }

  test('a newer sidecar pick during teardown follows the same media into its new generation', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.subtitles.add({'Type': 'Subtitle', 'Index': 2, 'Codec': 'srt'});
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 5)));
    await pumpEventQueue(times: 30);
    final input = session as PlaybackSubtitleInput, gen = session.snapshot.generation;
    final sidecar = await input.registerExternalSubtitle('file:///chosen.srt', generation: gen);
    backend.runtimeTracks = false;
    backend.stopping = Completer();
    backend.releaseStop = Completer();
    final first = session.selectSubtitle(session.snapshot.subtitleTracks.first.id);
    await backend.stopping!.future;
    final newer = session.selectSubtitle(sidecar);
    backend.runtimeTracks = true;
    backend.releaseStop!.complete();
    await Future.wait([first, newer]);
    await pumpEventQueue();
    expect(backend.urls, hasLength(2));
    expect(session.snapshot.selectedSubtitleId, '${session.snapshot.generation}:external0');
    expect(native.externalLoads.lastWhere((load) => load.$3).$2, 'file:///chosen.srt');
  });
  test('failed embedded or off selection keeps the original active sidecar', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.playbackApi.subtitles.add({
      'Type': 'Subtitle',
      'Index': 3,
      'Language': 'jpn',
      'Codec': 'srt',
      'IsTextSubtitleStream': true,
    });
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.phase, anyOf(PlaybackPhase.playing, PlaybackPhase.paused));
    final embedded = session.snapshot.subtitleTracks.single.id;
    final local = await (session as PlaybackSubtitleInput).registerExternalSubtitle(
      'file:///subtitles/active.srt',
      generation: session.snapshot.generation,
    );
    await session.selectSubtitle(local);
    final input = session as PlaybackSubtitleInput;
    const live = 'live-test';
    await input.setLiveSubtitle(live, generation: session.snapshot.generation, select: false);
    backend.failDisableSubtitle = true;
    await expectLater(session.selectSubtitle(live), throwsStateError);
    expect(session.snapshot.selectedSubtitleId, local);
    expect(session.snapshot.subtitleOverlayId, isNull);
    expect(native.externalLoads.last.$2, 'file:///subtitles/active.srt');
    backend.failDisableSubtitle = false;

    await session.selectSubtitle(live);
    final loadsBefore = native.externalLoads.length, disablesBefore = backend.subtitleDisables;
    backend.failDisableSubtitle = true;
    await expectLater(session.selectSubtitle(local), throwsStateError);
    expect(native.externalLoads.length, loadsBefore);
    expect(backend.subtitleDisables, disablesBefore + 1);
    expect(session.snapshot.selectedSubtitleId, live);
    expect(session.snapshot.subtitleOverlayId, live);
    backend.failDisableSubtitle = false;
    backend.failSelectSubtitle = true;
    final disabled = backend.subtitleDisables;
    await expectLater(session.selectSubtitle(embedded), throwsStateError);
    expect(session.snapshot.selectedSubtitleId, live);
    expect(session.snapshot.subtitleOverlayId, live);
    expect(backend.subtitleDisables, greaterThan(disabled));

    final delayed = backend.subtitleSelectGate = Completer<void>();
    final first = expectLater(session.selectSubtitle(embedded), throwsStateError);
    await pumpEventQueue();
    final newer = session.selectSubtitle(null);
    delayed.complete();
    await Future.wait([first, newer]);
    expect(session.snapshot.selectedSubtitleId, isNull);
    expect(session.snapshot.subtitleOverlayId, isNull);
    backend.failSelectSubtitle = false;
    await session.selectSubtitle(local);
    for (final disable in [false, true]) {
      final gate = Completer<void>();
      if (disable) {
        backend.subtitleDisableGate = gate;
        backend.failDisableSubtitle = true;
      } else {
        backend.subtitleSelectGate = gate;
        backend.failSelectSubtitle = true;
      }
      final failure = expectLater(session.selectSubtitle(disable ? null : embedded), throwsStateError);
      await pumpEventQueue();
      expect(session.snapshot.selectedSubtitleId, local);
      gate.complete();
      await failure;
      expect(session.snapshot.selectedSubtitleId, local);
      backend.failDisableSubtitle = false;
      backend.failSelectSubtitle = false;
    }
    await session.selectSubtitle(embedded);
    expect(session.snapshot.selectedSubtitleId, embedded);
    await session.selectSubtitle(null);
    expect(session.snapshot.selectedSubtitleId, isNull);
    // The real manager reopens the source when runtime switching is unavailable.
    backend.runtimeTracks = false;
    final previousGeneration = session.snapshot.generation;
    await session.selectSubtitle(embedded);
    expect(session.snapshot.generation, greaterThan(previousGeneration));
    expect(input.subtitleSource!.subtitleSwitchFrom, previousGeneration);
    final generationWithOld = session.snapshot.generation;
    await input.setLiveSubtitle('first-live', generation: generationWithOld, select: true);
    final generationWithoutOld = session.snapshot.generation;
    expect(generationWithoutOld, greaterThan(generationWithOld));
    await input.setLiveSubtitle('rebound-live', generation: generationWithoutOld, select: true);
    expect(session.snapshot.generation, generationWithoutOld);
    expect(session.snapshot.subtitleOverlayId, 'rebound-live');
  });
  test('live selection waits for native off before drawing and late sidecar selection yields to cancellation or the viewer', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: _Client(), native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    final input = session as PlaybackSubtitleInput, gen = session.snapshot.generation;
    final old = await input.registerExternalSubtitle('file:///old.srt', generation: gen);
    final formal = await input.registerExternalSubtitle('file:///generated.srt', generation: gen);
    await session.selectSubtitle(old);
    for (final action in ['cancel', 'old', 'new']) {
      final live = '$gen:live-$action';
      final off = backend.subtitleDisableGate = Completer<void>();
      final start = input.setLiveSubtitle(live, generation: gen, select: true);
      expect(session.snapshot.selectedSubtitleId, live);
      expect(session.snapshot.subtitleOverlayId, isNull);
      final before = backend.subtitleDisables;
      off.complete();
      await start;
      expect(backend.subtitleDisables, greaterThan(before));
      expect(session.snapshot.subtitleOverlayId, live);

      final gate = native.selectGate = Completer<void>();
      final entered = native.selecting = Completer<void>();
      final handoff = input.endLiveSubtitle(live, replacementId: formal);
      await entered.future;
      expect(session.snapshot.subtitleOverlayId, isNull);
      final disablesBeforeChoice = backend.subtitleDisables;
      final superseding = switch (action) {
        'cancel' => input.endLiveSubtitle(live),
        'old' => session.selectSubtitle(old),
        _ => input.setLiveSubtitle('$gen:new', generation: gen, select: true),
      };
      gate.complete();
      await Future.wait([handoff, superseding]);
      expect(session.snapshot.selectedSubtitleId, switch (action) {
        'cancel' || 'old' => old, _ => '$gen:new',
      });
      expect(session.snapshot.subtitleTracks.any((t) => t.id == live), isFalse);
      if (action == 'new') {
        expect(backend.subtitleDisables, greaterThan(disablesBeforeChoice));
      } else {
        expect(native.externalLoads.last, (gen, 'file:///old.srt', true));
      }
    }
  });
  test(
    'Anime4K defaults follow known anime library and latest preferences without extra item reads',
    () async {
      final backend = _Backend();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      final client = _Client();
      client.itemsApi.metadata.addAll({
        'anime': {'Type': 'Episode', 'LibraryId': 'anime-library'},
        'other': {
          'Type': 'Episode',
          'LibraryId': 'drama-library',
          'Genres': ['Animation'],
          'Language': 'jpn',
        },
      });
      var defaults = (anime: true, other: false);
      final adapter = MoonfinPlaybackAdapter(
        manager: manager,
        client: client,
        native: native,
        audioInput: _Audio(),
        anime4kForAnime: true,
        anime4kForOther: false,
        anime4kDefaults: () => defaults,
        isAnimeItem: (raw) => raw['LibraryId'] == 'anime-library',
        redirectCache: PlaybackRedirectCache(
          request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
        ),
      );
      for (final item in ['anime', 'other', 'anime']) {
        if (native.animeOptions.length == 2) defaults = (anime: false, other: true);
        final session = adapter.open(PlayTarget(itemId: item));
        await pumpEventQueue(times: 30);
        await session.close();
      }
      expect(native.animeOptions, [true, false, false]);
      expect(client.itemsApi.reads, 3);
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    },
  );
  test('real resolver/reporting ownership, generation-filtered first frame and repeatable close', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final oldResolver = _OriginalResolver();
    manager.setResolver(oldResolver);
    final native = _Native(backend);
    final audio = _Audio();
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: audio,
      redirectCache: PlaybackRedirectCache(
        request: (uri, headers) async {
          redirects++;
          expect(headers, {'User-Agent': embyViewPlaybackUserAgent});
          return RedirectReply(302, Uri.parse('https://cdn.test/movie'));
        },
      ),
    );
    await adapter.prepare('movie');
    expect(client.playbackApi.starts, isEmpty);
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 10)));
    await pumpEventQueue(times: 30);
    expect(redirects, 1);
    expect(client.playbackApi.starts, hasLength(1), reason: '${session.snapshot.failure}');
    expect(client.playbackApi.starts.single['PositionTicks'], 6000000000);
    final input = session as PlaybackSubtitleInput;
    final source = input.subtitleSource!;
    expect(source.itemFilePath, '/library/movie.strm');
    expect(source.userAgent, embyViewPlaybackUserAgent);
    final externalId = await input.registerExternalSubtitle(
      'file:///subtitles/chinese.srt',
      generation: source.generation,
      title: '中文',
      source: PlaybackTrackSource.ai,
    );
    expect(session.snapshot.selectedSubtitleId, isNull);
    expect(native.externalLoads.single.$3, isFalse);
    final repeated = await input.registerExternalSubtitle(
      'file:///subtitles/chinese.srt',
      generation: source.generation,
      title: '中文',
      source: PlaybackTrackSource.ai,
    );
    expect(repeated, externalId);
    expect(session.snapshot.subtitleTracks, hasLength(1));
    expect(session.snapshot.subtitleTracks.last.source, PlaybackTrackSource.ai);
    await input.setLiveSubtitle(externalId, generation: source.generation, select: true);
    expect(session.snapshot.subtitleTracks, hasLength(1));
    expect(session.snapshot.subtitleOverlayId, externalId);
    final enlarged = await input.registerExternalSubtitle(
      'file:///subtitles/chinese-resumed.srt', generation: source.generation, title: '中文',
      source: PlaybackTrackSource.ai, liveTrackId: externalId, contentKey: 'zh:resumed',
    );
    expect(enlarged, externalId);
    expect(session.snapshot.subtitleTracks, hasLength(1));
    await input.endLiveSubtitle(externalId, replacementId: enlarged);
    expect(session.snapshot.selectedSubtitleId, externalId);
    expect(session.snapshot.subtitleTracks, hasLength(1));
    expect(native.externalLoads.last.$2, 'file:///subtitles/chinese-resumed.srt');
    await session.selectSubtitle(null);
    expect(session.snapshot.selectedSubtitleId, isNull);
    await session.selectSubtitle(externalId);
    expect(session.snapshot.selectedSubtitleId, externalId);
    expect(native.externalLoads.last.$3, isTrue);
    expect(session.snapshot.firstFrameLatency, isNull);
    native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation - 1, firstFrame: true));
    await pumpEventQueue(times: 3);
    expect(session.snapshot.firstFrameLatency, isNull);
    native.events.add(NativePlaybackSnapshot(sourceGeneration: native.generation, firstFrame: true));
    await pumpEventQueue(times: 3);
    expect(session.snapshot.firstFrameLatency, isNotNull);
    client.playbackApi.stopGate = Completer<void>();
    final first = session.close();
    final second = session.close();
    expect(identical(first, second), isTrue);
    var closed = false;
    first.then((_) {
      closed = true;
    });
    await pumpEventQueue(times: 5);
    expect(closed, isFalse);
    client.playbackApi.stopGate!.complete();
    await first;
    expect(client.playbackApi.stops, hasLength(1));
    expect(client.playbackApi.stops.single['PositionTicks'], 6000000000);
    expect(audio.stops, 1);
    await manager.playItems([
      {'Id': 'old-route', 'Type': 'Movie'},
    ]);
    expect(oldResolver.calls, 1);
    expect(manager.sourceFailureRecovery, isNull);
    await manager.stop();
    await adapter.dispose();
    await native.events.close();
    manager.dispose();
  });

  test('close before pending metadata prevents source open and reports', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.gate = Completer<Map<String, dynamic>>();
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
    );
    final session = adapter.open(const PlayTarget(itemId: 'old'));
    await pumpEventQueue(times: 4);
    await session.close();
    client.itemsApi.gate!.complete({'Id': 'old', 'Type': 'Movie'});
    await pumpEventQueue(times: 20);
    expect(backend.urls, isEmpty);
    expect(client.playbackApi.starts, isEmpty);
    await adapter.dispose();
    await native.events.close();
    manager.dispose();
  });

  test('player snapshot maps series artwork and selected audio independently of the server display title', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['20806'] = {
      'Type': 'Episode', 'Name': '第 2 集', 'IndexNumber': 2, 'ParentIndexNumber': 1,
      'SeriesId': '20800', 'SeriesName': '北斗神拳 拳王军杂兵们的挽歌', 'SeasonId': '20804',
      'ImageTags': {'Logo': 'episode'}, 'ParentLogoItemId': '20800', 'ParentLogoImageTag': 'series',
    };
    client.playbackApi.audio.addAll({
      'Codec': 'eac3', 'ChannelLayout': 'stereo', 'Channels': 2, 'DisplayTitle': 'Japanese EAC3 stereo (默认)',
    });
    client.playbackApi.subtitles.add({
      'Type': 'Subtitle', 'Index': 3, 'Codec': 'subrip', 'Language': 'tur', 'DisplayTitle': 'Turkish (SUBRIP)',
      'Title': 'Forced (SDH)', 'IsDefault': true,
    });
    final adapter = MoonfinPlaybackAdapter(
      manager: manager, client: client, native: native, audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(request: (_, _) async => RedirectReply(302, Uri.parse('https://fixture.115cdn.net/video'))),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: '20806'));
    await pumpEventQueue(times: 30);
    final snap = session.snapshot;
    expect(snap.item?.seriesName, '北斗神拳 拳王军杂兵们的挽歌');
    expect(snap.item?.seasonNumber, 1);
    expect(snap.item?.art.logo?.id, '20800:Logo:0');
    expect(snap.quality?.origin, MediaOrigin.direct115);
    expect(snap.quality?.resolution, '1080p');
    expect(snap.quality?.audioLabel, 'DD+ 2.0');
    expect(snap.subtitleTracks.single.qualifiers, ['强制', 'SDH', '默认']);
    expect(snap.subtitleTracks.single.isForced, isFalse); // Display hints do not change auto-selection.
  });

  test('real 115 session refreshes once at position, retires old tracks and refuses the next failure', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/${++redirects}')),
      ),
    );
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    final generation = session.snapshot.generation;
    final oldTrack = session.snapshot.audioTracks.single.id;
    final externalId = await (session as PlaybackSubtitleInput).registerExternalSubtitle(
      'file:///subtitles/retained.srt',
      generation: generation,
    );
    await (session as PlaybackSubtitleInput).registerExternalSubtitle(
      'file:///subtitles/unselected.srt',
      generation: generation,
    );
    await session.selectSubtitle(externalId);
    backend.at = const Duration(minutes: 10);
    await session.pause();
    native.selecting = Completer<void>();
    native.selectGate = Completer<void>();
    addTearDown(() {
      if (!native.selectGate!.isCompleted) native.selectGate!.complete();
    });
    backend.errors.add({'event': 'error', 'status': 403});
    await native.selecting!.future.timeout(const Duration(seconds: 5));
    expect(redirects, 2);
    expect(backend.starts.last, const Duration(minutes: 10));
    expect(backend.playing, isFalse);
    expect(session.snapshot.generation, greaterThan(generation));
    expect(session.snapshot.selectedSubtitleId, isNull);
    final nextChoice = session.snapshot.subtitleTracks.last.id;
    final chooseOther = session.selectSubtitle(nextChoice);
    native.selectGate!.complete();
    await chooseOther;
    expect(native.externalLoads.where((load) => load.$1 == native.generation).map((load) => (load.$2, load.$3)), [
      ('file:///subtitles/retained.srt', false),
      ('file:///subtitles/unselected.srt', false),
      ('file:///subtitles/retained.srt', true),
      ('file:///subtitles/unselected.srt', true),
    ]);
    expect(session.snapshot.selectedSubtitleId, nextChoice);
    expect(session.snapshot.subtitleTracks, hasLength(2));
    await expectLater(session.selectSubtitle(externalId), throwsA(isA<Exception>()));
    await expectLater(session.selectAudio(oldTrack), throwsA(isA<Exception>()));
    backend.errors.add({'event': 'error', 'status': 403});
    await pumpEventQueue(times: 40);
    expect(redirects, 2);
    expect(session.snapshot.phase, PlaybackPhase.failed);
    await session.close();
    await adapter.dispose();
    await native.events.close();
    manager.dispose();
  });

  test('opening timeout spends exactly one retry without nested transcode recovery', () async {
    final backend = _Backend()..failOpen = true;
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/${++redirects}')),
      ),
    );
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 40);
    expect(redirects, 2);
    expect(backend.urls, hasLength(2));
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(client.playbackApi.starts, isEmpty);
    await session.close();
    await adapter.dispose();
    await native.events.close();
    manager.dispose();
  });

  test('close drains retired progress and its final compensating Stop before shared auth changes', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    final api = client.playbackApi;
    api.currentUser = () => client.userId;
    api.progressGate = Completer<void>();
    api.compensationStopGate = Completer<void>();
    api.compensationStopNumber = 3;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
      ),
    );
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    await session.setVolume(.5);
    expect(api.progresses, hasLength(1));
    // A source replacement retires the generation while its Progress is in flight.
    backend.errors.add({'event': 'error', 'status': 403});
    await pumpEventQueue(times: 30);
    expect(api.stops, hasLength(1));
    expect(backend.urls, hasLength(2));
    var closed = false;
    final closing = adapter.dispose().then((_) {
      closed = true;
      client.userId = 'other';
    });
    await pumpEventQueue(times: 10);
    expect(api.stops, hasLength(2));
    expect(closed, isFalse);
    api.progressGate!.complete();
    await pumpEventQueue(times: 10);
    expect(api.stops, hasLength(3));
    expect(closed, isFalse);
    expect(client.userId, 'sfw');
    api.compensationStopGate!.complete();
    await closing;
    expect(api.stopUsers, ['sfw', 'sfw', 'sfw']);
    expect(client.userId, 'other');
    await native.events.close();
    manager.dispose();
  });

  test('asynchronous native startup 403 cannot be ready from a positive resume position', () async {
    final backend = _Backend()..asyncFailureOpens = 2;
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/${++redirects}')),
      ),
    );
    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 10)));
    await pumpEventQueue(times: 40);
    expect(redirects, 2);
    expect(backend.urls, hasLength(2));
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(client.playbackApi.starts, isEmpty);
    expect(adapter.diagnostics.records.where((event) => event.event == 'ready'), isEmpty);
    await session.close();
    await adapter.dispose();
    await native.events.close();
    manager.dispose();
  });

  test('native replacement error during address recovery cannot be swallowed as ready', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (uri, _) async => RedirectReply(
          302, uri.replace(path: '/resolved-media'),
        ),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });
    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    expect(manager.bringupState.phase, PlaybackBringupPhase.ready);
    expect(client.playbackApi.starts, hasLength(1));

    // A fresh native source fails while the old-source teardown guard is
    // still active. Its scoped terminal fact belongs to the replacement.
    backend.asyncFailureOpens = 2;
    backend.openErrorEvent = {
      'event': 'error',
      'sourceGeneration': session.snapshot.generation + 1,
      'evSourceToken': 2,
      'errorCodeName': 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
      'message': 'UnrecognizedInputFormatException',
    };
    backend.errors.add({'event': 'error', 'status': 403});
    await pumpEventQueue(times: 50);

    expect(backend.urls, hasLength(2));
    expect(manager.bringupState.phase, PlaybackBringupPhase.failed);
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(session.snapshot.failure?.reason, '无法打开媒体 · 媒体格式不支持');
    expect(session.snapshot.failure?.retryable, isTrue);
    expect(client.playbackApi.starts, hasLength(1));
    expect(adapter.diagnostics.records.where((event) => event.event == 'ready'), hasLength(1));
    await session.close();
  });

  for (final stage in PlaybackFailureStage.values) {
    test('start failure ${stage.name} retains safe cause and visible reason', () async {
      const signedUrl = 'https://media.test/video?api_key=api-secret&token=token-secret&sign=signature-secret';
      final backend = _Backend();
      final manager = PlaybackManager()..setBackend(backend);
      final native = _Native(backend);
      final client = _Client();
      final log = _RecordingDiagnosticsLog();
      var failRedirect = false;
      switch (stage) {
        case PlaybackFailureStage.playbackInfo:
          final options = RequestOptions(path: signedUrl);
          client.playbackApi.playbackInfoError = DioException(
            requestOptions: options,
            response: Response(requestOptions: options, statusCode: 502),
            type: DioExceptionType.badResponse,
            message: signedUrl,
          );
        case PlaybackFailureStage.redirect:
          failRedirect = true;
        case PlaybackFailureStage.opening:
          backend.asyncFailureOpens = 10;
          backend.openErrorEvent = {
            'event': 'error',
            'code': 4005,
            'errorCodeName': 'ERROR_CODE_DECODING_FORMAT_UNSUPPORTED',
            'message': 'Decoder unsupported: $signedUrl',
          };
      }
      final adapter = MoonfinPlaybackAdapter(
        manager: manager,
        client: client,
        native: native,
        audioInput: _Audio(),
        diagnosticLog: log,
        redirectCache: PlaybackRedirectCache(request: (_, _) async {
          if (failRedirect) throw HttpException('HTTP 502', uri: Uri.parse(signedUrl));
          return RedirectReply(302, Uri.parse(signedUrl));
        }),
      );
      addTearDown(() async {
        await adapter.dispose();
        await native.events.close();
        manager.dispose();
      });
      final session = adapter.open(const PlayTarget(itemId: 'movie'));
      await pumpEventQueue(times: 40);
      expect(session.snapshot.phase, PlaybackPhase.failed);
      final failure = session.snapshot.failure! as PlaybackStartFailure;
      expect(failure.stage, stage);
      expect(failure.retryable, isTrue);
      expect(failure.reason, switch (stage) {
        PlaybackFailureStage.playbackInfo => '播放信息解析失败 · 502',
        PlaybackFailureStage.redirect => '片源地址获取失败 · 502',
        PlaybackFailureStage.opening => '无法打开媒体 · 解码器不支持',
      });
      final line = log.lines.singleWhere((line) => line.startsWith('ERROR [playback] failed'));
      expect(line, contains('stage: ${stage.name}'));
      expect(line, contains(switch (stage) {
        PlaybackFailureStage.playbackInfo => 'DioException',
        PlaybackFailureStage.redirect => 'HttpException',
        PlaybackFailureStage.opening => 'errorCode=4005',
      }));
      if (stage != PlaybackFailureStage.opening) expect(line, contains('httpStatus: 502'));
      for (final secret in ['api_key', 'api-secret', 'token-secret', 'signature-secret', signedUrl]) {
        expect(log.lines.join('\n'), isNot(contains(secret)));
        expect(failure.reason, isNot(contains(secret)));
      }
      client.playbackApi.playbackInfoError = null;
      failRedirect = false;
      backend.asyncFailureOpens = 0;
      await session.retryOpen();
      await pumpEventQueue(times: 40);
      expect(session.snapshot.phase, isNot(PlaybackPhase.failed));
      expect(session.snapshot.failure, isNull);
    });
  }

  test('missing redirect location is explained without exposing its URL', () {
    final cause = PlaybackFailureCause.fromError(
      PlaybackFailureStage.redirect, const HttpException('Missing media redirect'));
    expect(cause.reason, '片源地址获取失败 · 跳转缺少地址');
    expect(cause.diagnostic, contains('missingLocation'));
  });

  test('115 HTTP 403 redirect failure exposes structured rate-limit metadata and retryOpen fetches fresh address', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async {
          redirects++;
          if (redirects == 1) return const RedirectReply(403);
          return RedirectReply(302, Uri.parse('https://cdn.115.com/fresh-$redirects'));
        },
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    expect(redirects, 1);
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(session.snapshot.failure?.httpStatus, 403);
    expect(session.snapshot.failure?.isRateLimited, isTrue);
    expect(session.snapshot.failure?.sourceLabel, '115 网盘');
    expect(session.snapshot.failure?.reason, '115 暂时限制了播放');

    await session.retryOpen();
    await pumpEventQueue(times: 30);
    expect(redirects, 2);
    expect(session.snapshot.phase, isNot(PlaybackPhase.failed));
    expect(session.snapshot.failure, isNull);
    expect(Uri.parse(backend.urls.last).host, 'cdn.115.com');
    expect(Uri.parse(backend.urls.last).path, '/fresh-2');
    expect(adapter.diagnostics.records.where((e) => e.event == 'resolved').last.cacheHit, isFalse);
  });

  test('retryOpen invalidates cached redirect after backend 403 exhaustion and re-resolves a new address', () async {
    final backend = _Backend()..asyncFailureOpens = 2;
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/attempt-${++redirects}')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 4)));
    await pumpEventQueue(times: 40);
    expect(redirects, 2);
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(session.snapshot.failure?.httpStatus, 403);
    expect(session.snapshot.failure?.isRateLimited, isTrue);
    expect(session.snapshot.failure?.sourceLabel, '115 网盘');

    await session.retryOpen();
    await pumpEventQueue(times: 40);
    expect(redirects, 3);
    expect(session.snapshot.phase, isNot(PlaybackPhase.failed));
    expect(Uri.parse(backend.urls.last).host, 'cdn.115.com');
    expect(Uri.parse(backend.urls.last).path, '/attempt-3');
    expect(backend.starts.last, const Duration(minutes: 4));
    expect(adapter.diagnostics.records.where((e) => e.event == 'resolved').last.cacheHit, isFalse);
  });

  test('switching server baseUrl on same session keeps MoonfinPlaybackAdapter working and uses new address', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['local1'] = {
      'Type': 'Movie',
      'Name': 'Local Movie',
      'Path': '/mnt/media/local.mkv',
      'ImageTags': {'Primary': 'img1'},
    };
    client.playbackApi.sourcePatch = {
      'Path': '/mnt/media/local.mkv',
      'IsRemote': false,
      'Protocol': 'File',
      'DirectStreamUrl': '/Videos/local1/stream?Static=true',
    };
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    // Switch to backup address on same server/user/token session.
    client.baseUrl = 'https://backup.ts.net:8920';

    final session = adapter.open(const PlayTarget(itemId: 'local1'));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.phase, isNot(PlaybackPhase.failed));
    expect(backend.urls.last, startsWith('https://backup.ts.net:8920/'));
    expect(session.snapshot.quality?.origin, MediaOrigin.nasLocal);
    final poster = session.snapshot.item?.art.poster.layers.first.source.image as CachedNetworkImageProvider?;
    expect(poster?.url, startsWith('https://backup.ts.net:8920/'));
    await session.close();
  });

  test('non-115 HTTP 403 does not report 115 rate limiting', () async {
    final backend = _Backend()..asyncFailureOpens = 2;
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['local403'] = {
      'Type': 'Movie',
      'Name': 'Local Movie',
      'Path': '/mnt/media/local.mkv',
    };
    client.playbackApi.sourcePatch = {
      'Path': '/mnt/media/local.mkv',
      'IsRemote': false,
      'Protocol': 'File',
      'DirectStreamUrl': '/Videos/local403/stream?Static=true',
    };
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'local403'));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.phase, PlaybackPhase.failed);
    expect(session.snapshot.failure?.httpStatus, 403);
    expect(session.snapshot.failure?.isRateLimited, isFalse);
    expect(session.snapshot.failure?.code, isNot('rateLimited115'));
    expect(session.snapshot.failure?.sourceLabel, isNull);
    await session.close();
  });

  test('startup audio and subtitle selectors apply LocalPreferences and restore previous selectors on close', () async {
    final backend = _Backend();
    int? prevAudio(List<Map<String, dynamic>> s, int? e) => 99;
    int? prevSub(List<Map<String, dynamic>> s, List<Map<String, dynamic>> a, int? e) => 88;
    final manager = PlaybackManager()
      ..setBackend(backend)
      ..audioTrackSelector = prevAudio
      ..subtitleTrackSelector = prevSub;
    final native = _Native(backend);
    final client = _Client();
    client.playbackApi.streamsOverride = [
      {'Type': 'Video', 'Index': 0, 'Width': 1920},
      {'Type': 'Audio', 'Index': 1, 'Language': 'eng', 'Channels': 6, 'IsDefault': true},
      {'Type': 'Audio', 'Index': 2, 'Language': 'jpn', 'Channels': 2},
      {'Type': 'Subtitle', 'Index': 3, 'Language': 'eng', 'Codec': 'srt', 'IsDefault': true},
      {'Type': 'Subtitle', 'Index': 4, 'Language': 'chi', 'Title': '简体中文', 'Codec': 'ass'},
      {'Type': 'Subtitle', 'Index': 5, 'Language': 'jpn', 'Codec': 'srt'},
    ];
    var currentPrefs = const LocalPreferences(
      audioLanguages: ['ja', 'en'],
      subtitleLanguages: ['zh', 'en'],
      subtitleAutoMode: SubtitleAutoMode.always,
    );
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      preferences: () => currentPrefs,
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/movie')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    Future<PlaybackSession> openReady() async {
      final session = adapter.open(const PlayTarget(itemId: 'movie'));
      await pumpEventQueue(times: 30);
      expect(session.snapshot.phase, isNot(PlaybackPhase.failed));
      expect(session.snapshot.generation, greaterThan(0));
      return session;
    }

    // 1. Selects preferred audio (jpn -> 2) and preferred subtitle (chi -> 4).
    var session = await openReady();
    expect(session.snapshot.selectedAudioId, '${session.snapshot.generation}:2');
    expect(session.snapshot.selectedSubtitleId, '${session.snapshot.generation}:4');

    // Manual switch takes effect immediately without selector overriding it.
    await session.selectSubtitle('${session.snapshot.generation}:5');
    expect(session.snapshot.selectedSubtitleId, '${session.snapshot.generation}:5');
    await session.close();

    // Closing session restores previous upstream selectors.
    expect(identical(manager.audioTrackSelector, prevAudio), isTrue);
    expect(identical(manager.subtitleTrackSelector, prevSub), isTrue);

    // 2. foreignOnly with native audio (jpn matches preferred audio ['ja']) keeps subtitles off.
    currentPrefs = const LocalPreferences(
      audioLanguages: ['ja'],
      subtitleLanguages: ['zh', 'en'],
      subtitleAutoMode: SubtitleAutoMode.foreignOnly,
    );
    session = await openReady();
    expect(session.snapshot.selectedAudioId, '${session.snapshot.generation}:2');
    expect(session.snapshot.selectedSubtitleId, isNull);
    await session.close();

    // 3. foreignOnly with foreign audio (eng audio when user prefers zh) enables zh subtitle.
    currentPrefs = const LocalPreferences(
      audioLanguages: [],
      subtitleLanguages: ['zh', 'en'],
      subtitleAutoMode: SubtitleAutoMode.foreignOnly,
    );
    session = await openReady();
    expect(session.snapshot.selectedAudioId, '${session.snapshot.generation}:1'); // IsDefault eng
    expect(session.snapshot.selectedSubtitleId, '${session.snapshot.generation}:4'); // zh
    await session.close();

    // 4. SubtitleAutoMode.off leaves subtitles disabled.
    currentPrefs = const LocalPreferences(
      audioLanguages: ['ja'],
      subtitleLanguages: ['zh', 'en'],
      subtitleAutoMode: SubtitleAutoMode.off,
    );
    session = await openReady();
    expect(session.snapshot.selectedSubtitleId, isNull);
    await session.close();
  });

  test('open() selects requested mediaSourceId with resume position and queues sequential collection items', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['movie'] = {
      'MediaSources': [
        {'Id': 'uhd', 'Path': 'https://redirect.test/uhd'},
        {'Id': 'nas', 'Path': '/mnt/media/nas.mkv'},
      ],
    };
    client.playbackApi.mediaSourcesOverride = [
      {
        'Id': 'uhd',
        'Path': 'https://redirect.test/uhd',
        'IsRemote': true,
        'Protocol': 'Http',
        'SupportsDirectPlay': true,
        'MediaStreams': [
          {'Type': 'Video', 'Index': 0, 'Width': 3840},
          {'Type': 'Audio', 'Index': 1, 'Language': 'eng'},
        ],
      },
      {
        'Id': 'nas',
        'Path': '/mnt/media/nas.mkv',
        'IsRemote': false,
        'Protocol': 'File',
        'SupportsDirectPlay': true,
        'MediaStreams': [
          {'Type': 'Video', 'Index': 0, 'Width': 1920},
          {'Type': 'Audio', 'Index': 1, 'Language': 'eng'},
        ],
      },
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (uri, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com${uri.path}')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    // Resume movie with switched version ('nas') preserves resume startAt and selects 'nas' mediaSourceId
    final session = adapter.open(
      const PlayTarget(itemId: 'movie', startAt: Duration(minutes: 42), mediaSourceId: 'nas'),
    );
    await pumpEventQueue(times: 30);
    expect(client.playbackApi.requestedMediaSourceIds, contains('nas'));
    expect(session.snapshot.mediaSourceId, 'nas');
    expect(backend.starts.last, const Duration(minutes: 42));
    await session.close();

    // Sequential collection queue starts at item 2 and queues item 3 as next
    client.playbackApi.mediaSourcesOverride = null;
    final seqSession = adapter.open(
      const PlayTarget(itemId: 'm2', queueItemIds: ['m1', 'm2', 'm3']),
    );
    await pumpEventQueue(times: 30);
    expect(seqSession.snapshot.target.itemId, 'm2');
    expect(seqSession.snapshot.nextEpisode?.id, 'm3');
    await seqSession.close();
  });

  test('setZoomMode wires AetherVideoView, PlaybackStats tracks audio/subtitle switches, and chapters preserve index and thumbnails', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.itemsApi.metadata['stats_movie'] = {
      'Path': '/mnt/nas/Movies/Dune.2021.mkv',
      'Chapters': [
        {'StartPositionTicks': 6000000000, 'Name': '后段', 'ImageTag': 'img-late'},
        {'StartPositionTicks': 0, 'Name': '开场', 'ImageTag': 'img-open'},
        {'StartPositionTicks': 3000000000, 'Name': '中段'},
      ],
      'MediaSources': [
        {
          'Id': 'source',
          'Path': '/mnt/nas/Movies/Dune.2021.mkv',
          'Container': 'mkv',
          'Size': 32212254720,
          'Bitrate': 45000000,
        },
      ],
    };
    client.playbackApi.sourcePatch = {
      'Path': '/mnt/nas/Movies/Dune.2021.mkv',
      'IsRemote': false,
      'Protocol': 'File',
      'Container': 'mkv',
      'Size': 32212254720,
      'Bitrate': 45000000,
    };
    client.playbackApi.streamsOverride = [
      {
        'Type': 'Video',
        'Index': 0,
        'Codec': 'hevc',
        'Profile': 'Main 10',
        'Width': 3840,
        'Height': 2160,
        'RealFrameRate': 23.976,
        'VideoRangeType': 'DOVI',
        'BitRate': 42000000,
      },
      {
        'Type': 'Audio',
        'Index': 1,
        'Language': 'eng',
        'Codec': 'truehd',
        'Channels': 8,
        'ChannelLayout': '7.1',
        'SampleRate': 48000,
        'BitRate': 4100000,
        'IsDefault': true,
      },
      {
        'Type': 'Audio',
        'Index': 2,
        'Language': 'jpn',
        'Codec': 'eac3',
        'Channels': 6,
        'ChannelLayout': '5.1',
        'SampleRate': 48000,
        'BitRate': 768000,
      },
      {
        'Type': 'Subtitle',
        'Index': 3,
        'Language': 'chi',
        'DisplayTitle': '简体中文 (SUBRIP)',
        'Codec': 'subrip',
        'IsExternal': false,
        'IsDefault': true,
      },
      {
        'Type': 'Subtitle',
        'Index': 4,
        'Language': 'eng',
        'DisplayTitle': 'English External',
        'Codec': 'srt',
        'IsExternal': true,
        'DeliveryUrl': '/Videos/stats_movie/source/Subtitles/4/Stream.srt',
      },
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'stats_movie'));
    await pumpEventQueue(times: 30);

    // 1. ZoomMode default & transitions map to fit / autoCrop / stretch on AetherVideoView.
    expect(session.snapshot.zoomMode, VideoZoomMode.fit);
    expect((session.videoSurface() as AetherVideoView).zoomMode, 'fit');
    await session.setZoomMode(VideoZoomMode.fill);
    expect(session.snapshot.zoomMode, VideoZoomMode.fill);
    expect((session.videoSurface() as AetherVideoView).zoomMode, 'autoCrop');
    await session.setZoomMode(VideoZoomMode.stretch);
    expect(session.snapshot.zoomMode, VideoZoomMode.stretch);
    expect((session.videoSurface() as AetherVideoView).zoomMode, 'stretch');

    // 2. Chapters keep pre-sort original index and chapter thumbnail ArtworkRef.
    expect(session.snapshot.chapters.map((c) => (c.name, c.index)).toList(), [
      ('开场', 1),
      ('中段', 2),
      ('后段', 0),
    ]);
    final openThumb = session.snapshot.chapters[0].thumbnail!.image as CachedNetworkImageProvider;
    expect(openThumb.url, contains('/Items/stats_movie/Images/Chapter/1'));
    expect(openThumb.url, contains('tag=img-open'));
    expect(openThumb.url, contains('maxWidth=480'));
    expect(session.snapshot.chapters[1].thumbnail, isNull);
    final lateThumb = session.snapshot.chapters[2].thumbnail!.image as CachedNetworkImageProvider;
    expect(lateThumb.url, contains('/Items/stats_movie/Images/Chapter/0'));
    expect(lateThumb.url, contains('tag=img-late'));
    expect((await session.thumbnailAt(const Duration(seconds: 100)))!.image,
        same(session.snapshot.chapters[0].thumbnail));
    expect(await session.thumbnailAt(const Duration(seconds: 300)), isNull);
    expect(await session.thumbnailAt(const Duration(seconds: 599)), isNull);
    expect((await session.thumbnailAt(const Duration(seconds: 600)))!.image,
        same(session.snapshot.chapters[2].thumbnail));

    // 3. PlaybackStats captures play method, video/audio/subtitle/file metadata.
    final stats = session.snapshot.stats!;
    expect(stats.playMethod, PlaybackMethod.directPlay);
    expect(stats.transcodeReasons, isEmpty);
    expect(stats.videoCodec, 'hevc');
    expect(stats.videoProfile, 'Main 10');
    expect(stats.videoWidth, 3840);
    expect(stats.videoHeight, 2160);
    expect(stats.videoFrameRate, closeTo(23.976, 0.001));
    expect(stats.videoBitrateBps, 42000000);
    expect(stats.audioCodec, 'truehd');
    expect(stats.audioChannels, 8);
    expect(stats.audioChannelLayout, '7.1');
    expect(stats.audioSampleRate, 48000);
    expect(stats.audioBitrateBps, 4100000);
    expect(stats.subtitleTitle, '简体中文 (SUBRIP)');
    expect(stats.subtitleFormat, 'subrip');
    expect(stats.subtitleSource, PlaybackTrackSource.embedded);
    expect(stats.container, 'mkv');
    expect(stats.fileSizeBytes, 32212254720);
    expect(stats.fileName, 'Dune.2021.mkv');
    expect(stats.origin, MediaOrigin.nasLocal);

    // 4. Switching audio and subtitle updates PlaybackStats in snapshot.
    await session.selectAudio('${session.snapshot.generation}:2');
    expect(session.snapshot.stats!.audioCodec, 'eac3');
    expect(session.snapshot.stats!.audioChannels, 6);
    expect(session.snapshot.stats!.audioChannelLayout, '5.1');

    await session.selectSubtitle('${session.snapshot.generation}:4');
    expect(session.snapshot.stats!.subtitleTitle, 'English External');
    expect(session.snapshot.stats!.subtitleFormat, 'srt');
    expect(session.snapshot.stats!.subtitleSource, PlaybackTrackSource.embyExternal);

    await session.selectSubtitle(null);
    expect(session.snapshot.stats!.subtitleTitle, isNull);
    expect(session.snapshot.stats!.subtitleSource, isNull);

    await session.close();
  });

  test('open consumes prepared 115 redirect so mid-playback starvation re-resolution fetches a fresh address', () async {
    var now = DateTime.utc(2026, 1, 1, 0, 0, 0);
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    manager.clock = () => now;
    final native = _Native(backend);
    final client = _Client();
    var redirects = 0;
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/${++redirects}?t=$redirects')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      await backend.durations.close();
      await backend.completed.close();
      manager.dispose();
    });

    await adapter.prepare('movie');
    expect(redirects, 1);

    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    expect(redirects, 1);
    expect(backend.urls, ['https://cdn.115.com/1?t=1']);
    final openTiming = adapter.diagnostics.records.lastWhere((t) => t.event == 'resolved');
    expect(openTiming.cacheHit, isTrue);

    backend.durations.add(const Duration(minutes: 30));
    backend.at = const Duration(minutes: 5);
    backend.positions.add(const Duration(minutes: 5));
    await pumpEventQueue(times: 10);
    now = now.add(const Duration(seconds: 10));
    backend.completed.add(true);
    await pumpEventQueue(times: 40);

    expect(redirects, 2);
    expect(backend.urls, ['https://cdn.115.com/1?t=1', 'https://cdn.115.com/2?t=2']);
    final recoveredTiming = adapter.diagnostics.records.lastWhere((t) => t.event == 'resolved');
    expect(recoveredTiming.cacheHit, isFalse);

    await session.close();
  });

  test('direct-play embedded secondary subtitle ignores extraction DeliveryUrl and does not reopen', () async {
    final backend = _Backend(), client = _Client();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    client.playbackApi.subtitles = [
      for (final (index, language) in [(15, 'eng'), (16, 'jpn')])
        {
          'Type': 'Subtitle',
          'Index': index,
          'Language': language,
          'Codec': 'subrip',
          'IsExternal': false,
          'IsTextSubtitleStream': true,
          'SupportsExternalStream': true,
          'DeliveryMethod': 'External',
          'DeliveryUrl': '/Videos/movie/source/Subtitles/$index/Stream.srt',
        },
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.115.com/file')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      await backend.completed.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'movie', preferredSubtitleStreamIndex: 15));
    await pumpEventQueue(times: 30);
    final gen = session.snapshot.generation;
    expect(backend.urls, hasLength(1));

    await session.selectSecondarySubtitle('$gen:16');
    expect(session.snapshot.generation, gen);
    expect(backend.urls, hasLength(1));
    expect(session.snapshot.secondarySubtitleId, '$gen:16');
    expect(backend.secondaryPicks.last, (2, null));

    await session.close();
  });

  test('F5: directPlay with null videoRangeType falls back to video stream VideoRangeType for Dolby Vision', () async {
    final backend = _Backend();
    final manager = PlaybackManager()..setBackend(backend);
    final native = _Native(backend);
    final client = _Client();
    client.playbackApi.streamsOverride = [
      {
        'Type': 'Video',
        'Index': 0,
        'Codec': 'hevc',
        'Width': 3840,
        'Height': 2160,
        'VideoRange': 'HDR',
        'VideoRangeType': 'DOVI',
      },
      {'Type': 'Audio', 'Index': 1, 'Codec': 'truehd', 'Channels': 8, 'IsDefault': true},
    ];
    final adapter = MoonfinPlaybackAdapter(
      manager: manager,
      client: client,
      native: native,
      audioInput: _Audio(),
      redirectCache: PlaybackRedirectCache(
        request: (_, _) async => RedirectReply(302, Uri.parse('https://cdn.test/dovi.mkv')),
      ),
    );
    addTearDown(() async {
      await adapter.dispose();
      await native.events.close();
      await backend.completed.close();
      manager.dispose();
    });

    final session = adapter.open(const PlayTarget(itemId: 'movie'));
    await pumpEventQueue(times: 30);
    expect(session.snapshot.quality?.resolution, '4K');
    expect(session.snapshot.quality?.videoRange, 'DOVI');
    expect(session.snapshot.stats?.videoRange, 'DOVI');
    await session.close();
  });
}
