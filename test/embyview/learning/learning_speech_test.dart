import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/learning/learning_speech.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'C1.21 Android speech uses system TTS with language and cancels on stop',
    () async {
      const channel = MethodChannel('embyview/learning_speech');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final speech = LearningSpeech(android: true);
      await speech.speak('perceive', language: 'en');
      await speech.stop();
      expect(calls.map((c) => c.method), ['speak', 'stop']);
      expect(calls.first.arguments, {'text': 'perceive', 'language': 'en'});
    },
  );
}
