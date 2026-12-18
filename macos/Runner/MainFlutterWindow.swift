import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "Encry Immortals"
    self.setContentSize(NSSize(width: 1220, height: 820))
    self.minSize = NSSize(width: 960, height: 640)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.isMovableByWindowBackground = false
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.configureTray(
        binaryMessenger: flutterViewController.engine.binaryMessenger,
        window: self
      )
    }

    super.awakeFromNib()
  }
}
