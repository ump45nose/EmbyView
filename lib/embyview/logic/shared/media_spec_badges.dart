import '../../contracts/media.dart';

/// Ordered logo identities, shared by the information row and loading surface.
enum MediaSpecBadge { uhd4k, dolbyVision, hdr10Plus, hdr, dolbyAtmos }

/// Takes the selected version's already mapped stream specifications. In
/// particular, never inspects the first source of the whole item again.
List<MediaSpecBadge> loadingSpecBadges(MediaVersion version) =>
    mediaSpecBadges(version.toQuality(), is4k: version.is4k);

/// Quality is produced by the existing MediaMapper stream/version judgments;
/// the existing MediaVersion.is4k also covers cropped UHD picture sizes.
List<MediaSpecBadge> mediaSpecBadges(
  MediaQuality quality, {
  bool is4k = false,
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
    if (audio.contains('atmos') || audio.contains('全景声'))
      MediaSpecBadge.dolbyAtmos,
  ]);
}
