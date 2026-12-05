import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

import 'tv_test_helpers.dart';

Widget _wrapTv(Widget child, {ThemeMode themeMode = ThemeMode.cinema, Size viewport = const Size(1920, 1080), double dpr = 1.0}) =>
    MediaQuery(
      data: MediaQueryData(size: viewport, devicePixelRatio: dpr),
      child: Directionality(textDirection: TextDirection.ltr, child: EvThemeScope(themeMode: themeMode, child: child)),
    );

void main() {
  test('EvTvScale computes proportional units, safe area, font floors, and physical pixels', () {
    final avd = EvTvScale.fromViewport(const Size(960, 540), devicePixelRatio: 4.0);
    expect(avd.factor, closeTo(0.5, 1e-6));
    expect(avd.safeHorizontal, closeTo(48.0, 1e-6));
    expect(avd.safeVertical, closeTo(27.0, 1e-6));
    expect(avd.type.aux, closeTo(14.0, 1e-6));
    expect(avd.type.body, closeTo(16.0, 1e-6));
    expect(avd.type.label, closeTo(18.0, 1e-6));
    expect(avd.type.title, closeTo(24.0, 1e-6));
    expect(avd.physicalWidthForDesign(320), 640);

    final x90l = EvTvScale.fromViewport(const Size(960, 540), devicePixelRatio: 2.0);
    expect(x90l.physicalWidthForDesign(320), 320);

    final hd = EvTvScale.fromViewport(const Size(1920, 1080), devicePixelRatio: 1.0);
    expect(hd.safeHorizontal, 96.0);
    expect(hd.safeVertical, 54.0);
    expect(hd.type.aux, 28.0);
    expect(hd.type.body, 32.0);
    expect(hd.type.label, 36.0);
    expect(hd.type.title, 48.0);
  });

  testWidgets('EvTvArtwork requests imageForWidth with physical pixel width and ResizeImage', (tester) async {
    final spy = SpyArtworkRef('art_1');
    await tester.pumpWidget(_wrapTv(
      Center(child: EvTvArtwork.ref(source: spy, width: 160, height: 90, designWidth: 320)),
      viewport: const Size(960, 540), dpr: 4.0,
    ));
    await tester.pump();
    expect(spy.requestedWidths, [640]);
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<ResizeImage>());
    expect((img.image as ResizeImage).width, 640);
  });

  test('EvTvGamepadMapper maps remote, keyboard, and gamepad keys consistently', () {
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.arrowUp), EvTvAction.up);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.arrowDown), EvTvAction.down);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.arrowLeft), EvTvAction.left);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.arrowRight), EvTvAction.right);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.select), EvTvAction.select);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.enter), EvTvAction.select);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonA), EvTvAction.select);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.goBack), EvTvAction.back);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.escape), EvTvAction.back);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonB), EvTvAction.back);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.mediaPlayPause), EvTvAction.playPause);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonX), EvTvAction.playPause);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonY), EvTvAction.menu);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonLeft1), EvTvAction.pagePrev);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonRight1), EvTvAction.pageNext);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.gameButtonSelect), EvTvAction.search);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.space, isEditingText: true), isNull);
    expect(EvTvGamepadMapper.resolve(LogicalKeyboardKey.backspace, isEditingText: true), isNull);
  });

  testWidgets('Focus visuals differentiate cinema white ring and paper black + terracotta offset', (tester) async {
    final scale = EvTvScale.fromViewport(const Size(1920, 1080));
    final cinema = EvTvFocusStyle.ringShadows(EvTheme.cinema, scale);
    expect(cinema.last.color, const Color(0xFFFFFFFF));
    expect(cinema.last.spreadRadius, 4.0);
    expect(cinema.first.blurRadius, lessThanOrEqualTo(12.0));
    expect(cinema.first.blurRadius, 12.0);

    final paper = EvTvFocusStyle.ringShadows(EvTheme.paper, scale);
    expect(paper.first.color, const Color(0xFFD97757));
    expect(paper.first.offset, const Offset(8.0, 8.0));
    expect(paper.last.color, const Color(0xFF141413));
    expect(paper.last.spreadRadius, 3.0);

    var selectCount = 0, playCount = 0;
    await tester.pumpWidget(_wrapTv(
      Column(children: [
        EvTvCard.thumb(
          key: const Key('test_card'), artwork: const ArtworkPlan(fallbackTitle: '测试片'),
          title: '测试片', autofocus: true, onSelect: () => selectCount++, onPlay: () => playCount++,
        ),
        EvTvButton.secondary(key: const Key('test_btn'), label: '字幕', onPressed: () {}),
      ]),
      themeMode: ThemeMode.paper,
    ));
    await tester.pumpAndSettle();

    final cardScale = tester.widget<AnimatedScale>(find.descendant(of: find.byKey(const Key('test_card')), matching: find.byType(AnimatedScale)));
    expect(cardScale.scale, closeTo(1.10, 1e-6));
    expect(EvTvFocusStyle.scaleFor(EvTvFocusKind.field), closeTo(1.0, 1e-6));
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonX);
    expect(selectCount, 1);
    expect(playCount, 1);
  });

  testWidgets('C2.2 holding arrowRight across a full rail skips intermediate fetches & stage swaps, committing once on release', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final refs = List.generate(12, (i) => SpyArtworkRef('item_$i'));
    final holdScroll = EvTvHoldScrollController(stageSettleDelay: const Duration(milliseconds: 300));
    final railCtrl = EvTvHorizontalRailController();
    HardwareKeyboard.instance.addHandler(holdScroll.handleKeyEvent);
    addTearDown(() {
      HardwareKeyboard.instance.removeHandler(holdScroll.handleKeyEvent);
      holdScroll.dispose();
      railCtrl.dispose();
    });

    final committed = <String>[];
    holdScroll.addListener(() {
      final item = holdScroll.settledStageItem as String?;
      if (item != null && (committed.isEmpty || committed.last != item)) committed.add(item);
    });

    await tester.pumpWidget(_wrapTv(EvTvHoldScrollScope(
      controller: holdScroll,
      child: Align(alignment: Alignment.bottomLeft, child: EvTvHorizontalRail(
        controller: railCtrl, itemCount: refs.length, itemExtent: 320, height: 300,
        onFocusedIndexChanged: (i) => holdScroll.reportStageCandidate('item_$i', immediate: committed.isEmpty),
        itemBuilder: (_, i, node, _) => EvTvCard.thumb(
          key: Key('rail_card_$i'), focusNode: node, autofocus: i == 0,
          artwork: ArtworkPlan(layers: [ArtworkLayer(source: refs[i], fit: ArtworkFit.cover)]),
          title: '影片 $i',
        ),
      )),
    )));
    await tester.pumpAndSettle();

    expect(railCtrl.focusedIndex, 0);
    expect(committed, ['item_0']);
    expect(refs[8].fetchCount, 0);
    expect(refs[11].fetchCount, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 40));
    for (var step = 0; step < 10; step++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 45));
    }
    expect(holdScroll.isFastScrolling, isTrue);
    expect(railCtrl.focusedIndex, 11);
    expect(committed, ['item_0']);
    expect(refs[8].fetchCount, 0);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 50));
    expect(holdScroll.isFastScrolling, isFalse);

    await tester.pump(const Duration(milliseconds: 350));
    expect(committed, ['item_0', 'item_11']);
    expect(refs[11].fetchCount, greaterThan(0));
  });

  testWidgets('EvTvVerticalRows switches rows with up/down and fires onExitTop from row 0', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final rowsCtrl = EvTvVerticalRowsController();
    addTearDown(rowsCtrl.dispose);
    var exitedTop = 0;

    await tester.pumpWidget(_wrapTv(EvTvVerticalRows(
      controller: rowsCtrl, rowCount: 3, onExitTop: () => exitedTop++,
      rowBuilder: (_, r, _, _) => EvTvHorizontalRail(
        itemCount: 3, itemExtent: 320, height: 260,
        itemBuilder: (_, c, node, _) => EvTvCard.thumb(
          key: Key('r${r}_c$c'), focusNode: node, autofocus: r == 0 && c == 0,
          artwork: const ArtworkPlan(), title: 'R$r C$c',
        ),
      ),
    )));
    await tester.pumpAndSettle();

    expect(rowsCtrl.activeRow, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(exitedTop, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(rowsCtrl.activeRow, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(rowsCtrl.activeRow, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(rowsCtrl.activeRow, 1);
  });

  testWidgets('W2.5 TV rendering rules: no BackdropFilter/ImageFiltered/LayoutBuilder/steady-state Opacity in kit widgets', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final spy = SpyArtworkRef('w25_blur');
    await tester.pumpWidget(_wrapTv(
      Column(mainAxisSize: MainAxisSize.min, children: [
        EvTvGlass(child: const Text('影院玻璃')),
        EvTvGlass(solid: true, child: const Text('实底玻璃')),
        EvTvCard.poster(
          artwork: ArtworkPlan(layers: [ArtworkLayer(source: spy, fit: ArtworkFit.cover, blurred: true)]),
          title: '测试片', showLabelsOnlyWhenFocused: true, autofocus: true,
        ),
        EvTvButton.icon(icon: EvIcons.more, focusCaption: '更多', onPressed: () {}),
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(AnimatedOpacity), findsNothing);
    expect(find.byType(LayoutBuilder), findsNothing);
    // Blurred artwork uses tiny physical width (<= 64) instead of ImageFiltered.
    expect(spy.requestedWidths, everyElement(lessThanOrEqualTo(64)));
  });

  test('C1.2.1 EvTvScale.type and display(du) match 1920 and 3840 viewports', () {
    final hd = EvTvScale.fromViewport(const Size(1920, 1080));
    expect(EvTvScale.minFontDu, 28.0);
    expect(hd.type.aux, closeTo(28.0, 1e-6));
    expect(hd.type.body, closeTo(32.0, 1e-6));
    expect(hd.type.label, closeTo(36.0, 1e-6));
    expect(hd.type.title, closeTo(48.0, 1e-6));
    expect(hd.display(30), closeTo(48.0, 1e-6));
    expect(hd.display(64), closeTo(64.0, 1e-6));

    final uhd = EvTvScale.fromViewport(const Size(3840, 2160));
    expect(uhd.type.aux, closeTo(56.0, 1e-6));
    expect(uhd.type.body, closeTo(64.0, 1e-6));
    expect(uhd.type.label, closeTo(72.0, 1e-6));
    expect(uhd.type.title, closeTo(96.0, 1e-6));
    expect(uhd.display(30), closeTo(96.0, 1e-6));
  });

  testWidgets('C1.2.2 EvTvTokens & focus stay dark ink in Paper onImage and light in Cinema onImage', (tester) async {
    configureTvTestViewport(tester);

    for (final isPaper in [true, false]) {
      final mode = isPaper ? ThemeMode.paper : ThemeMode.cinema;
      final onImageTheme = (isPaper ? EvTheme.paper : EvTheme.cinema).toOnImage();
      final expectedBg = isPaper ? const Color(0xFF141413) : const Color(0xFFF5F5F7);
      final expectedFg = isPaper ? const Color(0xFFFAF9F5) : const Color(0xFF0B0B0D);
      final expectedRing = isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF);

      await tester.pumpWidget(_wrapTv(
        EvOnImage(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvTvButton.secondary(
                key: const Key('on_image_btn'),
                label: '播放',
                autofocus: true,
                onPressed: () {},
              ),
              const EvTvCard.thumb(
                key: Key('on_image_card'),
                artwork: ArtworkPlan(fallbackTitle: '测试片'),
                title: '测试片',
              ),
            ],
          ),
        ),
        themeMode: mode,
      ));
      await tester.pumpAndSettle();

      final btnContainer = tester.widget<AnimatedContainer>(
        find.descendant(of: find.byKey(const Key('on_image_btn')), matching: find.byType(AnimatedContainer)),
      );
      final btnDec = btnContainer.decoration! as BoxDecoration;
      expect(btnDec.color, expectedBg);
      final btnText = tester.widget<Text>(
        find.descendant(of: find.byKey(const Key('on_image_btn')), matching: find.text('播放')),
      );
      expect(btnText.style?.color, expectedFg);

      // Focus the card and verify its focus ring stays dark ink on Paper onImage.
      await tester.pumpWidget(_wrapTv(
        const EvOnImage(
          child: EvTvCard.thumb(
            key: Key('on_image_card'),
            artwork: ArtworkPlan(fallbackTitle: '测试片'),
            title: '测试片',
            autofocus: true,
          ),
        ),
        themeMode: mode,
      ));
      await tester.pumpAndSettle();

      final cardContainer = tester.widget<Container>(
        find.descendant(of: find.byKey(const Key('on_image_card')), matching: find.byType(Container)).first,
      );
      final cardDec = cardContainer.decoration! as BoxDecoration;
      expect(cardDec.boxShadow, isNotNull);
      expect(cardDec.boxShadow!.last.color, expectedRing);

      // Pause title tokens
      final scale = EvTvScale.fromViewport(const Size(1920, 1080));
      final tokens = EvTvTokens.fromTheme(onImageTheme);
      expect(tokens.useLogoOnPauseCard, !isPaper);
      final pt = tokens.pauseTitle(scale);
      expect(pt.color, isPaper ? const Color(0xFF141413) : const Color(0xFFFFFFFF));
      if (isPaper) {
        expect(pt.fontFamily, EvTheme.paper.serifFamily);
        expect(pt.fontWeight, FontWeight.w500);
      } else {
        expect(pt.fontFamily, EvTheme.cinema.displayFamily);
      }
    }
  });

  testWidgets('C1.2.3 expectTvMinFont fails on 27du text and passes when all visible text >= 28du', (tester) async {
    configureTvTestViewport(tester);

    // 1. Contains 27du text -> fails and names the offending text.
    await tester.pumpWidget(_wrapTv(
      const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('正常大字', key: Key('ok_text'), style: TextStyle(fontSize: 28)),
          Text('过小文字', key: Key('small_text'), style: TextStyle(fontSize: 27)),
        ],
      ),
    ));
    await tester.pump();
    expect(
      () => expectTvMinFont(tester),
      throwsA(
        isA<TestFailure>()
            .having((e) => e.message, 'message', allOf(contains('过小文字'), contains('27.0du'), contains('small_text'))),
      ),
    );

    // 2. All visible text >= 28du (while Offstage, opacity 0, and warmup subtree with small text are skipped) -> passes.
    await tester.pumpWidget(_wrapTv(
      const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('最小辅助字', style: TextStyle(fontSize: 28)),
          Text.rich(TextSpan(style: TextStyle(fontSize: 32), children: [
            TextSpan(text: '正文'),
            TextSpan(text: '标签', style: TextStyle(fontSize: 36)),
          ])),
          Offstage(offstage: true, child: Text('离屏小字', style: TextStyle(fontSize: 12))),
          Opacity(opacity: 0.0, child: Text('透明小字', style: TextStyle(fontSize: 12))),
          KeyedSubtree(key: Key('ev_tv_shader_warmup'), child: Text('预热小字', style: TextStyle(fontSize: 18))),
        ],
      ),
    ));
    await tester.pump();
    expectTvMinFont(tester);
  });

  testWidgets('C8.1.2 expectTvMinFont catches Transform.scale shrinking text below 28du', (tester) async {
    configureTvTestViewport(tester);

    await tester.pumpWidget(_wrapTv(
      Center(
        child: Transform.scale(
          scale: 0.8,
          child: const Text('缩小字', key: Key('shrunk_text'), style: TextStyle(fontSize: 32)),
        ),
      ),
    ));
    await tester.pump();
    expect(
      () => expectTvMinFont(tester),
      throwsA(
        isA<TestFailure>().having(
          (e) => e.message,
          'message',
          allOf(contains('缩小字'), contains('25.6du'), contains('shrunk_text')),
        ),
      ),
    );
  });
}
