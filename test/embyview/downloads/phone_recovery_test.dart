import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/downloads/phone_recovery.dart';

void main() {
  for (final earlyRegistration in [false, true]) {
    test(
      'one recovery barrier, hook installed first=$earlyRegistration',
      () async {
        final barrier = PhoneRecoveryBarrier();
        final release = Completer<void>();
        var started = 0;
        Future<void> recover() async {
          started++;
          await release.future;
        }

        if (earlyRegistration) barrier.install();
        final legacy = barrier.run(recover);
        await Future<void>.delayed(Duration.zero);
        expect(started, earlyRegistration ? 1 : 0);
        if (!earlyRegistration) barrier.install();
        final phone = barrier.run(recover);
        expect(identical(legacy, phone), true);
        await Future<void>.delayed(Duration.zero);
        expect(started, 1);
        var queued = false;
        final ready = phone.then((_) => queued = true);
        expect(queued, false);
        release.complete();
        await ready;
        expect(queued, true);
        expect(started, 1);
      },
    );
  }
}
