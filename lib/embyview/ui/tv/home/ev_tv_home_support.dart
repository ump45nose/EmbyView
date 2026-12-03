import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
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

/// Formats continue-watching card subtitle (`第 2 季第 5 集 · 剩 31 分钟` or `剩 1 小时 08 分`).
String evTvFormatResumeSubtitle(ResumeCard resume) {
  final c = resume.card, s = c.seasonNumber, e = c.episodeNumber ?? resume.target.episodeNumber;
  final epPart = s != null && e != null ? '第 $s 季第 $e 集' : (e != null ? '第 $e 集' : '');
  final total = resume.duration ?? c.duration;
  var remPart = '';
  if (total != null && total > Duration.zero) {
    final rem = total - resume.position;
    remPart = rem > Duration.zero ? evTvFormatRemaining(rem) : '即将看完';
  } else if (resume.position.inMinutes > 0) {
    remPart = '已看 ${resume.position.inMinutes} 分钟';
  }
  return epPart.isNotEmpty && remPart.isNotEmpty ? '$epPart · $remPart' : (epPart.isNotEmpty ? epPart : remPart);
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
  List<EvTvSaverSlide> get slides => _slides;

  void updateFromHome(HomeData data) {
    final seen = <String>{}, out = <EvTvSaverSlide>[];
    void addCard(MediaCard card, {String? caption}) {
      if (!seen.add(card.id)) return;
      final plan = evTvBackdropPlan(card);
      if (plan.layers.isEmpty) return;
      out.add(EvTvSaverSlide(
        itemId: card.id, title: card.seriesName?.isNotEmpty == true ? card.seriesName! : card.title, year: card.year,
        caption: caption, backdropPlan: plan, backdrop: card.art.backdrops.firstOrNull ?? plan.layers.first.source, logo: card.art.logo,
      ));
    }
    for (final r in data.continueWatching) {
      final sub = evTvFormatResumeSubtitle(r), y = r.card.year != null ? ' · ${r.card.year}' : '';
      final t = r.card.seriesName?.isNotEmpty == true ? r.card.seriesName! : r.card.title;
      addCard(r.card, caption: sub.isNotEmpty ? '$t$y　$sub' : '$t$y');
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

  void clear() { if (_slides.isNotEmpty) { _slides = const []; notifyListeners(); } }
}

/// Tracks Home/Detail theme-music state for [EvTvShellSlots.themeCapsule].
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
    final nextPlaying = snap.theme == PreviewState.ready && !snap.themeMuted;
    if (_playing == nextPlaying && _muted == snap.themeMuted && (_hasTheme || snap.theme != PreviewState.ready)) return;
    if (snap.theme == PreviewState.idle) _hasTheme = false;
    _playing = nextPlaying; _muted = snap.themeMuted; notifyListeners();
  }

  void clear() {
    if (!_hasTheme && !_playing && _activeItemId == null) return;
    _hasTheme = false; _playing = false; _activeItemId = null; _activeTitle = null; notifyListeners();
  }

  Future<void> toggleMute(EmbyViewServices services) async {
    final imm = services.immersion;
    if (imm == null || !_hasTheme) return;
    _muted = !_muted; _playing = !_muted; notifyListeners();
    await imm.setThemeMuted(_muted);
  }

  /// Builds a live [EvTvThemeCapsule] suitable for [EvTvShellSlots.themeCapsule].
  Widget buildCapsule(BuildContext context, FocusNode focusNode) {
    final scope = EvTvScope.maybeOf(context);
    return ListenableBuilder(
      listenable: this,
      builder: (_, _) {
        final prefs = scope?.services.preferences;
        final prefOn = prefs == null || (prefs.current.themeMusic && prefs.current.browseBgmMode != BrowseBgmMode.off);
        return EvTvThemeCapsule(
          key: const Key('ev_tv_home_theme_capsule'),
          label: !prefOn ? '主题曲 · 关' : (_muted ? '已静音' : '主题曲'),
          playing: _hasTheme && _playing && !_muted && prefOn,
          focusNode: focusNode,
          onActivity: scope?.reportActivity,
          onPressed: scope == null ? null : () {
            if (_hasTheme && prefOn) { unawaited(toggleMute(scope.services)); }
            else if (prefs != null) {
              final next = !prefOn;
              unawaited(prefs.update(prefs.current.copyWith(themeMusic: next, browseBgmMode: next ? BrowseBgmMode.movieTheme : BrowseBgmMode.off)));
              if (!next) { clear(); unawaited(scope.services.immersion?.stop()); }
            }
          },
        );
      },
    );
  }
}
