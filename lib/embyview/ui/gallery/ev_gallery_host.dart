import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform, exit, stderr, stdout;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/player/player_bar_logic.dart';
import 'package:moonfin/embyview/logic/player/player_gallery_preview_loader.dart';
import 'package:moonfin/embyview/logic/shared/media_spec_badges.dart';
import 'package:moonfin/embyview/ui/focus/focus.dart';
import 'package:moonfin/embyview/ui/gallery/ev_component_gallery_page.dart';
import 'package:moonfin/embyview/ui/player/controls/ev_player_popovers.dart';
import 'package:moonfin/embyview/ui/player/ev_player_page.dart';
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
  Completer<void>? _previewReady;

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
    if (widget.config.view.startsWith('player_')) {
      _previewReady = Completer<void>();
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

  ({int backdropFilterCount, int imageFilteredCount}) _auditBlurWidgets() {
    var backdropFilterCount = 0;
    var imageFilteredCount = 0;
    final ctx = _boundaryKey.currentContext;
    if (ctx != null) {
      void visit(Element el) {
        final w = el.widget;
        if (w is BackdropFilter) backdropFilterCount++;
        if (w is ImageFiltered) imageFilteredCount++;
        el.visitChildren(visit);
      }
      ctx.visitChildElements(visit);
    }
    return (
      backdropFilterCount: backdropFilterCount,
      imageFilteredCount: imageFilteredCount,
    );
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
      if (_previewReady != null) {
        await _previewReady!.future.timeout(
          const Duration(seconds: 20),
          onTimeout: () {},
        );
        if (!mounted) return;
      }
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

        final imageCompleter = Completer<ui.Image>();
        void captureOnFrame(Duration _) {
          if (!mounted) {
            if (!imageCompleter.isCompleted) {
              imageCompleter.completeError(StateError('unmounted'));
            }
            return;
          }
          if (activeBoundary.debugNeedsPaint) {
            SchedulerBinding.instance.scheduleFrame();
            SchedulerBinding.instance.addPostFrameCallback(captureOnFrame);
            return;
          }
          imageCompleter.complete(activeBoundary.toImage(pixelRatio: dpr));
        }
        SchedulerBinding.instance.scheduleFrame();
        SchedulerBinding.instance.addPostFrameCallback(captureOnFrame);
        final image = await imageCompleter.future.timeout(const Duration(seconds: 10));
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

      final blurAudit = _auditBlurWidgets();
      final meta = {
        'files': writtenFiles,
        'pages': writtenFiles.length,
        'dpr': dpr,
        'primary_focus': FocusManager.instance.primaryFocus?.debugLabel,
        'min_font_size': globalMinFont,
        'min_font_text': globalMinText,
        'below_28': globalBelow28.values.toList(),
        'backdrop_filter_count': blurAudit.backdropFilterCount,
        'image_filtered_count': blurAudit.imageFilteredCount,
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
    final isPlayerKeyboard = widget.config.view.startsWith('player_') &&
        (sizeClass == EvSizeClass.big ||
            widget.config.view == 'player_bar_progress' ||
            widget.config.view == 'player_bar_buttons' ||
            widget.config.view == 'player_popover_subs' ||
            widget.config.view == 'player_popover_speed' ||
            widget.config.view == 'player_learning_folded' ||
            widget.config.view == 'player_learning_expanded' ||
            widget.config.view.startsWith('player_drawer_') ||
            widget.config.view.startsWith('player_panel_') ||
            widget.config.view == 'player_credits_nextup');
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
      final v when v.startsWith('player_') => _EvPlayerGalleryPreview(
        view: v,
        onReady: () {
          if (_previewReady != null && !_previewReady!.isCompleted) {
            _previewReady!.complete();
          }
        },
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
            initialKeyboardMode: isFocusButton || isFocusFence || isPlayerKeyboard,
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

final Uint8List _kGalleryThumbPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x38, 0x4E, 0x6E, 0xF8,
  0x1F, 0x00, 0x03, 0x9A, 0x01, 0x5D, 0x9C, 0xA8, 0x7E, 0x41, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _GalleryMemArt implements ArtworkRef {
  const _GalleryMemArt(this.cacheKey);
  @override
  String get id => cacheKey;
  @override
  final String cacheKey;
  @override
  ImageProvider<Object> get image => MemoryImage(_kGalleryThumbPng);
  @override
  ImageProvider<Object> imageForWidth(int physicalWidth) => image;
  @override
  double? get aspectRatio => 16 / 9;
  @override
  int? get width => 320;
  @override
  int? get height => 180;
}

class _EvPlayerGalleryPreview extends StatefulWidget {
  const _EvPlayerGalleryPreview({required this.view, this.onReady});
  final String view;
  final VoidCallback? onReady;

  @override
  State<_EvPlayerGalleryPreview> createState() => _EvPlayerGalleryPreviewState();
}

class _EvPlayerGalleryPreviewState extends State<_EvPlayerGalleryPreview> {
  _GalleryPlaybackSession? _session;
  PlayerGalleryPreviewBundle? _liveBundle;
  bool _readySignaled = false;

  void _signalReady() {
    if (_readySignaled) return;
    _readySignaled = true;
    widget.onReady?.call();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_initPreview());
  }

  Future<void> _initPreview() async {
    final live = await loadLivePlayerGalleryPreview(view: widget.view);
    if (!mounted) {
      live?.dispose();
      return;
    }
    if (live != null) {
      _liveBundle = live;
      _session = _GalleryPlaybackSession(
        live.snapshot,
        backdropRef: live.backdropRef,
      );
      setState(() {});
      // Precache real artwork & allow drawers/panels to load live seasons/cast.
      await Future.wait([
        for (final ref in live.precacheRefs)
          precacheImage(ref.image, context).catchError((_) {}),
      ]).timeout(const Duration(seconds: 6), onTimeout: () => const []);
      if (!mounted) return;
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      _signalReady();
      return;
    }

    final isLoading = widget.view == 'player_loading';
    final isInfo = widget.view == 'player_info_card';
    final isCredits = widget.view == 'player_credits_nextup';
    final isLearning = widget.view == 'player_learning_folded' ||
        widget.view == 'player_learning_expanded' ||
        widget.view == 'player_panel_learn';
    _session = _GalleryPlaybackSession(
      PlaybackSnapshot(
        generation: 1,
        target: const PlayTarget(itemId: 'ep9', seriesId: 's1', episodeNumber: 9),
        item: const MediaCard(
          id: 'ep9',
          kind: MediaKind.episode,
          title: '暴雨将至',
          seriesId: 's1',
          seriesName: '葬送的芙莉莲',
          seasonNumber: 1,
          episodeNumber: 9,
          year: 2023,
          score: 9.2,
          overview: '在北方诸国边界的雨夜里，芙莉莲一行人遭遇魔族追击，修塔尔克与菲伦各自迎战强敌。',
          genres: ['动画', '奇幻', '冒险'],
          quality: MediaQuality(
            origin: MediaOrigin.nasLocal,
            resolution: '4K',
            videoRange: 'Dolby Vision',
            audioLabel: 'TrueHD Atmos 7.1',
          ),
        ),
        phase: isLoading
            ? PlaybackPhase.opening
            : isInfo
                ? PlaybackPhase.paused
                : PlaybackPhase.playing,
        firstFrameLatency: isLoading ? null : const Duration(milliseconds: 80),
        position: const Duration(minutes: 9, seconds: 42),
        duration: const Duration(minutes: 24, seconds: 15),
        bufferedUntil: const Duration(minutes: 14, seconds: 20),
        quality: const MediaQuality(
          origin: MediaOrigin.nasLocal,
          resolution: '4K',
          videoRange: 'Dolby Vision',
          audioLabel: 'TrueHD Atmos 7.1',
        ),
        chapters: const [
          ChapterMark(start: Duration.zero, name: '片头'),
          ChapterMark(start: Duration(minutes: 2), name: '正片'),
          ChapterMark(start: Duration(minutes: 21, seconds: 30), name: '片尾'),
        ],
        audioTracks: const [
          PlaybackTrack(
            id: 'a1',
            name: '日语 · TrueHD Atmos 7.1',
            language: 'jpn',
            format: 'TrueHD',
            layout: '7.1',
            source: PlaybackTrackSource.embedded,
          ),
          PlaybackTrack(
            id: 'a2',
            name: '国语 · EAC3 5.1',
            language: 'chi',
            format: 'EAC3',
            layout: '5.1',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        subtitleTracks: const [
          PlaybackTrack(
            id: 's1',
            name: '简体中文 · ASS 特效',
            language: 'chi',
            format: 'ASS',
            source: PlaybackTrackSource.nas,
          ),
          PlaybackTrack(
            id: 's2',
            name: '中日双语 · SRT',
            language: 'chi',
            format: 'SRT',
            source: PlaybackTrackSource.nas,
          ),
          PlaybackTrack(
            id: 's3',
            name: 'English · SRT',
            language: 'eng',
            format: 'SRT',
            source: PlaybackTrackSource.embedded,
          ),
        ],
        selectedAudioId: isLearning ? 'a1' : 'a2',
        selectedSubtitleId: 's1',
        playbackSpeed: 1.0,
        nextEpisode: const MediaCard(
          id: 'ep10',
          kind: MediaKind.episode,
          title: '强大的魔法使',
          seriesId: 's1',
          seriesName: '葬送的芙莉莲',
          seasonNumber: 1,
          episodeNumber: 10,
          overview: '为了帮同伴找回失去的魔力，芙莉莲展开了新的试炼。',
        ),
        creditsPrompt: isCredits
            ? CreditsPromptState.countingDown
            : CreditsPromptState.hidden,
        anime4k: const Anime4kSnapshot(supported: true, state: Anime4kState.off),
      ),
    );
    setState(() {});
    _signalReady();
  }

  @override
  void dispose() {
    unawaited(_session?.close());
    _liveBundle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) {
      return const ColoredBox(color: Color(0xFF0A0D14));
    }
    final v = widget.view;
    final isDrawer = v.startsWith('player_drawer_');
    final isPanel = v.startsWith('player_panel_');
    final isLearning = v == 'player_learning_folded' ||
        v == 'player_learning_expanded' ||
        v == 'player_panel_learn';
    return EvPlayerPage(
      session: session,
      art: _liveBundle?.art,
      services: _liveBundle?.services,
      holdOpening: v == 'player_loading',
      autoTickCredits: false,
      initialSpecBadges: v == 'player_loading'
          ? const [
              MediaSpecBadge.uhd4k,
              MediaSpecBadge.dolbyVision,
              MediaSpecBadge.dolbyAtmos,
            ]
          : null,
      initialBarFocus: switch (v) {
        'player_bar_hidden' ||
        'player_hold_preview' ||
        'player_loading' ||
        'player_credits_nextup' => PlayerBarFocus.hidden,
        'player_bar_progress' || 'player_info_card' => PlayerBarFocus.progress,
        _ => PlayerBarFocus.buttons,
      },
      initialButtonIndex: v == 'player_learning_folded' ? 3 : 0,
      initialPopover: switch (v) {
        'player_popover_subs' => EvPlayerPopoverKind.subs,
        'player_popover_speed' => EvPlayerPopoverKind.speed,
        _ => null,
      },
      initialSheetOpen: isDrawer,
      initialSheetTab: switch (v) {
        'player_drawer_episodes' => 'episodes',
        'player_drawer_cast' => 'cast',
        _ => 'chapters',
      },
      initialPanelOpen: isPanel,
      initialPanelTab: switch (v) {
        'player_panel_audio' => 'audio',
        'player_panel_video' => 'video',
        'player_panel_learn' => 'learn',
        _ => 'subs',
      },
      initialInfoOpen: v == 'player_info_card',
      initialPreviewPosition:
          v == 'player_hold_preview' ? const Duration(minutes: 14, seconds: 10) : null,
      initialMoreExpanded:
          v == 'player_learning_folded' || v == 'player_learning_expanded',
      initialLearningEnabled: isLearning,
      idleHideDelay: const Duration(days: 1),
      pauseDelay: const Duration(days: 1),
    );
  }
}

class _GalleryPlaybackSession implements PlaybackSession {
  _GalleryPlaybackSession(this._snap, {this.backdropRef});
  final PlaybackSnapshot _snap;
  final ArtworkRef? backdropRef;
  final _changes = StreamController<PlaybackSnapshot>.broadcast();

  @override
  PlaybackSnapshot get snapshot => _snap;
  @override
  Stream<PlaybackSnapshot> get changes => _changes.stream;
  @override
  Widget videoSurface({Key? key}) {
    final bg = backdropRef;
    if (bg != null) {
      return Stack(
        key: key,
        fit: StackFit.expand,
        children: [
          Image(image: bg.image, fit: BoxFit.cover, gaplessPlayback: true),
          const ColoredBox(color: Color(0x33000000)),
        ],
      );
    }
    return DecoratedBox(
      key: key,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF141B29), Color(0xFF0A0D14), Color(0xFF1A141D)],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> seekBy(Duration delta) async {}
  @override
  Future<void> setVolume(double fraction) async {}
  @override
  Future<void> setSubtitleSafeInsets(EdgeInsets insets) async {}
  @override
  Future<void> setMuted(bool muted) async {}
  @override
  Future<void> setPlaybackSpeed(double speed) async {}
  @override
  Future<void> setZoomMode(VideoZoomMode mode) async {}
  @override
  Future<void> setNativeSubtitlesSuppressed(bool suppressed) async {}
  @override
  Future<void> setLearningCapture({required bool enabled, required bool hideNative}) async {}
  @override
  Future<void> selectAudio(String trackId) async {}
  @override
  Future<void> selectSubtitle(String? trackId) async {}
  @override
  Future<void> selectSecondarySubtitle(String? trackId) async {}
  @override
  Future<void> setAnime4k(bool enabled) async {}
  @override
  Future<void> setAnime4kComparison(double? split) async {}
  @override
  Future<void> skipIntro() async {}
  @override
  Future<void> toggleAudioOutput() async {}
  @override
  Future<void> selectAudioOutput(String deviceId) async {}
  @override
  Future<void> openAudioOutputSettings() async {}
  @override
  Future<void> setPictureInPicture(bool enabled) async {}
  @override
  Future<void> setFullscreen(bool enabled) async {}
  @override
  Future<void> playNext({bool finishCurrent = false}) async {}
  @override
  Future<void> dismissCreditsPrompt() async {}
  @override
  Future<ThumbnailFrame?> thumbnailAt(Duration position) async =>
      ThumbnailFrame(position: position, image: _GalleryMemArt('thumb_${position.inSeconds}'));
  @override
  Future<void> retryOpen() async {}
  @override
  Future<void> close() => _changes.close();
}
