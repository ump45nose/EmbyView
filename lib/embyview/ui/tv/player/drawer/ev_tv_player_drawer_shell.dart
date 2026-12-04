import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_focus_style.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_hold_scroll.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_chapters_cast_drawers.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_episodes_drawer.dart';
import 'package:moonfin/embyview/ui/tv/player/drawer/ev_tv_person_modal.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

export 'ev_tv_person_modal.dart';

/// Per-controller drawer session memory surviving unmount/remount cycles
/// (e.g. switching drawer tabs via D-pad or opening & returning from person modal).
class EvTvDrawerSessionState {
  bool keepTabFocus = false;
  String? castPersonId;
  double castScrollOffset = 0.0;
}

final Expando<EvTvDrawerSessionState> _drawerSessionStore =
    Expando<EvTvDrawerSessionState>('ev_tv_drawer_session_state');

/// Returns the persistent drawer session state bound to [controller].
EvTvDrawerSessionState evTvDrawerSessionOf(EvTvPlayerController controller) =>
    _drawerSessionStore[controller] ??= EvTvDrawerSessionState();

/// Registers TV player drawer-owned slots (`EvTvPlayerSlot.modal` for person modal,
/// coexisting cleanly with Stage 7 learning overlay via [EvTvPlayerRegistry.learningOverlayBuilder]).
void evTvRegisterPlayerDrawerSlots() {
  EvTvPlayerRegistry.register(EvTvPlayerSlot.modal, (ctx, c, s) {
    if (s.kind == EvTvSurfaceKind.modal && s.modalKind == EvTvModalKind.person) {
      return EvTvPersonModal(controller: c, surface: s);
    }
    return (c.learningMode.value
            ? EvTvPlayerRegistry.learningOverlayBuilder?.call(ctx, c)
            : null) ??
        const SizedBox.shrink();
  });
}

/// Default drawer dispatcher plugged into [EvTvPlayerPage].
Widget? evTvDefaultPlayerDrawerBuilder(
  BuildContext context,
  EvTvPlayerController controller,
  EvTvPlayerDrawerKind drawer,
) => switch (drawer) {
  EvTvPlayerDrawerKind.episodes => EvTvEpisodesDrawer(controller: controller),
  EvTvPlayerDrawerKind.chapters => EvTvChaptersDrawer(controller: controller),
  EvTvPlayerDrawerKind.cast => EvTvCastDrawer(controller: controller),
  EvTvPlayerDrawerKind.none => null,
};

/// Ordered drawer tabs visible for the current media item.
List<EvTvPlayerDrawerKind> evTvDrawerTabsFor(EvTvPlayerController controller) =>
    controller.hasEpisodes
        ? const [
            EvTvPlayerDrawerKind.episodes,
            EvTvPlayerDrawerKind.chapters,
            EvTvPlayerDrawerKind.cast,
          ]
        : const [
            EvTvPlayerDrawerKind.chapters,
            EvTvPlayerDrawerKind.cast,
          ];

/// Label for a drawer segment tab.
String evTvDrawerTabLabel(EvTvPlayerDrawerKind kind) => switch (kind) {
  EvTvPlayerDrawerKind.episodes => '选集',
  EvTvPlayerDrawerKind.chapters => '章节',
  EvTvPlayerDrawerKind.cast => '人物',
  EvTvPlayerDrawerKind.none => '',
};

/// Maps [EvTvPlayerDrawerKind] to [EvTvDrawerTab].
EvTvDrawerTab? evTvDrawerTabFromKind(EvTvPlayerDrawerKind kind) => switch (kind) {
  EvTvPlayerDrawerKind.episodes => EvTvDrawerTab.episodes,
  EvTvPlayerDrawerKind.chapters => EvTvDrawerTab.chapters,
  EvTvPlayerDrawerKind.cast => EvTvDrawerTab.cast,
  EvTvPlayerDrawerKind.none => null,
};

/// Shared horizontal D-pad key handler for drawer card rails.
/// Clamps at left/right edges (`KeyEventResult.handled`) and never dismisses the drawer horizontally.
KeyEventResult evTvDrawerRailKey(
  BuildContext context,
  List<FocusNode> nodes,
  int idx,
  KeyEvent e, {
  VoidCallback? onUp,
  required VoidCallback onExit,
}) {
  EvTvHoldScrollScope.maybeOf(context, listen: false)?.handleKeyEvent(e);
  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
  if (a == EvTvAction.left) {
    if (idx > 0 && evTvFocusUsable(nodes[idx - 1])) {
      nodes[idx - 1].requestFocus();
    }
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.right) {
    if (idx + 1 < nodes.length && evTvFocusUsable(nodes[idx + 1])) {
      nodes[idx + 1].requestFocus();
    }
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.up) {
    onUp?.call();
    return KeyEventResult.handled;
  }
  if (a == EvTvAction.down || a == EvTvAction.back) {
    onExit();
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

/// Top slide-down animated host for the unified player drawer slot.
/// Slides in from the top edge (`-slideDu -> 0`) with zero steady-state `Opacity` / `BackdropFilter`.
class EvTvPlayerDrawerHost extends StatefulWidget {
  const EvTvPlayerDrawerHost({
    super.key,
    required this.controller,
    required this.builder,
  });

  final EvTvPlayerController controller;
  final EvTvPlayerDrawerBuilder? builder;

  @override
  State<EvTvPlayerDrawerHost> createState() => _EvTvPlayerDrawerHostState();
}

class _EvTvPlayerDrawerHostState extends State<EvTvPlayerDrawerHost>
    with SingleTickerProviderStateMixin {
  static const double _topDu = 36.0;
  static const double _slideDu = 36.0;

  late final _anim = AnimationController(
    vsync: this,
    duration: EvDurations.normal,
    reverseDuration: EvDurations.fast,
    value: widget.controller.activeDrawer.value != EvTvPlayerDrawerKind.none ? 1.0 : 0.0,
  );
  late final _curve = CurvedAnimation(
    parent: _anim,
    curve: EvCurves.out,
    reverseCurve: EvCurves.soft,
  );
  final GlobalKey _contentKey = GlobalKey();
  late EvTvPlayerDrawerKind _rendered = widget.controller.activeDrawer.value;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _anim.addStatusListener(_onStatus);
    widget.controller.activeDrawer.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(EvTvPlayerDrawerHost old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      old.controller.activeDrawer.removeListener(_onChanged);
      widget.controller.activeDrawer.addListener(_onChanged);
      _onChanged();
    }
  }

  void _onChanged() {
    final next = widget.controller.activeDrawer.value;
    if (next != EvTvPlayerDrawerKind.none) {
      final wasClosed =
          _rendered == EvTvPlayerDrawerKind.none ||
          _anim.status == AnimationStatus.dismissed ||
          _anim.status == AnimationStatus.reverse;
      setState(() {
        _rendered = next;
        if (wasClosed) _animating = true;
      });
      if (wasClosed) _anim.forward();
    } else if (_rendered != EvTvPlayerDrawerKind.none) {
      if (mounted) setState(() => _animating = true);
      _anim.reverse();
    }
  }

  void _onStatus(AnimationStatus s) {
    if (!mounted) return;
    if (s == AnimationStatus.completed && _animating) {
      setState(() => _animating = false);
    } else if (s == AnimationStatus.dismissed) {
      setState(() {
        _animating = false;
        _rendered = EvTvPlayerDrawerKind.none;
      });
    }
  }

  @override
  void dispose() {
    widget.controller.activeDrawer.removeListener(_onChanged);
    _anim.removeStatusListener(_onStatus);
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.controller.activeDrawer.value;
    final value = active != EvTvPlayerDrawerKind.none ? active : _rendered;
    if (value == EvTvPlayerDrawerKind.none ||
        (!_animating && active == EvTvPlayerDrawerKind.none)) {
      return const SizedBox.shrink();
    }
    final built = widget.builder?.call(context, widget.controller, value);
    if (built == null) return const SizedBox.shrink();
    final scale = EvTvScale.of(context);
    final child = RepaintBoundary(key: _contentKey, child: built);

    return Positioned(
      key: Key('ev_tv_player_drawer_slot_${value.name}'),
      top: scale.dp(_topDu),
      left: scale.safeHorizontal,
      right: scale.safeHorizontal,
      child: IgnorePointer(
        ignoring: active == EvTvPlayerDrawerKind.none,
        child: !_animating
            ? child
            : AnimatedBuilder(
                animation: _anim,
                builder: (_, c) {
                  final v = _curve.value;
                  return Transform.translate(
                    offset: Offset(0, -scale.dp(_slideDu) * (1.0 - v)),
                    child: c,
                  );
                },
                child: child,
              ),
      ),
    );
  }
}

/// Horizontal card rail wrapper applying smooth left/right edge fade masks
/// (`ShaderMask` with `BlendMode.dstIn`) only when content overflows on each side.
class EvTvDrawerFadeRail extends StatefulWidget {
  const EvTvDrawerFadeRail({
    super.key,
    required this.controller,
    required this.child,
    this.fadeWidthDu = 68.0,
  });

  final ScrollController controller;
  final Widget child;
  final double fadeWidthDu;

  @override
  State<EvTvDrawerFadeRail> createState() => EvTvDrawerFadeRailState();
}

class EvTvDrawerFadeRailState extends State<EvTvDrawerFadeRail> {
  static const double _kThresholdDu = 12.0;
  bool _fadeLeft = false;
  bool _fadeRight = false;

  bool get fadeLeft => _fadeLeft;
  bool get fadeRight => _fadeRight;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncFade);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  @override
  void didUpdateWidget(EvTvDrawerFadeRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_syncFade);
      widget.controller.addListener(_syncFade);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  void _syncFade() {
    if (!mounted || !widget.controller.hasClients) return;
    final pos = widget.controller.position;
    if (!pos.hasContentDimensions) return;
    final threshold = EvTvScale.of(context).dp(_kThresholdDu);
    final left = pos.pixels > threshold;
    final right = pos.pixels < pos.maxScrollExtent - threshold;
    if (left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFade);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context);
    final fadePx = scale.dp(widget.fadeWidthDu);

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _syncFade();
        return false;
      },
      child: ClipRect(
        child: ShaderMask(
          key: const Key('ev_tv_drawer_fade_mask'),
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final w = bounds.width;
            final frac = w > 0 ? (fadePx / w).clamp(0.02, 0.25) : 0.08;
            final List<Color> colors;
            final List<double> stops;
            if (_fadeLeft && _fadeRight) {
              colors = const [
                Color(0x00FFFFFF),
                Color(0xFFFFFFFF),
                Color(0xFFFFFFFF),
                Color(0x00FFFFFF),
              ];
              stops = [0.0, frac, 1.0 - frac, 1.0];
            } else if (_fadeLeft) {
              colors = const [Color(0x00FFFFFF), Color(0xFFFFFFFF)];
              stops = [0.0, frac];
            } else if (_fadeRight) {
              colors = const [Color(0xFFFFFFFF), Color(0x00FFFFFF)];
              stops = [1.0 - frac, 1.0];
            } else {
              colors = const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)];
              stops = const [0.0, 1.0];
            }
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: colors,
              stops: stops,
            ).createShader(bounds);
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// High-opacity solid top drawer surface (`EvTvTokens.solid`, zero `BackdropFilter`)
/// with unified `选集 | 章节 | 人物` segmented tabs and optional trailing season pills.
class EvTvPlayerDrawerShell extends StatefulWidget {
  const EvTvPlayerDrawerShell({
    super.key,
    this.surfaceKey,
    required this.controller,
    required this.activeKind,
    required this.child,
    this.trailingHeader,
    this.onFocusContent,
    this.onTabsExitRight,
    this.onClose,
  });

  final Key? surfaceKey;
  final EvTvPlayerController controller;
  final EvTvPlayerDrawerKind activeKind;
  final Widget child;
  final Widget? trailingHeader;
  final VoidCallback? onFocusContent;
  final VoidCallback? onTabsExitRight;
  final VoidCallback? onClose;

  @override
  State<EvTvPlayerDrawerShell> createState() => EvTvPlayerDrawerShellState();
}

class EvTvPlayerDrawerShellState extends State<EvTvPlayerDrawerShell> {
  final Map<EvTvPlayerDrawerKind, FocusNode> _tabNodes = {};

  List<EvTvPlayerDrawerKind> get _tabs => evTvDrawerTabsFor(widget.controller);

  FocusNode _nodeFor(EvTvPlayerDrawerKind kind) => _tabNodes.putIfAbsent(
    kind,
    () => FocusNode(debugLabel: 'ev_tv_drawer_tab_${kind.name}'),
  );

  /// Moves focus to the currently active segment tab.
  void focusActiveTab() {
    final node = _nodeFor(widget.activeKind);
    if (evTvFocusUsable(node)) node.requestFocus();
  }

  /// Moves focus to the rightmost segment tab (used when pressing Left from the first season pill).
  void focusLastTab() {
    final tabs = _tabs;
    if (tabs.isEmpty) return;
    final node = _nodeFor(tabs.last);
    if (evTvFocusUsable(node)) node.requestFocus();
  }

  void _switchTab(EvTvPlayerDrawerKind next, {required bool keepTabFocus}) {
    if (next == widget.activeKind) return;
    final tab = evTvDrawerTabFromKind(next);
    if (tab == null) return;
    evTvDrawerSessionOf(widget.controller).keepTabFocus = keepTabFocus;
    widget.controller.replaceTop(EvTvPlayerSurface.topDrawer(tab));
  }

  KeyEventResult _handleTabKey(List<EvTvPlayerDrawerKind> tabs, int idx, KeyEvent e) {
    final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
    if (a == EvTvAction.left) {
      if (idx > 0) {
        _switchTab(tabs[idx - 1], keepTabFocus: true);
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.right) {
      if (idx + 1 < tabs.length) {
        _switchTab(tabs[idx + 1], keepTabFocus: true);
      } else {
        widget.onTabsExitRight?.call();
      }
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.down) {
      widget.onFocusContent?.call();
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.up) {
      return KeyEventResult.handled;
    }
    if (a == EvTvAction.back) {
      (widget.onClose ?? widget.controller.back)();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final tabs = _tabs;
    final isPaper = tokens.isPaper;

    final panelBorder = isPaper
        ? const Color(0xFFDEDAD0)
        : const Color.fromRGBO(255, 255, 255, 0.12);
    final pillTrackBg = isPaper
        ? const Color.fromRGBO(20, 20, 19, 0.07)
        : const Color.fromRGBO(255, 255, 255, 0.08);

    return DecoratedBox(
      key: widget.surfaceKey,
      decoration: BoxDecoration(
        color: tokens.solid,
        borderRadius: BorderRadius.circular(scale.dp(24)),
        border: Border.all(color: panelBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: Color.fromRGBO(0, 0, 0, isPaper ? 0.14 : 0.48),
            offset: Offset(0, scale.dp(10)),
            blurRadius: scale.dp(18),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          scale.dp(28),
          scale.dp(22),
          scale.dp(28),
          scale.dp(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  key: const Key('ev_tv_drawer_tabs'),
                  padding: EdgeInsets.all(scale.dp(6)),
                  decoration: BoxDecoration(
                    color: pillTrackBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        EvTvFocusable(
                          key: Key('ev_tv_drawer_tab_${tabs[i].name}'),
                          kind: EvTvFocusKind.tab,
                          enableScale: false,
                          focusNode: _nodeFor(tabs[i]),
                          semanticLabel: evTvDrawerTabLabel(tabs[i]),
                          onActivity: widget.controller.reportActivity,
                          onKeyEvent: (_, e) => _handleTabKey(tabs, i, e),
                          onSelect: () => _switchTab(tabs[i], keepTabFocus: true),
                          builder: (_, focused) {
                            final active = tabs[i] == widget.activeKind;
                            final Color bg;
                            final Color fg;
                            if (focused) {
                              bg = tokens.focusBg;
                              fg = tokens.focusFg;
                            } else if (active) {
                              bg = isPaper ? tokens.activeBg : const Color(0xFFF5F5F7);
                              fg = isPaper ? tokens.activeFg : const Color(0xFF0B0B0D);
                            } else {
                              bg = const Color(0x00000000);
                              fg = tokens.inkMuted;
                            }
                            return AnimatedContainer(
                              duration: EvDurations.fast,
                              curve: EvCurves.out,
                              height: scale.dp(62),
                              padding: EdgeInsets.symmetric(horizontal: scale.dp(26)),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: focused ? tokens.focusRing(scale) : null,
                              ),
                              child: Text(
                                evTvDrawerTabLabel(tabs[i]),
                                maxLines: 1,
                                softWrap: false,
                                style: theme.bodyStyle(
                                  scale.type.label,
                                  fontWeight: (active || focused) ? FontWeight.w700 : FontWeight.w500,
                                  color: fg,
                                  height: 1.05,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                if (widget.trailingHeader != null) ...[
                  SizedBox(width: scale.dp(24)),
                  Expanded(child: widget.trailingHeader!),
                ],
              ],
            ),
            SizedBox(height: scale.dp(20)),
            widget.child,
          ],
        ),
      ),
    );
  }
}
