import '../../contracts/accounts.dart';

/// 「今天用过」「3 天前用过」的唯一写法。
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

enum UsersFormMode { none, password, signIn }

const _unset = Object();

final class UsersState {
  UsersState({
    required this.snapshot,
    this.manageMode = false,
    this.confirmRemoveProfileId,
    this.busy = false,
    this.switchingProfileId,
    this.statusText,
    this.errorMessage,
    this.failedProfile,
    this.passwordProfile,
    this.formMode = UsersFormMode.none,
  });
  final AccountSnapshot snapshot;
  final bool manageMode;
  final String? confirmRemoveProfileId;
  final bool busy;
  final String? switchingProfileId;
  final String? statusText;
  final String? errorMessage;
  final AccountProfile? failedProfile;
  final AccountProfile? passwordProfile;
  final UsersFormMode formMode;

  List<AccountProfile> get profiles => List.unmodifiable([
    ...snapshot.profiles,
    if (snapshot.current != null &&
        snapshot.profiles.every((p) => p.id != snapshot.current!.id))
      snapshot.current!,
  ]);
  bool get busyPhase =>
      busy ||
      snapshot.phase == AccountPhase.switching ||
      snapshot.phase == AccountPhase.signingIn;
  String? get statusLabel =>
      statusText ??
      switch (snapshot.phase) {
        AccountPhase.signingIn => '正在登录…',
        AccountPhase.switching => '正在切换用户…',
        _ => null,
      };
  String get serverLabel => [
    if (snapshot.serverName?.trim().isNotEmpty == true)
      snapshot.serverName!.trim(),
    if (formatServerAddressForDisplay(
      snapshot.activeAddress?.url ?? snapshot.serverAddress ?? '',
    ).isNotEmpty)
      formatServerAddressForDisplay(
        snapshot.activeAddress?.url ?? snapshot.serverAddress ?? '',
      ),
  ].join(' · ');

  UsersState copyWith({
    AccountSnapshot? snapshot,
    bool? manageMode,
    Object? confirmRemoveProfileId = _unset,
    bool? busy,
    Object? switchingProfileId = _unset,
    Object? statusText = _unset,
    Object? errorMessage = _unset,
    Object? failedProfile = _unset,
    Object? passwordProfile = _unset,
    UsersFormMode? formMode,
  }) => UsersState(
    snapshot: snapshot ?? this.snapshot,
    manageMode: manageMode ?? this.manageMode,
    confirmRemoveProfileId: identical(confirmRemoveProfileId, _unset)
        ? this.confirmRemoveProfileId
        : confirmRemoveProfileId as String?,
    busy: busy ?? this.busy,
    switchingProfileId: identical(switchingProfileId, _unset)
        ? this.switchingProfileId
        : switchingProfileId as String?,
    statusText: identical(statusText, _unset)
        ? this.statusText
        : statusText as String?,
    errorMessage: identical(errorMessage, _unset)
        ? this.errorMessage
        : errorMessage as String?,
    failedProfile: identical(failedProfile, _unset)
        ? this.failedProfile
        : failedProfile as AccountProfile?,
    passwordProfile: identical(passwordProfile, _unset)
        ? this.passwordProfile
        : passwordProfile as AccountProfile?,
    formMode: formMode ?? this.formMode,
  );
}
