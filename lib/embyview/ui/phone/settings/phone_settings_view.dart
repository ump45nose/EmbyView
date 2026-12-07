import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/preferences.dart';
import '../../../contracts/services.dart';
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
/// Stage 4 wires the mobile-network playback row and subpage to real preferences;
/// other settings rows remain placeholder values until stage 7.
class PhoneSettingsView extends StatefulWidget {
  const PhoneSettingsView({
    super.key,
    required this.services,
    this.onBack,
    this.onOpenMobileNet,
  });

  final EmbyViewServices services;
  final VoidCallback? onBack;
  final VoidCallback? onOpenMobileNet;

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

  @override
  Widget build(BuildContext context) {
    return PhoneSettingsPage(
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
        autoDeleteWatched: true,
        storageLimit: '40 GB',
        wifiOnlyDownload: true,
        ankiWordCount: 0,
        ankiConnected: false,
      ),
      onBack: widget.onBack,
      onOpenMobileNet: widget.onOpenMobileNet,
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
