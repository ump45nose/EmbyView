import '../../../contracts/accounts.dart';
import '../../../contracts/preferences.dart';
import 'phone_users_page.dart';

/// Pure mapping from [AccountSnapshot] and users-picker presentation flags
/// into [PhoneUsersState]. Does not import `logic/` or `data/`.
PhoneUsersState mapPhoneUsersState({
  required AccountSnapshot snapshot,
  required List<AccountProfile> profiles,
  required bool manageMode,
  required String? confirmRemoveProfileId,
  required bool busyPhase,
  required String? switchingProfileId,
  required String? statusLabel,
  required String? errorMessage,
  required AccountProfile? failedProfile,
  required AccountProfile? passwordProfile,
  LocalPreferences? preferences,
  double devicePixelRatio = 2.0,
}) {
  final isLoading =
      snapshot.phase == AccountPhase.restoring && profiles.isEmpty;
  final currentId = snapshot.current?.id;
  final avatarPx = (120 * devicePixelRatio).round().clamp(120, 360);

  final mappedProfiles = [
    for (var i = 0; i < profiles.length; i++)
      PhoneUserProfile(
        id: profiles[i].id,
        name: profiles[i].displayName,
        colorSlot: i,
        locked: profiles[i].hasPassword ?? false,
        isCurrent: profiles[i].id == currentId,
        switching: switchingProfileId == profiles[i].id,
        avatar: profiles[i].avatar?.imageForWidth(avatarPx),
      ),
  ];

  final resolvedName = resolveServerDisplayName(
    alias: preferences?.serverAliasFor(
      serverId: snapshot.current?.serverId ?? profiles.firstOrNull?.serverId,
      serverName: snapshot.serverName,
      serverAddress: snapshot.activeAddress?.url ?? snapshot.serverAddress,
    ),
    reportedName: snapshot.serverName,
  );
  final displayAddr = formatServerAddressForDisplay(
    snapshot.activeAddress?.url ?? snapshot.serverAddress ?? '',
  );
  final serverName = resolvedName.isNotEmpty
      ? resolvedName
      : (displayAddr.isNotEmpty ? displayAddr : 'Emby 服务器');

  final confirmProfile = confirmRemoveProfileId == null
      ? null
      : profiles.where((p) => p.id == confirmRemoveProfileId).firstOrNull;

  return PhoneUsersState(
    loading: isLoading,
    profiles: mappedProfiles,
    serverName: serverName,
    manageMode: manageMode,
    busy: busyPhase,
    statusText: statusLabel,
    errorMessage: errorMessage,
    canRetrySwitch: failedProfile != null,
    canEnterPassword: failedProfile != null,
    passwordProfileName: passwordProfile?.displayName,
    confirmRemoveProfileName: confirmProfile?.displayName,
    confirmRemoveIsCurrent:
        confirmProfile != null && confirmProfile.id == currentId,
  );
}
