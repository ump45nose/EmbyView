import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_scale.dart';
import 'package:moonfin/embyview/ui/tv/kit/ev_tv_tokens.dart';
import 'package:moonfin/embyview/ui/tv/player/ev_tv_player_controller.dart';

/// Minimal placeholder for the locked-screen capsule (fleshed out in W1.6).
class EvTvLockCapsule extends StatelessWidget {
  const EvTvLockCapsule({super.key, required this.controller});

  final EvTvPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final scale = EvTvScale.of(context);
    final tokens = EvTvTokens.of(context);
    return ValueListenableBuilder<EvTvPlayerSurface>(
      valueListenable: controller.surface,
      builder: (_, surface, _) {
        if (!surface.isLocked) return const SizedBox.shrink();
        return Positioned(
          key: const Key('ev_tv_lock_capsule'),
          top: scale.safeVertical,
          right: scale.safeHorizontal,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.glass,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: scale.dp(20),
                  vertical: scale.dp(10),
                ),
                child: Text(
                  '已锁定 · 连按两次返回解锁',
                  style: TextStyle(
                    fontSize: scale.type.aux,
                    color: tokens.ink,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
