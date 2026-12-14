import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../ui/widgets/overlay_sheet.dart' show InlineBackInterceptor;
import '../../../anki/anki_push_service.dart';
import '../../../contracts/learning.dart';
import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
import '../../../contracts/subtitles.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../../../logic/settings/settings_logic.dart';
import '../../shell/ev_menu_channel.dart';
import '../downloads/phone_downloads_mapping.dart';
import 'phone_anki_page.dart';
import 'phone_settings_mapping.dart';
import 'phone_settings_page.dart';
import 'phone_settings_subpages.dart';

PhoneMobileNetPolicy _toUiPolicy(MobileNetworkPlaybackPolicy policy) =>
    switch (policy) {
      MobileNetworkPlaybackPolicy.original => PhoneMobileNetPolicy.original,
      MobileNetworkPlaybackPolicy.wifiOnly || MobileNetworkPlaybackPolicy.never =>
        PhoneMobileNetPolicy.wifiOnly,
    };

MobileNetworkPlaybackPolicy _fromUiPolicy(PhoneMobileNetPolicy policy) =>
    switch (policy) {
      PhoneMobileNetPolicy.original => MobileNetworkPlaybackPolicy.original,
      PhoneMobileNetPolicy.wifiOnly => MobileNetworkPlaybackPolicy.wifiOnly,
    };

enum _PhoneSettingsSubpage {
  defaultSubtitle,
  subtitleSources,
  aiTranslation,
  nasConnection,
  anki,
  learningMode,
}

/// Stateful wiring for [PhoneSettingsPage] and its subpages, driven by shared
/// [SettingsLogic], [DownloadsLogic], and [AnkiPushService].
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
    this.onBack,
    this.onSwitchUser,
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
  final VoidCallback? onBack;
  final VoidCallback? onSwitchUser;
  final VoidCallback? onOpenMobileNet;
  final VoidCallback? onOpenStorageLimit;

  @override
  State<PhoneSettingsView> createState() => _PhoneSettingsViewState();
}

class _PhoneSettingsViewState extends State<PhoneSettingsView> {
  late SettingsLogic _logic;
  late bool _ownsLogic;
  _PhoneSettingsSubpage? _subpage;
  String? _localNotice;
  BackButtonDispatcher? _parentBackDispatcher;
  ChildBackButtonDispatcher? _backDispatcher;
  Object? _menuToken;

  @override
  void initState() {
    super.initState();
    _initLogic();
    InlineBackInterceptor.push(_handleInlineBack);
    _menuToken = EvMenuChannel.instance.registerHandler(
      (action, _) => action == EvMenuAction.back ? _handleInlineBack() : false,
      restorePrevious: true,
    );
  }

  bool _handleInlineBack() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (_subpage != null) {
      _closeSubpage();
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
      if (_subpage != null) {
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
    if (!mounted || _subpage == null) {
      return SynchronousFuture<bool>(false);
    }
    _closeSubpage();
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
  void dispose() {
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

  void _openSubpage(_PhoneSettingsSubpage page) {
    _logic.clearNotice();
    setState(() {
      _localNotice = null;
      _subpage = page;
    });
    _backDispatcher?.takePriority();
  }

  void _closeSubpage() {
    _logic.clearNotice();
    setState(() {
      _localNotice = null;
      _subpage = null;
    });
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

  Future<bool> _saveAiKey(String? value) {
    final origin = _logic.state.translationOrigin;
    return _logic.saveSecret(SecretKind.openAi, value, editingOrigin: origin);
  }

  Widget _buildWithAnki(
    BuildContext context,
    SettingsState settings,
    DownloadsLogic? downloads,
    AnkiPushState anki,
  ) {
    final subpage = _subpage;
    if (subpage != null) {
      return switch (subpage) {
        _PhoneSettingsSubpage.defaultSubtitle => PhoneSubtitleLangSettingsPage(
          autoMode: settings.prefs.subtitleAutoMode,
          languages: settings.prefs.subtitleLanguages,
          error: settings.error,
          onBack: _closeSubpage,
          onAutoModeChanged: (mode) => unawaited(
            _logic.update((p) => p.copyWith(subtitleAutoMode: mode)),
          ),
          onLanguagesChanged: (langs) =>
              unawaited(_logic.setLanguages(langs, subtitles: true)),
        ),
        _PhoneSettingsSubpage.subtitleSources =>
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
            onBack: _closeSubpage,
            onToggleSource: _toggleSubtitleSource,
            onSaveSecret: (kind, value) => _logic.saveSecret(kind, value),
          ),
        _PhoneSettingsSubpage.aiTranslation => PhoneAiSettingsPage(
          baseUrl: settings.prefs.translationBaseUrl,
          model: settings.prefs.translationModel,
          apiKeyConfigured: settings.configuredSecrets.contains(
            SecretKind.openAi,
          ),
          loadingSecrets: settings.loadingSecrets,
          saving: settings.savingTranslation || settings.busy,
          notice: settings.notice,
          error: settings.error,
          onBack: _closeSubpage,
          onSaveEndpoint: _logic.saveTranslation,
          onSaveApiKey: _saveAiKey,
        ),
        _PhoneSettingsSubpage.nasConnection => PhoneNasSettingsPage(
          state: mapPhoneNasSettingsState(
            status: settings.mediaStatus,
            verification: settings.verification,
            verifiedItemTitle: settings.verifiedItemTitle,
            busy: settings.busy,
            notice: settings.notice,
            error: settings.error,
          ),
          onBack: _closeSubpage,
          onSave: ({
            required host,
            required share,
            required embyRoot,
            required directory,
            username,
            password,
          }) => _logic.configureSmb(
            host: host,
            share: share,
            embyRoot: embyRoot,
            directory: directory,
            username: username,
            password: password,
          ),
          onVerify: () => _logic.verifyMediaFolder(),
          onClear: _logic.clearSmb,
        ),
        _PhoneSettingsSubpage.anki => PhoneAnkiSettingsPage(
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
          onBack: _closeSubpage,
          onRequestPermission: () => unawaited(_requestAnkiPermission()),
          onPushNow: () => unawaited(_pushAnkiNow()),
          onRetryPush: () => unawaited(_pushAnkiNow()),
          onInstallAnki: () => unawaited(_openInstallAnki()),
        ),
        _PhoneSettingsSubpage.learningMode => PhoneLearningModeSettingsPage(
          autoSaveWord: settings.prefs.learningAutoSaveWord,
          focusTags: settings.prefs.learningFocusTags,
          error: settings.error,
          onBack: _closeSubpage,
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
      hasMissingSecrets: settings.hasMissingSecrets,
      versionLabel: buildInfo.formattedVersion,
      upstreamLabel: '基于 ${buildInfo.upstreamBase}',
      logSizeLabel: settings.formattedLogSize,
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

    return PhoneSettingsPage(
      initialSection: widget.initialSection,
      state: state,
      onBack: widget.onBack,
      onSwitchUser: widget.onSwitchUser,
      onThemeChanged: (mode) =>
          unawaited(_logic.update((p) => p.copyWith(theme: mode))),
      onOpenMobileNet: widget.onOpenMobileNet,
      onToggleSkipIntro: (enabled) => unawaited(_logic.setAutoSkipIntro(enabled)),
      onOpenDefaultSubtitle: () =>
          _openSubpage(_PhoneSettingsSubpage.defaultSubtitle),
      onToggleAutoDelete: downloads == null
          ? null
          : (enabled) => unawaited(
              downloads.setRemoveWatchedHours(enabled ? 0 : -1),
            ),
      onOpenStorageLimit: widget.onOpenStorageLimit,
      onToggleWifiOnlyDownload: downloads == null
          ? null
          : (enabled) => unawaited(downloads.setWifiOnly(enabled)),
      onOpenAnki: () => _openSubpage(_PhoneSettingsSubpage.anki),
      onOpenLearningMode: () =>
          _openSubpage(_PhoneSettingsSubpage.learningMode),
      onOpenSubtitleSources: () =>
          _openSubpage(_PhoneSettingsSubpage.subtitleSources),
      onOpenAi: () => _openSubpage(_PhoneSettingsSubpage.aiTranslation),
      onOpenNas: () => _openSubpage(_PhoneSettingsSubpage.nasConnection),
      onExportLogs: () => unawaited(_logic.exportDiagnostics()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloads = _downloads;
    final listenables = <Listenable>[
      _logic,
      if (downloads != null) downloads,
    ];
    return PopScope(
      canPop: _subpage == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _subpage != null) {
          _closeSubpage();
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
          policy: _toUiPolicy(_logic.state.prefs.mobileNetworkPlaybackPolicy),
        ),
        onBack: widget.onBack,
        onSelectPolicy: (p) {
          final next = _fromUiPolicy(p);
          if (next == _logic.state.prefs.mobileNetworkPlaybackPolicy) return;
          unawaited(
            _logic.update((cur) => cur.copyWith(mobileNetworkPlaybackPolicy: next)),
          );
        },
      ),
    );
  }
}
