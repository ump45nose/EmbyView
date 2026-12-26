import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/gallery/ev_component_gallery_page.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/util/tv_ui_scale.dart';

Widget _harness({
  required Widget child,
  bool initialKeyboardMode = true,
  ThemeMode themeMode = ThemeMode.cinema,
  EvSizeClass sizeClass = EvSizeClass.desk,
  TargetPlatform? platform,
  VoidCallback? onPrevZone,
  VoidCallback? onNextZone,
  VoidCallback? onMenu,
}) {
  return EvThemeScope(
    themeMode: themeMode,
    sizeClass: sizeClass,
    child: MaterialApp(
      home: EvFocusRoot(
        initialKeyboardMode: initialKeyboardMode,
        platform: platform,
        onPrevZone: onPrevZone,
        onNextZone: onNextZone,
        onMenu: onMenu,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: EvScaleScope(sizeClass: sizeClass, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('scaled TV canvas: focusing a card cut off by the screen edge scrolls it into view', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.reset);
    final first = FocusNode(), second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    Widget card(FocusNode node, double height) => EvInteractive(
          focusNode: node,
          label: '海报',
          onTap: () {},
          builder: (_, _, _) => SizedBox(width: 200, height: height),
        );
    // Canvas is 1150x647: the second card ends at 720, off screen, while its
    // on-screen edge (601) is still a smaller number than the canvas height.
    await tester.pumpWidget(TvUiScale(
      child: _harness(
        sizeClass: EvSizeClass.big,
        child: SingleChildScrollView(
          child: Column(children: [
            card(first, 340),
            const SizedBox(height: 40),
            card(second, 340),
            const SizedBox(height: 900),
          ]),
        ),
      ),
    ));
    first.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(second.hasPrimaryFocus, isTrue);
    expect(second.rect.bottom, lessThanOrEqualTo(540));
  });

  group('EvFocusModality (mouse hides focus ring, keyboard shows immediately)', () {
    testWidgets('hides focus ring on mouse move and shows on arrow key', (tester) async {
      final btnNode = FocusNode(debugLabel: 'btn');
      addTearDown(btnNode.dispose);

      bool? observedKeyboardMode;
      bool? observedInteractiveFocused;

      await tester.pumpWidget(
        _harness(
          initialKeyboardMode: false,
          child: Center(
            child: Builder(
              builder: (ctx) {
                observedKeyboardMode = EvFocusModality.isKeyboardMode(ctx);
                return EvInteractive(
                  focusNode: btnNode,
                  label: '测试按钮',
                  onTap: () {},
                  builder: (_, _, focused) {
                    observedInteractiveFocused = focused;
                    return const SizedBox(width: 120, height: 48);
                  },
                );
              },
            ),
          ),
        ),
      );

      btnNode.requestFocus();
      await tester.pump();

      // Pointer mode: FocusNode has focus, but visual focus ring is hidden.
      expect(btnNode.hasFocus, isTrue);
      expect(observedKeyboardMode, isFalse);
      expect(observedInteractiveFocused, isFalse);

      // Press an arrow key -> immediately enters keyboard mode and shows focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(observedKeyboardMode, isTrue);
      expect(observedInteractiveFocused, isTrue);

      // Move mouse -> immediately hides focus ring while node keeps logical focus.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(10, 10));
      await gesture.moveTo(const Offset(120, 80));
      await tester.pump();
      expect(observedKeyboardMode, isFalse);
      expect(observedInteractiveFocused, isFalse);
      expect(btnNode.hasFocus, isTrue);

      // Press a gamepad/remote direction key -> shows focus again.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(observedKeyboardMode, isTrue);
      expect(observedInteractiveFocused, isTrue);
    });
  });

  group('EvFocusFence (initial selected focus, edge trap, Esc restore)', () {
    testWidgets('lands on selected item, traps all 4 edges, and restores focus on Esc', (
      tester,
    ) async {
      final triggerNode = FocusNode(debugLabel: 'trigger');
      final outsideNode = FocusNode(debugLabel: 'outside');
      final item0Node = FocusNode(debugLabel: 'item0');
      final item1Node = FocusNode(debugLabel: 'item1');
      final item2Node = FocusNode(debugLabel: 'item2');
      addTearDown(() {
        triggerNode.dispose();
        outsideNode.dispose();
        item0Node.dispose();
        item1Node.dispose();
        item2Node.dispose();
      });

      var fenceOpen = false;
      var outerLeftTriggered = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _harness(
          initialKeyboardMode: true,
          child: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              return Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, e) {
                  if (e is KeyDownEvent &&
                      e.logicalKey == LogicalKeyboardKey.arrowLeft) {
                    outerLeftTriggered = true;
                  }
                  return KeyEventResult.ignored;
                },
                child: Stack(
                  children: [
                    Row(
                      children: [
                        EvChip(
                          label: '外部左按钮',
                          focusNode: outsideNode,
                          onPressed: () {},
                        ),
                        const SizedBox(width: 24),
                        EvChip(
                          label: '打开弹层',
                          focusNode: triggerNode,
                          onPressed: () => setState(() => fenceOpen = true),
                        ),
                      ],
                    ),
                    if (fenceOpen)
                      Center(
                        child: EvFocusFence(
                          onDismiss: () => setState(() => fenceOpen = false),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EvChip(
                                label: '选项一',
                                focusNode: item0Node,
                                onPressed: () {},
                              ),
                              const SizedBox(width: 12),
                              EvChip(
                                label: '选项二',
                                selected: true,
                                focusNode: item1Node,
                                onPressed: () {},
                              ),
                              const SizedBox(width: 12),
                              EvChip(
                                label: '选项三',
                                focusNode: item2Node,
                                onPressed: () {},
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      // Focus trigger button and open the fence.
      triggerNode.requestFocus();
      await tester.pump();
      expect(triggerNode.hasFocus, isTrue);

      setHostState(() => fenceOpen = true);
      await tester.pump();
      await tester.pump();

      // Automatically lands on the selected item (item1).
      expect(item1Node.hasFocus, isTrue);

      // Arrow left -> item0; arrow left again at edge -> stays on item0 and
      // does NOT leak to outerLeftTriggered or outsideNode!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(item0Node.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(item0Node.hasFocus, isTrue);
      expect(outsideNode.hasFocus, isFalse);
      expect(outerLeftTriggered, isFalse);

      // Arrow up / down at edge -> stays inside fence.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(item0Node.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(item0Node.hasFocus, isTrue);

      // Arrow right to item2, then right again at edge -> stays on item2.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(item1Node.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(item2Node.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(item2Node.hasFocus, isTrue);

      // Esc closes fence and returns focus to the trigger button.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(fenceOpen, isFalse);
      expect(triggerNode.hasFocus, isTrue);
    });

    testWidgets('falls back to first focusable item when nothing is selected', (
      tester,
    ) async {
      final firstNode = FocusNode(debugLabel: 'first');
      final secondNode = FocusNode(debugLabel: 'second');
      addTearDown(() {
        firstNode.dispose();
        secondNode.dispose();
      });

      await tester.pumpWidget(
        _harness(
          child: Center(
            child: EvFocusFence(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvChip(label: '第一项', focusNode: firstNode, onPressed: () {}),
                  const SizedBox(width: 12),
                  EvChip(label: '第二项', focusNode: secondNode, onPressed: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(firstNode.hasFocus, isTrue);
    });
  });

  group('EvSpatialTraversalPolicy (no row skipping, column alignment)', () {
    testWidgets('does not skip an intermediate horizontally offset row (Settings case)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final sidebarPlay = FocusNode(debugLabel: 'sidebar_play');
      final cinemaCard = FocusNode(debugLabel: 'cinema_card');
      final middleRowCtrl = FocusNode(debugLabel: 'middle_row_ctrl');
      final bottomRowBtn = FocusNode(debugLabel: 'bottom_row_btn');
      addTearDown(() {
        sidebarPlay.dispose();
        cinemaCard.dispose();
        middleRowCtrl.dispose();
        bottomRowBtn.dispose();
      });

      await tester.pumpWidget(
        _harness(
          child: Stack(
            children: [
              // Side-by-side left sidebar item overlapping cinemaCard vertically
              // (edgeGap == 0) at [72, 328, 248, 46]
              Positioned(
                left: 72,
                top: 328,
                width: 248,
                height: 46,
                child: EvInteractive(
                  focusNode: sidebarPlay,
                  onTap: () {},
                  builder: (_, _, _) => const SizedBox.expand(),
                ),
              ),
              // Row 1: "影院" card at [379, 229, 233, 179]
              Positioned(
                left: 379,
                top: 229,
                width: 233,
                height: 179,
                child: EvInteractive(
                  focusNode: cinemaCard,
                  onTap: () {},
                  builder: (_, _, _) => const SizedBox.expand(),
                ),
              ),
              // Row 2: intermediate row control shifted right at [880, 470, 220, 36]
              Positioned(
                left: 880,
                top: 470,
                width: 220,
                height: 36,
                child: EvInteractive(
                  focusNode: middleRowCtrl,
                  onTap: () {},
                  builder: (_, _, _) => const SizedBox.expand(),
                ),
              ),
              // Row 3: "1 分钟" at real A1-0 coordinates [762, 842, 64, 30]
              Positioned(
                left: 762,
                top: 842,
                width: 64,
                height: 30,
                child: EvInteractive(
                  focusNode: bottomRowBtn,
                  onTap: () {},
                  builder: (_, _, _) => const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      );

      cinemaCard.requestFocus();
      await tester.pump();
      expect(cinemaCard.hasFocus, isTrue);

      // Press Down -> MUST land on middleRowCtrl, NOT sideways to sidebarPlay
      // and NOT skip to bottomRowBtn!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(sidebarPlay.hasFocus, isFalse);
      expect(middleRowCtrl.hasFocus, isTrue);

      // Press Down again -> lands on bottomRowBtn.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(bottomRowBtn.hasFocus, isTrue);

      // Press Up -> lands back on middleRowCtrl (does not skip it going up either).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(middleRowCtrl.hasFocus, isTrue);
    });

    testWidgets('an ungrouped button can move down into a page whose content is all grouped', (tester) async {
      final top = FocusNode(), item = FocusNode();
      addTearDown(top.dispose);
      addTearDown(item.dispose);
      Widget box(FocusNode node) => Focus(focusNode: node, child: const SizedBox(width: 80, height: 40));
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: FocusScope(
          child: Column(children: [
            box(top),
            const SizedBox(height: 60),
            EvFocusGroup(child: box(item)),
          ]),
        ),
      ));
      expect(
        EvSpatialTraversalPolicy.findTarget(top, top.enclosingScope!, TraversalDirection.down),
        same(item),
      );
    });

    testWidgets('aligns by column on Up/Down within a 3x3 grid and stays in row on Left/Right', (
      tester,
    ) async {
      final nodes = List.generate(9, (i) => FocusNode(debugLabel: 'g$i'));
      addTearDown(() {
        for (final n in nodes) {
          n.dispose();
        }
      });

      await tester.pumpWidget(
        _harness(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var r = 0; r < 3; r++) ...[
                  if (r > 0) const SizedBox(height: 24),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < 3; c++) ...[
                        if (c > 0) const SizedBox(width: 24),
                        EvInteractive(
                          focusNode: nodes[r * 3 + c],
                          onTap: () {},
                          builder: (_, _, _) =>
                              const SizedBox(width: 80, height: 48),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );

      // Start at row 0, col 1 (index 1).
      nodes[1].requestFocus();
      await tester.pump();

      // Down -> row 1, col 1 (index 4).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(nodes[4].hasFocus, isTrue);

      // Down -> row 2, col 1 (index 7).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(nodes[7].hasFocus, isTrue);

      // Right -> row 2, col 2 (index 8).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(nodes[8].hasFocus, isTrue);

      // Right at edge -> stays on row 2, col 2 (never wraps to another row).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(nodes[8].hasFocus, isTrue);

      // Up -> row 1, col 2 (index 5).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(nodes[5].hasFocus, isTrue);
    });
  });

  group('EvTextField directional exit', () {
    testWidgets('Up/Down exit input; Left/Right exit only at caret boundaries', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'ab');
      final topNode = FocusNode(debugLabel: 'top');
      final leftNode = FocusNode(debugLabel: 'left');
      final inputNode = FocusNode(debugLabel: 'input');
      final rightNode = FocusNode(debugLabel: 'right');
      final bottomNode = FocusNode(debugLabel: 'bottom');
      addTearDown(() {
        controller.dispose();
        topNode.dispose();
        leftNode.dispose();
        inputNode.dispose();
        rightNode.dispose();
        bottomNode.dispose();
      });

      await tester.pumpWidget(
        _harness(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvChip(label: '上方按钮', focusNode: topNode, onPressed: () {}),
                const SizedBox(height: 24),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvChip(label: '左侧按钮', focusNode: leftNode, onPressed: () {}),
                    const SizedBox(width: 24),
                    SizedBox(
                      width: 240,
                      child: EvTextField(
                        controller: controller,
                        focusNode: inputNode,
                        placeholder: '搜索',
                      ),
                    ),
                    const SizedBox(width: 24),
                    EvChip(label: '右侧按钮', focusNode: rightNode, onPressed: () {}),
                  ],
                ),
                const SizedBox(height: 24),
                EvChip(label: '下方按钮', focusNode: bottomNode, onPressed: () {}),
              ],
            ),
          ),
        ),
      );

      // Focus input with caret in the middle (offset 1 of 'ab').
      inputNode.requestFocus();
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      expect(inputNode.hasFocus, isTrue);

      // Left while caret is in middle -> stays in input (does NOT exit).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(inputNode.hasFocus, isTrue);

      // Place caret at 0 -> Left exits to leftNode!
      controller.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(leftNode.hasFocus, isTrue);

      // Re-focus input with caret at end (offset 2) -> Right exits to rightNode!
      inputNode.requestFocus();
      controller.selection = const TextSelection.collapsed(offset: 2);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(rightNode.hasFocus, isTrue);

      // Re-focus input -> Down exits immediately to bottomNode!
      inputNode.requestFocus();
      controller.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(bottomNode.hasFocus, isTrue);

      // Re-focus input -> Up exits immediately to topNode!
      inputNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(topNode.hasFocus, isTrue);
    });
  });

  group('EvBackHoldDetector & EvKeyHoldController & key intents', () {
    test('short back triggers onShortPress; held back triggers onLongPress once', () async {
      var shortCount = 0;
      var longCount = 0;
      final detector = EvBackHoldDetector(
        holdDuration: const Duration(milliseconds: 60),
        onShortPress: () => shortCount++,
        onLongPress: () => longCount++,
      );
      addTearDown(detector.dispose);

      const down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.browserBack,
        logicalKey: LogicalKeyboardKey.goBack,
        timeStamp: Duration.zero,
      );
      const up = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.browserBack,
        logicalKey: LogicalKeyboardKey.goBack,
        timeStamp: Duration(milliseconds: 20),
      );

      // Short press.
      expect(detector.handleKeyEvent(down), isTrue);
      expect(detector.handleKeyEvent(up), isTrue);
      expect(shortCount, 1);
      expect(longCount, 0);

      // Long press.
      expect(detector.handleKeyEvent(down), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(longCount, 1);
      expect(detector.handleKeyEvent(up), isTrue);
      expect(shortCount, 1);
    });

    test('EvKeyHoldController detects rapid directional repeat and resets', () async {
      var now = DateTime(2026, 12, 11, 12);
      final hold = EvKeyHoldController(
        rapidKeyThreshold: const Duration(milliseconds: 280),
        safetyReleaseDelay: const Duration(milliseconds: 80),
        clock: () => now,
      );
      addTearDown(hold.dispose);

      const down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration.zero,
      );
      const repeat = KeyRepeatEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration(milliseconds: 50),
      );
      const up = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration(milliseconds: 100),
      );

      hold.handleKeyEvent(down);
      expect(hold.isFastScrolling, isFalse);

      now = now.add(const Duration(milliseconds: 50));
      hold.handleKeyEvent(repeat);
      expect(hold.isFastScrolling, isTrue);

      hold.handleKeyEvent(up);
      expect(hold.isFastScrolling, isFalse);
    });

    testWidgets('gallery focus demo section opens fence, handles Esc, and has no colored emoji', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _harness(
          initialKeyboardMode: true,
          child: const EvComponentGalleryPage(
            focusDemoMode: EvGalleryFocusDemoMode.button,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Verify colored emoji characters were removed from gallery descriptions.
      expect(find.textContaining('⬇'), findsNothing);
      expect(find.textContaining('🔀'), findsNothing);

      // Open fence via Enter on the focused open-fence button.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('gallery_focus_fence')), findsOneWidget);

      // Close fence via Esc -> fence disappears.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('gallery_focus_fence')), findsNothing);
    });
  });

  group('A1 acceptance fixes: big-screen font floor & unmounted focus guard', () {
    testWidgets('home hero metadata row (EvQualityBadge, EvScoreBadge, EvButton) stays >= 28px at 1920w big and unchanged on desk', (
      tester,
    ) async {
      List<double> collectParagraphFontSizes(RenderObject root) {
        final sizes = <double>[];
        void visitSpan(InlineSpan span, double inherited) {
          final eff = span.style?.fontSize ?? inherited;
          if (span is TextSpan) {
            if (span.text != null && span.text!.trim().isNotEmpty) {
              sizes.add(eff);
            }
            for (final child in span.children ?? const <InlineSpan>[]) {
              visitSpan(child, eff);
            }
          }
        }
        void visit(RenderObject obj) {
          if (obj is RenderParagraph) {
            visitSpan(obj.text, obj.text.style?.fontSize ?? 14.0);
          }
          obj.visitChildren(visit);
        }
        visit(root);
        return sizes;
      }

      Widget buildHeroMetaRow() => Center(
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const EvScoreBadge(score: 8.6),
            const EvQualityBadge(label: '5.1'),
            const EvQualityBadge(label: '4K'),
            const EvQualityBadge(label: 'DV', kind: EvQualityBadgeKind.dolbyVision),
            const EvQualityBadge(label: 'REMUX', kind: EvQualityBadgeKind.source),
            EvButton.primary(label: '播放', onPressed: () {}),
          ],
        ),
      );

      // 1920x1080 big-screen: every rendered paragraph must be >= 28.0 px.
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _harness(sizeClass: EvSizeClass.big, child: buildHeroMetaRow()),
      );
      await tester.pump();

      final bigSizes = collectParagraphFontSizes(
        tester.renderObject(find.byType(Wrap)),
      );
      expect(bigSizes, isNotEmpty);
      for (final sz in bigSizes) {
        expect(sz, greaterThanOrEqualTo(28.0));
      }

      // 1440x900 desktop: EvQualityBadge('5.1') keeps original 12.0 px size.
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpWidget(
        _harness(sizeClass: EvSizeClass.desk, child: buildHeroMetaRow()),
      );
      await tester.pump();

      final badgeText = tester.widget<Text>(find.text('5.1'));
      expect(badgeText.style?.fontSize, closeTo(12.0, 0.01));
    });

    testWidgets('unmounted focus target is never restored and text-input checks stay safe', (
      tester,
    ) async {
      final triggerNode = FocusNode(debugLabel: 'unmounting_trigger');
      final fallbackNode = FocusNode(debugLabel: 'fallback_btn');
      addTearDown(() {
        triggerNode.dispose();
        fallbackNode.dispose();
      });

      var showTrigger = true;
      var fenceOpen = false;
      late StateSetter setHostState;

      await tester.pumpWidget(
        _harness(
          child: StatefulBuilder(
            builder: (_, setState) {
              setHostState = setState;
              return Stack(
                children: [
                  Row(
                    children: [
                      if (showTrigger)
                        EvChip(
                          label: '临时触发钮',
                          focusNode: triggerNode,
                          onPressed: () {},
                        ),
                      EvChip(
                        label: '常驻按钮',
                        focusNode: fallbackNode,
                        onPressed: () {},
                      ),
                    ],
                  ),
                  if (fenceOpen)
                    Center(
                      child: EvFocusFence(
                        onDismiss: () => setState(() => fenceOpen = false),
                        child: EvChip(label: '弹层项', onPressed: () {}),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );

      // Focus the temporary trigger, open the fence, then unmount the trigger
      // before closing the fence.
      triggerNode.requestFocus();
      await tester.pump();
      expect(triggerNode.hasFocus, isTrue);

      setHostState(() => fenceOpen = true);
      await tester.pump();
      await tester.pump();

      setHostState(() {
        showTrigger = false;
        fenceOpen = false;
      });
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(triggerNode.hasFocus, isFalse);
      expect(evIsTextInputFocused(), isFalse);
      expect(EvKeyMapper.isTextInputFocused(), isFalse);

      // Arrow key still recovers cleanly to the remaining mounted button.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(fallbackNode.hasFocus, isTrue);
    });
  });

  group('Windows keyboard focus hover suppression (R5 item 13)', () {
    testWidgets(
      'clears stale hover on arrow navigation, restores on mouse move, and keeps stationary click and Listener hover working',
      (tester) async {
        final nodeA = FocusNode(debugLabel: 'btnA');
        final nodeB = FocusNode(debugLabel: 'btnB');
        addTearDown(() {
          nodeA.dispose();
          nodeB.dispose();
        });

        var hoveredA = false;
        var focusedA = false;
        var focusedB = false;
        var tapsA = 0;
        var listenerHoverEvents = 0;

        await tester.pumpWidget(
          _harness(
            initialKeyboardMode: false,
            platform: TargetPlatform.windows,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerHover: (_) => listenerHoverEvents++,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvInteractive(
                      key: const Key('win_hover_a'),
                      focusNode: nodeA,
                      label: '键A',
                      onTap: () => tapsA++,
                      builder: (_, hovered, focused) {
                        hoveredA = hovered;
                        focusedA = focused;
                        return const SizedBox(width: 100, height: 60);
                      },
                    ),
                    const SizedBox(width: 24),
                    EvInteractive(
                      key: const Key('win_hover_b'),
                      focusNode: nodeB,
                      label: '键B',
                      onTap: () {},
                      builder: (_, _, focused) {
                        focusedB = focused;
                        return const SizedBox(width: 100, height: 60);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        nodeA.requestFocus();
        await tester.pump();

        final centerA = tester.getCenter(find.byKey(const Key('win_hover_a')));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: const Offset(4, 4));
        await mouse.moveTo(centerA);
        await tester.pump();

        // Resting mouse hovers A while pointer mode hides focus ring.
        expect(hoveredA, isTrue);
        expect(focusedA, isFalse);

        // ArrowRight moves focus to B -> A's stale hover extinguishes so only B highlights.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump();
        expect(nodeB.hasFocus, isTrue);
        expect(focusedB, isTrue);
        expect(hoveredA, isFalse);

        // Clicking at the stationary mouse position without moving still hits A on the first click.
        await mouse.down(centerA);
        await mouse.up();
        await tester.pump();
        expect(tapsA, 1);

        // ArrowRight again suppresses hover on A once more.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump();
        expect(hoveredA, isFalse);

        // Moving the mouse restores hover on A and keeps inner Listener hover callbacks alive.
        final hoverCountBefore = listenerHoverEvents;
        await mouse.moveTo(centerA + const Offset(4, 0));
        await tester.pump();
        await tester.pump();
        expect(listenerHoverEvents, greaterThan(hoverCountBefore));
        expect(hoveredA, isTrue);
      },
    );

    testWidgets('does not suppress hover on macOS', (tester) async {
      final nodeA = FocusNode(debugLabel: 'macA');
      final nodeB = FocusNode(debugLabel: 'macB');
      addTearDown(() {
        nodeA.dispose();
        nodeB.dispose();
      });

      var hoveredA = false;
      await tester.pumpWidget(
        _harness(
          initialKeyboardMode: false,
          platform: TargetPlatform.macOS,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvInteractive(
                  key: const Key('mac_hover_a'),
                  focusNode: nodeA,
                  label: '键A',
                  onTap: () {},
                  builder: (_, hovered, _) {
                    hoveredA = hovered;
                    return const SizedBox(width: 100, height: 60);
                  },
                ),
                const SizedBox(width: 24),
                EvInteractive(
                  key: const Key('mac_hover_b'),
                  focusNode: nodeB,
                  label: '键B',
                  onTap: () {},
                  builder: (_, _, _) => const SizedBox(width: 100, height: 60),
                ),
              ],
            ),
          ),
        ),
      );

      nodeA.requestFocus();
      await tester.pump();

      final centerA = tester.getCenter(find.byKey(const Key('mac_hover_a')));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(4, 4));
      await mouse.moveTo(centerA);
      await tester.pump();
      expect(hoveredA, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump();
      expect(nodeB.hasFocus, isTrue);
      expect(hoveredA, isTrue);
    });
  });
}
