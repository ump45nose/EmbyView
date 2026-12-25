import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/accounts.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/contracts/services.dart';
import 'package:moonfin/embyview/contracts/subtitles.dart';
import 'package:moonfin/embyview/logic/player/player_tracks_logic.dart';

const _en = PlaybackTrack(
  id: 'en',
  name: 'English (SRT)',
  language: 'eng',
  source: PlaybackTrackSource.embedded,
  format: 'subrip',
  supportsSecondarySubtitle: true,
);
const _sdh = PlaybackTrack(
  id: 'sdh',
  name: 'English (SDH)',
  language: 'en',
  source: PlaybackTrackSource.embedded,
  format: 'srt',
  supportsSecondarySubtitle: true,
);
const _audio = PlaybackTrack(
  id: 'a',
  name: 'English',
  language: 'eng',
  source: PlaybackTrackSource.embedded,
  format: 'aac',
);
const _candidate = SubtitleCandidate(
  id: 'c',
  source: SubtitleSource.assrt,
  name: 'test',
);
const _group = SubtitleSearchGroup(
  source: SubtitleSource.assrt,
  candidates: [_candidate],
);

PlaybackSnapshot _play(
  int gen, {
  String? sub = 'en',
  String? secondary,
  String? audio = 'a',
}) => PlaybackSnapshot(
  generation: gen,
  target: PlayTarget(itemId: 'item$gen'),
  phase: PlaybackPhase.playing,
  audioTracks: const [_audio],
  subtitleTracks: const [_en, _sdh],
  selectedAudioId: audio,
  selectedSubtitleId: sub,
  secondarySubtitleId: secondary,
);

class _Session implements PlaybackSession {
  final stream = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  final calls = <String>[];
  bool fail = false;
  @override
  PlaybackSnapshot snapshot = _play(1);
  @override
  Stream<PlaybackSnapshot> get changes => stream.stream;
  void emit(PlaybackSnapshot next) {
    snapshot = next;
    stream.add(next);
  }

  @override
  Future<void> selectAudio(String trackId) async {
    calls.add('audio:$trackId');
    if (fail) throw StateError('failed');
    emit(
      _play(
        snapshot.generation,
        sub: snapshot.selectedSubtitleId,
        audio: trackId,
      ),
    );
  }

  @override
  Future<void> selectSubtitle(String? trackId) async {
    calls.add('sub:$trackId');
    if (fail) throw StateError('failed');
    emit(_play(snapshot.generation, sub: trackId));
  }

  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {
    calls.add('secondary:$trackId');
    emit(
      _play(
        snapshot.generation,
        sub: snapshot.selectedSubtitleId,
        secondary: trackId,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Panel implements SubtitlePanel {
  final stream = StreamController<SubtitleSnapshot>.broadcast(sync: true);
  final calls = <String>[];
  Completer<List<SubtitleSearchGroup>>? request;
  Completer<void>? translation;
  Object? startFailure, cancelFailure;
  @override
  SubtitleSnapshot snapshot = const SubtitleSnapshot(
    generation: 1,
    tracks: [
      SubtitleTrackState(
        trackId: 'ai',
        origin: SubtitleOrigin.ai,
        save: SubtitleSaveState.failed,
      ),
    ],
  );
  @override
  Stream<SubtitleSnapshot> get changes => stream.stream;
  void emit(SubtitleSnapshot next) {
    snapshot = next;
    stream.add(next);
  }

  @override
  Future<List<SubtitleSearchGroup>> search(String? text) {
    calls.add('search:$text');
    return request?.future ?? Future.value(const [_group]);
  }

  @override
  Future<void> useCandidate(SubtitleCandidate candidate) async {
    calls.add('use:${candidate.id}');
  }

  @override
  Future<void> startAi() async {
    calls.add('start');
    if (startFailure != null) throw startFailure!;
    emit(
      SubtitleSnapshot(
        generation: snapshot.generation,
        ai: AiRun(
          generation: snapshot.generation,
          state: AiRunState.generating,
          startedAt: Duration.zero,
        ),
      ),
    );
  }

  @override
  Future<void> cancelAi() async {
    calls.add('cancel');
    if (cancelFailure != null) throw cancelFailure!;
    emit(
      SubtitleSnapshot(
        generation: snapshot.generation,
        ai: AiRun(
          generation: snapshot.generation,
          state: AiRunState.cancelled,
          startedAt: Duration.zero,
        ),
      ),
    );
  }

  @override
  Future<void> translate(String trackId) async {
    calls.add('translate:$trackId');
    await translation?.future;
  }

  @override
  Future<void> align(String trackId) async {
    calls.add('align:$trackId');
  }

  @override
  Future<void> retrySave(String trackId) async {
    calls.add('retry:$trackId');
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }
}

class _Subtitles implements EmbyViewSubtitles {
  _Subtitles(this.panel);
  final _Panel panel;
  @override
  bool get supportsLocalAsr => true;
  @override
  SubtitlePanel bind(PlaybackSession session) => panel;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Prefs implements EmbyViewPreferences {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Accounts implements EmbyViewAccounts {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('共用语言名保留语种别名、繁简提示和未知语言回退', () {
    expect(trackLanguage('chi', '繁體'), (code: 'zh', title: '繁体中文', badge: '中'));
    expect(trackLanguage('zh-Hans', '繁體').title, '简体中文');
    expect(trackLanguage(null, '粤语').badge, '粤');
    expect(trackLanguage('ger', '').title, '德语');
    expect(trackLanguage(null, 'Japanese (Stereo)').title, '日语');
    expect(trackLanguage('und', 'subtitle').title, '未标明语言');
    expect(trackLanguage(null, '讲评 (AAC)').title, '讲评');
  });

  late _Session session;
  late _Panel panel;
  late PlayerTracksLogic logic;
  setUp(() {
    session = _Session();
    panel = _Panel();
    logic = PlayerTracksLogic(
      services: EmbyViewServices(
        preferences: _Prefs(),
        accounts: _Accounts(),
        subtitles: _Subtitles(panel),
      ),
      session: session,
    );
  });
  tearDown(() async {
    if (!panel.calls.contains('close')) logic.dispose();
    await session.stream.close();
    await panel.stream.close();
  });

  test(
    'C4.5a.1 Mac panel and menu titles, ordinals, merged tracks and selection',
    () {
      final s = logic.state;
      expect(s.audioRows.single.title.baseTitle, 'English');
      expect(s.audioMenuRows.single.title.baseTitle, '英语');
      expect(s.subtitleRows.map((r) => r.track.id), ['en', 'sdh', 'ai']);
      expect(s.subtitleRows.take(2).map((r) => r.title.ordinal), [1, 2]);
      expect(s.subtitleRows[1].title.extra, 'SDH');
      expect(s.subtitleRows.last.title.baseTitle, '简体中文 · AI 生成');
      expect(s.subtitleMenuRows.first.title.baseTitle, '英语');
      expect(s.subtitleRows.first.selected, true);
      expect(s.subtitleRows[1].canSelectSecondary, true);
      expect(s.subtitleRows.last.subtitleState?.save, SubtitleSaveState.failed);
      expect(() => s.subtitleRows.clear(), throwsUnsupportedError);
      expect(s.translateTargetId, 'en');
      expect(s.sourceAudioLanguage, '英语');
    },
  );

  test(
    'C4.5a.2 only session selection calls and authoritative rollback',
    () async {
      await logic.selectAudio('a');
      await logic.selectSubtitle('sdh');
      await logic.selectSecondarySubtitle('en');
      expect(logic.state.secondarySubtitleId, 'en');
      expect(logic.state.secondaryMenuRows.first.selected, true);
      expect(logic.state.secondaryMenuRows.last.selected, false);
      await logic.selectSecondarySubtitle(null);
      await logic.selectSubtitle(null);
      expect(logic.state.selectedSubtitleId, isNull);
      session.fail = true;
      await logic.selectSubtitle('en');
      expect(logic.state.selectedSubtitleId, isNull);
      expect(
        logic.state.operation(TrackAction.selectSubtitle).error,
        '无法切换字幕，请重试。',
      );
      expect(session.calls, [
        'audio:a',
        'sub:sdh',
        'secondary:en',
        'secondary:null',
        'sub:null',
        'sub:en',
      ]);
    },
  );

  test('C4.5a.3 search, apply, AI progress/cancel, translate failure, align and retry', () async {
    panel.request = Completer();
    final searching = logic.search('  ');
    expect(logic.state.operation(TrackAction.search).pending, true);
    panel.request!.complete(const [_group]);
    await searching;
    expect(logic.state.searchGroups.single.candidates.single.id, 'c');
    await logic.useCandidate(_candidate);
    await logic.retrySave('ai');
    await logic.startAi();
    expect(logic.state.ai?.state, AiRunState.generating);
    await logic.cancelAi();
    expect(logic.state.ai?.state, AiRunState.cancelled);
    panel.translation = Completer();
    final translating = logic.translate('sdh');
    expect(logic.state.operation(TrackAction.translate).pending, true);
    panel.translation!.completeError(const EmbyViewFailure('翻译服务不可用'));
    await translating;
    expect(logic.state.operation(TrackAction.translate).error, '翻译服务不可用');
    expect(logic.state.operation(TrackAction.search).error, isNull);
    await logic.align();
    expect(panel.calls, [
      'search:null',
      'use:c',
      'retry:ai',
      'start',
      'cancel',
      'translate:sdh',
      'align:en',
    ]);
  });

  test(
    'C4.5a.3 superseded searches cannot replace results or errors',
    () async {
      final old = Completer<List<SubtitleSearchGroup>>();
      panel.request = old;
      final first = logic.search('old');
      final newer = Completer<List<SubtitleSearchGroup>>();
      panel.request = newer;
      final second = logic.search('new');
      newer.complete(const [_group]);
      await second;
      old.complete(const []);
      await first;
      expect(logic.state.searchGroups.single.candidates.single.id, 'c');

      final stale = Completer<List<SubtitleSearchGroup>>();
      panel.request = stale;
      final pending = logic.search('stale');
      panel.request = null;
      await logic.search('latest');
      stale.completeError(StateError('late error'));
      await pending;
      expect(logic.state.operation(TrackAction.search).pending, false);
      expect(logic.state.operation(TrackAction.search).error, isNull);
      expect(logic.state.searchGroups.single.candidates.single.id, 'c');
    },
  );

  test('C4.5a.3 Mac AI generation error messages distinguish start, retry and cancel', () async {
    panel.startFailure = StateError('start failed');
    await logic.startAi();
    expect(logic.state.operation(TrackAction.startAi).error, '启动 AI 字幕失败');

    panel.emit(
      const SubtitleSnapshot(
        generation: 1,
        ai: AiRun(
          generation: 1,
          state: AiRunState.failed,
          startedAt: Duration.zero,
        ),
      ),
    );
    await logic.startAi();
    expect(logic.state.operation(TrackAction.startAi).error, '重新生成 AI 字幕失败');

    panel.startFailure = null;
    await logic.startAi();
    expect(logic.state.operation(TrackAction.startAi).error, isNull);
    expect(logic.state.ai?.state, AiRunState.generating);
    panel.cancelFailure = StateError('cancel failed');
    await logic.cancelAi();
    expect(logic.state.operation(TrackAction.cancelAi).error, '取消 AI 字幕失败');
    expect(logic.state.ai?.state, AiRunState.generating);

    panel.cancelFailure = const EmbyViewFailure('服务暂不可用');
    await logic.cancelAi();
    expect(logic.state.operation(TrackAction.cancelAi).error, '服务暂不可用');
  });

  test('C4.5a.4 switch episode discards old results and panel state', () async {
    panel.request = Completer();
    final search = logic.search('old');
    session.emit(_play(2, sub: 'sdh'));
    expect(logic.state.generation, 2);
    expect(logic.state.selectedSubtitleId, 'sdh');
    expect(logic.state.subtitleRows.length, 2);
    panel.request!.complete(const [_group]);
    await search;
    expect(logic.state.searchGroups, isEmpty);
    expect(logic.state.operation(TrackAction.search).pending, false);
    panel.emit(
      const SubtitleSnapshot(
        generation: 2,
        tracks: [
          SubtitleTrackState(trackId: 'new', origin: SubtitleOrigin.nas),
        ],
      ),
    );
    expect(logic.state.subtitleRows.last.track.id, 'new');
  });

  test('C4.5a.5 dispose cancels subscriptions, closes panel, ignores pending result', () async {
    panel.request = Completer();
    final search = logic.search('old');
    var notifications = 0;
    logic.addListener(() => notifications++);
    logic.dispose();
    expect(session.stream.hasListener, false);
    expect(panel.stream.hasListener, false);
    panel.request!.complete(const [_group]);
    await search;
    expect(notifications, 0);
    expect(panel.calls, ['search:old', 'close']);
  });

  test('F2: subtitles constructor parameter exposes bound panel and closes it on dispose', () {
    final boundPanel = _Panel();
    final direct = PlayerTracksLogic(
      session: session,
      subtitles: _Subtitles(boundPanel),
    );
    expect(identical(direct.panel, boundPanel), isTrue);
    direct.dispose();
    expect(boundPanel.calls, ['close']);
  });
}
