import '../contracts/accounts.dart';
import '../contracts/preferences.dart';

/// Shared device-scoped address-list persistence, keyed by server identity.
Future<void> persistServerAddressPreferences(
  EmbyViewPreferences prefs,
  String serverId,
  List<ServerAddressEntry> entries,
) async {
  final map = Map<String, List<ServerAddressEntry>>.from(
    prefs.current.serverAddresses,
  );
  if (entries.isEmpty) {
    map.remove(serverId);
  } else {
    map[serverId] = List.unmodifiable(entries);
  }
  await prefs.update(
    prefs.current.copyWith(serverAddresses: Map.unmodifiable(map)),
  );
}
