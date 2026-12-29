import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide Page;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/entry.dart' show buildStageFourTestShell;

class _Accounts extends Fake implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot => const AccountSnapshot(
    phase: AccountPhase.signedIn,
    current: AccountProfile(id: 'alice', displayName: 'Alice'),
    profiles: [AccountProfile(id: 'alice', displayName: 'Alice')],
    sessionId: 's',
  );
  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();
  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();
}

class _Prefs extends Fake implements EmbyViewPreferences {
  _Prefs(this.current);
  @override
  final LocalPreferences current;
  @override
  Stream<LocalPreferences> get changes => const Stream.empty();
}

class _Playback extends Fake implements EmbyViewPlayback {
  @override
  Future<void> prepare(String itemId, {String? mediaSourceId}) async {}
}

class _Immersion extends Fake implements ImmersionPlayback {
  @override
  ImmersionSnapshot get snapshot => const ImmersionSnapshot();
  @override
  Stream<ImmersionSnapshot> get changes => const Stream.empty();
  @override
  Widget videoSurface({Key? key}) => const SizedBox.shrink();
  @override
  Future<void> stop() async {}
}

MediaCard _card(String id, MediaKind kind, {bool favorite = false}) => MediaCard(
  id: id, kind: kind, title: id, favorite: favorite,
  art: const CardArtwork(poster: ArtworkPlan(), landscape: ArtworkPlan(), stage: ArtworkPlan()),
);

class _Data extends Fake implements EmbyViewData {
  _Data(this.kind);
  final MediaKind kind;
  int detailLoads = 0, peopleLoads = 0;
  bool favorite = false;

  @override
  Future<MediaDetail> detail(String itemId) async {
    detailLoads++;
    return MediaDetail(card: _card(itemId, kind, favorite: favorite));
  }

  @override
  Future<List<PersonCredit>> people(String itemId) async {
    peopleLoads++;
    return [
      for (var i = 0; i < 20; i++) PersonCredit(id: 'p$i', name: '演员$i', role: 'Actor', character: '角色$i'),
      // One actor credited twice.
      const PersonCredit(id: 'p15', name: '演员15', role: 'Actor', character: '分身'),
    ];
  }

  @override
  Future<List<MediaCard>> similar(String itemId, {int limit = 16}) async =>
      [for (var i = 0; i < 8; i++) _card('x$i', MediaKind.movie)];
  @override
  Future<MediaQuality?> quality(String itemId) async => null;
  @override
  Future<ThemeMedia> themeMedia(String itemId) async => const ThemeMedia();
  @override
  Future<List<SafeEpisodeStill>> safeEpisodeStills(String seriesId) async => const [];
  @override
  Future<List<SeasonSummary>> seasons(String seriesId) async =>
      const [SeasonSummary(id: 'season1', number: 1, name: '第 1 季', total: 3)];
  @override
  Future<SeasonEpisodes> episodes(String seriesId, String seasonId) async => SeasonEpisodes(
    season: (await seasons(seriesId)).single,
    playedCount: 0,
    episodes: [
      for (var i = 1; i <= 3; i++)
        EpisodeCard(card: _card('e$i', MediaKind.episode), episodeNumber: i),
    ],
  );
}

final _tile = find.byKey(const Key('ev_detail_person_p15')).first;
FocusNode _tileFocus(WidgetTester tester) =>
    Focus.of(tester.element(find.descendant(of: _tile, matching: find.byType(MouseRegion)).first));
double _offset(WidgetTester tester) => tester
    .widget<SingleChildScrollView>(find.byKey(const Key('ev_detail_scroller')))
    .controller!
    .offset;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpDetail(WidgetTester tester, _Data data, {UiSizePreference size = UiSizePreference.big}) async {
  final big = size == UiSizePreference.big;
  tester.view
    ..physicalSize = big ? const Size(1920, 1080) : const Size(1440, 900)
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: buildStageFourTestShell(
        services: EmbyViewServices(
          sessionId: 's',
          accounts: _Accounts(),
          data: data,
          playback: _Playback(),
          preferences: _Prefs(LocalPreferences(uiSize: size, onboardingDismissed: true)),
          immersion: _Immersion(),
        ),
        initialDetailId: 'm1',
      ),
    ),
  );
  await _settle(tester);
  await Scrollable.ensureVisible(tester.element(_tile), alignment: 0.5);
  await _settle(tester);
}

void main() {
  for (final (label, kind, size) in [
    ('movie, TV', MediaKind.movie, UiSizePreference.big),
    ('series, TV', MediaKind.series, UiSizePreference.big),
    ('movie, Mac', MediaKind.movie, UiSizePreference.desk),
  ]) {
    testWidgets('Back from a person page lands on the actor it was opened from ($label)', (tester) async {
      final data = _Data(kind);
      await _pumpDetail(tester, data, size: size);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      _tileFocus(tester).requestFocus();
      await _settle(tester);
      final offset = _offset(tester), left = tester.getTopLeft(_tile);
      expect(offset, greaterThan(100));

      // Twice: the second visit starts from a restored page.
      for (var visit = 0; visit < 2; visit++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await _settle(tester);
        expect(find.byKey(const Key('ev_person_page')), findsOneWidget);
        data.favorite = true;

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(_tile, findsOneWidget, reason: 'the page returns with its content, not a loading screen');
        await _settle(tester);
        expect(_tileFocus(tester).hasPrimaryFocus, isTrue);
        expect(_offset(tester), closeTo(offset, 1));
        expect(tester.getTopLeft(_tile), left);
        expect(tester.takeException(), isNull);
      }
      expect(data.peopleLoads, 1);
      expect(data.detailLoads, greaterThanOrEqualTo(3), reason: 'each return refreshes the item');
    });
  }

  testWidgets('With a mouse the page comes back scrolled without lighting a tile', (tester) async {
    await _pumpDetail(tester, _Data(MediaKind.movie), size: UiSizePreference.desk);
    await tester.drag(find.byKey(const Key('ev_detail_people_shelf')), const Offset(-2000, 0));
    await _settle(tester);
    final offset = _offset(tester), left = tester.getTopLeft(_tile);
    await tester.tap(_tile);
    await _settle(tester);
    expect(find.byKey(const Key('ev_person_page')), findsOneWidget);
    final back = find.byKey(const Key('ev_topbar_back'));
    await tester.tap(back);
    await _settle(tester);
    expect(_offset(tester), closeTo(offset, 1));
    expect(tester.getTopLeft(_tile), left);
    expect(_tileFocus(tester).hasPrimaryFocus, isFalse);
  });

  testWidgets('Leaving everything while a person page covers the detail page is clean', (tester) async {
    await _pumpDetail(tester, _Data(MediaKind.movie));
    _tileFocus(tester).requestFocus();
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(find.byKey(const Key('ev_person_page')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });
}
