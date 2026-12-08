import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/media.dart';
import '../../contracts/services.dart';
import '../../contracts/subtitles.dart';

const _keep = Object();

final class QuickLookState {
  const QuickLookState({
    this.cardId,
    this.quality,
    this.previewVideo,
    this.availability,
    this.hasSubtitles = false,
  });

  final String? cardId;
  final MediaQuality? quality;
  final PreviewRef? previewVideo;
  final SubtitleAvailability? availability;
  final bool hasSubtitles;

  QuickLookState copyWith({
    Object? cardId = _keep,
    Object? quality = _keep,
    Object? previewVideo = _keep,
    Object? availability = _keep,
    bool? hasSubtitles,
  }) => QuickLookState(
    cardId: identical(cardId, _keep) ? this.cardId : cardId as String?,
    quality: identical(quality, _keep) ? this.quality : quality as MediaQuality?,
    previewVideo: identical(previewVideo, _keep)
        ? this.previewVideo
        : previewVideo as PreviewRef?,
    availability: identical(availability, _keep)
        ? this.availability
        : availability as SubtitleAvailability?,
    hasSubtitles: hasSubtitles ?? this.hasSubtitles,
  );
}

/// Minimal logic for Mac Space-bar QuickLook: loads only quality, theme video,
/// and subtitle availability for an already-known [MediaCard] without fetching
/// full detail, people, similar items, or seasons.
final class QuickLookLogic extends ChangeNotifier {
  QuickLookLogic({required EmbyViewServices services})
    : _services = services,
      _state = QuickLookState(hasSubtitles: services.subtitles != null);

  final EmbyViewServices _services;
  QuickLookState _state;
  QuickLookState get state => _state;

  int _loadToken = 0;
  bool _disposed = false;

  bool _current(int token, String cardId) =>
      !_disposed && token == _loadToken && _state.cardId == cardId;

  void _emit(QuickLookState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void open(MediaCard card) {
    if (_disposed) return;
    final token = ++_loadToken;
    final data = _services.data;
    final subtitles = _services.subtitles;
    _emit(
      QuickLookState(
        cardId: card.id,
        quality: card.quality,
        hasSubtitles: subtitles != null,
      ),
    );
    if (data != null) {
      unawaited(
        _safe(() => data.quality(card.id)).then((q) {
          if (_current(token, card.id) && q != null) {
            _emit(state.copyWith(quality: _mergeQuality(q, card.quality)));
          }
        }),
      );
      unawaited(
        _safe(() => data.themeMedia(card.id)).then((media) {
          if (!_current(token, card.id)) return;
          final video = media?.backgroundVideo ?? media?.trailer;
          if (video == null || !_services.preferences.current.backgroundVideo) {
            return;
          }
          _emit(state.copyWith(previewVideo: video));
        }),
      );
    }
    if (subtitles != null) {
      unawaited(
        _safe(() => subtitles.availability(card.id)).then((av) {
          if (_current(token, card.id) && av != null) {
            _emit(state.copyWith(availability: av));
          }
        }),
      );
    }
  }

  void clear() {
    if (_disposed) return;
    ++_loadToken;
    _emit(QuickLookState(hasSubtitles: _services.subtitles != null));
  }

  static Future<T?> _safe<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } catch (_) {
      return null;
    }
  }

  static MediaQuality? _mergeQuality(
    MediaQuality? fetched,
    MediaQuality? base,
  ) => fetched == null
      ? base
      : base == null
      ? fetched
      : MediaQuality(
          resolution: fetched.resolution ?? base.resolution,
          videoRange: fetched.videoRange ?? base.videoRange,
          audioLabel: fetched.audioLabel ?? base.audioLabel,
          origin: fetched.origin ?? base.origin,
        );

  @override
  void dispose() {
    _disposed = true;
    ++_loadToken;
    super.dispose();
  }
}
