import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

void main() {
  test('A3-2c player tokens: phone 44/20, desk 56/32, big unchanged', () {
    final phone = EvScale.fromSize(
      const Size(390, 844),
      sizeClass: EvSizeClass.phone,
    );
    final desk = EvScale.fromSize(
      const Size(1440, 900),
      sizeClass: EvSizeClass.desk,
    );
    final big = EvScale.fromSize(
      const Size(1920, 1080),
      sizeClass: EvSizeClass.big,
    );
    expect(phone.playerBarButtonSize, 44);
    expect(phone.playerBarIconSize, 20);
    expect(desk.playerBarButtonSize, 56);
    expect(desk.playerBarIconSize, 32);
    expect(big.playerBarButtonSize, big.rem(2.875));
    expect(big.playerBarIconSize, big.rem(1.5));
  });

  for (final size in EvSizeClass.values) {
    testWidgets('A3-2c appearance size row visibility is derived from $size', (
      tester,
    ) async {
      // A wide test canvas keeps unrelated appearance cards out of this check.
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: size,
              child: SingleChildScrollView(
                child: EvLookSettingsPane(
                  prefs: const LocalPreferences(uiSize: UiSizePreference.big),
                  onUpdatePrefs: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('界面尺寸'),
        size == EvSizeClass.phone ? findsNothing : findsOneWidget,
      );
      expect(find.text('手机'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
