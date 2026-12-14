import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/logic/player/mobile_network_playback.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:moonfin/embyview/ui/phone/network/phone_mobile_network.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'A3-2c shared play/ask/block table, local playback and one-time permit',
    () {
      for (final policy in MobileNetworkPlaybackPolicy.values) {
        for (final allowed in [false, true]) {
          for (final cellular in [false, true]) {
            for (final local in [false, true]) {
              final expected =
                  !cellular ||
                      local ||
                      policy == MobileNetworkPlaybackPolicy.original
                  ? MobileNetworkPlaybackDecision.play
                  : policy == MobileNetworkPlaybackPolicy.never
                  ? MobileNetworkPlaybackDecision.block
                  : allowed
                  ? MobileNetworkPlaybackDecision.play
                  : MobileNetworkPlaybackDecision.ask;
              expect(
                mobileNetworkPlaybackDecision(
                  isCellular: cellular,
                  policy: policy,
                  allowedOnceForSession: allowed,
                  isLocalPlayback: local,
                ),
                expected,
              );
            }
          }
        }
      }
      final permit = PhoneMobilePlaybackPermit(initiallyAllowedOnce: true);
      expect(
        permit.isPermitted(
          network: PhoneNetworkKind.cellular,
          policy: MobileNetworkPlaybackPolicy.never,
        ),
        isFalse,
      );
      expect(mobilePolicyPillLabel(MobileNetworkPlaybackPolicy.never), '不播');
      expect(
        mobilePolicySettingsSummary(MobileNetworkPlaybackPolicy.never),
        '不播',
      );
      expect(
        decideMobileNetworkPlayback(
          network: PhoneNetworkKind.cellular,
          policy: MobileNetworkPlaybackPolicy.never,
        ),
        PhonePlaybackStartDecision.askWifiOnly,
      );
      expect(
        decideInPlayerNetworkSwitch(
          previous: PhoneNetworkKind.wifi,
          next: PhoneNetworkKind.cellular,
          policy: MobileNetworkPlaybackPolicy.never,
        ),
        PhoneNetworkSwitchAction.showPillAndPauseAsk,
      );
    },
  );

  test(
    'A3-2c original/wifiOnly keep their storage names; never round-trips',
    () async {
      for (final name in ['original', 'wifiOnly', 'never', 'unknown']) {
        SharedPreferences.setMockInitialValues({
          'embyview.machine.v1': '{"mobileNetworkPlaybackPolicy":"$name"}',
        });
        final prefs = await MachinePreferences.open();
        expect(
          prefs.current.mobileNetworkPlaybackPolicy,
          name == 'unknown'
              ? MobileNetworkPlaybackPolicy.original
              : MobileNetworkPlaybackPolicy.values.byName(name),
        );
        final next = prefs.current.copyWith(
          mobileNetworkPlaybackPolicy: MobileNetworkPlaybackPolicy.never,
        );
        expect(next, isNot(const LocalPreferences()));
        expect({next, next.copyWith()}, hasLength(1));
        await prefs.update(next);
        await prefs.close();
        final restored = await MachinePreferences.open();
        expect(
          restored.current.mobileNetworkPlaybackPolicy,
          MobileNetworkPlaybackPolicy.never,
        );
        expect(
          (await SharedPreferences.getInstance()).getString(
            'embyview.machine.v1',
          ),
          contains('"mobileNetworkPlaybackPolicy":"never"'),
        );
        await restored.close();
      }
    },
  );
}
