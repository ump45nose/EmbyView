#include "flutter_window.h"

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <cstdio>
#include <cwchar>
#include <optional>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
    g_hdr_display_channel;

// Posted after a nested WM_SIZE. WM_APP + 1 is native_game's.
constexpr UINT kResyncViewMessage = WM_APP + 2;
// Posted by embyview/windows_host exitProcess so teardown runs outside the
// engine's MethodChannel dispatch stack.
constexpr UINT kExitProcessMessage = WM_APP + 3;
// WM_COPYDATA tag carrying newline-delimited UTF-8 launch arguments from a
// secondary single-instance activation.
constexpr ULONG_PTR kLaunchArgsCopyDataTag = 0x45564C41;

std::vector<std::string> SplitLaunchArgsPayload(const std::string& payload) {
  std::vector<std::string> args;
  if (payload.empty()) {
    return args;
  }
  size_t start = 0;
  while (start <= payload.size()) {
    const size_t newline_pos = payload.find('\n', start);
    if (newline_pos == std::string::npos) {
      args.push_back(payload.substr(start));
      break;
    }
    args.push_back(payload.substr(start, newline_pos - start));
    start = newline_pos + 1;
  }
  return args;
}

int ParseExitCodeArgument(const flutter::EncodableValue* arguments) {
  if (arguments == nullptr) {
    return 0;
  }
  if (const auto* int_val = std::get_if<int32_t>(arguments)) {
    return static_cast<int>(*int_val);
  }
  if (const auto* int64_val = std::get_if<int64_t>(arguments)) {
    return static_cast<int>(*int64_val);
  }
  if (const auto* map_val = std::get_if<flutter::EncodableMap>(arguments)) {
    const auto it = map_val->find(flutter::EncodableValue("code"));
    if (it != map_val->end()) {
      if (const auto* int_val = std::get_if<int32_t>(&it->second)) {
        return static_cast<int>(*int_val);
      }
      if (const auto* int64_val = std::get_if<int64_t>(&it->second)) {
        return static_cast<int>(*int64_val);
      }
    }
  }
  return 0;
}

// Heartbeat that keeps the HDR companion windows in position - see the
// WM_TIMER note in RouteMessage. The id is 'HD', chosen not to collide with
// timers plugins set against the same window.
constexpr UINT_PTR kHdrSyncTimerId = 0x4844;
constexpr UINT kHdrSyncIntervalMs = 500;

struct HdrDisplayState {
  bool supported = false;
  bool enabled = false;
};

// Deliberately not guarded with `#if defined(DISPLAYCONFIG_DEVICE_INFO_...)`:
// those names are enumerators, not macros, so such a guard always fails and
// silently selects a stub. The legacy APIs have been in the SDK since Windows
// 10 1703, under this project's floor; the 24H2 ones need SDK 10.0.26100 to
// build and are only called on a build that has them.

// Windows 11 24H2, the first build with the HDR-specific display requests.
constexpr DWORD kFirstBuildWithHdrRequests = 26100;

// Whether the HDR-specific requests exist, decided by build: a 24H2 switch
// failing for a real reason must not fall back to the legacy request, which
// there can switch WCG instead of HDR. RtlGetVersion, because GetVersionEx
// reports what the manifest allows.
bool HasHdrDisplayRequests() {
  static const bool has_requests = [] {
    using RtlGetVersionFn = LONG(WINAPI*)(PRTL_OSVERSIONINFOW);
    HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (ntdll == nullptr) {
      return false;
    }
    auto rtl_get_version = reinterpret_cast<RtlGetVersionFn>(
        GetProcAddress(ntdll, "RtlGetVersion"));
    if (rtl_get_version == nullptr) {
      return false;
    }
    RTL_OSVERSIONINFOW version = {};
    version.dwOSVersionInfoSize = sizeof(version);
    if (rtl_get_version(&version) != 0) {
      return false;
    }
    return version.dwMajorVersion > 10 ||
           (version.dwMajorVersion == 10 &&
            version.dwBuildNumber >= kFirstBuildWithHdrRequests);
  }();
  return has_requests;
}

bool GetMonitorDeviceNameFromWindow(HWND hwnd, std::wstring* device_name) {
  if (device_name == nullptr) {
    return false;
  }

  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  if (monitor == nullptr) {
    return false;
  }

  MONITORINFOEXW info = {};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) {
    return false;
  }

  *device_name = info.szDevice;
  return true;
}

bool ResolveTargetForDeviceName(
    const std::wstring& device_name,
    DISPLAYCONFIG_PATH_TARGET_INFO* target_info) {
  if (target_info == nullptr) {
    return false;
  }

  UINT32 path_count = 0;
  UINT32 mode_count = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count,
                                  &mode_count) != ERROR_SUCCESS) {
    return false;
  }

  std::vector<DISPLAYCONFIG_PATH_INFO> paths(path_count);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(mode_count);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count, paths.data(),
                         &mode_count, modes.data(), nullptr) != ERROR_SUCCESS) {
    return false;
  }

  paths.resize(path_count);
  for (const auto& path : paths) {
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source_name = {};
    source_name.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source_name.header.size = sizeof(source_name);
    source_name.header.adapterId = path.sourceInfo.adapterId;
    source_name.header.id = path.sourceInfo.id;

    if (DisplayConfigGetDeviceInfo(&source_name.header) != ERROR_SUCCESS) {
      continue;
    }

    if (_wcsicmp(source_name.viewGdiDeviceName, device_name.c_str()) == 0) {
      *target_info = path.targetInfo;
      return true;
    }
  }

  return false;
}

bool QueryHdrStateForTarget(const DISPLAYCONFIG_PATH_TARGET_INFO& target_info,
                            HdrDisplayState* state) {
  if (state == nullptr) {
    return false;
  }

  // Windows 11 24H2 reports advanced color as enabled for an SDR display
  // running Auto Color Management or wide color gamut, so the legacy query
  // alone would call that display HDR. The v2 query names the active mode.
  if (HasHdrDisplayRequests()) {
    DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO_2 info2 = {};
    info2.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO_2;
    info2.header.size = sizeof(info2);
    info2.header.adapterId = target_info.adapterId;
    info2.header.id = target_info.id;
    if (DisplayConfigGetDeviceInfo(&info2.header) == ERROR_SUCCESS) {
      state->supported = info2.highDynamicRangeSupported != 0;
      state->enabled =
          info2.activeColorMode == DISPLAYCONFIG_ADVANCED_COLOR_MODE_HDR;
      return true;
    }
    // Falls back to the legacy query, made safe by its WCG check.
  }

  DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO info = {};
  info.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO;
  info.header.size = sizeof(info);
  info.header.adapterId = target_info.adapterId;
  info.header.id = target_info.id;
  if (DisplayConfigGetDeviceInfo(&info.header) != ERROR_SUCCESS) {
    return false;
  }

  state->supported = info.advancedColorSupported != 0;
  // Wide color gamut enforced means an SDR display under Auto Color
  // Management, not HDR. Builds before 24H2 have such displays too.
  state->enabled =
      info.advancedColorEnabled != 0 && info.wideColorEnforced == 0;
  return true;
}

// Empty when the display could not be read, which Dart reports as unknown
// rather than SDR.
std::optional<HdrDisplayState> QueryHdrStateForWindow(HWND hwnd) {
  std::wstring device_name;
  if (!GetMonitorDeviceNameFromWindow(hwnd, &device_name)) {
    return std::nullopt;
  }

  DISPLAYCONFIG_PATH_TARGET_INFO target_info = {};
  if (!ResolveTargetForDeviceName(device_name, &target_info)) {
    return std::nullopt;
  }

  HdrDisplayState state;
  if (!QueryHdrStateForTarget(target_info, &state)) {
    return std::nullopt;
  }

  return state;
}

bool SetHdrStateForWindow(HWND hwnd, bool enabled) {
  std::wstring device_name;
  if (!GetMonitorDeviceNameFromWindow(hwnd, &device_name)) {
    return false;
  }

  DISPLAYCONFIG_PATH_TARGET_INFO target_info = {};
  if (!ResolveTargetForDeviceName(device_name, &target_info)) {
    return false;
  }

  // On 24H2 advanced color also covers wide color gamut, so switching it can
  // leave an SDR display in WCG rather than HDR. A refusal of the
  // HDR-specific request is reported as one, not retried the legacy way.
  if (HasHdrDisplayRequests()) {
    DISPLAYCONFIG_SET_HDR_STATE hdr_request = {};
    hdr_request.header.type = DISPLAYCONFIG_DEVICE_INFO_SET_HDR_STATE;
    hdr_request.header.size = sizeof(hdr_request);
    hdr_request.header.adapterId = target_info.adapterId;
    hdr_request.header.id = target_info.id;
    hdr_request.enableHdr = enabled ? 1 : 0;
    return DisplayConfigSetDeviceInfo(&hdr_request.header) == ERROR_SUCCESS;
  }

  DISPLAYCONFIG_SET_ADVANCED_COLOR_STATE request = {};
  request.header.type = DISPLAYCONFIG_DEVICE_INFO_SET_ADVANCED_COLOR_STATE;
  request.header.size = sizeof(request);
  request.header.adapterId = target_info.adapterId;
  request.header.id = target_info.id;
  request.enableAdvancedColor = enabled ? 1 : 0;

  return DisplayConfigSetDeviceInfo(&request.header) == ERROR_SUCCESS;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             std::vector<std::string> launch_args)
    : project_(project), launch_args_(std::move(launch_args)) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  native_game_registrar_ = std::make_unique<flutter::PluginRegistrarWindows>(
      flutter_controller_->engine()->GetRegistrarForPlugin("NativeGame"));

  native_game_ = std::make_unique<NativeGame>(
      flutter_controller_->engine()->messenger(),
      native_game_registrar_->texture_registrar(),
      native_game_registrar_.get());

  hdr_video_registrar_ = std::make_unique<flutter::PluginRegistrarWindows>(
      flutter_controller_->engine()->GetRegistrarForPlugin("HdrVideo"));
  hdr_video_ = std::make_unique<HdrVideoWindow>(
      flutter_controller_->engine()->messenger(), hdr_video_registrar_.get(),
      GetHandle(), [this]() { UpdateHdrSyncTimer(); });

  hdr_overlay_ = std::make_unique<HdrOverlayWindow>(
      flutter_controller_->engine()->messenger(), GetHandle(),
      [this]() { UpdateHdrSyncTimer(); });

  if (!g_hdr_display_channel) {
    g_hdr_display_channel =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            flutter_controller_->engine()->messenger(), "moonfin/hdr_display",
            &flutter::StandardMethodCodec::GetInstance());
  }

  g_hdr_display_channel->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& method_call,
             std::unique_ptr<
                 flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto& method = method_call.method_name();

        if (method == "getHdrState") {
          const auto state = QueryHdrStateForWindow(GetHandle());
          if (!state) {
            result->Success();
            return;
          }
          flutter::EncodableMap payload;
          payload[flutter::EncodableValue("supported")] =
              flutter::EncodableValue(state->supported);
          payload[flutter::EncodableValue("enabled")] =
              flutter::EncodableValue(state->enabled);
          result->Success(flutter::EncodableValue(payload));
          return;
        }

        if (method == "setHdrEnabled") {
          bool enabled = false;
          if (const auto* bool_arg =
                  std::get_if<bool>(method_call.arguments())) {
            enabled = *bool_arg;
          } else if (const auto* args =
                         std::get_if<flutter::EncodableMap>(
                             method_call.arguments())) {
            const auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<bool>(&it->second)) {
                enabled = *value;
              }
            }
          }

          const bool ok = SetHdrStateForWindow(GetHandle(), enabled);
          result->Success(flutter::EncodableValue(ok));
          return;
        }

        result->NotImplemented();
      });

  windows_host_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "embyview/windows_host",
          &flutter::StandardMethodCodec::GetInstance());

  windows_host_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& method_call,
             std::unique_ptr<
                 flutter::MethodResult<flutter::EncodableValue>> result) {
        const auto& method = method_call.method_name();

        if (method == "getLaunchArgs") {
          result->Success(flutter::EncodableValue(BuildLaunchArgsPayload()));
          return;
        }

        if (method == "isBackKeyPressed") {
          const auto* vk = std::get_if<int32_t>(method_call.arguments());
          const bool pressed =
              vk && (*vk == VK_ESCAPE || *vk == VK_BROWSER_BACK) &&
              (::GetAsyncKeyState(*vk) & 0x8000) != 0;
          result->Success(flutter::EncodableValue(pressed));
          return;
        }

        if (method == "exitProcess") {
          const int exit_code = ParseExitCodeArgument(method_call.arguments());
          result->Success();
          HWND hwnd = GetHandle();
          if (hwnd != nullptr) {
            ::PostMessageW(hwnd, kExitProcessMessage,
                           static_cast<WPARAM>(exit_code), 0);
          } else {
            ::PostQuitMessage(exit_code);
          }
          return;
        }

        result->NotImplemented();
      });

  smb_channel_ = std::make_unique<WindowsSmbChannel>(
      flutter_controller_->engine()->messenger());

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::UpdateHdrSyncTimer() {
  const bool needed =
      (hdr_video_ != nullptr && hdr_video_->NeedsPositionSync()) ||
      (hdr_overlay_ != nullptr && hdr_overlay_->NeedsPositionSync());
  if (needed == hdr_sync_timer_running_) {
    return;
  }
  if (needed) {
    // Half-second heartbeat for the HDR windows' position sync - see the
    // WM_TIMER note in MessageHandler.
    SetTimer(GetHandle(), kHdrSyncTimerId, kHdrSyncIntervalMs, nullptr);
  } else {
    KillTimer(GetHandle(), kHdrSyncTimerId);
  }
  hdr_sync_timer_running_ = needed;
}

void FlutterWindow::OnDestroy() {
  KillTimer(GetHandle(), kHdrSyncTimerId);
  hdr_sync_timer_running_ = false;
  g_hdr_display_channel = nullptr;
  windows_host_channel_ = nullptr;
  smb_channel_ = nullptr;
  native_game_ = nullptr;
  native_game_registrar_ = nullptr;
  smb_channel_ = nullptr;
  hdr_overlay_ = nullptr;
  hdr_video_ = nullptr;
  hdr_video_registrar_ = nullptr;

  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SizeChildToClientArea() {
  if (IsIconic(GetHandle())) {
    return;
  }
  const RECT frame = GetClientArea();
  SizeChildContent(frame.right, frame.bottom);
}

void FlutterWindow::TerminateCleanly(int exit_code) noexcept {
  ::AllowSetForegroundWindow(ASFW_ANY);
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    KillTimer(hwnd, kHdrSyncTimerId);
    hdr_sync_timer_running_ = false;
    ::ShowWindow(hwnd, SW_HIDE);
  }
  smb_channel_ = nullptr;
  hdr_overlay_ = nullptr;
  hdr_video_ = nullptr;
  std::fflush(nullptr);
  ::TerminateProcess(::GetCurrentProcess(), static_cast<UINT>(exit_code));
}

flutter::EncodableList FlutterWindow::BuildLaunchArgsPayload() const {
  flutter::EncodableList payload;
  payload.reserve(launch_args_.size());
  for (const auto& arg : launch_args_) {
    payload.emplace_back(arg);
  }
  return payload;
}

void FlutterWindow::HandleLaunchArgsCopyData(const COPYDATASTRUCT* copy_data) {
  std::string raw_payload;
  if (copy_data != nullptr && copy_data->lpData != nullptr &&
      copy_data->cbData > 0) {
    raw_payload.assign(static_cast<const char*>(copy_data->lpData),
                       static_cast<size_t>(copy_data->cbData));
  }
  launch_args_ = SplitLaunchArgsPayload(raw_payload);

  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    if (::IsIconic(hwnd)) {
      ::ShowWindow(hwnd, SW_RESTORE);
    } else {
      ::ShowWindow(hwnd, SW_SHOW);
    }
    ::SetForegroundWindow(hwnd);
  }

  if (windows_host_channel_) {
    windows_host_channel_->InvokeMethod(
        "onLaunchArgs",
        std::make_unique<flutter::EncodableValue>(BuildLaunchArgsPayload()));
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kExitProcessMessage) {
    TerminateCleanly(static_cast<int>(wparam));
    return 0;
  }
  if (message == WM_DESTROY) {
    TerminateCleanly(0);
    return 0;
  }
  if (message == kResyncViewMessage) {
    SizeChildToClientArea();
    return 0;
  }
  if (message != WM_SIZE) {
    return RouteMessage(hwnd, message, wparam, lparam);
  }

  // The engine pumps its task queue while answering a child resize, so a task
  // that resizes the window re-enters here. A nested resize leaves the engine
  // with a stale target (white, half-size or corner-drawn UI), so the child
  // is sized once, after both have unwound.
  ++size_depth_;
  LRESULT result = 0;
  if (size_depth_ == 1) {
    result = RouteMessage(hwnd, message, wparam, lparam);
  } else {
    nested_size_ = true;
    if (flutter_controller_) {
      result = flutter_controller_
                   ->HandleTopLevelWindowProc(hwnd, message, wparam, lparam)
                   .value_or(0);
    }
  }
  if (--size_depth_ == 0 && nested_size_) {
    nested_size_ = false;
    PostMessage(hwnd, kResyncViewMessage, 0, 0);
  }
  return result;
}

LRESULT
FlutterWindow::RouteMessage(HWND hwnd, UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  if (message == WM_COPYDATA && lparam != 0) {
    const auto* copy_data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (copy_data->dwData == kLaunchArgsCopyDataTag) {
      HandleLaunchArgsCopyData(copy_data);
      return TRUE;
    }
  }

  // Keep the runner locked to borderless fullscreen so Dart's window_manager
  // geometry restoration cannot flash a 1280x720 titled frame or trigger a
  // secondary swapchain rebuild.
  if (message == WM_STYLECHANGING &&
      wparam == static_cast<WPARAM>(GWL_STYLE) && lparam != 0) {
    auto* style_struct = reinterpret_cast<STYLESTRUCT*>(lparam);
    style_struct->styleNew =
        (style_struct->styleNew &
         ~static_cast<DWORD>(WS_CAPTION | WS_THICKFRAME)) |
        static_cast<DWORD>(WS_POPUP);
    return 0;
  }

  if (message == WM_WINDOWPOSCHANGING && lparam != 0 && !::IsIconic(hwnd)) {
    auto* window_pos = reinterpret_cast<WINDOWPOS*>(lparam);
    const bool hiding = (window_pos->flags & SWP_HIDEWINDOW) != 0;
    const bool wants_move_or_size =
        (window_pos->flags & (SWP_NOMOVE | SWP_NOSIZE)) !=
        (SWP_NOMOVE | SWP_NOSIZE);
    if (!hiding && wants_move_or_size) {
      HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO monitor_info = {};
      monitor_info.cbSize = sizeof(monitor_info);
      if (monitor != nullptr && ::GetMonitorInfoW(monitor, &monitor_info)) {
        window_pos->x = static_cast<int>(monitor_info.rcMonitor.left);
        window_pos->y = static_cast<int>(monitor_info.rcMonitor.top);
        window_pos->cx = static_cast<int>(monitor_info.rcMonitor.right -
                                          monitor_info.rcMonitor.left);
        window_pos->cy = static_cast<int>(monitor_info.rcMonitor.bottom -
                                          monitor_info.rcMonitor.top);
        window_pos->flags &= ~static_cast<UINT>(SWP_NOMOVE | SWP_NOSIZE);
      }
    }
  }

  // Ahead of the plugin dispatch, deliberately: the registered-delegate chain
  // stops at the first plugin that claims a message, and window_manager
  // registers before these windows exist, so a delegate never sees
  // WM_WINDOWPOSCHANGED. The timer is the fallback for a lost message;
  // wparam-checked because plugins may set their own timers on this window.
  if (message == WM_WINDOWPOSCHANGED ||
      (message == WM_TIMER && wparam == kHdrSyncTimerId)) {
    if (hdr_overlay_) {
      hdr_overlay_->SyncPosition();
    }
    if (hdr_video_) {
      hdr_video_->SyncPosition();
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == WM_CLOSE) {
    ::AllowSetForegroundWindow(ASFW_ANY);
    ::PostMessageW(hwnd, kExitProcessMessage, 0, 0);
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
