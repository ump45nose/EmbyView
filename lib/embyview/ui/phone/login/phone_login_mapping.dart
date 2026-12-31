import '../../../contracts/accounts.dart';
import '../../../contracts/preferences.dart';
import '../../../logic/login/ev_login_models.dart';
import 'phone_login_page.dart';

/// Pure presentation entry representing one editable row in the ordered address list.
class PhoneLoginAddressDraft {
  const PhoneLoginAddressDraft({
    required this.id,
    required this.url,
    this.error,
  });

  final String id;
  final String url;
  final String? error;

  PhoneLoginAddressDraft copyWith({
    String? url,
    String? error,
    bool clearError = false,
  }) => PhoneLoginAddressDraft(
    id: id,
    url: url ?? this.url,
    error: clearError ? null : (error ?? this.error),
  );
}

/// Maps typed connection failures to the compact phone row labels.
String phoneConnectError(EvConnectFailure failure) => switch (failure.kind) {
  EvConnectFailureKind.timeout =>
    failure.timeoutSeconds == null ? '超时' : '超时 · ${failure.timeoutSeconds} 秒',
  EvConnectFailureKind.refused => '拒绝连接',
  EvConnectFailureKind.hostNotFound => '找不到主机',
  EvConnectFailureKind.certificate => '证书不受信任',
  EvConnectFailureKind.http => 'HTTP ${failure.statusCode ?? ""}'.trim(),
  EvConnectFailureKind.invalidAddress => '地址格式不对',
  EvConnectFailureKind.notEmby => '不是 Emby 服务器',
  EvConnectFailureKind.other => failure.reason,
};

/// Pure mapping from login logic snapshot fields and local address drafts into
/// [PhoneLoginState]. Does not import `logic/` or `data/`.
PhoneLoginState mapPhoneLoginState({
  required EvLoginStep step,
  required List<PhoneLoginAddressDraft> addressDrafts,
  required List<EvDiscoveredServer> discovered,
  required bool discovering,
  required EvConnectedServer? server,
  required List<EvLoginUser> users,
  required EvLoginUser? selectedUser,
  required String? highlightedUserId,
  required bool manualUserMode,
  required EvCertChallenge? cert,
  required EvConnectFailure? failure,
  List<EvLoginAddressAttempt> addressAttempts = const [],
  required bool busy,
  required String? authError,
  EvAuthFailure? authFailure,
  LocalPreferences? preferences,
  double devicePixelRatio = 2.0,
}) {
  final isUserStage = step == EvLoginStep.users || step == EvLoginStep.pass;
  final stage = isUserStage ? PhoneLoginStage.user : PhoneLoginStage.server;

  final failures = <String, EvConnectFailure>{
    for (final attempt in addressAttempts)
      if (attempt.result case EvServerConnectFailure(:final failure))
        attempt.address: failure,
  };
  final mappedAddresses = [
    for (final d in addressDrafts)
      PhoneLoginAddressItem(
        id: d.id,
        url: d.url,
        error: failures[d.url.trim()] == null
            ? d.error
            : phoneConnectError(failures[d.url.trim()]!),
      ),
  ];

  final mappedDiscovered = [
    for (final s in discovered)
      PhoneLoginDiscoveredServer(
        id: s.id,
        name: s.name,
        subtitle: s.subtitle,
        address: s.address,
        latencyMs: s.latencyMs,
      ),
  ];

  // 「连不上」横幅只对应真实的连接失败；地址留空这类本地校验只在输入框下提示，
  // 不请求服务器，也不叠加横幅。
  final failedCount = [
    for (final d in addressDrafts)
      if (failures[d.url.trim()] != null) d,
  ].length;
  String? serverErrorTitle;
  String? serverErrorDetail;
  if (!busy &&
      (step == EvLoginStep.fail ||
          (stage == PhoneLoginStage.server &&
              failedCount > 0 &&
              cert == null))) {
    serverErrorTitle = '连不上';
    if (step == EvLoginStep.fail &&
        addressAttempts.length > 1 &&
        addressAttempts.every((a) => a.result is EvServerConnectFailure)) {
      serverErrorDetail = addressAttempts.length == 2
          ? '两个地址都试过了'
          : '${addressAttempts.length} 个地址都试过了';
    } else if (failure != null && failure.reason.trim().isNotEmpty) {
      serverErrorDetail = failure.reason.trim();
    } else if (failedCount > 1) {
      serverErrorDetail = '$failedCount 个地址都试过了';
    } else {
      serverErrorDetail = '请确认服务器地址和网络状态';
    }
  }

  final mappedCert = step == EvLoginStep.cert && cert != null
      ? PhoneLoginCertChallenge(
          address: cert.address,
          host: cert.host,
          fingerprint: cert.formattedFingerprint,
        )
      : null;

  final serverName = server == null
      ? ''
      : resolveServerDisplayName(
          alias: preferences?.serverAliasFor(
            serverId: server.id,
            serverName: server.name,
            serverAddress: server.address,
          ),
          reportedName: server.name,
        );

  final metaParts = <String>[
    if (server != null && server.displayAddress.isNotEmpty)
      server.displayAddress,
    if (server?.version?.trim().isNotEmpty == true) server!.version!.trim(),
  ];

  final avatarPx = (64 * devicePixelRatio).round().clamp(64, 256);
  final mappedUsers = [
    for (var i = 0; i < users.length; i++)
      PhoneLoginUserOption(
        id: users[i].id,
        name: users[i].name,
        colorSlot: i,
        hasPassword: users[i].hasPassword,
        avatar: users[i].avatar?.imageForWidth(avatarPx),
      ),
  ];

  final effectiveSelectedId = manualUserMode
      ? null
      : (selectedUser?.id ?? highlightedUserId ?? users.firstOrNull?.id);

  return PhoneLoginState(
    stage: stage,
    addresses: mappedAddresses,
    discoveredServers: mappedDiscovered,
    discovering: discovering,
    serverErrorTitle: serverErrorTitle,
    serverErrorDetail: serverErrorDetail,
    certChallenge: mappedCert,
    serverName: serverName,
    serverMeta: metaParts.join(' · '),
    users: mappedUsers,
    selectedUserId: effectiveSelectedId,
    manualUserMode: manualUserMode || users.isEmpty,
    authError: authFailure?.kind == EvAuthFailureKind.invalidCredentials
        ? '密码不对'
        : authError,
    busy: busy,
  );
}
