import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';

/// Top-right TV avatar popover: 切换用户, 外观 (影院/纸面/自动), 设置, 退出登录.
class EvTvAvatarMenu extends StatefulWidget {
  const EvTvAvatarMenu({
    super.key, required this.accounts, required this.preferences,
    this.onSwitchUser, this.onOpenSettings, this.onSignOut, this.onDismiss, this.onActivity,
  });

  final EmbyViewAccounts accounts;
  final EmbyViewPreferences preferences;
  final VoidCallback? onSwitchUser, onOpenSettings, onSignOut, onDismiss, onActivity;

  @override
  State<EvTvAvatarMenu> createState() => _EvTvAvatarMenuState();
}

class _EvTvAvatarMenuState extends State<EvTvAvatarMenu> {
  static const _themes = [(ThemeMode.cinema, '影院'), (ThemeMode.paper, '纸面'), (ThemeMode.automatic, '自动')];
  late ThemeMode _themeMode = widget.preferences.current.theme;
  StreamSubscription<LocalPreferences>? _prefsSub;

  @override
  void initState() {
    super.initState();
    _prefsSub = widget.preferences.changes.listen((n) { if (mounted && n.theme != _themeMode) setState(() => _themeMode = n.theme); });
  }

  @override void dispose() { unawaited(_prefsSub?.cancel()); super.dispose(); }

  void _setTheme(ThemeMode m) {
    if (_themeMode != m) setState(() => _themeMode = m);
    unawaited(widget.preferences.update(widget.preferences.current.copyWith(theme: m)));
  }

  void _stepTheme(int d) => _setTheme(_themes[(_themes.indexWhere((t) => t.$1 == _themeMode) + d + 3) % 3].$1);

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return StreamBuilder<AccountSnapshot>(
      stream: widget.accounts.changes, initialData: widget.accounts.snapshot,
      builder: (_, snap) {
        final acct = snap.data ?? widget.accounts.snapshot;
        final user = acct.current?.displayName.trim().isNotEmpty == true ? acct.current!.displayName.trim() : '当前用户';
        final server = acct.serverName?.trim().isNotEmpty == true ? acct.serverName!.trim() : 'Emby 服务器';
        final addr = formatServerAddressForDisplay(acct.activeAddress?.url ?? acct.serverAddress ?? '');
        Widget sep() => Container(height: 1, margin: EdgeInsets.symmetric(horizontal: scale.dp(12), vertical: scale.dp(7)), color: theme.line);

        final items = <(Key, EvIconData, String, VoidCallback)>[
          (const Key('ev_tv_menu_switch_user'), EvIcons.users, '切换用户', () => widget.onSwitchUser?.call()),
          (const Key('ev_tv_menu_appearance'), EvIcons.palette, '外观', () => _stepTheme(1)),
          (const Key('ev_tv_menu_settings'), EvIcons.gear, '设置', () => widget.onOpenSettings?.call()),
          (const Key('ev_tv_menu_sign_out'), EvIcons.logout, '退出登录', () {
            widget.onSignOut != null ? widget.onSignOut!() : (() { widget.onDismiss?.call(); unawaited(widget.accounts.signOut()); })();
          }),
        ];

        return EvTvPopupMenu(
          surfaceKey: const Key('ev_tv_avatar_menu'), itemCount: items.length, onDismiss: widget.onDismiss,
          minWidthDu: 420, maxWidthDu: 420, radiusDu: 22, paddingDu: 14, scrollable: false,
          onHorizontal: (idx, d) { if (idx == 1) _stepTheme(d); },
          header: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: EdgeInsets.fromLTRB(scale.dp(16), scale.dp(10), scale.dp(16), scale.dp(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(user, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.displayStyle(scale.displayFont(26), color: theme.ink)),
              SizedBox(height: scale.dp(4)),
              Text(addr.isNotEmpty ? '$server · $addr' : server, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3)),
            ])),
            sep(),
          ]),
          itemBuilder: (_, idx, node, onKey) {
            final (key, icon, label, onSelect) = items[idx];
            final row = EvTvMenuRow(
              key: key, focusNode: node, onSelect: onSelect, onKeyEvent: onKey, onActivity: widget.onActivity, semanticLabel: label,
              builder: (_, focused, fg) => Row(children: [
                EvIcon(icon, size: scale.dp(24), color: fg), SizedBox(width: scale.dp(14)),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: focused ? FontWeight.w600 : FontWeight.w500, color: fg))),
                if (idx == 1) Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final (m, lbl) in _themes) GestureDetector(
                    key: Key('ev_tv_theme_${m.name}'), behavior: HitTestBehavior.opaque,
                    onTap: () { widget.onActivity?.call(); _setTheme(m); },
                    child: Container(
                      margin: EdgeInsets.only(left: scale.dp(4)), padding: EdgeInsets.symmetric(horizontal: scale.dp(10), vertical: scale.dp(6)),
                      decoration: BoxDecoration(color: _themeMode == m ? (focused ? theme.brand : theme.fill2) : const Color(0x00000000), borderRadius: BorderRadius.circular(scale.dp(10))),
                      child: Text(lbl, style: theme.bodyStyle(scale.auxFont(19), height: 1.0, fontWeight: _themeMode == m ? FontWeight.w700 : FontWeight.w500,
                        color: _themeMode == m && focused ? const Color(0xFFFFFFFF) : fg.withValues(alpha: _themeMode == m ? 1.0 : 0.65))),
                    ),
                  ),
                ]),
              ]),
            );
            if (idx == 3) return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [sep(), row]);
            return idx > 0 ? Padding(padding: EdgeInsets.only(top: scale.dp(6)), child: row) : row;
          },
        );
      },
    );
  }
}
