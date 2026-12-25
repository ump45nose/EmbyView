import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/services.dart';
import 'users_state.dart';

export 'users_state.dart';

String? formatLastUsed(AccountProfile p) {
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

/// Shared local account picker. [state] holds the account snapshot, merged
/// profiles, management/confirmation/form modes, busy/switching/status fields,
/// errors and failed/password profiles. Snapshot changes refresh automatically.
/// [activateProfile], [retrySwitch], [openPasswordForm], [submitPassword],
/// [closeForm], [addUser], [submitSignIn], [toggleManageMode], [requestRemove],
/// [cancelRemove], [confirmRemove], [signOut], [switchServer] and [handleBack]
/// implement the picker actions. onSelected/onSignedOut signal navigation;
/// onAddUser overrides Mac's inline login (TV opens login at users),
/// onSwitchServer opens server login. Use state.snapshot.serverAddress to prefill
/// the inline form if the address field is empty. No playback events are needed.
/// Password and editable fields live in the presentation, not snapshots.
final class UsersLogic extends ChangeNotifier {
  UsersLogic({
    required EmbyViewServices services,
    bool initialManageMode = false,
    this.onSelected,
    this.onSignedOut,
    this.onAddUser,
    this.onSwitchServer,
    this.onManageUsers,
  }) : _accounts = services.accounts,
       _state = UsersState(
         snapshot: _freeze(services.accounts.snapshot),
         manageMode: initialManageMode,
       ) {
    _activeSessionId = state.snapshot.sessionId;
    _activeUserId = state.snapshot.current?.id;
    _subscription = _accounts.changes.listen(_onAccountChanged);
  }

  final EmbyViewAccounts _accounts;
  final ValueChanged<AccountProfile>? onSelected;
  final VoidCallback? onSignedOut, onAddUser, onSwitchServer, onManageUsers;
  UsersState _state;
  UsersState get state => _state;

  /// Whether this logic instance is already bound to [services]'s accounts.
  bool sameAccounts(EmbyViewServices services) =>
      identical(_accounts, services.accounts);
  late final StreamSubscription<AccountSnapshot> _subscription;
  String? _activeSessionId, _activeUserId;
  bool _disposed = false;
  int _generation = 0;

  static AccountSnapshot _freeze(AccountSnapshot s) => AccountSnapshot(
    phase: s.phase,
    current: s.current,
    profiles: List.unmodifiable(s.profiles),
    serverName: s.serverName,
    serverAddress: s.serverAddress,
    activeAddress: s.activeAddress,
    addresses: List.unmodifiable(s.addresses),
    serverVersion: s.serverVersion,
    latencyMs: s.latencyMs,
    triedAddressCount: s.triedAddressCount,
    connection: s.connection,
    sessionId: s.sessionId,
    failure: s.failure,
  );
  bool get _blocked => _disposed || state.busyPhase;
  bool _current(int token) => !_disposed && token == _generation;
  void _emit(UsersState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  UsersState _reset(UsersState s) => s.copyWith(
    busy: false,
    switchingProfileId: null,
    statusText: null,
    errorMessage: null,
    failedProfile: null,
    passwordProfile: null,
    formMode: UsersFormMode.none,
  );

  void _onAccountChanged(AccountSnapshot next) {
    if (_disposed) return;
    var updated = state.copyWith(snapshot: _freeze(next));
    if (!updated.profiles.any((p) => p.id == updated.confirmRemoveProfileId)) {
      updated = updated.copyWith(confirmRemoveProfileId: null);
    }
    final inProgress =
        next.phase == AccountPhase.switching ||
        next.phase == AccountPhase.signingIn;
    // A failed switch may restore the same user under a fresh session identity.
    // Track it even while our own request is in progress (as Mac does).
    if (!inProgress &&
        next.phase == AccountPhase.signedIn &&
        next.failure != null &&
        next.current?.id == _activeUserId) {
      _activeSessionId = next.sessionId;
    }
    if (!inProgress && !state.busy) {
      final switched =
          next.phase == AccountPhase.signedIn &&
          next.failure == null &&
          (next.sessionId != _activeSessionId ||
              next.current?.id != _activeUserId);
      if (switched) {
        ++_generation;
        _activeSessionId = next.sessionId;
        _activeUserId = next.current?.id;
        updated = _reset(updated);
      } else if (next.phase == AccountPhase.signedIn && next.failure == null) {
        updated = updated.copyWith(errorMessage: null, failedProfile: null);
      } else if (next.failure != null) {
        if (next.current?.id == _activeUserId) {
          _activeSessionId = next.sessionId;
        }
        updated = updated.copyWith(
          errorMessage: state.errorMessage ?? next.failure!.reason,
        );
      }
    }
    _emit(updated);
  }

  static bool _needsPassword(EmbyViewFailure f) =>
      const {
        'password_required',
        'auth_required',
        'unauthorized',
        'invalid_credentials',
        'sign_in_failed',
      }.contains(f.code?.toLowerCase()) ||
      f.reason.contains('密码') ||
      f.reason.contains('重新登录');

  Future<void> activateProfile(AccountProfile profile) async {
    if (_blocked || state.manageMode) return;
    if (state.snapshot.current?.id == profile.id &&
        state.snapshot.phase == AccountPhase.signedIn) {
      _emit(_reset(state));
      if (!_disposed) onSelected?.call(profile);
      return;
    }
    await _switch(profile);
  }

  Future<void> retrySwitch() async {
    final profile = state.failedProfile;
    if (profile != null) await _switch(profile);
  }

  void openPasswordForm(AccountProfile profile) {
    if (!_blocked) {
      _emit(
        state.copyWith(
          passwordProfile: profile,
          formMode: UsersFormMode.password,
        ),
      );
    }
  }

  Future<void> submitPassword(String password) async {
    final profile = state.passwordProfile;
    if (profile != null) await _switch(profile, password: password);
  }

  Future<void> _switch(AccountProfile profile, {String? password}) async {
    if (_blocked) return;
    final token = ++_generation;
    _emit(
      state.copyWith(
        busy: true,
        switchingProfileId: profile.id,
        statusText: '正在切换至 ${profile.displayName}…',
        errorMessage: null,
        failedProfile: null,
        formMode: password == null ? UsersFormMode.none : state.formMode,
        passwordProfile: password == null ? null : state.passwordProfile,
      ),
    );
    try {
      await _accounts.switchTo(profile.id, password: password);
    } catch (e) {
      if (!_current(token)) return;
      final failure = e is EmbyViewFailure ? e : null;
      final showPassword =
          password != null || (failure != null && _needsPassword(failure));
      _emit(
        state.copyWith(
          snapshot: _freeze(_accounts.snapshot),
          busy: false,
          switchingProfileId: null,
          statusText: null,
          errorMessage: failure?.reason ?? '切换用户失败，请重试。',
          failedProfile: profile,
          passwordProfile: showPassword ? profile : null,
          formMode: showPassword ? UsersFormMode.password : UsersFormMode.none,
        ),
      );
      return;
    }
    if (_current(token)) _signedIn(token, profile);
  }

  void _signedIn(int token, [AccountProfile? fallback]) {
    final snap = _freeze(_accounts.snapshot);
    final selected = snap.current ?? fallback;
    _activeSessionId = snap.sessionId;
    _activeUserId = selected?.id;
    _emit(_reset(state.copyWith(snapshot: snap)));
    if (_current(token) && selected != null) onSelected?.call(selected);
  }

  void addUser() {
    if (_blocked || state.manageMode) return;
    if (onAddUser != null) {
      onAddUser!();
      return;
    }
    if (state.formMode == UsersFormMode.signIn) {
      closeForm();
      return;
    }
    _emit(
      state.copyWith(
        errorMessage: null,
        failedProfile: null,
        passwordProfile: null,
        formMode: UsersFormMode.signIn,
      ),
    );
  }

  Future<void> submitSignIn({
    required String address,
    required String username,
    required String password,
  }) async {
    if (_blocked || state.formMode != UsersFormMode.signIn) return;
    final uri = Uri.tryParse(address.trim()), name = username.trim();
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      _emit(
        state.copyWith(
          errorMessage: '请填写有效的 Emby 服务器地址（如 http://nas.local:8096）。',
        ),
      );
      return;
    }
    if (name.isEmpty) {
      _emit(state.copyWith(errorMessage: '请填写用户名。'));
      return;
    }
    final token = ++_generation;
    _emit(
      state.copyWith(
        busy: true,
        switchingProfileId: null,
        errorMessage: null,
        failedProfile: null,
        statusText: '正在登录 $name…',
      ),
    );
    try {
      await _accounts.signIn(uri, name, password);
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(
            snapshot: _freeze(_accounts.snapshot),
            busy: false,
            statusText: null,
            errorMessage: e is EmbyViewFailure ? e.reason : '登录失败，请检查信息后重试。',
          ),
        );
      }
      return;
    }
    if (_current(token)) _signedIn(token);
  }

  void closeForm() {
    if (!_blocked) {
      _emit(
        state.copyWith(
          formMode: UsersFormMode.none,
          passwordProfile: null,
          errorMessage: null,
        ),
      );
    }
  }

  void toggleManageMode() {
    if (_blocked) return;
    if (state.manageMode) {
      _emit(state.copyWith(manageMode: false, confirmRemoveProfileId: null));
    } else {
      _emit(
        state.copyWith(
          manageMode: true,
          confirmRemoveProfileId: null,
          formMode: UsersFormMode.none,
          passwordProfile: null,
          errorMessage: null,
          failedProfile: null,
        ),
      );
      if (!_disposed) onManageUsers?.call();
    }
  }

  void requestRemove(AccountProfile profile) {
    if (!_blocked &&
        state.manageMode &&
        state.profiles.any((p) => p.id == profile.id)) {
      _emit(state.copyWith(confirmRemoveProfileId: profile.id));
    }
  }

  void cancelRemove() {
    if (!_blocked) _emit(state.copyWith(confirmRemoveProfileId: null));
  }

  Future<void> confirmRemove() async {
    final profile = state.profiles
        .where((p) => p.id == state.confirmRemoveProfileId)
        .firstOrNull;
    if (_blocked || profile == null) return;
    final wasCurrent = state.snapshot.current?.id == profile.id;
    final token = ++_generation;
    _emit(
      state.copyWith(
        busy: true,
        statusText: '正在移出 ${profile.displayName}…',
        errorMessage: null,
        confirmRemoveProfileId: null,
      ),
    );
    try {
      await _accounts.removeLocalAccount(profile.id);
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(
            snapshot: _freeze(_accounts.snapshot),
            busy: false,
            statusText: null,
            errorMessage: e is EmbyViewFailure ? e.reason : '无法移出本机账号，请重试。',
          ),
        );
      }
      return;
    }
    if (!_current(token)) return;
    var next = state.copyWith(
      snapshot: _freeze(_accounts.snapshot),
      busy: false,
      statusText: null,
    );
    if (!wasCurrent && next.profiles.isEmpty) {
      next = next.copyWith(manageMode: false);
    }
    _emit(next);
    if (_current(token) && wasCurrent) onSignedOut?.call();
  }

  Future<void> signOut() async {
    if (_blocked) return;
    final token = ++_generation;
    _emit(state.copyWith(busy: true, errorMessage: null));
    try {
      await _accounts.signOut();
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(
            snapshot: _freeze(_accounts.snapshot),
            busy: false,
            errorMessage: e is EmbyViewFailure ? e.reason : '退出登录失败，请重试。',
          ),
        );
      }
      return;
    }
    if (!_current(token)) return;
    _emit(
      _reset(
        state.copyWith(
          snapshot: _freeze(_accounts.snapshot),
          manageMode: false,
          confirmRemoveProfileId: null,
        ),
      ),
    );
    if (_current(token)) onSignedOut?.call();
  }

  void switchServer() {
    if (!_blocked) onSwitchServer?.call();
  }

  bool handleBack() {
    if (_blocked) return true;
    if (state.formMode != UsersFormMode.none) {
      closeForm();
    } else if (state.confirmRemoveProfileId != null) {
      cancelRemove();
    } else if (state.manageMode) {
      toggleManageMode();
    } else {
      return false;
    }
    return true;
  }

  /// TV's last-used label, with an injected clock for deterministic rendering.
  static String? lastUsedLabel(AccountProfile p, {DateTime? now}) {
    if (p.lastUsedLabel?.trim().isNotEmpty == true) {
      return p.lastUsedLabel!.trim();
    }
    final dt = p.lastUsedAt;
    if (dt == null) return null;
    final days = (now ?? DateTime.now()).difference(dt).inDays;
    if (days <= 0) return '今天用过';
    if (days == 1) return '昨天用过';
    return days < 30
        ? '$days 天前用过'
        : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} 用过';
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
