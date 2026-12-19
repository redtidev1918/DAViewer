#ifndef RUNNER_APP_ACTIVATION_H_
#define RUNNER_APP_ACTIVATION_H_

#include <windows.h>

#include <cwchar>
#include <string>

inline constexpr wchar_t kRunnerClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
inline constexpr UINT kActivateRunner = WM_APP + 44;

enum class ActivationResult { kStart, kForwarded, kDeliveryFailed };

namespace activation {
inline std::wstring ImagePath(HANDLE process) {
  std::wstring path(32768, L'\0');
  DWORD length = static_cast<DWORD>(path.size());
  if (!QueryFullProcessImageNameW(process, 0, path.data(), &length)) return {};
  path.resize(length);
  return path;
}

struct Target {
  std::wstring path;
  HWND window = nullptr;
  DWORD pid = 0;
};

inline BOOL CALLBACK FindRunner(HWND window, LPARAM data) {
  wchar_t name[64] = {};
  if (!GetClassNameW(window, name, 64) || std::wcscmp(name, kRunnerClass)) {
    return TRUE;
  }
  DWORD pid = 0;
  GetWindowThreadProcessId(window, &pid);
  if (!pid || pid == GetCurrentProcessId()) return TRUE;
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return TRUE;
  const auto path = ImagePath(process);
  CloseHandle(process);
  auto& target = *reinterpret_cast<Target*>(data);
  if (_wcsicmp(path.c_str(), target.path.c_str())) return TRUE;
  target.window = window;
  target.pid = pid;
  return FALSE;
}
}  // namespace activation

// app_links' SendAppLinkToInstance combines a bounded WM_COPYDATA handoff
// with synchronous cross-process window operations. A slow restore can keep
// the sender alive even after acknowledgement. Use its transport only.
inline ActivationResult ForwardToRunningInstance(bool (*send_link)(HWND)) {
  activation::Target target{activation::ImagePath(GetCurrentProcess())};
  if (target.path.empty()) return ActivationResult::kDeliveryFailed;
  EnumWindows(activation::FindRunner, reinterpret_cast<LPARAM>(&target));
  if (!target.window) return ActivationResult::kStart;
  if (!send_link(target.window)) {
    // Never bootstrap a competing Flutter engine on timeout or rejection.
    OutputDebugStringW(L"DAViewer: app link delivery not acknowledged\n");
    return ActivationResult::kDeliveryFailed;
  }
  AllowSetForegroundWindow(target.pid);
  PostMessageW(target.window, kActivateRunner, 0, 0);
  return ActivationResult::kForwarded;
}

#endif  // RUNNER_APP_ACTIVATION_H_
