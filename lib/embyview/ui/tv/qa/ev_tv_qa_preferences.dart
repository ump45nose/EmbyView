import 'dart:async';

import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/tv/qa/ev_tv_qa_models.dart';

/// In-memory [ThemeMode] override for a `visualOnly` QA run; never persists the override.
class EvTvQaPreferences implements EmbyViewPreferences {
  EvTvQaPreferences({required this.real, required this.run}) {
    _realSub = real.changes.listen((next) {
      if (!_changes.isClosed) _changes.add(_apply(next));
    });
    run.addEndListener(_onRunEnded);
  }

  final EmbyViewPreferences real;
  final EvTvQaRun run;
  final StreamController<LocalPreferences> _changes = StreamController<LocalPreferences>.broadcast(sync: true);
  StreamSubscription<LocalPreferences>? _realSub;

  ThemeMode? get _overrideTheme => (!run.ended && run.spec.visualOnly) ? run.launch.theme : null;
  LocalPreferences _apply(LocalPreferences base) => _overrideTheme == null ? base : base.copyWith(theme: _overrideTheme);

  void _onRunEnded(EvTvQaEndReason _) {
    if (!_changes.isClosed) _changes.add(real.current);
  }

  void dispose() {
    run.removeEndListener(_onRunEnded);
    unawaited(_realSub?.cancel());
    _realSub = null;
    if (!_changes.isClosed) unawaited(_changes.close());
  }

  @override LocalPreferences get current => _apply(real.current);
  @override Stream<LocalPreferences> get changes => _changes.stream;
  @override Future<void> update(LocalPreferences value) =>
      real.update(_overrideTheme != null ? value.copyWith(theme: real.current.theme) : value);
  @override Future<void> saveZone(ZonePreference value) => real.saveZone(value);
  @override Future<void> removeCustomZone(String zoneId) => real.removeCustomZone(zoneId);
  @override Future<void> reorderZones(List<String> ids) => real.reorderZones(ids);
  @override Future<void> resetZones() => real.resetZones();
  @override Future<bool> authorizeMediaFolder({required String embyRoot}) => real.authorizeMediaFolder(embyRoot: embyRoot);
  @override Future<MediaFolderStatus> mediaFolderStatus() => real.mediaFolderStatus();
  @override Future<MediaFolderStatus> configureSmbMediaFolder(SmbMediaFolderConfig config, {required String username, required String password}) =>
      real.configureSmbMediaFolder(config, username: username, password: password);
  @override Future<void> clearSmbMediaFolder() => real.clearSmbMediaFolder();
  @override Future<Set<SecretKind>> configuredSecrets() => real.configuredSecrets();
  @override Future<void> setSecret(SecretKind kind, String? value) => real.setSecret(kind, value);
}
