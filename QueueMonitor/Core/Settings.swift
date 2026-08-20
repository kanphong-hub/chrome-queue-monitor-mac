import Foundation

/// Everything the app remembers between runs.
///
/// Defaults are tuned for the machine this actually runs on: a MacBook Air M3
/// with **8 GB** and one 13.6-inch screen. Twelve windows, not sixty — see
/// `freeRamFloorMB`.
struct AppSettings: Codable, Equatable, Sendable {
    var queueURL: String = "https://www.thaiticketmajor.com/"
    /// Profile folder names to launch, e.g. ["Profile 3", "Profile 4"].
    var profileNames: [String] = []
    /// Stop launching when free RAM drops below this. Ten responsive windows
    /// beat twenty that are swapping — and on 8 GB that ceiling arrives fast.
    var freeRamFloorMB: Int = 1200
    var pollIntervalSeconds: Double = 1.0
    /// Master switch: off launches every profile with --incognito.
    var keepLogins: Bool = true
    var arrangeMode: String = "grid"
    var overlapPercent: Int = 0
    var textScalePercent: Int = 100
    var pinDashboard: Bool = false

    init() {}

    /// Hand-written so a settings file written by an OLDER build still loads:
    /// every key is optional and falls back to its default.
    ///
    /// This is not ceremony. The Windows build shipped a calibration file with
    /// no `stillW` key, the reader took the whole structure as nil, and a
    /// feature sat dark for weeks without one error message. Decoding must
    /// degrade to defaults per-key, never fail whole-file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        queueURL            = try c.decodeIfPresent(String.self,   forKey: .queueURL)            ?? d.queueURL
        profileNames        = try c.decodeIfPresent([String].self, forKey: .profileNames)        ?? d.profileNames
        freeRamFloorMB      = try c.decodeIfPresent(Int.self,      forKey: .freeRamFloorMB)      ?? d.freeRamFloorMB
        pollIntervalSeconds = try c.decodeIfPresent(Double.self,   forKey: .pollIntervalSeconds) ?? d.pollIntervalSeconds
        keepLogins          = try c.decodeIfPresent(Bool.self,     forKey: .keepLogins)          ?? d.keepLogins
        arrangeMode         = try c.decodeIfPresent(String.self,   forKey: .arrangeMode)         ?? d.arrangeMode
        overlapPercent      = try c.decodeIfPresent(Int.self,      forKey: .overlapPercent)      ?? d.overlapPercent
        textScalePercent    = try c.decodeIfPresent(Int.self,      forKey: .textScalePercent)    ?? d.textScalePercent
        pinDashboard        = try c.decodeIfPresent(Bool.self,     forKey: .pinDashboard)        ?? d.pinDashboard
    }
}

/// Reads and writes `settings.json` under
/// `~/Library/Application Support/QueueMonitor/`.
///
/// That directory is NOT TCC-protected, so no permission is involved — but the
/// App Sandbox must stay off, or `applicationSupportDirectory` silently
/// redirects into a per-app container and the settings you saved yesterday
/// appear to have vanished.
final class SettingsStore {

    let directory: URL
    var fileURL: URL { directory.appendingPathComponent("settings.json") }

    /// - Parameter directory: injectable so the tests can use a temp folder
    ///   instead of the real Application Support.
    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory())
                    .appendingPathComponent("Library/Application Support")
            self.directory = base.appendingPathComponent("QueueMonitor", isDirectory: true)
        }
    }

    /// Never throws: a missing or corrupt file yields defaults. Losing settings
    /// is annoying; refusing to start because of them is worse.
    func load() -> AppSettings {
        guard let data = try? Data(contentsOf: fileURL) else { return AppSettings() }
        return (try? JSONDecoder().decode(AppSettings.self, from: data)) ?? AppSettings()
    }

    func save(_ settings: AppSettings) throws {
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        // .atomic: a crash mid-write leaves the previous file intact rather
        // than a half-written one that decodes to defaults.
        try data.write(to: fileURL, options: .atomic)
    }
}
