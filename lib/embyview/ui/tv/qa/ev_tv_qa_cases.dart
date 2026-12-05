import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_surface.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

Future<void> _pauseReal(PlaybackSession real) => real.pause();

const _k115Failure = EmbyViewFailure(
  '115 限流', retryable: true, code: 'rateLimited115', httpStatus: 403,
  isRateLimited: true, sourceLabel: '115 网盘',
);

const _kHdmi = AudioOutputDevice(id: 'qa_hdmi', name: 'HDMI AVR', kind: AudioOutputKind.hdmi);
const _kBt = AudioOutputDevice(id: 'qa_bt', name: 'Bluetooth Headphones', kind: AudioOutputKind.bluetooth);

EvTvQaCase _r(String id, String route, {bool visualOnly = true}) =>
    EvTvQaCase(id: id, visualOnly: visualOnly, start: EvTvQaStart.route(route));

EvTvQaCase _p(
  String id, {
  bool visualOnly = true,
  EvTvPlayerSurface? surface,
  EvTvQaFreeze? freeze,
  bool pinTransient = false,
  bool pauseOnReady = false,
  Future<void> Function(PlaybackSession real)? beforeFreeze,
}) => EvTvQaCase(
  id: id, visualOnly: visualOnly, start: const EvTvQaStart.play(),
  surface: surface, freeze: freeze, pinTransient: pinTransient, pauseOnReady: pauseOnReady, beforeFreeze: beforeFreeze,
);

/// Built-in QA case table covering all 39 `index.json` IDs plus functional entry cases.
final Map<String, EvTvQaCase> evTvQaCases = Map<String, EvTvQaCase>.unmodifiable({
  for (final c in <EvTvQaCase>[
    _r('b01-home-cinema', 'home'),
    _r('b02-home-paper', 'home'),
    _r('b03-zone-anime', 'zone:anime'),
    _r('b04-wall-movie', 'wall:movie'),
    _r('b05-wall-filter', 'wall:movie'),
    _r('b06-detail-tv', 'detail'),
    _r('b07-detail-movie', 'detail'),
    _r('b08-collection', 'coll'),
    _r('b09-person', 'person'),
    _r('b10-search', 'search'),
    _r('b11-settings-account', 'settings:account'),
    _r('b12-settings-look-paper', 'settings:look'),
    _r('b13-profiles', 'profiles'),
    _r('b14-login-server', 'login:server'),
    _r('b15-saver', 'home'),
    _r('b16-vocab-cinema', 'vocab'),
    _r('b17-vocab-paper', 'vocab'),
    _p('p01-osd-bottom', surface: const EvTvPlayerSurface.bottomBar()),
    _p('p02-scrub-aurora', surface: const EvTvPlayerSurface.scrub(), freeze: const EvTvQaFreeze(
      aiRun: AiRun(
        generation: 1, state: AiRunState.generating, startedAt: Duration.zero,
        coverageStart: Duration.zero, coverageEnd: Duration(minutes: 12),
        coverage: [TimeRange(start: Duration.zero, end: Duration(minutes: 12))],
      ),
    )),
    _p('p03-pop-subs', surface: const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.subs)),
    _p('p04-pop-audio-bt', surface: const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.audio), freeze: const EvTvQaFreeze(
      audioOutput: AudioOutputSnapshot(switchingSupported: true, current: _kBt, devices: [_kHdmi, _kBt], delivery: AudioDelivery.decoded),
    )),
    _p('p05-pop-audio-nobt', surface: const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.audio), freeze: const EvTvQaFreeze(
      audioOutput: AudioOutputSnapshot(switchingSupported: true, current: _kHdmi, devices: [_kHdmi], delivery: AudioDelivery.passthrough),
    )),
    _p('p06-pop-speed', surface: const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.speed)),
    _p('p07-drawer-eps', surface: const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.episodes)),
    _p('p08-drawer-cast', surface: const EvTvPlayerSurface.topDrawer(EvTvDrawerTab.cast)),
    _p('p09-person-modal', surface: const EvTvPlayerSurface.modal(EvTvModalKind.person)),
    _p('p10-right-subs-ovl', surface: const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs)),
    _p('p11-right-subs-search', surface: const EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: true)),
    _p('p12-right-play-stats', surface: const EvTvPlayerSurface.rightPanel(EvTvRightTab.play)),
    _p('p13-left-learn-cinema', surface: const EvTvPlayerSurface.leftPanel()),
    _p('p14-left-learn-paper', surface: const EvTvPlayerSurface.leftPanel()),
    _p('p15-learn-menu-pop', surface: const EvTvPlayerSurface.bottomPopup(EvTvBottomPopup.learn)),
    _p('p16-learn-dict-card', surface: const EvTvPlayerSurface.modal(EvTvModalKind.dict)),
    _p('p17-pause-cinema', surface: const EvTvPlayerSurface.none(), pinTransient: true, pauseOnReady: true),
    _p('p18-pause-paper', surface: const EvTvPlayerSurface.none(), pinTransient: true, pauseOnReady: true),
    _p('p19-lock-capsule', surface: const EvTvPlayerSurface.locked(), pinTransient: true),
    _p('p20-skip-intro', surface: const EvTvPlayerSurface.none(), freeze: const EvTvQaFreeze(freezeIntro: true)),
    _p('p21-credits-next', surface: const EvTvPlayerSurface.none(), freeze: const EvTvQaFreeze(creditsPrompt: CreditsPromptState.countingDown), pinTransient: true),
    _p('p22-error-115', surface: const EvTvPlayerSurface.none(), freeze: const EvTvQaFreeze(phase: PlaybackPhase.failed, failure: _k115Failure), pinTransient: true, beforeFreeze: _pauseReal),
    const EvTvQaCase(id: 'e1-back-confirm', visualOnly: true, start: EvTvQaStart.route('home'), pinTransient: true),
    const EvTvQaCase(id: 'e2-pad-guide', visualOnly: true, start: EvTvQaStart.route('home'), pinTransient: true),
    const EvTvQaCase(id: 'e3-pad-disconnected', visualOnly: true, start: EvTvQaStart.play(), surface: EvTvPlayerSurface.none(), pinTransient: true, pauseOnReady: true),
    _r('f-detail', 'detail', visualOnly: false),
    _p('f-play', visualOnly: false),
  ]) c.id: c,
});

EvTvWallRoute _zoneWall(String id) => EvTvWallRoute(
  (scope: WallScope.zone(id), sort: WallSort.added, sortOrder: null, watched: WatchFilter.all, genreId: null, years: null, technology: null),
  zoneId: id,
);

EvTvRoute? resolveEvTvQaRoute(EvTvQaStart start, {String? itemId}) {
  final spec = start.routeSpec;
  final hasItem = itemId != null && itemId.isNotEmpty;
  if (spec == 'home') return const EvTvHomeRoute();
  if (spec.startsWith('zone:')) return _zoneWall(spec.substring(5));
  if (spec.startsWith('wall:')) return _zoneWall(spec.substring(5));
  if (spec == 'detail') return hasItem ? EvTvDetailRoute(itemId) : null;
  if (spec == 'coll') return hasItem ? EvTvCollectionRoute(itemId) : null;
  if (spec == 'person') return hasItem ? EvTvPersonRoute(itemId) : null;
  if (spec == 'search') return const EvTvSearchRoute();
  if (spec.startsWith('settings:')) {
    final s = spec.substring(9);
    return EvTvSettingsRoute(initialSection: s.isEmpty ? null : s);
  }
  if (spec == 'profiles') return const EvTvUsersRoute();
  if (spec.startsWith('login:')) {
    final s = spec.substring(6);
    return EvTvLoginRoute(initialStep: s.isEmpty ? 'server' : s);
  }
  return null;
}
