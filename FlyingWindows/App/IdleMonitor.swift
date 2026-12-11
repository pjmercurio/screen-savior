import Cocoa

/// Polls macOS's built-in idle-time counter (the same signal the real
/// screensaver/lock-screen use) — no Accessibility or Input Monitoring
/// permission required, since this queries aggregate idle time rather than
/// individual keystrokes/clicks.
final class IdleMonitor {

    private var timer: Timer?
    private(set) var thresholdSeconds: TimeInterval
    private var hasFiredForCurrentIdlePeriod = false

    var onIdleThresholdReached: (() -> Void)?

    init(thresholdSeconds: TimeInterval) {
        self.thresholdSeconds = thresholdSeconds
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.checkIdle()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func updateThreshold(_ seconds: TimeInterval) {
        thresholdSeconds = seconds
    }

    /// Call once the flying-windows overlay has finished and been
    /// dismissed, so the very next idle check doesn't immediately re-fire
    /// before the user has done anything new.
    func resetIdleTracking() {
        hasFiredForCurrentIdlePeriod = false
    }

    private func checkIdle() {
        let idleSeconds = Self.systemIdleSeconds()
        if idleSeconds >= thresholdSeconds {
            guard !hasFiredForCurrentIdlePeriod else { return }
            hasFiredForCurrentIdlePeriod = true
            onIdleThresholdReached?()
        } else {
            hasFiredForCurrentIdlePeriod = false
        }
    }

    private static func systemIdleSeconds() -> TimeInterval {
        // kCGAnyInputEventType, expressed the way Swift's CGEventType
        // bridging requires it (there's no dedicated "any event" case).
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}
