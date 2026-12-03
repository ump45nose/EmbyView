import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_panes.dart';

enum EvTvSettingsSection { account, nas, ai, play, appearance, about }

/// Six-category TV settings page aligning with `.spec/mockups/tv.html` (`V.settings`).
class EvTvSettingsPage extends StatefulWidget {
  const EvTvSettingsPage({super.key, this.route = const EvTvSettingsRoute(), this.initialSection, this.onOpenUsers, this.onSignOut});

  final EvTvSettingsRoute route;
  final EvTvSettingsSection? initialSection;
  final VoidCallback? onOpenUsers, onSignOut;

  static EvTvSettingsSection parseSection(String? raw) => switch (raw?.trim().toLowerCase()) {
    'nas' || 'subs' || 'subtitles' => EvTvSettingsSection.nas,
    'ai' || 'translate' || 'keys' => EvTvSettingsSection.ai,
    'play' || 'playback' => EvTvSettingsSection.play,
    'appearance' || 'look' || 'theme' || 'saver' => EvTvSettingsSection.appearance,
    'about' => EvTvSettingsSection.about,
    _ => EvTvSettingsSection.account,
  };

  @override
  State<EvTvSettingsPage> createState() => _EvTvSettingsPageState();
}

class _EvTvSettingsPageState extends State<EvTvSettingsPage> {
  static const _navItems = <(EvTvSettingsSection, EvIconData, String)>[
    (EvTvSettingsSection.account, EvIcons.users, '账号与服务器'),
    (EvTvSettingsSection.nas, EvIcons.stack, 'NAS 字幕'),
    (EvTvSettingsSection.ai, EvIcons.spark, 'AI 翻译'),
    (EvTvSettingsSection.play, EvIcons.play, '播放'),
    (EvTvSettingsSection.appearance, EvIcons.palette, '外观'),
    (EvTvSettingsSection.about, EvIcons.info, '关于'),
  ];

  late EvTvSettingsSection _section = widget.initialSection ?? EvTvSettingsPage.parseSection(widget.route.initialSection);
  final Map<EvTvSettingsSection, FocusNode> _navNodes = {for (final s in EvTvSettingsSection.values) s: FocusNode(debugLabel: 'ev_tv_settings_nav_${s.name}')};
  final FocusScopeNode _paneScope = FocusScopeNode(debugLabel: 'ev_tv_settings_pane');

  EmbyViewServices? _boundServices;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  LocalPreferences _prefs = const LocalPreferences();
  AccountSnapshot _account = const AccountSnapshot(phase: AccountPhase.signedOut);
  Set<SecretKind> _secrets = const {};
  MediaFolderStatus? _mediaStatus;
  String? _notice, _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = EvTvScope.of(context).services;
    if (!identical(_boundServices, services)) _bind(services);
  }

  void _bind(EmbyViewServices services) {
    _boundServices = services;
    unawaited(_prefsSub?.cancel()); unawaited(_accountsSub?.cancel());
    _prefs = services.preferences.current; _account = services.accounts.snapshot; _mediaStatus = _prefs.mediaFolder;
    _prefsSub = services.preferences.changes.listen((next) { if (mounted && identical(_boundServices, services)) setState(() { _prefs = next; _mediaStatus = next.mediaFolder; }); });
    _accountsSub = services.accounts.changes.listen((next) { if (mounted && identical(_boundServices, services)) setState(() => _account = next); });
    unawaited(_refreshSecrets(services));
    unawaited(_refreshMediaFolder(services));
  }

  Future<void> _refreshSecrets(EmbyViewServices services) async {
    try { final s = await services.preferences.configuredSecrets(); if (mounted && identical(_boundServices, services)) setState(() => _secrets = s); } catch (_) {}
  }

  Future<void> _refreshMediaFolder(EmbyViewServices services) async {
    try { final st = await services.preferences.mediaFolderStatus(); if (mounted && identical(_boundServices, services)) setState(() => _mediaStatus = st); } catch (_) {}
  }

  Future<bool> _guard(Future<void> Function() action, {String? successNotice}) async {
    if (mounted) setState(() { _error = null; _notice = null; });
    try {
      await action();
      if (mounted && successNotice != null) setState(() => _notice = successNotice);
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = e is EmbyViewFailure ? e.reason : '操作失败，请重试。');
      return false;
    }
  }

  void _selectSection(EvTvSettingsSection next) { if (_section != next) setState(() { _section = next; _error = null; _notice = null; }); }
  void _focusActiveNav() { final n = _navNodes[_section]; if (n != null && n.canRequestFocus) n.requestFocus(); }
  void _focusPane() { if (_paneScope.canRequestFocus) _paneScope.requestFocus(); }

  @override
  void dispose() {
    unawaited(_prefsSub?.cancel()); unawaited(_accountsSub?.cancel());
    for (final n in _navNodes.values) { n.dispose(); }
    _paneScope.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final services = _boundServices ?? scope.services;
    return ColoredBox(
      key: const Key('ev_tv_settings_page'), color: theme.bg,
      child: Padding(
        padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(66), scale.safeHorizontal, scale.dp(48)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('设置', key: const Key('ev_tv_settings_title'), style: theme.displayStyle(scale.displayFont(44), color: theme.ink)),
          SizedBox(height: scale.dp(34)),
          Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: scale.dp(420), child: _buildNav(theme, scale, scope)),
            SizedBox(width: scale.dp(72)),
            Expanded(child: FocusScope(
              node: _paneScope,
              onKeyEvent: (_, e) {
                if (!EvTvGamepadMapper.isTextInputFocused() && EvTvGamepadMapper.resolveEvent(e) == EvTvAction.left) {
                  final moved = FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.left) ?? false;
                  if (!moved) { _focusActiveNav(); return KeyEventResult.handled; }
                }
                return KeyEventResult.ignored;
              },
              child: SingleChildScrollView(
                key: ValueKey('ev_tv_settings_scroll_${_section.name}'), padding: EdgeInsets.only(bottom: scale.dp(60)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_error != null) _banner(theme, scale, _error!, isError: true),
                  if (_notice != null && _error == null) _banner(theme, scale, _notice!, isError: false),
                  _buildPane(services, scope),
                ]),
              ),
            )),
          ])),
        ]),
      ),
    );
  }

  Widget _buildNav(EvTheme theme, EvTvScale scale, EvTvScope scope) => Column(
    key: const Key('ev_tv_settings_nav'), crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < _navItems.length; i++) ...[
        if (i > 0) SizedBox(height: scale.dp(8)),
        () {
          final (sec, icon, label) = _navItems[i];
          final active = _section == sec;
          return EvTvFocusable(
            key: Key('ev_tv_settings_nav_${sec.name}'), kind: EvTvFocusKind.button, enableScale: false, focusNode: _navNodes[sec], autofocus: active,
            onActivity: scope.reportActivity, onFocusChange: (f) { if (f) _selectSection(sec); }, onSelect: () { _selectSection(sec); _focusPane(); },
            semanticLabel: label,
            onKeyEvent: (_, e) {
              final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
              if (a == EvTvAction.up && i > 0) { _navNodes[_navItems[i - 1].$1]?.requestFocus(); return KeyEventResult.handled; }
              if (a == EvTvAction.down && i + 1 < _navItems.length) { _navNodes[_navItems[i + 1].$1]?.requestFocus(); return KeyEventResult.handled; }
              if (a == EvTvAction.right) { _focusPane(); return KeyEventResult.handled; }
              return KeyEventResult.ignored;
            },
            builder: (_, focused) {
              final fg = focused ? EvTvFocusStyle.invertedFg(theme) : (active ? theme.ink : theme.ink2);
              return AnimatedContainer(
                duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(64), padding: EdgeInsets.symmetric(horizontal: scale.dp(22)),
                decoration: BoxDecoration(color: focused ? EvTvFocusStyle.invertedBg(theme) : (active ? theme.fill2 : const Color(0x00000000)),
                  borderRadius: BorderRadius.circular(scale.dp(16)), boxShadow: focused ? EvTvFocusStyle.ringShadows(theme, scale) : null),
                child: Row(children: [
                  EvIcon(icon, size: scale.dp(26), color: fg), SizedBox(width: scale.dp(16)),
                  Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.bodyFont(24), fontWeight: (active || focused) ? FontWeight.w700 : FontWeight.w500, color: fg))),
                ]),
              );
            },
          );
        }(),
      ],
    ],
  );

  Widget _banner(EvTheme theme, EvTvScale scale, String text, {required bool isError}) {
    final c = isError ? evTvErrorColor(theme) : evTvOkColor(theme);
    return Container(
      key: Key(isError ? 'ev_tv_settings_error' : 'ev_tv_settings_notice'), margin: EdgeInsets.only(bottom: scale.dp(20)),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(14)),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(scale.dp(14)), border: Border.all(color: c.withValues(alpha: 0.45))),
      child: Text(text, style: theme.bodyStyle(scale.auxFont(20), color: isError ? c : theme.ink, fontWeight: FontWeight.w500)),
    );
  }

  Widget _buildPane(EmbyViewServices services, EvTvScope scope) => switch (_section) {
    EvTvSettingsSection.account => EvTvAccountSettingsPane(
      services: services, snapshot: _account, prefs: _prefs, onGuard: _guard,
      onOpenUsers: widget.onOpenUsers ?? () => scope.nav.push(const EvTvUsersRoute()),
      onSignOut: widget.onSignOut ?? () => unawaited(_guard(() async { await services.accounts.signOut(); if (mounted) scope.nav.push(const EvTvLoginRoute(initialStep: 'users')); })),
    ),
    EvTvSettingsSection.nas => EvTvNasSettingsPane(services: services, prefs: _prefs, mediaStatus: _mediaStatus ?? _prefs.mediaFolder, onGuard: _guard, onStatusChanged: (st) { if (mounted) setState(() => _mediaStatus = st); }),
    EvTvSettingsSection.ai => EvTvAiSettingsPane(services: services, prefs: _prefs, configuredSecrets: _secrets, onGuard: _guard, onRefreshSecrets: () => _refreshSecrets(services)),
    EvTvSettingsSection.play => EvTvPlaySettingsPane(services: services, prefs: _prefs, onGuard: _guard),
    EvTvSettingsSection.appearance => EvTvAppearanceSettingsPane(services: services, prefs: _prefs, onGuard: _guard),
    EvTvSettingsSection.about => const EvTvAboutSettingsPane(),
  };
}
