// dart format width=120
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';

import '../contracts/internal/authorized_resources.dart';
import '../contracts/media.dart';
import '../../data/models/aggregated_item.dart';
import '../../util/image_fetch_priority.dart';
import '../../util/subtitle_track_logic.dart' show isForcedSubtitleStream, isSdhSubtitleStream;
import 'backdrop_text_selector.dart';

typedef Json = Map<String, dynamic>;
List<Json> records(dynamic value) =>
    (value is List ? value : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
List<Json> itemRecords(dynamic value) => records(value is Map ? value['Items'] : value);
Duration? ticks(dynamic value) => value is num ? Duration(microseconds: value.toInt() ~/ 10) : null;
int? integer(dynamic value) => (value as num?)?.toInt();

// Normalize display labels without changing original Emby genre IDs.
String normalizedGenreName(String name) => const <String, String>{
  'action': '动作',
  'adventure': '冒险',
  'animation': '动画',
  'comedy': '喜剧',
  'crime': '犯罪',
  'documentary': '纪录',
  'drama': '剧情',
  'family': '家庭',
  'fantasy': '奇幻',
  'history': '历史',
  'horror': '恐怖',
  'music': '音乐',
  'mystery': '悬疑',
  'romance': '爱情',
  'science fiction': '科幻',
  'tv movie': '电视电影',
  'thriller': '惊悚',
  'war': '战争',
  'western': '西部',
  'action & adventure': '动作',
  'sci-fi & fantasy': '科幻',
  'kids': '儿童',
  'news': '新闻',
  'reality': '真人秀',
  'soap': '肥皂剧',
  'talk': '脱口秀',
  'war & politics': '战争政治',
  '動作': '动作',
  '冒險': '冒险',
  '動畫': '动画',
  '喜劇': '喜剧',
  '紀錄': '纪录',
  '紀錄片': '纪录',
  '纪录片': '纪录',
  '劇情': '剧情',
  '歷史': '历史',
  '音樂': '音乐',
  '懸疑': '悬疑',
  '愛情': '爱情',
  '電視電影': '电视电影',
  '驚悚': '惊悚',
  '戰爭': '战争',
  '兒童': '儿童',
  '新聞': '新闻',
  '肥皂劇': '肥皂剧',
  '脫口秀': '脱口秀',
  '戰爭政治': '战争政治',
  '戰爭與政治': '战争政治',
  '战争与政治': '战争政治',
  '動作冒險': '动作',
  '动作冒险': '动作',
  '動作與冒險': '动作',
  '动作与冒险': '动作',
  '科幻與奇幻': '科幻',
  '科幻与奇幻': '科幻',
}[name.trim().toLowerCase()] ?? name.trim();

String _formatAudioCodec(String rawCodec, {bool isAtmos = false}) {
  final trimmed = rawCodec.trim();
  final lower = trimmed.toLowerCase();
  if (lower.isEmpty) return '';
  if (lower.startsWith('pcm')) return 'PCM';
  return switch (lower) {
    'truehd' => isAtmos ? 'Atmos' : 'TrueHD',
    'eac3' || 'ec-3' => isAtmos ? 'DD+ Atmos' : 'DD+',
    'ac3' => 'DD',
    'dts' || 'dca' => 'DTS',
    'aac' => 'AAC',
    'flac' => 'FLAC',
    'opus' => 'Opus',
    'alac' => 'ALAC',
    'mp3' => 'MP3',
    _ => trimmed.length <= 3
        ? trimmed.toUpperCase()
        : (trimmed == lower || trimmed == trimmed.toUpperCase())
        ? '${lower[0].toUpperCase()}${lower.substring(1)}'
        : trimmed,
  };
}

/// Compact label for the selected Emby stream. DisplayTitle also includes the
/// language and flags, so it cannot stand in for missing technical metadata.
String? embyAudioTechnicalLabel(Json? stream) {
  final rawCodec = (stream?['Codec'] as String?)?.trim() ?? '';
  final title = '${stream?['Title'] ?? ''} ${stream?['DisplayTitle'] ?? ''}'.toLowerCase();
  final isAtmos = title.contains('atmos') || title.contains('全景声');
  final codec = rawCodec.isEmpty ? null : _formatAudioCodec(rawCodec, isAtmos: isAtmos);
  final rawLayout = (stream?['ChannelLayout'] as String?)?.trim().toLowerCase();
  final count = int.tryParse('${stream?['Channels']}');
  final layout = switch (rawLayout) {
    'mono' => '1.0',
    'stereo' => '2.0',
    'quad' => '4.0',
    String value when RegExp(r'^\d+\.\d+(?:\([^)]*\))?$').hasMatch(value) => value.split('(').first,
    _ => switch (count) {
      1 => '1.0',
      2 => '2.0',
      int n when n > 0 => '$n 声道',
      _ => null,
    },
  };
  final parts = [if (codec != null && codec.isNotEmpty) codec, ?layout];
  return parts.isEmpty ? null : parts.join(' ');
}

final _forcedChineseTitle = RegExp(r'(?<!非)(?:强制|強制)');
final _fullSubtitleTitle = RegExp(r'\bfull subtitles?\b|\bfull(?=\s*(?:$|[),·]))|全字幕|完整字幕', caseSensitive: false);
final _defaultSubtitleTitle = RegExp(r'(?<!non[\s-])\bdefault\b|(?<!非)(?:默认|預設)', caseSensitive: false);
final _commentarySubtitleTitle = RegExp(r'\bcommentar(?:y|ies)\b|导演评论|導演講評', caseSensitive: false);

List<String> embySubtitleQualifiers(Json stream) {
  final titles = [stream['Title'], stream['DisplayTitle']].whereType<String>().join(' · ');
  return [
    if (isForcedSubtitleStream(stream) || _forcedChineseTitle.hasMatch(titles)) '强制',
    if (_fullSubtitleTitle.hasMatch(titles)) '全字幕',
    if (isSdhSubtitleStream(stream) || titles.contains('听障') || titles.contains('聽障')) 'SDH',
    if (stream['IsCommentary'] == true || _commentarySubtitleTitle.hasMatch(titles)) '评论',
    if (stream['IsDefault'] == true || _defaultSubtitleTitle.hasMatch(titles)) '默认',
  ];
}

class MediaMapper {
  MediaMapper({
    String? server,
    String Function()? serverUrl,
    String? serverId,
    required this.user,
    required this.token,
    List<BackdropCandidate> Function(List<BackdropCandidate>)? orderBackdrops,
  }) : assert(server != null || serverUrl != null, 'Either server or serverUrl is required.'),
       _fixedServer = server,
       _serverUrl = serverUrl,
       _serverId = serverId,
       _orderBackdrops = orderBackdrops;

  final String? _fixedServer;
  final String Function()? _serverUrl;
  final String? _serverId;
  final String user;
  final String token;
  final List<BackdropCandidate> Function(List<BackdropCandidate>)? _orderBackdrops;

  String get server => _serverUrl?.call() ?? _fixedServer!;
  String get scope => '$server|$user';

  static const int stageBackdropMaxWidth = 1280;
  static const int cardBackdropMaxWidth = 720;
  static const int primaryPosterMaxWidth = 480;
  static const int collectionStackMaxWidth = 360;
  static const int thumbMaxWidth = 640;
  static const int logoMaxWidth = 600;
  static const int chapterMaxWidth = 480;

  ImageProvider<Object> _cachedImage(
    Uri uri, {
    required String cacheKey,
    ImageFetchPriority priority = ImageFetchPriority.normal,
  }) {
    final url = uri.toString();
    return CachedNetworkImageProvider(
      url,
      cacheKey: cacheKey,
      headers: artworkFetchHeaders(
        url,
        priority,
        headers: {'X-Emby-Token': token},
      ),
    );
  }

  Uri backdropUri(BackdropCandidate candidate, {int maxWidth = stageBackdropMaxWidth}) =>
      Uri.parse(
        '${server.replaceFirst(RegExp(r'/$'), '')}/Items/${Uri.encodeComponent(candidate.itemId)}/Images/Backdrop/${candidate.index}',
      ).replace(
        queryParameters: {
          'tag': candidate.tag,
          'maxWidth': '$maxWidth',
          // Keep user scope in the resource identity without leaking tokens in URLs.
          'UserId': user,
        },
      );

  List<BackdropCandidate> backdropCandidates(Json item, {Json? parent}) {
    final ownTags = item['BackdropImageTags'] as List? ?? const [];
    final ownId = item['Id']?.toString();
    if (ownId != null && ownTags.isNotEmpty) {
      final own = <BackdropCandidate>[
        for (var i = 0; i < ownTags.length; i++)
          if (ownTags[i] != null) (itemId: ownId, index: i, tag: ownTags[i].toString()),
      ];
      if (own.isNotEmpty) return own;
    }
    if (parent != null) {
      final inherited = backdropCandidates(parent);
      if (inherited.isNotEmpty) return inherited;
    }
    final parentId = item['ParentBackdropItemId']?.toString();
    final parentTags = item['ParentBackdropImageTags'] as List? ?? const [];
    if (parentId != null && parentTags.isNotEmpty) {
      return [
        for (var i = 0; i < parentTags.length; i++)
          if (parentTags[i] != null) (itemId: parentId, index: i, tag: parentTags[i].toString()),
      ];
    }
    return const [];
  }

  ImageProvider<Object> _sizedImage(
    Uri uri,
    int width, {
    required String baseCacheKey,
    ImageFetchPriority priority = ImageFetchPriority.normal,
  }) => _cachedImage(
    uri.replace(queryParameters: {...uri.queryParameters, 'maxWidth': '$width'}),
    cacheKey: '$baseCacheKey|w$width',
    priority: priority,
  );

  ArtworkRef _backdropRef(
    BackdropCandidate candidate, {
    int maxWidth = stageBackdropMaxWidth,
    ImageFetchPriority priority = ImageFetchPriority.normal,
  }) {
    final currentServer = server;
    final uri = backdropUri(candidate, maxWidth: maxWidth);
    final baseKey = '$currentServer|$user|${candidate.itemId}|Backdrop|${candidate.index}|${candidate.tag}';
    final key = '$baseKey|w$maxWidth';
    return AuthorizedArtworkRef(
      id: '${candidate.itemId}:Backdrop:${candidate.index}',
      cacheKey: key,
      image: _cachedImage(uri, cacheKey: key, priority: priority),
      sizedImage: (width) => _sizedImage(uri, width, baseCacheKey: baseKey, priority: priority),
    );
  }

  static int _defaultMaxWidthFor(String type) => switch (type) {
    'Primary' => primaryPosterMaxWidth,
    'Thumb' => thumbMaxWidth,
    'Logo' => logoMaxWidth,
    'Backdrop' => cardBackdropMaxWidth,
    _ => primaryPosterMaxWidth,
  };

  ArtworkRef? image(
    Json item,
    String type, {
    int index = 0,
    int? maxWidth,
    ImageFetchPriority priority = ImageFetchPriority.normal,
  }) {
    final tags = item['ImageTags'] as Map? ?? const {};
    final backdrops = item['BackdropImageTags'] as List? ?? const [];
    final tag = type == 'Backdrop' ? (index < backdrops.length ? backdrops[index] : null) : tags[type];
    if (tag == null) return null;
    final width = maxWidth ?? _defaultMaxWidthFor(type);
    if (type == 'Backdrop') {
      return _backdropRef(
        (itemId: item['Id'].toString(), index: index, tag: tag.toString()),
        maxWidth: width,
        priority: priority,
      );
    }
    final currentServer = server;
    final id = item['Id'].toString();
    final uri =
        Uri.parse('${currentServer.replaceFirst(RegExp(r'/$'), '')}/Items/${Uri.encodeComponent(id)}/Images/$type')
            .replace(
              queryParameters: {
                'tag': tag.toString(),
                'maxWidth': '$width',
                // Keep user scope in the resource identity without leaking tokens in URLs.
                'UserId': user,
              },
            );
    final baseKey = '$currentServer|$user|$id|$type|$index|$tag';
    final key = '$baseKey|w$width';
    return AuthorizedArtworkRef(
      id: '$id:$type:$index',
      cacheKey: key,
      image: _cachedImage(uri, cacheKey: key, priority: priority),
      sizedImage: (w) => _sizedImage(uri, w, baseCacheKey: baseKey, priority: priority),
      aspectRatio: type == 'Primary' ? (item['PrimaryImageAspectRatio'] as num?)?.toDouble() : null,
    );
  }

  ArtworkRef? chapterImage(String itemId, int index, String? imageTag) {
    final tag = imageTag?.trim();
    if (tag == null || tag.isEmpty) return null;
    final currentServer = server;
    final uri =
        Uri.parse(
          '${currentServer.replaceFirst(RegExp(r'/$'), '')}/Items/${Uri.encodeComponent(itemId)}/Images/Chapter/$index',
        ).replace(
          queryParameters: {
            'tag': tag,
            'maxWidth': '$chapterMaxWidth',
            // Keep user scope in the resource identity without leaking tokens in URLs.
            'UserId': user,
          },
        );
    final baseKey = '$currentServer|$user|$itemId|Chapter|$index|$tag';
    final key = '$baseKey|w$chapterMaxWidth';
    return AuthorizedArtworkRef(
      id: '$itemId:Chapter:$index',
      cacheKey: key,
      image: _cachedImage(uri, cacheKey: key),
      sizedImage: (width) => _sizedImage(uri, width, baseCacheKey: baseKey),
    );
  }

  CardArtwork artwork(Json item, {Json? parent, List<Json> collection = const []}) {
    final title = item['Name'] as String? ?? '';
    final primary = image(item, 'Primary', maxWidth: primaryPosterMaxWidth);
    final thumb = image(item, 'Thumb', maxWidth: thumbMaxWidth);
    final episode = item['Type'] == 'Episode';
    final parentId = item['ParentLogoItemId'];
    final inherited = parentId != null && (!episode || parentId == item['SeriesId'])
        ? image({'Id': parentId, 'ImageTags': {'Logo': item['ParentLogoImageTag']}}, 'Logo', maxWidth: logoMaxWidth)
        : null;
    final parentLogo = parent == null || (episode && parent['Id'] != item['SeriesId'])
        ? null
        : image(parent, 'Logo', maxWidth: logoMaxWidth);
    final logo = (episode ? null : image(item, 'Logo', maxWidth: logoMaxWidth)) ?? parentLogo ?? inherited;
    final rawCandidates = backdropCandidates(item, parent: parent);
    final orderedCandidates = _orderBackdrops?.call(rawCandidates) ?? rawCandidates;
    final stageBacks = <ArtworkRef>[
      for (final c in orderedCandidates)
        _backdropRef(c, maxWidth: stageBackdropMaxWidth, priority: ImageFetchPriority.high),
    ];
    final stageBackdrop = stageBacks.firstOrNull;
    final cardBackdrop = orderedCandidates.isEmpty
        ? null
        : _backdropRef(orderedCandidates.first, maxWidth: cardBackdropMaxWidth);
    ArtworkPlan plan(List<ArtworkLayer> layers, {List<ArtworkRef> stack = const []}) =>
        ArtworkPlan(layers: List.unmodifiable(layers), fallbackTitle: title, stack: stack);
    return CardArtwork(
      landscape: plan([
        if (thumb != null) ArtworkLayer(source: thumb, fit: ArtworkFit.cover),
        if (cardBackdrop != null)
          ArtworkLayer(source: cardBackdrop, fit: ArtworkFit.cover, logo: logo, text: logo == null ? title : null),
        if (cardBackdrop != null && logo != null) ArtworkLayer(source: cardBackdrop, fit: ArtworkFit.cover, text: title),
      ]),
      poster: plan(
        [
          if (primary != null) ArtworkLayer(source: primary, fit: ArtworkFit.cover),
          if (cardBackdrop != null) ArtworkLayer(source: cardBackdrop, fit: ArtworkFit.cover, text: title),
        ],
        stack: collection
            .skip(1)
            .take(2)
            .map((e) => image(e, 'Primary', maxWidth: collectionStackMaxWidth))
            .whereType<ArtworkRef>()
            .toList(),
      ),
      stage: plan([
        if (stageBackdrop != null)
          ArtworkLayer(source: stageBackdrop, fit: ArtworkFit.cover, logo: logo, text: logo == null ? title : null),
        if (primary != null) ArtworkLayer(source: primary, fit: ArtworkFit.cover, blurred: true, text: title),
      ]),
      backdrops: List.unmodifiable(stageBacks),
      logo: logo,
    );
  }

  ArtworkPlan still(Json episode, Json series) {
    final primary = image(episode, 'Primary');
    final back = artwork(series).backdrops.firstOrNull;
    final label = episode['IndexNumber'] == null ? episode['Name'] as String? : '第 ${episode['IndexNumber']} 集';
    return ArtworkPlan(
      fallbackTitle: label ?? '',
      layers: [
        if (primary != null) ArtworkLayer(source: primary, fit: ArtworkFit.cover),
        if (back != null) ArtworkLayer(source: back, fit: ArtworkFit.cover, text: label),
      ],
    );
  }

  AggregatedItem aggregate(Json item) =>
      AggregatedItem(id: item['Id'].toString(), serverId: _serverId ?? server, rawData: item);

  MediaQuality? quality(Json item) {
    final sources = records(item['MediaSources']);
    final firstSource = sources.firstOrNull;
    final streams = records(firstSource?['MediaStreams'] ?? item['MediaStreams']);
    return qualityFromStreams(item, streams, source: firstSource);
  }

  MediaOrigin detectMediaOrigin(Json item, {Json? source}) {
    final path = (source?['Path'] ?? item['Path'])?.toString().trim().toLowerCase() ?? '';
    final container = (source?['Container'] ?? item['Container'])?.toString().trim().toLowerCase() ?? '';
    final protocol = (source?['Protocol'])?.toString().trim().toLowerCase() ?? '';
    final isRemote = source?['IsRemote'] == true;
    if (isRemote ||
        protocol == 'http' ||
        protocol == 'https' ||
        container == 'strm' ||
        path.endsWith('.strm') ||
        path.contains('115.com') ||
        path.contains('115cdn')) {
      return MediaOrigin.direct115;
    }
    return MediaOrigin.nasLocal;
  }

  MediaQuality? qualityFromStreams(Json item, List<Json> streams, {Json? source}) {
    final media = aggregate({...item, 'MediaStreams': streams});
    final audio = streams.where((s) => s['Type'] == 'Audio').toList();
    final selected = audio.where((s) => s['IsDefault'] == true).firstOrNull ?? audio.firstOrNull;
    final label = selected?['Title'].toString().toLowerCase().contains('atmos') == true
        ? 'Atmos'
        : const {6: '5.1', 8: '7.1'}[media.audioChannels];
    final videoRange = _videoRangeLabel(media.hdrType);
    final hasSource = source != null || item['Path'] != null;
    final origin = hasSource ? detectMediaOrigin(item, source: source) : null;
    return media.videoResolution == null && label == null && videoRange == null && origin == null
        ? null
        : MediaQuality(resolution: media.videoResolution, videoRange: videoRange, audioLabel: label, origin: origin);
  }

  static String? _videoRangeLabel(String? raw) => const {
    'dolbyvision': '杜比视界',
    'dovi': '杜比视界',
    'hdr10': 'HDR10',
    'hdr10plus': 'HDR10+',
    'hyperloggamma': 'HLG',
    'hlg': 'HLG',
    'hdr': 'HDR',
  }[raw?.trim().toLowerCase()];

  static String _cleanVersionName(Json source, Json item, String resolution, String? videoCodec) {
    final rawName = (source['Name'] as String?)?.trim() ?? '';
    final itemName = (item['Name'] as String?)?.trim() ?? '';
    var cleaned = rawName;
    if (cleaned.isNotEmpty && itemName.isNotEmpty) {
      final prefixPattern = RegExp('^${RegExp.escape(itemName)}\\s*[-–—·:]\\s*', caseSensitive: false);
      cleaned = cleaned.replaceFirst(prefixPattern, '').trim();
    }
    if (cleaned.isEmpty || cleaned.toLowerCase() == itemName.toLowerCase()) {
      final parts = [if (resolution.isNotEmpty) resolution, if (videoCodec != null && videoCodec.isNotEmpty) videoCodec];
      return parts.isNotEmpty ? parts.join(' ') : (rawName.isNotEmpty ? rawName : '默认版本');
    }
    return cleaned;
  }

  static String? _formatVideoCodec(Json? videoStream) {
    if (videoStream == null) return null;
    final rawCodec = (videoStream['Codec'] as String?)?.trim().toLowerCase() ?? '';
    if (rawCodec.isEmpty) return null;
    final codec = switch (rawCodec) {
      'hevc' || 'h265' || 'h.265' => 'HEVC',
      'h264' || 'avc' || 'h.264' => 'H.264',
      'av1' => 'AV1',
      'vp9' => 'VP9',
      _ => rawCodec.toUpperCase(),
    };
    final bitDepth = integer(videoStream['BitDepth']);
    final profile = (videoStream['Profile'] as String?)?.toLowerCase() ?? '';
    final is10Bit = bitDepth == 10 || profile.contains('10');
    return is10Bit && codec == 'HEVC' ? '$codec 10bit' : codec;
  }

  static String? _formatVersionAudio(List<Json> audioStreams) {
    if (audioStreams.isEmpty) return null;
    final selected = audioStreams.where((s) => s['IsDefault'] == true).firstOrNull ?? audioStreams.first;
    final title = '${selected['DisplayTitle'] ?? ''} ${selected['Title'] ?? ''}'.toLowerCase();
    final codecRaw = (selected['Codec'] as String?)?.trim().toLowerCase() ?? '';
    final codec = switch (codecRaw) {
      'truehd' => 'TrueHD',
      'eac3' || 'ec-3' => 'EAC3',
      'ac3' => 'AC3',
      'dts' => 'DTS',
      'aac' => 'AAC',
      'flac' => 'FLAC',
      'opus' => 'Opus',
      _ => codecRaw.isNotEmpty ? codecRaw.toUpperCase() : '',
    };
    final isAtmos = title.contains('atmos') || title.contains('全景声');
    final channels = integer(selected['Channels']);
    final rawLayout = (selected['ChannelLayout'] as String?)?.trim().toLowerCase();
    final layout = switch (rawLayout) {
      'mono' => '1.0',
      'stereo' => '2.0',
      'quad' => '4.0',
      String v when RegExp(r'^\d+\.\d+').hasMatch(v) => v.split('(').first,
      _ => const {1: '1.0', 2: '2.0', 6: '5.1', 8: '7.1'}[channels],
    };
    final parts = [
      if (codec.isNotEmpty) codec,
      if (isAtmos) '全景声',
      if (layout != null && layout.isNotEmpty) layout,
    ];
    return parts.isEmpty ? embyAudioTechnicalLabel(selected) : parts.join(' ');
  }

  static String? _basename(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    final parts = path.trim().split(RegExp(r'[/\\]'));
    return parts.where((p) => p.isNotEmpty).lastOrNull;
  }

  static String? _nonEmpty(dynamic value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  List<NamedRef> namedRefs(dynamic value) {
    final out = <NamedRef>[];
    final seen = <String>{};
    for (final entry in records(value)) {
      final id = _nonEmpty(entry['Id']);
      final name = _nonEmpty(entry['Name']);
      if (id == null || name == null || !seen.add(id)) continue;
      out.add(NamedRef(id: id, name: name));
    }
    return List.unmodifiable(out);
  }

  List<ExternalLink> externalLinks(dynamic value) {
    final out = <ExternalLink>[];
    for (final entry in records(value)) {
      final name = _nonEmpty(entry['Name']);
      final url = _nonEmpty(entry['Url']);
      if (name == null || url == null) continue;
      out.add(ExternalLink(name: name, url: url));
    }
    return List.unmodifiable(out);
  }

  List<MediaStreamDetail> streamDetails(List<Json> streams) {
    final out = <MediaStreamDetail>[];
    for (final s in streams) {
      final rawType = (s['Type'] as String?)?.trim().toLowerCase();
      final type = switch (rawType) {
        'video' => MediaStreamType.video,
        'audio' => MediaStreamType.audio,
        'subtitle' => MediaStreamType.subtitle,
        _ => null,
      };
      final index = integer(s['Index']);
      if (type == null || index == null) continue;
      final embeddedTitle = _nonEmpty(s['Title']);
      final title = _nonEmpty(s['DisplayTitle']) ?? embeddedTitle;
      out.add(
        MediaStreamDetail(
          type: type,
          index: index,
          title: title,
          embeddedTitle: embeddedTitle,
          language: _nonEmpty(s['Language']),
          codec: _nonEmpty(s['Codec']),
          profile: _nonEmpty(s['Profile']),
          level: (s['Level'] as num?)?.toDouble(),
          width: integer(s['Width']),
          height: integer(s['Height']),
          aspectRatio: _nonEmpty(s['AspectRatio']),
          isInterlaced: s['IsInterlaced'] == true,
          frameRate: ((s['RealFrameRate'] ?? s['AverageFrameRate']) as num?)?.toDouble(),
          bitrateBps: integer(s['BitRate']),
          colorPrimaries: _nonEmpty(s['ColorPrimaries']),
          colorSpace: _nonEmpty(s['ColorSpace']),
          colorTransfer: _nonEmpty(s['ColorTransfer']),
          bitDepth: integer(s['BitDepth']),
          pixelFormat: _nonEmpty(s['PixelFormat']),
          refFrames: integer(s['RefFrames']),
          channelLayout: _nonEmpty(s['ChannelLayout']),
          channels: integer(s['Channels']),
          sampleRate: integer(s['SampleRate']),
          isDefault: s['IsDefault'] == true,
          isForced: s['IsForced'] == true,
          isHearingImpaired: s['IsHearingImpaired'] == true,
          isExternal: s['IsExternal'] == true,
        ),
      );
    }
    return List.unmodifiable(out);
  }

  List<MediaVersion> versions(Json item) {
    final sources = records(item['MediaSources']);
    if (sources.isEmpty) return const [];
    final out = <MediaVersion>[];
    for (final source in sources) {
      final id = source['Id']?.toString().trim() ?? '';
      if (id.isEmpty) continue;
      final streams = records(source['MediaStreams']);
      final effectiveStreams = streams.isNotEmpty ? streams : records(item['MediaStreams']);
      final media = aggregate({...item, 'MediaStreams': effectiveStreams});
      final video = effectiveStreams.where((s) => s['Type'] == 'Video').firstOrNull;
      final audio = effectiveStreams.where((s) => s['Type'] == 'Audio').toList();
      final width = integer(video?['Width']);
      final height = integer(video?['Height']);
      final resolution = media.videoResolution ??
          (width != null && width >= 3800 || height != null && height >= 2000
              ? '4K'
              : height != null && height >= 1000
              ? '1080p'
              : height != null && height >= 680
              ? '720p'
              : 'HD');
      final videoRange = _videoRangeLabel(media.hdrType);
      final videoCodec = _formatVideoCodec(video);
      final audioLabel = _formatVersionAudio(audio);
      final sizeBytes = integer(source['Size']);
      final bitrateBps = integer(source['Bitrate']) ?? integer(video?['BitRate']);
      final origin = detectMediaOrigin(item, source: source);
      final embeddedSubs = effectiveStreams
          .where((s) => s['Type'] == 'Subtitle' && s['IsExternal'] == false)
          .map((s) => s['Language'])
          .whereType<String>()
          .toSet()
          .toList();
      out.add(
        MediaVersion(
          id: id,
          name: _cleanVersionName(source, item, resolution, videoCodec),
          resolution: resolution,
          width: width,
          height: height,
          videoRange: videoRange,
          videoCodec: videoCodec,
          audioLabel: audioLabel,
          sizeBytes: sizeBytes,
          bitrateBps: bitrateBps,
          origin: origin,
          fileName: _basename(source['Path'] as String?),
          embeddedSubtitleLanguages: embeddedSubs,
          streams: streamDetails(effectiveStreams),
        ),
      );
    }
    return List.unmodifiable(out);
  }

  String _episodeTitle(Json item, String title) {
    final number = integer(item['IndexNumber']);
    if (item['Type'] != 'Episode' || number == null) return title;
    final normalized = title.trim().toLowerCase();
    for (final path in [
      item['Path'],
      for (final source in (item['MediaSources'] as List? ?? const []))
        if (source is Map) source['Path'],
    ]) {
      final file = _basename(path?.toString())?.toLowerCase();
      if (file == null) continue;
      final dot = file.lastIndexOf('.');
      final stem = dot > 0 ? file.substring(0, dot) : file;
      if (normalized == file || normalized == stem) return '第 $number 集';
    }
    return title;
  }

  MediaCard card(Json item, {String? library, Json? parent, List<Json> collection = const []}) {
    final media = aggregate(item);
    final data = item['UserData'] as Map? ?? const {};
    final kind = switch (item['Type']) {
      'Series' => MediaKind.series,
      'Episode' => MediaKind.episode,
      'BoxSet' => MediaKind.collection,
      _ => MediaKind.movie,
    };
    final position = ticks(data['PlaybackPositionTicks']);
    final runtime = media.runtime;
    return MediaCard(
      id: item['Id'].toString(),
      kind: kind,
      libraryId: library,
      title: _episodeTitle(item, media.name),
      year: media.productionYear,
      score: media.communityRating,
      genres: media.genres.map(normalizedGenreName).toSet().toList(),
      duration: media.runtime,
      rating: media.officialRating,
      overview: media.overview,
      childCount: media.childCount,
      quality: quality(item),
      art: artwork(item, parent: parent, collection: collection),
      played: data['Played'] as bool?,
      unplayedCount: media.unplayedItemCount,
      progress: position != null && position > Duration.zero && runtime != null && runtime > Duration.zero
          ? (position.inMilliseconds / runtime.inMilliseconds).clamp(0.0, 1.0)
          : null,
      favorite: data['IsFavorite'] as bool?,
      seriesId: item['SeriesId'] as String?,
      seriesName: parent?['Name'] as String? ?? item['SeriesName'] as String?,
      seasonNumber: integer(item['ParentIndexNumber']),
      seasonId: item['SeasonId'] as String?,
      episodeNumber: integer(item['IndexNumber']),
      // Deleting a collection would only drop the grouping, not its films.
      canDelete: item['CanDelete'] == true && kind != MediaKind.collection,
      onCloud: _onCloud(item),
    );
  }

  /// A series or a disc folder names no entry file, so its folder has to tell.
  bool _onCloud(Json item) =>
      detectMediaOrigin(item, source: records(item['MediaSources']).firstOrNull) == MediaOrigin.direct115 ||
      (item['Path']?.toString() ?? '').split(RegExp(r'[/\\]')).any((part) => part.toLowerCase() == 'strm');

  PlayTarget target(Json item) => PlayTarget(
    itemId: item['Id'].toString(),
    startAt: ticks((item['UserData'] as Map?)?['PlaybackPositionTicks']),
    seriesId: item['SeriesId'] as String?,
    seasonId: item['SeasonId'] as String?,
    episodeNumber: integer(item['IndexNumber']),
  );

  AuthorizedPreviewRef preview(Json item) {
    final id = item['Id'].toString();
    final audio = item['MediaType'] == 'Audio' || item['Type'] == 'Audio';
    final uri = Uri.parse(
      '${server.replaceFirst(RegExp(r'/$'), '')}/${audio ? 'Audio' : 'Videos'}/${Uri.encodeComponent(id)}/stream',
    ).replace(queryParameters: {'Static': 'true', 'UserId': user});
    return AuthorizedPreviewRef(
      id: id,
      name: item['Name'] as String? ?? '',
      uri: uri,
      headers: {'X-Emby-Token': token},
      duration: ticks(item['RunTimeTicks']),
    );
  }
}
