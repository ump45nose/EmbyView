import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/accounts.dart';
import '../../../contracts/services.dart';
import '../../../logic/users/users_logic.dart';
import 'phone_users_mapping.dart';
import 'phone_users_page.dart';

/// Stateful wiring view connecting shared [UsersLogic] to [PhoneUsersPage].
class PhoneUsersView extends StatefulWidget {
  const PhoneUsersView({
    super.key,
    required this.services,
    this.onBack,
    this.onSelected,
    this.onSignedOut,
    this.onAddUser,
    this.onSwitchServer,
    this.onCloseActivePlayer,
  });

  final EmbyViewServices services;
  final VoidCallback? onBack;
  final ValueChanged<AccountProfile>? onSelected;
  final VoidCallback? onSignedOut;
  final VoidCallback? onAddUser;
  final VoidCallback? onSwitchServer;

  /// Closes any active playback session before switching user or signing out.
  final VoidCallback? onCloseActivePlayer;

  @override
  State<PhoneUsersView> createState() => PhoneUsersViewState();
}

class PhoneUsersViewState extends State<PhoneUsersView> {
  late UsersLogic _logic;
  UsersState? _prevState;
  final _passwordCtrl = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'phone_users_password');

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _initLogic() {
    _logic = UsersLogic(
      services: widget.services,
      onSelected: (profile) => widget.onSelected?.call(profile),
      onSignedOut: () => widget.onSignedOut?.call(),
      onAddUser: widget.onAddUser,
      onSwitchServer: widget.onSwitchServer,
    );
    _prevState = _logic.state;
    _logic.addListener(_onLogicChanged);
  }

  @override
  void didUpdateWidget(PhoneUsersView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_logic.sameAccounts(widget.services)) {
      _logic.removeListener(_onLogicChanged);
      _logic.dispose();
      _initLogic();
    }
  }

  void _onLogicChanged() {
    final prev = _prevState;
    final next = _logic.state;
    _prevState = next;
    if (prev == null) return;

    final prevPw =
        prev.formMode == UsersFormMode.password && prev.passwordProfile != null;
    final nextPw =
        next.formMode == UsersFormMode.password && next.passwordProfile != null;
    if (!prevPw && nextPw) {
      _passwordCtrl.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _passwordFocus.requestFocus();
      });
    } else if (prevPw && !nextPw) {
      _passwordCtrl.clear();
    }
  }

  bool handleBack() => _logic.handleBack();

  Future<void> _selectProfile(PhoneUserProfile uiProfile) async {
    final target = _logic.state.profiles
        .where((p) => p.id == uiProfile.id)
        .firstOrNull;
    if (target == null) return;
    final isSame =
        _logic.state.snapshot.current?.id == target.id &&
        _logic.state.snapshot.phase == AccountPhase.signedIn;
    if (!isSame) {
      widget.onCloseActivePlayer?.call();
    }
    await _logic.activateProfile(target);
  }

  void _requestRemove(PhoneUserProfile uiProfile) {
    final target = _logic.state.profiles
        .where((p) => p.id == uiProfile.id)
        .firstOrNull;
    if (target != null) _logic.requestRemove(target);
  }

  Future<void> _confirmRemove() async {
    final confirmId = _logic.state.confirmRemoveProfileId;
    if (confirmId != null && confirmId == _logic.state.snapshot.current?.id) {
      widget.onCloseActivePlayer?.call();
    }
    await _logic.confirmRemove();
  }

  Future<void> _signOut() async {
    widget.onCloseActivePlayer?.call();
    await _logic.signOut();
  }

  Future<void> _submitPassword() async {
    widget.onCloseActivePlayer?.call();
    await _logic.submitPassword(_passwordCtrl.text);
  }

  @override
  void dispose() {
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    _passwordCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final prefs = widget.services.preferences.current;
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) {
        final s = _logic.state;
        final pwProfile =
            s.formMode == UsersFormMode.password ? s.passwordProfile : null;
        final pageState = mapPhoneUsersState(
          snapshot: s.snapshot,
          profiles: s.profiles,
          manageMode: s.manageMode,
          confirmRemoveProfileId: s.confirmRemoveProfileId,
          busyPhase: s.busyPhase,
          switchingProfileId: s.switchingProfileId,
          statusLabel: s.statusLabel,
          errorMessage: s.errorMessage,
          failedProfile: s.failedProfile,
          passwordProfile: pwProfile,
          preferences: prefs,
          devicePixelRatio: dpr,
        );
        return PhoneUsersPage(
          state: pageState,
          passwordController: _passwordCtrl,
          passwordFocusNode: _passwordFocus,
          onBack: () {
            if (!_logic.handleBack()) {
              widget.onBack?.call();
            }
          },
          onSelectProfile: (p) => unawaited(_selectProfile(p)),
          onAddProfile: _logic.addUser,
          onSwitchServer: _logic.switchServer,
          onToggleManage: _logic.toggleManageMode,
          onRequestRemove: _requestRemove,
          onConfirmRemove: () => unawaited(_confirmRemove()),
          onCancelRemove: _logic.cancelRemove,
          onSignOut: () => unawaited(_signOut()),
          onRetrySwitch: () {
            widget.onCloseActivePlayer?.call();
            unawaited(_logic.retrySwitch());
          },
          onOpenPasswordForFailed: () {
            final failed = _logic.state.failedProfile;
            if (failed != null) _logic.openPasswordForm(failed);
          },
          onSubmitPassword: () => unawaited(_submitPassword()),
          onClosePassword: _logic.closeForm,
        );
      },
    );
  }
}
