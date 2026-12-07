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
  }) : zones = List.unmodifiable(zones);

  final HomeData? home;
  final bool loading, emptyLibraries, stale;
  final Object? error;
  final ShelfSort seriesSort;
  final AccountSnapshot account;
  final List<ZoneTile> zones;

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
  }) => HomeState(
    home: identical(home, _keep) ? this.home : home as HomeData?,
    loading: loading ?? this.loading,
    error: identical(error, _keep) ? this.error : error,
    emptyLibraries: emptyLibraries ?? this.emptyLibraries,
    stale: stale ?? this.stale,
    seriesSort: seriesSort ?? this.seriesSort,
    account: account ?? this.account,
    zones: zones ?? this.zones,
  );
}
