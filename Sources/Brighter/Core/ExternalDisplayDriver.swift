import AppKit
import CoreGraphics
import Foundation
import IOKit

/// How a display's brightness is physically driven.
enum DisplayBackendKind: String, Codable, Equatable {
    case builtInXDR     // Built-in Apple Silicon Liquid Retina XDR (DisplayServices + 1x1 Metal EDR)
    case appleNative    // External Apple display (Studio Display / Pro Display XDR via DisplayServices)
    case ddcCI          // Third-party external monitor (Dell, LG, BenQ, etc. via Apple Silicon IOAVService I2C)
    case softwareGamma  // Graceful fallback when DDC/CI is disabled or blocked by dock/adapter

    var badgeText: String {
        switch self {
        case .builtInXDR: return "XDR"
        case .appleNative: return "Native"
        case .ddcCI: return "DDC"
        case .softwareGamma: return "Gamma"
        }
    }
}

/// Apple Silicon DDC/CI driver using `IOAVService` (VCP 0x10 Luminance over I2C).
/// Runs all I2C transactions on a dedicated serial background queue with coalescing so third-party
/// monitors (e.g. Dell) never experience I2C flooding or stutter.
final class AppleSiliconDDCBridge: @unchecked Sendable {
    static let shared = AppleSiliconDDCBridge()

    private typealias IOAVServiceCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias IOAVServiceWriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias IOAVServiceReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private let createWithServiceFn: IOAVServiceCreateWithServiceFn?
    private let writeI2CFn: IOAVServiceWriteI2CFn?
    private let readI2CFn: IOAVServiceReadI2CFn?

    private let ioQueue = DispatchQueue(label: "app.brighter.ddc", qos: .userInitiated)
    private let lock = NSLock()

    // Cached IOAVService per displayID + coalesced pending writes
    private var services: [CGDirectDisplayID: CFTypeRef] = [:]
    private var maxLuminanceCache: [CGDirectDisplayID: UInt16] = [:]
    private var pendingPercent: [CGDirectDisplayID: Float] = [:]
    private var writeScheduled: Set<CGDirectDisplayID> = []
    private var lastWriteTime: [CGDirectDisplayID: CFAbsoluteTime] = [:]

    private init() {
        let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
        func load<T>(_ sym: String, as type: T.Type) -> T? {
            guard let handle, let ptr = dlsym(handle, sym) else { return nil }
            return unsafeBitCast(ptr, to: type)
        }
        self.createWithServiceFn = load("IOAVServiceCreateWithService", as: IOAVServiceCreateWithServiceFn.self)
        self.writeI2CFn = load("IOAVServiceWriteI2C", as: IOAVServiceWriteI2CFn.self)
        self.readI2CFn = load("IOAVServiceReadI2C", as: IOAVServiceReadI2CFn.self)
    }

    var isAvailable: Bool {
        createWithServiceFn != nil && writeI2CFn != nil
    }

    /// Re-scans Apple Silicon `DCPAVServiceProxy` nodes in IORegistry and maps them to external displays.
    func refreshServices(for externalDisplayIDs: [CGDirectDisplayID]) {
        guard isAvailable else { return }

        var foundServices: [(service: CFTypeRef, location: String, productName: String)] = []
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }

        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }

            let location = (IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? ""
            // Skip built-in panel ("Embedded")
            if location.caseInsensitiveCompare("Embedded") == .orderedSame {
                continue
            }

            if let unmanaged = createWithServiceFn?(kCFAllocatorDefault, entry) {
                let avService = unmanaged.takeRetainedValue()
                let prod = (IORegistryEntryCreateCFProperty(entry, "ProductName" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? ""
                foundServices.append((avService, location, prod))
            }
        }

        // Map discovered external AVServices to non-built-in, non-Apple-native displays in deterministic order.
        lock.lock()
        defer { lock.unlock() }
        services.removeAll()
        for (idx, displayID) in externalDisplayIDs.enumerated() where idx < foundServices.count {
            services[displayID] = foundServices[idx].service
        }
    }

    func hasService(for displayID: CGDirectDisplayID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return services[displayID] != nil
    }

    /// Probes VCP 0x10 (Luminance) synchronously on the I2C bus to verify DDC/CI works and fetch current/max brightness.
    func probeLuminance(displayID: CGDirectDisplayID) -> (current: Float, max: UInt16)? {
        guard let writeI2C = writeI2CFn, let readI2C = readI2CFn else { return nil }
        lock.lock()
        let service = services[displayID]
        lock.unlock()
        guard let service else { return nil }

        // DDC/CI Get VCP Feature 0x10 (Luminance): [0x82, 0x01, 0x10, checksum]
        var req: [UInt8] = [0x82, 0x01, 0x10, 0x00]
        req[3] = 0x6E ^ 0x51 ^ req[0] ^ req[1] ^ req[2]

        for _ in 0..<2 {
            let wr = req.withUnsafeMutableBytes { raw in
                writeI2C(service, 0x37, 0x51, raw.baseAddress!, UInt32(raw.count))
            }
            guard wr == KERN_SUCCESS else {
                usleep(20_000)
                continue
            }
            usleep(45_000)
            var resp = [UInt8](repeating: 0, count: 12)
            let rd = resp.withUnsafeMutableBytes { raw in
                readI2C(service, 0x37, 0x51, raw.baseAddress!, UInt32(raw.count))
            }
            if rd == KERN_SUCCESS && resp[2] == 0x02 && resp[3] == 0x00 && resp[4] == 0x10 {
                let maxVal = max(1, (UInt16(resp[6]) << 8) | UInt16(resp[7]))
                let curVal = (UInt16(resp[8]) << 8) | UInt16(resp[9])
                lock.lock()
                maxLuminanceCache[displayID] = maxVal
                lock.unlock()
                return (Float(min(curVal, maxVal)) / Float(maxVal), maxVal)
            }
            usleep(25_000)
        }
        return nil
    }

    /// Schedules a coalesced, throttled DDC/CI VCP 0x10 brightness write (`0.0 ... 1.0`).
    func setBrightness(_ normalized: Float, displayID: CGDirectDisplayID) {
        let clamped = max(0, min(1, normalized))
        lock.lock()
        guard services[displayID] != nil else {
            lock.unlock()
            return
        }
        pendingPercent[displayID] = clamped
        if writeScheduled.contains(displayID) {
            lock.unlock()
            return
        }
        writeScheduled.insert(displayID)
        let last = lastWriteTime[displayID] ?? 0
        lock.unlock()

        let elapsed = CFAbsoluteTimeGetCurrent() - last
        let delay = max(0.0, 0.045 - elapsed)

        ioQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.flushPendingWrite(displayID: displayID)
        }
    }

    private func flushPendingWrite(displayID: CGDirectDisplayID) {
        guard let writeI2C = writeI2CFn else { return }

        lock.lock()
        writeScheduled.remove(displayID)
        guard let service = services[displayID],
              let normalized = pendingPercent.removeValue(forKey: displayID) else {
            lock.unlock()
            return
        }
        let maxVal = maxLuminanceCache[displayID] ?? 100
        lastWriteTime[displayID] = CFAbsoluteTimeGetCurrent()
        lock.unlock()

        let target = UInt16(round(Double(normalized) * Double(maxVal)))
        let hi = UInt8((target >> 8) & 0xFF)
        let lo = UInt8(target & 0xFF)

        // DDC/CI Set VCP Feature 0x10: [0x84, 0x03, 0x10, hi, lo, checksum]
        var packet: [UInt8] = [0x84, 0x03, 0x10, hi, lo, 0x00]
        var chk: UInt8 = 0x6E ^ 0x51
        for i in 0..<5 { chk ^= packet[i] }
        packet[5] = chk

        // Send twice with brief spacing for high reliability across Dell/LG/BenQ monitors
        for attempt in 0..<2 {
            let res = packet.withUnsafeMutableBytes { raw in
                writeI2C(service, 0x37, 0x51, raw.baseAddress!, UInt32(raw.count))
            }
            if res == KERN_SUCCESS && attempt == 0 {
                usleep(12_000)
            } else if res != KERN_SUCCESS {
                usleep(20_000)
            }
        }
    }
}

/// Click-through pure-black hardware blackout overlay for external monitors (e.g. Studio Display / Dell)
/// whose hardware minimum brightness still emits visible backlight at 0%.
/// Sits cleanly BELOW the floating Brighter HUD (`CGShieldingWindowLevel() - 2`).
@MainActor
final class ExternalBlackoutShieldManager {
    private var shields: [CGDirectDisplayID: NSWindow] = [:]

    func setBlackout(_ enabled: Bool, for displayID: CGDirectDisplayID, screen: NSScreen) {
        if !enabled {
            remove(displayID: displayID)
            return
        }

        if let existing = shields[displayID] {
            if existing.frame != screen.frame {
                existing.setFrame(screen.frame, display: true)
            }
            existing.orderFrontRegardless()
            return
        }

        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) - 2)
        win.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary
        ]
        win.isOpaque = true
        win.backgroundColor = .black
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        win.alphaValue = 0.0
        win.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            win.animator().alphaValue = 1.0
        }
        shields[displayID] = win
    }

    func remove(displayID: CGDirectDisplayID) {
        guard let win = shields.removeValue(forKey: displayID) else { return }
        win.orderOut(nil)
        win.close()
    }

    func removeAll() {
        for win in shields.values {
            win.orderOut(nil)
            win.close()
        }
        shields.removeAll()
    }
}

/// Software Gamma dimming fallback for external displays that cannot accept DisplayServices or DDC/CI.
@MainActor
final class SoftwareGammaDimmer {
    private var baselineTables: [CGDirectDisplayID: ([CGGammaValue], [CGGammaValue], [CGGammaValue])] = [:]
    private let tableSize: UInt32 = 256

    func setBrightness(_ normalized: Float, displayID: CGDirectDisplayID) {
        let clamped = max(0.0, min(1.0, normalized))
        if clamped >= 0.999 {
            restore(displayID: displayID)
            return
        }

        if baselineTables[displayID] == nil {
            var r = [CGGammaValue](repeating: 0, count: Int(tableSize))
            var g = [CGGammaValue](repeating: 0, count: Int(tableSize))
            var b = [CGGammaValue](repeating: 0, count: Int(tableSize))
            var count: UInt32 = 0
            if CGGetDisplayTransferByTable(displayID, tableSize, &r, &g, &b, &count) == .success {
                baselineTables[displayID] = (r, g, b)
            } else {
                let ramp = (0..<Int(tableSize)).map { CGGammaValue($0) / CGGammaValue(tableSize - 1) }
                baselineTables[displayID] = (ramp, ramp, ramp)
            }
        }

        guard let (baseR, baseG, baseB) = baselineTables[displayID] else { return }
        // Perceptual scale so 0.5 feels half-bright
        let scale = powf(clamped, 1.8)
        var r = baseR.map { $0 * scale }
        var g = baseG.map { $0 * scale }
        var b = baseB.map { $0 * scale }
        CGSetDisplayTransferByTable(displayID, tableSize, &r, &g, &b)
    }

    func restore(displayID: CGDirectDisplayID) {
        guard let (baseR, baseG, baseB) = baselineTables.removeValue(forKey: displayID) else { return }
        var r = baseR, g = baseG, b = baseB
        CGSetDisplayTransferByTable(displayID, tableSize, &r, &g, &b)
    }

    func restoreAll() {
        for id in Array(baselineTables.keys) {
            restore(displayID: id)
        }
    }
}
