import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSMenuItemValidation {
  private var nextEpisodeEnabled = true
  private var menuChannel: FlutterMethodChannel?
  private var appearanceObservation: NSKeyValueObservation?
  private var activeDownloads = 0
  private var downloadActivity: NSObjectProtocol?
  private var terminationApproved = false
  private var recordingShortcut = false
  private var activeShortcutSpecs: [String: (String, NSEvent.ModifierFlags)] = [:]
  private var capturedDefaultShortcuts = false

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    updateDockIconForAppearance()
    appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async {
        self?.updateDockIconForAppearance()
      }
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    if let token = downloadActivity {
      ProcessInfo.processInfo.endActivity(token)
      downloadActivity = nil
    }
    appearanceObservation?.invalidate()
    appearanceObservation = nil
    super.applicationWillTerminate(notification)
  }

  private func updateDockIconForAppearance() {
    let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
    if match == .darkAqua, let darkIcon = NSImage(named: NSImage.Name("AppIconDarkDock")) {
      NSApp.applicationIconImage = darkIcon
    } else {
      NSApp.applicationIconImage = nil
    }
  }

  func bindMenuChannel(_ channel: FlutterMethodChannel) {
    menuChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setNextEpisodeEnabled":
        self?.nextEpisodeEnabled = call.arguments as? Bool ?? true
        result(nil)
      case "updateActiveDownloads":
        self?.updateActiveDownloads(call.arguments as? Int ?? 0)
        result(nil)
      case "updateZones":
        let names = (call.arguments as? [String: Any])?["names"] as? [String] ?? []
        self?.updateZoneMenuItems(names)
        result(nil)
      case "updateShortcuts":
        let payload = call.arguments as? [String: Any] ?? [:]
        self?.updateShortcutMenuItems(payload)
        result(nil)
      case "setRecordingShortcut":
        let recording = (call.arguments as? [String: Any])?["recording"] as? Bool ?? false
        self?.setRecordingShortcut(recording)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func updateActiveDownloads(_ count: Int) {
    let normalized = max(0, count)
    activeDownloads = normalized
    if normalized > 0 {
      if downloadActivity == nil {
        downloadActivity = ProcessInfo.processInfo.beginActivity(
          options: [.userInitiated],
          reason: "下载进行中"
        )
      }
    } else if let token = downloadActivity {
      ProcessInfo.processInfo.endActivity(token)
      downloadActivity = nil
    }
  }

  private func customizableMenuItem(for action: String) -> NSMenuItem? {
    guard let mainMenu = NSApp.mainMenu else { return nil }
    let targetSelector: Selector?
    let requiredTitle: String?
    switch action {
    case "settings":
      targetSelector = #selector(embyViewSettings(_:))
      requiredTitle = nil
    case "search":
      targetSelector = #selector(embyViewSearch(_:))
      requiredTitle = "查找"
    case "commandPalette":
      targetSelector = #selector(embyViewCommandPalette(_:))
      requiredTitle = nil
    case "back":
      targetSelector = #selector(embyViewBack(_:))
      requiredTitle = nil
    case "shortcuts":
      targetSelector = #selector(embyViewShortcuts(_:))
      requiredTitle = nil
    default:
      return nil
    }
    guard let sel = targetSelector else { return nil }
    for top in mainMenu.items {
      guard let submenu = top.submenu else { continue }
      for item in submenu.items where item.action == sel {
        if let title = requiredTitle, item.title != title { continue }
        return item
      }
    }
    return nil
  }

  private func captureDefaultShortcutSpecsIfNeeded() {
    guard !capturedDefaultShortcuts else { return }
    capturedDefaultShortcuts = true
    for action in ["settings", "search", "commandPalette", "back", "shortcuts"] {
      if let item = customizableMenuItem(for: action) {
        activeShortcutSpecs[action] = (item.keyEquivalent, item.keyEquivalentModifierMask)
      }
    }
  }

  private func applyShortcutSpecs() {
    for (action, spec) in activeShortcutSpecs {
      guard let item = customizableMenuItem(for: action) else { continue }
      if recordingShortcut {
        item.keyEquivalent = ""
        item.keyEquivalentModifierMask = []
      } else {
        item.keyEquivalent = spec.0
        item.keyEquivalentModifierMask = spec.1
      }
    }
  }

  private func updateShortcutMenuItems(_ payload: [String: Any]) {
    captureDefaultShortcutSpecsIfNeeded()
    for (action, raw) in payload {
      if raw is NSNull {
        activeShortcutSpecs[action] = ("", [])
        continue
      }
      guard let dict = raw as? [String: Any],
            let key = dict["key"] as? String else {
        activeShortcutSpecs[action] = ("", [])
        continue
      }
      var mask: NSEvent.ModifierFlags = []
      if dict["meta"] as? Bool == true { mask.insert(.command) }
      if dict["control"] as? Bool == true { mask.insert(.control) }
      if dict["alt"] as? Bool == true { mask.insert(.option) }
      if dict["shift"] as? Bool == true { mask.insert(.shift) }
      activeShortcutSpecs[action] = (key, mask)
    }
    applyShortcutSpecs()
  }

  private func setRecordingShortcut(_ recording: Bool) {
    captureDefaultShortcutSpecsIfNeeded()
    recordingShortcut = recording
    applyShortcutSpecs()
  }

  private func updateZoneMenuItems(_ names: [String]) {
    guard let mainMenu = NSApp.mainMenu else { return }
    for item in mainMenu.items {
      guard let submenu = item.submenu else { continue }
      for idx in 0..<5 {
        guard let zoneItem = submenu.item(withTag: 101 + idx) else { continue }
        if names.isEmpty {
          zoneItem.title = "分区 \(idx + 1)"
          zoneItem.isHidden = false
        } else if idx < names.count {
          zoneItem.title = names[idx]
          zoneItem.isHidden = false
        } else {
          zoneItem.isHidden = true
        }
      }
    }
  }

  private func dispatchMenuAction(_ action: String, completion: ((Any?) -> Void)? = nil) {
    guard let channel = menuChannel else {
      completion?(nil)
      return
    }
    channel.invokeMethod("menuAction", arguments: ["action": action], result: completion)
  }

  // MARK: - EmbyView Menu

  @IBAction func embyViewAbout(_ sender: Any?) {
    dispatchMenuAction("about")
  }

  @IBAction func embyViewSettings(_ sender: Any?) {
    dispatchMenuAction("settings")
  }

  @IBAction func embyViewSignOut(_ sender: Any?) {
    dispatchMenuAction("signOut")
  }

  // MARK: - Edit / Go Menu

  @IBAction func embyViewSearch(_ sender: Any?) {
    dispatchMenuAction("search")
  }

  @IBAction func embyViewGoHome(_ sender: Any?) {
    dispatchMenuAction("goHome")
  }

  @IBAction func embyViewGoZone1(_ sender: Any?) {
    dispatchMenuAction("goZone1")
  }

  @IBAction func embyViewGoZone2(_ sender: Any?) {
    dispatchMenuAction("goZone2")
  }

  @IBAction func embyViewGoZone3(_ sender: Any?) {
    dispatchMenuAction("goZone3")
  }

  @IBAction func embyViewGoZone4(_ sender: Any?) {
    dispatchMenuAction("goZone4")
  }

  @IBAction func embyViewGoZone5(_ sender: Any?) {
    dispatchMenuAction("goZone5")
  }

  @IBAction func embyViewCommandPalette(_ sender: Any?) {
    dispatchMenuAction("commandPalette")
  }

  @IBAction func embyViewBack(_ sender: Any?) {
    dispatchMenuAction("back")
  }

  // MARK: - Playback Menu

  @IBAction func embyViewPlayPause(_ sender: Any?) {
    dispatchMenuAction("playPause")
  }

  @IBAction func embyViewSeekBack10(_ sender: Any?) {
    dispatchMenuAction("seekBack10")
  }

  @IBAction func embyViewSeekForward10(_ sender: Any?) {
    dispatchMenuAction("seekForward10")
  }

  @IBAction func embyViewPreviousCue(_ sender: Any?) {
    dispatchMenuAction("previousCue")
  }

  @IBAction func embyViewNextCue(_ sender: Any?) {
    dispatchMenuAction("nextCue")
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    return menuItem.action != #selector(embyViewNextEpisode(_:)) || nextEpisodeEnabled
  }

  @IBAction func embyViewNextEpisode(_ sender: Any?) {
    dispatchMenuAction("nextEpisode")
  }

  @IBAction func embyViewSubtitlePanel(_ sender: Any?) {
    dispatchMenuAction("subtitlePanel")
  }

  @IBAction func embyViewAiSubtitle(_ sender: Any?) {
    dispatchMenuAction("aiSubtitle")
  }

  @IBAction func embyViewToggleAnime4k(_ sender: Any?) {
    dispatchMenuAction("toggleAnime4k")
  }

  @IBAction func embyViewToggleFullscreen(_ sender: Any?) {
    dispatchMenuAction("toggleFullscreen") { [weak self] result in
      if (result as? Bool) != true {
        self?.mainFlutterWindow?.toggleFullScreen(sender)
      }
    }
  }

  // MARK: - Help Menu

  @IBAction func embyViewShortcuts(_ sender: Any?) {
    dispatchMenuAction("shortcuts")
  }

  @IBAction func embyViewExportDiagnostics(_ sender: Any?) {
    dispatchMenuAction("exportDiagnostics")
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  private func showMainWindow() {
    if mainFlutterWindow?.isMiniaturized == true { mainFlutterWindow?.deminiaturize(nil) }
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if let modal = sender.modalWindow {
      modal.makeKeyAndOrderFront(nil)
    } else {
      showMainWindow()
    }
    return false
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    // Flutter 收到 Dart 的退出答复后会再次进入此回调。
    if !terminationApproved && activeDownloads > 0 {
      showMainWindow()
      let alert = NSAlert()
      alert.messageText = "还有 \(activeDownloads) 个下载在进行"
      alert.informativeText = "退出后下载会暂停，下次打开 EmbyView 时继续。"
      let quit = alert.addButton(withTitle: "退出")
      let cancel = alert.addButton(withTitle: "取消")
      quit.keyEquivalent = ""
      cancel.keyEquivalent = "\r"
      alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
      // 主窗口恢复后才把键盘交给提示框，避免回车落到播放器。
      RunLoop.main.perform(inModes: [.modalPanel]) {
        alert.window.makeKeyAndOrderFront(nil)
      }
      guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
    }
    terminationApproved = true
    return super.applicationShouldTerminate(sender)
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
