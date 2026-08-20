import Foundation
import CoreGraphics

/// One on-screen Chrome window as the monitor sees it.
///
/// `title` is `""` until Screen Recording is granted. That is not an error —
/// it is the signal the permission is missing, and the UI says so in words
/// rather than showing an empty list.
struct ChromeWindow: Identifiable, Hashable, Sendable {
    /// Stable window number from the window server. Survives moves and resizes,
    /// but NOT a close: macOS recycles window ids, which is why nothing may be
    /// keyed by id across a close/reopen (the Windows build was bitten by
    /// exactly this with recycled HWNDs).
    let id: CGWindowID
    let title: String
    let pid: pid_t
    /// Position and size in screen POINTS, CoreGraphics orientation:
    /// origin top-left of the primary display, y increasing downward.
    /// See `ScreenGeometry` before handing this to AppKit.
    let bounds: CGRect

    var sizeText: String { "\(Int(bounds.width)) x \(Int(bounds.height))" }
    var hasTitle: Bool { !title.isEmpty }
}

/// The raw facts about one window, decoupled from whichever API supplied them.
///
/// This exists so the filtering rules can be unit-tested on a Linux-free,
/// Chrome-free CI machine. `WindowScanner` fills it from ScreenCaptureKit;
/// the tests fill it by hand.
struct RawWindowInfo: Sendable {
    var windowID: CGWindowID
    var title: String?
    var ownerName: String?
    var pid: pid_t
    var layer: Int
    var isOnScreen: Bool
    var frame: CGRect
}
