import 'accounts.dart';
import 'host.dart';
import 'idle.dart';
import 'learning.dart';
import 'media.dart';
import 'playback.dart';
import 'preferences.dart';
import 'subtitles.dart';
import 'voice.dart';

/// A single account binding. Read a new value after accounts.changes emits.
class EmbyViewServices {
  const EmbyViewServices({
    required this.preferences,
    required this.accounts,
    this.sessionId,
    this.data,
    this.playback,
    this.playbackEvents,
    this.immersion,
    this.subtitles,
    this.learning,
    this.openPlayer,
    this.voice,
    this.idle,
    this.host,
  });

  final EmbyViewPreferences preferences;
  final EmbyViewAccounts accounts;
  final String? sessionId;
  final EmbyViewData? data;
  final EmbyViewPlayback? playback;
  final PlaybackEvents? playbackEvents;
  final ImmersionPlayback? immersion;

  /// Null until stage two registers this capability, or while signed out.
  final EmbyViewSubtitles? subtitles;

  /// Per-account foreign language learning & vocabulary service.
  final EmbyViewLearning? learning;
  final EmbyViewPlayerOpener? openPlayer;

  /// Device recognizer remains available while signed out.
  final VoiceInput? voice;

  /// Single account-scoped inactivity timer.
  final IdleService? idle;

  /// Platform host capabilities (launcher identity, gamepad state, graceful exit).
  final EmbyViewHost? host;

  /// Platform capability; TV hides all download actions, even in desktop size.
  bool get supportsDownloads => host?.snapshot.supportsDownloads ?? true;

  bool get signedIn => sessionId != null && data != null;
}
