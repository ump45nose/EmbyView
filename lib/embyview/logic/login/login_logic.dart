import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/common.dart';
import '../../contracts/preferences.dart';
// W4.3: the existing shared backend/model contract stays in its original file.
import '../../ui/login/ev_login_models.dart';
import 'login_state.dart';

export 'login_state.dart';

/// Shared login steps. [state] exposes step, discovered servers, discovery/busy
/// flags, address, connected server, users, selected user, manual login mode,
/// certificate challenge, connection failure, auth error and remember-password.
/// [LoginState.displayServerName] resolves the Mac server alias from preferences.
/// [initialize] starts discovery and bootstraps a saved users/pass route;
/// [discover], [connect], [retryConnection], [editAddress], [trustCertificate],
/// [cancelCertificate], [switchServer] and [handleBack] navigate the flow.
/// [activateUser], [activateOtherUser], [submitPassword] and
/// [setRememberPassword] authenticate; onSignedIn signals successful completion.
/// Only the existing backend is needed before authentication; no account-scoped
/// services are read here. Text editing (including clearing passwords on step changes), focus and
/// navigation are presentation concerns. No playback refresh is needed.
final class LoginLogic extends ChangeNotifier {
  LoginLogic({
    required this.backend,
    this.preferences,
    this.useOrderedAddresses = false,
    List<String>? initialAddresses,
    EvLoginStep initialStep = EvLoginStep.server,
    this.initialServerId,
    String? initialAddress,
    EvConnectedServer? initialServer,
    List<EvDiscoveredServer>? initialDiscoveredServers,
    List<EvLoginUser> initialUsers = const [],
    EvLoginUser? initialSelectedUser,
    EvCertChallenge? initialCertChallenge,
    EvConnectFailure? initialFailure,
    bool initialRememberPassword = true,
    this.onSignedIn,
  }) : _hasInitialAddresses =
           initialAddresses != null || initialAddress != null,
       _scanOnInitialize = initialDiscoveredServers == null,
       _state = LoginState(
         step:
             (initialStep == EvLoginStep.cert &&
                     initialCertChallenge == null) ||
                 (initialStep == EvLoginStep.fail && initialFailure == null)
             ? EvLoginStep.server
             : initialStep,
         address:
             initialAddress ??
             initialCertChallenge?.address ??
             initialFailure?.address ??
             '',
         addresses:
             initialAddresses ??
             [
               if (initialAddress?.trim().isNotEmpty == true)
                 initialAddress!.trim(),
             ],
         server: initialServer,
         users: initialUsers,
         discovered: initialDiscoveredServers ?? const [],
         selectedUser:
             initialSelectedUser ??
             (initialStep == EvLoginStep.pass
                 ? _preferredUser(initialUsers)
                 : null),
         cert: initialCertChallenge,
         failure: initialFailure,
         rememberPassword: initialRememberPassword,
       );

  final EvLoginBackend backend;
  final EmbyViewPreferences? preferences;
  final bool useOrderedAddresses;
  final bool _hasInitialAddresses;
  List<String> _orderedAddresses = const [];
  final String? initialServerId;
  final bool _scanOnInitialize;
  final VoidCallback? onSignedIn;
  LoginState _state;
  LoginState get state => _state;
  bool _disposed = false, _initialized = false;
  int _generation = 0, _scanGeneration = 0;
  StreamSubscription<List<EvDiscoveredServer>>? _discovery;

  static EvLoginUser? _preferredUser(List<EvLoginUser> users) =>
      users.where((u) => u.hasPassword).firstOrNull ?? users.firstOrNull;
  bool get _blocked => _disposed || state.busy;
  bool _current(int token) => !_disposed && token == _generation;
  bool _currentScan(int token) => !_disposed && token == _scanGeneration;
  void _emit(LoginState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> initialize() async {
    if (_disposed || _initialized) return;
    _initialized = true;
    if (_scanOnInitialize) unawaited(discover());
    if ((state.step == EvLoginStep.users || state.step == EvLoginStep.pass) &&
        (state.server == null || state.users.isEmpty)) {
      await _bootstrap();
    } else if (useOrderedAddresses &&
        !_hasInitialAddresses &&
        (state.step == EvLoginStep.server ||
            state.step == EvLoginStep.users ||
            state.step == EvLoginStep.pass)) {
      await _restoreAddresses();
    }
  }

  List<String> _savedAddresses(EvConnectedServer server) {
    final entries = preferences?.current.serverAddresses[server.id];
    if (entries != null && entries.isNotEmpty) {
      return entries.map((entry) => entry.url).toList();
    }
    return server.addresses.isNotEmpty ? server.addresses : [server.address];
  }

  Future<void> _restoreAddresses() async {
    if (_blocked) return;
    final token = ++_generation;
    _emit(state.copyWith(busy: true));
    try {
      final server =
          state.server ??
          await backend.loadSavedServer(
            serverId: initialServerId,
            preferActive: true,
          );
      if (!_current(token)) return;
      if (server != null &&
          (initialServerId == null || server.id == initialServerId)) {
        _emit(state.copyWith(addresses: _savedAddresses(server), busy: false));
      } else {
        _emit(state.copyWith(busy: false));
      }
    } catch (_) {
      if (_current(token)) _emit(state.copyWith(busy: false));
    }
  }

  Future<void> discover() async {
    if (_blocked) return;
    final token = ++_scanGeneration;
    final previous = _discovery;
    _discovery = null;
    _emit(state.copyWith(discovering: true));
    unawaited(previous?.cancel());
    try {
      _discovery = backend.discoverServers().listen(
        (servers) {
          if (_currentScan(token)) _emit(state.copyWith(discovered: servers));
        },
        onError: (Object error) {
          if (_currentScan(token)) _emit(state.copyWith(discovering: false));
        },
        onDone: () {
          if (_currentScan(token)) {
            _discovery = null;
            _emit(state.copyWith(discovering: false));
          }
        },
      );
    } catch (_) {
      if (_currentScan(token)) _emit(state.copyWith(discovering: false));
    }
  }

  Future<void> _bootstrap() async {
    if (_blocked) return;
    final token = ++_generation;
    _emit(state.copyWith(busy: true));
    try {
      final server =
          state.server ??
          await backend.loadSavedServer(
            serverId: initialServerId,
            preferActive: useOrderedAddresses,
          );
      if (!_current(token)) return;
      if (server == null) {
        _emit(state.copyWith(busy: false, step: EvLoginStep.server));
        return;
      }
      if (useOrderedAddresses &&
          !_hasInitialAddresses &&
          (initialServerId == null || server.id == initialServerId)) {
        _emit(state.copyWith(addresses: _savedAddresses(server)));
      }
      final users = await backend.loadUsers(server);
      if (!_current(token)) return;
      _emit(
        state.copyWith(
          server: server,
          users: users,
          busy: false,
          selectedUser: users.isEmpty
              ? null
              : state.selectedUser ??
                    (state.step == EvLoginStep.pass
                        ? _preferredUser(users)
                        : null),
          manualUserMode: users.isEmpty,
          step: users.isEmpty ? EvLoginStep.pass : state.step,
        ),
      );
    } catch (_) {
      if (_current(token)) {
        // Mac ends loading silently; TV also returns to server if none exists.
        _emit(
          state.copyWith(
            busy: false,
            step: state.server == null ? EvLoginStep.server : state.step,
          ),
        );
      }
    }
  }

  Future<void> connect(String rawAddress) async {
    final address = rawAddress.trim();
    if (_blocked || address.isEmpty) return;
    _orderedAddresses = const [];
    await _runConnect(
      address,
      () => backend.connectServer(address),
      '无法连接服务器。请确认 NAS 已开机、地址和端口没写错（Emby 默认 8096，HTTPS 是 8920）。',
    );
  }

  /// Attempts the nonempty addresses in order, with one busy period for the
  /// whole sequence. On a challenge, retain the cursor until trust/cancel.
  Future<void> connectAddresses(List<String> rawAddresses) async {
    if (_blocked) return;
    final addresses = rawAddresses
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList();
    if (addresses.isEmpty) return;
    _orderedAddresses = List.unmodifiable(addresses);
    await _runOrderedConnect(0, const []);
  }

  Future<void> connectDiscoveredAddress(String address) =>
      connectAddresses([address]);

  Future<void> _runOrderedConnect(
    int start,
    List<EvLoginAddressAttempt> previous, {
    EvCertChallenge? trusted,
  }) async {
    final token = ++_generation;
    final addresses = _orderedAddresses;
    final attempts = [...previous];
    _emit(
      state.copyWith(
        busy: true,
        cert: null,
        failure: null,
        authError: null,
        addressAttempts: attempts,
        addresses: addresses,
      ),
    );
    for (var i = start; i < addresses.length; i++) {
      if (!_current(token)) return;
      final address = addresses[i];
      EvServerConnectResult result;
      try {
        if (parseEmbyServerAddress(address) == null) {
          result = EvServerConnectFailure(
            EvConnectFailure(
              address: address,
              reason: '地址格式不正确。',
              kind: EvConnectFailureKind.invalidAddress,
            ),
          );
        } else {
          result = await (i == start && trusted != null
              ? backend.trustCertificateAndConnect(trusted)
              : backend.connectServer(address));
        }
      } catch (e) {
        result = EvServerConnectFailure(
          EvConnectFailure(
            address: address,
            reason: e is EmbyViewFailure ? e.reason : '无法连接服务器。',
            statusCode: e is EmbyViewFailure ? e.httpStatus : null,
            kind: e is EmbyViewFailure && e.httpStatus != null
                ? EvConnectFailureKind.http
                : EvConnectFailureKind.other,
          ),
        );
      }
      if (!_current(token)) return;
      attempts.add(EvLoginAddressAttempt(address, result));
      switch (result) {
        case EvServerConnectSuccess(:final server, :final users):
          try {
            // Keep the resolved address in its original slot; never promote it.
            final saved = [...addresses];
            saved[i] = server.address;
            await backend.saveServerAddresses(
              server,
              saved,
              preferences: preferences,
            );
          } catch (e) {
            if (!_current(token)) return;
            _emit(
              state.copyWith(
                busy: false,
                step: EvLoginStep.fail,
                address: address,
                addressAttempts: attempts,
                failure: EvConnectFailure(
                  address: address,
                  reason: e is EmbyViewFailure ? e.reason : '无法保存服务器地址，请重试。',
                ),
              ),
            );
            return;
          }
          if (!_current(token)) return;
          _emit(
            state.copyWith(
              busy: false,
              server: server,
              users: users,
              address: server.address,
              selectedUser: null,
              manualUserMode: users.isEmpty,
              cert: null,
              failure: null,
              addressAttempts: attempts,
              step: users.isEmpty ? EvLoginStep.pass : EvLoginStep.users,
            ),
          );
          return;
        case EvServerConnectUntrustedCert(:final challenge):
          _emit(
            state.copyWith(
              busy: false,
              cert: challenge,
              address: challenge.address,
              addressAttempts: attempts,
              step: EvLoginStep.cert,
            ),
          );
          return;
        case EvServerConnectFailure():
          _emit(state.copyWith(address: address, addressAttempts: attempts));
      }
    }
    if (!_current(token)) return;
    _emit(
      state.copyWith(
        busy: false,
        step: EvLoginStep.fail,
        failure: (attempts.last.result as EvServerConnectFailure).failure,
      ),
    );
  }

  Future<void> trustCertificate() async {
    final cert = state.cert;
    if (_blocked || cert == null) return;
    if (_orderedAddresses.isNotEmpty && state.addressAttempts.isNotEmpty) {
      final previous = state.addressAttempts
          .take(state.addressAttempts.length - 1)
          .toList();
      await _runOrderedConnect(previous.length, previous, trusted: cert);
      return;
    }
    await _runConnect(
      cert.address,
      () => backend.trustCertificateAndConnect(cert),
      '信任证书后仍无法连接服务器。请检查地址和端口（Emby 默认 8096，HTTPS 是 8920）。',
    );
  }

  Future<void> _runConnect(
    String address,
    Future<EvServerConnectResult> Function() operation,
    String fallback,
  ) async {
    final token = ++_generation;
    _emit(
      state.copyWith(
        busy: true,
        authError: null,
        address: address,
        addressAttempts: const [],
      ),
    );
    try {
      final result = await operation();
      if (!_current(token)) return;
      switch (result) {
        case EvServerConnectSuccess(:final server, :final users):
          _emit(
            state.copyWith(
              busy: false,
              server: server,
              users: users,
              selectedUser: null,
              manualUserMode: users.isEmpty,
              cert: null,
              failure: null,
              authError: null,
              step: users.isEmpty ? EvLoginStep.pass : EvLoginStep.users,
            ),
          );
        case EvServerConnectUntrustedCert(:final challenge):
          _emit(
            state.copyWith(
              busy: false,
              cert: challenge,
              failure: null,
              address: challenge.address,
              step: EvLoginStep.cert,
            ),
          );
        case EvServerConnectFailure(:final failure):
          _emit(
            state.copyWith(
              busy: false,
              cert: null,
              failure: failure,
              step: EvLoginStep.fail,
            ),
          );
      }
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(
            busy: false,
            cert: null,
            failure: EvConnectFailure(
              address: formatServerAddressForDisplay(address),
              reason: e is EmbyViewFailure ? e.reason : fallback,
            ),
            step: EvLoginStep.fail,
          ),
        );
      }
    }
  }

  Future<void> retryConnection({String? address}) {
    final edited = address?.trim() ?? '';
    if (edited.isNotEmpty) return connect(edited);
    if (_orderedAddresses.isNotEmpty)
      return connectAddresses(_orderedAddresses);
    return connect(
      state.address.trim().isNotEmpty
          ? state.address
          : state.failure?.address ?? '',
    );
  }

  /// Updates the phone's editable list without making network requests.
  void editAddresses(List<String> addresses) {
    if (_blocked) return;
    _orderedAddresses = const [];
    _emit(
      state.copyWith(
        addresses: addresses,
        cert: null,
        failure: null,
        addressAttempts: const [],
        step: EvLoginStep.server,
      ),
    );
  }

  void cancelCertificate() => editAddress();
  void editAddress() {
    if (_blocked) return;
    _orderedAddresses = const [];
    _emit(
      state.copyWith(
        cert: null,
        failure: null,
        addressAttempts: const [],
        step: EvLoginStep.server,
      ),
    );
  }

  void switchServer() {
    if (_blocked) return;
    _orderedAddresses = const [];
    _emit(
      state.copyWith(
        selectedUser: null,
        manualUserMode: false,
        authError: null,
        cert: null,
        failure: null,
        addressAttempts: const [],
        step: EvLoginStep.server,
      ),
    );
    if (state.discovered.isEmpty) unawaited(discover());
  }

  bool handleBack() {
    if (_blocked) return true;
    switch (state.step) {
      case EvLoginStep.pass:
        _emit(
          state.copyWith(
            selectedUser: null,
            manualUserMode: false,
            authError: null,
            step: EvLoginStep.users,
          ),
        );
      case EvLoginStep.cert || EvLoginStep.fail:
        editAddress();
      case EvLoginStep.users:
        switchServer();
      case EvLoginStep.server:
        return false;
    }
    return true;
  }

  Future<void> activateUser(EvLoginUser user) async {
    if (_blocked) return;
    if (!user.hasPassword) {
      await _signInUser(user);
    } else {
      _emit(
        state.copyWith(
          selectedUser: user,
          manualUserMode: false,
          authError: null,
          step: EvLoginStep.pass,
        ),
      );
    }
  }

  void activateOtherUser() {
    if (_blocked) return;
    _emit(
      state.copyWith(
        selectedUser: null,
        manualUserMode: true,
        authError: null,
        step: EvLoginStep.pass,
      ),
    );
  }

  void setRememberPassword(bool value) {
    if (!_blocked) _emit(state.copyWith(rememberPassword: value));
  }

  Future<void> submitPassword({
    String username = '',
    required String password,
  }) async {
    if (_blocked || state.step != EvLoginStep.pass) return;
    if (!state.manualUserMode) {
      final user = state.selectedUser;
      if (user != null) await _signInUser(user, password: password);
      return;
    }
    final server = state.server;
    if (server == null) {
      switchServer();
      return;
    }
    final name = username.trim();
    if (name.isEmpty) {
      _emit(state.copyWith(authError: '请先输入用户名。'));
      return;
    }
    await _authenticate(
      () => backend.signInManually(
        server: server,
        username: name,
        password: password,
        rememberPassword: state.rememberPassword,
      ),
      '登录失败，请检查用户名和密码。',
    );
  }

  Future<void> _signInUser(EvLoginUser user, {String? password}) async {
    final server = state.server;
    if (server == null) {
      switchServer();
      return;
    }
    await _authenticate(
      () => backend.signInWithUser(
        server: server,
        user: user,
        password: password,
        rememberPassword: state.rememberPassword,
      ),
      '登录失败，请检查密码后重试。',
      user: user,
    );
  }

  Future<void> _authenticate(
    Future<void> Function() operation,
    String fallback, {
    EvLoginUser? user,
  }) async {
    final token = ++_generation;
    _emit(state.copyWith(busy: true, authError: null));
    try {
      await operation();
    } catch (e) {
      if (_current(token)) {
        _emit(
          state.copyWith(
            busy: false,
            selectedUser: user,
            manualUserMode: user == null,
            step: EvLoginStep.pass,
            authError: e is EmbyViewFailure ? e.reason : fallback,
            authFailure: e is EvAuthFailure
                ? e
                : EvAuthFailure(
                    e is EmbyViewFailure ? e.reason : fallback,
                    kind: e is EmbyViewFailure && e.httpStatus == 401
                        ? EvAuthFailureKind.invalidCredentials
                        : EvAuthFailureKind.other,
                    statusCode: e is EmbyViewFailure ? e.httpStatus : null,
                  ),
          ),
        );
      }
      return;
    }
    if (!_current(token)) return;
    _emit(state.copyWith(busy: false));
    if (_current(token)) onSignedIn?.call();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    ++_scanGeneration;
    unawaited(_discovery?.cancel());
    super.dispose();
  }
}
