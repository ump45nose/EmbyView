import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide ConnectionState, Page;
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/platform_mode.dart';
import 'package:moonfin/embyview/playback/browse_bgm.dart';
import 'package:moonfin/embyview/subtitles/ai/subtitle_ai.dart' show AsrModelState, LocalSubtitleAsr;
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';
import 'package:moonfin/embyview/ui/settings/ev_zone_editor.dart';

/// All 12 settings navigation sections aligned with `mockups/proto/proto.js`.
enum EvSettingsSection { account, look, zones, play, downloads, immerse, subs, ai, video, keys, shortcuts, about }

/// Full EmbyView settings page with sidebar navigation, live-bound panes,
/// and inline custom zone editor overlay.
class EvSettingsPage extends StatefulWidget {
  const EvSettingsPage({
    super.key,
    this.initialSection = EvSettingsSection.account,
    this.openZoneEditorOnMount = false,
    this.editZoneId,
    this.logic,
    this.onOpenUsers,
    this.onSignedOutToUserPicker,
    this.onSwitchServer,
    this.onAddAccount,
  });

  final EvSettingsSection initialSection;
  final bool openZoneEditorOnMount;
  final String? editZoneId;
  final SettingsLogic? logic;
  final VoidCallback? onOpenUsers;
  final VoidCallback? onSignedOutToUserPicker;
  final VoidCallback? onSwitchServer;
  final VoidCallback? onAddAccount;

  @override State<EvSettingsPage> createState() => _EvSettingsPageState();
}

class _EvSettingsPageState extends State<EvSettingsPage> with SingleTickerProviderStateMixin {
  static const _asr = LocalSubtitleAsr();

  late EvSettingsSection _section = (widget.openZoneEditorOnMount || widget.editZoneId != null)
      ? EvSettingsSection.zones : widget.initialSection;
  EmbyViewServices? _boundServices;
  SettingsLogic? _logic;
  bool _ownsLogic = false;

  final GlobalKey _navListKey = GlobalKey();
  final GlobalKey _paneFocusKey = GlobalKey();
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

  bool _zoneEditorOpen = false, _didHandleMountEditor = false;
  EvShellController? _shell;
  ZonePreference? _editingZone;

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

  Future<SettingsAsrStatus> _readAsrStatus() async {
    final s = await _asr.modelStatus();
    return (
      phase: switch (s.state) {
        AsrModelState.notDownloaded => SettingsAsrPhase.notDownloaded,
        AsrModelState.downloading => SettingsAsrPhase.downloading,
        AsrModelState.ready => SettingsAsrPhase.ready,
        AsrModelState.failed => SettingsAsrPhase.failed,
      },
      receivedBytes: s.receivedBytes,
      totalBytes: s.totalBytes,
      error: s.error,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = EvScope.of(context);
    if (!identical(_shell, scope.shell)) {
      _shell?.unregisterPrimaryActionFocus(this);
      _shell = scope.shell..registerPrimaryActionFocus(this, _focusEntry);
    }
    if (!identical(_boundServices, scope.services)) _bindServices(scope);
  }

  void _bindServices(EvScope scope) {
    final services = scope.services;
    _boundServices = services;
    if (_ownsLogic) _logic?.dispose();
    final externalLogic = widget.logic;
    final logic = externalLogic ??
        SettingsLogic(
          services: services,
          readAsrStatus: _readAsrStatus,
          downloadAsr: _asr.downloadModel,
          cancelAsr: _asr.cancelDownload,
          deleteAsr: _asr.deleteModel,
          importBgm: EvBrowseBgmStore.instance.importLocalAudio,
          clearBgm: (path) => EvBrowseBgmStore.instance.clearCustomAudio(currentPath: path),
        );
    _ownsLogic = externalLogic == null;
    _logic = logic;
    unawaited(logic.load());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_boundServices, services)) return;
      scope.immersion.onCardHoverEnd();
      scope.stage..setMode(EvStageMode.ambient)..setScrollProgress(1.0)..setVeilLifted(false);
      scope.shell..updateChrome(clearTitlePlate: true, rightActions: const [], hideTabs: false, hideAvatar: false)..setScrollOffset(0.0);
      if (!_didHandleMountEditor && (widget.openZoneEditorOnMount || widget.editZoneId != null)) {
        _didHandleMountEditor = true;
        final target = widget.editZoneId != null
            ? logic.state.displayedZones.where((z) => z.id == widget.editZoneId).firstOrNull
            : null;
        setState(() { _editingZone = target; _zoneEditorOpen = true; });
      }
    });
  }

  @override
  void dispose() {
    _shell?.unregisterPrimaryActionFocus(this);
    if (_ownsLogic) _logic?.dispose();
    _navIndCurve.dispose();
    _navIndCtrl.dispose();
    super.dispose();
  }

  /// The page's starting point for a remote; the zone editor takes its own focus.
  bool _focusEntry() {
    final opensEditor = widget.openZoneEditorOnMount || widget.editZoneId != null;
    if (!mounted || _zoneEditorOpen || (opensEditor && !_didHandleMountEditor)) {
      return false;
    }
    return _focusSelectedNav();
  }

  bool _focusSelectedNav() {
    final ctx = _navItemKeys[_section]?.currentContext;
    if (ctx == null || !ctx.mounted) return false;
    FocusNode? target;
    void visit(Element el) {
      if (target != null) return;
      if (el.widget is MouseRegion) {
        final node = Focus.maybeOf(el);
        if (node != null && node.canRequestFocus && !node.skipTraversal) {
          target = node;
          return;
        }
      }
      el.visitChildren(visit);
    }
    (ctx as Element).visitChildren(visit);
    target?.requestFocus();
    return target != null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = EvScope.of(context);
    final services = _boundServices ?? scope.services;
    final logic = _logic!;
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveSection =
        (!services.supportsDownloads &&
            _section == EvSettingsSection.downloads)
        ? EvSettingsSection.account
        : _section;
    if (effectiveSection != _section) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _section == EvSettingsSection.downloads) {
          setState(() => _section = EvSettingsSection.account);
        }
      });
    }
    final paneKey = ValueKey<EvSettingsSection>(effectiveSection);
    return EvGutterScope.quiet(
      child: ListenableBuilder(
        listenable: logic,
        builder: (context, _) {
          final t = EvTheme.of(context), s = EvScale.of(context);
        final state = logic.state;
        final editTile = _editingZone != null ? state.tilesById[_editingZone!.id] : null;
        return Stack(fit: StackFit.expand, children: [
          Padding(
            padding: EdgeInsets.fromLTRB(s.gutter, s.rem(6.0), s.isBig ? s.rem(3.0) : s.gutter, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              EvFocusGroup(
                child: SizedBox(
                  width: s.rem(s.isBig ? 12.0 : 15.5),
                  child: _sidebar(scope, t, s, disableAnimations, logic, state),
                ),
              ),
              SizedBox(width: s.rem(s.isBig ? 2.0 : 2.5)),
              Expanded(child: _EvSettingsPaneFocusArea(
                key: _paneFocusKey,
                onExitLeft: _focusSelectedNav,
                child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: s.isBig ? double.infinity : s.rem(48.0)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_section != EvSettingsSection.about && state.error != null)
                      _errorBanner(t, s, state.error!, logic),
                    if (_section != EvSettingsSection.about && state.notice != null && state.error == null)
                      _savedBanner(t, s, state.notice!, logic),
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
                            child: _buildPane(services, logic, state),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )),
              )),
            ]),
          ),
          if (_zoneEditorOpen)
            Positioned.fill(child: EvZoneEditorOverlay(
              logic: logic,
              initialZone: _editingZone,
              zoneTotal: editTile?.total,
              zoneUnit: editTile?.unit ?? '部',
              onClose: () => setState(() { _zoneEditorOpen = false; _editingZone = null; }),
            )),
        ]);
      },
      ),
    );
  }

  Widget _sidebar(EvScope scope, EvTheme t, EvScale s, bool disableAnimations, SettingsLogic logic, SettingsState state) {
    final cur = state.account.current;
    final navItems = [
      (EvSettingsSection.account, '用户与服务器', EvIcons.users),
      (EvSettingsSection.look, '外观', EvIcons.palette),
      (EvSettingsSection.zones, '分区', EvIcons.zones),
      (EvSettingsSection.play, '播放', EvIcons.play),
      if (scope.services.supportsDownloads)
        (EvSettingsSection.downloads, '下载', EvIcons.download),
      (EvSettingsSection.immerse, '沉浸', EvIcons.film),
      (EvSettingsSection.subs, '字幕', EvIcons.cc),
      (EvSettingsSection.ai, 'AI 字幕', EvIcons.spark),
      if (evOffersAnime4k) (EvSettingsSection.video, '画面增强', EvIcons.a4k),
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
                            logic.clearNotice();
                            setState(() => _section = sec);
                            _measureNavIndicator();
                            if (sec == EvSettingsSection.ai) unawaited(logic.refreshUsage());
                            if (sec == EvSettingsSection.keys || sec == EvSettingsSection.ai) unawaited(logic.refreshSecrets());
                            if (sec == EvSettingsSection.downloads) unawaited(logic.refreshDownloadPrefs());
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
                                if (sec == EvSettingsSection.keys && state.hasMissingSecrets)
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

  Widget _errorBanner(EvTheme t, EvScale s, String msg, SettingsLogic logic) => Container(
    key: const Key('ev_settings_error_banner'), margin: EdgeInsets.only(bottom: s.rem(0.875)),
    padding: EdgeInsets.symmetric(horizontal: s.rem(1.0), vertical: s.rem(0.75)),
    decoration: BoxDecoration(color: const Color.fromRGBO(229, 72, 77, 0.14), borderRadius: BorderRadius.circular(s.rem(0.75)),
      border: Border.all(color: const Color.fromRGBO(229, 72, 77, 0.45), width: 1)),
    child: Row(children: [
      Expanded(child: Text(msg, style: t.bodyStyle(s.font(0.875), color: evDangerColor))),
      EvInteractive(
        key: const Key('ev_settings_error_banner_close'),
        label: '关闭错误提示',
        onTap: logic.clearNotice,
        builder: (_, _, _) => EvIcon(EvIcons.x, size: s.rem(0.875), color: evDangerColor),
      ),
    ]),
  );

  Widget _savedBanner(EvTheme t, EvScale s, String msg, SettingsLogic logic) {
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
          onTap: logic.clearNotice,
          builder: (_, _, _) => EvIcon(EvIcons.x, size: s.rem(0.875), color: t.ink3),
        ),
      ]),
    );
  }

  Widget _buildPane(EmbyViewServices services, SettingsLogic logic, SettingsState state) {
    final shell = EvScope.maybeOf(context)?.shell;
    final openUsers = widget.onOpenUsers ?? shell?.onOpenUsers;
    final onSignedOut = widget.onSignedOutToUserPicker ?? shell?.onSignedOutToUserPicker;
    final onSwitchServer = widget.onSwitchServer ?? shell?.onSwitchServer;
    final onAddAccount = widget.onAddAccount ?? shell?.onAddAccount ?? openUsers;
    Future<bool> update(LocalPreferences next) => logic.update(
      (cur) => next.copyWith(
        translationBaseUrl: cur.translationBaseUrl,
        translationModel: cur.translationModel,
      ),
    );
    Future<String?> saveSecret(SecretKind kind, String? value, String? editingOrigin) async {
      final ok = await logic.saveSecret(kind, value, editingOrigin: editingOrigin);
      if (ok) return null;
      final err = logic.state.error ?? '密钥保存失败。请重试。';
      logic.clearNotice();
      return err;
    }
    final effectiveSection =
        (!services.supportsDownloads &&
            _section == EvSettingsSection.downloads)
        ? EvSettingsSection.account
        : _section;
    if (effectiveSection != _section) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _section == EvSettingsSection.downloads) {
          setState(() => _section = EvSettingsSection.account);
        }
      });
    }
    return switch (effectiveSection) {
      EvSettingsSection.account => EvAccountSettingsPane(
        snapshot: state.account,
        prefs: state.prefs,
        visibleZoneCount: state.displayedZones.length,
        addresses: state.addresses,
        onSwitchProfile: (id) => unawaited(logic.switchProfile(id)),
        onOpenUsers: openUsers,
        onUpdatePrefs: update,
        onSaveServerAlias: (alias) => unawaited(logic.saveServerAlias(alias)),
        onSignOut: () async {
          if (await logic.signOut()) onSignedOut?.call();
        },
        onRemoveAccount: logic.removeAccount,
        onAddAccount: onAddAccount,
        onSwitchServer: onSwitchServer,
        onRemoveServer: () async {
          if (await logic.removeServer()) onSwitchServer?.call();
        },
        onSaveAddress: ({id, required url, required label, required subtitle}) async {
          final ok = await logic.saveAddress(id: id, url: url, label: label, subtitle: subtitle);
          if (ok) return null;
          final err = logic.state.error ?? '保存地址失败，请重试。';
          logic.clearNotice();
          return err;
        },
        onRemoveAddress: logic.removeAddress,
        onMoveAddress: logic.moveAddress,
        onActivateAddress: logic.activateAddress,
      ),
      EvSettingsSection.look => EvLookSettingsPane(prefs: state.prefs, onUpdatePrefs: update),
      EvSettingsSection.zones => EvZonesSettingsPane(
        zones: state.displayedZones,
        tilesById: state.tilesById,
        facets: state.facets,
        onMoveZone: (i, d) => unawaited(logic.moveZone(i, d)),
        onEditZone: (z) => setState(() { _editingZone = z; _zoneEditorOpen = true; }),
        onAddZone: () => setState(() { _editingZone = null; _zoneEditorOpen = true; }),
        onResetZones: () => unawaited(logic.resetZones()),
      ),
      EvSettingsSection.play => EvPlaySettingsPane(prefs: state.prefs, onUpdatePrefs: update),
      EvSettingsSection.downloads => EvDownloadsSettingsPane(
        limitMb: state.downloadLimitMb,
        autoDeleteWatched: state.downloadAutoDeleteWatched,
        onChangeLimitMb: (mb) => unawaited(logic.setDownloadLimitMb(mb)),
        onToggleAutoDeleteWatched: (v) => unawaited(logic.setDownloadAutoDeleteWatched(v)),
      ),
      EvSettingsSection.immerse => EvImmerseSettingsPane(
        prefs: state.prefs,
        onUpdatePrefs: update,
        onImportBrowseBgm: () => unawaited(logic.importBrowseBgm()),
        onClearBrowseBgm: () => unawaited(logic.clearBrowseBgm()),
      ),
      EvSettingsSection.subs => EvSubtitlesSettingsPane(
        prefs: state.prefs,
        mediaStatus: state.mediaStatus,
        onUpdatePrefs: update,
        onAuthorizeFolder: logic.authorizeMediaFolder,
        onRecheckFolder: logic.refreshMediaFolder,
      ),
      EvSettingsSection.ai => EvAiSettingsPane(
        prefs: state.prefs,
        subtitlesAvailable: services.subtitles != null,
        usage: state.usage,
        loadingUsage: state.loadingUsage,
        jobs: state.jobs,
        onUpdatePrefs: update,
        onSaveTranslation: logic.saveTranslation,
        onSaveBudget: logic.saveBudget,
        savingAddress: state.savingTranslation,
        configuredSecrets: state.configuredSecrets,
        loadingSecrets: state.loadingSecrets,
        onSaveSecret: saveSecret,
        onCancelJob: logic.cancelJob,
        asrStatus: state.asrStatus,
        asrBusy: state.asrBusy,
        asrError: state.asrError,
        onRefreshAsr: () => unawaited(logic.refreshAsr()),
        onDownloadAsr: () => unawaited(logic.downloadAsr()),
        onCancelAsr: () => unawaited(logic.cancelAsr()),
        onDeleteAsr: () => unawaited(logic.deleteAsr()),
        translationTest: state.translationTest,
        onTestTranslation: logic.testTranslation,
        onClearTranslationTest: logic.clearTranslationTest,
      ),
      EvSettingsSection.video => EvVideoSettingsPane(prefs: state.prefs, onUpdatePrefs: update),
      EvSettingsSection.keys => EvKeysSettingsPane(
        origin: state.translationOrigin,
        savingAddress: state.savingTranslation,
        configuredSecrets: state.configuredSecrets,
        loadingSecrets: state.loadingSecrets,
        onSaveSecret: saveSecret,
      ),
      EvSettingsSection.shortcuts => EvShortcutsSettingsPane(
        prefs: state.prefs,
        onUpdatePrefs: update,
      ),
      EvSettingsSection.about => EvAboutSettingsPane(logic: logic),
    };
  }
}

/// Settings content focus container ensuring ↑ / ↓ move strictly to the
/// immediately adjacent visual row without skipping intermediate rows whose
/// controls do not overlap horizontally (e.g. a left-aligned chip or wide card
/// moving down to a right-aligned toggle).
class _EvSettingsPaneFocusArea extends StatelessWidget {
  const _EvSettingsPaneFocusArea({
    super.key,
    required this.onExitLeft,
    required this.child,
  });

  final VoidCallback onExitLeft;
  final Widget child;

  static FocusNode? _findRowNeighbor(
    FocusNode cur,
    FocusNode containerNode,
    TraversalDirection dir,
  ) {
    final a = cur.rect;
    if (a.isEmpty) return null;
    final ax = a.center.dx;
    final ay = a.center.dy;
    final horiz =
        dir == TraversalDirection.left || dir == TraversalDirection.right;
    final sign =
        (dir == TraversalDirection.right || dir == TraversalDirection.down)
            ? 1.0
            : -1.0;

    final descendants = containerNode.traversalDescendants.where((n) {
      if (n == cur || !n.canRequestFocus || n.skipTraversal) return false;
      final b = n.rect;
      return !b.isEmpty && b.width > 0 && b.height > 0;
    }).toList();

    if (horiz) {
      FocusNode? best;
      var bestScore = double.infinity;
      for (final n in descendants) {
        final b = n.rect;
        final dx = b.center.dx - ax;
        final dy = b.center.dy - ay;
        if (dx * sign <= 1.0 ||
            dy.abs() > math.max(a.height, b.height) * 0.65) {
          continue;
        }
        final score = dx.abs() + dy.abs() * 3.0;
        if (score < bestScore) {
          bestScore = score;
          best = n;
        }
      }
      return best;
    }

    // Vertical: pick the single nearest visual row regardless of X overlap,
    // then choose the horizontally closest control within that row band.
    final candidates = <({FocusNode node, Rect rect, double edgeGap, double dy})>[];
    for (final n in descendants) {
      final b = n.rect;
      final dy = b.center.dy - ay;
      if (dy * sign <= 1.0 || dy.abs() <= math.min(a.height, b.height) * 0.45) {
        continue;
      }
      if (dir == TraversalDirection.down && b.top < a.bottom - 2.0) continue;
      if (dir == TraversalDirection.up && b.bottom > a.top + 2.0) continue;
      final edgeGap = dir == TraversalDirection.down
          ? math.max(0.0, b.top - a.bottom)
          : math.max(0.0, a.top - b.bottom);
      candidates.add((node: n, rect: b, edgeGap: edgeGap, dy: dy.abs()));
    }
    if (candidates.isEmpty) return null;

    var nearest = candidates.first;
    for (final c in candidates.skip(1)) {
      if (c.edgeGap < nearest.edgeGap - 1.0 ||
          ((c.edgeGap - nearest.edgeGap).abs() <= 1.0 && c.dy < nearest.dy)) {
        nearest = c;
      }
    }

    final refRect = nearest.rect;
    final band = candidates.where((c) {
      final b = c.rect;
      final overlapY =
          math.min(b.bottom, refRect.bottom) - math.max(b.top, refRect.top);
      final minH = math.min(b.height, refRect.height);
      final maxH = math.max(b.height, refRect.height);
      if (overlapY > minH * 0.35) return true;
      return (b.center.dy - refRect.center.dy).abs() <= maxH * 0.5;
    });

    FocusNode? best;
    var bestDx = double.infinity;
    var bestDy = double.infinity;
    for (final c in band) {
      final dx = (c.rect.center.dx - ax).abs();
      if (best == null ||
          dx < bestDx - 0.5 ||
          ((dx - bestDx).abs() <= 0.5 && c.dy < bestDy)) {
        best = c.node;
        bestDx = dx;
        bestDy = c.dy;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return EvFocusGroup(
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        child: Builder(
          builder: (innerContext) => Actions(
            actions: <Type, Action<Intent>>{
              DirectionalFocusIntent: _EvSettingsDirectionalAction(
                containerContext: innerContext,
                onExitLeft: onExitLeft,
              ),
            },
            child: child,
          ),
        ),
      ),
    );
  }
}

class _EvSettingsDirectionalAction extends Action<DirectionalFocusIntent> {
  _EvSettingsDirectionalAction({
    required this.containerContext,
    required this.onExitLeft,
  });

  final BuildContext containerContext;
  final VoidCallback onExitLeft;

  @override
  bool isEnabled(DirectionalFocusIntent intent) {
    final primary = FocusManager.instance.primaryFocus;
    final editable = evEditableTextStateFor(primary);
    if (editable != null) {
      return evShouldExitTextField(
        editable.textEditingValue,
        intent.direction,
        isSingleLine: editable.widget.maxLines == 1,
      );
    }
    return true;
  }

  @override
  void invoke(DirectionalFocusIntent intent) {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return;
    final containerNode = Focus.maybeOf(containerContext);
    if (containerNode == null) return;

    final target = _EvSettingsPaneFocusArea._findRowNeighbor(
      primary,
      containerNode,
      intent.direction,
    );
    if (target != null) {
      target.requestFocus();
      final ctx = target.context;
      if (ctx != null && ctx.mounted) {
        try {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: EvDurations.normal,
            curve: EvCurves.out,
          );
        } catch (_) {}
      }
      return;
    }
    if (intent.direction == TraversalDirection.left) {
      onExitLeft();
    }
  }
}
