import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/ui/shell/ev_menu_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final menu = EvMenuChannel.instance;
  final tokens = <Object>[];
  Object register(
    String name,
    List<String> calls, {
    bool child = false,
    bool handled = true,
  }) {
    final token = menu.registerHandler((_, _) {
      calls.add(name);
      return handled;
    }, restorePrevious: child);
    tokens.add(token);
    return token;
  }

  tearDown(() {
    for (final token in tokens) {
      menu.unregisterHandler(token);
    }
    tokens.clear();
    menu.configureClockForTesting(null);
    expect(menu.hasHandler, isFalse);
  });

  test(
    'replacing root leaves live player above it, then restores new root',
    () {
      final calls = <String>[];
      final oldRoot = register('old root', calls);
      final player = register('player', calls, child: true);
      register('rebuilt root', calls);
      menu.unregisterHandler(oldRoot);
      expect(menu.dispatchAction(EvMenuAction.back), isTrue);
      expect(calls, ['player']);
      menu.unregisterHandler(player);
      expect(menu.dispatchAction(EvMenuAction.back), isTrue);
      expect(calls, ['player', 'rebuilt root']);
    },
  );

  test(
    'false bubbles through children and removal in either order is safe',
    () {
      final calls = <String>[];
      final root = register('root', calls, handled: false);
      final downloads = register(
        'downloads',
        calls,
        child: true,
        handled: false,
      );
      final player = register('player', calls, child: true, handled: false);
      expect(menu.dispatchAction(EvMenuAction.back), isFalse);
      expect(calls, ['player', 'downloads', 'root']);
      menu.unregisterHandler(downloads);
      menu.unregisterHandler(root);
      calls.clear();
      expect(menu.dispatchAction(EvMenuAction.back), isFalse);
      expect(calls, ['player']);
      menu.unregisterHandler(player);
      expect(menu.hasHandler, isFalse);
    },
  );

  test('child created before root stays above root', () {
    final calls = <String>[];
    register('player', calls, child: true);
    register('root', calls);
    expect(menu.dispatchAction(EvMenuAction.back), isTrue);
    expect(calls, ['player']);
  });

  test(
    'Mac and TV single root replacement and deduplication are unchanged',
    () {
      final calls = <String>[];
      final oldRoot = register('old', calls);
      final root = register('root', calls);
      menu.unregisterHandler(oldRoot);
      menu.configureClockForTesting(() => DateTime(2026));
      expect(
        menu.dispatchAction(EvMenuAction.back, source: EvMenuActionSource.menu),
        isTrue,
      );
      expect(
        menu.dispatchAction(
          EvMenuAction.back,
          source: EvMenuActionSource.keyboard,
        ),
        isTrue,
      );
      expect(calls, ['root']);
      menu.unregisterHandler(root);
      expect(menu.dispatchAction(EvMenuAction.back), isFalse);
    },
  );
}
