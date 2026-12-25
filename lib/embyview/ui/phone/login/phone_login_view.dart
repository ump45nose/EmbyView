import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
import '../../../logic/login/login_logic.dart';
import '../../../logic/login/ev_login_models.dart';
import 'phone_login_mapping.dart';
import 'phone_login_page.dart';

/// Stateful wiring view connecting shared [LoginLogic] to [PhoneLoginPage].
///
/// Manages the editable ordered address list and text editing controllers (passwords stay strictly in
/// the field controller and are passed as parameters to [LoginLogic]).
class PhoneLoginView extends StatefulWidget {
  const PhoneLoginView({
    super.key,
    this.services,
    this.backend,
    this.preferences,
    this.initialStep = EvLoginStep.server,
    this.initialServerId,
    this.initialAddress,
    this.initialAddresses,
    this.initialServer,
    this.initialDiscoveredServers,
    this.initialUsers,
    this.initialSelectedUser,
    this.initialCertChallenge,
    this.initialFailure,
    this.onSignedIn,
    this.onExit,
  });

  final EmbyViewServices? services;
  final EvLoginBackend? backend;
  final EmbyViewPreferences? preferences;
  final EvLoginStep initialStep;
  final String? initialServerId;
  final String? initialAddress;
  final List<String>? initialAddresses;
  final EvConnectedServer? initialServer;
  final List<EvDiscoveredServer>? initialDiscoveredServers;
  final List<EvLoginUser>? initialUsers;
  final EvLoginUser? initialSelectedUser;
  final EvCertChallenge? initialCertChallenge;
  final EvConnectFailure? initialFailure;
  final VoidCallback? onSignedIn;
  final VoidCallback? onExit;

  @override
  State<PhoneLoginView> createState() => PhoneLoginViewState();
}

class PhoneLoginViewState extends State<PhoneLoginView> {
  late LoginLogic _logic;
  LoginState? _prevState;

  int _nextDraftId = 1;
  final List<PhoneLoginAddressDraft> _drafts = [];
  final Map<String, TextEditingController> _addrCtrls = {};
  final Map<String, FocusNode> _addrFocuses = {};

  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _usernameFocus = FocusNode(debugLabel: 'phone_login_username');
  final _passwordFocus = FocusNode(debugLabel: 'phone_login_password');

  String? _highlightedUserId;

  @override
  void initState() {
    super.initState();
    _initLogic();
  }

  void _syncAddressDrafts(List<String> addresses) {
    final urls = addresses.isEmpty ? const [''] : addresses;
    if (listEquals(_drafts.map((d) => d.url).toList(), urls)) return;
    for (final c in _addrCtrls.values) {
      c.dispose();
    }
    for (final f in _addrFocuses.values) {
      f.dispose();
    }
    _addrCtrls.clear();
    _addrFocuses.clear();
    _drafts.clear();
    for (final url in urls) {
      _appendDraft(url);
    }
  }

  void _publishAddressDrafts() =>
      _logic.editAddresses(_drafts.map((d) => d.url).toList());

  PhoneLoginAddressDraft _appendDraft(String url) {
    final id = 'a${_nextDraftId++}';
    final draft = PhoneLoginAddressDraft(id: id, url: url);
    _drafts.add(draft);
    _addrCtrls[id] = TextEditingController(text: url);
    _addrFocuses[id] = FocusNode(debugLabel: 'phone_login_addr_$id');
    return draft;
  }

  void _initLogic() {
    final effectiveStep =
        (widget.initialStep == EvLoginStep.users ||
                widget.initialStep == EvLoginStep.pass) &&
            widget.initialServer == null &&
            widget.backend == null
        ? EvLoginStep.server
        : widget.initialStep;

    _logic = LoginLogic(
      useOrderedAddresses: true,
      initialAddresses: widget.initialAddresses,
      preferences: widget.preferences ?? widget.services?.preferences,
      backend:
          widget.backend ??
          EvDemoLoginBackend(
            discovered: widget.initialDiscoveredServers ?? const [],
            defaultServer: widget.initialServer ?? EvLoginDemoData.server,
            users: widget.initialUsers ?? EvLoginDemoData.users,
          ),
      initialStep: effectiveStep,
      initialServerId: widget.initialServerId,
      initialAddress: widget.initialAddress,
      initialServer: widget.initialServer,
      initialDiscoveredServers: widget.initialDiscoveredServers,
      initialUsers: widget.initialUsers ?? const [],
      initialSelectedUser: widget.initialSelectedUser,
      initialCertChallenge: widget.initialCertChallenge,
      initialFailure: widget.initialFailure,
      onSignedIn: () => widget.onSignedIn?.call(),
    );
    _syncAddressDrafts(_logic.state.addresses);
    _prevState = _logic.state;
    _logic.addListener(_onLogicChanged);
    _syncDefaultSelectedUser(_logic.state);
    if (widget.backend != null) {
      unawaited(_logic.initialize());
    }
  }

  void _syncDefaultSelectedUser(LoginState st) {
    if (st.step == EvLoginStep.users &&
        st.users.isNotEmpty &&
        !st.manualUserMode &&
        st.selectedUser == null) {
      final firstWithPw = st.users.where((u) => u.hasPassword).firstOrNull;
      if (firstWithPw != null) {
        _highlightedUserId = firstWithPw.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _logic.state.step == EvLoginStep.users &&
              !_logic.state.busy) {
            unawaited(_logic.activateUser(firstWithPw));
          }
        });
      } else {
        _highlightedUserId = st.users.first.id;
      }
    }
  }

  void _onLogicChanged() {
    final prev = _prevState;
    final next = _logic.state;
    _prevState = next;
    if (prev == null) return;
    if (!listEquals(prev.addresses, next.addresses)) {
      _syncAddressDrafts(next.addresses);
    }

    if (prev.step != next.step) {
      _passwordCtrl.clear();
      if (next.step == EvLoginStep.users) {
        _syncDefaultSelectedUser(next);
      } else if (next.step == EvLoginStep.pass) {
        if (next.manualUserMode && !prev.manualUserMode) {
          _usernameCtrl.clear();
        }
        _highlightedUserId = next.selectedUser?.id;
      }
    } else if (next.step == EvLoginStep.users &&
        prev.users.isEmpty &&
        next.users.isNotEmpty) {
      _syncDefaultSelectedUser(next);
    } else if (next.step == EvLoginStep.pass) {
      if (prev.selectedUser?.id != next.selectedUser?.id ||
          prev.manualUserMode != next.manualUserMode) {
        _passwordCtrl.clear();
        _highlightedUserId = next.selectedUser?.id;
      }
    }
  }

  bool handleBack() {
    if (_logic.state.busy) return true;
    final st = _logic.state;
    if (st.step == EvLoginStep.users || st.step == EvLoginStep.pass) {
      _logic.switchServer();
      return true;
    }
    if (st.step == EvLoginStep.cert || st.step == EvLoginStep.fail) {
      _logic.editAddress();
      return true;
    }
    if (widget.onExit != null) {
      widget.onExit!();
      return true;
    }
    return false;
  }

  void _addBackupAddress() {
    if (_logic.state.busy) return;
    setState(() {
      final draft = _appendDraft('');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _addrFocuses[draft.id]?.requestFocus();
      });
    });
    _publishAddressDrafts();
  }

  void _removeAddress(int index) {
    if (_logic.state.busy) return;
    if (_drafts.length <= 1 || index < 0 || index >= _drafts.length) return;
    setState(() {
      final removed = _drafts.removeAt(index);
      _addrCtrls.remove(removed.id)?.dispose();
      _addrFocuses.remove(removed.id)?.dispose();
    });
    _publishAddressDrafts();
  }

  void _reorderAddress(int oldIndex, int newIndex) {
    if (_logic.state.busy) return;
    if (oldIndex < 0 || oldIndex >= _drafts.length) return;
    setState(() {
      var target = newIndex;
      if (oldIndex < target) target -= 1;
      target = target.clamp(0, _drafts.length - 1);
      final item = _drafts.removeAt(oldIndex);
      _drafts.insert(target, item);
    });
    _publishAddressDrafts();
  }

  void _onAddressChanged(int index, String value) {
    if (index < 0 || index >= _drafts.length || _logic.state.busy) return;
    setState(() {
      _drafts[index] = _drafts[index].copyWith(url: value, clearError: true);
    });
    _publishAddressDrafts();
  }

  void _onSelectDiscoveredServer(PhoneLoginDiscoveredServer server) {
    if (_logic.state.busy) return;
    unawaited(_logic.connectDiscoveredAddress(server.address));
  }

  Future<void> _connectOrderedAddresses() async {
    if (_logic.state.busy) return;
    setState(() {
      for (var i = 0; i < _drafts.length; i++) {
        final url = (_addrCtrls[_drafts[i].id]?.text ?? _drafts[i].url).trim();
        _drafts[i] = _drafts[i].copyWith(url: url, clearError: true);
      }
    });
    final addresses = _drafts
        .map((d) => d.url)
        .where((url) => url.isNotEmpty)
        .toList();
    if (addresses.isEmpty) {
      _logic.editAddress();
      setState(() {
        if (_drafts.isNotEmpty) {
          _drafts[0] = _drafts[0].copyWith(error: '请填写服务器地址');
        }
      });
      return;
    }
    await _logic.connectAddresses(addresses);
  }

  void _onSelectUser(PhoneLoginUserOption option) {
    if (_logic.state.busy) return;
    final user = _logic.state.users.where((u) => u.id == option.id).firstOrNull;
    if (user == null) return;
    setState(() => _highlightedUserId = user.id);
    if (user.hasPassword) {
      unawaited(_logic.activateUser(user));
    } else if (_logic.state.manualUserMode ||
        _logic.state.step == EvLoginStep.pass) {
      // Switch to passwordless user without immediately firing sign-in until
      // user taps "登录", or sign in directly if already selected.
      unawaited(_logic.activateUser(user));
    }
  }

  void _onSelectOtherUser() {
    if (_logic.state.busy) return;
    _logic.activateOtherUser();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _usernameFocus.requestFocus();
    });
  }

  Future<void> _onSignIn() async {
    if (_logic.state.busy) return;
    final st = _logic.state;
    if (st.manualUserMode) {
      await _logic.submitPassword(
        username: _usernameCtrl.text,
        password: _passwordCtrl.text,
      );
      return;
    }
    if (st.step == EvLoginStep.pass && st.selectedUser != null) {
      await _logic.submitPassword(password: _passwordCtrl.text);
      return;
    }
    final targetId = _highlightedUserId ?? st.users.firstOrNull?.id;
    final user = st.users.where((u) => u.id == targetId).firstOrNull;
    if (user == null) {
      _logic.activateOtherUser();
      return;
    }
    if (!user.hasPassword) {
      await _logic.activateUser(user);
    } else {
      await _logic.activateUser(user);
      if (mounted && _logic.state.step == EvLoginStep.pass) {
        await _logic.submitPassword(password: _passwordCtrl.text);
      }
    }
  }

  @override
  void dispose() {
    _logic.removeListener(_onLogicChanged);
    _logic.dispose();
    for (final c in _addrCtrls.values) {
      c.dispose();
    }
    for (final f in _addrFocuses.values) {
      f.dispose();
    }
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final prefs =
        widget.preferences?.current ?? widget.services?.preferences.current;
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) {
        final s = _logic.state;
        final pageState = mapPhoneLoginState(
          step: s.step,
          addressDrafts: _drafts,
          discovered: s.discovered,
          discovering: s.discovering,
          server: s.server,
          users: s.users,
          selectedUser: s.selectedUser,
          highlightedUserId: _highlightedUserId,
          manualUserMode: s.manualUserMode,
          cert: s.cert,
          failure: s.failure,
          addressAttempts: s.addressAttempts,
          busy: s.busy,
          authError: s.authError,
          authFailure: s.authFailure,
          preferences: prefs,
          devicePixelRatio: dpr,
        );
        return PhoneLoginPage(
          state: pageState,
          addressControllers: _addrCtrls,
          addressFocusNodes: _addrFocuses,
          usernameController: _usernameCtrl,
          usernameFocusNode: _usernameFocus,
          passwordController: _passwordCtrl,
          passwordFocusNode: _passwordFocus,
          onAddAddress: _addBackupAddress,
          onRemoveAddress: _removeAddress,
          onReorderAddress: _reorderAddress,
          onAddressChanged: _onAddressChanged,
          onSelectDiscoveredServer: _onSelectDiscoveredServer,
          onConnect: () => unawaited(_connectOrderedAddresses()),
          onTrustCert: () => unawaited(_logic.trustCertificate()),
          onCancelCert: _logic.cancelCertificate,
          onBack: handleBack,
          onSelectUser: _onSelectUser,
          onSelectOtherUser: _onSelectOtherUser,
          onSignIn: () => unawaited(_onSignIn()),
        );
      },
    );
  }
}
