import AppKit
import ServiceManagement
import SnowCore
import SnowPet
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SnowMenu: NSObject {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var panel: FloatingGlassPanel?
    private var monitor: FloatingDismissMonitor?
    private let store = SnowMenuViewModel()
    private var updateChecker: UpdateChecker?

    private let pauseChanged: (Bool) -> Void
    private let petChanged: () -> Void
    private let clearSnowRequested: () -> Void
    private let returnHomeRequested: () -> Void

    var paused: Bool { store.paused }
    var density: Density { store.density }
    var opacity: CGFloat { store.opacity }
    var petEnabled: Bool { store.petEnabled }
    var packs: [LoadedPetPack] { store.packs }
    var selectedPackID: String { store.selectedPackID }

    var selectedPack: LoadedPetPack? {
        store.packs.first { $0.manifest.id == store.selectedPackID } ?? store.packs.first
    }

    init(
        pauseChanged: @escaping (Bool) -> Void,
        petChanged: @escaping () -> Void,
        clearSnowRequested: @escaping () -> Void,
        returnHomeRequested: @escaping () -> Void
    ) {
        self.pauseChanged = pauseChanged
        self.petChanged = petChanged
        self.clearSnowRequested = clearSnowRequested
        self.returnHomeRequested = returnHomeRequested
        super.init()

        let defaults = UserDefaults.standard
        store.density = (defaults.object(forKey: "density") as? Int).flatMap(Density.init(rawValue:)) ?? .fine
        store.opacity = min(1, max(0.1, defaults.object(forKey: "opacity") as? Double ?? 0.85))
        store.petEnabled = defaults.object(forKey: "petEnabled") as? Bool ?? true
        store.selectedPackID = defaults.string(forKey: "selectedPetID") ?? "whale-chan"

        let checker = UpdateChecker { [weak store] state in
            store?.updateState = state
        }
        updateChecker = checker
        store.currentVersionText = checker.currentVersion.displayString

        bindStoreCallbacks()
        reloadPacks()
        refreshLoginStatus()
        if Bundle.main.bundleURL.pathExtension == "app" {
            checker.scheduleStartupCheckIfNeeded()
        }

        if let button = status.button {
            button.target = self
            button.action = #selector(toggleCard)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        updateButton()
    }

    private func bindStoreCallbacks() {
        store.onTogglePause = { [weak self] isPaused in
            guard let self else { return }
            self.store.paused = isPaused
            self.updateButton()
            self.pauseChanged(isPaused)
        }
        store.onSelectDensity = { [weak self] level in
            guard let self else { return }
            self.store.density = level
            UserDefaults.standard.set(level.rawValue, forKey: "density")
        }
        store.onChangeOpacity = { [weak self] value in
            guard let self else { return }
            let clamped = min(1, max(0.1, value))
            self.store.opacity = clamped
            UserDefaults.standard.set(Double(clamped), forKey: "opacity")
        }
        store.onTogglePet = { [weak self] enabled in
            guard let self else { return }
            self.store.petEnabled = enabled
            UserDefaults.standard.set(enabled, forKey: "petEnabled")
            self.petChanged()
            self.resizePanelIfVisible()
        }
        store.onSelectPack = { [weak self] id in
            self?.selectPack(id: id)
        }
        store.onClearSnow = { [weak self] in
            self?.closeCard()
            self?.clearSnowRequested()
        }
        store.onReturnHome = { [weak self] in
            self?.closeCard()
            self?.returnHomeRequested()
        }
        store.onImportPack = { [weak self] in
            self?.closeCard()
            self?.importPetPack()
        }
        store.onOpenPetsFolder = { [weak self] in
            self?.closeCard()
            let dir = PetPackStore.ensureUserPetsDirectory()
            NSWorkspace.shared.open(dir)
        }
        store.onOpenCommunity = { [weak self] in
            self?.closeCard()
            if let url = URL(string: "https://petdex.dev") {
                NSWorkspace.shared.open(url)
            }
        }
        store.onToggleLogin = { [weak self] in
            self?.toggleLogin()
        }
        store.onVersionAction = { [weak self] in
            guard let self else { return }
            if case .available(let release) = self.store.updateState {
                self.closeCard()
                NSWorkspace.shared.open(release.pageURL)
            } else {
                self.updateChecker?.checkNow(manual: true)
            }
        }
        store.onQuit = {
            NSApp.terminate(nil)
        }
    }

    func reloadPacks() {
        store.packs = PetPackStore.discoverAll()
        if !store.packs.contains(where: { $0.manifest.id == store.selectedPackID }),
           let first = store.packs.first {
            store.selectedPackID = first.manifest.id
        }
    }

    func togglePauseProgrammatically() {
        store.paused.toggle()
        updateButton()
        pauseChanged(store.paused)
    }

    func setLowPower(_ enabled: Bool) {
        guard store.lowPowerMode != enabled else { return }
        store.lowPowerMode = enabled
        updateButton()
    }

    func selectPack(id: String) {
        guard store.packs.contains(where: { $0.manifest.id == id }) else {
            reloadPacks()
            guard store.packs.contains(where: { $0.manifest.id == id }) else { return }
            store.selectedPackID = id
            UserDefaults.standard.set(id, forKey: "selectedPetID")
            petChanged()
            return
        }
        store.selectedPackID = id
        UserDefaults.standard.set(id, forKey: "selectedPetID")
        petChanged()
    }

    func switchToNextPack() {
        guard store.packs.count > 1 else { return }
        let idx = store.packs.firstIndex { $0.manifest.id == store.selectedPackID } ?? 0
        let next = store.packs[(idx + 1) % store.packs.count]
        selectPack(id: next.manifest.id)
    }

    private func updateButton() {
        let inactive = store.paused || store.lowPowerMode
        let icon = NSImage(
            systemSymbolName: inactive ? "pause" : "snowflake",
            accessibilityDescription: inactive ? L10n.statusIconPaused : L10n.statusIconActive
        )
        icon?.isTemplate = true
        status.button?.image = icon
    }

    @objc private func toggleCard() {
        if panel?.isVisible == true {
            closeCard()
        } else {
            openCard()
        }
    }

    private func openCard() {
        closeCard()
        refreshLoginStatus()

        let size = store.preferredCardSize
        let frame = computeCardFrame(for: size)
        let panel = FloatingGlassPanel(contentRect: frame)

        let hosting = NSHostingView(rootView: SnowMenuCardView(model: store))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        self.panel = panel
        self.monitor = FloatingDismissMonitor(
            panel: panel,
            extraSafeRect: { [weak self] in
                guard let btn = self?.status.button, let win = btn.window else { return nil }
                return win.convertToScreen(btn.convert(btn.bounds, to: nil))
            },
            onDismiss: { [weak self] in self?.closeCard() }
        )
    }

    private func closeCard() {
        monitor?.invalidate()
        monitor = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    private func resizePanelIfVisible() {
        guard let panel else { return }
        let target = computeCardFrame(for: store.preferredCardSize)
        panel.setFrame(target, display: true)
    }

    private func computeCardFrame(for size: CGSize) -> NSRect {
        let buttonRect: NSRect
        if let btn = status.button, let win = btn.window {
            buttonRect = win.convertToScreen(btn.convert(btn.bounds, to: nil))
        } else {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            buttonRect = NSRect(x: screen.maxX - 160, y: screen.maxY, width: 28, height: 24)
        }

        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: buttonRect.midX, y: buttonRect.midY)) }
            ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let x = min(max(bounds.minX + 4, buttonRect.midX - size.width * 0.5),
                    bounds.maxX - size.width - 4)
        let y = buttonRect.minY - size.height + 10
        return NSRect(x: x.rounded(), y: max(bounds.minY + 4, y.rounded()),
                      width: size.width, height: size.height)
    }

    private func importPetPack() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = L10n.importPanelTitle
        panel.message = L10n.importPanelMessage
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.folder, .zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try PetPackStore.importPack(from: url)
            reloadPacks()
            store.selectedPackID = imported.manifest.id
            store.petEnabled = true
            UserDefaults.standard.set(store.selectedPackID, forKey: "selectedPetID")
            UserDefaults.standard.set(true, forKey: "petEnabled")
            petChanged()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.importErrorTitle
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func refreshLoginStatus() {
        let canManage = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
        guard canManage else {
            store.loginAvailable = false
            return
        }
        let state = SMAppService.mainApp.status
        store.loginAvailable = state != .notFound
        store.loginEnabled = state == .enabled
        store.loginNeedsApproval = state == .requiresApproval
    }

    // Only a direct click may change the login item. Never open System Settings.
    private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .notRegistered: try service.register()
            case .enabled: try service.unregister()
            default: break
            }
            store.loginFailed = false
        } catch {
            store.loginFailed = true
        }
        refreshLoginStatus()
    }
}

@MainActor
final class SnowMenuViewModel: ObservableObject {
    static let cardWidth: CGFloat = 256
    static let outerPad: CGFloat = 14

    @Published var paused = false
    @Published var lowPowerMode = false
    @Published var density: Density = .fine
    @Published var opacity: CGFloat = 0.85
    @Published var petEnabled = true
    @Published var packs: [LoadedPetPack] = []
    @Published var selectedPackID = "whale-chan"
    @Published var loginAvailable = false
    @Published var loginEnabled = false
    @Published var loginNeedsApproval = false
    @Published var loginFailed = false
    @Published var currentVersionText = UpdateChecker.currentAppVersion().displayString
    @Published var updateState: UpdateCheckState = .idle

    var onTogglePause: ((Bool) -> Void)?
    var onSelectDensity: ((Density) -> Void)?
    var onChangeOpacity: ((CGFloat) -> Void)?
    var onTogglePet: ((Bool) -> Void)?
    var onSelectPack: ((String) -> Void)?
    var onClearSnow: (() -> Void)?
    var onReturnHome: (() -> Void)?
    var onImportPack: (() -> Void)?
    var onOpenPetsFolder: (() -> Void)?
    var onOpenCommunity: (() -> Void)?
    var onToggleLogin: (() -> Void)?
    var onVersionAction: (() -> Void)?
    var onQuit: (() -> Void)?

    /// Deterministic arithmetic card size (never calls NSHostingView.fittingSize).
    var preferredCardSize: CGSize {
        // Header (52) + Snow Controls (94) + Pet Header (44) + Footer (40) + Dividers (2) = 232
        let baseHeight: CGFloat = 234
        let gridHeight: CGFloat
        if petEnabled {
            let totalTiles = packs.count + 1 // pets + "+" import tile
            let rows = max(1, Int(ceil(Double(totalTiles) / 4.0)))
            gridHeight = 8 + CGFloat(rows) * 58 + CGFloat(max(0, rows - 1)) * 6
        } else {
            gridHeight = 0
        }
        return CGSize(
            width: Self.cardWidth + Self.outerPad * 2,
            height: baseHeight + gridHeight + Self.outerPad * 2
        )
    }
}

private enum MenuGridItem: Identifiable {
    case pack(LoadedPetPack)
    case importTile

    var id: String {
        switch self {
        case .pack(let p): "pack_\(p.manifest.id)"
        case .importTile: "__import__"
        }
    }
}

struct SnowMenuCardView: View {
    @ObservedObject var model: SnowMenuViewModel

    private let iceBlue = Color(red: 0.36, green: 0.72, blue: 0.98)

    var body: some View {
        VStack(spacing: 0) {
            // 1. Minimalist Brand Header + Custom Pure-SwiftUI Switch
            HStack(spacing: 9) {
                let inactive = model.paused || model.lowPowerMode
                ZStack {
                    Circle()
                        .fill(inactive ? Color.primary.opacity(0.06) : iceBlue.opacity(0.16))
                        .frame(width: 28, height: 28)
                    Image(systemName: "snowflake")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(inactive ? Color.secondary : iceBlue)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(L10n.appName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                        VersionBadgeButton(
                            currentVersion: model.currentVersionText,
                            updateState: model.updateState,
                            accent: iceBlue
                        ) {
                            model.onVersionAction?()
                        }
                    }
                    Text(
                        model.lowPowerMode ? L10n.statusLowPower
                        : (model.paused ? L10n.statusPaused : L10n.statusSnowing)
                    )
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                QuietCapsuleSwitch(isOn: !model.paused, accent: iceBlue) { active in
                    model.onTogglePause?(!active)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 52)

            cardDivider

            // 2. Snow Density Pill & Hairline Opacity Slider
            VStack(spacing: 11) {
                HStack(spacing: 3) {
                    ForEach([(Density.trace, L10n.densityTrace), (.fine, L10n.densityFine), (.light, L10n.densityLight)], id: \.0.rawValue) { level, title in
                        let selected = model.density == level
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                model.onSelectDensity?(level)
                            }
                        } label: {
                            Text(title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .primary : .secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 25)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? Color.primary.opacity(0.12) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? Color.white.opacity(0.28) : Color.clear, lineWidth: 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                )

                VStack(spacing: 5) {
                    HStack {
                        Text(L10n.opacityLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((model.opacity * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    SlimGlassSlider(
                        value: Binding(
                            get: { model.opacity },
                            set: { model.onChangeOpacity?($0) }
                        ),
                        range: 0.1...1.0,
                        trackWidth: SnowMenuViewModel.cardWidth - 28,
                        accent: iceBlue
                    )
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 94)

            cardDivider

            // 3. Companion Pet Grid + Quick Controls
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(L10n.companionHeader)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if model.petEnabled {
                        MicroHeaderButton(symbol: "wind.snow") {
                            model.onClearSnow?()
                        }
                        MicroHeaderButton(symbol: "arrow.down.to.line") {
                            model.onReturnHome?()
                        }
                    }

                    QuietCapsuleSwitch(isOn: model.petEnabled, accent: iceBlue) { enabled in
                        model.onTogglePet?(enabled)
                    }
                }
                .frame(height: 22)

                if model.petEnabled {
                    let items: [MenuGridItem] = model.packs.map { .pack($0) } + [.importTile]
                    let rows = chunkedRows(items, columns: 4)
                    VStack(spacing: 6) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 6) {
                                ForEach(row) { item in
                                    switch item {
                                    case .pack(let pack):
                                        let selected = pack.manifest.id == model.selectedPackID
                                        PetAvatarTile(pack: pack, isSelected: selected, accent: iceBlue) {
                                            model.onSelectPack?(pack.manifest.id)
                                        }
                                    case .importTile:
                                        ImportPetTile {
                                            model.onImportPack?()
                                        }
                                    }
                                }
                                if row.count < 4 {
                                    ForEach(0..<(4 - row.count), id: \.self) { _ in
                                        Color.clear.frame(width: 52.5, height: 58)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            cardDivider

            // 4. Quiet Footer Actions
            HStack(spacing: 2) {
                FooterLinkButton(symbol: "folder", title: L10n.footerFolder, active: false) {
                    model.onOpenPetsFolder?()
                }
                FooterLinkButton(symbol: "globe", title: L10n.footerGallery, active: false) {
                    model.onOpenCommunity?()
                }
                if model.loginAvailable {
                    let loginTitle = model.loginNeedsApproval
                        ? L10n.footerLoginPending
                        : (model.loginFailed ? L10n.footerLoginFailed : L10n.footerLogin)
                    FooterLinkButton(
                        symbol: model.loginEnabled ? "checkmark.circle.fill" : "sunrise",
                        title: loginTitle,
                        active: model.loginEnabled
                    ) {
                        model.onToggleLogin?()
                    }
                }
                FooterLinkButton(symbol: "power", title: L10n.footerQuit, active: false, destructive: true) {
                    model.onQuit?()
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
        }
        .frame(width: SnowMenuViewModel.cardWidth)
        .background(QuietGlassBackground(cornerRadius: 18))
        .shadow(color: .black.opacity(0.20), radius: 12, x: 0, y: 5)
        .padding(SnowMenuViewModel.outerPad)
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
            .padding(.horizontal, 12)
    }
}

/// Silky pure-SwiftUI pill toggle (avoids AppKit NSSwitch bridging inside nonactivating panels).
private struct QuietCapsuleSwitch: View {
    let isOn: Bool
    let accent: Color
    let onToggle: (Bool) -> Void

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                onToggle(!isOn)
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? accent : Color.primary.opacity(0.18))
                    .frame(width: 28, height: 16)
                Circle()
                    .fill(Color.white)
                    .frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, x: 0, y: 0.5)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Deterministic fixed-width hairline slider (zero GeometryReader layout negotiation).
private struct SlimGlassSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let trackWidth: CGFloat
    let accent: Color

    var body: some View {
        let fraction = min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
        let thumbSize: CGFloat = 13
        let usable = max(1, trackWidth - thumbSize)
        let thumbX = fraction * usable

        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.11))
                .frame(width: trackWidth, height: 4)

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(0.65), accent],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: max(4, thumbX + thumbSize * 0.5), height: 4)

            Circle()
                .fill(Color.white)
                .frame(width: thumbSize, height: thumbSize)
                .shadow(color: .black.opacity(0.22), radius: 2, x: 0, y: 1)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5))
                .offset(x: thumbX)
        }
        .frame(width: trackWidth, height: 16)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let ratio = min(1, max(0, (drag.location.x - thumbSize * 0.5) / usable))
                    value = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                }
        )
    }
}

private struct MicroHeaderButton: View {
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(Color.primary.opacity(hovering ? 0.09 : 0.001))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct VersionBadgeButton: View {
    let currentVersion: String
    let updateState: UpdateCheckState
    let accent: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let isAvailable: Bool
        let label: String
        switch updateState {
        case .idle:
            isAvailable = false
            label = currentVersion
        case .checking:
            isAvailable = false
            label = L10n.updateChecking
        case .upToDate:
            isAvailable = false
            label = L10n.updateUpToDate
        case .available(let release):
            isAvailable = true
            label = "\(release.version.displayString) ↗"
        }

        return Button(action: action) {
            Text(label)
                .font(.system(size: 9.5, weight: isAvailable ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(isAvailable ? accent : (hovering ? .primary : .secondary.opacity(0.85)))
                .padding(.horizontal, isAvailable ? 6 : 4.5)
                .padding(.vertical, 1.5)
                .background(
                    Capsule().fill(
                        isAvailable
                            ? accent.opacity(hovering ? 0.24 : 0.14)
                            : Color.primary.opacity(hovering ? 0.08 : 0.04)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        isAvailable ? accent.opacity(0.45) : Color.clear,
                        lineWidth: 0.6
                    )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct PetAvatarTile: View {
    let pack: LoadedPetPack
    let isSelected: Bool
    let accent: Color
    let action: () -> Void
    @State private var hovering = false

    private var shortName: String {
        L10n.petShortName(id: pack.manifest.id, displayName: pack.manifest.displayName)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                PetPixelAvatar(pack: pack, size: 30)
                Text(shortName)
                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(width: 52.5, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? accent.opacity(0.16)
                            : Color.primary.opacity(hovering ? 0.08 : 0.04)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? accent.opacity(0.75) : Color.primary.opacity(0.06),
                        lineWidth: isSelected ? 1.25 : 0.5
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ImportPetTile: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(hovering ? .primary : .secondary)
                    .frame(width: 30, height: 30)
                Text(L10n.importTile)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 52.5, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.08 : 0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        Color.primary.opacity(hovering ? 0.24 : 0.14),
                        style: StrokeStyle(lineWidth: 0.8, dash: [3, 2.5])
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct FooterLinkButton: View {
    let symbol: String
    let title: String
    let active: Bool
    var destructive = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(
                destructive && hovering ? Color.red.opacity(0.85)
                : active ? Color.accentColor
                : hovering ? Color.primary : Color.secondary
            )
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.08 : 0.001))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
