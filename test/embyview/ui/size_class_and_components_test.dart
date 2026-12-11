import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/contracts/host.dart';
import 'package:moonfin/embyview/contracts/preferences.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

void main() {
  group('EvScale & EvSizeClass', () {
    test('desktop 1440w preserves legacy rem = 16.00 and 2560w rem = 20.00', () {
      final s1440 = EvScale.fromSize(const Size(1440, 900));
      expect(s1440.sizeClass, EvSizeClass.desk);
      expect(s1440.remSize, 16.0);
      expect(s1440.factor, 1.0);
      expect(s1440.gutter, 16.0 * 4.5);
      expect(s1440.minFontSize, 13.0);

      final s2560 = EvScale.fromSize(const Size(2560, 1440));
      expect(s2560.remSize, 20.0);
      expect(s2560.factor, 1.25);
    });

    test('big screen 1920w uses four typography tiers with floor >= 28', () {
      final big = EvScale.fromSize(
        const Size(1920, 1080),
        sizeClass: EvSizeClass.big,
      );
      expect(big.isBig, isTrue);
      expect(big.remSize, closeTo(34.464, 0.01));

      // Four tiers: aux 28 / body 32 / label ≈37 / title ≥43
      expect(big.fontAux, greaterThanOrEqualTo(28.0));
      expect(big.fontAux, closeTo(28.0, 0.1));
      expect(big.fontBody, closeTo(32.3, 0.5));
      expect(big.fontLabel, closeTo(36.6, 0.5));
      expect(big.fontTitle, greaterThanOrEqualTo(43.0));

      // Minimum font size floor >= 28 even for smaller requested rem units.
      expect(big.minFontSize, greaterThanOrEqualTo(28.0));
      expect(big.font(0.5), greaterThanOrEqualTo(28.0));
      expect(big.font(0.75), greaterThanOrEqualTo(28.0));

      // Layout & component tokens in big mode.
      expect(big.gutter, closeTo(5.75 * big.remSize, 0.01));
      expect(big.buttonHeight, closeTo(2.5 * big.remSize, 0.01));
      expect(big.iconButtonSize, closeTo(2.5 * big.remSize, 0.01));
      expect(big.iconButtonIconSize, closeTo(1.25 * big.remSize, 0.01));
      expect(big.playerBarButtonSize, closeTo(2.875 * big.remSize, 0.01));
      expect(big.playerBarIconSize, closeTo(1.5 * big.remSize, 0.01));
      expect(big.wallMinTileWidth, closeTo(6.25 * big.remSize, 0.01));

      // Canvas-fitted card widths (~6 posters, ~4 landscapes across 1920w).
      expect(big.posterCardWidth, inInclusiveRange(200, 290));
      expect(big.landscapeCardWidth, inInclusiveRange(350, 460));
      expect(big.personCardWidth, inInclusiveRange(150, 220));
    });

    test('default size class resolves by platform, TV flag, and EmbyViewHost.exitsToLauncher', () {
      expect(
        EvSizeClass.defaultForDevice(
          platform: TargetPlatform.macOS,
          isAndroidTv: false,
          exitsToLauncher: false,
        ),
        EvSizeClass.desk,
      );
      expect(
        EvSizeClass.defaultForDevice(
          platform: TargetPlatform.windows,
          isAndroidTv: false,
          exitsToLauncher: false,
        ),
        EvSizeClass.desk,
      );
      expect(
        EvSizeClass.defaultForDevice(
          platform: TargetPlatform.windows,
          isAndroidTv: false,
          exitsToLauncher: true,
        ),
        EvSizeClass.big,
      );
      expect(
        EvSizeClass.defaultForDevice(
          platform: TargetPlatform.android,
          isAndroidTv: true,
          exitsToLauncher: false,
        ),
        EvSizeClass.big,
      );

      // Explicit preference overrides device default.
      expect(
        EvSizeClass.resolve(
          UiSizePreference.big,
          platform: TargetPlatform.macOS,
        ),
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
    });

    testWidgets('EvThemeScope reads EmbyViewHost.exitsToLauncher for Windows default', (
      tester,
    ) async {
      final prefs = _MemoryPrefs();
      final host = _FakeHost(exitsToLauncher: true);
      EvSizeClass? observed;

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(1920, 1080)),
              child: EvThemeScope(
                preferences: prefs,
                host: host,
                child: Builder(
                  builder: (context) {
                    observed = EvScale.of(context).sizeClass;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        expect(observed, EvSizeClass.big);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        await host.dispose();
        await prefs.dispose();
      }
    });

    testWidgets('EvScaleScope propagates live size class switch immediately', (
      tester,
    ) async {
      final prefs = _MemoryPrefs();
      EvSizeClass? observed;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              preferences: prefs,
              exitsToLauncher: false,
              child: Builder(
                builder: (context) {
                  observed = EvScale.of(context).sizeClass;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      expect(observed, EvSizeClass.desk);

      await prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.big));
      await tester.pump();
      expect(observed, EvSizeClass.big);

      await prefs.update(prefs.current.copyWith(uiSize: UiSizePreference.desk));
      await tester.pump();
      expect(observed, EvSizeClass.desk);

      await prefs.dispose();
    });
  });

  group('EvDownloadButtonMachine', () {
    test('downloaded -> press once -> armed -> reverts after 3 seconds', () {
      fakeAsync((async) {
        final machine = EvDownloadButtonMachine(
          basePhase: EvDownloadPhase.downloaded,
        );
        var deleteCalls = 0;

        expect(machine.phase, EvDownloadPhase.downloaded);
        machine.press(onConfirmDelete: () => deleteCalls++);
        expect(machine.phase, EvDownloadPhase.armedDelete);
        expect(deleteCalls, 0);

        async.elapse(const Duration(milliseconds: 2999));
        expect(machine.phase, EvDownloadPhase.armedDelete);

        async.elapse(const Duration(milliseconds: 1));
        expect(machine.phase, EvDownloadPhase.downloaded);
        expect(deleteCalls, 0);

        machine.dispose();
      });
    });

    test('armed -> second press within 3 seconds emits delete and disarms', () {
      fakeAsync((async) {
        final machine = EvDownloadButtonMachine(
          basePhase: EvDownloadPhase.downloaded,
        );
        var deleteCalls = 0;

        machine.press(onConfirmDelete: () => deleteCalls++);
        expect(machine.phase, EvDownloadPhase.armedDelete);

        async.elapse(const Duration(seconds: 1));
        machine.press(onConfirmDelete: () => deleteCalls++);
        expect(deleteCalls, 1);
        expect(machine.phase, EvDownloadPhase.downloaded);

        // Elapsing past original timeout does not trigger anything else.
        async.elapse(const Duration(seconds: 5));
        expect(deleteCalls, 1);
        expect(machine.phase, EvDownloadPhase.downloaded);

        machine.dispose();
      });
    });

    test('idle and downloading trigger their respective actions', () {
      var starts = 0;
      var taps = 0;
      final machine = EvDownloadButtonMachine(basePhase: EvDownloadPhase.idle);

      machine.press(onStartDownload: () => starts++);
      expect(starts, 1);

      machine.setBasePhase(EvDownloadPhase.downloading);
      machine.press(onDownloadingTap: () => taps++);
      expect(taps, 1);

      machine.dispose();
    });
  });
}

class _MemoryPrefs implements EmbyViewPreferences {
  LocalPreferences _current = const LocalPreferences();
  final _ctrl = StreamController<LocalPreferences>.broadcast(sync: true);

  @override
  LocalPreferences get current => _current;

  @override
  Stream<LocalPreferences> get changes => _ctrl.stream;

  @override
  Future<void> update(LocalPreferences value) async {
    _current = value;
    _ctrl.add(value);
  }

  Future<void> dispose() => _ctrl.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHost implements EmbyViewHost {
  _FakeHost({required bool exitsToLauncher})
    : _snapshot = EmbyViewHostSnapshot(
        launcherName: exitsToLauncher ? 'SOFALUD' : null,
        exitsToLauncher: exitsToLauncher,
      );

  final EmbyViewHostSnapshot _snapshot;
  final _ctrl = StreamController<EmbyViewHostSnapshot>.broadcast(sync: true);

  @override
  EmbyViewHostSnapshot get snapshot => _snapshot;

  @override
  Stream<EmbyViewHostSnapshot> get changes => _ctrl.stream;

  @override
  String? get launcherName => _snapshot.launcherName;

  @override
  bool get exitsToLauncher => _snapshot.exitsToLauncher;

  @override
  bool get gamepadPrimary => _snapshot.gamepadPrimary;

  @override
  EvGamepadProfile get gamepadProfile => _snapshot.gamepadProfile;

  @override
  bool get gamepadConnected => _snapshot.gamepadConnected;

  @override
  Future<void> exit() async {}

  Future<void> dispose() => _ctrl.close();
}
