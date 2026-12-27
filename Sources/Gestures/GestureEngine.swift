import Cocoa
import CoreGraphics
import ApplicationServices

// ─────────────────────────────────────────────
// MARK: - GestureEngine
// ─────────────────────────────────────────────

final class GestureEngine {

    // MARK: - Components
    private(set) var inputManager: GestureInputManager!
    private(set) var processor: GestureProcessor!
    
    // MARK: - State
    private(set) var phase: GesturePhase = .idle
    private var reciprocalToken: ReciprocalToken?
    private var escapeMonitorLocal: Any?
    private var escapeMonitorGlobal: Any?
    /// Direction + finger count of the most recently fired swipe rule.
    /// Used to detect back-to-back same-direction gestures (toggles) so we don't
    /// leave a stale reciprocal token pointing the other way.
    private var lastFiredSwipe: (fingers: Int, direction: GestureDirection)?
    private(set) var isRunning = false
    
    var lastStepTime: TimeInterval = 0
    private lazy var keyEventSource = CGEventSource(stateID: .hidSystemState)

    /// macOS accessibility zoom is "double-tap three fingers, then drag". A brief,
    /// motionless 3-finger tap followed by an immediate 3-finger re-touch is that
    /// zoom drag — the whole second touch session must not trigger any gesture.
    private var touchSessionStart: (time: TimeInterval, cx: Float, cy: Float)?
    private var touchSessionMovement: Float = 0
    private var lastThreeFingerTapEnd: TimeInterval = 0
    private var isSystemZoomSession = false
    /// Longest contact still considered a "tap" (system double-tap taps are ~0.1s).
    private let tapMaxDuration: TimeInterval = 0.25
    /// Max centroid travel (normalized) for a contact to count as a tap.
    private let tapMaxMovement: Float = 0.025
    /// Max gap between tap release and the zoom drag's re-touch.
    private let doubleTapWindow: TimeInterval = 0.4

    /// A normal click deferred until release. Resolved by either a mouse-up
    /// (→ normal click, unless held too long) or a deep press (→ force click).
    private var pendingClick: (rule: GestureRule, fingers: Int, pressedAt: TimeInterval)?
    /// Safety net that flushes a pending click if a mouse-up event is ever missed.
    private var pendingClickTimeout: DispatchWorkItem?
    /// Upper bound before a deferred click is force-flushed as a normal click.
    private let pendingClickSafetyTimeout: TimeInterval = 0.7

    /// Pending Tap & Hold — fires when fingers rest motionless past tapHoldDuration.
    private var holdWorkItem: DispatchWorkItem?
    private var holdArmedFingerCount = 0
    private var holdStartCentroid: (x: Float, y: Float)?
    private var holdMaxMovement: Float = 0

    // MARK: - Observable state
    private(set) var currentPhaseName: String = "Idle"
    private var appNapActivity: NSObjectProtocol? = nil
    private(set) var currentFingerCount: Int = 0
    private(set) var isReciprocalActive: Bool = false
    private(set) var currentCentroidX: Float = 0.5
    private(set) var currentCentroidY: Float = 0.5

    var onStateChange: (() -> Void)?

    private init() {}
    
    static let shared: GestureEngine = {
        let instance = GestureEngine()
        instance.inputManager = GestureInputManager(engine: instance)
        instance.processor = GestureProcessor(engine: instance)
        return instance
    }()

    // MARK: - Lifecycle

    func start() {
        guard AXIsProcessTrusted() else { AppLogger.debug("[Engine] Not trusted"); return }
        guard !isRunning else { return }

        TouchTracker.resetGlobalMTState()
        phase = .idle
        reciprocalToken = nil
        removeEscapeMonitors()
        lastFiredSwipe = nil
        pendingClickTimeout?.cancel(); pendingClickTimeout = nil; pendingClick = nil
        cancelHoldTimer()
        touchSessionStart = nil; touchSessionMovement = 0
        lastThreeFingerTapEnd = 0; isSystemZoomSession = false

        TouchTracker.updateTuningCache(edgeMarginEnabled: Settings.shared.tuning.edgeMarginEnabled,
                                        edgeMargin: Settings.shared.tuning.edgeMargin)
        TrackPointController.shared.applySettings()
        EdgeControlsController.shared.applySettings()
        SurfaceFeelEngine.settingsDidChange()
        inputManager.setupTaps()
        Settings.shared.updateHardwareClickSuppression()
        MultitouchBridge.shared.start(callback: glideMTCallback)
        inputManager.installMonitors()
        AppSwitcherState.shared.startMRUTracking()

        isRunning = true
        if appNapActivity == nil {
            appNapActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Glide Realtime Gesture Engine"
            )
        }
        updateObservableState()
        AppLogger.debug("[Engine] Started")
    }

    /// Backstop for the input paths macOS can take away without telling anyone: the
    /// event taps, and the multitouch device, which a sleep/wake cycle can leave
    /// stopped or holding a handle the hardware no longer answers.
    func checkHealth() {
        guard isRunning else { return }
        inputManager.checkHealth()
        guard !MultitouchBridge.shared.isDeviceRunning else { return }
        AppLogger.debug("[Engine] Multitouch device not running — rebuilding")
        MultitouchBridge.shared.restart(callback: glideMTCallback)
    }

    func stop() {
        guard isRunning else { return }

        finishIfNeeded()
        TrackPointController.shared.engineWillStop()
        EdgeControlsController.shared.reset()
        MultitouchBridge.shared.stop()
        inputManager.teardownTaps()
        inputManager.removeMonitors()

        TouchTracker.resetGlobalMTState()
        reciprocalToken = nil
        removeEscapeMonitors()
        lastStepTime = 0
        pendingClickTimeout?.cancel(); pendingClickTimeout = nil; pendingClick = nil
        cancelHoldTimer()
        isRunning = false
        if let activity = appNapActivity {
            ProcessInfo.processInfo.endActivity(activity)
            appNapActivity = nil
        }
        AppSwitcherState.shared.stopMRUTracking()
        updateObservableState()
        AppLogger.debug("[Engine] Stopped")
    }

    // MARK: - Touch update

    func onTouches(_ frame: TouchFrameData) {
        let now = ProcessInfo.processInfo.systemUptime

        if frame.count >= 3 {
            if touchSessionStart == nil {
                touchSessionStart = (time: now, cx: frame.cx, cy: frame.cy)
                touchSessionMovement = 0
                // Re-touch right after a 3-finger tap → system zoom drag.
                isSystemZoomSession = now - lastThreeFingerTapEnd < doubleTapWindow
                if isSystemZoomSession { phase = .ignored }
            } else if let start = touchSessionStart {
                let dx = frame.cx - start.cx, dy = frame.cy - start.cy
                touchSessionMovement = max(touchSessionMovement, (dx * dx + dy * dy).squareRoot())
            }
        } else if let start = touchSessionStart {
            // Session ended — was it a tap (short + motionless)?
            let wasTap = now - start.time < tapMaxDuration && touchSessionMovement < tapMaxMovement
            lastThreeFingerTapEnd = wasTap ? now : 0
            touchSessionStart = nil
            isSystemZoomSession = false
        }

        // Leave events untouched while a contact could still be a zoom double-tap
        // (short + motionless) and during the zoom drag itself — suppressing the
        // taps starves the system recognizer and native zoom never triggers.
        let couldBeTap: Bool = {
            guard let start = touchSessionStart else { return false }
            return now - start.time < tapMaxDuration && touchSessionMovement < tapMaxMovement
        }()
        // Tap stays active for configured finger counts EXCEPT during the native
        // zoom drag, where every event must reach the system. In the initial
        // tap-detection window we keep the tap on but pass gesture-class events
        // (tapWindowActive) so the zoom double-tap is still recognized — while
        // scroll stays suppressed, so a swipe can't scrub video at gesture onset.
        inputManager.tapWindowActive = couldBeTap
        inputManager.setSuppressionActive(frame.count >= 3 && !isSystemZoomSession
            && GestureRuleResolver.hasCustomGesture(fingers: Int(frame.count)))
        currentFingerCount = Int(frame.count)

        // Tap & Hold: (re)arm whenever the resting finger count changes, cancel on lift.
        if frame.count >= 3 && TouchTracker.glideClickFingerCount == 0 {
            if Int(frame.count) != holdArmedFingerCount {
                if TouchTracker.areClickTouchesSimultaneous() {
                    armHoldTimer(fingerCount: Int(frame.count), cx: frame.cx, cy: frame.cy)
                } else {
                    cancelHoldTimer()
                }
            } else if holdArmedFingerCount > 0, let start = holdStartCentroid {
                let dx = frame.cx - start.x
                let dy = frame.cy - start.y
                holdMaxMovement = max(holdMaxMovement, (dx * dx + dy * dy).squareRoot())
                if holdMaxMovement >= tapMaxMovement {
                    cancelHoldTimer()
                }
            }
        } else {
            cancelHoldTimer()
        }

        if frame.count < 3 {
            TouchTracker.glideClickFingerCount = 0
            if pendingClick != nil {
                processClickRelease()
            }
            finishIfNeeded()
            updateObservableState()
            return
        }

        currentCentroidX = frame.cx
        currentCentroidY = frame.cy

        if TouchTracker.glideClickFingerCount >= 3 { return }

        if let nextPhase = processor.handleTouches(frame, phase: phase, tuning: Settings.shared.tuning) {
            phase = nextPhase
            updateObservableState()
        }
    }

    // MARK: - Tap & Hold

    private func armHoldTimer(fingerCount n: Int, cx: Float, cy: Float) {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        holdArmedFingerCount = n
        holdStartCentroid = (x: cx, y: cy)
        holdMaxMovement = 0
        guard GestureRuleResolver.hasHoldRule(fingers: n) else { return }
        let work = DispatchWorkItem { [weak self] in self?.fireHoldIfStillValid(fingerCount: n) }
        holdWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Settings.shared.tuning.tapHoldDuration, execute: work)
    }

    func cancelHoldTimer() {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        holdArmedFingerCount = 0
        holdStartCentroid = nil
    }

    private func fireHoldIfStillValid(fingerCount n: Int) {
        holdWorkItem = nil
        guard isRunning,
              TouchTracker.glideActiveTouches == Int32(n),
              TouchTracker.glideClickFingerCount == 0,
              MultitouchBridge.shared.lastButtonState == 0,
              NSEvent.pressedMouseButtons & 1 == 0,   // physical press → click/force-click path
              !isSystemZoomSession,
              holdMaxMovement < tapMaxMovement else { return }
        switch phase {
        case .fired, .switchingApps, .continuousSwipe, .lockedSwipe: return
        default: break
        }
        guard let rule = GestureRuleResolver.bestRule(fingers: n, direction: .tapHold,
                                                      modifiers: captureModifiers()) else { return }
        Haptic.forRule(rule)   // the instant the hold is recognized
        fireClickRule(rule, label: "Hold", fingerCount: n)
    }

    // MARK: - Actions

    func processClick(fingerCount n: Int) {
        cancelHoldTimer()
        if case .switchingApps = phase { return }
        guard TouchTracker.areClickTouchesSimultaneous() else { return }

        let modifiers = captureModifiers()
        guard let rule = GestureRuleResolver.bestRule(fingers: n, direction: .click, modifiers: modifiers) else { return }

        // The action fires on release, like a button: a press held past
        // tapHoldDuration is an abort, not a click (flushPendingClick). A Force Touch
        // trackpad also emits this stage-1 click *before* the deep press, so the
        // wait doubles as force-click resolution:
        //   • mouse-up   → normal click        (flushPendingClick)
        //   • deep press → force click         (processForceClick cancels this)
        // Haptic at the moment the click is recognized (mouse-down), even when the
        // action itself is deferred until force-click resolution — feedback should
        // track the gesture, not the outcome.
        if Settings.shared.hapticFeedbackEnabled && Haptic.patternForRule(rule) != .none {
            isClickDepressed = true
            depressedClickLevel = Haptic.levelForRule(rule)   // the release matches the press:
            depressedClickPattern = Haptic.patternForRule(rule) // same intensity, sized from its click
        }
        Haptic.forRule(rule)
        pendingClickTimeout?.cancel()
        pendingClick = (rule: rule, fingers: n, pressedAt: ProcessInfo.processInfo.systemUptime)
        armPendingClickSafetyTimeout()
    }

    private(set) var isClickDepressed: Bool = false
    private var depressedClickLevel: Double = HapticLevel.default
    private var depressedClickPattern: HapticPattern = .knock
    var isClickPending: Bool { pendingClick != nil }

    /// Safety net for a missed mouse-up. While the left button is still physically
    /// held, resolving now would fire a click mid-hold (the user may still be heading
    /// for a force click) — so keep re-arming until the button is actually released.
    private func armPendingClickSafetyTimeout() {
        pendingClickTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.pendingClick != nil else { return }
            let fingers = self.pendingClick?.fingers ?? 3
            let isHardwareButtonDown = MultitouchBridge.shared.lastButtonState != 0
            let isAppKitButtonDown = NSEvent.pressedMouseButtons & 1 != 0
            let hasActiveFingers = TouchTracker.glideActiveTouches >= Int32(fingers)
            if (isHardwareButtonDown || isAppKitButtonDown) && hasActiveFingers {
                self.armPendingClickSafetyTimeout()
            } else {
                self.processClickRelease()
            }
        }
        pendingClickTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + pendingClickSafetyTimeout, execute: timeout)
    }

    /// Pressure → the build-up of the haptic this press is heading for: the click while
    /// it waits on click firmness, then the force click up to its depth. The hit itself
    /// plays from processClick / processForceClick at the threshold (`Haptic.forRule`).
    /// Pressure only flows once the pad has physically clicked, so the build-up spans
    /// physical click → threshold; a click at Normal firmness has no range and just hits.
    func updatePressureHaptic(level: Float) {
        guard Settings.shared.hapticFeedbackEnabled else { return }
        let n = TouchTracker.getThreeFingerCount()
        guard n >= 3 else { return }
        let tuning = Settings.shared.tuning
        let clickT = tuning.clickThreshold(fingers: n), forceT = tuning.forceThreshold(fingers: n)
        let modifiers = captureModifiers()
        if inputManager.isPressureClickPending, clickT > 0,
           let rule = GestureRuleResolver.bestRule(fingers: n, direction: .click, modifiers: modifiers) {
            HapticEngine.shared.scrubBuildUp(Haptic.patternForRule(rule), level: Haptic.levelForRule(rule),
                                              fraction: Double(level / clickT))
            return
        }
        let start = min(clickT, forceT)
        guard !inputManager.isForceClickLatched, level < forceT, forceT > start,
              let rule = GestureRuleResolver.forceClickRule(
                fingers: n, cx: currentCentroidX, cy: currentCentroidY,
                margin: tuning.forceClickMargin, modifiers: modifiers) else { return }
        HapticEngine.shared.scrubBuildUp(Haptic.patternForRule(rule), level: Haptic.levelForRule(rule),
                                          fraction: Double((level - start) / (forceT - start)))
    }

    /// Swipe travel → the build-up of the haptic the swipe is heading for; the hit plays
    /// when the swipe fires (`Haptic.forRule`). Called per frame on the multitouch thread
    /// while the swipe is short of its trigger distance.
    func updateSwipeBuildUp(fingers: Int, dx: Float, dy: Float, tuning: GestureTuning,
                            modifiers: CapturedModifiers) {
        guard Settings.shared.hapticFeedbackEnabled else { return }
        let degrees = atan2(dy, dx) * (180 / .pi)
        guard let direction = GestureDirection.fromAngle(degrees < 0 ? degrees + 360 : degrees,
                                                         tolerance: tuning.swipeAngleTolerance) else { return }
        // Rule matching queries window state over Accessibility — too slow per frame, so
        // resolve once per direction and reuse it while the swipe keeps heading that way.
        let now = ProcessInfo.processInfo.systemUptime
        if swipeBuildUpRule == nil || swipeBuildUpRule!.fingers != fingers
            || swipeBuildUpRule!.direction != direction || now - swipeBuildUpRule!.at > 0.3 {
            // ponytail: speed isn't known yet, so the last matching rule stands in for bestRule.
            let rule = GestureRuleResolver.matchingRules(fingers: fingers, direction: direction, modifiers: modifiers)
                .last { !$0.continuous }
            swipeBuildUpRule = (fingers, direction, rule, now)
        }
        swipeBuildUpRule!.at = now
        guard let rule = swipeBuildUpRule!.rule, tuning.initialThreshold > 0 else { return }
        HapticEngine.shared.scrubBuildUp(Haptic.patternForRule(rule), level: Haptic.levelForRule(rule),
                                         fraction: Double((dx * dx + dy * dy).squareRoot() / tuning.initialThreshold))
    }

    /// Multitouch thread only (see updateSwipeBuildUp).
    private var swipeBuildUpRule: (fingers: Int, direction: GestureDirection, rule: GestureRule?, at: TimeInterval)?

    /// Called when the physical click is released (buttonState == 0 or leftMouseUp).
    /// Fires any pending click and plays the mechanical release haptic.
    func processClickRelease() {
        HapticEngine.shared.endBuildUpScrub()
        inputManager.cancelPendingPressureClick()
        flushPendingClick()
        if isClickDepressed {
            isClickDepressed = false
            if Settings.shared.hapticFeedbackEnabled {
                HapticEngine.shared.playRelease(level: depressedClickLevel, after: depressedClickPattern)
            }
        }
    }

    /// Called when a left mouse-up is observed. If a click is pending (no deep press
    /// arrived before release), it was a normal click — fire it now, unless the press
    /// was held past tapHoldDuration (the user changed their mind).
    func flushPendingClick() {
        pendingClickTimeout?.cancel()
        pendingClickTimeout = nil
        guard let pc = pendingClick else { return }
        pendingClick = nil
        let held = ProcessInfo.processInfo.systemUptime - pc.pressedAt
        guard held <= Settings.shared.tuning.tapHoldDuration else {
            AppLogger.debug("[Engine] Click — held \(String(format: "%.2f", held))s, cancelled")
            return
        }
        fireClickRule(pc.rule, label: "Click", fingerCount: pc.fingers)
    }

    func processForceClick(fingerCount n: Int) {
        if case .switchingApps = phase { return }
        guard TouchTracker.areClickTouchesSimultaneous() else { return }

        // Resolve against the corner the fingers rest in (centroid is fresh — the
        // fingers are still down at the deep press). No match (e.g. a center press
        // when only corner rules exist) → leave any pending normal click alone so
        // the mouse-up flushes it as an ordinary click.
        let modifiers = captureModifiers()
        guard let rule = GestureRuleResolver.forceClickRule(
                fingers: n, cx: currentCentroidX, cy: currentCentroidY,
                margin: Settings.shared.tuning.forceClickMargin, modifiers: modifiers) else { return }

        // Matched — the deep press supersedes any pending normal click.
        pendingClickTimeout?.cancel()
        pendingClickTimeout = nil
        pendingClick = nil

        if Settings.shared.hapticFeedbackEnabled && Haptic.patternForRule(rule) != .none {
            isClickDepressed = true
        }
        Haptic.forRule(rule)   // at the deep press itself
        fireClickRule(rule, label: "Force Click", fingerCount: n)
    }

    private func fireClickRule(_ rule: GestureRule, label: String, fingerCount n: Int) {
        AppLogger.debug("[Engine] \(label) — \(n) fingers → \(rule.action.rawValue)")
        clearReciprocalToken()
        phase = .fired

        if rule.action == .quitApp {
            WindowTargeting.shared.quitAppAtCursor(NSEvent.mouseLocation)
        } else {
            ActionExecutor.shared.execute(rule.action, appPath: rule.appPath,
                                          menuItemPath: rule.menuItemPath, menuTargetBundleID: rule.appFilter,
                                          customShortcut: rule.customShortcut,
                                          advancedKeyboard: rule.advancedKeyboard,
                                          shortcutName: rule.shortcutName, script: rule.script)
        }
        updateObservableState()
    }

    func handleExternalInteraction() {
        guard TouchTracker.glideActiveTouches < 3 else { return }
        if case .fired = phase { return }
        if case .switchingApps = phase { return }
        // Don't clear the reciprocal token while idle — mouse movement between
        // two gestures is normal and would otherwise kill a pending reciprocal.
        // The token already has a TTL (1.5s) so it expires on its own.
        if case .idle = phase { return }
        clearReciprocalToken()
    }

    private func finishIfNeeded() {
        inputManager.resetForceClickState()
        if case .switchingApps(let data) = phase { commitAppSwitcher(data: data) }
        if case .continuousSwipe(let data) = phase { executeContinuousEndAction(for: data) }
        phase = .idle
        lastStepTime = 0
    }

    // MARK: - App Switcher logic

    func beginAppSwitcher(
        for action: GestureAction,
        refX: Float,
        refY: Float,
        fingerCount: Int
    ) -> SwitcherData? {
        let systemApps = AppSwitcherState.shared.getOrderedApps()
        guard systemApps.count > 1 else { return nil }
        let systemWindows = WindowTargeting.shared.switcherWindows(for: systemApps)

        let movingForward = action == .appSwitcherNext
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        // Finder's desktop process is always running, so a windowless Finder is the
        // one app worth hiding from the switcher.
        let skipFinder = Settings.shared.appSwitcher.skipWindowlessFinder
        let customIndices = systemApps.indices.filter { index in
            !(skipFinder
              && systemApps[index].bundleIdentifier == "com.apple.finder"
              && systemWindows[index].isEmpty)
        }
        let customApps = customIndices.map { systemApps[$0] }
        let customWindows = customIndices.map { systemWindows[$0] }
        guard !customApps.isEmpty else { return nil }

        let customIndex: Int = {
            guard let frontmostPID,
                  let frontIndex = customApps.firstIndex(where: { $0.processIdentifier == frontmostPID }) else {
                return movingForward ? 0 : customApps.count - 1
            }
            if movingForward { return frontIndex + 1 < customApps.count ? frontIndex + 1 : 0 }
            return frontIndex > 0 ? frontIndex - 1 : customApps.count - 1
        }()
        guard customApps[customIndex].processIdentifier != frontmostPID else { return nil }

        clearReciprocalToken()
        Haptic.switcherOpen()

        if Settings.shared.appSwitcher.style == .newer,
           AppSwitcherOverlayController.shared.show(
            apps: customApps,
            windowsByApp: customWindows,
            selectedAppIndex: customIndex,
            selectedWindowIndex: 0
        ) {
            installEscapeMonitors()
            lastStepTime = ProcessInfo.processInfo.systemUptime
            return SwitcherData(
                refX: refX,
                refY: refY,
                index: customIndex,
                windowIndex: 0,
                fingerCount: fingerCount,
                apps: customApps,
                windowsByApp: customWindows,
                finderIndex: nil,
                effectiveMin: 0,
                effectiveMax: customApps.count - 1,
                usesCustomOverlay: true
            )
        }

        let finderIndex = systemApps.indices.first { index in
            skipFinder
                && systemApps[index].bundleIdentifier == "com.apple.finder"
                && systemWindows[index].isEmpty
        }

        let firstIndex = movingForward ? 1 : systemApps.count - 1
        var nativeIndex = firstIndex
        if finderIndex == nativeIndex { nativeIndex += movingForward ? 1 : -1 }
        let effectiveMin = (finderIndex == 0) ? 1 : 0
        let effectiveMax = (finderIndex == systemApps.count - 1) ? systemApps.count - 2 : systemApps.count - 1
        nativeIndex = min(max(nativeIndex, effectiveMin), effectiveMax)

        sendKeyEvent(0x37, down: true, flags: .maskCommand) // kCmd
        if movingForward { sendCmdTab() } else { sendCmdShiftTab() }
        if finderIndex == firstIndex {
            if movingForward { sendCmdTab() } else { sendCmdShiftTab() }
        }

        installEscapeMonitors()
        lastStepTime = ProcessInfo.processInfo.systemUptime
        return SwitcherData(
            refX: refX,
            refY: refY,
            index: nativeIndex,
            windowIndex: 0,
            fingerCount: fingerCount,
            apps: systemApps,
            windowsByApp: systemWindows,
            finderIndex: finderIndex,
            effectiveMin: effectiveMin,
            effectiveMax: effectiveMax,
            usesCustomOverlay: false
        )
    }

    func updateAppSwitcherSelection(_ data: SwitcherData) {
        guard data.usesCustomOverlay else { return }
        AppSwitcherOverlayController.shared.select(
            appIndex: data.index,
            windowIndex: data.windowIndex
        )
    }

    private func commitAppSwitcher(data: SwitcherData) {
        removeEscapeMonitors()
        Haptic.switcherCommit()
        let selectedApp = data.apps.indices.contains(data.index) ? data.apps[data.index] : nil

        if data.usesCustomOverlay {
            AppSwitcherOverlayController.shared.hide()
            if let selectedApp,
               data.windowsByApp.indices.contains(data.index),
               data.windowsByApp[data.index].indices.contains(data.windowIndex) {
                WindowTargeting.shared.activateSwitcherWindow(
                    data.windowsByApp[data.index][data.windowIndex],
                    in: selectedApp
                )
            } else {
                selectedApp?.unhide()
                selectedApp?.activate(options: .activateIgnoringOtherApps)
            }
        } else {
            // Releasing Command confirms the selection in the native Cmd+Tab panel.
            sendKeyEvent(0x3A, down: true,  flags: [.maskAlternate]) // kOpt
            sendKeyEvent(0x37, down: false, flags: [.maskCommand, .maskAlternate]) // kCmd
            sendKeyEvent(0x3A, down: false, flags: []) // kOpt

            if Settings.shared.appSwitcher.restoreMinimizedOnCommit {
                let selectedPID = selectedApp?.processIdentifier
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    guard let pid = selectedPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
                    WindowTargeting.shared.unminimizeWindows(of: pid)
                }
            }
        }
    }

    private func installEscapeMonitors() {
        guard escapeMonitorLocal == nil else { return }
        escapeMonitorLocal = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancelAppSwitcher()
                return nil
            }
            return event
        }
        escapeMonitorGlobal = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancelAppSwitcher()
            }
        }
    }

    private func removeEscapeMonitors() {
        if let monitor = escapeMonitorLocal { NSEvent.removeMonitor(monitor); escapeMonitorLocal = nil }
        if let monitor = escapeMonitorGlobal { NSEvent.removeMonitor(monitor); escapeMonitorGlobal = nil }
    }

    func cancelAppSwitcher() {
        guard case .switchingApps(let data) = phase else { return }
        removeEscapeMonitors()
        if data.usesCustomOverlay {
            AppSwitcherOverlayController.shared.hide()
        } else {
            sendKeyEvent(0x37, down: false, flags: []) // kCmd
        }
        phase = .idle
        lastStepTime = 0
        updateObservableState()
    }

    // MARK: - Reciprocal & Continuous

    func executeGestureRuleAction(_ rule: GestureRule) {
        Haptic.forRule(rule)
        ActionExecutor.shared.execute(rule.action, appPath: rule.appPath,
                                      menuItemPath: rule.menuItemPath, menuTargetBundleID: rule.appFilter,
                                      customShortcut: rule.customShortcut,
                                      advancedKeyboard: rule.advancedKeyboard,
                                      shortcutName: rule.shortcutName, script: rule.script)
    }

    func executeSwipeRule(_ rule: GestureRule, fingers: Int, direction: GestureDirection) {
        executeGestureRuleAction(rule)

        // Track what just fired so we can detect back-to-back same-direction toggles.
        let previousFired = lastFiredSwipe
        lastFiredSwipe = (fingers: fingers, direction: direction)

        if rule.reciprocalEnabled {
            // If the user just fired the same direction twice in a row (e.g. swipe-up
            // to open Mission Control, then swipe-up again to close it), that second
            // gesture consumed the toggle — don't leave a token pointing the other way
            // or the very next gesture in that direction gets hijacked.
            let isToggle = previousFired?.fingers == fingers && previousFired?.direction == direction
            if isToggle {
                clearReciprocalToken()
                // Toggle pair consumed (open → close). The next same-direction swipe
                // re-opens, so it must arm a fresh token — reset tracking to alternate.
                lastFiredSwipe = nil
            } else {
                reciprocalToken = makeReciprocalToken(rule: rule, direction: direction)
            }
        } else {
            clearReciprocalToken()
        }
        updateObservableState()
    }

    func consumeReciprocalToken(fingers: Int, direction: GestureDirection, now: TimeInterval) -> Bool {
        guard let token = reciprocalToken,
              now <= token.expiresAt,
              token.fingers == fingers,
              token.direction == direction else {
            // Don't clear the token on a miss — it may still be valid for the next gesture.
            // It will expire on its own via the TTL, or get replaced when a new rule fires.
            return false
        }
        clearReciprocalToken()
        lastFiredSwipe = nil   // reciprocal consumed — reset toggle tracking
        Haptic.reciprocal()
        ActionExecutor.shared.execute(token.inverseAction)
        return true
    }

    private func makeReciprocalToken(rule: GestureRule, direction: GestureDirection) -> ReciprocalToken? {
        let rev: GestureDirection
        switch direction {
        case .swipeLeft: rev = .swipeRight; case .swipeRight: rev = .swipeLeft
        case .swipeUp:   rev = .swipeDown;  case .swipeDown:  rev = .swipeUp
        default: return nil
        }
        let inverse = rule.reciprocalAction ?? rule.action.inverseAction ?? .doNothing
        return ReciprocalToken(inverseAction: inverse,
                               fingers: rule.fingers, direction: rev, sourceRuleID: rule.id,
                               expiresAt: ProcessInfo.processInfo.systemUptime + 1.5)
    }

    func clearReciprocalToken() { reciprocalToken = nil; isReciprocalActive = false }

    func executeContinuousAction(_ action: GestureAction, shortcut: KeyboardShortcut? = nil, keyboard: [KeyboardInputStep] = []) {
        Haptic.forAction(action)
        ActionExecutor.shared.execute(action, customShortcut: shortcut, advancedKeyboard: keyboard)
    }

    func executeContinuousEndAction(for data: SwipeTrackData) {
        guard let rule = data.continuousRule else { return }
        executeContinuousAction(rule.continuousEndAction, shortcut: rule.continuousEndShortcut, keyboard: rule.continuousEndKeyboard)
    }

    func continuousUpdateAction(for dir: GestureDirection, in rule: GestureRule) -> GestureAction {
        (dir == .swipeLeft || dir == .swipeDown) ? rule.continuousNegativeAction : rule.continuousPositiveAction
    }
    func continuousUpdateKeyboard(for dir: GestureDirection, in rule: GestureRule) -> [KeyboardInputStep] {
        (dir == .swipeLeft || dir == .swipeDown) ? rule.continuousNegativeKeyboard : rule.continuousPositiveKeyboard
    }
    func continuousUpdateShortcut(for dir: GestureDirection, in rule: GestureRule) -> KeyboardShortcut? {
        (dir == .swipeLeft || dir == .swipeDown) ? rule.continuousNegativeShortcut : rule.continuousPositiveShortcut
    }

    // MARK: - Helpers

    func captureModifiers() -> CapturedModifiers { CapturedModifiers(NSEvent.modifierFlags) }

    private func updateObservableState() {
        let newPhaseName: String
        switch phase {
        case .idle: newPhaseName = "Idle"; case .candidate: newPhaseName = "Candidate"
        case .lockedSwipe: newPhaseName = "Locked (Swipe)"; case .ignored: newPhaseName = "Ignored"
        case .fired: newPhaseName = "Fired"; case .continuousSwipe: newPhaseName = "Continuous"
        case .switchingApps: newPhaseName = "App Switcher"
        }
        let newReciprocal = (reciprocalToken != nil)
        let stateChanged = (newPhaseName != currentPhaseName) || (newReciprocal != isReciprocalActive)
        currentPhaseName = newPhaseName
        isReciprocalActive = newReciprocal
        if stateChanged {
            onStateChange?()
        }
    }

    func sendCmdTab() { sendKeyEvent(0x30, down: true, flags: .maskCommand); sendKeyEvent(0x30, down: false, flags: .maskCommand) }
    func sendCmdShiftTab() {
        sendKeyEvent(0x38, down: true,  flags: [.maskCommand, .maskShift])
        sendKeyEvent(0x30, down: true,  flags: [.maskCommand, .maskShift])
        sendKeyEvent(0x30, down: false, flags: [.maskCommand, .maskShift])
        sendKeyEvent(0x38, down: false, flags: .maskCommand)
    }

    private func sendKeyEvent(_ key: CGKeyCode, down: Bool, flags: CGEventFlags) {
        let src = keyEventSource ?? CGEventSource(stateID: .hidSystemState)
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { return }
        e.flags = flags; e.post(tap: .cghidEventTap)
    }
}
