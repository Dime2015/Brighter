import AppKit
import Combine
import CoreGraphics
import Foundation
import ServiceManagement

/// Serializable runtime snapshot exposed to the `brighter` CLI and external AI tools.
struct BrighterStatusSnapshot: Codable {
    let running: Bool
    let displayName: String
    let nits: Double
    let level: Int
    let maxLevel: Int
    let sdrMaxLevel: Int
    let zone: String
    let edrActive: Bool
    let observedEDR: Double
    let appliedGammaFactor: Double
    let accessibilityGranted: Bool
    let keyTapActive: Bool
    let launchAtLogin: Bool
    let conflictingApps: [String]
    let preferences: BrighterPreferences
}

/// Central state coordinator for Brighter:
/// dynamic segmented nonlinear curve, silky 60fps perceptual ease-out transitions (zero flashes),
/// Modifier+F1/F2 jump shortcuts, EDR lifecycle, sleep/wake safety, and Login Item state.
@MainActor
final class BrighterController: ObservableObject {
    static let shared = BrighterController()

    @Published var preferences: BrighterPreferences {
        didSet {
            preferences.save()
            keyInterceptor.jumpModifier = preferences.jumpModifier
            keyInterceptor.enableCommandFunctionKeys = preferences.enableCommandFunctionKeys
        }
    }

    @Published private(set) var targetNits: Double = 225.0
    @Published private(set) var displayedNits: Double = 225.0
    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isKeyTapActive: Bool = false
    @Published private(set) var conflictingApps: [String] = []
    @Published private(set) var launchAtLogin: Bool = false
    @Published private(set) var builtInDisplayName: String = "Built-in XDR"
    @Published private(set) var hudActionTag: String?
    @Published private(set) var lastObservedEDR: CGFloat = 1.0

    var onHUDTrigger: ((_ actionTag: String?) -> Void)?
    var onStatusIconUpdate: (() -> Void)?

    private let displayBridge = DisplayServicesBridge.shared
    private let edrEngine = EDREngine()
    private let keyInterceptor = BrightnessKeyInterceptor()

    private var animationTask: Task<Void, Never>?
    private var holdGlideTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var appMonitorTask: Task<Void, Never>?

    private var activeHoldDirection: BrightnessKeyDirection?
    private var lastHoldHeartbeat: CFAbsoluteTime = 0
    private var lastRepeatStepDate: Date = .distantPast
    private var savedNitsBeforeSleep: Double?
    private var isSystemAsleep = false
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    var maxLevel: Int { preferences.curve.maxIndex }
    var sdrMaxLevel: Int { preferences.curve.sdrMaxIndex }

    var currentZone: BrightnessZone {
        BrightnessCurve.zone(forNits: targetNits)
    }

    var continuousLevel: Double {
        preferences.curve.continuousLevel(forNits: displayedNits)
    }

    var targetContinuousLevel: Double {
        preferences.curve.continuousLevel(forNits: targetNits)
    }

    var nearestLevel: Int {
        preferences.curve.nearestLevel(forNits: targetNits)
    }

    var currentStopLabel: String {
        if targetNits <= 0.5 { return "灭屏" }
        if abs(targetNits - BrightnessCurve.sdrMaxNits) <= 4.0 { return "SDR 100%" }
        if targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "满血 XDR" }
        let idx = nearestLevel
        if idx >= 0 && idx < preferences.curve.stops.count {
            let stop = preferences.curve.stops[idx]
            if abs(stop.nits - targetNits) <= 18.0 {
                return stop.label
            }
        }
        return targetNits > BrightnessCurve.sdrMaxNits ? "XDR" : "SDR"
    }

    var formattedNitsNumber: String {
        if targetNits <= 0.5 { return "0" }
        if targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "MAX" }
        return "\(Int(round(targetNits)))"
    }

    var formattedNits: String {
        if targetNits <= 0.5 { return "OFF" }
        if targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "MAX XDR" }
        return "\(Int(round(targetNits))) nits"
    }

    private init() {
        let loaded = BrighterPreferences.load()
        self.preferences = loaded
        self.keyInterceptor.jumpModifier = loaded.jumpModifier
        self.keyInterceptor.enableCommandFunctionKeys = loaded.enableCommandFunctionKeys
        refreshLaunchAtLoginStatus()
        syncFromHardwareInitialState()
        setupKeyInterceptor()
        setupLifecycleObservers()
        refreshConflictingApps()
        startBackgroundMonitors()
    }

    func statusSnapshot() -> BrighterStatusSnapshot {
        BrighterStatusSnapshot(
            running: true,
            displayName: builtInDisplayName,
            nits: round(targetNits * 10) / 10,
            level: nearestLevel,
            maxLevel: maxLevel,
            sdrMaxLevel: sdrMaxLevel,
            zone: currentZone.rawValue,
            edrActive: edrEngine.isActive,
            observedEDR: Double(lastObservedEDR),
            appliedGammaFactor: Double(edrEngine.lastAppliedFactor),
            accessibilityGranted: isAccessibilityGranted,
            keyTapActive: isKeyTapActive,
            launchAtLogin: launchAtLogin,
            conflictingApps: conflictingApps,
            preferences: preferences
        )
    }

    // MARK: - Initialization & Hardware Sync

    private func syncFromHardwareInitialState() {
        if let screen = displayBridge.builtInScreen() {
            builtInDisplayName = screen.localizedName.isEmpty ? "Built-in XDR" : screen.localizedName
            lastObservedEDR = screen.maximumExtendedDynamicRangeColorComponentValue
        }
        if let id = displayBridge.builtInDisplayID(),
           let perceptual = displayBridge.getPerceptualBrightness(displayID: id) {
            let estimatedNits = BrightnessCurve.nits(forPerceptualCoordinate: Double(perceptual))
            let nearest = preferences.curve.nearestLevel(forNits: estimatedNits)
            let snapped = preferences.curve.nits(forLevel: nearest)
            targetNits = estimatedNits <= 0.5 ? 0.0 : (abs(snapped - estimatedNits) < 18 ? snapped : round(estimatedNits))
            displayedNits = targetNits
        }
    }

    private func setupKeyInterceptor() {
        keyInterceptor.onBrightnessKeyDown = { [weak self] direction, isJumpShortcut, isRepeat in
            self?.handleBrightnessKeyDown(direction: direction, isJumpShortcut: isJumpShortcut, isRepeat: isRepeat)
        }
        keyInterceptor.onBrightnessKeyUp = { [weak self] direction in
            self?.handleBrightnessKeyUp(direction: direction)
        }
        refreshAccessibilityAndStartTap(promptIfNeeded: false)
    }

    func refreshAccessibilityAndStartTap(promptIfNeeded: Bool = false) {
        let trusted = BrightnessKeyInterceptor.isAccessibilityTrusted
        isAccessibilityGranted = trusted
        if trusted {
            isKeyTapActive = keyInterceptor.ensureAlive()
        } else {
            keyInterceptor.stop()
            isKeyTapActive = false
            if promptIfNeeded {
                BrightnessKeyInterceptor.requestAccessibilityPrompt()
            }
        }
    }

    func openAccessibilitySettings() {
        BrightnessKeyInterceptor.openAccessibilitySettings()
    }

    // MARK: - Keyboard Control (Single-Step + Silky Accelerated Hold + Modifier Instant Jumps)

    func handleBrightnessKeyDown(direction: BrightnessKeyDirection, isJumpShortcut: Bool, isRepeat: Bool) {
        let now = Date()

        if isJumpShortcut {
            guard !isRepeat else { return }
            stopHoldGlide(settle: false)
            handleJumpShortcut(direction: direction)
            return
        }

        if isRepeat {
            if preferences.holdAcceleration {
                lastHoldHeartbeat = CFAbsoluteTimeGetCurrent()
                if activeHoldDirection != direction || holdGlideTask == nil {
                    startHoldGlide(direction: direction)
                }
                return
            } else {
                guard now.timeIntervalSince(lastRepeatStepDate) >= 0.085 else { return }
                lastRepeatStepDate = now
                step(direction: direction, showHUD: true)
                return
            }
        }

        // Fresh single tap: cancel any lingering hold glide and perform crisp normal 1-step fade.
        stopHoldGlide(settle: false)
        step(direction: direction, showHUD: true)
    }

    func handleBrightnessKeyUp(direction: BrightnessKeyDirection) {
        guard activeHoldDirection == direction else { return }
        stopHoldGlide(settle: true)
    }

    /// Continuous 60Hz perceptual velocity-accelerated glide when holding F1 or F2:
    /// - Starts calm and controlled (`0.32 p/s`), gently accelerating via smoothstep up to `1.42 p/s`
    ///   as hold intent becomes unmistakable.
    /// - Includes a whisper-subtle 135ms magnetic detent right at 600 nits when climbing up from SDR,
    ///   preventing accidental XDR overshoot while letting continued hold sweep cleanly into XDR.
    private func startHoldGlide(direction: BrightnessKeyDirection) {
        animationTask?.cancel()
        animationTask = nil
        holdGlideTask?.cancel()

        activeHoldDirection = direction
        lastHoldHeartbeat = CFAbsoluteTimeGetCurrent()
        hudActionTag = nil

        let maxP = BrightnessCurve.perceptualCoordinate(forNits: BrightnessCurve.xdrPeakNits)
        let startedBelowSDR = displayedNits < BrightnessCurve.sdrMaxNits - 4.0

        holdGlideTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let holdStart = CFAbsoluteTimeGetCurrent()
            var lastFrame = holdStart
            var currentP = BrightnessCurve.perceptualCoordinate(forNits: self.displayedNits)
            var passedSDRDetent = !startedBelowSDR
            var sdrDetentUntil: CFAbsoluteTime = 0
            var lastHUDKeepalive: CFAbsoluteTime = 0

            // Restrained, luxury velocity curve in perceptual coordinate space (0.0...1.562)
            let vInitial: Double = 0.32   // Calm start (~3 steps/sec)
            let vMax: Double = 1.42       // Effortless cruise when clearly aiming for 0 or MAX
            let accelRampSec: Double = 1.10

            while !Task.isCancelled && self.activeHoldDirection == direction {
                let now = CFAbsoluteTimeGetCurrent()

                // Safety heartbeat: if macOS ever misses keyUp (e.g. lock/sleep), stop cleanly after 0.42s.
                if now - self.lastHoldHeartbeat > 0.42 {
                    self.stopHoldGlide(settle: true)
                    return
                }

                let dt = min(0.05, max(0.004, now - lastFrame))
                lastFrame = now

                // Smoothstep acceleration ramp (gentle S-curve: zero jerk at start, restrained top speed)
                let holdElapsed = now - holdStart
                let u = min(1.0, max(0.0, holdElapsed / accelRampSec))
                let smoothU = u * u * (3.0 - 2.0 * u)
                let velocity = vInitial + (vMax - vInitial) * smoothU

                if direction == .up {
                    if !passedSDRDetent && currentP < 1.0 && (currentP + velocity * dt) >= 1.0 {
                        // Soft magnetic kiss at exact 600 nits native SDR 100%
                        currentP = 1.0
                        passedSDRDetent = true
                        sdrDetentUntil = now + 0.135
                    } else if now < sdrDetentUntil {
                        // Whisper-brief magnetic pause at 600 nits so user can release cleanly on SDR MAX
                        currentP = 1.0
                    } else {
                        currentP = min(maxP, currentP + velocity * dt)
                    }
                } else {
                    currentP = max(0.0, currentP - velocity * dt)
                }

                let nextNits = BrightnessCurve.nits(forPerceptualCoordinate: currentP)
                let reachedBoundary = (direction == .down && currentP <= 0.0005)
                    || (direction == .up && currentP >= maxP - 0.0005)

                self.targetNits = nextNits
                self.displayedNits = nextNits
                self.applyHardware(forNits: nextNits, animating: !reachedBoundary)
                self.onStatusIconUpdate?()

                // Keep top Liquid Glass HUD continuously visible while gliding
                if self.preferences.hudEnabled && (now - lastHUDKeepalive) >= 0.25 {
                    lastHUDKeepalive = now
                    self.onHUDTrigger?(nil)
                }

                if reachedBoundary {
                    // Cleanly settle right on 0 nits or 1600 nits ceiling
                    let finalNits = direction == .down ? 0.0 : BrightnessCurve.xdrPeakNits
                    self.targetNits = finalNits
                    self.displayedNits = finalNits
                    self.applyHardware(forNits: finalNits, animating: false)
                    self.onStatusIconUpdate?()
                    if self.preferences.hudEnabled { self.onHUDTrigger?(nil) }
                    self.activeHoldDirection = nil
                    self.holdGlideTask = nil
                    return
                }

                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func stopHoldGlide(settle: Bool) {
        let wasGliding = (holdGlideTask != nil)
        holdGlideTask?.cancel()
        holdGlideTask = nil
        activeHoldDirection = nil

        guard settle && wasGliding else { return }

        // Soft magnetic landing near hardware anchors (0, 600 SDR, 1600 MAX), otherwise settle gently right where released.
        let nits = displayedNits
        let finalNits: Double
        if nits < 3.0 {
            finalNits = 0.0
        } else if abs(nits - BrightnessCurve.sdrMaxNits) < 18.0 {
            finalNits = BrightnessCurve.sdrMaxNits
        } else if nits > BrightnessCurve.xdrPeakNits - 30.0 {
            finalNits = BrightnessCurve.xdrPeakNits
        } else {
            finalNits = round(nits)
        }

        targetNits = finalNits
        displayedNits = finalNits
        applyHardware(forNits: finalNits, animating: false)
        onStatusIconUpdate?()
        if preferences.hudEnabled {
            onHUDTrigger?(nil)
        }
    }

    func step(direction: BrightnessKeyDirection, showHUD: Bool = true) {
        let next = direction == .up
            ? preferences.curve.nextHigherNits(from: targetNits)
            : preferences.curve.nextLowerNits(from: targetNits)
        setTargetNits(next, animated: true, showHUD: showHUD, actionTag: nil)
    }

    private func handleJumpShortcut(direction: BrightnessKeyDirection) {
        let mod = preferences.jumpModifier.symbol
        switch direction {
        case .down:
            setTargetNits(0.0, animated: true, showHUD: true, actionTag: "\(mod) 灭屏")

        case .up:
            if targetNits < BrightnessCurve.sdrMaxNits - 1.0 {
                setTargetNits(BrightnessCurve.sdrMaxNits, animated: true, showHUD: true, actionTag: "\(mod) 600 SDR")
            } else {
                let customTarget = max(700.0, min(BrightnessCurve.xdrPeakNits, preferences.jumpXDRNits))
                if abs(targetNits - customTarget) <= 25.0 && customTarget < BrightnessCurve.xdrPeakNits - 25.0 {
                    setTargetNits(BrightnessCurve.xdrPeakNits, animated: true, showHUD: true, actionTag: "\(mod) 满血 XDR")
                } else {
                    let tag = customTarget >= BrightnessCurve.xdrPeakNits - 15.0
                        ? "\(mod) 满血 XDR"
                        : "\(mod) XDR \(Int(round(customTarget)))"
                    setTargetNits(customTarget, animated: true, showHUD: true, actionTag: tag)
                }
            }
        }
    }

    // MARK: - Direct Actions & Level Setting

    func setLevel(_ level: Int, animated: Bool = true, showHUD: Bool = false, actionTag: String? = nil) {
        let nits = preferences.curve.nits(forLevel: level)
        setTargetNits(nits, animated: animated, showHUD: showHUD, actionTag: actionTag)
    }

    func jumpToBlackout(showHUD: Bool = false) {
        setTargetNits(0.0, animated: true, showHUD: showHUD, actionTag: showHUD ? "灭屏" : nil)
    }

    func jumpToSDRMax(showHUD: Bool = false) {
        setTargetNits(BrightnessCurve.sdrMaxNits, animated: true, showHUD: showHUD, actionTag: showHUD ? "600 SDR" : nil)
    }

    func jumpToCustomXDR(showHUD: Bool = false) {
        let target = max(700.0, min(BrightnessCurve.xdrPeakNits, preferences.jumpXDRNits))
        setTargetNits(target, animated: true, showHUD: showHUD, actionTag: showHUD ? "XDR \(Int(round(target)))" : nil)
    }

    func jumpToMaxXDR(showHUD: Bool = false) {
        setTargetNits(BrightnessCurve.xdrPeakNits, animated: true, showHUD: showHUD, actionTag: showHUD ? "满血 XDR" : nil)
    }

    /// Sets target equivalent nits with silky, eye-friendly progressive ease-out interpolation
    /// strictly in **human perceptual space** at 60Hz (zero dark-end flashes, zero Gamma stutter).
    func setTargetNits(_ newNits: Double, animated: Bool = true, showHUD: Bool = false, actionTag: String? = nil) {
        let clamped = max(0.0, min(BrightnessCurve.xdrPeakNits, newNits))
        let startP = BrightnessCurve.perceptualCoordinate(forNits: displayedNits)
        let targetP = BrightnessCurve.perceptualCoordinate(forNits: clamped)
        targetNits = clamped
        hudActionTag = actionTag

        animationTask?.cancel()
        animationTask = nil

        let baseDurationSec = max(0.06, min(0.48, preferences.transitionDurationMs / 1000.0))
        // Scale long jumps gently (e.g. Shift+F1 blackout from 600 -> 0) so big drops feel graceful, not abrupt.
        let deltaP = abs(targetP - startP)
        let durationSec = deltaP > 0.35 ? min(0.42, baseDurationSec * 1.25) : baseDurationSec

        if !animated || deltaP < 0.0015 {
            displayedNits = clamped
            applyHardware(forNits: clamped, animating: false)
            onStatusIconUpdate?()
            if showHUD && preferences.hudEnabled { onHUDTrigger?(actionTag) }
            return
        }

        if showHUD && preferences.hudEnabled {
            onHUDTrigger?(actionTag)
        }
        onStatusIconUpdate?()

        // 60Hz (~16ms) perceptual-space cubic ease-out matches Apple Silicon DCP refresh cleanly without jitter
        animationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let startTime = CFAbsoluteTimeGetCurrent()

            while !Task.isCancelled {
                let elapsed = CFAbsoluteTimeGetCurrent() - startTime
                let t = min(1.0, elapsed / durationSec)
                // Gentle cubic ease-out: responsive start, butter-soft landing
                let inv = 1.0 - t
                let eased = 1.0 - (inv * inv * inv)

                let currentP = startP + (targetP - startP) * eased
                let currentNits = BrightnessCurve.nits(forPerceptualCoordinate: currentP)
                let stillAnimating = t < 1.0

                self.displayedNits = currentNits
                self.applyHardware(forNits: currentNits, animating: stillAnimating)

                if !stillAnimating {
                    break
                }
                try? await Task.sleep(for: .milliseconds(16))
            }

            guard !Task.isCancelled else { return }
            self.displayedNits = clamped
            self.applyHardware(forNits: clamped, animating: false)
            self.animationTask = nil
            self.onStatusIconUpdate?()
        }
    }

    private func applyHardware(forNits nits: Double, animating: Bool) {
        guard let displayID = displayBridge.builtInDisplayID() else { return }
        let (perceptualSDR, xdrAmount) = BrightnessCurve.hardwareComponents(forNits: nits)

        if xdrAmount <= 0.0005 {
            edrEngine.setXDRAmount(0.0, animating: animating)
            displayBridge.setPerceptualBrightness(perceptualSDR, displayID: displayID)
        } else {
            displayBridge.setPerceptualBrightness(1.0, displayID: displayID)
            edrEngine.setXDRAmount(xdrAmount, animating: animating)
        }

        if let screen = displayBridge.builtInScreen() {
            lastObservedEDR = screen.maximumExtendedDynamicRangeColorComponentValue
        }
    }

    // MARK: - Curve & Preference Editing

    func applyPreset(_ preset: CurvePreset) {
        var updated = preferences
        updated.preset = preset
        updated.curve = preset.makeCurve()
        preferences = updated
    }

    func updateStopNits(index: Int, nits: Double) {
        var updated = preferences
        updated.curve.updateNits(at: index, to: nits)
        preferences = updated
    }

    @discardableResult
    func applyCustomCurve(nitsValues: [Double]) -> Bool {
        guard let custom = BrightnessCurve.custom(nitsValues: nitsValues) else { return false }
        var updated = preferences
        updated.curve = custom
        preferences = updated
        return true
    }

    func resetDefaultCurve() {
        var updated = preferences
        updated.preset = .balanced
        updated.curve = CurvePreset.balanced.makeCurve()
        updated.jumpModifier = .shift
        updated.jumpXDRNits = 1200.0
        updated.transitionDurationMs = 240.0
        updated.hudPosition = .top
        updated.hudEnabled = true
        updated.holdAcceleration = true
        updated.enableCommandFunctionKeys = true
        preferences = updated
    }

    // MARK: - Launch at Login (SMAppService)

    func refreshLaunchAtLoginStatus() {
        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Brighter SMAppService error: %@", error.localizedDescription)
        }
        refreshLaunchAtLoginStatus()
    }

    // MARK: - Conflicting App Detection

    func refreshConflictingApps() {
        let signatures: [(name: String, bundleIDs: Set<String>)] = [
            ("Lunar", ["fyi.lunar.Lunar"]),
            ("BrightIntosh", ["de.brightintosh.BrightIntosh", "de.brightintosh.BrightIntosh-App-Store"]),
            ("Vivid", ["com.getvivid.vivid", "com.getvivid.Vivid"]),
            ("BetterDisplay", ["pro.betterdisplay.BetterDisplay", "com.github.wulkano.BetterDisplay"]),
            ("MonitorControl", ["app.monitorcontrol.MonitorControl", "me.guillaumeb.MonitorControl"])
        ]
        var detected: [String] = []
        for app in NSWorkspace.shared.runningApplications {
            guard let bid = app.bundleIdentifier else { continue }
            for sig in signatures where sig.bundleIDs.contains(bid) {
                if !detected.contains(sig.name) {
                    detected.append(sig.name)
                }
            }
        }
        if conflictingApps != detected {
            conflictingApps = detected
        }
    }

    // MARK: - Lifecycle, Sleep/Wake & Emergency Restoration

    private func setupLifecycleObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default

        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleWillSleep() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleWillSleep() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleDidWake(source: "systemWake") }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleDidWake(source: "screensWake") }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleSessionActive(source: "sessionActive") }
        })
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleDisplayParametersChanged() }
        })
        observers.append(nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.shutdownAndRestore() }
        })

        let dnc = DistributedNotificationCenter.default()
        distributedObservers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleSessionActive(source: "screenUnlocked") }
        })

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, refcon in
            guard let refcon else { return }
            if flags.contains(.beginConfigurationFlag) {
                EDREngine.restoreSystemGammaImmediately()
                return
            }
            let controller = Unmanaged<BrighterController>.fromOpaque(refcon).takeUnretainedValue()
            DispatchQueue.main.async {
                controller.handleDisplayParametersChanged()
            }
        }, userInfo)
    }

    private func startBackgroundMonitors() {
        permissionPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.0))
                guard let self else { return }
                let trusted = BrightnessKeyInterceptor.isAccessibilityTrusted
                let healthy = self.keyInterceptor.isTapHealthy
                if trusted != self.isAccessibilityGranted || (trusted && !healthy) {
                    self.refreshAccessibilityAndStartTap(promptIfNeeded: false)
                }
            }
        }

        appMonitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5.0))
                guard let self else { return }
                self.refreshConflictingApps()
            }
        }
    }

    private func handleWillSleep() {
        guard !isSystemAsleep else { return }
        isSystemAsleep = true
        BrighterLogger.info("System/screen entering sleep (targetNits=\(Int(round(targetNits))))")
        animationTask?.cancel()
        animationTask = nil
        stopHoldGlide(settle: false)
        savedNitsBeforeSleep = targetNits > BrightnessCurve.sdrMaxNits ? targetNits : nil
        edrEngine.disengage()
    }

    private func handleDidWake(source: String) {
        isSystemAsleep = false
        BrighterLogger.info("Wake received (\(source)); verifying event tap & display state")
        refreshAccessibilityAndStartTap(promptIfNeeded: false)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1000))
            guard let self, !self.isSystemAsleep else { return }
            self.refreshAccessibilityAndStartTap(promptIfNeeded: false)

            // Ignore DarkWake cycles where the built-in display is still physically asleep.
            guard let displayID = self.displayBridge.builtInDisplayID(),
                  CGDisplayIsAsleep(displayID) == 0 else {
                BrighterLogger.info("Built-in display still asleep after \(source) (DarkWake); deferring restore")
                return
            }

            if let restored = self.savedNitsBeforeSleep {
                self.savedNitsBeforeSleep = nil
                self.setTargetNits(restored, animated: true, showHUD: false)
            } else {
                self.edrEngine.handleDisplayParametersChanged()
            }
        }
    }

    private func handleSessionActive(source: String) {
        isSystemAsleep = false
        BrighterLogger.info("Session became active (\(source)); ensuring event tap is alive")
        refreshAccessibilityAndStartTap(promptIfNeeded: false)
        if let restored = savedNitsBeforeSleep,
           let displayID = displayBridge.builtInDisplayID(),
           CGDisplayIsAsleep(displayID) == 0 {
            savedNitsBeforeSleep = nil
            setTargetNits(restored, animated: true, showHUD: false)
        }
    }

    private func handleDisplayParametersChanged() {
        if let screen = displayBridge.builtInScreen() {
            builtInDisplayName = screen.localizedName.isEmpty ? "Built-in XDR" : screen.localizedName
            lastObservedEDR = screen.maximumExtendedDynamicRangeColorComponentValue
        }
        if targetNits > BrightnessCurve.sdrMaxNits {
            edrEngine.handleDisplayParametersChanged()
        } else {
            edrEngine.disengage()
        }
    }

    func shutdownAndRestore() {
        animationTask?.cancel()
        holdGlideTask?.cancel()
        permissionPollTask?.cancel()
        appMonitorTask?.cancel()
        keyInterceptor.stop()
        edrEngine.disengage()
        EDREngine.restoreSystemGammaImmediately()
    }
}
