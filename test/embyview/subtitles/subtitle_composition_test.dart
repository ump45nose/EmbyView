import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/playback/native_playback.dart';
import 'package:moonfin/embyview/playback/playback_subtitle_input.dart';
import 'package:moonfin/embyview/subtitles/ai/subtitle_ai.dart';
import 'package:moonfin/embyview/subtitles/audio/subtitle_audio.dart';
import 'package:moonfin/embyview/subtitles/emby_subtitle_library.dart';
import 'package:moonfin/embyview/subtitles/model/subtitle_document.dart';
import 'package:moonfin/embyview/subtitles/sources/subtitle_sources.dart';
import 'package:moonfin/embyview/subtitles/store/subtitle_store.dart';
import 'package:moonfin/embyview/subtitles/store/local_media_directory.dart';
import 'package:moonfin/embyview/subtitles/subtitle_panel.dart';

const _movie = PlayTarget(itemId: 'movie');
const _srt = '1\n00:00:01,000 --> 00:00:03,000\n中文字幕\n';

void main() {
  test('online subtitle plays before NAS save, retries, and reopens from NAS', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    final groups = await fixture.panel.search(null);
    expect(groups.map((group) => group.source), SubtitleSource.values);
    expect(groups.skip(1).map((group) => group.failure?.code), List.filled(3, 'subtitle_source_disabled'));
    final saving = fixture.panel.changes.firstWhere(
      (value) => value.tracks.any((t) => t.save == SubtitleSaveState.failed),
    );
    await fixture.panel.useCandidate(groups.first.candidates.single);
    final failed = await saving;
    expect(failed.selectedTrackId, fixture.playback.snapshot.selectedSubtitleId);
    expect(failed.cues!.single.text, '中文字幕');
    expect(fixture.playback.rendered, _srt);
    fixture.mount();
    await fixture.panel.retrySave(failed.selectedTrackId!);
    expect(fixture.panel.snapshot.tracks.single.save, SubtitleSaveState.saved);
    expect(await File('${fixture.root.path}/movie.zh.srt').exists(), isTrue);

    final ready = fixture.panel.changes.firstWhere((state) => state.generation == 3 && state.cues?.isNotEmpty == true);
    fixture.playback.open(const PlayTarget(itemId: 'next'), 2);
    expect(fixture.panel.snapshot.selectedTrackId, isNull);
    fixture.playback.open(_movie, 3);
    final reopened = await ready;
    expect(reopened.tracks.single.origin, SubtitleOrigin.online);
    expect(reopened.tracks.single.save, SubtitleSaveState.saved);
    expect(reopened.selectedTrackId, fixture.playback.snapshot.selectedSubtitleId);
    expect(reopened.cues!.single.start, const Duration(seconds: 1));
  });

  test('a source change and account teardown cancel requests and reject old handles', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    final candidate = (await fixture.panel.search(null)).first.candidates.single;
    fixture.download = Completer<http.Response>();
    final obsolete = expectLater(fixture.panel.useCandidate(candidate), throwsA(isA<EmbyViewFailure>()));
    await fixture.downloading.future;
    fixture.playback.open(const PlayTarget(itemId: 'next'), 2);
    await obsolete;
    fixture.download!.complete(http.Response.bytes(utf8.encode(_srt), 200));
    expect(fixture.playback.rendered, isNull);

    fixture.lookup = Completer<SubtitleItem>();
    final oldAccount = expectLater(fixture.panel.search(null), throwsA(isA<EmbyViewFailure>()));
    await fixture.panel.close(); // The account adapter invokes this before installing the new user services.
    await oldAccount;
    expect(fixture.panel.snapshot.tracks, isEmpty);
  });

  test('a slow online subtitle download registers without overriding a later explicit off', () async {
    final f = await _Fixture.open();
    addTearDown(f.close);
    final candidate = (await f.panel.search(null)).first.candidates.single;
    final download = f.download = Completer<http.Response>();
    final saved = f.panel.changes.firstWhere((state) => state.tracks.any((t) => t.save == SubtitleSaveState.failed));
    final pending = f.panel.useCandidate(candidate);
    await f.downloading.future;
    await f.playback.selectSubtitle(null);
    download.complete(http.Response.bytes(utf8.encode(_srt), 200));
    await pending;
    await saved;
    expect(f.panel.snapshot.tracks, hasLength(1));
    expect(f.panel.snapshot.selectedTrackId, isNull);
  });

  test('a NAS pair restores AI attribution and dialogue onto an indexed track with auto-select off', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    fixture.mount();
    fixture.autoSelect = false;
    final media = SubtitleMedia.fromPlayback(fixture.playback.subtitleSource, duration: const Duration(seconds: 10));
    final chinese = SubtitleDocument.parse(utf8.encode(_srt), format: 'srt');
    final original = SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', '日本語')), format: 'srt');
    for (final (language, document) in [('zh', chinese), ('ja', original)]) {
      final track = await fixture.store.retain(
        media,
        document,
        language: language,
        origin: SubtitleOrigin.ai,
        pairId: 'pair',
        coverage: const [TimeRange(start: Duration.zero, end: Duration(seconds: 10))],
      );
      expect((await fixture.store.save(track)).state, SubtitleSaveState.saved);
    }
    fixture.streams = [
      {'Type': 'Subtitle', 'Index': 3, 'Path': '/mnt/media/movie.zh.srt'},
    ];
    fixture.documents[3] = chinese;
    final matched = fixture.panel.changes.firstWhere(
      (snapshot) => snapshot.tracks.length == 2 && snapshot.tracks.every((track) => track.origin == SubtitleOrigin.ai),
    );
    fixture.playback.open(
      _movie,
      2,
      subtitles: [
        const PlaybackTrack(
          id: '2:3',
          name: 'Chinese',
          language: 'zh',
          source: PlaybackTrackSource.embyExternal,
          format: 'srt',
        ),
      ],
    );
    final state = await matched;
    final indexed = state.tracks.singleWhere((track) => track.trackId == '2:3');
    expect(indexed.index, SubtitleIndexState.recognized);
    expect(state.selectedTrackId, isNull);
    expect(fixture.playback.rendered, isNull);

    await fixture.playback.selectSubtitle('2:3');
    final cue = fixture.panel.snapshot.cues!.single;
    expect(cue.text, '日本語');
    expect(cue.translation, '中文字幕');
  });

  test('strm and 115 sources skip automatic loadDocument for embedded tracks while keeping embyExternal and explicit translate', () async {
    final fixture = await _Fixture.open(supportsLocalAsr: false);
    addTearDown(fixture.close);
    fixture.mount();
    fixture.streams = [
      {'Type': 'Subtitle', 'Index': 1, 'Language': 'en'},
      {'Type': 'Subtitle', 'Index': 2, 'Language': 'ja'},
      {'Type': 'Subtitle', 'Index': 3, 'Language': 'zh', 'Path': '/mnt/media/movie.zh.srt'},
    ];
    fixture.documents[1] = SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', 'Hello')), format: 'srt');
    fixture.documents[2] = SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', 'こんにちは')), format: 'srt');
    fixture.documents[3] = SubtitleDocument.parse(utf8.encode(_srt), format: 'srt');
    fixture.aiRequest = (_) async => http.Response.bytes(
      utf8.encode(jsonEncode({
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {'content': '{"lines":[{"id":0,"text":"你好"}]}'},
          },
        ],
      })),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    fixture.playback.open(
      _movie,
      2,
      address: Uri.https('cdnfhnfile.115cdn.net', '/video.mkv'),
      subtitles: const [
        PlaybackTrack(id: '2:1', name: 'English', language: 'en', source: PlaybackTrackSource.embedded, format: 'srt'),
        PlaybackTrack(id: '2:2', name: 'Japanese', language: 'ja', source: PlaybackTrackSource.embedded, format: 'srt'),
        PlaybackTrack(id: '2:3', name: 'Chinese', language: 'zh', source: PlaybackTrackSource.embyExternal, format: 'srt'),
      ],
    );
    await fixture.playback.selectSubtitle('2:1');
    await fixture.playback.selectSecondarySubtitle('2:2');
    await pumpEventQueue(times: 20);
    expect(fixture.loadedDocumentIndices, isEmpty);

    await fixture.playback.selectSubtitle('2:3');
    await pumpEventQueue(times: 20);
    expect(fixture.loadedDocumentIndices, [3]);

    await fixture.playback.selectSubtitle('2:1');
    await fixture.panel.translate('2:1');
    await pumpEventQueue(times: 20);
    expect(fixture.loadedDocumentIndices, contains(1));
  });

  for (final reopens in [false, true]) {
    test('C1.17 TV text translation preserves the original and saves after selection (reopen=$reopens)', () async {
      final fixture = await _Fixture.open(supportsLocalAsr: false);
      addTearDown(fixture.close);
      fixture.mount();
      fixture.streams = [{'Type': 'Subtitle', 'Index': 1, 'Language': 'en'}];
      fixture.documents[1] = SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', 'Hello')), format: 'srt');
      fixture.aiRequest = (request) async {
        expect(request.url.path, '/v1/chat/completions');
        return http.Response.bytes(utf8.encode(jsonEncode({'choices': [{'finish_reason': 'stop', 'message': {'content': '{"lines":[{"id":0,"text":"你好"}]}'}}]})), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      };
      fixture.playback.open(_movie, 2, subtitles: const [PlaybackTrack(id: '2:1', name: 'English', language: 'en', source: PlaybackTrackSource.embedded, format: 'srt')]);
      await fixture.playback.selectSubtitle('2:1');
      await expectLater(fixture.panel.startAi(), throwsA(isA<EmbyViewFailure>().having((e) => e.code, 'code', 'subtitle_asr_unavailable')));
      final saved = fixture.panel.changes.firstWhere((state) => state.tracks.any((track) => track.origin == SubtitleOrigin.ai && track.save == SubtitleSaveState.saved));
      if (reopens) {
        fixture.playback.onExternalSelection = () => fixture.playback.open(_movie, 3, subtitleSwitchFrom: 2);
      }
      await fixture.panel.translate('2:1');
      await saved.timeout(const Duration(seconds: 3));
      expect(fixture.playback.audioInput.started.isCompleted, isFalse);
      final scan = await fixture.store.scan(SubtitleMedia.fromPlayback(fixture.playback.subtitleSource));
      expect(scan.nasTracks.singleWhere((track) => track.language == 'zh').document.cues!.single.text, '你好');
      expect(fixture.documents[1]!.cues!.single.text, 'Hello');
      expect(fixture.panel.snapshot.generation, reopens ? 3 : 2);
    });
  }

  test('public online use completes when selecting its retained subtitle reopens the exact source', () async {
    final f = await _Fixture.open();
    addTearDown(f.close);
    f.mount();
    final candidate = (await f.panel.search(null)).first.candidates.single;
    final saved = f.panel.changes.firstWhere((state) =>
        state.generation == 2 && state.tracks.any((track) =>
            track.origin == SubtitleOrigin.online && track.save == SubtitleSaveState.saved));
    f.playback.onExternalSelection = () => f.playback.open(_movie, 2, subtitleSwitchFrom: 1);
    await f.panel.useCandidate(candidate);
    await saved.timeout(const Duration(seconds: 3));
    expect(await File('${f.root.path}/movie.zh.srt').readAsString(), _srt);
    expect(f.panel.snapshot.generation, 2);
  });

  for (final (name, target, sourceId, switchFrom) in [
    ('changed episode', const PlayTarget(itemId: 'next'), 'source', 1),
    ('changed version', _movie, 'other-source', 1),
    ('ordinary same-item reopen', _movie, 'source', null),
  ]) {
    test('public online use rejects $name during selection', () async {
      final f = await _Fixture.open();
      addTearDown(f.close);
      f.mount();
      final candidate = (await f.panel.search(null)).first.candidates.single;
      f.playback.onExternalSelection = () => f.playback.open(target, 2, mediaSourceId: sourceId, subtitleSwitchFrom: switchFrom);
      await expectLater(f.panel.useCandidate(candidate), throwsA(isA<EmbyViewFailure>()));
      expect(f.panel.snapshot.generation, 2);
      expect(await File('${f.root.path}/next.zh.srt').exists(), false);
    });
  }

  test('start AI displays the missing key or unready model reason before acquiring audio', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    fixture.playback.open(
      _movie,
      2,
      subtitles: const [PlaybackTrack(id: '2:1', name: '原字幕', source: PlaybackTrackSource.embedded)],
    );
    await fixture.playback.selectSubtitle('2:1');
    await fixture.panel.startAi();
    expect(fixture.panel.snapshot.selectedTrackId, '2:1');
    expect(fixture.playback.snapshot.subtitleTracks, hasLength(1));
    expect(fixture.panel.snapshot.ai?.state, AiRunState.failed);
    expect(fixture.panel.snapshot.ai?.failure?.reason, contains('翻译密钥'));
    expect(fixture.playback.audioInput.started.isCompleted, isFalse);

    fixture.aiRequest = (_) async => throw StateError('No network request expected');
    const asr = MethodChannel('embyview/asr');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      asr,
      (_) async => {'state': 'notDownloaded', 'receivedBytes': 0, 'totalBytes': 50},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(asr, null));
    await fixture.panel.startAi();
    expect(fixture.panel.snapshot.ai?.state, AiRunState.failed);
    expect(fixture.panel.snapshot.ai?.failure?.reason, contains('设置'));
    expect(fixture.playback.audioInput.started.isCompleted, isFalse);
  });

  for (final action in ['seek', 'cancel', 'next', 'old', 'off', 'reselect']) {
    test('the current choice owns subtitle registration after $action', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final f = await _Fixture.open();
      addTearDown(f.close);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const audio = MethodChannel('embyview/audio_control'), asr = MethodChannel('embyview/asr');
      messenger.setMockMethodCallHandler(
        audio,
        (_) async => [
          {'startUs': 0, 'sourceUs': 0, 'pcm': Uint8List(48000 * 4 * 20)},
        ],
      );
      messenger.setMockMethodCallHandler(
        asr,
        (call) async => call.method == 'modelStatus'
            ? {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1}
            : {
                'language': 'en',
                'segments': [
                  {'startUs': 0, 'endUs': 1000000, 'text': 'Hi'},
                ],
              },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(audio, null);
        messenger.setMockMethodCallHandler(asr, null);
      });
      f.aiRequest = (_) async => http.Response(
        jsonEncode({
          'choices': [
            {
              'finish_reason': 'stop',
              'message': {'content': '{"lines":[{"id":0,"text":"Hi"}]}'},
            },
          ],
        }),
        200,
      );
      f.playback.open(
        _movie,
        2,
        duration: const Duration(seconds: 20),
        subtitles: const [PlaybackTrack(id: '2:1', name: '旧字幕', source: PlaybackTrackSource.embedded)],
      );
      await f.playback.selectSubtitle('2:1');
      final gate = f.playback.registrationGate = Completer<void>();
      final liveRow = f.panel.changes.firstWhere((state) => state.selectedTrackId?.contains(':live-') == true);
      final pending = f.panel.startAi();
      await liveRow;
      final live = f.playback.snapshot.selectedSubtitleId!;
      expect(live, isNot('2:1'));
      expect(f.playback.snapshot.subtitleTracks.last.name, '简体中文 · AI 生成');
      expect(f.panel.snapshot.tracks.where((t) => t.active).single.trackId, live);
      await f.playback.registrationStarted.future;
      expect(f.panel.snapshot.cues?.single.text, 'Hi');
      if (action == 'seek') {
        f.audioBoundaries.add((
          sourceGeneration: 2,
          kind: SubtitleAudioBoundaryKind.seek,
          ready: false,
          position: const Duration(seconds: 9),
          streamIndex: null,
        ));
      } else if (action == 'next') {
        f.playback.open(const PlayTarget(itemId: 'next'), 3);
      } else if (action == 'cancel') {
        await f.panel.cancelAi();
      } else {
        await f.playback.selectSubtitle('2:1');
        expect(f.panel.snapshot.cues, isNull);
        await f.playback.selectSubtitle(null);
        expect(f.panel.snapshot.selectedTrackId, isNull);
        if (action == 'old') await f.playback.selectSubtitle('2:1');
        if (action == 'reselect') {
          await f.playback.selectSubtitle(live);
          expect(f.panel.snapshot.cues?.single.text, 'Hi');
        }
      }
      final aborted = ['seek', 'cancel', 'next'].contains(action);
      final save = aborted
          ? null
          : f.panel.changes.firstWhere((state) => state.tracks.any((t) => t.save == SubtitleSaveState.failed));
      gate.complete();
      await pending;
      if (aborted) {
        expect(f.playback.registered, isEmpty);
        expect(f.playback.rendered, isNull);
        expect(f.panel.snapshot.selectedTrackId, isNot(live));
      } else {
        expect(f.panel.snapshot.tracks.any((t) => t.trackId == live), isFalse);
        expect(f.playback.registered, hasLength(1));
        if (action == 'reselect') {
          expect(f.playback.rendered, contains('Hi'));
        } else {
          expect(f.panel.snapshot.selectedTrackId, action == 'old' ? '2:1' : null);
          expect(f.playback.rendered, isNull);
        }
        // The asynchronous NAS save can still have a local write in flight.
        await save;
      }
    });
  }

  for (final change in ['subtitle', 'beforeFirstWindow', 'seek', 'audio']) {
    test('source reopen after $change only keeps confirmed audio on the same uninterrupted timeline', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final f = await _Fixture.open();
      addTearDown(f.close);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const audio = MethodChannel('embyview/audio_control'), asr = MethodChannel('embyview/asr');
      final reads = <(int, int)>[];
      final obsoleteRead = Completer<void>(), firstRead = Completer<void>();
      final early = change == 'beforeFirstWindow';
      messenger.setMockMethodCallHandler(audio, (call) async {
        if (call.method != 'readIndependent') return null;
        final from = (call.arguments as Map)['startUs'] as int;
        final to = (call.arguments as Map)['endUs'] as int;
        final gen = f.playback.snapshot.generation;
        reads.add((gen, from));
        if (gen == 2 && !firstRead.isCompleted) firstRead.complete();
        if (gen == 2 && (early || from >= 20000000)) await obsoleteRead.future;
        return [
          {'startUs': from, 'sourceUs': from, 'pcm': Uint8List((to - from) * 48000 ~/ 1000000 * 4)},
        ];
      });
      messenger.setMockMethodCallHandler(
        asr,
        (call) async => call.method == 'modelStatus'
            ? {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1}
            : {
                'language': 'en',
                'segments': [
                  {'startUs': 0, 'endUs': 1000000, 'text': 'Hello'},
                ],
              },
      );
      addTearDown(() {
        if (!obsoleteRead.isCompleted) obsoleteRead.complete();
        messenger.setMockMethodCallHandler(audio, null);
        messenger.setMockMethodCallHandler(asr, null);
      });
      var charges = 0;
      f.aiRequest = (_) async {
        final translation = ++charges == 1 ? '第一句' : '第二句';
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'finish_reason': 'stop',
                  'message': {
                    'content': jsonEncode({
                      'lines': [
                        {'id': 0, 'text': translation},
                      ],
                    }),
                  },
                },
              ],
            }),
          ),
          200,
        );
      };
      void open(int gen, {int? subtitleSwitchFrom}) => f.playback.open(
        _movie,
        gen,
        duration: Duration(seconds: early ? 43 : 40),
        position: Duration(seconds: gen == 2 ? (early ? 3 : 0) : 6),
        subtitleSwitchFrom: subtitleSwitchFrom,
        audio: [PlaybackTrack(id: '$gen:1', name: 'English', source: PlaybackTrackSource.embedded)],
        selectedAudioId: gen == 3 && change == 'audio' ? '$gen:8' : '$gen:1',
        subtitles: [PlaybackTrack(id: '$gen:2', name: 'old', source: PlaybackTrackSource.embedded)],
      );
      open(2);
      final firstCue = f.panel.changes.firstWhere((state) => state.ai?.cues.isNotEmpty == true);
      final started = f.panel.startAi();
      await (early ? firstRead.future : firstCue);
      expect(charges, early ? 0 : 1);
      await f.playback.selectSubtitle('2:2');
      final saved = f.panel.changes.firstWhere(
        (state) => state.generation == 3 && state.tracks.any((t) => t.save == SubtitleSaveState.failed),
      );
      if (change == 'seek') {
        f.audioBoundaries.add((
          sourceGeneration: 2,
          kind: SubtitleAudioBoundaryKind.seek,
          ready: false,
          position: const Duration(seconds: 6),
          streamIndex: null,
        ));
      }
      open(3, subtitleSwitchFrom: 2);
      obsoleteRead.complete();
      await saved;
      await started;
      final uninterrupted = change == 'subtitle' || early;
      final wantedReads = early
          ? [(3, 3000000), (3, 23000000)]
          : uninterrupted
          ? [(3, 20000000)]
          : [(3, 6000000), (3, 26000000)];
      expect(reads.where((r) => r.$1 == 3).toList(), wantedReads);
      expect(charges, uninterrupted ? 2 : 3);
      final chinese = f.playback.registered.values.single;
      expect(chinese, uninterrupted ? contains('第一句') : isNot(contains('第一句')));
      expect(chinese, contains('第二句'));
      expect(
        f.panel.snapshot.ai?.coverage.single.start,
        Duration(
          seconds: early
              ? 3
              : uninterrupted
              ? 0
              : 6,
        ),
      );
      expect(f.panel.snapshot.ai?.coverage.single.end, Duration(seconds: early ? 43 : 40));
    });
  }

  test('serial 115 audio uses the playback cache, leads playback and resumes one saved AI result', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final f = await _Fixture.open();
    addTearDown(f.close);
    f.mount();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const audio = MethodChannel('embyview/audio_control'), asr = MethodChannel('embyview/asr');
    var originReads = 0, transcriptions = 0;
    messenger.setMockMethodCallHandler(audio, (_) async {
      originReads++;
      throw StateError('Serial playback must not open another origin reader');
    });
    messenger.setMockMethodCallHandler(asr, (call) async {
      if (call.method == 'modelStatus') return {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1};
      transcriptions++;
      return {
        'language': 'fr',
        'segments': [
          {'startUs': 0, 'endUs': 1000000, 'text': 'Bonjour $transcriptions'},
        ],
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(audio, null);
      messenger.setMockMethodCallHandler(asr, null);
    });
    f.aiRequest = (_) async => http.Response(
      jsonEncode({
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {'content': '{"lines":[{"id":0,"text":"你好"}]}'},
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    f.playback.open(
      _movie,
      2,
      duration: const Duration(seconds: 16),
      address: Uri.https('cdn.115cdn.net', '/media'),
      audio: const [PlaybackTrack(id: '2:1', name: 'Japanese', language: 'ja', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '2:1',
    );
    void packet(int second) => f.playback.audioInput.pcm.add(
      NativePcmPacket(
        sourceGeneration: 2,
        timelineGeneration: 0,
        sourceTime: Duration(seconds: second),
        playbackTime: Duration(seconds: second),
        pcm: Uint8List(48000 * 4 * 4),
        discontinuity: false,
        dialogue: true,
      ),
    );
    final first = f.panel.startAi();
    await f.playback.audioInput.started.future;
    final live = f.playback.snapshot.selectedSubtitleId!;
    final ahead = f.panel.changes.firstWhere((state) => state.ai?.coverageEnd == const Duration(seconds: 8));
    packet(0);
    packet(4);
    expect((await ahead).ai!.state, AiRunState.generating);
    expect(f.playback.snapshot.position, Duration.zero);
    final savedPartial = f.panel.changes.firstWhere(
      (state) => state.tracks.any((t) => t.save == SubtitleSaveState.saved),
    );
    f.playback.audioInput.pcm.addError(PlatformException(code: 'audioTapInterrupted'));
    await first;
    await savedPartial;
    expect(f.panel.snapshot.ai?.state, AiRunState.failed);
    expect(f.panel.snapshot.tracks.single.trackId, live);
    expect(f.panel.snapshot.cues, hasLength(2));
    expect(f.panel.snapshot.tracks.single.isComplete, isFalse);
    final partial = await f.store.scan(
      SubtitleMedia.fromPlayback(f.playback.subtitleSource, duration: const Duration(seconds: 16)),
    );
    expect(partial.nasTracks.map((t) => t.language), unorderedEquals(['fr', 'zh']));
    final pair = partial.nasTracks.first.pairId;
    expect(pair, isNotNull);

    f.playback.audioInput.started = Completer<void>();
    final retry = f.panel.startAi();
    await f.playback.audioInput.started.future;
    expect(f.panel.snapshot.tracks.single.trackId, live);
    expect(f.panel.snapshot.cues, hasLength(2));
    final finished = f.panel.changes.firstWhere((state) => state.ai?.coverageEnd == const Duration(seconds: 16));
    for (final second in [0, 4, 8, 12]) {
      packet(second);
    }
    await finished;
    final saved = f.panel.changes.firstWhere(
      (state) =>
          state.ai?.state == AiRunState.completed &&
          state.tracks.length == 1 &&
          state.tracks.single.trackId != live &&
          state.tracks.single.save == SubtitleSaveState.saved,
    );
    await f.playback.audioInput.pcm.close();
    await retry;
    await saved;
    expect(originReads, 0);
    expect(transcriptions, 4);
    expect(f.playback.registered, hasLength(1));
    expect(f.panel.snapshot.tracks.single.isComplete, isTrue);
    final complete = await f.store.scan(
      SubtitleMedia.fromPlayback(f.playback.subtitleSource, duration: const Duration(seconds: 16)),
    );
    expect(complete.nasTracks, hasLength(2));
    expect(complete.nasTracks.every((t) => t.pairId == pair && t.isComplete), isTrue);
    expect(complete.nasTracks.singleWhere((t) => t.language == 'fr').document.cues, hasLength(4));
  });

  test('reopening an episode resumes a saved paired result under its existing track ID', () async {
    final f = await _Fixture.open();
    addTearDown(f.close);
    f.mount();
    f.autoSelect = false;
    final media = SubtitleMedia.fromPlayback(f.playback.subtitleSource, duration: const Duration(seconds: 8));
    for (final (language, text) in [('fr', 'Bonjour'), ('zh', '你好')]) {
      final track = await f.store.retain(
        media,
        SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', text)), format: 'srt'),
        language: language,
        origin: SubtitleOrigin.ai,
        pairId: 'saved-pair',
        coverage: const [TimeRange(start: Duration.zero, end: Duration(seconds: 4))],
      );
      expect((await f.store.save(track)).state, SubtitleSaveState.saved);
    }
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const audio = MethodChannel('embyview/audio_control'), asr = MethodChannel('embyview/asr');
    var reads = 0, transcriptions = 0;
    messenger.setMockMethodCallHandler(audio, (_) async {
      reads++;
      throw StateError('Unexpected independent read');
    });
    messenger.setMockMethodCallHandler(asr, (call) async {
      if (call.method == 'modelStatus') return {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1};
      transcriptions++;
      return {
        'language': 'fr',
        'segments': [
          {'startUs': 0, 'endUs': 1000000, 'text': 'Encore'},
        ],
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(audio, null);
      messenger.setMockMethodCallHandler(asr, null);
    });
    f.aiRequest = (_) async => http.Response(
      '''{"choices":[{"finish_reason":"stop","message":{"content":"{\\"lines\\":[{\\"id\\":0,\\"text\\":\\"Again\\"}]}"}}]}''',
      200,
    );
    final discovered = f.panel.changes.firstWhere(
      (state) =>
          state.generation == 2 &&
          state.tracks.length == 2 &&
          state.tracks.every((track) => track.save == SubtitleSaveState.saved),
    );
    f.playback.open(
      _movie,
      2,
      duration: const Duration(seconds: 8),
      address: Uri.https('115.com', '/movie'),
      audio: const [PlaybackTrack(id: '2:1', name: 'French', language: 'fre', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '2:1',
    );
    await discovered;
    final chinese = f.playback.snapshot.subtitleTracks.singleWhere((t) => t.language == 'zh').id;
    final run = f.panel.startAi();
    await f.playback.audioInput.started.future;
    expect(f.panel.snapshot.selectedTrackId, chinese);
    expect(f.panel.snapshot.tracks, hasLength(2));
    expect(f.panel.snapshot.cues?.single.text, 'Bonjour');
    final ahead = f.panel.changes.firstWhere((state) => state.ai?.coverageEnd == const Duration(seconds: 8));
    for (final second in [0, 4]) {
      f.playback.audioInput.pcm.add(
        NativePcmPacket(
          sourceGeneration: 2,
          timelineGeneration: 0,
          sourceTime: Duration(seconds: second),
          playbackTime: Duration(seconds: second),
          pcm: Uint8List(48000 * 4 * 4),
          discontinuity: false,
          dialogue: true,
        ),
      );
    }
    await ahead;
    final saving = f.panel.changes.firstWhere(
      (state) => state.tracks.any((t) => t.trackId == chinese && t.save == SubtitleSaveState.saving),
    );
    final finishing = f.playback.audioInput.pcm.close();
    await saving;
    final saved = f.panel.changes.firstWhere(
      (state) => state.tracks.any((t) => t.trackId == chinese && t.save == SubtitleSaveState.saved),
    );
    await finishing;
    await run;
    await saved;
    expect(reads, 0);
    expect(transcriptions, 1);
    expect(f.playback.snapshot.selectedSubtitleId, chinese);
    expect(f.playback.registered, hasLength(2));
    final scan = await f.store.scan(media);
    expect(scan.nasTracks.every((track) => track.pairId == 'saved-pair' && track.isComplete), isTrue);
    expect(scan.nasTracks.singleWhere((track) => track.language == 'zh').document.cues, hasLength(2));
  });

  test('normal playback end flushes a short final segment in the following mode', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('embyview/audio_control');
    final pcm = Uint8List(48000 * 4);
    fixture.aiRequest = (_) async => throw StateError('Unexpected translation for silence');
    const asr = MethodChannel('embyview/asr');
    var transcriptions = 0;
    messenger.setMockMethodCallHandler(asr, (call) async {
      if (call.method == 'modelStatus') return {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1};
      transcriptions++;
      return {'language': 'ja', 'segments': []};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(asr, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readIndependent');
      return [
        {'startUs': 0, 'sourceUs': 0, 'pcm': pcm},
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final catchingUp = fixture.panel.changes.firstWhere((state) => state.ai?.state == AiRunState.catchingUp);
    final run = fixture.panel.startAi();
    await fixture.playback.audioInput.started.future;
    await catchingUp;
    fixture.playback.audioInput.pcm.add(
      NativePcmPacket(
        sourceGeneration: 1,
        timelineGeneration: 0,
        sourceTime: Duration.zero,
        playbackTime: Duration.zero,
        pcm: pcm,
        discontinuity: false,
        dialogue: true,
      ),
    );
    fixture.playback.end();
    await run;
    expect(fixture.requestedAiKey, isTrue);
    expect(transcriptions, 1);
  });

  test('AI audio and its language follow the switched stream before the playback snapshot catches up', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('embyview/audio_control');
    final pcm = Uint8List(48000 * 4 * 12);
    int? streamIndex;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'readIndependent');
      streamIndex = (call.arguments as Map)['streamIndex'] as int?;
      return [
        {'startUs': 0, 'sourceUs': 0, 'pcm': pcm},
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const asr = MethodChannel('embyview/asr');
    messenger.setMockMethodCallHandler(
      asr,
      (call) async => call.method == 'modelStatus'
          ? {'state': 'ready', 'receivedBytes': 1, 'totalBytes': 1}
          : {
              'language': streamIndex == 1 ? 'ja' : 'en',
              'segments': [
                {'startUs': 0, 'endUs': 100000, 'text': 'Hello'},
              ],
            },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(asr, null));
    final requests = StreamController<(int?, String?)>();
    final heard = StreamIterator(requests.stream);
    final replies = <Completer<http.Response>>[];
    fixture.aiRequest = (request) {
      final instructions = jsonDecode(request.body)['messages'][0]['content'] as String;
      final language = RegExp(r'原文语言：(ja|en)').firstMatch(instructions)?.group(1);
      requests.add((streamIndex, language));
      final reply = Completer<http.Response>();
      replies.add(reply);
      return reply.future;
    };
    addTearDown(() async {
      for (final reply in replies) {
        if (!reply.isCompleted) reply.complete(http.Response('', 400));
      }
      await heard.cancel();
      await requests.close();
    });
    fixture.playback.open(
      _movie,
      2,
      duration: const Duration(seconds: 20),
      audio: const [
        PlaybackTrack(id: '2:1', name: 'Japanese', language: 'ja', source: PlaybackTrackSource.embedded),
        PlaybackTrack(id: '2:8', name: 'English', language: 'en', source: PlaybackTrackSource.embedded),
      ],
      selectedAudioId: '2:1',
    );
    final started = fixture.panel.startAi();
    expect(await heard.moveNext(), isTrue);
    expect(heard.current, (1, 'ja'));

    void switchedTo(int index) {
      for (final ready in [false, true]) {
        fixture.audioBoundaries.add((
          sourceGeneration: 2,
          kind: SubtitleAudioBoundaryKind.audioTrack,
          ready: ready,
          position: Duration.zero,
          streamIndex: ready ? index : null,
        ));
      }
    }

    await fixture.playback.selectSubtitle(null);
    switchedTo(8);
    expect(await heard.moveNext(), isTrue);
    expect(heard.current, (8, 'en'));
    expect(fixture.playback.snapshot.selectedSubtitleId, isNull);
    switchedTo(99);
    expect(await heard.moveNext(), isTrue);
    expect(heard.current, (99, 'en')); // Falls back to the detected language.
    // The engine may reopen the same media to switch a burned-in track or
    // change audio. Work follows the new source without reclaiming subtitles.
    fixture.playback.open(_movie, 3, duration: const Duration(seconds: 20));
    // Let a cancelled request return its slot in the shared translation pool.
    replies[0].complete(http.Response('', 400));
    expect(await heard.moveNext().timeout(const Duration(seconds: 3)), isTrue);
    expect(fixture.playback.snapshot.selectedSubtitleId, isNull);
    final live = fixture.playback.snapshot.subtitleTracks.single;
    expect(live.source, PlaybackTrackSource.ai);
    await fixture.playback.selectSubtitle(live.id);
    fixture.playback.open(_movie, 4, duration: const Duration(seconds: 20));
    replies[1].complete(http.Response('', 400));
    expect(await heard.moveNext().timeout(const Duration(seconds: 3)), isTrue);
    expect(fixture.playback.snapshot.selectedSubtitleId, fixture.playback.snapshot.subtitleTracks.single.id);
    expect(fixture.playback.snapshot.selectedSubtitleId, isNot(live.id));
    await fixture.panel.cancelAi();
    for (final reply in replies) {
      if (!reply.isCompleted) reply.complete(http.Response('', 400));
    }
    await started;
  });

  test('NAS auto-selection follows subtitleLanguages priority and SubtitleAutoMode', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    fixture.mount();
    await File('${fixture.root.path}/movie.zh.srt').writeAsString(_srt);
    await File('${fixture.root.path}/movie.ja.srt').writeAsString(_srt);
    await File('${fixture.root.path}/movie.en.srt').writeAsString(_srt);

    var gen = 2;
    void resetItem() => fixture.playback.open(const PlayTarget(itemId: 'other'), gen++);

    // 1. Prefers Japanese over Chinese when subtitleLanguages is ['ja', 'zh'].
    resetItem();
    fixture.subtitleLanguages = const ['ja', 'zh'];
    fixture.subtitleAutoMode = SubtitleAutoMode.always;
    final g1 = gen++;
    final pickedJaFuture = fixture.panel.changes
        .firstWhere((s) => s.generation == g1 && s.selectedTrackId != null)
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      g1,
      audio: [PlaybackTrack(id: '$g1:1', name: 'Japanese', language: 'jpn', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '$g1:1',
    );
    await pickedJaFuture;
    final pickedJa = fixture.playback.snapshot.subtitleTracks
        .singleWhere((t) => t.id == fixture.playback.snapshot.selectedSubtitleId);
    expect(pickedJa.language, 'ja');

    // 2. Upgrades a lower-priority initially selected English embedded track when NAS Chinese is higher priority.
    resetItem();
    fixture.subtitleLanguages = const ['zh', 'en'];
    fixture.subtitleAutoMode = SubtitleAutoMode.always;
    final g2 = gen++;
    final upgradedFuture = fixture.panel.changes
        .firstWhere((s) => s.generation == g2 && s.selectedTrackId != null && s.selectedTrackId != '$g2:5')
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      g2,
      subtitles: [
        PlaybackTrack(id: '$g2:5', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded),
      ],
      selectedSubtitleId: '$g2:5',
      audio: [PlaybackTrack(id: '$g2:1', name: 'English', language: 'eng', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '$g2:1',
    );
    await upgradedFuture;
    final upgradedZh = fixture.playback.snapshot.subtitleTracks
        .singleWhere((t) => t.id == fixture.playback.snapshot.selectedSubtitleId);
    expect(upgradedZh.language, 'zh');

    // 3. foreignOnly skips auto-selection when active audio matches user's native language.
    resetItem();
    fixture.audioLanguages = const ['zh'];
    fixture.subtitleLanguages = const ['zh', 'en'];
    fixture.subtitleAutoMode = SubtitleAutoMode.foreignOnly;
    final g3 = gen++;
    final loadedNativeFuture = fixture.panel.changes
        .firstWhere((s) => s.generation == g3 && s.tracks.length == 3)
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      g3,
      audio: [PlaybackTrack(id: '$g3:1', name: '国语', language: 'chi', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '$g3:1',
    );
    await loadedNativeFuture;
    await pumpEventQueue(times: 10);
    expect(fixture.playback.snapshot.selectedSubtitleId, isNull);

    // 4. foreignOnly enables preferred NAS subtitle when active audio is foreign.
    resetItem();
    final g4 = gen++;
    final foreignZhFuture = fixture.panel.changes
        .firstWhere((s) => s.generation == g4 && s.selectedTrackId != null)
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      g4,
      audio: [PlaybackTrack(id: '$g4:1', name: 'Japanese', language: 'jpn', source: PlaybackTrackSource.embedded)],
      selectedAudioId: '$g4:1',
    );
    await foreignZhFuture;
    final foreignZh = fixture.playback.snapshot.subtitleTracks
        .singleWhere((t) => t.id == fixture.playback.snapshot.selectedSubtitleId);
    expect(foreignZh.language, 'zh');

    // 5. Explicit off carried from previous episode prevents NAS auto-selection.
    resetItem();
    fixture.subtitleAutoMode = SubtitleAutoMode.always;
    final g5 = gen++;
    final explicitOffFuture = fixture.panel.changes
        .firstWhere((s) => s.generation == g5 && s.tracks.length == 3)
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      g5,
      subtitlesExplicitlyDisabled: true,
    );
    await explicitOffFuture;
    await pumpEventQueue(times: 10);
    expect(fixture.playback.snapshot.selectedSubtitleId, isNull);
  });

  test('NAS AI tracks are discovered even when reopening directly into seek buffering', () async {
    final fixture = await _Fixture.open();
    addTearDown(fixture.close);
    fixture.mount();
    fixture.autoSelect = false;
    final media = SubtitleMedia.fromPlayback(fixture.playback.subtitleSource, duration: const Duration(minutes: 25));
    final chinese = SubtitleDocument.parse(utf8.encode(_srt), format: 'srt');
    final original = SubtitleDocument.parse(utf8.encode(_srt.replaceFirst('中文字幕', 'English line')), format: 'srt');
    for (final (language, document) in [('zh', chinese), ('en', original)]) {
      final track = await fixture.store.retain(
        media,
        document,
        language: language,
        origin: SubtitleOrigin.ai,
        pairId: 'ai-pair',
        coverage: const [TimeRange(start: Duration(minutes: 10), end: Duration(minutes: 12))],
      );
      expect((await fixture.store.save(track)).state, SubtitleSaveState.saved);
    }

    final discovered = fixture.panel.changes
        .firstWhere(
          (state) =>
              state.generation == 2 &&
              state.tracks.length == 2 &&
              state.tracks.every((t) => t.origin == SubtitleOrigin.ai && t.save == SubtitleSaveState.saved),
        )
        .timeout(const Duration(seconds: 3));
    fixture.playback.open(
      _movie,
      2,
      phase: PlaybackPhase.buffering,
      position: const Duration(minutes: 11),
      duration: const Duration(minutes: 25),
    );
    final state = await discovered;
    expect(state.tracks, hasLength(2));

    final zhTrack = fixture.playback.snapshot.subtitleTracks.singleWhere((t) => t.language == 'zh');
    await fixture.playback.selectSubtitle(zhTrack.id);
    expect(fixture.panel.snapshot.cues?.single.text, 'English line');
    expect(fixture.panel.snapshot.cues?.single.translation, '中文字幕');
  });
}

class _Fixture {
  _Fixture(this.root);
  final Directory root;
  final playback = _Playback()..open(_movie, 1);
  late final SubtitleSources sources;
  late final BoundSubtitlePanel panel;
  late final SubtitleStore store;
  List<Map<String, dynamic>> streams = [];
  final documents = <int, SubtitleDocument>{};
  final loadedDocumentIndices = <int>[];
  final audioBoundaries = StreamController<SubtitleAudioBoundary>.broadcast(sync: true);
  Future<http.Response> Function(http.Request)? aiRequest;
  bool get autoSelect => subtitleAutoMode != SubtitleAutoMode.off;
  set autoSelect(bool value) => subtitleAutoMode = value ? SubtitleAutoMode.always : SubtitleAutoMode.off;
  SubtitleAutoMode subtitleAutoMode = SubtitleAutoMode.always;
  List<String> audioLanguages = const [];
  List<String> subtitleLanguages = const ['zh', 'ja', 'en'];
  Completer<SubtitleItem>? lookup;
  Completer<http.Response>? download;
  final downloading = Completer<void>();
  bool requestedAiKey = false;
  MediaFolderStatus status = const MediaFolderStatus(state: MediaFolderState.unconfigured);

  static Future<_Fixture> open({bool supportsLocalAsr = true}) async {
    final root = await Directory.current.createTemp('.subtitle-composition-');
    await File('${root.path}/movie.strm').writeAsString('https://example.test/media');
    final fixture = _Fixture(root);
    fixture.sources = SubtitleSources(readSecret: (_) async => null, client: MockClient(fixture.request));
    fixture.store = SubtitleStore(
      mediaDirectory: () => LocalMediaDirectory.open(fixture.status),
      localDirectory: () async => Directory('${root.path}/cache'),
    );
    fixture.panel = BoundSubtitlePanel(
      session: fixture.playback,
      input: fixture.playback,
      store: fixture.store,
      loadItem: (id, _) async =>
          fixture.lookup?.future ??
          (
            item: {'Name': id},
            source: fixture.playback.subtitleSource,
            streams: fixture.streams,
            duration: fixture.playback.snapshot.duration,
            audioIndex: null,
          ),
      loadDocument: (_, stream) async {
        final index = stream['Index'];
        if (index is int) fixture.loadedDocumentIndices.add(index);
        return fixture.documents[index];
      },
      sources: fixture.sources,
      processor: SubtitleAiProcessor(
        readTranslationKey: (_) async {
          fixture.requestedAiKey = true;
          return fixture.aiRequest == null ? null : 'mock-key';
        },
        meter: <T>(_, invoke) async => (await invoke()).value,
        clientFactory: () => MockClient(fixture.aiRequest ?? (_) async => http.Response('', 503)),
      ),
      preferences: () => LocalPreferences(
        audioLanguages: fixture.audioLanguages,
        subtitleLanguages: fixture.subtitleLanguages,
        subtitleAutoMode: fixture.subtitleAutoMode,
        subtitleSources: const {SubtitleSource.xunlei},
      ),
      onClosed: () {},
      boundaries: fixture.audioBoundaries.stream,
      supportsLocalAsr: supportsLocalAsr,
    );
    return fixture;
  }

  Future<http.Response> request(http.Request request) async {
    if (request.url.host == 'api-shoulei-ssl.xunlei.com') {
      return http.Response(
        jsonEncode({
          'code': 0,
          'data': [
            {
              'name': 'movie.srt',
              'languages': ['zh'],
              'ext': 'srt',
              'url': 'https://subtitle.v.geilijiasu.com/movie.srt',
            },
            {'name': 'movie.ttml', 'ext': 'ttml', 'url': 'https://subtitle.v.geilijiasu.com/movie.ttml'},
          ],
        }),
        200,
      );
    }
    expect(request.url.host, 'subtitle.v.geilijiasu.com');
    if (!downloading.isCompleted) downloading.complete();
    return download?.future ?? http.Response.bytes(utf8.encode(_srt), 200);
  }

  void mount() => status = MediaFolderStatus(state: MediaFolderState.authorized, localRoot: root.path, writable: true);
  Future<void> close() async {
    await panel.close();
    sources.close();
    await playback.events.close();
    await playback.audioInput.pcm.close();
    await audioBoundaries.close();
    if (await root.exists()) await root.delete(recursive: true);
  }
}

class _Playback implements PlaybackSession, PlaybackSubtitleInput {
  final events = StreamController<PlaybackSnapshot>.broadcast(sync: true);
  @override
  Stream<PlaybackSnapshot> get changes => events.stream;
  @override
  Stream<PlaybackSubtitleSource?> get subtitleSources => const Stream.empty();
  @override
  late PlaybackSnapshot snapshot;
  @override
  late PlaybackSubtitleSource subtitleSource;
  @override
  final _Audio audioInput = _Audio();
  String? rendered, liveTrack, previousTrack;
  @override
  int subtitleSelectionRevision = 0;
  Completer<void>? registrationGate;
  final registrationStarted = Completer<void>();
  final registered = <String, String>{};
  void Function()? onExternalSelection;

  void open(
    PlayTarget target,
    int generation, {
    PlaybackPhase phase = PlaybackPhase.playing,
    List<PlaybackTrack> subtitles = const [],
    String? selectedSubtitleId,
    String? secondarySubtitleId,
    List<PlaybackTrack> audio = const [],
    String? selectedAudioId,
    Duration duration = const Duration(seconds: 10),
    Duration position = Duration.zero,
    int? subtitleSwitchFrom,
    String mediaSourceId = 'source',
    bool subtitlesExplicitlyDisabled = false,
    Uri? address,
  }) {
    subtitleSource = PlaybackSubtitleSource(
      generation: generation,
      target: target,
      mediaSourceId: mediaSourceId,
      address: address ?? Uri.https('example.test', '/media'),
      itemFilePath: '/mnt/media/${target.itemId}.strm',
      subtitleSwitchFrom: subtitleSwitchFrom,
      subtitlesExplicitlyDisabled: subtitlesExplicitlyDisabled,
      headers: const {},
      userAgent: 'Mozilla/5.0',
    );
    rendered = null;
    liveTrack = null;
    previousTrack = null;
    registered.clear();
    snapshot = PlaybackSnapshot(
      generation: generation,
      target: target,
      mediaSourceId: mediaSourceId,
      phase: phase,
      duration: duration,
      position: position,
      subtitleTracks: subtitles,
      selectedSubtitleId: selectedSubtitleId,
      secondarySubtitleId: secondarySubtitleId,
      audioTracks: audio,
      selectedAudioId: selectedAudioId,
    );
    events.add(snapshot);
  }

  void _publish(
    String? selected,
    List<PlaybackTrack> tracks, {
    Object? secondary = _keepSecondary,
  }) {
    rendered = registered[selected];
    final nextSecondary = identical(secondary, _keepSecondary)
        ? snapshot.secondarySubtitleId
        : secondary as String?;
    snapshot = PlaybackSnapshot(
      generation: snapshot.generation,
      target: snapshot.target,
      mediaSourceId: snapshot.mediaSourceId,
      phase: snapshot.phase,
      duration: snapshot.duration,
      position: snapshot.position,
      subtitleTracks: tracks,
      selectedSubtitleId: selected,
      secondarySubtitleId: nextSecondary,
      subtitleOverlayId: selected == liveTrack ? liveTrack : null,
      audioTracks: snapshot.audioTracks,
      selectedAudioId: snapshot.selectedAudioId,
    );
    events.add(snapshot);
  }

  static const _keepSecondary = Object();

  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {
    _publish(snapshot.selectedSubtitleId, snapshot.subtitleTracks, secondary: trackId);
  }

  @override
  Future<void> selectSubtitle(String? trackId) async {
    subtitleSelectionRevision++;
    if (trackId != null && registered.containsKey(trackId) && onExternalSelection != null) {
      final transition = onExternalSelection!;
      onExternalSelection = null;
      transition();
      return;
    }
    if (trackId != null && trackId == liveTrack && snapshot.selectedSubtitleId != liveTrack) {
      previousTrack = snapshot.selectedSubtitleId;
    }
    _publish(trackId, snapshot.subtitleTracks);
  }

  @override
  Future<void> setLiveSubtitle(String trackId, {required int generation, required bool select}) async {
    if (snapshot.generation != generation) throw const EmbyViewFailure('播放已变更。');
    final previous = liveTrack;
    if (select && (previous == null || previous != snapshot.selectedSubtitleId)) {
      previousTrack = snapshot.selectedSubtitleId;
    }
    liveTrack = trackId;
    final selected = select || previous != null && snapshot.selectedSubtitleId == previous;
    if (selected) subtitleSelectionRevision++;
    _publish(selected ? trackId : snapshot.selectedSubtitleId, [
      ...snapshot.subtitleTracks.where((t) => t.id != previous && t.id != trackId),
      PlaybackTrack(id: trackId, name: '简体中文 · AI 生成', language: 'zh', source: PlaybackTrackSource.ai),
    ]);
  }

  @override
  Future<void> endLiveSubtitle(String trackId, {String? replacementId}) async {
    if (trackId != liveTrack) return;
    liveTrack = null;
    _publish(
      snapshot.selectedSubtitleId == trackId ? replacementId ?? previousTrack : snapshot.selectedSubtitleId,
      snapshot.subtitleTracks.where((t) => t.id != trackId || replacementId == trackId).toList(),
    );
  }

  void end() {
    snapshot = PlaybackSnapshot(generation: snapshot.generation, target: snapshot.target, phase: PlaybackPhase.ended);
    events.add(snapshot);
  }

  @override
  Future<String> registerExternalSubtitle(
    String url, {
    required int generation,
    String? title,
    String? language,
    String? codec,
    String? contentKey,
    String? liveTrackId,
    PlaybackTrackSource source = PlaybackTrackSource.online,
  }) async {
    if (!registrationStarted.isCompleted) registrationStarted.complete();
    await registrationGate?.future;
    final id = liveTrackId != null && registered.containsKey(liveTrackId)
        ? liveTrackId : '$generation:external${registered.length}';
    final text = await File.fromUri(Uri.parse(url)).readAsString();
    if (generation != snapshot.generation || liveTrackId != null && liveTrackId != liveTrack) {
      throw const EmbyViewFailure('播放或生成已变更。');
    }
    registered[id] = text;
    _publish(snapshot.selectedSubtitleId, [
      ...snapshot.subtitleTracks.where((track) => track.id != id),
      PlaybackTrack(id: id, name: title ?? 'subtitle', language: language, source: source, format: codec),
    ]);
    return id;
  }

  @override
  Future<void> reconcileIndexedSubtitle({
    required int generation,
    required String indexedTrackId,
    required String contentKey,
  }) async {}

  @override
  Future<void> selectAutomaticSubtitle(String? trackId) => selectSubtitle(trackId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Audio extends NativePlaybackAudioInput {
  var started = Completer<void>();
  final pcm = StreamController<NativePcmPacket>.broadcast(sync: true);
  @override
  Stream<NativePcmPacket> get packets => pcm.stream;
  @override
  Future<bool> start({bool dialogue = true}) async {
    if (!started.isCompleted) started.complete();
    return true;
  }

  @override
  Future<void> stop() async {}
}
