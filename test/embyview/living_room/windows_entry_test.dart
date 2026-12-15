import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:server_core/server_core.dart';

void main() {
  test('Windows shared entry still bypasses old wizard, banners and home routes for Emby', () {
    expect(
      shouldSkipSetupWizardForEmbyView(
        isMacOS: false,
        isWindows: true,
        isEmby: true,
      ),
      isTrue,
    );
    expect(
      shouldSkipSetupWizardForEmbyView(
        isMacOS: false,
        isWindows: true,
        isEmby: false,
      ),
      isFalse,
    );
    expect(
      isEmbyViewAppMode(
        path: '/startup',
        isMacOS: false,
        isWindows: true,
        activeServerType: ServerType.emby,
      ),
      isTrue,
    );
    expect(
      isEmbyViewAppMode(
        path: '/startup',
        isMacOS: false,
        isWindows: true,
        activeServerType: ServerType.jellyfin,
      ),
      isFalse,
    );
    expect(
      embyViewRouteRedirect(
        path: '/home',
        isMacOS: false,
        isWindows: true,
        isEmby: true,
        authenticated: true,
        legacyHome: '/home',
        signedOut: '/startup',
      ),
      embyViewHomePath,
    );
    expect(
      embyViewRouteRedirect(
        path: '/home',
        isMacOS: false,
        isWindows: true,
        isEmby: false,
        authenticated: true,
        legacyHome: '/home',
        signedOut: '/startup',
      ),
      isNull,
    );
  });

  test('actual Windows host args select desk when standalone and big with launcher', () async {
    final host = WindowsEmbyViewHost();
    addTearDown(host.dispose);
    EvSizeClass size() => EvSizeClass.resolve(
      null,
      platform: TargetPlatform.windows,
      exitsToLauncher: host.exitsToLauncher,
    );
    expect(host.exitsToLauncher, isFalse);
    expect(size(), EvSizeClass.desk);
    host.applyLaunchArgs(['--launcher=SOFALUD'], isRelaunch: false);
    expect(host.exitsToLauncher, isTrue);
    expect(size(), EvSizeClass.big);
    host.applyLaunchArgs([], isRelaunch: true);
    expect(host.launcherName, isNull);
    expect(size(), EvSizeClass.desk);
    expect(
      EvSizeClass.resolve(
        null,
        platform: TargetPlatform.android,
        isAndroidTv: true,
      ),
      EvSizeClass.big,
    );
  });
}
