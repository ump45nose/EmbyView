import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../contracts/accounts.dart';
import '../../contracts/media.dart';
import '../../contracts/preferences.dart';
import '../../contracts/services.dart';
import '../home/browse_music_selection.dart';

final class ShellMusicState {
  const ShellMusicState({
    this.itemId,
    this.song,
    this.label,
    this.isPreset = false,
    this.loading = false,
  });
  final String? itemId, label;
  final PreviewRef? song;
  final bool isPreset, loading;
}

/// Account-bound browse music selection. Uses the same stateless
/// [BrowseMusicQuery] as HomeLogic for movie theme lookup, first-song selection
/// and preset fallback, independently of the home page lifetime.
/// [resolvePreset] is supplied by the platform's existing
/// preset store. [state] contains itemId, selected song, label, isPreset and
/// loading; while loading retain existing audio; once resolved a null song
/// means stop/no music. The host calls [select] after its
/// own dwell delay and when the current preferences change; [clear] cancels
/// selection on navigation, player entry, detail theme ownership or blur.
/// No playback, dwell timer or surface logic is duplicated here.
final class ShellMusicLogic extends ChangeNotifier {
  ShellMusicLogic({
    required EmbyViewServices services,
    required this.resolvePreset,
  }) : _services = services,
       _prefs = services.preferences.current {
    _accountSub = services.accounts.changes.listen((_) {
      if (!_valid) clear();
    });
    _prefsSub = services.preferences.changes.listen((prefs) {
      final old = _prefs;
      _prefs = prefs;
      if (old.browseBgmMode != prefs.browseBgmMode ||
          old.browseBgmPreset != prefs.browseBgmPreset ||
          old.browseBgmCustomName != prefs.browseBgmCustomName ||
          old.browseBgmCustomPath != prefs.browseBgmCustomPath) {
        clear();
      }
    });
  }

  final EmbyViewServices _services;
  final Future<PreviewRef?> Function(LocalPreferences prefs) resolvePreset;
  LocalPreferences _prefs;
  late final StreamSubscription<AccountSnapshot> _accountSub;
  late final StreamSubscription<LocalPreferences> _prefsSub;
  bool _disposed = false;
  int _token = 0;
  ShellMusicState _state = const ShellMusicState();
  ShellMusicState get state => _state;

  bool get _valid =>
      !_disposed &&
      _services.signedIn &&
      _services.accounts.snapshot.phase == AccountPhase.signedIn &&
      _services.accounts.snapshot.sessionId == _services.sessionId;
  bool _current(int token) => _valid && token == _token;

  void _emit(ShellMusicState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> select(MediaCard? card) async {
    if (!_valid) return;
    final token = ++_token;
    _emit(ShellMusicState(itemId: card?.id, loading: true));
    if (!_current(token)) return;
    final prefs = _services.preferences.current;
    final query = BrowseMusicQuery(
      data: _services.data,
      mode: prefs.browseBgmMode,
      itemId: card?.id,
    );
    final selection = await query.resolve();
    if (!_current(token)) return;
    final song = selection.themeSong;
    if (song != null) {
      _emit(ShellMusicState(itemId: card?.id, song: song, label: card?.title));
      return;
    }
    PreviewRef? preset;
    if (selection.usePresetBgm) {
      try {
        preset = await resolvePreset(prefs);
      } catch (_) {}
    }
    if (_current(token)) {
      _emit(
        ShellMusicState(
          itemId: card?.id,
          song: preset,
          label: preset?.name,
          isPreset: preset != null,
        ),
      );
    }
  }

  Future<PreviewRef?> resolveBackgroundVideo(String itemId) async {
    if (!_valid) return null;
    final data = _services.data;
    if (data == null) return null;
    try {
      final media = await data.themeMedia(itemId);
      if (!_valid) return null;
      return media.backgroundVideo;
    } catch (_) {
      return null;
    }
  }

  void clear() {
    if (_disposed) return;
    ++_token;
    _emit(const ShellMusicState());
  }

  @override
  void dispose() {
    _disposed = true;
    ++_token;
    unawaited(_accountSub.cancel());
    unawaited(_prefsSub.cancel());
    super.dispose();
  }
}
