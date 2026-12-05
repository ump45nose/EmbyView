import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart' hide ConnectionState;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_account_pane.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_look_zones_panes.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_media_panes.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_sub_ai_panes.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_zone_editor.dart';

/// Nine TV settings sections aligned with `tv4` (`proto.js:1313`).
enum EvTvSettingsSection { account, look, zones, play, immersion, subs, ai, keys, about }

/// Nine-category TV settings page aligned with `b11-settings-account.png` and `b12-settings-look-paper.png`.
class EvTvSettingsPage extends StatefulWidget {
  const EvTvSettingsPage({
    super.key,
    this.route = const EvTvSettingsRoute(),
    this.initialSection,
    this.onOpenUsers,
    this.onSignOut,
    this.onOpenGamepadGuide,
  });

  final EvTvSettingsRoute route;
  final EvTvSettingsSection? initialSection;
  final VoidCallback? onOpenUsers, onSignOut, onOpenGamepadGuide;

  static EvTvSettingsSection parseSection(String? raw) => switch (raw?.trim().toLowerCase()) {
    'look' || 'appearance' || 'theme' || 'saver' => EvTvSettingsSection.look, 'zones' || 'zone' => EvTvSettingsSection.zones,
    'play' || 'playback' => EvTvSettingsSection.play, 'immersion' || 'immerse' || 'ambient' => EvTvSettingsSection.immersion,
    'subs' || 'subtitles' || 'nas' => EvTvSettingsSection.subs, 'ai' || 'translate' => EvTvSettingsSection.ai,
    'keys' || 'secrets' => EvTvSettingsSection.keys, 'about' => EvTvSettingsSection.about, _ => EvTvSettingsSection.account,
  };

  @override
  State<EvTvSettingsPage> createState() => _EvTvSettingsPageState();
}

class _EvTvSettingsPageState extends State<EvTvSettingsPage> {
  static const _navItems = <(EvTvSettingsSection, EvIconData, String)>[
    (EvTvSettingsSection.account, EvIcons.users, '用户与服务器'), (EvTvSettingsSection.look, EvIcons.palette, '外观'),
    (EvTvSettingsSection.zones, EvIcons.zones, '分区'), (EvTvSettingsSection.play, EvIcons.play, '播放'),
    (EvTvSettingsSection.immersion, EvIcons.film, '沉浸'), (EvTvSettingsSection.subs, EvIcons.cc, '字幕'),
    (EvTvSettingsSection.ai, EvIcons.spark, 'AI 字幕'), (EvTvSettingsSection.keys, EvIcons.key, '密钥'),
    (EvTvSettingsSection.about, EvIcons.info, '关于'),
  ];

  late EvTvSettingsSection _section = widget.initialSection ?? EvTvSettingsPage.parseSection(widget.route.initialSection);
  final Map<EvTvSettingsSection, FocusNode> _navNodes = {
    for (final s in EvTvSettingsSection.values) s: FocusNode(debugLabel: 'ev_tv_settings_nav_${s.name}'),
  };
  final FocusScopeNode _paneScope = FocusScopeNode(debugLabel: 'ev_tv_settings_pane');
  final FocusNode _zoneAddNode = FocusNode(debugLabel: 'ev_tv_settings_zone_add');
  final ScrollController _paneScroll = ScrollController();

  EmbyViewServices? _boundServices;
  StreamSubscription<LocalPreferences>? _prefsSub;
  StreamSubscription<AccountSnapshot>? _accountsSub;
  StreamSubscription<List<SeasonJob>>? _jobsSub;

  LocalPreferences _prefs = const LocalPreferences();
  AccountSnapshot _account = const AccountSnapshot(phase: AccountPhase.signedOut);
  List<ZoneTile> _zoneTiles = const [];
  Map<String, ZoneTile> _tilesById = const {};
  ZoneFacets? _zoneFacets;
  Set<SecretKind> _secrets = const {};
  bool _loadingSecrets = true, _secretsLoaded = false, _loadingUsage = false;
  MediaFolderStatus? _mediaStatus;
  AiUsage? _aiUsage;
  List<SeasonJob> _aiJobs = const [];
  bool _zoneEditorOpen = false;
  ZonePreference? _editingZone;
  Object? _zoneModalToken;
  String? _notice, _error;

  bool get _hasMissingSecrets =>
      _secretsLoaded &&
      ((_prefs.subtitleSources.contains(SubtitleSource.assrt) && !_secrets.contains(SecretKind.assrt)) ||
          (_prefs.subtitleSources.contains(SubtitleSource.openSubtitles) && !_secrets.contains(SecretKind.openSubtitles)));

  List<ZonePreference> get _displayedZones => _prefs.zones.isNotEmpty
      ? _prefs.zones
      : [
          for (final t in _zoneTiles)
            ZonePreference(id: t.id, name: t.name, iconKey: t.iconKey, colorSlot: t.colorSlot, rule: ZoneRule.library(t.id), custom: false),
        ];

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_paneScope.hasFocus || !_paneScroll.hasClients) return;
      final f = FocusManager.instance.primaryFocus;
      final ctx = (f != null && f != _paneScope) ? f.context : null;
      if (ctx == null || !ctx.mounted) return;
      final box = ctx.findRenderObject() as RenderBox?, vp = _paneScroll.position.context.storageContext.findRenderObject() as RenderBox?;
      if (box == null || vp == null || !box.hasSize || !vp.hasSize) return;
      final top = box.localToGlobal(Offset.zero, ancestor: vp).dy, bottom = top + box.size.height;
      final policy = bottom > vp.size.height ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd : (top < 0 ? ScrollPositionAlignmentPolicy.keepVisibleAtStart : null);
      if (policy != null) unawaited(Scrollable.ensureVisible(ctx, duration: EvDurations.fast, curve: EvCurves.out, alignmentPolicy: policy));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = EvTvScope.of(context).services;
    if (!identical(_boundServices, services)) _bind(services);
  }

  void _bind(EmbyViewServices services) {
    _boundServices = services;
    unawaited(_prefsSub?.cancel());
    unawaited(_accountsSub?.cancel());
    unawaited(_jobsSub?.cancel());
    _prefs = services.preferences.current;
    _account = services.accounts.snapshot;
    _mediaStatus = _prefs.mediaFolder;
    _secrets = const {};
    _loadingSecrets = true;
    _secretsLoaded = false;
    _aiUsage = null;
    _aiJobs = const [];

    _prefsSub = services.preferences.changes.listen((next) {
      if (!mounted || !identical(_boundServices, services)) return;
      final budgetChanged = _prefs.monthlyBudgetMicros != next.monthlyBudgetMicros;
      final zonesChanged = _prefs.zones.length != next.zones.length;
      setState(() {
        _prefs = next;
        _mediaStatus = next.mediaFolder;
      });
      if (budgetChanged) unawaited(_refreshUsage(services));
      if (zonesChanged) unawaited(_refreshZones(services));
    });
    _accountsSub = services.accounts.changes.listen((next) {
      if (mounted && identical(_boundServices, services)) setState(() => _account = next);
    });
    if (services.subtitles != null) {
      _jobsSub = services.subtitles!.jobs.listen((jobs) { if (mounted && identical(_boundServices, services)) setState(() => _aiJobs = jobs); });
    }
    unawaited(_refreshSecrets(services));
    unawaited(_refreshMediaFolder(services));
    unawaited(_refreshZones(services));
    unawaited(_refreshUsage(services));
  }

  Future<void> _refreshSecrets(EmbyViewServices services) async {
    try {
      final s = await services.preferences.configuredSecrets();
      if (mounted && identical(_boundServices, services)) {
        setState(() {
          _secrets = s;
          _loadingSecrets = false;
          _secretsLoaded = true;
        });
      }
    } catch (_) {
      if (mounted && identical(_boundServices, services)) {
        setState(() {
          _loadingSecrets = false;
          _secretsLoaded = true;
        });
      }
    }
  }

  Future<void> _refreshMediaFolder(EmbyViewServices services) async {
    try {
      final st = await services.preferences.mediaFolderStatus();
      if (mounted && identical(_boundServices, services)) setState(() => _mediaStatus = st);
    } catch (_) {}
  }

  Future<void> _refreshZones(EmbyViewServices services) async {
    final data = services.data;
    if (data == null) return;
    try {
      final tiles = await data.zones();
      if (mounted && identical(_boundServices, services)) {
        setState(() {
          _zoneTiles = tiles;
          _tilesById = {for (final t in tiles) t.id: t};
        });
      }
    } catch (_) {}
    try {
      final facets = await data.customZoneFacets();
      if (mounted && identical(_boundServices, services)) setState(() => _zoneFacets = facets);
    } catch (_) {}
  }

  Future<void> _refreshUsage(EmbyViewServices services) async {
    final subs = services.subtitles;
    if (subs == null) return;
    if (mounted) setState(() => _loadingUsage = true);
    try {
      final u = await subs.usage();
      if (mounted && identical(_boundServices, services)) {
        setState(() {
          _aiUsage = u;
          _loadingUsage = false;
        });
      }
    } catch (_) { if (mounted && identical(_boundServices, services)) setState(() => _loadingUsage = false); }
  }

  Future<bool> _guard(Future<void> Function() action, {String? successNotice}) async {
    if (mounted) {
      setState(() {
        _error = null;
        _notice = null;
      });
    }
    try {
      await action();
      if (mounted && successNotice != null) setState(() => _notice = successNotice);
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = e is EmbyViewFailure ? e.reason : '操作失败，请重试。');
      return false;
    }
  }

  Future<bool> _saveSecret(SecretKind kind, String? value) async {
    final services = _boundServices;
    if (services == null) return false;
    final clear = value == null || value.isEmpty;
    return _guard(() async {
      await services.preferences.setSecret(kind, clear ? null : value);
      await _refreshSecrets(services);
    }, successNotice: clear ? '已从本机钥匙串清除密钥' : '已保存密钥到本机钥匙串');
  }

  void _selectSection(EvTvSettingsSection next) {
    if (_section != next) {
      setState(() { _section = next; _error = null; _notice = null; });
      if (_paneScroll.hasClients) _paneScroll.jumpTo(0);
    }
  }

  void _focusActiveNav() {
    final n = _navNodes[_section];
    if (n != null && n.canRequestFocus) n.requestFocus();
  }

  void _focusPane() {
    final first = _paneScope.traversalDescendants.where((n) => n.canRequestFocus).firstOrNull;
    if (first != null) {
      first.requestFocus();
    } else if (_paneScope.canRequestFocus) { _paneScope.requestFocus(); }
  }

  bool _movePaneVertical(EvTvScale scale, {required bool down}) {
    final paneCtx = _paneScope.context;
    final paneBox = (paneCtx != null && paneCtx.mounted) ? paneCtx.findRenderObject() : null;
    if (paneBox is! RenderBox || !paneBox.hasSize || paneBox.size.isEmpty) return false;
    Rect? rectOf(FocusNode n) {
      final ctx = n.context;
      if (ctx == null || !ctx.mounted) return null;
      final ro = ctx.findRenderObject();
      return (ro is RenderBox && ro.hasSize && !ro.size.isEmpty) ? MatrixUtils.transformRect(ro.getTransformTo(paneBox), Offset.zero & ro.size) : null;
    }

    final primary = FocusManager.instance.primaryFocus;
    if (primary == null || primary == _paneScope || !primary.ancestors.contains(_paneScope)) return false;
    final cur = rectOf(primary), pane = Offset.zero & paneBox.size;
    if (cur == null) return false;
    final eps = scale.dp(6), rowTol = scale.dp(20);
    final all = <(FocusNode, Rect)>[
      for (final n in _paneScope.traversalDescendants)
        if (n != primary && n.canRequestFocus)
          if (rectOf(n) case final r?) (n, r),
    ];
    var cands = [for (final c in all) if (down ? c.$2.top >= cur.bottom - eps : c.$2.bottom <= cur.top + eps) c];
    if (cands.isEmpty) {
      cands = [
        for (final c in all)
          if ((down ? c.$2.center.dy > cur.bottom - eps : c.$2.center.dy < cur.top + eps) && (c.$2.center.dy - cur.center.dy).abs() > rowTol) c,
      ];
    }
    if (cands.isEmpty) return false;
    final edgeY = down ? cands.map((c) => c.$2.top).reduce(math.min) : cands.map((c) => c.$2.bottom).reduce(math.max);
    final row = [for (final c in cands) if (down ? c.$2.top <= edgeY + rowTol : c.$2.bottom >= edgeY - rowTol) c];
    final sameRowPeer = all.any((c) => (c.$2.center.dy - cur.center.dy).abs() <= rowTol);
    final pickLeft = cur.width > pane.width * 0.55 || !sameRowPeer || !row.any((c) => c.$2.right > cur.left && c.$2.left < cur.right);
    final target = pickLeft
        ? row.reduce((a, b) => a.$2.left <= b.$2.left ? a : b)
        : row.reduce((a, b) => (a.$2.center.dx - cur.center.dx).abs() <= (b.$2.center.dx - cur.center.dx).abs() ? a : b);
    target.$1.requestFocus();
    return true;
  }

  void _openZoneEditor(ZonePreference? zone) {
    final scope = EvTvScope.of(context);
    final opener = FocusManager.instance.primaryFocus;
    setState(() {
      _editingZone = zone;
      _zoneEditorOpen = true;
      _zoneModalToken = scope.nav.openModal(
        openerFocus: opener,
        onClose: () {
          if (mounted && _zoneEditorOpen) {
            setState(() {
              _zoneEditorOpen = false;
              _editingZone = null;
              _zoneModalToken = null;
            });
          }
        },
      );
    });
  }

  void _closeZoneEditor() {
    final scope = EvTvScope.of(context);
    final token = _zoneModalToken;
    setState(() {
      _zoneEditorOpen = false;
      _editingZone = null;
      _zoneModalToken = null;
    });
    if (token != null) { scope.nav.closeModal(token: token, restoreFocus: true); }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || !primary.hasFocus) {
        if (_zoneAddNode.canRequestFocus) {
          _zoneAddNode.requestFocus();
        } else { _focusActiveNav(); }
      }
    });
  }

  Future<void> _moveZone(int index, int delta) async {
    final services = _boundServices;
    if (services == null) return;
    final list = _displayedZones, target = index + delta;
    if (index < 0 || index >= list.length || target < 0 || target >= list.length) return;
    final ids = [for (final z in list) z.id];
    ids.insert(target, ids.removeAt(index));
    await _guard(() async {
      await services.preferences.reorderZones(ids);
      await _refreshZones(services);
    }, successNotice: '已更新分区顺序');
  }

  Future<void> _resetZones() async {
    final services = _boundServices;
    if (services == null) return;
    await _guard(() async {
      await services.preferences.resetZones();
      await _refreshZones(services);
    }, successNotice: '已恢复默认分区');
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    unawaited(_prefsSub?.cancel()); unawaited(_accountsSub?.cancel()); unawaited(_jobsSub?.cancel());
    for (final n in _navNodes.values) { n.dispose(); }
    _paneScroll.dispose(); _paneScope.dispose(); _zoneAddNode.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), scope = EvTvScope.of(context);
    final services = _boundServices ?? scope.services;
    return ColoredBox(
      key: const Key('ev_tv_settings_page'), color: theme.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!theme.isPaper)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.28, -0.52),
                    radius: 1.32,
                    colors: [Color(0xFF26201B), Color(0xFF161313), Color(0xFF0E0E11)],
                    stops: [0.0, 0.54, 1.0],
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(scale.safeHorizontal, scale.dp(132), scale.safeHorizontal, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: scale.dp(370), child: _buildSidebar(theme, scale, scope)), SizedBox(width: scale.dp(64)),
                Expanded(
                  child: FocusScope(
                    node: _paneScope,
                    onKeyEvent: (_, e) {
                      if (EvTvGamepadMapper.isTextInputFocused()) return KeyEventResult.ignored;
                      final a = EvTvGamepadMapper.resolveEvent(e);
                      if (a == EvTvAction.left) {
                        final moved = FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.left) ?? false;
                        final stillInside = _paneScope.hasFocus && FocusManager.instance.primaryFocus != _paneScope;
                        if (!moved || !stillInside) _focusActiveNav();
                        return KeyEventResult.handled;
                      }
                      if (a == EvTvAction.up) {
                        if (!_movePaneVertical(scale, down: false)) {
                          if (_paneScroll.hasClients && _paneScroll.offset > 1) {
                            final next = (_paneScroll.offset - scale.dp(280)).clamp(0.0, _paneScroll.position.maxScrollExtent);
                            unawaited(_paneScroll.animateTo(next, duration: EvDurations.fast, curve: EvCurves.out));
                          } else { scope.requestTopBarFocus(); }
                        }
                        return KeyEventResult.handled;
                      }
                      if (a == EvTvAction.down) {
                        if (!_movePaneVertical(scale, down: true) && _paneScroll.hasClients && _paneScroll.offset < _paneScroll.position.maxScrollExtent - 1) {
                          final next = (_paneScroll.offset + scale.dp(280)).clamp(0.0, _paneScroll.position.maxScrollExtent);
                          unawaited(_paneScroll.animateTo(next, duration: EvDurations.fast, curve: EvCurves.out));
                        }
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: SingleChildScrollView(
                      key: ValueKey('ev_tv_settings_scroll_${_section.name}'), controller: _paneScroll, padding: EdgeInsets.only(bottom: scale.dp(96)),
                      child: AnimatedSwitcher(
                        duration: EvDurations.fast, switchInCurve: EvCurves.out, switchOutCurve: EvCurves.out,
                        child: Column(
                          key: ValueKey(_section), crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_error != null) _banner(theme, scale, _error!, isError: true),
                            if (_notice != null && _error == null) _banner(theme, scale, _notice!, isError: false), _buildPane(services, scope),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_zoneEditorOpen)
            Positioned.fill(
              child: EvTvZoneEditorOverlay(
                services: services, initialZone: _editingZone, initialFacets: _zoneFacets,
                zoneTotal: _editingZone != null ? _tilesById[_editingZone!.id]?.total : null,
                zoneUnit: _editingZone != null ? (_tilesById[_editingZone!.id]?.unit ?? '部') : '部', onClose: _closeZoneEditor,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSidebar(EvTheme theme, EvTvScale scale, EvTvScope scope) {
    final tokens = EvTvTokens.of(context);
    final profile = _account.current;
    final cardBg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill;
    return Column(
      key: const Key('ev_tv_settings_nav'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('ev_tv_settings_user_card'), padding: EdgeInsets.symmetric(horizontal: scale.dp(20), vertical: scale.dp(18)),
          decoration: BoxDecoration(
            color: cardBg, borderRadius: BorderRadius.circular(scale.dp(20)),
            border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
          ),
          child: Row(
            children: [
              evTvSettingsAvatar(context, profile: profile, sizeDu: 62), SizedBox(width: scale.dp(16)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      profile?.displayName ?? '未登录', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: theme.ink),
                    ), SizedBox(height: scale.dp(2)),
                    Text('Emby 用户', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: theme.ink3),),
                  ],
                ),
              ),
            ],
          ),
        ), SizedBox(height: scale.dp(22)),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(bottom: scale.dp(96)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _navItems.length; i++) ...[
                  if (i > 0) SizedBox(height: scale.dp(6)),
                  () {
                    final (sec, icon, label) = _navItems[i];
                    final active = _section == sec;
                    return EvTvFocusable(
                      key: Key('ev_tv_settings_nav_${sec.name}'), kind: EvTvFocusKind.button, enableScale: false, focusNode: _navNodes[sec],
                      autofocus: active, onActivity: scope.reportActivity,
                      onFocusChange: (f) { if (f) _selectSection(sec); },
                      onSelect: () {
                        _selectSection(sec);
                        _focusPane();
                      }, semanticLabel: label,
                      onKeyEvent: (_, e) {
                        final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                        if (a == EvTvAction.up) {
                          if (i > 0) {
                            _navNodes[_navItems[i - 1].$1]?.requestFocus();
                          } else { scope.requestTopBarFocus(); }
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.down && i + 1 < _navItems.length) {
                          _navNodes[_navItems[i + 1].$1]?.requestFocus();
                          return KeyEventResult.handled;
                        }
                        if (a == EvTvAction.right) {
                          _focusPane();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      builder: (_, focused) {
                        final fg = focused ? tokens.focusFg : (active ? theme.ink : theme.ink2);
                        final bg = focused ? tokens.focusBg : (active ? theme.fill2 : const Color(0x00000000));
                        return AnimatedContainer(
                          duration: EvDurations.fast, curve: EvCurves.out, height: scale.dp(62),
                          padding: EdgeInsets.symmetric(horizontal: scale.dp(18)),
                          decoration: BoxDecoration(
                            color: bg, borderRadius: BorderRadius.circular(scale.dp(16)), boxShadow: focused ? tokens.focusRing(scale) : null,
                          ),
                          child: Row(
                            children: [
                              if (active)
                                Container(
                                  width: scale.dp(4), height: scale.dp(26), margin: EdgeInsets.only(right: scale.dp(12)),
                                  decoration: BoxDecoration(color: focused ? tokens.focusFg : theme.brand, borderRadius: BorderRadius.circular(999),),
                                ),
                              EvIcon(icon, size: scale.dp(26), color: fg), SizedBox(width: scale.dp(14)),
                              Expanded(
                                child: Text(
                                  label, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: theme.bodyStyle(
                                    scale.type.label, fontWeight: (active || focused) ? FontWeight.w700 : FontWeight.w500, color: fg, height: 1.0,
                                  ),
                                ),
                              ),
                              if (sec == EvTvSettingsSection.keys && _hasMissingSecrets)
                                Container(
                                  key: const Key('ev_tv_settings_keys_warn_dot'), width: scale.dp(12), height: scale.dp(12),
                                  decoration: BoxDecoration(color: evTvErrorColor(theme), shape: BoxShape.circle),
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  }(),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _banner(EvTheme theme, EvTvScale scale, String text, {required bool isError}) {
    final c = isError ? evTvErrorColor(theme) : evTvOkColor(theme);
    return Container(
      key: Key(isError ? 'ev_tv_settings_error' : 'ev_tv_settings_notice'), margin: EdgeInsets.only(bottom: scale.dp(20)),
      padding: EdgeInsets.symmetric(horizontal: scale.dp(22), vertical: scale.dp(14)),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(scale.dp(14)), border: Border.all(color: c.withValues(alpha: 0.45)),
      ), child: Text(text, style: theme.bodyStyle(scale.type.aux, color: isError ? c : theme.ink, fontWeight: FontWeight.w600),),
    );
  }

  Widget _buildPane(EmbyViewServices services, EvTvScope scope) => switch (_section) {
    EvTvSettingsSection.account => EvTvAccountSettingsPane(
      services: services, snapshot: _account, prefs: _prefs, visibleZoneCount: _displayedZones.length, onGuard: _guard,
      onOpenUsers: widget.onOpenUsers ?? () => scope.nav.push(const EvTvUsersRoute()), onSignOut:
          widget.onSignOut ??
          () => unawaited(
            _guard(() async {
              await services.accounts.signOut();
              if (mounted) scope.nav.push(const EvTvLoginRoute(initialStep: 'users'));
            }),
          ),
      onSwitchServer: () => scope.nav.push(const EvTvLoginRoute(initialStep: 'server')), onFallbackFocus: _focusActiveNav,
    ), EvTvSettingsSection.look => EvTvLookSettingsPane(services: services, prefs: _prefs, onGuard: _guard),
    EvTvSettingsSection.zones => EvTvZonesSettingsPane(
      zones: _displayedZones, tilesById: _tilesById, facets: _zoneFacets, onMoveZone: (i, d) => unawaited(_moveZone(i, d)),
      onEditZone: _openZoneEditor, onAddZone: () => _openZoneEditor(null), onResetZones: () => unawaited(_resetZones()),
      addButtonFocusNode: _zoneAddNode,
    ), EvTvSettingsSection.play => EvTvPlaySettingsPane(services: services, prefs: _prefs, onGuard: _guard),
    EvTvSettingsSection.immersion => EvTvImmersionSettingsPane(services: services, prefs: _prefs, onGuard: _guard),
    EvTvSettingsSection.subs => EvTvSubtitlesSettingsPane(
      services: services, prefs: _prefs, mediaStatus: _mediaStatus ?? _prefs.mediaFolder, onGuard: _guard,
      onStatusChanged: (st) { if (mounted) setState(() => _mediaStatus = st); },
    ),
    EvTvSettingsSection.ai => EvTvAiSettingsPane(
      services: services, prefs: _prefs, configuredSecrets: _secrets, loadingSecrets: _loadingSecrets, usage: _aiUsage, loadingUsage: _loadingUsage,
      jobs: _aiJobs, onGuard: _guard, onSaveSecret: _saveSecret,
      onCancelJob: (id) async {
        final subs = services.subtitles;
        if (subs == null) return;
        await _guard(() => subs.cancelJob(id), successNotice: '已取消批量任务');
      }, onFallbackFocus: _focusActiveNav,
    ),
    EvTvSettingsSection.keys => EvTvKeysSettingsPane(
      services: services, configuredSecrets: _secrets, loadingSecrets: _loadingSecrets, onSaveSecret: _saveSecret,
    ),
    EvTvSettingsSection.about => EvTvAboutSettingsPane(
      showGamepadGuide: services.host?.gamepadPrimary == true,
      onOpenGamepadGuide: widget.onOpenGamepadGuide ??
          () => context.findAncestorStateOfType<EvTvShellHostState>()?.openGamepadGuide(),
    ),
  };
}
