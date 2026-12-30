import AppKit
import SnowPet
import SwiftUI

/// Borderless non-activating floating panel used for QuietSnow's Liquid Glass
/// micro-pill and menu bar card. Never steals focus from active work and never
/// pollutes screenshots.
final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        hidesOnDeactivate = false
        canHide = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
    }
}

/// Manages dismiss-on-outside-click and Escape-key closing for floating panels.
@MainActor
final class FloatingDismissMonitor {
    private var globalMouse: Any?
    private var localMouse: Any?
    private var localKey: Any?
    private weak var panel: NSPanel?
    private let extraSafeRect: () -> NSRect?
    private let onDismiss: () -> Void

    init(panel: NSPanel, extraSafeRect: @escaping () -> NSRect? = { nil }, onDismiss: @escaping () -> Void) {
        self.panel = panel
        self.extraSafeRect = extraSafeRect
        self.onDismiss = onDismiss

        globalMouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.checkOutsideClick()
            }
        }
        localMouse = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel else { return event }
            if event.window !== panel {
                let pt = NSEvent.mouseLocation
                if let safe = self.extraSafeRect(), safe.contains(pt) {
                    return event
                }
                DispatchQueue.main.async {
                    self.onDismiss()
                }
            }
            return event
        }
        localKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                DispatchQueue.main.async {
                    self?.onDismiss()
                }
                return nil
            }
            return event
        }
    }

    private func checkOutsideClick() {
        guard let panel else { return }
        let pt = NSEvent.mouseLocation
        if panel.frame.contains(pt) { return }
        if let safe = extraSafeRect(), safe.contains(pt) { return }
        onDismiss()
    }

    func invalidate() {
        if let globalMouse { NSEvent.removeMonitor(globalMouse) }
        if let localMouse { NSEvent.removeMonitor(localMouse) }
        if let localKey { NSEvent.removeMonitor(localKey) }
        globalMouse = nil
        localMouse = nil
        localKey = nil
    }

    deinit {
        if let globalMouse { NSEvent.removeMonitor(globalMouse) }
        if let localMouse { NSEvent.removeMonitor(localMouse) }
        if let localKey { NSEvent.removeMonitor(localKey) }
    }
}

/// Shared Apple Liquid Glass surface (native macOS 26 `.glassEffect` when built with
/// Xcode 26+ / Swift 6.2+, with a restrained specular-bordered `.ultraThinMaterial`
/// fallback on macOS 14–15 and Xcode 16 toolchains).
struct QuietGlassBackground: View {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            shape
                .fill(.clear)
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                                Color.white.opacity(colorScheme == .dark ? 0.05 : 0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                )
        } else {
            fallbackGlass(shape: shape)
        }
        #else
        fallbackGlass(shape: shape)
        #endif
    }

    private func fallbackGlass(shape: RoundedRectangle) -> some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.28 : 0.72),
                            Color.primary.opacity(0.08)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.5
                )
            )
    }
}

/// Renders a pet's lightweight 64×64 thumbnail without keeping full sprite sheets decoded in RAM.
struct PetPixelAvatar: View {
    let pack: LoadedPetPack
    let size: CGFloat

    var body: some View {
        Group {
            if let cg = pack.avatar ?? pack.frame(for: .idle, index: 0) {
                Image(decorative: cg, scale: 1.0)
                    .interpolation(pack.manifest.pixelated ? .none : .medium)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Splits an array into fixed-size rows without using `LazyVGrid` (eliminates
/// AppKit/NSHostingView lazy layout measurement hangs).
func chunkedRows<T>(_ items: [T], columns: Int) -> [[T]] {
    guard columns > 0, !items.isEmpty else { return [] }
    var rows: [[T]] = []
    var idx = 0
    while idx < items.count {
        let end = min(items.count, idx + columns)
        rows.append(Array(items[idx..<end]))
        idx = end
    }
    return rows
}
