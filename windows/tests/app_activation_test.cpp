// Run from a directory containing the Windows release DLLs (see REG-031).
// This process simulates the Flutter runner; its child uses the real plugin.
#include <windows.h>

#include <cstdio>
#include <cstring>
#include <string>

#include "../runner/app_activation.h"

namespace {
constexpr char kProbe[] = "dakit://oauth/callback?state=probe&code=probe";
HANDLE child = nullptr;
int deliveries = 0;
int activations = 0;
bool acknowledged = true;
bool blocked = false;
bool withhold_reply = false;

LRESULT CALLBACK Receiver(HWND window, UINT message, WPARAM w, LPARAM l) {
  if (message == WM_COPYDATA) {
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(l);
    if (!data || !data->lpData || data->cbData != sizeof(kProbe) ||
        std::memcmp(data->lpData, kProbe, sizeof(kProbe)) != 0) {
      return FALSE;
    }
    ++deliveries;
    if (withhold_reply) {
      // app_links 7.2.2 uses a 5 s SendMessageTimeout. Hold the reply until
      // the child exits, with a test-only bound for a broken transport.
      blocked = WaitForSingleObject(child, 7000) != WAIT_OBJECT_0;
      return TRUE;
    }
    return acknowledged ? TRUE : FALSE;
  }
  if (deliveries && (message == kActivateRunner || message == WM_WINDOWPOSCHANGING)) {
    // Simulate a slow foreground operation. It must not keep the sender alive.
    if (++activations == 1) {
      blocked = WaitForSingleObject(child, 2000) != WAIT_OBJECT_0;
    }
    return 0;
  }
  return DefWindowProcW(window, message, w, l);
}

bool Check(ActivationResult expected, bool timeout = false) {
  deliveries = activations = 0;
  blocked = false;
  withhold_reply = timeout;
  acknowledged = expected != ActivationResult::kDeliveryFailed;
  wchar_t exe[32768] = {};
  if (!GetModuleFileNameW(nullptr, exe, 32768)) return false;
  std::wstring args = L"\"" + std::wstring(exe) + L"\" \"" +
      std::wstring(kProbe, kProbe + sizeof(kProbe) - 1) + L"\"";
  STARTUPINFOW si = {};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi = {};
  if (!CreateProcessW(exe, args.data(), nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    return false;
  }
  child = pi.hProcess;
  const auto start = GetTickCount64();
  while (GetTickCount64() - start < 8000) {
    const auto result = MsgWaitForMultipleObjects(1, &child, FALSE, 100, QS_ALLINPUT);
    MSG msg;
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
    if (result == WAIT_OBJECT_0) break;
  }
  DWORD code = STILL_ACTIVE;
  GetExitCodeProcess(child, &code);
  if (code == STILL_ACTIVE) TerminateProcess(child, 99);
  CloseHandle(child);
  CloseHandle(pi.hThread);
  std::printf("expected=%lu actual=%lu delivered=%d activation=%d blocked=%d\n",
              static_cast<DWORD>(expected), code, deliveries, activations, blocked);
  return code == static_cast<DWORD>(expected) && !blocked &&
         deliveries == (expected == ActivationResult::kStart ? 0 : 1) &&
         activations == (expected == ActivationResult::kForwarded ? 1 : 0);
}
}  // namespace

int wmain(int argc, wchar_t**) {
  if (argc == 2) {
    HMODULE plugin = LoadLibraryW(L"app_links_plugin.dll");
    if (!plugin) return 10;
    FARPROC send = GetProcAddress(plugin, "SendAppLink");
    if (!send) return 11;
    bool (*send_link)(HWND);
    std::memcpy(&send_link, &send, sizeof(send_link));
    return static_cast<int>(ForwardToRunningInstance(send_link));
  }
  if (!Check(ActivationResult::kStart)) return 12;
  WNDCLASSW wc = {};
  wc.lpfnWndProc = Receiver;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kRunnerClass;
  if (!RegisterClassW(&wc)) return 13;
  HWND window = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
      kRunnerClass, L"Activation probe", WS_OVERLAPPEDWINDOW, -10000, -10000,
      1, 1, nullptr, nullptr, wc.hInstance, nullptr);
  if (!window) return 14;
  const bool forwarded = Check(ActivationResult::kForwarded);
  const bool rejected = Check(ActivationResult::kDeliveryFailed);
  const bool timed_out = Check(ActivationResult::kDeliveryFailed, true);
  DestroyWindow(window);
  return forwarded && rejected && timed_out ? 0 : 1;
}
