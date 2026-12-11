import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/playback/media3_player_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const control = MethodChannel('moonfin/media3_video_control');
  const events = MethodChannel('moonfin/media3_video_events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Media3PlayerBackend backend;
  late UserPreferences prefs;
  final calls = <MethodCall>[];
  final errors = <Map<String, dynamic>>[];
  late StreamSubscription<Map<String, dynamic>> subscription;
  Future<void> event(Map<String, dynamic> payload) async {
    await messenger.handlePlatformMessage(
      events.name,
      const StandardMethodCodec().encodeSuccessEnvelope(payload),
      (_) {},
    );
    await pumpEventQueue();
  }

  Future<int> open(int generation) async {
    backend.configureNextEmbyViewSource(generation);
    await backend.play({'url': 'file:///movie-$generation.mkv'});
    return calls
            .lastWhere((c) => c.method == 'setSource')
            .arguments['evSourceToken']
        as int;
  }

  setUp(() async {
    calls.clear();
    errors.clear();
    messenger.setMockMethodCallHandler(control, (call) async {
      calls.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(events, (_) async => null);
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    backend = Media3PlayerBackend(prefs);
    subscription = backend.errorStream.listen(errors.add);
    await pumpEventQueue();
  });
  tearDown(() async {
    await subscription.cancel();
    backend.dispose();
    prefs.dispose();
    messenger.setMockMethodCallHandler(control, null);
    messenger.setMockMethodCallHandler(events, null);
  });

  for (final kind in ['error', 'playerError']) {
    test(
      '$kind drops old, missing and null tokens after replacement without pausing it',
      () async {
        final old = await open(1);
        final current = await open(2);
        await event({'event': 'state', 'isPlaying': true});
        for (final payload in [
          {'event': kind, 'evSourceToken': old},
          {'event': kind},
          {'event': kind, 'evSourceToken': null},
        ]) {
          await event(payload);
          expect(errors, isEmpty);
          expect(backend.isPlaying, isTrue);
        }
        await event({'event': kind, 'evSourceToken': current});
        expect(errors.single['sourceGeneration'], 2);
        expect(errors.single['evSourceToken'], current);
      },
    );

    test(
      '$kind drops tagged and untagged late errors through stop and clear',
      () async {
        final token = await open(1);
        await backend.stop();
        backend.clearEmbyViewSource();
        await event({'event': kind, 'evSourceToken': token});
        await event({'event': kind});
        await event({'event': kind, 'evSourceToken': null});
        expect(errors, isEmpty);
        backend.configureNextEmbyViewSource(2);
        await event({'event': kind});
        expect(errors, isEmpty);
      },
    );

    test(
      '$kind still accepts untagged Moonfin events after an EmbyView source',
      () async {
        final old = await open(1);
        await backend.stop();
        backend.clearEmbyViewSource();
        await backend.play({'url': 'file:///moonfin.mkv'});
        await event({'event': kind, 'evSourceToken': old});
        expect(errors, isEmpty);
        await event({'event': kind});
        await event({'event': kind, 'evSourceToken': null});
        expect(errors, hasLength(2));
        expect(errors.every((e) => !e.containsKey('sourceGeneration')), isTrue);
      },
    );
  }

  for (final stop in [false, true]) {
    test(
      'queued error is checked again at delivery after ${stop ? 'stop' : 'replacement'}',
      () async {
        final token = await open(1);
        final facts = backend.embyViewNativeFacts.listen((wire) {
          if (wire['event'] != 'error') return;
          if (stop) {
            unawaited(backend.stop());
          } else {
            backend.configureNextEmbyViewSource(2);
          }
        });
        await event({'event': 'error', 'evSourceToken': token});
        expect(errors, isEmpty);
        await facts.cancel();
      },
    );
  }
}
