import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_root.dart';

void main() {
  Future<void> keyDown(
    WidgetTester tester,
    LogicalKeyboardKey logical, {
    PhysicalKeyboardKey? physical,
    String? character,
    String? platform,
  }) async {
    await simulateKeyDownEvent(
      logical,
      physicalKey: physical,
      character: character,
      platform: platform,
    );
    await tester.pump();
  }

  Future<void> keyRepeat(
    WidgetTester tester,
    LogicalKeyboardKey logical, {
    PhysicalKeyboardKey? physical,
    String? character,
    String? platform,
  }) async {
    await simulateKeyRepeatEvent(
      logical,
      physicalKey: physical,
      character: character,
      platform: platform,
    );
    await tester.pump();
  }

  Future<void> keyUp(
    WidgetTester tester,
    LogicalKeyboardKey logical, {
    PhysicalKeyboardKey? physical,
    String? platform,
  }) async {
    await simulateKeyUpEvent(
      logical,
      physicalKey: physical,
      platform: platform,
    );
    await tester.pump();
  }

  testWidgets('Esc with character down + 50ms up triggers short back once', (
    tester,
  ) async {
    var onBack = 0;
    var onBackHold = 0;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: EvFocusRoot(
          onBack: () => onBack++,
          onBackHold: () => onBackHold++,
          child: const Focus(
            autofocus: true,
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    await tester.pump();

    await keyDown(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
      character: '\x1b',
    );
    await tester.pump(const Duration(milliseconds: 50));
    await keyUp(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(onBack, 1);
    expect(onBackHold, 0);
  });

  testWidgets('browserBack down + 50ms up triggers short back once', (
    tester,
  ) async {
    var onBack = 0;
    var onBackHold = 0;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: EvFocusRoot(
          onBack: () => onBack++,
          onBackHold: () => onBackHold++,
          child: const Focus(
            autofocus: true,
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    await tester.pump();

    await keyDown(
      tester,
      LogicalKeyboardKey.browserBack,
      physical: PhysicalKeyboardKey.browserBack,
      platform: 'windows',
    );
    await tester.pump(const Duration(milliseconds: 50));
    await keyUp(
      tester,
      LogicalKeyboardKey.browserBack,
      physical: PhysicalKeyboardKey.browserBack,
      platform: 'windows',
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(onBack, 1);
    expect(onBackHold, 0);
  });

  testWidgets('Esc down + repeat + up within 600ms triggers short back once', (
    tester,
  ) async {
    var onBack = 0;
    var onBackHold = 0;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: EvFocusRoot(
          onBack: () => onBack++,
          onBackHold: () => onBackHold++,
          child: const Focus(
            autofocus: true,
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    await tester.pump();

    await keyDown(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
      character: '\x1b',
    );
    await tester.pump(const Duration(milliseconds: 100));
    await keyRepeat(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
      character: '\x1b',
    );
    await tester.pump(const Duration(milliseconds: 100));
    await keyUp(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(onBack, 1);
    expect(onBackHold, 0);
  });

  testWidgets(
    'Esc up cancels timer when focus moves outside EvFocusRoot before release',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;
      final outsideFocus = FocusNode(debugLabel: 'outside');
      addTearDown(outsideFocus.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Focus(
                focusNode: outsideFocus,
                child: const SizedBox(width: 10, height: 10),
              ),
              EvFocusRoot(
                onBack: () => onBack++,
                onBackHold: () => onBackHold++,
                child: const Focus(
                  autofocus: true,
                  child: SizedBox(width: 100, height: 100),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 50));

      outsideFocus.requestFocus();
      await tester.pump();
      expect(outsideFocus.hasPrimaryFocus, isTrue);

      await keyUp(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 700));

      expect(onBack, 1);
      expect(onBackHold, 0);
    },
  );

  testWidgets(
    'Esc up cancels timer when shouldIgnoreBackKey becomes true before release',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;
      var ignoreBack = false;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EvFocusRoot(
            onBack: () => onBack++,
            onBackHold: () => onBackHold++,
            shouldIgnoreBackKey: () => ignoreBack,
            child: const Focus(
              autofocus: true,
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pump();

      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 50));

      ignoreBack = true;

      await keyUp(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 700));

      expect(onBack, 1);
      expect(onBackHold, 0);
    },
  );

  testWidgets(
    'KeyUp reaching HardwareKeyboard with cleared focus cancels hold timer',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;
      final childFocus = FocusNode(debugLabel: 'child');
      addTearDown(childFocus.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EvFocusRoot(
            onBack: () => onBack++,
            onBackHold: () => onBackHold++,
            child: Focus(
              focusNode: childFocus,
              autofocus: true,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(childFocus.hasPrimaryFocus, isTrue);

      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 50));

      childFocus.unfocus();
      await tester.pump();
      expect(childFocus.hasFocus, isFalse);

      await keyUp(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 700));

      expect(onBack, 1);
      expect(onBackHold, 0);
    },
  );

  testWidgets(
    'Timer checks HardwareKeyboard.physicalKeysPressed when KeyUp was missed',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EvFocusRoot(
            onBack: () => onBack++,
            onBackHold: () => onBackHold++,
            child: const Focus(
              autofocus: true,
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pump();

      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Simulate release recorded in HardwareKeyboard without reaching EvFocusRoot.
      HardwareKeyboard.instance.clearState();
      expect(
        HardwareKeyboard.instance.physicalKeysPressed.contains(
          PhysicalKeyboardKey.escape,
        ),
        isFalse,
      );

      await tester.pump(const Duration(milliseconds: 700));

      expect(onBack, 1);
      expect(onBackHold, 0);
    },
  );

  testWidgets(
    'Esc held for 700ms fires onBackHold once and up does not fire onBack',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: EvFocusRoot(
            onBack: () => onBack++,
            onBackHold: () => onBackHold++,
            child: const Focus(
              autofocus: true,
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pump();

      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 700));

      expect(onBackHold, 1);
      expect(onBack, 0);

      await keyUp(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(onBackHold, 1);
      expect(onBack, 0);
    },
  );

  testWidgets(
    'Esc while TextField is focused keeps existing isBackKey behavior',
    (tester) async {
      var onBack = 0;
      var onBackHold = 0;
      final controller = TextEditingController();
      final focusNode = FocusNode();
      addTearDown(() {
        controller.dispose();
        focusNode.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EvFocusRoot(
              onBack: () => onBack++,
              onBackHold: () => onBackHold++,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);

      // Backspace is ignored while editing text (not a back key when editing).
      await keyDown(
        tester,
        LogicalKeyboardKey.backspace,
        physical: PhysicalKeyboardKey.backspace,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await keyUp(
        tester,
        LogicalKeyboardKey.backspace,
        physical: PhysicalKeyboardKey.backspace,
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(onBack, 0);
      expect(onBackHold, 0);

      // Esc remains a back key even when editing text.
      await keyDown(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
        character: '\x1b',
      );
      await tester.pump(const Duration(milliseconds: 50));
      await keyUp(
        tester,
        LogicalKeyboardKey.escape,
        physical: PhysicalKeyboardKey.escape,
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(onBack, 1);
      expect(onBackHold, 0);
    },
  );

  testWidgets('onBackKeyTrace reports structured decisions without text content', (
    tester,
  ) async {
    var onBack = 0;
    var onBackHold = 0;
    final traces = <(String, Map<String, Object?>)>[];

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: EvFocusRoot(
          onBack: () => onBack++,
          onBackHold: () => onBackHold++,
          onBackKeyTrace: (event, details) => traces.add((event, details)),
          child: const Focus(
            autofocus: true,
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );
    await tester.pump();

    // Short press with Esc character.
    await keyDown(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
      character: '\x1b',
    );
    await tester.pump(const Duration(milliseconds: 50));
    await keyUp(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(onBack, 1);
    expect(onBackHold, 0);
    expect(traces.map((t) => t.$1).toList(), ['armed', 'short']);
    expect(traces[0].$2['eventType'], 'down');
    expect(traces[0].$2['hasCharacter'], isTrue);
    expect(traces[0].$2['held'], isFalse);
    expect(traces[0].$2['logicalKeyId'], isA<String>());
    expect(traces[0].$2['physicalKeyId'], isA<String>());
    expect(traces[0].$2.containsKey('character'), isFalse);
    expect(traces[1].$2['eventType'], 'up');
    expect(traces[1].$2['held'], isTrue);

    traces.clear();

    // Long press then release.
    await keyDown(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
    );
    await tester.pump(const Duration(milliseconds: 700));
    await keyUp(
      tester,
      LogicalKeyboardKey.escape,
      physical: PhysicalKeyboardKey.escape,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(onBack, 1);
    expect(onBackHold, 1);
    expect(
      traces.map((t) => t.$1).toList(),
      ['armed', 'hold', 'release_after_hold'],
    );
  });

  group('Windows back key state', () {
    const zero = PhysicalKeyboardKey(0x1600000000);
    const windows = TargetPlatformVariant({TargetPlatform.windows});
    const esc = LogicalKeyboardKey.escape;
    const browser = LogicalKeyboardKey.browserBack;
    late List<String> actions;
    late List<String> decisions;
    late List<int> queries;
    late EvBackHoldTracker tracker;
    late Future<bool?> Function(int) query;
    var physicalPressed = false;

    setUp(() {
      actions = [];
      decisions = [];
      queries = [];
      physicalPressed = false;
      query = (_) async => false;
      tracker = EvBackHoldTracker(
        holdDuration: const Duration(milliseconds: 600),
        isPhysicalKeyPressed: (_) => physicalPressed,
        isOsKeyPressed: (vk) {
          queries.add(vk);
          return query(vk);
        },
        onBack: () => actions.add('short'),
        onBackHold: () => actions.add('hold'),
        onTrace: (_, details) => decisions.add(details['decision']! as String),
      );
    });
    tearDown(() => tracker.dispose());

    void down([
      LogicalKeyboardKey key = esc,
      PhysicalKeyboardKey physical = zero,
    ]) {
      tracker.arm(
        KeyDownEvent(
          physicalKey: physical,
          logicalKey: key,
          timeStamp: Duration.zero,
        ),
        source: 'hardware',
      );
    }

    bool up(LogicalKeyboardKey key, PhysicalKeyboardKey physical) =>
        tracker.handleHeldKeyEvent(
          KeyUpEvent(
            physicalKey: physical,
            logicalKey: key,
            timeStamp: Duration.zero,
          ),
          source: 'hardware',
        );

    for (final (key, vk) in [(esc, 0x1b), (browser, 0xa6)]) {
      testWidgets('${key.debugName} without up returns at 50ms', (
        tester,
      ) async {
        down(key);
        await tester.pump(const Duration(milliseconds: 49));
        expect(queries, isEmpty);
        expect(actions, isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(actions, ['short']);
        expect(decisions, ['armed', 'short_os_released']);
        expect(tracker.isHolding, isFalse);
        await tester.pump(const Duration(milliseconds: 700));
        expect(queries, [vk]);
        expect(actions, ['short']);
      }, variant: windows);
    }

    testWidgets('without up holds once at 600ms and accepts next press', (
      tester,
    ) async {
      var pressed = true;
      query = (_) async => pressed;
      down();
      await tester.pump(const Duration(milliseconds: 599));
      expect(actions, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(actions, ['hold']);
      expect(decisions, ['armed', 'hold_os_pressed']);
      await tester.pump(const Duration(milliseconds: 400));
      pressed = false;
      await tester.pump(const Duration(milliseconds: 50));
      expect(tracker.isHolding, isFalse);
      expect(actions, ['hold']);
      down();
      await tester.pump(const Duration(milliseconds: 50));
      expect(actions, ['hold', 'short']);
    }, variant: windows);

    testWidgets('release on the 600ms check overrides earlier held samples', (
      tester,
    ) async {
      var pressed = true;
      query = (_) async => pressed;
      down(browser);
      await tester.pump(const Duration(milliseconds: 599));
      pressed = false;
      await tester.pump(const Duration(milliseconds: 1));
      expect(actions, ['short']);
      expect(decisions.last, 'short_os_released');
    }, variant: windows);

    testWidgets('unavailable query keeps the original timer', (tester) async {
      query = (_) async => throw MissingPluginException();
      down();
      await tester.pump(const Duration(milliseconds: 599));
      expect(queries, [0x1b]);
      expect(actions, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(decisions, ['armed', 'short_unpressed_on_timer']);
      expect(actions, ['short']);
    }, variant: windows);

    testWidgets('late result after a real up cannot end the next press', (
      tester,
    ) async {
      final pending = Completer<bool?>();
      query = (_) => pending.future;
      down();
      await tester.pump(const Duration(milliseconds: 50));
      expect(up(esc, zero), isTrue);
      down();
      pending.complete(false);
      await tester.pump();
      expect(actions, ['short']);
      expect(tracker.isHolding, isTrue);
      expect(up(esc, zero), isTrue);
      expect(actions, ['short', 'short']);
    }, variant: windows);

    testWidgets('real Esc keeps short, hold and alias up handling', (
      tester,
    ) async {
      const real = PhysicalKeyboardKey(0x70029);
      down(esc, real);
      await tester.pump(const Duration(milliseconds: 80));
      expect(up(esc, real), isTrue);
      physicalPressed = true;
      down(esc, real);
      await tester.pump(const Duration(milliseconds: 600));
      expect(up(esc, real), isTrue);
      down(esc, real);
      physicalPressed = false;
      expect(up(LogicalKeyboardKey.altLeft, real), isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      expect(up(esc, real), isTrue);
      expect(actions, ['short', 'hold', 'hold']);
      expect(decisions, [
        'armed',
        'short',
        'armed',
        'hold',
        'release_after_hold',
        'armed',
        'ignored_alias_up',
        'hold',
        'release_after_hold',
      ]);
      expect(queries, isEmpty);
    }, variant: windows);

    testWidgets(
      'other platforms skip the query even for scan code zero',
      (tester) async {
        down();
        await tester.pump(const Duration(milliseconds: 600));
        expect(queries, isEmpty);
        expect(decisions, ['armed', 'short_unpressed_on_timer']);
        expect(actions, ['short']);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  });

  testWidgets(
    'A9: scan-code-0 short press ignores aliased altLeft up and fires onBack once',
    (tester) async {
      const scanCodeZeroKey = PhysicalKeyboardKey(0x1600000000);
      final pressed = <PhysicalKeyboardKey>{};
      var onBack = 0;
      var onBackHold = 0;
      final traces = <String>[];

      final tracker = EvBackHoldTracker(
        holdDuration: const Duration(milliseconds: 600),
        isPhysicalKeyPressed: pressed.contains,
        onBack: () => onBack++,
        onBackHold: () => onBackHold++,
        onTrace: (event, _) => traces.add(event),
      );
      addTearDown(tracker.dispose);

      // Esc down on physical key 0x1600000000.
      pressed.add(scanCodeZeroKey);
      tracker.arm(
        const KeyDownEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration.zero,
        ),
        source: 'hardware',
      );

      // Same physical key receives aliased altLeft up (removes physical key from pressed).
      pressed.remove(scanCodeZeroKey);
      final aliasConsumed = tracker.handleHeldKeyEvent(
        const KeyUpEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.altLeft,
          timeStamp: Duration(milliseconds: 1),
        ),
        source: 'hardware',
      );
      expect(aliasConsumed, isFalse);
      expect(tracker.isHolding, isTrue);
      expect(tracker.isPhysicalKeyAliased, isTrue);

      await tester.pump(const Duration(milliseconds: 80));

      // Real Esc up ends the press as short back.
      final escUpConsumed = tracker.handleHeldKeyEvent(
        const KeyUpEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration(milliseconds: 81),
        ),
        source: 'hardware',
      );
      expect(escUpConsumed, isTrue);
      expect(tracker.isHolding, isFalse);
      expect(tracker.isPhysicalKeyAliased, isFalse);

      await tester.pump(const Duration(milliseconds: 700));

      expect(onBack, 1);
      expect(onBackHold, 0);
      expect(traces, ['armed', 'ignored_alias_up', 'short']);
    },
  );

  testWidgets(
    'A9: scan-code-0 long press ignores aliased altLeft up, skips physicalKeysPressed recheck, and fires onBackHold once',
    (tester) async {
      const scanCodeZeroKey = PhysicalKeyboardKey(0x1600000000);
      final pressed = <PhysicalKeyboardKey>{};
      var onBack = 0;
      var onBackHold = 0;
      final traces = <String>[];

      final tracker = EvBackHoldTracker(
        holdDuration: const Duration(milliseconds: 600),
        isPhysicalKeyPressed: pressed.contains,
        onBack: () => onBack++,
        onBackHold: () => onBackHold++,
        onTrace: (event, _) => traces.add(event),
      );
      addTearDown(tracker.dispose);

      // Esc down on physical key 0x1600000000.
      pressed.add(scanCodeZeroKey);
      tracker.arm(
        const KeyDownEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration.zero,
        ),
        source: 'hardware',
      );

      // Same physical key receives aliased altLeft up (removes physical key from pressed).
      pressed.remove(scanCodeZeroKey);
      final aliasConsumed = tracker.handleHeldKeyEvent(
        const KeyUpEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.altLeft,
          timeStamp: Duration(milliseconds: 1),
        ),
        source: 'hardware',
      );
      expect(aliasConsumed, isFalse);
      expect(pressed.contains(scanCodeZeroKey), isFalse);

      // Hold for 650ms -> skips physicalKeysPressed check and fires onBackHold.
      await tester.pump(const Duration(milliseconds: 650));
      expect(onBackHold, 1);
      expect(onBack, 0);

      // Later real Esc up releases without firing onBack.
      final escUpConsumed = tracker.handleHeldKeyEvent(
        const KeyUpEvent(
          physicalKey: scanCodeZeroKey,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration(milliseconds: 651),
        ),
        source: 'hardware',
      );
      expect(escUpConsumed, isTrue);
      expect(tracker.isHolding, isFalse);
      expect(tracker.isPhysicalKeyAliased, isFalse);

      await tester.pump(const Duration(milliseconds: 100));
      expect(onBackHold, 1);
      expect(onBack, 0);
      expect(traces, ['armed', 'ignored_alias_up', 'hold', 'release_after_hold']);

      // Subsequent normal press without alias still runs short_unpressed_on_timer when key is no longer pressed.
      traces.clear();
      tracker.arm(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.escape,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration(milliseconds: 800),
        ),
        source: 'hardware',
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(onBack, 1);
      expect(onBackHold, 1);
      expect(traces, ['armed', 'short_unpressed_on_timer']);
    },
  );
}
