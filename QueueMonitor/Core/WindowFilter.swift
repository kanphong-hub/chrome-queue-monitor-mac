import Foundation
import CoreGraphics

/// Decides which window-server entries are real Chrome browser windows.
///
/// Pure, deliberately: this is the one part of enumeration CI can actually
/// prove. Everything else needs a Mac with Chrome open and two granted
/// permissions, which no automated test can arrange.
enum WindowFilter {

    /// Chrome ships under several owner names depending on channel. Chromium is
    /// included because a Chromium build behaves identically for our purposes.
    static let chromeOwnerNames: Set<String> = [
        "Google Chrome",
        "Google Chrome Beta",
        "Google Chrome Canary",
        "Google Chrome Dev",
        "Chromium"
    ]

    /// Below this, it is a tooltip, a bubble, a colour picker or a status
    /// popup — not a queue window.
    static let minWidth: CGFloat = 200
    static let minHeight: CGFloat = 120

    static func isChrome(_ ownerName: String?) -> Bool {
        guard let ownerName else { return false }
        return chromeOwnerNames.contains(ownerName)
    }

    /// Map one raw entry to a `ChromeWindow`, or `nil` if it is not a browser
    /// window we should be watching.
    static func chromeWindow(from raw: RawWindowInfo) -> ChromeWindow? {
        guard isChrome(raw.ownerName) else { return nil }

        // Chrome puts tooltips, autofill popups and the tab-drag ghost on
        // non-zero layers. Only layer 0 is a browser window.
        guard raw.layer == 0 else { return nil }

        guard raw.isOnScreen else { return nil }

        guard raw.frame.width >= minWidth, raw.frame.height >= minHeight else { return nil }

        return ChromeWindow(
            id: raw.windowID,
            title: raw.title ?? "",
            pid: raw.pid,
            bounds: raw.frame
        )
    }

    /// Filter and sort a whole batch. Sorted by window id so the list does not
    /// jump around between polls — the window server's own order is not stable.
    static func chromeWindows(from raws: [RawWindowInfo]) -> [ChromeWindow] {
        raws.compactMap(chromeWindow(from:)).sorted { $0.id < $1.id }
    }
}
