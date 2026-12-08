import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
import '../../../logic/downloads/downloads_logic.dart';
import '../downloads/phone_downloads_mapping.dart';
import '../network/phone_mobile_network.dart';
import 'phone_settings_page.dart';

PhoneMobileNetPolicy _toUiPolicy(MobileNetworkPlaybackPolicy policy) =>
    switch (policy) {
      MobileNetworkPlaybackPolicy.original => PhoneMobileNetPolicy.original,
      MobileNetworkPlaybackPolicy.wifiOnly => PhoneMobileNetPolicy.wifiOnly,
    };

MobileNetworkPlaybackPolicy _fromUiPolicy(PhoneMobileNetPolicy policy) =>
    switch (policy) {
      PhoneMobileNetPolicy.original => MobileNetworkPlaybackPolicy.original,
      PhoneMobileNetPolicy.wifiOnly => MobileNetworkPlaybackPolicy.wifiOnly,
    };

/// Stateful wiring for [PhoneSettingsPage].
/// Wires mobile-network playback (stage 4) and the downloads section (stage 5).
class PhoneSettingsView extends StatefulWidget {
  const PhoneSettingsView({
    super.key,
    required this.services,
    this.downloadsLogic,
    this.initialSection,
    this.onBack,
    this.onSwitchUser,
    this.onOpenMobileNet,
    this.onOpenStorageLimit,
  });

  final EmbyViewServices services;
  final DownloadsLogic? downloadsLogic;
  final PhoneSettingsSection? initialSection;
  final VoidCallback? onBack;
  final VoidCallback? onSwitchUser;
  final VoidCallback? onOpenMobileNet;
  final VoidCallback? onOpenStorageLimit;

  @override
  State<PhoneSettingsView> createState() => _PhoneSettingsViewState();
}

class _PhoneSettingsViewState extends State<PhoneSettingsView> {
  late LocalPreferences _prefs;
  StreamSubscription<LocalPreferences>? _sub;

  @override
  void initState() {
    super.initState();
    _prefs = widget.services.preferences.current;
    _sub = widget.services.preferences.changes.listen((next) {
      if (mounted) setState(() => _prefs = next);
    });
  }

  @override
  void didUpdateWidget(PhoneSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.preferences != widget.services.preferences) {
      unawaited(_sub?.cancel());
      _prefs = widget.services.preferences.current;
      _sub = widget.services.preferences.changes.listen((next) {
        if (mounted) setState(() => _prefs = next);
      });
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  DownloadsLogic? get _downloads =>
      widget.downloadsLogic ?? DownloadsLogic.current;

  Widget _buildPage(DownloadsLogic? downloads) {
    final autoDelete = downloads != null && downloads.removeWatchedHours >= 0;
    final limitLabel = downloads != null
        ? formatStorageLimitLabel(downloads.limitMb)
        : '40 GB';
    final wifiOnly = downloads?.wifiOnly ?? true;
    return PhoneSettingsPage(
      initialSection: widget.initialSection,
      state: PhoneSettingsState(
        profileId: 'sfw',
        profileName: 'EmbyView',
        serverName: '已连接服务器',
        themeMode: _prefs.theme,
        mobileNetSummary: mobilePolicySettingsSummary(
          _prefs.mobileNetworkPlaybackPolicy,
        ),
        skipIntro: true,
        defaultSubtitle: '中文',
        autoDeleteWatched: autoDelete,
        storageLimit: limitLabel,
        wifiOnlyDownload: wifiOnly,
        ankiWordCount: 0,
        ankiConnected: false,
      ),
      onBack: widget.onBack,
      onSwitchUser: widget.onSwitchUser,
      onOpenMobileNet: widget.onOpenMobileNet,
      onToggleAutoDelete: downloads == null
          ? null
          : (enabled) => unawaited(
              downloads.setRemoveWatchedHours(enabled ? 0 : -1),
            ),
      onOpenStorageLimit: widget.onOpenStorageLimit,
      onToggleWifiOnlyDownload: downloads == null
          ? null
          : (enabled) => unawaited(downloads.setWifiOnly(enabled)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloads = _downloads;
    if (downloads == null) return _buildPage(null);
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) => _buildPage(downloads),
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
        usedSummary: '当前已用 ${formatDownloadBytes(downloads.usedBytes)} · 超过上限将拒绝新下载',
        onBack: onBack,
        onSelectLimitMb: (mb) => unawaited(downloads.setLimitMb(mb)),
      ),
    );
  }
}

/// Stateful wiring for [PhoneMobileNetSettingsPage], persisting changes to
/// [EmbyViewPreferences].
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
  late LocalPreferences _prefs;
  StreamSubscription<LocalPreferences>? _sub;

  @override
  void initState() {
    super.initState();
    _prefs = widget.services.preferences.current;
    _sub = widget.services.preferences.changes.listen((next) {
      if (mounted) setState(() => _prefs = next);
    });
  }

  @override
  void didUpdateWidget(PhoneMobileNetSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.services.preferences != widget.services.preferences) {
      unawaited(_sub?.cancel());
      _prefs = widget.services.preferences.current;
      _sub = widget.services.preferences.changes.listen((next) {
        if (mounted) setState(() => _prefs = next);
      });
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _selectPolicy(PhoneMobileNetPolicy uiPolicy) async {
    final next = _fromUiPolicy(uiPolicy);
    if (next == _prefs.mobileNetworkPlaybackPolicy) return;
    final updated = _prefs.copyWith(mobileNetworkPlaybackPolicy: next);
    setState(() => _prefs = updated);
    try {
      await widget.services.preferences.update(updated);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return PhoneMobileNetSettingsPage(
      state: PhoneMobileNetSettingsState(
        policy: _toUiPolicy(_prefs.mobileNetworkPlaybackPolicy),
      ),
      onBack: widget.onBack,
      onSelectPolicy: (p) => unawaited(_selectPolicy(p)),
    );
  }
}
