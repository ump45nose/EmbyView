import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/data/services/log_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/playback/media3_player_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClientFactory extends Fake implements MediaServerClientFactory {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final enabled in [true, false]) {
    test(
      'Media3 errors redact before device and memory logs (enabled=$enabled)',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = PreferenceStore();
        await store.init();
        final prefs = UserPreferences(store);
        await prefs.set(UserPreferences.diagnosticLoggingEnabled, enabled);
        final logs = LogService(
          prefs,
          _FakeClientFactory(),
          const DeviceInfo(
            id: 'dev-1',
            name: 'Test Device',
            appName: 'Moonfin',
            appVersion: '0.0.0',
          ),
        );
        GetIt.instance.registerSingleton<LogService>(logs);
        const control = MethodChannel('moonfin/media3_video_control');
        const events = MethodChannel('moonfin/media3_video_events');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(control, (_) async => null);
        messenger.setMockMethodCallHandler(events, (_) async => null);
        final backend = Media3PlayerBackend(prefs);
        final printed = <String>[];
        final previousPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message != null) printed.add(message);
        };
        addTearDown(() async {
          debugPrint = previousPrint;
          backend.dispose();
          await GetIt.instance.reset();
          logs.dispose();
          prefs.dispose();
          messenger.setMockMethodCallHandler(control, null);
          messenger.setMockMethodCallHandler(events, null);
        });

        const cdn =
            'https://cdn.115.test/video.mkv?sign=signed-115&'
            't=time-115&expires=expiry-115#frag-115';
        const emby =
            'https://emby.test/Items/a/stream?api_key=emby-secret&'
            'token=stream-secret&nonce=another-secret#emby-fragment';
        // Both actual native event handlers log raw message and cause chain.
        for (final event in ['playerError', 'error']) {
          await messenger.handlePlatformMessage(
            events.name,
            const StandardMethodCodec().encodeSuccessEnvelope({
              'event': event,
              'errorCodeName': 'ERROR_CODE_IO_BAD_HTTP_STATUS',
              'message': 'HTTP 502 at $cdn',
              'cause': 'HttpException: $emby\nCaused by: SocketException: $cdn',
            }),
            (_) {},
          );
        }
        await messenger.handlePlatformMessage(
          events.name,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'event': 'media3Log',
            'tag': 'ExoPlayer',
            'level': 'error',
            'message': 'HTTP 502\nAuthorization: Digest username=digest-user, response=digest-response',
            'error':
                'X-Emby-Authorization: MediaBrowser Client="mb-client", DeviceId="mb-device", Token="mb-token"\n'
                '{"Authorization":"Digest username=inner-user, response=inner-response","X-Emby-Token":"inner-token","status":502}',
          }),
          (_) {},
        );
        await pumpEventQueue();
        logs.playback(
          'open failed Authorization: Bearer bearer-secret\n'
          'X-Emby-Token: header-secret\napi_key=inline-secret',
          error: HttpException('request failed', uri: Uri.parse(emby)),
          level: LogLevel.error,
        );
        logs.logCrash(
          'uncaught $cdn',
          HttpException('failed', uri: Uri.parse(emby)),
        );

        final deviceOutput = printed.join('\n');
        final memoryOutput = logs.entries
            .map((entry) => entry.format())
            .join('\n');
        final exported = logs.exportText();
        for (final output in [deviceOutput, memoryOutput, exported]) {
          for (final secret in [
            'sign=',
            'signed-115',
            't=time-115',
            'expires=',
            'expiry-115',
            'frag-115',
            'emby-secret',
            'stream-secret',
            'another-secret',
            'emby-fragment',
            'bearer-secret',
            'header-secret',
            'inline-secret',
            'digest-user',
            'digest-response',
            'mb-client',
            'mb-device',
            'mb-token',
            'inner-user',
            'inner-response',
            'inner-token',
          ]) {
            expect(
              output,
              isNot(contains(secret)),
              reason: 'credential reached log sink',
            );
          }
          expect(output, contains('https://[REDACTED]/video.mkv'));
          expect(output, contains('https://[REDACTED]/Items/a/stream'));
        }
        expect(deviceOutput, contains('Media3 player error'));
        expect(deviceOutput, contains('Media3 error'));
        expect(deviceOutput, contains('Media3 [ExoPlayer]: HTTP 502'));
        expect(deviceOutput, contains('"Authorization":"[REDACTED]"'));
        expect(
          deviceOutput,
          contains('"X-Emby-Token":"[REDACTED]","status":502'),
        );
        expect(deviceOutput, contains('HTTP 502'));
        expect(deviceOutput, contains('Caused by: SocketException'));
        expect(deviceOutput, contains('HttpException: request failed'));
        expect(deviceOutput, contains('Authorization: [REDACTED]'));
        expect(deviceOutput, contains('X-Emby-Token: [REDACTED]'));
        expect(deviceOutput, contains('api_key=[REDACTED]'));
        if (enabled) {
          expect(memoryOutput, contains('Media3 player error'));
          expect(exported, contains('Media3 error'));
          expect(exported, contains('HTTP 502'));
        } else {
          // Debug device logs are still written with the toggle off; only the
          // crash is stored/exported, and it must also already be sanitized.
          expect(logs.entryCount, 1);
          expect(memoryOutput, isNot(contains('Media3')));
        }
      },
    );
  }
}
