import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';

const Object _kKeep = Object();

class _SubSearchState {
  const _SubSearchState({this.searching = false, this.groups = const [], this.filter, this.error, this.loadingId});
  final bool searching;
  final List<SubtitleSearchGroup> groups;
  final SubtitleSource? filter;
  final String? error, loadingId;

  _SubSearchState copyWith({bool? searching, List<SubtitleSearchGroup>? groups, Object? filter = _kKeep, Object? error = _kKeep, Object? loadingId = _kKeep}) =>
      _SubSearchState(
        searching: searching ?? this.searching, groups: groups ?? this.groups,
        filter: identical(filter, _kKeep) ? this.filter : filter as SubtitleSource?,
        error: identical(error, _kKeep) ? this.error : error as String?,
        loadingId: identical(loadingId, _kKeep) ? this.loadingId : loadingId as String?,
      );
}

/// Shared NAS subtitle save status label for TV subtitle menus.
String evTvSubtitleSaveLabel(SubtitleSaveState s) =>
    const {SubtitleSaveState.saved: '已存 NAS', SubtitleSaveState.saving: '保存中…', SubtitleSaveState.failed: '保存失败'}[s] ?? '';

/// Pure UI-layer subtitle format label without importing internal subtitle parser models.
String evTvSubtitleFormatLabel(String? raw) => switch (raw?.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '') ?? '') {
  '' => '',
  'subrip' => 'SRT',
  'webvtt' => 'VTT',
  'hdmv_pgs_subtitle' || 'pgssub' || 'pgs' || 'sup' => 'PGS',
  'dvd_subtitle' || 'dvdsub' => 'VOBSUB',
  final v => v.toUpperCase(),
};

Widget _backLead(EvTvScale s) => EvIcon(EvIcons.left, size: s.dp(18), color: const Color.fromRGBO(255, 255, 255, 0.62), forcePaper: false);

/// Online subtitle search subpage (voice-first with automatic keyboard fallback).
class EvTvSubtitleSearchSubpage extends StatefulWidget {
  const EvTvSubtitleSearchSubpage({super.key, required this.controller, required this.onCommitTrack, required this.onBack});
  final EvTvPlayerController controller;
  final VoidCallback onCommitTrack, onBack;

  @override
  State<EvTvSubtitleSearchSubpage> createState() => _EvTvSubtitleSearchSubpageState();
}

class _EvTvSubtitleSearchSubpageState extends State<EvTvSubtitleSearchSubpage> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_sub_search_scope');
  final _voiceFocus = FocusNode(debugLabel: 'ev_tv_sub_search_voice');
  late final _filterNodes = List.generate(1 + SubtitleSource.values.length, (i) => FocusNode(debugLabel: 'ev_tv_sub_src_$i'));
  final _queryCtrl = TextEditingController();
  final _state = ValueNotifier(const _SubSearchState(searching: true));
  final List<FocusNode> _nodes = [];
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _queryCtrl.text = _defaultQuery();
    unawaited(_runSearch(''));
  }

  @override
  void dispose() {
    for (final n in [..._nodes, ..._filterNodes]) { n.dispose(); }
    _voiceFocus.dispose(); _queryCtrl.dispose(); _state.dispose(); _scope.dispose();
    super.dispose();
  }

  String _defaultQuery() {
    final snap = widget.controller.snapshot.value, item = snap.item;
    final title = item?.title.trim().isNotEmpty == true ? item!.title.trim() : snap.target.itemId;
    final ep = item?.kind == MediaKind.movie ? null : item?.episodeNumber ?? snap.target.episodeNumber;
    if (item?.kind == MediaKind.episode || ep != null) {
      final name = item?.seriesName?.trim().isNotEmpty == true ? item!.seriesName!.trim() : title;
      if (ep == null) return name;
      final s = item?.seasonNumber != null ? 'S${item!.seasonNumber.toString().padLeft(2, '0')}' : '';
      return '$name ${s}E${ep.toString().padLeft(2, '0')}';
    }
    return item?.year != null ? '$title ${item!.year}' : title;
  }

  Future<void> _runSearch(String raw) async {
    final panel = widget.controller.subtitlePanel;
    if (panel == null) { _state.value = const _SubSearchState(error: '当前无法搜索在线字幕'); return; }
    final tok = ++_token, q = raw.trim();
    _state.value = _state.value.copyWith(searching: true, error: null);
    try {
      final groups = await panel.search(q.isEmpty ? null : q);
      if (mounted && tok == _token) _state.value = _state.value.copyWith(searching: false, groups: groups);
    } catch (e) {
      if (mounted && tok == _token) _state.value = _state.value.copyWith(searching: false, error: e is EmbyViewFailure ? e.reason : '搜索在线字幕失败');
    }
  }

  Future<void> _useCandidate(SubtitleCandidate cand) async {
    final panel = widget.controller.subtitlePanel;
    if (panel == null) return;
    _state.value = _state.value.copyWith(loadingId: cand.id);
    try {
      await panel.useCandidate(cand);
      widget.onCommitTrack();
      if (mounted) _state.value = _state.value.copyWith(loadingId: null);
    } catch (e) {
      if (mounted) _state.value = _state.value.copyWith(loadingId: null);
      widget.controller.showToast(e is EmbyViewFailure ? e.reason : '加载在线字幕失败', icon: EvIcons.warn);
    }
  }

  static String _srcName(SubtitleSource s) => const {SubtitleSource.xunlei: '迅雷', SubtitleSource.assrt: '射手', SubtitleSource.openSubtitles: 'OpenSubtitles', SubtitleSource.anime: '字幕组'}[s]!;

  static String _candMeta(SubtitleCandidate c, SubtitleTrackState? st, bool loading) {
    final fmtLbl = evTvSubtitleFormatLabel(c.format);
    final save = st != null ? evTvSubtitleSaveLabel(st.save) : '';
    return [_srcName(c.source), if (c.language?.trim().isNotEmpty == true) c.language!.trim(), if (fmtLbl.isNotEmpty) fmtLbl,
      if (c.releaseGroup?.trim().isNotEmpty == true) c.releaseGroup!.trim(), if (loading) '加载中…' else if (save.isNotEmpty) save].join(' · ');
  }

  int get _activeFilterIdx {
    final f = _state.value.filter;
    return f == null ? 0 : SubtitleSource.values.indexOf(f) + 1;
  }

  KeyEventResult _filterKey(int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left && idx > 0) { if (evTvFocusUsable(_filterNodes[idx - 1])) _filterNodes[idx - 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.right && idx + 1 < _filterNodes.length) { if (evTvFocusUsable(_filterNodes[idx + 1])) _filterNodes[idx + 1].requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.up) { if (evTvFocusUsable(_voiceFocus)) _voiceFocus.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.down) { if (_nodes.isNotEmpty && evTvFocusUsable(_nodes.first)) _nodes.first.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { widget.onBack(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    return FocusScope(
      node: _scope, autofocus: true,
      onKeyEvent: (_, e) {
        final editing = EvTvGamepadMapper.isTextInputFocused(), a = EvTvGamepadMapper.resolveEvent(e, isEditingText: editing);
        if (a == EvTvAction.down && !_filterNodes.any((n) => n.hasFocus) && !_nodes.any((n) => n.hasFocus)) {
          final t = _filterNodes[_activeFilterIdx];
          if (evTvFocusUsable(t)) t.requestFocus();
          return KeyEventResult.handled;
        }
        if (a == EvTvAction.back && !editing) { widget.onBack(); return KeyEventResult.handled; }
        return KeyEventResult.ignored;
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([_state, c.subtitleSnapshot]),
        builder: (_, _) {
          final st = _state.value, sub = c.subtitleSnapshot.value;
          final byCand = {for (final ts in sub?.tracks ?? const <SubtitleTrackState>[]) if (ts.candidateId != null) ts.candidateId!: ts};
          final counts = {for (final s in SubtitleSource.values) s: 0}, failures = <SubtitleSource, String>{};
          var total = 0;
          for (final g in st.groups) { counts[g.source] = (counts[g.source] ?? 0) + g.candidates.length; total += g.candidates.length; if (g.failure != null) failures[g.source] = g.failure!.reason; }
          final filtered = [for (final g in st.groups) if (st.filter == null || g.source == st.filter) ...g.candidates];
          final failedTs = [for (final cand in filtered) if (byCand[cand.id]?.save == SubtitleSaveState.failed) byCand[cand.id]!];
          evTvResizeFocusNodes(_nodes, filtered.length + failedTs.length, 'ev_tv_sub_cand');
          var cur = 0;

          Widget pill(int idx, String label, bool on, VoidCallback tap, Key key) => EvTvFocusable(
            key: key, kind: EvTvFocusKind.tab, enableScale: false, focusNode: _filterNodes[idx],
            semanticLabel: label, onActivity: c.reportActivity, onKeyEvent: (_, e) => _filterKey(idx, e), onSelect: tap,
            builder: (_, focused) => Container(
              padding: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(5)),
              decoration: BoxDecoration(
                color: focused ? const Color(0xFFFFFFFF) : (on ? const Color.fromRGBO(243, 180, 143, 0.24) : const Color.fromRGBO(255, 255, 255, 0.10)),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(label, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600,
                color: focused ? const Color(0xFF0B0B0D) : (on ? kEvTvPlayerMenuAccent : const Color.fromRGBO(255, 255, 255, 0.78)))),
            ),
          );

          return EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_sub_search'), widthDu: 590,
            header: EvTvPlayerMenuHeader(title: '在线搜索字幕', leading: _backLead(scale),
              trailing: Text(st.searching ? '搜索中…' : '$total 条结果', style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.55)))),
            footer: const EvTvPlayerMenuFooter(hints: [(keyCap: 'OK', text: '语音 / 选用'), (keyCap: '▼', text: '筛选 / 结果'), (keyCap: '返回', text: '回字幕列表')]),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)), child: EvTvVoiceTextField(
                key: const Key('ev_tv_sub_search_voice'), voice: c.services?.voice, controller: _queryCtrl, focusNode: _voiceFocus,
                autofocus: true, autoStartVoice: true, hintText: '说出片名或按 ▶ 用键盘搜字幕', onActivity: c.reportActivity,
                onSubmitted: (q) => unawaited(_runSearch(q)),
              )),
              Padding(padding: EdgeInsets.fromLTRB(scale.dp(12), scale.dp(8), scale.dp(12), scale.dp(6)), child: Wrap(spacing: scale.dp(8), runSpacing: scale.dp(6), children: [
                pill(0, '全部 $total', st.filter == null, () => _state.value = st.copyWith(filter: null), const Key('ev_tv_sub_src_all')),
                for (var sIdx = 0; sIdx < SubtitleSource.values.length; sIdx++)
                  pill(sIdx + 1, '${_srcName(SubtitleSource.values[sIdx])} ${counts[SubtitleSource.values[sIdx]] ?? 0}', st.filter == SubtitleSource.values[sIdx],
                    () => _state.value = st.copyWith(filter: st.filter == SubtitleSource.values[sIdx] ? null : SubtitleSource.values[sIdx]),
                    Key('ev_tv_sub_src_${SubtitleSource.values[sIdx].name}')),
              ])),
              if (st.error != null) Padding(key: const Key('ev_tv_sub_search_error'), padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(6)),
                child: Text(st.error!, style: theme.bodyStyle(scale.auxFont(19), color: const Color(0xFFFF8E80)))),
              for (final e in failures.entries) if (st.filter == null || st.filter == e.key)
                Padding(key: Key('ev_tv_sub_src_err_${e.key.name}'), padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(3)),
                  child: Text('${_srcName(e.key)}：${e.value}', style: theme.bodyStyle(scale.auxFont(19), color: const Color(0xFFFFB899)))),
              if (!st.searching && filtered.isEmpty) Padding(key: const Key('ev_tv_sub_search_empty'), padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(16)),
                child: Text('未找到匹配字幕，可按语音键换个片名试试', style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.55)))),
              for (final cand in filtered) Builder(builder: (_) {
                final i = cur++, ts = byCand[cand.id], loading = st.loadingId == cand.id;
                final active = ts?.active == true || (ts != null && ts.trackId == sub?.selectedTrackId);
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_sub_cand_${cand.id}'), focusNode: _nodes[i], checked: active, currentAccent: active,
                  title: cand.name, subtitle: _candMeta(cand, ts, loading), tag: ts != null && ts.save != SubtitleSaveState.notRequired ? evTvSubtitleSaveLabel(ts.save) : null,
                  onActivity: c.reportActivity, onSelect: () => unawaited(_useCandidate(cand)),
                  onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: widget.onBack, onTopExit: () {
                    final t = _filterNodes[_activeFilterIdx];
                    if (evTvFocusUsable(t)) t.requestFocus();
                  }),
                );
              }),
              for (final ts in failedTs) Builder(builder: (_) {
                final i = cur++;
                return EvTvPlayerMenuOption(
                  key: Key('ev_tv_sub_cand_retry_${ts.trackId}'), focusNode: _nodes[i], icon: EvIcons.retry, iconColor: const Color(0xFFFF8E80),
                  title: '重试保存到 NAS', subtitle: ts.failure?.reason ?? '保存失败，按 OK 重试写入同目录', onActivity: c.reportActivity,
                  onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: widget.onBack),
                  onSelect: () => unawaited(c.subtitlePanel?.retrySave(ts.trackId).catchError((Object e) { c.showToast(e is EmbyViewFailure ? e.reason : '重试保存失败', icon: EvIcons.warn); })),
                );
              }),
            ])),
          );
        },
      ),
    );
  }
}

/// Subtitle style, position, sync offset & `LocalPreferences` auto-mode subpage.
class EvTvSubtitleStyleSubpage extends StatefulWidget {
  const EvTvSubtitleStyleSubpage({super.key, required this.controller, required this.onBack});
  final EvTvPlayerController controller;
  final VoidCallback onBack;

  @override
  State<EvTvSubtitleStyleSubpage> createState() => _EvTvSubtitleStyleSubpageState();
}

class _EvTvSubtitleStyleSubpageState extends State<EvTvSubtitleStyleSubpage> {
  static const _fontSteps = [0.85, 1.0, 1.15, 1.30];
  static const _posSteps = <double?>[null, 110, 160, 210, 260, 320];
  static const _autoModes = [SubtitleAutoMode.always, SubtitleAutoMode.foreignOnly, SubtitleAutoMode.off];

  final _scope = FocusScopeNode(debugLabel: 'ev_tv_sub_style_scope');
  late final _nodes = List.generate(5, (i) => FocusNode(debugLabel: 'ev_tv_sub_style_$i'));
  StreamSubscription<LocalPreferences>? _prefsSub;
  final _prefs = ValueNotifier(const LocalPreferences());

  @override
  void initState() {
    super.initState();
    final p = widget.controller.services?.preferences;
    if (p != null) { _prefs.value = p.current; _prefsSub = p.changes.listen((n) { if (mounted) _prefs.value = n; }); }
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && evTvFocusUsable(_nodes.first)) _nodes.first.requestFocus(); });
  }

  @override
  void dispose() { unawaited(_prefsSub?.cancel()); _prefs.dispose(); for (final n in _nodes) { n.dispose(); } _scope.dispose(); super.dispose(); }

  void _stepFont(int d) {
    final c = widget.controller, i = _fontSteps.indexWhere((v) => (v - c.subtitleFontScale.value).abs() < 0.02);
    c.subtitleFontScale.value = _fontSteps[((i < 0 ? 1 : i) + d).clamp(0, _fontSteps.length - 1)];
  }

  void _stepPos(int d) {
    final c = widget.controller, i = _posSteps.indexWhere((v) => v == c.subtitleBottomOverrideDu.value);
    c.subtitleBottomOverrideDu.value = _posSteps[((i < 0 ? 0 : i) + d).clamp(0, _posSteps.length - 1)];
  }

  void _stepOffset(int d) => widget.controller.subtitleTimeOffset.value =
      Duration(milliseconds: (widget.controller.subtitleTimeOffset.value.inMilliseconds + d * 500).clamp(-5000, 5000));

  Future<void> _stepAuto(int d) async {
    final p = widget.controller.services?.preferences;
    if (p == null) return;
    final updated = _prefs.value.copyWith(subtitleAutoMode: _autoModes[(_autoModes.indexOf(_prefs.value.subtitleAutoMode) + d) % _autoModes.length]);
    _prefs.value = updated;
    await p.update(updated);
  }

  Future<void> _align() async {
    final c = widget.controller, panel = c.subtitlePanel, id = c.snapshot.value.selectedSubtitleId ?? c.snapshot.value.subtitleTracks.firstOrNull?.id;
    if (panel == null || id == null) { c.showToast('当前没有可校正的字幕轨', icon: EvIcons.info); return; }
    try { await panel.align(id); c.showToast('正在按对白校正时间轴…', icon: EvIcons.clock); }
    catch (e) { c.showToast(e is EmbyViewFailure ? e.reason : '时间轴校正失败', icon: EvIcons.warn); }
  }

  static String _autoLbl(SubtitleAutoMode m) => const {SubtitleAutoMode.always: '始终开启', SubtitleAutoMode.foreignOnly: '仅外语片', SubtitleAutoMode.off: '关闭'}[m]!;

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context), c = widget.controller;
    final hasPanel = c.subtitlePanel != null, hasPrefs = c.services?.preferences != null;
    final activeNodes = _nodes.sublist(0, 3 + (hasPanel ? 1 : 0) + (hasPrefs ? 1 : 0));

    return FocusScope(
      node: _scope, autofocus: true,
      child: ListenableBuilder(
        listenable: Listenable.merge([c.subtitleFontScale, c.subtitleBottomOverrideDu, c.subtitleTimeOffset, _prefs]),
        builder: (_, _) {
          final pos = c.subtitleBottomOverrideDu.value, offSec = c.subtitleTimeOffset.value.inMilliseconds / 1000.0;
          var cur = 0;
          EvTvPlayerMenuOption row(Key key, EvIconData icon, String title, String sub, String? tag, VoidCallback onSelect, {ValueChanged<int>? onStep}) {
            final i = cur++;
            return EvTvPlayerMenuOption(
              key: key, focusNode: activeNodes[i], icon: icon, title: title, subtitle: sub, tag: tag, onActivity: c.reportActivity,
              onKeyEvent: (_, e) => evTvMenuListKey(activeNodes, i, e, onBack: widget.onBack, onHorizontal: onStep), onSelect: onSelect,
            );
          }
          return EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_sub_style'), widthDu: 590,
            header: EvTvPlayerMenuHeader(title: '样式与偏移', leading: _backLead(scale)),
            footer: const EvTvPlayerMenuFooter(hints: [(keyCap: '◀ ▶', text: '调整'), (keyCap: 'OK', text: '重置 / 切换'), (keyCap: '返回', text: '回字幕列表')]),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row(const Key('ev_tv_sub_style_size'), EvIcons.cc, '字幕字号', '◀ ▶ 调整大小 · OK 恢复标准', '${(c.subtitleFontScale.value * 100).round()}%', () => c.subtitleFontScale.value = 1.0, onStep: _stepFont),
              row(const Key('ev_tv_sub_style_pos'), EvIcons.palette, '底部边距', '◀ ▶ 调整位置 · OK 恢复自动', pos == null ? '自动' : '${pos.round()} du', () => c.subtitleBottomOverrideDu.value = null, onStep: _stepPos),
              row(const Key('ev_tv_sub_style_offset'), EvIcons.clock, '同步时间偏移', '◀ ▶ 每步 0.5 秒 · OK 归零', offSec == 0 ? '0.0s' : '${offSec > 0 ? '+' : ''}${offSec.toStringAsFixed(1)}s', () => c.subtitleTimeOffset.value = Duration.zero, onStep: _stepOffset),
              if (hasPanel) row(const Key('ev_tv_sub_style_align'), EvIcons.aisub, '按对白校正时间轴', '自动对齐当前字幕与对白时间', null, () => unawaited(_align())),
              if (hasPrefs) ...[
                const EvTvPlayerMenuSep(),
                row(const Key('ev_tv_sub_pref_auto'), EvIcons.gear, '自动选择字幕', '播放时默认字幕偏好（已保存本机）', _autoLbl(_prefs.value.subtitleAutoMode), () => unawaited(_stepAuto(1)), onStep: (d) => unawaited(_stepAuto(d))),
              ],
            ])),
          );
        },
      ),
    );
  }
}

/// AI subtitle translation progress & NAS save status subpage (C3.6).
/// Never shows local ASR transcription when `supportsLocalAsr == false`.
class EvTvSubtitleAiSubpage extends StatefulWidget {
  const EvTvSubtitleAiSubpage({super.key, required this.controller, required this.onCommitTrack, required this.onBack});
  final EvTvPlayerController controller;
  final VoidCallback onCommitTrack, onBack;

  @override
  State<EvTvSubtitleAiSubpage> createState() => _EvTvSubtitleAiSubpageState();
}

class _EvTvSubtitleAiSubpageState extends State<EvTvSubtitleAiSubpage> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_sub_ai_scope');
  final List<FocusNode> _nodes = [];

  @override void dispose() { for (final n in _nodes) { n.dispose(); } _scope.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() fn, String err, {bool commits = false}) async {
    try { await fn(); if (commits) widget.onCommitTrack(); }
    catch (e) { widget.controller.showToast(e is EmbyViewFailure ? e.reason : err, icon: EvIcons.warn); }
  }

  Widget _aiCard(EvTheme theme, EvTvScale scale, PlaybackSnapshot snap, AiRun? ai, bool supportsAsr) {
    final (badge, desc) = switch (ai?.state) {
      AiRunState.preparing => ('准备中', '正在准备翻译字幕…'),
      AiRunState.generating => ('翻译中', ai?.coverageEnd != null ? '已生成到 ${evFormatPlayerTime(ai!.coverageEnd!)}' : '正在翻译字幕…'),
      AiRunState.catchingUp => ('追赶中', '正在追赶当前播放进度…'),
      AiRunState.completed => ('已完成', ai?.coverageStart != null && ai?.coverageEnd != null ? '已覆盖 ${evFormatPlayerTime(ai!.coverageStart!)} – ${evFormatPlayerTime(ai.coverageEnd!)}' : '本集 AI 字幕已翻译完成'),
      AiRunState.failed => ('失败', ai?.failure?.reason ?? 'AI 翻译中断，请稍后重试'),
      AiRunState.cancelled => ('已取消', 'AI 字幕任务已取消'),
      null => ('未开启', supportsAsr ? '选择源轨翻译，或启动本机听写' : '电视端仅支持翻译现有外语字幕，不做本机听写'),
    };
    final durMs = snap.duration?.inMilliseconds ?? 0;
    final frac = (durMs > 0 && ai?.coverageEnd != null) ? (ai!.coverageEnd!.inMilliseconds / durMs).clamp(0.0, 1.0) : 0.0;

    return Container(
      key: const Key('ev_tv_sub_ai_progress'), margin: EdgeInsets.fromLTRB(scale.dp(12), scale.dp(4), scale.dp(12), scale.dp(8)), padding: EdgeInsets.all(scale.dp(14)),
      decoration: BoxDecoration(color: const Color.fromRGBO(255, 255, 255, 0.07), borderRadius: BorderRadius.circular(scale.dp(14)), border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.12))),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          EvIcon(EvIcons.aisub, size: scale.dp(22), color: kEvTvPlayerMenuAccent, forcePaper: false), SizedBox(width: scale.dp(8)),
          Expanded(child: Text('AI 中字', style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF)))),
          Container(key: const Key('ev_tv_sub_ai_badge'), padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
            decoration: BoxDecoration(color: const Color.fromRGBO(243, 180, 143, 0.18), borderRadius: BorderRadius.circular(999)),
            child: Text(badge, style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: kEvTvPlayerMenuAccent))),
        ]),
        SizedBox(height: scale.dp(6)),
        Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.70))),
        if (frac > 0) ...[
          SizedBox(height: scale.dp(10)),
          ClipRRect(borderRadius: BorderRadius.circular(999), child: SizedBox(height: math.max(3.0, scale.dp(5)),
            child: ColoredBox(color: const Color.fromRGBO(255, 255, 255, 0.14), child: Align(alignment: Alignment.centerLeft,
              child: FractionallySizedBox(widthFactor: frac, child: const ColoredBox(color: kEvTvPlayerMenuAccent)))))),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller, panel = c.subtitlePanel;
    final supportsAsr = c.services?.subtitles?.supportsLocalAsr ?? false;

    return FocusScope(
      node: _scope, autofocus: true,
      onKeyEvent: (_, e) => EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back ? (() { widget.onBack(); return KeyEventResult.handled; }()) : KeyEventResult.ignored,
      child: ListenableBuilder(
        listenable: Listenable.merge([c.metaSnapshot, c.subtitleSnapshot]),
        builder: (_, _) {
          final snap = c.metaSnapshot.value, sub = c.subtitleSnapshot.value, ai = sub?.ai;
          final activeAi = ai?.state == AiRunState.preparing || ai?.state == AiRunState.generating || ai?.state == AiRunState.catchingUp;
          final foreign = [for (final t in snap.subtitleTracks) if (t.source != PlaybackTrackSource.ai && !const {'zh', 'yue'}.contains(evTrackLanguage(t.language, t.name).code)) t];
          final alignId = snap.selectedSubtitleId ?? snap.subtitleTracks.firstOrNull?.id;
          final saveTracks = [for (final ts in sub?.tracks ?? const <SubtitleTrackState>[]) if (ts.save != SubtitleSaveState.notRequired) ts];
          final failedSaves = [for (final ts in saveTracks) if (ts.save == SubtitleSaveState.failed) ts];
          final names = {for (final t in snap.subtitleTracks) t.id: t.name};

          final total = panel == null ? 0 : (activeAi ? 1 : (supportsAsr ? 1 : 0)) + foreign.length + (alignId != null ? 1 : 0) + failedSaves.length;
          if (evTvResizeFocusNodes(_nodes, total, 'ev_tv_sub_ai_opt') && _nodes.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _nodes.isNotEmpty && evTvFocusUsable(_nodes.first)) _nodes.first.requestFocus(); });
          }
          var cur = 0;
          EvTvPlayerMenuOption opt(Key key, EvIconData icon, String title, {String? sub, String? tag, Color? icColor, required VoidCallback tap}) {
            final i = cur++;
            return EvTvPlayerMenuOption(key: key, focusNode: _nodes[i], icon: icon, iconColor: icColor, title: title, subtitle: sub, tag: tag,
              onActivity: c.reportActivity, onKeyEvent: (_, e) => evTvMenuListKey(_nodes, i, e, onBack: widget.onBack), onSelect: tap);
          }

          return EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_sub_ai'), widthDu: 590,
            header: EvTvPlayerMenuHeader(title: 'AI 中字与保存状态', leading: _backLead(scale)),
            footer: const EvTvPlayerMenuFooter(hints: [(keyCap: 'OK', text: '执行'), (keyCap: '返回', text: '回字幕列表')]),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _aiCard(theme, scale, snap, ai, supportsAsr),
              if (activeAi && panel != null) opt(const Key('ev_tv_sub_ai_cancel'), EvIcons.x, '取消翻译任务', tap: () => unawaited(_run(panel.cancelAi, '取消 AI 任务失败'))),
              if (supportsAsr && !activeAi && panel != null) opt(const Key('ev_tv_sub_ai_start_asr'), EvIcons.mic, '开始本机听写并翻译',
                sub: '从音轨听写对白并翻译为简体中文', icColor: kEvTvPlayerMenuAccent, tap: () => unawaited(_run(panel.startAi, '启动本机听写失败', commits: true))),
              const EvTvPlayerMenuHeader(title: '选择外语字幕轨翻译为中文'),
              if (foreign.isEmpty)
                Padding(key: const Key('ev_tv_sub_ai_no_foreign'), padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(8)),
                  child: Text('当前没有可翻译的外语字幕轨，可先在线搜索或使用 Mac 听写', style: theme.bodyStyle(scale.auxFont(19), color: const Color.fromRGBO(255, 255, 255, 0.55))))
              else if (panel != null)
                for (final tr in foreign) opt(Key('ev_tv_sub_ai_translate_${tr.id}'), EvIcons.lang,
                  '翻译：${evTrackLanguage(tr.language, tr.name).code == 'en' ? '英语' : (evTrackLanguage(tr.language, tr.name).code != null ? evTrackLanguage(tr.language, tr.name).title : tr.name)} → 中文',
                  sub: tr.name, icColor: kEvTvPlayerMenuAccent, tap: () => unawaited(_run(() => panel.translate(tr.id), '翻译字幕失败', commits: true))),
              if (alignId != null && panel != null) ...[
                const EvTvPlayerMenuSep(),
                opt(const Key('ev_tv_sub_ai_align'), EvIcons.clock, '校正字幕时间轴', sub: '按音频对白重新对齐时间轴', tap: () => unawaited(_run(() => panel.align(alignId), '校正时间轴失败'))),
              ],
              if (saveTracks.isNotEmpty) ...[
                const EvTvPlayerMenuSep(),
                const EvTvPlayerMenuHeader(title: 'NAS 保存状态'),
                for (final ts in saveTracks)
                  if (ts.save == SubtitleSaveState.failed && panel != null)
                    opt(Key('ev_tv_sub_save_retry_${ts.trackId}'), EvIcons.retry, '${names[ts.trackId] ?? 'AI / 在线字幕'} · 保存失败',
                      sub: ts.failure?.reason ?? '按 OK 重试保存到 NAS 同目录', tag: '重试', icColor: const Color(0xFFFF8E80),
                      tap: () => unawaited(_run(() => panel.retrySave(ts.trackId), '重试保存失败')))
                  else
                    Padding(key: Key('ev_tv_sub_save_state_${ts.trackId}'), padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(6)), child: Row(children: [
                      Expanded(child: Text(names[ts.trackId] ?? (ts.origin == SubtitleOrigin.ai ? 'AI 中字' : '在线字幕'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: const Color(0xFFF5F5F7)))),
                      SizedBox(width: scale.dp(10)),
                      Text(evTvSubtitleSaveLabel(ts.save), style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600,
                        color: ts.save == SubtitleSaveState.saved ? const Color(0xFF7FD3A6) : kEvTvPlayerMenuAccent)),
                    ])),
              ],
            ])),
          );
        },
      ),
    );
  }
}
