import 'dart:async';

import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/subtitles/ai/subtitle_ai.dart' show isSubtitleTranslationMetered;
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

export 'package:moonfin/embyview/ui/settings/ev_shortcuts_settings_pane.dart';

T _nearest<T extends num>(T value, List<T> presets) {
  var best = presets.first;
  var minDiff = (value - best).abs();
  for (final p in presets.skip(1)) {
    final d = (value - p).abs();
    if (d < minDiff) { best = p; minDiff = d; }
  }
  return best;
}

EvSettingsRow _toggleRow(String key, String title, String? sub, bool value, ValueChanged<bool> onChanged) => EvSettingsRow(
  title: title, subtitle: sub,
  trailing: EvToggle(key: Key(key), semanticLabel: title, value: value, onChanged: onChanged),
);

/// Interactive ordered language preference editor compatible with cinema/paper
/// themes and keyboard focus navigation.
class _LanguagePriorityEditor extends StatelessWidget {
  const _LanguagePriorityEditor({
    required this.keyPrefix,
    required this.languages,
    required this.options,
    required this.labelFor,
    required this.allowEmpty,
    required this.onChanged,
    this.emptyLabel,
  });

  final String keyPrefix;
  final List<String> languages;
  final List<LanguageOption> options;
  final String Function(String code) labelFor;
  final bool allowEmpty;
  final String? emptyLabel;
  final ValueChanged<List<String>> onChanged;

  void _move(int index, int delta) {
    final target = index + delta;
    if (index < 0 || index >= languages.length || target < 0 || target >= languages.length) return;
    final next = [...languages];
    next.insert(target, next.removeAt(index));
    onChanged(List.unmodifiable(next));
  }

  void _remove(int index) {
    if (index < 0 || index >= languages.length) return;
    if (!allowEmpty && languages.length <= 1) return;
    final next = [...languages]..removeAt(index);
    onChanged(List.unmodifiable(next));
  }

  void _add(String code) {
    if (languages.contains(code)) return;
    onChanged(List.unmodifiable([...languages, code]));
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final remaining = [for (final opt in options) if (!languages.contains(opt.code)) opt];
    final canRemove = allowEmpty || languages.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (languages.isNotEmpty) ...[
          Container(
            decoration: BoxDecoration(
              color: t.isPaper ? const Color(0xFFF7F5EF) : t.fill,
              borderRadius: BorderRadius.circular(s.rem(0.75)),
              border: Border.all(color: t.line, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < languages.length; i++) () {
                  final code = languages[i];
                  return Column(
                    key: Key('${keyPrefix}_item_$code'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (i > 0) SizedBox(height: 1, child: ColoredBox(color: t.line)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: s.rem(0.75), vertical: s.rem(0.4375)),
                        child: Row(children: [
                          Container(
                            width: s.rem(1.5),
                            height: s.rem(1.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: t.fill2,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: t.bodyStyle(s.font(0.8125), fontWeight: FontWeight.w600, color: t.ink2)
                                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ),
                          SizedBox(width: s.rem(0.625)),
                          Expanded(
                            child: Text(
                              labelFor(code),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: t.ink),
                            ),
                          ),
                          EvButton.ghost(
                            key: Key('${keyPrefix}_up_$code'),
                            small: true,
                            round: true,
                            tooltip: '上移',
                            onPressed: i > 0 ? () => _move(i, -1) : null,
                            child: EvChevronIcon(up: true, size: s.rem(0.9375), color: t.ink),
                          ),
                          SizedBox(width: s.rem(0.25)),
                          EvButton.ghost(
                            key: Key('${keyPrefix}_down_$code'),
                            small: true,
                            round: true,
                            tooltip: '下移',
                            onPressed: i < languages.length - 1 ? () => _move(i, 1) : null,
                            child: EvChevronIcon(up: false, size: s.rem(0.9375), color: t.ink),
                          ),
                          if (canRemove) ...[
                            SizedBox(width: s.rem(0.25)),
                            EvButton.ghost(
                              key: Key('${keyPrefix}_remove_$code'),
                              small: true,
                              round: true,
                              tooltip: '移除',
                              onPressed: () => _remove(i),
                              child: EvIcon(EvIcons.x, size: s.rem(0.875), color: t.ink2),
                            ),
                          ],
                        ]),
                      ),
                    ],
                  );
                }(),
              ],
            ),
          ),
          if (remaining.isNotEmpty) SizedBox(height: s.rem(0.625)),
        ],
        if (remaining.isNotEmpty || (allowEmpty && languages.isEmpty))
          Wrap(
            spacing: s.rem(0.5),
            runSpacing: s.rem(0.5),
            children: [
              if (allowEmpty && languages.isEmpty)
                EvSettingsChip(
                  key: Key('${keyPrefix}_default'),
                  label: emptyLabel ?? '跟随影片默认',
                  selected: true,
                  onTap: () => onChanged(const []),
                ),
              for (final opt in remaining)
                EvSettingsChip(
                  key: Key('${keyPrefix}_add_${opt.code}'),
                  label: languages.isEmpty ? opt.label : '+ ${opt.label}',
                  onTap: () => _add(opt.code),
                ),
            ],
          ),
      ],
    );
  }
}

/// 1. Account & server pane (`account`).
class EvAccountSettingsPane extends StatefulWidget {
  const EvAccountSettingsPane({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.visibleZoneCount,
    this.addresses,
    required this.onSwitchProfile,
    required this.onOpenUsers,
    required this.onUpdatePrefs,
    this.onSaveServerAlias,
    this.onSignOut,
    this.onRemoveAccount,
    this.onAddAccount,
    this.onSwitchServer,
    this.onRemoveServer,
    this.onSaveAddress,
    this.onRemoveAddress,
    this.onMoveAddress,
    this.onActivateAddress,
  });

  final AccountSnapshot snapshot;
  final LocalPreferences prefs;
  final int visibleZoneCount;
  final List<ServerAddressEntry>? addresses;
  final ValueChanged<String> onSwitchProfile;
  final VoidCallback? onOpenUsers;
  final ValueChanged<LocalPreferences> onUpdatePrefs;
  final ValueChanged<String>? onSaveServerAlias;
  final Future<void> Function()? onSignOut;
  final Future<void> Function(String profileId)? onRemoveAccount;
  final VoidCallback? onAddAccount;
  final VoidCallback? onSwitchServer;
  final Future<void> Function()? onRemoveServer;
  final Future<String?> Function({String? id, required String url, required String label, required String subtitle})? onSaveAddress;
  final Future<void> Function(String addressId)? onRemoveAddress;
  final Future<void> Function(int index, int delta)? onMoveAddress;
  final Future<void> Function(String addressId)? onActivateAddress;

  @override
  State<EvAccountSettingsPane> createState() => _EvAccountSettingsPaneState();
}

class _EvAccountSettingsPaneState extends State<EvAccountSettingsPane> {
  String? _editingAddressId;
  bool _addingAddress = false;
  String? _addressFormError;
  String? _confirmRemoveAccountId;
  bool _confirmRemoveServer = false;
  bool _busy = false;

  final _urlCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  final _aliasCtrl = TextEditingController();
  final _aliasFocus = FocusNode(debugLabel: 'ev_settings_server_alias');
  bool _editingAlias = false;

  @override
  void initState() {
    super.initState();
    _aliasFocus.addListener(_onAliasFocusChanged);
  }

  void _onAliasFocusChanged() {
    if (!_aliasFocus.hasFocus && _editingAlias) {
      _commitServerAlias();
    }
  }

  void _startEditServerAlias(String currentDisplay) {
    setState(() {
      _editingAlias = true;
      _aliasCtrl.text = currentDisplay;
      _aliasCtrl.selection = TextSelection(baseOffset: 0, extentOffset: currentDisplay.length);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingAlias) _aliasFocus.requestFocus();
    });
  }

  void _commitServerAlias() {
    if (!_editingAlias) return;
    final trimmed = _aliasCtrl.text.trim();
    setState(() => _editingAlias = false);
    widget.onSaveServerAlias?.call(trimmed);
  }

  @override
  void dispose() {
    _aliasFocus
      ..removeListener(_onAliasFocusChanged)
      ..dispose();
    _aliasCtrl.dispose();
    _urlCtrl.dispose();
    _labelCtrl.dispose();
    _subCtrl.dispose();
    super.dispose();
  }

  List<ServerAddressEntry> get _addresses => widget.addresses ?? const [];

  String? _formatLastUsed(AccountProfile p) {
    if (p.lastUsedLabel != null && p.lastUsedLabel!.trim().isNotEmpty) {
      return p.lastUsedLabel!.trim();
    }
    final dt = p.lastUsedAt;
    if (dt == null) return null;
    final diff = DateTime.now().difference(dt);
    if (diff.inDays <= 0) return '今天用过';
    if (diff.inDays == 1) return '昨天用过';
    if (diff.inDays < 30) return '${diff.inDays} 天前用过';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} 用过';
  }

  void _startAddAddress() {
    setState(() {
      _editingAddressId = null;
      _addingAddress = true;
      _addressFormError = null;
      _urlCtrl.clear();
      _labelCtrl.clear();
      _subCtrl.clear();
    });
  }

  void _startEditAddress(ServerAddressEntry entry) {
    setState(() {
      _addingAddress = false;
      _editingAddressId = entry.id;
      _addressFormError = null;
      _urlCtrl.text = entry.url;
      _labelCtrl.text = entry.label;
      _subCtrl.text = entry.subtitle;
    });
  }

  void _closeAddressForm() {
    setState(() {
      _addingAddress = false;
      _editingAddressId = null;
      _addressFormError = null;
    });
  }

  Future<void> _saveAddressForm() async {
    if (_busy) return;
    final isAdd = _addingAddress;
    setState(() { _busy = true; _addressFormError = null; });
    final err = await widget.onSaveAddress?.call(
      id: isAdd ? null : _editingAddressId,
      url: _urlCtrl.text,
      label: _labelCtrl.text,
      subtitle: _subCtrl.text,
    );
    if (!mounted) return;
    if (err == null) {
      setState(() { _busy = false; _addingAddress = false; _editingAddressId = null; });
    } else {
      setState(() { _busy = false; _addressFormError = err; });
    }
  }

  Future<void> _reorderAddresses(int oldIndex, int newIndex) async {
    final addrs = _addresses;
    if (_busy || oldIndex < 0 || oldIndex >= addrs.length) return;
    if (newIndex < 0 || newIndex >= addrs.length || newIndex == oldIndex) return;
    await widget.onMoveAddress?.call(oldIndex, newIndex - oldIndex);
  }

  Widget _dangerBtn(EvTheme t, EvScale s, {Key? key, required String label, required bool primary, required VoidCallback? onPressed}) {
    final bg = primary ? (t.isPaper ? const Color(0xFFC8463A) : const Color(0xFFE5484D)) : evTransparent;
    final fg = primary ? const Color(0xFFFFFFFF) : (t.isPaper ? const Color(0xFFC8463A) : const Color(0xFFFF6B5A));
    final radius = BorderRadius.circular(t.isPaper ? s.rem(0.625) : 999.0);
    return EvInteractive(
      key: key, label: label, enabled: onPressed != null, onTap: onPressed,
      builder: (_, hovered, focused) => AnimatedScale(
        scale: (onPressed != null && (hovered || focused)) ? 1.04 : 1.0,
        duration: EvDurations.normal, curve: EvCurves.spring,
        child: Opacity(
          opacity: onPressed != null ? 1.0 : 0.45,
          child: Container(
            height: s.rem(2.375),
            padding: EdgeInsets.symmetric(horizontal: s.rem(1.0625)),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primary
                  ? bg
                  : (hovered ? t.fill3 : (t.isPaper ? const Color(0xFFFFFFFF) : t.glass)),
              borderRadius: radius,
              border: Border.all(
                color: focused ? t.focusColor : (primary ? evTransparent : (t.isPaper ? const Color(0xFFD1CFC5) : t.glassBorder)),
                width: focused ? 1.5 : 1.0,
              ),
            ),
            child: Text(label, style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: fg)),
          ),
        ),
      ),
    );
  }

  Widget _gaddRow(EvTheme t, EvScale s, {required Key key, required String label, required String hint, required VoidCallback? onTap}) {
    return EvInteractive(
      key: key, label: label, enabled: onTap != null, onTap: onTap,
      builder: (_, hovered, focused) => Opacity(
        opacity: onTap != null ? 1.0 : 0.45,
        child: AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.soft,
          constraints: BoxConstraints(minHeight: s.rem(3.5)),
          padding: EdgeInsets.symmetric(horizontal: s.rem(1.125), vertical: s.rem(0.75)),
          decoration: BoxDecoration(
            color: hovered ? (t.isPaper ? const Color(0xFFF7F5EF) : t.fill2) : (t.isPaper ? const Color(0xFFFFFFFF) : evTransparent),
            border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
          ),
          child: Row(children: [
            EvIcon(EvIcons.plus, size: s.rem(1.25), color: hovered ? t.ink : t.ink2),
            SizedBox(width: s.rem(0.75)),
            Text(label, style: t.bodyStyle(s.font(1.0), fontWeight: FontWeight.w500, color: hovered ? t.ink : t.ink2)),
            SizedBox(width: s.rem(1.0)),
            Expanded(
              child: Text(hint, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(s.font(0.875), color: t.ink3)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildAddressForm(EvTheme t, EvScale s, {required bool isAdd, String? editId, required bool canDelete}) {
    return Padding(
      key: Key(isAdd ? 'ev_settings_add_addr_form' : 'ev_addr_edit_form_$editId'),
      padding: EdgeInsets.fromLTRB(s.rem(1.125), s.rem(0.75), s.rem(1.125), s.rem(1.0)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EvSettingsTextField(
            key: const Key('ev_addr_url_input'),
            controller: _urlCtrl,
            placeholder: '服务器地址（如 https://nas.tail-example.ts.net 或 192.0.2.20:8096）',
            onSubmitted: (_) => unawaited(_saveAddressForm()),
          ),
          SizedBox(height: s.rem(0.5)),
          Row(children: [
            Expanded(
              child: EvSettingsTextField(
                key: const Key('ev_addr_label_input'),
                controller: _labelCtrl,
                placeholder: '标签（如 内网、Tailscale）',
              ),
            ),
            SizedBox(width: s.rem(0.5)),
            Expanded(
              flex: 2,
              child: EvSettingsTextField(
                key: const Key('ev_addr_sub_input'),
                controller: _subCtrl,
                placeholder: '说明（如 在家时用、出门时自动换到这里）',
                onSubmitted: (_) => unawaited(_saveAddressForm()),
              ),
            ),
          ]),
          if (_addressFormError != null) ...[
            SizedBox(height: s.rem(0.5)),
            Text(_addressFormError!, key: const Key('ev_addr_form_error'),
              style: t.bodyStyle(s.font(0.8125), color: t.isPaper ? const Color(0xFFC8463A) : evDangerColor)),
          ],
          SizedBox(height: s.rem(0.75)),
          Row(children: [
            if (!isAdd && canDelete && editId != null)
              _dangerBtn(t, s, key: Key('ev_addr_delete_$editId'), label: '删除', primary: false,
                onPressed: _busy ? null : () => unawaited(() async {
                  setState(() => _busy = true);
                  try {
                    await widget.onRemoveAddress?.call(editId);
                    if (mounted) setState(() { _busy = false; _editingAddressId = null; });
                  } finally {
                    if (mounted && _busy) setState(() => _busy = false);
                  }
                }())),
            const Spacer(),
            EvButton.ghost(key: const Key('ev_addr_cancel'), small: true, label: '取消', onPressed: _busy ? null : _closeAddressForm),
            SizedBox(width: s.rem(0.5)),
            EvButton.primary(key: Key(isAdd ? 'ev_addr_add_save' : 'ev_addr_save'), small: true,
              label: isAdd ? '添加' : '保存', onPressed: _busy ? null : () => unawaited(_saveAddressForm())),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final snapshot = widget.snapshot, prefs = widget.prefs, cur = snapshot.current;
    final profiles = [...snapshot.profiles, if (cur != null && snapshot.profiles.every((p) => p.id != cur.id)) cur];
    final addresses = _addresses;
    final activeAddr = snapshot.activeAddress ?? (addresses.isNotEmpty ? addresses.first : null);
    final serverId = cur?.serverId ?? profiles.firstOrNull?.serverId;
    final rawReportedName = snapshot.serverName?.trim() ?? '';
    final serverName = resolveServerDisplayName(
      alias: prefs.serverAliasFor(
        serverId: serverId,
        serverName: snapshot.serverName,
        serverAddress: activeAddr?.url ?? snapshot.serverAddress,
      ),
      reportedName: snapshot.serverName,
    );
    final ver = snapshot.serverVersion?.trim();
    final activeLabel = activeAddr?.label.trim().isNotEmpty == true
        ? activeAddr!.label.trim()
        : (activeAddr != null ? inferServerAddressLabel(activeAddr.url) : '');
    final overviewParts = <String>[
      if (rawReportedName.isNotEmpty && rawReportedName != serverName) ...[
        '服务器自报名称 $rawReportedName',
        if (addresses.length > 1) '${addresses.length} 个地址',
      ],
      if (ver != null && ver.isNotEmpty) 'Emby $ver',
      if (activeLabel.isNotEmpty) '走$activeLabel',
      if (snapshot.latencyMs != null) '${snapshot.latencyMs} ms',
    ];
    final serverDesc = overviewParts.isNotEmpty
        ? overviewParts.join(' · ')
        : (activeAddr != null ? formatServerAddressForDisplay(activeAddr.url) : '未配置服务器');
    final (connLabel, connTone) = switch (snapshot.connection) {
      ConnectionState.connected => ('已连接', EvStatusTone.ok),
      ConnectionState.disconnected => ('已断开', EvStatusTone.error),
      ConnectionState.unknown => ('未检测', EvStatusTone.warn),
    };
    final checkColor = t.isPaper ? const Color(0xFFB5532F) : const Color(0xFF34C759);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '用户与服务器'),
      EvSettingsGroup(title: '服务器', children: [
        EvSettingsRow(
          key: const Key('ev_settings_server_overview'),
          leading: Container(
            width: s.rem(2.75), height: s.rem(2.75), alignment: Alignment.center,
            decoration: BoxDecoration(color: t.fill2, borderRadius: BorderRadius.circular(s.rem(0.75))),
            child: EvIcon(EvIcons.server, size: s.rem(1.5), color: t.ink),
          ),
          title: serverName,
          titleWidget: _editingAlias
              ? ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: s.rem(18.0)),
                  child: EvSettingsTextField(
                    key: const Key('ev_settings_server_alias_input'),
                    controller: _aliasCtrl,
                    focusNode: _aliasFocus,
                    height: s.rem(2.35),
                    placeholder: defaultFriendlyServerName,
                    onSubmitted: (_) => _commitServerAlias(),
                  ),
                )
              : MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const Key('ev_settings_server_name_edit'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _startEditServerAlias(serverName),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            serverName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodyStyle(s.font(1.0625), fontWeight: FontWeight.w600, color: t.ink),
                          ),
                        ),
                        SizedBox(width: s.rem(0.5)),
                        EvIcon(EvIcons.edit, size: s.rem(0.95), color: t.ink3),
                      ],
                    ),
                  ),
                ),
          subtitle: serverDesc,
          trailing: EvStatusIndicator(key: const Key('ev_settings_connection_status'), label: connLabel, tone: connTone),
        ),
        if (addresses.isNotEmpty)
          ReorderableList(
            key: const Key('ev_settings_addr_list'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: addresses.length,
            onReorderItem: (oldIndex, newIndex) => unawaited(_reorderAddresses(oldIndex, newIndex)),
            proxyDecorator: (child, _, _) {
              final r = BorderRadius.circular(s.rem(0.75));
              return DecoratedBox(
                decoration: BoxDecoration(
                  color: t.isPaper ? const Color(0xFFFFFFFF) : t.glassSolid,
                  borderRadius: r,
                  border: Border.all(color: t.line, width: 1),
                  boxShadow: [
                    BoxShadow(
                      offset: const Offset(0, 6),
                      blurRadius: 18,
                      color: t.isPaper
                          ? const Color.fromRGBO(20, 20, 19, 0.12)
                          : const Color.fromRGBO(0, 0, 0, 0.36),
                    ),
                  ],
                ),
                child: ClipRRect(borderRadius: r, child: child),
              );
            },
            itemBuilder: (context, i) {
              final addr = addresses[i];
              final isActive = activeAddr?.id == addr.id;
              final canDrag = !_busy && addresses.length > 1;
              final tagText = [
                if (addr.label.trim().isNotEmpty) addr.label.trim(),
                if (addr.subtitle.trim().isNotEmpty) addr.subtitle.trim(),
              ].join(' · ');
              return Column(
                key: ValueKey<String>('ev_addr_item_${addr.id}'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (i > 0) SizedBox(height: 1, child: ColoredBox(color: t.line)),
                  EvSettingsRow(
                    key: Key('ev_addr_row_${addr.id}'),
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ReorderableDragStartListener(
                          index: i,
                          enabled: canDrag,
                          child: _EvDragHandle(
                            key: Key('ev_addr_drag_${addr.id}'),
                            enabled: canDrag,
                          ),
                        ),
                        SizedBox(width: s.rem(0.375)),
                        SizedBox(
                          width: s.rem(1.25),
                          child: isActive
                              ? Center(child: EvIcon(EvIcons.check, size: s.rem(1.0), color: checkColor))
                              : null,
                        ),
                      ],
                    ),
                    title: formatServerAddressForDisplay(addr.url),
                    subtitle: tagText.isNotEmpty ? tagText : null,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (isActive) ...[
                        EvStatusIndicator(key: Key('ev_addr_active_${addr.id}'), label: '正在用', tone: EvStatusTone.ok),
                        SizedBox(width: s.rem(0.625)),
                      ] else if (widget.onActivateAddress != null) ...[
                        EvButton.ghost(
                          key: Key('ev_addr_use_${addr.id}'), small: true, label: '使用',
                          onPressed: _busy ? null : () => unawaited(widget.onActivateAddress!(addr.id)),
                        ),
                        SizedBox(width: s.rem(0.375)),
                      ],
                      EvButton.ghost(
                        key: Key('ev_addr_edit_${addr.id}'), small: true, round: true, tooltip: '修改',
                        icon: EvIcons.edit,
                        onPressed: _busy ? null : () => _editingAddressId == addr.id ? _closeAddressForm() : _startEditAddress(addr),
                      ),
                    ]),
                  ),
                  if (_editingAddressId == addr.id)
                    _buildAddressForm(t, s, isAdd: false, editId: addr.id, canDelete: addresses.length > 1),
                ],
              );
            },
          ),
        if (_addingAddress)
          _buildAddressForm(t, s, isAdd: true, canDelete: false)
        else
          _gaddRow(
            t, s,
            key: const Key('ev_settings_add_addr'),
            label: '添加地址',
            hint: '比如 Tailscale 或公网域名',
            onTap: _busy ? null : _startAddAddress,
          ),
        _toggleRow(
          'ev_toggle_auto_switch_addr',
          '连不上时自动换下一个地址',
          '按上面的顺序试，可拖动调整；换地址时顶部提示一下',
          prefs.autoSwitchServerAddress,
          (v) => widget.onUpdatePrefs(prefs.copyWith(autoSwitchServerAddress: v)),
        ),
      ]),
      EvSettingsGroup(title: '这台 Mac 上保存的账号', children: [
        for (var i = 0; i < profiles.length; i++) () {
          final p = profiles[i];
          final isCurrent = cur?.id == p.id;
          final keyDesc = p.hasPassword == false ? '不用密码' : '密码存在钥匙串';
          final lastUsed = _formatLastUsed(p);
          final sub = isCurrent
              ? '当前 · 可见 ${p.visibleLibraryCount ?? widget.visibleZoneCount} 个片库 · $keyDesc'
              : [keyDesc, ?lastUsed].join(' · ');
          return ConstrainedBox(
            key: Key('ev_settings_account_row_${p.id}'),
            constraints: BoxConstraints(minHeight: s.rem(3.75)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: s.rem(1.125), vertical: s.rem(0.8125)),
              child: Row(children: [
                Expanded(
                  child: EvInteractive(
                    key: Key('ev_settings_profile_${p.id}'),
                    selected: isCurrent,
                    label: p.displayName,
                    onTap: () => widget.onSwitchProfile(p.id),
                    builder: (_, _, _) => Row(children: [
                      EvAvatarButton(profile: p, size: s.rem(2.5), colorIndex: i),
                      SizedBox(width: s.rem(1.0)),
                      Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(s.font(1.0), fontWeight: FontWeight.w500, color: t.ink)),
                        SizedBox(height: s.rem(0.25)),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: t.bodyStyle(s.font(0.875), color: t.ink3, height: 1.45)),
                      ])),
                    ]),
                  ),
                ),
                SizedBox(width: s.rem(1.0)),
                if (isCurrent)
                  EvButton.ghost(
                    key: Key('ev_settings_logout_${p.id}'),
                    small: true, icon: EvIcons.logout, label: '退出登录',
                    onPressed: _busy ? null : () => unawaited(widget.onSignOut?.call() ?? Future.value()),
                  )
                else if (_confirmRemoveAccountId == p.id)
                  Wrap(
                    key: Key('ev_settings_remove_confirm_${p.id}'),
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: s.rem(0.5),
                    runSpacing: s.rem(0.375),
                    children: [
                      Text('只删这台 Mac 上的登录', style: t.bodyStyle(s.font(0.875), color: t.ink2)),
                      _dangerBtn(
                        t, s,
                        key: Key('ev_settings_remove_ok_${p.id}'),
                        label: '移出', primary: true,
                        onPressed: _busy ? null : () => unawaited(() async {
                          setState(() { _busy = true; _confirmRemoveAccountId = null; });
                          try {
                            await widget.onRemoveAccount?.call(p.id);
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        }()),
                      ),
                      EvButton.ghost(
                        key: Key('ev_settings_remove_cancel_${p.id}'),
                        small: true, label: '取消',
                        onPressed: _busy ? null : () => setState(() => _confirmRemoveAccountId = null),
                      ),
                    ],
                  )
                else
                  EvButton.ghost(
                    key: Key('ev_settings_remove_btn_${p.id}'),
                    small: true, label: '移出本机',
                    onPressed: _busy ? null : () => setState(() => _confirmRemoveAccountId = p.id),
                  ),
              ]),
            ),
          );
        }(),
        _gaddRow(
          t, s,
          key: const Key('ev_settings_profiles_manage'),
          label: '添加账号',
          hint: '从这台服务器的用户里选',
          onTap: widget.onAddAccount ?? widget.onOpenUsers,
        ),
        _toggleRow(
          'ev_toggle_choose_user',
          '打开时询问“谁在看”',
          '多人共用这台 Mac 时开启；关着就直接进上次的账号',
          prefs.chooseUserOnStartup,
          (v) => widget.onUpdatePrefs(prefs.copyWith(chooseUserOnStartup: v)),
        ),
      ]),
      EvSettingsGroup(children: [
        EvSettingsRow(
          title: '连接其他服务器',
          subtitle: '添加或换到另一台 Emby 服务器',
          trailing: EvButton.ghost(
            key: const Key('ev_settings_connect_other_server'),
            small: true, icon: EvIcons.server, label: '连接…',
            onPressed: widget.onSwitchServer,
          ),
        ),
        EvSettingsRow(
          title: '移除这台服务器',
          subtitle: '删掉这台服务器的地址和这里保存的所有账号，回到登录页',
          trailing: _confirmRemoveServer
              ? Wrap(
                  key: const Key('ev_settings_remove_server_confirm'),
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: s.rem(0.5),
                  runSpacing: s.rem(0.375),
                  children: [
                    Text('只删这台 Mac 上的记录', style: t.bodyStyle(s.font(0.875), color: t.ink2)),
                    _dangerBtn(
                      t, s,
                      key: const Key('ev_settings_remove_server_ok'),
                      label: '移除', primary: true,
                      onPressed: _busy ? null : () => unawaited(() async {
                        setState(() { _busy = true; _confirmRemoveServer = false; });
                        try {
                          await widget.onRemoveServer?.call();
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      }()),
                    ),
                    EvButton.ghost(
                      key: const Key('ev_settings_remove_server_cancel'),
                      small: true, label: '取消',
                      onPressed: _busy ? null : () => setState(() => _confirmRemoveServer = false),
                    ),
                  ],
                )
              : _dangerBtn(
                  t, s,
                  key: const Key('ev_settings_remove_server_btn'),
                  label: '移除…', primary: false,
                  onPressed: _busy ? null : () => setState(() => _confirmRemoveServer = true),
                ),
        ),
      ]),
    ]);
  }
}

/// 2. Appearance pane (`look`).
class EvLookSettingsPane extends StatelessWidget {
  const EvLookSettingsPane({
    super.key,
    required this.prefs,
    required this.onUpdatePrefs,
  });
  final LocalPreferences prefs;
  final ValueChanged<LocalPreferences> onUpdatePrefs;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final showUiSize = !s.isPhone;
    const cards = [
      (ThemeMode.cinema, '影院', '深色舞台、毛玻璃、整幅剧照铺满'),
      (ThemeMode.paper, '纸面', '暖白纸面、衬线标题、简笔画图标'),
      (ThemeMode.automatic, '昼夜自动', '早 7 点到晚 7 点用纸面，其余时间用影院'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '外观'),
      EvSettingsGroup(title: '主题', children: [
        Padding(padding: EdgeInsets.symmetric(horizontal: s.rem(1.125), vertical: s.rem(1.0)),
          child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < cards.length; i++) ...[if (i > 0) SizedBox(width: s.rem(1.0)), Expanded(child: _themeCard(t, s, cards[i].$1, cards[i].$2, cards[i].$3))],
          ]))),
      ]),
      EvSettingsGroup(title: '材质', children: [
        _toggleRow(
          'ev_toggle_glass_blur',
          '毛玻璃',
          '浮层、按钮和侧栏启用半透明背景模糊；关闭后改用高不透明实底，降低电视等设备的显存占用',
          prefs.glassBlur,
          (v) => onUpdatePrefs(prefs.copyWith(glassBlur: v)),
        ),
      ]),
      if (showUiSize)
        EvSettingsGroup(title: '布局', children: [
          EvSettingsRow(
            title: '界面尺寸',
            subtitle: '桌面：鼠标、触控板，近看；大屏：遥控器、手柄，3 米外看。电视和 Windows 客厅默认大屏，Mac 默认桌面',
            trailing: EvSegmentedControl<EvSizeClass>(
              value: switch (prefs.uiSize) {
                UiSizePreference.desk => EvSizeClass.desk,
                UiSizePreference.big => EvSizeClass.big,
                null => s.sizeClass,
              },
              onChanged: (v) => onUpdatePrefs(prefs.copyWith(uiSize: v.toPreference())),
              options: const [
                EvSegmentOption(key: Key('ev_ui_size_desk'), value: EvSizeClass.desk, label: '桌面'),
                EvSegmentOption(key: Key('ev_ui_size_big'), value: EvSizeClass.big, label: '大屏'),
              ],
            ),
          ),
        ]),
      EvSettingsGroup(title: '首页', children: [
        EvSettingsRow(title: '番剧、剧集两排的顺序', subtitle: '默认最近添加，新番和新剧一入库就排在最前',
          trailing: EvSegmentedControl<ShelfSort>(value: prefs.seriesSort, onChanged: (v) => onUpdatePrefs(prefs.copyWith(seriesSort: v)),
            options: const [
              EvSegmentOption(key: Key('ev_shelf_sort_added'), value: ShelfSort.added, label: '最近添加'),
              EvSegmentOption(key: Key('ev_shelf_sort_score'), value: ShelfSort.score, label: '评分最高'),
              EvSegmentOption(key: Key('ev_shelf_sort_title'), value: ShelfSort.title, label: '按标题'),
            ])),
      ]),
      EvSettingsGroup(title: '屏保', children: [
        _toggleRow('ev_toggle_screensaver', '启用片库屏保', '无操作一段时间后轮播片库剧照和时间',
          prefs.screensaverEnabled, (v) => onUpdatePrefs(prefs.copyWith(screensaverEnabled: v))),
        EvSettingsRow(title: '屏保等待时间', subtitle: '修改后立即生效',
          trailing: EvSegmentedControl<int>(
            value: _nearest(prefs.screensaverDelay.inMinutes > 0 ? prefs.screensaverDelay.inMinutes : 5, const [1, 3, 5, 10, 15]),
            onChanged: (m) => onUpdatePrefs(prefs.copyWith(screensaverDelay: Duration(minutes: m))),
            options: const [
              EvSegmentOption(key: Key('ev_screensaver_delay_1m'), value: 1, label: '1 分钟'),
              EvSegmentOption(key: Key('ev_screensaver_delay_3m'), value: 3, label: '3 分钟'),
              EvSegmentOption(key: Key('ev_screensaver_delay_5m'), value: 5, label: '5 分钟'),
              EvSegmentOption(key: Key('ev_screensaver_delay_10m'), value: 10, label: '10 分钟'),
              EvSegmentOption(key: Key('ev_screensaver_delay_15m'), value: 15, label: '15 分钟'),
            ])),
      ]),
    ]);
  }

  Widget _themeCard(EvTheme t, EvScale s, ThemeMode mode, String title, String sub) {
    final sel = prefs.theme == mode;
    return EvInteractive(
      key: Key('ev_theme_card_${mode.name}'), selected: sel, label: title,
      onTap: () => onUpdatePrefs(prefs.copyWith(theme: mode)),
      builder: (_, hovered, focused) => AnimatedSlide(
        offset: hovered ? const Offset(0, -0.015) : Offset.zero, duration: EvDurations.normal, curve: EvCurves.spring,
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(s.rem(0.875)),
            border: Border.all(color: sel ? t.ink : (focused ? t.focusColor : t.line), width: sel ? 2.0 : 1.0),
            boxShadow: sel ? [BoxShadow(color: t.bg, spreadRadius: 1)] : null),
          child: ClipRRect(borderRadius: BorderRadius.circular(s.rem(0.8)), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: s.rem(6.0), child: _swatch(s, mode)),
            Padding(padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.625), s.rem(0.75), 0),
              child: Text(title, style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: t.ink))),
            Padding(padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(0.125), s.rem(0.75), s.rem(0.75)),
              child: Text(sub, style: t.bodyStyle(s.font(0.8125), color: t.ink3, height: 1.4))),
          ])),
        ),
      ),
    );
  }

  Widget _swatch(EvScale s, ThemeMode mode) => switch (mode) {
    ThemeMode.cinema => DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFF0B0B0D),
        gradient: RadialGradient(center: Alignment(0.8, -1.0), radius: 1.1, colors: [Color(0xFF3A4A63), Color(0xFF0B0B0D)])),
      child: _bars(s, const Color.fromRGBO(255, 255, 255, 0.72), const Color.fromRGBO(255, 255, 255, 0.72))),
    ThemeMode.paper => DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFFFAF9F5), border: Border(bottom: BorderSide(color: Color(0xFFE8E6DC)))),
      child: Stack(fit: StackFit.expand, children: [
        _bars(s, const Color(0xFF141413), const Color(0xFFB5532F)),
        Positioned(right: s.rem(0.75), bottom: s.rem(0.5),
          child: EvIcon(EvIcons.navAnime, size: s.rem(3.0), color: const Color(0xFF141413), accentColor: const Color(0xFFD97757), forcePaper: true)),
      ])),
    ThemeMode.automatic => Stack(fit: StackFit.expand, children: [
      const Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: ColoredBox(color: Color(0xFFFAF9F5))), Expanded(child: ColoredBox(color: Color(0xFF0B0B0D)))]),
      Center(child: EvIcon(EvIcons.clock, size: s.rem(2.75), color: const Color(0xFFB5532F), accentColor: const Color(0xFFD97757), forcePaper: true)),
    ]),
  };

  Widget _bars(EvScale s, Color bar, Color pill) => Padding(
    padding: EdgeInsets.fromLTRB(s.rem(0.75), s.rem(2.4), s.rem(0.75), s.rem(0.75)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FractionallySizedBox(widthFactor: 0.52, child: Container(height: s.rem(0.55), decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(2)))),
      SizedBox(height: s.rem(0.45)),
      FractionallySizedBox(widthFactor: 0.58, child: Container(height: s.rem(0.32), decoration: BoxDecoration(color: bar.withValues(alpha: bar.a * 0.4), borderRadius: BorderRadius.circular(2)))),
      SizedBox(height: s.rem(0.42)),
      FractionallySizedBox(widthFactor: 0.28, child: Container(height: s.rem(0.68), decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(999)))),
    ]),
  );
}

/// 3. Zones management pane (`zones`).
class EvZonesSettingsPane extends StatelessWidget {
  const EvZonesSettingsPane({
    super.key, required this.zones, required this.tilesById, required this.facets,
    required this.onMoveZone, required this.onEditZone, required this.onAddZone, required this.onResetZones,
  });
  final List<ZonePreference> zones;
  final Map<String, ZoneTile> tilesById;
  final ZoneFacets? facets;
  final void Function(int index, int delta) onMoveZone;
  final ValueChanged<ZonePreference> onEditZone;
  final VoidCallback onAddZone, onResetZones;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '分区'),
      EvSettingsGroup(title: '顶栏和首页「片库」里的入口，按这里的顺序排列', children: [
        if (zones.isEmpty) const EvSettingsRow(title: '暂无分区', subtitle: '点击下方「添加分区」新建，或恢复默认片库分区'),
        for (var i = 0; i < zones.length; i++) () {
          final z = zones[i], c = t.zoneColor(z.colorSlot), tile = tilesById[z.id], desc = evZoneRuleDescription(z, facets: facets);
          return EvSettingsRow(
            key: Key('ev_zone_row_${z.id}'),
            leading: Container(width: s.rem(2.5), height: s.rem(2.5), padding: EdgeInsets.all(s.rem(0.5)),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(s.rem(0.75))),
              child: EvIcon(EvIcons.byKey(z.iconKey), size: s.rem(1.5), color: c, accentColor: c)),
            title: z.name, subtitle: tile != null ? '$desc · ${evFormatCount(tile.total)} ${tile.unit}' : desc,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              EvButton.ghost(key: Key('ev_zone_move_up_${z.id}'), small: true, round: true, tooltip: '上移',
                onPressed: i > 0 ? () => onMoveZone(i, -1) : null, child: EvChevronIcon(up: true, size: s.rem(1.0), color: t.ink)),
              SizedBox(width: s.rem(0.375)),
              EvButton.ghost(key: Key('ev_zone_move_down_${z.id}'), small: true, round: true, tooltip: '下移',
                onPressed: i < zones.length - 1 ? () => onMoveZone(i, 1) : null, child: EvChevronIcon(up: false, size: s.rem(1.0), color: t.ink)),
              SizedBox(width: s.rem(0.5)),
              EvButton.ghost(key: Key('ev_zone_edit_${z.id}'), small: true, icon: EvIcons.edit, label: '编辑', onPressed: () => onEditZone(z)),
            ]),
          );
        }(),
        EvInteractive(
          key: const Key('ev_zone_add'), label: '添加分区', onTap: onAddZone,
          builder: (_, hovered, _) => AnimatedContainer(
            duration: EvDurations.fast, curve: EvCurves.soft, constraints: BoxConstraints(minHeight: s.rem(3.5)),
            padding: EdgeInsets.symmetric(horizontal: s.rem(1.125), vertical: s.rem(0.75)), color: hovered ? t.fill2 : evTransparent,
            child: Row(children: [
              EvIcon(EvIcons.plus, size: s.rem(1.25), color: hovered ? t.ink : t.ink2),
              SizedBox(width: s.rem(0.75)),
              Text('添加分区', style: t.bodyStyle(s.font(1.0), fontWeight: FontWeight.w500, color: hovered ? t.ink : t.ink2)),
              SizedBox(width: s.rem(1.0)),
              Expanded(child: Text('按类型或画质 / 音轨筛出一组片子，自己起名、选图标和颜色',
                textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(0.875), color: t.ink3))),
            ]),
          ),
        ),
      ]),
      EvSettingsGroup(children: [
        EvSettingsRow(title: '恢复默认分区', subtitle: '回到服务器默认的片库入口顺序',
          trailing: EvButton.ghost(key: const Key('ev_zone_reset'), small: true, label: '恢复', onPressed: onResetZones)),
      ]),
    ]);
  }
}

/// 4. Playback pane (`play`).
class EvPlaySettingsPane extends StatelessWidget {
  const EvPlaySettingsPane({super.key, required this.prefs, required this.onUpdatePrefs});
  final LocalPreferences prefs;
  final ValueChanged<LocalPreferences> onUpdatePrefs;
  static const _mb64 = 64 * 1024 * 1024, _mb256 = 256 * 1024 * 1024, _gb1 = 1024 * 1024 * 1024;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '播放'),
      EvSettingsGroup(title: '版本', children: [
        EvSettingsRow(
          title: '默认版本',
          subtitle: '一部片有多个版本、又没手动选过时用哪个；在详情页播放键旁边选过的会记在那部片上',
          trailing: EvSegmentedControl<DefaultVersionRule>(
            value: prefs.defaultVersionRule,
            onChanged: (v) => onUpdatePrefs(prefs.copyWith(defaultVersionRule: v)),
            options: const [
              EvSegmentOption(
                key: Key('ev_vrule_bestQuality'),
                value: DefaultVersionRule.bestQuality,
                label: '画质最高',
              ),
              EvSegmentOption(
                key: Key('ev_vrule_lastSimilar'),
                value: DefaultVersionRule.lastSimilar,
                label: '上次选的同类',
              ),
              EvSegmentOption(
                key: Key('ev_vrule_smallestSize'),
                value: DefaultVersionRule.smallestSize,
                label: '体积最小',
              ),
            ],
          ),
        ),
        _toggleRow(
          'ev_toggle_warn_high_bitrate',
          '外网时',
          '不在家里的网络时，超过 40 Mbps 的版本先提示，不自动换',
          prefs.warnHighBitrateOnExternalNetwork,
          (v) => onUpdatePrefs(prefs.copyWith(warnHighBitrateOnExternalNetwork: v)),
        ),
      ]),
      EvSettingsGroup(title: '起播', children: [
        _toggleRow('ev_toggle_preresolve115', '115 起播预解析', '点播放前先解析好 115 地址，约 2 秒出画面',
          prefs.preResolve115, (v) => onUpdatePrefs(prefs.copyWith(preResolve115: v))),
        EvSettingsRow(title: '预读缓存', subtitle: '拖动进度条后更快续上',
          trailing: EvSegmentedControl<int>(value: _nearest(prefs.readAheadBytes, const [_mb64, _mb256, _gb1]),
            onChanged: (v) => onUpdatePrefs(prefs.copyWith(readAheadBytes: v)),
            options: const [
              EvSegmentOption(key: Key('ev_readahead_64mb'), value: _mb64, label: '64 MB'),
              EvSegmentOption(key: Key('ev_readahead_256mb'), value: _mb256, label: '256 MB'),
              EvSegmentOption(key: Key('ev_readahead_1gb'), value: _gb1, label: '1 GB'),
            ])),
        EvSettingsRow(
          title: '下载速度',
          subtitle: '在播放画面显示实时下载速度',
          trailing: EvSegmentedControl<DownloadSpeedDisplayMode>(
            value: prefs.downloadSpeedDisplay,
            onChanged: (v) => onUpdatePrefs(prefs.copyWith(downloadSpeedDisplay: v)),
            options: const [
              EvSegmentOption(
                key: Key('ev_speed_display_off'),
                value: DownloadSpeedDisplayMode.off,
                label: '关闭',
              ),
              EvSegmentOption(
                key: Key('ev_speed_display_buffering'),
                value: DownloadSpeedDisplayMode.bufferingOnly,
                label: '仅缓冲时',
              ),
              EvSegmentOption(
                key: Key('ev_speed_display_always'),
                value: DownloadSpeedDisplayMode.always,
                label: '始终显示',
              ),
            ],
          ),
        ),
      ]),
      EvSettingsGroup(title: '显示', children: [
        EvSettingsRow(
          title: '帧率匹配',
          subtitle: '全屏接外接显示器时按片源帧率切换刷新率，退出后自动恢复',
          trailing: EvSegmentedControl<FrameRateMode>(
            value: prefs.frameRateMode,
            onChanged: (v) => onUpdatePrefs(prefs.copyWith(frameRateMode: v)),
            options: const [
              EvSegmentOption(
                key: Key('ev_framerate_off'),
                value: FrameRateMode.off,
                label: '关闭',
              ),
              EvSegmentOption(
                key: Key('ev_framerate_auto'),
                value: FrameRateMode.auto,
                label: '自动',
              ),
              EvSegmentOption(
                key: Key('ev_framerate_only24p'),
                value: FrameRateMode.only24p,
                label: '仅 24p',
              ),
            ],
          ),
        ),
      ]),
      EvSettingsGroup(title: '默认音轨', children: [
        EvSettingsRow(
          title: '默认音轨语言',
          subtitle: prefs.audioLanguages.isEmpty
              ? '按影片自带默认音轨起播；点选下方语言可设优先顺序'
              : '优先 ${prefs.audioLanguages.map(audioLanguageLabel).join(' → ')}，无匹配时跟随影片默认',
          trailing: prefs.audioLanguages.isEmpty
              ? evValueText(t, s, '跟随影片默认')
              : EvButton.ghost(
                  key: const Key('ev_audio_lang_reset'),
                  small: true,
                  label: '跟随默认',
                  onPressed: () => onUpdatePrefs(prefs.copyWith(audioLanguages: const [])),
                ),
          bottom: Padding(
            padding: EdgeInsets.only(top: s.rem(0.75)),
            child: _LanguagePriorityEditor(
              keyPrefix: 'ev_audio_lang',
              languages: prefs.audioLanguages,
              options: defaultAudioLanguageOptions,
              labelFor: audioLanguageLabel,
              allowEmpty: true,
              emptyLabel: '跟随影片默认',
              onChanged: (next) => onUpdatePrefs(prefs.copyWith(audioLanguages: next)),
            ),
          ),
        ),
      ]),
      EvSettingsGroup(title: '进度', children: [
        EvSettingsRow(title: '回传 Emby', subtitle: '播放进度与已看状态自动同步到所有设备', trailing: evValueText(t, s, '自动同步')),
        EvSettingsRow(title: '看完判定', subtitle: '播放到片尾字幕前标为已看', trailing: evValueText(t, s, '90%')),
        _toggleRow('ev_toggle_autoplay_next', '片尾自动下一集', '片尾弹出下一集卡片，5 秒后自动连播',
          prefs.autoPlayNext, (v) => onUpdatePrefs(prefs.copyWith(autoPlayNext: v))),
      ]),
    ]);
  }
}

/// 4b. Downloads pane (`downloads`).
class EvDownloadsSettingsPane extends StatelessWidget {
  const EvDownloadsSettingsPane({
    super.key,
    required this.limitMb,
    required this.autoDeleteWatched,
    required this.onChangeLimitMb,
    required this.onToggleAutoDeleteWatched,
  });

  static const _gb20 = 20 * 1024;
  static const _gb40 = 40 * 1024;
  static const _gb80 = 80 * 1024;

  final int limitMb;
  final bool autoDeleteWatched;
  final ValueChanged<int> onChangeLimitMb;
  final ValueChanged<bool> onToggleAutoDeleteWatched;

  int _selectedLimit() {
    if (limitMb <= 0) return 0;
    return _nearest(limitMb, const [_gb20, _gb40, _gb80]);
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evPaneTitle(t, s, '下载'),
        EvSettingsGroup(
          title: '空间',
          children: [
            EvSettingsRow(
              title: '空间上限',
              subtitle: '超出后新任务排队',
              trailing: EvSegmentedControl<int>(
                value: _selectedLimit(),
                onChanged: onChangeLimitMb,
                options: const [
                  EvSegmentOption(
                    key: Key('ev_dl_limit_20gb'),
                    value: _gb20,
                    label: '20 GB',
                  ),
                  EvSegmentOption(
                    key: Key('ev_dl_limit_40gb'),
                    value: _gb40,
                    label: '40 GB',
                  ),
                  EvSegmentOption(
                    key: Key('ev_dl_limit_80gb'),
                    value: _gb80,
                    label: '80 GB',
                  ),
                  EvSegmentOption(
                    key: Key('ev_dl_limit_unlimited'),
                    value: 0,
                    label: '不限',
                  ),
                ],
              ),
            ),
            _toggleRow(
              'ev_toggle_dl_auto_delete',
              '看完自动删除',
              '看完次日自动清理',
              autoDeleteWatched,
              onToggleAutoDeleteWatched,
            ),
          ],
        ),
      ],
    );
  }
}

/// 5. Immersion pane (`immerse`).
class EvImmerseSettingsPane extends StatelessWidget {
  const EvImmerseSettingsPane({
    super.key,
    required this.prefs,
    required this.onUpdatePrefs,
    this.onImportBrowseBgm,
    this.onClearBrowseBgm,
  });
  final LocalPreferences prefs;
  final ValueChanged<LocalPreferences> onUpdatePrefs;
  final VoidCallback? onImportBrowseBgm;
  final VoidCallback? onClearBrowseBgm;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), trailer = prefs.detailTrailerDelay;
    final hasCustomBgm = prefs.browseBgmCustomPath?.trim().isNotEmpty == true;
    final customBgmName = prefs.browseBgmCustomName?.trim().isNotEmpty == true
        ? prefs.browseBgmCustomName!.trim()
        : '本地音频';
    final bgmEnabled = prefs.browseBgmMode != BrowseBgmMode.off;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '沉浸'),
      EvSettingsGroup(title: '浏览', children: [
        _toggleRow('ev_toggle_bg_video', '停留后播放背景视频', '卡片选中停留后，背景淡入这部片的静音视频；没有视频时剧照慢速推拉',
          prefs.backgroundVideo, (v) => onUpdatePrefs(prefs.copyWith(backgroundVideo: v))),
        EvSettingsRow(title: '停留时长',
          trailing: EvSegmentedControl<int>(value: _nearest(prefs.backgroundVideoDelay.inMilliseconds, const [1000, 1700, 2000]),
            onChanged: (ms) => onUpdatePrefs(prefs.copyWith(backgroundVideoDelay: Duration(milliseconds: ms))),
            options: const [
              EvSegmentOption(key: Key('ev_bg_delay_1000'), value: 1000, label: '1 秒'),
              EvSegmentOption(key: Key('ev_bg_delay_1700'), value: 1700, label: '1.7 秒'),
              EvSegmentOption(key: Key('ev_bg_delay_2000'), value: 2000, label: '2 秒'),
            ])),
        EvSettingsRow(
          title: '背景音乐',
          subtitle: '首页与分区页浏览时播放；选择电影主题曲时，若当前影片未配主题曲将自动回退预设音乐',
          trailing: EvSegmentedControl<BrowseBgmMode>(
            value: prefs.browseBgmMode,
            onChanged: (mode) => onUpdatePrefs(prefs.copyWith(browseBgmMode: mode)),
            options: const [
              EvSegmentOption(key: Key('ev_browse_bgm_off'), value: BrowseBgmMode.off, label: '关闭'),
              EvSegmentOption(key: Key('ev_browse_bgm_movie'), value: BrowseBgmMode.movieTheme, label: '电影主题曲'),
              EvSegmentOption(key: Key('ev_browse_bgm_preset'), value: BrowseBgmMode.preset, label: '预设 BGM'),
            ],
          ),
        ),
        if (bgmEnabled)
          EvSettingsRow(
            title: '预设 BGM',
            subtitle: hasCustomBgm
                ? '内置 2 首氛围轻音乐，已导入「$customBgmName」'
                : '内置 2 首氛围轻音乐，也支持导入本地音频',
            trailing: EvSegmentedControl<BrowseBgmPreset>(
              value: prefs.browseBgmPreset == BrowseBgmPreset.custom && !hasCustomBgm
                  ? BrowseBgmPreset.cinemaNight
                  : prefs.browseBgmPreset,
              onChanged: (preset) {
                if (preset == BrowseBgmPreset.custom && !hasCustomBgm) {
                  onImportBrowseBgm?.call();
                  return;
                }
                onUpdatePrefs(prefs.copyWith(browseBgmPreset: preset));
              },
              options: [
                const EvSegmentOption(key: Key('ev_bgm_preset_cinema'), value: BrowseBgmPreset.cinemaNight, label: '夜幕影院'),
                const EvSegmentOption(key: Key('ev_bgm_preset_warm'), value: BrowseBgmPreset.warmPaper, label: '午后暖光'),
                if (hasCustomBgm)
                  const EvSegmentOption(key: Key('ev_bgm_preset_custom'), value: BrowseBgmPreset.custom, label: '本地音频'),
              ],
            ),
          ),
        if (bgmEnabled)
          EvSettingsRow(
            title: '本地音频',
            subtitle: hasCustomBgm ? '当前已导入：$customBgmName' : '支持 MP3、M4A、WAV、FLAC、AAC 格式',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasCustomBgm && onClearBrowseBgm != null) ...[
                  EvButton.ghost(
                    key: const Key('ev_bgm_clear_custom_btn'),
                    small: true,
                    glass: false,
                    label: '移除',
                    onPressed: onClearBrowseBgm,
                  ),
                  SizedBox(width: s.rem(0.5)),
                ],
                EvButton.ghost(
                  key: const Key('ev_bgm_import_btn'),
                  small: true,
                  glass: false,
                  label: hasCustomBgm ? '重新导入…' : '导入本地音频…',
                  onPressed: onImportBrowseBgm,
                ),
              ],
            ),
          ),
        _toggleRow('ev_toggle_quicklook', '空格一瞥', '选中卡片按空格，弹出片段、画质与字幕情况',
          prefs.quickLook, (v) => onUpdatePrefs(prefs.copyWith(quickLook: v))),
      ]),
      EvSettingsGroup(title: '详情页', children: [
        EvSettingsRow(title: '停留后转入预告', subtitle: '详情页停留这么久，剧照换成静音预告片；没有预告的剧集改为播放一段正片',
          trailing: EvSegmentedControl<int>(value: (trailer == null || trailer <= Duration.zero) ? 0 : _nearest(trailer.inSeconds, const [8, 12, 20]),
            onChanged: (sec) => onUpdatePrefs(prefs.copyWith(detailTrailerDelay: sec == 0 ? null : Duration(seconds: sec))),
            options: const [
              EvSegmentOption(key: Key('ev_trailer_delay_0'), value: 0, label: '关闭'),
              EvSegmentOption(key: Key('ev_trailer_delay_8'), value: 8, label: '8 秒'),
              EvSegmentOption(key: Key('ev_trailer_delay_12'), value: 12, label: '12 秒'),
              EvSegmentOption(key: Key('ev_trailer_delay_20'), value: 20, label: '20 秒'),
            ])),
        _toggleRow('ev_toggle_theme_music', '主题曲', '进入详情页淡入主题曲，离开淡出',
          prefs.themeMusic, (v) => onUpdatePrefs(prefs.copyWith(themeMusic: v))),
        EvSettingsRow(title: '背景音乐与主题曲音量',
          trailing: EvSegmentedControl<double>(value: _nearest(prefs.themeVolume, const [0.2, 0.35, 0.6]),
            onChanged: (v) => onUpdatePrefs(prefs.copyWith(themeVolume: v)),
            options: const [
              EvSegmentOption(key: Key('ev_theme_vol_low'), value: 0.2, label: '低'),
              EvSegmentOption(key: Key('ev_theme_vol_mid'), value: 0.35, label: '中'),
              EvSegmentOption(key: Key('ev_theme_vol_high'), value: 0.6, label: '高'),
            ])),
        _toggleRow('ev_toggle_hide_overview', '未看剧集隐藏简介', '防剧透：停留在集卡上才展开',
          prefs.hideUnwatchedOverview, (v) => onUpdatePrefs(prefs.copyWith(hideUnwatchedOverview: v))),
      ]),
    ]);
  }
}

/// 6. Subtitles & NAS folder mapping pane (`subs`).
class EvSubtitlesSettingsPane extends StatefulWidget {
  const EvSubtitlesSettingsPane({
    super.key, required this.prefs, this.mediaStatus, required this.onUpdatePrefs, required this.onAuthorizeFolder, required this.onRecheckFolder,
  });
  final LocalPreferences prefs;
  final MediaFolderStatus? mediaStatus;
  final ValueChanged<LocalPreferences> onUpdatePrefs;
  final Future<void> Function(String embyRoot) onAuthorizeFolder;
  final Future<void> Function() onRecheckFolder;
  @override State<EvSubtitlesSettingsPane> createState() => _EvSubtitlesSettingsPaneState();
}

class _EvSubtitlesSettingsPaneState extends State<EvSubtitlesSettingsPane> {
  MediaFolderStatus get _folder => widget.mediaStatus ?? widget.prefs.mediaFolder;
  late final _rootCtrl = TextEditingController(text: _folder.embyRoot);
  bool _busy = false;
  @override void didUpdateWidget(EvSubtitlesSettingsPane old) {
    super.didUpdateWidget(old);
    final oldRoot = (old.mediaStatus ?? old.prefs.mediaFolder).embyRoot;
    final next = _folder.embyRoot;
    if (oldRoot != next && _rootCtrl.text != next) _rootCtrl.text = next;
  }
  @override void dispose() { _rootCtrl.dispose(); super.dispose(); }
  Future<void> _runBusy(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await fn(); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), prefs = widget.prefs, folder = _folder;
    final display = MediaFolderDisplay.fromStatus(folder);
    final fLabel = display.statusLabel;
    final fTone = switch (display.statusTone) {
      MediaFolderBadgeTone.ok => EvStatusTone.ok,
      MediaFolderBadgeTone.warn => EvStatusTone.warn,
      MediaFolderBadgeTone.error => EvStatusTone.error,
    };
    const sources = [
      (SubtitleSource.xunlei, '迅雷字幕', '无需密钥'), (SubtitleSource.assrt, '射手网 assrt', '需要 ASSRT_TOKEN'),
      (SubtitleSource.openSubtitles, 'OpenSubtitles', '需要 API Key'),
      (SubtitleSource.anime, '动画字幕组', '北宇治、SweetSub、Jimaku、Kitsunekko、ACG.RIP'),
    ];
    final langs = prefs.subtitleLanguages.isEmpty
        ? '未指定，仅跟随影片默认字幕'
        : prefs.subtitleLanguages.map(subtitleLanguageLabel).join(' → ');
    final autoModeDesc = switch (prefs.subtitleAutoMode) {
      SubtitleAutoMode.always => '起播与读取 NAS 字幕时，按下方首选语言自动打开字幕',
      SubtitleAutoMode.foreignOnly => '仅当播放音轨为外语时自动打开字幕，母语音轨保持关闭',
      SubtitleAutoMode.off => '起播时不自动打开字幕，仍可在播放器内手动选择',
    };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '字幕'),
      EvSettingsGroup(title: '偏好', children: [
        EvSettingsRow(
          title: '自动加载字幕',
          subtitle: autoModeDesc,
          trailing: EvSegmentedControl<SubtitleAutoMode>(
            value: prefs.subtitleAutoMode,
            onChanged: (v) => widget.onUpdatePrefs(prefs.copyWith(subtitleAutoMode: v)),
            options: const [
              EvSegmentOption(key: Key('ev_sub_auto_always'), value: SubtitleAutoMode.always, label: '自动匹配'),
              EvSegmentOption(key: Key('ev_sub_auto_foreignOnly'), value: SubtitleAutoMode.foreignOnly, label: '仅外语'),
              EvSegmentOption(key: Key('ev_sub_auto_off'), value: SubtitleAutoMode.off, label: '关闭'),
            ],
          ),
        ),
        EvSettingsRow(
          title: '首选语言',
          subtitle: '按顺序匹配内封、Emby 外挂与 NAS 字幕：$langs',
          bottom: Padding(
            padding: EdgeInsets.only(top: s.rem(0.75)),
            child: _LanguagePriorityEditor(
              keyPrefix: 'ev_sub_lang',
              languages: prefs.subtitleLanguages,
              options: defaultSubtitleLanguageOptions,
              labelFor: subtitleLanguageLabel,
              allowEmpty: false,
              onChanged: (next) => widget.onUpdatePrefs(prefs.copyWith(subtitleLanguages: next)),
            ),
          ),
        ),
      ]),
      EvSettingsGroup(title: '外语学习', children: [
        EvSettingsRow(
          title: '重点词表',
          subtitle: '查词和生词本只显示选中词表的考试标签；柯林斯星级、牛津 3000 和词频始终显示',
          bottom: Padding(
            padding: EdgeInsets.only(top: s.rem(0.625)),
            child: Wrap(spacing: s.rem(0.5), runSpacing: s.rem(0.5), children: [
              for (final tag in ExamTag.values)
                EvSettingsChip(
                  key: Key('ev_learning_focus_${tag.name}'),
                  label: tag.label,
                  selected: prefs.learningFocusTags.contains(tag),
                  onTap: () {
                    final next = {...prefs.learningFocusTags};
                    if (!next.remove(tag)) next.add(tag);
                    widget.onUpdatePrefs(prefs.copyWith(learningFocusTags: Set.unmodifiable(next)));
                  },
                ),
            ]),
          ),
        ),
        _toggleRow(
          'ev_toggle_learning_auto_save',
          '点词自动加入生词本',
          '点击或确认选词查释义时自动收藏到生词本',
          prefs.learningAutoSaveWord,
          (v) => widget.onUpdatePrefs(prefs.copyWith(learningAutoSaveWord: v)),
        ),
      ]),
      EvSettingsGroup(title: '在线检索来源', children: [
        for (final (src, title, sub) in sources)
          _toggleRow('ev_toggle_sub_${src.name}', title, sub, prefs.subtitleSources.contains(src), (v) {
            final next = {...prefs.subtitleSources};
            v ? next.add(src) : next.remove(src);
            widget.onUpdatePrefs(prefs.copyWith(subtitleSources: Set.unmodifiable(next)));
          }),
      ]),
      EvSettingsGroup(title: '保存位置', children: [
        EvSettingsRow(
          key: const Key('ev_subs_nas_row'),
          title: '写到 NAS 片子同目录',
          subtitle: display.settingsSubtitle,
          bottom: folder.reason?.isNotEmpty == true ? Padding(padding: EdgeInsets.only(top: s.rem(0.375)),
            child: Text(folder.reason!, style: t.bodyStyle(s.font(0.8125), color: fTone == EvStatusTone.error ? evDangerColor : const Color(0xFFE3A03C)))) : null,
          trailing: EvStatusIndicator(key: const Key('ev_subs_folder_status'), label: fLabel, tone: fTone),
        ),
        EvSettingsRow(
          key: const Key('ev_subs_mapping_row'),
          title: display.mappingTitle,
          subtitle: display.mappingSubtitle,
          bottom: Padding(
            padding: EdgeInsets.only(top: s.rem(0.625)),
            child: display.usesLocalFolderPicker
                ? Row(children: [
                    Expanded(child: EvSettingsTextField(key: const Key('ev_subs_emby_root_input'), controller: _rootCtrl, placeholder: '/mnt/media')),
                    SizedBox(width: s.rem(0.625)),
                    EvButton.primary(key: const Key('ev_subs_authorize_folder'), small: true, label: '授权目录',
                      onPressed: _busy ? null : () => _runBusy(() => widget.onAuthorizeFolder(_rootCtrl.text.trim().isEmpty ? '/mnt/media' : _rootCtrl.text.trim()))),
                    SizedBox(width: s.rem(0.5)),
                    EvButton.ghost(key: const Key('ev_subs_recheck_folder'), small: true, label: '重新检测', onPressed: _busy ? null : () => _runBusy(widget.onRecheckFolder)),
                  ])
                : Row(children: [
                    Expanded(
                      child: Text(
                        display.locationSummary,
                        key: const Key('ev_subs_smb_location'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyStyle(s.font(0.9375), color: t.ink2),
                      ),
                    ),
                    SizedBox(width: s.rem(0.625)),
                    EvButton.ghost(key: const Key('ev_subs_recheck_folder'), small: true, label: '重新检测', onPressed: _busy ? null : () => _runBusy(widget.onRecheckFolder)),
                  ]),
          ),
        ),
      ]),
    ]);
  }
}

/// 7. AI subtitles pane (`ai`).
class EvAiSettingsPane extends StatefulWidget {
  const EvAiSettingsPane({
    super.key, required this.prefs, required this.subtitlesAvailable, required this.usage,
    required this.loadingUsage, required this.jobs, required this.onUpdatePrefs,
    required this.onSaveTranslation, required this.onSaveBudget, required this.onCancelJob,
    required this.configuredSecrets, required this.loadingSecrets, required this.savingAddress, required this.onSaveSecret,
    required this.asrStatus, required this.asrBusy, required this.asrError,
    required this.onRefreshAsr, required this.onDownloadAsr, required this.onCancelAsr, required this.onDeleteAsr,
    this.translationTest,
    this.onTestTranslation,
    this.onClearTranslationTest,
  });
  final LocalPreferences prefs;
  final bool subtitlesAvailable, loadingUsage, loadingSecrets, savingAddress;
  final Set<SecretKind> configuredSecrets;
  final Future<String?> Function(SecretKind kind, String? value, String? editingOrigin) onSaveSecret;
  final AiUsage? usage;
  final List<SeasonJob> jobs;
  final Future<bool> Function(LocalPreferences) onUpdatePrefs;
  final Future<bool> Function(String address, String model) onSaveTranslation;
  final Future<bool> Function(String raw) onSaveBudget;
  final Future<void> Function(String jobId) onCancelJob;
  final SettingsAsrStatus? asrStatus;
  final bool asrBusy;
  final String? asrError;
  final VoidCallback onRefreshAsr, onDownloadAsr, onCancelAsr, onDeleteAsr;
  final TranslationTestState? translationTest;
  final Future<TranslationTestState?> Function(String address, String model)? onTestTranslation;
  final VoidCallback? onClearTranslationTest;
  @override State<EvAiSettingsPane> createState() => _EvAiSettingsPaneState();
}

class _EvAiSettingsPaneState extends State<EvAiSettingsPane> {
  static const _presets = [10000000, 30000000, 50000000, 100000000];
  late final _budgetCtrl = TextEditingController(text: _fmt(widget.prefs.monthlyBudgetMicros));
  late final _address = TextEditingController(text: widget.prefs.translationBaseUrl);
  late final _model = TextEditingController(text: widget.prefs.translationModel);
  final _addressFocus = FocusNode(debugLabel: 'ev_ai_translation_address_focus');
  final _modelFocus = FocusNode(debugLabel: 'ev_ai_translation_model_focus');
  String? _budgetError, _addressError, _modelError;
  bool _savedFlash = false;
  bool _savingTranslation = false;
  bool _pendingTranslation = false;
  String? _inFlightAddress, _inFlightModel;
  String? _lastSavedAddress, _lastSavedModel;
  Timer? _savedFlashTimer;
  String _fmt(int m) => m % 1000000 == 0 ? '${m ~/ 1000000}' : (m / 1000000.0).toStringAsFixed(2);

  String? _lastObservedAddress, _lastObservedModel;

  @override
  void initState() {
    super.initState();
    _lastObservedAddress = _address.text;
    _lastObservedModel = _model.text;
    _address.addListener(_onTranslationInputChanged);
    _model.addListener(_onTranslationInputChanged);
    _addressFocus.addListener(_onAddressFocusChange);
    _modelFocus.addListener(_onModelFocusChange);
  }

  void _onTranslationInputChanged() {
    final nextAddr = _address.text;
    final nextModel = _model.text;
    if (nextAddr == _lastObservedAddress && nextModel == _lastObservedModel) {
      return;
    }
    _lastObservedAddress = nextAddr;
    _lastObservedModel = nextModel;
    if (_addressError != null && parseTranslationBaseUrl(nextAddr.trim()) != null) {
      setState(() => _addressError = null);
    }
    if (_modelError != null && nextModel.trim().isNotEmpty) {
      setState(() => _modelError = null);
    }
    widget.onClearTranslationTest?.call();
  }

  void _onAddressFocusChange() {
    if (!_addressFocus.hasFocus) _onTranslationFieldBlur();
  }

  void _onModelFocusChange() {
    if (!_modelFocus.hasFocus) _onTranslationFieldBlur();
  }

  void _onTranslationFieldBlur() {
    final baselineAddress = _inFlightAddress ?? _lastSavedAddress ?? widget.prefs.translationBaseUrl;
    final baselineModel = _inFlightModel ?? _lastSavedModel ?? widget.prefs.translationModel;
    final changed = _address.text.trim() != baselineAddress || _model.text.trim() != baselineModel;
    if (changed) unawaited(_applyTranslation());
  }

  @override void didUpdateWidget(EvAiSettingsPane old) {
    super.didUpdateWidget(old);
    if (old.prefs.translationBaseUrl != widget.prefs.translationBaseUrl) {
      _lastSavedAddress = null;
      if (!_pendingTranslation &&
          !_addressFocus.hasFocus &&
          (_address.text.trim() == old.prefs.translationBaseUrl ||
              _address.text.trim() == widget.prefs.translationBaseUrl)) {
        _address.text = widget.prefs.translationBaseUrl;
      }
    }
    if (old.prefs.translationModel != widget.prefs.translationModel) {
      _lastSavedModel = null;
      if (!_pendingTranslation &&
          !_modelFocus.hasFocus &&
          (_model.text.trim() == old.prefs.translationModel ||
              _model.text.trim() == widget.prefs.translationModel)) {
        _model.text = widget.prefs.translationModel;
      }
    }
    if (old.prefs.monthlyBudgetMicros != widget.prefs.monthlyBudgetMicros) _budgetCtrl.text = _fmt(widget.prefs.monthlyBudgetMicros);
  }
  @override void dispose() {
    _savedFlashTimer?.cancel();
    _address.removeListener(_onTranslationInputChanged);
    _model.removeListener(_onTranslationInputChanged);
    _addressFocus
      ..removeListener(_onAddressFocusChange)
      ..dispose();
    _modelFocus
      ..removeListener(_onModelFocusChange)
      ..dispose();
    final address = _address.text.trim(), model = _model.text.trim();
    final baselineAddress = _inFlightAddress ?? _lastSavedAddress ?? widget.prefs.translationBaseUrl;
    final baselineModel = _inFlightModel ?? _lastSavedModel ?? widget.prefs.translationModel;
    if ((address != baselineAddress || model != baselineModel) &&
        parseTranslationBaseUrl(address) != null &&
        model.isNotEmpty) {
      final onSaveTranslation = widget.onSaveTranslation;
      unawaited(Future<void>.microtask(() => onSaveTranslation(address, model)));
    }
    _address.dispose();
    _model.dispose();
    _budgetCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyTranslation() async {
    if (_savingTranslation) {
      _pendingTranslation = true;
      return;
    }
    final address = _address.text.trim(), model = _model.text.trim();
    final valid = parseTranslationBaseUrl(address) != null;
    setState(() {
      _addressError = valid ? null : '请输入有效的翻译服务地址';
      _modelError = model.isEmpty ? '请输入翻译模型名称' : null;
    });
    if (!valid || model.isEmpty) return;
    final baselineAddress = _lastSavedAddress ?? widget.prefs.translationBaseUrl;
    final baselineModel = _lastSavedModel ?? widget.prefs.translationModel;
    if (address == baselineAddress && model == baselineModel) return;

    _savingTranslation = true;
    _inFlightAddress = address;
    _inFlightModel = model;
    if (_savedFlash) {
      _savedFlashTimer?.cancel();
      setState(() => _savedFlash = false);
    }
    final ok = await widget.onSaveTranslation(address, model);
    _savingTranslation = false;
    _inFlightAddress = null;
    _inFlightModel = null;
    if (ok) {
      _lastSavedAddress = address;
      _lastSavedModel = model;
    }
    if (!mounted) return;
    if (_pendingTranslation) {
      _pendingTranslation = false;
      final nextAddress = _address.text.trim(), nextModel = _model.text.trim();
      if (nextAddress != (_lastSavedAddress ?? widget.prefs.translationBaseUrl) ||
          nextModel != (_lastSavedModel ?? widget.prefs.translationModel)) {
        await _applyTranslation();
        return;
      }
    }
    if (ok) {
      _savedFlashTimer?.cancel();
      setState(() => _savedFlash = true);
      _savedFlashTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _savedFlash = false);
      });
    }
  }

  Future<void> _applyBudget() async {
    final raw = _budgetCtrl.text;
    final v = double.tryParse(raw.trim().replaceFirst(RegExp(r'^\$'), ''));
    if (v == null || !v.isFinite || v < 0 || v > 1000000) {
      setState(() => _budgetError = '请输入有效的美元金额');
      return;
    }
    setState(() => _budgetError = null);
    await widget.onSaveBudget(raw);
  }

  Future<void> _runTranslationTest() async {
    final address = _address.text.trim(), model = _model.text.trim();
    final valid = parseTranslationBaseUrl(address) != null;
    setState(() {
      _addressError = valid ? null : '请输入有效的翻译服务地址';
      _modelError = model.isEmpty ? '请输入翻译模型名称' : null;
    });
    if (!valid || model.isEmpty) return;
    await widget.onTestTranslation?.call(address, model);
  }

  void _pickSuggestedModel(String modelName) {
    _model.text = modelName;
    _lastObservedModel = modelName;
    setState(() => _modelError = null);
    widget.onClearTranslationTest?.call();
    unawaited(_applyTranslation());
    unawaited(_runTranslationTest());
  }

  Widget _buildTranslationTestRow(EvTheme t, EvScale s, LocalPreferences prefs) {
    final test = widget.translationTest;
    final phase = test?.phase;
    final testing = phase == TranslationTestPhase.testing;
    final hasKey = widget.configuredSecrets.contains(SecretKind.openAi);
    final dirty =
        _address.text.trim() != prefs.translationBaseUrl ||
        _model.text.trim() != prefs.translationModel;
    final canTest =
        !testing && hasKey && !widget.savingAddress && !widget.loadingSecrets && widget.onTestTranslation != null;

    final String subtitle;
    Color? subtitleColor;
    Widget? statusWidget;
    Widget? bottomWidget;

    switch (phase) {
      case TranslationTestPhase.testing:
        subtitle = '正在连接 ${test!.host}，用 ${test.model} 试译一句';
        statusWidget = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EvPulseDot(),
            SizedBox(width: s.rem(0.375)),
            const EvStatusIndicator(
              key: Key('ev_ai_test_status'),
              label: '测试中',
              tone: EvStatusTone.warn,
            ),
          ],
        );
      case TranslationTestPhase.ok:
        final sec = ((test!.elapsed?.inMilliseconds ?? 0) / 1000.0).toStringAsFixed(1);
        subtitle = '已连通 · ${test.model} 可用 · 用时 $sec 秒${dirty ? ' · 输入框里的改动还没保存' : ''}';
        statusWidget = const EvStatusIndicator(
          key: Key('ev_ai_test_status'),
          label: '可用',
          tone: EvStatusTone.ok,
        );
        bottomWidget = Container(
          key: const Key('ev_ai_test_sample'),
          margin: EdgeInsets.only(top: s.rem(0.625)),
          padding: EdgeInsets.symmetric(horizontal: s.rem(0.875), vertical: s.rem(0.625)),
          decoration: BoxDecoration(
            color: t.isPaper ? const Color(0xFFF3F1EA) : t.fill2,
            borderRadius: BorderRadius.circular(s.rem(0.625)),
            border: Border.all(color: t.line, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                test.sampleSource,
                style: t.bodyStyle(s.font(0.875), color: t.ink3),
              ),
              SizedBox(height: s.rem(0.25)),
              Text(
                test.sampleTranslation ?? '',
                style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w500, color: t.ink),
              ),
            ],
          ),
        );
      case TranslationTestPhase.unreachable:
        subtitle = '${test!.host} 10 秒没有回应：检查地址、端口和网络${test.detail != null ? '（${test.detail}）' : ''}';
        subtitleColor = evDangerColor;
        statusWidget = const EvStatusIndicator(
          key: Key('ev_ai_test_status'),
          label: '连不上',
          tone: EvStatusTone.error,
        );
      case TranslationTestPhase.unauthorized:
        subtitle = '接口返回 401：重新填写翻译密钥';
        subtitleColor = evDangerColor;
        statusWidget = const EvStatusIndicator(
          key: Key('ev_ai_test_status'),
          label: '密钥无效',
          tone: EvStatusTone.error,
        );
      case TranslationTestPhase.modelNotFound:
        subtitle = test!.availableModels.isNotEmpty
            ? '这个接口里没有 ${test.model}，点一个换上：'
            : '这个接口里没有 ${test.model}，请检查模型名称';
        subtitleColor = evDangerColor;
        statusWidget = const EvStatusIndicator(
          key: Key('ev_ai_test_status'),
          label: '没有这个模型',
          tone: EvStatusTone.error,
        );
        if (test.availableModels.isNotEmpty) {
          bottomWidget = Padding(
            key: const Key('ev_ai_test_models'),
            padding: EdgeInsets.only(top: s.rem(0.625)),
            child: Wrap(
              spacing: s.rem(0.5),
              runSpacing: s.rem(0.5),
              children: [
                for (final m in test.availableModels)
                  EvSettingsChip(
                    key: Key('ev_ai_test_model_$m'),
                    label: m,
                    onTap: () => _pickSuggestedModel(m),
                  ),
              ],
            ),
          );
        }
      case null:
        subtitle = !hasKey
            ? '先填写翻译密钥'
            : '连一次接口并试译一句，确认地址、模型和密钥都对${dirty ? '（测的是输入框里还没保存的值）' : ''}';
    }

    return EvSettingsRow(
      key: const Key('ev_ai_translation_test_row'),
      title: '连接测试',
      subtitle: subtitle,
      subtitleColor: subtitleColor,
      bottom: bottomWidget,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (statusWidget != null) ...[
            statusWidget,
            SizedBox(width: s.rem(0.75)),
          ],
          EvButton.ghost(
            key: const Key('ev_ai_translation_test_btn'),
            small: true,
            label: testing ? '测试中…' : phase != null ? '重新测试' : '测试',
            onPressed: canTest ? () => unawaited(_runTranslationTest()) : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context), prefs = widget.prefs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, 'AI 字幕'),
      EvSettingsGroup(title: '本机听写', children: [
        _AsrModelRow(
          status: widget.asrStatus,
          busy: widget.asrBusy,
          error: widget.asrError,
          onRefresh: widget.onRefreshAsr,
          onDownload: widget.onDownloadAsr,
          onCancel: widget.onCancelAsr,
          onDelete: widget.onDeleteAsr,
        ),
        EvSettingsRow(title: '校正时间轴', subtitle: '本机音频对白匹配，计算偏移与漂移，不额外调用接口', trailing: evValueText(t, s, '本机自动')),
      ]),
      ListenableBuilder(listenable: Listenable.merge([_address, _model]), builder: (_, _) {
        final addressChanged = _address.text.trim() != prefs.translationBaseUrl;
        final origin = parseTranslationBaseUrl(prefs.translationBaseUrl)?.origin;
        final savedColor = t.isPaper ? const Color(0xFF4A7C59) : const Color(0xFF5FD3A6);
        return _SecretGroup(title: '翻译服务', items: const [_translationKey], origin: origin,
          keyNotice: widget.savingAddress ? '正在保存地址' : addressChanged || origin == null ? '请先保存地址' : null,
          configuredSecrets: widget.configuredSecrets, loadingSecrets: widget.loadingSecrets, onSaveSecret: widget.onSaveSecret,
          suffix: [_buildTranslationTestRow(t, s, prefs)],
          prefix: [
            EvSettingsRow(
              title: '接口地址',
              subtitle: _addressError ?? '兼容 OpenAI 的服务地址',
              subtitleColor: _addressError == null ? null : evDangerColor,
              trailing: SizedBox(
                width: s.rem(21.0),
                child: EvSettingsTextField(
                  key: const Key('ev_ai_translation_address'),
                  controller: _address,
                  focusNode: _addressFocus,
                  keyboardType: TextInputType.url,
                  onSubmitted: (_) => unawaited(_applyTranslation()),
                ),
              ),
            ),
            EvSettingsRow(
              title: '翻译模型',
              subtitle: _modelError ?? '用于双语字幕翻译与语境精讲的模型名称',
              subtitleColor: _modelError == null ? null : evDangerColor,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_savedFlash) ...[
                    Text(
                      '✓ 已保存',
                      key: const Key('ev_ai_translation_saved_flash'),
                      style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w600, color: savedColor),
                    ),
                    SizedBox(width: s.rem(0.75)),
                  ],
                  SizedBox(
                    width: s.rem(21.0),
                    child: EvSettingsTextField(
                      key: const Key('ev_ai_translation_model'),
                      controller: _model,
                      focusNode: _modelFocus,
                      onSubmitted: (_) => unawaited(_applyTranslation()),
                    ),
                  ),
                ],
              ),
            ),
          ]);
      }),
      EvSettingsGroup(title: '每月预算', children: [
        EvSettingsRow(title: '预算上限', subtitle: '本月累计达到预算后不再开新任务，进行中的集做完为止',
          trailing: EvSegmentedControl<int>(
            value: _presets.contains(prefs.monthlyBudgetMicros) ? prefs.monthlyBudgetMicros : null,
            options: [for (final p in _presets) EvSegmentOption(key: Key('ev_ai_budget_${p ~/ 1000000}'), value: p, label: evFormatMicros(p, trimZeroCents: true))],
            onChanged: (v) { setState(() => _budgetError = null); unawaited(widget.onUpdatePrefs(prefs.copyWith(monthlyBudgetMicros: v))); },
          )),
        EvSettingsRow(title: '自定义金额（美元）', subtitle: _budgetError, subtitleColor: _budgetError != null ? evDangerColor : null,
          trailing: SizedBox(width: s.rem(13.0), child: Row(children: [
            Expanded(child: EvSettingsTextField(key: const Key('ev_ai_budget_input'), controller: _budgetCtrl,
              placeholder: '30', keyboardType: const TextInputType.numberWithOptions(decimal: true), onSubmitted: (_) => _applyBudget())),
            SizedBox(width: s.rem(0.5)),
            EvButton.ghost(key: const Key('ev_ai_budget_apply'), small: true, label: '应用', onPressed: _applyBudget),
          ]))),
      ]),
      EvSettingsGroup(title: '本月用量', children: [_usageRow()]),
      EvSettingsGroup(title: '批量队列', children: _jobRows(s)),
    ]);
  }

  Widget _usageRow() {
    if (!widget.subtitlesAvailable) {
      return const EvSettingsRow(key: Key('ev_ai_subtitles_disabled'), title: 'AI 字幕服务未启用', subtitle: '当前会话尚未接入字幕服务，登录后可查看本月用量与批量任务');
    }
    if (widget.loadingUsage && widget.usage == null) return const EvSettingsRow(title: '正在读取本月用量…');
    final u = widget.usage, budget = u?.budgetMicros ?? widget.prefs.monthlyBudgetMicros, used = u?.usedMicros;
    final ratio = (used != null && budget > 0) ? used / budget : 0.0;
    final (stLabel, stTone) = switch (u?.state ?? AiUsageState.unavailable) {
      AiUsageState.available => ('已同步', EvStatusTone.ok),
      AiUsageState.localOnly => ('仅本机记录', EvStatusTone.warn),
      AiUsageState.unavailable => ('暂不可用', EvStatusTone.warn),
    };
    final parts = [
      if (u != null && u.month.isNotEmpty) u.month, '本月生成 ${u?.completedEpisodes ?? 0} 集',
      if (u?.averageEpisodeMicros != null) '平均每集 ${evFormatMicros(u!.averageEpisodeMicros!)}',
      if (!isSubtitleTranslationMetered(widget.prefs)) '当前翻译服务未计费',
      if ((u?.unmeteredCalls ?? 0) > 0) '${u!.unmeteredCalls} 次翻译未计费',
      if (u?.reason?.isNotEmpty == true) u!.reason!,
    ];
    return EvSettingsRow(
      key: const Key('ev_ai_usage_row'), title: '${used != null ? evFormatMicros(used) : '—'} / ${evFormatMicros(budget, trimZeroCents: true)}',
      subtitle: parts.join(' · '), bottom: EvMeterBar(progress: ratio, exceeded: ratio >= 1.0),
      trailing: EvStatusIndicator(label: stLabel, tone: stTone),
    );
  }

  List<Widget> _jobRows(EvScale s) {
    if (!widget.subtitlesAvailable) return const [EvSettingsRow(title: '未启用批量队列', subtitle: '接入字幕服务后，整季生成任务会显示在这里')];
    if (widget.jobs.isEmpty) return const [EvSettingsRow(key: Key('ev_ai_jobs_empty'), title: '当前没有批量任务', subtitle: '在剧集详情页点击「AI 中字」可整季排队生成')];
    return [for (final job in widget.jobs) () {
      final active = job.episodes.where((e) => e.state == EpisodeJobState.reading || e.state == EpisodeJobState.transcribing || e.state == EpisodeJobState.translating).firstOrNull;
      final status = active != null
          ? '${switch (active.state) { EpisodeJobState.reading => '正在读取', EpisodeJobState.transcribing => '正在听写', EpisodeJobState.translating => '正在翻译', _ => '正在处理' }}${active.episodeNumber != null ? '第 ${active.episodeNumber} 集' : active.name}'
          : job.failure?.reason ?? (job.episodes.any((e) => e.state == EpisodeJobState.queued) ? '排队中' : '已完成');
      return EvSettingsRow(
        key: Key('ev_ai_job_${job.id}'), title: job.seasonName, subtitle: '已完成 ${job.completedCount} / ${job.total} 集 · $status',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (active != null) ...[const EvPulseDot(), SizedBox(width: s.rem(0.75))],
          EvButton.ghost(key: Key('ev_ai_cancel_job_${job.id}'), small: true, label: '取消', onPressed: () => unawaited(widget.onCancelJob(job.id))),
        ]),
      );
    }()];
  }
}

class _AsrModelRow extends StatelessWidget {
  const _AsrModelRow({
    required this.status,
    required this.busy,
    required this.error,
    required this.onRefresh,
    required this.onDownload,
    required this.onCancel,
    required this.onDelete,
  });

  final SettingsAsrStatus? status;
  final bool busy;
  final String? error;
  final VoidCallback onRefresh, onDownload, onCancel, onDelete;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    final phase = status?.phase;
    final received = status?.receivedBytes ?? 0, total = status?.totalBytes ?? 0;
    final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
    const mb = 1000 * 1000;
    final size = total > 0 ? '${(total / mb).round()} MB' : '约 574 MB';
    final downloading = phase == SettingsAsrPhase.downloading;
    final paused = phase == SettingsAsrPhase.notDownloaded && received > 0;
    final label = switch (phase) {
      SettingsAsrPhase.downloading => '下载中 ${(progress * 100).round()}%',
      SettingsAsrPhase.ready => '已就绪',
      SettingsAsrPhase.failed => '下载失败',
      SettingsAsrPhase.notDownloaded => paused ? '已暂停' : '未下载',
      null => error == null ? '读取中' : '暂不可用',
    };
    final (actionLabel, action) = switch (phase) {
      SettingsAsrPhase.downloading => ('取消下载', onCancel),
      SettingsAsrPhase.ready => ('删除模型', onDelete),
      SettingsAsrPhase.failed => ('重新下载', onDownload),
      SettingsAsrPhase.notDownloaded => (paused ? '继续下载' : '下载模型', onDownload),
      null => ('重试', onRefresh),
    };
    final detail = error ?? status?.error;
    return EvSettingsRow(
      title: 'Whisper large-v3-turbo',
      subtitle: ['Q5_0', downloading || paused ? '${(received / mb).floor()} / $size' : size,
        '本机听写免费', ?detail].join(' · '),
      bottom: downloading ? EvMeterBar(progress: progress) : null,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        EvStatusIndicator(label: label, tone: phase == SettingsAsrPhase.ready ? EvStatusTone.ok
          : detail != null ? EvStatusTone.error : EvStatusTone.warn),
        if (phase != null || error != null) ...[
          SizedBox(width: s.rem(0.75)),
          EvButton.ghost(small: true, label: actionLabel, onPressed: busy ? null : action),
        ],
        if (paused || (phase == SettingsAsrPhase.failed && received > 0)) ...[
          SizedBox(width: s.rem(0.375)),
          EvButton.ghost(small: true, label: '删除模型', onPressed: busy ? null : onDelete),
        ],
      ]),
    );
  }
}

/// 8. Video enhancement pane (`video`).
class EvVideoSettingsPane extends StatelessWidget {
  const EvVideoSettingsPane({super.key, required this.prefs, required this.onUpdatePrefs});
  final LocalPreferences prefs;
  final ValueChanged<LocalPreferences> onUpdatePrefs;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      evPaneTitle(t, s, '画面增强'),
      EvSettingsGroup(title: 'Anime4K', children: [
        _toggleRow('ev_toggle_anime4k_anime', '番剧库自动开启', '仅 Mac；1080p 放大到 4K 输出',
          prefs.anime4kForAnime, (v) => onUpdatePrefs(prefs.copyWith(anime4kForAnime: v))),
        EvSettingsRow(title: '档位', subtitle: 'M1 Pro 实测轻量档每帧 9 ms，更高档位会掉帧',
          trailing: EvSegmentedControl<String>(value: 'lite', onChanged: (_) {}, options: const [
            EvSegmentOption(value: 'lite', label: '轻量'),
            EvSegmentOption(value: 'std', label: '标准', enabled: false),
            EvSegmentOption(value: 'high', label: '高', enabled: false),
          ])),
        _toggleRow('ev_toggle_anime4k_other', '其他片库', '真人影像不建议开启',
          prefs.anime4kForOther, (v) => onUpdatePrefs(prefs.copyWith(anime4kForOther: v))),
      ]),
    ]);
  }
}

/// 9. Keychain secrets pane (`keys`).
class EvKeysSettingsPane extends StatelessWidget {
  const EvKeysSettingsPane({super.key, required this.configuredSecrets, required this.loadingSecrets, required this.onSaveSecret,
    required this.origin, required this.savingAddress});
  final String? origin;
  final bool savingAddress;
  final Set<SecretKind> configuredSecrets;
  final bool loadingSecrets;
  final Future<String?> Function(SecretKind kind, String? value, String? editingOrigin) onSaveSecret;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    evPaneTitle(EvTheme.of(context), EvScale.of(context), '密钥'),
    _SecretGroup(title: '存在本机钥匙串', origin: origin, keyNotice: savingAddress ? '正在保存地址' : origin == null ? '请先保存地址' : null,
      configuredSecrets: configuredSecrets, loadingSecrets: loadingSecrets, onSaveSecret: onSaveSecret,
      items: const [_translationKey, (SecretKind.assrt, '射手网 assrt', '字幕检索'), (SecretKind.openSubtitles, 'OpenSubtitles', '字幕检索')]),
  ]);
}

const _translationKey = (SecretKind.openAi, '翻译密钥', '仅存本机钥匙串');

class _SecretGroup extends StatefulWidget {
  const _SecretGroup({required this.title, this.prefix = const [], this.suffix = const [], required this.items, required this.origin, this.keyNotice,
    required this.configuredSecrets, required this.loadingSecrets, required this.onSaveSecret});
  final String title;
  final List<Widget> prefix;
  final List<Widget> suffix;
  final List<(SecretKind, String, String)> items;
  final String? origin, keyNotice;
  final Set<SecretKind> configuredSecrets;
  final bool loadingSecrets;
  final Future<String?> Function(SecretKind kind, String? value, String? editingOrigin) onSaveSecret;
  @override State<_SecretGroup> createState() => _SecretGroupState();
}

class _SecretGroupState extends State<_SecretGroup> {
  SecretKind? _editing;
  final _ctrl = TextEditingController();
  bool _saving = false;
  String? _error;
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override void didUpdateWidget(_SecretGroup old) {
    super.didUpdateWidget(old);
    if (_editing == SecretKind.openAi && (old.origin != widget.origin || widget.keyNotice != null)) {
      _ctrl.clear();
      _editing = null;
      _error = null;
    }
  }

  Future<void> _commit(SecretKind kind, String? value) async {
    if (_saving || _editing != kind || (value != null && value.isEmpty)) return;
    setState(() { _saving = true; _error = null; });
    final err = await widget.onSaveSecret(kind, value, widget.origin);
    if (!mounted) return;
    if (err == null) {
      _ctrl.clear();
      setState(() { _editing = null; _saving = false; });
    } else if (_editing == kind) {
      setState(() {
        _saving = false;
        _error = err.contains('重试') ? err : '$err请重试。';
      });
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return EvSettingsGroup(title: widget.title, children: [
        ...widget.prefix,
        for (final (kind, title, sub) in widget.items) () {
          final notice = kind == SecretKind.openAi ? widget.keyNotice : null;
          final ok = notice == null && widget.configuredSecrets.contains(kind);
          final error = _editing == kind ? _error : null;
          return EvSettingsRow(
            key: Key('ev_secret_row_${kind.name}'), title: title, subtitle: error ?? sub, subtitleColor: error == null ? null : evDangerColor,
            bottom: _editing == kind ? Padding(padding: EdgeInsets.only(top: s.rem(0.625)), child: Row(children: [
              Expanded(child: EvSettingsTextField(key: Key('ev_secret_input_${kind.name}'), controller: _ctrl, obscureText: true,
                placeholder: '输入密钥（仅存本机钥匙串）', onSubmitted: (_) => _commit(kind, _ctrl.text.trim()))),
              SizedBox(width: s.rem(0.5)),
              EvButton.primary(key: Key('ev_secret_save_${kind.name}'), small: true, label: '保存', onPressed: _saving ? null : () => _commit(kind, _ctrl.text.trim())),
              if (ok) ...[
                SizedBox(width: s.rem(0.375)),
                EvButton.ghost(key: Key('ev_secret_clear_${kind.name}'), small: true, onPressed: _saving ? null : () => _commit(kind, null),
                  child: Text('清除', style: t.bodyStyle(s.font(0.9375), fontWeight: FontWeight.w600, color: evDangerColor))),
              ],
              SizedBox(width: s.rem(0.375)),
              EvButton.ghost(small: true, label: '取消', onPressed: _saving ? null : () { _ctrl.clear(); setState(() => _editing = null); }),
            ])) : null,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              EvStatusIndicator(key: Key('ev_secret_status_${kind.name}'),
                label: notice ?? (widget.loadingSecrets ? '检测中' : ok ? '已设置' : '缺少'), tone: ok && !widget.loadingSecrets ? EvStatusTone.ok : EvStatusTone.warn),
              SizedBox(width: s.rem(0.75)),
              EvButton.ghost(key: Key('ev_secret_edit_${kind.name}'), small: true, label: ok ? '更新' : '填写',
                onPressed: _saving || widget.loadingSecrets || notice != null ? null : () => setState(() {
                  _ctrl.clear(); _error = null; _editing = _editing == kind ? null : kind;
                })),
            ]),
          );
        }(),
        ...widget.suffix,
    ]);
  }
}

/// 11. About pane (`about`) mirroring `paneAbout` in `.spec/mockups/proto.js`.
class EvAboutSettingsPane extends StatefulWidget {
  const EvAboutSettingsPane({
    super.key,
    required this.logic,
    this.onExportDiagnostics,
    this.onOpenSourceUrl,
  });

  final SettingsLogic logic;

  /// Optional override for exporting sanitized diagnostic logs (used by tests or
  /// custom hosts). When null, delegates to [SettingsLogic.exportDiagnostics].
  final Future<String?> Function()? onExportDiagnostics;

  /// Optional override for opening the source repository URL.
  final Future<void> Function(Uri uri)? onOpenSourceUrl;

  @override
  State<EvAboutSettingsPane> createState() => _EvAboutSettingsPaneState();
}

class _EvAboutSettingsPaneState extends State<EvAboutSettingsPane> {
  bool _customExporting = false;
  String? _localMessage;
  bool _localIsError = false;

  Future<void> _handleExport() async {
    if (widget.logic.state.exporting || _customExporting) return;
    setState(() {
      _localMessage = null;
      _localIsError = false;
    });
    if (widget.onExportDiagnostics != null) {
      setState(() => _customExporting = true);
      try {
        final msg = await widget.onExportDiagnostics!();
        if (!mounted) return;
        if (msg != null) {
          setState(() {
            _localMessage = msg;
            _localIsError = false;
          });
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _localMessage = e is EmbyViewFailure ? e.reason : '导出诊断日志失败，请重试。';
          _localIsError = true;
        });
      } finally {
        if (mounted) setState(() => _customExporting = false);
      }
      return;
    }
    await widget.logic.exportDiagnostics();
  }

  Future<void> _handleOpenSource(String sourceRepoUrl) async {
    final uri = Uri.parse(sourceRepoUrl);
    if (widget.onOpenSourceUrl != null) {
      await widget.onOpenSourceUrl!(uri);
      return;
    }
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _localMessage = '无法打开浏览器，请手动访问 $sourceRepoUrl';
        _localIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    return ListenableBuilder(
      listenable: widget.logic,
      builder: (_, _) {
        final state = widget.logic.state;
        final info = state.buildInfo;
        final status = state.asrStatus;
        final phase = status?.phase;
        final received = status?.receivedBytes ?? 0;
        final total = status?.totalBytes ?? 0;
        final pct = total > 0 ? ((received / total).clamp(0.0, 1.0) * 100).round() : 0;
        final modelSizeLabel = total > 0 ? '${(total / 1000000).round()} MB' : '574 MB';
        final (asrLabel, asrTone) = switch (phase) {
          SettingsAsrPhase.ready => ('已下载', EvStatusTone.ok),
          SettingsAsrPhase.downloading => ('下载中 $pct%', EvStatusTone.warn),
          SettingsAsrPhase.failed => ('下载失败', EvStatusTone.error),
          SettingsAsrPhase.notDownloaded => (received > 0 ? '已暂停' : '未下载', EvStatusTone.warn),
          null => (state.asrError != null ? '未下载' : '检测中', EvStatusTone.warn),
        };
        final exporting = state.exporting || _customExporting;
        final exportMessage = _localMessage ??
            (state.error ?? (state.diagnostics != null ? state.notice : null));
        final exportIsError = _localMessage != null ? _localIsError : state.error != null;

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: EdgeInsets.only(top: s.rem(0.5), bottom: s.rem(2.0)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EvAppIcon(key: const Key('ev_about_app_icon'), size: s.rem(9.0)),
                SizedBox(height: s.rem(0.25)),
                Text('EmbyView', style: t.displayStyle(s.font(2.25))),
                SizedBox(height: s.rem(0.25)),
                Text(
                  info.formattedVersion,
                  key: const Key('ev_about_version'),
                  style: t.bodyStyle(s.font(1.0), color: t.ink3)
                      .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                SizedBox(height: s.rem(1.25)),
                Wrap(
                  spacing: s.rem(0.625),
                  runSpacing: s.rem(0.5),
                  alignment: WrapAlignment.center,
                  children: [
                    EvButton.ghost(
                      key: const Key('ev_about_export_logs'),
                      small: true,
                      icon: EvIcons.download,
                      label: exporting ? '正在导出…' : '导出诊断日志…',
                      onPressed: exporting ? null : () => unawaited(_handleExport()),
                    ),
                    EvButton.ghost(
                      key: const Key('ev_about_source_code'),
                      small: true,
                      icon: EvIcons.globe,
                      label: '源代码',
                      onPressed: () => unawaited(_handleOpenSource(info.sourceRepoUrl)),
                    ),
                  ],
                ),
                if (exportMessage != null) ...[
                  SizedBox(height: s.rem(0.75)),
                  Text(
                    exportMessage,
                    key: const Key('ev_about_export_feedback'),
                    textAlign: TextAlign.center,
                    style: t.bodyStyle(
                      s.font(0.875),
                      color: exportIsError ? evDangerColor : t.ink3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          EvSettingsGroup(children: [
            EvSettingsRow(
              title: '基于 ${info.upstreamBase}',
              subtitle: '按 ${info.license} 开源，改过的源代码同样公开',
              trailing: evValueText(t, s, info.license),
            ),
            const EvSettingsRow(
              title: '播放引擎',
              subtitle: 'AetherEngine · Anime4K',
              trailing: EvStatusIndicator(
                key: Key('ev_about_engine_status'),
                label: '就绪',
                tone: EvStatusTone.ok,
              ),
            ),
            EvSettingsRow(
              title: '本机听写模型',
              subtitle: 'whisper large-v3-turbo · $modelSizeLabel',
              trailing: EvStatusIndicator(
                key: const Key('ev_about_asr_status'),
                label: asrLabel,
                tone: asrTone,
              ),
            ),
            EvSettingsRow(
              title: '诊断日志',
              subtitle: '最近 7 天的连接、起播和字幕记录；导出时去掉密码、密钥和服务器地址',
              trailing: Text(
                state.formattedLogSize,
                key: const Key('ev_about_log_size'),
                style: t.bodyStyle(s.font(0.9375), color: t.ink3)
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            const EvSettingsRow(
              key: Key('ev_about_spec_logos_attribution'),
              title: '规格标志署名',
              subtitle: 'HDR10+ 标志依 CC BY-SA 4.0 许可使用（Samsung）；Dolby Vision 与 Dolby Atmos 标志属公有领域',
            ),
          ]),
        ]);
      },
    );
  }
}

class _EvDragHandle extends StatefulWidget {
  const _EvDragHandle({super.key, required this.enabled});
  final bool enabled;

  @override
  State<_EvDragHandle> createState() => _EvDragHandleState();
}

class _EvDragHandleState extends State<_EvDragHandle> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final color = widget.enabled ? (_hovered ? t.ink2 : t.ink4) : t.ink4.withValues(alpha: t.ink4.a * 0.45);
    return Semantics(
      label: '拖动调整顺序',
      enabled: widget.enabled,
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.grab : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ColoredBox(
          color: evTransparent,
          child: SizedBox(
            width: s.rem(1.375),
            height: s.rem(2.25),
            child: Center(
              child: CustomPaint(
                size: Size(s.rem(0.625), s.rem(1.0)),
                painter: _EvDragGripPainter(color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvDragGripPainter extends CustomPainter {
  const _EvDragGripPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final r = (size.width * 0.14).clamp(1.0, 2.0);
    final xs = [size.width * 0.28, size.width * 0.72];
    final ys = [size.height * 0.2, size.height * 0.5, size.height * 0.8];
    for (final y in ys) {
      for (final x in xs) {
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_EvDragGripPainter old) => old.color != color;
}
