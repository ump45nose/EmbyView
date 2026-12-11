import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';

import '../../../contracts/media.dart';
import '../../../../platform/pip_service.dart';
import '../../../../playback/media3_player_backend.dart';

export '../../../../playback/media3_player_backend.dart' show PhoneNetworkWaitingSnapshot;

/// Bridges phone player PiP and system media session (lockscreen/notification).
/// Injectable so widget/unit tests can drive PiP and session events directly.
abstract class PhonePlayerSystemBridge {
  const PhonePlayerSystemBridge();

  bool get isInPiP;
  Stream<bool> get onPiPChanged;
  Stream<String> get onPiPAction;
  Stream<String> get onMediaSessionAction;
  Stream<PhoneNetworkWaitingSnapshot> get onNetworkWaitingChanged =>
      const Stream.empty();
  Future<PhoneNetworkWaitingSnapshot?> readNetworkWaiting() async => null;

  Future<void> configureAutoPiP({
    required bool enabled,
    required bool isPlaying,
    required bool hasNext,
    Object? owner,
  });

  Future<bool> enterPiP({
    required bool isPlaying,
    required bool hasNext,
  });

  Future<void> updatePiPActions({
    required bool isPlaying,
    required bool hasNext,
  });

  Future<void> updateNowPlayingMetadata({
    required String title,
    required String subtitle,
    required String artworkUrl,
    required bool hasNext,
    required bool hasPrevious,
  });

  /// Transfers ownership of the phone-only native permit state and `beforeAutoNext`
  /// guard to [owner]. Subsequent updates or clears from previous owners are ignored.
  void claimPermitOwnership(Object owner) {}

  /// Pushes the phone-only playback permit policy & grant state to native Media3,
  /// only when no owner is set yet or [owner] is the current owner.
  Future<void> setPhonePlaybackPermitState({
    required bool wifiOnly,
    required bool allowedOnce,
    required bool sessionClosed,
    Object? owner,
  }) async {}

  /// Resets the native phone playback permit state only if [owner] still owns it.
  Future<void> clearPhonePlaybackPermitState(Object owner) async {}

  /// Installs the phone-only permit guard checked by [PlaybackManager] right
  /// before underlying `_autoNext()`, owned by [owner].
  void setAutoNextPermitGuard(
    FutureOr<bool> Function()? guard, {
    Object? owner,
  }) {}

  /// Clears the `beforeAutoNext` guard only if [owner] still owns it.
  void clearAutoNextPermitGuard(Object owner) {}
}

/// Default Android/production implementation backed by [PipService] and
/// [Media3PlayerBackend]. Safe no-op when either service is not registered.
class DefaultPhonePlayerSystemBridge extends PhonePlayerSystemBridge {
  const DefaultPhonePlayerSystemBridge();

  static const PhonePlayerSystemBridge shared = DefaultPhonePlayerSystemBridge();

  static Object? _permitOwner;
  static Object? _autoNextOwner;

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  PipService? get _pip {
    if (!_isAndroid) return null;
    final di = GetIt.instance;
    return di.isRegistered<PipService>() ? di<PipService>() : null;
  }

  Media3PlayerBackend? get _media3 {
    if (!_isAndroid) return null;
    final di = GetIt.instance;
    return di.isRegistered<Media3PlayerBackend>() ? di<Media3PlayerBackend>() : null;
  }

  @override
  bool get isInPiP => _pip?.isInPiP ?? false;

  @override
  Stream<bool> get onPiPChanged =>
      _pip?.onPiPChanged ?? const Stream<bool>.empty();

  @override
  Stream<String> get onPiPAction =>
      _pip?.onPiPAction ?? const Stream<String>.empty();

  @override
  Stream<String> get onMediaSessionAction {
    if (!_isAndroid) return const Stream<String>.empty();
    return Media3PlayerBackend.activityActionStream
        .map((event) => event['action']?.toString() ?? '')
        .where((action) => action.isNotEmpty);
  }

  @override
  Stream<PhoneNetworkWaitingSnapshot> get onNetworkWaitingChanged =>
      _media3?.phoneNetworkWaitingChanges ?? const Stream.empty();

  @override
  Future<PhoneNetworkWaitingSnapshot?> readNetworkWaiting() async {
    final backend = _media3;
    return backend == null ? null : await backend.readPhoneNetworkWaiting();
  }

  @override
  Future<void> configureAutoPiP({
    required bool enabled,
    required bool isPlaying,
    required bool hasNext,
    Object? owner,
  }) async {
    final pip = _pip;
    if (pip == null) return;
    await pip.configurePhonePiP(
      autoEnterEnabled: enabled,
      isPlaying: isPlaying,
      hasNext: hasNext,
      owner: owner,
    );
  }

  @override
  Future<bool> enterPiP({
    required bool isPlaying,
    required bool hasNext,
  }) async {
    final pip = _pip;
    if (pip == null) return false;
    return pip.enterPhonePiP(isPlaying: isPlaying, hasNext: hasNext);
  }

  @override
  Future<void> updatePiPActions({
    required bool isPlaying,
    required bool hasNext,
  }) async {
    final pip = _pip;
    if (pip == null) return;
    await pip.updatePhonePiPActions(isPlaying: isPlaying, hasNext: hasNext);
  }

  @override
  Future<void> updateNowPlayingMetadata({
    required String title,
    required String subtitle,
    required String artworkUrl,
    required bool hasNext,
    required bool hasPrevious,
  }) async {
    final backend = _media3;
    if (backend == null) return;
    try {
      await backend.setUiMetadata(
        hasPrevious: hasPrevious,
        hasNext: hasNext,
        chapters: const [],
        skipBackMs: 10000,
        skipForwardMs: 10000,
        topTitle: title,
        topSubtitle: subtitle,
        artworkUrl: artworkUrl,
        showClock: false,
        zoomModeLabel: '',
      );
    } catch (_) {}
  }

  @override
  void claimPermitOwnership(Object owner) {
    _permitOwner = owner;
    _autoNextOwner = owner;
  }

  @override
  Future<void> setPhonePlaybackPermitState({
    required bool wifiOnly,
    required bool allowedOnce,
    required bool sessionClosed,
    Object? owner,
  }) async {
    if (owner != null) {
      if (_permitOwner == null) {
        _permitOwner = owner;
      } else if (!identical(_permitOwner, owner)) {
        return;
      }
    }
    final backend = _media3;
    if (backend == null) return;
    try {
      await backend.setPhonePlaybackPermitState(
        wifiOnly: wifiOnly,
        allowedOnce: allowedOnce,
        sessionClosed: sessionClosed,
      );
    } catch (_) {}
  }

  @override
  Future<void> clearPhonePlaybackPermitState(Object owner) async {
    if (!identical(_permitOwner, owner)) return;
    _permitOwner = null;
    final backend = _media3;
    if (backend == null) return;
    try {
      await backend.setPhonePlaybackPermitState(
        wifiOnly: false,
        allowedOnce: false,
        sessionClosed: false,
      );
    } catch (_) {}
  }

  @override
  void setAutoNextPermitGuard(
    FutureOr<bool> Function()? guard, {
    Object? owner,
  }) {
    if (owner != null) {
      if (_autoNextOwner == null) {
        _autoNextOwner = owner;
      } else if (!identical(_autoNextOwner, owner)) {
        return;
      }
    }
    if (!_isAndroid) return;
    final di = GetIt.instance;
    if (!di.isRegistered<PlaybackManager>()) return;
    try {
      di<PlaybackManager>().beforeAutoNext = guard;
    } catch (_) {}
  }

  @override
  void clearAutoNextPermitGuard(Object owner) {
    if (!identical(_autoNextOwner, owner)) return;
    _autoNextOwner = null;
    if (!_isAndroid) return;
    final di = GetIt.instance;
    if (!di.isRegistered<PlaybackManager>()) return;
    try {
      di<PlaybackManager>().beforeAutoNext = null;
    } catch (_) {}
  }

  /// Extracts a remote artwork URL from [CardArtwork] for Android MediaSession.
  static String resolveArtworkUrl(CardArtwork? art) {
    if (art == null) return '';
    String urlOf(ArtworkRef ref) {
      final provider = ref.imageForWidth(640);
      if (provider is NetworkImage && provider.url.isNotEmpty) {
        return provider.url;
      }
      if (provider is CachedNetworkImageProvider && provider.url.isNotEmpty) {
        return provider.url;
      }
      final fallback = ref.image;
      if (fallback is NetworkImage && fallback.url.isNotEmpty) {
        return fallback.url;
      }
      if (fallback is CachedNetworkImageProvider && fallback.url.isNotEmpty) {
        return fallback.url;
      }
      return '';
    }

    for (final plan in <ArtworkPlan>[art.landscape, art.stage, art.poster]) {
      for (final layer in plan.layers) {
        final u = urlOf(layer.source);
        if (u.isNotEmpty) return u;
      }
    }
    for (final ref in art.backdrops) {
      final u = urlOf(ref);
      if (u.isNotEmpty) return u;
    }
    return '';
  }
}
