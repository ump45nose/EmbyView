import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/shelf/ev_artwork.dart';
import 'package:moonfin/embyview/ui/shell/ev_player.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/stage/immersion.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Screensaver slide sourced from [EmbyViewData] (same priority order as TV).
@immutable
class EvScreensaverSlide {
  const EvScreensaverSlide({required this.itemId, required this.title, required this.backdropPlan, this.year, this.caption, this.logo});
  final String itemId, title;
  final int? year;
  final String? caption;
  final ArtworkPlan backdropPlan;
  final ArtworkRef? logo;
}

String _resumeSubtitle(ResumeCard r) {
  final c = r.card, s = c.seasonNumber, e = c.episodeNumber ?? r.target.episodeNumber;
  final ep = s != null && e != null ? '第 $s 季第 $e 集' : (e != null ? '第 $e 集' : '');
  final total = r.duration ?? c.duration;
  var rem = '';
  if (total != null && total > Duration.zero) {
    final left = total - r.position;
    if (left <= Duration.zero) {
      rem = '即将看完';
    } else {
      final mins = (left.inSeconds / 60).ceil().clamp(1, 99999), h = mins ~/ 60, m = mins % 60;
      rem = h <= 0 ? '剩 $mins 分钟' : (m == 0 ? '剩 $h 小时' : '剩 $h 小时 ${m.toString().padLeft(2, '0')} 分');
    }
  } else if (r.position.inMinutes > 0) {
    rem = '已看 ${r.position.inMinutes} 分钟';
  }
  return ep.isNotEmpty && rem.isNotEmpty ? '$ep · $rem' : (ep.isNotEmpty ? ep : rem);
}

ArtworkPlan _backdropPlan(MediaCard c) {
  List<ArtworkLayer> clean(List<ArtworkLayer> ls) => [for (final l in ls) ArtworkLayer(source: l.source, fit: ArtworkFit.cover, blurred: l.blurred)];
  if (c.art.stage.layers.isNotEmpty) return ArtworkPlan(layers: clean(c.art.stage.layers), fallbackColor: c.art.stage.fallbackColor);
  if (c.art.backdrops.isNotEmpty) return ArtworkPlan(layers: [for (final b in c.art.backdrops) ArtworkLayer(source: b, fit: ArtworkFit.cover)], fallbackColor: c.art.stage.fallbackColor);
  if (c.art.landscape.layers.isNotEmpty) return ArtworkPlan(layers: clean(c.art.landscape.layers), fallbackColor: c.art.landscape.fallbackColor);
  return ArtworkPlan(fallbackColor: c.art.stage.fallbackColor);
}

/// Builds Mac screensaver slides from [HomeData], matching TV content source.
List<EvScreensaverSlide> evBuildScreensaverSlides(HomeData data) {
  final seen = <String>{}, out = <EvScreensaverSlide>[];
  void add(MediaCard c, {String? caption}) {
    if (out.length >= 24 || !seen.add(c.id)) return;
    final plan = _backdropPlan(c);
    if (plan.layers.isEmpty) return;
    out.add(EvScreensaverSlide(itemId: c.id, title: c.seriesName?.isNotEmpty == true ? c.seriesName! : c.title, year: c.year, caption: caption, backdropPlan: plan, logo: c.art.logo));
  }
  for (final r in data.continueWatching) {
    final sub = _resumeSubtitle(r), y = r.card.year != null ? ' · ${r.card.year}' : '', t = r.card.seriesName?.isNotEmpty == true ? r.card.seriesName! : r.card.title;
    add(r.card, caption: sub.isNotEmpty ? '$t$y　$sub' : '$t$y');
  }
  for (final rec in data.recommendations) { add(rec.card); }
  for (final s in [data.recentMovies, data.anime, data.series, data.documentaries, data.collections]) {
    if (s == null) continue;
    for (final c in s.items) { add(c); if (out.length >= 24) break; }
    if (out.length >= 24) break;
  }
  return List<EvScreensaverSlide>.unmodifiable(out);
}

const _kWhite = Color(0xFFFFFFFF);
const _kClockShadow = [Shadow(offset: Offset(0, 3), blurRadius: 14, color: Color.fromRGBO(0, 0, 0, 0.52))];
const _kCapShadow = [Shadow(offset: Offset(0, 2), blurRadius: 12, color: Color.fromRGBO(0, 0, 0, 0.62))];
const _kBottomScrim = IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
  begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: [0.0, 0.44], colors: [Color.fromRGBO(0, 0, 0, 0.64), Color.fromRGBO(0, 0, 0, 0.0)],
))));
const _kTopScrim = IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
  begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.0, 0.34], colors: [Color.fromRGBO(0, 0, 0, 0.44), Color.fromRGBO(0, 0, 0, 0.0)],
))));

class _EvScreensaverView extends StatefulWidget {
  const _EvScreensaverView({required this.slides, required this.clock, required this.cycleDuration});
  final List<EvScreensaverSlide> slides;
  final DateTime Function() clock;
  final Duration cycleDuration;
  @override
  State<_EvScreensaverView> createState() => _EvScreensaverViewState();
}

class _EvScreensaverViewState extends State<_EvScreensaverView> with SingleTickerProviderStateMixin {
  static const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  late final AnimationController _kenBurns = AnimationController(vsync: this, duration: EvDurations.kenBurns);
  late DateTime _now = widget.clock();
  Timer? _clockTimer, _cycleTimer;
  int _index = 0;
  bool _motionDisabled = false;

  @override
  void initState() {
    super.initState();
    _kenBurns.repeat(reverse: true);
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = widget.clock();
      if (mounted && (next.minute != _now.minute || next.hour != _now.hour || next.day != _now.day)) setState(() => _now = next);
    });
    _restartCycle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable != _motionDisabled) { _motionDisabled = disable; disable ? _kenBurns.stop() : _kenBurns.repeat(reverse: true); }
  }

  @override
  void didUpdateWidget(_EvScreensaverView old) {
    super.didUpdateWidget(old);
    if (widget.slides.isEmpty || _index >= widget.slides.length) _index = 0;
    if (old.cycleDuration != widget.cycleDuration) _restartCycle();
  }

  void _restartCycle() {
    _cycleTimer?.cancel();
    _cycleTimer = Timer.periodic(widget.cycleDuration, (_) { if (mounted && widget.slides.length > 1) setState(() => _index = (_index + 1) % widget.slides.length); });
  }

  @override
  void dispose() { _clockTimer?.cancel(); _cycleTimer?.cancel(); _kenBurns.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final slide = widget.slides.isNotEmpty ? widget.slides[_index % widget.slides.length] : null;
    final time = '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}';
    final date = '${_now.month} 月 ${_now.day} 日 ${_weekdays[(_now.weekday - 1).clamp(0, 6)]}';
    Widget titleOf(EvScreensaverSlide s) => Text(
      s.title, key: const Key('ev_screensaver_title'), maxLines: 1, overflow: TextOverflow.ellipsis,
      style: theme.displayStyle(scale.font(2.5), color: _kWhite, height: 1.12).copyWith(shadows: _kCapShadow),
    );
    return ColoredBox(
      key: const Key('ev_screensaver'), color: const Color(0xFF09090B),
      child: Stack(fit: StackFit.expand, children: [
        if (slide != null)
          Positioned.fill(child: AnimatedSwitcher(
            key: const Key('ev_screensaver_switcher'),
            duration: _motionDisabled ? Duration.zero : EvDurations.crossfade, switchInCurve: EvCurves.soft, switchOutCurve: EvCurves.soft,
            child: Stack(key: ValueKey('ev_saver_slide_${slide.itemId}'), fit: StackFit.expand, children: [
              AnimatedBuilder(
                animation: _kenBurns,
                builder: (_, child) {
                  final t = _motionDisabled ? 0.0 : Curves.easeInOut.transform(_kenBurns.value);
                  return Transform.scale(scale: 1.04 + 0.08 * t, child: FractionalTranslation(translation: Offset(-0.015 + 0.03 * t, 0), child: child));
                },
                child: RepaintBoundary(child: SizedBox.expand(child: EvArtwork(plan: slide.backdropPlan, overrideFit: BoxFit.cover, animateFade: false, showFallbackTitle: false))),
              ),
              _kBottomScrim,
              _kTopScrim,
              Positioned(
                key: const Key('ev_screensaver_caption'), left: scale.gutter, bottom: scale.rem(4.0),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: scale.vw(58).clamp(320.0, 960.0)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    if (slide.logo != null)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: scale.rem(24.0), maxHeight: scale.rem(6.5)),
                        child: Image(key: const Key('ev_screensaver_logo'), image: slide.logo!.image, fit: BoxFit.contain, alignment: Alignment.bottomLeft, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => titleOf(slide)),
                      )
                    else
                      titleOf(slide),
                    SizedBox(height: scale.rem(0.75)),
                    Text(
                      slide.caption?.trim().isNotEmpty == true ? slide.caption!.trim() : (slide.year != null ? '${slide.title} · ${slide.year}' : slide.title),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.font(1.125), color: _kWhite.withValues(alpha: 0.88)).copyWith(shadows: _kCapShadow),
                    ),
                  ]),
                ),
              ),
            ]),
          ))
        else ...[
          _kBottomScrim,
          Positioned(left: scale.gutter, bottom: scale.rem(4.0), child: Text('EmbyView', style: theme.displayStyle(scale.font(2.25), color: _kWhite.withValues(alpha: 0.86)).copyWith(shadows: _kCapShadow))),
        ],
        Positioned(
          key: const Key('ev_screensaver_clock'), right: scale.gutter, top: scale.rem(3.5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(time, style: theme.displayStyle(scale.font(5.5), color: _kWhite, height: 1.0).copyWith(fontWeight: FontWeight.w200, letterSpacing: -scale.rem(0.12), fontFeatures: const [FontFeature.tabularFigures()], shadows: _kClockShadow)),
            SizedBox(height: scale.rem(0.5)),
            Text(date, style: theme.bodyStyle(scale.font(1.25), color: _kWhite.withValues(alpha: 0.84)).copyWith(shadows: _kClockShadow)),
          ]),
        ),
      ]),
    );
  }
}

/// Top-level Mac screensaver host: reports mouse/key activity, syncs [IdleBlock.modal],
/// isolates slides per account, and consumes the first waking event cleanly.
class EvScreensaverHost extends StatefulWidget {
  const EvScreensaverHost({
    super.key, required this.services, required this.child, this.shell, this.immersion,
    this.modalBlocked = false, this.clock = DateTime.now, this.cycleDuration = EvDurations.heroCycle,
  });
  final EmbyViewServices services;
  final EvShellController? shell;
  final Immersion? immersion;
  final bool modalBlocked;
  final DateTime Function() clock;
  final Duration cycleDuration;
  final Widget child;
  @override
  State<EvScreensaverHost> createState() => _EvScreensaverHostState();
}

class _EvScreensaverHostState extends State<EvScreensaverHost> {
  IdleService? _boundIdle;
  StreamSubscription<IdleSnapshot>? _idleSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  bool _reportedModal = false, _isCurrentRoute = true, _saverActive = false;
  FocusNode? _preSaverFocus;
  LogicalKeyboardKey? _swallowKeyUp;
  Offset? _lastHoverPos;
  List<EvScreensaverSlide> _slides = const [];
  int _loadToken = 0;

  bool get _modalBlocked => widget.modalBlocked || (widget.shell?.hasModalBlock ?? false) || (widget.shell?.shortcutsOpen ?? false) || (!_isCurrentRoute && !EvPlayer.isOpening);

  @override
  void initState() {
    super.initState();
    widget.shell?..addListener(_syncModal)..modalBlockListenable.addListener(_syncModal);
    HardwareKeyboard.instance.addHandler(_onKey);
    _attach(widget.services);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cur = ModalRoute.of(context)?.isCurrent ?? true;
    if (cur != _isCurrentRoute) { _isCurrentRoute = cur; _syncModal(); }
  }

  @override
  void didUpdateWidget(EvScreensaverHost old) {
    super.didUpdateWidget(old);
    if (!identical(old.shell, widget.shell)) {
      old.shell?..removeListener(_syncModal)..modalBlockListenable.removeListener(_syncModal)..setScreensaverActive(false);
      widget.shell?..addListener(_syncModal)..modalBlockListenable.addListener(_syncModal)..setScreensaverActive(_saverActive);
    }
    if (old.services.sessionId != widget.services.sessionId || !identical(old.services.data, widget.services.data)) {
      _clearAccount(); _attach(widget.services);
    } else if (!identical(old.services, widget.services) || !identical(old.services.idle, widget.services.idle)) {
      _attach(widget.services);
    }
    _syncModal();
  }

  void _attach(EmbyViewServices svc) {
    unawaited(_idleSub?.cancel()); unawaited(_accountsSub?.cancel());
    _idleSub = _accountsSub = null;
    if (!identical(_boundIdle, svc.idle)) {
      if (_reportedModal) { _boundIdle?.setBlocked(IdleBlock.modal, false); _reportedModal = false; }
      _boundIdle = svc.idle;
    }
    _accountsSub = svc.accounts.changes.listen((s) {
      if (s.phase == AccountPhase.switching || s.phase == AccountPhase.signedOut || s.phase == AccountPhase.choosing ||
          (s.sessionId != null && widget.services.sessionId != null && s.sessionId != widget.services.sessionId)) { _clearAccount(); }
    });
    final idle = svc.idle;
    if (idle != null) { _idleSub = idle.changes.listen(_onIdle); _syncModal(); _onIdle(idle.snapshot); }
    else if (_saverActive) { _wake(notifyIdle: false); }
  }

  void _syncModal() {
    final next = _modalBlocked;
    if (next == _reportedModal) return;
    _reportedModal = next;
    _boundIdle?.setBlocked(IdleBlock.modal, next);
  }

  void _clearAccount() {
    ++_loadToken; _slides = const []; _preSaverFocus = null; _swallowKeyUp = null;
    if (_saverActive) { _saverActive = false; widget.shell?.setScreensaverActive(false); _rebuild(); }
  }

  void _rebuild() {
    if (!mounted) return;
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() {}); });
    } else {
      setState(() {});
    }
  }

  void _onIdle(IdleSnapshot snap) {
    if (!mounted) return;
    if (snap.isIdle && !_saverActive) {
      _preSaverFocus = FocusManager.instance.primaryFocus;
      _saverActive = true;
      widget.shell?.setScreensaverActive(true);
      unawaited(widget.immersion?.stopAll());
      _loadSlides(); _rebuild();
    } else if (!snap.isIdle && _saverActive) {
      _wake(notifyIdle: false);
    }
  }

  void _loadSlides() {
    final data = widget.services.data, sid = widget.services.sessionId;
    if (data == null) { _slides = const []; return; }
    final cached = widget.shell?.cachedHomeFor(sid, data);
    if (cached != null) { final built = evBuildScreensaverSlides(cached); if (built.isNotEmpty) { _slides = built; return; } }
    if (_slides.isNotEmpty) return;
    final token = ++_loadToken;
    unawaited(() async {
      try {
        final home = await data.home(seriesSort: widget.services.preferences.current.seriesSort);
        if (!mounted || token != _loadToken || widget.services.sessionId != sid || !identical(widget.services.data, data)) return;
        final built = evBuildScreensaverSlides(home);
        if (built.isNotEmpty) setState(() => _slides = built);
      } catch (_) {}
    }());
  }

  void _wake({bool notifyIdle = true, bool deferShellClear = false}) {
    if (!_saverActive) return;
    final restore = _preSaverFocus; _preSaverFocus = null; _saverActive = false;
    if (!deferShellClear) widget.shell?.setScreensaverActive(false);
    if (notifyIdle) widget.services.idle?.activity();
    _rebuild();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (deferShellClear && !_saverActive) widget.shell?.setScreensaverActive(false);
      if (restore != null && restore.context != null && restore.canRequestFocus) restore.requestFocus();
    });
  }

  bool _onKey(KeyEvent e) {
    if (!mounted || !_isCurrentRoute) return false;
    if (_swallowKeyUp != null && e is KeyUpEvent && e.logicalKey == _swallowKeyUp) { _swallowKeyUp = null; return true; }
    if (_saverActive) { if (e is KeyDownEvent || e is KeyRepeatEvent) { _swallowKeyUp = e.logicalKey; _wake(deferShellClear: true); } return true; }
    if (e is KeyDownEvent || e is KeyRepeatEvent) widget.services.idle?.activity();
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.shell?..removeListener(_syncModal)..modalBlockListenable.removeListener(_syncModal)..setScreensaverActive(false);
    if (_reportedModal) { _boundIdle?.setBlocked(IdleBlock.modal, false); _reportedModal = false; }
    unawaited(_idleSub?.cancel()); unawaited(_accountsSub?.cancel());
    super.dispose();
  }

  void _onPointer() => _saverActive ? _wake() : widget.services.idle?.activity();

  void _onHover(PointerHoverEvent e) {
    final prev = _lastHoverPos; _lastHoverPos = e.position;
    if (prev == null || (e.position - prev).distanceSquared > 0) _onPointer();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: _saverActive ? HitTestBehavior.opaque : HitTestBehavior.translucent,
    onPointerDown: (_) => _onPointer(), onPointerMove: (_) => _onPointer(),
    onPointerHover: _onHover, onPointerSignal: (_) => _onPointer(),
    onPointerPanZoomStart: (_) => _onPointer(), onPointerPanZoomUpdate: (_) => _onPointer(),
    child: Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: _saverActive, child: IgnorePointer(ignoring: _saverActive, child: TickerMode(enabled: !_saverActive, child: widget.child))),
      if (_saverActive)
        Positioned.fill(
          key: const Key('ev_screensaver_overlay'),
          child: _EvScreensaverView(slides: _slides, clock: widget.clock, cycleDuration: widget.cycleDuration),
        ),
    ]),
  );
}
