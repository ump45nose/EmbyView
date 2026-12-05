import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../downloads/phone_downloads_page.dart';
import '../search/phone_search_page.dart';
import '../settings/phone_settings_page.dart';
import '../users/phone_users_page.dart';
import 'phone_preview.dart';

const String _fixturesDir = String.fromEnvironment('EMBYVIEW_PHONE_FIXTURES');

class _FixtureArtRef implements ArtworkRef {
  _FixtureArtRef(this.id, this._file);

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

ImageProvider<Object>? _img(String kind, String id) {
  if (kIsWeb || _fixturesDir.isEmpty) return null;
  final ext = kind == 'l' ? 'png' : 'jpg';
  final file = File('$_fixturesDir/$kind/$id.$ext');
  if (!file.existsSync()) return null;
  return FileImage(file);
}

ArtworkPlan _poster(String id, String title) {
  if (kIsWeb || _fixturesDir.isEmpty) return ArtworkPlan(fallbackTitle: title);
  final file = File('$_fixturesDir/p/$id.jpg');
  if (!file.existsSync()) return ArtworkPlan(fallbackTitle: title);
  return ArtworkPlan(
    layers: [ArtworkLayer(source: _FixtureArtRef('p_$id', file), fit: ArtworkFit.cover)],
    fallbackTitle: title,
  );
}

MediaCard _card(String id, String title, MediaKind kind, {int? year}) => MediaCard(
  id: id,
  kind: kind,
  title: title,
  year: year,
  art: CardArtwork(poster: _poster(id, title)),
);

PhoneSearchState _searchDefaultState() {
  const genres = [
    ('动作', '70223'),
    ('科幻', '54606'),
    ('犯罪', '23068'),
    ('动画', '22561'),
    ('喜剧', '23098'),
    ('纪录', '21044'),
    ('爱情', '70129'),
    ('悬疑', '22429'),
  ];
  return PhoneSearchState(
    recentQueries: const ['诺兰', '王者天下', '地球脉动', 'Tom Hardy', '幕府将军'],
    genres: [
      for (final (name, id) in genres)
        PhoneSearchGenreTile(id: id, name: name, thumb: _img('t', id)),
    ],
  );
}

PhoneSearchState _searchResultsState() {
  const results = [
    ('22749', '盗梦空间', 2010),
    ('22761', '星际穿越', 2014),
    ('22258', '蝙蝠侠：黑暗骑士', 2008),
    ('22146', '记忆碎片', 2000),
    ('22799', '致命魔术', 2006),
  ];
  return PhoneSearchState(
    query: '诺兰',
    people: [
      PhoneSearchPersonResult(
        id: '27673',
        name: 'Christopher Nolan',
        subtitle: '导演 · 库里 9 部',
        portrait: _img('c', '27673'),
      ),
    ],
    mediaTotalCount: 9,
    mediaResults: [
      for (final (id, title, year) in results)
        PhoneSearchMediaResult(
          card: _card(id, title, MediaKind.movie, year: year),
          zoneIcon: EvIcons.navMovie,
          metaLine: '电影 · $year',
        ),
    ],
  );
}

PhoneDownloadsState _downloadsState({required bool offline}) => PhoneDownloadsState(
  offline: offline,
  pendingSyncCount: offline ? 2 : 0,
  usedGb: 18.4,
  limitGb: 40,
  segments: const [
    PhoneStorageSegment(zone: PhoneStorageZone.tv, label: '剧集', gb: 9.6),
    PhoneStorageSegment(zone: PhoneStorageZone.movie, label: '电影', gb: 6.2),
    PhoneStorageSegment(zone: PhoneStorageZone.anime, label: '番剧', gb: 2.6),
  ],
  activeTasks: offline
      ? const []
      : [
          PhoneDownloadTask(
            id: '60736',
            title: '绝命毒师 · S3:E6',
            status: PhoneDownloadTaskStatus.active,
            subtitle: '1.3 / 2.1 GB · 6.4 MB/s',
            progress: 0.62,
            thumb: _img('e', '60736'),
          ),
          PhoneDownloadTask(
            id: '60737',
            title: '绝命毒师 · S3:E7',
            status: PhoneDownloadTaskStatus.waitingWifi,
            subtitle: '等 Wi-Fi',
            thumb: _img('e', '60737'),
          ),
          PhoneDownloadTask(
            id: '20826',
            title: '王者天下 · S1:E10',
            status: PhoneDownloadTaskStatus.failed,
            subtitle: '空间不足 · 差 1.1 GB',
            thumb: _img('e', '20826'),
          ),
        ],
  downloaded: [
    PhoneDownloadedItem(
      card: _card('22749', '盗梦空间', MediaKind.movie),
      subtitle: offline ? '看到 1:12:40 · 待回写' : '14.2 GB · 中 / 英字幕',
      statusChip: offline ? null : '看完 · 明天删',
      pendingSync: offline,
    ),
    PhoneDownloadedItem(
      card: _card('60077', '绝命毒师', MediaKind.series),
      subtitle: offline ? 'S3:E5 看到 22:10 · 待回写' : '3 集 · 5.6 GB',
    ),
    if (offline)
      PhoneDownloadedItem(
        card: _card('20729', '王者天下', MediaKind.series),
        subtitle: '2 集 · 2.6 GB',
      ),
  ],
);

/// Registers all W1.3 preview states (search / settings / downloads / users).
void registerW13MorePreviews() {
  // Search
  registerPhonePreview('search', 'default', (_) => PhoneSearchPage(state: _searchDefaultState()));
  registerPhonePreview('search', 'results', (_) => PhoneSearchPage(state: _searchResultsState()));
  registerPhonePreview(
    'search',
    'loading',
    (_) => const PhoneSearchPage(state: PhoneSearchState(query: '诺兰', loading: true)),
  );
  registerPhonePreview(
    'search',
    'none',
    (_) => const PhoneSearchPage(state: PhoneSearchState(query: '纳兰性德')),
  );

  // Settings
  PhoneSettingsState settingsPreviewState(ThemeMode mode) => PhoneSettingsState(
    profileId: 'sfw',
    profileName: 'sfw',
    serverName: '家里的 Emby',
    themeMode: mode,
    mobileNetSummary: '原画 · 起播提醒',
    skipIntro: true,
    defaultSubtitle: '中文',
    autoDeleteWatched: true,
    storageLimit: '40 GB',
    wifiOnlyDownload: true,
    ankiWordCount: 128,
    ankiConnected: true,
  );
  registerPhonePreview(
    'settings',
    'default',
    (_) => PhoneSettingsPage(state: settingsPreviewState(ThemeMode.cinema)),
  );
  registerPhonePreview(
    'settings',
    'paper',
    (_) => PhoneSettingsPage(state: settingsPreviewState(ThemeMode.paper)),
  );
  registerPhonePreview(
    'settings',
    'mobile',
    (_) => const PhoneMobileNetSettingsPage(
      state: PhoneMobileNetSettingsState(policy: PhoneMobileNetPolicy.original),
    ),
  );

  // Downloads
  registerPhonePreview(
    'downloads',
    'default',
    (_) => PhoneDownloadsPage(state: _downloadsState(offline: false)),
  );
  registerPhonePreview(
    'downloads',
    'offline',
    (_) => PhoneDownloadsPage(state: _downloadsState(offline: true)),
  );
  registerPhonePreview(
    'downloads',
    'empty',
    (_) => const PhoneDownloadsPage(state: PhoneDownloadsState(limitGb: 40)),
  );

  // Users
  registerPhonePreview(
    'users',
    'default',
    (_) => const PhoneUsersPage(
      state: PhoneUsersState(
        profiles: [
          PhoneUserProfile(id: 'sfw', name: 'sfw', colorSlot: 0),
          PhoneUserProfile(id: 'family', name: 'family', colorSlot: 1, locked: true),
          PhoneUserProfile(id: 'guest', name: '访客', colorSlot: 2),
        ],
      ),
    ),
  );
  registerPhonePreview(
    'users',
    'loading',
    (_) => const PhoneUsersPage(state: PhoneUsersState(loading: true)),
  );
}
