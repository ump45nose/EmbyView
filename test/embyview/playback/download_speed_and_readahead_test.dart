import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/embyview/contracts/playback.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/playback/aether_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MediaStreamResolver Tailscale CGNAT private host detection', () {
    bool canDirectPlay(String mediaPath, String serverBaseUrl) =>
        MediaStreamResolver.isRemoteDirectPlayEligible(
          enableDirectPlay: true,
          isRemote: true,
          isManagedLiveStream: false,
          supportsDirectPlay: true,
          protocol: 'Http',
          path: mediaPath,
          serverBaseUrl: serverBaseUrl,
        );

    test('treats 100.64.0.0/10 Tailscale addresses as private hosts', () {
      // Private Tailscale media host paired with private/Tailscale server -> allowed.
      expect(
        canDirectPlay('http://100.64.0.1:8096/media.mkv', 'http://100.100.10.2:8096'),
        isTrue,
      );
      expect(
        canDirectPlay('http://100.127.255.254:8096/media.mkv', 'http://192.168.1.10:8096'),
        isTrue,
      );
      // Private Tailscale media host when server is public -> treated as private, rejected.
      expect(
        canDirectPlay('http://100.64.0.1:8096/media.mkv', 'https://emby.example.com'),
        isFalse,
      );
      expect(
        canDirectPlay('http://100.100.100.100:8096/media.mkv', 'https://emby.example.com'),
        isFalse,
      );
      expect(
        canDirectPlay('http://100.127.255.254:8096/media.mkv', 'https://emby.example.com'),
        isFalse,
      );
      // RFC1918 media host paired with Tailscale server -> both private, allowed.
      expect(
        canDirectPlay('http://192.168.1.20:8096/media.mkv', 'http://100.88.1.5:8096'),
        isTrue,
      );
    });

    test('does not classify addresses outside 100.64.0.0/10 as private', () {
      expect(
        canDirectPlay('http://100.63.255.255/media.mkv', 'https://emby.example.com'),
        isTrue,
      );
      expect(
        canDirectPlay('http://100.128.0.1/media.mkv', 'https://emby.example.com'),
        isTrue,
      );
      expect(
        canDirectPlay('http://100.64.example.com/media.mkv', 'https://emby.example.com'),
        isTrue,
      );
    });
  });

  group('AetherBackend downloadSpeedBytesPerSec channel handling', () {
    test('parses downloadSpeedBytesPerSec from state events and resets on stop/play/error', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const control = MethodChannel('moonfin/ios_aether_control');
      const events = MethodChannel('moonfin/ios_aether_events');
      messenger.setMockMethodCallHandler(control, (_) async => null);
      messenger.setMockMethodCallHandler(events, (_) async => null);
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final backend = AetherBackend(prefs);
      final observed = <int?>[];
      final sub = backend.downloadSpeedStream.listen(observed.add);
      try {
        expect(backend.downloadSpeedBytesPerSec, isNull);
        await messenger.handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'event': 'state',
            'positionMs': 1000,
            'durationMs': 60000,
            'bufferedMs': 12000,
            'isPlaying': true,
            'isBuffering': false,
            'downloadSpeedBytesPerSec': 19293798,
          }),
          (_) {},
        );
        await pumpEventQueue();
        expect(backend.downloadSpeedBytesPerSec, 19293798);

        await messenger.handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'event': 'state',
            'positionMs': 2000,
            'durationMs': 60000,
            'bufferedMs': 20000,
            'isPlaying': true,
            'isBuffering': false,
            'downloadSpeedBytesPerSec': 0,
          }),
          (_) {},
        );
        await pumpEventQueue();
        expect(backend.downloadSpeedBytesPerSec, 0);

        await backend.stop();
        await pumpEventQueue();
        expect(backend.downloadSpeedBytesPerSec, isNull);

        await messenger.handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'event': 'state',
            'positionMs': 500,
            'durationMs': 60000,
            'bufferedMs': 4000,
            'isPlaying': false,
            'isBuffering': true,
            'downloadSpeedBytesPerSec': 696320,
          }),
          (_) {},
        );
        await pumpEventQueue();
        expect(backend.downloadSpeedBytesPerSec, 696320);

        await messenger.handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'event': 'error',
            'error': 'network lost',
          }),
          (_) {},
        );
        await pumpEventQueue();
        expect(backend.downloadSpeedBytesPerSec, isNull);
        expect(observed, [19293798, 0, null, 696320, null]);
      } finally {
        await sub.cancel();
        backend.dispose();
        prefs.dispose();
        messenger.setMockMethodCallHandler(control, null);
        messenger.setMockMethodCallHandler(events, null);
      }
    });
  });

  group('MachinePreferences downloadSpeedDisplay persistence', () {
    const folderChannel = MethodChannel('embyview/media_folder');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      messenger.setMockMethodCallHandler(
        folderChannel,
        (_) async => {'authorized': false},
      );
    });
    tearDown(() => messenger.setMockMethodCallHandler(folderChannel, null));

    test('picture ratio survives a restart and unknown values fall back', () async {
      var prefs = await MachinePreferences.open();
      expect(prefs.current.videoZoomMode, VideoZoomMode.fit);
      await prefs.update(prefs.current.copyWith(videoZoomMode: VideoZoomMode.ratio21x9));
      await prefs.close();
      prefs = await MachinePreferences.open();
      expect(prefs.current.videoZoomMode, VideoZoomMode.ratio21x9);
      await prefs.close();

      SharedPreferences.setMockInitialValues({
        'embyview.machine.v1': '{"videoZoomMode":"imax"}',
      });
      prefs = await MachinePreferences.open();
      expect(prefs.current.videoZoomMode, VideoZoomMode.fit);
      await prefs.close();
    });

    test('defaults to bufferingOnly for legacy configs and persists all modes', () async {
      SharedPreferences.setMockInitialValues({
        'embyview.machine.v1': '{"theme":"cinema","readAheadBytes":268435456}',
      });
      var prefs = await MachinePreferences.open();
      expect(prefs.current.downloadSpeedDisplay, DownloadSpeedDisplayMode.bufferingOnly);

      await prefs.update(
        prefs.current.copyWith(
          downloadSpeedDisplay: DownloadSpeedDisplayMode.bufferingOnly,
        ),
      );
      await prefs.close();

      prefs = await MachinePreferences.open();
      expect(
        prefs.current.downloadSpeedDisplay,
        DownloadSpeedDisplayMode.bufferingOnly,
      );

      await prefs.update(
        prefs.current.copyWith(
          downloadSpeedDisplay: DownloadSpeedDisplayMode.off,
        ),
      );
      await prefs.close();

      prefs = await MachinePreferences.open();
      expect(prefs.current.downloadSpeedDisplay, DownloadSpeedDisplayMode.off);
      await prefs.close();

      SharedPreferences.setMockInitialValues({
        'embyview.machine.v1': '{"downloadSpeedDisplay":"always"}',
      });
      prefs = await MachinePreferences.open();
      expect(prefs.current.downloadSpeedDisplay, DownloadSpeedDisplayMode.withControls);
      await prefs.close();

      // Unrecognized persisted value falls back safely to default (bufferingOnly).
      SharedPreferences.setMockInitialValues({
        'embyview.machine.v1': '{"downloadSpeedDisplay":"unknownMode"}',
      });
      prefs = await MachinePreferences.open();
      expect(prefs.current.downloadSpeedDisplay, DownloadSpeedDisplayMode.bufferingOnly);
      await prefs.close();
    });
  });
}
