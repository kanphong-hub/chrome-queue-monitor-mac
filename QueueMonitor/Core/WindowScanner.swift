import Foundation
import CoreGraphics
import ScreenCaptureKit
import Combine

/// One poll's worth of results. Sendable so it can cross back from the
/// background fetch to the main actor.
struct ScanResult: Sendable {
    var windows: [ChromeWindow]
    var error: String?
}

/// Enumerates open Chrome windows on a timer — the macOS answer to the Windows
/// build's `EnumWindows` + `GetWindowText` loop.
///
/// **Why ScreenCaptureKit and not `CGWindowListCopyWindowInfo`:** the CGWindow
/// list API is deprecated from macOS 15 onward, and on Tahoe the sanctioned
/// path for both enumeration and capture is ScreenCaptureKit. Using it here
/// means the same API already carries us when progress-bar capture arrives —
/// no second permission story, no second code path.
@MainActor
final class WindowScanner: ObservableObject {

    @Published private(set) var windows: [ChromeWindow] = []
    /// Non-nil when the last poll failed. Shown in the UI verbatim: a scanner
    /// that silently returns an empty list is indistinguishable from "Chrome
    /// is closed", and that ambiguity cost weeks on the Windows build.
    @Published private(set) var lastError: String?
    @Published private(set) var lastScan: Date?

    private var timer: Timer?
    /// A poll in flight. Without this a slow fetch on a loaded 8 GB machine
    /// would stack up one Task per tick until the app stalls.
    private var inFlight = false

    var titlesVisible: Bool { windows.contains { $0.hasTitle } }

    /// True when the process was launched by `xcodebuild test`. The test bundle
    /// is app-hosted, so the real app starts on the CI runner; polling there
    /// would fire a TCC-gated capture attempt every second for the whole run.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
    }

    func start(interval: TimeInterval = 1.0) {
        stop()
        guard !WindowScanner.isRunningTests else { return }
        scan()
        let t = Timer.scheduledTimer(withTimeInterval: max(0.25, interval), repeats: true) { [weak self] _ in
            Task { @MainActor in _ = self?.scan() }
        }
        // .common so the timer keeps firing while a menu or a window drag is up.
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func scan() {
        guard !inFlight else { return }
        inFlight = true
        Task { @MainActor in
            let result = await WindowScanner.fetch()
            self.inFlight = false
            self.windows = result.windows
            self.lastError = result.error
            self.lastScan = Date()
        }
    }

    /// Ask the window server for every on-screen window, then keep the Chrome
    /// ones. Runs off the main actor; hands back only Sendable values.
    nonisolated static func fetch() async -> ScanResult {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: true
            )
            let raws: [RawWindowInfo] = content.windows.map { w in
                RawWindowInfo(
                    windowID: w.windowID,
                    title: w.title,
                    ownerName: w.owningApplication?.applicationName,
                    pid: w.owningApplication?.processID ?? 0,
                    layer: w.windowLayer,
                    isOnScreen: w.isOnScreen,
                    frame: w.frame
                )
            }
            return ScanResult(windows: WindowFilter.chromeWindows(from: raws), error: nil)
        } catch {
            // The overwhelmingly common cause is a missing Screen Recording
            // grant, so name that possibility rather than only echoing the code.
            let text = "Could not read the window list: \(error.localizedDescription) "
                     + "(usually means Screen Recording is not granted, or the app "
                     + "was not restarted after granting it)."
            return ScanResult(windows: [], error: text)
        }
    }
}
