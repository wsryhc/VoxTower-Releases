#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "resource.h"

namespace {
constexpr UINT kTray = WM_APP + 84;
const UINT kExplorerRestart = RegisterWindowMessageW(L"TaskbarCreated");
constexpr auto kRun = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

bool StartupSetting(const bool* change) {
  std::wstring module(32768, L'\0');
  DWORD len = GetModuleFileNameW(nullptr, module.data(), static_cast<DWORD>(module.size()));
  if (!len || len >= module.size()) return false;
  module.resize(len);
  const auto command = L"\"" + module + L"\" --local-core";
  if (change && *change) {
    return RegSetKeyValueW(HKEY_CURRENT_USER, kRun, L"VoxTower", REG_SZ,
        command.c_str(), static_cast<DWORD>((command.size()+1)*sizeof(wchar_t))) == ERROR_SUCCESS;
  }
  std::wstring value(32768, L'\0');
  DWORD bytes = static_cast<DWORD>(value.size()*sizeof(wchar_t));
  const bool matches = RegGetValueW(HKEY_CURRENT_USER, kRun, L"VoxTower", RRF_RT_REG_SZ,
      nullptr, value.data(), &bytes)==ERROR_SUCCESS && command==value.c_str();
  if (change && matches) {
    return RegDeleteKeyValueW(HKEY_CURRENT_USER,kRun,L"VoxTower")!=ERROR_SUCCESS;
  }
  return matches;
}

bool TrayIcon(HWND hwnd, DWORD action) {
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = hwnd;
  icon.uID = 1;
  icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  icon.uCallbackMessage = kTray;
  icon.hIcon = LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(icon.szTip,L"VoxTower");
  return Shell_NotifyIconW(action,&icon)!=FALSE;
}
void RestoreFromTray(HWND hwnd) {
  ShowWindow(hwnd,SW_RESTORE);
  SetForegroundWindow(hwnd);
  TrayIcon(hwnd,NIM_DELETE);
}
}  // namespace

#include "flutter/generated_plugin_registrant.h"

extern "C" __declspec(dllimport) void VoxDetachMeters();
extern "C" __declspec(dllimport) void VoxWindowHidden(bool);
extern "C" __declspec(dllimport) void VoxRegisterAudio(flutter::BinaryMessenger*);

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
  VoxRegisterAudio(flutter_controller_->engine()->messenger());
  shortcuts_.Attach(GetHandle(), flutter_controller_->engine()->messenger());
  flutter::MethodChannel<flutter::EncodableValue> startup(
      flutter_controller_->engine()->messenger(), "voxtower/startup",
      &flutter::StandardMethodCodec::GetInstance());
  startup.SetMethodCallHandler([this](const auto& call, auto result) {
    using Value=flutter::EncodableValue;
    const auto* value=call.arguments()?std::get_if<bool>(call.arguments()):nullptr;
    if (call.method_name()=="tray" && value) {
      tray_enabled_=*value;
      result->Success(Value(true));
    } else if (call.method_name()=="launch") {
      result->Success(Value(StartupSetting(value)));
    } else {
      result->NotImplemented();
    }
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
  if (flutter_controller_) {
    TrayIcon(GetHandle(),NIM_DELETE);
    shortcuts_.Dispose();
    VoxDetachMeters();
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message==kTray) {
    if (lparam==WM_LBUTTONUP) RestoreFromTray(hwnd);
    if (lparam==WM_RBUTTONUP) {
      HMENU menu=CreatePopupMenu();
      AppendMenuW(menu,MF_STRING,1,L"\u6253\u5f00 VoxTower");
      AppendMenuW(menu,MF_STRING,2,L"\u9000\u51fa");
      POINT pt{};
      GetCursorPos(&pt);
      SetForegroundWindow(hwnd);
      const int id=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,pt.x,pt.y,0,hwnd,nullptr);
      DestroyMenu(menu);
      if(id==1) RestoreFromTray(hwnd);
      if(id==2) PostMessageW(hwnd,WM_CLOSE,0,0);
    }
    return 0;
  }
  if (message==kExplorerRestart && tray_hidden_ && !TrayIcon(hwnd,NIM_ADD)) {
    RestoreFromTray(hwnd);
  }
  if (shortcuts_.Handle(message, wparam, lparam)) return 0;
  if (message == WM_SIZE) {
    VoxWindowHidden(wparam == SIZE_MINIMIZED);
    if (wparam==SIZE_MINIMIZED && tray_enabled_ && !tray_hidden_) {
      tray_hidden_=TrayIcon(hwnd,NIM_ADD);
      if(tray_hidden_) ShowWindow(hwnd,SW_HIDE);
    } else if(wparam!=SIZE_MINIMIZED && tray_hidden_) {
      tray_hidden_=false;
      TrayIcon(hwnd,NIM_DELETE);
    }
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
