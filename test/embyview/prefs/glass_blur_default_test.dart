import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('embyview/media_folder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'authorized': false},
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<MachinePreferences> open({required bool tv}) => MachinePreferences.open(
    useSmb: false,
    defaultGlassBlur: MachinePreferences.defaultGlassBlurForPlatform(isAndroidTv: tv),
  );

  void seed(Map<String, Object?> stored) => SharedPreferences.setMockInitialValues({
    'embyview.machine.v1': jsonEncode(stored),
  });

  test('platform default: off on Android TV, on elsewhere', () {
    expect(MachinePreferences.defaultGlassBlurForPlatform(isAndroidTv: true), isFalse);
    expect(MachinePreferences.defaultGlassBlurForPlatform(isAndroidTv: false), isTrue);
  });

  test('fresh install follows the platform default', () async {
    final tv = await open(tv: true);
    expect(tv.current.glassBlur, isFalse);
    await tv.close();

    SharedPreferences.setMockInitialValues({});
    final mac = await open(tv: false);
    expect(mac.current.glassBlur, isTrue);
    await mac.close();
  });

  test('saving unrelated settings does not pin the default', () async {
    final tv = await open(tv: true);
    await tv.update(tv.current.copyWith(theme: ThemeMode.paper));
    await tv.close();
    final stored = jsonDecode(
      (await SharedPreferences.getInstance()).getString('embyview.machine.v1')!,
    ) as Map;
    expect(stored['glassBlurUserSet'], isFalse);

    final reopenedAsOther = await open(tv: false);
    expect(reopenedAsOther.current.glassBlur, isTrue);
    await reopenedAsOther.close();
  });

  test('a value the user changed is kept on every platform', () async {
    final tv = await open(tv: true);
    await tv.update(tv.current.copyWith(glassBlur: true));
    expect(tv.current.glassBlur, isTrue);
    await tv.close();

    final reopened = await open(tv: true);
    expect(reopened.current.glassBlur, isTrue);
    await reopened.close();

    SharedPreferences.setMockInitialValues({});
    final mac = await open(tv: false);
    await mac.update(mac.current.copyWith(glassBlur: false));
    await mac.close();
    final macReopened = await open(tv: false);
    expect(macReopened.current.glassBlur, isFalse);
    await macReopened.close();
  });

  test('legacy stored values: false was a manual choice, true was the old default', () async {
    seed({'glassBlur': false});
    final legacyOff = await open(tv: false);
    expect(legacyOff.current.glassBlur, isFalse);
    await legacyOff.close();

    seed({'glassBlur': true});
    final legacyOnTv = await open(tv: true);
    expect(legacyOnTv.current.glassBlur, isFalse);
    await legacyOnTv.close();

    seed({'glassBlur': true, 'glassBlurUserSet': true});
    final markedOnTv = await open(tv: true);
    expect(markedOnTv.current.glassBlur, isTrue);
    await markedOnTv.close();
  });
}
