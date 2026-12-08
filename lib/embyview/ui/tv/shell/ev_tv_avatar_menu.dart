import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/shell/shell_logic.dart';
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
    required this.logic,
    required this.preferences,
    this.voice,
    this.onSwitchUser,
    this.onOpenVocab,
    this.onOpenZones,
    this.onOpenSettings,
    this.onSignOut,
    this.onProfileSwitched,
    this.onDismiss,
    this.onActivity,
  });

  final ShellLogic logic;
  final EmbyViewPreferences preferences;
  final VoiceInput? voice;
  final VoidCallback? onSwitchUser, onOpenVocab, onOpenZones, onOpenSettings, onSignOut, onDismiss, onActivity;
  final ValueChanged<AccountProfile>? onProfileSwitched;

  @override
  State<EvTvAvatarMenu> createState() => _EvTvAvatarMenuState();
}

class _EvTvAvatarMenuState extends State<EvTvAvatarMenu> {
  static const _themes = [
    (ThemeMode.cinema, '影院'),
    (ThemeMode.paper, '纸面'),
    (ThemeMode.automatic, '昼夜自动'),
  ];

  final TextEditingController _passwordCtrl = TextEditingController();
  final FocusNode _passwordFocus = FocusNode(debugLabel: 'ev_tv_menu_password_field');

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  static String _connectionLabel(ConnectionState state) => switch (state) {
    ConnectionState.connected => '已连接',
    ConnectionState.disconnected => '已断开',
    ConnectionState.unknown => '未连接',
  };

  ThemeMode get _themeMode => widget.logic.state.preferences.theme;

  void _setTheme(ThemeMode m) {
    unawaited(widget.preferences.update(widget.logic.state.preferences.copyWith(theme: m)));
  }

  void _stepTheme(int d) {
    final cur = _themes.indexWhere((t) => t.$1 == _themeMode);
    final next = _themes[((cur < 0 ? 0 : cur) + d + _themes.length) % _themes.length].$1;
    _setTheme(next);
  }

  String _themeLabelFor(ThemeMode mode) =>
      _themes.where((t) => t.$1 == mode).firstOrNull?.$2 ?? '影院';

  Future<void> _selectProfile(AccountProfile profile) async {
    await widget.logic.selectProfile(profile);
    if (!mounted) return;
    final state = widget.logic.state;
    if (state.passwordProfile != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _passwordFocus.canRequestFocus) _passwordFocus.requestFocus();
      });
      return;
    }
    if (state.errorMessage == null) {
      _passwordCtrl.clear();
      if (widget.onProfileSwitched != null) {
        widget.onProfileSwitched!(profile);
      } else {
        widget.onDismiss?.call();
      }
    }
  }

  Future<void> _submitPassword(String password) async {
    final profile = widget.logic.state.passwordProfile;
    if (profile == null) return;
    await widget.logic.submitPassword(password);
    if (!mounted) return;
    final state = widget.logic.state;
    if (state.passwordProfile == null && state.errorMessage == null) {
      _passwordCtrl.clear();
      if (widget.onProfileSwitched != null) {
        widget.onProfileSwitched!(profile);
      } else {
        widget.onDismiss?.call();
      }
    }
  }

  void _cancelPasswordPrompt() {
    _passwordCtrl.clear();
    widget.logic.cancelPassword();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final scale = EvTvScale.of(context);
    return ListenableBuilder(
      listenable: widget.logic,
      builder: (_, _) {
        final state = widget.logic.state;
        if (state.passwordProfile != null) {
          return _buildPasswordPrompt(theme, scale, state.passwordProfile!, state);
        }

        final acct = state.account;
        final server = acct.serverName?.trim().isNotEmpty == true
            ? acct.serverName!.trim()
            : 'Emby 服务器';
        final addr = state.serverAddress;
        final connLabel = _connectionLabel(acct.connection);
        final serverSub = addr.isNotEmpty ? '$addr · $connLabel' : connLabel;
        final profiles = state.profiles;
        final currentId = acct.current?.id;
        final vocabCount = state.vocabCount;
        final themeLabel = _themeLabelFor(state.preferences.theme);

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
            vocabCount > 0 ? '$vocabCount 词' : null,
            () => widget.onOpenVocab?.call(),
          ),
          (
            const Key('ev_tv_menu_appearance'),
            EvIcons.palette,
            '外观',
            themeLabel,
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
                unawaited(widget.logic.signOut());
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
                    EvIcon(EvIcons.server, size: scale.type.icon(scale.type.body), color: theme.ink2),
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
              if (state.errorMessage != null)
                Padding(
                  key: const Key('ev_tv_menu_switch_error'),
                  padding: EdgeInsets.fromLTRB(scale.dp(14), 0, scale.dp(14), scale.dp(8)),
                  child: Text(
                    state.errorMessage!,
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
                    unawaited(_selectProfile(profile));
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
                        size: scale.type.marker(scale.type.body),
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
                  EvIcon(icon, size: scale.type.icon(scale.type.body), color: fg),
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

  Widget _buildPasswordPrompt(EvTheme theme, EvTvScale scale, AccountProfile profile, ShellState state) {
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
              if (state.errorMessage != null) ...[
                SizedBox(height: scale.dp(10)),
                Text(
                  state.errorMessage!,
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
                onSubmitted: (v) => unawaited(_submitPassword(v)),
              ),
              SizedBox(height: scale.dp(22)),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  EvTvButton.secondary(
                    key: const Key('ev_tv_menu_password_cancel_btn'),
                    label: '取消',
                    onActivity: widget.onActivity,
                    onPressed: state.busy ? null : _cancelPasswordPrompt,
                  ),
                  SizedBox(width: scale.dp(14)),
                  EvTvButton.primary(
                    key: const Key('ev_tv_menu_password_submit_btn'),
                    label: state.busy ? '验证中…' : '验证并切换',
                    onActivity: widget.onActivity,
                    onPressed: state.busy
                        ? null
                        : () => unawaited(_submitPassword(_passwordCtrl.text)),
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
