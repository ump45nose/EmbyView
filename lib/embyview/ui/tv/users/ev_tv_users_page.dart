import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

/// Large-screen avatar user switcher aligning with Mac's `EvUsersPage`.
class EvTvUsersPage extends StatefulWidget {
  const EvTvUsersPage({super.key, this.route = const EvTvUsersRoute(), this.onSelected, this.onAddAccount, this.onSwitchServer, this.onSignOut});

  final EvTvUsersRoute route;
  final ValueChanged<AccountProfile>? onSelected;
  final VoidCallback? onAddAccount, onSwitchServer, onSignOut;

  @override
  State<EvTvUsersPage> createState() => _EvTvUsersPageState();
}

class _EvTvUsersPageState extends State<EvTvUsersPage> {
  EvTvScope? _scope;
  EmbyViewAccounts? _boundAccounts;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  AccountSnapshot _snapshot = const AccountSnapshot(phase: AccountPhase.choosing);

  bool _busy = false;
  String? _switchingId, _statusText, _errorMessage;
  AccountProfile? _failedProfile, _passwordProfile;
  Object? _modalToken;
  final _passwordCtrl = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'ev_tv_users_password');

  List<AccountProfile> get _profiles => [
    ..._snapshot.profiles,
    if (_snapshot.current != null && _snapshot.profiles.every((p) => p.id != _snapshot.current!.id)) _snapshot.current!,
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    _scope = scope;
    if (!identical(_boundAccounts, scope.services.accounts)) {
      _boundAccounts = scope.services.accounts;
      unawaited(_accountsSub?.cancel());
      _snapshot = _boundAccounts!.snapshot;
      _accountsSub = _boundAccounts!.changes.listen((next) {
        if (mounted) setState(() { _snapshot = next; if (!_busy && next.failure != null) _errorMessage ??= next.failure!.reason; });
      });
    }
  }

  static bool _needsPassword(EmbyViewFailure f) {
    const codes = {'password_required', 'auth_required', 'unauthorized', 'invalid_credentials', 'sign_in_failed'};
    return (f.code != null && codes.contains(f.code!.toLowerCase())) || f.reason.contains('密码') || f.reason.contains('重新登录');
  }

  static String? _formatLastUsed(AccountProfile p) {
    if (p.lastUsedLabel?.trim().isNotEmpty == true) return p.lastUsedLabel!.trim();
    final dt = p.lastUsedAt;
    if (dt == null) return null;
    final diff = DateTime.now().difference(dt);
    if (diff.inDays <= 0) return '今天用过';
    if (diff.inDays == 1) return '昨天用过';
    return diff.inDays < 30 ? '${diff.inDays} 天前用过' : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} 用过';
  }

  Future<void> _onProfileSelected(AccountProfile p) async {
    if (_busy) return;
    if (_snapshot.current?.id == p.id && _snapshot.phase == AccountPhase.signedIn) {
      widget.onSelected != null ? widget.onSelected!(p) : _scope?.nav.pop();
      return;
    }
    await _performSwitch(p);
  }

  Future<void> _performSwitch(AccountProfile p, {String? password}) async {
    final accounts = _boundAccounts;
    if (accounts == null || _busy) return;
    setState(() { _busy = true; _switchingId = p.id; _statusText = '正在切换至 ${p.displayName}…'; _errorMessage = null; _failedProfile = null; });
    try {
      await accounts.switchTo(p.id, password: password);
      if (!mounted) return;
      _closePasswordModal(restoreFocus: false);
      final snap = accounts.snapshot, selected = snap.current ?? p;
      setState(() { _snapshot = snap; _busy = false; _switchingId = _statusText = _errorMessage = null; });
      widget.onSelected != null ? widget.onSelected!(selected) : _scope?.nav.goHome();
    } catch (e) {
      if (!mounted) return;
      final failure = e is EmbyViewFailure ? e : null;
      final askPw = password != null || (failure != null && _needsPassword(failure));
      setState(() { _busy = false; _switchingId = _statusText = null; _errorMessage = failure?.reason ?? '切换用户失败，请重试。'; _failedProfile = p; });
      if (askPw && _passwordProfile?.id != p.id) _openPasswordModal(p);
    }
  }

  void _openPasswordModal(AccountProfile p) {
    _passwordCtrl.clear();
    final nav = _scope?.nav;
    if (_modalToken == null && nav != null) {
      _modalToken = nav.openModal(onClose: () { if (mounted) setState(() { _modalToken = null; _passwordProfile = null; }); });
    }
    setState(() => _passwordProfile = p);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _passwordFocus.canRequestFocus) _passwordFocus.requestFocus(); });
  }

  void _closePasswordModal({bool restoreFocus = true}) {
    final token = _modalToken;
    _modalToken = null; _passwordCtrl.clear();
    if (token != null) _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus);
    if (mounted && _passwordProfile != null) setState(() => _passwordProfile = null);
  }

  Future<void> _signOut() async {
    final accounts = _boundAccounts;
    if (accounts == null || _busy) return;
    setState(() { _busy = true; _statusText = '正在退出当前账号…'; _errorMessage = null; });
    try {
      await accounts.signOut();
      if (!mounted) return;
      setState(() { _busy = false; _statusText = null; });
      widget.onSignOut != null ? widget.onSignOut!() : _scope?.nav.push(const EvTvLoginRoute(initialStep: 'users'));
    } catch (e) {
      if (mounted) setState(() { _busy = false; _statusText = null; _errorMessage = e is EmbyViewFailure ? e.reason : '退出账号失败，请重试。'; });
    }
  }

  void _openAddOrSwitchServer() {
    if (_busy) return;
    if (widget.onAddAccount != null) { widget.onAddAccount!(); return; }
    if (widget.onSwitchServer != null) { widget.onSwitchServer!(); return; }
    _scope?.nav.push(const EvTvLoginRoute(initialStep: 'server'));
  }

  @override
  void dispose() {
    if (_modalToken != null) _scope?.nav.closeModal(token: _modalToken, restoreFocus: false);
    unawaited(_accountsSub?.cancel());
    _passwordCtrl.dispose(); _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final profiles = _profiles, currentId = _snapshot.current?.id;
    final serverName = _snapshot.serverName?.trim() ?? '', addr = formatServerAddressForDisplay(_snapshot.activeAddress?.url ?? _snapshot.serverAddress ?? '');
    final serverLine = [if (serverName.isNotEmpty) serverName, if (addr.isNotEmpty) addr].join(' · ');
    final errColor = evTvErrorColor(theme);

    return ColoredBox(
      key: const Key('ev_tv_users_page'), color: theme.bg,
      child: Stack(fit: StackFit.expand, children: [
        LayoutBuilder(builder: (_, c) => SingleChildScrollView(
          padding: scale.safePadding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: (c.maxHeight - scale.safeVertical * 2).clamp(0.0, double.infinity)),
            child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('谁在看？', key: const Key('ev_tv_users_title'), style: theme.displayStyle(scale.displayFont(48), color: theme.ink)),
              if (serverLine.isNotEmpty) ...[
                SizedBox(height: scale.dp(10)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  EvIcon(EvIcons.server, size: scale.dp(22), color: theme.ink3), SizedBox(width: scale.dp(10)),
                  Text(serverLine, style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3)),
                ]),
              ],
              SizedBox(height: scale.dp(46)),
              Wrap(key: const Key('ev_tv_users_list'), alignment: WrapAlignment.center, spacing: scale.dp(44), runSpacing: scale.dp(32), children: [
                for (var i = 0; i < profiles.length; i++) _buildProfileCard(theme, scale, scope, profiles[i], i, isCurrent: profiles[i].id == currentId, autofocus: i == 0 && _passwordProfile == null),
              ]),
              if (_statusText != null) ...[SizedBox(height: scale.dp(26)), Text(_statusText!, key: const Key('ev_tv_users_status'), style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2))],
              if (_errorMessage != null) ...[
                SizedBox(height: scale.dp(24)),
                Container(
                  key: const Key('ev_tv_users_error'), padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(16)),
                  decoration: BoxDecoration(color: errColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(scale.dp(16)), border: Border.all(color: errColor.withValues(alpha: 0.42))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(child: Text(_errorMessage!, style: theme.bodyStyle(scale.auxFont(20), color: errColor))),
                    if (_failedProfile != null) ...[
                      SizedBox(width: scale.dp(18)),
                      EvTvButton.secondary(key: const Key('ev_tv_users_retry_btn'), label: '重试', onActivity: scope.reportActivity, onPressed: _busy ? null : () => unawaited(_performSwitch(_failedProfile!))),
                      SizedBox(width: scale.dp(12)),
                      EvTvButton.secondary(key: const Key('ev_tv_users_enter_pw_btn'), label: '输入密码', onActivity: scope.reportActivity, onPressed: _busy ? null : () => _openPasswordModal(_failedProfile!)),
                    ],
                  ]),
                ),
              ],
              SizedBox(height: scale.dp(48)),
              Wrap(alignment: WrapAlignment.center, spacing: scale.dp(20), runSpacing: scale.dp(16), children: [
                EvTvButton.secondary(key: const Key('ev_tv_users_add_or_switch_btn'), icon: EvIcons.server, label: '添加账号 / 切换服务器', onActivity: scope.reportActivity, onPressed: _busy ? null : _openAddOrSwitchServer),
                if (_snapshot.current != null) EvTvButton.secondary(key: const Key('ev_tv_users_sign_out_btn'), icon: EvIcons.logout, label: '退出当前账号', onActivity: scope.reportActivity, onPressed: _busy ? null : () => unawaited(_signOut())),
              ]),
            ])),
          ),
        )),
        if (_passwordProfile != null) _buildPasswordOverlay(theme, scale, scope, _passwordProfile!),
      ]),
    );
  }

  Widget _buildProfileCard(EvTheme theme, EvTvScale scale, EvTvScope scope, AccountProfile p, int index, {required bool isCurrent, required bool autofocus}) {
    final d = scale.dp(168), bg = kEvTvAvatarPalette[index % kEvTvAvatarPalette.length], lastUsed = _formatLastUsed(p);
    final status = _switchingId == p.id ? '切换中…' : (isCurrent ? (lastUsed != null ? '当前 · $lastUsed' : '当前') : lastUsed);
    return EvTvFocusable(
      key: Key('ev_tv_users_profile_${p.id}'), kind: EvTvFocusKind.card, autofocus: autofocus, onActivity: scope.reportActivity,
      onSelect: _busy ? null : () => unawaited(_onProfileSelected(p)), semanticLabel: status != null ? '${p.displayName}（$status）' : p.displayName,
      builder: (_, focused) => SizedBox(width: d + scale.dp(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
        EvTvUserAvatar(
          designDiameter: 168, avatar: p.avatar, profileId: p.id, fallbackTitle: p.displayName,
          backgroundColor: bg, focused: focused, border: isCurrent && !focused ? Border.all(color: theme.brand, width: scale.dp(4)) : null,
        ),
        SizedBox(height: scale.dp(16)),
        Text(p.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
          style: theme.bodyStyle(scale.bodyFont(24), fontWeight: (focused || isCurrent) ? FontWeight.w700 : FontWeight.w500, color: focused ? theme.ink : theme.ink2)),
        if (status != null) ...[
          SizedBox(height: scale.dp(4)),
          Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: theme.bodyStyle(scale.auxFont(19), color: isCurrent ? theme.brand : theme.ink3)),
        ],
      ])),
    );
  }

  Widget _buildPasswordOverlay(EvTheme theme, EvTvScale scale, EvTvScope scope, AccountProfile p) => Positioned.fill(
    key: const Key('ev_tv_users_password_modal'),
    child: ColoredBox(color: const Color.fromRGBO(0, 0, 0, 0.56), child: Center(child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.dp(820)),
      child: EvTvGlass(solid: true, borderRadius: BorderRadius.circular(scale.dp(24)), padding: EdgeInsets.all(scale.dp(34)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('为 ${p.displayName} 输入密码', style: theme.displayStyle(scale.displayFont(32), color: theme.ink)),
          SizedBox(height: scale.dp(20)),
          EvTvVoiceTextField(key: const Key('ev_tv_users_password_field'), voice: scope.services.voice, controller: _passwordCtrl, focusNode: _passwordFocus,
            autofocus: true, obscureText: true, label: '密码', hintText: '按 OK 语音输入，按 ▶ 切屏幕键盘', onActivity: scope.reportActivity,
            onSubmitted: (v) => unawaited(_performSwitch(p, password: v))),
          SizedBox(height: scale.dp(24)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            EvTvButton.secondary(key: const Key('ev_tv_users_password_cancel_btn'), label: '取消', onActivity: scope.reportActivity, onPressed: _busy ? null : _closePasswordModal),
            SizedBox(width: scale.dp(14)),
            EvTvButton.primary(key: const Key('ev_tv_users_password_submit_btn'), label: _busy ? '验证中…' : '验证并切换', onActivity: scope.reportActivity,
              onPressed: _busy ? null : () => unawaited(_performSwitch(p, password: _passwordCtrl.text))),
          ]),
        ])),
    ))),
  );
}
