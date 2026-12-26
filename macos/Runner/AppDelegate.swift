import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate {
  private var statusItem: NSStatusItem?
  private var trayChannel: FlutterMethodChannel?
  private weak var mainWindowRef: NSWindow?
  private var isAllowingQuit = false

  private var statusMenuItem: NSMenuItem?
  private var toggleConnectionItem: NSMenuItem?
  private var toggleTunItem: NSMenuItem?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      showMainWindow()
    }
    return true
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if isAllowingQuit {
      return .terminateNow
    }
    if let channel = trayChannel {
      channel.invokeMethod("prepareQuit", arguments: nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
        guard let self = self, !self.isAllowingQuit else { return }
        self.isAllowingQuit = true
        NSApp.reply(toApplicationShouldTerminate: true)
      }
      return .terminateLater
    }
    return .terminateNow
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    sender.orderOut(nil)
    return false
  }

  func setupTray(controller: FlutterViewController, window: NSWindow) {
    mainWindowRef = window
    window.delegate = self

    let channel = FlutterMethodChannel(
      name: "com.airflow/tray",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "updateStatus":
        if let args = call.arguments as? [String: Any] {
          let connected = args["connected"] as? Bool ?? false
          let subtitle = args["subtitle"] as? String ?? ""
          let tunEnabled = args["tunEnabled"] as? Bool ?? false
          self.updateTrayMenu(connected: connected, subtitle: subtitle, tunEnabled: tunEnabled)
        }
        result(nil)
      case "quitNow":
        self.isAllowingQuit = true
        NSApp.reply(toApplicationShouldTerminate: true)
        NSApp.terminate(nil)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    trayChannel = channel

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      if #available(macOS 11.0, *),
        let image = NSImage(systemSymbolName: "wind", accessibilityDescription: "AirFlow")
      {
        image.isTemplate = true
        button.image = image
      } else {
        button.title = "AF"
      }
      button.toolTip = "AirFlow"
    }

    let menu = NSMenu()
    let statusLine = NSMenuItem(title: "AirFlow · 未连接", action: nil, keyEquivalent: "")
    statusLine.isEnabled = false
    menu.addItem(statusLine)
    statusMenuItem = statusLine

    menu.addItem(NSMenuItem.separator())

    let showItem = NSMenuItem(title: "显示 AirFlow", action: #selector(handleShowWindow), keyEquivalent: "")
    showItem.target = self
    menu.addItem(showItem)

    let connItem = NSMenuItem(title: "连接", action: #selector(handleToggleConnection), keyEquivalent: "")
    connItem.target = self
    menu.addItem(connItem)
    toggleConnectionItem = connItem

    let tunItem = NSMenuItem(title: "全局增强 (TUN 模式)", action: #selector(handleToggleTun), keyEquivalent: "")
    tunItem.target = self
    tunItem.state = .off
    menu.addItem(tunItem)
    toggleTunItem = tunItem

    menu.addItem(NSMenuItem.separator())

    let quitItem = NSMenuItem(title: "退出 AirFlow", action: #selector(handleQuit), keyEquivalent: "q")
    quitItem.target = self
    menu.addItem(quitItem)

    item.menu = menu
    statusItem = item
  }

  private func updateTrayMenu(connected: Bool, subtitle: String, tunEnabled: Bool) {
    if let button = statusItem?.button {
      let symbolName = connected ? "wind.circle.fill" : "wind"
      if #available(macOS 11.0, *),
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "AirFlow")
      {
        image.isTemplate = true
        button.image = image
      } else {
        button.title = connected ? "AF●" : "AF"
      }
    }
    if connected {
      let detail = subtitle.isEmpty ? "已连接" : "已连接 (\(subtitle))"
      statusMenuItem?.title = "AirFlow · \(detail)"
      toggleConnectionItem?.title = "断开连接"
    } else {
      statusMenuItem?.title = "AirFlow · 未连接"
      toggleConnectionItem?.title = "连接"
    }
    toggleTunItem?.state = tunEnabled ? .on : .off
  }

  private func showMainWindow() {
    guard let window = mainWindowRef ?? mainFlutterWindow else { return }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  @objc private func handleShowWindow() {
    showMainWindow()
  }

  @objc private func handleToggleConnection() {
    trayChannel?.invokeMethod("toggleConnection", arguments: nil)
  }

  @objc private func handleToggleTun() {
    trayChannel?.invokeMethod("toggleTun", arguments: nil)
  }

  @objc private func handleQuit() {
    NSApp.terminate(nil)
  }
}
