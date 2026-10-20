import CoreGraphics
import Foundation

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - TrackpadSurfaceSize
// ─────────────────────────────────────────────────────────────────────────────

struct TrackpadSurfaceSize: Equatable {
    var width: Double   // mm
    var height: Double  // mm

    /// Used only when the device will not report its own dimensions.
    static let `default` = TrackpadSurfaceSize(width: 157.8, height: 97.8)

    /// The real sensor size, straight from the device.
    ///
    /// Every edge setting is in millimetres so that the same number feels the same on
    /// any trackpad. Assuming a nominal size makes that a lie on any machine whose
    /// trackpad differs: a 6 mm margin quietly becomes 5 mm on a smaller pad, and the
    /// two axes scale by different amounts, so the setting means something different
    /// on the vertical edges than on the horizontal ones.
    /// Returns nil when the device will not answer, so callers can tell a real
    /// measurement from a fallback. A measured size that happens to equal the nominal
    /// one is otherwise indistinguishable from a failed query — which is exactly the
    /// false "device would not report" the diagnostics first printed on hardware where
    /// the query was working perfectly.
    static func measuredOrNil() -> TrackpadSurfaceSize? {
        var width = 0.0
        var height = 0.0
        guard GLDTGetSurfaceDimensions(&width, &height), width > 0, height > 0 else {
            return nil
        }
        return TrackpadSurfaceSize(width: width, height: height)
    }

    static func measured() -> TrackpadSurfaceSize { measuredOrNil() ?? .default }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - EdgeGestureEngine
//
// Detects 1-finger edge scrubs along Top, Bottom, Left, and Right edges.
// Uses TickAccumulator to quantize continuous finger travel into rate-limited,
// velocity-smoothed ticks driving native OSD bezels or App Switcher.
//
// Continuous actions (scrolling) are the exception: they read finger travel
// directly, bypassing the quantizer, and hold pointer suppression for the
// duration so the cursor stays put while the content moves.
// ─────────────────────────────────────────────────────────────────────────────

final class EdgeGestureEngine {

    struct Configuration {
        var isEnabled: Bool = true
        var topAction: EdgeAction = .none
        var bottomAction: EdgeAction = .none
        var leftAction: EdgeAction = .brightness
        var rightAction: EdgeAction = .volume
        var splitTop: Bool = false
        var splitBottom: Bool = false
        var splitLeft: Bool = false
        var splitRight: Bool = false
        var topSecondaryAction: EdgeAction = .none
        var bottomSecondaryAction: EdgeAction = .none
        var leftSecondaryAction: EdgeAction = .none
        var rightSecondaryAction: EdgeAction = .none
        var marginMm: Double = 12.0
        var activationTravelMm: Double = 4.0

        /// Fraction of each axis the TrackPoint's corner zone claims, or 0 when
        /// TrackPoint is not corner-activated. Edge gestures keep clear of it so the
        /// two features can't both lay claim to the same touch.
        var trackPointCornerZone: Double = 0
    }

    private struct ActiveGesture {
        let touchId: Int32
        let edge: TrackpadPhysicalEdge
        let action: EdgeAction
        let startPosition: CGPoint
        var lastPosition: CGPoint
        var isSwiping: Bool
        let accumulator: TickAccumulator
        var switcherSession: EdgeAppSwitcherSession?

        /// Where the cursor sat when the finger landed, so the drift it picks up
        /// before the gesture is recognised can be undone on commit.
        let cursorOrigin: CGPoint?
    }

    // MARK: - Activation tuning

    /// Extra inward room a gesture keeps once it has engaged.
    private static let postCommitSlackMm = 12.0

    var config: Configuration
    var surfaceSize: TrackpadSurfaceSize = .default

    /// Touch identifiers that originated away from an edge.
    private var nonEdgeTouchIds: Set<Int32> = []

    private var activeGesture: ActiveGesture?

    /// Currently active edge being scrubbed (observed by preferences diagram).
    private(set) var activeEdge: TrackpadPhysicalEdge?

    /// Whether this engine currently holds pointer suppression for an edge touch.
    private(set) var isSuppressingPointer = false

    /// Whether a gesture has passed the activation travel gate and is driving its action.
    var hasCommittedGesture: Bool { activeGesture?.isSwiping == true }

    init(config: Configuration = Configuration()) {
        self.config = config
    }

    func reset() {
        endPointerSuppression()
        if let current = activeGesture, current.isSwiping, current.action == .appSwitcher {
            current.switcherSession?.cancel()
        }
        activeGesture = nil
        activeEdge = nil
    }

    // MARK: - Frame ingestion

    func consume(touch: GLDTouchPoint?, contacts: Int, timestamp: TimeInterval) {
        guard config.isEnabled else {
            if activeGesture != nil { reset() }
            nonEdgeTouchIds.removeAll(keepingCapacity: true)
            return
        }

        // Edge controls strictly require exactly 1 contact.
        // 2 contacts is scroll/pinch, 3+ contacts is Glide gesture.
        guard contacts == 1, let touch else {
            if let current = activeGesture {
                if current.isSwiping && current.action == .appSwitcher {
                    current.switcherSession?.commit()
                }
                reset()
            }
            nonEdgeTouchIds.removeAll(keepingCapacity: true)
            return
        }

        if nonEdgeTouchIds.contains(touch.identifier) {
            return
        }

        let currentPos = CGPoint(x: CGFloat(touch.x), y: CGFloat(touch.y))

        if let current = activeGesture, current.touchId == touch.identifier {
            advance(current: current, touch: touch, currentPos: currentPos, timestamp: timestamp)
        } else {
            if activeGesture != nil { reset() }
            beginIfNeeded(touch: touch, currentPos: currentPos, timestamp: timestamp)
        }
    }

    /// The active margin for edge detection and pointer suppression, directly driven by settings.
    private var effectiveMargin: Double { max(config.marginMm, 6.0) }

    // MARK: - Gesture Lifecycle

    private func beginIfNeeded(touch: GLDTouchPoint, currentPos: CGPoint, timestamp: TimeInterval) {
        // Touch must land within the edge margin
        let margin = effectiveMargin
        guard let (edge, action) = detectEdge(for: currentPos, depth: margin),
              action != .none else {
            // Only disqualify if the touch originated deep inside the pad away from any active edge
            if minDistanceToAnyActiveEdge(currentPos) > margin + 6.0 {
                nonEdgeTouchIds.insert(touch.identifier)
            }
            return
        }

        let tickConfig = makeTickConfiguration(for: action)
        let accumulator = TickAccumulator(configuration: tickConfig)

        let origin = CGEvent(source: nil)?.location
        activeGesture = ActiveGesture(
            touchId: touch.identifier,
            edge: edge,
            action: action,
            startPosition: currentPos,
            lastPosition: currentPos,
            isSwiping: false,
            accumulator: accumulator,
            switcherSession: nil,
            cursorOrigin: origin
        )
        activeEdge = edge

        // Freeze the pointer the moment the finger lands in the edge zone!
        beginPointerSuppression(at: origin)
    }

    private func advance(current: ActiveGesture, touch: GLDTouchPoint, currentPos: CGPoint, timestamp: TimeInterval) {
        // Keep mouse suppressed while finger is in or near the edge strip.
        // If the finger moves deep inward into the trackpad (> margin + slack),
        // release suppression and return control to normal cursor navigation.
        let allowedDepth = effectiveMargin + Self.postCommitSlackMm
        guard isWithinEdge(currentPos, edge: current.edge, depth: allowedDepth) else {
            if current.isSwiping && current.action == .appSwitcher {
                current.switcherSession?.commit()
            }
            nonEdgeTouchIds.insert(touch.identifier)
            reset()
            return
        }

        // Measure travel along the edge and across the edge
        let alongAxisMm: Double
        let perpAxisMm: Double
        let travelMm: Double

        if current.edge.isHorizontal {
            alongAxisMm = Double(currentPos.x - current.startPosition.x) * surfaceSize.width
            perpAxisMm = Double(currentPos.y - current.startPosition.y) * surfaceSize.height
            travelMm = Double(currentPos.x - current.lastPosition.x) * surfaceSize.width
        } else {
            alongAxisMm = Double(currentPos.y - current.startPosition.y) * surfaceSize.height
            perpAxisMm = Double(currentPos.x - current.startPosition.x) * surfaceSize.width
            travelMm = Double(currentPos.y - current.lastPosition.y) * surfaceSize.height
        }

        var updated = current
        updated.lastPosition = currentPos

        // While pointer suppression is active, keep the cursor locked at its origin.
        if isSuppressingPointer, let origin = updated.cursorOrigin {
            CGWarpMouseCursorPosition(origin)
        }

        // Activation gate: require travel along the edge before firing action ticks
        if !updated.isSwiping {
            // A perpendicular inward movement into the trackpad before committing is cursor motion
            if abs(perpAxisMm) > 3.0 && abs(perpAxisMm) > 1.5 * abs(alongAxisMm) {
                nonEdgeTouchIds.insert(touch.identifier)
                reset()
                return
            }

            let travelledFarEnough = abs(alongAxisMm) >= config.activationTravelMm
            let travelledStraightEnough = abs(alongAxisMm) >= 2.0 * abs(perpAxisMm)
            let withinPerpTolerance = abs(perpAxisMm) <= 3.5

            guard travelledFarEnough && travelledStraightEnough && withinPerpTolerance else {
                activeGesture = updated
                return
            }

            updated.isSwiping = true

            if let origin = updated.cursorOrigin {
                CGWarpMouseCursorPosition(origin)
            }

            if updated.action == .appSwitcher && updated.switcherSession == nil {
                let switcher = EdgeAppSwitcherSession()
                let movingForward = alongAxisMm > 0
                if switcher.begin(movingForward: movingForward) {
                    updated.switcherSession = switcher
                }
            }
            if updated.action == .scroll {
                EdgeScrollSession.shared.begin(pointsPerMm: Settings.shared.edgeControls.scrollSpeed)
            }
        }

        guard abs(travelMm) > 0.0001 else {
            activeGesture = updated
            return
        }

        // Continuous actions map travel straight onto output
        if updated.action.isContinuous {
            feedScroll(travelMm: travelMm)
            activeGesture = updated
            return
        }

        let outcome = updated.accumulator.consume(
            delta: travelMm,
            timestamp: timestamp,
            phase: .active
        )

        if outcome.count > 0 {
            let isPositive = travelMm > 0
            for _ in 0..<outcome.count {
                dispatchAction(updated.action, directionPositive: isPositive, session: updated.switcherSession)
            }
            if updated.action.wantsHapticTicks {
                HapticEngine.shared.play(outcome.isAttenuated ? .softTick : .tap)
            }
        }

        activeGesture = updated
    }

    // MARK: - Pointer Suppression

    private func beginPointerSuppression(at origin: CGPoint? = nil) {
        guard !isSuppressingPointer else { return }
        isSuppressingPointer = true
        let lockPos = origin ?? CGEvent(source: nil)?.location
        if let lockPos {
            CGWarpMouseCursorPosition(lockPos)
        }
        if let manager = GestureEngine.shared.inputManager {
            if let lockPos {
                manager.lockedCursorPosition = lockPos
            }
            manager.setPointerSuppression(true, owner: .edgeControls)
        } else {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
        }
        AppLogger.debug("[Edge] pointer suppressed on \(activeEdge?.rawValue ?? "?")")
    }

    private func endPointerSuppression() {
        guard isSuppressingPointer else { return }
        isSuppressingPointer = false
        if let manager = GestureEngine.shared.inputManager {
            manager.setPointerSuppression(false, owner: .edgeControls)
        } else {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        }
        EdgeScrollSession.shared.end(momentum: Settings.shared.edgeControls.scrollMomentum)
        AppLogger.debug("[Edge] pointer suppression released")
    }

    /// Vertical scroll points for one frame of travel along an edge.
    ///
    /// Every edge scrolls vertically, including the top and bottom. A horizontal
    /// rim reads as a forward/back strip rather than a horizontal scrollbar, and
    /// vertical is what people actually want to scroll, so `travelMm` is measured
    /// along whichever edge is in use and always drives the vertical axis.
    ///
    /// Direction matches the system's natural scrolling: sliding up a side edge —
    /// or right along a top or bottom edge — moves *forward* through the document,
    /// the way content follows your fingers on a two-finger scroll. `invertScroll`
    /// flips it to the scrollbar convention for anyone who prefers that.
    ///
    /// Pure and returned rather than posted so the sign convention — easy to get
    /// backwards across two coordinate spaces — can be checked by the
    /// `--test-edge-controls` suite without emitting real events.
    static func scrollPoints(travelMm: Double, settings: EdgeControlsSettings) -> Double {
        let direction = settings.invertScroll ? -1.0 : 1.0
        // ScrollDriver's +vertical goes toward the *start* of the document, so
        // moving forward through it is negative.
        return -travelMm * settings.scrollSpeed * direction
    }

    private func feedScroll(travelMm: Double) {
        let points = Self.scrollPoints(travelMm: travelMm, settings: Settings.shared.edgeControls)
        EdgeScrollSession.shared.addTravel(points: points)
    }

    // MARK: - Action Dispatch

    private func dispatchAction(_ action: EdgeAction, directionPositive: Bool, session: EdgeAppSwitcherSession?) {
        switch action {
        case .none:
            break
        case .scroll:
            // Continuous: applied in `advance` without passing through ticks.
            break
        case .volume:
            SystemActions.sendMediaKey(directionPositive ? .volumeUp : .volumeDown)
        case .brightness:
            SystemActions.sendMediaKey(directionPositive ? .brightnessUp : .brightnessDown)
        case .keyboardBacklight:
            SystemActions.sendMediaKey(directionPositive ? .illuminationUp : .illuminationDown)
        case .appSwitcher:
            session?.step(forward: directionPositive)
        case .microphone:
            let mic = AudioDeviceVolume.defaultInput()
            if let current = mic.read() {
                let next = current + (directionPositive ? (1.0 / 16.0) : -(1.0 / 16.0))
                mic.write(next)
            }
        case .nightShift:
            NightShiftAdapter.shared.adjust(deltaSteps: directionPositive ? 1.0 : -1.0)
        }
    }

    // MARK: - Geometry & Edge Detection

    /// Returns the action assigned to an edge at a specific point, accounting for half-half splitting.
    func actionForEdge(_ edge: TrackpadPhysicalEdge, at point: CGPoint) -> EdgeAction {
        switch edge {
        case .top:
            if config.splitTop {
                return point.x < 0.5 ? config.topAction : config.topSecondaryAction
            }
            return config.topAction
        case .bottom:
            if config.splitBottom {
                return point.x < 0.5 ? config.bottomAction : config.bottomSecondaryAction
            }
            return config.bottomAction
        case .left:
            if config.splitLeft {
                return point.y >= 0.5 ? config.leftAction : config.leftSecondaryAction
            }
            return config.leftAction
        case .right:
            if config.splitRight {
                return point.y >= 0.5 ? config.rightAction : config.rightSecondaryAction
            }
            return config.rightAction
        }
    }

    /// Picks the edge a touch belongs to, or nil if it belongs to none.
    ///
    /// Corners are where the trouble is: with any meaningful margin the four zones
    /// overlap there, "which edge is this?" has no right answer, and it is also where
    /// the TrackPoint's corner activation lives. So corners are refused outright, and
    /// because the exclusion is never shallower than the margin that alone guarantees
    /// at most one edge can qualify. Picking the nearest is then just a deterministic
    /// tie-break rather than the thing doing the work.
    private func detectEdge(for point: CGPoint, depth: Double) -> (TrackpadPhysicalEdge, EdgeAction)? {
        let edgesToCheck: [TrackpadPhysicalEdge] = [.top, .bottom, .left, .right]

        var best: (edge: TrackpadPhysicalEdge, action: EdgeAction, distance: Double)?
        for edge in edgesToCheck {
            let action = actionForEdge(edge, at: point)
            guard action != .none else { continue }
            let distance = distanceToEdgeMm(point, edge: edge)
            guard distance <= depth else { continue }
            guard distanceFromEdgeEndsMm(point, edge: edge) >= cornerExclusionMm(for: edge, depth: depth)
            else { continue }
            if best == nil || distance < best!.distance {
                best = (edge, action, distance)
            }
        }
        guard let best else { return nil }
        return (best.edge, best.action)
    }

    /// How far a gesture must start from either end of an edge.
    ///
    /// The floor is `depth` itself, which is what makes the edge zones provably
    /// disjoint: a point within `depth` of one edge and at least `depth` from that
    /// edge's ends cannot also be within `depth` of a perpendicular edge. On top of
    /// that sits an absolute minimum, and the TrackPoint's corner reach along this
    /// edge's own axis when corner activation is in use.
    private func cornerExclusionMm(for edge: TrackpadPhysicalEdge, depth: Double) -> Double {
        let alongLength = edge.isHorizontal ? surfaceSize.width : surfaceSize.height
        var exclusion = min(depth, 8.0)
        if config.trackPointCornerZone > 0 {
            exclusion = max(exclusion, config.trackPointCornerZone * alongLength)
        }
        return min(exclusion, alongLength * 0.25)
    }

    /// Finds the distance from a point to the nearest configured active edge in millimetres.
    private func minDistanceToAnyActiveEdge(_ point: CGPoint) -> Double {
        let edgesToCheck: [TrackpadPhysicalEdge] = [.top, .bottom, .left, .right]
        var minDist = Double.infinity
        for edge in edgesToCheck {
            let action = actionForEdge(edge, at: point)
            guard action != .none else { continue }
            let dist = distanceToEdgeMm(point, edge: edge)
            if dist < minDist { minDist = dist }
        }
        return minDist
    }

    /// Inward distance from `edge`, in millimetres.
    private func distanceToEdgeMm(_ point: CGPoint, edge: TrackpadPhysicalEdge) -> Double {
        switch edge {
        case .left:   return Double(point.x) * surfaceSize.width
        case .right:  return (1.0 - Double(point.x)) * surfaceSize.width
        case .bottom: return Double(point.y) * surfaceSize.height
        case .top:    return (1.0 - Double(point.y)) * surfaceSize.height
        }
    }

    /// Distance to the nearer end of `edge`, measured along it.
    private func distanceFromEdgeEndsMm(_ point: CGPoint, edge: TrackpadPhysicalEdge) -> Double {
        if edge.isHorizontal {
            let x = Double(point.x) * surfaceSize.width
            return min(x, surfaceSize.width - x)
        }
        let y = Double(point.y) * surfaceSize.height
        return min(y, surfaceSize.height - y)
    }

    /// Whether a point is still close enough to `edge` to keep a gesture alive.
    /// Deliberately has no corner rule: sliding along an edge *into* a corner is a
    /// normal way to finish a scrub, and cancelling there would feel arbitrary.
    private func isWithinEdge(_ point: CGPoint, edge: TrackpadPhysicalEdge, depth: Double) -> Bool {
        distanceToEdgeMm(point, edge: edge) <= depth
    }

    private func makeTickConfiguration(for action: EdgeAction) -> TickConfiguration {
        var cfg = TickConfiguration.default
        switch action {
        case .volume, .brightness, .keyboardBacklight, .microphone:
            // ~70mm travel for 16 notches => ~4.375mm per tick
            cfg.stepSize = 4.5
            cfg.maximumTickRate = 24.0
            cfg.attenuationVelocity = 160.0
        case .appSwitcher:
            // ~12mm travel per app step for distinct, controllable scrubbing
            cfg.stepSize = 12.0
            cfg.maximumTickRate = 12.0
            cfg.attenuationVelocity = 200.0
        case .nightShift:
            cfg.stepSize = 6.0
            cfg.maximumTickRate = 20.0
            cfg.attenuationVelocity = 160.0
        case .none, .scroll:
            // Continuous or inert: the accumulator is built but never consulted.
            break
        }
        return cfg
    }
}
