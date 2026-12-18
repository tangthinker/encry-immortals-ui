#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>
#include <vector>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  struct TrayMenuItemData {
    bool is_separator = false;
    std::string id;
    std::string label;
    bool enabled = true;
  };

  void SetupTrayChannel();
  void HandleTrayMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  bool UpdateTrayIcon();
  void RemoveTrayIcon();
  void DestroyTrayIcon();
  void ShowTrayContextMenu(HWND hwnd);

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> tray_channel_;
  UINT taskbar_created_message_ = 0;
  HICON tray_icon_ = nullptr;
  bool tray_visible_ = false;
  bool tray_added_ = false;
  std::string tray_tooltip_ = "Encry Immortals";
  std::vector<TrayMenuItemData> tray_menu_items_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
