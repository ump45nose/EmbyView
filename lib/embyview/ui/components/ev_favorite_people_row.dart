import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../contracts/media.dart';
import '../../logic/person/person_name.dart';
import '../icons/ev_icons.dart';
import '../theme/ev_motion.dart';
import '../theme/ev_primitives.dart';
import '../theme/ev_scale.dart';
import '../theme/ev_theme.dart';
import 'ev_stagger_rise.dart';

/// Sizes of the favorite people row for one size class. The row has a fixed
/// height so the poster grid below it knows where it starts.
@immutable
class EvFavoritePeopleMetrics {
  const EvFavoritePeopleMetrics._({
    required this.avatar,
    required this.gap,
    required this.nameGap,
    required this.fontSize,
    required this.lineHeight,
    required this.paddingTop,
    required this.paddingBottom,
    required this.fade,
    required this.lines,
  });

  factory EvFavoritePeopleMetrics.of(
    BuildContext context, {
    List<PersonCredit> people = const [],
  }) {
    final s = EvScale.of(context);
    double pick(double desk, double big, double phone) =>
        s.rem(s.isPhone ? phone : (s.isBig ? big : desk));
    final fontSize = s.font(s.isBig ? 0.8125 : 0.875);
    return EvFavoritePeopleMetrics._(
      avatar: pick(6.0, 5.0, 5.0),
      gap: pick(1.25, 0.875, 0.75),
      nameGap: pick(0.625, 0.5, 0.5),
      fontSize: fontSize,
      lineHeight: (MediaQuery.textScalerOf(context).scale(fontSize) * 1.3)
          .ceilToDouble(),
      // On the big screen this leaves room for the focus ring.
      paddingTop: pick(0.5, 0.75, 0.0),
      paddingBottom: pick(2.0, 2.0, 1.75),
      fade: pick(3.0, 3.0, 1.5),
      lines:
          people.isEmpty || people.any((p) => personNameLines(p.name).length > 1)
          ? 2
          : 1,
    );
  }

  final double avatar, gap, nameGap, fontSize, lineHeight;
  final double paddingTop, paddingBottom, fade;
  final int lines;

  double get itemExtent => avatar + gap;
  double get height =>
      paddingTop + avatar + nameGap + lineHeight * lines + paddingBottom;
}

/// Favorite actors and directors above the favorites wall: round portraits
/// with names, scrolling sideways and fading out at the right content edge.
class EvFavoritePeopleRow extends StatefulWidget {
  const EvFavoritePeopleRow({
    super.key,
    required this.people,
    this.loading = false,
    this.onOpen,
  });

  final List<PersonCredit> people;

  /// Shows round placeholders while there is nobody to show yet.
  final bool loading;
  final ValueChanged<PersonCredit>? onOpen;

  @override
  State<EvFavoritePeopleRow> createState() => _EvFavoritePeopleRowState();
}

class _EvFavoritePeopleRowState extends State<EvFavoritePeopleRow> {
  final ScrollController _controller = ScrollController();
  final Map<String, FocusNode> _nodes = {};
  final Set<String> _risen = {};

  FocusNode _nodeFor(String id) => _nodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'ev_favorite_person_$id'),
  );

  @override
  void didUpdateWidget(EvFavoritePeopleRow old) {
    super.didUpdateWidget(old);
    if (identical(old.people, widget.people)) return;
    final ids = {for (final p in widget.people) p.id};
    final gone = _nodes.keys.where((id) => !ids.contains(id)).toList();
    if (gone.isEmpty) return;
    final focused = gone.where((id) => _nodes[id]!.hasFocus).firstOrNull;
    if (focused != null && widget.people.isNotEmpty) {
      // The person under the remote was just removed; stay in the row.
      final index = old.people.indexWhere((p) => p.id == focused);
      final next = widget
          .people[index.clamp(0, widget.people.length - 1)]
          .id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nodes[next]?.requestFocus();
      });
    }
    final removed = [for (final id in gone) _nodes.remove(id)!];
    _risen.removeAll(gone);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in removed) {
        node.dispose();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _ensureVisible(int index, EvFavoritePeopleMetrics m) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    if (!pos.hasContentDimensions) return;
    final left = index * m.itemExtent;
    final right = left + m.itemExtent;
    final gutter = EvScale.of(context).gutter;
    double? target;
    if (left < pos.pixels) {
      target = left;
    } else if (gutter + right + m.fade > pos.pixels + pos.viewportDimension) {
      target = gutter + right + m.fade - pos.viewportDimension;
    }
    if (target == null) return;
    target = target.clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() <= 0.5) return;
    _controller.animateTo(
      target,
      duration: EvDurations.normal,
      curve: EvCurves.out,
    );
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.people;
    final m = EvFavoritePeopleMetrics.of(context, people: people);
    final placeholder = people.isEmpty && widget.loading;
    final list = ListView.builder(
      key: const Key('ev_favorite_people_list'),
      controller: _controller,
      scrollDirection: Axis.horizontal,
      physics: placeholder ? const NeverScrollableScrollPhysics() : null,
      itemExtent: m.itemExtent,
      padding: EdgeInsets.fromLTRB(
        EvScale.of(context).gutter - m.gap / 2,
        m.paddingTop,
        m.fade - m.gap / 2,
        0,
      ),
      itemCount: placeholder ? 12 : people.length,
      itemBuilder: (_, i) {
        if (placeholder) return _PersonPlaceholder(metrics: m);
        final person = people[i];
        return EvStaggerRise(
          key: ValueKey('ev_favorite_person_rise_${person.id}'),
          index: math.min(i, 16),
          enabled: !_risen.contains(person.id),
          baseDelay: Duration.zero,
          stepDelay: const Duration(milliseconds: 24),
          onComplete: () => _risen.add(person.id),
          child: _FavoritePersonTile(
            key: Key('ev_favorite_person_${person.id}'),
            person: person,
            metrics: m,
            focusNode: _nodeFor(person.id),
            onFocused: () => _ensureVisible(i, m),
            onTap: widget.onOpen == null ? null : () => widget.onOpen!(person),
          ),
        );
      },
    );
    return SizedBox(
      height: m.height,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          stops: [
            0.0,
            bounds.width <= 0
                ? 1.0
                : (1.0 - m.fade / bounds.width).clamp(0.0, 1.0),
            1.0,
          ],
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
        ).createShader(bounds),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: list,
        ),
      ),
    );
  }
}

class _PersonPlaceholder extends StatelessWidget {
  const _PersonPlaceholder({required this.metrics});
  final EvFavoritePeopleMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), m = metrics;
    return Column(
      children: [
        Container(
          width: m.avatar,
          height: m.avatar,
          decoration: BoxDecoration(shape: BoxShape.circle, color: t.fill2),
        ),
        SizedBox(height: m.nameGap + m.lineHeight * 0.15),
        Container(
          width: m.avatar * 0.7,
          height: m.lineHeight * 0.7,
          decoration: BoxDecoration(
            color: t.fill2,
            borderRadius: BorderRadius.circular(m.lineHeight * 0.35),
          ),
        ),
      ],
    );
  }
}

class _FavoritePersonTile extends StatefulWidget {
  const _FavoritePersonTile({
    super.key,
    required this.person,
    required this.metrics,
    required this.focusNode,
    required this.onFocused,
    this.onTap,
  });

  final PersonCredit person;
  final EvFavoritePeopleMetrics metrics;
  final FocusNode focusNode;
  final VoidCallback onFocused;
  final VoidCallback? onTap;

  @override
  State<_FavoritePersonTile> createState() => _FavoritePersonTileState();
}

class _FavoritePersonTileState extends State<_FavoritePersonTile> {
  bool _hovered = false, _focused = false, _failed = false;

  @override
  void didUpdateWidget(_FavoritePersonTile old) {
    super.didUpdateWidget(old);
    if (old.person.avatar?.cacheKey != widget.person.avatar?.cacheKey) {
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final p = widget.person, m = widget.metrics;
    final hasAvatar = p.avatar != null && !_failed;
    final placeholder = EvIcon(
      EvIcons.person,
      size: m.avatar * 0.42,
      color: t.ink4,
    );
    final nameStyle = t
        .bodyStyle(
          m.fontSize,
          fontWeight: _focused ? FontWeight.w600 : FontWeight.w500,
          color: t.ink,
          height: 1.3,
        )
        .copyWith(
          decoration: _hovered ? TextDecoration.underline : TextDecoration.none,
          decorationColor: t.ink4,
        );

    return Semantics(
      button: widget.onTap != null,
      label: p.name,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: Focus(
        focusNode: widget.focusNode,
        canRequestFocus: widget.onTap != null,
        onFocusChange: (v) {
          setState(() => _focused = v);
          if (v) widget.onFocused();
        },
        onKeyEvent: (_, event) {
          if (widget.onTap == null || !evIsActivateKey(event)) {
            return KeyEventResult.ignored;
          }
          widget.onTap!();
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Column(
              children: [
                AnimatedScale(
                  scale: _hovered || _focused ? 1.06 : 1.0,
                  duration: EvDurations.normal,
                  curve: EvCurves.spring,
                  child: Container(
                    width: m.avatar,
                    height: m.avatar,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: t.isPaper ? const Color(0xFFF0EEE6) : t.fill2,
                      boxShadow: _focused
                          ? [
                              BoxShadow(
                                color: t.indBg,
                                spreadRadius: s.rem(0.375),
                              ),
                              BoxShadow(
                                color: t.bg,
                                spreadRadius: s.rem(0.1875),
                              ),
                            ]
                          : null,
                    ),
                    foregroundDecoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: t.isPaper ? const Color(0xFFE8E6DC) : t.line,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: hasAvatar
                        ? ClipOval(
                            child: Image(
                              image: p.avatar!.image,
                              width: m.avatar,
                              height: m.avatar,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                              errorBuilder: (_, _, _) {
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && !_failed) {
                                    setState(() => _failed = true);
                                  }
                                });
                                return placeholder;
                              },
                            ),
                          )
                        : placeholder,
                  ),
                ),
                SizedBox(height: m.nameGap),
                // A name is shrunk rather than cut when a line is too wide.
                for (final line in personNameLines(p.name))
                  SizedBox(
                    width: m.itemExtent - m.gap * 0.25,
                    height: m.lineHeight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(line, maxLines: 1, style: nameStyle),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
