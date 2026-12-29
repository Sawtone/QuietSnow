import AppKit
import SnowPet
import SwiftUI

/// Borderless, arrowless Liquid Glass floating micro-pill shown on right-clicking the pet.
/// - Always 4 symmetric circular SF Symbol icon buttons (zero verbose headers, zero disabled ghosts).
/// - Clicking the paw icon expands inline like Dynamic Island to show crisp pixel pet avatars.
@MainActor
final class PetPillController {
    struct Actions {
        let dockEdge: PetDockEdge
        let canClearSnow: Bool
        let isSnowPaused: Bool
        let selectedPackID: String
        let packs: [LoadedPetPack]
        let onClearSnow: () -> Void
        let onCycleAction: () -> Void
        let onSelectPet: (String) -> Void
        let onReturnBottom: () -> Void
        let onToggleSnow: () -> Void
    }

    private var panel: FloatingGlassPanel?
    private var monitor: FloatingDismissMonitor?
    private var anchorRect: NSRect = .zero
    private var dockEdge: PetDockEdge = .bottom
    private var visibleBounds: NSRect = .zero

    var isShown: Bool { panel?.isVisible == true }

    func show(relativeTo petScreenRect: NSRect, visibleBounds: NSRect, actions: Actions) {
        close(animated: false)
        anchorRect = petScreenRect
        dockEdge = actions.dockEdge
        self.visibleBounds = visibleBounds

        let model = PetPillModel(
            actions: actions,
            onDismiss: { [weak self] in self?.close(animated: true) },
            onSizeChanged: { [weak self] newSize in
                self?.reposition(to: newSize, animated: true)
            }
        )

        let rootView = PetPillView(model: model)
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        let initialSize = model.preferredSize
        let frame = computeFrame(for: initialSize)

        let panel = FloatingGlassPanel(contentRect: frame)
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        self.panel = panel
        self.monitor = FloatingDismissMonitor(panel: panel) { [weak self] in
            self?.close(animated: true)
        }

        // Crisp subtle fade-in + spring feel
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func close(animated: Bool = true) {
        monitor?.invalidate()
        monitor = nil
        guard let panel else { return }
        self.panel = nil
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    panel.orderOut(nil)
                    panel.contentView = nil
                    panel.close()
                }
            })
        } else {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
    }

    private func reposition(to size: CGSize, animated: Bool) {
        guard let panel else { return }
        let target = computeFrame(for: size)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
    }

    private func computeFrame(for size: CGSize) -> NSRect {
        let gap: CGFloat = 6
        var origin: CGPoint
        switch dockEdge {
        case .top:
            origin = CGPoint(x: anchorRect.midX - size.width * 0.5,
                             y: anchorRect.minY - size.height - gap)
        case .left:
            origin = CGPoint(x: anchorRect.maxX + gap,
                             y: anchorRect.midY - size.height * 0.5)
        case .right:
            origin = CGPoint(x: anchorRect.minX - size.width - gap,
                             y: anchorRect.midY - size.height * 0.5)
        case .bottom, .floating:
            origin = CGPoint(x: anchorRect.midX - size.width * 0.5,
                             y: anchorRect.maxY + gap)
        }

        let inset = visibleBounds.insetBy(dx: 8, dy: 8)
        if !inset.isEmpty {
            origin.x = min(max(inset.minX, origin.x), max(inset.minX, inset.maxX - size.width))
            origin.y = min(max(inset.minY, origin.y), max(inset.minY, inset.maxY - size.height))
        }
        return NSRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
    }
}

@MainActor
private final class PetPillModel: ObservableObject {
    let actions: PetPillController.Actions
    let onDismiss: () -> Void
    let onSizeChanged: (CGSize) -> Void

    @Published var expandedPets = false
    @Published var hoveredLabel: String?

    // Includes subtle shadow padding around the glass pill so shadows never clip
    static let shadowPadH: CGFloat = 14
    static let shadowPadV: CGFloat = 14

    var preferredSize: CGSize {
        let baseWidth: CGFloat = 152 // 4 * 30 + 3 * 4 + 12 horizontal padding + tiny breath
        if expandedPets {
            let cols = max(4, min(actions.packs.count, 5))
            let gridWidth = max(baseWidth, CGFloat(cols) * 38 + 16)
            let rows = max(1, Int(ceil(Double(actions.packs.count) / Double(cols))))
            let height: CGFloat = 40 + 8 + CGFloat(rows) * 40 + 10
            return CGSize(width: gridWidth + Self.shadowPadH * 2, height: height + Self.shadowPadV * 2)
        }
        return CGSize(width: baseWidth + Self.shadowPadH * 2, height: 40 + Self.shadowPadV * 2)
    }

    init(
        actions: PetPillController.Actions,
        onDismiss: @escaping () -> Void,
        onSizeChanged: @escaping (CGSize) -> Void
    ) {
        self.actions = actions
        self.onDismiss = onDismiss
        self.onSizeChanged = onSizeChanged
    }

    func toggleExpandedPets() {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
            expandedPets.toggle()
        }
        onSizeChanged(preferredSize)
    }
}

private struct PetPillView: View {
    @ObservedObject var model: PetPillModel

    var body: some View {
        let corner: CGFloat = model.expandedPets ? 17 : 20
        VStack(spacing: 0) {
            // Top single-row capsule: always 4 symmetric circular SF Symbol buttons
            HStack(spacing: 4) {
                if model.actions.canClearSnow {
                    PillIconButton(symbol: "wind.snow", isActive: false) {
                        model.onDismiss()
                        model.actions.onClearSnow()
                    }
                } else {
                    PillIconButton(symbol: "arrow.down.to.line", isActive: false) {
                        model.onDismiss()
                        model.actions.onReturnBottom()
                    }
                }

                PillIconButton(symbol: "sparkles", isActive: false) {
                    model.onDismiss()
                    model.actions.onCycleAction()
                }

                PillIconButton(symbol: "pawprint", isActive: model.expandedPets) {
                    model.toggleExpandedPets()
                }

                PillIconButton(
                    symbol: model.actions.isSnowPaused ? "snowflake" : "pause.fill",
                    isActive: model.actions.isSnowPaused
                ) {
                    model.onDismiss()
                    model.actions.onToggleSnow()
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 40)

            // Dynamic-Island inline pet avatar drawer (static rows, zero LazyVGrid)
            if model.expandedPets {
                Divider()
                    .opacity(0.28)
                    .padding(.horizontal, 10)

                let colCount = max(4, min(model.actions.packs.count, 5))
                let rows = chunkedRows(model.actions.packs, columns: colCount)
                VStack(spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 4) {
                            ForEach(row, id: \.manifest.id) { pack in
                                let selected = pack.manifest.id == model.actions.selectedPackID
                                PetMiniAvatarButton(pack: pack, isSelected: selected) {
                                    model.onDismiss()
                                    model.actions.onSelectPet(pack.manifest.id)
                                }
                            }
                            if row.count < colCount {
                                ForEach(0..<(colCount - row.count), id: \.self) { _ in
                                    Color.clear.frame(width: 34, height: 34)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }
        }
        .background(QuietGlassBackground(cornerRadius: corner))
        .shadow(color: .black.opacity(0.18), radius: 11, x: 0, y: 4)
        .padding(.horizontal, PetPillModel.shadowPadH)
        .padding(.vertical, PetPillModel.shadowPadV)
    }
}

private struct PillIconButton: View {
    let symbol: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(isHovering ? 0.96 : 0.82))
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.16)
                                : Color.primary.opacity(isHovering ? 0.10 : 0.001)
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct PetMiniAvatarButton: View {
    let pack: LoadedPetPack
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            PetPixelAvatar(pack: pack, size: 28)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.accentColor.opacity(0.18)
                                : Color.primary.opacity(isHovering ? 0.09 : 0.001)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor.opacity(0.75) : Color.clear,
                            lineWidth: 1.25
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
