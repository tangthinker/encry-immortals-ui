import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var trayHandler: MacTrayHandler?
  private weak var primaryWindow: NSWindow?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag {
      if let window = primaryWindow ?? mainFlutterWindow {
        if window.isMiniaturized {
          window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
      }
      NSApp.activate(ignoringOtherApps: true)
    }
    return true
  }

  override func applicationWillTerminate(_ notification: Notification) {
    trayHandler?.dispose()
    trayHandler = nil
    super.applicationWillTerminate(notification)
  }

  func configureTray(binaryMessenger: FlutterBinaryMessenger, window: NSWindow) {
    self.primaryWindow = window
    self.trayHandler?.dispose()
    self.trayHandler = MacTrayHandler(binaryMessenger: binaryMessenger, window: window)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

private final class MacTrayHandler: NSObject {
  private let channel: FlutterMethodChannel
  private weak var primaryWindow: NSWindow?
  private var statusItem: NSStatusItem?
  private lazy var trayIcon: NSImage = MacTrayHandler.makeTrayTemplateImage()

  init(binaryMessenger: FlutterBinaryMessenger, window: NSWindow) {
    self.primaryWindow = window
    self.channel = FlutterMethodChannel(
      name: "dev.tangthinker.encry_immortals/tray",
      binaryMessenger: binaryMessenger
    )
    super.init()
    self.channel.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call, result: result)
    }
  }

  func dispose() {
    channel.setMethodCallHandler(nil)
    removeStatusItem()
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "configure":
      let args = call.arguments as? [String: Any]
      let visible = args?["visible"] as? Bool ?? false
      let tooltip = args?["tooltip"] as? String ?? "Encry Immortals"
      let items = args?["items"] as? [[String: Any]] ?? []
      let showDockIcon = args?["showDockIcon"] as? Bool ?? true
      if !visible {
        removeStatusItem()
        applyDockIconVisibility(true)
        result(true)
        return
      }
      let item = ensureStatusItem()
      if let button = item.button {
        button.image = trayIcon
        button.toolTip = tooltip
        button.setAccessibilityTitle("Encry Immortals")
      }
      item.menu = buildMenu(items)
      applyDockIconVisibility(showDockIcon)
      result(true)
    case "dispose":
      removeStatusItem()
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func applyDockIconVisibility(_ showDockIcon: Bool) {
    let targetPolicy: NSApplication.ActivationPolicy = showDockIcon ? .regular : .accessory
    guard NSApp.activationPolicy() != targetPolicy else { return }

    let window = primaryWindow
    let windowWasVisible = (window?.isVisible ?? false) && !(window?.isMiniaturized ?? false)
    let appWasActive = NSApp.isActive

    _ = NSApp.setActivationPolicy(targetPolicy)

    guard windowWasVisible, let window = window else { return }
    DispatchQueue.main.async { [weak window] in
      guard let window = window, NSApp.activationPolicy() == targetPolicy else { return }
      if showDockIcon {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
      } else if appWasActive {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
      } else if !window.isVisible {
        window.orderFront(nil)
      }
    }
  }

  private func ensureStatusItem() -> NSStatusItem {
    if let existing = statusItem {
      return existing
    }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    return item
  }

  private func removeStatusItem() {
    if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
  }

  private func buildMenu(_ items: [[String: Any]]) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for entry in items {
      let type = entry["type"] as? String
      if type == "separator" {
        menu.addItem(NSMenuItem.separator())
        continue
      }
      let id = entry["id"] as? String ?? ""
      let label = entry["label"] as? String ?? ""
      let enabled = entry["enabled"] as? Bool ?? true
      let menuItem = NSMenuItem(
        title: label,
        action: enabled ? #selector(handleMenuItem(_:)) : nil,
        keyEquivalent: ""
      )
      menuItem.target = enabled ? self : nil
      menuItem.isEnabled = enabled
      menuItem.representedObject = id
      menu.addItem(menuItem)
    }
    return menu
  }

  @objc private func handleMenuItem(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String, !id.isEmpty else { return }
    channel.invokeMethod("onMenuItemClick", arguments: id)
  }

  private static func makeTrayTemplateImage() -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: false) { _ in
      NSColor.black.setStroke()

      let ring = NSBezierPath(ovalIn: NSRect(x: 1.75, y: 1.75, width: 14.5, height: 14.5))
      ring.lineWidth = 1.4
      ring.stroke()

      let leftLoop = NSBezierPath(ovalIn: NSRect(x: 4.35, y: 6.75, width: 4.65, height: 4.5))
      leftLoop.lineWidth = 1.35
      leftLoop.stroke()

      let rightLoop = NSBezierPath(ovalIn: NSRect(x: 9.0, y: 6.75, width: 4.65, height: 4.5))
      rightLoop.lineWidth = 1.35
      rightLoop.stroke()

      return true
    }
    image.isTemplate = true
    return image
  }
}
