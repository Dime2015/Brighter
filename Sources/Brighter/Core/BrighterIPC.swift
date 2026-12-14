import Darwin
import Foundation

/// Wire request/response payloads for local Unix Domain Socket IPC between `brighter` CLI and the running GUI app.
struct BrighterIPCRequest: Codable {
    let command: String
    let nits: Double?
    let level: Int?
    let direction: String?
    let animated: Bool?
    let showHUD: Bool?

    // Config updates
    let preset: String?
    let transitionDurationMs: Double?
    let jumpModifier: String?
    let jumpXDRNits: Double?
    let hudPosition: String?
    let hudEnabled: Bool?
    let holdAcceleration: Bool?
    let enableCommandFunctionKeys: Bool?
    let launchAtLogin: Bool?

    // Curve edits
    let stopIndex: Int?
    let stopNits: Double?
    let customNitsValues: [Double]?

    init(
        command: String,
        nits: Double? = nil,
        level: Int? = nil,
        direction: String? = nil,
        animated: Bool? = nil,
        showHUD: Bool? = nil,
        preset: String? = nil,
        transitionDurationMs: Double? = nil,
        jumpModifier: String? = nil,
        jumpXDRNits: Double? = nil,
        hudPosition: String? = nil,
        hudEnabled: Bool? = nil,
        holdAcceleration: Bool? = nil,
        enableCommandFunctionKeys: Bool? = nil,
        launchAtLogin: Bool? = nil,
        stopIndex: Int? = nil,
        stopNits: Double? = nil,
        customNitsValues: [Double]? = nil
    ) {
        self.command = command
        self.nits = nits
        self.level = level
        self.direction = direction
        self.animated = animated
        self.showHUD = showHUD
        self.preset = preset
        self.transitionDurationMs = transitionDurationMs
        self.jumpModifier = jumpModifier
        self.jumpXDRNits = jumpXDRNits
        self.hudPosition = hudPosition
        self.hudEnabled = hudEnabled
        self.holdAcceleration = holdAcceleration
        self.enableCommandFunctionKeys = enableCommandFunctionKeys
        self.launchAtLogin = launchAtLogin
        self.stopIndex = stopIndex
        self.stopNits = stopNits
        self.customNitsValues = customNitsValues
    }
}

struct BrighterIPCResponse: Codable {
    let ok: Bool
    let message: String?
    let status: BrighterStatusSnapshot?
}

enum BrighterIPCPaths {
    static var socketPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("Brighter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("control.sock").path
    }
}

/// Lightweight local Unix Domain Socket server embedded inside the running Brighter GUI app.
final class BrighterIPCServer {
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private let queue = DispatchQueue(label: "app.brighter.ipc", qos: .userInitiated)
    private let path: String

    init() {
        self.path = BrighterIPCPaths.socketPath
    }

    func start() {
        stop()
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < maxLen else {
            close(fd)
            return
        }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { cstr in
                _ = strlcpy(cstr, path, maxLen)
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            return
        }

        chmod(path, 0o600)
        guard listen(fd, 8) == 0 else {
            close(fd)
            unlink(path)
            return
        }

        self.listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnection()
        }
        source.resume()
        self.acceptSource = source
    }

    func stop() {
        acceptSource?.cancel()
        acceptSource = nil
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(path)
    }

    deinit {
        stop()
    }

    private func acceptConnection() {
        guard listenFD >= 0 else { return }
        let clientFD = accept(listenFD, nil, nil)
        guard clientFD >= 0 else { return }

        queue.async {
            Self.handleClient(fd: clientFD)
        }
    }

    private static func handleClient(fd: Int32) {
        defer { close(fd) }

        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while data.count < 65536 {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            data.append(buf, count: n)
            if buf[0..<n].contains(0x0A) { break }
        }

        guard let request = try? JSONDecoder().decode(BrighterIPCRequest.self, from: data) else {
            writeResponse(fd: fd, response: BrighterIPCResponse(ok: false, message: "Invalid JSON request", status: nil))
            return
        }

        let sem = DispatchSemaphore(value: 0)
        var responseBox: BrighterIPCResponse = BrighterIPCResponse(ok: false, message: "Internal error", status: nil)

        Task { @MainActor in
            responseBox = Self.execute(request: request)
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 3.0)
        writeResponse(fd: fd, response: responseBox)
    }

    private static func writeResponse(fd: Int32, response: BrighterIPCResponse) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard var payload = try? encoder.encode(response) else { return }
        payload.append(0x0A)
        payload.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var remaining = payload.count
            var offset = 0
            while remaining > 0 {
                let written = write(fd, base.advanced(by: offset), remaining)
                if written <= 0 { break }
                remaining -= written
                offset += written
            }
        }
    }

    @MainActor
    private static func execute(request: BrighterIPCRequest) -> BrighterIPCResponse {
        let c = BrighterController.shared
        let animated = request.animated ?? true
        let showHUD = request.showHUD ?? false

        switch request.command {
        case "status", "config.get", "curve.get":
            return BrighterIPCResponse(ok: true, message: nil, status: c.statusSnapshot())

        case "set":
            if let level = request.level {
                guard level >= 0 && level <= c.maxLevel else {
                    return BrighterIPCResponse(ok: false, message: "Level must be in 0...\(c.maxLevel)", status: c.statusSnapshot())
                }
                c.setLevel(level, animated: animated, showHUD: showHUD)
                return BrighterIPCResponse(ok: true, message: "Set level \(level) (\(Int(round(c.targetNits))) nits)", status: c.statusSnapshot())
            }
            if let nits = request.nits {
                guard nits >= 0 && nits <= BrightnessCurve.xdrPeakNits else {
                    return BrighterIPCResponse(ok: false, message: "Nits must be in 0...\(Int(BrightnessCurve.xdrPeakNits))", status: c.statusSnapshot())
                }
                c.setTargetNits(nits, animated: animated, showHUD: showHUD)
                return BrighterIPCResponse(ok: true, message: "Set brightness to \(Int(round(c.targetNits))) nits", status: c.statusSnapshot())
            }
            return BrighterIPCResponse(ok: false, message: "Missing nits or level", status: c.statusSnapshot())

        case "step":
            let dir: BrightnessKeyDirection = (request.direction == "down") ? .down : .up
            c.step(direction: dir, showHUD: showHUD)
            return BrighterIPCResponse(ok: true, message: "Stepped \(dir == .up ? "up" : "down") to \(Int(round(c.targetNits))) nits", status: c.statusSnapshot())

        case "config.set":
            var prefs = c.preferences
            if let presetStr = request.preset {
                guard let preset = CurvePreset(rawValue: presetStr) else {
                    return BrighterIPCResponse(ok: false, message: "Invalid preset '\(presetStr)'. Use: compact, balanced, fine", status: c.statusSnapshot())
                }
                prefs.preset = preset
                prefs.curve = preset.makeCurve()
            }
            if let ms = request.transitionDurationMs {
                prefs.transitionDurationMs = max(60, min(480, ms))
            }
            if let modStr = request.jumpModifier {
                guard let mod = JumpShortcutModifier(rawValue: modStr) else {
                    return BrighterIPCResponse(ok: false, message: "Invalid modifier '\(modStr)'. Use: shift, control, option", status: c.statusSnapshot())
                }
                prefs.jumpModifier = mod
            }
            if let xdr = request.jumpXDRNits {
                prefs.jumpXDRNits = max(700, min(BrightnessCurve.xdrPeakNits, xdr))
            }
            if let posStr = request.hudPosition {
                guard let pos = HUDPosition(rawValue: posStr) else {
                    return BrighterIPCResponse(ok: false, message: "Invalid hudPosition '\(posStr)'. Use: top, bottom", status: c.statusSnapshot())
                }
                prefs.hudPosition = pos
            }
            if let hudOn = request.hudEnabled {
                prefs.hudEnabled = hudOn
            }
            if let holdAccel = request.holdAcceleration {
                prefs.holdAcceleration = holdAccel
            }
            if let cmdF = request.enableCommandFunctionKeys {
                prefs.enableCommandFunctionKeys = cmdF
            }
            c.preferences = prefs

            if let login = request.launchAtLogin {
                c.setLaunchAtLogin(login)
            }
            return BrighterIPCResponse(ok: true, message: "Updated preferences", status: c.statusSnapshot())

        case "curve.set":
            guard let idx = request.stopIndex, let val = request.stopNits else {
                return BrighterIPCResponse(ok: false, message: "Missing index or nits", status: c.statusSnapshot())
            }
            guard idx > 0 && idx < c.maxLevel && idx != c.sdrMaxLevel else {
                return BrighterIPCResponse(ok: false, message: "Stop \(idx) is a locked hardware anchor (0, \(c.sdrMaxLevel)=600 nits, \(c.maxLevel)=1600 nits)", status: c.statusSnapshot())
            }
            c.updateStopNits(index: idx, nits: val)
            return BrighterIPCResponse(ok: true, message: "Updated stop \(idx) to \(Int(c.preferences.curve.nits(forLevel: idx))) nits", status: c.statusSnapshot())

        case "curve.set-all":
            guard let values = request.customNitsValues, c.applyCustomCurve(nitsValues: values) else {
                return BrighterIPCResponse(ok: false, message: "Custom curve must have >=4 values starting with 0, containing 600, and ending with 1600", status: c.statusSnapshot())
            }
            return BrighterIPCResponse(ok: true, message: "Applied custom \(c.maxLevel)-step curve", status: c.statusSnapshot())

        case "curve.reset":
            c.resetDefaultCurve()
            return BrighterIPCResponse(ok: true, message: "Reset to default balanced 14-step curve", status: c.statusSnapshot())

        default:
            return BrighterIPCResponse(ok: false, message: "Unknown command '\(request.command)'", status: nil)
        }
    }
}

/// Synchronous Unix Domain Socket client used by `brighter` CLI invocations.
enum BrighterIPCClient {
    static func send(_ request: BrighterIPCRequest) -> BrighterIPCResponse? {
        let path = BrighterIPCPaths.socketPath
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < maxLen else { return nil }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { cstr in
                _ = strlcpy(cstr, path, maxLen)
            }
        }

        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return nil }

        guard var payload = try? JSONEncoder().encode(request) else { return nil }
        payload.append(0x0A)
        let sent = payload.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            var remaining = payload.count
            var offset = 0
            while remaining > 0 {
                let n = write(fd, base.advanced(by: offset), remaining)
                if n <= 0 { return false }
                remaining -= n
                offset += n
            }
            return true
        }
        guard sent else { return nil }

        var respData = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while respData.count < 131072 {
            let n = read(fd, &buf, buf.count)
            if n <= 0 { break }
            respData.append(buf, count: n)
            if buf[0..<n].contains(0x0A) { break }
        }
        return try? JSONDecoder().decode(BrighterIPCResponse.self, from: respData)
    }
}
