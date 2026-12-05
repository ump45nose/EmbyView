import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _readRepoFile(String relativePath) {
  final file = File(relativePath);
  expect(file.existsSync(), isTrue, reason: 'Expected $relativePath to exist');
  return file.readAsStringSync();
}

String _stripCppComments(String source) {
  final withoutBlockComments = source.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  return withoutBlockComments.replaceAll(RegExp(r'//[^\n]*'), '');
}

void main() {
  group('Windows native host & CMake contracts (C2.5)', () {
    test('CMakeLists.txt builds EmbyView.exe with /W4 /WX and no exceptions', () {
      final cmake = _readRepoFile('windows/CMakeLists.txt');
      expect(cmake, contains('set(BINARY_NAME "EmbyView")'));
      expect(cmake, contains('/W4 /WX'));
      expect(cmake, contains('_HAS_EXCEPTIONS=0'));
      expect(cmake, contains('-D_CRT_SECURE_NO_WARNINGS'));
    });

    test('Runner.rc uses EmbyView metadata and maps 30000000+ build numbers safely', () {
      final rc = _readRepoFile('windows/runner/Runner.rc');
      expect(rc, contains('FLUTTER_VERSION_BUILD >= 30000000'));
      expect(rc, contains('65535'));
      expect(rc, contains('VALUE "ProductName", "EmbyView"'));
      expect(rc, contains('VALUE "OriginalFilename", "EmbyView.exe"'));
      expect(rc, contains('VALUE "CompanyName", "EmbyView"'));
      expect(rc, contains('VALUE "FileDescription", "EmbyView"'));
    });

    test('main.cpp implements single-instance forwarding and embyview/moonfin URL schemes without exceptions', () {
      final mainCpp = _readRepoFile('windows/runner/main.cpp');
      final code = _stripCppComments(mainCpp);

      expect(code, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));
      expect(code, contains(r'Local\\EmbyView.SingleInstance'));
      expect(code, contains('L"FLUTTER_RUNNER_WIN32_WINDOW"'));
      expect(code, contains('L"EmbyView"'));
      expect(code, contains('SW_RESTORE'));
      expect(code, contains('SendMessageTimeoutW'));
      expect(code, contains('WM_COPYDATA'));
      expect(code, contains('0x45564C41'));
      expect(code, contains(r'Software\\Classes\\'));
      expect(code, contains('L"embyview"'));
      expect(code, contains('L"moonfin"'));
    });

    test('win32_window.cpp creates borderless fullscreen window on primary monitor and preserves hbrBackground = 0', () {
      final win32Cpp = _readRepoFile('windows/runner/win32_window.cpp');
      final code = _stripCppComments(win32Cpp);

      expect(code, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));
      expect(code, contains('MONITOR_DEFAULTTOPRIMARY'));
      expect(code, contains('rcMonitor'));
      expect(code, contains('WS_POPUP'));
      expect(code, contains('WS_SYSMENU'));
      expect(code, contains('WS_MINIMIZEBOX'));
      expect(code, contains('window_class.hbrBackground = 0;'));
    });

    test('flutter_window registers embyview/windows_host, forwards WM_COPYDATA, and locks borderless fullscreen', () {
      final header = _readRepoFile('windows/runner/flutter_window.h');
      final cpp = _readRepoFile('windows/runner/flutter_window.cpp');
      final headerCode = _stripCppComments(header);
      final cppCode = _stripCppComments(cpp);

      expect(headerCode, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));
      expect(cppCode, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));

      expect(cppCode, contains('"embyview/windows_host"'));
      expect(cppCode, contains('"getLaunchArgs"'));
      expect(cppCode, contains('"exitProcess"'));
      expect(cppCode, contains('"onLaunchArgs"'));
      expect(cppCode, contains('WM_COPYDATA'));
      expect(cppCode, contains('0x45564C41'));
      expect(cppCode, contains('PostQuitMessage'));

      expect(cppCode, contains('WM_STYLECHANGING'));
      expect(cppCode, contains('WS_CAPTION'));
      expect(cppCode, contains('WS_THICKFRAME'));
      expect(cppCode, contains('WS_POPUP'));
      expect(cppCode, contains('WM_WINDOWPOSCHANGING'));
      expect(cppCode, contains('rcMonitor'));
      expect(cppCode, contains('IsIconic'));
    });
  });

  group('Windows installer packaging script contracts (C2.6)', () {
    test('build-windows.ps1 parses pubspec version/buildNumber, passes defines, and generates EmbyView Inno Setup', () {
      final script = _readRepoFile('build-windows.ps1');

      expect(script, contains(r'[switch]$SkipClean'));
      expect(script, contains('--enforce-lockfile'));
      expect(script, contains('30000000'));
      expect(script, contains('65535'));
      expect(script, contains(r'--build-name=$appVersion'));
      expect(script, contains(r'--build-number=$buildNumber'));
      expect(script, contains(r'--dart-define=EMBYVIEW_VERSION=$appVersion'));
      expect(script, contains(r'--dart-define=EMBYVIEW_COMMIT=$gitCommit'));
      expect(script, contains(r'--dart-define=DISTRIBUTION_CHANNEL=$distributionChannel'));

      expect(script, contains('EmbyView.exe'));
      expect(script, contains('embyview.generated.iss'));
      expect(script, contains(r'EmbyView_Windows_v$appVersion'));
      expect(script, contains(r'EmbyView_WindowsARM64_v$appVersion'));

      expect(script, contains(r'DefaultDirName={localappdata}\Programs\EmbyView'));
      expect(script, contains('PrivilegesRequired=lowest'));
      expect(script, contains('CloseApplications=yes'));
      expect(script, contains(r'Software\Microsoft\Windows\CurrentVersion\App Paths\EmbyView.exe'));
      expect(script, contains(r'Software\EmbyView'));
      expect(script, contains('BuildNumber'));
      expect(script, contains('InitializeSetup'));
      expect(script, contains('/ALLOWDOWNGRADE'));
      expect(script, isNot(contains('2B684544-2B56-47BE-B52F-6F7A94BCA4E1')));
    });
  });

  group('Windows GitHub Actions workflow contracts (C2.7)', () {
    test('.github/workflows/windows.yml builds x64 installer and uploads artifact', () {
      final workflow = _readRepoFile('.github/workflows/windows.yml');

      expect(workflow, contains('name: Windows Release'));
      expect(workflow, contains('workflow_dispatch:'));
      expect(workflow, contains('runs-on: windows-latest'));
      expect(workflow, contains('.github/workflows/build.yml'));
      expect(workflow, contains('FLUTTER_VERSION'));
      expect(workflow, contains('subosito/flutter-action@v2'));
      expect(workflow, contains('actions/cache@v4'));
      expect(workflow, contains(r'C:\vcpkg\installed\x64-windows'));
      expect(workflow, contains(r'vcpkg\archives'));
      expect(workflow, contains('choco install innosetup --no-progress -y'));
      expect(workflow, contains('./build-windows.ps1 -Architecture x64 -SkipClean'));
      expect(workflow, contains('git diff --exit-code -- pubspec.lock'));
      expect(workflow, contains('actions/upload-artifact@v6'));
      expect(workflow, contains('windows-release-x64-installer'));
      expect(workflow, contains('outputs/EmbyView_Windows_v*.exe'));
      expect(workflow, contains('outputs/SHA256SUMS'));
      expect(workflow, contains('retention-days: 14'));
    });
  });
}
