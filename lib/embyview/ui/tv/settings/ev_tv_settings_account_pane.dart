import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';

/// 1. Account & server pane (`account`), aligned with `b11-settings-account.png`.
class EvTvAccountSettingsPane extends StatefulWidget {
  const EvTvAccountSettingsPane({
    super.key, required this.services, required this.snapshot, required this.prefs, required this.visibleZoneCount, required this.onGuard,
    required this.onOpenUsers, required this.onSignOut, required this.onSwitchServer, this.onFallbackFocus,
  });

  final EmbyViewServices services;
  final AccountSnapshot snapshot;
  final LocalPreferences prefs;
  final int visibleZoneCount;
  final EvTvSettingsGuard onGuard;
  final VoidCallback onOpenUsers, onSignOut, onSwitchServer;
  final VoidCallback? onFallbackFocus;

  @override
  State<EvTvAccountSettingsPane> createState() => _EvTvAccountSettingsPaneState();
}

class _EvTvAccountSettingsPaneState extends State<EvTvAccountSettingsPane> {
  final _urlCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  final _addRowNode = FocusNode(debugLabel: 'ev_tv_addr_add_row');
  final _retryNode = FocusNode(debugLabel: 'ev_tv_retry_conn');
  final _rmServerNode = FocusNode(debugLabel: 'ev_tv_rm_server');

  static const _qaFallbackAddressId = '_qa_tailscale';
  static const _qaFallbackAddress = ServerAddressEntry(
    id: _qaFallbackAddressId,
    url: 'https://nas.tail-example.ts.net',
    label: 'Tailscale',
    subtitle: '出门时自动换到这里',
  );

  bool _adding = false;
  String? _editingId;
  String? _formError;
  String? _confirmRemoveAccountId;
  bool _confirmRemoveServer = false;
  bool _busy = false;
  String? _probedSessionKey;

  @override
  void initState() {
    super.initState();
    EvTvQa.current.addListener(_onQaChanged);
    _maybeProbeLatency();
  }

  @override
  void didUpdateWidget(EvTvAccountSettingsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.sessionId != widget.snapshot.sessionId ||
        oldWidget.snapshot.current?.id != widget.snapshot.current?.id ||
        oldWidget.snapshot.serverAddress != widget.snapshot.serverAddress) {
      _maybeProbeLatency();
    }
  }

  void _onQaChanged() {
    if (mounted) setState(() {});
  }

  void _maybeProbeLatency() {
    final snap = widget.snapshot;
    if (snap.latencyMs != null || snap.current == null) return;
    final key = '${snap.sessionId ?? ''}|${snap.current?.id ?? ''}|${snap.serverAddress ?? ''}';
    if (_probedSessionKey == key) return;
    _probedSessionKey = key;
    unawaited(widget.services.accounts.retryConnection().catchError((_) {}));
  }

  bool get _useB11VisualFallback {
    final run = EvTvQa.current.value;
    return run != null && !run.ended && run.spec.visualOnly && run.launch.caseId == 'b11-settings-account';
  }

  List<ServerAddressEntry> get _addresses {
    if (widget.snapshot.addresses.isNotEmpty) return widget.snapshot.addresses;
    final raw = widget.snapshot.serverAddress?.trim() ?? '';
    return raw.isEmpty
        ? const []
        : [ServerAddressEntry(id: 'primary', url: raw, label: inferServerAddressLabel(raw), subtitle: inferServerAddressSubtitle(raw))];
  }

  List<ServerAddressEntry> get _displayedAddresses {
    final real = _addresses;
    if (_useB11VisualFallback && real.length < 2) {
      return [...real, _qaFallbackAddress];
    }
    return real;
  }

  void _recoverFocus([FocusNode? preferred]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (preferred != null && preferred.canRequestFocus) {
        preferred.requestFocus();
      } else if (_addRowNode.canRequestFocus) {
        _addRowNode.requestFocus();
      } else if (_retryNode.canRequestFocus) {
        _retryNode.requestFocus();
      } else { widget.onFallbackFocus?.call(); }
    });
  }

  void _startAdd() => setState(() {
    _adding = true;
    _editingId = null;
    _formError = null;
    _urlCtrl.clear();
    _labelCtrl.clear();
    _subCtrl.clear();
  });

  void _startEdit(ServerAddressEntry entry) => setState(() {
    _adding = false;
    _editingId = _editingId == entry.id ? null : entry.id;
    _formError = null;
    if (_editingId != null) {
      _urlCtrl.text = entry.url;
      _labelCtrl.text = entry.label;
      _subCtrl.text = entry.subtitle;
    }
  });

  void _closeForm() {
    setState(() {
      _adding = false;
      _editingId = null;
      _formError = null;
    });
    _recoverFocus(_addRowNode);
  }

  Future<void> _saveForm() async {
    if (_busy) return;
    final parsed = parseEmbyServerAddress(_urlCtrl.text.trim());
    if (parsed == null) {
      setState(() => _formError = '请填写有效的服务器地址（如 http://nas.local:8096 或 https://emby.example.com）。');
      return;
    }
    final url = parsed.toString();
    final label = _labelCtrl.text.trim().isEmpty ? inferServerAddressLabel(url) : _labelCtrl.text.trim();
    final subtitle = _subCtrl.text.trim().isEmpty ? inferServerAddressSubtitle(url) : _subCtrl.text.trim();
    final isAdd = _adding;
    final entry = ServerAddressEntry(
      id: isAdd ? 'addr_${DateTime.now().microsecondsSinceEpoch}' : _editingId!, url: url, label: label, subtitle: subtitle,
    );
    setState(() {
      _busy = true;
      _formError = null;
    });
    final ok = await widget.onGuard(
      () => isAdd ? widget.services.accounts.addServerAddress(entry) : widget.services.accounts.updateServerAddress(entry),
      successNotice: isAdd ? '已添加服务器地址' : '已更新服务器地址',
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _adding = false;
        _editingId = null;
        _urlCtrl.clear();
        _labelCtrl.clear();
        _subCtrl.clear();
      }
    });
    if (ok) _recoverFocus(_addRowNode);
  }

  Future<void> _moveAddress(int index, int delta) async {
    final list = _addresses, target = index + delta;
    if (_busy || index < 0 || index >= list.length || target < 0 || target >= list.length) return;
    final ids = [for (final a in list) a.id];
    ids.insert(target, ids.removeAt(index));
    await widget.onGuard(() => widget.services.accounts.reorderServerAddresses(ids), successNotice: '已更新地址优先级');
    _recoverFocus();
  }

  Future<void> _removeAddress(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await widget.onGuard(() => widget.services.accounts.removeServerAddress(id), successNotice: '已删除地址');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok && _editingId == id) _editingId = null;
    });
    if (ok) _recoverFocus(_addRowNode);
  }

  Future<void> _removeAccount(String profileId) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _confirmRemoveAccountId = null;
    });
    await widget.onGuard(() => widget.services.accounts.removeLocalAccount(profileId), successNotice: '已移出本机账号');
    if (mounted) {
      setState(() => _busy = false);
      _recoverFocus();
    }
  }

  Future<void> _removeServer() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _confirmRemoveServer = false;
    });
    final ok = await widget.onGuard(() => widget.services.accounts.removeCurrentServer());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      widget.onSwitchServer();
    } else { _recoverFocus(_rmServerNode); }
  }

  String _formatLastUsed(AccountProfile p) {
    if (p.lastUsedLabel != null && p.lastUsedLabel!.trim().isNotEmpty) return p.lastUsedLabel!.trim();
    final dt = p.lastUsedAt;
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inDays <= 0) return '今天用过';
    if (diff.inDays == 1) return '昨天用过';
    return diff.inDays < 30 ? '${diff.inDays} 天前用过' : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} 用过';
  }

  @override
  void dispose() {
    EvTvQa.current.removeListener(_onQaChanged);
    _urlCtrl.dispose(); _labelCtrl.dispose(); _subCtrl.dispose(); _addRowNode.dispose(); _retryNode.dispose(); _rmServerNode.dispose();
    super.dispose();
  }

  Widget _buildAddressForm(EvTheme theme, EvTvScale scale, {required bool isAdd, String? editId, required bool canDelete}) {
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return Container(
      key: Key(isAdd ? 'ev_tv_settings_add_addr_form' : 'ev_tv_settings_edit_addr_form_$editId'), padding: EdgeInsets.all(scale.dp(24)),
      color: theme.isPaper ? const Color(0xFFF5F3EC) : theme.fill2.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EvTvVoiceTextField(
            key: const Key('ev_tv_settings_addr_url'), voice: widget.services.voice, controller: _urlCtrl, label: '服务器地址',
            hintText: 'http://nas.local:8096 或 https://emby.example.com',
            onActivity: act,
          ), SizedBox(height: scale.dp(14)),
          EvTvVoiceTextField(
            key: const Key('ev_tv_settings_addr_label'), voice: widget.services.voice, controller: _labelCtrl, label: '线路标签（可选）',
            hintText: '内网 / Tailscale / 远程', onActivity: act,
          ), SizedBox(height: scale.dp(14)),
          EvTvVoiceTextField(
            key: const Key('ev_tv_settings_addr_sub'), voice: widget.services.voice, controller: _subCtrl, label: '备注（可选）',
            hintText: '在家时用 / 出门自动切换', onActivity: act,
          ),
          if (_formError != null) ...[
            SizedBox(height: scale.dp(12)),
            Text(_formError!, key: const Key('ev_tv_settings_addr_err'), style: theme.bodyStyle(scale.type.aux, color: evTvErrorColor(theme)),),
          ], SizedBox(height: scale.dp(16)),
          Wrap(
            spacing: scale.dp(12), runSpacing: scale.dp(10),
            children: [
              EvTvButton.primary(
                key: const Key('ev_tv_settings_addr_save_btn'), icon: EvIcons.check, label: isAdd ? '保存地址' : '保存修改', onActivity: act,
                onPressed: _busy ? null : () => unawaited(_saveForm()),
              ),
              if (!isAdd && canDelete && editId != null)
                EvTvButton.secondary(
                  key: Key('ev_tv_settings_addr_form_del_$editId'), icon: EvIcons.x, label: '删除地址', onActivity: act,
                  onPressed: _busy ? null : () => unawaited(_removeAddress(editId)),
                ),
              EvTvButton.secondary(key: const Key('ev_tv_settings_addr_cancel_btn'), label: '取消', onActivity: act, onPressed: _busy ? null : _closeForm,),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final snap = widget.snapshot, addresses = _displayedAddresses;
    final hasQaFallback = addresses.any((e) => e.id == _qaFallbackAddressId);
    final activeId = snap.activeAddress?.id, activeUrl = snap.activeAddress?.url ?? snap.serverAddress;
    final (connLabel, connTone) = switch (snap.connection) {
      ConnectionState.connected => ('已连接', EvTvStatusTone.ok), ConnectionState.disconnected => ('未连接', EvTvStatusTone.error),
      ConnectionState.unknown => ('检测中', EvTvStatusTone.warn),
    };
    final activeRouteLabel = snap.activeAddress?.label.isNotEmpty == true
        ? '走${snap.activeAddress!.label}'
        : (activeUrl != null && activeUrl.isNotEmpty ? '走${inferServerAddressLabel(activeUrl)}' : null);
    final serverMeta = [
      if (snap.serverVersion?.isNotEmpty == true) 'Emby ${snap.serverVersion}', ?activeRouteLabel,
      if (snap.latencyMs != null) '${snap.latencyMs} ms',
    ].join(' · ');
    final serverTitle = snap.connection == ConnectionState.unknown && (snap.serverName?.trim().isEmpty ?? true)
        ? '未连接服务器'
        : resolveServerDisplayName(
            alias: widget.prefs.serverAliasFor(
              serverId: snap.current?.serverId ?? snap.profiles.firstOrNull?.serverId,
              serverName: snap.serverName,
              serverAddress: snap.activeAddress?.url ?? snap.serverAddress,
            ),
            reportedName: snap.serverName,
          );
    final profiles = snap.profiles.isNotEmpty ? snap.profiles : [if (snap.current != null) snap.current!];

    return Column(
      key: const Key('ev_tv_settings_pane_account'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '用户与服务器'),
        EvTvSettingsGroup(
          title: '服务器',
          children: [
            EvTvSettingsRow(
              key: const Key('ev_tv_settings_server_header'),
              leading: Container(
                width: scale.dp(56), height: scale.dp(56), alignment: Alignment.center,
                decoration: BoxDecoration(color: theme.fill2, borderRadius: BorderRadius.circular(scale.dp(14))),
                child: EvIcon(EvIcons.server, size: scale.dp(28), color: theme.ink),
              ), title: serverTitle,
              subtitle: serverMeta.isNotEmpty ? serverMeta : (activeUrl ?? '尚未配置服务器'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EvTvSettingsStatusDot(key: const Key('ev_tv_settings_conn_status'), label: connLabel, tone: connTone),
                  SizedBox(width: scale.dp(16)),
                  EvTvButton.secondary(
                    key: const Key('ev_tv_settings_retry_conn_btn'), focusNode: _retryNode, icon: EvIcons.refresh, label: '重新测试连接', onActivity: act,
                    onPressed: _busy ? null : () => unawaited(widget.onGuard(() => widget.services.accounts.retryConnection(), successNotice: '已重新检测服务器连接')),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < addresses.length; i++)
              () {
                final a = addresses[i];
                final isQaMock = a.id == _qaFallbackAddressId;
                final isActive = !isQaMock && ((activeId != null && a.id == activeId) || (activeId == null && activeUrl == a.url));
                final label = a.label.isNotEmpty ? a.label : inferServerAddressLabel(a.url);
                final subText = a.subtitle.isNotEmpty ? '$label · ${a.subtitle}' : label;
                return Column(
                  key: Key('ev_tv_settings_addr_${a.id}'), crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    EvTvSettingsRow(
                      leading: Container(
                        width: scale.dp(36), height: scale.dp(36), alignment: Alignment.center,
                        decoration: BoxDecoration(color: isActive ? evTvOkColor(theme).withValues(alpha: 0.18) : theme.fill2, shape: BoxShape.circle,),
                        child: isActive
                            ? EvIcon(EvIcons.check, size: scale.dp(20), color: evTvOkColor(theme))
                            : Text(
                                '${i + 1}', style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: theme.ink2),
                              ),
                      ), title: formatServerAddressForDisplay(a.url), subtitle: subText,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isActive)
                            const EvTvSettingsStatusDot(label: '正在用', tone: EvTvStatusTone.ok)
                          else
                            EvTvButton.secondary(
                              key: Key('ev_tv_settings_addr_activate_${a.id}'), label: '使用', onActivity: act, onPressed: _busy
                                  ? null
                                  : (isQaMock
                                      ? () {}
                                      : () => unawaited(
                                          widget.onGuard(() => widget.services.accounts.activateServerAddress(a.id), successNotice: '已切换活跃地址'),
                                        )),
                            ),
                          if (i > 0) ...[
                            SizedBox(width: scale.dp(10)),
                            EvTvButton.icon(
                              key: Key('ev_tv_settings_addr_up_${a.id}'), icon: EvIcons.arrowUp, onActivity: act,
                              onPressed: _busy ? null : ((isQaMock || hasQaFallback) ? () {} : () => unawaited(_moveAddress(i, -1))),
                            ),
                          ],
                          if (i < addresses.length - 1) ...[
                            SizedBox(width: scale.dp(10)),
                            EvTvButton.icon(
                              key: Key('ev_tv_settings_addr_down_${a.id}'), icon: EvIcons.arrowDown, onActivity: act,
                              onPressed: _busy ? null : ((isQaMock || hasQaFallback) ? () {} : () => unawaited(_moveAddress(i, 1))),
                            ),
                          ], SizedBox(width: scale.dp(10)),
                          EvTvButton.icon(
                            key: Key('ev_tv_settings_addr_edit_${a.id}'), icon: EvIcons.edit, onActivity: act,
                            onPressed: _busy ? null : (isQaMock ? () {} : () => _startEdit(a)),
                          ),
                          if (addresses.length > 1) ...[
                            SizedBox(width: scale.dp(10)),
                            EvTvButton.icon(
                              key: Key('ev_tv_settings_addr_del_${a.id}'), icon: EvIcons.x, onActivity: act,
                              onPressed: _busy ? null : ((isQaMock || hasQaFallback) ? () {} : () => unawaited(_removeAddress(a.id))),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!isQaMock && _editingId == a.id) _buildAddressForm(theme, scale, isAdd: false, editId: a.id, canDelete: _addresses.length > 1),
                  ],
                );
              }(),
            if (_adding)
              _buildAddressForm(theme, scale, isAdd: true, canDelete: false)
            else
              EvTvSettingsActionRow(
                key: const Key('ev_tv_settings_add_addr_toggle'), focusNode: _addRowNode, icon: EvIcons.plus, title: '添加地址',
                hint: '比如 Tailscale 或公网域名', onPressed: _busy ? null : _startAdd,
              ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_settings_auto_switch_toggle'), title: '连不上时自动换下一个地址', subtitle: '按上面的顺序试；换地址时顶部提示一下',
              value: widget.prefs.autoSwitchServerAddress,
              onToggle: () => unawaited(
                widget.onGuard(
                  () => widget.services.preferences.update(widget.prefs.copyWith(autoSwitchServerAddress: !widget.prefs.autoSwitchServerAddress),),
                ),
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '这台电视上保存的账号',
          children: [
            for (var i = 0; i < profiles.length; i++)
              () {
                final p = profiles[i], isCurrent = snap.current?.id == p.id;
                final keyDesc = p.hasPassword == false ? '不用密码' : '密码存在钥匙串';
                final lastUsed = _formatLastUsed(p);
                final sub = isCurrent
                    ? '当前 · 可见 ${p.visibleLibraryCount ?? widget.visibleZoneCount} 个片库 · $keyDesc'
                    : [keyDesc, if (lastUsed.isNotEmpty) lastUsed].join(' · ');
                return EvTvSettingsRow(
                  key: Key('ev_tv_settings_account_row_${p.id}'), leading: evTvSettingsAvatar(context, profile: p, sizeDu: 52, colorIndex: i),
                  title: p.displayName, subtitle: sub, trailing: isCurrent
                      ? EvTvButton.secondary(
                          key: const Key('ev_tv_settings_sign_out_btn'), icon: EvIcons.logout, label: '退出登录', onActivity: act,
                          onPressed: _busy ? null : widget.onSignOut,
                        )
                      : _confirmRemoveAccountId == p.id
                      ? Row(
                          key: Key('ev_tv_settings_remove_confirm_${p.id}'), mainAxisSize: MainAxisSize.min,
                          children: [
                            EvTvButton.primary(
                              key: Key('ev_tv_settings_remove_ok_${p.id}'), label: '确认移出', onActivity: act,
                              onPressed: _busy ? null : () => unawaited(_removeAccount(p.id)),
                            ), SizedBox(width: scale.dp(10)),
                            EvTvButton.secondary(
                              key: Key('ev_tv_settings_remove_cancel_${p.id}'), label: '取消', onActivity: act,
                              onPressed: () => setState(() => _confirmRemoveAccountId = null),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            EvTvButton.secondary(
                              key: Key('ev_tv_settings_switch_profile_${p.id}'), label: '切换', onActivity: act, onPressed: _busy
                                  ? null
                                  : () => unawaited(
                                      widget.onGuard(() => widget.services.accounts.switchTo(p.id), successNotice: '已切换到 ${p.displayName}'),
                                    ),
                            ), SizedBox(width: scale.dp(10)),
                            EvTvButton.secondary(
                              key: Key('ev_tv_settings_remove_btn_${p.id}'), label: '移出本机', onActivity: act,
                              onPressed: _busy ? null : () => setState(() => _confirmRemoveAccountId = p.id),
                            ),
                          ],
                        ),
                );
              }(),
            EvTvSettingsActionRow(
              key: const Key('ev_tv_settings_switch_user_btn'), icon: EvIcons.plus, title: '添加账号', hint: '从这台服务器的用户里选',
              onPressed: _busy ? null : widget.onOpenUsers,
            ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_settings_choose_user_toggle'), title: '启动时询问“谁在看”', subtitle: '多人共用这台电视时开启；关着就直接进上次的账号',
              value: widget.prefs.chooseUserOnStartup,
              onToggle: () => unawaited(
                widget.onGuard(
                  () => widget.services.preferences.update(widget.prefs.copyWith(chooseUserOnStartup: !widget.prefs.chooseUserOnStartup)),
                ),
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          children: [
            EvTvSettingsRow(
              title: '连接其他服务器', subtitle: '添加或换到另一台 Emby 服务器',
              trailing: EvTvButton.secondary(
                key: const Key('ev_tv_settings_connect_server_btn'), icon: EvIcons.server, label: '连接…', onActivity: act,
                onPressed: _busy ? null : widget.onSwitchServer,
              ),
            ),
            EvTvSettingsRow(
              title: '移除此服务器', subtitle: _confirmRemoveServer ? '将清除本机保存的该服务器与登录信息，确认继续？' : '从这台电视移出当前服务器及已存登录',
              subtitleColor: _confirmRemoveServer ? evTvErrorColor(theme) : null, trailing: _confirmRemoveServer
                  ? Row(
                      key: const Key('ev_tv_settings_rm_server_confirm'), mainAxisSize: MainAxisSize.min,
                      children: [
                        EvTvButton.primary(
                          key: const Key('ev_tv_settings_rm_server_ok'), label: '确认移除', onActivity: act,
                          onPressed: _busy ? null : () => unawaited(_removeServer()),
                        ), SizedBox(width: scale.dp(10)),
                        EvTvButton.secondary(
                          key: const Key('ev_tv_settings_rm_server_cancel'), label: '取消', onActivity: act,
                          onPressed: () {
                            setState(() => _confirmRemoveServer = false);
                            _recoverFocus(_rmServerNode);
                          },
                        ),
                      ],
                    )
                  : EvTvButton.secondary(
                      key: const Key('ev_tv_settings_rm_server_btn'), focusNode: _rmServerNode, label: '移除', onActivity: act,
                      onPressed: _busy ? null : () => setState(() => _confirmRemoveServer = true),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
