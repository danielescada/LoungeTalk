#include "flutter_window.h"

#include <optional>
#include <flutter/standard_method_codec.h>

namespace {
constexpr int kTalk = 0x4C80;
constexpr UINT_PTR kReleaseTimer = 0x4C83;
}  // namespace

void FlutterWindow::ReleaseKeys() {
  KillTimer(GetHandle(), kReleaseTimer);
  for (int id = kTalk; id < kTalk + 3; ++id) UnregisterHotKey(GetHandle(), id);
}

#include "flutter/generated_plugin_registrant.h"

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
  keys_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "org.loungetalk/keys",
      &flutter::StandardMethodCodec::GetInstance());
  keys_->SetMethodCallHandler([this](const auto& call, auto result) {
    ReleaseKeys();
    if (call.method_name() == "enable") {
      for (int i = 0; i < 3; ++i) {
        if (!RegisterHotKey(GetHandle(), kTalk + i, MOD_NOREPEAT, VK_F8 + i)) {
          ReleaseKeys();
          result->Success(flutter::EncodableValue(false));
          return;
        }
      }
    }
    result->Success(flutter::EncodableValue(true));
  });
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

void FlutterWindow::OnDestroy() {
  if (keys_) ReleaseKeys();
  keys_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_HOTKEY:
      if (keys_ && wparam >= kTalk && wparam < kTalk + 3) {
        // WM_HOTKEY only reports key-down. Check F8 only while held.
        if (wparam == kTalk && !SetTimer(hwnd, kReleaseTimer, 20, nullptr)) return 0;
        const char* actions[] = {"talk", "mute", "deaf"};
        keys_->InvokeMethod(actions[wparam - kTalk], nullptr);
        return 0;
      }
      break;
    case WM_TIMER:
      if (keys_ && wparam == kReleaseTimer) {
        if (!(GetAsyncKeyState(VK_F8) & 0x8000)) {
          KillTimer(hwnd, kReleaseTimer);
          keys_->InvokeMethod("release", nullptr);
        }
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
