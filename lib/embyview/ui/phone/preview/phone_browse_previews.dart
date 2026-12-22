import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../icons/ev_icons.dart';
import '../collection/phone_collection_page.dart';
import '../detail/phone_detail_page.dart';
import '../home/phone_home_page.dart';
import '../person/phone_person_page.dart';
import '../wall/phone_wall_page.dart';
import 'phone_preview.dart';

const String _fixturesDir = String.fromEnvironment('EMBYVIEW_PHONE_FIXTURES');

class _FileArtworkRef implements ArtworkRef {
  _FileArtworkRef(this.id, this._file);

  @override
  final String id;
  final File _file;

  @override
  String get cacheKey => _file.path;

  @override
  ImageProvider<Object> get image => FileImage(_file);

  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;

  @override
  double? get aspectRatio => null;

  @override
  int? get width => null;

  @override
  int? get height => null;
}

ImageProvider<Object>? _fixtureImage(String kind, String id) {
  if (kIsWeb || _fixturesDir.isEmpty) return null;
  final ext = kind == 'l' ? 'png' : 'jpg';
  final file = File('$_fixturesDir/$kind/$id.$ext');
  if (!file.existsSync()) return null;
  return FileImage(file);
}

ArtworkPlan _posterPlan(String id, String title) {
  if (kIsWeb || _fixturesDir.isEmpty) return ArtworkPlan(fallbackTitle: title);
  final file = File('$_fixturesDir/p/$id.jpg');
  if (!file.existsSync()) return ArtworkPlan(fallbackTitle: title);
  return ArtworkPlan(
    layers: [ArtworkLayer(source: _FileArtworkRef('p_$id', file), fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
}

ArtworkPlan _thumbPlan(String id, String title, {String kind = 't'}) {
  if (kIsWeb || _fixturesDir.isEmpty) return ArtworkPlan(fallbackTitle: title);
  final file = File('$_fixturesDir/$kind/$id.jpg');
  if (!file.existsSync()) return ArtworkPlan(fallbackTitle: title);
  return ArtworkPlan(
    layers: [ArtworkLayer(source: _FileArtworkRef('${kind}_$id', file), fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
}

MediaCard _movieCard(String id, String title, {int? year, double? score}) => MediaCard(
  id: id,
  kind: MediaKind.movie,
  title: title,
  year: year,
  score: score,
  art: CardArtwork(
    poster: _posterPlan(id, title),
    landscape: _thumbPlan(id, title),
  ),
);

MediaCard _seriesCard(String id, String title, {int? year, double? score}) => MediaCard(
  id: id,
  kind: MediaKind.series,
  title: title,
  year: year,
  score: score,
  art: CardArtwork(
    poster: _posterPlan(id, title),
    landscape: _thumbPlan(id, title),
  ),
);

const _defaultZones = [
  PhoneHomeZoneChip(id: 'anime', label: '番剧', icon: EvIcons.navAnime),
  PhoneHomeZoneChip(id: 'movie', label: '电影', icon: EvIcons.navMovie),
  PhoneHomeZoneChip(id: 'tv', label: '剧集', icon: EvIcons.navTv),
  PhoneHomeZoneChip(id: 'doc', label: '纪录片', icon: EvIcons.navDoc),
  PhoneHomeZoneChip(id: 'box', label: '合集', icon: EvIcons.navBox),
];

PhoneHomeState _homeDefaultState() => PhoneHomeState(
  zones: _defaultZones,
  hero: PhoneHomeHero(
    card: _movieCard('22749', '盗梦空间', year: 2010, score: 8.8),
    title: '盗梦空间',
    score: '8.8',
    metaItems: const ['2010', '动作 / 科幻', '148 分钟', 'PG-13'],
    overview: '柯布擅长潜入他人梦境窃取秘密。这一次，他要反过来在一个人的潜意识深处种下一个念头。',
    resumeLine: '剩 41 分钟',
    progress: 0.71,
    backdrop: _fixtureImage('b', '22749'),
    logo: _fixtureImage('l', '22749'),
  ),
  continueWatching: [
    PhoneHomeResumeItem(
      card: _seriesCard('60077', '绝命毒师'),
      subtitle: 'S3:E5 · 剩 31 分',
      progress: 0.35,
      thumb: _fixtureImage('t', '60077'),
    ),
    PhoneHomeResumeItem(
      card: _seriesCard('20729', '王者天下'),
      subtitle: 'S1:E9 · 剩 9 分',
      progress: 0.62,
      thumb: _fixtureImage('t', '20729'),
    ),
    PhoneHomeResumeItem(
      card: _seriesCard('21044', '地球脉动 3'),
      subtitle: 'E2 · 剩 40 分',
      progress: 0.18,
      thumb: _fixtureImage('t', '21044'),
    ),
    PhoneHomeResumeItem(
      card: _seriesCard('20725', '地。'),
      subtitle: 'E4 · 剩 15 分',
      progress: 0.51,
      thumb: _fixtureImage('t', '20725'),
    ),
  ],
  shelves: [
    PhoneHomeShelf(
      id: 'anime',
      title: '番剧 · 新加入',
      icon: EvIcons.navAnime,
      items: [
        _seriesCard('20725', '地。—关于地球的运动—'),
        _seriesCard('5938', '咔嗒咔嗒'),
        _seriesCard('20728', '克雷瓦提斯'),
        _seriesCard('20729', '王者天下'),
        _seriesCard('20726', '物语系列'),
        _seriesCard('20727', '北斗神拳'),
      ],
    ),
  ],
  downloadBadge: 2,
);

List<PhoneWallItem> _movieWallItems() {
  const specs = [
    ('22749', '盗梦空间'),
    ('70129', '卧虎藏龙'),
    ('22761', '星际穿越'),
    ('70224', '奥德赛'),
    ('68013', '逃离德黑兰'),
    ('23078', '荒野猎人'),
    ('23097', '荒野机器人'),
    ('23098', '头脑特工队2'),
    ('70342', '凶器'),
    ('70322', '国宝'),
    ('22258', '蝙蝠侠：黑暗骑士'),
    ('70164', '战·争'),
    ('23077', '毒液：最后一舞'),
    ('53887', '美国队长4'),
    ('70223', '蜘蛛侠：崭新之日'),
  ];
  return [
    for (var i = 0; i < specs.length; i++)
      PhoneWallItem(
        card: _movieCard(specs[i].$1, specs[i].$2),
        progress: i == 0 ? 0.71 : null,
        played: i == 2 || i == 5,
        unwatchedDot: i == 4,
      ),
  ];
}

PhoneWallState _wallDefaultState({PhoneWallFilterSheetState? filterSheet}) =>
    PhoneWallState.fromList(
      title: '电影',
      icon: EvIcons.navMovie,
      countLabel: '733 部',
      chips: const [
        PhoneWallChip(id: 'all', label: '全部', count: '733', selected: true),
        PhoneWallChip(id: 'unplayed', label: '未看', count: '512'),
        PhoneWallChip(id: 'fav', label: '收藏', count: '23'),
        PhoneWallChip(id: '4kdv', label: '4K 杜比视界', count: '41'),
      ],
      items: _movieWallItems(),
      activeLetter: 'D',
      filterSheet: filterSheet,
    );

PhoneDetailState _detailSeriesState({PhoneWifiAskState? wifiAsk}) => PhoneDetailState(
  card: _seriesCard('60077', '绝命毒师', year: 2008, score: 8.9),
  backdrop: _fixtureImage('b', '60077'),
  logo: _fixtureImage('l', '60077'),
  score: '8.9',
  metaLine: '★ 8.9 · 2008 · 剧情 / 犯罪 · 5 季 · 62 集',
  metaItems: const ['2008', '剧情 / 犯罪', '5 季 · 62 集'],
  contentRating: 'TV-MA',
  techTags: const ['1080p', '5.1'],
  resumeLine: 'S3 E5 · 剩 31 分钟',
  primaryProgress: 0.35,
  subtitleChipLabel: '中文',
  overview: '高中化学老师沃尔特确诊肺癌晚期，和昔日学生杰西合伙制毒，想在死前给家人留一笔钱。',
  seasons: const [
    PhoneDetailSeason(id: 's1', label: 'S1', completed: true),
    PhoneDetailSeason(id: 's2', label: 'S2', completed: true),
    PhoneDetailSeason(id: 's3', label: 'S3', progressText: '4 / 13'),
    PhoneDetailSeason(id: 's4', label: 'S4'),
    PhoneDetailSeason(id: 's5', label: 'S5'),
  ],
  selectedSeasonIndex: 2,
  nextUpIndexInSeason: 1,
  episodes: [
    PhoneDetailEpisode(
      id: '60734',
      number: 4,
      title: '绿灯',
      meta: '已看',
      still: _fixtureImage('e', '60734'),
      played: true,
    ),
    PhoneDetailEpisode(
      id: '60735',
      number: 5,
      title: '重操旧业',
      meta: '剩 31 分',
      still: _fixtureImage('e', '60735'),
      isCurrent: true,
      progress: 0.35,
    ),
    PhoneDetailEpisode(
      id: '60736',
      number: 6,
      title: '日落',
      meta: '48 分钟',
      still: _fixtureImage('e', '60736'),
      downloadState: PhoneEpisodeDownloadState.downloading,
      downloadPercent: 62,
    ),
    PhoneDetailEpisode(
      id: '60737',
      number: 7,
      title: '一分钟',
      meta: '48 分钟',
      still: _fixtureImage('e', '60737'),
      downloadState: PhoneEpisodeDownloadState.downloaded,
    ),
    PhoneDetailEpisode(
      id: '60738',
      number: 8,
      title: '终见仇敌',
      meta: '47 分钟',
      still: _fixtureImage('e', '60738'),
    ),
  ],
  wifiAsk: wifiAsk,
);

PhoneDetailState _detailMovieState() => PhoneDetailState(
  card: _movieCard('22749', '盗梦空间', year: 2010, score: 8.8),
  backdrop: _fixtureImage('b', '22749'),
  score: '8.8',
  metaLine: '★ 8.8 · 2010 · 动作 / 科幻 · 148 分钟 · 剩 41 分钟',
  metaItems: const ['2010', '动作 / 科幻', '148 分钟', '剩 41 分钟'],
  contentRating: 'PG-13',
  techTags: const ['1080p', '5.1'],
  primaryProgress: 0.71,
  subtitleChipLabel: '中文',
  overview: '柯布擅长潜入他人梦境窃取秘密。这一次，他要反过来在一个人的潜意识深处种下一个念头。',
  cast: [
    PhoneDetailCastMember(
      id: '23157',
      name: '迪卡普里奥',
      role: 'Cobb',
      portrait: _fixtureImage('c', '23157'),
    ),
    PhoneDetailCastMember(
      id: '41065',
      name: '高登-莱维特',
      role: 'Arthur',
      portrait: _fixtureImage('c', '41065'),
    ),
    PhoneDetailCastMember(
      id: '43116',
      name: '渡边谦',
      role: 'Saito',
      portrait: _fixtureImage('c', '43116'),
    ),
    PhoneDetailCastMember(
      id: '28242',
      name: 'Tom Hardy',
      role: 'Eames',
      portrait: _fixtureImage('c', '28242'),
    ),
    PhoneDetailCastMember(
      id: '43117',
      name: 'Elliot Page',
      role: 'Ariadne',
      portrait: _fixtureImage('c', '43117'),
    ),
  ],
);

PhoneCollectionState _collectionDefaultState() {
  const bond = [
    ('67923', '诺博士', '1962 · 110 分钟 · ★ 7', true),
    ('67925', '俄罗斯之恋', '1963 · 115 分钟 · ★ 7.1', true),
    ('67926', '金手指', '1964 · 110 分钟 · ★ 7.4', true),
    ('67927', '霹雳弹', '1965 · 130 分钟 · ★ 6.7', false),
    ('67928', '雷霆谷', '1967 · 117 分钟 · ★ 6.6', false),
    ('67929', '女王密使', '1969 · 142 分钟 · ★ 6.6', false),
  ];
  return PhoneCollectionState(
    title: '007 系列',
    score: '6.9',
    metaItems: const ['1962–2021', '共 53 小时 40 分'],
    overview: '英国情报局特工詹姆斯·邦德代号 007，奉命在世界各地执行任务，屡次粉碎各路野心家的阴谋。',
    backdrop: _fixtureImage('b', '48055'),
    logo: _fixtureImage('l', '48055'),
    entries: [
      for (final (id, name, meta, played) in bond)
        PhoneCollectionEntry(
          card: _movieCard(id, name),
          displayTitle: name,
          metaLine: meta,
          played: played,
        ),
    ],
  );
}

PhonePersonState _personDefaultState() {
  const nolan = [
    ('22749', '盗梦空间'),
    ('22761', '星际穿越'),
    ('22258', '蝙蝠侠：黑暗骑士'),
    ('22146', '记忆碎片'),
    ('22799', '致命魔术'),
    ('53916', '失眠症'),
    ('22873', '蝙蝠侠：侠影之谜'),
    ('22875', '蝙蝠侠：黑暗骑士崛起'),
    ('70224', '奥德赛'),
  ];
  return PhonePersonState(
    name: 'Christopher Nolan',
    metaLine: '导演 · 1970 · 伦敦',
    portrait: _fixtureImage('c', '27673'),
    roleChips: const [
      PhonePersonRoleChip(id: 'all', label: '全部', count: '9', selected: true),
      PhonePersonRoleChip(id: 'director', label: '导演', count: '5'),
      PhonePersonRoleChip(id: 'producer', label: '制片', count: '4'),
    ],
    works: [for (final (id, name) in nolan) _movieCard(id, name)],
  );
}

PhonePersonState _personNoPhotoState() => PhonePersonState(
  name: 'Cillian Murphy',
  metaLine: '演员 · 1976 · 科克',
  portrait: null,
  roleChips: const [
    PhonePersonRoleChip(id: 'all', label: '库里', count: '1', selected: true),
  ],
  works: [_movieCard('22749', '盗梦空间')],
  singleWorkHint: '库里只有这一部',
);

/// Registers all W1.2 browse page previews. Only invoked when
/// `EMBYVIEW_PHONE_PREVIEW=true` (or in unit tests).
void registerW12BrowsePreviews() {
  // Home
  registerPhonePreview('home', 'default', (_) => PhoneHomePage(state: _homeDefaultState()));
  registerPhonePreview('home', 'paper', (_) => PhoneHomePage(state: _homeDefaultState()));
  registerPhonePreview(
    'home',
    'loading',
    (_) => const PhoneHomePage(state: PhoneHomeState(loading: true, downloadBadge: 0)),
  );
  registerPhonePreview(
    'home',
    'error',
    (_) => const PhoneHomePage(
      state: PhoneHomeState(
        errorTitle: '连不上家里的 Emby',
        errorDetails: '主地址 · 超时\n备用地址 · 拒绝连接',
        offlineDownloadCount: 5,
        downloadBadge: 2,
      ),
    ),
  );
  registerPhonePreview(
    'home',
    'empty',
    (_) => const PhoneHomePage(
      state: PhoneHomeState(
        emptyLibraries: true,
        emptySubtitle: '家里的 Emby · sfw 没有可看的片库',
        downloadBadge: 0,
      ),
    ),
  );

  // Wall
  registerPhonePreview('wall', 'default', (_) => PhoneWallPage(state: _wallDefaultState()));
  registerPhonePreview('wall', 'paper', (_) => PhoneWallPage(state: _wallDefaultState()));
  registerPhonePreview(
    'wall',
    'filter',
    (_) => PhoneWallPage(
      state: _wallDefaultState(
        filterSheet: const PhoneWallFilterSheetState(
          sort: WallSort.added,
          descending: true,
          watchFilter: WatchFilter.unplayed,
          genres: [
            PhoneWallFacetChip(id: '动作', label: '动作'),
            PhoneWallFacetChip(id: '科幻', label: '科幻'),
            PhoneWallFacetChip(id: '剧情', label: '剧情'),
            PhoneWallFacetChip(id: '犯罪', label: '犯罪'),
            PhoneWallFacetChip(id: '喜剧', label: '喜剧'),
            PhoneWallFacetChip(id: '冒险', label: '冒险'),
            PhoneWallFacetChip(id: '惊悚', label: '惊悚'),
            PhoneWallFacetChip(id: '爱情', label: '爱情'),
            PhoneWallFacetChip(id: '动画', label: '动画'),
          ],
          selectedGenreId: '科幻',
          decades: [
            PhoneWallFacetChip(id: '2020s', label: '2020s'),
            PhoneWallFacetChip(id: '2010s', label: '2010s'),
            PhoneWallFacetChip(id: '2000s', label: '2000s'),
            PhoneWallFacetChip(id: 'earlier', label: '更早'),
          ],
          resultCount: 48,
          unit: '部',
        ),
      ),
    ),
  );
  registerPhonePreview(
    'wall',
    'loading',
    (_) => const PhoneWallPage(
      state: PhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        countLabel: '733 部',
        loading: true,
      ),
    ),
  );
  registerPhonePreview(
    'wall',
    'empty',
    (_) => const PhoneWallPage(
      state: PhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        countLabel: '733 部',
        chips: [
          PhoneWallChip(id: 'unplayed', label: '未看', selected: true, removable: true),
          PhoneWallChip(id: 'scifi', label: '科幻', selected: true, removable: true),
          PhoneWallChip(id: 'earlier', label: '更早', selected: true, removable: true),
        ],
        emptySummary: '未看 · 科幻 · 更早',
      ),
    ),
  );
  registerPhonePreview(
    'wall',
    'error',
    (_) => const PhoneWallPage(
      state: PhoneWallState(
        title: '电影',
        icon: EvIcons.navMovie,
        countLabel: '733 部',
        errorTitle: '片库没加载出来',
        errorDetails: '请求超时 · 15 秒',
      ),
    ),
  );

  // Detail
  registerPhonePreview('detail', 'series', (_) => PhoneDetailPage(state: _detailSeriesState()));
  registerPhonePreview('detail', 'movie', (_) => PhoneDetailPage(state: _detailMovieState()));
  registerPhonePreview(
    'detail',
    'loading',
    (_) => const PhoneDetailPage(state: PhoneDetailState(loading: true)),
  );
  registerPhonePreview(
    'detail',
    'error',
    (_) => const PhoneDetailPage(
      state: PhoneDetailState(
        errorTitle: '详情没加载出来',
        errorDetails: '500 · 服务器内部错误',
      ),
    ),
  );
  registerPhonePreview(
    'detail',
    'wifi-ask',
    (_) => PhoneDetailPage(
      state: _detailSeriesState(wifiAsk: const PhoneWifiAskState()),
    ),
  );

  // Collection
  registerPhonePreview(
    'collection',
    'default',
    (_) => PhoneCollectionPage(state: _collectionDefaultState()),
  );
  registerPhonePreview(
    'collection',
    'loading',
    (_) => const PhoneCollectionPage(state: PhoneCollectionState(loading: true)),
  );

  // Person
  registerPhonePreview('person', 'default', (_) => PhonePersonPage(state: _personDefaultState()));
  registerPhonePreview('person', 'nophoto', (_) => PhonePersonPage(state: _personNoPhotoState()));
}
