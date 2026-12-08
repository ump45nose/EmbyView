import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

export 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart'
    show EvTvSpecChip, evTvBackdropPlan, evTvDisplayGenres, evTvFormatDuration, evTvFormatRemaining, evTvSpecChips;

/// Computes normalized resume progress in `[0, 1]`, or null if unknown.
double? evTvResumeProgress(ResumeCard resume) {
  final total = resume.duration ?? resume.card.duration;
  if (total == null || total <= Duration.zero) return null;
  if (resume.position <= Duration.zero) return 0.0;
  return (resume.position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// Computes integer percentage `[0, 100]` for the hero resume ring.
int evTvResumePercent(ResumeCard resume) => ((evTvResumeProgress(resume) ?? 0.0) * 100).round().clamp(0, 100);

/// Formats continue-watching subtitle (`第 2 季 · 第 5 集 · 剩 31 分钟` or `剩 41 分钟`).
String evTvFormatResumeSubtitle(ResumeCard resume) {
  final c = resume.card, s = c.seasonNumber, e = c.episodeNumber ?? resume.target.episodeNumber;
  final epPart = s != null && e != null ? '第 $s 季 · 第 $e 集' : (e != null ? '第 $e 集' : '');
  final remPart = _formatRemainingPart(resume);
  if (epPart.isNotEmpty && remPart.isNotEmpty) return '$epPart · $remPart';
  return epPart.isNotEmpty ? epPart : remPart;
}

/// Formats primary hero resume button labels (`继续第 9 集`, `· 剩 9 分钟` or `继续`, `· 剩 41 分钟`).
({String label, String secondary}) evTvFormatHeroResumeButton(ResumeCard resume) {
  final e = resume.card.episodeNumber ?? resume.target.episodeNumber;
  final rem = _formatRemainingPart(resume);
  return (label: e != null ? '继续第 $e 集' : '继续', secondary: rem.isNotEmpty ? '· $rem' : '');
}

String _formatRemainingPart(ResumeCard resume) {
  final total = resume.duration ?? resume.card.duration;
  if (total != null && total > Duration.zero) {
    final rem = total - resume.position;
    return rem > Duration.zero ? evTvFormatRemaining(rem) : '即将看完';
  }
  return resume.position.inMinutes > 0 ? '已看 ${resume.position.inMinutes} 分钟' : '';
}

/// Prioritizes candidates with real horizontal backdrops (and prefers those with overview),
/// falling back to the original order only when no candidate has a backdrop.
List<HomeRecommendation> _prioritizeHeroRecommendations(List<HomeRecommendation> candidates) {
  if (candidates.length <= 1) return candidates;
  final withBackdropAndOverview = <HomeRecommendation>[];
  final withBackdropOnly = <HomeRecommendation>[];
  final withoutBackdrop = <HomeRecommendation>[];
  for (final rec in candidates) {
    if (rec.card.art.backdrops.isNotEmpty) {
      if (rec.card.overview?.trim().isNotEmpty == true) {
        withBackdropAndOverview.add(rec);
      } else {
        withBackdropOnly.add(rec);
      }
    } else {
      withoutBackdrop.add(rec);
    }
  }
  if (withBackdropAndOverview.isEmpty && withBackdropOnly.isEmpty) {
    return candidates;
  }
  return [...withBackdropAndOverview, ...withBackdropOnly, ...withoutBackdrop];
}

List<HomeRecommendation> _collectHomeFallbackRecommendations(HomeData home, Map<String, ResumeCard> resumeById) {
  final out = <HomeRecommendation>[], seen = <String>{};
  for (final r in home.continueWatching) {
    if (seen.add(r.card.id)) {
      out.add(HomeRecommendation(card: r.card, reason: RecommendationReason.continueWatching, resume: r));
    }
  }
  for (final shelf in [home.recentMovies, home.anime, home.series, home.documentaries, home.collections]) {
    if (shelf == null) continue;
    for (final c in shelf.items) {
      if (seen.add(c.id)) {
        out.add(HomeRecommendation(card: c, reason: RecommendationReason.daily, resume: resumeById[c.id]));
      }
    }
  }
  return out;
}

List<HomeRecommendation> _collectZoneFallbackRecommendations(ZoneData data, Map<String, ResumeCard> resumeById) {
  final out = <HomeRecommendation>[], seen = <String>{};
  for (final r in data.continueWatching) {
    if (seen.add(r.card.id)) {
      out.add(HomeRecommendation(card: r.card, reason: RecommendationReason.continueWatching, resume: r));
    }
  }
  for (final shelf in [data.latest, data.highRated, ...data.genres]) {
    if (shelf == null) continue;
    for (final c in shelf.items) {
      if (seen.add(c.id)) {
        out.add(HomeRecommendation(card: c, reason: RecommendationReason.daily, resume: resumeById[c.id]));
      }
    }
  }
  return out;
}

/// Resolves Home hero recommendations, falling back to continueWatching / shelves when empty.
List<HomeRecommendation> evTvResolveHomeRecommendations(HomeData home) {
  final resumeById = {for (final r in home.continueWatching) r.card.id: r};
  if (home.recommendations.isNotEmpty) {
    final recs = [
      for (final rec in home.recommendations)
        rec.resume != null || resumeById[rec.card.id] == null
            ? rec
            : HomeRecommendation(card: rec.card, reason: RecommendationReason.continueWatching, resume: resumeById[rec.card.id]),
    ];
    if (recs.any((r) => r.card.art.backdrops.isNotEmpty)) {
      return _prioritizeHeroRecommendations(recs);
    }
    final fallbackWithBd = _collectHomeFallbackRecommendations(home, resumeById)
        .where((r) => r.card.art.backdrops.isNotEmpty)
        .toList();
    if (fallbackWithBd.isNotEmpty) {
      final seen = <String>{for (final r in fallbackWithBd) r.card.id};
      return _prioritizeHeroRecommendations([
        ...fallbackWithBd.take(5),
        for (final r in recs) if (seen.add(r.card.id)) r,
      ]);
    }
    return recs;
  }
  final candidates = _collectHomeFallbackRecommendations(home, resumeById);
  return _prioritizeHeroRecommendations(candidates).take(5).toList();
}

/// Resolves Zone hero recommendations matching desktop `EvZonePage._resolveRecommendations`.
List<HomeRecommendation> evTvResolveZoneRecommendations(ZoneData data) {
  final resumeById = {for (final r in data.continueWatching) r.card.id: r};
  if (data.recommendations.isNotEmpty) {
    final recs = [
      for (final rec in data.recommendations)
        rec.resume != null || resumeById[rec.card.id] == null
            ? rec
            : HomeRecommendation(card: rec.card, reason: RecommendationReason.continueWatching, resume: resumeById[rec.card.id]),
    ];
    if (recs.any((r) => r.card.art.backdrops.isNotEmpty)) {
      return _prioritizeHeroRecommendations(recs);
    }
    final fallbackWithBd = _collectZoneFallbackRecommendations(data, resumeById)
        .where((r) => r.card.art.backdrops.isNotEmpty)
        .toList();
    if (fallbackWithBd.isNotEmpty) {
      final seen = <String>{for (final r in fallbackWithBd) r.card.id};
      return _prioritizeHeroRecommendations([
        ...fallbackWithBd.take(5),
        for (final r in recs) if (seen.add(r.card.id)) r,
      ]);
    }
    return recs;
  }
  final candidates = _collectZoneFallbackRecommendations(data, resumeById);
  return _prioritizeHeroRecommendations(candidates).take(5).toList();
}

/// Shared navigation & playback actions for TV Home and Zone browse pages.
void evTvOpenBrowseDetail(EvTvScope? scope, MediaCard card, VoidCallback stopTheme) {
  stopTheme();
  final nav = scope?.nav;
  if (nav == null) return;
  if (card.kind == MediaKind.episode && card.seriesId?.isNotEmpty == true) {
    nav.push(EvTvDetailRoute(card.seriesId!));
    return;
  }
  nav.openCard(card);
}

void evTvOpenBrowseResume(BuildContext context, EvTvScope? scope, ResumeCard resume, VoidCallback stopTheme) {
  stopTheme();
  final opener = scope?.services.openPlayer;
  opener != null ? unawaited(opener(context, resume.target, art: resume.card.art)) : evTvOpenBrowseDetail(scope, resume.card, stopTheme);
}

void evTvOpenBrowseCardPlay(BuildContext context, EvTvScope? scope, MediaCard card, VoidCallback stopTheme) {
  final opener = scope?.services.openPlayer;
  if (opener != null && (card.kind == MediaKind.movie || card.kind == MediaKind.episode)) {
    stopTheme();
    unawaited(opener(context, PlayTarget(itemId: card.id), art: card.art));
    return;
  }
  evTvOpenBrowseDetail(scope, card, stopTheme);
}

void evTvOpenBrowseRecPlay(BuildContext context, EvTvScope? scope, HomeRecommendation rec, VoidCallback stopTheme) {
  if (rec.resume != null) {
    evTvOpenBrowseResume(context, scope, rec.resume!, stopTheme);
    return;
  }
  final opener = scope?.services.openPlayer;
  if (opener != null) {
    stopTheme();
    unawaited(opener(context, PlayTarget(itemId: rec.card.id), art: rec.card.art));
  } else {
    evTvOpenBrowseDetail(scope, rec.card, stopTheme);
  }
}

/// Screensaver slide sourced from Home's loaded cards.
@immutable
class EvTvSaverSlide {
  const EvTvSaverSlide({required this.itemId, required this.title, this.year, this.caption, required this.backdropPlan, this.backdrop, this.logo});
  final String itemId, title;
  final int? year;
  final String? caption;
  final ArtworkPlan backdropPlan;
  final ArtworkRef? backdrop, logo;
}

/// Observable feed of loaded backdrop/logo slides shared with the TV screensaver.
class EvTvSaverFeed extends ChangeNotifier {
  List<EvTvSaverSlide> _slides = const [];
  HomeData? _lastHome;
  List<EvTvSaverSlide> get slides => _slides;
  HomeData? get lastHome => _lastHome;

  void updateFromHome(HomeData data) {
    _lastHome = data;
    final seen = <String>{}, out = <EvTvSaverSlide>[];
    void addCard(MediaCard card, {String? caption}) {
      if (!seen.add(card.id)) return;
      final plan = evTvBackdropPlan(card);
      if (plan.layers.isEmpty) return;
      out.add(EvTvSaverSlide(
        itemId: card.id,
        title: card.seriesName?.isNotEmpty == true ? card.seriesName! : card.title,
        year: card.year,
        caption: caption,
        backdropPlan: plan,
        backdrop: card.art.backdrops.firstOrNull ?? plan.layers.first.source,
        logo: card.art.logo,
      ));
    }
    for (final r in data.continueWatching) {
      final c = r.card, s = c.seasonNumber, e = c.episodeNumber ?? r.target.episodeNumber;
      final epPart = s != null && e != null ? '第 $s 季第 $e 集' : (e != null ? '第 $e 集' : '');
      final remPart = _formatRemainingPart(r);
      final sub = epPart.isNotEmpty && remPart.isNotEmpty ? '$epPart · $remPart' : (epPart.isNotEmpty ? epPart : remPart);
      final y = c.year != null ? ' · ${c.year}' : '';
      final t = c.seriesName?.isNotEmpty == true ? c.seriesName! : c.title;
      addCard(c, caption: sub.isNotEmpty ? '$t$y　$sub' : '$t$y');
    }
    for (final rec in data.recommendations) { addCard(rec.card); }
    for (final s in [data.recentMovies, data.anime, data.series, data.documentaries, data.collections]) {
      if (s == null) continue;
      for (final c in s.items) { addCard(c); if (out.length >= 24) break; }
      if (out.length >= 24) break;
    }
    _slides = List<EvTvSaverSlide>.unmodifiable(out);
    notifyListeners();
  }

  void clear() {
    if (_slides.isNotEmpty || _lastHome != null) {
      _slides = const [];
      _lastHome = null;
      notifyListeners();
    }
  }
}

/// Display model for the hero bottom-right browse BGM capsule.
@immutable
class EvTvBrowseBgmState {
  const EvTvBrowseBgmState({required this.prefix, required this.title, required this.muted, required this.playing});
  final String prefix, title;
  final bool muted, playing;
  String get fullLabel => title.isNotEmpty ? '$prefix · $title' : prefix;
}

/// Tracks Home/Zone browse background music state and mute toggling.
class EvTvHomeThemeController extends ChangeNotifier {
  bool _hasTheme = false, _playing = false, _muted = false;
  String? _activeItemId, _activeTitle;

  bool get hasTheme => _hasTheme;
  bool get playing => _playing;
  bool get muted => _muted;
  String? get activeItemId => _activeItemId;
  String? get activeTitle => _activeTitle;

  void setPlaying({required String itemId, required String title, bool muted = false}) {
    _hasTheme = true; _playing = !muted; _muted = muted; _activeItemId = itemId; _activeTitle = title;
    notifyListeners();
  }

  void syncImmersion(ImmersionSnapshot snap) {
    final nextHasTheme = snap.theme == PreviewState.idle ? false : _hasTheme;
    final nextPlaying = snap.theme == PreviewState.ready && !snap.themeMuted;
    if (_hasTheme == nextHasTheme && _playing == nextPlaying && _muted == snap.themeMuted) return;
    _hasTheme = nextHasTheme;
    _playing = nextPlaying;
    _muted = snap.themeMuted;
    notifyListeners();
  }

  void clear() {
    if (!_hasTheme && !_playing && _activeItemId == null) return;
    _hasTheme = false; _playing = false; _activeItemId = null; _activeTitle = null;
    notifyListeners();
  }

  /// Resolves the 4-state BGM capsule display for the hero bottom-right slot.
  EvTvBrowseBgmState? resolveBgm(LocalPreferences prefs) {
    if (prefs.browseBgmMode == BrowseBgmMode.off) return null;
    if (prefs.browseBgmMode == BrowseBgmMode.preset) {
      final presetName = browseBgmPresetLabel(prefs.browseBgmPreset, customName: prefs.browseBgmCustomName);
      return EvTvBrowseBgmState(prefix: '背景音乐', title: presetName, muted: _muted, playing: !_muted);
    }
    if (!prefs.themeMusic || !_hasTheme) return null;
    return EvTvBrowseBgmState(prefix: '主题曲', title: _activeTitle ?? '', muted: _muted, playing: _playing && !_muted);
  }

  Future<void> toggleMute(EmbyViewServices services) async {
    final imm = services.immersion, prefs = services.preferences.current, mode = prefs.browseBgmMode;
    if (imm == null || mode == BrowseBgmMode.off) return;
    if (mode == BrowseBgmMode.movieTheme && (!prefs.themeMusic || (!_hasTheme && _activeItemId == null))) return;
    _muted = !_muted;
    _playing = (mode == BrowseBgmMode.preset || _hasTheme) && !_muted;
    notifyListeners();
    await imm.setThemeMuted(_muted);
  }

  /// Kept for [EvTvShellSlots.themeCapsule] compatibility; tv4 renders BGM inside the hero.
  Widget buildCapsule(BuildContext context, FocusNode focusNode) => const SizedBox.shrink();
}

/// Shared delayed theme-song driver used by both [EvTvHomePage] and [EvTvZonePage].
class EvTvBrowseThemeDriver {
  EvTvBrowseThemeDriver({
    required this.controller,
    required this.isActive,
    required this.scopeProvider,
    required this.resolveThemeSong,
  });
  final EvTvHomeThemeController controller;
  final bool Function() isActive;
  final EvTvScope? Function() scopeProvider;
  final Future<PreviewRef?> Function(String itemId) resolveThemeSong;

  Timer? _timer;
  int _reqToken = 0;
  MediaCard? activeCard;

  bool get _enabled {
    final s = scopeProvider();
    final p = s?.services.preferences.current;
    return p != null && p.themeMusic && p.browseBgmMode == BrowseBgmMode.movieTheme && s?.services.idle?.snapshot.isIdle != true;
  }

  void arm(MediaCard card, {required Duration delay}) {
    _reqToken++;
    activeCard = card;
    _timer?.cancel();
    _timer = null;
    if (!isActive() || !_enabled) return;
    _timer = Timer(delay, () => unawaited(_fetch(card)));
  }

  Future<void> _fetch(MediaCard card) async {
    final scope = scopeProvider(), imm = scope?.services.immersion;
    if (scope == null || imm == null || !isActive() || !_enabled || activeCard?.id != card.id) return;
    final token = ++_reqToken;
    try {
      final song = await resolveThemeSong(card.id);
      if (token != _reqToken || !isActive() || !_enabled) return;
      if (song == null) { controller.clear(); await imm.stop(); return; }
      await imm.playTheme(song);
      if (token == _reqToken && isActive()) {
        final title = card.seriesName?.isNotEmpty == true ? card.seriesName! : card.title;
        controller.setPlaying(itemId: card.id, title: title, muted: imm.snapshot.themeMuted);
      }
    } catch (_) {
      if (token == _reqToken) controller.clear();
    }
  }

  void stop() {
    _timer?.cancel(); _timer = null; _reqToken++;
    controller.clear();
    final imm = scopeProvider()?.services.immersion;
    if (imm != null) unawaited(imm.stop());
  }
}

/// Shelf header with 48du title, optional 32du subtitle, and optional focusable right action.
class EvTvBrowseShelfHeader extends StatelessWidget {
  const EvTvBrowseShelfHeader({
    super.key, required this.title, this.subtitle, this.moreLabel,
    this.moreKey, this.moreFocusNode, this.onMore, this.onMoreKeyEvent, this.onActivity,
  });

  final String title;
  final String? subtitle, moreLabel;
  final Key? moreKey;
  final FocusNode? moreFocusNode;
  final VoidCallback? onMore, onActivity;
  final FocusOnKeyEventCallback? onMoreKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Text(title, style: theme.shelfStyle(scale.type.title, color: theme.ink)),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          SizedBox(width: scale.dp(16)),
          Padding(padding: EdgeInsets.only(top: scale.dp(6)), child: Text(subtitle!, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink3))),
        ],
        const Spacer(),
        if (moreLabel != null && onMore != null)
          EvTvFocusable(
            key: moreKey, kind: EvTvFocusKind.button, focusNode: moreFocusNode,
            onSelect: onMore, onKeyEvent: onMoreKeyEvent, onActivity: onActivity, semanticLabel: moreLabel,
            builder: (_, focused) => AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out,
              padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(10)),
              decoration: BoxDecoration(
                color: focused ? tokens.focusBg : theme.fill, borderRadius: BorderRadius.circular(999),
                border: focused ? null : Border.all(color: theme.line),
                boxShadow: focused ? tokens.focusRing(scale) : null,
              ),
              child: Text(moreLabel!, maxLines: 1, softWrap: false,
                style: theme.bodyStyle(scale.type.body, fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: focused ? tokens.focusFg : theme.ink2, height: 1.0)),
            ),
          ),
      ]),
    );
  }
}

/// Library zone tile card: desaturated dark by default, lights up with zone color on focus.
class EvTvZoneTileCard extends StatelessWidget {
  const EvTvZoneTileCard({
    super.key, required this.zone, this.designWidth = 330, this.designHeight = 178,
    this.focusNode, this.onSelect, this.onFocusChange, this.onKeyEvent, this.onActivity,
  });

  final ZoneTile zone;
  final double designWidth, designHeight;
  final FocusNode? focusNode;
  final VoidCallback? onSelect, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  static const _greyscaleMatrix = ColorFilter.matrix(<double>[
    0.25, 0.50, 0.10, 0, -28,
    0.25, 0.50, 0.10, 0, -28,
    0.25, 0.50, 0.10, 0, -28,
    0,    0,    0,    1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final zoneColor = theme.zoneColor(zone.colorSlot);
    final w = scale.dp(designWidth), h = scale.dp(designHeight), radius = BorderRadius.circular(scale.dp(16));
    final countText = '${zone.total} ${zone.unit.isNotEmpty ? zone.unit : '部'}${zone.episodeTotal != null && zone.episodeTotal! > 0 ? ' · ${zone.episodeTotal} 集' : ''}';
    final artRef = zone.art ?? zone.representative?.art.backdrops.firstOrNull;
    final artPlan = artRef != null
        ? ArtworkPlan(layers: [ArtworkLayer(source: artRef, fit: ArtworkFit.cover)])
        : (zone.representative != null ? evTvBackdropPlan(zone.representative!, fallbackPoster: true) : const ArtworkPlan());

    return EvTvFocusable(
      kind: EvTvFocusKind.card, focusNode: focusNode, onSelect: onSelect,
      onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: zone.name,
      builder: (_, focused) {
        final artwork = artPlan.layers.isNotEmpty
            ? EvTvArtwork(plan: artPlan, width: w, height: h, designWidth: designWidth, overrideFit: BoxFit.cover, showFallbackTitle: false)
            : const ColoredBox(color: Color(0xFF141418));
        return Container(
          width: w, height: h,
          decoration: BoxDecoration(
            color: const Color(0xFF141418), borderRadius: radius, border: focused ? null : Border.all(color: theme.line),
            boxShadow: focused ? [...tokens.focusRing(scale), BoxShadow(color: zoneColor.withValues(alpha: 0.28), blurRadius: scale.dp(24))] : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(fit: StackFit.expand, children: [
              focused ? artwork : ColorFiltered(colorFilter: _greyscaleMatrix, child: artwork),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.centerLeft, end: Alignment.centerRight,
                colors: [
                  focused ? zoneColor.withValues(alpha: 0.62) : const Color.fromRGBO(12, 12, 16, 0.72),
                  focused ? zoneColor.withValues(alpha: 0.12) : const Color.fromRGBO(12, 12, 16, 0.34),
                ],
              ))),
              Positioned(right: scale.dp(18), top: scale.dp(16), child: EvIcon(EvIcons.byKey(zone.iconKey), size: scale.type.icon(scale.type.label),
                color: focused ? const Color(0xFFFFFFFF) : const Color.fromRGBO(255, 255, 255, 0.64))),
              Positioned(left: scale.dp(20), right: scale.dp(20), bottom: scale.dp(18), child: Column(
                mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(zone.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.shelfStyle(scale.type.label, color: const Color(0xFFFFFFFF))),
                  SizedBox(height: scale.dp(4)),
                  Text(countText, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux,
                    color: focused ? const Color.fromRGBO(255, 255, 255, 0.92) : const Color.fromRGBO(255, 255, 255, 0.68), height: 1.1)),
                ],
              )),
            ]),
          ),
        );
      },
    );
  }
}

/// Editorial feature spread card (`shortHighRated` / `uhdDolbyVision`) with tilted poster wall.
class EvTvFeatureSpreadCard extends StatelessWidget {
  const EvTvFeatureSpreadCard({
    super.key, required this.spread, required this.title, required this.accent,
    this.focusNode, this.onSelect, this.onFocusChange, this.onKeyEvent, this.onActivity,
  });

  final FeatureSpread spread;
  final String title;
  final Color accent;
  final FocusNode? focusNode;
  final VoidCallback? onSelect, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final radius = BorderRadius.circular(scale.dp(20)), posters = spread.posters.take(10).toList();
    final baseBg = theme.isPaper ? const Color(0xFFF3EFE6) : const Color(0xFF141418);
    final gutter = EvTvRowCardLayout.gutterForViewport(scale.viewport);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: EvTvFocusable(
        kind: EvTvFocusKind.button, focusNode: focusNode, enableScale: false,
        onSelect: onSelect, onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity, semanticLabel: title,
        builder: (_, focused) => AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(280),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight,
              colors: [Color.alphaBlend(accent.withValues(alpha: theme.isPaper ? 0.22 : 0.28), baseBg), theme.isPaper ? const Color(0xFFEBE6D9) : baseBg]),
            border: focused ? null : Border.all(color: theme.line),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(fit: StackFit.expand, children: [
              if (posters.isNotEmpty)
                Positioned(right: -scale.dp(24), top: -scale.dp(40), bottom: -scale.dp(40), width: scale.dp(960), child: IgnorePointer(
                  child: Transform.rotate(angle: -0.14, child: Wrap(spacing: scale.dp(14), runSpacing: scale.dp(14), children: [
                    for (final card in posters)
                      ClipRRect(borderRadius: BorderRadius.circular(scale.dp(10)), child: EvTvArtwork(
                        plan: card.art.poster, width: scale.dp(130), height: scale.dp(195), designWidth: 130, showFallbackTitle: false)),
                  ])),
                )),
              IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.centerLeft, end: Alignment.centerRight, stops: const [0.0, 0.42, 0.72],
                colors: [baseBg, baseBg.withValues(alpha: 0.88), baseBg.withValues(alpha: 0.0)],
              )))),
              Padding(padding: EdgeInsets.all(scale.dp(36)), child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                ConstrainedBox(constraints: BoxConstraints(maxWidth: scale.dp(660)),
                  child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.displayStyle(scale.display(52), color: theme.ink, height: 1.15))),
                SizedBox(height: scale.dp(16)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('看看这 ${spread.total} 部', style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: theme.ink)),
                  SizedBox(width: scale.dp(8)),
                  EvIcon(EvIcons.right, size: scale.type.marker(scale.type.body), color: theme.ink),
                ]),
              ])),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Stacked poster card for `BoxSet` / `合集` shelves, showing two offset back layers.
class EvTvCollectionStackCard extends StatelessWidget {
  const EvTvCollectionStackCard({
    super.key, required this.card, this.subtitle, this.designWidth = 200, this.designHeight = 300, this.focusNode,
    this.onSelect, this.onPlay, this.onFocusChange, this.onKeyEvent, this.onActivity,
  });

  final MediaCard card;
  final String? subtitle;
  final double designWidth, designHeight;
  final FocusNode? focusNode;
  final VoidCallback? onSelect, onPlay, onActivity;
  final ValueChanged<bool>? onFocusChange;
  final FocusOnKeyEventCallback? onKeyEvent;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final w = scale.dp(designWidth), h = scale.dp(designHeight), r = BorderRadius.circular(scale.dp(14));
    final back1 = theme.isPaper ? const Color(0xFFDAD6C8) : const Color(0xFF26262E);
    final back2 = theme.isPaper ? const Color(0xFFE5E2D6) : const Color(0xFF1D1D24);
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(left: scale.dp(16), right: scale.dp(16), top: -scale.dp(14), height: h * 0.92,
        child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: back2, borderRadius: r, border: Border.all(color: theme.line))))),
      Positioned(left: scale.dp(8), right: scale.dp(8), top: -scale.dp(7), height: h * 0.96,
        child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: back1, borderRadius: r, border: Border.all(color: theme.line))))),
      SizedBox(
        width: w,
        child: EvTvCard.poster(
          artwork: card.art.poster, title: card.title, subtitle: subtitle ?? (card.childCount != null ? '${card.childCount} 部' : null),
          designWidth: designWidth, designHeight: designHeight,
          watched: card.played == true, focusNode: focusNode, onSelect: onSelect, onPlay: onPlay,
          onFocusChange: onFocusChange, onKeyEvent: onKeyEvent, onActivity: onActivity,
        ),
      ),
    ]);
  }
}

/// Loading skeleton matching TV browse hero + shelf proportions.
class EvTvBrowseSkeleton extends StatelessWidget {
  const EvTvBrowseSkeleton({super.key, this.landscapeFirst = true});
  final bool landscapeFirst;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), block = theme.fill2;
    final rowLayout = EvTvRowCardLayout.of(scale, landscapeFirst ? EvTvRowCardKind.landscape : EvTvRowCardKind.poster);
    final w = rowLayout.cardWidth, h = rowLayout.cardHeight, count = rowLayout.fullCount + 1;
    return ColoredBox(
      color: theme.bg,
      child: Padding(
        padding: EdgeInsets.fromLTRB(rowLayout.gutter, scale.dp(240), rowLayout.gutter, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: scale.dp(460), height: scale.dp(88), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(12)))),
          SizedBox(height: scale.dp(24)),
          Container(width: scale.dp(680), height: scale.dp(32), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(8)))),
          SizedBox(height: scale.dp(14)),
          Container(width: scale.dp(540), height: scale.dp(32), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(8)))),
          SizedBox(height: scale.dp(32)),
          Row(children: [
            Container(width: scale.dp(240), height: scale.dp(68), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(999))),
            SizedBox(width: scale.dp(18)),
            Container(width: scale.dp(140), height: scale.dp(68), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(999))),
          ]),
          SizedBox(height: scale.dp(100)),
          Container(width: scale.dp(220), height: scale.dp(34), decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(8)))),
          SizedBox(height: scale.dp(20)),
          Expanded(child: ClipRect(child: OverflowBox(alignment: Alignment.topLeft, maxWidth: double.infinity, maxHeight: double.infinity, child: Row(children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) SizedBox(width: rowLayout.gap),
              Container(width: w, height: h, decoration: BoxDecoration(color: block, borderRadius: BorderRadius.circular(scale.dp(14)))),
            ],
          ])))),
        ]),
      ),
    );
  }
}

/// Circular progress ring used inside the hero Continue Watching pill.
class EvTvProgressRing extends StatelessWidget {
  const EvTvProgressRing({
    super.key, required this.progress, required this.percentText,
    this.diameterDu = 60, this.color = const Color(0xFFFFFFFF), this.trackColor = const Color.fromRGBO(255, 255, 255, 0.24),
  });

  final double progress, diameterDu;
  final String percentText;
  final Color color, trackColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), d = scale.dp(diameterDu);
    return SizedBox(
      width: d, height: d,
      child: CustomPaint(
        painter: _RingPainter(progress: progress.clamp(0.0, 1.0), color: color, trackColor: trackColor, strokeWidth: scale.dp(3.5)),
        child: Center(child: Text(percentText, maxLines: 1, softWrap: false,
          style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF), height: 1.0)
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]))),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color, required this.trackColor, required this.strokeWidth});
  final double progress, strokeWidth;
  final Color color, trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2), r = math.max(1.0, math.min(size.width, size.height) / 2 - strokeWidth / 2);
    canvas.drawCircle(c, r, Paint()..color = trackColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth);
    if (progress > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * progress, false,
        Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = strokeWidth..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.trackColor != trackColor || old.strokeWidth != strokeWidth;
}
