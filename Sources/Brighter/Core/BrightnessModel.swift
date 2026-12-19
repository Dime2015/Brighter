import AppKit
import CoreGraphics
import Foundation

/// Operational brightness zone for UI badges, HUD styling, and EDR gating.
enum BrightnessZone: String, Codable, Equatable {
    case off = "OFF"
    case sdr = "SDR"
    case sdrMax = "SDR MAX"
    case xdr = "XDR"
    case xdrMax = "XDR MAX"

    var displayBadge: String { rawValue }

    var isXDR: Bool {
        self == .xdr || self == .xdrMax
    }
}

/// Modifier key combined with F1 / F2 for instant brightness jumps (zero false triggers on rapid tapping).
enum JumpShortcutModifier: String, Codable, CaseIterable, Identifiable {
    case shift
    case control
    case option

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .shift: return "⇧"
        case .control: return "⌃"
        case .option: return "⌥"
        }
    }

    var displayName: String {
        switch self {
        case .shift: return "⇧ Shift"
        case .control: return "⌃ Control"
        case .option: return "⌥ Option"
        }
    }
}

/// Screen placement for the floating brightness HUD.
enum HUDPosition: String, Codable, CaseIterable, Identifiable {
    case top
    case bottom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .top: return "屏幕上方"
        case .bottom: return "屏幕下方"
        }
    }
}

/// Multi-display control routing policy for brightness keys & shortcuts.
enum DisplayRoutingMode: String, Codable, CaseIterable, Identifiable {
    case followCursor = "cursor"
    case syncAll = "sync"
    case locked = "lock"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .followCursor: return "跟随鼠标"
        case .syncAll: return "多屏联动"
        case .locked: return "锁定单屏"
        }
    }

    var description: String {
        switch self {
        case .followCursor: return "鼠标停在哪个屏幕，亮度键就只调那个屏幕"
        case .syncAll: return "所有屏幕按相同感知百分比同步升降"
        case .locked: return "无论鼠标在哪，始终只调节指定的某一台屏幕"
        }
    }
}

/// 3-state cycle for the Vibe Coding Keep-Awake / Blackout shortcut.
enum StayAwakeState: String, Codable, Equatable {
    case off
    case dimKeepAwake       // Press 1: keep Mac & screen awake for 1h + dim to ultra-low (~4 nits / 2%)
    case blackoutKeepAwake  // Press 2: keep Mac awake for 1h + blackout all displays completely (0 nits)

    var isActive: Bool { self != .off }

    var badgeTitle: String {
        switch self {
        case .off: return "正常"
        case .dimKeepAwake: return "微光防休眠"
        case .blackoutKeepAwake: return "息屏防休眠"
        }
    }
}

/// User-customizable global hotkey binding (supports both standard keys and media F1/F2 keys).
struct CustomHotkeyBinding: Codable, Equatable, Sendable {
    var keyCode: Int        // macOS virtual keyCode (e.g. 122 = F1, 120 = F2, 11 = B)
    var useShift: Bool
    var useControl: Bool
    var useOption: Bool
    var useCommand: Bool

    /// Default Vibe Coding 3-state cycle shortcut: `⌥⇧ F1`
    static let defaultStayAwake = CustomHotkeyBinding(
        keyCode: 122,
        useShift: true,
        useControl: false,
        useOption: true,
        useCommand: false
    )

    var hasAnyModifier: Bool {
        useShift || useControl || useOption || useCommand
    }

    func matches(flags: CGEventFlags) -> Bool {
        flags.contains(.maskShift) == useShift
            && flags.contains(.maskControl) == useControl
            && flags.contains(.maskAlternate) == useOption
            && flags.contains(.maskCommand) == useCommand
    }

    var displayString: String {
        var s = ""
        if useControl { s += "⌃" }
        if useOption { s += "⌥" }
        if useShift { s += "⇧" }
        if useCommand { s += "⌘" }
        s += Self.keyName(for: keyCode)
        return s
    }

    static func keyName(for keyCode: Int) -> String {
        switch keyCode {
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 49: return "Space"
        case 36: return "Return"
        case 53: return "Esc"
        case 0: return "A"
        case 11: return "B"
        case 8: return "C"
        case 2: return "D"
        case 14: return "E"
        case 3: return "F"
        case 5: return "G"
        case 4: return "H"
        case 34: return "I"
        case 38: return "J"
        case 40: return "K"
        case 37: return "L"
        case 46: return "M"
        case 45: return "N"
        case 31: return "O"
        case 35: return "P"
        case 12: return "Q"
        case 15: return "R"
        case 1: return "S"
        case 17: return "T"
        case 32: return "U"
        case 9: return "V"
        case 13: return "W"
        case 7: return "X"
        case 16: return "Y"
        case 6: return "Z"
        case 29: return "0"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 27: return "-"
        case 24: return "="
        case 50: return "`"
        case 33: return "["
        case 30: return "]"
        case 42: return "\\"
        case 41: return ";"
        case 39: return "'"
        case 43: return ","
        case 47: return "."
        case 44: return "/"
        case 48: return "Tab"
        case 51: return "⌫"
        default: return "Key(\(keyCode))"
        }
    }
}

/// Curated step density presets with segmented perceptual pacing (all strictly anchored at 0, 600 SDR, and MAX XDR).
enum CurvePreset: String, Codable, CaseIterable, Identifiable {
    case compact   // 10 steps (7 SDR + 3 XDR)
    case balanced  // 14 steps (10 SDR + 4 XDR) — ~0.7x finer step size (Recommended)
    case fine      // 18 steps (13 SDR + 5 XDR) — ultra-fine granularity

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .compact: return "精简 10 步"
        case .balanced: return "均衡 14 步"
        case .fine: return "细腻 18 步"
        }
    }

    var subtitle: String {
        switch self {
        case .compact: return "7 SDR + 3 XDR"
        case .balanced: return "10 SDR + 4 XDR"
        case .fine: return "13 SDR + 5 XDR"
        }
    }

    func makeCurve() -> BrightnessCurve {
        switch self {
        case .compact:
            return BrightnessCurve(
                sdrMaxIndex: 7,
                stops: [
                    BrightnessStop(index: 0, nits: 0, label: "全黑灭屏"),
                    BrightnessStop(index: 1, nits: 10, label: "深夜关灯"),
                    BrightnessStop(index: 2, nits: 35, label: "暗室护眼"),
                    BrightnessStop(index: 3, nits: 85, label: "偏暗室内"),
                    BrightnessStop(index: 4, nits: 165, label: "柔和室内"),
                    BrightnessStop(index: 5, nits: 280, label: "常规室内"),
                    BrightnessStop(index: 6, nits: 430, label: "明亮室内"),
                    BrightnessStop(index: 7, nits: 600, label: "SDR 满亮"),
                    BrightnessStop(index: 8, nits: 850, label: "XDR 轻度"),
                    BrightnessStop(index: 9, nits: 1200, label: "XDR 舒适"),
                    BrightnessStop(index: 10, nits: 1600, label: "满血 XDR")
                ]
            )

        case .balanced:
            return BrightnessCurve(
                sdrMaxIndex: 10,
                stops: [
                    BrightnessStop(index: 0, nits: 0, label: "全黑灭屏"),
                    BrightnessStop(index: 1, nits: 4, label: "极暗深夜"),
                    BrightnessStop(index: 2, nits: 12, label: "深夜关灯"),
                    BrightnessStop(index: 3, nits: 28, label: "暗室护眼"),
                    BrightnessStop(index: 4, nits: 55, label: "偏暗室内"),
                    BrightnessStop(index: 5, nits: 95, label: "低光室内"),
                    BrightnessStop(index: 6, nits: 150, label: "柔和室内"),
                    BrightnessStop(index: 7, nits: 225, label: "常规室内"),
                    BrightnessStop(index: 8, nits: 325, label: "较亮室内"),
                    BrightnessStop(index: 9, nits: 450, label: "明亮窗边"),
                    BrightnessStop(index: 10, nits: 600, label: "SDR 满亮"),
                    BrightnessStop(index: 11, nits: 780, label: "XDR 轻度"),
                    BrightnessStop(index: 12, nits: 1000, label: "XDR 持续"),
                    BrightnessStop(index: 13, nits: 1280, label: "XDR 高亮"),
                    BrightnessStop(index: 14, nits: 1600, label: "满血 XDR")
                ]
            )

        case .fine:
            return BrightnessCurve(
                sdrMaxIndex: 13,
                stops: [
                    BrightnessStop(index: 0, nits: 0, label: "全黑灭屏"),
                    BrightnessStop(index: 1, nits: 3, label: "极暗微光"),
                    BrightnessStop(index: 2, nits: 8, label: "深夜关灯"),
                    BrightnessStop(index: 3, nits: 17, label: "暗室护眼"),
                    BrightnessStop(index: 4, nits: 32, label: "暗室阅读"),
                    BrightnessStop(index: 5, nits: 54, label: "偏暗室内"),
                    BrightnessStop(index: 6, nits: 84, label: "低光室内"),
                    BrightnessStop(index: 7, nits: 124, label: "柔和室内"),
                    BrightnessStop(index: 8, nits: 175, label: "日常室内"),
                    BrightnessStop(index: 9, nits: 240, label: "常规办公"),
                    BrightnessStop(index: 10, nits: 320, label: "明亮办公"),
                    BrightnessStop(index: 11, nits: 405, label: "窗边自然"),
                    BrightnessStop(index: 12, nits: 500, label: "高光室内"),
                    BrightnessStop(index: 13, nits: 600, label: "SDR 满亮"),
                    BrightnessStop(index: 14, nits: 740, label: "XDR 微亮"),
                    BrightnessStop(index: 15, nits: 910, label: "XDR 轻度"),
                    BrightnessStop(index: 16, nits: 1110, label: "XDR 舒适"),
                    BrightnessStop(index: 17, nits: 1340, label: "XDR 强光"),
                    BrightnessStop(index: 18, nits: 1600, label: "满血 XDR")
                ]
            )
        }
    }
}

/// One discrete brightness anchor in Brighter's nonlinear scale.
struct BrightnessStop: Identifiable, Codable, Equatable {
    let index: Int
    var nits: Double
    var label: String

    var id: Int { index }
}

/// Dynamic nonlinear brightness curve strictly anchored at 0 (OFF), `sdrMaxIndex` (600 nits native SDR 100%),
/// and `maxIndex` (1600 peak / 1000 sustained XDR ceiling).
struct BrightnessCurve: Codable, Equatable {
    static let sdrMaxNits: Double = 600.0
    static let xdrPeakNits: Double = 1600.0
    static let xdrSustainedNits: Double = 1000.0
    static let perceptualGamma: Double = 2.2

    var sdrMaxIndex: Int
    var stops: [BrightnessStop]

    var maxIndex: Int { max(1, stops.count - 1) }

    static let `default`: BrightnessCurve = CurvePreset.balanced.makeCurve()

    func isLockedAnchor(_ index: Int) -> Bool {
        index == 0 || index == sdrMaxIndex || index == maxIndex
    }

    func isXDRStop(_ index: Int) -> Bool {
        index > sdrMaxIndex
    }

    func nits(forLevel level: Int, allowXDR: Bool = true) -> Double {
        let cap = allowXDR ? maxIndex : sdrMaxIndex
        let idx = max(0, min(cap, level))
        return stops[idx].nits
    }

    /// Maps an arbitrary equivalent nits value to a continuous visual level `0.0 ... maxIndex` (or `0...sdrMaxIndex` for SDR-only).
    func continuousLevel(forNits nits: Double, allowXDR: Bool = true) -> Double {
        let capIdx = allowXDR ? maxIndex : sdrMaxIndex
        let capNits = allowXDR ? Self.xdrPeakNits : Self.sdrMaxNits
        if nits <= 0.1 { return 0.0 }
        if nits >= capNits - 0.5 { return Double(capIdx) }
        for i in 0..<capIdx {
            let low = stops[i].nits
            let high = stops[i + 1].nits
            if nits >= low && nits <= high {
                let span = max(0.5, high - low)
                return Double(i) + (nits - low) / span
            }
        }
        return Double(capIdx)
    }

    /// Returns the nearest discrete level index for an equivalent nits value (in perceptual space!).
    func nearestLevel(forNits nits: Double, allowXDR: Bool = true) -> Int {
        let capIdx = allowXDR ? maxIndex : sdrMaxIndex
        if nits <= 0.5 { return 0 }
        if abs(nits - Self.sdrMaxNits) <= 6.0 { return sdrMaxIndex }
        let targetP = Self.perceptualCoordinate(forNits: min(allowXDR ? Self.xdrPeakNits : Self.sdrMaxNits, nits))
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude
        for stop in stops where stop.index <= capIdx {
            let d = abs(Self.perceptualCoordinate(forNits: stop.nits) - targetP)
            if d < bestDist {
                bestDist = d
                bestIdx = stop.index
            }
        }
        return bestIdx
    }

    func nextHigherNits(from currentNits: Double, allowXDR: Bool = true) -> Double {
        let capIdx = allowXDR ? maxIndex : sdrMaxIndex
        for stop in stops where stop.index <= capIdx && stop.nits > currentNits + 1.5 {
            return stop.nits
        }
        return allowXDR ? Self.xdrPeakNits : Self.sdrMaxNits
    }

    func nextLowerNits(from currentNits: Double, allowXDR: Bool = true) -> Double {
        let capIdx = allowXDR ? maxIndex : sdrMaxIndex
        for stop in stops.reversed() where stop.index <= capIdx && stop.nits < currentNits - 1.5 {
            return stop.nits
        }
        return 0.0
    }

    static func perceptualCoordinate(forNits nits: Double) -> Double {
        let clamped = max(0.0, min(xdrPeakNits, nits))
        if clamped <= 0.01 { return 0.0 }
        return pow(clamped / sdrMaxNits, 1.0 / perceptualGamma)
    }

    static func nits(forPerceptualCoordinate p: Double) -> Double {
        let maxP = perceptualCoordinate(forNits: xdrPeakNits)
        let clamped = max(0.0, min(maxP, p))
        if clamped <= 0.0001 { return 0.0 }
        return sdrMaxNits * pow(clamped, perceptualGamma)
    }

    static func hardwareComponents(forNits nits: Double) -> (perceptualSDR: Float, xdrAmount: Float) {
        if nits <= 0.1 {
            return (0.0, 0.0)
        }
        if nits <= sdrMaxNits + 0.1 {
            let p = perceptualCoordinate(forNits: nits)
            return (Float(max(0.0, min(1.0, p))), 0.0)
        }
        let maxP = perceptualCoordinate(forNits: xdrPeakNits)
        let currentP = perceptualCoordinate(forNits: nits)
        let normalized = (currentP - 1.0) / (maxP - 1.0)
        return (1.0, Float(max(0.0, min(1.0, normalized))))
    }

    static func zone(forNits nits: Double) -> BrightnessZone {
        if nits <= 0.5 { return .off }
        if abs(nits - sdrMaxNits) <= 4.0 { return .sdrMax }
        if nits < sdrMaxNits { return .sdr }
        if nits >= xdrPeakNits - 15.0 { return .xdrMax }
        return .xdr
    }

    mutating func updateNits(at index: Int, to rawValue: Double) {
        guard index > 0 && index < maxIndex && index != sdrMaxIndex else { return }
        let margin: Double = index < sdrMaxIndex ? 2 : 30
        let minAllowed = stops[index - 1].nits + margin
        let maxAllowed = stops[index + 1].nits - margin
        stops[index].nits = round(max(minAllowed, min(maxAllowed, rawValue)))
    }

    static func custom(nitsValues: [Double]) -> BrightnessCurve? {
        guard nitsValues.count >= 4 else { return nil }
        let sorted = nitsValues.sorted()
        guard sorted.first == 0,
              let sdrIdx = sorted.firstIndex(where: { abs($0 - sdrMaxNits) <= 1.0 }),
              sdrIdx > 0,
              sdrIdx < sorted.count - 1,
              abs((sorted.last ?? 0) - xdrPeakNits) <= 10.0 else {
            return nil
        }
        let stops = sorted.enumerated().map { idx, val -> BrightnessStop in
            let label: String
            if idx == 0 { label = "全黑灭屏" }
            else if idx == sdrIdx { label = "SDR 满亮" }
            else if idx == sorted.count - 1 { label = "满血 XDR" }
            else if idx < sdrIdx { label = "SDR \(idx)" }
            else { label = "XDR \(idx - sdrIdx)" }
            return BrightnessStop(index: idx, nits: round(val), label: label)
        }
        return BrightnessCurve(sdrMaxIndex: sdrIdx, stops: stops)
    }
}

/// Persistent user preferences for Brighter.
struct BrighterPreferences: Codable, Equatable {
    var preset: CurvePreset = .balanced
    var curve: BrightnessCurve = .default
    /// Modifier key combined with F1 / F2 for instant jumps (default: Shift).
    var jumpModifier: JumpShortcutModifier = .shift
    /// Customizable target nits when triggering XDR jump at/above 600 nits (default: 1200 nits).
    var jumpXDRNits: Double = 1200.0
    /// Smooth progressive fade duration in milliseconds (default: 240ms).
    var transitionDurationMs: Double = 240.0
    /// Floating HUD screen position (default: top).
    var hudPosition: HUDPosition = .top
    /// Whether to display the floating HUD on F1 / F2 keypresses.
    var hudEnabled: Bool = true
    /// Progressive smooth velocity acceleration when holding down F1 / F2.
    var holdAcceleration: Bool = true
    /// Also intercept Command+F1 / Command+F2 for mouse button bindings.
    var enableCommandFunctionKeys: Bool = true
    /// Multi-display routing mode (cursor / sync / lock).
    var routingMode: DisplayRoutingMode = .followCursor
    /// Persistent key of the locked display when `routingMode == .locked`.
    var lockedDisplayKey: String? = nil
    /// Customizable 3-state Stay-Awake & Blackout shortcut (default: `⌥⇧ F1`).
    var stayAwakeHotkey: CustomHotkeyBinding = .defaultStayAwake
    /// Keep-awake countdown duration in minutes (default: 60; 0 = unlimited).
    var stayAwakeDurationMinutes: Int = 60

    private static let defaultsKey = "Brighter.Preferences.v3"

    enum CodingKeys: String, CodingKey {
        case preset, curve, jumpModifier, jumpXDRNits, transitionDurationMs, hudPosition, hudEnabled,
             holdAcceleration, enableCommandFunctionKeys, routingMode, lockedDisplayKey,
             stayAwakeHotkey, stayAwakeDurationMinutes
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.preset = try c.decodeIfPresent(CurvePreset.self, forKey: .preset) ?? .balanced
        self.curve = try c.decodeIfPresent(BrightnessCurve.self, forKey: .curve) ?? .default
        self.jumpModifier = try c.decodeIfPresent(JumpShortcutModifier.self, forKey: .jumpModifier) ?? .shift
        self.jumpXDRNits = try c.decodeIfPresent(Double.self, forKey: .jumpXDRNits) ?? 1200.0
        self.transitionDurationMs = try c.decodeIfPresent(Double.self, forKey: .transitionDurationMs) ?? 240.0
        self.hudPosition = try c.decodeIfPresent(HUDPosition.self, forKey: .hudPosition) ?? .top
        self.hudEnabled = try c.decodeIfPresent(Bool.self, forKey: .hudEnabled) ?? true
        self.holdAcceleration = try c.decodeIfPresent(Bool.self, forKey: .holdAcceleration) ?? true
        self.enableCommandFunctionKeys = try c.decodeIfPresent(Bool.self, forKey: .enableCommandFunctionKeys) ?? true
        self.routingMode = try c.decodeIfPresent(DisplayRoutingMode.self, forKey: .routingMode) ?? .followCursor
        self.lockedDisplayKey = try c.decodeIfPresent(String.self, forKey: .lockedDisplayKey)
        self.stayAwakeHotkey = try c.decodeIfPresent(CustomHotkeyBinding.self, forKey: .stayAwakeHotkey) ?? .defaultStayAwake
        self.stayAwakeDurationMinutes = try c.decodeIfPresent(Int.self, forKey: .stayAwakeDurationMinutes) ?? 60
    }

    static func load() -> BrighterPreferences {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(BrighterPreferences.self, from: data),
              decoded.curve.stops.count >= 4 else {
            return BrighterPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
