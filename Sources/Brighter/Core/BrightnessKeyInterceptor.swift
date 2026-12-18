import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

enum BrightnessKeyDirection: Sendable {
    case up
    case down
}

/// Intercepts hardware brightness keys (`F1` / `F2`, i.e. `NX_KEYTYPE_BRIGHTNESS_DOWN / UP`)
/// AND `⌘ Command + F1 / F2` (both standard function keycodes `122`/`120` and media brightness events,
/// so mouse buttons/wheels bound to `⌘F1` / `⌘F2` work seamlessly alongside the MacBook keyboard!).
@MainActor
final class BrightnessKeyInterceptor {
    private static let nxSystemDefinedType: UInt32 = 14
    private static let nxSubtypeAuxControlButtons: Int16 = 8
    private static let nxKeyTypeBrightnessUp: Int = 2
    private static let nxKeyTypeBrightnessDown: Int = 3

    // macOS virtual keycodes for standard F1 / F2 keys (used by mouse drivers like Logi Options+, BetterMouse, etc.)
    private static let virtualKeyF1: Int64 = 122
    private static let virtualKeyF2: Int64 = 120

    var onBrightnessKeyDown: ((_ direction: BrightnessKeyDirection, _ isJumpShortcut: Bool, _ isRepeat: Bool) -> Void)?
    var onBrightnessKeyUp: ((_ direction: BrightnessKeyDirection) -> Void)?

    /// Thread-safe snapshots read inside the CGEventTap callback.
    nonisolated(unsafe) var jumpModifier: JumpShortcutModifier = .shift
    nonisolated(unsafe) var enableCommandFunctionKeys: Bool = true

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isRunning = false

    /// True only when the underlying Mach port is still valid and actively enabled by WindowServer.
    var isTapHealthy: Bool {
        guard isRunning, let tap = eventTap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPrompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @discardableResult
    func start() -> Bool {
        if isTapHealthy {
            return true
        }
        if isRunning {
            BrighterLogger.warn("CGEventTap became invalid or disabled; recreating event tap")
        }
        stop()

        let mask = CGEventMask(1 << Self.nxSystemDefinedType)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else {
                return Unmanaged.passUnretained(event)
            }
            let interceptor = Unmanaged<BrightnessKeyInterceptor>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = interceptor.eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            let flags = event.flags
            let hasShift = flags.contains(.maskShift)
            let hasControl = flags.contains(.maskControl)
            let hasOption = flags.contains(.maskAlternate)
            let hasCommand = flags.contains(.maskCommand)

            // Path 1: Standard keyboard/mouse `⌘ + F1` (122) / `⌘ + F2` (120) keyDown / keyUp events
            if type == .keyDown || type == .keyUp {
                guard interceptor.enableCommandFunctionKeys,
                      hasCommand && !hasControl && !hasOption else {
                    return Unmanaged.passUnretained(event)
                }

                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let direction: BrightnessKeyDirection
                if keyCode == BrightnessKeyInterceptor.virtualKeyF1 {
                    direction = .down
                } else if keyCode == BrightnessKeyInterceptor.virtualKeyF2 {
                    direction = .up
                } else {
                    return Unmanaged.passUnretained(event)
                }

                let isJumpCombo = hasShift
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

                if type == .keyDown {
                    DispatchQueue.main.async {
                        interceptor.onBrightnessKeyDown?(direction, isJumpCombo, isRepeat)
                    }
                } else {
                    DispatchQueue.main.async {
                        interceptor.onBrightnessKeyUp?(direction)
                    }
                }
                return nil
            }

            // Path 2: Hardware media brightness keys (`NX_SYSDEFINED`: F1 / F2)
            guard type.rawValue == BrightnessKeyInterceptor.nxSystemDefinedType else {
                return Unmanaged.passUnretained(event)
            }

            let isCommandCombo = interceptor.enableCommandFunctionKeys && hasCommand && !hasControl && !hasOption
            let configuredMod = interceptor.jumpModifier
            let isPlainPress = !hasCommand && !hasShift && !hasControl && !hasOption
            let isJumpCombo: Bool

            if isCommandCombo {
                // `⌘ + F1/F2` acts as normal brightness step; `⌘ + ⇧ + F1/F2` acts as instant jump
                isJumpCombo = hasShift
            } else if hasCommand {
                return Unmanaged.passUnretained(event)
            } else {
                switch configuredMod {
                case .shift:
                    isJumpCombo = hasShift && !hasControl && !hasOption
                case .control:
                    isJumpCombo = hasControl && !hasShift && !hasOption
                case .option:
                    isJumpCombo = hasOption && !hasShift && !hasControl
                }
            }

            guard isPlainPress || isJumpCombo || isCommandCombo else {
                return Unmanaged.passUnretained(event)
            }

            guard let nsEvent = NSEvent(cgEvent: event),
                  nsEvent.type == .systemDefined,
                  nsEvent.subtype.rawValue == BrightnessKeyInterceptor.nxSubtypeAuxControlButtons else {
                return Unmanaged.passUnretained(event)
            }

            let data1 = nsEvent.data1
            let keyCode = (data1 & 0xFFFF0000) >> 16
            let keyFlags = data1 & 0x0000FFFF
            let keyState = (keyFlags & 0xFF00) >> 8
            let isRepeat = (keyFlags & 0x0001) != 0

            let direction: BrightnessKeyDirection
            switch keyCode {
            case BrightnessKeyInterceptor.nxKeyTypeBrightnessUp:
                direction = .up
            case BrightnessKeyInterceptor.nxKeyTypeBrightnessDown:
                direction = .down
            default:
                return Unmanaged.passUnretained(event)
            }

            // keyState == 0x0A is keyDown; 0x0B is keyUp. Consume both to suppress native macOS HUD.
            if keyState == 0x0A {
                DispatchQueue.main.async {
                    interceptor.onBrightnessKeyDown?(direction, isJumpCombo, isRepeat)
                }
            } else if keyState == 0x0B {
                DispatchQueue.main.async {
                    interceptor.onBrightnessKeyUp?(direction)
                }
            }
            return nil
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) else {
            isRunning = false
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isRunning = true
        return true
    }

    /// Re-enables or recreates the CGEventTap after sleep/wake or screen unlock.
    @discardableResult
    func ensureAlive() -> Bool {
        if let tap = eventTap, CFMachPortIsValid(tap) {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
                BrighterLogger.info("Re-enabled CGEventTap after wake/timeout")
            }
            if CGEvent.tapIsEnabled(tap: tap) {
                isRunning = true
                return true
            }
        }
        return start()
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isRunning = false
    }

    deinit {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }
}
