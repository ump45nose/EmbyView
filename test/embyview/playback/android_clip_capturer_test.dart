import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/playback/android_clip_capturer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/android_clip');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AndroidClipSource? source;
  late AndroidClipCapturer capturer;
  late List<MethodCall> calls;
  late Object? reply;

  setUp(() {
    source = (generation: 1, token: 7);
    calls = [];
    reply = null;
    capturer = AndroidClipCapturer(source: () => source, channel: channel);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'setEmbyViewClipCapture') return true;
      return reply;
    });
  });

  tearDown(() async {
    await capturer.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<Uint8List?> clip() => capturer.capture(
    start: const Duration(seconds: 4),
    end: const Duration(seconds: 6),
  );

  test('disabled and out-of-range requests never reach native', () async {
    expect(await clip(), isNull);
    expect(calls, isEmpty);
    await capturer.setEnabled(true);
    expect(
      await capturer.capture(
        start: const Duration(seconds: -1),
        end: Duration.zero,
      ),
      isNull,
    );
    expect(
      await capturer.capture(
        start: Duration.zero,
        end: const Duration(seconds: 31),
      ),
      isNull,
    );
    expect(calls.length, 1);
  });

  test(
    'null, bytes and exact media timestamp arguments pass through',
    () async {
      await capturer.setEnabled(true);
      expect(await clip(), isNull);
      expect(calls.last.arguments, {
        'evSourceToken': 7,
        'startUs': 4000000,
        'endUs': 6000000,
      });
      reply = Uint8List.fromList([1, 2, 3]);
      expect(await clip(), reply);
      reply = Uint8List(0);
      expect(await clip(), isNull);
      await capturer.setEnabled(false);
      expect(await clip(), isNull);
    },
  );

  test('source changes and disable invalidate an in-flight capture', () async {
    await capturer.setEnabled(true);
    final gate = Completer<Uint8List>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setEmbyViewClipCapture') return true;
      return gate.future;
    });
    final pending = clip();
    source = (generation: 2, token: 8);
    gate.complete(Uint8List.fromList([1]));
    expect(await pending, isNull);
    expect(await clip(), isNull);
    await capturer.setEnabled(true);
    expect(await clip(), Uint8List.fromList([1]));
  });

  test('platform error or rejected enable returns null', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    await capturer.setEnabled(true);
    expect(await clip(), isNull);
  });
  test(
    'explicit re-enable re-arms a remounted view without disabling the ring',
    () async {
      await capturer.setEnabled(true);
      await capturer.setEnabled(true);
      expect(calls.map((c) => c.arguments['enabled']), [true, true]);
      reply = Uint8List.fromList([7]);
      expect(await clip(), reply);
    },
  );
}
