import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/embyview/contracts/media.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/tv/android_tv_back_guard.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

void main() {
  group('B1-1 TV platform split & production registration routing', () {
    test('separates Android TV from Windows legacy TV while preserving isEmbyViewTvDevice', () {
      expect(
        isEmbyViewAndroidTvDevice(isAndroid: true, isTV: true, flavor: 'embyview'),
        isTrue,
      );
      expect(isEmbyViewLegacyTvDevice(isWindows: false), isFalse);
      expect(
        isEmbyViewTvDevice(isAndroid: true, isTV: true, flavor: 'embyview', isWindows: false),
        isTrue,
      );

      expect(
        isEmbyViewAndroidTvDevice(isAndroid: true, isTV: true, flavor: 'moonfin'),
        isFalse,
      );
      expect(
        isEmbyViewTvDevice(isAndroid: true, isTV: true, flavor: 'moonfin', isWindows: false),
        isFalse,
      );

      expect(
        isEmbyViewAndroidTvDevice(isAndroid: false, isTV: false, flavor: null),
        isFalse,
      );
      expect(isEmbyViewLegacyTvDevice(isWindows: true), isTrue);
      expect(
        isEmbyViewTvDevice(isAndroid: false, isTV: false, flavor: null, isWindows: true),
        isTrue,
      );
    });

    test('resolveEmbyViewRegistration selects real registrations used by _createMoonfinEntry and buildEmbyViewRoutes', () {
      // Android TV -> shared embyViewRegistration
      final androidTvReg = resolveEmbyViewRegistration(
        isAndroid: true,
        isTV: true,
        flavor: 'embyview',
      );
      expect(identical(androidTvReg, embyViewRegistration), isTrue);
      final androidTvRoutes = buildEmbyViewRoutes(
        legacyHome: (_) => const SizedBox.shrink(),
        registration: androidTvReg,
      );
      final androidTvRoot = androidTvRoutes.single as GoRoute;
      final androidTvChildPaths = androidTvRoot.routes
          .whereType<GoRoute>()
          .map((r) => r.path)
          .toList();
      expect(androidTvChildPaths, containsAll(['zone/:zoneId', 'wall', 'detail/:itemId', 'person/:personId', 'settings', 'users']));

      // Windows -> legacy embyViewTvRegistration
      final windowsReg = resolveEmbyViewRegistration(
        isAndroid: false,
        isTV: false,
        flavor: null,
        isWindows: true,
      );
      expect(identical(windowsReg, embyViewTvRegistration), isTrue);
      expect(windowsReg.isTvRegistered, isTrue);
      final windowsRoutes = buildEmbyViewRoutes(
        legacyHome: (_) => const SizedBox.shrink(),
        registration: windowsReg,
      );
      final windowsRoot = windowsRoutes.single as GoRoute;
      expect(windowsRoot.routes.length, greaterThanOrEqualTo(windowsReg.tvRoutes.length));

      // Android Phone -> embyViewPhoneRegistration
      final phoneReg = resolveEmbyViewRegistration(
        isAndroid: true,
        isTV: false,
        flavor: 'embyview',
      );
      expect(identical(phoneReg, embyViewPhoneRegistration), isTrue);
      expect(phoneReg.isPhoneRegistered, isTrue);
      final phoneRoutes = buildEmbyViewRoutes(
        legacyHome: (_) => const SizedBox.shrink(),
        registration: phoneReg,
      );
      final phoneRoot = phoneRoutes.single as GoRoute;
      expect(phoneRoot.routes.length, greaterThanOrEqualTo(phoneReg.phoneRoutes.length));

      // Mac -> shared embyViewRegistration; Mac with forcePhone -> phone registration
      final macReg = resolveEmbyViewRegistration(
        isAndroid: false,
        isTV: false,
        flavor: null,
        isMacOS: true,
      );
      expect(identical(macReg, embyViewRegistration), isTrue);

      final macForcePhoneReg = resolveEmbyViewRegistration(
        isAndroid: false,
        isTV: false,
        flavor: null,
        isMacOS: true,
        forcePhone: true,
      );
      expect(identical(macForcePhoneReg, embyViewPhoneRegistration), isTrue);
    });

    test('EvSizeClass defaults: Android TV & SOFALUD Windows -> big; Mac & desktop Windows -> desk', () {
      expect(
        EvSizeClass.resolve(null, platform: TargetPlatform.android, isAndroidTv: true),
        EvSizeClass.big,
      );
      expect(
        EvSizeClass.resolve(
          UiSizePreference.desk,
          platform: TargetPlatform.android,
          isAndroidTv: true,
        ),
        EvSizeClass.desk,
      );
      expect(
        EvSizeClass.resolve(
          null,
          platform: TargetPlatform.windows,
          exitsToLauncher: true,
        ),
        EvSizeClass.big,
      );
      expect(
        EvSizeClass.resolve(
          null,
          platform: TargetPlatform.windows,
          exitsToLauncher: false,
        ),
        EvSizeClass.desk,
      );
      expect(
        EvSizeClass.resolve(null, platform: TargetPlatform.macOS),
        EvSizeClass.desk,
      );
    });

    testWidgets('Android TV EvThemeScope defaults null uiSize to big without wrapper and honors desk override immediately', (tester) async {
      final prefs = _MemoryPreferences();
      EvSizeClass? outerSize;
      EvSizeClass? innerSize;

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: EvThemeScope(
              preferences: prefs,
              isAndroidTv: true,
              child: Builder(
                builder: (outerCtx) {
                  outerSize = EvScaleScope.of(outerCtx);
                  return EvThemeScope(
                    preferences: prefs,
                    isAndroidTv: true,
                    child: Builder(
                      builder: (innerCtx) {
                        innerSize = EvScaleScope.of(innerCtx);
                        return const SizedBox.shrink();
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        );

        expect(prefs.current.uiSize, isNull);
        expect(outerSize, EvSizeClass.big);
        expect(innerSize, EvSizeClass.big);

        await prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.desk));
        await tester.pump();
        expect(outerSize, EvSizeClass.desk);
        expect(innerSize, EvSizeClass.desk);

        await prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.big));
        await tester.pump();
        expect(outerSize, EvSizeClass.big);
        expect(innerSize, EvSizeClass.big);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('AndroidTvPlayerBackGuard lets direct routes pop normally and only absorbs the single post-player duplicate back', (tester) async {
      final guard = AndroidTvPlayerBackGuard(graceDuration: const Duration(seconds: 2));
      addTearDown(guard.dispose);
      final navKey = GlobalKey<NavigatorState>();

      Widget buildSubRoute(String label) => AndroidTvPlayerBackGuardScope(
        guard: guard,
        child: Scaffold(body: Text(label)),
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('base')),
        ),
      );

      // 1. Direct sub-route without player exit: Navigator.maybePop pops cleanly.
      unawaited(navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => buildSubRoute('direct-detail')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('direct-detail'), findsOneWidget);
      expect(guard.blocking, isFalse);

      final poppedNormally = await navKey.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(poppedNormally, isTrue);
      expect(find.text('direct-detail'), findsNothing);
      expect(find.text('base'), findsOneWidget);

      // 2. Direct sub-route after exiting tvPlayer: first delayed duplicate maybePop
      // is absorbed, immediately disarming the guard so the next maybePop pops.
      unawaited(navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => buildSubRoute('detail-after-player')),
      ));
      await tester.pumpAndSettle();
      guard.onPlayerOpened();
      await tester.pump();
      expect(guard.blocking, isTrue);

      guard.onPlayerClosed();
      await tester.pump();
      expect(guard.blocking, isTrue);

      // Delayed duplicate onBackPressed() from Android is absorbed:
      await navKey.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('detail-after-player'), findsOneWidget);
      expect(guard.blocking, isFalse);

      // Subsequent user Back pops the direct sub-route cleanly:
      final userPopped = await navKey.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(userPopped, isTrue);
      expect(find.text('detail-after-player'), findsNothing);
      expect(find.text('base'), findsOneWidget);
    });

    testWidgets('same-frame clear followed by intentional back pops within the 2s post-player grace window', (tester) async {
      final guard = AndroidTvPlayerBackGuard(graceDuration: const Duration(seconds: 2));
      addTearDown(guard.dispose);
      final navKey = GlobalKey<NavigatorState>();

      Widget buildSubRoute(String label) => AndroidTvPlayerBackGuardScope(
        guard: guard,
        child: Scaffold(body: Text(label)),
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('base')),
        ),
      );

      // Case A: production clearAndMaybePop in the same frame after player close.
      unawaited(navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => buildSubRoute('detail-same-frame')),
      ));
      await tester.pumpAndSettle();
      guard.onPlayerOpened();
      await tester.pump();
      guard.onPlayerClosed();
      await tester.pump();
      expect(guard.blocking, isTrue);

      final popped = await guard.clearAndMaybePop(navKey.currentState!);
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(guard.blocking, isFalse);
      expect(find.text('detail-same-frame'), findsNothing);
      expect(find.text('base'), findsOneWidget);

      // Case B: direct clear() followed by same-frame Navigator.maybePop().
      unawaited(navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => buildSubRoute('detail-clear-maybepop')),
      ));
      await tester.pumpAndSettle();
      guard.onPlayerOpened();
      await tester.pump();
      guard.onPlayerClosed();
      await tester.pump();
      expect(guard.blocking, isTrue);

      guard.clear();
      unawaited(navKey.currentState!.maybePop());
      await tester.pumpAndSettle();
      expect(guard.blocking, isFalse);
      expect(find.text('detail-clear-maybepop'), findsNothing);
      expect(find.text('base'), findsOneWidget);
    });
  });
}

class _MemoryPreferences implements EmbyViewPreferences {
  LocalPreferences _current = const LocalPreferences();
  final _changes = StreamController<LocalPreferences>.broadcast();

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _changes.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _changes.add(value);
  }

  @override
  Future<bool> authorizeMediaFolder({required String embyRoot}) async => false;

  @override
  Future<void> clearSmbMediaFolder() async {}

  @override
  Future<MediaFolderStatus> configureSmbMediaFolder(
    SmbMediaFolderConfig config, {
    required String username,
    required String password,
  }) async => const MediaFolderStatus(state: MediaFolderState.unconfigured);

  @override
  Future<Set<SecretKind>> configuredSecrets() async => const {};

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async =>
      const MediaFolderStatus(state: MediaFolderState.unconfigured);

  @override
  Future<void> removeCustomZone(String zoneId) async {}

  @override
  Future<void> reorderZones(List<String> ids) async {}

  @override
  Future<void> resetZones() async {}

  @override
  Future<void> saveZone(ZonePreference value) async {}

  @override
  Future<void> setSecret(SecretKind kind, String? value) async {}
}
