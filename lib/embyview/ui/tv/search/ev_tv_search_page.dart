import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

class _SearchPersonEntry {
  const _SearchPersonEntry({required this.id, required this.name, this.role, this.character, this.avatar});
  final String id, name;
  final String? role, character;
  final ArtworkRef? avatar;
  String? get subtitle => (character?.trim().isNotEmpty == true) ? character!.trim() : role;
}

/// TV voice-first search page aligning with `.spec/mockups/tv.html` (`V.search`).
class EvTvSearchPage extends StatefulWidget {
  const EvTvSearchPage({super.key, this.route = const EvTvSearchRoute(), this.onOpenItem, this.onOpenPerson});

  final EvTvSearchRoute route;
  final ValueChanged<MediaCard>? onOpenItem;
  final void Function(String personId, {String? name, String? roleHint})? onOpenPerson;

  @override
  State<EvTvSearchPage> createState() => _EvTvSearchPageState();
}

class _EvTvSearchPageState extends State<EvTvSearchPage> {
  static const _waveWeights = [0.30, 0.64, 1.00, 0.72, 0.44, 0.86, 0.58, 0.26, 0.70, 0.40];
  static const _debounce = Duration(milliseconds: 220);

  late final TextEditingController _queryCtrl = TextEditingController(text: widget.route.initialQuery ?? '');
  final FocusNode _fieldFocus = FocusNode(debugLabel: 'ev_tv_search_field');
  final EvTvHorizontalRailController _mediaRail = EvTvHorizontalRailController();
  final EvTvHorizontalRailController _peopleRail = EvTvHorizontalRailController();
  final List<FocusNode> _recentNodes = [];

  EvTvScope? _scope;
  EmbyViewData? _boundData;
  String? _boundSessionId, _searchError, _landingError;
  VoiceInput? _boundVoice;
  StreamSubscription<VoiceSnapshot>? _voiceSub;
  Timer? _debounceTimer;
  SearchLanding? _landing;
  List<MediaCard> _mediaResults = const [];
  List<_SearchPersonEntry> _peopleResults = const [];
  ArtworkPlan? _backdrop;
  String _activeQuery = '';
  bool _searching = false, _loadingLanding = false, _wasSearchActive = true, _voiceListening = false;
  double _soundLevel = 0.0;
  int _searchGen = 0, _landingGen = 0;

  bool get _hasQuery => _activeQuery.isNotEmpty;
  bool get _isSearchRouteActive => mounted && (_scope?.nav.current is EvTvSearchRoute);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context), first = _scope == null;
    final switched = !first && (_boundSessionId != scope.services.sessionId || !identical(_boundData, scope.services.data));
    if (!identical(_scope?.nav, scope.nav)) { _scope?.nav.removeListener(_onNavChanged); scope.nav.addListener(_onNavChanged); }
    _scope = scope;
    _bindVoice(scope.services.voice);
    if (first || switched) {
      _boundSessionId = scope.services.sessionId;
      _boundData = scope.services.data;
      if (switched) {
        _debounceTimer?.cancel(); _searchGen++; _landingGen++; _queryCtrl.clear();
        _activeQuery = ''; _mediaResults = const []; _peopleResults = const []; _landing = null; _backdrop = null; _searchError = _landingError = null;
      }
      unawaited(_loadLanding());
      final initial = _queryCtrl.text.trim();
      if (initial.isNotEmpty) unawaited(_executeSearch(initial));
    }
  }

  void _bindVoice(VoiceInput? voice) {
    if (identical(_boundVoice, voice)) return;
    _cancelVoiceIfActive(_boundVoice);
    unawaited(_voiceSub?.cancel());
    _boundVoice = voice;
    if (voice == null) { _voiceListening = false; _soundLevel = 0.0; return; }
    _syncVoiceSnap(voice.snapshot, notify: false);
    _voiceSub = voice.changes.listen(_syncVoiceSnap);
  }

  void _syncVoiceSnap(VoiceSnapshot snap, {bool notify = true}) {
    final active = snap.phase == VoicePhase.listening || snap.phase == VoicePhase.finishing;
    final lv = active ? (snap.soundLevel ?? 0.35).clamp(0.0, 1.0) : 0.0;
    if (!notify) { _voiceListening = active; _soundLevel = lv; return; }
    if (mounted && (_voiceListening != active || (_soundLevel - lv).abs() > 0.02)) setState(() { _voiceListening = active; _soundLevel = lv; });
  }

  void _cancelVoiceIfActive([VoiceInput? target]) {
    final v = target ?? _boundVoice;
    if (v != null && (v.snapshot.phase == VoicePhase.listening || v.snapshot.phase == VoicePhase.finishing)) unawaited(v.cancel());
  }

  void _onNavChanged() {
    if (!mounted) return;
    final active = _isSearchRouteActive;
    if (_wasSearchActive && !active) _cancelVoiceIfActive();
    _wasSearchActive = active;
  }

  Future<void> _loadLanding() async {
    final data = _boundData;
    if (data == null) return;
    final gen = ++_landingGen;
    if (mounted) setState(() { _loadingLanding = true; _landingError = null; });
    try {
      final landing = await data.searchLanding(zoneId: widget.route.zoneId);
      if (!mounted || gen != _landingGen) return;
      _syncRecentNodes(landing.recentTerms.length);
      ArtworkPlan? bg = _backdrop;
      if (bg == null) {
        for (final s in landing.shelves) {
          for (final c in s.items) { final p = evTvBackdropPlan(c); if (p.layers.isNotEmpty) { bg = p; break; } }
          if (bg != null) break;
        }
      }
      setState(() { _landing = landing; _backdrop = bg; _loadingLanding = false; _landingError = null; });
    } catch (e) {
      if (mounted && gen == _landingGen) setState(() { _loadingLanding = false; _landingError = e is EmbyViewFailure ? e.reason : '无法加载最近搜索记录。'; });
    }
  }

  void _syncRecentNodes(int count) {
    while (_recentNodes.length < count) { _recentNodes.add(FocusNode(debugLabel: 'ev_tv_search_recent_${_recentNodes.length}')); }
    while (_recentNodes.length > count) { _recentNodes.removeLast().dispose(); }
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    final term = value.trim();
    if (term.isEmpty) {
      _searchGen++;
      setState(() { _activeQuery = ''; _mediaResults = const []; _peopleResults = const []; _searching = false; _searchError = null; });
      return;
    }
    _debounceTimer = Timer(_debounce, () => unawaited(_executeSearch(term, focusFirstResult: false)));
  }

  void _onQuerySubmitted(String value) {
    _debounceTimer?.cancel();
    final term = value.trim();
    if (term.isNotEmpty) {
      unawaited(_recordTerm(term));
      unawaited(_executeSearch(term, focusFirstResult: true));
    }
  }

  void _pickRecent(String term) {
    _cancelVoiceIfActive();
    _queryCtrl.value = TextEditingValue(text: term, selection: TextSelection.collapsed(offset: term.length));
    _onQuerySubmitted(term);
  }

  static bool _isPeopleGroup(SearchGroup g) {
    final id = g.libraryId.toLowerCase(), n = g.name.toLowerCase();
    return id == 'people' || id == 'person' || id == 'actors' || id == 'cast' ||
        n.contains('人物') || n.contains('演员') || n.contains('people') || n.contains('person');
  }

  Future<void> _executeSearch(String term, {bool focusFirstResult = true}) async {
    final data = _boundData;
    if (data == null) return;
    final gen = ++_searchGen;
    setState(() { _activeQuery = term; _searching = true; _searchError = null; });
    try {
      final res = await data.search(term, zoneId: widget.route.zoneId, offset: 0, limit: 24);
      if (!mounted || gen != _searchGen) return;
      final media = <MediaCard>[], seenMedia = <String>{}, people = <_SearchPersonEntry>[], seenPeople = <String>{};
      void addPerson(_SearchPersonEntry p) { if (seenPeople.add(p.id)) people.add(p); }

      if (res.bestMatch != null && seenMedia.add(res.bestMatch!.id)) media.add(res.bestMatch!);
      for (final g in res.groups) {
        if (_isPeopleGroup(g)) {
          for (final c in g.items) {
            final av = c.art.poster.layers.firstOrNull?.source ?? c.art.landscape.layers.firstOrNull?.source;
            addPerson(_SearchPersonEntry(id: c.id, name: c.title, role: c.rating ?? c.seriesName, character: c.overview, avatar: av));
          }
        } else {
          for (final c in g.items) { if (seenMedia.add(c.id)) media.add(c); }
        }
      }
      if (people.isEmpty && media.isNotEmpty) {
        final needle = term.toLowerCase(), matched = <_SearchPersonEntry>[], fallback = <_SearchPersonEntry>[];
        for (final card in media.take(3)) {
          try {
            final credits = await data.people(card.id);
            if (!mounted || gen != _searchGen) return;
            for (final cr in credits) {
              final entry = _SearchPersonEntry(id: cr.id, name: cr.name, role: cr.role, character: cr.character, avatar: cr.avatar);
              if (cr.name.toLowerCase().contains(needle)) { matched.add(entry); }
              else if (fallback.length < 10) { fallback.add(entry); }
            }
          } catch (_) {}
        }
        for (final p in [...matched, ...fallback]) { addPerson(p); if (people.length >= 12) break; }
      }

      final nextBg = media.isNotEmpty ? evTvBackdropPlan(media.first) : null;
      setState(() {
        _mediaResults = List.unmodifiable(media); _peopleResults = List.unmodifiable(people);
        if (nextBg != null && nextBg.layers.isNotEmpty) _backdrop = nextBg;
        _searching = false; _searchError = null;
      });
      if (focusFirstResult && _isSearchRouteActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _searchGen || !_isSearchRouteActive) return;
          if (_mediaResults.isNotEmpty) { _mediaRail.focusIndex(0); }
          else if (_peopleResults.isNotEmpty) { _peopleRail.focusIndex(0); }
        });
      }
    } catch (e) {
      if (mounted && gen == _searchGen) setState(() { _searching = false; _searchError = e is EmbyViewFailure ? e.reason : '搜索失败，请稍后重试。'; });
    }
  }

  Future<void> _recordTerm(String term) async {
    final data = _boundData;
    if (data == null || term.isEmpty) return;
    try { await data.recordSearchTerm(term); } catch (_) { /* History is best effort. */ }
  }

  void _openMedia(MediaCard card) {
    unawaited(_recordTerm(_activeQuery));
    _cancelVoiceIfActive();
    if (widget.onOpenItem != null) { widget.onOpenItem!(card); return; }
    final nav = _scope?.nav;
    if (nav == null) return;
    if (card.kind == MediaKind.episode && card.seriesId?.isNotEmpty == true) { nav.push(EvTvDetailRoute(card.seriesId!)); return; }
    nav.openCard(card);
  }

  void _openPerson(_SearchPersonEntry p) {
    unawaited(_recordTerm(_activeQuery));
    _cancelVoiceIfActive();
    if (widget.onOpenPerson != null) { widget.onOpenPerson!(p.id, name: p.name, roleHint: p.role); return; }
    _scope?.nav.push(EvTvPersonRoute(p.id, name: p.name, roleHint: p.role));
  }

  String _mediaSubtitle(MediaCard card) {
    final kindLabel = switch (card.kind) { MediaKind.movie => '电影', MediaKind.series => '剧集', MediaKind.episode => '单集', MediaKind.collection => '合集' };
    final parts = <String>[
      kindLabel,
      if (card.kind == MediaKind.collection && (card.childCount ?? 0) > 0) '${card.childCount} 部' else if (card.year != null) '${card.year}',
    ];
    final q = _activeQuery.trim();
    if (q.isNotEmpty && !card.title.toLowerCase().contains(q.toLowerCase()) && (card.overview?.toLowerCase().contains(q.toLowerCase()) ?? false)) {
      parts.add('简介提到「$q」');
    }
    return parts.join(' · ');
  }

  void _focusFirstContentBelowField() {
    if (_recentNodes.isNotEmpty && evTvFocusUsable(_recentNodes.first)) { _recentNodes.first.requestFocus(); return; }
    _focusFirstResultRow();
  }

  void _focusFirstResultRow() {
    if (_mediaResults.isNotEmpty) { _mediaRail.focusRemembered(); }
    else if (_peopleResults.isNotEmpty) { _peopleRail.focusRemembered(); }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel(); _cancelVoiceIfActive(); unawaited(_voiceSub?.cancel());
    _scope?.nav.removeListener(_onNavChanged);
    _queryCtrl.dispose(); _fieldFocus.dispose(); _mediaRail.dispose(); _peopleRail.dispose();
    for (final n in _recentNodes) { n.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final recent = _landing?.recentTerms ?? const <String>[], bg = theme.bg;
    return ColoredBox(
      key: const Key('ev_tv_search_page'), color: bg,
      child: Stack(fit: StackFit.expand, children: [
        if (_backdrop?.layers.isNotEmpty == true)
          RepaintBoundary(child: Stack(fit: StackFit.expand, children: [
            ClipRect(child: Transform.scale(
              scale: 1.08,
              child: EvTvArtwork(plan: _backdrop!, physicalWidthOverride: 64, overrideFit: BoxFit.cover, showFallbackTitle: false, deferDuringFastScroll: false),
            )),
            ColoredBox(color: bg.withValues(alpha: theme.isPaper ? 0.84 : 0.72)),
          ])),
        DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: const [0.0, 0.35, 0.72],
          colors: [bg, bg.withValues(alpha: 0.90), bg.withValues(alpha: 0.0)],
        ))),
        SingleChildScrollView(
          key: const Key('ev_tv_search_scroller'), padding: EdgeInsets.only(top: scale.dp(136), bottom: scale.dp(80)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _buildSearchBar(theme, scale, scope),
            if (recent.isNotEmpty) _buildRecentRow(theme, scale, scope, recent),
            SizedBox(height: scale.dp(recent.isNotEmpty ? 32 : 44)),
            _buildResultsArea(theme, scale, scope),
          ]),
        ),
      ]),
    );
  }

  Widget _buildSearchBar(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    final autoVoice = widget.route.initialQuery?.trim().isEmpty ?? true;
    final lv = math.max(0.25, _soundLevel);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: scale.safeHorizontal),
      child: Focus(
        skipTraversal: true,
        onKeyEvent: (_, e) {
          final a = EvTvGamepadMapper.resolveEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused());
          if (a == EvTvAction.up) { scope.requestTopBarFocus(); return KeyEventResult.handled; }
          if (a == EvTvAction.down) { _focusFirstContentBelowField(); return KeyEventResult.handled; }
          return KeyEventResult.ignored;
        },
        child: EvTvGlass(
          solid: true, borderRadius: BorderRadius.circular(scale.dp(24)), padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(10)),
          child: Row(children: [
            Expanded(child: EvTvVoiceTextField(
              key: const Key('ev_tv_search_voice_field'), voice: scope.services.voice, controller: _queryCtrl, focusNode: _fieldFocus,
              autofocus: true, autoStartVoice: autoVoice, hintText: '说出片名、剧集或演员名字',
              onChanged: _onQueryChanged, onSubmitted: _onQuerySubmitted, onActivity: scope.reportActivity,
            )),
            if (_voiceListening) ...[
              SizedBox(width: scale.dp(18)),
              SizedBox(key: const Key('ev_tv_search_waveform'), height: scale.dp(56), child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < _waveWeights.length; i++)
                  AnimatedContainer(
                    duration: EvDurations.fast, width: scale.dp(6),
                    height: scale.dp(56 * (_waveWeights[i] * (0.45 + 0.55 * lv)).clamp(0.18, 1.0)),
                    margin: EdgeInsets.only(left: i == 0 ? 0 : scale.dp(6)),
                    decoration: BoxDecoration(color: theme.brand, borderRadius: BorderRadius.circular(scale.dp(4))),
                  ),
              ])),
              SizedBox(width: scale.dp(12)),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildRecentRow(EvTheme theme, EvTvScale scale, EvTvScope scope, List<String> terms) {
    _syncRecentNodes(terms.length);
    return Padding(
      key: const Key('ev_tv_search_recent_row'),
      padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(24), scale.safeHorizontal, 0),
      child: Row(children: [
        Text('最近搜过', style: theme.bodyStyle(scale.auxFont(21), color: theme.ink3)),
        SizedBox(width: scale.dp(16)),
        Expanded(child: SingleChildScrollView(
          scrollDirection: Axis.horizontal, clipBehavior: Clip.none,
          child: Row(children: [
            for (var i = 0; i < terms.length; i++) ...[
              if (i > 0) SizedBox(width: scale.dp(12)),
              EvTvFocusable(
                key: Key('ev_tv_search_recent_$i'), kind: EvTvFocusKind.button, focusNode: _recentNodes[i],
                onActivity: scope.reportActivity, onSelect: () => _pickRecent(terms[i]), semanticLabel: terms[i],
                onKeyEvent: (_, e) {
                  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                  if (a == EvTvAction.left && i > 0) { _recentNodes[i - 1].requestFocus(); return KeyEventResult.handled; }
                  if (a == EvTvAction.right && i + 1 < terms.length) { _recentNodes[i + 1].requestFocus(); return KeyEventResult.handled; }
                  if (a == EvTvAction.up) { if (_fieldFocus.canRequestFocus) _fieldFocus.requestFocus(); return KeyEventResult.handled; }
                  if (a == EvTvAction.down) { _focusFirstResultRow(); return KeyEventResult.handled; }
                  return KeyEventResult.ignored;
                },
                builder: (_, focused) => AnimatedContainer(
                  duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(44), padding: EdgeInsets.symmetric(horizontal: scale.dp(18)), alignment: Alignment.center,
                  decoration: BoxDecoration(color: focused ? EvTvFocusStyle.invertedBg(theme) : theme.fill, borderRadius: BorderRadius.circular(999),
                    boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                  child: Text(terms[i], maxLines: 1, softWrap: false,
                    style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w500, color: focused ? EvTvFocusStyle.invertedFg(theme) : theme.ink2, height: 1.0)),
                ),
              ),
            ],
          ]),
        )),
      ]),
    );
  }

  Widget _buildResultsArea(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    if (_searching && _mediaResults.isEmpty && _peopleResults.isEmpty) {
      return Padding(key: const Key('ev_tv_search_loading'), padding: EdgeInsets.only(top: scale.dp(80)),
        child: Center(child: Text('正在搜索“$_activeQuery”…', style: theme.bodyStyle(scale.bodyFont(24), color: theme.ink3))));
    }
    if (_searchError != null && _mediaResults.isEmpty && _peopleResults.isEmpty) {
      return EvTvErrorCard(title: '搜索失败', description: _searchError!, onPrimaryAction: () => unawaited(_executeSearch(_activeQuery)));
    }
    if (!_hasQuery) {
      if (_loadingLanding && _landing == null) return const SizedBox.shrink();
      if (_landingError != null && _landing == null) {
        return EvTvErrorCard(title: '加载推荐失败', description: _landingError!, onPrimaryAction: () => unawaited(_loadLanding()));
      }
      final shelf = _landing?.shelves.where((s) => s.items.isNotEmpty).firstOrNull;
      return shelf == null ? const SizedBox.shrink() : _buildMediaRow(theme, scale, scope, title: shelf.title, count: shelf.items.length, items: shelf.items, keyPrefix: 'landing');
    }
    if (_mediaResults.isEmpty && _peopleResults.isEmpty) {
      return EvTvEmptyState(
        title: '没有找到“$_activeQuery”', description: '换个片名、原名或演员名字再说一次，或按 ▶ 用屏幕键盘输入。',
        actionLabel: '重新说话', onAction: () { if (_fieldFocus.canRequestFocus) _fieldFocus.requestFocus(); },
      );
    }
    return Column(key: const Key('ev_tv_search_results'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_mediaResults.isNotEmpty) _buildMediaRow(theme, scale, scope, title: '影片与剧集', count: _mediaResults.length, items: _mediaResults, keyPrefix: 'media'),
      if (_peopleResults.isNotEmpty) ...[if (_mediaResults.isNotEmpty) SizedBox(height: scale.dp(24)), _buildPeopleRow(theme, scale, scope)],
    ]);
  }

  Widget _buildMediaRow(EvTheme theme, EvTvScale scale, EvTvScope scope, {required String title, required int count, required List<MediaCard> items, required String keyPrefix}) => Column(
    key: Key('ev_tv_search_row_$keyPrefix'), crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: EdgeInsets.only(left: scale.safeHorizontal), child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(title, style: theme.shelfStyle(scale.displayFont(26), color: theme.ink)),
        SizedBox(width: scale.dp(14)),
        Text('$count 个结果', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
      ])),
      EvTvHorizontalRail(
        key: Key('ev_tv_search_rail_$keyPrefix'), controller: _mediaRail, itemCount: items.length, itemExtent: scale.dp(320), itemSpacing: scale.dp(32), height: scale.dp(310),
        onExitUp: () { if (_recentNodes.isNotEmpty && evTvFocusUsable(_recentNodes.first)) { _recentNodes.first.requestFocus(); } else if (_fieldFocus.canRequestFocus) { _fieldFocus.requestFocus(); } },
        onExitDown: _peopleResults.isNotEmpty ? () => _peopleRail.focusRemembered() : null,
        itemBuilder: (_, i, node, _) {
          final card = items[i];
          return EvTvCard.thumb(
            key: Key('ev_tv_search_${keyPrefix}_${card.id}'), artwork: card.art.landscape.layers.isNotEmpty ? card.art.landscape : card.art.poster,
            title: card.title, subtitle: _mediaSubtitle(card), watched: card.played == true, focusNode: node,
            onActivity: scope.reportActivity, onSelect: () => _openMedia(card),
            onPlay: () {
              final opener = scope.services.openPlayer;
              if (opener != null && (card.kind == MediaKind.movie || card.kind == MediaKind.episode)) { unawaited(opener(context, PlayTarget(itemId: card.id), art: card.art)); }
              else { _openMedia(card); }
            },
          );
        },
      ),
    ],
  );

  Widget _buildPeopleRow(EvTheme theme, EvTvScale scale, EvTvScope scope) => Column(
    key: const Key('ev_tv_search_row_people'), crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(padding: EdgeInsets.only(left: scale.safeHorizontal), child: Text('人物', style: theme.shelfStyle(scale.displayFont(26), color: theme.ink))),
      EvTvHorizontalRail(
        key: const Key('ev_tv_search_rail_people'), controller: _peopleRail, itemCount: _peopleResults.length, itemExtent: scale.dp(152), itemSpacing: scale.dp(32), height: scale.dp(260),
        onExitUp: () {
          if (_mediaResults.isNotEmpty) { _mediaRail.focusRemembered(); }
          else if (_recentNodes.isNotEmpty && evTvFocusUsable(_recentNodes.first)) { _recentNodes.first.requestFocus(); }
          else if (_fieldFocus.canRequestFocus) { _fieldFocus.requestFocus(); }
        },
        itemBuilder: (_, i, node, _) {
          final p = _peopleResults[i];
          return EvTvPersonCard(key: Key('ev_tv_search_person_${p.id}'), name: p.name, role: p.subtitle, avatar: p.avatar, focusNode: node, onActivity: scope.reportActivity, onSelect: () => _openPerson(p));
        },
      ),
    ],
  );
}
