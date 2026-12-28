import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var systemAccentChannel: FlutterMethodChannel?
  private var systemColorsObserver: NSObjectProtocol?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupSystemAccentChannel(controller: flutterViewController)

    super.awakeFromNib()
  }

  deinit {
    if let observer = systemColorsObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func setupSystemAccentChannel(controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "novelai_harness/system_accent",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getAccentColor" {
        result(self?.readSystemAccentColorArgb())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.systemAccentChannel = channel
    systemColorsObserver = NotificationCenter.default.addObserver(
      forName: NSColor.systemColorsDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let argb = self?.readSystemAccentColorArgb() else { return }
      self?.systemAccentChannel?.invokeMethod("onAccentColorChanged", arguments: argb)
    }
  }

  private func readSystemAccentColorArgb() -> Int? {
    if #available(macOS 10.14, *) {
      guard let rgb = NSColor.controlAccentColor.usingColorSpace(.sRGB) else {
        return nil
      }
      let r = Int(round(rgb.redComponent * 255.0)) & 0xFF
      let g = Int(round(rgb.greenComponent * 255.0)) & 0xFF
      let b = Int(round(rgb.blueComponent * 255.0)) & 0xFF
      return (0xFF << 24) | (r << 16) | (g << 8) | b
    }
    return nil
  }
}
