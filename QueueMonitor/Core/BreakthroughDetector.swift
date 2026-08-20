import Foundation
import CoreGraphics

/// Finds the window that has left the queue.
///
/// The mechanism, unchanged from the Windows build: every window sitting in the
/// waiting room shows the SAME page title. The one whose title stops matching
/// that title is the one that got through. No title string is hard-coded, so it
/// survives the site rewording its pages, and it keeps working when screen
/// capture fails entirely.
///
/// Per-window audio detection is impossible on macOS for the same reason it was
/// on Windows: every Chrome window belongs to one process, so the sound the site
/// plays cannot be attributed to a window. The title IS the trigger.
///
/// ## Two rules that stop it lying, both learned the hard way
///
/// **1. The queue title is LATCHED, not recomputed.** Recomputing the majority
/// every poll inverts the whole board the moment more than half the fleet gets
/// through: the post-queue page becomes the new majority, and the windows still
/// waiting are announced as breakthroughs while the real ones go quiet. Worse,
/// at the 6/6 crossing the set flips on alternate polls and every window is
/// "fresh" each time — a raise storm at exactly the wrong moment. So the title
/// is learned once and held.
///
/// **2. A window can only break OUT of a queue it was seen IN.** Without this,
/// a window still loading — showing "New Tab" or the bare site name while the
/// others already show the queue — is announced as a breakthrough on the very
/// first poll and yanks the screen to a blank page at the start of every run.
enum BreakthroughDetector {

    /// Below this many titled windows there is no "crowd" to differ from, and
    /// any difference is just two people browsing. Refusing to guess here is
    /// what stops a stream of false alarms.
    static let minimumCrowd = 3

    /// The title most windows share, or nil if there is no clear majority.
    /// Used ONCE, to learn the queue title — never as a per-poll comparison.
    static func crowdTitle(_ titles: [String]) -> String? {
        let titled = titles.filter { !$0.isEmpty }
        guard titled.count >= minimumCrowd else { return nil }

        var counts: [String: Int] = [:]
        for t in titled { counts[t, default: 0] += 1 }

        let ranked = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key   // deterministic tie-break
        }
        guard let best = ranked.first, best.value >= 2 else { return nil }
        return best.key
    }

    /// Window ids that were in the queue and no longer show its title.
    ///
    /// - Parameters:
    ///   - queueTitle: the latched title. Pass nil before it has been learned —
    ///     the answer is then empty, which is the correct "I don't know yet".
    ///   - seenInQueue: ids that have shown `queueTitle` at least once.
    static func breakthroughIDs(from windows: [ChromeWindow],
                                queueTitle: String?,
                                seenInQueue: Set<CGWindowID>) -> Set<CGWindowID> {
        guard let queueTitle, !queueTitle.isEmpty else { return [] }
        var result: Set<CGWindowID> = []
        for w in windows where seenInQueue.contains(w.id) && w.hasTitle && w.title != queueTitle {
            result.insert(w.id)
        }
        return result
    }

    /// Ids currently showing the queue title — the callers add these to their
    /// running "has been in the queue" set.
    static func idsShowingQueueTitle(_ windows: [ChromeWindow], queueTitle: String?) -> Set<CGWindowID> {
        guard let queueTitle, !queueTitle.isEmpty else { return [] }
        var result: Set<CGWindowID> = []
        for w in windows where w.title == queueTitle { result.insert(w.id) }
        return result
    }
}
