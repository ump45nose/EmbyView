import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_page.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_surface.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_cases.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_preferences.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_session.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_subtitles.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// TV QA deep-link coordinator, scoping guard, and wrapper factory.
abstract final class EvTvQa {
  static const String channelName = 'embyview/tv_qa';
  static const MethodChannel _channel = MethodChannel(channelName);

  static final ValueNotifier<EvTvQaRun?> _current = ValueNotifier<EvTvQaRun?>(null);
  static final Map<String, EvTvQaPagePreset> _pagePresets = <String, EvTvQaPagePreset>{};
  static final Map<EmbyViewPreferences, EvTvQaPreferences> _prefWrappers = <EmbyViewPreferences, EvTvQaPreferences>{};
  static int _nextRunId = 0;
  static bool _attached = false;

  static ValueListenable<EvTvQaRun?> get current => _current;
  static Map<String, EvTvQaCase> get cases => evTvQaCases;
  static EvTvQaCase? caseFor(String caseId) => evTvQaCases[caseId];
  static void registerPagePreset(String caseId, EvTvQaPagePreset preset) => _pagePresets[caseId] = preset;
  static EvTvQaPagePreset? pagePresetFor(String caseId) => _pagePresets[caseId];

  static Future<void> attach() async {
    if (!_attached) {
      _attached = true;
      _channel.setMethodCallHandler(_handleMethodCall);
    }
    try {
      final raw = await _channel.invokeMethod<Object?>('takeLaunchCase');
      if (raw is Map<Object?, Object?>) {
        final launch = EvTvQaLaunch.fromMap(raw);
        if (launch != null) startLaunch(launch);
      }
    } on MissingPluginException {
      // Non-Android platforms or unit tests without a mock channel.
    } on PlatformException {
      // Ignore startup channel errors.
    }
  }

  static Future<Object?> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onCase' && call.arguments is Map<Object?, Object?>) {
      final launch = EvTvQaLaunch.fromMap(call.arguments as Map<Object?, Object?>);
      if (launch != null) startLaunch(launch);
    } else if (call.method == 'onNormalLaunch') {
      handleNormalLaunch();
    }
    return null;
  }

  static EvTvQaRun? startLaunch(EvTvQaLaunch launch) {
    final spec = evTvQaCases[launch.caseId];
    if (spec == null) {
      debugPrint('tv_qa rejected ${launch.caseId}: unknown case');
      return null;
    }
    if (!spec.visualOnly && (launch.theme != null || launch.fake)) {
      debugPrint('tv_qa rejected ${launch.caseId}');
      return null;
    }
    final prev = _current.value;
    if (prev != null && !prev.ended) prev.end(EvTvQaEndReason.newCase);
    final run = EvTvQaRun(runId: ++_nextRunId, launch: launch, spec: spec, onEnded: _onRunEnded);
    _current.value = run;
    return run;
  }

  static void _onRunEnded(EvTvQaRun run, EvTvQaEndReason _) {
    _prefWrappers.clear();
    if (identical(_current.value, run)) _current.value = null;
  }

  static void handleNormalLaunch() => _current.value?.end(EvTvQaEndReason.normalLaunch);
  static void handleAccountChanged() => _current.value?.end(EvTvQaEndReason.accountChanged);
  static void handlePlayerExit({EvTvQaRun? run}) => (run ?? _current.value)?.end(EvTvQaEndReason.playerExit);

  static bool accountIdentityChanged(AccountSnapshot prev, AccountSnapshot next) =>
      (prev.current?.serverId ?? prev.serverAddress) != (next.current?.serverId ?? next.serverAddress) ||
      prev.current?.id != next.current?.id ||
      prev.sessionId != next.sessionId;

  static PlaybackSession claimSession(PlaybackSession s) {
    final run = _current.value;
    if (run == null || run.ended || !run.effectiveFake || !run.spec.start.isPlayback || run.sessionClaimed) return s;
    final itemId = run.launch.itemId;
    if (itemId == null || itemId.isEmpty || s.snapshot.target.itemId != itemId) return s;
    run.markSessionClaimed();
    return EvTvQaSession.wrap(real: s, run: run);
  }

  static EmbyViewPreferences preferencesFor(EmbyViewPreferences real) {
    final run = _current.value;
    if (run == null || run.ended || !run.spec.visualOnly || run.launch.theme == null) return real;
    return _prefWrappers.putIfAbsent(real, () => EvTvQaPreferences(real: real, run: run));
  }

  static EmbyViewSubtitles? subtitlesFor(EmbyViewSubtitles? real) {
    if (real == null) return null;
    final run = _current.value;
    if (run == null || run.ended || !run.effectiveFake || run.spec.freeze?.aiRun == null) return real;
    return EvTvQaSubtitles(real: real, run: run);
  }

  static EmbyViewServices? servicesFor(EmbyViewServices? real) {
    if (real == null) return null;
    final prefs = preferencesFor(real.preferences);
    final subs = subtitlesFor(real.subtitles);
    if (identical(prefs, real.preferences) && identical(subs, real.subtitles)) return real;
    return EmbyViewServices(
      preferences: prefs, accounts: real.accounts, sessionId: real.sessionId, data: real.data,
      playback: real.playback, immersion: real.immersion, subtitles: subs, learning: real.learning,
      openPlayer: real.openPlayer, voice: real.voice, idle: real.idle, host: real.host,
    );
  }

  static Future<void> dispatchRun({
    required EvTvQaRun run, required BuildContext context, required EvTvNavController nav,
    required EmbyViewServices services, VoidCallback? closeActivePlayer,
  }) async {
    if (run.ended || !context.mounted) return;
    if (EvPlayer.isOpening) {
      final closePlayer = EvPlayer.activePlayerActions?.closePlayer;
      if (closePlayer != null) {
        unawaited(EvPlayer.closeActiveSession());
        closePlayer();
      } else {
        closeActivePlayer?.call();
      }
      await EvPlayer.closeActiveSession();
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (EvPlayer.isOpening && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await WidgetsBinding.instance.endOfFrame;
      if (run.ended || !context.mounted) return;
    }
    final start = run.spec.start;
    final itemId = run.launch.itemId;
    if (start.isPlayback) {
      MediaCard? detailCard;
      if (itemId != null && itemId.isNotEmpty && services.data != null) {
        try {
          final detail = await services.data!.detail(itemId).timeout(const Duration(seconds: 2));
          detailCard = detail.card;
        } catch (_) {
          // Offline / timeout (e.g. A6): continue without detail metadata so error card opens normally.
        }
        if (run.ended || !context.mounted) return;
      }
      if (detailCard != null) {
        run.prefetchedItem = detailCard;
      }
      nav.goHome();
      if (itemId != null && itemId.isNotEmpty) {
        final seriesId = detailCard?.seriesId;
        final detailRouteId = (seriesId != null && seriesId.isNotEmpty) ? seriesId : itemId;
        nav.push(EvTvDetailRoute(detailRouteId));
        final target = PlayTarget(
          itemId: itemId,
          startAt: run.launch.startAt,
          seriesId: detailCard?.seriesId,
          seasonId: detailCard?.seasonId,
          episodeNumber: detailCard?.episodeNumber,
        );
        final art = detailCard?.art;
        final opener = services.openPlayer;
        if (opener != null) {
          unawaited(opener(context, target, art: art));
        } else if (services.playback != null) {
          unawaited(EvPlayer.open(
            context, target, art: art, playback: services.playback,
            builder: (ctx, session, {origin, art}) => EvTvQaPlayerHost(session: session, services: services, art: art),
          ));
        }
      }
    } else if (start.routeSpec == 'vocab') {
      nav.goHome();
      unawaited(GoRouter.maybeOf(context)?.push('/embyview/learning'));
    } else {
      final route = resolveEvTvQaRoute(start, itemId: itemId);
      if (route != null) {
        nav.goHome();
        if (route is! EvTvHomeRoute) nav.push(route);
      }
    }
    _pagePresets[run.launch.caseId]?.call(run);
  }

  @visibleForTesting
  static void resetForTest() {
    _current.value?.end(EvTvQaEndReason.normalLaunch);
    _current.value = null;
    _prefWrappers.clear();
    _pagePresets.clear();
    _nextRunId = 0;
    _attached = false;
  }
}

class EvTvQaPlayerHost extends StatefulWidget {
  const EvTvQaPlayerHost({super.key, required this.session, this.services, this.art});
  final PlaybackSession session;
  final EmbyViewServices? services;
  final CardArtwork? art;

  @override
  State<EvTvQaPlayerHost> createState() => _EvTvQaPlayerHostState();
}

class _EvTvQaPlayerHostState extends State<EvTvQaPlayerHost> {
  final GlobalKey<EvTvPlayerPageState> _playerKey = GlobalKey<EvTvPlayerPageState>();
  late final PlaybackSession _session;
  EvTvQaRun? _boundRun;
  bool _surfaceApplied = false;
  bool _pauseApplied = false;

  @override
  void initState() {
    super.initState();
    _session = EvTvQa.claimSession(widget.session);
    if (_session is EvTvQaSession) {
      _boundRun = _session.run;
    } else {
      final active = EvTvQa.current.value;
      if (active != null && !active.ended && active.spec.start.isPlayback &&
          active.launch.itemId == widget.session.snapshot.target.itemId) {
        _boundRun = active;
      }
    }
    EvTvQa.current.addListener(_onQaChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPendingSurface());
  }

  void _onQaChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  void _applyPendingSurface() {
    if (!mounted) return;
    final run = _boundRun;
    if (run == null || run.ended) return;
    final ctrl = _playerKey.currentState?.controller;
    if (ctrl == null) return;
    if (run.effectiveFake && run.spec.pauseOnReady && !_pauseApplied) {
      void tryPause() {
        if (!mounted || _pauseApplied || run.ended || ctrl.isDisposed) {
          if (!ctrl.isDisposed) {
            ctrl.snapshot.removeListener(tryPause);
            ctrl.openingState.removeListener(tryPause);
          }
          return;
        }
        if (ctrl.snapshot.value.phase == PlaybackPhase.playing && !ctrl.isOpeningOverlayActive) {
          ctrl.snapshot.removeListener(tryPause);
          ctrl.openingState.removeListener(tryPause);
          _pauseApplied = true;
          scheduleMicrotask(() {
            if (!mounted || run.ended || ctrl.isDisposed) return;
            if (ctrl.snapshot.value.phase == PlaybackPhase.playing && !ctrl.isOpeningOverlayActive) {
              if (ctrl.introPromptActive) ctrl.dismissIntroPrompt();
              ctrl.handleOk();
            }
          });
        }
      }
      ctrl.snapshot.addListener(tryPause);
      ctrl.openingState.addListener(tryPause);
      tryPause();
    }
    if (_surfaceApplied) return;
    final target = run.spec.surface;
    if (target == null || target.isNone) { _surfaceApplied = true; return; }
    if (ctrl.isOpeningOverlayActive) {
      void listener() {
        if (!mounted || _surfaceApplied || run.ended) { ctrl.openingState.removeListener(listener); return; }
        if (!ctrl.isOpeningOverlayActive) {
          ctrl.openingState.removeListener(listener);
          _surfaceApplied = true;
          ctrl.open(target);
        }
      }
      ctrl.openingState.addListener(listener);
      return;
    }
    _surfaceApplied = true;
    ctrl.open(target);
  }

  @override
  void dispose() {
    EvTvQa.current.removeListener(_onQaChanged);
    if (_boundRun != null && !_boundRun!.ended) EvTvQa.handlePlayerExit(run: _boundRun);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rawServices = widget.services ?? EvTvScope.maybeOf(context)?.services;
    final run = _boundRun;
    final showControls = run != null &&
        !run.ended &&
        run.spec.surface == const EvTvPlayerSurface.bottomBar();
    final instantPauseCard = run != null &&
        !run.ended &&
        run.effectiveFake &&
        (run.effectivePinTransient || run.spec.pauseOnReady);
    return EvTvPlayerPage(
      key: _playerKey,
      session: _session,
      services: EvTvQa.servicesFor(rawServices),
      art: widget.art,
      initialControlsVisible: showControls,
      pauseCardDelay: instantPauseCard ? Duration.zero : const Duration(milliseconds: 1500),
    );
  }
}
