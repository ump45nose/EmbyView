import 'package:flutter/widgets.dart';

import '../../../contracts/preferences.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';
import 'phone_settings_subpages.dart';

enum PhoneMobileNetPolicy { original, wifiOnly }

/// Optional anchor section that [PhoneSettingsPage] can scroll to on open.
enum PhoneSettingsSection { top, downloads }

/// Immutable state for [PhoneSettingsPage].
@immutable
class PhoneSettingsState {
  const PhoneSettingsState({
    this.profileId = '',
    this.profileName = '',
    this.serverName = '',
    this.themeMode = ThemeMode.cinema,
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
    this.subtitleSourcesWarning = false,
    this.aiSummary = '',
    this.nasSummary = '',
    this.nasTone = PhoneSettingsStatusTone.warn,
    this.versionLabel = '',
    this.upstreamLabel = '',
    this.logSizeLabel = '',
    this.exportingLogs = false,
    this.notice,
    this.error,
  });

  final String profileId;
  final String profileName;
  final String serverName;
  final ThemeMode themeMode;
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
  final bool subtitleSourcesWarning;
  final String aiSummary;
  final String nasSummary;
  final PhoneSettingsStatusTone nasTone;
  final String versionLabel;
  final String upstreamLabel;
  final String logSizeLabel;
  final bool exportingLogs;
  final String? notice;
  final String? error;
}

/// Phone main settings page (both cinema and paper themes).
class PhoneSettingsPage extends StatefulWidget {
  const PhoneSettingsPage({
    super.key,
    required this.state,
    this.initialSection,
    this.onBack,
    this.onSwitchUser,
    this.onThemeChanged,
    this.onOpenMobileNet,
    this.onToggleSkipIntro,
    this.onOpenDefaultSubtitle,
    this.onToggleAutoDelete,
    this.onOpenStorageLimit,
    this.onToggleWifiOnlyDownload,
    this.onOpenAnki,
    this.onOpenLearningMode,
    this.onOpenSubtitleSources,
    this.onOpenAi,
    this.onOpenNas,
    this.onExportLogs,
  });

  final PhoneSettingsState state;
  final PhoneSettingsSection? initialSection;
  final VoidCallback? onBack;
  final VoidCallback? onSwitchUser;
  final ValueChanged<ThemeMode>? onThemeChanged;
  final VoidCallback? onOpenMobileNet;
  final ValueChanged<bool>? onToggleSkipIntro;
  final VoidCallback? onOpenDefaultSubtitle;
  final ValueChanged<bool>? onToggleAutoDelete;
  final VoidCallback? onOpenStorageLimit;
  final ValueChanged<bool>? onToggleWifiOnlyDownload;
  final VoidCallback? onOpenAnki;
  final VoidCallback? onOpenLearningMode;
  final VoidCallback? onOpenSubtitleSources;
  final VoidCallback? onOpenAi;
  final VoidCallback? onOpenNas;
  final VoidCallback? onExportLogs;

  @override
  State<PhoneSettingsPage> createState() => _PhoneSettingsPageState();
}

class _PhoneSettingsPageState extends State<PhoneSettingsPage> {
  final _scrollController = ScrollController();
  final _downloadsHeaderKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.initialSection == PhoneSettingsSection.downloads) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToDownloads());
    }
  }

  @override
  void didUpdateWidget(PhoneSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection &&
        widget.initialSection == PhoneSettingsSection.downloads) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToDownloads());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToDownloads() {
    if (!mounted) return;
    final ctx = _downloadsHeaderKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.08,
      duration: Duration.zero,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final state = widget.state;
    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            SingleChildScrollView(
              key: const Key('ev_phone_settings_scroll'),
            controller: _scrollController,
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
                        child: PhoneIconButton(
                          icon: EvIcons.left,
                          semanticLabel: '返回',
                          onTap: widget.onBack,
                        ),
                      ),
                      Positioned(
                        left: PhoneMetrics.pagePadding,
                        top: 98,
                        child: Text('设置', style: PhoneText.title(theme)),
                      ),
                    ],
                  ),
                ),
                // Account card
                PhoneListCard(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onSwitchUser,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            PhoneAvatar(
                              profileId: state.profileId,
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
                                    style: PhoneText.body(theme, size: 18, weight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    state.serverName,
                                    style: PhoneText.meta(theme, size: 14),
                                  ),
                                ],
                              ),
                            ),
                            PhoneChip(
                              label: '切换',
                              height: 36,
                              leading: EvIcon(EvIcons.users, size: 18, color: theme.ink, active: false),
                              onTap: widget.onSwitchUser,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                // Appearance
                const PhoneListHeader(title: '外观', icon: EvIcons.palette),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: PhoneSegmented<ThemeMode>(
                    items: const [
                      (ThemeMode.paper, '纸面'),
                      (ThemeMode.cinema, '影院'),
                      (ThemeMode.automatic, '昼夜自动'),
                    ],
                    selected: state.themeMode,
                    onChanged: widget.onThemeChanged,
                  ),
                ),
                // Playback
                const PhoneListHeader(title: '播放', icon: EvIcons.play),
                PhoneListCard(
                  children: [
                    _SettingsRow(
                      key: const Key('ev_phone_settings_mobile_net'),
                      icon: EvIcons.cell,
                      label: '移动网络播放',
                      value: state.mobileNetSummary,
                      onTap: widget.onOpenMobileNet,
                    ),
                    _SettingsRow(
                      key: const Key('ev_phone_settings_skip_intro'),
                      icon: EvIcons.next,
                      label: '跳过片头',
                      trailing: PhoneSwitch(
                        value: state.skipIntro,
                        onChanged: widget.onToggleSkipIntro,
                      ),
                    ),
                    _SettingsRow(
                      key: const Key('ev_phone_settings_default_subtitle'),
                      icon: EvIcons.cc,
                      label: '默认字幕',
                      value: state.defaultSubtitle,
                      onTap: widget.onOpenDefaultSubtitle,
                    ),
                  ],
                ),
                // Downloads
                PhoneListHeader(
                  key: _downloadsHeaderKey,
                  title: '下载',
                  icon: EvIcons.download,
                ),
                PhoneListCard(
                  children: [
                    _SettingsRow(
                      key: const Key('ev_phone_settings_auto_delete'),
                      icon: EvIcons.trash,
                      label: '看完自动删除',
                      trailing: PhoneSwitch(
                        value: state.autoDeleteWatched,
                        onChanged: widget.onToggleAutoDelete,
                      ),
                    ),
                    _SettingsRow(
                      key: const Key('ev_phone_settings_storage_limit'),
                      icon: EvIcons.stack,
                      label: '空间上限',
                      value: state.storageLimit,
                      onTap: widget.onOpenStorageLimit,
                    ),
                    _SettingsRow(
                      key: const Key('ev_phone_settings_wifi_only'),
                      icon: EvIcons.wifi,
                      label: '只用 Wi-Fi 下载',
                      trailing: PhoneSwitch(
                        value: state.wifiOnlyDownload,
                        onChanged: widget.onToggleWifiOnlyDownload,
                      ),
                    ),
                  ],
                ),
                // Language learning
                const PhoneListHeader(title: '外语学习', icon: EvIcons.lang),
                PhoneListCard(
                  children: [
                    _SettingsRow(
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
                      onTap: widget.onOpenAnki,
                    ),
                    if (state.learningModeSummary.isNotEmpty)
                      _SettingsRow(
                        key: const Key('ev_phone_settings_learning_mode'),
                        icon: EvIcons.book,
                        label: '学习模式',
                        value: state.learningModeSummary,
                        onTap: widget.onOpenLearningMode,
                      ),
                  ],
                ),
                // Subtitles & AI translation
                if (state.subtitleSourcesSummary.isNotEmpty ||
                    state.aiSummary.isNotEmpty) ...[
                  const PhoneListHeader(title: '字幕与翻译', icon: EvIcons.aisub),
                  PhoneListCard(
                    children: [
                      if (state.subtitleSourcesSummary.isNotEmpty)
                        _SettingsRow(
                          key: const Key('ev_phone_settings_subtitle_sources'),
                          icon: EvIcons.globe,
                          label: '字幕来源',
                          valueWidget: Text(
                            state.subtitleSourcesSummary,
                            style: PhoneText.meta(
                              theme,
                              size: 15,
                              color: state.subtitleSourcesWarning
                                  ? PhoneColors.warning(theme)
                                  : PhoneColors.mutedFg(theme),
                            ),
                          ),
                          onTap: widget.onOpenSubtitleSources,
                        ),
                      if (state.aiSummary.isNotEmpty)
                        _SettingsRow(
                          key: const Key('ev_phone_settings_ai'),
                          icon: EvIcons.spark,
                          label: 'AI 翻译',
                          value: state.aiSummary,
                          onTap: widget.onOpenAi,
                        ),
                    ],
                  ),
                ],
                // NAS connection
                if (state.nasSummary.isNotEmpty) ...[
                  const PhoneListHeader(title: 'NAS 连接', icon: EvIcons.server),
                  PhoneListCard(
                    children: [
                      _SettingsRow(
                        key: const Key('ev_phone_settings_nas'),
                        icon: EvIcons.folder,
                        label: 'NAS 字幕目录',
                        valueWidget: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: phoneStatusToneColor(theme, state.nasTone),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                state.nasSummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PhoneText.meta(theme, size: 15),
                              ),
                            ),
                          ],
                        ),
                        onTap: widget.onOpenNas,
                      ),
                    ],
                  ),
                ],
                // About
                if (state.versionLabel.isNotEmpty ||
                    state.upstreamLabel.isNotEmpty ||
                    state.logSizeLabel.isNotEmpty) ...[
                  const PhoneListHeader(title: '关于', icon: EvIcons.info),
                  PhoneListCard(
                    children: [
                      if (state.versionLabel.isNotEmpty)
                        _SettingsRow(
                          key: const Key('ev_phone_settings_version'),
                          icon: EvIcons.info,
                          label: '版本',
                          value: state.versionLabel,
                          showChevron: false,
                        ),
                      if (state.upstreamLabel.isNotEmpty)
                        _SettingsRow(
                          key: const Key('ev_phone_settings_upstream'),
                          icon: EvIcons.card,
                          label: '开源基础',
                          value: state.upstreamLabel,
                          showChevron: false,
                        ),
                      if (state.logSizeLabel.isNotEmpty)
                        _SettingsRow(
                          key: const Key('ev_phone_settings_export_logs'),
                          icon: EvIcons.download,
                          label: '导出诊断日志',
                          value: state.exportingLogs
                              ? '导出中…'
                              : state.logSizeLabel,
                          onTap: state.exportingLogs
                              ? null
                              : widget.onExportLogs,
                        ),
                    ],
                  ),
                ],
                if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Text(
                      state.error!,
                      key: const Key('ev_phone_settings_error'),
                      style: PhoneText.body(
                        theme,
                        size: 14,
                        color: PhoneColors.destructive(theme),
                      ),
                    ),
                  )
                else if (state.notice != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Text(
                      state.notice!,
                      key: const Key('ev_phone_settings_notice'),
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: PhoneColors.success(theme),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const PhoneBottomFade(height: 60),
        ],
      ),
    ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.valueWidget,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  final EvIconData icon;
  final String label;
  final String? value;
  final Widget? valueWidget;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              EvIcon(
                resolvePhoneIcon(icon, isPaper: theme.isPaper),
                size: 22,
                color: PhoneColors.mutedFg(theme),
                active: false,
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
                  size: 18,
                  color: PhoneColors.faint(theme),
                  active: false,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Immutable state for [PhoneMobileNetSettingsPage].
@immutable
class PhoneMobileNetSettingsState {
  const PhoneMobileNetSettingsState({
    this.policy = PhoneMobileNetPolicy.original,
  });

  final PhoneMobileNetPolicy policy;
}

/// Mobile network playback settings subpage (2 options: original / Wi-Fi only).
class PhoneMobileNetSettingsPage extends StatelessWidget {
  const PhoneMobileNetSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onSelectPolicy,
  });

  final PhoneMobileNetSettingsState state;
  final VoidCallback? onBack;
  final ValueChanged<PhoneMobileNetPolicy>? onSelectPolicy;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final isOriginal = state.policy == PhoneMobileNetPolicy.original;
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
              child: PhoneIconButton(
                icon: EvIcons.left,
                semanticLabel: '返回',
                onTap: onBack,
              ),
            ),
          Positioned(
            left: PhoneMetrics.pagePadding,
            top: 98,
            child: Text('移动网络播放', style: PhoneText.title(theme)),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 168,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MobileOptionCard(
                  selected: isOriginal,
                  icon: EvIcons.film,
                  title: '照常播原画',
                  subtitle: '和 Wi-Fi 一样，起播时提醒流量',
                  extra: '1080p 约 6 GB / 时 · 4K 约 30 GB / 时',
                  onTap: () => onSelectPolicy?.call(PhoneMobileNetPolicy.original),
                ),
                const SizedBox(height: 12),
                _MobileOptionCard(
                  selected: !isOriginal,
                  icon: EvIcons.wifi,
                  title: '只在 Wi-Fi 播放',
                  subtitle: '移动网络下每次先问，可改成下载',
                  onTap: () => onSelectPolicy?.call(PhoneMobileNetPolicy.wifiOnly),
                ),
                const PhoneListHeader(
                  title: '起播提醒',
                  icon: EvIcons.bell,
                  margin: EdgeInsets.fromLTRB(32, 26, 20, 12),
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
    final iconColor = selected ? PhoneColors.brand(theme) : PhoneColors.mutedFg(theme);
    return GestureDetector(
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
                          style: PhoneText.body(theme, size: 17, weight: FontWeight.w600),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Download storage-limit subpage pushed from Settings -> 下载 -> 空间上限.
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

  static const List<int> _presetsMb = [
    0,
    10240,
    20480,
    40960,
    81920,
    102400,
  ];

  static String _labelFor(int mb) {
    if (mb <= 0) return '不限';
    final gb = mb / 1024.0;
    if ((gb - gb.roundToDouble()).abs() < 0.05) {
      return '${gb.round()} GB';
    }
    return '${gb.toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final options = <int>{..._presetsMb, selectedLimitMb}.toList()..sort();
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
                        child: PhoneIconButton(
                          key: const Key('ev_phone_storage_limit_back'),
                          icon: EvIcons.left,
                          semanticLabel: '返回',
                          onTap: onBack,
                        ),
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
                  padding: const EdgeInsets.fromLTRB(
                    PhoneMetrics.pagePadding,
                    0,
                    PhoneMetrics.pagePadding,
                    16,
                  ),
                  child: Text(
                    usedSummary,
                    style: PhoneText.meta(theme, size: 15),
                  ),
                ),
                PhoneListCard(
                  children: [
                    for (final mb in options)
                      GestureDetector(
                        key: Key('ev_phone_storage_limit_$mb'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onSelectLimitMb?.call(mb),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _labelFor(mb),
                                    style: PhoneText.body(
                                      theme,
                                      size: 16,
                                      weight: mb == selectedLimitMb
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      tabular: true,
                                    ),
                                  ),
                                ),
                                PhoneRadio(selected: mb == selectedLimitMb),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const PhoneBottomFade(height: 60),
        ],
      ),
    ),
    );
  }
}
