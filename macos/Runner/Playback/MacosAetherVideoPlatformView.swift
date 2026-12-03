import AppKit
import CoreGraphics
import FlutterMacOS

/// AppKitView factory for the AetherEngine video surface on macOS. The
/// platform view is screen lifetime while the wrapper and engine are app
/// lifetime, so the view only hosts the wrapper's render view and subtitle
/// overlay while it exists. Same viewType and per-view channel convention as
/// the iOS factory, so the Dart widget works unchanged.
@MainActor
final class MacosAetherVideoViewFactory: NSObject, FlutterPlatformViewFactory {
    static let viewType = "moonfin/aether_video"

    private let messenger: FlutterBinaryMessenger
    private let wrapperProvider: () -> AetherPlayerWrapper

    init(
        messenger: FlutterBinaryMessenger,
        wrapperProvider: @escaping () -> AetherPlayerWrapper
    ) {
        self.messenger = messenger
        self.wrapperProvider = wrapperProvider
        super.init()
    }

    nonisolated func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
        FlutterStandardMessageCodec.sharedInstance()
    }

    // The protocol isn't MainActor annotated, but the engine only calls this
    // on the platform thread.
    nonisolated func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
        MainActor.assumeIsolated {
            MacosAetherVideoContainerView(
                viewId: viewId,
                arguments: args as? [String: Any] ?? [:],
                messenger: messenger,
                wrapper: wrapperProvider())
        }
    }
}

/// Container NSView hosting the engine render view and subtitle overlay.
/// Never participates in hit testing, so every click reaches the Flutter OSD.
final class MacosAetherVideoContainerView: NSView {
    private let channel: FlutterMethodChannel
    private weak var wrapper: AetherPlayerWrapper?

    init(
        viewId: Int64, arguments: [String: Any],
        messenger: FlutterBinaryMessenger, wrapper: AetherPlayerWrapper
    ) {
        channel = FlutterMethodChannel(
            name: "moonfin/aether_video_\(viewId)", binaryMessenger: messenger)
        self.wrapper = wrapper
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        wrapper.attachVideoView(self)
        if let zoom = arguments["zoomMode"] as? String,
            let mode = Self.zoomMode(fromWire: zoom)
        {
            wrapper.setZoomMode(mode)
        }

        channel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call)
            result(nil)
        }
        channel.invokeMethod("onSurfaceReady", arguments: nil)
        wrapper.notifySurfaceReady()
    }

    required init?(coder: NSCoder) {
        fatalError("This view is only created in code")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { wrapper?.notifySurfaceReady() }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func handle(_ call: FlutterMethodCall) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "setZoomMode":
            if let zoom = args["mode"] as? String,
                let mode = Self.zoomMode(fromWire: zoom)
            {
                wrapper?.setZoomMode(mode)
            }
        default:
            break
        }
    }

    /// Accepts the Dart enum names (fit/autoCrop/stretch) and the native raw
    /// values (Fit/Zoom to Fill/Stretch).
    private static func zoomMode(fromWire value: String) -> ZoomMode? {
        switch value {
        case "fit", "Fit": return .fit
        case "autoCrop", "Zoom to Fill": return .zoomToFill
        case "stretch", "Stretch": return .stretch
        default: return nil
        }
    }

    deinit {
        channel.setMethodCallHandler(nil)
        MainActor.assumeIsolated {
            wrapper?.detachVideoView(from: self)
        }
    }
}

/// Public AppKit picture-in-picture for both AVPlayer and sample-buffer output.
/// Reparents the engine's existing render surface, so enhancement, subtitles and
/// the audio clock follow the same session without opening a second player.
@MainActor
final class MacosAetherPictureInPictureController: NSObject, NSWindowDelegate {
    private weak var wrapper: AetherPlayerWrapper?
    private weak var originalHost: NSView?
    private var panel: NSPanel?
    private var restoring = false
    var isActive: Bool { panel != nil }
    init(wrapper: AetherPlayerWrapper) { self.wrapper = wrapper }

    func setEnabled(_ enabled: Bool) throws {
        guard enabled != isActive else { return }
        guard enabled else { restore(); return }
        guard let wrapper, let host = wrapper.videoView, host.window != nil else {
            throw NSError(domain: "EmbyView", code: 3,
                userInfo: [NSLocalizedDescriptionKey: "画面尚未就绪"])
        }
        originalHost = host
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered, defer: false)
        window.title = "画中画"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 260, height: 180)
        window.delegate = self
        let root = NSView(frame: window.contentView!.bounds)
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor
        let video = NSView(frame: NSRect(x: 0, y: 36, width: root.bounds.width, height: root.bounds.height - 36))
        video.autoresizingMask = [.width, .height]
        root.addSubview(video)
        let toggle = NSButton(title: "播放 / 暂停", target: self, action: #selector(togglePlayback))
        toggle.frame = NSRect(x: 8, y: 4, width: 120, height: 28)
        let back = NSButton(title: "返回播放器", target: self, action: #selector(returnToPlayer))
        back.frame = NSRect(x: 140, y: 4, width: 120, height: 28)
        root.addSubview(toggle)
        root.addSubview(back)
        window.contentView = root
        panel = window
        wrapper.attachVideoView(video)
        AetherPlayerWrapper.sharedEngine()?.pictureInPictureActive = true
        if let screen = host.window?.screen {
            window.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 500, y: screen.visibleFrame.minY + 24))
        }
        window.orderFrontRegardless()
    }
    @objc private func togglePlayback() {
        guard let wrapper else { return }
        wrapper.onNowPlayingCommand?(["event": wrapper.isPlaying ? "pause" : "play"])
    }
    @objc private func returnToPlayer() { restore() }
    func windowWillClose(_ notification: Notification) { restore() }
    private func restore() {
        guard !restoring, let window = panel else { return }
        restoring = true
        panel = nil
        if let originalHost { wrapper?.attachVideoView(originalHost) }
        else if let host = wrapper?.videoView { wrapper?.detachVideoView(from: host) }
        AetherPlayerWrapper.sharedEngine()?.pictureInPictureActive = false
        window.delegate = nil
        window.close()
        originalHost = nil
        restoring = false
        if let wrapper { wrapper.onNativePlaybackEvent?(wrapper.nativePlaybackPayload()) }
    }
}


/// Pure physical mode selection. Keep the current mode if it fits exactly;
/// choose an integer multiple in its resolution before changing resolution.
struct EmbyViewDisplayMode {
    let id: Int32
    let width: Int
    let height: Int
    let hz: Double

    static func eligible(mode: String, fps: Double) -> Bool {
        fps.isFinite && fps > 0 && (mode == "auto" ||
            (mode == "only24p" && min(abs(fps - 24), abs(fps - 23.976)) <= 0.08))
    }

    static func choose(_ modes: [Self], current: Self, fps: Double) -> Self? {
        guard fps.isFinite, fps > 0 else { return nil }
        func error(_ mode: Self) -> Double {
            let ratio = mode.hz / fps
            let multiple = ratio.rounded()
            return multiple >= 1 ? abs(ratio / multiple - 1) : .infinity
        }
        return modes.filter { $0.hz > 0 && error($0) <= 0.005 }.min { a, b in
            func score(_ mode: Self) -> [Double] {
                [mode.width == current.width && mode.height == current.height ? 0 : 1,
                 error(mode) <= 0.0005 ? 0 : 1,
                 mode.id == current.id ? 0 : 1,
                 abs(Double(mode.width * mode.height - current.width * current.height)),
                 mode.hz]
            }
            return score(a).lexicographicallyPrecedes(score(b))
        }
    }

    init(id: Int32, width: Int, height: Int, hz: Double) {
        self.id = id; self.width = width; self.height = height; self.hz = hz
    }
    init(_ mode: CGDisplayMode) {
        self.init(id: mode.ioDisplayModeID, width: mode.pixelWidth, height: mode.pixelHeight, hz: mode.refreshRate)
    }
}

/// Session-only display ownership. Screen changes and window lifecycle restore
/// the exact original CoreGraphics mode, never a guessed 60Hz default.
@MainActor
final class EmbyViewFrameRateController {
    private weak var window: NSWindow?
    private let wrapperProvider: () -> AetherPlayerWrapper?
    private var channel: FlutterMethodChannel?
    private var observers: [NSObjectProtocol] = []
    private var generation = 0
    private var mode = "off"
    private var hint: Double?
    private var original: (display: CGDirectDisplayID, mode: CGDisplayMode)?
    private var requested: Int32?
    private var requestedAt = Date.distantPast
    private var leavingFullscreen = false
    private var requesting = false

    init(window: NSWindow, messenger: FlutterBinaryMessenger, wrapperProvider: @escaping () -> AetherPlayerWrapper?) {
        self.window = window
        self.wrapperProvider = wrapperProvider
        let channel = FlutterMethodChannel(name: "embyview/display_mode", binaryMessenger: messenger)
        self.channel = channel
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { result(nil); return }
            let args = call.arguments as? [String: Any] ?? [:]
            switch call.method {
            case "set":
                let next = args["generation"] as? Int ?? 0
                let nextMode = args["mode"] as? String ?? "off"
                if self.generation != next || self.mode != nextMode { self.requested = nil }
                self.generation = next
                self.mode = nextMode
                self.hint = args["sourceFps"] as? Double
                result(self.reconcile())
            case "status":
                result(self.reconcile())
            case "restore":
                self.generation = 0
                self.mode = "off"
                self.hint = nil
                self.restore()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
        let nc = NotificationCenter.default
        func observe(_ name: Notification.Name, _ object: Any?, _ change: @escaping @MainActor (EmbyViewFrameRateController) -> Void) {
            observers.append(nc.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { change(self) } }
            })
        }
        observe(NSWindow.didEnterFullScreenNotification, window) { $0.leavingFullscreen = false; _ = $0.reconcile() }
        observe(NSWindow.willExitFullScreenNotification, window) { $0.leavingFullscreen = true; $0.restore() }
        observe(NSWindow.didExitFullScreenNotification, window) { $0.leavingFullscreen = false; _ = $0.reconcile() }
        observe(NSWindow.didChangeScreenNotification, window) { _ = $0.reconcile() }
        observe(NSApplication.didChangeScreenParametersNotification, nil) { _ = $0.reconcile() }
        observe(NSWindow.willCloseNotification, window) { $0.generation = 0; $0.restore() }
        observe(NSApplication.willTerminateNotification, nil) { $0.generation = 0; $0.restore() }
    }

    @discardableResult private func restore() -> Bool {
        guard let original else { requested = nil; return true }
        // If the display was disconnected there is no physical mode to restore.
        if CGDisplayIsActive(original.display) != 0 &&
            CGDisplayCopyDisplayMode(original.display)?.ioDisplayModeID != original.mode.ioDisplayModeID {
            guard CGDisplaySetDisplayMode(original.display, original.mode, nil) == .success,
                  CGDisplayCopyDisplayMode(original.display)?.ioDisplayModeID == original.mode.ioDisplayModeID else { return false }
        }
        self.original = nil
        requested = nil
        return true
    }

    private func reconcile() -> [String: Any] {
        let display = (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let wrapper = wrapperProvider()
        let actualFps = wrapper?.sourceGeneration == generation && wrapper?.nativePlaybackPayload()["firstFrame"] as? Bool == true
            ? AetherPlayerWrapper.sharedEngine()?.sourceVideoFrameRate : nil
        let fps = actualFps ?? hint
        func snapshot(_ state: String, _ reason: String? = nil) -> [String: Any] {
            var value: [String: Any] = ["sourceGeneration": generation, "mode": mode, "state": state]
            if let fps, fps.isFinite, fps > 0 { value["sourceFps"] = fps }
            if let display, let current = CGDisplayCopyDisplayMode(display), current.refreshRate > 0 { value["displayHz"] = current.refreshRate }
            if let reason { value["reason"] = reason }
            return value
        }
        if requesting { return snapshot("switching") }
        requesting = true
        defer { requesting = false }
        if let original, original.display != display, !restore() {
            return snapshot("unavailable", "original display mode not restored")
        }
        func restored(_ state: String, _ reason: String) -> [String: Any] {
            restore() ? snapshot(state, reason) : snapshot("unavailable", "original display mode not restored")
        }
        guard generation > 0, mode != "off" else { return restored("idle", "off") }
        guard let display, CGDisplayIsBuiltin(display) == 0 else { return restored("unavailable", "external display required") }
        guard window?.styleMask.contains(.fullScreen) == true, !leavingFullscreen else { return restored("idle", "fullscreen required") }
        guard let fps, fps.isFinite, fps > 0 else { return restored("idle", "unknown source frame rate") }
        guard EmbyViewDisplayMode.eligible(mode: mode, fps: fps) else { return restored("idle", "not 24p") }
        guard let current = CGDisplayCopyDisplayMode(display), let modes = CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode] else {
            return restored("unsupported", "display modes unavailable")
        }
        let reference = original?.mode ?? current
        guard let choice = EmbyViewDisplayMode.choose(modes.map(EmbyViewDisplayMode.init), current: EmbyViewDisplayMode(reference), fps: fps),
              let target = modes.first(where: { $0.ioDisplayModeID == choice.id }) else {
            return restored("unavailable", "no matching display mode")
        }
        if current.ioDisplayModeID == choice.id { return snapshot("matched") }
        if requested != choice.id {
            if original == nil { original = (display, current) }
            requested = choice.id
            requestedAt = Date()
            if CGDisplaySetDisplayMode(display, target, nil) != .success {
                // Retain the failed target so a status read never reissues the same request.
                _ = restore()
                requested = choice.id
                requestedAt = .distantPast
                return snapshot("unavailable", "display mode request rejected")
            }
        }
        if CGDisplayCopyDisplayMode(display)?.ioDisplayModeID == choice.id { return snapshot("matched") }
        return Date().timeIntervalSince(requestedAt) < 4 ? snapshot("switching") : snapshot("unavailable", "display did not apply requested mode")
    }
}
