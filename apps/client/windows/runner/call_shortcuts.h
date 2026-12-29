#pragma once
#include <windows.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <array>
#include <memory>
#include <utility>

// Register only the explicit shortcuts for a live call. No keyboard hook.
// WM_HOTKEY has no key-up counterpart. Check only the active binding while held.
class CallShortcuts {
 public:
  using Value = flutter::EncodableValue;
  using Keys = std::array<int, 7>;
  void Attach(HWND hwnd, flutter::BinaryMessenger* messenger) {
    hwnd_ = hwnd;
    channel_ = std::make_unique<flutter::MethodChannel<Value>>(
        messenger, "voxtower/shortcuts", &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler([this](const auto& call, auto reply) {
      if (call.method_name() == "requestChatAlerts") {
        return reply->Success(Value(true));
      }
      if (call.method_name() == "chatAlert" || call.method_name() == "clearChatAlert") {
        const bool notify = call.method_name() == "chatAlert";
        if (!notify || GetForegroundWindow() != hwnd_) {
          FLASHWINFO flash = {};
          flash.cbSize = sizeof(flash);
          flash.hwnd = hwnd_;
          flash.dwFlags = notify ? FLASHW_TRAY : FLASHW_STOP;
          flash.uCount = notify ? 3 : 0;
          FlashWindowEx(&flash);
        }
        return reply->Success();
      }
      if (call.method_name() == "minimized") {
        return reply->Success(Value(IsIconic(hwnd_) != FALSE));
      }
      if (call.method_name() != "bind") return reply->NotImplemented();
      const auto* list = std::get_if<flutter::EncodableList>(call.arguments());
      if (!list || (list->size() != 3 && list->size() != 7)) return reply->Error("bindings");
      Keys next{};
      for (size_t i = 0; i < list->size(); ++i) {
        auto v = std::get_if<int>(&list->at(i));
        if (!v || *v < 0 || *v > 0x7ff) return reply->Error("shortcut");
        next[i] = *v;
      }
      Clear();
      int failed = 0;
      for (int i = 0; i < 7; ++i) {
        int code = next[i];
        if (!code) continue;
        if (RegisterHotKey(hwnd_, kBase + i, (code >> 8) | MOD_NOREPEAT, code & 255)) {
          keys_[i] = code;
        } else {
          failed |= (1 << i);
        }
      }
      reply->Success(Value(failed));
    });
  }
  void Dispose() {
    Clear();
    if (channel_) channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  bool Handle(UINT msg, WPARAM id, LPARAM data) {
    if (msg == WM_SIZE && channel_) {
      const bool minimized = id == SIZE_MINIMIZED;
      if (minimized != minimized_) {
        minimized_ = minimized;
        channel_->InvokeMethod("minimized", std::make_unique<Value>(minimized));
      }
    }
    if (msg == WM_TIMER && id == kTimer) {
      if (!Down(keys_[0])) Release();
      return true;
    }
    if (msg != WM_HOTKEY || id < kBase || id >= kBase + 7 || !channel_) return false;
    const auto index = static_cast<size_t>(id - kBase);
    const int code = keys_[index];
    if (!code || HIWORD(data) != (code & 255) || (LOWORD(data) & 7) != (code >> 8)) return true;
    if (index == 0) {
      if (held_ || !Down(code) || !SetTimer(hwnd_, kTimer, 16, nullptr)) return true;
      held_ = true;
    }
    // Preserve action 3 for push-to-talk release.
    Emit(static_cast<int>(index < 3 ? index : index + 1));
    return true;
  }

 private:
  static constexpr int kBase = 0x4410;
  static constexpr UINT_PTR kTimer = 0x4415;
  HWND hwnd_ = nullptr;
  bool held_ = false;
  bool minimized_ = false;
  Keys keys_{};
  std::unique_ptr<flutter::MethodChannel<Value>> channel_;
  static bool Down(int code) {
    return GetAsyncKeyState(code & 255) < 0 &&
        (!(code & (MOD_ALT << 8)) || GetAsyncKeyState(VK_MENU) < 0) &&
        (!(code & (MOD_SHIFT << 8)) || GetAsyncKeyState(VK_SHIFT) < 0) &&
        (!(code & (MOD_CONTROL << 8)) || GetAsyncKeyState(VK_CONTROL) < 0);
  }
  void Emit(int action) {
    if (channel_) channel_->InvokeMethod("key", std::make_unique<Value>(action));
  }
  void Release() {
    if (!held_) return;
    KillTimer(hwnd_, kTimer);
    held_ = false;
    Emit(3);
  }
  void Clear() {
    Release();
    for (int i = 0; i < 7; ++i) {
      if (keys_[i]) UnregisterHotKey(hwnd_, kBase + i);
      keys_[i] = 0;
    }
  }
};
