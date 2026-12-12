import '../../contracts/media.dart';
import '../../contracts/playback.dart';

/// Ordered logo identities, shared by the information row and loading surface.
enum MediaSpecBadge { uhd4k, dolbyVision, hdr10Plus, hdr, dolbyAtmos }

bool _hasAtmosToken(String? raw) {
  if (raw == null || raw.isEmpty) return false;
  final lower = raw.toLowerCase();
  return lower.contains('atmos') || lower.contains('全景声');
}

bool _versionHasAtmos(MediaVersion version) {
  if (_hasAtmosToken(version.audioLabel)) return true;
  for (final s in version.streams) {
    if (s.type != MediaStreamType.audio) continue;
    if (_hasAtmosToken(s.profile) ||
        _hasAtmosToken(s.title) ||
        _hasAtmosToken(s.embeddedTitle)) {
      return true;
    }
  }
  return false;
}

/// Resolves the active [MediaVersion] for a playback session.
MediaVersion? selectPlaybackVersion({
  required PlaybackSnapshot snapshot,
  MediaVersion? version,
  MediaDetail? detail,
}) {
  if (version != null) return version;
  final versions = detail?.versions;
  if (versions == null || versions.isEmpty) return null;
  final candidates = [
    snapshot.target.mediaSourceId,
    snapshot.mediaSourceId,
  ];
  for (final id in candidates) {
    if (id != null && id.isNotEmpty) {
      for (final v in versions) {
        if (v.id == id) return v;
      }
    }
  }
  return versions.first;
}

/// Single source of truth for spec badges shown during playback (both the
/// loading overlay and the pause / info card).
///
/// Merges the selected version's mapped specs with [PlaybackSnapshot.quality]
/// so metadata present in only one source (e.g. Dolby Atmos on the version
/// while the snapshot only carries channel layout) is preserved consistently.
/// When a specific [MediaVersion] is known, item-level card quality is never
/// consulted so another version's specs cannot leak into the active playback.
List<MediaSpecBadge> playbackSpecBadges({
  required PlaybackSnapshot snapshot,
  MediaVersion? version,
  MediaDetail? detail,
}) {
  final selected = selectPlaybackVersion(
    snapshot: snapshot,
    version: version,
    detail: detail,
  );
  final sources = <List<MediaSpecBadge>>[
    if (selected != null) loadingSpecBadges(selected),
    if (snapshot.quality != null) mediaSpecBadges(snapshot.quality!),
    if (selected == null)
      if ((detail?.card.quality ?? snapshot.item?.quality) case final q?)
        mediaSpecBadges(q),
  ];
  if (sources.isEmpty) return const [];

  var has4k = false;
  MediaSpecBadge? hdr;
  var hasAtmos = false;
  int hdrRank(MediaSpecBadge? b) => switch (b) {
    MediaSpecBadge.dolbyVision => 3,
    MediaSpecBadge.hdr10Plus => 2,
    MediaSpecBadge.hdr => 1,
    _ => 0,
  };

  for (final list in sources) {
    for (final b in list) {
      switch (b) {
        case MediaSpecBadge.uhd4k:
          has4k = true;
        case MediaSpecBadge.dolbyVision:
        case MediaSpecBadge.hdr10Plus:
        case MediaSpecBadge.hdr:
          if (hdrRank(b) > hdrRank(hdr)) hdr = b;
        case MediaSpecBadge.dolbyAtmos:
          hasAtmos = true;
      }
    }
  }

  return List.unmodifiable([
    if (has4k) MediaSpecBadge.uhd4k,
    ?hdr,
    if (hasAtmos) MediaSpecBadge.dolbyAtmos,
  ]);
}

/// Takes the selected version's already mapped stream specifications. In
/// particular, never inspects the first source of the whole item again.
List<MediaSpecBadge> loadingSpecBadges(MediaVersion version) => mediaSpecBadges(
  version.toQuality(),
  is4k: version.is4k,
  hasAtmos: _versionHasAtmos(version),
);

/// Quality is produced by the existing MediaMapper stream/version judgments;
/// the existing MediaVersion.is4k also covers cropped UHD picture sizes.
List<MediaSpecBadge> mediaSpecBadges(
  MediaQuality quality, {
  bool is4k = false,
  bool hasAtmos = false,
}) {
  final range = (quality.videoRange ?? '').trim().toLowerCase().replaceAll(
    ' ',
    '',
  );
  final audio = (quality.audioLabel ?? '').toLowerCase();
  final resolution = quality.resolution?.trim().toUpperCase();
  return List.unmodifiable([
    if (is4k || resolution == '4K' || resolution == '2160P')
      MediaSpecBadge.uhd4k,
    if (range.contains('dolby') ||
        range.contains('杜比') ||
        range.contains('dovi'))
      MediaSpecBadge.dolbyVision
    else if (range == 'hdr10plus' || range == 'hdr10+')
      MediaSpecBadge.hdr10Plus
    else if (range.startsWith('hdr') ||
        range == 'hlg' ||
        range == 'hyperloggamma')
      MediaSpecBadge.hdr,
    if (hasAtmos || audio.contains('atmos') || audio.contains('全景声'))
      MediaSpecBadge.dolbyAtmos,
  ]);
}
