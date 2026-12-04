import 'package:flutter/foundation.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_qa_flags.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_surface.dart';

/// Parsed parameters from a `moonfin://tv-qa?...` deep link.
@immutable
class EvTvQaLaunch {
  const EvTvQaLaunch({
    required this.caseId,
    this.itemId,
    this.theme,
    this.fake = false,
    this.startAt,
  });

  final String caseId;
  final String? itemId;
  final ThemeMode? theme;
  final bool fake;
  final Duration? startAt;

  static ThemeMode? parseTheme(String? raw) => switch (raw?.trim().toLowerCase()) {
    'cinema' => ThemeMode.cinema,
    'paper' || 'anthropic' => ThemeMode.paper,
    'auto' || 'automatic' => ThemeMode.automatic,
    _ => null,
  };

  static bool parseFake(String? raw) => const {'1', 'true'}.contains(raw?.trim().toLowerCase());

  static Duration? parseStart(String? raw) {
    final secs = double.tryParse(raw?.trim() ?? '');
    if (secs == null || secs.isNaN || secs.isInfinite || secs < 0) return null;
    return Duration(milliseconds: (secs * 1000).round());
  }

  static EvTvQaLaunch? fromMap(Map<Object?, Object?>? map) {
    final caseId = map?['case']?.toString().trim();
    if (caseId == null || caseId.isEmpty) return null;
    final item = map!['item']?.toString().trim();
    return EvTvQaLaunch(
      caseId: caseId,
      itemId: (item == null || item.isEmpty) ? null : item,
      theme: parseTheme(map['theme']?.toString()),
      fake: parseFake(map['fake']?.toString()),
      startAt: parseStart(map['start']?.toString()),
    );
  }

  static EvTvQaLaunch? fromUri(Uri uri) =>
      ((uri.scheme == 'moonfin' || uri.scheme == 'embyview') && uri.host == 'tv-qa')
          ? fromMap(uri.queryParameters)
          : null;
}

enum EvTvQaEndReason { newCase, normalLaunch, playerExit, generationChanged, accountChanged }

enum EvTvQaStartKind { route, play, playFromDetail }

@immutable
class EvTvQaStart {
  const EvTvQaStart.route(this.routeSpec) : kind = EvTvQaStartKind.route;
  const EvTvQaStart.play() : kind = EvTvQaStartKind.play, routeSpec = 'play';
  const EvTvQaStart.playFromDetail() : kind = EvTvQaStartKind.playFromDetail, routeSpec = 'playFromDetail';

  final EvTvQaStartKind kind;
  final String routeSpec;
  bool get isPlayback => kind != EvTvQaStartKind.route;
}

@immutable
class EvTvQaFreeze {
  const EvTvQaFreeze({
    this.phase, this.failure, this.audioOutput, this.creditsPrompt,
    this.freezeIntro = false, this.introRange, this.aiRun,
  });

  final PlaybackPhase? phase;
  final EmbyViewFailure? failure;
  final AudioOutputSnapshot? audioOutput;
  final CreditsPromptState? creditsPrompt;
  final bool freezeIntro;
  final TimeRange? introRange;
  final AiRun? aiRun;

  Set<EvTvQaField> get fields => Set<EvTvQaField>.unmodifiable({
    if (phase != null) EvTvQaField.phase,
    if (failure != null) EvTvQaField.failure,
    if (audioOutput != null) EvTvQaField.audioOutput,
    if (creditsPrompt != null) EvTvQaField.credits,
    if (freezeIntro || introRange != null) EvTvQaField.intro,
    if (aiRun != null) EvTvQaField.aiRun,
  });
}

typedef EvTvQaPagePreset = void Function(EvTvQaRun run);

@immutable
class EvTvQaCase {
  const EvTvQaCase({
    required this.id, required this.visualOnly, required this.start,
    this.surface, this.freeze, this.pinTransient = false, this.pauseOnReady = false, this.beforeFreeze,
  });

  final String id;
  final bool visualOnly;
  final EvTvQaStart start;
  final EvTvPlayerSurface? surface;
  final EvTvQaFreeze? freeze;
  final bool pinTransient;
  final bool pauseOnReady;
  final Future<void> Function(PlaybackSession real)? beforeFreeze;
}

class EvTvQaRun {
  EvTvQaRun({required this.runId, required this.launch, required this.spec, this.onEnded});

  final int runId;
  final EvTvQaLaunch launch;
  final EvTvQaCase spec;
  final void Function(EvTvQaRun run, EvTvQaEndReason reason)? onEnded;
  final List<void Function(EvTvQaEndReason reason)> _endListeners = [];

  bool _ended = false;
  EvTvQaEndReason? _endReason;
  bool _sessionClaimed = false;
  MediaCard? prefetchedItem;

  bool get ended => _ended;
  EvTvQaEndReason? get endReason => _endReason;
  bool get sessionClaimed => _sessionClaimed;
  bool get effectiveFake => !_ended && launch.fake && spec.visualOnly;
  bool get effectivePinTransient => effectiveFake && spec.pinTransient;

  void markSessionClaimed() => _sessionClaimed = true;
  void addEndListener(void Function(EvTvQaEndReason reason) l) { if (!_ended) _endListeners.add(l); }
  void removeEndListener(void Function(EvTvQaEndReason reason) l) => _endListeners.remove(l);

  void end(EvTvQaEndReason reason) {
    if (_ended) return;
    _ended = true;
    _endReason = reason;
    final ls = List<void Function(EvTvQaEndReason)>.of(_endListeners);
    _endListeners.clear();
    for (final l in ls) { l(reason); }
    onEnded?.call(this, reason);
  }
}
