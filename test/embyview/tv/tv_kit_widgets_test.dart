import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/tv/kit/kit.dart';

import 'tv_test_helpers.dart';

void main() {
  group('W1.3 tv4 shared kit widgets', () {
    testWidgets(
      'C1.3.1 EvTvSegmented & EvTvEdgeStopGroup stop at horizontal edges and fire onExitUp/onExitDown',
      (tester) async {
        configureTvTestViewport(tester);
        final leakedKeys = <LogicalKeyboardKey>[];
        var segUp = 0;
        var segDown = 0;
        var selected = 'a';

        await tester.pumpWidget(
          wrapTvPlayerTest(
            themeMode: ThemeMode.cinema,
            Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) leakedKeys.add(event.logicalKey);
                return KeyEventResult.ignored;
              },
              child: Center(
                child: StatefulBuilder(
                  builder: (ctx, setState) => EvTvSegmented<String>(
                    autofocus: true,
                    value: selected,
                    options: const [
                      EvTvSegmentOption(
                        key: Key('seg_a'),
                        value: 'a',
                        label: '双语',
                      ),
                      EvTvSegmentOption(
                        key: Key('seg_b'),
                        value: 'b',
                        label: '仅外语',
                      ),
                      EvTvSegmentOption(
                        key: Key('seg_c'),
                        value: 'c',
                        label: '盲听',
                      ),
                    ],
                    onChanged: (v) => setState(() => selected = v),
                    onExitUp: () => segUp++,
                    onExitDown: () => segDown++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // First item: ArrowLeft must be swallowed, never reaching outer Focus.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(leakedKeys, isEmpty);

        // Move right to middle, then last item, then press right again at edge.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(selected, 'c');

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(leakedKeys, isEmpty);

        // Up / Down fire callbacks and are handled.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(segUp, 1);
        expect(segDown, 1);
        expect(leakedKeys, isEmpty);

        // Now verify EvTvEdgeStopGroup directly.
        var grpUp = 0;
        var grpDown = 0;
        final nodes = List.generate(3, (i) => FocusNode(debugLabel: 'g_$i'));
        addTearDown(() {
          for (final n in nodes) {
            n.dispose();
          }
        });

        await tester.pumpWidget(
          wrapTvPlayerTest(
            themeMode: ThemeMode.paper,
            Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) leakedKeys.add(event.logicalKey);
                return KeyEventResult.ignored;
              },
              child: Center(
                child: EvTvEdgeStopGroup(
                  itemCount: 3,
                  focusNodes: nodes,
                  autofocus: true,
                  onExitUp: () => grpUp++,
                  onExitDown: () => grpDown++,
                  itemBuilder: (_, i, node) => EvTvPill(
                    key: Key('grp_$i'),
                    label: '项 $i',
                    focusNode: node,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(nodes[0].hasFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(nodes[0].hasFocus, isTrue);
        expect(leakedKeys, isEmpty);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(nodes[1].hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(nodes[2].hasFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(nodes[2].hasFocus, isTrue);
        expect(leakedKeys, isEmpty);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(grpUp, 1);
        expect(grpDown, 1);
        expect(leakedKeys, isEmpty);
      },
    );

    testWidgets(
      'C1.3.2 EvTvFadeEdgeList shows edge-only fade masks and scrolls focused item into view',
      (tester) async {
        configureTvTestViewport(tester);
        final scrollCtrl = ScrollController();
        final listCtrl = EvTvFadeEdgeListController();
        final listKey = GlobalKey<EvTvFadeEdgeListState>();
        addTearDown(scrollCtrl.dispose);

        await tester.pumpWidget(
          wrapTvPlayerTest(
            themeMode: ThemeMode.cinema,
            Center(
              child: SizedBox(
                width: 800,
                child: EvTvFadeEdgeList(
                  key: listKey,
                  height: 90,
                  itemCount: 12,
                  itemExtent: 280,
                  spacingDu: 16,
                  scrollController: scrollCtrl,
                  controller: listCtrl,
                  itemBuilder: (_, i, node) => EvTvPill(
                    key: Key('fade_item_$i'),
                    label: '第 ${i + 1} 集',
                    focusNode: node,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // At leftmost: only right fade.
        expect(listKey.currentState!.showLeftFade, isFalse);
        expect(listKey.currentState!.showRightFade, isTrue);
        expect(find.byKey(const Key('ev_tv_fade_edge_mask')), findsOneWidget);

        // Scroll to middle: both left and right fade.
        scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent / 2);
        await tester.pump();
        expect(listKey.currentState!.showLeftFade, isTrue);
        expect(listKey.currentState!.showRightFade, isTrue);
        expect(find.byKey(const Key('ev_tv_fade_edge_mask')), findsOneWidget);

        // Scroll to rightmost: only left fade.
        scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
        await tester.pump();
        expect(listKey.currentState!.showLeftFade, isTrue);
        expect(listKey.currentState!.showRightFade, isFalse);
        expect(find.byKey(const Key('ev_tv_fade_edge_mask')), findsOneWidget);

        // Reset to start, then move focus to item 9 and verify it is fully inside viewport.
        scrollCtrl.jumpTo(0);
        await tester.pump();
        listCtrl.focusIndex(9);
        await tester.pumpAndSettle();

        final listRect = tester.getRect(find.byKey(listKey));
        final itemRect = tester.getRect(find.byKey(const Key('fade_item_9')));
        expect(itemRect.left, greaterThanOrEqualTo(listRect.left - 0.5));
        expect(itemRect.right, lessThanOrEqualTo(listRect.right + 0.5));
      },
    );

    testWidgets(
      'C1.3.3 EvTvStateBlock.error autofocuses ev_tv_state_retry and OK invokes onRetry once',
      (tester) async {
        configureTvTestViewport(tester);
        var retries = 0;

        await tester.pumpWidget(
          wrapTvPlayerTest(
            themeMode: ThemeMode.cinema,
            EvTvStateBlock.error(
              failure: const EmbyViewFailure.rateLimited115(),
              onRetry: () => retries++,
            ),
          ),
        );
        await tester.pump();

        final retryFinder = find.byKey(const Key('ev_tv_state_retry'));
        expect(retryFinder, findsOneWidget);
        final primaryFocus = FocusManager.instance.primaryFocus;
        expect(primaryFocus, isNotNull);
        expect(
          find.descendant(
            of: retryFinder,
            matching: find.byWidgetPredicate(
              (w) => w is Focus && identical(w.focusNode, primaryFocus),
            ),
          ),
          findsOneWidget,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(retries, 1);
      },
    );

    testWidgets(
      'C1.3.4 EvTvVoiceFirstField focuses voice on first frame, paper clear icon is #3D3D3A, external voiceFocus works',
      (tester) async {
        configureTvTestViewport(tester);
        final textCtrl = TextEditingController(text: '星际穿越');
        final voiceFocus = FocusNode(debugLabel: 'external_voice');
        final otherFocus = FocusNode(debugLabel: 'other_btn');
        var cleared = 0;
        addTearDown(() {
          textCtrl.dispose();
          voiceFocus.dispose();
          otherFocus.dispose();
        });

        await tester.pumpWidget(
          wrapTvPlayerTest(
            themeMode: ThemeMode.paper,
            Center(
              child: SizedBox(
                width: 720,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvTvVoiceFirstField(
                      controller: textCtrl,
                      voiceFocus: voiceFocus,
                      hintText: '语音搜索字幕',
                      onCleared: () => cleared++,
                    ),
                    const SizedBox(height: 24),
                    EvTvPill(
                      label: '其他按钮',
                      focusNode: otherFocus,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // First frame focus is on voice field.
        expect(voiceFocus.hasFocus, isTrue);

        // Paper clear button icon color is #3D3D3A (EvTvTokens.paper.inkMuted).
        final clearIcon = tester.widget<EvIcon>(
          find.byKey(const Key('ev_tv_voice_first_clear_icon')),
        );
        expect(clearIcon.color, const Color(0xFF3D3D3A));

        // Move focus elsewhere, then verify external voiceFocus.requestFocus() works.
        otherFocus.requestFocus();
        await tester.pump();
        expect(otherFocus.hasFocus, isTrue);
        expect(voiceFocus.hasFocus, isFalse);

        voiceFocus.requestFocus();
        await tester.pump();
        expect(voiceFocus.hasFocus, isTrue);

        // Tap clear button -> clears text and returns focus to voice.
        await tester.tap(find.byKey(const Key('ev_tv_voice_first_clear')));
        await tester.pump();
        expect(textCtrl.text, isEmpty);
        expect(cleared, 1);
        expect(voiceFocus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'C1.3.5 dual-theme focus/selected colors come from EvTvTokens and zero BackdropFilter in kit sources',
      (tester) async {
        configureTvTestViewport(tester);

        for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
          final tokens = mode == ThemeMode.paper
              ? EvTvTokens.paper
              : EvTvTokens.cinema;
          final pillFocus = FocusNode(debugLabel: 'pill_${mode.name}');
          final rowFocus = FocusNode(debugLabel: 'row_${mode.name}');
          addTearDown(() {
            pillFocus.dispose();
            rowFocus.dispose();
          });

          await tester.pumpWidget(
            wrapTvPlayerTest(
              themeMode: mode,
              Center(
                key: ValueKey<ThemeMode>(mode),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EvTvPill(
                      key: const Key('pill_focused'),
                      label: '焦点胶囊',
                      focusNode: pillFocus,
                      autofocus: true,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 12),
                    EvTvPill(
                      key: const Key('pill_selected'),
                      label: '选中胶囊',
                      selected: true,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 520,
                      child: EvTvRowTile(
                        key: const Key('row_selected_unfocused'),
                        title: '简体中文',
                        subtitle: 'SRT · 外挂',
                        valueText: '主字幕',
                        selected: true,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 520,
                      child: EvTvRowTile(
                        key: const Key('row_unselected_focused'),
                        title: 'English',
                        focusNode: rowFocus,
                        selected: false,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(height: 12),
                    const EvTvSolidPanel(
                      key: Key('solid_right'),
                      side: EvTvPanelSide.right,
                      padding: EdgeInsets.all(16),
                      child: Text('实底面板'),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Focused pill uses tokens.focusBg & tokens.focusFg.
          final focusedPillContainer = tester.widget<AnimatedContainer>(
            find.descendant(
              of: find.byKey(const Key('pill_focused')),
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(
            (focusedPillContainer.decoration as BoxDecoration).color,
            tokens.focusBg,
          );
          final focusedPillText = tester.widget<Text>(find.text('焦点胶囊'));
          expect(focusedPillText.style?.color, tokens.focusFg);

          // Selected (unfocused) pill uses tokens.activeBg & tokens.activeFg.
          final selectedPillContainer = tester.widget<AnimatedContainer>(
            find.descendant(
              of: find.byKey(const Key('pill_selected')),
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(
            (selectedPillContainer.decoration as BoxDecoration).color,
            tokens.activeBg,
          );
          final selectedPillText = tester.widget<Text>(find.text('选中胶囊'));
          expect(selectedPillText.style?.color, tokens.activeFg);

          // Selected row shows check mark independent of focus and uses tokens.activeBg.
          expect(
            find.descendant(
              of: find.byKey(const Key('row_selected_unfocused')),
              matching: find.byKey(const Key('ev_tv_row_tile_check')),
            ),
            findsOneWidget,
          );
          final selectedRowContainer = tester.widget<AnimatedContainer>(
            find.descendant(
              of: find.byKey(const Key('row_selected_unfocused')),
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(
            (selectedRowContainer.decoration as BoxDecoration).color,
            tokens.activeBg,
          );

          // Focus unselected row: focusBg/focusFg, no check mark.
          rowFocus.requestFocus();
          await tester.pumpAndSettle();
          final focusedRowContainer = tester.widget<AnimatedContainer>(
            find.descendant(
              of: find.byKey(const Key('row_unselected_focused')),
              matching: find.byType(AnimatedContainer),
            ),
          );
          expect(
            (focusedRowContainer.decoration as BoxDecoration).color,
            tokens.focusBg,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('row_unselected_focused')),
              matching: find.byKey(const Key('ev_tv_row_tile_check')),
            ),
            findsNothing,
          );

          // Solid panel uses tokens.solid and no BackdropFilter.
          final solidContainer = tester.widget<Container>(
            find.descendant(
              of: find.byKey(const Key('solid_right')),
              matching: find.byType(Container),
            ),
          );
          expect((solidContainer.decoration as BoxDecoration).color, tokens.solid);
          expect(find.byType(BackdropFilter), findsNothing);
        }

        // Source-level check: zero BackdropFilter across all 8 new kit files.
        const newFiles = [
          'lib/embyview/ui/tv/kit/ev_tv_pill.dart',
          'lib/embyview/ui/tv/kit/ev_tv_segmented.dart',
          'lib/embyview/ui/tv/kit/ev_tv_row_tile.dart',
          'lib/embyview/ui/tv/kit/ev_tv_solid_panel.dart',
          'lib/embyview/ui/tv/kit/ev_tv_fade_edge_list.dart',
          'lib/embyview/ui/tv/kit/ev_tv_edge_stop_group.dart',
          'lib/embyview/ui/tv/kit/ev_tv_voice_first_field.dart',
          'lib/embyview/ui/tv/kit/ev_tv_state_block.dart',
        ];
        for (final path in newFiles) {
          final source = File(path).readAsStringSync();
          expect(
            source.contains('BackdropFilter'),
            isFalse,
            reason: '$path must not use BackdropFilter',
          );
        }
      },
    );

    testWidgets(
      'C1.3.6 every widget passes expectTvMinFont in both themes and EvTvPill 0.75× does not overflow',
      (tester) async {
        configureTvTestViewport(tester);

        final voiceCtrl = TextEditingController(text: '测试');
        addTearDown(voiceCtrl.dispose);

        for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
          await tester.pumpWidget(
            wrapTvPlayerTest(
              themeMode: mode,
              SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EvTvPill(
                      key: const Key('speed_075'),
                      label: '0.75×',
                      selected: true,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 12),
                    EvTvSegmented<int>(
                      value: 0,
                      options: const [
                        EvTvSegmentOption(value: 0, label: '字幕'),
                        EvTvSegmentOption(value: 1, label: '播放'),
                      ],
                      onChanged: (_) {},
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 600,
                      child: EvTvRowTile(
                        icon: EvIcons.cc,
                        title: '简体中文（外挂）',
                        subtitle: 'NAS 同目录 · ASS',
                        valueText: '主字幕',
                        selected: true,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(height: 12),
                    const EvTvSolidPanel(
                      side: EvTvPanelSide.bottom,
                      padding: EdgeInsets.all(16),
                      child: Text('实底面板正文'),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 600,
                      child: EvTvFadeEdgeList(
                        height: 80,
                        itemCount: 6,
                        itemExtent: 280,
                        itemBuilder: (_, i, node) => EvTvPill(
                          label: '第 ${i + 1} 集',
                          focusNode: node,
                          onPressed: () {},
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    EvTvEdgeStopGroup(
                      itemCount: 2,
                      itemBuilder: (_, i, node) => EvTvPill(
                        label: i == 0 ? '单句复读' : '句末暂停',
                        focusNode: node,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 640,
                      child: EvTvVoiceFirstField(
                        autofocus: false,
                        controller: voiceCtrl,
                        label: '语音搜索',
                        hintText: '说出片名或台词',
                      ),
                    ),
                    const SizedBox(height: 12),
                    const EvTvStateBlock.loading(),
                    const SizedBox(height: 12),
                    EvTvStateBlock.empty(
                      title: '暂无内容',
                      description: '调整筛选条件后再试试',
                      autofocusPrimary: false,
                      action: EvTvStateAction(label: '重置筛选', onPressed: () {}),
                    ),
                    const SizedBox(height: 12),
                    EvTvStateBlock.error(
                      failure: const EmbyViewFailure.rateLimited115(),
                      autofocusPrimary: false,
                      onRetry: () {},
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expectTvMinFont(tester);
        }
      },
    );
  });
}
