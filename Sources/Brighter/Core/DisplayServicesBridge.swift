import AppKit
import CoreGraphics
import Foundation

/// Dynamic bridge to Apple's private `DisplayServices.framework` for direct hardware
/// backlight control of the built-in Apple Silicon Liquid Retina XDR display.
final class DisplayServicesBridge: @unchecked Sendable {
    static let shared = DisplayServicesBridge()

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool

    private let handle: UnsafeMutableRawPointer?
    private let getBrightnessFn: GetBrightnessFn?
    private let setBrightnessFn: SetBrightnessFn?
    private let getLinearBrightnessFn: GetBrightnessFn?
    private let setLinearBrightnessFn: SetBrightnessFn?
    private let canChangeFn: CanChangeFn?

    private init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        let h = dlopen(path, RTLD_LAZY)
        self.handle = h

        func load<T>(_ symbol: String, as type: T.Type) -> T? {
            guard let h, let ptr = dlsym(h, symbol) else { return nil }
            return unsafeBitCast(ptr, to: type)
        }

        self.getBrightnessFn = load("DisplayServicesGetBrightness", as: GetBrightnessFn.self)
        self.setBrightnessFn = load("DisplayServicesSetBrightness", as: SetBrightnessFn.self)
        self.getLinearBrightnessFn = load("DisplayServicesGetLinearBrightness", as: GetBrightnessFn.self)
        self.setLinearBrightnessFn = load("DisplayServicesSetLinearBrightness", as: SetBrightnessFn.self)
        self.canChangeFn = load("DisplayServicesCanChangeBrightness", as: CanChangeFn.self)
    }

    var isAvailable: Bool {
        getBrightnessFn != nil && setBrightnessFn != nil
    }

    func builtInDisplayID() -> CGDirectDisplayID? {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return nil
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return nil
        }
        return displays.first { CGDisplayIsBuiltin($0) != 0 }
    }

    @MainActor
    func builtInScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let id = screen.displayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
    }

    @MainActor
    func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == displayID }
    }

    @MainActor
    func screenUnderMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let hit = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return hit
        }
        return NSScreen.main ?? builtInScreen() ?? NSScreen.screens.first
    }

    /// Stable human-friendly identifier for a display that persists across reboots & replugs.
    func persistentDisplayKey(for displayID: CGDirectDisplayID) -> String {
        if CGDisplayIsBuiltin(displayID) != 0 {
            return "builtin"
        }
        let vendor = CGDisplayVendorNumber(displayID)
        let model = CGDisplayModelNumber(displayID)
        let serial = CGDisplaySerialNumber(displayID)
        return String(format: "ext-%04x-%04x-%08x", vendor, model, serial)
    }

    func canChangeBrightness(displayID: CGDirectDisplayID) -> Bool {
        canChangeFn?(displayID) ?? true
    }

    /// Reads the native perceptual hardware brightness (`0.0 ... 1.0`).
    func getPerceptualBrightness(displayID: CGDirectDisplayID) -> Float? {
        guard let fn = getBrightnessFn else { return nil }
        var value: Float = 0
        guard fn(displayID, &value) == 0 else { return nil }
        return max(0, min(1, value))
    }

    /// Reads the physical linear hardware brightness (`0.0 ... 1.0`, proportional to 0...600 nits).
    func getLinearBrightness(displayID: CGDirectDisplayID) -> Float? {
        if let fn = getLinearBrightnessFn {
            var value: Float = 0
            if fn(displayID, &value) == 0 {
                return max(0, min(1, value))
            }
        }
        if let perceptual = getPerceptualBrightness(displayID: displayID) {
            return powf(perceptual, 2.2)
        }
        return nil
    }

    /// Sets hardware backlight in Apple's native perceptual space (`0.0 ... 1.0`) for butter-smooth
    /// low-luminance dimming without quantization steps or flashes.
    /// - At `0.0`: explicitly zeroes both linear & perceptual registers for true physical backlight off.
    /// - At `1.0`: locks exact native 600-nit SDR 100% ceiling.
    @discardableResult
    func setPerceptualBrightness(_ perceptual: Float, displayID: CGDirectDisplayID) -> Bool {
        let clamped = max(0, min(1, perceptual))
        if clamped <= 0.0005 {
            var ok = false
            if let setLin = setLinearBrightnessFn {
                ok = (setLin(displayID, 0.0) == 0) || ok
            }
            if let setPerc = setBrightnessFn {
                ok = (setPerc(displayID, 0.0) == 0) || ok
            }
            return ok
        }
        if clamped >= 0.9995 {
            var ok = false
            if let setLin = setLinearBrightnessFn {
                ok = (setLin(displayID, 1.0) == 0) || ok
            }
            if let setPerc = setBrightnessFn {
                ok = (setPerc(displayID, 1.0) == 0) || ok
            }
            return ok
        }
        if let setPerc = setBrightnessFn, setPerc(displayID, clamped) == 0 {
            return true
        }
        if let setLin = setLinearBrightnessFn {
            return setLin(displayID, powf(clamped, 2.2)) == 0
        }
        return false
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
