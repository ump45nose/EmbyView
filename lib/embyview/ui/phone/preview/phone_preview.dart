import 'dart:async';
import 'dart:io' show File, Platform, exit;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../contracts/preferences.dart';
import '../../theme/ev_theme.dart';
import 'phone_browse_previews.dart';
import 'phone_more_previews.dart';
import 'phone_player_previews.dart';

/// Compile-time flag gating phone preview routes and fake fixture data.
/// When false (default in release builds), preview routes and fixtures are
/// tree-shaken out of the app binary.
const bool kEmbyViewPhonePreview = bool.fromEnvironment('EMBYVIEW_PHONE_PREVIEW');

/// Preview route path: `/embyview/phone-preview?page=<页>&state=<状态>&theme=paper|cinema`.
const String embyViewPhonePreviewPath = '/embyview/phone-preview';

typedef PhonePreviewBuilder = Widget Function(BuildContext context);

class PhonePreviewEntry {
  const PhonePreviewEntry({
    required this.page,
    required this.state,
    required this.builder,
    this.landscape = false,
  });

  final String page;
  final String state;
  final PhonePreviewBuilder builder;
  final bool landscape;
}

final Map<String, PhonePreviewEntry> _registry = <String, PhonePreviewEntry>{};
bool _builtinsEnsured = false;
void Function()? _builtinsRegistrar;

String _previewKey(String page, String state) => '$page/$state';

/// Registers a callback invoked lazily before preview lookup so feature packages
/// can register their preview states without polluting release builds.
void setPhonePreviewBuiltinsRegistrar(void Function() registrar) {
  _builtinsRegistrar = registrar;
}

void _ensureBuiltins() {
  if (_builtinsEnsured) return;
  _builtinsEnsured = true;
  if (kEmbyViewPhonePreview) {
    registerW12BrowsePreviews();
    registerW13MorePreviews();
    registerW31PlayerPreviews();
  }
  _builtinsRegistrar?.call();
}

/// Registers a preview builder for [page] and [state].
void registerPhonePreview(
  String page,
  String state,
  PhonePreviewBuilder builder, {
  bool landscape = false,
}) {
  _registry[_previewKey(page, state)] = PhonePreviewEntry(
    page: page,
    state: state,
    builder: builder,
    landscape: landscape,
  );
}

/// Looks up a registered preview entry.
PhonePreviewEntry? lookupPhonePreview(String page, String state) {
  _ensureBuiltins();
  return _registry[_previewKey(page, state)];
}

/// All currently registered `page/state` keys.
List<String> get registeredPhonePreviewKeys {
  _ensureBuiltins();
  return List.unmodifiable(_registry.keys);
}

/// Clears the registry (for unit tests).
void clearPhonePreviewRegistryForTesting() {
  _registry.clear();
  _builtinsEnsured = false;
}

/// Resolves an initial preview route from compile-time define or environment
/// variable when [kEmbyViewPhonePreview] is enabled.
String? resolveInitialPhonePreviewRoute() {
  if (!kEmbyViewPhonePreview) return null;
  const fromDefine = String.fromEnvironment('EMBYVIEW_PHONE_PREVIEW_ROUTE');
  if (fromDefine.isNotEmpty && fromDefine.startsWith(embyViewPhonePreviewPath)) {
    return fromDefine;
  }
  if (!kIsWeb) {
    final fromEnv = Platform.environment['EMBYVIEW_PREVIEW_ROUTE'];
    if (fromEnv != null && fromEnv.startsWith(embyViewPhonePreviewPath)) {
      return fromEnv;
    }
  }
  return null;
}

String? _resolveSnapshotOutputPath() {
  if (!kEmbyViewPhonePreview || kIsWeb) return null;
  final path = Platform.environment['EMBYVIEW_PREVIEW_SNAPSHOT'];
  if (path == null || path.trim().isEmpty) return null;
  return path.trim();
}

/// Builds the `/embyview/phone-preview` GoRoute (relative child under `/embyview`).
GoRoute buildPhonePreviewGoRoute() => GoRoute(
  path: 'phone-preview',
  builder: (context, state) {
    final qp = state.uri.queryParameters;
    return EvPhonePreviewPage(
      page: qp['page'] ?? 'home',
      stateName: qp['state'] ?? 'default',
      themeName: qp['theme'] ?? 'cinema',
    );
  },
);

/// Renders a registered phone preview state inside a 390×844 (or 844×390) frame.
/// When `EMBYVIEW_PHONE_PREVIEW=true` and `EMBYVIEW_PREVIEW_SNAPSHOT=<png>` is set,
/// waits for images to decode and frames to settle, writes a 2x PNG snapshot of
/// the phone frame, and exits cleanly.
class EvPhonePreviewPage extends StatefulWidget {
  const EvPhonePreviewPage({
    super.key,
    required this.page,
    required this.stateName,
    this.themeName = 'cinema',
  });

  final String page;
  final String stateName;
  final String themeName;

  @override
  State<EvPhonePreviewPage> createState() => _EvPhonePreviewPageState();
}

class _EvPhonePreviewPageState extends State<EvPhonePreviewPage> {
  final GlobalKey _boundaryKey = GlobalKey();
  bool _snapshotScheduled = false;

  @override
  void initState() {
    super.initState();
    if (kEmbyViewPhonePreview) {
      final snapshotPath = _resolveSnapshotOutputPath();
      if (snapshotPath != null && !_snapshotScheduled) {
        _snapshotScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(_captureAndExit(snapshotPath));
        });
      }
    }
  }

  void _collectImages(Element element, Set<ImageProvider<Object>> out) {
    final widget = element.widget;
    if (widget is Image) {
      out.add(widget.image);
    } else if (widget is DecoratedBox) {
      final dec = widget.decoration;
      if (dec is BoxDecoration && dec.image != null) {
        out.add(dec.image!.image);
      }
    }
    element.visitChildren((child) => _collectImages(child, out));
  }

  Future<void> _precacheVisibleImages() async {
    final ctx = _boundaryKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final providers = <ImageProvider<Object>>{};
    if (ctx is Element) {
      _collectImages(ctx, providers);
    }
    if (providers.isEmpty) return;
    await Future.wait([
      for (final provider in providers)
        precacheImage(provider, ctx)
            .timeout(const Duration(seconds: 5))
            .catchError((_) {}),
    ]);
  }

  Future<void> _waitFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) => completer.complete());
    WidgetsBinding.instance.scheduleFrame();
    return completer.future;
  }

  Future<void> _captureAndExit(String snapshotPath) async {
    try {
      await _waitFrame();
      await _precacheVisibleImages();
      await _waitFrame();
      await _precacheVisibleImages();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _waitFrame();

      final renderObject = _boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        exit(2);
      }
      final image = await renderObject.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        exit(3);
      }
      final file = File(snapshotPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      exit(0);
    } catch (_) {
      exit(4);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = lookupPhonePreview(widget.page, widget.stateName);
    final mode = widget.themeName == 'paper' ? ThemeMode.paper : ThemeMode.cinema;
    final frameWidth = entry?.landscape == true ? 844.0 : 390.0;
    final frameHeight = entry?.landscape == true ? 390.0 : 844.0;

    return EvThemeScope(
      themeMode: mode,
      child: Builder(
        builder: (context) {
          final theme = EvTheme.of(context);
          final Widget body;
          if (entry == null) {
            body = ColoredBox(
              color: theme.bg,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '未登记预览页：${widget.page}/${widget.stateName}',
                    style: theme.bodyStyle(16),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            );
          } else {
            body = entry.builder(context);
          }

          return ColoredBox(
            key: Key('ev_phone_preview_${widget.page}_${widget.stateName}'),
            color: theme.bg,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: RepaintBoundary(
                  key: _boundaryKey,
                  child: SizedBox(
                    width: frameWidth,
                    height: frameHeight,
                    child: ClipRect(
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          size: Size(frameWidth, frameHeight),
                          padding: EdgeInsets.zero,
                          viewPadding: EdgeInsets.zero,
                          viewInsets: EdgeInsets.zero,
                          textScaler: TextScaler.noScaling,
                        ),
                        child: body,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
