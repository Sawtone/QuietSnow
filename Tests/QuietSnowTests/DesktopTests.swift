import AppKit
import Metal
import SnowCore
import SnowRender
import SwiftUI
import XCTest
@testable import QuietSnow

private let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let secondary = CGRect(x: -1280, y: -100, width: 1280, height: 800)

private func row(_ id: UInt32, _ frame: CGRect, owner: String = "Editor", pid: Int = 10,
                 layer: Int = 0, alpha: Double = 1, onscreen: Bool = true) -> NSDictionary {
    [
        kCGWindowNumber as String: id,
        kCGWindowOwnerPID as String: pid,
        kCGWindowOwnerName as String: owner,
        kCGWindowLayer as String: layer,
        kCGWindowAlpha as String: alpha,
        kCGWindowBounds as String: frame.dictionaryRepresentation,
        kCGWindowIsOnscreen as String: onscreen
    ]
}

private func metadata(_ rows: [NSDictionary]) -> WindowMetadata {
    WindowMetadata(rows: rows, ownPID: 99, menuLevel: 24)
}

private struct MockWindowProvider: WindowProvider {
    var fullscreen: CGRect?
    var windows: [SnowWindow] = []

    func snapshot(for screen: CGRect) -> WindowSnapshot {
        WindowSnapshot(windows: windows, fullscreen: screen == fullscreen)
    }
}

final class DesktopTests: XCTestCase {
    func testCoordinatesAboveLeftAndBelowPrimary() {
        let frame = CGRect(x: -1280, y: 200, width: 1280, height: 800)
        let visible = CGRect(x: -1200, y: 200, width: 1200, height: 776)
        let layout = DisplayLayout(frame: frame, visibleFrame: visible, safeTop: 0, primaryTop: 900)
        XCTAssertEqual(layout.screen, secondary)
        XCTAssertEqual(layout.panel, CGRect(x: -1280, y: 200, width: 1280, height: 776))
        XCTAssertEqual(layout.canvas, CGRect(x: -1280, y: -76, width: 1280, height: 776))
        XCTAssertEqual(DisplayLayout.cursor(CGPoint(x: -721, y: 941), primaryTop: 900),
                       CGPoint(x: -721, y: -41))
        let lower = CGRect(x: 160, y: -720, width: 1200, height: 720)
        let below = DisplayLayout(frame: lower, visibleFrame: lower, safeTop: 32, primaryTop: 900)
        XCTAssertEqual(below.screen.minY, 900)
        XCTAssertEqual(below.canvas.minY, 932)
        XCTAssertEqual(below.canvas.maxY, 1620)
    }

    func testMirrorsReuseOneLayoutAndInvalidScreensDoNotDraw() {
        let first = DisplayLayout(frame: primary, visibleFrame: primary, safeTop: 32, primaryTop: 900)
        let mirror = DisplayLayout(frame: primary, visibleFrame: primary, safeTop: 0, primaryTop: 900)
        let empty = DisplayLayout(frame: .zero, visibleFrame: .zero, safeTop: 0, primaryTop: 900)
        XCTAssertEqual(DisplayLayout.independent([first, mirror, empty]), [first])
    }

    func testRejectsOwnPanelsDesktopAndInvisibleRowsButKeepsFinderAndOrder() {
        let back = CGRect(x: 200, y: 80, width: 580, height: 410)
        let front = CGRect(x: 320, y: 40, width: 200, height: 200)
        let sample = metadata([
            row(1, primary, pid: 99), row(2, primary, layer: 3), row(3, primary, layer: -1),
            row(4, primary, owner: "Dock"), row(5, primary, owner: "Window Server"),
            row(6, primary, alpha: 0), row(7, primary, onscreen: false), row(8, primary, layer: 24),
            row(9, secondary), row(10, front, owner: "Finder"), row(11, back),
            row(12, CGRect(x: 0, y: 5, width: 22, height: 22)), row(13, primary, alpha: 0.3),
            row(14, .infinite), [:]
        ]).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(sample.fullscreen)
        XCTAssertEqual(sample.windows.map(\.id), [2, 10, 11, 12, 13])
        XCTAssertEqual(sample.windows.filter(\.canAccumulate),
                       [SnowWindow(id: 10, frame: front), SnowWindow(id: 11, frame: back)])
    }

    func testIgnoresLocalizedDockLayerAndSystemBundlePIDs() {
        let appWindow = CGRect(x: 200, y: 150, width: 640, height: 420)
        let localizedDock = row(15, primary, owner: "程序坞", pid: 508, layer: 20)
        let foreignDock = row(16, primary, owner: "Dock-Localized", pid: 509, layer: 0)
        let controlCenter = row(17, CGRect(x: 900, y: 0, width: 80, height: 33),
                                owner: "控制中心", pid: 510, layer: 25)
        let sample = WindowMetadata(
            rows: [controlCenter, localizedDock, foreignDock, row(20, appWindow, owner: "微信", pid: 470)],
            ownPID: 99, menuLevel: 24, ignoredPIDs: [509]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(sample.fullscreen)
        XCTAssertEqual(sample.windows, [SnowWindow(id: 20, frame: appWindow)])

        // Verify snow actually accumulates on the app window without occlusion.
        let engine = SnowEngine(screen: primary, seed: 7, enableFloor: false)
        var frame = SnowFrame(particles: [], frost: [])
        for _ in 0..<240 { frame = engine.step(dt: 1.0 / 24, snapshot: sample, cursor: nil) }
        XCTAssertEqual(frame.frost.count, 1)
        XCTAssertEqual(frame.frost[0].baseY, 150)
    }

    func testScreenshotHighLayerOverlayHidesAllDisplaysAndIgnoresSmallPopups() {
        let appWindow = CGRect(x: 200, y: 150, width: 640, height: 420)
        // Snipaste opaque full-screen capture curtain on secondary display at layer 1000
        let snipasteOverlay = row(30, secondary, owner: "Snipaste", pid: 700, layer: 1000, alpha: 1)
        // 1. Secondary with curtain hides; blacked-out primary (no visible windows) also hides!
        let blackoutMeta = WindowMetadata(
            rows: [snipasteOverlay],
            ownPID: 99, menuLevel: 24
        )
        XCTAssertTrue(blackoutMeta.snapshot(for: secondary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)
        XCTAssertTrue(blackoutMeta.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)

        // 2. Normal screenshot crosshair (transparent alpha < 0.35) keeps snow & pet visible for normal captures
        let crosshair = row(31, primary, owner: "screencaptureui", pid: 702, layer: 1000, alpha: 0.1)
        let normalCaptureMeta = WindowMetadata(
            rows: [crosshair, row(32, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24
        )
        XCTAssertFalse(normalCaptureMeta.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)

        // 3. Small high-layer launcher (e.g. Raycast 750x480 at layer 25) must NOT hide snow
        let raycast = row(33, CGRect(x: 345, y: 200, width: 750, height: 480),
                          owner: "Raycast", pid: 701, layer: 25, alpha: 1)
        let normalMeta = WindowMetadata(
            rows: [raycast, row(32, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24
        )
        XCTAssertFalse(normalMeta.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)

        // 4. Companion screen with no windows while another display presents fullscreen also hides
        let blankCompanion = WindowMetadata(
            rows: [row(34, secondary, owner: "Keynote", pid: 800, layer: 0, alpha: 1)],
            ownPID: 99, menuLevel: 24, presentingPID: 800
        )
        XCTAssertTrue(blankCompanion.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)
    }

    func testUnknownHighLayerFullScreenOverlaysDoNotHideSnow() {
        let appWindow = CGRect(x: 200, y: 150, width: 640, height: 420)
        // Exact real-world WPS Office for Mac background cursor-layer transparent window
        let wpsScreen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let wpsCursorOverlay = row(40, wpsScreen, owner: "WPS Office", pid: 610,
                                   layer: 2_147_483_630, alpha: 1)
        let wpsMeta = WindowMetadata(
            rows: [wpsCursorOverlay, row(41, appWindow, owner: "Finder", pid: 10)],
            ownPID: 99, menuLevel: 24
        )
        let wpsSnapshot = wpsMeta.snapshot(for: wpsScreen, safeTop: 0)
        XCTAssertFalse(wpsSnapshot.fullscreen)
        XCTAssertEqual(wpsSnapshot.windows, [SnowWindow(id: 41, frame: appWindow)])

        // Software dimming (BetterDisplay) and corporate watermark full-screen high-layer overlays
        let dimmer = row(42, primary, owner: "BetterDisplay", pid: 611, layer: 1000, alpha: 1)
        let watermark = row(43, primary, owner: "FeilianWatermark", pid: 612, layer: 1500, alpha: 1)
        let overlayMeta = WindowMetadata(
            rows: [dimmer, watermark, row(41, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24
        )
        let overlaySnapshot = overlayMeta.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary])
        XCTAssertFalse(overlaySnapshot.fullscreen)
        XCTAssertEqual(overlaySnapshot.windows, [SnowWindow(id: 41, frame: appWindow)])
    }

    func testWeChatAndIMScreenshotCurtainsHideSnowWhileNormalChatWindowsAccumulate() {
        let chatFrame = CGRect(x: 120, y: 140, width: 680, height: 500)
        // 1. Normal WeChat layer-0 chat window (even when its PID is classified as screenshot-capable)
        //    must accumulate snow and never trigger overlay hiding.
        let normalChat = WindowMetadata(
            rows: [row(50, chatFrame, owner: "微信", pid: 470, layer: 0, alpha: 1)],
            ownPID: 99, menuLevel: 24, screenshotPIDs: [470]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(normalChat.fullscreen)
        XCTAssertEqual(normalChat.windows, [SnowWindow(id: 50, frame: chatFrame, canAccumulate: true)])

        // 2. Active WeChat full-screen screenshot curtain above menuLevel hides active & blanked displays.
        let wechatCurtain = row(51, secondary, owner: "微信", pid: 470, layer: 1000, alpha: 1)
        let captureMeta = WindowMetadata(
            rows: [wechatCurtain],
            ownPID: 99, menuLevel: 24, screenshotPIDs: [470]
        )
        XCTAssertTrue(captureMeta.snapshot(for: secondary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)
        XCTAssertTrue(captureMeta.snapshot(for: primary, safeTop: 0, allScreens: [primary, secondary]).fullscreen)

        // 3. QQ / Feishu / DingTalk high-layer full-screen screenshot curtains also hide snow.
        for owner in ["QQ", "飞书", "钉钉"] {
            let curtain = row(52, primary, owner: owner, pid: 475, layer: 1000, alpha: 1)
            let snap = WindowMetadata(rows: [curtain], ownPID: 99, menuLevel: 24)
                .snapshot(for: primary, safeTop: 0)
            XCTAssertTrue(snap.fullscreen, "Expected \(owner) screenshot curtain to hide snow")
        }

        // 4. macOS Cmd+Shift+5 (`截屏` / com.apple.screencaptureui) keeps a transparent
        //    control layer right at `layer == menuLevel` (24) for normal screen recording/capture;
        //    it must NOT hide desktop snow so normal captures & recordings keep snow visible.
        let macRecordingControl = row(24803, primary, owner: "截屏", pid: 6802, layer: 24, alpha: 1)
        let menuBar = row(302, CGRect(x: 0, y: 0, width: 1440, height: 33),
                          owner: "Window Server", pid: 168, layer: 24, alpha: 1)
        let recordingSnap = WindowMetadata(
            rows: [macRecordingControl, menuBar, row(53, chatFrame, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24
        ).snapshot(for: primary, safeTop: 33)
        XCTAssertFalse(recordingSnap.fullscreen)

        // 5. Large layer-3 pinned floating window of an IM app must NOT trigger blackout hiding.
        let pinnedFloat = row(54, primary, owner: "微信", pid: 470, layer: 3, alpha: 1)
        let pinnedSnap = WindowMetadata(
            rows: [pinnedFloat, row(53, chatFrame, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24, screenshotPIDs: [470]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(pinnedSnap.fullscreen)
    }

    func testFastDoubleClickRequiredForClearSlowClicksStaySinglePats() {
        var classifier = PetClickClassifier()
        let pt = CGPoint(x: 100, y: 40)
        // First click -> single
        XCTAssertFalse(classifier.registerClick(at: 10.00, location: pt))
        // Slow second click (0.32s later) -> still single pat, NOT double-click clear!
        XCTAssertFalse(classifier.registerClick(at: 10.32, location: pt))
        // Slow third click (0.35s later) -> still single pat!
        XCTAssertFalse(classifier.registerClick(at: 10.67, location: pt))
        // Crisp fast double-click (0.16s later, same spot) -> triggers double-click clear!
        XCTAssertTrue(classifier.registerClick(at: 10.83, location: CGPoint(x: 102, y: 41)))
        // Immediate 3rd quick click after a double-click starts fresh as single
        XCTAssertFalse(classifier.registerClick(at: 10.95, location: pt))
        // Fast click with large pointer drift (> 6pt) does not count as double-click
        XCTAssertFalse(classifier.registerClick(at: 11.08, location: CGPoint(x: 120, y: 40)))
    }

    @MainActor
    func testSnowMenuViewModelSizingIsDeterministic() async {
        let vm = SnowMenuViewModel()
        vm.petEnabled = true
        let withPets = vm.preferredCardSize
        XCTAssertGreaterThan(withPets.width, 256)
        XCTAssertGreaterThan(withPets.height, 260)

        // Ensure hosting SnowMenuCardView inside FloatingGlassPanel completes cleanly without hanging
        let panel = FloatingGlassPanel(contentRect: NSRect(origin: .zero, size: withPets))
        let hosting = NSHostingView(rootView: SnowMenuCardView(model: vm))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: withPets)
        panel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        panel.contentView = nil
        panel.close()

        vm.petEnabled = false
        let withoutPets = vm.preferredCardSize
        XCTAssertLessThan(withoutPets.height, withPets.height)

        // Update badge lives inside the existing brand header without increasing card height
        vm.updateState = .available(UpdateRelease(
            version: SemanticVersion(1, 0, 2),
            tagName: "v1.0.2",
            pageURL: URL(string: "https://github.com/Sawtone/QuietSnow/releases/tag/v1.0.2")!
        ))
        XCTAssertEqual(vm.preferredCardSize, withoutPets)
    }

    func testSemanticVersionParsingComparisonAndReleaseUpdateDetection() throws {
        let v10 = try XCTUnwrap(SemanticVersion(parsing: "1.0"))
        let v100 = try XCTUnwrap(SemanticVersion(parsing: "v1.0.0"))
        let v101 = try XCTUnwrap(SemanticVersion(parsing: "v1.0.1"))
        let v102 = try XCTUnwrap(SemanticVersion(parsing: "1.0.2"))
        let v110 = try XCTUnwrap(SemanticVersion(parsing: "V1.1.0-rc.1"))
        XCTAssertEqual(v10, v100)
        XCTAssertLessThan(v100, v101)
        XCTAssertLessThan(v101, v102)
        XCTAssertLessThan(v102, v110)
        XCTAssertEqual(v101.displayString, "v1.0.1")
        XCTAssertNil(SemanticVersion(parsing: "invalid"))
        XCTAssertNil(SemanticVersion(parsing: "1"))

        // Newer stable release returns UpdateRelease pointing to its HTTPS GitHub Release page
        let newerJSON = Data("""
        {
          "tag_name": "v1.0.2",
          "html_url": "https://github.com/Sawtone/QuietSnow/releases/tag/v1.0.2",
          "draft": false,
          "prerelease": false
        }
        """.utf8)
        let parsed = try XCTUnwrap(UpdateRelease.parse(jsonData: newerJSON, currentVersion: v101))
        XCTAssertEqual(parsed.version, v102)
        XCTAssertEqual(parsed.pageURL.absoluteString, "https://github.com/Sawtone/QuietSnow/releases/tag/v1.0.2")

        // Same version, older version, draft, prerelease, or non-HTTPS URL are all ignored
        XCTAssertNil(UpdateRelease.parse(jsonData: newerJSON, currentVersion: v102))
        let prereleaseJSON = Data("""
        {
          "tag_name": "v1.1.0",
          "html_url": "https://github.com/Sawtone/QuietSnow/releases/tag/v1.1.0",
          "draft": false,
          "prerelease": true
        }
        """.utf8)
        XCTAssertNil(UpdateRelease.parse(jsonData: prereleaseJSON, currentVersion: v101))

        let insecureJSON = Data("""
        {
          "tag_name": "v1.0.9",
          "html_url": "http://example.com/release",
          "draft": false,
          "prerelease": false
        }
        """.utf8)
        XCTAssertNil(UpdateRelease.parse(jsonData: insecureJSON, currentVersion: v101))

        // 24-hour auto-check throttling
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(UpdateChecker.shouldAutoCheck(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateChecker.shouldAutoCheck(lastCheck: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(UpdateChecker.shouldAutoCheck(lastCheck: now.addingTimeInterval(-86_400), now: now))
    }

    func testSmallFadingAndUnidentifiedPanesOnlyOcclude() {
        let back = CGRect(x: 200, y: 150, width: 580, height: 410)
        let pane = CGRect(x: 321, y: 140, width: 21, height: 15)
        let unknown = NSMutableDictionary(dictionary: row(5, pane.offsetBy(dx: 150, dy: 0)))
        unknown.removeObject(forKey: kCGWindowNumber)
        unknown.removeObject(forKey: kCGWindowAlpha)
        let snapshot = metadata([
            row(1, pane), row(2, pane.offsetBy(dx: 60, dy: 0), alpha: 0.15),
            unknown, row(3, back, owner: "Finder")
        ]).snapshot(for: primary, safeTop: 0)
        let engine = SnowEngine(screen: primary, seed: 22, enableFloor: false)
        var frame = SnowFrame(particles: [], frost: [])
        for _ in 0..<240 { frame = engine.step(dt: 1.0 / 24, snapshot: snapshot, cursor: nil) }
        XCTAssertEqual(frame.frost.map(\.baseY), [150, 150, 150, 150])
        XCTAssertEqual(frame.frost.compactMap { $0.points.last?.x }, [321, 381, 471, 766])
        XCTAssertEqual(frame.frost.compactMap { $0.points.first?.x }, [214, 342, 402, 492])
    }

    @MainActor
    func testPanelDoesNotOptIntoOtherAppsFullscreenSpaces() async {
        let behavior = SnowDisplay.behavior
        XCTAssertTrue(behavior.isSuperset(of: [.fullScreenNone, .fullScreenDisallowsTiling, .canJoinAllSpaces, .stationary]))
        XCTAssertTrue(behavior.intersection([.fullScreenAuxiliary, .canJoinAllApplications, .transient]).isEmpty)
    }

    func testMissionControlDockOverlaysHideSnowWithoutFalsePositives() {
        let appWindow = CGRect(x: 200, y: 150, width: 640, height: 420)
        let normalDock = row(15, primary, owner: "程序坞", pid: 508, layer: 20)

        // 1. Normal single layer-20 Dock canvas must NOT trigger Mission Control hiding
        let normal = WindowMetadata(
            rows: [normalDock, row(20, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24, dockPIDs: [508]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(normal.fullscreen)

        // 2. Mission Control layer-18 Spaces/Exposé strip owned by Dock hides snow immediately
        let mcStrip = row(16, CGRect(x: 0, y: 0, width: 1440, height: 140),
                          owner: "程序坞", pid: 508, layer: 18)
        let missionControl = WindowMetadata(
            rows: [mcStrip, normalDock, row(20, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24, dockPIDs: [508]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertTrue(missionControl.fullscreen)
        XCTAssertTrue(missionControl.spaceTransition)

        // 3. Extra full-screen layer-20 Dock overlay during Exposé also hides snow
        let extraDock = row(17, primary, owner: "Dock", pid: 508, layer: 20)
        let expose = WindowMetadata(
            rows: [extraDock, normalDock, row(20, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24, dockPIDs: [508]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertTrue(expose.fullscreen)

        // 4. Dock's transient window-minimize genie/scale proxy (non-full-width) must NOT trigger Mission Control
        let minimizeProxy = row(18, CGRect(x: 200, y: 150, width: 640, height: 420),
                                owner: "Dock", pid: 508, layer: 21)
        let minimizing = WindowMetadata(
            rows: [minimizeProxy, normalDock, row(20, appWindow, owner: "Editor", pid: 10)],
            ownPID: 99, menuLevel: 24, dockPIDs: [508]
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertFalse(minimizing.fullscreen)
    }

    func testShadowPaddedChildPopoverOccludesWithoutAccumulatingDetachedFrost() {
        // Real sampled WeChat macOS geometry: emoji popover (514x520 with 25pt shadow padding)
        // is actually larger than a compact WeChat chat window (424x505) sitting behind it!
        let emojiPopover = CGRect(x: -24, y: 308, width: 514, height: 520)
        let wechatMain = CGRect(x: 2, y: 361, width: 424, height: 505)
        let sample = WindowMetadata(
            rows: [
                row(2335, emojiPopover, owner: "微信", pid: 470, layer: 0, alpha: 1),
                row(1915, wechatMain, owner: "微信", pid: 470, layer: 0, alpha: 1)
            ],
            ownPID: 99, menuLevel: 24
        ).snapshot(for: primary, safeTop: 0)

        XCTAssertFalse(sample.fullscreen)
        XCTAssertEqual(sample.windows.count, 2)
        // Front child popover occludes behind windows but does NOT grow detached top frost
        XCTAssertEqual(sample.windows[0].id, 2335)
        XCTAssertFalse(sample.windows[0].canAccumulate)
        // Main WeChat window still accumulates snow normally
        XCTAssertEqual(sample.windows[1].id, 1915)
        XCTAssertTrue(sample.windows[1].canAccumulate)

        // Side-by-side non-overlapping WeChat windows BOTH accumulate snow normally
        let sideBySide = WindowMetadata(
            rows: [
                row(103, CGRect(x: 500, y: 200, width: 460, height: 500), owner: "微信", pid: 470),
                row(104, CGRect(x: 20, y: 200, width: 440, height: 500), owner: "微信", pid: 470)
            ],
            ownPID: 99, menuLevel: 24
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertTrue(sideBySide.windows.allSatisfy(\.canAccumulate))

        // Single standalone WeChat window still accumulates snow normally
        let solo = WindowMetadata(
            rows: [row(1915, wechatMain, owner: "微信", pid: 470)],
            ownPID: 99, menuLevel: 24
        ).snapshot(for: primary, safeTop: 0)
        XCTAssertEqual(solo.windows.count, 1)
        XCTAssertTrue(solo.windows[0].canAccumulate)
    }

    func testCrossingWindowDoesNotAcquireFakeEdgesOrTriggerFullScreen() {
        let spanning = primary.union(secondary)
        let sample = metadata([row(31, spanning)])
        for screen in [primary, secondary] {
            let snapshot = sample.snapshot(for: screen, safeTop: 0)
            XCTAssertFalse(snapshot.fullscreen)
            XCTAssertEqual(snapshot.windows.first?.frame, spanning)
        }
    }

    func testFullscreenIsPerDisplayAndFollowsForeground() {
        let document = CGRect(x: 90, y: 100, width: 900, height: 600)
        let dialog = CGRect(x: -900, y: 50, width: 200, height: 120)
        let sample = metadata([row(1, document), row(2, dialog), row(3, primary),
                               row(4, secondary.insetBy(dx: 1, dy: 1))])
        XCTAssertFalse(sample.snapshot(for: primary, safeTop: 0).fullscreen)
        XCTAssertTrue(sample.snapshot(for: secondary, safeTop: 0).fullscreen)
    }

    func testMenuBarAndNotchDoNotConfuseZoomWithFullScreen() {
        let zoom = CGRect(x: 0, y: 32, width: primary.width, height: primary.height - 32)
        let bar = CGRect(x: 0, y: 0, width: primary.width, height: 32)
        let shown = metadata([row(1, bar, layer: 24), row(2, zoom)])
        XCTAssertFalse(shown.snapshot(for: primary, safeTop: 32).fullscreen)
        let hidden = metadata([row(2, zoom)])
        XCTAssertTrue(hidden.snapshot(for: primary, safeTop: 32).fullscreen)
        XCTAssertFalse(hidden.snapshot(for: primary, safeTop: 0).fullscreen)
        let dock = CGRect(x: 0, y: 32, width: primary.width, height: primary.height - 110)
        XCTAssertFalse(metadata([row(3, dock)]).snapshot(for: primary, safeTop: 32).fullscreen)
    }

    func testMenuRolloverHoldsOnlyTheSameFullscreenWindow() {
        let bounds = CGRect(x: 0, y: 32, width: primary.width, height: primary.height - 32)
        let bar = row(2, CGRect(x: 0, y: 0, width: 1440, height: 32), layer: 24)
        let rows = [bar, row(3, bounds, pid: 52)]
        let present = WindowMetadata(rows: rows, ownPID: 99, menuLevel: 24, presentingPID: 52)
        XCTAssertTrue(present.snapshot(for: primary, safeTop: 32).fullscreen)
        let inactive = WindowMetadata(rows: rows, ownPID: 99, menuLevel: 24, presentingPID: 88)
        let same = SnowWindow(id: 3, frame: bounds)
        XCTAssertTrue(inactive.snapshot(for: primary, safeTop: 32, previous: [same]).fullscreen)
        for old in [SnowWindow(id: 4, frame: bounds), SnowWindow(id: 3, frame: secondary)] {
            XCTAssertFalse(inactive.snapshot(for: primary, safeTop: 32, previous: [old]).fullscreen)
        }
        let resized = metadata([bar, row(3, bounds.insetBy(dx: 0, dy: 10))])
        XCTAssertFalse(resized.snapshot(for: primary, safeTop: 32, previous: [same]).fullscreen)
    }

    func testSamplingIsThrottledExceptDragMotionAndSpaceChanges() {
        var clock = FrameClock()
        XCTAssertTrue(clock.tick(at: 0, drag: nil, force: false).sample)
        XCTAssertFalse(clock.tick(at: 0.05, drag: nil, force: false).sample)
        XCTAssertTrue(clock.tick(at: 0.10, drag: .zero, force: false).sample)
        XCTAssertTrue(clock.tick(at: 0.15, drag: CGPoint(x: 250, y: 16), force: false).sample)
        // Mouse release opens a 0.35s 1-frame (0.04s) burst window for instant popover occlusion & minimize collapse
        XCTAssertTrue(clock.tick(at: 0.20, drag: nil, force: false).sample)
        XCTAssertFalse(clock.tick(at: 0.22, drag: nil, force: false).sample)
        XCTAssertTrue(clock.tick(at: 0.25, drag: nil, force: false).sample)
        // Once the burst expires (> 0.55s), sampling returns to 0.22s idle throttling
        XCTAssertTrue(clock.tick(at: 0.56, drag: nil, force: false).sample)
        XCTAssertFalse(clock.tick(at: 0.62, drag: nil, force: false).sample)
        clock.windowsMoved()
        XCTAssertTrue(clock.tick(at: 0.66, drag: nil, force: false).sample)
        let space = clock.tick(at: 0.70, drag: nil, force: true)
        XCTAssertTrue(space.sample)
        XCTAssertEqual(space.dt, 0)
        XCTAssertTrue(clock.tick(at: 0.95, drag: nil, force: false).sample)
        let lost = clock.tick(at: 1.15, drag: nil, force: false)
        XCTAssertTrue(lost.sample)
        XCTAssertEqual(lost.dt, 0)
        XCTAssertEqual(clock.tick(at: 60, drag: nil, force: false).dt, 0)
    }

    func testPauseSurvivesOverlappingSleepAndSessionNotifications() {
        var activity = DesktopActivity()
        XCTAssertTrue(activity.running)
        activity.receive(NSWorkspace.screensDidSleepNotification)
        activity.receive(NSWorkspace.willSleepNotification)
        activity.receive(NSWorkspace.sessionDidResignActiveNotification)
        activity.receive(NSWorkspace.didWakeNotification)
        XCTAssertFalse(activity.running)
        activity.receive(NSWorkspace.screensDidWakeNotification)
        XCTAssertFalse(activity.running)
        activity.paused = true
        activity.receive(NSWorkspace.activeSpaceDidChangeNotification)
        activity.receive(NSWorkspace.sessionDidBecomeActiveNotification)
        XCTAssertFalse(activity.running)
        activity.paused = false
        XCTAssertTrue(activity.running)
    }

    func testScreenSaverAndLockNotificationsPauseAndResumeActivity() {
        var activity = DesktopActivity()
        XCTAssertTrue(activity.running)
        activity.receive(DesktopActivity.screenSaverDidStart)
        XCTAssertFalse(activity.running)
        activity.receive(DesktopActivity.screenSaverDidStop)
        XCTAssertTrue(activity.running)

        // Screen saver transitioning into lock screen clears cleanly upon unlock
        activity.receive(DesktopActivity.screenSaverDidStart)
        activity.receive(DesktopActivity.screenIsLocked)
        XCTAssertFalse(activity.running)
        activity.receive(DesktopActivity.screenIsUnlocked)
        XCTAssertTrue(activity.running)
    }

    func testSingleInstanceGuardSelectsOnlyOtherValidProcessIDs() {
        XCTAssertEqual(
            SingleInstanceGuard.otherProcessIDs(runningPIDs: [0, -1, 412, 500, 888], currentPID: 500),
            [412, 888]
        )
        XCTAssertEqual(
            SingleInstanceGuard.otherProcessIDs(runningPIDs: [500], currentPID: 500),
            []
        )
    }

    func testLocalizationDetectsSystemLanguageAndFormatsPetNames() {
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["zh-Hans-CN", "en-US"]), .zh)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["zh-Hant-TW"]), .zh)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["en-US", "zh-Hans"]), .en)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: ["ja-JP"]), .en)
        XCTAssertEqual(AppLanguage.detect(preferredLanguages: []), .en)

        XCTAssertEqual(L10n.petShortName(id: "whale-chan", displayName: "大肥鱼 · 鲸鱼娘", lang: .zh), "大肥鱼")
        XCTAssertEqual(L10n.petShortName(id: "whale-chan", displayName: "大肥鱼 · 鲸鱼娘", lang: .en), "Whale")
        XCTAssertEqual(L10n.petShortName(id: "capybara", displayName: "卡皮巴拉", lang: .en), "Capybara")
        XCTAssertEqual(L10n.petShortName(id: "custom-fox", displayName: "WinterFox", lang: .en), "WinterFo")
    }

    func testLowPowerModePausesAndResumesActivityIndependently() {
        var activity = DesktopActivity()
        XCTAssertTrue(activity.running)
        activity.setLowPower(true)
        XCTAssertTrue(activity.isLowPower)
        XCTAssertFalse(activity.running)
        // Overlapping system wake does not override active Low Power Mode
        activity.receive(NSWorkspace.willSleepNotification)
        activity.receive(NSWorkspace.didWakeNotification)
        XCTAssertFalse(activity.running)
        activity.setLowPower(false)
        XCTAssertFalse(activity.isLowPower)
        XCTAssertTrue(activity.running)
    }

    @MainActor
    func testCursorPollingIsDisabledWhenBrushingIsRemoved() async {
        let layout = DisplayLayout(frame: primary, visibleFrame: primary, safeTop: 0, primaryTop: 900)
        var snow = ScreenSnow(layout: layout, seed: 42)
        var mock = MockWindowProvider()
        mock.windows = [SnowWindow(id: 1, frame: CGRect(x: 100, y: 120, width: 800, height: 320))]
        _ = snow.sample(mock)
        XCTAssertFalse(snow.tracksCursor)
    }

    @MainActor
    func testFullscreenAndFailedSampleReplaceTheRetainedFrostBeforeFading() async throws {
        let screen = CGRect(x: 0, y: 0, width: 480, height: 240)
        let layout = DisplayLayout(frame: screen, visibleFrame: screen, safeTop: 0, primaryTop: 240)
        let window = SnowWindow(id: 5, frame: CGRect(x: 37, y: 86, width: 405, height: 110))
        let context = try XCTUnwrap(CGContext(data: nil, width: 960, height: 480, bitsPerComponent: 8,
                                             bytesPerRow: 3840, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 480)
        context.scaleBy(x: 2, y: -2)
        for metal in [false, true] {
            let target = metal ? try SnowMetalTarget(screen: screen) : nil
            func render(_ frame: SnowFrame) throws -> Data {
                let count = context.bytesPerRow * context.height
                if let target {
                    let command = try target.draw(frame)
                    command.waitUntilCompleted()
                    XCTAssertEqual(command.status, .completed)
                    var pixels = Data(count: count)
                    pixels.withUnsafeMutableBytes { bytes in
                        target.texture.getBytes(bytes.baseAddress!, bytesPerRow: context.bytesPerRow,
                                                from: MTLRegionMake2D(0, 0, context.width, context.height),
                                                mipmapLevel: 0)
                    }
                    return pixels
                }
                context.clear(screen)
                SnowPainter.draw(frame, in: context, screen: screen)
                return Data(bytes: context.data!, count: count)
            }

            var snow = ScreenSnow(layout: layout, seed: 123, usesMetal: metal)
            var mock = MockWindowProvider(windows: [window])
            _ = snow.sample(mock)
            let dt = snow.interval
            for _ in 0..<240 { _ = snow.step(dt: dt, cursor: nil, density: .fine) }
            for windows in [[SnowWindow(id: 7, frame: screen)], []] {
                let last = try XCTUnwrap(snow.step(dt: dt, cursor: nil, density: .fine))
                let particles = SnowFrame(particles: last.particles, frost: [])
                let expected = try render(particles)
                XCTAssertTrue(expected.contains { $0 != 0 })
                var backing = try render(last)
                XCTAssertNotEqual(backing, expected)

                mock = MockWindowProvider(fullscreen: screen, windows: windows)
                _ = snow.sample(mock)
                // Match the panel: a nil update leaves all previous pixels in place.
                if let update = snow.step(dt: 0, cursor: nil, density: .fine) {
                    backing = try render(update)
                }
                XCTAssertEqual(backing, expected)
                XCTAssertEqual(snow.visibility, 1)
                let next = snow.step(dt: dt, cursor: nil, density: .fine)
                XCTAssertEqual(next, metal ? particles : nil)
                XCTAssertLessThan(snow.visibility, 1)
                mock = MockWindowProvider(windows: [window])
                _ = snow.sample(mock)
                let resumed = try XCTUnwrap(snow.step(dt: 0, cursor: nil, density: .fine))
                XCTAssertEqual(resumed, last)
                _ = snow.step(dt: dt * 2, cursor: nil, density: .fine)
            }
        }
    }

    @MainActor
    func testExitingFullScreenDuringFadeReversesWithoutHiding() async {
        let layout = DisplayLayout(frame: primary, visibleFrame: primary, safeTop: 0, primaryTop: 900)
        var snow = ScreenSnow(layout: layout, seed: 123)
        var mock = MockWindowProvider(fullscreen: primary)
        _ = snow.sample(mock)
        XCTAssertTrue(snow.asleep)
        let dt = FrameClock.frameInterval
        mock.fullscreen = nil
        _ = snow.sample(mock)
        for _ in 0..<4 {
            _ = snow.step(dt: dt, cursor: nil, density: .fine)
        }
        mock.fullscreen = primary
        _ = snow.sample(mock)
        let fadingOut = snow.step(dt: dt, cursor: nil, density: .fine)
        XCTAssertTrue(fadingOut?.frost.isEmpty ?? true)
        let midway = snow.visibility
        XCTAssertGreaterThan(midway, 0)
        mock.fullscreen = nil
        _ = snow.sample(mock)
        XCTAssertNotNil(snow.step(dt: dt, cursor: nil, density: .fine))
        XCTAssertGreaterThan(snow.visibility, midway)
        XCTAssertFalse(snow.asleep)
    }

    @MainActor
    func testFadeFreezesOnlyOneEngineThenResumesWithoutCatchUp() async {
        let layout = DisplayLayout(frame: primary, visibleFrame: primary, safeTop: 0, primaryTop: 900)
        let other = CGRect(x: -1280, y: 200, width: 1280, height: 800)
        let left = DisplayLayout(frame: other, visibleFrame: other, safeTop: 0, primaryTop: 900)
        var first = ScreenSnow(layout: layout, seed: 123)
        var second = ScreenSnow(layout: left, seed: 456, usesMetal: false)
        var mock = MockWindowProvider()
        let dt = FrameClock.frameInterval
        _ = first.sample(mock)
        _ = second.sample(mock)
        for _ in 0..<10 {
            XCTAssertNotNil(first.step(dt: dt, cursor: nil, density: .fine))
            XCTAssertNotNil(second.step(dt: dt, cursor: nil, density: .fine))
        }
        XCTAssertEqual(first.visibility, 1)
        XCTAssertEqual(first.interval, 1.0 / 24)
        XCTAssertEqual(second.interval, 1.0 / 18)
        mock.fullscreen = primary
        _ = first.sample(mock)
        _ = second.sample(mock)
        XCTAssertTrue(first.step(dt: dt, cursor: nil, density: .fine)?.frost.isEmpty ?? true)
        XCTAssertGreaterThan(first.visibility, 0)
        XCTAssertLessThan(first.visibility, 1)
        for _ in 0..<10 {
            XCTAssertTrue(first.step(dt: dt, cursor: nil, density: .fine)?.frost.isEmpty ?? true)
            XCTAssertNotNil(second.step(dt: dt, cursor: nil, density: .fine))
        }
        XCTAssertTrue(first.asleep)
        XCTAssertFalse(second.asleep)
        XCTAssertEqual(first.interval, FrameClock.shortHiddenInterval)
        XCTAssertEqual(min(first.interval, second.interval), 1.0 / 18)
        // Sustained fullscreen (> 30s) transitions from quick wake polling to deep 1.5s sleep
        for _ in 0..<200 { _ = first.sample(mock) }
        XCTAssertEqual(first.interval, FrameClock.hiddenInterval)
        mock.fullscreen = nil
        _ = first.sample(mock)
        let resumed = first.step(dt: dt, cursor: nil, density: .fine)
        XCTAssertFalse(first.asleep)
        XCTAssertEqual(min(first.interval, second.interval), 1.0 / 24)
        XCTAssertLessThan(first.visibility, 1)
        let reference = SnowEngine(screen: layout.canvas, seed: 123)
        var expected: SnowFrame?
        for _ in 0..<11 {
            expected = reference.step(dt: dt, snapshot: mock.snapshot(for: primary),
                                      cursor: nil, density: .fine)
        }
        XCTAssertEqual(resumed, expected)
    }
}
