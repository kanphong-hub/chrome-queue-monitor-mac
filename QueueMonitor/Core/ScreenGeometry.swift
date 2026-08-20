import Foundation
import AppKit
import CoreGraphics

/// Converts between the two coordinate systems macOS uses, which disagree.
///
/// - **AppKit** (`NSScreen`, `NSWindow`): y-UP. Origin is the BOTTOM-left of
///   the primary display.
/// - **CoreGraphics / Accessibility** (`SCWindow.frame`, `kAXPositionAttribute`):
///   y-DOWN. Origin is the TOP-left of the primary display.
///
/// Every position read from the window server and every position written back
/// through Accessibility goes through here. Mixing the two is the classic
/// "the windows tiled upside down" bug, and the only reliable defence is to
/// have exactly one place that knows the rule.
///
/// The conversion is its own inverse: flipping twice returns the original.
enum ScreenGeometry {

    /// Height of the primary display in points. The primary display is the one
    /// whose AppKit origin is (0, 0) — `NSScreen.screens.first`, NOT
    /// `NSScreen.main` (which is merely the screen with the key window).
    @MainActor
    static func primaryHeight() -> CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    /// Flip a single y coordinate. `height` is the height of the thing being
    /// flipped (a window's height, or 0 for a bare point).
    static func flipY(_ y: CGFloat, height: CGFloat, primaryHeight: CGFloat) -> CGFloat {
        primaryHeight - y - height
    }

    /// Flip a rect between AppKit and CG/AX orientation. Works in both
    /// directions — the transform is an involution.
    static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: flipY(rect.origin.y, height: rect.height, primaryHeight: primaryHeight),
            width: rect.width,
            height: rect.height
        )
    }

    /// The usable area of a display in CG/AX coordinates: the screen minus the
    /// menu bar and the Dock. Arrangement must stay inside this — unlike
    /// Windows, macOS refuses to park a window fully off-screen, so any layout
    /// that assumes it can will quietly collapse windows into a corner.
    @MainActor
    static func workArea(of screen: NSScreen, primaryHeight: CGFloat) -> CGRect {
        flip(screen.visibleFrame, primaryHeight: primaryHeight)
    }

    /// Work area of the primary display, in CG/AX coordinates.
    @MainActor
    static func primaryWorkArea() -> CGRect {
        guard let screen = NSScreen.screens.first else { return .zero }
        return workArea(of: screen, primaryHeight: screen.frame.height)
    }

    /// Push a rect back inside `area` without changing its size, shrinking it
    /// only if it genuinely cannot fit.
    static func clamp(_ rect: CGRect, into area: CGRect) -> CGRect {
        var r = rect
        r.size.width = min(r.width, area.width)
        r.size.height = min(r.height, area.height)
        r.origin.x = min(max(r.origin.x, area.minX), area.maxX - r.width)
        r.origin.y = min(max(r.origin.y, area.minY), area.maxY - r.height)
        return r
    }
}
