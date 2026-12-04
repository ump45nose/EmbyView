import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';

typedef EvTvSettingsGuard = Future<bool> Function(Future<void> Function() action, {String? successNotice});

enum EvTvStatusTone { ok, warn, error }

String evTvSettingsTechLabel(TechFilter tech) => switch (tech) {
  TechFilter.uhd4k => '4K', TechFilter.dolbyVision => '杜比视界', TechFilter.hdr => 'HDR', TechFilter.surround51 => '5.1',
};

String evTvSettingsZoneRuleDesc(ZonePreference z, {ZoneFacets? facets}) => switch (z.rule) {
  LibraryZoneRule(:final libraryId) =>
    '片库「${facets?.libraries.where((o) => o.value == libraryId).firstOrNull?.label ?? (z.name.isNotEmpty ? z.name : libraryId)}」',
  GenreZoneRule(:final genreId) => '类型「${facets?.genres.where((o) => o.value == genreId).firstOrNull?.label ?? genreId}」',
  TechnologyZoneRule(:final technology) =>
    '画质 / 音轨「${facets?.technologies.where((o) => o.value == technology).firstOrNull?.label ?? evTvSettingsTechLabel(technology)}」',
};

String evTvSettingsFormatMicros(int micros, {bool trimZeroCents = false}) {
  final d = micros / 1000000.0;
  return trimZeroCents && micros % 1000000 == 0 ? '\$${d.toInt()}' : '\$${d.toStringAsFixed(2)}';
}

T evTvSettingsNearest<T extends num>(T value, List<T> presets) {
  var best = presets.first;
  var minDiff = (value - best).abs();
  for (final p in presets.skip(1)) {
    final d = (value - p).abs();
    if (d < minDiff) {
      best = p;
      minDiff = d;
    }
  }
  return best;
}

Widget evTvSettingsPaneTitle(EvTheme theme, EvTvScale scale, String text) => Padding(
  padding: EdgeInsets.only(bottom: scale.dp(24)), child: Text(text, style: theme.displayStyle(scale.type.title, color: theme.ink)),
);

Widget evTvSettingsValueText(EvTheme theme, EvTvScale scale, String text) =>
    Text(text, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.body, color: theme.ink3));

Widget evTvSettingsAvatar(BuildContext context, {AccountProfile? profile, double sizeDu = 64, int colorIndex = 0}) {
  final theme = EvTheme.of(context), scale = EvTvScale.of(context);
  final size = scale.dp(sizeDu);
  final name = profile?.displayName.trim() ?? '';
  final initial = name.isNotEmpty ? String.fromCharCode(name.runes.first).toUpperCase() : 'E';
  final bg = kEvTvAvatarPalette[colorIndex % kEvTvAvatarPalette.length];
  if (profile?.avatar != null) {
    return ClipOval(
      child: SizedBox(
        width: size, height: size,
        child: EvTvArtwork(
          plan: ArtworkPlan(layers: [ArtworkLayer(source: profile!.avatar!, fit: ArtworkFit.cover)], fallbackTitle: initial,), designWidth: sizeDu,
        ),
      ),
    );
  }
  return Container(
    width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
    child: Text(initial, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w700, color: const Color(0xFF141413), height: 1.0),),
  );
}

/// Grouped settings card mirroring `.group` + `.gbox` in tv4 (`b11` / `b12`).
class EvTvSettingsGroup extends StatelessWidget {
  const EvTvSettingsGroup({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final radius = BorderRadius.circular(scale.dp(20));
    final cardBg = theme.isPaper ? const Color(0xFFFFFFFF) : theme.fill;
    return Padding(
      padding: EdgeInsets.only(bottom: scale.dp(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null && title!.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(left: scale.dp(6), bottom: scale.dp(12)),
              child: Text(title!, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: theme.ink3),),
            ),
          Container(
            decoration: BoxDecoration(color: cardBg, borderRadius: radius, border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),),
            child: ClipRRect(
              borderRadius: radius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      SizedBox(height: math.max(1.0, scale.dp(1)), child: ColoredBox(color: theme.line),),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Static or composite settings row inside [EvTvSettingsGroup].
class EvTvSettingsRow extends StatelessWidget {
  const EvTvSettingsRow({super.key, this.leading, required this.title, this.subtitle, this.subtitleColor, this.trailing, this.bottom});

  final Widget? leading, trailing, bottom;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: scale.dp(26), vertical: scale.dp(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) ...[leading!, SizedBox(width: scale.dp(18))],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: theme.ink),),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      SizedBox(height: scale.dp(6)),
                      Text(subtitle!, style: theme.bodyStyle(scale.type.aux, color: subtitleColor ?? theme.ink3, height: 1.38)),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[SizedBox(width: scale.dp(20)), trailing!],
            ],
          ),
          if (bottom != null) ...[SizedBox(height: scale.dp(16)), bottom!],
        ],
      ),
    );
  }
}

/// Full-row focusable toggle switch inside [EvTvSettingsGroup].
class EvTvSettingsToggleRow extends StatelessWidget {
  const EvTvSettingsToggleRow({super.key, required this.title, this.subtitle, required this.value, required this.onToggle, this.focusNode});

  final String title;
  final String? subtitle;
  final bool value;
  final VoidCallback onToggle;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    final onTrack = theme.isPaper ? const Color(0xFF5F8A4E) : const Color(0xFF34C759);
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, enableScale: false, onActivity: act, onSelect: onToggle,
      semanticLabel: '$title ${value ? '已开启' : '已关闭'}',
      builder: (_, focused) {
        final fg = focused ? tokens.focusFg : theme.ink;
        final sub = focused ? tokens.focusFg.withValues(alpha: 0.78) : theme.ink3;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, padding: EdgeInsets.symmetric(horizontal: scale.dp(26), vertical: scale.dp(20)),
          decoration: BoxDecoration(color: focused ? tokens.focusBg : const Color(0x00000000), boxShadow: focused ? tokens.focusRing(scale) : null,),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg),),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      SizedBox(height: scale.dp(6)), Text(subtitle!, style: theme.bodyStyle(scale.type.aux, color: sub, height: 1.38)),
                    ],
                  ],
                ),
              ), SizedBox(width: scale.dp(20)),
              Container(
                width: scale.dp(66), height: scale.dp(38), padding: EdgeInsets.all(scale.dp(4)),
                decoration: BoxDecoration(
                  color: value ? onTrack : (focused ? fg.withValues(alpha: 0.24) : theme.fill2), borderRadius: BorderRadius.circular(999),
                ),
                child: AnimatedAlign(
                  duration: EvDurations.fast, curve: EvCurves.out, alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: scale.dp(30), height: scale.dp(30), decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Full-row focusable action row (e.g. `+ 添加地址`, `+ 添加分区`, `+ 添加账号`).
class EvTvSettingsActionRow extends StatelessWidget {
  const EvTvSettingsActionRow({super.key, required this.icon, required this.title, this.hint, this.onPressed, this.focusNode});

  final EvIconData icon;
  final String title;
  final String? hint;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return EvTvFocusable(
      kind: EvTvFocusKind.button, focusNode: focusNode, canRequestFocus: onPressed != null, enableScale: false, onActivity: act,
      onSelect: onPressed, semanticLabel: title,
      builder: (_, focused) {
        final fg = focused ? tokens.focusFg : theme.ink;
        final sub = focused ? tokens.focusFg.withValues(alpha: 0.78) : theme.ink3;
        return AnimatedContainer(
          duration: EvDurations.fast, curve: EvCurves.out, padding: EdgeInsets.symmetric(horizontal: scale.dp(26), vertical: scale.dp(20)),
          decoration: BoxDecoration(color: focused ? tokens.focusBg : const Color(0x00000000), boxShadow: focused ? tokens.focusRing(scale) : null,),
          child: Row(
            children: [
              EvIcon(icon, size: scale.dp(26), color: fg), SizedBox(width: scale.dp(14)),
              Text(title, style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg),),
              if (hint != null && hint!.isNotEmpty) ...[
                SizedBox(width: scale.dp(18)),
                Expanded(
                  child: Text(
                    hint!, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.bodyStyle(scale.type.aux, color: sub),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Horizontal segmented control for settings rows:
/// - `←` on inner items moves left; on the leftmost item it bubbles out to return to the sidebar.
/// - `→` on the rightmost item stops at the edge (`KeyEventResult.handled`).
class EvTvSettingsSegmented<T> extends StatefulWidget {
  const EvTvSettingsSegmented({super.key, required this.options, required this.value, required this.onChanged});

  final List<EvTvSegmentOption<T>> options;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  State<EvTvSettingsSegmented<T>> createState() => _EvTvSettingsSegmentedState<T>();
}

class _EvTvSettingsSegmentedState<T> extends State<EvTvSettingsSegmented<T>> {
  final List<FocusNode> _nodes = [];

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(EvTvSettingsSegmented<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.options.length != widget.options.length) _syncNodes();
  }

  void _syncNodes() {
    while (_nodes.length < widget.options.length) {
      _nodes.add(FocusNode(debugLabel: 'ev_tv_seg_${_nodes.length}'));
    }
    while (_nodes.length > widget.options.length) { _nodes.removeLast().dispose(); }
  }

  bool _move(int from, int delta) {
    var i = from + delta;
    while (i >= 0 && i < widget.options.length) {
      if (widget.options[i].enabled && _nodes[i].canRequestFocus) {
        _nodes[i].requestFocus();
        return true;
      }
      i += delta;
    }
    return false;
  }

  @override
  void dispose() {
    for (final n in _nodes) { n.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.options.isEmpty) return const SizedBox.shrink();
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return Container(
      padding: EdgeInsets.all(scale.dp(5)),
      decoration: BoxDecoration(
        color: theme.fill2, borderRadius: BorderRadius.circular(scale.dp(14)),
        border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < widget.options.length; i++) ...[
            if (i > 0) SizedBox(width: scale.dp(4)),
            () {
              final opt = widget.options[i];
              final selected = opt.value == widget.value;
              return EvTvFocusable(
                key: opt.key, kind: EvTvFocusKind.tab, focusNode: _nodes[i], canRequestFocus: opt.enabled, enableScale: false, onActivity: act,
                onSelect: opt.enabled ? () => widget.onChanged(opt.value) : null, semanticLabel: opt.label,
                onKeyEvent: (_, e) {
                  final a = EvTvGamepadMapper.resolveEvent(e, allowRepeat: true);
                  if (a == EvTvAction.left) { return _move(i, -1) ? KeyEventResult.handled : KeyEventResult.ignored; }
                  if (a == EvTvAction.right) {
                    _move(i, 1);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                builder: (_, focused) {
                  final bg = focused ? tokens.focusBg : (selected ? (theme.isPaper ? const Color(0xFFFFFFFF) : tokens.activeBg) : const Color(0x00000000));
                  final fg = focused ? tokens.focusFg : (selected ? theme.ink : theme.ink2);
                  return AnimatedContainer(
                    duration: EvDurations.fast, curve: EvCurves.out, constraints: BoxConstraints(minHeight: scale.dp(48)),
                    padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(8)),
                    decoration: BoxDecoration(
                      color: bg, borderRadius: BorderRadius.circular(scale.dp(10)), boxShadow: focused ? tokens.focusRing(scale) : null,
                    ),
                    child: Center(
                      child: Text(
                        opt.label, maxLines: 1, softWrap: false,
                        style: theme.bodyStyle(
                          scale.type.aux, fontWeight: (focused || selected) ? FontWeight.w600 : FontWeight.w500,
                          color: opt.enabled ? fg : fg.withValues(alpha: 0.45), height: 1.0,
                        ),
                      ),
                    ),
                  );
                },
              );
            }(),
          ],
        ],
      ),
    );
  }
}

/// Status dot + label indicator.
class EvTvSettingsStatusDot extends StatelessWidget {
  const EvTvSettingsStatusDot({super.key, required this.label, this.tone = EvTvStatusTone.ok});
  final String label;
  final EvTvStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final color = switch (tone) {
      EvTvStatusTone.ok => evTvOkColor(theme), EvTvStatusTone.warn => evTvWarnColor(theme), EvTvStatusTone.error => evTvErrorColor(theme),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: scale.dp(10), height: scale.dp(10), decoration: BoxDecoration(color: color, shape: BoxShape.circle),),
        SizedBox(width: scale.dp(8)),
        Text(label, maxLines: 1, softWrap: false, style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w600, color: theme.ink2),),
      ],
    );
  }
}

/// Progress meter bar for AI usage.
Widget evTvSettingsMeterBar(EvTheme theme, EvTvScale scale, {required double progress, bool exceeded = false}) {
  final fill = exceeded ? evTvErrorColor(theme) : (theme.isPaper ? EvTvTokens.paper.accent : theme.brand);
  return ClipRRect(
    borderRadius: BorderRadius.circular(999),
    child: SizedBox(
      height: scale.dp(10),
      child: ColoredBox(
        color: theme.fill2,
        child: Align(
          alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: progress.clamp(0.0, 1.0), child: ColoredBox(color: fill),),
        ),
      ),
    ),
  );
}

/// Ordered language priority editor with remote-friendly up/down/remove buttons and focus recovery.
class EvTvSettingsLanguageEditor extends StatefulWidget {
  const EvTvSettingsLanguageEditor({
    super.key, required this.keyPrefix, required this.languages, required this.options, required this.labelFor, required this.allowEmpty,
    required this.onChanged,
  });

  final String keyPrefix;
  final List<String> languages;
  final List<LanguageOption> options;
  final String Function(String code) labelFor;
  final bool allowEmpty;
  final ValueChanged<List<String>> onChanged;

  @override
  State<EvTvSettingsLanguageEditor> createState() => _EvTvSettingsLanguageEditorState();
}

class _EvTvSettingsLanguageEditorState extends State<EvTvSettingsLanguageEditor> {
  final FocusNode _editorFocus = FocusNode(debugLabel: 'ev_tv_lang_editor');

  @override
  void dispose() { _editorFocus.dispose(); super.dispose(); }

  void _recoverFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editorFocus.hasFocus) return;
      _editorFocus.traversalDescendants.where((n) => n.canRequestFocus).firstOrNull?.requestFocus();
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (index < 0 || index >= widget.languages.length || target < 0 || target >= widget.languages.length) return;
    final next = [...widget.languages];
    next.insert(target, next.removeAt(index));
    widget.onChanged(List.unmodifiable(next));
    _recoverFocus();
  }

  void _remove(int index) {
    if (index < 0 || index >= widget.languages.length) return;
    if (!widget.allowEmpty && widget.languages.length <= 1) return;
    final next = [...widget.languages]..removeAt(index);
    widget.onChanged(List.unmodifiable(next));
    _recoverFocus();
  }

  void _add(String code) {
    if (widget.languages.contains(code)) return;
    widget.onChanged(List.unmodifiable([...widget.languages, code]));
    _recoverFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    final remaining = [
      for (final o in widget.options)
        if (!widget.languages.contains(o.code)) o,
    ];
    final canRemove = widget.allowEmpty || widget.languages.length > 1;
    return Focus(
      focusNode: _editorFocus, skipTraversal: true, canRequestFocus: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.languages.isNotEmpty) ...[
            Container(
              decoration: BoxDecoration(
                color: theme.isPaper ? const Color(0xFFF5F3EC) : theme.fill2, borderRadius: BorderRadius.circular(scale.dp(16)),
                border: Border.all(color: theme.line, width: math.max(1.0, scale.dp(1))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.languages.length; i++)
                    () {
                      final code = widget.languages[i];
                      return Column(
                        key: Key('${widget.keyPrefix}_item_$code'), mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i > 0)
                            SizedBox(height: math.max(1.0, scale.dp(1)), child: ColoredBox(color: theme.line),),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: scale.dp(18), vertical: scale.dp(12)),
                            child: Row(
                              children: [
                                Container(
                                  width: scale.dp(36), height: scale.dp(36), alignment: Alignment.center,
                                  decoration: BoxDecoration(color: theme.fill, shape: BoxShape.circle),
                                  child: Text(
                                    '${i + 1}', style: theme.bodyStyle(scale.type.aux, fontWeight: FontWeight.w700, color: theme.ink2),
                                  ),
                                ), SizedBox(width: scale.dp(14)),
                                Expanded(
                                  child: Text(
                                    widget.labelFor(code), style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w500, color: theme.ink),
                                  ),
                                ),
                                if (i > 0) ...[
                                  EvTvButton.icon(
                                    key: Key('${widget.keyPrefix}_up_$code'), icon: EvIcons.arrowUp, onActivity: act, onPressed: () => _move(i, -1),
                                  ), SizedBox(width: scale.dp(8)),
                                ],
                                if (i < widget.languages.length - 1) ...[
                                  EvTvButton.icon(
                                    key: Key('${widget.keyPrefix}_down_$code'), icon: EvIcons.arrowDown, onActivity: act,
                                    onPressed: () => _move(i, 1),
                                  ), SizedBox(width: scale.dp(8)),
                                ],
                                if (canRemove)
                                  EvTvButton.icon(
                                    key: Key('${widget.keyPrefix}_remove_$code'), icon: EvIcons.x, onActivity: act, onPressed: () => _remove(i),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }(),
                ],
              ),
            ),
            if (remaining.isNotEmpty) SizedBox(height: scale.dp(14)),
          ],
          if (remaining.isNotEmpty || (widget.allowEmpty && widget.languages.isEmpty))
            Wrap(
              spacing: scale.dp(10), runSpacing: scale.dp(10),
              children: [
                if (widget.allowEmpty && widget.languages.isEmpty)
                  EvTvPill(
                    key: Key('${widget.keyPrefix}_default'), label: '跟随影片默认', selected: true, onActivity: act,
                    onPressed: () => widget.onChanged(const []),
                  ),
                for (final opt in remaining)
                  EvTvPill(
                    key: Key('${widget.keyPrefix}_add_${opt.code}'), label: widget.languages.isEmpty ? opt.label : '+ ${opt.label}',
                    onActivity: act, onPressed: () => _add(opt.code),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Reusable keychain secret row with inline obscure input and focus restoration.
class EvTvSettingsSecretRow extends StatefulWidget {
  const EvTvSettingsSecretRow({
    super.key, required this.keyPrefix, required this.title, required this.subtitle, required this.kind, required this.configured,
    required this.voice, required this.onSave, this.loading = false,
  });

  final String keyPrefix, title, subtitle;
  final SecretKind kind;
  final bool configured, loading;
  final VoiceInput? voice;
  final Future<bool> Function(SecretKind kind, String? value) onSave;

  @override
  State<EvTvSettingsSecretRow> createState() => _EvTvSettingsSecretRowState();
}

class _EvTvSettingsSecretRowState extends State<EvTvSettingsSecretRow> {
  final _ctrl = TextEditingController();
  final _triggerNode = FocusNode(debugLabel: 'ev_tv_secret_trigger');
  final _inputNode = FocusNode(debugLabel: 'ev_tv_secret_input');
  bool _editing = false, _busy = false;

  void _openEdit() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _inputNode.canRequestFocus) _inputNode.requestFocus(); });
  }

  void _closeEdit() {
    setState(() {
      _editing = false;
      _ctrl.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _triggerNode.canRequestFocus) _triggerNode.requestFocus(); });
  }

  Future<void> _submit({bool clear = false}) async {
    if (_busy) return;
    final val = clear ? null : _ctrl.text.trim();
    if (!clear && (val == null || val.isEmpty)) return;
    setState(() => _busy = true);
    final ok = await widget.onSave(widget.kind, val);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _closeEdit();
  }

  @override
  void dispose() {
    _ctrl.dispose(); _triggerNode.dispose(); _inputNode.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final statusLabel = widget.loading ? '检测中' : (widget.configured ? '已配置' : '未配置');
    final tone = widget.configured && !widget.loading ? EvTvStatusTone.ok : EvTvStatusTone.warn;
    return EvTvSettingsRow(
      title: widget.title, subtitle: widget.subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EvTvSettingsStatusDot(key: Key('${widget.keyPrefix}_status'), label: statusLabel, tone: tone), SizedBox(width: scale.dp(16)),
          EvTvButton.secondary(
            key: Key('${widget.keyPrefix}_edit_btn'), focusNode: _triggerNode, label: _editing ? '收起' : (widget.configured ? '更新' : '填写'),
            onActivity: act, onPressed: (widget.loading || _busy) ? null : (_editing ? _closeEdit : _openEdit),
          ),
        ],
      ), bottom: _editing
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                EvTvVoiceTextField(
                  key: Key(widget.keyPrefix), focusNode: _inputNode, voice: widget.voice, controller: _ctrl, obscureText: true,
                  hintText: widget.configured ? '已加密保存（输入新密钥以替换）' : '输入密钥（仅存本机钥匙串）', onActivity: act,
                ), SizedBox(height: scale.dp(14)),
                Wrap(
                  spacing: scale.dp(12), runSpacing: scale.dp(10),
                  children: [
                    EvTvButton.primary(
                      key: Key('${widget.keyPrefix}_save_btn'), icon: EvIcons.check, label: '保存', onActivity: act,
                      onPressed: _busy ? null : () => unawaited(_submit()),
                    ),
                    if (widget.configured)
                      EvTvButton.secondary(
                        key: Key('${widget.keyPrefix}_clear_btn'), icon: EvIcons.x, label: '清除', onActivity: act,
                        onPressed: _busy ? null : () => unawaited(_submit(clear: true)),
                      ),
                    EvTvButton.secondary(
                      key: Key('${widget.keyPrefix}_cancel_btn'), label: '取消', onActivity: act, onPressed: _busy ? null : _closeEdit,
                    ),
                  ],
                ),
              ],
            )
          : null,
    );
  }
}
