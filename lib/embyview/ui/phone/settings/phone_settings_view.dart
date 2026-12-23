import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../ui/widgets/overlay_sheet.dart' show InlineBackInterceptor;
import '../../../anki/anki_push_service.dart';
import '../../../contracts/learning.dart';
import '../../../contracts/media.dart';
import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
import '../../../contracts/subtitles.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/settings/settings_logic.dart';
import '../../shell/ev_menu_channel.dart';
import '../downloads/phone_downloads_mapping.dart';
import '../kit/phone_motion.dart';
import 'phone_account_zones_pages.dart';
import 'phone_anki_page.dart';
import 'phone_settings_mapping.dart';
import 'phone_settings_page.dart';
import 'phone_settings_subpages.dart';

enum _PhoneSettingsLeafSubpage {
  defaultSubtitle,
  subtitleSources,
  anki,
  learningMode,
}

/// Stateful wiring for [PhoneSettingsPage] ("我的" list) and its pushed section
/// & leaf subpages, driven by shared [SettingsLogic], [DownloadsLogic], and
/// [AnkiPushService].
class PhoneSettingsView extends StatefulWidget {
  const PhoneSettingsView({
    super.key,
    required this.services,
    this.settingsLogic,
    this.downloadsLogic,
    this.ankiPushState,
    this.onRequestAnkiPermission,
    this.onPushAnkiNow,
    this.initialSection,
    this.initialFocusTarget,
    this.onBack,
    this.onOpenVocab,
    this.onSwitchUser,
    this.onAddAccount,
    this.onSwitchServer,
    this.onZonesChanged,
    this.onSignedOut,
    this.onOpenMobileNet,
    this.onOpenStorageLimit,
  });

  final EmbyViewServices services;
  final SettingsLogic? settingsLogic;
  final DownloadsLogic? downloadsLogic;
  final ValueListenable<AnkiPushState>? ankiPushState;
  final Future<void> Function()? onRequestAnkiPermission;
  final Future<void> Function()? onPushAnkiNow;
  final PhoneSettingsSection? initialSection;
  final PhoneSettingsFocusTarget? initialFocusTarget;
  final VoidCallback? onBack;
  final VoidCallback? onOpenVocab;
  final VoidCallback? onSwitchUser;
  final VoidCallback? onAddAccount;
  final VoidCallback? onSwitchServer;
  final ValueChanged<List<ZoneTile>>? onZonesChanged;
  final VoidCallback? onSignedOut;
  final VoidCallback? onOpenMobileNet;
  final VoidCallback? onOpenStorageLimit;

  @override
  State<PhoneSettingsView> createState() => _PhoneSettingsViewState();
}

class _PhoneSettingsViewState extends State<PhoneSettingsView>
    with WidgetsBindingObserver {
  late SettingsLogic _logic;
  late bool _ownsLogic;
  PhoneSettingsSection? _section;
  PhoneSettingsFocusTarget? _focusTarget;
  _PhoneSettingsLeafSubpage? _leaf;
  bool _zoneEditorOpen = false;
  ZonePreference? _editingZone;
  String? _localNotice;
  final _aiKeyDraft = OriginBoundSecretDraft();
  BackButtonDispatcher? _parentBackDispatcher;
  ChildBackButtonDispatcher? _backDispatcher;
  Object? _menuToken;

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _focusTarget = widget.initialFocusTarget;
    _initLogic();
    WidgetsBinding.instance.addObserver(this);
    if (_section == PhoneSettingsSection.downloads) {
      unawaited(_downloads?.refreshBackgroundDownloadStatus());
    }
    InlineBackInterceptor.push(_handleInlineBack);
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleInlineBack() : false,
      restorePrevious: true,
    );
  }

  bool get _hasInnerRoute => _zoneEditorOpen || _leaf != null || _section != null;

  bool _handleInlineBack() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (_zoneEditorOpen) {
      _closeZoneEditor();
      return true;
    }
    if (_leaf != null) {
      _closeLeaf();
      return true;
    }
    if (_section != null) {
      // If launched directly into a section (e.g. from downloads gear), back exits settings.
      if (widget.initialSection != null && widget.onBack != null) {
        widget.onBack!();
        return true;
      }
      _closeSection();
      return true;
    }
    final onBack = widget.onBack;
    if (onBack == null) return false;
    onBack();
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBackDispatcher();
  }

  void _syncBackDispatcher() {
    final parent = Router.maybeOf(context)?.backButtonDispatcher;
    if (identical(parent, _parentBackDispatcher)) return;
    _detachBackDispatcher();
    _parentBackDispatcher = parent;
    if (parent != null) {
      final child = parent.createChildBackButtonDispatcher();
      child.addCallback(_handleSystemBack);
      _backDispatcher = child;
      if (_hasInnerRoute) {
        child.takePriority();
      }
    }
  }

  void _detachBackDispatcher() {
    final child = _backDispatcher;
    final parent = _parentBackDispatcher;
    _backDispatcher = null;
    _parentBackDispatcher = null;
    if (child != null) {
      child.removeCallback(_handleSystemBack);
      parent?.forget(child);
    }
  }

  Future<bool> _handleSystemBack() {
    if (!mounted || !_hasInnerRoute) {
      return SynchronousFuture<bool>(false);
    }
    if (_zoneEditorOpen) {
      _closeZoneEditor();
    } else if (_leaf != null) {
      _closeLeaf();
    } else {
      _closeSection();
    }
    return SynchronousFuture<bool>(true);
  }

  void _initLogic() {
    if (widget.settingsLogic != null) {
      _logic = widget.settingsLogic!;
      _ownsLogic = false;
    } else {
      _logic = SettingsLogic(services: widget.services);
      _ownsLogic = true;
      unawaited(_logic.load());
    }
  }

  @override
  void didUpdateWidget(PhoneSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settingsLogic != widget.settingsLogic ||
        (oldWidget.settingsLogic == null &&
            oldWidget.services != widget.services)) {
      if (_ownsLogic) _logic.dispose();
      _initLogic();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_downloads?.refreshBackgroundDownloadStatus());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_menuToken != null) {
      EvMenuChannel.instance.unregisterHandler(_menuToken!);
    }
    InlineBackInterceptor.remove(_handleInlineBack);
    _detachBackDispatcher();
    if (_ownsLogic) _logic.dispose();
    super.dispose();
  }

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  void _openSection(PhoneSettingsSection section) {
    _logic.clearNotice();
    if (section == PhoneSettingsSection.downloads) {
      unawaited(_downloads?.refreshBackgroundDownloadStatus());
    }
    setState(() {
      _localNotice = null;
      _section = section;
      _focusTarget = null;
      _leaf = null;
    });
    _backDispatcher?.takePriority();
  }

  void _closeSection() {
    _logic.clearNotice();
    setState(() {
      _localNotice = null;
      _section = null;
      _focusTarget = null;
      _leaf = null;
    });
  }

  void _openLeaf(_PhoneSettingsLeafSubpage leaf) {
    _logic.clearNotice();
    setState(() {
      _localNotice = null;
      _leaf = leaf;
    });
    _backDispatcher?.takePriority();
  }

  void _closeLeaf() {
    _logic.clearNotice();
    setState(() {
      _localNotice = null;
      _leaf = null;
    });
  }

  void _openZoneEditor(ZonePreference? initial) {
    _logic.clearNotice();
    if (_logic.state.facets == null && !_logic.state.loadingFacets) {
      unawaited(_logic.refreshFacets());
    }
    setState(() {
      _zoneEditorOpen = true;
      _editingZone = initial;
    });
    _backDispatcher?.takePriority();
  }

  void _closeZoneEditor() {
    if (!_zoneEditorOpen) return;
    setState(() {
      _zoneEditorOpen = false;
      _editingZone = null;
    });
  }

  void _notifyZonesUpdated() {
    final tiles = _logic.state.zoneTiles;
    widget.onZonesChanged?.call(tiles);
  }

  Future<String?> _saveAddress({
    String? id,
    required String url,
    required String label,
    required String subtitle,
  }) async {
    final ok = await _logic.saveAddress(
      id: id,
      url: url,
      label: label,
      subtitle: subtitle,
    );
    if (ok) return null;
    final err = _logic.state.error ?? '保存地址失败，请重试。';
    _logic.clearNotice();
    return err;
  }

  Future<String?> _saveZone({
    required String name,
    required String iconKey,
    required int colorSlot,
    required ZoneRule rule,
  }) async {
    final ok = await _logic.saveZone(
      initial: _editingZone,
      name: name,
      iconKey: iconKey,
      colorSlot: colorSlot,
      rule: rule,
    );
    if (ok) {
      _notifyZonesUpdated();
      return null;
    }
    final err = _logic.state.error ?? '保存分区失败，请重试。';
    _logic.clearNotice();
    return err;
  }

  Future<String?> _deleteEditingZone() async {
    final target = _editingZone;
    if (target == null) return null;
    final ok = await _logic.removeZone(target);
    if (ok) {
      _notifyZonesUpdated();
      return null;
    }
    final err = _logic.state.error ?? '删除分区失败，请重试。';
    _logic.clearNotice();
    return err;
  }

  Future<void> _moveZone(int index, int delta) async {
    final ok = await _logic.moveZone(index, delta);
    if (ok) _notifyZonesUpdated();
  }

  Future<void> _resetZones() async {
    final ok = await _logic.resetZones();
    if (ok) _notifyZonesUpdated();
  }

  Future<void> _removeServer() async {
    final ok = await _logic.removeServer();
    if (ok && mounted) {
      widget.onSignedOut?.call();
    }
  }

  Future<void> _logout() async {
    final ok = await _logic.signOut();
    if (ok && mounted) {
      widget.onSignedOut?.call();
    }
  }

  Future<void> _requestAnkiPermission() async {
    if (widget.onRequestAnkiPermission != null) {
      await widget.onRequestAnkiPermission!();
      return;
    }
    final active = AnkiPushService.active.value;
    if (active == null) return;
    try {
      await active.requestPermission();
    } catch (_) {}
  }

  Future<void> _pushAnkiNow() async {
    if (widget.onPushAnkiNow != null) {
      await widget.onPushAnkiNow!();
      return;
    }
    final active = AnkiPushService.active.value;
    if (active == null) return;
    await active.push();
  }

  Future<void> _openInstallAnki() async {
    final uri = Uri.parse(
      'https://github.com/ankidroid/Anki-Android/releases/latest',
    );
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        setState(() => _localNotice = '请在应用商店或 GitHub 安装 AnkiDroid 后重试');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _localNotice = '请在应用商店或 GitHub 安装 AnkiDroid 后重试');
      }
    }
  }

  void _toggleSubtitleSource(SubtitleSource src) {
    unawaited(
      _logic.update((p) {
        final next = Set<SubtitleSource>.from(p.subtitleSources);
        next.contains(src) ? next.remove(src) : next.add(src);
        return p.copyWith(subtitleSources: next);
      }),
    );
  }

  void _toggleExamTag(ExamTag tag) {
    unawaited(
      _logic.update((p) {
        final next = Set<ExamTag>.from(p.learningFocusTags);
        next.contains(tag) ? next.remove(tag) : next.add(tag);
        return p.copyWith(learningFocusTags: next);
      }),
    );
  }

  PhoneAiLookupTestDisplay _describeAiTest(
    SettingsState settings, {
    required bool dirty,
  }) {
    final test = settings.translationTest;
    final hasKey = settings.configuredSecrets.contains(SecretKind.openAi);
    final summary = describeTranslationTest(
      test,
      hasKey: hasKey,
      dirty: dirty,
      keyLabel: '密钥',
    );
    final tone = switch (summary.tone) {
      TranslationTestTone.warn => PhoneSettingsStatusTone.warn,
      TranslationTestTone.ok => PhoneSettingsStatusTone.ok,
      TranslationTestTone.error => PhoneSettingsStatusTone.error,
      TranslationTestTone.neutral => PhoneSettingsStatusTone.neutral,
    };
    return PhoneAiLookupTestDisplay(
      statusLabel: summary.statusLabel,
      tone: tone,
      subtitle: summary.subtitle,
      isError: summary.isError,
      testing: test?.phase == TranslationTestPhase.testing,
      hasResult: test?.phase != null,
      sampleSource: test?.phase == TranslationTestPhase.ok
          ? test?.sampleSource
          : null,
      sampleTranslation: test?.phase == TranslationTestPhase.ok
          ? test?.sampleTranslation
          : null,
      availableModels: test?.phase == TranslationTestPhase.modelNotFound
          ? (test?.availableModels ?? const [])
          : const [],
    );
  }

  Widget _buildWithAnki(
    BuildContext context,
    SettingsState settings,
    DownloadsLogic? downloads,
    AnkiPushState anki,
  ) {
    final leaf = _leaf;
    final section = _section;
    final Key paneKey = leaf != null
        ? ValueKey('phone_settings_leaf_${leaf.name}')
        : section != null
            ? ValueKey('phone_settings_section_${section.name}')
            : const ValueKey('phone_settings_root');
    return PhoneSettingsPaneTransition(
      paneKey: paneKey,
      child: _buildPaneContent(context, settings, downloads, anki),
    );
  }

  Widget _buildPaneContent(
    BuildContext context,
    SettingsState settings,
    DownloadsLogic? downloads,
    AnkiPushState anki,
  ) {
    final leaf = _leaf;
    if (leaf != null) {
      return switch (leaf) {
        _PhoneSettingsLeafSubpage.defaultSubtitle =>
          PhoneSubtitleLangSettingsPage(
            autoMode: settings.prefs.subtitleAutoMode,
            languages: settings.prefs.subtitleLanguages,
            error: settings.error,
            onBack: _closeLeaf,
            onAutoModeChanged: (mode) => unawaited(
              _logic.update((p) => p.copyWith(subtitleAutoMode: mode)),
            ),
            onLanguagesChanged: (langs) =>
                unawaited(_logic.setLanguages(langs, subtitles: true)),
          ),
        _PhoneSettingsLeafSubpage.subtitleSources =>
          PhoneSubtitleSourcesSettingsPage(
            enabledSources: settings.prefs.subtitleSources,
            assrtConfigured: settings.configuredSecrets.contains(
              SecretKind.assrt,
            ),
            openSubtitlesConfigured: settings.configuredSecrets.contains(
              SecretKind.openSubtitles,
            ),
            loadingSecrets: settings.loadingSecrets,
            busy: settings.busy,
            notice: settings.notice,
            error: settings.error,
            onBack: _closeLeaf,
            onToggleSource: _toggleSubtitleSource,
            onSaveSecret: (kind, value) => _logic.saveSecret(kind, value),
          ),
        _PhoneSettingsLeafSubpage.anki => PhoneAnkiSettingsPage(
            state: mapPhoneAnkiSettingsState(
              availability: anki.availability,
              pushedCount: anki.pushedCount,
              pendingCount: anki.pendingCount,
              lastError: anki.lastError,
              pushing: anki.pushing,
              syncStatus: settings.syncStatus,
              totalVocabCount: widget.services.learning?.vocab
                      .where((e) => e.deletedAt == null)
                      .length ??
                  0,
              notice: _localNotice,
            ),
            onBack: _closeLeaf,
            onRequestPermission: () => unawaited(_requestAnkiPermission()),
            onPushNow: () => unawaited(_pushAnkiNow()),
            onRetryPush: () => unawaited(_pushAnkiNow()),
            onInstallAnki: () => unawaited(_openInstallAnki()),
          ),
        _PhoneSettingsLeafSubpage.learningMode => PhoneLearningModeSettingsPage(
            autoSaveWord: settings.prefs.learningAutoSaveWord,
            focusTags: settings.prefs.learningFocusTags,
            error: settings.error,
            onBack: _closeLeaf,
            onToggleAutoSave: (v) => unawaited(
              _logic.update((p) => p.copyWith(learningAutoSaveWord: v)),
            ),
            onToggleFocusTag: _toggleExamTag,
          ),
      };
    }

    final autoDelete = downloads != null && downloads.removeWatchedHours >= 0;
    final wifiOnly = downloads?.wifiOnly ?? true;
    final buildInfo = settings.buildInfo;
    final state = mapPhoneSettingsState(
      prefs: settings.prefs,
      account: settings.account,
      mediaStatus: settings.mediaStatus,
      configuredSecrets: settings.configuredSecrets,
      loadingSecrets: settings.loadingSecrets,
      versionLabel: buildInfo.formattedVersion,
      upstreamLabel: '基于 ${buildInfo.upstreamBase}',
      logSizeLabel: settings.formattedLogSize,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      tabBarMode: settings.prefs.phoneTabBarMode,
      exportingLogs: settings.exporting,
      verification: settings.verification,
      verifiedItemTitle: settings.verifiedItemTitle,
      autoDeleteWatched: autoDelete,
      storageLimitMb: downloads?.limitMb,
      wifiOnlyDownload: wifiOnly,
      ankiAvailability: anki.availability,
      ankiPushedCount: anki.pushedCount,
      ankiPendingCount: anki.pendingCount,
      ankiLastError: anki.lastError,
      notice: _localNotice ?? settings.notice,
      error: settings.error,
    );

    final section = _section;
    if (section != null) {
      final sectionBack =
          widget.initialSection != null && widget.onBack != null
              ? widget.onBack
              : _closeSection;
      return switch (section) {
        PhoneSettingsSection.account => PhoneAccountSettingsPage(
            snapshot: settings.account,
            prefs: settings.prefs,
            addresses: settings.addresses,
            visibleZoneCount: settings.displayedZones.length,
            busy: settings.busy,
            notice: state.notice,
            error: state.error,
            onBack: sectionBack,
            onSaveServerAlias: (alias) =>
                unawaited(_logic.saveServerAlias(alias)),
            onSaveAddress: _saveAddress,
            onMoveAddress: (index, delta) async {
              await _logic.moveAddress(index, delta);
            },
            onActivateAddress: (addressId) async {
              await _logic.activateAddress(addressId);
            },
            onRemoveAddress: (addressId) async {
              await _logic.removeAddress(addressId);
            },
            onRetryConnection: () => unawaited(_logic.retryConnection()),
            onUpdateAutoSwitch: (v) => unawaited(
              _logic.update((p) => p.copyWith(autoSwitchServerAddress: v)),
            ),
            onSwitchProfile: (id) => unawaited(_logic.switchProfile(id)),
            onSignOut: _logout,
            onRemoveAccount: (id) async {
              await _logic.removeAccount(id);
            },
            onAddAccount: widget.onAddAccount ?? widget.onSwitchUser,
            onUpdateChooseUserOnStartup: (v) => unawaited(
              _logic.update((p) => p.copyWith(chooseUserOnStartup: v)),
            ),
            onSwitchServer: widget.onSwitchServer ?? widget.onSwitchUser,
            onRemoveServer: _removeServer,
          ),
        PhoneSettingsSection.look => PhoneAppearanceSettingsPage(
            themeMode: state.themeMode,
            glassBlur: settings.prefs.glassBlur,
            tabBarMode: state.tabBarMode,
            seriesSort: state.seriesSort,
            onBack: sectionBack,
            onThemeChanged: (mode) =>
                unawaited(_logic.update((p) => p.copyWith(theme: mode))),
            onGlassBlurChanged: (enabled) =>
                unawaited(_logic.update((p) => p.copyWith(glassBlur: enabled))),
            onTabBarModeChanged: (mode) => unawaited(
              _logic.update((p) => p.copyWith(phoneTabBarMode: mode)),
            ),
            onSeriesSortChanged: (sort) =>
                unawaited(_logic.update((p) => p.copyWith(seriesSort: sort))),
          ),
        PhoneSettingsSection.zones => PhoneZonesSettingsPage(
            zones: settings.displayedZones,
            tilesById: settings.tilesById,
            facets: settings.facets,
            busy: settings.busy,
            notice: state.notice,
            error: state.error,
            onBack: sectionBack,
            onMoveZone: _moveZone,
            onEditZone: (z) => _openZoneEditor(z),
            onAddZone: () => _openZoneEditor(null),
            onResetZones: _resetZones,
            editorOverlay: _zoneEditorOpen
                ? PhoneZoneEditorOverlay(
                    initialZone: _editingZone,
                    zoneTotal: _editingZone == null
                        ? null
                        : settings.tilesById[_editingZone!.id]?.total,
                    zoneUnit: _editingZone == null
                        ? '部'
                        : (settings.tilesById[_editingZone!.id]?.unit ?? '部'),
                    facets: settings.facets,
                    loadingFacets: settings.loadingFacets,
                    facetsError: settings.facetsError,
                    onRetryFacets: () => unawaited(_logic.refreshFacets()),
                    onSave: _saveZone,
                    onDelete: (_editingZone?.custom ?? false)
                        ? _deleteEditingZone
                        : null,
                    onClose: _closeZoneEditor,
                  )
                : null,
          ),
        PhoneSettingsSection.playback => PhonePlaybackSettingsPage(
            mobileNetSummary: state.mobileNetSummary,
            skipIntro: state.skipIntro,
            onBack: sectionBack,
            onOpenMobileNet: widget.onOpenMobileNet,
            onToggleSkipIntro: (enabled) =>
                unawaited(_logic.setAutoSkipIntro(enabled)),
          ),
        PhoneSettingsSection.downloads => PhoneDownloadsSettingsPage(
            autoDeleteWatched: state.autoDeleteWatched,
            storageLimit: state.storageLimit,
            storageLimitMb: downloads?.limitMb ?? 40 * 1024,
            wifiOnlyDownload: state.wifiOnlyDownload,
            mobilePlayPolicy: settings.prefs.mobileNetworkPlaybackPolicy,
            showBackgroundDownload:
                downloads?.supportsBackgroundDownloadSettings ?? false,
            batteryOptimizationExempt:
                downloads?.batteryOptimizationExempt ?? true,
            notificationsEnabled: downloads?.notificationsEnabled ?? true,
            focusTarget: _focusTarget,
            onBack: sectionBack,
            onToggleAutoDelete: downloads == null
                ? null
                : (enabled) => unawaited(
                      downloads.setRemoveWatchedHours(enabled ? 0 : -1),
                    ),
            onOpenStorageLimit: widget.onOpenStorageLimit,
            onSelectStorageLimitMb: downloads == null
                ? null
                : (mb) => unawaited(downloads.setLimitMb(mb)),
            onToggleWifiOnlyDownload: downloads == null
                ? null
                : (enabled) => unawaited(downloads.setWifiOnly(enabled)),
            onSelectMobilePlayPolicy: (policy) => unawaited(
              _logic.update(
                (p) => p.copyWith(mobileNetworkPlaybackPolicy: policy),
              ),
            ),
            onOpenBatterySettings: downloads == null
                ? null
                : () => unawaited(downloads.openBatteryOptimizationSettings()),
            onOpenNotificationSettings: downloads == null
                ? null
                : () => unawaited(downloads.openNotificationSettings()),
          ),
        PhoneSettingsSection.subtitles => PhoneSubtitlesHubSettingsPage(
            defaultSubtitle: state.defaultSubtitle,
            subtitleSourcesSummary: state.subtitleSourcesSummary,
            onBack: sectionBack,
            onOpenDefaultSubtitle: () =>
                _openLeaf(_PhoneSettingsLeafSubpage.defaultSubtitle),
            onOpenSubtitleSources: () =>
                _openLeaf(_PhoneSettingsLeafSubpage.subtitleSources),
          ),
        PhoneSettingsSection.learning => PhoneLearningHubSettingsPage(
            state: state,
            onBack: sectionBack,
            onOpenAnki: () => _openLeaf(_PhoneSettingsLeafSubpage.anki),
            onOpenLearningMode: () =>
                _openLeaf(_PhoneSettingsLeafSubpage.learningMode),
            aiBaseUrl: settings.prefs.translationBaseUrl,
            aiModel: settings.prefs.translationModel,
            aiKeyConfigured: settings.configuredSecrets.contains(
              SecretKind.openAi,
            ),
            loadingSecrets: settings.loadingSecrets,
            savingAiEndpoint: settings.savingTranslation,
            busy: settings.busy,
            describeAiTest: ({required bool dirty}) =>
                _describeAiTest(settings, dirty: dirty),
            onSaveAiEndpoint: _logic.saveTranslation,
            onSaveAiKey: (value) => _logic.saveSecret(
              SecretKind.openAi,
              value,
              editingOrigin: value == null
                  ? settings.translationOrigin
                  : _aiKeyDraft.origin,
            ),
            onBindAiKeyDraft: _aiKeyDraft.bind,
            onClearAiKeyDraft: _aiKeyDraft.clear,
            onSyncAiKeyDraft: ({
              required String? previousOrigin,
              required String? currentOrigin,
              required bool blocked,
            }) => _aiKeyDraft.syncOrigin(
              previousOrigin: previousOrigin,
              currentOrigin: currentOrigin,
              blocked: blocked,
            ),
            onTestAiConnection: (address, model) async {
              await _logic.testTranslation(address, model);
            },
            onClearAiTest: _logic.clearTranslationTest,
          ),
        PhoneSettingsSection.about => PhoneAboutSettingsPage(
            versionLabel: state.versionLabel,
            upstreamLabel: state.upstreamLabel,
            logSizeLabel: state.logSizeLabel,
            exportingLogs: state.exportingLogs,
            notice: state.notice,
            error: state.error,
            onBack: sectionBack,
            onExportLogs: () => unawaited(_logic.exportDiagnostics()),
          ),
      };
    }

    return PhoneSettingsPage(
      state: state,
      onBack: widget.onBack,
      onOpenVocab: widget.onOpenVocab,
      onSwitchUser: widget.onSwitchUser,
      onOpenSection: _openSection,
      onLogout: () => unawaited(_logout()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloads = _downloads;
    final listenables = <Listenable>[
      _logic,
      ?downloads,
    ];
    return PopScope(
      canPop: !_hasInnerRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _hasInnerRoute) {
          if (_zoneEditorOpen) {
            _closeZoneEditor();
          } else if (_leaf != null) {
            _closeLeaf();
          } else {
            _closeSection();
          }
        }
      },
      child: ListenableBuilder(
        listenable: Listenable.merge(listenables),
        builder: (context, _) {
          final settings = _logic.state;
          final injectedAnki = widget.ankiPushState;
          if (injectedAnki != null) {
            return ValueListenableBuilder<AnkiPushState>(
              valueListenable: injectedAnki,
              builder: (context, anki, _) =>
                  _buildWithAnki(context, settings, downloads, anki),
            );
          }
          return ValueListenableBuilder<AnkiPushService?>(
            valueListenable: AnkiPushService.active,
            builder: (context, service, _) {
              if (service == null) {
                return _buildWithAnki(
                  context,
                  settings,
                  downloads,
                  const AnkiPushState(),
                );
              }
              return ValueListenableBuilder<AnkiPushState>(
                valueListenable: service.state,
                builder: (context, anki, _) =>
                    _buildWithAnki(context, settings, downloads, anki),
              );
            },
          );
        },
      ),
    );
  }
}

/// Stateful wiring for [PhoneStorageLimitSettingsPage], persisting changes via
/// [DownloadsLogic.setLimitMb].
class PhoneStorageLimitSettingsView extends StatelessWidget {
  const PhoneStorageLimitSettingsView({
    super.key,
    this.downloadsLogic,
    this.onBack,
  });

  final DownloadsLogic? downloadsLogic;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final downloads = downloadsLogic ?? DownloadsLogic.current;
    if (downloads == null) {
      return PhoneStorageLimitSettingsPage(
        selectedLimitMb: 40960,
        usedSummary: '当前已用 0 MB',
        onBack: onBack,
      );
    }
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) => PhoneStorageLimitSettingsPage(
        selectedLimitMb: downloads.limitMb,
        usedSummary:
            '当前已用 ${formatDownloadBytes(downloads.usedBytes)} · 超过上限将拒绝新下载',
        onBack: onBack,
        onSelectLimitMb: (mb) => unawaited(downloads.setLimitMb(mb)),
      ),
    );
  }
}

/// Stateful wiring for [PhoneMobileNetSettingsPage], persisting changes via
/// [SettingsLogic].
class PhoneMobileNetSettingsView extends StatefulWidget {
  const PhoneMobileNetSettingsView({
    super.key,
    required this.services,
    this.onBack,
  });

  final EmbyViewServices services;
  final VoidCallback? onBack;

  @override
  State<PhoneMobileNetSettingsView> createState() =>
      _PhoneMobileNetSettingsViewState();
}

class _PhoneMobileNetSettingsViewState
    extends State<PhoneMobileNetSettingsView> {
  late SettingsLogic _logic;

  @override
  void initState() {
    super.initState();
    _logic = SettingsLogic(services: widget.services);
  }

  @override
  void didUpdateWidget(PhoneMobileNetSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services != widget.services) {
      _logic.dispose();
      _logic = SettingsLogic(services: widget.services);
    }
  }

  @override
  void dispose() {
    _logic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _logic,
      builder: (context, _) => PhoneMobileNetSettingsPage(
        state: PhoneMobileNetSettingsState(
          policy: _logic.state.prefs.mobileNetworkPlaybackPolicy,
        ),
        onBack: widget.onBack,
        onSelectPolicy: (next) {
          if (next == _logic.state.prefs.mobileNetworkPlaybackPolicy) return;
          unawaited(
            _logic.update((cur) => cur.copyWith(mobileNetworkPlaybackPolicy: next)),
          );
        },
      ),
    );
  }
}
