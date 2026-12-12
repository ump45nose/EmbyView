import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// Which primary screen of the phone login flow is shown.
enum PhoneLoginStage { server, user }

/// One ordered server address entry on the server-connect screen.
@immutable
class PhoneLoginAddressItem {
  const PhoneLoginAddressItem({
    required this.id,
    required this.url,
    this.error,
  });

  final String id;
  final String url;
  final String? error;
}

/// A server discovered on the local network.
@immutable
class PhoneLoginDiscoveredServer {
  const PhoneLoginDiscoveredServer({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.address,
    this.latencyMs,
  });

  final String id;
  final String name;
  final String subtitle;
  final String address;
  final int? latencyMs;
}

/// Self-signed TLS certificate prompt shown on the server screen.
@immutable
class PhoneLoginCertChallenge {
  const PhoneLoginCertChallenge({
    required this.address,
    required this.host,
    required this.fingerprint,
  });

  final String address;
  final String host;
  final String fingerprint;
}

/// User avatar tile on the user-selection / password screen.
@immutable
class PhoneLoginUserOption {
  const PhoneLoginUserOption({
    required this.id,
    required this.name,
    required this.colorSlot,
    this.hasPassword = true,
    this.avatar,
  });

  final String id;
  final String name;
  final int colorSlot;
  final bool hasPassword;
  final ImageProvider<Object>? avatar;
}

/// Immutable presentation state for [PhoneLoginPage].
@immutable
class PhoneLoginState {
  const PhoneLoginState({
    this.stage = PhoneLoginStage.server,
    this.addresses = const [],
    this.discoveredServers = const [],
    this.discovering = false,
    this.serverErrorTitle,
    this.serverErrorDetail,
    this.certChallenge,
    this.serverName = '',
    this.serverMeta = '',
    this.users = const [],
    this.selectedUserId,
    this.manualUserMode = false,
    this.passwordMaskPreview,
    this.authError,
    this.busy = false,
  });

  final PhoneLoginStage stage;
  final List<PhoneLoginAddressItem> addresses;
  final List<PhoneLoginDiscoveredServer> discoveredServers;
  final bool discovering;
  final String? serverErrorTitle;
  final String? serverErrorDetail;
  final PhoneLoginCertChallenge? certChallenge;
  final String serverName;
  final String serverMeta;
  final List<PhoneLoginUserOption> users;
  final String? selectedUserId;
  final bool manualUserMode;

  /// Optional static masked dots for preview mode when no controller is passed.
  final String? passwordMaskPreview;
  final String? authError;
  final bool busy;

  bool get hasServerError =>
      serverErrorTitle != null || addresses.any((a) => a.error != null);

  PhoneLoginUserOption? get selectedUser {
    if (manualUserMode || selectedUserId == null) return null;
    for (final u in users) {
      if (u.id == selectedUserId) return u;
    }
    return null;
  }

  bool get showPasswordField =>
      manualUserMode || (selectedUser?.hasPassword ?? false);
}

/// Pure presentation widget for phone login (`U1-server`, `U1-server-err`,
/// `U1-user`, `U1-user-err`, plus certificate challenge).
class PhoneLoginPage extends StatefulWidget {
  const PhoneLoginPage({
    super.key,
    required this.state,
    this.addressControllers,
    this.addressFocusNodes,
    this.usernameController,
    this.usernameFocusNode,
    this.passwordController,
    this.passwordFocusNode,
    this.onAddAddress,
    this.onRemoveAddress,
    this.onReorderAddress,
    this.onAddressChanged,
    this.onSelectDiscoveredServer,
    this.onConnect,
    this.onTrustCert,
    this.onCancelCert,
    this.onBack,
    this.onSelectUser,
    this.onSelectOtherUser,
    this.onSignIn,
  });

  final PhoneLoginState state;
  final Map<String, TextEditingController>? addressControllers;
  final Map<String, FocusNode>? addressFocusNodes;
  final TextEditingController? usernameController;
  final FocusNode? usernameFocusNode;
  final TextEditingController? passwordController;
  final FocusNode? passwordFocusNode;
  final VoidCallback? onAddAddress;
  final ValueChanged<int>? onRemoveAddress;
  final void Function(int oldIndex, int newIndex)? onReorderAddress;
  final void Function(int index, String value)? onAddressChanged;
  final ValueChanged<PhoneLoginDiscoveredServer>? onSelectDiscoveredServer;
  final VoidCallback? onConnect;
  final VoidCallback? onTrustCert;
  final VoidCallback? onCancelCert;
  final VoidCallback? onBack;
  final ValueChanged<PhoneLoginUserOption>? onSelectUser;
  final VoidCallback? onSelectOtherUser;
  final VoidCallback? onSignIn;

  @override
  State<PhoneLoginPage> createState() => _PhoneLoginPageState();
}

class _PhoneLoginPageState extends State<PhoneLoginPage> {
  bool _obscurePassword = true;

  Color _profileColor(EvTheme theme, int slot) => switch (slot % 5) {
    0 => PhoneColors.chart1(theme),
    1 => PhoneColors.chart2(theme),
    2 => PhoneColors.chart3(theme),
    3 => PhoneColors.chart4(theme),
    _ => PhoneColors.chart5(theme),
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneSystemUiRegion(
      child: ColoredBox(
        key: const Key('ev_phone_login_page'),
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            switch (widget.state.stage) {
              PhoneLoginStage.server => _buildServerStage(context, theme),
              PhoneLoginStage.user => _buildUserStage(context, theme),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildServerStage(BuildContext context, EvTheme theme) {
    final state = widget.state;
    final media = MediaQuery.of(context);
    final safeTop = media.padding.top;
    final safeBottom = media.padding.bottom;
    final kbBottom = media.viewInsets.bottom;
    final hasError = state.hasServerError;

    return Column(
      key: const Key('ev_phone_login_server_stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: 16 + (kbBottom > 0 ? 12 : 0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(24, 120 + safeTop, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EvIcon(
                        EvIcons.illTv,
                        size: 72,
                        color: theme.ink,
                        active: true,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        '连接服务器',
                        key: const Key('ev_phone_login_server_title'),
                        style: PhoneText.title(theme),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 48),
                PhoneListHeader(
                  title: '地址',
                  icon: EvIcons.server,
                  margin: theme.isPaper
                      ? const EdgeInsets.fromLTRB(20, 0, 20, 12)
                      : const EdgeInsets.fromLTRB(32, 0, 20, 10),
                ),
                _buildAddressCard(context, theme, state),
                if (state.certChallenge != null)
                  _buildCertCard(theme, state, state.certChallenge!),
                if (state.certChallenge == null &&
                    state.serverErrorTitle != null)
                  _buildServerErrorAlert(
                    theme,
                    state.serverErrorTitle!,
                    state.serverErrorDetail,
                  ),
                if (state.discoveredServers.isNotEmpty) ...[
                  const PhoneListHeader(
                    title: '局域网发现',
                    icon: EvIcons.wifi,
                  ),
                  PhoneListCard(
                    children: [
                      for (final s in state.discoveredServers)
                        GestureDetector(
                          key: Key('ev_phone_login_discovered_${s.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: state.busy
                              ? null
                              : () => widget.onSelectDiscoveredServer?.call(s),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                EvIcon(
                                  EvIcons.server,
                                  size: 20,
                                  color: PhoneColors.mutedFg(theme),
                                  active: false,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.name,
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
                                        s.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.meta(theme, size: 14),
                                      ),
                                    ],
                                  ),
                                ),
                                if (s.latencyMs != null) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    '${s.latencyMs} ms',
                                    style: PhoneText.meta(theme, size: 14),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            kbBottom > 0 ? kbBottom + 16 : 40 + safeBottom,
          ),
          child: PhoneButton(
            key: const Key('ev_phone_login_connect_btn'),
            label: state.busy ? '连接中…' : (hasError ? '重试' : '连接'),
            icon: hasError && !state.busy ? EvIcons.refresh : null,
            height: PhoneMetrics.buttonLargeHeight,
            expand: true,
            style: PhoneButtonStyle.primary,
            onTap: state.busy ? null : widget.onConnect,
          ),
        ),
      ],
    );
  }

  Widget _buildAddressCard(
    BuildContext context,
    EvTheme theme,
    PhoneLoginState state,
  ) {
    final addresses = state.addresses;
    final canReorder =
        widget.onReorderAddress != null &&
        addresses.length > 1 &&
        Overlay.maybeOf(context) != null &&
        Localizations.of<WidgetsLocalizations>(context, WidgetsLocalizations) !=
            null;
    final canRemove = widget.onRemoveAddress != null && addresses.length > 1;
    final r = PhoneMetrics.cardRadius(theme);

    Widget buildRow(int index, {bool inReorderable = false}) {
      final entry = addresses[index];
      final ctrl = widget.addressControllers?[entry.id];
      final focus = widget.addressFocusNodes?[entry.id];
      final dragHandle = Padding(
        padding: const EdgeInsets.only(left: 6),
        child: EvIcon(
          EvIcons.drag,
          size: 22,
          color: PhoneColors.faint(theme),
          active: false,
        ),
      );

      final rowContent = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                child: Text(
                  '${index + 1}',
                  style: PhoneText.meta(theme, size: 15, tabular: true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (ctrl != null && focus != null)
                      _PhoneTextInput(
                        key: Key('ev_phone_login_addr_input_$index'),
                        controller: ctrl,
                        focusNode: focus,
                        hintText: index == 0
                            ? 'https://emby.example.com'
                            : 'http://nas.local:8096',
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.done,
                        readOnly: state.busy,
                        onChanged: (v) =>
                            widget.onAddressChanged?.call(index, v),
                        onSubmitted: (_) => widget.onConnect?.call(),
                      )
                    else
                      Text(
                        entry.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.body(theme, size: 16),
                      ),
                    if (entry.error != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          EvIcon(
                            EvIcons.alert,
                            size: 16,
                            color: PhoneColors.destructive(theme),
                            active: false,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              entry.error!,
                              style: PhoneText.body(
                                theme,
                                size: 14,
                                color: PhoneColors.destructive(theme),
                                tabular: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (canRemove)
                Semantics(
                  button: true,
                  label: '删除地址 ${index + 1}',
                  child: GestureDetector(
                    key: Key('ev_phone_login_addr_remove_$index'),
                    behavior: HitTestBehavior.opaque,
                    onTap: state.busy
                        ? null
                        : () => widget.onRemoveAddress?.call(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: EvIcon(
                        EvIcons.x,
                        size: 18,
                        color: PhoneColors.mutedFg(theme),
                        active: false,
                      ),
                    ),
                  ),
                ),
              if (inReorderable)
                ReorderableDragStartListener(
                  index: index,
                  enabled: !state.busy,
                  child: dragHandle,
                )
              else
                dragHandle,
            ],
          ),
        ),
      );

      return Column(
        key: ValueKey('addr_${entry.id}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (index > 0) Container(height: 1, color: theme.line),
          rowContent,
        ],
      );
    }

    final Widget rowsWidget = canReorder
        ? ReorderableList(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: addresses.length,
            onReorder: (oldIdx, newIdx) =>
                widget.onReorderAddress?.call(oldIdx, newIdx),
            proxyDecorator: (child, index, animation) => DecoratedBox(
              decoration: BoxDecoration(
                color: PhoneColors.card(theme),
                borderRadius: BorderRadius.circular(r),
              ),
              child: child,
            ),
            itemBuilder: (_, i) => buildRow(i, inReorderable: true),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < addresses.length; i++) buildRow(i),
            ],
          );

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: PhoneColors.card(theme),
        borderRadius: BorderRadius.circular(r),
        border: theme.isPaper ? Border.all(color: theme.line, width: 1) : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          rowsWidget,
          if (addresses.isNotEmpty) Container(height: 1, color: theme.line),
          GestureDetector(
            key: const Key('ev_phone_login_add_addr_btn'),
            behavior: HitTestBehavior.opaque,
            onTap: state.busy ? null : widget.onAddAddress,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    EvIcon(
                      EvIcons.plus,
                      size: 22,
                      color: PhoneColors.brand(theme),
                      active: false,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        '备用地址',
                        style: PhoneText.body(
                          theme,
                          size: 16,
                          color: PhoneColors.brand(theme),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerErrorAlert(
    EvTheme theme,
    String title,
    String? detail,
  ) {
    final err = PhoneColors.destructive(theme);
    return Container(
      key: const Key('ev_phone_login_server_err_alert'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: err.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EvIcon(EvIcons.alert, size: 22, color: err, active: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: PhoneText.body(
                    theme,
                    size: 15,
                    weight: FontWeight.w700,
                  ),
                ),
                if (detail != null && detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCertCard(
    EvTheme theme,
    PhoneLoginState state,
    PhoneLoginCertChallenge cert,
  ) {
    final warn = PhoneColors.warning(theme);
    return Container(
      key: const Key('ev_phone_login_cert_box'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: warn.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EvIcon(EvIcons.shield, size: 22, color: warn, active: false),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '自签名证书',
                  style: PhoneText.body(
                    theme,
                    size: 16,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '确认这是你自己的服务器（${cert.host}）再信任。',
            style: PhoneText.body(
              theme,
              size: 14,
              color: PhoneColors.subtle(theme),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            key: const Key('ev_phone_login_cert_fp'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: PhoneColors.secondary(theme),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              cert.fingerprint,
              style: PhoneText.body(theme, size: 14, tabular: true)
                  .copyWith(fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: PhoneButton(
                  key: const Key('ev_phone_login_cert_cancel_btn'),
                  label: '取消',
                  height: 44,
                  expand: true,
                  style: PhoneButtonStyle.secondary,
                  onTap: state.busy ? null : widget.onCancelCert,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PhoneButton(
                  key: const Key('ev_phone_login_cert_trust_btn'),
                  label: state.busy ? '连接中…' : '信任',
                  height: 44,
                  expand: true,
                  style: PhoneButtonStyle.primary,
                  onTap: state.busy ? null : widget.onTrustCert,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUserStage(BuildContext context, EvTheme theme) {
    final state = widget.state;
    final media = MediaQuery.of(context);
    final safeTop = media.padding.top;
    final safeBottom = media.padding.bottom;
    final kbBottom = media.viewInsets.bottom;

    return Column(
      key: const Key('ev_phone_login_user_stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: 16 + (kbBottom > 0 ? 12 : 0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    PhoneMetrics.topBarPaddingHorizontal,
                    PhoneMetrics.topBarPaddingTop + safeTop,
                    PhoneMetrics.topBarPaddingHorizontal,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: EvIconButton(
                      key: const Key('ev_phone_login_back_btn'),
                      icon: EvIcons.left,
                      size: PhoneMetrics.iconBtnSize,
                      iconSize: 22,
                      semanticLabel: '返回',
                      onPressed: state.busy ? null : widget.onBack,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.serverName.isNotEmpty
                            ? state.serverName
                            : 'Emby 服务器',
                        key: const Key('ev_phone_login_server_name'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PhoneText.title(theme),
                      ),
                      if (state.serverMeta.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          state.serverMeta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PhoneText.meta(theme, size: 15),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 36),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < state.users.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        _buildUserChip(theme, state, state.users[i]),
                      ],
                      if (state.users.isNotEmpty) const SizedBox(width: 4),
                      _buildOtherUserChip(theme, state),
                    ],
                  ),
                ),
                const SizedBox(height: 56),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.manualUserMode) ...[
                        Text(
                          '用户名',
                          style: PhoneText.body(
                            theme,
                            size: 15,
                            color: PhoneColors.subtle(theme),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildInputBox(
                          theme,
                          icon: EvIcons.user,
                          child: widget.usernameController != null &&
                                  widget.usernameFocusNode != null
                              ? _PhoneTextInput(
                                  key: const Key(
                                    'ev_phone_login_username_input',
                                  ),
                                  controller: widget.usernameController!,
                                  focusNode: widget.usernameFocusNode!,
                                  hintText: '输入用户名',
                                  textInputAction: TextInputAction.next,
                                  readOnly: state.busy,
                                  onSubmitted: (_) =>
                                      widget.passwordFocusNode?.requestFocus(),
                                )
                              : Text(
                                  '输入用户名',
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    color: PhoneColors.faint(theme),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (state.showPasswordField) ...[
                        Text(
                          '密码',
                          style: PhoneText.body(
                            theme,
                            size: 15,
                            color: PhoneColors.subtle(theme),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildInputBox(
                          theme,
                          icon: EvIcons.key,
                          hasError: state.authError != null,
                          trailing: widget.passwordController != null
                              ? GestureDetector(
                                  key: const Key(
                                    'ev_phone_login_pw_toggle_btn',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: EvIcon(
                                      _obscurePassword
                                          ? EvIcons.eye
                                          : EvIcons.eyeOff,
                                      size: 20,
                                      color: PhoneColors.mutedFg(theme),
                                      active: false,
                                    ),
                                  ),
                                )
                              : null,
                          child: widget.passwordController != null &&
                                  widget.passwordFocusNode != null
                              ? _PhoneTextInput(
                                  key: const Key(
                                    'ev_phone_login_password_input',
                                  ),
                                  controller: widget.passwordController!,
                                  focusNode: widget.passwordFocusNode!,
                                  hintText: '输入密码',
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  readOnly: state.busy,
                                  onSubmitted: (_) => widget.onSignIn?.call(),
                                )
                              : Text(
                                  state.passwordMaskPreview ?? '••••••••',
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    tabular: true,
                                  ).copyWith(letterSpacing: 3.2),
                                ),
                        ),
                        if (state.authError != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            key: const Key('ev_phone_login_auth_error'),
                            children: [
                              EvIcon(
                                EvIcons.alert,
                                size: 16,
                                color: PhoneColors.destructive(theme),
                                active: false,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  state.authError!,
                                  style: PhoneText.body(
                                    theme,
                                    size: 14,
                                    color: PhoneColors.destructive(theme),
                                    tabular: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ] else if (state.selectedUser != null) ...[
                        Text(
                          '${state.selectedUser!.name} 无需密码，点击下方直接登录。',
                          style: PhoneText.meta(theme, size: 15),
                        ),
                        if (state.authError != null) ...[
                          const SizedBox(height: 10),
                          Row(
                            key: const Key('ev_phone_login_auth_error'),
                            children: [
                              EvIcon(
                                EvIcons.alert,
                                size: 16,
                                color: PhoneColors.destructive(theme),
                                active: false,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  state.authError!,
                                  style: PhoneText.body(
                                    theme,
                                    size: 14,
                                    color: PhoneColors.destructive(theme),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            kbBottom > 0 ? kbBottom + 16 : 40 + safeBottom,
          ),
          child: PhoneButton(
            key: const Key('ev_phone_login_signin_btn'),
            label: state.busy ? '登录中…' : '登录',
            height: PhoneMetrics.buttonLargeHeight,
            expand: true,
            style: PhoneButtonStyle.primary,
            onTap: state.busy ? null : widget.onSignIn,
          ),
        ),
      ],
    );
  }

  Widget _buildUserChip(
    EvTheme theme,
    PhoneLoginState state,
    PhoneLoginUserOption user,
  ) {
    final selected = !state.manualUserMode && state.selectedUserId == user.id;
    return GestureDetector(
      key: Key('ev_phone_login_user_${user.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: state.busy ? null : () => widget.onSelectUser?.call(user),
      child: SizedBox(
        width: 84,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: theme.ink, width: 3)
                    : null,
              ),
              alignment: Alignment.center,
              child: _PhoneProfileAvatarCircle(
                profileId: user.id,
                size: 64,
                backgroundColor: _profileColor(theme, user.colorSlot),
                avatar: user.avatar,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              user.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: PhoneText.body(
                theme,
                size: 15,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOtherUserChip(EvTheme theme, PhoneLoginState state) {
    final selected = state.manualUserMode;
    return GestureDetector(
      key: const Key('ev_phone_login_other_user_btn'),
      behavior: HitTestBehavior.opaque,
      onTap: state.busy ? null : widget.onSelectOtherUser,
      child: SizedBox(
        width: 84,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? theme.ink : PhoneColors.input(theme),
                  width: selected ? 3 : 1.5,
                ),
              ),
              alignment: Alignment.center,
              child: EvIcon(
                EvIcons.user,
                size: 26,
                color: selected ? theme.ink : PhoneColors.mutedFg(theme),
                active: false,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '其他',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: PhoneText.body(
                theme,
                size: 15,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? theme.ink : PhoneColors.mutedFg(theme),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBox(
    EvTheme theme, {
    required EvIconData icon,
    required Widget child,
    bool hasError = false,
    Widget? trailing,
  }) {
    final border = hasError
        ? Border.all(color: PhoneColors.destructive(theme), width: 1.5)
        : (theme.isPaper
              ? Border.all(color: PhoneColors.input(theme), width: 1)
              : null);
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: theme.isPaper
            ? PhoneColors.card(theme)
            : PhoneColors.secondary(theme),
        borderRadius: BorderRadius.circular(14),
        border: border,
      ),
      child: Row(
        children: [
          EvIcon(icon, size: 20, color: theme.ink, active: false),
          const SizedBox(width: 10),
          Expanded(child: child),
          if (trailing != null) trailing,
        ],
      ),
    );
  }
}

class _PhoneProfileAvatarCircle extends StatelessWidget {
  const _PhoneProfileAvatarCircle({
    required this.profileId,
    required this.size,
    required this.backgroundColor,
    this.avatar,
  });

  final String profileId;
  final double size;
  final Color backgroundColor;
  final ImageProvider<Object>? avatar;

  @override
  Widget build(BuildContext context) {
    final fallback = PhoneAvatar(
      profileId: profileId,
      size: size,
      backgroundColor: backgroundColor,
    );
    if (avatar == null) return fallback;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Image(
          image: avatar!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

class _PhoneTextInput extends StatelessWidget {
  const _PhoneTextInput({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    this.obscureText = false,
    this.readOnly = false,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final bool obscureText;
  final bool readOnly;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final style = PhoneText.body(theme, size: 16);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (_, value, _) => Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (value.text.isEmpty)
            IgnorePointer(
              child: Text(
                hintText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PhoneText.body(
                  theme,
                  size: 16,
                  color: PhoneColors.faint(theme),
                ),
              ),
            ),
          EditableText(
            controller: controller,
            focusNode: focusNode,
            style: style,
            cursorColor: PhoneColors.brand(theme),
            backgroundCursorColor: PhoneColors.secondary(theme),
            selectionColor: PhoneColors.brand(theme).withValues(alpha: 0.28),
            obscureText: obscureText,
            autocorrect: false,
            enableSuggestions: false,
            readOnly: readOnly,
            keyboardType: keyboardType ?? TextInputType.text,
            textInputAction: textInputAction,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
          ),
        ],
      ),
    );
  }
}
