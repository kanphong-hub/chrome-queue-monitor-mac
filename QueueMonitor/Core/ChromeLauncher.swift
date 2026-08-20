import Foundation
import AppKit

/// Opens Chrome windows, one profile at a time.
enum ChromeLauncher {

    enum LaunchError: LocalizedError {
        case chromeNotFound
        case launchFailed(String)

        var errorDescription: String? {
            switch self {
            case .chromeNotFound:
                return "Google Chrome was not found. Install it in /Applications and try again."
            case .launchFailed(let why):
                return "Chrome would not start: \(why)"
            }
        }
    }

    /// Flags that keep a covered window rendering and its timers running.
    ///
    /// This matters more here than it looks: with a dozen stacked windows,
    /// eleven are always covered, and a browser that pauses a covered
    /// renderer polls its queue late and can miss its turn. There is no macOS
    /// twin for Windows' `CalculateNativeWinOcclusion` flag — these three are
    /// the cross-platform part of that job.
    ///
    /// Nothing here masks automation or alters the fingerprint. That line does
    /// not move.
    static let renderingFlags = [
        "--disable-backgrounding-occluded-windows",
        "--disable-renderer-backgrounding",
        "--disable-background-timer-throttling"
    ]

    /// Pure — so the argument list can be tested without launching anything.
    static func arguments(profileDirectory: String,
                          url: String,
                          keepLogins: Bool) -> [String] {
        var args = ["--profile-directory=\(profileDirectory)"]
        if !keepLogins { args.append("--incognito") }
        args.append(contentsOf: renderingFlags)
        args.append("--new-window")
        if !url.trimmingCharacters(in: .whitespaces).isEmpty { args.append(url) }
        return args
    }

    static func chromeAppURL() -> URL? {
        let standard = URL(fileURLWithPath: "/Applications/Google Chrome.app")
        if FileManager.default.fileExists(atPath: standard.path) { return standard }
        // Fall back to however the system has it registered (a user folder,
        // a Beta/Canary build, a renamed copy).
        for bundleID in ["com.google.Chrome", "com.google.Chrome.beta",
                         "com.google.Chrome.canary", "org.chromium.Chromium"] {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url
            }
        }
        return nil
    }

    static func executableURL() -> URL? {
        guard let app = chromeAppURL() else { return nil }
        let macOS = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: macOS.path) else { return nil }
        // The executable is named after the app ("Google Chrome", "Chromium").
        let preferred = app.deletingPathExtension().lastPathComponent
        if names.contains(preferred) { return macOS.appendingPathComponent(preferred) }
        return names.first.map { macOS.appendingPathComponent($0) }
    }

    /// Launch Chrome's executable DIRECTLY with `Process`.
    ///
    /// Not `NSWorkspace.openApplication`: its `OpenConfiguration.arguments` are
    /// **silently ignored when the app is already running**, so from the second
    /// profile onward `--profile-directory` vanishes and every window opens the
    /// same profile. That bug shipped in Chrome Profile Maker and is the single
    /// most important thing to get right here.
    ///
    /// Chrome's own singleton relays the command line to the running instance,
    /// so this helper process starts, hands over, and exits.
    static func launch(profileDirectory: String, url: String, keepLogins: Bool) throws {
        guard let exe = executableURL() else { throw LaunchError.chromeNotFound }
        let process = Process()
        process.executableURL = exe
        process.arguments = arguments(profileDirectory: profileDirectory,
                                      url: url,
                                      keepLogins: keepLogins)
        do {
            try process.run()
        } catch {
            throw LaunchError.launchFailed(error.localizedDescription)
        }
    }
}
