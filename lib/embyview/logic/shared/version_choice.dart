import '../../contracts/media.dart';
import '../../contracts/services.dart';
import '../detail/detail_logic.dart';
import '../player/player_flow_logic.dart';

/// A series page describes the show, but each episode owns its own sources.
Future<PlayTarget?> chooseVersion({
  required EmbyViewServices services,
  required PlayTarget target,
  required Future<MediaVersion?> Function(List<MediaVersion>, MediaVersion) ask,
  DetailLogic? page,
}) async {
  final data = services.data;
  if (data == null) return target;
  final ownPage = page?.itemId == target.itemId ? page : null;
  final detail = ownPage?.state.detail;
  final MediaVersionOptions options;
  if (detail != null && detail.card.id == target.itemId) {
    options = (
      versions: detail.versions,
      rememberedVersionId: detail.rememberedVersionId,
      lastVersionTaste: detail.lastVersionTaste,
    );
  } else if (data case MediaVersionSource source) {
    options = await source.versionOptions(target.itemId);
  } else {
    return target;
  }
  final versions = options.versions;
  if (versions.isEmpty) return target;
  final active = selectDefaultMediaVersion(
    versions,
    ruleName: services.preferences.current.defaultVersionRule.name,
    rememberedId: target.mediaSourceId ?? options.rememberedVersionId,
    lastTaste: options.lastVersionTaste,
  )!;
  if (versions.length == 1) {
    return PlayerFlowLogic.resumeTarget(target, mediaSourceId: active.id);
  }
  final picked = await ask(versions, active);
  if (picked == null) return null;
  if (ownPage != null) {
    ownPage.selectVersion(picked);
  } else {
    try {
      await data.rememberMediaVersion(target.itemId, picked);
    } catch (_) {
      // A preference write must not prevent opening the chosen file.
    }
  }
  return PlayerFlowLogic.resumeTarget(target, mediaSourceId: picked.id);
}
