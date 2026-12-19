#pragma once

#include <windows.h>
#include <DispatcherQueue.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.System.h>

#include <functional>
#include <utility>

#pragma comment(lib, "runtimeobject.lib")

// Included once by the plugin's manager translation unit. The original
// static objects belong to this DLL and must not cross the DLL boundary.
namespace daviewer {
inline std::function<void()> pending_shutdown;

// A current-thread DispatcherQueue can only finish while its owner services
// messages. Flutter has already been destroyed and its WM_QUIT consumed.
inline void DrainDispatcher(
    const winrt::com_ptr<ABI::Windows::System::IDispatcherQueueController>& owner) {
  if (!owner) return;
  auto queue = owner.as<winrt::Windows::System::DispatcherQueueController>();
  auto action = queue.ShutdownQueueAsync();
  const auto thread = GetCurrentThreadId();
  action.Completed([thread](auto&&, auto&&) {
    PostThreadMessageW(thread, WM_NULL, 0, 0);
  });
  while (action.Status() == winrt::Windows::Foundation::AsyncStatus::Started) {
    MSG msg{};
    const auto result = GetMessageW(&msg, nullptr, 0, 0);
    if (result == -1) winrt::throw_last_error();
    if (!result) continue;
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }
  action.GetResults();
}

// Only static plugin resources are referenced, never the destroyed manager.
template <typename Compositor, typename Graphics, typename Queue, typename Runtime>
void DeferWebViewShutdown(Compositor& compositor, Graphics& graphics,
                          Queue& queue, Runtime& runtime) {
  pending_shutdown = [&] {
    compositor = nullptr;
    graphics.reset();
    DrainDispatcher(queue);
    queue = nullptr;
    runtime.reset();
  };
}
}  // namespace daviewer

extern "C" __declspec(dllexport) HRESULT DAViewerShutdownWebView() noexcept {
  auto shutdown = std::exchange(daviewer::pending_shutdown, nullptr);
  try {
    if (shutdown) shutdown();
    return S_OK;
  } catch (...) {
    return winrt::to_hresult();
  }
}
