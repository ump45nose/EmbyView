import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_button.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_voice_field.dart';

/// Top-right TV avatar popover aligned with tv4:
/// server status header, saved profile quick-switcher (with password fallback),
/// 切换用户…, 生词本, 外观 (影院/纸面/昼夜自动), 分区, 设置, 退出登录.
class EvTvAvatarMenu extends StatefulWidget {
  const EvTvAvatarMenu({
    super.key,
    required this.accounts,
    required this.preferences,
    this.learning,
    this.voice,
    this.onSwitchUser,
    this.onOpenVocab,
    this.onOpenZones,
    this.onOpenSettings,
    this.onSignOut,
    this.onProfileSwitched,
    this.onProfileNeedsPassword,
    this.onDismiss,
    this.onActivity,
  });

  final EmbyViewAccounts accounts;
  final EmbyViewPreferences preferences;
  final EmbyViewLearning? learning;
  final VoiceInput? voice;
  final VoidCallback? onSwitchUser, onOpenVocab, onOpenZones, onOpenSettings, onSignOut, onDismiss, onActivity;
  final ValueChanged<AccountProfile>? onProfileSwitched;
  final void Function(AccountProfile profile, EmbyViewFailure failure)? onProfileNeedsPassword;

  @override
  State<EvTvAvatarMenu> createState() => _EvTvAvatarMenuState();
}

class _EvTvAvatarMenuState extends State<EvTvAvatarMenu> {
  static const _themes = [
    (ThemeMode.cinema, '影院'),
    (ThemeMode.paper, '纸面'),
    (ThemeMode.automatic, '昼夜自动'),
  ];

  late ThemeMode _themeMode = widget.preferences.current.theme;
  late int _vocabCount = widget.learning?.vocab.length ?? 0;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<List<VocabEntry>>? _vocabSub;

  bool _switching = false;
  String? _switchError;
  AccountProfile? _passwordProfile;
  final TextEditingController _passwordCtrl = TextEditingController();
  final FocusNode _passwordFocus = FocusNode(debugLabel: 'ev_tv_menu_password_field');

  @override
  void initState() {
    super.initState();
    _prefsSub = widget.preferences.changes.listen((n) {
      if (mounted && n.theme != _themeMode) setState(() => _themeMode = n.theme);
    });
    _bindLearning(widget.learning);
  }

  @override
  void didUpdateWidget(EvTvAvatarMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.learning, widget.learning)) {
      _bindLearning(widget.learning);
    }
  }

  void _bindLearning(EmbyViewLearning? learning) {
    unawaited(_vocabSub?.cancel());
    _vocabSub = null;
    _vocabCount = learning?.vocab.length ?? 0;
    if (learning != null) {
      _vocabSub = learning.vocabChanges.listen((entries) {
        if (mounted && entries.length != _vocabCount) {
          setState(() => _vocabCount = entries.length);
        }
      });
    }
  }

  @override
  void dispose() {
    unawaited(_prefsSub?.cancel());
    unawaited(_vocabSub?.cancel());
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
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

  static String _connectionLabel(ConnectionState state) => switch (state) {
    ConnectionState.connected => '已连接',
    ConnectionState.disconnected => '已断开',
    ConnectionState.unknown => '未连接',
  };

  void _setTheme(ThemeMode m) {
    if (_themeMode != m) setState(() => _themeMode = m);
    unawaited(widget.preferences.update(widget.preferences.current.copyWith(theme: m)));
  }

  void _stepTheme(int d) {
    final cur = _themes.indexWhere((t) => t.$1 == _themeMode);
    final next = _themes[((cur < 0 ? 0 : cur) + d + _themes.length) % _themes.length].$1;
    _setTheme(next);
  }

  String get _themeLabel =>
      _themes.where((t) => t.$1 == _themeMode).firstOrNull?.$2 ?? '影院';

  Future<void> _switchProfile(AccountProfile profile, {String? password}) async {
    if (_switching) return;
    setState(() {
      _switching = true;
      _switchError = null;
    });
    try {
      await widget.accounts.switchTo(profile.id, password: password);
      if (!mounted) return;
      setState(() {
        _switching = false;
        _passwordProfile = null;
        _switchError = null;
      });
      _passwordCtrl.clear();
      if (widget.onProfileSwitched != null) {
        widget.onProfileSwitched!(profile);
      } else {
        widget.onDismiss?.call();
      }
    } catch (e) {
      if (!mounted) return;
      final failure = e is EmbyViewFailure ? e : null;
      final askPw = password != null || (failure != null && _needsPassword(failure));
      if (askPw && _passwordProfile == null && widget.onProfileNeedsPassword != null && failure != null) {
        setState(() => _switching = false);
        widget.onProfileNeedsPassword!(profile, failure);
        return;
      }
      setState(() {
        _switching = false;
        _switchError = failure?.reason ?? '切换用户失败，请重试。';
        if (askPw) _passwordProfile = profile;
      });
      if (askPw) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _passwordFocus.canRequestFocus) _passwordFocus.requestFocus();
        });
      }
    }
  }

  void _cancelPasswordPrompt() {
    _passwordCtrl.clear();
    setState(() {
      _passwordProfile = null;
      _switchError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    if (_passwordProfile != null) {
      return _buildPasswordPrompt(theme, scale, _passwordProfile!);
    }

    return StreamBuilder<AccountSnapshot>(
      stream: widget.accounts.changes,
      initialData: widget.accounts.snapshot,
      builder: (_, snap) {
        final acct = snap.data ?? widget.accounts.snapshot;
        final server = acct.serverName?.trim().isNotEmpty == true
            ? acct.serverName!.trim()
            : 'Emby 服务器';
        final addr = formatServerAddressForDisplay(
          acct.activeAddress?.url ?? acct.serverAddress ?? '',
        );
        final connLabel = _connectionLabel(acct.connection);
        final serverSub = addr.isNotEmpty ? '$addr · $connLabel' : connLabel;
        final profiles = acct.profiles;
        final currentId = acct.current?.id;

        Widget sep() => Container(
          height: 1,
          margin: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(8)),
          color: theme.line,
        );

        final actionItems = <(Key, EvIconData, String, String?, VoidCallback)>[
          (
            const Key('ev_tv_menu_switch_user'),
            EvIcons.users,
            '切换用户…',
            null,
            () => widget.onSwitchUser?.call(),
          ),
          (
            const Key('ev_tv_menu_vocab'),
            EvIcons.book,
            '生词本',
            _vocabCount > 0 ? '$_vocabCount 词' : null,
            () => widget.onOpenVocab?.call(),
          ),
          (
            const Key('ev_tv_menu_appearance'),
            EvIcons.palette,
            '外观',
            _themeLabel,
            () => _stepTheme(1),
          ),
          (
            const Key('ev_tv_menu_zones'),
            EvIcons.zones,
            '分区',
            null,
            () => widget.onOpenZones?.call(),
          ),
          (
            const Key('ev_tv_menu_settings'),
            EvIcons.gear,
            '设置',
            null,
            () => widget.onOpenSettings?.call(),
          ),
          (
            const Key('ev_tv_menu_sign_out'),
            EvIcons.logout,
            '退出登录',
            null,
            () {
              if (widget.onSignOut != null) {
                widget.onSignOut!();
              } else {
                widget.onDismiss?.call();
                unawaited(widget.accounts.signOut());
              }
            },
          ),
        ];

        final profileCount = profiles.length;
        final appearanceIndex = profileCount + 2;
        final signOutIndex = profileCount + actionItems.length - 1;
        final totalCount = profileCount + actionItems.length;

        return EvTvPopupMenu(
          surfaceKey: const Key('ev_tv_avatar_menu'),
          itemCount: totalCount,
          onDismiss: widget.onDismiss,
          minWidthDu: 500,
          maxWidthDu: 540,
          maxHeightDu: 860,
          radiusDu: 24,
          paddingDu: 14,
          scrollable: true,
          onHorizontal: (idx, d) {
            if (idx == appearanceIndex) _stepTheme(d);
          },
          header: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                key: const Key('ev_tv_menu_server_header'),
                padding: EdgeInsets.fromLTRB(
                  scale.dp(14),
                  scale.dp(10),
                  scale.dp(14),
                  scale.dp(10),
                ),
                child: Row(
                  children: [
                    EvIcon(EvIcons.server, size: scale.dp(26), color: theme.ink2),
                    SizedBox(width: scale.dp(14)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            server,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyStyle(
                              scale.type.body,
                              fontWeight: FontWeight.w600,
                              color: theme.ink,
                              height: 1.15,
                            ),
                          ),
                          SizedBox(height: scale.dp(4)),
                          Text(
                            serverSub,
                            key: const Key('ev_tv_menu_server_sub'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodyStyle(
                              scale.type.aux,
                              color: theme.ink3,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_switchError != null)
                Padding(
                  key: const Key('ev_tv_menu_switch_error'),
                  padding: EdgeInsets.fromLTRB(scale.dp(14), 0, scale.dp(14), scale.dp(8)),
                  child: Text(
                    _switchError!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: evTvErrorColor(theme)),
                  ),
                ),
              sep(),
            ],
          ),
          itemBuilder: (_, idx, node, onKey) {
            if (idx < profileCount) {
              final profile = profiles[idx];
              final isCurrent = profile.id == currentId;
              final row = EvTvMenuRow(
                key: Key('ev_tv_menu_profile_${profile.id}'),
                focusNode: node,
                onSelect: () {
                  if (isCurrent) {
                    widget.onDismiss?.call();
                  } else {
                    unawaited(_switchProfile(profile));
                  }
                },
                onKeyEvent: onKey,
                onActivity: widget.onActivity,
                semanticLabel: isCurrent ? '${profile.displayName}（当前）' : profile.displayName,
                builder: (_, focused, fg) => Row(
                  children: [
                    EvTvUserAvatar(
                      designDiameter: 38,
                      avatar: profile.avatar,
                      profileId: profile.id,
                      fallbackTitle: profile.displayName,
                      backgroundColor: kEvTvAvatarPalette[idx % kEvTvAvatarPalette.length],
                    ),
                    SizedBox(width: scale.dp(14)),
                    Expanded(
                      child: Text(
                        profile.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(
                          scale.type.body,
                          fontWeight: (focused || isCurrent) ? FontWeight.w600 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                    if (isCurrent)
                      EvIcon(
                        EvIcons.check,
                        key: Key('ev_tv_menu_profile_check_${profile.id}'),
                        size: scale.dp(22),
                        color: fg,
                      ),
                  ],
                ),
              );
              return idx > 0 ? Padding(padding: EdgeInsets.only(top: scale.dp(4)), child: row) : row;
            }

            final actionIdx = idx - profileCount;
            final (key, icon, label, trailing, onSelect) = actionItems[actionIdx];
            final row = EvTvMenuRow(
              key: key,
              focusNode: node,
              onSelect: onSelect,
              onKeyEvent: onKey,
              onActivity: widget.onActivity,
              semanticLabel: trailing != null ? '$label $trailing' : label,
              builder: (_, focused, fg) => Row(
                children: [
                  EvIcon(icon, size: scale.dp(26), color: fg),
                  SizedBox(width: scale.dp(14)),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(
                        scale.type.body,
                        fontWeight: focused ? FontWeight.w600 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (trailing != null)
                    Text(
                      trailing,
                      key: idx == appearanceIndex
                          ? const Key('ev_tv_menu_appearance_value')
                          : (actionIdx == 1 ? const Key('ev_tv_menu_vocab_count') : null),
                      maxLines: 1,
                      softWrap: false,
                      style: theme.bodyStyle(
                        scale.type.aux,
                        color: focused ? fg.withValues(alpha: 0.85) : theme.ink3,
                      ),
                    ),
                ],
              ),
            );

            if ((actionIdx == 0 && profileCount > 0) || idx == signOutIndex) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [sep(), row],
              );
            }
            return idx > 0 ? Padding(padding: EdgeInsets.only(top: scale.dp(4)), child: row) : row;
          },
        );
      },
    );
  }

  Widget _buildPasswordPrompt(EvTheme theme, EvTvScale scale, AccountProfile profile) {
    return Focus(
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (EvTvGamepadMapper.resolveEvent(event) == EvTvAction.back) {
          _cancelPasswordPrompt();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ConstrainedBox(
        key: const Key('ev_tv_menu_password_modal'),
        constraints: BoxConstraints(
          minWidth: scale.dp(540),
          maxWidth: scale.dp(620),
        ),
        child: EvTvGlass(
          solid: true,
          borderRadius: BorderRadius.circular(scale.dp(24)),
          padding: EdgeInsets.all(scale.dp(28)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '为 ${profile.displayName} 输入密码',
                style: theme.displayStyle(scale.type.title, color: theme.ink),
              ),
              if (_switchError != null) ...[
                SizedBox(height: scale.dp(10)),
                Text(
                  _switchError!,
                  key: const Key('ev_tv_menu_password_error'),
                  style: theme.bodyStyle(scale.type.aux, color: evTvErrorColor(theme)),
                ),
              ],
              SizedBox(height: scale.dp(18)),
              EvTvVoiceTextField(
                key: const Key('ev_tv_menu_password_field'),
                voice: widget.voice,
                controller: _passwordCtrl,
                focusNode: _passwordFocus,
                autofocus: true,
                obscureText: true,
                label: '密码',
                hintText: '按 OK 语音输入，按 ► 切屏幕键盘',
                onActivity: widget.onActivity,
                onSubmitted: (v) => unawaited(_switchProfile(profile, password: v)),
              ),
              SizedBox(height: scale.dp(22)),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  EvTvButton.secondary(
                    key: const Key('ev_tv_menu_password_cancel_btn'),
                    label: '取消',
                    onActivity: widget.onActivity,
                    onPressed: _switching ? null : _cancelPasswordPrompt,
                  ),
                  SizedBox(width: scale.dp(14)),
                  EvTvButton.primary(
                    key: const Key('ev_tv_menu_password_submit_btn'),
                    label: _switching ? '验证中…' : '验证并切换',
                    onActivity: widget.onActivity,
                    onPressed: _switching
                        ? null
                        : () => unawaited(_switchProfile(profile, password: _passwordCtrl.text)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
