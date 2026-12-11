import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform, exit, stderr, stdout;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/focus/focus.dart';
import 'package:moonfin/embyview/ui/gallery/ev_component_gallery_page.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:window_manager/window_manager.dart';

/// Debug launch configuration for the component gallery (never exposed in the
/// normal app UI).
///
/// Activated via `--dart-define=EV_GALLERY=true` (or `EV_GALLERY=1` in
/// non-release builds). Optional overrides:
/// - `EV_THEME`: `cinema` | `paper`
/// - `EV_SIZE_CLASS`: `desk` | `big`
/// - `EV_WINDOW_SIZE`: `<width>x<height>` (e.g. `1440x900`, `1920x1080`)
/// - `EV_GALLERY_VIEW`: `gallery` | `settings_look` | `focus_button` | `focus_fence`
/// - `EV_SNAPSHOT`: output PNG path; when set, captures every scroll page of the
///   view via [RepaintBoundary.toImage] at logical size × devicePixelRatio,
///   audits all [RenderParagraph] font sizes, emits JSON metadata to stdout, and exits.
class EvGalleryLaunchConfig {
  const EvGalleryLaunchConfig({
    required this.enabled,
    required this.themeMode,
    required this.sizeClass,
    required this.view,
    this.windowSize,
    this.snapshotPath,
  });

  final bool enabled;
  final ThemeMode themeMode;
  final EvSizeClass sizeClass;
  final String view;
  final Size? windowSize;
  final String? snapshotPath;

  static const bool _defineEnabled = bool.fromEnvironment('EV_GALLERY');
  static const String _defineTheme = String.fromEnvironment('EV_THEME');
  static const String _defineSize = String.fromEnvironment('EV_SIZE_CLASS');
  static const String _defineWindow = String.fromEnvironment('EV_WINDOW_SIZE');
  static const String _defineView = String.fromEnvironment('EV_GALLERY_VIEW');
  static const String _defineSnapshot = String.fromEnvironment('EV_SNAPSHOT');

  static String _read(String defineVal, String envKey) {
    if (defineVal.isNotEmpty) return defineVal.trim();
    if (!kIsWeb && (!kReleaseMode || _defineEnabled)) {
      return Platform.environment[envKey]?.trim() ?? '';
    }
    return '';
  }

  static bool get isEnabled {
    if (_defineEnabled) return true;
    if (!kIsWeb && !kReleaseMode) {
      final raw = Platform.environment['EV_GALLERY']?.trim().toLowerCase();
      return raw == '1' || raw == 'true';
    }
    return false;
  }

  static EvGalleryLaunchConfig fromEnvironment() {
    final themeRaw = _read(_defineTheme, 'EV_THEME').toLowerCase();
    final sizeRaw = _read(_defineSize, 'EV_SIZE_CLASS').toLowerCase();
    final viewRaw = _read(_defineView, 'EV_GALLERY_VIEW').toLowerCase();
    final winRaw = _read(_defineWindow, 'EV_WINDOW_SIZE').toLowerCase();
    final snapshotRaw = _read(_defineSnapshot, 'EV_SNAPSHOT');

    final theme = switch (themeRaw) {
      'paper' || 'anthropic' => ThemeMode.paper,
      _ => ThemeMode.cinema,
    };
    final sizeClass = switch (sizeRaw) {
      'big' => EvSizeClass.big,
      _ => EvSizeClass.desk,
    };

    Size? windowSize;
    final parts = winRaw.split('x');
    if (parts.length == 2) {
      final w = double.tryParse(parts[0]);
      final h = double.tryParse(parts[1]);
      if (w != null && h != null && w > 200 && h > 200) {
        windowSize = Size(w, h);
      }
    }

    return EvGalleryLaunchConfig(
      enabled: isEnabled,
      themeMode: theme,
      sizeClass: sizeClass,
      view: viewRaw.isEmpty ? 'gallery' : viewRaw,
      windowSize: windowSize,
      snapshotPath: snapshotRaw.isEmpty ? null : snapshotRaw,
    );
  }
}

/// Standalone host mounting either [EvComponentGalleryPage] or the Appearance
/// settings pane (`EV_GALLERY_VIEW=settings_look`) with live theme and size
/// class switching for visual verification and in-app PNG snapshots.
class EvGalleryHost extends StatefulWidget {
  const EvGalleryHost({super.key, required this.config});

  final EvGalleryLaunchConfig config;

  @override
  State<EvGalleryHost> createState() => _EvGalleryHostState();
}

class _EvGalleryHostState extends State<EvGalleryHost> {
  final GlobalKey _boundaryKey = GlobalKey();
  final ScrollController _scrollController = ScrollController();
  bool _snapshotStarted = false;
  VoidCallback? _prepareFocusSnapshot;

  late LocalPreferences _prefs = LocalPreferences(
    theme: widget.config.themeMode,
    uiSize: widget.config.sizeClass.toPreference(),
  );

  @override
  void initState() {
    super.initState();
    final targetSize = widget.config.windowSize;
    if (targetSize != null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS) {
      unawaited(_applyMacWindowSize(targetSize));
    }
    if (widget.config.snapshotPath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_captureAndExit(widget.config.snapshotPath!));
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _applyMacWindowSize(Size size) async {
    try {
      await windowManager.setSize(size);
      await windowManager.center();
      if (widget.config.view == 'focus_button' ||
          widget.config.view == 'focus_fence') {
        await windowManager.show();
        await windowManager.focus();
      }
    } catch (_) {}
  }

  Future<RenderRepaintBoundary?> _waitForBoundary() async {
    RenderRepaintBoundary? boundary;
    for (var i = 0; i < 12; i++) {
      if (!mounted) return null;
      boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null && !boundary.debugNeedsPaint && boundary.hasSize) {
        return boundary;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return null;
      await SchedulerBinding.instance.endOfFrame;
    }
    return boundary;
  }

  /// Recursively walks every [RenderParagraph] under [root] (including nested
  /// [TextSpan] children) to collect the smallest rendered font size and any
  /// entries below 28 logical px.
  ({double? minSize, String? minText, List<Map<String, Object?>> below28})
  _auditParagraphFonts(RenderObject root) {
    double? minSize;
    String? minText;
    final below28 = <Map<String, Object?>>[];
    final seenBelow = <String>{};

    void record(double size, String raw) {
      final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) return;
      final rounded = double.parse(size.toStringAsFixed(2));
      if (minSize == null || rounded < minSize!) {
        minSize = rounded;
        minText = text.length > 60 ? '${text.substring(0, 60)}…' : text;
      }
      if (size < 27.99) {
        final key = '$rounded|$text';
        if (seenBelow.add(key)) {
          below28.add({
            'font_size': rounded,
            'text': text.length > 60 ? '${text.substring(0, 60)}…' : text,
          });
        }
      }
    }

    void visitSpan(InlineSpan span, double inheritedSize) {
      final effSize = span.style?.fontSize ?? inheritedSize;
      if (span is TextSpan) {
        if (span.text != null && span.text!.trim().isNotEmpty) {
          record(effSize, span.text!);
        }
        final children = span.children;
        if (children != null) {
          for (final child in children) {
            visitSpan(child, effSize);
          }
        }
      }
    }

    void visitRender(RenderObject obj) {
      if (obj is RenderParagraph) {
        final rootSize = obj.text.style?.fontSize ?? 14.0;
        visitSpan(obj.text, rootSize);
      }
      obj.visitChildren(visitRender);
    }

    visitRender(root);
    below28.sort(
      (a, b) => (a['font_size']! as double).compareTo(b['font_size']! as double),
    );
    return (minSize: minSize, minText: minText, below28: below28);
  }

  String _pagedPath(String basePath, int pageIndex, int totalPages) {
    if (totalPages <= 1) return basePath;
    if (basePath.toLowerCase().endsWith('.png')) {
      final stem = basePath.substring(0, basePath.length - 4);
      return '$stem-p${pageIndex + 1}.png';
    }
    return '$basePath-p${pageIndex + 1}.png';
  }

  Future<void> _captureAndExit(String outputPath) async {
    if (_snapshotStarted) return;
    _snapshotStarted = true;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      if (widget.config.view == 'focus_button' ||
          widget.config.view == 'focus_fence') {
        _prepareFocusSnapshot?.call();
      }
      await SchedulerBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      await SchedulerBinding.instance.endOfFrame;

      final boundary = await _waitForBoundary();
      if (!mounted) return;
      if (boundary == null) {
        stderr.writeln('EV_SNAPSHOT error: RepaintBoundary not mounted');
        exit(1);
      }

      final view = View.maybeOf(context);
      final dpr = view?.devicePixelRatio ?? 1.0;

      // Wait until the scroll view has laid out its content dimensions.
      for (var i = 0; i < 15; i++) {
        if (!mounted) return;
        if (_scrollController.hasClients &&
            _scrollController.position.hasContentDimensions &&
            _scrollController.position.hasViewportDimension) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (!mounted) return;
        await SchedulerBinding.instance.endOfFrame;
      }

      // Determine scroll offsets so every section of the page is captured.
      final offsets = <double>[0.0];
      if (_scrollController.hasClients &&
          _scrollController.position.hasContentDimensions &&
          _scrollController.position.hasViewportDimension) {
        final pos = _scrollController.position;
        final maxExt = pos.maxScrollExtent;
        final step = (pos.viewportDimension - 48.0).clamp(200.0, 2000.0);
        if (maxExt > 1.0) {
          var next = step;
          while (next < maxExt - 1.0) {
            offsets.add(next);
            next += step;
          }
          if ((maxExt - offsets.last).abs() > 1.0) {
            offsets.add(maxExt);
          }
        }
      }

      final writtenFiles = <String>[];
      double? globalMinFont;
      String? globalMinText;
      final globalBelow28 = <String, Map<String, Object?>>{};

      for (var i = 0; i < offsets.length; i++) {
        if (!mounted) return;
        if (_scrollController.hasClients &&
            (_scrollController.offset - offsets[i]).abs() > 0.5) {
          _scrollController.jumpTo(offsets[i]);
          await SchedulerBinding.instance.endOfFrame;
          await Future<void>.delayed(const Duration(milliseconds: 120));
          if (!mounted) return;
          await SchedulerBinding.instance.endOfFrame;
        }

        final activeBoundary = await _waitForBoundary();
        if (!mounted) return;
        if (activeBoundary == null) {
          stderr.writeln('EV_SNAPSHOT error: RepaintBoundary lost on page ${i + 1}');
          exit(1);
        }

        final audit = _auditParagraphFonts(activeBoundary);
        if (audit.minSize != null &&
            (globalMinFont == null || audit.minSize! < globalMinFont)) {
          globalMinFont = audit.minSize;
          globalMinText = audit.minText;
        }
        for (final entry in audit.below28) {
          globalBelow28['${entry['font_size']}|${entry['text']}'] = entry;
        }

        final image = await activeBoundary.toImage(pixelRatio: dpr);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (byteData == null) {
          stderr.writeln('EV_SNAPSHOT error: failed to encode PNG on page ${i + 1}');
          exit(1);
        }

        final pagePath = _pagedPath(outputPath, i, offsets.length);
        final file = File(pagePath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
        writtenFiles.add(pagePath);
      }

      final meta = {
        'files': writtenFiles,
        'pages': writtenFiles.length,
        'dpr': dpr,
        'primary_focus': FocusManager.instance.primaryFocus?.debugLabel,
        'min_font_size': globalMinFont,
        'min_font_text': globalMinText,
        'below_28': globalBelow28.values.toList(),
      };
      stdout.writeln('EV_SNAPSHOT_META=${jsonEncode(meta)}');
      exit(0);
    } catch (e, st) {
      if (!mounted) return;
      stderr.writeln('EV_SNAPSHOT error: $e\n$st');
      exit(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizeClass = EvSizeClass.resolve(_prefs.uiSize);
    final isFocusButton = widget.config.view == 'focus_button';
    final isFocusFence = widget.config.view == 'focus_fence';
    final Widget page = switch (widget.config.view) {
      'settings_look' => _EvSettingsLookPreview(
        prefs: _prefs,
        scrollController: _scrollController,
        onUpdatePrefs: (next) => setState(() => _prefs = next),
      ),
      'focus_button' => EvComponentGalleryPage(
        scrollController: _scrollController,
        focusDemoMode: EvGalleryFocusDemoMode.button,
        focusDemoOnly: true,
        onRegisterFocusSnapshotPrep: (cb) => _prepareFocusSnapshot = cb,
      ),
      'focus_fence' => EvComponentGalleryPage(
        scrollController: _scrollController,
        focusDemoMode: EvGalleryFocusDemoMode.fence,
        focusDemoOnly: true,
        onRegisterFocusSnapshotPrep: (cb) => _prepareFocusSnapshot = cb,
      ),
      _ => EvComponentGalleryPage(scrollController: _scrollController),
    };

    final targetSize = widget.config.snapshotPath != null
        ? widget.config.windowSize
        : null;

    return EvThemeScope(
      themeMode: _prefs.theme,
      sizeClass: sizeClass,
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: EvTheme.of(context).toThemeData(),
          home: EvFocusRoot(
            initialKeyboardMode: isFocusButton || isFocusFence,
            child: Builder(
              builder: (innerCtx) {
                Widget content = EvScaleScope(
                  sizeClass: sizeClass,
                  child: page,
                );
                if (targetSize != null) {
                  final mq = MediaQuery.of(innerCtx);
                  content = OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: targetSize.width,
                    maxWidth: targetSize.width,
                    minHeight: targetSize.height,
                    maxHeight: targetSize.height,
                    child: RepaintBoundary(
                      key: _boundaryKey,
                      child: MediaQuery(
                        data: mq.copyWith(size: targetSize),
                        child: SizedBox(
                          width: targetSize.width,
                          height: targetSize.height,
                          child: content,
                        ),
                      ),
                    ),
                  );
                } else {
                  content = RepaintBoundary(
                    key: _boundaryKey,
                    child: content,
                  );
                }
                return content;
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _EvSettingsLookPreview extends StatelessWidget {
  const _EvSettingsLookPreview({
    required this.prefs,
    required this.scrollController,
    required this.onUpdatePrefs,
  });

  final LocalPreferences prefs;
  final ScrollController scrollController;
  final ValueChanged<LocalPreferences> onUpdatePrefs;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    return ColoredBox(
      color: t.bg,
      child: SingleChildScrollView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          s.gutter,
          s.rem(4.0),
          s.gutter,
          s.rem(4.0),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: s.rem(52.0)),
            child: EvLookSettingsPane(
              prefs: prefs,
              onUpdatePrefs: onUpdatePrefs,
            ),
          ),
        ),
      ),
    );
  }
}
