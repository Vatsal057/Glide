import Cocoa

// ─────────────────────────────────────────────
// MARK: - TrackPointSample
// ─────────────────────────────────────────────

/// One contact, reduced to what the stick cares about. Built on the multitouch
/// thread, consumed on the main thread.
struct TrackPointSample {
    let id: Int32
    let x: Float
    let y: Float

    init(_ touch: GLDTouchPoint) {
        id = touch.identifier
        x = touch.x
        y = touch.y
    }
}

// ─────────────────────────────────────────────
// MARK: - TrackPointController
// ─────────────────────────────────────────────

/// Turns a corner of the trackpad into a pointing stick.
///
/// A trackpad is absolute: finger position maps to cursor position, so range is
/// capped by the size of the pad. A TrackPoint is relative: displacement maps to
/// cursor *velocity*, so a fingertip-sized patch reaches the whole screen and
/// the finger never has to lift and reset.
///
/// Lifecycle, driven entirely by `ingest`:
///
///   idle ──lone contact in zone──▶ arming ──held still past delay──▶ engaged
///                                    │                                  │
///                                    ├──pushed too far first──▶ rejected┤
///                                    ▼                                  ▼
///                                   idle ◀────────contact lifted────────┘
///
/// `arming` exists so an ordinary cursor drag that happens to start in the
/// corner is left alone: commit to the corner and it becomes a stick, sweep out
/// of it and macOS keeps the touch. Native cursor tracking is only suppressed
/// once engaged, so a rejected touch never loses any movement.
///
/// `.doubleTapHold` puts two extra states in front of the same `arming` step, so
/// a lone finger merely resting on the pad never activates anything:
///
///   idle ──lone contact──▶ firstTapDown ──lifted quickly──▶ awaitingSecondTap
///                               │                                   │
///                     held long / moved / joined                    │
///                               ▼                        contact lands in time
///                        rejected or idle                           │
///                                                                   ▼
///                                                     arming ──▶ engaged
///
/// All methods run on the main thread.
final class TrackPointController {

    static let shared = TrackPointController()
    private init() {}

    private enum State {
        case idle
        /// Waiting out the activation delay. `anchor` is where the finger landed.
        case arming(id: Int32, anchor: CGPoint)
        /// Two-finger hold: waiting out the activation delay while both fingers rest still.
        case twoFingerArming(id1: Int32, id2: Int32, anchor1: CGPoint, anchor2: CGPoint)
        /// Two-finger hold: delay expired, fingers held still! Ready for one finger to lift to engage.
        case twoFingerArmed(id1: Int32, id2: Int32, anchor1: CGPoint, anchor2: CGPoint)
        /// Double-tap & hold: a lone contact is down and may turn out to be the
        /// first of the two taps. `landed` is when it arrived, so its duration can
        /// be measured on lift.
        case firstTapDown(id: Int32, anchor: CGPoint, landed: TimeInterval)
        /// Double-tap & hold: the first tap has lifted cleanly. A second contact
        /// landing inside `doubleTapWindow` starts the hold.
        case awaitingSecondTap(liftedAt: TimeInterval)
        /// This contact moved too far to be a stick; ignore it until it lifts.
        case rejected(id: Int32)
        case engaged(id: Int32, anchor: CGPoint, mode: TrackPointMode)

        /// The contact this feature is following, or -1. Published to the
        /// multitouch thread so frames keep arriving for it: without that the
        /// state machine would stop hearing about the finger it is waiting on.
        var trackedID: Int32 {
            switch self {
            case .idle:                        return -1
            case .arming(let id, _):           return id
            case .twoFingerArming:             return -1
            case .twoFingerArmed:              return -1
            case .firstTapDown(let id, _, _):  return id
            // Nothing is on the pad between the taps; the next contact will be a
            // fresh identifier, so there is nothing to follow.
            case .awaitingSecondTap:           return -1
            case .rejected(let id):            return id
            case .engaged(let id, _, _):       return id
            }
        }

        /// The contact TrackPoint owns right now, or -1. Only the engaged
        /// contact is muted from surface feel; arming / first-tap / rejected
        /// contacts are still ordinary touches and keep their texture.
        var engagedID: Int32 {
            switch self {
            case .engaged(let id, _, _): return id
            default:                    return -1
            }
        }
    }

    /// Normalized multitouch coordinates stretch the short axis: on a ~1.6:1 pad
    /// the same physical push reads 1.6× larger vertically. Scaling y by the
    /// inverse makes a push feel like the same push in every direction.
    private static let verticalScale = 0.625
    private static let tickInterval = 1.0 / 120.0
    /// Ceiling on a single integration step, so a stalled main thread can't
    /// discharge its whole backlog into one cursor jump.
    private static let maxStep = 0.05

    /// Longest a contact may stay down and still read as the first *tap* of a
    /// double tap. Anything longer is someone resting or dragging, and is left to
    /// macOS rather than becoming the opening half of an activation.
    private static let tapMaxDuration: TimeInterval = 0.30
    /// Travel allowed during that first tap. Looser than `activationMovement`,
    /// which governs a deliberate motionless hold — a quick tap rolls the
    /// fingertip a little and shouldn't be punished for it.
    private static let tapMaxMovement: CGFloat = 0.03

    /// Kept in lockstep with the multitouch thread's view of what to follow, so
    /// the two can't drift apart on any path out of a session.
    private var state: State = .idle {
        didSet {
            // A trailing anchor rewrites `state` on most frames; only the contact
            // being followed needs publishing, and that rarely changes.
            // Publish the ENGAGED id (not trackedID): arming / first-tap /
            // rejected contacts are still ordinary touches and must keep
            // their surface texture. Only an engaged stick owns its contact.
            let engaged = state.engagedID
            if engaged != oldValue.engagedID { TouchTracker.trackPointAnchoredID = engaged }
        }
    }
    private var lastSample: TrackPointSample?
    private var offset: CGPoint = .zero
    /// Time-filtered view of `offset`, and what actually drives the cursor. Kept
    /// separate so the raw push stays available for the dead-zone re-arm check.
    private var smoothedOffset: CGPoint = .zero
    private var armTimer: DispatchWorkItem?
    /// Expires `awaitingSecondTap`. With nothing on the pad no frames arrive, so
    /// the way back to idle has to be driven by the clock.
    private var tapGapTimer: DispatchWorkItem?
    private var driveTimer: DispatchSourceTimer?
    private var lastTick: TimeInterval = 0

    var isEngaged: Bool {
        if case .engaged = state { return true }
        return false
    }

    /// One finger drives the pointer; a second resting finger turns the stick into
    /// a scroller, the way a TrackPoint's middle button does. Three or more is a
    /// gesture and never reaches here.
    private func mode(forContacts contacts: Int) -> TrackPointMode {
        contacts >= 2 && Settings.shared.trackPoint.scrollEnabled ? .scroll : .pointer
    }

    // MARK: - Settings

    /// Publishes the zone and mode to the multitouch thread and opens or closes the
    /// contact frame path in the C bridge. Call after any settings change
    /// and on engine start.
    func applySettings() {
        let settings = Settings.shared.trackPoint
        TouchTracker.updateTrackPointCache(enabled: settings.enabled,
                                           mode: settings.activationMode,
                                           zone: settings.zone,
                                           reach: settings.zoneSize)
        // Gesture rules all need three fingers; stick and edge controls need one or two.
        // Coordinate forwarding window so neither feature overrides the other.
        MultitouchBridge.shared.updateMinimumContactCount()
        if !settings.enabled { reset() }
    }

    /// Drops any session and returns the cursor to macOS.
    func reset() {
        cancelArmTimer()
        cancelTapGapTimer()
        if isEngaged { releaseControl(playHaptic: false) }
        state = .idle
        lastSample = nil
        offset = .zero
    }

    // MARK: - Touch input

    /// - Parameters:
    ///   - candidate: a lone contact eligible to start a single-finger session.
    ///   - tracked: the contact currently driving an engaged session, if still present.
    ///   - sample1: first active contact sample, if any.
    ///   - sample2: second active contact sample, if any.
    ///   - contacts: total active contacts this frame.
    func ingest(candidate: TrackPointSample?,
                tracked: TrackPointSample?,
                sample1: TrackPointSample?,
                sample2: TrackPointSample?,
                contacts: Int) {
        guard Settings.shared.trackPoint.enabled else {
            reset()
            return
        }
        if let sample = tracked ?? candidate { lastSample = sample }

        switch state {
        case .engaged(let id, let anchor, let activeMode):
            if contacts >= 3 {
                // Three fingers down is a gesture, not a stick. Hand the frame
                // back rather than steer the cursor through someone's swipe.
                // The contact stays rejected until it lifts, so releasing the
                // gesture doesn't silently re-engage under their fingers.
                releaseControl(playHaptic: false)
                state = .rejected(id: id)
                offset = .zero
            } else if let tracked, tracked.id == id {
                let wanted = mode(forContacts: contacts)
                if wanted != activeMode {
                    switchMode(to: wanted, at: tracked, id: id)
                } else {
                    updateOffset(from: tracked, anchor: anchor, id: id, mode: activeMode)
                }
            } else if contacts == 2, let s1 = sample1, let s2 = sample2, (s1.id == id || s2.id == id) {
                let matched = s1.id == id ? s1 : s2
                let wanted = mode(forContacts: contacts)
                if wanted != activeMode {
                    switchMode(to: wanted, at: matched, id: id)
                } else {
                    updateOffset(from: matched, anchor: anchor, id: id, mode: activeMode)
                }
            } else if let candidate {
                // The driving contact dropped out of the multitouch state and
                // came back under a fresh identifier (fingers that barely move
                // do this). Re-anchor instead of letting a stale offset fling
                // the cursor, and keep the session alive.
                reanchor(to: candidate)
            } else if contacts == 1, let s1 = sample1, Settings.shared.trackPoint.activationMode != .cornerZone {
                // In anywhere modes, re-anchor to the lone contact if the identifier dropped
                reanchor(to: s1)
            } else {
                releaseControl(playHaptic: true)
                state = .idle
                offset = .zero
            }

        case .twoFingerArming(let id1, let id2, let a1, let a2):
            guard contacts == 2, let s1 = sample1, let s2 = sample2 else {
                cancelArmTimer()
                state = contacts > 0 ? .rejected(id: -1) : .idle
                return
            }
            let match1 = (s1.id == id1) ? s1 : ((s2.id == id1) ? s2 : nil)
            let match2 = (s2.id == id2) ? s2 : ((s1.id == id2) ? s1 : nil)
            guard let m1 = match1, let m2 = match2 else {
                cancelArmTimer()
                state = .rejected(id: -1)
                return
            }
            let dx1 = CGFloat(m1.x) - a1.x
            let dy1 = CGFloat(m1.y) - a1.y
            let dist1 = (dx1 * dx1 + dy1 * dy1).squareRoot()
            let dx2 = CGFloat(m2.x) - a2.x
            let dy2 = CGFloat(m2.y) - a2.y
            let dist2 = (dx2 * dx2 + dy2 * dy2).squareRoot()
            let limit = CGFloat(Settings.shared.trackPoint.activationMovement)
            if dist1 > limit || dist2 > limit {
                // Moving before delay expired: normal 2-finger scroll/gesture. Reject.
                cancelArmTimer()
                state = .rejected(id: -1)
            }

        case .twoFingerArmed(_, _, let a1, let a2):
            if contacts == 1, let remaining = sample1 {
                // One finger lifted! Engage the remaining finger as the pointing stick!
                engage(with: remaining)
            } else if contacts == 0 {
                state = .idle
            } else if contacts == 2, let s1 = sample1, let s2 = sample2 {
                // Still 2 fingers resting. If pushed beyond limit, user chose to scroll instead.
                let dx1 = CGFloat(s1.x) - a1.x, dy1 = CGFloat(s1.y) - a1.y
                let dist1 = (dx1 * dx1 + dy1 * dy1).squareRoot()
                let dx2 = CGFloat(s2.x) - a2.x, dy2 = CGFloat(s2.y) - a2.y
                let dist2 = (dx2 * dx2 + dy2 * dy2).squareRoot()
                let limit = CGFloat(Settings.shared.trackPoint.activationMovement * 2.0)
                if dist1 > limit || dist2 > limit {
                    state = .rejected(id: -1)
                }
            } else if contacts >= 3 {
                state = .rejected(id: -1)
            }

        case .arming(let id, let anchor):
            guard let candidate else {
                cancelArmTimer()
                state = contacts > 0 ? .rejected(id: id) : .idle
                return
            }
            guard candidate.id == id else {
                arm(candidate)
                return
            }
            let dx = CGFloat(candidate.x) - anchor.x
            let dy = CGFloat(candidate.y) - anchor.y
            let travelled = (dx * dx + dy * dy).squareRoot()
            if travelled > CGFloat(Settings.shared.trackPoint.activationMovement) {
                // Moving before committing means this is a normal swipe or drag.
                cancelArmTimer()
                state = .rejected(id: id)
            }

        case .firstTapDown(let id, let anchor, let landed):
            if contacts == 0 {
                // The tap is over. Only a brief, near-motionless contact counts as
                // the opening half; a long press or a drag is someone using the
                // trackpad normally, and gets no window.
                let held = ProcessInfo.processInfo.systemUptime - landed
                if held <= Self.tapMaxDuration {
                    awaitSecondTap()
                } else {
                    state = .idle
                }
                return
            }
            guard contacts == 1, let candidate else {
                // A second finger joined, so this is a scroll or a gesture.
                state = .rejected(id: id)
                return
            }
            guard candidate.id == id else {
                // Identifier churn on a barely-moving contact. Same tap, new name:
                // adopt it without restarting the clock.
                state = .firstTapDown(id: candidate.id, anchor: anchor, landed: landed)
                return
            }
            let dx = CGFloat(candidate.x) - anchor.x
            let dy = CGFloat(candidate.y) - anchor.y
            if (dx * dx + dy * dy).squareRoot() > Self.tapMaxMovement {
                state = .rejected(id: id)
            }

        case .awaitingSecondTap(let liftedAt):
            guard contacts > 0 else { return }
            guard contacts == 1, let candidate else {
                cancelTapGapTimer()
                state = .rejected(id: -1)
                return
            }
            if ProcessInfo.processInfo.systemUptime - liftedAt <= Settings.shared.trackPoint.doubleTapWindow {
                // Second tap landed in time. Holding it still now engages, and
                // pushing off early hands the touch back to macOS — the same
                // contract every other hold mode honours.
                arm(candidate)
            } else {
                // The timer that would have expired this hasn't run yet.
                beginFirstTap(candidate)
            }

        case .rejected(let id):
            if contacts == 0 {
                state = .idle
            } else if let candidate, candidate.id != id {
                beginSingleFingerSession(candidate)
            }

        case .idle:
            guard contacts > 0 else { return }
            let mode = Settings.shared.trackPoint.activationMode
            switch mode {
            case .twoFingerHold:
                if contacts == 2, let s1 = sample1, let s2 = sample2 {
                    armTwoFinger(s1, s2)
                }
            case .cornerZone, .anywhere, .doubleTapHold:
                if let candidate {
                    beginSingleFingerSession(candidate)
                }
            }
        }
    }

    /// Engine shutdown, sleep, or the feature being switched off.
    func engineWillStop() { reset() }

    // MARK: - State transitions

    private func armTwoFinger(_ s1: TrackPointSample, _ s2: TrackPointSample) {
        cancelArmTimer()
        let a1 = CGPoint(x: CGFloat(s1.x), y: CGFloat(s1.y))
        let a2 = CGPoint(x: CGFloat(s2.x), y: CGFloat(s2.y))
        state = .twoFingerArming(id1: s1.id, id2: s2.id, anchor1: a1, anchor2: a2)
        offset = .zero

        let delay = Settings.shared.trackPoint.activationDelay
        let work = DispatchWorkItem { [weak self] in self?.armTwoFingerReady(id1: s1.id, id2: s2.id) }
        armTimer = work
        if delay <= 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func armTwoFingerReady(id1: Int32, id2: Int32) {
        guard case .twoFingerArming(let armed1, let armed2, let a1, let a2) = state,
              armed1 == id1, armed2 == id2 else { return }
        armTimer = nil
        state = .twoFingerArmed(id1: id1, id2: id2, anchor1: a1, anchor2: a2)
        playHaptic(.softTick)
        AppLogger.debug("[TrackPoint] Two-finger armed — awaiting lift of one finger")
    }

    private func arm(_ sample: TrackPointSample) {
        cancelArmTimer()
        cancelTapGapTimer()
        let anchor = CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y))
        state = .arming(id: sample.id, anchor: anchor)
        offset = .zero

        let delay = Settings.shared.trackPoint.activationDelay
        // A motionless finger produces no further frames, so the transition out
        // of `arming` has to be driven by the clock rather than by input.
        let work = DispatchWorkItem { [weak self] in self?.engageIfStillArming(id: sample.id) }
        armTimer = work
        if delay <= 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func engageIfStillArming(id: Int32) {
        guard case .arming(let armedID, _) = state, armedID == id else { return }
        guard let sample = lastSample, sample.id == id else { return }
        engage(with: sample)
    }

    private func engage(with sample: TrackPointSample) {
        cancelArmTimer()
        cancelTapGapTimer()
        let startMode = mode(forContacts: 1)
        let anchor = CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y))
        lastSample = sample
        state = .engaged(id: sample.id, anchor: anchor, mode: startMode)
        offset = .zero
        smoothedOffset = .zero

        prepareDriver(for: startMode)
        GestureEngine.shared.inputManager?.setTrackPointSuppression(true)
        startDriveTimer()
        playHaptic(.softTick)
        AppLogger.debug("[TrackPoint] Engaged with finger \(sample.id) at (\(sample.x), \(sample.y))")
    }

    /// Swaps what the stick drives without ending the session. Re-anchors so the
    /// new mode starts from neutral: carrying a full-scale pointer push straight
    /// into scrolling would launch the page the instant the second finger lands.
    private func switchMode(to newMode: TrackPointMode, at sample: TrackPointSample, id: Int32) {
        state = .engaged(id: id, anchor: CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y)), mode: newMode)
        offset = .zero
        smoothedOffset = .zero
        prepareDriver(for: newMode)
        // The mode is invisible on screen, so it gets its own confirmation.
        playHaptic(.softTick)
        AppLogger.debug("[TrackPoint] Mode → \(newMode.rawValue)")
    }

    private func prepareDriver(for newMode: TrackPointMode) {
        switch newMode {
        case .pointer: CursorDriver.shared.begin()
        case .scroll:  ScrollDriver.shared.begin()
        }
    }

    private func reanchor(to sample: TrackPointSample) {
        state = .engaged(id: sample.id,
                         anchor: CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y)),
                         mode: mode(forContacts: 1))
        offset = .zero
        smoothedOffset = .zero
    }

    /// Gives the cursor back to macOS. Leaves `state` to the caller, which knows
    /// whether the contact is gone or merely disqualified.
    private func releaseControl(playHaptic shouldPlay: Bool) {
        stopDriveTimer()
        GestureEngine.shared.inputManager?.setTrackPointSuppression(false)
        if shouldPlay { playHaptic(.softTick) }
        AppLogger.debug("[TrackPoint] Released")
    }

    private func cancelArmTimer() {
        armTimer?.cancel()
        armTimer = nil
    }

    private func cancelTapGapTimer() {
        tapGapTimer?.cancel()
        tapGapTimer = nil
    }

    /// A lone eligible contact has appeared with no session in progress. In
    /// `.doubleTapHold` that contact is only ever the *first* half of the
    /// activation; every other single-finger mode arms the hold straight away.
    private func beginSingleFingerSession(_ sample: TrackPointSample) {
        if Settings.shared.trackPoint.activationMode == .doubleTapHold {
            beginFirstTap(sample)
        } else {
            arm(sample)
        }
    }

    private func beginFirstTap(_ sample: TrackPointSample) {
        cancelArmTimer()
        cancelTapGapTimer()
        state = .firstTapDown(id: sample.id,
                              anchor: CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y)),
                              landed: ProcessInfo.processInfo.systemUptime)
        offset = .zero
    }

    /// The first tap lifted cleanly. Open the window for its partner.
    private func awaitSecondTap() {
        cancelArmTimer()
        cancelTapGapTimer()
        let now = ProcessInfo.processInfo.systemUptime
        state = .awaitingSecondTap(liftedAt: now)
        offset = .zero

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard case .awaitingSecondTap(let liftedAt) = self.state, liftedAt == now else { return }
            self.tapGapTimer = nil
            self.state = .idle
        }
        tapGapTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Settings.shared.trackPoint.doubleTapWindow,
                                     execute: work)
    }

    /// Measures the push, and lets the anchor trail a finger that has pushed past
    /// full scale.
    ///
    /// A physical pointing stick cannot deflect beyond its socket — past that
    /// limit it simply reports "hard over in this direction". A fixed anchor has
    /// no such limit, and everything beyond full scale used to collapse to the
    /// same max-speed reading while the *direction* kept swinging wildly around a
    /// point the finger had long since left. Circling was the worst case: the
    /// finger orbits a centre that isn't the anchor, so the push raked from the
    /// dead zone to several times full scale and back once per revolution — the
    /// cursor stalled on the near side and raced on the far side.
    ///
    /// Clamping the push and dragging the anchor along behind it fixes that
    /// without touching the feel of a deliberate small push, which never reaches
    /// the limit: below full scale the anchor is perfectly still and fine control
    /// is exactly as before. Above it, the push settles into the direction the
    /// finger is actually travelling, so an orbiting finger yields a steady
    /// circle instead of a lopsided one.
    private func updateOffset(from sample: TrackPointSample, anchor: CGPoint, id: Int32, mode: TrackPointMode) {
        var push = CGPoint(x: CGFloat(sample.x) - anchor.x, y: CGFloat(sample.y) - anchor.y)
        let range = CGFloat(Settings.shared.trackPoint.pushRange)
        let magnitude = Self.correctedMagnitude(push)

        if magnitude > range, magnitude > 0 {
            let scale = range / magnitude
            push.x *= scale
            push.y *= scale
            state = .engaged(id: id,
                             anchor: CGPoint(x: CGFloat(sample.x) - push.x,
                                             y: CGFloat(sample.y) - push.y),
                             mode: mode)
        }
        offset = push

        // Frames only arrive while the finger moves, but the cursor has to start
        // gliding the instant the push crosses out of the dead zone — so re-arm the
        // drive timer here if `tick()` parked it. `startDriveTimer` resets the
        // integration clock, so the first step after a pause can't discharge a stale
        // interval into one cursor jump.
        if driveTimer == nil,
           magnitude > CGFloat(Settings.shared.trackPoint.deadZone) {
            startDriveTimer()
        }
    }

    /// Push magnitude with the trackpad's aspect ratio taken out, so a given
    /// physical distance reads the same in every direction.
    private static func correctedMagnitude(_ push: CGPoint) -> CGFloat {
        let x = Double(push.x)
        let y = Double(push.y) * verticalScale
        return CGFloat((x * x + y * y).squareRoot())
    }

    private func playHaptic(_ pattern: HapticPattern) {
        guard Settings.shared.trackPoint.hapticFeedback else { return }
        HapticEngine.shared.play(pattern)
    }

    // MARK: - Cursor drive loop

    private func startDriveTimer() {
        stopDriveTimer()
        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + Self.tickInterval,
                       repeating: Self.tickInterval,
                       leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        driveTimer = timer
        timer.resume()
    }

    private func stopDriveTimer() {
        driveTimer?.cancel()
        driveTimer = nil
    }

    private func tick() {
        guard case .engaged(_, _, let mode) = state else {
            stopDriveTimer()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(now - lastTick, Self.maxStep)
        lastTick = now
        guard elapsed > 0 else { return }

        let settings = Settings.shared.trackPoint

        // Ease the push toward what the finger is actually doing rather than taking
        // each frame at face value. Filtered on the clock instead of per frame, so
        // the feel is the same whether frames arrive at 60 Hz or 125 Hz, and so a
        // finger holding a steady deflection still converges on it.
        let smoothing = Double(settings.smoothing)
        let blend = smoothing > 0 ? 1 - exp(-elapsed / smoothing) : 1.0
        smoothedOffset.x += (offset.x - smoothedOffset.x) * CGFloat(blend)
        smoothedOffset.y += (offset.y - smoothedOffset.y) * CGFloat(blend)

        let pushX = Double(smoothedOffset.x)
        let pushY = Double(smoothedOffset.y) * Self.verticalScale
        let magnitude = Double(Self.correctedMagnitude(smoothedOffset))

        let deadZone = Double(settings.deadZone)
        guard magnitude > deadZone else {
            // Resting inside the dead zone: the cursor must not move, so the 120 Hz
            // timer has nothing left to do. Stop it and let `updateOffset` restart it
            // the moment the finger pushes back out. A *steady* push outside the dead
            // zone never trips this guard, so holding a deflection keeps the cursor
            // gliding without depending on new frames — only a finger settled on the
            // anchor stops the wake-ups, which is exactly when they were pure waste.
            stopDriveTimer()
            return
        }

        // Normalize the push to 0…1 of its useful range, then curve it. The
        // exponent is what makes a stick usable: near the anchor it crawls for
        // pixel work, at full push it crosses the screen.
        let span = max(Double(settings.pushRange) - deadZone, 0.001)
        let fraction = min((magnitude - deadZone) / span, 1.0)
        let topSpeed = Double(mode == .scroll ? settings.scrollSpeed : settings.maxSpeed)
        let step = topSpeed * pow(fraction, Double(settings.acceleration)) * elapsed

        let unitX = pushX / magnitude
        let unitY = pushY / magnitude

        switch mode {
        case .pointer:
            // Core Graphics y grows downward, the trackpad's grows up.
            CursorDriver.shared.move(dx: CGFloat(unitX * step), dy: CGFloat(-unitY * step))
        case .scroll:
            // Pushing up moves up through the document, the way a stick or a
            // scrollbar behaves rather than the way dragging content does.
            let direction = settings.invertScroll ? -1.0 : 1.0
            ScrollDriver.shared.scroll(vertical: unitY * step * direction,
                                       horizontal: -unitX * step * direction)
        }
    }
}
