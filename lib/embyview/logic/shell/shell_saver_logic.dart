import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/idle.dart';
import '../../contracts/media.dart';
import '../../contracts/services.dart';
import '../home/home_logic.dart';

final class ShellSaverSlide {
  const ShellSaverSlide({
    required this.itemId,
    required this.title,
    required this.backdropPlan,
    this.logo,
    this.backdrop,
    this.year,
    this.caption,
  });
  final String itemId, title;
  final ArtworkPlan backdropPlan;
  final ArtworkRef? logo, backdrop;
  final int? year;
  final String? caption;

  String get displayCaption =>
      caption ?? (year == null ? title : '$title · $year');
}

final class ShellSaverState {
  ShellSaverState({
    List<ShellSaverSlide> slides = const [],
    this.index = 0,
    this.active = false,
    this.loading = false,
  }) : slides = List.unmodifiable(slides);

  final List<ShellSaverSlide> slides;
  final int index;
  final bool active, loading;
  ShellSaverSlide? get current => slides.isEmpty ? null : slides[index];

  ShellSaverState copyWith({
    List<ShellSaverSlide>? slides,
    int? index,
    bool? active,
    bool? loading,
  }) => ShellSaverState(
    slides: slides ?? this.slides,
    index: index ?? this.index,
    active: active ?? this.active,
    loading: loading ?? this.loading,
  );
}

/// One account's screensaver feed. [state] exposes active/loading, immutable
/// slides, current index and current slide. [updateFromHome] accepts the TV
/// live home feed; [load] prefers the same-session HomeCache and existing
/// slides before fetching home with the Mac's configured sort. Missing art or
/// a failed fetch leaves a blank/previous saver, not a connection error.
/// [advance] wraps the slide index on each UI-owned cycle tick; [wake],
/// [activity] and [setModalBlocked] forward to the shared IdleService.
/// Activation stops immersion previews; actual timers, clock, animation,
/// focus restoration and input consumption remain in the presentation.
final class ShellSaverLogic extends ChangeNotifier {
  ShellSaverLogic({required EmbyViewServices services, this.cache})
    : _services = services {
    _accountSub = services.accounts.changes.listen((_) {
      if (!_valid && !_disposed) {
        ++_token;
        _emit(ShellSaverState());
      }
    });
    final idle = services.idle;
    if (idle != null) {
      _idleSub = idle.changes.listen(_onIdle);
      _onIdle(idle.snapshot);
    }
  }

  final EmbyViewServices _services;
  final HomeCache? cache;
  late final StreamSubscription<AccountSnapshot> _accountSub;
  StreamSubscription<IdleSnapshot>? _idleSub;
  bool _disposed = false, _modalBlocked = false;
  int _token = 0;
  ShellSaverState _state = ShellSaverState();
  ShellSaverState get state => _state;

  bool get _valid =>
      !_disposed &&
      _services.signedIn &&
      _services.accounts.snapshot.phase == AccountPhase.signedIn &&
      _services.accounts.snapshot.sessionId == _services.sessionId;

  void _emit(ShellSaverState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  static ArtworkPlan _plan(MediaCard card) {
    final art = card.art;
    final source = art.stage.layers.isNotEmpty
        ? art.stage
        : art.backdrops.isNotEmpty
        ? ArtworkPlan(
            layers: [for (final b in art.backdrops) ArtworkLayer(source: b)],
            fallbackColor: art.stage.fallbackColor,
          )
        : art.landscape.layers.isNotEmpty
        ? art.landscape
        : art.stage;
    return ArtworkPlan(
      layers: List.unmodifiable([
        for (final layer in source.layers)
          ArtworkLayer(
            source: layer.source,
            fit: ArtworkFit.cover,
            blurred: layer.blurred,
          ),
      ]),
      fallbackColor: source.fallbackColor,
    );
  }

  static String _remaining(ResumeCard resume) {
    final duration = resume.duration ?? resume.card.duration;
    if (duration == null || duration <= Duration.zero) {
      return resume.position.inMinutes > 0
          ? '已看 ${resume.position.inMinutes} 分钟'
          : '';
    }
    final remaining = duration - resume.position;
    if (remaining <= Duration.zero) return '即将看完';
    final mins = (remaining.inSeconds / 60).ceil().clamp(1, 99999);
    final h = mins ~/ 60, m = mins % 60;
    return h == 0
        ? '剩 $m 分钟'
        : m == 0
        ? '剩 $h 小时'
        : '剩 $h 小时 ${m.toString().padLeft(2, '0')} 分';
  }

  static List<ShellSaverSlide> buildSlides(HomeData home) {
    final seen = <String>{}, slides = <ShellSaverSlide>[];
    void add(MediaCard card, [ResumeCard? resume]) {
      if (slides.length >= 24 || !seen.add(card.id)) return;
      final plan = _plan(card);
      if (plan.layers.isEmpty) return;
      final title = card.seriesName?.isNotEmpty == true
          ? card.seriesName!
          : card.title;
      String? caption;
      if (resume != null) {
        final s = card.seasonNumber,
            e = card.episodeNumber ?? resume.target.episodeNumber;
        final episode = e == null
            ? ''
            : s == null
            ? '第 $e 集'
            : '第 $s 季第 $e 集';
        final sub = [
          episode,
          _remaining(resume),
        ].where((p) => p.isNotEmpty).join(' · ');
        final year = card.year == null ? '' : ' · ${card.year}';
        caption = sub.isEmpty ? '$title$year' : '$title$year　$sub';
      }
      slides.add(
        ShellSaverSlide(
          itemId: card.id,
          title: title,
          backdropPlan: plan,
          logo: card.art.logo,
          year: card.year,
          caption: caption,
          backdrop: card.art.backdrops.firstOrNull ?? plan.layers.first.source,
        ),
      );
    }

    for (final resume in home.continueWatching) {
      add(resume.card, resume);
    }
    for (final rec in home.recommendations) {
      add(rec.card);
    }
    for (final shelf in [
      home.recentMovies,
      home.anime,
      home.series,
      home.documentaries,
      home.collections,
    ]) {
      for (final card in shelf?.items ?? const <MediaCard>[]) {
        add(card);
      }
      if (slides.length >= 24) break;
    }
    return List.unmodifiable(slides);
  }

  void _replace(List<ShellSaverSlide> slides) {
    _emit(
      state.copyWith(
        slides: slides,
        loading: false,
        index: state.index >= slides.length ? 0 : state.index,
      ),
    );
  }

  void updateFromHome(HomeData home) {
    if (!_valid) return;
    final slides = buildSlides(home);
    if (slides.isEmpty) return;
    ++_token;
    _replace(slides);
  }

  Future<void> load() async {
    if (!_valid) return;
    final cached = cache?.cachedHomeFor(_services);
    if (cached != null) {
      final slides = buildSlides(cached);
      if (slides.isNotEmpty) {
        ++_token;
        _replace(slides);
        return;
      }
    }
    // One fetch at a time: a second activation joins the one in flight.
    if (state.slides.isNotEmpty || state.loading) return;
    final token = ++_token;
    _emit(state.copyWith(loading: true));
    if (!_valid || token != _token) return;
    try {
      final home = await _services.data!.home(
        seriesSort: _services.preferences.current.seriesSort,
      );
      if (_valid && token == _token) _replace(buildSlides(home));
    } catch (_) {
      if (_valid && token == _token) _emit(state.copyWith(loading: false));
    }
  }

  void advance() {
    if (_valid && state.slides.length > 1) {
      _emit(state.copyWith(index: (state.index + 1) % state.slides.length));
    }
  }

  void _onIdle(IdleSnapshot idle) {
    if (!_valid) return;
    if (idle.isIdle && !state.active) {
      _emit(state.copyWith(active: true, index: 0));
      unawaited(_stopImmersion());
      unawaited(load());
    } else if (!idle.isIdle && state.active) {
      wake(notifyIdle: false);
    }
  }

  Future<void> _stopImmersion() async {
    try {
      await _services.immersion?.stop();
    } catch (_) {}
  }

  void wake({bool notifyIdle = true}) {
    if (_disposed || !state.active) return;
    _emit(state.copyWith(active: false, index: 0));
    if (notifyIdle) _services.idle?.activity();
  }

  void activity() {
    if (_disposed) return;
    if (state.active) {
      wake();
    } else {
      _services.idle?.activity();
    }
  }

  void setModalBlocked(bool blocked) {
    if (_disposed || blocked == _modalBlocked) return;
    _modalBlocked = blocked;
    _services.idle?.setBlocked(IdleBlock.modal, blocked);
  }

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    unawaited(_accountSub.cancel());
    unawaited(_idleSub?.cancel());
    if (_modalBlocked) _services.idle?.setBlocked(IdleBlock.modal, false);
    super.dispose();
  }
}
