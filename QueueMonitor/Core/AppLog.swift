import Foundation

/// Appends a plain-text log beside the settings file.
///
/// This is not diagnostics for its own sake. Nobody working on this app can see
/// the Mac it runs on, and on the Windows build the log was repeatedly the only
/// thing that revealed what was actually happening — thirty-one identical
/// "0 shown, 5 unreadable, 0 approx" lines proved a read block had never
/// executed, which no amount of reading the source had shown. Log the REFUSAL
/// as well as the action: a step that silently did nothing must still leave a
/// line saying why.
final class AppLog: @unchecked Sendable {

    static let shared = AppLog()

    private let queue = DispatchQueue(label: "com.kanphong.queuemonitor.log")
    private let maxBytes = 2 * 1024 * 1024

    var fileURL: URL {
        SettingsStore().directory.appendingPathComponent("queue-log.txt")
    }

    private init() {}

    func write(_ message: String) {
        // Never append to the real log from a CI test run.
        guard !WindowScanner.isRunningTestsNonIsolated else { return }
        let stamp = AppLog.timestamp()
        let line = "\(stamp)  \(message)\n"
        let url = fileURL
        queue.async { [maxBytes = self.maxBytes] in
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(),
                                    withIntermediateDirectories: true)

            // Rotate before writing, so the file never grows past the cap.
            if let size = (try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber,
               size.intValue > maxBytes {
                let old = url.deletingLastPathComponent()
                    .appendingPathComponent("queue-log-previous.txt")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }

            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }
}
