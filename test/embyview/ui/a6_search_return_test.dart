import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/search/search_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/search/ev_search_page.dart';

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs();
  LocalPreferences _current = const LocalPreferences();
  final _changes = StreamController<LocalPreferences>.broadcast();
  @override
  LocalPreferences get current => _current;
  @override
  Stream<LocalPreferences> get changes => _changes.stream;
  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  Future<void> close() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  _FakeAccounts()
    : _snapshot = const AccountSnapshot(
        phase: AccountPhase.signedIn,
        current: AccountProfile(id: 'sfw', displayName: 'Tester'),
        profiles: [AccountProfile(id: 'sfw', displayName: 'Tester')],
        sessionId: 'sfw',
      );
  final AccountSnapshot _snapshot;
  final _changes = StreamController<AccountSnapshot>.broadcast();
  @override
  AccountSnapshot get snapshot => _snapshot;
  @override
  Stream<AccountSnapshot> get changes => _changes.stream;
  Future<void> close() => _changes.close();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayback implements EmbyViewPlayback {
  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
  @override
  PlaybackSession open(PlayTarget target) => throw UnimplementedError();
}

class _FakeImmersion implements ImmersionPlayback {
  final _changes = StreamController<ImmersionSnapshot>.broadcast();
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override
  Future<void> showMutedVideo(PreviewRef? video) async {}
  @override
  Future<void> playTheme(PreviewRef? song) async {}
  @override
  Future<void> setThemeMuted(bool muted) async {}
  @override
  Future<void> stop() async {}
  Future<void> close() => _changes.close();
}

MediaCard _card(String id, String title) => MediaCard(
  id: id,
  title: title,
  kind: MediaKind.movie,
  year: 2024,
  art: CardArtwork(
    poster: ArtworkPlan(layers: const [], fallbackTitle: title),
    landscape: ArtworkPlan(layers: const [], fallbackTitle: title),
    stage: ArtworkPlan(layers: const [], fallbackTitle: title),
  ),
);

class _FakeData implements EmbyViewData {
  int searchCalls = 0;
  int landingCalls = 0;

  @override
  Future<SearchLanding> searchLanding({String? zoneId}) async {
    landingCalls++;
    return const SearchLanding(recentTerms: ['Stone'], shelves: []);
  }

  @override
  Future<SearchResults> search(
    String query, {
    String? zoneId,
    int offset = 0,
    int limit = 20,
  }) async {
    searchCalls++;
    final items = [
      _card('m1', '$query First'),
      _card('m2', '$query Second'),
    ];
    return SearchResults(
      bestMatch: items.first,
      groups: [
        SearchGroup(
          libraryId: 'movie',
          name: '电影',
          items: items,
          total: items.length,
        ),
      ],
      total: items.length,
    );
  }

  @override
  Future<void> recordSearchTerm(String term) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SearchDetailHost extends StatefulWidget {
  const _SearchDetailHost({
    required this.services,
    required this.logic,
    required this.sizeClass,
  });

  final EmbyViewServices services;
  final SearchLogic logic;
  final EvSizeClass sizeClass;

  @override
  State<_SearchDetailHost> createState() => _SearchDetailHostState();
}

class _SearchDetailHostState extends State<_SearchDetailHost> {
  final _stage = EvStageController();
  final _shell = EvShellController();
  late final _immersion = Immersion(stage: _stage, services: widget.services);
  String? _detailItemId;

  @override
  void dispose() {
    _immersion.dispose();
    _shell.dispose();
    _stage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: EvThemeScope(
        preferences: widget.services.preferences,
        child: EvScaleScope(
          sizeClass: widget.sizeClass,
          child: EvScope(
            services: widget.services,
            stage: _stage,
            immersion: _immersion,
            shell: _shell,
            child: Material(
              type: MaterialType.transparency,
              child: _detailItemId == null
                  ? EvSearchPage(
                      key: const ValueKey('search_page'),
                      logic: widget.logic,
                      onOpenItem: (id) => setState(() => _detailItemId = id),
                    )
                  : Center(
                      child: GestureDetector(
                        key: const Key('fake_detail_back'),
                        onTap: () => setState(() => _detailItemId = null),
                        child: Text('Detail: $_detailItemId'),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('desktop search -> detail -> back preserves query, results, and card focus', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _FakePrefs();
    final accounts = _FakeAccounts();
    final data = _FakeData();
    final immersion = _FakeImmersion();
    final services = EmbyViewServices(
      accounts: accounts,
      data: data,
      playback: _FakePlayback(),
      immersion: immersion,
      preferences: prefs,
    );
    final logic = SearchLogic(services: services, supplementPeople: false);
    addTearDown(() async {
      logic.dispose();
      await prefs.close();
      await accounts.close();
      await immersion.close();
    });

    await tester.pumpWidget(
      _SearchDetailHost(
        services: services,
        logic: logic,
        sizeClass: EvSizeClass.desk,
      ),
    );
    await tester.pumpAndSettle();

    // Enter query and wait for search results.
    await tester.enterText(find.byKey(const Key('ev_search_input')), 'Stone');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(data.searchCalls, 1);
    expect(find.byKey(const ValueKey<String>('ev_search_card_movie_m2')), findsOneWidget);

    // Open detail from the second card.
    await tester.tap(find.byKey(const ValueKey<String>('ev_search_card_movie_m2')));
    await tester.pumpAndSettle();
    expect(find.text('Detail: m2'), findsOneWidget);
    expect(find.byType(EvSearchPage), findsNothing);

    // Return from detail back to search.
    await tester.tap(find.byKey(const Key('fake_detail_back')));
    await tester.pumpAndSettle();

    // Query and results preserved without re-querying.
    expect(data.searchCalls, 1);
    final editable = tester.widget<EditableText>(find.byKey(const Key('ev_search_input')));
    expect(editable.controller.text, 'Stone');
    expect(find.byKey(const ValueKey<String>('ev_search_card_movie_m2')), findsOneWidget);

    // Focus restored to the opened card (m2), not input.
    final focusedLabel = FocusManager.instance.primaryFocus?.debugLabel;
    expect(focusedLabel, 'ev_search_item_card:movie:m2');
  });

  testWidgets('big-screen search initials -> detail -> back preserves results and card focus instead of mic', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _FakePrefs();
    final accounts = _FakeAccounts();
    final data = _FakeData();
    final immersion = _FakeImmersion();
    final services = EmbyViewServices(
      accounts: accounts,
      data: data,
      playback: _FakePlayback(),
      immersion: immersion,
      preferences: prefs,
    );
    final logic = SearchLogic(services: services, supplementPeople: false);
    addTearDown(() async {
      logic.dispose();
      await prefs.close();
      await accounts.close();
      await immersion.close();
    });

    await tester.pumpWidget(
      _SearchDetailHost(
        services: services,
        logic: logic,
        sizeClass: EvSizeClass.big,
      ),
    );
    await tester.pumpAndSettle();

    // Tap letter 'S' on TV initials keyboard.
    await tester.tap(find.byKey(const Key('ev_search_key_S')));
    await tester.pumpAndSettle();

    expect(data.searchCalls, 1);
    expect(find.byKey(const ValueKey<String>('ev_search_card_movie_m2')), findsOneWidget);

    // Scroll down to m2 and open detail.
    final cardFinder = find.byKey(const ValueKey<String>('ev_search_card_movie_m2'));
    await tester.ensureVisible(cardFinder);
    await tester.pumpAndSettle();
    final savedScroll = tester
        .widget<SingleChildScrollView>(find.byKey(const Key('ev_search_scroller')))
        .controller!
        .offset;
    expect(savedScroll, greaterThan(0));

    await tester.tap(cardFinder);
    await tester.pumpAndSettle();
    expect(find.text('Detail: m2'), findsOneWidget);

    // Return to search.
    await tester.tap(find.byKey(const Key('fake_detail_back')));
    await tester.pumpAndSettle();

    expect(data.searchCalls, 1);
    expect(logic.state.initials, 'S');
    expect(cardFinder, findsOneWidget);
    final restoredScroll = tester
        .widget<SingleChildScrollView>(find.byKey(const Key('ev_search_scroller')))
        .controller!
        .offset;
    expect(restoredScroll, closeTo(savedScroll, 1.0));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ev_search_item_card:movie:m2');
  });
}
