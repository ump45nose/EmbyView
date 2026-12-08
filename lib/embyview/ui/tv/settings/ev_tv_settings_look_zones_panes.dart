import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/settings_logic.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';

/// 2. Appearance & screensaver pane (`look`), aligned with `b12-settings-look-paper.png`.
class EvTvLookSettingsPane extends StatelessWidget {
  const EvTvLookSettingsPane({super.key, required this.logic, required this.prefs});

  final SettingsLogic logic;
  final LocalPreferences prefs;

  void _update(LocalPreferences Function(LocalPreferences) patch) => unawaited(logic.update(patch));

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Column(
      key: const Key('ev_tv_settings_pane_look'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '外观'),
        Padding(
          padding: EdgeInsets.only(bottom: scale.dp(26)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(left: scale.dp(6), bottom: scale.dp(12)),
                child: Text('主题', style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: theme.ink3),),
              ),
              Container(
                padding: EdgeInsets.all(scale.dp(18)),
                decoration: BoxDecoration(
                  color: theme.isPaper ? const Color(0xFFE7E4DA) : theme.fill, borderRadius: BorderRadius.circular(scale.dp(22)),
                  border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _ThemePreviewCard(
                        key: const Key('ev_tv_theme_cinema'), mode: ThemeMode.cinema, selected: prefs.theme == ThemeMode.cinema, title: '影院',
                        subtitle: '深色舞台、毛玻璃、整幅剧照铺满', onSelect: () => _update((p) => p.copyWith(theme: ThemeMode.cinema)),
                      ),
                    ), SizedBox(width: scale.dp(16)),
                    Expanded(
                      child: _ThemePreviewCard(
                        key: const Key('ev_tv_theme_paper'), mode: ThemeMode.paper, selected: prefs.theme == ThemeMode.paper, title: '纸面',
                        subtitle: '暖白纸面、衬线标题、简笔画图标', onSelect: () => _update((p) => p.copyWith(theme: ThemeMode.paper)),
                      ),
                    ), SizedBox(width: scale.dp(16)),
                    Expanded(
                      child: _ThemePreviewCard(
                        key: const Key('ev_tv_theme_auto'), mode: ThemeMode.automatic, selected: prefs.theme == ThemeMode.automatic, title: '昼夜自动',
                        subtitle: '早 7 点到晚 7 点用纸面，其余时间用影院', onSelect: () => _update((p) => p.copyWith(theme: ThemeMode.automatic)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        EvTvSettingsGroup(
          title: '顶栏导航',
          children: [
            EvTvSettingsRow(
              title: '导航样式', subtitle: '图标：平时只显示图标，当前页展开名称',
              trailing: EvTvSettingsSegmented<NavigationStyle>(
                value: prefs.navigation, onChanged: (v) => _update((p) => p.copyWith(navigation: v)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_nav_style_icon'), value: NavigationStyle.icon, label: '图标'),
                  EvTvSegmentOption(key: Key('ev_tv_nav_style_both'), value: NavigationStyle.iconAndText, label: '图标 + 文字'),
                  EvTvSegmentOption(key: Key('ev_tv_nav_style_text'), value: NavigationStyle.text, label: '文字'),
                ],
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '首页',
          children: [
            EvTvSettingsRow(
              title: '番剧、剧集两排的顺序', subtitle: '默认最近添加，新番和新剧一入库就排在最前',
              trailing: EvTvSettingsSegmented<ShelfSort>(
                value: prefs.seriesSort, onChanged: (v) => _update((p) => p.copyWith(seriesSort: v)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_home_sort_added'), value: ShelfSort.added, label: '最近添加'),
                  EvTvSegmentOption(key: Key('ev_tv_home_sort_score'), value: ShelfSort.score, label: '评分最高'),
                  EvTvSegmentOption(key: Key('ev_tv_home_sort_title'), value: ShelfSort.title, label: '标题'),
                ],
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '屏保',
          children: [
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_saver_enabled_toggle'), title: '启用片库屏保', subtitle: '无操作一段时间后轮播片库剧照与时钟', value: prefs.screensaverEnabled,
              onToggle: () => _update((p) => p.copyWith(screensaverEnabled: !p.screensaverEnabled)),
            ),
            EvTvSettingsRow(
              title: '屏保等待时间', subtitle: '修改后立即生效',
              trailing: EvTvSettingsSegmented<Duration>(
                value: prefs.screensaverDelay, onChanged: (d) => _update((p) => p.copyWith(screensaverDelay: d)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_saver_delay_1m'), value: Duration(minutes: 1), label: '1 分钟'),
                  EvTvSegmentOption(key: Key('ev_tv_saver_delay_3m'), value: Duration(minutes: 3), label: '3 分钟'),
                  EvTvSegmentOption(key: Key('ev_tv_saver_delay_5m'), value: Duration(minutes: 5), label: '5 分钟'),
                  EvTvSegmentOption(key: Key('ev_tv_saver_delay_10m'), value: Duration(minutes: 10), label: '10 分钟'),
                  EvTvSegmentOption(key: Key('ev_tv_saver_delay_15m'), value: Duration(minutes: 15), label: '15 分钟'),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemePreviewCard extends StatelessWidget {
  const _ThemePreviewCard({
    super.key, required this.mode, required this.selected, required this.title, required this.subtitle, required this.onSelect,
  });

  final ThemeMode mode;
  final bool selected;
  final String title, subtitle;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    final radius = BorderRadius.circular(scale.dp(18));
    return EvTvFocusable(
      kind: EvTvFocusKind.card, onActivity: act, onSelect: onSelect, semanticLabel: '$title主题${selected ? ' 已选' : ''}',
      builder: (_, focused) {
        final bg = focused ? tokens.focusBg : (theme.isPaper ? const Color(0xFFF3F1EA) : theme.fill2);
        final fg = focused ? tokens.focusFg : theme.ink;
        final sub = focused ? tokens.focusFg.withValues(alpha: 0.78) : theme.ink3;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out,
          decoration: BoxDecoration(
            color: bg, borderRadius: radius,
            border: Border.all(
              color: focused ? tokens.focusBg : (selected ? theme.ink : theme.line),
              width: selected || focused ? math.max(2.0, scale.dp(2.5)) : math.max(1.0, scale.dp(1)),
            ), boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(scale.dp(15)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: scale.dp(130), child: _swatch(scale)),
                Padding(
                  padding: EdgeInsets.fromLTRB(scale.dp(18), scale.dp(14), scale.dp(18), scale.dp(16)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: theme.bodyStyle(scale.type.label, fontWeight: FontWeight.w700, color: fg),
                      ), SizedBox(height: scale.dp(6)),
                      Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.bodyStyle(scale.type.aux, color: sub, height: 1.35),),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _swatch(EvTvScale scale) => switch (mode) {
    ThemeMode.cinema => DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xFF0B0B0D),
        gradient: RadialGradient(center: Alignment(0.8, -1.0), radius: 1.1, colors: [Color(0xFF3A4A63), Color(0xFF0B0B0D)]),
      ), child: _bars(scale, const Color.fromRGBO(255, 255, 255, 0.75), const Color.fromRGBO(255, 255, 255, 0.75)),
    ),
    ThemeMode.paper => DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFFFAF9F5), border: Border(bottom: BorderSide(color: Color(0xFFE8E6DC))),),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _bars(scale, const Color(0xFF141413), const Color(0xFFB5532F)),
          Positioned(
            right: scale.dp(16), bottom: scale.dp(12),
            child: EvIcon(EvIcons.navAnime, size: scale.dp(54), color: const Color(0xFF141413), accentColor: const Color(0xFFD97757), forcePaper: true,),
          ),
        ],
      ),
    ),
    ThemeMode.automatic => Stack(
      fit: StackFit.expand,
      children: [
        const Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ColoredBox(color: Color(0xFFFAF9F5))), Expanded(child: ColoredBox(color: Color(0xFF141413))),
          ],
        ),
        Center(child: EvIcon(EvIcons.clock, size: scale.dp(54), color: const Color(0xFFB5532F), accentColor: const Color(0xFFD97757), forcePaper: true,),),
      ],
    ),
  };

  Widget _bars(EvTvScale scale, Color bar, Color pill) => Padding(
    padding: EdgeInsets.fromLTRB(scale.dp(18), scale.dp(44), scale.dp(18), scale.dp(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FractionallySizedBox(
          widthFactor: 0.52, child: Container(height: scale.dp(11), decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(3)),),
        ), SizedBox(height: scale.dp(9)),
        FractionallySizedBox(
          widthFactor: 0.58,
          child: Container(
            height: scale.dp(7), decoration: BoxDecoration(color: bar.withValues(alpha: bar.a * 0.42), borderRadius: BorderRadius.circular(3),),
          ),
        ), SizedBox(height: scale.dp(10)),
        FractionallySizedBox(
          widthFactor: 0.28,
          child: Container(height: scale.dp(14), decoration: BoxDecoration(color: pill, borderRadius: BorderRadius.circular(999)),),
        ),
      ],
    ),
  );
}

/// 3. Zones management pane (`zones`).
class EvTvZonesSettingsPane extends StatelessWidget {
  const EvTvZonesSettingsPane({
    super.key, required this.zones, required this.tilesById, required this.facets, required this.onMoveZone, required this.onEditZone,
    required this.onAddZone, required this.onResetZones, this.addButtonFocusNode,
  });

  final List<ZonePreference> zones;
  final Map<String, ZoneTile> tilesById;
  final ZoneFacets? facets;
  final void Function(int index, int delta) onMoveZone;
  final ValueChanged<ZonePreference> onEditZone;
  final VoidCallback onAddZone, onResetZones;
  final FocusNode? addButtonFocusNode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    return Column(
      key: const Key('ev_tv_settings_pane_zones'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '分区'),
        EvTvSettingsGroup(
          title: '顶栏和首页「片库」里的入口，按这里的顺序排列',
          children: [
            if (zones.isEmpty) const EvTvSettingsRow(key: Key('ev_tv_zones_empty'), title: '暂无分区', subtitle: '点击下方「添加分区」新建，或恢复默认片库分区'),
            for (var i = 0; i < zones.length; i++)
              () {
                final z = zones[i], c = theme.zoneColor(z.colorSlot), tile = tilesById[z.id];
                final desc = evTvSettingsZoneRuleDesc(z, facets: facets);
                final subtitle = tile != null ? '$desc · ${tile.total} ${tile.unit}' : desc;
                return EvTvSettingsRow(
                  key: Key('ev_tv_zone_row_${z.id}'),
                  leading: Container(
                    width: scale.dp(52), height: scale.dp(52), alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(scale.dp(14))),
                    child: EvIcon(EvIcons.byKey(z.iconKey), size: scale.type.icon(scale.type.body), color: c, accentColor: c),
                  ), title: z.name, subtitle: subtitle,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (i > 0) ...[
                        EvTvButton.icon(
                          key: Key('ev_tv_zone_up_${z.id}'), icon: EvIcons.arrowUp, onActivity: act, onPressed: () => onMoveZone(i, -1),
                        ), SizedBox(width: scale.dp(8)),
                      ],
                      if (i < zones.length - 1) ...[
                        EvTvButton.icon(
                          key: Key('ev_tv_zone_down_${z.id}'), icon: EvIcons.arrowDown, onActivity: act, onPressed: () => onMoveZone(i, 1),
                        ), SizedBox(width: scale.dp(8)),
                      ],
                      EvTvButton.secondary(
                        key: Key('ev_tv_zone_edit_${z.id}'), icon: EvIcons.edit, label: '编辑', onActivity: act, onPressed: () => onEditZone(z),
                      ),
                    ],
                  ),
                );
              }(),
            EvTvSettingsActionRow(
              key: const Key('ev_tv_zone_add_btn'), focusNode: addButtonFocusNode, icon: EvIcons.plus, title: '添加分区', hint: '按类型、画质 / 音轨或片库筛选',
              onPressed: onAddZone,
            ),
          ],
        ),
        EvTvSettingsGroup(
          children: [
            EvTvSettingsRow(
              title: '恢复默认分区', subtitle: '回到服务器默认的片库入口顺序',
              trailing: EvTvButton.secondary(key: const Key('ev_tv_zone_reset_btn'), label: '恢复', onActivity: act, onPressed: onResetZones),
            ),
          ],
        ),
      ],
    );
  }
}
