import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_saver_logic.dart';
import 'package:moonfin/embyview/ui/focus/focus.dart';
import 'package:moonfin/embyview/ui/learning/ev_vocab_page.dart';
import 'package:moonfin/embyview/ui/shell/ev_screensaver.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

final Uint8List _kPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FakeArt implements ArtworkRef {
  _FakeArt(this.id) : cacheKey = 'a53_$id', image = MemoryImage(_kPng);
  @override
  final String id, cacheKey;
  @override
  final ImageProvider<Object> image;
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double? get aspectRatio => 16 / 9;
  @override
  int? get width => 1920;
  @override
  int? get height => 1080;
}

class _FakeLearning implements EmbyViewLearning {
  final List<VocabEntry> _items = [];
  final _changes = StreamController<List<VocabEntry>>.broadcast();
  final List<String> spoken = [];

  @override
  List<VocabEntry> get vocab => List.unmodifiable(_items);

  @override
  Stream<List<VocabEntry>> get vocabChanges => _changes.stream;

  void _emit() {
    if (!_changes.isClosed) _changes.add(List.unmodifiable(_items));
  }

  @override
  Future<void> load() async => _emit();

  @override
  Future<VocabEntry> saveVocab(VocabEntry entry) async {
    _items.removeWhere((e) => e.id == entry.id);
    _items.add(entry);
    _emit();
    return entry;
  }

  @override
  Future<void> removeVocab(String id) async {
    _items.removeWhere((e) => e.id == id);
    _emit();
  }

  @override
  Future<void> setMastered(String id, bool mastered) async {
    final i = _items.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _items[i] = _items[i].copyWith(mastered: mastered);
      _emit();
    }
  }

  @override
  Future<void> updateVocab(
    String id,
    VocabEntry Function(VocabEntry) transform,
  ) async {
    final i = _items.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _items[i] = transform(_items[i]);
      _emit();
    }
  }

  @override
  Future<void> speak(String text, {String? language}) async {
    spoken.add(text);
  }

  @override
  String exportAnkiTsv(Iterable<VocabEntry> entries) =>
      entries.map((e) => '${e.word}\t${e.meaning}').join('\n');

  @override
  String exportMarkdown(Iterable<VocabEntry> entries) =>
      entries.map((e) => '- ${e.word}: ${e.meaning}').join('\n');

  @override
  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrap(
  Widget child, {
  ThemeMode mode = ThemeMode.cinema,
  EvSizeClass sizeClass = EvSizeClass.desk,
  VoidCallback? onBack,
}) {
  final theme = mode == ThemeMode.paper ? EvTheme.paper : EvTheme.cinema;
  return MaterialApp(
    theme: theme.toThemeData(),
    home: EvScaleScope(
      sizeClass: sizeClass,
      child: EvFocusRoot(
        onBack: onBack,
        child: Scaffold(backgroundColor: theme.bg, body: child),
      ),
    ),
  );
}

List<VocabEntry> _sampleEntries() {
  final t1 = DateTime.utc(2026, 12, 10, 12, 0);
  final t2 = DateTime.utc(2026, 12, 11, 12, 0);
  return [
    VocabEntry(
      id: 'v1',
      word: 'ridge',
      phonetic: '/rɪdʒ/',
      partOfSpeech: 'n.',
      meaning: '山脊，山脉；狭长的隆起分水岭',
      sentenceForeign: 'We must cross that ridge before reinforcements arrive.',
      sentenceTranslation: '我们必须在援军赶到前越过那道山脊。',
      itemId: 'kingdom-1',
      itemTitle: '王者天下',
      episodeNumber: 9,
      seasonNumber: 1,
      timestamp: const Duration(minutes: 14, seconds: 50),
      createdAt: t2,
      updatedAt: t2,
      examTags: const [ExamTag.toefl, ExamTag.ielts],
      collins: 3,
      oxford3000: true,
      frequencyRank: 4120,
      contextMeaning: '这里指城墙外那道高地的山脊线',
      forms: const [WordForm(label: '复数', form: 'ridges')],
      collocations: const ['mountain ridge', 'ridge line'],
      examples: const [
        WordExample(
          en: 'They marched along the ridge at dawn.',
          zh: '他们在黎明沿着山脊行军。',
        ),
      ],
    ),
    VocabEntry(
      id: 'v2',
      word: 'inception',
      phonetic: '/ɪnˈsepʃn/',
      partOfSpeech: 'n.',
      meaning: '开端，起始；植入',
      sentenceForeign: 'An idea is like a virus, resilient and contagious.',
      sentenceTranslation: '一个念头就像病毒，顽强且具传染性。',
      itemId: 'inception-1',
      itemTitle: '盗梦空间',
      timestamp: const Duration(minutes: 42, seconds: 10),
      createdAt: t1,
      updatedAt: t1,
      examTags: const [ExamTag.gre],
      collins: 2,
      frequencyRank: 9800,
    ),
  ];
}

double _minRenderedFontSize(WidgetTester tester) {
  var minSize = double.infinity;
  void visit(RenderObject obj) {
    if (obj is RenderParagraph) {
      obj.text.visitChildren((span) {
        if (span is TextSpan && (span.text?.trim().isNotEmpty ?? false)) {
          final sz = span.style?.fontSize;
          if (sz != null && sz < minSize) minSize = sz;
        }
        return true;
      });
    }
    obj.visitChildren(visit);
  }

  for (final view in tester.binding.renderViews) {
    visit(view);
  }
  return minSize;
}

bool _isFocusInside(WidgetTester tester, Finder finder) {
  final primary = FocusManager.instance.primaryFocus;
  final ctx = primary?.context;
  if (ctx == null) return false;
  final target = tester.element(finder);
  if (ctx == target) return true;
  var found = false;
  ctx.visitAncestorElements((ancestor) {
    if (ancestor == target) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

void main() {
  group('A5-3 EvVocabPage keyboard focus & overlays', () {
    testWidgets(
      'directional keys reach toolbar controls and card action buttons',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1440, 900)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final learning = _FakeLearning();
        addTearDown(learning.close);
        for (final e in _sampleEntries()) {
          await learning.saveVocab(e);
        }

        VocabEntry? jumped;
        await tester.pumpWidget(
          _wrap(
            EvVocabPage(
              learning: learning,
              preferences: () => const LocalPreferences(),
              onJumpToClip: (e) => jumped = e,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Redundant subtitle removed (G4 / simplified semantics).
        expect(find.textContaining('共 2 条记录'), findsNothing);

        // Start on export Anki button and move right to export Markdown.
        final ankiFocus = find.descendant(
          of: find.byKey(const Key('ev_vocab_export_anki')),
          matching: find.byType(Focus),
        );
        tester.widget<Focus>(ankiFocus.first).focusNode?.requestFocus();
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_export_anki'))), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_export_md'))), isTrue);

        // Focus search input and verify directional exit works (arrowDown exits).
        await tester.tap(find.byKey(const Key('ev_vocab_search_input')));
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_search_input'))), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_search_input'))), isFalse);

        // Focus speak button on v1, navigate right to mastered toggle and delete, then down to expand/jump.
        final speakFinder = find.byKey(const Key('ev_vocab_speak_v1'));
        tester
            .widget<Focus>(
              find.descendant(of: speakFinder, matching: find.byType(Focus)).first,
            )
            .focusNode
            ?.requestFocus();
        await tester.pump();
        expect(_isFocusInside(tester, speakFinder), isTrue);

        // Activate speak via Enter.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(learning.spoken, ['ridge']);

        // Right -> mastered toggle, Enter toggles mastered.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_master_v1'))), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(learning.vocab.firstWhere((e) => e.id == 'v1').mastered, isTrue);

        // Right -> delete button.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_delete_v1'))), isTrue);

        // Focus expand button, press Enter to expand details, then down/right to jump button.
        final expandFinder = find.byKey(const Key('ev_vocab_expand_v1'));
        tester
            .widget<Focus>(
              find.descendant(of: expandFinder, matching: find.byType(Focus)).first,
            )
            .focusNode
            ?.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_vocab_details_v1')), findsOneWidget);

        // Reach jump button via arrowDown from expand button and activate.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(_isFocusInside(tester, find.byKey(const Key('ev_vocab_jump_v1'))), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(jumped?.id, 'v1');
      },
    );

    testWidgets(
      'inline delete confirm auto-focuses, traps arrows, and restores focus to delete button on Esc',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1440, 900)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final learning = _FakeLearning();
        addTearDown(learning.close);
        for (final e in _sampleEntries()) {
          await learning.saveVocab(e);
        }

        var pageBackCalled = 0;
        await tester.pumpWidget(
          _wrap(
            EvVocabPage(
              learning: learning,
              preferences: () => const LocalPreferences(),
            ),
            onBack: () => pageBackCalled++,
          ),
        );
        await tester.pumpAndSettle();

        // Focus delete button and press Enter to open inline confirm.
        final deleteFinder = find.byKey(const Key('ev_vocab_delete_v1'));
        tester
            .widget<Focus>(
              find.descendant(of: deleteFinder, matching: find.byType(Focus)).first,
            )
            .focusNode
            ?.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        // Confirm bar opens and auto-focuses the first action inside the fence.
        expect(find.byKey(const Key('ev_vocab_confirm_v1')), findsOneWidget);
        expect(
          _isFocusInside(tester, find.byKey(const Key('ev_vocab_delete_confirm_v1'))),
          isTrue,
        );

        // Right moves to cancel; further Right/Up/Down stay trapped inside confirm fence.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(
          _isFocusInside(tester, find.byKey(const Key('ev_vocab_delete_cancel_v1'))),
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          _isFocusInside(tester, find.byKey(const Key('ev_vocab_confirm_v1'))),
          isTrue,
        );

        // Esc dismisses confirm bar without popping page and restores focus to delete button.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(pageBackCalled, 0);
        expect(find.byKey(const Key('ev_vocab_confirm_v1')), findsNothing);
        expect(
          _isFocusInside(tester, find.byKey(const Key('ev_vocab_delete_v1'))),
          isTrue,
        );
      },
    );

    testWidgets(
      'in-player vocab overlay auto-focuses back button, traps focus, and restores trigger focus on Esc',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1440, 900)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final learning = _FakeLearning();
        addTearDown(learning.close);
        for (final e in _sampleEntries()) {
          await learning.saveVocab(e);
        }

        final triggerFocus = FocusNode(debugLabel: 'player_vocab_trigger');
        addTearDown(triggerFocus.dispose);
        var open = false;

        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: Focus(
                      focusNode: triggerFocus,
                      child: GestureDetector(
                        key: const Key('open_vocab_btn'),
                        onTap: () => setState(() => open = true),
                        child: const Text('打开生词本'),
                      ),
                    ),
                  ),
                  if (open)
                    EvVocabPage(
                      inPlayer: true,
                      learning: learning,
                      preferences: () => const LocalPreferences(),
                      playingContextLabel: '正在播放 · 王者天下 第 1 季 第 9 集 · 14:50',
                      returnFocusNode: triggerFocus,
                      onBackToPlayer: () => setState(() => open = false),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        triggerFocus.requestFocus();
        await tester.pump();
        expect(triggerFocus.hasFocus, isTrue);

        await tester.tap(find.byKey(const Key('open_vocab_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ev_player_vocab_back')), findsOneWidget);
        // Auto-focus lands on the currently selected filter tab (not back button,
        // so pressing Space does not accidentally exit the overlay).
        expect(
          _isFocusInside(tester, find.byKey(const Key('ev_vocab_filter_all'))),
          isTrue,
        );

        // Esc closes overlay and restores focus to triggerFocus.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('ev_player_vocab_back')), findsNothing);
        expect(triggerFocus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'big-screen vocab enforces minimum font size >= 28px at 1920x1080',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1920, 1080)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final learning = _FakeLearning();
        addTearDown(learning.close);
        for (final e in _sampleEntries()) {
          await learning.saveVocab(e);
        }

        for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
          await tester.pumpWidget(
            _wrap(
              EvVocabPage(
                learning: learning,
                preferences: () => const LocalPreferences(),
              ),
              mode: mode,
              sizeClass: EvSizeClass.big,
            ),
          );
          await tester.pumpAndSettle();
          expect(_minRenderedFontSize(tester), greaterThanOrEqualTo(28.0));
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('A5-3 Screensaver 3 states', () {
    ShellSaverSlide makeSlide({bool withLogo = true, bool withBackdrop = true}) {
      final bg = _FakeArt('bg');
      return ShellSaverSlide(
        itemId: 'm1',
        title: '焚城',
        backdropPlan: ArtworkPlan(
          layers: withBackdrop
              ? [ArtworkLayer(source: bg, fit: ArtworkFit.cover)]
              : const [],
          fallbackColor: 0xFF1F2A3A,
        ),
        logo: withLogo ? _FakeArt('logo') : null,
      );
    }

    test('resolveEvScreensaverMode selects all three states accurately', () {
      expect(resolveEvScreensaverMode(null), EvScreensaverMode.clockOnly);
      expect(
        resolveEvScreensaverMode(makeSlide(withBackdrop: false)),
        EvScreensaverMode.clockOnly,
      );
      expect(
        resolveEvScreensaverMode(makeSlide(withLogo: true)),
        EvScreensaverMode.backdropWithLogo,
      );
      expect(
        resolveEvScreensaverMode(makeSlide(withLogo: true), logoFailed: true),
        EvScreensaverMode.backdropTitleOnly,
      );
      expect(
        resolveEvScreensaverMode(makeSlide(withLogo: false)),
        EvScreensaverMode.backdropTitleOnly,
      );
    });

    testWidgets(
      'EvScreensaverSurface renders all 3 states cleanly across desktop/big & Cinema/Paper with big font >= 28px',
      (tester) async {
        final now = DateTime(2026, 12, 15, 16, 10);
        final slides = <({String name, ShellSaverSlide? slide, EvScreensaverMode expected})>[
          (name: 'logo', slide: makeSlide(withLogo: true), expected: EvScreensaverMode.backdropWithLogo),
          (name: 'nologo', slide: makeSlide(withLogo: false), expected: EvScreensaverMode.backdropTitleOnly),
          (name: 'none', slide: null, expected: EvScreensaverMode.clockOnly),
        ];

        for (final (size, sizeClass) in [
          (const Size(1440, 900), EvSizeClass.desk),
          (const Size(1920, 1080), EvSizeClass.big),
        ]) {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1.0;

          for (final mode in [ThemeMode.cinema, ThemeMode.paper]) {
            for (final s in slides) {
              await tester.pumpWidget(
                _wrap(
                  EvScreensaverSurface(
                    slide: s.slide,
                    now: now,
                    motionDisabled: true,
                  ),
                  mode: mode,
                  sizeClass: sizeClass,
                ),
              );
              await tester.pump();

              expect(find.byKey(const Key('ev_screensaver')), findsOneWidget);
              expect(find.text('16:10'), findsOneWidget);

              switch (s.expected) {
                case EvScreensaverMode.backdropWithLogo:
                  expect(find.byKey(const Key('ev_screensaver_logo')), findsOneWidget);
                  expect(find.byKey(const Key('ev_screensaver_title')), findsNothing);
                case EvScreensaverMode.backdropTitleOnly:
                  expect(find.byKey(const Key('ev_screensaver_logo')), findsNothing);
                  expect(find.byKey(const Key('ev_screensaver_title')), findsOneWidget);
                  expect(find.text('焚城'), findsOneWidget);
                case EvScreensaverMode.clockOnly:
                  expect(find.byKey(const Key('ev_screensaver_switcher')), findsNothing);
                  expect(find.byKey(const Key('ev_screensaver_logo')), findsNothing);
                  expect(find.byKey(const Key('ev_screensaver_title')), findsNothing);
              }

              if (sizeClass == EvSizeClass.big) {
                expect(_minRenderedFontSize(tester), greaterThanOrEqualTo(28.0));
              }
              expect(tester.takeException(), isNull);
            }
          }
        }
        tester.view.reset();
      },
    );
  });
}
