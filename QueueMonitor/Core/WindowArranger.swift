import Foundation
import CoreGraphics

/// The five arrangement modes, carried over from the Windows build's Batch J.
enum ArrangeMode: String, CaseIterable, Codable, Sendable {
    case grid          // no overlap — every window fully visible
    case lr            // overlap left-to-right; slots walk from the LEFT edge
    case rl            // overlap left-to-right; slots walk from the RIGHT edge
    case tb            // overlap top-to-bottom
    case both          // overlap on both axes (a cascade)

    var label: String {
        switch self {
        case .grid: return "Grid"
        case .lr:   return "L→R"
        case .rl:   return "R→L"
        case .tb:   return "T→B"
        case .both: return "Both"
        }
    }

    var overlapsHorizontally: Bool { self == .lr || self == .rl || self == .both }
    var overlapsVertically: Bool { self == .tb || self == .both }
}

/// One page's worth of window positions.
struct ArrangePlan: Sendable, Equatable {
    var frames: [CGRect] = []
    var columns: Int = 0
    var rows: Int = 0
    var perPage: Int = 0
    var pageCount: Int = 0
    var page: Int = 0
}

/// Works out where each window goes. Pure arithmetic, no AppKit, no AX — which
/// makes it the largest genuinely CI-provable piece of the whole app.
///
/// All rectangles are in CoreGraphics/Accessibility coordinates (origin
/// top-left, y down), because that is what `AXUIElementSetAttributeValue`
/// expects. Convert with `ScreenGeometry` if you ever need AppKit's.
///
/// The Windows build's Show-top-5 got this wrong by fixing the tile size first
/// and dividing afterwards: 514 px windows on a 1536 px screen gave 2 columns
/// and row 3 landed on top of row 2. Here the tile size is DERIVED from the
/// column count and the overlap, so the row never escapes the work area.
enum WindowArranger {

    /// Below this a Chrome window is unusable, and Chrome will refuse to shrink
    /// much further anyway. On a 1512 x 982 screen this allows 3 columns x 3
    /// rows = 9 windows per page — which is about what 8 GB can hold.
    static let minTile = CGSize(width: 420, height: 300)

    /// How many windows fit on one screenful, and in what shape.
    static func capacity(area: CGRect, minTile: CGSize = WindowArranger.minTile) -> (cols: Int, rows: Int, perPage: Int) {
        let cols = max(1, Int(floor(area.width / max(1, minTile.width))))
        let rows = max(1, Int(floor(area.height / max(1, minTile.height))))
        return (cols, rows, cols * rows)
    }

    /// Choose the grid shape for `count` windows inside `area`, never exceeding
    /// the capacity limits. Prefers a shape whose cells match the screen's
    /// aspect ratio, so tiles stay close to the shape of a browser window.
    static func shape(count: Int, area: CGRect, maxCols: Int, maxRows: Int) -> (cols: Int, rows: Int) {
        guard count > 0 else { return (1, 1) }
        let aspect = area.height > 0 ? area.width / area.height : 1
        var cols = Int(ceil(sqrt(Double(count) * Double(aspect))))
        cols = min(max(cols, 1), min(maxCols, count))
        var rows = Int(ceil(Double(count) / Double(cols)))
        if rows > maxRows {
            rows = maxRows
            cols = min(maxCols, max(1, Int(ceil(Double(count) / Double(rows)))))
        }
        // Having settled the rows, pull the columns back in if they are now
        // wider than they need to be — avoids a trailing mostly-empty column.
        cols = min(cols, max(1, Int(ceil(Double(count) / Double(max(1, rows))))))
        rows = max(1, Int(ceil(Double(count) / Double(max(1, cols)))))
        return (cols, rows)
    }

    /// Lay out one page.
    ///
    /// - Parameters:
    ///   - count: total number of windows across all pages.
    ///   - overlap: 0…0.9. How much each window hides the previous one. Higher
    ///     overlap means BIGGER windows, because the same strip of screen has
    ///     to span fewer visible steps.
    ///   - page: zero-based.
    static func plan(count: Int,
                     area: CGRect,
                     mode: ArrangeMode,
                     overlap: Double = 0,
                     page: Int = 0,
                     minTile: CGSize = WindowArranger.minTile) -> ArrangePlan {

        guard count > 0, area.width > 0, area.height > 0 else { return ArrangePlan() }

        let cap = capacity(area: area, minTile: minTile)
        let perPage = max(1, cap.perPage)
        let pageCount = max(1, Int(ceil(Double(count) / Double(perPage))))
        let safePage = min(max(page, 0), pageCount - 1)

        let start = safePage * perPage
        let onThisPage = max(0, min(perPage, count - start))
        guard onThisPage > 0 else {
            return ArrangePlan(frames: [], columns: 0, rows: 0,
                               perPage: perPage, pageCount: pageCount, page: safePage)
        }

        let (cols, rows) = shape(count: onThisPage, area: area,
                                 maxCols: cap.cols, maxRows: cap.rows)

        let clamped = min(max(overlap, 0), 0.9)
        let fx = mode.overlapsHorizontally ? clamped : 0
        let fy = mode.overlapsVertically ? clamped : 0

        // W + (cols-1) * W * (1-fx) = area.width   ->   solve for W.
        let spanX = 1 + Double(cols - 1) * (1 - fx)
        let spanY = 1 + Double(rows - 1) * (1 - fy)
        let w = area.width / CGFloat(spanX)
        let h = area.height / CGFloat(spanY)
        let stepX = w * CGFloat(1 - fx)
        let stepY = h * CGFloat(1 - fy)

        var frames: [CGRect] = []
        frames.reserveCapacity(onThisPage)
        for i in 0..<onThisPage {
            let c = i % cols
            let r = i / cols
            let x: CGFloat
            if mode == .rl {
                // Mirrored slot walk: window 1 sits against the RIGHT edge.
                x = area.maxX - w - CGFloat(c) * stepX
            } else {
                x = area.minX + CGFloat(c) * stepX
            }
            let y = area.minY + CGFloat(r) * stepY
            let rect = CGRect(x: x, y: y, width: w, height: h)
            frames.append(ScreenGeometry.clamp(rect, into: area))
        }

        return ArrangePlan(frames: frames, columns: cols, rows: rows,
                           perPage: perPage, pageCount: pageCount, page: safePage)
    }
}
