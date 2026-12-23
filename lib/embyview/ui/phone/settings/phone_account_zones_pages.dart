import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide ConnectionState;

import '../../../contracts/accounts.dart';
import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';
import 'phone_settings_subpages.dart';

String _formatTechLabel(TechFilter tech) => switch (tech) {
  TechFilter.uhd4k => '4K',
  TechFilter.dolbyVision => '杜比视界',
  TechFilter.hdr => 'HDR',
  TechFilter.surround51 => '5.1',
};

String _formatZoneRuleDesc(ZonePreference z, {ZoneFacets? facets}) =>
    switch (z.rule) {
      LibraryZoneRule(:final libraryId) =>
        '片库「${facets?.libraries.where((o) => o.value == libraryId).firstOrNull?.label ?? (z.name.isNotEmpty ? z.name : libraryId)}」',
      GenreZoneRule(:final genreId) =>
        '类型「${facets?.genres.where((o) => o.value == genreId).firstOrNull?.label ?? genreId}」',
      TechnologyZoneRule(:final technology) =>
        '画质 / 音轨「${facets?.technologies.where((o) => o.value == technology).firstOrNull?.label ?? _formatTechLabel(technology)}」',
    };

String _formatCount(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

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

class _PhoneAccountZonesScaffold extends StatefulWidget {
  const _PhoneAccountZonesScaffold({
    super.key,
    required this.title,
    required this.children,
    this.onBack,
    this.overlay,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onBack;
  final Widget? overlay;

  @override
  State<_PhoneAccountZonesScaffold> createState() =>
      _PhoneAccountZonesScaffoldState();
}

class _PhoneAccountZonesScaffoldState
    extends State<_PhoneAccountZonesScaffold> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final backTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;

    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            PhoneScrollOffsetObserver(
              tracker: _scrollOffset,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  0,
                  backTop + 56,
                  0,
                  32 + bottomPad + bottomInset,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        PhoneMetrics.pagePadding,
                        4,
                        PhoneMetrics.pagePadding,
                        16,
                      ),
                      child: Text(widget.title, style: PhoneText.title(theme)),
                    ),
                    ...widget.children,
                  ],
                ),
              ),
            ),
            PhoneTopBarBackdropShield(
              scrollOffsetListenable: _scrollOffset,
              rampStart: 4.0,
              rampDistance: 36.0,
            ),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: backTop,
              child: PhoneBackButton(
                key: const Key('ev_phone_settings_section_back'),
                onPressed: widget.onBack,
              ),
            ),
            ?widget.overlay,
          ],
        ),
      ),
    );
  }
}

class _PhoneInlineField extends StatefulWidget {
  const _PhoneInlineField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.maxLength,
    this.keyboardType = TextInputType.text,
    this.accentColor,
    this.onSubmitted,
    this.focusNode,
    this.underKeyboard = true,
  });

  final TextEditingController controller;
  final String placeholder;

  /// Whether the enclosing page extends under the keyboard. A dialog that
  /// already shrinks above it must not reserve that space twice.
  final bool underKeyboard;
  final int? maxLength;
  final TextInputType keyboardType;
  final Color? accentColor;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;

  @override
  State<_PhoneInlineField> createState() => _PhoneInlineFieldState();
}

class _PhoneInlineFieldState extends State<_PhoneInlineField> {
  FocusNode? _ownedFocus;

  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onChanged);
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(_PhoneInlineField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onChanged);
      if (oldWidget.focusNode == null && widget.focusNode != null) {
        _ownedFocus?.removeListener(_onChanged);
        _ownedFocus?.dispose();
        _ownedFocus = null;
      }
      _focus.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onChanged);
    widget.controller.removeListener(_onChanged);
    _ownedFocus?.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final focused = _focus.hasFocus;
    final focusColor = widget.accentColor ?? PhoneColors.brand(theme);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _focus.requestFocus(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.isPaper
              ? const Color(0xFFF0EEE6)
              : const Color.fromRGBO(255, 255, 255, 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? focusColor : PhoneColors.input(theme),
            width: focused ? 1.5 : 1,
          ),
        ),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (widget.controller.text.isEmpty)
              IgnorePointer(
                child: Text(
                  widget.placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PhoneText.meta(
                    theme,
                    size: 14,
                    color: PhoneColors.faint(theme),
                  ),
                ),
              ),
            EditableText(
              controller: widget.controller,
              focusNode: _focus,
              style: PhoneText.body(theme, size: 15),
              cursorColor: focusColor,
              backgroundCursorColor: PhoneColors.muted(theme),
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: widget.keyboardType,
              inputFormatters: widget.maxLength != null
                  ? [LengthLimitingTextInputFormatter(widget.maxLength)]
                  : null,
              maxLines: 1,
              scrollPadding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                20 +
                    (widget.underKeyboard
                        ? MediaQuery.viewInsetsOf(context).bottom
                        : 0),
              ),
              onSubmitted: widget.onSubmitted,
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallPillButton extends StatelessWidget {
  const _SmallPillButton({
    super.key,
    this.label,
    this.icon,
    this.iconQuarterTurns = 0,
    this.primary = false,
    this.danger = false,
    this.round = false,
    this.semanticLabel,
    this.onTap,
  });

  final String? label;
  final EvIconData? icon;
  final int iconQuarterTurns;
  final bool primary;
  final bool danger;
  final bool round;
  final String? semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final enabled = onTap != null;
    final dangerBg = theme.isPaper
        ? const Color(0xFFC8463A)
        : const Color(0xFFE5484D);
    final dangerFg = theme.isPaper
        ? const Color(0xFFC8463A)
        : const Color(0xFFFF6B5A);

    final Color bg;
    final Color fg;
    Color? border;
    if (primary && danger) {
      bg = dangerBg;
      fg = const Color(0xFFFFFFFF);
      border = null;
    } else if (primary) {
      bg = theme.priBg;
      fg = theme.priFg;
      border = null;
    } else {
      bg = theme.isPaper
          ? const Color(0xFFFFFFFF)
          : const Color.fromRGBO(255, 255, 255, 0.08);
      fg = danger ? dangerFg : theme.ink;
      border = theme.isPaper ? const Color(0xFFD1CFC5) : theme.line;
    }

    final radius = BorderRadius.circular(
      theme.isPaper ? 10.0 : 999.0,
    );

    final child = Container(
      height: 36,
      width: round ? 36 : null,
      padding: round ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: radius,
        border: border != null ? Border.all(color: border, width: 1) : null,
      ),
      alignment: round ? Alignment.center : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null)
            RotatedBox(
              quarterTurns: iconQuarterTurns,
              child: EvIcon(
                icon!,
                size: 16,
                color: fg,
                active: iconQuarterTurns == 0 &&
                    theme.isPaper &&
                    !primary &&
                    !danger,
                forcePaper: iconQuarterTurns == 0 ? null : false,
              ),
            ),
          if (icon != null && label != null) const SizedBox(width: 6),
          if (label != null)
            Text(
              label!,
              maxLines: 1,
              softWrap: false,
              style: PhoneText.body(
                theme,
                size: 14,
                weight: FontWeight.w600,
                color: fg,
              ),
            ),
        ],
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      child: PhonePressScale(
        enabled: enabled,
        pressedScale: 0.96,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Opacity(opacity: enabled ? 1.0 : 0.38, child: child),
        ),
      ),
    );
  }
}

class _StatusDotLabel extends StatelessWidget {
  const _StatusDotLabel({
    super.key,
    required this.label,
    required this.tone,
  });

  final String label;
  final PhoneSettingsStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final color = phoneStatusToneColor(theme, tone);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: PhoneText.body(
            theme,
            size: 14,
            weight: FontWeight.w500,
            color: theme.ink2,
          ),
        ),
      ],
    );
  }
}

class _AddActionRow extends StatelessWidget {
  const _AddActionRow({
    super.key,
    required this.label,
    required this.hint,
    this.onTap,
  });

  final String label;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final enabled = onTap != null;
    return PhonePressScale(
      enabled: enabled,
      pressedScale: 0.98,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                EvIcon(
                  EvIcons.plus,
                  size: 18,
                  color: theme.ink2,
                  active: false,
                ),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: PhoneText.body(
                    theme,
                    size: 15,
                    weight: FontWeight.w500,
                    color: theme.ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    hint,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Account & Server Settings Page (`设置 → 用户与服务器`)
// ---------------------------------------------------------------------------

class PhoneAccountSettingsPage extends StatefulWidget {
  const PhoneAccountSettingsPage({
    super.key,
    required this.snapshot,
    required this.prefs,
    required this.addresses,
    required this.visibleZoneCount,
    this.busy = false,
    this.notice,
    this.error,
    this.onBack,
    this.onSaveServerAlias,
    this.onSaveAddress,
    this.onMoveAddress,
    this.onActivateAddress,
    this.onRemoveAddress,
    this.onRetryConnection,
    this.onUpdateAutoSwitch,
    this.onSwitchProfile,
    this.onSignOut,
    this.onRemoveAccount,
    this.onAddAccount,
    this.onUpdateChooseUserOnStartup,
    this.onSwitchServer,
    this.onRemoveServer,
  });

  final AccountSnapshot snapshot;
  final LocalPreferences prefs;
  final List<ServerAddressEntry> addresses;
  final int visibleZoneCount;
  final bool busy;
  final String? notice;
  final String? error;
  final VoidCallback? onBack;
  final ValueChanged<String>? onSaveServerAlias;
  final Future<String?> Function({
    String? id,
    required String url,
    required String label,
    required String subtitle,
  })? onSaveAddress;
  final Future<void> Function(int index, int delta)? onMoveAddress;
  final Future<void> Function(String addressId)? onActivateAddress;
  final Future<void> Function(String addressId)? onRemoveAddress;
  final VoidCallback? onRetryConnection;
  final ValueChanged<bool>? onUpdateAutoSwitch;
  final ValueChanged<String>? onSwitchProfile;
  final Future<void> Function()? onSignOut;
  final Future<void> Function(String profileId)? onRemoveAccount;
  final VoidCallback? onAddAccount;
  final ValueChanged<bool>? onUpdateChooseUserOnStartup;
  final VoidCallback? onSwitchServer;
  final Future<void> Function()? onRemoveServer;

  @override
  State<PhoneAccountSettingsPage> createState() =>
      _PhoneAccountSettingsPageState();
}

class _PhoneAccountSettingsPageState extends State<PhoneAccountSettingsPage> {
  String? _editingAddressId;
  bool _addingAddress = false;
  String? _addressFormError;
  String? _confirmDeleteAddressId;
  String? _confirmRemoveAccountId;
  String? _confirmLogoutAccountId;
  bool _confirmRemoveServer = false;
  bool _submitting = false;
  bool _editingAlias = false;

  final _urlCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  final _aliasCtrl = TextEditingController();
  final _aliasFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _aliasFocus.addListener(_onAliasFocusChanged);
  }

  void _onAliasFocusChanged() {
    if (!_aliasFocus.hasFocus && _editingAlias) {
      _commitAlias();
    }
  }

  void _startEditAlias(String currentName) {
    setState(() {
      _editingAlias = true;
      _aliasCtrl.text = currentName;
      _aliasCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: currentName.length,
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingAlias) _aliasFocus.requestFocus();
    });
  }

  void _commitAlias() {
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

  void _startAddAddress() {
    setState(() {
      _editingAddressId = null;
      _addingAddress = true;
      _addressFormError = null;
      _confirmDeleteAddressId = null;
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
      _confirmDeleteAddressId = null;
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
      _confirmDeleteAddressId = null;
    });
  }

  Future<void> _saveAddressForm() async {
    if (_submitting || widget.busy) return;
    final isAdd = _addingAddress;
    setState(() {
      _submitting = true;
      _addressFormError = null;
    });
    final err = await widget.onSaveAddress?.call(
      id: isAdd ? null : _editingAddressId,
      url: _urlCtrl.text,
      label: _labelCtrl.text,
      subtitle: _subCtrl.text,
    );
    if (!mounted) return;
    if (err == null) {
      setState(() {
        _submitting = false;
        _addingAddress = false;
        _editingAddressId = null;
        _confirmDeleteAddressId = null;
      });
    } else {
      // Keep typed draft intact when save fails.
      setState(() {
        _submitting = false;
        _addressFormError = err;
      });
    }
  }

  Future<void> _confirmRemoveAddr(String id) async {
    if (_submitting || widget.busy) return;
    setState(() {
      _submitting = true;
      _confirmDeleteAddressId = null;
    });
    try {
      await widget.onRemoveAddress?.call(id);
      if (mounted) {
        setState(() {
          _submitting = false;
          _editingAddressId = null;
        });
      }
    } finally {
      if (mounted && _submitting) {
        setState(() => _submitting = false);
      }
    }
  }

  Widget _buildAddressForm(
    EvTheme theme, {
    required bool isAdd,
    String? editId,
    required bool canDelete,
  }) {
    final busy = _submitting || widget.busy;
    final confirmingDelete = !isAdd && editId != null && _confirmDeleteAddressId == editId;
    return Container(
      key: Key(isAdd ? 'ev_phone_addr_add_form' : 'ev_phone_addr_edit_form_$editId'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: theme.isPaper
            ? const Color(0xFFFAF9F5)
            : const Color.fromRGBO(255, 255, 255, 0.03),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PhoneInlineField(
            key: const Key('ev_phone_addr_url_input'),
            controller: _urlCtrl,
            placeholder: '服务器地址（如 http://192.0.2.1:8096）',
            keyboardType: TextInputType.url,
            onSubmitted: (_) => unawaited(_saveAddressForm()),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _PhoneInlineField(
                  key: const Key('ev_phone_addr_label_input'),
                  controller: _labelCtrl,
                  placeholder: '标签（如 内网）',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: _PhoneInlineField(
                  key: const Key('ev_phone_addr_sub_input'),
                  controller: _subCtrl,
                  placeholder: '说明（如 在家时用）',
                  onSubmitted: (_) => unawaited(_saveAddressForm()),
                ),
              ),
            ],
          ),
          if (_addressFormError != null) ...[
            const SizedBox(height: 8),
            Text(
              _addressFormError!,
              key: const Key('ev_phone_addr_error'),
              style: PhoneText.body(
                theme,
                size: 13,
                color: PhoneColors.destructive(theme),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (confirmingDelete)
            Wrap(
              key: Key('ev_phone_addr_delete_bar_$editId'),
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '确认删除这条地址？',
                  style: PhoneText.body(theme, size: 14, color: theme.ink2),
                ),
                _SmallPillButton(
                  key: Key('ev_phone_addr_delete_confirm_$editId'),
                  label: '确认删除',
                  primary: true,
                  danger: true,
                  onTap: busy ? null : () => unawaited(_confirmRemoveAddr(editId)),
                ),
                _SmallPillButton(
                  key: Key('ev_phone_addr_delete_cancel_$editId'),
                  label: '取消',
                  onTap: busy
                      ? null
                      : () => setState(() => _confirmDeleteAddressId = null),
                ),
              ],
            )
          else
            Row(
              children: [
                if (!isAdd && canDelete && editId != null)
                  _SmallPillButton(
                    key: Key('ev_phone_addr_delete_$editId'),
                    label: '删除',
                    danger: true,
                    onTap: busy
                        ? null
                        : () => setState(() => _confirmDeleteAddressId = editId),
                  ),
                const Spacer(),
                _SmallPillButton(
                  key: const Key('ev_phone_addr_cancel'),
                  label: '取消',
                  onTap: busy ? null : _closeAddressForm,
                ),
                const SizedBox(width: 8),
                _SmallPillButton(
                  key: const Key('ev_phone_addr_save_btn'),
                  label: isAdd ? '添加' : '保存',
                  primary: true,
                  onTap: busy ? null : () => unawaited(_saveAddressForm()),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final snapshot = widget.snapshot;
    final prefs = widget.prefs;
    final addresses = widget.addresses;
    final cur = snapshot.current;
    final profiles = [
      ...snapshot.profiles,
      if (cur != null && snapshot.profiles.every((p) => p.id != cur.id)) cur,
    ];
    final activeAddr =
        snapshot.activeAddress ?? (addresses.isNotEmpty ? addresses.first : null);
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
      if (rawReportedName.isNotEmpty && rawReportedName != serverName)
        '服务器自报名称 $rawReportedName',
      if (ver != null && ver.isNotEmpty) 'Emby $ver',
      if (activeLabel.isNotEmpty) '走$activeLabel',
      if (snapshot.latencyMs != null) '${snapshot.latencyMs} ms',
    ];
    final serverDesc = overviewParts.isNotEmpty
        ? overviewParts.join(' · ')
        : (activeAddr != null
            ? formatServerAddressForDisplay(activeAddr.url)
            : '未配置服务器');
    final (connLabel, connTone) = switch (snapshot.connection) {
      ConnectionState.connected => ('已连接', PhoneSettingsStatusTone.ok),
      ConnectionState.disconnected => ('已断开', PhoneSettingsStatusTone.error),
      ConnectionState.unknown => ('未检测', PhoneSettingsStatusTone.warn),
    };
    final checkColor =
        theme.isPaper ? const Color(0xFFB5532F) : const Color(0xFF34C759);
    final busy = _submitting || widget.busy;

    return _PhoneAccountZonesScaffold(
      key: const Key('ev_phone_settings_page_account'),
      title: '用户与服务器',
      onBack: widget.onBack,
      children: [
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PhoneSettingsToast(text: widget.error!, isError: true),
          )
        else if (widget.notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PhoneSettingsToast(text: widget.notice!),
          ),
        const PhoneListHeader(
          title: '服务器',
          margin: EdgeInsets.fromLTRB(20, 0, 20, 10),
        ),
        PhoneListCard(
          children: [
            // Server overview row
            Padding(
              key: const Key('ev_phone_account_server_overview'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.fill2,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: EvIcon(
                      EvIcons.server,
                      size: 22,
                      color: theme.ink,
                      active: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_editingAlias)
                          _PhoneInlineField(
                            key: const Key('ev_phone_server_alias_input'),
                            controller: _aliasCtrl,
                            focusNode: _aliasFocus,
                            placeholder: defaultFriendlyServerName,
                            onSubmitted: (_) => _commitAlias(),
                          )
                        else
                          GestureDetector(
                            key: const Key('ev_phone_server_alias_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onSaveServerAlias == null
                                ? null
                                : () => _startEditAlias(serverName),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    serverName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 16,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (widget.onSaveServerAlias != null) ...[
                                  const SizedBox(width: 6),
                                  EvIcon(
                                    EvIcons.edit,
                                    size: 14,
                                    color: PhoneColors.mutedFg(theme),
                                    active: false,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 3),
                        Text(
                          serverDesc,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PhoneText.meta(theme, size: 13, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: busy ? null : widget.onRetryConnection,
                    child: _StatusDotLabel(
                      key: const Key('ev_phone_account_conn_status'),
                      label: connLabel,
                      tone: connTone,
                    ),
                  ),
                ],
              ),
            ),
            // Ordered address rows
            for (var i = 0; i < addresses.length; i++) ...[
              Builder(
                builder: (_) {
                  final addr = addresses[i];
                  final isActive = activeAddr?.id == addr.id;
                  final tagText = [
                    if (addr.label.trim().isNotEmpty) addr.label.trim(),
                    if (addr.subtitle.trim().isNotEmpty) addr.subtitle.trim(),
                  ].join(' · ');
                  return Column(
                    key: Key('ev_phone_addr_row_${addr.id}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 22,
                                  child: isActive
                                      ? Center(
                                          child: EvIcon(
                                            EvIcons.check,
                                            size: 16,
                                            color: checkColor,
                                            active: false,
                                          ),
                                        )
                                      : null,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        formatServerAddressForDisplay(addr.url),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.body(
                                          theme,
                                          size: 15,
                                          weight: FontWeight.w500,
                                        ),
                                      ),
                                      if (tagText.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          tagText,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: PhoneText.meta(theme, size: 13),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                if (isActive)
                                  _StatusDotLabel(
                                    key: Key('ev_phone_addr_active_${addr.id}'),
                                    label: '正在用',
                                    tone: PhoneSettingsStatusTone.ok,
                                  )
                                else if (widget.onActivateAddress != null)
                                  _SmallPillButton(
                                    key: Key('ev_phone_addr_use_${addr.id}'),
                                    label: '使用',
                                    onTap: busy
                                        ? null
                                        : () => unawaited(
                                              widget.onActivateAddress!(addr.id),
                                            ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                _SmallPillButton(
                                  key: Key('ev_phone_addr_edit_${addr.id}'),
                                  icon: EvIcons.edit,
                                  round: true,
                                  semanticLabel: '修改地址',
                                  onTap: busy
                                      ? null
                                      : () => _editingAddressId == addr.id
                                          ? _closeAddressForm()
                                          : _startEditAddress(addr),
                                ),
                                if (addresses.length > 1) ...[
                                  const SizedBox(width: 8),
                                  _SmallPillButton(
                                    key: Key('ev_phone_addr_up_${addr.id}'),
                                    icon: EvIcons.right,
                                    iconQuarterTurns: 3,
                                    round: true,
                                    semanticLabel: '上移地址',
                                    onTap: (!busy && i > 0)
                                        ? () => unawaited(
                                              widget.onMoveAddress?.call(i, -1) ??
                                                  Future.value(),
                                            )
                                        : null,
                                  ),
                                  const SizedBox(width: 8),
                                  _SmallPillButton(
                                    key: Key('ev_phone_addr_down_${addr.id}'),
                                    icon: EvIcons.right,
                                    iconQuarterTurns: 1,
                                    round: true,
                                    semanticLabel: '下移地址',
                                    onTap: (!busy && i < addresses.length - 1)
                                        ? () => unawaited(
                                              widget.onMoveAddress?.call(i, 1) ??
                                                  Future.value(),
                                            )
                                        : null,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_editingAddressId == addr.id)
                        _buildAddressForm(
                          theme,
                          isAdd: false,
                          editId: addr.id,
                          canDelete: addresses.length > 1,
                        ),
                    ],
                  );
                },
              ),
            ],
            if (_addingAddress)
              _buildAddressForm(theme, isAdd: true, canDelete: false)
            else
              _AddActionRow(
                key: const Key('ev_phone_addr_add_btn'),
                label: '添加地址',
                hint: '比如 Tailscale 或公网域名',
                onTap: busy ? null : _startAddAddress,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '连不上时自动换下一个地址',
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '按上面的顺序试，可调整顺序；换地址时顶部提示一下',
                          style: PhoneText.meta(theme, size: 13, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PhoneSwitch(
                    key: const Key('ev_phone_toggle_auto_switch_addr'),
                    value: prefs.autoSwitchServerAddress,
                    onChanged: busy ? null : widget.onUpdateAutoSwitch,
                  ),
                ],
              ),
            ),
          ],
        ),
        const PhoneListHeader(title: '这台手机上保存的账号'),
        PhoneListCard(
          children: [
            for (var i = 0; i < profiles.length; i++)
              Builder(
                builder: (_) {
                  final p = profiles[i];
                  final isCurrent = cur?.id == p.id;
                  final keyDesc =
                      p.hasPassword == false ? '不用密码' : '密码已保存';
                  final lastUsed = _formatLastUsed(p);
                  final sub = isCurrent
                      ? '当前 · 可见 ${p.visibleLibraryCount ?? widget.visibleZoneCount} 个片库 · $keyDesc'
                      : [keyDesc, ?lastUsed].join(' · ');
                  final avatarColor = switch (i % 5) {
                    0 => PhoneColors.chart1(theme),
                    1 => PhoneColors.chart2(theme),
                    2 => PhoneColors.chart3(theme),
                    3 => PhoneColors.chart4(theme),
                    _ => PhoneColors.chart5(theme),
                  };
                  return Padding(
                    key: Key('ev_phone_account_row_${p.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: (!isCurrent && !busy)
                                    ? () => widget.onSwitchProfile?.call(p.id)
                                    : null,
                                child: Row(
                                  children: [
                                    PhoneAvatar(
                                      profileId: p.id,
                                      image: p.avatar?.imageForWidth(
                                        (40 * MediaQuery.devicePixelRatioOf(context)).round(),
                                      ),
                                      size: 40,
                                      backgroundColor: avatarColor,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: PhoneText.body(
                                              theme,
                                              size: 16,
                                              weight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            sub,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: PhoneText.meta(
                                              theme,
                                              size: 13,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (isCurrent)
                              _SmallPillButton(
                                key: Key('ev_phone_account_logout_${p.id}'),
                                icon: EvIcons.logout,
                                label: '退出登录',
                                onTap: busy
                                    ? null
                                    : () => setState(
                                          () => _confirmLogoutAccountId = p.id,
                                        ),
                              )
                            else
                              _SmallPillButton(
                                key: Key('ev_phone_account_remove_${p.id}'),
                                label: '移出本机',
                                onTap: busy
                                    ? null
                                    : () => setState(
                                          () => _confirmRemoveAccountId = p.id,
                                        ),
                              ),
                          ],
                        ),
                        if (isCurrent && _confirmLogoutAccountId == p.id) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            key: Key('ev_phone_account_logout_confirm_bar_${p.id}'),
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '确认退出当前账号？',
                                style: PhoneText.body(
                                  theme,
                                  size: 14,
                                  color: theme.ink2,
                                ),
                              ),
                              _SmallPillButton(
                                key: Key('ev_phone_account_logout_confirm_${p.id}'),
                                label: '退出登录',
                                primary: true,
                                danger: true,
                                onTap: busy
                                    ? null
                                    : () => unawaited(() async {
                                          setState(() {
                                            _submitting = true;
                                            _confirmLogoutAccountId = null;
                                          });
                                          try {
                                            await widget.onSignOut?.call();
                                          } finally {
                                            if (mounted) {
                                              setState(() => _submitting = false);
                                            }
                                          }
                                        }()),
                              ),
                              _SmallPillButton(
                                key: Key('ev_phone_account_logout_cancel_${p.id}'),
                                label: '取消',
                                onTap: busy
                                    ? null
                                    : () => setState(
                                          () => _confirmLogoutAccountId = null,
                                        ),
                              ),
                            ],
                          ),
                        ],
                        if (!isCurrent && _confirmRemoveAccountId == p.id) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            key: Key('ev_phone_account_remove_confirm_bar_${p.id}'),
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '只删这台手机上的登录',
                                style: PhoneText.body(
                                  theme,
                                  size: 14,
                                  color: theme.ink2,
                                ),
                              ),
                              _SmallPillButton(
                                key: Key('ev_phone_account_remove_confirm_${p.id}'),
                                label: '移出',
                                primary: true,
                                danger: true,
                                onTap: busy
                                    ? null
                                    : () => unawaited(() async {
                                          setState(() {
                                            _submitting = true;
                                            _confirmRemoveAccountId = null;
                                          });
                                          try {
                                            await widget.onRemoveAccount?.call(p.id);
                                          } finally {
                                            if (mounted) {
                                              setState(() => _submitting = false);
                                            }
                                          }
                                        }()),
                              ),
                              _SmallPillButton(
                                key: Key('ev_phone_account_remove_cancel_${p.id}'),
                                label: '取消',
                                onTap: busy
                                    ? null
                                    : () => setState(
                                          () => _confirmRemoveAccountId = null,
                                        ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            _AddActionRow(
              key: const Key('ev_phone_account_add_btn'),
              label: '添加账号',
              hint: '从这台服务器的用户里选',
              onTap: busy ? null : widget.onAddAccount,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '打开时询问“谁在看”',
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '多人共用这台手机时开启；关着就直接进上次的账号',
                          style: PhoneText.meta(theme, size: 13, height: 1.35),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PhoneSwitch(
                    key: const Key('ev_phone_toggle_choose_user'),
                    value: prefs.chooseUserOnStartup,
                    onChanged: busy ? null : widget.onUpdateChooseUserOnStartup,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        PhoneListCard(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '连接其他服务器',
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '添加或换到另一台 Emby 服务器',
                          style: PhoneText.meta(theme, size: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _SmallPillButton(
                    key: const Key('ev_phone_connect_other_server_btn'),
                    icon: EvIcons.server,
                    label: '连接…',
                    onTap: busy ? null : widget.onSwitchServer,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '移除这台服务器',
                              style: PhoneText.body(
                                theme,
                                size: 16,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '删掉这台服务器的地址和这里保存的所有账号，回到登录页',
                              style: PhoneText.meta(theme, size: 13, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                      if (!_confirmRemoveServer) ...[
                        const SizedBox(width: 12),
                        _SmallPillButton(
                          key: const Key('ev_phone_remove_server_btn'),
                          label: '移除…',
                          danger: true,
                          onTap: busy
                              ? null
                              : () => setState(() => _confirmRemoveServer = true),
                        ),
                      ],
                    ],
                  ),
                  if (_confirmRemoveServer) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      key: const Key('ev_phone_remove_server_confirm_bar'),
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '只删这台手机上的记录',
                          style: PhoneText.body(
                            theme,
                            size: 14,
                            color: theme.ink2,
                          ),
                        ),
                        _SmallPillButton(
                          key: const Key('ev_phone_remove_server_confirm'),
                          label: '移除',
                          primary: true,
                          danger: true,
                          onTap: busy
                              ? null
                              : () => unawaited(() async {
                                    setState(() {
                                      _submitting = true;
                                      _confirmRemoveServer = false;
                                    });
                                    try {
                                      await widget.onRemoveServer?.call();
                                    } finally {
                                      if (mounted) {
                                        setState(() => _submitting = false);
                                      }
                                    }
                                  }()),
                        ),
                        _SmallPillButton(
                          key: const Key('ev_phone_remove_server_cancel'),
                          label: '取消',
                          onTap: busy
                              ? null
                              : () => setState(() => _confirmRemoveServer = false),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Zones Settings Page (`设置 → 分区`) & Zone Editor Overlay
// ---------------------------------------------------------------------------

class PhoneZonesSettingsPage extends StatefulWidget {
  const PhoneZonesSettingsPage({
    super.key,
    required this.zones,
    required this.tilesById,
    required this.facets,
    this.busy = false,
    this.notice,
    this.error,
    this.editorOverlay,
    this.onBack,
    this.onMoveZone,
    this.onEditZone,
    this.onAddZone,
    this.onResetZones,
  });

  final List<ZonePreference> zones;
  final Map<String, ZoneTile> tilesById;
  final ZoneFacets? facets;
  final bool busy;
  final String? notice;
  final String? error;
  final Widget? editorOverlay;
  final VoidCallback? onBack;
  final Future<void> Function(int index, int delta)? onMoveZone;
  final ValueChanged<ZonePreference>? onEditZone;
  final VoidCallback? onAddZone;
  final Future<void> Function()? onResetZones;

  @override
  State<PhoneZonesSettingsPage> createState() => _PhoneZonesSettingsPageState();
}

class _PhoneZonesSettingsPageState extends State<PhoneZonesSettingsPage> {
  bool _confirmReset = false;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final zones = widget.zones;
    final busy = widget.busy;

    return _PhoneAccountZonesScaffold(
      key: const Key('ev_phone_settings_page_zones'),
      title: '分区',
      onBack: widget.onBack,
      overlay: widget.editorOverlay,
      children: [
        if (widget.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PhoneSettingsToast(text: widget.error!, isError: true),
          )
        else if (widget.notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: PhoneSettingsToast(text: widget.notice!),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(
            '底部标签和抽屉里的入口，按这里的顺序排列',
            style: PhoneText.meta(theme, size: 14, height: 1.4),
          ),
        ),
        PhoneListCard(
          children: [
            if (zones.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '暂无分区',
                      style: PhoneText.body(
                        theme,
                        size: 16,
                        weight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '轻点下方「添加分区」新建，或恢复默认片库分区',
                      style: PhoneText.meta(theme, size: 13),
                    ),
                  ],
                ),
              ),
            for (var i = 0; i < zones.length; i++)
              Builder(
                builder: (_) {
                  final z = zones[i];
                  final c = theme.zoneColor(z.colorSlot);
                  final tile = widget.tilesById[z.id];
                  final desc = _formatZoneRuleDesc(z, facets: widget.facets);
                  final sub = tile != null
                      ? '$desc · ${_formatCount(tile.total)} ${tile.unit}'
                      : desc;
                  return Padding(
                    key: Key('ev_phone_zone_row_${z.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: c.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: EvIcon(
                                EvIcons.byKey(z.iconKey),
                                size: 22,
                                color: c,
                                accentColor: c,
                                active: true,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    z.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 16,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    sub,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.meta(theme, size: 13),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _SmallPillButton(
                              key: Key('ev_phone_zone_up_${z.id}'),
                              icon: EvIcons.right,
                              iconQuarterTurns: 3,
                              round: true,
                              semanticLabel: '上移 ${z.name}',
                              onTap: (!busy && i > 0)
                                  ? () => unawaited(
                                        widget.onMoveZone?.call(i, -1) ??
                                            Future.value(),
                                      )
                                  : null,
                            ),
                            const SizedBox(width: 6),
                            _SmallPillButton(
                              key: Key('ev_phone_zone_down_${z.id}'),
                              icon: EvIcons.right,
                              iconQuarterTurns: 1,
                              round: true,
                              semanticLabel: '下移 ${z.name}',
                              onTap: (!busy && i < zones.length - 1)
                                  ? () => unawaited(
                                        widget.onMoveZone?.call(i, 1) ??
                                            Future.value(),
                                      )
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _SmallPillButton(
                          key: Key('ev_phone_zone_edit_${z.id}'),
                          icon: EvIcons.edit,
                          label: '编辑',
                          onTap: busy ? null : () => widget.onEditZone?.call(z),
                        ),
                      ],
                    ),
                  );
                },
              ),
            _AddActionRow(
              key: const Key('ev_phone_zone_add'),
              label: '添加分区',
              hint: '按类型或画质 / 音轨筛出一组片子，自己起名、选图标和颜色',
              onTap: busy ? null : widget.onAddZone,
            ),
          ],
        ),
        const SizedBox(height: 20),
        PhoneListCard(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '恢复默认分区',
                              style: PhoneText.body(
                                theme,
                                size: 16,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '回到服务器默认的片库入口顺序',
                              style: PhoneText.meta(theme, size: 13),
                            ),
                          ],
                        ),
                      ),
                      if (!_confirmReset) ...[
                        const SizedBox(width: 12),
                        _SmallPillButton(
                          key: const Key('ev_phone_zone_reset'),
                          label: '恢复',
                          onTap: busy
                              ? null
                              : () => setState(() => _confirmReset = true),
                        ),
                      ],
                    ],
                  ),
                  if (_confirmReset) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      key: const Key('ev_phone_zone_reset_confirm_bar'),
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '确认恢复默认分区？自定义分区将被清除',
                          style: PhoneText.body(
                            theme,
                            size: 14,
                            color: theme.ink2,
                          ),
                        ),
                        _SmallPillButton(
                          key: const Key('ev_phone_zone_reset_confirm'),
                          label: '恢复',
                          primary: true,
                          danger: true,
                          onTap: busy
                              ? null
                              : () => unawaited(() async {
                                    setState(() => _confirmReset = false);
                                    await widget.onResetZones?.call();
                                  }()),
                        ),
                        _SmallPillButton(
                          key: const Key('ev_phone_zone_reset_cancel'),
                          label: '取消',
                          onTap: busy
                              ? null
                              : () => setState(() => _confirmReset = false),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

enum _PhoneZoneRuleKind { genre, technology, library }

/// Phone zone add/edit modal matching `zone-editor-cinema.png` &
/// `zone-editor-paper.png` (pure presentation, zero logic/data imports).
class PhoneZoneEditorOverlay extends StatefulWidget {
  const PhoneZoneEditorOverlay({
    super.key,
    this.initialZone,
    this.zoneTotal,
    this.zoneUnit = '部',
    required this.facets,
    required this.loadingFacets,
    this.facetsError,
    required this.onRetryFacets,
    required this.onSave,
    this.onDelete,
    required this.onClose,
  });

  final ZonePreference? initialZone;
  final int? zoneTotal;
  final String zoneUnit;
  final ZoneFacets? facets;
  final bool loadingFacets;
  final String? facetsError;
  final VoidCallback onRetryFacets;

  /// Returns `null` on success, or an error string to display while preserving
  /// all user-entered draft fields.
  final Future<String?> Function({
    required String name,
    required String iconKey,
    required int colorSlot,
    required ZoneRule rule,
  }) onSave;

  /// Returns `null` on success, or an error string on failure.
  final Future<String?> Function()? onDelete;
  final VoidCallback onClose;

  @override
  State<PhoneZoneEditorOverlay> createState() => _PhoneZoneEditorOverlayState();
}

class _PhoneZoneEditorOverlayState extends State<PhoneZoneEditorOverlay> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.initialZone?.name ?? '',
  );
  late String _iconKey =
      EvIcons.byKey(widget.initialZone?.iconKey ?? EvIcons.star.key).key;
  late int _colorSlot = (widget.initialZone?.colorSlot ?? 4) % 7;
  late ZoneRule? _rule = widget.initialZone?.rule;
  late _PhoneZoneRuleKind _ruleKind = switch (widget.initialZone?.rule) {
    TechnologyZoneRule() => _PhoneZoneRuleKind.technology,
    LibraryZoneRule() => _PhoneZoneRuleKind.library,
    _ => _PhoneZoneRuleKind.genre,
  };
  bool _submitting = false;
  bool _confirmDelete = false;
  String? _submitError;

  bool get _isNew => widget.initialZone == null;
  bool get _isBuiltInLibrary =>
      !_isNew &&
      !widget.initialZone!.custom &&
      widget.initialZone!.rule is LibraryZoneRule;

  @override
  void initState() {
    super.initState();
    final f = widget.facets;
    if (f != null) _ensureRuleFromFacets(f);
  }

  @override
  void didUpdateWidget(PhoneZoneEditorOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final f = widget.facets;
    if (f != null) _ensureRuleFromFacets(f);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  List<_PhoneZoneRuleKind> _availableKinds(ZoneFacets f) => [
    if (f.genres.isNotEmpty) _PhoneZoneRuleKind.genre,
    if (f.technologies.isNotEmpty) _PhoneZoneRuleKind.technology,
    if (f.libraries.isNotEmpty) _PhoneZoneRuleKind.library,
  ];

  void _ensureRuleFromFacets(ZoneFacets f) {
    if (_isBuiltInLibrary) return;
    final kinds = _availableKinds(f);
    if (kinds.isEmpty) return;
    if (!kinds.contains(_ruleKind)) _ruleKind = kinds.first;
    _rule ??= _defaultRuleFor(_ruleKind, f);
  }

  List<FacetOption<String>> _visibleGenres(ZoneFacets f) {
    final selectedId = _rule is GenreZoneRule
        ? (_rule as GenreZoneRule).genreId
        : null;
    final nonEmpty = [
      for (final o in f.genres)
        if (o.count == null || o.count! > 0 || o.value == selectedId) o,
    ];
    return nonEmpty.isNotEmpty ? nonEmpty : f.genres;
  }

  ZoneRule? _defaultRuleFor(_PhoneZoneRuleKind k, ZoneFacets f) => switch (k) {
    _PhoneZoneRuleKind.genre => () {
      final list = _visibleGenres(f);
      return list.isEmpty ? null : ZoneRule.genre(list.first.value);
    }(),
    _PhoneZoneRuleKind.technology => f.technologies.isEmpty
        ? null
        : ZoneRule.technology(f.technologies.first.value),
    _PhoneZoneRuleKind.library =>
      f.libraries.isEmpty ? null : ZoneRule.library(f.libraries.first.value),
  };

  Future<void> _save() async {
    final rule = _rule;
    if (rule == null || _submitting) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    final err = await widget.onSave(
      name: _nameCtrl.text.trim(),
      iconKey: _iconKey,
      colorSlot: _colorSlot,
      rule: rule,
    );
    if (!mounted) return;
    if (err == null) {
      widget.onClose();
    } else {
      setState(() {
        _submitting = false;
        _submitError = err;
      });
    }
  }

  Future<void> _confirmDeleteZone() async {
    if (_submitting || widget.onDelete == null) return;
    setState(() {
      _submitting = true;
      _confirmDelete = false;
      _submitError = null;
    });
    final err = await widget.onDelete!();
    if (!mounted) return;
    if (err == null) {
      widget.onClose();
    } else {
      setState(() {
        _submitting = false;
        _submitError = err;
      });
    }
  }

  Widget _sectionLabel(EvTheme theme, String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(
      text,
      style: PhoneText.meta(theme, size: 13, weight: FontWeight.w600),
    ),
  );

  Widget _facetChip(
    EvTheme theme, {
    Key? key,
    required String label,
    int? count,
    required bool selected,
    VoidCallback? onTap,
  }) {
    final bg = selected
        ? theme.indBg
        : (theme.isPaper
            ? const Color(0xFFFFFFFF)
            : const Color.fromRGBO(255, 255, 255, 0.06));
    final fg = selected ? theme.indFg : theme.ink;
    final countColor = selected
        ? theme.indFg.withValues(alpha: 0.72)
        : PhoneColors.mutedFg(theme);
    return PhonePressScale(
      enabled: onTap != null,
      pressedScale: 0.96,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: selected
                ? null
                : Border.all(color: theme.line, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PhoneText.body(
                    theme,
                    size: 14,
                    weight: FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(
                  _formatCount(count),
                  style: PhoneText.meta(
                    theme,
                    size: 13,
                    color: countColor,
                    tabular: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRuleSection(EvTheme theme) {
    final facets = widget.facets;
    if (_isBuiltInLibrary) {
      final base = _formatZoneRuleDesc(widget.initialZone!, facets: facets);
      final text = widget.zoneTotal != null
          ? '$base · ${_formatCount(widget.zoneTotal!)} ${widget.zoneUnit}'
          : base;
      return Wrap(
        children: [_facetChip(theme, label: text, selected: true)],
      );
    }
    if (widget.loadingFacets) {
      return Text(
        '正在读取可用筛选条件…',
        style: PhoneText.meta(theme, size: 14),
      );
    }
    if (widget.facetsError != null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              widget.facetsError!,
              style: PhoneText.body(
                theme,
                size: 14,
                color: PhoneColors.destructive(theme),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _SmallPillButton(
            key: const Key('ev_phone_zone_facets_retry'),
            label: '重试',
            onTap: widget.onRetryFacets,
          ),
        ],
      );
    }
    final f = facets ?? const ZoneFacets();
    final kinds = _availableKinds(f);
    if (kinds.isEmpty) {
      return Text(
        '当前服务器没有可用于自定义分区的筛选条件',
        style: PhoneText.meta(theme, size: 14),
      );
    }

    final chips = switch (_ruleKind) {
      _PhoneZoneRuleKind.genre => [
        for (final o in _visibleGenres(f))
          _facetChip(
            theme,
            key: Key('ev_phone_zone_facet_genre_${o.value}'),
            label: o.label,
            count: o.count,
            selected:
                _rule is GenreZoneRule && (_rule as GenreZoneRule).genreId == o.value,
            onTap: () => setState(() => _rule = ZoneRule.genre(o.value)),
          ),
      ],
      _PhoneZoneRuleKind.technology => [
        for (final o in f.technologies)
          _facetChip(
            theme,
            key: Key('ev_phone_zone_facet_tech_${o.value.name}'),
            label: o.label,
            count: o.count,
            selected: _rule is TechnologyZoneRule &&
                (_rule as TechnologyZoneRule).technology == o.value,
            onTap: () => setState(() => _rule = ZoneRule.technology(o.value)),
          ),
      ],
      _PhoneZoneRuleKind.library => [
        for (final o in f.libraries)
          _facetChip(
            theme,
            key: Key('ev_phone_zone_facet_lib_${o.value}'),
            label: o.label,
            count: o.count,
            selected: _rule is LibraryZoneRule &&
                (_rule as LibraryZoneRule).libraryId == o.value,
            onTap: () => setState(() => _rule = ZoneRule.library(o.value)),
          ),
      ],
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhoneSegmented<_PhoneZoneRuleKind>(
          key: const Key('ev_phone_zone_rule_seg'),
          items: [
            for (final k in kinds)
              (
                k,
                switch (k) {
                  _PhoneZoneRuleKind.genre => '按类型',
                  _PhoneZoneRuleKind.technology => '按画质 / 音轨',
                  _PhoneZoneRuleKind.library => '按片库',
                },
              ),
          ],
          selected: _ruleKind,
          onChanged: (next) => setState(() {
            _ruleKind = next;
            _rule = _defaultRuleFor(next, f);
          }),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: chips),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final zoneColor = theme.zoneColor(_colorSlot);
    final media = MediaQuery.of(context);
    final scrimColor = theme.isPaper
        ? const Color.fromRGBO(250, 249, 245, 0.72)
        : const Color.fromRGBO(0, 0, 0, 0.56);
    final cardBg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.glassSolid;
    final canSave = !_submitting && (_isBuiltInLibrary || _rule != null);

    return Positioned.fill(
      key: const Key('ev_phone_zone_editor'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            key: const Key('ev_phone_zone_editor_scrim'),
            behavior: HitTestBehavior.opaque,
            onTap: _submitting ? null : widget.onClose,
            child: ColoredBox(color: scrimColor),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + media.viewInsets.bottom,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 440,
                    maxHeight: media.size.height * 0.86,
                  ),
                  child: Container(
                    key: const Key('ev_phone_zone_editor_dialog'),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: theme.isPaper
                            ? const Color(0xFFE8E6DC)
                            : theme.glassBorder,
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          offset: const Offset(0, 18),
                          blurRadius: 48,
                          color: theme.isPaper
                              ? const Color.fromRGBO(20, 20, 19, 0.14)
                              : const Color.fromRGBO(0, 0, 0, 0.52),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Flexible(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Header: live colored icon tile + title
                                  Row(
                                    children: [
                                      AnimatedContainer(
                                        duration: PhoneMotion.resolve(
                                          context,
                                          EvDurations.normal,
                                        ),
                                        curve: EvCurves.soft,
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: zoneColor.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                        alignment: Alignment.center,
                                        child: EvIcon(
                                          EvIcons.byKey(_iconKey),
                                          size: 26,
                                          color: zoneColor,
                                          accentColor: zoneColor,
                                          active: true,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          _isNew ? '添加分区' : '编辑分区',
                                          style: PhoneText.title(theme, size: 24),
                                        ),
                                      ),
                                    ],
                                  ),
                                  _sectionLabel(theme, '名字'),
                                  _PhoneInlineField(
                                    key: const Key('ev_phone_zone_name_input'),
                                    controller: _nameCtrl,
                                    placeholder: '比如：科幻、杜比视界',
                                    underKeyboard: false,
                                    maxLength: 16,
                                    accentColor: zoneColor,
                                    onSubmitted: (_) => unawaited(_save()),
                                  ),
                                  _sectionLabel(theme, '图标'),
                                  GridView.builder(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: EvIcons.zoneIcons.length,
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 10,
                                      mainAxisSpacing: 6,
                                      crossAxisSpacing: 4,
                                      childAspectRatio: 0.88,
                                    ),
                                    itemBuilder: (_, i) {
                                      final icon = EvIcons.zoneIcons[i];
                                      final sel = _iconKey == icon.key;
                                      return GestureDetector(
                                        key: Key('ev_phone_zone_icon_${icon.key}'),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () =>
                                            setState(() => _iconKey = icon.key),
                                        child: AnimatedContainer(
                                          duration: PhoneMotion.resolve(
                                            context,
                                            EvDurations.fast,
                                          ),
                                          decoration: BoxDecoration(
                                            color: sel
                                                ? zoneColor.withValues(alpha: 0.16)
                                                : theme.fill,
                                            borderRadius: BorderRadius.circular(10),
                                            border: sel
                                                ? Border.all(
                                                    color: zoneColor,
                                                    width: 1.5,
                                                  )
                                                : null,
                                          ),
                                          alignment: Alignment.center,
                                          child: EvIcon(
                                            icon,
                                            size: 16,
                                            color: sel ? zoneColor : theme.ink2,
                                            accentColor:
                                                sel ? zoneColor : theme.brand,
                                            active: sel || theme.isPaper,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  _sectionLabel(theme, '颜色'),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      for (var i = 0; i < 7; i++)
                                        GestureDetector(
                                          key: Key('ev_phone_zone_color_$i'),
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () =>
                                              setState(() => _colorSlot = i),
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            padding: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: _colorSlot == i
                                                  ? Border.all(
                                                      color: theme.zoneColor(i),
                                                      width: 2,
                                                    )
                                                  : null,
                                            ),
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: theme.zoneColor(i),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  _sectionLabel(theme, '内容'),
                                  _buildRuleSection(theme),
                                ],
                              ),
                            ),
                          ),
                          // Pinned footer so Cancel / Add / Save are always reachable
                          Container(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: theme.line, width: 0.5),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_submitError != null) ...[
                                  Text(
                                    _submitError!,
                                    key: const Key('ev_phone_zone_submit_error'),
                                    style: PhoneText.body(
                                      theme,
                                      size: 14,
                                      color: PhoneColors.destructive(theme),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                if (_confirmDelete)
                                  Wrap(
                                    key: const Key(
                                      'ev_phone_zone_delete_confirm_bar',
                                    ),
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '确认删除这个分区？',
                                        style: PhoneText.body(
                                          theme,
                                          size: 14,
                                          color: theme.ink2,
                                        ),
                                      ),
                                      _SmallPillButton(
                                        key: const Key(
                                          'ev_phone_zone_delete_confirm',
                                        ),
                                        label: '删除分区',
                                        primary: true,
                                        danger: true,
                                        onTap: _submitting
                                            ? null
                                            : () =>
                                                unawaited(_confirmDeleteZone()),
                                      ),
                                      _SmallPillButton(
                                        key: const Key(
                                          'ev_phone_zone_delete_cancel',
                                        ),
                                        label: '取消',
                                        onTap: _submitting
                                            ? null
                                            : () => setState(
                                                  () => _confirmDelete = false,
                                                ),
                                      ),
                                    ],
                                  )
                                else
                                  Row(
                                    children: [
                                      if (!_isNew &&
                                          (widget.initialZone?.custom ?? false) &&
                                          widget.onDelete != null)
                                        _SmallPillButton(
                                          key: const Key('ev_phone_zone_delete'),
                                          label: '删除分区',
                                          danger: true,
                                          onTap: _submitting
                                              ? null
                                              : () => setState(
                                                    () => _confirmDelete = true,
                                                  ),
                                        ),
                                      const Spacer(),
                                      _SmallPillButton(
                                        key: const Key('ev_phone_zone_cancel'),
                                        label: '取消',
                                        onTap:
                                            _submitting ? null : widget.onClose,
                                      ),
                                      const SizedBox(width: 10),
                                      _SmallPillButton(
                                        key: const Key('ev_phone_zone_save'),
                                        label: _isNew ? '添加' : '保存',
                                        primary: true,
                                        onTap: canSave
                                            ? () => unawaited(_save())
                                            : null,
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
