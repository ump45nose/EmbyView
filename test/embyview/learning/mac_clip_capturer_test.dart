import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/playback/mac_clip_capturer.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/playback/aether_backend.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('embyview/audio_control');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const start = Duration(milliseconds: 10250);
  const end = Duration(milliseconds: 13500);
  var generation = 1;
  late MacClipCapturer capturer;
  setUp(() async {
    generation = 1;
    capturer = MacClipCapturer(sourceGeneration: () => generation);
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await capturer.setEnabled(true);
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'forwards the padded interval exactly, on the current playback clock',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'captureClip');
        expect(call.arguments, {
          'sourceGeneration': 1,
          'startUs': 10250000,
          'endUs': 13500000,
        });
        return Uint8List.fromList([1, 2, 3]);
      });
      expect(await capturer.capture(start: start, end: end), [1, 2, 3]);
    },
  );

  test('invalid intervals and missing source never call native', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return null;
    });
    expect(await capturer.capture(start: -start, end: end), isNull);
    expect(await capturer.capture(start: end, end: start), isNull);
    expect(
      await capturer.capture(
        start: Duration.zero,
        end: const Duration(seconds: 31),
      ),
      isNull,
    );
    generation = 0;
    expect(await capturer.capture(start: start, end: end), isNull);
    expect(calls, 0);
  });

  test(
    'unavailable range, empty output and platform failure return null',
    () async {
      for (final value in [null, Uint8List(0)]) {
        messenger.setMockMethodCallHandler(channel, (_) async => value);
        expect(await capturer.capture(start: start, end: end), isNull);
      }
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'encodingFailed'),
      );
      expect(await capturer.capture(start: start, end: end), isNull);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await capturer.capture(start: start, end: end), isNull);
    },
  );

  test('source changes during encoding discard the result', () async {
    final pending = Completer<Uint8List>();
    messenger.setMockMethodCallHandler(channel, (_) => pending.future);
    final capture = capturer.capture(start: start, end: end);
    generation++;
    pending.complete(Uint8List.fromList([1]));
    expect(await capture, isNull);
  });

  test(
    'Mac playback host forwards mode toggle without altering subtitle capture',
    () async {
      const videoControl = MethodChannel('moonfin/ios_aether_control');
      const events = MethodChannel('moonfin/ios_aether_events');
      const display = MethodChannel('embyview/display_mode');
      final videoCalls = <MethodCall>[];
      final audioCalls = <MethodCall>[];
      var nativeLearning = false;
      messenger.setMockMethodCallHandler(videoControl, (call) async {
        if (call.method == 'setLearningSubtitleCapture') videoCalls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(events, (_) async => null);
      messenger.setMockMethodCallHandler(display, (_) async => null);
      messenger.setMockMethodCallHandler(channel, (call) async {
        audioCalls.add(call);
        if (call.method == 'setClipCapture') {
          nativeLearning = call.arguments['enabled'] as bool;
          return null;
        }
        if (call.method == 'captureClip' && nativeLearning) {
          return Uint8List.fromList([1, 2, 3]);
        }
        return null;
      });
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      final prefs = UserPreferences(store);
      final backend = AetherBackend(prefs);
      final host = MacClipNativePlayback(backend);
      try {
        host.configureNextSource(sourceGeneration: 19);
        expect(await host.capture(start: start, end: end), isNull);
        expect(audioCalls, isEmpty);

        await host.setLearningSubtitleCapture(enabled: true, hideNative: false);
        expect(audioCalls.first.method, 'setClipCapture');
        expect(audioCalls.first.arguments, {
          'sourceGeneration': 19,
          'enabled': true,
        });
        expect(videoCalls.single.method, 'setLearningSubtitleCapture');
        expect(videoCalls.single.arguments, {
          'enabled': true,
          'hideNative': false,
        });
        expect(await host.capture(start: start, end: end), [1, 2, 3]);

        await host.setLearningSubtitleCapture(enabled: true, hideNative: true);
        expect(videoCalls.last.arguments, {
          'enabled': true,
          'hideNative': true,
        });
        expect(await host.capture(start: start, end: end), [1, 2, 3]);

        await host.setLearningSubtitleCapture(
          enabled: false,
          hideNative: false,
        );
        expect(audioCalls.last.arguments, {
          'sourceGeneration': 19,
          'enabled': false,
        });
        expect(videoCalls.last.arguments, {
          'enabled': false,
          'hideNative': false,
        });
        expect(nativeLearning, isFalse);
        final count = audioCalls.length;
        expect(await host.capture(start: start, end: end), isNull);
        expect(audioCalls.length, count);

        await host.setLearningSubtitleCapture(enabled: true, hideNative: true);
        host.configureNextSource(sourceGeneration: 20);
        expect(await host.capture(start: start, end: end), isNull);
      } finally {
        await host.dispose();
        backend.dispose();
        prefs.dispose();
        messenger.setMockMethodCallHandler(videoControl, null);
        messenger.setMockMethodCallHandler(events, null);
        messenger.setMockMethodCallHandler(display, null);
      }
    },
  );

  test(
    'disabling and re-enabling rejects a previous in-flight capture',
    () async {
      final pending = Completer<Uint8List>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'captureClip') return pending.future;
        return null;
      });
      final capture = capturer.capture(start: start, end: end);
      await capturer.setEnabled(false);
      expect(await capturer.capture(start: start, end: end), isNull);
      await capturer.setEnabled(true);
      pending.complete(Uint8List.fromList([1]));
      expect(await capture, isNull);
    },
  );

  test(
    'native tap leases, buffer sample boundaries, overflow, gaps and AAC m4a duration',
    () async {
      final directory = await Directory('.dart_tool').createTemp('w48-clip-');
      try {
        final executable = '${directory.path}/probe';
        final compile = await Process.run('xcrun', [
          'swiftc',
          '-module-cache-path',
          '${directory.path}/module-cache',
          'macos/Runner/Playback/EmbyViewClipAudio.swift',
          'test/embyview/learning/fixtures/mac_clip_probe.swift',
          '-o',
          executable,
        ]);
        expect(compile.exitCode, 0, reason: '${compile.stderr}');
        final probe = await Process.run(executable, [directory.absolute.path]);
        expect(probe.exitCode, 0, reason: '${probe.stdout}\n${probe.stderr}');
        expect(probe.stdout, contains('Learning and AI tap leases passed'));
        final info = await Process.run('afinfo', [
          '${directory.path}/probe.m4a',
        ]);
        expect(info.exitCode, 0, reason: '${info.stderr}');
        final output = info.stdout as String;
        expect(output, contains('aac'));
        expect(output, contains('48000'));
        final duration = RegExp(r'estimated duration: ([0-9.]+) sec')
            .firstMatch(output);
        expect(duration, isNotNull, reason: output);
        expect(double.parse(duration!.group(1)!), closeTo(3.25, 0.05));
        expect(
          directory
              .listSync()
              .where((file) => file.path.endsWith('.m4a'))
              .length,
          1,
        );
        stdout.writeln(output);
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isMacOS,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
