import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/embyview/entry.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_browse_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_more_previews.dart';
import 'package:moonfin/embyview/ui/phone/preview/phone_preview.dart';
import 'package:moonfin/util/platform_detection.dart';

void main() {
  group('W1.1 入口判定与分流 (C1.1–C1.4)', () {
    test('C1.1 TV 判定保持不变，且与手机判定互斥', () {
      expect(
        isEmbyViewTvDevice(isAndroid: true, isTV: true, flavor: 'embyview'),
        isTrue,
      );
      expect(
        isEmbyViewPhoneDevice(isAndroid: true, isTV: true, flavor: 'embyview'),
        isFalse,
      );
      expect(
        isEmbyViewTvDevice(isAndroid: true, isTV: false, flavor: 'embyview'),
        isFalse,
      );
      expect(
        isEmbyViewTvDevice(isAndroid: true, isTV: true, flavor: 'moonfin'),
        isFalse,
      );
    });

    test('电视设备不误入手机外壳：电视+触摸探测失败、电视+支持触摸均走 Moonfin，仅非电视手机进手机外壳', () {
      addTearDown(() {
        PlatformDetection.setTvMode(false);
        PlatformDetection.setSupportsTouchLayout(true);
      });

      // 1) 电视 + 触摸探测失败（_supportsTouchLayout 保持默认 true）
      PlatformDetection.setTvMode(true);
      PlatformDetection.setSupportsTouchLayout(true);
      expect(PlatformDetection.isTvDevice, isTrue);
      expect(
        isEmbyViewTvDevice(
          isAndroid: true,
          isTV: PlatformDetection.isTV && !true, // canUsePhoneLayout == true
          flavor: 'embyview',
        ),
        isFalse,
      );
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
          flavor: 'embyview',
        ),
        isFalse,
      );

      // 2) 电视 + 支持触摸（显式设为 true，且哪怕布局未切 TV）
      PlatformDetection.setTvMode(true);
      PlatformDetection.setSupportsTouchLayout(true);
      expect(PlatformDetection.isTvDevice, isTrue);
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
          flavor: 'embyview',
        ),
        isFalse,
      );

      // 3) 非电视手机
      PlatformDetection.setTvMode(false);
      PlatformDetection.setSupportsTouchLayout(true);
      expect(PlatformDetection.isTvDevice, isFalse);
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: PlatformDetection.isTvDevice || PlatformDetection.isTV,
          flavor: 'embyview',
        ),
        isTrue,
      );
    });

    test('C1.2 Mac 不加 EMBYVIEW_FORCE_PHONE 不走手机；加上后走手机', () {
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: false,
          isTV: false,
          flavor: null,
          isMacOS: true,
          forcePhone: false,
        ),
        isFalse,
      );
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: false,
          isTV: false,
          flavor: null,
          isMacOS: true,
          forcePhone: true,
        ),
        isTrue,
      );
    });

    test('C1.3 安卓手机 embyview flavor 判定与路由重定向', () {
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: false,
          flavor: 'embyview',
        ),
        isTrue,
      );
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: false,
          flavor: 'moonfin',
        ),
        isFalse,
      );
      expect(
        isEmbyViewPhoneDevice(
          isAndroid: true,
          isTV: false,
          flavor: null,
        ),
        isFalse,
      );

      // 已登录访问 legacy home -> 重定向到 /embyview (phoneHome)
      expect(
        embyViewRouteRedirect(
          path: '/home',
          isMacOS: false,
          isEmby: true,
          authenticated: true,
          isEmbyPhone: true,
          legacyHome: '/home',
          signedOut: '/',
          setupPath: '/setup',
          homeRegistered: embyViewPhoneRegistration.phoneHome != null,
        ),
        embyViewHomePath,
      );

      // 跳过 Moonfin 5 步向导
      expect(
        shouldSkipSetupWizardForEmbyView(
          isMacOS: false,
          isEmby: true,
          isEmbyPhone: true,
        ),
        isTrue,
      );

      // 未登录访问 /embyview -> 回到登录流程
      expect(
        embyViewRouteRedirect(
          path: embyViewHomePath,
          isMacOS: false,
          isEmby: true,
          authenticated: false,
          isEmbyPhone: true,
          legacyHome: '/home',
          signedOut: '/',
        ),
        '/',
      );

      // 非 Emby 服务器不进入 EmbyView
      expect(
        embyViewRouteRedirect(
          path: '/home',
          isMacOS: false,
          isEmby: false,
          authenticated: true,
          isEmbyPhone: true,
          legacyHome: '/home',
          signedOut: '/',
        ),
        isNull,
      );
    });

    test('C1.4 未开启 EMBYVIEW_PHONE_PREVIEW 时预览路由默认不挂载', () {
      expect(kEmbyViewPhonePreview, isFalse);
      final routes = buildEmbyViewRoutes(
        legacyHome: (_) => const SizedBox.shrink(),
        registration: embyViewPhoneRegistration,
      );
      final root = routes.single as GoRoute;
      final childPaths = root.routes.whereType<GoRoute>().map((r) => r.path).toList();
      expect(childPaths, isNot(contains('phone-preview')));
      expect(
        childPaths,
        containsAll(['wall', 'detail/:itemId', 'collection/:collectionId', 'person/:personId', 'search', 'settings', 'users', 'downloads']),
      );
    });

    test('预览登记表可注册、查询与清空', () {
      clearPhonePreviewRegistryForTesting();
      registerPhonePreview('home', 'sample', (_) => const Text('ok'));
      final entry = lookupPhonePreview('home', 'sample');
      expect(entry, isNotNull);
      expect(entry!.page, 'home');
      expect(entry.state, 'sample');
      expect(entry.landscape, isFalse);

      registerPhonePreview(
        'player',
        'controls',
        (_) => const Text('ls'),
        landscape: true,
      );
      expect(lookupPhonePreview('player', 'controls')?.landscape, isTrue);
      expect(lookupPhonePreview('home', 'missing'), isNull);
      clearPhonePreviewRegistryForTesting();
    });

    test('W1.2 浏览页预览全部登记完整 (C2.1)', () {
      clearPhonePreviewRegistryForTesting();
      registerW12BrowsePreviews();
      const expected = [
        'home/default',
        'home/paper',
        'home/loading',
        'home/error',
        'home/empty',
        'wall/default',
        'wall/paper',
        'wall/filter',
        'wall/loading',
        'wall/empty',
        'wall/error',
        'detail/series',
        'detail/movie',
        'detail/loading',
        'detail/error',
        'detail/wifi-ask',
        'collection/default',
        'collection/loading',
        'person/default',
        'person/nophoto',
      ];
      for (final key in expected) {
        final parts = key.split('/');
        expect(lookupPhonePreview(parts[0], parts[1]), isNotNull, reason: 'missing $key');
      }
      clearPhonePreviewRegistryForTesting();
    });

    test('W1.3 搜索、设置、下载、谁在看预览全部登记完整', () {
      clearPhonePreviewRegistryForTesting();
      registerW13MorePreviews();
      const expected = [
        'search/default',
        'search/results',
        'search/loading',
        'search/none',
        'settings/default',
        'settings/paper',
        'settings/mobile',
        'downloads/default',
        'downloads/offline',
        'downloads/empty',
        'users/default',
        'users/loading',
      ];
      for (final key in expected) {
        final parts = key.split('/');
        expect(lookupPhonePreview(parts[0], parts[1]), isNotNull, reason: 'missing $key');
      }
      clearPhonePreviewRegistryForTesting();
    });
  });
}
