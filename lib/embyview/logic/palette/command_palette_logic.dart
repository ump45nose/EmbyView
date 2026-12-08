import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';

typedef CommandPaletteHit = ({MediaCard card, String? groupName});

final class CommandPaletteState {
  const CommandPaletteState({
    this.resumeItems = const [],
    this.fetchedZones = const [],
    this.movieHits = const [],
    this.searchPending = false,
  });

  final List<ResumeCard> resumeItems;
  final List<ZoneTile> fetchedZones;
  final List<CommandPaletteHit> movieHits;
  final bool searchPending;

  CommandPaletteState copyWith({
    List<ResumeCard>? resumeItems,
    List<ZoneTile>? fetchedZones,
    List<CommandPaletteHit>? movieHits,
    bool? searchPending,
  }) => CommandPaletteState(
    resumeItems: resumeItems ?? this.resumeItems,
    fetchedZones: fetchedZones ?? this.fetchedZones,
    movieHits: movieHits ?? this.movieHits,
    searchPending: searchPending ?? this.searchPending,
  );
}

/// Minimal logic for the Mac command palette: initial continue-watching / zone
/// lookup, debounced limit-6 search without history or people side-effects,
/// and session-guarded random movie pick.
final class CommandPaletteLogic extends ChangeNotifier {
  CommandPaletteLogic({
    required EmbyViewServices services,
    this.debounceDuration = const Duration(milliseconds: 150),
  }) : _data = services.data,
       _accounts = services.accounts;

  final EmbyViewData? _data;
  final EmbyViewAccounts _accounts;
  final Duration debounceDuration;

  CommandPaletteState _state = const CommandPaletteState();
  CommandPaletteState get state => _state;

  Timer? _debounceTimer;
  int _initGen = 0;
  int _searchGen = 0;
  bool _disposed = false;

  void _emit(CommandPaletteState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> loadInitial({required bool fetchZones}) async {
    final data = _data;
    if (_disposed || data == null) return;
    final gen = ++_initGen;
    final (resumes, zones) = await (
      data.continueWatching(limit: 4).then(
        (p) => p.items,
        onError: (_) => const <ResumeCard>[],
      ),
      fetchZones
          ? data.zones().then((z) => z, onError: (_) => const <ZoneTile>[])
          : Future<List<ZoneTile>>.value(const <ZoneTile>[]),
    ).wait;
    if (_disposed || gen != _initGen) return;
    _emit(
      state.copyWith(
        resumeItems: List.unmodifiable(resumes.take(4)),
        fetchedZones: zones.isNotEmpty
            ? List.unmodifiable(zones)
            : state.fetchedZones,
      ),
    );
  }

  void updateQuery(String value) {
    if (_disposed) return;
    _debounceTimer?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      ++_searchGen;
      _emit(state.copyWith(movieHits: const [], searchPending: false));
      return;
    }
    final hasData = _data != null;
    _emit(state.copyWith(searchPending: hasData));
    if (hasData) {
      _debounceTimer = Timer(
        debounceDuration,
        () => unawaited(_executeSearch(term)),
      );
    }
  }

  Future<void> _executeSearch(String term) async {
    final data = _data;
    if (_disposed || data == null) return;
    final gen = ++_searchGen;
    try {
      final res = await data.search(term, limit: 6);
      if (_disposed || gen != _searchGen) return;
      final hits = <CommandPaletteHit>[];
      final seen = <String>{};
      if (res.bestMatch case final best? when seen.add(best.id)) {
        hits.add((card: best, groupName: _groupNameFor(res, best.libraryId)));
      }
      for (final g in res.groups) {
        for (final c in g.items) {
          if (hits.length >= 6) break;
          if (seen.add(c.id)) hits.add((card: c, groupName: g.name));
        }
        if (hits.length >= 6) break;
      }
      _emit(
        state.copyWith(
          movieHits: List.unmodifiable(hits),
          searchPending: false,
        ),
      );
    } catch (_) {
      if (!_disposed && gen == _searchGen) {
        _emit(state.copyWith(movieHits: const [], searchPending: false));
      }
    }
  }

  /// Picks a random item from the preferred movie zone (or first zone).
  /// Intentionally survives palette disposal because the palette closes as soon
  /// as the command is invoked, while still guarding against account/session
  /// changes while the request is in flight.
  Future<MediaCard?> pickRandom({required List<ZoneTile> knownZones}) async {
    final data = _data;
    final capturedSessionId = _accounts.snapshot.sessionId;
    if (data == null || capturedSessionId == null) return null;
    try {
      final candidates = knownZones.isNotEmpty ? knownZones : await data.zones();
      if (candidates.isEmpty) return null;
      final card = await data.randomInZone(_pickRandomZone(candidates).id);
      final snap = _accounts.snapshot;
      if (card == null ||
          snap.sessionId != capturedSessionId ||
          snap.phase != AccountPhase.signedIn) {
        return null;
      }
      return card;
    } catch (_) {
      return null;
    }
  }

  static ZoneTile _pickRandomZone(List<ZoneTile> zones) => zones.firstWhere(
    (z) =>
        const {'movie', 'movies'}.contains(z.id.toLowerCase()) ||
        const {'nav_movie', 'movie'}.contains(z.iconKey.toLowerCase()) ||
        z.name == '电影',
    orElse: () => zones.first,
  );

  static String? _groupNameFor(SearchResults res, String? libraryId) =>
      libraryId == null
      ? null
      : res.groups
            .where((g) => g.libraryId == libraryId && g.name.isNotEmpty)
            .firstOrNull
            ?.name;

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    ++_initGen;
    ++_searchGen;
    super.dispose();
  }
}
