import '../../contracts/accounts.dart';
import '../../contracts/preferences.dart';
import '../../ui/login/ev_login_models.dart';

const _unset = Object();

final class LoginState {
  LoginState({
    this.step = EvLoginStep.server,
    List<EvDiscoveredServer> discovered = const [],
    List<EvLoginUser> users = const [],
    this.server,
    this.selectedUser,
    this.cert,
    this.failure,
    this.address = '',
    this.manualUserMode = false,
    this.rememberPassword = true,
    this.discovering = false,
    this.busy = false,
    this.authError,
    this.authFailure,
    List<EvLoginAddressAttempt> addressAttempts = const [],
    List<String> addresses = const [],
  }) : discovered = List.unmodifiable(discovered),
       users = List.unmodifiable(users),
       addressAttempts = List.unmodifiable(addressAttempts),
       addresses = List.unmodifiable(addresses);
  final EvLoginStep step;
  final List<EvDiscoveredServer> discovered;
  final List<EvLoginUser> users;
  final EvConnectedServer? server;
  final EvLoginUser? selectedUser;
  final EvCertChallenge? cert;
  final EvConnectFailure? failure;
  final String address;
  final bool manualUserMode;
  final bool rememberPassword;
  final bool discovering;
  final bool busy;
  final String? authError;
  final EvAuthFailure? authFailure;
  final List<EvLoginAddressAttempt> addressAttempts;
  final List<String> addresses;

  /// Mac's server name rule, using the optional local preferences snapshot.
  String displayServerName({LocalPreferences? preferences}) =>
      resolveServerDisplayName(
        alias: preferences?.serverAliasFor(
          serverId: server?.id,
          serverName: server?.name,
          serverAddress: server?.address,
        ),
        reportedName: server?.name,
      );

  LoginState copyWith({
    EvLoginStep? step,
    List<EvDiscoveredServer>? discovered,
    List<EvLoginUser>? users,
    Object? server = _unset,
    Object? selectedUser = _unset,
    Object? cert = _unset,
    Object? failure = _unset,
    String? address,
    bool? manualUserMode,
    bool? rememberPassword,
    bool? discovering,
    bool? busy,
    Object? authError = _unset,
    Object? authFailure = _unset,
    List<EvLoginAddressAttempt>? addressAttempts,
    List<String>? addresses,
  }) => LoginState(
    step: step ?? this.step,
    discovered: discovered ?? this.discovered,
    users: users ?? this.users,
    server: identical(server, _unset)
        ? this.server
        : server as EvConnectedServer?,
    selectedUser: identical(selectedUser, _unset)
        ? this.selectedUser
        : selectedUser as EvLoginUser?,
    cert: identical(cert, _unset) ? this.cert : cert as EvCertChallenge?,
    failure: identical(failure, _unset)
        ? this.failure
        : failure as EvConnectFailure?,
    address: address ?? this.address,
    manualUserMode: manualUserMode ?? this.manualUserMode,
    rememberPassword: rememberPassword ?? this.rememberPassword,
    discovering: discovering ?? this.discovering,
    busy: busy ?? this.busy,
    addressAttempts: addressAttempts ?? this.addressAttempts,
    addresses: addresses ?? this.addresses,
    authFailure: identical(authFailure, _unset)
        ? (identical(authError, _unset) ? this.authFailure : null)
        : authFailure as EvAuthFailure?,
    authError: identical(authError, _unset)
        ? this.authError
        : authError as String?,
  );
}
