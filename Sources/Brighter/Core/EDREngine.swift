import AppKit
import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore

/// 1x1 Metal view that renders an extended-range pixel (`rgba16Float`, `extendedLinearSRGB`)
/// to engage macOS EDR headroom on the built-in Liquid Retina XDR display.
private final class MetalEDRTriggerView: MTKView, MTKViewDelegate {
    private let extendedColorSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
    private var commandQueue: MTLCommandQueue?

    init(frame: CGRect, clearValue: Double = 1.6) {
        super.init(frame: frame, device: MTLCreateSystemDefaultDevice())

        guard let device else { return }
        autoResizeDrawable = false
        drawableSize = CGSize(width: 1, height: 1)
        commandQueue = device.makeCommandQueue()
        delegate = self
        colorPixelFormat = .rgba16Float
        colorspace = extendedColorSpace
        clearColor = MTLClearColorMake(clearValue, clearValue, clearValue, 1.0)
        preferredFramesPerSecond = 5

        if let metalLayer = self.layer as? CAMetalLayer {
            metalLayer.wantsExtendedDynamicRangeContent = true
            metalLayer.isOpaque = false
            metalLayer.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            metalLayer.pixelFormat = .rgba16Float
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func draw(in view: MTKView) {
        guard let commandQueue,
              let descriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}

/// Borderless, click-through 1x1 window placed at the top-left corner of the built-in display
/// above the shielding level so EDR stays active across all Spaces and fullscreen apps.
private final class MetalEDRTriggerWindow: NSWindow {
    private var triggerView: MetalEDRTriggerView?

    init(screen: NSScreen) {
        let origin = CGPoint(x: screen.frame.origin.x, y: screen.frame.origin.y + screen.frame.height - 1)
        let rect = NSRect(origin: origin, size: NSSize(width: 1, height: 1))
        super.init(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)

        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        collectionBehavior = [
            .stationary,
            .canJoinAllSpaces,
            .ignoresCycle,
            .canJoinAllApplications,
            .fullScreenAuxiliary
        ]
        animationBehavior = .none
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        canHide = false
        alphaValue = 1.0

        let view = MetalEDRTriggerView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        self.triggerView = view
        self.contentView = view
    }

    func reposition(for screen: NSScreen) {
        let origin = CGPoint(x: screen.frame.origin.x, y: screen.frame.origin.y + screen.frame.height - 1)
        setFrameOrigin(origin)
        orderFrontRegardless()
        triggerView?.isPaused = false
        triggerView?.draw()
    }

    /// Safely stops the MTKView's display link before closing the window so Metal never fires
    /// into a torn-down window during sleep/wake GPU power transitions.
    func tearDownAndClose() {
        triggerView?.isPaused = true
        triggerView?.delegate = nil
        contentView = nil
        triggerView = nil
        orderOut(nil)
        close()
    }
}

/// Neutral baseline Gamma LUT captured from CoreGraphics before applying EDR scaling.
private struct CapturedGammaTable {
    static let tableSize: UInt32 = 256
    static let fadedOutEndpointThreshold: CGGammaValue = 0.25

    var red: [CGGammaValue]
    var green: [CGGammaValue]
    var blue: [CGGammaValue]

    var isFadedOut: Bool {
        max(red.last ?? 0, green.last ?? 0, blue.last ?? 0) < Self.fadedOutEndpointThreshold
    }

    static func capture(displayID: CGDirectDisplayID) -> CapturedGammaTable? {
        var r = [CGGammaValue](repeating: 0, count: Int(tableSize))
        var g = [CGGammaValue](repeating: 0, count: Int(tableSize))
        var b = [CGGammaValue](repeating: 0, count: Int(tableSize))
        var sampleCount: UInt32 = 0
        let err = CGGetDisplayTransferByTable(displayID, tableSize, &r, &g, &b, &sampleCount)
        guard err == .success else { return nil }
        return CapturedGammaTable(red: r, green: g, blue: b)
    }

    @discardableResult
    func apply(to displayID: CGDirectDisplayID, factor: Float) -> CGError {
        var r = red
        var g = green
        var b = blue
        if abs(factor - 1.0) > 0.0001 {
            for i in 0..<r.count {
                r[i] *= factor
                g[i] *= factor
                b[i] *= factor
            }
        }
        return CGSetDisplayTransferByTable(displayID, Self.tableSize, &r, &g, &b)
    }
}

/// Manages XDR unlock via BrightIntosh's 1x1 Metal EDR trigger + flicker-free Gamma scaling:
/// - Pauses background integrity writes during active brightness animations (zero writer races).
/// - Scales applied Gamma smoothly in lockstep with live macOS EDR headroom readiness (zero white-clipping flash).
/// - Smoothly fades Gamma to 1.000 before closing the Metal overlay (zero abrupt ColorSync snap).
@MainActor
final class EDREngine {
    nonisolated private static let colorLock = NSLock()

    private(set) var isActive = false
    private(set) var currentXDRAmount: Float = 0.0
    private(set) var lastObservedEDR: CGFloat = 1.0
    private(set) var lastAppliedFactor: Float = 1.0

    /// True while BrighterController's 60fps transition animator is driving frames.
    /// Background polling yields while animating so Gamma is never written by two loops at once.
    var isExternallyAnimating = false

    private var triggerWindow: MetalEDRTriggerWindow?
    private var baselineGamma: CapturedGammaTable?
    private var activeDisplayID: CGDirectDisplayID?
    private var monitorTask: Task<Void, Never>?
    private var fastMonitorUntil: Date = .distantPast

    /// Calibrated for 600-nit SDR Apple Silicon Liquid Retina XDR displays (Mac15,6).
    private let referenceEDR: Float = 2.66
    private let maxBonusGamma: Float = 0.52
    private let maximumEDR: Float = 16.0

    nonisolated static func restoreSystemGammaImmediately() {
        colorLock.lock()
        defer { colorLock.unlock() }
        CGDisplayRestoreColorSyncSettings()
    }

    nonisolated private static func applyLocked(baseline: CapturedGammaTable, displayID: CGDirectDisplayID, factor: Float) {
        colorLock.lock()
        defer { colorLock.unlock() }
        baseline.apply(to: displayID, factor: factor)
    }

    /// Sets normalized XDR boost (`0.0` = OFF, `0.001...1.0` = active XDR boost).
    func setXDRAmount(_ amount: Float, animating: Bool = false) {
        isExternallyAnimating = animating
        let clamped = max(0, min(1, amount))

        if clamped <= 0.0005 {
            currentXDRAmount = 0.0
            if animating {
                // During a downward fade, smoothly commit factor 1.0 without abrupt ColorSync reset.
                if let displayID = activeDisplayID, let baseline = baselineGamma, abs(lastAppliedFactor - 1.0) > 0.001 {
                    lastAppliedFactor = 1.0
                    Self.colorLock.lock()
                    baseline.apply(to: displayID, factor: 1.0)
                    Self.colorLock.unlock()
                }
            } else if isActive || triggerWindow != nil || baselineGamma != nil {
                disengage()
            }
            return
        }

        guard let screen = DisplayServicesBridge.shared.builtInScreen(),
              let displayID = screen.displayID else {
            return
        }
        if CGDisplayIsAsleep(displayID) != 0 {
            return
        }

        let wasActive = isActive
        currentXDRAmount = clamped
        activeDisplayID = displayID
        isActive = true

        if baselineGamma == nil {
            if let captured = CapturedGammaTable.capture(displayID: displayID), !captured.isFadedOut {
                baselineGamma = captured
            } else {
                startTriggerWindow(on: screen)
                fastMonitorUntil = Date().addingTimeInterval(2.5)
                startMonitorIfNeeded()
                return
            }
        }

        startTriggerWindow(on: screen)

        if !wasActive {
            fastMonitorUntil = Date().addingTimeInterval(2.5)
        }

        applyGammaForCurrentState(screen: screen, displayID: displayID, slewLimit: animating ? nil : 0.018)
        startMonitorIfNeeded()
    }

    /// Completely shuts down EDR overlay and restores native ColorSync / Gamma state cleanly.
    func disengage() {
        monitorTask?.cancel()
        monitorTask = nil
        isExternallyAnimating = false
        isActive = false
        currentXDRAmount = 0.0

        if let displayID = activeDisplayID, let baseline = baselineGamma {
            Self.colorLock.lock()
            baseline.apply(to: displayID, factor: 1.0)
            Self.colorLock.unlock()
        }
        lastAppliedFactor = 1.0

        triggerWindow?.tearDownAndClose()
        triggerWindow = nil
        baselineGamma = nil
        activeDisplayID = nil

        Self.restoreSystemGammaImmediately()
    }

    func handleDisplayParametersChanged() {
        guard isActive else { return }
        guard let screen = DisplayServicesBridge.shared.builtInScreen(),
              let displayID = screen.displayID,
              CGDisplayIsAsleep(displayID) == 0 else {
            disengage()
            return
        }

        if activeDisplayID != displayID {
            disengage()
            return
        }

        triggerWindow?.reposition(for: screen)
        fastMonitorUntil = Date().addingTimeInterval(1.5)
        if !isExternallyAnimating {
            applyGammaForCurrentState(screen: screen, displayID: displayID, slewLimit: 0.025)
        }
    }

    private func startTriggerWindow(on screen: NSScreen) {
        if let existing = triggerWindow {
            existing.reposition(for: screen)
        } else {
            let window = MetalEDRTriggerWindow(screen: screen)
            triggerWindow = window
            window.reposition(for: screen)
        }
    }

    /// Computes target Gamma factor gated smoothly by real-time macOS EDR headroom readiness
    /// so whites never clip or flash before the display ramps EDR from 1.0 -> 2.66.
    private func computeTargetGammaFactor(currentEDR: CGFloat, amount: Float) -> Float {
        guard maximumEDR > referenceEDR else { return 1.0 }
        let edr = Float(currentEDR)

        // Smooth readiness gate as macOS ramps EDR headroom from 1.00 -> 2.66
        let readiness = max(0.0, min(1.0, (edr - 1.02) / (referenceEDR - 1.02)))
        guard readiness > 0.005 else {
            return 1.0
        }

        let clampedEDR = min(max(edr, referenceEDR), maximumEDR)
        let fullFactor = 1.0 + maxBonusGamma * (1.0 - (clampedEDR - referenceEDR) / (maximumEDR - referenceEDR))
        let desiredFactor = 1.0 + (fullFactor - 1.0) * amount
        return 1.0 + (desiredFactor - 1.0) * readiness
    }

    private func applyGammaForCurrentState(screen: NSScreen, displayID: CGDirectDisplayID, slewLimit: Float?) {
        guard let baseline = baselineGamma else { return }
        let currentEDR = screen.maximumExtendedDynamicRangeColorComponentValue
        lastObservedEDR = currentEDR

        let target = computeTargetGammaFactor(currentEDR: currentEDR, amount: currentXDRAmount)
        let nextFactor: Float
        if let limit = slewLimit {
            let delta = target - lastAppliedFactor
            if abs(delta) > limit {
                nextFactor = lastAppliedFactor + (delta > 0 ? limit : -limit)
            } else {
                nextFactor = target
            }
        } else {
            nextFactor = target
        }

        guard abs(nextFactor - lastAppliedFactor) > 0.0008 else { return }
        lastAppliedFactor = nextFactor

        Self.colorLock.lock()
        baseline.apply(to: displayID, factor: nextFactor)
        Self.colorLock.unlock()
    }

    private func startMonitorIfNeeded() {
        guard monitorTask == nil else { return }
        monitorTask = Task { @MainActor [weak self] in
            defer { self?.monitorTask = nil }
            while !Task.isCancelled {
                guard let self, self.isActive else { return }

                // Smooth 60Hz catch-up while EDR headroom is ramping; quiet 500ms integrity checks once settled.
                let isRamping = Date() < self.fastMonitorUntil
                let interval: Duration = isRamping ? .milliseconds(16) : .milliseconds(500)
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, self.isActive else { return }

                // Never fight BrighterController's active transition animation!
                if self.isExternallyAnimating {
                    continue
                }

                guard let screen = DisplayServicesBridge.shared.builtInScreen(),
                      let displayID = screen.displayID else {
                    self.disengage()
                    return
                }
                if CGDisplayIsAsleep(displayID) != 0 {
                    continue
                }

                if self.baselineGamma == nil {
                    if let captured = CapturedGammaTable.capture(displayID: displayID), !captured.isFadedOut {
                        self.baselineGamma = captured
                    } else {
                        continue
                    }
                }

                let edr = screen.maximumExtendedDynamicRangeColorComponentValue
                let desiredFactor = self.computeTargetGammaFactor(currentEDR: edr, amount: self.currentXDRAmount)

                if abs(desiredFactor - self.lastAppliedFactor) > 0.002 {
                    self.fastMonitorUntil = max(self.fastMonitorUntil, Date().addingTimeInterval(0.35))
                    self.applyGammaForCurrentState(screen: screen, displayID: displayID, slewLimit: 0.016)
                } else if !isRamping,
                          let baseline = self.baselineGamma,
                          let live = CapturedGammaTable.capture(displayID: displayID),
                          !live.isFadedOut {
                    let expected = (baseline.red.last ?? 1.0) * desiredFactor
                    let observed = live.red.last ?? 1.0
                    if abs(observed - expected) > 0.012 {
                        self.lastAppliedFactor = desiredFactor
                        Self.applyLocked(baseline: baseline, displayID: displayID, factor: desiredFactor)
                    }
                }
            }
        }
    }
}
