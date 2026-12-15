import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/logic/settings/media_folder_display.dart';
import 'package:moonfin/embyview/ui/kit.dart';
import 'package:moonfin/embyview/ui/onboard/ev_onboarding_card.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_page.dart';
import 'package:moonfin/embyview/ui/settings/ev_settings_sections.dart';

Widget _wrap({
  required Widget child,
  ThemeMode theme = ThemeMode.cinema,
  EvSizeClass sizeClass = EvSizeClass.desk,
  Size size = const Size(1440, 900),
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  home: MediaQuery(
    data: MediaQueryData(size: size),
    child: EvThemeScope(
      themeMode: theme,
      sizeClass: sizeClass,
      child: Stack(fit: StackFit.expand, children: [child]),
    ),
  ),
);

double _minVisibleFontSize(WidgetTester tester) {
  var minFont = double.infinity;
  for (final element in find.byType(Text).evaluate()) {
    final text = element.widget as Text;
    final data = text.data ?? text.textSpan?.toPlainText() ?? '';
    if (data.trim().isEmpty) continue;
    final size = text.style?.fontSize;
    if (size != null && size < minFont) {
      minFont = size;
    }
  }
  return minFont;
}

void main() {
  group('A5-5 EvNoticeCapsule four states & motion', () {
    testWidgets('renders offline, switched, recovered, switchedTo states', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Offline
      var retried = false;
      var openedSettings = false;
      await tester.pumpWidget(
        _wrap(
          child: EvNoticeCapsule(
            notice: const EvNoticeState.offline(
              serverName: '家里的 Emby',
              initialCountdownSeconds: 8,
              autoTick: false,
            ),
            onRetry: () => retried = true,
            onOpenServerSettings: () => openedSettings = true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('ev_notice_offline')), findsOneWidget);
      expect(find.text('连不上家里的 Emby'), findsOneWidget);
      expect(find.text('· 8 秒后重试'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ev_notice_retry')));
      await tester.tap(find.byKey(const Key('ev_notice_server_settings')));
      expect(retried, isTrue);
      expect(openedSettings, isTrue);

      // 2. Switched (from -> to)
      await tester.pumpWidget(
        _wrap(
          child: const EvNoticeCapsule(
            notice: EvNoticeState.switched(autoDismissAfter: null),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_notice_switched')), findsOneWidget);
      expect(find.text('内网连不上，已换到 Tailscale 地址'), findsOneWidget);

      // 3. Recovered
      await tester.pumpWidget(
        _wrap(
          child: const EvNoticeCapsule(
            notice: EvNoticeState.recovered(autoDismissAfter: null),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已重新连接服务器'), findsOneWidget);

      // 4. SwitchedTo (to only)
      await tester.pumpWidget(
        _wrap(
          child: const EvNoticeCapsule(
            notice: EvNoticeState.switchedTo(
              toLabel: 'Tailscale',
              autoDismissAfter: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已换到 Tailscale 地址'), findsOneWidget);
    });

    testWidgets('big size keeps font >= 28px across cinema & paper', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final theme in [ThemeMode.cinema, ThemeMode.paper]) {
        await tester.pumpWidget(
          _wrap(
            theme: theme,
            sizeClass: EvSizeClass.big,
            size: const Size(1920, 1080),
            child: const EvNoticeCapsule(
              notice: EvNoticeState.offline(
                serverName: '家里的 Emby',
                autoTick: false,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(_minVisibleFontSize(tester), greaterThanOrEqualTo(28.0));
      }
    });

    testWidgets('EvNoticeCapsuleHost animates fade-in and fade-out', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          child: const EvNoticeCapsuleHost(
            notice: EvNoticeState.recovered(autoDismissAfter: null),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(EvNoticeCapsule), findsOneWidget);
      await tester.pumpAndSettle();

      // Dismiss -> stays mounted during reverse fade-out, unmounts after
      await tester.pumpWidget(_wrap(child: const EvNoticeCapsuleHost(notice: null)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(EvNoticeCapsule), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(EvNoticeCapsule), findsNothing);
    });
  });

  group('A5-5 EvShortcutsOverlay three-column, custom/unset & host motion', () {
    testWidgets('renders three columns with customized and unset bindings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final custom = const ShortcutBindings.defaults()
          .withBinding(
            ShortcutAction.openSearch,
            ShortcutBinding.key(
              LogicalKeyboardKey.keyS,
              meta: true,
              shift: true,
            ),
          )
          .withBinding(ShortcutAction.commandPalette, null);

      await tester.pumpWidget(
        _wrap(
          child: EvShortcutsOverlay(
            onClose: () {},
            shortcuts: custom,
            showGamepadTab: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('浏览'), findsOneWidget);
      expect(find.text('窗口'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('倍速'), findsOneWidget);
      expect(find.text('学习模式'), findsOneWidget);
      expect(find.text('未设置'), findsOneWidget);
      expect(find.byKey(const Key('ev_shortcuts_tab_segment')), findsOneWidget);
    });

    testWidgets('big size keeps font >= 28px and host animates close', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var closed = false;
      await tester.pumpWidget(
        _wrap(
          sizeClass: EvSizeClass.big,
          size: const Size(1920, 1080),
          child: EvShortcutsOverlayHost(
            open: true,
            showGamepadTab: true,
            onClose: () => closed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_minVisibleFontSize(tester), greaterThanOrEqualTo(28.0));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      expect(closed, isTrue);

      await tester.pumpWidget(
        _wrap(
          sizeClass: EvSizeClass.big,
          size: const Size(1920, 1080),
          child: EvShortcutsOverlayHost(
            open: false,
            showGamepadTab: true,
            onClose: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(EvShortcutsOverlay), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(EvShortcutsOverlay), findsNothing);
    });
  });

  group('A5-5 Windows SMB vs Mac local NAS display', () {
    const smbStatus = MediaFolderStatus(
      kind: MediaFolderKind.smb,
      state: MediaFolderState.authorized,
      writable: true,
      embyRoot: '/mnt/media',
      smb: SmbMediaFolderConfig(
        host: '192.168.1.10',
        share: 'Media',
        embyRoot: '/mnt/media',
      ),
      credentialsConfigured: true,
    );

    const smbUnconfigured = MediaFolderStatus(
      kind: MediaFolderKind.smb,
      state: MediaFolderState.unconfigured,
      embyRoot: '/mnt/media',
    );

    const localAuthorized = MediaFolderStatus(
      kind: MediaFolderKind.local,
      state: MediaFolderState.authorized,
      writable: true,
      localRoot: '/Volumes/Media',
      embyRoot: '/mnt/media',
    );

    const localUnconfigured = MediaFolderStatus(
      kind: MediaFolderKind.local,
      state: MediaFolderState.unconfigured,
      embyRoot: '/mnt/media',
    );

    test('MediaFolderDisplay resolves SMB and local rules cleanly', () {
      final smbDisplay = MediaFolderDisplay.fromStatus(smbStatus);
      expect(smbDisplay.isSmb, isTrue);
      expect(smbDisplay.configured, isTrue);
      expect(smbDisplay.usesLocalFolderPicker, isFalse);
      expect(smbDisplay.statusLabel, 'SMB 已连接 · 可写');
      expect(smbDisplay.onboardingLabel, 'smb://192.168.1.10/Media · /mnt/media');
      expect(smbDisplay.onboardingLabel, isNot(contains('/Volumes/Media')));
      expect(smbDisplay.settingsSubtitle, isNot(contains('尚未授权本机目录')));
      expect(smbDisplay.settingsSubtitle, contains('smb://192.168.1.10/Media'));

      final smbUnconf = MediaFolderDisplay.fromStatus(smbUnconfigured);
      expect(smbUnconf.isSmb, isTrue);
      expect(smbUnconf.usesLocalFolderPicker, isFalse);
      expect(smbUnconf.statusLabel, '未配置 SMB');
      expect(smbUnconf.settingsSubtitle, isNot(contains('尚未授权本机目录')));
      expect(smbUnconf.settingsSubtitle, contains('尚未配置 SMB 共享'));

      final localDisp = MediaFolderDisplay.fromStatus(localAuthorized);
      expect(localDisp.isSmb, isFalse);
      expect(localDisp.usesLocalFolderPicker, isTrue);
      expect(localDisp.statusLabel, '已挂载 · 可写');
      expect(localDisp.onboardingLabel, '/Volumes/Media');

      final localUnconf = MediaFolderDisplay.fromStatus(localUnconfigured);
      expect(localUnconf.isSmb, isFalse);
      expect(localUnconf.usesLocalFolderPicker, isTrue);
      expect(localUnconf.settingsSubtitle, contains('尚未授权本机目录'));
    });

    testWidgets('EvOnboardingCard shows SMB path and never /Volumes/Media', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          child: const EvOnboardingCard(
            demoOverride: EvOnboardingSnapshot(
              userName: 'sfw',
              mediaFolder: smbStatus,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('smb://192.168.1.10/Media · /mnt/media'), findsOneWidget);
      expect(find.textContaining('/Volumes/Media'), findsNothing);
    });

    testWidgets(
      'EvSubtitlesSettingsPane hides local authorize button and copy for SMB',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            child: SingleChildScrollView(
              child: EvSubtitlesSettingsPane(
                prefs: const LocalPreferences(mediaFolder: smbStatus),
                mediaStatus: smbStatus,
                onUpdatePrefs: (_) async => true,
                onAuthorizeFolder: (_) async => true,
                onRecheckFolder: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('SMB 已连接 · 可写'), findsOneWidget);
        expect(find.textContaining('尚未授权本机目录'), findsNothing);
        expect(find.byKey(const Key('ev_subs_authorize_folder')), findsNothing);
        expect(find.byKey(const Key('ev_subs_smb_location')), findsOneWidget);
        expect(find.byKey(const Key('ev_subs_recheck_folder')), findsOneWidget);

        // Local unconfigured still shows Mac sandbox copy & authorize button
        await tester.pumpWidget(
          _wrap(
            child: SingleChildScrollView(
              child: EvSubtitlesSettingsPane(
                prefs: const LocalPreferences(mediaFolder: localUnconfigured),
                mediaStatus: localUnconfigured,
                onUpdatePrefs: (_) async => true,
                onAuthorizeFolder: (_) async => true,
                onRecheckFolder: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('尚未授权本机目录'), findsOneWidget);
        expect(find.byKey(const Key('ev_subs_authorize_folder')), findsOneWidget);
      },
    );
  });

  group('A5-5 Android TV settings sidebar hides downloads', () {
    testWidgets('hides downloads section when supportsDownloads is false', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final prefs = _FakePrefs(const LocalPreferences());
      final accounts = _FakeAccounts();
      final tvHost = _FakeHost(supportsDownloads: false);
      final deskHost = _FakeHost(supportsDownloads: true);

      // Android TV: supportsDownloads == false
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.big,
              child: EvScope(
                services: EmbyViewServices(
                  preferences: prefs,
                  accounts: accounts,
                  sessionId: 'a55-tv-settings',
                  host: tvHost,
                ),
                stage: EvStageController(),
                shell: EvShellController(),
                immersion: Immersion(),
                child: const EvSettingsPage(
                  initialSection: EvSettingsSection.downloads,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_settings_nav_downloads')), findsNothing);
      expect(find.byKey(const Key('ev_settings_nav_account')), findsOneWidget);

      // Desktop: supportsDownloads == true
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: MediaQuery(
            data: const MediaQueryData(size: Size(1440, 900)),
            child: EvThemeScope(
              themeMode: ThemeMode.cinema,
              sizeClass: EvSizeClass.desk,
              child: EvScope(
                services: EmbyViewServices(
                  preferences: prefs,
                  accounts: accounts,
                  sessionId: 'a55-desk-settings',
                  host: deskHost,
                ),
                stage: EvStageController(),
                shell: EvShellController(),
                immersion: Immersion(),
                child: const EvSettingsPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ev_settings_nav_downloads')), findsOneWidget);
    });
  });
}

class _FakeHost implements EmbyViewHost {
  _FakeHost({required bool supportsDownloads})
      : _snap = EmbyViewHostSnapshot(supportsDownloads: supportsDownloads);

  final EmbyViewHostSnapshot _snap;

  @override
  EmbyViewHostSnapshot get snapshot => _snap;

  @override
  Stream<EmbyViewHostSnapshot> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrefs implements EmbyViewPreferences {
  _FakePrefs(this._cur);
  LocalPreferences _cur;

  @override
  LocalPreferences get current => _cur;

  @override
  Stream<LocalPreferences> get changes => const Stream.empty();

  @override
  Future<void> update(LocalPreferences next) async => _cur = next;

  @override
  Future<MediaFolderStatus> mediaFolderStatus() async => _cur.mediaFolder;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAccounts implements EmbyViewAccounts {
  @override
  AccountSnapshot get snapshot =>
      const AccountSnapshot(phase: AccountPhase.signedOut);

  @override
  Stream<AccountSnapshot> get changes => const Stream.empty();

  @override
  Stream<ConnectionNoticeEvent> get connectionNotices => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
