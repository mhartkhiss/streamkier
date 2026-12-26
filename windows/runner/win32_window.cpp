#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include <algorithm>

#include "resource.h"

namespace {

constexpr const wchar_t kWindowStateRegKey[] = L"Software\\Streamkier\\Window";
constexpr const wchar_t kWindowWidthValue[] = L"Width";
constexpr const wchar_t kWindowHeightValue[] = L"Height";
constexpr const wchar_t kWindowMaximizedValue[] = L"Maximized";

// Smallest size the layouts are made for, in logical pixels.
constexpr unsigned int kMinWidth = 420;
constexpr unsigned int kMinHeight = 560;

void LoadSavedWindowSize(unsigned int default_width,
                         unsigned int default_height,
                         unsigned int& out_width,
                         unsigned int& out_height,
                         bool& out_maximized) {
  out_width = default_width;
  out_height = default_height;
  out_maximized = false;

  DWORD val = 0;
  DWORD size = sizeof(val);
  if (RegGetValueW(HKEY_CURRENT_USER, kWindowStateRegKey, kWindowWidthValue,
                   RRF_RT_REG_DWORD, nullptr, &val, &size) == ERROR_SUCCESS) {
    out_width =
        std::clamp(static_cast<unsigned int>(val), kMinWidth, 3840u);
  }

  size = sizeof(val);
  if (RegGetValueW(HKEY_CURRENT_USER, kWindowStateRegKey, kWindowHeightValue,
                   RRF_RT_REG_DWORD, nullptr, &val, &size) == ERROR_SUCCESS) {
    out_height =
        std::clamp(static_cast<unsigned int>(val), kMinHeight, 2160u);
  }

  size = sizeof(val);
  if (RegGetValueW(HKEY_CURRENT_USER, kWindowStateRegKey, kWindowMaximizedValue,
                   RRF_RT_REG_DWORD, nullptr, &val, &size) == ERROR_SUCCESS) {
    out_maximized = (val != 0);
  }
}

void SaveWindowSize(HWND hwnd) {
  if (!hwnd) {
    return;
  }

  WINDOWPLACEMENT wp = {};
  wp.length = sizeof(wp);
  if (!GetWindowPlacement(hwnd, &wp)) {
    return;
  }

  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;
  if (scale_factor <= 0.0) {
    scale_factor = 1.0;
  }

  int phys_w = wp.rcNormalPosition.right - wp.rcNormalPosition.left;
  int phys_h = wp.rcNormalPosition.bottom - wp.rcNormalPosition.top;
  DWORD logical_w = std::clamp(
      static_cast<unsigned int>(static_cast<double>(phys_w) / scale_factor + 0.5),
      kMinWidth, 3840u);
  DWORD logical_h = std::clamp(
      static_cast<unsigned int>(static_cast<double>(phys_h) / scale_factor + 0.5),
      kMinHeight, 2160u);
  DWORD maximized = (wp.showCmd == SW_SHOWMAXIMIZED) ? 1u : 0u;

  HKEY hkey = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kWindowStateRegKey, 0, nullptr,
                      REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr, &hkey,
                      nullptr) == ERROR_SUCCESS) {
    RegSetValueExW(hkey, kWindowWidthValue, 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&logical_w),
                   sizeof(logical_w));
    RegSetValueExW(hkey, kWindowHeightValue, 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&logical_h),
                   sizeof(logical_h));
    RegSetValueExW(hkey, kWindowMaximizedValue, 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&maximized),
                   sizeof(maximized));
    RegCloseKey(hkey);
  }
}

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  unsigned int logical_w = size.width;
  unsigned int logical_h = size.height;
  bool start_maximized = false;
  LoadSavedWindowSize(size.width, size.height, logical_w, logical_h,
                      start_maximized);

  const POINT target_point = {0, 0};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTOPRIMARY);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  int win_width = Scale(static_cast<int>(logical_w), scale_factor);
  int win_height = Scale(static_cast<int>(logical_h), scale_factor);
  int centered_x = Scale(static_cast<int>(origin.x), scale_factor);
  int centered_y = Scale(static_cast<int>(origin.y), scale_factor);

  MONITORINFO mi = {};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfo(monitor, &mi)) {
    int work_w = mi.rcWork.right - mi.rcWork.left;
    int work_h = mi.rcWork.bottom - mi.rcWork.top;
    win_width = std::min(win_width, work_w);
    win_height = std::min(win_height, work_h);
    centered_x = mi.rcWork.left + (work_w - win_width) / 2;
    centered_y = mi.rcWork.top + (work_h - win_height) / 2;
  }

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      centered_x, centered_y, win_width, win_height,
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  unsigned int dummy_w = 0;
  unsigned int dummy_h = 0;
  bool start_maximized = false;
  LoadSavedWindowSize(1360, 820, dummy_w, dummy_h, start_maximized);
  return ShowWindow(window_handle_,
                    start_maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
      if (!full_screen_) {
        SaveWindowSize(hwnd);
      }
      break;

    case WM_GETMINMAXINFO: {
      HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      double scale_factor = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = Scale(static_cast<int>(kMinWidth), scale_factor);
      info->ptMinTrackSize.y =
          Scale(static_cast<int>(kMinHeight), scale_factor);
      return 0;
    }

    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      if (wparam != SIZE_MINIMIZED && !full_screen_ && IsWindowVisible(hwnd)) {
        SaveWindowSize(hwnd);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::SetFullScreen(bool full_screen) {
  if (!window_handle_ || full_screen == full_screen_) {
    return;
  }

  if (full_screen) {
    placement_before_full_screen_.length = sizeof(WINDOWPLACEMENT);
    MONITORINFO monitor = {};
    monitor.cbSize = sizeof(monitor);
    if (!GetWindowPlacement(window_handle_, &placement_before_full_screen_) ||
        !GetMonitorInfo(
            MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST),
            &monitor)) {
      return;
    }
    full_screen_ = true;
    style_before_full_screen_ = GetWindowLongPtr(window_handle_, GWL_STYLE);
    SetWindowLongPtr(
        window_handle_, GWL_STYLE,
        style_before_full_screen_ & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE));
    const RECT& area = monitor.rcMonitor;
    SetWindowPos(window_handle_, HWND_TOP, area.left, area.top,
                 area.right - area.left, area.bottom - area.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    // SetWindowPlacement maximizes the window again if it was maximized.
    SetWindowLongPtr(window_handle_, GWL_STYLE,
                     style_before_full_screen_ & ~WS_MAXIMIZE);
    SetWindowPlacement(window_handle_, &placement_before_full_screen_);
    SetWindowPos(window_handle_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
    full_screen_ = false;
  }
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
