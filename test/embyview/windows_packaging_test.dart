import 'dart:io';
import 'dart:typed_data';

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

      final messageLoopIndex = code.indexOf('::GetMessage(');
      final terminateIndex = code.indexOf('window.TerminateCleanly(');
      final coUninitIndex = code.lastIndexOf('::CoUninitialize()');
      expect(messageLoopIndex, greaterThanOrEqualTo(0));
      expect(terminateIndex, greaterThan(messageLoopIndex));
      expect(coUninitIndex, greaterThan(terminateIndex));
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

    test('flutter_window.cpp tears down plugin channels/registrars before flutter_controller_ and handles WM_CLOSE safely', () {
      final cppCode = _stripCppComments(_readRepoFile('windows/runner/flutter_window.cpp'));

      final onDestroyMatch = RegExp(
        r'void FlutterWindow::OnDestroy\(\)\s*\{([\s\S]*?)\n\}',
      ).firstMatch(cppCode);
      expect(onDestroyMatch, isNotNull, reason: 'Expected FlutterWindow::OnDestroy()');
      final onDestroyBody = onDestroyMatch!.group(1)!;

      final teardownOrder = [
        'g_hdr_display_channel = nullptr;',
        'windows_host_channel_ = nullptr;',
        'smb_channel_ = nullptr;',
        'native_game_ = nullptr;',
        'native_game_registrar_ = nullptr;',
        'hdr_overlay_ = nullptr;',
        'hdr_video_ = nullptr;',
        'hdr_video_registrar_ = nullptr;',
        'flutter_controller_ = nullptr;',
      ];
      var lastIndex = -1;
      for (final stmt in teardownOrder) {
        final idx = onDestroyBody.indexOf(stmt);
        expect(idx, greaterThan(lastIndex), reason: 'Expected "$stmt" after index $lastIndex in OnDestroy()');
        lastIndex = idx;
      }

      expect(cppCode, contains('AllowSetForegroundWindow(ASFW_ANY)'));
      expect(cppCode, contains('TerminateCleanly'));
      expect(cppCode, contains('TerminateProcess'));
      expect(
        cppCode,
        matches(
          RegExp(
            r'if\s*\(\s*message\s*==\s*kExitProcessMessage\s*\)\s*\{[^}]*TerminateCleanly\(',
          ),
        ),
      );
      expect(
        cppCode,
        matches(
          RegExp(
            r'if\s*\(\s*message\s*==\s*WM_DESTROY\s*\)\s*\{[^}]*TerminateCleanly\(',
          ),
        ),
      );
      expect(cppCode, contains('message == WM_CLOSE'));
      expect(cppCode, contains('PostMessageW(hwnd, kExitProcessMessage, 0, 0)'));

      final terminateMatch = RegExp(
        r'void FlutterWindow::TerminateCleanly\([^)]*\)\s*noexcept\s*\{([\s\S]*?)\n\}',
      ).firstMatch(cppCode);
      expect(terminateMatch, isNotNull, reason: 'Expected FlutterWindow::TerminateCleanly()');
      expect(terminateMatch!.group(1)!, contains('smb_channel_ = nullptr;'));
    });

    test('WindowsSmbChannel implements embyview/smb without C++ exceptions and wires into runner CMake/FlutterWindow', () {
      final runnerCmake = _readRepoFile('windows/runner/CMakeLists.txt');
      expect(runnerCmake, contains('"smb_channel.cpp"'));
      expect(runnerCmake, contains('"mpr.lib"'));
      expect(runnerCmake, contains('"ole32.lib"'));

      final windowHeader = _stripCppComments(_readRepoFile('windows/runner/flutter_window.h'));
      final windowCpp = _stripCppComments(_readRepoFile('windows/runner/flutter_window.cpp'));
      expect(windowHeader, contains('#include "smb_channel.h"'));
      expect(windowHeader, contains('std::unique_ptr<WindowsSmbChannel> smb_channel_;'));
      expect(windowCpp, contains('std::make_unique<WindowsSmbChannel>('));

      final smbHeader = _stripCppComments(_readRepoFile('windows/runner/smb_channel.h'));
      final smbCpp = _stripCppComments(_readRepoFile('windows/runner/smb_channel.cpp'));

      expect(smbHeader, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));
      expect(smbCpp, isNot(matches(RegExp(r'\b(try|catch|throw)\b'))));
      expect(smbHeader, isNot(contains('std::get<')));
      expect(smbCpp, isNot(contains('std::get<')));

      expect(smbHeader, contains('void Stop() noexcept;'));
      expect(smbCpp, contains('"embyview/smb"'));
      for (final method in [
        '"open"',
        '"close"',
        '"type"',
        '"list"',
        '"read"',
        '"isWritable"',
        '"mkdir"',
        '"writeAtomic"',
        '"rename"',
        '"delete"',
      ]) {
        expect(smbCpp, contains(method), reason: 'Expected SMB method $method');
      }
      for (final code in ['"path"', '"denied"', '"read_only"', '"closed"', '"unavailable"']) {
        expect(smbCpp, contains(code), reason: 'Expected SMB error code $code');
      }
      expect(smbCpp, contains('WNetAddConnection2W'));
      expect(smbCpp, contains('WNetCancelConnection2W'));
      expect(smbCpp, contains('ERROR_SESSION_CREDENTIAL_CONFLICT'));
      expect(smbCpp, contains('FILE_ATTRIBUTE_REPARSE_POINT'));
      expect(smbCpp, contains('FILE_FLAG_OPEN_REPARSE_POINT'));
      expect(smbCpp, contains('GetFileInformationByHandle'));
      expect(smbCpp, contains('FlushFileBuffers'));
      expect(smbCpp, contains('MoveFileExW'));
      expect(smbCpp, contains('SecureZeroMemory'));
    });

    test('windows/runner/resources/app_icon.ico is a valid multi-size PNG-in-ICO', () {
      final file = File('windows/runner/resources/app_icon.ico');
      expect(file.existsSync(), isTrue);
      final bytes = file.readAsBytesSync();
      expect(bytes.length, greaterThan(6 + 16 * 6));

      final data = ByteData.sublistView(bytes);
      final reserved = data.getUint16(0, Endian.little);
      final type = data.getUint16(2, Endian.little);
      final count = data.getUint16(4, Endian.little);
      expect(reserved, 0);
      expect(type, 1);
      expect(count, greaterThanOrEqualTo(6));

      const pngSig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      final dims = <int>[];
      for (var i = 0; i < count; i++) {
        final entryOffset = 6 + i * 16;
        final w = bytes[entryOffset];
        final h = bytes[entryOffset + 1];
        expect(w, h, reason: 'Icon entry $i should be square');
        dims.add(w == 0 ? 256 : w);

        final size = data.getUint32(entryOffset + 8, Endian.little);
        final imgOffset = data.getUint32(entryOffset + 12, Endian.little);
        expect(size, greaterThan(pngSig.length));
        expect(imgOffset + size, lessThanOrEqualTo(bytes.length));
        expect(
          bytes.sublist(imgOffset, imgOffset + pngSig.length),
          equals(pngSig),
          reason: 'Icon entry $i (${dims.last}px) should embed PNG data',
        );
      }
      expect(dims, containsAll([16, 32, 48, 64, 128, 256]));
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
