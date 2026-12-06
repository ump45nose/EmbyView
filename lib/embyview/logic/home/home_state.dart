import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/media.dart';

const _keep = Object();

final class HomeState {
  HomeState({
    this.home,
    this.loading = true,
    this.error,
    this.emptyLibraries = false,
    this.stale = false,
    this.seriesSort = ShelfSort.added,
    required this.account,
    List<ZoneTile> zones = const [],
    this.themeItemId,
    List<PreviewRef> themeSongs = const [],
    this.themeLoading = false,
    this.usePresetBgm = false,
  }) : zones = List.unmodifiable(zones),
       themeSongs = List.unmodifiable(themeSongs);

  final HomeData? home;
  final bool loading, emptyLibraries, stale;
  final Object? error;
  final ShelfSort seriesSort;
  final AccountSnapshot account;
  final List<ZoneTile> zones;

  final String? themeItemId;
  final List<PreviewRef> themeSongs;
  final bool themeLoading, usePresetBgm;
  PreviewRef? get themeSong => themeSongs.firstOrNull;

  bool get isConnectionFailure => error != null && connectionFailure(error!);
  bool get showingError => error != null && (home == null || emptyLibraries);
  int get triedAddressCount => account.triedAddressCount > 0
      ? account.triedAddressCount
      : (account.addresses.isEmpty ? 1 : account.addresses.length);

  static bool connectionFailure(Object error) {
    if (error is! EmbyViewFailure) return true;
    if (error.code == 'network') return true;
    const nonConnectionCodes = {
      'unauthorized',
      'forbidden',
      'session_changed',
      'wall_changed',
      'zone_missing',
      'season_missing',
      'invalid_page',
      'unsupported_filter',
    };
    return !nonConnectionCodes.contains(error.code) && error.retryable;
  }

  HomeState copyWith({
    Object? home = _keep,
    bool? loading,
    Object? error = _keep,
    bool? emptyLibraries,
    bool? stale,
    ShelfSort? seriesSort,
    AccountSnapshot? account,
    List<ZoneTile>? zones,
    Object? themeItemId = _keep,
    List<PreviewRef>? themeSongs,
    bool? themeLoading,
    bool? usePresetBgm,
  }) => HomeState(
    home: identical(home, _keep) ? this.home : home as HomeData?,
    loading: loading ?? this.loading,
    error: identical(error, _keep) ? this.error : error,
    emptyLibraries: emptyLibraries ?? this.emptyLibraries,
    stale: stale ?? this.stale,
    seriesSort: seriesSort ?? this.seriesSort,
    account: account ?? this.account,
    zones: zones ?? this.zones,
    themeItemId: identical(themeItemId, _keep)
        ? this.themeItemId
        : themeItemId as String?,
    themeSongs: themeSongs ?? this.themeSongs,
    themeLoading: themeLoading ?? this.themeLoading,
    usePresetBgm: usePresetBgm ?? this.usePresetBgm,
  );
}
