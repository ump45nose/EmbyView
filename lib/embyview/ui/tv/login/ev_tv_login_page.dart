import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/login/login_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/login/ev_login_models.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/focus.dart';
import 'package:moonfin/embyview/ui/tv/kit/kit.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/users/ev_tv_profile_avatar.dart';

/// Five-step TV login page (`server`, `cert`, `fail`, `users`, `pass`) aligned
/// with `b14-login-server.png` and `proto.js:2897-2933`.
class EvTvLoginPage extends StatefulWidget {
  const EvTvLoginPage({
    super.key,
    this.services,
    this.backend,
    this.voice,
    this.preferences,
    this.initialStep = EvLoginStep.server,
    this.initialServerId,
    this.initialAddress,
    this.initialServer,
    this.initialDiscoveredServers,
    this.initialUsers,
    this.initialSelectedUser,
    this.initialPassword,
    this.initialCertChallenge,
    this.initialFailure,
    this.initialRememberPassword = true,
    this.onStepChanged,
    this.onSignedIn,
  });

  factory EvTvLoginPage.fromRoute(
    EvTvLoginRoute route, {
    Key? key,
    EmbyViewServices? services,
    EvLoginBackend? backend,
    VoidCallback? onSignedIn,
  }) => EvTvLoginPage(
    key: key,
    services: services,
    backend: backend,
    initialStep: EvLoginStep.values.where((s) => s.name == route.initialStep).firstOrNull ?? EvLoginStep.server,
    initialServerId: route.serverId,
    onSignedIn: onSignedIn,
  );

  final EmbyViewServices? services;
  final EvLoginBackend? backend;
  final VoiceInput? voice;
  final EmbyViewPreferences? preferences;
  final EvLoginStep initialStep;
  final String? initialServerId, initialAddress, initialPassword;
  final EvConnectedServer? initialServer;
  final List<EvDiscoveredServer>? initialDiscoveredServers;
  final List<EvLoginUser>? initialUsers;
  final EvLoginUser? initialSelectedUser;
  final EvCertChallenge? initialCertChallenge;
  final EvConnectFailure? initialFailure;
  final bool initialRememberPassword;
  final ValueChanged<EvLoginStep>? onStepChanged;
  final VoidCallback? onSignedIn;

  @override
  State<EvTvLoginPage> createState() => EvTvLoginPageState();
}

class EvTvLoginPageState extends State<EvTvLoginPage> {
  late LoginLogic _logic;
  LoginState? _prevState;

  final _addressCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _addressFocus = FocusNode(debugLabel: 'ev_tv_login_address');
  final _usernameFocus = FocusNode(debugLabel: 'ev_tv_login_username');
  final _passwordFocus = FocusNode(debugLabel: 'ev_tv_login_password');
  EvTvNavController? _boundNav;

  VoiceInput? _voiceOf(BuildContext context) =>
      widget.voice ?? widget.services?.voice ?? EvTvScope.maybeOf(context)?.services.voice;

  VoidCallback _activityOf(BuildContext context) => () {
    widget.services?.idle?.activity();
    EvTvScope.maybeOf(context)?.reportActivity();
  };

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nav = EvTvScope.maybeOf(context)?.nav;
    if (!identical(_boundNav, nav)) {
      if (_boundNav != null && _boundNav!.currentEntry.onLocalBack == handleBack) {
        _boundNav!.currentEntry.onLocalBack = null;
      }
      _boundNav = nav;
      if (nav != null && nav.current is EvTvLoginRoute) {
        nav.currentEntry.onLocalBack = handleBack;
      }
    }
  }

  void _initLogic() {
    final effectiveStep =
        (widget.initialStep == EvLoginStep.users || widget.initialStep == EvLoginStep.pass) &&
            widget.initialServer == null &&
            widget.backend == null
        ? EvLoginStep.server
        : widget.initialStep;

    _logic = LoginLogic(
      backend:
          widget.backend ??
          EvDemoLoginBackend(
            discovered: widget.initialDiscoveredServers ?? const [],
            defaultServer: widget.initialServer ?? EvLoginDemoData.server,
            users: widget.initialUsers ?? EvLoginDemoData.users,
          ),
      initialStep: effectiveStep,
      initialServerId: widget.initialServerId,
      initialAddress: widget.initialAddress,
      initialServer: widget.initialServer,
      initialDiscoveredServers: widget.initialDiscoveredServers,
      initialUsers: widget.initialUsers ?? const [],
      initialSelectedUser: widget.initialSelectedUser,
      initialCertChallenge: widget.initialCertChallenge,
      initialFailure: widget.initialFailure,
      initialRememberPassword: widget.initialRememberPassword,
      onSignedIn: () => widget.onSignedIn?.call(),
    );
    _prevState = _logic.state;
    _logic.addListener(_onLogicChanged);

    final st = _logic.state;
    if (st.address.isNotEmpty) {
      _addressCtrl.text = st.address;
    } else {
      _addressCtrl.clear();
    }

    if (st.step == EvLoginStep.pass) {
      _passwordCtrl.text = widget.initialPassword ?? '';
      _focusLater(st.manualUserMode ? _usernameFocus : _passwordFocus);
    } else {
      _passwordCtrl.clear();
    }

    if (widget.backend != null) {
      unawaited(_logic.initialize());
    }
  }

  void _onLogicChanged() {
    final prev = _prevState;
    final next = _logic.state;
    _prevState = next;
    if (prev == null) return;

    if (prev.address != next.address &&
        next.address.isNotEmpty &&
        _addressCtrl.text != next.address) {
      _addressCtrl.text = next.address;
    }

    if (prev.step != next.step) {
      widget.onStepChanged?.call(next.step);
      if (next.step == EvLoginStep.pass) {
        _passwordCtrl.clear();
        if (next.manualUserMode) {
          if (!prev.manualUserMode) _usernameCtrl.clear();
          _focusLater(_usernameFocus);
        } else {
          _focusLater(_passwordFocus);
        }
      } else if (next.step == EvLoginStep.server) {
        _passwordCtrl.clear();
        _focusLater(_addressFocus);
      } else if (next.step == EvLoginStep.users) {
        _passwordCtrl.clear();
      }
    } else if (next.step == EvLoginStep.pass) {
      if (prev.manualUserMode != next.manualUserMode) {
        _passwordCtrl.clear();
        if (next.manualUserMode) {
          _usernameCtrl.clear();
          _focusLater(_usernameFocus);
        } else {
          _focusLater(_passwordFocus);
        }
      } else if (prev.selectedUser?.id != next.selectedUser?.id &&
          !next.manualUserMode) {
        _passwordCtrl.clear();
        _focusLater(_passwordFocus);
      } else if (prev.busy &&
          !next.busy &&
          next.authError != null &&
          !next.manualUserMode) {
        _focusLater(_passwordFocus);
      }
    }

    if (prev.authError != next.authError && next.authError == '请先输入用户名。') {
      _focusLater(_usernameFocus);
    }
  }

  @override
  void didUpdateWidget(EvTvLoginPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialStep != widget.initialStep ||
        oldWidget.initialServer != widget.initialServer ||
        oldWidget.initialServerId != widget.initialServerId ||
        oldWidget.initialSelectedUser != widget.initialSelectedUser ||
        oldWidget.initialCertChallenge != widget.initialCertChallenge ||
        oldWidget.initialFailure != widget.initialFailure ||
        oldWidget.initialAddress != widget.initialAddress ||
        oldWidget.initialPassword != widget.initialPassword) {
      _logic.removeListener(_onLogicChanged);
      _logic.dispose();
      _initLogic();
    }
  }

  void _focusLater(FocusNode n) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && n.canRequestFocus) n.requestFocus();
  });

  bool handleBack() => _logic.handleBack();

  @override
  void dispose() {
    if (_boundNav != null && _boundNav!.currentEntry.onLocalBack == handleBack) {
      _boundNav!.currentEntry.onLocalBack = null;
    }
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    _addressCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _addressFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (EvTvScope.maybeOf(context) != null) return Builder(builder: _buildRoot);
    final prefs = widget.preferences ?? widget.services?.preferences;
    if (prefs != null) return EvThemeScope(preferences: prefs, child: Builder(builder: _buildRoot));
    if (EvTheme.of(context).isPaper) return Builder(builder: _buildRoot);
    return EvThemeScope(themeMode: ThemeMode.cinema, child: Builder(builder: _buildRoot));
  }

  Widget _buildRoot(BuildContext context) {
    return EvIconStrokeScope(
      strokeScale: EvTvScale.iconStrokeScale,
      child: ListenableBuilder(
        listenable: _logic,
        builder: (context, _) => _buildPage(context, _logic.state),
      ),
    );
  }

  Widget _buildPage(BuildContext context, LoginState state) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final act = _activityOf(context);
    final isUserPhase = state.step == EvLoginStep.users || state.step == EvLoginStep.pass;

    return Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: (_, e) =>
          EvTvGamepadMapper.isBackEvent(e, isEditingText: EvTvGamepadMapper.isTextInputFocused()) &&
                  handleBack()
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
      child: Stack(
        key: const Key('ev_tv_login_page'),
        fit: StackFit.expand,
        children: [
          const IgnorePointer(
            child: ExcludeFocus(
              child: _EvTvLoginBrandBackground(),
            ),
          ),
          LayoutBuilder(
            builder: (_, c) => SingleChildScrollView(
              padding: scale.safePadding,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (c.maxHeight - scale.safeVertical * 2).clamp(0.0, double.infinity),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        key: const Key('ev_tv_login_brand'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EvAppIcon(size: scale.dp(64), dark: !theme.isPaper),
                          SizedBox(width: scale.dp(16)),
                          Text(
                            'EmbyView',
                            style: theme.displayStyle(scale.type.title, color: theme.ink),
                          ),
                        ],
                      ),
                      SizedBox(height: scale.dp(36)),
                      isUserPhase
                          ? _buildUsersPhase(context, theme, tokens, scale, act, state)
                          : _buildServerPhase(context, theme, tokens, scale, act, state),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerPhase(
    BuildContext context,
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    VoidCallback act,
    LoginState state,
  ) {
    final voice = _voiceOf(context);
    final discovered = state.discovered;
    final busy = state.busy;
    final scanTitle = state.discovering && discovered.isEmpty
        ? '正在扫描局域网里的 Emby…'
        : (discovered.isNotEmpty
              ? '在局域网里找到 ${discovered.length} 台'
              : '局域网里未找到 Emby 服务器');

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.dp(920)),
      child: EvTvGlass(
        key: const Key('ev_tv_login_server_card'),
        solid: theme.isPaper,
        borderRadius: BorderRadius.circular(scale.dp(28)),
        padding: EdgeInsets.all(scale.dp(40)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '连接到你的 Emby',
              style: theme.displayStyle(scale.type.title, color: theme.ink),
            ),
            SizedBox(height: scale.dp(24)),
            Row(
              children: [
                Container(
                  width: scale.dp(10),
                  height: scale.dp(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: state.discovering ? tokens.accent : theme.ink3,
                  ),
                ),
                SizedBox(width: scale.dp(12)),
                Expanded(
                  child: Text(
                    scanTitle,
                    key: const Key('ev_tv_login_scan_heading'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.body, color: theme.ink3),
                  ),
                ),
                if (!state.discovering && widget.backend != null) ...[
                  SizedBox(width: scale.dp(16)),
                  EvTvPill(
                    key: const Key('ev_tv_login_rescan_btn'),
                    icon: EvIcons.refresh,
                    label: '重新扫描',
                    minHeightDu: 50,
                    horizontalPaddingDu: 18,
                    onActivity: act,
                    onPressed: busy ? null : () => unawaited(_logic.discover()),
                  ),
                ],
              ],
            ),
            for (var i = 0; i < discovered.length; i++) ...[
              SizedBox(height: scale.dp(i == 0 ? 18 : 12)),
              _buildDiscoveredTile(theme, tokens, scale, discovered[i], act, busy),
            ],
            SizedBox(height: scale.dp(28)),
            Text(
              '或者输入地址',
              style: theme.bodyStyle(scale.type.body, color: theme.ink3),
            ),
            SizedBox(height: scale.dp(14)),
            EvTvVoiceTextField(
              key: const Key('ev_tv_login_address_field'),
              voice: voice,
              controller: _addressCtrl,
              focusNode: _addressFocus,
              autofocus: state.step == EvLoginStep.server && discovered.isEmpty,
              label: '服务器地址',
              hintText: '192.0.2.20:8096 或 https://emby.example.com',
              onActivity: act,
              onSubmitted: (v) => unawaited(_logic.connect(v)),
            ),
            SizedBox(height: scale.dp(18)),
            _EvTvLoginPrimaryButton(
              key: const Key('ev_tv_login_connect_btn'),
              label: busy ? '连接中…' : '连接',
              onActivity: act,
              onPressed: busy ? null : () => unawaited(_logic.connect(_addressCtrl.text)),
            ),
            if (state.step == EvLoginStep.cert && state.cert != null)
              _buildCertPanel(theme, scale, state, state.cert!, act)
            else if (state.step == EvLoginStep.fail && state.failure != null)
              _buildFailPanel(theme, scale, state, state.failure!, act)
            else
              Padding(
                padding: EdgeInsets.only(top: scale.dp(20)),
                child: Text(
                  '内网地址和外网地址（比如 Tailscale）都可以。登录后能在设置里再加一个备用地址，连不上时自动换。',
                  style: theme.bodyStyle(scale.type.aux, color: theme.ink3, height: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiscoveredTile(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    EvDiscoveredServer s,
    VoidCallback act,
    bool busy,
  ) => EvTvFocusable(
    key: Key('ev_tv_login_discovered_${s.id}'),
    kind: EvTvFocusKind.button,
    enableScale: false,
    onActivity: act,
    onSelect: busy ? null : () => unawaited(_logic.connect(s.address)),
    semanticLabel: '${s.name} ${s.subtitle}',
    builder: (_, focused) {
      final fg = focused ? tokens.focusFg : theme.ink;
      final sub = focused ? fg.withValues(alpha: 0.72) : theme.ink3;
      final tileBg = focused ? fg.withValues(alpha: 0.14) : theme.fill2;
      return AnimatedContainer(
        duration: EvDurations.fast,
        curve: EvCurves.out,
        padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(16)),
        decoration: BoxDecoration(
          color: focused ? tokens.focusBg : theme.fill,
          borderRadius: BorderRadius.circular(scale.dp(18)),
          border: focused ? null : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
          boxShadow: focused ? tokens.focusRing(scale) : null,
        ),
        child: Row(
          children: [
            Container(
              width: scale.dp(56),
              height: scale.dp(56),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: BorderRadius.circular(scale.dp(14)),
              ),
              child: EvIcon(EvIcons.server, size: scale.type.icon(scale.type.label), color: fg),
            ),
            SizedBox(width: scale.dp(18)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w600, color: fg),
                  ),
                  SizedBox(height: scale.dp(4)),
                  Text(
                    s.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: sub),
                  ),
                ],
              ),
            ),
            if (s.latencyMs != null) ...[
              SizedBox(width: scale.dp(12)),
              Text(
                '${s.latencyMs} ms',
                style: theme
                    .bodyStyle(scale.type.aux, color: sub)
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
            SizedBox(width: scale.dp(10)),
            EvIcon(EvIcons.right, size: scale.type.marker(scale.type.label), color: sub),
          ],
        ),
      );
    },
  );

  Widget _buildCertPanel(
    EvTheme theme,
    EvTvScale scale,
    LoginState state,
    EvCertChallenge cert,
    VoidCallback act,
  ) {
    final busy = state.busy;
    final warn = theme.isPaper ? const Color(0xFFB5532F) : evTvWarnColor(theme);
    final bg = theme.isPaper ? const Color(0xFFFBF3E6) : warn.withValues(alpha: 0.12);
    final border = theme.isPaper ? const Color(0xFFECD9B8) : warn.withValues(alpha: 0.38);

    return Container(
      key: const Key('ev_tv_login_cert_box'),
      margin: EdgeInsets.only(top: scale.dp(24)),
      padding: EdgeInsets.all(scale.dp(24)),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(scale.dp(18)),
        border: Border.all(color: border, width: math.max(1.0, scale.dp(1.5))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              EvIcon(EvIcons.shield, size: scale.type.icon(scale.type.label), color: warn),
              SizedBox(width: scale.dp(14)),
              Expanded(
                child: Text(
                  '这台服务器用的是自签名证书',
                  style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: theme.ink),
                ),
              ),
            ],
          ),
          SizedBox(height: scale.dp(10)),
          Text(
            '确认这是你自己的服务器（${cert.host}）再信任；以后会记住这张证书，证书变了会再问你。',
            style: theme.bodyStyle(scale.type.aux, color: theme.ink2, height: 1.5),
          ),
          Container(
            key: const Key('ev_tv_login_cert_fingerprint'),
            width: double.infinity,
            margin: EdgeInsets.only(top: scale.dp(14)),
            padding: EdgeInsets.symmetric(horizontal: scale.dp(16), vertical: scale.dp(12)),
            decoration: BoxDecoration(
              color: theme.fill,
              borderRadius: BorderRadius.circular(scale.dp(12)),
            ),
            child: Text(
              cert.formattedFingerprint,
              style: theme
                  .bodyStyle(scale.type.aux, color: theme.ink, fontWeight: FontWeight.w500)
                  .copyWith(fontFamily: 'monospace'),
            ),
          ),
          SizedBox(height: scale.dp(20)),
          Row(
            children: [
              EvTvButton.primary(
                key: const Key('ev_tv_login_cert_trust_btn'),
                label: busy ? '正在连接…' : '信任并继续',
                autofocus: true,
                onActivity: act,
                onPressed: busy ? null : () => unawaited(_logic.trustCertificate()),
              ),
              SizedBox(width: scale.dp(16)),
              EvTvButton.secondary(
                key: const Key('ev_tv_login_cert_cancel_btn'),
                label: '取消',
                onActivity: act,
                onPressed: busy ? null : _logic.cancelCertificate,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFailPanel(
    EvTheme theme,
    EvTvScale scale,
    LoginState state,
    EvConnectFailure fail,
    VoidCallback act,
  ) {
    final busy = state.busy;
    final err = evTvErrorColor(theme);
    final bg = theme.isPaper ? const Color(0xFFFBECE8) : err.withValues(alpha: 0.12);
    final border = theme.isPaper ? const Color(0xFFEFC9BF) : err.withValues(alpha: 0.38);

    return Container(
      key: const Key('ev_tv_login_fail_box'),
      margin: EdgeInsets.only(top: scale.dp(24)),
      padding: EdgeInsets.all(scale.dp(24)),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(scale.dp(18)),
        border: Border.all(color: border, width: math.max(1.0, scale.dp(1.5))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              EvIcon(EvIcons.nowifi, size: scale.type.icon(scale.type.label), color: err),
              SizedBox(width: scale.dp(14)),
              Expanded(
                child: Text(
                  '连不上 ${fail.address}',
                  style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: theme.ink),
                ),
              ),
            ],
          ),
          SizedBox(height: scale.dp(10)),
          Text(
            fail.reason,
            style: theme.bodyStyle(scale.type.aux, color: theme.ink2, height: 1.5),
          ),
          SizedBox(height: scale.dp(20)),
          Row(
            children: [
              EvTvButton.primary(
                key: const Key('ev_tv_login_retry_btn'),
                icon: EvIcons.refresh,
                label: busy ? '重试中…' : '重试',
                autofocus: true,
                onActivity: act,
                onPressed: busy
                    ? null
                    : () => unawaited(
                        _logic.retryConnection(address: _addressCtrl.text),
                      ),
              ),
              SizedBox(width: scale.dp(16)),
              EvTvButton.secondary(
                key: const Key('ev_tv_login_edit_addr_btn'),
                label: '修改地址',
                onActivity: act,
                onPressed: busy ? null : _logic.editAddress,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUsersPhase(
    BuildContext context,
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    VoidCallback act,
    LoginState state,
  ) {
    final prefs =
        widget.preferences?.current ??
        widget.services?.preferences.current ??
        EvTvScope.maybeOf(context)?.services.preferences.current;
    final serverName = state.displayServerName(preferences: prefs);
    final users = state.users;
    final busy = state.busy;
    const double avatarDu = 172.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '谁在看？',
          key: const Key('ev_tv_login_users_title'),
          style: theme.displayStyle(scale.display(60), color: theme.ink),
        ),
        SizedBox(height: scale.dp(18)),
        Container(
          key: const Key('ev_tv_login_server_capsule'),
          padding: EdgeInsets.fromLTRB(scale.dp(22), scale.dp(8), scale.dp(10), scale.dp(8)),
          decoration: BoxDecoration(
            color: theme.fill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EvIcon(EvIcons.server, size: scale.type.icon(scale.type.body), color: theme.ink3),
              SizedBox(width: scale.dp(10)),
              Text(
                serverName,
                key: const Key('ev_tv_login_server_name'),
                style: theme.bodyStyle(scale.type.body, color: theme.ink2),
              ),
              SizedBox(width: scale.dp(18)),
              EvTvPill(
                key: const Key('ev_tv_login_switch_server_btn'),
                label: '换服务器',
                minHeightDu: 48,
                horizontalPaddingDu: 18,
                onActivity: act,
                onPressed: busy ? null : _logic.switchServer,
              ),
            ],
          ),
        ),
        SizedBox(height: scale.dp(44)),
        if (state.step != EvLoginStep.pass)
          Wrap(
            key: const Key('ev_tv_login_users_grid'),
            alignment: WrapAlignment.center,
            spacing: scale.dp(48),
            runSpacing: scale.dp(32),
            children: [
              for (var i = 0; i < users.length; i++)
                _buildUserChoice(
                  theme,
                  tokens,
                  scale,
                  key: Key('ev_tv_login_user_${users[i].id}'),
                  label: users[i].name,
                  sub: users[i].hasPassword ? null : '不用密码',
                  avatarDu: avatarDu,
                  colorIndex: i,
                  autofocus: i == 0,
                  busy: busy,
                  act: act,
                  onSelect: () => unawaited(_logic.activateUser(users[i])),
                  user: users[i],
                ),
              _buildUserChoice(
                theme,
                tokens,
                scale,
                key: const Key('ev_tv_login_other_user_btn'),
                label: '其他用户',
                sub: '输入用户名',
                avatarDu: avatarDu,
                colorIndex: users.length,
                autofocus: users.isEmpty,
                busy: busy,
                act: act,
                onSelect: _logic.activateOtherUser,
              ),
            ],
          )
        else
          _buildPasswordPanel(context, theme, tokens, scale, act, state),
      ],
    );
  }

  Widget _buildUserChoice(
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale, {
    required Key key,
    required String label,
    String? sub,
    required double avatarDu,
    required int colorIndex,
    required bool autofocus,
    required bool busy,
    required VoidCallback act,
    required VoidCallback onSelect,
    EvLoginUser? user,
  }) {
    final d = scale.dp(avatarDu);
    return EvTvFocusable(
      key: key,
      kind: EvTvFocusKind.card,
      autofocus: autofocus,
      onActivity: act,
      onSelect: busy ? null : onSelect,
      semanticLabel: label,
      builder: (_, focused) => SizedBox(
        width: d + scale.dp(36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (user != null)
              EvTvProfileAvatar(
                designDiameter: avatarDu,
                avatar: user.avatar,
                profileId: user.id,
                displayName: user.name,
                colorIndex: colorIndex,
                focused: focused,
              )
            else
              AnimatedContainer(
                duration: EvDurations.fast,
                curve: EvCurves.out,
                width: d,
                height: d,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: focused ? tokens.focusBg : theme.fill,
                  border: Border.all(
                    color: focused ? tokens.focusBg : theme.fill3,
                    width: scale.dp(2),
                  ),
                  boxShadow: focused ? tokens.focusRing(scale) : null,
                ),
                child: EvIcon(
                  EvIcons.plus,
                  size: scale.dp(52),
                  color: focused ? tokens.focusFg : theme.ink3,
                ),
              ),
            SizedBox(height: scale.dp(18)),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(
                scale.type.label,
                fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                color: focused ? theme.ink : theme.ink2,
              ),
            ),
            if (sub != null) ...[
              SizedBox(height: scale.dp(6)),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.bodyStyle(scale.type.aux, color: theme.ink3),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPasswordPanel(
    BuildContext context,
    EvTheme theme,
    EvTvTokens tokens,
    EvTvScale scale,
    VoidCallback act,
    LoginState state,
  ) {
    final voice = _voiceOf(context);
    final err = evTvErrorColor(theme);
    final busy = state.busy;
    final manual = state.manualUserMode;
    final remember = state.rememberPassword;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.dp(880)),
      child: EvTvGlass(
        key: const Key('ev_tv_login_pass_card'),
        solid: theme.isPaper,
        borderRadius: BorderRadius.circular(scale.dp(28)),
        padding: EdgeInsets.all(scale.dp(40)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              manual ? '其他用户登录' : '为 ${state.selectedUser?.name ?? ''} 输入密码',
              style: theme.displayStyle(scale.type.title, color: theme.ink),
            ),
            SizedBox(height: scale.dp(24)),
            if (manual) ...[
              EvTvVoiceTextField(
                key: const Key('ev_tv_login_username_field'),
                voice: voice,
                controller: _usernameCtrl,
                focusNode: _usernameFocus,
                autofocus: true,
                label: '用户名',
                hintText: '按 OK 说出用户名，按 ► 切屏幕键盘',
                onActivity: act,
                onSubmitted: (_) => _focusLater(_passwordFocus),
              ),
              SizedBox(height: scale.dp(18)),
            ],
            EvTvVoiceTextField(
              key: const Key('ev_tv_login_password_field'),
              voice: voice,
              controller: _passwordCtrl,
              focusNode: _passwordFocus,
              autofocus: !manual,
              obscureText: true,
              label: '密码',
              hintText: manual ? '密码（无密码可留空）' : '按 OK 说出密码，按 ► 切屏幕键盘',
              onActivity: act,
              onSubmitted: (_) => unawaited(
                _logic.submitPassword(
                  username: _usernameCtrl.text,
                  password: _passwordCtrl.text,
                ),
              ),
            ),
            SizedBox(height: scale.dp(20)),
            Row(
              children: [
                EvTvFocusable(
                  key: const Key('ev_tv_login_remember_toggle'),
                  kind: EvTvFocusKind.button,
                  onActivity: act,
                  onSelect: busy ? null : () => _logic.setRememberPassword(!remember),
                  semanticLabel: '记住密码',
                  builder: (_, focused) {
                    final fg = focused ? tokens.focusFg : theme.ink2;
                    return AnimatedContainer(
                      duration: EvDurations.fast,
                      curve: EvCurves.out,
                      padding: EdgeInsets.symmetric(
                        horizontal: scale.dp(20),
                        vertical: scale.dp(12),
                      ),
                      decoration: BoxDecoration(
                        color: focused ? tokens.focusBg : theme.fill,
                        borderRadius: BorderRadius.circular(999),
                        border: focused
                            ? null
                            : Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                        boxShadow: focused ? tokens.focusRing(scale) : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: scale.dp(28),
                            height: scale.dp(28),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: remember
                                  ? (focused ? tokens.focusFg : tokens.accent)
                                  : const Color(0x00000000),
                              borderRadius: BorderRadius.circular(scale.dp(7)),
                              border: remember
                                  ? null
                                  : Border.all(color: fg, width: math.max(1.5, scale.dp(2))),
                            ),
                            child: remember
                                ? EvIcon(
                                    EvIcons.ok,
                                    size: scale.type.marker(scale.type.body),
                                    color: focused ? tokens.focusBg : const Color(0xFFFFFFFF),
                                  )
                                : null,
                          ),
                          SizedBox(width: scale.dp(12)),
                          Text(
                            '记住密码',
                            style: theme.bodyStyle(scale.type.body, color: fg),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const Spacer(),
                EvTvButton.secondary(
                  key: const Key('ev_tv_login_back_users_btn'),
                  label: '返回选人',
                  onActivity: act,
                  onPressed: busy ? null : handleBack,
                ),
              ],
            ),
            SizedBox(height: scale.dp(22)),
            _EvTvLoginPrimaryButton(
              key: const Key('ev_tv_login_submit_btn'),
              label: busy ? '登录中…' : '登录',
              onActivity: act,
              onPressed: busy
                  ? null
                  : () => unawaited(
                      _logic.submitPassword(
                        username: _usernameCtrl.text,
                        password: _passwordCtrl.text,
                      ),
                    ),
            ),
            if (state.authError != null) ...[
              SizedBox(height: scale.dp(18)),
              Container(
                key: const Key('ev_tv_login_auth_error'),
                padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(14)),
                decoration: BoxDecoration(
                  color: err.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(scale.dp(14)),
                  border: Border.all(
                    color: err.withValues(alpha: 0.42),
                    width: math.max(1.0, scale.dp(1.5)),
                  ),
                ),
                child: Text(state.authError!, style: theme.bodyStyle(scale.type.aux, color: err)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-width primary CTA button for login actions (terracotta `#B5532F` in
/// Paper unfocused, inverting to `#141413` deep ink on focus).
class _EvTvLoginPrimaryButton extends StatelessWidget {
  const _EvTvLoginPrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.onActivity,
  });

  final String label;
  final VoidCallback? onPressed, onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final enabled = onPressed != null;

    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      canRequestFocus: enabled,
      onSelect: onPressed,
      onActivity: onActivity,
      semanticLabel: label,
      builder: (_, focused) {
        final rawBg = focused
            ? tokens.focusBg
            : (theme.isPaper ? tokens.accent : tokens.focusBg);
        final rawFg = focused
            ? tokens.focusFg
            : (theme.isPaper ? const Color(0xFFFAF9F5) : tokens.focusFg);
        final bg = enabled ? rawBg : rawBg.withValues(alpha: rawBg.a * 0.45);
        final fg = enabled ? rawFg : rawFg.withValues(alpha: rawFg.a * 0.6);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          width: double.infinity,
          height: scale.dp(66),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(scale.dp(18)),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.bodyStyle(
              scale.type.label,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.0,
            ),
          ),
        );
      },
    );
  }
}

class _LoginFloaterSpec {
  const _LoginFloaterSpec(this.icon, this.left, this.top, this.sizeDu, this.deg);
  final EvIconData icon;
  final double left, top, sizeDu, deg;
}

/// Static brand radial glow + floating library icon backdrop matching
/// `b14-login-server.png` without repeating animation tickers.
class _EvTvLoginBrandBackground extends StatelessWidget {
  const _EvTvLoginBrandBackground();

  static const List<_LoginFloaterSpec> _floaters = [
    _LoginFloaterSpec(EvIcons.navAnime, 0.05, 0.13, 112, -12),
    _LoginFloaterSpec(EvIcons.navMovie, 0.14, 0.56, 86, 8),
    _LoginFloaterSpec(EvIcons.navTv, 0.22, 0.84, 102, -6),
    _LoginFloaterSpec(EvIcons.navDoc, 0.24, 0.30, 68, 14),
    _LoginFloaterSpec(EvIcons.navBox, 0.79, 0.12, 102, 10),
    _LoginFloaterSpec(EvIcons.star, 0.89, 0.42, 76, -10),
    _LoginFloaterSpec(EvIcons.music, 0.74, 0.72, 112, 6),
    _LoginFloaterSpec(EvIcons.ghost, 0.91, 0.83, 68, -14),
    _LoginFloaterSpec(EvIcons.rocket, 0.62, 0.05, 68, -4),
    _LoginFloaterSpec(EvIcons.heart, 0.36, 0.90, 68, 12),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    final opacity = theme.isPaper ? 0.14 : 0.07;

    return ClipRect(
      child: Stack(
        key: const Key('ev_tv_login_brand_bg'),
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _LoginGlowPainter(isPaper: theme.isPaper, bg: theme.bg),
          ),
          LayoutBuilder(
            builder: (_, c) => Stack(
              children: [
                for (final spec in _floaters)
                  Positioned(
                    left: c.maxWidth * spec.left,
                    top: c.maxHeight * spec.top,
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.rotate(
                        angle: spec.deg * math.pi / 180,
                        child: EvIcon(
                          spec.icon,
                          size: scale.dp(spec.sizeDu),
                          color: theme.ink,
                          active: false,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginGlowPainter extends CustomPainter {
  const _LoginGlowPainter({required this.isPaper, required this.bg});
  final bool isPaper;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    if (size.width <= 0 || size.height <= 0) return;

    void glow(Offset center, double radius, Color color) {
      if (radius <= 0) return;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0.0, 0.70],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(
      Offset(size.width * 0.16, size.height * 0.20),
      size.width * 0.45,
      isPaper
          ? const Color.fromRGBO(217, 119, 87, 0.13)
          : const Color.fromRGBO(217, 119, 87, 0.18),
    );
    glow(
      Offset(size.width * 0.86, size.height * 0.82),
      size.width * 0.42,
      isPaper
          ? const Color.fromRGBO(106, 155, 204, 0.10)
          : const Color.fromRGBO(106, 155, 204, 0.14),
    );
  }

  @override
  bool shouldRepaint(_LoginGlowPainter oldDelegate) =>
      oldDelegate.isPaper != isPaper || oldDelegate.bg != bg;
}
