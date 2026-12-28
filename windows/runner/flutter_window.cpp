#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <cwchar>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

#ifndef WM_DWMCOLORIZATIONCOLORCHANGED
#define WM_DWMCOLORIZATIONCOLORCHANGED 0x0320
#endif

namespace {

std::optional<int64_t> ReadWindowsAccentColorArgb() {
  DWORD value = 0;
  DWORD size = sizeof(DWORD);
  // Windows 10/11 stores AccentColor in ABGR (0xAABBGGRR).
  if (RegGetValueW(HKEY_CURRENT_USER,
                   L"Software\\Microsoft\\Windows\\DWM", L"AccentColor",
                   RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS) {
    const uint32_t r = value & 0xFFu;
    const uint32_t g = (value >> 8) & 0xFFu;
    const uint32_t b = (value >> 16) & 0xFFu;
    return static_cast<int64_t>(0xFF000000u | (r << 16) | (g << 8) | b);
  }
  size = sizeof(DWORD);
  // Fallback: ColorizationColor is stored in ARGB (0xAARRGGBB).
  if (RegGetValueW(HKEY_CURRENT_USER,
                   L"Software\\Microsoft\\Windows\\DWM", L"ColorizationColor",
                   RRF_RT_REG_DWORD, nullptr, &value, &size) == ERROR_SUCCESS) {
    return static_cast<int64_t>(0xFF000000u | (value & 0x00FFFFFFu));
  }
  return std::nullopt;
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
  SetupSystemAccentChannel();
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

void FlutterWindow::SetupSystemAccentChannel() {
  system_accent_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "novelai_harness/system_accent",
          &flutter::StandardMethodCodec::GetInstance());
  system_accent_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "getAccentColor") {
          const auto argb = ReadWindowsAccentColorArgb();
          if (argb.has_value()) {
            result->Success(flutter::EncodableValue(*argb));
          } else {
            result->Success();
          }
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::NotifySystemAccentColorChanged() {
  if (!system_accent_channel_) return;
  try {
    const auto argb = ReadWindowsAccentColorArgb();
    if (argb.has_value()) {
      system_accent_channel_->InvokeMethod(
          "onAccentColorChanged",
          std::make_unique<flutter::EncodableValue>(*argb));
    }
  } catch (...) {
  }
}

void FlutterWindow::OnDestroy() {
  system_accent_channel_ = nullptr;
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      NotifySystemAccentColorChanged();
      break;
    case WM_SETTINGCHANGE:
      if (lparam != 0 &&
          wcscmp(reinterpret_cast<LPCWSTR>(lparam), L"ImmersiveColorSet") ==
              0) {
        NotifySystemAccentColorChanged();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
