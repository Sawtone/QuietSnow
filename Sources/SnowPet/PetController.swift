import CoreGraphics
import Foundation

public enum PetDockEdge: String, Codable, Equatable, Sendable {
    case bottom
    case top
    case left
    case right
    case floating
}

public enum PetReactionKind: String, Equatable, Sendable {
    case gentlePat
    case happyEscalation
    case rubPurr
}

public struct PetReactionEvent: Equatable, Sendable {
    public let sequence: UInt64
    public let kind: PetReactionKind
    public let streak: Int
    public let dockEdge: PetDockEdge

    public init(sequence: UInt64, kind: PetReactionKind, streak: Int, dockEdge: PetDockEdge) {
        self.sequence = sequence
        self.kind = kind
        self.streak = streak
        self.dockEdge = dockEdge
    }
}

public enum PetState: Equatable, Sendable {
    case cozy(PetAnimationKind) // Long sustained idle / read / rice / sleep / tea / puff / stretch
    case hanging                // Docked to top edge (bar hanging with calm/active rhythm)
    case peeking                // Docked to left or right edge (wooden ledge peek with calm/active rhythm)
    case patHappy               // Escalated celebratory hop on bottom/floating after repeated petting
    case clearingRight          // Double-click bottom floor clear (heading right)
    case clearingLeft           // Double-click bottom floor clear (returning left)
    case clearDoneHappy         // Celebratory hop after finishing sweep

    public var isClearing: Bool {
        self == .clearingRight || self == .clearingLeft
    }

    public var animationKind: PetAnimationKind {
        switch self {
        case .cozy(let kind): kind
        case .hanging: .hang
        case .peeking: .peek
        case .patHappy, .clearDoneHappy: .happy
        case .clearingRight: .clear
        case .clearingLeft: .clearLeft
        }
    }
}

public struct PetSnapshot: Equatable, Sendable {
    public let state: PetState
    public let dockEdge: PetDockEdge
    public let animationKind: PetAnimationKind
    public let frameIndex: Int
    public let position: CGPoint // Origin in panel-local AppKit coords (y=0 is bottom of display panel)
    public let facingLeft: Bool
    public let isClearing: Bool
    public let canClearSnow: Bool
    public let isEdgeActive: Bool
    public let lastReaction: PetReactionEvent?
}

/// Long-duration cozy companion state machine with 4-edge docking:
/// - Bottom: sustained winter vignettes (20–100s) + non-rigid pat/rub + double-click snow clear.
/// - Top: bar-hanging pose (`hang`) with ~75% calm stillness & ~25% brief active sway;
///   petting never drops the hanging bar.
/// - Left / Right: side-edge wooden ledge peeking (`peek`, mirrored on right) with calm/active rhythm;
///   petting never drops the wooden ledge.
/// - Floating: sustained winter vignettes + non-rigid pat/rub (no snow clearing).
public final class PetController {
    public static let defaultHomeX: CGFloat = 18
    public static let snapThreshold: CGFloat = 28
    /// Bottom-left and bottom-right corner exclusion height: side-wall peeking
    /// never triggers near the ground so pets resting in bottom corners stay grounded.
    public static let bottomCornerExclusion: CGFloat = 80
    /// Top-left and top-right corner exclusion height so top corners prefer top bar hanging.
    public static let topCornerExclusion: CGFloat = 44
    private static let runSpeed: CGFloat = 250 // pt/s
    private static let patStreakWindow: TimeInterval = 4.5

    private var state: PetState = .cozy(.idle)
    private var dockEdge: PetDockEdge = .bottom
    private var stateElapsed: TimeInterval = 0
    private var stateDuration: TimeInterval = 22
    private var position: CGPoint = CGPoint(x: PetController.defaultHomeX, y: 0)
    private var clearAnchorX: CGFloat = PetController.defaultHomeX
    private var clearSweptRight = false
    private var clearSweptLeft = false
    private var rngState: UInt64
    private var lastVignette: PetAnimationKind = .idle
    private var isDragging = false

    // Natural still/active rhythm for top hanging and side peeking (~75–80% calm hold, ~20–25% gentle motion)
    private var edgeActive = false
    private var edgePhaseElapsed: TimeInterval = 0
    private var edgePhaseDuration: TimeInterval = 14
    private var edgeMotionElapsed: TimeInterval = 0

    // Non-rigid tactile pat & hover-rub state
    private var reactionSequence: UInt64 = 0
    private var lastReaction: PetReactionEvent?
    private var patStreak = 0
    private var timeSinceLastPat: TimeInterval = 999

    public init(seed: UInt64 = 0xD33B533C) {
        rngState = seed == 0 ? 1 : seed
    }

    private func nextUnit() -> Double {
        rngState &+= 0x9e3779b97f4a7c15
        var n = rngState
        n = (n ^ (n >> 30)) &* 0xbf58476d1ce4e5b9
        n = (n ^ (n >> 27)) &* 0x94d049bb133111eb
        return Double((n ^ (n >> 31)) >> 11) * 0x1p-53
    }

    public var currentState: PetState { state }
    public var currentDockEdge: PetDockEdge { dockEdge }
    public var currentPosition: CGPoint { position }
    public var canClearSnow: Bool { dockEdge == .bottom && !isDragging }

    /// Single-click gentle pat.
    /// - On `.top`/`.left`/`.right`: preserves `.hanging`/`.peeking` (never drops the bar or ledge),
    ///   wakes a brief joyful motion burst, and escalates to a delighted burst at `streak >= 3`.
    /// - On `.bottom`/`.floating`: first 1–2 gentle pats keep cozy pose (for organic spring squash + particles);
    ///   3rd consecutive pat triggers full celebratory `.patHappy` animation!
    public func triggerPat() {
        guard !state.isClearing, !isDragging else { return }
        bumpPatStreak()
        let escalated = patStreak >= 3
        let kind: PetReactionKind = escalated ? .happyEscalation : .gentlePat
        emitReaction(kind: kind)
        if escalated { patStreak = 0 }

        switch dockEdge {
        case .top:
            state = .hanging
            wakeEdgeBurst(duration: escalated ? 4.2 : 2.8)
        case .left, .right:
            state = .peeking
            wakeEdgeBurst(duration: escalated ? 4.0 : 2.6)
        case .bottom, .floating:
            if escalated {
                state = .patHappy
                stateElapsed = 0
                stateDuration = 2.8
            }
        }
    }

    /// Gentle hover cursor head-rubbing ("撸猫") without clicking.
    /// Continuous rubbing (3 strokes) triggers the same joyful delighted happy reaction!
    public func triggerRub() {
        guard !state.isClearing, !isDragging else { return }
        bumpPatStreak()
        let escalated = patStreak >= 3
        emitReaction(kind: escalated ? .happyEscalation : .rubPurr)
        if escalated { patStreak = 0 }

        switch dockEdge {
        case .top:
            state = .hanging
            wakeEdgeBurst(duration: escalated ? 4.2 : 2.6)
        case .left, .right:
            state = .peeking
            wakeEdgeBurst(duration: escalated ? 4.0 : 2.4)
        case .bottom, .floating:
            if escalated {
                state = .patHappy
                stateElapsed = 0
                stateDuration = 2.8
            }
        }
    }

    private func bumpPatStreak() {
        if timeSinceLastPat <= Self.patStreakWindow {
            patStreak += 1
        } else {
            patStreak = 1
        }
        timeSinceLastPat = 0
    }

    private func emitReaction(kind: PetReactionKind) {
        reactionSequence &+= 1
        lastReaction = PetReactionEvent(
            sequence: reactionSequence,
            kind: kind,
            streak: patStreak,
            dockEdge: dockEdge
        )
    }

    private func wakeEdgeBurst(duration: TimeInterval) {
        edgeActive = true
        edgePhaseElapsed = 0
        edgePhaseDuration = duration
    }

    /// Double-click (or pill button): run across bottom edge to sweep floor snow.
    /// Only permitted when docked to the bottom edge.
    @discardableResult
    public func triggerClear() -> Bool {
        guard dockEdge == .bottom, !state.isClearing, !isDragging else { return false }
        clearAnchorX = position.x
        clearSweptRight = false
        clearSweptLeft = false
        state = .clearingRight
        stateElapsed = 0
        return true
    }

    /// Manually nudge into another cozy vignette (or wake a gentle sway on edge docks).
    public func cycleCozyAction(pack: PetPackManifest) {
        guard !state.isClearing else { return }
        if dockEdge == .top || dockEdge == .left || dockEdge == .right {
            triggerPat()
            return
        }
        pickNextCozyVignette(pack: pack, forceActivity: true)
    }

    public func beginDrag() {
        isDragging = true
        patStreak = 0
        if state.isClearing {
            state = .cozy(.idle)
            stateElapsed = 0
        }
    }

    public func updateDrag(to newOrigin: CGPoint, panelSize: CGSize, petSize: CGSize) {
        let clampedX = min(max(0, newOrigin.x), max(0, panelSize.width - petSize.width))
        let clampedY = min(max(0, newOrigin.y), max(0, panelSize.height - petSize.height))
        position = CGPoint(x: clampedX, y: clampedY)
        updateEdgePosePreview(panelSize: panelSize, petSize: petSize)
    }

    public func endDrag(panelSize: CGSize, petSize: CGSize) {
        isDragging = false
        snapToNearestEdgeIfClose(panelSize: panelSize, petSize: petSize)
    }

    public func restorePosition(_ saved: CGPoint, panelSize: CGSize, petSize: CGSize) {
        let clampedX = min(max(0, saved.x), max(0, panelSize.width - petSize.width))
        let clampedY = min(max(0, saved.y), max(0, panelSize.height - petSize.height))
        position = CGPoint(x: clampedX, y: clampedY)
        snapToNearestEdgeIfClose(panelSize: panelSize, petSize: petSize)
    }

    public func resetHome() {
        isDragging = false
        position = CGPoint(x: Self.defaultHomeX, y: 0)
        dockEdge = .bottom
        state = .cozy(.idle)
        stateElapsed = 0
        stateDuration = 18
    }

    private func canDockSide(atY y: CGFloat, maxY: CGFloat) -> Bool {
        y >= Self.bottomCornerExclusion && (maxY - y) >= Self.topCornerExclusion
    }

    private func updateEdgePosePreview(panelSize: CGSize, petSize: CGSize) {
        let maxX = max(0, panelSize.width - petSize.width)
        let maxY = max(0, panelSize.height - petSize.height)
        let distBottom = position.y
        let distTop = max(0, maxY - position.y)
        let distLeft = position.x
        let distRight = max(0, maxX - position.x)

        if distBottom <= Self.snapThreshold {
            dockEdge = .bottom
            if !state.isClearing { state = .cozy(.idle) }
        } else if distTop <= Self.snapThreshold {
            dockEdge = .top
            state = .hanging
            edgeActive = true
        } else if canDockSide(atY: position.y, maxY: maxY), distLeft <= Self.snapThreshold {
            dockEdge = .left
            state = .peeking
            edgeActive = true
        } else if canDockSide(atY: position.y, maxY: maxY), distRight <= Self.snapThreshold {
            dockEdge = .right
            state = .peeking
            edgeActive = true
        } else {
            dockEdge = .floating
            if state == .hanging || state == .peeking { state = .cozy(.idle) }
        }
    }

    private func snapToNearestEdgeIfClose(panelSize: CGSize, petSize: CGSize) {
        let maxX = max(0, panelSize.width - petSize.width)
        let maxY = max(0, panelSize.height - petSize.height)
        let distBottom = position.y
        let distTop = max(0, maxY - position.y)
        let distLeft = position.x
        let distRight = max(0, maxX - position.x)

        // Bottom corners always prioritize sitting on the floor rather than side-peeking.
        if distBottom <= Self.snapThreshold {
            dockEdge = .bottom
            position.y = 0
            position.x = min(max(12, position.x), max(12, maxX - 12))
            enterRestStateForEdge()
            return
        }

        // Top edge / top corners always prioritize top-bar hanging.
        if distTop <= Self.snapThreshold {
            dockEdge = .top
            position.y = maxY
            position.x = min(max(12, position.x), max(12, maxX - 12))
            enterRestStateForEdge()
            return
        }

        // Left / right side-wall peeking ONLY triggers outside bottom/top corner zones.
        if canDockSide(atY: position.y, maxY: maxY) {
            if distLeft <= Self.snapThreshold && distLeft <= distRight {
                dockEdge = .left
                position.x = 0
                position.y = min(max(Self.bottomCornerExclusion, position.y), max(Self.bottomCornerExclusion, maxY - Self.topCornerExclusion))
                enterRestStateForEdge()
                return
            }
            if distRight <= Self.snapThreshold {
                dockEdge = .right
                position.x = maxX
                position.y = min(max(Self.bottomCornerExclusion, position.y), max(Self.bottomCornerExclusion, maxY - Self.topCornerExclusion))
                enterRestStateForEdge()
                return
            }
        }

        dockEdge = .floating
        enterRestStateForEdge()
    }

    private func enterRestStateForEdge() {
        stateElapsed = 0
        switch dockEdge {
        case .top:
            state = .hanging
            stateDuration = 60
            // Brief settle sway right upon grabbing the bar, then mostly calm stillness
            edgeActive = true
            edgePhaseElapsed = 0
            edgePhaseDuration = 2.0 + 1.2 * nextUnit()
            edgeMotionElapsed = 0
        case .left, .right:
            state = .peeking
            stateDuration = 60
            edgeActive = true
            edgePhaseElapsed = 0
            edgePhaseDuration = 1.8 + 1.2 * nextUnit()
            edgeMotionElapsed = 0
        case .bottom, .floating:
            state = .cozy(.idle)
            stateDuration = 16 + 14 * nextUnit()
        }
    }

    public func step(
        dt: TimeInterval,
        panelSize: CGSize,
        pack: PetPackManifest,
        onSweep: (CGFloat, CGFloat, CGFloat) -> Void = { _, _, _ in }
    ) -> PetSnapshot {
        let clampedDT = dt.isFinite ? min(0.125, max(0, dt)) : 0
        stateElapsed += clampedDT
        timeSinceLastPat = min(999, timeSinceLastPat + clampedDT)
        if timeSinceLastPat > Self.patStreakWindow {
            patStreak = 0
        }

        let petSize = pack.displaySize
        let minClearX: CGFloat = 14
        let maxClearX = max(minClearX, panelSize.width - petSize.width - 14)

        if !isDragging {
            switch state {
            case .cozy:
                if stateElapsed >= stateDuration {
                    pickNextCozyVignette(pack: pack, forceActivity: false)
                }
            case .hanging, .peeking:
                edgePhaseElapsed += clampedDT
                if edgeActive {
                    edgeMotionElapsed += clampedDT
                    if edgePhaseElapsed >= edgePhaseDuration {
                        // Return to calm stillness (~12–25s resting hold on frame 0)
                        edgeActive = false
                        edgePhaseElapsed = 0
                        edgePhaseDuration = 12 + 13 * nextUnit()
                        edgeMotionElapsed = 0
                    }
                } else {
                    if edgePhaseElapsed >= edgePhaseDuration {
                        // Brief lively sway/kick/wave burst (~3–5s)
                        edgeActive = true
                        edgePhaseElapsed = 0
                        edgePhaseDuration = 3.0 + 2.2 * nextUnit()
                        edgeMotionElapsed = 0
                    }
                }
            case .patHappy:
                if stateElapsed >= stateDuration {
                    enterRestStateForEdge()
                }
            case .clearingRight:
                position.y = 0
                position.x += CGFloat(clampedDT) * Self.runSpeed
                onSweep(position.x + petSize.width * 0.72, petSize.width * 0.54, 1)
                if position.x >= maxClearX {
                    position.x = maxClearX
                    clearSweptRight = true
                    state = .clearingLeft
                    stateElapsed = 0
                } else if clearSweptLeft && position.x >= clearAnchorX {
                    position.x = clearAnchorX
                    state = .clearDoneHappy
                    stateElapsed = 0
                    stateDuration = 2.0
                }
            case .clearingLeft:
                position.y = 0
                position.x -= CGFloat(clampedDT) * Self.runSpeed
                onSweep(position.x + petSize.width * 0.28, petSize.width * 0.54, -1)
                if position.x <= minClearX {
                    position.x = minClearX
                    clearSweptLeft = true
                    if clearAnchorX <= minClearX + 4 {
                        state = .clearDoneHappy
                        stateElapsed = 0
                        stateDuration = 2.0
                    } else {
                        state = .clearingRight
                        stateElapsed = 0
                    }
                } else if clearSweptRight && clearSweptLeft && position.x <= clearAnchorX {
                    position.x = clearAnchorX
                    state = .clearDoneHappy
                    stateElapsed = 0
                    stateDuration = 2.0
                }
            case .clearDoneHappy:
                position.y = 0
                if stateElapsed >= stateDuration {
                    state = .cozy(.idle)
                    stateElapsed = 0
                    stateDuration = 20 + 18 * nextUnit()
                }
            }
        }

        let kind = state.animationKind
        let spec = pack.animation(for: kind)
        let frameIndex: Int
        if state == .hanging {
            if edgeActive {
                frameIndex = Int(floor(edgeMotionElapsed * min(spec.fps, 4.5))) % max(1, spec.frames)
            } else if spec.frames > 1 {
                // Gentle organic breathing micro-motion so top-hanging feels alive rather than frozen:
                // rests softly on frame 0 with a brief relaxed sway into frame 1 every ~4.5s.
                let cycle = edgePhaseElapsed.truncatingRemainder(dividingBy: 4.6)
                frameIndex = (cycle >= 3.2 && cycle < 4.2) ? 1 : 0
            } else {
                frameIndex = 0
            }
        } else if state == .peeking {
            if edgeActive {
                frameIndex = Int(floor(edgeMotionElapsed * min(spec.fps, 4.5))) % max(1, spec.frames)
            } else {
                // Calm side-ledge rest on frame 0
                frameIndex = 0
            }
        } else {
            frameIndex = Int(floor(stateElapsed * spec.fps)) % max(1, spec.frames)
        }

        let hasDedicatedLeft = pack.animations[.clearLeft] != nil
        let facingLeft: Bool
        if state == .clearingLeft {
            facingLeft = hasDedicatedLeft ? false : !pack.facingLeftByDefault
        } else if dockEdge == .right {
            // Side peek artwork faces right (anchored to left edge); flip when docked to right edge!
            facingLeft = !pack.facingLeftByDefault
        } else {
            facingLeft = pack.facingLeftByDefault
        }

        return PetSnapshot(
            state: state,
            dockEdge: dockEdge,
            animationKind: kind,
            frameIndex: frameIndex,
            position: position,
            facingLeft: facingLeft,
            isClearing: state.isClearing,
            canClearSnow: canClearSnow,
            isEdgeActive: edgeActive,
            lastReaction: lastReaction
        )
    }

    private func pickNextCozyVignette(pack: PetPackManifest, forceActivity: Bool) {
        stateElapsed = 0
        let pool = pack.availableCozyVignettes
        guard !pool.isEmpty else {
            state = .cozy(.idle)
            stateDuration = 30
            return
        }

        // After sleeping, naturally transition into a cozy stretch if available!
        if !forceActivity, state == .cozy(.sleep), pool.contains(.stretch) {
            lastVignette = .stretch
            state = .cozy(.stretch)
            stateDuration = 10 + 6 * nextUnit()
            return
        }

        // Occasionally rest in calm idle between long vignettes.
        if !forceActivity, case .cozy(let current) = state, current != .idle, nextUnit() < 0.45 {
            state = .cozy(.idle)
            stateDuration = 18 + 18 * nextUnit()
            return
        }

        let candidates = pool.count > 1 ? pool.filter { $0 != lastVignette } : pool
        let idx = min(candidates.count - 1, Int(nextUnit() * Double(candidates.count)))
        let chosen = candidates[idx]
        lastVignette = chosen
        state = .cozy(chosen)

        // Long, restful durations so the companion feels calm and lived-in (20s to 100s).
        switch chosen {
        case .read:    stateDuration = 45 + 45 * nextUnit()
        case .sleep:   stateDuration = 50 + 50 * nextUnit()
        case .rice:    stateDuration = 35 + 30 * nextUnit()
        case .tea:     stateDuration = 35 + 30 * nextUnit()
        case .puff:    stateDuration = 22 + 16 * nextUnit()
        case .stretch: stateDuration = 10 + 6 * nextUnit()
        default:       stateDuration = 25 + 20 * nextUnit()
        }
    }
}
