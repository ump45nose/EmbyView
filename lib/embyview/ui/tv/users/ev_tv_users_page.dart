import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/focus.dart';
import 'package:moonfin/embyview/ui/tv/kit/kit.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';
import 'package:moonfin/embyview/ui/tv/users/ev_tv_profile_avatar.dart';

/// Large-screen "Who's watching?" profile switcher & local account manager
/// aligned with `b13-profiles.png` and `proto.js:1812-1826`.
class EvTvUsersPage extends StatefulWidget {
  const EvTvUsersPage({
    super.key,
    this.route = const EvTvUsersRoute(),
    this.onSelected,
    this.onAddAccount,
    this.onSwitchServer,
    this.onSignOut,
  });

  final EvTvUsersRoute route;
  final ValueChanged<AccountProfile>? onSelected;
  final VoidCallback? onAddAccount, onSwitchServer, onSignOut;

  @override
  State<EvTvUsersPage> createState() => _EvTvUsersPageState();
}

class _EvTvUsersPageState extends State<EvTvUsersPage> {
  EvTvScope? _scope;
  EvTvNavController? _boundNav;
  EmbyViewAccounts? _boundAccounts;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  AccountSnapshot _snapshot = const AccountSnapshot(phase: AccountPhase.choosing);

  bool _manageMode = false;
  bool _busy = false;
  String? _switchingId, _statusText, _errorMessage;
  AccountProfile? _failedProfile, _passwordProfile, _confirmRemoveProfile;
  Object? _modalToken;

  final _passwordCtrl = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'ev_tv_users_password');
  final _manageBtnFocus = FocusNode(debugLabel: 'ev_tv_users_manage_btn');
  final Map<String, FocusNode> _profileNodes = {};
  final Map<String, FocusNode> _removeNodes = {};

  List<AccountProfile> get _profiles => [
    ..._snapshot.profiles,
    if (_snapshot.current != null &&
        _snapshot.profiles.every((p) => p.id != _snapshot.current!.id))
      _snapshot.current!,
  ];

  FocusNode _profileNodeFor(String id) =>
      _profileNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_users_profile_$id'));

  FocusNode _removeNodeFor(String id) =>
      _removeNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ev_tv_users_remove_$id'));

  void _pruneStaleNodes(List<AccountProfile> active) {
    final ids = active.map((p) => p.id).toSet();
    for (final map in [_profileNodes, _removeNodes]) {
      final stale = map.keys.where((k) => !ids.contains(k)).toList();
      for (final k in stale) {
        map.remove(k)?.dispose();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvTvScope.of(context);
    _scope = scope;
    final nav = scope.nav;
    if (!identical(_boundNav, nav)) {
      if (_boundNav != null && _boundNav!.currentEntry.onLocalBack == _handleLocalBack) {
        _boundNav!.currentEntry.onLocalBack = null;
      }
      _boundNav = nav;
      if (nav.current is EvTvUsersRoute) {
        nav.currentEntry.onLocalBack = _handleLocalBack;
      }
    }
    if (!identical(_boundAccounts, scope.services.accounts)) {
      _boundAccounts = scope.services.accounts;
      unawaited(_accountsSub?.cancel());
      _snapshot = _boundAccounts!.snapshot;
      _accountsSub = _boundAccounts!.changes.listen((next) {
        if (!mounted) return;
        setState(() {
          _snapshot = next;
          if (_confirmRemoveProfile != null &&
              _profiles.every((p) => p.id != _confirmRemoveProfile!.id)) {
            _confirmRemoveProfile = null;
          }
          if (!_busy && next.failure != null) {
            _errorMessage ??= next.failure!.reason;
          }
        });
      });
    }
  }

  static bool _needsPassword(EmbyViewFailure f) {
    const codes = {
      'password_required',
      'auth_required',
      'unauthorized',
      'invalid_credentials',
      'sign_in_failed',
    };
    return (f.code != null && codes.contains(f.code!.toLowerCase())) ||
        f.reason.contains('密码') ||
        f.reason.contains('重新登录');
  }

  static String? _formatLastUsed(AccountProfile p) {
    if (p.lastUsedLabel?.trim().isNotEmpty == true) return p.lastUsedLabel!.trim();
    final dt = p.lastUsedAt;
    if (dt == null) return null;
    final diff = DateTime.now().difference(dt);
    if (diff.inDays <= 0) return '今天用过';
    if (diff.inDays == 1) return '昨天用过';
    return diff.inDays < 30
        ? '${diff.inDays} 天前用过'
        : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} 用过';
  }

  void _focusLater(FocusNode? node) {
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.canRequestFocus) node.requestFocus();
    });
  }

  bool _handleLocalBack() {
    if (_busy) return true;
    if (_confirmRemoveProfile != null) {
      _closeRemoveConfirmModal();
      return true;
    }
    if (_passwordProfile != null) {
      _closePasswordModal();
      return true;
    }
    if (_manageMode) {
      _exitManageMode();
      return true;
    }
    return false;
  }

  void _enterManageMode() {
    if (_busy || _manageMode) return;
    setState(() {
      _manageMode = true;
      _errorMessage = null;
      _failedProfile = null;
    });
    final list = _profiles;
    _focusLater(list.isNotEmpty ? _removeNodeFor(list.first.id) : _manageBtnFocus);
  }

  void _exitManageMode() {
    if (!_manageMode) return;
    setState(() {
      _manageMode = false;
      _confirmRemoveProfile = null;
    });
    final list = _profiles;
    _focusLater(list.isNotEmpty ? _profileNodeFor(list.first.id) : _manageBtnFocus);
  }

  void _openModalToken(VoidCallback onExternalClose) {
    final nav = _scope?.nav;
    if (_modalToken == null && nav != null) {
      _modalToken = nav.openModal(onClose: onExternalClose);
    }
  }

  void _releaseModalToken({bool restoreFocus = true}) {
    final token = _modalToken;
    _modalToken = null;
    if (token != null) {
      _scope?.nav.closeModal(token: token, restoreFocus: restoreFocus);
    }
  }

  Future<void> _onProfileSelected(AccountProfile p) async {
    if (_busy || _manageMode) return;
    if (_snapshot.current?.id == p.id && _snapshot.phase == AccountPhase.signedIn) {
      widget.onSelected != null ? widget.onSelected!(p) : _scope?.nav.pop();
      return;
    }
    await _performSwitch(p);
  }

  Future<void> _performSwitch(AccountProfile p, {String? password}) async {
    final accounts = _boundAccounts;
    if (accounts == null || _busy) return;
    setState(() {
      _busy = true;
      _switchingId = p.id;
      _statusText = '正在切换至 ${p.displayName}…';
      _errorMessage = null;
      _failedProfile = null;
    });
    try {
      await accounts.switchTo(p.id, password: password);
      if (!mounted) return;
      _closePasswordModal(restoreFocus: false);
      final snap = accounts.snapshot;
      final selected = snap.current ?? p;
      setState(() {
        _snapshot = snap;
        _busy = false;
        _switchingId = null;
        _statusText = null;
        _errorMessage = null;
      });
      widget.onSelected != null ? widget.onSelected!(selected) : _scope?.nav.goHome();
    } catch (e) {
      if (!mounted) return;
      final failure = e is EmbyViewFailure ? e : null;
      final askPw = password != null || (failure != null && _needsPassword(failure));
      setState(() {
        _busy = false;
        _switchingId = null;
        _statusText = null;
        _errorMessage = failure?.reason ?? '切换用户失败，请重试。';
        _failedProfile = p;
      });
      if (askPw && _passwordProfile?.id != p.id) {
        _openPasswordModal(p);
      }
    }
  }

  void _openPasswordModal(AccountProfile p) {
    _passwordCtrl.clear();
    _openModalToken(() {
      if (mounted) {
        setState(() {
          _modalToken = null;
          _passwordProfile = null;
        });
      }
    });
    setState(() => _passwordProfile = p);
    _focusLater(_passwordFocus);
  }

  void _closePasswordModal({bool restoreFocus = true}) {
    _passwordCtrl.clear();
    _releaseModalToken(restoreFocus: restoreFocus);
    if (mounted && _passwordProfile != null) {
      setState(() => _passwordProfile = null);
    }
  }

  void _openRemoveConfirmModal(AccountProfile p) {
    if (_busy) return;
    _openModalToken(() {
      if (mounted) {
        setState(() {
          _modalToken = null;
          _confirmRemoveProfile = null;
        });
      }
    });
    setState(() => _confirmRemoveProfile = p);
  }

  void _closeRemoveConfirmModal({bool restoreFocus = true}) {
    final target = _confirmRemoveProfile;
    _releaseModalToken(restoreFocus: restoreFocus);
    if (mounted && _confirmRemoveProfile != null) {
      setState(() => _confirmRemoveProfile = null);
    }
    if (restoreFocus && target != null && _manageMode) {
      _focusLater(_removeNodeFor(target.id));
    }
  }

  Future<void> _performRemove(AccountProfile p) async {
    final accounts = _boundAccounts;
    if (accounts == null || _busy) return;
    final prevList = _profiles;
    final removedIndex = prevList.indexWhere((item) => item.id == p.id);
    final wasCurrent = _snapshot.current?.id == p.id;
    _closeRemoveConfirmModal(restoreFocus: false);
    setState(() {
      _busy = true;
      _statusText = '正在移出 ${p.displayName}…';
      _errorMessage = null;
    });
    try {
      await accounts.removeLocalAccount(p.id);
      if (!mounted) return;
      final snap = accounts.snapshot;
      setState(() {
        _snapshot = snap;
        _busy = false;
        _statusText = null;
      });
      if (wasCurrent) {
        if (widget.onSignOut != null) {
          widget.onSignOut!();
        } else {
          final step = snap.phase == AccountPhase.choosing ? 'users' : 'server';
          _scope?.nav.push(EvTvLoginRoute(initialStep: step));
        }
        return;
      }
      final nextList = _profiles;
      _pruneStaleNodes(nextList);
      if (nextList.isEmpty) {
        setState(() => _manageMode = false);
      } else {
        final fallbackIndex = removedIndex.clamp(0, nextList.length - 1);
        _focusLater(_removeNodeFor(nextList[fallbackIndex].id));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusText = null;
        _errorMessage = e is EmbyViewFailure ? e.reason : '无法移出本机账号，请重试。';
      });
      _focusLater(_manageBtnFocus);
    }
  }

  void _openAddAccount() {
    if (_busy) return;
    if (widget.onAddAccount != null) {
      widget.onAddAccount!();
      return;
    }
    _scope?.nav.push(const EvTvLoginRoute(initialStep: 'users'));
  }

  void _openSwitchServer() {
    if (_busy) return;
    if (widget.onSwitchServer != null) {
      widget.onSwitchServer!();
      return;
    }
    _scope?.nav.push(const EvTvLoginRoute(initialStep: 'server'));
  }

  @override
  void dispose() {
    if (_boundNav != null && _boundNav!.currentEntry.onLocalBack == _handleLocalBack) {
      _boundNav!.currentEntry.onLocalBack = null;
    }
    if (_modalToken != null) {
      _scope?.nav.closeModal(token: _modalToken, restoreFocus: false);
    }
    unawaited(_accountsSub?.cancel());
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    _manageBtnFocus.dispose();
    for (final n in _profileNodes.values) {
      n.dispose();
    }
    for (final n in _removeNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    final scope = EvTvScope.of(context);
    final profiles = _profiles;
    final hasModal = _passwordProfile != null || _confirmRemoveProfile != null;

    return Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: (_, e) {
        if (EvTvGamepadMapper.isBackEvent(
              e,
              isEditingText: EvTvGamepadMapper.isTextInputFocused(),
            ) &&
            _handleLocalBack()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        key: const Key('ev_tv_users_page'),
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: ExcludeFocus(
              child: CustomPaint(
                painter: _UsersAmbientPainter(isPaper: theme.isPaper, bg: theme.bg),
              ),
            ),
          ),
          if (_snapshot.phase == AccountPhase.restoring && profiles.isEmpty)
            const EvTvStateBlock.loading(label: '正在恢复登录状态…')
          else if (profiles.isEmpty)
            EvTvStateBlock.empty(
              title: '还没有已保存的账号',
              description: '连接你的 Emby 服务器后，可以在这里快速切换家人和访客账号。',
              icon: EvIcons.users,
              action: EvTvStateAction(
                key: const Key('ev_tv_users_add_or_switch_btn'),
                label: '去登录 / 换服务器',
                icon: EvIcons.server,
                onPressed: _openSwitchServer,
              ),
            )
          else
            _buildProfilesBody(theme, scale, scope, profiles, hasModal),
          if (_passwordProfile != null)
            _buildPasswordOverlay(theme, scale, scope, _passwordProfile!),
          if (_confirmRemoveProfile != null)
            _buildRemoveConfirmOverlay(theme, scale, scope, _confirmRemoveProfile!),
        ],
      ),
    );
  }

  Widget _buildProfilesBody(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    List<AccountProfile> profiles,
    bool hasModal,
  ) {
    final currentId = _snapshot.current?.id;
    final serverName = _snapshot.serverName?.trim() ?? '';
    final addr = formatServerAddressForDisplay(
      _snapshot.activeAddress?.url ?? _snapshot.serverAddress ?? '',
    );
    final serverLine = [
      if (serverName.isNotEmpty) serverName,
      if (addr.isNotEmpty) addr,
    ].join(' · ');

    return LayoutBuilder(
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
                Text(
                  _manageMode ? '管理这台电视上的账号' : '谁在看？',
                  key: const Key('ev_tv_users_title'),
                  textAlign: TextAlign.center,
                  style: theme.displayStyle(scale.display(64), color: theme.ink),
                ),
                if (_manageMode) ...[
                  SizedBox(height: scale.dp(12)),
                  Text(
                    '只删这台电视上保存的登录，服务器上的账号不受影响',
                    key: const Key('ev_tv_users_subtitle'),
                    textAlign: TextAlign.center,
                    style: theme.bodyStyle(scale.type.aux, color: theme.ink3),
                  ),
                ],
                SizedBox(height: scale.dp(56)),
                Wrap(
                  key: const Key('ev_tv_users_list'),
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.start,
                  spacing: scale.dp(56),
                  runSpacing: scale.dp(36),
                  children: [
                    for (var i = 0; i < profiles.length; i++)
                      _buildProfileColumn(
                        theme,
                        scale,
                        scope,
                        profiles[i],
                        i,
                        isCurrent: profiles[i].id == currentId,
                        autofocus: i == 0 && !hasModal && !_manageMode,
                      ),
                    if (!_manageMode) _buildAddUserTile(theme, scale, scope),
                  ],
                ),
                if (_statusText != null) ...[
                  SizedBox(height: scale.dp(28)),
                  Text(
                    _statusText!,
                    key: const Key('ev_tv_users_status'),
                    style: theme.bodyStyle(scale.type.body, color: theme.ink2),
                  ),
                ],
                if (_errorMessage != null) ...[
                  SizedBox(height: scale.dp(26)),
                  _buildErrorBanner(theme, scale, scope, _errorMessage!),
                ],
                SizedBox(height: scale.dp(64)),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: scale.dp(980)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(height: math.max(1.0, scale.dp(1)), color: theme.line),
                      SizedBox(height: scale.dp(22)),
                      _buildFooter(theme, scale, scope, serverLine),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileColumn(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    AccountProfile p,
    int index, {
    required bool isCurrent,
    required bool autofocus,
  }) {
    const double avatarDu = 180.0;
    final d = scale.dp(avatarDu);
    final lastUsed = _formatLastUsed(p);
    final switching = _switchingId == p.id;
    final tokens = EvTvTokens.of(context);

    Widget avatarTile(bool focused) => SizedBox(
      width: d + scale.dp(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvTvProfileAvatar(
            designDiameter: avatarDu,
            avatar: p.avatar,
            profileId: p.id,
            displayName: p.displayName,
            colorIndex: index,
            focused: focused,
            border: isCurrent && !focused
                ? Border.all(color: tokens.accent, width: scale.dp(3))
                : null,
          ),
          SizedBox(height: scale.dp(20)),
          Text(
            p.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.bodyStyle(
              scale.type.label,
              fontWeight: (focused || isCurrent) ? FontWeight.w600 : FontWeight.w500,
              color: focused ? theme.ink : theme.ink2,
            ),
          ),
          if (switching) ...[
            SizedBox(height: scale.dp(8)),
            Text(
              '切换中…',
              maxLines: 1,
              style: theme.bodyStyle(scale.type.aux, color: tokens.accent),
            ),
          ] else if (isCurrent) ...[
            SizedBox(height: scale.dp(8)),
            Text(
              lastUsed != null ? '当前 · $lastUsed' : '当前',
              key: Key('ev_tv_users_current_${p.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(scale.type.aux, color: theme.ink3),
            ),
          ] else if (lastUsed != null) ...[
            SizedBox(height: scale.dp(8)),
            Text(
              lastUsed,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(scale.type.aux, color: theme.ink3),
            ),
          ],
        ],
      ),
    );

    if (_manageMode) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KeyedSubtree(
            key: Key('ev_tv_users_profile_${p.id}'),
            child: avatarTile(false),
          ),
          SizedBox(height: scale.dp(18)),
          EvTvPill(
            key: Key('ev_tv_users_remove_btn_${p.id}'),
            focusNode: _removeNodeFor(p.id),
            icon: EvIcons.x,
            label: isCurrent ? '退出并移出' : '移出本机',
            accent: isCurrent,
            onActivity: scope.reportActivity,
            onPressed: _busy ? null : () => _openRemoveConfirmModal(p),
          ),
        ],
      );
    }

    return EvTvFocusable(
      key: Key('ev_tv_users_profile_${p.id}'),
      focusNode: _profileNodeFor(p.id),
      kind: EvTvFocusKind.card,
      autofocus: autofocus,
      onActivity: scope.reportActivity,
      onSelect: _busy ? null : () => unawaited(_onProfileSelected(p)),
      semanticLabel: isCurrent ? '${p.displayName}（当前）' : p.displayName,
      builder: (_, focused) => avatarTile(focused),
    );
  }

  Widget _buildAddUserTile(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    const double avatarDu = 180.0;
    final d = scale.dp(avatarDu);
    final tokens = EvTvTokens.of(context);
    return EvTvFocusable(
      key: const Key('ev_tv_users_add_btn'),
      kind: EvTvFocusKind.card,
      onActivity: scope.reportActivity,
      onSelect: _busy ? null : _openAddAccount,
      semanticLabel: '添加用户',
      builder: (_, focused) => SizedBox(
        width: d + scale.dp(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
                size: scale.dp(56),
                color: focused ? tokens.focusFg : theme.ink3,
              ),
            ),
            SizedBox(height: scale.dp(20)),
            Text(
              '添加用户',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.bodyStyle(
                scale.type.label,
                fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                color: focused ? theme.ink : theme.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    String message,
  ) {
    final errColor = evTvErrorColor(theme);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: scale.dp(1120)),
      child: Container(
        key: const Key('ev_tv_users_error'),
        padding: EdgeInsets.symmetric(
          horizontal: scale.dp(26),
          vertical: scale.dp(18),
        ),
        decoration: BoxDecoration(
          color: errColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(scale.dp(18)),
          border: Border.all(
            color: errColor.withValues(alpha: 0.44),
            width: math.max(1.0, scale.dp(1.5)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                message,
                style: theme.bodyStyle(scale.type.body, color: errColor, height: 1.4),
              ),
            ),
            if (_failedProfile != null) ...[
              SizedBox(width: scale.dp(20)),
              EvTvButton.secondary(
                key: const Key('ev_tv_users_retry_btn'),
                label: '重试',
                onActivity: scope.reportActivity,
                onPressed: _busy ? null : () => unawaited(_performSwitch(_failedProfile!)),
              ),
              SizedBox(width: scale.dp(12)),
              EvTvButton.secondary(
                key: const Key('ev_tv_users_enter_pw_btn'),
                label: '输入密码',
                onActivity: scope.reportActivity,
                onPressed: _busy ? null : () => _openPasswordModal(_failedProfile!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    String serverLine,
  ) {
    return Row(
      key: const Key('ev_tv_users_footer'),
      children: [
        Expanded(
          child: Row(
            key: const Key('ev_tv_users_server_info'),
            children: [
              EvIcon(EvIcons.server, size: scale.dp(28), color: theme.ink3),
              SizedBox(width: scale.dp(12)),
              Flexible(
                child: Text(
                  serverLine.isNotEmpty ? serverLine : '未配置服务器',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodyStyle(scale.type.aux, color: theme.ink3),
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: scale.dp(20)),
        if (_manageMode)
          EvTvButton.primary(
            key: const Key('ev_tv_users_manage_btn'),
            focusNode: _manageBtnFocus,
            label: '完成',
            onActivity: scope.reportActivity,
            onPressed: _busy ? null : _exitManageMode,
          )
        else ...[
          EvTvButton.secondary(
            key: const Key('ev_tv_users_manage_btn'),
            focusNode: _manageBtnFocus,
            icon: EvIcons.edit,
            label: '管理',
            onActivity: scope.reportActivity,
            onPressed: _busy ? null : _enterManageMode,
          ),
          SizedBox(width: scale.dp(14)),
          EvTvButton.secondary(
            key: const Key('ev_tv_users_add_or_switch_btn'),
            icon: EvIcons.server,
            label: '换服务器',
            onActivity: scope.reportActivity,
            onPressed: _busy ? null : _openSwitchServer,
          ),
        ],
      ],
    );
  }

  Widget _buildPasswordOverlay(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    AccountProfile p,
  ) {
    final errColor = evTvErrorColor(theme);
    return Positioned.fill(
      key: const Key('ev_tv_users_password_modal'),
      child: ColoredBox(
        color: EvTvTokens.of(context).scrim,
        child: Center(
          child: FocusScope(
            autofocus: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: scale.dp(880)),
              child: EvTvGlass(
                solid: true,
                borderRadius: BorderRadius.circular(scale.dp(28)),
                padding: EdgeInsets.all(scale.dp(40)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '为 ${p.displayName} 输入密码',
                      style: theme.displayStyle(scale.type.title, color: theme.ink),
                    ),
                    SizedBox(height: scale.dp(24)),
                    EvTvVoiceTextField(
                      key: const Key('ev_tv_users_password_field'),
                      voice: scope.services.voice,
                      controller: _passwordCtrl,
                      focusNode: _passwordFocus,
                      autofocus: true,
                      obscureText: true,
                      label: '密码',
                      hintText: '按 OK 语音输入，按 ► 切屏幕键盘',
                      onActivity: scope.reportActivity,
                      onSubmitted: (v) => unawaited(_performSwitch(p, password: v)),
                    ),
                    if (_errorMessage != null) ...[
                      SizedBox(height: scale.dp(16)),
                      Text(
                        _errorMessage!,
                        style: theme.bodyStyle(scale.type.aux, color: errColor),
                      ),
                    ],
                    SizedBox(height: scale.dp(28)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        EvTvButton.secondary(
                          key: const Key('ev_tv_users_password_cancel_btn'),
                          label: '取消',
                          onActivity: scope.reportActivity,
                          onPressed: _busy ? null : _closePasswordModal,
                        ),
                        SizedBox(width: scale.dp(16)),
                        EvTvButton.primary(
                          key: const Key('ev_tv_users_password_submit_btn'),
                          label: _busy ? '验证中…' : '验证并切换',
                          onActivity: scope.reportActivity,
                          onPressed: _busy
                              ? null
                              : () => unawaited(_performSwitch(p, password: _passwordCtrl.text)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRemoveConfirmOverlay(
    EvTheme theme,
    EvTvScale scale,
    EvTvScope scope,
    AccountProfile p,
  ) {
    final isCurrent = _snapshot.current?.id == p.id;
    return Positioned.fill(
      key: const Key('ev_tv_users_remove_confirm_modal'),
      child: ColoredBox(
        color: EvTvTokens.of(context).scrim,
        child: Center(
          child: FocusScope(
            autofocus: true,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: scale.dp(820)),
              child: EvTvGlass(
                solid: true,
                borderRadius: BorderRadius.circular(scale.dp(28)),
                padding: EdgeInsets.all(scale.dp(40)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isCurrent ? '退出并移出 ${p.displayName}？' : '移出 ${p.displayName}？',
                      style: theme.displayStyle(scale.type.title, color: theme.ink),
                    ),
                    SizedBox(height: scale.dp(16)),
                    Text(
                      '只删这台电视上保存的登录，服务器上的账号和观看记录不受影响。',
                      style: theme.bodyStyle(scale.type.body, color: theme.ink2, height: 1.5),
                    ),
                    SizedBox(height: scale.dp(32)),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        EvTvButton.secondary(
                          key: const Key('ev_tv_users_remove_confirm_cancel_btn'),
                          label: '取消',
                          autofocus: true,
                          onActivity: scope.reportActivity,
                          onPressed: _busy ? null : _closeRemoveConfirmModal,
                        ),
                        SizedBox(width: scale.dp(16)),
                        _EvTvDangerButton(
                          key: const Key('ev_tv_users_remove_confirm_ok_btn'),
                          label: isCurrent ? '退出并移出' : '移出',
                          onActivity: scope.reportActivity,
                          onPressed: _busy ? null : () => unawaited(_performRemove(p)),
                        ),
                      ],
                    ),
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

class _EvTvDangerButton extends StatelessWidget {
  const _EvTvDangerButton({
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
    final danger = evTvErrorColor(theme);

    return EvTvFocusable(
      kind: EvTvFocusKind.button,
      canRequestFocus: enabled,
      onSelect: onPressed,
      onActivity: onActivity,
      semanticLabel: label,
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : danger;
        final fg = focused ? tokens.focusFg : const Color(0xFFFFFFFF);
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          height: scale.dp(60),
          padding: EdgeInsets.symmetric(horizontal: scale.dp(24)),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: enabled ? bg : bg.withValues(alpha: bg.a * 0.45),
            borderRadius: BorderRadius.circular(999),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.bodyStyle(
              scale.type.body,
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

class _UsersAmbientPainter extends CustomPainter {
  const _UsersAmbientPainter({required this.isPaper, required this.bg});
  final bool isPaper;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final glowColor = isPaper
        ? const Color.fromRGBO(217, 119, 87, 0.08)
        : const Color.fromRGBO(217, 150, 96, 0.14);
    final center = Offset(size.width * 0.82, size.height * 0.10);
    final radius = size.width * 0.55;
    if (radius <= 0) return;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [glowColor, glowColor.withValues(alpha: 0)],
          stops: const [0.0, 0.72],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(_UsersAmbientPainter oldDelegate) =>
      oldDelegate.isPaper != isPaper || oldDelegate.bg != bg;
}
