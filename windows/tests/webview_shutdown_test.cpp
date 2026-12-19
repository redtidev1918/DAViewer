// Standalone on Windows 10/11 with MSVC and the Windows SDK, no account or UI.
// cl /std:c++17 /EHsc webview_shutdown_test.cpp /link CoreMessaging.lib
//    runtimeobject.lib user32.lib ole32.lib oleaut32.lib
#include <windows.h>
#include <DispatcherQueue.h>
#include <roapi.h>
#include <winrt/Windows.System.h>

#include <cstdio>
#include <memory>

#include "../webview_shutdown.h"

int main() {
  if (FAILED(RoInitialize(RO_INIT_SINGLETHREADED))) return 1;
  winrt::com_ptr<ABI::Windows::System::IDispatcherQueueController> controller;
  DispatcherQueueOptions options{sizeof(options), DQTYPE_THREAD_CURRENT,
                                 DQTAT_COM_STA};
  if (FAILED(CreateDispatcherQueueController(options, controller.put()))) {
    return 2;
  }
  winrt::com_ptr<IInspectable> compositor;
  const winrt::hstring name(L"Windows.UI.Composition.Compositor");
  if (FAILED(RoActivateInstance(static_cast<HSTRING>(winrt::get_abi(name)),
                                compositor.put()))) {
    return 3;
  }
  auto graphics = std::make_unique<int>(1);
  auto runtime = std::make_shared<int>(1);
  bool ran = false;
  {
    auto queue = winrt::Windows::System::DispatcherQueue::GetForCurrentThread();
    if (!queue) return 4;
    if (!queue.TryEnqueue([&] {
          ran = !compositor && !graphics && controller && runtime;
        })) {
      return 5;
    }
  }

  daviewer::DeferWebViewShutdown(compositor, graphics, controller, runtime);
  if (ran || !compositor || !controller) return 6;
  if (FAILED(DAViewerShutdownWebView())) return 7;
  if (FAILED(DAViewerShutdownWebView())) return 8;
  if (!ran || compositor || controller || graphics || runtime) {
    puts("FAIL: graphics or dispatcher still live after Flutter shutdown");
    return 9;
  }
  RoUninitialize();
  puts("PASS: compositor released, pending work drained, queue stopped");
  return 0;
}
