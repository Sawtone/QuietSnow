import AppKit
import SnowCore

/// Only AppKit uses a bottom-left origin. Keep even off-primary displays in points.
struct DisplayLayout: Equatable {
    let screen: CGRect
    let safeTop: CGFloat
    let panel: CGRect
    let canvas: CGRect

    init(frame: CGRect, visibleFrame: CGRect, safeTop: CGFloat, primaryTop: CGFloat) {
        self.safeTop = safeTop
        screen = CGRect(x: frame.minX, y: primaryTop - frame.maxY,
                        width: frame.width, height: frame.height)
        // Leave the menu bar alone. The Dock and floating panels are above our level.
        let top = min(frame.height, max(safeTop, frame.maxY - visibleFrame.maxY))
        panel = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height - top)
        canvas = CGRect(x: screen.minX, y: screen.minY + top, width: panel.width, height: panel.height)
    }

    static func cursor(_ point: CGPoint, primaryTop: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryTop - point.y)
    }

    static func independent(_ layouts: [DisplayLayout]) -> [DisplayLayout] {
        // Mirrored outputs share one logical desktop.
        var seen: [CGRect] = []
        return layouts.filter {
            guard !$0.canvas.isEmpty, !seen.contains($0.screen) else { return false }
            seen.append($0.screen)
            return true
        }
    }
}

/// A pure projection of one front-to-back sample. Never inspect window titles.
struct WindowMetadata {
    static let ignoredBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.systemuiserver",
        "com.apple.WindowManager",
        "com.apple.wallpaper.agent",
        "com.apple.loginwindow",
        "com.apple.Spotlight"
    ]

    static let screenshotBundleIDs: Set<String> = [
        "com.apple.screencaptureui",
        "com.Snipaste",
        "com.snipaste.Snipaste",
        "cc.ffitch.shottr",
        "pl.maketheweb.cleanshotx",
        "com.xnipapp.xnip",
        "com.pixpinapp.PixPin",
        "cn.better365.ishot",
        "com.tencent.jietu",
        "com.tencent.xinWeChat",
        "com.tencent.qq",
        "com.electron.lark",
        "com.bytedance.lark",
        "com.alibaba.DingTalkMac"
    ]

    private static let screenshotOwnerKeywords: [String] = [
        "screencaptureui", "截屏", "Screenshot", "Snipaste", "Shottr", "CleanShot",
        "Xnip", "PixPin", "iShot", "Jietu",
        "WeChat", "微信", "QQ", "Feishu", "Lark", "飞书", "DingTalk", "钉钉"
    ]

    /// Apps whose custom-drawn borderless child popovers (e.g. WeChat emoji/sticker picker)
    /// bake ~20–24pt transparent drop-shadow padding inside `kCGWindowBounds` at layer 0.
    /// Compact secondary child popovers sitting in front of a larger window of the same PID
    /// still occlude snow behind them but do not accumulate detached frost above the card.
    private static let shadowPaddedPopoverOwners: [String] = [
        "WeChat", "微信", "QQ", "Feishu", "Lark", "飞书", "DingTalk", "钉钉"
    ]

    private var windows: [SnowWindow] = []
    private var menuBars: [CGRect] = []
    private var screenOverlays: [CGRect] = []
    private var missionControlOverlays: [CGRect] = []
    private var dockFullLayers: [CGRect] = []
    private var presenting = Set<UInt32>()
    private let hasPresentingApp: Bool

    init(rows: [NSDictionary], ownPID: pid_t, menuLevel: Int, presentingPID: pid_t? = nil,
         ignoredPIDs: Set<pid_t> = [], screenshotPIDs: Set<pid_t> = [],
         dockPIDs: Set<pid_t> = [],
         dockLevel: Int = Int(CGWindowLevelForKey(.dockWindow))) {
        hasPresentingApp = presentingPID != nil
        // Pre-collect layer-0 normal window frames per PID (in front-to-back row order)
        // so we can identify shadow-padded child popovers (e.g. WeChat's 514x520 emoji picker,
        // which can actually be larger than a compact 424x505 WeChat chat window behind it!).
        var normalRowsByPID: [pid_t: [(index: Int, frame: CGRect)]] = [:]
        for (idx, row) in rows.enumerated() {
            guard let layer = row[kCGWindowLayer] as? Int, layer == 0,
                  let pid = row[kCGWindowOwnerPID] as? pid_t, pid > 0, pid != ownPID,
                  row[kCGWindowIsOnscreen] as? Bool != false,
                  let alpha = row[kCGWindowAlpha] as? Double, (0.8...1).contains(alpha),
                  let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  !frame.isInfinite, !frame.isEmpty, frame.width >= 48, frame.height >= 24 else { continue }
            normalRowsByPID[pid, default: []].append((idx, frame))
        }

        for (idx, row) in rows.enumerated() {
            let pid = row[kCGWindowOwnerPID] as? pid_t
            let alpha = row[kCGWindowAlpha] as? Double
            guard let layer = row[kCGWindowLayer] as? Int, layer >= 0,
                  pid != ownPID, row[kCGWindowIsOnscreen] as? Bool != false,
                  (alpha ?? 1) > 0, let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  !frame.isInfinite, !frame.isEmpty, frame.minX.isFinite, frame.minY.isFinite,
                  frame.maxX.isFinite, frame.maxY.isFinite else { continue }

            let owner = row[kCGWindowOwnerName] as? String
            let isDockOwner = (pid.map { dockPIDs.contains($0) } ?? false)
                || owner == "Dock" || owner == "程序坞"
            let isScreenshotOwner = (pid.map { screenshotPIDs.contains($0) } ?? false)
                || (owner.map { name in Self.screenshotOwnerKeywords.contains { name.localizedCaseInsensitiveContains($0) } } ?? false)

            // Detect Mission Control / App Exposé overlays owned by Dock without false-triggering
            // on Dock's transient window-minimize genie/scale animation proxies.
            if isDockOwner {
                if layer == 18 && frame.width >= 200 && frame.height >= 40 {
                    missionControlOverlays.append(frame)
                    continue
                }
                if layer == dockLevel {
                    dockFullLayers.append(frame)
                    continue
                }
                continue
            }

            // High-layer overlays strictly above the menu bar: fail-open by only treating known
            // screenshot/capture curtain owners as blackout shields (e.g. Snipaste / WeChat /
            // screencaptureui curtains at layer ~1000). Apps like WPS Office
            // (kCGCursorWindowLevel 2147483630), software dimmers (BetterDisplay/MonitorControl),
            // or enterprise watermarks keep transparent full-screen windows whose kCGWindowAlpha
            // is still 1.0; ignoring unknown high-layer windows prevents permanent false-positive
            // silencing. Normal layer-0 chat windows, layer-3 pinned floats, and macOS Cmd+Shift+5's
            // transparent layer-24 recording control layer stay below `> menuLevel` so normal
            // desktop captures/recordings keep snow and pet visible.
            if layer > menuLevel {
                // Only opaque / dimming curtains (alpha >= 0.35) hide snow — transparent
                // screenshot crosshairs leave normal screenshots with snow & pet intact.
                if isScreenshotOwner, (alpha ?? 1) >= 0.35,
                   frame.width >= 200, frame.height >= 120 {
                    screenOverlays.append(frame)
                }
                continue
            }

            if layer == menuLevel {
                menuBars.append(frame)
                continue
            }
            // The macOS Dock owns a full-screen transparent layer (kCGDockWindowLevel == 20)
            // whose localized owner name varies by system language (e.g. "程序坞" in Chinese).
            if layer == dockLevel { continue }
            if let pid, ignoredPIDs.contains(pid) { continue }
            switch owner {
            case "Dock", "程序坞", "Window Server", "WindowManager", "Wallpaper",
                 "SystemUIServer", "Control Center", "控制中心",
                 "Notification Center", "通知中心", "loginwindow":
                continue
            default: break
            }

            // Preserve front-to-back occlusion even for a utility pane, a fading
            // sheet or a row missing an ID. Only ordinary documents carry frost.
            let id = row[kCGWindowNumber] as? UInt32 ?? 0
            var acceptsSnow = layer == 0 && id != 0 && (pid ?? 0) > 0 &&
                (0.8...1).contains(alpha ?? 0) && frame.width >= 48 && frame.height >= 24
            if acceptsSnow, let pid,
               let owner,
               Self.shadowPaddedPopoverOwners.contains(where: { owner.localizedCaseInsensitiveContains($0) }),
               frame.width <= 580 && frame.height <= 580,
               let siblings = normalRowsByPID[pid], siblings.count >= 2 {
                // If another window of the same app sits behind this popover-sized window
                // and overlaps it substantially (>= 35% of the smaller window's area),
                // treat this front panel as a shadow-padded child popover: keep occlusion
                // without accumulating detached frost on its transparent shadow padding.
                let thisArea = frame.width * frame.height
                let overlapsParentBehind = siblings.contains { other in
                    guard other.index > idx else { return false }
                    let inter = frame.intersection(other.frame)
                    guard !inter.isNull, !inter.isEmpty else { return false }
                    let minArea = min(thisArea, other.frame.width * other.frame.height)
                    return minArea > 0 && (inter.width * inter.height) >= minArea * 0.35
                }
                if overlapsParentBehind {
                    acceptsSnow = false
                }
            }
            windows.append(SnowWindow(id: id, frame: frame, canAccumulate: acceptsSnow))
            if acceptsSnow, pid == presentingPID { presenting.insert(id) }
        }
    }

    static func foreground(_ windows: [SnowWindow], on screen: CGRect) -> SnowWindow? {
        windows.first {
            guard $0.canAccumulate else { return false }
            let overlap = $0.frame.intersection(screen)
            return overlap.width * overlap.height >= screen.width * screen.height * 0.1
        }
    }

    func snapshot(for screen: CGRect, safeTop: CGFloat, previous: [SnowWindow] = [],
                  allScreens: [CGRect] = [], spaceTransition: Bool = false) -> WindowSnapshot {
        let screensToCheck = allScreens.isEmpty ? [screen] : allScreens
        // 0. Mission Control / App Exposé active -> smoothly hide snow & pet across displays.
        if hasMissionControl(onAnyOf: screensToCheck) {
            return WindowSnapshot(windows: [], fullscreen: true, spaceTransition: true)
        }
        // 1. Direct full-screen curtain/blackout overlay on THIS display -> hide immediately.
        if hasFullScreenOverlay(onAnyOf: [screen]) {
            return WindowSnapshot(windows: [], fullscreen: true, spaceTransition: spaceTransition)
        }
        // Clipping the window here would invent a ledge at a display seam.
        let visible = windows.filter { $0.frame.intersects(screen) }
        // 2. Companion display blanked out (no visible app windows) while another display
        //    is running a fullscreen app or a full-screen screenshot curtain -> hide immediately.
        if !visible.contains(where: \.canAccumulate),
           (hasPresentingApp || hasFullScreenOverlay(onAnyOf: screensToCheck)) {
            return WindowSnapshot(windows: [], fullscreen: true, spaceTransition: spaceTransition)
        }
        let front = Self.foreground(visible, on: screen)
        let fullscreen = front.map {
            coversScreen($0, screen, safeTop, holding: previous.contains($0))
        } ?? false
        return WindowSnapshot(windows: visible, fullscreen: fullscreen, spaceTransition: spaceTransition)
    }

    private func hasMissionControl(onAnyOf screens: [CGRect]) -> Bool {
        // Mission Control's layer-18 Spaces strip / Exposé dim backdrop spans the full display width (>= 85%).
        // Requiring wide span prevents transient window-minimize proxies from hiding snow.
        if !missionControlOverlays.isEmpty {
            for overlay in missionControlOverlays {
                for target in screens {
                    let overlap = overlay.intersection(target)
                    guard !overlap.isNull, !overlap.isEmpty else { continue }
                    if overlap.width >= target.width * 0.85 {
                        return true
                    }
                }
            }
        }
        for target in screens {
            var fullCount = 0
            for dock in dockFullLayers {
                let overlap = dock.intersection(target)
                guard !overlap.isNull, !overlap.isEmpty else { continue }
                if overlap.width >= target.width * 0.85 && overlap.height >= target.height * 0.85 {
                    fullCount += 1
                    if fullCount >= 2 { return true }
                }
            }
        }
        return false
    }

    private func hasFullScreenOverlay(onAnyOf screens: [CGRect]) -> Bool {
        for overlay in screenOverlays {
            for target in screens {
                let overlap = overlay.intersection(target)
                guard !overlap.isNull, !overlap.isEmpty else { continue }
                if overlap.width >= target.width * 0.85 && overlap.height >= target.height * 0.85 {
                    return true
                }
            }
        }
        return false
    }

    private func coversScreen(_ window: SnowWindow, _ screen: CGRect, _ safeTop: CGFloat,
                              holding: Bool) -> Bool {
        let tolerance: CGFloat = 2
        let frame = window.frame
        guard abs(frame.minX - screen.minX) <= tolerance,
              abs(frame.maxX - screen.maxX) <= tolerance,
              abs(frame.maxY - screen.maxY) <= tolerance else { return false }
        let inset = frame.minY - screen.minY
        if abs(inset) <= tolerance { return true }
        guard safeTop > 0, abs(inset - safeTop) <= tolerance else { return false }
        // Hovering over a notched display can reveal the menu bar without
        // leaving full screen. Hold only the same window at the same bounds.
        if holding || presenting.contains(window.id) { return true }
        return !menuBars.contains {
            abs($0.minY - screen.minY) <= tolerance && $0.intersection(screen).width >= screen.width * 0.9
        }
    }
}

@MainActor
struct LiveWindowProvider: WindowProvider {
    private enum PIDClass: UInt8 { case normal, ignored, screenshot, dock }
    private static var pidCache: [pid_t: PIDClass] = [:]

    private let metadata: WindowMetadata?
    private let layouts: [DisplayLayout]
    private let previous: [SnowWindow]
    private let spaceTransition: Bool

    init(displays: [SnowDisplay], spaceTransition: Bool = false) {
        self.spaceTransition = spaceTransition
        layouts = displays.map { $0.snow.layout }
        previous = displays.compactMap { $0.snow.fullscreenWindow }
        let presenter = NSApp.currentSystemPresentationOptions.contains(.fullScreen)
            ? NSWorkspace.shared.frontmostApplication?.processIdentifier : nil
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [NSDictionary]
        var ignoredPIDs = Set<pid_t>()
        var screenshotPIDs = Set<pid_t>()
        var dockPIDs = Set<pid_t>()
        if let list = rows {
            if Self.pidCache.count > 256 { Self.pidCache.removeAll(keepingCapacity: true) }
            var seen = Set<pid_t>()
            for row in list {
                guard let pid = row[kCGWindowOwnerPID] as? pid_t, pid > 0,
                      seen.insert(pid).inserted else { continue }
                let classification: PIDClass
                if let cached = Self.pidCache[pid] {
                    classification = cached
                } else {
                    let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
                    if bundleID == "com.apple.dock" {
                        classification = .dock
                    } else if let bundleID, WindowMetadata.ignoredBundleIDs.contains(bundleID) {
                        classification = .ignored
                    } else if let bundleID, WindowMetadata.screenshotBundleIDs.contains(bundleID) {
                        classification = .screenshot
                    } else {
                        classification = .normal
                    }
                    Self.pidCache[pid] = classification
                }
                switch classification {
                case .dock:
                    dockPIDs.insert(pid)
                    ignoredPIDs.insert(pid)
                case .ignored: ignoredPIDs.insert(pid)
                case .screenshot: screenshotPIDs.insert(pid)
                case .normal: break
                }
            }
        }
        metadata = rows.map {
            WindowMetadata(rows: $0, ownPID: ProcessInfo.processInfo.processIdentifier,
                           menuLevel: NSWindow.Level.mainMenu.rawValue, presentingPID: presenter,
                           ignoredPIDs: ignoredPIDs, screenshotPIDs: screenshotPIDs,
                           dockPIDs: dockPIDs)
        }
    }

    func snapshot(for screen: CGRect) -> WindowSnapshot {
        let safeTop = layouts.first { $0.screen == screen }?.safeTop ?? 0
        let allScreens = layouts.map(\.screen)
        // A failed sample should never put snow over an unknown presentation.
        return metadata?.snapshot(for: screen, safeTop: safeTop, previous: previous,
                                  allScreens: allScreens, spaceTransition: spaceTransition)
            ?? WindowSnapshot(windows: [], fullscreen: true, spaceTransition: spaceTransition)
    }
}
