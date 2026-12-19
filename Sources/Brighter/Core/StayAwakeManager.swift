import Foundation
import IOKit.pwr_mgt

/// Holds macOS `IOPMAssertion`s to keep the Mac fully awake (CPU, network, SSH, dev servers, Orca)
/// during Vibe Coding dim/blackout sessions, with an automatic countdown expiration timer.
@MainActor
final class StayAwakeManager {
    private(set) var state: StayAwakeState = .off
    private(set) var expiresAt: Date?

    var onStateChanged: ((_ state: StayAwakeState, _ remainingSeconds: Int?) -> Void)?
    var onExpired: (() -> Void)?

    private var systemAssertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var tickerTask: Task<Void, Never>?

    var remainingSeconds: Int? {
        guard state.isActive, let expiresAt else { return nil }
        return max(0, Int(ceil(expiresAt.timeIntervalSinceNow)))
    }

    var formattedRemaining: String {
        guard state.isActive else { return "" }
        guard let sec = remainingSeconds else { return "常开" }
        let mins = sec / 60
        let secs = sec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Activates `.dimKeepAwake` or `.blackoutKeepAwake` with a duration in minutes (`0` = unlimited).
    func activate(_ newState: StayAwakeState, durationMinutes: Int) {
        guard newState != .off else {
            deactivate()
            return
        }

        state = newState
        if durationMinutes > 0 {
            expiresAt = Date().addingTimeInterval(TimeInterval(durationMinutes * 60))
        } else {
            expiresAt = nil
        }

        acquireAssertions(reason: newState == .blackoutKeepAwake
            ? "Brighter Blackout Keep-Awake (Vibe Coding)"
            : "Brighter Dim Keep-Awake (Vibe Coding)"
        )
        startTickerIfNeeded()
        BrighterLogger.info("StayAwake activated: \(newState.rawValue), minutes=\(durationMinutes)")
        onStateChanged?(state, remainingSeconds)
    }

    func deactivate() {
        let wasActive = state.isActive
        tickerTask?.cancel()
        tickerTask = nil
        state = .off
        expiresAt = nil
        releaseAssertions()
        if wasActive {
            BrighterLogger.info("StayAwake deactivated; normal system sleep restored")
        }
        onStateChanged?(.off, nil)
    }

    private func acquireAssertions(reason: String) {
        // Hold PreventUserIdleSystemSleep so CPU, Wi-Fi, SSH, and background servers never sleep.
        if systemAssertionID == 0 {
            var id: IOPMAssertionID = 0
            let res = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason as CFString,
                &id
            )
            if res == kIOReturnSuccess {
                systemAssertionID = id
            }
        }
        // Hold PreventUserIdleDisplaySleep so macOS does not trigger screen lock / clamshell-like sleep
        // while Brighter keeps the panel ultra-dim or physically blacked out.
        if displayAssertionID == 0 {
            var id: IOPMAssertionID = 0
            let res = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason as CFString,
                &id
            )
            if res == kIOReturnSuccess {
                displayAssertionID = id
            }
        }
    }

    private func releaseAssertions() {
        if systemAssertionID != 0 {
            IOPMAssertionRelease(systemAssertionID)
            systemAssertionID = 0
        }
        if displayAssertionID != 0 {
            IOPMAssertionRelease(displayAssertionID)
            displayAssertionID = 0
        }
    }

    private func startTickerIfNeeded() {
        tickerTask?.cancel()
        tickerTask = nil
        guard expiresAt != nil else { return }

        tickerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.state.isActive else { return }
                if let rem = self.remainingSeconds {
                    if rem <= 0 {
                        BrighterLogger.info("StayAwake timer expired cleanly")
                        self.deactivate()
                        self.onExpired?()
                        return
                    }
                    self.onStateChanged?(self.state, rem)
                }
            }
        }
    }

    deinit {
        if systemAssertionID != 0 {
            IOPMAssertionRelease(systemAssertionID)
        }
        if displayAssertionID != 0 {
            IOPMAssertionRelease(displayAssertionID)
        }
    }
}
