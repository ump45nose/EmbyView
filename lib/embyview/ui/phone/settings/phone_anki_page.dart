import 'package:flutter/widgets.dart';

import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// High-level AnkiDroid integration state rendered by [PhoneAnkiSettingsPage].
enum PhoneAnkiStatusKind {
  checking,
  connected,
  notAuthorized,
  needsSetup,
  notInstalled,
}

/// Immutable presentation state for [PhoneAnkiSettingsPage], reflecting only
/// fields backed by [AnkiPushState] and [VocabSyncStatus].
@immutable
class PhoneAnkiSettingsState {
  const PhoneAnkiSettingsState({
    this.statusKind = PhoneAnkiStatusKind.checking,
    this.statusLabel = '正在检查…',
    this.pushedCount = 0,
    this.pendingCount = 0,
    this.lastError,
    this.deckName = 'EmbyView 生词',
    this.cardSummary = '释义 · 原句 · 原声',
    this.vocabSourceLabel = '仅本机生词表',
    this.vocabSummary = '0 词',
    this.vocabSyncReason,
    this.waitingCount = 0,
    this.pushing = false,
    this.notice,
  });

  final PhoneAnkiStatusKind statusKind;
  final String statusLabel;
  final int pushedCount;
  final int pendingCount;
  final String? lastError;
  final String deckName;
  final String cardSummary;
  final String vocabSourceLabel;
  final String vocabSummary;
  final String? vocabSyncReason;
  final int waitingCount;
  final bool pushing;
  final String? notice;

  bool get isMissing => statusKind == PhoneAnkiStatusKind.notInstalled;
  bool get hasError => lastError != null && lastError!.trim().isNotEmpty;
  int get failedCount => hasError ? 1 : 0;

  String get pushButtonLabel =>
      pushing ? '正在推送…' : '立即推送 $pendingCount 个';
}

/// Phone foreign-language / AnkiDroid settings subpage.
class PhoneAnkiSettingsPage extends StatefulWidget {
  const PhoneAnkiSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onRequestPermission,
    this.onPushNow,
    this.onRetryPush,
    this.onInstallAnki,
  });

  final PhoneAnkiSettingsState state;
  final VoidCallback? onBack;
  final VoidCallback? onRequestPermission;
  final VoidCallback? onPushNow;
  final VoidCallback? onRetryPush;
  final VoidCallback? onInstallAnki;

  @override
  State<PhoneAnkiSettingsPage> createState() => _PhoneAnkiSettingsPageState();
}

class _PhoneAnkiSettingsPageState extends State<PhoneAnkiSettingsPage> {
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier<double>(0);

  @override
  void dispose() {
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

  Color _statusDotColor(EvTheme theme) => switch (widget.state.statusKind) {
    PhoneAnkiStatusKind.connected => PhoneColors.success(theme),
    PhoneAnkiStatusKind.notAuthorized ||
    PhoneAnkiStatusKind.needsSetup => PhoneColors.warning(theme),
    PhoneAnkiStatusKind.notInstalled => PhoneColors.destructive(theme),
    PhoneAnkiStatusKind.checking => PhoneColors.mutedFg(theme),
  };

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final onBack = widget.onBack;
    final onRequestPermission = widget.onRequestPermission;
    final onPushNow = widget.onPushNow;
    final onRetryPush = widget.onRetryPush;
    final onInstallAnki = widget.onInstallAnki;
    final theme = EvTheme.of(context);
    return PhoneSystemUiRegion(
      child: ColoredBox(
        key: const Key('ev_phone_anki_page'),
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
                  final next = n.metrics.pixels < 0 ? 0.0 : n.metrics.pixels;
                  if ((next - _scrollOffsetNotifier.value).abs() > 0.5) {
                    _scrollOffsetNotifier.value = next;
                  }
                }
                return false;
              },
              child: SingleChildScrollView(
            key: const Key('ev_phone_anki_scroll'),
            padding: const EdgeInsets.only(bottom: 72),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 160,
                  child: Stack(
                    children: [
                      Positioned(
                        left: PhoneMetrics.pagePadding,
                        top: 98,
                        child: Text('外语学习', style: PhoneText.title(theme)),
                      ),
                    ],
                  ),
                ),
                if (state.isMissing)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: PhoneEmptyState(
                      illustration: EvIcons.illAnki,
                      illustrationSize: 88,
                      title: '没装 AnkiDroid',
                      message: state.waitingCount > 0
                          ? '${state.waitingCount} 个词等着推送'
                          : '装好 AnkiDroid 后可自动同步生词卡片',
                      actions: [
                        PhoneButton(
                          key: const Key('ev_phone_anki_install_btn'),
                          label: '安装 AnkiDroid',
                          icon: EvIcons.download,
                          style: PhoneButtonStyle.primary,
                          onTap: onInstallAnki,
                        ),
                      ],
                    ),
                  )
                else ...[
                  // Status card
                  PhoneListCard(
                    key: const Key('ev_phone_anki_status_card'),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Row(
                        children: [
                          EvIcon(
                            EvIcons.illAnki,
                            size: 52,
                            color: theme.ink,
                            active: true,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'AnkiDroid',
                                  style: PhoneText.body(
                                    theme,
                                    size: 18,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: _statusDotColor(theme),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        state.statusLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PhoneText.meta(theme, size: 14),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  // 3-column stats row
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                    child: Row(
                      children: [
                        _AnkiStatColumn(
                          key: const Key('ev_phone_anki_stat_pushed'),
                          count: state.pushedCount,
                          label: '已推送',
                        ),
                        _AnkiStatColumn(
                          key: const Key('ev_phone_anki_stat_pending'),
                          count: state.pendingCount,
                          label: '待推送',
                        ),
                        _AnkiStatColumn(
                          key: const Key('ev_phone_anki_stat_failed'),
                          count: state.failedCount,
                          label: '没推上',
                          destructive: state.hasError,
                        ),
                      ],
                    ),
                  ),
                  // Permission / setup action
                  if (state.statusKind == PhoneAnkiStatusKind.notAuthorized)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                      child: PhoneButton(
                        key: const Key('ev_phone_anki_authorize_btn'),
                        label: '授权访问 AnkiDroid',
                        icon: EvIcons.shield,
                        style: PhoneButtonStyle.primary,
                        expand: true,
                        onTap: onRequestPermission,
                      ),
                    )
                  else if (state.statusKind == PhoneAnkiStatusKind.needsSetup) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Text(
                        '请先打开一次 AnkiDroid 完成初始化，再回来重试。',
                        style: PhoneText.meta(
                          theme,
                          size: 14,
                          color: PhoneColors.warning(theme),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: PhoneButton(
                        key: const Key('ev_phone_anki_recheck_btn'),
                        label: '重新检查',
                        icon: EvIcons.refresh,
                        style: PhoneButtonStyle.secondary,
                        expand: true,
                        onTap: state.pushing ? null : onPushNow,
                      ),
                    ),
                  ],
                  // Last error + retry button
                  if (state.hasError) ...[
                    const PhoneListHeader(
                      title: '没推上',
                      icon: EvIcons.alert,
                    ),
                    PhoneListCard(
                      key: const Key('ev_phone_anki_fail_list'),
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Text(
                              state.lastError!.trim(),
                              style: PhoneText.body(
                                theme,
                                size: 15,
                                color: PhoneColors.destructive(theme),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: PhoneButton(
                        key: const Key('ev_phone_anki_retry_btn'),
                        label: state.pushing ? '正在重试…' : '重试',
                        icon: EvIcons.refresh,
                        style: PhoneButtonStyle.primary,
                        expand: true,
                        onTap: state.pushing
                            ? null
                            : (onRetryPush ?? onPushNow),
                      ),
                    ),
                  ],
                  // Read-only push info group (fixed deck & card format; auto-pushed on save)
                  const PhoneListHeader(title: '推送', icon: EvIcons.push),
                  PhoneListCard(
                    children: [
                      _AnkiInfoRow(
                        icon: EvIcons.stack,
                        label: '牌组',
                        value: state.deckName,
                      ),
                      _AnkiInfoRow(
                        icon: EvIcons.card,
                        label: '卡片',
                        value: state.cardSummary,
                      ),
                    ],
                  ),
                  // Vocab sync status
                  const PhoneListHeader(title: '生词表', icon: EvIcons.server),
                  PhoneListCard(
                    children: [
                      _AnkiInfoRow(
                        label: state.vocabSourceLabel,
                        subtitle: state.vocabSyncReason,
                        value: state.vocabSummary,
                      ),
                    ],
                  ),
                  // Only show push action when connected with pending entries and no active error block
                  if (!state.hasError &&
                      state.statusKind == PhoneAnkiStatusKind.connected &&
                      state.pendingCount > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: PhoneButton(
                        key: const Key('ev_phone_anki_push_btn'),
                        label: state.pushButtonLabel,
                        icon: EvIcons.push,
                        style: PhoneButtonStyle.secondary,
                        expand: true,
                        onTap: state.pushing ? null : onPushNow,
                      ),
                    ),
                ],
                if (state.notice != null && state.notice!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: Text(
                      state.notice!,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
          PhoneTopBarBackdropShield(
            scrollOffsetListenable: _scrollOffsetNotifier,
            rampStart: 4.0,
            rampDistance: 36.0,
          ),
          Positioned(
            left: PhoneMetrics.topBarPaddingHorizontal,
            top: PhoneMetrics.topBarPaddingTop,
            child: EvIconButton(
              key: const Key('ev_phone_anki_back'),
              icon: EvIcons.left,
              size: PhoneMetrics.iconBtnSize,
              iconSize: 22,
              semanticLabel: '返回',
              onPressed: onBack,
            ),
          ),
          const PhoneBottomFade(height: 60),
        ],
      ),
    ),
    );
  }
}

class _AnkiStatColumn extends StatelessWidget {
  const _AnkiStatColumn({
    super.key,
    required this.count,
    required this.label,
    this.destructive = false,
  });

  final int count;
  final String label;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final numColor = destructive ? PhoneColors.destructive(theme) : theme.ink;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$count',
            style: PhoneText.title(theme, size: 34, color: numColor).copyWith(
              height: 1.1,
              fontFeatures: PhoneMetrics.tabularNums,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: PhoneText.meta(theme, size: 14)),
        ],
      ),
    );
  }
}

class _AnkiInfoRow extends StatelessWidget {
  const _AnkiInfoRow({
    this.icon,
    required this.label,
    this.subtitle,
    this.value,
  });

  final EvIconData? icon;
  final String label;
  final String? subtitle;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[
              EvIcon(
                resolvePhoneIcon(icon!, isPaper: theme.isPaper),
                size: 22,
                color: PhoneColors.mutedFg(theme),
                active: false,
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PhoneText.body(theme, size: 16),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(theme, size: 14),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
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
          ],
        ),
      ),
    );
  }
}
