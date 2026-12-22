import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:moonfin/embyview/contracts/common.dart';
import 'package:moonfin/embyview/contracts/internal/playback_kernel.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/playback/media_kit_native_playback.dart';
import 'package:moonfin/playback/hdr_output_controller.dart';
import 'package:moonfin/playback/hdr_video_window.dart';
import 'package:moonfin/playback/media_kit_player_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/playback/hdr_overlay_capture.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNativePlayer extends Fake implements NativePlayer {
  @override
  PlayerConfiguration get configuration => const PlayerConfiguration();

  final List<List<String>> commands = [];
  final Map<String, String> properties = {'sub-visibility': 'yes'};
  Completer<void>? commandGate;
  Object? commandError;

  @override
  Future<void> command(
    List<String> args, {
    bool waitForInitialization = true,
  }) async {
    commands.add(List<String>.of(args));
    final gate = commandGate;
    if (gate != null) {
      await gate.future;
    }
    if (commandError != null) {
      throw commandError!;
    }
  }

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    properties[property] = value;
  }

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async {
    return properties[property] ?? '';
  }

  @override
  Future<void> observeProperty(
    String property,
    Future<void> Function(String) listener, {
    bool waitForInitialization = true,
  }) async {}
}

class _FakeStreams extends Fake implements PlayerStream {
  final tracksController = StreamController<Tracks>.broadcast();
  final videoParamsController = StreamController<VideoParams>.broadcast();
  final positionController = StreamController<Duration>.broadcast();
  final playingController = StreamController<bool>.broadcast();
  final subtitleController = StreamController<List<String>>.broadcast();
  final audioDevicesController =
      StreamController<List<AudioDevice>>.broadcast();
  final audioDeviceController = StreamController<AudioDevice>.broadcast();

  @override
  Stream<Tracks> get tracks => tracksController.stream;

  @override
  Stream<VideoParams> get videoParams => videoParamsController.stream;

  @override
  Stream<Duration> get position => positionController.stream;

  @override
  Stream<bool> get playing => playingController.stream;

  @override
  Stream<List<String>> get subtitle => subtitleController.stream;

  @override
  Stream<List<AudioDevice>> get audioDevices => audioDevicesController.stream;

  @override
  Stream<AudioDevice> get audioDevice => audioDeviceController.stream;

  @override
  Stream<int?> get width => const Stream.empty();

  @override
  Stream<int?> get height => const Stream.empty();

  @override
  Stream<bool> get completed => const Stream.empty();

  @override
  Stream<bool> get buffering => const Stream.empty();

  @override
  Stream<Duration> get duration => const Stream.empty();

  @override
  Stream<Duration> get buffer => const Stream.empty();

  @override
  Stream<double> get volume => const Stream.empty();

  @override
  Stream<double> get rate => const Stream.empty();

  @override
  Stream<double> get pitch => const Stream.empty();

  @override
  Stream<Playlist> get playlist => const Stream.empty();

  @override
  Stream<String> get error => const Stream.empty();

  @override
  Stream<PlayerLog> get log => const Stream.empty();

  @override
  Stream<AudioParams> get audioParams => const Stream.empty();

  @override
  Stream<double?> get audioBitrate => const Stream.empty();

  @override
  Stream<Track> get track => const Stream.empty();

  Future<void> close() async {
    await tracksController.close();
    await videoParamsController.close();
    await positionController.close();
    await playingController.close();
    await subtitleController.close();
    await audioDevicesController.close();
    await audioDeviceController.close();
  }
}

class _FakePlayer extends Fake implements Player {
  _FakePlayer({
    PlatformPlayer? platform,
    PlayerState? initialState,
  }) : platform = platform ?? _FakeNativePlayer(),
       _state = initialState ?? const PlayerState();

  @override
  final PlatformPlayer platform;

  _FakeNativePlayer get native => platform as _FakeNativePlayer;

  @override
  final _FakeStreams stream = _FakeStreams();

  PlayerState _state;

  @override
  PlayerState get state => _state;

  set state(PlayerState value) => _state = value;

  final List<AudioDevice> selectedAudioDevices = [];
  Object? setAudioDeviceError;

  @override
  Future<void> setAudioDevice(AudioDevice audioDevice) async {
    if (setAudioDeviceError != null) {
      throw setAudioDeviceError!;
    }
    selectedAudioDevices.add(audioDevice);
    _state = _state.copyWith(audioDevice: audioDevice);
    stream.audioDeviceController.add(audioDevice);
  }

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
  }) async {}

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    _state = _state.copyWith(track: _state.track.copyWith(subtitle: track));
  }

  @override
  Future<void> dispose() => stream.close();
}

class _FakeHdrVideoWindow extends HdrVideoWindow {
  final List<({Object presenter, Rect rect})> claims = [];
  final List<Object> releases = [];

  @override
  Future<void> claim(Object presenter, Rect rect) async {
    claimedBy.value = presenter;
    claims.add((presenter: presenter, rect: rect));
  }

  @override
  Future<void> release(Object presenter) async {
    if (!identical(claimedBy.value, presenter)) return;
    claimedBy.value = null;
    releases.add(presenter);
  }
}

class _FakeVideoController extends Fake implements VideoController {
  _FakeVideoController(this.player);

  @override
  final Player player;

  @override
  final ValueNotifier<int?> id = ValueNotifier<int?>(null);

  @override
  final ValueNotifier<Rect?> rect = ValueNotifier<Rect?>(null);

  @override
  final ValueNotifier<PlatformVideoController?> notifier =
      ValueNotifier<PlatformVideoController?>(null);

  final Completer<void> firstFrameCompleter = Completer<void>();

  @override
  Future<void> get waitUntilFirstFrameRendered => firstFrameCompleter.future;
}

class _FakeBackendWithController extends Fake implements MediaKitPlayerBackend {
  _FakeBackendWithController({
    required this.player,
    required this.videoController,
    required HdrVideoWindow hdrWindow,
  }) : hdrOutput = HdrOutputController(window: hdrWindow);

  @override
  final Player player;

  @override
  final VideoController? videoController;

  @override
  final HdrOutputController hdrOutput;

  final List<Object> ensuredPresenters = [];
  final List<Object> releasedPresenters = [];

  @override
  Future<void> ensureNativeHdrForPresenter(Object presenter) async {
    hdrOutput.presenter = presenter;
    ensuredPresenters.add(presenter);
  }

  @override
  Future<void> releaseNativeHdrPresenter(Object presenter) async {
    if (identical(hdrOutput.presenter, presenter)) {
      hdrOutput.presenter = null;
    }
    releasedPresenters.add(presenter);
  }

  @override
  Future<void> setEmbyViewNativeSubtitlesSuppressed(bool suppressed) async {
    final native = player.platform;
    if (native is NativePlayer) {
      await native.setProperty('sub-visibility', suppressed ? 'no' : 'yes');
    }
  }
}

Future<void> _flush() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlayer player;
  late UserPreferences prefs;
  late MediaKitPlayerBackend backend;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    player = _FakePlayer();
    backend = MediaKitPlayerBackend.forTesting(player, prefs);
  });

  tearDown(() {
    backend.dispose();
    prefs.dispose();
  });

  group('C3.1 video surface, first frame, and seamless external subtitles', () {
    test('supportsDirectPlayAudioSwitch is true for zero-reopen audio switching', () {
      expect(backend.supportsRuntimeTrackSelection, isTrue);
      expect(backend.supportsDirectPlayAudioSwitch, isTrue);
    });

    testWidgets(
      'renders Video in SDR and switches to HdrVideoGeometry claiming/releasing window when HDR engages',
      (tester) async {
        final hdrWindow = _FakeHdrVideoWindow();
        final videoController = _FakeVideoController(player);
        final fakeBackend = _FakeBackendWithController(
          player: player,
          videoController: videoController,
          hdrWindow: hdrWindow,
        );
        final port = MediaKitNativePlayback(fakeBackend);
        addTearDown(port.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 360,
              child: port.videoSurface(zoomMode: VideoZoomMode.fill),
            ),
          ),
        );
        await tester.pump();

        final video = tester.widget<Video>(find.byType(Video));
        expect(video.controller, same(videoController));
        expect(video.controls, same(NoVideoControls));
        expect(video.subtitleViewConfiguration.visible, isFalse);
        expect(video.fit, BoxFit.cover);
        expect(video.fill, const Color(0xFF000000));
        expect(video.pauseUponEnteringBackgroundMode, isFalse);
        expect(find.byType(HdrVideoGeometry), findsNothing);

        // Engage native HDR output -> switches to HdrVideoGeometry and claims window.
        fakeBackend.hdrOutput.status.value = HdrOutputStatus.active;
        await tester.pump();
        await tester.pump();

        expect(find.byType(HdrVideoGeometry), findsOneWidget);
        expect(find.byType(Video), findsNothing);
        expect(hdrWindow.claims, isNotEmpty);
        expect(hdrWindow.claims.last.rect.width, greaterThan(0));
        expect(hdrWindow.claims.last.rect.height, greaterThan(0));

        // Disengage -> releases window and returns to Video.
        fakeBackend.hdrOutput.status.value = HdrOutputStatus.contentIsSdr;
        await tester.pump();

        expect(find.byType(Video), findsOneWidget);
        expect(find.byType(HdrVideoGeometry), findsNothing);
        expect(hdrWindow.releases, isNotEmpty);

        // Unmount cleans up presenter.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(fakeBackend.releasedPresenters, isNotEmpty);
      },
    );

    testWidgets(
      'falls back to black ColoredBox when videoController is null in SDR',
      (tester) async {
        final port = MediaKitNativePlayback(backend);
        addTearDown(port.dispose);

        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: port.videoSurface(zoomMode: VideoZoomMode.fit),
          ),
        );

        final box = tester.widget<ColoredBox>(find.byType(ColoredBox));
        expect(box.color, const Color(0xFF000000));
      },
    );

    test('configureNextSource resets firstFrame and publishes on videoParams / playing / waitUntilFirstFrameRendered', () async {
      final hdrWindow = _FakeHdrVideoWindow();
      final videoController = _FakeVideoController(player);
      final fakeBackend = _FakeBackendWithController(
        player: player,
        videoController: videoController,
        hdrWindow: hdrWindow,
      );
      final port = MediaKitNativePlayback(fakeBackend);
      addTearDown(port.dispose);

      final snapshots = <NativePlaybackSnapshot>[];
      final sub = port.changes.listen(snapshots.add);
      addTearDown(sub.cancel);

      port.configureNextSource(sourceGeneration: 1);
      expect(port.snapshot.sourceGeneration, 1);
      expect(port.snapshot.firstFrame, isFalse);

      // Zero dimensions do not trigger firstFrame.
      player.stream.videoParamsController.add(const VideoParams(w: 0, h: 0));
      await _flush();
      expect(port.snapshot.firstFrame, isFalse);

      // Valid dimensions trigger firstFrame once.
      player.stream.videoParamsController.add(const VideoParams(w: 3840, h: 2160));
      await _flush();
      expect(port.snapshot.firstFrame, isTrue);
      expect(snapshots.where((s) => s.firstFrame).length, 1);

      // Next generation resets firstFrame, then waitUntilFirstFrameRendered sets it.
      port.configureNextSource(sourceGeneration: 2);
      expect(port.snapshot.sourceGeneration, 2);
      expect(port.snapshot.firstFrame, isFalse);
      videoController.firstFrameCompleter.complete();
      await _flush();
      expect(port.snapshot.firstFrame, isTrue);

      // Next generation triggered by playing == true.
      port.configureNextSource(sourceGeneration: 3);
      expect(port.snapshot.firstFrame, isFalse);
      player.stream.playingController.add(true);
      await _flush();
      expect(port.snapshot.firstFrame, isTrue);
    });

    test('Windows raises subtitles above the controls and puts them back', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final port = MediaKitNativePlayback(backend);
      addTearDown(port.dispose);
      final view = PlatformDispatcher.instance.implicitView!;
      final height = view.physicalSize.height / view.devicePixelRatio;

      await port.setSubtitleSafeInsets(EdgeInsets.only(bottom: height * 0.18));
      expect(player.native.properties['sub-pos'], '82');
      // mpv ignores sub-pos for ASS and image tracks while the override is 'no',
      // and selecting a track writes the override again.
      expect(player.native.properties['sub-ass-override'], 'yes');
      await backend.configureSubtitleStyle(fontSize: 20);
      expect(player.native.properties['sub-ass-override'], 'yes');
      await port.setSubtitleSafeInsets(EdgeInsets.zero);
      expect(player.native.properties['sub-pos'], '100');
      expect(player.native.properties['sub-ass-override'], 'no');
      debugDefaultTargetPlatformOverride = null;
    });

    test('hasMountedSubtitle is true and loadExternalSubtitle converts file:// URIs and calls mpv sub-add without reopening', () async {
      final port = MediaKitNativePlayback(backend);
      addTearDown(port.dispose);

      port.configureNextSource(sourceGeneration: 4);
      expect(port.hasMountedSubtitle('file:///C:/Users/demo/sub.srt'), isTrue);
      expect(port.hasMountedSubtitle('https://example.test/sub.ass'), isTrue);

      port.stageAdditionalSubtitles([
        (
          url: 'file:///C:/Users/demo/sub.srt',
          title: '简体中文',
          language: 'zh',
          codec: 'srt',
        ),
      ]);

      await port.loadExternalSubtitle(
        'file:///C:/Users/demo/sub.srt',
        sourceGeneration: 4,
      );
      await port.loadExternalSubtitle(
        'https://example.test/sub.ass',
        title: 'English',
        language: 'eng',
        sourceGeneration: 4,
        select: false,
      );

      expect(player.native.commands, [
        ['sub-add', r'C:\Users\demo\sub.srt', 'select', '简体中文', 'zh'],
        ['sub-add', 'https://example.test/sub.ass', 'auto', 'English', 'eng'],
      ]);
    });

    test('loadExternalSubtitle throws NativeSubtitleSelectionFailed on stale generation, superseded revision, or mpv failure', () async {
      final port = MediaKitNativePlayback(backend);
      addTearDown(port.dispose);

      port.configureNextSource(sourceGeneration: 5);

      // Stale sourceGeneration.
      await expectLater(
        port.loadExternalSubtitle(
          'https://example.test/sub.srt',
          sourceGeneration: 4,
        ),
        throwsA(isA<NativeSubtitleSelectionFailed>()),
      );

      // Superseded mid-flight.
      final gate = Completer<void>();
      player.native.commandGate = gate;
      final pending = port.loadExternalSubtitle(
        'https://example.test/sub.srt',
        sourceGeneration: 5,
      );
      await _flush();
      await port.supersedeExternalSubtitleSelection();
      gate.complete();
      await expectLater(pending, throwsA(isA<NativeSubtitleSelectionFailed>()));

      // mpv command failure.
      player.native.commandGate = null;
      player.native.commandError = StateError('mpv sub-add failed');
      await expectLater(
        port.loadExternalSubtitle(
          'https://example.test/sub.srt',
          sourceGeneration: 5,
        ),
        throwsA(isA<NativeSubtitleSelectionFailed>()),
      );
    });
  });

  group('C3.2 learning subtitle capture', () {
    test('toggles sub-visibility, forwards LiveNativeSubtitleCue, and restores visibility on disable/configureNextSource/dispose', () async {
      final port = MediaKitNativePlayback(backend);

      port.configureNextSource(sourceGeneration: 7);
      final cues = <({int sourceGeneration, LiveNativeSubtitleCue? cue})>[];
      final sub = port.subtitleCues.listen(cues.add);
      addTearDown(sub.cancel);

      // Ignored while capture is disabled.
      player.stream.subtitleController.add(['Ignored line']);
      await _flush();
      expect(cues, isEmpty);

      // Enable capture with hideNative: true -> hides mpv subtitles and forwards cues.
      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');

      player.state = player.state.copyWith(
        position: const Duration(seconds: 42),
      );
      player.stream.subtitleController.add(['Hello world', '你好世界']);
      await _flush();

      expect(cues, hasLength(1));
      expect(cues.single.sourceGeneration, 7);
      expect(cues.single.cue?.primaryText, 'Hello world');
      expect(cues.single.cue?.secondaryText, '你好世界');
      expect(cues.single.cue?.start, const Duration(seconds: 42));

      // Empty subtitle clears current cue.
      player.stream.subtitleController.add(['', '']);
      await _flush();
      expect(cues, hasLength(2));
      expect(cues.last.cue, isNull);

      // Disable restores sub-visibility=yes and stops forwarding.
      await port.setLearningSubtitleCapture(enabled: false, hideNative: false);
      expect(player.native.properties['sub-visibility'], 'yes');
      player.stream.subtitleController.add(['After disable']);
      await _flush();
      expect(cues, hasLength(2));

      // configureNextSource also restores sub-visibility=yes.
      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');
      port.configureNextSource(sourceGeneration: 8);
      await _flush();
      expect(player.native.properties['sub-visibility'], 'yes');

      // dispose restores sub-visibility=yes.
      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');
      await port.dispose();
      expect(player.native.properties['sub-visibility'], 'yes');
    });

    test('native subtitle suppression survives 500ms deferred enable, play, external sub-add, and subtitle track switches', () async {
      final port = MediaKitNativePlayback(backend);

      port.configureNextSource(sourceGeneration: 9);
      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');

      // play() schedules the 500ms delayed _enableNativeSubtitleRendering() pass.
      await backend.play('https://example.test/video.mkv');
      expect(player.native.properties['sub-visibility'], 'no');

      // External subtitle selection re-asserts suppression after sub-add.
      await port.loadExternalSubtitle(
        'https://example.test/sub.srt',
        sourceGeneration: 9,
      );
      expect(player.native.properties['sub-visibility'], 'no');

      // Runtime embedded subtitle switch must keep sub-visibility=no.
      player.state = player.state.copyWith(
        tracks: Tracks(
          subtitle: [
            SubtitleTrack.no(),
            const SubtitleTrack('1', 'zh', 'Chinese'),
          ],
        ),
      );
      await backend.setSubtitleTrack(1);
      expect(player.native.properties['sub-visibility'], 'no');

      // Wait past the 500ms deferred _enableNativeSubtitleRendering() timer.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(player.native.properties['sub-visibility'], 'no');

      // Disabling capture restores sub-visibility=yes.
      await port.setLearningSubtitleCapture(enabled: false, hideNative: false);
      expect(player.native.properties['sub-visibility'], 'yes');

      // Re-enable and verify dispose also restores sub-visibility=yes.
      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');
      await port.dispose();
      expect(player.native.properties['sub-visibility'], 'yes');
    });

    test('replays current on-screen subtitle cue immediately when capture is enabled', () async {
      final port = MediaKitNativePlayback(backend);
      addTearDown(port.dispose);

      port.configureNextSource(sourceGeneration: 10);
      final cues = <({int sourceGeneration, LiveNativeSubtitleCue? cue})>[];
      final sub = port.subtitleCues.listen(cues.add);
      addTearDown(sub.cancel);

      player.state = player.state.copyWith(
        position: const Duration(seconds: 5),
        subtitle: const ['First line on screen', '首句在屏字幕'],
      );

      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      await _flush();

      expect(cues, hasLength(1));
      expect(cues.single.sourceGeneration, 10);
      expect(cues.single.cue?.primaryText, 'First line on screen');
      expect(cues.single.cue?.secondaryText, '首句在屏字幕');
      expect(cues.single.cue?.start, const Duration(seconds: 5));
    });

    test('native subtitle suppression also hides secondary-sub-visibility across setSecondarySubtitle and restores on disable', () async {
      final port = MediaKitNativePlayback(backend);
      addTearDown(port.dispose);

      player.native.properties['track-list'] =
          '[{"id":1,"type":"sub","external":false,"codec":"subrip"},'
          '{"id":2,"type":"sub","external":false,"codec":"subrip"}]';
      port.configureNextSource(sourceGeneration: 11);
      await backend.play('https://example.test/video.mkv');

      await backend.setSecondarySubtitle(embeddedTrackId: 2);
      expect(player.native.properties['secondary-sid'], '2');
      expect(player.native.properties['secondary-sub-visibility'], 'yes');

      await port.setLearningSubtitleCapture(enabled: true, hideNative: true);
      expect(player.native.properties['sub-visibility'], 'no');
      expect(player.native.properties['secondary-sub-visibility'], 'no');

      // Re-selecting a secondary track while suppressed must keep native secondary hidden.
      await backend.setSecondarySubtitle(embeddedTrackId: 1);
      expect(player.native.properties['secondary-sid'], '1');
      expect(player.native.properties['secondary-sub-visibility'], 'no');

      // Disabling suppression restores both primary and active secondary visibility.
      await port.setLearningSubtitleCapture(enabled: false, hideNative: false);
      expect(player.native.properties['sub-visibility'], 'yes');
      expect(player.native.properties['secondary-sub-visibility'], 'yes');

      // Clearing secondary subtitle hides secondary-sub-visibility again.
      await backend.setSecondarySubtitle();
      expect(player.native.properties['secondary-sid'], 'no');
      expect(player.native.properties['secondary-sub-visibility'], 'no');
    });
  });

  group('C3.3 audio outputs, settings launch, and capability flags', () {
    test('tracks audioDevices/audioDevice live, selects output, launches ms-settings:sound, and reports honest capabilities', () async {
      final launchedUris = <Uri>[];
      var launchResult = true;

      player.state = player.state.copyWith(
        audioDevices: [
          AudioDevice.auto(),
          const AudioDevice('wasapi/hdmi-1', 'DENON-AVR (NVIDIA High Definition Audio)'),
        ],
        audioDevice: AudioDevice.auto(),
      );

      final port = MediaKitNativePlayback(
        backend,
        launchExternalUri: (uri) async {
          launchedUris.add(uri);
          return launchResult;
        },
      );
      addTearDown(port.dispose);

      // Honest capability flags.
      expect(port.snapshot.anime4k.supported, isFalse);
      expect(port.snapshot.anime4k.state, Anime4kState.unsupported);
      expect(port.snapshot.frameRate.mode, FrameRateMode.off);
      expect(port.snapshot.frameRate.state, FrameRateState.unsupported);
      expect(port.snapshot.pictureInPictureSupported, isFalse);
      expect(port.fullscreenSupported, isFalse);

      // Initial audio output snapshot.
      expect(port.snapshot.audioOutput.switchingSupported, isTrue);
      expect(port.snapshot.audioOutput.current?.id, 'auto');
      expect(port.snapshot.audioOutput.current?.name, '系统默认');
      expect(port.snapshot.audioOutput.devices, hasLength(2));
      expect(port.snapshot.audioOutput.devices[1].kind, AudioOutputKind.hdmi);

      // Live updates from audioDevices & audioDevice streams.
      player.stream.audioDevicesController.add([
        AudioDevice.auto(),
        const AudioDevice('wasapi/hdmi-1', 'DENON-AVR (HDMI)'),
        const AudioDevice('wasapi/bt-1', 'WH-1000XM5 Bluetooth'),
        const AudioDevice('wasapi/spk-1', 'Speakers (Realtek Audio)'),
      ]);
      player.stream.audioDeviceController.add(
        const AudioDevice('wasapi/bt-1', 'WH-1000XM5 Bluetooth'),
      );
      await _flush();

      expect(port.snapshot.audioOutput.devices, hasLength(4));
      expect(port.snapshot.audioOutput.devices[2].kind, AudioOutputKind.bluetooth);
      expect(port.snapshot.audioOutput.devices[3].kind, AudioOutputKind.speaker);
      expect(port.snapshot.audioOutput.current?.id, 'wasapi/bt-1');
      expect(port.snapshot.audioOutput.current?.kind, AudioOutputKind.bluetooth);

      // selectAudioOutput invokes player.setAudioDevice.
      await port.selectAudioOutput('wasapi/hdmi-1');
      expect(player.selectedAudioDevices.last.name, 'wasapi/hdmi-1');

      // selectAudioOutput wraps failures as EmbyViewFailure(code: 'audioOutput').
      player.setAudioDeviceError = StateError('device busy');
      await expectLater(
        port.selectAudioOutput('wasapi/spk-1'),
        throwsA(
          isA<EmbyViewFailure>().having((e) => e.code, 'code', 'audioOutput'),
        ),
      );

      // openAudioOutputSettings launches ms-settings:sound.
      await port.openAudioOutputSettings();
      expect(launchedUris, [Uri.parse('ms-settings:sound')]);

      // Failure throws EmbyViewFailure('无法打开系统声音设置', code: 'audioOutput').
      launchResult = false;
      await expectLater(
        port.openAudioOutputSettings(),
        throwsA(
          isA<EmbyViewFailure>()
              .having((e) => e.code, 'code', 'audioOutput')
              .having((e) => e.reason, 'reason', '无法打开系统声音设置'),
        ),
      );
    });
  });
}
