import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:playback_core/playback_core.dart';
import 'package:playback_emby/playback_emby.dart';
import 'package:server_core/server_core.dart';

import '../../data/models/series_track_preference.dart';
import '../../preference/user_preferences.dart';
import '../../util/playback_track_selection.dart';
import '../../util/subtitle_track_logic.dart';
import '../contracts/common.dart';
import '../contracts/media.dart';
import '../contracts/playback.dart';
import '../contracts/preferences.dart';
import '../data/diagnostics_exporter.dart';
import '../data/media_mapper.dart';
import '../logic/shared/playback_rules.dart';
import '../subtitles/store/subtitle_selection_store.dart';
import '../contracts/internal/playback_kernel.dart';
import 'native_playback.dart' show AetherNativePlayback, NativePlaybackAudioInput;
import 'media3_native_playback.dart';
import 'phone_local_playback.dart';
import 'playback_diagnostics.dart';
import 'playback_failure.dart';
import 'playback_subtitle_input.dart';
import 'playback_thumbnails.dart';
import 'resolved_stream_resolver.dart';
import 'source_resolution.dart';
import 'track_selection.dart';

/// User-scoped facade over the existing Moonfin manager. The manager remains
/// the sole owner of queues and Emby start/progress/stop reports.
class MoonfinPlaybackAdapter implements EmbyViewPlayback {
  MoonfinPlaybackAdapter({
    required this.manager,
    required this.client,
    required this.native,
    String? serverId,
    String? Function()? activeServerId,
    this.data,
    this.beforeOpen,
    this.onSessionOpened,
    this.preferences,
    this.preferenceChanges,
    this.userPreferences,
    this.subtitleMemory,
    this.systemLocaleLanguage,
    this.userAgent = embyViewPlaybackUserAgent,
    this.prefetch115 = true,
    this.autoNext = true,
    this.anime4k = false,
    bool? anime4kForAnime,
    bool? anime4kForOther,
    this.anime4kDefaults,
    this.isAnimeItem,
    int? sessionCacheByteBudget,
    this.sessionCacheByteBudgetProvider,
    PlaybackRedirectCache? redirectCache,
    EvDiagnosticsLog? diagnosticLog,
    NativePlaybackAudioInput? audioInput,
    this.supportsLocalAsr = true,
    // EmbyView: shared local source for phone, Mac and Windows; absent on TV.
    this.phoneLocalPlayback,
  }) : _serverId = serverId,
       _activeServerId = activeServerId,
       anime4kForAnime = anime4kForAnime ?? anime4k,
       anime4kForOther = anime4kForOther ?? anime4k,
       _fallbackSessionCacheByteBudget = sessionCacheByteBudget,
       _cache = redirectCache ?? PlaybackRedirectCache(),
       _diagnosticLog = diagnosticLog ?? EvDiagnosticsLog.instance,
       audioInput = audioInput ?? NativePlaybackAudioInput() {
    _lastBaseUrl = client.baseUrl;
    _user = client.userId ?? '';
    _token = client.accessToken ?? '';
    _resolver = EmbyViewStreamResolver(
      // EmbyView: source selection must be bound before manager resolves.
      delegate: phoneLocalPlayback == null ? EmbyMediaStreamResolver(client) : PhoneLocalStreamResolver(client, phoneLocalPlayback!),
      cache: _cache,
      serverUrl: () => client.baseUrl,
      user: _user,
      userAgent: userAgent,
      prefetchEnabled: prefetch115,
      consumeCachedRedirect: true,
      onResolved: _resolved,
      onError: _resolutionError,
    );
  }
  late final _mapper = MediaMapper(
    serverUrl: () => client.baseUrl,
    serverId: _serverId,
    user: _user,
    token: _token,
  );
  final PlaybackManager manager;
  final MediaServerClient client;
  final EmbyViewNativePlayback native;
  final String? _serverId;
  final String? Function()? _activeServerId;
  final EmbyViewData? data;
  final Future<void> Function()? beforeOpen;
  final void Function(PlaybackSession)? onSessionOpened;
  final LocalPreferences Function()? preferences;
  final Stream<LocalPreferences>? preferenceChanges;
  final UserPreferences? userPreferences;
  final SubtitleSelectionMemory? subtitleMemory;
  final String? Function()? systemLocaleLanguage;
  final String userAgent;
  final bool prefetch115;
  final bool autoNext;
  final bool anime4k;
  final bool anime4kForAnime;
  final bool anime4kForOther;
  final ({bool anime, bool other}) Function()? anime4kDefaults;

  /// Uses the data adapter's known library membership; null means unknown.
  final bool? Function(Map<String, dynamic> item)? isAnimeItem;
  final int? _fallbackSessionCacheByteBudget;
  final int? Function()? sessionCacheByteBudgetProvider;

  int? get sessionCacheByteBudget =>
      sessionCacheByteBudgetProvider?.call() ??
      _fallbackSessionCacheByteBudget ??
      preferences?.call().readAheadBytes;
  final NativePlaybackAudioInput audioInput;
  final bool supportsLocalAsr;
  // EmbyView: session-scoped local source capability.
  final PhoneLocalPlayback? phoneLocalPlayback;
  final PlaybackRedirectCache _cache;
  final EvDiagnosticsLog _diagnosticLog;
  final diagnostics = PlaybackDiagnostics();
  late String _lastBaseUrl;
  late final String _user;
  late final String _token;
  late final EmbyViewStreamResolver _resolver;
  final _prepared = <String, Future<void>>{};
  MoonfinPlaybackSession? _active;
  Future<void> _handoff = Future.value();
  Future<void>? _dispose;
  void Function()? _restoreManager;
  bool _lastSubtitleDisableWasForExternal = false;
  static int _sourceGeneration = 0;

  String get _currentServer => client.baseUrl;

  bool get _valid =>
      _dispose == null &&
      client.userId == _user &&
      (client.accessToken ?? '') == _token &&
      (_serverId == null || _activeServerId == null || _activeServerId() == _serverId);

  void _syncBaseUrlIfChanged() {
    final current = client.baseUrl;
    if (current == _lastBaseUrl) return;
    final previous = _lastBaseUrl;
    _lastBaseUrl = current;
    _cache.invalidateForServer(server: previous, user: _user);
    _resolver.forget();
    _prepared.clear();
  }

  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) {
    if (!_valid || !prefetch115) return Future.value();
    _syncBaseUrlIfChanged();
    final key = mediaSourceId == null || mediaSourceId.isEmpty ? itemId : '$itemId|$mediaSourceId';
    return _prepared.putIfAbsent(key, () async {
      final watch = Stopwatch()..start();
      try {
        final item = await client.itemsApi.getItem(itemId);
        final resolver = EmbyViewStreamResolver(
          delegate: EmbyMediaStreamResolver(client),
          cache: _cache,
          serverUrl: () => client.baseUrl,
          user: _user,
          userAgent: userAgent,
          onResolved: (_, result, info, address) {
            diagnostics.record(
              PlaybackTiming(
                itemId: itemId,
                generation: 0,
                event: 'prepare',
                elapsed: watch.elapsed,
                playbackInfo: info,
                redirect: address?.elapsed,
                cacheHit: address?.cacheHit,
              ),
            );
            _diagnosticLog.record(
              'playback',
              'preresolve_ok',
              details: {
                'itemId': itemId,
                if (mediaSourceId != null) 'mediaSourceId': mediaSourceId,
                'elapsedMs': watch.elapsedMilliseconds,
                'infoMs': info.inMilliseconds,
                if (address != null) 'redirectMs': address.elapsed.inMilliseconds,
                if (address != null) 'cacheHit': address.cacheHit,
              },
            );
          },
        );
        if (_valid) {
          await resolver.resolve(
            item,
            deviceProfile: native.backend.getDeviceProfile(),
            mediaSourceId: mediaSourceId,
          );
        }
      } catch (error) {
        diagnostics.record(
          PlaybackTiming(
            itemId: itemId,
            generation: 0,
            event: 'prepare',
            elapsed: watch.elapsed,
            failure: 'prepareUnavailable',
          ),
        );
        _diagnosticLog.record(
          'playback',
          'preresolve_failed',
          level: 'WARN',
          details: {
            'itemId': itemId,
            'elapsedMs': watch.elapsedMilliseconds,
            'httpStatus': extractPlaybackHttpStatus(error),
          },
        );
      } finally {
        _prepared.remove(key);
      }
    });
  }

  @override
  PlaybackSession open(PlayTarget target) {
    if (!_valid) throw const EmbyViewFailure('播放账号已变更，请重新打开。', retryable: true);
    _syncBaseUrlIfChanged();
    _diagnosticLog.record(
      'playback',
      'open',
      details: {
        'itemId': target.itemId,
        'hasStartAt': target.startAt != null && target.startAt! > Duration.zero,
      },
    );
    final previous = _active;
    final session = MoonfinPlaybackSession._(this, target);
    _active = session;
    onSessionOpened?.call(session);
    _handoff = _handoff
        .catchError((_) {})
        .then((_) async {
          await previous?.close();
          if (!_valid || !identical(_active, session) || session._closing) {
            return;
          }
          _restoreManager ??= _bindManager();
          manager.autoAdvanceEnabled = preferences?.call().autoPlayNext ?? autoNext;
          manager.sourceFailureRecovery = session._recoverSource;
          await beforeOpen?.call();
          if (_valid && identical(_active, session) && !session._closing) {
            unawaited(session._start());
          }
        })
        .catchError((Object error) {
          session._fail('openFailed', error: error);
        });
    return session;
  }

  void Function() _bindManager() {
    final restoreSource = manager.bindPlaybackSource(
      _resolver,
      phoneLocalPlayback == null ? EmbyPlaySessionService(client) : PhoneLocalPlayerService(client, phoneLocalPlayback!),
      backend: native.backend,
      verifyExternalSubtitles: true,
      restoreSecondarySubtitles: false,
      onAutomaticExternalSubtitleFailure: (error) async {
        await _active?._handleAutomaticExternalSubtitleFailure(error);
      },
    );
    final prefsProvider = preferences;
    if (prefsProvider == null) return restoreSource;

    final previousAudioSelector = manager.audioTrackSelector;
    final previousSubtitleSelector = manager.subtitleTrackSelector;
    final previousAudioSelected = manager.onAudioTrackSelected;
    final previousSubtitleSelected = manager.onSubtitleTrackSelected;

    String? currentSeriesId() {
      final series = playbackItemData(manager.queueService.currentItem)['SeriesId'] as String?;
      return series != null && series.isNotEmpty ? series : null;
    }

    String currentItemId() => playbackItemId(manager.queueService.currentItem);

    String? currentMediaSourceId() =>
        manager.currentResolution?.mediaSourceId ?? _active?._target.mediaSourceId;

    SessionTrackChoices sessionChoices({required bool includeExplicitAudio}) =>
        SessionTrackChoices(
          explicitAudioIndex:
              includeExplicitAudio && manager.audioSelectionExplicit
              ? manager.audioStreamIndex
              : null,
          audioLanguage: manager.lastExplicitAudioLanguage,
          audioIndex: manager.lastExplicitAudioIndex,
          audioTitle: manager.lastExplicitAudioTitle,
          subtitleLanguage: manager.lastExplicitSubtitleLanguage,
          subtitleEnabled: _lastSubtitleDisableWasForExternal
              ? null
              : manager.lastExplicitSubtitleEnabled,
        );

    SeriesTrackPreference readSeriesAudio(String? seriesId) =>
        seriesId != null && userPreferences != null
        ? userPreferences!.getSeriesAudioPreference(seriesId)
        : SeriesTrackPreference.empty;

    SeriesTrackPreference readSeriesSubtitle(String? seriesId) =>
        seriesId != null && userPreferences != null
        ? userPreferences!.getSeriesSubtitlePreference(seriesId)
        : SeriesTrackPreference.empty;

    int? embyAudioSelector(
      List<Map<String, dynamic>> audioStreams,
      int? explicitIndex,
    ) => selectEmbyViewAudioIndex(
      audioStreams: audioStreams,
      prefs: prefsProvider(),
      explicitIndex: explicitIndex,
      seriesPref: readSeriesAudio(currentSeriesId()),
      session: sessionChoices(includeExplicitAudio: false),
    );

    int? embySubtitleSelector(
      List<Map<String, dynamic>> subtitleStreams,
      List<Map<String, dynamic>> audioStreams,
      int? explicitIndex,
    ) {
      if (explicitIndex == null && subtitleMemory != null) {
        final itemId = currentItemId();
        final remembered = subtitleMemory!.get(
          itemId,
          mediaSourceId: currentMediaSourceId(),
        );
        if (remembered != null) {
          if (remembered.off) return -1;
          if (remembered.isExternal) return -1;
          final matched = _matchRememberedSubtitleStream(
            subtitleStreams,
            remembered,
          );
          if (matched != null) return matched;
        }
      }
      final seriesId = currentSeriesId();
      return selectEmbyViewSubtitleIndex(
        subtitleStreams: subtitleStreams,
        audioStreams: audioStreams,
        prefs: prefsProvider(),
        explicitIndex: explicitIndex,
        seriesAudioPref: readSeriesAudio(seriesId),
        seriesSubtitlePref: readSeriesSubtitle(seriesId),
        session: sessionChoices(includeExplicitAudio: true),
        systemLocaleLanguage: systemLocaleLanguage?.call(),
      );
    }

    void saveSeriesTrack(String kind, int index) {
      final up = userPreferences;
      final item = manager.queueService.currentItem;
      if (up == null || item is! Map) return;
      final seriesId = currentSeriesId();
      if (seriesId == null) return;
      final raw =
          manager.currentResolution?.mediaStreams ??
          item['MediaStreams'] as List? ??
          const [];
      final streams = raw
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .where((s) => (s['Type'] as String?)?.toLowerCase() == kind)
          .toList();
      final pref = createSeriesTrackPreferenceFromStream(
        streams: streams,
        selectedIndex: index,
      );
      if (pref.isEmpty) return;
      if (kind == 'audio') {
        unawaited(up.setSeriesAudioPreference(seriesId, pref));
      } else {
        unawaited(up.setSeriesSubtitlePreference(seriesId, pref));
      }
    }

    void embyAudioSelected(String itemId, int index) {
      previousAudioSelected?.call(itemId, index);
      saveSeriesTrack('audio', index);
    }

    void embySubtitleSelected(String itemId, int index) {
      previousSubtitleSelected?.call(itemId, index);
      saveSeriesTrack('subtitle', index);
    }

    manager
      ..audioTrackSelector = embyAudioSelector
      ..subtitleTrackSelector = embySubtitleSelector
      ..onAudioTrackSelected = embyAudioSelected
      ..onSubtitleTrackSelected = embySubtitleSelected;

    return () {
      if (identical(manager.audioTrackSelector, embyAudioSelector)) {
        manager.audioTrackSelector = previousAudioSelector;
      }
      if (identical(manager.subtitleTrackSelector, embySubtitleSelector)) {
        manager.subtitleTrackSelector = previousSubtitleSelector;
      }
      if (identical(manager.onAudioTrackSelected, embyAudioSelected)) {
        manager.onAudioTrackSelected = previousAudioSelected;
      }
      if (identical(manager.onSubtitleTrackSelected, embySubtitleSelected)) {
        manager.onSubtitleTrackSelected = previousSubtitleSelected;
      }
      restoreSource();
    };
  }

  void _resolved(
    dynamic item,
    StreamResolutionResult result,
    Duration infoTime,
    ResolvedPlaybackAddress? address, {
    int? subtitleSwitchFrom,
    bool disablesSubtitles = false,
  }) {
    final session = _active;
    if (!_valid || session == null || session._closing || playbackItemId(item) != session._target.itemId) {
      return;
    }
    final generation = ++_sourceGeneration;
    final defaults = anime4kDefaults?.call() ?? (anime: anime4kForAnime, other: anime4kForOther);
    session._animeRequested =
        session._animeOverride ??
        (isAnimeItem?.call(playbackItemData(item)) == true ? defaults.anime : defaults.other);
    native.configureNextSource(
      sourceGeneration: generation,
      sessionCacheByteBudget: sessionCacheByteBudget,
      anime4k: session._animeRequested,
    );
    // Scope the engine's extra declarations to this exact media file. A
    // Media3 re-open can now declare the sidecars without its own re-prepare.
    if (session._subtitleSource?.target.itemId == playbackItemId(item) &&
        session._subtitleSource?.mediaSourceId == result.mediaSourceId) {
      native.stageAdditionalSubtitles(session._additionalNativeSidecars.values.toList());
    } else {
      session._additionalNativeSidecars.clear();
    }
    session._resolved(item, result, generation, infoTime, address, subtitleSwitchFrom, disablesSubtitles);
  }

  void _resolutionError(dynamic item, Object error, Uri? source, {required bool remote, required PlaybackFailureStage stage}) {
    final session = _active;
    if (!_valid || session == null || session._closing || playbackItemId(item) != session._target.itemId) {
      return;
    }
    session._recordSourceError(error, source: source, remote: remote, stage: stage);
  }

  static int? _matchRememberedSubtitleStream(
    List<Map<String, dynamic>> subtitleStreams,
    RememberedSubtitleChoice remembered,
  ) {
    final streams = subtitleStreams
        .where((s) => s['Type'] == 'Subtitle' && s['Index'] is num)
        .toList();
    if (streams.isEmpty) return null;
    final normLang = remembered.language?.trim().toLowerCase();
    final normTitle = remembered.title?.trim().toLowerCase();
    final normCodec = remembered.codec?.trim().toLowerCase();
    if (remembered.streamIndex != null) {
      final exact = streams
          .where((s) => (s['Index'] as num).toInt() == remembered.streamIndex)
          .firstOrNull;
      if (exact != null) {
        final sLang = (exact['Language'] as String?)?.trim().toLowerCase();
        if (normLang == null || normLang.isEmpty || sLang == normLang) {
          return (exact['Index'] as num).toInt();
        }
      }
    }
    if (normTitle != null && normTitle.isNotEmpty) {
      final byTitle = streams.where((s) {
        final title = (s['DisplayTitle'] ?? s['Title'] ?? '').toString().trim().toLowerCase();
        if (title != normTitle) return false;
        if (normCodec != null && normCodec.isNotEmpty) {
          final c = (s['Codec'] as String?)?.trim().toLowerCase();
          if (c != null && c != normCodec) return false;
        }
        return true;
      }).firstOrNull;
      if (byTitle != null) return (byTitle['Index'] as num).toInt();
    }
    if (normLang != null && normLang.isNotEmpty) {
      final byLang = streams
          .where((s) => (s['Language'] as String?)?.trim().toLowerCase() == normLang)
          .firstOrNull;
      if (byLang != null) return (byLang['Index'] as num).toInt();
    }
    return null;
  }

  /// Called before replacing an authenticated client. This waits for the old
  /// manager's Stop and any late progress completion before releasing bindings.
  Future<void> dispose() => _dispose ??= () async {
    await _active?.close();
    await _handoff;
    _restoreManager?.call();
    _restoreManager = null;
    _cache.close();
    _resolver.forget();
    await diagnostics.close();
  }();
}

class MoonfinPlaybackSession implements PlaybackSession, PlaybackQueueControl, PlaybackTitleControl, PlaybackSubtitleInput {
  MoonfinPlaybackSession._(this._owner, this._target)
    : _snapshot = PlaybackSnapshot(generation: 0, target: _target),
      _animeRequested = _owner.anime4k,
      _thumbnails = PlaybackThumbnails(_owner.client, _owner._user) {
    _intent.start();
  }
  final MoonfinPlaybackAdapter _owner;
  EmbyViewNativePlayback get native => _owner.native;
  PlaybackManager get _manager => _owner.manager;
  PlayTarget _target;
  PlaybackSnapshot _snapshot;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();
  final _sources = StreamController<PlaybackSubtitleSource?>.broadcast();
  final _subscriptions = <StreamSubscription>[];
  final _intent = Stopwatch();
  final PlaybackThumbnails _thumbnails;
  Future<void>? _close;
  bool _ended = false;
  bool _failed = false;
  bool _retryUsed = false;
  bool _fullscreen = false;
  bool _enteredFullscreenInSession = false;
  bool _creditsDismissed = false;
  bool _creditsShown = false;
  bool _binding = false;
  bool _acceptNativeEvents = false;
  bool _animeRequested;
  bool? _animeOverride;
  final _externalSubtitles = <_SessionSubtitle>[];
  final _additionalNativeSidecars = <String, NativeSidecar>{};
  final _indexedExternalIds = <String, int>{};
  int? _selectedExternal;
  String? _secondaryStreamId;
  int? _secondaryExternalIndex;
  String? get _secondaryId => _secondaryExternalIndex != null
      ? _visibleExternalId(_secondaryExternalIndex!)
      : _secondaryStreamId;

  void _resetSecondarySelection() {
    _secondaryStreamId = null;
    _secondaryExternalIndex = null;
  }

  bool _isSecondaryText(String? codec) =>
      const {'srt', 'subrip', 'vtt', 'webvtt'}.contains(codec?.trim().toLowerCase());

  int? _pendingExternal;
  String? _liveSubtitleId, _previousSubtitleId;
  bool _wantsLiveSubtitle = false, _liveRendererReady = false;
  bool _nativeSubtitlesSuppressed = false;
  bool _learningCaptureEnabled = false;
  bool _restoreLearningCapture = false;
  LiveNativeSubtitleCue? _liveNativeSubtitle;
  int _subtitleChoice = 0;
  ({int revision, String message})? _subtitleSelectionNotice;
  int _audioChoice = 0, _transportRevision = 0;
  int? _previousTrackGeneration;
  bool _reopenedWithoutSubtitles = false;
  int _nativeEnableAttempts = 0;
  ({String? selected, String? previous, bool live, int nativeEnableAttempts})? _beforeSubtitleChoice;
  int _subtitleMediaEpoch = 0;
  bool _reloadExternal = false;
  Future<void> _subtitleOperations = Future.value();
  Duration? _reopenPosition;

  /// The player keeps reporting old positions for a moment after a seek: where
  /// it left, or the target of an earlier seek this one replaced. Show the
  /// target until a report belongs to it rather than to any of those.
  ({Duration to, Set<Duration> stale, Stopwatch since})? _seeking;
  Timer? _seekingTimeout;
  Duration _reported = Duration.zero;
  Duration? _firstFrame;
  Duration? _creditsStart;
  TimeRange? _introRange;
  Duration? _sourceDuration;
  double? _sourceFps;
  FrameRateMode _frameRateMode = FrameRateMode.off;

  void _applyFrameRateMode() {
    if (!_current || _failed || _subtitleSource == null) return;
    unawaited(_owner.native.setFrameRateMode(_frameRateMode, sourceFps: _sourceFps).catchError((Object _) {}));
  }
  Duration? _navigationTime;
  Duration? _infoTime;
  Duration? _redirectTime;
  Duration? _openingAt;
  Duration? _engineOpen;
  bool? _cacheHit;
  Map<String, dynamic> _raw = {};
  List<ChapterMark> _chapters = const [];
  MediaCard? _item;
  MediaCard? _previous;
  MediaCard? _next;
  String? _adjacentItemId;
  AdjacentEpisodes? _adjacent;
  Future<void>? _adjacentLoad;
  int _adjacentEpoch = 0;
  Future<void>? _nextSwitch;
  int _titleTurn = 0, _titleSwitches = 0, _queueTurn = 0;
  MediaQuality? _quality;
  late VideoZoomMode _zoomMode = _owner.preferences?.call().videoZoomMode ?? VideoZoomMode.fit;
  PlaybackStats? _stats;
  Object? _statsKey;
  PlaybackSubtitleSource? _subtitleSource;
  NativePlaybackSnapshot _native = const NativePlaybackSnapshot();
  EmbyViewFailure? _audioControlFailure;
  PlaybackFailureCause? _lastSourceFailure;
  Uri? _lastSourceUri;
  bool _lastSourceRemote = false;
  Future<void>? _openingTask;
  bool get _closing => _close != null;
  bool get _current => !_closing && identical(_owner._active, this) && _owner._valid;
  @override
  PlaybackSnapshot get snapshot => _snapshot;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  PlaybackSubtitleSource? get subtitleSource => _subtitleSource;
  @override
  Stream<PlaybackSubtitleSource?> get subtitleSources => _sources.stream;
  @override
  NativePlaybackAudioInput get audioInput => _owner.audioInput;

  void _recordSourceError(Object? error, {Uri? source, bool remote = false,
    PlaybackFailureStage stage = PlaybackFailureStage.opening}) {
    _lastSourceFailure = PlaybackFailureCause.fromError(stage, error);
    if (source != null) _lastSourceUri = source;
    if (remote) _lastSourceRemote = true;
  }

  Future<void> _start({Duration? startPosition}) {
    final task = _runStart(startPosition: startPosition);
    _openingTask = task;
    return task.whenComplete(() {
      if (identical(_openingTask, task)) _openingTask = null;
    });
  }

  Future<void> _runStart({Duration? startPosition}) async {
    _bind();
    final titleTurn = _titleTurn;
    try {
      await _owner.subtitleMemory?.ensureLoaded();
      // EmbyView: choose local metadata before any online item/queue fetch.
      final local = await _owner.phoneLocalPlayback?.row(_target.itemId, mediaSourceId: _target.mediaSourceId);
      final raw = local == null
          ? await _owner.client.itemsApi.getItem(_target.itemId)
          : _owner.phoneLocalPlayback!.repository.rowToRawData(local);
      if (!_current) return;
      _raw = raw;
      _item = _owner._mapper.card(raw);
      final series = _target.seriesId ?? raw['SeriesId'] as String?;
      var queue = <dynamic>[raw];
      var index = 0;
      if (local != null) {
        // EmbyView: a downloaded item is independently playable without the network.
        // Keep the queue local instead of asking Emby for its series.
      } else if (_target.queueItemIds.length > 1) {
        try {
          final byId = await _queueItems(_target.queueItemIds);
          if (!_current) return;
          byId[_target.itemId] = raw;
          final ordered = <Map<String, dynamic>>[
            for (final qid in _target.queueItemIds)
              if (byId[qid] != null) byId[qid]!,
          ];
          final current = ordered.indexWhere((item) => playbackItemId(item) == _target.itemId);
          if (current >= 0) {
            queue = ordered;
            index = current;
          }
        } catch (_) {
          /* Current item can still play when remaining queue items fail to load. */
        }
      } else if (series != null) {
        try {
          final response = await _owner.client.itemsApi.getEpisodes(
            series,
            fields: 'MediaSources,MediaStreams,Chapters,Path,UserData',
          );
          if (!_current) return;
          final episodes = (response['Items'] as List? ?? [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
          final current = episodes.indexWhere((item) => playbackItemId(item) == _target.itemId);
          if (current >= 0) {
            queue = episodes;
            index = current;
            queue[index] = raw;
          }
        } catch (_) {
          /* Current episode can play when next-up is unavailable. */
        }
      }
      // Another title may have been chosen while the queue was loading.
      if (!_current || titleTurn != _titleTurn) return;
      _navigationTime = _intent.elapsed;
      await _manager.playItems(
        queue,
        startIndex: index,
        // EmbyView: local row supplies resume position if no explicit seek.
        startPosition: startPosition ?? _target.startAt ??
            (local == null ? Duration.zero : Duration(microseconds: local.playbackPositionTicks ~/ 10)),
        mediaSourceId: _target.mediaSourceId,
      );
      if (_current) _emit();
    } catch (error) {
      if (_current) {
        _fail('openFailed', error: error);
      }
    }
  }

  void _bind() {
    if (_binding) return;
    _binding = true;
    _fullscreen = _owner.native.fullscreen;
    _frameRateMode = _owner.preferences?.call().frameRateMode ?? FrameRateMode.off;
    final changes = _owner.preferenceChanges;
    if (changes != null) {
      _subscriptions.add(changes.listen((prefs) {
        if (!_current || prefs.frameRateMode == _frameRateMode) return;
        _frameRateMode = prefs.frameRateMode;
        _applyFrameRateMode();
      }));
    }
    final state = _manager.state;
    _subscriptions.addAll([
      _owner.native.fullscreenChanges.listen((value) {
        _fullscreen = value;
        _emit();
      }),
      state.positionStream.listen((_) => _emit()),
      state.durationStream.listen((_) => _emit()),
      state.bufferStream.listen((_) => _emit()),
      if (_owner.native case final AetherNativePlayback aether)
        aether.backend.downloadSpeedStream.listen((_) => _emit()),
      state.playingStream.listen((_) => _emit()),
      state.bufferingStream.listen((_) => _emit()),
      _manager.volumeStream.listen((_) => _emit()),
      _manager.bringupStateStream.listen((bringup) {
        if (!_current) return;
        if (bringup.phase == PlaybackBringupPhase.resolving) _acceptNativeEvents = false;
        if (bringup.phase == PlaybackBringupPhase.failed) {
          _fail('engineFailed', error: bringup.error);
        } else if (bringup.phase == PlaybackBringupPhase.ready) {
          if (_failed) return;
          if (_openingAt != null) _engineOpen = _intent.elapsed - _openingAt!;
          // A source error may be in flight between native open and this
          // optimistic ready. Only a new resolution retires that cause.
          _record('ready');
          _emit();
          if (_reloadExternal) unawaited(_restoreExternalSubtitles());
        } else {
          _emit();
        }
      }),
      _manager.queueService.queueChangedStream.listen((_) => _queueChanged()),
      _manager.sessionEndedStream.listen((_) {
        if (_current) {
          _ended = true;
          _emit();
          unawaited(close());
        }
      }),
      _owner.native.changes.listen((native) {
        if (!_current || !_acceptNativeEvents || native.sourceGeneration != _subtitleSource?.generation) {
          return;
        }
        _native = native;
        if (native.firstFrame && _restoreLearningCapture) {
          _restoreLearningCapture = false;
          // A replacement player starts with capture off. Restore the viewer's
          // choice only on the first frame of this same media source.
          unawaited(_applyLearningCapture());
        }
        if (native.firstFrame && _firstFrame == null) {
          _firstFrame = _intent.elapsed;
          _record('firstFrame');
          if (_reloadExternal) unawaited(_restoreExternalSubtitles());
        }
        _emit();
      }),
      _owner.native.subtitleCues.listen((event) {
        if (!_current || !_acceptNativeEvents || event.sourceGeneration != _subtitleSource?.generation) {
          return;
        }
        _liveNativeSubtitle = event.cue;
        _emit();
      }),
      _owner.native.remoteCommands.listen((event) {
        if (!_current) return;
        switch (event['event']) {
          case 'play':
            unawaited(resume());
          case 'pause':
            unawaited(pause());
          case 'togglePlayPause':
            unawaited(_manager.state.isPlaying ? pause() : resume());
          case 'next':
            unawaited(playNext());
          case 'stop':
            unawaited(close());
        }
      }),
    ]);
  }

  void _queueChanged() {
    if (!_current) return;
    final raw = playbackItemData(_manager.queueService.currentItem);
    final id = playbackItemId(raw);
    if (id.isNotEmpty && id != _target.itemId) {
      ++_adjacentEpoch;
      _adjacentItemId = null;
      _adjacent = null;
      _adjacentLoad = null;
      _target = PlayTarget(
        itemId: id,
        queueItemIds: _target.queueItemIds.contains(id) ? _target.queueItemIds : const [],
        seriesId: raw['SeriesId'] as String?,
        seasonId: raw['SeasonId'] as String?,
        episodeNumber: (raw['IndexNumber'] as num?)?.toInt(),
      );
      _raw = raw;
      _item = _owner._mapper.card(raw);
      _quality = null;
      _stats = null;
      _statsKey = null;
      _chapters = const [];
      _retryUsed = false;
      _lastSourceFailure = null;
      _lastSourceUri = null;
      _lastSourceRemote = false;
      _animeOverride = null;
      _failed = false;
      _ended = false;
      _creditsShown = false;
      _creditsDismissed = false;
      _creditsStart = null;
      _introRange = null;
      _sourceDuration = null;
      _sourceFps = null;
      _firstFrame = null;
      _reopenPosition = null;
      _clearSeeking();
      _navigationTime = Duration.zero;
      _engineOpen = null;
      _native = const NativePlaybackSnapshot();
      _audioControlFailure = null;
      _acceptNativeEvents = false;
      _resetSecondarySelection();
      _nativeSubtitlesSuppressed = false;
      _learningCaptureEnabled = false;
      _restoreLearningCapture = false;
      _liveNativeSubtitle = null;
      _externalSubtitles.clear();
      ++_subtitleMediaEpoch;
      _indexedExternalIds.clear();
      _selectedExternal = null;
      _pendingExternal = null;
      _reloadExternal = false;
      _subtitleSource = null;
      _clearLiveSubtitle();
      _sources.add(null);
      _thumbnails.clear();
      _intent
        ..reset()
        ..start();
    }
    final prevIndex = _manager.queueService.currentIndex - 1;
    final prevRaw = prevIndex >= 0 && prevIndex < _manager.queueService.length
        ? playbackItemData(_manager.queueService.items[prevIndex])
        : const <String, dynamic>{};
    _previous = prevRaw.isEmpty ? null : _owner._mapper.card(prevRaw);
    final next = playbackItemData(_manager.queueService.peekNext);
    _next = next.isEmpty ? null : _owner._mapper.card(next);
    _applyAdjacent();
    _emit();
    if (_next == null) unawaited(_loadAdjacent());
  }

  void _applyAdjacent() {
    final adjacent = _adjacent, current = _item;
    if (adjacent == null || current == null || adjacent.current.id != current.id) return;
    if (_next == null && nextEpisodeTarget(current: current,
        serverNextUpKnown: true, serverNextUp: adjacent.next) != null) {
      _next = adjacent.next;
    }
  }

  Future<void> _loadAdjacent() {
    final current = _item, data = _owner.data;
    if (!_current || current?.kind != MediaKind.episode || data is! AdjacentEpisodeSource) {
      return Future.value();
    }
    if (_adjacentItemId == current!.id) return _adjacentLoad ?? Future.value();
    _adjacentItemId = current.id;
    final epoch = _adjacentEpoch;
    return _adjacentLoad = () async {
      try {
        final adjacent = await data!.adjacentEpisodes(current.id);
        if (!_current || epoch != _adjacentEpoch || _target.itemId != current.id) return;
        _adjacent = adjacent;
        _applyAdjacent();
        _emit();
      } catch (_) {
        // Playback remains usable when the optional server neighbour lookup
        // fails. Do not turn an unavailable lookup into a known final episode.
      }
    }();
  }

  void _resolved(
    dynamic item,
    StreamResolutionResult result,
    int generation,
    Duration infoTime,
    ResolvedPlaybackAddress? address,
    int? subtitleSwitchFrom,
    bool disablesSubtitles,
  ) {
    _raw = playbackItemData(item);
    _clearSeeking();
    _creditsStart = null;
    _introRange = null;
    _sourceDuration = null;
    _lastSourceFailure = null;
    _lastSourceUri = null;
    _lastSourceRemote = false;
    _infoTime = infoTime;
    _redirectTime = address?.elapsed;
    _cacheHit = address?.cacheHit;
    _openingAt = _intent.elapsed;
    _beforeSubtitleChoice = null;
    _subtitleSelectionNotice = null;
    _previousTrackGeneration = null;
    final reopensForSubtitle = subtitleSwitchFrom != null &&
        _subtitleSource?.generation == subtitleSwitchFrom &&
        _subtitleSource?.mediaSourceId == result.mediaSourceId &&
        _subtitleSource?.target.itemId == _target.itemId;
    _reopenedWithoutSubtitles = reopensForSubtitle && disablesSubtitles;
    _clearLiveSubtitle();
    _resetSecondarySelection();
    final sameMedia = _subtitleSource?.target.itemId == _target.itemId &&
        _subtitleSource?.mediaSourceId == result.mediaSourceId;
    if (!sameMedia) {
      _nativeSubtitlesSuppressed = false;
      _learningCaptureEnabled = false;
    }
    _restoreLearningCapture = sameMedia && _learningCaptureEnabled;
    _liveNativeSubtitle = null;
    _native = _owner.native.snapshot;
    _acceptNativeEvents = true;
    if (_subtitleSource?.mediaSourceId != result.mediaSourceId) {
      _externalSubtitles.clear();
      ++_subtitleMediaEpoch;
      _pendingExternal = null;
    } else {
      _pendingExternal = reopensForSubtitle ? null : _selectedExternal ?? _pendingExternal;
    }
    _indexedExternalIds.clear();
    _selectedExternal = null;
    _reloadExternal = _externalSubtitles.isNotEmpty;
    final source = (_raw['MediaSources'] as List? ?? [])
        .whereType<Map>()
        .where((source) => source['Id'].toString() == result.mediaSourceId)
        .firstOrNull;
    final runtimeTicks = source?['RunTimeTicks'] ?? _raw['RunTimeTicks'];
    _sourceDuration = runtimeTicks is num && runtimeTicks.isFinite && runtimeTicks > 0
        ? Duration(microseconds: runtimeTicks.toInt() ~/ 10) : null;
    final video = result.mediaStreams.where((s) => s['Type'] == 'Video').firstOrNull;
    _sourceFps = [video?['RealFrameRate'], video?['AverageFrameRate']]
        .whereType<num>().map((v) => v.toDouble())
        .where((v) => v.isFinite && v > 0).firstOrNull;
    final seriesId = _target.seriesId ?? _raw['SeriesId'] as String?;
    final seriesSubOff =
        seriesId != null &&
        seriesId.isNotEmpty &&
        (_owner.userPreferences?.getSeriesSubtitlePreference(seriesId).isNone ?? false);
    final rememberedOff =
        _owner.subtitleMemory
            ?.get(_target.itemId, mediaSourceId: result.mediaSourceId)
            ?.off ==
        true;
    _subtitleSource = PlaybackSubtitleSource(
      generation: generation,
      target: _target,
      mediaSourceId: result.mediaSourceId,
      address: Uri.parse(result.streamUrl),
      headers: Map.unmodifiable(result.requestHeaders),
      userAgent: _owner.userAgent,
      itemFilePath: playbackItemPath(item),
      subtitleSwitchFrom: reopensForSubtitle ? subtitleSwitchFrom : null,
      mediaSourceFilePath: source?['Path'] as String?,
      mediaSourceItemId: playbackMediaSourceItemId(source, result.mediaSourceId),
      subtitlesExplicitlyDisabled:
          (!_owner._lastSubtitleDisableWasForExternal &&
              _manager.lastExplicitSubtitleEnabled == false) ||
          seriesSubOff ||
          rememberedOff,
    );
    _snapshot = PlaybackSnapshot(
      generation: generation,
      target: _target,
      item: _item,
      mediaSourceId: result.mediaSourceId,
      firstFrameLatency: _firstFrame,
      zoomMode: _zoomMode,
      phase: PlaybackPhase.opening,
    );
    _stats = null;
    _statsKey = null;
    _sources.add(_subtitleSource);
    _applyFrameRateMode();
    _record('resolved');
    _emit();
    unawaited(_refreshFacts(generation, result));
  }

  Future<void> _refreshFacts(int generation, StreamResolutionResult result) async {
    final raw = _raw;
    final source = (raw['MediaSources'] as List? ?? [])
        .whereType<Map>()
        .where((source) => source['Id'].toString() == result.mediaSourceId)
        .firstOrNull;
    final chapterRows = source?['Chapters'] as List? ?? raw['Chapters'] as List? ?? const [];
    final chapterMaps = chapterRows.whereType<Map>().toList();
    _chapters = [
      for (var i = 0; i < chapterMaps.length; i++)
        ChapterMark(
          start: Duration(microseconds: ((chapterMaps[i]['StartPositionTicks'] as num?)?.toInt() ?? 0) ~/ 10),
          name: chapterMaps[i]['Name'] as String?,
          index: i,
          thumbnail: _owner._mapper.chapterImage(
            _target.itemId,
            i,
            chapterMaps[i]['ImageTag'] as String?,
          ),
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    for (final chapter in chapterMaps) {
      final name = '${chapter['MarkerType'] ?? ''} ${chapter['Name'] ?? ''}'.toLowerCase();
      if (name.contains('credits') || name.contains('片尾')) {
        final ticks = (chapter['StartPositionTicks'] as num?)?.toInt();
        if (ticks != null && ticks > 0) {
          _creditsStart = Duration(microseconds: ticks ~/ 10);
          break;
        }
      }
    }
    // Source chapters can provide a confirmed interval even if the item API
    // has no segment metadata. Neither an unbounded start nor a name is a duration.
    final starts = <int>[];
    int? begin, end;
    for (final chapter in chapterMaps) {
      final ticks = chapter['StartPositionTicks'];
      if (ticks is! num || !ticks.isFinite) continue;
      starts.add(ticks.toInt());
      final marker = chapter['MarkerType'].toString().trim().toLowerCase();
      if (marker == 'introstart' || marker == '1') begin ??= ticks.toInt();
      if (marker == 'introend' || marker == '2') end ??= ticks.toInt();
    }
    if (begin != null && end == null) {
      starts.sort();
      end = starts.where((ticks) => ticks > begin!).firstOrNull;
    }
    _introRange = _validatedIntro(begin, end, _sourceDuration);
    _manager.setChapterStarts(_chapters.map((c) => c.start).toList());
    _quality = _sourceQuality(
      result,
      audioIndex: _manager.audioStreamIndex,
      server: _owner._currentServer,
      itemPath: raw['Path'] as String?,
    );
    _syncStats(result);
    _emit();
    unawaited(_thumbnails.load(_target.itemId, result.mediaSourceId, raw).catchError((_) {}));
    unawaited(_loadSegments(generation));
    final data = _owner.data;
    if (data == null) return;
    try {
      final detail = await data.detail(_target.itemId);
      if (!_current || _snapshot.generation != generation) return;
      _item = detail.card;
      _emit();
    } catch (_) {
      /* Browsing labels do not block the negotiated source. */
    }
  }

  TimeRange? _validatedIntro(Object? start, Object? end, Duration? duration) {
    if (start is! num || end is! num || !start.isFinite || !end.isFinite || start < 0 || end <= start) return null;
    final range = TimeRange(start: Duration(microseconds: start.toInt() ~/ 10), end: Duration(microseconds: end.toInt() ~/ 10));
    return range.end > range.start && (duration == null || range.end <= duration) ? range : null;
  }

  Future<void> _loadSegments(int generation) async {
    try {
      final segments = await _owner.client.itemsApi.getMediaSegments(_target.itemId);
      if (!_current || _subtitleSource?.generation != generation) return;
      var foundCredits = false;
      var foundIntro = false;
      for (final segment in segments) {
        final kind = '${segment['Type'] ?? segment['SegmentType'] ?? ''}'.toLowerCase();
        final ticks = segment['StartTicks'] ?? segment['StartPositionTicks'];
        if (!foundCredits && kind.contains('credits') && ticks is num && ticks > 0) {
          _creditsStart = Duration(microseconds: ticks.toInt() ~/ 10);
          foundCredits = true;
        }
        if (!foundIntro && kind == 'intro') {
          final range = _validatedIntro(ticks, segment['EndTicks'] ?? segment['EndPositionTicks'], _sourceDuration);
          if (range != null) {
            _introRange = range;
            foundIntro = true;
          }
        }
      }
      _emit();
    } catch (_) {
      /* Missing segment metadata uses the final five seconds. */
    }
  }

  Future<bool?> _recoverSource(PlaybackSourceFailureContext context) async {
    if (!_current) return false;
    final key = _owner._resolver.keyFor(context.resolution);
    _recordSourceError(
      context.error,
      source: Uri.tryParse(context.resolution.streamUrl),
      remote: key != null,
    );
    if (key == null || !isExpiringPlaybackAddress(context.error)) return null;
    if (context.position > Duration.zero) _reopenPosition = context.position;
    _owner._cache.invalidate(key);
    if (_retryUsed) {
      _record('failed', failure: 'addressRetryExhausted');
      return false;
    }
    _retryUsed = true;
    _record('retry', failure: context.error == null ? 'openTimeout' : 'addressExpired');
    return true;
  }

  void _record(String event, {String? failure}) {
    _owner.diagnostics.record(
      PlaybackTiming(
        itemId: _target.itemId,
        generation: _snapshot.generation,
        event: event,
        elapsed: _intent.elapsed,
        navigation: _navigationTime,
        playbackInfo: _infoTime,
        redirect: _redirectTime,
        engineOpen: _engineOpen,
        firstFrame: _firstFrame,
        cacheHit: _cacheHit,
        failure: failure,
      ),
    );
    _owner._diagnosticLog.record(
      'playback',
      event,
      level: failure != null ? 'WARN' : 'INFO',
      details: {
        'itemId': _target.itemId,
        'gen': _snapshot.generation,
        'elapsedMs': _intent.elapsedMilliseconds,
        if (_infoTime != null) 'infoMs': _infoTime!.inMilliseconds,
        if (_redirectTime != null) 'redirectMs': _redirectTime!.inMilliseconds,
        if (_engineOpen != null) 'engineOpenMs': _engineOpen!.inMilliseconds,
        if (_firstFrame != null) 'firstFrameMs': _firstFrame!.inMilliseconds,
        'cacheHit': ?_cacheHit,
        'failure': ?failure,
      },
    );
  }

  bool _isDirect115Source() {
    if (_quality?.origin == MediaOrigin.direct115 || _item?.quality?.origin == MediaOrigin.direct115) {
      return true;
    }
    if (_lastSourceUri != null && is115MediaHost(_lastSourceUri!.host)) {
      return true;
    }
    final subUri = _subtitleSource?.address;
    if (subUri != null && is115MediaHost(subUri.host)) {
      return true;
    }
    if (_lastSourceRemote) return true;
    final itemPath = (_raw['Path'] as String? ?? '').toLowerCase();
    return itemPath.endsWith('.strm');
  }

  void _fail(String category, {Object? error}) {
    if (_closing || !_current || _failed) return;
    _failed = true;
    _clearSeeking();
    if (_binding) unawaited(_owner.native.restoreDisplayMode().catchError((Object _) {}));
    final cause = _lastSourceFailure ??
        PlaybackFailureCause.fromError(PlaybackFailureStage.opening, error);
    final is115 = _isDirect115Source();
    final rateLimited = cause.httpStatus == 403 && is115 &&
        cause.stage != PlaybackFailureStage.playbackInfo;
    final failure = PlaybackStartFailure(
      rateLimited ? '115 暂时限制了播放' : cause.reason,
      stage: cause.stage,
      code: rateLimited ? 'rateLimited115' : category,
      httpStatus: cause.httpStatus,
      sourceLabel: is115 ? '115 网盘' : null,
      isRateLimited: rateLimited,
    );
    _owner._diagnosticLog.record(
      'playback',
      failure.isRateLimited ? 'rate_limited_403' : 'failed',
      level: 'ERROR',
      details: {
        'itemId': _target.itemId,
        'gen': _snapshot.generation,
        'code': failure.code,
        'stage': cause.stage.name,
        'cause': cause.diagnostic,
        if (failure.httpStatus != null) 'httpStatus': failure.httpStatus,
        if (failure.sourceLabel != null) 'source': failure.sourceLabel,
        'rateLimited': failure.isRateLimited,
      },
    );
    _record('failed', failure: failure.code ?? category);
    _emit(failure: failure);
  }

  void _clearSeeking() {
    _seekingTimeout?.cancel();
    _seekingTimeout = null;
    _seeking = null;
  }

  bool _seekLanded(Duration to, Set<Duration> stale, Duration since) {
    final speed = _manager.state.playbackSpeed;
    // Playback runs on after landing, so a backward seek may already be past
    // the midpoint when the first sample arrives.
    final played = since * (speed > 0 ? speed : 1.0);
    return stale.every((old) {
      final middle = (old + to) ~/ 2;
      return old < to ? _reported > middle : _reported < middle + played;
    });
  }

  void _emit({EmbyViewFailure? failure}) {
    if (!_current) return;
    final state = _manager.state;
    final resolution = _subtitleSource == null ? null : _manager.currentResolution;
    if (resolution != null) {
      _quality = _sourceQuality(
        resolution,
        audioIndex: _manager.audioStreamIndex,
        server: _owner._currentServer,
        itemPath: _raw['Path'] as String?,
      );
      _syncStats(resolution);
    }
    // Aether can emit an empty clock while its old item is being stopped,
    // including after a failed replacement. Keep the last resumable point.
    _reported = state.position == Duration.zero ? _reopenPosition ?? state.position : state.position;
    if (_seeking case (:final to, :final stale, :final since)? when _seekLanded(to, stale, since.elapsed)) {
      _clearSeeking();
    }
    final position = _seeking?.to ?? _reported;
    final duration = state.duration > Duration.zero ? state.duration : _item?.duration;
    final credits =
        _creditsStart ??
        (duration != null && duration > const Duration(seconds: 5)
            ? duration - const Duration(seconds: 5)
            : null);
    if (_acceptNativeEvents &&
        !_manager.bringupState.phase.isInProgress &&
        !_creditsShown &&
        !_creditsDismissed &&
        _next != null &&
        credits != null &&
        _reported >= credits) {
      _creditsShown = true;
    }
    final phase = _failed
        ? PlaybackPhase.failed
        : _ended
        ? PlaybackPhase.ended
        : _manager.bringupState.phase.isInProgress
        ? (_manager.bringupState.phase == PlaybackBringupPhase.resolving
              ? PlaybackPhase.preparing
              : PlaybackPhase.opening)
        : state.isBuffering
        ? PlaybackPhase.buffering
        : state.isPlaying
        ? PlaybackPhase.playing
        : PlaybackPhase.paused;
    String? trackId(int? index) => index == null || index < 0 ? null : '${_snapshot.generation}:$index';
    _snapshot = PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _target,
      item: _item,
      phase: phase,
      firstFrameLatency: _firstFrame,
      position: position,
      duration: duration,
      bufferedUntil: state.buffer,
      downloadSpeedBytesPerSec:
          _acceptNativeEvents && !_failed && !_ended && _owner.native is AetherNativePlayback
          ? (_owner.native as AetherNativePlayback).backend.downloadSpeedBytesPerSec
          : null,
      mediaSourceId: _subtitleSource?.mediaSourceId,
      quality: _quality,
      chapters: List.unmodifiable(_chapters),
      audioTracks: _tracks(resolution?.mediaStreams ?? [], 'Audio'),
      subtitleTracks: [
        ..._tracks(resolution?.mediaStreams ?? [], 'Subtitle').where((track) => track.id != _liveSubtitleId),
        if (_liveSubtitleId case final liveId?)
          PlaybackTrack(id: liveId, name: '简体中文 · AI 生成', language: 'zh', source: PlaybackTrackSource.ai),
        for (var i = 0; i < _externalSubtitles.length; i++)
          if (_indexedExternalIds[_externalSubtitles[i].contentKey] == null && _externalId(i) != _liveSubtitleId)
            PlaybackTrack(
              id: _externalId(i),
              name: _externalSubtitles[i].title ?? '外挂字幕',
              language: _externalSubtitles[i].language,
              source: _externalSubtitles[i].source,
              format: _externalSubtitles[i].codec,
              supportsSecondarySubtitle: _isSecondaryText(_externalSubtitles[i].codec),
            ),
      ],
      selectedAudioId: trackId(_manager.audioStreamIndex),
      secondarySubtitleId: _secondaryId,
      subtitleOverlayId: _wantsLiveSubtitle && _liveRendererReady ? _liveSubtitleId : null,
      liveNativeSubtitle: _liveNativeSubtitle,
      subtitleSelectionNotice: _subtitleSelectionNotice,
      selectedSubtitleId: _wantsLiveSubtitle
          ? _liveSubtitleId
          : _selectedExternal != null
          ? _visibleExternalId(_selectedExternal!)
          : _pendingExternal != null
          ? null
          : trackId(_manager.subtitleStreamIndex),
      volume: (_manager.volume / 100).clamp(0.0, 1.0),
      muted: _manager.isMuted,
      playbackSpeed: state.playbackSpeed > 0 ? state.playbackSpeed : 1.0,
      zoomMode: _zoomMode,
      stats: _stats,
      nativeSubtitlesSuppressed: _nativeSubtitlesSuppressed,
      previousEpisode: _previous,
      nextEpisode: _next,
      creditsStart: credits,
      introRange: _introRange != null && (duration == null || phase == PlaybackPhase.opening || phase == PlaybackPhase.preparing || _introRange!.end <= duration) ? _introRange : null,
      creditsPrompt: _creditsDismissed
          ? CreditsPromptState.dismissed
          : _creditsShown
          ? CreditsPromptState.countingDown
          : CreditsPromptState.hidden,
      fullscreenSupported: _owner.native.fullscreenSupported,
      audioOutput: _audioControlFailure == null ? _native.audioOutput : _native.audioOutput.withFailure(_audioControlFailure),
      frameRate: _native.frameRate,
      fullscreen: _fullscreen,
      pictureInPictureSupported: _native.pictureInPictureSupported,
      pictureInPicture: _native.pictureInPicture,
      anime4k: _native.anime4k,
      failure: failure ?? (_failed ? _snapshot.failure : null),
    );
    _changes.add(_snapshot);
  }

  List<PlaybackTrack> _tracks(List<Map<String, dynamic>> streams, String type) => [
    for (final stream in streams)
      if (stream['Type'] == type && stream['Index'] is num)
        PlaybackTrack(
          id: '${_snapshot.generation}:${(stream['Index'] as num).toInt()}',
          name: (stream['DisplayTitle'] ?? stream['Title'] ?? stream['Language'] ?? type).toString(),
          language: stream['Language'] as String?,
          format: stream['Codec'] as String?,
          layout: stream['ChannelLayout'] as String?,
          isForced: stream['IsForced'] == true,
          qualifiers: type == 'Subtitle' ? embySubtitleQualifiers(stream) : const [],
          supportsSecondarySubtitle: type == 'Subtitle' &&
              (_manager.canUseAsSecondarySubtitle((stream['Index'] as num).toInt()) ||
              _externalSubtitles.any((track) =>
                  _indexedExternalIds[track.contentKey] == (stream['Index'] as num).toInt() &&
                  _isSecondaryText(track.codec))),
          source: stream['IsExternal'] == true
              ? PlaybackTrackSource.embyExternal
              : PlaybackTrackSource.embedded,
        ),
  ];
  int _trackIndex(String id) {
    final parts = id.split(':');
    if (parts.length != 2 ||
        int.tryParse(parts[0]) != _snapshot.generation ||
        int.tryParse(parts[1]) == null) {
      throw const EmbyViewFailure('音轨或字幕已更新，请重新选择。', retryable: true);
    }
    return int.parse(parts[1]);
  }

  void _syncStats(StreamResolutionResult? resolution) {
    if (resolution == null) {
      _stats = null;
      _statsKey = null;
      return;
    }
    final audioIdx = _manager.audioStreamIndex;
    final subIdx = _manager.subtitleStreamIndex;
    final origSize = _native.anime4k.originalSize;
    final key = (
      resolution,
      _raw,
      audioIdx,
      subIdx,
      _selectedExternal,
      _wantsLiveSubtitle,
      _liveSubtitleId,
      _pendingExternal,
      _quality?.origin,
      origSize?.width,
      origSize?.height,
    );
    if (_statsKey == key) return;
    _statsKey = key;

    String? nonEmpty(dynamic value) {
      if (value == null) return null;
      final trimmed = value.toString().trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    String? basename(String? path) {
      if (path == null || path.trim().isEmpty) return null;
      final parts = path.trim().split(RegExp(r'[/\\]'));
      return parts.where((p) => p.isNotEmpty).lastOrNull;
    }

    final source = (_raw['MediaSources'] as List? ?? const [])
        .whereType<Map>()
        .where((s) => s['Id']?.toString() == resolution.mediaSourceId)
        .map((s) => s.cast<String, dynamic>())
        .firstOrNull;
    final streams = resolution.mediaStreams.isNotEmpty
        ? resolution.mediaStreams
        : records(source?['MediaStreams'] ?? _raw['MediaStreams']);

    final delivered = resolution.deliveredFormat;
    final video = streams.where((s) => s['Type'] == 'Video').firstOrNull;
    final audios = streams.where((s) => s['Type'] == 'Audio').toList();
    final effectiveAudioIdx = audioIdx ?? resolution.selectedAudioStreamIndex;
    final audio = effectiveAudioIdx == null
        ? audios.where((s) => s['IsDefault'] == true).firstOrNull ?? audios.firstOrNull
        : audios.where((s) => (s['Index'] as num?)?.toInt() == effectiveAudioIdx).firstOrNull ??
            audios.firstOrNull;

    String? subtitleTitle;
    String? subtitleFormat;
    PlaybackTrackSource? subtitleSource;
    if (_wantsLiveSubtitle && _liveSubtitleId != null) {
      subtitleTitle = '简体中文 · AI 生成';
      subtitleSource = PlaybackTrackSource.ai;
    } else if (_selectedExternal != null &&
        _selectedExternal! >= 0 &&
        _selectedExternal! < _externalSubtitles.length) {
      final ext = _externalSubtitles[_selectedExternal!];
      subtitleTitle = nonEmpty(ext.title) ?? '外挂字幕';
      subtitleFormat = nonEmpty(ext.codec);
      subtitleSource = ext.source;
    } else if (_pendingExternal == null && subIdx != null && subIdx >= 0) {
      final sub = streams
          .where((s) => s['Type'] == 'Subtitle' && (s['Index'] as num?)?.toInt() == subIdx)
          .firstOrNull;
      if (sub != null) {
        subtitleTitle = nonEmpty(sub['DisplayTitle']) ?? nonEmpty(sub['Title']) ?? nonEmpty(sub['Language']);
        subtitleFormat = nonEmpty(sub['Codec']);
        subtitleSource = sub['IsExternal'] == true
            ? PlaybackTrackSource.embyExternal
            : PlaybackTrackSource.embedded;
      }
    }

    final playMethod = switch (resolution.playMethod) {
      StreamPlayMethod.directPlay => PlaybackMethod.directPlay,
      StreamPlayMethod.directStream => PlaybackMethod.directStream,
      StreamPlayMethod.transcode => PlaybackMethod.transcode,
    };
    final origin =
        _quality?.origin ??
        (source != null || _raw['Path'] != null ? _owner._mapper.detectMediaOrigin(_raw, source: source) : null);

    _stats = PlaybackStats(
      playMethod: playMethod,
      transcodeReasons: List<String>.unmodifiable(resolution.transcodingReasons),
      videoCodec: nonEmpty(delivered?.videoCodec) ?? nonEmpty(video?['Codec']),
      videoProfile: nonEmpty(video?['Profile']),
      videoWidth: (video?['Width'] as num?)?.toInt() ?? origSize?.width,
      videoHeight: (video?['Height'] as num?)?.toInt() ?? origSize?.height,
      videoFrameRate: ((video?['RealFrameRate'] ?? video?['AverageFrameRate']) as num?)?.toDouble(),
      videoRange: _resolveVideoRange(resolution.videoRangeType, video),
      videoBitrateBps:
          delivered?.videoBitrate ??
          (video?['BitRate'] as num?)?.toInt() ??
          resolution.sourceBitrate ??
          (source?['Bitrate'] as num?)?.toInt(),
      audioCodec: nonEmpty(delivered?.audioCodec) ?? nonEmpty(audio?['Codec']),
      audioChannels: (audio?['Channels'] as num?)?.toInt(),
      audioChannelLayout: nonEmpty(audio?['ChannelLayout']),
      audioSampleRate: (audio?['SampleRate'] as num?)?.toInt(),
      audioBitrateBps: delivered?.audioBitrate ?? (audio?['BitRate'] as num?)?.toInt(),
      subtitleTitle: subtitleTitle,
      subtitleFormat: subtitleFormat,
      subtitleSource: subtitleSource,
      container:
          nonEmpty(delivered?.container) ??
          nonEmpty(resolution.container) ??
          nonEmpty(source?['Container']) ??
          nonEmpty(_raw['Container']),
      fileSizeBytes: (source?['Size'] as num?)?.toInt(),
      fileName: basename(source?['Path'] as String?) ?? basename(_raw['Path'] as String?),
      origin: origin,
    );
  }

  @override
  Widget videoSurface({Key? key}) => _owner.native.videoSurface(key: key, zoomMode: _zoomMode);
  @override
  Future<void> resume() => _control(_manager.resume);

  @override
  Future<void> pause() => _control(_manager.pause);

  @override
  Future<void> seek(Duration position) async {
    if (!_current) return;
    final revision = ++_transportRevision;
    _reopenPosition = null;
    final end = _snapshot.duration;
    final clamped = position < Duration.zero
        ? Duration.zero
        : end != null && position > end
        ? end
        : position;
    final replaced = _seeking;
    _clearSeeking();
    _seeking = (
      to: clamped,
      stale: {_reported, ...?replaced?.stale, ?replaced?.to}..remove(clamped),
      since: Stopwatch()..start(),
    );
    // A refused seek never gets there; fall back to the real position.
    _seekingTimeout = Timer(const Duration(seconds: 3), () {
      _clearSeeking();
      _emit();
    });
    _emit();
    try {
      await _manager.seekTo(clamped);
    } catch (_) {
      if (revision == _transportRevision) _clearSeeking();
      rethrow;
    } finally {
      _emit();
    }
  }

  @override
  Future<void> seekBy(Duration delta) => seek(_snapshot.position + delta);
  @override
  Future<void> setVolume(double fraction) async {
    if (!_current) return;
    final volume = fraction.clamp(0.0, 1.0) * 100;
    await _owner.native.backend.setVolume(_manager.isMuted ? 0 : volume);
    _manager.reportVolumeState(volume: volume, isMuted: _manager.isMuted, reportImmediately: true);
    _emit();
  }

  @override
  Future<void> setMuted(bool muted) async {
    if (!_current) return;
    await _owner.native.backend.setVolume(muted ? 0 : _manager.volume);
    _manager.reportVolumeState(volume: _manager.volume, isMuted: muted, reportImmediately: true);
    _emit();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    if (!_current) return;
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    await _manager.setPlaybackSpeed(clamped);
    _emit();
  }

  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {
    if (!_current || _zoomMode == mode) return;
    _zoomMode = mode;
    _emit();
  }

  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) =>
      setLearningCapture(enabled: _learningCaptureEnabled || suppressed, hideNative: suppressed);

  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {
    if (!_current) return;
    final hidden = enabled && hideNative;
    if (_learningCaptureEnabled == enabled && _nativeSubtitlesSuppressed == hidden) return;
    _learningCaptureEnabled = enabled;
    _nativeSubtitlesSuppressed = hidden;
    _restoreLearningCapture = enabled && !_native.firstFrame;
    if (!enabled) _liveNativeSubtitle = null;
    await _applyLearningCapture();
    _emit();
  }

  Future<void> _applyLearningCapture() async {
    try {
      await _owner.native.setLearningSubtitleCapture(
        enabled: _learningCaptureEnabled,
        hideNative: _nativeSubtitlesSuppressed,
      );
    } catch (_) {}
  }

  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {
    // The TV pause card treats completion as acknowledgement from the player.
    if (!_current) throw StateError('Inactive subtitle session');
    await _owner.native.setSubtitleSafeInsets(insets);
    if (!_current) throw StateError('Inactive subtitle session');
  }

  @override
  Future<void> selectAudio(String trackId) async {
    final index = _trackIndex(trackId);
    final choice = ++_audioChoice, generation = _snapshot.generation, mediaEpoch = _subtitleMediaEpoch;
    return _subtitleOperation(() async {
      final currentGeneration = _snapshot.generation;
      if (!_current || choice != _audioChoice || mediaEpoch != _subtitleMediaEpoch ||
          (generation != currentGeneration && _previousTrackGeneration != generation) ||
          index == _manager.audioStreamIndex && _manager.currentResolution != null) return;
      try {
        await _control(() => _manager.changeAudioTrack(
          index, prepareReopen: _prepareTrackReopen(currentGeneration, () => choice == _audioChoice, 'audio'),
        ));
      } on EmbyViewFailure catch (failure) {
        if (failure.code != 'trackSwitchCancelled') rethrow;
      }
    });
  }

  PrepareTrackReopen _prepareTrackReopen(int generation, bool Function() stillSelected, String kind,
      {void Function(int)? onReopened}) {
    final transport = _transportRevision;
    bool current() => _current && !_failed && !_ended && stillSelected() &&
        _transportRevision == transport && _snapshot.generation == generation;
    return (request) async {
      void checkCurrent() {
        if (!current()) throw const EmbyViewFailure('轨道选择已更新。', code: 'trackSwitchCancelled');
      }
      checkCurrent();
      late StreamResolutionResult Function() activate;
      try {
        await _owner._resolver.resolve(
          _manager.queueService.currentItem,
          deviceProfile: request.deviceProfile,
          maxStreamingBitrate: request.maxStreamingBitrate,
          audioStreamIndex: request.audioStreamIndex,
          subtitleStreamIndex: request.subtitleStreamIndex,
          startTimeTicks: request.position.inMicroseconds * 10,
          mediaSourceId: request.mediaSourceId,
          enableDirectPlay: request.enableDirectPlay,
          enableDirectStream: request.enableDirectStream,
          enableTranscoding: request.enableTranscoding,
          freshAddress: true,
          onPrepared: (item, result, info, address) {
            activate = () {
              final replacesSource = _current && _subtitleSource?.generation == generation;
              _owner._resolved(item, result, info, address,
                subtitleSwitchFrom: kind == 'audio' ? null : generation, disablesSubtitles: kind == 'off');
              if (result.mediaSourceId == request.mediaSourceId) _previousTrackGeneration = generation;
              if (replacesSource && _current && _subtitleSource?.subtitleSwitchFrom == generation) {
                onReopened?.call(_snapshot.generation);
              }
              _record('trackReopen.$kind');
              return result;
            };
          },
        );
      } catch (_) {
        checkCurrent();
        _record('trackReopenRejected.$kind', failure: 'sourceUnavailable');
        throw const EmbyViewFailure('暂时无法取得播放源，已保留原轨道。', retryable: true, code: 'trackSourceUnavailable');
      }
      checkCurrent();
      _reopenPosition = _manager.currentPlaybackPosition;
      return activate;
    };
  }

  @override
  int get subtitleSelectionRevision => _subtitleChoice;

  void _clearLiveSubtitle() {
    _previousSubtitleId = null;
    _liveSubtitleId = null;
    _wantsLiveSubtitle = false;
    _liveRendererReady = false;
  }

  @override
  Future<void> setLiveSubtitle(String trackId, {required int generation, required bool select}) async {
    _checkSubtitleGeneration(generation);
    final follow = select || _wantsLiveSubtitle;
    _liveSubtitleId = trackId;
    if (follow) {
      if (_wantsLiveSubtitle && _liveRendererReady) {
        if (select) ++_subtitleChoice;
      } else {
        return selectSubtitle(trackId);
      }
    }
    _emit();
  }

  @override
  Future<void> endLiveSubtitle(String trackId, {String? replacementId}) {
    if (trackId != _liveSubtitleId) return Future.value();
    if (replacementId == null || !_wantsLiveSubtitle) {
      final restore = _wantsLiveSubtitle, previous = _previousSubtitleId;
      _clearLiveSubtitle();
      _emit();
      return restore && _current && !_ended && !_failed && _acceptNativeEvents
          ? selectSubtitle(previous)
          : Future.value();
    }
    final generation = _snapshot.generation;
    return _subtitleOperation(() async {
      bool current() => _current && trackId == _liveSubtitleId && _wantsLiveSubtitle;
      if (trackId != _liveSubtitleId) return;
      if (current()) {
        _liveRendererReady = false;
        _emit();
        try {
          await _selectNativeSubtitle(replacementId, generation, current);
        } catch (error) {
          if (error is! NativeSubtitleSelectionFailed && error is! ExternalSubtitleUnavailable) rethrow;
          if (!current() || generation != _snapshot.generation) return;
          final revision = _subtitleChoice;
          var restore = _previousSubtitleId;
          _clearLiveSubtitle();
          bool stillCurrent() => _current && generation == _snapshot.generation &&
              revision == _subtitleChoice;
          try {
            await _selectNativeSubtitle(restore, generation, stillCurrent, force: true);
          } catch (_) {
            if (!stillCurrent()) return;
            restore = null;
            await _selectNativeSubtitle(null, generation, stillCurrent, force: true);
          }
          if (stillCurrent()) {
            final name = _snapshot.subtitleTracks.where((track) => track.id == restore).firstOrNull?.name;
            _subtitleSelectionNotice = (revision: ++_subtitleChoice,
                message: '字幕加载失败，已切回 ${name ?? '关闭字幕'}');
            _emit();
          }
          return;
        }
      }
      if (trackId == _liveSubtitleId) {
        _clearLiveSubtitle();
        _emit();
      }
    });
  }

  Future<void> _handleAutomaticExternalSubtitleFailure(Object error) async {
    if (!_current || !_acceptNativeEvents || _beforeSubtitleChoice != null) return;
    if (error is PlatformException &&
        (error.code == 'stale_source' || error.code == 'stale_subtitle_selection')) return;
    final generation = _snapshot.generation;
    // An automatic selection has no confirmed predecessor on this source.
    // Keep the media running with subtitles off, and report that fallback.
    try {
      final operation = _selectSubtitle(null, remember: false);
      final revision = _subtitleChoice;
      await operation;
      if (!_current || !_acceptNativeEvents || generation != _snapshot.generation ||
          revision != _subtitleChoice) return;
      _subtitleSelectionNotice = (revision: revision, message: '字幕加载失败，已切回 关闭字幕');
      _emit();
    } catch (_) {
      // A source change during the fallback belongs to the next session.
    }
  }

  int? _retainedSubtitleIndex(String id) {
    for (var index = 0; index < _externalSubtitles.length; index++) {
      if (_visibleExternalId(index) == id || _externalId(index) == id) return index;
    }
    return null;
  }

  Future<void> _clearSecondarySubtitle(int generation) async {
    if (_secondaryId == null) return;
    _checkSubtitleGeneration(generation);
    await _owner.native.backend.setSecondarySubtitle();
    _checkSubtitleGeneration(generation);
    _resetSecondarySelection();
    _emit();
  }

  Future<int> _ensureMountedSidecar(NativeSidecar subtitle, int generation, bool Function() current,
      {void Function(int)? onReopened}) async {
    if (_owner.native.hasMountedSubtitle(subtitle.url)) return generation;
    final previousPrimary = _selectedExternal;
    final previousSecondaryExternal = _secondaryExternalIndex;
    final previousSecondaryIndex = _secondaryStreamId == null ? null : _trackIndex(_secondaryStreamId!);
    final previous = _additionalNativeSidecars[subtitle.url];
    _additionalNativeSidecars[subtitle.url] = subtitle;
    try {
      await _manager.reopenForAdditionalSubtitle(
        _prepareTrackReopen(generation, current, 'additionalSubtitle', onReopened: onReopened),
      );
    } catch (_) {
      if (previous == null) _additionalNativeSidecars.remove(subtitle.url);
      rethrow;
    }
    final newGeneration = _snapshot.generation;
    if (!current() || !_current || _subtitleSource?.subtitleSwitchFrom != generation ||
        !_owner.native.hasMountedSubtitle(subtitle.url)) {
      throw const EmbyViewFailure('字幕所属的影片已变更或字幕未能加载。', retryable: true);
    }
    if (previousPrimary != null) {
      await _manager.waitForInitialTrackSelection();
      _checkSubtitleGeneration(newGeneration);
      if (!current()) return newGeneration;
      await _loadExternal(_externalSubtitles[previousPrimary], newGeneration, select: true);
      _checkSubtitleGeneration(newGeneration);
      _selectedExternal = previousPrimary;
    }
    if (previousSecondaryExternal != null) {
      final sidecar = _externalSubtitles[previousSecondaryExternal];
      await _owner.native.backend.setSecondarySubtitle(url: sidecar.url, codec: sidecar.codec, language: sidecar.language);
      _checkSubtitleGeneration(newGeneration);
      _secondaryExternalIndex = previousSecondaryExternal;
    } else if (previousSecondaryIndex != null) {
      final delivery = _manager.secondarySubtitleDelivery(previousSecondaryIndex);
      if (delivery != null) {
        final externalUrl = delivery.embeddedTrackId != null ? null : delivery.url;
        await _owner.native.backend.setSecondarySubtitle(
          embeddedTrackId: delivery.embeddedTrackId, url: externalUrl, codec: delivery.codec, language: delivery.language);
        _checkSubtitleGeneration(newGeneration);
        _secondaryStreamId = '$newGeneration:$previousSecondaryIndex';
      }
    }
    return newGeneration;
  }

  @override
  Future<void> selectSecondarySubtitle(String? trackId) {
    var generation = _snapshot.generation;
    final selectionRevision = _subtitleChoice;
    return _subtitleOperation(() async {
      _checkSubtitleGeneration(generation);
      if (trackId == null || trackId == _snapshot.selectedSubtitleId) {
        await _clearSecondarySubtitle(generation);
        unawaited(
          _owner.subtitleMemory?.updateSecondary(
            _target.itemId,
            mediaSourceId: _subtitleSource?.mediaSourceId,
          ),
        );
        return;
      }
      if (_manager.bringupState.phase.isInProgress) {
        throw const EmbyViewFailure('请稍候，正在打开影片。', retryable: true);
      }
      if (_wantsLiveSubtitle || _snapshot.selectedSubtitleId == null) {
        throw const EmbyViewFailure('请先选择普通主字幕，再叠加副字幕。');
      }
      final track = _snapshot.subtitleTracks.where((t) => t.id == trackId).firstOrNull;
      if (track == null || !track.supportsSecondarySubtitle) {
        throw const EmbyViewFailure('仅支持叠加 SRT / VTT 文本字幕。');
      }
      final retained = _retainedSubtitleIndex(trackId);
      if (retained != null) {
        final subtitle = _externalSubtitles[retained];
        generation = await _ensureMountedSidecar(subtitle.nativeSidecar, generation,
            () => _subtitleChoice == selectionRevision);
        await _owner.native.backend.setSecondarySubtitle(
          url: subtitle.url, codec: subtitle.codec, language: subtitle.language,
        );
      } else {
        final delivery = _manager.secondarySubtitleDelivery(_trackIndex(trackId));
        if (delivery == null) {
          throw const EmbyViewFailure('此字幕暂不可叠加。', retryable: true);
        }
        final externalUrl = delivery.embeddedTrackId != null ? null : delivery.url;
        if (externalUrl != null) {
          generation = await _ensureMountedSidecar(
            (url: externalUrl, title: null, language: delivery.language, codec: delivery.codec),
            generation, () => _subtitleChoice == selectionRevision);
        }
        await _owner.native.backend.setSecondarySubtitle(
          embeddedTrackId: delivery.embeddedTrackId, url: externalUrl,
          codec: delivery.codec, language: delivery.language,
        );
      }
      _checkSubtitleGeneration(generation);
      _secondaryExternalIndex = retained;
      _secondaryStreamId = retained == null ? '$generation:${trackId.split(':').last}' : null;
      _emit();
      unawaited(
        _owner.subtitleMemory?.updateSecondary(
          _target.itemId,
          mediaSourceId: _subtitleSource?.mediaSourceId,
          secondaryStreamIndex: retained == null ? _trackIndex(_secondaryStreamId!) : null,
          secondaryContentKey: retained != null
              ? _externalSubtitles[retained].contentKey
              : null,
        ),
      );
    });
  }

  @override
  Future<void> selectSubtitle(String? trackId) =>
      _selectSubtitle(trackId, remember: true);

  @override
  Future<void> selectAutomaticSubtitle(String? trackId) =>
      _selectSubtitle(trackId, remember: false);

  Future<void> _selectSubtitle(String? trackId, {required bool remember}) async {
    final generation = _snapshot.generation, mediaEpoch = _subtitleMediaEpoch;
    if (trackId != null && trackId != _liveSubtitleId && !trackId.startsWith('$generation:external')) {
      _trackIndex(trackId); // Reject a retired row before changing the current selection.
    }
    final before = _beforeSubtitleChoice ??= (
      selected: _snapshot.selectedSubtitleId,
      previous: _previousSubtitleId,
      live: _wantsLiveSubtitle && _liveRendererReady,
      nativeEnableAttempts: _nativeEnableAttempts,
    );
    final choice = ++_subtitleChoice;
    _subtitleSelectionNotice = null;
    if (_owner.native is Media3NativePlayback && trackId != _snapshot.selectedSubtitleId) {
      _liveNativeSubtitle = null;
    }
    // Cancel a decode immediately, not when this choice reaches the serialized
    // track-operation queue. Its eventual reply belongs to the retired choice.
    unawaited(_owner.native.supersedeExternalSubtitleSelection().catchError((Object _) {}));
    final live = trackId != null && trackId == _liveSubtitleId;
    if (live && !_wantsLiveSubtitle) _previousSubtitleId = _snapshot.selectedSubtitleId;
    _wantsLiveSubtitle = live;
    _liveRendererReady = false;
    _emit();
    return _subtitleOperation(() async {
      var targetGeneration = generation;
      bool current() => choice == _subtitleChoice && (!live || trackId == _liveSubtitleId);
      bool currentSource() => current() && _current && _acceptNativeEvents &&
          mediaEpoch == _subtitleMediaEpoch && targetGeneration == _snapshot.generation &&
          targetGeneration == _subtitleSource?.generation;
      void reopened(int newGeneration) => targetGeneration = newGeneration;
      String? currentTrackId(String? id) => id != null && id.startsWith('$generation:')
          ? '$targetGeneration:${id.split(':').last}' : id;
      try {
        if (choice != _subtitleChoice) return;
        var rendererId = live ? null : trackId;
        // A pick made after teardown began still belongs to this file. Only
        // carry it through this exact track replacement, never through a
        // navigation, seek recovery or a different media version.
        if (_snapshot.generation != generation && _previousTrackGeneration == generation &&
            _subtitleMediaEpoch == mediaEpoch) {
          targetGeneration = _snapshot.generation;
          if (rendererId != null) rendererId = '$targetGeneration:${rendererId.split(':').last}';
          if (live && _liveSubtitleId == null) _liveSubtitleId = trackId;
          _wantsLiveSubtitle = live;
        }
        if (!current()) return;
        final retained = rendererId == null ? null : _retainedSubtitleIndex(rendererId);
        final canonicalId = retained == null ? rendererId : _visibleExternalId(retained);
        if (canonicalId == null || canonicalId == _secondaryId) {
          await _clearSecondarySubtitle(targetGeneration);
        }
        if (!current()) return;
        await _selectNativeSubtitle(rendererId, targetGeneration, current, onReopened: reopened);
        if (currentSource()) {
          _liveRendererReady = live;
          if (remember && !live) {
            _recordRememberedSubtitle(rendererId);
          }
        }
      } catch (error) {
        final receiptFailure = error is NativeSubtitleSelectionFailed || error is ExternalSubtitleUnavailable;
        final staleReceipt = error is PlatformException &&
            (error.code == 'stale_source' || error.code == 'stale_subtitle_selection');
        if (staleReceipt || (receiptFailure && !currentSource())) return;
        var restoredId = before.selected;
        if (currentSource()) {
          var restoreLive = before.live && before.selected == _liveSubtitleId;
          final restore = before.live ? before.previous : before.selected;
          restoredId = restoreLive ? before.selected : restore;
          _wantsLiveSubtitle = restoreLive;
          _previousSubtitleId = currentTrackId(before.previous);
          // The manager may already have changed its stream index before the
          // renderer rejected the command. Reapply the last committed choice.
          // If only a disable was attempted, the native renderer was already
          // confirmed off for this live track and could never have turned on.
          final managerIndex = _manager.subtitleStreamIndex;
          final rendererSelection = _selectedExternal != null
              ? _visibleExternalId(_selectedExternal!)
              : managerIndex != null && managerIndex >= 0 ? '$targetGeneration:$managerIndex' : null;
          final sourceUntouched = receiptFailure &&
              _nativeEnableAttempts == before.nativeEnableAttempts + 1 &&
              rendererSelection == currentTrackId(before.selected) || error is EmbyViewFailure &&
              (error.code == 'trackSourceUnavailable' || error.code == 'trackSwitchCancelled');
          if (!sourceUntouched && (!restoreLive || before.nativeEnableAttempts != _nativeEnableAttempts)) {
            try {
              await _selectNativeSubtitle(restoreLive ? null : currentTrackId(restore), targetGeneration,
                  current, force: true, onReopened: reopened);
            } catch (_) {
              if (!receiptFailure) rethrow;
              if (!currentSource()) return;
              // The original sidecar may have become unreadable as well.
              // In that case an explicit off is the only confirmed fallback.
              await _selectNativeSubtitle(null, targetGeneration, current, force: true, onReopened: reopened);
              if (!currentSource()) return;
              restoreLive = false;
              restoredId = null;
              _wantsLiveSubtitle = false;
            }
          }
          if (currentSource()) _liveRendererReady = restoreLive;
        }
        if (receiptFailure) {
          if (!currentSource()) return;
          final name = _snapshot.subtitleTracks.where((track) => track.id == currentTrackId(restoredId)).firstOrNull?.name;
          final message = '字幕加载失败，已切回 ${name ?? '关闭字幕'}';
          _subtitleSelectionNotice = (revision: choice, message: message);
          throw EmbyViewFailure(message, retryable: true, code: 'subtitleLoadFailed');
        }
        if (error is EmbyViewFailure && error.code == 'trackSwitchCancelled') return;
        rethrow;
      } finally {
        if (choice == _subtitleChoice) {
          _beforeSubtitleChoice = null;
          _emit();
        }
      }
    });
  }

  Future<void> _selectNativeSubtitle(String? trackId, int generation, bool Function() current,
      {bool force = false, void Function(int)? onReopened}) async {
    _checkSubtitleGeneration(generation);
    final alreadyOff = _reopenedWithoutSubtitles && (_manager.subtitleStreamIndex ?? -1) < 0 &&
        _selectedExternal == null && _pendingExternal == null;
    _reopenedWithoutSubtitles = false;
    if (trackId == null && alreadyOff) return;
    await _applyNativeSubtitle(trackId, generation, current, force: force, onReopened: onReopened);
  }

  Future<void> _applyNativeSubtitle(String? trackId, int generation, bool Function() current,
      {required bool force, void Function(int)? onReopened}) async {
    final source = _subtitleSource!;
    final mediaEpoch = _subtitleMediaEpoch;
    int? externalIndex, streamIndex;
    if (trackId != null && trackId.startsWith('$generation:external')) {
      externalIndex = int.tryParse(trackId.split('external').last);
      if (externalIndex == null || externalIndex < 0 || externalIndex >= _externalSubtitles.length) {
        throw const EmbyViewFailure('字幕已更新，请重新选择。', retryable: true);
      }
    } else if (trackId != null) {
      streamIndex = _trackIndex(trackId);
      final retained = _externalSubtitles.indexWhere((track) => _indexedExternalIds[track.contentKey] == streamIndex);
      // The surviving Emby ID represents the same subtitle. The retained
      // local delivery remains selectable without another server download.
      if (retained >= 0) externalIndex = retained;
    }
    if (externalIndex != null) {
      if (!force && _selectedExternal == externalIndex) return;
      final subtitle = _externalSubtitles[externalIndex];
      // An already active local sidecar can be replaced directly: turning
      // it off first would lose the current subtitle when loading fails.
      if (_selectedExternal == null) {
        _owner._lastSubtitleDisableWasForExternal = true;
        await _manager.disableSubtitles(prepareReopen: _prepareTrackReopen(generation, current, 'off', onReopened: onReopened));
        if (!current()) return;
        if (_subtitleSource?.subtitleSwitchFrom == generation && _subtitleMediaEpoch == mediaEpoch) {
          generation = _snapshot.generation;
        }
        _checkSubtitleGeneration(generation);
      }
      try {
        generation = await _ensureMountedSidecar(subtitle.nativeSidecar, generation, current, onReopened: onReopened);
        await _manager.waitForInitialTrackSelection();
        _checkSubtitleGeneration(generation);
        if (!current()) return;
        await _loadExternal(subtitle, generation, select: true);
      } catch (_) {
        if (_current && generation == _snapshot.generation) _emit();
        rethrow;
      }
      _checkSubtitleGeneration(generation);
      if (!current()) {
        // This RPC changed the renderer. A queued choice must reapply its
        // own delivery even if it was the previously committed sidecar.
        _selectedExternal = null;
        return;
      }
      _selectedExternal = externalIndex;
      _pendingExternal = null;
      return;
    }
    _owner._lastSubtitleDisableWasForExternal = false;
    if (streamIndex == null) {
      await _manager.disableSubtitles(prepareReopen: _prepareTrackReopen(generation, current, 'off', onReopened: onReopened));
    } else {
      ++_nativeEnableAttempts;
      await _manager.changeSubtitleTrack(streamIndex, prepareReopen: _prepareTrackReopen(generation, current, 'subtitle', onReopened: onReopened));
    }
    // The manager may rebuild the same media source to apply the choice.
    // Only commit it after success; never clear a successor item's state.
    if (!_current ||
        mediaEpoch != _subtitleMediaEpoch ||
        _subtitleSource?.target.itemId != source.target.itemId ||
        _subtitleSource?.mediaSourceId != source.mediaSourceId) {
      throw const EmbyViewFailure('字幕所属的影片已变更。', retryable: true);
    }
    _selectedExternal = null;
    _pendingExternal = null;
  }

  void _recordRememberedSubtitle(String? rendererId) {
    final memory = _owner.subtitleMemory;
    if (memory == null) return;
    final itemId = _target.itemId;
    final mediaSourceId = _subtitleSource?.mediaSourceId;
    final now = DateTime.now().toUtc();
    if (_selectedExternal != null &&
        _selectedExternal! >= 0 &&
        _selectedExternal! < _externalSubtitles.length) {
      final sub = _externalSubtitles[_selectedExternal!];
      unawaited(
        memory.save(
          itemId,
          RememberedSubtitleChoice(
            contentKey: sub.contentKey,
            filename: sub.title,
            language: sub.language,
            codec: sub.codec,
            updatedAt: now,
          ),
          mediaSourceId: mediaSourceId,
        ),
      );
      return;
    }
    if (rendererId == null) {
      unawaited(
        memory.save(
          itemId,
          RememberedSubtitleChoice.off(updatedAt: now),
          mediaSourceId: mediaSourceId,
        ),
      );
      return;
    }
    final streamIdx = _manager.subtitleStreamIndex;
    if (streamIdx == null || streamIdx < 0) return;
    final streams = _manager.currentResolution?.mediaStreams ?? const [];
    final stream = streams
        .where((s) => s['Type'] == 'Subtitle' && s['Index'] == streamIdx)
        .firstOrNull;
    unawaited(
      memory.save(
        itemId,
        RememberedSubtitleChoice(
          streamIndex: streamIdx,
          language: stream?['Language'] as String?,
          title:
              (stream?['DisplayTitle'] ?? stream?['Title'])?.toString(),
          codec: stream?['Codec'] as String?,
          updatedAt: now,
        ),
        mediaSourceId: mediaSourceId,
      ),
    );
  }

  @override
  Future<void> setAnime4k(bool enabled) async {
    if (_current) {
      _animeRequested = enabled;
      _animeOverride = enabled;
      await _owner.native.setAnime4k(enabled);
    }
  }

  @override
  Future<void> setAnime4kComparison(double? split) =>
      _control(() => _owner.native.setAnime4kComparison(split));

  @override
  Future<void> setPictureInPicture(bool enabled) =>
      _control(() => _owner.native.setPictureInPicture(enabled));

  @override
  Future<void> setFullscreen(bool enabled) async {
    if (!_current || !_owner.native.fullscreenSupported) return;
    if (enabled && !_fullscreen) {
      _enteredFullscreenInSession = true;
    } else if (!enabled) {
      _enteredFullscreenInSession = false;
    }
    await _owner.native.setFullscreen(enabled);
    _fullscreen = _owner.native.fullscreen;
    _emit();
  }

  @override
  Future<void> skipIntro() async {
    if (_current && _acceptNativeEvents && _snapshot.canSkipIntro) await seek(_snapshot.introRange!.end);
  }
  @override
  Future<void> toggleAudioOutput() async {
    if (!_current) return;
    final audio = _snapshot.audioOutput;
    if (!audio.switchingSupported || audio.pendingDeviceId != null) return;
    if (audio.current?.kind == AudioOutputKind.bluetooth) {
      final hdmi = audio.devices.where((device) => device.kind == AudioOutputKind.hdmi).firstOrNull;
      if (hdmi == null) {
        const failure = EmbyViewFailure('没有已连接的 HDMI 输出设备', code: 'audioOutput');
        _audioControlFailure = failure;
        _emit();
        throw failure;
      }
      await selectAudioOutput(hdmi.id);
    } else {
      // The native port orders currently connected Bluetooth devices by their
      // actual use. The most recent remembered device may be disconnected.
      final bluetooth = audio.devices.where((device) => device.kind == AudioOutputKind.bluetooth);
      final target = bluetooth.where((device) => device.id == audio.lastBluetoothDeviceId).firstOrNull ?? bluetooth.firstOrNull;
      if (target == null) await openAudioOutputSettings();
      else await selectAudioOutput(target.id);
    }
  }
  @override
  Future<void> selectAudioOutput(String deviceId) =>
      _audioControl(() => _owner.native.selectAudioOutput(deviceId));
  @override
  Future<void> openAudioOutputSettings() => _audioControl(_owner.native.openAudioOutputSettings);

  Future<void> _audioControl(Future<void> Function() action) async {
    if (!_current || !_snapshot.audioOutput.switchingSupported) return;
    final generation = _snapshot.generation;
    _audioControlFailure = null;
    try {
      await action();
    } on EmbyViewFailure catch (failure) {
      if (_current && _snapshot.generation == generation) _audioControlFailure = failure;
      rethrow;
    } finally {
      if (_current && _snapshot.generation == generation) _emit();
    }
  }

  @override
  Future<void> playPrevious() => _control(() async {
    final prevIndex = _manager.queueService.currentIndex - 1;
    if (prevIndex >= 0 && prevIndex < _manager.queueService.length) {
      await _manager.playFromQueue(prevIndex);
    }
  });

  @override
  Future<void> playNext({bool finishCurrent = false}) {
    final pending = _nextSwitch;
    if (pending != null) return pending;
    final task = _control(() async {
      final itemId = _target.itemId;
      final epoch = _adjacentEpoch;
      if (_manager.queueService.peekNext == null) {
        await _loadAdjacent();
        if (!_current || epoch != _adjacentEpoch || itemId != _target.itemId) return;
        final next = _next;
        if (next == null) {
          if (_item?.kind != MediaKind.episode) {
            await (finishCurrent ? _manager.nextInQueueAsFinished() : _manager.nextInQueue());
          }
          return;
        }
        // Rejoin the manager's normal queue path. It owns track carry-over,
        // fresh source resolution and stop/progress reports for the old item.
        final raw = await _owner.client.itemsApi.getItem(next.id);
        if (!_current || epoch != _adjacentEpoch || itemId != _target.itemId) return;
        if (playbackItemId(raw) != next.id) return;
        if (_manager.queueService.peekNext == null) _manager.queueService.insertNext(raw);
      }
      await (finishCurrent ? _manager.nextInQueueAsFinished() : _manager.nextInQueue());
    });
    _nextSwitch = task;
    return task.whenComplete(() {
      if (identical(_nextSwitch, task)) _nextSwitch = null;
    });
  }

  @override
  Future<bool> playEpisode(String itemId) async {
    if (!_current || itemId.isEmpty) return false;
    final items = _manager.queueService.items;
    final index = items.indexWhere((item) => playbackItemId(item) == itemId);
    if (index < 0) return false;
    if (index == _manager.queueService.currentIndex) return true;
    await _control(() => _manager.playFromQueue(index));
    return true;
  }

  @override
  Future<void> playTitle(PlayTarget target) async {
    if (!_current) return;
    final turn = ++_titleTurn;
    // Stepping away and straight back leaves the running title alone.
    if (target.itemId == _target.itemId && _titleSwitches == 0) return;
    bool current() => _current && turn == _titleTurn;
    final raw = await _owner.client.itemsApi.getItem(target.itemId);
    if (!current()) return;
    // Picking a member of the current queue must not discard its order
    // before the new source opens. A failed open can still be retried here.
    final queued = _manager.queueService.items;
    final index = _target.queueItemIds.contains(target.itemId)
        ? queued.indexWhere((row) => playbackItemId(row) == target.itemId)
        : -1;
    final items = index < 0 ? [raw] : (queued.toList()..[index] = raw);
    ++_titleSwitches;
    try {
      await _control(() => _manager.playItems(
        items,
        startIndex: index < 0 ? 0 : index,
        startPosition:
            target.startAt ?? ticks((raw['UserData'] as Map?)?['PlaybackPositionTicks']) ?? Duration.zero,
        mediaSourceId: target.mediaSourceId,
        carryTrackSelections: true,
      ));
    } catch (error) {
      if (current()) _fail('openFailed', error: error);
    } finally {
      --_titleSwitches;
    }
  }

  @override
  Future<void> queueTitles(String itemId, List<String> ids) async {
    final turn = ++_queueTurn;
    final queue = _manager.queueService;
    bool current() => _current && turn == _queueTurn && playbackItemId(queue.currentItem) == itemId;
    if (!current()) return;
    final rows = <String, dynamic>{for (final item in queue.items) playbackItemId(item): item};
    if (listEquals([for (final item in queue.items.skip(queue.currentIndex + 1)) playbackItemId(item)], ids)) return;
    void apply() {
      final index = queue.currentIndex;
      queue.setQueue([...queue.items.take(index + 1), for (final id in ids) ?rows[id]], startIndex: index);
    }

    final missing = [for (final id in ids) if (!rows.containsKey(id)) id];
    if (missing.isNotEmpty) {
      // What left the list must not play, however long the rest takes to load.
      apply();
      rows.addAll(await _queueItems(missing));
      if (!current()) return;
    }
    apply();
  }

  Future<Map<String, Map<String, dynamic>>> _queueItems(List<String> ids) async {
    final response = await _owner.client.itemsApi.getItems(
      ids: ids,
      fields: 'MediaSources,MediaStreams,Chapters,Path,UserData,Overview,RunTimeTicks,ProductionYear,CommunityRating,BackdropImageTags',
      enableUserData: true,
    );
    return {
      for (final item in (response['Items'] as List? ?? []).whereType<Map>())
        playbackItemId(item): Map<String, dynamic>.from(item),
    };
  }

  Future<void> _control(Future<void> Function() action) async {
    if (!_current) return;
    await action();
    _emit();
  }

  @override
  Future<void> dismissCreditsPrompt() async {
    if (!_current) return;
    _creditsDismissed = true;
    _manager.suppressAutoNext = true;
    _emit();
  }

  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async =>
      _current ? _thumbnails.at(position, chapters: _chapters) : null;

  @override
  Future<void> retryOpen() async {
    if (!_current || _openingTask != null) return;
    _owner._syncBaseUrlIfChanged();
    final currentServer = _owner._currentServer;
    _owner._cache.invalidateForItem(
      server: currentServer,
      user: _owner._user,
      item: _target.itemId,
    );
    if (_subtitleSource case final currentSource?) {
      _owner._cache.invalidate(
        PlaybackSourceKey(
          server: currentServer,
          user: _owner._user,
          item: _target.itemId,
          mediaSource: currentSource.mediaSourceId,
          userAgent: _owner.userAgent,
        ),
      );
    }
    _failed = false;
    _ended = false;
    _retryUsed = false;
    _lastSourceFailure = null;
    _lastSourceUri = null;
    _lastSourceRemote = false;
    _firstFrame = null;
    _clearSeeking();
    _acceptNativeEvents = false;
    _resetSecondarySelection();
    _intent
      ..reset()
      ..start();
    _snapshot = PlaybackSnapshot(
      generation: _snapshot.generation,
      target: _target,
      item: _item,
      phase: PlaybackPhase.preparing,
      position: _reopenPosition ?? _target.startAt ?? Duration.zero,
      duration: _snapshot.duration,
      mediaSourceId: _subtitleSource?.mediaSourceId,
      quality: _quality,
      chapters: List.unmodifiable(_chapters),
      volume: _snapshot.volume,
      muted: _snapshot.muted,
      zoomMode: _zoomMode,
      stats: _stats,
      previousEpisode: _previous,
      nextEpisode: _next,
      fullscreenSupported: _snapshot.fullscreenSupported,
      fullscreen: _fullscreen,
      pictureInPictureSupported: _snapshot.pictureInPictureSupported,
      pictureInPicture: _snapshot.pictureInPicture,
      anime4k: _snapshot.anime4k,
    );
    _changes.add(_snapshot);
    await _start(startPosition: _reopenPosition ?? _target.startAt ?? Duration.zero);
  }
  @override
  Future<String> registerExternalSubtitle(
    String url, {
    required int generation,
    String? title,
    String? language,
    String? codec,
    String? contentKey,
    String? liveTrackId,
    PlaybackTrackSource source = PlaybackTrackSource.online,
  }) => _subtitleOperation(() async {
    void checkRegistration() {
      _checkSubtitleGeneration(generation);
      if (liveTrackId != null && liveTrackId != _liveSubtitleId) {
        throw const EmbyViewFailure('此轮字幕生成已结束。');
      }
    }
    checkRegistration();
    if (_indexedExternalIds[contentKey] case final index?) {
      return '$generation:$index';
    }
    // A saved AI row can become the live overlay on resume. Replace its
    // delivery in the same slot when its enlarged result is registered.
    final replacement = source == PlaybackTrackSource.ai && liveTrackId != null
        ? _retainedSubtitleIndex(liveTrackId) ?? -1
        : -1;
    final existing = replacement >= 0 ? replacement : _externalSubtitles.indexWhere((track) =>
        track.url == url || contentKey != null && track.contentKey == contentKey);
    final subtitle = existing >= 0 && replacement < 0
        ? _externalSubtitles[existing]
        : _SessionSubtitle(url, title, language, codec, contentKey, source);
    try {
      await _loadExternal(subtitle, generation, select: false);
    } catch (_) {
      // Native playback may still be opening, seeking, or reloading when NAS
      // sidecars are discovered. Keep the sidecar in the session track list;
      // first-frame/bringup restoration retries pre-registration and selecting
      // it loads it on demand.
      _reloadExternal = true;
    }
    checkRegistration();
    if (existing >= 0) {
      if (replacement >= 0) {
        final old = _externalSubtitles[existing];
        final indexed = _indexedExternalIds.remove(old.contentKey);
        if (indexed != null && contentKey != null) _indexedExternalIds[contentKey] = indexed;
        _externalSubtitles[existing] = subtitle;
        _emit();
      }
      return _visibleExternalId(existing);
    }
    // Reuse the indexed Emby row as the visible ID if the saved result was
    // never registered separately (its former delivery was server text).
    if (source == PlaybackTrackSource.ai && liveTrackId != null && contentKey != null &&
        _tracks(_manager.currentResolution?.mediaStreams ?? [], 'Subtitle').any((track) =>
          track.id == liveTrackId && track.source == PlaybackTrackSource.embyExternal)) {
      _indexedExternalIds[contentKey] = _trackIndex(liveTrackId);
    }
    final index = _externalSubtitles.length;
    _externalSubtitles.add(subtitle);
    _emit();
    return _visibleExternalId(index);
  });

  @override
  Future<void> reconcileIndexedSubtitle({
    required int generation,
    required String indexedTrackId,
    required String contentKey,
  }) async {
    _checkSubtitleGeneration(generation);
    final index = _trackIndex(indexedTrackId);
    if (!_snapshot.subtitleTracks.any((track) =>
        track.id == indexedTrackId && track.source == PlaybackTrackSource.embyExternal)) {
      throw const EmbyViewFailure('字幕已更新，请重新选择。', retryable: true);
    }
    if (_indexedExternalIds.containsKey(contentKey)) return;
    // Pure source-generation metadata, not an engine operation. This can
    // finish during a restoration RPC; its eventual selection is then
    // published directly under the surviving Emby ID.
    _indexedExternalIds[contentKey] = index;
    if (_externalSubtitles.any((track) => track.contentKey == contentKey)) {
      _emit();
      if (_secondaryId != null && _secondaryId == _snapshot.selectedSubtitleId) {
        await _subtitleOperation(() async {
          _checkSubtitleGeneration(generation);
          if (_secondaryId != null && _secondaryId == _snapshot.selectedSubtitleId) {
            await _clearSecondarySubtitle(generation);
          }
        });
      }
    }
  }

  Future<T> _subtitleOperation<T>(Future<T> Function() action) {
    final pending = _subtitleOperations.then((_) => action());
    _subtitleOperations = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  void _checkSubtitleGeneration(int generation) {
    if (!_current ||
        !_acceptNativeEvents ||
        generation != _snapshot.generation ||
        _subtitleSource?.generation != generation) {
      throw const EmbyViewFailure('字幕所属的影片已变更。', retryable: true);
    }
  }

  Future<void> _loadExternal(_SessionSubtitle subtitle, int generation, {required bool select}) {
    if (select) ++_nativeEnableAttempts;
    return _owner.native.loadExternalSubtitle(
      subtitle.url,
      title: subtitle.title,
      language: subtitle.language,
      codec: subtitle.codec,
      sourceGeneration: generation,
      select: select,
    );
  }

  String _externalId(int index) => '${_snapshot.generation}:external$index';
  String _visibleExternalId(int index) {
    final indexed = _indexedExternalIds[_externalSubtitles[index].contentKey];
    return indexed == null ? _externalId(index) : '${_snapshot.generation}:$indexed';
  }
  Future<void> _restoreExternalSubtitles() {
    _reloadExternal = false;
    final generation = _snapshot.generation, choice = _subtitleChoice;
    return _subtitleOperation(() async {
      bool current() => _current && _acceptNativeEvents &&
          generation == _snapshot.generation && choice == _subtitleChoice;
      if (!current()) return;
      try {
        for (final subtitle in _externalSubtitles.toList()) {
          _checkSubtitleGeneration(generation);
          try {
            await _loadExternal(subtitle, generation, select: false);
          } catch (_) {
            // Keep the URL available for explicit retry even if this sidecar
            // temporarily failed to register; other tracks can still restore.
          }
        }
        _checkSubtitleGeneration(generation);
        if (!current()) return;
        if (_pendingExternal case final index?) {
          await _manager.waitForInitialTrackSelection();
          _checkSubtitleGeneration(generation);
          if (!current()) return;
          await _loadExternal(_externalSubtitles[index], generation, select: true);
          _checkSubtitleGeneration(generation);
          if (!current()) return;
          _selectedExternal = index;
          _pendingExternal = null;
          _emit();
        }
      } catch (_) {
        if (current()) {
          _pendingExternal = null;
          try {
            await _selectNativeSubtitle(null, generation, current, force: true);
            if (current()) {
              _subtitleSelectionNotice = (revision: ++_subtitleChoice,
                  message: '字幕加载失败，已切回 关闭字幕');
              _emit();
            }
          } catch (_) {
            // Teardown or an unavailable renderer cannot confirm the fallback.
          }
        }
      }
    });
  }

  @override
  Future<void> close() => _close ??= () async {
    _intent.stop();
    _clearSeeking();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    if (_binding) {
      if (_fullscreen && _enteredFullscreenInSession) {
        await _owner.native.setFullscreen(false);
      }
      try {
        await _manager.stopAndDrainReports();
        // EmbyView: recheck deletion after the manager releases the file.
        await _owner.phoneLocalPlayback?.afterSessionClosed();
      } finally {
        await _owner.native.restoreDisplayMode();
      }
      try {
        if (_owner.supportsLocalAsr) await audioInput.stop();
      } catch (_) {}
      _owner._restoreManager?.call();
      _owner._restoreManager = null;
    }
    _thumbnails.clear();
    _subtitleSource = null;
    _sources.add(null);
    await _sources.close();
    await _changes.close();
  }();
}

class _SessionSubtitle {
  const _SessionSubtitle(this.url, this.title, this.language, this.codec, this.contentKey, this.source);
  final String url;
  final String? title;
  final String? language;
  final String? codec;
  final String? contentKey;
  final PlaybackTrackSource source;
  NativeSidecar get nativeSidecar => (url: url, title: title, language: language, codec: codec);
}

String? _resolveVideoRange(String? resolutionRange, Map<String, dynamic>? video) {
  String? nonEmpty(Object? v) {
    final s = v?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }

  return nonEmpty(resolutionRange) ??
      nonEmpty(video?['VideoRangeType']) ??
      nonEmpty(video?['VideoRange']);
}

MediaQuality _sourceQuality(StreamResolutionResult result, {int? audioIndex, String? server, String? itemPath}) {
  final video = result.mediaStreams.where((s) => s['Type'] == 'Video').firstOrNull;
  final width = (video?['Width'] as num?)?.toInt();
  final audios = result.mediaStreams.where((s) => s['Type'] == 'Audio');
  final index = audioIndex ?? result.selectedAudioStreamIndex;
  final audio = index == null
      ? audios.where((s) => s['IsDefault'] == true).firstOrNull ?? audios.singleOrNull
      : audios.where((s) => s['Index'] == index).firstOrNull;
  final host = Uri.tryParse(result.streamUrl)?.host ?? '';
  return MediaQuality(
    resolution: width == null
        ? null
        : width >= 3840
        ? '4K'
        : width >= 1920
        ? '1080p'
        : width >= 1280
        ? '720p'
        : null,
    videoRange: _resolveVideoRange(result.videoRangeType, video),
    audioLabel: embyAudioTechnicalLabel(audio),
    origin: const ['115.com', '115cdn.net', '115cdn.com'].any((domain) => host == domain || host.endsWith('.$domain'))
        ? MediaOrigin.direct115
        : server != null &&
              itemPath != null &&
              itemPath.startsWith('/') &&
              !itemPath.toLowerCase().endsWith('.strm') &&
              PlaybackRedirectCache.sameOrigin(Uri.parse(result.streamUrl), Uri.parse(server))
        ? MediaOrigin.nasLocal
        : null,
  );
}
