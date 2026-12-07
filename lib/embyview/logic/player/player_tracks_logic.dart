import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/common.dart';
import '../../contracts/playback.dart';
import '../../contracts/services.dart';
import '../../contracts/subtitles.dart';
import 'player_tracks_state.dart';

export 'player_tracks_state.dart';

/// Shared audio/subtitle page logic for one existing [PlaybackSession].
///
/// Interface:
/// - state.audioRows/subtitleRows: Mac right-panel rows (including panel-only
///   registered subtitles); audioMenuRows/subtitleMenuRows/secondaryMenuRows:
///   Mac popup rows, with the #25 language titles, ordinals and descriptors.
///   The selected IDs and subtitleSelectionNotice come from the session, not
///   from optimistic UI state. canOverlay/canSelectSecondary describe the
///   panel's secondary-track affordances.
/// - state.defaultQuery/searchGroups, search(text), useCandidate(candidate):
///   online search and NAS application. A newer search supersedes older results.
/// - state.subtitleSnapshot/ai/aiActive/supportsLocalAsr: live cues, AI
///   coverage, failure, save/index states. startAi(), cancelAi(), translate
///   (optional explicit track ID, as on TV), align(optional ID), retrySave(id).
///   startAi() uses the regeneration failure message when state.ai is failed.
///   Defaults follow the Mac selected/foreign track rules. translationTracks
///   exposes TV's explicit foreign-track choices.
/// - state.operation(action): independent pending/error status for each
///   action. AI run progress is authoritative in state.ai, not a request
///   completion signal. Only live AI can be cancelled by SubtitlePanel;
///   independent edits have no cancel API.
/// - selectAudio(id), selectSubtitle(id or null), selectSecondarySubtitle
///   (id or null): only the existing session methods, never reopen media.
/// - Construct with account services and session; replacement of either
///   requires a new logic object. Owns one bound subtitle panel, not the
///   playback session. Dispose unsubscribes and closes that panel. Session
///   generation changes reset search and operation state, so no global
///   playback-ended subscription is required.
///
/// Focus, open/close popups, debounce, control visibility, toast presentation
/// and UI animations stay with each platform.
final class PlayerTracksLogic extends ChangeNotifier {
  PlayerTracksLogic({
    EmbyViewServices? services,
    required PlaybackSession session,
    EmbyViewSubtitles? subtitles,
  }) : _session = session,
       _supportsLocalAsr =
           (subtitles ?? services?.subtitles)?.supportsLocalAsr ?? false {
    _panel = (subtitles ?? services?.subtitles)?.bind(session);
    _play = session.snapshot;
    _sub = _panel?.snapshot;
    _state = _project();
    _playSub = session.changes.listen(_onPlayback);
    _panelSub = _panel?.changes.listen(_onPanel);
  }

  final PlaybackSession _session;
  final bool _supportsLocalAsr;
  late final SubtitlePanel? _panel;
  SubtitlePanel? get panel => _panel;
  late final StreamSubscription<PlaybackSnapshot> _playSub;
  StreamSubscription<SubtitleSnapshot>? _panelSub;
  late PlaybackSnapshot _play;
  SubtitleSnapshot? _sub;
  late PlayerTracksState _state;
  PlayerTracksState get state => _state;

  final _tokens = <TrackAction, int>{};
  int _serial = 0;
  bool _disposed = false;

  PlayerTracksState _project({bool reset = true}) =>
      PlayerTracksState.fromSnapshots(
        _play,
        _sub,
        hasSubtitlePanel: _panel != null,
        supportsLocalAsr: _supportsLocalAsr,
        searchGroups: reset ? const [] : state.searchGroups,
        operations: reset ? const {} : state.operations,
      );

  void _emit(PlayerTracksState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _onPlayback(PlaybackSnapshot event) {
    if (_disposed) return;
    final next = _session.snapshot;
    if (event.generation != next.generation) return;
    final previous = _play;
    _play = next;
    final changed = previous.generation != next.generation;
    if (changed) {
      _tokens.clear();
      _sub = _panel?.snapshot;
    }
    // Position/download-speed updates alone do not rebuild the track panel.
    if (changed || !_sameTrackData(previous, next)) {
      _emit(_project(reset: changed));
    }
  }

  void _onPanel(SubtitleSnapshot event) {
    if (_disposed) return;
    final next = _panel?.snapshot;
    if (next == null ||
        event.generation != next.generation ||
        next.generation != _session.snapshot.generation) {
      return;
    }
    // A panel may publish the new item before the session's stream delivers it.
    _onPlayback(_session.snapshot);
    if (identical(_sub, next)) return;
    _sub = next;
    _emit(_project(reset: false));
  }

  static bool _sameTracks(List<PlaybackTrack> a, List<PlaybackTrack> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) {
        final x = a[i], y = b[i];
        return x.id == y.id &&
            x.name == y.name &&
            x.language == y.language &&
            x.source == y.source &&
            x.format == y.format &&
            x.layout == y.layout &&
            x.isForced == y.isForced &&
            x.supportsSecondarySubtitle == y.supportsSecondarySubtitle &&
            listEquals(x.qualifiers, y.qualifiers);
      }).every((same) => same);

  static bool _sameTrackData(PlaybackSnapshot a, PlaybackSnapshot b) =>
      a.target.itemId == b.target.itemId &&
      a.target.episodeNumber == b.target.episodeNumber &&
      a.item == b.item &&
      a.phase == b.phase &&
      a.duration == b.duration &&
      a.selectedAudioId == b.selectedAudioId &&
      a.selectedSubtitleId == b.selectedSubtitleId &&
      a.secondarySubtitleId == b.secondarySubtitleId &&
      a.subtitleOverlayId == b.subtitleOverlayId &&
      a.subtitleSelectionNotice == b.subtitleSelectionNotice &&
      _sameTracks(a.audioTracks, b.audioTracks) &&
      _sameTracks(a.subtitleTracks, b.subtitleTracks);

  bool _current(TrackAction action, int gen, int token) =>
      !_disposed &&
      _session.snapshot.generation == gen &&
      state.generation == gen &&
      _tokens[action] == token;

  void _operation(
    TrackAction action,
    TrackOperation value, {
    List<SubtitleSearchGroup>? groups,
  }) {
    _emit(
      state.copyWith(
        operations: {...state.operations, action: value},
        searchGroups: groups,
      ),
    );
  }

  Future<void> _run<T>(
    TrackAction action,
    Future<T> Function() task,
    String fallback, {
    List<SubtitleSearchGroup> Function(T)? groups,
    bool selection = false,
    bool replace = false,
  }) async {
    if (_disposed) return;
    _onPlayback(_session.snapshot);
    if (state.operation(action).pending && !replace) return;
    final gen = state.generation, token = ++_serial;
    _tokens[action] = token;
    _operation(action, const TrackOperation(pending: true));
    // A listener may synchronously dispose or change episodes.
    if (!_current(action, gen, token)) return;
    try {
      final result = await task();
      if (!_current(action, gen, token)) return;
      _onPlayback(_session.snapshot);
      if (!_current(action, gen, token)) return;
      _operation(action, const TrackOperation(), groups: groups?.call(result));
    } catch (error) {
      if (!_current(action, gen, token)) return;
      _onPlayback(_session.snapshot);
      if (!_current(action, gen, token)) return;
      // The session reports subtitle receipt failure via a notice (also for
      // automatic selections); don't duplicate the Mac toast.
      final reason = error is EmbyViewFailure ? error.reason : fallback;
      _operation(
        action,
        TrackOperation(
          error:
              selection &&
                  error is EmbyViewFailure &&
                  error.code == 'subtitleLoadFailed'
              ? null
              : reason,
        ),
      );
    }
  }

  Future<void> selectAudio(String id) => _run(
    TrackAction.selectAudio,
    () => _session.selectAudio(id),
    '无法切换音轨，请重试。',
    selection: true,
    replace: true,
  );
  Future<void> selectSubtitle(String? id) => _run(
    TrackAction.selectSubtitle,
    () => _session.selectSubtitle(id),
    '无法切换字幕，请重试。',
    selection: true,
    replace: true,
  );
  Future<void> selectSecondarySubtitle(String? id) => _run(
    TrackAction.selectSecondarySubtitle,
    () => _session.selectSecondarySubtitle(id),
    '无法切换副字幕，请重试。',
    selection: true,
    replace: true,
  );

  Future<void> search(String? text) async {
    final panel = _panel;
    if (panel == null) return;
    final q = text?.trim();
    await _run(
      TrackAction.search,
      () => panel.search(q == null || q.isEmpty ? null : q),
      '搜索字幕失败',
      groups: (result) => result,
      replace: true,
    );
  }

  Future<void> useCandidate(SubtitleCandidate candidate) => _panelAction(
    TrackAction.useCandidate,
    (p) => p.useCandidate(candidate),
    '应用字幕失败',
  );

  Future<void> startAi() async {
    if (_disposed) return;
    _onPlayback(_session.snapshot);
    if (state.aiActive || state.operation(TrackAction.cancelAi).pending) {
      return;
    }
    await _panelAction(
      TrackAction.startAi,
      (p) => p.startAi(),
      state.ai?.state == AiRunState.failed ? '重新生成 AI 字幕失败' : '启动 AI 字幕失败',
    );
  }

  Future<void> cancelAi() =>
      _panelAction(TrackAction.cancelAi, (p) => p.cancelAi(), '取消 AI 字幕失败');

  Future<void> translate([String? trackId]) async {
    if (_disposed) return;
    _onPlayback(_session.snapshot);
    await _trackAction(
      TrackAction.translate,
      trackId ?? state.translateTargetId,
      (p, id) => p.translate(id),
      '翻译失败',
      '当前没有可翻译的字幕轨',
    );
  }

  Future<void> align([String? trackId]) async {
    if (_disposed) return;
    _onPlayback(_session.snapshot);
    await _trackAction(
      TrackAction.align,
      trackId ?? state.alignTargetId,
      (p, id) => p.align(id),
      '时间轴校正失败',
      '当前没有可校正的字幕轨',
    );
  }

  Future<void> retrySave(String trackId) => _panelAction(
    TrackAction.retrySave,
    (p) => p.retrySave(trackId),
    '重试保存失败',
  );

  Future<void> _trackAction(
    TrackAction action,
    String? id,
    Future<void> Function(SubtitlePanel, String) task,
    String fallback,
    String missing,
  ) async {
    if (_disposed || _panel == null) return;
    if (id == null) {
      _operation(action, TrackOperation(error: missing));
      return;
    }
    await _panelAction(action, (p) => task(p, id), fallback);
  }

  Future<void> _panelAction(
    TrackAction action,
    Future<void> Function(SubtitlePanel) task,
    String fallback,
  ) async {
    final panel = _panel;
    if (panel == null) return;
    await _run(action, () => task(panel), fallback);
  }

  @override
  void dispose() {
    _disposed = true;
    _tokens.clear();
    unawaited(_playSub.cancel());
    unawaited(_panelSub?.cancel());
    unawaited(_panel?.close().catchError((Object _) {}));
    super.dispose();
  }
}
