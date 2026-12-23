import 'package:flutter/widgets.dart';

import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';
import 'phone_settings_subpages.dart';

/// Top-level sections pushed from the phone settings ("我的") list.
enum PhoneSettingsSection {
  account,
  look,
  zones,
  playback,
  downloads,
  subtitles,
  learning,
  about,
}

/// Optional target row inside a settings subpage to scroll into view after
/// layout completes (e.g. jumping from the Downloads page battery guide banner).
enum PhoneSettingsFocusTarget {
  backgroundDownload,
}

/// Immutable state for [PhoneSettingsPage] and its section subpages.
@immutable
class PhoneSettingsState {
  const PhoneSettingsState({
    this.profileId = '',
    this.profileImage,
    this.profileName = '',
    this.serverName = '',
    this.themeMode = ThemeMode.cinema,
    this.tabBarMode = PhoneTabBarMode.iconAndText,
    this.seriesSort = ShelfSort.added,
    this.mobileNetSummary = '',
    this.skipIntro = false,
    this.defaultSubtitle = '',
    this.autoDeleteWatched = false,
    this.storageLimit = '',
    this.wifiOnlyDownload = false,
    this.ankiWordCount = 0,
    this.ankiConnected = false,
    this.ankiSummary,
    this.ankiTone,
    this.learningModeSummary = '',
    this.subtitleSourcesSummary = '',
    this.versionLabel = '',
    this.upstreamLabel = '',
    this.logSizeLabel = '',
    this.exportingLogs = false,
    this.notice,
    this.error,
  });

  final String profileId;
  final ImageProvider<Object>? profileImage;
  final String profileName;
  final String serverName;
  final ThemeMode themeMode;
  final PhoneTabBarMode tabBarMode;
  final ShelfSort seriesSort;
  final String mobileNetSummary;
  final bool skipIntro;
  final String defaultSubtitle;
  final bool autoDeleteWatched;
  final String storageLimit;
  final bool wifiOnlyDownload;
  final int ankiWordCount;
  final bool ankiConnected;
  final String? ankiSummary;
  final PhoneSettingsStatusTone? ankiTone;
  final String learningModeSummary;
  final String subtitleSourcesSummary;
  final String versionLabel;
  final String upstreamLabel;
  final String logSizeLabel;
  final bool exportingLogs;
  final String? notice;
  final String? error;
}

/// Phone "我的" / Settings root list page (Navigation v3):
/// - User header card
/// - Top group: 生词本, 切换用户
/// - Section list (no active row highlight; tapping a row pushes a full page)
/// - Bottom separate group: 退出登录
class PhoneSettingsPage extends StatefulWidget {
  const PhoneSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onOpenVocab,
    this.onSwitchUser,
    this.onOpenSection,
    this.onLogout,
  });

  final PhoneSettingsState state;
  final VoidCallback? onBack;
  final VoidCallback? onOpenVocab;
  final VoidCallback? onSwitchUser;
  final ValueChanged<PhoneSettingsSection>? onOpenSection;
  final VoidCallback? onLogout;

  @override
  State<PhoneSettingsPage> createState() => _PhoneSettingsPageState();
}

class _PhoneSettingsPageState extends State<PhoneSettingsPage> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();
  bool _confirmLogout = false;

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final onBack = widget.onBack;
    final onOpenVocab = widget.onOpenVocab;
    final onSwitchUser = widget.onSwitchUser;
    final onOpenSection = widget.onOpenSection;
    final onLogout = widget.onLogout;
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final backTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;

    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            PhoneScrollOffsetObserver(
              tracker: _scrollOffset,
              child: SingleChildScrollView(
              key: const Key('ev_phone_settings_scroll'),
              padding: EdgeInsets.fromLTRB(0, backTop + 60, 0, 32 + bottomPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // User card
                  PhoneListCard(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            PhoneAvatar(
                              profileId: state.profileId,
                              image: state.profileImage,
                              size: 52,
                              backgroundColor: PhoneColors.chart1(theme),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.profileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PhoneText.body(
                                      theme,
                                      size: 18,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  if (state.serverName.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      state.serverName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PhoneText.meta(theme, size: 14),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Top group: 生词本 & 切换用户
                  PhoneListCard(
                    children: [
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_vocab'),
                        icon: EvIcons.learn,
                        label: '生词本',
                        onTap: onOpenVocab,
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_switch_user'),
                        icon: EvIcons.users,
                        label: '切换用户',
                        onTap: onSwitchUser,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Main settings sections (no row highlighted)
                  PhoneListCard(
                    children: [
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_account'),
                        icon: EvIcons.users,
                        label: '用户与服务器',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.account),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_look'),
                        icon: EvIcons.palette,
                        label: '外观',
                        onTap: () => onOpenSection?.call(PhoneSettingsSection.look),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_zones'),
                        icon: EvIcons.zones,
                        label: '分区',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.zones),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_playback'),
                        icon: EvIcons.play,
                        label: '播放',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.playback),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_downloads'),
                        icon: EvIcons.download,
                        label: '下载',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.downloads),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_subtitles'),
                        icon: EvIcons.cc,
                        label: '字幕',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.subtitles),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_learning'),
                        icon: EvIcons.lang,
                        label: '外语学习',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.learning),
                      ),
                      PhoneSettingsRow(
                        key: const Key('ev_phone_settings_sec_about'),
                        icon: EvIcons.info,
                        label: '关于',
                        onTap: () =>
                            onOpenSection?.call(PhoneSettingsSection.about),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  // Bottom separate group: centered 退出登录 without icon
                  PhoneListCard(
                    children: [
                      PhonePressScale(
                        enabled: onLogout != null,
                        pressedScale: 0.97,
                        child: GestureDetector(
                          key: const Key('ev_phone_settings_logout'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onLogout == null
                              ? null
                              : () => setState(() => _confirmLogout = true),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 56),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Center(
                                child: Text(
                                  '退出登录',
                                  textAlign: TextAlign.center,
                                  style: PhoneText.body(
                                    theme,
                                    size: 16,
                                    weight: FontWeight.w500,
                                    color: PhoneColors.destructive(theme),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: PhoneSettingsToast(
                        key: const Key('ev_phone_settings_error'),
                        text: state.error!,
                        isError: true,
                      ),
                    )
                  else if (state.notice != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: PhoneSettingsToast(
                        key: const Key('ev_phone_settings_notice'),
                        text: state.notice!,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PhoneTopBarBackdropShield(
              scrollOffsetListenable: _scrollOffset,
              rampStart: 4.0,
              rampDistance: 36.0,
            ),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: backTop,
              child: PhoneBackButton(
                key: const Key('ev_phone_settings_back'),
                onPressed: onBack,
              ),
            ),
            PhoneBottomSheetHost(
              onDismiss: () => setState(() => _confirmLogout = false),
              child: !_confirmLogout
                  ? null
                  : Column(
                      key: const Key('ev_phone_settings_logout_confirm_sheet'),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '退出登录',
                          style: PhoneText.body(
                            theme,
                            size: 18,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '退出当前账号并返回用户选择，服务器上的数据不受影响。',
                          style: PhoneText.meta(theme, size: 14, height: 1.45),
                        ),
                        const SizedBox(height: 20),
                        PhonePressScale(
                          pressedScale: 0.97,
                          child: GestureDetector(
                            key: const Key('ev_phone_settings_logout_confirm'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              setState(() => _confirmLogout = false);
                              onLogout?.call();
                            },
                            child: Container(
                              height: PhoneMetrics.buttonLargeHeight,
                              decoration: BoxDecoration(
                                color: PhoneColors.destructive(theme),
                                borderRadius: BorderRadius.circular(
                                  PhoneMetrics.buttonLargeHeight / 2,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '退出登录',
                                style: PhoneText.body(
                                  theme,
                                  size: 16,
                                  weight: FontWeight.w600,
                                  color: const Color(0xFFFFFFFF),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        PhoneButton(
                          key: const Key('ev_phone_settings_logout_cancel'),
                          label: '取消',
                          style: PhoneButtonStyle.plain,
                          height: PhoneMetrics.buttonLargeHeight,
                          expand: true,
                          onTap: () => setState(() => _confirmLogout = false),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared settings section row used in the root list and section subpages.
class PhoneSettingsRow extends StatelessWidget {
  const PhoneSettingsRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.valueWidget,
    this.trailing,
    this.showChevron = true,
    this.enabled = true,
    this.onTap,
  });

  final EvIconData icon;
  final String label;
  final String? value;
  final Widget? valueWidget;
  final Widget? trailing;
  final bool showChevron;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tappable = enabled && onTap != null;
    final row = PhonePressScale(
      enabled: tappable,
      pressedScale: 0.97,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tappable ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                EvIcon(
                  resolvePhoneIcon(icon, isPaper: theme.isPaper),
                  size: 22,
                  color: theme.ink,
                  active: true,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(theme, size: 16),
                  ),
                ),
                if (valueWidget != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: valueWidget!,
                  ),
                ] else if (value != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      value!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ),
                ],
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ] else if (showChevron) ...[
                  const SizedBox(width: 8),
                  EvIcon(
                    EvIcons.right,
                    size: 20,
                    color: theme.ink3,
                    active: false,
                    forcePaper: false,
                    strokeScale: 1.2,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!enabled) {
      return Opacity(opacity: 0.4, child: row);
    }
    return row;
  }
}

/// Appearance section subpage (`设置 → 外观`):
/// Theme (影院 / 纸面 / 昼夜自动), bottom tab bar display mode
/// (图标 + 文字 / 图标 / 文字), and home series sort order.
class PhoneAppearanceSettingsPage extends StatelessWidget {
  const PhoneAppearanceSettingsPage({
    super.key,
    required this.themeMode,
    this.glassBlur = true,
    required this.tabBarMode,
    required this.seriesSort,
    this.onBack,
    this.onThemeChanged,
    this.onGlassBlurChanged,
    this.onTabBarModeChanged,
    this.onSeriesSortChanged,
  });

  final ThemeMode themeMode;
  final bool glassBlur;
  final PhoneTabBarMode tabBarMode;
  final ShelfSort seriesSort;
  final VoidCallback? onBack;
  final ValueChanged<ThemeMode>? onThemeChanged;
  final ValueChanged<bool>? onGlassBlurChanged;
  final ValueChanged<PhoneTabBarMode>? onTabBarModeChanged;
  final ValueChanged<ShelfSort>? onSeriesSortChanged;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_look'),
      title: '外观',
      onBack: onBack,
      children: [
        const PhoneListHeader(
          title: '主题',
          margin: EdgeInsets.fromLTRB(20, 0, 20, 10),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: PhoneSegmented<ThemeMode>(
            key: const Key('ev_phone_settings_theme_seg'),
            items: const [
              (ThemeMode.cinema, '影院'),
              (ThemeMode.paper, '纸面'),
              (ThemeMode.automatic, '昼夜自动'),
            ],
            selected: themeMode,
            onChanged: onThemeChanged,
          ),
        ),
        const PhoneListHeader(title: '材质'),
        PhoneListCard(
          children: [
            PhoneSettingsRow(
              key: const Key('ev_phone_settings_glass_blur'),
              icon: EvIcons.palette,
              label: '毛玻璃',
              trailing: PhoneSwitch(
                key: const Key('ev_toggle_glass_blur'),
                value: glassBlur,
                onChanged: onGlassBlurChanged,
              ),
            ),
          ],
        ),
        const PhoneListHeader(title: '底部标签'),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '显示方式',
                  style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '图标省地方，文字更好认',
                  style: PhoneText.meta(theme, size: 14),
                ),
                const SizedBox(height: 14),
                PhoneSegmented<PhoneTabBarMode>(
                  key: const Key('ev_phone_settings_tabbar_mode_seg'),
                  items: const [
                    (PhoneTabBarMode.iconAndText, '图标 + 文字'),
                    (PhoneTabBarMode.icon, '图标'),
                    (PhoneTabBarMode.text, '文字'),
                  ],
                  selected: tabBarMode,
                  onChanged: onTabBarModeChanged,
                ),
              ],
            ),
          ],
        ),
        const PhoneListHeader(title: '首页'),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '剧集、番剧两排的顺序',
                  style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '默认最近添加，新番和新剧一入库就排在最前',
                  style: PhoneText.meta(theme, size: 14),
                ),
                const SizedBox(height: 14),
                PhoneSegmented<ShelfSort>(
                  key: const Key('ev_phone_settings_series_sort_seg'),
                  items: const [
                    (ShelfSort.added, '最近添加'),
                    (ShelfSort.score, '评分最高'),
                    (ShelfSort.title, '按标题'),
                  ],
                  selected: seriesSort,
                  onChanged: onSeriesSortChanged,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// Playback section subpage (`设置 → 播放`).
class PhonePlaybackSettingsPage extends StatelessWidget {
  const PhonePlaybackSettingsPage({
    super.key,
    required this.mobileNetSummary,
    required this.skipIntro,
    this.onBack,
    this.onOpenMobileNet,
    this.onToggleSkipIntro,
  });

  final String mobileNetSummary;
  final bool skipIntro;
  final VoidCallback? onBack;
  final VoidCallback? onOpenMobileNet;
  final ValueChanged<bool>? onToggleSkipIntro;

  @override
  Widget build(BuildContext context) {
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_playback'),
      title: '播放',
      onBack: onBack,
      children: [
        PhoneListCard(
          children: [
            PhoneSettingsRow(
              key: const Key('ev_phone_settings_mobile_net'),
              icon: EvIcons.cell,
              label: '移动网络播放',
              value: mobileNetSummary,
              onTap: onOpenMobileNet,
            ),
            PhoneSettingsRow(
              key: const Key('ev_phone_settings_skip_intro'),
              icon: EvIcons.next,
              label: '跳过片头',
              trailing: PhoneSwitch(
                value: skipIntro,
                onChanged: onToggleSkipIntro,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Downloads section subpage (`设置 → 下载`).
/// Matches `settings:dl`: 空间上限 (20/40/80 GB/不限), 看完自动删除, 只用 Wi-Fi 下载, 移动网络播放 (先问/直接播/不播); no save path.
class PhoneDownloadsSettingsPage extends StatefulWidget {
  const PhoneDownloadsSettingsPage({
    super.key,
    required this.autoDeleteWatched,
    required this.storageLimit,
    required this.wifiOnlyDownload,
    this.storageLimitMb = 40 * 1024,
    this.mobilePlayPolicy = MobileNetworkPlaybackPolicy.wifiOnly,
    this.showBackgroundDownload = false,
    this.batteryOptimizationExempt = true,
    this.notificationsEnabled = true,
    this.focusTarget,
    this.onBack,
    this.onToggleAutoDelete,
    this.onOpenStorageLimit,
    this.onSelectStorageLimitMb,
    this.onToggleWifiOnlyDownload,
    this.onSelectMobilePlayPolicy,
    this.onOpenBatterySettings,
    this.onOpenNotificationSettings,
  });

  final bool autoDeleteWatched;
  final String storageLimit;
  final int storageLimitMb;
  final bool wifiOnlyDownload;
  final MobileNetworkPlaybackPolicy mobilePlayPolicy;
  final bool showBackgroundDownload;
  final bool batteryOptimizationExempt;
  final bool notificationsEnabled;
  final PhoneSettingsFocusTarget? focusTarget;
  final VoidCallback? onBack;
  final ValueChanged<bool>? onToggleAutoDelete;
  final VoidCallback? onOpenStorageLimit;
  final ValueChanged<int>? onSelectStorageLimitMb;
  final ValueChanged<bool>? onToggleWifiOnlyDownload;
  final ValueChanged<MobileNetworkPlaybackPolicy>? onSelectMobilePlayPolicy;
  final VoidCallback? onOpenBatterySettings;
  final VoidCallback? onOpenNotificationSettings;

  @override
  State<PhoneDownloadsSettingsPage> createState() =>
      _PhoneDownloadsSettingsPageState();
}

class _PhoneDownloadsSettingsPageState
    extends State<PhoneDownloadsSettingsPage> {
  final GlobalKey _backgroundDownloadCardKey = GlobalKey();
  bool _scrolledToTarget = false;

  @override
  void initState() {
    super.initState();
    _maybeScheduleFocusScroll();
  }

  @override
  void didUpdateWidget(PhoneDownloadsSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusTarget != widget.focusTarget ||
        (!oldWidget.showBackgroundDownload && widget.showBackgroundDownload)) {
      _scrolledToTarget = false;
      _maybeScheduleFocusScroll();
    }
  }

  void _maybeScheduleFocusScroll() {
    if (_scrolledToTarget) return;
    if (widget.focusTarget != PhoneSettingsFocusTarget.backgroundDownload ||
        !widget.showBackgroundDownload) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _scrolledToTarget) return;
      final ctx = _backgroundDownloadCardKey.currentContext;
      if (ctx == null) return;
      _scrolledToTarget = true;
      Scrollable.ensureVisible(
        ctx,
        duration: Duration.zero,
        alignment: 0.85,
      );
    });
  }

  int get _selectedPresetMb {
    if (widget.storageLimitMb <= 0) return 0;
    if (widget.storageLimitMb <= 25 * 1024) return 20 * 1024;
    if (widget.storageLimitMb <= 60 * 1024) return 40 * 1024;
    return 80 * 1024;
  }

  String get _mobilePlaySubtitle => switch (widget.mobilePlayPolicy) {
    MobileNetworkPlaybackPolicy.wifiOnly => '用移动网络时先问一次',
    MobileNetworkPlaybackPolicy.original => '用移动网络时直接播放',
    MobileNetworkPlaybackPolicy.never => '用移动网络时不播放',
  };

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_downloads'),
      title: '下载',
      onBack: widget.onBack,
      children: [
        const PhoneListHeader(
          title: '空间',
          margin: EdgeInsets.fromLTRB(20, 0, 20, 10),
        ),
        PhoneListCard(
          children: [
            Padding(
              key: const Key('ev_phone_settings_storage_limit'),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '空间上限',
                    style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '超出后新任务排队',
                    style: PhoneText.meta(theme, size: 14),
                  ),
                  const SizedBox(height: 14),
                  PhoneSegmented<int>(
                    key: const Key('ev_phone_settings_storage_limit_seg'),
                    items: const [
                      (20 * 1024, '20 GB'),
                      (40 * 1024, '40 GB'),
                      (80 * 1024, '80 GB'),
                      (0, '不限'),
                    ],
                    selected: _selectedPresetMb,
                    onChanged: (mb) {
                      if (widget.onSelectStorageLimitMb != null) {
                        widget.onSelectStorageLimitMb!(mb);
                      } else {
                        widget.onOpenStorageLimit?.call();
                      }
                    },
                  ),
                ],
              ),
            ),
            Padding(
              key: const Key('ev_phone_settings_auto_delete'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '看完自动删除',
                          style: PhoneText.body(
                            theme,
                            size: 17,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '看完次日自动清理',
                          style: PhoneText.meta(theme, size: 14),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PhoneSwitch(
                    value: widget.autoDeleteWatched,
                    onChanged: widget.onToggleAutoDelete,
                  ),
                ],
              ),
            ),
          ],
        ),
        const PhoneListHeader(title: '网络'),
        PhoneListCard(
          children: [
            Padding(
              key: const Key('ev_phone_settings_wifi_only'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '只用 Wi-Fi 下载',
                          style: PhoneText.body(
                            theme,
                            size: 17,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '用移动网络时下载自动暂停',
                          style: PhoneText.meta(theme, size: 14),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PhoneSwitch(
                    value: widget.wifiOnlyDownload,
                    onChanged: widget.onToggleWifiOnlyDownload,
                  ),
                ],
              ),
            ),
            Padding(
              key: const Key('ev_phone_settings_dl_mobile_play'),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '移动网络播放',
                    style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _mobilePlaySubtitle,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                  const SizedBox(height: 14),
                  PhoneSegmented<MobileNetworkPlaybackPolicy>(
                    key: const Key('ev_phone_settings_dl_mobile_play_seg'),
                    items: const [
                      (MobileNetworkPlaybackPolicy.wifiOnly, '先问'),
                      (MobileNetworkPlaybackPolicy.original, '直接播'),
                      (MobileNetworkPlaybackPolicy.never, '不播'),
                    ],
                    selected: widget.mobilePlayPolicy,
                    onChanged: widget.onSelectMobilePlayPolicy,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.showBackgroundDownload) ...[
          const PhoneListHeader(title: '后台'),
          PhoneListCard(
            key: _backgroundDownloadCardKey,
            children: [
              _BackgroundDownloadRow(
                batteryOptimizationExempt: widget.batteryOptimizationExempt,
                notificationsEnabled: widget.notificationsEnabled,
                onTap: () {
                  if (!widget.batteryOptimizationExempt) {
                    widget.onOpenBatterySettings?.call();
                  } else if (!widget.notificationsEnabled) {
                    widget.onOpenNotificationSettings?.call();
                  } else {
                    widget.onOpenBatterySettings?.call();
                  }
                },
                onOpenNotificationSettings: !widget.notificationsEnabled
                    ? widget.onOpenNotificationSettings
                    : null,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BackgroundDownloadRow extends StatelessWidget {
  const _BackgroundDownloadRow({
    required this.batteryOptimizationExempt,
    required this.notificationsEnabled,
    this.onTap,
    this.onOpenNotificationSettings,
  });

  final bool batteryOptimizationExempt;
  final bool notificationsEnabled;
  final VoidCallback? onTap;
  final VoidCallback? onOpenNotificationSettings;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final batteryOk = batteryOptimizationExempt;
    final notifOk = notificationsEnabled;
    final allOk = batteryOk && notifOk;
    final statusColor = allOk
        ? PhoneColors.success(theme)
        : PhoneColors.warning(theme);
    final statusSummary =
        '电池优化${batteryOk ? '已放行' : '未放行'} · 通知${notifOk ? '已开' : '未开'}';

    return PhonePressScale(
      enabled: onTap != null,
      pressedScale: 0.97,
      child: GestureDetector(
        key: const Key('ev_phone_settings_background_download'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '后台下载',
                          style: PhoneText.body(
                            theme,
                            size: 17,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                statusSummary,
                                key: const Key(
                                  'ev_phone_settings_bg_dl_status',
                                ),
                                style: PhoneText.body(
                                  theme,
                                  size: 14,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  EvIcon(
                    EvIcons.right,
                    size: 20,
                    color: theme.ink3,
                    active: false,
                    forcePaper: false,
                    strokeScale: 1.2,
                  ),
                ],
              ),
              if (!batteryOk) ...[
                const SizedBox(height: 8),
                Text(
                  '小米手机请在省电策略里选「无限制」，锁屏后下载才不会断',
                  key: const Key('ev_phone_settings_bg_dl_hint'),
                  style: PhoneText.meta(theme, size: 13),
                ),
              ],
              if (!notifOk && !batteryOk && onOpenNotificationSettings != null) ...[
                const SizedBox(height: 10),
                PhoneButton(
                  key: const Key('ev_phone_settings_bg_dl_notif_btn'),
                  label: '开启通知权限',
                  style: PhoneButtonStyle.secondary,
                  height: 36,
                  onTap: onOpenNotificationSettings,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Subtitles section subpage (`设置 → 字幕`; excludes AI generation & NAS mapping per G6).
class PhoneSubtitlesHubSettingsPage extends StatelessWidget {
  const PhoneSubtitlesHubSettingsPage({
    super.key,
    required this.defaultSubtitle,
    required this.subtitleSourcesSummary,
    this.onBack,
    this.onOpenDefaultSubtitle,
    this.onOpenSubtitleSources,
  });

  final String defaultSubtitle;
  final String subtitleSourcesSummary;
  final VoidCallback? onBack;
  final VoidCallback? onOpenDefaultSubtitle;
  final VoidCallback? onOpenSubtitleSources;

  @override
  Widget build(BuildContext context) {
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_subtitles'),
      title: '字幕',
      onBack: onBack,
      children: [
        PhoneListCard(
          children: [
            PhoneSettingsRow(
              key: const Key('ev_phone_settings_default_subtitle'),
              icon: EvIcons.cc,
              label: '默认字幕',
              value: defaultSubtitle,
              onTap: onOpenDefaultSubtitle,
            ),
            if (subtitleSourcesSummary.isNotEmpty)
              PhoneSettingsRow(
                key: const Key('ev_phone_settings_subtitle_sources'),
                icon: EvIcons.globe,
                label: '字幕来源',
                value: subtitleSourcesSummary,
                onTap: onOpenSubtitleSources,
              ),
          ],
        ),
      ],
    );
  }
}

/// Language learning section subpage (`设置 → 外语学习`).
class PhoneLearningHubSettingsPage extends StatelessWidget {
  const PhoneLearningHubSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onOpenAnki,
    this.onOpenLearningMode,
    this.aiBaseUrl = defaultTranslationBaseUrl,
    this.aiModel = defaultTranslationModel,
    this.aiKeyConfigured = false,
    this.loadingSecrets = false,
    this.savingAiEndpoint = false,
    this.busy = false,
    this.describeAiTest,
    this.onSaveAiEndpoint,
    this.onSaveAiKey,
    this.onBindAiKeyDraft,
    this.onClearAiKeyDraft,
    this.onSyncAiKeyDraft,
    this.onTestAiConnection,
    this.onClearAiTest,
  });

  final PhoneSettingsState state;
  final VoidCallback? onBack;
  final VoidCallback? onOpenAnki;
  final VoidCallback? onOpenLearningMode;
  final String aiBaseUrl;
  final String aiModel;
  final bool aiKeyConfigured;
  final bool loadingSecrets;
  final bool savingAiEndpoint;
  final bool busy;
  final PhoneAiLookupTestDisplay Function({required bool dirty})?
  describeAiTest;
  final Future<bool> Function(String address, String model)? onSaveAiEndpoint;
  final Future<bool> Function(String? value)? onSaveAiKey;
  final void Function(String? origin)? onBindAiKeyDraft;
  final VoidCallback? onClearAiKeyDraft;
  final bool Function({
    required String? previousOrigin,
    required String? currentOrigin,
    required bool blocked,
  })?
  onSyncAiKeyDraft;
  final Future<void> Function(String address, String model)? onTestAiConnection;
  final VoidCallback? onClearAiTest;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_learning'),
      title: '外语学习',
      onBack: onBack,
      children: [
        PhoneListCard(
          children: [
            PhoneSettingsRow(
              key: const Key('ev_phone_settings_anki'),
              icon: EvIcons.push,
              label: 'AnkiDroid',
              valueWidget: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: state.ankiTone != null
                          ? phoneStatusToneColor(theme, state.ankiTone!)
                          : (state.ankiConnected
                              ? PhoneColors.success(theme)
                              : PhoneColors.mutedFg(theme)),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      state.ankiSummary ?? '${state.ankiWordCount} 词',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 15),
                    ),
                  ),
                ],
              ),
              onTap: onOpenAnki,
            ),
            if (state.learningModeSummary.isNotEmpty)
              PhoneSettingsRow(
                key: const Key('ev_phone_settings_learning_mode'),
                icon: EvIcons.book,
                label: '学习模式',
                value: state.learningModeSummary,
                onTap: onOpenLearningMode,
              ),
          ],
        ),
        PhoneAiLookupSection(
          baseUrl: aiBaseUrl,
          model: aiModel,
          apiKeyConfigured: aiKeyConfigured,
          loadingSecrets: loadingSecrets,
          savingEndpoint: savingAiEndpoint,
          busy: busy,
          describeTest: describeAiTest,
          notice: state.notice,
          error: state.error,
          onSaveEndpoint: onSaveAiEndpoint,
          onSaveApiKey: onSaveAiKey,
          onBindKeyDraft: onBindAiKeyDraft,
          onClearKeyDraft: onClearAiKeyDraft,
          onSyncKeyDraft: onSyncAiKeyDraft,
          onTestConnection: onTestAiConnection,
          onClearTest: onClearAiTest,
        ),
      ],
    );
  }
}

/// About section subpage (`设置 → 关于`).
class PhoneAboutSettingsPage extends StatelessWidget {
  const PhoneAboutSettingsPage({
    super.key,
    required this.versionLabel,
    required this.upstreamLabel,
    required this.logSizeLabel,
    required this.exportingLogs,
    this.notice,
    this.error,
    this.onBack,
    this.onExportLogs,
  });

  final String versionLabel;
  final String upstreamLabel;
  final String logSizeLabel;
  final bool exportingLogs;
  final String? notice;
  final String? error;
  final VoidCallback? onBack;
  final VoidCallback? onExportLogs;

  @override
  Widget build(BuildContext context) {
    return _PhoneSectionScaffold(
      key: const Key('ev_phone_settings_page_about'),
      title: '关于',
      onBack: onBack,
      children: [
        PhoneListCard(
          children: [
            if (versionLabel.isNotEmpty)
              PhoneSettingsRow(
                key: const Key('ev_phone_settings_version'),
                icon: EvIcons.info,
                label: '版本',
                value: versionLabel,
                showChevron: false,
              ),
            if (upstreamLabel.isNotEmpty)
              PhoneSettingsRow(
                key: const Key('ev_phone_settings_upstream'),
                icon: EvIcons.card,
                label: '开源基础',
                value: upstreamLabel,
                showChevron: false,
              ),
            if (logSizeLabel.isNotEmpty)
              PhoneSettingsRow(
                key: const Key('ev_phone_settings_export_logs'),
                icon: EvIcons.download,
                label: '导出诊断日志',
                value: exportingLogs ? '导出中…' : logSizeLabel,
                enabled: !exportingLogs,
                onTap: exportingLogs ? null : onExportLogs,
              ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: PhoneSettingsToast(
              key: const Key('ev_phone_settings_error'),
              text: error!,
              isError: true,
            ),
          )
        else if (notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: PhoneSettingsToast(
              key: const Key('ev_phone_settings_notice'),
              text: notice!,
            ),
          ),
      ],
    );
  }
}

class _PhoneSectionScaffold extends StatefulWidget {
  const _PhoneSectionScaffold({
    super.key,
    required this.title,
    required this.children,
    this.onBack,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onBack;

  @override
  State<_PhoneSectionScaffold> createState() => _PhoneSectionScaffoldState();
}

class _PhoneSectionScaffoldState extends State<_PhoneSectionScaffold> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final backTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;

    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            PhoneScrollOffsetObserver(
              tracker: _scrollOffset,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  0,
                  backTop + 56,
                  0,
                  32 + bottomPad + bottomInset,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        PhoneMetrics.pagePadding,
                        4,
                        PhoneMetrics.pagePadding,
                        16,
                      ),
                      child: Text(widget.title, style: PhoneText.title(theme)),
                    ),
                    ...widget.children,
                  ],
                ),
              ),
            ),
            PhoneTopBarBackdropShield(
              scrollOffsetListenable: _scrollOffset,
              rampStart: 4.0,
              rampDistance: 36.0,
            ),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: backTop,
              child: PhoneBackButton(
                key: const Key('ev_phone_settings_section_back'),
                onPressed: widget.onBack,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Immutable state for [PhoneMobileNetSettingsPage].
@immutable
class PhoneMobileNetSettingsState {
  const PhoneMobileNetSettingsState({
    this.policy = MobileNetworkPlaybackPolicy.original,
  });

  final MobileNetworkPlaybackPolicy policy;
}

/// Mobile network playback settings subpage (3 options: original / Wi-Fi only / never).
class PhoneMobileNetSettingsPage extends StatelessWidget {
  const PhoneMobileNetSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onSelectPolicy,
  });

  final PhoneMobileNetSettingsState state;
  final VoidCallback? onBack;
  final ValueChanged<MobileNetworkPlaybackPolicy>? onSelectPolicy;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: PhoneMetrics.topBarPaddingTop,
              child: PhoneBackButton(onPressed: onBack),
            ),
            Positioned(
              left: PhoneMetrics.pagePadding,
              top: 98,
              child: Text('移动网络播放', style: PhoneText.title(theme)),
            ),
            Positioned.fill(
              top: 168,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _MobileOptionCard(
                      selected:
                          state.policy == MobileNetworkPlaybackPolicy.original,
                      icon: EvIcons.film,
                      title: '照常播原画',
                      subtitle: '和 Wi-Fi 一样，起播时提醒流量',
                      extra: '1080p 约 6 GB / 时 · 4K 约 30 GB / 时',
                      onTap: () => onSelectPolicy
                          ?.call(MobileNetworkPlaybackPolicy.original),
                    ),
                    const SizedBox(height: 12),
                    _MobileOptionCard(
                      selected:
                          state.policy == MobileNetworkPlaybackPolicy.wifiOnly,
                      icon: EvIcons.wifi,
                      title: '只在 Wi-Fi 播放',
                      subtitle: '移动网络下每次先问，可改成下载',
                      onTap: () => onSelectPolicy
                          ?.call(MobileNetworkPlaybackPolicy.wifiOnly),
                    ),
                    const SizedBox(height: 12),
                    _MobileOptionCard(
                      selected:
                          state.policy == MobileNetworkPlaybackPolicy.never,
                      icon: EvIcons.cell,
                      title: '不播',
                      subtitle: '移动网络下禁止在线播放，已下载内容不受影响',
                      onTap: () => onSelectPolicy
                          ?.call(MobileNetworkPlaybackPolicy.never),
                    ),
                    const PhoneListHeader(
                      title: '起播提醒',
                      icon: EvIcons.bell,
                      margin: EdgeInsets.fromLTRB(20, 26, 20, 12),
                    ),
                    Center(
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        decoration: BoxDecoration(
                          color: const Color.fromRGBO(28, 28, 33, 0.82),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: const Color.fromRGBO(255, 255, 255, 0.10),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EvIcon(
                              EvIcons.cell,
                              size: 20,
                              color: Color(0xFFF5F5F7),
                              active: false,
                              forcePaper: false,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '移动网络 · 原画 · 约 6.3 GB / 时',
                              style: PhoneText.body(
                                theme,
                                size: 15,
                                weight: FontWeight.w600,
                                color: const Color(0xFFF5F5F7),
                                tabular: true,
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 18,
                              margin: const EdgeInsets.symmetric(horizontal: 10),
                              color: const Color.fromRGBO(255, 255, 255, 0.25),
                            ),
                            Text(
                              '改',
                              style: PhoneText.body(
                                theme,
                                size: 15,
                                weight: FontWeight.w600,
                                color: const Color(0xFF64D2FF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileOptionCard extends StatelessWidget {
  const _MobileOptionCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.extra,
    this.onTap,
  });

  final bool selected;
  final EvIconData icon;
  final String title;
  final String subtitle;
  final String? extra;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final iconColor =
        selected ? PhoneColors.brand(theme) : PhoneColors.mutedFg(theme);
    return PhonePressScale(
      enabled: onTap != null,
      pressedScale: 0.97,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PhoneListCard(
        selected: selected,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  EvIcon(
                    icon,
                    size: 28,
                    color: iconColor,
                    active: selected,
                    accentColor: iconColor,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: PhoneText.body(
                            theme,
                            size: 17,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: PhoneText.meta(theme, size: 14),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  PhoneRadio(selected: selected),
                ],
              ),
              if (extra != null)
                Padding(
                  padding: const EdgeInsets.only(left: 42, top: 12),
                  child: Text(
                    extra!,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    );
  }
}

/// Download storage limit presets (in MB; default 40 GB = 40960 MB).
const List<(int mb, String label, String desc)> phoneStorageLimitPresets = [
  (10240, '10 GB', '约 2 部 1080p 电影'),
  (20480, '20 GB', '约 4 部电影或半季剧集'),
  (40960, '40 GB', '推荐 · 日常通勤够用'),
  (81920, '80 GB', '长途出行 · 多季离线'),
  (131072, '128 GB', '大容量存储设备'),
];

/// Download storage limit settings subpage.
class PhoneStorageLimitSettingsPage extends StatelessWidget {
  const PhoneStorageLimitSettingsPage({
    super.key,
    required this.selectedLimitMb,
    required this.usedSummary,
    this.onBack,
    this.onSelectLimitMb,
  });

  final int selectedLimitMb;
  final String usedSummary;
  final VoidCallback? onBack;
  final ValueChanged<int>? onSelectLimitMb;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 72),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 152,
                    child: Stack(
                      children: [
                        Positioned(
                          left: PhoneMetrics.topBarPaddingHorizontal,
                          top: PhoneMetrics.topBarPaddingTop,
                          child: PhoneBackButton(onPressed: onBack),
                        ),
                        Positioned(
                          left: PhoneMetrics.pagePadding,
                          top: 98,
                          child: Text('空间上限', style: PhoneText.title(theme)),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    child: Text(
                      usedSummary,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ),
                  PhoneListCard(
                    children: [
                      for (final (mb, label, desc) in phoneStorageLimitPresets)
                        GestureDetector(
                          key: Key('ev_phone_storage_limit_$mb'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelectLimitMb?.call(mb),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        label,
                                        style: PhoneText.body(
                                          theme,
                                          size: 16,
                                          weight: FontWeight.w600,
                                          tabular: true,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        desc,
                                        style: PhoneText.meta(theme, size: 14),
                                      ),
                                    ],
                                  ),
                                ),
                                PhoneRadio(selected: selectedLimitMb == mb),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
