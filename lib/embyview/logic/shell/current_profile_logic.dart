import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/services.dart';

/// The signed-in profile shown in page chrome.
///
/// The avatar arrives some time after sign-in without the profile id changing,
/// so listeners are notified when either the profile or its avatar changes.
/// Recreate this object when the service binding changes.
final class CurrentProfileLogic extends ChangeNotifier {
  CurrentProfileLogic(EmbyViewServices services)
    : _profile = services.accounts.snapshot.current {
    _sub = services.accounts.changes.listen(_onAccount);
  }

  AccountProfile? _profile;
  late final StreamSubscription<AccountSnapshot> _sub;

  AccountProfile? get profile => _profile;

  void _onAccount(AccountSnapshot account) {
    final next = account.current;
    if (next?.id == _profile?.id &&
        next?.avatar?.cacheKey == _profile?.avatar?.cacheKey) {
      return;
    }
    _profile = next;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}
