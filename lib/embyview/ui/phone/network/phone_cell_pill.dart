import 'package:flutter/widgets.dart';

import '../../icons/ev_icons.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../player/phone_player_controls.dart';

/// Top-centered mobile-network reminder pill shown inside the phone landscape
/// player (`U6-cell-pill`).
///
/// Format: `移动网络 · <策略> · 约 N GB / 时 | 改` (or `流量未知`).
class PhoneCellPill extends StatelessWidget {
  const PhoneCellPill({
    super.key,
    required this.text,
    this.actionLabel = '改',
    this.onChangePolicy,
  });

  final String text;
  final String actionLabel;
  final VoidCallback? onChangePolicy;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return PhonePlayerGlass(
      key: const Key('phone_cell_pill'),
      height: 48,
      borderRadius: 24,
      color: const Color.fromRGBO(28, 28, 33, 0.70),
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const EvIcon(
            EvIcons.cell,
            size: 20,
            color: Color(0xFFF5F5F7),
            active: false,
            forcePaper: false,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PhoneText.body(
                theme,
                size: 15,
                weight: FontWeight.w500,
                color: const Color(0xFFF5F5F7),
                tabular: true,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 1,
            height: 18,
            color: const Color.fromRGBO(255, 255, 255, 0.25),
          ),
          Semantics(
            button: true,
            label: '更改移动网络播放设置',
            child: GestureDetector(
              key: const Key('phone_cell_pill_change'),
              behavior: HitTestBehavior.opaque,
              onTap: onChangePolicy,
              child: SizedBox(
                height: 48,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: Text(
                      actionLabel,
                      style: PhoneText.body(
                        theme,
                        size: 15,
                        weight: FontWeight.w600,
                        color: const Color(0xFF64D2FF),
                      ),
                    ),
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
