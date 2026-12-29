import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/tv/android_tv_system_back.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';

/// Android 13+ only delivers Back to an app that said it handles it, so these
/// tests watch what the system was last told.
void main() {
  late List<bool> told;
  final navigator = GlobalKey<NavigatorState>();

  void lifecycle(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  Future<void> pumpApp(WidgetTester tester, {required bool enabled}) async {
    told = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          told.add(call.arguments as bool);
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      tester.binding.resetInternalState();
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (_, child) => AndroidTvSystemBackScope(enabled: enabled, child: child!),
        // Like the shell: one route that never blocks a pop, pages inside it.
        home: const PopScope(child: Text('shell')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> visitRoute(WidgetTester tester) async {
    unawaited(navigator.currentState!.push<void>(
      MaterialPageRoute<void>(builder: (_) => const PopScope(canPop: false, child: Text('player'))),
    ));
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('shell'), findsOneWidget);
  }

  testWidgets('on TV the system is told the app handles Back, also after the player closes', (tester) async {
    lifecycle(tester, AppLifecycleState.resumed);
    await pumpApp(tester, enabled: true);
    expect(told, isNotEmpty);
    await visitRoute(tester);
    expect(told, everyElement(isTrue));
  });

  testWidgets('on TV Back is claimed again whenever an activity resumes', (tester) async {
    lifecycle(tester, AppLifecycleState.detached);
    await pumpApp(tester, enabled: true);
    expect(told, isEmpty);

    lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(told, isNotEmpty);
    expect(told, everyElement(isTrue));

    told.clear();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
      AppLifecycleState.resumed,
    ]) {
      lifecycle(tester, state);
    }
    await tester.pump();
    expect(told, [true]);
  });

  testWidgets('elsewhere the Navigator keeps answering, so the phone Back gesture is untouched', (tester) async {
    lifecycle(tester, AppLifecycleState.resumed);
    await pumpApp(tester, enabled: false);
    await visitRoute(tester);
    expect(told, contains(true));
    expect(told.last, isFalse);
  });

  group('Back on the bottom route', () {
    late int home;
    void back(String path) => dispatchEmbyViewSystemBack(path, goHome: () => home++);

    setUp(() {
      home = 0;
      EvMenuChannel.instance.configureClockForTesting(null);
    });

    test('goes to the EmbyView page on screen when there is one', () {
      final actions = <String>[];
      final token = EvMenuChannel.instance.registerHandler((action, _) {
        actions.add(action);
        return true;
      });
      addTearDown(() => EvMenuChannel.instance.unregisterHandler(token));
      back('/embyview');
      back('/item/1');
      expect(actions, [EvMenuAction.back, EvMenuAction.back]);
      expect(home, 0);
    });

    test('leaves an item opened from a launcher card for home', () {
      back('/item/1');
      expect(home, 1);
      back('/embyview');
      expect(home, 1);
    });
  });

  // app.dart is upstream's file; a merge can drop the one line that mounts it.
  test('the app mounts the scope for Android TV only', () {
    expect(
      File('lib/app.dart').readAsStringSync(),
      matches(RegExp(r'AndroidTvSystemBackScope\(\s*enabled: isEmbyViewAndroidTv,')),
    );
  });
}
