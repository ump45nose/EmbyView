import '../../contracts/preferences.dart';

enum MobileNetworkPlaybackDecision { play, ask, block }

/// Shared gate for starting, resuming and switching episodes. A one-time
/// permission overrides only "ask"; "never" still blocks cellular playback.
/// Local downloads do not consume mobile data and bypass this gate.
MobileNetworkPlaybackDecision mobileNetworkPlaybackDecision({
  required bool isCellular,
  required MobileNetworkPlaybackPolicy policy,
  bool allowedOnceForSession = false,
  bool isLocalPlayback = false,
}) {
  if (!isCellular || isLocalPlayback) return MobileNetworkPlaybackDecision.play;
  return switch (policy) {
    MobileNetworkPlaybackPolicy.original => MobileNetworkPlaybackDecision.play,
    MobileNetworkPlaybackPolicy.wifiOnly =>
      allowedOnceForSession
          ? MobileNetworkPlaybackDecision.play
          : MobileNetworkPlaybackDecision.ask,
    MobileNetworkPlaybackPolicy.never => MobileNetworkPlaybackDecision.block,
  };
}
