import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_keys.dart';
import 'package:moonfin/embyview/ui/living_room/ev_gamepad_keycap.dart';
import 'package:moonfin/embyview/ui/settings/ev_shortcuts_settings_pane.dart';
import 'package:moonfin/embyview/ui/shell/ev_avatar_menu.dart';
import 'package:moonfin/embyview/ui/shell/ev_notice_capsule.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/shell/ev_shortcuts_overlay.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

Widget _wrapBig(
  Widget child, {
  ThemeMode theme = ThemeMode.cinema,
  Size size = const Size(1920, 1080),
}) => MediaQuery(
  data: MediaQueryData(size: size, disableAnimations: true),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: EvThemeScope(
      themeMode: theme,
      sizeClass: EvSizeClass.big,
      child: child,
    ),
  ),
);

void main() {
  group('EvNoticeCapsule living-room variants', () {
    testWidgets('renders exitConfirm for SOFALUD and standalone without dot', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapBig(
          const EvNoticeCapsule(
            notice: EvNoticeState.exitConfirm(message: '再按返回 回到 SOFALUD'),
          ),
        ),
      );
      expect(find.byKey(const Key('ev_notice_exit_confirm')), findsOneWidget);
      expect(find.text('再按返回 回到 SOFALUD'), findsOneWidget);
      expect(find.byKey(const Key('ev_notice_dot_ok')), findsNothing);
      expect(find.byKey(const Key('ev_notice_dot_offline')), findsNothing);

      final text = tester.widget<Text>(find.text('再按返回 回到 SOFALUD'));
      expect(text.style?.fontSize, greaterThanOrEqualTo(28.0));

      await tester.pumpWidget(
        _wrapBig(
          const EvNoticeCapsule(
            notice: EvNoticeState.exitConfirm(message: '再按返回 退出 EmbyView'),
          ),
          theme: ThemeMode.paper,
        ),
      );
      expect(find.text('再按返回 退出 EmbyView'), findsOneWidget);
    });

    testWidgets('renders gamepadDisconnected browsing capsule with warning dot', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapBig(
          const EvNoticeCapsule(
            notice: EvNoticeState.gamepadDisconnected(),
          ),
        ),
      );
      expect(
        find.byKey(const Key('ev_notice_gamepad_disconnected')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ev_notice_dot_gamepad_off')), findsOneWidget);
      expect(find.text('手柄已断开 · 键盘也能操作'), findsOneWidget);

      final text = tester.widget<Text>(find.text('手柄已断开 · 键盘也能操作'));
      expect(text.style?.fontSize, greaterThanOrEqualTo(28.0));
    });
  });

  group('EvShortcutsOverlay gamepad tab & EvGamepadKeycap', () {
    testWidgets('shows DS5 colored face keycaps, two columns, footnote, and big font >= 28', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var closed = false;
      await tester.pumpWidget(
        _wrapBig(
          EvShortcutsOverlay(
            onClose: () => closed = true,
            initialTab: EvShortcutsTab.gamepad,
            showGamepadTab: true,
            gamepadProfile: EvGamepadProfile.ds5,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('ev_shortcuts_tab_segment')), findsOneWidget);
      expect(find.byKey(const Key('ev_shortcuts_gamepad_columns')), findsOneWidget);
      expect(find.text('浏览'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('播放 / 暂停'), findsOneWidget);
      expect(find.text('出控制栏'), findsOneWidget);
      expect(find.text('海报墙筛选'), findsOneWidget);
      expect(find.text('L1'), findsOneWidget);
      expect(find.text('R1'), findsOneWidget);
      expect(find.byKey(const Key('ev_ps_keycap_×')), findsWidgets);
      expect(find.byKey(const Key('ev_ps_keycap_○')), findsWidgets);
      expect(find.byKey(const Key('ev_ps_keycap_□')), findsOneWidget);
      expect(find.text(evGamepadGuideFootnote), findsOneWidget);

      // Verify big-screen typography floor >= 28 on all rendered Text widgets.
      for (final element in find.byType(Text).evaluate()) {
        final widget = element.widget as Text;
        final fontSize = widget.style?.fontSize ?? 0;
        expect(
          fontSize,
          greaterThanOrEqualTo(28.0),
          reason: 'Text "${widget.data}" fontSize=$fontSize < 28',
        );
      }

      // Gamepad B closes the overlay.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.gameButtonB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.gameButtonB);
      expect(closed, isTrue);
    });

    testWidgets('maps Xbox keycaps (A/B/X/LB/RB) and switches between tabs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapBig(
          EvShortcutsOverlay(
            onClose: () {},
            initialTab: EvShortcutsTab.gamepad,
            showGamepadTab: true,
            gamepadProfile: EvGamepadProfile.xbox,
          ),
          theme: ThemeMode.paper,
        ),
      );
      await tester.pump();

      expect(find.text('A'), findsWidgets);
      expect(find.text('B'), findsWidgets);
      expect(find.text('X'), findsOneWidget);
      expect(find.text('LB'), findsOneWidget);
      expect(find.text('RB'), findsOneWidget);
      expect(find.byKey(const Key('ev_ps_keycap_×')), findsNothing);

      // Switch to keyboard tab by tapping segment button.
      await tester.tap(find.byKey(const Key('ev_shortcuts_tab_keyboard')));
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcuts_gamepad_columns')), findsNothing);
      expect(find.text('窗口'), findsOneWidget);

      // Switch back to gamepad tab using arrowRight.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.byKey(const Key('ev_shortcuts_gamepad_columns')), findsOneWidget);
    });
  });

  group('Shared key map, player notices & shortcuts entry points', () {
    test('gameButtonStart maps to EvMenuIntent in both focus shortcut tables', () {
      const activator = SingleActivator(LogicalKeyboardKey.gameButtonStart);
      expect(evDefaultNavShortcuts[activator], isA<EvMenuIntent>());
      expect(evNavShortcutsWithoutBack[activator], isA<EvMenuIntent>());
    });

    test('EvPlayer.persistentNoticeListenable updates cleanly', () {
      addTearDown(() => EvPlayer.setPersistentNotice(null));
      expect(EvPlayer.persistentNoticeListenable.value, isNull);
      const notice = EvPlayerNotice(message: '手柄已断开 · 已暂停，连上后按播放继续');
      EvPlayer.setPersistentNotice(notice);
      expect(EvPlayer.persistentNoticeListenable.value, notice);
      EvPlayer.setPersistentNotice(null);
      expect(EvPlayer.persistentNoticeListenable.value, isNull);
    });

    testWidgets('EvShortcutsSettingsPane opens shortcuts overlay button when provided', (
      tester,
    ) async {
      var opened = false;
      await tester.pumpWidget(
        _wrapBig(
          SingleChildScrollView(
            child: EvShortcutsSettingsPane(
              onUpdatePrefs: (_) {},
              onOpenShortcutsOverlay: () => opened = true,
            ),
          ),
        ),
      );
      final btn = find.byKey(const Key('ev_settings_open_shortcuts_overlay'));
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      expect(opened, isTrue);
    });

    test('evGamepadTokenLabel maps Xbox tokens and preserves DS5 tokens', () {
      expect(evGamepadTokenLabel('×', EvGamepadProfile.ds5), '×');
      expect(evGamepadTokenLabel('×', EvGamepadProfile.xbox), 'A');
      expect(evGamepadTokenLabel('○', EvGamepadProfile.xbox), 'B');
      expect(evGamepadTokenLabel('□', EvGamepadProfile.xbox), 'X');
      expect(evGamepadTokenLabel('△', EvGamepadProfile.xbox), 'Y');
      expect(evGamepadTokenLabel('L1', EvGamepadProfile.xbox), 'LB');
      expect(evGamepadTokenLabel('R1', EvGamepadProfile.xbox), 'RB');
    });
  });
}
