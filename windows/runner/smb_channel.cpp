#include "smb_channel.h"

#include <windows.h>
#include <winnetwk.h>
#include <objbase.h>

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <optional>
#include <utility>

namespace {

constexpr const char* kChannelName = "embyview/smb";
constexpr int64_t kDefaultSmbPort = 445;
constexpr size_t kIoChunkSize = 65536;
constexpr size_t kExtendedPathThreshold = 240;

void ReplyError(flutter::MethodResult<flutter::EncodableValue>* result,
                const char* code) {
  result->Error(code, "", flutter::EncodableValue());
}

bool Utf8ToUtf16(const std::string& utf8, std::wstring* out) {
  out->clear();
  if (utf8.empty()) {
    return true;
  }
  if (utf8.size() > static_cast<size_t>(std::numeric_limits<int>::max())) {
    return false;
  }
  const int src_len = static_cast<int>(utf8.size());
  const int required = ::MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, utf8.data(), src_len, nullptr, 0);
  if (required <= 0) {
    return false;
  }
  out->resize(static_cast<size_t>(required));
  const int converted = ::MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, utf8.data(), src_len, out->data(),
      required);
  if (converted != required) {
    out->clear();
    return false;
  }
  return true;
}

bool Utf16ToUtf8(const wchar_t* utf16, std::string* out) {
  out->clear();
  if (utf16 == nullptr || utf16[0] == L'\0') {
    return true;
  }
  const size_t wide_len = ::wcslen(utf16);
  if (wide_len > static_cast<size_t>(std::numeric_limits<int>::max())) {
    return false;
  }
  const int src_len = static_cast<int>(wide_len);
  const int required = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16, src_len, nullptr, 0, nullptr,
      nullptr);
  if (required <= 0) {
    return false;
  }
  out->resize(static_cast<size_t>(required));
  const int converted = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16, src_len, out->data(), required,
      nullptr, nullptr);
  if (converted != required) {
    out->clear();
    return false;
  }
  return true;
}

bool TryGetString(const flutter::EncodableMap& args, const char* key,
                  std::string* out) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return false;
  }
  const auto* val = std::get_if<std::string>(&it->second);
  if (val == nullptr) {
    return false;
  }
  *out = *val;
  return true;
}

bool TryGetInt64(const flutter::EncodableMap& args, const char* key,
                 int64_t* out) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return false;
  }
  if (const auto* v32 = std::get_if<int32_t>(&it->second)) {
    *out = static_cast<int64_t>(*v32);
    return true;
  }
  if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
    *out = *v64;
    return true;
  }
  return false;
}

bool TryGetOptionalInt64(const flutter::EncodableMap& args, const char* key,
                         std::optional<int64_t>* out) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end() || it->second.IsNull()) {
    *out = std::nullopt;
    return true;
  }
  if (const auto* v32 = std::get_if<int32_t>(&it->second)) {
    *out = static_cast<int64_t>(*v32);
    return true;
  }
  if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
    *out = *v64;
    return true;
  }
  return false;
}

bool TryGetOptionalBool(const flutter::EncodableMap& args, const char* key,
                        bool default_value, bool* out) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end() || it->second.IsNull()) {
    *out = default_value;
    return true;
  }
  const auto* val = std::get_if<bool>(&it->second);
  if (val == nullptr) {
    return false;
  }
  *out = *val;
  return true;
}

bool TryGetBytes(const flutter::EncodableMap& args, const char* key,
                 const std::vector<uint8_t>** out) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return false;
  }
  const auto* val = std::get_if<std::vector<uint8_t>>(&it->second);
  if (val == nullptr) {
    return false;
  }
  *out = val;
  return true;
}

bool IsValidHost(const std::string& host) {
  if (host.empty()) {
    return false;
  }
  for (const char ch : host) {
    const unsigned char uch = static_cast<unsigned char>(ch);
    if (uch <= 32 || ch == '/' || ch == '\\' || ch == '@') {
      return false;
    }
  }
  return true;
}

bool ParseRelativeParts(const std::string& path,
                        std::vector<std::wstring>* out) {
  out->clear();
  if (path.empty() || path == ".") {
    return true;
  }
  size_t pos = 0;
  while (true) {
    const size_t slash = path.find('/', pos);
    const std::string piece =
        slash == std::string::npos ? path.substr(pos)
                                   : path.substr(pos, slash - pos);
    if (piece.empty() || piece == "." || piece == "..") {
      out->clear();
      return false;
    }
    const char last = piece.back();
    if (last == '.' || last == ' ') {
      out->clear();
      return false;
    }
    for (const char ch : piece) {
      const unsigned char uch = static_cast<unsigned char>(ch);
      if (ch == '\\' || ch == ':' || uch < 32) {
        out->clear();
        return false;
      }
    }
    std::wstring wide_piece;
    if (!Utf8ToUtf16(piece, &wide_piece)) {
      out->clear();
      return false;
    }
    out->push_back(std::move(wide_piece));
    if (slash == std::string::npos) {
      break;
    }
    pos = slash + 1;
  }
  return true;
}

bool ParseShareName(const std::string& share, std::wstring* out) {
  if (share.empty() || share == ".") {
    return false;
  }
  std::vector<std::wstring> parts;
  if (!ParseRelativeParts(share, &parts) || parts.size() != 1) {
    return false;
  }
  *out = std::move(parts[0]);
  return true;
}

bool GenerateGuidString(std::string* out) {
  GUID guid = {};
  if (FAILED(::CoCreateGuid(&guid))) {
    return false;
  }
  char buffer[64] = {};
  const int written = std::snprintf(
      buffer, sizeof(buffer),
      "%08lx-%04x-%04x-%02x%02x-%02x%02x%02x%02x%02x%02x",
      static_cast<unsigned long>(guid.Data1),
      static_cast<unsigned int>(guid.Data2),
      static_cast<unsigned int>(guid.Data3),
      static_cast<unsigned int>(guid.Data4[0]),
      static_cast<unsigned int>(guid.Data4[1]),
      static_cast<unsigned int>(guid.Data4[2]),
      static_cast<unsigned int>(guid.Data4[3]),
      static_cast<unsigned int>(guid.Data4[4]),
      static_cast<unsigned int>(guid.Data4[5]),
      static_cast<unsigned int>(guid.Data4[6]),
      static_cast<unsigned int>(guid.Data4[7]));
  if (written <= 0 || static_cast<size_t>(written) >= sizeof(buffer)) {
    return false;
  }
  out->assign(buffer, static_cast<size_t>(written));
  return true;
}

bool GenerateTempFileName(std::wstring* out) {
  std::string guid;
  if (!GenerateGuidString(&guid)) {
    return false;
  }
  std::wstring wide_guid;
  if (!Utf8ToUtf16(guid, &wide_guid)) {
    return false;
  }
  *out = L".embyview-" + wide_guid + L".tmp";
  return true;
}

bool IsMissingWin32Error(DWORD err) {
  return err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND;
}

bool IsWriteDeniedError(DWORD err) {
  return err == ERROR_ACCESS_DENIED || err == ERROR_WRITE_PROTECT ||
         err == ERROR_NETWORK_ACCESS_DENIED;
}

const char* MapWin32Error(DWORD err) {
  switch (err) {
    case ERROR_ACCESS_DENIED:
    case ERROR_NETWORK_ACCESS_DENIED:
    case ERROR_INVALID_PASSWORD:
    case ERROR_NO_SUCH_LOGON_SESSION:
    case ERROR_WRONG_PASSWORD:
    case ERROR_LOGON_FAILURE:
    case ERROR_ACCOUNT_RESTRICTION:
    case ERROR_PASSWORD_EXPIRED:
    case ERROR_ACCOUNT_DISABLED:
    case ERROR_ACCOUNT_LOCKED_OUT:
      return "denied";
    case ERROR_WRITE_PROTECT:
      return "read_only";
    case ERROR_INVALID_NAME:
    case ERROR_BAD_PATHNAME:
    case ERROR_FILENAME_EXCED_RANGE:
    case ERROR_CANT_ACCESS_FILE:
    case ERROR_CANT_RESOLVE_FILENAME:
    case ERROR_REPARSE_TAG_INVALID:
      return "path";
    default:
      return "unavailable";
  }
}

const char* KindFromAttributes(DWORD attrs) {
  if ((attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return "other";
  }
  if ((attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return "directory";
  }
  return "file";
}

std::wstring ToWin32UncPath(const std::wstring& unc_path) {
  if (unc_path.size() >= kExtendedPathThreshold && unc_path.size() > 2 &&
      unc_path[0] == L'\\' && unc_path[1] == L'\\') {
    return L"\\\\?\\UNC\\" + unc_path.substr(2);
  }
  return unc_path;
}

std::wstring BuildUncPath(const std::wstring& unc_share,
                          const std::vector<std::wstring>& segments,
                          size_t count) {
  std::wstring full = unc_share;
  for (size_t i = 0; i < count; ++i) {
    full.push_back(L'\\');
    full.append(segments[i]);
  }
  return ToWin32UncPath(full);
}

enum class AttrQueryStatus {
  kOk,
  kMissing,
  kError,
};

struct AttrQueryResult {
  AttrQueryStatus status = AttrQueryStatus::kError;
  DWORD attrs = 0;
  DWORD win32_error = NO_ERROR;
};

AttrQueryResult QueryAttributes(const std::wstring& path) {
  WIN32_FILE_ATTRIBUTE_DATA data = {};
  if (::GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &data)) {
    return AttrQueryResult{AttrQueryStatus::kOk, data.dwFileAttributes,
                           NO_ERROR};
  }
  const DWORD err = ::GetLastError();
  if (IsMissingWin32Error(err)) {
    return AttrQueryResult{AttrQueryStatus::kMissing, 0, err};
  }
  return AttrQueryResult{AttrQueryStatus::kError, 0, err};
}

enum class AncestorCheckStatus {
  kOk,
  kMissing,
  kError,
};

struct AncestorCheckResult {
  AncestorCheckStatus status = AncestorCheckStatus::kOk;
  const char* error_code = "unavailable";
};

// Verifies every directory prefix from share root through |count| segments
// exists, is a directory, and is not a reparse point.
AncestorCheckResult VerifyDirectoryChain(
    const std::wstring& unc_share, const std::vector<std::wstring>& segments,
    size_t start_count, size_t end_count_inclusive) {
  for (size_t i = start_count; i <= end_count_inclusive; ++i) {
    const std::wstring prefix = BuildUncPath(unc_share, segments, i);
    const AttrQueryResult attr = QueryAttributes(prefix);
    if (attr.status == AttrQueryStatus::kMissing) {
      return AncestorCheckResult{AncestorCheckStatus::kMissing, "unavailable"};
    }
    if (attr.status == AttrQueryStatus::kError) {
      return AncestorCheckResult{AncestorCheckStatus::kError,
                                 MapWin32Error(attr.win32_error)};
    }
    if ((attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (attr.attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      return AncestorCheckResult{AncestorCheckStatus::kError, "path"};
    }
  }
  return AncestorCheckResult{AncestorCheckStatus::kOk, ""};
}

struct ListResult {
  bool ok = false;
  const char* error_code = "unavailable";
  flutter::EncodableList entries;
};

ListResult ListDirectoryEntries(const std::wstring& unc_share,
                                const std::vector<std::wstring>& all_segments) {
  ListResult out;
  if (all_segments.size() > 1) {
    const AncestorCheckResult anc =
        VerifyDirectoryChain(unc_share, all_segments, 1,
                             all_segments.size() - 1);
    if (anc.status != AncestorCheckStatus::kOk) {
      out.error_code = anc.error_code;
      return out;
    }
  }

  const std::wstring target =
      BuildUncPath(unc_share, all_segments, all_segments.size());
  const AttrQueryResult attr = QueryAttributes(target);
  if (attr.status == AttrQueryStatus::kMissing) {
    out.error_code = "unavailable";
    return out;
  }
  if (attr.status == AttrQueryStatus::kError) {
    out.error_code = MapWin32Error(attr.win32_error);
    return out;
  }
  if ((attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
      (attr.attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    out.error_code = "path";
    return out;
  }

  const std::wstring pattern = target + L"\\*";
  WIN32_FIND_DATAW find_data = {};
  HANDLE find_handle = ::FindFirstFileW(pattern.c_str(), &find_data);
  if (find_handle == INVALID_HANDLE_VALUE) {
    const DWORD err = ::GetLastError();
    if (err == ERROR_FILE_NOT_FOUND) {
      out.ok = true;
      return out;
    }
    out.error_code = MapWin32Error(err);
    return out;
  }

  do {
    if (::wcscmp(find_data.cFileName, L".") == 0 ||
        ::wcscmp(find_data.cFileName, L"..") == 0) {
      continue;
    }
    std::string utf8_name;
    if (!Utf16ToUtf8(find_data.cFileName, &utf8_name)) {
      ::FindClose(find_handle);
      out.error_code = "path";
      return out;
    }
    flutter::EncodableMap item;
    item[flutter::EncodableValue("name")] =
        flutter::EncodableValue(std::move(utf8_name));
    item[flutter::EncodableValue("kind")] =
        flutter::EncodableValue(KindFromAttributes(find_data.dwFileAttributes));
    out.entries.emplace_back(std::move(item));
  } while (::FindNextFileW(find_handle, &find_data));

  const DWORD end_err = ::GetLastError();
  ::FindClose(find_handle);
  if (end_err != ERROR_NO_MORE_FILES) {
    out.entries.clear();
    out.error_code = MapWin32Error(end_err);
    return out;
  }

  out.ok = true;
  return out;
}

struct WriteProbeResult {
  bool ok = false;
  bool writable = false;
  const char* error_code = "unavailable";
};

WriteProbeResult ProbeDirectoryWritable(
    const std::wstring& unc_share,
    const std::vector<std::wstring>& all_segments) {
  WriteProbeResult out;
  if (all_segments.size() > 1) {
    const AncestorCheckResult anc =
        VerifyDirectoryChain(unc_share, all_segments, 1,
                             all_segments.size() - 1);
    if (anc.status != AncestorCheckStatus::kOk) {
      out.error_code = anc.error_code;
      return out;
    }
  }

  const std::wstring target_dir =
      BuildUncPath(unc_share, all_segments, all_segments.size());
  const AttrQueryResult attr = QueryAttributes(target_dir);
  if (attr.status == AttrQueryStatus::kMissing) {
    out.error_code = "unavailable";
    return out;
  }
  if (attr.status == AttrQueryStatus::kError) {
    out.error_code = MapWin32Error(attr.win32_error);
    return out;
  }
  if ((attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
      (attr.attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
    out.error_code = "path";
    return out;
  }

  std::wstring temp_name;
  if (!GenerateTempFileName(&temp_name)) {
    out.error_code = "unavailable";
    return out;
  }
  std::vector<std::wstring> temp_segments = all_segments;
  temp_segments.push_back(std::move(temp_name));
  const std::wstring temp_path =
      BuildUncPath(unc_share, temp_segments, temp_segments.size());

  HANDLE file = ::CreateFileW(
      temp_path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
      FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    const DWORD err = ::GetLastError();
    if (IsWriteDeniedError(err)) {
      out.ok = true;
      out.writable = false;
      return out;
    }
    out.error_code = MapWin32Error(err);
    return out;
  }

  const uint8_t probe_byte = 1;
  DWORD written = 0;
  const BOOL write_ok =
      ::WriteFile(file, &probe_byte, sizeof(probe_byte), &written, nullptr);
  const DWORD write_err = write_ok ? NO_ERROR : ::GetLastError();
  ::CloseHandle(file);

  if (!write_ok || written != sizeof(probe_byte)) {
    ::DeleteFileW(temp_path.c_str());
    if (IsWriteDeniedError(write_err)) {
      out.ok = true;
      out.writable = false;
      return out;
    }
    out.error_code = MapWin32Error(write_err);
    return out;
  }

  if (!::DeleteFileW(temp_path.c_str())) {
    const DWORD del_err = ::GetLastError();
    if (IsWriteDeniedError(del_err)) {
      out.ok = true;
      out.writable = false;
      return out;
    }
    out.error_code = MapWin32Error(del_err);
    return out;
  }

  out.ok = true;
  out.writable = true;
  return out;
}

}  // namespace

WindowsSmbChannel::WindowsSmbChannel(flutter::BinaryMessenger* messenger) {
  worker_ = std::thread([this]() { WorkerLoop(); });

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        std::string method = call.method_name();
        std::shared_ptr<flutter::EncodableValue> args;
        if (call.arguments() != nullptr) {
          args = std::make_shared<flutter::EncodableValue>(*call.arguments());
        }
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>
            shared_result(std::move(result));

        {
          std::lock_guard<std::mutex> lock(queue_mutex_);
          if (stopping_) {
            ReplyError(shared_result.get(), "closed");
            return;
          }
          queue_.push_back([this, captured_method = std::move(method),
                            captured_args = std::move(args),
                            captured_result = std::move(shared_result)]() {
            DispatchCall(captured_method, captured_args.get(),
                         captured_result.get());
          });
        }
        queue_cv_.notify_one();
      });
}

WindowsSmbChannel::~WindowsSmbChannel() { Stop(); }

void WindowsSmbChannel::Stop() noexcept {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_ = nullptr;
  }
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    stopping_ = true;
    queue_.clear();
  }
  queue_cv_.notify_all();
  if (worker_.joinable()) {
    worker_.join();
  }
}

void WindowsSmbChannel::WorkerLoop() {
  while (true) {
    std::function<void()> task;
    {
      std::unique_lock<std::mutex> lock(queue_mutex_);
      queue_cv_.wait(lock, [this]() { return stopping_ || !queue_.empty(); });
      if (stopping_) {
        break;
      }
      task = std::move(queue_.front());
      queue_.pop_front();
    }
    if (task) {
      task();
    }
  }
  CloseAllSessions();
}

void WindowsSmbChannel::ReleaseSession(const RootSession& session) {
  if (!session.owns_connection) {
    return;
  }
  const auto it = active_connections_.find(session.unc_share);
  if (it == active_connections_.end()) {
    return;
  }
  --it->second;
  if (it->second <= 0) {
    const std::wstring target = it->first;
    active_connections_.erase(it);
    ::WNetCancelConnection2W(target.c_str(), 0, FALSE);
  }
}

void WindowsSmbChannel::CloseAllSessions() {
  for (const auto& entry : sessions_) {
    ReleaseSession(entry.second);
  }
  sessions_.clear();
  active_connections_.clear();
}

void WindowsSmbChannel::DispatchCall(
    const std::string& method, const flutter::EncodableValue* arguments,
    flutter::MethodResult<flutter::EncodableValue>* result) {
  const auto* args =
      arguments != nullptr ? std::get_if<flutter::EncodableMap>(arguments)
                           : nullptr;
  if (args == nullptr) {
    ReplyError(result, "path");
    return;
  }
  if (method == "open") {
    HandleOpen(*args, result);
    return;
  }
  if (method == "close") {
    HandleClose(*args, result);
    return;
  }
  HandleSessionMethod(method, *args, result);
}

void WindowsSmbChannel::HandleOpen(
    const flutter::EncodableMap& args,
    flutter::MethodResult<flutter::EncodableValue>* result) {
  std::string host;
  std::string share;
  std::string directory;
  std::string username;
  std::string password;
  int64_t port = 0;

  if (!TryGetString(args, "host", &host) ||
      !TryGetInt64(args, "port", &port) ||
      !TryGetString(args, "share", &share) ||
      !TryGetString(args, "directory", &directory) ||
      !TryGetString(args, "username", &username) ||
      !TryGetString(args, "password", &password)) {
    ReplyError(result, "path");
    return;
  }

  if (!IsValidHost(host) || port < 1 || port > 65535) {
    ReplyError(result, "path");
    return;
  }
  if (port != kDefaultSmbPort) {
    ReplyError(result, "unavailable");
    return;
  }

  std::wstring share_w;
  std::vector<std::wstring> base_parts;
  std::wstring host_w;
  std::wstring user_w;
  std::wstring pass_w;
  if (!ParseShareName(share, &share_w) ||
      !ParseRelativeParts(directory, &base_parts) ||
      !Utf8ToUtf16(host, &host_w) || !Utf8ToUtf16(username, &user_w) ||
      !Utf8ToUtf16(password, &pass_w)) {
    if (!pass_w.empty()) {
      ::SecureZeroMemory(pass_w.data(), pass_w.size() * sizeof(wchar_t));
    }
    ReplyError(result, "path");
    return;
  }

  std::wstring unc_share = L"\\\\" + host_w + L"\\" + share_w;

  NETRESOURCEW resource = {};
  resource.dwType = RESOURCETYPE_DISK;
  resource.lpRemoteName = unc_share.data();

  const wchar_t* user_ptr = user_w.empty() ? nullptr : user_w.c_str();
  const wchar_t* pass_ptr = pass_w.empty() ? nullptr : pass_w.c_str();
  const DWORD wnet_err = ::WNetAddConnection2W(&resource, pass_ptr, user_ptr, 0);

  if (!pass_w.empty()) {
    ::SecureZeroMemory(pass_w.data(), pass_w.size() * sizeof(wchar_t));
    pass_w.clear();
  }

  bool owns_connection = false;
  if (wnet_err == NO_ERROR) {
    owns_connection = true;
  } else if (wnet_err == ERROR_SESSION_CREDENTIAL_CONFLICT ||
             wnet_err == ERROR_ALREADY_ASSIGNED) {
    // Reuse existing Windows session connection; directory access below will
    // still surface permission failures as "denied".
    owns_connection = false;
  } else {
    ReplyError(result, MapWin32Error(wnet_err));
    return;
  }

  auto cleanup_failed_open = [&]() {
    if (owns_connection && active_connections_.find(unc_share) ==
                               active_connections_.end()) {
      ::WNetCancelConnection2W(unc_share.c_str(), 0, FALSE);
    }
  };

  // Verify the share root and every base directory segment exist, are
  // directories, and contain no reparse points.
  const AncestorCheckResult base_check =
      VerifyDirectoryChain(unc_share, base_parts, 0, base_parts.size());
  if (base_check.status != AncestorCheckStatus::kOk) {
    cleanup_failed_open();
    ReplyError(result, base_check.error_code);
    return;
  }

  // Confirm the base directory can be listed.
  const ListResult list_check = ListDirectoryEntries(unc_share, base_parts);
  if (!list_check.ok) {
    cleanup_failed_open();
    ReplyError(result, list_check.error_code);
    return;
  }

  // Probe writability at the base directory.
  const WriteProbeResult probe = ProbeDirectoryWritable(unc_share, base_parts);
  if (!probe.ok) {
    cleanup_failed_open();
    ReplyError(result, probe.error_code);
    return;
  }

  std::string handle;
  if (!GenerateGuidString(&handle)) {
    cleanup_failed_open();
    ReplyError(result, "unavailable");
    return;
  }

  RootSession session;
  session.unc_share = unc_share;
  session.base = std::move(base_parts);
  session.owns_connection = owns_connection;
  if (owns_connection) {
    ++active_connections_[unc_share];
  }
  sessions_[handle] = std::move(session);

  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("handle")] = flutter::EncodableValue(handle);
  payload[flutter::EncodableValue("writable")] =
      flutter::EncodableValue(probe.writable);
  result->Success(flutter::EncodableValue(std::move(payload)));
}

void WindowsSmbChannel::HandleClose(
    const flutter::EncodableMap& args,
    flutter::MethodResult<flutter::EncodableValue>* result) {
  std::string handle;
  if (!TryGetString(args, "handle", &handle)) {
    ReplyError(result, "path");
    return;
  }
  const auto it = sessions_.find(handle);
  if (it != sessions_.end()) {
    const RootSession session = std::move(it->second);
    sessions_.erase(it);
    ReleaseSession(session);
  }
  result->Success();
}

void WindowsSmbChannel::HandleSessionMethod(
    const std::string& method, const flutter::EncodableMap& args,
    flutter::MethodResult<flutter::EncodableValue>* result) {
  std::string handle;
  if (!TryGetString(args, "handle", &handle)) {
    ReplyError(result, "path");
    return;
  }
  const auto session_it = sessions_.find(handle);
  if (session_it == sessions_.end()) {
    ReplyError(result, "closed");
    return;
  }
  const RootSession& session = session_it->second;

  std::string path;
  if (!TryGetString(args, "path", &path)) {
    ReplyError(result, "path");
    return;
  }
  std::vector<std::wstring> rel_parts;
  if (!ParseRelativeParts(path, &rel_parts)) {
    ReplyError(result, "path");
    return;
  }

  std::vector<std::wstring> all_parts = session.base;
  all_parts.insert(all_parts.end(), rel_parts.begin(), rel_parts.end());

  if (method == "type") {
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status == AncestorCheckStatus::kMissing) {
        result->Success(flutter::EncodableValue("missing"));
        return;
      }
      if (anc.status == AncestorCheckStatus::kError) {
        ReplyError(result, anc.error_code);
        return;
      }
    }
    const std::wstring target =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    const AttrQueryResult attr = QueryAttributes(target);
    if (attr.status == AttrQueryStatus::kMissing) {
      result->Success(flutter::EncodableValue("missing"));
      return;
    }
    if (attr.status == AttrQueryStatus::kError) {
      ReplyError(result, MapWin32Error(attr.win32_error));
      return;
    }
    result->Success(flutter::EncodableValue(KindFromAttributes(attr.attrs)));
    return;
  }

  if (method == "list") {
    ListResult listed = ListDirectoryEntries(session.unc_share, all_parts);
    if (!listed.ok) {
      ReplyError(result, listed.error_code);
      return;
    }
    result->Success(flutter::EncodableValue(std::move(listed.entries)));
    return;
  }

  if (method == "read") {
    std::optional<int64_t> max_bytes;
    if (!TryGetOptionalInt64(args, "maxBytes", &max_bytes) ||
        (max_bytes.has_value() && *max_bytes < 0)) {
      ReplyError(result, "path");
      return;
    }
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status != AncestorCheckStatus::kOk) {
        ReplyError(result, anc.error_code);
        return;
      }
    }
    const std::wstring target =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    HANDLE file = ::CreateFileW(
        target.c_str(), GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
      ReplyError(result, MapWin32Error(::GetLastError()));
      return;
    }

    BY_HANDLE_FILE_INFORMATION info = {};
    if (!::GetFileInformationByHandle(file, &info)) {
      const DWORD err = ::GetLastError();
      ::CloseHandle(file);
      ReplyError(result, MapWin32Error(err));
      return;
    }
    if ((info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      ::CloseHandle(file);
      ReplyError(result, "path");
      return;
    }

    uint64_t remaining =
        (static_cast<uint64_t>(info.nFileSizeHigh) << 32) |
        static_cast<uint64_t>(info.nFileSizeLow);
    if (max_bytes.has_value()) {
      remaining = std::min(remaining, static_cast<uint64_t>(*max_bytes));
    }

    std::vector<uint8_t> output;
    if (remaining <= static_cast<uint64_t>(16 * 1024 * 1024)) {
      output.reserve(static_cast<size_t>(remaining));
    }
    std::vector<uint8_t> chunk(kIoChunkSize);
    while (remaining > 0) {
      const DWORD to_read = static_cast<DWORD>(
          std::min<uint64_t>(remaining, static_cast<uint64_t>(chunk.size())));
      DWORD bytes_read = 0;
      if (!::ReadFile(file, chunk.data(), to_read, &bytes_read, nullptr)) {
        const DWORD err = ::GetLastError();
        ::CloseHandle(file);
        ReplyError(result, MapWin32Error(err));
        return;
      }
      if (bytes_read == 0) {
        break;
      }
      output.insert(output.end(), chunk.begin(),
                    chunk.begin() + static_cast<ptrdiff_t>(bytes_read));
      remaining -= static_cast<uint64_t>(bytes_read);
    }

    ::CloseHandle(file);
    result->Success(flutter::EncodableValue(std::move(output)));
    return;
  }

  if (method == "isWritable") {
    const WriteProbeResult probe =
        ProbeDirectoryWritable(session.unc_share, all_parts);
    if (!probe.ok) {
      ReplyError(result, probe.error_code);
      return;
    }
    result->Success(flutter::EncodableValue(probe.writable));
    return;
  }

  if (method == "mkdir") {
    if (rel_parts.empty()) {
      ReplyError(result, "path");
      return;
    }
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status != AncestorCheckStatus::kOk) {
        ReplyError(result, anc.error_code);
        return;
      }
    }
    const std::wstring target =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    if (::CreateDirectoryW(target.c_str(), nullptr)) {
      result->Success();
      return;
    }
    const DWORD err = ::GetLastError();
    if (err == ERROR_ALREADY_EXISTS) {
      const AttrQueryResult attr = QueryAttributes(target);
      if (attr.status == AttrQueryStatus::kError) {
        ReplyError(result, MapWin32Error(attr.win32_error));
        return;
      }
      if (attr.status == AttrQueryStatus::kOk &&
          (attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) == 0 &&
          (attr.attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        result->Success();
        return;
      }
      ReplyError(result, "path");
      return;
    }
    ReplyError(result, MapWin32Error(err));
    return;
  }

  if (method == "writeAtomic") {
    const std::vector<uint8_t>* bytes = nullptr;
    if (rel_parts.empty() || !TryGetBytes(args, "bytes", &bytes)) {
      ReplyError(result, "path");
      return;
    }
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status != AncestorCheckStatus::kOk) {
        ReplyError(result, anc.error_code);
        return;
      }
    }

    const std::wstring target =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    const AttrQueryResult existing = QueryAttributes(target);
    if (existing.status == AttrQueryStatus::kError) {
      ReplyError(result, MapWin32Error(existing.win32_error));
      return;
    }
    if (existing.status == AttrQueryStatus::kOk &&
        ((existing.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
         (existing.attrs & FILE_ATTRIBUTE_DIRECTORY) != 0)) {
      ReplyError(result, "path");
      return;
    }

    std::wstring temp_name;
    if (!GenerateTempFileName(&temp_name)) {
      ReplyError(result, "unavailable");
      return;
    }
    std::vector<std::wstring> temp_parts(all_parts.begin(),
                                         all_parts.end() - 1);
    temp_parts.push_back(std::move(temp_name));
    const std::wstring temp_path =
        BuildUncPath(session.unc_share, temp_parts, temp_parts.size());

    HANDLE file = ::CreateFileW(
        temp_path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
      ReplyError(result, MapWin32Error(::GetLastError()));
      return;
    }

    size_t offset = 0;
    while (offset < bytes->size()) {
      const DWORD to_write = static_cast<DWORD>(std::min<size_t>(
          bytes->size() - offset, static_cast<size_t>(kIoChunkSize)));
      DWORD bytes_written = 0;
      if (!::WriteFile(file, bytes->data() + offset, to_write, &bytes_written,
                       nullptr) ||
          bytes_written != to_write) {
        const DWORD err = ::GetLastError();
        ::CloseHandle(file);
        ::DeleteFileW(temp_path.c_str());
        ReplyError(result, MapWin32Error(err));
        return;
      }
      offset += static_cast<size_t>(bytes_written);
    }

    if (!::FlushFileBuffers(file)) {
      const DWORD err = ::GetLastError();
      ::CloseHandle(file);
      ::DeleteFileW(temp_path.c_str());
      ReplyError(result, MapWin32Error(err));
      return;
    }
    ::CloseHandle(file);

    if (!::MoveFileExW(temp_path.c_str(), target.c_str(),
                       MOVEFILE_REPLACE_EXISTING)) {
      const DWORD err = ::GetLastError();
      ::DeleteFileW(temp_path.c_str());
      ReplyError(result, MapWin32Error(err));
      return;
    }

    result->Success();
    return;
  }

  if (method == "rename") {
    std::string to_path;
    bool replace = false;
    if (rel_parts.empty() || !TryGetString(args, "to", &to_path) ||
        !TryGetOptionalBool(args, "replace", false, &replace)) {
      ReplyError(result, "path");
      return;
    }
    std::vector<std::wstring> to_parts;
    if (!ParseRelativeParts(to_path, &to_parts) || to_parts.empty()) {
      ReplyError(result, "path");
      return;
    }
    if (rel_parts.size() != to_parts.size() ||
        !std::equal(rel_parts.begin(), rel_parts.end() - 1, to_parts.begin())) {
      ReplyError(result, "path");
      return;
    }
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status != AncestorCheckStatus::kOk) {
        ReplyError(result, anc.error_code);
        return;
      }
    }

    const std::wstring src_path =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    const AttrQueryResult src_attr = QueryAttributes(src_path);
    if (src_attr.status == AttrQueryStatus::kMissing) {
      ReplyError(result, "unavailable");
      return;
    }
    if (src_attr.status == AttrQueryStatus::kError) {
      ReplyError(result, MapWin32Error(src_attr.win32_error));
      return;
    }
    if ((src_attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (src_attr.attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      ReplyError(result, "path");
      return;
    }

    std::vector<std::wstring> dst_all = session.base;
    dst_all.insert(dst_all.end(), to_parts.begin(), to_parts.end());
    const std::wstring dst_path =
        BuildUncPath(session.unc_share, dst_all, dst_all.size());
    const AttrQueryResult dst_attr = QueryAttributes(dst_path);
    if (dst_attr.status == AttrQueryStatus::kError) {
      ReplyError(result, MapWin32Error(dst_attr.win32_error));
      return;
    }
    if (dst_attr.status == AttrQueryStatus::kOk &&
        ((dst_attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
         (dst_attr.attrs & FILE_ATTRIBUTE_DIRECTORY) != 0)) {
      ReplyError(result, "path");
      return;
    }

    const DWORD flags = replace ? MOVEFILE_REPLACE_EXISTING : 0;
    if (!::MoveFileExW(src_path.c_str(), dst_path.c_str(), flags)) {
      ReplyError(result, MapWin32Error(::GetLastError()));
      return;
    }
    result->Success();
    return;
  }

  if (method == "delete") {
    if (rel_parts.empty()) {
      ReplyError(result, "path");
      return;
    }
    if (all_parts.size() > 1) {
      const AncestorCheckResult anc =
          VerifyDirectoryChain(session.unc_share, all_parts, 1,
                               all_parts.size() - 1);
      if (anc.status != AncestorCheckStatus::kOk) {
        ReplyError(result, anc.error_code);
        return;
      }
    }
    const std::wstring target =
        BuildUncPath(session.unc_share, all_parts, all_parts.size());
    const AttrQueryResult attr = QueryAttributes(target);
    if (attr.status == AttrQueryStatus::kMissing) {
      ReplyError(result, "unavailable");
      return;
    }
    if (attr.status == AttrQueryStatus::kError) {
      ReplyError(result, MapWin32Error(attr.win32_error));
      return;
    }
    if ((attr.attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 ||
        (attr.attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      ReplyError(result, "path");
      return;
    }
    if (!::DeleteFileW(target.c_str())) {
      ReplyError(result, MapWin32Error(::GetLastError()));
      return;
    }
    result->Success();
    return;
  }

  result->NotImplemented();
}
