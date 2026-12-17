import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

@immutable
class PhoneUserProfile {
  const PhoneUserProfile({
    required this.id,
    required this.name,
    required this.colorSlot,
    this.locked = false,
    this.isCurrent = false,
    this.switching = false,
    this.avatar,
  });

  final String id;
  final String name;
  final int colorSlot;
  final bool locked;
  final bool isCurrent;
  final bool switching;
  final ImageProvider<Object>? avatar;
}

/// Immutable state for [PhoneUsersPage] ("谁在看").
@immutable
class PhoneUsersState {
  const PhoneUsersState({
    this.loading = false,
    this.profiles = const [],
    this.serverName = '家里的 Emby',
    this.manageMode = false,
    this.busy = false,
    this.statusText,
    this.errorMessage,
    this.canRetrySwitch = false,
    this.canEnterPassword = false,
    this.passwordProfileName,
    this.confirmRemoveProfileName,
    this.confirmRemoveIsCurrent = false,
  });

  final bool loading;
  final List<PhoneUserProfile> profiles;
  final String serverName;
  final bool manageMode;
  final bool busy;
  final String? statusText;
  final String? errorMessage;
  final bool canRetrySwitch;
  final bool canEnterPassword;
  final String? passwordProfileName;
  final String? confirmRemoveProfileName;
  final bool confirmRemoveIsCurrent;
}

/// Phone profile picker page ("谁在看", `U1-profiles` / `U1-profiles-loading`,
/// plus manage mode, password sheet, remove confirm sheet, and sign out).
class PhoneUsersPage extends StatefulWidget {
  const PhoneUsersPage({
    super.key,
    required this.state,
    this.passwordController,
    this.passwordFocusNode,
    this.onBack,
    this.onSelectProfile,
    this.onAddProfile,
    this.onSwitchServer,
    this.onToggleManage,
    this.onRequestRemove,
    this.onConfirmRemove,
    this.onCancelRemove,
    this.onSignOut,
    this.onRetrySwitch,
    this.onOpenPasswordForFailed,
    this.onSubmitPassword,
    this.onClosePassword,
  });

  final PhoneUsersState state;
  final TextEditingController? passwordController;
  final FocusNode? passwordFocusNode;
  final VoidCallback? onBack;
  final ValueChanged<PhoneUserProfile>? onSelectProfile;
  final VoidCallback? onAddProfile;
  final VoidCallback? onSwitchServer;
  final VoidCallback? onToggleManage;
  final ValueChanged<PhoneUserProfile>? onRequestRemove;
  final VoidCallback? onConfirmRemove;
  final VoidCallback? onCancelRemove;
  final VoidCallback? onSignOut;
  final VoidCallback? onRetrySwitch;
  final VoidCallback? onOpenPasswordForFailed;
  final VoidCallback? onSubmitPassword;
  final VoidCallback? onClosePassword;

  @override
  State<PhoneUsersPage> createState() => _PhoneUsersPageState();
}

class _PhoneUsersPageState extends State<PhoneUsersPage> {
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier<double>(0);
  bool _obscurePassword = true;

  @override
  void dispose() {
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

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
    final state = widget.state;
    final media = MediaQuery.of(context);
    final safeTop = media.padding.top;
    final safeBottom = media.padding.bottom;
    final kbBottom = media.viewInsets.bottom;
    final showTopBar =
        widget.onBack != null ||
        (widget.onToggleManage != null &&
            !state.loading &&
            state.profiles.isNotEmpty);

    return PhoneSystemUiRegion(
      child: ColoredBox(
        key: const Key('ev_phone_users_page'),
        color: theme.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const PhoneAmbient(),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                      final next = n.metrics.pixels < 0 ? 0.0 : n.metrics.pixels;
                      if ((next - _scrollOffsetNotifier.value).abs() > 0.5) {
                        _scrollOffsetNotifier.value = next;
                      }
                    }
                    return false;
                  },
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(top: 140 + safeTop, bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        state.manageMode ? '管理账号' : '谁在看',
                        key: const Key('ev_phone_users_title'),
                        textAlign: TextAlign.center,
                        style: PhoneText.title(theme),
                      ),
                      if (state.manageMode) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Text(
                            '只移出这台手机上保存的登录，服务器账号不受影响',
                            textAlign: TextAlign.center,
                            style: PhoneText.meta(theme, size: 14),
                          ),
                        ),
                      ],
                      const SizedBox(height: 60),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: _buildGrid(theme, state),
                      ),
                      if (state.statusText != null) ...[
                        const SizedBox(height: 20),
                        Text(
                          state.statusText!,
                          key: const Key('ev_phone_users_status'),
                          textAlign: TextAlign.center,
                          style: PhoneText.meta(theme, size: 15),
                        ),
                      ],
                      if (state.errorMessage != null &&
                          state.passwordProfileName == null)
                        _buildErrorBanner(theme, state),
                    ],
                  ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  (widget.onSignOut != null && !state.loading ? 24 : 44) +
                      safeBottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: PhoneButton(
                        key: const Key('ev_phone_users_switch_server_btn'),
                        label: state.serverName,
                        icon: EvIcons.server,
                        style: PhoneButtonStyle.secondary,
                        height: 44,
                        onTap: state.busy ? null : widget.onSwitchServer,
                      ),
                    ),
                    if (widget.onSignOut != null && !state.loading) ...[
                      const SizedBox(height: 14),
                      GestureDetector(
                        key: const Key('ev_phone_users_sign_out_btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: state.busy ? null : widget.onSignOut,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EvIcon(
                                EvIcons.logout,
                                size: 18,
                                color: PhoneColors.mutedFg(theme),
                                active: false,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '退出登录',
                                style: PhoneText.body(
                                  theme,
                                  size: 15,
                                  color: PhoneColors.mutedFg(theme),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          PhoneTopBarBackdropShield(
            scrollOffsetListenable: _scrollOffsetNotifier,
            rampStart: 4.0,
            rampDistance: 36.0,
            height: showTopBar
                ? PhoneMetrics.topBarPaddingTop +
                    safeTop +
                    PhoneMetrics.iconBtnSize +
                    24.0
                : (safeTop > 0 ? safeTop + 24.0 : 44.0),
          ),
          if (showTopBar)
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              right: PhoneMetrics.topBarPaddingHorizontal,
              top: PhoneMetrics.topBarPaddingTop + safeTop,
              child: Row(
                children: [
                  if (widget.onBack != null)
                    EvIconButton(
                      key: const Key('ev_phone_users_back_btn'),
                      icon: EvIcons.left,
                      size: PhoneMetrics.iconBtnSize,
                      iconSize: 22,
                      semanticLabel: '返回',
                      onPressed: state.busy ? null : widget.onBack,
                    )
                  else
                    const SizedBox(width: PhoneMetrics.iconBtnSize),
                  const Spacer(),
                  if (widget.onToggleManage != null &&
                      !state.loading &&
                      state.profiles.isNotEmpty)
                    EvChip(
                      key: const Key('ev_phone_users_manage_btn'),
                      label: state.manageMode ? '完成' : '管理',
                      selected: state.manageMode,
                      onPressed: state.busy ? null : widget.onToggleManage,
                    ),
                ],
              ),
            ),
          if (state.passwordProfileName != null)
            PhoneBottomSheetOverlay(
              onDismiss: state.busy ? null : widget.onClosePassword,
              child: Padding(
                padding: EdgeInsets.only(bottom: kbBottom),
                child: _buildPasswordSheet(
                  theme,
                  state,
                  state.passwordProfileName!,
                ),
              ),
            ),
          if (state.confirmRemoveProfileName != null)
            PhoneBottomSheetOverlay(
              onDismiss: state.busy ? null : widget.onCancelRemove,
              child: _buildRemoveConfirmSheet(
                theme,
                state,
                state.confirmRemoveProfileName!,
              ),
            ),
        ],
      ),
    ),
    );
  }

  Widget _buildGrid(EvTheme theme, PhoneUsersState state) {
    if (state.loading) {
      return GridView.count(
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 36,
        crossAxisSpacing: 16,
        childAspectRatio: 0.85,
        children: [
          for (var i = 0; i < 4; i++)
            const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PhoneSkeleton(width: 120, height: 120, borderRadius: 60),
                SizedBox(height: 12),
                PhoneSkeleton(width: 70, height: 18, borderRadius: 6),
              ],
            ),
        ],
      );
    }

    return GridView.count(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 36,
      crossAxisSpacing: 16,
      childAspectRatio: 0.85,
      children: [
        for (final p in state.profiles) _buildProfileTile(theme, state, p),
        if (!state.manageMode) _buildAddTile(theme, state),
      ],
    );
  }

  Widget _buildProfileTile(
    EvTheme theme,
    PhoneUsersState state,
    PhoneUserProfile p,
  ) {
    final fallback = PhoneAvatar(
      profileId: p.id,
      size: 120,
      backgroundColor: _profileColor(theme, p.colorSlot),
    );
    final Widget avatarWidget = p.avatar == null
        ? fallback
        : ClipOval(
            child: SizedBox(
              width: 120,
              height: 120,
              child: Image(
                image: p.avatar!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          );

    return GestureDetector(
      key: Key('ev_phone_users_profile_${p.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: state.busy
          ? null
          : () {
              if (state.manageMode) {
                widget.onRequestRemove?.call(p);
              } else {
                widget.onSelectProfile?.call(p);
              }
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                avatarWidget,
                if (p.locked && !state.manageMode)
                  const Positioned(
                    right: 0,
                    bottom: 4,
                    child: PhoneGlass(
                      width: 36,
                      height: 36,
                      borderRadius: 18,
                      child: Center(
                        child: EvIcon(
                          EvIcons.lock,
                          size: 18,
                          active: false,
                        ),
                      ),
                    ),
                  ),
                if (state.manageMode)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      key: Key('ev_phone_users_remove_${p.id}'),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: PhoneColors.destructive(theme),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const EvIcon(
                        EvIcons.trash,
                        size: 18,
                        color: Color(0xFFFFFFFF),
                        active: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            p.switching ? '切换中…' : p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhoneText.body(
              theme,
              size: 18,
              weight: FontWeight.w600,
              color: p.switching ? PhoneColors.brand(theme) : theme.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddTile(EvTheme theme, PhoneUsersState state) {
    return GestureDetector(
      key: const Key('ev_phone_users_add_btn'),
      behavior: HitTestBehavior.opaque,
      onTap: state.busy ? null : widget.onAddProfile,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: PhoneColors.input(theme),
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: EvIcon(
              EvIcons.plus,
              size: 34,
              color: PhoneColors.mutedFg(theme),
              active: false,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '添加',
            style: PhoneText.meta(theme, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(EvTheme theme, PhoneUsersState state) {
    final err = PhoneColors.destructive(theme);
    return Container(
      key: const Key('ev_phone_users_error'),
      margin: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: err.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EvIcon(EvIcons.alert, size: 20, color: err, active: false),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  state.errorMessage!,
                  style: PhoneText.body(theme, size: 14, color: err),
                ),
              ),
            ],
          ),
          if (state.canRetrySwitch || state.canEnterPassword) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (state.canRetrySwitch)
                  Expanded(
                    child: PhoneButton(
                      key: const Key('ev_phone_users_retry_btn'),
                      label: '重试',
                      height: 40,
                      expand: true,
                      style: PhoneButtonStyle.secondary,
                      onTap: state.busy ? null : widget.onRetrySwitch,
                    ),
                  ),
                if (state.canRetrySwitch && state.canEnterPassword)
                  const SizedBox(width: 10),
                if (state.canEnterPassword)
                  Expanded(
                    child: PhoneButton(
                      key: const Key('ev_phone_users_enter_pw_btn'),
                      label: '输入密码',
                      height: 40,
                      expand: true,
                      style: PhoneButtonStyle.primary,
                      onTap: state.busy
                          ? null
                          : widget.onOpenPasswordForFailed,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPasswordSheet(
    EvTheme theme,
    PhoneUsersState state,
    String profileName,
  ) {
    final ctrl = widget.passwordController;
    final focus = widget.passwordFocusNode;
    return Column(
      key: const Key('ev_phone_users_password_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '为 $profileName 输入密码',
          style: PhoneText.section(theme),
        ),
        const SizedBox(height: 16),
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: theme.isPaper
                ? PhoneColors.card(theme)
                : PhoneColors.secondary(theme),
            borderRadius: BorderRadius.circular(14),
            border: state.errorMessage != null
                ? Border.all(color: PhoneColors.destructive(theme), width: 1.5)
                : (theme.isPaper
                      ? Border.all(color: PhoneColors.input(theme), width: 1)
                      : null),
          ),
          child: Row(
            children: [
              EvIcon(EvIcons.key, size: 20, color: theme.ink, active: false),
              const SizedBox(width: 10),
              Expanded(
                child: ctrl != null && focus != null
                    ? ValueListenableBuilder<TextEditingValue>(
                        valueListenable: ctrl,
                        builder: (_, val, _) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            if (val.text.isEmpty)
                              IgnorePointer(
                                child: Text(
                                  '输入密码',
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    color: PhoneColors.faint(theme),
                                  ),
                                ),
                              ),
                            EditableText(
                              key: const Key('ev_phone_users_password_input'),
                              controller: ctrl,
                              focusNode: focus,
                              style: PhoneText.body(theme, size: 16),
                              cursorColor: PhoneColors.brand(theme),
                              backgroundCursorColor: PhoneColors.secondary(
                                theme,
                              ),
                              selectionColor: PhoneColors.brand(
                                theme,
                              ).withValues(alpha: 0.28),
                              obscureText: _obscurePassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              readOnly: state.busy,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) =>
                                  widget.onSubmitPassword?.call(),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: EvIcon(
                    _obscurePassword ? EvIcons.eye : EvIcons.eyeOff,
                    size: 20,
                    color: PhoneColors.mutedFg(theme),
                    active: false,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (state.errorMessage != null) ...[
          const SizedBox(height: 8),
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
                  state.errorMessage!,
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
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: PhoneButton(
                key: const Key('ev_phone_users_pw_cancel_btn'),
                label: '取消',
                height: 48,
                expand: true,
                style: PhoneButtonStyle.secondary,
                onTap: state.busy ? null : widget.onClosePassword,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PhoneButton(
                key: const Key('ev_phone_users_pw_submit_btn'),
                label: state.busy ? '验证中…' : '验证并切换',
                height: 48,
                expand: true,
                style: PhoneButtonStyle.primary,
                onTap: state.busy ? null : widget.onSubmitPassword,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRemoveConfirmSheet(
    EvTheme theme,
    PhoneUsersState state,
    String profileName,
  ) {
    return Column(
      key: const Key('ev_phone_users_remove_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '移出 $profileName？',
          style: PhoneText.section(theme),
        ),
        const SizedBox(height: 10),
        Text(
          state.confirmRemoveIsCurrent
              ? '将退出当前登录并从本机移出，服务器上的账号不受影响。'
              : '只从这台手机移出保存的登录，服务器上的账号不受影响。',
          style: PhoneText.meta(theme, size: 15, height: 1.4),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: PhoneButton(
                key: const Key('ev_phone_users_remove_cancel_btn'),
                label: '取消',
                height: 48,
                expand: true,
                style: PhoneButtonStyle.secondary,
                onTap: state.busy ? null : widget.onCancelRemove,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PhoneButton(
                key: const Key('ev_phone_users_remove_confirm_btn'),
                label: state.busy ? '移出中…' : '移出',
                height: 48,
                expand: true,
                style: PhoneButtonStyle.primary,
                textColor: state.confirmRemoveIsCurrent
                    ? null
                    : PhoneColors.destructive(theme),
                onTap: state.busy ? null : widget.onConfirmRemove,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
