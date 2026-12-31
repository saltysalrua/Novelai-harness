#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <cwchar>
#include <optional>
#include <string>
#include <vector>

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

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int size_needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (size_needed <= 0) return std::string();
  std::string utf8(static_cast<size_t>(size_needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      utf8.data(), size_needed, nullptr, nullptr);
  return utf8;
}

std::optional<std::string> ReadRegistryStringUtf8(HKEY root,
                                                  const wchar_t* subkey,
                                                  const wchar_t* value_name) {
  DWORD size = 0;
  const LONG probe = RegGetValueW(root, subkey, value_name, RRF_RT_REG_SZ,
                                  nullptr, nullptr, &size);
  if (probe != ERROR_SUCCESS || size < sizeof(wchar_t)) {
    return std::nullopt;
  }
  std::vector<wchar_t> buffer((size / sizeof(wchar_t)) + 1, L'\0');
  DWORD actual_size = size;
  const LONG status = RegGetValueW(root, subkey, value_name, RRF_RT_REG_SZ,
                                   nullptr, buffer.data(), &actual_size);
  if (status != ERROR_SUCCESS) {
    return std::nullopt;
  }
  // Ensure null termination and strip trailing NULs.
  buffer.back() = L'\0';
  std::wstring wide(buffer.data());
  if (wide.empty()) return std::nullopt;
  return WideToUtf8(wide);
}

flutter::EncodableMap ReadWindowsSystemProxyMap() {
  constexpr const wchar_t* kInternetSettingsKey =
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings";

  DWORD proxy_enable = 0;
  DWORD enable_size = sizeof(DWORD);
  const bool has_enable =
      RegGetValueW(HKEY_CURRENT_USER, kInternetSettingsKey, L"ProxyEnable",
                   RRF_RT_REG_DWORD, nullptr, &proxy_enable,
                   &enable_size) == ERROR_SUCCESS;
  const bool manual_enabled = has_enable && proxy_enable != 0;

  const auto proxy_server =
      ReadRegistryStringUtf8(HKEY_CURRENT_USER, kInternetSettingsKey,
                             L"ProxyServer");
  const auto proxy_override =
      ReadRegistryStringUtf8(HKEY_CURRENT_USER, kInternetSettingsKey,
                             L"ProxyOverride");
  const auto pac_url = ReadRegistryStringUtf8(
      HKEY_CURRENT_USER, kInternetSettingsKey, L"AutoConfigURL");

  flutter::EncodableMap result;
  const bool enabled =
      (manual_enabled && proxy_server.has_value()) || pac_url.has_value();
  result[flutter::EncodableValue("enabled")] = flutter::EncodableValue(enabled);
  if (manual_enabled && proxy_server.has_value()) {
    result[flutter::EncodableValue("proxyServer")] =
        flutter::EncodableValue(*proxy_server);
  }
  if (proxy_override.has_value()) {
    result[flutter::EncodableValue("bypass")] =
        flutter::EncodableValue(*proxy_override);
  }
  if (pac_url.has_value()) {
    result[flutter::EncodableValue("pacUrl")] =
        flutter::EncodableValue(*pac_url);
  }
  return result;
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
  SetupSystemProxyChannel();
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

void FlutterWindow::SetupSystemProxyChannel() {
  system_proxy_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "novelai_harness/system_proxy",
          &flutter::StandardMethodCodec::GetInstance());
  system_proxy_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "getSystemProxy") {
          result->Success(
              flutter::EncodableValue(ReadWindowsSystemProxyMap()));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::NotifySystemProxyChanged() {
  if (!system_proxy_channel_) return;
  try {
    system_proxy_channel_->InvokeMethod(
        "onSystemProxyChanged",
        std::make_unique<flutter::EncodableValue>(
            ReadWindowsSystemProxyMap()));
  } catch (...) {
  }
}

void FlutterWindow::OnDestroy() {
  system_proxy_channel_ = nullptr;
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
      if (lparam == 0) {
        NotifySystemProxyChanged();
      } else {
        const LPCWSTR area = reinterpret_cast<LPCWSTR>(lparam);
        if (wcscmp(area, L"ImmersiveColorSet") == 0) {
          NotifySystemAccentColorChanged();
        } else if (_wcsicmp(area, L"Internet Settings") == 0) {
          NotifySystemProxyChanged();
        }
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
