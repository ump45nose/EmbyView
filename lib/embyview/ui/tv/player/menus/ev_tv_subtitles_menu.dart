import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_track_language.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_player_menu_shell.dart';
import 'package:moonfin/embyview/ui/tv/player/menus/ev_tv_subtitle_subpages.dart';

const String _kOnlineSearchKey = 'ev_tv_sub_menu_online_search';
const String _kAiPanelKey = 'ev_tv_sub_menu_ai_panel';

/// Remembers which bottom action opened `rightPanel(subs)` so returning via
/// `controller.back()` restores focus after `EvTvSubtitlesMenu` remounts.
final Expando<String> _kPendingReturnEntry = Expando<String>(
  'ev_tv_sub_menu_return_entry',
);

/// Subtitles popup menu aligned with `p03-pop-subs.png` (`proto.js:2106-2114`).
class EvTvSubtitlesMenu extends StatefulWidget {
  const EvTvSubtitlesMenu({
    super.key,
    required this.controller,
    this.previewDebounce = const Duration(milliseconds: 120),
  });

  final EvTvPlayerController controller;
  final Duration previewDebounce;

  @override
  State<EvTvSubtitlesMenu> createState() => _EvTvSubtitlesMenuState();
}

class _EvTvSubtitlesMenuState extends State<EvTvSubtitlesMenu> {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_subs_menu_scope');
  final _secFocus = FocusNode(debugLabel: 'ev_tv_sub_menu_secondary_toggle');
  final _secondaryMode = ValueNotifier<bool>(false);
  final List<FocusNode> _nodes = [];
  String? _pendingReturnKey;
  bool _initialFocusScheduled = false;
  bool _focusPrimaryAfterToggle = false;

  @override
  void initState() {
    super.initState();
    _pendingReturnKey = _kPendingReturnEntry[widget.controller];
    _kPendingReturnEntry[widget.controller] = null;
    if (widget.controller.snapshot.value.secondarySubtitleId?.isNotEmpty == true) {
      _secondaryMode.value = true;
    }
    widget.controller.menuBackHook = _handleMenuBack;
  }

  @override
  void dispose() {
    if (widget.controller.menuBackHook == _handleMenuBack) {
      widget.controller.menuBackHook = null;
    }
    for (final n in _nodes) {
      n.dispose();
    }
    _secFocus.dispose();
    _secondaryMode.dispose();
    _scope.dispose();
    super.dispose();
  }

  bool _handleMenuBack() {
    _kPendingReturnEntry[widget.controller] = null;
    widget.controller.closeMenu();
    return true;
  }

  void _commitTrack(String? trackId) {
    _kPendingReturnEntry[widget.controller] = null;
    unawaited(widget.controller.session.selectSubtitle(trackId).catchError((_) {}));
    widget.controller.closeMenu();
  }

  void _commitSecondary(String? trackId) {
    _kPendingReturnEntry[widget.controller] = null;
    unawaited(
      widget.controller.session.selectSecondarySubtitle(trackId).catchError((Object e) {
        widget.controller.showToast(
          e is EmbyViewFailure ? e.reason : '设置第二字幕失败',
          icon: EvIcons.warn,
        );
      }),
    );
    widget.controller.closeMenu();
  }

  void _toggleSecondaryMode(bool currentlyOn, PlaybackSnapshot snap) {
    widget.controller.reportActivity();
    if (currentlyOn) {
      _focusPrimaryAfterToggle = true;
      if (_secondaryMode.value) {
        _secondaryMode.value = false;
      } else {
        setState(() {});
      }
      if (snap.secondarySubtitleId != null && snap.secondarySubtitleId!.isNotEmpty) {
        unawaited(
          widget.controller.session.selectSecondarySubtitle(null).catchError((_) {}),
        );
      }
    } else {
      _secondaryMode.value = true;
    }
  }

  void _openRightPanel(String entryKey, {required bool focusSearch}) {
    final c = widget.controller;
    c.reportActivity();
    _kPendingReturnEntry[c] = entryKey;
    final opened = c.open(
      EvTvPlayerSurface.rightPanel(EvTvRightTab.subs, focusSearch: focusSearch),
    );
    if (!opened) {
      _kPendingReturnEntry[c] = null;
    }
  }

  void _focusIndexSoon(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _nodes.isEmpty) return;
      final t = _nodes[index.clamp(0, _nodes.length - 1)];
      if (evTvFocusUsable(t)) t.requestFocus();
    });
  }

  static bool _canOverlaySecondary(PlaybackTrack tr, String? primaryId) =>
      tr.supportsSecondarySubtitle && tr.id != primaryId;

  List<PlaybackTrack> _mergedTracks(PlaybackSnapshot snap, SubtitleSnapshot? sub) {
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
      out.add(
        PlaybackTrack(
          id: st.trackId,
          name: ai ? 'AI 中字' : '字幕轨',
          source: src,
          language: ai ? 'zh' : null,
        ),
      );
    }
    return out;
  }

  static String _sourceLabel(PlaybackTrackSource s) => const {
    PlaybackTrackSource.embedded: '内嵌',
    PlaybackTrackSource.embyExternal: '外挂',
    PlaybackTrackSource.nas: 'NAS 同目录',
    PlaybackTrackSource.online: '在线',
    PlaybackTrackSource.ai: 'AI',
  }[s]!;

  static String _trackTitle(PlaybackTrack tr) {
    if (tr.source == PlaybackTrackSource.ai) return 'AI 中字';
    final name = tr.name.trim();
    if (name.contains('双语') || name.toLowerCase().contains('bilingual')) {
      return '中英双语';
    }
    final lang = evTrackLanguage(tr.language, name);
    if (lang.code == 'zh') {
      return lang.title == '简体中文'
          ? '中文（简体）'
          : (lang.title == '繁体中文' ? '中文（繁体）' : '中文');
    }
    if (lang.code == 'en') return '英语';
    return (lang.code != null && lang.title.isNotEmpty)
        ? lang.title
        : (name.isNotEmpty ? name : '未知字幕');
  }

  static String _trackMeta(PlaybackTrack tr, SubtitleTrackState? st) {
    final fmt = evTvSubtitleFormatLabel(tr.format);
    final save = st != null ? evTvSubtitleSaveLabel(st.save) : '';
    return [
      if (fmt.isNotEmpty) fmt,
      _sourceLabel(tr.source),
      if (save.isNotEmpty) save,
    ].join(' · ');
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

  KeyEventResult _secondaryToggleKey(KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e);
    if (a == EvTvAction.down || a == EvTvAction.left) {
      if (_nodes.isNotEmpty && evTvFocusUsable(_nodes.first)) {
        _nodes.first.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up || a == EvTvAction.right) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      _handleMenuBack();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _secondaryToggle(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    bool on,
    PlaybackSnapshot snap,
  ) {
    return EvTvFocusable(
      key: const Key('ev_tv_sub_menu_secondary_toggle'),
      kind: EvTvFocusKind.button,
      enableScale: false,
      focusNode: _secFocus,
      semanticLabel: on ? '关闭第二字幕' : '开启第二字幕',
      onActivity: widget.controller.reportActivity,
      onKeyEvent: (_, e) => _secondaryToggleKey(e),
      onSelect: () => _toggleSecondaryMode(on, snap),
      builder: (_, focused) {
        final isPaper = tokens.isPaper;
        final Color bg;
        final Border? border;
        final Color labelColor;
        if (isPaper) {
          bg = focused ? tokens.focusBg : const Color(0x00000000);
          border = null;
          labelColor = focused ? tokens.focusFg : tokens.inkMuted;
        } else {
          bg = focused
              ? const Color.fromRGBO(255, 255, 255, 0.12)
              : const Color(0x00000000);
          border = focused
              ? Border.all(
                  color: const Color(0xFFFFFFFF),
                  width: math.max(2.0, scale.dp(2.5)),
                )
              : null;
          labelColor = focused
              ? const Color(0xFFFFFFFF)
              : const Color.fromRGBO(255, 255, 255, 0.62);
        }
        final trackColor = on
            ? tokens.accent
            : (isPaper
                  ? (focused
                        ? const Color.fromRGBO(250, 249, 245, 0.28)
                        : const Color(0xFFD5D1C5))
                  : const Color.fromRGBO(255, 255, 255, 0.22));
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: scale.dp(10),
            vertical: scale.dp(4),
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: border,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '第二字幕',
                maxLines: 1,
                softWrap: false,
                style: theme.bodyStyle(
                  scale.type.aux,
                  fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                  color: labelColor,
                  height: 1.1,
                ),
              ),
              SizedBox(width: scale.dp(10)),
              Container(
                width: scale.dp(50),
                height: scale.dp(28),
                padding: EdgeInsets.all(scale.dp(3)),
                decoration: BoxDecoration(
                  color: trackColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Align(
                  alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: scale.dp(22),
                    height: scale.dp(22),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFFFFF),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final c = widget.controller;

    return ListenableBuilder(
      listenable: Listenable.merge([
        c.metaSnapshot,
        c.subtitleSnapshot,
        _secondaryMode,
      ]),
      builder: (_, _) {
        final snap = c.metaSnapshot.value;
        final sub = c.subtitleSnapshot.value;
        final stateById = {
          for (final st in sub?.tracks ?? const <SubtitleTrackState>[])
            st.trackId: st,
        };
        final tracks = _mergedTracks(snap, sub);
        final overTracks = tracks
            .where((t) => _canOverlaySecondary(t, snap.selectedSubtitleId))
            .toList();
        final hasActiveSec =
            snap.secondarySubtitleId != null &&
            snap.secondarySubtitleId!.isNotEmpty;
        final canShowSec = overTracks.isNotEmpty || hasActiveSec;
        final inSec = _secondaryMode.value && canShowSec;
        final secToggleOn = _secondaryMode.value || hasActiveSec;
        final list = inSec ? overTracks : tracks;
        final totalCount = 1 + list.length + (inSec ? 0 : 2);
        final activeId = inSec
            ? snap.secondarySubtitleId
            : snap.selectedSubtitleId;
        final selIdx = activeId == null || activeId.isEmpty
            ? 0
            : list.indexWhere((t) => t.id == activeId) + 1;

        final resized = evTvResizeFocusNodes(
          _nodes,
          totalCount,
          'ev_tv_sub_opt',
        );
        if (_focusPrimaryAfterToggle ||
            ((resized || !_initialFocusScheduled) && !_secFocus.hasFocus)) {
          _focusPrimaryAfterToggle = false;
          _initialFocusScheduled = true;
          int targetIdx = selIdx >= 0 ? selIdx : 0;
          if (!inSec && _pendingReturnKey != null) {
            if (_pendingReturnKey == _kOnlineSearchKey) {
              targetIdx = 1 + list.length;
            } else if (_pendingReturnKey == _kAiPanelKey) {
              targetIdx = 1 + list.length + 1;
            }
            _pendingReturnKey = null;
          }
          _focusIndexSoon(targetIdx);
        }

        KeyEventResult onKey(int i, KeyEvent e) => evTvMenuListKey(
          _nodes,
          i,
          e,
          onBack: _handleMenuBack,
          onTopExit: canShowSec
              ? () {
                  if (evTvFocusUsable(_secFocus)) _secFocus.requestFocus();
                }
              : null,
          onHorizontal: i == 0 && canShowSec
              ? (dir) {
                  if (dir > 0 && evTvFocusUsable(_secFocus)) {
                    _secFocus.requestFocus();
                  }
                }
              : null,
        );

        var cursor = 0;
        EvTvPlayerMenuOption opt({
          required Key key,
          required String title,
          String? subtitle,
          String? tag,
          bool sel = false,
          EvIconData? icon,
          Color? iconColor,
          EvIconData? trailingIcon,
          Color? trailingIconColor,
          bool chev = false,
          required VoidCallback onSelect,
        }) {
          final i = cursor++;
          return EvTvPlayerMenuOption(
            key: key,
            focusNode: _nodes[i],
            checked: sel,
            currentAccent: sel,
            icon: icon,
            iconColor: iconColor,
            trailingIcon: trailingIcon,
            trailingIconColor: trailingIconColor,
            title: title,
            subtitle: subtitle,
            tag: tag,
            showChevron: chev,
            onActivity: c.reportActivity,
            onKeyEvent: (_, e) => onKey(i, e),
            onSelect: onSelect,
          );
        }

        final trackItems = <Widget>[
          opt(
            key: Key(inSec ? 'ev_tv_sub_sec_off' : 'ev_tv_sub_opt_off'),
            sel: activeId == null || activeId.isEmpty,
            title: inSec ? '关闭第二字幕' : '关闭',
            onSelect: () => inSec ? _commitSecondary(null) : _commitTrack(null),
          ),
          for (var k = 0; k < list.length; k++)
            () {
              final tr = list[k];
              final st = stateById[tr.id];
              final sel = tr.id == activeId;
              final isAi =
                  tr.source == PlaybackTrackSource.ai ||
                  st?.origin == SubtitleOrigin.ai;
              return opt(
                key: Key(
                  inSec ? 'ev_tv_sub_sec_${tr.id}' : 'ev_tv_sub_opt_${tr.id}',
                ),
                sel: sel,
                title: _trackTitle(tr),
                subtitle: _trackMeta(tr, st),
                tag: inSec || isAi ? null : _trackTag(tr, k, st),
                trailingIcon: !inSec && isAi ? EvIcons.aisub : null,
                trailingIconColor: !inSec && isAi ? tokens.accent : null,
                onSelect: () =>
                    inSec ? _commitSecondary(tr.id) : _commitTrack(tr.id),
              );
            }(),
        ];

        final Widget? footer = inSec
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const EvTvPlayerMenuSep(),
                  opt(
                    key: const Key(_kOnlineSearchKey),
                    icon: EvIcons.search,
                    title: '在线搜索字幕…',
                    onSelect: () =>
                        _openRightPanel(_kOnlineSearchKey, focusSearch: true),
                  ),
                  opt(
                    key: const Key(_kAiPanelKey),
                    icon: EvIcons.lang,
                    title: 'AI 翻译与对白列表',
                    chev: true,
                    onSelect: () =>
                        _openRightPanel(_kAiPanelKey, focusSearch: false),
                  ),
                ],
              );

        return FocusScope(
          node: _scope,
          autofocus: true,
          child: EvTvPlayerMenuShell(
            surfaceKey: const Key('ev_tv_menu_subtitles'),
            widthDu: 580,
            maxHeightDu: 780,
            header: EvTvPlayerMenuHeader(
              title: '字幕',
              trailing: canShowSec
                  ? _secondaryToggle(theme, tokens, scale, secToggleOn, snap)
                  : null,
            ),
            footer: footer,
            child: EvTvPlayerMenuFadeScroll(
              maxHeightDu: inSec ? 480 : 452,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: trackItems,
              ),
            ),
          ),
        );
      },
    );
  }
}
