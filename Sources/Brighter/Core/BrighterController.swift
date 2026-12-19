import AppKit
import Combine
import CoreGraphics
import Foundation
import ServiceManagement

/// Live runtime state of a single connected display managed by Brighter.
struct ManagedDisplay: Identifiable, Equatable {
    let displayID: CGDirectDisplayID
    let persistentKey: String
    let name: String
    let isBuiltIn: Bool
    let supportsXDR: Bool
    let knowsExactNits: Bool
    let backend: DisplayBackendKind
    var targetNits: Double
    var displayedNits: Double
    var observedEDR: CGFloat

    var id: CGDirectDisplayID { displayID }

    var maxNits: Double {
        supportsXDR ? BrightnessCurve.xdrPeakNits : BrightnessCurve.sdrMaxNits
    }

    var zone: BrightnessZone {
        if !supportsXDR {
            if targetNits <= 0.5 { return .off }
            if targetNits >= BrightnessCurve.sdrMaxNits - 4.0 { return .sdrMax }
            return .sdr
        }
        return BrightnessCurve.zone(forNits: targetNits)
    }

    /// Normalized perceptual SDR percentage (`0...100`, pinned at `100` when in XDR).
    var sdrPercent: Int {
        if displayedNits <= 0.5 && targetNits <= 0.5 { return 0 }
        let clamped = min(BrightnessCurve.sdrMaxNits, displayedNits)
        let p = BrightnessCurve.perceptualCoordinate(forNits: clamped)
        return max(0, min(100, Int(round(p * 100.0))))
    }

    var targetSDRPercent: Int {
        if targetNits <= 0.5 { return 0 }
        let clamped = min(BrightnessCurve.sdrMaxNits, targetNits)
        let p = BrightnessCurve.perceptualCoordinate(forNits: clamped)
        return max(0, min(100, Int(round(p * 100.0))))
    }
}

/// Serializable per-display snapshot for CLI & AI tools.
struct DisplayStatusSnapshot: Codable {
    let displayID: UInt32
    let key: String
    let name: String
    let isBuiltIn: Bool
    let supportsXDR: Bool
    let backend: String
    let nits: Double
    let percent: Int
    let level: Int
    let maxLevel: Int
    let zone: String
}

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
    let routingMode: String
    let stayAwakeState: String
    let stayAwakeRemainingSeconds: Int?
    let displays: [DisplayStatusSnapshot]
    let preferences: BrighterPreferences
}

/// Central state coordinator for Brighter:
/// - Multi-display hardware control (Built-in XDR, Apple Studio Display native, Dell/third-party DDC/CI, Gamma fallback)
/// - 3 routing modes (Follow Cursor / Sync All / Lock to Display)
/// - 3-state Stay-Awake & Blackout Vibe Coding cycle with auto-cancel on F1/F2
/// - Silky 60fps perceptual ease-out & accelerated long-press glide
@MainActor
final class BrighterController: ObservableObject {
    static let shared = BrighterController()

    @Published var preferences: BrighterPreferences {
        didSet {
            preferences.save()
            syncInterceptorConfig()
        }
    }

    @Published private(set) var displays: [ManagedDisplay] = []
    @Published private(set) var activeHUDDisplayID: CGDirectDisplayID = 0
    @Published private(set) var hudActionTag: String?
    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isKeyTapActive: Bool = false
    @Published private(set) var conflictingApps: [String] = []
    @Published private(set) var launchAtLogin: Bool = false

    @Published private(set) var stayAwakeState: StayAwakeState = .off
    @Published private(set) var stayAwakeRemainingSeconds: Int?

    var onHUDTrigger: ((_ screen: NSScreen?, _ actionTag: String?) -> Void)?
    var onStatusIconUpdate: (() -> Void)?

    private let displayBridge = DisplayServicesBridge.shared
    private let ddcBridge = AppleSiliconDDCBridge.shared
    private let edrEngine = EDREngine()
    private let blackoutShields = ExternalBlackoutShieldManager()
    private let softwareDimmer = SoftwareGammaDimmer()
    private let stayAwakeManager = StayAwakeManager()
    private let keyInterceptor = BrightnessKeyInterceptor()

    private var animationTasks: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var holdArmTask: Task<Void, Never>?
    private var holdGlideTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var appMonitorTask: Task<Void, Never>?

    private var activeHoldDirection: BrightnessKeyDirection?
    private var activeHoldTargets: [CGDirectDisplayID] = []
    private var activeHoldUsesRepeatHeartbeat: Bool = true
    private var lastHoldHeartbeat: CFAbsoluteTime = 0
    private var lastRepeatStepDate: Date = .distantPast
    private var savedNitsBeforeSleep: [String: Double] = [:]
    private var preAwakeSnapshot: [String: Double] = [:]
    private var isSystemAsleep = false
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    var maxLevel: Int { preferences.curve.maxIndex }
    var sdrMaxLevel: Int { preferences.curve.sdrMaxIndex }

    /// Primary display used for menu bar icon state (built-in if present, else first display).
    var primaryDisplay: ManagedDisplay? {
        displays.first(where: { $0.isBuiltIn }) ?? displays.first
    }

    /// Display currently featured in the floating HUD.
    var hudDisplay: ManagedDisplay? {
        displays.first(where: { $0.displayID == activeHUDDisplayID }) ?? primaryDisplay
    }

    var currentZone: BrightnessZone {
        primaryDisplay?.zone ?? .sdr
    }

    var isRecordingShortcut: Bool {
        get { keyInterceptor.isRecordingShortcut }
        set { keyInterceptor.isRecordingShortcut = newValue }
    }

    var stayAwakeFormattedRemaining: String {
        stayAwakeManager.formattedRemaining
    }

    private init() {
        let loaded = BrighterPreferences.load()
        self.preferences = loaded
        syncInterceptorConfig()
        refreshLaunchAtLoginStatus()
        setupStayAwakeCallbacks()
        refreshDisplays(initialSync: true)
        setupKeyInterceptor()
        setupLifecycleObservers()
        refreshConflictingApps()
        startBackgroundMonitors()
    }

    private func syncInterceptorConfig() {
        keyInterceptor.jumpModifier = preferences.jumpModifier
        keyInterceptor.enableCommandFunctionKeys = preferences.enableCommandFunctionKeys
        keyInterceptor.stayAwakeHotkey = preferences.stayAwakeHotkey
    }

    private func setupStayAwakeCallbacks() {
        stayAwakeManager.onStateChanged = { [weak self] state, remaining in
            guard let self else { return }
            self.stayAwakeState = state
            self.stayAwakeRemainingSeconds = remaining
            self.onStatusIconUpdate?()
        }
        stayAwakeManager.onExpired = { [weak self] in
            guard let self else { return }
            self.blackoutShields.removeAll()
            self.preAwakeSnapshot.removeAll()
            self.stayAwakeState = .off
            self.stayAwakeRemainingSeconds = nil
            self.onStatusIconUpdate?()
        }
    }

    // MARK: - Display Discovery & Classification

    func refreshDisplays(initialSync: Bool = false) {
        let screens = NSScreen.screens
        let oldByKey = Dictionary(uniqueKeysWithValues: displays.map { ($0.persistentKey, $0) })

        // First collect non-Apple-native external display IDs so DDC bridge can map IOAVServices cleanly.
        var ddcCandidates: [CGDirectDisplayID] = []
        for screen in screens {
            guard let id = screen.displayID else { continue }
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            if !isBuiltIn && !displayBridge.canChangeBrightness(displayID: id) {
                ddcCandidates.append(id)
            }
        }
        ddcBridge.refreshServices(for: ddcCandidates)

        var updated: [ManagedDisplay] = []
        for screen in screens {
            guard let id = screen.displayID else { continue }
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let key = displayBridge.persistentDisplayKey(for: id)
            let rawName = screen.localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = isBuiltIn ? "Built-in" : (rawName.isEmpty ? "External Display" : rawName)
            let potentialEDR = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
            let isAppleVendor = CGDisplayVendorNumber(id) == 0x0610
            let canNative = isBuiltIn || displayBridge.canChangeBrightness(displayID: id)

            let backend: DisplayBackendKind
            let supportsXDR: Bool
            let knowsExactNits: Bool

            if isBuiltIn {
                backend = .builtInXDR
                supportsXDR = potentialEDR >= 8.0
                knowsExactNits = true
            } else if canNative {
                backend = .appleNative
                supportsXDR = false // Keep external EDR strictly untouched unless built-in; Studio Display 1st gen is 600 nits SDR
                knowsExactNits = isAppleVendor
            } else if ddcBridge.hasService(for: id) {
                backend = .ddcCI
                supportsXDR = false
                knowsExactNits = false
            } else {
                backend = .softwareGamma
                supportsXDR = false
                knowsExactNits = false
            }

            let initialNits: Double
            if let existing = oldByKey[key], !initialSync {
                initialNits = existing.targetNits
            } else if backend == .builtInXDR || backend == .appleNative,
                      let p = displayBridge.getPerceptualBrightness(displayID: id) {
                let est = BrightnessCurve.nits(forPerceptualCoordinate: Double(p))
                let nearest = preferences.curve.nearestLevel(forNits: est, allowXDR: supportsXDR)
                let snapped = preferences.curve.nits(forLevel: nearest, allowXDR: supportsXDR)
                initialNits = est <= 0.5 ? 0.0 : (abs(snapped - est) < 18 ? snapped : round(est))
            } else if backend == .ddcCI, let probed = ddcBridge.probeLuminance(displayID: id) {
                let est = BrightnessCurve.nits(forPerceptualCoordinate: Double(probed.current))
                initialNits = est <= 0.5 ? 0.0 : round(est)
            } else {
                initialNits = 325.0
            }

            updated.append(ManagedDisplay(
                displayID: id,
                persistentKey: key,
                name: displayName,
                isBuiltIn: isBuiltIn,
                supportsXDR: supportsXDR,
                knowsExactNits: knowsExactNits,
                backend: backend,
                targetNits: initialNits,
                displayedNits: initialNits,
                observedEDR: screen.maximumExtendedDynamicRangeColorComponentValue
            ))
        }

        // Keep built-in display first, then external displays in deterministic order
        updated.sort { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
            return lhs.displayID < rhs.displayID
        }

        // Remove blackout shields for any disconnected displays
        let activeIDs = Set(updated.map(\.displayID))
        for old in displays where !activeIDs.contains(old.displayID) {
            animationTasks[old.displayID]?.cancel()
            animationTasks.removeValue(forKey: old.displayID)
            blackoutShields.remove(displayID: old.displayID)
            softwareDimmer.restore(displayID: old.displayID)
        }

        self.displays = updated
        if !activeIDs.contains(activeHUDDisplayID) {
            activeHUDDisplayID = primaryDisplay?.displayID ?? 0
        }
        onStatusIconUpdate?()
        BrighterLogger.info("Detected \(updated.count) display(s): \(updated.map { "\($0.name)[\($0.backend.rawValue)]" }.joined(separator: ", "))")
    }

    // MARK: - Display Routing Policy

    /// Resolves which display(s) keyboard / mouse brightness keys should control based on `preferences.routingMode`.
    func routedTargetDisplays() -> [ManagedDisplay] {
        guard !displays.isEmpty else { return [] }
        switch preferences.routingMode {
        case .followCursor:
            if let cursorScreen = displayBridge.screenUnderMouse(),
               let id = cursorScreen.displayID,
               let match = displays.first(where: { $0.displayID == id }) {
                return [match]
            }
            return [displays[0]]

        case .syncAll:
            return displays

        case .locked:
            if let key = preferences.lockedDisplayKey,
               let match = displays.first(where: { $0.persistentKey == key }) {
                return [match]
            }
            return [primaryDisplay ?? displays[0]]
        }
    }

    /// Picks the screen where the floating HUD should appear for a given controlled display list.
    private func preferredHUDScreen(for targets: [ManagedDisplay]) -> (displayID: CGDirectDisplayID, screen: NSScreen?) {
        if targets.count == 1, let only = targets.first {
            return (only.displayID, displayBridge.screen(for: only.displayID))
        }
        if let cursorScreen = displayBridge.screenUnderMouse(),
           let cid = cursorScreen.displayID,
           targets.contains(where: { $0.displayID == cid }) {
            return (cid, cursorScreen)
        }
        if let first = targets.first {
            return (first.displayID, displayBridge.screen(for: first.displayID))
        }
        return (0, NSScreen.main)
    }

    // MARK: - Helpers for UI & Curve Indexing

    func display(for id: CGDirectDisplayID) -> ManagedDisplay? {
        displays.first(where: { $0.displayID == id })
    }

    func maxLevel(for display: ManagedDisplay) -> Int {
        display.supportsXDR ? maxLevel : sdrMaxLevel
    }

    func continuousLevel(for display: ManagedDisplay) -> Double {
        preferences.curve.continuousLevel(forNits: display.displayedNits, allowXDR: display.supportsXDR)
    }

    func targetContinuousLevel(for display: ManagedDisplay) -> Double {
        preferences.curve.continuousLevel(forNits: display.targetNits, allowXDR: display.supportsXDR)
    }

    func nearestLevel(for display: ManagedDisplay) -> Int {
        preferences.curve.nearestLevel(forNits: display.targetNits, allowXDR: display.supportsXDR)
    }

    func stopLabel(for display: ManagedDisplay) -> String {
        if display.targetNits <= 0.5 { return "灭屏" }
        if !display.supportsXDR {
            if display.targetNits >= BrightnessCurve.sdrMaxNits - 4.0 { return "100%" }
            return "\(display.targetSDRPercent)%"
        }
        if abs(display.targetNits - BrightnessCurve.sdrMaxNits) <= 4.0 { return "SDR 100%" }
        if display.targetNits >= BrightnessCurve.xdrPeakNits - 15.0 { return "满血 XDR" }
        let idx = nearestLevel(for: display)
        if idx >= 0 && idx < preferences.curve.stops.count {
            let stop = preferences.curve.stops[idx]
            if abs(stop.nits - display.targetNits) <= 18.0 {
                return stop.label
            }
        }
        return display.targetNits > BrightnessCurve.sdrMaxNits ? "XDR" : "SDR"
    }

    func statusSnapshot() -> BrighterStatusSnapshot {
        let primary = primaryDisplay
        let primaryNits = primary?.targetNits ?? 0
        let primaryLevel = primary.map { nearestLevel(for: $0) } ?? 0
        let displaySnaps = displays.map { d in
            DisplayStatusSnapshot(
                displayID: d.displayID,
                key: d.persistentKey,
                name: d.name,
                isBuiltIn: d.isBuiltIn,
                supportsXDR: d.supportsXDR,
                backend: d.backend.rawValue,
                nits: round(d.targetNits * 10) / 10,
                percent: d.targetSDRPercent,
                level: nearestLevel(for: d),
                maxLevel: maxLevel(for: d),
                zone: d.zone.rawValue
            )
        }
        return BrighterStatusSnapshot(
            running: true,
            displayName: primary?.name ?? "Built-in",
            nits: round(primaryNits * 10) / 10,
            level: primaryLevel,
            maxLevel: maxLevel,
            sdrMaxLevel: sdrMaxLevel,
            zone: currentZone.rawValue,
            edrActive: edrEngine.isActive,
            observedEDR: Double(primary?.observedEDR ?? 1.0),
            appliedGammaFactor: Double(edrEngine.lastAppliedFactor),
            accessibilityGranted: isAccessibilityGranted,
            keyTapActive: isKeyTapActive,
            launchAtLogin: launchAtLogin,
            conflictingApps: conflictingApps,
            routingMode: preferences.routingMode.rawValue,
            stayAwakeState: stayAwakeState.rawValue,
            stayAwakeRemainingSeconds: stayAwakeRemainingSeconds,
            displays: displaySnaps,
            preferences: preferences
        )
    }

    // MARK: - Key Interceptor Setup

    private func setupKeyInterceptor() {
        keyInterceptor.onBrightnessKeyDown = { [weak self] direction, isJumpShortcut, isRepeat, expectsRepeatStream in
            self?.handleBrightnessKeyDown(
                direction: direction,
                isJumpShortcut: isJumpShortcut,
                isRepeat: isRepeat,
                expectsRepeatStream: expectsRepeatStream
            )
        }
        keyInterceptor.onBrightnessKeyUp = { [weak self] direction in
            self?.handleBrightnessKeyUp(direction: direction)
        }
        keyInterceptor.onStayAwakeHotkey = { [weak self] in
            self?.cycleStayAwake(showHUD: true)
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

    // MARK: - 3-State Vibe Coding Stay-Awake & Blackout Cycle

    func cycleStayAwake(showHUD: Bool = true) {
        switch stayAwakeState {
        case .off:
            enterStayAwake(.dimKeepAwake, durationMinutes: preferences.stayAwakeDurationMinutes, showHUD: showHUD)
        case .dimKeepAwake:
            enterStayAwake(.blackoutKeepAwake, durationMinutes: preferences.stayAwakeDurationMinutes, showHUD: showHUD)
        case .blackoutKeepAwake:
            exitStayAwakeAndRestore(showHUD: showHUD)
        }
    }

    func enterStayAwake(_ mode: StayAwakeState, durationMinutes: Int? = nil, showHUD: Bool = true) {
        guard mode != .off else {
            exitStayAwakeAndRestore(showHUD: showHUD)
            return
        }

        stopHoldGlide(settle: false)

        // Capture original brightness only when entering from normal `.off` state
        if stayAwakeState == .off {
            preAwakeSnapshot = Dictionary(uniqueKeysWithValues: displays.map { ($0.persistentKey, $0.targetNits) })
        }

        let mins = durationMinutes ?? preferences.stayAwakeDurationMinutes
        stayAwakeManager.activate(mode, durationMinutes: mins)

        let durText = mins > 0 ? "\(mins)m" : "常开"
        let tag = (mode == .dimKeepAwake) ? "微光防休眠 · \(durText)" : "息屏防休眠 · \(durText)"

        let hudTarget = preferredHUDScreen(for: displays)
        activeHUDDisplayID = hudTarget.displayID
        hudActionTag = tag

        for d in displays {
            let target: Double
            if mode == .dimKeepAwake {
                // Lowest visible stop (~4 nits on built-in, gentle ultra-dim on external)
                target = preferences.curve.nits(forLevel: 1, allowXDR: d.supportsXDR)
            } else {
                target = 0.0
            }
            setTargetNits(target, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: false)
        }

        if showHUD && preferences.hudEnabled {
            onHUDTrigger?(hudTarget.screen, tag)
        }
    }

    func exitStayAwakeAndRestore(showHUD: Bool = true) {
        stopHoldGlide(settle: false)
        let snapshot = preAwakeSnapshot
        preAwakeSnapshot.removeAll()
        stayAwakeManager.deactivate()
        blackoutShields.removeAll()

        let hudTarget = preferredHUDScreen(for: displays)
        activeHUDDisplayID = hudTarget.displayID
        let tag = "已恢复正常"
        hudActionTag = tag

        for d in displays {
            let restoreNits = snapshot[d.persistentKey] ?? 325.0
            setTargetNits(restoreNits, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: false)
        }

        if showHUD && preferences.hudEnabled {
            onHUDTrigger?(hudTarget.screen, tag)
        }
    }

    /// Auto-cancels Stay-Awake mode without overwriting brightness (called when user presses F1/F2 or drags slider).
    private func cancelStayAwakeWithoutRestoring() {
        guard stayAwakeState.isActive else { return }
        BrighterLogger.info("Auto-canceling StayAwake due to manual brightness adjustment")
        preAwakeSnapshot.removeAll()
        stayAwakeManager.deactivate()
    }

    // MARK: - Keyboard & Mouse Button Control (Multi-Display Routed + Auto-Cancel + Continuous Hold)

    func handleBrightnessKeyDown(
        direction: BrightnessKeyDirection,
        isJumpShortcut: Bool,
        isRepeat: Bool,
        expectsRepeatStream: Bool = true
    ) {
        if stayAwakeState.isActive {
            cancelStayAwakeWithoutRestoring()
        }

        let now = Date()
        let targets = routedTargetDisplays()
        guard !targets.isEmpty else { return }

        if isJumpShortcut {
            guard !isRepeat else { return }
            stopHoldGlide(settle: false)
            handleJumpShortcut(direction: direction, targets: targets)
            return
        }

        if isRepeat {
            holdArmTask?.cancel()
            holdArmTask = nil
            if preferences.holdAcceleration {
                lastHoldHeartbeat = CFAbsoluteTimeGetCurrent()
                if activeHoldDirection != direction || holdGlideTask == nil {
                    startHoldGlide(direction: direction, targets: targets, usesRepeatHeartbeat: true)
                }
                return
            } else {
                guard now.timeIntervalSince(lastRepeatStepDate) >= 0.085 else { return }
                lastRepeatStepDate = now
                step(direction: direction, targets: targets, showHUD: true)
                return
            }
        }

        // Fresh keyDown (single tap OR start of a mouse/keyboard hold):
        // 1) Immediately execute a crisp normal single step (zero lag).
        // 2) Arm a 300ms hold detector so holding a mouse button bound to `⌘F1`/`⌘F2` (which does NOT emit
        //    macOS autorepeat events!) smoothly enters continuous glide/stepping until `keyUp` / `⌘` release!
        stopHoldGlide(settle: false)
        step(direction: direction, targets: targets, showHUD: true)

        activeHoldDirection = direction
        holdArmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, self.activeHoldDirection == direction else { return }
            self.holdArmTask = nil
            let liveTargets = self.routedTargetDisplays()
            guard !liveTargets.isEmpty else { return }
            if self.preferences.holdAcceleration {
                self.startHoldGlide(direction: direction, targets: liveTargets, usesRepeatHeartbeat: expectsRepeatStream)
            } else {
                self.startConstantHoldStepping(direction: direction, targets: liveTargets, usesRepeatHeartbeat: expectsRepeatStream)
            }
        }
    }

    func handleBrightnessKeyUp(direction: BrightnessKeyDirection) {
        guard activeHoldDirection == direction else { return }
        stopHoldGlide(settle: true)
    }

    /// Constant-speed continuous stepping fallback when the user disables acceleration but holds down a mouse button.
    private func startConstantHoldStepping(
        direction: BrightnessKeyDirection,
        targets: [ManagedDisplay],
        usesRepeatHeartbeat: Bool
    ) {
        holdGlideTask?.cancel()
        activeHoldDirection = direction
        activeHoldTargets = targets.map(\.displayID)
        activeHoldUsesRepeatHeartbeat = usesRepeatHeartbeat
        lastHoldHeartbeat = CFAbsoluteTimeGetCurrent()

        holdGlideTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let holdStart = CFAbsoluteTimeGetCurrent()
            while !Task.isCancelled && self.activeHoldDirection == direction {
                let now = CFAbsoluteTimeGetCurrent()
                if self.activeHoldUsesRepeatHeartbeat && (now - self.lastHoldHeartbeat > 0.42) {
                    self.stopHoldGlide(settle: false)
                    return
                }
                if now - holdStart > 5.0 {
                    self.stopHoldGlide(settle: false)
                    return
                }
                let liveTargets = self.displays.filter { self.activeHoldTargets.contains($0.displayID) }
                guard !liveTargets.isEmpty else { return }
                self.step(direction: direction, targets: liveTargets, showHUD: true)
                let allAtEdge = liveTargets.allSatisfy { d in
                    direction == .down ? d.targetNits <= 0.5 : d.targetNits >= d.maxNits - 1.0
                }
                if allAtEdge {
                    self.stopHoldGlide(settle: false)
                    return
                }
                try? await Task.sleep(for: .milliseconds(95))
            }
        }
    }

    func step(direction: BrightnessKeyDirection, targets: [ManagedDisplay]? = nil, showHUD: Bool = true) {
        let resolved = targets ?? routedTargetDisplays()
        guard !resolved.isEmpty else { return }

        let hudTarget = preferredHUDScreen(for: resolved)
        activeHUDDisplayID = hudTarget.displayID
        let tag: String? = (preferences.routingMode == .syncAll && resolved.count > 1) ? "多屏联动" : nil
        hudActionTag = tag

        if preferences.routingMode == .syncAll && resolved.count > 1 {
            // Compute shared master step from the primary (or XDR-capable) display so all screens move in lockstep!
            let leader = resolved.first(where: { $0.supportsXDR }) ?? resolved[0]
            let nextLeaderNits = direction == .up
                ? preferences.curve.nextHigherNits(from: leader.targetNits, allowXDR: leader.supportsXDR)
                : preferences.curve.nextLowerNits(from: leader.targetNits, allowXDR: leader.supportsXDR)
            for d in resolved {
                let targetNits = d.supportsXDR ? nextLeaderNits : min(BrightnessCurve.sdrMaxNits, nextLeaderNits)
                setTargetNits(targetNits, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: true)
            }
        } else {
            for d in resolved {
                let nextNits = direction == .up
                    ? preferences.curve.nextHigherNits(from: d.targetNits, allowXDR: d.supportsXDR)
                    : preferences.curve.nextLowerNits(from: d.targetNits, allowXDR: d.supportsXDR)
                setTargetNits(nextNits, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: true)
            }
        }

        if showHUD && preferences.hudEnabled {
            onHUDTrigger?(hudTarget.screen, tag)
        }
    }

    private func handleJumpShortcut(direction: BrightnessKeyDirection, targets: [ManagedDisplay]) {
        let mod = preferences.jumpModifier.symbol
        let hudTarget = preferredHUDScreen(for: targets)
        activeHUDDisplayID = hudTarget.displayID

        switch direction {
        case .down:
            let tag = "\(mod) 灭屏"
            hudActionTag = tag
            for d in targets {
                setTargetNits(0.0, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: true)
            }
            if preferences.hudEnabled { onHUDTrigger?(hudTarget.screen, tag) }

        case .up:
            let leader = targets.first(where: { $0.displayID == hudTarget.displayID }) ?? targets[0]
            let tag: String
            let leaderTarget: Double

            if !leader.supportsXDR {
                leaderTarget = BrightnessCurve.sdrMaxNits
                tag = "\(mod) 100%"
            } else if leader.targetNits < BrightnessCurve.sdrMaxNits - 1.0 {
                leaderTarget = BrightnessCurve.sdrMaxNits
                tag = "\(mod) 600 SDR"
            } else {
                let customTarget = max(700.0, min(BrightnessCurve.xdrPeakNits, preferences.jumpXDRNits))
                if abs(leader.targetNits - customTarget) <= 25.0 && customTarget < BrightnessCurve.xdrPeakNits - 25.0 {
                    leaderTarget = BrightnessCurve.xdrPeakNits
                    tag = "\(mod) 满血 XDR"
                } else {
                    leaderTarget = customTarget
                    tag = customTarget >= BrightnessCurve.xdrPeakNits - 15.0
                        ? "\(mod) 满血 XDR"
                        : "\(mod) XDR \(Int(round(customTarget)))"
                }
            }

            hudActionTag = tag
            for d in targets {
                let clamped = d.supportsXDR ? leaderTarget : min(BrightnessCurve.sdrMaxNits, leaderTarget)
                setTargetNits(clamped, for: d.displayID, animated: true, showHUD: false, actionTag: tag, cancelAwake: true)
            }
            if preferences.hudEnabled { onHUDTrigger?(hudTarget.screen, tag) }
        }
    }

    /// Continuous 60Hz perceptual velocity-accelerated glide when holding F1/F2 or a mouse `⌘F1`/`⌘F2` button.
    private func startHoldGlide(
        direction: BrightnessKeyDirection,
        targets: [ManagedDisplay],
        usesRepeatHeartbeat: Bool
    ) {
        for d in targets {
            animationTasks[d.displayID]?.cancel()
            animationTasks.removeValue(forKey: d.displayID)
        }
        holdGlideTask?.cancel()

        activeHoldDirection = direction
        activeHoldTargets = targets.map(\.displayID)
        activeHoldUsesRepeatHeartbeat = usesRepeatHeartbeat
        lastHoldHeartbeat = CFAbsoluteTimeGetCurrent()

        let hudTarget = preferredHUDScreen(for: targets)
        activeHUDDisplayID = hudTarget.displayID
        let tag: String? = (preferences.routingMode == .syncAll && targets.count > 1) ? "多屏联动" : nil
        hudActionTag = tag

        let leader = targets.first(where: { $0.supportsXDR }) ?? targets[0]
        let anySupportsXDR = targets.contains(where: { $0.supportsXDR })
        let maxP = anySupportsXDR
            ? BrightnessCurve.perceptualCoordinate(forNits: BrightnessCurve.xdrPeakNits)
            : 1.0
        let startedBelowSDR = leader.displayedNits < BrightnessCurve.sdrMaxNits - 4.0

        holdGlideTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let holdStart = CFAbsoluteTimeGetCurrent()
            var lastFrame = holdStart
            var currentP = BrightnessCurve.perceptualCoordinate(forNits: leader.displayedNits)
            var passedSDRDetent = !startedBelowSDR || !anySupportsXDR
            var sdrDetentUntil: CFAbsoluteTime = 0
            var lastHUDKeepalive: CFAbsoluteTime = 0

            let vInitial: Double = 0.32
            let vMax: Double = 1.42
            let accelRampSec: Double = 1.10

            while !Task.isCancelled && self.activeHoldDirection == direction {
                let now = CFAbsoluteTimeGetCurrent()
                if self.activeHoldUsesRepeatHeartbeat && (now - self.lastHoldHeartbeat > 0.42) {
                    self.stopHoldGlide(settle: true)
                    return
                }
                // Absolute safety ceiling for non-repeat mouse holds in case keyUp is ever lost
                if !self.activeHoldUsesRepeatHeartbeat && (now - holdStart > 4.0) {
                    self.stopHoldGlide(settle: true)
                    return
                }

                let dt = min(0.05, max(0.004, now - lastFrame))
                lastFrame = now

                let u = min(1.0, max(0.0, (now - holdStart) / accelRampSec))
                let smoothU = u * u * (3.0 - 2.0 * u)
                let velocity = vInitial + (vMax - vInitial) * smoothU

                if direction == .up {
                    if !passedSDRDetent && currentP < 1.0 && (currentP + velocity * dt) >= 1.0 {
                        currentP = 1.0
                        passedSDRDetent = true
                        sdrDetentUntil = now + 0.135
                    } else if now < sdrDetentUntil {
                        currentP = 1.0
                    } else {
                        currentP = min(maxP, currentP + velocity * dt)
                    }
                } else {
                    currentP = max(0.0, currentP - velocity * dt)
                }

                let leaderNits = BrightnessCurve.nits(forPerceptualCoordinate: currentP)
                let reachedBoundary = (direction == .down && currentP <= 0.0005)
                    || (direction == .up && currentP >= maxP - 0.0005)

                for id in self.activeHoldTargets {
                    guard let idx = self.displays.firstIndex(where: { $0.displayID == id }) else { continue }
                    let d = self.displays[idx]
                    let nits = d.supportsXDR ? leaderNits : min(BrightnessCurve.sdrMaxNits, leaderNits)
                    self.displays[idx].targetNits = nits
                    self.displays[idx].displayedNits = nits
                    self.applyHardware(for: self.displays[idx], nits: nits, animating: !reachedBoundary)
                }
                self.onStatusIconUpdate?()

                if self.preferences.hudEnabled && (now - lastHUDKeepalive) >= 0.25 {
                    lastHUDKeepalive = now
                    self.onHUDTrigger?(hudTarget.screen, tag)
                }

                if reachedBoundary {
                    for id in self.activeHoldTargets {
                        guard let idx = self.displays.firstIndex(where: { $0.displayID == id }) else { continue }
                        let d = self.displays[idx]
                        let finalNits = direction == .down ? 0.0 : d.maxNits
                        self.displays[idx].targetNits = finalNits
                        self.displays[idx].displayedNits = finalNits
                        self.applyHardware(for: self.displays[idx], nits: finalNits, animating: false)
                    }
                    self.onStatusIconUpdate?()
                    if self.preferences.hudEnabled { self.onHUDTrigger?(hudTarget.screen, tag) }
                    self.activeHoldDirection = nil
                    self.activeHoldTargets = []
                    self.holdGlideTask = nil
                    return
                }

                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func stopHoldGlide(settle: Bool) {
        holdArmTask?.cancel()
        holdArmTask = nil
        let wasGliding = (holdGlideTask != nil)
        let targetIDs = activeHoldTargets
        holdGlideTask?.cancel()
        holdGlideTask = nil
        activeHoldDirection = nil
        activeHoldTargets = []

        guard settle && wasGliding else { return }

        for id in targetIDs {
            guard let idx = displays.firstIndex(where: { $0.displayID == id }) else { continue }
            let d = displays[idx]
            let nits = d.displayedNits
            let finalNits: Double
            if nits < 3.0 {
                finalNits = 0.0
            } else if abs(nits - BrightnessCurve.sdrMaxNits) < 18.0 {
                finalNits = BrightnessCurve.sdrMaxNits
            } else if d.supportsXDR && nits > BrightnessCurve.xdrPeakNits - 30.0 {
                finalNits = BrightnessCurve.xdrPeakNits
            } else {
                finalNits = round(nits)
            }
            displays[idx].targetNits = finalNits
            displays[idx].displayedNits = finalNits
            applyHardware(for: displays[idx], nits: finalNits, animating: false)
        }
        onStatusIconUpdate?()
    }

    // MARK: - Direct Per-Display & Global Setters (Popover, Menu, CLI)

    func setLevel(_ level: Int, for displayID: CGDirectDisplayID? = nil, animated: Bool = true, showHUD: Bool = false, actionTag: String? = nil) {
        let targetID = displayID ?? primaryDisplay?.displayID ?? 0
        guard let d = display(for: targetID) else { return }
        let nits = preferences.curve.nits(forLevel: level, allowXDR: d.supportsXDR)
        setTargetNits(nits, for: targetID, animated: animated, showHUD: showHUD, actionTag: actionTag)
    }

    func jumpToBlackout(for displayID: CGDirectDisplayID? = nil, showHUD: Bool = false) {
        let targetID = displayID ?? primaryDisplay?.displayID ?? 0
        setTargetNits(0.0, for: targetID, animated: true, showHUD: showHUD, actionTag: showHUD ? "灭屏" : nil)
    }

    func jumpToSDRMax(for displayID: CGDirectDisplayID? = nil, showHUD: Bool = false) {
        let targetID = displayID ?? primaryDisplay?.displayID ?? 0
        setTargetNits(BrightnessCurve.sdrMaxNits, for: targetID, animated: true, showHUD: showHUD, actionTag: showHUD ? "600 SDR" : nil)
    }

    func jumpToCustomXDR(for displayID: CGDirectDisplayID? = nil, showHUD: Bool = false) {
        let targetID = displayID ?? primaryDisplay?.displayID ?? 0
        let target = max(700.0, min(BrightnessCurve.xdrPeakNits, preferences.jumpXDRNits))
        setTargetNits(target, for: targetID, animated: true, showHUD: showHUD, actionTag: showHUD ? "XDR \(Int(round(target)))" : nil)
    }

    func jumpToMaxXDR(for displayID: CGDirectDisplayID? = nil, showHUD: Bool = false) {
        let targetID = displayID ?? primaryDisplay?.displayID ?? 0
        guard let d = display(for: targetID) else { return }
        setTargetNits(d.maxNits, for: targetID, animated: true, showHUD: showHUD, actionTag: showHUD ? "满血 XDR" : nil)
    }

    /// Smoothly animates a specific display to `newNits` at 60Hz in human perceptual space.
    func setTargetNits(
        _ newNits: Double,
        for displayID: CGDirectDisplayID,
        animated: Bool = true,
        showHUD: Bool = false,
        actionTag: String? = nil,
        cancelAwake: Bool = true
    ) {
        if cancelAwake && stayAwakeState.isActive {
            cancelStayAwakeWithoutRestoring()
        }

        guard let idx = displays.firstIndex(where: { $0.displayID == displayID }) else { return }
        let d = displays[idx]
        let clamped = max(0.0, min(d.maxNits, newNits))
        let startP = BrightnessCurve.perceptualCoordinate(forNits: d.displayedNits)
        let targetP = BrightnessCurve.perceptualCoordinate(forNits: clamped)

        displays[idx].targetNits = clamped
        if showHUD {
            activeHUDDisplayID = displayID
            hudActionTag = actionTag
        }

        animationTasks[displayID]?.cancel()
        animationTasks.removeValue(forKey: displayID)

        let baseDurationSec = max(0.06, min(0.48, preferences.transitionDurationMs / 1000.0))
        let deltaP = abs(targetP - startP)
        let durationSec = deltaP > 0.35 ? min(0.42, baseDurationSec * 1.25) : baseDurationSec

        if !animated || deltaP < 0.0015 {
            displays[idx].displayedNits = clamped
            applyHardware(for: displays[idx], nits: clamped, animating: false)
            onStatusIconUpdate?()
            if showHUD && preferences.hudEnabled {
                onHUDTrigger?(displayBridge.screen(for: displayID), actionTag)
            }
            return
        }

        if showHUD && preferences.hudEnabled {
            onHUDTrigger?(displayBridge.screen(for: displayID), actionTag)
        }
        onStatusIconUpdate?()

        animationTasks[displayID] = Task { @MainActor [weak self] in
            guard let self else { return }
            let startTime = CFAbsoluteTimeGetCurrent()

            while !Task.isCancelled {
                guard let liveIdx = self.displays.firstIndex(where: { $0.displayID == displayID }) else { return }
                let elapsed = CFAbsoluteTimeGetCurrent() - startTime
                let t = min(1.0, elapsed / durationSec)
                let inv = 1.0 - t
                let eased = 1.0 - (inv * inv * inv)

                let currentP = startP + (targetP - startP) * eased
                let currentNits = BrightnessCurve.nits(forPerceptualCoordinate: currentP)
                let stillAnimating = t < 1.0

                self.displays[liveIdx].displayedNits = currentNits
                self.applyHardware(for: self.displays[liveIdx], nits: currentNits, animating: stillAnimating)

                if !stillAnimating {
                    break
                }
                try? await Task.sleep(for: .milliseconds(16))
            }

            guard !Task.isCancelled,
                  let finalIdx = self.displays.firstIndex(where: { $0.displayID == displayID }) else { return }
            self.displays[finalIdx].displayedNits = clamped
            self.applyHardware(for: self.displays[finalIdx], nits: clamped, animating: false)
            self.animationTasks.removeValue(forKey: displayID)
            self.onStatusIconUpdate?()
        }
    }

    private func applyHardware(for display: ManagedDisplay, nits: Double, animating: Bool) {
        let id = display.displayID
        let (perceptualSDR, xdrAmount) = BrightnessCurve.hardwareComponents(forNits: nits)

        switch display.backend {
        case .builtInXDR:
            if xdrAmount <= 0.0005 {
                edrEngine.setXDRAmount(0.0, animating: animating)
                displayBridge.setPerceptualBrightness(perceptualSDR, displayID: id)
            } else {
                displayBridge.setPerceptualBrightness(1.0, displayID: id)
                edrEngine.setXDRAmount(xdrAmount, animating: animating)
            }
            if let screen = displayBridge.screen(for: id),
               let idx = displays.firstIndex(where: { $0.displayID == id }) {
                displays[idx].observedEDR = screen.maximumExtendedDynamicRangeColorComponentValue
            }

        case .appleNative:
            displayBridge.setPerceptualBrightness(perceptualSDR, displayID: id)
            if let screen = displayBridge.screen(for: id) {
                blackoutShields.setBlackout(nits <= 0.5 && !animating, for: id, screen: screen)
            }

        case .ddcCI:
            ddcBridge.setBrightness(perceptualSDR, displayID: id)
            if let screen = displayBridge.screen(for: id) {
                blackoutShields.setBlackout(nits <= 0.5 && !animating, for: id, screen: screen)
            }

        case .softwareGamma:
            softwareDimmer.setBrightness(perceptualSDR, displayID: id)
            if let screen = displayBridge.screen(for: id) {
                blackoutShields.setBlackout(nits <= 0.5 && !animating, for: id, screen: screen)
            }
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
        updated.routingMode = .followCursor
        updated.lockedDisplayKey = nil
        updated.stayAwakeHotkey = .defaultStayAwake
        updated.stayAwakeDurationMinutes = 60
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
        BrighterLogger.info("System/screen entering sleep")
        for task in animationTasks.values { task.cancel() }
        animationTasks.removeAll()
        stopHoldGlide(settle: false)

        savedNitsBeforeSleep.removeAll()
        for d in displays where d.supportsXDR && d.targetNits > BrightnessCurve.sdrMaxNits {
            savedNitsBeforeSleep[d.persistentKey] = d.targetNits
        }
        edrEngine.disengage()
    }

    private func handleDidWake(source: String) {
        isSystemAsleep = false
        BrighterLogger.info("Wake received (\(source)); verifying event tap & displays")
        refreshAccessibilityAndStartTap(promptIfNeeded: false)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1000))
            guard let self, !self.isSystemAsleep else { return }
            self.refreshAccessibilityAndStartTap(promptIfNeeded: false)
            self.refreshDisplays(initialSync: false)

            guard let builtInID = self.displayBridge.builtInDisplayID(),
                  CGDisplayIsAsleep(builtInID) == 0 else {
                BrighterLogger.info("Built-in display still asleep after \(source) (DarkWake); deferring restore")
                return
            }

            if let restored = self.savedNitsBeforeSleep["builtin"] {
                self.savedNitsBeforeSleep.removeValue(forKey: "builtin")
                self.setTargetNits(restored, for: builtInID, animated: true, showHUD: false, cancelAwake: false)
            } else {
                self.edrEngine.handleDisplayParametersChanged()
            }
        }
    }

    private func handleSessionActive(source: String) {
        isSystemAsleep = false
        BrighterLogger.info("Session became active (\(source)); ensuring event tap is alive")
        refreshAccessibilityAndStartTap(promptIfNeeded: false)
        if let builtInID = displayBridge.builtInDisplayID(),
           let restored = savedNitsBeforeSleep["builtin"],
           CGDisplayIsAsleep(builtInID) == 0 {
            savedNitsBeforeSleep.removeValue(forKey: "builtin")
            setTargetNits(restored, for: builtInID, animated: true, showHUD: false, cancelAwake: false)
        }
    }

    private func handleDisplayParametersChanged() {
        refreshDisplays(initialSync: false)
        if let builtIn = displays.first(where: { $0.isBuiltIn }), builtIn.targetNits > BrightnessCurve.sdrMaxNits {
            edrEngine.handleDisplayParametersChanged()
        } else {
            edrEngine.disengage()
        }
    }

    func shutdownAndRestore() {
        for task in animationTasks.values { task.cancel() }
        animationTasks.removeAll()
        holdArmTask?.cancel()
        holdGlideTask?.cancel()
        permissionPollTask?.cancel()
        appMonitorTask?.cancel()
        stayAwakeManager.deactivate()
        blackoutShields.removeAll()
        softwareDimmer.restoreAll()
        keyInterceptor.stop()
        edrEngine.disengage()
        EDREngine.restoreSystemGammaImmediately()
    }
}
