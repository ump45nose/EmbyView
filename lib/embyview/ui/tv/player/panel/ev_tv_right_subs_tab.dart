import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

const _kTabular = [FontFeature.tabularFigures()];
const _kPaperClearMuted = Color(0xFF66655F);
const _kPaperBorder = Color(0xFFE8E6DC);
const _kPaperSubFill = Color(0xFFF0EEE6);
const _kPaperOlive = Color(0xFF5F7346);
const _kPaperError = Color(0xFFB5532F);
const _kCinemaError = Color(0xFFFF8E80);
const _kCinemaOk = Color(0xFF8FF0D2);
const _kWhite = Color(0xFFFFFFFF);
const _kClear = Color(0x00000000);
Color _w(double a) => Color.fromRGBO(255, 255, 255, a);

/// Shared NAS subtitle save status label for TV subtitle menus and right panel.
String evTvSubtitleSaveLabel(SubtitleSaveState s) =>
    const {
      SubtitleSaveState.saved: '已存 NAS',
      SubtitleSaveState.saving: '保存中…',
      SubtitleSaveState.failed: '保存失败',
    }[s] ??
    '';

/// Pure UI-layer subtitle format label without importing internal subtitle parser models.
String evTvSubtitleFormatLabel(String? raw) =>
    switch (raw?.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '') ?? '') {
      '' => '',
      'subrip' => 'SRT',
      'webvtt' => 'VTT',
      'hdmv_pgs_subtitle' || 'pgssub' || 'pgs' || 'sup' => 'PGS',
      'dvd_subtitle' || 'dvdsub' => 'VOBSUB',
      final v => v.toUpperCase(),
    };

Widget _txt(
  EvTheme theme, double size, String text, {
  required Color color, FontWeight weight = FontWeight.w400, double? height,
  int? maxLines = 1, bool softWrap = true, bool ellipsis = false, bool tabular = false, Key? key, TextAlign? align,
}) {
  var st = theme.bodyStyle(size, fontWeight: weight, color: color, height: height);
  if (tabular) st = st.copyWith(fontFeatures: _kTabular);
  return Text(text, key: key, maxLines: maxLines, softWrap: softWrap,
      overflow: ellipsis ? TextOverflow.ellipsis : null, textAlign: align, style: st);
}

Widget _pill(
  EvTheme theme, EvTvScale scale, {
  required double height, required double hPad, required Color bg, required Color fg, required String label,
  Border? border, EvIconData? icon, double iconGap = 6, double radius = 999,
}) => Container(
  height: scale.dp(height),
  padding: EdgeInsets.symmetric(horizontal: scale.dp(hPad)),
  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius >= 999 ? 999 : scale.dp(radius)), border: border),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      if (icon != null) ...[EvIcon(icon, size: scale.type.icon(scale.type.aux), color: fg, forcePaper: false), SizedBox(width: scale.dp(iconGap))],
      _txt(theme, scale.type.aux, label, color: fg, weight: FontWeight.w600, height: 1.05, softWrap: false),
    ],
  ),
);

enum _LowerTab { dialogue, search }
const Object _kKeep = Object();

@immutable
class _OnlineSearchState {
  const _OnlineSearchState({this.searching = false, this.groups = const [], this.filter, this.error, this.loadingCandidateId});
  final bool searching;
  final List<SubtitleSearchGroup> groups;
  final SubtitleSource? filter;
  final String? error;
  final String? loadingCandidateId;

  _OnlineSearchState copyWith({
    bool? searching, List<SubtitleSearchGroup>? groups, Object? filter = _kKeep, Object? error = _kKeep, Object? loadingCandidateId = _kKeep,
  }) => _OnlineSearchState(
    searching: searching ?? this.searching,
    groups: groups ?? this.groups,
    filter: identical(filter, _kKeep) ? this.filter : filter as SubtitleSource?,
    error: identical(error, _kKeep) ? this.error : error as String?,
    loadingCandidateId: identical(loadingCandidateId, _kKeep) ? this.loadingCandidateId : loadingCandidateId as String?,
  );
}

class _TrackRowNodes {
  _TrackRowNodes(String id)
    : main = FocusNode(debugLabel: 'ev_tv_rsub_main_$id'),
      retry = FocusNode(debugLabel: 'ev_tv_rsub_retry_$id'),
      overlay = FocusNode(debugLabel: 'ev_tv_rsub_ovl_$id');
  final FocusNode main, retry, overlay;
  void dispose() { main.dispose(); retry.dispose(); overlay.dispose(); }
}

/// Right-panel `字幕` tab: whole-row track list with always-visible secondary
/// overlay buttons, AI translation status card (strictly separating `AiRun` from
/// `SubtitleTrackState.save`), and lower `对白 | 在线搜索` segmented view.
class EvTvRightSubsTab extends StatefulWidget {
  const EvTvRightSubsTab({super.key, required this.controller, required this.focusSearch, required this.onExitUp, required this.onBack});

  final EvTvPlayerController controller;
  final bool focusSearch;
  final VoidCallback onExitUp, onBack;

  @override
  State<EvTvRightSubsTab> createState() => EvTvRightSubsTabState();
}

class EvTvRightSubsTabState extends State<EvTvRightSubsTab> {
  final _scrollCtrl = ScrollController();
  final _aiCardKey = GlobalKey();
  final _searchBarKey = GlobalKey();
  final _queryCtrl = TextEditingController();

  final _aiActionFocus = FocusNode(debugLabel: 'ev_tv_right_ai_action');
  final _lowerDlgFocus = FocusNode(debugLabel: 'ev_tv_right_lower_dlg');
  final _lowerSearchFocus = FocusNode(debugLabel: 'ev_tv_right_lower_search');
  final _voiceBtnFocus = FocusNode(debugLabel: 'ev_tv_right_subs_voice_btn');
  final _inputFocus = FocusNode(debugLabel: 'ev_tv_right_subs_input');
  final _clearBtnFocus = FocusNode(debugLabel: 'ev_tv_right_subs_clear_btn');

  final Map<String, _TrackRowNodes> _trackNodes = {};
  final List<FocusNode> _cueNodes = [], _chipNodes = [], _hitNodes = [];
  final List<SubtitleCue> _liveCues = [];
  final Set<String> _liveCueKeys = {};
  final _searchState = ValueNotifier<_OnlineSearchState>(const _OnlineSearchState());
  late _LowerTab _lowerTab;
  bool _autoSearched = false, _initialFocusApplied = false, _suppressVoiceEnsureVisible = false, _pendingSearchAnchorScroll = false, _voiceListening = false, _translateBusy = false;
  String _itemId = '';
  String? _liveTrackId, _translateError;
  int _searchToken = 0, _lastWindowStart = 0, _lastLocalCur = 0;
  int? _frozenWindowStart;
  AiRun? _lastAiRun;
  StreamSubscription<VoiceSnapshot>? _voiceSub;
  int? _voiceRev;

  @override
  void initState() {
    super.initState();
    _lowerTab = widget.focusSearch ? _LowerTab.search : _LowerTab.dialogue;
    final snap = widget.controller.snapshot.value;
    _itemId = snap.target.itemId;
    _liveTrackId = snap.selectedSubtitleId;
    _lastAiRun = widget.controller.subtitleSnapshot.value?.ai;
    _recordLiveCue(snap);
    widget.controller.snapshot.addListener(_onPlaybackSnapshot);
    widget.controller.subtitleSnapshot.addListener(_onSubtitleSnapshot);
    _queryCtrl.text = _defaultQuery();
    if (_lowerTab == _LowerTab.search) _ensureAutoSearch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _initialFocusApplied) return;
      _initialFocusApplied = true;
      widget.focusSearch ? _jumpToVoiceSearch() : focusFirst();
    });
  }

  void _resetForItem(PlaybackSnapshot snap) {
    _itemId = snap.target.itemId;
    _liveTrackId = snap.selectedSubtitleId;
    _liveCues.clear();
    _liveCueKeys.clear();
    _frozenWindowStart = null;
    _lastWindowStart = 0;
    _lastLocalCur = 0;
    _searchToken++;
    _autoSearched = false;
    _searchState.value = const _OnlineSearchState();
    _queryCtrl.text = _defaultQuery();
    if (_translateBusy || _translateError != null) {
      _translateBusy = false;
      _translateError = null;
      if (mounted) setState(() {});
    }
  }

  void _recordLiveCue(PlaybackSnapshot snap) {
    final live = snap.liveNativeSubtitle;
    if (live == null || live.isBitmap) return;
    final text = live.primaryText?.trim() ?? '';
    if (text.isEmpty) return;
    final key = '${live.start.inMilliseconds}\u0000$text';
    if (!_liveCueKeys.add(key)) return;
    _liveCues.add(SubtitleCue(
      id: live.id.isNotEmpty ? live.id : 'live_${live.start.inMilliseconds}',
      start: live.start,
      end: live.end,
      text: text,
    ));
    _liveCues.sort((a, b) => a.start.compareTo(b.start));
    if (_liveCues.length > 200) {
      final removed = _liveCues.removeAt(0);
      _liveCueKeys.remove('${removed.start.inMilliseconds}\u0000${removed.text}');
    }
  }

  void _onPlaybackSnapshot() {
    if (!mounted) return;
    final snap = widget.controller.snapshot.value;
    if (snap.target.itemId != _itemId) {
      _resetForItem(snap);
    } else if (snap.selectedSubtitleId != _liveTrackId) {
      _liveTrackId = snap.selectedSubtitleId;
      _liveCues.clear();
      _liveCueKeys.clear();
      _frozenWindowStart = null;
    }
    _recordLiveCue(snap);
  }

  void _onSubtitleSnapshot() {
    if (!mounted) return;
    final ai = widget.controller.subtitleSnapshot.value?.ai;
    if (ai != _lastAiRun) {
      _lastAiRun = ai;
      if (ai != null && (_translateBusy || _translateError != null)) {
        setState(() {
          _translateBusy = false;
          _translateError = null;
        });
      }
    }
  }

  @override
  void didUpdateWidget(EvTvRightSubsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.snapshot.removeListener(_onPlaybackSnapshot);
      oldWidget.controller.subtitleSnapshot.removeListener(_onSubtitleSnapshot);
      widget.controller.snapshot.addListener(_onPlaybackSnapshot);
      widget.controller.subtitleSnapshot.addListener(_onSubtitleSnapshot);
    }
    final snap = widget.controller.snapshot.value;
    if (snap.target.itemId != _itemId) {
      _resetForItem(snap);
      _recordLiveCue(snap);
    }
    if (widget.focusSearch && !oldWidget.focusSearch) {
      if (_lowerTab != _LowerTab.search) setState(() => _lowerTab = _LowerTab.search);
      _ensureAutoSearch();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpToVoiceSearch();
      });
    } else if (!widget.focusSearch && oldWidget.focusSearch) {
      if (_lowerTab != _LowerTab.dialogue) setState(() => _lowerTab = _LowerTab.dialogue);
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusFirst();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.snapshot.removeListener(_onPlaybackSnapshot);
    widget.controller.subtitleSnapshot.removeListener(_onSubtitleSnapshot);
    _cancelVoice(sendCancel: _voiceListening);
    _scrollCtrl.dispose();
    _queryCtrl.dispose();
    _searchState.dispose();
    for (final n in [_aiActionFocus, _lowerDlgFocus, _lowerSearchFocus, _voiceBtnFocus, _inputFocus, _clearBtnFocus, ..._cueNodes, ..._chipNodes, ..._hitNodes]) {
      n.dispose();
    }
    for (final n in _trackNodes.values) { n.dispose(); }
    super.dispose();
  }

  void _focus(FocusNode? node) { if (evTvFocusUsable(node)) node!.requestFocus(); }

  /// Focuses the first/active subtitle track row (used when pressing `↓` from the top tab).
  void focusFirst() {
    final selId = widget.controller.metaSnapshot.value.selectedSubtitleId;
    final key = (selId != null && selId.isNotEmpty && _trackNodes.containsKey(selId)) ? selId : '__off__';
    _focus(_trackNodes[key]?.main ?? _trackNodes['__off__']?.main);
  }

  void _scrollAiCardToTop() {
    final anchorCtx = _aiCardKey.currentContext ?? _searchBarKey.currentContext;
    if (anchorCtx != null) {
      unawaited(Scrollable.ensureVisible(anchorCtx, alignment: 0.0, duration: const Duration(milliseconds: 160), curve: EvCurves.out));
    }
  }

  void _jumpToVoiceSearch() {
    _pendingSearchAnchorScroll = true;
    _scrollAiCardToTop();
    _suppressVoiceEnsureVisible = true;
    _focus(_voiceBtnFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _suppressVoiceEnsureVisible = false);
  }

  void _ensureVisibleFor(FocusNode node, {bool preferTop = false}) {
    if (identical(node, _voiceBtnFocus) && _suppressVoiceEnsureVisible) return;
    final ctx = node.context;
    if (ctx == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ctx.mounted) return;
      if (preferTop && _scrollCtrl.hasClients) {
        final ro = ctx.findRenderObject();
        final vp = ro != null ? RenderAbstractViewport.maybeOf(ro) : null;
        if (ro != null && vp != null && vp.getOffsetToReveal(ro, 1.0).offset <= 0.0) {
          if (_scrollCtrl.offset > 0.0) {
            unawaited(_scrollCtrl.animateTo(0.0, duration: const Duration(milliseconds: 140), curve: EvCurves.out));
          }
          return;
        }
      }
      unawaited(Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 140),
          curve: EvCurves.out, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd));
    });
  }

  _TrackRowNodes _nodesForTrack(String id) => _trackNodes.putIfAbsent(id, () => _TrackRowNodes(id));

  String _defaultQuery() {
    final snap = widget.controller.snapshot.value;
    final item = snap.item;
    final title = item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId;
    final ep = item?.kind == MediaKind.movie ? null : (item?.episodeNumber ?? snap.target.episodeNumber);
    if (item?.kind == MediaKind.episode || ep != null) {
      final name = item?.seriesName?.trim().isNotEmpty == true ? item!.seriesName!.trim() : title;
      if (ep == null) return name;
      final s = item?.seasonNumber != null ? 'S${item!.seasonNumber.toString().padLeft(2, '0')}' : '';
      return '$name ${s}E${ep.toString().padLeft(2, '0')}';
    }
    return item?.year != null ? '$title ${item!.year}' : title;
  }

  void _ensureAutoSearch() {
    if (_autoSearched) return;
    _autoSearched = true;
    unawaited(_runSearch(''));
  }

  Future<void> _runSearch(String raw) async {
    final panel = widget.controller.subtitlePanel;
    if (panel == null) {
      _searchState.value = const _OnlineSearchState(error: '当前无法搜索在线字幕');
      return;
    }
    final tok = ++_searchToken;
    final q = raw.trim();
    _searchState.value = _searchState.value.copyWith(searching: true, error: null);
    try {
      final groups = await panel.search(q.isEmpty ? null : q);
      if (mounted && tok == _searchToken) {
        _searchState.value = _searchState.value.copyWith(searching: false, groups: groups, error: null);
        if (_pendingSearchAnchorScroll) {
          _pendingSearchAnchorScroll = false;
          WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _scrollAiCardToTop(); });
        }
      }
    } catch (e) {
      if (mounted && tok == _searchToken) {
        _searchState.value = _searchState.value.copyWith(
          searching: false,
          error: e is EmbyViewFailure ? e.reason : '搜索在线字幕失败',
        );
      }
    }
  }

  Future<void> _useCandidate(SubtitleCandidate cand) async {
    final panel = widget.controller.subtitlePanel;
    if (panel == null) return;
    _searchState.value = _searchState.value.copyWith(loadingCandidateId: cand.id);
    try {
      await panel.useCandidate(cand);
      if (mounted) _searchState.value = _searchState.value.copyWith(loadingCandidateId: null);
    } catch (e) {
      if (mounted) _searchState.value = _searchState.value.copyWith(loadingCandidateId: null);
      widget.controller.showToast(e is EmbyViewFailure ? e.reason : '加载在线字幕失败', icon: EvIcons.warn);
    }
  }

  void _cancelVoice({bool sendCancel = false}) {
    unawaited(_voiceSub?.cancel());
    _voiceSub = null;
    _voiceRev = null;
    if (_voiceListening && mounted) {
      setState(() => _voiceListening = false);
    } else {
      _voiceListening = false;
    }
    if (sendCancel) unawaited(widget.controller.services?.voice?.cancel().catchError((_) {}));
  }

  Future<void> _triggerVoiceSearch() async {
    widget.controller.reportActivity();
    final voice = widget.controller.services?.voice;
    if (_voiceListening) {
      unawaited(voice?.stop().catchError((_) {}));
      return;
    }
    if (voice == null) {
      _focus(_inputFocus);
      widget.controller.showToast('当前设备无语音识别，请直接输入关键词', icon: EvIcons.info);
      return;
    }
    _cancelVoice();
    setState(() => _voiceListening = true);
    _voiceSub = voice.changes.listen(_onVoiceSnapshot);
    try {
      await voice.start();
      if (mounted && _voiceListening) _onVoiceSnapshot(voice.snapshot);
    } catch (e) {
      _cancelVoice();
      _focus(_inputFocus);
      widget.controller.showToast(
        e is EmbyViewFailure ? e.reason : '无法启动语音输入，请使用键盘输入',
        icon: EvIcons.warn,
      );
    }
  }

  void _onVoiceSnapshot(VoiceSnapshot snap) {
    if (!mounted || !_voiceListening) return;
    _voiceRev ??= snap.revision;
    if (snap.revision < _voiceRev!) return;
    _voiceRev = snap.revision;
    if (snap.phase == VoicePhase.completed) {
      final text = (snap.finalText ?? snap.partialText).trim();
      _cancelVoice();
      if (text.isNotEmpty) {
        _queryCtrl
          ..text = text
          ..selection = TextSelection.collapsed(offset: text.length);
        unawaited(_runSearch(text));
      }
    } else if (snap.phase == VoicePhase.failed) {
      _cancelVoice();
      _focus(_inputFocus);
      final msg = snap.failure?.reason.trim() ?? '';
      widget.controller.showToast(msg.isNotEmpty ? msg : '未能识别语音，已切到输入框', icon: EvIcons.warn);
    }
  }

  static bool _isBitmapFormat(String? format) {
    final f = format?.trim().toLowerCase() ?? '';
    return f.isNotEmpty &&
        (f == 'sup' || f == 'dvd_subtitle' || f == 'dvb_subtitle' ||
            f.contains('pgs') || f.contains('dvdsub') || f.contains('vobsub') || f.contains('dvbsub'));
  }

  static List<PlaybackTrack> _mergedTracks(PlaybackSnapshot snap, SubtitleSnapshot? sub) {
    final seen = <String>{};
    final out = <PlaybackTrack>[];
    for (final tr in snap.subtitleTracks) {
      if (seen.add(tr.id)) out.add(tr);
    }
    for (final st in sub?.tracks ?? const <SubtitleTrackState>[]) {
      if (!seen.add(st.trackId)) continue;
      final src = switch (st.origin) {
        SubtitleOrigin.embedded => PlaybackTrackSource.embedded,
        SubtitleOrigin.embyExternal => PlaybackTrackSource.embyExternal,
        SubtitleOrigin.nas => PlaybackTrackSource.nas,
        SubtitleOrigin.online => PlaybackTrackSource.online,
        SubtitleOrigin.ai => PlaybackTrackSource.ai,
      };
      final ai = st.origin == SubtitleOrigin.ai;
      out.add(PlaybackTrack(id: st.trackId, name: ai ? 'AI 中字' : '字幕轨', source: src, language: ai ? 'zh' : null));
    }
    return out;
  }

  static PlaybackTrack? _pickForeignTextTrack(PlaybackSnapshot snap) {
    bool isForeign(PlaybackTrack t) {
      if (t.source == PlaybackTrackSource.ai || _isBitmapFormat(t.format)) return false;
      final code = evTrackLanguage(t.language, t.name).code;
      return code != 'zh' && code != 'yue';
    }
    final selId = snap.selectedSubtitleId;
    PlaybackTrack? embeddedSelected;
    if (selId != null) {
      for (final t in snap.subtitleTracks) {
        if (t.id == selId && isForeign(t)) {
          if (t.source != PlaybackTrackSource.embedded) return t;
          embeddedSelected = t;
        }
      }
    }
    for (final t in snap.subtitleTracks) {
      if (isForeign(t) && t.source != PlaybackTrackSource.embedded) return t;
    }
    if (embeddedSelected != null) return embeddedSelected;
    for (final t in snap.subtitleTracks) {
      if (isForeign(t)) return t;
    }
    return null;
  }

  static SubtitleTrackState? _findAiTrackState(SubtitleSnapshot? sub) {
    for (final st in sub?.tracks ?? const <SubtitleTrackState>[]) {
      if (st.origin == SubtitleOrigin.ai) return st;
    }
    return null;
  }

  static String _sourceLabel(PlaybackTrackSource s) => const {
    PlaybackTrackSource.embedded: '内嵌',
    PlaybackTrackSource.embyExternal: '外挂',
    PlaybackTrackSource.nas: 'NAS 同目录',
    PlaybackTrackSource.online: '在线',
    PlaybackTrackSource.ai: 'AI 翻译',
  }[s]!;

  static String _trackTitle(PlaybackTrack tr) {
    if (tr.source == PlaybackTrackSource.ai) return 'AI 中字';
    final name = tr.name.trim();
    if (name.contains('双语') || name.toLowerCase().contains('bilingual')) return '中英双语';
    final lang = evTrackLanguage(tr.language, name);
    if (lang.code == 'zh') {
      return lang.title == '简体中文' ? '中文（简体）' : (lang.title == '繁体中文' ? '中文（繁体）' : '中文');
    }
    if (lang.code == 'en') return '英语';
    return (lang.code != null && lang.title.isNotEmpty) ? lang.title : (name.isNotEmpty ? name : '未知字幕');
  }

  static String _srcName(SubtitleSource s) => const {
    SubtitleSource.xunlei: '迅雷', SubtitleSource.assrt: '射手',
    SubtitleSource.openSubtitles: 'OpenSubtitles', SubtitleSource.anime: '字幕组',
  }[s]!;

  static String _srcInitial(SubtitleSource s) => const {
    SubtitleSource.xunlei: '迅', SubtitleSource.assrt: '射',
    SubtitleSource.openSubtitles: 'O', SubtitleSource.anime: '字',
  }[s]!;

  static (Color, Color) _srcColors(SubtitleSource s, bool isPaper) => switch (s) {
    SubtitleSource.xunlei => isPaper ? (const Color(0x222B6CB0), const Color(0xFF2B6CB0)) : (const Color(0x3D4096FF), const Color(0xFF9CC8FF)),
    SubtitleSource.assrt => isPaper ? (const Color(0x22B5532F), _kPaperError) : (const Color(0x38FFAA50), const Color(0xFFFFC98F)),
    SubtitleSource.openSubtitles => isPaper ? (const Color(0x225F7346), _kPaperOlive) : (const Color(0x3378DC78), const Color(0xFFA6EBA6)),
    SubtitleSource.anime => isPaper ? (const Color(0x229E4468), const Color(0xFF9E4468)) : (const Color(0x38FF6E96), const Color(0xFFFFADC4)),
  };

  static bool _canShowOverlayButton(PlaybackTrack tr, PlaybackSnapshot snap) =>
      tr.supportsSecondarySubtitle && tr.id != snap.selectedSubtitleId &&
      ((snap.selectedSubtitleId?.isNotEmpty ?? false) || snap.secondarySubtitleId == tr.id);

  void _runAsync(Future<void> Function() task, String fallbackMsg) {
    widget.controller.reportActivity();
    unawaited(task().catchError((Object e) => widget.controller.showToast(e is EmbyViewFailure ? e.reason : fallbackMsg, icon: EvIcons.warn)));
  }

  void _selectTrack(String? id) => _runAsync(() => widget.controller.session.selectSubtitle(id), '切换字幕失败');
  void _selectSecondary(String? id) => _runAsync(() => widget.controller.session.selectSecondarySubtitle(id), '设置副字幕失败');
  void _retrySave(String id) { final p = widget.controller.subtitlePanel; if (p != null) _runAsync(() => p.retrySave(id), '重试保存失败'); }
  Future<void> _startTranslate(String id) async {
    final p = widget.controller.subtitlePanel;
    if (p == null) return;
    widget.controller.reportActivity();
    final hadFocus = _aiActionFocus.hasFocus;
    setState(() {
      _translateBusy = true;
      _translateError = null;
    });
    try {
      await p.translate(id);
    } catch (e) {
      final msg = e is EmbyViewFailure ? e.reason : '发起 AI 翻译失败';
      if (!mounted) return;
      setState(() {
        _translateBusy = false;
        _translateError = msg;
      });
      if (hadFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focus(_aiActionFocus);
        });
      }
    }
  }

  void _cancelAi() {
    if (_translateBusy && mounted) setState(() => _translateBusy = false);
    final p = widget.controller.subtitlePanel;
    if (p != null) _runAsync(p.cancelAi, '取消 AI 翻译失败');
  }

  bool _hasAiButton(AiRun? ai, SubtitleTrackState? aiTrack, PlaybackTrack? foreign) {
    if (widget.controller.subtitlePanel == null) return false;
    if (_translateBusy) return true;
    if (_translateError != null) return foreign != null;
    return switch (ai?.state) {
      null || AiRunState.cancelled || AiRunState.failed => foreign != null,
      AiRunState.preparing || AiRunState.generating || AiRunState.catchingUp => true,
      AiRunState.completed => aiTrack?.save == SubtitleSaveState.failed,
    };
  }

  FocusNode get _activeLowerSegNode => _lowerTab == _LowerTab.search ? _lowerSearchFocus : _lowerDlgFocus;

  KeyEventResult _handleKey(
    KeyEvent e, {VoidCallback? onLeft, VoidCallback? onRight, VoidCallback? onUp, VoidCallback? onDown, VoidCallback? onBack}
  ) => switch (EvTvGamepadMapper.resolveEvent(e, allowRepeat: true)) {
    EvTvAction.left => () { onLeft?.call(); return KeyEventResult.handled; }(),
    EvTvAction.right => () { onRight?.call(); return KeyEventResult.handled; }(),
    EvTvAction.up => () { onUp?.call(); return KeyEventResult.handled; }(),
    EvTvAction.down => () { onDown?.call(); return KeyEventResult.handled; }(),
    EvTvAction.back => () { (onBack ?? widget.onBack)(); return KeyEventResult.handled; }(),
    _ => KeyEventResult.ignored,
  };

  Widget _focusable({
    Key? key, EvTvFocusKind kind = EvTvFocusKind.button, required FocusNode focusNode,
    required String semanticLabel, required VoidCallback onSelect, required FocusOnKeyEventCallback onKeyEvent,
    ValueChanged<bool>? onFocusChange,
    required Widget Function(BuildContext, bool) builder,
  }) => EvTvFocusable(
    key: key, kind: kind, enableScale: false, focusNode: focusNode, semanticLabel: semanticLabel,
    onActivity: widget.controller.reportActivity,
    onFocusChange: (f) {
      if (f) _ensureVisibleFor(focusNode);
      onFocusChange?.call(f);
    },
    onSelect: onSelect, onKeyEvent: onKeyEvent, builder: builder,
  );

  Widget _sectionHeader(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, String title, {
    String? trailing, Key? trailingKey, double topPad = 22,
  }) {
    final fg = tokens.isPaper ? tokens.inkMuted : _w(0.55);
    return Padding(
      padding: EdgeInsets.fromLTRB(scale.dp(6), scale.dp(topPad), scale.dp(6), scale.dp(10)),
      child: Row(
        children: [
          Expanded(child: _txt(theme, scale.type.aux, title, color: fg, weight: FontWeight.w600, height: 1.15, ellipsis: true)),
          if (trailing != null && trailing.isNotEmpty) ...[
            SizedBox(width: scale.dp(10)),
            _txt(theme, scale.type.aux, trailing, key: trailingKey, color: fg, weight: FontWeight.w500, height: 1.15, softWrap: false),
          ],
        ],
      ),
    );
  }

  Widget _buildTrackList(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale,
    PlaybackSnapshot snap, List<PlaybackTrack> tracks,
    Map<String, SubtitleTrackState> stateById, bool hasAiBtn,
  ) {
    final isPaper = tokens.isPaper;
    final rowIds = ['__off__', for (final t in tracks) t.id];
    for (final id in rowIds) { _nodesForTrack(id); }

    void focusRow(int idx) => _focus(_nodesForTrack(rowIds[idx]).main);
    void focusBelow() => _focus(hasAiBtn && evTvFocusUsable(_aiActionFocus) ? _aiActionFocus : _activeLowerSegNode);
    KeyEventResult rowKey(int rowIdx, List<FocusNode> horiz, int colIdx, KeyEvent e) => _handleKey(
      e,
      onLeft: () { if (colIdx > 0) _focus(horiz[colIdx - 1]); },
      onRight: () { if (colIdx + 1 < horiz.length) _focus(horiz[colIdx + 1]); },
      onUp: () => rowIdx == 0 ? widget.onExitUp() : focusRow(rowIdx - 1),
      onDown: () => rowIdx + 1 < rowIds.length ? focusRow(rowIdx + 1) : focusBelow(),
    );

    final offNodes = _nodesForTrack('__off__');
    return Container(
      key: const Key('ev_tv_right_sub_tracks'),
      padding: EdgeInsets.all(scale.dp(6)),
      decoration: BoxDecoration(
        color: isPaper ? _kWhite : _w(0.05),
        borderRadius: BorderRadius.circular(scale.dp(24)),
        border: Border.all(color: isPaper ? _kPaperBorder : _w(0.07)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WholeRowTrackItem(
            rowKey: const Key('ev_tv_right_sub_row_off'),
            mainKey: const Key('ev_tv_right_sub_off'),
            mainFocus: offNodes.main,
            selected: snap.selectedSubtitleId == null || snap.selectedSubtitleId!.isEmpty,
            icon: EvIcons.ccOff,
            badgeKind: _TrackBadgeKind.off,
            title: '关闭字幕',
            onSelectMain: () => _selectTrack(null),
            onMainKeyEvent: (_, e) => rowKey(0, [offNodes.main], 0, e),
            onFocused: () => _ensureVisibleFor(offNodes.main, preferTop: true),
            onActivity: widget.controller.reportActivity,
          ),
          for (var i = 0; i < tracks.length; i++) () {
            final tr = tracks[i];
            final st = stateById[tr.id];
            final rowIdx = i + 1;
            final nodes = _nodesForTrack(tr.id);
            final isPrimary = snap.selectedSubtitleId == tr.id;
            final isSecondary = snap.secondarySubtitleId == tr.id;
            final isAi = tr.source == PlaybackTrackSource.ai || st?.origin == SubtitleOrigin.ai;
            final isNas = !isAi && (tr.source == PlaybackTrackSource.nas ||
                tr.source == PlaybackTrackSource.online ||
                tr.source == PlaybackTrackSource.embyExternal ||
                st?.origin == SubtitleOrigin.nas ||
                st?.origin == SubtitleOrigin.online ||
                st?.origin == SubtitleOrigin.embyExternal);
            final showRetry = st?.save == SubtitleSaveState.failed && widget.controller.subtitlePanel != null;
            final showOverlay = _canShowOverlayButton(tr, snap);
            final horiz = [nodes.main, if (showRetry) nodes.retry, if (showOverlay) nodes.overlay];
            final retryCol = showRetry ? 1 : -1;
            final overlayCol = showOverlay ? (showRetry ? 2 : 1) : -1;
            final saveText = st != null ? evTvSubtitleSaveLabel(st.save) : '';
            final metaParts = [_sourceLabel(tr.source), if (tr.isForced) '强制', ...tr.qualifiers, if (saveText.isNotEmpty) saveText];

            return _WholeRowTrackItem(
              rowKey: Key('ev_tv_right_sub_row_${tr.id}'), mainKey: Key('ev_tv_right_sub_track_${tr.id}'),
              mainFocus: nodes.main, selected: isPrimary,
              icon: isAi ? EvIcons.aisub : (isNas ? EvIcons.folder : EvIcons.cc),
              badgeKind: isAi ? _TrackBadgeKind.ai : (isNas ? _TrackBadgeKind.nas : _TrackBadgeKind.embedded),
              title: _trackTitle(tr), formatLabel: evTvSubtitleFormatLabel(tr.format), metaText: metaParts.join(' · '),
              roleLabel: isPrimary ? '主' : (isSecondary ? '副' : null),
              roleKey: isPrimary ? Key('ev_tv_right_sub_role_primary_${tr.id}')
                  : (isSecondary ? Key('ev_tv_right_sub_role_secondary_${tr.id}') : null),
              onSelectMain: () => _selectTrack(tr.id), onMainKeyEvent: (_, e) => rowKey(rowIdx, horiz, 0, e),
              onFocused: () => _ensureVisibleFor(nodes.main, preferTop: true), onActivity: widget.controller.reportActivity,
              retryAction: showRetry
                  ? _TrackActionSpec(key: Key('ev_tv_right_sub_retry_${tr.id}'), focusNode: nodes.retry, label: '重试', danger: true,
                      onSelect: () => _retrySave(tr.id), onKeyEvent: (_, e) => rowKey(rowIdx, horiz, retryCol, e),
                      onFocused: () => _ensureVisibleFor(nodes.retry, preferTop: true))
                  : null,
              overlayAction: showOverlay
                  ? _TrackActionSpec(key: Key('ev_tv_right_sub_overlay_${tr.id}'), focusNode: nodes.overlay,
                      label: isSecondary ? '取消叠加' : '叠加', onSelect: () => _selectSecondary(isSecondary ? null : tr.id),
                      onKeyEvent: (_, e) => rowKey(rowIdx, horiz, overlayCol, e), onFocused: () => _ensureVisibleFor(nodes.overlay, preferTop: true))
                  : null,
            );
          }(),
        ],
      ),
    );
  }

  Widget _buildAiCard(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale,
    PlaybackSnapshot metaSnap, SubtitleSnapshot? sub,
    PlaybackTrack? foreign, SubtitleTrackState? aiTrack, int trackCount,
  ) {
    final ai = sub?.ai;
    final state = _translateBusy
        ? AiRunState.preparing
        : (_translateError != null ? AiRunState.failed : ai?.state);
    final isPaper = tokens.isPaper;
    final foreignLang = foreign == null ? '外语' : () {
      final l = evTrackLanguage(foreign.language, foreign.name);
      return l.code == 'en' ? 'English' : (l.code != null && l.title.isNotEmpty ? l.title : foreign.name);
    }();
    final foreignFmt = foreign != null ? evTvSubtitleFormatLabel(foreign.format) : '';
    final idleSub = foreign != null
        ? '$foreignLang${foreignFmt.isNotEmpty ? '（$foreignFmt）' : ''} → 简体中文 · 保存至 NAS 同目录'
        : '当前片源无外语文本字幕轨，可使用下方在线搜索';
    final isSaveFailed = state == AiRunState.completed && aiTrack?.save == SubtitleSaveState.failed;
    final isSaving = state == AiRunState.completed && aiTrack?.save == SubtitleSaveState.saving;

    final (badge, subtitle, tone, showPulse) = switch (state) {
      null => (foreign != null ? '可翻译' : '无外语轨', idleSub, _BadgeTone.neutral, false),
      AiRunState.preparing => ('准备中', '正在读取外语字幕并请求翻译…', _BadgeTone.neutral, true),
      AiRunState.generating => (
        '翻译中',
        ai?.coverageEnd != null ? '已译到 ${evFormatPlayerTime(ai!.coverageEnd!)} · 自动写回 NAS' : '正在翻译外语字幕 · 自动写回 NAS',
        _BadgeTone.active,
        true,
      ),
      AiRunState.catchingUp => ('追赶中', '正在翻译当前播放片段…', _BadgeTone.neutral, true),
      AiRunState.cancelled => ('已取消', '翻译已取消，可随时重新发起', _BadgeTone.neutral, false),
      AiRunState.failed => ('翻译中断', '网关返回错误，已译片段已保留', _BadgeTone.error, false),
      AiRunState.completed => isSaveFailed
          ? ('保存失败', aiTrack?.failure?.reason.trim().isNotEmpty == true ? aiTrack!.failure!.reason.trim() : '翻译已完成，但保存至 NAS 同目录失败', _BadgeTone.error, false)
          : isSaving
          ? ('保存中…', '翻译已完成，正在保存至 NAS 同目录…', _BadgeTone.neutral, true)
          : (
              '已存 NAS',
              ai?.coverageStart != null && ai?.coverageEnd != null
                  ? '已覆盖 ${evFormatPlayerTime(ai!.coverageStart!)} – ${evFormatPlayerTime(ai.coverageEnd!)} · 多端自动带出'
                  : '本集已翻译完成 · 多端自动带出',
              _BadgeTone.active,
              false,
            ),
    };

    final showLane = ai != null && (state == AiRunState.preparing || state == AiRunState.generating ||
        state == AiRunState.catchingUp || state == AiRunState.completed);
    final (badgeBg, badgeFg) = switch (tone) {
      _BadgeTone.active => isPaper ? (const Color(0x285F7346), _kPaperOlive) : (const Color(0x2E5FE0C0), _kCinemaOk),
      _BadgeTone.error => isPaper ? (const Color(0x24B5532F), _kPaperError) : (const Color(0x2EFF6E6E), _kCinemaError),
      _BadgeTone.neutral => isPaper ? (_kPaperSubFill, tokens.inkMuted) : (_w(0.12), _w(0.80)),
    };

    KeyEventResult aiBtnKey(KeyEvent e) => _handleKey(
      e,
      onUp: () {
        final lastId = trackCount > 0 ? metaSnap.subtitleTracks.lastOrNull?.id : null;
        _focus((lastId != null ? _trackNodes[lastId]?.main : null) ?? _trackNodes['__off__']?.main);
      },
      onDown: () => _focus(_activeLowerSegNode),
    );

    Widget? actionBtn;
    if (widget.controller.subtitlePanel != null) {
      if (state == null && foreign != null) {
        actionBtn = _buildPanelButton(theme, tokens, scale, key: const Key('ev_tv_right_ai_start_btn'),
            icon: EvIcons.lang, label: '翻译外语字幕为中文', primary: true,
            onSelect: () => unawaited(_startTranslate(foreign.id)), onKeyEvent: (_, e) => aiBtnKey(e));
      } else if (state == AiRunState.preparing || state == AiRunState.generating || state == AiRunState.catchingUp) {
        actionBtn = _buildPanelButton(theme, tokens, scale, key: const Key('ev_tv_right_ai_cancel_btn'),
            icon: EvIcons.x, label: '取消翻译', primary: false, onSelect: _cancelAi, onKeyEvent: (_, e) => aiBtnKey(e));
      } else if ((state == AiRunState.cancelled || state == AiRunState.failed) && foreign != null) {
        actionBtn = _buildPanelButton(theme, tokens, scale, key: const Key('ev_tv_right_ai_start_btn'),
            icon: EvIcons.refresh, label: '重新翻译', primary: true,
            onSelect: () => unawaited(_startTranslate(foreign.id)), onKeyEvent: (_, e) => aiBtnKey(e));
      } else if (isSaveFailed && aiTrack != null) {
        actionBtn = _buildPanelButton(theme, tokens, scale, key: const Key('ev_tv_right_ai_retry_save_btn'),
            icon: EvIcons.retry, label: '重试保存', primary: true,
            onSelect: () => _retrySave(aiTrack.trackId), onKeyEvent: (_, e) => aiBtnKey(e));
      }
    }

    return KeyedSubtree(
      key: _aiCardKey,
      child: Container(
        key: const Key('ev_tv_right_ai_card'),
        padding: EdgeInsets.all(scale.dp(22)),
        decoration: BoxDecoration(
          color: isPaper ? _kWhite : null,
          gradient: isPaper ? null : const LinearGradient(begin: Alignment(-0.8, -1.0), end: Alignment(0.8, 1.0), colors: [Color(0x29B28CFF), Color(0x0F6FB8FF)]),
          borderRadius: BorderRadius.circular(scale.dp(28)),
          border: Border.all(color: isPaper ? _kPaperBorder : const Color(0x669F7BFF)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: scale.dp(56), height: scale.dp(56), alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isPaper ? const Color(0xFFD97757) : null,
                    gradient: isPaper ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF9F7BFF), Color(0xFF5FB8FF)]),
                    borderRadius: BorderRadius.circular(scale.dp(16)),
                  ),
                  child: EvIcon(EvIcons.aisub, size: scale.type.icon(scale.type.body), color: _kWhite, forcePaper: false),
                ),
                SizedBox(width: scale.dp(14)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: _txt(theme, scale.type.body, 'AI 字幕翻译', color: tokens.ink, weight: FontWeight.w700, height: 1.2, ellipsis: true)),
                          SizedBox(width: scale.dp(8)),
                          Container(
                            key: const Key('ev_tv_right_ai_badge'),
                            padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(5)),
                            decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showPulse) ...[
                                  Container(width: scale.dp(10), height: scale.dp(10),
                                      decoration: BoxDecoration(color: isPaper ? const Color(0xFFD97757) : const Color(0xFFB28CFF), shape: BoxShape.circle)),
                                  SizedBox(width: scale.dp(8)),
                                ],
                                _txt(theme, scale.type.aux, badge, color: badgeFg, weight: FontWeight.w600, height: 1.05, softWrap: false),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: scale.dp(6)),
                      _txt(theme, scale.type.aux, subtitle, key: const Key('ev_tv_right_ai_subtitle'),
                          color: isPaper ? tokens.inkMuted : _w(0.68), height: 1.3, maxLines: 2, ellipsis: true, tabular: true),
                    ],
                  ),
                ),
              ],
            ),
            if (state == AiRunState.failed) ...[
              SizedBox(height: scale.dp(14)),
              _txt(theme, scale.type.aux,
                  _translateError?.trim().isNotEmpty == true
                      ? _translateError!.trim()
                      : (ai?.failure?.reason.trim().isNotEmpty == true ? ai!.failure!.reason.trim() : '翻译接口返回错误，请稍后重试。'),
                  key: const Key('ev_tv_right_ai_error'), color: isPaper ? _kPaperError : _kCinemaError,
                  height: 1.4, maxLines: 3, ellipsis: true),
            ],
            if (showLane) ...[
              SizedBox(height: scale.dp(18)),
              ValueListenableBuilder<PlaybackSnapshot>(
                valueListenable: widget.controller.snapshot,
                builder: (_, liveSnap, _) => _buildAiProgressLane(
                  theme, tokens, scale, liveSnap, ai, isSaveFailed: isSaveFailed, isSaving: isSaving,
                ),
              ),
            ],
            if (actionBtn != null) ...[SizedBox(height: scale.dp(18)), actionBtn],
          ],
        ),
      ),
    );
  }

  Widget _buildAiProgressLane(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot liveSnap, AiRun ai, {
    required bool isSaveFailed, required bool isSaving,
  }) {
    final isPaper = tokens.isPaper;
    final durMs = liveSnap.duration?.inMilliseconds ?? 0;
    final pos = liveSnap.position;
    final posF = durMs > 0 ? (pos.inMilliseconds / durMs).clamp(0.0, 1.0) : 0.0;
    final segments = _computeCoverageSegments(ai, durMs);
    final rightLabel = switch (ai.state) {
      AiRunState.preparing => '即将出字',
      AiRunState.catchingUp => '正在追赶进度',
      AiRunState.completed => isSaveFailed ? '写入 NAS 失败' : (isSaving ? '正在保存至 NAS' : '已存 NAS 同目录'),
      _ => ai.coverageEnd != null ? '已译到 ${evFormatPlayerTime(ai.coverageEnd!)}' : '正在翻译…',
    };
    final barH = scale.dp(8);
    final dotSize = scale.dp(16);
    final muted = isPaper ? tokens.inkMuted : _w(0.62);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          key: const Key('ev_tv_right_ai_lane'),
          builder: (_, constraints) {
            final w = constraints.maxWidth;
            return SizedBox(
              height: dotSize,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: barH, width: w,
                    decoration: BoxDecoration(color: isPaper ? _kPaperBorder : _w(0.12), borderRadius: BorderRadius.circular(999)),
                  ),
                  for (final (segS, segE) in segments)
                    if (w > 0 && segE > segS)
                      Positioned(
                        left: w * segS,
                        width: math.min(w - w * segS, math.max(4.0, w * (segE - segS))),
                        top: (dotSize - barH) / 2,
                        height: barH,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: isPaper ? const Color(0xFFD97757) : null,
                            gradient: isPaper ? null : const LinearGradient(colors: [Color(0xFF9F7BFF), Color(0xFF5FE0C0)]),
                          ),
                        ),
                      ),
                  Positioned(
                    left: (w * posF - dotSize / 2).clamp(0.0, math.max(0.0, w - dotSize)),
                    child: Container(
                      width: dotSize, height: dotSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isPaper ? tokens.ink : _kWhite,
                        border: Border.all(color: isPaper ? _kWhite : const Color.fromRGBO(0, 0, 0, 0.4), width: 2),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        SizedBox(height: scale.dp(8)),
        Row(
          children: [
            Expanded(child: _txt(theme, scale.type.aux, '播放到 ${evFormatPlayerTime(pos)}', color: muted, height: 1.15, ellipsis: true, tabular: true)),
            SizedBox(width: scale.dp(8)),
            Flexible(child: _txt(theme, scale.type.aux, rightLabel,
                color: isSaveFailed ? (isPaper ? _kPaperError : _kCinemaError) : muted,
                height: 1.15, ellipsis: true, align: TextAlign.right, tabular: true)),
          ],
        ),
      ],
    );
  }

  static List<(double, double)> _computeCoverageSegments(AiRun ai, int durMs) {
    if (ai.state == AiRunState.completed && ai.coverage.isEmpty && ai.coverageEnd == null) return const [(0.0, 1.0)];
    if (durMs <= 0) return const [];
    if (ai.coverage.isNotEmpty) {
      return [
        for (final r in ai.coverage)
          if (r.end > r.start)
            ((r.start.inMilliseconds / durMs).clamp(0.0, 1.0), (r.end.inMilliseconds / durMs).clamp(0.0, 1.0)),
      ];
    }
    final end = ai.coverageEnd;
    if (end == null) return const [];
    final startMs = (ai.coverageStart?.inMilliseconds ?? 0).clamp(0, durMs);
    final endMs = end.inMilliseconds.clamp(0, durMs);
    return endMs > startMs ? [(startMs / durMs, endMs / durMs)] : const [];
  }

  Widget _buildPanelButton(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, {
    required Key key, required EvIconData icon, required String label,
    required bool primary, required VoidCallback onSelect, required FocusOnKeyEventCallback onKeyEvent,
  }) {
    final isPaper = tokens.isPaper;
    return _focusable(
      key: key, focusNode: _aiActionFocus, semanticLabel: label, onKeyEvent: onKeyEvent, onSelect: onSelect,
      builder: (_, focused) {
        final (bg, fg, border) = isPaper
            ? (focused ? (tokens.focusBg, tokens.focusFg, null)
                : primary ? (const Color(0xFFD97757), _kWhite, null)
                : (_kPaperSubFill, tokens.ink, Border.all(color: _kPaperBorder)))
            : (focused ? (tokens.focusBg, tokens.focusFg, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(3))))
                : primary ? (_kWhite, const Color(0xFF0B0B0D), null)
                : (_w(0.12), _kWhite, null));
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out,
          height: scale.dp(62), padding: EdgeInsets.symmetric(horizontal: scale.dp(20)),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: border),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg, forcePaper: false),
              SizedBox(width: scale.dp(10)),
              Flexible(child: _txt(theme, scale.type.body, label, color: fg, weight: FontWeight.w600, height: 1.1, ellipsis: true)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLowerSegment(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot metaSnap, bool hasAiBtn,
  ) {
    final isPaper = tokens.isPaper;
    void switchLower(_LowerTab next) {
      if (_lowerTab != next) setState(() => _lowerTab = next);
      if (next == _LowerTab.search) _ensureAutoSearch();
      _focus(next == _LowerTab.search ? _lowerSearchFocus : _lowerDlgFocus);
    }

    Widget segBtn(_LowerTab tab, Key key, FocusNode node, EvIconData icon, String label) {
      final active = _lowerTab == tab;
      return Expanded(
        child: _focusable(
          key: key, kind: EvTvFocusKind.tab, focusNode: node, semanticLabel: label,
          onSelect: () => switchLower(tab),
          onKeyEvent: (_, e) => _handleKey(
            e,
            onLeft: () { if (tab == _LowerTab.search) switchLower(_LowerTab.dialogue); },
            onRight: () { if (tab == _LowerTab.dialogue) switchLower(_LowerTab.search); },
            onUp: () {
              if (hasAiBtn && evTvFocusUsable(_aiActionFocus)) {
                _aiActionFocus.requestFocus();
              } else {
                final lastId = metaSnap.subtitleTracks.lastOrNull?.id;
                _focus((lastId != null ? _trackNodes[lastId]?.main : null) ?? _trackNodes['__off__']?.main);
              }
            },
            onDown: () {
              if (_lowerTab == _LowerTab.search) {
                _focus(_voiceBtnFocus);
              } else if (_cueNodes.isNotEmpty) {
                final target = _cueNodes[_lastLocalCur.clamp(0, _cueNodes.length - 1)];
                _focus(target);
                _ensureVisibleFor(target);
              }
            },
          ),
          builder: (_, focused) {
            final (bg, fg, border) = isPaper
                ? (focused ? (tokens.focusBg, tokens.focusFg, null)
                    : active ? (_kWhite, tokens.ink, Border.all(color: _kPaperBorder))
                    : (_kClear, tokens.inkMuted, null))
                : (focused ? (active ? _w(0.22) : _w(0.12), _kWhite, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(3))))
                    : active ? (_w(0.16), _kWhite, null)
                    : (_kClear, _w(0.62), null));
            return AnimatedContainer(
              duration: EvDurations.fast, curve: EvCurves.out,
              height: scale.dp(54),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(12)), border: border),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg, forcePaper: false),
                  SizedBox(width: scale.dp(8)),
                  _txt(theme, scale.type.body, label, color: fg,
                      weight: (active || focused) ? FontWeight.w600 : FontWeight.w500, height: 1.1, softWrap: false),
                ],
              ),
            );
          },
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: scale.dp(24), bottom: scale.dp(14)),
      child: Container(
        key: const Key('ev_tv_right_lower_seg'),
        padding: EdgeInsets.all(scale.dp(5)),
        decoration: BoxDecoration(
          color: isPaper ? _kPaperSubFill : _w(0.08),
          borderRadius: BorderRadius.circular(scale.dp(16)),
        ),
        child: Row(
          children: [
            segBtn(_LowerTab.dialogue, const Key('ev_tv_right_lower_dlg'), _lowerDlgFocus, EvIcons.cc, '对白'),
            SizedBox(width: scale.dp(6)),
            segBtn(_LowerTab.search, const Key('ev_tv_right_lower_search'), _lowerSearchFocus, EvIcons.search, '在线搜索'),
          ],
        ),
      ),
    );
  }

  Widget _buildDialogueSection(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, PlaybackSnapshot metaSnap, SubtitleSnapshot? sub,
  ) {
    final isPaper = tokens.isPaper;
    final selId = metaSnap.selectedSubtitleId;
    if (selId == null || selId.isEmpty) {
      evTvResizeFocusNodes(_cueNodes, 0, 'ev_tv_right_cue');
      _frozenWindowStart = null;
      return _buildDialogueEmpty(theme, tokens, scale, isPaper);
    }

    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: widget.controller.snapshot,
      builder: (_, liveSnap, _) {
        _recordLiveCue(liveSnap);
        final cues = (sub?.cues != null && sub!.cues!.isNotEmpty) ? sub.cues! : _liveCues;
        if (cues.isEmpty) {
          evTvResizeFocusNodes(_cueNodes, 0, 'ev_tv_right_cue');
          _frozenWindowStart = null;
          return _buildDialogueEmpty(theme, tokens, scale, isPaper);
        }

        final pos = liveSnap.position;
        var curIdx = 0;
        for (var i = 0; i < cues.length; i++) {
          if (cues[i].start <= pos && pos < cues[i].end) { curIdx = i; break; }
          if (cues[i].start <= pos) curIdx = i;
        }
        final anyCueFocused = _cueNodes.any((n) => n.hasFocus);
        if (!anyCueFocused) _frozenWindowStart = null;
        final startIdx = (anyCueFocused && _frozenWindowStart != null)
            ? _frozenWindowStart!.clamp(0, math.max(0, cues.length - 1)).toInt()
            : math.max(0, curIdx - 6);
        _lastWindowStart = startIdx;
        final window = cues.sublist(startIdx, math.min(cues.length, startIdx + 16));
        final localCur = curIdx - startIdx;
        _lastLocalCur = localCur.clamp(0, window.length - 1).toInt();
        evTvResizeFocusNodes(_cueNodes, window.length, 'ev_tv_right_cue');

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const Key('ev_tv_right_dlg_list'),
              padding: EdgeInsets.all(scale.dp(8)),
              decoration: BoxDecoration(
                color: isPaper ? _kWhite : _w(0.04),
                borderRadius: BorderRadius.circular(scale.dp(20)),
                border: isPaper ? Border.all(color: _kPaperBorder) : null,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < window.length; i++) () {
                    final cue = window[i];
                    final isCur = i == localCur;
                    final line = cue.translation?.trim().isNotEmpty == true ? cue.translation!.trim() : cue.text.trim();
                    return _focusable(
                      key: Key('ev_tv_right_dlg_slot_$i'),
                      focusNode: _cueNodes[i],
                      semanticLabel: '${evFormatPlayerTime(cue.start)} $line',
                      onFocusChange: (f) {
                        if (f) {
                          _frozenWindowStart ??= _lastWindowStart;
                        } else if (!_cueNodes.any((n) => n.hasFocus)) {
                          _frozenWindowStart = null;
                        }
                      },
                      onSelect: () => unawaited(widget.controller.seekTo(cue.start)),
                      onKeyEvent: (_, e) => _handleKey(
                        e,
                        onUp: () => _focus(i == 0 ? _lowerDlgFocus : _cueNodes[i - 1]),
                        onDown: () { if (i + 1 < _cueNodes.length) _focus(_cueNodes[i + 1]); },
                      ),
                      builder: (_, focused) {
                        final (bg, timeFg, textFg, border) = isPaper
                            ? (focused ? (tokens.focusBg, const Color.fromRGBO(250, 249, 245, 0.78), tokens.focusFg, null)
                                : isCur ? (_kPaperSubFill, _kPaperError, tokens.ink, null)
                                : (_kClear, _kPaperClearMuted, tokens.inkMuted, null))
                            : (focused ? (_w(0.14), _w(0.85), _kWhite, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                                : isCur ? (_w(0.10), _w(0.82), _kWhite, null)
                                : (_kClear, _w(0.48), _w(0.65), null));
                        return Container(
                          key: Key('ev_tv_right_dlg_cue_${cue.id}'),
                          padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(12)),
                          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(scale.dp(14)), border: border),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: scale.dp(92),
                                child: _txt(theme, scale.type.aux, evFormatPlayerTime(cue.start),
                                    color: timeFg, height: 1.3, softWrap: false, tabular: true),
                              ),
                              SizedBox(width: scale.dp(12)),
                              Expanded(
                                child: _txt(theme, scale.type.body, line, color: textFg,
                                    weight: isCur || focused ? FontWeight.w600 : FontWeight.w400,
                                    height: 1.35, maxLines: 2, ellipsis: true),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  }(),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(scale.dp(6), scale.dp(12), scale.dp(6), 0),
              child: _txt(theme, scale.type.aux, '选那一句按 OK，直接跳回去重听',
                  color: isPaper ? tokens.inkMuted : _w(0.52), maxLines: null),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDialogueEmpty(EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper) => Container(
    key: const Key('ev_tv_right_dlg_empty'),
    padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(32)),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: isPaper ? _kWhite : _w(0.04),
      borderRadius: BorderRadius.circular(scale.dp(20)),
      border: isPaper ? Border.all(color: _kPaperBorder) : null,
    ),
    child: _txt(theme, scale.type.body, '暂无对白字幕', color: isPaper ? tokens.inkMuted : _w(0.55)),
  );

  Widget _buildOnlineSearchSection(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, SubtitleSnapshot? sub,
  ) {
    final isPaper = tokens.isPaper;
    return ValueListenableBuilder<_OnlineSearchState>(
      valueListenable: _searchState,
      builder: (_, st, _) {
        final byCand = {
          for (final ts in sub?.tracks ?? const <SubtitleTrackState>[])
            if (ts.candidateId != null) ts.candidateId!: ts,
        };
        final counts = <SubtitleSource, int>{};
        final failures = <SubtitleSource, String>{};
        var total = 0;
        for (final g in st.groups) {
          counts[g.source] = (counts[g.source] ?? 0) + g.candidates.length;
          total += g.candidates.length;
          if (g.failure != null) failures[g.source] = g.failure!.reason;
        }
        final activeSources = [
          for (final src in SubtitleSource.values)
            if ((counts[src] ?? 0) > 0 || st.groups.any((g) => g.source == src)) src,
        ];
        final filtered = [
          for (final g in st.groups)
            if (st.filter == null || g.source == st.filter) ...g.candidates,
        ];

        final chipSources = <SubtitleSource?>[null, ...activeSources];
        evTvResizeFocusNodes(_chipNodes, chipSources.length, 'ev_tv_right_src_chip');
        evTvResizeFocusNodes(_hitNodes, filtered.length, 'ev_tv_right_hit');
        final activeChipIdx = st.filter == null ? 0 : math.max(0, chipSources.indexOf(st.filter));

        void focusChipsOrHits() {
          if (activeSources.isNotEmpty && activeChipIdx < _chipNodes.length) {
            _focus(_chipNodes[activeChipIdx]);
          } else if (_hitNodes.isNotEmpty) {
            _focus(_hitNodes.first);
          }
        }

        final summary = st.searching
            ? '搜索中…'
            : (activeSources.isNotEmpty ? '${activeSources.length} 个来源 · $total 条' : '$total 条');

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionHeader(theme, tokens, scale, '在线搜索', trailing: summary, trailingKey: const Key('ev_tv_right_search_summary')),
            _buildSearchBar(theme, tokens, scale, isPaper, focusChipsOrHits),
            if (activeSources.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: scale.dp(16), bottom: scale.dp(10)),
                child: Wrap(
                  spacing: scale.dp(10),
                  runSpacing: scale.dp(10),
                  children: [
                    for (var idx = 0; idx < chipSources.length; idx++)
                      _buildSourceChip(theme, tokens, scale, isPaper, st, chipSources, counts, idx),
                  ],
                ),
              ),
            if (st.error != null)
              Padding(
                key: const Key('ev_tv_right_search_error'),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(8), vertical: scale.dp(10)),
                child: _txt(theme, scale.type.aux, st.error!, color: isPaper ? _kPaperError : _kCinemaError, maxLines: null),
              ),
            for (final entry in failures.entries)
              if (st.filter == entry.key || (st.filter == null && filtered.isEmpty))
                Padding(
                  key: Key('ev_tv_right_search_src_err_${entry.key.name}'),
                  padding: EdgeInsets.symmetric(horizontal: scale.dp(8), vertical: scale.dp(4)),
                  child: _txt(theme, scale.type.aux, '${_srcName(entry.key)}：${entry.value}',
                      color: isPaper ? _kPaperError : const Color(0xFFFFB899), maxLines: null),
                ),
            if (st.searching)
              _centeredStatus(const Key('ev_tv_right_search_loading'), '搜索中…', theme, scale, isPaper ? tokens.inkMuted : _w(0.62))
            else if (filtered.isEmpty)
              _centeredStatus(const Key('ev_tv_right_search_empty'), '未找到匹配字幕', theme, scale, isPaper ? tokens.inkMuted : _w(0.55))
            else
              for (var i = 0; i < filtered.length; i++)
                _buildCandidateRow(theme, tokens, scale, isPaper, st, sub, byCand, filtered[i], i, activeSources.isNotEmpty, activeChipIdx),
          ],
        );
      },
    );
  }

  Widget _centeredStatus(Key key, String text, EvTheme theme, EvTvScale scale, Color color) => Padding(
    key: key,
    padding: EdgeInsets.symmetric(vertical: scale.dp(28)),
    child: Center(child: _txt(theme, scale.type.body, text, color: color)),
  );

  Widget _buildSearchBar(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper, VoidCallback focusChipsOrHits,
  ) => Container(
    key: _searchBarKey,
    height: scale.dp(68),
    padding: EdgeInsets.symmetric(horizontal: scale.dp(10)),
    decoration: BoxDecoration(
      color: isPaper ? _kWhite : _w(0.08),
      borderRadius: BorderRadius.circular(scale.dp(18)),
      border: Border.all(color: isPaper ? const Color(0xFFD1CFC5) : _w(0.14)),
    ),
    child: Row(
      children: [
        _focusable(
          key: const Key('ev_tv_right_subs_voice_btn'),
          focusNode: _voiceBtnFocus,
          semanticLabel: _voiceListening ? '停止语音输入' : '语音搜索字幕',
          onSelect: () => unawaited(_triggerVoiceSearch()),
          onKeyEvent: (_, e) => _handleKey(
            e,
            onRight: () => _focus(_inputFocus),
            onUp: () => _focus(_lowerSearchFocus),
            onDown: focusChipsOrHits,
            onBack: () => _voiceListening ? _cancelVoice(sendCancel: true) : widget.onBack(),
          ),
          builder: (_, focused) {
            final (bg, fg, border) = isPaper
                ? (focused ? tokens.focusBg : (_voiceListening ? const Color(0xFFD97757) : _kWhite),
                    focused ? tokens.focusFg : (_voiceListening ? _kWhite : tokens.ink),
                    focused ? null : Border.all(color: const Color(0xFFD1CFC5)))
                : (focused ? tokens.focusBg : (_voiceListening ? tokens.accent : _w(0.14)),
                    focused || _voiceListening ? tokens.focusFg : _kWhite, null);
            return _pill(theme, scale, height: 48, hPad: 14, bg: bg, fg: fg, border: border,
                icon: EvIcons.mic, label: _voiceListening ? '听写中' : '语音', radius: 12);
          },
        ),
        SizedBox(width: scale.dp(12)),
        Expanded(
          child: Focus(
            onKeyEvent: (_, e) {
              final a = EvTvGamepadMapper.resolveEvent(e, isEditingText: true, allowRepeat: true);
              if (a == EvTvAction.up) { _focus(_lowerSearchFocus); return KeyEventResult.handled; }
              if (a == EvTvAction.down) { focusChipsOrHits(); return KeyEventResult.handled; }
              if (a == EvTvAction.left && _queryCtrl.selection.baseOffset <= 0) { _focus(_voiceBtnFocus); return KeyEventResult.handled; }
              if (a == EvTvAction.right && _queryCtrl.selection.baseOffset >= _queryCtrl.text.length) { _focus(_clearBtnFocus); return KeyEventResult.handled; }
              if (a == EvTvAction.back) { _focus(_voiceBtnFocus); return KeyEventResult.handled; }
              return KeyEventResult.ignored;
            },
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _queryCtrl,
                  builder: (_, val, _) => val.text.isNotEmpty
                      ? const SizedBox.shrink()
                      : IgnorePointer(
                          child: _txt(theme, scale.type.body, '说出或输入片名搜字幕…',
                              color: isPaper ? _kPaperClearMuted : _w(0.42), height: 1.2, ellipsis: true),
                        ),
                ),
                EditableText(
                  key: const Key('ev_tv_right_subs_input'),
                  controller: _queryCtrl,
                  focusNode: _inputFocus,
                  style: theme.bodyStyle(scale.type.body, color: tokens.ink, height: 1.2),
                  cursorColor: tokens.accent,
                  backgroundCursorColor: isPaper ? _kPaperSubFill : _w(0.2),
                  selectionColor: tokens.accent.withValues(alpha: 0.28),
                  onSubmitted: (q) => unawaited(_runSearch(q)),
                ),
              ],
            ),
          ),
        ),
        SizedBox(width: scale.dp(8)),
        _focusable(
          key: const Key('ev_tv_right_subs_clear_btn'),
          focusNode: _clearBtnFocus,
          semanticLabel: '清空搜索关键词',
          onSelect: () { _queryCtrl.clear(); _focus(_inputFocus); },
          onKeyEvent: (_, e) => _handleKey(
            e, onLeft: () => _focus(_inputFocus), onUp: () => _focus(_lowerSearchFocus), onDown: focusChipsOrHits,
          ),
          builder: (_, focused) => Container(
            width: scale.dp(46), height: scale.dp(46), alignment: Alignment.center,
            decoration: BoxDecoration(color: focused ? tokens.focusBg : _kClear, borderRadius: BorderRadius.circular(scale.dp(12))),
            child: EvIcon(EvIcons.x, size: scale.type.iconButton(scale.dp(46)),
                color: focused ? tokens.focusFg : (isPaper ? _kPaperClearMuted : _w(0.72)), forcePaper: false),
          ),
        ),
      ],
    ),
  );

  Widget _buildSourceChip(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper,
    _OnlineSearchState st, List<SubtitleSource?> chipSources, Map<SubtitleSource, int> counts, int idx,
  ) {
    final src = chipSources[idx];
    final selected = st.filter == src;
    final label = src == null ? '全部' : '${_srcName(src)} ${counts[src] ?? 0}';
    return _focusable(
      key: Key(src == null ? 'ev_tv_right_search_chip_all' : 'ev_tv_right_search_chip_${src.name}'),
      kind: EvTvFocusKind.tab,
      focusNode: _chipNodes[idx],
      semanticLabel: label,
      onSelect: () => _searchState.value = st.copyWith(filter: src == null || st.filter == src ? null : src),
      onKeyEvent: (_, e) => _handleKey(
        e,
        onLeft: () { if (idx > 0) _focus(_chipNodes[idx - 1]); },
        onRight: () { if (idx + 1 < _chipNodes.length) _focus(_chipNodes[idx + 1]); },
        onUp: () => _focus(_voiceBtnFocus),
        onDown: () { if (_hitNodes.isNotEmpty) _focus(_hitNodes.first); },
      ),
      builder: (_, focused) {
        final (bg, fg, border) = isPaper
            ? (focused || selected ? (tokens.focusBg, tokens.focusFg, null)
                : (_kPaperSubFill, tokens.inkMuted, Border.all(color: _kPaperBorder)))
            : (focused ? (tokens.focusBg, tokens.focusFg, Border.all(color: _kWhite, width: math.max(2.0, scale.dp(2.5))))
                : selected ? (const Color(0xFFF5F5F7), const Color(0xFF111111), null)
                : (_w(0.08), _w(0.78), null));
        return _pill(theme, scale, height: 48, hPad: 18, bg: bg, fg: fg, border: border, label: label);
      },
    );
  }

  Widget _buildCandidateRow(
    EvTheme theme, EvTvTokens tokens, EvTvScale scale, bool isPaper,
    _OnlineSearchState st, SubtitleSnapshot? sub, Map<String, SubtitleTrackState> byCand,
    SubtitleCandidate cand, int i, bool hasChips, int activeChipIdx,
  ) {
    final ts = byCand[cand.id];
    final active = ts?.active == true || (ts != null && ts.trackId == sub?.selectedTrackId);
    final loading = st.loadingCandidateId == cand.id;
    final (srcBg, srcFg) = _srcColors(cand.source, isPaper);
    final fmtLbl = evTvSubtitleFormatLabel(cand.format);
    final meta = [
      _srcName(cand.source),
      if (cand.language?.trim().isNotEmpty == true) cand.language!.trim(),
      if (fmtLbl.isNotEmpty) fmtLbl,
      if (cand.releaseGroup?.trim().isNotEmpty == true) cand.releaseGroup!.trim(),
    ].join(' · ');

    return Padding(
      key: Key('ev_tv_right_search_hit_${cand.id}'),
      padding: EdgeInsets.symmetric(vertical: scale.dp(8)),
      child: Row(
        children: [
          Container(
            width: scale.dp(50), height: scale.dp(50), alignment: Alignment.center,
            decoration: BoxDecoration(color: srcBg, shape: BoxShape.circle),
            child: _txt(theme, scale.type.aux, _srcInitial(cand.source), color: srcFg, weight: FontWeight.w700, height: 1.0),
          ),
          SizedBox(width: scale.dp(14)),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _txt(theme, scale.type.body, cand.name, color: tokens.ink, weight: FontWeight.w500, height: 1.25, ellipsis: true),
                SizedBox(height: scale.dp(4)),
                _txt(theme, scale.type.aux, meta, color: isPaper ? tokens.inkMuted : _w(0.55), height: 1.2, ellipsis: true),
              ],
            ),
          ),
          SizedBox(width: scale.dp(12)),
          _focusable(
            key: Key('ev_tv_right_search_use_${cand.id}'),
            focusNode: _hitNodes[i],
            semanticLabel: active ? '使用中 ${cand.name}' : '使用 ${cand.name}',
            onSelect: () => unawaited(_useCandidate(cand)),
            onKeyEvent: (_, e) => _handleKey(
              e,
              onUp: () => _focus(i == 0 ? (hasChips && activeChipIdx < _chipNodes.length ? _chipNodes[activeChipIdx] : _voiceBtnFocus) : _hitNodes[i - 1]),
              onDown: () { if (i + 1 < _hitNodes.length) _focus(_hitNodes[i + 1]); },
            ),
            builder: (_, focused) {
              final (bg, fg) = focused ? (tokens.focusBg, tokens.focusFg)
                  : active ? (isPaper ? (_kPaperOlive, _kWhite) : (const Color(0xFF34C759), const Color(0xFF06210F)))
                  : (isPaper ? (_kPaperSubFill, tokens.ink) : (_w(0.12), tokens.ink));
              return _pill(theme, scale, height: 50, hPad: 18, bg: bg, fg: fg,
                  icon: active && !loading ? EvIcons.check : null,
                  label: loading ? '加载中…' : (active ? '使用中' : '使用'));
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;

    return ListenableBuilder(
      listenable: Listenable.merge([c.metaSnapshot, c.subtitleSnapshot]),
      builder: (_, _) {
        final snap = c.metaSnapshot.value;
        final sub = c.subtitleSnapshot.value;
        final stateById = {for (final st in sub?.tracks ?? const <SubtitleTrackState>[]) st.trackId: st};
        final tracks = _mergedTracks(snap, sub);
        final foreign = _pickForeignTextTrack(snap);
        final aiTrack = _findAiTrackState(sub);
        final hasAiBtn = _hasAiButton(sub?.ai, aiTrack, foreign);

        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            key: const Key('ev_tv_right_subs_scroll'),
            controller: _scrollCtrl,
            padding: EdgeInsets.fromLTRB(scale.dp(24), scale.dp(4), scale.dp(24), scale.dp(32)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionHeader(theme, tokens, scale, '字幕轨', topPad: 8),
                _buildTrackList(theme, tokens, scale, snap, tracks, stateById, hasAiBtn),
                _sectionHeader(theme, tokens, scale, 'AI 翻译'),
                _buildAiCard(theme, tokens, scale, snap, sub, foreign, aiTrack, tracks.length),
                _buildLowerSegment(theme, tokens, scale, snap, hasAiBtn),
                if (_lowerTab == _LowerTab.dialogue)
                  _buildDialogueSection(theme, tokens, scale, snap, sub)
                else
                  _buildOnlineSearchSection(theme, tokens, scale, sub),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _TrackBadgeKind { off, ai, nas, embedded }
enum _BadgeTone { neutral, active, error }

class _TrackActionSpec {
  const _TrackActionSpec({
    required this.key, required this.focusNode, required this.label,
    required this.onSelect, required this.onKeyEvent, required this.onFocused, this.danger = false,
  });
  final Key key;
  final FocusNode focusNode;
  final String label;
  final VoidCallback onSelect, onFocused;
  final FocusOnKeyEventCallback onKeyEvent;
  final bool danger;
}

/// Whole-row `.trk` item where focusing the left main selection area highlights
/// the entire rounded row container (matching `.trk:has(.tsel:focus-visible)`).
class _WholeRowTrackItem extends StatefulWidget {
  const _WholeRowTrackItem({
    required this.rowKey, required this.mainKey, required this.mainFocus, required this.selected,
    required this.icon, required this.badgeKind, required this.title,
    this.formatLabel = '', this.metaText = '', this.roleLabel, this.roleKey,
    required this.onSelectMain, required this.onMainKeyEvent, required this.onFocused, required this.onActivity,
    this.retryAction, this.overlayAction,
  });

  final Key rowKey, mainKey;
  final FocusNode mainFocus;
  final bool selected;
  final EvIconData icon;
  final _TrackBadgeKind badgeKind;
  final String title, formatLabel, metaText;
  final String? roleLabel;
  final Key? roleKey;
  final VoidCallback onSelectMain, onFocused, onActivity;
  final FocusOnKeyEventCallback onMainKeyEvent;
  final _TrackActionSpec? retryAction, overlayAction;

  @override
  State<_WholeRowTrackItem> createState() => _WholeRowTrackItemState();
}

class _WholeRowTrackItemState extends State<_WholeRowTrackItem> {
  bool _mainFocused = false;

  Widget _buildTrailingAction(EvTheme theme, EvTvTokens tokens, EvTvScale scale, _TrackActionSpec spec) {
    final isPaper = tokens.isPaper;
    return EvTvFocusable(
      key: spec.key, kind: EvTvFocusKind.button, enableScale: false,
      focusNode: spec.focusNode, semanticLabel: spec.label,
      onActivity: widget.onActivity,
      onFocusChange: (f) { if (f) spec.onFocused(); },
      onKeyEvent: spec.onKeyEvent,
      onSelect: spec.onSelect,
      builder: (_, focused) {
        final (bg, fg) = focused ? (tokens.focusBg, tokens.focusFg)
            : spec.danger ? (isPaper ? (const Color(0x24B5532F), _kPaperError) : (const Color(0x33FF6E6E), _kCinemaError))
            : isPaper && _mainFocused ? (const Color.fromRGBO(250, 249, 245, 0.16), tokens.focusFg)
            : (isPaper ? (_kPaperSubFill, tokens.ink) : (_w(0.14), tokens.ink));
        return _pill(theme, scale, height: 48, hPad: 16, bg: bg, fg: fg, label: spec.label);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final isPaper = tokens.isPaper;

    final (rowBg, rowBorder) = isPaper
        ? (_mainFocused ? tokens.focusBg : (widget.selected ? _kPaperSubFill : _kClear), null)
        : (_mainFocused ? _w(0.14) : (widget.selected ? _w(0.10) : _kClear),
            _mainFocused ? Border.all(color: _kWhite, width: math.max(2.0, scale.dp(3))) : null);
    final titleFg = isPaper && _mainFocused ? tokens.focusFg : tokens.ink;
    final metaFg = isPaper ? (_mainFocused ? const Color.fromRGBO(250, 249, 245, 0.78) : tokens.inkMuted) : _w(0.58);

    final (Color badgeBg, Gradient? badgeGrad, Color badgeIconFg) = switch (widget.badgeKind) {
      _TrackBadgeKind.ai => (
        isPaper ? const Color(0x26D97757) : _kClear,
        isPaper ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0x66B28CFF), Color(0x4D6FB8FF)]),
        isPaper ? (_mainFocused ? tokens.focusFg : const Color(0xFFD97757)) : _kWhite,
      ),
      _TrackBadgeKind.nas => (
        isPaper ? const Color(0x265F7346) : const Color(0x385FD3A6), null,
        isPaper ? (_mainFocused ? tokens.focusFg : _kPaperOlive) : const Color(0xFF9FF0CC),
      ),
      _TrackBadgeKind.off || _TrackBadgeKind.embedded => (
        isPaper ? (_mainFocused ? const Color.fromRGBO(250, 249, 245, 0.16) : _kPaperSubFill) : _w(0.10), null,
        isPaper ? (_mainFocused ? tokens.focusFg : tokens.inkMuted) : _w(0.85),
      ),
    };

    return AnimatedContainer(
      key: widget.rowKey,
      duration: EvDurations.fast, curve: EvCurves.out,
      padding: EdgeInsets.symmetric(horizontal: scale.dp(14), vertical: scale.dp(12)),
      decoration: BoxDecoration(color: rowBg, borderRadius: BorderRadius.circular(scale.dp(18)), border: rowBorder),
      child: Row(
        children: [
          Expanded(
            child: EvTvFocusable(
              key: widget.mainKey, kind: EvTvFocusKind.button, enableScale: false,
              focusNode: widget.mainFocus,
              semanticLabel: widget.metaText.isNotEmpty ? '${widget.title}，${widget.metaText}' : widget.title,
              onActivity: widget.onActivity,
              onFocusChange: (f) {
                if (_mainFocused != f && mounted) setState(() => _mainFocused = f);
                if (f) widget.onFocused();
              },
              onKeyEvent: widget.onMainKeyEvent,
              onSelect: widget.onSelectMain,
              builder: (_, _) => Row(
                children: [
                  Container(
                    width: scale.dp(50), height: scale.dp(50), alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: badgeGrad == null ? badgeBg : null, gradient: badgeGrad,
                      borderRadius: BorderRadius.circular(scale.dp(14)),
                    ),
                    child: EvIcon(widget.icon, size: scale.type.icon(scale.type.label), color: badgeIconFg, forcePaper: false),
                  ),
                  SizedBox(width: scale.dp(14)),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _txt(theme, scale.type.label, widget.title, color: titleFg,
                            weight: widget.selected || _mainFocused ? FontWeight.w600 : FontWeight.w500, height: 1.2, ellipsis: true),
                        if (widget.formatLabel.isNotEmpty || widget.metaText.isNotEmpty) ...[
                          SizedBox(height: scale.dp(4)),
                          Row(
                            children: [
                              if (widget.formatLabel.isNotEmpty) ...[
                                Container(
                                  padding: EdgeInsets.symmetric(horizontal: scale.dp(8), vertical: scale.dp(2)),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(scale.dp(6)),
                                    border: Border.all(
                                      color: isPaper
                                          ? (_mainFocused ? const Color.fromRGBO(250, 249, 245, 0.42) : const Color(0xFFD5D1C5))
                                          : _w(0.22),
                                    ),
                                  ),
                                  child: _txt(theme, scale.type.aux, widget.formatLabel, color: metaFg, weight: FontWeight.w600, height: 1.05, softWrap: false),
                                ),
                                SizedBox(width: scale.dp(8)),
                              ],
                              if (widget.metaText.isNotEmpty)
                                Expanded(child: _txt(theme, scale.type.aux, widget.metaText, color: metaFg, height: 1.2, ellipsis: true)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.roleLabel != null) ...[
            SizedBox(width: scale.dp(10)),
            Container(
              key: widget.roleKey,
              padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
              decoration: BoxDecoration(
                color: isPaper ? (_mainFocused ? tokens.focusFg : tokens.focusBg) : _kWhite,
                borderRadius: BorderRadius.circular(scale.dp(8)),
              ),
              child: _txt(theme, scale.type.aux, widget.roleLabel!,
                  color: isPaper ? (_mainFocused ? tokens.focusBg : tokens.focusFg) : const Color(0xFF0B0B0D),
                  weight: FontWeight.w700, height: 1.05, softWrap: false),
            ),
          ],
          if (widget.retryAction != null) ...[SizedBox(width: scale.dp(10)), _buildTrailingAction(theme, tokens, scale, widget.retryAction!)],
          if (widget.overlayAction != null) ...[SizedBox(width: scale.dp(10)), _buildTrailingAction(theme, tokens, scale, widget.overlayAction!)],
        ],
      ),
    );
  }
}
