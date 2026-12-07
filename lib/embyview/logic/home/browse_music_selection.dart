import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';

/// The selected movie song (first in server order), or a request to resolve
/// the configured preset. Preserve the full song list for the home snapshot.
final class BrowseMusicSelection {
  BrowseMusicSelection({
    List<PreviewRef> songs = const [],
    required this.usePresetBgm,
  }) : songs = List.unmodifiable(songs);

  final List<PreviewRef> songs;
  final bool usePresetBgm;
  PreviewRef? get themeSong => songs.firstOrNull;
}

/// Stateless browse-music query shared by Home and the shell (including Zone).
/// Only a focused card in movie-theme mode requires a themeMedia request.
/// No subscriptions, home loads, preset file access or playback ownership.
/// Each caller guards its own asynchronous result against stale requests.
final class BrowseMusicQuery {
  const BrowseMusicQuery({
    required this.data,
    required this.mode,
    required this.itemId,
  });

  final EmbyViewData? data;
  final BrowseBgmMode mode;
  final String? itemId;

  bool get needsLookup =>
      mode == BrowseBgmMode.movieTheme && itemId != null && data != null;

  /// Immediate selection before a possible asynchronous movie-song lookup.
  BrowseMusicSelection get initial => BrowseMusicSelection(
    usePresetBgm: !needsLookup && mode != BrowseBgmMode.off,
  );

  Future<BrowseMusicSelection> resolve() async {
    if (!needsLookup) return initial;
    List<PreviewRef> songs;
    try {
      songs = (await data!.themeMedia(itemId!)).songs;
    } catch (_) {
      songs = const [];
    }
    return BrowseMusicSelection(songs: songs, usePresetBgm: songs.isEmpty);
  }
}

/// Resolves browse music for [itemId] using the current services binding.
Future<BrowseMusicSelection> resolveBrowseMusic(
  EmbyViewServices services, {
  required String? itemId,
}) => BrowseMusicQuery(
  data: services.data,
  mode: services.preferences.current.browseBgmMode,
  itemId: itemId,
).resolve();
