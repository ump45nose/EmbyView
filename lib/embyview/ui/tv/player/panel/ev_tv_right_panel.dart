import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';
import 'package:moonfin/embyview/ui/tv/player/panel/ev_tv_right_play_tab.dart';
import 'package:moonfin/embyview/ui/tv/player/panel/ev_tv_right_subs_tab.dart';

/// Builder for the right panel's `播放` tab (W6.2 mounts `EvTvRightPlayTab` here).
typedef EvTvRightPlayTabBuilder = Widget Function(
  BuildContext context,
  EvTvPlayerController controller,
  VoidCallback onExitUp,
  VoidCallback onBack,
);

/// Registers the TV player right-side panel slot (`EvTvPlayerSlot.rightPanel`).
void evTvRegisterPlayerPanelSlots({EvTvRightPlayTabBuilder? playTabBuilder}) {
  EvTvPlayerRegistry.register(EvTvPlayerSlot.rightPanel, (ctx, c, s) {
    if (s.kind != EvTvSurfaceKind.rightPanel) return const SizedBox.shrink();
    return EvTvRightPanel(
      controller: c,
      surface: s,
      playTabBuilder: playTabBuilder,
    );
  });
}

/// Right-side TV player floating panel (`字幕 | 播放`, 672 du wide).
/// Uses high-opacity solid `EvTvTokens.solid` with zero `BackdropFilter` and
/// zero video scaling; never renders a mouse `×` close button.
class EvTvRightPanel extends StatefulWidget {
  const EvTvRightPanel({
    super.key,
    required this.controller,
    required this.surface,
    this.playTabBuilder,
  });

  final EvTvPlayerController controller;
  final EvTvPlayerSurface surface;
  final EvTvRightPlayTabBuilder? playTabBuilder;

  @override
  State<EvTvRightPanel> createState() => _EvTvRightPanelState();
}

class _EvTvRightPanelState extends State<EvTvRightPanel>
    with SingleTickerProviderStateMixin {
  final _scope = FocusScopeNode(debugLabel: 'ev_tv_right_panel_scope');
  final _subsTabFocus = FocusNode(debugLabel: 'ev_tv_right_tab_subs');
  final _playTabFocus = FocusNode(debugLabel: 'ev_tv_right_tab_play');
  final _subsTabKey = GlobalKey<EvTvRightSubsTabState>();
  final _playTabKey = GlobalKey<EvTvRightPlayTabState>();
  bool _suppressTabContentAutofocus = false;

  late final _anim = AnimationController(
    vsync: this,
    duration: EvDurations.normal,
  );
  late final _curve = CurvedAnimation(parent: _anim, curve: EvCurves.out);
  bool _animating = true;

  EvTvRightTab get _activeTab => widget.surface.rightTab ?? EvTvRightTab.subs;

  FocusNode _tabNode(EvTvRightTab tab) =>
      tab == EvTvRightTab.subs ? _subsTabFocus : _playTabFocus;

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onAnimStatus);
    _anim.forward();
  }

  @override
  void didUpdateWidget(EvTvRightPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface.rightTab != widget.surface.rightTab) {
      final tab = _activeTab;
      if (_suppressTabContentAutofocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _suppressTabContentAutofocus = false;
          Future<void>.microtask(() {
            if (!mounted || _activeTab != tab) return;
            final node = _tabNode(tab);
            if (evTvFocusUsable(node)) node.requestFocus();
          });
        });
      } else if (tab == EvTvRightTab.play) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _activeTab == EvTvRightTab.play) {
            _playTabKey.currentState?.focusFirst();
          }
        });
      }
    }
  }

  void _onAnimStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed && _animating) {
      setState(() => _animating = false);
    }
  }

  @override
  void dispose() {
    _anim.removeStatusListener(_onAnimStatus);
    _curve.dispose();
    _anim.dispose();
    _subsTabFocus.dispose();
    _playTabFocus.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _handleBack() {
    widget.controller.back();
  }

  void _focusActiveTab() {
    final node = _tabNode(_activeTab);
    if (evTvFocusUsable(node)) node.requestFocus();
  }

  void _switchTab(EvTvRightTab next, {bool keepTabFocus = true}) {
    if (next == _activeTab) return;
    _suppressTabContentAutofocus = keepTabFocus;
    widget.controller.replaceTop(EvTvPlayerSurface.rightPanel(next));
    if (keepTabFocus) {
      final node = _tabNode(next);
      if (evTvFocusUsable(node)) node.requestFocus();
    }
  }

  void _focusTabContent() {
    if (_activeTab == EvTvRightTab.subs) {
      _subsTabKey.currentState?.focusFirst();
      return;
    }
    if (widget.playTabBuilder == null) {
      _playTabKey.currentState?.focusFirst();
    } else {
      _scope.focusInDirection(TraversalDirection.down);
    }
  }

  KeyEventResult _handleTabKey(EvTvRightTab tab, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left) {
      if (tab == EvTvRightTab.play) {
        _switchTab(EvTvRightTab.subs);
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (tab == EvTvRightTab.subs) {
        _switchTab(EvTvRightTab.play);
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      _focusTabContent();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      _handleBack();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildTabButton(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale, {
    required EvTvRightTab tab,
    required Key key,
    required EvIconData icon,
    required String label,
  }) {
    final active = _activeTab == tab;
    final isPaper = tokens.isPaper;

    return Expanded(
      child: EvTvFocusable(
        key: key,
        kind: EvTvFocusKind.tab,
        enableScale: false,
        focusNode: _tabNode(tab),
        semanticLabel: label,
        onActivity: widget.controller.reportActivity,
        onKeyEvent: (_, e) => _handleTabKey(tab, e),
        onSelect: () {
          if (!active) {
            _switchTab(tab, keepTabFocus: true);
          } else {
            _focusTabContent();
          }
        },
        builder: (_, focused) {
          final Color bg;
          final Color fg;
          final Border? border;
          if (isPaper) {
            if (focused) {
              bg = tokens.focusBg;
              fg = tokens.focusFg;
              border = null;
            } else if (active) {
              bg = const Color(0xFFFFFFFF);
              fg = tokens.ink;
              border = Border.all(color: const Color(0xFFE8E6DC));
            } else {
              bg = const Color(0x00000000);
              fg = tokens.inkMuted;
              border = null;
            }
          } else {
            if (focused) {
              bg = active
                  ? const Color.fromRGBO(255, 255, 255, 0.22)
                  : const Color.fromRGBO(255, 255, 255, 0.12);
              fg = const Color(0xFFFFFFFF);
              border = Border.all(
                color: const Color(0xFFFFFFFF),
                width: math.max(2.0, scale.dp(3)),
              );
            } else if (active) {
              bg = const Color.fromRGBO(255, 255, 255, 0.16);
              fg = const Color(0xFFFFFFFF);
              border = null;
            } else {
              bg = const Color(0x00000000);
              fg = const Color.fromRGBO(255, 255, 255, 0.62);
              border = null;
            }
          }

          return AnimatedContainer(
            duration: EvDurations.fast,
            curve: EvCurves.out,
            height: scale.dp(56),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(scale.dp(14)),
              border: border,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                EvIcon(
                  icon,
                  size: scale.type.icon(scale.type.body),
                  color: fg,
                  forcePaper: isPaper && !focused,
                ),
                SizedBox(width: scale.dp(10)),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.bodyStyle(
                    scale.type.body,
                    fontWeight: (active || focused) ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final isPaper = tokens.isPaper;
    final radius = scale.dp(42);
    final panelBorder = isPaper
        ? const Color(0xFFDEDAD0)
        : const Color.fromRGBO(255, 255, 255, 0.10);
    final tabTrackBg = isPaper
        ? const Color(0xFFF0EEE6)
        : const Color.fromRGBO(255, 255, 255, 0.08);

    final panelBody = RepaintBoundary(
      child: DecoratedBox(
        key: const Key('ev_tv_right_panel'),
        decoration: BoxDecoration(
          color: tokens.solid,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: panelBorder, width: 1),
          boxShadow: [
            BoxShadow(
              color: Color.fromRGBO(0, 0, 0, isPaper ? 0.14 : 0.45),
              offset: Offset(0, scale.dp(12)),
              blurRadius: scale.dp(24),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: FocusScope(
            node: _scope,
            autofocus: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    scale.dp(24),
                    scale.dp(24),
                    scale.dp(24),
                    scale.dp(14),
                  ),
                  child: Container(
                    key: const Key('ev_tv_right_panel_tabs'),
                    padding: EdgeInsets.all(scale.dp(6)),
                    decoration: BoxDecoration(
                      color: tabTrackBg,
                      borderRadius: BorderRadius.circular(scale.dp(20)),
                    ),
                    child: Row(
                      children: [
                        _buildTabButton(
                          theme,
                          tokens,
                          scale,
                          tab: EvTvRightTab.subs,
                          key: const Key('ev_tv_right_tab_subs'),
                          icon: EvIcons.cc,
                          label: '字幕',
                        ),
                        SizedBox(width: scale.dp(6)),
                        _buildTabButton(
                          theme,
                          tokens,
                          scale,
                          tab: EvTvRightTab.play,
                          key: const Key('ev_tv_right_tab_play'),
                          icon: EvIcons.info,
                          label: '播放',
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _activeTab == EvTvRightTab.subs
                      ? EvTvRightSubsTab(
                          key: _subsTabKey,
                          controller: widget.controller,
                          focusSearch: widget.surface.focusSearch,
                          onExitUp: _focusActiveTab,
                          onBack: _handleBack,
                        )
                      : (widget.playTabBuilder?.call(
                              context,
                              widget.controller,
                              _focusActiveTab,
                              _handleBack,
                            ) ??
                            EvTvRightPlayTab(
                              key: _playTabKey,
                              controller: widget.controller,
                              autofocusLock: !_suppressTabContentAutofocus,
                              onExitUp: _focusActiveTab,
                              onBack: _handleBack,
                            )),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Positioned(
      key: const Key('ev_tv_right_panel_pos'),
      top: scale.dp(24),
      bottom: scale.dp(24),
      right: scale.dp(28),
      width: scale.dp(EvTvPlayerController.kRightPanelWidthDu),
      child: !_animating
          ? panelBody
          : AnimatedBuilder(
              animation: _anim,
              builder: (_, child) => Transform.translate(
                offset: Offset(scale.dp(40) * (1.0 - _curve.value), 0),
                child: child,
              ),
              child: panelBody,
            ),
    );
  }
}
