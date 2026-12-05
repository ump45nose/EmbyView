import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

typedef EvTvSettingsGuard = Future<bool> Function(Future<void> Function() action, {String? successNotice});

const String _kEnvVersion = String.fromEnvironment('EMBYVIEW_VERSION');
const String _kEnvCommit = String.fromEnvironment('EMBYVIEW_COMMIT');

Widget _sectionHeader(EvTheme theme, EvTvScale scale, String title, String desc) => Column(
  crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
  children: [
    Text(title, style: theme.displayStyle(scale.displayFont(36), color: theme.ink)),
    SizedBox(height: scale.dp(10)),
    Text(desc, style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink3, height: 1.5)),
    SizedBox(height: scale.dp(28)),
  ],
);

Widget _toggleRow(BuildContext context, {required Key key, required String title, String? subtitle, required bool value, required VoidCallback onToggle}) {
  final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
  return EvTvFocusable(
    key: key, kind: EvTvFocusKind.button, enableScale: false, onActivity: act, onSelect: onToggle, semanticLabel: '$title ${value ? '已开启' : '已关闭'}',
    builder: (_, focused) {
      final fg = focused ? EvTvFocusStyle.invertedFg(theme) : theme.ink, sub = focused ? fg.withValues(alpha: 0.72) : theme.ink3;
      return AnimatedContainer(
        duration: EvDurations.fast, curve: EvCurves.out, margin: EdgeInsets.only(bottom: scale.dp(14)),
        padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(18)),
        decoration: BoxDecoration(color: focused ? EvTvFocusStyle.invertedBg(theme) : theme.fill, borderRadius: BorderRadius.circular(scale.dp(18)), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w600, color: fg)),
            if (subtitle != null && subtitle.isNotEmpty) ...[SizedBox(height: scale.dp(4)), Text(subtitle, style: theme.bodyStyle(scale.auxFont(19), color: sub))],
          ])),
          SizedBox(width: scale.dp(18)),
          Container(
            width: scale.dp(60), height: scale.dp(34), padding: EdgeInsets.all(scale.dp(4)),
            decoration: BoxDecoration(color: value ? theme.brand : (focused ? fg.withValues(alpha: 0.24) : theme.fill2), borderRadius: BorderRadius.circular(999)),
            child: AnimatedAlign(duration: EvDurations.fast, alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(width: scale.dp(26), height: scale.dp(26), decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle))),
          ),
        ]),
      );
    },
  );
}

Widget _choiceGroup<T>(BuildContext context, {required String title, String? subtitle, required T current, required List<(T, String, String)> options, required ValueChanged<T> onSelected}) {
  final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
  return Container(
    margin: EdgeInsets.only(bottom: scale.dp(18)), padding: EdgeInsets.all(scale.dp(22)),
    decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(18))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w600, color: theme.ink)),
      if (subtitle != null && subtitle.isNotEmpty) ...[SizedBox(height: scale.dp(4)), Text(subtitle, style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3))],
      SizedBox(height: scale.dp(16)),
      Wrap(spacing: scale.dp(14), runSpacing: scale.dp(12), children: [
        for (final (val, label, keyStr) in options)
          EvTvFocusable(
            key: Key(keyStr), kind: EvTvFocusKind.button, onActivity: act, onSelect: () => onSelected(val), semanticLabel: '$title $label',
            builder: (_, focused) {
              final inv = focused || val == current;
              return AnimatedContainer(
                duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(50), padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
                decoration: BoxDecoration(color: inv ? EvTvFocusStyle.invertedBg(theme) : theme.fill2, borderRadius: BorderRadius.circular(999), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                child: Row(
                  mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center,
                  children: [Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.auxFont(21), fontWeight: inv ? FontWeight.w700 : FontWeight.w500, color: inv ? EvTvFocusStyle.invertedFg(theme) : theme.ink2, height: 1.0))],
                ),
              );
            },
          ),
      ]),
    ]),
  );
}

/// 1. Account & server pane (`account`).
class EvTvAccountSettingsPane extends StatefulWidget {
  const EvTvAccountSettingsPane({super.key, required this.services, required this.snapshot, required this.prefs, required this.onGuard, required this.onOpenUsers, required this.onSignOut});

  final EmbyViewServices services;
  final AccountSnapshot snapshot;
  final LocalPreferences prefs;
  final EvTvSettingsGuard onGuard;
  final VoidCallback onOpenUsers, onSignOut;

  @override
  State<EvTvAccountSettingsPane> createState() => _EvTvAccountSettingsPaneState();
}

class _EvTvAccountSettingsPaneState extends State<EvTvAccountSettingsPane> {
  final _urlCtrl = TextEditingController(), _labelCtrl = TextEditingController();
  bool _adding = false;
  String? _formError;

  List<ServerAddressEntry> get _addresses {
    if (widget.snapshot.addresses.isNotEmpty) return widget.snapshot.addresses;
    final raw = widget.snapshot.serverAddress?.trim() ?? '';
    return raw.isEmpty ? const [] : [ServerAddressEntry(id: 'primary', url: raw, label: inferServerAddressLabel(raw), subtitle: inferServerAddressSubtitle(raw))];
  }

  Future<void> _addAddress() async {
    final parsed = parseEmbyServerAddress(_urlCtrl.text.trim());
    if (parsed == null) { setState(() => _formError = '请填写有效的服务器地址（如 http://nas.local:8096）。'); return; }
    final url = parsed.toString(), label = _labelCtrl.text.trim().isEmpty ? inferServerAddressLabel(url) : _labelCtrl.text.trim();
    final entry = ServerAddressEntry(id: 'addr_${DateTime.now().microsecondsSinceEpoch}', url: url, label: label, subtitle: inferServerAddressSubtitle(url));
    final ok = await widget.onGuard(() => widget.services.accounts.addServerAddress(entry), successNotice: '已添加服务器地址');
    if (ok && mounted) setState(() { _adding = false; _formError = null; _urlCtrl.clear(); _labelCtrl.clear(); });
  }

  Future<void> _moveAddress(int index, int delta) async {
    final list = _addresses, target = index + delta;
    if (index < 0 || index >= list.length || target < 0 || target >= list.length) return;
    final ids = [for (final a in list) a.id];
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await widget.onGuard(() => widget.services.accounts.reorderServerAddresses(ids), successNotice: '已更新地址优先级');
  }

  @override void dispose() { _urlCtrl.dispose(); _labelCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final snap = widget.snapshot, addresses = _addresses, activeId = snap.activeAddress?.id, activeUrl = snap.activeAddress?.url ?? snap.serverAddress;
    final connLabel = switch (snap.connection) { ConnectionState.connected => '已连接', ConnectionState.disconnected => '未连接', ConnectionState.unknown => '检测中' };
    final okColor = evTvOkColor(theme);

    return Column(key: const Key('ev_tv_settings_pane_account'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, '账号与服务器', '管理当前账号与多地址顺序；首选地址不通时会自动切换到下一条。'),
      Container(
        padding: EdgeInsets.all(scale.dp(24)), margin: EdgeInsets.only(bottom: scale.dp(20)),
        decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(18))),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              snap.connection == ConnectionState.unknown && (snap.serverName?.trim().isEmpty ?? true)
                  ? '未连接服务器'
                  : resolveServerDisplayName(
                      alias: EvTvScope.maybeOf(context)?.services.preferences.current.serverAliasFor(
                        serverId: snap.current?.serverId ?? snap.profiles.firstOrNull?.serverId,
                        serverName: snap.serverName,
                        serverAddress: snap.activeAddress?.url ?? snap.serverAddress,
                      ),
                      reportedName: snap.serverName,
                    ),
              style: theme.bodyStyle(scale.bodyFont(26), fontWeight: FontWeight.w700, color: theme.ink),
            ),
            SizedBox(height: scale.dp(6)),
            Text('当前用户：${snap.current?.displayName ?? '未登录'}  ·  $connLabel${snap.serverVersion != null ? '  ·  Emby ${snap.serverVersion}' : ''}', style: theme.bodyStyle(scale.auxFont(20), color: theme.ink3)),
          ])),
          EvTvButton.secondary(key: const Key('ev_tv_settings_retry_conn_btn'), icon: EvIcons.refresh, label: '重新测试连接', onActivity: act,
            onPressed: () => unawaited(widget.onGuard(() => widget.services.accounts.retryConnection(), successNotice: '已重新检测服务器连接'))),
        ]),
      ),
      Row(children: [
        Text('服务器地址（按优先级顺序）', style: theme.bodyStyle(scale.bodyFont(23), fontWeight: FontWeight.w600, color: theme.ink)),
        const Spacer(),
        EvTvButton.secondary(key: const Key('ev_tv_settings_add_addr_toggle'), icon: EvIcons.plus, label: _adding ? '收起' : '添加地址', onActivity: act,
          onPressed: () => setState(() { _adding = !_adding; _formError = null; })),
      ]),
      SizedBox(height: scale.dp(14)),
      if (_adding)
        Container(
          key: const Key('ev_tv_settings_add_addr_form'), margin: EdgeInsets.only(bottom: scale.dp(18)), padding: EdgeInsets.all(scale.dp(22)),
          decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(18))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EvTvVoiceTextField(key: const Key('ev_tv_settings_addr_url'), voice: widget.services.voice, controller: _urlCtrl, label: '服务器地址', hintText: 'http://192.0.2.20:8096 或 https://emby.example.com', onActivity: act),
            SizedBox(height: scale.dp(14)),
            EvTvVoiceTextField(key: const Key('ev_tv_settings_addr_label'), voice: widget.services.voice, controller: _labelCtrl, label: '标签（可选）', hintText: '内网 / Tailscale / 远程', onActivity: act),
            if (_formError != null) ...[SizedBox(height: scale.dp(10)), Text(_formError!, style: theme.bodyStyle(scale.auxFont(19), color: theme.brand))],
            SizedBox(height: scale.dp(16)),
            Align(alignment: Alignment.centerRight, child: EvTvButton.primary(key: const Key('ev_tv_settings_addr_save_btn'), icon: EvIcons.check, label: '保存地址', onActivity: act, onPressed: () => unawaited(_addAddress()))),
          ]),
        ),
      for (var i = 0; i < addresses.length; i++) () {
        final a = addresses[i], isActive = (activeId != null && a.id == activeId) || (activeId == null && activeUrl == a.url);
        return Container(
          key: Key('ev_tv_settings_addr_${a.id}'), margin: EdgeInsets.only(bottom: scale.dp(12)), padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(16)),
          decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(16)), border: isActive ? Border.all(color: okColor.withValues(alpha: 0.65), width: 1.5) : null),
          child: Row(children: [
            Container(width: scale.dp(34), height: scale.dp(34), alignment: Alignment.center,
              decoration: BoxDecoration(color: isActive ? okColor.withValues(alpha: 0.22) : theme.fill2, shape: BoxShape.circle),
              child: Text('${i + 1}', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: isActive ? okColor : theme.ink2))),
            SizedBox(width: scale.dp(16)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(a.label.isNotEmpty ? a.label : inferServerAddressLabel(a.url), style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: theme.ink)),
                if (isActive) ...[SizedBox(width: scale.dp(12)), Text('当前活跃', style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w700, color: okColor))],
              ]),
              SizedBox(height: scale.dp(4)),
              Text(formatServerAddressForDisplay(a.url), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3)),
            ])),
            Wrap(spacing: scale.dp(10), children: [
              if (!isActive) EvTvButton.secondary(key: Key('ev_tv_settings_addr_activate_${a.id}'), label: '设为活跃', onActivity: act, onPressed: () => unawaited(widget.onGuard(() => widget.services.accounts.activateServerAddress(a.id), successNotice: '已切换活跃地址'))),
              if (i > 0) EvTvButton.secondary(key: Key('ev_tv_settings_addr_up_${a.id}'), label: '上移', onActivity: act, onPressed: () => unawaited(_moveAddress(i, -1))),
              if (i < addresses.length - 1) EvTvButton.secondary(key: Key('ev_tv_settings_addr_down_${a.id}'), label: '下移', onActivity: act, onPressed: () => unawaited(_moveAddress(i, 1))),
              if (addresses.length > 1) EvTvButton.secondary(key: Key('ev_tv_settings_addr_del_${a.id}'), label: '删除', onActivity: act, onPressed: () => unawaited(widget.onGuard(() => widget.services.accounts.removeServerAddress(a.id), successNotice: '已删除地址'))),
            ]),
          ]),
        );
      }(),
      SizedBox(height: scale.dp(8)),
      _toggleRow(context, key: const Key('ev_tv_settings_auto_switch_toggle'), title: '主地址连不上时自动切换', subtitle: '按列表顺序尝试备用地址，不中断当前浏览。',
        value: widget.prefs.autoSwitchServerAddress, onToggle: () => unawaited(widget.onGuard(() => widget.services.preferences.update(widget.prefs.copyWith(autoSwitchServerAddress: !widget.prefs.autoSwitchServerAddress))))),
      SizedBox(height: scale.dp(12)),
      Wrap(spacing: scale.dp(16), runSpacing: scale.dp(14), children: [
        EvTvButton.secondary(key: const Key('ev_tv_settings_switch_user_btn'), icon: EvIcons.users, label: '切换用户', onActivity: act, onPressed: widget.onOpenUsers),
        EvTvButton.secondary(key: const Key('ev_tv_settings_sign_out_btn'), icon: EvIcons.logout, label: '退出当前账号', onActivity: act, onPressed: widget.onSignOut),
      ]),
    ]);
  }
}

/// 2. NAS subtitles pane (`nas`) aligning with `.spec/mockups/tv.html` (`V.settings`).
class EvTvNasSettingsPane extends StatefulWidget {
  const EvTvNasSettingsPane({super.key, required this.services, required this.prefs, required this.mediaStatus, required this.onGuard, required this.onStatusChanged});

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final MediaFolderStatus mediaStatus;
  final EvTvSettingsGuard onGuard;
  final ValueChanged<MediaFolderStatus> onStatusChanged;

  @override
  State<EvTvNasSettingsPane> createState() => _EvTvNasSettingsPaneState();
}

class _EvTvNasSettingsPaneState extends State<EvTvNasSettingsPane> {
  late final _hostCtrl = TextEditingController(text: _initialHost());
  late final _shareCtrl = TextEditingController(text: widget.mediaStatus.smb?.share ?? '');
  final _userCtrl = TextEditingController(), _passCtrl = TextEditingController();
  late final _embyRootCtrl = TextEditingController(text: widget.mediaStatus.smb?.embyRoot ?? widget.mediaStatus.embyRoot);
  late final _nasDirCtrl = TextEditingController(text: widget.mediaStatus.smb?.directory ?? '');
  bool _busy = false;
  MediaDirectoryVerification? _verify;
  String? _verifiedItemTitle, _verifyNote;

  String _initialHost() {
    final s = widget.mediaStatus.smb;
    return (s == null || s.host.isEmpty) ? '' : (s.port != 445 ? '${s.host}:${s.port}' : s.host);
  }

  @override
  void didUpdateWidget(EvTvNasSettingsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final s = widget.mediaStatus.smb;
    if (s != null && oldWidget.mediaStatus.smb == null) {
      if (_hostCtrl.text.isEmpty) _hostCtrl.text = _initialHost();
      if (_shareCtrl.text.isEmpty) _shareCtrl.text = s.share;
      if (_embyRootCtrl.text.isEmpty || _embyRootCtrl.text == '/mnt/media') _embyRootCtrl.text = s.embyRoot;
      if (_nasDirCtrl.text.isEmpty) _nasDirCtrl.text = s.directory;
    }
  }

  (String, int) _parseHostPort(String raw) {
    final t = raw.trim().replaceFirst(RegExp(r'^smb://', caseSensitive: false), ''), parts = t.split(':');
    final p = parts.length == 2 ? int.tryParse(parts[1]) : null;
    return (p != null && p > 0 && p <= 65535) ? (parts[0].trim(), p) : (t, 445);
  }

  Future<void> _save() async {
    final (host, port) = _parseHostPort(_hostCtrl.text);
    final share = _shareCtrl.text.trim(), embyRoot = _embyRootCtrl.text.trim();
    if (host.isEmpty || share.isEmpty || embyRoot.isEmpty) { setState(() => _verifyNote = '请填写 NAS 地址、共享文件夹和 Emby 媒体路径。'); return; }
    setState(() { _busy = true; _verifyNote = null; });
    final cfg = SmbMediaFolderConfig(host: host, port: port, share: share, embyRoot: embyRoot, directory: _nasDirCtrl.text.trim());
    await widget.onGuard(() async {
      final st = await widget.services.preferences.configureSmbMediaFolder(cfg, username: _userCtrl.text.trim(), password: _passCtrl.text);
      widget.onStatusChanged(st);
      if (mounted) setState(() { _verify = null; _verifiedItemTitle = null; _passCtrl.clear(); });
    }, successNotice: 'NAS 字幕配置已保存');
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _testVerify() async {
    final subs = widget.services.subtitles, data = widget.services.data;
    if (subs == null || data == null) { setState(() => _verifyNote = '字幕或片库服务暂不可用，无法验证目录。'); return; }
    setState(() { _busy = true; _verifyNote = '正在选取片库条目验证读写…'; });
    try {
      final home = await data.home(seriesSort: widget.prefs.seriesSort);
      String? itemId, title;
      if (home.continueWatching.isNotEmpty) {
        itemId = home.continueWatching.first.target.itemId;
        title = home.continueWatching.first.card.title;
      } else {
        final first = [for (final r in home.recommendations) r.card, ...?home.recentMovies?.items, ...?home.series?.items, ...?home.anime?.items, ...?home.documentaries?.items].firstOrNull;
        itemId = first?.id;
        title = first?.title;
      }
      if (!mounted) return;
      if (itemId == null) { setState(() { _busy = false; _verifyNote = '片库里暂时没有可用于验证的影片。'; }); return; }
      final res = await subs.verifyMediaDirectory(itemId);
      if (mounted) setState(() { _verify = res; _verifiedItemTitle = title; _verifyNote = null; _busy = false; });
    } catch (e) {
      if (mounted) setState(() { _busy = false; _verifyNote = e is EmbyViewFailure ? e.reason : '验证 NAS 媒体目录失败。'; });
    }
  }

  Future<void> _clear() async {
    setState(() => _busy = true);
    final ok = await widget.onGuard(() => widget.services.preferences.clearSmbMediaFolder(), successNotice: '已清除 NAS 字幕配置');
    if (ok && mounted) {
      _hostCtrl.clear(); _shareCtrl.clear(); _userCtrl.clear(); _passCtrl.clear(); _nasDirCtrl.clear();
      setState(() { _verify = null; _verifiedItemTitle = null; _verifyNote = null; });
    }
    if (mounted) setState(() => _busy = false);
  }

  @override void dispose() { _hostCtrl.dispose(); _shareCtrl.dispose(); _userCtrl.dispose(); _passCtrl.dispose(); _embyRootCtrl.dispose(); _nasDirCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final voice = widget.services.voice, st = widget.mediaStatus, v = _verify;
    final ok = v != null ? (v.readable && v.writable && v.failure == null) : st.state == MediaFolderState.authorized;
    final dotColor = ok ? evTvOkColor(theme) : theme.brand;
    final statusLine = _verifyNote ?? (v != null
        ? [
            if (v.mappedDirectory?.isNotEmpty == true) '映射目录 ${v.mappedDirectory}',
            v.readable ? '可读' : '不可读', v.writable ? '可写' : '不可写',
            if (_verifiedItemTitle?.isNotEmpty == true && v.failure == null) '用《$_verifiedItemTitle》验证通过',
            if (v.failure != null) '失败：${v.failure!.reason}',
          ].join(' · ')
        : (() {
            final base = switch (st.state) {
              MediaFolderState.authorized => '已连接${st.writable == true ? ' · 可写' : ''}',
              MediaFolderState.unconfigured => '尚未配置 NAS 字幕目录',
              MediaFolderState.denied => '无权访问目录',
              MediaFolderState.unmounted => '共享目录未连接',
              MediaFolderState.invalid => '目录配置无效',
            };
            return st.reason?.isNotEmpty == true ? '$base · ${st.reason}' : base;
          })());

    Widget pair(Widget a, Widget b) => Padding(padding: EdgeInsets.only(bottom: scale.dp(18)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), SizedBox(width: scale.dp(24)), Expanded(child: b)]));
    return Column(key: const Key('ev_tv_settings_pane_nas'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, 'NAS 字幕', '电视直接连 NAS，读写片子同目录的字幕；Mac 上生成和下载的字幕这里也能用。'),
      pair(
        EvTvVoiceTextField(key: const Key('ev_tv_nas_host'), voice: voice, controller: _hostCtrl, label: 'NAS 地址（SMB）', hintText: '192.0.2.20', onActivity: act),
        EvTvVoiceTextField(key: const Key('ev_tv_nas_share'), voice: voice, controller: _shareCtrl, label: '共享文件夹', hintText: 'Media', onActivity: act),
      ),
      pair(
        EvTvVoiceTextField(key: const Key('ev_tv_nas_username'), voice: voice, controller: _userCtrl, label: '用户名', hintText: 'embyview', onActivity: act),
        EvTvVoiceTextField(key: const Key('ev_tv_nas_password'), voice: voice, controller: _passCtrl, obscureText: true, label: '密码', hintText: st.credentialsConfigured ? '已保存，留空保持不变' : 'SMB 密码', onActivity: act),
      ),
      pair(
        EvTvVoiceTextField(key: const Key('ev_tv_nas_emby_root'), voice: voice, controller: _embyRootCtrl, label: 'Emby 里的媒体路径', hintText: '/mnt/media', onActivity: act),
        EvTvVoiceTextField(key: const Key('ev_tv_nas_dir'), voice: voice, controller: _nasDirCtrl, label: '对应 NAS 上的路径', hintText: 'Media/', onActivity: act),
      ),
      Padding(padding: EdgeInsets.only(top: scale.dp(8), bottom: scale.dp(24)), child: Row(key: const Key('ev_tv_nas_status'), children: [
        Container(width: scale.dp(12), height: scale.dp(12), decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
        SizedBox(width: scale.dp(12)),
        Expanded(child: Text(statusLine, style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2))),
      ])),
      Wrap(spacing: scale.dp(16), runSpacing: scale.dp(14), children: [
        EvTvButton.primary(key: const Key('ev_tv_nas_save_btn'), icon: EvIcons.check, label: '保存', onActivity: act, onPressed: _busy ? null : () => unawaited(_save())),
        EvTvButton.secondary(key: const Key('ev_tv_nas_test_btn'), icon: EvIcons.repeat, label: '重新测试', onActivity: act, onPressed: _busy ? null : () => unawaited(_testVerify())),
        EvTvButton.secondary(key: const Key('ev_tv_nas_clear_btn'), icon: EvIcons.x, label: '清除配置', onActivity: act, onPressed: _busy ? null : () => unawaited(_clear())),
      ]),
    ]);
  }
}

/// 3. AI translation & subtitle sources pane (`ai`).
class EvTvAiSettingsPane extends StatefulWidget {
  const EvTvAiSettingsPane({super.key, required this.services, required this.prefs, required this.configuredSecrets, required this.onGuard, required this.onRefreshSecrets});

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final Set<SecretKind> configuredSecrets;
  final EvTvSettingsGuard onGuard;
  final Future<void> Function() onRefreshSecrets;

  @override
  State<EvTvAiSettingsPane> createState() => _EvTvAiSettingsPaneState();
}

class _EvTvAiSettingsPaneState extends State<EvTvAiSettingsPane> {
  late final _urlCtrl = TextEditingController(text: widget.prefs.translationBaseUrl);
  late final _modelCtrl = TextEditingController(text: widget.prefs.translationModel);
  final _openAiCtrl = TextEditingController(), _assrtCtrl = TextEditingController(), _openSubsCtrl = TextEditingController();

  Future<void> _saveEndpoint() async {
    final url = _urlCtrl.text.trim(), model = _modelCtrl.text.trim();
    if (parseTranslationBaseUrl(url) == null) { await widget.onGuard(() async => throw const EmbyViewFailure('请填写有效的 OpenAI 兼容接口地址（http/https）。')); return; }
    await widget.onGuard(() => widget.services.preferences.update(widget.prefs.copyWith(translationBaseUrl: url, translationModel: model.isNotEmpty ? model : defaultTranslationModel)), successNotice: 'AI 翻译接口配置已保存');
  }

  Future<void> _saveSecret(SecretKind kind, TextEditingController ctrl, {bool clear = false}) async {
    final val = clear ? null : ctrl.text.trim();
    if (!clear && (val == null || val.isEmpty)) return;
    final ok = await widget.onGuard(() async { await widget.services.preferences.setSecret(kind, val); await widget.onRefreshSecrets(); }, successNotice: clear ? '已清除密钥' : '密钥已加密保存');
    if (ok && mounted) ctrl.clear();
  }

  Future<void> _toggleSource(SubtitleSource src) async {
    final next = Set<SubtitleSource>.from(widget.prefs.subtitleSources);
    next.contains(src) ? next.remove(src) : next.add(src);
    await widget.onGuard(() => widget.services.preferences.update(widget.prefs.copyWith(subtitleSources: next)));
  }

  @override void dispose() { _urlCtrl.dispose(); _modelCtrl.dispose(); _openAiCtrl.dispose(); _assrtCtrl.dispose(); _openSubsCtrl.dispose(); super.dispose(); }

  Widget _secretCard(EvTheme theme, EvTvScale scale, {required String keyPrefix, required String label, required SecretKind kind, required TextEditingController ctrl}) {
    final act = EvTvScope.maybeOf(context)?.reportActivity, configured = widget.configuredSecrets.contains(kind);
    return Container(
      margin: EdgeInsets.only(bottom: scale.dp(16)), padding: EdgeInsets.all(scale.dp(20)),
      decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(18))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(label, style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: theme.ink)), SizedBox(width: scale.dp(12)),
          Text(configured ? '已配置' : '未配置', key: Key('${keyPrefix}_status'), style: theme.bodyStyle(scale.auxFont(19), fontWeight: FontWeight.w600, color: configured ? theme.brand : theme.ink3)),
        ]),
        SizedBox(height: scale.dp(12)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: EvTvVoiceTextField(key: Key(keyPrefix), voice: widget.services.voice, controller: ctrl, obscureText: true, hintText: configured ? '已加密保存（输入新密钥以替换）' : '按 OK 说出或按 ▶ 输入密钥', onActivity: act)),
          SizedBox(width: scale.dp(14)),
          Padding(padding: EdgeInsets.only(top: scale.dp(8)), child: EvTvButton.primary(key: Key('${keyPrefix}_save_btn'), label: '保存密钥', onActivity: act, onPressed: () => unawaited(_saveSecret(kind, ctrl)))),
          if (configured) ...[
            SizedBox(width: scale.dp(10)),
            Padding(padding: EdgeInsets.only(top: scale.dp(8)), child: EvTvButton.secondary(key: Key('${keyPrefix}_clear_btn'), label: '清除', onActivity: act, onPressed: () => unawaited(_saveSecret(kind, ctrl, clear: true)))),
          ],
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    const sources = [
      (SubtitleSource.xunlei, '迅雷字幕', '免密钥，适合常见中文字幕'),
      (SubtitleSource.assrt, '射手（ASSRT）', '需配置 ASSRT Token'),
      (SubtitleSource.openSubtitles, 'OpenSubtitles', '需配置 OpenSubtitles API Key'),
      (SubtitleSource.anime, '动画字幕源', '免密钥，专注番剧字幕'),
    ];
    return Column(key: const Key('ev_tv_settings_pane_ai'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, 'AI 翻译与字幕来源', '配置 OpenAI 兼容翻译接口与在线字幕来源；所有密钥仅加密保存，不回显明文。'),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: EvTvVoiceTextField(key: const Key('ev_tv_ai_base_url'), voice: widget.services.voice, controller: _urlCtrl, label: 'OpenAI 兼容接口地址', hintText: defaultTranslationBaseUrl, onActivity: act)),
        SizedBox(width: scale.dp(20)),
        Expanded(child: EvTvVoiceTextField(key: const Key('ev_tv_ai_model'), voice: widget.services.voice, controller: _modelCtrl, label: '翻译模型', hintText: defaultTranslationModel, onActivity: act)),
      ]),
      SizedBox(height: scale.dp(16)),
      Align(alignment: Alignment.centerLeft, child: EvTvButton.primary(key: const Key('ev_tv_ai_save_btn'), icon: EvIcons.check, label: '保存接口设置', onActivity: act, onPressed: () => unawaited(_saveEndpoint()))),
      SizedBox(height: scale.dp(24)),
      _secretCard(theme, scale, keyPrefix: 'ev_tv_ai_key', label: 'AI 翻译 API 密钥', kind: SecretKind.openAi, ctrl: _openAiCtrl),
      SizedBox(height: scale.dp(8)),
      Text('在线字幕来源', style: theme.bodyStyle(scale.bodyFont(24), fontWeight: FontWeight.w700, color: theme.ink)),
      SizedBox(height: scale.dp(14)),
      for (final (src, label, sub) in sources)
        _toggleRow(context, key: Key('ev_tv_sub_source_${src.name}'), title: label, subtitle: sub, value: widget.prefs.subtitleSources.contains(src), onToggle: () => unawaited(_toggleSource(src))),
      SizedBox(height: scale.dp(8)),
      _secretCard(theme, scale, keyPrefix: 'ev_tv_secret_assrt', label: '射手 ASSRT Token', kind: SecretKind.assrt, ctrl: _assrtCtrl),
      _secretCard(theme, scale, keyPrefix: 'ev_tv_secret_opensubtitles', label: 'OpenSubtitles API Key', kind: SecretKind.openSubtitles, ctrl: _openSubsCtrl),
    ]);
  }
}

/// 4. Playback pane (`play`).
class EvTvPlaySettingsPane extends StatelessWidget {
  const EvTvPlaySettingsPane({super.key, required this.services, required this.prefs, required this.onGuard});

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final EvTvSettingsGuard onGuard;

  void _update(LocalPreferences next) => unawaited(onGuard(() => services.preferences.update(next)));

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Column(key: const Key('ev_tv_settings_pane_play'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, '播放', '配置帧率匹配、默认版本、自动连播与预解析策略。'),
      _choiceGroup<FrameRateMode>(context, title: '帧率与刷新率切换', subtitle: '按片源帧率自动切换电视刷新率，减少电影画面抖动。', current: prefs.frameRateMode,
        options: const [(FrameRateMode.off, '关闭', 'ev_tv_fps_off'), (FrameRateMode.auto, '自动', 'ev_tv_fps_auto'), (FrameRateMode.only24p, '仅 24p', 'ev_tv_fps_only24p')],
        onSelected: (m) => _update(prefs.copyWith(frameRateMode: m))),
      _toggleRow(context, key: const Key('ev_tv_play_autoplay_next'), title: '自动连播下一集', subtitle: '片尾倒计时结束后自动切到下一集。', value: prefs.autoPlayNext, onToggle: () => _update(prefs.copyWith(autoPlayNext: !prefs.autoPlayNext))),
      _choiceGroup<DefaultVersionRule>(context, title: '多版本默认选择规则', current: prefs.defaultVersionRule,
        options: const [(DefaultVersionRule.bestQuality, '画质最高', 'ev_tv_ver_best'), (DefaultVersionRule.lastSimilar, '上次选的同类', 'ev_tv_ver_similar'), (DefaultVersionRule.smallestSize, '体积最小', 'ev_tv_ver_small')],
        onSelected: (r) => _update(prefs.copyWith(defaultVersionRule: r))),
      _toggleRow(context, key: const Key('ev_tv_play_hide_unwatched'), title: '未看剧集隐藏简介', subtitle: '防止剧透，仅在已看分集显示完整剧情。', value: prefs.hideUnwatchedOverview, onToggle: () => _update(prefs.copyWith(hideUnwatchedOverview: !prefs.hideUnwatchedOverview))),
      _toggleRow(context, key: const Key('ev_tv_play_preresolve_115'), title: '115 直连地址预解析', subtitle: '进详情页时提前解析 115 直连，缩短开播等待。', value: prefs.preResolve115, onToggle: () => _update(prefs.copyWith(preResolve115: !prefs.preResolve115))),
    ]);
  }
}

/// 5. Appearance & screensaver pane (`appearance`).
class EvTvAppearanceSettingsPane extends StatelessWidget {
  const EvTvAppearanceSettingsPane({super.key, required this.services, required this.prefs, required this.onGuard});

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final EvTvSettingsGuard onGuard;

  void _update(LocalPreferences next) => unawaited(onGuard(() => services.preferences.update(next)));

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Column(key: const Key('ev_tv_settings_pane_appearance'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, '外观与屏保', '即时切换影院或纸面主题，并配置闲置屏保等待时间与背景主题曲。'),
      _choiceGroup<ThemeMode>(context, title: '主题模式', subtitle: '自动模式将在 07:00–19:00 使用纸面主题，其余时间使用影院主题。', current: prefs.theme,
        options: const [(ThemeMode.cinema, '影院', 'ev_tv_theme_cinema'), (ThemeMode.paper, '纸面', 'ev_tv_theme_paper'), (ThemeMode.automatic, '自动', 'ev_tv_theme_auto')],
        onSelected: (m) => _update(prefs.copyWith(theme: m))),
      _toggleRow(context, key: const Key('ev_tv_saver_enabled_toggle'), title: '启用片库屏保', subtitle: '无操作一段时间后轮播片库剧照和时间',
        value: prefs.screensaverEnabled, onToggle: () => _update(prefs.copyWith(screensaverEnabled: !prefs.screensaverEnabled))),
      _choiceGroup<Duration>(context, title: '屏保等待时间', subtitle: '修改后立即生效。', current: prefs.screensaverDelay,
        options: const [
          (Duration(minutes: 1), '1 分钟', 'ev_tv_saver_delay_1m'), (Duration(minutes: 3), '3 分钟', 'ev_tv_saver_delay_3m'),
          (Duration(minutes: 5), '5 分钟', 'ev_tv_saver_delay_5m'), (Duration(minutes: 10), '10 分钟', 'ev_tv_saver_delay_10m'),
        ],
        onSelected: (d) => _update(prefs.copyWith(screensaverDelay: d))),
      _toggleRow(context, key: const Key('ev_tv_theme_music_toggle'), title: '首页与详情主题曲', subtitle: '焦点停稳 1.5 秒后播放影片主题曲，离开页面自动停止。',
        value: prefs.themeMusic, onToggle: () { final next = !prefs.themeMusic; _update(prefs.copyWith(themeMusic: next, browseBgmMode: next ? BrowseBgmMode.movieTheme : BrowseBgmMode.off)); }),
    ]);
  }
}

/// 6. About pane (`about`).
class EvTvAboutSettingsPane extends StatelessWidget {
  const EvTvAboutSettingsPane({super.key});

  String get _versionText {
    final ver = _kEnvVersion.trim().isNotEmpty ? _kEnvVersion.trim() : '1.0.0';
    final c = _kEnvCommit.trim(), short = c.length > 7 ? c.substring(0, 7) : c;
    return short.isNotEmpty ? '版本 $ver（$short）' : '版本 $ver';
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Column(key: const Key('ev_tv_settings_pane_about'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHeader(theme, scale, '关于 EmbyView', '专注家庭影院体验的大屏 Emby 客户端。'),
      Container(
        padding: EdgeInsets.all(scale.dp(28)), decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(20))),
        child: Row(children: [
          EvAppIcon(size: scale.dp(88), dark: !theme.isPaper), SizedBox(width: scale.dp(24)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('EmbyView', style: theme.displayStyle(scale.displayFont(32), color: theme.ink)),
            SizedBox(height: scale.dp(8)),
            Text(_versionText, key: const Key('ev_tv_about_version'), style: theme.bodyStyle(scale.bodyFont(22), fontWeight: FontWeight.w600, color: theme.ink2)),
            SizedBox(height: scale.dp(6)),
            Text('基于 Moonfin 3.1.1（GPL-3.0）', key: const Key('ev_tv_about_upstream'), style: theme.bodyStyle(scale.bodyFont(22), color: theme.ink2)),
            SizedBox(height: scale.dp(6)),
            Text('开源仓库：https://github.com/ump45nose/EmbyView', style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3)),
          ])),
        ]),
      ),
    ]);
  }
}
