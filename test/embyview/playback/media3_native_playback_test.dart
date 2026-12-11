import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/internal/playback_kernel.dart';
import 'package:moonfin/embyview/playback/media3_native_playback.dart';
import 'package:moonfin/playback/media3_player_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final scenario in [
    (name: 'Moonfin default', tv: false, stored: <String, Object>{}, disabled: true),
    (name: 'TV default', tv: true, stored: <String, Object>{}, disabled: false),
    (name: 'TV explicit opt out', tv: true, stored: <String, Object>{
      'media3_tunneling_disabled': true,
    }, disabled: true),
    (name: 'TV failure fallback', tv: true, stored: <String, Object>{
      'tunneling_fallback_disabled': true,
    }, disabled: true),
  ]) {
    test('${scenario.name} preserves the stored preference and source boundary', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const control = MethodChannel('moonfin/media3_video_control');
      const events = MethodChannel('moonfin/media3_video_events');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(control, (call) async {
        calls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      SharedPreferences.setMockInitialValues(scenario.stored);
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final backend = Media3PlayerBackend(prefs);
      final native = Media3NativePlayback(backend);
      addTearDown(() async {
        await native.dispose();
        backend.dispose();
        prefs.dispose();
        messenger.setMockMethodCallHandler(control, null);
        messenger.setMockMethodCallHandler(events, null);
      });
      if (scenario.tv) native.configureNextSource(sourceGeneration: 1);
      await backend.play({'url': 'file:///movie.mkv'});
      expect(calls.lastWhere((c) => c.method == 'setDecoderPreferences')
          .arguments['tunnelingDisabled'], scenario.disabled);
      expect(prefs.containsPreference(UserPreferences.media3TunnelingDisabled),
          scenario.stored.containsKey('media3_tunneling_disabled'));
      // Returning to a legacy source restores its default without rewriting it.
      await backend.play({'url': 'file:///moonfin.mkv'});
      expect(calls.lastWhere((c) => c.method == 'setDecoderPreferences')
          .arguments['tunnelingDisabled'], true);
    });
  }
  test('Media3 facts follow the source token and only real first frames; speed and sidecar registration preserve the source', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const control = MethodChannel('moonfin/media3_video_control');
    const events = MethodChannel('moonfin/media3_video_events');
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    final calls = <MethodCall>[];
    Completer<void>? selection;
    bool settingsPermissionRequired = false;
    bool settingsPermissionGranted = false;
    messenger.setMockMethodCallHandler(control, (call) async {
      calls.add(call);
      if (call.method == 'selectEmbyViewExternalSubtitle')
        await selection?.future;
      if (call.method == 'openEmbyViewAudioOutputSettings' &&
          settingsPermissionRequired && !settingsPermissionGranted) {
        throw PlatformException(code: 'AUDIO_OUTPUT_PERMISSION_REQUIRED');
      }
      return null;
    });
    messenger.setMockMethodCallHandler(events, (_) async => null);
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    final backend = Media3PlayerBackend(prefs);
    final native = Media3NativePlayback(backend);
    final cues = <LiveNativeSubtitleCue?>[];
    final errors = <Map<String, dynamic>>[];
    final errorSubscription = backend.errorStream.listen(errors.add);
    final subscription = native.subtitleCues.listen(
      (event) => cues.add(event.cue),
    );
    addTearDown(() async {
      await subscription.cancel();
      await errorSubscription.cancel();
      await native.dispose();
      backend.dispose();
      prefs.dispose();
      messenger.setMockMethodCallHandler(control, null);
      messenger.setMockMethodCallHandler(events, null);
      messenger.setMockMethodCallHandler(permissions, null);
    });
    Future<void> event(Map<String, dynamic> map) async {
      await messenger.handlePlatformMessage(
        events.name,
        const StandardMethodCodec().encodeSuccessEnvelope(map),
        (_) {},
      );
      await pumpEventQueue();
    }

    await pumpEventQueue();
    native.configureNextSource(sourceGeneration: 7);
    await native.setFrameRateMode(FrameRateMode.only24p, sourceFps: 24);
    native.stageAdditionalSubtitles([
      (url: 'file:///sub.srt', title: 'text', language: 'en', codec: 'srt'),
    ]);
    await backend.play({'url': 'file:///movie.mkv'});
    expect(calls.lastWhere((c) => c.method == 'setDecoderPreferences')
        .arguments['tunnelingDisabled'], false);
    final token = calls
        .lastWhere((c) => c.method == 'setSource')
        .arguments['evSourceToken'];
    expect(calls.lastWhere((c) => c.method == 'setSource').arguments['evFrameRateMode'], 'only24p');
    await native.setFrameRateMode(FrameRateMode.auto);
    expect(calls.lastWhere((c) => c.method == 'setEmbyViewFrameRateMode').arguments['mode'], 'auto');
    await event({'event': 'embyViewFrameRate', 'evSourceToken': token, 'evFrameRateMode': 'auto',
      'evFrameRateState': 'switching', 'detectedFrameRate': 24, 'displayHz': 60});
    expect(native.snapshot.frameRate.state, FrameRateState.switching);
    expect(native.snapshot.frameRate.displayHz, 60);
    await event({'event': 'embyViewFrameRate', 'evSourceToken': token, 'evFrameRateMode': 'auto',
      'evFrameRateState': 'matched', 'detectedFrameRate': 24, 'displayHz': 48});
    expect(native.snapshot.frameRate.state, FrameRateState.matched);
    expect(native.snapshot.frameRate.displayHz, 48);
    expect(native.hasMountedSubtitle('file:///sub.srt'), true);
    await native.loadExternalSubtitle('file:///other.srt', select: false);
    expect(
      calls.where((c) => c.method == 'selectEmbyViewExternalSubtitle'),
      isEmpty,
    );
    await event({'event': 'state', 'evSourceToken': token, 'isPlaying': true});
    expect(native.snapshot.firstFrame, false);
    await event({
      'event': 'error',
      'evSourceToken': token,
      'errorCodeName': 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
    });
    expect(errors.single['sourceGeneration'], 7);
    expect(errors.single['errorCodeName'], 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED');
    expect(native.snapshot.firstFrame, false);
    await event({'event': 'firstFrameRendered', 'evSourceToken': token});
    expect(native.snapshot.firstFrame, true);
    final output = {
      'event': 'embyViewAudioOutput', 'evSourceToken': token,
      'switchingSupported': true,
      'devices': [
        {'id': 'hdmi', 'name': 'HDMI', 'kind': 'hdmi'},
        {'id': 'headphones', 'name': 'Headphones', 'kind': 'bluetooth'},
      ],
      'current': {'id': 'hdmi', 'name': 'HDMI', 'kind': 'hdmi'},
      'delivery': 'passthrough', 'encoding': 'TrueHD',
      'pendingDeviceId': 'headphones',
      'lastBluetoothDeviceId': 'headphones', 'lastBluetoothDeviceName': 'Headphones',
    };
    await event(output);
    expect(native.snapshot.audioOutput.current?.id, 'hdmi');
    expect(native.snapshot.audioOutput.devices.last.id, 'headphones');
    expect(native.snapshot.audioOutput.delivery, AudioDelivery.passthrough);
    expect(native.snapshot.audioOutput.pendingDeviceId, 'headphones');
    await native.selectAudioOutput('headphones');
    expect(calls.last.method, 'selectEmbyViewAudioOutput');
    expect(calls.last.arguments['evSourceToken'], token);
    await event({...output, 'devices': [output['current']], 'pendingDeviceId': null,
      'failure': 'Device disconnected'});
    expect(native.snapshot.audioOutput.current?.id, 'hdmi');
    expect(native.snapshot.audioOutput.devices.length, 1);
    expect(native.snapshot.audioOutput.failure?.reason, 'Device disconnected');
    expect(native.snapshot.audioOutput.lastBluetoothDeviceName, 'Headphones');
    await native.openAudioOutputSettings();
    expect(calls.last.method, 'openEmbyViewAudioOutputSettings');
    settingsPermissionRequired = true;
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'requestPermissions');
      expect(call.arguments, [Permission.bluetoothConnect.value]);
      settingsPermissionGranted = true;
      return {Permission.bluetoothConnect.value: PermissionStatus.granted.index};
    });
    await native.openAudioOutputSettings();
    expect(settingsPermissionGranted, true);
    expect(calls.where((call) => call.method == 'openEmbyViewAudioOutputSettings'), hasLength(3));

    await native.setLearningSubtitleCapture(enabled: true, hideNative: true);
    await event({
      'event': 'embyViewSubtitleCue',
      'evSourceToken': token,
      'startMs': 500,
      'endMs': 1000,
      'primaryText': 'hello',
      'secondaryText': '你好',
    });
    expect(cues.single?.primaryText, 'hello');
    expect(cues.single?.secondaryText, '你好');
    for (final speed in [0.5, 1.5, 2.0, 1.0]) {
      await backend.setPlaybackSpeed(speed);
      expect(backend.playbackSpeed, speed);
    }
    expect(calls.where((c) => c.method == 'setSource'), hasLength(1));
    selection = Completer<void>();
    final result = expectLater(
      native.loadExternalSubtitle('file:///sub.srt'),
      throwsA(isA<NativeSubtitleSelectionFailed>()),
    );
    await pumpEventQueue();
    await native.supersedeExternalSubtitleSelection();
    selection.complete();
    await result;
    native.configureNextSource(sourceGeneration: 8);
    await backend.play({'url': 'file:///other.mkv'});
    final nextToken = calls
        .lastWhere((c) => c.method == 'setSource')
        .arguments['evSourceToken'];
    expect(nextToken, isNot(token));
    await event({
      'event': 'error',
      'evSourceToken': token,
      'errorCodeName': 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
    });
    expect(errors, hasLength(1));
    await event({
      'event': 'error',
      'evSourceToken': nextToken,
      'errorCodeName': 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
    });
    expect(errors, hasLength(2));
    expect(errors.last['sourceGeneration'], 8);
    expect(native.hasMountedSubtitle('file:///sub.srt'), false);
    await event({'event': 'firstFrameRendered', 'evSourceToken': token});
    expect(native.snapshot.firstFrame, false);
    await event({'event': 'firstFrameRendered', 'evSourceToken': nextToken});
    expect(native.snapshot.firstFrame, true);
    expect(native.snapshot.sourceGeneration, 8);
  });
}
