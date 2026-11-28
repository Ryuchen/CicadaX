import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let controller = FlutterViewController()
    contentViewController = controller
    minSize = NSSize(width: 690, height: 530)
    let screenSize = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1300, height: 840)
    setContentSize(NSSize(width: min(1340, screenSize.width - 32), height: min(840, screenSize.height - 70)))
    title = "CicadaX"
    center()
    RegisterGeneratedPlugins(registry: controller)
    let channel = FlutterMethodChannel(name: "cicadax/workspace", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "storage":
        do {
          let url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          result(url.appendingPathComponent("CicadaX", isDirectory: true).path)
        } catch {
          result(FlutterError(code: "storage", message: "Could not open local storage.", details: nil))
        }
      case "research":
        let url = URL(string: "https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly")!
        result(NSWorkspace.shared.open(url))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    super.awakeFromNib()
  }
}
