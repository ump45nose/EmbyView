import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';

/// Wraps [EmbyViewSubtitles] so [bind] freezes `SubtitleSnapshot.ai` while [run] is active.
class EvTvQaSubtitles implements EmbyViewSubtitles {
  EvTvQaSubtitles({required this.real, required this.run});

  final EmbyViewSubtitles real;
  final EvTvQaRun run;
  bool get _aiFrozen => run.effectiveFake && run.spec.freeze?.aiRun != null;

  @override bool get supportsLocalAsr => real.supportsLocalAsr;
  @override Future<MediaDirectoryVerification> verifyMediaDirectory(String itemId, {String? mediaSourceId}) =>
      real.verifyMediaDirectory(itemId, mediaSourceId: mediaSourceId);
  @override Future<SubtitleAvailability> availability(String itemId) => real.availability(itemId);
  @override SubtitlePanel bind(PlaybackSession session) {
    final panel = real.bind(session);
    return _aiFrozen ? EvTvQaSubtitlePanel(real: panel, run: run) : panel;
  }
  @override Future<SeasonQuote> quoteSeason(String seriesId, String seasonId) => real.quoteSeason(seriesId, seasonId);
  @override Future<String> queueSeason(SeasonQuote quote) => real.queueSeason(quote);
  @override Future<AiUsage> usage() => real.usage();
  @override Stream<List<SeasonJob>> get jobs => real.jobs;
  @override Future<void> cancelJob(String jobId, {String? episodeId}) => real.cancelJob(jobId, episodeId: episodeId);
}

class EvTvQaSubtitlePanel implements SubtitlePanel {
  EvTvQaSubtitlePanel({required this.real, required this.run}) : _latestReal = real.snapshot {
    _realSub = real.changes.listen((next) {
      _latestReal = next;
      if (!_changes.isClosed) _changes.add(_apply(next));
    });
    run.addEndListener(_onRunEnded);
  }

  final SubtitlePanel real;
  final EvTvQaRun run;
  late SubtitleSnapshot _latestReal;
  final StreamController<SubtitleSnapshot> _changes = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  StreamSubscription<SubtitleSnapshot>? _realSub;

  bool get _aiFrozen => run.effectiveFake && run.spec.freeze?.aiRun != null;

  SubtitleSnapshot _apply(SubtitleSnapshot b) => !_aiFrozen
      ? b
      : SubtitleSnapshot(
          generation: b.generation, selectedTrackId: b.selectedTrackId, secondaryTrackId: b.secondaryTrackId,
          tracks: b.tracks, cues: b.cues, secondaryCues: b.secondaryCues, ai: run.spec.freeze!.aiRun,
        );

  void _onRunEnded(EvTvQaEndReason _) {
    if (!_changes.isClosed) _changes.add(_latestReal);
  }

  @override SubtitleSnapshot get snapshot => _apply(_latestReal);
  @override Stream<SubtitleSnapshot> get changes => _changes.stream;
  @override Future<List<SubtitleSearchGroup>> search(String? text) => real.search(text);
  @override Future<void> useCandidate(SubtitleCandidate candidate) => real.useCandidate(candidate);
  @override Future<void> startAi() => real.startAi();
  @override Future<void> cancelAi() => real.cancelAi();
  @override Future<void> align(String trackId) => real.align(trackId);

  @override
  Future<void> translate(String trackId) async {
    if (_aiFrozen) { debugPrint('tv_qa swallowed SubtitlePanel.translate'); return; }
    return real.translate(trackId);
  }

  @override
  Future<void> retrySave(String trackId) async {
    if (_aiFrozen) { debugPrint('tv_qa swallowed retrySave'); return; }
    return real.retrySave(trackId);
  }

  @override
  Future<void> close() async {
    run.removeEndListener(_onRunEnded);
    await _realSub?.cancel();
    _realSub = null;
    if (!_changes.isClosed) await _changes.close();
    await real.close();
  }
}
