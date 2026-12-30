import AppKit
import SnowPet

@main
@MainActor
final class QuietSnowApp: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = QuietSnowApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private var menu: SnowMenu?
    private var activity = DesktopActivity()
    private var snowPaused = false
    private var displays: [SnowDisplay] = []
    private var petDisplay: PetDisplay?
    private var primaryTop: CGFloat = 0
    private var timer: Timer?
    private var clock = FrameClock()
    private var spaceTransitionUntil: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        SingleInstanceGuard.terminateOtherInstances()
        menu = SnowMenu(
            pauseChanged: { [weak self] paused in
                // Pause stops new snowfall while keeping accumulated window/floor snow & pet visible!
                self?.snowPaused = paused
                self?.refresh(force: true)
            },
            petChanged: { [weak self] in
                self?.syncPetDisplay()
            },
            clearSnowRequested: { [weak self] in
                self?.petDisplay?.triggerClear()
            },
            returnHomeRequested: { [weak self] in
                self?.petDisplay?.returnHome()
            }
        )
        let center = NSWorkspace.shared.notificationCenter
        for name in DesktopActivity.notifications {
            center.addObserver(self, selector: #selector(workspaceChanged), name: name, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        for name in DesktopActivity.distributedNotifications {
            distributed.addObserver(self, selector: #selector(workspaceChanged), name: name, object: nil)
        }
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        activity.setLowPower(lowPower)
        menu?.setLowPower(lowPower)
        NotificationCenter.default.addObserver(
            self, selector: #selector(powerStateChanged),
            name: .NSProcessInfoPowerStateDidChange, object: nil
        )
        reconcile()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        reconcile()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self, name: .NSProcessInfoPowerStateDidChange, object: nil)
        stop()
    }

    @objc nonisolated private func powerStateChanged(_ notification: Notification) {
        let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        Task { @MainActor [weak self] in
            self?.applyLowPowerState(enabled)
        }
    }

    private func applyLowPowerState(_ enabled: Bool) {
        activity.setLowPower(enabled)
        menu?.setLowPower(enabled)
        reconcile()
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        let now = ProcessInfo.processInfo.systemUptime
        if notification.name == NSWorkspace.activeSpaceDidChangeNotification {
            spaceTransitionUntil = now + 0.85
            clock.triggerBurst(at: now, duration: 0.55)
            refresh(force: true)
            return
        }
        if notification.name == NSWorkspace.didActivateApplicationNotification ||
            notification.name == NSWorkspace.didHideApplicationNotification ||
            notification.name == NSWorkspace.didUnhideApplicationNotification {
            clock.triggerBurst(at: now, duration: 0.60)
            refresh(force: true)
            return
        }
        activity.receive(notification.name)
        reconcile()
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        clock = FrameClock()
        for display in displays { display.close() }
        displays.removeAll()
        petDisplay?.close()
        petDisplay = nil
    }

    private func syncPetDisplay() {
        guard let menu, let primaryDisplay = displays.first, let pack = menu.selectedPack else {
            petDisplay?.close()
            petDisplay = nil
            return
        }
        if let petDisplay {
            petDisplay.updateLayout(primaryDisplay.snow.layout)
            petDisplay.setPack(pack)
        } else {
            let callbacks = PetDisplay.Callbacks(
                isSnowPaused: { [weak self] in self?.menu?.paused ?? false },
                allPacks: { [weak self] in
                    self?.menu?.reloadPacks()
                    return self?.menu?.packs ?? []
                },
                selectedPackID: { [weak self] in self?.menu?.selectedPackID ?? "" },
                onToggleSnow: { [weak self] in self?.menu?.togglePauseProgrammatically() },
                onSelectPet: { [weak self] id in self?.menu?.selectPack(id: id) }
            )
            petDisplay = PetDisplay(layout: primaryDisplay.snow.layout, pack: pack, callbacks: callbacks)
        }
    }

    private func reconcile() {
        guard menu != nil, activity.running else { return stop() }
        let screens = NSScreen.screens
        guard let primary = screens.first else { return stop() }
        primaryTop = primary.frame.maxY
        let layouts = DisplayLayout.independent(screens.map {
            DisplayLayout(frame: $0.frame, visibleFrame: $0.visibleFrame,
                          safeTop: $0.safeAreaInsets.top, primaryTop: primaryTop)
        })
        guard !layouts.isEmpty else { return stop() }
        var old = displays
        displays = layouts.map { layout in
            if let index = old.firstIndex(where: { $0.snow.layout == layout }) {
                return old.remove(at: index)
            }
            return SnowDisplay(layout: layout)
        }
        for display in old { display.close() }
        syncPetDisplay()
        refresh(force: true)
    }

    private func schedule(interval: TimeInterval) {
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let next = Timer(timeInterval: interval, target: self, selector: #selector(tick),
                         userInfo: nil, repeats: true)
        next.tolerance = interval * 0.08
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    @objc private func tick() {
        refresh(force: false)
    }

    private func refresh(force: Bool) {
        autoreleasepool {
            guard let menu, activity.running, !displays.isEmpty else { return }
            let idle = displays.allSatisfy { $0.snow.asleep }
            // Only check pointer drag state (to sample moved windows promptly during drag), never brush snow!
            let dragging = !force && !idle && (NSEvent.pressedMouseButtons & 1 != 0)
            let dragPoint = dragging ? DisplayLayout.cursor(NSEvent.mouseLocation, primaryTop: primaryTop) : nil
            let now = ProcessInfo.processInfo.systemUptime
            let tick = clock.tick(at: now, drag: dragPoint, force: force || idle)
            if tick.sample {
                let isSpaceTransition = now <= spaceTransitionUntil
                let provider = LiveWindowProvider(displays: displays, spaceTransition: isSpaceTransition)
                for display in displays {
                    if display.snow.sample(provider) { clock.windowsMoved() }
                }
            }
            for display in displays {
                display.draw(dt: tick.dt, cursor: nil, density: menu.density,
                             opacity: menu.opacity, snowing: !snowPaused)
            }
            if let primary = displays.first {
                petDisplay?.step(
                    dt: tick.dt,
                    visibility: primary.snow.visibility,
                    enabled: menu.petEnabled
                ) { localX, radius, direction in
                    primary.sweepFloor(localX: localX, radius: radius, direction: direction)
                }
            }
            let interval = displays.reduce(FrameClock.hiddenInterval) { min($0, $1.snow.interval) }
            schedule(interval: interval)
        }
    }
}

/// System sleep, display sleep, screen saver, lock screen and an inactive session
/// can overlap. Each matching wake clears only its own reason to stop polling.
struct DesktopActivity {
    static let screenSaverDidStart = Notification.Name("com.apple.screensaver.didstart")
    static let screenSaverDidStop = Notification.Name("com.apple.screensaver.didstop")
    static let screenIsLocked = Notification.Name("com.apple.screenIsLocked")
    static let screenIsUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    static let notifications: [Notification.Name] = [
        NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
        NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
        NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
        NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification
    ]

    static let distributedNotifications: [Notification.Name] = [
        screenSaverDidStart, screenSaverDidStop,
        screenIsLocked, screenIsUnlocked
    ]

    var paused = false
    private var sleeping = false
    private var dark = false
    private var inactive = false
    private var screenSaver = false
    private var locked = false
    private var lowPower = false
    var isLowPower: Bool { lowPower }
    var running: Bool { !paused && !sleeping && !dark && !inactive && !screenSaver && !locked && !lowPower }

    mutating func setLowPower(_ enabled: Bool) {
        lowPower = enabled
    }

    mutating func receive(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: dark = true
        case NSWorkspace.screensDidWakeNotification: dark = false
        case NSWorkspace.sessionDidResignActiveNotification: inactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
        case Self.screenSaverDidStart: screenSaver = true
        case Self.screenSaverDidStop: screenSaver = false
        case Self.screenIsLocked: locked = true
        case Self.screenIsUnlocked:
            locked = false
            screenSaver = false
        default: break
        }
    }
}

enum SingleInstanceGuard {
    /// Gracefully terminates any previously running QuietSnow instance with the same bundle ID
    /// so launching a newly installed copy never leaves duplicate menu bar icons or overlays.
    static func terminateOtherInstances(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        currentPID: pid_t = ProcessInfo.processInfo.processIdentifier
    ) {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        let targetPIDs = Set(otherProcessIDs(
            runningPIDs: candidates.map(\.processIdentifier),
            currentPID: currentPID
        ))
        let others = candidates.filter { targetPIDs.contains($0.processIdentifier) && !$0.isTerminated }
        guard !others.isEmpty else { return }
        for other in others {
            _ = other.terminate()
        }
        let deadline = Date().addingTimeInterval(0.35)
        while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
            Thread.sleep(forTimeInterval: 0.02)
        }
    }

    static func otherProcessIDs(runningPIDs: [pid_t], currentPID: pid_t) -> [pid_t] {
        runningPIDs.filter { $0 > 0 && $0 != currentPID }
    }
}
