import '../../contracts/media.dart';
import '../../contracts/services.dart';

/// Minimal logic for TV QA deep-link dispatch: prefetches a single item's
/// [MediaCard] with a short timeout so playback launches receive series/season
/// metadata and artwork without firing full detail-page requests.
final class TvQaLogic {
  TvQaLogic({required EmbyViewServices services}) : _data = services.data;

  final EmbyViewData? _data;

  Future<MediaCard?> prefetchPlaybackItem(
    String itemId, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final data = _data;
    if (itemId.isEmpty || data == null) return null;
    try {
      final detail = await data.detail(itemId).timeout(timeout);
      return detail.card;
    } catch (_) {
      return null;
    }
  }
}
