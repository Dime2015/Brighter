import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

enum BrightnessKeyDirection: Sendable {
    case up
    case down
}

/// Intercepts:
/// 1. Hardware media brightness keys (`F1` / `F2`, `NX_KEYTYPE_BRIGHTNESS_DOWN / UP`)
/// 2. `⌘ Command + F1 / F2` (both standard F-keys & media keys, for mouse bindings)
/// 3. Customizable 3-state Stay-Awake & Blackout shortcut (default `⌥⇧ F1`, works in BOTH media-key and F-key modes)
@MainActor
final class BrightnessKeyInterceptor {
    private static let nxSystemDefinedType: UInt32 = 14
    private static let nxSubtypeAuxControlButtons: Int16 = 8
    private static let nxKeyTypeBrightnessUp: Int = 2
    private static let nxKeyTypeBrightnessDown: Int = 3

    private static let virtualKeyF1: Int64 = 122
    private static let virtualKeyF2: Int64 = 120

    var onBrightnessKeyDown: ((_ direction: BrightnessKeyDirection, _ isJumpShortcut: Bool, _ isRepeat: Bool) -> Void)?
    var onBrightnessKeyUp: ((_ direction: BrightnessKeyDirection) -> Void)?
    var onStayAwakeHotkey: (() -> Void)?

    /// Thread-safe snapshots read inside the CGEventTap callback.
    nonisolated(unsafe) var jumpModifier: JumpShortcutModifier = .shift
    nonisolated(unsafe) var enableCommandFunctionKeys: Bool = true
    nonisolated(unsafe) var stayAwakeHotkey: CustomHotkeyBinding = .defaultStayAwake
    /// Set true while the user is recording a new shortcut in Settings so keys aren't swallowed.
    nonisolated(unsafe) var isRecordingShortcut: Bool = false

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isRunning = false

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

            // While recording a custom shortcut in Settings, let events pass straight to the recorder.
            if interceptor.isRecordingShortcut {
                return Unmanaged.passUnretained(event)
            }

            let flags = event.flags
            let hasShift = flags.contains(.maskShift)
            let hasControl = flags.contains(.maskControl)
            let hasOption = flags.contains(.maskAlternate)
            let hasCommand = flags.contains(.maskCommand)
            let awakeHotkey = interceptor.stayAwakeHotkey

            // Path 1: Standard keyboard keyDown / keyUp events
            if type == .keyDown || type == .keyUp {
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

                // 1a. Customizable Stay-Awake 3-state shortcut (standard keys, including F1=122 / F2=120 / B=11 / etc.)
                if awakeHotkey.hasAnyModifier && Int(keyCode) == awakeHotkey.keyCode && awakeHotkey.matches(flags: flags) {
                    if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                        DispatchQueue.main.async {
                            interceptor.onStayAwakeHotkey?()
                        }
                    }
                    return nil
                }

                // 1b. Mouse/keyboard `⌘ + F1` (122) / `⌘ + F2` (120)
                guard interceptor.enableCommandFunctionKeys,
                      hasCommand && !hasControl && !hasOption else {
                    return Unmanaged.passUnretained(event)
                }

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

            guard let nsEvent = NSEvent(cgEvent: event),
                  nsEvent.type == .systemDefined,
                  nsEvent.subtype.rawValue == BrightnessKeyInterceptor.nxSubtypeAuxControlButtons else {
                return Unmanaged.passUnretained(event)
            }

            let data1 = nsEvent.data1
            let nxCode = (data1 & 0xFFFF0000) >> 16
            let keyFlags = data1 & 0x0000FFFF
            let keyState = (keyFlags & 0xFF00) >> 8
            let isRepeat = (keyFlags & 0x0001) != 0

            let direction: BrightnessKeyDirection
            let mappedVirtualKey: Int
            switch nxCode {
            case BrightnessKeyInterceptor.nxKeyTypeBrightnessUp:
                direction = .up
                mappedVirtualKey = Int(BrightnessKeyInterceptor.virtualKeyF2)
            case BrightnessKeyInterceptor.nxKeyTypeBrightnessDown:
                direction = .down
                mappedVirtualKey = Int(BrightnessKeyInterceptor.virtualKeyF1)
            default:
                return Unmanaged.passUnretained(event)
            }

            // 2a. Check if the user bound Stay-Awake to F1 or F2 (e.g. default `⌥⇧ F1`) in media-key mode!
            if awakeHotkey.hasAnyModifier && mappedVirtualKey == awakeHotkey.keyCode && awakeHotkey.matches(flags: flags) {
                if keyState == 0x0A && !isRepeat {
                    DispatchQueue.main.async {
                        interceptor.onStayAwakeHotkey?()
                    }
                }
                return nil
            }

            // 2b. Normal / Jump / Command+F1/F2 brightness control
            let isCommandCombo = interceptor.enableCommandFunctionKeys && hasCommand && !hasControl && !hasOption
            let configuredMod = interceptor.jumpModifier
            let isPlainPress = !hasCommand && !hasShift && !hasControl && !hasOption
            let isJumpCombo: Bool

            if isCommandCombo {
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
