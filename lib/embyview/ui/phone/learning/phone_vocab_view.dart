import 'package:flutter/widgets.dart';

import '../../../contracts/services.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../learning/ev_vocab_page.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../shell/phone_shell.dart';

/// Full-screen pushed secondary page hosting the shared vocabulary notebook
/// (`生词本`) on phone with top-left back button and hidden top/bottom chrome.
class PhoneVocabView extends StatelessWidget {
  const PhoneVocabView({
    super.key,
    required this.services,
    this.onBack,
  });

  final EmbyViewServices services;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final backTop = topInset > 0 ? topInset + 8.0 : PhoneMetrics.topBarPaddingTop;

    return PhoneSystemUiRegion(
      child: ColoredBox(
        key: const Key('ev_phone_vocab_page'),
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: EdgeInsets.only(top: backTop + 44),
              child: EvVocabPage(
                learning: services.learning,
                preferences: () => services.preferences.current,
              ),
            ),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: backTop,
              child: EvIconButton(
                key: const Key('ev_phone_vocab_back'),
                icon: EvIcons.left,
                size: PhoneMetrics.iconBtnSize,
                iconSize: 22,
                semanticLabel: '返回',
                onPressed: onBack,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
