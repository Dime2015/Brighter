import Foundation

/// AI- and script-friendly CLI embedded directly inside the `Brighter` binary (`/opt/homebrew/bin/brighter`).
/// Talks live to the running GUI app over a local Unix Domain Socket (`~/Library/Application Support/Brighter/control.sock`).
enum BrighterCLI {
    static func runIfCLI(arguments: [String]) -> Int32? {
        let userArgs = arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }
        guard !userArgs.isEmpty else { return nil }

        let jsonOutput = userArgs.contains("--json")
        let args = userArgs.filter { $0 != "--json" }

        guard let cmd = args.first else {
            printUsage()
            return 0
        }

        if cmd == "--help" || cmd == "-h" || cmd == "help" {
            printUsage()
            return 0
        }
        if cmd == "--version" || cmd == "-v" || cmd == "version" {
            print("Brighter 1.2.0")
            return 0
        }

        switch cmd {
        case "status", "get":
            return runRequest(BrighterIPCRequest(command: "status"), jsonOutput: jsonOutput)

        case "set":
            return handleSet(Array(args.dropFirst()), jsonOutput: jsonOutput)

        case "step":
            return handleStep(Array(args.dropFirst()), jsonOutput: jsonOutput)

        case "awake":
            return handleAwake(Array(args.dropFirst()), jsonOutput: jsonOutput)

        case "config":
            return handleConfig(Array(args.dropFirst()), jsonOutput: jsonOutput)

        case "curve":
            return handleCurve(Array(args.dropFirst()), jsonOutput: jsonOutput)

        case "logs":
            let path = BrighterLogger.logFileURL.path
            if let text = try? String(contentsOfFile: path, encoding: .utf8) {
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false).suffix(60)
                print(lines.joined(separator: "\n"))
            } else {
                print("No log file found at \(path)")
            }
            return 0

        default:
            fail("Unknown command '\(cmd)'. Run `brighter --help` for usage.", jsonOutput: jsonOutput)
            return 2
        }
    }

    private static func handleSet(_ args: [String], jsonOutput: Bool) -> Int32 {
        let animated = !args.contains("--no-animate")
        let showHUD = args.contains("--hud")
        var display: String?
        var level: Int?
        var nits: Double?

        var i = 0
        while i < args.count {
            let token = args[i]
            if token == "--no-animate" || token == "--hud" {
                i += 1
                continue
            }
            if token == "--display", i + 1 < args.count {
                display = args[i + 1]
                i += 2
                continue
            }
            if token == "--level", i + 1 < args.count, let lv = Int(args[i + 1]) {
                level = lv
                i += 2
                continue
            }
            switch token.lowercased() {
            case "off", "blackout":
                nits = 0.0
            case "sdr-max", "sdr":
                nits = BrightnessCurve.sdrMaxNits
            case "xdr-max", "max":
                nits = BrightnessCurve.xdrPeakNits
            case "xdr-target":
                nits = BrighterPreferences.load().jumpXDRNits
            default:
                if let val = Double(token) {
                    nits = val
                } else {
                    fail("Invalid brightness target '\(token)'.", jsonOutput: jsonOutput)
                    return 2
                }
            }
            i += 1
        }

        guard level != nil || nits != nil else {
            fail("Usage: brighter set <nits|off|sdr-max|xdr-target|xdr-max> [--display cursor|builtin|external|all|<id>] [--hud] [--no-animate] [--json]", jsonOutput: jsonOutput)
            return 2
        }

        return runRequest(
            BrighterIPCRequest(command: "set", display: display, nits: nits, level: level, animated: animated, showHUD: showHUD),
            jsonOutput: jsonOutput
        )
    }

    private static func handleStep(_ args: [String], jsonOutput: Bool) -> Int32 {
        guard let dir = args.first, dir == "up" || dir == "down" else {
            fail("Usage: brighter step <up|down> [--display cursor|builtin|external|all|<id>] [--hud] [--json]", jsonOutput: jsonOutput)
            return 2
        }
        let showHUD = args.contains("--hud")
        var display: String?
        if let idx = args.firstIndex(of: "--display"), idx + 1 < args.count {
            display = args[idx + 1]
        }
        return runRequest(
            BrighterIPCRequest(command: "step", display: display, direction: dir, showHUD: showHUD),
            jsonOutput: jsonOutput
        )
    }

    private static func handleAwake(_ args: [String], jsonOutput: Bool) -> Int32 {
        let action = args.first(where: { !$0.hasPrefix("--") }) ?? "cycle"
        let showHUD = args.contains("--hud")
        var minutes: Int?
        if let idx = args.firstIndex(of: "--minutes"), idx + 1 < args.count {
            guard let m = Int(args[idx + 1]) else {
                fail("Invalid --minutes value", jsonOutput: jsonOutput)
                return 2
            }
            minutes = m
        }
        return runRequest(
            BrighterIPCRequest(command: "awake", showHUD: showHUD, awakeAction: action, awakeMinutes: minutes),
            jsonOutput: jsonOutput
        )
    }

    private static func handleConfig(_ args: [String], jsonOutput: Bool) -> Int32 {
        guard let sub = args.first else {
            return runRequest(BrighterIPCRequest(command: "config.get"), jsonOutput: jsonOutput)
        }
        switch sub {
        case "get":
            return runRequest(BrighterIPCRequest(command: "config.get"), jsonOutput: jsonOutput)

        case "set":
            let opts = Array(args.dropFirst())
            var preset: String?
            var transitionMs: Double?
            var jumpMod: String?
            var jumpXDR: Double?
            var hudPos: String?
            var hudOn: Bool?
            var holdAccel: Bool?
            var cmdF: Bool?
            var routing: String?
            var lockedKey: String?
            var awakeMins: Int?
            var login: Bool?

            var i = 0
            while i < opts.count {
                let key = opts[i]
                guard i + 1 < opts.count else {
                    fail("Missing value for option '\(key)'", jsonOutput: jsonOutput)
                    return 2
                }
                let val = opts[i + 1]
                switch key {
                case "--preset": preset = val
                case "--transition-ms":
                    guard let d = Double(val) else { fail("Invalid --transition-ms '\(val)'", jsonOutput: jsonOutput); return 2 }
                    transitionMs = d
                case "--jump-modifier": jumpMod = val
                case "--jump-xdr-nits":
                    guard let d = Double(val) else { fail("Invalid --jump-xdr-nits '\(val)'", jsonOutput: jsonOutput); return 2 }
                    jumpXDR = d
                case "--hud-position": hudPos = val
                case "--hud-enabled":
                    guard let b = parseBool(val) else { fail("Invalid --hud-enabled", jsonOutput: jsonOutput); return 2 }
                    hudOn = b
                case "--hold-acceleration":
                    guard let b = parseBool(val) else { fail("Invalid --hold-acceleration", jsonOutput: jsonOutput); return 2 }
                    holdAccel = b
                case "--cmd-f-keys":
                    guard let b = parseBool(val) else { fail("Invalid --cmd-f-keys", jsonOutput: jsonOutput); return 2 }
                    cmdF = b
                case "--routing": routing = val
                case "--locked-display": lockedKey = val
                case "--awake-minutes":
                    guard let m = Int(val) else { fail("Invalid --awake-minutes", jsonOutput: jsonOutput); return 2 }
                    awakeMins = m
                case "--launch-at-login":
                    guard let b = parseBool(val) else { fail("Invalid --launch-at-login", jsonOutput: jsonOutput); return 2 }
                    login = b
                default:
                    fail("Unknown config option '\(key)'. Run `brighter --help`.", jsonOutput: jsonOutput)
                    return 2
                }
                i += 2
            }

            let req = BrighterIPCRequest(
                command: "config.set",
                preset: preset,
                transitionDurationMs: transitionMs,
                jumpModifier: jumpMod,
                jumpXDRNits: jumpXDR,
                hudPosition: hudPos,
                hudEnabled: hudOn,
                holdAcceleration: holdAccel,
                enableCommandFunctionKeys: cmdF,
                routingMode: routing,
                lockedDisplayKey: lockedKey,
                stayAwakeDurationMinutes: awakeMins,
                launchAtLogin: login
            )
            return runRequest(req, jsonOutput: jsonOutput)

        default:
            fail("Usage: brighter config <get|set> [options] [--json]", jsonOutput: jsonOutput)
            return 2
        }
    }

    private static func handleCurve(_ args: [String], jsonOutput: Bool) -> Int32 {
        guard let sub = args.first else {
            return runRequest(BrighterIPCRequest(command: "curve.get"), jsonOutput: jsonOutput)
        }
        switch sub {
        case "get":
            return runRequest(BrighterIPCRequest(command: "curve.get"), jsonOutput: jsonOutput)
        case "reset":
            return runRequest(BrighterIPCRequest(command: "curve.reset"), jsonOutput: jsonOutput)
        case "set":
            guard args.count >= 3, let idx = Int(args[1]), let nits = Double(args[2]) else {
                fail("Usage: brighter curve set <index> <nits> [--json]", jsonOutput: jsonOutput)
                return 2
            }
            return runRequest(BrighterIPCRequest(command: "curve.set", stopIndex: idx, stopNits: nits), jsonOutput: jsonOutput)
        case "set-all":
            guard args.count >= 2 else {
                fail("Usage: brighter curve set-all 0,4,12,...,600,...,1600 [--json]", jsonOutput: jsonOutput)
                return 2
            }
            let parts = args[1].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count >= 4 else {
                fail("Provide comma-separated nits starting with 0, containing 600, ending with 1600.", jsonOutput: jsonOutput)
                return 2
            }
            return runRequest(BrighterIPCRequest(command: "curve.set-all", customNitsValues: parts), jsonOutput: jsonOutput)
        default:
            fail("Usage: brighter curve <get|set|set-all|reset> [--json]", jsonOutput: jsonOutput)
            return 2
        }
    }

    private static func runRequest(_ req: BrighterIPCRequest, jsonOutput: Bool) -> Int32 {
        if let resp = BrighterIPCClient.send(req) {
            if jsonOutput {
                printJSON(resp)
            } else {
                printHuman(resp, command: req.command)
            }
            return resp.ok ? 0 : 1
        }

        if req.command == "status" || req.command == "config.get" || req.command == "curve.get" {
            let prefs = BrighterPreferences.load()
            let offline = BrighterStatusSnapshot(
                running: false,
                displayName: "Built-in",
                nits: 0,
                level: 0,
                maxLevel: prefs.curve.maxIndex,
                sdrMaxLevel: prefs.curve.sdrMaxIndex,
                zone: "OFF",
                edrActive: false,
                observedEDR: 1.0,
                appliedGammaFactor: 1.0,
                accessibilityGranted: false,
                keyTapActive: false,
                launchAtLogin: false,
                conflictingApps: [],
                routingMode: prefs.routingMode.rawValue,
                stayAwakeState: "off",
                stayAwakeRemainingSeconds: nil,
                displays: [],
                preferences: prefs
            )
            let resp = BrighterIPCResponse(ok: true, message: "Brighter GUI is not running; showing saved config.", status: offline)
            if jsonOutput { printJSON(resp) } else { printHuman(resp, command: req.command) }
            return 0
        }

        fail("Brighter app is not running. Launch it first with: open -a Brighter", jsonOutput: jsonOutput)
        return 1
    }

    private static func printHuman(_ resp: BrighterIPCResponse, command: String) {
        if let msg = resp.message {
            print(resp.ok ? msg : "Error: \(msg)")
        }
        guard let s = resp.status else { return }

        if command == "curve.get" || command == "curve.set" || command == "curve.set-all" || command == "curve.reset" {
            print("Preset: \(s.preferences.preset.rawValue) (\(s.maxLevel) steps, SDR 600 anchor @ level \(s.sdrMaxLevel))")
            for stop in s.preferences.curve.stops {
                let tag = stop.index == s.sdrMaxLevel ? " [SDR MAX]" : (stop.index == 0 ? " [OFF]" : (stop.index == s.maxLevel ? " [XDR MAX]" : ""))
                print(String(format: "  %2d: %4.0f nits  %@%@", stop.index, stop.nits, stop.label, tag))
            }
            return
        }

        if command == "config.get" || command == "config.set" {
            let p = s.preferences
            print("routing: \(p.routingMode.rawValue) (locked: \(p.lockedDisplayKey ?? "none"))")
            print("awake_hotkey: \(p.stayAwakeHotkey.displayString) (duration: \(p.stayAwakeDurationMinutes == 0 ? "unlimited" : "\(p.stayAwakeDurationMinutes)m"))")
            print("preset: \(p.preset.rawValue) (\(p.curve.maxIndex) steps, SDR anchor @ \(p.curve.sdrMaxIndex))")
            print("transition_ms: \(Int(p.transitionDurationMs))")
            print("jump_modifier: \(p.jumpModifier.rawValue)")
            print("jump_xdr_nits: \(Int(p.jumpXDRNits))")
            print("hud_position: \(p.hudPosition.rawValue)")
            print("hud_enabled: \(p.hudEnabled)")
            print("hold_acceleration: \(p.holdAcceleration)")
            print("cmd_f_keys: \(p.enableCommandFunctionKeys)")
            print("launch_at_login: \(s.launchAtLogin)")
            return
        }

        print("Brighter (\(s.running ? "running" : "stopped")) · routing=\(s.routingMode) · awake=\(s.stayAwakeState)\(s.stayAwakeRemainingSeconds.map { " (\($0)s)" } ?? "")")
        for d in s.displays {
            print("  [\(d.displayID)] \(d.name) (\(d.backend)): \(Int(round(d.nits))) nits / \(d.percent)% (level \(d.level)/\(d.maxLevel), \(d.zone))")
        }
        print("  keys   : \(s.keyTapActive ? "active" : "inactive") (accessibility: \(s.accessibilityGranted), awakeHotkey: \(s.preferences.stayAwakeHotkey.displayString))")
    }

    private static func printJSON(_ resp: BrighterIPCResponse) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(resp), let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }

    private static func fail(_ message: String, jsonOutput: Bool) {
        if jsonOutput {
            printJSON(BrighterIPCResponse(ok: false, message: message, status: nil))
        } else {
            fputs("Error: \(message)\n", stderr)
        }
    }

    private static func parseBool(_ s: String) -> Bool? {
        switch s.lowercased() {
        case "1", "true", "yes", "on": return true
        case "0", "false", "no", "off": return false
        default: return nil
        }
    }

    private static func printUsage() {
        print("""
        Brighter CLI — Multi-display XDR & DDC/CI brightness + Stay-Awake controller (AI/script friendly)

        USAGE:
          brighter status [--json]
          brighter set <nits|off|sdr-max|xdr-target|xdr-max> [--display cursor|builtin|external|all|<id>] [--hud] [--no-animate] [--json]
          brighter set --level <index> [--display ...] [--hud] [--no-animate] [--json]
          brighter step <up|down> [--display cursor|builtin|external|all|<id>] [--hud] [--json]
          brighter awake <cycle|dim|blackout|off> [--minutes <0|30|60|120>] [--hud] [--json]

          brighter config get [--json]
          brighter config set [--routing cursor|sync|lock]
                              [--locked-display <key>]
                              [--awake-minutes <0..1440>]
                              [--preset compact|balanced|fine]
                              [--transition-ms <60..480>]
                              [--jump-modifier shift|control|option]
                              [--jump-xdr-nits <700..1600>]
                              [--hud-position top|bottom]
                              [--hud-enabled true|false]
                              [--hold-acceleration true|false]
                              [--cmd-f-keys true|false]
                              [--launch-at-login true|false]
                              [--json]

          brighter curve get [--json]
          brighter curve set <index> <nits> [--json]
          brighter curve set-all <0,...,600,...,1600> [--json]
          brighter curve reset [--json]
          brighter logs
        """)
    }
}
