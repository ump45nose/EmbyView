import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../embyview.dart';

/// Stage 3 replaces this builder, not the route or session lifecycle.
class EvTvPlayerPlaceholder extends StatelessWidget {
  const EvTvPlayerPlaceholder({super.key, required this.session});
  final PlaybackSession session;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).maybePop(),
      const SingleActivator(LogicalKeyboardKey.goBack): () =>
          Navigator.of(context).maybePop(),
    },
    child: ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: [
          session.videoSurface(),
          Positioned(
            left: 24,
            top: 24,
            child: Material(
              color: const Color(0x99000000),
              child: IconButton(
                autofocus: true,
                tooltip: '返回',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
