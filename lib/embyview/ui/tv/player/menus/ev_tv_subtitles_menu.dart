import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_format.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_subtitle_subpages.dart';

enum _TvSubView { main, search, style, ai }

/// Subtitles popup menu (`playerSubs` in `tv.html`) with focus-triggered live preview,
/// OK commit, Back restore, `◀ ▶` audio menu switch, and embedded subpages.
class EvTvSubtitlesMenu extends StatefulWidget {
  const EvTvSubtitlesMenu({super.key, required this.controller, this.previewDebounce = const Duration(milliseconds: 120)});
  final EvTvPlayerController controller;
  final Duration previewDebounce;

  @override
  State<EvTvSubtitlesMenu> createState() => _EvTvSubtitlesMenuState();
}

class _EvTvSubtitlesMenuState extends State<EvTvSubtitlesMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_subs_menu_scope');
  final _secFocus = FocusNode(debugLabel: 'ev_tv_sub_secondary_toggle');
  final _view = ValueNotifier(_TvSubView.main);
  final _secondaryMode = ValueNotifier(false);
  final List<FocusNode> _nodes = [];
  int _returnFocusIndex = 0;

  late int _originGen;
  String? _originalSubId, _lastPreviewedId;
  bool _committed = false, _restored = false;
  Timer? _previewTimer;

  @override
  void initState() {
    super.initState();
    final snap = widget.controller.metaSnapshot.value;
    _originGen = snap.generation;
    _originalSubId = _lastPreviewedId = snap.selectedSubtitleId;
    widget.controller.menuBackHook = _handleMenuBack;
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    if (widget.controller.menuBackHook == _handleMenuBack) widget.controller.menuBackHook = null;
    _restoreOriginalIfNeeded();
    for (final n in _nodes) { n.dispose(); }
    _secFocus.dispose(); _view.dispose(); _secondaryMode.dispose(); _scope.dispose();
    super.dispose();
  }

  bool _handleMenuBack() {
    if (_view.value != _TvSubView.main) {
      _view.value = _TvSubView.main;
      _focusIndexSoon(_returnFocusIndex);
      return true;
    }
    _restoreOriginalIfNeeded();
    widget.controller.closeMenu();
    return true;
  }

  void _schedulePreview(String? trackId) {
    if (_committed || _secondaryMode.value) return;
    _previewTimer?.cancel();
    if (trackId == _lastPreviewedId) return;
    _previewTimer = Timer(widget.previewDebounce, () {
      if (!mounted || _committed) return;
      _lastPreviewedId = trackId;
      unawaited(widget.controller.session.selectSubtitle(trackId).catchError((_) {}));
    });
  }

  void _commitTrack(String? trackId) {
    _previewTimer?.cancel();
    _committed = true;
    if (widget.controller.snapshot.value.selectedSubtitleId != trackId || _lastPreviewedId != trackId) {
      _lastPreviewedId = trackId;
      unawaited(widget.controller.session.selectSubtitle(trackId).catchError((_) {}));
    }
    widget.controller.closeMenu();
  }

  void _commitSecondary(String? trackId) {
    _committed = true;
    unawaited(widget.controller.session.selectSecondarySubtitle(trackId).catchError((Object e) {
      widget.controller.showToast(e is EmbyViewFailure ? e.reason : '设置第二字幕失败', icon: EvIcons.warn);
    }));
    widget.controller.closeMenu();
  }

  void _restoreOriginalIfNeeded() {
    if (_committed || _restored) return;
    _previewTimer?.cancel();
    _restored = true;
    final snap = widget.controller.snapshot.value;
    if (snap.generation != _originGen) return;
    if (snap.selectedSubtitleId != _originalSubId || _lastPreviewedId != _originalSubId) {
      _lastPreviewedId = _originalSubId;
      unawaited(widget.controller.session.selectSubtitle(_originalSubId).catchError((_) {}));
    }
  }

  void _openSubpage(_TvSubView target, int openerIdx) {
    _previewTimer?.cancel();
    _returnFocusIndex = openerIdx;
    _view.value = target;
  }

  void _focusIndexSoon(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _view.value != _TvSubView.main || _nodes.isEmpty) return;
      final t = _nodes[index.clamp(0, _nodes.length - 1)];
      if (evTvFocusUsable(t)) t.requestFocus();
    });
  }

  List<PlaybackTrack> _mergedTracks(PlaybackSnapshot snap, SubtitleSnapshot? sub) {
    final seen = <String>{}, out = <PlaybackTrack>[];
    for (final tr in snap.subtitleTracks) { if (seen.add(tr.id)) out.add(tr); }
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

  static String _sourceLabel(PlaybackTrackSource s) => const {
    PlaybackTrackSource.embedded: '内嵌', PlaybackTrackSource.embyExternal: '外挂',
    PlaybackTrackSource.nas: 'NAS 同目录', PlaybackTrackSource.online: '在线', PlaybackTrackSource.ai: 'AI',
  }[s]!;

  static String _trackTitle(PlaybackTrack tr) {
    if (tr.source == PlaybackTrackSource.ai) return 'AI 中字';
    final name = tr.name.trim();
    if (name.contains('双语') || name.toLowerCase().contains('bilingual')) return '中英双语';
    final lang = evTrackLanguage(tr.language, name);
    if (lang.code == 'zh') return lang.title == '简体中文' ? '中文（简体）' : (lang.title == '繁体中文' ? '中文（繁体）' : '中文');
    if (lang.code == 'en') return '英语';
    return (lang.code != null && lang.title.isNotEmpty) ? lang.title : (name.isNotEmpty ? name : '未知字幕');
  }

  static String _trackMeta(PlaybackTrack tr, SubtitleTrackState? st) {
    final fmt = evTvSubtitleFormatLabel(tr.format);
    final save = st != null ? evTvSubtitleSaveLabel(st.save) : '';
    return [if (fmt.isNotEmpty) fmt, _sourceLabel(tr.source), if (save.isNotEmpty) save].join(' · ');
  }

  static String? _trackTag(PlaybackTrack tr, int i, SubtitleTrackState? st) {
    if (st?.save == SubtitleSaveState.failed) return '保存失败';
    if (st?.save == SubtitleSaveState.saved) return '已存 NAS';
    if (tr.qualifiers.isNotEmpty) return tr.qualifiers.first;
    final fmt = tr.format?.trim().toLowerCase() ?? '';
    if (fmt == 'ass' || fmt == 'ssa') return '特效';
    if (tr.isForced) return '强制';
    return (i == 0 && tr.source == PlaybackTrackSource.embedded) ? '默认' : null;
  }

  String _aiEntrySub(SubtitleSnapshot? sub, bool supportsAsr) {
    if (sub?.tracks.any((t) => t.save == SubtitleSaveState.failed) == true) return '有字幕保存到 NAS 失败 · 按 OK 重试';
    final ai = sub?.ai;
    return switch (ai?.state) {
      AiRunState.preparing => '正在准备翻译…',
      AiRunState.generating => ai?.coverageEnd != null ? '已生成到 ${evFormatPlayerTime(ai!.coverageEnd!)}' : '正在翻译字幕…',
      AiRunState.catchingUp => '追赶进度中…',
      AiRunState.completed => '本集 AI 字幕已完成',
      AiRunState.failed => ai?.failure?.reason ?? 'AI 翻译失败 · 按 OK 查看',
      null || AiRunState.cancelled => supportsAsr ? '听写或翻译外语字幕为简体中文' : '由外语字幕翻译 · Mac 听写生成的也会出现在这里',
    };
  }

  KeyEventResult _secondaryToggleKey(KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.down) { if (_nodes.isNotEmpty && evTvFocusUsable(_nodes.first)) _nodes.first.requestFocus(); return KeyEventResult.handled; }
    if (a == EvTvAction.left || a == EvTvAction.right) { widget.controller.switchMenu(EvTvPlayerMenuKind.audio); return KeyEventResult.handled; }
    if (a == EvTvAction.back) { _handleMenuBack(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  }

  Widget _secondaryToggle(EvTheme theme, EvTvScale scale, bool on) => EvTvFocusable(
    key: const Key('ev_tv_sub_secondary_toggle'), kind: EvTvFocusKind.button, enableScale: false,
    focusNode: _secFocus, semanticLabel: on ? '关闭第二字幕模式' : '开启第二字幕模式',
    onActivity: widget.controller.reportActivity, onKeyEvent: (_, e) => _secondaryToggleKey(e),
    onSelect: () => _secondaryMode.value = !on,
    builder: (_, focused) => Container(
      padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(4)),
      decoration: BoxDecoration(
        color: focused ? const Color(0xFFFFFFFF) : const Color(0x00000000),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('第二字幕', style: theme.bodyStyle(scale.auxFont(19), fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
          color: focused ? const Color(0xFF0B0B0D) : const Color.fromRGBO(255, 255, 255, 0.58))),
        SizedBox(width: scale.dp(8)),
        Container(
          width: scale.dp(44), height: scale.dp(26), padding: EdgeInsets.all(scale.dp(3)),
          decoration: BoxDecoration(
            color: on ? kEvTvPlayerMenuAccent : (focused ? const Color.fromRGBO(0, 0, 0, 0.22) : const Color.fromRGBO(255, 255, 255, 0.22)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Align(
            alignment: on ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(width: scale.dp(20), height: scale.dp(20), decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle)),
          ),
        ),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    void backToMain() { _view.value = _TvSubView.main; _focusIndexSoon(_returnFocusIndex); }
    return ValueListenableBuilder<_TvSubView>(
      valueListenable: _view,
      builder: (_, view, _) => switch (view) {
        _TvSubView.search => EvTvSubtitleSearchSubpage(controller: c, onCommitTrack: () => _committed = true, onBack: backToMain),
        _TvSubView.style => EvTvSubtitleStyleSubpage(controller: c, onBack: backToMain),
        _TvSubView.ai => EvTvSubtitleAiSubpage(controller: c, onCommitTrack: () => _committed = true, onBack: backToMain),
        _TvSubView.main => _buildMain(context),
      },
    );
  }

  Widget _buildMain(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), c = widget.controller;
    final supportsAsr = c.services?.subtitles?.supportsLocalAsr ?? false, hasPanel = c.subtitlePanel != null;

    return ListenableBuilder(
      listenable: Listenable.merge([c.metaSnapshot, c.subtitleSnapshot, _secondaryMode]),
      builder: (_, _) {
        final snap = c.metaSnapshot.value, sub = c.subtitleSnapshot.value;
        if (snap.generation != _originGen) {
          _originGen = snap.generation;
          _originalSubId = _lastPreviewedId = snap.selectedSubtitleId;
          _committed = _restored = false;
        }
        final stateById = {for (final st in sub?.tracks ?? const <SubtitleTrackState>[]) st.trackId: st};
        final tracks = _mergedTracks(snap, sub);
        final secTracks = tracks.where((t) => t.supportsSecondarySubtitle).toList();
        final canSec = secTracks.isNotEmpty, inSec = _secondaryMode.value && canSec;
        final list = inSec ? secTracks : tracks;
        final totalCount = 1 + list.length + (inSec ? 0 : (hasPanel ? 3 : 1));
        final activeId = inSec ? snap.secondarySubtitleId : snap.selectedSubtitleId;
        final selIdx = activeId == null ? 0 : list.indexWhere((t) => t.id == activeId) + 1;
        if (evTvResizeFocusNodes(_nodes, totalCount, 'ev_tv_sub_opt') && !_secFocus.hasFocus) _focusIndexSoon(selIdx >= 0 ? selIdx : 0);

        KeyEventResult onKey(int i, KeyEvent e) => evTvMenuListKey(
          _nodes, i, e,
          onBack: _handleMenuBack,
          onTopExit: canSec ? () { if (evTvFocusUsable(_secFocus)) _secFocus.requestFocus(); } : null,
          onHorizontal: (_) => c.switchMenu(EvTvPlayerMenuKind.audio),
        );
        var cursor = 0;
        EvTvPlayerMenuOption opt({
          required Key key, required String title, String? sub, String? tag, bool sel = false,
          EvIconData? icon, Color? icColor, bool chev = false, ValueChanged<bool>? onFocus, required void Function(int i) tap,
        }) {
          final i = cursor++;
          return EvTvPlayerMenuOption(
            key: key, focusNode: _nodes[i], checked: sel, currentAccent: sel, icon: icon, iconColor: icColor,
            title: title, subtitle: sub, tag: tag, showChevron: chev, onActivity: c.reportActivity,
            onFocusChange: onFocus, onKeyEvent: (_, e) => onKey(i, e), onSelect: () => tap(i),
          );
        }
        final items = <Widget>[
          opt(
            key: Key(inSec ? 'ev_tv_sub_sec_off' : 'ev_tv_sub_opt_off'), sel: activeId == null || activeId.isEmpty,
            title: inSec ? '关闭第二字幕' : '关闭', onFocus: (f) { if (f && !inSec) _schedulePreview(null); },
            tap: (_) => inSec ? _commitSecondary(null) : _commitTrack(null),
          ),
          for (var k = 0; k < list.length; k++) () {
            final tr = list[k], st = stateById[tr.id], sel = tr.id == activeId;
            final isAi = tr.source == PlaybackTrackSource.ai || st?.origin == SubtitleOrigin.ai;
            return opt(
              key: Key(inSec ? 'ev_tv_sub_sec_${tr.id}' : 'ev_tv_sub_opt_${tr.id}'), sel: sel,
              icon: isAi && !sel ? EvIcons.aisub : null, icColor: isAi ? kEvTvPlayerMenuAccent : null,
              title: _trackTitle(tr), sub: _trackMeta(tr, st), tag: _trackTag(tr, k, st),
              onFocus: (f) { if (f && !inSec) _schedulePreview(tr.id); },
              tap: (_) => inSec ? _commitSecondary(tr.id) : _commitTrack(tr.id),
            );
          }(),
          if (!inSec) ...[
            if (hasPanel) opt(key: const Key('ev_tv_sub_entry_ai'), icon: EvIcons.aisub, icColor: kEvTvPlayerMenuAccent, title: 'AI 中字', sub: _aiEntrySub(sub, supportsAsr), chev: true, tap: (i) => _openSubpage(_TvSubView.ai, i)),
            const EvTvPlayerMenuSep(),
            if (hasPanel) opt(key: const Key('ev_tv_sub_entry_search'), icon: EvIcons.mic, title: '在线搜索字幕', sub: '说出片名，或直接搜这一集', chev: true, tap: (i) => _openSubpage(_TvSubView.search, i)),
            opt(key: const Key('ev_tv_sub_entry_style'), icon: EvIcons.gear, title: '样式与偏移', chev: true, tap: (i) => _openSubpage(_TvSubView.style, i)),
          ],
        ];

        return FocusScope(
          node: _scope, autofocus: true,
          child: EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_subtitles'), widthDu: 590,
            header: EvTvPlayerMenuTrackTabs(
              active: EvTvPlayerMenuKind.subtitles, onSwitch: c.switchMenu,
              trailing: canSec ? _secondaryToggle(theme, scale, inSec) : null,
            ),
            footer: const EvTvPlayerMenuFooter(hints: [
              (keyCap: '▲ ▼', text: '试显示'), (keyCap: 'OK', text: '确定'),
              (keyCap: '◀ ▶', text: '换到音轨'), (keyCap: '返回', text: '关闭'),
            ]),
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: items)),
          ),
        );
      },
    );
  }
}
