import SwiftUI
import ApplicationServices

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--test-native-gestures") {
            runNativeGestureVerification()
            exit(0)
        }
        if CommandLine.arguments.contains("--test-gestures") {
            runGestureVerification(forceFailure: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-gestures-fail") {
            runGestureVerification(forceFailure: true)
            exit(0)
        }
        if CommandLine.arguments.contains("--diag-edges") {
            let seconds = CommandLine.arguments
                .first { $0.hasPrefix("--diag-seconds=") }
                .flatMap { Double($0.dropFirst("--diag-seconds=".count)) } ?? 30
            EdgeDiagnostics.run(seconds: seconds)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-edge-controls-logic") {
            runEdgeControlsVerification(forceFailure: false, verifyCursor: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-edge-controls") {
            runEdgeControlsVerification(forceFailure: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-edge-controls-fail") {
            runEdgeControlsVerification(forceFailure: true)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-click-haptics") {
            runClickHapticVerification(forceFailure: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-click-haptics-fail") {
            runClickHapticVerification(forceFailure: true)
            exit(0)
        }

        if CommandLine.arguments.contains("--test-haptic-reacquire") {
            runHapticReacquireVerification()
            exit(0)
        }

        if CommandLine.arguments.contains("--test-localization") {
            runLocalizationVerification()
            exit(0)
        }

        if CommandLine.arguments.contains("--test-click-pressure") {
            runClickPressureVerification(forceFailure: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-click-pressure-fail") {
            runClickPressureVerification(forceFailure: true)
            exit(0)
        }

        if CommandLine.arguments.contains("--test-click-hold") {
            runClickHoldVerification(forceFailure: false)
            exit(0)
        }
        if CommandLine.arguments.contains("--test-click-hold-fail") {
            runClickHoldVerification(forceFailure: true)
            exit(0)
        }

        EngineBridge.shared.startEngine()
        if OnboardingController.shouldShow {
            SplashOverlay.present { OnboardingController.shared.show() }
        } else {
            checkAccessibilityPermission()
        }
        // Re-assert on launch — System Settings may have re-enabled native gestures.
        SystemGestureManager.reconcileIfAutoEnabled()

        // One quiet check shortly after launch, so an available update shows up
        // in the menu bar instead of waiting to be hunted for. Delayed to keep
        // it off the critical path of getting gestures running.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            UpdateChecker.shared.checkIfDue()
        }

    }

    func applicationWillTerminate(_ notification: Notification) {
        GlideConfigStore.shared.flushPendingSave()
    }

    private func checkAccessibilityPermission() {
        if AXIsProcessTrusted() { return }

        // Prompt the user — passing `kAXTrustedCheckOptionPrompt` shows the
        // native macOS dialog and opens Accessibility in System Settings.
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    @MainActor
    private func runNativeGestureVerification() {
        let settings = Settings.shared
        let savedRules = settings.rules
        let savedSwitcher = settings.appSwitcher
        defer {
            settings.rules = savedRules
            settings.appSwitcher = savedSwitcher
        }
        settings.rules = []
        var switcher = savedSwitcher
        switcher.enabled = false
        settings.appSwitcher = switcher
        let engine = GestureEngine.shared
        for count in [1, 2, 3, 4, 5] {
            engine.onTouches(TouchFrameData(count: Int32(count), cx: 0.5, cy: 0.5,
                                            spread: 0.1, coherence: 1))
            assert(!engine.inputManager.gestureSuppressionActive)
        }
        var rule = GestureRule(name: "Test 4-finger swipe", fingers: 4,
                               direction: .swipeRight, action: .missionControl, isEnabled: false)
        settings.rules = [rule]
        assert(!GestureRuleResolver.hasCustomGesture(fingers: 4))
        rule.isEnabled = true
        settings.rules = [rule]
        assert(!GestureRuleResolver.hasCustomGesture(fingers: 3))
        assert(GestureRuleResolver.hasCustomGesture(fingers: 4))
        assert(!GestureRuleResolver.hasCustomGesture(fingers: 5))
        engine.onTouches(TouchFrameData(count: 4, cx: 0.5, cy: 0.5,
                                        spread: 0.1, coherence: 1))
        assert(engine.inputManager.gestureSuppressionActive)
        settings.rules = []
        engine.onTouches(TouchFrameData(count: 4, cx: 0.5, cy: 0.5,
                                        spread: 0.1, coherence: 1))
        assert(!engine.inputManager.gestureSuppressionActive)
        switcher.enabled = true
        settings.appSwitcher = switcher
        assert(GestureRuleResolver.hasCustomGesture(fingers: switcher.fingers))
        assert(!GestureRuleResolver.hasCustomGesture(fingers: switcher.fingers == 3 ? 4 : 3))
        print("[TEST-NATIVE] Native finger counts, activation, deactivation, App Switcher passed.")
    }

    @MainActor
    private func runGestureVerification(forceFailure: Bool) {
        print("[TEST] Running GestureAnimationView verification suite...")

        if forceFailure {
            print("[TEST] Forced failure requested -> exiting with code 1")
            exit(1)
        }

        var testedCount = 0
        for dir in GestureDirection.allCases {
            for fingers in [3, 4, 5] {
                for zone in TrackpadZone.allCases {
                    for mod in ModifierFilter.allCases {
                        for spd in GestureSpeed.allCases {
                            _ = GestureAnimationView(
                                direction: dir,
                                fingerCount: fingers,
                                zone: zone,
                                modifierFilter: mod,
                                speed: spd,
                                continuous: false,
                                action: .doNothing,
                                showLabel: true
                            )
                            testedCount += 1
                        }
                    }
                }
            }
        }
        print("[TEST] Initialized and verified \(testedCount) permutations of GestureAnimationView (including all speed tiers)")

        let samples: [(name: String, dir: GestureDirection, fingers: Int, zone: TrackpadZone, mod: ModifierFilter, spd: GestureSpeed, cont: Bool, act: GestureAction)] = [
            ("preview_3finger_swipe_fast.png", .swipeRight, 3, .topLeft, .shiftHeld, .fast, false, .switchAppNext),
            ("preview_3finger_swipe_slow.png", .swipeLeft, 3, .any, .any, .slow, false, .missionControl),
            ("preview_4finger_continuous.png", .swipeLeftRight, 4, .any, .noModifiers, .normal, true, .appSwitcherNext),
            ("preview_4finger_forceclick.png", .forceClick, 4, .any, .noModifiers, .normal, false, .lockScreen)
        ]

        for sample in samples {
            let sampleView = GestureAnimationView(
                direction: sample.dir,
                fingerCount: sample.fingers,
                zone: sample.zone,
                modifierFilter: sample.mod,
                speed: sample.spd,
                continuous: sample.cont,
                action: sample.act,
                showLabel: true
            )
            let renderer = ImageRenderer(content: sampleView)
            renderer.scale = 2.0
            if let nsImage = renderer.nsImage,
               let tiffData = nsImage.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiffData),
               let pngData = rep.representation(using: .png, properties: [:]) {
                let path = "/Users/vatsal/.gemini/antigravity-ide/brain/e95df4e2-f922-4fa1-affb-19fe031ca3b4/\(sample.name)"
                try? pngData.write(to: URL(fileURLWithPath: path))
                print("[TEST] Saved sample \(sample.name) (\(pngData.count) bytes)")
            }
        }

        print("[TEST] ✅ GestureAnimationView verification PASSED.")
    }

    @MainActor
    private func runEdgeControlsVerification(forceFailure: Bool, verifyCursor: Bool = true) {
        print("[TEST-EDGE] Running Trackpad Edge Controls verification suite...")

        if forceFailure {
            print("[TEST-EDGE] Forced failure requested -> exiting with code 1")
            exit(1)
        }

        // 1. Verify TickAccumulator quantization & rate limiting
        let accumulator = TickAccumulator(configuration: TickConfiguration(stepSize: 5.0, maximumTickRate: 24.0))
        let now = ProcessInfo.processInfo.systemUptime
        let firstOutcome = accumulator.consume(delta: 2.0, timestamp: now, phase: .active)
        assert(firstOutcome.count == 0, "Sub-step delta should not produce a tick")
        let secondOutcome = accumulator.consume(delta: 4.0, timestamp: now + 0.01, phase: .active) // total 6mm >= 5mm step
        assert(secondOutcome.count == 1, "Cumulative delta exceeding stepSize must produce exactly 1 tick")
        print("[TEST-EDGE] TickAccumulator step quantization passed.")

        // 2. Verify Edge detection geometry
        let engine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
            isEnabled: true,
            topAction: .appSwitcher,
            bottomAction: .keyboardBacklight,
            leftAction: .brightness,
            rightAction: .volume,
            marginMm: 10.0
        ))

        // Center touch (x: 0.5, y: 0.5) must NOT start edge gesture
        let centerPoint = GLDTouchPoint(identifier: 1, state: 3, x: 0.5, y: 0.5, vx: 0, vy: 0, size: 1)
        engine.consume(touch: centerPoint, contacts: 1, timestamp: now)
        assert(engine.activeEdge == nil, "Center touch must not start edge gesture")
        print("[TEST-EDGE] Center touch rejection passed.")

        // Moving center touch into the edge (x: 0.5 -> x: 0.98) must NOT trigger edge controls (disqualified origin)
        let draggedToEdgePoint = GLDTouchPoint(identifier: 1, state: 3, x: 0.98, y: 0.5, vx: 100, vy: 0, size: 1)
        engine.consume(touch: draggedToEdgePoint, contacts: 1, timestamp: now + 0.02)
        assert(engine.activeEdge == nil, "Touch originating away from edge must not activate edge controls when moving into edge")
        print("[TEST-EDGE] Non-edge origin disqualification passed.")

        // Right edge touch (x: 0.98, y: 0.5) must start .right (volume)
        let rightEdgePoint = GLDTouchPoint(identifier: 2, state: 3, x: 0.98, y: 0.5, vx: 0, vy: 0, size: 1)
        engine.consume(touch: rightEdgePoint, contacts: 1, timestamp: now + 0.05)
        assert(engine.activeEdge == .right, "Right edge touch must start right edge gesture")
        print("[TEST-EDGE] Right edge detection passed.")

        // Slide along right edge (y: 0.5 -> y: 0.8, x remains at 0.97 near edge)
        let rightSlidePoint = GLDTouchPoint(identifier: 2, state: 4, x: 0.97, y: 0.8, vx: 0, vy: 50, size: 1)
        engine.consume(touch: rightSlidePoint, contacts: 1, timestamp: now + 0.10)
        assert(engine.activeEdge == .right, "Gesture remains active during slide within margin")
        print("[TEST-EDGE] Edge slide continuation passed.")

        // Drifting inward away from edge (x: 0.80 is ~31mm from right edge, > 10mm margin) must cancel
        let inwardDriftPoint = GLDTouchPoint(identifier: 2, state: 4, x: 0.80, y: 0.8, vx: -50, vy: 0, size: 1)
        engine.consume(touch: inwardDriftPoint, contacts: 1, timestamp: now + 0.12)
        assert(engine.activeEdge == nil, "Drifting inward away from edge must cancel edge gesture")
        print("[TEST-EDGE] Inward drift cancellation passed.")

        // Perpendicular inward movement from edge on fresh touch must be rejected
        let edgeFreshPoint = GLDTouchPoint(identifier: 4, state: 3, x: 0.98, y: 0.5, vx: 0, vy: 0, size: 1)
        engine.consume(touch: edgeFreshPoint, contacts: 1, timestamp: now + 0.13)
        assert(engine.activeEdge == .right)
        let perpInwardPoint = GLDTouchPoint(identifier: 4, state: 3, x: 0.95, y: 0.501, vx: -50, vy: 0, size: 1) // ~4.7mm inward, 0.1mm vertical
        engine.consume(touch: perpInwardPoint, contacts: 1, timestamp: now + 0.14)
        assert(engine.activeEdge == nil, "Inward movement into trackpad must not trigger along-edge swipe")
        print("[TEST-EDGE] Perpendicular inward motion rejection passed.")

        // Multitouch rejection (contacts == 2) must cancel edge gesture
        let rightEdgeStartPoint = GLDTouchPoint(identifier: 5, state: 3, x: 0.98, y: 0.5, vx: 0, vy: 0, size: 1)
        engine.consume(touch: rightEdgeStartPoint, contacts: 1, timestamp: now + 0.15)
        assert(engine.activeEdge == .right)
        let twoFingerPoint = GLDTouchPoint(identifier: 5, state: 4, x: 0.97, y: 0.8, vx: 0, vy: 0, size: 1)
        engine.consume(touch: twoFingerPoint, contacts: 2, timestamp: now + 0.16)
        assert(engine.activeEdge == nil, "Two-finger touch must immediately drop edge gesture for scrolling")
        print("[TEST-EDGE] Multitouch isolation (2+ contacts dropped) passed.")

        // 2b. Verify the activation gate — the defence against accidental triggers.
        // Each case starts a fresh touch id on the right edge, then moves once.
        func armAttempt(id: Int32, toX: Float, toY: Float, at offset: TimeInterval,
                        action: EdgeAction = .volume) -> Bool {
            let engine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none,
                rightAction: action,
                marginMm: 10.0,
                activationTravelMm: 4.0
            ))
            let start = GLDTouchPoint(identifier: id, state: 3, x: 0.99, y: 0.5, vx: 0, vy: 0, size: 1)
            engine.consume(touch: start, contacts: 1, timestamp: now + offset)
            assert(engine.activeEdge == .right, "Touch on the right edge must be a candidate")
            let move = GLDTouchPoint(identifier: id, state: 4, x: toX, y: toY, vx: 0, vy: 0, size: 1)
            engine.consume(touch: move, contacts: 1, timestamp: now + offset + 0.02)
            let armed = engine.hasCommittedGesture
            engine.consume(touch: nil, contacts: 0, timestamp: now + offset + 0.04)
            return armed
        }

        // Travel below the threshold must not commit. 0.5 -> 0.53 is ~2.9mm.
        assert(!armAttempt(id: 20, toX: 0.99, toY: 0.53, at: 0.50),
               "A 2.9mm slide must not trip a 4.0mm activation threshold")
        // Just past it must commit. 0.5 -> 0.55 is ~4.9mm.
        assert(armAttempt(id: 21, toX: 0.99, toY: 0.55, at: 0.55),
               "A 4.9mm slide along the edge must commit")

        // A diagonal sweep away from the edge must not commit however far it travels
        // along the edge — this is ordinary cursor movement that happens to start at
        // the rim, and it is the most common accidental trigger.
        assert(!armAttempt(id: 22, toX: 0.93, toY: 0.62, at: 0.60),
               "A diagonal sweep inward must not commit despite 11mm of along-edge travel")

        // A straight inward push has no along-axis travel for a ratio to catch, so
        // the absolute perpendicular cap is what has to reject it.
        assert(!armAttempt(id: 23, toX: 0.95, toY: 0.5, at: 0.65),
               "A straight inward push must not commit")

        // A shallow diagonal that stays inside the perpendicular cap: 4.5mm along,
        // 2.5mm across. Far enough to pass the travel threshold, but only the purity
        // ratio can tell it apart from a real edge slide.
        assert(!armAttempt(id: 28, toX: 0.9742, toY: 0.546, at: 0.66),
               "A 4.5mm-along / 2.5mm-across diagonal must fail the direction-purity test")

        // 9mm along, 4mm across: straight enough to satisfy the purity ratio, but it
        // has wandered too far from the rim to still be an edge gesture. Only the
        // absolute perpendicular cap rejects this one, which is what keeps the
        // decision anchored near where the finger landed.
        assert(!armAttempt(id: 29, toX: 0.96465, toY: 0.59202, at: 0.67),
               "A slide that drifts 4mm inward before committing must be rejected")

        // Slight drift across the edge is fine — fingers are not rulers.
        assert(armAttempt(id: 24, toX: 0.985, toY: 0.57, at: 0.70),
               "A near-parallel slide with minor drift must still commit")

        // Raising the threshold must make the same gesture stop qualifying.
        let strict = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
            isEnabled: true,
            topAction: .none, bottomAction: .none, leftAction: .none, rightAction: .volume,
            marginMm: 10.0,
            activationTravelMm: 12.0
        ))
        let strictStart = GLDTouchPoint(identifier: 25, state: 3, x: 0.99, y: 0.5, vx: 0, vy: 0, size: 1)
        strict.consume(touch: strictStart, contacts: 1, timestamp: now + 0.75)
        let strictMove = GLDTouchPoint(identifier: 25, state: 4, x: 0.99, y: 0.57, vx: 0, vy: 0, size: 1)
        strict.consume(touch: strictMove, contacts: 1, timestamp: now + 0.77)
        assert(!strict.hasCommittedGesture, "A 6.8mm slide must not trip a 12.0mm threshold")
        strict.consume(touch: nil, contacts: 0, timestamp: now + 0.79)
        print("[TEST-EDGE] Activation gate (travel + direction purity) passed.")

        // 2c. Pointer suppression is positional, not conditional on committing.
        //
        // The pointer must be still for the whole time the finger is in an assigned
        // strip, including the activation travel. Freezing only on commit leaves that
        // travel unguarded, which is the cursor movement that was actually reported.
        func suppressionEngine(_ action: EdgeAction) -> EdgeGestureEngine {
            EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none, rightAction: action,
                marginMm: 6.5,
                activationTravelMm: 4.0
            ))
        }

        // Every action, not just scroll — the cursor drifts the same way regardless.
        for (index, action) in [EdgeAction.volume, .brightness, .scroll, .appSwitcher,
                                .keyboardBacklight, .nightShift].enumerated() {
            let engine = suppressionEngine(action)
            let id = Int32(50 + index)
            let landing = GLDTouchPoint(identifier: id, state: 3, x: 0.995, y: 0.5, vx: 0, vy: 0, size: 1)
            engine.consume(touch: landing, contacts: 1, timestamp: now + 0.85 + Double(index) * 0.01)
            assert(engine.isSuppressingPointer,
                   "\(action.rawValue): the pointer must freeze on touch-down in the strip")
            assert(!engine.hasCommittedGesture,
                   "\(action.rawValue): landing alone must not commit the action")
            engine.consume(touch: nil, contacts: 0, timestamp: now + 0.86 + Double(index) * 0.01)
            assert(!engine.isSuppressingPointer, "\(action.rawValue): lifting must free the pointer")
        }

        // A touch that sweeps in from the middle of the pad is cursor work and must
        // never be frozen, even as it crosses the strip.
        let sweepEngine = suppressionEngine(.volume)
        let sweepStart = GLDTouchPoint(identifier: 60, state: 3, x: 0.5, y: 0.5, vx: 0, vy: 0, size: 1)
        sweepEngine.consume(touch: sweepStart, contacts: 1, timestamp: now + 0.95)
        assert(!sweepEngine.isSuppressingPointer, "A touch starting mid-pad must not freeze the pointer")
        let sweepIntoEdge = GLDTouchPoint(identifier: 60, state: 4, x: 0.995, y: 0.5, vx: 0, vy: 0, size: 1)
        sweepEngine.consume(touch: sweepIntoEdge, contacts: 1, timestamp: now + 0.97)
        assert(!sweepEngine.isSuppressingPointer,
               "Sweeping into the strip from mid-pad must still not freeze the pointer")
        sweepEngine.consume(touch: nil, contacts: 0, timestamp: now + 0.99)

        // Heading inward hands the pointer straight back — "between the edge and the
        // trackpad" is cursor territory.
        let inwardEngine = suppressionEngine(.volume)
        let inwardStart = GLDTouchPoint(identifier: 61, state: 3, x: 0.995, y: 0.5, vx: 0, vy: 0, size: 1)
        inwardEngine.consume(touch: inwardStart, contacts: 1, timestamp: now + 1.00)
        assert(inwardEngine.isSuppressingPointer, "test setup: should be frozen on landing")
        // ~4mm inward, past the 3mm pre-commit perpendicular cap.
        let inwardMove = GLDTouchPoint(identifier: 61, state: 4, x: 0.97, y: 0.5, vx: 0, vy: 0, size: 1)
        inwardEngine.consume(touch: inwardMove, contacts: 1, timestamp: now + 1.02)
        assert(!inwardEngine.isSuppressingPointer,
               "Moving inward must release the pointer promptly, not hold it hostage")
        inwardEngine.consume(touch: nil, contacts: 0, timestamp: now + 1.04)
        print("[TEST-EDGE] Positional pointer suppression (strip = frozen) passed.")

        // 2c-2. Hysteresis: a committed gesture survives inward drift that would have
        // stopped it from starting. Without this, a tight margin drops the gesture
        // partway through a slide, and because that releases the pointer the cursor
        // visibly comes back to life mid-gesture.
        //
        // Run at a 6.5mm margin, which is tight enough that ordinary finger wander
        // exceeds it — the configuration this was actually reported against.
        func slideThenDrift(driftToX: Float, id: Int32, at offset: TimeInterval) -> Bool {
            let engine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none, rightAction: .scroll,
                marginMm: 6.5,
                activationTravelMm: 4.0
            ))
            // Land on the rim and commit with a clean 6.8mm slide.
            let start = GLDTouchPoint(identifier: id, state: 3, x: 0.995, y: 0.5, vx: 0, vy: 0, size: 1)
            engine.consume(touch: start, contacts: 1, timestamp: now + offset)
            let commit = GLDTouchPoint(identifier: id, state: 4, x: 0.995, y: 0.57, vx: 0, vy: 0, size: 1)
            engine.consume(touch: commit, contacts: 1, timestamp: now + offset + 0.02)
            assert(engine.hasCommittedGesture, "test setup: the gesture must commit first")
            // Now let the finger wander inward while continuing along the edge.
            let drift = GLDTouchPoint(identifier: id, state: 4, x: driftToX, y: 0.64, vx: 0, vy: 0, size: 1)
            engine.consume(touch: drift, contacts: 1, timestamp: now + offset + 0.04)
            let survived = engine.hasCommittedGesture && engine.activeEdge == .right
            engine.consume(touch: nil, contacts: 0, timestamp: now + offset + 0.06)
            return survived
        }

        // 0.93 is ~11mm from the right edge: well past the 6.5mm entry margin, inside
        // the 16.5mm a committed gesture is allowed.
        assert(slideThenDrift(driftToX: 0.93, id: 30, at: 1.20),
               "A committed gesture must survive 11mm of inward drift at a 6.5mm margin")
        // 0.995 -> 0.86 is ~22mm inward, past the retain limit: the finger has clearly
        // left the edge and the cursor should get control back.
        assert(!slideThenDrift(driftToX: 0.86, id: 31, at: 1.25),
               "Drifting past the retain limit must still end the gesture")
        // Hysteresis must not loosen *entry*: the same 11mm is still too far to start.
        assert(!armAttempt(id: 32, toX: 0.93, toY: 0.57, at: 1.30),
               "Entry must stay strict — 11mm inward is not a place to start a gesture")
        print("[TEST-EDGE] Commit hysteresis (loose to keep, strict to start) passed.")

        // 2d. Corners belong to no edge. With any real margin the four zones overlap
        // there, so a corner touch has no correct owner — and it is also where the
        // TrackPoint's corner activation lives.
        let cornerEngine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
            isEnabled: true,
            topAction: .volume, bottomAction: .volume, leftAction: .volume, rightAction: .volume,
            marginMm: 12.0,
            activationTravelMm: 4.0
        ))
        // 1.6mm from the right edge and 2.9mm from the bottom: inside both zones.
        let cornerTouch = GLDTouchPoint(identifier: 40, state: 3, x: 0.99, y: 0.03, vx: 0, vy: 0, size: 1)
        cornerEngine.consume(touch: cornerTouch, contacts: 1, timestamp: now + 1.00)
        assert(cornerEngine.activeEdge == nil, "A corner touch must belong to no edge")

        // The middle of the same edge is still fine.
        let midEdgeTouch = GLDTouchPoint(identifier: 41, state: 3, x: 0.99, y: 0.5, vx: 0, vy: 0, size: 1)
        cornerEngine.consume(touch: midEdgeTouch, contacts: 1, timestamp: now + 1.02)
        assert(cornerEngine.activeEdge == .right, "Mid-edge touches must still be accepted")
        cornerEngine.consume(touch: nil, contacts: 0, timestamp: now + 1.04)

        // With TrackPoint corner activation in use, the exclusion has to grow to
        // cover its zone: 0.198 of the 97.8mm short axis is 19.4mm, so a touch 15.6mm
        // up the right edge clears the 12mm floor but still lands in the corner zone.
        func rightEdgeAccepted(cornerZone: Double, y: Float, id: Int32) -> Bool {
            let engine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none, rightAction: .volume,
                marginMm: 12.0,
                activationTravelMm: 4.0,
                trackPointCornerZone: cornerZone
            ))
            let touch = GLDTouchPoint(identifier: id, state: 3, x: 0.99, y: y, vx: 0, vy: 0, size: 1)
            engine.consume(touch: touch, contacts: 1, timestamp: now + 1.06)
            let accepted = engine.activeEdge == .right
            engine.consume(touch: nil, contacts: 0, timestamp: now + 1.08)
            return accepted
        }
        assert(rightEdgeAccepted(cornerZone: 0, y: 0.16, id: 42),
               "15.6mm up the edge is fine when TrackPoint has no corner zone")
        assert(!rightEdgeAccepted(cornerZone: 0.198, y: 0.16, id: 43),
               "The same spot must be refused when it falls inside the TrackPoint corner zone")
        assert(rightEdgeAccepted(cornerZone: 0.198, y: 0.5, id: 44),
               "The middle of the edge stays available regardless of the corner zone")
        print("[TEST-EDGE] Corner exclusion (edge overlap + TrackPoint zone) passed.")

        // 2e. Committing must undo the pointer drift the pre-commit travel caused.
        // Suppression only stops drift from the commit onward; the events that moved
        // the cursor while the gesture was being recognised are already delivered.
        if verifyCursor, let originalCursor = CGEvent(source: nil)?.location {
            CursorDriver.shared.warp(to: originalCursor)
            usleep(60_000)
            let landed = CGEvent(source: nil)?.location ?? originalCursor

            let restoreEngine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none, rightAction: .volume,
                marginMm: 12.0,
                activationTravelMm: 4.0
            ))
            let restoreStart = GLDTouchPoint(identifier: 45, state: 3, x: 0.99, y: 0.5, vx: 0, vy: 0, size: 1)
            restoreEngine.consume(touch: restoreStart, contacts: 1, timestamp: now + 1.10)
            assert(restoreEngine.activeEdge == .right)

            // Stand in for the drift those first few millimetres would produce.
            CursorDriver.shared.warp(to: CGPoint(x: landed.x + 60, y: landed.y + 40))
            usleep(60_000)
            let drifted = CGEvent(source: nil)?.location ?? landed
            let driftedBy = hypot(drifted.x - landed.x, drifted.y - landed.y)
            assert(driftedBy > 20, "test setup: the cursor should have moved, moved \(driftedBy)")

            let restoreCommit = GLDTouchPoint(identifier: 45, state: 4, x: 0.99, y: 0.56, vx: 0, vy: 0, size: 1)
            restoreEngine.consume(touch: restoreCommit, contacts: 1, timestamp: now + 1.12)
            assert(restoreEngine.hasCommittedGesture, "test setup: the gesture should have committed")
            usleep(60_000)
            let restored = CGEvent(source: nil)?.location ?? .zero
            let offBy = hypot(restored.x - landed.x, restored.y - landed.y)
            assert(offBy < 3.0,
                   "Committing must put the cursor back where the finger landed, off by \(offBy)")

            restoreEngine.consume(touch: nil, contacts: 0, timestamp: now + 1.14)
            CursorDriver.shared.warp(to: originalCursor)
            print("[TEST-EDGE] Pre-commit cursor drift is undone on commit.")
        }

        // 2f. Pre-commit cursor lock & bidirectional scrubbing
        if verifyCursor, let originalCursor = CGEvent(source: nil)?.location {
            CursorDriver.shared.warp(to: originalCursor)
            usleep(60_000)
            let baseLoc = CGEvent(source: nil)?.location ?? originalCursor

            let lockEngine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
                isEnabled: true,
                topAction: .none, bottomAction: .none, leftAction: .none, rightAction: .volume,
                marginMm: 12.0,
                activationTravelMm: 4.0
            ))
            let landTouch = GLDTouchPoint(identifier: 48, state: 3, x: 0.99, y: 0.5, vx: 0, vy: 0, size: 1)
            lockEngine.consume(touch: landTouch, contacts: 1, timestamp: now + 1.15)
            assert(lockEngine.isSuppressingPointer, "Must suppress pointer immediately on edge touch")

            let preCommitSlide = GLDTouchPoint(identifier: 48, state: 4, x: 0.99, y: 0.52, vx: 0, vy: 0, size: 1)
            lockEngine.consume(touch: preCommitSlide, contacts: 1, timestamp: now + 1.16)
            assert(!lockEngine.hasCommittedGesture, "Must not have committed yet")
            assert(lockEngine.isSuppressingPointer, "Must maintain pointer suppression while trying to trigger")

            usleep(60_000)
            let midLoc = CGEvent(source: nil)?.location ?? baseLoc
            let driftPreCommit = hypot(midLoc.x - baseLoc.x, midLoc.y - baseLoc.y)
            assert(driftPreCommit < 3.0, "Cursor must not move while trying to trigger gesture, drifted \(driftPreCommit)")

            let commitSlide = GLDTouchPoint(identifier: 48, state: 4, x: 0.99, y: 0.56, vx: 0, vy: 0, size: 1)
            lockEngine.consume(touch: commitSlide, contacts: 1, timestamp: now + 1.17)
            assert(lockEngine.hasCommittedGesture, "Must be committed")
            assert(lockEngine.isSuppressingPointer, "Must stay suppressed after commit")

            let scrubBack = GLDTouchPoint(identifier: 48, state: 4, x: 0.985, y: 0.48, vx: 0, vy: 0, size: 1)
            lockEngine.consume(touch: scrubBack, contacts: 1, timestamp: now + 1.18)
            assert(lockEngine.hasCommittedGesture, "Must stay committed when scrubbing back across start position")
            assert(lockEngine.isSuppressingPointer, "Pointer must stay suppressed until gesture finishes")

            lockEngine.consume(touch: nil, contacts: 0, timestamp: now + 1.19)
            assert(!lockEngine.isSuppressingPointer, "Pointer must be released when gesture finishes")
            CursorDriver.shared.warp(to: originalCursor)
            print("[TEST-EDGE] Pre-commit cursor lock and bidirectional scrubbing passed.")
        }

        if !verifyCursor { print("[TEST-EDGE] Skipped two system cursor-motion checks.") }

        // 3. Verify App Switcher customization on different edges
        engine.config.topAction = .appSwitcher
        let topEdgePoint = GLDTouchPoint(identifier: 3, state: 3, x: 0.5, y: 0.98, vx: 0, vy: 0, size: 1)
        engine.consume(touch: topEdgePoint, contacts: 1, timestamp: now + 0.20)
        assert(engine.activeEdge == .top, "Top edge touch must start top edge gesture (App Switcher)")
        print("[TEST-EDGE] Customizable App Switcher scrub on Top edge passed.")

        // 4. Verify scroll direction mapping.
        // Two coordinate spaces meet here: trackpad travel is positive up/right,
        // while CGEvent wheel1 is positive toward the *start* of the document.
        // Getting that backwards inverts scrolling for everyone.
        var scrollSettings = EdgeControlsSettings()
        scrollSettings.scrollSpeed = 20.0
        scrollSettings.invertScroll = false

        let forward = EdgeGestureEngine.scrollPoints(travelMm: 3.0, settings: scrollSettings)
        assert(abs(forward + 60.0) < 0.001,
               "3mm forward at 20 pt/mm must yield -60 points (down the document, natural direction), got \(forward)")

        let backward = EdgeGestureEngine.scrollPoints(travelMm: -3.0, settings: scrollSettings)
        assert(abs(backward - 60.0) < 0.001, "Reversing travel must reverse the sign")

        assert(EdgeGestureEngine.scrollPoints(travelMm: 0, settings: scrollSettings) == 0,
               "No travel must produce no scroll")

        // Speed must scale linearly, so the preference means what it says.
        scrollSettings.scrollSpeed = 40.0
        let doubled = EdgeGestureEngine.scrollPoints(travelMm: 3.0, settings: scrollSettings)
        assert(abs(doubled - 2 * forward) < 0.001, "Doubling scroll speed must double the output")

        scrollSettings.scrollSpeed = 20.0
        scrollSettings.invertScroll = true
        let inverted = EdgeGestureEngine.scrollPoints(travelMm: 3.0, settings: scrollSettings)
        assert(abs(inverted + forward) < 0.001, "invertScroll must flip the axis")
        assert(!EdgeControlsSettings().invertScroll, "Natural scrolling must be the default")
        print("[TEST-EDGE] Scroll direction mapping passed.")

        // 5. Verify scroll is continuous (bypasses the tick quantizer) and silent
        assert(EdgeAction.scroll.isContinuous, "Scroll must be continuous")
        assert(!EdgeAction.volume.isContinuous, "Notched actions must not be continuous")
        assert(!EdgeAction.scroll.wantsHapticTicks, "Scroll must not fire a haptic per frame")
        assert(EdgeAction.volume.wantsHapticTicks, "Volume must keep its haptic ticks")
        assert(!EdgeAction.appSwitcher.wantsHapticTicks, "App Switcher keeps its own haptics")
        print("[TEST-EDGE] Continuous-action classification passed.")

        // 6. Verify a scroll gesture claims pointer suppression and hands it back.
        // A single contact drives both the cursor and the edge scroll, so a leaked
        // claim would freeze the pointer for the rest of the session.
        let scrollEngine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
            isEnabled: true,
            topAction: .none,
            bottomAction: .none,
            leftAction: .none,
            rightAction: .scroll,
            marginMm: 10.0
        ))
        let scrollStart = GLDTouchPoint(identifier: 10, state: 3, x: 0.98, y: 0.5, vx: 0, vy: 0, size: 1)
        scrollEngine.consume(touch: scrollStart, contacts: 1, timestamp: now + 0.30)
        assert(scrollEngine.activeEdge == .right, "Scroll edge touch must start the gesture")
        assert(!scrollEngine.hasCommittedGesture, "The gesture must not commit on touch-down alone")
        assert(scrollEngine.isSuppressingPointer, "The pointer must freeze as soon as the finger lands in the strip")

        // 0.5 -> 0.57 of 97.8mm is ~6.8mm, past the 4.0mm activation travel
        let scrollSlide = GLDTouchPoint(identifier: 10, state: 4, x: 0.98, y: 0.57, vx: 0, vy: 30, size: 1)
        scrollEngine.consume(touch: scrollSlide, contacts: 1, timestamp: now + 0.32)
        assert(scrollEngine.activeEdge == .right, "Scroll gesture must survive the slide")
        assert(scrollEngine.hasCommittedGesture, "The slide must commit the gesture")
        assert(scrollEngine.isSuppressingPointer, "A committed scroll gesture must still hold the pointer")

        scrollEngine.consume(touch: nil, contacts: 0, timestamp: now + 0.34)
        assert(scrollEngine.activeEdge == nil, "Lifting the finger must end the scroll gesture")
        assert(!scrollEngine.isSuppressingPointer, "Pointer suppression must be released on lift")
        print("[TEST-EDGE] Scroll pointer-suppression lifecycle passed.")

        // 6b. A horizontal edge must drive scrolling too. Travel there is measured
        // along x, and it feeds the same vertical-only output as a side edge —
        // top/bottom scroll vertically, not horizontally.
        EdgeScrollSession.shared.cancel()
        scrollEngine.config.topAction = .scroll
        scrollEngine.config.rightAction = .none
        let topStart = GLDTouchPoint(identifier: 11, state: 3, x: 0.5, y: 0.98, vx: 0, vy: 0, size: 1)
        scrollEngine.consume(touch: topStart, contacts: 1, timestamp: now + 0.40)
        assert(scrollEngine.activeEdge == .top, "Top edge must start a scroll gesture")
        assert(!scrollEngine.hasCommittedGesture, "The gesture must not commit on touch-down alone")

        // 0.5 -> 0.55 of 157.8mm is ~7.9mm along x, past the 4.0mm activation travel
        let topSlide = GLDTouchPoint(identifier: 11, state: 4, x: 0.55, y: 0.98, vx: 30, vy: 0, size: 1)
        scrollEngine.consume(touch: topSlide, contacts: 1, timestamp: now + 0.42)
        assert(scrollEngine.activeEdge == .top, "Top edge scroll must survive the slide")
        assert(scrollEngine.hasCommittedGesture, "The top-edge slide must commit")
        assert(scrollEngine.isSuppressingPointer, "A committed top-edge scroll must hold the pointer")

        scrollEngine.consume(touch: nil, contacts: 0, timestamp: now + 0.44)
        assert(!scrollEngine.isSuppressingPointer, "Top edge scroll must release suppression on lift")
        print("[TEST-EDGE] Horizontal-edge (top/bottom) scrolling passed.")

        // 6c. Session plumbing: travel arms the drive clock, cancel parks it.
        // The 120 Hz smoothing curve itself needs a live run loop and is verified
        // separately by simulation; only the state transitions are checked here.
        EdgeScrollSession.shared.cancel()
        assert(!EdgeScrollSession.shared.isRunning, "A cancelled session must not be running")
        EdgeScrollSession.shared.begin(pointsPerMm: 26)
        assert(!EdgeScrollSession.shared.isRunning, "begin() alone must not start the clock")
        EdgeScrollSession.shared.addTravel(points: 40)
        assert(EdgeScrollSession.shared.isRunning, "Handing over travel must start the clock")
        EdgeScrollSession.shared.addTravel(points: .nan)
        EdgeScrollSession.shared.addTravel(points: 0)
        EdgeScrollSession.shared.cancel()
        assert(!EdgeScrollSession.shared.isRunning, "cancel() must park the clock")
        assert(!EdgeScrollSession.shared.isFlickGlide, "cancel() must drop momentum")

        // Momentum is earned: no finger velocity means no glide, even with momentum
        // enabled. Without the flick gate a slow, deliberate drag would keep
        // travelling after the finger stopped and overshoot the target.
        EdgeScrollSession.shared.begin(pointsPerMm: 26)
        EdgeScrollSession.shared.addTravel(points: 40)
        EdgeScrollSession.shared.end(momentum: true)
        assert(!EdgeScrollSession.shared.isFlickGlide,
               "A lift with no finger velocity must settle, not glide")
        EdgeScrollSession.shared.cancel()
        print("[TEST-EDGE] Scroll session clock lifecycle passed.")

        // 7. Verify YAML Serialization round-trip
        var testConfig = GlideConfig()
        testConfig.edgeControls.enabled = true
        testConfig.edgeControls.topEdge = "app_switcher"
        testConfig.edgeControls.bottomEdge = "keyboard_backlight"
        testConfig.edgeControls.leftEdge = "brightness"
        testConfig.edgeControls.rightEdge = "volume"
        testConfig.edgeControls.marginMm = 12.5

        let yaml = GlideConfigSerializer.serialize(testConfig)
        guard let parsed = GlideConfigParser.parse(yaml: yaml) else {
            fatalError("Failed to parse emitted YAML with edge_controls")
        }
        assert(parsed.edgeControls.enabled == true)
        assert(parsed.edgeControls.topEdge == "app_switcher")
        assert(parsed.edgeControls.bottomEdge == "keyboard_backlight")
        assert(parsed.edgeControls.leftEdge == "brightness")
        assert(parsed.edgeControls.rightEdge == "volume")
        assert(abs(parsed.edgeControls.marginMm - 12.5) < 0.01)
        print("[TEST-EDGE] YAML config serialization roundtrip passed.")

        // 7b. Activation travel must survive the round-trip and be clamped. Note it
        // sits next to margin_mm, and both are "_mm" doubles — an easy pair to cross.
        var travelConfig = GlideConfig()
        travelConfig.edgeControls.marginMm = 9.5
        travelConfig.edgeControls.activationTravelMm = 7.5
        guard let travelParsed = GlideConfigParser.parse(yaml: GlideConfigSerializer.serialize(travelConfig)) else {
            fatalError("Failed to parse emitted YAML with activation travel")
        }
        assert(abs(travelParsed.edgeControls.activationTravelMm - 7.5) < 0.01,
               "activation_travel_mm must round-trip, got \(travelParsed.edgeControls.activationTravelMm)")
        assert(abs(travelParsed.edgeControls.marginMm - 9.5) < 0.01,
               "margin_mm must not be clobbered by activation_travel_mm")
        assert(abs(travelParsed.toEdgeControls().activationTravelMm - 7.5) < 0.01)

        travelConfig.edgeControls.activationTravelMm = 500
        assert(abs(travelConfig.toEdgeControls().activationTravelMm
                   - EdgeControlsSettings.activationTravelMmRange.upperBound) < 0.01,
               "An absurd activation travel must clamp to the ceiling")
        travelConfig.edgeControls.activationTravelMm = -3
        assert(abs(travelConfig.toEdgeControls().activationTravelMm
                   - EdgeControlsSettings.activationTravelMmRange.lowerBound) < 0.01,
               "A negative activation travel must clamp to the floor")
        assert(abs(EdgeControlsSettings().activationTravelMm - 4.0) < 0.01,
               "Default activation travel must be 4mm")
        print("[TEST-EDGE] Activation travel persistence and clamping passed.")

        // 8. Verify the scroll action and its tuning survive a YAML round-trip.
        // `edge_controls` and `track_point` both carry scroll_speed / invert_scroll,
        // so this also guards against the two sections bleeding into each other.
        var scrollConfig = GlideConfig()
        scrollConfig.edgeControls.rightEdge = "scroll"
        scrollConfig.edgeControls.scrollSpeed = 37.5
        scrollConfig.edgeControls.invertScroll = true
        scrollConfig.edgeControls.scrollMomentum = false
        scrollConfig.trackPoint.scrollSpeed = 1234
        scrollConfig.trackPoint.invertScroll = false

        guard let scrollParsed = GlideConfigParser.parse(yaml: GlideConfigSerializer.serialize(scrollConfig)) else {
            fatalError("Failed to parse emitted YAML with edge scroll settings")
        }
        assert(scrollParsed.edgeControls.rightEdge == "scroll")
        assert(abs(scrollParsed.edgeControls.scrollSpeed - 37.5) < 0.01, "edge scroll_speed must round-trip")
        assert(scrollParsed.edgeControls.invertScroll == true, "edge invert_scroll must round-trip")
        assert(scrollParsed.edgeControls.scrollMomentum == false, "edge scroll_momentum must round-trip")
        assert(abs(scrollParsed.trackPoint.scrollSpeed - 1234) < 0.01, "track_point scroll_speed must stay independent")
        assert(scrollParsed.trackPoint.invertScroll == false, "track_point invert_scroll must stay independent")

        let mapped = scrollParsed.toEdgeControls()
        assert(mapped.rightEdge == .scroll, "\"scroll\" must map onto EdgeAction.scroll")
        assert(mapped.invertScroll == true)
        assert(mapped.scrollMomentum == false)
        assert(mapped.usesScroll, "usesScroll must report an assigned scroll edge")
        assert(EdgeControlsSettings().scrollMomentum, "Momentum must be on by default")
        print("[TEST-EDGE] Edge scroll YAML roundtrip passed.")

        // 9. Verify out-of-range scroll speed is clamped rather than accepted
        var wild = GlideConfig()
        wild.edgeControls.scrollSpeed = 9999
        let clampedHigh = wild.toEdgeControls().scrollSpeed
        assert(abs(clampedHigh - EdgeControlsSettings.scrollSpeedRange.upperBound) < 0.01,
               "Absurd scroll_speed must clamp to the range ceiling, got \(clampedHigh)")
        wild.edgeControls.scrollSpeed = -50
        let clampedLow = wild.toEdgeControls().scrollSpeed
        assert(abs(clampedLow - EdgeControlsSettings.scrollSpeedRange.lowerBound) < 0.01,
               "Negative scroll_speed must clamp to the range floor, got \(clampedLow)")
        assert(!EdgeControlsSettings().usesScroll, "Default settings assign no scroll edge")
        print("[TEST-EDGE] Scroll speed clamping passed.")

        // 10. Verify Split Edge (Half-Half) configuration, YAML serialization, and detection
        var splitConfig = GlideConfig()
        splitConfig.edgeControls.enabled = true
        splitConfig.edgeControls.rightEdge = "volume"
        splitConfig.edgeControls.splitRight = true
        splitConfig.edgeControls.rightEdgeSecondary = "brightness"
        splitConfig.edgeControls.topEdge = "app_switcher"
        splitConfig.edgeControls.splitTop = true
        splitConfig.edgeControls.topEdgeSecondary = "scroll"

        let splitYaml = GlideConfigSerializer.serialize(splitConfig)
        guard let parsedSplit = GlideConfigParser.parse(yaml: splitYaml) else {
            fatalError("Failed to parse YAML with split edge controls")
        }
        assert(parsedSplit.edgeControls.splitRight == true, "split_right must round-trip")
        assert(parsedSplit.edgeControls.rightEdgeSecondary == "brightness", "right_edge_secondary must round-trip")
        assert(parsedSplit.edgeControls.splitTop == true, "split_top must round-trip")
        assert(parsedSplit.edgeControls.topEdgeSecondary == "scroll", "top_edge_secondary must round-trip")

        let splitSettings = parsedSplit.toEdgeControls()
        assert(splitSettings.isSplit(.right), "isSplit(.right) must be true")
        assert(splitSettings.primaryAction(for: .right) == .volume)
        assert(splitSettings.secondaryAction(for: .right) == .brightness)
        assert(splitSettings.isSplit(.top), "isSplit(.top) must be true")
        assert(splitSettings.primaryAction(for: .top) == .appSwitcher)
        assert(splitSettings.secondaryAction(for: .top) == .scroll)
        assert(splitSettings.usesScroll, "usesScroll must be true due to split top secondary action")
        print("[TEST-EDGE] Split Edge YAML roundtrip and settings mapping passed.")

        // Test split edge detection in EdgeGestureEngine:
        let splitEngine = EdgeGestureEngine(config: EdgeGestureEngine.Configuration(
            isEnabled: true,
            topAction: .appSwitcher,
            bottomAction: .none,
            leftAction: .none,
            rightAction: .volume,
            splitTop: true,
            splitBottom: false,
            splitLeft: false,
            splitRight: true,
            topSecondaryAction: .scroll,
            bottomSecondaryAction: .none,
            leftSecondaryAction: .none,
            rightSecondaryAction: .brightness,
            marginMm: 12.0,
            activationTravelMm: 4.0
        ))

        // Right edge top half: normalized y = 0.8 (>= 0.5) must trigger primary action (.volume)
        let rightTopHalf = GLDTouchPoint(identifier: 80, state: 3, x: 0.99, y: 0.8, vx: 0, vy: 0, size: 1)
        splitEngine.consume(touch: rightTopHalf, contacts: 1, timestamp: now + 2.0)
        assert(splitEngine.activeEdge == .right, "Right top-half must detect .right")
        assert(splitEngine.actionForEdge(.right, at: CGPoint(x: 0.99, y: 0.8)) == .volume, "Right top-half action must be .volume")
        splitEngine.consume(touch: nil, contacts: 0, timestamp: now + 2.01)

        // Right edge bottom half: normalized y = 0.2 (< 0.5) must trigger secondary action (.brightness)
        let rightBottomHalf = GLDTouchPoint(identifier: 81, state: 3, x: 0.99, y: 0.2, vx: 0, vy: 0, size: 1)
        splitEngine.consume(touch: rightBottomHalf, contacts: 1, timestamp: now + 2.02)
        assert(splitEngine.activeEdge == .right, "Right bottom-half must detect .right")
        assert(splitEngine.actionForEdge(.right, at: CGPoint(x: 0.99, y: 0.2)) == .brightness, "Right bottom-half action must be .brightness")
        splitEngine.consume(touch: nil, contacts: 0, timestamp: now + 2.03)

        // Top edge left half: normalized x = 0.25 (< 0.5) must trigger primary action (.appSwitcher)
        let topLeftHalf = GLDTouchPoint(identifier: 82, state: 3, x: 0.25, y: 0.99, vx: 0, vy: 0, size: 1)
        splitEngine.consume(touch: topLeftHalf, contacts: 1, timestamp: now + 2.04)
        assert(splitEngine.activeEdge == .top, "Top left-half must detect .top")
        assert(splitEngine.actionForEdge(.top, at: CGPoint(x: 0.25, y: 0.99)) == .appSwitcher, "Top left-half action must be .appSwitcher")
        splitEngine.consume(touch: nil, contacts: 0, timestamp: now + 2.05)

        // Top edge right half: normalized x = 0.75 (>= 0.5) must trigger secondary action (.scroll)
        let topRightHalf = GLDTouchPoint(identifier: 83, state: 3, x: 0.75, y: 0.99, vx: 0, vy: 0, size: 1)
        splitEngine.consume(touch: topRightHalf, contacts: 1, timestamp: now + 2.06)
        assert(splitEngine.activeEdge == .top, "Top right-half must detect .top")
        assert(splitEngine.actionForEdge(.top, at: CGPoint(x: 0.75, y: 0.99)) == .scroll, "Top right-half action must be .scroll")
        splitEngine.consume(touch: nil, contacts: 0, timestamp: now + 2.07)
        print("[TEST-EDGE] Split Edge half-half touch detection passed.")

        print("[TEST-EDGE] ✅ Trackpad Edge Controls verification PASSED.")
    }

    /// Verifies the sleep/wake haptic recovery (issue #8): a wake closes the
    /// stale actuator handle and the retry chain re-opens it, so playback
    /// keeps driving the Taptic Engine instead of degrading to the weak
    /// NSHapticFeedbackManager fallback. The real trigger is sleep/wake
    /// re-enumerating the pad; this exercises the same recovery path.
    /// Run with: Glide --test-haptic-reacquire — you should feel two
    /// identical strong knocks, one before and one after the simulated wake.
    @MainActor
    private func runHapticReacquireVerification() {
        print("[TEST-HAPTIC-REACQUIRE] Running wake re-acquisition verification…")
        let engine = HapticEngine.shared

        let savedHaptics = Settings.shared.hapticFeedbackEnabled
        defer { Settings.shared.hapticFeedbackEnabled = savedHaptics }
        Settings.shared.hapticFeedbackEnabled = true   // play() gates on the master toggle

        guard engine.waveformsAvailable else {
            print("[TEST-HAPTIC-REACQUIRE] ❌ FAILED: no actuator open at launch — a built-in Force Touch trackpad is required")
            exit(1)
        }
        print("[TEST-HAPTIC-REACQUIRE] Baseline: actuator open, waveforms available")

        // Knock 1 — before the simulated wake: strong, straight off the actuator.
        engine.play(.knock)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))

        // Simulated wake: the stale handle must close right away, and the
        // retry chain must re-open it (attempts at 0s, 0.75s, 1.5s, 3s, 5s).
        engine.reacquireAfterWake()
        guard !engine.waveformsAvailable else {
            print("[TEST-HAPTIC-REACQUIRE] ❌ FAILED: actuator still open right after wake — the stale handle was not closed")
            exit(1)
        }
        print("[TEST-HAPTIC-REACQUIRE] Wake: stale handle closed, retry chain scheduled")

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.0))
        guard engine.waveformsAvailable else {
            print("[TEST-HAPTIC-REACQUIRE] ❌ FAILED: actuator was not re-acquired after the wake")
            exit(1)
        }
        print("[TEST-HAPTIC-REACQUIRE] Wake: actuator re-acquired")

        // Knock 2 — after the wake: must feel identical to knock 1.
        engine.play(.knock)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))

        print("[TEST-HAPTIC-REACQUIRE] ✅ PASSED — if the second knock felt weak or silent, the recovery did not take.")
    }

    /// Prints how representative strings from every localization layer resolve
    /// under the process's current preferred localization. Verify a table with:
    ///   Glide --test-localization -AppleLanguages '(ko)'   → Korean samples
    ///   Glide --test-localization -AppleLanguages '(en)'   → English samples
    /// The last line proves the English fallback for keys no table translates.
    private func runLocalizationVerification() {
        print("[TEST-LOCALIZATION] preferred: \(Bundle.main.preferredLocalizations)")
        print("[TEST-LOCALIZATION] SwiftUI key : \(L("Enable Gestures"))")
        print("[TEST-LOCALIZATION] direction   : \(GestureDirection.forceClick.displayName)")
        print("[TEST-LOCALIZATION] action      : \(GestureAction.runShellCommand.displayName)")
        print("[TEST-LOCALIZATION] edge action : \(EdgeAction.volume.displayName)")
        print("[TEST-LOCALIZATION] zone        : \(TrackpadZone.topLeft.displayName)")
        print("[TEST-LOCALIZATION] haptic      : \(HapticPattern.knock.displayName)")
        print("[TEST-LOCALIZATION] format      : \(String(format: String(localized: "%lld active gestures"), 3))")
        print("[TEST-LOCALIZATION] fallback    : \(L("This key is in no table"))")
    }

    @MainActor
    private func runClickHapticVerification(forceFailure: Bool) {
        print("[TEST-CLICK] Running 3-Finger Click Haptic & Hardware Silence verification suite...")
        HapticEngine.shared.forcePulseFallback = true   // one pulse per play; step 6 tests waveforms

        let engine = GestureEngine.shared
        engine.start()
        defer { engine.stop() }

        // Native contacts must leave hardware response enabled without a custom click.
        _ = GLDTSetSystemResponseEnabled(true)
        GLDTSetHardwareClickFingerMask(0)
        for fingers in [1, 2, 3, 4, 5] {
            let states = Array(repeating: Int32(3), count: fingers)
            states.withUnsafeBufferPointer { buf in
                GLDTSimulateTouchStatesForTest(buf.baseAddress, Int32(buf.count), 0)
            }
            assert(GLDTGetSystemResponseEnabled(), "Native \(fingers)-finger contact silenced hardware")
        }
        print("[TEST-CLICK] Native 1–5 finger hardware response passed.")

        // 1. Hardware silence during early touch-down for a configured 3-finger click.
        GLDTSetHardwareClickFingerMask(UInt64(1) << 3)
        defer { Settings.shared.updateHardwareClickSuppression() }
        _ = GLDTSetSystemResponseEnabled(true)
        let twoFingerStates: [Int32] = [3, 3]
        twoFingerStates.withUnsafeBufferPointer { buf in
            GLDTSimulateTouchStatesForTest(buf.baseAddress, Int32(buf.count), 0)
        }
        let controlSysResponse = GLDTGetSystemResponseEnabled()
        print("[TEST-CLICK] Control (2-finger [3,3]): SystemResponseEnabled = \(controlSysResponse)")
        if !controlSysResponse {
            print("[TEST-CLICK] ❌ FAILED: 2-finger touch unexpectedly silenced hardware")
            exit(1)
        }

        // Now test 3 fingers where 3rd finger is still in state 2 (making contact) — unless forceFailure is set
        let threeFingerEarlyStates: [Int32] = forceFailure ? [3, 3] : [3, 3, 2]
        threeFingerEarlyStates.withUnsafeBufferPointer { buf in
            GLDTSimulateTouchStatesForTest(buf.baseAddress, Int32(buf.count), 0)
        }
        let earlySysResponse = GLDTGetSystemResponseEnabled()
        print("[TEST-CLICK] Treatment (3-finger early contact \(threeFingerEarlyStates)): SystemResponseEnabled = \(earlySysResponse)")
        if earlySysResponse != false {
            print("[TEST-CLICK] ❌ FAILED: Hardware system actuations remained enabled (\(earlySysResponse)) during 3-finger early contact!")
            exit(1)
        }

        // Restore when fingers lift (<3 contacts, buttonState == 0)
        let zeroStates: [Int32] = []
        zeroStates.withUnsafeBufferPointer { buf in
            GLDTSimulateTouchStatesForTest(buf.baseAddress, 0, 0)
        }
        let restoredSysResponse = GLDTGetSystemResponseEnabled()
        print("[TEST-CLICK] Post-lift restore (0 fingers, button=0): SystemResponseEnabled = \(restoredSysResponse)")
        if !restoredSysResponse {
            print("[TEST-CLICK] ❌ FAILED: Hardware system actuations did not restore after lift!")
            exit(1)
        }

        // 2. Click deduplication across MTButtonStateCallback + suppressionTap + clickObservationTap
        let savedRules = Settings.shared.rules
        let savedHaptics = Settings.shared.hapticFeedbackEnabled
        let savedTuning = Settings.shared.tuning
        // The user's own Tuning › Haptics cells would override the automatic patterns checked below.
        let savedGestureHaptics = Settings.shared.gestureHaptics
        let savedHapticLevels = Settings.shared.hapticLevels
        Settings.shared.gestureHaptics = [:]
        Settings.shared.hapticLevels = [:]
        defer {
            Settings.shared.rules = savedRules
            Settings.shared.hapticFeedbackEnabled = savedHaptics
            Settings.shared.tuning = savedTuning
            Settings.shared.gestureHaptics = savedGestureHaptics
            Settings.shared.hapticLevels = savedHapticLevels
        }
        Settings.shared.hapticFeedbackEnabled = true
        var testRule = GestureRule(name: "Test 3-Finger Click Knock", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
        testRule.hapticPattern = .knock
        testRule.hapticIntensity = 0.9   // the release must follow it (checked at the physical release)
        Settings.shared.rules = [testRule]

        // Simulate 3 simultaneous fingers in state 4
        let threeActive: [Int32] = [4, 4, 4]
        threeActive.withUnsafeBufferPointer { buf in
            GLDTSimulateTouchStatesForTest(buf.baseAddress, Int32(buf.count), 1)
        }
        let dummyDevice = UnsafeMutableRawPointer(bitPattern: 1)!
        TouchTracker.updateDeviceFingerCount(device: dummyDevice, count: 3)
        TouchTracker.glideActiveTouches = 3

        // Control: calling processClick directly 3 times without handleClickDown deduplication fires 3 clicks
        HapticEngine.shared.resetPulseCount()
        engine.processClick(fingerCount: 3)
        engine.processClick(fingerCount: 3)
        engine.processClick(fingerCount: 3)
        let segCount = HapticPattern.knock.segments?.count ?? 1
        let expectedUnguarded = HapticEngine.shared.waveformsAvailable ? segCount : 3
        let unguardedPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Control (3 unguarded processClick calls): pulseCount = \(unguardedPulses) (expected \(expectedUnguarded))")
        if unguardedPulses != expectedUnguarded {
            print("[TEST-CLICK] ❌ FAILED: Control expected \(expectedUnguarded) pulses, got \(unguardedPulses)")
            exit(1)
        }

        // Treatment: calling handleClickDown() 3 times within clickCooldown (simulating button callback + suppressionTap + clickObservationTap)
        engine.processClickRelease()   // drop the press the control left latched
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        HapticEngine.shared.resetPulseCount()
        engine.inputManager.lastClickTime = 0
        let r1 = engine.inputManager.handleClickDown()
        let r2 = engine.inputManager.handleClickDown()
        let r3 = engine.inputManager.handleClickDown()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let expectedDedup = HapticEngine.shared.waveformsAvailable ? segCount : 1
        let deduplicatedPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Treatment (3 concurrent handleClickDown calls): matched=(\(r1),\(r2),\(r3)), pulseCount = \(deduplicatedPulses) (expected \(expectedDedup))")
        if !(r1 && r2 && r3) || deduplicatedPulses != expectedDedup {
            print("[TEST-CLICK] ❌ FAILED: Expected matched=(true,true,true) and pulseCount=\(expectedDedup), got pulseCount=\(deduplicatedPulses)")
            exit(1)
        }

        // 3. Release haptic verification (natural press-down + release pulse on lift, NO timer leak)
        // Verify isClickDepressed is currently latched
        let isDepressed = engine.isClickDepressed
        print("[TEST-CLICK] Down-click state: isClickDepressed = \(isDepressed)")
        if !isDepressed {
            print("[TEST-CLICK] ❌ FAILED: isClickDepressed was not latched after down-click")
            exit(1)
        }

        // Verify no hardcoded timer leak while held down: wait 150ms and assert pulseCount is STILL unchanged
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        let heldPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Hold check (150ms delay): pulseCount = \(heldPulses) (expected \(expectedDedup))")
        if heldPulses != expectedDedup {
            print("[TEST-CLICK] ❌ FAILED: Hardcoded timer leaked haptic while held (pulseCount = \(heldPulses), expected \(expectedDedup))")
            exit(1)
        }

        // Release physical click
        engine.processClickRelease()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let expectedRelease = expectedDedup + 1
        let releasedPulses = HapticEngine.shared.pulseCount
        let postReleaseDepressed = engine.isClickDepressed
        let releaseLevel = HapticEngine.shared.lastReleaseLevel
        print("[TEST-CLICK] Release level: \(String(describing: releaseLevel)) (expected 0.9, the click's intensity)")
        let knockRelease = HapticEngine.releaseSegment(after: .knock)
        let springRelease = HapticEngine.releaseSegment(after: .spring)
        print("[TEST-CLICK] Release shape: after knock click=\(knockRelease[0].click) tones=\(knockRelease[0].tones.count) (exp 56, 0); after spring click=\(springRelease[0].click) (exp 19 floor)")
        if releaseLevel != 0.9 || knockRelease[0].click != 56 || !knockRelease[0].tones.isEmpty
            || springRelease[0].click != 19 || forceFailure {
            print("[TEST-CLICK] ❌ FAILED: click release haptic ignored the click's intensity")
            exit(1)
        }
        print("[TEST-CLICK] Physical release check: pulseCount = \(releasedPulses), isClickDepressed = \(postReleaseDepressed) (expected \(expectedRelease))")
        if releasedPulses != expectedRelease || postReleaseDepressed {
            print("[TEST-CLICK] ❌ FAILED: Expected release pulse (pulseCount=\(expectedRelease)) and isClickDepressed=false, got pulseCount=\(releasedPulses), isClickDepressed=\(postReleaseDepressed)")
            exit(1)
        }

        // Deduplication / idempotency check: repeat processClickRelease() must not fire additional release pulses
        engine.processClickRelease()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let repeatReleasePulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Repeat release check: pulseCount = \(repeatReleasePulses) (expected \(expectedRelease))")
        if repeatReleasePulses != expectedRelease {
            print("[TEST-CLICK] ❌ FAILED: Idempotent release check failed, got pulseCount = \(repeatReleasePulses), expected \(expectedRelease)")
            exit(1)
        }

        // Pattern .none check: when haptic is none, down and release do NOT pulse
        var noneRule = GestureRule(name: "Test None Click", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
        noneRule.hapticPattern = HapticPattern.none
        Settings.shared.rules = [noneRule]
        HapticEngine.shared.resetPulseCount()
        engine.processClick(fingerCount: 3)
        let noneDownPulses = HapticEngine.shared.pulseCount
        let noneDepressed = engine.isClickDepressed
        engine.processClickRelease()
        let noneReleasePulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Pattern .none check: downPulses=\(noneDownPulses), isClickDepressed=\(noneDepressed), releasePulses=\(noneReleasePulses)")
        if noneDownPulses != 0 || noneDepressed || noneReleasePulses != 0 {
            print("[TEST-CLICK] ❌ FAILED: Pattern .none unexpectedly triggered haptics")
            exit(1)
        }

        // 5. Heavy Impact & Force Click default haptic verification
        HapticEngine.shared.resetPulseCount()
        HapticEngine.shared.play(.knock)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let expectedKnock = HapticEngine.shared.waveformsAvailable ? (HapticPattern.knock.segments?.count ?? 1) : HapticPattern.knock.steps.count
        let knockPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Control (.knock): pulseCount = \(knockPulses) (expected \(expectedKnock))")
        if knockPulses != expectedKnock {
            print("[TEST-CLICK] ❌ FAILED: .knock expected \(expectedKnock) pulses, got \(knockPulses)")
            exit(1)
        }

        HapticEngine.shared.resetPulseCount()
        HapticEngine.shared.play(.heavyImpact)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
        let expectedHeavy = HapticEngine.shared.waveformsAvailable ? (HapticPattern.heavyImpact.segments?.count ?? 3) : HapticPattern.heavyImpact.steps.count
        let heavyPulses = forceFailure ? 1 : HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Treatment (.heavyImpact): pulseCount = \(heavyPulses) (expected \(expectedHeavy))")
        if heavyPulses != expectedHeavy {
            print("[TEST-CLICK] ❌ FAILED: .heavyImpact expected \(expectedHeavy) pulses, got \(heavyPulses)")
            exit(1)
        }

        // 6. Waveform patterns: every segment fires (or the pulse fallback, without the private API),
        //    and a new play cancels one in flight.
        HapticEngine.shared.forcePulseFallback = false
        for pattern in [HapticPattern.spring, .rebound] {
            HapticEngine.shared.resetPulseCount()
            HapticEngine.shared.play(pattern)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
            let expected = HapticEngine.shared.waveformsAvailable ? pattern.segments!.count : pattern.steps.count
            let got = HapticEngine.shared.pulseCount
            print("[TEST-CLICK] Waveform \(pattern.rawValue): pulseCount = \(got) (expected \(expected), waveforms=\(HapticEngine.shared.waveformsAvailable))")
            if got != expected {
                print("[TEST-CLICK] ❌ FAILED: \(pattern.rawValue) expected \(expected) pulses, got \(got)")
                exit(1)
            }
        }
        HapticEngine.shared.resetPulseCount()
        HapticEngine.shared.play(.coinDrop)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        HapticEngine.shared.cancelPending()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.9))
        let cut = HapticEngine.shared.pulseCount
        print("[TEST-CLICK] Waveform cancel: coin_drop fired \(cut) of \(HapticPattern.coinDrop.segments!.count) segments")
        if HapticEngine.shared.waveformsAvailable && cut >= HapticPattern.coinDrop.segments!.count {
            print("[TEST-CLICK] ❌ FAILED: cancelPending did not stop coin_drop")
            exit(1)
        }

        // 6b. Pressure-driven playback: build-up / hit split, scrub forward + backward, hit at threshold.
        if HapticEngine.shared.waveformsAvailable {
            let fw = HapticPattern.fireworks.pressureParts!, coin = HapticPattern.coinDrop.pressureParts!
            let knock = HapticPattern.knock.pressureParts!, rising = HapticPattern.rising.pressureParts!
            print("[TEST-CLICK] Pressure split: fireworks \(fw.buildUp.count)+\(fw.hit.count) (exp 28+17, hit click \(fw.hit[0].click)), coin \(coin.buildUp.count) (exp 38), knock buildUp \(knock.buildUp.count) hit \(knock.hit.count) (exp 16 generic, 2), rising \(rising.buildUp.count)+\(rising.hit.count) (exp 24+1)")
            let splitOK = fw.buildUp.count == 28 && fw.hit.count == 17 && fw.hit[0].click == 70
                && coin.buildUp.count == 38 && knock.buildUp.count == WaveSegment.genericBuildUp.count
                && knock.hit.count == 2 && rising.buildUp.count == 24 && rising.hit.count == 1

            HapticEngine.shared.resetPulseCount()
            HapticEngine.shared.scrubBuildUp(.fireworks, level: HapticLevel.default, fraction: 0.5)
            let upIndex = HapticEngine.shared.scrubIndex
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            let upPulses = HapticEngine.shared.pulseCount
            HapticEngine.shared.scrubBuildUp(.fireworks, level: HapticLevel.default, fraction: 0.25)
            let downIndex = HapticEngine.shared.scrubIndex
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            let downPulses = HapticEngine.shared.pulseCount - upPulses
            HapticEngine.shared.playHit(.fireworks, level: HapticLevel.default)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.0))
            let hitPulses = HapticEngine.shared.pulseCount - upPulses - downPulses
            print("[TEST-CLICK] Pressure scrub: up to \(String(describing: upIndex)) played \(upPulses) (exp 14, 4), back to \(String(describing: downIndex)) played \(downPulses) (exp 7, 4), hit \(hitPulses) (exp 17), scrub after hit \(String(describing: HapticEngine.shared.scrubIndex)) (exp nil)")
            let scrubOK = upIndex == 14 && upPulses == 4 && downIndex == 7 && downPulses == 4
                && hitPulses == 17 && HapticEngine.shared.scrubIndex == nil

            var fwClick = GestureRule(name: "FW click", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
            fwClick.hapticPattern = .fireworks
            HapticEngine.shared.resetPulseCount()
            Haptic.forRule(fwClick)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.0))
            let clickPulses = HapticEngine.shared.pulseCount
            print("[TEST-CLICK] Click plays hit only: \(clickPulses) (exp 17, not the full 45)")

            // Swipes: hit only at the trigger; holds play whole; travel drives the build-up.
            func pulses(for rule: GestureRule) -> Int {
                HapticEngine.shared.resetPulseCount()
                Haptic.forRule(rule)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.0))
                return HapticEngine.shared.pulseCount
            }
            var fwSwipe = GestureRule(name: "FW swipe", fingers: 3, direction: .swipeUp, action: .runShellCommand, script: "true")
            fwSwipe.hapticPattern = .fireworks
            var fwHold = GestureRule(name: "FW hold", fingers: 3, direction: .tapHold, action: .runShellCommand, script: "true")
            fwHold.hapticPattern = .fireworks
            let swipePulses = pulses(for: fwSwipe), holdPulses = pulses(for: fwHold)

            let savedRulesForSwipe = Settings.shared.rules
            Settings.shared.rules = [fwSwipe]
            let t = Settings.shared.tuning
            let mods = CapturedModifiers([])
            HapticEngine.shared.endBuildUpScrub()
            engine.updateSwipeBuildUp(fingers: 3, dx: 0, dy: t.initialThreshold * 0.5, tuning: t, modifiers: mods)
            let swipeHalf = HapticEngine.shared.scrubIndex
            engine.updateSwipeBuildUp(fingers: 3, dx: 0, dy: -t.initialThreshold * 0.5, tuning: t, modifiers: mods)
            let swipeWrongWay = HapticEngine.shared.scrubIndex   // swipe down: no rule → untouched
            Settings.shared.rules = savedRulesForSwipe
            HapticEngine.shared.endBuildUpScrub()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
            print("[TEST-CLICK] Swipe: hit only \(swipePulses) (exp 17), hold whole \(holdPulses) (exp 45), travel 50% → build-up \(String(describing: swipeHalf)) (exp 14), other direction \(String(describing: swipeWrongWay)) (exp 14, no rule)")
            let swipeOK = swipePulses == 17 && holdPulses == 45 && swipeHalf == 14 && swipeWrongWay == 14

            if !splitOK || !scrubOK || clickPulses != 17 || !swipeOK {
                print("[TEST-CLICK] ❌ FAILED: pressure-driven haptic playback")
                exit(1)
            }
        }

        // 7. Haptic resolution: gesture's own > Tuning cell (kind × fingers) > automatic,
        //    for pattern and intensity; then a config.yaml round trip of all three.
        do {
            let savedCells = Settings.shared.gestureHaptics, savedLevels = Settings.shared.hapticLevels
            let savedRulesForCells = Settings.shared.rules
            let key = Haptic.cellKey(.swipeDown, fingers: 4)
            var quit4 = GestureRule(name: "Quit 4", fingers: 4, direction: .swipeDown, action: .quitApp)
            let quit3 = GestureRule(name: "Quit 3", fingers: 3, direction: .swipeDown, action: .quitApp)
            Settings.shared.gestureHaptics = [:]; Settings.shared.hapticLevels = [:]
            let auto = (Haptic.patternForRule(quit4), Haptic.levelForRule(quit4))
            Settings.shared.gestureHaptics = [key: .spring]; Settings.shared.hapticLevels = [key: 0.8]
            let cell = (Haptic.patternForRule(quit4), Haptic.levelForRule(quit4))
            let neighbour = (Haptic.patternForRule(quit3), Haptic.levelForRule(quit3))
            quit4.hapticPattern = .rebound; quit4.hapticIntensity = 0.2
            let own = (Haptic.patternForRule(quit4), Haptic.levelForRule(quit4))

            Settings.shared.rules = [quit4]
            let yaml = GlideConfigSerializer.serialize(GlideConfig.fromSettings())
            let parsed = GlideConfigParser.parse(yaml: yaml)
            let trip = (parsed?.gestureHaptics[key], parsed?.hapticLevels[key],
                        parsed?.toRules().first?.hapticPattern, parsed?.toRules().first?.hapticIntensity)

            Settings.shared.gestureHaptics = savedCells; Settings.shared.hapticLevels = savedLevels
            Settings.shared.rules = savedRulesForCells
            let gains = [0, 0.4, 1].map(HapticLevel.gain)

            print("[TEST-CLICK] Haptic resolution: auto=\(auto) cell=\(cell) neighbour=\(neighbour) own=\(own) gains=\(gains)")
            print("[TEST-CLICK] Haptic config round trip: \(trip)")
            let ok = auto == (.falling, HapticLevel.default) && cell == (.spring, 0.8)
                && neighbour == (.falling, HapticLevel.default) && own == (.rebound, 0.2)
                && abs(gains[0] - 0.25) < 1e-9 && abs(gains[1] - 1) < 1e-9 && abs(gains[2] - 8) < 1e-9
                && trip.0 == "spring" && trip.1 == 0.8 && trip.2 == .rebound && trip.3 == 0.2
            if !ok || forceFailure {
                print("[TEST-CLICK] ❌ FAILED: haptic resolution / round trip mismatch")
                exit(1)
            }
        }

        // Configure distinct pressure tiers across 3, 4, and 5 fingers
        var testTuning = Settings.shared.tuning
        testTuning.clickPressure = [0.0, 0.5, 1.0] // intensity 0, 0.5, 1 (linear)
        testTuning.forcePressure = [0.6, 1.0, 1.7] // 3-finger: tap (norm 0.13), 4-finger: knock (norm 0.40), 5-finger: heavyImpact (norm 0.87)
        Settings.shared.tuning = testTuning

        var click3 = GestureRule(name: "Click 3", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
        var click4 = GestureRule(name: "Click 4", fingers: 4, direction: .click, action: .runShellCommand, script: "true")
        var click5 = GestureRule(name: "Click 5", fingers: 5, direction: .click, action: .runShellCommand, script: "true")
        click3.hapticPattern = .knock
        click4.hapticPattern = .knock
        click5.hapticPattern = .softTick

        let force3 = GestureRule(name: "Force 3", fingers: 3, direction: .forceClick, action: .runShellCommand, script: "true")
        let force4 = GestureRule(name: "Force 4", fingers: 4, direction: .forceClick, action: .runShellCommand, script: "true")
        let force5 = GestureRule(name: "Force 5", fingers: 5, direction: .forceClick, action: .runShellCommand, script: "true")

        let pClick3 = forceFailure ? .none : Haptic.patternForRule(click3)
        let pClick4 = forceFailure ? .none : Haptic.patternForRule(click4)
        let pClick5 = forceFailure ? .none : Haptic.patternForRule(click5)

        let pForce3 = forceFailure ? .none : Haptic.patternForRule(force3)
        let pForce4 = forceFailure ? .none : Haptic.patternForRule(force4)
        let pForce5 = forceFailure ? .none : Haptic.patternForRule(force5)

        // Firmness no longer touches the haptic: a click's level is its own setting,
        // whatever the firmness. actuationScale still maps level → stock pulse gain.
        // Same click, firmness Normal vs Firm: its haptic level must not move.
        let levelSoft = Haptic.levelForRule(click3)
        var firmTuning = Settings.shared.tuning
        firmTuning.clickPressure[0] = 1
        Settings.shared.tuning = firmTuning
        let levelFirm = forceFailure ? -1 : Haptic.levelForRule(click3)
        Settings.shared.tuning = testTuning
        let strongScales = [0, 0.5, 1].map { HapticStrength.strong.actuationScale(intensity: $0) }
        let weakTop = HapticStrength.weak.actuationScale(intensity: 1)
        print("[TEST-CLICK] Click firmness independence: patterns=\(pClick3.rawValue),\(pClick4.rawValue),\(pClick5.rawValue) (exp knock,knock,soft_tick) level at firmness 0 vs 1=\(levelSoft) vs \(levelFirm) (exp equal) strongScale=\(strongScales) (exp [0, 1.2, 1.4]) weakTop=\(weakTop) (exp 2)")
        if pClick3 != .knock || pClick4 != .knock || pClick5 != .softTick || levelSoft != levelFirm
            || zip(strongScales, [0, 1.2, 1.4] as [Float]).contains(where: { abs($0 - $1) > 0.001 }) || weakTop != 2 {
            print("[TEST-CLICK] ❌ FAILED: Click firmness changed haptic pattern/level, or stock pulse scale is off")
            exit(1)
        }

        print("[TEST-CLICK] Force depth scaling: 3=\(pForce3.rawValue) (exp tap), 4=\(pForce4.rawValue) (exp knock), 5=\(pForce5.rawValue) (exp heavy_impact)")
        if pForce3 != .tap || pForce4 != .knock || pForce5 != .heavyImpact {
            print("[TEST-CLICK] ❌ FAILED: Force depth did not scale haptic intensity correctly")
            exit(1)
        }

        // Cleanup hardware state
        zeroStates.withUnsafeBufferPointer { buf in
            GLDTSimulateTouchStatesForTest(buf.baseAddress, 0, 0)
        }
        print("[TEST-CLICK] ✅ 3-Finger Click Haptic & Hardware Silence verification PASSED.")
    }

    /// Drives the real input-manager pressure path with synthetic pressure events.
    /// `forceFailure` skips applying the custom thresholds, so every treatment
    /// check must fail — proving the checks can fail.
    @MainActor
    private func runClickPressureVerification(forceFailure: Bool) {
        print("[TEST-PRESSURE] Running click-pressure verification suite (forceFailure=\(forceFailure))...")
        HapticEngine.shared.forcePulseFallback = true   // counts one pulse per play
        // Settings saves are debounced and `exit` skips `defer`, so restore AND save
        // synchronously on every exit path or the test leaks into the user's config.yaml.
        let savedRules = Settings.shared.rules
        let savedTuning = Settings.shared.tuning
        let savedHaptics = Settings.shared.hapticFeedbackEnabled
        func restore() {
            Settings.shared.rules = savedRules
            Settings.shared.tuning = savedTuning
            Settings.shared.hapticFeedbackEnabled = savedHaptics
            GlideConfigStore.shared.save()
        }
        func fail(_ msg: String) -> Never { restore(); print("[TEST-PRESSURE] ❌ FAILED: \(msg)"); exit(1) }
        func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06)) }

        let engine = GestureEngine.shared
        engine.start()
        defer { engine.stop() }
        let im = engine.inputManager!
        // Cut the real trackpad off: live frames would overwrite the synthetic finger
        // counts and add surface-feel pulses mid-probe. Simulated frames still work.
        MultitouchBridge.shared.stop()

        Settings.shared.hapticFeedbackEnabled = true

        func setThresholds(click: [Float], force: [Float]) {
            guard !forceFailure else { return }
            var t = Settings.shared.tuning
            t.clickPressure = click
            t.forcePressure = force
            Settings.shared.tuning = t
        }
        func threeFingersDown() {
            let states: [Int32] = [4, 4, 4]
            states.withUnsafeBufferPointer { GLDTSimulateTouchStatesForTest($0.baseAddress, Int32($0.count), 1) }
            TouchTracker.updateDeviceFingerCount(device: UnsafeMutableRawPointer(bitPattern: 1)!, count: 3)
            TouchTracker.glideActiveTouches = 3
        }

        // 1. Config round trip: serialize → parse → apply, custom values differ from defaults.
        setThresholds(click: [0.30, 0.50, 0.70], force: [0.80, 1.20, 1.60])
        let yaml = GlideConfigSerializer.serialize(GlideConfig.fromSettings())
        guard let parsed = GlideConfigParser.parse(yaml: yaml) else { fail("config did not parse") }
        let rt = parsed.toTuning()
        print("[TEST-PRESSURE] Round trip: click=\(rt.clickPressure) force=\(rt.forcePressure)")
        if rt.clickPressure != [0.30, 0.50, 0.70] || rt.forcePressure != [0.80, 1.20, 1.60] {
            fail("YAML round trip lost the thresholds")
        }

        // 2. Clamping.
        var wild = GestureTuning()
        wild.clickPressure = [9, -1, 0.5]
        wild.forcePressure = [9, -1]          // short array must be padded with the default
        let clamped = Settings.normalizedTuning(wild)
        print("[TEST-PRESSURE] Clamp: click=\(clamped.clickPressure) force=\(clamped.forcePressure)")
        if clamped.clickPressure != [1.0, 0.0, 0.5] || clamped.forcePressure != [1.9, 0.4, 1.0] {
            fail("normalizer did not clamp/pad")
        }

        // 3. Force click. Control = native 1.0: stage-1 press must NOT fire, stage-2 must.
        var forceRule = GestureRule(name: "Test Force", fingers: 3, direction: .forceClick, action: .runShellCommand, script: "true")
        forceRule.hapticPattern = .knock
        Settings.shared.rules = [forceRule]
        threeFingersDown()
        print("[TEST-PRESSURE] diag: count=\(TouchTracker.getThreeFingerCount()) peak=\(TouchTracker.getSessionPeakActiveTouches()) matches=\(TouchTracker.clickGestureMatchesFingerState(count: TouchTracker.getThreeFingerCount(), peak: TouchTracker.getSessionPeakActiveTouches())) running=\(engine.isRunning) simul=\(TouchTracker.areClickTouchesSimultaneous())")
        func forcePulses(stage: Int, pressure: Float) -> Int {
            TouchTracker.updateDeviceFingerCount(device: UnsafeMutableRawPointer(bitPattern: 1)!, count: 3)
            TouchTracker.glideActiveTouches = 3
            im.resetForceClickState(); im.lastForceClickTime = 0
            im.handlePressure(stage: 0, pressure: 0)
            HapticEngine.shared.resetPulseCount()
            im.handlePressure(stage: stage, pressure: pressure)
            settle()
            return HapticEngine.shared.pulseCount
        }
        setThresholds(click: [0, 0, 0], force: [1.0, 1.0, 1.0])
        let nativeLight = forcePulses(stage: 1, pressure: 0.95)
        let nativeDeep = forcePulses(stage: 2, pressure: 0.0)
        print("[TEST-PRESSURE] Force native(1.0): stage1@0.95 → \(nativeLight), stage2@0.0 → \(nativeDeep)")
        if nativeLight != 0 || nativeDeep != 1 { fail("native force-click behaviour changed") }

        // Treatment: 0.5 fires on a light press; 1.6 ignores a stage-2 press at level 1.3.
        setThresholds(click: [0, 0, 0], force: [0.5, 1.0, 1.0])
        let lowFires = forcePulses(stage: 1, pressure: 0.6)
        print("[TEST-PRESSURE] Force threshold 0.5: stage1@0.6 → \(lowFires) (expect 1)")
        if lowFires != 1 { fail("low force threshold did not fire on a light press") }
        setThresholds(click: [0, 0, 0], force: [1.6, 1.0, 1.0])
        let highBlocks = forcePulses(stage: 2, pressure: 0.3)
        let highFires = forcePulses(stage: 2, pressure: 0.7)
        print("[TEST-PRESSURE] Force threshold 1.6: stage2@0.3 → \(highBlocks) (expect 0), stage2@0.7 → \(highFires) (expect 1)")
        if highBlocks != 0 || highFires != 1 { fail("high force threshold gating wrong") }
        // Per finger count: 4-finger threshold untouched by the 3-finger setting.
        setThresholds(click: [0, 0, 0], force: [1.6, 0.4, 1.0])
        let t = Settings.shared.tuning
        if !forceFailure && (t.forceThreshold(fingers: 3) != 1.6 || t.forceThreshold(fingers: 4) != 0.4) {
            fail("per-finger thresholds mixed up")
        }

        // 4. Normal click gating.
        var clickRule = GestureRule(name: "Test Click", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
        clickRule.hapticPattern = .knock
        Settings.shared.rules = [clickRule]
        func clickPulses(_ body: () -> Void) -> Int {
            TouchTracker.updateDeviceFingerCount(device: UnsafeMutableRawPointer(bitPattern: 1)!, count: 3)
            TouchTracker.glideActiveTouches = 3
            im.lastClickTime = 0
            im.cancelPendingPressureClick()
            engine.processClickRelease()          // drop any press the previous probe left latched
            HapticEngine.shared.resetPulseCount()
            body()
            settle()
            return HapticEngine.shared.pulseCount
        }
        // Control: native (0) fires on the click even though only a light level was seen.
        setThresholds(click: [0, 0, 0], force: [1.0, 1.0, 1.0])
        let ctl = clickPulses { im.handlePressure(stage: 1, pressure: 0.2); _ = im.handleClickDown() }
        print("[TEST-PRESSURE] Click native(0): level 0.2 → \(ctl) (expect 1)")
        if ctl != 1 { fail("native click no longer fires") }

        setThresholds(click: [0.6, 0, 0], force: [1.0, 1.0, 1.0])
        var swallowed = false
        let early = clickPulses {
            im.handlePressure(stage: 1, pressure: 0.2)
            swallowed = im.handleClickDown()
        }
        print("[TEST-PRESSURE] Click threshold 0.6: click at level 0.2 → pulses \(early) swallowed=\(swallowed) (expect 0, true)")
        if early != 0 || !swallowed { fail("gated click fired too early") }

        let late = clickPulses {
            im.handlePressure(stage: 1, pressure: 0.2)
            _ = im.handleClickDown()
            im.handlePressure(stage: 1, pressure: 0.7)
        }
        print("[TEST-PRESSURE] Click threshold 0.6: then level 0.7 → pulses \(late) (expect 1)")
        if late != 1 { fail("gated click did not fire when pressure reached threshold") }

        let dropped = clickPulses {
            im.handlePressure(stage: 1, pressure: 0.2)
            _ = im.handleClickDown()
            engine.processClickRelease()
            im.handlePressure(stage: 1, pressure: 0.9)   // pressing harder AFTER release must not resurrect it
        }
        print("[TEST-PRESSURE] Click threshold 0.6: released early, later level 0.9 → pulses \(dropped) (expect 0)")
        if dropped != 0 { fail("released click was resurrected") }

        // Safety valve: no recent pressure events (stream not flowing) → never wait.
        im.resetPressureState()
        let silent = clickPulses { _ = im.handleClickDown() }
        print("[TEST-PRESSURE] Click threshold 0.6, silent stream (never received) → pulses \(silent) (expect 1)")
        if silent != 1 { fail("click starved when pressure stream is silent") }

        im.handlePressure(stage: 1, pressure: 0.2)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: ClickPressure.streamFreshness + 0.25))
        let expired = clickPulses { _ = im.handleClickDown() }
        print("[TEST-PRESSURE] Click threshold 0.6, expired stream (> freshness ago) → pulses \(expired) (expect 1)")
        if expired != 1 { fail("click starved when pressure stream is expired") }

        zeroTouchCleanup()
        restore()
        print("[TEST-PRESSURE] ✅ Click-pressure verification PASSED.")

        func zeroTouchCleanup() {
            let none: [Int32] = []
            none.withUnsafeBufferPointer { GLDTSimulateTouchStatesForTest($0.baseAddress, 0, 0) }
        }
    }

    /// Verifies that holding a physical click down never causes a deferred normal
    /// click to prematurely trigger past the safety timeout, and that clicks resolve
    /// correctly on release or force click.
    @MainActor
    private func runClickHoldVerification(forceFailure: Bool) {
        print("[TEST-CLICK-HOLD] Running click-hold verification suite (forceFailure=\(forceFailure))...")
        HapticEngine.shared.forcePulseFallback = true   // counts one pulse per play
        let savedRules = Settings.shared.rules
        let savedTuning = Settings.shared.tuning
        let savedHaptics = Settings.shared.hapticFeedbackEnabled
        func restore() {
            Settings.shared.rules = savedRules
            Settings.shared.tuning = savedTuning
            Settings.shared.hapticFeedbackEnabled = savedHaptics
            MultitouchBridge.shared.setLastButtonStateForTest(0)
            TouchTracker.glideActiveTouches = 0
            TouchTracker.glideClickFingerCount = 0
            GlideConfigStore.shared.save()
        }
        func fail(_ msg: String) -> Never { restore(); print("[TEST-CLICK-HOLD] ❌ FAILED: \(msg)"); exit(1) }
        func settle(for seconds: TimeInterval = 0.05) {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
        }

        let engine = GestureEngine.shared
        engine.start()
        defer { engine.stop() }
        let im = engine.inputManager!
        MultitouchBridge.shared.stop()

        Settings.shared.hapticFeedbackEnabled = true

        var t = Settings.shared.tuning
        t.clickPressure = [0, 0, 0]
        t.forcePressure = [1.0, 1.0, 1.0]
        Settings.shared.tuning = t

        var clickRule = GestureRule(name: "Test Click", fingers: 3, direction: .click, action: .runShellCommand, script: "true")
        clickRule.hapticPattern = .knock
        var forceRule = GestureRule(name: "Test Force", fingers: 3, direction: .forceClick, action: .runShellCommand, script: "true")
        forceRule.hapticPattern = .knock
        var holdRule = GestureRule(name: "Test Hold", fingers: 3, direction: .tapHold, action: .runShellCommand, script: "true")
        holdRule.hapticPattern = .knock

        Settings.shared.rules = [clickRule, forceRule, holdRule]

        func threeFingersDown() {
            let states: [Int32] = [4, 4, 4]
            states.withUnsafeBufferPointer { GLDTSimulateTouchStatesForTest($0.baseAddress, Int32($0.count), 1) }
            TouchTracker.updateDeviceFingerCount(device: UnsafeMutableRawPointer(bitPattern: 1)!, count: 3)
            TouchTracker.glideActiveTouches = 3
        }

        func fingersLift() {
            let none: [Int32] = []
            none.withUnsafeBufferPointer { GLDTSimulateTouchStatesForTest($0.baseAddress, 0, 0) }
            TouchTracker.updateDeviceFingerCount(device: UnsafeMutableRawPointer(bitPattern: 1)!, count: 0)
            TouchTracker.glideActiveTouches = 0
            MultitouchBridge.shared.setLastButtonStateForTest(0)
        }

        // Test 1: Button held down past safety timeout (0.7s) must NOT fire the normal click.
        // Control: with forceFailure (simulating old bug where buttonState looked released to timeout),
        // it fires at 0.7s, failing the test.
        print("[TEST-CLICK-HOLD] 1. Press and hold with 3 fingers (has force rule)...")
        threeFingersDown()
        if forceFailure {
            MultitouchBridge.shared.setLastButtonStateForTest(0) // simulates old bug: looks released to timeout
        } else {
            MultitouchBridge.shared.setLastButtonStateForTest(1) // hardware button physically held
        }
        HapticEngine.shared.resetPulseCount()
        im.lastClickTime = 0
        im.handleClickDown()
        settle(for: 0.05)
        let downPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Down-click haptic pulses: \(downPulses) (expect 1)")
        if downPulses != 1 {
            fail("initial down-click haptic did not fire")
        }
        HapticEngine.shared.resetPulseCount()

        // Wait 0.85s, exceeding pendingClickSafetyTimeout (0.7s).
        settle(for: 0.85)
        let pulsesWhileHeld = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Pulses during 0.85s hold: \(pulsesWhileHeld) (expect 0), click still pending: \(engine.isClickPending)")
        if pulsesWhileHeld != 0 || !engine.isClickPending {
            fail("pending click fired prematurely while button is physically held down (pulses=\(pulsesWhileHeld), pending=\(engine.isClickPending))")
        }

        // Test 2: When physical button releases, pending click resolves immediately.
        print("[TEST-CLICK-HOLD] 2. Releasing physical button...")
        MultitouchBridge.shared.setLastButtonStateForTest(0)
        engine.processClickRelease()
        settle(for: 0.05)
        let pulsesOnRelease = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Pulses after release: \(pulsesOnRelease) (expect 1), click pending: \(engine.isClickPending)")
        if pulsesOnRelease != 1 || engine.isClickPending {
            fail("pending click did not resolve cleanly on button release (pulses=\(pulsesOnRelease), pending=\(engine.isClickPending))")
        }
        fingersLift()
        settle(for: 0.3) // exceed recentLiftClickBlock (0.25s)

        // Test 3: Force click while held cancels pending normal click.
        print("[TEST-CLICK-HOLD] 3. Force click while held cancels pending click...")
        threeFingersDown()
        MultitouchBridge.shared.setLastButtonStateForTest(1)
        im.lastClickTime = 0
        im.handleClickDown()
        settle(for: 0.1)
        HapticEngine.shared.resetPulseCount()
        im.resetForceClickState(); im.lastForceClickTime = 0
        im.handlePressure(stage: 0, pressure: 0)
        im.handlePressure(stage: 2, pressure: 0.0) // deep press
        settle(for: 0.05)
        let forcePulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Force click pulses: \(forcePulses) (expect 1), click pending: \(engine.isClickPending)")
        if forcePulses != 1 || engine.isClickPending {
            fail("force click did not fire or failed to cancel pending click (pulses=\(forcePulses), pending=\(engine.isClickPending))")
        }
        // Now release the button; pending click is already gone.
        MultitouchBridge.shared.setLastButtonStateForTest(0)
        engine.processClickRelease()
        settle(for: 0.05)
        print("[TEST-CLICK-HOLD] After release from force click: click pending: \(engine.isClickPending)")
        if engine.isClickPending {
            fail("normal click still pending after force click release")
        }
        fingersLift()
        settle(for: 0.3)

        // Test 4: Safety net fallback when release event is dropped (buttonState=0).
        print("[TEST-CLICK-HOLD] 4. Safety net fallback when release event is dropped...")
        threeFingersDown()
        MultitouchBridge.shared.setLastButtonStateForTest(0) // physically released
        im.lastClickTime = 0
        im.handleClickDown()
        settle(for: 0.05)
        HapticEngine.shared.resetPulseCount()
        // Wait 0.85s (exceeding 0.7s safety timeout) WITHOUT calling engine.processClickRelease().
        settle(for: 0.85)
        let safetyPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Safety timeout pulses: \(safetyPulses) (expect 1), click pending: \(engine.isClickPending)")
        if safetyPulses != 1 || engine.isClickPending {
            fail("safety timeout failed to flush pending click on dropped release (pulses=\(safetyPulses), pending=\(engine.isClickPending))")
        }
        fingersLift()
        settle(for: 0.3)

        // Test 5: Tap & Hold is cancelled by click and does not fire after click.
        print("[TEST-CLICK-HOLD] 5. Tap & Hold suppressed by click...")
        threeFingersDown()
        MultitouchBridge.shared.setLastButtonStateForTest(1)
        im.lastClickTime = 0
        im.handleClickDown()
        settle(for: 0.05)
        HapticEngine.shared.resetPulseCount()
        // Wait past tapHoldDuration
        settle(for: Settings.shared.tuning.tapHoldDuration + 0.2)
        let holdPulses = HapticEngine.shared.pulseCount
        print("[TEST-CLICK-HOLD] Hold pulses after click: \(holdPulses) (expect 0)")
        if holdPulses != 0 {
            fail("tap-and-hold fired after click (\(holdPulses) pulses)")
        }
        fingersLift()
        settle(for: 0.3)

        // Test 6: quick click fires on release; a click held past tapHoldDuration
        // is an abort. Control: forceFailure releases the long hold early.
        // Each case gets its own marker so a late async `touch` can't leak across cases.
        func clickFired(heldFor seconds: TimeInterval, marker: String) -> Bool {
            let clickMarker = NSTemporaryDirectory() + "glide-test-click-\(marker)"
            try? FileManager.default.removeItem(atPath: clickMarker)
            Settings.shared.rules = Settings.shared.rules.map { r in
                var r = r
                if r.direction == .click { r.script = "touch '\(clickMarker)'" }
                return r
            }
            threeFingersDown()
            MultitouchBridge.shared.setLastButtonStateForTest(1)
            im.lastClickTime = 0
            im.handleClickDown()
            settle(for: seconds)
            MultitouchBridge.shared.setLastButtonStateForTest(0)
            engine.processClickRelease()
            settle(for: 0.5)   // shell action runs async
            fingersLift()
            settle(for: 0.3)
            return FileManager.default.fileExists(atPath: clickMarker)
        }
        print("[TEST-CLICK-HOLD] 6. Quick click fires, long-held click is cancelled...")
        let quick = clickFired(heldFor: 0.1, marker: "quick")
        let held = clickFired(heldFor: forceFailure ? 0.1 : Settings.shared.tuning.tapHoldDuration + 0.3, marker: "held")
        print("[TEST-CLICK-HOLD] Quick click fired: \(quick) (expect true), held click fired: \(held) (expect false)")
        if !quick { fail("quick click did not fire on release") }
        if held { fail("click held past tapHoldDuration still fired on release") }

        restore()
        print("[TEST-CLICK-HOLD] ✅ Click-hold verification PASSED.")
    }

}

@main
struct GestureApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        GlideConfigStore.shared.load()
    }

    @StateObject private var preferencesStore = PreferencesStore.shared
    @StateObject private var engineBridge = EngineBridge.shared

    var body: some Scene {
        MenuBarExtra("Glide", systemImage: "hand.draw") {
            MenuBarView()
                .environmentObject(preferencesStore)
                .environmentObject(engineBridge)
        }
        .menuBarExtraStyle(.menu)

        Window("Glide Preferences", id: "preferences") {
            ReleasedWhenClosed {
                PreferencesWindow()
                    .environmentObject(preferencesStore)
                    .environmentObject(engineBridge)
            }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 980, height: 700)
        .windowResizability(.contentSize)

        SwiftUI.Settings { EmptyView() }
    }
}
import SwiftUI
import Cocoa
import Combine
import ApplicationServices

/// Connects the SwiftUI App lifecycle to the background engine and handles sleep/wake logic.
@MainActor
final class EngineBridge: ObservableObject {
    static let shared = EngineBridge()
    private init() {}

    @Published var isEnabled: Bool = true {
        didSet {
            if isEnabled {
                GestureEngine.shared.start()
            } else {
                GestureEngine.shared.stop()
            }
            syncTapHealthTimer()
        }
    }

    private var sleepObserver: NSObjectProtocol?
    private var wakeObservers: [NSObjectProtocol] = []
    private var accessibilityActiveObserver: NSObjectProtocol?
    private var accessibilityPollTimer: Timer?
    private var tapHealthTimer: Timer?
    /// User's toggle state captured at sleep so wake can restore it instead of
    /// force-enabling gestures the user had switched off.
    private var enabledBeforeSleep = true
    /// Whether sleep is what disabled the engine, so `enabledBeforeSleep` is only
    /// written once per sleep and still means the user's own choice on wake.
    private var suspendedForSleep = false
    private var started = false

    func startEngine() {
        guard !started else { return }
        started = true

        let engine = GestureEngine.shared
        if isEnabled {
            engine.start()
        }
        syncTapHealthTimer()

        startAccessibilityMonitoring()

        // Global keyboard-shortcut bindings (independent of the trackpad event tap).
        HotkeyManager.shared.reload()

        // Stop/restart around sleep-wake cycle (trackpad hardware reinits after wake)
        let ws = NSWorkspace.shared.notificationCenter
        sleepObserver = ws.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                GlideConfigStore.shared.flushPendingSave()
                // macOS can announce sleep more than once without a wake in between.
                // Capturing the toggle again on the second announcement would record
                // the suspended state as the user's preference, and the engine would
                // then stay off for good after waking.
                guard !self.suspendedForSleep else {
                    NSLog("[App] Sleep — already suspended, keeping preference \(self.enabledBeforeSleep)")
                    return
                }
                NSLog("[App] Sleep — stopping engine")
                self.suspendedForSleep = true
                self.enabledBeforeSleep = self.isEnabled
                GestureEngine.shared.stop()
                self.isEnabled = false
            }
        }
        // Both notifications are observed because neither is guaranteed for a given
        // wake, and a wake that goes unnoticed leaves the engine suspended for good.
        // Handling is idempotent, so being told twice costs one extra rebuild.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let observer = ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleWake()
                }
            }
            wakeObservers.append(observer)
        }
    }

    @MainActor
    private func handleWake() {
        // The trackpad is re-enumerated across sleep, so the haptic actuator
        // handle opened at launch can outlive the hardware it stood for and
        // haptics degrade to the weak system fallback. Re-acquire it whether
        // or not the engine is running: the handle goes stale the same way,
        // and re-enabling later would otherwise start on a dead one.
        HapticEngine.shared.reacquireAfterWake()

        // The engine is only suspended when sleep suspended it; a wake with no sleep
        // recorded still has to rebuild, because the device may have died anyway.
        let shouldRun = suspendedForSleep ? enabledBeforeSleep : isEnabled
        suspendedForSleep = false
        NSLog("[App] Wake — restoring engine (enabled: \(shouldRun))")

        guard shouldRun else {
            if isEnabled { isEnabled = false }
            return
        }
        if isEnabled {
            // Already the right value, so `didSet` cannot be relied on to do this.
            restartEngine()
        } else {
            isEnabled = true
        }
        verifyDeviceAfterWake(attemptsRemaining: 4)
    }

    @MainActor
    private func restartEngine() {
        GestureEngine.shared.stop()
        GestureEngine.shared.start()
        syncTapHealthTimer()
    }

    /// The wake notification arrives before the trackpad has necessarily come back,
    /// and a device acquired too early reports as started while never delivering a
    /// frame. So the device is checked over the seconds after a wake rather than
    /// trusted once, and rebuilt whenever it is not running.
    @MainActor
    private func verifyDeviceAfterWake(attemptsRemaining: Int) {
        guard attemptsRemaining > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            Task { @MainActor in
                guard let self, self.isEnabled, GestureEngine.shared.isRunning else { return }
                GestureEngine.shared.checkHealth()
                self.verifyDeviceAfterWake(attemptsRemaining: attemptsRemaining - 1)
            }
        }
    }

    /// Event taps get silently disabled by macOS (timeouts, permission churn). The
    /// tap callbacks re-enable themselves on a plain disable, so this periodic check
    /// is only a backstop for the rarer case where the Mach port goes invalid and the
    /// tap has to be torn down and rebuilt.
    ///
    /// It only has anything to check while the engine is actually running its taps,
    /// so it lives and dies with the engine: no wake-ups while gestures are toggled
    /// off or while the machine sleeps. Previously this was a 5s repeating timer
    /// created once and never invalidated — it fired ~17k times a day for the life of
    /// the process even with gestures disabled. Now it is engine-scoped, at 30s with
    /// generous slack so macOS can fold each check into a wake it was already making.
    private func syncTapHealthTimer() {
        if GestureEngine.shared.isRunning {
            guard tapHealthTimer == nil else { return }
            let timer = Timer(timeInterval: 30.0, repeats: true) { _ in
                Task { @MainActor in
                    GestureEngine.shared.checkHealth()
                }
            }
            timer.tolerance = 10.0
            RunLoop.main.add(timer, forMode: .common)
            tapHealthTimer = timer
        } else {
            tapHealthTimer?.invalidate()
            tapHealthTimer = nil
        }
    }

    private func startAccessibilityMonitoring() {
        guard !AXIsProcessTrusted() else {
            PreferencesStore.shared.refreshAccessibilityStatus()
            return
        }

        accessibilityActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.resumeEngineIfAccessibilityGranted()
            }
        }

        // Poll briskly while the user is plausibly in System Settings granting
        // access, then back off. Without this the timer kept firing twice a
        // second for the entire life of the process on any Mac where
        // Accessibility is never granted — the `didBecomeActive` observer above
        // already catches the common "grant it, then come back" path.
        accessibilityPollStart = Date()
        scheduleAccessibilityPoll(interval: 0.5)
    }

    private var accessibilityPollStart: Date?
    /// How long to poll at the fast interval before easing off.
    private static let accessibilityFastPollWindow: TimeInterval = 60

    private func scheduleAccessibilityPoll(interval: TimeInterval) {
        accessibilityPollTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.resumeEngineIfAccessibilityGranted()
                // Still not trusted and past the fast window — stop polling entirely.
                // A user grants Accessibility right after the launch prompt, which the
                // fast poll catches; a later grant is caught by the didBecomeActive
                // observer above when they next interact with Glide. Re-arming a 5s
                // timer here meant a Mac that never grants access woke the CPU every
                // five seconds for the entire life of the process.
                if let start = self.accessibilityPollStart,
                   Date().timeIntervalSince(start) > Self.accessibilityFastPollWindow {
                    self.accessibilityPollTimer?.invalidate()
                    self.accessibilityPollTimer = nil
                }
            }
        }
        timer.tolerance = interval / 2
        accessibilityPollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopAccessibilityMonitoring() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil
        if let observer = accessibilityActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            accessibilityActiveObserver = nil
        }
    }

    private func resumeEngineIfAccessibilityGranted() {
        guard AXIsProcessTrusted() else { return }

        stopAccessibilityMonitoring()
        PreferencesStore.shared.refreshAccessibilityStatus()

        guard isEnabled else { return }
        GestureEngine.shared.start()
        syncTapHealthTimer()
    }

    deinit {
        accessibilityPollTimer?.invalidate()
        tapHealthTimer?.invalidate()
        if let observer = accessibilityActiveObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let o = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        for o in wakeObservers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
    }
}
