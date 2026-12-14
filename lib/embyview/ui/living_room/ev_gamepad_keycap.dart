import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/host.dart';
import 'package:moonfin/embyview/ui/shell/ev_shortcuts_overlay.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Footnote shown at the bottom of the gamepad tab in [EvShortcutsOverlay].
const String evGamepadGuideFootnote =
    '第一次用手柄时自动打开这一页；之后在头像菜单和「设置 → 快捷键」里能再打开。';

/// Gamepad shortcut catalog aligned with `PAD` in `mockups/proto/proto.js`.
const List<EvShortcutGroup> evGamepadShortcutGroups = [
  EvShortcutGroup(
    title: '浏览',
    items: [
      EvShortcutEntry(keys: '十字键 或 左摇杆', label: '移动焦点'),
      EvShortcutEntry(keys: '×', label: '确认、打开'),
      EvShortcutEntry(keys: '○', label: '返回上一页、关掉弹层'),
      EvShortcutEntry(keys: '长按 ○', label: '回首页'),
      EvShortcutEntry(keys: '最左再按 ←', label: '打开左栏'),
      EvShortcutEntry(keys: 'L1 R1', label: '切换分区'),
      EvShortcutEntry(keys: '☰', label: '海报墙筛选'),
    ],
  ),
  EvShortcutGroup(
    title: '播放',
    items: [
      EvShortcutEntry(keys: '□', label: '播放 / 暂停'),
      EvShortcutEntry(keys: '← →', label: '后退 / 前进 10 秒'),
      EvShortcutEntry(keys: '× 或 ↓', label: '出控制栏'),
      EvShortcutEntry(keys: '○', label: '收起控制栏、退出播放'),
    ],
  ),
];

const Map<String, String> _xboxTokenMap = {
  '×': 'A',
  '○': 'B',
  '□': 'X',
  '△': 'Y',
  'L1': 'LB',
  'R1': 'RB',
};

const Set<String> _psFaceTokens = {'×', '○', '□', '△'};

const Set<String> _connectorTokens = {'或', '长按', '最左再按'};

/// Maps a canonical PS-style token to its display label for [profile].
String evGamepadTokenLabel(String token, EvGamepadProfile profile) =>
    profile == EvGamepadProfile.xbox ? (_xboxTokenMap[token] ?? token) : token;

/// Renders a single gamepad keycap: circular colored PlayStation shape cap for
/// `× ○ □ △` when [profile] is [EvGamepadProfile.ds5], or standard [EvKeycap]
/// for Xbox and shoulder/d-pad tokens.
class EvGamepadKeycap extends StatelessWidget {
  const EvGamepadKeycap(
    this.token, {
    super.key,
    this.profile = EvGamepadProfile.ds5,
  });

  final String token;
  final EvGamepadProfile profile;

  @override
  Widget build(BuildContext context) {
    if (profile == EvGamepadProfile.ds5 && _psFaceTokens.contains(token)) {
      return _PsFaceKeycap(symbol: token);
    }
    return EvKeycap(evGamepadTokenLabel(token, profile));
  }
}

/// Renders a sequence of gamepad keycaps and connector words (`或`, `长按`,
/// `最左再按`) matching `openKeys('ps' | 'xbox')` in `proto.js`.
class EvGamepadKeycapSequence extends StatelessWidget {
  const EvGamepadKeycapSequence(
    this.spec, {
    super.key,
    this.profile = EvGamepadProfile.ds5,
  });

  final String spec;
  final EvGamepadProfile profile;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final tokens = spec.split(' ').where((tok) => tok.isNotEmpty).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < tokens.length; i++) ...[
          if (i > 0) SizedBox(width: s.rem(0.3125)),
          if (_connectorTokens.contains(tokens[i]))
            Padding(
              padding: EdgeInsets.symmetric(horizontal: s.rem(0.125)),
              child: Text(
                tokens[i],
                maxLines: 1,
                softWrap: false,
                style: t.bodyStyle(s.font(0.875), color: t.ink3),
              ),
            )
          else
            EvGamepadKeycap(tokens[i], profile: profile),
        ],
      ],
    );
  }
}

class _PsFaceKeycap extends StatelessWidget {
  const _PsFaceKeycap({required this.symbol});

  final String symbol;

  Color _symbolColor(EvTheme t) => switch (symbol) {
    '×' => t.isPaper ? const Color(0xFF3B74C4) : const Color(0xFF7CB4FF),
    '○' => t.isPaper ? const Color(0xFFD44A54) : const Color(0xFFFF7A85),
    '□' => t.isPaper ? const Color(0xFFB55BA8) : const Color(0xFFE592DA),
    '△' => t.isPaper ? const Color(0xFF2E9B6E) : const Color(0xFF63E2AE),
    _ => t.ink,
  };

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context), s = EvScale.of(context);
    final size = s.rem(1.875);
    final bg = t.isPaper ? const Color(0xFFFFFFFF) : t.fill2;
    final borderColor = t.isPaper ? const Color(0xFFDEDBCF) : t.line;
    final symbolColor = _symbolColor(t);

    return Semantics(
      label: symbol,
      child: Container(
        key: Key('ev_ps_keycap_$symbol'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 1),
        ),
        alignment: Alignment.center,
        child: CustomPaint(
          size: Size.square(size * 0.48),
          painter: _PsGlyphPainter(symbol: symbol, color: symbolColor),
        ),
      ),
    );
  }
}

class _PsGlyphPainter extends CustomPainter {
  const _PsGlyphPainter({required this.symbol, required this.color});

  final String symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = (size.width * 0.17).clamp(1.6, 4.0);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final pad = stroke * 0.5;
    final w = size.width;
    final h = size.height;

    switch (symbol) {
      case '×':
        canvas.drawLine(Offset(pad, pad), Offset(w - pad, h - pad), paint);
        canvas.drawLine(Offset(w - pad, pad), Offset(pad, h - pad), paint);
      case '○':
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          (w / 2) - pad,
          paint,
        );
      case '□':
        canvas.drawRect(
          Rect.fromLTRB(pad, pad, w - pad, h - pad),
          paint,
        );
      case '△':
        final path = Path()
          ..moveTo(w / 2, pad)
          ..lineTo(w - pad, h - pad)
          ..lineTo(pad, h - pad)
          ..close();
        canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_PsGlyphPainter oldDelegate) =>
      oldDelegate.symbol != symbol || oldDelegate.color != color;
}
