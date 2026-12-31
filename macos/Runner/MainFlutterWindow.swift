import CFNetwork
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var systemAccentChannel: FlutterMethodChannel?
  private var systemProxyChannel: FlutterMethodChannel?
  private var systemColorsObserver: NSObjectProtocol?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupSystemAccentChannel(controller: flutterViewController)
    setupSystemProxyChannel(controller: flutterViewController)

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

  private func setupSystemProxyChannel(controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "novelai_harness/system_proxy",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getSystemProxy" {
        result(self?.readSystemProxySettings())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.systemProxyChannel = channel
  }

  private func formatHostPort(_ host: String?, _ port: Int?) -> String? {
    guard let rawHost = host?.trimmingCharacters(in: .whitespacesAndNewlines),
          !rawHost.isEmpty,
          let port = port,
          port > 0,
          port <= 65535 else {
      return nil
    }
    if rawHost.contains(":") && !rawHost.hasPrefix("[") {
      return "[\(rawHost)]:\(port)"
    }
    return "\(rawHost):\(port)"
  }

  private func readSystemProxySettings() -> [String: Any] {
    guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
      return ["enabled": false]
    }
    var payload: [String: Any] = [:]

    let httpEnabled = (settings["HTTPEnable"] as? NSNumber)?.boolValue ?? false
    let httpsEnabled = (settings["HTTPSEnable"] as? NSNumber)?.boolValue ?? false
    let socksEnabled = (settings["SOCKSEnable"] as? NSNumber)?.boolValue ?? false
    let pacEnabled = (settings["ProxyAutoConfigEnable"] as? NSNumber)?.boolValue ?? false

    var httpProxy: String?
    if httpEnabled {
      httpProxy = formatHostPort(
        settings["HTTPProxy"] as? String,
        (settings["HTTPPort"] as? NSNumber)?.intValue
      )
      if let httpProxy = httpProxy {
        payload["httpProxy"] = httpProxy
      }
    }

    var httpsProxy: String?
    if httpsEnabled {
      httpsProxy = formatHostPort(
        settings["HTTPSProxy"] as? String,
        (settings["HTTPSPort"] as? NSNumber)?.intValue
      )
      if let httpsProxy = httpsProxy {
        payload["httpsProxy"] = httpsProxy
      }
    }

    var socksProxy: String?
    if socksEnabled {
      socksProxy = formatHostPort(
        settings["SOCKSProxy"] as? String,
        (settings["SOCKSPort"] as? NSNumber)?.intValue
      )
      if let socksProxy = socksProxy {
        payload["socksProxy"] = socksProxy
      }
    }

    var pacUrl: String?
    if pacEnabled,
       let rawPac = (settings["ProxyAutoConfigURLString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !rawPac.isEmpty {
      pacUrl = rawPac
      payload["pacUrl"] = rawPac
    }

    if let exceptions = settings["ExceptionsList"] as? [String], !exceptions.isEmpty {
      payload["bypassList"] = exceptions
    }
    if let excludeSimple = (settings["ExcludeSimpleHostnames"] as? NSNumber)?.boolValue, excludeSimple {
      payload["excludeSimpleHostnames"] = true
    }

    payload["enabled"] = (httpProxy != nil) || (httpsProxy != nil) || (socksProxy != nil) || (pacUrl != nil)
    return payload
  }
}
