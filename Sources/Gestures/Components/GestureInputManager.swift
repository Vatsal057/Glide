import Cocoa
import ApplicationServices

final class GestureInputManager {
    weak var engine: GestureEngine?

    var suppressionTap: CFMachPort?
    var suppressionSource: CFRunLoopSource?
    private(set) var suppressionEnabled = false

    /// During the zoom double-tap window the tap stays active, but gesture-class
    /// events are passed through so macOS can recognize the tap. Scroll is always
    /// swallowed at 3+ fingers regardless, so a moving swipe can't scrub video.
    var tapWindowActive = false

    var clickObservationTap: CFMachPort?
    var clickObservationSource: CFRunLoopSource?
    var clickTapInstalled = false

    var trackPointTap: CFMachPort?
    var trackPointSource: CFRunLoopSource?
    private(set) var trackPointSuppressionEnabled = false

    /// Features that currently need native pointer motion swallowed. Held as a
    /// set rather than a flag because two of them can overlap, and whichever
    /// finished first would otherwise switch the tap off underneath the other.
    private var pointerSuppressionOwners: Set<PointerSuppressionOwner> = []

    enum PointerSuppressionOwner: Hashable {
        case trackPoint
        case edgeControls
    }

    var interactionMonitors: [Any] = []
    var pressureMonitor: Any?
    var lastClickTime: TimeInterval = 0
    let clickCooldown: TimeInterval = 0.08
    var lastForceClickTime: TimeInterval = 0
    let forceCooldown: TimeInterval = 0.4

    var lockedCursorPosition: CGPoint?

    private(set) var gestureSuppressionActive = false
    private var momentumBlockUntil: TimeInterval = 0
    private var momentumTimer: Timer?

    var isMomentumScrollBlocked: Bool {
        ProcessInfo.processInfo.systemUptime < momentumBlockUntil
    }

    func blockMomentumScroll(for duration: TimeInterval = 0.35) {
        momentumBlockUntil = ProcessInfo.processInfo.systemUptime + duration
        setSuppressionActive(gestureSuppressionActive)
        momentumTimer?.invalidate()
        momentumTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.setSuppressionActive(self.gestureSuppressionActive)
        }
    }

    func cancelMomentumScrollBlock() {
        momentumBlockUntil = 0
        momentumTimer?.invalidate()
        momentumTimer = nil
        setSuppressionActive(gestureSuppressionActive)
    }

    private var workspaceObservers: [NSObjectProtocol] = []

    private static var _cachedSecureInputPID: pid_t? = nil
    private static var _lastSecureInputCheck: TimeInterval = 0
    private static let secureInputCheckInterval: TimeInterval = 0.5

    static func currentSecureInputPID(forceRefresh: Bool = false) -> pid_t? {
        let now = ProcessInfo.processInfo.systemUptime
        if !forceRefresh && (now - _lastSecureInputCheck) < secureInputCheckInterval {
            return _cachedSecureInputPID
        }
        _lastSecureInputCheck = now
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any],
              let pidNumber = dict["kCGSSessionSecureInputPID"] as? NSNumber else {
            _cachedSecureInputPID = nil
            return nil
        }
        let pid = pid_t(pidNumber.int32Value)
        _cachedSecureInputPID = (pid > 0) ? pid : nil
        return _cachedSecureInputPID
    }

    static var isSecureInputActive: Bool {
        return currentSecureInputPID() != nil
    }

    init(engine: GestureEngine) {
        self.engine = engine
        Self.enableBackgroundCursorControl()
    }

    private static func enableBackgroundCursorControl() {
        typealias CGSConnectionID = Int32
        guard let cgsHandle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY) else { return }
        defer { dlclose(cgsHandle) }
        guard let symMain = dlsym(cgsHandle, "CGSMainConnectionID"),
              let symSet = dlsym(cgsHandle, "CGSSetConnectionProperty") else { return }
        typealias CGSMainConnectionIDFunc = @convention(c) () -> CGSConnectionID
        typealias CGSSetConnectionPropertyFunc = @convention(c) (CGSConnectionID, CGSConnectionID, CFString, CFBoolean) -> Int32
        let getMainCGS = unsafeBitCast(symMain, to: CGSMainConnectionIDFunc.self)
        let setProp = unsafeBitCast(symSet, to: CGSSetConnectionPropertyFunc.self)
        let cid = getMainCGS()
        _ = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }

    func setupTaps() {
        setupSuppressionTap()
        setupClickObservationTap()
        setupTrackPointTap()
        MultitouchBridge.shared.setButtonStateCallback { buttonState, _, _ in
            guard let im = GestureEngine.shared.inputManager else { return }
            if buttonState == 1 {
                if TouchTracker.glideActiveTouches >= 3 {
                    TouchTracker.glideClickFingerCount = TouchTracker.glideActiveTouches
                }
                im.handleClickDown()
            } else if buttonState == 0 {
                guard im.engine?.isRunning == true else { return }
                DispatchQueue.main.async { im.engine?.processClickRelease() }
            }
        }
    }


    func teardownTaps() {
        teardownSuppressionTap()
        teardownClickObservationTap()
        teardownTrackPointTap()
    }

    func setupSuppressionTap() {
        let mask = UInt64(NSEvent.EventTypeMask.gesture.rawValue)
                 | UInt64(NSEvent.EventTypeMask.pressure.rawValue)
                 | UInt64(1 << CGEventType.scrollWheel.rawValue)
                 | UInt64(1 << CGEventType.leftMouseDown.rawValue)
                 | UInt64(1 << CGEventType.leftMouseUp.rawValue)

        suppressionTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, cgEvent, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if GestureEngine.shared.inputManager.suppressionEnabled,
                       let tap = GestureEngine.shared.inputManager.suppressionTap {
                        AppLogger.debug("[Input] Suppression tap timed out — re-enabling")
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return nil
                }
                if GestureInputManager.isSecureInputActive {
                    return Unmanaged.passUnretained(cgEvent)
                }
                let im = GestureEngine.shared.inputManager!
                let interceptGesture = im.gestureSuppressionActive
                    && GestureRuleResolver.hasCustomGesture(fingers: Int(TouchTracker.glideActiveTouches))
                if type == .leftMouseDown {
                    if interceptGesture && GestureRuleResolver.hasClickRule(fingers: Int(TouchTracker.glideActiveTouches)) {
                        TouchTracker.glideClickFingerCount = TouchTracker.glideActiveTouches
                        if GestureEngine.shared.inputManager.handleClickDown() {
                            return nil
                        }
                    }
                    return Unmanaged.passUnretained(cgEvent)
                }
                if type == .leftMouseUp {
                    if interceptGesture && GestureRuleResolver.hasClickRule(fingers: Int(TouchTracker.glideActiveTouches)) {
                        let count = TouchTracker.getThreeFingerCount()
                        let peak = TouchTracker.getSessionPeakActiveTouches()
                        if TouchTracker.clickGestureMatchesFingerState(count: count, peak: peak) {
                            DispatchQueue.main.async { GestureEngine.shared.processClickRelease() }
                            return nil
                        }
                    }
                    return Unmanaged.passUnretained(cgEvent)
                }
                let isScroll = type.rawValue == CGEventType.scrollWheel.rawValue
                if isScroll {
                    if interceptGesture {
                        return nil
                    }
                    if let im = GestureEngine.shared.inputManager, im.isMomentumScrollBlocked {
                        if let ns = NSEvent(cgEvent: cgEvent) {
                            if ns.momentumPhase != [] {
                                return nil
                            }
                            if ns.phase == .began {
                                DispatchQueue.main.async { im.cancelMomentumScrollBlock() }
                            }
                        }
                    }
                }
                if interceptGesture {
                    // Deep-press events are gesture-class, so this tap swallows them
                    // while 3+ fingers are down — exactly when a force click can happen.
                    // The NSEvent pressure monitor would never see them; detect here first.
                    if !isScroll, let ns = NSEvent(cgEvent: cgEvent), ns.type == .pressure {
                        im.handlePressure(stage: ns.stage, pressure: ns.pressure)
                    }
                    // In the zoom tap window, still pass gesture-class events so the double-tap is recognized.
                    return im.tapWindowActive ? Unmanaged.passUnretained(cgEvent) : nil
                }
                return Unmanaged.passUnretained(cgEvent)
            },
            userInfo: nil)



        if let tap = suppressionTap {
            suppressionSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
            // The main run loop explicitly, not "the current one". Every caller is
            // already on main, so this changes nothing today — but a teardown that
            // resolved a different run loop than its setup would strand the source
            // on main forever, and `checkHealth` tears these down and rebuilds them.
            CFRunLoopAddSource(CFRunLoopGetMain(), suppressionSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    func setSuppressionActive(_ active: Bool) {
        gestureSuppressionActive = active
        let shouldBeActive = active || isMomentumScrollBlocked
        guard shouldBeActive != suppressionEnabled, let tap = suppressionTap else { return }
        suppressionEnabled = shouldBeActive
        CGEvent.tapEnable(tap: tap, enable: shouldBeActive)
    }

    func teardownSuppressionTap() {
        if let tap = suppressionTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = suppressionSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        // Dropping the last Swift reference is not enough to take the tap down: the
        // Mach port has to be invalidated or the tap stays registered with the
        // WindowServer, which keeps handing it events nobody reads. `checkHealth`
        // rebuilds these on every failure, so each rebuild leaked one live tap.
        if let tap = suppressionTap { CFMachPortInvalidate(tap) }
        suppressionTap    = nil
        suppressionSource = nil
        suppressionEnabled = false
        gestureSuppressionActive = false
    }

    // MARK: - TrackPoint suppression
    //
    // While the corner TrackPoint drives the cursor, the finger holding the
    // stick is still a finger on the trackpad — macOS reads its drift as
    // ordinary pointer movement and fights the synthetic motion. This tap
    // swallows native pointer movement for the duration, passing only the
    // events CursorDriver posts (identified by their source user data).
    //
    // Scroll is suppressed for the same reason: a second resting finger is what
    // puts the stick into scroll mode, and macOS reads that same pair of contacts
    // as a two-finger scroll. Left unsuppressed, every stick scroll would arrive
    // twice. Below two contacts macOS emits no scroll anyway, so covering it
    // costs the pointer mode nothing.

    func setupTrackPointTap() {
        guard trackPointTap == nil else { return }
        let mask = UInt64(1 << CGEventType.mouseMoved.rawValue)
                 | UInt64(1 << CGEventType.leftMouseDragged.rawValue)
                 | UInt64(1 << CGEventType.rightMouseDragged.rawValue)
                 | UInt64(1 << CGEventType.otherMouseDragged.rawValue)
                 | UInt64(1 << CGEventType.scrollWheel.rawValue)

        trackPointTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, cgEvent, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if GestureEngine.shared.inputManager.trackPointSuppressionEnabled,
                       let tap = GestureEngine.shared.inputManager.trackPointTap {
                        AppLogger.debug("[Input] TrackPoint tap timed out — re-enabling")
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return nil
                }
                if cgEvent.getIntegerValueField(.eventSourceUserData) == CursorDriver.syntheticMarker {
                    return Unmanaged.passUnretained(cgEvent)
                }
                if let locked = GestureEngine.shared.inputManager?.lockedCursorPosition {
                    CGWarpMouseCursorPosition(locked)
                    return nil
                }
                return nil
            },
            userInfo: nil)

        if let tap = trackPointTap {
            trackPointSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), trackPointSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    func setTrackPointSuppression(_ active: Bool) {
        setPointerSuppression(active, owner: .trackPoint)
    }

    /// Claims or releases pointer suppression on behalf of one feature. The tap
    /// stays on as long as any owner still holds it.
    func setPointerSuppression(_ active: Bool, owner: PointerSuppressionOwner) {
        if active {
            pointerSuppressionOwners.insert(owner)
            if owner == .edgeControls && lockedCursorPosition == nil {
                lockedCursorPosition = CGEvent(source: nil)?.location
            }
        } else {
            pointerSuppressionOwners.remove(owner)
            if owner == .edgeControls || pointerSuppressionOwners.isEmpty {
                lockedCursorPosition = nil
            }
        }
        applyPointerSuppression(!pointerSuppressionOwners.isEmpty)
    }

    private func applyPointerSuppression(_ active: Bool) {
        guard active != trackPointSuppressionEnabled else { return }
        // Create on demand: the tap only exists once the feature is used.
        if active && trackPointTap == nil { setupTrackPointTap() }
        trackPointSuppressionEnabled = active
        if active {
            Self.enableBackgroundCursorControl()
            CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
            if let tap = trackPointTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        } else {
            CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
            if let tap = trackPointTap {
                CGEvent.tapEnable(tap: tap, enable: false)
            }
        }
    }

    func teardownTrackPointTap() {
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        lockedCursorPosition = nil
        if let tap = trackPointTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = trackPointSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        if let tap = trackPointTap { CFMachPortInvalidate(tap) }
        trackPointTap    = nil
        trackPointSource = nil
        trackPointSuppressionEnabled = false
        pointerSuppressionOwners.removeAll()
    }

    func setupClickObservationTap() {
        guard !clickTapInstalled else { return }
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
        clickObservationTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = GestureEngine.shared.inputManager.clickObservationTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return nil
                }
                guard type == .leftMouseDown else { return Unmanaged.passUnretained(event) }
                _ = GestureEngine.shared.inputManager.handleClickDown()
                return Unmanaged.passUnretained(event)
            },
            userInfo: nil)

        if let tap = clickObservationTap {
            clickObservationSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), clickObservationSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            clickTapInstalled = true
        }
    }

    func teardownClickObservationTap() {
        if let tap = clickObservationTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = clickObservationSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        if let tap = clickObservationTap { CFMachPortInvalidate(tap) }
        clickObservationTap    = nil
        clickObservationSource = nil
        clickTapInstalled      = false
    }

    func installMonitors() {
        if let km = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { _ in
            TouchTracker.recordKeyboardActivity()
        }) { interactionMonitors.append(km) }

        if let lkm = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { event in
            TouchTracker.recordKeyboardActivity()
            return event
        }) { interactionMonitors.append(lkm) }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            self?.engine?.handleExternalInteraction()
        }) { interactionMonitors.append(m) }

        // Resolve a deferred click on release: if no deep press arrived before the
        // fingers lifted, it was a normal click. Dispatched async so it always runs
        // after the mouse-down's processClick has registered the pending click — the
        // flush itself stays inside the async for that ordering, since the pending
        // click can still be in flight at the instant the mouse-up fires. Skipping the
        // dispatch while the engine is stopped keeps every system-wide click from
        // scheduling a main-queue block that could have nothing to do.
        if let up = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] _ in
            guard self?.engine?.isRunning == true else { return }
            DispatchQueue.main.async { self?.engine?.processClickRelease() }
        }) { interactionMonitors.append(up) }

        // Fallback path only — while 3+ fingers are down the suppression tap consumes
        // pressure events before they reach this monitor, and calls handleDeepPress itself.
        let pressureMask = NSEvent.EventTypeMask(rawValue: 1 << NSEvent.EventType.pressure.rawValue)
        pressureMonitor = NSEvent.addGlobalMonitorForEvents(matching: pressureMask) { [weak self] event in
            self?.handlePressure(stage: event.stage, pressure: event.pressure)
        }
        if let pm = pressureMonitor { interactionMonitors.append(pm) }

        let appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { _ in
            _ = GestureInputManager.currentSecureInputPID(forceRefresh: true)
        }
        workspaceObservers.append(appObserver)
    }

    private let clickLock = NSLock()

    /// Stage-1 click (button down). Called from `MTRegisterButtonStateCallback`,
    /// `suppressionTap`, and `clickObservationTap`; `clickCooldown` dedupes so
    /// `processClick` (and its haptic) fires at most once per physical press.
    /// Returns true if the click matched a multi-finger gesture state (whether
    /// newly dispatched or deduplicated within the same press).
    @discardableResult
    func handleClickDown() -> Bool {
        guard let engine = engine, engine.isRunning else { return false }
        engine.cancelHoldTimer()
        let count = TouchTracker.getThreeFingerCount()
        let peak = TouchTracker.getSessionPeakActiveTouches()
        guard GestureRuleResolver.hasClickRule(fingers: count),
              TouchTracker.clickGestureMatchesFingerState(count: count, peak: peak) else { return false }
        let threshold = Settings.shared.tuning.clickThreshold(fingers: count)
        let now = ProcessInfo.processInfo.systemUptime
        pressureLock.lock()
        let defer_ = ClickPressure.shouldDeferClick(level: latestPressureLevel, threshold: threshold,
                                                    secondsSincePressureEvent: now - lastPressureEventTime)
        if defer_ { pendingPressureClickFingers = count }
        pressureLock.unlock()
        if defer_ { return true }   // swallowed; handlePressure fires it at the threshold
        clickLock.lock()
        let elapsed = now - lastClickTime
        if elapsed > clickCooldown {
            lastClickTime = now
            clickLock.unlock()
            DispatchQueue.main.async { engine.processClick(fingerCount: count) }
        } else {
            clickLock.unlock()
        }
        return true
    }

    private var isForceClickEngaged: Bool = false
    /// A force click already fired this press (latched until the level re-arms).
    var isForceClickLatched: Bool { isForceClickEngaged }

    /// A click is being held back until the press reaches its firmness threshold.
    var isPressureClickPending: Bool {
        pressureLock.lock(); defer { pressureLock.unlock() }
        return pendingPressureClickFingers != nil
    }

    func resetForceClickState() {
        isForceClickEngaged = false
        resetPressureState()
    }

    // Pressure state. Written from the event-tap thread and the NSEvent monitor
    // (main), read from the click path — all under `pressureLock`.
    private let pressureLock = NSLock()
    private var latestPressureLevel: Float = 0
    private var lastPressureEventTime: TimeInterval = 0
    /// Finger count of a click that was swallowed because it hadn't pressed hard
    /// enough yet. Fires the moment the level reaches its threshold.
    private var pendingPressureClickFingers: Int?

    func resetPressureState() {
        pressureLock.lock()
        pendingPressureClickFingers = nil
        latestPressureLevel = 0
        lastPressureEventTime = 0
        pressureLock.unlock()
    }

    /// Every pressure event funnels through here. Keeps the live level current,
    /// releases a click that was waiting on pressure, and drives force clicks.
    func handlePressure(stage: Int, pressure: Float) {
        let level = ClickPressure.level(stage: stage, pressure: pressure)
        let now = ProcessInfo.processInfo.systemUptime
        pressureLock.lock()
        latestPressureLevel = level
        lastPressureEventTime = now
        let waiting = pendingPressureClickFingers
        pressureLock.unlock()

        if let fingers = waiting,
           ClickPressure.clickReached(level: level, threshold: Settings.shared.tuning.clickThreshold(fingers: fingers)) {
            pressureLock.lock()
            let stillWaiting = pendingPressureClickFingers != nil
            pendingPressureClickFingers = nil
            pressureLock.unlock()
            if stillWaiting { fireClick(fingers: fingers) }
        }
        handleDeepPress(level: level)
        // After the click / force-click dispatches above, so the build-up sees their outcome.
        if let engine { DispatchQueue.main.async { engine.updatePressureHaptic(level: level) } }
    }

    /// A click that never reached its pressure threshold before release is dropped.
    func cancelPendingPressureClick() {
        pressureLock.lock()
        pendingPressureClickFingers = nil
        latestPressureLevel = 0
        pressureLock.unlock()
    }

    private func fireClick(fingers: Int) {
        guard let engine = engine, engine.isRunning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        clickLock.lock()
        let fire = now - lastClickTime > clickCooldown
        if fire { lastClickTime = now }
        clickLock.unlock()
        if fire { DispatchQueue.main.async { engine.processClick(fingerCount: fingers) } }
    }

    /// Deep-press → force click. Fires once the pressure level reaches the user's
    /// force threshold for the current finger count (1.0 = the stock deep press).
    /// Latched so it fires once per physical press, not continuously while held.
    func handleDeepPress(level: Float) {
        let count = TouchTracker.getThreeFingerCount()
        let threshold = Settings.shared.tuning.forceThreshold(fingers: count)
        if ClickPressure.forceRearmed(level: level, threshold: threshold) {
            isForceClickEngaged = false
            return
        }
        guard ClickPressure.forceReached(level: level, threshold: threshold),
              let engine = engine, engine.isRunning else { return }
        guard !isForceClickEngaged else { return }
        let peak = TouchTracker.getSessionPeakActiveTouches()
        guard TouchTracker.clickGestureMatchesFingerState(count: count, peak: peak) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastForceClickTime > forceCooldown else { return }
        isForceClickEngaged = true
        lastForceClickTime = now
        DispatchQueue.main.async { engine.processForceClick(fingerCount: count) }
    }

    func removeMonitors() {
        interactionMonitors.forEach { NSEvent.removeMonitor($0) }
        interactionMonitors.removeAll()
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        pressureMonitor = nil
    }

    func checkHealth() {
        if let tap = suppressionTap {
            if !CFMachPortIsValid(tap) {
                teardownSuppressionTap(); setupSuppressionTap()
            } else if !CGEvent.tapIsEnabled(tap: tap) && suppressionEnabled {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
        if let tap = clickObservationTap {
            if !CFMachPortIsValid(tap) {
                teardownClickObservationTap(); setupClickObservationTap()
            } else if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
        if let tap = trackPointTap {
            if !CFMachPortIsValid(tap) {
                // Teardown clears the owner set, so carry it across the rebuild —
                // otherwise a live TrackPoint or edge scroll loses its claim and
                // the native pointer starts fighting the synthetic events again.
                let owners = pointerSuppressionOwners
                teardownTrackPointTap(); setupTrackPointTap()
                pointerSuppressionOwners = owners
                applyPointerSuppression(!owners.isEmpty)
            } else if !CGEvent.tapIsEnabled(tap: tap) && trackPointSuppressionEnabled {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
        }
    }
}
