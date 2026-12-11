#ifndef RUNNER_SMB_CHANNEL_H_
#define RUNNER_SMB_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Native Windows MethodChannel ("embyview/smb") backing SmbMediaDirectory.
// Executes all SMB / UNC file operations on a dedicated serial worker thread
// without blocking the UI thread, and avoids C++ exceptions (_HAS_EXCEPTIONS=0).
class WindowsSmbChannel {
 public:
  explicit WindowsSmbChannel(flutter::BinaryMessenger* messenger);
  ~WindowsSmbChannel();

  WindowsSmbChannel(const WindowsSmbChannel&) = delete;
  WindowsSmbChannel& operator=(const WindowsSmbChannel&) = delete;

  // Detaches the method call handler, wakes and joins the worker thread, and
  // closes all open SMB sessions. Safe to call more than once.
  void Stop() noexcept;

 private:
  struct RootSession {
    std::wstring unc_share;          // \\host\share
    std::vector<std::wstring> base;  // validated relative segments inside share
    bool owns_connection = false;    // true when WNetAddConnection2W succeeded
  };

  void WorkerLoop();
  void DispatchCall(
      const std::string& method,
      const flutter::EncodableValue* arguments,
      flutter::MethodResult<flutter::EncodableValue>* result);

  void HandleOpen(
      const flutter::EncodableMap& args,
      flutter::MethodResult<flutter::EncodableValue>* result);
  void HandleClose(
      const flutter::EncodableMap& args,
      flutter::MethodResult<flutter::EncodableValue>* result);
  void HandleSessionMethod(
      const std::string& method,
      const flutter::EncodableMap& args,
      flutter::MethodResult<flutter::EncodableValue>* result);

  void ReleaseSession(const RootSession& session);
  void CloseAllSessions();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::mutex queue_mutex_;
  std::condition_variable queue_cv_;
  std::deque<std::function<void()>> queue_;
  bool stopping_ = false;
  std::thread worker_;

  // Accessed exclusively on worker_.
  std::map<std::string, RootSession> sessions_;
  std::map<std::wstring, int> active_connections_;
};

#endif  // RUNNER_SMB_CHANNEL_H_
