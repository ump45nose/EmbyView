import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/kit.dart';

const List<(Color, Color)> _kCinemaAvatarGradients = [
  (Color(0xFF7FA7FF), Color(0xFF5A6DF0)),
  (Color(0xFFFFB26B), Color(0xFFF26D7D)),
  (Color(0xFF4CD3B0), Color(0xFF3E97E8)),
  (Color(0xFFB7A6FF), Color(0xFFEC78AA)),
  (Color(0xFF63D094), Color(0xFF2FA196)),
  (Color(0xFFF3B48F), Color(0xFFD97757)),
];

const List<Color> _kPaperAvatarPalette = [
  Color(0xFFF0DFC6),
  Color(0xFFEED3C8),
  Color(0xFFD7E3D7),
  Color(0xFFD6E2EC),
  Color(0xFFE7DCEB),
  Color(0xFFEDE3D1),
];

/// Circular TV profile avatar matching `b13-profiles.png` in both themes:
/// server artwork first, falling back to a gradient initial circle in Cinema
/// and a warm pastel circle with line-art portrait in Paper.
class EvTvProfileAvatar extends StatefulWidget {
  const EvTvProfileAvatar({
    super.key,
    required this.designDiameter,
    required this.displayName,
    this.avatar,
    this.profileId,
    this.colorIndex = 0,
    this.focused = false,
    this.border,
  });

  final double designDiameter;
  final String displayName;
  final ArtworkRef? avatar;
  final String? profileId;
  final int colorIndex;
  final bool focused;
  final BoxBorder? border;

  @override
  State<EvTvProfileAvatar> createState() => _EvTvProfileAvatarState();
}

class _EvTvProfileAvatarState extends State<EvTvProfileAvatar> {
  String? _failedKey;

  @override
  void didUpdateWidget(EvTvProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatar?.cacheKey != widget.avatar?.cacheKey) {
      _failedKey = null;
    }
  }

  String _initialChar() {
    final trimmed = widget.displayName.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final tokens = EvTvTokens.of(context);
    final scale = EvTvScale.of(context);
    final d = scale.dp(widget.designDiameter);
    final idx = widget.colorIndex.abs();

    final Widget fallback;
    if (theme.isPaper) {
      final bg = _kPaperAvatarPalette[idx % _kPaperAvatarPalette.length];
      fallback = DecoratedBox(
        decoration: BoxDecoration(color: bg),
        child: Center(
          key: const Key('ev_tv_profile_avatar_paper_face'),
          child: EvIcon(
            EvIcons.faceFor(widget.profileId ?? 'sfw'),
            size: d * 0.56,
            color: const Color(0xFF141413),
            forcePaper: true,
          ),
        ),
      );
    } else {
      final pair = _kCinemaAvatarGradients[idx % _kCinemaAvatarGradients.length];
      final initialFont = widget.designDiameter >= 140
          ? scale.display(72)
          : (widget.designDiameter >= 100 ? scale.type.title : scale.type.label);
      fallback = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [pair.$1, pair.$2],
          ),
        ),
        child: Center(
          key: const Key('ev_tv_profile_avatar_initial'),
          child: Text(
            _initialChar(),
            maxLines: 1,
            softWrap: false,
            style: theme.displayStyle(
              initialFont,
              color: const Color(0xFFFFFFFF),
              height: 1.0,
            ),
          ),
        ),
      );
    }

    Widget inner = fallback;
    final avatar = widget.avatar;
    if (avatar != null && _failedKey != avatar.cacheKey) {
      final physW = scale.physicalWidthForDesign(widget.designDiameter);
      inner = Image(
        key: ValueKey('ev_tv_profile_img_${avatar.cacheKey}_$physW'),
        image: ResizeImage.resizeIfNeeded(physW, null, avatar.imageForWidth(physW)),
        width: d,
        height: d,
        fit: BoxFit.cover,
        gaplessPlayback: false,
        filterQuality: FilterQuality.medium,
        frameBuilder: (_, child, frame, sync) => (sync || frame != null) ? child : fallback,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _failedKey != avatar.cacheKey) {
              setState(() => _failedKey = avatar.cacheKey);
            }
          });
          return fallback;
        },
      );
    }

    return AnimatedContainer(
      duration: EvDurations.fast,
      curve: EvCurves.out,
      width: d,
      height: d,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: widget.focused ? tokens.focusRing(scale) : null,
      ),
      foregroundDecoration: widget.border != null
          ? BoxDecoration(shape: BoxShape.circle, border: widget.border)
          : null,
      child: ClipOval(child: SizedBox.expand(child: inner)),
    );
  }
}
