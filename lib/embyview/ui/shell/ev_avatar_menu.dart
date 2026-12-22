import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride, defaultTargetPlatform;
import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_fence.dart';
import 'package:moonfin/embyview/ui/focus/ev_focus_modality.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/theme/ev_controls.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

const _kCinemaGradients = [
  [Color(0xFF7C8CFF), Color(0xFFC86BFF)],
  [Color(0xFFFFB26B), Color(0xFFFF6B8B)],
  [Color(0xFF58D6B0), Color(0xFF3C9CFF)],
];
const _kPaperFills = [Color(0xFFD97757), Color(0xFF6A9BCC), Color(0xFFBCD1CA)];

int _slotFor(AccountProfile? p, int? explicit) {
  if (explicit != null) return explicit.abs() % 3;
  final id = p?.id ?? '';
  if (id.isEmpty || id == 'sfw') return 0;
  var h = 0;
  for (final c in id.codeUnits) { h = (h * 31 + c) & 0x7fffffff; }
  return h % 3;
}

/// Circular avatar button (`.avatar`): prioritizes user photo in both themes;
/// falls back to `EvIcons.faceFor` in paper theme or gradient initial in cinema theme.
class EvAvatarButton extends StatefulWidget {
  const EvAvatarButton({
    super.key, this.profile, this.size, this.colorIndex,
    this.menuOpen = false, this.focusNode, this.onTap,
  });
  final AccountProfile? profile;
  final double? size;
  final int? colorIndex;
  final bool menuOpen;
  final FocusNode? focusNode;
  final VoidCallback? onTap;

  @override
  State<EvAvatarButton> createState() => _EvAvatarButtonState();
}

class _EvAvatarButtonState extends State<EvAvatarButton> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final d = widget.size ?? scale.rem(2.5), slot = _slotFor(widget.profile, widget.colorIndex);
    final isPaper = theme.isPaper;
    final name = widget.profile?.displayName.trim() ?? '';
    final init = name.isEmpty ? 'U' : name.characters.first.toUpperCase();

    Widget fallback() => DecoratedBox(
      decoration: BoxDecoration(
        color: isPaper ? _kPaperFills[slot] : null,
        gradient: isPaper
            ? null
            : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _kCinemaGradients[slot]),
      ),
      child: Center(
        child: isPaper
            ? EvIcon(EvIcons.faceFor(widget.profile?.id ?? 'sfw'), size: d * 0.92, color: const Color(0xFF141413), forcePaper: true)
            : Text(init, style: theme.bodyStyle(math.max(scale.minFontSize, d * 0.42), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF))),
      ),
    );
    final avatar = widget.profile?.avatar;
    final Widget content = avatar != null
        ? Image(
            image: avatar.image,
            fit: BoxFit.cover,
            width: d,
            height: d,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            frameBuilder: (_, child, frame, wasSync) => (wasSync || frame != null) ? child : fallback(),
            errorBuilder: (_, _, _) => fallback(),
          )
        : fallback();

    final showFocusRing = _focused && EvFocusModality.isKeyboardMode(context);
    final circle = Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: showFocusRing
            ? [BoxShadow(color: theme.indBg, spreadRadius: 3.0)]
            : (isPaper ? null : const [BoxShadow(offset: Offset(0, 4), blurRadius: 16, color: Color.fromRGBO(0, 0, 0, 0.25))]),
      ),
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isPaper ? const Color(0xFF141413) : const Color.fromRGBO(255, 255, 255, 0.25),
          width: isPaper ? 1.5 : 1.0,
        ),
      ),
      child: ClipOval(child: SizedBox.expand(child: content)),
    );

    if (widget.onTap == null) return circle;
    return Semantics(
      button: true, focused: _focused, label: '用户',
      child: Focus(
        focusNode: widget.focusNode, onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) { if (!evIsActivateKey(e)) return KeyEventResult.ignored; widget.onTap!(); return KeyEventResult.handled; },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true), onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: widget.onTap,
            child: AnimatedScale(scale: (_hovered || _focused || widget.menuOpen) ? 1.08 : 1.0,
                duration: EvDurations.normal, curve: EvCurves.spring, child: circle),
          ),
        ),
      ),
    );
  }
}

/// Frosted glass account popover menu mirroring `#usermenu.menu.glass`.
class EvAvatarMenu extends StatefulWidget {
  const EvAvatarMenu({
    super.key,
    this.logic,
    this.services,
    this.themeMode,
    this.platform,
    this.onSelectProfile,
    this.onSwitchUsers,
    this.onOpenVocab,
    this.onOpenLook,
    this.onManageZones,
    this.onOpenShortcuts,
    this.onOpenSettings,
    this.onSignOut,
    this.onDismiss,
  });
  final ShellLogic? logic;
  final EmbyViewServices? services;
  final ThemeMode? themeMode;
  final TargetPlatform? platform;
  final ValueChanged<AccountProfile>? onSelectProfile;
  final VoidCallback? onSwitchUsers, onOpenVocab, onOpenLook, onManageZones, onOpenShortcuts, onOpenSettings, onSignOut, onDismiss;

  @override
  State<EvAvatarMenu> createState() => _EvAvatarMenuState();
}

class _EvAvatarMenuState extends State<EvAvatarMenu> {
  ShellLogic? _ownedLogic;
  EmbyViewServices? _boundServices;
  String? _boundSessionId;
  EvScope? _scope;

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.cinema => '影院',
    ThemeMode.paper => '纸面',
    ThemeMode.automatic => '昼夜自动',
  };

  String? _settingsShortcutLabel(ShortcutBindings? shortcuts) {
    final effectivePlatform =
        widget.platform ?? debugDefaultTargetPlatformOverride ?? defaultTargetPlatform;
    if (effectivePlatform != TargetPlatform.macOS &&
        effectivePlatform != TargetPlatform.windows &&
        effectivePlatform != TargetPlatform.linux) {
      return null;
    }
    final binding = shortcuts != null
        ? shortcuts.bindingFor(ShortcutAction.openSettings)
        : shortcutActionSpec(ShortcutAction.openSettings).defaultBinding;
    if (binding == null) return null;
    if (effectivePlatform == TargetPlatform.macOS) {
      return binding.toKeycapSpec();
    }
    final keyToken = binding.toKeycapSpec().split(' ').last;
    final parts = <String>[
      if (binding.meta || binding.control) 'Ctrl',
      if (binding.alt) 'Alt',
      if (binding.shift) 'Shift',
      keyToken,
    ];
    return parts.join(' + ');
  }

  Widget _divider(EvTheme theme, EvScale scale) => Padding(
    padding: EdgeInsets.symmetric(horizontal: scale.rem(0.5), vertical: scale.rem(0.375)),
    child: SizedBox(height: 1, child: ColoredBox(color: theme.line)),
  );

  void _onNavigate(ShellDestination dest, String? serverId) {
    if (!mounted) return;
    switch (dest) {
      case ShellDestination.loginUsers:
        (widget.onSignOut ?? _scope?.shell.onSignedOutToUserPicker)?.call();
      case ShellDestination.users:
        widget.onSwitchUsers?.call();
      case ShellDestination.loginServer:
      case ShellDestination.home:
      case ShellDestination.accountSettings:
        break;
    }
  }

  void _syncLogic(BuildContext context) {
    _scope = EvScope.maybeOf(context);
    if (widget.logic != null) {
      _ownedLogic?.dispose();
      _ownedLogic = null;
      _boundServices = null;
      _boundSessionId = null;
      return;
    }
    final services = widget.services ?? _scope?.services;
    assert(services != null, 'EvAvatarMenu requires either logic, services, or an ancestor EvScope.');
    if (_ownedLogic == null ||
        !identical(_boundServices, services) ||
        _boundSessionId != services!.sessionId) {
      _ownedLogic?.dispose();
      _boundServices = services;
      _boundSessionId = services!.sessionId;
      _ownedLogic = ShellLogic(services: services, onNavigate: _onNavigate);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLogic(context);
  }

  @override
  void didUpdateWidget(EvAvatarMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.logic, widget.logic) ||
        !identical(oldWidget.services, widget.services) ||
        oldWidget.services?.sessionId != widget.services?.sessionId) {
      _syncLogic(context);
    }
  }

  @override
  void dispose() {
    _ownedLogic?.dispose();
    _ownedLogic = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final scope = EvScope.maybeOf(context);
    final logic = widget.logic ?? _ownedLogic!;
    final openVocabCallback = widget.onOpenVocab ?? scope?.shell.onOpenVocab;
    final openLookCallback = widget.onOpenLook ?? scope?.shell.onOpenLook;
    return ListenableBuilder(
      listenable: logic,
      builder: (context, _) {
        final state = logic.state;
        final current = state.account.current;
        final profiles = state.profiles;
        final serverTitle = state.serverName;
        final serverSub = state.connectionLabel;
        final vocabCount = state.vocabCount;
        final effectiveThemeMode = widget.themeMode ?? state.preferences.theme;

        return SizedBox(
          width: scale.rem(15.5),
          child: EvGlass(
            key: const Key('ev_avatar_menu'),
            borderRadius: BorderRadius.circular(scale.rem(1.0)),
            padding: EdgeInsets.all(scale.rem(0.375)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  key: const Key('ev_avatar_menu_server_header'),
                  padding: EdgeInsets.fromLTRB(
                    scale.rem(0.75),
                    scale.rem(0.625),
                    scale.rem(0.75),
                    scale.rem(0.5),
                  ),
                  child: Row(
                    children: [
                      EvIcon(EvIcons.server, size: scale.rem(1.125), color: theme.ink3),
                      SizedBox(width: scale.rem(0.75)),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              serverTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyStyle(
                                scale.font(0.9375),
                                fontWeight: FontWeight.w600,
                                color: theme.ink,
                              ),
                            ),
                            SizedBox(height: scale.rem(0.125)),
                            Text(
                              serverSub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodyStyle(scale.font(0.8125), color: theme.ink3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _divider(theme, scale),
                if (profiles.isNotEmpty) ...[
                  for (var i = 0; i < profiles.length; i++)
                    _EvMenuItem(
                      key: Key('ev_avatar_menu_profile_${profiles[i].id}'),
                      leading: EvAvatarButton(profile: profiles[i], size: scale.rem(1.75), colorIndex: i),
                      label: profiles[i].displayName,
                      trailing: current?.id == profiles[i].id
                          ? EvIcon(EvIcons.check, size: scale.rem(1.0), color: theme.ink)
                          : null,
                      onTap: () {
                        final target = profiles[i];
                        widget.onDismiss?.call();
                        if (widget.onSelectProfile != null) {
                          widget.onSelectProfile!(target);
                        } else {
                          unawaited(logic.selectProfile(target));
                        }
                      },
                    ),
                  _divider(theme, scale),
                ],
                _EvMenuItem(
                  key: const Key('ev_avatar_menu_users'),
                  leading: EvIcon(EvIcons.users, size: scale.rem(1.125), color: theme.ink),
                  label: '切换用户…',
                  onTap: () {
                    widget.onDismiss?.call();
                    widget.onSwitchUsers?.call();
                  },
                ),
                if (openVocabCallback != null)
                  _EvMenuItem(
                    key: const Key('ev_avatar_menu_vocab'),
                    leading: EvIcon(EvIcons.book, size: scale.rem(1.125), color: theme.ink),
                    label: '生词本',
                    shortcut: vocabCount > 0 ? '$vocabCount 词' : null,
                    onTap: () {
                      widget.onDismiss?.call();
                      openVocabCallback();
                    },
                  ),
                _EvMenuItem(
                  key: const Key('ev_avatar_menu_look'),
                  leading: EvIcon(EvIcons.palette, size: scale.rem(1.125), color: theme.ink),
                  label: '外观',
                  shortcut: _themeModeLabel(effectiveThemeMode),
                  onTap: () {
                    widget.onDismiss?.call();
                    openLookCallback?.call();
                  },
                ),
                if (widget.onManageZones != null)
                  _EvMenuItem(
                    key: const Key('ev_avatar_menu_zones'),
                    leading: EvIcon(EvIcons.zones, size: scale.rem(1.125), color: theme.ink),
                    label: '分区',
                    onTap: () {
                      widget.onDismiss?.call();
                      widget.onManageZones?.call();
                    },
                  ),
                if (widget.onOpenShortcuts != null)
                  _EvMenuItem(
                    key: const Key('ev_avatar_menu_shortcuts'),
                    leading: EvIcon(EvIcons.keyboard, size: scale.rem(1.125), color: theme.ink),
                    label: '快捷键',
                    onTap: () {
                      widget.onDismiss?.call();
                      widget.onOpenShortcuts?.call();
                    },
                  ),
                _EvMenuItem(
                  key: const Key('ev_avatar_menu_settings'),
                  leading: EvIcon(EvIcons.gear, size: scale.rem(1.125), color: theme.ink),
                  label: '设置',
                  shortcut: _settingsShortcutLabel(state.preferences.shortcuts),
                  onTap: () {
                    widget.onDismiss?.call();
                    widget.onOpenSettings?.call();
                  },
                ),
                _divider(theme, scale),
                _EvMenuItem(
                  key: const Key('ev_avatar_menu_logout'),
                  leading: EvIcon(EvIcons.logout, size: scale.rem(1.125), color: theme.ink),
                  label: '退出登录',
                  onTap: () {
                    widget.onDismiss?.call();
                    unawaited(logic.signOut());
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EvMenuItem extends StatefulWidget {
  const _EvMenuItem({super.key, required this.leading, required this.label, this.shortcut, this.trailing, required this.onTap});
  final Widget leading;
  final String label;
  final String? shortcut;
  final Widget? trailing;
  final VoidCallback onTap;
  @override
  State<_EvMenuItem> createState() => _EvMenuItemState();
}

class _EvMenuItemState extends State<_EvMenuItem> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    return Semantics(
      button: true, label: widget.label,
      child: Focus(
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) { if (!evIsActivateKey(e)) return KeyEventResult.ignored; widget.onTap(); return KeyEventResult.handled; },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true), onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150), curve: EvCurves.soft,
              padding: EdgeInsets.symmetric(horizontal: scale.rem(0.75), vertical: scale.rem(0.6875)),
              decoration: BoxDecoration(
                color: (_hovered || _focused) ? theme.fill2 : const Color(0x00000000),
                borderRadius: BorderRadius.circular(scale.rem(0.625)),
              ),
              child: Row(
                children: [
                  widget.leading, SizedBox(width: scale.rem(0.75)),
                  Expanded(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(scale.font(0.9375), fontWeight: FontWeight.w500, color: theme.ink))),
                  if (widget.shortcut != null) Text(widget.shortcut!, style: theme.bodyStyle(scale.font(0.8125), color: theme.ink3)),
                  if (widget.trailing != null) widget.trailing!,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated overlay host for [EvAvatarMenu] mirroring `.menu` in
/// `mockups/proto/proto.css` (`opacity .2s var(--soft)`, `translateY(-.375rem)
/// scale(.97) -> none .35s var(--out)`, `transform-origin: top right`; reverse
/// on close) while keeping [EvFocusFence] mounted across the entire closing
/// animation so Esc / directional keys / LB/RB cannot leak to underlying pages.
class EvAvatarMenuOverlay extends StatefulWidget {
  const EvAvatarMenuOverlay({
    super.key,
    required this.open,
    this.scopeNode,
    this.anchorRect,
    required this.onDismiss,
    this.onClosed,
    required this.child,
  });

  final bool open;
  final FocusScopeNode? scopeNode;
  final Rect? anchorRect;
  final VoidCallback onDismiss;
  final VoidCallback? onClosed;
  final Widget child;

  @override
  State<EvAvatarMenuOverlay> createState() => _EvAvatarMenuOverlayState();
}

class _EvAvatarMenuOverlayState extends State<EvAvatarMenuOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final CurvedAnimation _fadeAnim;
  late final CurvedAnimation _transformAnim;
  bool _mountedOverlay = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: EvDurations.normal,
      reverseDuration: EvDurations.normal,
    )..addStatusListener(_onAnimStatus);
    const fadeRatio = 200.0 / 350.0;
    _fadeAnim = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.0, fadeRatio, curve: EvCurves.soft),
      reverseCurve: Interval(1.0 - fadeRatio, 1.0, curve: EvCurves.soft.flipped),
    );
    _transformAnim = CurvedAnimation(
      parent: _ctrl,
      curve: EvCurves.out,
      reverseCurve: EvCurves.out.flipped,
    );
    if (widget.open) {
      _mountedOverlay = true;
      _ctrl.forward(from: 0.0);
    }
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.open && _mountedOverlay) {
      if (mounted) {
        setState(() => _mountedOverlay = false);
      } else {
        _mountedOverlay = false;
      }
      widget.onClosed?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && !widget.open && _mountedOverlay) {
      _ctrl.value = 0.0;
      _mountedOverlay = false;
      widget.onClosed?.call();
    }
  }

  @override
  void didUpdateWidget(EvAvatarMenuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.open && !oldWidget.open) {
      _mountedOverlay = true;
      if (disableAnim) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward();
      }
    } else if (!widget.open && oldWidget.open) {
      if (disableAnim || _ctrl.value <= 0.0) {
        _ctrl.value = 0.0;
        _mountedOverlay = false;
        widget.onClosed?.call();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeStatusListener(_onAnimStatus);
    _fadeAnim.dispose();
    _transformAnim.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_mountedOverlay && !widget.open) return const SizedBox.shrink();
    final scale = EvScale.of(context);
    final dyPx = scale.rem(0.375);
    final anchorRect = widget.anchorRect;
    final menuFence = EvFocusFence(
      key: const Key('ev_avatar_menu_fence'),
      debugLabel: 'ev_avatar_menu_fence',
      scopeNode: widget.scopeNode,
      autofocus: widget.open,
      onDismiss: widget.open ? widget.onDismiss : () {},
      child: IgnorePointer(
        ignoring: !widget.open,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, child) {
            final op = _fadeAnim.value.clamp(0.0, 1.0);
            final tr = _transformAnim.value;
            return Opacity(
              opacity: op,
              child: Transform.translate(
                offset: Offset(0, -(1.0 - tr) * dyPx),
                child: Transform.scale(
                  scale: 0.97 + 0.03 * tr,
                  alignment: anchorRect != null ? Alignment.bottomLeft : Alignment.topRight,
                  child: child,
                ),
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );

    Rect? localAnchor = anchorRect;
    if (localAnchor != null) {
      final ro = context.findRenderObject();
      if (ro is RenderBox && ro.hasSize) {
        localAnchor = Rect.fromPoints(
          ro.globalToLocal(localAnchor.topLeft),
          ro.globalToLocal(localAnchor.bottomRight),
        );
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.open)
          Positioned.fill(
            child: EvModalScrim(
              key: const Key('ev_avatar_menu_scrim'),
              onDismiss: widget.onDismiss,
            ),
          ),
        if (localAnchor != null)
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _EvAnchoredMenuLayoutDelegate(
                anchorRect: localAnchor,
                gap: scale.rem(0.75),
              ),
              child: menuFence,
            ),
          )
        else
          Positioned(
            right: scale.rem(1.5),
            top: scale.rem(4.0),
            child: menuFence,
          ),
      ],
    );
  }
}

class _EvAnchoredMenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _EvAnchoredMenuLayoutDelegate({
    required this.anchorRect,
    required this.gap,
  });

  final Rect anchorRect;
  final double gap;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxLeft = math.max(0.0, size.width - childSize.width);
    final left = (anchorRect.right + gap).clamp(0.0, maxLeft).toDouble();
    final maxTop = math.max(0.0, size.height - childSize.height);
    final minTop = math.min(gap, maxTop);
    final idealTop = anchorRect.bottom - childSize.height;
    final top = idealTop.clamp(minTop, maxTop).toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_EvAnchoredMenuLayoutDelegate oldDelegate) =>
      oldDelegate.anchorRect != anchorRect || oldDelegate.gap != gap;
}
