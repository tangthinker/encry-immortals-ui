#include "flutter_window.h"

#include <shellapi.h>

#include <algorithm>
#include <climits>
#include <iterator>
#include <optional>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayIconMessage = WM_APP + 1;
constexpr UINT kTrayMenuCommandBase = 1000;

std::wstring Utf16FromUtf8(const std::string& utf8_string) {
  if (utf8_string.empty() || utf8_string.size() > static_cast<size_t>(INT_MAX)) {
    return std::wstring();
  }
  const int src_len = static_cast<int>(utf8_string.size());
  const int target_length =
      MultiByteToWideChar(CP_UTF8, 0, utf8_string.data(), src_len, nullptr, 0);
  if (target_length <= 0) {
    return std::wstring();
  }
  std::wstring utf16_string(static_cast<size_t>(target_length), L'\0');
  const int converted_length = MultiByteToWideChar(
      CP_UTF8, 0, utf8_string.data(), src_len, utf16_string.data(),
      target_length);
  if (converted_length <= 0) {
    return std::wstring();
  }
  return utf16_string;
}

bool ReadBoolOrDefault(const flutter::EncodableMap& map,
                       const char* key,
                       bool default_value) {
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return default_value;
  }
  const auto* value = std::get_if<bool>(&it->second);
  return value != nullptr ? *value : default_value;
}

std::string ReadStringOrDefault(const flutter::EncodableMap& map,
                                const char* key,
                                const char* default_value) {
  const auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) {
    return std::string(default_value);
  }
  const auto* value = std::get_if<std::string>(&it->second);
  return value != nullptr ? *value : std::string(default_value);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  DestroyTrayIcon();
}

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
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");
  SetupTrayChannel();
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
  if (tray_channel_) {
    tray_channel_->SetMethodCallHandler(nullptr);
    tray_channel_.reset();
  }
  DestroyTrayIcon();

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

  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    if (tray_visible_) {
      tray_added_ = false;
      UpdateTrayIcon();
    }
    return 0;
  }

  if (message == kTrayIconMessage) {
    const UINT tray_event = LOWORD(lparam);
    if (tray_event == WM_LBUTTONUP || tray_event == WM_LBUTTONDBLCLK) {
      if (tray_channel_) {
        tray_channel_->InvokeMethod("onTrayClick", nullptr);
      }
      return 0;
    }
    if (tray_event == WM_RBUTTONUP || tray_event == WM_CONTEXTMENU) {
      ShowTrayContextMenu(hwnd);
      return 0;
    }
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::SetupTrayChannel() {
  if (!flutter_controller_ || !flutter_controller_->engine()) {
    return;
  }
  tray_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "dev.tangthinker.encry_immortals/tray",
          &flutter::StandardMethodCodec::GetInstance());
  tray_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleTrayMethodCall(call, std::move(result));
      });
}

void FlutterWindow::HandleTrayMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "configure") {
    const auto* args = call.arguments() != nullptr
                           ? std::get_if<flutter::EncodableMap>(call.arguments())
                           : nullptr;
    if (args == nullptr) {
      result->Error("invalid_args", "Expected tray configuration map.");
      return;
    }

    tray_visible_ = ReadBoolOrDefault(*args, "visible", false);
    tray_tooltip_ = ReadStringOrDefault(*args, "tooltip", "Encry Immortals");

    std::vector<TrayMenuItemData> parsed_items;
    const auto items_it = args->find(flutter::EncodableValue("items"));
    if (items_it != args->end()) {
      const auto* raw_items =
          std::get_if<flutter::EncodableList>(&items_it->second);
      if (raw_items != nullptr) {
        for (const auto& raw_entry : *raw_items) {
          const auto* entry_map = std::get_if<flutter::EncodableMap>(&raw_entry);
          if (entry_map == nullptr) {
            continue;
          }
          TrayMenuItemData item;
          const std::string item_type =
              ReadStringOrDefault(*entry_map, "type", "item");
          if (item_type == "separator") {
            item.is_separator = true;
          } else {
            item.id = ReadStringOrDefault(*entry_map, "id", "");
            item.label = ReadStringOrDefault(*entry_map, "label", "");
            item.enabled = ReadBoolOrDefault(*entry_map, "enabled", true);
          }
          parsed_items.push_back(std::move(item));
        }
      }
    }
    tray_menu_items_ = std::move(parsed_items);

    const bool ok = UpdateTrayIcon();
    result->Success(flutter::EncodableValue(ok));
    return;
  }

  if (call.method_name() == "dispose") {
    tray_visible_ = false;
    DestroyTrayIcon();
    result->Success(flutter::EncodableValue(true));
    return;
  }

  result->NotImplemented();
}

bool FlutterWindow::UpdateTrayIcon() {
  if (!tray_visible_) {
    RemoveTrayIcon();
    return true;
  }

  HWND hwnd = GetHandle();
  if (hwnd == nullptr) {
    return false;
  }

  if (tray_icon_ == nullptr) {
    tray_icon_ = static_cast<HICON>(LoadImageW(
        GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
        GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON),
        LR_DEFAULTCOLOR));
  }

  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayIconMessage;
  nid.hIcon = tray_icon_;

  const std::wstring tooltip = Utf16FromUtf8(tray_tooltip_);
  const size_t max_chars = std::size(nid.szTip) - 1;
  const size_t copy_len = (std::min)(tooltip.size(), max_chars);
  for (size_t i = 0; i < copy_len; ++i) {
    nid.szTip[i] = tooltip[i];
  }
  nid.szTip[copy_len] = L'\0';

  if (!tray_added_) {
    if (!Shell_NotifyIconW(NIM_ADD, &nid)) {
      return false;
    }
    tray_added_ = true;
    return true;
  }

  if (!Shell_NotifyIconW(NIM_MODIFY, &nid)) {
    if (!Shell_NotifyIconW(NIM_ADD, &nid)) {
      tray_added_ = false;
      return false;
    }
  }
  return true;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_added_) {
    return;
  }
  HWND hwnd = GetHandle();
  if (hwnd != nullptr) {
    NOTIFYICONDATAW nid = {};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd;
    nid.uID = kTrayIconId;
    Shell_NotifyIconW(NIM_DELETE, &nid);
  }
  tray_added_ = false;
}

void FlutterWindow::DestroyTrayIcon() {
  RemoveTrayIcon();
  if (tray_icon_ != nullptr) {
    DestroyIcon(tray_icon_);
    tray_icon_ = nullptr;
  }
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }

  std::vector<std::string> command_ids;
  for (const auto& item : tray_menu_items_) {
    if (item.is_separator) {
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
      continue;
    }
    const UINT cmd_id =
        kTrayMenuCommandBase + static_cast<UINT>(command_ids.size());
    command_ids.push_back(item.id);
    const std::wstring label = Utf16FromUtf8(item.label);
    const UINT flags =
        MF_STRING | (item.enabled ? MF_ENABLED : (MF_DISABLED | MF_GRAYED));
    AppendMenuW(menu, flags, cmd_id, label.c_str());
  }

  POINT pt = {};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  const BOOL raw_cmd = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, pt.x, pt.y, 0, hwnd,
      nullptr);
  PostMessageW(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);

  if (raw_cmd > 0) {
    const UINT selected = static_cast<UINT>(raw_cmd);
    if (selected >= kTrayMenuCommandBase) {
      const size_t idx = static_cast<size_t>(selected - kTrayMenuCommandBase);
      if (idx < command_ids.size() && tray_channel_) {
        tray_channel_->InvokeMethod(
            "onMenuItemClick",
            std::make_unique<flutter::EncodableValue>(command_ids[idx]));
      }
    }
  }
}
