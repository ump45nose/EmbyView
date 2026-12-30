// dart format width=120
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart' show configureServerDio;
import 'package:server_emby/server_emby.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/utils/bounded_concurrency.dart';

import '../contracts/common.dart';
import '../contracts/media.dart';
import '../contracts/icon_catalog.dart';
import 'backdrop_text_selector.dart';
import 'media_mapper.dart';
import 'title_index.dart';

/// One instance belongs to exactly one authorized server/user session.
/// Its owner disposes it before replacing the authenticated client.
class EmbyMediaData implements EmbyViewData, BrowseCacheInvalidator, AdjacentEpisodeSource, MediaVersionSource, ZoneCacheSource, FavoritePeopleSource, DeletionQueueSource, TitleWallSource {
  EmbyMediaData({
    required EmbyMediaServerClient client,
    String? serverId,
    String? Function()? activeServerId,
    List<ZonePreference> Function()? zonePreferences,
    Transliterate? transliterate,
    DateTime Function()? now,
    SharedPreferences? indexStorage,
    BackdropTextDetector? backdropTextDetector,
    Future<Json> Function(String itemId, String sourceId)? playbackMetadata,
    Duration requestTimeout = const Duration(seconds: 20),
    Duration backdropPrefetchDelay = const Duration(seconds: 2),
  }) : _client = client,
       _serverId = serverId,
       _activeServerId = activeServerId,
       _user = client.userId,
       _initialServer = client.baseUrl,
       _lastBaseUrl = client.baseUrl,
       _token = client.accessToken,
       _zonePreferences = zonePreferences ?? (() => const []),
       _transliterate = transliterate ?? SharedPinyin.transliterate,
       _now = now ?? DateTime.now,
       _providedStorage = indexStorage,
       _playbackMetadata = playbackMetadata,
       _requestTimeout = requestTimeout,
       _backdropPrefetchDelay = backdropPrefetchDelay {
    _check();
    _backdrops = BackdropTextSelector(
      storage: () => _storage,
      cacheKey: _backdropTextCacheKey,
      detector: backdropTextDetector,
    );
    _mapper = MediaMapper(
      serverUrl: () => _client.baseUrl,
      serverId: _serverId,
      user: _user!,
      token: _token!,
      orderBackdrops: _backdrops.order,
    );
    _persistedZones = _readPersistedZonesSync();
  }

  final EmbyMediaServerClient _client;
  final String? _serverId;
  final String? Function()? _activeServerId;
  final String? _user;
  final String _initialServer;
  String _lastBaseUrl;
  final String? _token;
  final List<ZonePreference> Function() _zonePreferences;
  final Transliterate _transliterate;
  final DateTime Function() _now;
  final SharedPreferences? _providedStorage;
  final Future<Json> Function(String itemId, String sourceId)? _playbackMetadata;
  final _episodeRuntimeLoads = <(String, String), Future<int?>>{};
  final Duration _requestTimeout;
  final Duration _backdropPrefetchDelay;
  static const _requestTimeoutReason = 'embyview_request_timeout';
  Future<SharedPreferences>? _storageLoad;
  Future<SharedPreferences> get _storage =>
      _storageLoad ??= _providedStorage == null ? SharedPreferences.getInstance() : Future.value(_providedStorage);
  Future<void>? _restoreLoad;
  String get _cacheIdentity => _serverId ?? _initialServer;
  String get _cacheKey => "embyview.index.v1.${base64Url.encode(utf8.encode(jsonEncode([_cacheIdentity, _user])))}";
  String get _backdropTextCacheKey =>
      "embyview.backdrop_text.v1.${base64Url.encode(utf8.encode(jsonEncode([_cacheIdentity, _user])))}";
  String get _versionChoiceCacheKey =>
      "embyview.version_picks.v1.${base64Url.encode(utf8.encode(jsonEncode([_cacheIdentity, _user])))}";
  String get _zonesStorageKey =>
      "embyview.zones.v1.${base64Url.encode(utf8.encode(jsonEncode([_cacheIdentity, _user])))}";
  List<ZoneTile>? _persistedZones;
  final CancelToken _cancel = CancelToken();
  final Set<CancelToken> _activeRequestCancels = {};
  Timer? _deferredPrefetchTimer;
  final List<List<BackdropCandidate>> _deferredBackdropQueue = [];
  late final BackdropTextSelector _backdrops;
  late final MediaMapper _mapper;
  bool _disposed = false;
  int _revision = 0;
  final _adjacentCache = <String, Future<AdjacentEpisodes>>{};
  final _episodeSeries = <String, String>{};
  final _zonesCache = <String, Future<List<ZoneTile>>>{};
  final _zoneCache = <String, Future<ZoneData>>{};
  final _facetCache = <Object, Future<WallFacets>>{};
  final _zoneRailCache = <String, ZoneRailInfo>{};
  final _zoneRailInFlight = <String, Future<ZoneRailInfo>>{};
  final _wallCache = <Object, Future<WallListing>>{};
  final _homeInFlight = <(int, ShelfSort), Future<HomeData>>{};
  final _titleWalls = <Object, _Wall>{};
  final _requestWaiters = Queue<Completer<void>>();
  int _activeRequests = 0;

  @override
  void invalidateBrowseCache() => _invalidateBrowse();

  void _invalidateBrowse() {
    _revision++;
    _adjacentCache.clear();
    _episodeRuntimeLoads.clear();
    _episodeSeries.clear();
    _zonesCache.clear();
    _zoneCache.clear();
    _facetCache.clear();
    _zoneRailCache.clear();
    _zoneRailInFlight.clear();
    _wallCache.clear();
    _homeInFlight.clear();
    _titleWalls.clear();
  }

  Object _queryKey(WallQuery q, {bool includeSort = true}) => (
    switch (q.scope) {
      ZoneWallScope(:final zoneId) => ('zone', zoneId),
      FeatureWallScope(:final feature) => ('feature', feature),
      GenreWallScope(:final genreId) => ('genre', genreId),
      StudioWallScope(:final studioId) => ('studio', studioId),
      FavoritesWallScope() => ('favorites', ''),
    },
    includeSort ? q.sort : null,
    includeSort && q.sort.supportsOrder ? q.effectiveSortOrder : null,
    q.watched,
    q.genreId,
    q.years?.from,
    q.years?.to,
    q.technology,
  );

  // Futures coalesce concurrent loads too. A failed or invalidated load cannot
  // populate the cache for a newer revision.
  Future<T> _cached<K, T>(Map<K, Future<T>> cache, K key, Future<T> Function() load) async {
    _check();
    await _preferences();
    _check();
    _refreshIndexInBackground();
    final revision = _revision;
    final cached = cache[key];
    final future = cached ?? load();
    if (cached == null) {
      if (cache.length >= 64) cache.remove(cache.keys.first);
      cache[key] = future;
    }
    try {
      final result = await future;
      _check();
      if (revision != _revision) {
        return await _cached(cache, key, load);
      }
      return result;
    } catch (_) {
      if (identical(cache[key], future)) cache.remove(key);
      rethrow;
    }
  }

  // Bound actual HTTP requests, including nested facet and shelf loads.
  Future<T> _boundedRequest<T>(Future<T> Function() request) async {
    if (_activeRequests < 4) {
      _activeRequests++;
    } else {
      final waiter = Completer<void>();
      _requestWaiters.add(waiter);
      await waiter.future;
    }
    try {
      _check();
      return await request();
    } finally {
      if (_requestWaiters.isNotEmpty) {
        _requestWaiters.removeFirst().complete();
      } else {
        _activeRequests--;
      }
    }
  }

  String? _preferenceKey;
  Future<List<Json>>? _viewLoad;
  List<Json> _visibleViews = const [];
  Future<List<_IndexItem>>? _indexLoad;
  List<_IndexItem>? _index;
  DateTime? _indexedAt;
  DateTime? _lastRefreshAttempt;
  int _userDataRevision = 0;
  static const _indexRefreshInterval = Duration(minutes: 5);

  void _refreshIndexInBackground() {
    if (_homeInFlight.isNotEmpty) return;
    if (_index == null || _indexedAt == null || _indexLoad != null) return;
    final last = _lastRefreshAttempt ?? _indexedAt!;
    if (_now().toUtc().difference(last) < _indexRefreshInterval) return;
    _lastRefreshAttempt = _now().toUtc();
    unawaited(_catalog(refresh: true).then<void>((_) {}, onError: (Object _) {
      // Browsing can keep using the index; failed sync is retried after the
      // interval, while authorization failures still invalidate via _get.
    }));
  }
  final List<String> _recent = [];
  final Map<String, List<Json>> _collectionArt = {};
  final Map<String, ArtworkRef?> _collectionArtwork = {};
  final Map<String, ({String id, String name, ArtworkRef? artwork})> _movieToCollection = {};
  bool _collectionIndexReady = false;
  bool _boxsetMembershipLoaded = false;
  Future<void>? _boxsetMembershipLoad;
  Map<String, String>? _versionPicks;
  VersionTasteProfile? _lastVersionTaste;
  Future<void>? _versionPicksLoad;
  final Set<String> _forbiddenScopes = {};

  static const _fields =
      'OriginalTitle,SortName,PrimaryImageAspectRatio,Overview,Genres,GenreItems,People,Studios,Taglines,RunTimeTicks,ProductionYear,CommunityRating,UserData,MediaStreams,MediaSources,ChildCount,RecursiveItemCount,DateCreated,DateLastSaved,ParentId,SeriesId,SeasonId,IndexNumber,BackdropImageTags,ParentBackdropItemId,ParentBackdropImageTags,ParentLogoItemId,ParentLogoImageTag,Path,CanDelete';
  static const _cardFields =
      'OriginalTitle,SortName,PrimaryImageAspectRatio,Overview,Genres,GenreItems,RunTimeTicks,ProductionYear,CommunityRating,UserData,MediaStreams,MediaSources,ChildCount,RecursiveItemCount,DateCreated,DateLastSaved,ParentId,SeriesId,SeasonId,IndexNumber,BackdropImageTags,ParentBackdropItemId,ParentBackdropImageTags,ParentLogoItemId,ParentLogoImageTag,Path,CanDelete';
  static const _featureFields = 'PrimaryImageAspectRatio,RunTimeTicks,CommunityRating,UserData,Path,CanDelete';
  static const _hdrVideoTypes = ['Hdr10', 'Hdr10Plus', 'HyperLogGamma', 'DolbyVision'];
  static const _indexFields =
      'OriginalTitle,SortName,ProductionYear,GenreItems,Genres,People,UserData,DateLastSaved,PrimaryImageAspectRatio,RunTimeTicks,CommunityRating,ParentId,SeriesId,Collections';

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _deferredPrefetchTimer?.cancel();
    _deferredPrefetchTimer = null;
    _deferredBackdropQueue.clear();
    _cancel.cancel('Browse session ended');
    for (final token in [..._activeRequestCancels]) {
      if (!token.isCancelled) token.cancel('Browse session ended');
    }
    _activeRequestCancels.clear();
    _backdrops.dispose();
    _index = null;
    _visibleViews = const [];
    _recent.clear();
    _collectionArt.clear();
    _collectionArtwork.clear();
    _movieToCollection.clear();
    _boxsetMembershipLoaded = false;
    _boxsetMembershipLoad = null;
    _versionPicks = null;
    _lastVersionTaste = null;
    _versionPicksLoad = null;
    _invalidateBrowse();
  }

  bool get _sessionMatches =>
      !_disposed &&
      _user != null &&
      _token != null &&
      _client.userId == _user &&
      _client.accessToken == _token &&
      (_serverId == null || _activeServerId == null || _activeServerId() == _serverId);

  void _syncBaseUrlIfChanged() {
    final current = _client.baseUrl;
    if (current == _lastBaseUrl) return;
    _lastBaseUrl = current;
    _deferredPrefetchTimer?.cancel();
    _deferredPrefetchTimer = null;
    _deferredBackdropQueue.clear();
    _invalidateBrowse();
    _viewLoad = null;
    _collectionArt.clear();
    _collectionArtwork.clear();
    _movieToCollection.clear();
    _collectionIndexReady = false;
    _boxsetMembershipLoaded = false;
    _boxsetMembershipLoad = null;
  }

  void _check() {
    if (!_sessionMatches) {
      dispose();
      throw const EmbyViewFailure('用户会话已改变，请重新打开页面', code: 'session_changed');
    }
    _syncBaseUrlIfChanged();
  }

  Future<dynamic> _get(String resource, {String? id, Json params = const {}}) async {
    _check();
    try {
      final result = await _boundedRequest(() async {
        final requestCancel = CancelToken();
        _activeRequestCancels.add(requestCancel);
        final timer = _requestTimeout > Duration.zero
            ? Timer(_requestTimeout, () {
                if (!requestCancel.isCancelled) {
                  requestCancel.cancel(_requestTimeoutReason);
                }
              })
            : null;
        try {
          return await _client.itemsApi.browse(
            resource,
            itemId: id,
            parameters: params,
            cancelToken: requestCancel,
          );
        } finally {
          timer?.cancel();
          _activeRequestCancels.remove(requestCancel);
        }
      });
      _check();
      if (resource == 'item' && id != null) _forbiddenScopes.remove(id);
      if (resource == 'items' && params['ParentId'] != null) _forbiddenScopes.remove(params['ParentId'].toString());
      return result;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await (await _storage).remove(_cacheKey);
        await _backdrops.clearPersistedCache();
        dispose();
        throw const EmbyViewFailure('登录已失效或没有访问权限', code: 'unauthorized');
      }
      _check();
      if (e.response?.statusCode == 403) {
        _invalidateBrowse();
        final scope = const ['item', 'seasons', 'episodes'].contains(resource)
            ? id
            : resource == 'items'
            ? params['ParentId']?.toString()
            : null;
        if (scope != null) {
          _forbiddenScopes.add(scope);
          _index = _index?.where((item) => !_isForbidden(item)).toList();
          _collectionArt.clear();
          _collectionArtwork.clear();
          _collectionIndexReady = false;
          await (await _storage).remove(_cacheKey);
        }
        throw const EmbyViewFailure('没有访问此资源的权限', code: 'forbidden');
      }
      final timedOut = e.type == DioExceptionType.cancel && e.error == _requestTimeoutReason;
      final network =
          timedOut ||
          e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout;
      throw EmbyViewFailure(
        network ? '无法连接媒体服务器，请重试' : '媒体服务器未能完成请求',
        retryable: network || (e.response?.statusCode ?? 0) >= 500,
        code: network ? 'network' : 'server',
      );
    }
  }

  Future<void> _mutate(Future<void> Function() action) async {
    _check();
    try {
      await action();
      _check();
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await (await _storage).remove(_cacheKey);
        await _backdrops.clearPersistedCache();
        dispose();
        throw const EmbyViewFailure('登录已失效或没有访问权限', code: 'unauthorized');
      }
      _check();
      if (e.response?.statusCode == 403) {
        _invalidateBrowse();
        throw const EmbyViewFailure('没有访问此资源的权限', code: 'forbidden');
      }
      final network =
          e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout;
      throw EmbyViewFailure(
        network ? '无法连接媒体服务器，请重试' : '媒体服务器未能完成请求',
        retryable: network || (e.response?.statusCode ?? 0) >= 500,
        code: network ? 'network' : 'server',
      );
    }
  }

  Future<void> _syncUserData(String itemId, {bool? favorite, bool? played}) async {
    _userDataRevision++;
    _invalidateBrowse();
    final index = _index;
    if (index == null) return;
    var updated = false;
    for (final item in index) {
      final matchesItem = item.id == itemId;
      final matchesChild = played != null && item.raw['SeriesId']?.toString() == itemId;
      if (!matchesItem && !matchesChild) continue;
      final userData = Map<String, dynamic>.from(item.raw['UserData'] as Map? ?? const {});
      if (matchesItem && favorite != null) userData['IsFavorite'] = favorite;
      if (played != null) {
        userData['Played'] = played;
        if (played) userData['PlaybackPositionTicks'] = 0;
      }
      item.raw['UserData'] = userData;
      updated = true;
    }
    if (updated && _indexedAt != null) {
      await _saveIndex();
    }
  }

  @override
  Future<void> setFavorite(String itemId, bool favorite) async {
    await _mutate(
      () => favorite ? _client.userLibraryApi.markFavorite(itemId) : _client.userLibraryApi.unmarkFavorite(itemId),
    );
    await _syncUserData(itemId, favorite: favorite);
  }

  @override
  Future<void> setPlayed(String itemId, bool played) async {
    await _mutate(
      () => played ? _client.userLibraryApi.markPlayed(itemId) : _client.userLibraryApi.unmarkPlayed(itemId),
    );
    await _syncUserData(itemId, played: played);
  }

  @override
  Future<DeletionQueue> deletionQueue() async {
    final playlist = await _deletionPlaylist();
    return _deletionQueue(playlist == null ? const [] : await _deletionEntries(playlist));
  }

  @override
  Future<DeletionQueue> setQueuedForDeletion(String itemId, bool queued) async {
    var playlist = await _deletionPlaylist();
    final entries = playlist == null ? const <Json>[] : await _deletionEntries(playlist);
    if (queued) {
      if (playlist == null) {
        await _mutate(() async {
          final created = await _client.itemsApi.createPlaylist(
            name: DeletionQueueSource.playlistName,
            itemIds: [itemId],
          );
          playlist = created['Id']?.toString();
        });
      } else if (!entries.any((e) => e['Id'].toString() == itemId)) {
        // Emby expands a series into its episodes.
        await _mutate(() => _client.itemsApi.addToPlaylist(playlist!, [itemId]));
      }
    } else {
      final ids = [
        for (final e in entries)
          if (e['Id'].toString() == itemId || e['SeriesId']?.toString() == itemId) e['PlaylistItemId'].toString(),
      ];
      for (var i = 0; i < ids.length; i += 100) {
        await _mutate(() => _client.itemsApi.removeFromPlaylist(playlist!, ids.skip(i).take(100).toList()));
      }
    }
    return _deletionQueue(playlist == null ? const [] : await _deletionEntries(playlist!));
  }

  Future<String?> _deletionPlaylist() async {
    final rows = await _all({'IncludeItemTypes': 'Playlist', 'Recursive': true, 'Fields': ''});
    return rows.where((e) => e['Name'] == DeletionQueueSource.playlistName).firstOrNull?['Id']?.toString();
  }

  Future<List<Json>> _deletionEntries(String playlistId) async {
    late Json page;
    await _mutate(() async => page = await _client.itemsApi.getPlaylistItems(playlistId, fields: 'SeriesId'));
    return itemRecords(page);
  }

  Future<DeletionQueue> _deletionQueue(List<Json> entries) async {
    final episodes = <String, Set<String>>{};
    for (final e in entries) {
      if (e['SeriesId'] != null) (episodes[e['SeriesId'].toString()] ??= {}).add(e['Id'].toString());
    }
    final series = await Future.wait([
      for (final MapEntry(key: id, value: queued) in episodes.entries)
        _count({'ParentId': id, 'Recursive': true, 'IncludeItemTypes': 'Episode', 'IsMissing': false})
            .then((total) => total > 0 && queued.length >= total ? id : null),
    ]);
    return (itemIds: {for (final e in entries) e['Id'].toString()}, seriesIds: {...series.nonNulls});
  }

  Future<List<Json>> _views() => _viewLoad ??= _get('views')
      .then(itemRecords)
      .then(
        (rows) => _visibleViews = rows
            .where((e) => const ['movies', 'tvshows', 'boxsets', 'mixed', null, ''].contains(e['CollectionType']))
            .toList(),
      )
      .catchError((Object e) {
        _viewLoad = null;
        throw e;
      });

  String? _homeCategory(Json view) {
    final name = (view['Name'] as String? ?? '').toLowerCase();
    if (name.contains('纪录') || name.contains('紀錄') || name.contains('document')) return 'documentaries';
    if (name.contains('番') ||
        name.contains('动画') ||
        name.contains('動畫') ||
        name.contains('动漫') ||
        name.contains('動漫') ||
        name.contains('anime')) {
      return 'anime';
    }
    return const {'tvshows': 'series', 'boxsets': 'collections', 'movies': 'recentMovies'}[view['CollectionType']];
  }

  String _defaultZoneIconKey(Json view) {
    final name = (view['Name'] as String? ?? '').toLowerCase();
    return switch (_homeCategory(view)) {
      'anime' => 'nav_anime',
      'documentaries' => 'nav_doc',
      'series' => 'nav_tv',
      'collections' => 'nav_box',
      'recentMovies' => 'nav_movie',
      _ when name.contains('合集') || name.contains('系列') || name.contains('collection') => 'nav_box',
      _ when name.contains('电影') || name.contains('電影') || name.contains('movie') || name.contains('film') => 'nav_movie',
      _ when name.contains('剧') || name.contains('劇') || name.contains('series') || name.contains('tv') => 'nav_tv',
      _ => 'film',
    };
  }

  static bool isAnimeGenres(Iterable<String> genres) {
    for (final g in genres) {
      final low = g.toLowerCase();
      if (low.contains('anim') ||
          g.contains('动画') ||
          g.contains('動畫') ||
          g.contains('动漫') ||
          g.contains('動漫') ||
          g.contains('番剧') ||
          g.contains('番劇')) {
        return true;
      }
    }
    return false;
  }

  /// Determines whether an item (or its parent series for an episode) is anime.
  /// Checks known library ownership first, then inspects item / parent series
  /// Genres directly from the server without relying on prior browsing cache.
  Future<bool> isAnimeItem(String itemId, {String? seriesId}) async {
    _check();
    if (itemId.isEmpty) return false;
    final libId =
        _library(itemId) ??
        (seriesId != null && seriesId.isNotEmpty ? _library(seriesId) : null);
    if (libId != null) {
      final view = _visibleViews
          .where((v) => v['Id'].toString() == libId)
          .firstOrNull;
      if (view != null && _homeCategory(view) == 'anime') return true;
    }
    final targetId = (seriesId != null && seriesId.isNotEmpty)
        ? seriesId
        : itemId;
    final raw = await _item(targetId);
    _check();
    final genres =
        (raw['Genres'] as List?)?.whereType<String>() ?? const <String>[];
    if (isAnimeGenres(genres)) return true;
    final parentSeriesId = raw['SeriesId']?.toString();
    if (parentSeriesId != null &&
        parentSeriesId.isNotEmpty &&
        parentSeriesId != targetId) {
      final seriesLib = _library(parentSeriesId);
      if (seriesLib != null) {
        final view = _visibleViews
            .where((v) => v['Id'].toString() == seriesLib)
            .firstOrNull;
        if (view != null && _homeCategory(view) == 'anime') return true;
      }
      final seriesRaw = await _item(parentSeriesId);
      _check();
      final seriesGenres =
          (seriesRaw['Genres'] as List?)?.whereType<String>() ??
          const <String>[];
      if (isAnimeGenres(seriesGenres)) return true;
    }
    return false;
  }

  /// Playback uses only a visible library identity already known to browsing.
  /// Unknown ownership stays unknown; item type, genre and language are not evidence.
  bool? isAnimePlaybackItem(Map<String, dynamic> item) {
    if (!_sessionMatches) {
      return null;
    }
    final library =
        item['LibraryId']?.toString() ??
        _library(item['Id']?.toString() ?? '') ??
        _library(item['SeriesId']?.toString() ?? '');
    final view = _visibleViews.where((v) => v['Id'].toString() == library).firstOrNull;
    final category = view == null ? null : _homeCategory(view);
    return category == null ? null : category == 'anime';
  }

  String _types(Json view) => switch (view['CollectionType']) {
    'movies' => 'Movie',
    'tvshows' => 'Series',
    'boxsets' => 'BoxSet',
    _ => 'Movie,Series,BoxSet',
  };

  ZoneKind _zoneKindForView(Json? view) {
    if (view == null) return ZoneKind.other;
    return switch (_homeCategory(view)) {
      'recentMovies' => ZoneKind.movies,
      'series' => ZoneKind.series,
      'anime' => ZoneKind.anime,
      'documentaries' => ZoneKind.documentaries,
      'collections' => ZoneKind.collections,
      _ => ZoneKind.other,
    };
  }

  ZoneKind _zoneKindForPreference(ZonePreference pref, List<Json> views) {
    final rule = pref.rule;
    if (rule is! LibraryZoneRule) return ZoneKind.other;
    final view = views.where((v) => v['Id'].toString() == rule.libraryId).firstOrNull;
    return _zoneKindForView(view);
  }

  List<ZoneTile>? _readPersistedZonesSync() {
    final storage = _providedStorage;
    if (storage == null) return null;
    final raw = storage.getString(_zonesStorageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final out = <ZoneTile>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final id = entry['id']?.toString();
        final name = entry['name']?.toString();
        final iconKey = entry['iconKey']?.toString();
        final colorSlot = entry['colorSlot'];
        if (id == null || id.isEmpty || name == null || iconKey == null || colorSlot is! int) {
          continue;
        }
        final kindName = entry['kind']?.toString();
        final kind = ZoneKind.values.where((k) => k.name == kindName).firstOrNull ?? ZoneKind.other;
        out.add(
          ZoneTile(
            id: id,
            name: name,
            iconKey: iconKey,
            colorSlot: colorSlot,
            kind: kind,
            total: entry['total'] is int ? entry['total'] as int : 0,
            unit: entry['unit']?.toString() ?? '部',
            episodeTotal: entry['episodeTotal'] is int ? entry['episodeTotal'] as int : null,
            supportsTechnologyFilters: entry['supportsTechnologyFilters'] is bool
                ? entry['supportsTechnologyFilters'] as bool
                : true,
          ),
        );
      }
      return out.isEmpty ? null : List<ZoneTile>.unmodifiable(out);
    } catch (_) {
      return null;
    }
  }

  void _persistZones(List<ZoneTile> tiles) {
    final stripped = List<ZoneTile>.unmodifiable([
      for (final z in tiles)
        ZoneTile(
          id: z.id,
          name: z.name,
          iconKey: z.iconKey,
          colorSlot: z.colorSlot,
          kind: z.kind,
          total: z.total,
          unit: z.unit,
          episodeTotal: z.episodeTotal,
          supportsTechnologyFilters: z.supportsTechnologyFilters,
        ),
    ]);
    _persistedZones = stripped.isEmpty ? null : stripped;
    final encoded = jsonEncode([
      for (final z in stripped)
        {
          'id': z.id,
          'name': z.name,
          'iconKey': z.iconKey,
          'colorSlot': z.colorSlot,
          'kind': z.kind.name,
          'total': z.total,
          'unit': z.unit,
          if (z.episodeTotal != null) 'episodeTotal': z.episodeTotal,
          'supportsTechnologyFilters': z.supportsTechnologyFilters,
        },
    ]);
    final key = _zonesStorageKey;
    final syncStorage = _providedStorage;
    if (syncStorage != null) {
      unawaited(syncStorage.setString(key, encoded).then<void>((_) {}, onError: (Object _) {}));
    } else {
      unawaited(
        _storage.then((s) => s.setString(key, encoded)).then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  @override
  List<ZoneTile>? cachedZones() {
    if (!_sessionMatches) return null;
    final persisted = _persistedZones;
    if (persisted == null || persisted.isEmpty) return null;
    final configured = _zonePreferences();
    if (configured.isEmpty) return persisted;
    final byId = {for (final z in persisted) z.id: z};
    final views = _visibleViews.isNotEmpty
        ? _visibleViews
        : <Json>[
            for (final z in persisted)
              {
                'Id': z.id,
                'Name': z.name,
                'CollectionType': switch (z.kind) {
                  ZoneKind.movies => 'movies',
                  ZoneKind.series || ZoneKind.anime || ZoneKind.documentaries => 'tvshows',
                  ZoneKind.collections => 'boxsets',
                  ZoneKind.other => 'mixed',
                },
              },
          ];
    final resolved = _displayZoneIcons(configured, views);
    final projected = <ZoneTile>[
      for (final p in resolved)
        () {
          final prev = byId[p.id];
          return ZoneTile(
            id: p.id,
            name: p.name,
            iconKey: p.iconKey,
            colorSlot: p.colorSlot,
            kind: p.rule is LibraryZoneRule ? (prev?.kind ?? ZoneKind.other) : ZoneKind.other,
            total: prev?.total ?? 0,
            unit: prev?.unit ?? (p.rule is TechnologyZoneRule ? '部 / 集' : '部'),
            episodeTotal: prev?.episodeTotal,
            supportsTechnologyFilters: prev?.supportsTechnologyFilters ?? true,
          );
        }(),
    ];
    if (!zoneTileListNavEquals(persisted, projected)) {
      _persistZones(projected);
    }
    return List<ZoneTile>.unmodifiable(projected);
  }

  Future<List<ZonePreference>> defaultZonePreferences() async {
    _check();
    final views = await _views();
    _check();
    return _displayZoneIcons([
      for (final (i, view) in views.indexed)
        ZonePreference(
          id: view['Id'].toString(),
          name: view['Name'] as String? ?? '',
          iconKey: 'film',
          colorSlot: i % 6,
          rule: ZoneRule.library(view['Id'].toString()),
          custom: false,
        ),
    ], views);
  }

  static bool _isLegacyDefaultZoneIcon(ZonePreference p) {
    final key = p.iconKey.trim();
    if (key.isEmpty || key == 'film') return true;
    // Legacy builds defaulted tvshows library zones to 'series'; the zone
    // editor only writes canonical keys (e.g. 'nav_tv'), never 'series'.
    if (key == 'series' && p.rule is LibraryZoneRule) return true;
    return false;
  }

  static String _canonicalZoneIconKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty || trimmed == 'film') return 'film';
    return EvIcons.byKey(trimmed).key;
  }

  List<ZonePreference> _displayZoneIcons(List<ZonePreference> preferences, List<Json> views) {
    // Map legacy aliases to canonical keys before deduplicating, and reserve
    // explicit user choices (never legacy defaults) regardless of zone order.
    final used = <String>{
      for (final p in preferences)
        if (!_isLegacyDefaultZoneIcon(p))
          _canonicalZoneIconKey(p.iconKey),
    }..remove('film');
    return [
      for (final p in preferences)
        if (!_isLegacyDefaultZoneIcon(p))
          () {
            final canonical = _canonicalZoneIconKey(p.iconKey);
            return canonical == p.iconKey
                ? p
                : ZonePreference(
                    id: p.id,
                    name: p.name,
                    iconKey: canonical,
                    colorSlot: p.colorSlot,
                    rule: p.rule,
                    custom: p.custom,
                  );
          }()
        else
          _inferredIcon(p, views, used),
    ];
  }

  ZonePreference _inferredIcon(ZonePreference p, List<Json> views, Set<String> used) {
    final view = p.rule is LibraryZoneRule
        ? views.where((v) => v['Id'].toString() == (p.rule as LibraryZoneRule).libraryId).firstOrNull
        : null;
    final inferred = _defaultZoneIconKey(view ?? {'Name': p.name});
    // When a zone's category icon is already occupied, fall back to 'film'
    // rather than stealing another category's icon.
    final icon = (inferred == 'film' || used.contains(inferred)) ? 'film' : inferred;
    if (icon != 'film') used.add(icon);
    return ZonePreference(id: p.id, name: p.name, iconKey: icon, colorSlot: p.colorSlot, rule: p.rule, custom: p.custom);
  }

  Future<List<ZonePreference>> _preferences() async {
    _check();
    final views = await _views();
    _check();
    final configured = _zonePreferences();
    final preferences = configured.isEmpty
        ? await defaultZonePreferences()
        : _displayZoneIcons(configured
              .where(
                (p) => p.rule is! LibraryZoneRule || views.any((v) => v['Id'] == (p.rule as LibraryZoneRule).libraryId),
              )
              .toList(), views);
    final key = jsonEncode([
      for (final p in preferences) [p.id, p.name, p.iconKey, p.colorSlot, p.custom, _ruleKey(p.rule)],
    ]);
    if (_preferenceKey != null && _preferenceKey != key) _invalidateBrowse();
    _preferenceKey = key;
    return preferences;
  }

  String _ruleKey(ZoneRule rule) => switch (rule) {
    LibraryZoneRule(:final libraryId) => 'library:$libraryId',
    GenreZoneRule(:final genreId) => 'genre:$genreId',
    TechnologyZoneRule(:final technology) => 'tech:${technology.name}',
  };

  Future<ZonePreference> _preference(String id) async {
    final matches = (await _preferences()).where((p) => p.id == id);
    if (matches.isEmpty) {
      throw const EmbyViewFailure('这个分区已不存在', code: 'zone_missing');
    }
    return matches.first;
  }

  WallQuery _query(WallScope scope, {WallSort sort = WallSort.title, WallSortOrder? sortOrder, String? genre}) => (
    scope: scope,
    sort: sort,
    sortOrder: sortOrder,
    watched: WatchFilter.all,
    genreId: genre,
    years: null,
    technology: null,
  );

  void _tech(Json params, TechFilter technology) {
    switch (technology) {
      case TechFilter.uhd4k:
        params['Is4K'] = true;
      case TechFilter.dolbyVision:
      case TechFilter.hdr:
        final values = technology == TechFilter.dolbyVision ? const ['DolbyVision'] : _hdrVideoTypes;
        final current = params['ExtendedVideoTypes']?.toString().split(',');
        params['ExtendedVideoTypes'] = (current == null ? values : values.where(current.contains)).join(',');
      case TechFilter.surround51:
        params['AudioLayouts'] = '5.1';
    }
  }

  Future<Json> _params(WallQuery query) async {
    final params = <String, dynamic>{
      'Recursive': true,
      'IncludeItemTypes': 'Movie,Series,BoxSet',
      'EnableUserData': true,
      'EnableImageTypes': 'Primary,Backdrop,Logo,Thumb',
      'Fields': _cardFields,
    };
    switch (query.scope) {
      case ZoneWallScope(:final zoneId):
        final preference = await _preference(zoneId);
        switch (preference.rule) {
          case LibraryZoneRule(:final libraryId):
            final view = (await _views()).firstWhere((e) => e['Id'] == libraryId);
            params['ParentId'] = libraryId;
            params['IncludeItemTypes'] = _types(view);
          case GenreZoneRule(:final genreId):
            params['GenreIds'] = genreId;
          case TechnologyZoneRule(:final technology):
            params['IncludeItemTypes'] = 'Movie,Episode';
            _tech(params, technology);
        }
      case FeatureWallScope(:final feature):
        params['IncludeItemTypes'] = 'Movie';
        switch (feature) {
          case HomeFeature.topUnwatched:
            params['MinCommunityRating'] = 8;
            params['IsPlayed'] = false;
          case HomeFeature.uhdDolbyVision:
            params['Is4K'] = true;
            _tech(params, TechFilter.dolbyVision);
          case HomeFeature.shortHighRated:
            params['MinCommunityRating'] = 7;
            params['IsPlayed'] = false;
          case HomeFeature.foreignOriginal:
            params['MinCommunityRating'] = 7;
          case HomeFeature.dolbyAtmos:
            params['MinCommunityRating'] = 7.5;
          case HomeFeature.longSavedUnwatched:
            params['IsPlayed'] = false;
            params['SortBy'] = 'DateCreated';
            params['SortOrder'] = 'Ascending';
        }
      case GenreWallScope(:final genreId):
        params['GenreIds'] = genreId;
      case StudioWallScope(:final studioId):
        params['StudioIds'] = studioId;
      case FavoritesWallScope():
        // /Users/{bound user}/Items already enforces that user's visible
        // libraries. No ParentId: favorites span all of them recursively.
        params['IsFavorite'] = true;
    }
    if (query.technology != null) {
      if (params['IncludeItemTypes'] == 'Series' || params['IncludeItemTypes'] == 'BoxSet') {
        throw const EmbyViewFailure('这个分区不能按画质或音轨筛选', code: 'unsupported_filter');
      }
      if (params['IncludeItemTypes'] == 'Movie,Series,BoxSet' && query.scope is! FavoritesWallScope) {
        params['IncludeItemTypes'] = 'Movie,Episode';
      }
      _tech(params, query.technology!);
    }
    switch (query.watched) {
      case WatchFilter.all:
        break;
      case WatchFilter.unplayed:
        params['IsPlayed'] = false;
      case WatchFilter.played:
        params['IsPlayed'] = true;
      case WatchFilter.favorite:
        params['IsFavorite'] = true;
    }
    if (query.genreId != null) {
      if (params['GenreIds'] != null && !query.genreId!.split(',').every(params['GenreIds'].toString().split(',').contains)) {
        // A filter may narrow a locked OR scope, but never widen it.
        throw const EmbyViewFailure('此分区只支持已选类型', code: 'unsupported_filter');
      }
      params['GenreIds'] = query.genreId;
    }
    if (query.years != null) {
      final years =
          (await _all({
                ...params,
                'Fields': 'ProductionYear',
                'SortBy': 'ProductionYear,SortName',
                'SortOrder': 'Ascending,Ascending',
              }))
              .map((e) => integer(e['ProductionYear']))
              .whereType<int>()
              .toSet()
              .where(
                (y) =>
                    (query.years!.from == null || y >= query.years!.from!) &&
                    (query.years!.to == null || y <= query.years!.to!),
              )
              .toList()
            ..sort();
      // Empty Years is ignored by Emby. An impossible year is an empty set.
      params['Years'] = years.isEmpty ? '0' : years.join(',');
    }
    final primaryOrder = query.effectiveSortOrder == WallSortOrder.ascending ? 'Ascending' : 'Descending';
    final sort = switch (query.sort) {
      WallSort.title => ('SortName', primaryOrder),
      WallSort.added => ('DateCreated,SortName', '$primaryOrder,Ascending'),
      WallSort.year => ('ProductionYear,SortName', '$primaryOrder,Ascending'),
      WallSort.score => ('CommunityRating,SortName', '$primaryOrder,Ascending'),
      WallSort.random => ('Random', 'Ascending'),
    };
    params['SortBy'] = sort.$1;
    params['SortOrder'] = sort.$2;
    return params;
  }

  Future<List<Json>> _all(Json params, {String resource = 'items', String? id}) async {
    final result = <Json>[];
    var offset = 0;
    while (true) {
      final response = await _get(
        resource,
        id: id,
        params: {...params, 'StartIndex': offset, 'Limit': 500, 'EnableTotalRecordCount': true},
      );
      final page = itemRecords(response);
      result.addAll(page);
      offset += page.length;
      final total = response is Map ? integer(response['TotalRecordCount']) : null;
      if (page.isEmpty || (total != null ? offset >= total : page.length < 500)) {
        break;
      }
    }
    return result;
  }

  Future<int> _count(Json params) async {
    final result = await _get(
      'items',
      params: {...params, 'StartIndex': 0, 'Limit': 0, 'EnableTotalRecordCount': true, 'Fields': ''},
    );
    return integer((result as Map)['TotalRecordCount']) ?? itemRecords(result).length;
  }

  Future<void> _restoreIndex() => _restoreLoad ??= _readIndex();

  Future<void> _readIndex() async {
    final prefs = await _storage;
    _check();
    final saved = prefs.getString(_cacheKey);
    final savedTerms = prefs.getStringList('$_cacheKey.terms') ?? [];
    _recent.addAll(savedTerms.where((term) => !term.contains("'")));
    if (_recent.length != savedTerms.length) {
      await prefs.setStringList('$_cacheKey.terms', _recent);
      _check();
    }
    if (saved == null) return;
    try {
      final envelope = jsonDecode(saved) as Map;
      if (envelope['fields'] != _indexFields) return;
      _indexedAt = DateTime.parse(envelope['at'] as String);
      _index = [
        for (final row in records(envelope['rows']))
          _IndexItem(row['raw'] as Json, row['library'] as String,
            envelope['titleMapping'] == 2 && row['latin'] is String ? (_) => row['latin'] as String : _transliterate),
      ];
    } on FormatException {
      _index = null;
    } on TypeError {
      _index = null;
    }
  }

  Future<void> _saveIndex() async {
    _check();
    await (await _storage).setString(
      _cacheKey,
      jsonEncode({
        'at': _indexedAt!.toIso8601String(),
        'fields': _indexFields,
        'titleMapping': 2, // v1 used macOS ICU; recompute those cached title keys once.
        'rows': [
          for (final item in _index!) {'raw': item.raw, 'library': item.library, 'latin': item.title.latin},
        ],
      }),
    );
  }

  Future<List<_IndexItem>> _catalog({bool refresh = false}) async {
    _check();
    await _restoreIndex();
    if (!refresh && _index != null) {
      _refreshIndexInBackground();
      return _index!;
    }
    if (_indexLoad != null) return _indexLoad!;
    _lastRefreshAttempt = _now().toUtc();
    return _indexLoad = _refreshCatalog().whenComplete(() => _indexLoad = null);
  }

  Future<List<_IndexItem>> _refreshCatalog() async {
    final started = _now().toUtc();
    final userDataRevision = _userDataRevision;
    var changedIndex = false;
    final result = <_IndexItem>[];
    try {
      if (_index != null) _viewLoad = null;
      final views = await _views();
      final libraries = views.map((v) => v['Id'].toString()).toSet();
      if (_index?.any((e) => !libraries.contains(e.library)) == true) {
        _index = _index!.where((e) => libraries.contains(e.library)).toList();
        _indexCollections(_index!);
        _invalidateBrowse();
      }
      for (final view in views) {
        final library = view['Id'].toString();
        final params = <String, dynamic>{
          'ParentId': library,
          'Recursive': true,
          'IncludeItemTypes': _types(view) == 'Series' ? 'Series,Episode' : _types(view),
          'EnableUserData': true,
          'SortBy': 'SortName',
          'SortOrder': 'Ascending',
          'Fields': _indexFields,
          'EnableImageTypes': 'Primary,Logo',
        };
        try {
          if (_index == null) {
            final rows = await _all(params);
            result.addAll(rows.map((r) => _IndexItem(r, library, _transliterate)));
          } else {
            final prior = {for (final e in _index!.where((e) => e.library == library)) e.id: e};
            final changed = await _all({
              ...params,
              'MinDateLastSaved': _indexedAt!.subtract(const Duration(seconds: 1)).toIso8601String(),
            });
            for (final row in changed) {
              final id = row['Id'].toString();
              if (jsonEncode(prior[id]?.raw) != jsonEncode(row)) changedIndex = true;
              prior[id] = _IndexItem(row, library, _transliterate);
            }
            final visible = await _all({...params, 'Fields': 'Id,Collections'});
            for (final row in visible) {
              final id = row['Id'].toString();
              final old = prior[id];
              if (old != null && row.containsKey('Collections') &&
                  jsonEncode(old.raw['Collections']) != jsonEncode(row['Collections'])) {
                changedIndex = true;
                prior[id] = _IndexItem({...old.raw, 'Collections': row['Collections']}, library, (_) => old.title.latin);
              }
            }
            final ids = visible.map((e) => e['Id'].toString()).toSet();
            if (prior.keys.any((id) => !ids.contains(id))) {
              _invalidateBrowse();
              _index = _index!.where((e) => e.library != library || ids.contains(e.id)).toList();
              _indexCollections(_index!);
            }
            result.addAll(prior.values.where((e) => ids.contains(e.id)));
            final missing = ids.difference(prior.keys.toSet()).toList();
            if (missing.isNotEmpty) changedIndex = true;
            for (var i = 0; i < missing.length; i += 100) {
              final rows = await _all({...params, 'Ids': missing.skip(i).take(100).join(',')});
              result.addAll(rows.map((r) => _IndexItem(r, library, _transliterate)));
            }
          }
        } on EmbyViewFailure catch (error) {
          if (error.code != 'forbidden') rethrow;
        }
      }
      _check();
      result.removeWhere(_isForbidden);
      final visible = result.map((e) => e.id).toSet();
      if (_index?.any((e) => !visible.contains(e.id)) == true) _invalidateBrowse();
      // A concurrent user mutation must not be overwritten by rows fetched
      // before the write. Keep the live index and retry on the next sync.
      if (userDataRevision != _userDataRevision) {
        if (_index != null) return _index!;
        return await _refreshCatalog();
      }
      if (changedIndex) _invalidateBrowse();
      _index = result;
      _indexCollections(result);
      _indexedAt = started;
      await _saveIndex();
      return result;
    } on EmbyViewFailure catch (e) {
      _check();
      if (e.code == 'network' && _index != null) return _index!;
      rethrow;
    }
  }

  bool _isForbidden(_IndexItem item) =>
      [item.id, item.library, item.raw['ParentId'], item.raw['SeriesId']].any(_forbiddenScopes.contains);

  String? _library(String id) => _index?.where((e) => e.id == id).firstOrNull?.library;
  MediaCard _card(Json raw, {String? library, Json? parent, List<Json> collection = const []}) {
    _rememberEpisodeSeries(raw);
    return _mapper.card(
      raw,
      library: library ?? _library(raw['Id'].toString()),
      parent: parent,
      collection: collection.isEmpty ? _collectionArt[raw['Id']] ?? const [] : collection,
    );
  }

  void _rememberEpisodeSeries(Json raw) {
    final id = raw['Id']?.toString(), series = raw['SeriesId']?.toString();
    if (raw['Type'] != 'Episode' || id == null || series == null || series.isEmpty) return;
    if (_episodeSeries.length >= 512 && !_episodeSeries.containsKey(id)) {
      _episodeSeries.remove(_episodeSeries.keys.first);
    }
    _episodeSeries[id] = series;
  }

  int _collectionOrder(Json a, Json b) {
    final order = (a['SortName'] ?? a['Name']).toString().toLowerCase().compareTo(
      (b['SortName'] ?? b['Name']).toString().toLowerCase(),
    );
    return order != 0 ? order : a['Id'].toString().compareTo(b['Id'].toString());
  }

  int _collectionReleaseOrder(Json a, Json b) {
    final ay = integer(a['ProductionYear']);
    final by = integer(b['ProductionYear']);
    if (ay != null && by != null && ay != by) return ay.compareTo(by);
    if (ay != null && by == null) return -1;
    if (ay == null && by != null) return 1;
    return _collectionOrder(a, b);
  }

  void _indexCollections(List<_IndexItem> index) {
    final groups = <String, Map<String, Json>>{};
    final boxNames = <String, String>{};
    final boxArtworks = <String, ArtworkRef?>{};
    for (final item in index.where((e) => e.raw['Type'] == 'BoxSet')) {
      boxNames[item.id] = item.raw['Name'] as String? ?? '';
      final art = _mapper.image(item.raw, 'Logo');
      boxArtworks[item.id] = art;
      if (art != null) _collectionArtwork[item.id] = art;
    }
    _movieToCollection.clear();
    for (final item in index.where((e) => e.raw['Type'] == 'Movie' || e.raw['Type'] == 'Series')) {
      for (final collection in records(item.raw['Collections'])) {
        final id = collection['Id']?.toString();
        if (id != null && !_forbiddenScopes.contains(id)) {
          (groups[id] ??= {})[item.id] = item.raw;
          _movieToCollection.putIfAbsent(
            item.id,
            () => (
              id: id,
              name: (collection['Name'] as String?)?.trim().isNotEmpty == true
                  ? (collection['Name'] as String).trim()
                  : (boxNames[id] ?? ''),
              artwork: boxArtworks[id] ?? _collectionArtwork[id],
            ),
          );
        }
      }
    }
    _collectionArt.clear();
    for (final entry in groups.entries) {
      _collectionArt[entry.key] = entry.value.values.toList()..sort(_collectionReleaseOrder);
    }
    _collectionIndexReady = true;
  }

  Future<List<MediaCard>> _cards(
    List<Json> rows, {
    String? library,
    bool resolveCollectionIndex = true,
  }) async {
    if (!_collectionIndexReady && rows.any((e) => e['Type'] == 'BoxSet')) {
      // First reuse any locally persisted index without hitting the network.
      await _restoreIndex();
      if (!_collectionIndexReady && _index != null) {
        _indexCollections(_index!);
      }
      // Only full wall views may trigger a remote catalog sync for BoxSet stacks;
      // home shelves and zone tiles must never block first paint on full catalog fetch.
      if (!_collectionIndexReady && resolveCollectionIndex) {
        final index = await _catalog();
        if (!_collectionIndexReady) _indexCollections(index);
      }
    }
    return rows.map((row) => _card(row, library: library)).toList();
  }

  static final _asciiOriginalTitle = RegExp(r'^[\x20-\x7e]+$');

  static bool _hasAtmosOrSurround(Json item) {
    final streams = item['MediaStreams'];
    if (streams is List) {
      var has51 = false;
      for (final raw in streams) {
        if (raw is! Map) continue;
        if (raw['Type']?.toString().toLowerCase() != 'audio') continue;
        final text = [
          raw['DisplayTitle'],
          raw['Title'],
          raw['Codec'],
          raw['Profile'],
        ].whereType<String>().join(' ').toLowerCase();
        if (text.contains('atmos') || text.contains('truehd') || text.contains('joc')) {
          return true;
        }
        final channels = (raw['Channels'] as num?)?.toInt() ?? 0;
        if (channels >= 6) has51 = true;
      }
      if (has51) return true;
    }
    return false;
  }

  bool _featureMatch(Json item, HomeFeature feature) {
    final ratio = (item['PrimaryImageAspectRatio'] as num?)?.toDouble();
    if (_mapper.image(item, 'Primary') == null || ratio == null || ratio <= 0 || ratio >= 1) {
      return false;
    }
    final userData = item['UserData'] as Map?;
    final rating = (item['CommunityRating'] as num? ?? 0).toDouble();
    switch (feature) {
      case HomeFeature.topUnwatched:
        return rating >= 8 && userData?['Played'] == false;
      case HomeFeature.uhdDolbyVision:
        return true; // Server applies both predicates.
      case HomeFeature.shortHighRated:
        final duration = ticks(item['RunTimeTicks']);
        return duration != null &&
            duration <= const Duration(minutes: 120) &&
            rating >= 7 &&
            userData?['Played'] == false;
      case HomeFeature.foreignOriginal:
        final orig = (item['OriginalTitle'] as String? ?? '').trim();
        return orig.isNotEmpty && _asciiOriginalTitle.hasMatch(orig) && rating >= 7;
      case HomeFeature.dolbyAtmos:
        return rating >= 7.5 && _hasAtmosOrSurround(item);
      case HomeFeature.longSavedUnwatched:
        if (userData?['Played'] == true) return false;
        final posTicks = (userData?['PlaybackPositionTicks'] as num?)?.toInt() ?? 0;
        if (posTicks > 0) return false;
        final created = DateTime.tryParse(item['DateCreated']?.toString() ?? '');
        if (created == null) return false;
        return DateTime.now().toUtc().difference(created.toUtc()) > const Duration(days: 180);
    }
  }

  @override
  Future<WallListing> openWall(WallQuery query) async {
    // Random order is fresh per opening. For a previously opened title wall,
    // validate the scope's count cheaply before reusing the sorted snapshot.
    if (query.sort == WallSort.random) return _openWall(query);
    if (query.sort == WallSort.title && query.scope is FeatureWallScope) return _openWall(query);
    final key = _queryKey(query);
    if (query.sort == WallSort.title) {
      _check();
      await _preferences();
      final previous = _titleWalls[key];
      if (previous != null) {
        final total = await _count(previous.params);
        _check();
        if (previous.revision == _revision) {
          if (total == previous.info.total) {
            _refreshIndexInBackground();
            return previous;
          }
          _invalidateBrowse();
        }
      }
    }
    return _cached(_wallCache, key, () => _openWall(query));
  }

  @override
  Future<WallQuery?> titleWallFor(String itemId) async {
    final library = (await _catalog()).where((e) => e.id == itemId).firstOrNull?.library;
    if (library == null) return null;
    for (final zone in await _preferences()) {
      if (zone.rule case LibraryZoneRule(:final libraryId) when libraryId == library) {
        return _query(WallScope.zone(zone.id));
      }
    }
    return null;
  }

  Future<WallListing> _openWall(WallQuery query) async {
    final frozen = query.sort == WallSort.title || query.sort == WallSort.random || query.scope is FeatureWallScope;
    final index = query.sort == WallSort.title ? await _catalog() : null;
    final params = await _params(query);
    final revision = _revision;
    List<String>? ids;
    final letters = <String, int>{};
    if (frozen) {
      var rows = await _all({
        ...params,
        'Fields': query.scope is FeatureWallScope
            ? 'PrimaryImageAspectRatio,RunTimeTicks,CommunityRating,UserData,OriginalTitle,DateCreated,MediaStreams'
            : 'Id',
        if (query.sort == WallSort.random) 'SortBy': 'SortName',
      });
      if (query.sort == WallSort.random) rows.shuffle();
      if (query.scope case FeatureWallScope(:final feature)) {
        rows = rows.where((e) => _featureMatch(e, feature)).toList();
      }
      if (query.sort == WallSort.title) {
        final keys = {for (final e in index!) e.id: e};
        final titles = <String, TitleKey>{};
        TitleKey key(Json row) {
          final id = row['Id'].toString();
          return titles.putIfAbsent(id, () {
            final old = keys[id];
            final name = row['Name'] as String? ?? '';
            return old != null && (row['Name'] == null || old.raw['Name'] == name)
                ? old.title
                : TitleKey(name, _transliterate);
          });
        }

        final dir = query.effectiveSortOrder == WallSortOrder.ascending ? 1 : -1;
        rows.sort((a, b) {
          final ak = key(a), bk = key(b);
          final group = (ak.letter == '#' ? 1 : 0).compareTo(bk.letter == '#' ? 1 : 0);
          final order = group != 0 ? group : ak.sort.compareTo(bk.sort) * dir;
          return order != 0 ? order : a['Id'].toString().compareTo(b['Id'].toString()) * dir;
        });
        for (var i = 0; i < rows.length; i++) {
          letters.putIfAbsent(key(rows[i]).letter, () => i);
        }
      }
      ids = rows.map((r) => r['Id'].toString()).toList();
    }
    final total = ids?.length ?? await _count(params);
    _check();
    if (revision != _revision) return _openWall(query);
    final key = _queryKey(query);
    if (query.sort == WallSort.title) {
      final previous = _titleWalls[key];
      if (previous != null && (previous.ids!.length != ids!.length || !previous.ids!.toSet().containsAll(ids))) {
        _invalidateBrowse();
      }
    }
    final wall = _Wall(
      this,
      query,
      params,
      ids,
      _revision,
      WallInfo(total: total, letterOffsets: Map.unmodifiable(letters)),
    );
    if (query.sort == WallSort.title) {
      if (_titleWalls.length >= 64) {
        final oldest = _titleWalls.keys.first;
        _titleWalls.remove(oldest);
        _wallCache.remove(oldest);
      }
      _titleWalls[key] = wall;
    }
    return wall;
  }

  Future<void> _validateWall(_Wall wall) async {
    _check();
    await _preferences();
    if (wall.revision != _revision) {
      throw const EmbyViewFailure('片库或分区已更新，请重新打开海报墙', retryable: true, code: 'wall_changed');
    }
  }

  Future<List<Json>> _byIds(List<String> ids, {Json? wallScope}) async {
    final rows = <String, Json>{};
    for (var i = 0; i < ids.length; i += 100) {
      for (final row in itemRecords(
        await _get(
          'items',
          params: {
            // Emby excludes BoxSet from an unscoped Items+Ids request.
            // Keep the frozen wall's library/type scope for page hydration.
            if (wallScope?['ParentId'] != null) 'ParentId': wallScope!['ParentId'],
            if (wallScope?['IncludeItemTypes'] != null) 'IncludeItemTypes': wallScope!['IncludeItemTypes'],
            if (wallScope?['Recursive'] != null) 'Recursive': wallScope!['Recursive'],
            'Ids': ids.skip(i).take(100).join(','),
            'Fields': _fields,
            'EnableUserData': true,
            'Limit': 100,
          },
        ),
      )) {
        rows[row['Id'].toString()] = row;
      }
    }
    return ids.map((id) => rows[id]).whereType<Json>().toList();
  }

  Future<int> _queryCount(WallQuery query) async => (await openWall(query)).info.total;

  Future<List<(TechFilter, String)>> _technologyOptions(Json params) async {
    if (params['IncludeItemTypes'] == 'Series' || params['IncludeItemTypes'] == 'BoxSet') return [];
    final scope = {
      if (params['ParentId'] != null) 'ParentId': params['ParentId'],
      'Recursive': true,
      'IncludeItemTypes': params['IncludeItemTypes'] == 'Movie' ? 'Movie' : 'Movie,Episode',
    };
    Set<String> values(dynamic raw) {
      final rows = raw is List ? raw : (raw is Map ? raw['Items'] as List? : null) ?? const [];
      final out = <String>{};
      for (final e in rows) {
        if (e is Map) {
          for (final key in const ['Id', 'Value', 'Name']) {
            final v = e[key]?.toString().trim();
            if (v != null && v.isNotEmpty) out.add(v);
          }
        } else if (e != null) {
          final v = e.toString().trim();
          if (v.isNotEmpty) out.add(v);
        }
      }
      return out;
    }

    final videos = values(await _get('videoTypes', params: scope));
    final audio = values(await _get('audioLayouts', params: scope));
    return [
      (TechFilter.uhd4k, '4K'),
      if (videos.contains('DolbyVision')) (TechFilter.dolbyVision, '杜比视界'),
      if (videos.any(_hdrVideoTypes.contains)) (TechFilter.hdr, 'HDR'),
      if (audio.contains('5.1')) (TechFilter.surround51, '5.1'),
    ];
  }

  WallQuery _facet(WallQuery q, String group, Object? value) => (
    scope: q.scope,
    sort: group == 'sort' ? WallSort.score : q.sort,
    sortOrder: group == 'sort' ? null : q.sortOrder,
    watched: group == 'watched' ? value as WatchFilter : q.watched,
    genreId: group == 'genre' ? value as String? : q.genreId,
    years: group == 'year' ? value as YearRange? : q.years,
    technology: group == 'tech' ? value as TechFilter? : q.technology,
  );

  Future<List<FacetOption<T>>> _options<T>(List<(T, String)> values, Future<int> Function(T) count) async =>
      (await mapBounded(
        values,
        4,
        (v) async => FacetOption(value: v.$1, label: v.$2, count: await count(v.$1)),
      )).whereType<FacetOption<T>>().toList();

  List<NamedRef> _genreRefs(dynamic value) {
    final byName = <String, List<String>>{};
    for (final ref in _mapper.namedRefs(value)) {
      byName.putIfAbsent(normalizedGenreName(ref.name), () => []).add(ref.id);
    }
    return [
      for (final entry in byName.entries) NamedRef(id: entry.value.join(','), name: entry.key),
    ];
  }

  Future<List<FacetOption<String>>> _genreOptions(List<Json> genres, Future<int> Function(String) count) async {
    final grouped = <String, Set<String>>{};
    for (final g in genres) {
      final label = normalizedGenreName(g['Name'] as String? ?? '');
      grouped.putIfAbsent(label, () => <String>{}).add(g['Id'].toString());
    }
    final options = await _options([
      for (final entry in grouped.entries) (entry.value.join(','), entry.key),
    ], count);
    return options..sort((a, b) => b.count!.compareTo(a.count!));
  }

  @override
  Future<WallFacets> wallFacets(WallQuery query) =>
      _cached(_facetCache, _queryKey(query, includeSort: false), () => _loadWallFacets(_facet(query, 'sort', null)));

  @override
  Future<ZoneRailInfo> zoneRail(String zoneId, {bool refresh = false}) async {
    _check();
    await _preferences();
    _check();
    final pending = _zoneRailInFlight[zoneId];
    if (pending != null) return pending;
    final cached = _zoneRailCache[zoneId];
    if (!refresh && cached != null) return cached;
    final revision = _revision;
    late final Future<ZoneRailInfo> load;
    load = () async {
      try {
        final result = await _loadZoneRail(zoneId);
        _check();
        if (revision != _revision) return await zoneRail(zoneId);
        if (_zoneRailCache.length >= 64) _zoneRailCache.remove(_zoneRailCache.keys.first);
        _zoneRailCache[zoneId] = result;
        return result;
      } finally {
        if (identical(_zoneRailInFlight[zoneId], load)) _zoneRailInFlight.remove(zoneId);
      }
    }();
    _zoneRailInFlight[zoneId] = load;
    return load;
  }

  @override
  Future<Map<String, ZoneRailInfo>> zoneRails(Iterable<String> zoneIds) async {
    _check();
    final ids = zoneIds.toSet().toList();
    final results = await Future.wait(ids.map((id) => zoneRail(id)));
    _check();
    return Map.unmodifiable(Map.fromIterables(ids, results));
  }

  Future<ZoneRailInfo> _loadZoneRail(String zoneId) async {
    final params = await _params(_query(WallScope.zone(zoneId)));
    // Deliberately do not use _all (pagination), wallFacets (per-genre counts)
    // or the title index (episodes/artwork/background refresh). No Limit means
    // all matching lightweight rows in a single Emby request.
    final response = await _get(
      'items',
      params: {
        ...params,
        'Fields': 'Genres,DateCreated',
        'EnableImages': false,
        'EnableUserData': false,
        'EnableTotalRecordCount': true,
      }..remove('EnableImageTypes'),
    );
    final rows = itemRecords(response);
    final total = response is Map ? integer(response['TotalRecordCount']) : null;
    if (total != null && total > rows.length) {
      throw const EmbyViewFailure('分区信息没有加载完整，请重试', code: 'incomplete_zone_rail', retryable: true);
    }
    // A genre-defined zone only accepts its locked IDs as wall filters. Do
    // not advertise co-occurring genres that _params would reject on opening.
    final lockedIds = params['GenreIds']?.toString().split(',').toSet();
    final counts = <String, int>{};
    final ids = <String, Set<String>>{};
    final now = _now().toUtc();
    final since = now.subtract(const Duration(days: 7));
    var added = 0;
    for (final row in rows) {
      final created = DateTime.tryParse(row['DateCreated']?.toString() ?? '')?.toUtc();
      if (created != null && !created.isBefore(since) && !created.isAfter(now)) added++;
      final names = <String>{};
      for (final ref in records(row['GenreItems'])) {
        final id = ref['Id']?.toString(), name = normalizedGenreName(ref['Name'] as String? ?? '');
        if (id == null || id.isEmpty || name.isEmpty || (lockedIds != null && !lockedIds.contains(id))) continue;
        ids.putIfAbsent(name, () => {}).add(id);
        names.add(name);
      }
      for (final name in names) {
        counts.update(name, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final names = counts.keys.toList()
      ..sort((a, b) {
        final count = counts[b]!.compareTo(counts[a]!);
        return count == 0 ? a.compareTo(b) : count;
      });
    return ZoneRailInfo(
      genres: [for (final name in names) NamedRef(id: (ids[name]!.toList()..sort()).join(','), name: name)],
      addedLast7Days: added,
    );
  }

  Future<WallFacets> _loadWallFacets(WallQuery query) async {
    final params = await _params(query);
    Future<List<FacetOption<String>>> genreOptions() async {
      final genres = itemRecords(
        await _get(
          'genres',
          params: {
            if (params['ParentId'] != null) 'ParentId': params['ParentId'],
            'Recursive': true,
            'IncludeItemTypes': params['IncludeItemTypes'],
          },
        ),
      );
      final rule = query.scope is ZoneWallScope ? (await _preference((query.scope as ZoneWallScope).zoneId)).rule : null;
      final lockedGenreId = switch (query.scope) {
        GenreWallScope(:final genreId) => genreId,
        ZoneWallScope() when rule is GenreZoneRule => rule.genreId,
        _ => null,
      };
      return _genreOptions([
        for (final g in genres)
          if (lockedGenreId == null || lockedGenreId.split(',').contains(g['Id']?.toString())) g,
      ], (value) => _queryCount(_facet(query, 'genre', value)));
    }

    Future<List<FacetOption<TechFilter>>> technologyOptions() async => _options(
      await _technologyOptions(params),
      (value) => _queryCount(_facet(query, 'tech', value)),
    );

    final results = await Future.wait<Object>([
      _all({...params, 'Fields': 'ProductionYear,$_featureFields', 'Years': null}),
      _options([
        for (final w in WatchFilter.values) (w, ['全部', '未看', '已看', '收藏'][w.index]),
      ], (value) => _queryCount(_facet(query, 'watched', value))),
      genreOptions(),
      technologyOptions(),
    ]);
    final yearRows = results[0] as List<Json>;
    final yearCounts = <int, int>{};
    for (final row in yearRows) {
      if (query.scope case FeatureWallScope(:final feature)) {
        if (!_featureMatch(row, feature)) continue;
      }
      final year = integer(row['ProductionYear']);
      if (year != null && year > 0) yearCounts.update(year, (n) => n + 1, ifAbsent: () => 1);
    }
    final years = yearCounts.keys.toList()..sort((a, b) => b.compareTo(a));
    return WallFacets(
      sorts: [
        for (final sort in WallSort.values)
          FacetOption(value: sort, label: ['标题', '最近添加', '年份', '评分', '随机'][sort.index]),
      ],
      watched: results[1] as List<FacetOption<WatchFilter>>,
      genres: results[2] as List<FacetOption<String>>,
      years: [
        for (final y in years)
          FacetOption(
            value: YearRange(from: y, to: y),
            label: '$y',
            count: yearCounts[y],
          ),
      ],
      technologies: results[3] as List<FacetOption<TechFilter>>,
    );
  }

  @override
  Future<ZoneFacets> customZoneFacets() async {
    final libraries = await _views();
    final genres = itemRecords(
      await _get('genres', params: {'Recursive': true, 'IncludeItemTypes': 'Movie,Series,BoxSet'}),
    );
    const base = {'Recursive': true, 'IncludeItemTypes': 'Movie,Episode'};
    return ZoneFacets(
      libraries: await _options(
        [for (final v in libraries) (v['Id'].toString(), v['Name'] as String? ?? '')],
        (id) => _count({
          'ParentId': id,
          'Recursive': true,
          'IncludeItemTypes': _types(libraries.firstWhere((v) => v['Id'] == id)),
        }),
      ),
      // The zone editor retains raw rule IDs so previously saved selections remain valid.
      genres: await _options([
        for (final g in genres) (g['Id'].toString(), normalizedGenreName(g['Name'] as String? ?? '')),
      ], (id) => _count({'GenreIds': id, 'Recursive': true, 'IncludeItemTypes': 'Movie,Series,BoxSet'})),
      technologies: await _options(await _technologyOptions(base), (tech) {
        final params = <String, dynamic>{...base};
        _tech(params, tech);
        return _count(params);
      }),
    );
  }

  Future<void> _prepareBackdrops(Iterable<Json> items, {Json? parent}) async {
    _check();
    final groups = [for (final item in items) _mapper.backdropCandidates(item, parent: parent)];
    if (groups.every((g) => g.length <= 1)) return;
    await _backdrops.prepare(
      groups,
      uriFor: (c) => _mapper.backdropUri(c, maxWidth: 512),
      headers: {'X-Emby-Token': _token!},
    );
    _check();
  }

  void _prefetchBackdrops(Iterable<Json> items, {Json? parent}) {
    if (_disposed || !_sessionMatches) return;
    final groups = [
      for (final item in items)
        if (_mapper.backdropCandidates(item, parent: parent) case final g when g.length > 1) g,
    ];
    if (groups.isEmpty) return;
    _deferredBackdropQueue.addAll(groups);
    if (_deferredPrefetchTimer != null) return;
    void run() {
      _deferredPrefetchTimer = null;
      if (_disposed || !_sessionMatches || _deferredBackdropQueue.isEmpty) {
        _deferredBackdropQueue.clear();
        return;
      }
      final batch = List<List<BackdropCandidate>>.of(_deferredBackdropQueue);
      _deferredBackdropQueue.clear();
      unawaited(
        _backdrops
            .prepare(
              batch,
              uriFor: (c) => _mapper.backdropUri(c, maxWidth: 512),
              headers: {'X-Emby-Token': _token!},
              concurrency: 1,
            )
            .catchError((_) {}),
      );
    }

    if (_backdropPrefetchDelay <= Duration.zero) {
      scheduleMicrotask(run);
    } else {
      _deferredPrefetchTimer = Timer(_backdropPrefetchDelay, run);
    }
  }

  Future<({String id, String title, WallQuery more, int total, List<Json> rows, String? library})> _homeShelfRaw(
    String id,
    String title,
    WallQuery query, {
    int limit = 16,
  }) async {
    final params = await _params(query);
    final response = await _get(
      'items',
      params: {...params, 'StartIndex': 0, 'Limit': limit, 'EnableTotalRecordCount': true},
    );
    final rows = itemRecords(response);
    final total = response is Map ? (integer(response['TotalRecordCount']) ?? rows.length) : rows.length;
    return (
      id: id,
      title: title,
      more: query,
      total: total,
      rows: rows,
      library: params['ParentId'] as String?,
    );
  }

  Future<({String id, String title, WallQuery more, int total, List<Json> rows, String? library})> _shelfRaw(
    String id,
    String title,
    WallQuery query, {
    int limit = 16,
  }) async {
    final listing = await openWall(query) as _Wall;
    final page = await listing._rawPage(offset: 0, limit: limit);
    return (
      id: id,
      title: title,
      more: query,
      total: listing.info.total,
      rows: page.rows,
      library: listing.params['ParentId'] as String?,
    );
  }

  Future<HomeShelf> _buildShelf(
    ({String id, String title, WallQuery more, int total, List<Json> rows, String? library}) raw, {
    bool resolveCollectionIndex = true,
  }) async => HomeShelf(
    id: raw.id,
    title: raw.title,
    more: raw.more,
    total: raw.total,
    items: await _cards(
      raw.rows,
      library: raw.library,
      resolveCollectionIndex: resolveCollectionIndex,
    ),
  );

  Future<HomeShelf> _shelf(String id, String title, WallQuery query, {int limit = 16}) async =>
      _buildShelf(await _shelfRaw(id, title, query, limit: limit));

  Future<FeatureSpread> _homeFeature(HomeFeature feature) async {
    final sort = feature == HomeFeature.longSavedUnwatched ? WallSort.added : WallSort.score;
    final query = _query(
      WallScope.feature(feature),
      sort: sort,
      sortOrder: feature == HomeFeature.longSavedUnwatched ? WallSortOrder.ascending : null,
    );
    final params = await _params(query);
    final needsClientFilter = feature != HomeFeature.uhdDolbyVision && feature != HomeFeature.topUnwatched;
    final pageLimit = needsClientFilter ? 100 : 32;
    final maxPages = needsClientFilter ? 2 : 1;
    final extraFields = switch (feature) {
      HomeFeature.foreignOriginal => '$_cardFields,OriginalTitle',
      HomeFeature.dolbyAtmos => '$_cardFields,MediaStreams',
      HomeFeature.longSavedUnwatched => '$_cardFields,DateCreated',
      _ => _cardFields,
    };
    final matched = <Json>[];
    var offset = 0;
    int? serverTotal;
    var exhausted = false;
    for (var page = 0; page < maxPages; page++) {
      final response = await _get(
        'items',
        params: {
          ...params,
          'Fields': extraFields,
          'StartIndex': offset,
          'Limit': pageLimit,
          'EnableTotalRecordCount': true,
        },
      );
      final rows = itemRecords(response);
      serverTotal ??= response is Map ? integer(response['TotalRecordCount']) : null;
      offset += rows.length;
      for (final row in rows) {
        if (_featureMatch(row, feature)) matched.add(row);
      }
      if (rows.isEmpty || (serverTotal != null ? offset >= serverTotal : rows.length < pageLimit)) {
        exhausted = true;
        break;
      }
      if (matched.length >= 24) break;
    }
    final int total;
    if (exhausted || serverTotal == null) {
      total = matched.length;
    } else if (!needsClientFilter) {
      total = serverTotal;
    } else if (offset > 0 && matched.isNotEmpty) {
      total = math.max(matched.length, (serverTotal * matched.length / offset).round());
    } else {
      total = matched.length;
    }
    return FeatureSpread(
      feature: feature,
      posters: await _cards(matched.take(24).toList(), resolveCollectionIndex: false),
      total: total,
      query: query,
    );
  }

  Future<FeatureSpread> _safeHomeFeature(HomeFeature feature) async {
    try {
      return await _homeFeature(feature);
    } catch (_) {
      return FeatureSpread(
        feature: feature,
        posters: const [],
        total: 0,
        query: _query(WallScope.feature(feature), sort: WallSort.score),
      );
    }
  }

  ArtworkRef? _representativeArt(CardArtwork? art) => art?.stage.layers.firstOrNull?.source;

  Future<ZoneTile> _tile(ZonePreference pref) async {
    final params = await _params(_query(WallScope.zone(pref.id), sort: WallSort.score));
    final series = params['IncludeItemTypes'] == 'Series';
    final repFuture = _get('items', params: {...params, 'Limit': 1, 'EnableTotalRecordCount': true});
    final epCountFuture = series ? _count({...params, 'IncludeItemTypes': 'Episode'}) : Future<int?>.value(null);
    await _backdrops.ensureLoaded();
    final tileWait = await Future.wait<Object?>([repFuture, epCountFuture]);
    final result = tileWait[0];
    final episodeTotal = tileWait[1] as int?;
    final representative = itemRecords(result).firstOrNull;
    if (representative != null) {
      _prefetchBackdrops([representative]);
    }
    final card = representative == null
        ? null
        : (await _cards(
            [representative],
            library: pref.rule is LibraryZoneRule ? (pref.rule as LibraryZoneRule).libraryId : null,
            resolveCollectionIndex: false,
          )).single;
    final views = await _views();
    return ZoneTile(
      id: pref.id,
      name: pref.name,
      iconKey: pref.iconKey,
      colorSlot: pref.colorSlot,
      kind: _zoneKindForPreference(pref, views),
      total: integer((result as Map)['TotalRecordCount']) ?? 0,
      unit: series
          ? '部剧'
          : pref.rule is TechnologyZoneRule
          ? '部 / 集'
          : '部',
      episodeTotal: episodeTotal,
      supportsTechnologyFilters: !const ['Series', 'BoxSet'].contains(params['IncludeItemTypes']),
      representative: card,
      art: _representativeArt(card?.art),
    );
  }

  @override
  Future<List<ZoneTile>> zones() => _cached(_zonesCache, 'zones', () async {
    final prefs = await _preferences();
    final tiles = await Future.wait(prefs.map(_tile));
    _persistZones(tiles);
    return tiles;
  });

  List<HomeRecommendation> _recommend(List<ResumeCard> resume, List<MediaCard> candidates) => [
    ...resume
        .take(3)
        .map((r) => HomeRecommendation(card: r.card, reason: RecommendationReason.continueWatching, resume: r)),
    ...candidates
        .where((c) => c.art.backdrops.isNotEmpty && !resume.any((r) => r.card.id == c.id))
        .take(math.max(0, 6 - math.min(3, resume.length)))
        .map((c) => HomeRecommendation(card: c, reason: RecommendationReason.daily)),
  ];

  List<Json> _recommendationCandidateRows(List<ResumeCard> resume, List<Json> sortedCandidates) {
    final resumeIds = resume.map((r) => r.card.id).toSet();
    final needed = math.max<int>(0, 6 - math.min<int>(3, resume.length));
    if (needed == 0) return const [];
    return sortedCandidates
        .where((row) => _mapper.backdropCandidates(row).isNotEmpty && !resumeIds.contains(row['Id'].toString()))
        .take(needed)
        .toList();
  }

  @override
  Future<ZoneData> zone(String zoneId) => _cached(_zoneCache, zoneId, () => _loadZone(zoneId));

  Future<ZoneData> _loadZone(String zoneId) async {
    final preference = await _preference(zoneId);
    final scope = WallScope.zone(zoneId);
    final params = await _params(_query(scope));
    final now = _now();
    final month = DateTime(now.year, now.month).toUtc();
    final nextMonth = DateTime(now.year, now.month + 1).toUtc();
    await _backdrops.ensureLoaded();
    final results = await Future.wait<Object>([
      _shelfRaw('latest', '最近添加', _query(scope, sort: WallSort.added)),
      _shelfRaw('score', '高分精选', _query(scope, sort: WallSort.score)),
      wallFacets(_query(scope)),
      _continueWatchingInternal(zoneId: zoneId, awaitBackdrops: false),
      _tile(preference),
      _count({
        ...params,
        'MinDateCreated': month.toIso8601String(),
        'MaxDateCreated': nextMonth.subtract(const Duration(microseconds: 1)).toIso8601String(),
      }),
    ]);
    final latestRaw = results[0] as ({String id, String title, WallQuery more, int total, List<Json> rows, String? library});
    final highRaw = results[1] as ({String id, String title, WallQuery more, int total, List<Json> rows, String? library});
    final facets = results[2] as WallFacets;
    final resume = (results[3] as Page<ResumeCard>).items;
    final tile = results[4] as ZoneTile;
    final added = results[5] as int;
    final recRows = _recommendationCandidateRows(resume, highRaw.rows);
    final stageRows = <Json>[
      ...recRows,
      if (resume.isEmpty && recRows.isEmpty && latestRaw.rows.isNotEmpty) latestRaw.rows.first,
      if (resume.isEmpty && recRows.isEmpty && latestRaw.rows.isEmpty && highRaw.rows.isNotEmpty) highRaw.rows.first,
    ];
    final latest = await _buildShelf(latestRaw, resolveCollectionIndex: false);
    final high = await _buildShelf(highRaw, resolveCollectionIndex: false);
    final rawGenres = await mapBounded(
      facets.genres.where((e) => e.count != 0).toList(),
      4,
      (g) => _homeShelfRaw('genre:${g.value}', g.label, _query(scope, sort: WallSort.score, genre: g.value)),
    );
    final genreShelves = <HomeShelf>[];
    final prefetchRows = <Json>[...stageRows, ...latestRaw.rows, ...highRaw.rows];
    for (final raw in rawGenres) {
      if (raw == null) continue;
      genreShelves.add(await _buildShelf(raw, resolveCollectionIndex: false));
      prefetchRows.addAll(raw.rows);
    }
    _prefetchBackdrops(prefetchRows);
    return ZoneData(
      zone: tile,
      all: _query(scope),
      latest: latest,
      highRated: high,
      addedThisMonth: added,
      continueWatching: resume,
      recommendations: _recommend(resume, high.items),
      genreCounts: facets.genres,
      genres: genreShelves,
      collage: latest.items
          .map((c) => c.art.poster.layers.firstOrNull?.source)
          .whereType<ArtworkRef>()
          .take(9)
          .toList(),
    );
  }

  @override
  Future<HomeData> home({required ShelfSort seriesSort}) {
    try {
      _check();
    } catch (e, st) {
      return Future<HomeData>.error(e, st);
    }
    final key = (_revision, seriesSort);
    final existing = _homeInFlight[key];
    if (existing != null) return existing;
    late final Future<HomeData> future;
    future = _loadHome(seriesSort: seriesSort).whenComplete(() {
      if (identical(_homeInFlight[key], future)) {
        _homeInFlight.remove(key);
      }
      if (!_disposed && _homeInFlight.isEmpty) {
        _refreshIndexInBackground();
      }
    });
    _homeInFlight[key] = future;
    return future;
  }

  Future<HomeData> _loadHome({required ShelfSort seriesSort}) async {
    final initResults = await Future.wait<Object?>([
      _views(),
      _preferences(),
      _backdrops.ensureLoaded(),
    ]);
    final views = initResults[0] as List<Json>;
    final prefs = initResults[1] as List<ZonePreference>;
    ZonePreference? prefFor(Json v) =>
        prefs.where((p) => p.rule is LibraryZoneRule && (p.rule as LibraryZoneRule).libraryId == v['Id']).firstOrNull;
    final sort = [WallSort.added, WallSort.score, WallSort.title][seriesSort.index];
    final shelfSpecs = <String, ({ZonePreference pref, WallSort sort})>{};
    for (final v in views) {
      final pref = prefFor(v);
      if (pref == null) continue;
      final category = _homeCategory(v);
      if (category == null || shelfSpecs.containsKey(category)) continue;
      shelfSpecs[category] = (
        pref: pref,
        sort: category == 'anime' || category == 'series' ? sort : WallSort.added,
      );
    }

    // Fire zones, shelves, continue watching, and the 6 featured wall groups in parallel.
    final tilesFuture = zones();
    final resumeFuture = _continueWatchingInternal(awaitBackdrops: false);
    const featureOrder = [
      HomeFeature.topUnwatched,
      HomeFeature.uhdDolbyVision,
      HomeFeature.shortHighRated,
      HomeFeature.foreignOriginal,
      HomeFeature.dolbyAtmos,
      HomeFeature.longSavedUnwatched,
    ];
    final featuresFuture = Future.wait<FeatureSpread>([
      for (final f in featureOrder) _safeHomeFeature(f),
    ]);
    final shelfFutures = <String, Future<({String id, String title, WallQuery more, int total, List<Json> rows, String? library})>>{
      for (final entry in shelfSpecs.entries)
        entry.key: _homeShelfRaw(
          entry.value.pref.id,
          entry.value.pref.name,
          _query(WallScope.zone(entry.value.pref.id), sort: entry.value.sort),
        ),
    };

    final homeResults = await Future.wait<Object?>([
      tilesFuture,
      resumeFuture,
      featuresFuture,
      Future.wait([
        for (final entry in shelfFutures.entries)
          entry.value.then((raw) => MapEntry(entry.key, raw)),
      ]),
    ]);
    final tiles = homeResults[0] as List<ZoneTile>;
    final resumePage = homeResults[1] as Page<ResumeCard>;
    final featuredGroups = homeResults[2] as List<FeatureSpread>;
    final shortHighRated = featuredGroups.firstWhere((g) => g.feature == HomeFeature.shortHighRated);
    final uhdDolbyVision = featuredGroups.firstWhere((g) => g.feature == HomeFeature.uhdDolbyVision);
    final rawShelfEntries = homeResults[3]
        as List<MapEntry<String, ({String id, String title, WallQuery more, int total, List<Json> rows, String? library})>>;

    final resume = resumePage.items;
    final rawShelves = Map<String, ({String id, String title, WallQuery more, int total, List<Json> rows, String? library})>.fromEntries(rawShelfEntries);
    final sortedCandidates = rawShelves.values.expand((s) => s.rows).toList()
      ..sort(
        (a, b) => ((b['CommunityRating'] as num?)?.toDouble() ?? 0).compareTo(
          (a['CommunityRating'] as num?)?.toDouble() ?? 0,
        ),
      );
    final docFallbackRows = [
      for (final row in rawShelves['documentaries']?.rows ?? const <Json>[])
        if (_mapper.image(row, 'Thumb') == null) row,
    ];
    final shelves = <String, HomeShelf>{};
    for (final entry in rawShelves.entries) {
      shelves[entry.key] = await _buildShelf(entry.value, resolveCollectionIndex: false);
    }
    // Never block home() first paint on Vision OCR backdrop checks; queue them
    // with low priority after visible covers have a head start.
    _prefetchBackdrops([
      ..._recommendationCandidateRows(resume, sortedCandidates),
      ...docFallbackRows,
      ...rawShelves.values.expand((s) => s.rows),
    ]);

    return HomeData(
      zones: tiles,
      continueWatching: resume,
      recommendations: _recommend(
        resume,
        shelves.values.expand((s) => s.items).toList()..sort((a, b) => (b.score ?? 0).compareTo(a.score ?? 0)),
      ),
      recentMovies: shelves['recentMovies'],
      anime: shelves['anime'],
      series: shelves['series'],
      collections: shelves['collections'],
      documentaries: shelves['documentaries'],
      shortHighRated: shortHighRated,
      uhdDolbyVision: uhdDolbyVision,
      featuredGroups: featuredGroups,
    );
  }

  @override
  Future<MediaCard?> randomInZone(String zoneId) async {
    final params = await _params(_query(WallScope.zone(zoneId), sort: WallSort.random));
    final row = itemRecords(await _get('items', params: {...params, 'Limit': 1})).firstOrNull;
    if (row == null) return null;
    await _prepareBackdrops([row]);
    return (await _cards([row])).single;
  }

  Future<Json> _item(String id, {String? mediaSourceId}) async {
    final raw = (await _get('item', id: id, params: {'Fields': '$_fields,Chapters,Collections,Path,ExternalUrls', 'MediaSourceId': ?mediaSourceId}) as Map)
        .cast<String, dynamic>();
    _rememberEpisodeSeries(raw);
    return raw;
  }

  Future<void> _ensureVersionPicksLoaded() => _versionPicksLoad ??= _readVersionPicks();

  Future<void> _readVersionPicks() async {
    final prefs = await _storage;
    _check();
    final raw = prefs.getString(_versionChoiceCacheKey);
    if (raw == null || raw.isEmpty) {
      _versionPicks = {};
      return;
    }
    try {
      final decoded = jsonDecode(raw) as Map;
      final picks = <String, String>{};
      final rawPicks = decoded['picks'];
      if (rawPicks is Map) {
        for (final entry in rawPicks.entries) {
          if (entry.key is String && entry.value is String && (entry.value as String).isNotEmpty) {
            picks[entry.key as String] = entry.value as String;
          }
        }
      }
      _versionPicks = picks;
      final taste = decoded['taste'];
      if (taste is Map) {
        final originName = taste['origin'] as String?;
        _lastVersionTaste = VersionTasteProfile(
          resolution: taste['resolution'] as String?,
          videoRange: taste['videoRange'] as String?,
          origin: originName == null
              ? null
              : MediaOrigin.values.where((o) => o.name == originName).firstOrNull,
          preferSmall: taste['preferSmall'] == true,
        );
      }
    } catch (_) {
      _versionPicks = {};
      _lastVersionTaste = null;
    }
  }

  Future<void> _saveVersionPicks() async {
    _check();
    final taste = _lastVersionTaste;
    await (await _storage).setString(
      _versionChoiceCacheKey,
      jsonEncode({
        'picks': _versionPicks ?? const <String, String>{},
        if (taste != null)
          'taste': {
            'resolution': taste.resolution,
            'videoRange': taste.videoRange,
            'origin': taste.origin?.name,
            'preferSmall': taste.preferSmall,
          },
      }),
    );
  }

  @override
  Future<void> rememberMediaVersion(String itemId, MediaVersion version) async {
    _check();
    await _ensureVersionPicksLoaded();
    _check();
    (_versionPicks ??= {})[itemId] = version.id;
    _lastVersionTaste = VersionTasteProfile.fromVersion(version);
    await _saveVersionPicks();
  }

  Future<void> _ensureBoxsetMembershipLoaded() async {
    if (_boxsetMembershipLoaded) return;
    if (_boxsetMembershipLoad != null) {
      await _boxsetMembershipLoad;
      return;
    }
    final load = () async {
      try {
        final boxsets = await _all({
          'Recursive': true,
          'IncludeItemTypes': 'BoxSet',
          'Fields': 'BasicSyncInfo',
          'EnableImageTypes': 'Logo,Primary',
        });
        await mapBounded(boxsets, 4, (box) async {
          final boxId = box['Id']?.toString();
          if (boxId == null || boxId.isEmpty || _forbiddenScopes.contains(boxId)) return;
          final boxName = (box['Name'] as String?)?.trim() ?? '';
          final boxArt = _mapper.image(box, 'Logo');
          _collectionArtwork[boxId] = boxArt;
          try {
            final members = await _all({
              'ParentId': boxId,
              'Recursive': false,
              'IncludeItemTypes': 'Movie,Series',
              'Fields': 'ProductionYear,SortName',
            });
            for (final m in members) {
              final mid = m['Id']?.toString();
              if (mid != null && mid.isNotEmpty) {
                _movieToCollection.putIfAbsent(mid, () => (id: boxId, name: boxName, artwork: boxArt));
              }
            }
          } on EmbyViewFailure {
            _check();
          }
        });
      } on EmbyViewFailure {
        _check();
      }
      _boxsetMembershipLoaded = true;
    }();
    _boxsetMembershipLoad = load;
    try {
      await load;
    } finally {
      if (identical(_boxsetMembershipLoad, load)) _boxsetMembershipLoad = null;
    }
  }

  Future<CollectionMembership?> _resolveCollectionMembership(String itemId, Json raw) async {
    String? boxId;
    String boxName = '';
    ArtworkRef? boxArtwork;
    for (final c in records(raw['Collections'])) {
      final cid = c['Id']?.toString();
      if (cid != null && cid.isNotEmpty && !_forbiddenScopes.contains(cid)) {
        boxId = cid;
        boxName = (c['Name'] as String?)?.trim() ?? '';
        final cached = _movieToCollection[itemId];
        if (cached != null && cached.id == cid) {
          boxArtwork = cached.artwork;
        }
        boxArtwork ??= _collectionArtwork[cid];
        break;
      }
    }
    if (boxId == null) {
      final cached = _movieToCollection[itemId];
      if (cached != null && !_forbiddenScopes.contains(cached.id)) {
        boxId = cached.id;
        boxName = cached.name;
        boxArtwork = cached.artwork ?? _collectionArtwork[cached.id];
      }
    }
    if (boxId == null) {
      await _ensureBoxsetMembershipLoaded();
      final cached = _movieToCollection[itemId];
      if (cached != null && !_forbiddenScopes.contains(cached.id)) {
        boxId = cached.id;
        boxName = cached.name;
        boxArtwork = cached.artwork ?? _collectionArtwork[cached.id];
      }
    }
    if (boxId == null) return null;

    if (boxName.isEmpty || (boxArtwork == null && !_collectionArtwork.containsKey(boxId))) {
      try {
        final box = await _item(boxId);
        if (boxName.isEmpty) {
          boxName = (box['Name'] as String?)?.trim() ?? '';
        }
        final ownArt = _mapper.image(box, 'Logo');
        _collectionArtwork[boxId] = ownArt;
        boxArtwork ??= ownArt;
      } on EmbyViewFailure {
        _check();
      }
    }
    List<Json> children;
    try {
      children = await _all({
        'ParentId': boxId,
        'Recursive': false,
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _fields,
        'EnableUserData': true,
        'EnableImageTypes': 'Primary,Backdrop,Logo,Thumb',
        'SortBy': 'ProductionYear,SortName',
        'SortOrder': 'Ascending,Ascending',
      });
    } on EmbyViewFailure {
      _check();
      return null;
    }
    if (children.isEmpty) return null;
    children.sort(_collectionReleaseOrder);
    _collectionArt[boxId] = children;
    final artwork = boxArtwork;
    for (final c in children) {
      final cid = c['Id']?.toString();
      if (cid != null && cid.isNotEmpty) {
        _movieToCollection[cid] = (id: boxId, name: boxName, artwork: artwork);
      }
    }
    final pos = children.indexWhere((c) => c['Id']?.toString() == itemId);
    if (pos < 0) return null;
    return CollectionMembership(
      id: boxId,
      name: boxName,
      position: pos + 1,
      total: children.length,
      artwork: artwork,
      items: children.map((e) => _card(e)).toList(),
    );
  }

  @override
  Future<CollectionDetail> collection(String collectionId) async {
    final box = await _item(collectionId);
    final children = await _all({
      'ParentId': collectionId,
      'Recursive': false,
      'IncludeItemTypes': 'Movie,Series',
      'Fields': _fields,
      'EnableUserData': true,
      'EnableImageTypes': 'Primary,Backdrop,Logo,Thumb',
      'SortBy': 'ProductionYear,SortName',
      'SortOrder': 'Ascending,Ascending',
    });
    children.sort(_collectionReleaseOrder);
    _collectionArt[collectionId] = children;
    final boxName = (box['Name'] as String?)?.trim() ?? '';
    final ownArt = _mapper.image(box, 'Logo');
    _collectionArtwork[collectionId] = ownArt;
    final artwork = ownArt;
    for (final child in children) {
      final cid = child['Id']?.toString();
      if (cid != null && cid.isNotEmpty) {
        _movieToCollection[cid] = (id: collectionId, name: boxName, artwork: artwork);
      }
    }
    await _prepareBackdrops([box, if (children.isNotEmpty) children.first]);
    if (children.isNotEmpty) _prefetchBackdrops(children);
    final boxCard = _card(box, collection: children);
    final items = <CollectionItem>[
      for (final child in children) () {
        final card = _card(child);
        final userData = child['UserData'] as Map? ?? const {};
        final played = userData['Played'] == true;
        final pos = ticks(userData['PlaybackPositionTicks']);
        final resume = pos != null && pos > Duration.zero
            ? ResumeCard(
                card: card,
                target: _mapper.target(child),
                position: pos,
                duration: ticks(child['RunTimeTicks']),
              )
            : null;
        return CollectionItem(card: card, resume: resume, played: played);
      }(),
    ];
    return CollectionDetail(card: boxCard, rawName: boxName, items: items);
  }

  static DateTime? _parseEmbyUtcDate(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final text = raw.trim();
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return null;
    return parsed.isUtc ? parsed : parsed.toUtc();
  }

  @override
  Future<PersonDetail> person(
    String personId, {
    String? name,
    String? roleHint,
    MediaCard? sourceItem,
  }) async {
    _check();
    Json? rawPerson;
    try {
      final fetched = await _get(
        'item',
        id: personId,
        params: {'Fields': 'Overview,PremiereDate,ProductionLocations,PrimaryImageAspectRatio,ImageTags'},
      );
      if (fetched is Map) rawPerson = fetched.cast<String, dynamic>();
    } on EmbyViewFailure {
      _check();
    }
    final fallbackName = (rawPerson?['Name'] as String?)?.trim() ?? name?.trim() ?? '';
    if ((rawPerson == null ||
            (rawPerson['Overview'] as String?)?.trim().isEmpty != false &&
                rawPerson['PremiereDate'] == null) &&
        fallbackName.isNotEmpty) {
      try {
        final byName = await _get(
          'person',
          id: fallbackName,
          params: {'Fields': 'Overview,PremiereDate,ProductionLocations,PrimaryImageAspectRatio,ImageTags'},
        );
        if (byName is Map) {
          final merged = byName.cast<String, dynamic>();
          rawPerson = rawPerson == null ? merged : {...merged, ...rawPerson, if ((rawPerson['Overview'] as String?)?.trim().isEmpty != false) 'Overview': merged['Overview'], if (rawPerson['PremiereDate'] == null) 'PremiereDate': merged['PremiereDate'], if (rawPerson['ProductionLocations'] == null) 'ProductionLocations': merged['ProductionLocations']};
        }
      } on EmbyViewFailure {
        _check();
      }
    }

    List<Json> workRows = const [];
    try {
      workRows = await _all({
        'PersonIds': personId,
        'Recursive': true,
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _fields,
        'EnableUserData': true,
        'EnableImageTypes': 'Primary,Backdrop,Logo,Thumb',
      });
    } on EmbyViewFailure {
      _check();
    }

    final resolvedName = (rawPerson?['Name'] as String?)?.trim().isNotEmpty == true
        ? (rawPerson!['Name'] as String).trim()
        : (name?.trim() ?? '');

    if (workRows.isNotEmpty) {
      final topRow = ([...workRows]
            ..sort((a, b) => ((b['CommunityRating'] as num?)?.toDouble() ?? 0)
                .compareTo((a['CommunityRating'] as num?)?.toDouble() ?? 0)))
          .first;
      await _prepareBackdrops([topRow]);
      _prefetchBackdrops(workRows);
    }

    const rolePriority = [
      PersonWorkRole.director,
      PersonWorkRole.actor,
      PersonWorkRole.writer,
      PersonWorkRole.producer,
    ];
    final works = <PersonWork>[];
    final seenIds = <String>{};
    for (final row in workRows) {
      final itemId = row['Id']?.toString() ?? '';
      if (itemId.isEmpty || !seenIds.add(itemId)) continue;
      final card = _card(row);
      final credits = records(row['People']).where((p) {
        final pid = p['Id']?.toString() ?? '';
        if (pid == personId) return true;
        if (resolvedName.isNotEmpty &&
            (p['Name'] as String?)?.trim().toLowerCase() == resolvedName.toLowerCase()) {
          return true;
        }
        return false;
      }).toList();
      final roles = <PersonWorkRole>{};
      String? character;
      for (final c in credits) {
        final parsedRole = parsePersonWorkRole(c['Type'] as String?);
        if (parsedRole != null) roles.add(parsedRole);
        if (parsedRole == PersonWorkRole.actor && (character == null || character.isEmpty)) {
          final roleText = (c['Role'] as String?)?.trim();
          if (roleText != null && roleText.isNotEmpty) character = roleText;
        }
      }
      final fallbackRole = parsePersonWorkRole(roleHint) ?? PersonWorkRole.actor;
      if (roles.isEmpty) roles.add(fallbackRole);
      final primary = rolePriority.firstWhere((r) => roles.contains(r), orElse: () => roles.first);
      works.add(PersonWork(card: card, role: primary, roles: Set.unmodifiable(roles), character: character));
    }

    if (works.isEmpty && sourceItem != null) {
      final fallbackRole = parsePersonWorkRole(roleHint) ?? PersonWorkRole.actor;
      works.add(PersonWork(card: sourceItem, role: fallbackRole, roles: {fallbackRole}));
    }

    final locations = (rawPerson?['ProductionLocations'] as List?)
        ?.whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final overview = (rawPerson?['Overview'] as String?)?.trim();
    ArtworkRef? portrait;
    if (rawPerson != null) {
      portrait = _mapper.image(rawPerson, 'Primary');
    }

    return PersonDetail(
      id: personId,
      name: resolvedName,
      primaryRole: roleHint ?? (rawPerson?['Role'] as String?) ?? (rawPerson?['Type'] as String?),
      portrait: portrait,
      birthDateUtc: _parseEmbyUtcDate(rawPerson?['PremiereDate']),
      birthPlace: locations?.firstOrNull,
      overview: overview == null || overview.isEmpty ? null : overview,
      works: List.unmodifiable(works),
      favorite: rawPerson == null ? null : (rawPerson['UserData'] as Map?)?['IsFavorite'] == true,
    );
  }

  @override
  Future<List<PersonCredit>> favoritePeople() async {
    _check();
    final rows = await _all({
      'Recursive': true,
      'IncludeItemTypes': 'Person',
      'Filters': 'IsFavorite',
      'SortBy': 'SortName',
      'SortOrder': 'Ascending',
      'Fields': 'PrimaryImageAspectRatio',
      'EnableImageTypes': 'Primary',
    });
    final seen = <String>{};
    final people = <(String, PersonCredit)>[];
    for (final row in rows) {
      final id = row['Id']?.toString() ?? '';
      final name = (row['Name'] as String?)?.trim() ?? '';
      if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
      people.add((
        TitleKey(name, _transliterate).sort,
        PersonCredit(id: id, name: name, role: '', avatar: _mapper.image(row, 'Primary')),
      ));
    }
    // The server orders Chinese names by code point; readers expect pinyin.
    people.sort((a, b) {
      final order = a.$1.compareTo(b.$1);
      return order != 0 ? order : a.$2.name.compareTo(b.$2.name);
    });
    return List.unmodifiable([for (final p in people) p.$2]);
  }

  @override
  Future<MediaVersionOptions> versionOptions(String itemId) async {
    final raw = (await _get('item', id: itemId, params: {
      'Fields': 'MediaSources,MediaStreams,Path',
    }) as Map).cast<String, dynamic>();
    await _ensureVersionPicksLoaded();
    _check();
    return (
      versions: _mapper.versions(raw),
      rememberedVersionId: _versionPicks?[itemId],
      lastVersionTaste: _lastVersionTaste,
    );
  }

  @override
  Future<MediaDetail> detail(String itemId) async {
    final raw = await _withEpisodeRuntime(await _item(itemId));
    await _ensureVersionPicksLoaded();
    List<Json> children = [];
    if (raw['Type'] == 'BoxSet') {
      children = await _all({
        'ParentId': itemId,
        'Recursive': false,
        'IncludeItemTypes': 'Movie,Series',
        'Fields': _fields,
        'SortBy': 'ProductionYear,SortName',
        'SortOrder': 'Ascending,Ascending',
      });
    }
    if (raw['Type'] == 'BoxSet') {
      children.sort(_collectionReleaseOrder);
      _collectionArt[itemId] = children;
    }
    Json? series;
    if (raw['Type'] == 'Episode' &&
        raw['SeriesId'] is String &&
        (raw['SeriesName'] == null ||
            raw['ParentLogoItemId'] != raw['SeriesId'] ||
            raw['ParentLogoImageTag'] == null)) {
      try {
        series = await _item(raw['SeriesId'] as String);
      } on EmbyViewFailure {
        _check();
        // The episode can still supply its own season, number and series name.
      }
    }
    await _prepareBackdrops([raw], parent: series);
    if (children.isNotEmpty) _prefetchBackdrops(children);
    final card = _card(raw, parent: series, collection: children);
    Json? playable = raw['Type'] == 'Movie' || raw['Type'] == 'Episode' ? raw : null;
    if (raw['Type'] == 'Series') {
      playable = await _seriesNextUp(itemId);
      playable ??=
          (await _all({'Fields': _fields}, resource: 'episodes', id: itemId)
                ..sort(_episodeOrder))
              .firstOrNull;
    }
    final CollectionMembership? collection = raw['Type'] == 'Movie'
        ? await _resolveCollectionMembership(itemId, raw)
        : null;
    final position = playable == null ? null : ticks((playable['UserData'] as Map?)?['PlaybackPositionTicks']);
    final sources = records(raw['MediaSources']);
    final streams = records(sources.firstOrNull?['MediaStreams'] ?? raw['MediaStreams']);
    final versions = _mapper.versions(raw);
    return MediaDetail(
      card: card,
      tagline: (raw['Taglines'] as List?)?.whereType<String>().firstOrNull,
      studios: records(raw['Studios']).map((e) => e['Name'].toString()).toList(),
      genreRefs: _genreRefs(raw['GenreItems']),
      studioRefs: _mapper.namedRefs(raw['Studios']),
      externalLinks: _mapper.externalLinks(raw['ExternalUrls']),
      streams: _mapper.streamDetails(streams),
      episodeCount: raw['Type'] == 'Series'
          ? await _count({'ParentId': itemId, 'Recursive': true, 'IncludeItemTypes': 'Episode'})
          : null,
      playTarget: playable == null ? null : _mapper.target(playable),
      resume: playable == null || (raw['Type'] != 'Series' && (position == null || position <= Duration.zero))
          ? null
          : ResumeCard(
              card: raw['Type'] == 'Series' ? _card(playable, parent: raw) : card,
              target: _mapper.target(playable),
              position: position ?? Duration.zero,
              duration: ticks(playable['RunTimeTicks']),
            ),
      embeddedSubtitleLanguages: streams
          .where((s) => s['Type'] == 'Subtitle' && s['IsExternal'] == false)
          .map((s) => s['Language'])
          .whereType<String>()
          .toSet()
          .toList(),
      collectionItems: children.map((e) => _card(e)).toList(),
      collection: collection,
      versions: versions,
      rememberedVersionId: _versionPicks?[itemId],
      lastVersionTaste: _lastVersionTaste,
    );
  }

  int _episodeOrder(Json a, Json b) {
    final season = (integer(a['ParentIndexNumber']) ?? 0).compareTo(integer(b['ParentIndexNumber']) ?? 0);
    return season != 0 ? season : (integer(a['IndexNumber']) ?? 0).compareTo(integer(b['IndexNumber']) ?? 0);
  }

  /// The item DTOs can omit runtime even with Fields=RunTimeTicks. PlaybackInfo
  /// exposes it on the same episode's media source; never use a series duration.
  int? _episodeRuntimeTicks(dynamic value) {
    final ticks = value is num && value.isFinite
        ? value.toInt()
        : value is String
        ? int.tryParse(value)
        : null;
    return ticks != null && ticks > 0 ? ticks : null;
  }

  Future<Json> _withEpisodeRuntime(Json item) async {
    if (item['Type'] != 'Episode') return item;
    final known = _episodeRuntimeTicks(item['RunTimeTicks']);
    if (known != null) return {...item, 'RunTimeTicks': known};
    final id = item['Id']?.toString();
    final source = records(item['MediaSources'])
        .where((s) => s['Id'] != null && (s['ItemId'] == null || s['ItemId'].toString() == id))
        .firstOrNull;
    if (id == null) return item;
    int? runtime = _episodeRuntimeTicks(source?['RunTimeTicks']);
    if (runtime == null || runtime <= 0) {
      final sourceId = source?['Id']?.toString() ?? '';
      final key = (id, sourceId);
      final load = _episodeRuntimeLoads[key] ??= _boundedRequest(() async {
        _check();
        final metadata = await (_playbackMetadata?.call(id, sourceId) ?? _getPlaybackMetadata(id, sourceId));
        _check();
        final selected = records(metadata['MediaSources'])
            .where(
              (s) =>
                  (sourceId.isEmpty || s['Id']?.toString() == sourceId) &&
                  (s['ItemId'] == null || s['ItemId'].toString() == id),
            )
            .firstOrNull;
        return _episodeRuntimeTicks(selected?['RunTimeTicks']);
      });
      try {
        runtime = await load;
        _check();
        if (runtime == null && identical(_episodeRuntimeLoads[key], load)) _episodeRuntimeLoads.remove(key);
      } on DioException catch (e) {
        if (identical(_episodeRuntimeLoads[key], load)) _episodeRuntimeLoads.remove(key);
        if (e.response?.statusCode == 401) dispose();
        _check();
      } on EmbyViewFailure {
        if (identical(_episodeRuntimeLoads[key], load)) _episodeRuntimeLoads.remove(key);
        _check();
      }
      if (_episodeRuntimeLoads.length > 64) _episodeRuntimeLoads.remove(_episodeRuntimeLoads.keys.first);
    }
    return runtime != null && runtime > 0 ? {...item, 'RunTimeTicks': runtime} : item;
  }

  Future<Json> _getPlaybackMetadata(String id, String sourceId) async {
    // The shared playback API retries POST with AutoOpenLiveStream=true. Browse
    // enrichment must instead remain a GET with stream opening disabled.
    final dio = Dio(
      BaseOptions(followRedirects: false, connectTimeout: _requestTimeout, receiveTimeout: _requestTimeout),
    );
    configureServerDio(dio);
    try {
      final response = await dio.get<dynamic>(
        '${_client.baseUrl.replaceFirst(RegExp(r'/+$'), '')}/Items/${Uri.encodeComponent(id)}/PlaybackInfo',
        queryParameters: {
          'UserId': _user,
          if (sourceId.isNotEmpty) 'MediaSourceId': sourceId,
          'IsPlayback': false,
          'AutoOpenLiveStream': false,
        },
        options: Options(headers: {'X-Emby-Token': _token}),
        cancelToken: _cancel,
      );
      return response.data is Map ? (response.data as Map).cast<String, dynamic>() : <String, dynamic>{};
    } finally {
      dio.close(force: true);
    }
  }

  Future<Json?> _seriesNextUp(String seriesId, {bool includeRuntime = true}) async {
    final next = itemRecords(
      await _get('nextUp', params: {'SeriesId': seriesId, 'EnableResumable': true, 'Limit': 1, 'Fields': _fields}),
    ).firstOrNull;
    if (next == null || !includeRuntime) return next;
    Json? item;
    if (_episodeRuntimeTicks(next['RunTimeTicks']) == null) {
      try {
        item = await _item(next['Id'].toString(), mediaSourceId: _episodeSourceId(next));
      } on EmbyViewFailure {
        _check();
      }
    }
    var episode = _resumeEpisode(next, item);
    if (_episodeRuntimeTicks(episode['RunTimeTicks']) == null) {
      try {
        final rows = await _all(
          {'Season': ?next['ParentIndexNumber'], 'Fields': _fields, 'EnableUserData': true},
          resource: 'episodes',
          id: seriesId,
        );
        episode = _resumeEpisode(episode, rows.where((e) => e['Id'] == next['Id']).firstOrNull);
      } on EmbyViewFailure {
        _check();
      }
    }
    return _withEpisodeRuntime(episode);
  }

  String? _episodeSourceId(Json item) =>
      records(item['MediaSources'])
          .where((s) => s['ItemId'] == null || s['ItemId'].toString() == item['Id'].toString())
          .firstOrNull?['Id']
          ?.toString();

  Json _resumeEpisode(Json next, Json? item) {
    if (item == null || item['Id'] != next['Id']) return next;
    final result = {...item, ...next};
    final source = _episodeSourceId(next), itemSource = _episodeSourceId(item);
    if (source == null && itemSource != null) result['MediaSources'] = item['MediaSources'];
    if (_episodeRuntimeTicks(next['RunTimeTicks']) == null) {
      final runtime = source == null || source == itemSource ? _episodeRuntimeTicks(item['RunTimeTicks']) : null;
      if (runtime == null) {
        result.remove('RunTimeTicks');
      } else {
        result['RunTimeTicks'] = runtime;
      }
    }
    return result;
  }

  // Emby folds duplicate shows independently for seasons, NextUp and episodes.
  // The scoped NextUp row owns both the identity and UserData for its slot.
  // Merge metadata only for the same Id; another version keeps its own runtime.
  List<Json> _alignNextUp(List<Json> rows, Json? nextUp) {
    if (nextUp == null) return rows;
    var index = rows.indexWhere((e) => e['Id'] == nextUp['Id']);
    if (index < 0 && nextUp['ParentIndexNumber'] != null && nextUp['IndexNumber'] != null) {
      final matches = rows.indexed
          .where(
            (entry) =>
                entry.$2['ParentIndexNumber'] == nextUp['ParentIndexNumber'] &&
                entry.$2['IndexNumber'] == nextUp['IndexNumber'],
          )
          .toList();
      if (matches.length == 1) index = matches.single.$1;
    }
    if (index >= 0) {
      final aligned = _resumeEpisode(nextUp, rows[index]);
      final runtime = _episodeRuntimeTicks(nextUp['RunTimeTicks']);
      if (runtime == null) {
        aligned.remove('RunTimeTicks');
      } else {
        aligned['RunTimeTicks'] = runtime;
      }
      rows[index] = aligned;
    }
    return rows;
  }

  Future<List<Json>> _seriesEpisodeRows(String seriesId, {String? seasonId, String fields = _fields}) async {
    final rows = await _all(
      {'SeasonId': ?seasonId, 'Fields': fields, 'EnableUserData': true},
      resource: 'episodes',
      id: seriesId,
    );
    try {
      _alignNextUp(rows, await _seriesNextUp(seriesId, includeRuntime: fields.split(',').contains('RunTimeTicks')));
    } on EmbyViewFailure {
      _check(); // An optional NextUp failure must not hide a readable season.
    }
    return rows..sort(_episodeOrder);
  }

  bool _inSeason(Json episode, Json season) =>
      episode['SeasonId'] == season['Id'] ||
      (season['IndexNumber'] != null && episode['ParentIndexNumber'] == season['IndexNumber']);

  SeasonSummary _season(Json raw, Json series, List<Json> episodes) {
    final count = episodes.length;
    final user = raw['UserData'] as Map?;
    final unplayed = integer(user?['UnplayedItemCount']);
    // Prefer the same episode UserData used by the cards. Only fall back to
    // a season aggregate when individual flags are absent and identity agrees.
    final aliased = episodes.any(
      (e) =>
          (e['SeasonId'] != null && e['SeasonId'] != raw['Id']) ||
          (e['SeriesId'] != null && raw['SeriesId'] != null && e['SeriesId'] != raw['SeriesId']),
    );
    final episodeFlags = episodes.any((e) => (e['UserData'] as Map?)?.containsKey('Played') == true);
    final played = aliased || episodeFlags || (unplayed == null && user?['Played'] != true)
        ? episodes.where((e) => (e['UserData'] as Map?)?['Played'] == true).length
        : unplayed != null
        ? count - unplayed
        : count;
    return SeasonSummary(
      id: raw['Id'].toString(),
      name: raw['Name'] as String? ?? '',
      number: integer(raw['IndexNumber']),
      total: count,
      playedCount: played.clamp(0, count),
      art: _mapper.image(raw, 'Primary') ?? _mapper.image(series, 'Primary'),
    );
  }

  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async {
    final series = await _item(seriesId);
    final rows = itemRecords(await _get('seasons', id: seriesId, params: {'Fields': _fields, 'EnableUserData': true}))
      ..sort((a, b) => (integer(a['IndexNumber']) ?? 0).compareTo(integer(b['IndexNumber']) ?? 0));
    final episodes = await _seriesEpisodeRows(
      seriesId,
      fields: 'SeasonId,SeriesId,UserData',
    );
    return [for (final s in rows) _season(s, series, episodes.where((e) => _inSeason(e, s)).toList())];
  }

  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async {
    final series = await _item(seriesId);
    final seasons = itemRecords(
      await _get('seasons', id: seriesId, params: {'Fields': _fields, 'EnableUserData': true}),
    );
    final season = seasons.where((s) => s['Id'] == seasonId).firstOrNull;
    if (season == null) {
      throw const EmbyViewFailure('这一季已不可用', code: 'season_missing');
    }
    await _prepareBackdrops([series]);
    final rows = await _seriesEpisodeRows(seriesId, seasonId: seasonId);
    final cards = [
      for (final e in rows)
        EpisodeCard(
          card: _card(e, parent: series),
          episodeNumber: integer(e['IndexNumber']),
          played: (e['UserData'] as Map?)?['Played'] as bool?,
          resumePosition: ticks((e['UserData'] as Map?)?['PlaybackPositionTicks']),
          still: _mapper.still(e, series),
          bitrateBps: _episodeBitrate(e),
        ),
    ];
    final summary = _season(season, series, rows);
    return SeasonEpisodes(season: summary, episodes: cards, playedCount: summary.playedCount);
  }

  int? _episodeBitrate(Json item) {
    final bitrate = integer(item['Bitrate']);
    if (bitrate != null && bitrate > 0) return bitrate;
    final sourceBitrate = integer(records(item['MediaSources']).firstOrNull?['Bitrate']);
    return sourceBitrate != null && sourceBitrate > 0 ? sourceBitrate : null;
  }

  /// Emby 4.10.3 ignores AdjacentTo on Shows/{id}/Episodes. Its tested
  /// bounded alternative is StartItemId + Limit=2 in each explicit sort order.
  /// Known browse/detail context avoids a metadata read; cold IDs need one.
  /// Futures coalesce per episode within this server/user-owned facade.
  @override
  Future<AdjacentEpisodes> adjacentEpisodes(String episodeId) async {
    _check();
    if (episodeId.isEmpty) throw ArgumentError.value(episodeId, 'episodeId');
    final cached = _adjacentCache[episodeId];
    if (cached != null) {
      final value = await cached;
      _check();
      return value;
    }
    final future = _loadAdjacentEpisodes(episodeId);
    if (_adjacentCache.length >= 64) _adjacentCache.remove(_adjacentCache.keys.first);
    _adjacentCache[episodeId] = future;
    try {
      final value = await future;
      _check();
      return value;
    } catch (_) {
      if (identical(_adjacentCache[episodeId], future)) _adjacentCache.remove(episodeId);
      rethrow;
    }
  }

  Future<AdjacentEpisodes> _loadAdjacentEpisodes(String episodeId) async {
    var seriesId = _episodeSeries[episodeId];
    if (seriesId == null) {
      final current = await _item(episodeId);
      if (current['Type'] != 'Episode') {
        throw const EmbyViewFailure('这一条目不是剧集', code: 'not_episode');
      }
      seriesId = _episodeSeries[episodeId];
    }
    if (seriesId == null) {
      throw const EmbyViewFailure('这一集缺少所属剧集信息', code: 'episode_series_missing');
    }
    Future<List<Json>> window(String order) async => itemRecords(await _get('episodes', id: seriesId,
      params: {'StartItemId': episodeId, 'Limit': 2, 'SortBy': 'ParentIndexNumber,IndexNumber',
        'SortOrder': order, 'EnableTotalRecordCount': false, 'EnableUserData': false,
        'Fields': 'SeriesId,SeasonId,ParentIndexNumber,IndexNumber,RunTimeTicks'}));
    // Both directions must succeed. A missing or ignored StartItemId must
    // never masquerade as a known last episode or choose another series.
    final windows = await Future.wait([window('Ascending'), window('Descending')]);
    _check();
    for (final rows in windows) {
      if (rows.isEmpty || rows.length > 2 || rows.first['Id']?.toString() != episodeId ||
          rows.any((r) => r['Type'] != 'Episode' || r['SeriesId']?.toString() != seriesId) ||
          rows.map((r) => r['Id']?.toString()).toSet().length != rows.length) {
        throw const EmbyViewFailure('服务器未返回这一集的相邻剧集', code: 'adjacent_invalid');
      }
    }
    return AdjacentEpisodes(current: _card(windows[0].first),
      previous: windows[1].length > 1 ? _card(windows[1][1]) : null,
      next: windows[0].length > 1 ? _card(windows[0][1]) : null);
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async => [
    for (final p in records((await _item(itemId))['People']))
      PersonCredit(
        id: p['Id'].toString(),
        name: p['Name'] as String? ?? '',
        role: p['Type'] as String? ?? '',
        character: p['Role'] as String?,
        avatar: _mapper.image({
          ...p,
          'ImageTags': {'Primary': p['PrimaryImageTag']},
        }, 'Primary'),
      ),
  ];

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async {
    _pageBounds(0, limit);
    return _cards(itemRecords(await _get('similar', id: itemId, params: {'Limit': limit, 'Fields': _fields})));
  }

  @override
  Future<MediaQuality?> quality(String itemId) async => _mapper.quality(await _item(itemId));

  @override
  Future<List<ChapterMark>> chapters(String itemId, {String? mediaSourceId}) async {
    final raw = await _item(itemId, mediaSourceId: mediaSourceId);
    final rawChapters = records(raw['Chapters']);
    return [
      for (var i = 0; i < rawChapters.length; i++)
        if (ticks(rawChapters[i]['StartPositionTicks']) case final start?)
          ChapterMark(
            start: start,
            name: rawChapters[i]['Name'] as String?,
            index: i,
            thumbnail: _mapper.chapterImage(
              itemId,
              i,
              rawChapters[i]['ImageTag'] as String?,
            ),
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  @override
  Future<ThemeMedia> themeMedia(String itemId) async {
    final raw = await _get('theme', id: itemId, params: {'InheritFromParent': true}) as Map;
    final songs = itemRecords(raw['ThemeSongsResult'])
        .map((e) => _mapper.preview({...e, 'MediaType': 'Audio'}))
        .toList();
    final videos = itemRecords(raw['ThemeVideosResult'])
        .where(
          (e) =>
              e['Id'] is String &&
              (e['Id'] as String).isNotEmpty &&
              (e['RunTimeTicks'] == null || (integer(e['RunTimeTicks']) ?? 0) > 0),
        )
        .toList();
    final trailers = itemRecords(await _get('trailers', id: itemId));
    // Only local/server-indexed trailers are playable capabilities; web URLs aren't embedded.
    return ThemeMedia(
      songs: songs,
      backgroundVideo: videos.isEmpty ? null : _mapper.preview(videos.first),
      trailer: trailers.isEmpty ? null : _mapper.preview(trailers.first),
    );
  }

  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async {
    final rows = await _all({'Fields': _fields}, resource: 'episodes', id: seriesId);
    final resumable = (await _all({
      'MediaTypes': 'Video',
      'Fields': 'SeriesId',
    }, resource: 'resume')).where((e) => e['SeriesId'] == seriesId).map((e) => e['Id'].toString()).toSet();
    final stills = <SafeEpisodeStill>[];
    for (final e in rows) {
      final user = e['UserData'] as Map? ?? const {};
      if (user['Played'] != true && !resumable.contains(e['Id'].toString())) {
        continue;
      }
      final image = _mapper.image(e, 'Primary');
      if (image != null) {
        final seasonName = (e['SeasonName'] as String?)?.trim();
        stills.add(
          SafeEpisodeStill(
            image: image,
            seasonNumber: integer(e['ParentIndexNumber']),
            episodeNumber: integer(e['IndexNumber']),
            seasonName: seasonName == null || seasonName.isEmpty ? null : seasonName,
          ),
        );
      }
    }
    return stills.length < 3 ? [] : stills;
  }

  void _pageBounds(int offset, int limit) {
    if (offset < 0 || limit < 1 || limit > 500) {
      throw const EmbyViewFailure('分页范围无效', code: 'invalid_page');
    }
  }

  @override
  Future<Page<ResumeCard>> continueWatching({String? zoneId, int offset = 0, int limit = 20}) =>
      _continueWatchingInternal(zoneId: zoneId, offset: offset, limit: limit, awaitBackdrops: false);

  Future<Page<ResumeCard>> _continueWatchingInternal({
    String? zoneId,
    int offset = 0,
    int limit = 20,
    bool awaitBackdrops = false,
  }) async {
    _pageBounds(offset, limit);
    Json? scope;
    if (zoneId != null) scope = await _params(_query(WallScope.zone(zoneId)));
    final params = <String, dynamic>{'MediaTypes': 'Video', 'Fields': _cardFields};
    if (scope?['ParentId'] != null) params['ParentId'] = scope!['ParentId'];
    final custom = scope != null && scope['ParentId'] == null;
    List<Json> rows;
    int total;
    if (custom) {
      final allowed = (await _all({...scope, 'Fields': 'Id,SeriesId'})).map((e) => e['Id'].toString()).toSet();
      final all = (await _all(
        params,
        resource: 'resume',
      )).where((e) => allowed.contains(e['Id'].toString()) || allowed.contains(e['SeriesId'])).toList();
      total = all.length;
      rows = all.skip(offset).take(limit).toList();
    } else {
      final raw = await _get(
        'resume',
        params: {...params, 'StartIndex': offset, 'Limit': limit, 'EnableTotalRecordCount': true},
      );
      rows = itemRecords(raw);
      total = integer((raw as Map)['TotalRecordCount']) ?? rows.length;
    }
    final seriesIds = rows
        .where((e) => e['Type'] == 'Episode' && e['SeriesId'] != null)
        .map((e) => e['SeriesId'].toString())
        .toSet()
        .toList();
    final series = seriesIds.isEmpty
        ? const <String, Json>{}
        : {for (final s in await _byIds(seriesIds)) s['Id'].toString(): s};
    final backdropTargets = [for (final e in rows) series[e['SeriesId']] ?? e];
    if (awaitBackdrops) {
      await _prepareBackdrops(backdropTargets);
    } else {
      await _backdrops.ensureLoaded();
      _prefetchBackdrops(backdropTargets);
    }
    final cards = [
      for (final e in rows)
        ResumeCard(
          card: _card(series[e['SeriesId']] ?? e),
          episode: e['Type'] == 'Episode' ? _card(e, parent: series[e['SeriesId']]) : null,
          target: _mapper.target(e),
          position: ticks((e['UserData'] as Map?)?['PlaybackPositionTicks']) ?? Duration.zero,
          duration: ticks(e['RunTimeTicks']),
        ),
    ];
    return Page(items: cards, total: total, nextOffset: offset + rows.length < total ? offset + rows.length : null);
  }

  Future<List<_IndexItem>> _searchScope(String? zoneId) async {
    final catalog = await _catalog(refresh: true);
    if (zoneId == null) return catalog;
    final params = await _params(_query(WallScope.zone(zoneId)));
    final ids = (await _all({...params, 'Fields': 'Id'})).map((r) => r['Id'].toString()).toSet();
    return catalog.where((e) => ids.contains(e.id)).toList();
  }

  /// Optional search shortcuts, independent of existing shelves and history.
  /// Emby does not support ItemCounts on /Genres. Fetch lightweight item
  /// metadata once, counting each item only once per normalized genre.
  @override
  Future<List<SearchGenreTile>> searchGenres({String? zoneId}) async {
    try {
      final scope = zoneId == null ? null : WallScope.zone(zoneId);
      final base = scope == null
          ? <String, dynamic>{'Recursive': true, 'IncludeItemTypes': 'Movie,Series,BoxSet'}
          : await _params(_query(scope, sort: WallSort.score));
      final lockedIds = base['GenreIds']?.toString().split(',');
      final rows = itemRecords(await _get('genres', params: {
        if (base['ParentId'] != null) 'ParentId': base['ParentId'],
        'Recursive': true,
        'IncludeItemTypes': base['IncludeItemTypes'],
        'Fields': 'PrimaryImageAspectRatio',
      }));
      final grouped = <String, Set<String>>{};
      final labelsById = <String, String>{};
      final genreRows = <String, List<Json>>{};
      for (final row in rows) {
        final id = row['Id']?.toString();
        final name = (row['Name'] as String? ?? '').trim();
        if (id == null || name.isEmpty || (lockedIds != null && !lockedIds.contains(id))) continue;
        final label = normalizedGenreName(name);
        grouped.putIfAbsent(label, () => {}).add(id);
        labelsById[id] = label;
        genreRows.putIfAbsent(label, () => []).add(row);
      }
      if (grouped.isEmpty) return const [];

      // Deliberately omit Limit: one metadata-only query, not per-genre
      // counts, cover queries or a paginated full card payload.
      final response = await _get('items', params: {
        ...base,
        'Fields': 'Genres,GenreItems,PrimaryImageAspectRatio,ParentBackdropItemId,ParentBackdropImageTags',
        'EnableUserData': false,
        'EnableImageTypes': 'Primary,Backdrop,Thumb',
        'SortBy': 'CommunityRating,SortName',
        'SortOrder': 'Descending,Ascending',
        'EnableTotalRecordCount': true,
      });
      final items = itemRecords(response);
      // Do not present partial counts if a server caps unbounded responses.
      final total = response is Map ? integer(response['TotalRecordCount']) : null;
      if (total != null && items.length < total) return const [];
      final itemIdsByLabel = <String, Set<String>>{};
      final itemsByLabel = <String, List<Json>>{};
      for (final item in items) {
        final id = item['Id']?.toString();
        if (id == null) continue;
        final labels = {
          for (final ref in _mapper.namedRefs(item['GenreItems']))
            if (labelsById[ref.id] case final label?) label,
        };
        for (final label in labels) {
          if (itemIdsByLabel.putIfAbsent(label, () => {}).add(id)) {
            itemsByLabel.putIfAbsent(label, () => []).add(item);
          }
        }
      }
      final ranked = itemIdsByLabel.keys.toList()
        ..sort((a, b) {
          final byCount = itemIdsByLabel[b]!.length.compareTo(itemIdsByLabel[a]!.length);
          return byCount != 0 ? byCount : a.compareTo(b);
        });
      await _backdrops.ensureLoaded();
      _check();
      final top = ranked.take(8).toList();
      // Genre-owned images can be generated from the same movie even when
      // their IDs and tags differ. Prefer actual item covers, which allow us
      // to identify shared candidates from the same batch (including an
      // inherited backdrop from a common series).
      final itemArt = <String, ArtworkRef?>{};
      Iterable<ArtworkRef> candidates(String label) sync* {
        final seen = <String>{};
        for (final row in itemsByLabel[label]!) {
          final art = itemArt.putIfAbsent(
            row['Id'].toString(),
            () => _representativeArt(_mapper.artwork(row)),
          );
          if (art != null && seen.add(art.id)) yield art;
        }
      }

      final selected = <String, ArtworkRef>{};
      final ownerByArt = <String, String>{};
      void assign(String label, ArtworkRef art) {
        selected[label] = art;
        ownerByArt[art.id] = label;
      }

      // Prefer the first unused representative in the existing score order.
      // If a genre has only occupied representatives, move an earlier genre
      // to another candidate if possible rather than needlessly repeating.
      bool selectUnique(String label, Set<String> visited) {
        if (!visited.add(label)) return false;
        for (final art in candidates(label)) {
          if (!ownerByArt.containsKey(art.id)) {
            assign(label, art);
            return true;
          }
        }
        for (final art in candidates(label)) {
          final owner = ownerByArt[art.id]!;
          if (owner != label && selectUnique(owner, visited)) {
            assign(label, art);
            return true;
          }
        }
        return false;
      }

      for (final label in top) {
        selectUnique(label, <String>{});
      }
      // Only when no distinct item cover is possible, try the genre's own
      // image, then fall back to a shared representative or no artwork.
      for (final label in top) {
        if (selected.containsKey(label)) continue;
        final own = genreRows[label]!
            .map((row) => _representativeArt(_mapper.artwork(row)))
            .whereType<ArtworkRef>()
            .firstOrNull;
        final fallback = own ?? candidates(label).firstOrNull;
        if (fallback != null) selected[label] = fallback;
      }
      return List.unmodifiable([
        for (final label in top)
          SearchGenreTile(
            name: label,
            count: itemIdsByLabel[label]!.length,
            art: selected[label],
            query: _query(
              scope ?? WallScope.genre(grouped[label]!.join(','), name: label),
              genre: scope == null ? null : grouped[label]!.join(','),
            ),
          ),
      ]);
    } catch (_) {
      // Genre shortcuts are best effort, never a landing-page error.
      return const [];
    }
  }

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async {
    _check();
    await _restoreIndex();
    final scope = zoneId == null ? null : WallScope.zone(zoneId);
    final shelves = <HomeShelf>[];
    if (scope != null) {
      shelves.add(await _shelf('recommended', '推荐看看', _query(scope, sort: WallSort.score)));
    } else {
      for (final p in (await _preferences()).take(3)) {
        shelves.add(await _shelf(p.id, p.name, _query(WallScope.zone(p.id), sort: WallSort.score)));
      }
    }
    _check();
    return SearchLanding(recentTerms: List.unmodifiable(_recent), shelves: shelves);
  }

  @override
  Future<void> recordSearchTerm(String text) async {
    _check();
    final term = text.trim();
    if (term.isEmpty || term.contains("'")) return;
    await _restoreIndex();
    final prefs = await _storage;
    _check();
    _recent.remove(term);
    _recent.insert(0, term);
    if (_recent.length > 12) _recent.removeLast();
    await prefs.setStringList('$_cacheKey.terms', _recent);
  }

  @override
  Future<SearchResults> search(String text, {String? zoneId, int offset = 0, int limit = 20}) async {
    _pageBounds(offset, limit);
    final term = text.trim();
    if (term.isEmpty) return const SearchResults();
    final index = await _searchScope(zoneId);
    final needle = term.toLowerCase();
    final normalized = TitleKey(term, _transliterate).sort;
    final ranked = <(_IndexItem, int)>[];
    for (final e in index) {
      final name = (e.raw['Name'] as String? ?? '').toLowerCase();
      final original = (e.raw['OriginalTitle'] as String? ?? '').toLowerCase();
      final genres = (e.raw['Genres'] as List? ?? const []).whereType<String>();
      final actors = records(e.raw['People'])
          .where((p) => p['Type'] == 'Actor')
          .map((p) => p['Name'].toString().toLowerCase());
      final score = name == needle || original == needle
          ? 0
          : name.startsWith(needle) || original.startsWith(needle)
          ? 1
          : name.contains(needle) || original.contains(needle)
          ? 2
          : normalized.isNotEmpty && (e.title.initials.startsWith(normalized) || e.title.sort.contains(normalized))
          ? 3
          : genres.any((g) => normalizedGenreName(g).toLowerCase() == normalizedGenreName(term).toLowerCase()) || actors.any((a) => a.contains(needle))
          ? 4
          : null;
      if (score != null) ranked.add((e, score));
    }
    ranked.sort((a, b) {
      final rank = a.$2.compareTo(b.$2);
      return rank != 0 ? rank : a.$1.title.sort.compareTo(b.$1.title.sort);
    });
    _check();
    final best = ranked.firstOrNull?.$1;
    final page = ranked.skip(offset).take(limit).map((r) => r.$1).toList();
    final ids = {if (best != null) best.id, ...page.map((e) => e.id)}.toList();
    final fetched = await _byIds(ids);
    if (best != null) {
      final bestRow = fetched.where((r) => r['Id'].toString() == best.id).firstOrNull;
      if (bestRow != null) await _prepareBackdrops([bestRow]);
    }
    final cards = {for (final card in await _cards(fetched)) card.id: card};
    final views = await _views();
    final groups = <SearchGroup>[];
    for (final v in views) {
      final library = v['Id'].toString();
      final all = ranked.where((r) => r.$1.library == library && r.$1.id != best?.id).toList();
      if (all.isEmpty) continue;
      final visible = page
          .where((e) => e.library == library && e.id != best?.id)
          .map((e) => cards[e.id])
          .whereType<MediaCard>()
          .toList();
      groups.add(
        SearchGroup(
          libraryId: library,
          name: v['Name'] as String? ?? '',
          items: visible,
          total: all.length,
          nextOffset: offset + page.length < ranked.length ? offset + page.length : null,
        ),
      );
    }
    return SearchResults(
      bestMatch: best == null ? null : cards[best.id],
      groups: groups,
      total: ranked.length,
      nextOffset: offset + page.length < ranked.length ? offset + page.length : null,
    );
  }
}

class _IndexItem {
  _IndexItem(this.raw, this.library, Transliterate transliterate)
    : title = TitleKey(raw['Name'] as String? ?? '', transliterate);
  final Json raw;
  final String library;
  final TitleKey title;
  String get id => raw['Id'].toString();
}

class _Wall implements OrderedWallListing {
  _Wall(this.owner, this.query, this.params, this.ids, this.revision, this.info);
  final EmbyMediaData owner;
  final WallQuery query;
  final Json params;
  final List<String>? ids;
  final int revision;
  @override
  final WallInfo info;

  @override
  int? indexOf(String itemId) {
    final index = ids?.indexOf(itemId) ?? -1;
    return index < 0 ? null : index;
  }

  Future<({List<Json> rows, int? nextOffset})> _rawPage({required int offset, required int limit}) async {
    owner._pageBounds(offset, limit);
    await owner._validateWall(this);
    if (offset >= info.total) return (rows: const <Json>[], nextOffset: null);
    final requested = ids?.skip(offset).take(limit).toList();
    final response = requested == null
        ? await owner._get(
            'items',
            params: {...params, 'StartIndex': offset, 'Limit': limit, 'EnableTotalRecordCount': true},
          )
        : null;
    final rows = requested == null ? itemRecords(response) : await owner._byIds(requested, wallScope: params);
    await owner._validateWall(this);
    if (requested != null && rows.length != requested.length ||
        response is Map &&
            integer(response['TotalRecordCount']) != null &&
            integer(response['TotalRecordCount']) != info.total) {
      owner._invalidateBrowse();
      throw const EmbyViewFailure('片库条目已变化，请重新打开海报墙', retryable: true, code: 'wall_changed');
    }
    return (
      rows: rows,
      nextOffset: rows.isNotEmpty && offset + rows.length < info.total ? offset + rows.length : null,
    );
  }

  @override
  Future<Page<MediaCard>> page({required int offset, required int limit}) async {
    final result = await _rawPage(offset: offset, limit: limit);
    final cards = await owner._cards(result.rows, library: params['ParentId'] as String?);
    await owner._validateWall(this);
    return Page(
      items: cards,
      total: info.total,
      nextOffset: result.nextOffset,
    );
  }
}
