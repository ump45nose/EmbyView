import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/logic/users/users_logic.dart';
import 'package:moonfin/embyview/ui/kit.dart';

const Color _kTransparent = Color(0x00000000);
const Color _kDangerCinema = Color(0xFFE5484D);
const Color _kDangerPaper = Color(0xFFC8463A);

/// Multi-user "Who's watching?" profile selector mirroring `vProfiles` in
/// `.spec/mockups/proto.js` and `.profiles` / `.pf` in `.spec/mockups/proto.css`.
class EvUsersPage extends StatefulWidget {
  const EvUsersPage({
    super.key,
    this.initialManageMode = false,
    this.onSelected,
    this.onManageUsers,
    this.onAddUser,
    this.onSwitchServer,
    this.onSignedOutToUserPicker,
  });

  final bool initialManageMode;
  final ValueChanged<AccountProfile>? onSelected;
  final VoidCallback? onManageUsers, onAddUser, onSwitchServer, onSignedOutToUserPicker;

  @override State<EvUsersPage> createState() => _EvUsersPageState();
}

class _EvUsersPageState extends State<EvUsersPage> {
  UsersLogic? _logic;
  UsersState? _prevState;

  final _serverCtrl = TextEditingController(), _userCtrl = TextEditingController(), _passwordCtrl = TextEditingController();
  final _serverFocus = FocusNode(debugLabel: 'ev_users_server');
  final _userFocus = FocusNode(debugLabel: 'ev_users_username');
  final _passwordFocus = FocusNode(debugLabel: 'ev_users_password');
  final _initialTileFocus = FocusNode(debugLabel: 'ev_users_initial_tile');
  bool _initialFocusScheduled = false;

  @override
  void didUpdateWidget(EvUsersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialManageMode != widget.initialManageMode ||
        (oldWidget.onAddUser == null) != (widget.onAddUser == null)) {
      final scope = EvScope.maybeOf(context);
      if (scope != null && _logic != null) {
        _rebuildLogic(scope.services);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    if (_logic == null || !_logic!.sameAccounts(scope.services)) {
      _rebuildLogic(scope.services);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        scope.immersion.onCardHoverEnd();
        scope.stage..setMode(EvStageMode.ambient)..setScrollProgress(0.6)..setVeilLifted(false)..clearPreviewBackdrop();
        scope.shell.updateChrome(clearTitlePlate: true, rightActions: const [], hideTabs: true, hideAvatar: true);
      });
    }
  }

  void _rebuildLogic(EmbyViewServices services) {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _passwordCtrl.clear();
    final logic = UsersLogic(
      services: services,
      initialManageMode: widget.initialManageMode,
      onSelected: (profile) => widget.onSelected?.call(profile),
      onSignedOut: () => (widget.onSignedOutToUserPicker ?? EvScope.maybeOf(context)?.shell.onSignedOutToUserPicker)?.call(),
      onAddUser: widget.onAddUser != null ? () => widget.onAddUser?.call() : null,
      onSwitchServer: () => (widget.onSwitchServer ?? EvScope.maybeOf(context)?.shell.onSwitchServer)?.call(),
      onManageUsers: () => widget.onManageUsers?.call(),
    );
    _prevState = logic.state;
    logic.addListener(_onLogicChanged);
    _logic = logic;
  }

  void _onLogicChanged() {
    final logic = _logic;
    if (logic == null) return;
    final prev = _prevState;
    final next = logic.state;
    _prevState = next;
    if (prev == null) return;

    if (prev.formMode != next.formMode) {
      if (next.formMode == UsersFormMode.none) {
        _passwordCtrl.clear();
      } else if (next.formMode == UsersFormMode.password) {
        _passwordCtrl.clear();
        _requestLater(_passwordFocus);
      } else if (next.formMode == UsersFormMode.signIn) {
        if (_serverCtrl.text.isEmpty && (next.snapshot.serverAddress?.isNotEmpty ?? false)) {
          _serverCtrl.text = next.snapshot.serverAddress!;
        }
        _passwordCtrl.clear();
        _requestLater(_serverCtrl.text.isEmpty ? _serverFocus : _userFocus);
      }
    } else if (next.formMode == UsersFormMode.password &&
        prev.passwordProfile?.id != next.passwordProfile?.id) {
      _passwordCtrl.clear();
      _requestLater(_passwordFocus);
    } else if (next.formMode == UsersFormMode.password &&
        prev.busyPhase &&
        !next.busyPhase &&
        next.errorMessage != null) {
      _requestLater(_passwordFocus);
    }
  }

  Future<void> _submitSignIn() async {
    final logic = _logic;
    if (logic == null) return;
    await logic.submitSignIn(
      address: _serverCtrl.text,
      username: _userCtrl.text,
      password: _passwordCtrl.text,
    );
    if (!mounted) return;
    final err = logic.state.errorMessage;
    if (err == null &&
        logic.state.formMode == UsersFormMode.none &&
        logic.state.snapshot.phase == AccountPhase.signedIn) {
      _userCtrl.clear();
    } else if (err == '请填写有效的 Emby 服务器地址（如 http://nas.local:8096）。') {
      _serverFocus.requestFocus();
    } else if (err == '请填写用户名。') {
      _userFocus.requestFocus();
    }
  }

  void _requestLater(FocusNode node) => WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && node.canRequestFocus) node.requestFocus(); });

  @override
  void dispose() {
    _logic?.removeListener(_onLogicChanged);
    _logic?.dispose();
    _serverCtrl.dispose(); _userCtrl.dispose(); _passwordCtrl.dispose();
    _serverFocus.dispose(); _userFocus.dispose(); _passwordFocus.dispose();
    _initialTileFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logic = _logic!;
    return EvGutterScope.quiet(
      child: ListenableBuilder(
        listenable: logic,
        builder: (context, _) => _buildPage(context, logic, logic.state),
      ),
    );
  }

  Widget _buildPage(BuildContext context, UsersLogic logic, UsersState state) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final profiles = state.profiles, currentId = state.snapshot.current?.id, avatarSize = scale.rem(7.5);
    final busyPhase = state.busyPhase;
    final statusLabel = state.statusLabel;
    final prefs = EvScope.maybeOf(context)?.services.preferences.current;
    final rawAddr = state.snapshot.activeAddress?.url ?? state.snapshot.serverAddress;
    final alias = prefs?.serverAliasFor(
      serverId: state.snapshot.current?.serverId ?? profiles.firstOrNull?.serverId,
      serverName: state.snapshot.serverName,
      serverAddress: rawAddr,
    );
    final hasServer = (alias?.trim().isNotEmpty ?? false) ||
        (state.snapshot.serverName?.trim().isNotEmpty ?? false) ||
        (rawAddr?.trim().isNotEmpty ?? false);
    final serverName = hasServer
        ? resolveServerDisplayName(alias: alias, reportedName: state.snapshot.serverName)
        : '';
    final displayAddr = formatServerAddressForDisplay(rawAddr ?? '');
    final serverLabel = [
      if (serverName.isNotEmpty) serverName,
      if (displayAddr.isNotEmpty) displayAddr,
    ].join(' · ');
    final manageMode = state.manageMode;
    final formMode = state.formMode;

    final hasEscAction = formMode != UsersFormMode.none || state.confirmRemoveProfileId != null || manageMode;
    final initialProfileIdx = profiles.isEmpty
        ? -1
        : (() {
            final curIdx = currentId == null ? -1 : profiles.indexWhere((p) => p.id == currentId);
            return curIdx >= 0 ? curIdx : 0;
          })();
    if (!_initialFocusScheduled &&
        !manageMode &&
        formMode == UsersFormMode.none &&
        !busyPhase) {
      _initialFocusScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final curFocus = FocusManager.instance.primaryFocus;
        final alreadyInside = curFocus != null &&
            curFocus is! FocusScopeNode &&
            curFocus.context?.findAncestorWidgetOfExactType<EvUsersPage>() == widget;
        if (!alreadyInside && _initialTileFocus.canRequestFocus) {
          _initialTileFocus.requestFocus();
        }
      });
    }

    return Shortcuts(
      shortcuts: formMode == UsersFormMode.none ? const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(TraversalDirection.left),
        SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(TraversalDirection.right),
        SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(TraversalDirection.up),
        SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(TraversalDirection.down),
      } : const {},
      child: CallbackShortcuts(
        bindings: {if (hasEscAction) const SingleActivator(LogicalKeyboardKey.escape): logic.handleBack},
        child: FocusTraversalGroup(
          child: SizedBox.expand(
            key: const Key('ev_users_page'),
            child: LayoutBuilder(
              builder: (_, c) => SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: scale.gutter, vertical: scale.rem(3.0)),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: (c.maxHeight - scale.rem(6.0)).clamp(0.0, double.infinity)),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                      Text(
                        manageMode ? '管理$evThisDevice上的账号' : '谁在看？',
                        key: const Key('ev_users_title'),
                        textAlign: TextAlign.center,
                        style: theme.displayStyle(scale.font(2.75)),
                      ),
                      SizedBox(height: scale.rem(3.0)),
                      Wrap(
                        key: const Key('ev_users_list'),
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.start,
                        spacing: scale.rem(3.0),
                        runSpacing: scale.rem(2.0),
                        children: [
                          for (var i = 0; i < profiles.length; i++)
                            ConstrainedBox(
                              constraints: BoxConstraints(minWidth: scale.rem(9.0)),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _EvUserTile(
                                    key: Key('ev_users_profile_${profiles[i].id}'),
                                    label: profiles[i].displayName,
                                    subtitle: state.switchingProfileId == profiles[i].id
                                        ? '切换中…'
                                        : (currentId == profiles[i].id ? '当前' : null),
                                    subtitleKey: currentId == profiles[i].id
                                        ? Key('ev_users_current_${profiles[i].id}')
                                        : null,
                                    avatarSize: avatarSize,
                                    enabled: !busyPhase,
                                    interactive: !manageMode,
                                    focusNode: !manageMode && i == initialProfileIdx ? _initialTileFocus : null,
                                    onActivate: () => unawaited(logic.activateProfile(profiles[i])),
                                    avatar: EvAvatarButton(profile: profiles[i], size: avatarSize, colorIndex: i),
                                  ),
                                  if (manageMode) ...[
                                    SizedBox(height: scale.rem(1.0)),
                                    if (state.confirmRemoveProfileId == profiles[i].id)
                                      _buildRemoveConfirmCard(theme, scale, logic, profiles[i], busyPhase)
                                    else
                                      _EvRemovePillButton(
                                        key: Key('ev_users_remove_btn_${profiles[i].id}'),
                                        label: currentId == profiles[i].id ? '退出并移出' : '移出本机',
                                        enabled: !busyPhase,
                                        onTap: () => logic.requestRemove(profiles[i]),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          if (!manageMode)
                            _EvUserTile(
                              key: const Key('ev_users_add_btn'),
                              label: '添加用户',
                              avatarSize: avatarSize,
                              enabled: !busyPhase,
                              focusNode: initialProfileIdx < 0 ? _initialTileFocus : null,
                              onActivate: logic.addUser,
                              avatar: Container(
                                width: avatarSize,
                                height: avatarSize,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: theme.fill3, width: 2.0)),
                                child: EvIcon(EvIcons.plus, size: scale.rem(2.75), color: theme.ink3),
                              ),
                            ),
                        ],
                      ),
                      if (statusLabel != null) ...[
                        SizedBox(height: scale.rem(1.75)),
                        Text(statusLabel, key: const Key('ev_users_status'), style: theme.bodyStyle(scale.font(0.9375), fontWeight: FontWeight.w500, color: theme.ink2)),
                      ],
                      if (state.errorMessage != null) ...[SizedBox(height: scale.rem(1.5)), _buildErrorBanner(theme, scale, logic, state, state.errorMessage!)],
                      if (formMode != UsersFormMode.none) ...[SizedBox(height: scale.rem(1.75)), _buildInlineForm(theme, scale, logic, state, busyPhase)],
                      SizedBox(height: scale.rem(3.0)),
                      Wrap(
                        key: const Key('ev_users_footer'),
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: scale.rem(0.625),
                        runSpacing: scale.rem(0.625),
                        children: [
                          Padding(
                            key: const Key('ev_users_server_info'),
                            padding: EdgeInsets.only(right: scale.rem(0.75)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                EvIcon(EvIcons.server, size: scale.rem(1.125), color: theme.ink3),
                                SizedBox(width: scale.rem(0.5)),
                                Text(
                                  serverLabel.isNotEmpty ? serverLabel : '未配置服务器',
                                  style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3),
                                ),
                              ],
                            ),
                          ),
                          if (manageMode)
                            EvButton.primary(
                              key: const Key('ev_users_manage_btn'),
                              label: '完成',
                              small: true,
                              onPressed: busyPhase ? null : logic.toggleManageMode,
                            )
                          else ...[
                            EvButton.ghost(
                              key: const Key('ev_users_manage_btn'),
                              icon: EvIcons.edit,
                              label: '管理',
                              small: true,
                              onPressed: busyPhase ? null : logic.toggleManageMode,
                            ),
                            EvButton.ghost(
                              key: const Key('ev_users_switch_server_btn'),
                              icon: EvIcons.server,
                              label: '换服务器',
                              small: true,
                              onPressed: busyPhase ? null : logic.switchServer,
                            ),
                          ],
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRemoveConfirmCard(EvTheme theme, EvScale scale, UsersLogic logic, AccountProfile profile, bool busy) {
    return SizedBox(
      width: scale.rem(16.0),
      child: EvGlass(
        key: Key('ev_users_remove_confirm_${profile.id}'),
        borderRadius: BorderRadius.circular(scale.rem(1.0)),
        padding: EdgeInsets.all(scale.rem(1.0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '只删$evThisDevice上保存的登录，服务器上的账号不受影响。',
              textAlign: TextAlign.center,
              style: theme.bodyStyle(scale.font(0.875), color: theme.ink2, height: 1.5),
            ),
            SizedBox(height: scale.rem(0.75)),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _EvDangerPrimaryButton(
                  key: Key('ev_users_remove_confirm_ok_${profile.id}'),
                  label: '移出',
                  onPressed: busy ? null : () => unawaited(logic.confirmRemove()),
                ),
                SizedBox(width: scale.rem(0.5)),
                EvButton.ghost(
                  key: Key('ev_users_remove_confirm_cancel_${profile.id}'),
                  label: '取消',
                  small: true,
                  onPressed: busy ? null : logic.cancelRemove,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(EvTheme theme, EvScale scale, UsersLogic logic, UsersState state, String message) {
    final failed = state.failedProfile;
    final busy = state.busyPhase;
    final danger = theme.isPaper ? _kDangerPaper : _kDangerCinema;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.rem(34.0)),
      child: Container(
        key: const Key('ev_users_error'),
        padding: EdgeInsets.symmetric(horizontal: scale.rem(1.125), vertical: scale.rem(0.75)),
        decoration: BoxDecoration(
          color: danger.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(scale.rem(0.75)),
          border: Border.all(color: danger.withValues(alpha: 0.45), width: 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text(message, style: theme.bodyStyle(scale.font(0.9375), color: danger, height: 1.4))),
          if (failed != null) ...[
            SizedBox(width: scale.rem(0.75)),
            EvButton.ghost(key: const Key('ev_users_retry_btn'), label: '重试', small: true, glass: false, onPressed: busy ? null : () => unawaited(logic.retrySwitch())),
            if (state.formMode != UsersFormMode.password) ...[
              SizedBox(width: scale.rem(0.375)),
              EvButton.ghost(key: const Key('ev_users_enter_password_btn'), label: '输入密码', small: true, glass: false, onPressed: busy ? null : () => logic.openPasswordForm(failed)),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _buildInlineForm(EvTheme theme, EvScale scale, UsersLogic logic, UsersState state, bool busy) {
    final isPw = state.formMode == UsersFormMode.password && state.passwordProfile != null;
    void submit() => isPw ? unawaited(logic.submitPassword(_passwordCtrl.text)) : unawaited(_submitSignIn());
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.rem(28.0)),
      child: EvGlass(
        key: Key(isPw ? 'ev_users_password_form' : 'ev_users_signin_form'),
        borderRadius: BorderRadius.circular(scale.rem(1.125)), padding: EdgeInsets.all(scale.rem(1.25)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(isPw ? '为 ${state.passwordProfile!.displayName} 输入密码' : '添加用户', style: theme.bodyStyle(scale.font(1.0625), fontWeight: FontWeight.w600, color: theme.ink)),
          SizedBox(height: scale.rem(0.875)),
          if (!isPw) ...[
            _EvTextField(key: const Key('ev_users_server_field'), controller: _serverCtrl, focusNode: _serverFocus,
                placeholder: 'Emby 服务器地址（如 http://nas.local:8096）', onSubmitted: (_) => _userFocus.requestFocus()),
            SizedBox(height: scale.rem(0.625)),
            _EvTextField(key: const Key('ev_users_username_field'), controller: _userCtrl, focusNode: _userFocus,
                placeholder: '用户名', onSubmitted: (_) => _passwordFocus.requestFocus()),
            SizedBox(height: scale.rem(0.625)),
          ],
          _EvTextField(key: const Key('ev_users_password_field'), controller: _passwordCtrl, focusNode: _passwordFocus,
              placeholder: isPw ? '密码' : '密码（可留空）', obscureText: true, onSubmitted: (_) => submit()),
          SizedBox(height: scale.rem(1.0)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            EvButton.ghost(key: const Key('ev_users_form_cancel_btn'), label: '取消', small: true, glass: false, onPressed: busy ? null : logic.closeForm),
            SizedBox(width: scale.rem(0.625)),
            EvButton.primary(key: const Key('ev_users_form_submit_btn'), label: isPw ? '验证并切换' : '登录', small: true, onPressed: busy ? null : submit),
          ]),
        ]),
      ),
    );
  }
}

class _EvRemovePillButton extends StatefulWidget {
  const _EvRemovePillButton({super.key, required this.label, required this.enabled, required this.onTap});
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  @override State<_EvRemovePillButton> createState() => _EvRemovePillButtonState();
}

class _EvRemovePillButtonState extends State<_EvRemovePillButton> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final hi = widget.enabled && (_hovered || _focused);
    return Semantics(
      button: true, enabled: widget.enabled, label: widget.label,
      child: Focus(
        canRequestFocus: widget.enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!widget.enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onTap : null,
            child: AnimatedContainer(
              duration: EvDurations.fast,
              curve: EvCurves.soft,
              height: scale.rem(2.25),
              padding: EdgeInsets.symmetric(horizontal: scale.rem(0.875)),
              decoration: BoxDecoration(
                color: hi ? theme.fill2 : theme.fill,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _focused ? theme.focusColor : theme.line, width: _focused ? 1.5 : 1.0),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvIcon(EvIcons.x, size: scale.rem(0.875), color: hi ? theme.ink : theme.ink2),
                  SizedBox(width: scale.rem(0.375)),
                  Text(widget.label, style: theme.bodyStyle(scale.font(0.875), color: hi ? theme.ink : theme.ink2)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvDangerPrimaryButton extends StatefulWidget {
  const _EvDangerPrimaryButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override State<_EvDangerPrimaryButton> createState() => _EvDangerPrimaryButtonState();
}

class _EvDangerPrimaryButtonState extends State<_EvDangerPrimaryButton> {
  bool _hovered = false, _focused = false;
  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final bg = theme.isPaper ? _kDangerPaper : _kDangerCinema;
    final radius = BorderRadius.circular(theme.isPaper ? scale.rem(0.625) : 999.0);
    return Semantics(
      button: true, enabled: _enabled, label: widget.label,
      child: Focus(
        canRequestFocus: _enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!_enabled || !evIsActivateKey(e)) return KeyEventResult.ignored;
          widget.onPressed!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _enabled ? widget.onPressed : null,
            child: AnimatedScale(
              scale: (_enabled && (_hovered || _focused)) ? 1.04 : 1.0,
              duration: EvDurations.normal, curve: EvCurves.spring,
              child: Opacity(
                opacity: _enabled ? 1.0 : 0.45,
                child: Container(
                  height: scale.rem(2.375),
                  padding: EdgeInsets.symmetric(horizontal: scale.rem(1.0625)),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: radius,
                    border: _focused ? Border.all(color: theme.focusColor, width: 1.5) : null,
                  ),
                  child: Text(widget.label, style: theme.bodyStyle(scale.font(0.9375), fontWeight: FontWeight.w600, color: const Color(0xFFFFFFFF))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvUserTile extends StatefulWidget {
  const _EvUserTile({
    super.key,
    required this.label,
    required this.avatar,
    required this.avatarSize,
    required this.enabled,
    required this.onActivate,
    this.interactive = true,
    this.focusNode,
    this.subtitle,
    this.subtitleKey,
  });
  final String label;
  final String? subtitle;
  final Key? subtitleKey;
  final Widget avatar;
  final double avatarSize;
  final bool enabled;
  final bool interactive;
  final FocusNode? focusNode;
  final VoidCallback onActivate;
  @override State<_EvUserTile> createState() => _EvUserTileState();
}

class _EvUserTileState extends State<_EvUserTile> {
  bool _hovered = false, _focused = false;
  bool get _canTap => widget.enabled && widget.interactive;
  bool get _highlighted => _canTap && (_hovered || _focused);

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    final lift = _highlighted ? -scale.rem(0.25) : 0.0, ringScale = _highlighted ? 1.08 : 1.0;
    return Semantics(
      button: widget.interactive, enabled: widget.enabled, focused: _focused,
      label: widget.subtitle != null ? '${widget.label}（${widget.subtitle}）' : widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        canRequestFocus: _canTap, onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) { if (!_canTap || !evIsActivateKey(e)) return KeyEventResult.ignored; widget.onActivate(); return KeyEventResult.handled; },
        child: MouseRegion(
          cursor: _canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true), onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: _canTap ? widget.onActivate : null,
            child: Opacity(
              opacity: widget.enabled ? 1.0 : 0.6,
              child: SizedBox(
                width: widget.avatarSize + scale.rem(1.75),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedContainer(
                    duration: EvDurations.medium, curve: EvCurves.out, transformAlignment: Alignment.center,
                    transform: Matrix4.identity()..translateByDouble(0.0, lift, 0.0, 1.0)..scaleByDouble(ringScale, ringScale, 1.0, 1.0),
                    padding: const EdgeInsets.all(3.0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle, color: _highlighted ? theme.bg : _kTransparent,
                      border: Border.all(
                        color: _highlighted ? (_focused ? theme.focusColor : theme.ink) : _kTransparent,
                        width: scale.isBig && _focused ? 4.0 : 3.0,
                      ),
                      boxShadow: _highlighted
                          ? [
                              if (_focused)
                                BoxShadow(
                                  color: theme.focusColor.withValues(alpha: scale.isBig ? 0.35 : 0.25),
                                  spreadRadius: scale.rem(0.2),
                                  blurRadius: 0,
                                ),
                              ...theme.cardShadowHi,
                            ]
                          : null,
                    ),
                    child: widget.avatar,
                  ),
                  SizedBox(height: scale.rem(1.0)),
                  Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                      style: theme.bodyStyle(scale.font(1.1875), fontWeight: FontWeight.w500, color: _highlighted ? theme.ink : theme.ink2)),
                  if (widget.subtitle != null) ...[
                    SizedBox(height: scale.rem(0.25)),
                    Text(widget.subtitle!, key: widget.subtitleKey, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                        style: theme.bodyStyle(scale.font(0.875), color: theme.ink3)),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvTextField extends StatelessWidget {
  const _EvTextField({super.key, required this.controller, required this.focusNode, required this.placeholder, this.obscureText = false, this.onSubmitted});
  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;
  final bool obscureText;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvScale.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque, onTap: focusNode.requestFocus,
      child: ListenableBuilder(
        listenable: Listenable.merge([focusNode, controller]),
        builder: (_, _) {
          final focused = focusNode.hasFocus;
          final border = focused ? (theme.isPaper ? theme.brand : theme.ink2) : theme.line;
          return Container(
            height: scale.rem(2.75), padding: EdgeInsets.symmetric(horizontal: scale.rem(0.875)), alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(scale.rem(0.625)), border: Border.all(color: border, width: focused ? 1.75 : 1.0)),
            child: Stack(alignment: Alignment.centerLeft, children: [
              if (controller.text.isEmpty)
                IgnorePointer(child: Text(placeholder, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.font(0.9375), color: theme.ink3))),
              EditableText(
                controller: controller, focusNode: focusNode, obscureText: obscureText, maxLines: 1,
                onSubmitted: onSubmitted, style: theme.bodyStyle(scale.font(1.0), color: theme.ink),
                cursorColor: theme.isPaper ? theme.brand : theme.ink, backgroundCursorColor: theme.ink4,
                selectionColor: theme.brand.withValues(alpha: 0.28),
              ),
            ]),
          );
        },
      ),
    );
  }
}
