enum IdleBlock { playback, voice, modal }

class IdleSnapshot {
  const IdleSnapshot({this.isIdle = false, this.blockers = const {}});
  final bool isIdle;
  final Set<IdleBlock> blockers;
}

abstract interface class IdleService {
  bool get enabled;
  Duration get timeout;
  IdleSnapshot get snapshot;
  Stream<IdleSnapshot> get changes;

  /// Report each user interaction; the UI consumes the first screen-saver key.
  void activity();
  void setBlocked(IdleBlock block, bool blocked);
  void reset();
}
