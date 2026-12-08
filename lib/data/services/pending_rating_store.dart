import 'dart:convert';

import 'package:jellyfin_preference/jellyfin_preference.dart';

/// A rating set while the server was unreachable, waiting to be pushed.
///
/// Exactly one of the shapes applies: [clear] removes the rating, [rating]
/// carries a numeric score out of 10, and [likes] carries a thumbs value.
class PendingRating {
  final String serverId;
  final String itemId;
  final String? userId;
  final bool? likes;
  final double? rating;
  final bool clear;

  const PendingRating({
    required this.serverId,
    required this.itemId,
    this.userId,
    this.likes,
    this.rating,
    this.clear = false,
  });

  Map<String, dynamic> toJson() => {
    'serverId': serverId,
    'itemId': itemId,
    if (userId != null) 'userId': userId,
    if (likes != null) 'likes': likes,
    if (rating != null) 'rating': rating,
    if (clear) 'clear': clear,
  };

  static PendingRating? fromJson(Map<String, dynamic> json) {
    final serverId = json['serverId'] as String?;
    final itemId = json['itemId'] as String?;
    if (serverId == null || itemId == null) return null;
    return PendingRating(
      serverId: serverId,
      itemId: itemId,
      userId: json['userId'] as String?,
      likes: json['likes'] as bool?,
      rating: (json['rating'] as num?)?.toDouble(),
      clear: json['clear'] as bool? ?? false,
    );
  }
}

/// Holds ratings set offline until [SyncService] replays them. One entry per
/// item, so rating twice offline pushes only the final value.
class PendingRatingStore {
  static const _storageKey = 'pending_ratings_v1';

  final PreferenceStore _store;

  PendingRatingStore(this._store);

  List<PendingRating> get all {
    final raw = _store.getStringList(_storageKey) ?? const <String>[];
    final entries = <PendingRating>[];
    for (final line in raw) {
      try {
        final decoded = jsonDecode(line);
        if (decoded is! Map<String, dynamic>) continue;
        final entry = PendingRating.fromJson(decoded);
        if (entry != null) entries.add(entry);
      } catch (_) {}
    }
    return entries;
  }

  Future<void> put(PendingRating entry) async {
    final next = [
      for (final existing in all)
        if (existing.serverId != entry.serverId ||
            existing.itemId != entry.itemId ||
            existing.userId != entry.userId)
          existing,
      entry,
    ];
    await _save(next);
  }

  Future<void> remove(String serverId, String itemId, {String? userId}) async {
    final next = all
        .where(
          (e) =>
              e.serverId != serverId ||
              e.itemId != itemId ||
              e.userId != userId,
        )
        .toList();
    await _save(next);
  }

  /// Claim legacy entries on phone session activation, even if still offline.
  Future<void> claimLegacy(String serverId, String userId) async {
    final entries = all;
    if (!entries.any((e) => e.serverId == serverId && e.userId == null)) return;
    await _save([
      for (final e in entries)
        if (e.serverId != serverId || e.userId != null)
          e
        else if (!entries.any(
          (other) =>
              other.serverId == serverId &&
              other.itemId == e.itemId &&
              other.userId == userId,
        ))
          PendingRating(
            serverId: e.serverId,
            itemId: e.itemId,
            userId: userId,
            likes: e.likes,
            rating: e.rating,
            clear: e.clear,
          ),
    ]);
  }

  Future<void> _save(List<PendingRating> entries) async {
    await _store.setStringList(_storageKey, [
      for (final entry in entries) jsonEncode(entry.toJson()),
    ]);
  }
}
