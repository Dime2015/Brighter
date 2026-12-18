import Foundation
import OSLog

/// Lightweight, privacy-clean rotating diagnostic logger (`~/Library/Logs/Brighter.log` + unified OSLog).
/// Records lifecycle events (launch, sleep/wake, screen unlock, event-tap recovery, termination signals)
/// so overnight issues can be diagnosed immediately without storing any personal data.
enum BrighterLogger {
    private static let osLogger = Logger(subsystem: "app.brighter.mac", category: "Lifecycle")
    private static let queue = DispatchQueue(label: "app.brighter.logger", qos: .utility)
    private static let maxLogBytes: UInt64 = 128 * 1024 // 128 KB cap

    static var logFileURL: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        let logsDir = base.appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        return logsDir.appendingPathComponent("Brighter.log")
    }

    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func info(_ message: String) {
        osLogger.info("\(message, privacy: .public)")
        appendLine("INFO", message)
    }

    static func warn(_ message: String) {
        osLogger.warning("\(message, privacy: .public)")
        appendLine("WARN", message)
    }

    private static func appendLine(_ level: String, _ message: String) {
        let timestamp = formatter.string(from: Date())
        let pid = ProcessInfo.processInfo.processIdentifier
        let line = "[\(timestamp)] [pid:\(pid)] [\(level)] \(message)\n"
        queue.async {
            writeSync(line)
        }
    }

    /// Synchronous append used right before termination so the final exit reason is never lost.
    static func flushSync(_ message: String) {
        osLogger.notice("\(message, privacy: .public)")
        let timestamp = formatter.string(from: Date())
        let pid = ProcessInfo.processInfo.processIdentifier
        let line = "[\(timestamp)] [pid:\(pid)] [EXIT] \(message)\n"
        queue.sync {
            writeSync(line)
        }
    }

    private static func writeSync(_ line: String) {
        let url = logFileURL
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? UInt64,
           size > maxLogBytes {
            // Keep the newest half of the log cleanly when rotating
            if let existing = try? Data(contentsOf: url), existing.count > 32_768 {
                let tail = existing.suffix(32_768)
                try? tail.write(to: url, options: .atomic)
            }
        }
        guard let data = line.data(using: .utf8) else { return }
        if fm.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }
}
