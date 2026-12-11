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
}
