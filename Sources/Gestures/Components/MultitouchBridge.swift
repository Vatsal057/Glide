import Foundation

// ─────────────────────────────────────────────
// MARK: - MultitouchBridge
// ─────────────────────────────────────────────

final class MultitouchBridge {

    static let shared = MultitouchBridge()
    private init() {}

    private(set) var isRunning = false

    // MARK: Start

    func start(callback: @escaping GLDTFrameCallback) {
        guard !isRunning else { return }
        if GLDTStart(callback, nil) {
            isRunning = true
            updateMinimumContactCount()
            AppLogger.debug("[MT] Started C-Bridge")
        } else {
            AppLogger.debug("[MT] Failed to start C-Bridge. Status: \(GLDTGetLastStartStatus())")
        }
    }

    // MARK: Stop

    func stop() {
        guard isRunning else { return }
        GLDTStop()
        isRunning = false
        AppLogger.debug("[MT] Stopped C-Bridge")
    }

    // MARK: Recovery

    /// Whether the trackpad is still actually feeding the bridge. `isRunning` only
    /// records that Glide asked for a device; this asks the device.
    var isDeviceRunning: Bool { GLDTIsDeviceRunning() }

    /// Acquires a new device. The old handle can outlive the hardware it stood for
    /// across a sleep/wake cycle, so recovery means replacing it rather than
    /// starting it again.
    func restart(callback: @escaping GLDTFrameCallback) {
        stop()
        start(callback: callback)
        AppLogger.debug("[MT] Rebuilt device (running: \(isDeviceRunning))")
    }

    // MARK: Frame gating

    /// Fewest contacts a frame must carry to reach Swift. Defaults to 3 — every
    /// gesture rule's floor — so one- and two-finger cursor work never crosses
    /// the bridge. The corner TrackPoint, Edge Controls, or single-finger surface feel
    /// lower it to 1; two-finger scroll scope lowers it to 2.
    func setMinimumContactCount(_ count: Int) {
        GLDTSetMinimumContactCount(Int32(count))
    }

    /// Coordinates TrackPoint, Edge Controls, and surface-feel requirements so
    /// none overrides the other.
    func updateMinimumContactCount() {
        let trackPointActive = Settings.shared.trackPoint.enabled
        let edgeControlsActive = Settings.shared.edgeControls.enabled && (
            Settings.shared.edgeControls.topEdge != .none ||
            Settings.shared.edgeControls.bottomEdge != .none ||
            Settings.shared.edgeControls.leftEdge != .none ||
            Settings.shared.edgeControls.rightEdge != .none
        )
        let feel = Settings.shared.surfaceFeel
        let surfaceFeelActive = feel.enabled && (
            Settings.shared.hapticFeedbackEnabled || feel.soundEnabled
        )
        let surfaceFeelNeedsOne = surfaceFeelActive && (feel.contactScope == .both || feel.contactScope == .cursor)
        let surfaceFeelNeedsTwo = surfaceFeelActive && feel.contactScope == .scroll

        if trackPointActive || edgeControlsActive || surfaceFeelNeedsOne {
            setMinimumContactCount(1)
        } else if surfaceFeelNeedsTwo {
            setMinimumContactCount(2)
        } else {
            setMinimumContactCount(3)
        }
    }

    // MARK: - System Response Control

    /// Hardware force response and Taptic actuator system feedback.
    /// Setting this false silences the native physical click sound/vibration
    /// so Glide can deliver pure synthesized haptics without crunch.
    var isSystemResponseEnabled: Bool {
        get { GLDTGetSystemResponseEnabled() }
        set { _ = GLDTSetSystemResponseEnabled(newValue) }
    }

    // MARK: - Hardware Button State Callback

    /// Connects to MultitouchSupport MTRegisterButtonStateCallback for zero-latency
    /// mechanical/Taptic click detection.
    func setButtonStateCallback(_ callback: @escaping GLDTButtonStateCallback) {
        GLDTSetButtonStateCallback(callback, nil)
    }

    /// Last reported hardware button state (1 = pressed, 0 = released).
    var lastButtonState: Int32 {
        GLDTGetLastButtonState()
    }

    /// Sets the simulated button state for test harnesses.
    func setLastButtonStateForTest(_ state: Int32) {
        GLDTSetLastButtonStateForTest(state)
    }
}



