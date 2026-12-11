#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <appmodel.h>

#include <cwchar>
#include <string>
#include <utility>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\EmbyView.SingleInstance";
constexpr wchar_t kMainWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
constexpr wchar_t kMainWindowTitle[] = L"EmbyView";
constexpr ULONG_PTR kLaunchArgsCopyDataTag = 0x45564C41;

class ScopedHandle {
 public:
  explicit ScopedHandle(HANDLE handle) : handle_(handle) {}
  ~ScopedHandle() {
    if (handle_ != nullptr) {
      ::CloseHandle(handle_);
    }
  }

  ScopedHandle(const ScopedHandle&) = delete;
  ScopedHandle& operator=(const ScopedHandle&) = delete;

  HANDLE get() const { return handle_; }

 private:
  HANDLE handle_;
};

bool IsPackaged() {
  UINT32 length = 0;
  return ::GetCurrentPackageFullName(&length, nullptr) !=
         APPMODEL_ERROR_NO_PACKAGE;
}

// Registers a custom URL scheme for the current user, pointing at this
// executable. Written on every launch so a moved or updated install keeps
// working. HKCU needs no elevation and no installer step.
void RegisterUrlScheme(const wchar_t* scheme, const wchar_t* description) {
  wchar_t exe_path[MAX_PATH];
  if (::GetModuleFileNameW(nullptr, exe_path, MAX_PATH) == 0) {
    return;
  }
  const std::wstring command = L"\"" + std::wstring(exe_path) + L"\" \"%1\"";
  const std::wstring key_path = std::wstring(L"Software\\Classes\\") + scheme;

  HKEY scheme_key = nullptr;
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, key_path.c_str(), 0, nullptr, 0,
                        KEY_WRITE, nullptr, &scheme_key,
                        nullptr) != ERROR_SUCCESS) {
    return;
  }
  const DWORD description_bytes =
      static_cast<DWORD>((std::wcslen(description) + 1) * sizeof(wchar_t));
  ::RegSetValueExW(scheme_key, nullptr, 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(description),
                   description_bytes);
  const wchar_t empty[] = L"";
  ::RegSetValueExW(scheme_key, L"URL Protocol", 0, REG_SZ,
                   reinterpret_cast<const BYTE*>(empty), sizeof(empty));

  HKEY command_key = nullptr;
  if (::RegCreateKeyExW(scheme_key, L"shell\\open\\command", 0, nullptr, 0,
                        KEY_WRITE, nullptr, &command_key,
                        nullptr) == ERROR_SUCCESS) {
    ::RegSetValueExW(
        command_key, nullptr, 0, REG_SZ,
        reinterpret_cast<const BYTE*>(command.c_str()),
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
    ::RegCloseKey(command_key);
  }
  ::RegCloseKey(scheme_key);
}

std::string JoinCommandLineArguments(const std::vector<std::string>& args) {
  std::string joined;
  for (size_t i = 0; i < args.size(); ++i) {
    if (i > 0) {
      joined.push_back('\n');
    }
    joined.append(args[i]);
  }
  return joined;
}

void ForwardLaunchToExistingInstance(const std::vector<std::string>& args) {
  HWND existing_window = nullptr;
  for (int attempt = 0; attempt < 10; ++attempt) {
    existing_window = ::FindWindowW(kMainWindowClassName, kMainWindowTitle);
    if (existing_window != nullptr) {
      break;
    }
    ::Sleep(50);
  }
  if (existing_window == nullptr) {
    return;
  }

  if (::IsIconic(existing_window)) {
    ::ShowWindow(existing_window, SW_RESTORE);
  } else {
    ::ShowWindow(existing_window, SW_SHOW);
  }

  DWORD target_pid = 0;
  ::GetWindowThreadProcessId(existing_window, &target_pid);
  if (target_pid != 0) {
    ::AllowSetForegroundWindow(target_pid);
  }
  ::SetForegroundWindow(existing_window);

  const std::string payload = JoinCommandLineArguments(args);
  COPYDATASTRUCT cds = {};
  cds.dwData = kLaunchArgsCopyDataTag;
  cds.cbData = static_cast<DWORD>(payload.size());
  cds.lpData = payload.empty() ? nullptr : const_cast<char*>(payload.data());

  DWORD_PTR send_result = 0;
  ::SendMessageTimeoutW(existing_window, WM_COPYDATA, 0,
                        reinterpret_cast<LPARAM>(&cds), SMTO_ABORTIFHUNG, 3000,
                        &send_result);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();

  ScopedHandle single_instance_mutex(
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName));
  if (single_instance_mutex.get() != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    ForwardLaunchToExistingInstance(command_line_arguments);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Registry writes from a packaged app land in a private per-app hive, so the
  // Store build gets its protocols from protocol_activation in pubspec.yaml.
  if (!IsPackaged()) {
    RegisterUrlScheme(L"embyview", L"URL:EmbyView");
    RegisterUrlScheme(L"moonfin", L"URL:Moonfin");
  }

  flutter::DartProject project(L"data");
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  project.set_dart_entrypoint_arguments(command_line_arguments);

  FlutterWindow window(project, std::move(command_line_arguments));
  Win32Window::Point origin(0, 0);
  Win32Window::Size size(1280, 720);
  if (!window.Create(kMainWindowTitle, origin, size)) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg = {};
  while (::GetMessage(&msg, nullptr, 0, 0) > 0) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  const int exit_code =
      (msg.message == WM_QUIT) ? static_cast<int>(msg.wParam) : EXIT_SUCCESS;
  window.TerminateCleanly(exit_code);

  ::CoUninitialize();
  return static_cast<int>(msg.wParam);
}
