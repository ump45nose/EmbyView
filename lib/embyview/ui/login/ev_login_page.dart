import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/logic/login/ev_login_models.dart';
import 'package:moonfin/embyview/logic/login/login_logic.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/ui/focus/ev_spatial_policy.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/shell/ev_avatar_menu.dart';
import 'package:moonfin/embyview/ui/shell/ev_scope.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

const Color _kTransparent = Color(0x00000000);
const Color _kCinemaGreen = Color(0xFF34C759);
const Color _kPaperTerracotta = Color(0xFFB5532F);
const Color _kCinemaWarn = Color(0xFFFFB547);
const Color _kCinemaErr = Color(0xFFFF6B5A);
const Color _kPaperErr = Color(0xFFC8463A);

/// Unified 5-step EmbyView login screen ported from `vLogin` in
/// `.spec/mockups/proto.js` and `.login` / `.lcard` / `.lpass` in `proto.css`.
///
/// Supports both cinema and paper themes, real backend integration via
/// [EvLoginBackend], and explicit [initialStep] / fixture injection for tests
/// and the Stage 7 demo launcher.
class EvLoginPage extends StatefulWidget {
  const EvLoginPage({
    super.key,
    this.backend,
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
    this.darkIcon = false,
    this.windowDragBuilder,
    this.onStepChanged,
    this.onSignedIn,
  });

  final EvLoginBackend? backend;
  final EvLoginStep initialStep;
  final String? initialServerId;
  final String? initialAddress;
  final EvConnectedServer? initialServer;
  final List<EvDiscoveredServer>? initialDiscoveredServers;
  final List<EvLoginUser>? initialUsers;
  final EvLoginUser? initialSelectedUser;
  final String? initialPassword;
  final EvCertChallenge? initialCertChallenge;
  final EvConnectFailure? initialFailure;
  final bool initialRememberPassword;
  final bool darkIcon;
  final WidgetBuilder? windowDragBuilder;
  final ValueChanged<EvLoginStep>? onStepChanged;
  final VoidCallback? onSignedIn;

  @override
  State<EvLoginPage> createState() => EvLoginPageState();
}

class EvLoginPageState extends State<EvLoginPage>
    with TickerProviderStateMixin {
  late LoginLogic _logic;
  LoginState? _prevState;

  final _addressCtrl = TextEditingController();
  final _addressFocus = FocusNode(debugLabel: 'ev_login_address');
  final _usernameCtrl = TextEditingController();
  final _usernameFocus = FocusNode(debugLabel: 'ev_login_username');
  final _passwordCtrl = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'ev_login_password');
  bool _collapseInitialPasswordSelection = false;

  AnimationController? _scanPingCtrl;

  @override
  void initState() {
    super.initState();
    _passwordFocus.addListener(_handlePasswordFocusChange);
    _initLogic();
  }

  void _initLogic() {
    final isPreview = widget.backend == null;
    final initialCert =
        widget.initialCertChallenge ??
        (widget.initialStep == EvLoginStep.cert
            ? EvLoginDemoData.certChallenge
            : null);
    final initialFailure =
        widget.initialFailure ??
        (widget.initialStep == EvLoginStep.fail
            ? EvLoginDemoData.connectFailure
            : null);
    final initialServer =
        widget.initialServer ??
        (isPreview &&
                (widget.initialStep == EvLoginStep.users ||
                    widget.initialStep == EvLoginStep.pass)
            ? EvLoginDemoData.server
            : null);
    final backend =
        widget.backend ??
        EvDemoLoginBackend(
          discovered: widget.initialDiscoveredServers ?? const [],
          defaultServer: widget.initialServer ?? EvLoginDemoData.server,
          users: widget.initialUsers?.isNotEmpty == true
              ? widget.initialUsers!
              : EvLoginDemoData.users,
        );

    _logic = LoginLogic(
      backend: backend,
      initialStep: widget.initialStep,
      initialServerId: widget.initialServerId,
      initialAddress: widget.initialAddress,
      initialServer: initialServer,
      initialDiscoveredServers: widget.initialDiscoveredServers,
      initialUsers: widget.initialUsers ?? const [],
      initialSelectedUser: widget.initialSelectedUser,
      initialCertChallenge: initialCert,
      initialFailure: initialFailure,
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
      final initialPassword = widget.initialPassword ?? '';
      _collapseInitialPasswordSelection = initialPassword.isNotEmpty;
      _passwordCtrl.value = TextEditingValue(
        text: initialPassword,
        selection: TextSelection.collapsed(offset: initialPassword.length),
      );
      _focusPasswordLater();
    } else {
      _collapseInitialPasswordSelection = false;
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
          _focusUsernameLater();
        } else {
          _focusPasswordLater();
        }
      } else if (prev.step == EvLoginStep.pass || next.step == EvLoginStep.users || next.step == EvLoginStep.server) {
        _passwordCtrl.clear();
      }
    } else if (next.step == EvLoginStep.pass) {
      if (prev.manualUserMode != next.manualUserMode) {
        _passwordCtrl.clear();
        if (next.manualUserMode) {
          _usernameCtrl.clear();
          _focusUsernameLater();
        } else {
          _focusPasswordLater();
        }
      } else if (prev.selectedUser?.id != next.selectedUser?.id &&
          !next.manualUserMode) {
        _passwordCtrl.clear();
        _focusPasswordLater();
      } else if (prev.busy &&
          !next.busy &&
          next.authError != null &&
          !next.manualUserMode) {
        _focusPasswordLater();
      }
    }

    if (prev.authError != next.authError && next.authError == '请先输入用户名。') {
      _usernameFocus.requestFocus();
    }
  }

  @override
  void didUpdateWidget(EvLoginPage oldWidget) {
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncScanAnimation(MediaQuery.disableAnimationsOf(context));
  }

  void _syncScanAnimation(bool disableAnimations) {
    if (disableAnimations) {
      _scanPingCtrl?.dispose();
      _scanPingCtrl = null;
    } else {
      _scanPingCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1600),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    _scanPingCtrl?.dispose();
    _addressCtrl.dispose();
    _addressFocus.dispose();
    _usernameCtrl.dispose();
    _usernameFocus.dispose();
    _passwordFocus.removeListener(_handlePasswordFocusChange);
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _collapsePasswordSelectionToEnd() {
    if (!mounted || !_passwordFocus.hasFocus) return;
    final len = _passwordCtrl.text.length;
    if (_passwordCtrl.selection.baseOffset != len ||
        _passwordCtrl.selection.extentOffset != len) {
      _passwordCtrl.selection = TextSelection.collapsed(offset: len);
    }
  }

  void _handlePasswordFocusChange() {
    if (!_passwordFocus.hasFocus || !_collapseInitialPasswordSelection) return;
    _collapseInitialPasswordSelection = false;
    scheduleMicrotask(_collapsePasswordSelectionToEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _collapsePasswordSelectionToEnd();
    });
  }

  void _focusPasswordLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _passwordFocus.canRequestFocus) {
        _passwordFocus.requestFocus();
        final len = _passwordCtrl.text.length;
        if (_passwordCtrl.selection.baseOffset != len ||
            _passwordCtrl.selection.extentOffset != len) {
          _passwordCtrl.selection = TextSelection.collapsed(offset: len);
        }
      }
    });
  }

  /// Navigates one step back inside the login flow (used by Escape and the
  /// macOS menu bar "返回" action). Returns `true` when handled.
  bool handleBack() => _logic.handleBack();

  void _focusUsernameLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _usernameFocus.canRequestFocus) {
        _usernameFocus.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) => _buildPage(context, _logic.state),
    );
  }

  Widget _buildPage(BuildContext context, LoginState state) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final isUserPhase =
        state.step == EvLoginStep.users || state.step == EvLoginStep.pass;

    return CallbackShortcuts(
      bindings: {
        if (state.step == EvLoginStep.pass)
          const SingleActivator(LogicalKeyboardKey.escape): _logic.handleBack,
      },
      child: EvBrandBackground(
        child: Stack(
          key: const Key('ev_login_page'),
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (_, constraints) => SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  s.gutter,
                  s.rem(4.5),
                  s.gutter,
                  s.rem(3.0),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - s.rem(7.5))
                        .clamp(0.0, double.infinity),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildBrandHeader(t, s),
                        SizedBox(height: s.rem(2.0)),
                        if (isUserPhase)
                          _buildUsersPhase(t, s, state)
                        else
                          _buildServerCard(t, s, state),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (widget.windowDragBuilder != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: s.rem(3.25),
                child: widget.windowDragBuilder!(context),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandHeader(EvTheme t, EvScale s) {
    return Row(
      key: const Key('ev_login_brand'),
      mainAxisSize: MainAxisSize.min,
      children: [
        EvAppIcon(size: s.rem(3.5), dark: widget.darkIcon),
        SizedBox(width: s.rem(0.75)),
        Text('EmbyView', style: t.displayStyle(s.font(1.5))),
      ],
    );
  }

  Widget _buildServerCard(EvTheme t, EvScale s, LoginState state) {
    final isBadAddr = state.step == EvLoginStep.fail;
    final discovered = state.discovered;
    final busy = state.busy;
    final scanHeading = discovered.isNotEmpty
        ? '在局域网里找到 ${discovered.length} 台'
        : state.discovering
        ? '正在扫描局域网里的 Emby…'
        : '局域网里未找到 Emby 服务器';
    final noServerFound = !state.discovering && discovered.isEmpty;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(35.0)),
      child: SizedBox(
        width: double.infinity,
        child: EvGlass(
          key: const Key('ev_login_server_card'),
          borderRadius: BorderRadius.circular(s.rem(1.5)),
          padding: EdgeInsets.fromLTRB(
            s.rem(2.0),
            s.rem(2.0),
            s.rem(2.0),
            s.rem(1.75),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '连接到你的 Emby',
                style: t.displayStyle(s.font(2.0)),
              ),
              SizedBox(height: s.rem(1.5)),
              Row(
                children: [
                  _ScanDot(
                    key: const Key('ev_login_scan_dot'),
                    animation: noServerFound ? null : _scanPingCtrl,
                    muted: noServerFound,
                  ),
                  SizedBox(width: s.rem(0.625)),
                  Expanded(
                    child: Text(
                      scanHeading,
                      key: const Key('ev_login_scan_heading'),
                      style: t.bodyStyle(
                        s.font(0.9375),
                        fontWeight: FontWeight.w500,
                        color: t.ink3,
                      ),
                    ),
                  ),
                  if (!state.discovering && widget.backend != null)
                    _EvLinkButton(
                      key: const Key('ev_login_rescan_btn'),
                      label: '重新扫描',
                      color: t.ink3,
                      onPressed: busy ? null : () => unawaited(_logic.discover()),
                    ),
                ],
              ),
              SizedBox(height: s.rem(0.75)),
              if (discovered.isNotEmpty) ...[
                Column(
                  key: const Key('ev_login_discovered_list'),
                  children: [
                    for (var i = 0; i < discovered.length; i++) ...[
                      if (i > 0) SizedBox(height: s.rem(0.5)),
                      _DiscoveredServerRow(
                        key: Key('ev_login_discovered_${discovered[i].id}'),
                        server: discovered[i],
                        enabled: !busy,
                        onTap: () => unawaited(
                          _logic.connect(discovered[i].address),
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: s.rem(1.5)),
              ] else
                SizedBox(height: s.rem(0.75)),
              Text(
                '或者输入地址',
                style: t.bodyStyle(
                  s.font(0.9375),
                  fontWeight: FontWeight.w500,
                  color: t.ink3,
                ),
              ),
              SizedBox(height: s.rem(0.75)),
              Row(
                children: [
                  Expanded(
                    child: _AddressInputField(
                      key: const Key('ev_login_address_input'),
                      controller: _addressCtrl,
                      focusNode: _addressFocus,
                      bad: isBadAddr,
                      enabled: !busy,
                      textInputAction: TextInputAction.go,
                      placeholder:
                          '192.168.1.20:8096 或 https://emby.example.com',
                      onSubmitted: (v) => unawaited(_logic.connect(v)),
                    ),
                  ),
                  SizedBox(width: s.rem(0.625)),
                  _TallPrimaryButton(
                    key: const Key('ev_login_connect_btn'),
                    label: busy ? '连接中…' : '连接',
                    height: s.rem(3.0),
                    onPressed: busy
                        ? null
                        : () => unawaited(_logic.connect(_addressCtrl.text)),
                  ),
                ],
              ),
              if (state.step == EvLoginStep.cert && state.cert != null)
                _buildCertMessage(t, s, state, state.cert!)
              else if (state.step == EvLoginStep.fail && state.failure != null)
                _buildFailMessage(t, s, state, state.failure!)
              else
                Padding(
                  padding: EdgeInsets.only(top: s.rem(0.875)),
                  child: Text(
                    '内网地址和外网地址（比如 Tailscale）都可以。登录后能在设置里再加一个备用地址，连不上时自动换。',
                    key: const Key('ev_login_addr_hint'),
                    style: t.bodyStyle(
                      s.font(0.875),
                      color: t.ink3,
                      height: 1.55,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCertMessage(EvTheme t, EvScale s, LoginState state, EvCertChallenge cert) {
    final busy = state.busy;
    final bg = t.isPaper
        ? const Color(0xFFFBF3E6)
        : const Color.fromRGBO(255, 181, 71, 0.10);
    final border = t.isPaper
        ? const Color(0xFFECD9B8)
        : const Color.fromRGBO(255, 181, 71, 0.30);
    final iconColor = t.isPaper ? _kPaperTerracotta : _kCinemaWarn;

    return Container(
      key: const Key('ev_login_cert_box'),
      margin: EdgeInsets.only(top: s.rem(1.0)),
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(1.125),
        vertical: s.rem(1.0),
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(s.rem(1.0)),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EvIcon(EvIcons.shield, size: s.rem(1.75), color: iconColor),
          SizedBox(width: s.rem(0.875)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '这台服务器用的是自签名证书',
                  style: t.bodyStyle(
                    s.font(1.0),
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.375)),
                Text(
                  '系统不认识它的证书。确认这是你自己的服务器再信任；以后会记住这张证书，证书变了会再问你。',
                  style: t.bodyStyle(
                    s.font(0.875),
                    color: t.ink2,
                    height: 1.55,
                  ),
                ),
                Container(
                  key: const Key('ev_login_cert_fingerprint'),
                  width: double.infinity,
                  margin: EdgeInsets.only(top: s.rem(0.75)),
                  padding: EdgeInsets.symmetric(
                    horizontal: s.rem(0.75),
                    vertical: s.rem(0.5),
                  ),
                  decoration: BoxDecoration(
                    color: t.fill,
                    borderRadius: BorderRadius.circular(s.rem(0.5)),
                  ),
                  child: Text(
                    cert.formattedFingerprint,
                    style: TextStyle(
                      fontFamily: 'SF Mono',
                      fontFamilyFallback: const ['Menlo', 'monospace'],
                      fontSize: s.font(0.8125),
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                      color: t.ink2,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                SizedBox(height: s.rem(0.875)),
                Row(
                  children: [
                    EvButton.primary(
                      key: const Key('ev_login_cert_trust_btn'),
                      small: true,
                      label: busy ? '正在连接…' : '信任并继续',
                      onPressed: busy
                          ? null
                          : () => unawaited(_logic.trustCertificate()),
                    ),
                    SizedBox(width: s.rem(0.5)),
                    EvButton.ghost(
                      key: const Key('ev_login_cert_cancel_btn'),
                      small: true,
                      label: '取消',
                      onPressed: busy ? null : _logic.cancelCertificate,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailMessage(EvTheme t, EvScale s, LoginState state, EvConnectFailure failure) {
    final busy = state.busy;
    final bg = t.isPaper
        ? const Color(0xFFFBECE8)
        : const Color.fromRGBO(255, 107, 90, 0.10);
    final border = t.isPaper
        ? const Color(0xFFEFC9BF)
        : const Color.fromRGBO(255, 107, 90, 0.30);
    final iconColor = t.isPaper ? _kPaperErr : _kCinemaErr;

    return Container(
      key: const Key('ev_login_fail_box'),
      margin: EdgeInsets.only(top: s.rem(1.0)),
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(1.125),
        vertical: s.rem(1.0),
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(s.rem(1.0)),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EvIcon(EvIcons.nowifi, size: s.rem(1.75), color: iconColor),
          SizedBox(width: s.rem(0.875)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '连不上 ${failure.address}',
                  style: t.bodyStyle(
                    s.font(1.0),
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.375)),
                Text(
                  failure.reason,
                  style: t.bodyStyle(
                    s.font(0.875),
                    color: t.ink2,
                    height: 1.55,
                  ),
                ),
                SizedBox(height: s.rem(0.875)),
                EvButton.primary(
                  key: const Key('ev_login_retry_btn'),
                  small: true,
                  icon: EvIcons.refresh,
                  label: busy ? '重试中…' : '重试',
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _logic.retryConnection(address: _addressCtrl.text),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsersPhase(EvTheme t, EvScale s, LoginState state) {
    final prefs = EvScope.maybeOf(context)?.services.preferences.current;
    final serverName = state.displayServerName(preferences: prefs);
    final avatarSize = s.rem(7.5);
    final users = state.users;
    final busy = state.busy;
    final isPassStep = state.step == EvLoginStep.pass;
    final selectedId = isPassStep && !state.manualUserMode ? state.selectedUser?.id : null;
    final dimOthers = isPassStep && (selectedId != null || state.manualUserMode);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          '谁在看？',
          key: const Key('ev_login_users_title'),
          textAlign: TextAlign.center,
          style: t.displayStyle(s.font(2.75)),
        ),
        SizedBox(height: s.rem(0.75)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EvIcon(EvIcons.server, size: s.rem(1.125), color: t.ink3),
            SizedBox(width: s.rem(0.5)),
            Text(
              serverName,
              key: const Key('ev_login_server_name'),
              style: t.bodyStyle(s.font(1.0), color: t.ink3),
            ),
            SizedBox(width: s.rem(0.5)),
            _EvLinkButton(
              key: const Key('ev_login_switch_server_btn'),
              label: '换服务器',
              color: t.ink,
              fontWeight: FontWeight.w600,
              onPressed: busy ? null : _logic.switchServer,
            ),
          ],
        ),
        SizedBox(height: s.rem(2.0)),
        Wrap(
          key: const Key('ev_login_users_grid'),
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: s.rem(2.5),
          runSpacing: s.rem(1.75),
          children: [
            for (var i = 0; i < users.length; i++)
              _LoginProfileTile(
                key: Key('ev_login_user_${users[i].id}'),
                label: users[i].name,
                subtitle: users[i].hasPassword ? null : '不用密码',
                avatarSize: avatarSize,
                selected: selectedId == users[i].id,
                dimmed: dimOthers && selectedId != users[i].id,
                enabled: !busy,
                onActivate: () => unawaited(_logic.activateUser(users[i])),
                avatar: EvAvatarButton(
                  profile: users[i].toProfile(),
                  size: avatarSize,
                  colorIndex: i,
                ),
              ),
            _LoginProfileTile(
              key: const Key('ev_login_other_user_btn'),
              label: '其他用户',
              subtitle: '输入用户名',
              avatarSize: avatarSize,
              selected: isPassStep && state.manualUserMode,
              dimmed: isPassStep && !state.manualUserMode && selectedId != null,
              enabled: !busy,
              onActivate: _logic.activateOtherUser,
              avatar: Container(
                width: avatarSize,
                height: avatarSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.fill3, width: 2.0),
                ),
                child: EvIcon(
                  EvIcons.plus,
                  size: s.rem(2.75),
                  color: t.ink3,
                ),
              ),
            ),
          ],
        ),
        if (isPassStep) ...[
          SizedBox(height: s.rem(2.0)),
          if (state.manualUserMode)
            _buildManualLoginForm(t, s, state)
          else if (state.selectedUser != null)
            _buildPasswordBar(t, s, state, state.selectedUser!),
          SizedBox(height: s.rem(0.875)),
          _RememberCheckbox(
            key: const Key('ev_login_remember_checkbox'),
            checked: state.rememberPassword,
            enabled: !busy,
            onToggle: () => _logic.setRememberPassword(!state.rememberPassword),
          ),
          if (state.authError != null) ...[
            SizedBox(height: s.rem(0.875)),
            Container(
              key: const Key('ev_login_auth_error'),
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(1.0),
                vertical: s.rem(0.625),
              ),
              decoration: BoxDecoration(
                color: (t.isPaper ? _kPaperErr : _kCinemaErr).withValues(
                  alpha: 0.12,
                ),
                borderRadius: BorderRadius.circular(s.rem(0.75)),
                border: Border.all(
                  color: (t.isPaper ? _kPaperErr : _kCinemaErr).withValues(
                    alpha: 0.35,
                  ),
                ),
              ),
              child: Text(
                state.authError!,
                style: t.bodyStyle(
                  s.font(0.875),
                  color: t.isPaper ? _kPaperErr : _kCinemaErr,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildPasswordBar(EvTheme t, EvScale s, LoginState state, EvLoginUser user) {
    final busy = state.busy;
    return SizedBox(
      width: s.rem(27.0),
      child: EvGlass(
        key: const Key('ev_login_password_bar'),
        borderRadius: BorderRadius.circular(999),
        padding: EdgeInsets.fromLTRB(
          s.rem(1.125),
          s.rem(0.375),
          s.rem(0.375),
          s.rem(0.375),
        ),
        child: Row(
          children: [
            EvIcon(EvIcons.lock, size: s.rem(1.125), color: t.ink3),
            SizedBox(width: s.rem(0.75)),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _passwordFocus.requestFocus,
                child: ListenableBuilder(
                  listenable: _passwordCtrl,
                  builder: (_, _) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (_passwordCtrl.text.isEmpty)
                        IgnorePointer(
                          child: Text(
                            '${user.name} 的密码',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyStyle(
                              s.font(1.0),
                              color: t.ink4,
                            ),
                          ),
                        ),
                      Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: (_, event) {
                          final dirResult = evHandleTextFieldDirectionalKey(
                            _passwordFocus,
                            event,
                            value: _passwordCtrl.value,
                          );
                          if (dirResult != KeyEventResult.ignored) {
                            return dirResult;
                          }
                          if (!busy &&
                              event is KeyDownEvent &&
                              _isTextSubmitKey(event.logicalKey)) {
                            unawaited(
                              _logic.submitPassword(
                                username: _usernameCtrl.text,
                                password: _passwordCtrl.text,
                              ),
                            );
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: EditableText(
                          key: const Key('ev_login_password_input'),
                          controller: _passwordCtrl,
                          focusNode: _passwordFocus,
                          obscureText: true,
                          readOnly: busy,
                          textInputAction: TextInputAction.go,
                          maxLines: 1,
                          onSubmitted: busy
                              ? null
                              : (_) => unawaited(
                                  _logic.submitPassword(
                                    username: _usernameCtrl.text,
                                    password: _passwordCtrl.text,
                                  ),
                                ),
                          style: t
                              .bodyStyle(s.font(1.0625), color: t.ink)
                              .copyWith(letterSpacing: s.font(1.0625) * 0.12),
                          cursorColor: t.isPaper ? t.brand : t.ink,
                          backgroundCursorColor: t.ink4,
                          selectionColor: t.brand.withValues(alpha: 0.28),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: s.rem(0.5)),
            _TallPrimaryButton(
              key: const Key('ev_login_submit_btn'),
              label: busy ? '登录中…' : '登录',
              trailingIcon: busy ? null : EvIcons.right,
              height: s.rem(2.75),
              pill: !t.isPaper,
              onPressed: busy
                  ? null
                  : () => unawaited(
                      _logic.submitPassword(
                        username: _usernameCtrl.text,
                        password: _passwordCtrl.text,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualLoginForm(EvTheme t, EvScale s, LoginState state) {
    final busy = state.busy;
    return SizedBox(
      width: s.rem(27.0),
      child: EvGlass(
        key: const Key('ev_login_manual_form'),
        borderRadius: BorderRadius.circular(s.rem(1.25)),
        padding: EdgeInsets.all(s.rem(1.0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AddressInputField(
              key: const Key('ev_login_manual_username_input'),
              controller: _usernameCtrl,
              focusNode: _usernameFocus,
              icon: EvIcons.users,
              enabled: !busy,
              textInputAction: TextInputAction.next,
              placeholder: '输入用户名',
              onSubmitted: (_) => _passwordFocus.requestFocus(),
            ),
            SizedBox(height: s.rem(0.625)),
            Row(
              children: [
                Expanded(
                  child: _AddressInputField(
                    key: const Key('ev_login_password_input'),
                    controller: _passwordCtrl,
                    focusNode: _passwordFocus,
                    icon: EvIcons.lock,
                    obscureText: true,
                    enabled: !busy,
                    textInputAction: TextInputAction.go,
                    placeholder: '密码（无密码可留空）',
                    onSubmitted: (_) => unawaited(
                      _logic.submitPassword(
                        username: _usernameCtrl.text,
                        password: _passwordCtrl.text,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: s.rem(0.5)),
                _TallPrimaryButton(
                  key: const Key('ev_login_submit_btn'),
                  label: busy ? '登录中…' : '登录',
                  trailingIcon: busy ? null : EvIcons.right,
                  height: s.rem(3.0),
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _logic.submitPassword(
                            username: _usernameCtrl.text,
                            password: _passwordCtrl.text,
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanDot extends StatelessWidget {
  const _ScanDot({super.key, required this.animation, this.muted = false});
  final AnimationController? animation;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final d = s.rem(0.5);
    final color = muted
        ? t.ink4
        : (t.isPaper ? _kPaperTerracotta : _kCinemaGreen);
    final core = Container(
      key: const Key('ev_login_scan_dot_core'),
      width: d,
      height: d,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    final anim = animation;
    if (anim == null || muted) return core;
    return SizedBox(
      width: d,
      height: d,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            key: const Key('ev_login_scan_dot_ping'),
            animation: anim,
            builder: (_, _) {
              final v = EvCurves.out.transform(anim.value);
              return Transform.scale(
                scale: 1.0 + 2.2 * v,
                child: Opacity(
                  opacity: (1.0 - v).clamp(0.0, 1.0),
                  child: Container(
                    width: d,
                    height: d,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
          ),
          core,
        ],
      ),
    );
  }
}

class _DiscoveredServerRow extends StatefulWidget {
  const _DiscoveredServerRow({
    super.key,
    required this.server,
    required this.enabled,
    required this.onTap,
  });

  final EvDiscoveredServer server;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_DiscoveredServerRow> createState() => _DiscoveredServerRowState();
}

class _DiscoveredServerRowState extends State<_DiscoveredServerRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final hi = widget.enabled && (_hovered || _focused);

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: '${widget.server.name} ${widget.server.subtitle}',
      child: Focus(
        canRequestFocus: widget.enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!widget.enabled || !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onTap();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onTap : null,
            child: AnimatedContainer(
              duration: EvDurations.normal,
              curve: EvCurves.spring,
              transform: Matrix4.translationValues(
                hi ? s.rem(0.25) : 0.0,
                0.0,
                0.0,
              ),
              padding: EdgeInsets.fromLTRB(
                s.rem(0.75),
                s.rem(0.75),
                s.rem(1.0),
                s.rem(0.75),
              ),
              decoration: BoxDecoration(
                color: hi ? t.fill2 : t.fill,
                borderRadius: BorderRadius.circular(s.rem(1.0)),
                border: Border.all(
                  color: _focused ? t.focusColor : t.line,
                  width: _focused ? 1.5 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: s.rem(2.75),
                    height: s.rem(2.75),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.fill2,
                      borderRadius: BorderRadius.circular(s.rem(0.75)),
                    ),
                    child: EvIcon(EvIcons.server, size: s.rem(1.5), color: t.ink),
                  ),
                  SizedBox(width: s.rem(1.0)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.server.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(
                            s.font(1.0625),
                            fontWeight: FontWeight.w600,
                            color: t.ink,
                          ),
                        ),
                        SizedBox(height: s.rem(0.1875)),
                        Text(
                          widget.server.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(s.font(0.875), color: t.ink3),
                        ),
                      ],
                    ),
                  ),
                  if (widget.server.latencyMs != null) ...[
                    SizedBox(width: s.rem(0.75)),
                    Text(
                      '${widget.server.latencyMs} ms',
                      style: t
                          .bodyStyle(s.font(0.875), color: t.ink3)
                          .copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                  SizedBox(width: s.rem(0.75)),
                  EvIcon(EvIcons.right, size: s.rem(1.0), color: t.ink3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool _isTextSubmitKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.gameButtonA;

class _AddressInputField extends StatelessWidget {
  const _AddressInputField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    this.icon = EvIcons.globe,
    this.bad = false,
    this.obscureText = false,
    this.enabled = true,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;
  final EvIconData icon;
  final bool bad;
  final bool obscureText;
  final bool enabled;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? focusNode.requestFocus : null,
      child: ListenableBuilder(
        listenable: Listenable.merge([focusNode, controller]),
        builder: (_, _) {
          final focused = focusNode.hasFocus;
          final borderColor = bad
              ? _kCinemaErr
              : focused
              ? (t.isPaper ? t.brand : t.ink2)
              : t.line;
          final borderWidth = bad || focused ? 1.5 : 1.0;

          return Container(
            height: s.rem(3.0),
            padding: EdgeInsets.symmetric(horizontal: s.rem(1.0)),
            decoration: BoxDecoration(
              color: t.fill,
              borderRadius: BorderRadius.circular(s.rem(0.875)),
              border: Border.all(color: borderColor, width: borderWidth),
            ),
            child: Row(
              children: [
                EvIcon(icon, size: s.rem(1.125), color: t.ink3),
                SizedBox(width: s.rem(0.625)),
                Expanded(
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (controller.text.isEmpty)
                        IgnorePointer(
                          child: Text(
                            placeholder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyStyle(s.font(1.0), color: t.ink4),
                          ),
                        ),
                      Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: (_, event) {
                          final dirResult = evHandleTextFieldDirectionalKey(
                            focusNode,
                            event,
                            value: controller.value,
                          );
                          if (dirResult != KeyEventResult.ignored) {
                            return dirResult;
                          }
                          if (enabled &&
                              onSubmitted != null &&
                              event is KeyDownEvent &&
                              _isTextSubmitKey(event.logicalKey)) {
                            onSubmitted!(controller.text);
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: EditableText(
                          controller: controller,
                          focusNode: focusNode,
                          obscureText: obscureText,
                          readOnly: !enabled,
                          textInputAction: textInputAction,
                          maxLines: 1,
                          onSubmitted: enabled ? onSubmitted : null,
                          style: t.bodyStyle(s.font(1.0), color: t.ink),
                          cursorColor: t.isPaper ? t.brand : t.ink,
                          backgroundCursorColor: t.ink4,
                          selectionColor: t.brand.withValues(alpha: 0.28),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TallPrimaryButton extends StatefulWidget {
  const _TallPrimaryButton({
    super.key,
    required this.label,
    required this.height,
    this.trailingIcon,
    this.pill,
    required this.onPressed,
  });

  final String label;
  final double height;
  final EvIconData? trailingIcon;
  final bool? pill;
  final VoidCallback? onPressed;

  @override
  State<_TallPrimaryButton> createState() => _TallPrimaryButtonState();
}

class _TallPrimaryButtonState extends State<_TallPrimaryButton> {
  bool _hovered = false;
  bool _focused = false;
  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final hi = _enabled && (_hovered || _focused);
    final isPill = widget.pill ?? !t.isPaper;
    final radius = BorderRadius.circular(isPill ? 999.0 : s.rem(0.625));
    final bg = hi && t.isPaper ? const Color(0xFF9F4829) : t.priBg;

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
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
              scale: hi ? 1.03 : 1.0,
              duration: EvDurations.normal,
              curve: EvCurves.spring,
              child: Opacity(
                opacity: _enabled ? 1.0 : 0.45,
                child: Container(
                  height: widget.height,
                  padding: EdgeInsets.symmetric(horizontal: s.rem(1.125)),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: radius,
                    border: _focused
                        ? Border.all(color: t.focusColor, width: 1.5)
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label,
                        style: t.bodyStyle(
                          s.font(0.9375),
                          fontWeight: FontWeight.w600,
                          color: t.priFg,
                        ),
                      ),
                      if (widget.trailingIcon != null) ...[
                        SizedBox(width: s.rem(0.375)),
                        EvIcon(
                          widget.trailingIcon!,
                          size: s.rem(1.0),
                          color: t.priFg,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvLinkButton extends StatefulWidget {
  const _EvLinkButton({
    super.key,
    required this.label,
    required this.color,
    this.fontWeight = FontWeight.w500,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final FontWeight fontWeight;
  final VoidCallback? onPressed;

  @override
  State<_EvLinkButton> createState() => _EvLinkButtonState();
}

class _EvLinkButtonState extends State<_EvLinkButton> {
  bool _hovered = false;
  bool _focused = false;
  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final hi = _enabled && (_hovered || _focused);
    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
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
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: s.rem(0.25),
                vertical: s.rem(0.125),
              ),
              child: Text(
                widget.label,
                style: t
                    .bodyStyle(
                      s.font(0.9375),
                      fontWeight: widget.fontWeight,
                      color: widget.color,
                    )
                    .copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: hi ? widget.color : t.ink4,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginProfileTile extends StatefulWidget {
  const _LoginProfileTile({
    super.key,
    required this.label,
    this.subtitle,
    required this.avatar,
    required this.avatarSize,
    required this.selected,
    required this.dimmed,
    required this.enabled,
    required this.onActivate,
  });

  final String label;
  final String? subtitle;
  final Widget avatar;
  final double avatarSize;
  final bool selected;
  final bool dimmed;
  final bool enabled;
  final VoidCallback onActivate;

  @override
  State<_LoginProfileTile> createState() => _LoginProfileTileState();
}

class _LoginProfileTileState extends State<_LoginProfileTile> {
  bool _hovered = false;
  bool _focused = false;
  bool get _highlighted =>
      widget.selected || (widget.enabled && (_hovered || _focused));

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final lift = _highlighted ? -s.rem(0.25) : 0.0;
    final ringScale = _highlighted ? 1.08 : 1.0;

    return Semantics(
      button: true,
      selected: widget.selected,
      enabled: widget.enabled,
      label: widget.subtitle != null
          ? '${widget.label}（${widget.subtitle}）'
          : widget.label,
      child: Focus(
        canRequestFocus: widget.enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!widget.enabled || !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onActivate();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onActivate : null,
            child: AnimatedOpacity(
              duration: EvDurations.normal,
              opacity: widget.dimmed ? 0.35 : (widget.enabled ? 1.0 : 0.6),
              child: SizedBox(
                width: widget.avatarSize + s.rem(1.75),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: EvDurations.medium,
                      curve: EvCurves.out,
                      transformAlignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..translateByDouble(0.0, lift, 0.0, 1.0)
                        ..scaleByDouble(ringScale, ringScale, 1.0, 1.0),
                      padding: const EdgeInsets.all(3.0),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _highlighted ? t.bg : _kTransparent,
                        border: Border.all(
                          color: _highlighted ? t.ink : _kTransparent,
                          width: 3.0,
                        ),
                        boxShadow: _highlighted ? t.cardShadowHi : null,
                      ),
                      child: widget.avatar,
                    ),
                    SizedBox(height: s.rem(1.0)),
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: t.bodyStyle(
                        s.font(1.1875),
                        fontWeight: FontWeight.w500,
                        color: _highlighted ? t.ink : t.ink2,
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      SizedBox(height: s.rem(0.25)),
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: t.bodyStyle(s.font(0.875), color: t.ink3),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RememberCheckbox extends StatefulWidget {
  const _RememberCheckbox({
    super.key,
    required this.checked,
    required this.enabled,
    required this.onToggle,
  });

  final bool checked;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  State<_RememberCheckbox> createState() => _RememberCheckboxState();
}

String get _rememberLabel => evThisDevice.contains('Mac')
    ? '记住密码（存在这台 Mac 的钥匙串里）'
    : '记住密码（存在$evThisDevice上）';

class _RememberCheckboxState extends State<_RememberCheckbox> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return Semantics(
      checked: widget.checked,
      enabled: widget.enabled,
      label: _rememberLabel,
      child: Focus(
        canRequestFocus: widget.enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (_, e) {
          if (!widget.enabled || !evIsActivateKey(e)) {
            return KeyEventResult.ignored;
          }
          widget.onToggle();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onToggle : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: EvDurations.fast,
                  width: s.rem(1.125),
                  height: s.rem(1.125),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.checked ? t.priBg : t.fill,
                    borderRadius: BorderRadius.circular(s.rem(0.3125)),
                    border: Border.all(
                      color: _focused
                          ? t.focusColor
                          : (widget.checked ? t.priBg : t.line),
                      width: _focused ? 1.5 : 1.0,
                    ),
                  ),
                  child: widget.checked
                      ? EvIcon(
                          EvIcons.check,
                          size: s.rem(0.75),
                          color: t.priFg,
                        )
                      : null,
                ),
                SizedBox(width: s.rem(0.5)),
                Text(
                  _rememberLabel,
                  style: t.bodyStyle(s.font(0.9375), color: t.ink3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
