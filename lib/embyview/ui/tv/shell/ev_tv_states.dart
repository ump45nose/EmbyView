import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/focus/ev_tv_keys.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_button.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_glass.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_shared.dart';
import 'package:moonfin/embyview/ui/tv/shell/ev_tv_nav.dart';

/// Non-blocking floating connection notice pill for `accounts.connectionNotices`.
class EvTvConnectionBanner extends StatefulWidget {
  const EvTvConnectionBanner({super.key, required this.event, this.onDismiss, this.autoDismissDuration = const Duration(seconds: 8)});
  final ConnectionNoticeEvent event;
  final VoidCallback? onDismiss;
  final Duration autoDismissDuration;

  static String formatMessage(ConnectionNoticeEvent e) => switch (e.kind) {
    ConnectionNoticeKind.switched => (e.fromLabel?.trim() ?? '').isNotEmpty && (e.toLabel?.trim() ?? '').isNotEmpty
        ? '${e.fromLabel!.trim()}连不上，已换到 ${e.toLabel!.trim()} 地址'
        : ((e.toLabel?.trim() ?? '').isNotEmpty ? '已换到 ${e.toLabel!.trim()} 地址' : '主地址连不上，已自动切换到备用地址'),
    ConnectionNoticeKind.offline => e.triedAddressCount > 0
        ? '连不上 ${e.serverName?.trim().isNotEmpty == true ? e.serverName!.trim() : 'Emby 服务器'}（已试 ${e.triedAddressCount} 个地址），正在重连…'
        : '连不上 ${e.serverName?.trim().isNotEmpty == true ? e.serverName!.trim() : 'Emby 服务器'}，正在重连…',
    ConnectionNoticeKind.recovered => '已重新连接服务器',
  };

  @override
  State<EvTvConnectionBanner> createState() => _EvTvConnectionBannerState();
}

class _EvTvConnectionBannerState extends State<EvTvConnectionBanner> {
  Timer? _timer;

  @override void initState() { super.initState(); _schedule(); }
  @override void didUpdateWidget(EvTvConnectionBanner old) { super.didUpdateWidget(old); if (!identical(old.event, widget.event)) _schedule(); }
  @override void dispose() { _timer?.cancel(); super.dispose(); }

  void _schedule() {
    _timer?.cancel(); _timer = null;
    if (widget.event.kind == ConnectionNoticeKind.offline) return;
    _timer = Timer(widget.event.kind == ConnectionNoticeKind.recovered ? const Duration(seconds: 4) : widget.autoDismissDuration,
        () { if (mounted) widget.onDismiss?.call(); });
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final dot = widget.event.kind == ConnectionNoticeKind.offline
        ? (theme.isPaper ? theme.brand : evTvWarnColor(theme))
        : evTvOkColor(theme);
    return IgnorePointer(child: Semantics(liveRegion: true, child: EvTvGlass(
      key: Key('ev_tv_connection_banner_${widget.event.kind.name}'), solid: true,
      borderRadius: BorderRadius.circular(999), padding: EdgeInsets.symmetric(horizontal: scale.dp(24), vertical: scale.dp(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: scale.dp(10), height: scale.dp(10), decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
        SizedBox(width: scale.dp(12)),
        Text(EvTvConnectionBanner.formatMessage(widget.event), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.bodyStyle(scale.auxFont(20), fontWeight: FontWeight.w600, color: theme.ink)),
      ]),
    )));
  }
}

Widget _centeredState(BuildContext context, {required Key key, required Widget icon, required String title, required String description, String? meta, required double maxW, required double titleDu, required Color descColor, List<Widget> actions = const []}) {
  final theme = EvTheme.of(context), scale = EvTvScale.of(context);
  return Center(child: Padding(padding: scale.safePadding, child: ConstrainedBox(
    constraints: BoxConstraints(maxWidth: scale.dp(maxW)),
    child: Column(key: key, mainAxisSize: MainAxisSize.min, children: [
      icon, SizedBox(height: scale.dp(24)),
      Text(title, textAlign: TextAlign.center, style: theme.displayStyle(scale.displayFont(titleDu), color: theme.ink)),
      SizedBox(height: scale.dp(12)),
      Text(description, textAlign: TextAlign.center, style: theme.bodyStyle(scale.bodyFont(23), color: descColor, height: 1.55)),
      if (meta != null && meta.isNotEmpty) ...[SizedBox(height: scale.dp(12)), Text(meta, textAlign: TextAlign.center, style: theme.bodyStyle(scale.auxFont(19), color: theme.ink3))],
      if (actions.isNotEmpty) ...[SizedBox(height: scale.dp(32)), Wrap(alignment: WrapAlignment.center, spacing: scale.dp(18), runSpacing: scale.dp(14), children: actions)],
    ]),
  )));
}

KeyEventResult _handleStateButtonKey(BuildContext context, KeyEvent event) {
  if (EvTvGamepadMapper.resolveEvent(event) == EvTvAction.up) {
    final scope = EvTvScope.maybeOf(context);
    if (scope != null) {
      scope.requestTopBarFocus();
      return KeyEventResult.handled;
    }
  }
  return KeyEventResult.ignored;
}

/// Centered TV error card matching Mac's `EvHomeStateCard.error`.
class EvTvErrorCard extends StatelessWidget {
  const EvTvErrorCard({
    super.key, required this.title, required this.description, this.meta, this.icon = EvIcons.nowifi,
    this.primaryActionLabel = '立即重试', this.primaryActionIcon = EvIcons.refresh, this.onPrimaryAction,
    this.secondaryActionLabel, this.secondaryActionIcon, this.onSecondaryAction, this.autofocusPrimary = true,
  });

  final String title, description, primaryActionLabel;
  final String? meta, secondaryActionLabel;
  final EvIconData icon;
  final EvIconData? primaryActionIcon, secondaryActionIcon;
  final VoidCallback? onPrimaryAction, onSecondaryAction;
  final bool autofocusPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return _centeredState(context, key: const Key('ev_tv_error_card'), maxW: 920, titleDu: 40, descColor: theme.ink2, title: title, description: description, meta: meta,
      icon: Container(width: scale.dp(108), height: scale.dp(108), alignment: Alignment.center,
        decoration: BoxDecoration(color: theme.fill, borderRadius: BorderRadius.circular(scale.dp(28)), border: Border.all(color: theme.line)),
        child: EvIcon(icon, size: scale.dp(52), color: theme.ink2)),
      actions: [
        if (onPrimaryAction != null) EvTvButton.primary(
          key: const Key('ev_tv_error_primary_btn'), icon: primaryActionIcon, label: primaryActionLabel,
          autofocus: autofocusPrimary, onPressed: onPrimaryAction, onActivity: act,
          onKeyEvent: (_, e) => _handleStateButtonKey(context, e),
        ),
        if (secondaryActionLabel != null && onSecondaryAction != null) EvTvButton.secondary(
          key: const Key('ev_tv_error_secondary_btn'), icon: secondaryActionIcon, label: secondaryActionLabel!,
          onPressed: onSecondaryAction, onActivity: act,
          onKeyEvent: (_, e) => _handleStateButtonKey(context, e),
        ),
      ],
    );
  }
}

/// Centered TV empty state for empty shelves, zones, or libraries.
class EvTvEmptyState extends StatelessWidget {
  const EvTvEmptyState({
    super.key, required this.title, required this.description, this.icon = EvIcons.illEmpty,
    this.actionLabel, this.actionIcon, this.onAction, this.autofocusAction = true,
  });

  final String title, description;
  final EvIconData icon;
  final String? actionLabel;
  final EvIconData? actionIcon;
  final VoidCallback? onAction;
  final bool autofocusAction;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return _centeredState(context, key: const Key('ev_tv_empty_state'), maxW: 860, titleDu: 36, descColor: theme.ink3, title: title, description: description,
      icon: EvIcon(icon, size: scale.dp(96), color: theme.ink2),
      actions: [if (actionLabel != null && onAction != null) EvTvButton.primary(
        key: const Key('ev_tv_empty_action_btn'), icon: actionIcon, label: actionLabel!,
        autofocus: autofocusAction, onPressed: onAction, onActivity: act,
        onKeyEvent: (_, e) => _handleStateButtonKey(context, e),
      )],
    );
  }
}
