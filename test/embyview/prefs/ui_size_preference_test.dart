import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/prefs/machine_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uiSize preference round-trips unset, big, and desk through MachinePreferences', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    const channel = MethodChannel('embyview/media_folder_test_ui_size');

    final prefs = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(prefs.current.uiSize, isNull);

    await prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.big));
    expect(prefs.current.uiSize, UiSizePreference.big);
    await prefs.close();

    final reopenedBig = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(reopenedBig.current.uiSize, UiSizePreference.big);

    await reopenedBig.update(
      reopenedBig.current.copyWith(uiSize: UiSizePreference.desk),
    );
    await reopenedBig.close();

    final reopenedDesk = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(reopenedDesk.current.uiSize, UiSizePreference.desk);

    await reopenedDesk.update(reopenedDesk.current.copyWith(uiSize: null));
    await reopenedDesk.close();

    final reopenedUnset = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(reopenedUnset.current.uiSize, isNull);
    await reopenedUnset.close();
  });

  test('LocalPreferences equality and hashCode reflect uiSize changes', () {
    const unset = LocalPreferences();
    final desk = unset.copyWith(uiSize: UiSizePreference.desk);
    final big = unset.copyWith(uiSize: UiSizePreference.big);
    final big2 = unset.copyWith(uiSize: UiSizePreference.big);

    expect(unset == desk, isFalse);
    expect(unset == big, isFalse);
    expect(desk == big, isFalse);
    expect(unset.hashCode, isNot(desk.hashCode));
    expect(unset.hashCode, isNot(big.hashCode));
    expect(desk.hashCode, isNot(big.hashCode));
    expect(big == big2, isTrue);
    expect(big.hashCode, equals(big2.hashCode));
  });

  test('phoneTabBarMode round-trips default, icon, and text through MachinePreferences', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SharedPreferences.getInstance();
    const channel = MethodChannel('embyview/media_folder_test_phone_tab_bar_mode');

    final prefs = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(prefs.current.phoneTabBarMode, PhoneTabBarMode.iconAndText);

    await prefs.update(prefs.current.copyWith(phoneTabBarMode: PhoneTabBarMode.icon));
    expect(prefs.current.phoneTabBarMode, PhoneTabBarMode.icon);
    await prefs.close();

    final reopenedIcon = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(reopenedIcon.current.phoneTabBarMode, PhoneTabBarMode.icon);

    await reopenedIcon.update(
      reopenedIcon.current.copyWith(phoneTabBarMode: PhoneTabBarMode.text),
    );
    await reopenedIcon.close();

    final reopenedText = await MachinePreferences.open(
      store: store,
      folder: channel,
      useSmb: false,
    );
    expect(reopenedText.current.phoneTabBarMode, PhoneTabBarMode.text);
    await reopenedText.close();
  });

  test('LocalPreferences equality and hashCode reflect phoneTabBarMode changes', () {
    const def = LocalPreferences();
    final icon = def.copyWith(phoneTabBarMode: PhoneTabBarMode.icon);
    final text = def.copyWith(phoneTabBarMode: PhoneTabBarMode.text);
    final text2 = def.copyWith(phoneTabBarMode: PhoneTabBarMode.text);

    expect(def.phoneTabBarMode, PhoneTabBarMode.iconAndText);
    expect(def == icon, isFalse);
    expect(def == text, isFalse);
    expect(icon == text, isFalse);
    expect(def.hashCode, isNot(icon.hashCode));
    expect(def.hashCode, isNot(text.hashCode));
    expect(icon.hashCode, isNot(text.hashCode));
    expect(text == text2, isTrue);
    expect(text.hashCode, equals(text2.hashCode));
  });
}
