#include "flutter_window.h"

#include <cwchar>
#include <optional>
#include <utility>

#include <flutter/event_stream_handler_functions.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kReadTopLevelActivation = WM_APP + 0x1a5;
constexpr UINT_PTR kConfirmBackground = 0xda41;
constexpr UINT kFocusHandoffMs = 90;

// DAViewer's Windows runner has one primary FlutterWindow. The
// out-of-context callback is delivered on its owning message-pump thread.
HWND foreground_observer_window = nullptr;

bool IsViewerForeground(HWND window) {
  const HWND foreground = ::GetForegroundWindow();
  if (!window || !foreground || ::IsIconic(window)) return false;
  if (::GetAncestor(window, GA_ROOTOWNER) ==
      ::GetAncestor(foreground, GA_ROOTOWNER)) {
    return true;
  }

  // InAppWebView's Windows composition controller moves focus to a native
  // CustomPlatformView helper. Win32 does not report that helper as an owned
  // root in this package, even though it belongs to this process.
  DWORD foreground_process = 0;
  ::GetWindowThreadProcessId(foreground, &foreground_process);
  if (foreground_process != ::GetCurrentProcessId()) return false;
  wchar_t window_class[64] = {};
  return ::GetClassNameW(foreground, window_class, ARRAYSIZE(window_class)) &&
         std::wcscmp(window_class, L"CustomPlatformView") == 0;
}

void CALLBACK ObserveForeground(HWINEVENTHOOK, DWORD, HWND, LONG, LONG, DWORD,
                                DWORD) {
  if (foreground_observer_window) {
    ::PostMessage(foreground_observer_window, kReadTopLevelActivation, 0, 0);
  }
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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
  activation_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "daviewer/windows_activation", &flutter::StandardMethodCodec::GetInstance());
  using StreamError = flutter::StreamHandlerError<flutter::EncodableValue>;
  activation_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*,
                 std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& sink)
              -> std::unique_ptr<StreamError> {
            activation_sink_ = std::move(sink);
            activation_state_ = IsViewerForeground(GetHandle());
            activation_sink_->Success(flutter::EncodableValue(activation_state_));
            return nullptr;
          },
          [this](const flutter::EncodableValue*) -> std::unique_ptr<StreamError> {
            activation_sink_.reset();
            return nullptr;
          }));
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  foreground_observer_window = GetHandle();
  foreground_hook_ = ::SetWinEventHook(EVENT_SYSTEM_FOREGROUND,
                                       EVENT_SYSTEM_FOREGROUND, nullptr,
                                       ObserveForeground, 0, 0, WINEVENT_OUTOFCONTEXT);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::NotifyActivation(bool active) {
  if (activation_state_ == active) return;
  activation_state_ = active;
  if (activation_sink_) {
    activation_sink_->Success(flutter::EncodableValue(active));
  }
}

void FlutterWindow::OnDestroy() {
  if (GetHandle()) ::KillTimer(GetHandle(), kConfirmBackground);
  if (foreground_hook_) {
    ::UnhookWinEvent(foreground_hook_);
    foreground_hook_ = nullptr;
  }
  foreground_observer_window = nullptr;
  if (activation_channel_) {
    activation_channel_->SetStreamHandler(nullptr);
    activation_channel_.reset();
  }
  activation_sink_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Activation belongs to the top-level HWND, not Flutter's currently
  // focused child. WebView2 can take input focus without deactivating the app.
  if (message == WM_TIMER && wparam == kConfirmBackground) {
    if (!background_confirmation_pending_) return 0;
    background_confirmation_pending_ = false;
    ::KillTimer(hwnd, kConfirmBackground);
    NotifyActivation(IsViewerForeground(hwnd));
    return 0;
  }
  if (message == kReadTopLevelActivation) {
    if (IsViewerForeground(hwnd)) {
      ::KillTimer(hwnd, kConfirmBackground);
      background_confirmation_pending_ = false;
      NotifyActivation(true);
    } else if (activation_state_ && !background_confirmation_pending_) {
      // Win32 can briefly report no active window while focus crosses into
      // or between composition helpers. Confirm genuine focus loss once.
      background_confirmation_pending_ =
          ::SetTimer(hwnd, kConfirmBackground, kFocusHandoffMs, nullptr) != 0;
      if (!background_confirmation_pending_) {
        NotifyActivation(false);
      }
    }
    return 0;
  }
  if ((message == WM_SIZE && wparam == SIZE_MINIMIZED) ||
      (message == WM_SHOWWINDOW && !wparam)) {
    ::KillTimer(hwnd, kConfirmBackground);
    background_confirmation_pending_ = false;
    NotifyActivation(false);
  }
  if (message == WM_ACTIVATEAPP || message == WM_ACTIVATE ||
      message == WM_SIZE || message == WM_SHOWWINDOW) {
    // The synchronous activation parameters can describe an intermediate
    // helper HWND. Sample the real foreground owner after dispatch settles.
    ::PostMessage(hwnd, kReadTopLevelActivation, 0, 0);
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

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
