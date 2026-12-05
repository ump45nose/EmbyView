import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/playback/browse_bgm.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';
import 'package:moonfin/embyview/ui/settings/ev_zone_editor.dart';

/// All 11 settings navigation sections aligned with `.spec/mockups/proto.js`.
enum EvSettingsSection { account, look, zones, play, immerse, subs, ai, video, keys, shortcuts, about }

/// Full EmbyView settings page with sidebar navigation, 10 live-bound panes,
/// and inline custom zone editor overlay.
class EvSettingsPage extends StatefulWidget {
  const EvSettingsPage({
    super.key,
    this.initialSection = EvSettingsSection.account,
    this.openZoneEditorOnMount = false,
    this.editZoneId,
    this.onOpenUsers,
    this.onSignedOutToUserPicker,
    this.onSwitchServer,
    this.onAddAccount,
  });

  final EvSettingsSection initialSection;
  final bool openZoneEditorOnMount;
  final String? editZoneId;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onSignedOutToUserPicker;
  final VoidCallback? onSwitchServer;
  final VoidCallback? onAddAccount;

  @override State<EvSettingsPage> createState() => _EvSettingsPageState();
}

class _EvSettingsPageState extends State<EvSettingsPage> with SingleTickerProviderStateMixin {
  late EvSettingsSection _section = (widget.openZoneEditorOnMount || widget.editZoneId != null)
      ? EvSettingsSection.zones : widget.initialSection;
  EmbyViewServices? _boundServices;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  StreamSubscription<List<SeasonJob>>? _jobsSub;

  final GlobalKey _navListKey = GlobalKey();
  final Map<EvSettingsSection, GlobalKey> _navItemKeys = {
    for (final s in EvSettingsSection.values) s: GlobalKey(),
  };
  late final AnimationController _navIndCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late final CurvedAnimation _navIndCurve = CurvedAnimation(
    parent: _navIndCtrl,
    curve: EvCurves.spring,
  );
  double _navFromTop = 0.0, _navFromH = 0.0, _navToTop = 0.0, _navToH = 0.0;
  bool _navMeasured = false, _navMeasureScheduled = false, _navPendingInstant = false;
  int _navMeasureRetries = 0;

  LocalPreferences _prefs = const LocalPreferences();
  AccountSnapshot _account = const AccountSnapshot(phase: AccountPhase.signedOut);
  List<ZoneTile> _zoneTiles = const [];
  Map<String, ZoneTile> _tilesById = const {};
  ZoneFacets? _zoneFacets;
  Set<SecretKind> _configuredSecrets = const {};
  bool _loadingSecrets = true, _secretsLoaded = false, _loadingAiUsage = false;
  AiUsage? _aiUsage;
  List<SeasonJob> _aiJobs = const [];
  bool _zoneEditorOpen = false, _didHandleMountEditor = false;
  ZonePreference? _editingZone;
  String? _bannerError;
  String? _savedNotice;
  int _loadToken = 0, _secretLoadToken = 0;
  bool _savingTranslationAddress = false;
  LocalPreferences? _pendingTranslationPrefs;

  @override
  void initState() {
    super.initState();
    _scheduleNavMeasure(instant: true);
  }

  double get _curNavTop => ui.lerpDouble(_navFromTop, _navToTop, _navIndCurve.value) ?? _navToTop;
  double get _curNavH => (ui.lerpDouble(_navFromH, _navToH, _navIndCurve.value) ?? _navToH).clamp(0.0, double.infinity);

  void _scheduleNavMeasure({bool instant = false}) {
    if (instant) _navPendingInstant = true;
    if (_navMeasureScheduled) return;
    _navMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navMeasureScheduled = false;
      final useInstant = _navPendingInstant;
      _navPendingInstant = false;
      if (mounted) _measureNavIndicator(instant: useInstant);
    });
  }

  void _measureNavIndicator({bool instant = false}) {
    final listBox = _navListKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox = _navItemKeys[_section]?.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null || itemBox == null || !listBox.hasSize || !itemBox.hasSize || itemBox.size.height <= 0) {
      if (_navMeasureRetries < 6) {
        _navMeasureRetries++;
        _scheduleNavMeasure(instant: instant || !_navMeasured);
      }
      return;
    }
    _navMeasureRetries = 0;
    final nextTop = itemBox.localToGlobal(Offset.zero, ancestor: listBox).dy;
    final nextH = itemBox.size.height;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (!_navMeasured || instant || disableAnimations || !tickersEnabled) {
      setState(() {
        _navFromTop = _navToTop = nextTop;
        _navFromH = _navToH = nextH;
        _navMeasured = true;
      });
      _navIndCtrl.value = 1.0;
      return;
    }
    if ((_navToTop - nextTop).abs() < 0.5 && (_navToH - nextH).abs() < 0.5) return;
    _navFromTop = _curNavTop;
    _navFromH = _curNavH;
    _navToTop = nextTop;
    _navToH = nextH;
    _navIndCtrl.forward(from: 0.0);
  }

  // The sidebar only warns about selected search providers that cannot work
  // without a key. Embedded/local subtitles and free sources need none;
  // translation is on demand and reports missing credentials at its own entry.
  bool get _hasMissingSecrets => _secretsLoaded && (
    (_prefs.subtitleSources.contains(SubtitleSource.assrt) && !_configuredSecrets.contains(SecretKind.assrt)) ||
    (_prefs.subtitleSources.contains(SubtitleSource.openSubtitles) && !_configuredSecrets.contains(SecretKind.openSubtitles))
  );

  List<ZonePreference> get _displayedZones => _prefs.zones.isNotEmpty ? _prefs.zones : [
    for (final t in _zoneTiles)
      ZonePreference(id: t.id, name: t.name, iconKey: t.iconKey, colorSlot: t.colorSlot, rule: ZoneRule.library(t.id), custom: false),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    if (!identical(_boundServices, scope.services)) _bindServices(scope);
  }

  void _cancelSubs() { unawaited(_prefsSub?.cancel()); unawaited(_accountsSub?.cancel()); unawaited(_jobsSub?.cancel()); }

  void _bindServices(EvScope scope) {
    final services = scope.services;
    _boundServices = services;
    _cancelSubs();
    _prefs = services.preferences.current;
    _account = services.accounts.snapshot;
    _configuredSecrets = const {};
    _secretsLoaded = false;
    _loadingSecrets = true;
    _savingTranslationAddress = false;
    _pendingTranslationPrefs = null;
    _zoneTiles = const []; _tilesById = const {}; _zoneFacets = null; _aiUsage = null; _aiJobs = const []; _loadingAiUsage = false;

    _prefsSub = services.preferences.changes.listen((next) {
      final zc = _zonesSig(_prefs.zones) != _zonesSig(next.zones);
      final bc = _prefs.monthlyBudgetMicros != next.monthlyBudgetMicros;
      if (!mounted || !identical(_boundServices, services)) return;
      final originChanged = parseTranslationBaseUrl(_prefs.translationBaseUrl)?.origin !=
          parseTranslationBaseUrl(next.translationBaseUrl)?.origin;
      setState(() {
        _prefs = next;
        if (originChanged) {
          _configuredSecrets = {..._configuredSecrets}..remove(SecretKind.openAi);
          _loadingSecrets = true;
          _secretsLoaded = false;
        }
      });
      if (originChanged) unawaited(_refreshSecrets(services));
      if (zc) unawaited(_refreshZones(services));
      if (bc && services.subtitles != null) unawaited(_refreshAiUsage(services));
    });
    _accountsSub = services.accounts.changes.listen((next) { if (mounted && identical(_boundServices, services)) setState(() => _account = next); });

    final subs = services.subtitles;
    if (subs != null) {
      _jobsSub = subs.jobs.listen((j) { if (mounted && identical(_boundServices, services)) setState(() => _aiJobs = List.unmodifiable(j)); }, onError: (_) {});
      unawaited(_refreshAiUsage(services, notify: false));
    }
    unawaited(_refreshSecrets(services));
    unawaited(_refreshZones(services));
    unawaited(_refreshFacets(services));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_boundServices, services)) return;
      scope.immersion.onCardHoverEnd();
      scope.stage..setMode(EvStageMode.ambient)..setScrollProgress(1.0)..setVeilLifted(false);
      scope.shell..updateChrome(clearTitlePlate: true, rightActions: const [], hideTabs: false, hideAvatar: false)..setScrollOffset(0.0);
      if (!_didHandleMountEditor && (widget.openZoneEditorOnMount || widget.editZoneId != null)) {
        _didHandleMountEditor = true;
        final target = widget.editZoneId != null ? _displayedZones.where((z) => z.id == widget.editZoneId).firstOrNull : null;
        setState(() { _editingZone = target; _zoneEditorOpen = true; });
      }
    });
  }

  String _zonesSig(List<ZonePreference> zs) => zs.map((z) => '${z.id}:${z.name}:${z.iconKey}:${z.colorSlot}').join('|');

  Future<void> _refreshSecrets(EmbyViewServices services) async {
    final token = ++_secretLoadToken;
    try {
      final kinds = await services.preferences.configuredSecrets();
      if (mounted && token == _secretLoadToken && identical(_boundServices, services)) {
        setState(() { _configuredSecrets = kinds; _loadingSecrets = false; _secretsLoaded = true; });
      }
    } catch (_) {
      if (mounted && token == _secretLoadToken && identical(_boundServices, services)) {
        setState(() { _loadingSecrets = false; _secretsLoaded = true; });
      }
    }
  }

  Future<void> _refreshZones(EmbyViewServices services) async {
    final data = services.data;
    if (data == null) return;
    final token = ++_loadToken;
    try {
      final tiles = await data.zones();
      if (mounted && token == _loadToken && identical(_boundServices, services)) {
        setState(() { _zoneTiles = List.unmodifiable(tiles); _tilesById = {for (final t in tiles) t.id: t}; });
      }
    } catch (_) {}
  }

  Future<void> _refreshFacets(EmbyViewServices services) async {
    final data = services.data;
    if (data == null) return;
    try { final f = await data.customZoneFacets(); if (mounted && identical(_boundServices, services)) setState(() => _zoneFacets = f); } catch (_) {}
  }

  Future<void> _refreshAiUsage(EmbyViewServices services, {bool notify = true}) async {
    final subs = services.subtitles;
    if (subs == null) return;
    if (notify && mounted) { setState(() => _loadingAiUsage = true); } else { _loadingAiUsage = true; }
    try { final u = await subs.usage(); if (mounted && identical(_boundServices, services)) setState(() { _aiUsage = u; _loadingAiUsage = false; }); }
    catch (_) { if (mounted && identical(_boundServices, services)) setState(() => _loadingAiUsage = false); }
  }

  Future<bool> _guard(Future<void> Function() action) async {
    if (mounted && (_bannerError != null || _savedNotice != null)) {
      setState(() {
        _bannerError = null;
        _savedNotice = null;
      });
    }
    try {
      await action();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _savedNotice = null;
          _bannerError = e is EmbyViewFailure ? e.reason : '操作失败，请重试。';
        });
      }
      return false;
    }
  }

  void _moveZone(int index, int delta) {
    final services = _boundServices, zones = _displayedZones, target = index + delta;
    if (services == null || index < 0 || index >= zones.length || target < 0 || target >= zones.length) return;
    final ids = [for (final z in zones) z.id];
    ids.insert(target, ids.removeAt(index));
    unawaited(_guard(() => services.preferences.reorderZones(ids)));
  }

  @override
  void dispose() {
    _cancelSubs();
    _navIndCurve.dispose();
    _navIndCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = EvScope.of(context), t = EvTheme.of(context), s = EvScale.of(context), services = _boundServices ?? scope.services;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final editTile = _editingZone != null ? _tilesById[_editingZone!.id] : null;
    final paneKey = ValueKey<EvSettingsSection>(_section);
    return Stack(fit: StackFit.expand, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(s.gutter, s.rem(6.0), s.gutter, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: s.rem(15.5), child: _sidebar(scope, t, s, disableAnimations)),
          SizedBox(width: s.rem(2.5)),
          Expanded(child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: s.rem(48.0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_bannerError != null) _errorBanner(t, s, _bannerError!),
                if (_savedNotice != null && _bannerError == null)
                  _savedBanner(t, s, _savedNotice!),
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.depth == 0 && n.metrics.axis == Axis.vertical) scope.shell.setScrollOffset(n.metrics.pixels);
                      return false;
                    },
                    child: AnimatedSwitcher(
                      key: const Key('ev_settings_pane_switcher'),
                      duration: disableAnimations ? Duration.zero : EvDurations.fast,
                      reverseDuration: disableAnimations ? Duration.zero : const Duration(milliseconds: 140),
                      switchInCurve: EvCurves.out,
                      switchOutCurve: EvCurves.soft,
                      layoutBuilder: (cur, prevs) => Stack(
                        alignment: Alignment.topLeft,
                        fit: StackFit.expand,
                        children: [
                          for (final p in prevs) IgnorePointer(child: p),
                          ?cur,
                        ],
                      ),
                      transitionBuilder: (child, anim) {
                        if (disableAnimations) return child;
                        final entering = child.key == paneKey;
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: entering
                                ? Tween<Offset>(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim)
                                : const AlwaysStoppedAnimation<Offset>(Offset.zero),
                            child: child,
                          ),
                        );
                      },
                      child: SingleChildScrollView(
                        key: paneKey,
                        padding: EdgeInsets.only(bottom: s.rem(4.0)),
                        child: _buildPane(services),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ))),
        ]),
      ),
      if (_zoneEditorOpen)
        Positioned.fill(child: EvZoneEditorOverlay(
          initialZone: _editingZone, facets: _zoneFacets, loadFacets: services.data?.customZoneFacets,
          zoneTotal: editTile?.total, zoneUnit: editTile?.unit ?? '部',
          onSave: (z) async { await services.preferences.saveZone(z); await _refreshZones(services); },
          onDelete: (id) async { await services.preferences.removeCustomZone(id); await _refreshZones(services); },
          onClose: () => setState(() { _zoneEditorOpen = false; _editingZone = null; }),
        )),
    ]);
  }

  Widget _sidebar(EvScope scope, EvTheme t, EvScale s, bool disableAnimations) {
    final cur = _account.current;
    const navItems = [
      (EvSettingsSection.account, '用户与服务器', EvIcons.users), (EvSettingsSection.look, '外观', EvIcons.palette),
      (EvSettingsSection.zones, '分区', EvIcons.zones), (EvSettingsSection.play, '播放', EvIcons.play),
      (EvSettingsSection.immerse, '沉浸', EvIcons.film), (EvSettingsSection.subs, '字幕', EvIcons.cc),
      (EvSettingsSection.ai, 'AI 字幕', EvIcons.spark), (EvSettingsSection.video, '画面增强', EvIcons.a4k),
      (EvSettingsSection.keys, '密钥', EvIcons.key),
      (EvSettingsSection.shortcuts, '快捷键', EvIcons.keyboard),
      (EvSettingsSection.about, '关于', EvIcons.info),
    ];
    final hasMeasuredIndicator = _navMeasured && _curNavH > 0;
    final accentDotColor = t.isPaper ? t.brand : t.ink;
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: s.rem(3.0)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.only(bottom: s.rem(1.0)), child: EvGlass(
          key: const Key('ev_settings_user_card'), borderRadius: BorderRadius.circular(s.rem(1.0)), padding: EdgeInsets.all(s.rem(0.75)),
          child: Row(children: [
            EvAvatarButton(profile: cur, size: s.rem(3.0)),
            SizedBox(width: s.rem(0.875)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(cur?.displayName ?? '未登录', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: t.bodyStyle(s.font(1.0625), fontWeight: FontWeight.w600, color: t.ink)),
              SizedBox(height: s.rem(0.125)),
              Text(cur != null ? 'Emby 用户' : '尚未连接账号', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStyle(s.font(0.875), color: t.ink3)),
            ])),
          ]),
        )),
        NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _scheduleNavMeasure(instant: true);
            return false;
          },
          child: SizeChangedLayoutNotifier(
            child: Stack(
              key: _navListKey,
              clipBehavior: Clip.none,
              children: [
                if (hasMeasuredIndicator)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _navIndCurve,
                        builder: (_, _) => Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: _curNavTop,
                              height: _curNavH,
                              child: DecoratedBox(
                                key: const Key('ev_settings_nav_indicator'),
                                decoration: BoxDecoration(
                                  color: t.fill2,
                                  borderRadius: BorderRadius.circular(s.rem(0.75)),
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(left: s.rem(0.25)),
                                    child: Container(
                                      key: const Key('ev_settings_nav_indicator_dot'),
                                      width: 3.0,
                                      height: _curNavH * 0.42,
                                      decoration: BoxDecoration(
                                        color: accentDotColor,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (sec, label, icon) in navItems) ...[
                      KeyedSubtree(
                        key: _navItemKeys[sec],
                        child: EvInteractive(
                          key: Key('ev_settings_nav_${sec.name}'),
                          selected: _section == sec,
                          label: label,
                          pressScale: 0.985,
                          onTap: () {
                            if (_section == sec) return;
                            scope.shell.setScrollOffset(0.0);
                            setState(() { _section = sec; _bannerError = null; _savedNotice = null; });
                            _measureNavIndicator();
                            if (sec == EvSettingsSection.ai && _boundServices?.subtitles != null) unawaited(_refreshAiUsage(_boundServices!));
                            if ((sec == EvSettingsSection.keys || sec == EvSettingsSection.ai) && _boundServices != null) unawaited(_refreshSecrets(_boundServices!));
                          },
                          builder: (_, hovered, focused) {
                            final sel = _section == sec, fg = (sel || hovered || focused) ? t.ink : t.ink2;
                            final bgColor = sel
                                ? (hasMeasuredIndicator ? evTransparent : t.fill2)
                                : (hovered ? t.fill : evTransparent);
                            return AnimatedContainer(
                              duration: disableAnimations ? Duration.zero : EvDurations.fast,
                              curve: EvCurves.soft,
                              height: s.rem(2.875),
                              padding: EdgeInsets.symmetric(horizontal: s.rem(0.875)),
                              decoration: BoxDecoration(
                                color: bgColor,
                                borderRadius: BorderRadius.circular(s.rem(0.75)),
                                border: focused ? Border.all(color: t.focusColor, width: 1.5) : null,
                              ),
                              child: Row(children: [
                                EvIcon(icon, size: s.rem(1.25), color: fg, active: sel || hovered),
                                SizedBox(width: s.rem(0.75)),
                                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: t.bodyStyle(s.font(1.0), fontWeight: sel ? FontWeight.w500 : FontWeight.w400, color: fg))),
                                if (sec == EvSettingsSection.keys && _hasMissingSecrets)
                                  Container(key: const Key('ev_settings_keys_badge'), width: s.rem(0.5), height: s.rem(0.5),
                                    decoration: const BoxDecoration(color: Color(0xFFFF5F57), shape: BoxShape.circle)),
                              ]),
                            );
                          },
                        ),
                      ),
                      SizedBox(height: s.rem(0.125)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _errorBanner(EvTheme t, EvScale s, String msg) => Container(
    key: const Key('ev_settings_error_banner'), margin: EdgeInsets.only(bottom: s.rem(0.875)),
    padding: EdgeInsets.symmetric(horizontal: s.rem(1.0), vertical: s.rem(0.75)),
    decoration: BoxDecoration(color: const Color.fromRGBO(229, 72, 77, 0.14), borderRadius: BorderRadius.circular(s.rem(0.75)),
      border: Border.all(color: const Color.fromRGBO(229, 72, 77, 0.45), width: 1)),
    child: Row(children: [
      Expanded(child: Text(msg, style: t.bodyStyle(s.font(0.875), color: evDangerColor))),
      EvInteractive(
        key: const Key('ev_settings_error_banner_close'),
        label: '关闭错误提示',
        onTap: () => setState(() => _bannerError = null),
        builder: (_, _, _) => EvIcon(EvIcons.x, size: s.rem(0.875), color: evDangerColor),
      ),
    ]),
  );

  Widget _savedBanner(EvTheme t, EvScale s, String msg) {
    final dotColor = t.isPaper ? const Color(0xFF5F7346) : const Color(0xFF4FBF7F);
    return Container(
      key: const Key('ev_settings_toast'),
      margin: EdgeInsets.only(bottom: s.rem(0.875)),
      padding: EdgeInsets.symmetric(horizontal: s.rem(1.0), vertical: s.rem(0.625)),
      decoration: BoxDecoration(
        color: t.isPaper ? const Color(0xFFFFFFFF) : t.glassSolid,
        borderRadius: BorderRadius.circular(s.rem(0.75)),
        border: Border.all(
          color: t.isPaper ? const Color(0xFFD1CFC5) : t.glassBorder,
          width: 1,
        ),
        boxShadow: t.isPaper
            ? const [BoxShadow(offset: Offset(0, 4), blurRadius: 14, color: Color.fromRGBO(20, 20, 19, 0.06))]
            : t.glassShadow,
      ),
      child: Row(children: [
        Container(
          width: s.rem(0.5),
          height: s.rem(0.5),
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        SizedBox(width: s.rem(0.625)),
        Expanded(
          child: Text(
            msg,
            style: t.bodyStyle(s.font(0.875), fontWeight: FontWeight.w500, color: t.ink),
          ),
        ),
        EvInteractive(
          key: const Key('ev_settings_toast_close'),
          label: '关闭提示',
          onTap: () => setState(() => _savedNotice = null),
          builder: (_, _, _) => EvIcon(EvIcons.x, size: s.rem(0.875), color: t.ink3),
        ),
      ]),
    );
  }

  Widget _buildPane(EmbyViewServices services) {
    final shell = EvScope.maybeOf(context)?.shell;
    final openUsers = widget.onOpenUsers ?? shell?.onOpenUsers;
    final onSignedOut = widget.onSignedOutToUserPicker ?? shell?.onSignedOutToUserPicker;
    final onSwitchServer = widget.onSwitchServer ?? shell?.onSwitchServer;
    final onAddAccount = widget.onAddAccount ?? shell?.onAddAccount ?? openUsers;
    final origin = parseTranslationBaseUrl(_prefs.translationBaseUrl)?.origin;
    Future<bool> update(LocalPreferences next) async {
      final addressChanged = next.translationBaseUrl != _prefs.translationBaseUrl;
      final translationChanged = addressChanged || next.translationModel != _prefs.translationModel;
      if (translationChanged && _savingTranslationAddress) {
        _pendingTranslationPrefs = next;
        return false;
      }
      if (addressChanged && mounted) setState(() => _savingTranslationAddress = true);
      var current = next;
      var ok = false;
      while (true) {
        ok = await _guard(() => services.preferences.update(current));
        if (!mounted || !identical(_boundServices, services)) return ok;
        final pending = addressChanged ? _pendingTranslationPrefs : null;
        if (pending == null) break;
        _pendingTranslationPrefs = null;
        current = pending;
      }
      if (mounted && identical(_boundServices, services)) {
        if (addressChanged) _savingTranslationAddress = false;
        if (ok && translationChanged) _savedNotice = '已保存翻译服务配置';
        if (addressChanged || (ok && translationChanged)) setState(() {});
      }
      return ok;
    }
    Future<void> saveSecret(SecretKind kind, String? value) async {
      if (kind == SecretKind.openAi && (_savingTranslationAddress || origin == null ||
          origin != parseTranslationBaseUrl(services.preferences.current.translationBaseUrl)?.origin)) {
        throw const EmbyViewFailure('翻译服务地址已更改，请为当前服务填写密钥。');
      }
      await services.preferences.setSecret(kind, value);
      if (mounted && identical(_boundServices, services)) {
        await _refreshSecrets(services);
        if (mounted && identical(_boundServices, services)) {
          setState(() {
            _bannerError = null;
            _savedNotice = value == null ? '已从本机钥匙串清除密钥' : '已保存密钥到本机钥匙串';
          });
        }
      }
    }
    return switch (_section) {
      EvSettingsSection.account => EvAccountSettingsPane(
        snapshot: _account, prefs: _prefs, visibleZoneCount: _displayedZones.length,
        onSwitchProfile: (id) { if (_account.current?.id != id) unawaited(_guard(() => services.accounts.switchTo(id))); },
        onOpenUsers: openUsers, onUpdatePrefs: update,
        onSignOut: () => _guard(() async {
          await services.accounts.signOut();
          onSignedOut?.call();
        }),
        onRemoveAccount: (id) => _guard(() => services.accounts.removeLocalAccount(id)),
        onAddAccount: onAddAccount,
        onSwitchServer: onSwitchServer,
        onRemoveServer: () => _guard(() async {
          await services.accounts.removeCurrentServer();
          onSwitchServer?.call();
        }),
        onAddAddress: (entry) => services.accounts.addServerAddress(entry),
        onUpdateAddress: (entry) => services.accounts.updateServerAddress(entry),
        onRemoveAddress: (id) => _guard(() => services.accounts.removeServerAddress(id)),
        onReorderAddresses: (ids) => _guard(() => services.accounts.reorderServerAddresses(ids)),
        onActivateAddress: (id) => _guard(() => services.accounts.activateServerAddress(id)),
      ),
      EvSettingsSection.look => EvLookSettingsPane(prefs: _prefs, onUpdatePrefs: update),
      EvSettingsSection.zones => EvZonesSettingsPane(
        zones: _displayedZones, tilesById: _tilesById, facets: _zoneFacets, onMoveZone: _moveZone,
        onEditZone: (z) => setState(() { _editingZone = z; _zoneEditorOpen = true; }),
        onAddZone: () => setState(() { _editingZone = null; _zoneEditorOpen = true; }),
        onResetZones: () => unawaited(_guard(() => services.preferences.resetZones()))),
      EvSettingsSection.play => EvPlaySettingsPane(prefs: _prefs, onUpdatePrefs: update),
      EvSettingsSection.immerse => EvImmerseSettingsPane(
        prefs: _prefs,
        onUpdatePrefs: update,
        onImportBrowseBgm: () => unawaited(_guard(() async {
          final imported = await EvBrowseBgmStore.instance.importLocalAudio();
          if (imported == null || !mounted || !identical(_boundServices, services)) return;
          await services.preferences.update(
            services.preferences.current.copyWith(
              browseBgmPreset: BrowseBgmPreset.custom,
              browseBgmCustomPath: imported.path,
              browseBgmCustomName: imported.name,
            ),
          );
        })),
        onClearBrowseBgm: () => unawaited(_guard(() async {
          final currentPath = services.preferences.current.browseBgmCustomPath;
          await EvBrowseBgmStore.instance.clearCustomAudio(currentPath: currentPath);
          if (!mounted || !identical(_boundServices, services)) return;
          final nextPreset = services.preferences.current.browseBgmPreset == BrowseBgmPreset.custom
              ? BrowseBgmPreset.cinemaNight
              : services.preferences.current.browseBgmPreset;
          await services.preferences.update(
            services.preferences.current.copyWith(
              browseBgmPreset: nextPreset,
              browseBgmCustomPath: null,
              browseBgmCustomName: null,
            ),
          );
        })),
      ),
      EvSettingsSection.subs => EvSubtitlesSettingsPane(
        prefs: _prefs, onUpdatePrefs: update,
        onAuthorizeFolder: (root) => _guard(() async => services.preferences.authorizeMediaFolder(embyRoot: root)),
        onRecheckFolder: () => _guard(() async { await services.preferences.mediaFolderStatus(); })),
      EvSettingsSection.ai => EvAiSettingsPane(
        prefs: _prefs, subtitlesAvailable: services.subtitles != null, usage: _aiUsage,
        loadingUsage: _loadingAiUsage, jobs: _aiJobs, onUpdatePrefs: update,
        savingAddress: _savingTranslationAddress,
        configuredSecrets: _configuredSecrets, loadingSecrets: _loadingSecrets, onSaveSecret: saveSecret,
        onCancelJob: (id) => _guard(() async { await services.subtitles?.cancelJob(id); })),
      EvSettingsSection.video => EvVideoSettingsPane(prefs: _prefs, onUpdatePrefs: update),
      EvSettingsSection.keys => EvKeysSettingsPane(
        origin: origin, savingAddress: _savingTranslationAddress, configuredSecrets: _configuredSecrets, loadingSecrets: _loadingSecrets,
        onSaveSecret: saveSecret),
      EvSettingsSection.shortcuts => EvShortcutsSettingsPane(
        prefs: _prefs,
        onUpdatePrefs: update,
      ),
      EvSettingsSection.about => const EvAboutSettingsPane(),
    };
  }
}
