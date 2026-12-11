import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/ui/phone/phone_portrait_orientation.dart';

// Equal values still represent distinct mounted hosts.
class _Owner {
  @override
  bool operator ==(Object other) => other is _Owner;
  @override
  int get hashCode => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final order in [
    [0, 1, 2],
    [0, 2, 1],
    [1, 0, 2],
    [1, 2, 0],
    [2, 0, 1],
    [2, 1, 0],
  ]) {
    test(
      'portrait stays locked until the final owner leaves: $order',
      () async {
        final calls = <dynamic>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            calls.add(call.arguments);
          }
          return null;
        });
        final owners = List.generate(3, (_) => _Owner());
        addTearDown(() {
          for (final owner in owners) {
            PhonePortraitOrientation.release(owner);
          }
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        });

        for (final owner in owners) {
          PhonePortraitOrientation.acquire(owner);
          PhonePortraitOrientation.acquire(owner); // Idempotent for one host.
        }
        PhonePortraitOrientation.release(_Owner()); // Unknown owner is a no-op.
        await pumpEventQueue();
        expect(calls, [
          ['DeviceOrientation.portraitUp'],
        ]);
        for (final index in order.take(2)) {
          PhonePortraitOrientation.release(owners[index]);
          PhonePortraitOrientation.release(owners[index]);
          await pumpEventQueue();
          expect(calls, hasLength(1));
        }
        PhonePortraitOrientation.release(owners[order.last]);
        await pumpEventQueue();
        expect(calls, [
          ['DeviceOrientation.portraitUp'],
          <dynamic>[],
        ]);

        PhonePortraitOrientation.acquire(owners.first);
        await pumpEventQueue();
        expect(calls.last, ['DeviceOrientation.portraitUp']);
      },
    );
  }
}
