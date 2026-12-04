import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';

enum _TvZoneRuleKind { genre, technology, library }

/// TV modal overlay for creating or editing a custom/built-in zone.
class EvTvZoneEditorOverlay extends StatefulWidget {
  const EvTvZoneEditorOverlay({
    super.key, required this.services, this.initialZone, this.initialFacets, this.zoneTotal, this.zoneUnit = '部', required this.onClose,
  });

  final EmbyViewServices services;
  final ZonePreference? initialZone;
  final ZoneFacets? initialFacets;
  final int? zoneTotal;
  final String zoneUnit;
  final VoidCallback onClose;

  @override
  State<EvTvZoneEditorOverlay> createState() => _EvTvZoneEditorOverlayState();
}

class _EvTvZoneEditorOverlayState extends State<EvTvZoneEditorOverlay> {
  late final _nameCtrl = TextEditingController(text: widget.initialZone?.name ?? '');
  final _scopeNode = FocusScopeNode(debugLabel: 'ev_tv_zone_editor_scope');
  final _nameNode = FocusNode(debugLabel: 'ev_tv_zone_editor_name');
  late String _iconKey = EvIcons.byKey(widget.initialZone?.iconKey ?? EvIcons.star.key).key;
  late int _colorSlot = (widget.initialZone?.colorSlot ?? 4) % 7;
  late ZoneRule? _rule = widget.initialZone?.rule;
  late _TvZoneRuleKind _ruleKind = switch (widget.initialZone?.rule) {
    TechnologyZoneRule() => _TvZoneRuleKind.technology, LibraryZoneRule() => _TvZoneRuleKind.library, _ => _TvZoneRuleKind.genre,
  };

  ZoneFacets? _facets;
  bool _loadingFacets = false, _submitting = false;
  String? _facetsError, _submitError;

  bool get _isNew => widget.initialZone == null;
  bool get _isBuiltInLibrary => !_isNew && !widget.initialZone!.custom && widget.initialZone!.rule is LibraryZoneRule;

  @override
  void initState() {
    super.initState();
    if (widget.initialFacets != null) {
      _facets = widget.initialFacets;
      _ensureRuleFromFacets(widget.initialFacets!);
    } else if (!_isBuiltInLibrary) { unawaited(_fetchFacets()); }
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _nameNode.canRequestFocus) _nameNode.requestFocus(); });
  }

  Future<void> _fetchFacets() async {
    final data = widget.services.data;
    if (data == null) {
      setState(() {
        _facets = const ZoneFacets();
        _loadingFacets = false;
      });
      return;
    }
    setState(() {
      _loadingFacets = true;
      _facetsError = null;
    });
    try {
      final loaded = await data.customZoneFacets();
      if (!mounted) return;
      setState(() {
        _facets = loaded;
        _loadingFacets = false;
        _ensureRuleFromFacets(loaded);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFacets = false;
        _facetsError = e is EmbyViewFailure ? e.reason : '无法读取筛选条件，请重试。';
      });
    }
  }

  List<_TvZoneRuleKind> _availableKinds(ZoneFacets f) => [
    if (f.genres.isNotEmpty) _TvZoneRuleKind.genre,
    if (f.technologies.isNotEmpty) _TvZoneRuleKind.technology,
    if (f.libraries.isNotEmpty) _TvZoneRuleKind.library,
  ];

  void _ensureRuleFromFacets(ZoneFacets f) {
    if (_isBuiltInLibrary) return;
    final kinds = _availableKinds(f);
    if (kinds.isEmpty) {
      _rule = null;
      return;
    }
    if (!kinds.contains(_ruleKind)) _ruleKind = kinds.first;
    _rule ??= _defaultRuleFor(_ruleKind, f);
  }

  ZoneRule? _defaultRuleFor(_TvZoneRuleKind k, ZoneFacets f) => switch (k) {
    _TvZoneRuleKind.genre => f.genres.isEmpty ? null : ZoneRule.genre(f.genres.first.value),
    _TvZoneRuleKind.technology => f.technologies.isEmpty ? null : ZoneRule.technology(f.technologies.first.value),
    _TvZoneRuleKind.library => f.libraries.isEmpty ? null : ZoneRule.library(f.libraries.first.value),
  };

  String _defaultNameFor(ZoneRule rule) => switch (rule) {
    GenreZoneRule(:final genreId) => _facets?.genres.where((o) => o.value == genreId).firstOrNull?.label ?? genreId,
    TechnologyZoneRule(:final technology) => _facets?.technologies.where((o) => o.value == technology).firstOrNull?.label ?? evTvSettingsTechLabel(technology),
    LibraryZoneRule(:final libraryId) => _facets?.libraries.where((o) => o.value == libraryId).firstOrNull?.label ?? libraryId,
  };

  Future<void> _submit(Future<void> Function() fn, String fallback) async {
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      await fn();
      if (mounted) widget.onClose();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e is EmbyViewFailure ? e.reason : fallback;
      });
    }
  }

  void _save() {
    final rule = _rule;
    if (rule == null || _submitting) return;
    final trimmed = _nameCtrl.text.trim();
    final zone = ZonePreference(
      id: widget.initialZone?.id ?? 'z_${DateTime.now().microsecondsSinceEpoch}', name: trimmed.isNotEmpty ? trimmed : _defaultNameFor(rule),
      iconKey: _iconKey, colorSlot: _colorSlot, rule: rule, custom: widget.initialZone?.custom ?? true,
    );
    unawaited(_submit(() => widget.services.preferences.saveZone(zone), '保存分区失败，请重试。'));
  }

  void _delete() {
    final init = widget.initialZone;
    if (init == null || !init.custom || _submitting) return;
    unawaited(_submit(() => widget.services.preferences.removeCustomZone(init.id), '删除分区失败，请重试。'));
  }

  @override
  void dispose() {
    _nameCtrl.dispose(); _nameNode.dispose(); _scopeNode.dispose(); super.dispose();
  }

  Widget _label(EvTheme theme, EvTvScale scale, String text) => Padding(
    padding: EdgeInsets.only(top: scale.dp(20), bottom: scale.dp(10)),
    child: Text(text, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: theme.ink3),),
  );

  Widget _ruleSection(EvTheme theme, EvTvScale scale) {
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    if (_isBuiltInLibrary) {
      final base = evTvSettingsZoneRuleDesc(widget.initialZone!, facets: _facets);
      final text = widget.zoneTotal != null ? '$base · ${widget.zoneTotal} ${widget.zoneUnit}' : base;
      return Text(text, key: const Key('ev_tv_zone_builtin_rule'), style: theme.bodyStyle(scale.type.body, color: theme.ink2),);
    }
    if (_loadingFacets) {
      return Text('正在读取可用筛选条件…', key: const Key('ev_tv_zone_facets_loading'), style: theme.bodyStyle(scale.type.body, color: theme.ink3),);
    }
    if (_facetsError != null) {
      return Row(
        key: const Key('ev_tv_zone_facets_error'),
        children: [
          Expanded(child: Text(_facetsError!, style: theme.bodyStyle(scale.type.body, color: evTvErrorColor(theme))),),
          SizedBox(width: scale.dp(14)),
          EvTvButton.secondary(
            key: const Key('ev_tv_zone_facets_retry'), label: '重试', onActivity: act, onPressed: () => unawaited(_fetchFacets()),
          ),
        ],
      );
    }
    final f = _facets ?? const ZoneFacets(), kinds = _availableKinds(f);
    if (kinds.isEmpty) {
      return Text('当前服务器没有可用于自定义分区的筛选条件', key: const Key('ev_tv_zone_facets_empty'), style: theme.bodyStyle(scale.type.body, color: theme.ink3),);
    }
    final chips = switch (_ruleKind) {
      _TvZoneRuleKind.genre => [
        for (final o in f.genres)
          EvTvPill(
            key: Key('ev_tv_zone_facet_genre_${o.value}'), label: (o.count ?? 0) > 0 ? '${o.label} · ${o.count}' : o.label,
            selected: _rule is GenreZoneRule && (_rule as GenreZoneRule).genreId == o.value, onActivity: act,
            onPressed: () => setState(() => _rule = ZoneRule.genre(o.value)),
          ),
      ],
      _TvZoneRuleKind.technology => [
        for (final o in f.technologies)
          EvTvPill(
            key: Key('ev_tv_zone_facet_tech_${o.value.name}'), label: (o.count ?? 0) > 0 ? '${o.label} · ${o.count}' : o.label,
            selected: _rule is TechnologyZoneRule && (_rule as TechnologyZoneRule).technology == o.value, onActivity: act,
            onPressed: () => setState(() => _rule = ZoneRule.technology(o.value)),
          ),
      ],
      _TvZoneRuleKind.library => [
        for (final o in f.libraries)
          EvTvPill(
            key: Key('ev_tv_zone_facet_lib_${o.value}'), label: (o.count ?? 0) > 0 ? '${o.label} · ${o.count}' : o.label,
            selected: _rule is LibraryZoneRule && (_rule as LibraryZoneRule).libraryId == o.value, onActivity: act,
            onPressed: () => setState(() => _rule = ZoneRule.library(o.value)),
          ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EvTvSettingsSegmented<_TvZoneRuleKind>(
          value: _ruleKind,
          options: [
            for (final k in kinds)
              EvTvSegmentOption(
                key: Key('ev_tv_zone_rule_tab_${k.name}'), value: k,
                label: switch (k) { _TvZoneRuleKind.genre => '按类型', _TvZoneRuleKind.technology => '按画质 / 音轨', _TvZoneRuleKind.library => '按片库', },
              ),
          ],
          onChanged: (next) => setState(() {
            _ruleKind = next;
            _rule = _defaultRuleFor(next, f);
          }),
        ), SizedBox(height: scale.dp(14)), Wrap(spacing: scale.dp(10), runSpacing: scale.dp(10), children: chips),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    final zoneColor = theme.zoneColor(_colorSlot);
    return FocusScope(
      node: _scopeNode, autofocus: true,
      onKeyEvent: (_, e) {
        if (EvTvGamepadMapper.resolveEvent(e) == EvTvAction.back) {
          if (!_submitting) widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const Key('ev_tv_zone_editor_scrim'), behavior: HitTestBehavior.opaque, onTap: _submitting ? null : widget.onClose,
              child: ColoredBox(color: tokens.scrim),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: scale.dp(1080), maxHeight: scale.dp(920)),
              child: Container(
                key: const Key('ev_tv_zone_editor_dialog'),
                decoration: BoxDecoration(
                  color: tokens.solid, borderRadius: BorderRadius.circular(scale.dp(26)),
                  border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1.5))),
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(scale.dp(34)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: scale.dp(56), height: scale.dp(56), alignment: Alignment.center,
                            decoration: BoxDecoration(color: zoneColor.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(scale.dp(16)),),
                            child: EvIcon(EvIcons.byKey(_iconKey), size: scale.dp(30), color: zoneColor, accentColor: zoneColor),
                          ), SizedBox(width: scale.dp(16)),
                          Expanded(child: Text(_isNew ? '添加分区' : '编辑分区', style: theme.displayStyle(scale.type.title, color: theme.ink)),),
                        ],
                      ), _label(theme, scale, '名称'),
                      EvTvVoiceTextField(
                        key: const Key('ev_tv_zone_name_input'), focusNode: _nameNode, voice: widget.services.voice, controller: _nameCtrl,
                        hintText: '比如：科幻、杜比视界', onActivity: act,
                      ), _label(theme, scale, '图标'),
                      Wrap(
                        spacing: scale.dp(10), runSpacing: scale.dp(10),
                        children: [
                          for (final icon in EvIcons.zoneIcons)
                            EvTvFocusable(
                              key: Key('ev_tv_zone_icon_${icon.key}'), kind: EvTvFocusKind.button, onActivity: act,
                              onSelect: () => setState(() => _iconKey = icon.key), semanticLabel: icon.key,
                              builder: (_, focused) {
                                final sel = _iconKey == icon.key;
                                return AnimatedContainer(
                                  duration: EvDurations.fast, width: scale.dp(58), height: scale.dp(58), alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: focused ? tokens.focusBg : (sel ? zoneColor.withValues(alpha: 0.18) : theme.fill2),
                                    borderRadius: BorderRadius.circular(scale.dp(14)),
                                    border: sel && !focused ? Border.all(color: zoneColor, width: 2) : null,
                                    boxShadow: focused ? tokens.focusRing(scale) : null,
                                  ), child: EvIcon(icon, size: scale.dp(28), color: focused ? tokens.focusFg : (sel ? zoneColor : theme.ink2)),
                                );
                              },
                            ),
                        ],
                      ), _label(theme, scale, '颜色'),
                      Wrap(
                        spacing: scale.dp(14), runSpacing: scale.dp(10),
                        children: [
                          for (var i = 0; i < 7; i++)
                            EvTvFocusable(
                              key: Key('ev_tv_zone_color_$i'), kind: EvTvFocusKind.button, onActivity: act,
                              onSelect: () => setState(() => _colorSlot = i), semanticLabel: '颜色 ${i + 1}',
                              builder: (_, focused) {
                                final sc = theme.zoneColor(i), sel = _colorSlot == i;
                                return Container(
                                  width: scale.dp(48), height: scale.dp(48), alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: sc, shape: BoxShape.circle, border: sel ? Border.all(color: theme.ink, width: 3) : null,
                                    boxShadow: focused ? tokens.focusRing(scale) : null,
                                  ), child: sel ? EvIcon(EvIcons.check, size: scale.dp(22), color: const Color(0xFFFFFFFF)) : null,
                                );
                              },
                            ),
                        ],
                      ), _label(theme, scale, '内容规则'), _ruleSection(theme, scale),
                      if (_submitError != null) ...[
                        SizedBox(height: scale.dp(14)),
                        Text(
                          _submitError!, key: const Key('ev_tv_zone_save_error'),
                          style: theme.bodyStyle(scale.type.body, color: evTvErrorColor(theme)),
                        ),
                      ], SizedBox(height: scale.dp(26)),
                      Row(
                        children: [
                          if (!_isNew && (widget.initialZone?.custom ?? false))
                            EvTvButton.secondary(
                              key: const Key('ev_tv_zone_delete_btn'), icon: EvIcons.x, label: '删除分区', onActivity: act,
                              onPressed: _submitting ? null : _delete,
                            ),
                          const Spacer(),
                          EvTvButton.secondary(
                            key: const Key('ev_tv_zone_cancel_btn'), label: '取消', onActivity: act, onPressed: _submitting ? null : widget.onClose,
                          ), SizedBox(width: scale.dp(14)),
                          EvTvButton.primary(
                            key: const Key('ev_tv_zone_save_btn'), icon: EvIcons.check, label: _isNew ? '添加' : '保存', onActivity: act,
                            onPressed: (!_submitting && _rule != null) ? _save : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
