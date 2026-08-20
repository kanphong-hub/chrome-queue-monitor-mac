import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// The two macOS permissions this tool cannot work without, and the jumps to
/// their System Settings panes.
///
/// - **Accessibility** — move / resize / raise / cooperatively close windows
///   (the `AXUIElement` API). Used from Delivery 2 onward.
/// - **Screen Recording** — read other apps' window *titles*, and later capture
///   the progress bar. Without it every title comes back empty.
///
/// Neither can be granted programmatically, and the TCC database is
/// SIP-protected, so no test can fake them. A human clicks the toggles.
enum Permissions {

    // MARK: Accessibility

    static func hasAccessibility() -> Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system prompt once and returns the current trust state.
    /// The answer is the state BEFORE the user acts on the prompt, so always
    /// re-check afterwards rather than trusting this return value.
    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: Screen Recording

    static func hasScreenRecording() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Triggers the system prompt and registers the app in the Screen Recording
    /// list. The grant only takes effect after the app is QUIT AND REOPENED —
    /// this is macOS behaviour, not a bug in the app, and the UI says so.
    @discardableResult
    static func requestScreenRecording() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    // MARK: Settings panes

    /// Two spellings are tried in order. The `com.apple.settings.*` form is the
    /// Ventura-and-later identifier; the `com.apple.preference.security` form is
    /// the pre-Ventura one, kept as a fallback because Apple has renamed these
    /// panes before and will again. If neither resolves, System Settings still
    /// opens at its front page — better than nothing happening at all.
    @MainActor
    static func openAccessibilitySettings() {
        open([
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        ])
    }

    @MainActor
    static func openScreenRecordingSettings() {
        open([
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        ])
    }

    @MainActor
    private static func open(_ candidates: [String]) {
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }
}
