import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../contracts/downloads.dart';
import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../downloads/phone_downloads_mapping.dart';
import '../downloads/phone_downloads_page.dart';
import '../downloads/phone_downloads_view.dart';
import '../login/phone_login_page.dart';
import '../search/phone_search_page.dart';
import '../settings/phone_anki_page.dart';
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

class _PreviewDownloadsPort extends ChangeNotifier
    implements PhoneDownloadsPort {
  _PreviewDownloadsPort({
    required this.offline,
    required this.usedBytes,
    required this.limitMb,
    required this.zoneBytes,
    required this.active,
    required this.completed,
  });

  @override
  final bool offline;
  @override
  final int usedBytes;
  @override
  final int limitMb;
  @override
  int get limitBytes => limitMb * 1024 * 1024;
  @override
  int? get deviceFreeBytes => null;
  @override
  final Map<PhoneStorageZone, int> zoneBytes;
  @override
  final List<PhoneDownloadEntryRecord> active;
  @override
  final List<PhoneDownloadGroupRecord> completed;
  @override
  int get pendingSyncCount => completed
      .expand((g) => g.entries)
      .where((e) => e.pendingSync)
      .length;
  @override
  int get removeWatchedHours => 24;
  @override
  bool get wifiOnly => true;

  @override
  Future<DownloadResult> download(PlayTarget target) async =>
      DownloadResult.queued;
  @override
  Future<DownloadResult> enqueueWhenWifi(PlayTarget target) async =>
      const DownloadResult(
        DownloadResultStatus.waitingWifi,
        '已加入下载 · 连上 Wi-Fi 再下',
      );
  @override
  Future<void> pause(String itemId) async {}
  @override
  Future<void> resume(String itemId) async {}
  @override
  Future<void> retry(String itemId) async {}
  @override
  Future<void> delete(String itemId) async {}
  @override
  Future<int> clearWatched() async => 0;
  @override
  Future<PlayTarget?> openDownloaded(String itemId) async => null;
  @override
  Future<void> setRemoveWatchedHours(int hours) async {}
  @override
  Future<void> setLimitMb(int mb) async {}
  @override
  Future<void> setWifiOnly(bool enabled) async {}
}

int _gb(double v) => (v * 1024 * 1024 * 1024).round();
int _mb(double v) => (v * 1024 * 1024).round();

PhoneDownloadsPort _downloadsPreviewPort({
  required bool offline,
  bool empty = false,
}) {
  if (empty) {
    return _PreviewDownloadsPort(
      offline: offline,
      usedBytes: 0,
      limitMb: 40 * 1024,
      zoneBytes: const {},
      active: const [],
      completed: const [],
    );
  }
  final tomorrow = DateTime(2026, 12, 8, 12);
  return _PreviewDownloadsPort(
    offline: offline,
    usedBytes: _gb(18.4),
    limitMb: 40 * 1024,
    zoneBytes: {
      PhoneStorageZone.tv: _gb(9.6),
      PhoneStorageZone.movie: _gb(6.2),
      PhoneStorageZone.anime: _gb(2.6),
    },
    active: [
      PhoneDownloadEntryRecord(
        itemId: '60736',
        title: '日落',
        seriesId: '60077',
        seriesTitle: '绝命毒师',
        seasonNumber: 3,
        episodeNumber: 6,
        zone: PhoneStorageZone.tv,
        status: PhoneDownloadEntryStatus.downloading,
        bytes: _gb(1.3),
        totalBytes: _gb(2.1),
        bytesPerSecond: _mb(6.4),
        progress: 0.62,
        thumbImage: _img('e', '60736'),
      ),
      PhoneDownloadEntryRecord(
        itemId: '60737',
        title: '一分钟',
        seriesId: '60077',
        seriesTitle: '绝命毒师',
        seasonNumber: 3,
        episodeNumber: 7,
        zone: PhoneStorageZone.tv,
        status: PhoneDownloadEntryStatus.waitingWifi,
        bytes: 0,
        totalBytes: _gb(2.0),
        thumbImage: _img('e', '60737'),
      ),
      PhoneDownloadEntryRecord(
        itemId: '20826',
        title: '第 10 集',
        seriesId: '20729',
        seriesTitle: '王者天下',
        seasonNumber: 1,
        episodeNumber: 10,
        zone: PhoneStorageZone.anime,
        status: PhoneDownloadEntryStatus.failed,
        bytes: 0,
        totalBytes: _gb(1.5),
        shortfallBytes: _gb(1.1),
        thumbImage: _img('e', '20826'),
      ),
    ],
    completed: [
      PhoneDownloadGroupRecord(
        id: '22749',
        title: '盗梦空间',
        entries: [
          PhoneDownloadEntryRecord(
            itemId: '22749',
            title: '盗梦空间',
            zone: PhoneStorageZone.movie,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _gb(14.2),
            card: _card('22749', '盗梦空间', MediaKind.movie),
            subtitleLanguages: const ['chi', 'eng'],
            deleteAt: tomorrow,
            pendingSync: offline,
            position: const Duration(hours: 1, minutes: 12, seconds: 40),
          ),
        ],
      ),
      PhoneDownloadGroupRecord(
        id: '60077',
        title: '绝命毒师',
        entries: [
          PhoneDownloadEntryRecord(
            itemId: '60733',
            title: '第 3 集',
            seriesId: '60077',
            seriesTitle: '绝命毒师',
            seasonNumber: 3,
            episodeNumber: 3,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _gb(1.8),
            card: _card('60077', '绝命毒师', MediaKind.series),
          ),
          PhoneDownloadEntryRecord(
            itemId: '60734',
            title: '绿灯',
            seriesId: '60077',
            seriesTitle: '绝命毒师',
            seasonNumber: 3,
            episodeNumber: 4,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _gb(1.9),
            card: _card('60077', '绝命毒师', MediaKind.series),
          ),
          PhoneDownloadEntryRecord(
            itemId: '60735',
            title: '重操旧业',
            seriesId: '60077',
            seriesTitle: '绝命毒师',
            seasonNumber: 3,
            episodeNumber: 5,
            zone: PhoneStorageZone.tv,
            status: PhoneDownloadEntryStatus.complete,
            bytes: _gb(1.9),
            card: _card('60077', '绝命毒师', MediaKind.series),
            pendingSync: offline,
            position: const Duration(minutes: 22, seconds: 10),
          ),
        ],
      ),
      if (offline)
        PhoneDownloadGroupRecord(
          id: '20729',
          title: '王者天下',
          entries: [
            PhoneDownloadEntryRecord(
              itemId: '20729_1',
              title: '第 1 集',
              seriesId: '20729',
              seriesTitle: '王者天下',
              seasonNumber: 1,
              episodeNumber: 1,
              zone: PhoneStorageZone.anime,
              status: PhoneDownloadEntryStatus.complete,
              bytes: _gb(1.3),
              card: _card('20729', '王者天下', MediaKind.series),
            ),
            PhoneDownloadEntryRecord(
              itemId: '20729_2',
              title: '第 2 集',
              seriesId: '20729',
              seriesTitle: '王者天下',
              seasonNumber: 1,
              episodeNumber: 2,
              zone: PhoneStorageZone.anime,
              status: PhoneDownloadEntryStatus.complete,
              bytes: _gb(1.3),
              card: _card('20729', '王者天下', MediaKind.series),
            ),
          ],
        ),
    ],
  );
}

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
    'u6',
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
      state: PhoneMobileNetSettingsState(
        policy: MobileNetworkPlaybackPolicy.original,
      ),
    ),
  );
  registerPhonePreview(
    'settings',
    'learning',
    (_) => const _PreviewLearningHubPage(),
  );

  // Foreign learning / AnkiDroid (P-anki, U8-anki, U8-anki-fail, U8-anki-missing)
  const ankiOkState = PhoneAnkiSettingsState(
    statusKind: PhoneAnkiStatusKind.connected,
    statusLabel: '已连接',
    pushedCount: 128,
    pendingCount: 2,
    deckName: 'EmbyView 生词',
    cardSummary: '释义 · 原句 · 原声',
    vocabSourceLabel: 'NAS · 已同步',
    vocabSummary: '130 词',
  );
  const ankiFailState = PhoneAnkiSettingsState(
    statusKind: PhoneAnkiStatusKind.connected,
    statusLabel: '已连接',
    pushedCount: 127,
    pendingCount: 3,
    lastError: 'AnkiDroid 牌组或模板不可用，稍后重试',
    deckName: 'EmbyView 生词',
    cardSummary: '释义 · 原句 · 原声',
    vocabSourceLabel: 'NAS · 已同步',
    vocabSummary: '130 词',
  );
  const ankiMissingState = PhoneAnkiSettingsState(
    statusKind: PhoneAnkiStatusKind.notInstalled,
    statusLabel: '未安装',
    waitingCount: 130,
  );
  registerPhonePreview(
    'settings',
    'anki',
    (_) => PhoneAnkiSettingsPage(
      state: ankiOkState,
      onPushNow: () {},
    ),
  );
  registerPhonePreview(
    'anki',
    'ok',
    (_) => PhoneAnkiSettingsPage(
      state: ankiOkState,
      onPushNow: () {},
    ),
  );
  registerPhonePreview(
    'anki',
    'fail',
    (_) => PhoneAnkiSettingsPage(
      state: ankiFailState,
      onRetryPush: () {},
    ),
  );
  registerPhonePreview(
    'anki',
    'missing',
    (_) => PhoneAnkiSettingsPage(
      state: ankiMissingState,
      onInstallAnki: () {},
    ),
  );

  // Downloads (wired through PhoneDownloadsView + mapPhoneDownloadsState)
  registerPhonePreview(
    'downloads',
    'default',
    (_) => PhoneDownloadsView(
      port: _downloadsPreviewPort(offline: false),
      now: () => DateTime(2026, 12, 7, 12),
    ),
  );
  registerPhonePreview(
    'downloads',
    'offline',
    (_) => PhoneDownloadsView(
      port: _downloadsPreviewPort(offline: true),
      now: () => DateTime(2026, 12, 7, 12),
    ),
  );
  registerPhonePreview(
    'downloads',
    'empty',
    (_) => PhoneDownloadsView(
      port: _downloadsPreviewPort(offline: false, empty: true),
      now: () => DateTime(2026, 12, 7, 12),
    ),
  );

  // Login (U1-server, U1-server-err, U1-user, U1-user-err)
  const loginAddresses = [
    PhoneLoginAddressItem(id: '1', url: 'https://emby.example.com'),
    PhoneLoginAddressItem(id: '2', url: 'http://nas.local:8096'),
  ];
  const loginAddressesErr = [
    PhoneLoginAddressItem(
      id: '1',
      url: 'https://emby.example.com',
      error: '超时 · 8 秒',
    ),
    PhoneLoginAddressItem(
      id: '2',
      url: 'http://nas.local:8096',
      error: '拒绝连接',
    ),
  ];
  const loginUsers = [
    PhoneLoginUserOption(id: 'sfw', name: 'sfw', colorSlot: 0),
    PhoneLoginUserOption(id: 'family', name: 'family', colorSlot: 1),
    PhoneLoginUserOption(id: 'guest', name: '访客', colorSlot: 2, hasPassword: false),
  ];
  registerPhonePreview(
    'login',
    'server',
    (_) => const PhoneLoginPage(
      state: PhoneLoginState(
        stage: PhoneLoginStage.server,
        addresses: loginAddresses,
      ),
    ),
  );
  registerPhonePreview(
    'login',
    'server-err',
    (_) => const PhoneLoginPage(
      state: PhoneLoginState(
        stage: PhoneLoginStage.server,
        addresses: loginAddressesErr,
        serverErrorTitle: '连不上',
        serverErrorDetail: '两个地址都试过了',
      ),
    ),
  );
  registerPhonePreview(
    'login',
    'user',
    (_) => const PhoneLoginPage(
      state: PhoneLoginState(
        stage: PhoneLoginStage.user,
        serverName: '家里的 Emby',
        serverMeta: 'emby.example.com · 4.10.2',
        users: loginUsers,
        selectedUserId: 'sfw',
        passwordMaskPreview: '••••••••',
      ),
    ),
  );
  registerPhonePreview(
    'login',
    'user-err',
    (_) => const PhoneLoginPage(
      state: PhoneLoginState(
        stage: PhoneLoginStage.user,
        serverName: '家里的 Emby',
        serverMeta: 'emby.example.com · 4.10.2',
        users: loginUsers,
        selectedUserId: 'sfw',
        passwordMaskPreview: '••••••••',
        authError: '密码不对 · 401',
      ),
    ),
  );

  // Users / Profiles (U1-profiles, U1-profiles-loading)
  const previewProfilesState = PhoneUsersState(
    profiles: [
      PhoneUserProfile(id: 'sfw', name: 'sfw', colorSlot: 0),
      PhoneUserProfile(id: 'family', name: 'family', colorSlot: 1, locked: true),
      PhoneUserProfile(id: 'guest', name: '访客', colorSlot: 2),
    ],
  );
  const previewProfilesLoadingState = PhoneUsersState(loading: true);
  registerPhonePreview(
    'profiles',
    'default',
    (_) => const PhoneUsersPage(state: previewProfilesState),
  );
  registerPhonePreview(
    'profiles',
    'loading',
    (_) => const PhoneUsersPage(state: previewProfilesLoadingState),
  );
  registerPhonePreview(
    'users',
    'default',
    (_) => const PhoneUsersPage(state: previewProfilesState),
  );
  registerPhonePreview(
    'users',
    'loading',
    (_) => const PhoneUsersPage(state: previewProfilesLoadingState),
  );
}

class _PreviewLearningHubPage extends StatefulWidget {
  const _PreviewLearningHubPage();

  @override
  State<_PreviewLearningHubPage> createState() =>
      _PreviewLearningHubPageState();
}

class _PreviewLearningHubPageState extends State<_PreviewLearningHubPage> {
  String _baseUrl = defaultTranslationBaseUrl;
  String _model = defaultTranslationModel;
  bool _apiKeyConfigured = false;
  String? _notice;

  @override
  Widget build(BuildContext context) {
    return PhoneLearningHubSettingsPage(
      state: PhoneSettingsState(
        ankiWordCount: 128,
        ankiConnected: true,
        ankiSummary: '128 词',
        learningModeSummary: '自动收藏 · 3 个词表',
        notice: _notice,
      ),
      aiBaseUrl: _baseUrl,
      aiModel: _model,
      aiKeyConfigured: _apiKeyConfigured,
      onSaveAiEndpoint: (address, model) async {
        setState(() {
          _baseUrl = address;
          _model = model;
          _notice = '已保存翻译服务配置';
        });
        return true;
      },
      onSaveAiKey: (value) async {
        final clean = value?.trim();
        if (clean != null && clean.isEmpty) return false;
        setState(() {
          _apiKeyConfigured = clean != null;
          _notice = clean == null ? '已从本机钥匙串清除密钥' : '已保存密钥到本机钥匙串';
        });
        return true;
      },
      onTestAiConnection: (_, _) async {},
    );
  }
}
